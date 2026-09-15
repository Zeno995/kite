# Spot: copertura italiana e proposte degli utenti — design

Data: 2026-09-15
Stato: approvato in brainstorming, da tradurre in piano di implementazione.

## 1. Problema

Gli spot italiani non si trovano nell'app. L'indagine (vedi §2) ha stabilito che
la causa non è nel codice: **OpenStreetMap non ha gli spot kite italiani**.

Numeri misurati sul DB live e su Overpass il 2026-09-15:

- `public.spots` contiene 290 righe, tutte `source='osm'`, tutte inserite il
  2026-08-04 alle 10:38:10 (import unico, mai ripetuto).
- La query dell'import, oggi, rende nel mondo 294 elementi con `name`. In DB ce
  ne sono 290: l'import ha preso il 100% di ciò che quella query può dare.
  **Nessun troncamento.**
- Dentro i confini italiani (`area["ISO3166-1"="IT"]`) OSM ha 24 elementi con
  `sport=kitesurfing`, di cui **15 con un nome**. Quello è il tetto teorico.
- Nel bbox Italia il DB ha 21 righe, 6 delle quali sono francesi, svizzere o
  tunisine → **15 italiane**, cioè esattamente il massimo ottenibile. Di queste,
  **14 su 15 sono scuole, negozi, club o la sede della federazione**.
- Su 18 ricerche tipiche di un utente italiano, **16 danno zero risultati**:
  stagnone, marsala, trettu, porto pollo, talamone, gizzeria, garda, chioggia,
  sottomarina, vada, bibione, comacchio, sicilia, italy, …

Un solo spot vero e cercabile in tutta Italia: *Porto Liscia*. Talamone esiste
ma si chiama `Kite surf beach`. Lo Stagnone **è** in OSM — due nodi
`sport=kitesurfing`, `node/12407041259` e `node/12407041266` — ma **senza tag
`name`**, quindi il parser li scarta (`tool/src/overpass_parser.dart:66`).

### Concause secondarie, tutte misurate

| # | Problema | Evidenza |
|---|---|---|
| 1 | Il filtro `tags.name` scarta 9/24 elementi italiani (37,5%) | `overpass_parser.dart:66` |
| 2 | Il match esatto `sport="kitesurfing"` perde le liste con `;`: in Italia i named passano da 15 a 32 (+113%) con `sport~"kite",i` | `import_spots.dart:20` |
| 3 | I nomi OSM non sono i nomi d'uso: "Porto Liscia"≠Porto Pollo, "Kite surf beach"≠Talamone | `spot_repository.dart:70` |
| 4 | `country` deriva solo da `addr:country`, presente su 1 elemento italiano su 32 → 278/290 righe NULL, UI mostra `—` | `overpass_parser.dart:83` |
| 5 | `ilike` non è accent-insensitive: `frejus`→0, `fréjus`→1 | DB live |
| 6 | `limit 20` + `order by name`: "kite" fa 131 match, 13 righe italiane su 16 tagliate fuori | `spot_repository.dart:70-76` |
| 7 | Nessuna ricerca per vicinanza raggiungibile dalla UI: `nearest()` ha un solo chiamante | `session_enricher.dart:132` |
| 8 | L'utente non può aggiungere uno spot: unica policy `spots_select` FOR SELECT | `20260804113544_core.sql:113` |
| 9 | Import mai ripetuto né documentato (README/DEPLOY: 0 occorrenze), un solo commit `be6c227` | `min(created_at)=max(created_at)` |

### Cosa è stato escluso dall'indagine

- **Non le `relation`** escluse dalla query: in Italia ce ne sono 0 con tag kite.
  Costo dell'esclusione: zero elementi.
- **Non un dataset terzo**: OpenWaterAtlas (Zenodo 20668393, CC-BY-4.0, 2928
  spot) ha 11 spot kite italiani, e sono bit-per-bit gli stessi record OSM che
  abbiamo già. È un derivato OSM con lo stesso buco.
- **Non il rate limit di Overpass**: l'import ha preso tutto il prendibile.

## 2. Obiettivo

1. Portare la copertura italiana a un livello utilizzabile.
2. Permettere agli utenti di proporre gli spot mancanti, disponibili subito per
   loro.
3. Dare al founder un modo di approvarli, rendendoli pubblici per tutti.

## 3. Decisioni prese

| Asse | Decisione | Conseguenza |
|---|---|---|
| Superficie di approvazione | **Dashboard Supabase** | Niente ruolo admin nel DB, niente RLS admin, niente schermata admin |
| Spot pending nel feed | **Nome visibile, non cercabile** | RLS `status='public' or created_by = auth.uid()` |
| Rifiuto | **Rifiuto + unione, entrambi** | Due RPC: `spot_reject`, `spot_merge` |
| Recupero OSM | **Tag allargati, POI commerciali scartati** | `sport~"kite",i` + colonna `kind` |
| Schema della visibilità | **Colonne su `spots`** (opzione A) | Nessuna tabella di proposte separata |
| Coordinate nel percorso "cerco, non trovo" | **Geocoding Nominatim** | Nessuna dipendenza nuova, solo `http` |
| Notifica di nuova proposta | **Nessuna** | Il founder controlla la coda quando vuole |

### Perché non una tabella `spot_proposals` separata

L'utente attacca sessioni, gruppi e allerte alla proposta. Promuovendola in
`spots` l'id cambierebbe, e ogni approvazione dovrebbe ripuntare tutte le FK —
esattamente il lavoro che `spot_merge` deve fare solo nel caso eccezionale del
duplicato. Inoltre, fino alla promozione, quelle FK non potrebbero nemmeno
esistere. Con le colonne su `spots`, **l'approvazione è un solo UPDATE**.

## 4. Modello dati

Una migration, `supabase/migrations/<ts>_spots_proposals.sql`.

### 4.1 Colonne nuove su `public.spots`

```sql
alter table public.spots
  add column status text not null default 'public'
    check (status in ('public','pending','rejected')),
  add column created_by uuid references public.profiles(id) on delete set null,
  add column kind text not null default 'spot'
    check (kind in ('spot','school')),
  add column rejected_reason text check (char_length(rejected_reason) <= 200),
  add column proposed_at timestamptz,
  add column admin_area text check (char_length(admin_area) <= 60);
```

- `default 'public'`: le 290 righe esistenti e il seed restano pubbliche senza
  backfill.
- `created_by … on delete set null`: se l'utente cancella l'account lo spot
  sopravvive senza autore. Precedente in repo: `spot_groups.created_by` si
  comporta così (verificato in `E13-field-test.md:1306`).
- `admin_area`: la regione (es. "Sicilia"). Oggi `cityRegion` mostra `—` su
  278 righe su 290; è ciò che distingue due "Kite Beach" in lista.

Il vincolo `spots_source_check` va esteso per accettare `'curated'`:

```sql
alter table public.spots drop constraint spots_source_check;
alter table public.spots add constraint spots_source_check
  check (source in ('osm','community','curated'));
```

### 4.2 Colonna generata per la ricerca

```sql
create extension if not exists unaccent;

alter table public.spots
  add column name_norm text
  generated always as (lower(public.immutable_unaccent(name))) stored;

create index spots_name_norm_idx on public.spots (name_norm text_pattern_ops);
```

`unaccent()` è `stable`, non `immutable`, quindi **non** è usabile direttamente
in una colonna generata: serve un wrapper `immutable` dichiarato tale, con
`search_path` fissato. È il motivo per cui la migration deve definirlo prima.

Sull'indice, per onestà: un btree `text_pattern_ops` serve al match per
**prefisso** (`name_norm like 'q%'`), non a quello per sottostringa, che resta un
seq scan. A ~380 righe è irrilevante — l'indice è lì per la metà del ranking che
può usarlo, non per risolvere la ricerca. Vedi §11 per quando riconsiderarlo.

### 4.3 Indici

- `spots_name_norm_idx` — ricerca per nome (oggi `ilike` è un seq scan: nessun
  indice su `name`, solo `spots_pkey`, `spots_osm_id_key`, `spots_lat_lon_idx`).
- `spots_pending_idx on public.spots (created_by) where status = 'pending'` —
  per il rate limit e per la coda di moderazione.

## 5. RLS e sicurezza

### 5.1 Lettura

```sql
drop policy spots_select on public.spots;
create policy spots_select on public.spots
  for select to authenticated, anon
  using (status = 'public' or created_by = auth.uid());
```

Questa policy da sola produce il risultato voluto per la ricerca: **pubblici più
i miei pending**. Non serve nessun filtro aggiuntivo lato client per la
visibilità.

### 5.2 Insert

```sql
create policy spots_propose on public.spots
  for insert to authenticated
  with check (
    created_by = auth.uid()
    and status = 'pending'
    and kind = 'spot'
    and source = 'community'
    and osm_id is null
    and char_length(trim(name)) between 2 and 60
    and not public.contains_banned_word(name)
    and (
      select count(*) from public.spots s
      where s.created_by = auth.uid() and s.status = 'pending'
    ) < 5
  );
```

Nessuno può auto-approvarsi (`status='pending'` obbligatorio), fingersi OSM
(`source='community'`, `osm_id is null`) né marcarsi come scuola. Il rate limit
è 5 proposte pending per utente. `contains_banned_word` esiste già
(`20260906106000_social_moderation.sql:98`) ed è già `grant`-ata ad
`authenticated`.

### 5.3 Update e delete

Nessuna policy. Restano possibili **solo a `service_role`**, cioè dal dashboard
e dalle RPC di §6.

### 5.4 `nearby_spots` — il caso che sfugge

`public.nearby_spots` è `security definer`
(`20260906108000_spots_fk_indexes_nearby.sql:54`) e quindi **bypassa la RLS**:
così com'è, dopo questa migration restituirebbe i pending di tutti. Va
modificata perché filtri da sé:

```sql
where (s.status = 'public' or s.created_by = auth.uid())
  and s.kind = 'spot'
  and ...
```

## 6. Operazioni admin

Tre funzioni `security definer`, **senza `grant` ad `authenticated`**: eseguibili
solo da `service_role`, dal SQL editor del dashboard.

```sql
spot_approve(p_spot uuid)                  -- status='public', rejected_reason=null
spot_reject(p_spot uuid, p_reason text)    -- status='rejected' + motivo
spot_merge(p_pending uuid, p_canonical uuid)
```

### 6.1 `spot_merge`: ordine obbligatorio

Le FK verso `spots` hanno comportamenti diversi:

| Tabella | Colonna | On delete |
|---|---|---|
| `sessions` | `spot_id` | `set null` (`20260906108000:23-26`) |
| `profiles` | `home_spot_id` | `set null` (`20260906108000:28-31`) |
| `spot_groups` | `spot_id` | `cascade` (`20260804114313_social.sql:29`) |
| `wind_alerts` | `spot_id` | `cascade` (`20260914090000_wind_alerts.sql:15`) |

Quindi `spot_merge` deve **ripuntare prima, cancellare dopo**, in una
transazione. Cancellare per primo distruggerebbe gruppi e allerte invece di
migrarli.

Due collisioni da gestire, altrimenti la RPC fallisce sul vincolo:

- **`spot_groups` ha un unique su `spot_id`**
  (`20260908110000_spot_groups_unique.sql`). Se entrambi gli spot hanno un
  gruppo, i `group_members` del gruppo pending vanno fusi in quello canonico
  (saltando chi è già membro, e senza promuovere nessuno ad `admin`) e il gruppo
  pending cancellato — non ripuntato.
- **`wind_alerts` ha un upsert con limite per utente**
  (`20260914100000_wind_alerts_limit_upsert.sql`). Se un utente ha un'allerta su
  entrambi gli spot, quella sul pending va cancellata, non ripuntata.

### 6.2 Coda di moderazione

Nessun trigger, nessuna notifica: scelta esplicita. La coda si legge con

```sql
select id, name, lat, lon, admin_area, created_by, proposed_at
from public.spots where status = 'pending' order by proposed_at;
```

## 7. Creazione spot lato utente

Vincolo di partenza: **l'app non ha né mappa né geolocalizzazione**. Zero
dipendenze di mappa o location in `pubspec.yaml`; le tracce sono disegnate con un
`CustomPainter` su geometria normalizzata (`lib/ui/foundation/track_geometry.dart`).
Il design non introduce nessuna delle due.

### 7.1 Percorso primario — dalla sessione registrata

`session_enricher.dart:132` chiama già `nearest()` dopo ogni sessione. Quando
torna `null`, l'app sa due cose: che l'utente è stato in un posto reale, e le sue
coordinate GPS vere.

Flusso: sessione senza spot noto → "Questa sessione non è su uno spot
conosciuto. Come si chiama?" → la riga nasce con le coordinate della traccia.
Coordinate reali garantite, nessun input numerico, nessuna dipendenza nuova.

### 7.2 Percorso secondario — dalla ricerca vuota

Nello stato vuoto della ricerca (`spot_search_status.dart`), un pulsante
"Proponi «\<query\>»". Le coordinate arrivano dal **geocoding Nominatim**:
l'utente sceglie fra i risultati, con nome e zona. Nessuna dipendenza nuova
(basta `http`), stessa fonte ODbL già usata per il seed.

Vincoli d'uso di Nominatim da rispettare: User-Agent dedicato e identificabile,
massimo 1 richiesta al secondo, nessun uso in batch. Alle volumetrie dell'app non
sono un limite. Il fallimento della chiamata non deve bloccare il flusso: si
degrada mostrando l'errore, non una lista vuota (stessa regola dell'audit 9, già
applicata a `spotSearchProvider`).

### 7.3 Anti-duplicato

Prima dell'insert, in entrambi i percorsi: `nearby_spots(lat, lon, 3000)`. Se
esiste già qualcosa entro 3 km, si mostra "Intendevi *Lo Stagnone*?" con la
distanza. La proposta parte solo se l'utente dice di no.

È la difesa che conta di più: la maggioranza dei duplicati nasce da gente che non
trova un nome che *esiste già*.

### 7.4 Stato dei propri pending

Uno spot proprio in attesa si vede in ricerca con un'etichetta "in attesa di
approvazione"; se rifiutato, mostra il motivo. Serve a non farglielo riproporre.

## 8. Recupero del dato esistente

### 8.1 Seed curato

Migration con gli 89 spot italiani dell'Appendice A:
`source='curated'`, `status='public'`, `kind='spot'`, `country='IT'`,
`admin_area=<regione>`, `attribution` valorizzata (le coordinate vengono da
Nominatim, quindi ODbL).

`osm_id` sintetico `seed/it/<slug>`. **Non è cosmetico**: `spots_osm_id_key` è
`UNIQUE(osm_id)` senza `NULLS NOT DISTINCT`, quindi righe multiple con `osm_id`
NULL sono legali e `on conflict (osm_id)` non le intercetta mai — un seed con
`osm_id` NULL si duplicherebbe in silenzio a ogni riesecuzione. Il prefisso
`seed/it/` non può collidere con gli osm_id reali, che hanno forma `node/<id>` o
`way/<id>`.

```sql
insert into public.spots (name, lat, lon, country, admin_area, source, osm_id, attribution)
values (...)
on conflict (osm_id) do update
  set name = excluded.name, lat = excluded.lat, lon = excluded.lon,
      country = excluded.country, admin_area = excluded.admin_area,
      attribution = excluded.attribution;
```

### 8.2 Import OSM allargato

In `tool/import_spots.dart` e `tool/src/overpass_parser.dart`:

- query `sport~"kite",i` invece del match esatto: prende
  `sailing;kitesurfing;windsurfing`, `kitesurf`, `kite_surf`. In Italia porta i
  named da 15 a 32.
- classificazione `kind`: nome contenente *school / schule / scuola / szko /
  escuela / ecole / shop / store / center / centre / centro / club / camp /
  rental / noleggio / academy / federaz / association / resort* → `kind='school'`.
  Oggi sarebbero 48 righe su 290, e 14 su 15 in Italia.
- gestione della chiave `remark` nella risposta Overpass, oggi ignorata (`grep`:
  0 occorrenze in `tool/`): è il segnale di risultato parziale. Senza
  controllarla un import troncato passa per completo. Va trattata come errore,
  non come successo.
- `SpotImport.toRow()` deve valorizzare `kind` e lasciare `status` al default.

Gli elementi OSM **senza nome** restano esclusi, inclusi i due nodi de Lo
Stagnone: il seed curato copre già quei posti col nome giusto, e un toponimo da
reverse-geocoding produrrebbe righe come "Contrada Birgi Vecchi" che nessuno
cerca.

### 8.3 Backfill

`country='IT'` sulle righe italiane, **escludendo** i sei `osm_id` che cadono nel
bbox ma non sono in Italia:

```
node/2470911317, node/2470903272, node/2470907668   -- Francia
way/620080833, way/156002725                        -- Svizzera
way/251795198                                       -- Tunisia
```

### 8.4 Documentazione operativa

L'import non è nominato né in `README.md` né in `DEPLOY.md` (0 occorrenze in
entrambi). Va aggiunta una riga in `DEPLOY.md` con il comando e la cadenza
consigliata.

## 9. Lettura e ricerca lato app

### 9.1 `spots_search` RPC

`searchByName` oggi è una select PostgREST diretta (`spot_repository.dart:70`) e
non può fare né ranking né normalizzazione. Viene sostituita da una RPC
`security definer`:

```sql
spots_search(p_q text, p_limit integer default 20)
returns table (id uuid, name text, lat double precision, lon double precision,
               country text, admin_area text, status text, match_rank integer)
```

Centralizza tre cose:

- **accenti**: confronto su `name_norm` (§4.2). Oggi `frejus`→0, `fréjus`→1.
- **ranking prefix-first**: oggi `order by name limit 20` su "kite" fa 131 match
  e taglia fuori 13 righe italiane su 16. Chi comincia per la query viene prima,
  poi chi la contiene, poi alfabetico.
- **filtri**: `kind='spot'` e `status='public' or created_by = auth.uid()`.

`grant execute to authenticated, anon`.

### 9.2 Modifiche al client

| File | Modifica |
|---|---|
| `lib/data/community/spot_repository.dart` | `SpotApi.searchByName` passa dalla RPC; `SpotInfo` guadagna `status` e `admin_area`; `_parse` usa `admin_area ?? country ?? '—'` |
| `lib/ui/foundation/widgets/spot_picker_sheet.dart` | Etichetta "in attesa" sui propri pending; pulsante "Proponi «q»" nello stato vuoto |
| `lib/ui/foundation/widgets/spot_search_status.dart` | Nuovo ramo per lo stato vuoto con azione di proposta |
| *nuovo* `lib/ui/screens/spot/propose_spot_sheet.dart` | Sheet di proposta: nome, scelta coordinate, conferma anti-duplicato |
| *nuovo* `lib/data/community/spot_proposal_repository.dart` | Insert della proposta, chiamata `nearby_spots`, geocoding Nominatim |
| `lib/data/session_enricher.dart` | Aggancio del percorso primario quando `nearest()` torna `null` |
| `lib/l10n/app_it.arb`, `app_en.arb` | Stringhe nuove |

Il pulsante "Proponi" va mostrato **solo a utente autenticato**: la policy di
insert richiede `auth.uid()`. Da guest va gestito con `ensureSignedIn`, la
convenzione già seguita da ogni altra mutazione community in questo codebase.

### 9.3 Onboarding

`step3_home_spot.dart` non ha il pulsante RIPROVA sul ramo di errore, che invece
la sheet ha (`spot_picker_sheet.dart:110-118`, key `spot-picker-retry`). Va
allineato: è lo stesso `SpotSearchField`, e l'incoerenza si nota proprio nel
momento in cui l'utente non trova il proprio spot.

## 10. Test

### 10.1 pgTAP — `supabase/tests/database/40_rls_spots_test.sql`

Girano in rollback via `tool/db.sh test`.

- un utente vede i propri pending; **non** vede quelli di un altro utente;
- `anon` non vede alcun pending;
- insert con `status='public'` → rifiutato;
- insert con `source='osm'` o `kind='school'` → rifiutato;
- insert con `created_by` di un altro utente → rifiutato;
- insert con nome contenente una banned word → rifiutato;
- il sesto pending dello stesso utente → rifiutato;
- update e delete diretti su `spots` da `authenticated` → rifiutati;
- **`nearby_spots` non restituisce i pending altrui** (il caso che esiste solo
  perché è `security definer`);
- `spots_search` non restituisce `kind='school'`.

### 10.2 Smoke — `tool/sql/smoke_spot_lifecycle.sql`

Sul DB reale, come gli altri 30 file in `tool/sql/`.

- proponi → approva → lo spot compare in ricerca per un secondo utente;
- proponi → rifiuta → resta visibile solo al creatore, col motivo;
- **`spot_merge` nel caso cattivo**: entrambi gli spot hanno un gruppo *e*
  un'allerta dello stesso utente. È dove l'unique di `spot_groups` e il cascade
  si scontrano;
- `spot_merge` verifica che le sessioni siano state ripuntate e non azzerate.

### 10.3 Dart

- `test/tool/import_spots_test.dart`: fixture con valori multipli
  (`sailing;kitesurfing;windsurfing`), classificazione `kind='school'`, chiave
  `remark` trattata come errore.
- test nuovo sulla lista seed: 89 righe, slug unici, coordinate dentro il bbox
  italiano, nessun nome duplicato.
- `SpotRepository` sulla nuova RPC con un fake, come già fa per `SpotApi`.
- `SpotProposalRepository`: anti-duplicato, errore di geocoding che si propaga
  invece di diventare lista vuota.

### 10.4 l10n

Le stringhe nuove passano da `test/l10n/arb_parity_test.dart` e dalla guardia
anti-hardcoded, già mordente dopo il commit `45461b9`.

## 11. Fuori scope

- Schermata admin in-app e ruolo `is_admin`: approvazione da dashboard.
- Notifica push al founder alla nuova proposta.
- Geolocalizzazione e mappa interattiva.
- Recupero degli elementi OSM senza nome via reverse-geocoding.
- Copertura curata di paesi diversi dall'Italia.
- Indice trigram (`pg_trgm`) sulla ricerca: a ~380 righe non serve. Da
  riconsiderare se si importa il mondo intero.

## Appendice A — Seed, 89 spot italiani

Coordinate da geocoding Nominatim (OSM, ODbL). `V` = match su oggetto geografico
specifico (spiaggia, capo, frazione, POI nominato). `A` = approssimata (centroide
comune, strada o POI vicino), comunque entro ~1-2 km dal launch reale.

Per gli spot molto estesi (Stagnone, Giannella, Poetto, Sottomarina) il punto è
indicativo dell'area, non della spiaggia esatta: sufficiente per la ricerca per
nome e per `nearby_spots` con raggio.

### Sicilia (12)

| Nome | lat | lon | Regione | |
|---|---|---|---|---|
| Lo Stagnone (Marsala) | 37.8604 | 12.4809 | Sicilia | V |
| Stagnone Nord - Birgi | 37.8857 | 12.4985 | Sicilia | A |
| Lido Marausa | 37.9404 | 12.5104 | Sicilia | A |
| Mondello | 38.2062 | 13.3246 | Sicilia | V |
| Capo Peloro - Torre Faro | 38.2661 | 15.6459 | Sicilia | V |
| Laghetti di Marinello (Oliveri) | 38.1422 | 15.0474 | Sicilia | V |
| Plaia di Catania | 37.4476 | 15.0865 | Sicilia | V |
| Isola delle Correnti (Portopalo) | 36.6454 | 15.0775 | Sicilia | V |
| Marzamemi | 36.7418 | 15.1177 | Sicilia | V |
| Punta Braccetto | 36.8167 | 14.4685 | Sicilia | V |
| Marina di Ragusa | 36.7840 | 14.5545 | Sicilia | V |
| Torre Salsa (Siculiana) | 37.3630 | 13.3254 | Sicilia | V |

### Sardegna (13)

| Nome | lat | lon | Regione | |
|---|---|---|---|---|
| Punta Trettu | 39.1120 | 8.4368 | Sardegna | V |
| Porto Botte | 39.0449 | 8.5669 | Sardegna | V |
| Porto Pino | 38.9655 | 8.5953 | Sardegna | V |
| Porto Pollo (Palau) | 41.1836 | 9.3244 | Sardegna | V |
| Capo Mannu | 40.0345 | 8.3820 | Sardegna | V |
| Putzu Idu | 40.0240 | 8.4098 | Sardegna | V |
| Su Giudeu - Chia | 38.8840 | 8.8635 | Sardegna | V |
| Poetto (Cagliari) | 39.2139 | 9.1773 | Sardegna | V |
| Porto Giunco (Villasimius) | 39.1105 | 9.5217 | Sardegna | V |
| Torre Grande (Oristano) | 39.9067 | 8.5163 | Sardegna | V |
| Platamona - Marina di Sorso | 40.8290 | 8.5542 | Sardegna | V |
| Li Junchi (Badesi) | 40.9737 | 8.8534 | Sardegna | V |
| La Cinta (San Teodoro) | 40.7952 | 9.6700 | Sardegna | V |

### Toscana (11)

| Nome | lat | lon | Regione | |
|---|---|---|---|---|
| Talamone | 42.5550 | 11.1335 | Toscana | V |
| Giannella (Orbetello) | 42.4360 | 11.1672 | Toscana | V |
| Feniglia | 42.4131 | 11.2191 | Toscana | V |
| Vada - Rosignano | 43.3509 | 10.4582 | Toscana | V |
| Marina di Cecina | 43.2996 | 10.4940 | Toscana | V |
| Marina di Grosseto | 42.7178 | 10.9810 | Toscana | V |
| Castiglione della Pescaia | 42.7611 | 10.8791 | Toscana | V |
| Punta Ala | 42.8013 | 10.7511 | Toscana | V |
| Rimigliano - San Vincenzo | 43.0567 | 10.5327 | Toscana | V |
| Marina di Vecchiano (Bocca di Serchio) | 43.7950 | 10.2674 | Toscana | V |
| Marina di Massa | 44.0095 | 10.1019 | Toscana | V |

### Lazio (6)

| Nome | lat | lon | Regione | |
|---|---|---|---|---|
| Focene | 41.8115 | 12.2138 | Lazio | V |
| Ostia - Canale dei Pescatori | 41.7474 | 12.3200 | Lazio | A |
| Santa Severa | 42.0218 | 11.9536 | Lazio | V |
| Sabaudia | 41.3031 | 13.0081 | Lazio | A |
| Serapo (Gaeta) | 41.2101 | 13.5673 | Lazio | V |
| Trevignano Romano (Lago di Bracciano) | 42.1400 | 12.2835 | Lazio | A |

### Campania, Calabria, Basilicata (7)

| Nome | lat | lon | Regione | |
|---|---|---|---|---|
| Miseno (Bacoli) | 40.7867 | 14.0841 | Campania | V |
| Lido di Paestum | 40.4283 | 14.9818 | Campania | A |
| Gizzeria - Hang Loose Beach | 38.9355 | 16.1913 | Calabria | V |
| Punta Alice (Cirò Marina) | 39.4007 | 17.1566 | Calabria | V |
| Le Castella | 38.9093 | 17.0236 | Calabria | V |
| Lido di Metaponto | 40.3606 | 16.8352 | Basilicata | V |
| Marina di Pisticci | 40.2966 | 16.7824 | Basilicata | V |

### Puglia (11)

| Nome | lat | lon | Regione | |
|---|---|---|---|---|
| Punta Prosciutto | 40.2945 | 17.7661 | Puglia | V |
| Torre Lapillo | 40.2810 | 17.8405 | Puglia | V |
| Torre San Giovanni (Ugento) | 39.8889 | 18.1140 | Puglia | V |
| Lido Marini | 39.8515 | 18.1867 | Puglia | V |
| Alimini (Otranto) | 40.1952 | 18.4630 | Puglia | A |
| Torre Canne | 40.8389 | 17.4655 | Puglia | V |
| Torre Guaceto | 40.7057 | 17.7830 | Puglia | A |
| Margherita di Savoia | 41.3800 | 16.1444 | Puglia | V |
| Siponto (Manfredonia) | 41.6100 | 15.8976 | Puglia | V |
| Marina di Lesina | 41.9114 | 15.3357 | Puglia | V |
| Scialmarino (Vieste) | 41.9188 | 16.1149 | Puglia | V |

### Adriatico centro-nord (18)

| Nome | lat | lon | Regione | |
|---|---|---|---|---|
| Punta Penna (Vasto) | 42.1742 | 14.7113 | Abruzzo | V |
| Lido Riccio (Ortona) | 42.3808 | 14.3676 | Abruzzo | V |
| Pescara | 42.4664 | 14.2285 | Abruzzo | A |
| Campomarino Lido | 41.9598 | 15.0548 | Molise | V |
| Spiaggia di Velluto (Senigallia) | 43.7350 | 13.1953 | Marche | V |
| Marina di Ravenna | 44.4608 | 12.2897 | Emilia-Romagna | V |
| Punta Marina Terme | 44.4387 | 12.2904 | Emilia-Romagna | V |
| Porto Garibaldi | 44.6784 | 12.2399 | Emilia-Romagna | V |
| Lido di Spina | 44.6507 | 12.2477 | Emilia-Romagna | V |
| Sottomarina (Chioggia) | 45.2149 | 12.2939 | Veneto | V |
| Isola Verde (Chioggia) | 45.1745 | 12.3194 | Veneto | V |
| Rosolina Mare | 45.1360 | 12.3212 | Veneto | V |
| San Nicolò (Lido di Venezia) | 45.4300 | 12.3819 | Veneto | A |
| Lido di Jesolo | 45.5033 | 12.6324 | Veneto | V |
| Caorle - Spiaggia di Ponente | 45.5928 | 12.8742 | Veneto | V |
| Bibione | 45.6427 | 13.0547 | Veneto | V |
| Lignano Sabbiadoro | 45.6695 | 13.1155 | Friuli-Venezia Giulia | V |
| Grado | 45.6765 | 13.3984 | Friuli-Venezia Giulia | V |

### Laghi e Trieste (11)

| Nome | lat | lon | Regione | |
|---|---|---|---|---|
| Barcola (Trieste) | 45.6811 | 13.7547 | Friuli-Venezia Giulia | V |
| Campione del Garda | 45.7528 | 10.7488 | Lombardia | V |
| Navene (Malcesine) | 45.7991 | 10.8382 | Veneto | V |
| Campagnola (Malcesine) | 45.7854 | 10.8207 | Veneto | V |
| Torbole | 45.8693 | 10.8764 | Trentino-Alto Adige | V |
| Colico - Villatico | 46.1270 | 9.3759 | Lombardia | V |
| Gera Lario | 46.1692 | 9.3729 | Lombardia | V |
| Domaso | 46.1510 | 9.3281 | Lombardia | A |
| Dervio | 46.0733 | 9.2983 | Lombardia | A |
| Lago di Santa Croce (Farra d'Alpago) | 46.1109 | 12.3398 | Veneto | V |
| Lago di Resia | 46.8017 | 10.5305 | Trentino-Alto Adige | V |

**Totale: 89.** Coperti tutti i grandi assenti rilevati dall'indagine: Lo
Stagnone, Punta Trettu, Porto Pollo, Talamone, Gizzeria, Campione del Garda,
Sottomarina/Chioggia, Rosignano/Vada, Bibione, Comacchio (Porto Garibaldi + Lido
di Spina), Marina di Grosseto, Capo Mannu, Sant'Antioco (Punta Trettu).

Le 12 righe marcate `A` sono da rifinire a mano se in field test servisse
precisione al metro: Ostia, Sabaudia, Trevignano, Paestum, Alimini, Torre
Guaceto, San Nicolò, Pescara, Domaso, Dervio, Stagnone Nord, Marausa.

## Appendice B — Fonti dell'indagine

- `https://overpass-api.de/api/interpreter` — conteggi `out count;`
- `https://nominatim.openstreetmap.org` — geocoding delle 89 coordinate (ODbL)
- `https://zenodo.org/records/20668393` — OpenWaterAtlas, CC-BY-4.0: verificato
  derivato OSM per l'Italia, 11 spot kite, gli stessi già in DB
- `https://github.com/pwittchen/varun.surf` — GPL-3.0, copertura PL/NL/AT/CZ,
  nessuna Italia
