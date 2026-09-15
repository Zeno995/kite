## E8 — Backend Postgres, RLS ed edge function meteo

Chiudere i buchi dello schema Postgres e delle policy RLS: vincoli e unicità mancanti, `ON DELETE` su ogni FK verso `profiles`/`spots`, colonne di `profiles` e grafo delle follow non più esportabili da chiunque, limiti su jsonb e bucket Storage, moderazione (banned words a parola intera, report deduplicati, realtime delle DELETE), funzioni leaderboard che rispettano visibilità corrente e blocchi, indici di paginazione, e infine una suite pgTAP eseguita in CI che verifica le policy critiche prima di ogni `db push`.

**Ordine e dipendenze:** E8.1 → E8.2 → E8.3 → E8.4 → E8.5 → E8.6 → E8.7 → E8.8 → E8.9, in quest'ordine (ogni task è una migration nuova, e i timestamp dei file crescono con il numero di task: applicarli fuori ordine cambierebbe l'ordine di `supabase db push`). I task **E8.10 e successivi — Edge Function `weather`** sono scritti da un altro redattore e non sono toccati qui: questa sezione copre solo la parte SQL/RLS.

> **Rettifica registrata in E8.3 (round di fix 1).** L'invariante «i timestamp crescono con
> il numero di task» vale *fra i task E8* (`20260906102000` E8.3 → `20260906103000` E8.4 → …
> → `20260906108000` E8.9), non rispetto al DB live, che al 2026-09-08 ha già applicato
> `20260906140000`, `20260906150000` e i `20260908*` prodotti da altri epic. Quindi
> `supabase db push` rifiuta ogni file di E8.3-E8.9 («Found local migration files to be
> inserted before the last migration on remote database») e lo Step di push di quei task va
> eseguito come `tool/db.sh push --include-all`. La deviazione è **accettata**, non sanata
> con un rinomino: rinominare un solo task (p.es. E8.3 → `20260908130000`) lo sposterebbe
> dopo E8.4-E8.9 e invertirebbe l'ordine dichiarato qui sopra, che è il vincolo vero.
> Su un'applicazione da zero (`supabase db reset`, job CI `db` di E8.9) l'ordine per nome
> è già quello corretto: `20260905090000_integrity_validate` prima, `20260906102000` dopo.

Dipendenze da altri epic:
- **E0.2** (obbligatoria, prima di E8.1): committa e pusha `supabase/migrations/20260828090000_integrity_hardening.sql` + `20260905090000_integrity_validate.sql`, quindi il DB live parte da 10 migration applicate (l'ultima è `20260905090000`), gli 8 CHECK di `session_metrics` sono `VALID`, il trigger `blocked_users_sever_follows` e le policy `follows_own`/`sessions_followers_select` esistono davvero. Tutti i task E8 danno per scontato quello stato: **verificato il 2026-09-05 che sul DB live la migration di agosto non è ancora applicata** (`select version from supabase_migrations.schema_migrations order by 1 desc limit 1` → `20260804172633`). E0.2 introduce anche la convenzione degli smoke (`do $$ … exception when check_violation|insufficient_privilege then null; end $$;`) e il file `tool/sql/smoke_integrity_hardening.sql`, che E8.9 promuove a test pgTAP.
- **E0.3**: `tool/db.sh` riscritto (password fuori da argv). I comandi qui sotto restano `tool/db.sh push` / `tool/db.sh psql …`, invariati nella forma.
- **E0.5**: `.github/workflows/ci.yml` con i job `flutter`/`swift`/`deno`/`shell`; E8.9 aggiunge il job `db`.
- **E0.7**: `lib/core/kite_log.dart` — `KiteLog.w/e(String tag, String message, {Object? error, StackTrace? stackTrace})`. Ogni `catch` introdotto qui lo usa; nessun `catch (_)`.
- **E1.13**: riscrive `profileCountsProvider`/`myProfileProvider`/`miniProfileProvider` in `autoDispose` che **propagano** l'errore (niente `0/0` finto) e `LeaderboardRepository.fetch` con le due chiamate in parallelo. E8.6 e E8.7 partono da quel codice.
- **E1.16**: aggiunge `SyncApi.downloadTrack(String trackRef) → Future<List<int>>` (traccia propria). E8.8 apre la stessa lettura anche sulle tracce altrui visibili.
- **E5.6**: ha già tolto lo sparkline decorativo dal feed; E8.8 crea solo la condizione server perché un giorno ci sia quello vero.

**Difetti coperti**
- E8.1 — N96 `sessions` senza CHECK su `started_at` futuro/`duration_s`; A112 jsonb senza limite su `session_metrics.metrics` e `sessions.conditions`; N108 colonna `conditions` mai scritta; N148 LWW di `update_session_meta` cieco al clock del client e senza esito.
- E8.2 — A27 `spot_groups` senza `unique(spot_id)`; A82 `spot_groups.created_by` senza `ON DELETE`.
- E8.3 — N103 `sessions.spot_id`/`profiles.home_spot_id` senza `ON DELETE`; A111 paginazione feed senza indice sull'`ORDER BY`; A110 `nearby_spots` ignora `p_radius_m`.
- E8.4 — A84 `contains_banned_word` fa match su sottostringa; N30 `banned_words` solo in inglese; A113 `reports` senza unicità né indice; N109 realtime: DELETE su `comments` mai consegnate.
- E8.5 — N239 `profiles` leggibile da anon senza restrizione di colonne; N97 `avatar_url`/`sports` senza CHECK di dominio.
- E8.6 — A83 il guest vede sempre 0 follower; N249 grafo sociale leggibile da qualunque autenticato; A26 (parte residua) il followee non può rimuovere un follower + il bloccato che preme Follow riceve 42501 senza copy dedicata.
- E8.7 — A25 (parte residua) leaderboard che esplode su un `value` non finito + funzioni che non validano gli enum; N329 matview che espone fino a 60 minuti sessioni tornate private; N330 `get_leaderboard`/`get_my_rank` ignorano `blocked_users`.
- E8.8 — N98 bucket senza `file_size_limit`/`allowed_mime_types`; N252 bucket `avatars` senza policy DELETE; N44 nessuna policy che permetta di leggere la traccia di una sessione pubblica.
- E8.9 — N1 nessun test automatico su RLS/policy/RPC e nessuna verifica che le migration si applichino da zero; N102 `integrity_hardening` senza smoke eseguibile in CI; N122 metà migration idempotente e metà no.

---

### Task E8.1: `sessions` — plausibilità temporale, limiti jsonb, condizioni reali e LWW con esito

**Chiude:** N96, A112, N108, N148
**Files:**
- Create: `supabase/migrations/20260906100000_sessions_integrity.sql`
- Create: `tool/sql/smoke_sessions_integrity.sql`
- Modify: `lib/data/sync/sync_api.dart:51-62` (`updateSessionMeta` → `Future<int>`), `:84-129` (`RemoteSession` + `conditions`), `:63-77` (nuova eccezione accanto a `SyncAuthException`)
- Modify: `lib/data/sync/supabase_sync_api.dart:80-98` (`updateSessionMeta` legge il valore di ritorno della RPC)
- Modify: `lib/data/sync/sync_service.dart:346-368` (`_pushMeta`: gestisce 0 righe) — ~~`:40-52` (costruttore + `conditionsResolver`), `:265-320` (`_publish`: risolve le condizioni)~~ **stralciati, vedi Ratifica**
- ~~Modify: `lib/data/community/weather_providers.dart:185-215` (in coda: `sessionConditionsJson`)~~ **stralciato, vedi Ratifica**
- ~~Modify: `lib/data/remote/supabase_providers.dart:63-72` (`syncServiceProvider` passa il resolver)~~ **stralciato, vedi Ratifica**
- Test: `test/data/sync_service_test.dart` (in coda: **un** gruppo nuovo — quello di N108 è stralciato, vedi Ratifica), `tool/sql/smoke_sessions_integrity.sql`
**Interfaces:**
- Consumes: `KiteLog.w/e(String tag, String message, {Object? error, StackTrace? stackTrace})` (E0.7); DB live con le migration di E0.2 applicate; `WeatherRepository.fetch(String spotId) → Future<WeatherSnapshot?>` e `weatherRepositoryProvider` (`lib/data/community/weather_providers.dart:87-101`, `:191-199`); `WindNow.speedKt/gustKt/dirDeg/dirLabel` (`lib/domain/community_models.dart:118-138`); `FakeSyncApi`/`UpdateMetaCall` (`test/data/sync_service_test.dart:19-131`).
- Produces: `SyncApi.updateSessionMeta({required String sessionId, String? notes, int? feeling, required String visibility, required DateTime clientUpdatedAt}) → Future<int>` (numero di righe aggiornate lato server); `class SyncMetaStaleException implements Exception`; `RemoteSession.conditions` (`Map<String, dynamic>?`, chiave wire `conditions`); lato DB `public.update_session_meta(text, text, smallint, text, timestamptz) returns integer` e i CHECK `sessions_started_at_plausible`, `sessions_duration_plausible`, `sessions_published_at_plausible`, `sessions_conditions_size`, `session_metrics_metrics_size`. E8.9 li verifica in pgTAP.

> **Ratifica 2026-09-08 (review E8.1, round 3).** `SyncService({… conditionsResolver})` e
> `sessionConditionsJson(WeatherRepository, String)` sono stralciati dal `Produces`: non esistono
> e non verranno scritti. E1.10 cattura le condizioni **all'ingest** (`SessionEnricher`), quindi
> risolvere il meteo al publish attaccherebbe alla sessione il vento di oggi — un numero
> inventato. **N108 è chiuso da E1.10**, non da E8.1; i tre test del gruppo `publish: condizioni
> meteo della sessione (E8.1/N108)` di Step 1 restano volutamente non scritti, e
> `weather_providers.dart` / `supabase_providers.dart` restano invariati.
> `RemoteSession.conditions` invece esiste ed è popolato. Dettaglio ed evidenza in
> `.superpowers/sdd/2026-09-04-kite-release-readiness/E8.1-report.md`.

- [ ] **Step 1: Scrivi il test che fallisce**

In coda a `test/data/sync_service_test.dart`, dentro `main()` (dopo il gruppo `401 pauses the worker`, riga 495 e seguenti), aggiungi:

> **Ratifica 2026-09-08 (round 3): il gruppo `publish: condizioni meteo della sessione
> (E8.1/N108)` qui sotto — i tre test che seguono — è volutamente NON scritto** (vedi la Ratifica
> in *Interfaces*). Resta da implementare il solo gruppo `update_session_meta: esito del LWW
> (E8.1/N148)`.

```dart
  group('publish: condizioni meteo della sessione (E8.1/N108)', () {
    test('lo snapshot risolto per lo spot finisce in RemoteSession.conditions', () async {
      final String id = await seedSession();
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        const SessionsCompanion(spotId: Value('11111111-1111-4111-8111-111111111111')),
      );
      final FakeSyncApi fake = FakeSyncApi();
      final List<String> resolved = [];
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
        conditionsResolver: (String spotId) async {
          resolved.add(spotId);
          return <String, dynamic>{'v': 1, 'source': 'open-meteo', 'wind_kt': 18, 'gust_kt': 24};
        },
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      expect(resolved, ['11111111-1111-4111-8111-111111111111']);
      expect(fake.sessions[id]!.conditions, {
        'v': 1,
        'source': 'open-meteo',
        'wind_kt': 18,
        'gust_kt': 24,
      });
      expect(fake.sessions[id]!.toJson()['conditions'], isA<Map<String, dynamic>>());
    });

    test('sessione senza spot: nessuna chiamata al resolver, conditions null', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      var called = false;
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
        conditionsResolver: (String spotId) async {
          called = true;
          return <String, dynamic>{'wind_kt': 1};
        },
      );

      await service.publishSession(id, 'private');
      await service.drainOnce();

      expect(called, isFalse);
      expect(fake.sessions[id]!.conditions, isNull);
      // Data honesty: `conditions` assente, mai un oggetto vuoto o inventato.
      expect(fake.sessions[id]!.toJson()['conditions'], isNull);
    });

    test('resolver che lancia non blocca il publish (conditions null)', () async {
      final String id = await seedSession();
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        const SessionsCompanion(spotId: Value('11111111-1111-4111-8111-111111111111')),
      );
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
        conditionsResolver: (String spotId) async => throw const SocketException('meteo giù'),
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      expect(fake.sessions[id]!.conditions, isNull);
      expect((await db.sessionDao.sessionById(id))!.syncStatus, 'synced');
    });
  });

  group('update_session_meta: esito del LWW (E8.1/N148)', () {
    test('0 righe aggiornate → clientUpdatedAt locale ribumpato, entry ritentata', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      // Il server rifiuta la scrittura: ha un client_updated_at più recente.
      fake.updateMetaResult = 0;
      clock = clock.add(const Duration(hours: 1));
      await service.updateMeta(id, notes: 'nuova nota', visibility: 'followers');
      clock = clock.add(const Duration(minutes: 10));
      await service.drainOnce();

      // Il timestamp locale è stato riportato al clock corrente, così il
      // prossimo tentativo vince contro il valore (clampato) del server.
      final SessionRow? row = await db.sessionDao.sessionById(id);
      expect(row!.clientUpdatedAt, clock);

      // L'entry è ancora in coda con l'errore registrato: nessuna rimozione
      // silenziosa di una modifica mai arrivata al server.
      final OutboxDao outboxDao = OutboxDao(db);
      final List<SyncOutboxData> all = await db.select(db.syncOutbox).get();
      expect(all, hasLength(1));
      expect(all.single.kind, 'update_session_meta');
      expect(all.single.attempts, 1);
      expect(all.single.lastError, contains('SyncMetaStaleException'));
      expect(await outboxDao.dueEntries(clock), isEmpty); // in backoff
    });

    test('dopo il quarto rifiuto l\'entry viene abbandonata, niente retry infinito', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi()..updateMetaResult = 0;
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      clock = clock.add(const Duration(hours: 1));
      await service.updateMeta(id, notes: 'mai accettata');
      // 4 passate: le prime 3 falliscono e riprogrammano, la quarta molla.
      for (int i = 0; i < 4; i++) {
        clock = clock.add(const Duration(hours: 1));
        await service.drainOnce();
      }

      expect(fake.updateSessionMetaCalls, hasLength(4));
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });

    test('esito positivo: entry rimossa, nessun ribump del timestamp', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi(); // updateMetaResult = 1 di default
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      clock = clock.add(const Duration(hours: 1));
      final DateTime editedAt = clock;
      await service.updateMeta(id, notes: 'accettata', visibility: 'private');
      clock = clock.add(const Duration(minutes: 5));
      await service.drainOnce();

      expect((await db.sessionDao.sessionById(id))!.clientUpdatedAt, editedAt);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });
  });
```

Nel `FakeSyncApi` dello stesso file, sostituisci `updateSessionMeta` (righe 95-114) con la versione che restituisce il conteggio, e aggiungi il campo di controllo accanto a `onUploadTrack` (riga 39):

```dart
  /// Valore che `update_session_meta` restituisce (righe aggiornate lato
  /// server): `1` = scrittura accettata, `0` = LWW rifiutato perché il
  /// server ha già un `client_updated_at` più recente.
  int updateMetaResult = 1;
```

```dart
  @override
  Future<int> updateSessionMeta({
    required String sessionId,
    String? notes,
    int? feeling,
    required String visibility,
    required DateTime clientUpdatedAt,
  }) async {
    _maybeThrow('updateSessionMeta');
    updateSessionMetaCalls.add(
      UpdateMetaCall(
        sessionId: sessionId,
        notes: notes,
        feeling: feeling,
        visibility: visibility,
        clientUpdatedAt: clientUpdatedAt,
      ),
    );
    callLog.add('updateSessionMeta:$sessionId');
    return updateMetaResult;
  }
```

In testa al file di test aggiungi gli import che i nuovi test usano (`SocketException`, `Value`/`SessionsCompanion` arrivano già da `package:kite/data/db.dart`):

```dart
import 'dart:io';

import 'package:drift/drift.dart' show Value;
```

E lo smoke SQL `tool/sql/smoke_sessions_integrity.sql` (stessa tecnica di `tool/sql/smoke_integrity_hardening.sql` di E0.2 — transazione + rollback sul DB live, utenti finti dentro la transazione, `do … exception` per i casi che DEVONO fallire):

```sql
-- Smoke test per 20260906100000_sessions_integrity.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_sessions_integrity.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'user-a-sess@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1', 'Smoke Spot Sessions', 45.4, 9.2, 'IT', 'community', 'smoke');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1","role":"authenticated"}', true);

-- 1. Sessione datata nel futuro: rifiutata.
do $$
begin
  insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
  values ('sess-fut-0000001', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'kite',
          'c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1', timestamptz '2099-01-01', 1200, 'public', now());
  raise exception 'sessions_started_at_plausible: sessione 2099 accettata';
exception when check_violation then null;
end $$;

-- 2. Durata oltre le 24 h: rifiutata.
do $$
begin
  insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
  values ('sess-dur-0000001', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'kite',
          'c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1', now() - interval '2 hours', 99999999, 'public', now());
  raise exception 'sessions_duration_plausible: 99999999 s accettati';
exception when check_violation then null;
end $$;

-- 3. conditions oltre 2 KB: rifiutata.
do $$
begin
  insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, conditions, client_updated_at)
  values ('sess-cnd-0000001', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'kite',
          'c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1', now() - interval '2 hours', 3600, 'public',
          jsonb_build_object('blob', repeat('x', 4000)), now());
  raise exception 'sessions_conditions_size: blob da 4 KB accettato';
exception when check_violation then null;
end $$;

-- 4. Sessione plausibile con conditions reali: accettata.
insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, conditions, client_updated_at)
values ('sess-ok-00000001', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'kite',
        'c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1', now() - interval '2 hours', 3600, 'public',
        '{"v":1,"source":"open-meteo","wind_kt":18,"gust_kt":24,"dir_deg":135}'::jsonb,
        now() - interval '2 hours');

-- 5. metrics jsonb oltre 64 KB: rifiutato.
do $$
begin
  insert into public.session_metrics (session_id, metrics)
  values ('sess-ok-00000001', jsonb_build_object('blob', repeat('y', 70000)));
  raise exception 'session_metrics_metrics_size: blob da 70 KB accettato';
exception when check_violation then null;
end $$;

insert into public.session_metrics (session_id, max_jump_m, metrics)
values ('sess-ok-00000001', 8.2, '{"v":1}'::jsonb);

-- 6. update_session_meta restituisce 1 e clampa un client_updated_at futuro.
do $$
declare
  v_rows integer;
  v_stored timestamptz;
begin
  select public.update_session_meta('sess-ok-00000001', 'nota', 4::smallint, 'followers',
                                    now() + interval '400 days')
    into v_rows;
  if v_rows <> 1 then raise exception 'update_session_meta: attese 1 riga, ottenute %', v_rows; end if;
  select client_updated_at into v_stored from public.sessions where id = 'sess-ok-00000001';
  if v_stored > now() + interval '10 minutes' then
    raise exception 'update_session_meta: client_updated_at non clampato (%)', v_stored;
  end if;
end $$;

-- 7. Una seconda chiamata con timestamp più vecchio non aggiorna nulla e lo dice.
do $$
declare v_rows integer;
begin
  select public.update_session_meta('sess-ok-00000001', 'vecchia', null, 'private',
                                    now() - interval '1 day')
    into v_rows;
  if v_rows <> 0 then raise exception 'update_session_meta: LWW non ha rifiutato (righe %)', v_rows; end if;
  if (select visibility from public.sessions where id = 'sess-ok-00000001') <> 'followers' then
    raise exception 'update_session_meta: visibilità sovrascritta da una scrittura stantia';
  end if;
end $$;

-- 8. Visibilità fuori dominio: errore esplicito, non un no-op silenzioso.
do $$
begin
  perform public.update_session_meta('sess-ok-00000001', null, null, 'pubblica', now());
  raise exception 'update_session_meta: visibilità "pubblica" accettata';
exception when invalid_parameter_value then null;
end $$;

reset role;
rollback;

\echo 'SMOKE SESSIONS INTEGRITY: tutti i controlli superati.'
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/data/sync_service_test.dart
```

Atteso (compilazione rossa, prima ancora dei test): `'FakeSyncApi.updateSessionMeta' ('Future<int> Function(...)') isn't a valid override of 'SyncApi.updateSessionMeta' ('Future<void> Function(...)')`, `No named parameter with the name 'conditionsResolver'`, `The getter 'conditions' isn't defined for the class 'RemoteSession'`.

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_sessions_integrity.sql
```

Atteso: `ERROR:  sessions_started_at_plausible: sessione 2099 accettata` (nessun CHECK sul DB live).

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260906100000_sessions_integrity.sql`:

```sql
-- E8.1 — Integrità della tabella sessions (audit N96, A112, N108, N148).
--
-- 1. sessions non aveva alcun limite su started_at/duration_s: una sessione
--    datata 2099 resta in cima al feed (order by started_at desc) e dentro
--    la finestra 'week'/'month' della leaderboard per sempre.
-- 2. I due jsonb (sessions.conditions, session_metrics.metrics) erano senza
--    tetto: poche centinaia di insert riempiono i 500 MB del free tier.
-- 3. update_session_meta accettava il clock del client così com'era e non
--    diceva se avesse aggiornato qualcosa: un telefono con la data avanti
--    bloccava per sempre ogni modifica successiva, in silenzio.
--
-- Nota su now() dentro un CHECK: Postgres lo accetta (a differenza degli
-- indici, che pretendono espressioni IMMUTABLE) e qui è voluto — il vincolo
-- limita solo la direzione "futuro", quindi una riga valida oggi resta
-- valida domani e un restore da backup non può fallire per colpa sua.

-- ============================================================
-- 1. Plausibilità temporale delle sessioni
-- ============================================================
alter table public.sessions
  add constraint sessions_started_at_plausible
  check (started_at >= timestamptz '2020-01-01' and started_at <= now() + interval '1 day')
  not valid;

alter table public.sessions
  add constraint sessions_duration_plausible
  check (duration_s <= 86400)
  not valid;

alter table public.sessions
  add constraint sessions_published_at_plausible
  check (published_at <= now() + interval '1 day')
  not valid;

-- ============================================================
-- 2. Tetto ai due jsonb scritti direttamente dal client
-- ============================================================
alter table public.sessions
  add constraint sessions_conditions_size
  check (conditions is null or pg_column_size(conditions) <= 2048)
  not valid;

alter table public.session_metrics
  add constraint session_metrics_metrics_size
  check (pg_column_size(metrics) <= 65536)
  not valid;

-- Promozione immediata: verificato il 2026-09-05 che sessions e
-- session_metrics hanno 0 righe sul DB live. Se in futuro girasse su un DB
-- popolato, il blocco si ferma con un messaggio invece di fallire a metà.
do $$
declare
  bad integer;
begin
  select count(*) into bad
    from public.sessions
   where started_at < timestamptz '2020-01-01'
      or started_at > now() + interval '1 day'
      or duration_s > 86400
      or published_at > now() + interval '1 day'
      or (conditions is not null and pg_column_size(conditions) > 2048);
  if bad > 0 then
    raise exception 'sessions_integrity: % righe di sessions fuori range — bonificarle prima di validare', bad;
  end if;
  select count(*) into bad from public.session_metrics where pg_column_size(metrics) > 65536;
  if bad > 0 then
    raise exception 'sessions_integrity: % righe di session_metrics con metrics oltre 64 KB', bad;
  end if;
end $$;

alter table public.sessions validate constraint sessions_started_at_plausible;
alter table public.sessions validate constraint sessions_duration_plausible;
alter table public.sessions validate constraint sessions_published_at_plausible;
alter table public.sessions validate constraint sessions_conditions_size;
alter table public.session_metrics validate constraint session_metrics_metrics_size;

-- ============================================================
-- 3. update_session_meta: clamp del clock, dominio della visibilità,
--    numero di righe aggiornate come valore di ritorno.
-- ============================================================
-- Il tipo di ritorno cambia (void -> integer), quindi serve un DROP: CREATE
-- OR REPLACE non può cambiarlo. I GRANT vengono ricreati subito sotto (il
-- drop se li porta via) esattamente come in 20260804121955_core_hardening.
drop function if exists public.update_session_meta(text, text, smallint, text, timestamptz);

create function public.update_session_meta(
  p_session_id text, p_notes text, p_feeling smallint,
  p_visibility text, p_client_updated_at timestamptz
) returns integer language plpgsql security definer set search_path = public as $$
declare
  -- Un client con l'orologio avanti non può più "prenotare" il futuro: al
  -- massimo scrive now()+5 min, così una modifica successiva fatta con il
  -- clock corretto torna a vincere entro pochi minuti.
  v_ts timestamptz := least(p_client_updated_at, now() + interval '5 minutes');
  v_rows integer;
begin
  if p_visibility is null or p_visibility not in ('private','followers','public') then
    raise exception 'update_session_meta: visibility % non valida', p_visibility
      using errcode = 'invalid_parameter_value';
  end if;

  update public.sessions
     set notes = p_notes, feeling = p_feeling, visibility = p_visibility,
         client_updated_at = v_ts
   where id = p_session_id and user_id = auth.uid()
     and client_updated_at <= v_ts;

  get diagnostics v_rows = row_count;
  return v_rows;
end $$;

revoke execute on function public.update_session_meta(text, text, smallint, text, timestamptz) from public, anon;
grant execute on function public.update_session_meta(text, text, smallint, text, timestamptz) to authenticated;
```

`lib/data/sync/sync_api.dart` — righe 51-62, la firma della RPC:

```dart
  /// RPC `update_session_meta` — the only way to touch a published
  /// session's `notes`/`feeling`/`visibility` after the initial publish.
  /// Server applies last-write-wins on `client_updated_at` (clamped to
  /// `now() + 5 min`, E8.1) and **returns the number of rows it updated**:
  /// `1` = accepted, `0` = a newer `client_updated_at` is already stored, so
  /// this edit did *not* land. Callers must not treat `0` as success.
  Future<int> updateSessionMeta({
    required String sessionId,
    String? notes,
    int? feeling,
    required String visibility,
    required DateTime clientUpdatedAt,
  });
```

Sempre in `sync_api.dart`, dopo `SyncAuthException` (riga 77):

```dart
/// Thrown by [SyncService] when `update_session_meta` reported `0` rows —
/// the server holds a `client_updated_at` newer than the one we sent (a
/// clock that ran ahead, or another device that edited the same session
/// later). Not an auth problem and not a transport failure: the entry is
/// retried with a freshly bumped local timestamp, and abandoned (with a log)
/// after the fourth refusal rather than looping forever.
class SyncMetaStaleException implements Exception {
  const SyncMetaStaleException();

  @override
  String toString() => 'SyncMetaStaleException: update_session_meta ha aggiornato 0 righe';
}
```

E in `RemoteSession` (righe 84-128) aggiungi il campo e la chiave wire:

```dart
class RemoteSession {
  const RemoteSession({
    required this.id,
    required this.userId,
    required this.sport,
    required this.spotId,
    required this.startedAt,
    required this.durationS,
    required this.visibility,
    required this.notes,
    required this.feeling,
    required this.publishedAt,
    required this.clientUpdatedAt,
    this.conditions,
  });
```

```dart
  /// Snapshot meteo dello spot al momento della pubblicazione (E8.1/N108) —
  /// `null` quando la sessione non ha spot, il meteo non è disponibile o la
  /// chiamata fallisce: mai un oggetto vuoto o inventato (data honesty).
  /// Il server lo limita a 2 KB (`sessions_conditions_size`).
  final Map<String, dynamic>? conditions;
```

```dart
  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'sport': sport,
    'spot_id': spotId,
    'started_at': startedAt.toUtc().toIso8601String(),
    'duration_s': durationS,
    'visibility': visibility,
    'notes': notes,
    'feeling': feeling,
    'conditions': conditions,
    'published_at': publishedAt.toUtc().toIso8601String(),
    'client_updated_at': clientUpdatedAt.toUtc().toIso8601String(),
  };
```

`lib/data/sync/supabase_sync_api.dart` — righe 80-98:

```dart
  @override
  Future<int> updateSessionMeta({
    required String sessionId,
    String? notes,
    int? feeling,
    required String visibility,
    required DateTime clientUpdatedAt,
  }) => _guarded(() async {
    final dynamic result = await _client.rpc(
      'update_session_meta',
      params: {
        'p_session_id': sessionId,
        'p_notes': notes,
        'p_feeling': feeling,
        'p_visibility': visibility,
        'p_client_updated_at': clientUpdatedAt.toUtc().toIso8601String(),
      },
    );
    // La RPC restituisce `integer` (E8.1): PostgREST lo serializza come
    // numero JSON. Un `null` inatteso (versione vecchia della funzione non
    // ancora pushata) vale 0 — meglio un retry di una falsa conferma.
    return result is num ? result.toInt() : 0;
  });
```

`lib/data/sync/sync_service.dart` — costruttore (righe 40-52):

```dart
class SyncService {
  SyncService({
    required this.db,
    required this.api,
    DateTime Function()? now,
    String? Function()? currentUserId,
    math.Random? random,
    this.autoDrain = true,
    this.conditionsResolver,
  }) : _outboxDao = OutboxDao(db),
       _now = now ?? DateTime.now,
       _currentUserId = currentUserId ?? (() => null),
       _random = random ?? math.Random();
```

e, accanto agli altri campi (dopo `autoDrain`, riga 68):

```dart
  /// Snapshot meteo dello spot al momento del publish (E8.1/N108) — `null`
  /// (o assente) significa "nessun dato", mai un valore finto. Iniettato
  /// dal provider così `SyncService` resta senza dipendenze da Riverpod.
  final Future<Map<String, dynamic>?> Function(String spotId)? conditionsResolver;
```

In `_publish`, subito prima della `api.upsertSession(...)` (riga 300 attuale), risolvi le condizioni e passale:

```dart
    Map<String, dynamic>? conditions;
    final String? spotId = row.spotId;
    final Future<Map<String, dynamic>?> Function(String)? resolver = conditionsResolver;
    if (spotId != null && resolver != null) {
      try {
        conditions = await resolver(spotId);
      } catch (e, st) {
        // Il meteo è un di più: non deve mai impedire la pubblicazione.
        KiteLog.w('sync', 'conditions non risolte per lo spot $spotId', error: e, stackTrace: st);
      }
    }

    await api.upsertSession(
      RemoteSession(
        id: row.id,
        userId: userId,
        sport: row.sport.name,
        spotId: row.spotId,
        startedAt: row.startedAt,
        durationS: row.durationS,
        visibility: row.visibility,
        notes: row.notes,
        feeling: row.feeling,
        publishedAt: publishedAt,
        clientUpdatedAt: clientUpdatedAt,
        conditions: conditions,
      ),
    );
```

`_pushMeta` (righe 351-368) diventa:

```dart
  Future<void> _pushMeta(SyncOutboxData entry) async {
    final SessionRow? row = await db.sessionDao.sessionById(entry.refId);
    if (row == null) return;
    if (row.publishedAt == null) return; // defensive — shouldn't happen.

    final String? userId = _currentUserId();
    if (userId == null) {
      throw const SyncAuthException('Non autenticato.');
    }

    final int updated = await api.updateSessionMeta(
      sessionId: row.id,
      notes: row.notes,
      feeling: row.feeling,
      visibility: row.visibility,
      clientUpdatedAt: row.clientUpdatedAt ?? _now(),
    );
    if (updated > 0) return;

    // LWW rifiutato (N148): il server ha un client_updated_at più recente
    // del nostro. Ribumpiamo il timestamp locale al clock corrente — dato
    // che il server clampa a now()+5 min, il prossimo tentativo vince — e
    // lasciamo che il backoff standard riprovi.
    await (db.update(db.sessions)..where((t) => t.id.equals(row.id)))
        .write(SessionsCompanion(clientUpdatedAt: Value(_now())));
    if (entry.attempts >= 3) {
      KiteLog.e(
        'sync',
        'update_session_meta ha rifiutato 4 volte la sessione ${row.id}: '
            'metadati locali non allineati al server, entry abbandonata',
      );
      return; // _processEntry rimuove l'entry: niente retry infinito.
    }
    throw const SyncMetaStaleException();
  }
```

(l'import di `KiteLog` in testa: `import '../../core/kite_log.dart';`).

`lib/data/community/weather_providers.dart` — in coda al file:

```dart
/// Snapshot delle condizioni da salvare in `sessions.conditions` al publish
/// (E8.1/N108). `null` quando lo spot non ha meteo disponibile: la colonna
/// resta vuota invece di contenere zeri inventati. Il payload è volutamente
/// piccolo (il server rifiuta oltre 2 KB, `sessions_conditions_size`) e
/// autodescrittivo con `v`, come il blob `session_metrics.metrics`.
Future<Map<String, dynamic>?> sessionConditionsJson(WeatherRepository repo, String spotId) async {
  final WeatherSnapshot? snapshot = await repo.fetch(spotId);
  if (snapshot == null) return null;
  final WindNow now = snapshot.now;
  return <String, dynamic>{
    'v': 1,
    'source': 'open-meteo',
    'wind_kt': now.speedKt,
    'gust_kt': now.gustKt,
    if (now.dirDeg != null) 'dir_deg': now.dirDeg,
    'dir_label': now.dirLabel,
  };
}
```

`lib/data/remote/supabase_providers.dart` — `syncServiceProvider` (righe 63-72), più l'import `import '../community/weather_providers.dart';`:

```dart
final syncServiceProvider = Provider<SyncService?>((ref) {
  final SyncApi? api = ref.watch(syncApiProvider);
  if (api == null) return null;
  final KiteDb db = ref.watch(kiteDbProvider);
  return SyncService(
    db: db,
    api: api,
    currentUserId: () => ref.read(authUserProvider).valueOrNull?.id,
    // E8.1/N108: al publish la sessione porta con sé il vento dello spot.
    // `ref.read` (non `watch`): il provider non deve ricostruirsi quando il
    // repository meteo cambia, deve solo leggerlo al momento del drain.
    conditionsResolver: (String spotId) async {
      final WeatherRepository? weather = ref.read(weatherRepositoryProvider);
      if (weather == null) return null;
      return sessionConditionsJson(weather, spotId);
    },
  );
});
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' \
  -f supabase/migrations/20260906100000_sessions_integrity.sql -c 'rollback'
# atteso: ALTER TABLE ×5, DO, ALTER TABLE ×5, DROP FUNCTION, CREATE FUNCTION, REVOKE, GRANT, ROLLBACK — nessun ERROR

tool/db.sh push
# atteso: "Applying migration 20260906100000_sessions_integrity.sql", "Finished supabase db push."

tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_sessions_integrity.sql
# atteso: nessun ERROR, ultima riga "SMOKE SESSIONS INTEGRITY: tutti i controlli superati."

tool/db.sh psql -Atc "select pg_get_function_result('public.update_session_meta(text,text,smallint,text,timestamptz)'::regprocedure)"
# atteso: integer

flutter analyze            # atteso: No issues found!
flutter test test/data/sync_service_test.dart   # atteso: tutti verdi (6 test nuovi)
flutter test               # atteso: All tests passed!
```

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260906100000_sessions_integrity.sql tool/sql/smoke_sessions_integrity.sql \
        lib/data/sync/sync_api.dart lib/data/sync/supabase_sync_api.dart lib/data/sync/sync_service.dart \
        lib/data/community/weather_providers.dart lib/data/remote/supabase_providers.dart \
        test/data/sync_service_test.dart
git commit -m "feat(db): sessioni plausibili, jsonb con tetto, conditions dal meteo reale e LWW con esito (N96, A112, N108, N148)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.2: `spot_groups` — un solo gruppo per spot e creatore cancellabile

**Chiude:** A27, A82
**Files:**
- Create: `supabase/migrations/20260906101000_spot_groups_unique.sql`
- Create: `tool/sql/smoke_spot_groups_unique.sql`
- Modify: `lib/data/community/spot_repository.dart:303-315` (`spotGroupProvider`: errore propagato, non più `null`)
- Modify: `lib/ui/screens/spot/spot_screen.dart:541-547` (`_GroupRowState.build`: card nascosta su errore)
- Test: `test/ui/spot_test.dart:43-81` (`_FakeSpotGroupApi.throwOnFetch`), `:433-…` (nuovo test nel gruppo "spot group (T12, real)")
**Interfaces:**
- Consumes: `SpotGroupRepository.fetch(String spotId, {String? userId}) → Future<SpotGroupInfo?>` riscritta in parallelo da E1.13 (`spot_repository.dart:274-281`); `KiteLog` (E0.7); convenzione smoke di E0.2.
- Produces: vincolo `spot_groups_spot_uniq unique (spot_id)`; `spot_groups.created_by` nullable con FK `on delete set null`; nessuna policy di insert diretta su `spot_groups` (l'unica via è la RPC); `public.join_spot_group(uuid)` idempotente e senza race sul primo join; `spotGroupProvider` che **propaga** l'errore (l'UI distingue "nessun gruppo" da "non lo so"). E8.9 verifica unicità e assenza di `groups_create` in pgTAP.

- [ ] **Step 1: Scrivi il test che fallisce**

In `test/ui/spot_test.dart`, nel `_FakeSpotGroupApi` (dopo `throwOnMutate`, riga 51) aggiungi:

```dart
  /// A27: forza il fallimento della *lettura* del gruppo, per provare che
  /// la card sparisce invece di mostrare "0 MEMBRI / JOIN" come se il
  /// gruppo non esistesse.
  bool throwOnFetch = false;
```

e in `fetchGroupBySpot` (righe 53-57):

```dart
  @override
  Future<Map<String, dynamic>?> fetchGroupBySpot(String spotId) async {
    if (throwOnFetch) throw Exception('406: multiple rows returned');
    final String? groupId = groupsBySpot[spotId];
    return groupId == null ? null : {'id': groupId};
  }
```

In coda al gruppo `SpotScreen (ui-spec §3 7.1) — spot group (T12, real)` aggiungi:

```dart
    testWidgets('lettura del gruppo fallita: card nascosta, mai "0 MEMBRI" finto (A27)', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi()..throwOnFetch = true;

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: groupOverrides(groupApi, spotRow: spotRow(), extra: _signedInOverrides('me')),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('0 MEMBRI'), findsNothing);
      expect(find.text('JOIN'), findsNothing);
      expect(find.text('LEAVE'), findsNothing);
      // Il resto della schermata resta: solo la card gruppo sparisce.
      expect(find.text('Lo Stagnone'), findsOneWidget);
    });
```

E lo smoke SQL `tool/sql/smoke_spot_groups_unique.sql`:

```sql
-- Smoke test per 20260906101000_spot_groups_unique.sql.
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_spot_groups_unique.sql

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('a2a2a2a2-a2a2-4a2a-8a2a-a2a2a2a2a2a2', 'user-a-grp@smoke.test'),
  ('b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2', 'user-b-grp@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2', 'Smoke Spot Groups', 45.4, 9.2, 'IT', 'community', 'smoke');

-- 1. A fa il primo join: la RPC crea il gruppo e lo rende admin.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a2a2a2a2-a2a2-4a2a-8a2a-a2a2a2a2a2a2","role":"authenticated"}', true);

do $$
declare v_group uuid; v_role text;
begin
  v_group := public.join_spot_group('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2');
  select role into v_role from public.group_members
   where group_id = v_group and user_id = 'a2a2a2a2-a2a2-4a2a-8a2a-a2a2a2a2a2a2';
  if v_role is distinct from 'admin' then
    raise exception 'join_spot_group: primo join non admin (%)', v_role;
  end if;
end $$;

-- 2. Ri-chiamata dello stesso utente: idempotente, nessun secondo gruppo.
do $$
declare v_group uuid; v_count integer;
begin
  v_group := public.join_spot_group('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2');
  select count(*) into v_count from public.spot_groups
   where spot_id = 'c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2';
  if v_count <> 1 then raise exception 'join_spot_group: % gruppi per lo spot', v_count; end if;
end $$;

-- 3. Insert diretto di un secondo gruppo: la policy groups_create non
--    esiste più, quindi RLS -> 42501.
do $$
begin
  insert into public.spot_groups (spot_id, name, created_by)
  values ('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2', 'Gruppo B',
          'a2a2a2a2-a2a2-4a2a-8a2a-a2a2a2a2a2a2');
  raise exception 'spot_groups: insert diretto accettato (groups_create ancora presente?)';
exception when insufficient_privilege then null;
end $$;

reset role;

-- 4. Nemmeno il servizio può creare un secondo gruppo sullo stesso spot.
do $$
begin
  insert into public.spot_groups (spot_id, name, created_by)
  values ('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2', 'Gruppo B', null);
  raise exception 'spot_groups_spot_uniq: secondo gruppo accettato';
exception when unique_violation then null;
end $$;

-- 5. B si unisce: entra come member nel gruppo esistente.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2","role":"authenticated"}', true);
do $$
declare v_group uuid; v_role text;
begin
  v_group := public.join_spot_group('c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2');
  select role into v_role from public.group_members
   where group_id = v_group and user_id = 'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2';
  if v_role is distinct from 'member' then
    raise exception 'join_spot_group: secondo join con role % invece di member', v_role;
  end if;
end $$;
reset role;

-- 6. A82: il creatore del gruppo può essere cancellato (App Store 5.1.1(v)).
delete from auth.users where id = 'a2a2a2a2-a2a2-4a2a-8a2a-a2a2a2a2a2a2';

do $$
declare v_created_by uuid; v_count integer;
begin
  select count(*) into v_count from public.spot_groups
   where spot_id = 'c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2';
  if v_count <> 1 then raise exception 'spot_groups: gruppo sparito con il creatore (% righe)', v_count; end if;
  select created_by into v_created_by from public.spot_groups
   where spot_id = 'c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2';
  if v_created_by is not null then
    raise exception 'spot_groups_created_by_fkey: created_by non azzerato (%)', v_created_by;
  end if;
end $$;

rollback;

\echo 'SMOKE SPOT GROUPS UNIQUE: tutti i controlli superati.'
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/ui/spot_test.dart
```

Atteso: il test nuovo rosso — `Expected: no matching candidates … Actual: Found 1 widget with text "0 MEMBRI"` (oggi `spotGroupProvider` inghiotte l'errore e la card mostra il gruppo inesistente).

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_spot_groups_unique.sql
```

Atteso: `ERROR:  spot_groups: insert diretto accettato (groups_create ancora presente?)` al punto 3.

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260906101000_spot_groups_unique.sql`:

```sql
-- E8.2 — Un solo gruppo per spot, creato solo dalla RPC (audit A27, A82).
--
-- 1. `unique (spot_id, name)` non impediva un secondo gruppo sullo stesso
--    spot con un nome diverso: bastava un insert diretto (policy
--    groups_create) per rompere per sempre `fetchGroupBySpot` (.maybeSingle
--    su 2 righe -> 406) e con essa la card gruppo di quello spot, per tutti.
-- 2. `created_by ... references profiles(id)` senza ON DELETE rendeva
--    incancellabile l'account di chi aveva creato un gruppo (App Store
--    5.1.1(v) pretende la cancellazione).

-- ============================================================
-- 1. Dedup preventiva (0 righe sul DB live il 2026-09-05, ma la migration
--    deve poter girare anche su un DB già sporco: tiene il gruppo più
--    vecchio e ci sposta sopra le iscrizioni degli altri).
-- ============================================================
create temporary table _spot_group_keeper as
select distinct on (spot_id) spot_id, id
  from public.spot_groups
 order by spot_id, created_at, id;

update public.group_members gm
   set group_id = k.id
  from public.spot_groups sg
  join _spot_group_keeper k on k.spot_id = sg.spot_id
 where gm.group_id = sg.id
   and sg.id <> k.id
   and not exists (
     select 1 from public.group_members x
      where x.group_id = k.id and x.user_id = gm.user_id
   );

-- Le iscrizioni rimaste sui gruppi perdenti (utente già membro del
-- superstite) se ne vanno con la cascade della delete qui sotto.
delete from public.spot_groups sg
 using _spot_group_keeper k
 where k.spot_id = sg.spot_id and sg.id <> k.id;

drop table _spot_group_keeper;

-- ============================================================
-- 2. Un gruppo per spot, punto.
-- ============================================================
alter table public.spot_groups
  add constraint spot_groups_spot_uniq unique (spot_id);

-- ============================================================
-- 3. Nessun insert diretto: l'unica via è join_spot_group (security
--    definer), che ora è idempotente e senza race.
-- ============================================================
drop policy if exists groups_create on public.spot_groups;

-- ============================================================
-- 4. Il creatore deve poter cancellare l'account: il gruppo resta, il
--    riferimento si azzera.
-- ============================================================
alter table public.spot_groups alter column created_by drop not null;
alter table public.spot_groups drop constraint spot_groups_created_by_fkey;
alter table public.spot_groups
  add constraint spot_groups_created_by_fkey
  foreign key (created_by) references public.profiles(id) on delete set null;

-- ============================================================
-- 5. join_spot_group: insert-or-nothing sull'unique appena creato, così
--    due primi join simultanei producono un gruppo solo (chiude anche la
--    race annotata in docs/notes/fase1b-vincoli-da-review.md:47).
-- ============================================================
create or replace function public.join_spot_group(p_spot_id uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_group uuid;
  v_uid uuid := auth.uid();
  v_spot_name text;
  v_group_name text;
begin
  if v_uid is null then raise exception 'auth required'; end if;

  -- Nome del gruppo: stessa derivazione documentata in
  -- 20260804160613_spot_groups_rpc.sql (3..60 caratteri garantiti).
  select s.name into v_spot_name from public.spots s where s.id = p_spot_id;
  v_group_name := left(coalesce(nullif(trim(v_spot_name), ''), 'Spot'), 60);
  if char_length(v_group_name) < 3 then
    v_group_name := v_group_name || ' Group';
  end if;

  insert into public.spot_groups (spot_id, name, created_by)
       values (p_spot_id, v_group_name, v_uid)
  on conflict (spot_id) do nothing
    returning id into v_group;

  if v_group is null then
    -- Il gruppo esisteva già (o l'ha appena creato un'altra transazione).
    select id into v_group from public.spot_groups where spot_id = p_spot_id;
    if v_group is null then
      raise exception 'join_spot_group: gruppo non creato né trovato per lo spot %', p_spot_id;
    end if;
    insert into public.group_members (group_id, user_id)
         values (v_group, v_uid)
    on conflict do nothing;
  else
    insert into public.group_members (group_id, user_id, role)
         values (v_group, v_uid, 'admin')
    on conflict do nothing;
  end if;

  return v_group;
end $$;

revoke execute on function public.join_spot_group(uuid) from public, anon;
grant execute on function public.join_spot_group(uuid) to authenticated;
```

`lib/data/community/spot_repository.dart` — righe 303-315:

```dart
/// `null` = nessun gruppo per questo spot (o backend non configurato).
/// Un **errore** di lettura non viene più travestito da `null` (A27): il
/// provider lo propaga e [SpotScreen] nasconde la card, invece di mostrare
/// "0 MEMBRI / JOIN" come se il gruppo non esistesse.
final spotGroupProvider = FutureProvider.family<SpotGroupInfo?, String>((ref, spotId) async {
  final SpotGroupRepository? repo = ref.watch(spotGroupRepositoryProvider);
  if (repo == null) return null;
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  return repo.fetch(spotId, userId: userId);
});
```

`lib/ui/screens/spot/spot_screen.dart` — righe 541-547 di `_GroupRowState.build`:

```dart
    if (ref.watch(spotGroupRepositoryProvider) == null) return const SizedBox.shrink();
    final KiteColors colors = widget.colors;
    final AsyncValue<SpotGroupInfo?> groupAsync = ref.watch(spotGroupProvider(widget.spotId));
    // A27: se la lettura è fallita non sappiamo quanti membri ci siano —
    // la card sparisce invece di raccontare "0 MEMBRI".
    if (groupAsync.hasError) {
      KiteLog.w('spot', 'gruppo dello spot ${widget.spotId} non leggibile', error: groupAsync.error);
      return const SizedBox.shrink();
    }
    final SpotGroupInfo? group = groupAsync.valueOrNull;
    final int memberCount = group?.memberCount ?? 0;
    final bool isMember = group?.isMember ?? false;
```

(import `package:kite/core/kite_log.dart` in testa al file, se E0.7 non l'ha già aggiunto quando ha riscritto i `catch (_)` alle righe 521/533.)

- [ ] **Step 4: Esegui e verifica che passi**

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' \
  -f supabase/migrations/20260906101000_spot_groups_unique.sql -c 'rollback'
# atteso: SELECT 0, UPDATE 0, DELETE 0, DROP TABLE, ALTER TABLE, DROP POLICY, ALTER TABLE ×3, CREATE FUNCTION, REVOKE, GRANT, ROLLBACK

tool/db.sh push
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_spot_groups_unique.sql
# atteso: "SMOKE SPOT GROUPS UNIQUE: tutti i controlli superati."

tool/db.sh psql -Atc "select polname from pg_policy where polrelid='public.spot_groups'::regclass order by 1"
# atteso: solo groups_select

flutter analyze                       # atteso: No issues found!
flutter test test/ui/spot_test.dart   # atteso: tutti verdi (1 test nuovo)
flutter test                          # atteso: All tests passed!
```

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260906101000_spot_groups_unique.sql tool/sql/smoke_spot_groups_unique.sql \
        lib/data/community/spot_repository.dart lib/ui/screens/spot/spot_screen.dart test/ui/spot_test.dart
git commit -m "fix(db): un solo gruppo per spot creato solo dalla RPC, creatore cancellabile, card nascosta su errore (A27, A82)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

---

### Task E8.10: Edge Function `weather` — handler estratto, CORS/metodo, log strutturato

**Chiude:** N6, N105, N207
**Files:**
- Create: `supabase/functions/weather/handler.ts`
- Modify: `supabase/functions/weather/index.ts:1-108` (l'intero file: la closure `Deno.serve` si riduce alla costruzione delle dipendenze reali)
- Modify: `supabase/config.toml:383-386` (nuovo blocco `[functions.weather]` dopo `deno_version = 2`)
- Modify: `DEPLOY.md:146` (nuova sezione finale «Edge Functions»)
- Test: `supabase/functions/weather/handler_test.ts` (nuovo)
**Interfaces:**
- Consumes: da **E1.8** il payload normalizzato già in vigore su `lib.ts` — `NormalizedHourly {time, localTime, windKn, gustKn, dirDeg, tempC}`, `NormalizedPayload {fetchedAt, source, timezone, utcOffsetSeconds, hourly}`, `OpenMeteoHourly.temperature_2m?`, `OpenMeteoResponse.timezone`, e la query Open-Meteo con `temperature_2m` fra i campi `hourly`. Restano invariate `cacheKey(lat, lon)`, `isFresh(fetchedAtIso, now?)`, `validateCoords(latParam, lonParam)`, `mapOpenMeteoResponse(data, fetchedAt?)`.
- Produces: `handler.ts` esporta `OPEN_METEO_URL`, `corsHeaders: Record<string,string>`, `interface CachedRow { payload: unknown; fetchedAt: string }`, `interface CacheStore { read(key): Promise<CachedRow|null>; write(key, payload: NormalizedPayload): Promise<void> }`, `type WeatherLog = (message: string, detail: Record<string, unknown>) => void`, `interface WeatherDeps { db: CacheStore; fetchUpstream: (url: URL) => Promise<Response>; now: () => Date; log: WeatherLog }`, `jsonResponse(body, status): Response`, `buildForecastUrl(lat, lon): URL`, `handleWeather(req: Request, deps: WeatherDeps): Promise<Response>`. I task E8.11 → E8.14 estendono `WeatherDeps` e `handleWeather` senza mai rimettere I/O dentro `handler.ts`.

**Prerequisito [UTENTE]:** dopo il commit, per portare il nuovo handler in produzione: `supabase login` e `supabase functions deploy weather --project-ref <SUPABASE_PROJECT_REF>`. Nulla in questo task dipende dal deploy per compilare o per passare `deno test`: il comportamento della function per il client resta identico (stesse rotte, stesso payload), cambiano solo struttura, header CORS e log.

- [ ] **Step 1: Scrivi il test che fallisce**

Nuovo file `supabase/functions/weather/handler_test.ts`:

```ts
// Copertura dell'orchestrazione della Edge Function `weather` (N6): fino a
// ieri viveva dentro la closure di `Deno.serve` con `createClient` e `fetch`
// globali, quindi `deno test` non la vedeva. Qui ogni I/O passa da
// `WeatherDeps`, così cache hit/miss, 502, upsert best-effort, CORS e metodo
// sono asseribili senza rete e senza database.
import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1';
import {
  handleWeather,
  type CachedRow,
  type CacheStore,
  type WeatherDeps,
} from './handler.ts';
import { CACHE_TTL_MS, type NormalizedPayload } from './lib.ts';

const NOW = new Date('2026-08-04T12:00:00.000Z');

/** Payload normalizzato nella forma prodotta da E1.8. */
function payload(fetchedAt: string): NormalizedPayload {
  return {
    fetchedAt,
    source: 'open-meteo',
    timezone: 'Europe/Rome',
    utcOffsetSeconds: 7200,
    hourly: [
      {
        time: '2026-08-04T12:00:00.000Z',
        localTime: '2026-08-04T14:00',
        windKn: 14.2,
        gustKn: 19.8,
        dirDeg: 305,
        tempC: 28.4,
      },
    ],
  };
}

class FakeCacheStore implements CacheStore {
  constructor(public row: CachedRow | null = null) {}

  readonly readCalls: string[] = [];
  readonly writes: Array<{ key: string; payload: NormalizedPayload }> = [];
  failRead = false;
  failWrite = false;

  read(key: string): Promise<CachedRow | null> {
    this.readCalls.push(key);
    if (this.failRead) return Promise.reject(new Error('select boom'));
    return Promise.resolve(this.row);
  }

  write(key: string, value: NormalizedPayload): Promise<void> {
    if (this.failWrite) return Promise.reject(new Error('upsert boom'));
    this.writes.push({ key, payload: value });
    return Promise.resolve();
  }
}

interface Harness {
  deps: WeatherDeps;
  store: FakeCacheStore;
  fetched: URL[];
  logs: Array<{ message: string; detail: Record<string, unknown> }>;
}

function harness(
  respond: (url: URL) => Promise<Response>,
  store: FakeCacheStore = new FakeCacheStore(),
  now: Date = NOW,
): Harness {
  const fetched: URL[] = [];
  const logs: Array<{ message: string; detail: Record<string, unknown> }> = [];
  return {
    store,
    fetched,
    logs,
    deps: {
      db: store,
      fetchUpstream: (url: URL) => {
        fetched.push(url);
        return respond(url);
      },
      now: () => now,
      log: (message, detail) => logs.push({ message, detail }),
    },
  };
}

const OPEN_METEO_BODY = {
  utc_offset_seconds: 7200,
  timezone: 'Europe/Rome',
  hourly: {
    time: ['2026-08-04T14:00'],
    wind_speed_10m: [14.2],
    wind_gusts_10m: [19.8],
    wind_direction_10m: [305],
    temperature_2m: [28.4],
  },
};

const okUpstream = (): Promise<Response> =>
  Promise.resolve(new Response(JSON.stringify(OPEN_METEO_BODY), { status: 200 }));

const never = (): Promise<Response> => {
  throw new Error('fetchUpstream non doveva essere chiamata');
};

function get(query = 'lat=37.66&lon=12.47'): Request {
  return new Request(`https://edge.test/weather?${query}`);
}

// --- metodo e CORS (N105) ---

Deno.test('OPTIONS: preflight risponde 200 con gli header CORS, non 400', async () => {
  const h = harness(never);
  const res = await handleWeather(new Request('https://edge.test/weather', { method: 'OPTIONS' }), h.deps);

  assertEquals(res.status, 200);
  assertEquals(res.headers.get('Access-Control-Allow-Origin'), '*');
  assertStringIncludes(res.headers.get('Access-Control-Allow-Headers') ?? '', 'authorization');
  assertEquals(h.fetched.length, 0);
});

Deno.test('POST viene rifiutato con 405, non trattato come una GET', async () => {
  const h = harness(never);
  const res = await handleWeather(
    new Request('https://edge.test/weather?lat=37.66&lon=12.47', { method: 'POST' }),
    h.deps,
  );

  assertEquals(res.status, 405);
  assertEquals((await res.json()).error, 'method');
  assertEquals(h.store.readCalls.length, 0);
});

Deno.test('anche una risposta di errore porta gli header CORS', async () => {
  const h = harness(never);
  const res = await handleWeather(get('lat=37.66'), h.deps);

  assertEquals(res.status, 400);
  assertEquals(res.headers.get('Access-Control-Allow-Origin'), '*');
  assertEquals((await res.json()).error, 'missing lat/lon');
});

// --- cache hit / miss (N6) ---

Deno.test('cache fresca: 200 cached:true e nessuna fetch upstream', async () => {
  const fresh = new Date(NOW.getTime() - (CACHE_TTL_MS - 1000)).toISOString();
  const store = new FakeCacheStore({ payload: payload(fresh), fetchedAt: fresh });
  const h = harness(never, store);

  const res = await handleWeather(get(), h.deps);
  const body = await res.json();

  assertEquals(res.status, 200);
  assertEquals(body.cached, true);
  assertEquals(body.hourly.length, 1);
  assertEquals(h.store.readCalls, ['37.65:12.45']);
  assertEquals(h.fetched.length, 0);
});

Deno.test('cache scaduta: fetch upstream, upsert e 200 cached:false', async () => {
  const stale = new Date(NOW.getTime() - (CACHE_TTL_MS + 60_000)).toISOString();
  const store = new FakeCacheStore({ payload: payload(stale), fetchedAt: stale });
  const h = harness(okUpstream, store);

  const res = await handleWeather(get(), h.deps);
  const body = await res.json();

  assertEquals(res.status, 200);
  assertEquals(body.cached, false);
  assertEquals(body.hourly[0].localTime, '2026-08-04T14:00');
  assertEquals(h.fetched.length, 1);
  assertEquals(h.store.writes.length, 1);
  assertEquals(h.store.writes[0].key, '37.65:12.45');
});

Deno.test('una lettura di cache rotta viene loggata e non blocca la risposta', async () => {
  const store = new FakeCacheStore();
  store.failRead = true;
  const h = harness(okUpstream, store);

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 200);
  assertEquals(h.fetched.length, 1);
  assertEquals(h.logs.map((l) => l.message), ['weather_cache select failed']);
});

Deno.test('un upsert rotto viene loggato ma il dato appena preso si serve comunque', async () => {
  const store = new FakeCacheStore();
  store.failWrite = true;
  const h = harness(okUpstream, store);

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 200);
  assertEquals((await res.json()).cached, false);
  assertEquals(h.logs.map((l) => l.message), ['weather_cache upsert failed']);
});

// --- fallimenti upstream: log + reason (N207) ---

Deno.test('upstream 500: 502 con reason "status" e una riga di log con lo status', async () => {
  const h = harness(() => Promise.resolve(new Response('boom', { status: 500 })));

  const res = await handleWeather(get(), h.deps);
  const body = await res.json();

  assertEquals(res.status, 502);
  assertEquals(body.error, 'upstream');
  assertEquals(body.reason, 'status');
  assertEquals(h.logs.length, 1);
  assertEquals(h.logs[0].message, 'weather upstream failed');
  assertEquals(h.logs[0].detail.status, 500);
  assertEquals(h.logs[0].detail.key, '37.65:12.45');
});

Deno.test('fetch che lancia: 502 reason "fetch" con il messaggio nel log', async () => {
  const h = harness(() => Promise.reject(new Error('connection reset')));

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals((await res.json()).reason, 'fetch');
  assertStringIncludes(String(h.logs[0].detail.message), 'connection reset');
});

Deno.test('body non-JSON: 502 reason "json"', async () => {
  const h = harness(() => Promise.resolve(new Response('<html>502</html>', { status: 200 })));

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals((await res.json()).reason, 'json');
  assertEquals(h.logs[0].detail.reason, 'json');
});

Deno.test('campo Open-Meteo rinominato: 502 reason "mapping", mai un payload inventato', async () => {
  const h = harness(() =>
    Promise.resolve(
      new Response(
        JSON.stringify({ utc_offset_seconds: 7200, timezone: 'Europe/Rome', hourly: {} }),
        { status: 200 },
      ),
    ),
  );

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals((await res.json()).reason, 'mapping');
  assertEquals(h.store.writes.length, 0);
});
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
deno test supabase/functions/weather/
```
Atteso: `error: Module not found "file:///…/supabase/functions/weather/handler.ts"` — `handler.ts` non esiste ancora; `lib_test.ts` resta verde.

- [ ] **Step 3: Implementazione minima**

Nuovo file `supabase/functions/weather/handler.ts`:

```ts
// Orchestrazione della Edge Function `weather`, estratta da index.ts per
// poterla provare con `deno test` (N6): qui dentro non c'è `createClient`,
// non c'è `fetch` globale, non c'è `Deno.env` — ogni I/O passa da
// `WeatherDeps`. index.ts costruisce le dipendenze reali e non fa altro.
import {
  cacheKey,
  isFresh,
  mapOpenMeteoResponse,
  validateCoords,
  type NormalizedPayload,
  type OpenMeteoResponse,
} from './lib.ts';

export const OPEN_METEO_URL = 'https://api.open-meteo.com/v1/forecast';

// L'app nativa non ha bisogno di CORS, ma un preflight da browser (pagina di
// debug, test manuale, futuro target web) arriva come OPTIONS senza lat/lon e
// oggi si prendeva un 400 da `validateCoords` (N105). Gli header stanno su
// OGNI risposta, errori compresi: un 502 senza CORS in un browser diventa un
// generico "network error" senza status leggibile.
export const corsHeaders: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Access-Control-Max-Age': '86400',
};

/** Riga di `weather_cache` già normalizzata in camelCase dall'adapter. */
export interface CachedRow {
  payload: unknown;
  fetchedAt: string;
}

/**
 * Accesso a `weather_cache`. Entrambi i metodi possono lanciare: la cache è
 * best-effort e il handler logga e prosegue, ma un fallimento silenzioso la
 * disattiverebbe di fatto senza lasciare traccia.
 */
export interface CacheStore {
  read(key: string): Promise<CachedRow | null>;
  write(key: string, payload: NormalizedPayload): Promise<void>;
}

/**
 * Log strutturato iniettabile. In produzione è `console.error` (i log della
 * Edge Function finiscono nella dashboard Supabase); nei test è un array su
 * cui asserire, così «il 502 dice perché» smette di essere una promessa e
 * diventa un test (N207).
 */
export type WeatherLog = (message: string, detail: Record<string, unknown>) => void;

export interface WeatherDeps {
  db: CacheStore;
  fetchUpstream: (url: URL) => Promise<Response>;
  now: () => Date;
  log: WeatherLog;
}

export function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

export function buildForecastUrl(lat: number, lon: number): URL {
  const url = new URL(OPEN_METEO_URL);
  url.searchParams.set('latitude', String(lat));
  url.searchParams.set('longitude', String(lon));
  url.searchParams.set(
    'hourly',
    'wind_speed_10m,wind_gusts_10m,wind_direction_10m,temperature_2m',
  );
  url.searchParams.set('wind_speed_unit', 'kn');
  url.searchParams.set('forecast_days', '3');
  url.searchParams.set('timezone', 'auto');
  return url;
}

export async function handleWeather(req: Request, deps: WeatherDeps): Promise<Response> {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (req.method !== 'GET') {
    return jsonResponse({ error: 'method', reason: `${req.method} non supportato` }, 405);
  }

  const url = new URL(req.url);
  const validation = validateCoords(url.searchParams.get('lat'), url.searchParams.get('lon'));
  if (!validation.ok) {
    return jsonResponse({ error: validation.error }, 400);
  }
  const { lat, lon } = validation.value;
  const key = cacheKey(lat, lon);
  const now = deps.now();

  let cached: CachedRow | null = null;
  try {
    cached = await deps.db.read(key);
  } catch (e) {
    deps.log('weather_cache select failed', { key, message: String(e) });
  }

  if (cached && isFresh(cached.fetchedAt, now)) {
    return jsonResponse({ ...(cached.payload as NormalizedPayload), cached: true }, 200);
  }

  // Ogni ramo di fallimento passa da qui: la causa finisce sia nei log del
  // progetto sia nel corpo della risposta come `reason`, così un 502 non è
  // più indistinguibile da un altro.
  const fail = (reason: string, detail: Record<string, unknown>): Response => {
    deps.log('weather upstream failed', { key, reason, ...detail });
    return jsonResponse({ error: 'upstream', reason }, 502);
  };

  let upstream: Response;
  try {
    upstream = await deps.fetchUpstream(buildForecastUrl(lat, lon));
  } catch (e) {
    return fail('fetch', { message: String(e) });
  }
  if (!upstream.ok) {
    return fail('status', { status: upstream.status });
  }

  let raw: OpenMeteoResponse;
  try {
    raw = await upstream.json();
  } catch (e) {
    return fail('json', { message: String(e) });
  }

  let normalized: NormalizedPayload;
  try {
    normalized = mapOpenMeteoResponse(raw);
  } catch (e) {
    // Risposta upstream inattesa/malformata: mai un payload inventato.
    return fail('mapping', { message: String(e) });
  }

  try {
    await deps.db.write(key, normalized);
  } catch (e) {
    // Cache best-effort: il dato appena ottenuto si serve comunque.
    deps.log('weather_cache upsert failed', { key, message: String(e) });
  }

  return jsonResponse({ ...normalized, cached: false }, 200);
}
```

`supabase/functions/weather/index.ts` — sostituire l'intero file (righe 1-108):

```ts
// Edge Function `weather`: proxy Open-Meteo con cache su `weather_cache`
// (TTL 30 min, chiave lat/lon arrotondati a 0.05°). Qui vivono SOLO le
// dipendenze reali — client Supabase service_role, fetch, orologio, log:
// tutta l'orchestrazione sta in handler.ts, provata con `deno test` (N6).
// `verify_jwt = true` è dichiarato esplicitamente in supabase/config.toml.
import { createClient, type SupabaseClient } from 'jsr:@supabase/supabase-js@2';

import {
  handleWeather,
  jsonResponse,
  type CachedRow,
  type CacheStore,
} from './handler.ts';
import type { NormalizedPayload } from './lib.ts';

// Adapter su `weather_cache`: traduce le colonne snake_case nel `CachedRow`
// del handler e trasforma l'errore PostgREST in un throw, che il handler
// logga e assorbe (cache best-effort).
function cacheStore(client: SupabaseClient): CacheStore {
  return {
    async read(key: string): Promise<CachedRow | null> {
      const { data, error } = await client
        .from('weather_cache')
        .select('payload, fetched_at')
        .eq('cache_key', key)
        .maybeSingle();
      if (error) throw new Error(error.message);
      if (!data) return null;
      return { payload: data.payload, fetchedAt: data.fetched_at as string };
    },
    async write(key: string, payload: NormalizedPayload): Promise<void> {
      const { error } = await client
        .from('weather_cache')
        .upsert(
          { cache_key: key, payload, fetched_at: payload.fetchedAt },
          { onConflict: 'cache_key' },
        );
      if (error) throw new Error(error.message);
    },
  };
}

Deno.serve((req: Request) => {
  // Env iniettate automaticamente dalla piattaforma Supabase per ogni Edge
  // Function: service_role, MAI esposta al client Flutter (serve solo qui,
  // lato server, per bypassare RLS su weather_cache).
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !serviceRoleKey) {
    return Promise.resolve(jsonResponse({ error: 'server misconfigured' }, 500));
  }
  const client = createClient(supabaseUrl, serviceRoleKey);
  return handleWeather(req, {
    db: cacheStore(client),
    fetchUpstream: (url: URL) => fetch(url.toString()),
    now: () => new Date(),
    log: (message, detail) => console.error(message, JSON.stringify(detail)),
  });
});
```

`supabase/config.toml` — inserire dopo la riga 384 (`deno_version = 2`), prima del commento `# [edge_runtime.secrets]`:

```toml

# La function `weather` è chiamata solo dall'app con la sessione/anon key:
# verify_jwt resta ON. Era già il default, ma non essendo dichiarato non c'era
# modo di accorgersi di un cambio di default della CLI (N207). Il preflight
# OPTIONS non porta Authorization e il gateway lo lascia passare: la gestione
# CORS vive in handler.ts.
[functions.weather]
verify_jwt = true
```

`DEPLOY.md` — appendere in fondo al file (dopo la riga 146):

~~~markdown

## Edge Functions

Il deploy delle function è indipendente da quello dell'app: l'IPA non le
contiene, girano su Supabase. Vanno ripubblicate a mano ogni volta che si
tocca qualcosa sotto `supabase/functions/`.

```bash
supabase login                     # una volta per macchina
supabase functions deploy weather --project-ref "$SUPABASE_PROJECT_REF"
```

`SUPABASE_PROJECT_REF` sta nel `.env` della repo (lo stesso che legge
`tool/db.sh`). Prima di pubblicare:

```bash
deno test supabase/functions/weather/
```

Le migration del database sono un passo separato:

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' -f supabase/migrations/<file>.sql -c 'rollback'
tool/db.sh push
```

Ordine quando un task cambia sia schema sia function: prima `tool/db.sh push`,
poi `supabase functions deploy` — la function nuova può contare su una tabella
nuova, quella vecchia non deve dipendere da una tabella che non c'è ancora.
~~~

- [ ] **Step 4: Esegui e verifica che passi**

```
deno test supabase/functions/weather/
deno check supabase/functions/weather/index.ts
```
Atteso: `deno test` verde su `lib_test.ts` (i casi esistenti, invariati) più i 12 casi nuovi di `handler_test.ts`; `deno check` senza errori di tipo su `index.ts` (che ora importa `handler.ts`).

- [ ] **Step 5: Commit**

```
git add supabase/functions/weather/handler.ts supabase/functions/weather/handler_test.ts supabase/functions/weather/index.ts supabase/config.toml DEPLOY.md
git commit -m "refactor(weather): handler testabile, CORS/metodo e log strutturato

Estrae handleWeather(req, deps) in handler.ts: cache, fetch, orologio e log
passano da WeatherDeps, quindi deno test copre finalmente cache hit/miss,
502 e upsert best-effort (N6). Aggiunge OPTIONS/405 e header CORS su ogni
risposta (N105), una reason su ogni 502 con la riga di log corrispondente,
[functions.weather] verify_jwt = true in config.toml e la sezione Edge
Functions in DEPLOY.md (N207).

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.11: `mapOpenMeteoResponse` — validazione strutturale del payload upstream e coordinate arrotondate

**Chiude:** A81, N251
**Files:**
- Modify: `supabase/functions/weather/lib.ts:104-117` (`mapOpenMeteoResponse`, nella forma lasciata da E1.8)
- Modify: `supabase/functions/weather/handler.ts` (`buildForecastUrl`, creata in E8.10)
- Test: `supabase/functions/weather/lib_test.ts:128-135` (fixture `hourly` vuoto da aggiornare) + 5 casi nuovi; `supabase/functions/weather/handler_test.ts` (2 casi nuovi)
**Interfaces:**
- Consumes: da **E8.10** `buildForecastUrl(lat, lon): URL`, `handleWeather(req, deps)`, `harness(...)`/`get(...)` di `handler_test.ts`. Da **E1.8** il corpo di `mapOpenMeteoResponse` che già scarta le singole ore con un campo non finito (`finiteOrNull`) e popola `localTime`/`tempC`/`timezone`/`utcOffsetSeconds`; `roundCoord(value): number` è già esportata da `lib.ts:21`.
- Produces: `mapOpenMeteoResponse` che **lancia** `Error('malformed hourly: …')` invece di normalizzare un payload avvelenato — contratto su cui conta `handleWeather` per rispondere 502 (reason `mapping`) senza scrivere in cache; `buildForecastUrl` che inoltra a Open-Meteo le coordinate arrotondate a 0.05°, cioè esattamente il punto a cui la cache key è associata.

- [ ] **Step 1: Scrivi il test che fallisce**

`supabase/functions/weather/lib_test.ts` — sostituire il caso `mapOpenMeteoResponse gestisce hourly vuoto` (righe 128-135, la fixture non ha `timezone` e con la validazione nuova lancerebbe) con questo, e aggiungere i quattro successivi:

```ts
Deno.test('mapOpenMeteoResponse gestisce hourly vuoto', () => {
  const raw = {
    utc_offset_seconds: 0,
    timezone: 'GMT',
    hourly: { time: [], wind_speed_10m: [], wind_gusts_10m: [], wind_direction_10m: [] },
  };
  const result = mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z');
  assertEquals(result.hourly, []);
});

Deno.test('mapOpenMeteoResponse: una serie non-array fa fallire tutto invece di produrre NaN (A81)', () => {
  const raw = {
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-08-04T14:00'],
      wind_speed_10m: 14.2, // upstream cambia forma: scalare invece di array
      wind_gusts_10m: [19.8],
      wind_direction_10m: [305],
    },
  } as unknown as OpenMeteoResponse;

  assertThrows(
    () => mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z'),
    Error,
    'wind_speed_10m',
  );
});

Deno.test('mapOpenMeteoResponse: serie più corta di time => throw, mai indici disallineati (A81)', () => {
  const raw = {
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-08-04T14:00', '2026-08-04T15:00', '2026-08-04T16:00'],
      wind_speed_10m: [14.2, 15.0, 15.4],
      wind_gusts_10m: [19.8, 20.1],
      wind_direction_10m: [305, 310, 312],
    },
  } as unknown as OpenMeteoResponse;

  assertThrows(
    () => mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z'),
    Error,
    'wind_gusts_10m',
  );
});

Deno.test('mapOpenMeteoResponse: se NESSUNA ora è utilizzabile lancia invece di restituire un payload vuoto (A81)', () => {
  const raw = {
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-08-04T14:00', '2026-08-04T15:00'],
      wind_speed_10m: [null, null],
      wind_gusts_10m: [19.8, 20.1],
      wind_direction_10m: [305, 310],
    },
  } as unknown as OpenMeteoResponse;

  assertThrows(
    () => mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z'),
    Error,
    'nessuna ora utilizzabile',
  );
});

Deno.test('mapOpenMeteoResponse: timezone/offset assenti => throw (il client conta su di essi)', () => {
  const raw = {
    hourly: {
      time: ['2026-08-04T14:00'],
      wind_speed_10m: [14.2],
      wind_gusts_10m: [19.8],
      wind_direction_10m: [305],
    },
  } as unknown as OpenMeteoResponse;

  assertThrows(() => mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z'), Error, 'timezone');
});
```

(in cima a `lib_test.ts` aggiungere `assertThrows` all'import da `jsr:@std/assert@1`; `OpenMeteoResponse` è già importata da E1.8.)

`supabase/functions/weather/handler_test.ts` — aggiungere in fondo:

```ts
// --- coordinate inoltrate upstream (N251) ---

Deno.test('upstream riceve le coordinate arrotondate a 0.05°, non quelle grezze', async () => {
  const h = harness(okUpstream);

  await handleWeather(get('lat=37.66123&lon=12.47987'), h.deps);

  assertEquals(h.fetched.length, 1);
  assertEquals(h.fetched[0].searchParams.get('latitude'), '37.65');
  assertEquals(h.fetched[0].searchParams.get('longitude'), '12.50');
  assertEquals(h.store.readCalls, ['37.65:12.50']);
});

Deno.test('due punti nella stessa cella producono la stessa URL upstream', async () => {
  const a = harness(okUpstream);
  const b = harness(okUpstream);

  await handleWeather(get('lat=37.66&lon=12.47'), a.deps);
  await handleWeather(get('lat=37.6499&lon=12.4501'), b.deps);

  assertEquals(a.fetched[0].toString(), b.fetched[0].toString());
});

// --- payload upstream malformato non finisce in cache (A81) ---

Deno.test('serie disallineate: 502 reason "mapping" e cache non scritta', async () => {
  const h = harness(() =>
    Promise.resolve(
      new Response(
        JSON.stringify({
          utc_offset_seconds: 7200,
          timezone: 'Europe/Rome',
          hourly: {
            time: ['2026-08-04T14:00', '2026-08-04T15:00'],
            wind_speed_10m: [14.2],
            wind_gusts_10m: [19.8, 20.1],
            wind_direction_10m: [305, 310],
          },
        }),
        { status: 200 },
      ),
    ),
  );

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals((await res.json()).reason, 'mapping');
  assertEquals(h.store.writes.length, 0);
  assertStringIncludes(String(h.logs[0].detail.message), 'wind_speed_10m');
});
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
deno test supabase/functions/weather/
```
Atteso: i cinque casi nuovi di `lib_test.ts` falliscono con `Expected function to throw, but it did not throw.` (oggi la serie scalare produce `windKn: undefined`, la serie corta produce indici `undefined` scartati in silenzio, il payload tutto-null produce `hourly: []`); in `handler_test.ts` fallisce `values are not equal: actual: "37.66123", expected: "37.65"` e il caso «serie disallineate» con `actual: 200, expected: 502`.

- [ ] **Step 3: Implementazione minima**

`supabase/functions/weather/lib.ts` — sostituire il corpo di `mapOpenMeteoResponse` (la versione lasciata da E1.8) con:

```ts
/** Serie oraria valida = array della stessa lunghezza di `time`. */
function requireAlignedSeries(value: unknown, name: string, length: number): void {
  if (!Array.isArray(value)) {
    throw new Error(`malformed hourly: ${name} non è un array`);
  }
  if (value.length !== length) {
    throw new Error(`malformed hourly: ${name} ha ${value.length} valori, time ne ha ${length}`);
  }
}

/**
 * Mappa la risposta Open-Meteo nel formato normalizzato del contratto.
 *
 * Due livelli di difesa, entrambi necessari:
 * 1. **strutturale** — se una serie manca, non è un array o ha lunghezza
 *    diversa da `time`, si lancia. Indicizzare serie disallineate produrrebbe
 *    `undefined` assegnati a campi `number`: TypeScript non se ne accorge a
 *    runtime, il payload finirebbe in cache e per 30 minuti ogni client di
 *    quello spot vedrebbe «Meteo non disponibile» (A81).
 * 2. **per riga** — una singola ora con un valore non finito viene scartata,
 *    non riempita con uno zero (E1.8). Ma se dopo lo scarto non resta NULLA
 *    mentre `time` aveva righe, la risposta upstream è da buttare: meglio un
 *    502 (che il client ritenta) di un payload vuoto messo in cache.
 *
 * Il throw è il contratto su cui conta `handleWeather`: risponde 502 con
 * `reason: 'mapping'` e **non** scrive in cache.
 */
export function mapOpenMeteoResponse(
  data: OpenMeteoResponse,
  fetchedAt: string = new Date().toISOString(),
): NormalizedPayload {
  const block = (data as { hourly?: OpenMeteoHourly }).hourly;
  if (!block || typeof block !== 'object') {
    throw new Error('malformed hourly: blocco `hourly` assente');
  }
  const { time, wind_speed_10m, wind_gusts_10m, wind_direction_10m, temperature_2m } = block;
  if (!Array.isArray(time)) {
    throw new Error('malformed hourly: time non è un array');
  }
  requireAlignedSeries(wind_speed_10m, 'wind_speed_10m', time.length);
  requireAlignedSeries(wind_gusts_10m, 'wind_gusts_10m', time.length);
  requireAlignedSeries(wind_direction_10m, 'wind_direction_10m', time.length);
  // La temperatura è opzionale (l'abbiamo aggiunta noi alla query): se c'è
  // dev'essere allineata, se manca del tutto ogni `tempC` resta null.
  if (temperature_2m !== undefined) {
    requireAlignedSeries(temperature_2m, 'temperature_2m', time.length);
  }
  if (typeof data.timezone !== 'string' || !Number.isFinite(data.utc_offset_seconds)) {
    throw new Error('malformed hourly: timezone/utc_offset_seconds assenti o non validi');
  }

  const hourly: NormalizedHourly[] = [];
  for (let i = 0; i < time.length; i++) {
    const localTime = time[i];
    const windKn = finiteOrNull(wind_speed_10m[i]);
    const gustKn = finiteOrNull(wind_gusts_10m[i]);
    const dirDeg = finiteOrNull(wind_direction_10m[i]);
    if (typeof localTime !== 'string' || windKn === null || gustKn === null || dirDeg === null) {
      continue;
    }
    hourly.push({
      time: localNaiveToUtcIso(localTime, data.utc_offset_seconds),
      localTime,
      windKn,
      gustKn,
      dirDeg,
      tempC: finiteOrNull(temperature_2m?.[i]),
    });
  }
  if (hourly.length === 0 && time.length > 0) {
    throw new Error('malformed hourly: nessuna ora utilizzabile su ' + time.length);
  }
  return {
    fetchedAt,
    source: 'open-meteo',
    timezone: data.timezone,
    utcOffsetSeconds: data.utc_offset_seconds,
    hourly,
  };
}
```

`supabase/functions/weather/handler.ts` — sostituire `buildForecastUrl` e aggiungere `roundCoord` all'import da `./lib.ts`:

```ts
export function buildForecastUrl(lat: number, lon: number): URL {
  const url = new URL(OPEN_METEO_URL);
  // Stessa griglia della cache key (0.05° ≈ 5 km). Inoltrare le coordinate
  // grezze contraddiceva l'anonimizzazione dichiarata in cima al file e, di
  // fatto, imponeva a tutta la cella il punto esatto del primo chiamante
  // (N251). Oggi il client manda coordinate di spot pubblici, ma la fase 3
  // ("spot vicini", alert vento) manderà la posizione dell'utente.
  url.searchParams.set('latitude', roundCoord(lat).toFixed(2));
  url.searchParams.set('longitude', roundCoord(lon).toFixed(2));
  url.searchParams.set(
    'hourly',
    'wind_speed_10m,wind_gusts_10m,wind_direction_10m,temperature_2m',
  );
  url.searchParams.set('wind_speed_unit', 'kn');
  url.searchParams.set('forecast_days', '3');
  url.searchParams.set('timezone', 'auto');
  return url;
}
```

- [ ] **Step 4: Esegui e verifica che passi**

```
deno test supabase/functions/weather/
deno check supabase/functions/weather/index.ts
```
Atteso: tutti i casi verdi, compresi quelli di E1.8 (`scarta le ore con un campo mancante` continua a passare: 3 serie di lunghezza 3, una sola ora scartata) e `temperature_2m assente => tempC null` (serie `undefined`, quindi nessun controllo di allineamento).

- [ ] **Step 5: Commit**

```
git add supabase/functions/weather/lib.ts supabase/functions/weather/lib_test.ts supabase/functions/weather/handler.ts supabase/functions/weather/handler_test.ts
git commit -m "fix(weather): valida la forma della risposta Open-Meteo e arrotonda le coordinate upstream

mapOpenMeteoResponse controlla che ogni serie oraria sia un array allineato a
time e che timezone/offset esistano, e lancia se dopo lo scarto per riga non
resta alcuna ora: un null upstream non produce più un payload con campi
undefined servito dalla cache per 30 minuti (A81). buildForecastUrl inoltra a
Open-Meteo le coordinate arrotondate a 0.05°, le stesse a cui la cache key è
associata (N251).

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.12: Fuso dello spot DST-aware — offset ricalcolato per ogni riga, non uno scalare per 72 ore

**Chiude:** A109
**Files:**
- Modify: `supabase/functions/weather/lib.ts:90-102` (`localNaiveToUtcIso`) e la chiamata dentro `mapOpenMeteoResponse` (forma lasciata da E8.11)
- Test: `supabase/functions/weather/lib_test.ts` (4 casi nuovi in fondo)
**Interfaces:**
- Consumes: da **E1.8** `NormalizedHourly.localTime` (la stringa naive dello spot propagata per riga) e `OpenMeteoResponse.timezone`; da **E8.11** la validazione che garantisce `typeof data.timezone === 'string'` prima del mapping.
- Produces: `tzOffsetSeconds(timeZone: string, utcMs: number): number | null` esportata da `lib.ts`; `localNaiveToUtcIso(localTime: string, utcOffsetSeconds: number, timeZone?: string): string` con la firma allargata (terzo parametro opzionale, fallback all'offset scalare quando la tz è assente o sconosciuta). Il campo `time` del payload diventa l'istante UTC vero anche a cavallo di una transizione DST; `localTime` resta il riferimento per etichette e bucket lato client (E1.8).

- [ ] **Step 1: Scrivi il test che fallisce**

`supabase/functions/weather/lib_test.ts` — aggiungere in fondo (e aggiungere `tzOffsetSeconds` all'import da `./lib.ts`):

```ts
// --- fuso dello spot e DST (A109) ---

Deno.test('tzOffsetSeconds segue la transizione DST e tollera una tz sconosciuta', () => {
  // Domenica 25 ottobre 2026: l'Europa torna all'ora solare alle 03:00
  // locali, cioè alle 01:00 UTC.
  assertEquals(tzOffsetSeconds('Europe/Rome', Date.parse('2026-10-25T00:00:00Z')), 7200);
  assertEquals(tzOffsetSeconds('Europe/Rome', Date.parse('2026-10-25T02:00:00Z')), 3600);
  assertEquals(tzOffsetSeconds('America/Fortaleza', Date.parse('2026-08-04T12:00:00Z')), -10800);
  assertEquals(tzOffsetSeconds('Not/AZone', Date.parse('2026-10-25T02:00:00Z')), null);
});

Deno.test('localNaiveToUtcIso usa la tz IANA quando c\'è, l\'offset scalare quando manca', () => {
  // 14:00 del 25/10 sono CET (+1): l'offset scalare +2, catturato al momento
  // della richiesta di sabato, darebbe un'ora in meno.
  assertEquals(localNaiveToUtcIso('2026-10-25T14:00', 7200, 'Europe/Rome'), '2026-10-25T13:00:00.000Z');
  assertEquals(localNaiveToUtcIso('2026-10-25T14:00', 7200), '2026-10-25T12:00:00.000Z');
  assertEquals(localNaiveToUtcIso('2026-10-25T14:00', 7200, 'Not/AZone'), '2026-10-25T12:00:00.000Z');
});

Deno.test('mapOpenMeteoResponse: la fine del DST non sposta le ore successive (A109)', () => {
  const raw = {
    // Offset catturato da Open-Meteo al momento della richiesta (sabato,
    // ancora ora legale): vale solo per le prime ore della finestra.
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-10-25T01:00', '2026-10-25T14:00', '2026-10-26T09:00'],
      wind_speed_10m: [12, 18, 14],
      wind_gusts_10m: [15, 24, 19],
      wind_direction_10m: [270, 280, 290],
      temperature_2m: [16, 19, 15],
    },
  };
  const result = mapOpenMeteoResponse(raw, '2026-10-24T09:00:00.000Z');

  assertEquals(result.hourly.map((h) => h.time), [
    '2026-10-24T23:00:00.000Z', // 01:00 CEST (+2), prima della transizione
    '2026-10-25T13:00:00.000Z', // 14:00 CET  (+1), dopo la transizione
    '2026-10-26T08:00:00.000Z', // 09:00 CET  (+1)
  ]);
  // Le etichette locali restano quelle di Open-Meteo, già DST-aware.
  assertEquals(result.hourly.map((h) => h.localTime), [
    '2026-10-25T01:00',
    '2026-10-25T14:00',
    '2026-10-26T09:00',
  ]);
});

Deno.test('mapOpenMeteoResponse: fuori dalle transizioni il risultato è identico a prima', () => {
  const raw = {
    utc_offset_seconds: 7200,
    timezone: 'Europe/Rome',
    hourly: {
      time: ['2026-08-04T14:00', '2026-08-04T15:00'],
      wind_speed_10m: [14.2, 15.0],
      wind_gusts_10m: [19.8, 20.1],
      wind_direction_10m: [305, 310],
      temperature_2m: [28.4, 27.9],
    },
  };
  const result = mapOpenMeteoResponse(raw, '2026-08-04T10:00:00.000Z');

  assertEquals(result.hourly.map((h) => h.time), [
    '2026-08-04T12:00:00.000Z',
    '2026-08-04T13:00:00.000Z',
  ]);
});
```

(aggiungere `localNaiveToUtcIso` e `tzOffsetSeconds` all'import da `./lib.ts` in cima al file di test.)

- [ ] **Step 2: Esegui e verifica che fallisca**

```
deno test supabase/functions/weather/lib_test.ts
```
Atteso: fallimento in compilazione — `Module '"./lib.ts"' has no exported member 'tzOffsetSeconds'` e `has no exported member 'localNaiveToUtcIso'` (oggi è una funzione modulo-privata, `lib.ts:98`). Dopo l'export ma prima del fix, il caso DST fallisce con `actual: "2026-10-25T12:00:00.000Z", expected: "2026-10-25T13:00:00.000Z"`.

- [ ] **Step 3: Implementazione minima**

`supabase/functions/weather/lib.ts` — sostituire `localNaiveToUtcIso` (righe 90-102) con:

```ts
/**
 * Offset in secondi della timezone IANA `timeZone` **in quell'istante**.
 * `Intl.DateTimeFormat` con `timeZone` formatta l'istante nel fuso richiesto:
 * reinterpretando quei campi come se fossero UTC e sottraendo l'istante di
 * partenza si ottiene l'offset del momento, DST inclusa. `null` quando la tz
 * non è riconosciuta dal runtime: il chiamante ricade sull'offset scalare.
 */
export function tzOffsetSeconds(timeZone: string, utcMs: number): number | null {
  let parts: Intl.DateTimeFormatPart[];
  try {
    parts = new Intl.DateTimeFormat('en-US', {
      timeZone,
      hourCycle: 'h23',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    }).formatToParts(new Date(utcMs));
  } catch {
    // Unica eccezione alla regola "mai un catch muto": qui il fallimento è
    // l'informazione (tz sconosciuta) e il chiamante la gestisce.
    return null;
  }
  const field = (type: string): number => Number(parts.find((p) => p.type === type)?.value);
  const hour = field('hour') === 24 ? 0 : field('hour'); // alcuni runtime rendono mezzanotte come 24
  const asUtc = Date.UTC(
    field('year'),
    field('month') - 1,
    field('day'),
    hour,
    field('minute'),
    field('second'),
  );
  if (!Number.isFinite(asUtc)) return null;
  return Math.round((asUtc - utcMs) / 1000);
}

/**
 * `timezone=auto` in Open-Meteo restituisce orari locali dello spot SENZA
 * offset nell'ISO (es. "2026-10-25T14:00"). Interpretando la stringa naive
 * come se fosse UTC otteniamo lo stesso valore di orologio del locale;
 * sottraendo l'offset arriviamo all'istante UTC (locale = UTC + offset).
 *
 * L'offset però non può essere lo scalare `utc_offset_seconds`: vale al
 * momento della richiesta, mentre la finestra è di 3 giorni e può contenere
 * una transizione DST — dopo la quale ogni ora risulterebbe etichettata
 * un'ora prima del reale (A109). Con la tz IANA l'offset si ricalcola per
 * ogni riga. Due iterazioni bastano: l'offset dipende dall'istante che
 * stiamo cercando, quindi si parte dalla stima con l'offset noto e si itera
 * fino al punto fisso, raggiunto in ≤2 passi per qualunque transizione
 * reale. Nell'ora "doppia" del ritorno all'ora solare (02:00 esiste due
 * volte) si sceglie deterministicamente la prima occorrenza.
 */
export function localNaiveToUtcIso(
  localTime: string,
  utcOffsetSeconds: number,
  timeZone?: string,
): string {
  const asIfUtc = new Date(`${localTime}:00Z`).getTime();
  if (Number.isNaN(asIfUtc)) {
    throw new Error(`malformed hourly: time "${localTime}" non parsabile`);
  }
  const scalar = (): string => new Date(asIfUtc - utcOffsetSeconds * 1000).toISOString();
  if (!timeZone) return scalar();

  let guess = asIfUtc - utcOffsetSeconds * 1000;
  for (let i = 0; i < 2; i++) {
    const offset = tzOffsetSeconds(timeZone, guess);
    if (offset === null) return scalar();
    const next = asIfUtc - offset * 1000;
    if (next === guess) break;
    guess = next;
  }
  return new Date(guess).toISOString();
}
```

e nel corpo di `mapOpenMeteoResponse` (E8.11) passare la timezone:

```ts
      time: localNaiveToUtcIso(localTime, data.utc_offset_seconds, data.timezone),
```

- [ ] **Step 4: Esegui e verifica che passi**

```
deno test supabase/functions/weather/
deno check supabase/functions/weather/index.ts
```
Atteso: verde. I casi di E1.8 sullo Stagnone in agosto (`2026-08-04T14:00` → `12:00Z`) e su UTC-5 restano invariati: fuori dalle transizioni la tz IANA dà lo stesso offset dello scalare; il caso a UTC-5 usa una fixture senza `timezone`, quindi passa dal ramo scalare.

- [ ] **Step 5: Commit**

```
git add supabase/functions/weather/lib.ts supabase/functions/weather/lib_test.ts
git commit -m "fix(weather): converte ogni ora con la timezone IANA dello spot, non con un offset scalare

Con forecast_days=3 la finestra può contenere una transizione DST: applicare
l'unico utc_offset_seconds a tutte le 72 ore etichettava un'ora prima del
reale tutto ciò che veniva dopo la transizione, e la best window slittava di
conseguenza (A109). tzOffsetSeconds ricava l'offset del momento via
Intl.DateTimeFormat e localNaiveToUtcIso itera fino al punto fisso, con
fallback all'offset scalare se la tz manca o è sconosciuta.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.13: Timeout upstream/client e fallback sulla cache stantia invece del 502

**Chiude:** A79, A80
**Files:**
- Modify: `supabase/functions/weather/lib.ts:18` (`CACHE_TTL_MS` + nuova `STALE_TTL_MS`), `:69-74` (`isFresh` con `ttlMs`)
- Modify: `supabase/functions/weather/handler.ts` (`fail` → `failOrStale`, creata in E8.10)
- Modify: `supabase/functions/weather/index.ts` (`fetchUpstream` con `AbortSignal.timeout`)
- Modify: `lib/data/community/weather_providers.dart:24-46` (`WeatherPayload`/`SupabaseWeatherApi.fetchHourly`), `:52-64` (`WeatherSnapshot`), `:101-182` (`fetch`/`_map`) — nella forma lasciata da E1.8
- Modify: `lib/domain/weather_utils.dart:93` (nuova `staleWeatherCaption`)
- Modify: `lib/ui/screens/spot/spot_screen.dart:174` (parametro `staleMinutes`), `:307-322` (`_NowHeroCard` campo + caption)
- Modify: `lib/ui/screens/home/home_screen.dart:400-410` (caption gust del `_SpotBand`)
- Test: `supabase/functions/weather/lib_test.ts` (2 casi nuovi), `supabase/functions/weather/handler_test.ts` (4 casi nuovi), `test/data/weather_providers_test.dart` (3 casi nuovi), `test/ui/spot_test.dart:32-38` (`_FakeWeatherApi`), `:170-187` (`onlineOverrides`) + 1 caso nuovo
**Interfaces:**
- Consumes: da **E8.10** `WeatherDeps`/`CachedRow`/`handleWeather`/`harness(...)`; da **E1.8** `class WeatherPayload`, `WeatherApi.fetchHourly({required double lat, required double lon}) → Future<WeatherPayload>`, `WeatherRepository.fetch(String) → Future<WeatherSnapshot?>` con cache dei rows e `weatherProvider` che rilancia l'errore.
- Produces: `STALE_TTL_MS = 6 * 60 * 60 * 1000` e `isFresh(fetchedAtIso, now?, ttlMs?)` in `lib.ts`; risposta `200 {..., cached: true, stale: true}` quando l'upstream è giù ma la cache ha meno di 6 ore; `WeatherPayload({required hourly, required utcOffsetSeconds, timezone, stale = false, fetchedAt})`; `WeatherSnapshot.staleMinutes` (`int?`, non-null solo su dato stantio); `String staleWeatherCaption(int minutes)` in `lib/domain/weather_utils.dart`.

**Prerequisito [UTENTE]:** `supabase functions deploy weather --project-ref "$SUPABASE_PROJECT_REF"` per attivare timeout e fallback lato server. Il client non dipende dal deploy: `stale`/`fetchedAt` assenti nel payload significano semplicemente `staleMinutes == null`, cioè il comportamento odierno.

- [ ] **Step 1: Scrivi il test che fallisce**

`supabase/functions/weather/lib_test.ts` — aggiungere dopo il gruppo `isFresh`:

```ts
Deno.test('isFresh con ttl esplicito: la finestra "stale" è 6 ore', () => {
  const now = new Date('2026-08-04T12:00:00Z');
  const twoHoursAgo = new Date(now.getTime() - 2 * 60 * 60 * 1000).toISOString();
  const sevenHoursAgo = new Date(now.getTime() - 7 * 60 * 60 * 1000).toISOString();

  assertEquals(isFresh(twoHoursAgo, now), false, 'fuori dal TTL di 30 min');
  assertEquals(isFresh(twoHoursAgo, now, STALE_TTL_MS), true, 'ancora servibile come stale');
  assertEquals(isFresh(sevenHoursAgo, now, STALE_TTL_MS), false);
});

Deno.test('STALE_TTL_MS è più largo del TTL di freschezza', () => {
  assertEquals(STALE_TTL_MS > CACHE_TTL_MS, true);
  assertEquals(STALE_TTL_MS, 6 * 60 * 60 * 1000);
});
```

(aggiungere `STALE_TTL_MS` all'import da `./lib.ts`.)

`supabase/functions/weather/handler_test.ts` — aggiungere in fondo:

```ts
// --- fallback sulla cache stantia invece del 502 (A79) ---

Deno.test('upstream giù + cache di 31 minuti: 200 stale invece di 502', async () => {
  const at = new Date(NOW.getTime() - 31 * 60_000).toISOString();
  const store = new FakeCacheStore({ payload: payload(at), fetchedAt: at });
  const h = harness(() => Promise.resolve(new Response('nope', { status: 503 })), store);

  const res = await handleWeather(get(), h.deps);
  const body = await res.json();

  assertEquals(res.status, 200);
  assertEquals(body.cached, true);
  assertEquals(body.stale, true);
  assertEquals(body.fetchedAt, at);
  assertEquals(body.hourly.length, 1);
  // Il fallback non nasconde la causa: resta la riga di log.
  assertEquals(h.logs[0].detail.reason, 'status');
  assertEquals(h.logs[0].detail.servedStale, true);
});

Deno.test('la fetch che va in timeout ricade sulla cache stantia', async () => {
  const at = new Date(NOW.getTime() - 45 * 60_000).toISOString();
  const store = new FakeCacheStore({ payload: payload(at), fetchedAt: at });
  const h = harness(() => Promise.reject(new DOMException('Signal timed out.', 'TimeoutError')), store);

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 200);
  assertEquals((await res.json()).stale, true);
});

Deno.test('cache più vecchia di 6 ore: si torna al 502, mai un forecast di ieri', async () => {
  const at = new Date(NOW.getTime() - 7 * 60 * 60 * 1000).toISOString();
  const store = new FakeCacheStore({ payload: payload(at), fetchedAt: at });
  const h = harness(() => Promise.resolve(new Response('nope', { status: 503 })), store);

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals((await res.json()).reason, 'status');
});

Deno.test('senza nulla in cache resta il 502', async () => {
  const h = harness(() => Promise.resolve(new Response('nope', { status: 503 })));

  const res = await handleWeather(get(), h.deps);

  assertEquals(res.status, 502);
  assertEquals(h.logs[0].detail.servedStale, false);
});
```

`test/data/weather_providers_test.dart` — estendere `FakeWeatherApi` (la versione di E1.8) con i due campi nuovi e aggiungere i tre casi:

```dart
class FakeWeatherApi implements WeatherApi {
  FakeWeatherApi(
    this.hourly, {
    this.utcOffsetSeconds = _kSpotOffsetSeconds,
    this.timezone = 'America/Fortaleza',
    this.stale = false,
    this.fetchedAt,
  });

  final List<Map<String, dynamic>> hourly;
  final int utcOffsetSeconds;
  final String? timezone;
  final bool stale;
  final DateTime? fetchedAt;
  int callCount = 0;

  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async {
    callCount++;
    return WeatherPayload(
      hourly: hourly,
      utcOffsetSeconds: utcOffsetSeconds,
      timezone: timezone,
      stale: stale,
      fetchedAt: fetchedAt,
    );
  }
}
```

```dart
    test('payload fresco: staleMinutes è null (A79)', () async {
      final FakeWeatherApi api = FakeWeatherApi([_hourAtSpot(DateTime.utc(2026, 8, 4, 12))]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 12, 10)),
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot!.staleMinutes, isNull);
    });

    test('payload stantio: staleMinutes è l\'età reale del dato, non un numero inventato (A79)', () async {
      final DateTime nowUtc = _utcOf(DateTime.utc(2026, 8, 4, 12, 10));
      final FakeWeatherApi api = FakeWeatherApi(
        [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
        stale: true,
        fetchedAt: nowUtc.subtract(const Duration(minutes: 42)),
      );
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => nowUtc,
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot!.staleMinutes, 42);
      expect(snapshot.now.speedKt, 15, reason: 'il dato stantio si mostra comunque, non è "non disponibile"');
    });

    test('stale senza fetchedAt: staleMinutes resta null invece di stimare (A79)', () async {
      final FakeWeatherApi api = FakeWeatherApi(
        [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
        stale: true,
      );
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => _utcOf(DateTime.utc(2026, 8, 4, 12, 10)),
      );

      expect((await repo.fetch('spot-1'))!.staleMinutes, isNull);
    });
```

`test/ui/spot_test.dart` — sostituire `_FakeWeatherApi` (righe 32-38, nella forma di E1.8) e la firma di `onlineOverrides` (righe 171-187), poi aggiungere il caso nuovo nel gruppo `real spot + real weather`:

```dart
class _FakeWeatherApi implements WeatherApi {
  _FakeWeatherApi(this.hourly, {this.stale = false, this.fetchedAt});

  final List<Map<String, dynamic>> hourly;
  final bool stale;
  final DateTime? fetchedAt;

  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async =>
      WeatherPayload(
        hourly: hourly,
        utcOffsetSeconds: 0,
        timezone: 'UTC',
        stale: stale,
        fetchedAt: fetchedAt,
      );
}
```

```dart
    List<Override> onlineOverrides({
      required Map<String, dynamic> spotRow,
      required List<Map<String, dynamic>> hourly,
      DateTime? now,
      bool stale = false,
      DateTime? fetchedAt,
    }) {
      final _FakeSpotApi spotApi = _FakeSpotApi(spotRow);
      return [
        spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
        weatherRepositoryProvider.overrideWithValue(
          WeatherRepository(
            _FakeWeatherApi(hourly, stale: stale, fetchedAt: fetchedAt),
            SpotRepository(spotApi),
            now: now == null ? null : () => now,
          ),
        ),
      ];
    }
```

```dart
    testWidgets('un dato servito dalla cache stantia lo dichiara nella caption (A79)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = DateTime.utc(2026, 8, 4, 12);
      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtLocal(DateTime.utc(2026, 8, 4, 12))],
            now: fixedNow,
            stale: true,
            fetchedAt: fixedNow.subtract(const Duration(minutes: 42)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('DATO DI 42 MIN FA'), findsOneWidget);
      expect(find.text(_kNoWeatherCaptionForTest), findsNothing);
    });
```

(con, in cima al file di test, `const String _kNoWeatherCaptionForTest = 'Meteo non disponibile';` — la costante del widget è privata.)

- [ ] **Step 2: Esegui e verifica che fallisca**

```
deno test supabase/functions/weather/
flutter test test/data/weather_providers_test.dart test/ui/spot_test.dart
```
Atteso: Deno fallisce con `Module '"./lib.ts"' has no exported member 'STALE_TTL_MS'` e, nei casi handler, `actual: 502, expected: 200`; Dart fallisce in compilazione con `No named parameter with the name 'stale'` su `WeatherPayload` e `The getter 'staleMinutes' isn't defined for the class 'WeatherSnapshot'`.

- [ ] **Step 3: Implementazione minima**

`supabase/functions/weather/lib.ts` — riga 18 e righe 69-74:

```ts
export const CACHE_TTL_MS = 30 * 60 * 1000; // 30 minuti: oltre, si rinfresca
/**
 * Finestra entro cui un payload scaduto è ancora meglio di niente: se
 * Open-Meteo non risponde, un forecast orario di due ore fa resta utilizzabile
 * (il vento delle prossime ore è già dentro quelle 72 righe), un 502 no.
 * Oltre le 6 ore si preferisce dichiarare l'indisponibilità.
 */
export const STALE_TTL_MS = 6 * 60 * 60 * 1000;

/** true se il payload in cache è entro [ttlMs] (default: TTL di freschezza). */
export function isFresh(
  fetchedAtIso: string,
  now: Date = new Date(),
  ttlMs: number = CACHE_TTL_MS,
): boolean {
  const fetchedAt = new Date(fetchedAtIso).getTime();
  if (Number.isNaN(fetchedAt)) return false;
  return now.getTime() - fetchedAt < ttlMs;
}
```

`supabase/functions/weather/handler.ts` — aggiungere `STALE_TTL_MS` all'import da `./lib.ts` e sostituire la closure `fail` (E8.10) con:

```ts
  // Ogni ramo di fallimento passa da qui. Prima di rispondere 502 si
  // riconsidera la riga che abbiamo già in mano: scartare un forecast di
  // mezz'ora fa per restituire un errore è la scelta peggiore per l'utente
  // (A79). La risposta dichiara `stale: true` e il `fetchedAt` originale —
  // il client mostra quanto è vecchio il dato, non lo spaccia per fresco.
  const failOrStale = (reason: string, detail: Record<string, unknown>): Response => {
    const servedStale = cached !== null && isFresh(cached.fetchedAt, now, STALE_TTL_MS);
    deps.log('weather upstream failed', { key, reason, servedStale, ...detail });
    if (servedStale && cached) {
      return jsonResponse(
        { ...(cached.payload as NormalizedPayload), cached: true, stale: true },
        200,
      );
    }
    return jsonResponse({ error: 'upstream', reason }, 502);
  };
```

e sostituire le quattro chiamate `fail(...)` con `failOrStale(...)`. (`fetchedAt` arriva al client dal payload stesso: `NormalizedPayload.fetchedAt` è il momento in cui quel forecast è stato preso.)

`supabase/functions/weather/index.ts` — `fetchUpstream`:

```ts
    // 5 s: oltre, una connessione aperta che non manda byte terrebbe occupato
    // un worker della Edge Function e lascerebbe il client appeso (A80).
    // L'AbortError finisce nel catch del handler, che ricade sulla cache
    // stantia se ce n'è una.
    fetchUpstream: (url: URL) => fetch(url.toString(), { signal: AbortSignal.timeout(5000) }),
```

`lib/domain/weather_utils.dart` — aggiungere in fondo:

```dart
/// Caption per un forecast servito dalla cache del server perché Open-Meteo
/// non rispondeva: dire da quanto è vecchio è l'unica presentazione onesta di
/// un dato stantio (regola "data honesty"). E7 la sposterà in ARB.
String staleWeatherCaption(int minutes) {
  if (minutes < 60) return 'DATO DI $minutes MIN FA';
  final int hours = minutes ~/ 60;
  return 'DATO DI $hours H FA';
}
```

`lib/data/community/weather_providers.dart` — `WeatherPayload` e `SupabaseWeatherApi.fetchHourly` (forma di E1.8):

```dart
class WeatherPayload {
  const WeatherPayload({
    required this.hourly,
    required this.utcOffsetSeconds,
    this.timezone,
    this.stale = false,
    this.fetchedAt,
  });

  final List<Map<String, dynamic>> hourly;
  final int utcOffsetSeconds;
  final String? timezone;

  /// `true` quando la Edge Function ha servito la propria cache perché
  /// Open-Meteo non rispondeva: il dato è buono ma vecchio, e va dichiarato.
  final bool stale;

  /// Momento in cui il forecast è stato preso da Open-Meteo (`fetchedAt` del
  /// payload). `null` con una function non ancora ridistribuita.
  final DateTime? fetchedAt;

  static const WeatherPayload empty = WeatherPayload(hourly: [], utcOffsetSeconds: 0);
}

class SupabaseWeatherApi implements WeatherApi {
  SupabaseWeatherApi(this._client);

  final SupabaseClient _client;

  /// Oltre 10 s la richiesta viene abbandonata: `functions.invoke` non ha un
  /// timeout proprio (functions_client 2.6.4) e un blocco di rete verso
  /// Open-Meteo lasciava il Future appeso per tutta la vita del processo,
  /// con Home e Spot fermi su un caricamento indistinguibile dall'assenza di
  /// dato (A80). `.timeout` non chiude il socket, ma sblocca la UI e fa
  /// arrivare al provider un `TimeoutException` ritentabile.
  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async {
    final FunctionResponse response = await _client.functions
        .invoke('weather', method: HttpMethod.get, queryParameters: {'lat': '$lat', 'lon': '$lon'})
        .timeout(const Duration(seconds: 10));
    final dynamic data = response.data;
    if (data is! Map) return WeatherPayload.empty;
    final dynamic hourly = data['hourly'];
    if (hourly is! List) return WeatherPayload.empty;
    final Object? rawFetchedAt = data['fetchedAt'];
    return WeatherPayload(
      hourly: hourly.cast<Map<String, dynamic>>(),
      utcOffsetSeconds: (data['utcOffsetSeconds'] as num?)?.toInt() ?? 0,
      timezone: data['timezone'] as String?,
      stale: data['stale'] == true,
      fetchedAt: rawFetchedAt is String ? DateTime.tryParse(rawFetchedAt)?.toUtc() : null,
    );
  }
}
```

`WeatherSnapshot` (:52-64):

```dart
class WeatherSnapshot {
  const WeatherSnapshot({
    required this.now,
    required this.hourly,
    this.hourlyTue = const [],
    this.hourlyWed = const [],
    this.staleMinutes,
  });

  final WindNow now;
  final List<HourlyForecast> hourly;
  final List<HourlyForecast> hourlyTue;
  final List<HourlyForecast> hourlyWed;

  /// Non-null solo quando il server ha servito la propria cache: età del dato
  /// in minuti. `null` sia per un dato fresco sia quando il server non ha
  /// mandato `fetchedAt` — mai una stima inventata.
  final int? staleMinutes;
}
```

in `_map` (forma di E1.8), subito prima del `return WeatherSnapshot(...)` e nella costruzione:

```dart
    final DateTime? fetchedAt = payload.fetchedAt;
    final int? staleMinutes = payload.stale && fetchedAt != null
        ? nowUtc.difference(fetchedAt).inMinutes
        : null;

    return WeatherSnapshot(
      now: windNow,
      hourly: _toForecast(buckets[0], nowHourAtSpot: nowAtSpot.hour),
      hourlyTue: _toForecast(buckets[1]),
      hourlyWed: _toForecast(buckets[2]),
      staleMinutes: staleMinutes,
    );
```

`lib/ui/screens/spot/spot_screen.dart` — riga 174 e `_NowHeroCard` (:307-322):

```dart
                  _NowHeroCard(colors: colors, wind: weather?.now, staleMinutes: weather?.staleMinutes),
```

```dart
class _NowHeroCard extends StatelessWidget {
  const _NowHeroCard({required this.colors, required this.wind, this.staleMinutes});

  final KiteColors colors;
  final WindNow? wind;

  /// Età del dato quando arriva dalla cache del server (A79): dichiararla è
  /// l'unico modo onesto di mostrarlo.
  final int? staleMinutes;

  @override
  Widget build(BuildContext context) {
    final WindNow? w = wind;
    final int? stale = staleMinutes;
    final String caption = w == null
        ? _kNoWeatherCaption
        : [
            'GUST ${w.gustKt}',
            if (w.dirDeg != null) '${w.dirLabel} ${w.dirDeg}°' else w.dirLabel,
            if (w.tempC != null) '${w.tempC}°C',
            if (w.tideM != null) '${w.tideM} M TIDE',
            if (stale != null) staleWeatherCaption(stale),
          ].join(' · ');
```

`lib/ui/screens/home/home_screen.dart` — la caption del `_SpotBand` (:400-410):

```dart
                            child: Text(
                              wind == null
                                  ? _kNoWeatherCaption
                                  : [
                                      'GUST ${wind.gustKt} · ${wind.dirLabel}',
                                      if (weather?.staleMinutes != null)
                                        staleWeatherCaption(weather!.staleMinutes!),
                                    ].join(' · '),
```

(`staleWeatherCaption` arriva da `domain/weather_utils.dart`, già importato in `spot_screen.dart:38`; in `home_screen.dart` aggiungere `import '../../../domain/weather_utils.dart';` accanto agli altri import di dominio.)

- [ ] **Step 4: Esegui e verifica che passi**

```
deno test supabase/functions/weather/
deno check supabase/functions/weather/index.ts
flutter analyze
flutter test
```
Atteso: Deno verde (compresi i casi di E8.10: `upstream 500` senza cache resta 502, ora con `servedStale: false` nel log); `flutter analyze` 0 issue; `flutter test` verde.

- [ ] **Step 5: Commit**

```
git add supabase/functions/weather/lib.ts supabase/functions/weather/lib_test.ts supabase/functions/weather/handler.ts supabase/functions/weather/handler_test.ts supabase/functions/weather/index.ts lib/domain/weather_utils.dart lib/data/community/weather_providers.dart lib/ui/screens/spot/spot_screen.dart lib/ui/screens/home/home_screen.dart test/data/weather_providers_test.dart test/ui/spot_test.dart
git commit -m "fix(weather): timeout su fetch e invoke, cache stantia al posto del 502

Server: AbortSignal.timeout(5s) sulla fetch Open-Meteo e, su qualunque
fallimento upstream, si riserve la riga di cache se ha meno di 6 ore, con
stale:true e il fetchedAt originale invece di un 502 (A79). Client: invoke
con timeout di 10 s (A80), WeatherPayload/WeatherSnapshot portano l'età del
dato e Home/Spot la dichiarano nella caption invece di spacciarlo per fresco.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.14: Rate limit per utente/IP e pulizia fisica di `weather_cache`

**Chiude:** A78, N104
**Files:**
- Create: `supabase/migrations/20260905190000_weather_cache_gc_rate_limit.sql`
- Create: `tool/sql/smoke_weather_rate_limit.sql`
- Modify: `supabase/functions/weather/lib.ts` (nuova `jwtSubject`)
- Modify: `supabase/functions/weather/handler.ts` (`WeatherDeps.rateLimiter`, `requestIdentity`, ramo 429)
- Modify: `supabase/functions/weather/index.ts` (limiter reale via RPC)
- Test: `supabase/functions/weather/lib_test.ts` (3 casi nuovi), `supabase/functions/weather/handler_test.ts` (5 casi nuovi + `harness` aggiornata)
**Interfaces:**
- Consumes: da **E8.10** `WeatherDeps`/`handleWeather`/`jsonResponse`/`harness(...)`; da **E8.13** `failOrStale`. Dallo schema esistente: `public.weather_cache(cache_key text primary key, payload jsonb, fetched_at timestamptz)` (`20260804124329_weather_cache.sql:5-9`), estensione `pg_cron` già installata (`20260804115519_leaderboard.sql:6`) e già usata per `refresh-leaderboard` (`:111-112`).
- Produces: tabella `public.weather_rate_limit(bucket_key text, window_start timestamptz, hits integer, primary key (bucket_key, window_start))` RLS-on senza policy; funzione `public.weather_rate_hit(p_key text, p_limit integer, p_window_seconds integer default 3600) returns boolean` security definer, eseguibile solo da `service_role`; indice `weather_cache_fetched_at_idx`; job pg_cron `purge-weather-cache` e `purge-weather-rate-limit`; `jwtSubject(token: string): string | null` in `lib.ts`; `requestIdentity(req: Request): string` e `interface RateLimiter { hit(bucketKey: string): Promise<boolean> }` in `handler.ts`; `WEATHER_RATE_LIMIT_PER_HOUR = 60`.

**Nota sulla scelta del fix.** L'audit proponeva in alternativa di far accettare alla function uno `spot_id` invece di lat/lon liberi. Non si fa: cambierebbe il contratto `WeatherApi.fetchHourly({lat, lon})` appena fissato da E1.8, costringerebbe la function a una query su `spots` per ogni richiesta (una lettura DB in più sul percorso caldo) e non impedirebbe comunque a chi ha la anon key di ciclare sugli spot_id reali. Rate limit per identità + coordinate arrotondate a 0.05° prima di uscire verso Open-Meteo (E8.11) + purge fisica limitano contemporaneamente quota upstream, righe scritte e crescita della tabella.

**Prerequisito [UTENTE]:** nessuno per il DB (`tool/db.sh` usa il `.env` della repo). Per attivare il limite in produzione serve però il deploy della function: `supabase functions deploy weather --project-ref "$SUPABASE_PROJECT_REF"`, **dopo** `tool/db.sh push` (la function nuova chiama una RPC che deve già esistere; quella vecchia non conosce la RPC, quindi l'ordine inverso romperebbe).

- [ ] **Step 1: Scrivi il test che fallisce**

`supabase/functions/weather/lib_test.ts` — aggiungere in fondo (e `jwtSubject` all'import da `./lib.ts`):

```ts
// --- identità del chiamante (A78) ---

function jwt(payload: Record<string, unknown>): string {
  const b64 = (o: unknown) =>
    btoa(JSON.stringify(o)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  return `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64(payload)}.firma-non-verificata`;
}

Deno.test('jwtSubject estrae il sub da un JWT ben formato', () => {
  assertEquals(jwtSubject(jwt({ sub: 'ab12', role: 'authenticated' })), 'ab12');
});

Deno.test('jwtSubject: anon key senza sub => null (si ricadrà sull IP)', () => {
  assertEquals(jwtSubject(jwt({ role: 'anon', iss: 'supabase' })), null);
});

Deno.test('jwtSubject non lancia su input spazzatura', () => {
  assertEquals(jwtSubject(''), null);
  assertEquals(jwtSubject('non-un-jwt'), null);
  assertEquals(jwtSubject('a.b.c'), null);
  assertEquals(jwtSubject(`${'x'.repeat(4)}.${'!'.repeat(5)}.y`), null);
});
```

`supabase/functions/weather/handler_test.ts` — estendere `harness` con il limiter e aggiungere i casi:

```ts
class FakeRateLimiter implements RateLimiter {
  constructor(public allow = true) {}

  readonly keys: string[] = [];
  fail = false;

  hit(bucketKey: string): Promise<boolean> {
    this.keys.push(bucketKey);
    if (this.fail) return Promise.reject(new Error('rpc boom'));
    return Promise.resolve(this.allow);
  }
}
```

`harness(...)` diventa:

```ts
function harness(
  respond: (url: URL) => Promise<Response>,
  store: FakeCacheStore = new FakeCacheStore(),
  now: Date = NOW,
  rateLimiter: FakeRateLimiter = new FakeRateLimiter(),
): Harness {
  const fetched: URL[] = [];
  const logs: Array<{ message: string; detail: Record<string, unknown> }> = [];
  return {
    store,
    fetched,
    logs,
    rateLimiter,
    deps: {
      db: store,
      rateLimiter,
      fetchUpstream: (url: URL) => {
        fetched.push(url);
        return respond(url);
      },
      now: () => now,
      log: (message, detail) => logs.push({ message, detail }),
    },
  };
}
```

(aggiungere `rateLimiter: FakeRateLimiter;` all'interfaccia `Harness` e `type RateLimiter` all'import da `./handler.ts`.)

```ts
// --- rate limit (A78) ---

function authed(sub: string, query = 'lat=37.66&lon=12.47'): Request {
  const b64 = (o: unknown) =>
    btoa(JSON.stringify(o)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  const token = `${b64({ alg: 'HS256' })}.${b64({ sub })}.sig`;
  return new Request(`https://edge.test/weather?${query}`, {
    headers: { Authorization: `Bearer ${token}` },
  });
}

Deno.test('la chiave del rate limit è l uid quando il JWT ha un sub', async () => {
  const h = harness(okUpstream);

  await handleWeather(authed('rider-1'), h.deps);

  assertEquals(h.rateLimiter.keys, ['uid:rider-1']);
});

Deno.test('senza sub si ricade sul primo IP di x-forwarded-for', async () => {
  const h = harness(okUpstream);
  const req = new Request('https://edge.test/weather?lat=37.66&lon=12.47', {
    headers: { 'x-forwarded-for': '203.0.113.7, 10.0.0.1' },
  });

  await handleWeather(req, h.deps);

  assertEquals(h.rateLimiter.keys, ['ip:203.0.113.7']);
});

Deno.test('oltre il limite: 429 con Retry-After, nessuna fetch e nessuna lettura di cache', async () => {
  const h = harness(never, new FakeCacheStore(), NOW, new FakeRateLimiter(false));

  const res = await handleWeather(authed('rider-1'), h.deps);
  const body = await res.json();

  assertEquals(res.status, 429);
  assertEquals(body.error, 'rate limit');
  assertEquals(res.headers.get('Retry-After'), '3600');
  assertEquals(res.headers.get('Access-Control-Allow-Origin'), '*');
  assertEquals(h.fetched.length, 0);
  assertEquals(h.store.readCalls.length, 0);
  assertEquals(h.logs[0].message, 'weather rate limited');
  assertEquals(h.logs[0].detail.bucket, 'uid:rider-1');
});

Deno.test('un limiter rotto non blocca il meteo: fail-open con log', async () => {
  const limiter = new FakeRateLimiter();
  limiter.fail = true;
  const h = harness(okUpstream, new FakeCacheStore(), NOW, limiter);

  const res = await handleWeather(authed('rider-1'), h.deps);

  assertEquals(res.status, 200);
  assertEquals(h.logs.map((l) => l.message), ['weather rate limiter failed']);
});

Deno.test('OPTIONS e metodi non ammessi non consumano quota', async () => {
  const h = harness(never);

  await handleWeather(new Request('https://edge.test/weather', { method: 'OPTIONS' }), h.deps);
  await handleWeather(new Request('https://edge.test/weather', { method: 'DELETE' }), h.deps);

  assertEquals(h.rateLimiter.keys, []);
});
```

Smoke SQL `tool/sql/smoke_weather_rate_limit.sql` (nuovo file, stessa tecnica di `tool/sql/smoke_core_hardening.sql`: transazione + rollback, `set local role` per impersonare i ruoli client):

```sql
-- Smoke test per 20260905190000_weather_cache_gc_rate_limit.sql.
-- Gira come "postgres" via `tool/db.sh psql -f tool/sql/smoke_weather_rate_limit.sql`.
-- Verifica: 1) il contatore conta e sfonda al limite, 2) finestre diverse
-- sono indipendenti, 3) anon/authenticated non vedono nulla e non possono
-- chiamare la funzione, 4) l'indice su fetched_at esiste e i job cron sono
-- registrati.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- 1. Contatore: 3 hit ammesse su un limite di 3, la quarta no.
-- ============================================================
do $$
declare
  ok boolean;
begin
  for i in 1..3 loop
    select public.weather_rate_hit('smoke:key-a', 3, 3600) into ok;
    if not ok then
      raise exception 'weather_rate_hit: hit % rifiutata sotto il limite', i;
    end if;
  end loop;

  select public.weather_rate_hit('smoke:key-a', 3, 3600) into ok;
  if ok then
    raise exception 'weather_rate_hit: la 4a hit doveva essere rifiutata';
  end if;

  if (select hits from public.weather_rate_limit where bucket_key = 'smoke:key-a') <> 4 then
    raise exception 'weather_rate_hit: il contatore non ha registrato tutte le hit';
  end if;
end $$;

-- ============================================================
-- 2. Chiavi diverse sono indipendenti.
-- ============================================================
do $$
declare
  ok boolean;
begin
  select public.weather_rate_hit('smoke:key-b', 3, 3600) into ok;
  if not ok then
    raise exception 'weather_rate_hit: una chiave nuova non deve ereditare il conteggio di un altra';
  end if;
end $$;

-- ============================================================
-- 3. La tabella e la funzione sono chiuse ai ruoli client.
-- ============================================================
do $$
declare
  n int;
begin
  set local role authenticated;
  perform set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
  select count(*) into n from public.weather_rate_limit;
  if n <> 0 then
    raise exception 'RLS: authenticated vede % righe di weather_rate_limit', n;
  end if;
  reset role;
end $$;

do $$
begin
  set local role anon;
  begin
    perform public.weather_rate_hit('smoke:key-c', 3, 3600);
    reset role;
    raise exception 'GRANT: anon non deve poter chiamare weather_rate_hit';
  exception
    when insufficient_privilege then
      reset role; -- atteso
  end;
end $$;

-- ============================================================
-- 4. Indice e job cron.
-- ============================================================
do $$
begin
  if not exists (
    select 1 from pg_indexes
    where schemaname = 'public' and indexname = 'weather_cache_fetched_at_idx'
  ) then
    raise exception 'manca weather_cache_fetched_at_idx';
  end if;
  if not exists (select 1 from cron.job where jobname = 'purge-weather-cache') then
    raise exception 'manca il job purge-weather-cache';
  end if;
  if not exists (select 1 from cron.job where jobname = 'purge-weather-rate-limit') then
    raise exception 'manca il job purge-weather-rate-limit';
  end if;
end $$;

rollback;
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
deno test supabase/functions/weather/
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_weather_rate_limit.sql
```
Atteso: Deno fallisce con `Module '"./lib.ts"' has no exported member 'jwtSubject'` e `Module '"./handler.ts"' has no exported member 'RateLimiter'`; psql fallisce con `ERROR: function public.weather_rate_hit(unknown, integer, integer) does not exist`.

- [ ] **Step 3: Implementazione minima**

Nuovo file `supabase/migrations/20260905190000_weather_cache_gc_rate_limit.sql`:

```sql
-- Quota Open-Meteo e crescita di weather_cache (audit 2026-08-28 #78, #104).
--
-- 1. `weather_cache` non aveva né indice su fetched_at né alcuna cancellazione:
--    il TTL di 30 minuti era solo logico (governa il re-fetch, non la riga).
--    Con la griglia a 0.05° una riga per cella resta lì per sempre, ~6 KB
--    l'una (72 ore di forecast), su un free tier.
-- 2. La function accetta qualunque lat/lon nel range planetario: senza un
--    contatore per chiamante, chi estrae la anon key dal binario può ciclare
--    coordinate casuali e bruciare la quota Open-Meteo giornaliera. Esaurita
--    quella, tutti vedono "Meteo non disponibile".
--
-- Il rate limit vive in una tabella perché le Edge Function sono stateless e
-- ogni richiesta può cadere su un worker diverso: nessuna memoria di processo
-- può contare. `weather_rate_hit` fa insert-or-increment atomico e restituisce
-- l'ammissibilità in un solo round-trip.

-- ============================================================
-- 1. Pulizia fisica della cache
-- ============================================================
create index weather_cache_fetched_at_idx on public.weather_cache (fetched_at);

-- 24 ore, non 30 minuti: la function serve la cache "stantia" fino a 6 ore
-- quando Open-Meteo è giù, e un margine ulteriore evita di cancellare righe
-- utili durante un blackout upstream prolungato.
select cron.schedule(
  'purge-weather-cache',
  '30 3 * * *',
  $$delete from public.weather_cache where fetched_at < now() - interval '24 hours'$$
);

-- ============================================================
-- 2. Rate limit per identità (uid del JWT, altrimenti IP)
-- ============================================================
create table public.weather_rate_limit (
  bucket_key text not null,
  window_start timestamptz not null,
  hits integer not null default 0,
  primary key (bucket_key, window_start)
);

-- Nessuna policy: come weather_cache, la tabella è scritta solo dal client
-- service_role dentro la Edge Function. anon/authenticated restano fuori per
-- RLS deny-by-default.
alter table public.weather_rate_limit enable row level security;

-- security definer perché la chiamante è la Edge Function: gira come
-- service_role, ma fissare search_path e revocare l'esecuzione a chiunque
-- altro tiene la superficie chiusa anche se domani la function cambiasse
-- ruolo. Ritorna true = richiesta ammessa.
create or replace function public.weather_rate_hit(
  p_key text,
  p_limit integer,
  p_window_seconds integer default 3600
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_window timestamptz;
  v_hits integer;
begin
  if p_key is null or p_limit is null or p_limit < 1 or p_window_seconds is null or p_window_seconds < 1 then
    raise exception 'weather_rate_hit: parametri non validi';
  end if;

  -- Finestra fissa allineata all'ora (o al passo richiesto): due chiamate
  -- nello stesso intervallo incrementano la stessa riga.
  v_window := to_timestamp(
    floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds
  );

  insert into public.weather_rate_limit as w (bucket_key, window_start, hits)
  values (p_key, v_window, 1)
  on conflict (bucket_key, window_start)
    do update set hits = w.hits + 1
  returning w.hits into v_hits;

  return v_hits <= p_limit;
end;
$$;

revoke all on function public.weather_rate_hit(text, integer, integer) from public;
grant execute on function public.weather_rate_hit(text, integer, integer) to service_role;

select cron.schedule(
  'purge-weather-rate-limit',
  '5 * * * *',
  $$delete from public.weather_rate_limit where window_start < now() - interval '2 hours'$$
);
```

`supabase/functions/weather/lib.ts` — aggiungere in fondo:

```ts
/**
 * `sub` di un JWT già verificato dal gateway (verify_jwt = true in
 * config.toml): qui serve solo a distinguere i chiamanti per il rate limit,
 * quindi la firma non viene ricontrollata. La anon key non ha `sub` e
 * restituisce `null`: il chiamante ricade sull'IP.
 */
export function jwtSubject(token: string): string | null {
  const parts = token.split('.');
  if (parts.length !== 3 || parts[1].length === 0) return null;
  const b64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
  const padded = b64 + '='.repeat((4 - (b64.length % 4)) % 4);
  try {
    const payload = JSON.parse(atob(padded)) as { sub?: unknown };
    return typeof payload.sub === 'string' && payload.sub.length > 0 ? payload.sub : null;
  } catch {
    // Token illeggibile: nessuna identità, non un errore da propagare.
    return null;
  }
}
```

`supabase/functions/weather/handler.ts` — aggiungere `jwtSubject` all'import da `./lib.ts`, poi:

```ts
/** Richieste ammesse per identità in un'ora. */
export const WEATHER_RATE_LIMIT_PER_HOUR = 60;

/** Contatore condiviso: le Edge Function sono stateless, la memoria di
 * processo non può contare fra worker diversi. `true` = richiesta ammessa. */
export interface RateLimiter {
  hit(bucketKey: string): Promise<boolean>;
}

/**
 * Chiave del rate limit: l'utente quando c'è una sessione, altrimenti l'IP
 * del client. `x-forwarded-for` è una lista, il primo elemento è il client
 * originale.
 */
export function requestIdentity(req: Request): string {
  const auth = req.headers.get('Authorization') ?? '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  const sub = jwtSubject(token);
  if (sub) return `uid:${sub}`;
  const forwarded = (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim();
  return forwarded ? `ip:${forwarded}` : 'ip:unknown';
}
```

`jsonResponse` accetta header extra (serve per `Retry-After`):

```ts
export function jsonResponse(
  body: unknown,
  status: number,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json', ...extraHeaders },
  });
}
```

`WeatherDeps` guadagna il limiter e `handleWeather` il controllo, subito dopo la validazione delle coordinate e **prima** di toccare cache e upstream:

```ts
export interface WeatherDeps {
  db: CacheStore;
  rateLimiter: RateLimiter;
  fetchUpstream: (url: URL) => Promise<Response>;
  now: () => Date;
  log: WeatherLog;
}
```

```ts
  const bucket = requestIdentity(req);
  try {
    if (!(await deps.rateLimiter.hit(bucket))) {
      deps.log('weather rate limited', { bucket, key });
      return jsonResponse(
        { error: 'rate limit', reason: `max ${WEATHER_RATE_LIMIT_PER_HOUR} richieste/ora` },
        429,
        { 'Retry-After': '3600' },
      );
    }
  } catch (e) {
    // Fail-open deliberato: un contatore rotto non deve togliere il meteo a
    // tutti. Il log è l'unico segnale che la protezione è giù.
    deps.log('weather rate limiter failed', { bucket, message: String(e) });
  }
```

`supabase/functions/weather/index.ts` — limiter reale e sua iniezione:

```ts
function rateLimiter(client: SupabaseClient): RateLimiter {
  return {
    async hit(bucketKey: string): Promise<boolean> {
      const { data, error } = await client.rpc('weather_rate_hit', {
        p_key: bucketKey,
        p_limit: WEATHER_RATE_LIMIT_PER_HOUR,
        p_window_seconds: 3600,
      });
      if (error) throw new Error(error.message);
      return data === true;
    },
  };
}
```

```ts
  return handleWeather(req, {
    db: cacheStore(client),
    rateLimiter: rateLimiter(client),
    fetchUpstream: (url: URL) => fetch(url.toString(), { signal: AbortSignal.timeout(5000) }),
    now: () => new Date(),
    log: (message, detail) => console.error(message, JSON.stringify(detail)),
  });
```

(aggiungere `WEATHER_RATE_LIMIT_PER_HOUR` e `type RateLimiter` all'import da `./handler.ts`.)

- [ ] **Step 4: Esegui e verifica che passi**

```
deno test supabase/functions/weather/
deno check supabase/functions/weather/index.ts
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' -f supabase/migrations/20260905190000_weather_cache_gc_rate_limit.sql -c 'rollback'
tool/db.sh push
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_weather_rate_limit.sql
```
Atteso: Deno verde su tutti i file (i casi di E8.10/E8.11/E8.13 continuano a passare: il `FakeRateLimiter` di default ammette); il dry-run della migration termina senza errori e con `ROLLBACK`; `push` applica la migration; lo smoke stampa `ROLLBACK` finale senza alcuna `raise exception`. Verifica finale dei job:

```
tool/db.sh psql -c "select jobname, schedule from cron.job order by jobname"
```
Atteso: `purge-weather-cache`, `purge-weather-rate-limit`, `refresh-leaderboard`.

- [ ] **Step 5: Commit**

```
git add supabase/migrations/20260905190000_weather_cache_gc_rate_limit.sql tool/sql/smoke_weather_rate_limit.sql supabase/functions/weather/lib.ts supabase/functions/weather/lib_test.ts supabase/functions/weather/handler.ts supabase/functions/weather/handler_test.ts supabase/functions/weather/index.ts
git commit -m "feat(weather): rate limit per utente/IP e purge fisica della cache

weather_rate_hit conta le richieste per identità (uid del JWT, altrimenti IP)
in finestre da un'ora e la function risponde 429 oltre le 60/ora, prima di
toccare cache e Open-Meteo: coordinate casuali non bruciano più la quota
upstream (A78). Il limiter fallisce aperto, così un contatore rotto non toglie
il meteo a nessuno. Due job pg_cron cancellano le righe scadute di
weather_cache (24 h) e weather_rate_limit (2 h), con l'indice su fetched_at
che mancava (N104).

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.3: `integrity_hardening` ri-applicabile e smoke che copre davvero i suoi vincoli

**Chiude:** N122, N102
**Files:**
- Create: `supabase/migrations/20260906102000_session_metrics_checks_idempotent.sql`
- Modify: `tool/sql/smoke_integrity_hardening.sql` (file creato da E0.2 — `plan_E0_baseline.md` righe 102-212: `\set ON_ERROR_STOP on` + `begin;`, setup utenti A/B + spot, sezioni numerate 1-7, `rollback;`)
- Test: `tool/sql/smoke_integrity_hardening.sql`
**Interfaces:**
- Consumes: `supabase/migrations/20260828090000_integrity_hardening.sql:24-76` (gli 8 `add constraint … not valid`, nomi esatti `session_metrics_distance_plausible`, `session_metrics_max_speed_plausible`, `session_metrics_avg_speed_plausible`, `session_metrics_avg_le_max`, `session_metrics_jump_count_plausible`, `session_metrics_max_jump_plausible`, `session_metrics_airtime_plausible`, `session_metrics_foil_time_plausible`), `:85-102` (trigger `blocked_users_sever_follows`), `:112-121` (`follows_own`), `:125-134` (`sessions_followers_select`); `supabase/migrations/20260905090000_integrity_validate.sql` (E0.2, promuove gli 8 CHECK a `VALID`); `public.is_blocked_by(uuid)` (`20260804120041_social_hardening.sql:22-26`); `tool/db.sh psql|push` (E0.3).
- Produces: convenzione per ogni CHECK aggiunto dalle migration successive di E8 — mai `alter table … add constraint` nudo, sempre il blocco guardato `do $$ … if not exists (select 1 from pg_constraint where conname = …) then execute format(…) end if; end $$;` (E8.6 la usa); `tool/sql/smoke_integrity_hardening.sql` esteso con la sezione 0 (doppia applicazione della migration), le sezioni 4b (i cinque CHECK non coperti), 5b (direzione inversa del trigger) e 6b (ramo "io ho bloccato il followee" di `follows_own`), e con un terzo utente finto `dddddddd-dddd-4ddd-8ddd-dddddddddddd` nel setup.

- [ ] **Step 1: Scrivi il test che fallisce**

In `tool/sql/smoke_integrity_hardening.sql` (creato da E0.2) applica quattro modifiche.

**(a)** Subito dopo `begin;` (prima di qualunque `insert`), inserisci la sezione 0:

```sql
-- ============================================================
-- 0. N122 — la dichiarazione dei CHECK deve essere ri-eseguibile.
--    20260828090000 mescola due stili: `drop … if exists` per trigger e
--    policy (ri-eseguibile) e otto `alter table … add constraint` nudi
--    (Postgres non ha ADD CONSTRAINT IF NOT EXISTS), che alla seconda
--    esecuzione si fermano con 42710 lasciando policy e trigger alla
--    versione vecchia. Da qui in avanti la dichiarazione ri-eseguibile di
--    quei vincoli è 20260906102000: applicarla due volte di fila deve
--    essere un no-op. Gira come postgres, prima di ogni `set local role`.
-- ============================================================
\ir ../../supabase/migrations/20260906102000_session_metrics_checks_idempotent.sql
\ir ../../supabase/migrations/20260906102000_session_metrics_checks_idempotent.sql

-- E gli otto CHECK non solo esistono: sono VALID (20260905090000_integrity_validate).
do $$
declare
  missing text;
begin
  select string_agg(t.name, ', ' order by t.name) into missing
    from (values
      ('session_metrics_distance_plausible'),
      ('session_metrics_max_speed_plausible'),
      ('session_metrics_avg_speed_plausible'),
      ('session_metrics_avg_le_max'),
      ('session_metrics_jump_count_plausible'),
      ('session_metrics_max_jump_plausible'),
      ('session_metrics_airtime_plausible'),
      ('session_metrics_foil_time_plausible')
    ) as t(name)
   where not exists (
     select 1 from pg_constraint c
      where c.conname = t.name
        and c.conrelid = 'public.session_metrics'::regclass
        and c.convalidated
   );
  if missing is not null then
    raise exception 'session_metrics: CHECK mancanti o ancora NOT VALID: %', missing;
  end if;
end $$;
```

**(b)** Nel setup, sostituisci l'`insert into auth.users` a due righe con quello a tre (serve un terzo utente per la direzione inversa del trigger):

```sql
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'user-a-int@smoke.test'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'user-b-int@smoke.test'),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'user-d-int@smoke.test');
```

**(c)** Subito dopo la sezione 4 (l'`insert` di valori plausibili su `sess-int-a-0001`, che lascia la riga in tabella), aggiungi la sezione 4b. Sono `update` e non `insert` proprio perché la riga ora esiste: un secondo `insert` fallirebbe comunque, e non proverebbe nulla sul CHECK.

```sql
-- ============================================================
-- 4b. N102 — i cinque CHECK che la prima versione di questo smoke non
--     toccava mai. Ogni update deve essere rifiutato con check_violation.
-- ============================================================
do $$
begin
  update public.session_metrics set distance_m = -1 where session_id = 'sess-int-a-0001';
  raise exception 'session_metrics_distance_plausible: distanza negativa accettata';
exception when check_violation then
  null;
end $$;

do $$
begin
  update public.session_metrics set avg_speed_kn = 120, max_speed_kn = 130
   where session_id = 'sess-int-a-0001';
  raise exception 'session_metrics_avg_speed_plausible: 120 kn di media accettati';
exception when check_violation then
  null;
end $$;

do $$
begin
  update public.session_metrics set jump_count = -3 where session_id = 'sess-int-a-0001';
  raise exception 'session_metrics_jump_count_plausible: jump_count negativo accettato';
exception when check_violation then
  null;
end $$;

do $$
begin
  update public.session_metrics set total_airtime_s = 90000 where session_id = 'sess-int-a-0001';
  raise exception 'session_metrics_airtime_plausible: airtime oltre le 24 h accettato';
exception when check_violation then
  null;
end $$;

do $$
begin
  update public.session_metrics set foil_time_s = 'NaN'::double precision
   where session_id = 'sess-int-a-0001';
  raise exception 'session_metrics_foil_time_plausible: NaN su foil_time_s accettato';
exception when check_violation then
  null;
end $$;

-- La riga plausibile è rimasta intatta: nessun update di cui sopra è passato.
do $$
declare v double precision;
begin
  select distance_m into v from public.session_metrics where session_id = 'sess-int-a-0001';
  if v is distinct from 12000 then
    raise exception 'session_metrics: distance_m attesa 12000 dopo i CHECK, trovata %', v;
  end if;
end $$;
```

**(d)** Subito dopo la sezione 7 (`reset role;` che la chiude, prima di `rollback;`), aggiungi le sezioni 5b e 6b:

```sql
-- ============================================================
-- 5b. A26 — il trigger recide la follow anche nella direzione opposta a
--     quella già provata (là era il bloccato a seguire il blocker: qui è
--     il blocker a seguire chi sta per bloccare).
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

insert into public.follows (follower_id, followee_id)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd');

insert into public.blocked_users (blocker_id, blocked_id)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd');

reset role;
do $$
begin
  if exists (select 1 from public.follows
              where follower_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
                and followee_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd') then
    raise exception 'sever_follows_on_block: la follow A→D è sopravvissuta al blocco di A su D';
  end if;
end $$;

-- ============================================================
-- 6b. A26 — il secondo ramo di follows_own: non è il followee ad avermi
--     bloccato (quello passa da is_blocked_by, sezione 6), sono io ad aver
--     bloccato lui. Anche questo insert deve dare 42501.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

do $$
begin
  insert into public.follows (follower_id, followee_id)
  values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd');
  raise exception 'follows_own: A ha potuto seguire D che aveva appena bloccato';
exception when insufficient_privilege then
  null;
end $$;

reset role;
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_integrity_hardening.sql
```

Atteso: `\ir: ../../supabase/migrations/20260906102000_session_metrics_checks_idempotent.sql: No such file or directory` e uscita con exit code diverso da 0 (il file della migration non esiste ancora).

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260906102000_session_metrics_checks_idempotent.sql` (nuovo):

```sql
-- Ri-dichiarazione idempotente degli 8 CHECK di public.session_metrics
-- introdotti da 20260828090000_integrity_hardening (N122).
--
-- Perché serve: quella migration mescola due stili. Trigger e policy usano
-- `drop … if exists` prima della create, quindi si possono riapplicare a
-- mano; gli otto `alter table … add constraint … not valid` no (Postgres
-- non ha ADD CONSTRAINT IF NOT EXISTS). Su un DB dove il primo ALTER era
-- già passato — un `tool/db.sh psql -f` interrotto a metà, o semplicemente
-- lanciato due volte — l'esecuzione si ferma con 42710 e tutto ciò che
-- viene dopo (trigger, follows_own, sessions_followers_select) resta alla
-- versione precedente, in silenzio.
--
-- La migration di agosto è già pushata e non si tocca (regola di casa:
-- mai modificare una migration dopo il push). Da qui in avanti la
-- dichiarazione ri-eseguibile di quei vincoli è QUESTO file, e ogni CHECK
-- aggiunto dalle migration successive usa la stessa forma guardata.
--
-- Comportamento atteso:
--   - DB già allineato (20260828090000 + 20260905090000 applicate): no-op
--     puro, i vincoli esistono e restano VALID;
--   - DB dove l'ALTER si era fermato a metà: aggiunge solo i mancanti,
--     NOT VALID come gli altri (la promozione resta compito di
--     20260905090000_integrity_validate, che su un'applicazione da zero
--     gira prima di questo file);
--   - applicazione ripetuta: sempre no-op.

do $$
declare
  c record;
begin
  for c in
    select *
      from (values
        ('session_metrics_distance_plausible',
         'distance_m is null or (distance_m >= 0 and distance_m <= 500000 and distance_m <> ''NaN''::double precision)'),
        ('session_metrics_max_speed_plausible',
         'max_speed_kn is null or (max_speed_kn >= 0 and max_speed_kn <= 80 and max_speed_kn <> ''NaN''::double precision)'),
        ('session_metrics_avg_speed_plausible',
         'avg_speed_kn is null or (avg_speed_kn >= 0 and avg_speed_kn <= 80 and avg_speed_kn <> ''NaN''::double precision)'),
        ('session_metrics_avg_le_max',
         'avg_speed_kn is null or max_speed_kn is null or avg_speed_kn <= max_speed_kn'),
        ('session_metrics_jump_count_plausible',
         'jump_count is null or (jump_count >= 0 and jump_count <= 10000)'),
        ('session_metrics_max_jump_plausible',
         'max_jump_m is null or (max_jump_m >= 0 and max_jump_m <= 40 and max_jump_m <> ''NaN''::double precision)'),
        ('session_metrics_airtime_plausible',
         'total_airtime_s is null or (total_airtime_s >= 0 and total_airtime_s <= 86400 and total_airtime_s <> ''NaN''::double precision)'),
        ('session_metrics_foil_time_plausible',
         'foil_time_s is null or (foil_time_s >= 0 and foil_time_s <= 86400 and foil_time_s <> ''NaN''::double precision)')
      ) as t(conname, expr)
  loop
    if not exists (
      select 1 from pg_constraint
       where conname = c.conname
         and conrelid = 'public.session_metrics'::regclass
    ) then
      execute format(
        'alter table public.session_metrics add constraint %I check (%s) not valid',
        c.conname, c.expr
      );
      raise notice 'session_metrics: aggiunto il CHECK mancante %', c.conname;
    end if;
  end loop;
end $$;

-- Cintura: al termine gli otto vincoli devono esserci tutti. Se qualcuno li
-- ha rimossi a mano, questa migration si ferma qui invece di lasciar
-- credere che l'integrità sia a posto.
do $$
declare
  missing text;
begin
  select string_agg(t.name, ', ' order by t.name) into missing
    from (values
      ('session_metrics_distance_plausible'),
      ('session_metrics_max_speed_plausible'),
      ('session_metrics_avg_speed_plausible'),
      ('session_metrics_avg_le_max'),
      ('session_metrics_jump_count_plausible'),
      ('session_metrics_max_jump_plausible'),
      ('session_metrics_airtime_plausible'),
      ('session_metrics_foil_time_plausible')
    ) as t(name)
   where not exists (
     select 1 from pg_constraint c
      where c.conname = t.name
        and c.conrelid = 'public.session_metrics'::regclass
   );
  if missing is not null then
    raise exception 'session_metrics_checks_idempotent: CHECK ancora mancanti dopo il loop: %', missing;
  end if;
end $$;
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
# Prova in transazione (nessuna scrittura permanente):
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' \
  -f supabase/migrations/20260906102000_session_metrics_checks_idempotent.sql -c 'rollback'
# atteso: DO, DO, ROLLBACK — nessun ERROR, nessun NOTICE "aggiunto il CHECK mancante"
# (il DB live ha già gli 8 CHECK dopo E0.2).

tool/db.sh push
# atteso: "Applying migration 20260906102000_session_metrics_checks_idempotent.sql",
# "Finished supabase db push."

tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_integrity_hardening.sql
# atteso: nessun ERROR, ultima riga ROLLBACK e
# 'SMOKE INTEGRITY HARDENING: tutti i controlli superati.'
```

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260906102000_session_metrics_checks_idempotent.sql \
        tool/sql/smoke_integrity_hardening.sql
git commit -m "fix(db): CHECK di session_metrics ri-dichiarati in forma idempotente e smoke esteso ai rami scoperti (N122, N102)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.4: Classifica — valori non finiti scartati, enum validati, blocchi rispettati

**Chiude:** A25, N330
**Files:**
- Create: `supabase/migrations/20260906103000_leaderboard_blocks_enums.sql`
- Create: `tool/sql/smoke_leaderboard_blocks.sql`
- Modify: `lib/data/community/leaderboard_providers.dart:152-192` (`LeaderboardRepository.fetch` — E1.13 ne ha già riscritto il corpo, righe 160-191, con le due chiamate in parallelo: si parte da quella versione), `:194-209` (`_parseEntry` → nullable), in coda alla sezione dei modelli (nuova funzione `finiteLeaderboardValue`)
- Test: `test/data/leaderboard_providers_test.dart` (nuovo gruppo in coda a `main()`), `tool/sql/smoke_leaderboard_blocks.sql`
**Interfaces:**
- Consumes: `LeaderboardApi.fetchLeaderboard({required String period, required String sport, required String metric, String? spotId, int limit})` / `fetchMyRank({required String period, required String sport, required String metric, String? spotId})` (`lib/data/community/leaderboard_providers.dart:88-122`); `FakeLeaderboardApi` (`test/data/leaderboard_providers_test.dart:8-36`) e l'helper `_row` (`:38-44`); `LeaderboardPeriod.wire` / `LeaderboardMetric.wire` / `Sport.name`; le funzioni `public.get_leaderboard(text,text,text,uuid,int)` e `public.get_my_rank(text,text,text,uuid)` (`20260804115519_leaderboard.sql:117-148`); `public.blocked_users` (`20260804114313_social.sql:55-61`); la forma guardata dei CHECK introdotta da E8.3.
- Produces: `double? finiteLeaderboardValue(Object? raw)` (top-level in `leaderboard_providers.dart`, esportata: E10 la riusa per i trend premium); `LeaderboardRepository._parseEntry` diventa `LeaderboardEntry? _parseEntry(Map<String, dynamic> row, Sport sport)`; lato DB `get_leaderboard`/`get_my_rank` restano con la stessa identica firma e lo stesso `returns table`, ma diventano `plpgsql`, rifiutano gli enum fuori dominio con errcode `22023`, clampano `p_limit` a 1..200 e filtrano `blocked_users` in entrambe le direzioni. E8.5 e E8.6 non le toccano più.

- [ ] **Step 1: Scrivi il test che fallisce**

In coda a `test/data/leaderboard_providers_test.dart`, dentro `main()`, aggiungi:

```dart
  group('LeaderboardRepository — righe malformate scartate, mai un provider rotto (A25)', () {
    test('value "NaN" (come lo serializza PostgREST) scarta la riga, non la pagina', () async {
      final FakeLeaderboardApi api = FakeLeaderboardApi()
        ..rows.addAll(<Map<String, dynamic>>[
          {'rank': 1, 'user_id': 'nan', 'username': 'cheater', 'display_name': null, 'value': 'NaN'},
          _row(rank: 2, userId: 'u2', displayName: 'Sofia Marino', value: 13.20),
        ]);
      final LeaderboardRepository repo = LeaderboardRepository(api);

      final LeaderboardPage page = await repo.fetch(
        period: LeaderboardPeriod.month,
        metric: LeaderboardMetric.height,
        sport: Sport.kite,
      );

      // La riga avvelenata sparisce; la classifica resta leggibile.
      expect(page.entries.map((e) => e.name), ['Sofia Marino']);
      expect(page.entries.single.valueM, 13.20);
    });

    test('value infinito o non numerico e rank non numerico: righe scartate', () async {
      final FakeLeaderboardApi api = FakeLeaderboardApi()
        ..rows.addAll(<Map<String, dynamic>>[
          {'rank': 1, 'user_id': 'inf', 'username': 'inf', 'display_name': null, 'value': 'Infinity'},
          {'rank': 2, 'user_id': 'nul', 'username': 'nul', 'display_name': null, 'value': null},
          {'rank': null, 'user_id': 'nor', 'username': 'nor', 'display_name': null, 'value': 9.0},
          _row(rank: 4, userId: 'u4', displayName: 'Andrea Bianco', value: 8.0),
        ]);
      final LeaderboardRepository repo = LeaderboardRepository(api);

      final LeaderboardPage page = await repo.fetch(
        period: LeaderboardPeriod.all,
        metric: LeaderboardMetric.height,
        sport: Sport.kite,
      );

      expect(page.entries.map((e) => e.name), ['Andrea Bianco']);
    });

    test('la riga "You" con value non finito non produce una card inventata', () async {
      final FakeLeaderboardApi api = FakeLeaderboardApi()
        ..rows.addAll([_row(rank: 2, userId: 'u2', displayName: 'Sofia Marino', value: 13.20)])
        ..myRankRow = <String, dynamic>{'rank': 1, 'value': 'NaN'};
      final LeaderboardRepository repo = LeaderboardRepository(api);

      final LeaderboardPage page = await repo.fetch(
        period: LeaderboardPeriod.week,
        metric: LeaderboardMetric.height,
        sport: Sport.kite,
        currentUserId: 'me',
      );

      // Data honesty: nessun rank "1" mostrato a chi non ha un valore reale.
      expect(page.you, isNull);
      expect(page.entries, hasLength(1));
    });

    test('finiteLeaderboardValue accetta solo numeri finiti', () {
      expect(finiteLeaderboardValue(12.5), 12.5);
      expect(finiteLeaderboardValue(12), 12.0);
      expect(finiteLeaderboardValue('12.5'), 12.5);
      expect(finiteLeaderboardValue('NaN'), isNull);
      expect(finiteLeaderboardValue('Infinity'), isNull);
      expect(finiteLeaderboardValue(double.nan), isNull);
      expect(finiteLeaderboardValue(double.infinity), isNull);
      expect(finiteLeaderboardValue(null), isNull);
      expect(finiteLeaderboardValue(<String, dynamic>{}), isNull);
    });
  });
```

E crea `tool/sql/smoke_leaderboard_blocks.sql`:

```sql
-- Smoke test per 20260906103000_leaderboard_blocks_enums.sql (A25, N330).
-- Gira come ruolo "postgres" via
--   tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_leaderboard_blocks.sql
--
-- Stessa struttura di tool/sql/smoke_leaderboard.sql e per la stessa
-- ragione: `refresh materialized view concurrently` non è ammesso dentro un
-- blocco di transazione esplicito, quindi il seed è reale (id riconoscibili
-- 'smoke-lbb-*' / uuid 'ffffffff-…'), con DELETE di pulizia sia in testa
-- (ripara un run precedente interrotto) sia in coda, e le sole verifiche che
-- richiedono l'impersonazione stanno in transazioni brevi con rollback.

\set ON_ERROR_STOP on

-- ============================================================
-- Cleanup pre-run.
-- ============================================================
delete from auth.users where id in (
  'ffffffff-1111-4111-8111-111111111111',
  'ffffffff-2222-4222-8222-222222222222'
);
delete from public.spots where id = 'ffffffff-3333-4333-8333-333333333333';

-- ============================================================
-- Seed: due utenti, uno spot, una sessione pubblica a testa.
-- A (max_jump_m 15.0) davanti a B (12.0).
-- ============================================================
insert into auth.users (id, email) values
  ('ffffffff-1111-4111-8111-111111111111', 'user-a-lbb@smoke.test'),
  ('ffffffff-2222-4222-8222-222222222222', 'user-b-lbb@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('ffffffff-3333-4333-8333-333333333333', 'Smoke Spot LB Blocks', 45.4, 9.2, 'IT', 'community', 'smoke');

insert into public.sessions (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('smoke-lbb-sess-0001', 'ffffffff-1111-4111-8111-111111111111', 'kite',
   'ffffffff-3333-4333-8333-333333333333', now(), 1800, 'public', now()),
  ('smoke-lbb-sess-0002', 'ffffffff-2222-4222-8222-222222222222', 'kite',
   'ffffffff-3333-4333-8333-333333333333', now(), 1800, 'public', now());

insert into public.session_metrics (session_id, max_jump_m, metrics)
values
  ('smoke-lbb-sess-0001', 15.0, '{}'::jsonb),
  ('smoke-lbb-sess-0002', 12.0, '{}'::jsonb);

refresh materialized view concurrently public.leaderboard_mv;

-- ============================================================
-- 1. Enum fuori dominio: 22023 (invalid_parameter_value), non una pagina
--    vuota che il client interpreterebbe come "nessuno in classifica".
-- ============================================================
do $$
begin
  perform * from public.get_leaderboard('anno', 'kite', 'max_jump_m', null, 50);
  raise exception 'get_leaderboard: periodo ''anno'' accettato';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_leaderboard('all', 'surf', 'max_jump_m', null, 50);
  raise exception 'get_leaderboard: sport ''surf'' accettato';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_leaderboard('all', 'kite', 'drop_privileges', null, 50);
  raise exception 'get_leaderboard: metrica arbitraria accettata';
exception when invalid_parameter_value then
  null;
end $$;

do $$
begin
  perform * from public.get_my_rank('all', 'kite', 'nope', null);
  raise exception 'get_my_rank: metrica arbitraria accettata';
exception when invalid_parameter_value then
  null;
end $$;

-- p_limit fuori scala viene clampato, non propagato.
do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 100000);
  if n <> 2 then
    raise exception 'get_leaderboard: attese 2 righe sullo spot smoke con p_limit enorme, trovate %', n;
  end if;
end $$;

-- ============================================================
-- 2. Senza blocchi: A e B si vedono a vicenda (baseline).
-- ============================================================
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"ffffffff-1111-4111-8111-111111111111","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50);
  if n <> 2 then
    raise exception 'baseline: A dovrebbe vedere 2 righe, trovate %', n;
  end if;
end $$;

reset role;
rollback;

-- ============================================================
-- 3. N330 — A blocca B: la riga di B sparisce dalla classifica di A, e
--    quella di A sparisce dalla classifica di B (direzione opposta, che
--    il bloccato non può nemmeno vedere nella propria RLS).
-- ============================================================
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"ffffffff-1111-4111-8111-111111111111","role":"authenticated"}', true);

insert into public.blocked_users (blocker_id, blocked_id)
values ('ffffffff-1111-4111-8111-111111111111', 'ffffffff-2222-4222-8222-222222222222');

do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50)
   where user_id = 'ffffffff-2222-4222-8222-222222222222';
  if n <> 0 then
    raise exception 'get_leaderboard: A vede ancora il bloccato B (% righe)', n;
  end if;
end $$;

-- A resta in classifica per se stesso.
do $$
declare n int;
begin
  select count(*) into n from public.get_my_rank(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid);
  if n <> 1 then
    raise exception 'get_my_rank: A dovrebbe restare classificato dopo aver bloccato, righe %', n;
  end if;
end $$;

select set_config('request.jwt.claims', '{"sub":"ffffffff-2222-4222-8222-222222222222","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50)
   where user_id = 'ffffffff-1111-4111-8111-111111111111';
  if n <> 0 then
    raise exception 'get_leaderboard: B vede ancora chi lo ha bloccato (% righe)', n;
  end if;
end $$;

reset role;
rollback;

-- ============================================================
-- 4. Anon: auth.uid() null → il filtro sui blocchi è neutro, si vedono
--    entrambe le righe.
-- ============================================================
begin;
set local role anon;

do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50);
  if n <> 2 then
    raise exception 'get_leaderboard (anon): attese 2 righe, trovate %', n;
  end if;
end $$;

reset role;
rollback;

-- ============================================================
-- 5. A25 — una riga con value non finito non entra in classifica. Il CHECK
--    di session_metrics la rifiuterebbe: è esattamente la riga storica da
--    cui difendersi, quindi va tolto il vincolo per fabbricarla. TUTTO
--    dentro una transazione con rollback (drop del vincolo compreso: se
--    un'asserzione fallisce a metà, il DB live non resta senza CHECK), e
--    con `refresh materialized view` NON concurrently, che è l'unica forma
--    ammessa dentro un blocco di transazione esplicito.
-- ============================================================
begin;

alter table public.session_metrics drop constraint session_metrics_max_jump_plausible;
update public.session_metrics set max_jump_m = 'NaN'::double precision
 where session_id = 'smoke-lbb-sess-0002';
refresh materialized view public.leaderboard_mv;

set local role anon;

do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50)
   where user_id = 'ffffffff-2222-4222-8222-222222222222';
  if n <> 0 then
    raise exception 'get_leaderboard: riga con value NaN esposta al client (% righe)', n;
  end if;
end $$;

-- E l'altra riga, sana, è ancora lì: il filtro scarta la riga, non la pagina.
do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard(
    'all', 'kite', 'max_jump_m', 'ffffffff-3333-4333-8333-333333333333'::uuid, 50)
   where user_id = 'ffffffff-1111-4111-8111-111111111111';
  if n <> 1 then
    raise exception 'get_leaderboard: la riga sana è sparita insieme a quella NaN (% righe)', n;
  end if;
end $$;

reset role;
rollback;

-- Il rollback ha ripristinato sia il CHECK sia il contenuto della matview.
do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'session_metrics_max_jump_plausible'
       and conrelid = 'public.session_metrics'::regclass
  ) then
    raise exception 'session_metrics_max_jump_plausible: il vincolo non è stato ripristinato dal rollback';
  end if;
end $$;

-- ============================================================
-- Cleanup finale + refresh per togliere le righe smoke dalla matview.
-- ============================================================
delete from auth.users where id in (
  'ffffffff-1111-4111-8111-111111111111',
  'ffffffff-2222-4222-8222-222222222222'
);
delete from public.spots where id = 'ffffffff-3333-4333-8333-333333333333';

refresh materialized view concurrently public.leaderboard_mv;

\echo 'SMOKE LEADERBOARD BLOCKS: tutti i controlli superati.'
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/data/leaderboard_providers_test.dart
```

Atteso: `type 'String' is not a subtype of type 'num' in type cast` alla riga `valueM: (row['value'] as num).toDouble()` (`leaderboard_providers.dart:207`) e, sul quarto test, `Undefined name 'finiteLeaderboardValue'`.

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_leaderboard_blocks.sql
```

Atteso: `ERROR: get_leaderboard: periodo 'anno' accettato` (oggi `get_leaderboard` è `language sql` e su un periodo inesistente restituisce semplicemente 0 righe).

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260906103000_leaderboard_blocks_enums.sql` (nuovo):

```sql
-- get_leaderboard / get_my_rank: enum validati, p_limit clampato, valori non
-- finiti scartati e blocchi rispettati (A25, N330).
--
-- 1. A25 — un `value` NaN ordina come il più grande di tutti in Postgres:
--    una sola riga avvelenata metteva il suo autore al rank 1 su ogni
--    periodo e faceva esplodere il cast lato client, lasciando la
--    Classifica vuota per TUTTI. I CHECK di session_metrics
--    (20260828090000 + 20260906102000) lo impediscono all'ingresso; questo
--    è il secondo strato, per le righe entrate prima della loro
--    validazione. Nella stessa passata: gli enum non erano validati
--    (`get_leaderboard('anno', …)` restituiva 0 righe invece di un errore,
--    indistinguibile da "classifica vuota") e p_limit era passato nudo al
--    LIMIT.
-- 2. N330 — nessuna delle due funzioni guardava blocked_users: bloccante e
--    bloccato restavano reciprocamente visibili in Classifica. Le funzioni
--    sono security definer, quindi vedono blocked_users in ENTRAMBE le
--    direzioni (la RLS di blocked_users nasconde al bloccato le righe in
--    cui è vittima). Con auth.uid() null (anon) il `not exists` è sempre
--    vero e il filtro resta neutro.
--
-- Nota sui rank: `rank` viene dalla matview e non viene ricalcolato dopo il
-- filtro, quindi la classifica di chi ha bloccato qualcuno può avere buchi
-- (1, 3, 4). È voluto: rinumerare mostrerebbe a due utenti due classifiche
-- diverse con gli stessi numeri, e il "rank" è una posizione reale, non un
-- indice di riga.

create or replace function public.get_leaderboard(
  p_period text, p_sport text, p_metric text, p_spot uuid default null, p_limit int default 50
) returns table (
  rank bigint, user_id uuid, username citext, display_name text, avatar_url text, value double precision
) language plpgsql stable security definer set search_path = public as $$
begin
  if p_period is null or p_period not in ('week', 'month', 'all') then
    raise exception 'get_leaderboard: periodo non valido (%)', p_period using errcode = '22023';
  end if;
  if p_sport is null or p_sport not in ('kite', 'wing') then
    raise exception 'get_leaderboard: sport non valido (%)', p_sport using errcode = '22023';
  end if;
  if p_metric is null or p_metric not in
     ('max_jump_m', 'max_speed_kn', 'distance_m', 'total_airtime_s', 'foil_time_s') then
    raise exception 'get_leaderboard: metrica non valida (%)', p_metric using errcode = '22023';
  end if;

  return query
    select lb.rank, lb.user_id, p.username, p.display_name, p.avatar_url, lb.value
      from public.leaderboard_mv lb
      join public.profiles p on p.id = lb.user_id
     where lb.period = p_period
       and lb.sport = p_sport
       and lb.metric = p_metric
       and lb.spot_key = coalesce(p_spot, '00000000-0000-0000-0000-000000000000'::uuid)
       and lb.value = lb.value                                  -- falso per NaN
       and lb.value <> 'Infinity'::double precision
       and lb.value <> '-Infinity'::double precision
       and not exists (
         select 1 from public.blocked_users b
          where (b.blocker_id = auth.uid() and b.blocked_id = lb.user_id)
             or (b.blocker_id = lb.user_id and b.blocked_id = auth.uid())
       )
     order by lb.rank
     limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;
grant execute on function public.get_leaderboard(text, text, text, uuid, int) to authenticated, anon;

-- get_my_rank: stessi enum, stesso filtro sui valori non finiti. I blocchi
-- non c'entrano (è la propria riga), ma un NaN sulla propria riga
-- produrrebbe una card "You · rank 1" falsa.
create or replace function public.get_my_rank(
  p_period text, p_sport text, p_metric text, p_spot uuid default null
) returns table (rank bigint, value double precision)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_period is null or p_period not in ('week', 'month', 'all') then
    raise exception 'get_my_rank: periodo non valido (%)', p_period using errcode = '22023';
  end if;
  if p_sport is null or p_sport not in ('kite', 'wing') then
    raise exception 'get_my_rank: sport non valido (%)', p_sport using errcode = '22023';
  end if;
  if p_metric is null or p_metric not in
     ('max_jump_m', 'max_speed_kn', 'distance_m', 'total_airtime_s', 'foil_time_s') then
    raise exception 'get_my_rank: metrica non valida (%)', p_metric using errcode = '22023';
  end if;

  return query
    select lb.rank, lb.value
      from public.leaderboard_mv lb
     where lb.period = p_period
       and lb.sport = p_sport
       and lb.metric = p_metric
       and lb.spot_key = coalesce(p_spot, '00000000-0000-0000-0000-000000000000'::uuid)
       and lb.user_id = auth.uid()
       and lb.value = lb.value
       and lb.value <> 'Infinity'::double precision
       and lb.value <> '-Infinity'::double precision;
end $$;
grant execute on function public.get_my_rank(text, text, text, uuid) to authenticated, anon;
```

`lib/data/community/leaderboard_providers.dart` — subito sopra `class LeaderboardRepository` (riga 139) aggiungi:

```dart
/// `value`/`rank` che arrivano dal server come qualcosa che non è un numero
/// finito → `null`, e la riga viene scartata (A25).
///
/// Un `double precision` NaN non è rappresentabile in JSON: PostgREST lo
/// serializza come la stringa `"NaN"`, quindi il vecchio
/// `(row['value'] as num).toDouble()` non lanciava un errore "leggibile" ma
/// un `TypeError` che faceva fallire l'intero provider — e la Classifica
/// diventava vuota per tutti gli utenti, non solo per chi aveva la riga
/// avvelenata. Da E8.4 il server filtra già i non finiti; questa resta la
/// difesa del client, che è l'unica a valere anche su una risposta
/// cacheata o su un backend più vecchio.
double? finiteLeaderboardValue(Object? raw) {
  final double? parsed = switch (raw) {
    final num n => n.toDouble(),
    final String s => double.tryParse(s),
    _ => null,
  };
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}
```

Nel corpo di `fetch` (righe 160-191, versione prodotta da E1.13) sostituisci la costruzione di `entries` e di `you` con:

```dart
    // Righe malformate scartate una a una: una sola riga rotta non deve mai
    // svuotare la classifica di tutti (A25).
    final List<LeaderboardEntry> entries = <LeaderboardEntry>[];
    for (final Map<String, dynamic> row in rows) {
      if (currentUserId != null && row['user_id'] == currentUserId) continue;
      final LeaderboardEntry? entry = _parseEntry(row, sport);
      if (entry != null) entries.add(entry);
    }
    entries.sort((a, b) => a.rank.compareTo(b.rank));

    LeaderboardEntry? you;
    if (myRow != null) {
      final double? value = finiteLeaderboardValue(myRow['value']);
      final Object? rank = myRow['rank'];
      if (value != null && rank is num) {
        you = LeaderboardEntry(
          rank: rank.toInt(),
          name: 'You',
          sport: sport,
          jumpsCount: null,
          valueM: value,
          isYou: true,
        );
      }
    }
    return LeaderboardPage(entries: entries, you: you);
```

e `_parseEntry` (righe 194-209) con:

```dart
  /// `null` quando la riga non è utilizzabile (`value` non finito, `rank`
  /// non numerico): la riga viene saltata, la pagina resta valida.
  LeaderboardEntry? _parseEntry(Map<String, dynamic> row, Sport sport) {
    final double? value = finiteLeaderboardValue(row['value']);
    final Object? rank = row['rank'];
    if (value == null || rank is! num) return null;

    final String? displayName = row['display_name'] as String?;
    final String? username = row['username'] as String?;
    final String name = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName
        : ((username != null && username.trim().isNotEmpty) ? username : 'Rider');
    return LeaderboardEntry(
      rank: rank.toInt(),
      name: name,
      sport: sport,
      // No jump count column in `leaderboard_mv` (T5) — never fabricated,
      // see `community_models.dart`'s doc comment on this field.
      jumpsCount: null,
      valueM: value,
    );
  }
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter analyze                                   # atteso: No issues found!
flutter test test/data/leaderboard_providers_test.dart test/ui/leaderboard_test.dart
# atteso: All tests passed!

tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' \
  -f supabase/migrations/20260906103000_leaderboard_blocks_enums.sql -c 'rollback'
# atteso: CREATE FUNCTION, GRANT, CREATE FUNCTION, GRANT, ROLLBACK — nessun ERROR

tool/db.sh push
# atteso: "Applying migration 20260906103000_leaderboard_blocks_enums.sql"

tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_leaderboard_blocks.sql
# atteso: 'SMOKE LEADERBOARD BLOCKS: tutti i controlli superati.'
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_leaderboard.sql
# atteso: 'SMOKE LEADERBOARD: tutti i controlli superati.' (nessuna regressione
# sulle funzioni riscritte)
```

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260906103000_leaderboard_blocks_enums.sql \
        tool/sql/smoke_leaderboard_blocks.sql \
        lib/data/community/leaderboard_providers.dart \
        test/data/leaderboard_providers_test.dart
git commit -m "fix(leaderboard): valori non finiti scartati, enum validati e blocchi rispettati da get_leaderboard/get_my_rank (A25, N330)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.5: Follow e commenti — grafo non più esportabile, follower rimovibile, DELETE consegnate in realtime

**Chiude:** N249, A26, N109
**Files:**
- Create: `supabase/migrations/20260906104000_follows_privacy_comments_realtime.sql`
- Create: `tool/sql/smoke_follows_privacy.sql`
- Modify: `lib/data/community/profile_repository.dart:97-99` (nuova eccezione subito dopo `ProfileUsernameRejectedException`), `:127-128` (i due `count` dell'interfaccia → un solo `fetchFollowCounts`), `:188-196` (implementazione REST → RPC), `:209-218` (`follow`: 42501 mappato), `:393-397` (`ProfileRepository.counts`, versione prodotta da E1.13 con `Future.wait`)
- Modify: `lib/ui/foundation/widgets/mini_profile_sheet.dart:101-114` (`_handleFollowTap`, nella versione con `KiteLog` prodotta da E0.7)
- Modify: `test/data/profile_repository_test.dart:53-61` (`FakeProfileApi`) e, in coda, le fake `_ThrowingProfileApi`/`_SlowProfileApi` + il test di parallelismo introdotti da E1.13
- Modify: `test/ui/feed_test.dart:50-54` (`_FakeProfileApi`), `:60-67` (flag di errore), `:720-757` (nuovo test accanto a quello esistente)
- Modify: `test/ui/profile_paywall_test.dart:68-72` (`_FakeProfileApi`) e la fake `_FailingProfileApi` aggiunta da E1.13
- Modify: `test/data/supabase_contract_test.dart` (creato da E1.17 — gruppo `SupabaseProfileApi`: il test `countFollowers/countFollowing` viene sostituito)
- Test: `test/data/profile_repository_test.dart`, `test/data/supabase_contract_test.dart`, `test/ui/feed_test.dart`, `tool/sql/smoke_follows_privacy.sql`
**Interfaces:**
- Consumes: `ProfileCounts({required int followers, required int following})` (`lib/data/community/profile_repository.dart:66-71`); `ProfileRepository.counts(String userId)` nella forma parallela di E1.13; `profileCountsProvider`/`miniProfileProvider` `autoDispose` (E1.13); `KiteLog.w(String tag, String message, {Object? error, StackTrace? stackTrace})` (E0.7); `MockSupabase`/`CapturedRequest`/`jsonRows` (`test/fixtures/mock_supabase.dart`, E1.17); `public.is_blocked_by(uuid)` e il trigger `blocked_users_sever_follows`; le policy `follows_select`/`follows_del` di `20260804114313_social.sql:88,90`.
- Produces: `ProfileApi.fetchFollowCounts(String userId) → Future<ProfileCounts>` (sostituisce `countFollowers`/`countFollowing`, che spariscono dall'interfaccia); `class ProfileFollowBlockedException implements Exception` (const, senza campi); lato DB `public.follow_counts(uuid) returns table (followers integer, following integer)` (security definer, execute a `authenticated, anon`), `follows_select` ristretta a `follower_id = auth.uid() or followee_id = auth.uid()`, `follows_del` estesa al followee, `public.comments` con `replica identity full`. E8.6 aggiunge altri metodi alla stessa interfaccia `ProfileApi` e alle stesse tre fake.

- [ ] **Step 1: Scrivi il test che fallisce**

`tool/sql/smoke_follows_privacy.sql` (nuovo):

```sql
-- Smoke test per 20260906104000_follows_privacy_comments_realtime.sql
-- (N249, A26, N109).
-- Gira come ruolo "postgres" via
--   tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_follows_privacy.sql
-- Stessa tecnica di tool/sql/smoke_social_hardening.sql: transazione +
-- rollback, utenti finti dentro la transazione, `set local role` +
-- set_config('request.jwt.claims', …) per impersonare authenticated/anon.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('11111111-1111-4111-8111-111111111111', 'user-a-fp@smoke.test'),
  ('22222222-2222-4222-8222-222222222222', 'user-b-fp@smoke.test'),
  ('33333333-3333-4333-8333-333333333333', 'user-c-fp@smoke.test');

-- A segue B (come A, l'unica direzione che follows_own ammette).
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}', true);
insert into public.follows (follower_id, followee_id)
values ('11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222');

-- ============================================================
-- 1. N249 — C, autenticato ma estraneo, non vede la riga A→B.
-- ============================================================
select set_config('request.jwt.claims', '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.follows
   where follower_id = '11111111-1111-4111-8111-111111111111'
     and followee_id = '22222222-2222-4222-8222-222222222222';
  if n <> 0 then
    raise exception 'follows_select: un terzo utente legge ancora il grafo (% righe)', n;
  end if;
end $$;

-- A e B, che sono le due parti in causa, la vedono ancora (serve a
-- isFollowing lato client e alla policy sessions_followers_select).
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.follows
   where follower_id = '11111111-1111-4111-8111-111111111111';
  if n <> 1 then
    raise exception 'follows_select: A non vede più la propria follow (% righe)', n;
  end if;
end $$;

select set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.follows
   where followee_id = '22222222-2222-4222-8222-222222222222';
  if n <> 1 then
    raise exception 'follows_select: B non vede chi lo segue (% righe)', n;
  end if;
end $$;

-- ============================================================
-- 2. N249 — i contatori restano pubblici via RPC, anche per un guest.
-- ============================================================
reset role;
set local role anon;
do $$
declare f int; g int;
begin
  select followers, following into f, g
    from public.follow_counts('22222222-2222-4222-8222-222222222222'::uuid);
  if f <> 1 or g <> 0 then
    raise exception 'follow_counts(B): attesi 1 follower / 0 following, trovati % / %', f, g;
  end if;
  select followers, following into f, g
    from public.follow_counts('11111111-1111-4111-8111-111111111111'::uuid);
  if f <> 0 or g <> 1 then
    raise exception 'follow_counts(A): attesi 0 follower / 1 following, trovati % / %', f, g;
  end if;
end $$;
reset role;

-- ============================================================
-- 3. A26 — il followee può togliersi un follower (prima poteva solo il
--    follower stesso).
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated"}', true);
do $$
declare n int;
begin
  delete from public.follows
   where follower_id = '11111111-1111-4111-8111-111111111111'
     and followee_id = '22222222-2222-4222-8222-222222222222';
  get diagnostics n = row_count;
  if n <> 1 then
    raise exception 'follows_del: il followee non ha potuto rimuovere il proprio follower (% righe)', n;
  end if;
end $$;

-- Ma un estraneo continua a non poter cancellare le follow altrui: la
-- policy non lo autorizza, quindi la DELETE non tocca nessuna riga.
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}', true);
insert into public.follows (follower_id, followee_id)
values ('11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222');

select set_config('request.jwt.claims', '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);
do $$
declare n int;
begin
  delete from public.follows
   where follower_id = '11111111-1111-4111-8111-111111111111'
     and followee_id = '22222222-2222-4222-8222-222222222222';
  get diagnostics n = row_count;
  if n <> 0 then
    raise exception 'follows_del: un estraneo ha cancellato una follow altrui (% righe)', n;
  end if;
end $$;

reset role;

-- ============================================================
-- 4. N109 — comments ha replica identity FULL, altrimenti Realtime scarta
--    le DELETE filtrate per session_id (la PK è solo `id`).
-- ============================================================
do $$
declare v "char";
begin
  select relreplident into v from pg_class where oid = 'public.comments'::regclass;
  if v <> 'f' then
    raise exception 'comments: replica identity attesa f (full), trovata %', v;
  end if;
end $$;

rollback;

\echo 'SMOKE FOLLOWS PRIVACY: tutti i controlli superati.'
```

In `test/data/profile_repository_test.dart`, in coda a `main()`, aggiungi:

```dart
  group('contatori follow e follow bloccata (E8.5)', () {
    test('counts passa da un solo round trip (RPC follow_counts, N249)', () async {
      final FakeProfileApi api = FakeProfileApi()
        ..follows.addAll(<(String, String)>{('a', 'u1'), ('b', 'u1'), ('u1', 'c')});
      final ProfileRepository repo = ProfileRepository(api);

      final ProfileCounts counts = await repo.counts('u1');

      expect(counts.followers, 2);
      expect(counts.following, 1);
      expect(api.callLog.where((String c) => c.startsWith('fetchFollowCounts')), hasLength(1));
    });

    test('follow rifiutata per blocco propaga ProfileFollowBlockedException (A26)', () async {
      final _BlockedFollowApi api = _BlockedFollowApi();
      final ProfileRepository repo = ProfileRepository(api);

      await expectLater(
        repo.follow(followerId: 'me', followeeId: 'blocker'),
        throwsA(isA<ProfileFollowBlockedException>()),
      );
    });
  });
```

e, in fondo al file (fuori da `main()`):

```dart
/// Il server rifiuta la follow con 42501 quando fra i due utenti esiste un
/// blocco (`follows_own`): la fake riproduce la traduzione già fatta da
/// `SupabaseProfileApi.follow`.
class _BlockedFollowApi extends FakeProfileApi {
  @override
  Future<void> follow({required String followerId, required String followeeId}) async {
    throw const ProfileFollowBlockedException();
  }
}
```

In `test/ui/feed_test.dart`, accanto al test `a failed Follow tap …` (righe 720-757), aggiungi:

```dart
    testWidgets(
      'A26: Follow rifiutata perché si è bloccati mostra "Non disponibile", non un invito a riprovare',
      (tester) async {
        final _FakeFeedApi feedApi = _FakeFeedApi()
          ..sessions.add(
            _row(id: 'feed-marco-1', userId: 'marco-id', authorName: 'Marco Fadda', startedAt: fixedNow),
          );
        final _FakeProfileApi profileApi = _FakeProfileApi()
          ..profiles['marco-id'] = {'id': 'marco-id', 'username': 'marcof'}
          ..throwBlockedOnFollow = true;

        await tester.pumpWidget(
          _wrap(
            const FeedScreen(),
            overrides: [
              ...repoOverride(feedApi),
              ...profileOverride(profileApi),
              ..._signedInOverrides('me'),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Marco Fadda — open profile').first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('FOLLOW'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Non disponibile'), findsOneWidget);
        expect(find.text('Aggiornamento non riuscito. Riprova.'), findsNothing);
        expect(find.text('FOLLOW'), findsOneWidget);
      },
    );
```

e nel fake `_FakeProfileApi` dello stesso file, accanto a `throwOnFollow` (riga 62):

```dart
  bool throwBlockedOnFollow = false;
```

con `follow` (righe 65-67) che diventa:

```dart
  @override
  Future<void> follow({required String followerId, required String followeeId}) async {
    if (throwBlockedOnFollow) throw const ProfileFollowBlockedException();
    if (throwOnFollow) throw Exception('network down');
  }
```

In `test/data/supabase_contract_test.dart` (E1.17), nel gruppo `SupabaseProfileApi`, sostituisci il test `countFollowers/countFollowing: HEAD con Prefer count=exact sulle colonne giuste` con:

```dart
    test('fetchFollowCounts: una sola RPC follow_counts con p_user (N249)', () async {
      final MockSupabase mock = MockSupabase(
        (_) => jsonRows([
          {'followers': 7, 'following': 3},
        ]),
      );
      addTearDown(mock.dispose);

      final ProfileCounts counts = await SupabaseProfileApi(mock.client).fetchFollowCounts('u1');

      expect(counts.followers, 7);
      expect(counts.following, 3);
      // `follows` non è più leggibile in blocco: un `count` REST tornerebbe 0.
      expect(mock.requests, hasLength(1));
      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/rest/v1/rpc/follow_counts');
      expect(req.json, {'p_user': 'u1'});
    });

    test('follow: 42501 (blocco) diventa ProfileFollowBlockedException (A26)', () async {
      final MockSupabase mock = MockSupabase(
        (_) => http.Response(
          jsonEncode({
            'code': '42501',
            'message': 'new row violates row-level security policy for table "follows"',
          }),
          403,
          headers: const {'content-type': 'application/json'},
        ),
      );
      addTearDown(mock.dispose);

      await expectLater(
        SupabaseProfileApi(mock.client).follow(followerId: 'me', followeeId: 'blocker'),
        throwsA(isA<ProfileFollowBlockedException>()),
      );
    });
```

(servono in testa al file `import 'dart:convert';` e `import 'package:http/http.dart' as http;`, se E1.17 non li ha già.)

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/data/profile_repository_test.dart test/ui/feed_test.dart test/data/supabase_contract_test.dart
```

Atteso: errori di compilazione `The method 'fetchFollowCounts' isn't defined for the type 'FakeProfileApi'` e `Undefined name 'ProfileFollowBlockedException'`.

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_follows_privacy.sql
```

Atteso: `ERROR: follows_select: un terzo utente legge ancora il grafo (1 righe)`.

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260906104000_follows_privacy_comments_realtime.sql` (nuovo):

```sql
-- Grafo delle follow, rimozione del follower, DELETE dei commenti in
-- realtime (N249, A26, N109).

-- ============================================================
-- 1. N249 — `follows_select using (true)` rendeva l'intero grafo sociale
--    (chi segue chi, per tutti gli iscritti) scaricabile con un GET
--    /rest/v1/follows?select=follower_id,followee_id da qualunque utente
--    autenticato. Nessuna schermata dell'app mostra quell'informazione: il
--    client usa `follows` solo per i contatori e per sapere se segue già
--    qualcuno. Restringere alla propria riga non rompe né l'una né l'altra
--    cosa, e non rompe `sessions_followers_select` (la sua subquery cerca
--    proprio la riga con follower_id = auth.uid(), che resta visibile).
-- ============================================================
drop policy if exists follows_select on public.follows;
create policy follows_select on public.follows for select to authenticated
  using (follower_id = auth.uid() or followee_id = auth.uid());

-- I contatori restano pubblici, ma passano da una funzione che non espone
-- le coppie. Security definer per bypassare la policy qui sopra; eseguibile
-- anche da anon, così un guest vede i numeri veri invece di 0.
create or replace function public.follow_counts(p_user uuid)
returns table (followers integer, following integer)
language sql stable security definer set search_path = public as $$
  select
    (select count(*)::integer from public.follows f where f.followee_id = p_user),
    (select count(*)::integer from public.follows f where f.follower_id = p_user);
$$;
revoke execute on function public.follow_counts(uuid) from public;
grant execute on function public.follow_counts(uuid) to authenticated, anon;

-- ============================================================
-- 2. A26 — `follows_del using (follower_id = auth.uid())`: solo chi segue
--    poteva sciogliere la relazione. Chi veniva seguito no, nemmeno da chi
--    aveva appena molestato: doveva bloccare (che dal 20260828090000
--    recide la follow) o restare seguito. Il followee ottiene la stessa
--    facoltà del follower.
-- ============================================================
drop policy if exists follows_del on public.follows;
create policy follows_del on public.follows for delete to authenticated
  using (follower_id = auth.uid() or followee_id = auth.uid());

-- ============================================================
-- 3. N109 — `comments` è nella publication supabase_realtime dal
--    20260804172633, ma con replica identity DEFAULT l'old record di una
--    DELETE contiene solo la PK (`id`). Il client si iscrive filtrando per
--    `session_id` (feed_providers.dart:230-235), quindi Realtime non
--    riesce a far matchare il filtro e l'evento non viene MAI consegnato:
--    la nota nella migration del 2026-08-04 ("il client re-fetcha su
--    qualunque evento") non regge, perché non arriva alcun evento su cui
--    re-fetchare. Con FULL l'old record porta tutte le colonne, session_id
--    compreso. Tabella piccola (commenti ≤500 caratteri), costo WAL
--    trascurabile. `reactions` non ha il problema: la sua PK include già
--    session_id.
-- ============================================================
alter table public.comments replica identity full;
```

`lib/data/community/profile_repository.dart` — subito dopo `ProfileUsernameRejectedException` (riga 99) aggiungi:

```dart
/// Il server ha rifiutato la follow con 42501: fra i due utenti esiste un
/// blocco, in una direzione o nell'altra (`follows_own`,
/// `20260828090000_integrity_hardening`). Non è un guasto transitorio —
/// riprovare non cambierà nulla — quindi la UI mostra "Non disponibile" e
/// non invita al retry.
class ProfileFollowBlockedException implements Exception {
  const ProfileFollowBlockedException();
}
```

Sostituisci le righe 127-128 dell'interfaccia con:

```dart
  /// Contatori pubblici di [userId] in un solo round trip. Da E8.5
  /// `follows` non è più leggibile in blocco (`follows_select` mostra solo
  /// le righe in cui l'utente è coinvolto), quindi i due `count` REST sono
  /// sostituiti dalla RPC security definer `follow_counts`, eseguibile
  /// anche da anon.
  Future<ProfileCounts> fetchFollowCounts(String userId);
```

Sostituisci l'implementazione (righe 188-196) con:

```dart
  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async {
    final dynamic result = await _client.rpc('follow_counts', params: {'p_user': userId});
    final List<Map<String, dynamic>> rows = (result as List).cast<Map<String, dynamic>>();
    if (rows.isEmpty) return const ProfileCounts(followers: 0, following: 0);
    final Map<String, dynamic> row = rows.first;
    return ProfileCounts(
      followers: (row['followers'] as num?)?.toInt() ?? 0,
      following: (row['following'] as num?)?.toInt() ?? 0,
    );
  }
```

e `follow` (righe 209-218) con:

```dart
  @override
  Future<void> follow({required String followerId, required String followeeId}) async {
    try {
      await _client.from('follows').insert({'follower_id': followerId, 'followee_id': followeeId});
    } on PostgrestException catch (e) {
      // Already following (racing double tap) — idempotent no-op, same
      // spirit as `SupabaseFeedApi.addReaction`'s identical 23505 guard.
      if (e.code == '23505') return;
      // `follows_own` rifiuta la follow quando esiste un blocco fra i due:
      // è un no, non un guasto (A26).
      if (e.code == '42501') throw const ProfileFollowBlockedException();
      rethrow;
    }
  }
```

`ProfileRepository.counts` (righe 393-397, versione E1.13) diventa:

```dart
  /// Un solo round trip: la RPC `follow_counts` restituisce entrambi i
  /// numeri (N249 — prima erano due `count` REST su `follows`, tabella che
  /// da E8.5 non è più leggibile in blocco).
  Future<ProfileCounts> counts(String userId) => _api.fetchFollowCounts(userId);
```

`lib/ui/foundation/widgets/mini_profile_sheet.dart` — il `try/catch` di `_handleFollowTap` (righe 105-114, versione E0.7) diventa:

```dart
    try {
      await toggleFollowAction(ref, widget.userId, currentlyFollowing: widget.data.isFollowing);
    } on ProfileFollowBlockedException catch (e, st) {
      // A26: fra i due utenti c'è un blocco. Riprovare non serve a nulla e
      // il messaggio non deve rivelare chi ha bloccato chi.
      KiteLog.w('mini_profile', 'follow rifiutata: blocco fra i due utenti', error: e, stackTrace: st);
      _toast('Non disponibile');
    } catch (e, st) {
      KiteLog.w('mini_profile', 'toggleFollow fallita', error: e, stackTrace: st);
      _toast('Aggiornamento non riuscito. Riprova.');
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
```

Infine adegua le tre fake all'interfaccia nuova.

`test/data/profile_repository_test.dart` — sostituisci le righe 53-61 con:

```dart
  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async {
    callLog.add('fetchFollowCounts:$userId');
    return ProfileCounts(
      followers: follows.where((pair) => pair.$2 == userId).length,
      following: follows.where((pair) => pair.$1 == userId).length,
    );
  }
```

nella fake `_ThrowingProfileApi` (E1.13) sostituisci i due override dei conteggi con:

```dart
  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async =>
      throw const SocketExceptionStub();
```

ed elimina la fake `_SlowProfileApi` e il test `ProfileRepository.counts lancia followers e following in parallelo (N264)` (E1.13): con una sola RPC non c'è più nulla da parallelizzare, e il test `counts passa da un solo round trip` scritto allo Step 1 copre lo stesso obiettivo (nessun round trip di troppo).

`test/ui/feed_test.dart` — sostituisci le righe 50-54 con:

```dart
  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async =>
      const ProfileCounts(followers: 3, following: 5);
```

`test/ui/profile_paywall_test.dart` — sostituisci le righe 68-72 (nella versione E1.13, che conta le coppie di `follows`) con:

```dart
  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async => ProfileCounts(
    followers: follows.where((pair) => pair.$2 == userId).length,
    following: follows.where((pair) => pair.$1 == userId).length,
  );
```

e nella fake `_FailingProfileApi` (E1.13) sostituisci i due override con:

```dart
  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async {
    if (failing) throw Exception('rete non disponibile');
    return const ProfileCounts(followers: 0, following: 0);
  }
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter analyze     # atteso: No issues found!
flutter test        # atteso: All tests passed!

tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' \
  -f supabase/migrations/20260906104000_follows_privacy_comments_realtime.sql -c 'rollback'
# atteso: DROP POLICY, CREATE POLICY, CREATE FUNCTION, REVOKE, GRANT,
# DROP POLICY, CREATE POLICY, ALTER TABLE, ROLLBACK — nessun ERROR

tool/db.sh push
# atteso: "Applying migration 20260906104000_follows_privacy_comments_realtime.sql"

tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_follows_privacy.sql
# atteso: 'SMOKE FOLLOWS PRIVACY: tutti i controlli superati.'
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_integrity_hardening.sql
# atteso: nessuna regressione su sessions_followers_select, che legge follows
# attraverso la policy appena ristretta.
```

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260906104000_follows_privacy_comments_realtime.sql \
        tool/sql/smoke_follows_privacy.sql \
        lib/data/community/profile_repository.dart \
        lib/ui/foundation/widgets/mini_profile_sheet.dart \
        test/data/profile_repository_test.dart test/data/supabase_contract_test.dart \
        test/ui/feed_test.dart test/ui/profile_paywall_test.dart
git commit -m "fix(social): grafo delle follow non più esportabile, follower rimovibile dal followee, DELETE dei commenti consegnate in realtime (N249, A26, N109)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.6: `profiles` — home spot fuori dalla portata di anon, domini validati, avatar rimovibile

**Chiude:** N239, N97, N252
**Files:**
- Create: `supabase/migrations/20260906105000_profiles_privacy_avatars.sql`
- Create: `tool/sql/smoke_profiles_privacy.sql`
- Modify: `lib/data/community/profile_repository.dart:105-108` (doc + nuovo metodo `fetchMyProfile` nell'interfaccia), `:125` (nuovo `removeAvatarObject` accanto a `uploadAvatarBytes`), `:143` (`_kProfileSelect`), `:151-153` (`fetchProfile` + implementazione di `fetchMyProfile`), `:172-186` (implementazione di `removeAvatarObject` accanto a `uploadAvatarBytes`), `:336-340` (`ProfileRepository.fetchProfile` + nuovo `fetchMyProfile`), `:376-382` (`uploadAvatar` + nuovo `removeAvatar`), `:431-439` (`pushOnboardingProfileIfNeeded`: legge il proprio profilo via RPC), `:493-502` (`myProfileProvider`, versione `autoDispose` di E1.13), `:560-566` (nuova `removeAvatarAction` accanto a `uploadAvatarAction`)
- Modify: `lib/ui/screens/profile/profile_screen.dart:510-531` (nuovo `_removeAvatar` accanto a `_pickAvatar`), `:577-589` (bottone "Rimuovi foto" sotto l'avatar nello sheet)
- Modify: `test/data/profile_repository_test.dart:20-27` (`FakeProfileApi`: `currentUserId` + `fetchMyProfile`), `:47-51` (`removeAvatarObject`)
- Modify: `test/ui/profile_paywall_test.dart:32-40` (`_FakeProfileApi`), `test/ui/feed_test.dart:35-40` (`_FakeProfileApi`)
- Modify: `test/data/supabase_contract_test.dart` (gruppo `SupabaseProfileApi`, creato da E1.17: il test `fetchProfile: colonne esatte e maybeSingle` cambia asserzione)
- Test: `test/data/profile_repository_test.dart`, `test/data/supabase_contract_test.dart`, `test/ui/profile_paywall_test.dart`, `tool/sql/smoke_profiles_privacy.sql`
**Interfaces:**
- Consumes: `Profile({required String id, String? username, String? displayName, String? avatarUrl, String? homeSpotId, String? level, List<String> sports})` (`lib/data/community/profile_repository.dart:34-64`); `ProfileRepository._parseProfile` (`:462-472`); `myProfileProvider` `autoDispose` (E1.13); `KiteLog.w(...)` e l'import di `kite_log.dart` già aggiunto a `profile_screen.dart` da E0.7; `KiteOutlineButton({required KiteColors colors, required String label, required VoidCallback? onPressed})` (`lib/ui/foundation/widgets/kite_buttons.dart:69-104`, già importato da `profile_screen.dart:71`); `MockSupabase`/`CapturedRequest`/`jsonRows` (E1.17); `realProfileOverrides(String userId, _FakeProfileApi api)` (`test/ui/profile_paywall_test.dart:466-471`, che firma sempre l'utente `'u1'`); la forma guardata degli `add constraint` introdotta da E8.3; `ProfileApi` come lasciata da E8.5.
- Produces: `ProfileApi.fetchMyProfile() → Future<Map<String, dynamic>?>` e `ProfileApi.removeAvatarObject(String userId) → Future<void>`; `ProfileRepository.fetchMyProfile() → Future<Profile?>` e `ProfileRepository.removeAvatar(String userId) → Future<void>`; `Future<void> removeAvatarAction(WidgetRef ref)`; chiave widget `ValueKey('profile-remove-avatar')` e copy `'Rimuovi foto'` / `'Rimozione avatar non riuscita. Riprova.'`; lato DB `public.get_my_profile()` (security definer, execute solo ad `authenticated`), i CHECK `profiles_avatar_url_own_bucket` e `profiles_sports_domain`, la policy `avatars_delete_own` su `storage.objects`, e `public.profiles` con SELECT concesso ad `anon`/`authenticated` solo su `(id, username, display_name, avatar_url, created_at)`.

- [ ] **Step 1: Scrivi il test che fallisce**

`tool/sql/smoke_profiles_privacy.sql` (nuovo):

```sql
-- Smoke test per 20260906105000_profiles_privacy_avatars.sql (N239, N97, N252).
-- Gira come ruolo "postgres" via
--   tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_profiles_privacy.sql
-- Transazione + rollback, utenti finti dentro la transazione, `set local
-- role` + set_config('request.jwt.claims', …) per impersonare
-- authenticated/anon.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('44444444-4444-4444-8444-444444444444', 'user-a-pp@smoke.test'),
  ('55555555-5555-4555-8555-555555555555', 'user-b-pp@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('66666666-6666-4666-8666-666666666666', 'Smoke Spot Profiles', 45.4, 9.2, 'IT', 'community', 'smoke');

update public.profiles
   set home_spot_id = '66666666-6666-4666-8666-666666666666',
       level = 'intermediate',
       sports = array['kite']::text[]
 where id = '44444444-4444-4444-8444-444444444444';

-- ============================================================
-- 1. N239 — home_spot_id/level/sports non sono più leggibili via REST né
--    da anon né da un altro utente autenticato (la revoke è per colonna
--    sull'intera tabella: vale anche per se stessi, il proprio profilo
--    passa da get_my_profile).
-- ============================================================
set local role anon;
do $$
begin
  perform home_spot_id from public.profiles where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles: anon legge ancora home_spot_id';
exception when insufficient_privilege then
  null;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"55555555-5555-4555-8555-555555555555","role":"authenticated"}', true);
do $$
begin
  perform sports from public.profiles where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles: un altro autenticato legge ancora sports';
exception when insufficient_privilege then
  null;
end $$;

-- Le colonne pubbliche restano leggibili: feed, mini-profilo e classifica
-- vivono su queste quattro.
do $$
declare n int;
begin
  select count(*) into n from (
    select id, username, display_name, avatar_url from public.profiles
     where id = '44444444-4444-4444-8444-444444444444'
  ) t;
  if n <> 1 then
    raise exception 'profiles: le colonne pubbliche non sono più leggibili (% righe)', n;
  end if;
end $$;
reset role;

-- ============================================================
-- 2. N239 — il proprio profilo completo passa da get_my_profile, che è
--    negata ad anon.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated"}', true);
do $$
declare v uuid;
begin
  select home_spot_id into v from public.get_my_profile();
  if v is distinct from '66666666-6666-4666-8666-666666666666'::uuid then
    raise exception 'get_my_profile: home_spot_id atteso lo spot smoke, trovato %', v;
  end if;
end $$;

-- E vede SOLO il proprio, mai quello di un altro.
do $$
declare n int;
begin
  select count(*) into n from public.get_my_profile();
  if n <> 1 then
    raise exception 'get_my_profile: attesa 1 riga (la propria), trovate %', n;
  end if;
end $$;
reset role;

set local role anon;
do $$
begin
  perform * from public.get_my_profile();
  raise exception 'get_my_profile: chiamabile da anon';
exception when insufficient_privilege then
  null;
end $$;
reset role;

-- ============================================================
-- 3. N97 — dominio di avatar_url e sports.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated"}', true);

do $$
begin
  update public.profiles set avatar_url = 'https://attacker.tld/pixel.jpg'
   where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles_avatar_url_own_bucket: URL esterno accettato';
exception when check_violation then
  null;
end $$;

do $$
begin
  update public.profiles
     set avatar_url = 'https://xwjmljzunlhhexthtsuf.supabase.co/storage/v1/object/public/avatars/55555555-5555-4555-8555-555555555555/avatar.jpg'
   where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles_avatar_url_own_bucket: avatar di un ALTRO utente accettato';
exception when check_violation then
  null;
end $$;

-- Il proprio, con il cache-busting che il client aggiunge, passa.
update public.profiles
   set avatar_url = 'https://xwjmljzunlhhexthtsuf.supabase.co/storage/v1/object/public/avatars/44444444-4444-4444-8444-444444444444/avatar.jpg?v=1757000000000'
 where id = '44444444-4444-4444-8444-444444444444';

do $$
begin
  update public.profiles set sports = array['surf']::text[]
   where id = '44444444-4444-4444-8444-444444444444';
  raise exception 'profiles_sports_domain: sport fuori dominio accettato';
exception when check_violation then
  null;
end $$;

update public.profiles set sports = array['kite','wing']::text[]
 where id = '44444444-4444-4444-8444-444444444444';

-- ============================================================
-- 4. N252 — policy DELETE sul bucket avatars: si cancella solo il proprio.
-- ============================================================
insert into storage.objects (bucket_id, name, owner, owner_id)
values ('avatars', '44444444-4444-4444-8444-444444444444/avatar.jpg',
        '44444444-4444-4444-8444-444444444444', '44444444-4444-4444-8444-444444444444');

select set_config('request.jwt.claims', '{"sub":"55555555-5555-4555-8555-555555555555","role":"authenticated"}', true);
insert into storage.objects (bucket_id, name, owner, owner_id)
values ('avatars', '55555555-5555-4555-8555-555555555555/avatar.jpg',
        '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-555555555555');

select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated"}', true);
do $$
declare n int;
begin
  delete from storage.objects
   where bucket_id = 'avatars' and name = '55555555-5555-4555-8555-555555555555/avatar.jpg';
  get diagnostics n = row_count;
  if n <> 0 then
    raise exception 'avatars_delete_own: A ha cancellato l''avatar di B (% righe)', n;
  end if;
end $$;

do $$
declare n int;
begin
  delete from storage.objects
   where bucket_id = 'avatars' and name = '44444444-4444-4444-8444-444444444444/avatar.jpg';
  get diagnostics n = row_count;
  if n <> 1 then
    raise exception 'avatars_delete_own: A non ha potuto cancellare il proprio avatar (% righe)', n;
  end if;
end $$;

reset role;
rollback;

\echo 'SMOKE PROFILES PRIVACY: tutti i controlli superati.'
```

In coda a `test/data/profile_repository_test.dart`, dentro `main()`, aggiungi:

```dart
  group('profilo proprio e rimozione avatar (E8.6)', () {
    test('fetchMyProfile passa dalla RPC e restituisce le colonne private', () async {
      final FakeProfileApi api = FakeProfileApi()
        ..profiles['u1'] = {
          'id': 'u1',
          'username': 'riderone',
          'home_spot_id': 'spot-1',
          'level': 'intermediate',
          'sports': ['kite'],
        };
      final ProfileRepository repo = ProfileRepository(api);

      final Profile? me = await repo.fetchMyProfile();

      expect(me!.homeSpotId, 'spot-1');
      expect(me.level, 'intermediate');
      expect(me.sports, ['kite']);
      expect(api.callLog, contains('fetchMyProfile'));
    });

    test('fetchProfile di un altro rider non porta più le colonne private', () async {
      // La riga che il server restituisce ora ha solo le colonne pubbliche.
      final FakeProfileApi api = FakeProfileApi()
        ..profiles['other'] = {'id': 'other', 'username': 'sofia', 'display_name': 'Sofia'};
      final ProfileRepository repo = ProfileRepository(api);

      final Profile? other = await repo.fetchProfile('other');

      expect(other!.displayLabel, 'Sofia');
      expect(other.homeSpotId, isNull);
      expect(other.level, isNull);
      expect(other.sports, isEmpty);
    });

    test('removeAvatar cancella il file e poi azzera avatar_url (N252)', () async {
      final FakeProfileApi api = FakeProfileApi()
        ..profiles['u1'] = {'id': 'u1', 'avatar_url': 'https://storage.test/avatars/u1/avatar.jpg?v=1'};
      final ProfileRepository repo = ProfileRepository(api);

      await repo.removeAvatar('u1');

      expect(api.removedAvatars, ['u1']);
      expect(api.profiles['u1']!['avatar_url'], isNull);
      // L'ordine conta: prima il file, poi la colonna.
      expect(
        api.callLog.indexOf('removeAvatarObject:u1') <
            api.callLog.indexOf('updateProfile:u1:avatar_url'),
        isTrue,
      );
    });

    test('se la remove fallisce, avatar_url resta puntato al file esistente', () async {
      final _FailingRemoveApi api = _FailingRemoveApi()
        ..profiles['u1'] = {'id': 'u1', 'avatar_url': 'https://storage.test/avatars/u1/avatar.jpg'};
      final ProfileRepository repo = ProfileRepository(api);

      await expectLater(repo.removeAvatar('u1'), throwsA(isA<Exception>()));
      expect(api.profiles['u1']!['avatar_url'], 'https://storage.test/avatars/u1/avatar.jpg');
    });
  });
```

e in fondo al file (fuori da `main()`):

```dart
/// Lo Storage rifiuta la remove: `avatar_url` non deve essere azzerata,
/// altrimenti il profilo mostrerebbe un buco con il file ancora scaricabile
/// all'URL noto.
class _FailingRemoveApi extends FakeProfileApi {
  @override
  Future<void> removeAvatarObject(String userId) async => throw Exception('storage down');
}
```

In `test/ui/profile_paywall_test.dart`, nel gruppo dello sheet di modifica, aggiungi:

```dart
    testWidgets(
      'N252: con un avatar caricato lo sheet offre "Rimuovi foto" e la rimozione azzera avatar_url',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {
            'id': 'u1',
            'username': 'riderone',
            'avatar_url': 'https://storage.test/avatars/u1/avatar.jpg?v=1',
          };

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('profile-remove-avatar')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('profile-remove-avatar')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(api.removedAvatars, ['u1']);
        expect(api.profiles['u1']!['avatar_url'], isNull);

        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        await _settle(tester);
      },
    );

    testWidgets(
      'N252: senza avatar il bottone "Rimuovi foto" non compare',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {'id': 'u1', 'username': 'riderone'};

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('profile-remove-avatar')), findsNothing);

        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        await _settle(tester);
      },
    );
```

In `test/data/supabase_contract_test.dart`, nel gruppo `SupabaseProfileApi`, sostituisci l'asserzione sul `select` del test `fetchProfile: colonne esatte e maybeSingle` e aggiungi due test:

```dart
      // N239: home_spot_id/level/sports non sono più concesse in SELECT ad
      // anon/authenticated — chiederle darebbe 42501 sull'intera query.
      expect(req.param('select'), 'id,username,display_name,avatar_url');
```

```dart
    test('fetchMyProfile: RPC get_my_profile senza parametri (N239)', () async {
      final MockSupabase mock = MockSupabase(
        (_) => jsonRows([
          {'id': 'u1', 'username': 'sofia', 'home_spot_id': 'spot-1', 'level': 'advanced', 'sports': ['kite']},
        ]),
      );
      addTearDown(mock.dispose);

      final Map<String, dynamic>? row = await SupabaseProfileApi(mock.client).fetchMyProfile();

      expect(row!['home_spot_id'], 'spot-1');
      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/rest/v1/rpc/get_my_profile');
      expect(req.json, isEmpty);
    });

    test('removeAvatarObject: DELETE sull\'oggetto <uid>/avatar.jpg del bucket avatars (N252)', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseProfileApi(mock.client).removeAvatarObject('u1');

      final CapturedRequest req = mock.single;
      expect(req.method, 'DELETE');
      expect(req.url.path, '/storage/v1/object/avatars');
      expect(req.json, {
        'prefixes': ['u1/avatar.jpg'],
      });
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/data/profile_repository_test.dart test/ui/profile_paywall_test.dart test/data/supabase_contract_test.dart
```

Atteso: `The method 'fetchMyProfile' isn't defined for the type 'ProfileRepository'` e `The getter 'removedAvatars' isn't defined for the type 'FakeProfileApi'`.

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_profiles_privacy.sql
```

Atteso: `ERROR: profiles: anon legge ancora home_spot_id`.

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260906105000_profiles_privacy_avatars.sql` (nuovo):

```sql
-- profiles: colonne non pubbliche fuori dalla portata di anon, domini di
-- avatar_url e sports, avatar cancellabile (N239, N97, N252).

-- ============================================================
-- 1. N239 — `profiles_select … using (true)` senza restrizione di colonne
--    rendeva home_spot_id (uno spot con le sue coordinate: la posizione
--    abituale del rider), level e sports di OGNI iscritto scaricabili con
--    la sola anon key, anche per chi non ha mai pubblicato nulla — la riga
--    profilo nasce a ogni signup (handle_new_user) e home_spot_id viene
--    riempito da solo al primo login. La RLS resta com'è: qui si toglie il
--    privilegio a livello di colonna, che in Postgres non si può revocare
--    per colonna partendo da un grant di tabella — va revocato il SELECT
--    di tabella e riconcesso sulle colonne pubbliche.
--    Le quattro colonne concesse sono esattamente quelle che feed,
--    mini-profilo e get_leaderboard leggono davvero.
-- ============================================================
revoke select on public.profiles from anon, authenticated;
grant select (id, username, display_name, avatar_url, created_at)
  on public.profiles to anon, authenticated;

-- Il proprio profilo completo (la revoke qui sopra vale per colonna, non
-- per riga: senza questa RPC nemmeno il proprietario leggerebbe il proprio
-- home_spot_id).
create or replace function public.get_my_profile()
returns table (
  id uuid, username citext, display_name text, avatar_url text,
  home_spot_id uuid, level text, sports text[]
) language sql stable security definer set search_path = public as $$
  select p.id, p.username, p.display_name, p.avatar_url,
         p.home_spot_id, p.level, p.sports
    from public.profiles p
   where p.id = auth.uid();
$$;
revoke execute on function public.get_my_profile() from public, anon;
grant execute on function public.get_my_profile() to authenticated;

-- ============================================================
-- 2. N97 — avatar_url e sports non avevano alcun CHECK e
--    `profiles_update_own` permette di scrivere qualunque colonna: un
--    utente poteva puntare il proprio avatar a un host esterno, che ogni
--    client scaricava con Image.network (contenuto non moderato,
--    sostituibile a piacere dopo la moderazione, e IP di chi guarda
--    rivelato a un terzo). Forma guardata come da E8.3.
-- ============================================================
do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'profiles_avatar_url_own_bucket'
       and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_avatar_url_own_bucket
      check (
        avatar_url is null
        or avatar_url ~ ('^https://[a-z0-9]+\.supabase\.co/storage/v1/object/public/avatars/'
                         || id::text || '/')
      ) not valid;
  end if;
end $$;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'profiles_sports_domain'
       and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_sports_domain
      check (sports <@ array['kite', 'wing']::text[] and cardinality(sports) <= 2)
      not valid;
  end if;
end $$;

-- Promozione a VALID solo se i dati esistenti lo permettono: mai un
-- VALIDATE alla cieca che fa fallire la migration a metà.
do $$
declare
  bad integer;
begin
  select count(*) into bad from public.profiles
   where avatar_url is not null
     and avatar_url !~ ('^https://[a-z0-9]+\.supabase\.co/storage/v1/object/public/avatars/'
                        || id::text || '/');
  if bad = 0 then
    alter table public.profiles validate constraint profiles_avatar_url_own_bucket;
  else
    raise notice 'profiles_avatar_url_own_bucket resta NOT VALID: % righe con avatar fuori dal proprio bucket', bad;
  end if;

  select count(*) into bad from public.profiles
   where not (sports <@ array['kite', 'wing']::text[] and cardinality(sports) <= 2);
  if bad = 0 then
    alter table public.profiles validate constraint profiles_sports_domain;
  else
    raise notice 'profiles_sports_domain resta NOT VALID: % righe con sports fuori dominio', bad;
  end if;
end $$;

-- ============================================================
-- 3. N252 — il bucket avatars aveva select/insert/update ma nessuna
--    policy DELETE: chi caricava per sbaglio una foto del proprio volto
--    poteva solo sovrascriverla, e l'URL pubblico restava valido per
--    sempre. Stessa forma delle altre tre policy del bucket.
-- ============================================================
drop policy if exists avatars_delete_own on storage.objects;
create policy avatars_delete_own on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
```

`lib/data/community/profile_repository.dart` — nell'interfaccia, sostituisci la doc + firma di `fetchProfile` (righe 105-107) con:

```dart
  /// Le sole colonne **pubbliche** di [userId] (`id,username,display_name,
  /// avatar_url`): da E8.6 `home_spot_id`/`level`/`sports` non sono più
  /// concesse in SELECT ad anon/authenticated, nemmeno sulla propria riga —
  /// per quelle serve [fetchMyProfile]. `null` se la riga non esiste
  /// (non dovrebbe succedere per un id reale di `auth.users`: il trigger
  /// `handle_new_user` la garantisce).
  Future<Map<String, dynamic>?> fetchProfile(String userId);

  /// Il profilo **completo** dell'utente autenticato, via RPC security
  /// definer `get_my_profile()` (nessun parametro: la funzione usa
  /// `auth.uid()`). `null` se non c'è sessione o la riga non esiste.
  Future<Map<String, dynamic>?> fetchMyProfile();
```

subito dopo `uploadAvatarBytes` (riga 125) aggiungi:

```dart
  /// Cancella `<userId>/avatar.jpg` dal bucket `avatars` (policy
  /// `avatars_delete_own`, E8.6). Non tocca la colonna `avatar_url`:
  /// quello è compito di [ProfileRepository.removeAvatar].
  Future<void> removeAvatarObject(String userId);
```

sostituisci `_kProfileSelect` (riga 143) e `fetchProfile` (righe 150-153) con:

```dart
/// Solo le colonne su cui `anon`/`authenticated` hanno ancora il SELECT
/// (E8.6/N239). Chiedere `home_spot_id` qui farebbe fallire l'intera query
/// con 42501, non "solo" tornare null su quella colonna.
const String _kProfileSelect = 'id,username,display_name,avatar_url';

  @override
  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    return _client.from('profiles').select(_kProfileSelect).eq('id', userId).maybeSingle();
  }

  @override
  Future<Map<String, dynamic>?> fetchMyProfile() async {
    final dynamic result = await _client.rpc('get_my_profile');
    final List<Map<String, dynamic>> rows = (result as List).cast<Map<String, dynamic>>();
    return rows.isEmpty ? null : rows.first;
  }
```

subito dopo `uploadAvatarBytes` (riga 186) aggiungi:

```dart
  @override
  Future<void> removeAvatarObject(String userId) async {
    // Stesso path (relativo al bucket) usato in upload: `<uid>/avatar.jpg`.
    await _client.storage.from('avatars').remove(['$userId/avatar.jpg']);
  }
```

subito dopo `ProfileRepository.fetchProfile` (riga 340) aggiungi:

```dart
  /// Il proprio profilo, colonne private comprese (N239): `fetchProfile`
  /// non le riceve più nemmeno per se stessi.
  Future<Profile?> fetchMyProfile() async {
    final Map<String, dynamic>? row = await _api.fetchMyProfile();
    if (row == null) return null;
    return _parseProfile(row);
  }
```

subito dopo `uploadAvatar` (riga 382) aggiungi:

```dart
  /// Cancella il file dal bucket e solo dopo azzera `avatar_url` (N252).
  /// L'ordine conta: se la remove fallisce, il profilo continua a puntare a
  /// un'immagine che esiste davvero, invece di mostrare un buco lasciando
  /// il file scaricabile all'URL noto.
  Future<void> removeAvatar(String userId) async {
    await _api.removeAvatarObject(userId);
    await _api.updateProfile(userId, {'avatar_url': null});
  }
```

in `pushOnboardingProfileIfNeeded` sostituisci la riga 438 con:

```dart
    // È il proprio profilo: serve la RPC, perché level/sports/home_spot_id
    // — esattamente i campi che questa funzione riempie — non arrivano più
    // dalla select REST (N239).
    final Map<String, dynamic>? row = await _api.fetchMyProfile();
```

`myProfileProvider` (righe 493-502, versione `autoDispose` di E1.13) diventa:

```dart
final myProfileProvider = FutureProvider.autoDispose<Profile?>((ref) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return null;
  return repo.fetchMyProfile();
});
```

e subito dopo `uploadAvatarAction` (riga 566) aggiungi:

```dart
/// Rimuove la foto profilo (file + colonna) e rinfresca [myProfileProvider].
/// No-op da sloggati/offline, come ogni altra azione di questo file.
Future<void> removeAvatarAction(WidgetRef ref) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.removeAvatar(userId);
  ref.invalidate(myProfileProvider);
}
```

`lib/ui/screens/profile/profile_screen.dart` — subito dopo `_pickAvatar` (riga 531) aggiungi:

```dart
  Future<void> _removeAvatar() async {
    if (_pickingAvatar) return;
    setState(() {
      _pickingAvatar = true;
      _error = null;
    });
    try {
      await removeAvatarAction(ref);
    } catch (e, st) {
      KiteLog.w('profile', 'rimozione avatar fallita', error: e, stackTrace: st);
      if (mounted) setState(() => _error = 'Rimozione avatar non riuscita. Riprova.');
    } finally {
      if (mounted) setState(() => _pickingAvatar = false);
    }
  }
```

e nello `build` dello sheet, subito dopo il `Center` dell'avatar (riga 589, prima di `const SizedBox(height: KiteSpacing.s5)`), aggiungi:

```dart
            if (widget.profile?.avatarUrl != null) ...[
              const SizedBox(height: KiteSpacing.s3),
              Center(
                child: SizedBox(
                  width: 180,
                  child: KiteOutlineButton(
                    key: const ValueKey('profile-remove-avatar'),
                    colors: colors,
                    label: 'Rimuovi foto',
                    onPressed: _pickingAvatar ? null : _removeAvatar,
                  ),
                ),
              ),
            ],
```

Infine adegua le tre fake. `test/data/profile_repository_test.dart` — dentro `FakeProfileApi`, subito sotto `final List<String> callLog = [];`:

```dart
  /// Id dell'utente "autenticato" per [fetchMyProfile] — ogni test di
  /// questo file firma `u1`, come `realProfileOverrides` nei test di UI.
  String currentUserId = 'u1';

  /// userId passati a [removeAvatarObject].
  final List<String> removedAvatars = [];

  @override
  Future<Map<String, dynamic>?> fetchMyProfile() async {
    callLog.add('fetchMyProfile');
    final Map<String, dynamic>? row = profiles[currentUserId];
    return row == null ? null : Map<String, dynamic>.of(row);
  }

  @override
  Future<void> removeAvatarObject(String userId) async {
    callLog.add('removeAvatarObject:$userId');
    removedAvatars.add(userId);
  }
```

`test/ui/profile_paywall_test.dart` — dentro `_FakeProfileApi`, accanto a `profiles`:

```dart
  String currentUserId = 'u1';
  final List<String> removedAvatars = [];

  @override
  Future<Map<String, dynamic>?> fetchMyProfile() async {
    final Map<String, dynamic>? row = profiles[currentUserId];
    return row == null ? null : Map<String, dynamic>.of(row);
  }

  @override
  Future<void> removeAvatarObject(String userId) async => removedAvatars.add(userId);
```

`test/ui/feed_test.dart` — dentro `_FakeProfileApi` (il feed apre solo mini-profili altrui, quindi bastano gli stub):

```dart
  @override
  Future<Map<String, dynamic>?> fetchMyProfile() async => null;

  @override
  Future<void> removeAvatarObject(String userId) async {}
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter analyze     # atteso: No issues found!
flutter test        # atteso: All tests passed!

tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' \
  -f supabase/migrations/20260906105000_profiles_privacy_avatars.sql -c 'rollback'
# atteso: REVOKE, GRANT, CREATE FUNCTION, REVOKE, GRANT, DO ×3, DROP POLICY,
# CREATE POLICY, ROLLBACK — nessun ERROR, nessun NOTICE "resta NOT VALID"

tool/db.sh push
# atteso: "Applying migration 20260906105000_profiles_privacy_avatars.sql"

tool/db.sh psql -Atc "select conname, convalidated from pg_constraint where conrelid = 'public.profiles'::regclass and conname in ('profiles_avatar_url_own_bucket','profiles_sports_domain')"
# atteso: due righe, entrambe `t`

tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_profiles_privacy.sql
# atteso: 'SMOKE PROFILES PRIVACY: tutti i controlli superati.'
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_core.sql
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_leaderboard.sql
# atteso: nessuna regressione (get_leaderboard legge profiles da security
# definer, quindi la revoke non lo tocca)
```

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260906105000_profiles_privacy_avatars.sql \
        tool/sql/smoke_profiles_privacy.sql \
        lib/data/community/profile_repository.dart \
        lib/ui/screens/profile/profile_screen.dart \
        test/data/profile_repository_test.dart test/data/supabase_contract_test.dart \
        test/ui/profile_paywall_test.dart test/ui/feed_test.dart
git commit -m "fix(profiles): home spot/livello/sport non più leggibili da anon, avatar_url e sports vincolati al dominio, foto profilo rimovibile (N239, N97, N252)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

---

### Task E8.7: Follower visibili al guest, moderazione a parola intera (IT+EN), report deduplicati e leaderboard che rispetta la visibilità corrente

**Chiude:** A83, A84, N30, A113, N329
**Files:**
- Create: `supabase/migrations/20260906106000_social_moderation.sql`
- Create: `tool/sql/smoke_social_moderation.sql`
- Modify: `lib/data/community/profile_repository.dart:127-128` (contratto `ProfileApi`: `countFollowers`/`countFollowing` → `counts`), `:189-196` (`SupabaseProfileApi`: RPC `follow_counts`), `:226-238` (`insertReport`: 23505 no-op), `:393-397` (`ProfileRepository.counts` delega all'API)
- Modify: `test/data/profile_repository_test.dart:54-61` (fake), `test/ui/feed_test.dart:50-54` (fake), `test/ui/profile_paywall_test.dart:68-72` (fake)
- Modify: `tool/sql/smoke_social.sql:141-149` (il commento bannato non è più `admin`)
- Test: `test/data/profile_repository_test.dart` (in coda al gruppo `ProfileRepository.follow/unfollow/counts`), `tool/sql/smoke_social_moderation.sql`
**Interfaces:**
- Consumes: `tool/db.sh {push|psql}` di E0.3 (password fuori da argv, comandi invariati); convenzione smoke di E0.2 (`begin` … `rollback`, blocchi `do $$ … exception when check_violation|insufficient_privilege|unique_violation then null; end $$;`); `profileCountsProvider`/`miniProfileProvider` riscritti da E1.13 (propagano l'errore invece di restituire `ProfileCounts(0,0)`); `KiteLog` di E0.7; `public.is_blocked_by(uuid)` (`supabase/migrations/20260804120041_social_hardening.sql:22-28`).
- Produces: ~~`ProfileApi.counts(String userId)`~~ / ~~RPC `public.follow_counts(uuid) returns table(followers bigint, following bigint)`~~ — **rettifica del round di fix 1: A83 era già chiuso prima di E8.7 e questi due nomi non esistono.** Il contratto reale è `ProfileApi.fetchFollowCounts(String userId) → Future<ProfileCounts>` (un solo round trip, `lib/data/community/profile_repository.dart:168`), che passa dalla RPC `public.follow_counts_visible(uuid)` di E8.5b (`20260908160000_follow_lists_keyset_and_visible_counts.sql:104-128`, `grant … to authenticated, anon`), mentre `public.follow_counts(uuid)` esiste da E8.5 con `returns table (followers integer, following integer)` — **`integer`, non `bigint`**: non è ricreabile con `create or replace` (cambio di tipo di ritorno) e un overload renderebbe la chiamata ambigua per PostgREST. Chi asserisce questo contratto (E8.9 pgTAP) usa `integer`; `public.username_impersonates(text) returns boolean`; colonna `public.banned_words.scope` (`'username'|'comment'`) e CHECK `banned_words_word_plain`; vincolo `reports_uniq unique (reporter_id, target_kind, target_id)` + indice `reports_open_idx`; indice `sessions_user_sport_public_idx`; nuovo corpo di `public.get_leaderboard`/`public.get_my_rank` con il ricontrollo della visibilità corrente. E8.9 verifica tutto questo in pgTAP.
- **Nota di ordinamento (obbligatoria prima di scrivere la migration):** `get_leaderboard`/`get_my_rank` sono riscritte per intero con `create or replace`. Se un task E8 precedente le ha già toccate (es. per escludere gli utenti bloccati), il suo predicato va riportato dentro il corpo qui sotto — la migration più recente vince. Verificare con:
  ```bash
  tool/db.sh psql -Atc "select pg_get_functiondef('public.get_leaderboard(text,text,text,uuid,int)'::regprocedure)"
  ```
  e, se compare un predicato in più rispetto a `20260804115519_leaderboard.sql:117-131`, aggiungerlo in AND accanto all'`exists` di visibilità (le due condizioni si sommano, non si escludono).

- [ ] **Step 1: Scrivi il test che fallisce**

In `test/data/profile_repository_test.dart`, sostituisci nel `FakeProfileApi` le righe 53-61 (`countFollowers`/`countFollowing`) con:

```dart
  @override
  Future<ProfileCounts> counts(String userId) async {
    callLog.add('counts:$userId');
    return ProfileCounts(
      followers: follows.where((pair) => pair.$2 == userId).length,
      following: follows.where((pair) => pair.$1 == userId).length,
    );
  }
```

e in coda al gruppo `ProfileRepository.follow/unfollow/counts` (dopo il test `counts reflect real followers/following tallies`, riga 279) aggiungi:

```dart
    test('counts: un solo round trip, la stessa via anche da guest (A83)', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await repo.follow(followerId: 'a', followeeId: 'target');
      await repo.follow(followerId: 'b', followeeId: 'target');
      api.callLog.clear();

      final ProfileCounts counts = await repo.counts('target');

      expect(counts.followers, 2);
      // Una sola chiamata: lato server è la RPC `follow_counts`, eseguibile
      // anche da `anon` — non due count() sulla tabella `follows`, che la
      // RLS mostra solo agli autenticati (A83: il guest vedeva 0/0).
      expect(api.callLog, ['counts:target']);
    });
```

Nei due fake widget: `test/ui/feed_test.dart` righe 50-54 →

```dart
  @override
  Future<ProfileCounts> counts(String userId) async =>
      const ProfileCounts(followers: 3, following: 5);
```

e `test/ui/profile_paywall_test.dart` righe 68-72 →

```dart
  @override
  Future<ProfileCounts> counts(String userId) async =>
      const ProfileCounts(followers: 0, following: 0);
```

Nuovo smoke SQL `tool/sql/smoke_social_moderation.sql`:

```sql
-- Smoke test per 20260906106000_social_moderation.sql (A83, A84, N30, A113, N329).
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_social_moderation.sql
--
-- Tutto in una transazione con rollback finale (convenzione E0.2). Il
-- `refresh materialized view` qui è quello NON concurrently: è l'unico
-- ammesso dentro un blocco di transazione esplicito, e serve per
-- fotografare la leaderboard senza aspettare il cron delle :17. Prende un
-- ACCESS EXCLUSIVE breve sulla matview, rilasciato dal rollback.

\set ON_ERROR_STOP on

begin;

-- ============================================================
-- Setup (ruolo postgres): 2 utenti, 1 spot, 1 sessione public con metriche.
-- I profili nascono dal trigger on_auth_user_created.
-- ============================================================
insert into auth.users (id, email) values
  ('a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7', 'user-a-mod@smoke.test'),
  ('b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'user-b-mod@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('c7c7c7c7-c7c7-4c7c-8c7c-c7c7c7c7c7c7', 'Smoke Spot Mod', 45.4, 9.2, 'IT', 'community', 'smoke');

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('smoke-mod-sess-0001', 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7', 'kite',
   'c7c7c7c7-c7c7-4c7c-8c7c-c7c7c7c7c7c7', now(), 1800, 'public', now());

insert into public.session_metrics (session_id, max_jump_m, metrics)
values ('smoke-mod-sess-0001', 9.5, '{}'::jsonb);

-- B segue A: 1 follower per A, 1 following per B.
insert into public.follows (follower_id, followee_id) values
  ('b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7');

-- ============================================================
-- A83: il guest (anon) legge i conteggi veri via follow_counts.
-- ============================================================
set local role anon;

do $$
declare v_followers bigint; v_following bigint;
begin
  select followers, following into v_followers, v_following
    from public.follow_counts('a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7');
  if v_followers <> 1 or v_following <> 0 then
    raise exception 'follow_counts da anon: attesi 1/0, trovati %/%', v_followers, v_following;
  end if;
end $$;

-- La tabella follows resta chiusa ad anon: i conteggi passano solo dalla RPC.
-- (Il ramo insufficient_privilege copre il caso in cui manchi proprio il
-- GRANT: è ancora più chiuso di così, non un fallimento.)
do $$
declare n int;
begin
  select count(*) into n from public.follows;
  if n <> 0 then
    raise exception 'follows leggibile da anon: attese 0 righe, trovate %', n;
  end if;
exception when insufficient_privilege then null;
end $$;

reset role;

-- ============================================================
-- A84 + N30: username. 'badminton_pro' passa, 'admin123' e
-- 'moderatore_kite' no.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7","role":"authenticated"}', true);

update public.profiles set username = 'badminton_pro'
 where id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';

do $$
begin
  update public.profiles set username = 'admin123'
   where id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  raise exception 'username_clean: admin123 accettato';
exception when check_violation then null;
end $$;

do $$
begin
  update public.profiles set username = 'moderatore_kite'
   where id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  raise exception 'username_clean: moderatore_kite accettato (N30, lista solo EN)';
exception when check_violation then null;
end $$;

do $$
begin
  update public.profiles set username = 'kite_supporto'
   where id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  raise exception 'username_clean: kite_supporto accettato (token dopo underscore)';
exception when check_violation then null;
end $$;

-- Lo username valido è sopravvissuto a tutti i tentativi rifiutati.
do $$
declare v_username text;
begin
  select username::text into v_username from public.profiles
   where id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  if v_username is distinct from 'badminton_pro' then
    raise exception 'username atteso badminton_pro, trovato %', v_username;
  end if;
end $$;

reset role;

-- ============================================================
-- A84: commenti. 'great support from the crew' passa, l'insulto no.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7","role":"authenticated"}', true);

insert into public.comments (session_id, user_id, body) values
  ('smoke-mod-sess-0001', 'b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7',
   'great support from the crew, admin del gruppo gentilissimo');

do $$
begin
  insert into public.comments (session_id, user_id, body) values
    ('smoke-mod-sess-0001', 'b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'sei un coglione');
  raise exception 'comments_clean: insulto accettato';
exception when check_violation then null;
end $$;

-- Confine di parola: la parola bannata dentro un'altra parola non conta.
insert into public.comments (session_id, user_id, body) values
  ('smoke-mod-sess-0001', 'b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'scoglionera di onde piccole');

reset role;

-- ============================================================
-- A113: la seconda segnalazione identica è un duplicato, non una riga nuova.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7","role":"authenticated"}', true);

insert into public.reports (reporter_id, target_kind, target_id, reason) values
  ('b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'profile',
   'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7', 'abuse');

do $$
begin
  insert into public.reports (reporter_id, target_kind, target_id, reason) values
    ('b7b7b7b7-b7b7-4b7b-8b7b-b7b7b7b7b7b7', 'profile',
     'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7', 'spam');
  raise exception 'reports_uniq: secondo report identico accettato';
exception when unique_violation then null;
end $$;

reset role;

-- ============================================================
-- N329: la leaderboard segue la visibilità corrente, non quella dell'ultimo
-- refresh.
-- ============================================================
refresh materialized view public.leaderboard_mv;

set local role anon;
do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard('all', 'kite', 'max_jump_m', null, 500)
   where user_id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  if n <> 1 then
    raise exception 'get_leaderboard: sessione public assente dalla classifica (% righe)', n;
  end if;
end $$;
reset role;

-- La sessione torna privata: nessun refresh, la riga deve sparire subito.
update public.sessions set visibility = 'private' where id = 'smoke-mod-sess-0001';

set local role anon;
do $$
declare n int;
begin
  select count(*) into n from public.get_leaderboard('all', 'kite', 'max_jump_m', null, 500)
   where user_id = 'a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7';
  if n <> 0 then
    raise exception 'get_leaderboard: sessione tornata privata ancora in classifica (% righe)', n;
  end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a7a7a7a7-a7a7-4a7a-8a7a-a7a7a7a7a7a7","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.get_my_rank('all', 'kite', 'max_jump_m', null);
  if n <> 0 then
    raise exception 'get_my_rank: rank ancora restituito per una sessione privata (% righe)', n;
  end if;
end $$;
reset role;

rollback;

\echo 'SMOKE SOCIAL MODERATION: tutti i controlli superati.'
```

E in `tool/sql/smoke_social.sql` righe 141-149 il commento bannato non può più essere `admin` (ora è una parola lecita nei commenti): sostituisci il blocco con

```sql
do $$
begin
  insert into public.comments (session_id, user_id, body) values
    ('sess-public-blocktst', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'sei un coglione');
  raise exception 'comments_clean: parola bannata avrebbe dovuto fallire per CHECK ma e'' passato';
exception
  when check_violation then
    raise notice 'OK: comments_clean bloccato da CHECK (check_violation)';
end $$;
```

(le righe 320-327, `username = 'admin123'`, restano valide: lo username resta bloccato.)

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/data/profile_repository_test.dart
```

Atteso: errore di compilazione — `FakeProfileApi` non implementa più `countFollowers`/`countFollowing` (`'FakeProfileApi' is missing implementations for these members: ProfileApi.countFollowers`), perché il contratto in `lib/` non è ancora cambiato.

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_social_moderation.sql
```

Atteso: `ERROR: function public.follow_counts(uuid) does not exist` alla prima asserzione A83.

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260906106000_social_moderation.sql`:

```sql
-- E8.7 — Conteggi follow leggibili dal guest, moderazione a parola intera
-- IT+EN, report deduplicati, leaderboard onesta (A83, A84, N30, A113, N329).
--
-- 1. A83: `follows_select` è `to authenticated`, quindi il guest che apre la
--    sheet di un rider leggeva 0 follower e 0 following — un numero
--    inventato, non un "non lo so". La tabella resta chiusa (il grafo
--    sociale non si enumera): i due conteggi passano da una RPC security
--    definer che restituisce solo due bigint.
-- 2. A84: `contains_banned_word` faceva match su sottostringa, quindi
--    'badminton_pro' era impersonificazione e 'great support from the crew'
--    era linguaggio non consentito. Due problemi diversi con due regole
--    diverse: nei commenti serve la parola intera, negli username serve il
--    token (prefisso o segmento fra underscore), perché 'admin123' non ha
--    alcun confine di parola fra 'admin' e '123'.
-- 3. N30: la lista era solo inglese. 'amministratore', 'moderatore',
--    'supporto', 'ufficiale' entravano indisturbati in un'app bilingue.
-- 4. A113: `reports` senza unicità: due tocchi su "Segnala" = due righe
--    indistinguibili in coda di moderazione, e un loop REST poteva
--    riempirla di duplicati contro la stessa vittima.
-- 5. N329: `leaderboard_mv` filtra `visibility = 'public'` solo al refresh
--    (cron '17 * * * *'): una sessione tornata privata restava in classifica
--    fino a un'ora, con nome e avatar, visibile anche ad anon.

-- ============================================================
-- 1. Conteggi follow per chiunque, tabella follows invariata (A83)
-- ============================================================
create or replace function public.follow_counts(p_user_id uuid)
returns table (followers bigint, following bigint)
language sql stable security definer set search_path = public as $$
  select
    (select count(*) from public.follows f where f.followee_id = p_user_id),
    (select count(*) from public.follows f where f.follower_id = p_user_id);
$$;
revoke execute on function public.follow_counts(uuid) from public;
grant execute on function public.follow_counts(uuid) to anon, authenticated, service_role;

-- ============================================================
-- 2. banned_words: scope + parole non-regex (A84, N30)
-- ============================================================
-- Le due regole hanno bisogno di liste diverse: 'support' è
-- impersonificazione in uno username e una parola normale in un commento.
alter table public.banned_words
  add column if not exists scope text not null default 'username';
alter table public.banned_words
  add constraint banned_words_scope_valid check (scope in ('username','comment'));

-- Nessun metacarattere può entrare nella lista: così le due funzioni qui
-- sotto possono interpolare `word` nel pattern senza escape (e senza il
-- rischio che una parola come 'a%' bannni mezzo dizionario).
alter table public.banned_words
  add constraint banned_words_word_plain check (word ~ '^[a-z][a-z0-9_ ]{1,30}$');

-- Le 4 parole storiche sono termini di impersonificazione: restano, con
-- scope 'username' (il default appena aggiunto).
insert into public.banned_words (word, scope) values
  ('administrator', 'username'),
  ('amministratore', 'username'),
  ('moderatore', 'username'),
  ('supporto', 'username'),
  ('assistenza', 'username'),
  ('staff', 'username'),
  ('official', 'username'),
  ('ufficiale', 'username'),
  ('kite_app', 'username'),
  ('kiteteam', 'username'),
  ('root', 'username'),
  ('system', 'username')
on conflict (word) do nothing;

-- Lista commenti: insulti inequivocabili IT+EN. Non è un filtro di
-- profanità completo e non deve diventarlo (falsi positivi = commenti
-- legittimi rifiutati senza spiegazione): il resto lo coprono `reports`
-- e `blocked_users`.
insert into public.banned_words (word, scope) values
  ('coglione', 'comment'),
  ('coglioni', 'comment'),
  ('stronzo', 'comment'),
  ('stronza', 'comment'),
  ('bastardo', 'comment'),
  ('puttana', 'comment'),
  ('vaffanculo', 'comment'),
  ('negro', 'comment'),
  ('frocio', 'comment'),
  ('asshole', 'comment'),
  ('faggot', 'comment'),
  ('retard', 'comment'),
  ('cunt', 'comment'),
  ('nigger', 'comment')
on conflict (word) do nothing;

-- ============================================================
-- 3. Commenti: match a parola intera, solo sulla lista 'comment' (A84)
-- ============================================================
-- `\y` è il confine di parola dell'ARE di Postgres: 'scoglionera' non
-- contiene la parola 'coglione', 'sei un coglione' sì.
create or replace function public.contains_banned_word(p_text text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.banned_words b
     where b.scope = 'comment'
       and lower(p_text) ~ ('\y' || b.word || '\y')
  );
$$;
revoke execute on function public.contains_banned_word(text) from public, anon;
grant execute on function public.contains_banned_word(text) to authenticated, service_role;

-- ============================================================
-- 4. Username: match sul token, non sulla sottostringa (A84, N30)
-- ============================================================
-- Lo username è `^[a-z0-9_]{3,20}$`: gli unici separatori sono l'inizio
-- stringa e l'underscore, e 'admin123' deve cadere pur non avendo confini
-- di parola. Regola: la parola bannata apre lo username o un suo segmento.
--   admin123        -> bloccato  (prefisso a inizio stringa)
--   kite_supporto   -> bloccato  (prefisso di segmento)
--   moderatore_kite -> bloccato
--   badminton_pro   -> ammesso   ('admin' non è a inizio segmento)
create or replace function public.username_impersonates(p_username text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.banned_words b
     where b.scope = 'username'
       and lower(p_username) ~ ('(^|_)' || b.word)
  );
$$;
revoke execute on function public.username_impersonates(text) from public, anon;
grant execute on function public.username_impersonates(text) to authenticated, service_role;

-- Il CHECK dello username smette di passare da contains_banned_word.
-- NOT VALID (convenzione E0.2): la regola vale su ogni scrittura futura
-- senza far fallire la migration su uno username storico ora borderline.
-- Promuovere con VALIDATE CONSTRAINT dopo aver controllato le righe
-- esistenti (sul DB live, 2026-09-05: 0 profili con username).
alter table public.profiles drop constraint username_clean;
alter table public.profiles
  add constraint username_clean
  check (username is null or not public.username_impersonates(username::text))
  not valid;

-- ============================================================
-- 5. reports: una segnalazione per (reporter, target) (A113)
-- ============================================================
-- Dedup preventiva: tiene la più vecchia (0 righe sul DB live, ma la
-- migration deve poter girare su un DB già sporco).
delete from public.reports r
 using public.reports keep
 where keep.reporter_id = r.reporter_id
   and keep.target_kind = r.target_kind
   and keep.target_id = r.target_id
   and (keep.created_at, keep.id) < (r.created_at, r.id);

alter table public.reports
  add constraint reports_uniq unique (reporter_id, target_kind, target_id);

-- Coda di moderazione interrogabile senza seq scan.
create index reports_open_idx on public.reports (status, created_at desc)
  where status = 'open';

-- ============================================================
-- 6. Leaderboard: visibilità corrente, non quella dell'ultimo refresh (N329)
-- ============================================================
-- La matview resta materializzata all'ora (il costo del refresh non
-- cambia): sono le due funzioni di accesso a ricontrollare, riga per riga,
-- che l'utente abbia ancora almeno una sessione public in quello scope.
-- Chi mette la sessione in privato o la cancella sparisce dalla classifica
-- al primo caricamento successivo, non entro l'ora.
-- Residuo dichiarato: il *valore* mostrato resta quello dell'ultimo
-- refresh finché l'utente ha ancora una public in quello scope (footnote
-- UI già prevista, docs/notes/fase1b-vincoli-da-review.md:50).
create index sessions_user_sport_public_idx on public.sessions (user_id, sport)
  where visibility = 'public';

create or replace function public.get_leaderboard(
  p_period text, p_sport text, p_metric text, p_spot uuid default null, p_limit int default 50
) returns table (
  rank bigint, user_id uuid, username citext, display_name text, avatar_url text, value double precision
) language sql stable security definer set search_path = public as $$
  select lb.rank, lb.user_id, p.username, p.display_name, p.avatar_url, lb.value
  from public.leaderboard_mv lb
  join public.profiles p on p.id = lb.user_id
  where lb.period = p_period
    and lb.sport = p_sport
    and lb.metric = p_metric
    and lb.spot_key = coalesce(p_spot, '00000000-0000-0000-0000-000000000000'::uuid)
    and exists (
      select 1 from public.sessions s
       where s.user_id = lb.user_id
         and s.sport = lb.sport
         and s.visibility = 'public'
         and (lb.spot_id is null or s.spot_id = lb.spot_id)
    )
  order by lb.rank
  limit p_limit;
$$;
grant execute on function public.get_leaderboard to authenticated, anon;

create or replace function public.get_my_rank(
  p_period text, p_sport text, p_metric text, p_spot uuid default null
) returns table (rank bigint, value double precision)
language sql stable security definer set search_path = public as $$
  select lb.rank, lb.value
  from public.leaderboard_mv lb
  where lb.period = p_period
    and lb.sport = p_sport
    and lb.metric = p_metric
    and lb.spot_key = coalesce(p_spot, '00000000-0000-0000-0000-000000000000'::uuid)
    and lb.user_id = auth.uid()
    and exists (
      select 1 from public.sessions s
       where s.user_id = lb.user_id
         and s.sport = lb.sport
         and s.visibility = 'public'
         and (lb.spot_id is null or s.spot_id = lb.spot_id)
    );
$$;
grant execute on function public.get_my_rank to authenticated, anon;
```

> **Rettifica del round di fix 1 (obbligatoria).** L'`exists` scritto qui sopra nelle
> due funzioni non ha alcun predicato sul periodo, mentre `leaderboard_mv` costruisce
> le righe 'week'/'month' filtrando `started_at >= date_trunc(…)` e le costruisce solo
> da sessioni con una riga in `session_metrics` che ha quella metrica non nulla
> (`20260804115519_leaderboard.sql:20-49`, `:165-179`). Così com'è, un utente con una
> public del mese scorso e una di questa settimana che mette privata la seconda resta
> in classifica 'week' con il valore appena nascosto fino al refresh delle :17. Il
> corpo corretto è in `supabase/migrations/20260908170000_leaderboard_period_scope.sql`:
> l'`exists` porta in AND `(lb.period = 'all' or (lb.period = 'week' and s.started_at
> >= date_trunc('week', now())) or (lb.period = 'month' and s.started_at >=
> date_trunc('month', now())))`, il join su `session_metrics` e il `case` sulla
> metrica. Chi legge questo brief non deve reintrodurre la versione senza scope.

`lib/data/community/profile_repository.dart` — righe 127-128 (contratto `ProfileApi`):

```dart
  /// Follower/following di [userId] in un solo round trip, via RPC
  /// `follow_counts` (security definer, eseguibile anche da `anon`): la
  /// tabella `follows` resta illeggibile ai non autenticati, ma il guest
  /// vede i numeri veri invece di 0/0 (A83).
  Future<ProfileCounts> counts(String userId);
```

righe 189-196 (`SupabaseProfileApi`):

```dart
  @override
  Future<ProfileCounts> counts(String userId) async {
    final dynamic res = await _client.rpc<dynamic>(
      'follow_counts',
      params: <String, dynamic>{'p_user_id': userId},
    );
    final List<dynamic> rows = res as List<dynamic>;
    if (rows.isEmpty) {
      // Non può accadere (la funzione è `returns table` con una sola riga
      // costruita da due count), ma restituire 0/0 qui sarebbe un numero
      // inventato: meglio un errore che l'UI mostra come "—".
      throw StateError('follow_counts: nessuna riga per $userId');
    }
    final Map<String, dynamic> row = (rows.first as Map<dynamic, dynamic>).cast<String, dynamic>();
    return ProfileCounts(
      followers: (row['followers'] as num).toInt(),
      following: (row['following'] as num).toInt(),
    );
  }
```

righe 226-238 (`insertReport`):

```dart
  @override
  Future<void> insertReport({
    required String reporterId,
    required String targetKind,
    required String targetId,
    required String reason,
  }) async {
    try {
      await _client.from('reports').insert({
        'reporter_id': reporterId,
        'target_kind': targetKind,
        'target_id': targetId,
        'reason': reason,
      });
    } on PostgrestException catch (e) {
      // Già segnalato da questo utente (`reports_uniq`, A113): la
      // segnalazione c'è già, per chi l'ha inviata è un successo — stesso
      // guard 23505 di `follow` (riga 210) e `block` (riga 243).
      if (e.code != '23505') rethrow;
      KiteLog.i('profile', 'report duplicato ignorato: $targetKind/$targetId');
    }
  }
```

righe 393-397 (`ProfileRepository.counts`):

```dart
  Future<ProfileCounts> counts(String userId) => _api.counts(userId);
```

(import `package:kite/core/kite_log.dart` in testa al file se E0.7 non l'ha già aggiunto.)

- [ ] **Step 4: Esegui e verifica che passi**

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' \
  -f supabase/migrations/20260906106000_social_moderation.sql -c 'rollback'
# atteso: CREATE FUNCTION, REVOKE, GRANT, ALTER TABLE ×4, INSERT 0 12, INSERT 0 14,
#         CREATE FUNCTION ×2, ALTER TABLE ×2, DELETE 0, ALTER TABLE, CREATE INDEX ×2,
#         CREATE FUNCTION ×2, GRANT ×2, ROLLBACK

tool/db.sh push
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_social_moderation.sql
# atteso: "SMOKE SOCIAL MODERATION: tutti i controlli superati."

tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_social.sql
# atteso: "SMOKE SOCIAL: tutti i controlli superati." (regressione: il resto della social invariato)

tool/db.sh psql -Atc "select word, scope from public.banned_words order by scope, word" | head -40
# atteso: 14 righe scope=comment, 16 righe scope=username

flutter analyze                                  # atteso: No issues found!
flutter test test/data/profile_repository_test.dart  # atteso: tutti verdi (1 test nuovo)
flutter test                                     # atteso: All tests passed!
```

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260906106000_social_moderation.sql tool/sql/smoke_social_moderation.sql \
        tool/sql/smoke_social.sql lib/data/community/profile_repository.dart \
        test/data/profile_repository_test.dart test/ui/feed_test.dart test/ui/profile_paywall_test.dart
git commit -m "fix(db): conteggi follow via RPC leggibile dal guest, moderazione a parola intera IT+EN, report deduplicati, leaderboard sulla visibilità corrente (A83, A84, N30, A113, N329)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.8: Bucket Storage con limiti veri (dimensione, mime, nome) e traccia leggibile da chi può vedere la sessione

**Chiude:** N98, N44
**Files:**
- Create: `supabase/migrations/20260906107000_storage_limits.sql`
- Create: `tool/sql/smoke_storage_limits.sql`
- Modify: `docs/notes/dev-setup.md:32-36` (sezione «Migrations»: in coda, il paragrafo «Bucket Storage»)
- Test: `tool/sql/smoke_storage_limits.sql`
**Interfaces:**
- Consumes: `tool/db.sh {push|psql}` di E0.3; convenzione smoke di E0.2; il path degli avatar `<uid>/avatar.jpg` prodotto da `SupabaseProfileApi.uploadAvatarBytes` (`lib/data/community/profile_repository.dart:171-186`) e quello delle tracce `<uid>/<sessionId>.json.gz` prodotto da `SupabaseSyncApi.uploadTrack` (`lib/data/sync/supabase_sync_api.dart:57-77`), che questa migration promuove da convenzione a vincolo; `session_metrics.track_ref` scritto dal publish (`lib/data/sync/sync_api.dart:181`) e la policy `metrics_visible` (`supabase/migrations/20260804113544_core.sql:125-126`), che è ciò che fa propagare la visibilità della sessione dentro la nuova policy di lettura.
- Produces: `storage.buckets.avatars` = `file_size_limit 262144`, `allowed_mime_types {image/jpeg}`; `storage.buckets.tracks` = `file_size_limit 5242880`, `allowed_mime_types {application/gzip,application/x-gzip}`; policy `avatars_write_own`/`avatars_update_own` vincolate al nome esatto `<uid>/avatar.jpg`, nuova `avatars_delete_own`, nuova `tracks_read_visible` (select su `tracks` per chi può leggere la sessione a cui la traccia appartiene). Il download vero (`FeedApi.downloadTrack` + cache) è un task del feed successivo: qui nasce solo la condizione server, senza la quale quel task non è scrivibile. E8.9 verifica limiti e policy in pgTAP.

- [ ] **Step 1: Scrivi il test che fallisce** — `tool/sql/smoke_storage_limits.sql`:

```sql
-- Smoke test per 20260906107000_storage_limits.sql (N98, N44).
-- tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_storage_limits.sql
--
-- Cosa può e cosa non può fare questo file: `file_size_limit` e
-- `allowed_mime_types` li applica storage-api, non Postgres, quindi qui si
-- verifica che le colonne del bucket abbiano il valore giusto (il controllo
-- end-to-end via HTTP è nello Step 4). Le policy su storage.objects invece
-- sono RLS vera e si provano inserendo righe dentro la transazione.

\set ON_ERROR_STOP on

begin;

insert into auth.users (id, email) values
  ('a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8', 'user-a-store@smoke.test'),
  ('b8b8b8b8-b8b8-4b8b-8b8b-b8b8b8b8b8b8', 'user-b-store@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('c8c8c8c8-c8c8-4c8c-8c8c-c8c8c8c8c8c8', 'Smoke Spot Store', 45.4, 9.2, 'IT', 'community', 'smoke');

-- Sessione di A, privata per ora, con la sua traccia su Storage.
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('smoke-store-sess-001', 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8', 'kite',
   'c8c8c8c8-c8c8-4c8c-8c8c-c8c8c8c8c8c8', now(), 1800, 'private', now());

insert into public.session_metrics (session_id, metrics, track_ref)
values ('smoke-store-sess-001', '{}'::jsonb,
        'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz');

insert into storage.objects (bucket_id, name, owner_id)
values ('tracks', 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz',
        'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8');

-- ============================================================
-- N98: i due bucket hanno limiti dichiarati.
-- ============================================================
do $$
declare v_limit bigint; v_mimes text[];
begin
  select file_size_limit, allowed_mime_types into v_limit, v_mimes
    from storage.buckets where id = 'avatars';
  if v_limit is distinct from 262144 then
    raise exception 'bucket avatars: file_size_limit = % (atteso 262144)', v_limit;
  end if;
  if v_mimes is distinct from array['image/jpeg'] then
    raise exception 'bucket avatars: allowed_mime_types = % (atteso {image/jpeg})', v_mimes;
  end if;

  select file_size_limit, allowed_mime_types into v_limit, v_mimes
    from storage.buckets where id = 'tracks';
  if v_limit is distinct from 5242880 then
    raise exception 'bucket tracks: file_size_limit = % (atteso 5242880)', v_limit;
  end if;
  if not ('application/gzip' = any(v_mimes)) then
    raise exception 'bucket tracks: allowed_mime_types = % (atteso application/gzip)', v_mimes;
  end if;
end $$;

-- ============================================================
-- N98: nel bucket avatars l'unico nome scrivibile è <uid>/avatar.jpg.
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8","role":"authenticated"}', true);

insert into storage.objects (bucket_id, name, owner_id)
values ('avatars', 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/avatar.jpg',
        'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8');

do $$
begin
  insert into storage.objects (bucket_id, name, owner_id)
  values ('avatars', 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/page.html',
          'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8');
  raise exception 'avatars_write_own: nome arbitrario accettato (hosting abusivo)';
exception when insufficient_privilege then null;
end $$;

-- N252/N98: l'avatar è cancellabile dal suo proprietario.
delete from storage.objects
 where bucket_id = 'avatars'
   and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/avatar.jpg';

do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'avatars'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/avatar.jpg';
  if n <> 0 then
    raise exception 'avatars_delete_own: avatar non cancellato (% righe)', n;
  end if;
end $$;

reset role;

-- ============================================================
-- N44: la traccia segue la visibilità della sessione.
-- ============================================================
-- Sessione privata: B non vede l'oggetto.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b8b8b8b8-b8b8-4b8b-8b8b-b8b8b8b8b8b8","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz';
  if n <> 0 then
    raise exception 'tracks: traccia di una sessione privata visibile a terzi (% righe)', n;
  end if;
end $$;

reset role;

-- La sessione diventa public.
update public.sessions set visibility = 'public' where id = 'smoke-store-sess-001';

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b8b8b8b8-b8b8-4b8b-8b8b-b8b8b8b8b8b8","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz';
  if n <> 1 then
    raise exception 'tracks_read_visible: traccia di una sessione public non leggibile (% righe)', n;
  end if;
end $$;

-- Ma B non può sovrascriverla né cancellarla: la lettura è sola lettura.
do $$
begin
  update storage.objects set owner_id = 'b8b8b8b8-b8b8-4b8b-8b8b-b8b8b8b8b8b8'
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz';
  if found then
    raise exception 'tracks: terzo ha potuto modificare la traccia altrui';
  end if;
end $$;

reset role;

-- Anche il guest può leggerla (feed pubblico senza login, spec §8).
set local role anon;
do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/smoke-store-sess-001.json.gz';
  if n <> 1 then
    raise exception 'tracks_read_visible: guest non legge la traccia di una sessione public (% righe)', n;
  end if;
end $$;
reset role;

-- Un oggetto senza sessione corrispondente resta invisibile a chiunque
-- non sia il proprietario (nessun accesso "a tentativi" per nome).
insert into storage.objects (bucket_id, name, owner_id)
values ('tracks', 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/orfana.json.gz',
        'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8');

set local role anon;
do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where bucket_id = 'tracks'
     and name = 'a8a8a8a8-a8a8-4a8a-8a8a-a8a8a8a8a8a8/orfana.json.gz';
  if n <> 0 then
    raise exception 'tracks: oggetto senza sessione visibile ad anon (% righe)', n;
  end if;
end $$;
reset role;

rollback;

\echo 'SMOKE STORAGE LIMITS: tutti i controlli superati.'
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_storage_limits.sql
```

Atteso: `ERROR: bucket avatars: file_size_limit = <NULL> (atteso 262144)` alla prima asserzione (oggi i bucket sono creati senza limiti, `20260804113544_core.sql:138`).

- [ ] **Step 3: Implementazione minima** — `supabase/migrations/20260906107000_storage_limits.sql`:

```sql
-- E8.8 — Limiti veri sui bucket e traccia leggibile da chi può vedere la
-- sessione (N98, N44).
--
-- 1. N98: `avatars` (pubblico) e `tracks` sono stati creati senza
--    `file_size_limit` né `allowed_mime_types`, e le policy vincolavano
--    solo la *cartella* (`foldername(name)[1] = uid`). Conseguenze reali:
--    un autenticato poteva caricare `<uid>/page.html` e farselo servire da
--    `<project>.supabase.co/storage/v1/object/public/avatars/...` (hosting
--    arbitrario sul nostro dominio), e 20 file da 50 MB esaurivano il GB
--    del free tier, bloccando la pubblicazione di tutti (l'upload della
--    traccia è il primo passo di `_publish`). La compressione a 200 KB
--    esisteva solo lato client, cioè solo per chi usa la nostra app.
--    Mancava anche la policy DELETE: l'avatar non si poteva rimuovere.
-- 2. N44: `tracks_own` era l'unica policy del bucket, quindi la traccia di
--    una sessione pubblica non era scaricabile da nessuno tranne l'autore
--    — il feed non potrà mai mostrare il tracciato vero finché la
--    condizione server non esiste.

-- ============================================================
-- 1. Limiti di dimensione e tipo (N98)
-- ============================================================
-- avatars: 256 KB (il client comprime a ≤200 KB, il margine copre il
-- riquadro EXIF) e solo JPEG, che è ciò che `uploadAvatarBytes` produce.
update storage.buckets
   set file_size_limit = 262144,
       allowed_mime_types = array['image/jpeg']
 where id = 'avatars';

-- tracks: 5 MB di gzip sono ~10 h di traccia a 1 Hz, molto oltre la
-- sessione più lunga plausibile; il mime è quello che manda
-- `SupabaseSyncApi.uploadTrack` (`application/gzip`), con la variante
-- storica `application/x-gzip` accettata per non rompere client vecchi.
update storage.buckets
   set file_size_limit = 5242880,
       allowed_mime_types = array['application/gzip', 'application/x-gzip']
 where id = 'tracks';

-- ============================================================
-- 2. avatars: un solo nome scrivibile per utente (N98)
-- ============================================================
-- `<uid>/avatar.jpg` è già ciò che scrive il client: qui smette di essere
-- una convenzione e diventa il solo oggetto che quell'utente può creare.
drop policy avatars_write_own on storage.objects;
create policy avatars_write_own on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg');

-- L'update aveva solo USING: senza WITH CHECK si poteva rinominare il
-- proprio avatar in un nome qualsiasi del bucket e rientrare dalla finestra.
drop policy avatars_update_own on storage.objects;
create policy avatars_update_own on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg')
  with check (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg');

create policy avatars_delete_own on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg');

-- ============================================================
-- 3. tracks: lettura per chi può vedere la sessione (N44)
-- ============================================================
-- `tracks_own` (for all) resta e copre il proprietario. Questa policy
-- aggiunge la sola SELECT, e la visibilità la decide la RLS di
-- `sessions`/`session_metrics`: l'exists qui sotto non è security definer,
-- quindi vede solo le righe che il chiamante potrebbe leggere comunque —
-- privata → nessuna riga, followers → solo i follower, public → tutti,
-- guest compreso.
create policy tracks_read_visible on storage.objects for select to authenticated, anon
  using (
    bucket_id = 'tracks'
    and exists (
      select 1 from public.session_metrics m
       where m.track_ref = storage.objects.name
    )
  );
```

`docs/notes/dev-setup.md` — in coda alla sezione «Migrations» (dopo riga 36):

```markdown
## Bucket Storage

Due bucket, entrambi con limiti dichiarati nel DB (migration
`20260906107000_storage_limits.sql`), non solo lato client:

| bucket    | pubblico | dimensione max | mime                              | path                          |
|-----------|----------|----------------|-----------------------------------|-------------------------------|
| `avatars` | sì       | 256 KB         | `image/jpeg`                      | `<uid>/avatar.jpg` (unico)    |
| `tracks`  | no       | 5 MB           | `application/gzip`                | `<uid>/<sessionId>.json.gz`   |

`tracks` è leggibile dal proprietario e da chiunque possa leggere la
sessione a cui la traccia appartiene (`track_ref` in `session_metrics`):
è la RLS di `sessions` a decidere, non una copia della regola.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' \
  -f supabase/migrations/20260906107000_storage_limits.sql -c 'rollback'
# atteso: UPDATE 1, UPDATE 1, DROP POLICY, CREATE POLICY ×2 (write/update), CREATE POLICY ×2 (delete/read), ROLLBACK

tool/db.sh push
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_storage_limits.sql
# atteso: "SMOKE STORAGE LIMITS: tutti i controlli superati."

tool/db.sh psql -Atc "select id, file_size_limit, allowed_mime_types from storage.buckets order by id"
# atteso: avatars|262144|{image/jpeg}   tracks|5242880|{application/gzip,application/x-gzip}

# Controllo end-to-end del limite mime (lo applica storage-api, non Postgres):
SB_URL=$(grep -E '^SUPABASE_URL=' .env | cut -d= -f2- | tr -d '"')
SB_SRK=$(grep -E '^SUPABASE_SERVICE_ROLE_KEY=' .env | cut -d= -f2- | tr -d '"')
printf '<html>hosting abusivo</html>' > /tmp/kite_smoke_page.html
curl -s -o /dev/null -w '%{http_code}\n' -X POST \
  "$SB_URL/storage/v1/object/avatars/smoke/page.html" \
  -H "Authorization: Bearer $SB_SRK" -H 'Content-Type: text/html' \
  --data-binary @/tmp/kite_smoke_page.html
# atteso: 400 (mime type text/html is not supported); prima della migration: 200
rm -f /tmp/kite_smoke_page.html

flutter analyze   # atteso: No issues found! (nessun file Dart toccato, è una verifica di non-regressione)
flutter test      # atteso: All tests passed!
```

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260906107000_storage_limits.sql tool/sql/smoke_storage_limits.sql \
        docs/notes/dev-setup.md
git commit -m "fix(db): limiti di dimensione/mime/nome sui bucket Storage, avatar cancellabile, traccia leggibile da chi vede la sessione (N98, N44)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E8.9: Raggio, indici e FK degli spot + suite pgTAP eseguita in CI su un database vergine

**Chiude:** A110, A111, N103, N1
**Files:**
- Create: `supabase/migrations/20260906108000_spots_fk_indexes_nearby.sql`
- Create: `supabase/tests/database/00_schema_invariants_test.sql`
- Create: `supabase/tests/database/10_rls_sessions_test.sql`
- Create: `supabase/tests/database/20_rls_social_test.sql`
- Create: `test/tool/db_tests_test.dart`
- Modify: `tool/db.sh` (nuovo comando `test` + testo d'uso; file riscritto da E0.3, si aggiunge un `case`)
- Modify: `test/tool/db_sh_test.dart` (ultimo test: l'elenco comandi ora include `test`)
- Modify: `.github/workflows/ci.yml` (nuovo job `db`, dopo il job `deno`)
- Modify: `tool/sql/smoke_core.sql:51-61` (nearby_spots: caso «spot lontano escluso dal raggio piccolo»)
- Modify: `docs/notes/dev-setup.md:21-30` (sezione «Operazioni DB»: `tool/db.sh test`)
- Test: `supabase/tests/database/*.sql`, `test/tool/db_tests_test.dart`
**Interfaces:**
- Consumes: `tool/db.sh` di E0.3 (`load_env`, `PGPASSWORD`, `DB_URL` senza password, `case` dei comandi) e il suo test `test/tool/db_sh_test.dart`; `.github/workflows/ci.yml` di E0.5 (job `flutter`/`swift`/`deno`/`shell`, `supabase/setup-cli@v1` già usata in `db-backup.yml`); tutte le migration precedenti di E8 (E8.1…E8.8) più `public.update_session_meta(...) returns integer` di E8.1, `public.join_spot_group(uuid)` idempotente di E8.2, `public.follow_counts(uuid)`, `reports_uniq`, `username_impersonates` e le funzioni leaderboard di E8.7, i limiti e `tracks_read_visible` di E8.8.
- Produces: `public.nearby_spots(double precision, double precision, double precision, integer)` che filtra davvero per raggio e regge l'antimeridiano; indici `sessions_feed_keyset_idx` e `sessions_spot_idx`; FK `sessions_spot_id_fkey`/`profiles_home_spot_fk` con `on delete set null`; comando `tool/db.sh test` (esegue `supabase/tests/database/*.sql` sul progetto, ogni file in transazione con `rollback`); job CI `db` che riapplica **tutte** le migration su un database vergine (`supabase db reset`) e poi esegue la stessa suite (`supabase test db`). Regola operativa da qui in avanti: `tool/db.sh push` solo dopo `tool/db.sh test` verde.
**Prerequisito [UTENTE]:** su GitHub → Settings → Branches, aggiungere `CI / db` ai required status check di `develop` (facoltativo: senza, il job gira comunque e si vede rosso nella PR). Nessun segreto nuovo: il job `db` usa solo Docker sul runner, mai il progetto Supabase reale.

- [ ] **Step 1: Scrivi il test che fallisce**

Prima di tutto, i nomi reali dei vincoli FK da sostituire (verificati sul DB, non a memoria):

```bash
tool/db.sh psql -Atc "select conname, confdeltype from pg_constraint where conrelid='public.sessions'::regclass and contype='f'"
# atteso oggi: sessions_user_id_fkey|c   sessions_spot_id_fkey|a
tool/db.sh psql -Atc "select conname, confdeltype from pg_constraint where conrelid='public.profiles'::regclass and contype='f'"
# atteso oggi: profiles_id_fkey|c   profiles_home_spot_fk|a      ('a' = NO ACTION, N103)
```

`supabase/tests/database/00_schema_invariants_test.sql`:

```sql
-- pgTAP — invarianti di schema che nessuna migration futura può rompere in
-- silenzio (N1). Gira sia in CI (`supabase test db`, database vergine in
-- Docker) sia sul progetto reale (`tool/db.sh test`): per questo il file si
-- apre con `create extension if not exists pgtap` (no-op nello stack
-- locale, dove è già installata) e si chiude con `rollback` — nessun test
-- lascia una riga dietro di sé.

begin;
create extension if not exists pgtap;
select plan(12);

-- ============================================================
-- RLS deny-by-default (vincolo di progetto, non negoziabile)
-- ============================================================
select is_empty(
  $$select c.relname::text from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity$$,
  'ogni tabella di public ha RLS abilitata'
);

select is_empty(
  $$select polname::text from pg_policy
     where polrelid = 'public.sessions'::regclass and polcmd = 'w'$$,
  'nessuna policy UPDATE su sessions: i metadati passano solo da update_session_meta'
);

select ok(
  not has_table_privilege('anon', 'public.leaderboard_mv', 'select')
  and not has_table_privilege('authenticated', 'public.leaderboard_mv', 'select'),
  'leaderboard_mv resta chiusa ai ruoli client (solo get_leaderboard/get_my_rank)'
);

-- ============================================================
-- Indici (A111, N103)
-- ============================================================
select ok(
  exists (select 1 from pg_indexes
           where schemaname = 'public' and indexname = 'sessions_feed_keyset_idx'),
  'indice keyset (started_at desc, id desc) per la paginazione del feed (A111)'
);

select ok(
  exists (select 1 from pg_indexes
           where schemaname = 'public' and indexname = 'sessions_spot_idx'),
  'indice su sessions.spot_id (N103)'
);

select ok(
  exists (select 1 from pg_indexes
           where schemaname = 'public' and indexname = 'reports_open_idx'),
  'indice parziale sulla coda di moderazione aperta (A113)'
);

-- ============================================================
-- FK verso spots cancellabili (N103) — confdeltype 'n' = SET NULL
-- ============================================================
select is(
  (select confdeltype::text from pg_constraint
    where conrelid = 'public.sessions'::regclass and conname = 'sessions_spot_id_fkey'),
  'n', 'sessions.spot_id -> spots: ON DELETE SET NULL'
);

select is(
  (select confdeltype::text from pg_constraint
    where conrelid = 'public.profiles'::regclass and conname = 'profiles_home_spot_fk'),
  'n', 'profiles.home_spot_id -> spots: ON DELETE SET NULL'
);

-- ============================================================
-- Bucket Storage con limiti dichiarati (N98)
-- ============================================================
select is(
  (select file_size_limit from storage.buckets where id = 'avatars'),
  262144::bigint, 'bucket avatars: 256 KB massimi'
);

select ok(
  (select allowed_mime_types = array['image/jpeg'] from storage.buckets where id = 'avatars'),
  'bucket avatars: solo image/jpeg'
);

select is(
  (select file_size_limit from storage.buckets where id = 'tracks'),
  5242880::bigint, 'bucket tracks: 5 MB massimi'
);

select ok(
  (select 'application/gzip' = any(allowed_mime_types) from storage.buckets where id = 'tracks'),
  'bucket tracks: solo gzip'
);

select * from finish();
rollback;
```

`supabase/tests/database/10_rls_sessions_test.sql`:

```sql
-- pgTAP — visibilità delle sessioni e immutabilità post-publish (N1).
-- Tre utenti: A autore, B follower, C estraneo.

begin;
create extension if not exists pgtap;
select plan(11);

insert into auth.users (id, email) values
  ('11111111-1111-4111-8111-111111111111', 'pgtap-a@test.local'),
  ('22222222-2222-4222-8222-222222222222', 'pgtap-b@test.local'),
  ('33333333-3333-4333-8333-333333333333', 'pgtap-c@test.local');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('44444444-4444-4444-8444-444444444444', 'pgTAP Spot', 45.4, 9.2, 'IT', 'community', 'pgtap');

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('pgtap-sess-private01', '11111111-1111-4111-8111-111111111111', 'kite',
   '44444444-4444-4444-8444-444444444444', now() - interval '2 hours', 1800, 'private',
   timestamptz '2026-03-01 08:00:00Z'),
  ('pgtap-sess-followr01', '11111111-1111-4111-8111-111111111111', 'kite',
   '44444444-4444-4444-8444-444444444444', now() - interval '3 hours', 1800, 'followers',
   timestamptz '2026-03-01 08:00:00Z'),
  ('pgtap-sess-public001', '11111111-1111-4111-8111-111111111111', 'wing',
   '44444444-4444-4444-8444-444444444444', now() - interval '4 hours', 1800, 'public',
   timestamptz '2026-03-01 08:00:00Z');

insert into public.session_metrics (session_id, metrics, track_ref) values
  ('pgtap-sess-private01', '{}'::jsonb, '11111111-1111-4111-8111-111111111111/pgtap-sess-private01.json.gz'),
  ('pgtap-sess-public001', '{}'::jsonb, '11111111-1111-4111-8111-111111111111/pgtap-sess-public001.json.gz');

insert into storage.objects (bucket_id, name, owner_id) values
  ('tracks', '11111111-1111-4111-8111-111111111111/pgtap-sess-private01.json.gz',
   '11111111-1111-4111-8111-111111111111'),
  ('tracks', '11111111-1111-4111-8111-111111111111/pgtap-sess-public001.json.gz',
   '11111111-1111-4111-8111-111111111111');

insert into public.follows (follower_id, followee_id) values
  ('22222222-2222-4222-8222-222222222222', '11111111-1111-4111-8111-111111111111');

-- ============================================================
-- anon
-- ============================================================
set local role anon;

select is(
  (select count(*)::int from public.sessions where id like 'pgtap-sess-%'),
  1, 'anon vede solo la sessione public'
);

select is(
  (select count(*)::int from public.session_metrics where session_id = 'pgtap-sess-private01'),
  0, 'anon non vede le metriche di una sessione privata'
);

select is(
  (select count(*)::int from storage.objects
    where name = '11111111-1111-4111-8111-111111111111/pgtap-sess-public001.json.gz'),
  1, 'anon scarica la traccia di una sessione public (N44)'
);

select is(
  (select count(*)::int from storage.objects
    where name = '11111111-1111-4111-8111-111111111111/pgtap-sess-private01.json.gz'),
  0, 'anon non scarica la traccia di una sessione privata'
);

reset role;

-- ============================================================
-- C (estraneo) e B (follower)
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);

select is(
  (select count(*)::int from public.sessions where id like 'pgtap-sess-%'),
  1, 'un autenticato non-follower vede solo la public'
);

reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated"}', true);

select is(
  (select count(*)::int from public.sessions where id like 'pgtap-sess-%'),
  2, 'il follower vede public + followers'
);

-- Il follower non può comunque toccare la sessione altrui. Attenzione: una
-- riga filtrata dalla USING di una policy (o da una policy che non esiste
-- affatto, come qui) non alza 42501 — sparisce e basta. Si conta quindi
-- quante righe l'UPDATE ha davvero toccato: zero.
select results_eq(
  $$with u as (update public.sessions set notes = 'mia ora'
                where id = 'pgtap-sess-public001' returning 1)
    select count(*)::bigint from u$$,
  $$values (0::bigint)$$,
  'un terzo non modifica la sessione altrui: 0 righe toccate'
);

reset role;

-- ============================================================
-- A (autore): niente UPDATE diretto nemmeno sulla propria, LWW via RPC
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}', true);

select results_eq(
  $$with u as (update public.sessions set duration_s = 99999
                where id = 'pgtap-sess-public001' returning 1)
    select count(*)::bigint from u$$,
  $$values (0::bigint)$$,
  'nemmeno l''autore fa UPDATE diretto: la sessione è immutabile dopo il publish'
);

select is(
  public.update_session_meta('pgtap-sess-public001', 'nota nuova', 4::smallint, 'followers',
                             timestamptz '2026-03-01 09:00:00Z'),
  1, 'update_session_meta con client_updated_at più recente aggiorna una riga'
);

select is(
  public.update_session_meta('pgtap-sess-public001', 'nota vecchia', 1::smallint, 'public',
                             timestamptz '2026-03-01 07:00:00Z'),
  0, 'update_session_meta con timestamp più vecchio non tocca nulla (LWW)'
);

select is(
  (select visibility from public.sessions where id = 'pgtap-sess-public001'),
  'followers', 'ha vinto la scrittura più recente'
);

reset role;

select * from finish();
rollback;
```

`supabase/tests/database/20_rls_social_test.sql`:

```sql
-- pgTAP — moderazione, conteggi social, report, gruppi, leaderboard e
-- nearby_spots (N1, e regressione su A83/A84/N30/A113/A110/N329).

begin;
create extension if not exists pgtap;
select plan(13);

insert into auth.users (id, email) values
  ('55555555-5555-4555-8555-555555555555', 'pgtap-s1@test.local'),
  ('66666666-6666-4666-8666-666666666666', 'pgtap-s2@test.local');

insert into public.spots (id, name, lat, lon, country, source, attribution) values
  ('77777777-7777-4777-8777-777777777777', 'pgTAP Vicino', 45.4, 9.2, 'IT', 'community', 'pgtap'),
  ('88888888-8888-4888-8888-888888888888', 'pgTAP Lontano', 46.3, 9.2, 'IT', 'community', 'pgtap');

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('pgtap-soc-public001', '55555555-5555-4555-8555-555555555555', 'kite',
   '77777777-7777-4777-8777-777777777777', now() - interval '1 hour', 1800, 'public', now());

insert into public.session_metrics (session_id, max_jump_m, metrics)
values ('pgtap-soc-public001', 7.25, '{}'::jsonb);

insert into public.follows (follower_id, followee_id) values
  ('66666666-6666-4666-8666-666666666666', '55555555-5555-4555-8555-555555555555');

-- ============================================================
-- A83: conteggi al guest, tabella follows comunque chiusa
-- ============================================================
set local role anon;

-- `integer`, non `bigint`: `follow_counts` esiste da E8.5
-- (20260906104000_follows_privacy_comments_realtime.sql) con
-- `returns table (followers integer, following integer)`, e E8.7 non l'ha
-- ricreata — `create or replace function` non può cambiare il tipo di
-- ritorno e un overload renderebbe la chiamata ambigua per PostgREST. Con
-- `1::bigint` questo results_eq fallirebbe per tipo, non per valore.
select results_eq(
  $$select followers, following from public.follow_counts('55555555-5555-4555-8555-555555555555')$$,
  $$values (1::integer, 0::integer)$$,
  'il guest legge i conteggi veri via follow_counts (A83)'
);

-- CASE, non un semplice count: se ad anon manca proprio il GRANT su
-- follows, la sottoquery alzerebbe 42501 invece di dire "0 righe".
select ok(
  case when has_table_privilege('anon', 'public.follows', 'select')
       then (select count(*) from public.follows) = 0
       else true end,
  'il grafo delle follow resta illeggibile ad anon'
);

reset role;

-- ============================================================
-- A84 + N30: username e commenti
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"55555555-5555-4555-8555-555555555555","role":"authenticated"}', true);

select lives_ok(
  $$update public.profiles set username = 'badminton_pro'
     where id = '55555555-5555-4555-8555-555555555555'$$,
  'uno username legittimo che contiene "admin" dentro una parola è ammesso (A84)'
);

select throws_ok(
  $$update public.profiles set username = 'admin123'
     where id = '55555555-5555-4555-8555-555555555555'$$,
  '23514', null, 'admin123 resta bloccato'
);

select throws_ok(
  $$update public.profiles set username = 'moderatore_kite'
     where id = '55555555-5555-4555-8555-555555555555'$$,
  '23514', null, 'la lista copre anche l''italiano (N30)'
);

select lives_ok(
  $$insert into public.comments (session_id, user_id, body)
    values ('pgtap-soc-public001', '55555555-5555-4555-8555-555555555555',
            'great support from the crew')$$,
  'un commento innocuo non è più "linguaggio non consentito" (A84)'
);

select throws_ok(
  $$insert into public.comments (session_id, user_id, body)
    values ('pgtap-soc-public001', '55555555-5555-4555-8555-555555555555', 'sei un coglione')$$,
  '23514', null, 'l''insulto resta bloccato'
);

-- ============================================================
-- A113: report deduplicati
-- ============================================================
select lives_ok(
  $$insert into public.reports (reporter_id, target_kind, target_id, reason)
    values ('55555555-5555-4555-8555-555555555555', 'profile',
            '66666666-6666-4666-8666-666666666666', 'abuse')$$,
  'la prima segnalazione entra'
);

select throws_ok(
  $$insert into public.reports (reporter_id, target_kind, target_id, reason)
    values ('55555555-5555-4555-8555-555555555555', 'profile',
            '66666666-6666-4666-8666-666666666666', 'spam')$$,
  '23505', null, 'la seconda segnalazione identica è un duplicato (A113)'
);

-- ============================================================
-- E8.2: un solo gruppo per spot anche a due chiamate
-- ============================================================
select ok(
  public.join_spot_group('77777777-7777-4777-8777-777777777777')
  = public.join_spot_group('77777777-7777-4777-8777-777777777777'),
  'join_spot_group è idempotente: due chiamate, lo stesso gruppo'
);

select is(
  (select count(*)::int from public.spot_groups
    where spot_id = '77777777-7777-4777-8777-777777777777'),
  1, 'un solo gruppo per spot (A27)'
);

reset role;

-- ============================================================
-- A110: nearby_spots rispetta il raggio
-- ============================================================
set local role anon;

select is(
  (select count(*)::int from public.nearby_spots(45.4, 9.2, 5000, 50)
    where id = '88888888-8888-4888-8888-888888888888'),
  0, 'uno spot a ~100 km non è "vicino" con raggio 5 km (A110)'
);

reset role;

-- ============================================================
-- N329: leaderboard sulla visibilità corrente
-- ============================================================
-- Seconda sessione public, ma del mese scorso: serve a distinguere un
-- ricontrollo di visibilità *nello scope della riga* da uno che guarda solo
-- «esiste ancora una public di questo sport» (20260908170000, round di fix 1
-- di E8.7). Senza di lei le asserzioni sotto passano anche con l'exists
-- rotto, perché non resterebbe nessuna public da trovare.
insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('pgtap-soc-public002', '55555555-5555-4555-8555-555555555555', 'kite',
   '77777777-7777-4777-8777-777777777777',
   date_trunc('month', now()) - interval '10 days', 1800, 'public', now());
insert into public.session_metrics (session_id, max_jump_m, metrics)
values ('pgtap-soc-public002', 3.0, '{}'::jsonb);

refresh materialized view public.leaderboard_mv;
update public.sessions set visibility = 'private' where id = 'pgtap-soc-public001';

set local role anon;

select is(
  (select count(*)::int from public.get_leaderboard('week', 'kite', 'max_jump_m', null, 500)
    where user_id = '55555555-5555-4555-8555-555555555555'),
  0, 'la sessione tornata privata sparisce subito dalla classifica week (N329)'
);

select is(
  (select count(*)::int from public.get_leaderboard('month', 'kite', 'max_jump_m', null, 500)
    where user_id = '55555555-5555-4555-8555-555555555555'),
  0, 'la sessione tornata privata sparisce subito dalla classifica month (N329)'
);

-- 'all': la riga resta, ed è corretto — l'utente ha ancora una sessione
-- public in quello scope. Resta stale solo il *valore* fino al refresh
-- (residuo dichiarato, docs/notes/fase1b-vincoli-da-review.md:50).
select is(
  (select count(*)::int from public.get_leaderboard('all', 'kite', 'max_jump_m', null, 500)
    where user_id = '55555555-5555-4555-8555-555555555555'),
  1, 'con una public superstite la riga all resta (residuo dichiarato di N329)'
);

reset role;

select * from finish();
rollback;
```

`test/tool/db_tests_test.dart` — il guard che tiene insieme suite, runner e CI:

```dart
// N1: la suite pgTAP esiste solo se qualcuno la esegue. Questo test tiene
// insieme i tre pezzi (file di test, comando tool/db.sh test, job CI) senza
// toccare un database.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final Directory testsDir = Directory('supabase/tests/database');

  test('la suite pgTAP esiste', () {
    expect(testsDir.existsSync(), isTrue, reason: 'manca supabase/tests/database');
    final List<File> files = testsDir
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith('.sql'))
        .toList();
    expect(files.length, greaterThanOrEqualTo(3));
  });

  test('ogni file pgTAP apre una transazione, pianifica e fa rollback', () {
    for (final File f in testsDir.listSync().whereType<File>().where((File f) => f.path.endsWith('.sql'))) {
      final String sql = f.readAsStringSync();
      expect(sql, contains('create extension if not exists pgtap'), reason: f.path);
      expect(sql, contains(RegExp(r'select plan\(\d+\)')), reason: f.path);
      expect(sql, contains('select * from finish()'), reason: f.path);
      expect(sql.trimRight(), endsWith('rollback;'), reason: f.path);
      // Nessun test deve poter committare sul progetto reale.
      expect(sql, isNot(contains(RegExp(r'^\s*commit;', multiLine: true))), reason: f.path);
    }
  });

  test('tool/db.sh espone il comando test', () {
    final String sh = File('tool/db.sh').readAsStringSync();
    expect(sh, contains('supabase/tests/database'));
    expect(sh, contains('push | psql | test | dump | restore'));
  });

  test('la CI riapplica le migration da zero ed esegue la suite', () {
    final String ci = File('.github/workflows/ci.yml').readAsStringSync();
    expect(ci, contains('supabase db reset'));
    expect(ci, contains('supabase test db'));
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
flutter test test/tool/db_tests_test.dart
```

Atteso: 4 test rossi, il primo con `manca supabase/tests/database`.

```bash
tool/db.sh test
```

Atteso: `tool/db.sh: comando sconosciuto 'test' (usare: push | psql | dump | restore <file>)`, exit 1.

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260906108000_spots_fk_indexes_nearby.sql`:

```sql
-- E8.9 — Spot cancellabili, paginazione indicizzata, nearby_spots che
-- rispetta il raggio (N103, A111, A110).
--
-- 1. N103: `sessions.spot_id` e `profiles.home_spot_id` puntano a `spots`
--    senza ON DELETE. Ripulire uno spot OSM duplicato ('Lo Stagnone'
--    doppio) falliva con 23503 se anche un solo profilo ce l'aveva come
--    home spot. SET NULL: lo spot sparisce, la sessione resta (i suoi dati
--    sono suoi, non dello spot).
-- 2. A111: la paginazione keyset del feed ordina per (started_at desc,
--    id desc) e nessun indice segue quell'ordine — i due esistenti sono
--    (user_id, started_at) e (visibility, started_at). Con decine di
--    migliaia di sessioni ogni pagina costringe a un sort completo.
-- 3. A110: `nearby_spots` accetta p_radius_m e non lo usa: filtra un box
--    fisso di ±1.5° (~330 km di lato) e ordina per distanza. "Spot entro
--    5 km" restituiva spot a 90 km, e cambiare il raggio non cambiava
--    nulla. Nessuno la chiama ancora (spot_repository.dart:3 la esclude
--    esplicitamente): si sistema ora, prima che la geolocalizzazione della
--    fase 3 la renda visibile all'utente.

-- ============================================================
-- 1. FK verso spots: SET NULL (N103)
-- ============================================================
alter table public.sessions drop constraint sessions_spot_id_fkey;
alter table public.sessions
  add constraint sessions_spot_id_fkey foreign key (spot_id)
  references public.spots(id) on delete set null;

alter table public.profiles drop constraint profiles_home_spot_fk;
alter table public.profiles
  add constraint profiles_home_spot_fk foreign key (home_spot_id)
  references public.spots(id) on delete set null;

-- Senza indice, la SET NULL (e ogni "sessioni di questo spot") scandisce
-- l'intera tabella.
create index sessions_spot_idx on public.sessions (spot_id) where spot_id is not null;

-- ============================================================
-- 2. Indice keyset del feed (A111)
-- ============================================================
create index sessions_feed_keyset_idx on public.sessions (started_at desc, id desc);

-- ============================================================
-- 3. nearby_spots: il raggio decide davvero (A110)
-- ============================================================
-- Il box di pre-filtro si deriva dal raggio (1° di latitudine ≈ 111320 m;
-- in longitudine si divide per il coseno della latitudine, con un pavimento
-- a 0.01 per non esplodere ai poli), poi la distanza haversine vera taglia
-- gli angoli del rettangolo. La differenza di longitudine è riportata in
-- [-180, 180] prima del confronto, così una ricerca a 179.5°E trova anche
-- gli spot a 179.5°W; l'haversine è già periodico e non ha bisogno di
-- correzioni. Raggio e limite sono clampati: la funzione è `grant`ata ad
-- anon e nessuno deve poter chiedere "tutti gli spot del mondo" con un
-- raggio di 10^12.
create or replace function public.nearby_spots(p_lat double precision, p_lon double precision,
  p_radius_m double precision default 100000, p_limit integer default 25)
returns table (id uuid, name text, lat double precision, lon double precision,
               country text, distance_m double precision)
language sql stable security definer set search_path = public as $$
  with box as (
    select
      least(greatest(coalesce(p_radius_m, 100000), 0), 500000) as radius_m,
      least(greatest(coalesce(p_radius_m, 100000), 0), 500000) / 111320.0 as dlat,
      least(greatest(coalesce(p_radius_m, 100000), 0), 500000)
        / (111320.0 * greatest(cos(radians(p_lat)), 0.01)) as dlon
  ),
  candidates as (
    select s.id, s.name, s.lat, s.lon, s.country,
           2 * 6371000 * asin(least(1.0, sqrt(
             pow(sin(radians((s.lat - p_lat)/2)), 2) +
             cos(radians(p_lat)) * cos(radians(s.lat)) * pow(sin(radians((s.lon - p_lon)/2)), 2)
           ))) as distance_m
      from public.spots s, box b
     where s.lat between p_lat - b.dlat and p_lat + b.dlat
       and (
         b.dlon >= 180
         or abs((((s.lon - p_lon)::numeric + 540) % 360) - 180) <= b.dlon::numeric
       )
  )
  select c.id, c.name, c.lat, c.lon, c.country, c.distance_m
    from candidates c, box b
   where c.distance_m <= b.radius_m
   order by c.distance_m
   limit greatest(least(coalesce(p_limit, 25), 200), 1);
$$;
grant execute on function public.nearby_spots to authenticated, anon;
```

`tool/db.sh` — nuovo `case` prima di `dump)` e testo d'uso aggiornato (l'header dei commenti in testa al file e il messaggio del ramo `*)`):

```bash
  test)
    shopt -s nullglob
    tests=("$repo_root"/supabase/tests/database/*.sql)
    if [[ ${#tests[@]} -eq 0 ]]; then
      echo "tool/db.sh test: nessun file in supabase/tests/database" >&2
      exit 1
    fi
    failed=0
    for t in "${tests[@]}"; do
      echo "── $(basename "$t")"
      if out="$(psql "$DB_URL" -X -q -v ON_ERROR_STOP=1 -f "$t" 2>&1)"; then
        printf '%s\n' "$out"
        grep -qE '^not ok' <<<"$out" && failed=1
      else
        printf '%s\n' "$out" >&2
        failed=1
      fi
    done
    if [[ "$failed" -ne 0 ]]; then
      echo "tool/db.sh test: FALLITO (nessuna modifica applicata: ogni file finisce con rollback)" >&2
      exit 1
    fi
    echo "tool/db.sh test: suite pgTAP verde"
    ;;
```

e nel ramo finale:

```bash
  *)
    echo "tool/db.sh: comando sconosciuto '$cmd' (usare: push | psql | test | dump | restore <file>)" >&2
    exit 1
    ;;
```

più, nell'intestazione di commento dello script, la riga d'uso:

```bash
#   tool/db.sh test                     # supabase/tests/database/*.sql (pgTAP, in rollback)
```

`test/tool/db_sh_test.dart` — ultimo test, l'elenco comandi è cambiato:

```dart
  test('comando sconosciuto elenca i comandi disponibili', () async {
    final ProcessResult r = await runDbSh(['nope']);
    expect(r.exitCode, 1);
    expect(r.stderr.toString(), contains('push | psql | test | dump | restore'));
  });
```

`.github/workflows/ci.yml` — nuovo job dopo `deno`:

```yaml
  db:
    # Le migration girano su un database vergine (Docker sul runner, mai il
    # progetto reale): `supabase db reset` le riapplica tutte dall'inizio e
    # fallisce se una dipende da uno stato che non c'è, poi `supabase test
    # db` esegue la suite pgTAP. In locale Docker non è avviato: lì la
    # stessa suite si esegue con `tool/db.sh test` contro il progetto, in
    # transazione con rollback.
    runs-on: ubuntu-latest
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@v4
      - uses: supabase/setup-cli@v1
        with:
          version: 2.106.0
      - name: Stack locale (Postgres 17 + storage)
        run: supabase start -x studio,imgproxy,edge-runtime,logflare,vector
      - name: Migration riapplicate da zero
        run: supabase db reset
      - name: Suite pgTAP
        run: supabase test db
      - name: Log del database (solo se qualcosa è rosso)
        if: failure()
        run: docker logs supabase_db_kite --tail 200
```

`tool/sql/smoke_core.sql` — righe 51-61, il caso funzionale di `nearby_spots` diventa anche un caso negativo:

```sql
-- nearby_spots: security definer, grant a anon; il raggio deve contare (A110).
do $$
declare
  n int;
begin
  select count(*) into n from public.nearby_spots(45.4, 9.2, 100000, 25)
  where id = '33333333-3333-3333-3333-333333333333';
  if n <> 1 then
    raise exception 'anon nearby_spots: spot di test non trovato nel raggio atteso';
  end if;

  -- Lo stesso spot, cercato da ~180 km di distanza con raggio 5 km: fuori.
  select count(*) into n from public.nearby_spots(47.0, 9.2, 5000, 25)
  where id = '33333333-3333-3333-3333-333333333333';
  if n <> 0 then
    raise exception 'anon nearby_spots: p_radius_m ignorato, spot lontano restituito';
  end if;
end $$;
```

`docs/notes/dev-setup.md` — sezione «Operazioni DB», in coda al blocco dei comandi:

```markdown
```sh
tool/db.sh test               # suite pgTAP (supabase/tests/database/*.sql)
```

`tool/db.sh test` esegue ogni file in una transazione chiusa da `rollback`:
gira sul progetto reale senza lasciare righe. La stessa suite gira in CI
(job `db`) su un database vergine in Docker, dopo aver riapplicato tutte le
migration con `supabase db reset` — è quella la verifica che le migration si
applichino da zero, impossibile in locale finché Docker non è avviato.
**Regola: `tool/db.sh push` solo dopo `tool/db.sh test` verde.**
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' \
  -f supabase/migrations/20260906108000_spots_fk_indexes_nearby.sql -c 'rollback'
# atteso: ALTER TABLE ×4, CREATE INDEX ×2, CREATE FUNCTION, GRANT, ROLLBACK

tool/db.sh push
tool/db.sh test
# atteso: tre file, nessuna riga "not ok", "tool/db.sh test: suite pgTAP verde"

tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_core.sql
# atteso: "SMOKE CORE: tutti i controlli superati." (con il nuovo caso a raggio 5 km)

tool/db.sh psql -Atc "select conname, confdeltype from pg_constraint where conname in ('sessions_spot_id_fkey','profiles_home_spot_fk')"
# atteso: sessions_spot_id_fkey|n   profiles_home_spot_fk|n

tool/db.sh psql -Atc "explain (costs off) select id from public.sessions order by started_at desc, id desc limit 20" | head -3
# atteso: "Limit" + "Index Scan using sessions_feed_keyset_idx" (niente Sort)

bash -n tool/db.sh && shellcheck -S warning tool/db.sh   # atteso: nessun output
flutter test test/tool/db_tests_test.dart test/tool/db_sh_test.dart   # atteso: 10 verdi
flutter analyze                                          # atteso: No issues found!
flutter test                                             # atteso: All tests passed!
ruby -ryaml -e 'YAML.load_file(".github/workflows/ci.yml"); puts "yaml ok"'
```

Il job CI si verifica solo su GitHub (Docker sul runner): dopo il push del branch, `gh run watch` finché `CI / db` non è verde. Se `supabase start` fallisse su `pg_cron` (`create extension pg_cron` in `20260804115519_leaderboard.sql:6` richiede la libreria precaricata: l'immagine `supabase/postgres` la precarica, ma una versione futura potrebbe cambiare), lo si vede nei log del passo «Migration riapplicate da zero» e si aggiunge prima di `supabase db reset`:

```bash
docker exec supabase_db_kite psql -U postgres -c "alter system set shared_preload_libraries = 'pg_stat_statements,pg_cron'"
docker restart supabase_db_kite && sleep 10
```

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260906108000_spots_fk_indexes_nearby.sql \
        supabase/tests/database/00_schema_invariants_test.sql \
        supabase/tests/database/10_rls_sessions_test.sql \
        supabase/tests/database/20_rls_social_test.sql \
        test/tool/db_tests_test.dart test/tool/db_sh_test.dart tool/db.sh \
        .github/workflows/ci.yml tool/sql/smoke_core.sql docs/notes/dev-setup.md
git commit -m "test(db): suite pgTAP su RLS/RPC in CI da database vergine; nearby_spots rispetta il raggio, indice keyset del feed, FK spots ON DELETE SET NULL (N1, A110, A111, N103)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---
