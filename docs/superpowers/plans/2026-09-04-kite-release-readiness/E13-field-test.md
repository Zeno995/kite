## E13 — Protocollo di field test (Watch Ultra) e prerequisiti utente

Due documenti nel repo che chiudono il perimetro non automatizzabile del rilascio: `docs/notes/prerequisiti-utente.md` (ogni azione che solo il founder può fare — Developer Portal, App Store Connect, hosting, chiavi, dashboard — con dove si fa, cosa serve prima, quanto tempo, cosa sblocca) e `docs/notes/field-test-protocol.md` (14 scenari numerati eseguibili in acqua con Apple Watch Ultra e iPhone, ciascuno con precondizioni, passi, esito atteso e cosa registrare), più il protocollo di raccolta del golden dataset che rende calibrabili le metriche. Nessun codice di prodotto: i "test" di questo epic sono checker Dart che verificano che i documenti siano completi e coerenti col piano (ogni `Prerequisito [UTENTE]` del piano ha una voce nell'elenco; ogni scenario ha tutte le sezioni; ogni uid citato esiste nell'audit).

**Ordine e dipendenze:** E13.1 → E13.2 → E13.3 → E13.4. E13.1 va eseguito **per primo in assoluto, prima di E0.1**: contiene la rotazione dei segreti esposti in chat il 2026-08-04 e le azioni a lead time lungo (accordi Paid Apps, record App Store Connect, hosting legale) che, se avviate tardi, bloccano E9/E10/E11 a valle. E13.2 e E13.3 sono scrivibili subito (documentano il comportamento atteso *dopo* i fix, non quello odierno) ma vanno **eseguiti in acqua** solo a valle di E3 (watch), E1 (sync/auth), E4 (MVP), E9 (cancellazione account) ed E10 (IAP sandbox): il documento lo dichiara scenario per scenario nel campo `Sblocca/Richiede`. E13.4 produce il formato del dataset che E2 consuma per tarare soglie e tolleranze (`N221`, `N227`, `N228`, `N229`, `N315`, `N233`): va scritto prima della prima uscita in acqua, altrimenti la sessione di riferimento va rifatta. Il checker di E13.1 legge il piano assemblato `docs/superpowers/plans/2026-09-04-kite-release-readiness.md`, che esiste in repo dal commit del piano (precedente a E0.1).

**Difetti coperti**

- E13.1 — nessun uid (epic di documentazione). L'elenco è il percorso di chiusura *utente* di: `N130` (provider Apple da abilitare sul dashboard live), `C2` (URL pubblici di privacy e support), `A76` (privacy policy e termini linkati in app), `N33`/`N212` (icona definitiva), `N136` (materiale di submission), `N93`/`N140`/`N237` (chiave Apple per la revoca token in `delete_account`), `N128` (prodotti IAP reali), più la rotazione dei segreti e il keep-alive di `E0.9`.
- E13.2 — nessun uid. Verifica sul campo di: `A5`, `A6`, `A29`, `A30`, `A32`, `A87`, `N36`, `N151`, `N152`, `N154`, `N155`, `N156`, `N157`, `N167`, `N168`, `N169`, `N230`, `N231`, `N232`, `N268`, `N317`, `N177`.
- E13.3 — nessun uid. Verifica sul campo di: `N130`, `N143`, `A12`, `N141`, `N142`, `N100`, `N93`, `N140`, `N237`, `A82`, `A18`, `A33`, `N128`, `C0`.
- E13.4 — nessun uid. Produce il dataset che E2 consuma per chiudere `N221` (tolleranze dichiarate senza calibrazione), `N227` (latenza inclusa nell'airtime), `N228` (atterraggi morbidi), `N229` (`jumpMaxAirtimeMs`), `N315` (baseline del refiner), `N233` (nessun golden dataset reale).

Convenzioni comuni ai quattro task: i documenti sono in italiano (sono note operative per il founder, non UI: E7 non li tocca); ogni voce ha un id stabile (`U<n>` per i prerequisiti, `F<n>` per gli scenari) che il resto del piano può citare; i checker vivono in `test/docs/` e girano dentro `flutter test` come tutto il resto (precedente in repo: `test/tool/import_spots_test.dart` legge `tool/fixtures/overpass_sample.json` con `File(...)` relativo alla root, perché `flutter test` ha come cwd la root del progetto).

---

### Task E13.1: Elenco dei prerequisiti utente (`docs/notes/prerequisiti-utente.md`) + checker di copertura

**Chiude:** — (nessun uid: epic di documentazione; è il percorso di chiusura utente di `N130`, `C2`, `A76`, `N33`, `N212`, `N136`, `N93`, `N140`, `N237`, `N128` e la rotazione segreti di `E0.9`)
**Files:**
- Create: `docs/notes/prerequisiti-utente.md`
- Test: `test/docs/user_prereqs_test.dart`
**Interfaces:**
- Consumes: il piano assemblato `docs/superpowers/plans/2026-09-04-kite-release-readiness.md` (esiste in repo dal commit `docs(plan): piano release readiness + audit 2026-09-05`, precedente a E0.1) — il checker ne estrae le righe `Prerequisito [UTENTE]` con il task che le contiene.
- Produces: gli id stabili `U1…U23`; i due product id StoreKit `com.enzocorsiero.kite.pro.monthly` e `com.enzocorsiero.kite.pro.yearly` (E10 deve usare esattamente questi); la convenzione di riga `- **Task del piano:** E0.9, E1.8` che il checker usa per la copertura (accetta sia un id di task `E<n>.<m>` sia un id di epic `E<n>`); il campo `- **Fatto:** [ ]` che l'utente spunta.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `test/docs/user_prereqs_test.dart`:

```dart
// Checker del documento dei prerequisiti utente (E13.1). Nessuna rete e
// nessun mock: legge due file del repo con `File(...)` relativo alla root
// (cwd di `flutter test`), come fa gia' test/tool/import_spots_test.dart con
// tool/fixtures/overpass_sample.json.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kPrereqDoc = 'docs/notes/prerequisiti-utente.md';
const String kPlanDoc = 'docs/superpowers/plans/2026-09-04-kite-release-readiness.md';

/// Campi obbligatori di ogni voce `U<n>`.
const List<String> kRequiredFields = <String>[
  'Dove',
  'Serve prima',
  'Tempo',
  'Sblocca',
  'Task del piano',
  'Fatto',
];

class PrereqEntry {
  PrereqEntry(this.id, this.title);

  final int id;
  final String title;
  final Map<String, String> fields = <String, String>{};
}

List<PrereqEntry> parsePrereqs(List<String> lines) {
  final List<PrereqEntry> entries = <PrereqEntry>[];
  final RegExp head = RegExp(r'^### U(\d+) — (.+)$');
  final RegExp field = RegExp(r'^- \*\*([^*:]+):\*\*\s*(.*)$');
  PrereqEntry? current;
  for (final String line in lines) {
    final RegExpMatch? h = head.firstMatch(line);
    if (h != null) {
      current = PrereqEntry(int.parse(h.group(1)!), h.group(2)!.trim());
      entries.add(current);
      continue;
    }
    final RegExpMatch? f = field.firstMatch(line);
    if (f != null && current != null) {
      current.fields[f.group(1)!.trim()] = f.group(2)!.trim();
    }
  }
  return entries;
}

/// Task del piano che dichiarano un prerequisito utente reale. Le righe che
/// iniziano con "nessuno" sono dichiarazioni esplicite di assenza e non
/// richiedono una voce nell'elenco.
Map<String, String> planPrereqTasks(List<String> lines) {
  final Map<String, String> out = <String, String>{};
  final RegExp taskHead = RegExp(r'^### Task (E\d+\.\d+)');
  final RegExp prereq = RegExp(r'^\*\*Prerequisito \[UTENTE\]:\*\*\s*(.*)$');
  String? task;
  for (final String line in lines) {
    final RegExpMatch? t = taskHead.firstMatch(line);
    if (t != null) {
      task = t.group(1);
      continue;
    }
    final RegExpMatch? p = prereq.firstMatch(line);
    if (p != null && task != null) {
      final String body = p.group(1)!.trim();
      if (body.toLowerCase().startsWith('nessuno')) continue;
      out[task] = body;
    }
  }
  return out;
}

/// `E0` non deve combaciare dentro `E0.3`: da qui il lookahead su `[\w.]`.
bool mentions(String references, String ref) =>
    RegExp('(?<![\\w.])${RegExp.escape(ref)}(?![\\w.])').hasMatch(references);

void main() {
  final File doc = File(kPrereqDoc);
  final File plan = File(kPlanDoc);

  test('il documento dei prerequisiti esiste', () {
    expect(doc.existsSync(), isTrue, reason: 'manca $kPrereqDoc (E13.1)');
  });

  test('almeno 20 voci, numerate U1..Un senza buchi ne duplicati', () {
    final List<PrereqEntry> entries = parsePrereqs(doc.readAsLinesSync());
    expect(entries.length, greaterThanOrEqualTo(20));
    expect(
      entries.map((PrereqEntry e) => e.id).toList(),
      List<int>.generate(entries.length, (int i) => i + 1),
    );
    for (final PrereqEntry e in entries) {
      expect(e.title, isNotEmpty, reason: 'U${e.id} senza titolo');
    }
  });

  test('ogni voce ha Dove / Serve prima / Tempo / Sblocca / Task del piano / Fatto', () {
    final List<PrereqEntry> entries = parsePrereqs(doc.readAsLinesSync());
    for (final PrereqEntry e in entries) {
      for (final String field in kRequiredFields) {
        expect(
          e.fields.containsKey(field),
          isTrue,
          reason: 'U${e.id} "${e.title}": manca il campo **$field:**',
        );
      }
      for (final String field in <String>['Dove', 'Serve prima', 'Tempo', 'Sblocca', 'Task del piano']) {
        expect(
          e.fields[field],
          isNotEmpty,
          reason: 'U${e.id} "${e.title}": campo **$field:** vuoto',
        );
      }
      expect(
        e.fields['Fatto'],
        anyOf(<String>['[ ]', '[x]']),
        reason: 'U${e.id}: **Fatto:** deve essere "[ ]" o "[x]"',
      );
    }
  });

  test('nessun placeholder nel documento', () {
    final String body = doc.readAsStringSync();
    for (final String bad in <String>['TBD', 'TODO', 'XXX', 'da definire']) {
      expect(body.contains(bad), isFalse, reason: 'placeholder "$bad" in $kPrereqDoc');
    }
  });

  test('ogni Prerequisito [UTENTE] del piano e coperto da almeno una voce', () {
    expect(plan.existsSync(), isTrue, reason: 'manca $kPlanDoc (piano assemblato)');
    final List<PrereqEntry> entries = parsePrereqs(doc.readAsLinesSync());
    final Map<String, String> planTasks = planPrereqTasks(plan.readAsLinesSync());
    expect(planTasks, isNotEmpty, reason: 'nessun prerequisito trovato nel piano: parser da rivedere');

    for (final MapEntry<String, String> task in planTasks.entries) {
      final String epic = task.key.split('.').first;
      final bool covered = entries.any((PrereqEntry e) {
        final String refs = e.fields['Task del piano'] ?? '';
        return mentions(refs, task.key) || mentions(refs, epic);
      });
      expect(
        covered,
        isTrue,
        reason: 'il prerequisito di ${task.key} non ha voce in $kPrereqDoc: ${task.value}',
      );
    }
  });

  test('i task citati nelle voci esistono davvero nel piano', () {
    final List<PrereqEntry> entries = parsePrereqs(doc.readAsLinesSync());
    final Set<String> planTaskIds = RegExp(r'^### Task (E\d+\.\d+)', multiLine: true)
        .allMatches(plan.readAsStringSync())
        .map((RegExpMatch m) => m.group(1)!)
        .toSet();
    expect(planTaskIds, isNotEmpty);

    for (final PrereqEntry e in entries) {
      final String refs = e.fields['Task del piano'] ?? '';
      for (final RegExpMatch m in RegExp(r'E\d+\.\d+').allMatches(refs)) {
        expect(
          planTaskIds.contains(m.group(0)),
          isTrue,
          reason: 'U${e.id} cita ${m.group(0)}, che non esiste nel piano',
        );
      }
    }
  });

  test('i due product id StoreKit sono dichiarati una volta sola e coerenti', () {
    final String body = doc.readAsStringSync();
    expect('com.enzocorsiero.kite.pro.monthly'.allMatches(body).length, 1);
    expect('com.enzocorsiero.kite.pro.yearly'.allMatches(body).length, 1);
    expect(body.contains('4,99 €'), isTrue);
    expect(body.contains('34,99 €'), isTrue);
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/docs/user_prereqs_test.dart
```

Atteso: tutti i test rossi, il primo con

```
Expected: <true>
  Actual: <false>
manca docs/notes/prerequisiti-utente.md (E13.1)
```

e gli altri con `FileSystemException: Cannot open file, path = 'docs/notes/prerequisiti-utente.md'`.

- [ ] **Step 3: Implementazione minima**

Crea `docs/notes/prerequisiti-utente.md` con esattamente questo contenuto:

````markdown
# Prerequisiti utente — azioni che solo il founder può fare

Elenco completo e ordinato di tutto ciò che il lavoro autonomo **non** può eseguire: account, portali, chiavi, hosting, dashboard, hardware. Nessun task del piano dipende da queste voci per compilare o per passare i test — ma senza di esse l'app non si autentica, non si pubblica e non si vende.

Ordine: prima ciò che è urgente (segreti compromessi), poi ciò che ha tempi di attesa lunghi e non dipende da noi (accordi Apple, verifiche), poi ciò che serve al field test, poi le integrazioni, infine Android.

Convenzioni: ogni voce ha un id stabile `U<n>` citabile dal piano; `Task del piano` elenca i task (o gli epic) che la voce sblocca; `Fatto` si spunta a mano (`[ ]` → `[x]`) man mano. Il checker `test/docs/user_prereqs_test.dart` verifica che ogni riga `Prerequisito [UTENTE]` del piano abbia qui una voce corrispondente.

Coordinate ricorrenti: bundle id `com.enzocorsiero.kite`, watch `com.enzocorsiero.kite.watchkitapp`, Apple Team `25T7KR6CEZ`, progetto Supabase `xwjmljzunlhhexthtsuf` (region eu-west-1).

---

## Blocco A — Subito (sicurezza)

### U1 — Rotazione dei segreti esposti in chat il 2026-08-04

- **Dove:** dashboard Supabase → Settings → Database → *Reset database password*; Settings → API Keys → nuove chiavi `sb_publishable_…` e `sb_secret_…`, poi *disable legacy JWT keys*; https://platform.deepseek.com → API keys → revoca e ricrea `DEEPSEEK_API_KEY`.
- **Serve prima:** accesso al dashboard Supabase e a DeepSeek, password manager per conservare i nuovi valori, `.env` locale scrivibile, `tool/gen_env_app.sh` funzionante.
- **Tempo:** ~45 min, più ~15 min di rebuild e reinstallazione delle build già distribuite.
- **Sblocca:** nulla tecnicamente — ma finché non è fatta, `SUPABASE_DB_PASSWORD`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` e `DEEPSEEK_API_KEY` sono da considerare pubbliche: sono transitate in chiaro nella conversazione del piano fase 2 del 2026-08-04. Con la `service_role` in mano, chiunque legge e scrive qualunque riga ignorando RLS.
- **Dettaglio operativo:** dopo la rotazione aggiornare, nell'ordine: `.env` → `tool/gen_env_app.sh` → rebuild e redistribuzione dell'IPA Ad Hoc (le build vecchie restano con la chiave revocata e smettono di funzionare: è voluto) → secret `SUPABASE_ANON_KEY` nel workflow `supabase-keepalive.yml` → credenziali del workflow n8n → secret Supabase della Edge Function (`supabase secrets set DEEPSEEK_API_KEY=…`). Solo alla fine disabilitare le legacy JWT keys.
- **Task del piano:** E0.9
- **Fatto:** [ ]

### U2 — Abilitare il provider Apple sul progetto Supabase live

- **Dove:** dashboard Supabase → Authentication → Providers → Apple → *Enable*, campo *Authorized Client IDs* = `com.enzocorsiero.kite`.
- **Serve prima:** l'App ID `com.enzocorsiero.kite` con capability *Sign in with Apple* attiva sul Developer Portal (già a posto secondo `DEPLOY.md`).
- **Tempo:** ~20 min.
- **Sblocca:** difetto `N130`. Senza questa voce il login Apple fallisce sul dispositivo reale con `Unsupported provider: provider is not enabled`, e con esso cadono feed, publish, leaderboard, profilo: `supabase/config.toml` è solo la configurazione dello stack locale e non tocca il progetto live. Scenario di field test **F9**.
- **Task del piano:** E1.7, E9
- **Fatto:** [ ]

---

## Blocco B — Da avviare entro la prima settimana (tempi di attesa non nostri)

### U3 — Accordo Paid Applications in App Store Connect (dati bancari e fiscali)

- **Dove:** https://appstoreconnect.apple.com → Business → Agreements, Tax and Banking.
- **Serve prima:** partita IVA o codice fiscale, IBAN, modulistica fiscale USA (W-8BEN) compilata.
- **Tempo:** ~1 h di compilazione, poi **da 1 a 10 giorni lavorativi** di verifica Apple.
- **Sblocca:** la creazione dei prodotti in-app (U9): finché l'accordo non è *Active*, App Store Connect non permette di creare abbonamenti, e senza prodotti la fase 3 premium (E10) non è nemmeno testabile in sandbox. È la voce con il lead time più lungo dell'intero elenco: va avviata per prima anche se il paywall arriverà per ultimo.
- **Task del piano:** E10
- **Fatto:** [ ]

### U4 — Record dell'app in App Store Connect

- **Dove:** App Store Connect → Apps → **+** → New App: piattaforma iOS, bundle id `com.enzocorsiero.kite`, SKU `kite-ios`, lingua principale Italiano.
- **Serve prima:** l'App ID registrato sul Developer Portal e un nome app disponibile (verificarne la disponibilità prima: il nome viene riservato alla creazione).
- **Tempo:** ~30 min.
- **Sblocca:** upload TestFlight, App Privacy nutrition labels, prodotti in-app, metadata di E11. Scenario **F14**.
- **Task del piano:** E11
- **Fatto:** [ ]

### U5 — Hosting pubblico di privacy policy, termini e pagina di supporto

- **Dove:** GitHub Pages sul repo (branch `gh-pages` o cartella `docs/` di un repo pubblico dedicato) oppure dominio proprio. Tre URL stabili: `/privacy`, `/terms`, `/support`.
- **Serve prima:** i testi prodotti da E9 in `docs/legal/` (privacy in IT+EN che dichiari: posizione e traccia GPS, workout HealthKit, avatar, Sign in with Apple, Supabase eu-west-1, Open-Meteo, DeepSeek con opt-in esplicito, retention e cancellazione).
- **Tempo:** ~1 h.
- **Sblocca:** `C2` e `A76`. I tre URL sono campi **obbligatori** in App Store Connect e devono essere raggiungibili al momento della submission; gli stessi URL diventano costanti in app (riga "Privacy e termini" del profilo, link nel paywall richiesti da `N128`).
- **Task del piano:** E9, E11
- **Fatto:** [ ]

### U6 — Icona definitiva 1024×1024

- **Dove:** file consegnato in `design/icon-1024.png` (sorgente vettoriale in `design/icon.svg`), disegnata o commissionata.
- **Serve prima:** la kite mark della `docs/design/ui-spec.md` §04 come riferimento; nessun testo, nessun canale alpha, angoli non arrotondati a mano.
- **Tempo:** da 30 min (adattamento del mark esistente) a qualche giorno se commissionata.
- **Sblocca:** `N33` e `N212`. L'icona placeholder di Flutter è un rifiuto automatico in App Review (guideline 2.3.8) e rende inutilizzabile anche l'installazione OTA dell'IPA Store (riquadro vuoto). Da questo file E11 genera appiconset iOS, AppIcon watchOS e mipmap Android.
- **Task del piano:** E11, E12
- **Fatto:** [ ]

---

## Blocco C — Field test (hardware e distribuzione)

### U7 — Registrare i due device sul Developer Portal e creare i profili Ad Hoc

- **Dove:** https://developer.apple.com/account/resources/devices/list per gli UDID, poi .../profiles/list per i due profili Ad Hoc (`com.enzocorsiero.kite` e `com.enzocorsiero.kite.watchkitapp`), **entrambi con iPhone e Apple Watch selezionati**.
- **Serve prima:** Apple Watch Ultra abbinato all'iPhone e iPhone collegato al Mac; UDID letti da Xcode → Window → Devices and Simulators (il watch è un device a sé); certificato `Apple Distribution: enzo corsiero (25T7KR6CEZ)` nel keychain. Poi scrivere i **nomi** dei profili in `ios/ExportOptions-AdHoc.plist` (procedura in `DEPLOY.md`).
- **Tempo:** ~30 min la prima volta; ogni device aggiunto in seguito impone di rigenerare e riscaricare **entrambi** i profili.
- **Sblocca:** l'intero field test. Se il watch non è nel profilo, l'app si installa sul telefono e sul quadrante non compare, senza alcun errore.
- **Task del piano:** E13.2, E13.3, E13.4
- **Fatto:** [ ]

### U8 — Creare l'app sull'IPA Store e annotare l'`--app-id`

- **Dove:** https://n8n.srv1478214.hstgr.cloud/apps/admin (credenziali in `~/Projects/Personal/ipa-store/credentials/.env`, mai nel repo). Caricare un'icona PNG 512×512 (vedi U6).
- **Serve prima:** U6 per l'icona, U7 per i profili.
- **Tempo:** ~15 min.
- **Sblocca:** `./scripts/deploy_adhoc.sh --app-id <N>`, cioè la distribuzione OTA con cui si installano le build da provare in acqua senza cavo.
- **Task del piano:** E13.2, E13.3
- **Fatto:** [ ]

### U9 — Sessione di riferimento per il golden dataset

- **Dove:** in acqua, spot con vento stabile (12–20 kt), sessione di almeno 45 minuti con salti volontari di altezza dichiarata.
- **Serve prima:** protocollo e formato in `docs/notes/golden-dataset.md` (E13.4); un secondo riferimento indipendente per l'altezza dei salti (secondo orologio/dispositivo che misura i salti, oppure ripresa video da riva con un riferimento di scala noto); watch carico ≥90%.
- **Tempo:** ~2 h fra sessione, scarico dei file e compilazione del manifest.
- **Sblocca:** la calibrazione di E2 — `N221` (oggi la UI dichiara "100 Hz", "±0.2 m" e "validated against WOO 3.0 over 240 jumps": tutte affermazioni senza alcuna misura dietro), `N227`, `N228`, `N229`, `N315`. Finché non esiste, la tolleranza mostrata in app resta il testo onesto "stima non ancora calibrata".
- **Task del piano:** E13.4, E2
- **Fatto:** [ ]

### U10 — Video demo e note per la review Apple

- **Dove:** registrazione schermo dell'iPhone + ripresa del polso durante una sessione reale; testo delle review notes in `docs/store/review-notes.md` (E11).
- **Serve prima:** field test superato (F1 e F10 in particolare), account Apple di test funzionante.
- **Tempo:** ~1 h.
- **Sblocca:** `N136`. Il tracking esiste **solo** via Apple Watch: senza video e senza spiegazione, il revisore Apple apre l'app su un iPhone senza orologio abbinato, non vede alcuna sessione e rifiuta per "funzionalità incompleta".
- **Task del piano:** E11
- **Fatto:** [ ]

---

## Blocco D — Integrazioni, chiavi e dashboard

### U11 — Chiave Sign in with Apple (.p8) per la revoca dei token

- **Dove:** https://developer.apple.com/account/resources/authkeys/list → **+** → *Sign in with Apple* → scaricare il `.p8` (scaricabile **una volta sola**), annotare Key ID e Team ID; poi `supabase secrets set APPLE_SIWA_KEY_ID=… APPLE_SIWA_TEAM_ID=… APPLE_SIWA_PRIVATE_KEY="$(cat AuthKey_<KeyID>.p8)"`.
- **Serve prima:** U2 (provider Apple attivo); accesso CLI Supabase autenticato (U14).
- **Tempo:** ~20 min.
- **Sblocca:** `N93`, `N140`, `N237`: Apple **richiede** che l'app che usa Sign in with Apple revochi il token quando l'utente cancella l'account (`https://appleid.apple.com/auth/revoke`, firmato con questa chiave). Senza, la Edge Function `delete_account` non è conforme e la 5.1.1(v) resta violata. Scenario **F13**.
- **Task del piano:** E9
- **Fatto:** [ ]

### U12 — Prodotti in-app (abbonamenti auto-rinnovabili)

- **Dove:** App Store Connect → l'app → Monetization → Subscriptions → un solo gruppo `Kite Pro`, due prodotti:
  - `com.enzocorsiero.kite.pro.monthly` — 1 mese — 4,99 €
  - `com.enzocorsiero.kite.pro.yearly` — 1 anno — 34,99 €
  Nessuna offerta introduttiva: il copy del paywall non promette trial.
- **Serve prima:** U3 *Active* e U4; nome visualizzato e descrizione per ciascun prodotto, screenshot di review del paywall.
- **Tempo:** ~45 min.
- **Sblocca:** E10. I due identificatori sono gli stessi che `in_app_purchase` interroga: qualsiasi differenza produce un paywall vuoto (`ProductDetailsResponse.notFoundIDs`).
- **Task del piano:** E10
- **Fatto:** [ ]

### U13 — Sandbox tester Apple ID e chiave App Store Server API

- **Dove:** App Store Connect → Users and Access → Sandbox → Testers (creare un Apple ID dedicato, mai quello personale); Users and Access → Integrations → In-App Purchase → generare la chiave `.p8`, annotare Issuer ID e Key ID; caricarli come secret Supabase (`ASC_ISSUER_ID`, `ASC_KEY_ID`, `ASC_PRIVATE_KEY`).
- **Serve prima:** U12.
- **Tempo:** ~30 min.
- **Sblocca:** la verifica server-side delle transazioni (nessun RevenueCat: la validazione è nostra) e lo scenario **F14** (acquisto sandbox). Sul device: Impostazioni → App Store → Sandbox Account.
- **Task del piano:** E10
- **Fatto:** [ ]

### U14 — Supabase CLI autenticata e deploy delle Edge Function

- **Dove:** terminale sul Mac: `supabase login`, poi `supabase functions deploy weather --project-ref xwjmljzunlhhexthtsuf` (e più avanti `delete_account`, `coach`, `verify_purchase`).
- **Serve prima:** `.env` con `SUPABASE_PROJECT_REF` e `SUPABASE_DB_PASSWORD` aggiornati dopo U1.
- **Tempo:** ~10 min per deploy.
- **Sblocca:** E1.8 (nuovo payload meteo con fuso dello spot: senza deploy il client resta sul comportamento vecchio, degrada ma non si rompe), E9 e E10 per le function nuove. Le migration si applicano dallo stesso ambiente con `tool/db.sh push`.
- **Task del piano:** E1.8, E1.16, E8, E9, E10
- **Fatto:** [ ]

### U15 — Secret e variabili GitHub per il backup del database

- **Dove:** GitHub → Settings → Secrets and variables → Actions. Secret: `SUPABASE_DB_PASSWORD`, `SUPABASE_ACCESS_TOKEN` (da https://supabase.com/dashboard/account/tokens), `BACKUP_PASSPHRASE` (frase lunga, conservata nel password manager). Variabili: `SUPABASE_PROJECT_REF=xwjmljzunlhhexthtsuf`, `DB_BACKUP_ENABLED=true`.
- **Serve prima:** U1 (usare i valori **ruotati**, non quelli vecchi).
- **Tempo:** ~15 min.
- **Sblocca:** il workflow settimanale di backup. Senza `DB_BACKUP_ENABLED` il job resta saltato e verde: il piano compila e i test passano lo stesso, ma non esiste alcuna copia del database.
- **Task del piano:** E0.3
- **Fatto:** [ ]

### U16 — Required status check sul branch `develop`

- **Dove:** GitHub → Settings → Branches → *Add branch protection rule* per `develop`: richiedere `CI / flutter`, `CI / swift`, `CI / deno`.
- **Serve prima:** il primo push del branch con i workflow di E0.5 (i check compaiono nell'elenco solo dopo essere girati almeno una volta).
- **Tempo:** ~10 min.
- **Sblocca:** è ciò che trasforma la CI da informativa a cancello. Facoltativo per compilare.
- **Task del piano:** E0.5
- **Fatto:** [ ]

### U17 — Progetto Sentry e DSN

- **Dove:** https://sentry.io → nuovo progetto Flutter (free tier) → copiare il DSN in `.env` come `SENTRY_DSN=…`, poi `tool/gen_env_app.sh`.
- **Serve prima:** nulla. Facoltativo, per gli stack simbolicati nativi: `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, `SENTRY_PROJECT` in `.env` e `brew install getsentry/tools/sentry-cli`.
- **Tempo:** ~20 min.
- **Sblocca:** E0.8. Senza DSN il codice compila e i test passano: Sentry resta disattivato e i crash del field test si perdono. È l'unico modo per sapere perché l'app è morta in acqua.
- **Task del piano:** E0.8
- **Fatto:** [ ]

### U18 — Keep-alive Supabase fuori da GitHub Actions

- **Dove:** https://n8n.srv1478214.hstgr.cloud → importare `docs/ops/n8n-supabase-keepalive.json`, attivarlo, impostare un Error Workflow con notifica via mail. In alternativa rendere privato il repo GitHub (nei repo privati i workflow schedulati non vengono disabilitati dopo 60 giorni di inattività).
- **Serve prima:** U1 (la chiave anon nuova) e il push del branch; poi `gh workflow run supabase-keepalive.yml` per verificare che il run sia verde.
- **Tempo:** ~30 min.
- **Sblocca:** il progetto Supabase free tier viene messo in pausa dopo 7 giorni senza attività: al risveglio l'app appare semplicemente rotta a chiunque la stia usando.
- **Task del piano:** E0.9
- **Fatto:** [ ]

### U19 — Validazione dell'archive prima del primo upload TestFlight

- **Dove:** Transporter.app oppure `xcrun altool --validate-app -f build/ios/ipa/Kite.ipa -t ios --apiKey … --apiIssuer …`.
- **Serve prima:** U4 (record dell'app) e il target di export App Store di E11.
- **Tempo:** ~20 min.
- **Sblocca:** intercetta prima dell'upload gli errori che App Store Connect segnala solo via mail ore dopo (entitlement mancanti, `ITSAppUsesNonExemptEncryption` assente, icona non conforme, versione watch disallineata).
- **Task del piano:** E3.13, E11
- **Fatto:** [ ]

### U20 — Chiave APNs per gli alert vento

- **Dove:** https://developer.apple.com/account/resources/authkeys/list → **+** → *Apple Push Notifications service (APNs)* → `.p8` + Key ID; capability Push Notifications sull'App ID `com.enzocorsiero.kite`; secret Supabase `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY`, `APNS_TOPIC=com.enzocorsiero.kite`.
- **Serve prima:** U11 (stesso portale, chiave diversa: non riusare la chiave SIWA).
- **Tempo:** ~20 min.
- **Sblocca:** gli alert vento di E10 (job server + push). Senza, la feature resta non attivabile e va nascosta anziché mostrata inerte.
- **Task del piano:** E10
- **Fatto:** [ ]

### U21 — Credito e quota della chiave DeepSeek

- **Dove:** https://platform.deepseek.com → Billing: verificare credito residuo e impostare un limite di spesa.
- **Serve prima:** U1 (la chiave nuova dopo la rotazione).
- **Tempo:** ~10 min.
- **Sblocca:** la Edge Function `coach` di E10. A credito esaurito la function risponde 402 e il Coach deve mostrare un errore onesto con retry, mai un insight inventato.
- **Task del piano:** E10
- **Fatto:** [ ]

### U22 — App Privacy nutrition labels e dichiarazione crittografia

- **Dove:** App Store Connect → l'app → App Privacy: dichiarare posizione precisa (uso app), dati salute (workout), identificativo utente, contenuti generati; nessun tracking pubblicitario. Nella scheda della build: `ITSAppUsesNonExemptEncryption = NO` (già in Info.plist da E9).
- **Serve prima:** U4 e la privacy policy di U5 pubblicata (le due devono coincidere: una discrepanza è motivo di rifiuto).
- **Tempo:** ~40 min.
- **Sblocca:** la submission. Da ricompilare a ogni cambio di dati raccolti (l'opt-in DeepSeek di E10 aggiunge una voce).
- **Task del piano:** E9, E11
- **Fatto:** [ ]

---

## Blocco E — Android (dopo iOS)

### U23 — Keystore di release Android e account Play Console

- **Dove:** `keytool -genkey -v -keystore ~/keys/kite-release.jks -keyalg RSA -keysize 4096 -validity 10000 -alias kite` (password nel password manager, file **mai** nel repo, percorso in `android/key.properties` ignorato da git); account su https://play.google.com/console (25 $ una tantum, verifica identità obbligatoria).
- **Serve prima:** nulla per il keystore; per Play Console un documento d'identità e, per gli account personali, un periodo di test chiuso con 12 tester prima della pubblicazione.
- **Tempo:** ~20 min il keystore; da 2 giorni a qualche settimana la verifica identità Play.
- **Sblocca:** E12. Perdere il keystore significa non poter più aggiornare l'app pubblicata: va salvato in due posti distinti.
- **Task del piano:** E12
- **Fatto:** [ ]
````

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/docs/user_prereqs_test.dart
flutter analyze
```

Atteso: `All tests passed!` (7 test) e `No issues found!`. Se il quinto test fallisce con `il prerequisito di E<n>.<m> non ha voce`, significa che un epic ha aggiunto un `Prerequisito [UTENTE]` dopo la scrittura di questo documento: aggiungere la voce `U24`, `U25`, … in coda al blocco pertinente con tutti e sei i campi (è la manutenzione prevista, non un'eccezione).

- [ ] **Step 5: Commit**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
git add docs/notes/prerequisiti-utente.md test/docs/user_prereqs_test.dart
git commit -m "$(cat <<'EOF'
docs(prereq): elenco delle azioni utente (portali, chiavi, hosting) + checker di copertura sul piano

23 voci U1-U23 con dove si fa, cosa serve prima, quanto tempo e cosa sblocca:
rotazione dei segreti esposti in chat il 2026-08-04, provider Apple sul
progetto live, accordi e record App Store Connect, hosting dei testi legali,
profili Ad Hoc per il field test, chiavi SIWA/APNs/App Store Server API,
prodotti IAP, keystore Android. Il checker verifica che ogni riga
"Prerequisito [UTENTE]" del piano abbia una voce e che i task citati esistano.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E13.2: Protocollo di field test — scenari watch F1-F8 + checker della struttura

**Chiude:** — (nessun uid: epic di documentazione; è la verifica sul campo di `A5`, `A6`, `A29`, `A30`, `A32`, `A87`, `N36`, `N151`, `N152`, `N154`, `N155`, `N156`, `N157`, `N167`, `N168`, `N169`, `N177`, `N230`, `N231`, `N232`, `N268`, `N317`, che nessun test automatico può falsificare: servono acqua, salti veri e un orologio scarico)
**Files:**
- Create: `docs/notes/field-test-protocol.md`
- Test: `test/docs/field_test_protocol_test.dart`
**Interfaces:**
- Consumes: `docs/notes/2026-09-05-release-audit.md` (il checker verifica che ogni uid citato in `Copre` abbia l'ancora `#### <uid> ·` nell'audit); `docs/notes/prerequisiti-utente.md` di E13.1 per gli id `U7`/`U8`/`U9`.
- Produces: gli id stabili `F1…F8`; la struttura di scenario (`- **Copre:**`, `- **Richiede:**`, `- **Durata:**`, `**Precondizioni**`, `**Passi**`, `**Esito atteso**`, `**Da registrare**`) su cui E13.3 aggiunge `F9…F14`; la sezione `## Come registrare gli esiti` con il modulo `### FR — modulo di rapporto`; la costante `kExpectedScenarios` del checker, che E13.3 porta da 8 a 14.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `test/docs/field_test_protocol_test.dart`:

```dart
// Checker strutturale del protocollo di field test (E13.2, esteso da E13.3).
// Non verifica che il field test sia stato eseguito — verifica che il
// documento sia eseguibile: ogni scenario ha precondizioni, passi, esito
// atteso e cosa registrare, e ogni difetto citato esiste davvero nell'audit.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kProtocolDoc = 'docs/notes/field-test-protocol.md';
const String kAuditDoc = 'docs/notes/2026-09-05-release-audit.md';

/// Scenari attesi: F1..F8 con E13.2, F1..F14 con E13.3.
const int kExpectedScenarios = 8;

const List<String> kRequiredFields = <String>['Copre', 'Richiede', 'Durata'];
const List<String> kRequiredSections = <String>[
  'Precondizioni',
  'Passi',
  'Esito atteso',
  'Da registrare',
];

class Scenario {
  Scenario(this.id, this.title);

  final int id;
  final String title;
  final Map<String, String> fields = <String, String>{};
  final List<String> body = <String>[];

  /// Righe della sezione `**<name>**` fino al marcatore successivo.
  List<String> section(String name) {
    final List<String> out = <String>[];
    bool inside = false;
    for (final String line in body) {
      final bool isMarker = RegExp(r'^\*\*[^*]+\*\*$').hasMatch(line.trim());
      if (isMarker) {
        inside = line.trim() == '**$name**';
        continue;
      }
      if (inside && line.trim().isNotEmpty) out.add(line.trim());
    }
    return out;
  }
}

List<Scenario> parseScenarios(List<String> lines) {
  final List<Scenario> scenarios = <Scenario>[];
  final RegExp head = RegExp(r'^### F(\d+) — (.+)$');
  final RegExp field = RegExp(r'^- \*\*([^*:]+):\*\*\s*(.*)$');
  final RegExp otherHead = RegExp(r'^#{2,3} ');
  Scenario? current;
  for (final String line in lines) {
    final RegExpMatch? h = head.firstMatch(line);
    if (h != null) {
      current = Scenario(int.parse(h.group(1)!), h.group(2)!.trim());
      scenarios.add(current);
      continue;
    }
    if (otherHead.hasMatch(line)) {
      current = null;
      continue;
    }
    if (current == null) continue;
    final RegExpMatch? f = field.firstMatch(line);
    if (f != null) {
      current.fields[f.group(1)!.trim()] = f.group(2)!.trim();
    }
    current.body.add(line);
  }
  return scenarios;
}

Set<String> auditUids(String audit) => RegExp(r'^#### (\S+) ·', multiLine: true)
    .allMatches(audit)
    .map((RegExpMatch m) => m.group(1)!)
    .toSet();

void main() {
  final File doc = File(kProtocolDoc);
  final File audit = File(kAuditDoc);

  test('il protocollo esiste', () {
    expect(doc.existsSync(), isTrue, reason: 'manca $kProtocolDoc (E13.2)');
  });

  test('scenari numerati F1..Fn senza buchi', () {
    final List<Scenario> scenarios = parseScenarios(doc.readAsLinesSync());
    expect(scenarios.length, kExpectedScenarios);
    expect(
      scenarios.map((Scenario s) => s.id).toList(),
      List<int>.generate(kExpectedScenarios, (int i) => i + 1),
    );
    for (final Scenario s in scenarios) {
      expect(s.title, isNotEmpty, reason: 'F${s.id} senza titolo');
    }
  });

  test('ogni scenario ha Copre / Richiede / Durata', () {
    for (final Scenario s in parseScenarios(doc.readAsLinesSync())) {
      for (final String field in kRequiredFields) {
        expect(
          s.fields[field],
          isNotNull,
          reason: 'F${s.id} "${s.title}": manca **$field:**',
        );
        expect(s.fields[field], isNotEmpty, reason: 'F${s.id}: **$field:** vuoto');
      }
    }
  });

  test('ogni scenario ha precondizioni, passi, esito atteso e cosa registrare', () {
    for (final Scenario s in parseScenarios(doc.readAsLinesSync())) {
      for (final String name in kRequiredSections) {
        expect(
          s.section(name),
          isNotEmpty,
          reason: 'F${s.id} "${s.title}": sezione **$name** assente o vuota',
        );
      }
      final List<String> steps = s.section('Passi');
      expect(
        steps.where((String l) => RegExp(r'^\d+\. ').hasMatch(l)).length,
        greaterThanOrEqualTo(3),
        reason: 'F${s.id}: i passi devono essere una lista numerata di almeno 3 voci',
      );
      for (final String name in <String>['Esito atteso', 'Da registrare']) {
        expect(
          s.section(name).where((String l) => l.startsWith('- ')).length,
          greaterThanOrEqualTo(2),
          reason: 'F${s.id}: **$name** deve elencare almeno 2 voci',
        );
      }
    }
  });

  test('ogni uid citato in Copre esiste nell audit', () {
    final Set<String> known = auditUids(audit.readAsStringSync());
    expect(known, isNotEmpty, reason: 'nessun uid trovato in $kAuditDoc');
    for (final Scenario s in parseScenarios(doc.readAsLinesSync())) {
      for (final RegExpMatch m
          in RegExp(r'[ANC]\d+').allMatches(s.fields['Copre'] ?? '')) {
        expect(
          known.contains(m.group(0)),
          isTrue,
          reason: 'F${s.id} cita ${m.group(0)}, assente da $kAuditDoc',
        );
      }
    }
  });

  test('preparazione comune e modulo di rapporto presenti', () {
    final String body = doc.readAsStringSync();
    expect(body.contains('## Preparazione comune'), isTrue);
    expect(body.contains('## Come registrare gli esiti'), isTrue);
    expect(body.contains('### FR — modulo di rapporto'), isTrue);
    for (final String bad in <String>['TBD', 'TODO', 'da definire']) {
      expect(body.contains(bad), isFalse, reason: 'placeholder "$bad" in $kProtocolDoc');
    }
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/docs/field_test_protocol_test.dart
```

Atteso: sei test rossi, il primo con

```
Expected: <true>
  Actual: <false>
manca docs/notes/field-test-protocol.md (E13.2)
```

- [ ] **Step 3: Implementazione minima**

Crea `docs/notes/field-test-protocol.md` con questo contenuto (gli scenari F9-F14 li aggiunge E13.3):

````markdown
# Protocollo di field test — Apple Watch Ultra + iPhone

Quattordici scenari eseguibili dal founder con il proprio Apple Watch Ultra e il proprio iPhone. Sono i difetti che nessun test automatico può falsificare: perdita di GPS sott'acqua, orologio che si riavvia a metà sessione, telefono fuori portata, batteria su cinque ore, altezza di un salto vero. Ogni scenario dice cosa deve essere già stato fatto (`Richiede`), cosa si guarda, cosa si annota.

Regola d'oro: **si annota anche quando va bene**. Un "OK" senza numeri non è un esito, è un'impressione. Il modulo in fondo (`FR`) è il formato in cui si registrano gli esiti; una copia compilata per uscita va in `docs/notes/field-test-runs/<AAAA-MM-GG>.md`.

Convenzioni: `F<n>` è l'id stabile dello scenario, citabile dal piano e dai commit; `U<n>` rimanda a `docs/notes/prerequisiti-utente.md`; gli uid `A<n>`/`N<n>`/`C<n>` rimandano a `docs/notes/2026-09-05-release-audit.md`.

## Preparazione comune

Da fare **una volta per uscita**, prima di entrare in acqua:

1. **Build tracciabile.** `./scripts/deploy_adhoc.sh --app-id <N>` (richiede U7 e U8) e installazione OTA su iPhone e polso. Annotare la versione e il build number mostrati nel footer del profilo: senza, un esito non è riconducibile a una revisione del codice.
2. **Disinstallare ogni build di debug precedente** dall'iPhone. Il seed di sviluppo (`N177`) vive nello stesso database `kite` della build di distribuzione: se resta, quattro sessioni finte (Lo Stagnone, PB 8,42 m, Punta San Teodoro) compaiono nello storico e possono finire pubblicate nel feed.
3. **Carica**: watch ≥90%, iPhone ≥80%. Modalità Risparmio energetico **disattivata** su entrambi (altrimenti F7 misura il risparmio energetico, non il campionamento adattivo).
4. **Permessi**: alla prima sessione dopo l'installazione, accettare Posizione ("Durante l'uso") e Salute sul watch. Chi vuole verificare il diniego dei permessi lo fa in una sessione dedicata, mai in quella di misura.
5. **Ora e fuso**: entrambi i dispositivi su ora automatica. Annotare l'ora d'inizio dell'uscita a orologio (serve per incrociare i timestamp).
6. **Sentry attivo** (U17): se un crash arriva, l'evento vale più di qualunque descrizione a memoria.

Materiale: telefono in sacchetto stagno o in auto a distanza nota, un secondo dispositivo per gli scenari a due device (F11), blocco note impermeabile o memo vocale per annotare in spiaggia.

---

## Scenari — registrazione al polso

### F1 — Sessione kite completa, dal polso al feed

- **Copre:** A5, A30, N232, N231, N268, N167, N177
- **Richiede:** E3 completo (registrazione watch), E1 (sync), E4 (metadati sessione). Prerequisiti utente U7, U8.
- **Durata:** una sessione reale di 45-90 minuti.

**Precondizioni**

- Preparazione comune eseguita; nessuna sessione in sospeso nell'outbox del watch (l'app al polso si apre su `idle`, non su un riepilogo).
- iPhone acceso, in borsa a riva, app **chiusa** (non in background).

**Passi**

1. Al polso: aprire Kite, scegliere **Kite**, avviare. Annotare l'ora esatta di avvio.
2. Attendere il fix GPS prima di entrare in acqua (l'indicatore di segnale deve essere pieno) e restare fermi 30 secondi in spiaggia: serve una baseline con l'orologio già acceso.
3. Navigare normalmente, con almeno 5 salti volontari e almeno 3 virate/strambate per bordo.
4. Uscire dall'acqua, premere **Stop** e confermare; controllare il riepilogo al polso (durata, distanza, salti, altezza massima) e annotarlo *prima* di guardare il telefono.
5. Aprire l'app sull'iPhone. Attendere l'ingest.
6. Aprire la sessione, compilare note/feeling/gear, pubblicarla con visibilità **Pubblica**.
7. Aprire la tab Feed e verificare che la sessione ci sia, con la traccia reale (non un tracciato decorativo).

**Esito atteso**

- Il riepilogo al polso e il dettaglio sull'iPhone coincidono su durata, distanza, numero di salti e altezza massima (scarti ammessi solo per gli arrotondamenti mostrati).
- La traccia sul telefono inizia dove è iniziata la sessione, non a coordinate (0,0) né in un punto visitato prima dell'avvio (`A5`).
- Il numero di salti sul telefono non è mai **inferiore** a quello del polso: il refiner corregge le altezze, non elimina salti.
- Nessuna sessione fantasma nello storico, nessuna delle quattro sessioni di seed (`N177`).
- Premendo **Stop** l'app al polso resta reattiva: la codifica del payload non blocca la UI (`N268`).

**Da registrare**

- Ora di avvio e di stop, durata, distanza, salti, altezza massima: come letti al polso **e** come letti sull'iPhone.
- Secondi trascorsi fra lo Stop al polso e la comparsa della sessione sull'iPhone.
- Primo punto della traccia sulla mappa: corrisponde al punto di partenza reale? sì/no.
- Screenshot del riepilogo watch e del dettaglio sessione.

---

### F2 — Sessione wing/foil completa

- **Copre:** N172, N87, N236
- **Richiede:** E3 (sport persistito), E2 (rilevamento foil), E5 (nessun "FOIL" sulle sessioni kite).
- **Durata:** una sessione reale di 45-90 minuti.

**Precondizioni**

- F1 già eseguito almeno una volta con esito noto (serve un termine di paragone sullo stesso spot).
- Attrezzatura foil registrata nel quiver, così la sessione può essere collegata alla tavola giusta.

**Passi**

1. Al polso: aprire Kite e verificare che lo sport proposto sia quello dell'ultima sessione (persistenza, `N172`); selezionare **Wing**.
2. Uscire e navigare con almeno 10 minuti continuativi in volo sul foil e almeno 2 minuti di pompaggio/dislocamento.
3. Fermarsi in acqua per 3-4 minuti senza scendere dalla tavola (verifica che il tempo fermo non venga contato come tempo in volo).
4. Rientrare, fermare la sessione, annotare il riepilogo al polso.
5. Sull'iPhone: aprire il dettaglio, collegare l'attrezzatura, controllare il tempo in foil e il confronto con la durata totale.

**Esito atteso**

- Il tempo in foil è plausibile rispetto al vissuto (scarto entro il 15% dalla stima a memoria) e **non** coincide con la durata totale.
- La sessione è etichettata Wing ovunque: home, storico, dettaglio, feed.
- L'altezza dei salti, se mostrata, è preceduta da `≈` (`N236`): è una stima, non una misura certificata.
- Nessun toggle o etichetta "FOIL" compare sulla sessione kite di F1 (`N87`).

**Da registrare**

- Tempo in foil dichiarato dall'app e tempo in foil percepito.
- Sport mostrato in ciascuna delle quattro schermate.
- Screenshot del dettaglio sessione.

---

### F3 — Stop con iPhone irraggiungibile

- **Copre:** A32, A87, N160, N161, N166
- **Richiede:** E3.10 e E3.11 (outbox watch, quarantena inbox, ack senza race).
- **Durata:** 30 minuti di sessione + 10 minuti di verifica.

**Precondizioni**

- iPhone **spento** (non solo lontano: spento) oppure lasciato a casa, fuori dalla portata Bluetooth e da qualunque Wi-Fi condiviso.
- Watch senza connessione cellulare attiva verso l'iPhone.

**Passi**

1. Avviare e completare al polso una sessione di almeno 20 minuti con qualche salto, poi fermarla.
2. Verificare al polso lo stato del trasferimento: deve dichiarare esplicitamente che la sessione è in attesa dell'iPhone, non "inviata" (`N166`).
3. Restare 10 minuti con l'iPhone ancora spento; avviare e completare una **seconda** sessione breve (5 minuti).
4. Accendere l'iPhone senza aprire Kite; attendere 2 minuti.
5. Aprire Kite sull'iPhone.

**Esito atteso**

- Entrambe le sessioni arrivano, nell'ordine in cui sono state registrate, e nessuna delle due va persa (`A32`: la vecchia inbox teneva solo l'ultimo file per avvio).
- Nessun duplicato nello storico dopo la seconda apertura dell'app: l'ack è idempotente (`A87`).
- Al polso l'outbox torna vuota solo **dopo** che le sessioni compaiono sull'iPhone, mai prima.
- Nessuna ritrasmissione integrale di tutto lo storico a ogni riconnessione (`N161`).

**Da registrare**

- Stato mostrato al polso dopo lo stop e dopo la riconnessione (testo esatto).
- Quante sessioni sono arrivate e in quanto tempo dall'apertura dell'app.
- Numero di righe nello storico prima e dopo (per il controllo duplicati).

---

### F4 — Reboot del watch a metà sessione

- **Copre:** N151, N169, A29, N230
- **Richiede:** E3.2 (recovery HKWorkoutSession) e E3.4 (sweep di recovery che non tocca la sessione viva).
- **Durata:** 40 minuti.

**Precondizioni**

- iPhone a riva, raggiungibile.
- Sessione in corso da almeno 15 minuti, con almeno 2 salti già fatti (servono dati da recuperare).

**Passi**

1. Avviare una sessione kite e navigare 15 minuti.
2. Uscire un attimo, tenere premuti insieme corona e tasto laterale finché il watch non si riavvia (spegnimento forzato).
3. Ad avvio completato, riaprire Kite e osservare cosa propone.
4. Se l'app propone di riprendere: riprendere e navigare altri 10 minuti, poi fermare normalmente.
5. Se l'app **non** propone di riprendere: fermare, poi verificare sull'iPhone quante sessioni sono arrivate.
6. Avviare subito una sessione nuova di 5 minuti (verifica del restart rapido, `N169`).

**Esito atteso**

- I dati registrati prima del reboot non vanno persi: arrivano sull'iPhone come sessione completa o come sessione parziale dichiarata tale — mai come sessione dalla durata giusta e traccia vuota.
- Nessuna sessione viene troncata o cancellata dalla sweep di recovery mentre un'altra è in corso (`A29`).
- Il buffer non viene ri-appeso: nessun tratto di traccia duplicato attorno all'istante del reboot (`N230`).
- La sessione avviata subito dopo lo stop usa un workout nuovo e non eredita dati dalla precedente (`N169`).

**Da registrare**

- Ora del reboot, ora di ripresa, durata registrata prima e dopo.
- Cosa ha proposto l'app all'avvio (testo esatto o screenshot).
- Sessioni arrivate sull'iPhone: quante, con quali durate.
- Eventuale evento Sentry.

---

### F5 — Force quit dell'app iPhone prima dell'apertura

- **Copre:** N154, N155
- **Richiede:** E3.10 (handshake `ready` fra Swift e Dart, drain nel ciclo scene).
- **Durata:** 20 minuti.

**Precondizioni**

- Almeno **due** sessioni in attesa nell'outbox del watch (si ottengono con F3, oppure registrandone due con l'iPhone spento).
- App iPhone terminata con lo swipe dal selettore (force quit), non solo in background.

**Passi**

1. Con l'iPhone acceso e l'app terminata, riaccendere il Bluetooth e attendere che i file vengano consegnati (il sistema li consegna anche ad app chiusa).
2. Aprire l'app e cronometrare quanto passa prima che le sessioni compaiano.
3. Fare di nuovo force quit **senza** attendere, riaprire l'app e verificare che non manchi nulla.
4. Mettere l'app in background con il tasto Home, tornare in primo piano e verificare che non compaiano duplicati.

**Esito atteso**

- **Tutte** le sessioni in attesa vengono ingerite in un solo avvio: la vecchia implementazione drenava l'inbox prima che Dart registrasse l'handler e perdeva tutto tranne l'ultimo file (`N155`).
- Il ritorno in primo piano rilancia il drain (`N154`: con `UIScene`, `applicationDidBecomeActive` non viene mai chiamato).
- Nessun duplicato dopo il secondo avvio.

**Da registrare**

- Numero di sessioni in attesa prima e numero arrivate dopo ciascun avvio.
- Secondi dall'apertura alla comparsa.
- Se qualcosa è rimasto indietro: quale sessione e cosa dice lo stato al polso.

---

### F6 — Dropout GPS in acqua

- **Copre:** N157, N317, N307, N156
- **Richiede:** E3.3 (permessi attesi prima di registrare), E3.7 (UI live non agganciata al GPS), E3.9 (altimetro negato).
- **Durata:** 30 minuti.

**Precondizioni**

- Sessione kite avviata normalmente, con fix GPS acquisito.
- Water Lock inserito (è la condizione reale d'uso: polso in acqua, schermo bloccato).

**Passi**

1. Navigare 5 minuti normalmente, poi immergere volontariamente il polso e tenerlo sott'acqua a più riprese (bordi con il braccio in acqua, cadute).
2. Osservare al polso, quando lo schermo è visibile, se durata e cronometro continuano ad avanzare durante l'assenza di fix.
3. Provocare almeno un'interruzione lunga (≥60 secondi senza fix): braccio in acqua o corpo fra antenna e cielo.
4. Rientrare, fermare la sessione, annotare durata e distanza al polso.
5. Sull'iPhone: aprire la traccia e cercare i buchi.

**Esito atteso**

- Il cronometro e la durata **non si congelano** durante il dropout: la UI live è agganciata all'orologio, non all'arrivo dei fix (`N157`).
- La distanza non salta: i tratti senza fix non vengono chiusi con una retta che attraversa la spiaggia (plausibilità geometrica, E2).
- Se l'altimetro non è disponibile o è stato negato, l'altezza dei salti mostra `—` e non `0` (`N317`).
- Se la Posizione fosse negata, l'app lo dice e non avvia la registrazione (`N156`, `N307`) — da verificare in una sessione dedicata, revocando il permesso da Impostazioni.

**Da registrare**

- Durata dell'interruzione più lunga (a cronometro) e comportamento della UI durante quell'intervallo.
- Distanza al polso vs distanza sull'iPhone.
- Screenshot della traccia con i buchi cerchiati.
- Numero di salti persi o inventati attorno ai dropout.

---

### F7 — Autonomia su cinque ore

- **Copre:** N152, N36, N168, N164
- **Richiede:** E3.5 (auto-stop con conferma), E3.9 (campionamento adattivo).
- **Durata:** 5 ore continuative di sessione attiva.

**Precondizioni**

- Watch al 100%, Risparmio energetico disattivato, quadrante e luminosità nelle condizioni d'uso abituali.
- Non serve navigare per cinque ore: bastano una sessione avviata e il watch al polso, con almeno due tratti di attività reale (inizio e fine). Il consumo a riposo è comunque rappresentativo del campionamento.

**Passi**

1. Avviare una sessione e annotare la percentuale di batteria.
2. Annotare la percentuale a ogni ora piena (5 letture).
3. All'ora 2 restare inattivi 20 minuti: l'auto-stop deve **chiedere** conferma, non fermare da solo (`N36`, `N168`).
4. Rispondere "continua" e proseguire.
5. Alla quinta ora fermare la sessione e verificare durata e formattazione (ore, non solo minuti — `N164`).

**Esito atteso**

- Consumo ≤18%/ora in media, cioè sessione da 5 ore completabile con margine su un Watch Ultra.
- Il campionamento adattivo riduce la frequenza nei tratti fermi senza perdere l'inizio dei tratti attivi (`N152`).
- L'auto-stop propone, non decide: nessuna sessione chiusa a insaputa dell'utente.
- La durata è mostrata come `4:58` o `4 h 58 m`, mai come `298` minuti o `58:xx` (`N164`).

**Da registrare**

- Sei letture di batteria (0h, 1h, 2h, 3h, 4h, 5h) e la temperatura ambiente.
- Testo esatto della richiesta di auto-stop e istante in cui è comparsa.
- Durata finale come mostrata al polso e sull'iPhone.
- Se il watch si è spento prima delle 5 ore: a che ora e con quale percentuale residua registrata.

---

### F8 — Salti misurati contro un riferimento

- **Copre:** N228, N229, N315, N227, N221
- **Richiede:** il protocollo e il formato di `docs/notes/golden-dataset.md` (E13.4) già scritti, e un riferimento indipendente (U9).
- **Durata:** 60-90 minuti in acqua + 60 minuti di elaborazione.

**Precondizioni**

- Vento stabile 12-20 kt, acqua piatta o onda corta: servono salti ripetibili, non condizioni estreme.
- Riferimento indipendente attivo per l'intera sessione (secondo dispositivo che misura i salti, oppure ripresa video da riva con un riferimento di scala noto — dettagli in `docs/notes/golden-dataset.md`).
- Orologio sincronizzato con il riferimento: annotare l'ora al secondo su entrambi prima di partire.

**Passi**

1. Eseguire almeno 20 salti dichiarati a voce o annotati, alternando: 5 salti bassi (<1 m), 10 salti medi, 5 salti alti quanto possibile.
2. Includere volontariamente almeno 3 **atterraggi morbidi** (in acqua, senza impatto secco): sono il caso che il rilevatore chiude male (`N228`).
3. Includere almeno 2 salti lunghi, con hang time percepito oltre i 4 secondi (`N229`: oltre i 5 secondi di airtime il salto veniva scartato in silenzio).
4. Fermare la sessione e annotare subito, prima di guardare i numeri, quanti salti si crede di aver fatto.
5. Scaricare i dati come descritto in `docs/notes/golden-dataset.md` e compilare il manifest.

**Esito atteso**

- Il numero di salti rilevati è entro ±2 rispetto al conteggio del riferimento, e nessun salto lungo manca all'appello.
- Gli atterraggi morbidi producono un airtime plausibile, non un valore esteso fino al colpo di chop successivo.
- Le altezze non sono sistematicamente più basse del riferimento (`N315`): se lo sono, il bias misurato è esattamente il numero che serve a E2 per correggere la baseline.
- Nessuna schermata dell'app dichiara una tolleranza numerica non ancora calibrata (`N221`): finché il dataset non è elaborato, il testo corretto è "stima non ancora calibrata".

**Da registrare**

- Tabella salto per salto: ora, altezza del riferimento, altezza dell'app, airtime dell'app, tipo di atterraggio (secco/morbido).
- Conteggio percepito, conteggio del riferimento, conteggio dell'app.
- Condizioni: vento (kt), stato del mare, attrezzatura, peso del rider.
- File grezzi archiviati e nome del manifest prodotto.

---

## Come registrare gli esiti

Una copia del modulo per ogni uscita, in `docs/notes/field-test-runs/<AAAA-MM-GG>.md`. Gli scenari non eseguiti si lasciano vuoti, non si dichiarano OK.

### FR — modulo di rapporto

```
# Field test <AAAA-MM-GG> — <spot>

Build: <versione>+<build>  ·  commit: <sha>
Watch: Apple Watch Ultra <modello>, watchOS <versione>, batteria iniziale <n>%
iPhone: <modello>, iOS <versione>
Condizioni: vento <n> kt <direzione>, mare <stato>, aria <n> °C, acqua <n> °C

| Scenario | Esito | Note |
|---|---|---|
| F1 | ok / ko / non eseguito | |
| F2 | | |
| F3 | | |
| F4 | | |
| F5 | | |
| F6 | | |
| F7 | | |
| F8 | | |

## Numeri raccolti
<una riga per ogni voce "Da registrare" degli scenari eseguiti>

## Anomalie
<una riga per anomalia: cosa è successo, a che ora, cosa mostrava lo schermo,
se c'è un evento Sentry e con quale id>

## Difetti nuovi da aprire
<uid provvisorio, file sospetto se noto, come riprodurre>
```
````

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/docs/field_test_protocol_test.dart
flutter analyze
```

Atteso: `All tests passed!` (6 test) e `No issues found!`.

- [ ] **Step 5: Commit**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
git add docs/notes/field-test-protocol.md test/docs/field_test_protocol_test.dart
git commit -m "$(cat <<'EOF'
docs(field-test): scenari watch F1-F8 con precondizioni, passi ed esiti + checker strutturale

Sessione kite e wing complete, stop con iPhone irraggiungibile, reboot del
watch a meta' sessione, force quit dell'app iPhone, dropout GPS in acqua,
autonomia su 5 ore, salti contro un riferimento. Ogni scenario dichiara gli
uid dell'audit che verifica sul campo; il checker impone la struttura e che
quegli uid esistano davvero.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E13.3: Scenari account, backend e premium F9-F14

**Chiude:** — (nessun uid: epic di documentazione; è la verifica sul campo di `N130`, `N143`, `A12`, `N141`, `N142`, `N100`, `N93`, `N140`, `N237`, `A82`, `A18`, `A33`, `N128`, `C0`, che richiedono un progetto Supabase live, due dispositivi reali e un Apple ID sandbox)
**Files:**
- Modify: `docs/notes/field-test-protocol.md` (inserimento di F9-F14 fra la fine di F8 e la sezione `## Come registrare gli esiti`; aggiunta delle righe `F9`-`F14` alla tabella del modulo `FR`)
- Modify: `test/docs/field_test_protocol_test.dart` (`kExpectedScenarios` 8 → 14; nuovo test sulla copertura del modulo FR)
**Interfaces:**
- Consumes: la struttura di scenario e la costante `kExpectedScenarios` prodotte da E13.2; le voci `U2`, `U11`, `U12`, `U13` di E13.1.
- Produces: gli id stabili `F9…F14`, citati da E1.7 (login Apple), E9 (cancellazione account) ed E10 (acquisto sandbox) come verifica finale on-device.

- [ ] **Step 1: Scrivi il test che fallisce**

In `test/docs/field_test_protocol_test.dart` porta la costante a 14:

```dart
/// Scenari attesi: F1..F8 con E13.2, F1..F14 con E13.3.
const int kExpectedScenarios = 14;
```

e aggiungi in coda a `main()` il test sul modulo di rapporto:

```dart
  test('il modulo FR ha una riga per ogni scenario', () {
    final List<String> lines = doc.readAsLinesSync();
    final List<Scenario> scenarios = parseScenarios(lines);
    final Set<int> rows = RegExp(r'^\| F(\d+) \|')
        .allMatches(lines.join('\n'))
        .map((RegExpMatch m) => int.parse(m.group(1)!))
        .toSet();
    expect(
      rows,
      scenarios.map((Scenario s) => s.id).toSet(),
      reason: 'il modulo FR deve elencare esattamente gli scenari documentati',
    );
  });
```

Nota: `RegExp(r'^\| F(\d+) \|')` senza `multiLine` non troverebbe nulla oltre la prima riga — usa `allMatches` su una singola stringa, quindi va dichiarato multilinea. Scrivi la costante così:

```dart
    final Set<int> rows = RegExp(r'^\| F(\d+) \|', multiLine: true)
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/docs/field_test_protocol_test.dart
```

Atteso: due test rossi.

```
scenari numerati F1..Fn senza buchi
  Expected: <14>
    Actual: <8>

il modulo FR ha una riga per ogni scenario
  Expected: {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14}
    Actual: {1, 2, 3, 4, 5, 6, 7, 8}
```

- [ ] **Step 3: Implementazione minima**

In `docs/notes/field-test-protocol.md`, subito **dopo** il separatore `---` che chiude F8 e **prima** di `## Come registrare gli esiti`, inserisci:

````markdown
## Scenari — account, backend e premium

### F9 — Login Sign in with Apple end-to-end

- **Copre:** N130, N147, N146, A18
- **Richiede:** E1.7 (seam Apple, sessione nel Keychain, owner dell'onboarding) e E4.1 (logout raggiungibile). Prerequisito utente U2 (provider Apple abilitato sul progetto live).
- **Durata:** 30 minuti.

**Precondizioni**

- App installata da build di distribuzione (non da `flutter run`: il flusso Apple si comporta diversamente con l'app firmata in sviluppo su un bundle id diverso).
- Nessuna sessione attiva: se serve, prima eseguire il logout.
- Almeno una sessione registrata **prima** del login (il tracking non richiede account: spec §8).

**Passi**

1. Aprire l'app da sloggati, registrare o avere già in locale una sessione, e verificare che sia visibile nello storico senza alcun login.
2. Profilo → Accedi → Sign in with Apple; scegliere **"Nascondi la mia email"** (è il caso che rompe le assunzioni sull'indirizzo).
3. A login avvenuto, controllare che il nome mostrato sia quello scelto nell'onboarding e non un placeholder.
4. Chiudere l'app con force quit e riaprirla: la sessione deve essere ancora attiva (persistenza nel Keychain, `N147`).
5. Riavviare l'iPhone e riaprire l'app: ancora loggato.
6. Profilo → Esci: verificare che il feed, il profilo e la leaderboard tornino allo stato da sloggati e che le sessioni locali restino.
7. Rifare il login: verificare di ritrovare lo stesso account e le proprie sessioni pubblicate.

**Esito atteso**

- Il login riesce al primo tentativo: se il provider Apple non fosse abilitato sul progetto live si otterrebbe `Unsupported provider: provider is not enabled` (`N130`), che è esattamente ciò che questo scenario esiste per escludere.
- La sessione sopravvive a force quit e a riavvio del telefono.
- Il logout non cancella né pubblica nulla: le sessioni locali restano, l'outbox non pubblicata resta in attesa.
- Le preferenze di onboarding non vengono attribuite a un altro utente dopo il cambio account (`N146`).

**Da registrare**

- Esito di ogni passo, con il testo esatto di eventuali errori.
- Se l'email è nascosta: quale indirizzo relay ha assegnato Apple (serve per riconoscere l'account nel dashboard).
- Numero di sessioni locali prima del login, dopo il login e dopo il logout.

---

### F10 — Publish → feed, con traccia su Storage

- **Copre:** C0, N142, N100, N149, N150, N141
- **Richiede:** E1.4/E1.5 (pubblicazione atomica, outbox con owner), E1.16 (pull delle proprie sessioni), E4.6 (visibilità modificabile).
- **Durata:** 45 minuti.

**Precondizioni**

- F9 superato, account attivo.
- Almeno tre sessioni locali, di cui una registrata **prima** del login.

**Passi**

1. Pubblicare una sessione con visibilità **Privata**; aprire il feed da un altro account (o da sloggati) e verificare che **non** compaia (`C0`).
2. Pubblicare una seconda sessione come **Pubblica**; verificarne la comparsa nel feed e l'apertura del dettaglio con la traccia reale.
3. Mettere l'iPhone in modalità aereo, pubblicare la terza sessione, verificare che l'app dichiari lo stato "in attesa" e non un successo.
4. Riattivare la rete e verificare che la pubblicazione si completi da sola, senza riaprire nulla.
5. Cambiare la visibilità della sessione pubblica in Privata e verificare che sparisca dal feed dell'altro dispositivo.
6. Disinstallare l'app, reinstallarla dalla stessa build, rifare il login: verificare che le sessioni **pubblicate** tornino nello storico (`N141`).

**Esito atteso**

- La sessione privata non è mai visibile ad altri, né nel feed né aprendo l'URL del dettaglio.
- La pubblicazione offline non produce mai un falso successo, e si completa al ritorno della rete senza intervento.
- Nessuna sessione pubblicata a metà: o compaiono riga, metriche e traccia, o non compare nulla (`N150`).
- Dopo la reinstallazione, le sessioni non pubblicate sono perse (è atteso: sono locali) mentre le pubblicate tornano.
- Se una metrica sfora i limiti del server (per esempio un salto oltre 40 m da un glitch barometrico), l'app lo dice e mette la sessione in quarantena con un messaggio comprensibile — non ritenta all'infinito (`N100`).

**Da registrare**

- Per ciascuna delle tre pubblicazioni: esito, secondi impiegati, stato mostrato in UI.
- Cosa si vede dall'altro account per la sessione privata (screenshot).
- Elenco delle sessioni presenti prima e dopo la reinstallazione.

---

### F11 — Realtime su due dispositivi

- **Copre:** A33, N258, N121, A34
- **Richiede:** E1.11 e E1.12 (feed e post aperto, realtime senza callback su ref disposto).
- **Durata:** 30 minuti.

**Precondizioni**

- Due dispositivi con due account distinti (il secondo può essere un iPad o un secondo iPhone; per questo scenario non serve il watch).
- Una sessione pubblica di F10 aperta su entrambi, sulla stessa schermata di dettaglio.

**Passi**

1. Dal dispositivo B commentare il post; osservare il dispositivo A senza toccarlo.
2. Dal dispositivo B mettere una reazione; osservare A.
3. Su A tornare al feed **mentre** B commenta ancora (verifica che nessuna callback arrivi su uno stato già smontato, `A33`).
4. Su A bloccare l'utente B e verificare che i commenti di B spariscano dal post e dal feed (`N121`).
5. Su B pubblicare una sessione nuova mentre A è sul feed: verificare cosa succede senza pull-to-refresh e dopo il pull-to-refresh.

**Esito atteso**

- Commenti e reazioni compaiono su A entro pochi secondi, senza refresh manuale.
- I contatori (commenti, reazioni) sul feed e sul dettaglio restano allineati fra loro (`A34`).
- Uscire dalla schermata durante un aggiornamento non provoca crash né errori: prima della correzione una callback realtime poteva arrivare su un `ref` già disposto.
- Dopo il blocco, i contenuti di B spariscono da entrambe le schermate senza riaprire l'app.

**Da registrare**

- Latenza percepita di ogni aggiornamento (secondi).
- Contatori prima/dopo su entrambi i dispositivi.
- Eventuali crash o eventi Sentry, con l'azione che li ha preceduti.

---

### F12 — Token scaduto e 401 reale

- **Copre:** N143, A12, A44, A8
- **Richiede:** E1.4 (classificazione degli errori: offline ≠ token invalido) ed E1.5 (ripresa dopo 401, dead-letter dell'outbox).
- **Durata:** 40 minuti, con un'attesa lunga.

**Precondizioni**

- Account attivo su un dispositivo, almeno una sessione **non** ancora pubblicata in coda.
- Accesso al dashboard Supabase per revocare le sessioni dell'utente.

**Passi**

1. Mettere l'iPhone in modalità aereo e provare a pubblicare: l'errore deve parlare di rete, non di autenticazione (`N143`: un `AuthRetryableFetchException` da assenza di rete veniva scambiato per 401 e metteva in pausa il worker per sempre).
2. Riattivare la rete: la pubblicazione riparte da sola.
3. Dal dashboard Supabase → Authentication → Users → l'utente → *Sign out user* (revoca dei refresh token).
4. Sul telefono, con l'app aperta, tentare una pubblicazione e un'azione sul feed.
5. Rifare il login e verificare che la coda riparta senza perdere la sessione in attesa.
6. Sfilare la rete a metà di una pubblicazione (aereo durante l'upload della traccia) e ripetere due o tre volte, per vedere se la sessione entra in dead-letter o continua a ritentare.

**Esito atteso**

- Offline e token invalido producono messaggi diversi e comportamenti diversi: il primo ritenta con backoff, il secondo chiede di rientrare.
- Dopo il nuovo login la coda riparte **senza riavviare l'app** (`A12`: la pausa per auth era irreversibile).
- Una sessione che fallisce ripetutamente finisce in dead-letter con un motivo leggibile, non in un ciclo infinito (`A44`).
- Un errore di rete sul feed non lo lascia rotto fino al riavvio: il pull-to-refresh recupera (`A8`).

**Da registrare**

- Testo esatto dei messaggi d'errore nei due casi (offline vs token revocato).
- Se la coda è ripartita da sola dopo il login: sì/no e in quanti secondi.
- Numero di tentativi prima della dead-letter e motivo mostrato.

---

### F13 — Cancellazione dell'account

- **Copre:** N93, N140, N237, A82, A76
- **Richiede:** E9 (Edge Function `delete_account`, riga in Profilo, revoca del token Apple). Prerequisiti utente U11 (chiave SIWA) e U14 (deploy della function).
- **Durata:** 40 minuti. **Irreversibile**: usare un account di prova, mai il proprio.

**Precondizioni**

- Account di prova con: profilo completo con avatar, almeno due sessioni pubblicate con traccia, un commento su un post altrui, un gruppo spot creato da lui (serve a verificare `A82`), un follow e un blocco.
- Un secondo dispositivo loggato con l'account principale, per osservare cosa resta visibile.

**Passi**

1. Dal profilo dell'account di prova: Impostazioni → Elimina account; leggere il testo della conferma e confermare.
2. Osservare cosa fa l'app subito dopo: deve tornare allo stato da sloggati.
3. Dal secondo dispositivo, aggiornare il feed e la pagina dello spot group creato dall'account cancellato.
4. Dal dashboard Supabase, verificare: `auth.users` senza la riga, `profiles`/`sessions`/`comments` senza righe dell'utente, bucket `tracks/<uid>/` e `avatars/<uid>/` vuoti, `spot_groups.created_by` a null per il gruppo creato.
5. Tentare il login con lo stesso Apple ID: deve creare un account **nuovo**, vuoto.
6. Su iPhone: Impostazioni → il proprio nome → Password e sicurezza → App che usano Apple ID: **Kite non deve più comparire** (revoca del token, `N93`).

**Esito atteso**

- Nessun dato dell'utente sopravvive: righe, file traccia e avatar spariscono.
- La cancellazione non fallisce con violazione di chiave esterna sul gruppo spot (`A82`): il gruppo resta, senza autore.
- Il token Apple è revocato: è un requisito esplicito di Apple per le app che usano Sign in with Apple, e la sua assenza è motivo di rifiuto in review (5.1.1(v)).
- I commenti dell'utente cancellato spariscono anche dagli altri dispositivi, senza lasciare righe "utente sconosciuto" con contenuto visibile.

**Da registrare**

- Testo esatto della schermata di conferma.
- Esito di ciascuna delle verifiche del passo 4 (una riga per tabella/bucket).
- Kite compare ancora fra le app collegate all'Apple ID? sì/no.
- Secondi impiegati dalla conferma alla schermata da sloggati.

---

### F14 — Acquisto in sandbox

- **Copre:** N128, C3, A19
- **Richiede:** E10 (paywall StoreKit, entitlement, verifica lato server). Prerequisiti utente U3, U4, U12, U13.
- **Durata:** 45 minuti.

**Precondizioni**

- Prodotti `com.enzocorsiero.kite.pro.monthly` e `com.enzocorsiero.kite.pro.yearly` in stato *Ready to Submit* in App Store Connect.
- Sandbox tester configurato su Impostazioni → App Store → Sandbox Account.
- Account di prova **senza** abbonamento attivo.

**Passi**

1. Aprire il paywall e verificare i prezzi mostrati: devono arrivare da StoreKit e leggersi `4,99 €` e `34,99 €`, con la percentuale di risparmio calcolata sui due prezzi reali, non su costanti (`C3`).
2. Verificare la presenza dei link a privacy policy e termini e del bottone **Ripristina acquisti** (requisiti di App Review 3.1.2).
3. Acquistare l'abbonamento mensile con l'account sandbox.
4. Verificare che le funzioni premium (Coach, trend avanzati, spot intelligence, export GPX) si sblocchino e che il profilo mostri lo stato reale dell'abbonamento — non un "ACTIVE" mock (`A19`).
5. Fare force quit e riaprire: l'entitlement deve essere ancora attivo (letto dal server, non dalla memoria).
6. Disinstallare, reinstallare, rifare login, premere **Ripristina acquisti**: l'abbonamento torna.
7. Attendere il rinnovo sandbox (5 minuti per il mensile) e verificare che l'entitlement resti; poi cancellare l'abbonamento dalle impostazioni sandbox e verificare che, alla scadenza, le funzioni premium si richiudano con un messaggio chiaro.

**Esito atteso**

- Nessun prezzo hardcoded: se App Store Connect avesse altri importi, il paywall mostrerebbe quelli.
- Nessuna funzione base (tracking, storico, community, meteo base) si chiude dietro il paywall in nessun momento del test.
- L'entitlement è verificato lato server: modificare l'orologio del dispositivo non lo prolunga.
- Il ripristino funziona su installazione pulita.

**Da registrare**

- Prezzi e valuta mostrati dal paywall, confrontati con quelli in App Store Connect.
- Esito di acquisto, rinnovo, ripristino e scadenza (quattro righe).
- Elenco delle funzioni sbloccate e richiuse.
- Screenshot del paywall e della card abbonamento nel profilo.
````

Poi, nella tabella del modulo `FR`, sostituisci le righe da `| F8 |` in poi con:

```
| F8 | | |
| F9 | | |
| F10 | | |
| F11 | | |
| F12 | | |
| F13 | | |
| F14 | | |
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/docs/field_test_protocol_test.dart
flutter analyze
```

Atteso: `All tests passed!` (7 test) e `No issues found!`.

- [ ] **Step 5: Commit**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
git add docs/notes/field-test-protocol.md test/docs/field_test_protocol_test.dart
git commit -m "$(cat <<'EOF'
docs(field-test): scenari account, backend e premium F9-F14

Login Sign in with Apple end-to-end, publish -> feed con visibilita' e
Storage, realtime su due dispositivi, token revocato e 401 reale,
cancellazione account con revoca del token Apple, acquisto in sandbox con
ripristino e scadenza. Il checker ora impone 14 scenari e una riga nel modulo
di rapporto per ciascuno.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---
