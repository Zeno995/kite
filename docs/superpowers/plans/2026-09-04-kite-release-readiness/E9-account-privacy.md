## E9 — Ciclo di vita account, privacy e requisiti legali

L'utente può cancellare davvero il proprio account dall'app (dati, file su Storage, `auth.users`, token Apple revocato), sa cosa raccogliamo e cosa pubblica prima di accettarlo, e il bundle iOS dichiara con verità ciò che fa: privacy policy e termini pubblicati e linkati, consenso ed età minima registrati, `PrivacyInfo.xcprivacy` e `ITSAppUsesNonExemptEncryption` presenti, purpose string HealthKit coerenti col codice, avatar senza GPS negli EXIF, segnalazioni con retention e accesso.

**Ordine e dipendenze:** E9.1 → E9.2 → E9.3 → E9.4 → E9.5 → E9.6 → E9.7 → E9.8 → E9.9 (E9.7/E9.8/E9.9 sono indipendenti fra loro e dagli altri: possono anticipare in qualsiasi momento dopo E0). Dipendenze da altri epic:
- **E0**: `KiteLog.w/e(String tag, String message, {Object? error, StackTrace? stackTrace})` per ogni `catch (e, st)`; `tool/db.sh` senza password in argv (E0.3) per provare e pushare la migration di E9.2; analyzer stretto (E0.4) e CI a tre suite (E0.5) che esegue anche `deno test` sulla nuova function.
- **E1**: schema Drift ≥ v3 (`Sessions.publishedByUserId`, `SyncOutbox.userId`) e `KitePreferences.clearOnboardingOwner()` (E1.7) — E9.4 li usa per ripulire lo stato locale dopo la cancellazione.
- **E4.1**: `Future<void> signOutAction(WidgetRef ref)` (`lib/data/remote/auth_actions.dart`), `_AccountSheet`/`_AccountSheetState` e la key `ValueKey('profile-signout-row')` nel Profilo — E9.4 aggiunge "Elimina account" come seconda voce di *quella* sheet, non ne apre una nuova.
- **E5.3**: `_SettingsRow({bool showChevron = true})`, `appVersionLabelProvider` e la costante `kFootnoteBody` — E9.5 aggiunge due righe a `_SettingsCard` con quella firma, E9.4 ripristina nel footer la frase sulla cancellazione (ora vera).
- **E7**: `AppLocalizations` + ARB `it`/`en` (E7.1), `pumpLocalized`/`lookupAppLocalizations` (`test/support/pump_localized.dart`), `ios/{Runner,KiteWatch}/{en,it}.lproj/InfoPlist.strings` e `tool/add_l10n_resources.rb` (E7.6). **E9 gira dopo E7**: ogni stringa utente introdotta qui nasce in `app_en.arb` + `app_it.arb`, mai hardcoded; ogni purpose string modificata va aggiornata anche nei due `.lproj`.
- **E3.1**: convenzione `tool/add_source_file.rb` per registrare file nuovi nel pbxproj — E9.8 crea il gemello per le risorse (`tool/add_resource_file.rb`).
- A valle: **E11** (scheda App Store) consuma `LegalUrls` di E9.1 per i campi *Privacy Policy URL* / *Support URL* e il questionario App Privacy; **E13** raccoglie i **[UTENTE]** di E9.1, E9.3 ed E9.6.

**Difetti coperti**

- E9.1 — C2 (nessun URL pubblico di privacy policy e supporto: campi obbligatori in App Store Connect).
- E9.2 — N248 (`reports` senza retention né accesso per il segnalante); la stessa migration prepara la cancellazione account (`spot_groups.created_by` che oggi blocca la delete, colonne di consenso).
- E9.3 — N93 (nessuna Edge Function di cancellazione, oggetti Storage orfani, token Apple mai revocato).
- E9.4 — N140, N237 (nessuna funzione "Elimina account" lato client: App Store 5.1.1(v) e art. 17 GDPR).
- E9.5 — A76 (nessuna privacy policy/termini raggiungibili in-app), N63 (nessuna riga di supporto nel Profilo).
- E9.6 — N243 (nessuna dichiarazione di età minima), N247 (nome e home spot pushati su `profiles` al primo login senza avviso né consenso).
- E9.7 — N238 (l'avatar pubblico conserva EXIF/GPS della foto originale).
- E9.8 — N134 (nessun `PrivacyInfo.xcprivacy` in Runner e KiteWatch), N60 (`ITSAppUsesNonExemptEncryption` assente).
- E9.9 — N241 (purpose string HealthKit e copy onboarding dichiarano una lettura HR che non avviene).

Convenzioni valide per tutto E9:
- Nessun testo utente nuovo fuori da ARB: chiavi con prefisso di schermata (`legal*`, `account*`, `support*`), `app_en.arb` è il template, `app_it.arb` deve avere le stesse chiavi (test di parità E7.1).
- Ogni fallimento di rete o di piattaforma è visibile: `catch (e, st)` + `KiteLog.w(...)` + stato d'errore con retry. Mai una cancellazione "riuscita" senza conferma del server.
- Data honesty applicata anche alla compliance: se il token Apple non è stato revocato, la UI lo dice; se la policy non è ancora pubblicata, il link non compare (fallback documentato in E9.5).

---

### Task E9.1: Testi legali, pagina statica pubblicabile e costanti URL in app

**Chiude:** C2
**Files:**
- Create: `docs/legal/style.css`
- Create: `docs/legal/index.html`
- Create: `docs/legal/privacy.html`
- Create: `docs/legal/terms.html`
- Create: `docs/legal/support.html`
- Create: `lib/config/legal_urls.dart`
- Create: `test/legal/legal_docs_test.dart`
- Modify: `DEPLOY.md:7-19` (tabella "Coordinate": tre righe nuove con gli URL legali)
**Interfaces:**
- Consumes: nulla (primo task dell'epic).
- Produces: `abstract final class LegalUrls` in `lib/config/legal_urls.dart` con `static const String baseUrl`, `static Uri get privacy`, `static Uri get terms`, `static Uri get support`, `static const String supportEmail`, `static const String lastUpdated`. E9.5 (righe Profilo + login sheet), E9.6 (consenso) ed E11 (scheda App Store) leggono solo da qui: nessun URL legale scritto a mano altrove.

**Prerequisito [UTENTE]:** (a) pubblicare `docs/legal/` — su GitHub Pages basta *Settings → Pages → Source: branch `main`, folder `/docs`*, che espone i file a `https://<utente>.github.io/kite/legal/<file>.html` (è il default scritto in `LegalUrls.baseUrl`); con un dominio proprio, ricompilare con `--dart-define=KITE_LEGAL_BASE_URL=https://…` e aggiornare `DEPLOY.md`. (b) decidere l'indirizzo di contatto: il default nelle pagine e in `LegalUrls.supportEmail` è l'indirizzo del titolare (`corsiero.enzo@gmail.com`); se si preferisce un indirizzo dedicato va sostituito **in entrambi i posti** — il test di questo task fallisce se divergono. Nessuno dei due punti serve per compilare o far passare i test.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/legal/legal_docs_test.dart` (test puro, nessun widget: legge i file dal repo come fa `test/l10n/arb_parity_test.dart` di E7.1):

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/config/legal_urls.dart';

/// I quattro documenti pubblicati, nell'ordine in cui `index.html` li linka.
const List<String> _pages = ['index.html', 'privacy.html', 'terms.html', 'support.html'];

String _read(String path) {
  final File file = File(path);
  expect(file.existsSync(), isTrue, reason: '$path manca');
  return file.readAsStringSync();
}

void main() {
  group('docs/legal — pagine pubblicabili', () {
    test('ogni pagina esiste, dichiara il charset e ha entrambe le lingue', () {
      for (final String page in _pages) {
        final String html = _read('docs/legal/$page');
        expect(html, contains('<meta charset="utf-8">'), reason: '$page senza charset');
        expect(html, contains('<section id="it" lang="it">'), reason: '$page senza sezione IT');
        expect(html, contains('<section id="en" lang="en">'), reason: '$page senza sezione EN');
        expect(html, contains('href="style.css"'), reason: '$page senza foglio di stile');
        // Aggiornata di pari passo con LegalUrls.lastUpdated: una policy con
        // due date diverse è una policy che nessuno mantiene.
        expect(html, contains(LegalUrls.lastUpdated), reason: '$page con data diversa');
      }
      expect(File('docs/legal/style.css').existsSync(), isTrue);
    });

    test('la privacy policy copre ogni trattamento che il codice fa davvero', () {
      final String html = _read('docs/legal/privacy.html');
      // Elenco derivato dal codice, non dal desiderio: GPS (SessionRecorder),
      // HealthKit (WorkoutController), Sign in with Apple (auth_repository),
      // Supabase (Postgres + Storage), Open-Meteo (Edge Function weather),
      // DeepSeek (coach, opt-in), Sentry (E0.8), cancellazione (E9.3/E9.4).
      for (final String topic in [
        'posizione', 'HealthKit', 'Sign in with Apple', 'Supabase', 'Open-Meteo',
        'DeepSeek', 'Sentry', 'cancellazione', 'minori', 'Garante',
      ]) {
        expect(html, contains(topic), reason: 'privacy.html non parla di "$topic"');
      }
      for (final String topic in [
        'location', 'HealthKit', 'Sign in with Apple', 'Supabase', 'Open-Meteo',
        'DeepSeek', 'Sentry', 'deletion', 'children',
      ]) {
        expect(html, contains(topic), reason: 'privacy.html EN non parla di "$topic"');
      }
    });

    test('i termini dichiarano i prezzi decisi dal founder e il disclaimer sportivo', () {
      final String html = _read('docs/legal/terms.html');
      expect(html, contains('34,99'));
      expect(html, contains('4,99'));
      expect(html, contains('rinnovo automatico'));
      // Nessuna promessa di sicurezza: le metriche sono indicative.
      expect(html, contains('indicativ'));
      expect(html, contains('±'));
    });

    test('LegalUrls punta esattamente ai file pubblicati', () {
      expect(LegalUrls.privacy.toString(), '${LegalUrls.baseUrl}/privacy.html');
      expect(LegalUrls.terms.toString(), '${LegalUrls.baseUrl}/terms.html');
      expect(LegalUrls.support.toString(), '${LegalUrls.baseUrl}/support.html');
      expect(LegalUrls.privacy.isScheme('https'), isTrue);
      expect(LegalUrls.baseUrl.endsWith('/'), isFalse, reason: 'baseUrl senza slash finale');
    });

    test('l’indirizzo di contatto in app è lo stesso pubblicato nelle pagine', () {
      expect(LegalUrls.supportEmail, contains('@'));
      for (final String page in ['privacy.html', 'terms.html', 'support.html']) {
        expect(
          _read('docs/legal/$page'),
          contains(LegalUrls.supportEmail),
          reason: '$page non riporta ${LegalUrls.supportEmail}',
        );
      }
    });

    test('DEPLOY.md riporta gli URL legali da incollare in App Store Connect', () {
      final String deploy = _read('DEPLOY.md');
      expect(deploy, contains(LegalUrls.privacy.toString()));
      expect(deploy, contains(LegalUrls.support.toString()));
    });
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/legal/legal_docs_test.dart
```

Atteso: errore di compilazione `Error: Couldn't resolve the package 'kite' … lib/config/legal_urls.dart` (il file non esiste); creato solo quel file, i test falliscono con `docs/legal/index.html manca`.

- [ ] **Step 3: Implementazione minima**

`lib/config/legal_urls.dart`:

```dart
/// Unico posto in cui vivono gli URL legali dell'app. Le pagine sono nel
/// repo (`docs/legal/`) e vengono servite staticamente: cambiare hosting
/// significa ricompilare con `--dart-define=KITE_LEGAL_BASE_URL=…`, mai
/// modificare un link sparso nella UI.
///
/// Il default punta a GitHub Pages servito dalla cartella `/docs` del repo
/// (`Settings → Pages → branch main, folder /docs`), che espone
/// `docs/legal/privacy.html` come `…/kite/legal/privacy.html`.
library;

abstract final class LegalUrls {
  static const String baseUrl = String.fromEnvironment(
    'KITE_LEGAL_BASE_URL',
    defaultValue: 'https://enzocorsiero.github.io/kite/legal',
  );

  /// Indirizzo del titolare, identico a quello stampato nelle pagine
  /// (`test/legal/legal_docs_test.dart` lo verifica). Sostituirlo qui e
  /// nelle tre pagine se si passa a un indirizzo dedicato.
  static const String supportEmail = 'corsiero.enzo@gmail.com';

  /// Data di ultimo aggiornamento dei testi, in ISO: compare in ogni pagina
  /// e nella riga "Privacy e termini" del Profilo (E9.5).
  static const String lastUpdated = '2026-09-05';

  static Uri get privacy => Uri.parse('$baseUrl/privacy.html');
  static Uri get terms => Uri.parse('$baseUrl/terms.html');
  static Uri get support => Uri.parse('$baseUrl/support.html');
}
```

`docs/legal/style.css`:

```css
:root { color-scheme: light dark; --fg: #14181d; --bg: #ffffff; --muted: #5a646e; --line: #dfe4e9; }
@media (prefers-color-scheme: dark) {
  :root { --fg: #e8edf2; --bg: #0e1216; --muted: #98a3ad; --line: #232c34; }
}
* { box-sizing: border-box; }
body {
  margin: 0 auto; max-width: 44rem; padding: 2rem 1.25rem 4rem;
  background: var(--bg); color: var(--fg);
  font: 16px/1.65 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
}
h1 { font-size: 1.6rem; margin: 0 0 .25rem; }
h2 { font-size: 1.15rem; margin: 2rem 0 .5rem; }
h3 { font-size: 1rem; margin: 1.5rem 0 .35rem; }
p, li { margin: .5rem 0; }
a { color: inherit; }
.updated { color: var(--muted); font-size: .875rem; margin: 0 0 1.5rem; }
.langbar { border-bottom: 1px solid var(--line); padding-bottom: .75rem; margin-bottom: 1.5rem; font-size: .875rem; }
.langbar a { margin-right: 1rem; }
section + section { border-top: 1px solid var(--line); margin-top: 3rem; padding-top: 2rem; }
footer { border-top: 1px solid var(--line); margin-top: 3rem; padding-top: 1rem; color: var(--muted); font-size: .875rem; }
```

`docs/legal/index.html`:

```html
<!doctype html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Kite — Documenti legali</title>
<link rel="stylesheet" href="style.css">
</head>
<body>
<h1>Kite</h1>
<p class="updated">Ultimo aggiornamento: 2026-09-05</p>
<div class="langbar"><a href="#it">Italiano</a><a href="#en">English</a></div>

<section id="it" lang="it">
  <h2>Documenti</h2>
  <ul>
    <li><a href="privacy.html">Informativa sulla privacy</a></li>
    <li><a href="terms.html">Termini di servizio</a></li>
    <li><a href="support.html">Supporto</a></li>
  </ul>
  <p>Kite è un'app per kitesurf e wingfoil per iPhone e Apple Watch: registra le
  sessioni, misura salti, velocità e tempo sul foil, e consente di pubblicarle
  in una community di rider.</p>
  <p>Titolare del trattamento: Enzo Corsiero — <a href="mailto:corsiero.enzo@gmail.com">corsiero.enzo@gmail.com</a>.</p>
</section>

<section id="en" lang="en">
  <h2>Documents</h2>
  <ul>
    <li><a href="privacy.html">Privacy Policy</a></li>
    <li><a href="terms.html">Terms of Service</a></li>
    <li><a href="support.html">Support</a></li>
  </ul>
  <p>Kite is a kitesurf and wingfoil app for iPhone and Apple Watch: it records
  your sessions, measures jumps, speed and foil time, and lets you share them
  with a community of riders.</p>
  <p>Data controller: Enzo Corsiero — <a href="mailto:corsiero.enzo@gmail.com">corsiero.enzo@gmail.com</a>.</p>
</section>

<footer>Kite · <a href="privacy.html">Privacy</a> · <a href="terms.html">Termini</a> · <a href="support.html">Supporto</a></footer>
</body>
</html>
```

`docs/legal/privacy.html`:

```html
<!doctype html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Kite — Informativa sulla privacy</title>
<link rel="stylesheet" href="style.css">
</head>
<body>
<h1>Informativa sulla privacy</h1>
<p class="updated">Ultimo aggiornamento: 2026-09-05</p>
<div class="langbar"><a href="#it">Italiano</a><a href="#en">English</a></div>

<section id="it" lang="it">
  <h2>1. Titolare</h2>
  <p>Titolare del trattamento è Enzo Corsiero, contattabile a
  <a href="mailto:corsiero.enzo@gmail.com">corsiero.enzo@gmail.com</a>. Non è nominato
  un DPO: non ricorrono i presupposti dell'art. 37 GDPR.</p>

  <h2>2. Dati che trattiamo</h2>
  <ul>
    <li><strong>Dati di sessione</strong>: posizione GPS (traccia con orario, quota,
    velocità), dati di accelerometro e barometro usati per calcolare salti e tempo
    sul foil, durata, sport e spot dichiarato.</li>
    <li><strong>Account</strong>: identificativo Apple e indirizzo e-mail forniti da
    Sign in with Apple (che può essere un indirizzo di inoltro anonimo Apple).</li>
    <li><strong>Profilo</strong>: username, nome visualizzato, immagine del profilo,
    spot di casa, sport e livello dichiarati — tutti facoltativi.</li>
    <li><strong>Contenuti della community</strong>: sessioni pubblicate, commenti,
    reazioni, segnalazioni e blocchi.</li>
    <li><strong>Diagnostica</strong>: report di crash ed errori tecnici (Sentry),
    senza contenuti delle tue sessioni.</li>
    <li><strong>Preferenze locali</strong>: unità di misura, lingua, consenso e
    conferma dell'età; restano sul dispositivo.</li>
  </ul>

  <h2>3. Dati che non trattiamo</h2>
  <p>Non usiamo identificatori pubblicitari, non facciamo profilazione pubblicitaria,
  non vendiamo dati, non usiamo strumenti di tracciamento di terze parti e non
  colleghiamo i tuoi dati a dati raccolti da altre app o siti.</p>

  <h2>4. Dati di salute e HealthKit</h2>
  <p>Sull'Apple Watch salviamo la sessione come allenamento in Salute tramite
  HealthKit, con frequenza cardiaca e calorie rilevate dall'orologio durante
  l'allenamento. I dati scritti in Salute restano sul tuo dispositivo, sotto il tuo
  controllo: non li leggiamo, non li carichiamo sui nostri server, non li usiamo per
  pubblicità né li cediamo a terzi. Puoi revocare l'accesso in ogni momento da
  Salute → Condivisione → App.</p>

  <h2>5. Finalità e basi giuridiche</h2>
  <ul>
    <li>Registrare e mostrare le tue sessioni, sincronizzarle fra Watch, iPhone e il
    tuo account: esecuzione del contratto (art. 6.1.b GDPR).</li>
    <li>Pubblicazione nella community, commenti e classifiche: esecuzione del
    contratto, su tua azione esplicita (le sessioni sono private per impostazione
    predefinita).</li>
    <li>Coach AI: consenso (art. 6.1.a), revocabile in qualsiasi momento.</li>
    <li>Sicurezza, prevenzione degli abusi, moderazione delle segnalazioni:
    legittimo interesse (art. 6.1.f).</li>
    <li>Diagnostica e crash: legittimo interesse a mantenere l'app funzionante.</li>
  </ul>

  <h2>6. Coach AI e DeepSeek</h2>
  <p>Il Coach è facoltativo e disattivato finché non lo attivi. Quando lo usi
  inviamo al fornitore del modello (DeepSeek) solo metriche pseudonimizzate della
  sessione — durata, numero e altezza dei salti, velocità, condizioni di vento — mai
  il tuo nome, la tua e-mail, la tua traccia GPS o le coordinate esatte dello spot.</p>

  <h2>7. Destinatari e trasferimenti</h2>
  <ul>
    <li><strong>Supabase</strong> (database, Storage e funzioni server) — responsabile
    del trattamento, infrastruttura nell'Unione Europea.</li>
    <li><strong>Apple</strong> — Sign in with Apple e, se attivi l'abbonamento, la
    gestione dei pagamenti; Apple è titolare autonomo per i propri trattamenti.</li>
    <li><strong>Open-Meteo</strong> — previsioni meteo: riceve solo coordinate
    arrotondate a circa 5 km, senza alcun identificativo dell'utente.</li>
    <li><strong>Sentry</strong> — diagnostica di crash ed errori.</li>
    <li><strong>DeepSeek</strong> — solo se attivi il Coach, con i limiti del punto 6;
    il trasferimento avviene sulla base del tuo consenso (art. 49.1.a GDPR).</li>
  </ul>

  <h2>8. Conservazione</h2>
  <ul>
    <li>Sessioni e profilo: finché mantieni l'account, o finché non li cancelli.</li>
    <li>Segnalazioni: fino a 90 giorni dalla chiusura, poi eliminate automaticamente.</li>
    <li>Cache meteo: 30 minuti, non collegata all'utente.</li>
    <li>Diagnostica: 90 giorni.</li>
    <li>Dopo la cancellazione dell'account: i dati sono rimossi subito dai sistemi in
    produzione e spariscono dai backup entro 30 giorni.</li>
  </ul>

  <h2>9. Visibilità dei tuoi contenuti</h2>
  <p>Le sessioni sono private per impostazione predefinita. Se scegli di pubblicarne
  una, diventano visibili — a seconda della visibilità scelta, ai tuoi follower o a
  chiunque — il tuo nome o username, la tua immagine del profilo, lo spot, la data e
  l'ora, le metriche della sessione. Puoi cambiare la visibilità o rimuovere la
  sessione dalla community in qualsiasi momento dall'app.</p>

  <h2>10. I tuoi diritti</h2>
  <p>Puoi esercitare in ogni momento i diritti di accesso, rettifica, cancellazione,
  limitazione, opposizione e portabilità (artt. 15-22 GDPR) scrivendo a
  <a href="mailto:corsiero.enzo@gmail.com">corsiero.enzo@gmail.com</a>. L'app include già
  l'esportazione dei tuoi dati (Profilo → Esporta i miei dati) e la
  <strong>cancellazione</strong> completa dell'account (Profilo → Account → Elimina
  account), che rimuove profilo, sessioni, tracce, immagine del profilo, commenti e
  reazioni e revoca l'autorizzazione Sign in with Apple. Hai inoltre diritto di
  reclamo al Garante per la protezione dei dati personali
  (<a href="https://www.garanteprivacy.it">garanteprivacy.it</a>).</p>

  <h2>11. Minori</h2>
  <p>Kite non è destinata a minori di 16 anni; al primo accesso è richiesta la
  conferma di avere almeno 16 anni. Se veniamo a conoscenza di un account
  riconducibile a un minore di quell'età, lo cancelliamo.</p>

  <h2>12. Cookie</h2>
  <p>Queste pagine sono statiche: nessun cookie, nessuna statistica, nessun tracker.</p>

  <h2>13. Modifiche</h2>
  <p>Se cambiamo il modo in cui trattiamo i dati aggiorniamo questa pagina e la data
  in alto; se la modifica è sostanziale la segnaliamo nell'app.</p>
</section>

<section id="en" lang="en">
  <h2>1. Controller</h2>
  <p>The data controller is Enzo Corsiero,
  <a href="mailto:corsiero.enzo@gmail.com">corsiero.enzo@gmail.com</a>.</p>

  <h2>2. Data we process</h2>
  <ul>
    <li><strong>Session data</strong>: GPS location (track with time, altitude,
    speed), accelerometer and barometer data used to compute jumps and foil time,
    duration, sport and the spot you pick.</li>
    <li><strong>Account</strong>: the Apple user identifier and the e-mail address
    provided by Sign in with Apple (possibly an Apple private relay address).</li>
    <li><strong>Profile</strong>: username, display name, profile picture, home spot,
    sport and level — all optional.</li>
    <li><strong>Community content</strong>: published sessions, comments, reactions,
    reports and blocks.</li>
    <li><strong>Diagnostics</strong>: crash and error reports (Sentry), with no
    session content.</li>
    <li><strong>Local preferences</strong>: units, language, consent and age
    confirmation; they stay on your device.</li>
  </ul>

  <h2>3. What we never do</h2>
  <p>No advertising identifiers, no ad profiling, no data selling, no third-party
  trackers, and no linking of your data with data collected by other apps or sites.</p>

  <h2>4. Health data and HealthKit</h2>
  <p>On Apple Watch we save your session as a workout in Health through HealthKit,
  including the heart rate and calories the watch measures during that workout. Data
  written to Health stays on your device: we do not read it, never upload it to our
  servers, never use it for advertising and never share it.</p>

  <h2>5. Purposes and legal bases</h2>
  <ul>
    <li>Recording and showing your sessions, syncing them between Watch, iPhone and
    your account: performance of the contract (Art. 6(1)(b) GDPR).</li>
    <li>Community publishing, comments and leaderboards: performance of the
    contract, triggered by your explicit action (sessions are private by default).</li>
    <li>AI Coach: consent (Art. 6(1)(a)), withdrawable at any time.</li>
    <li>Safety, abuse prevention, moderation: legitimate interest (Art. 6(1)(f)).</li>
  </ul>

  <h2>6. AI Coach and DeepSeek</h2>
  <p>The Coach is optional and off until you turn it on. When used, we send the model
  provider (DeepSeek) pseudonymised session metrics only — duration, jump count and
  height, speed, wind conditions — never your name, e-mail, GPS track or exact spot
  coordinates.</p>

  <h2>7. Recipients</h2>
  <p>Supabase (database, Storage, server functions; processor, EU infrastructure),
  Apple (Sign in with Apple and, for subscriptions, payments), Open-Meteo (weather;
  it only receives coordinates rounded to about 5 km, with no user identifier),
  Sentry (diagnostics) and DeepSeek (only if you enable the Coach).</p>

  <h2>8. Retention</h2>
  <p>Sessions and profile: as long as you keep your account. Reports: up to 90 days
  after they are closed. Weather cache: 30 minutes. Diagnostics: 90 days. After
  account deletion, data is removed from production immediately and disappears from
  backups within 30 days.</p>

  <h2>9. Visibility of your content</h2>
  <p>Sessions are private by default. When you publish one, your name or username,
  profile picture, spot, date and time and session metrics become visible to your
  followers or to everyone, depending on the visibility you choose. You can change
  the visibility or remove the session from the community at any time.</p>

  <h2>10. Your rights</h2>
  <p>You may exercise access, rectification, erasure, restriction, objection and
  portability rights (Arts. 15-22 GDPR) by writing to
  <a href="mailto:corsiero.enzo@gmail.com">corsiero.enzo@gmail.com</a>. The app already
  offers data export (Profile → Export my data) and full account
  <strong>deletion</strong> (Profile → Account → Delete account), which removes your
  profile, sessions, tracks, profile picture, comments and reactions and revokes the
  Sign in with Apple authorization. You may also lodge a complaint with your data
  protection authority.</p>

  <h2>11. Children</h2>
  <p>Kite is not intended for children under 16; you must confirm you are at least 16
  the first time you sign in. Accounts we learn belong to younger users are deleted.</p>

  <h2>12. Cookies</h2>
  <p>These pages are static: no cookies, no analytics, no trackers.</p>

  <h2>13. Changes</h2>
  <p>If the way we process data changes we update this page and the date above, and
  we flag substantial changes in the app.</p>
</section>

<footer>Kite · <a href="index.html">Indice</a> · <a href="terms.html">Termini</a> · <a href="support.html">Supporto</a></footer>
</body>
</html>
```

`docs/legal/terms.html`:

```html
<!doctype html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Kite — Termini di servizio</title>
<link rel="stylesheet" href="style.css">
</head>
<body>
<h1>Termini di servizio</h1>
<p class="updated">Ultimo aggiornamento: 2026-09-05</p>
<div class="langbar"><a href="#it">Italiano</a><a href="#en">English</a></div>

<section id="it" lang="it">
  <h2>1. Accettazione</h2>
  <p>Usando Kite accetti questi termini. Se non li accetti, non usare l'app. Il
  servizio è offerto da Enzo Corsiero,
  <a href="mailto:corsiero.enzo@gmail.com">corsiero.enzo@gmail.com</a>.</p>

  <h2>2. Cos'è Kite</h2>
  <p>Kite registra sessioni di kitesurf e wingfoil da Apple Watch e iPhone, ne calcola
  le metriche e permette di condividerle con altri rider. Registrare e rivedere le
  proprie sessioni, lo storico, il meteo di base e la community non richiedono un
  abbonamento.</p>

  <h2>3. Account</h2>
  <p>Puoi usare il tracking senza account. Serve un account (Sign in with Apple) per
  pubblicare sessioni, seguire altri rider, commentare e comparire nelle classifiche.
  Devi avere almeno 16 anni. Sei responsabile dell'uso del tuo account.</p>

  <h2>4. Misurazioni: cosa promettiamo e cosa no</h2>
  <p>Altezza dei salti, tempo di volo, velocità e distanza sono stime calcolate da
  sensori di consumo (GPS, barometro, accelerometro): sono valori
  <strong>indicativi</strong>, con una tolleranza dichiarata nell'app (tipicamente
  ±0,2 m sull'altezza) e possono discostarsi dalla realtà in condizioni difficili.
  Non sono adatti a usi agonistici ufficiali, omologazioni o record.</p>

  <h2>5. Sicurezza in acqua</h2>
  <p>Kite non è un dispositivo di sicurezza né un supporto alla navigazione. Non
  fornisce allerte di sicurezza, non sostituisce il tuo giudizio, la valutazione delle
  condizioni o l'attrezzatura adeguata. Vai in acqua sotto la tua esclusiva
  responsabilità.</p>

  <h2>6. Contenuti che pubblichi</h2>
  <p>I contenuti che carichi restano tuoi. Ci concedi una licenza non esclusiva,
  gratuita e limitata a mostrarli dentro Kite alle persone che hai scelto (follower o
  tutti) e nelle classifiche. Puoi rimuoverli quando vuoi; la rimozione elimina anche
  la licenza per il futuro.</p>

  <h2>7. Comportamento</h2>
  <p>Non è consentito pubblicare contenuti illeciti, offensivi o di terzi senza
  diritto, molestare altri rider, falsificare metriche o sessioni, tentare di accedere
  a dati altrui, o usare l'app in modo automatizzato per estrarne i dati. Puoi
  segnalare e bloccare altri utenti dall'app; possiamo rimuovere contenuti o sospendere
  account che violano queste regole.</p>

  <h2>8. Abbonamento Kite Pro</h2>
  <p>Alcune funzioni avanzate richiedono l'abbonamento Kite Pro: 4,99 € al mese o
  34,99 € all'anno (IVA inclusa dove applicabile). L'acquisto avviene tramite Apple con
  <strong>rinnovo automatico</strong>: l'importo è addebitato sull'Apple ID alla
  conferma e a ogni rinnovo, salvo disdetta almeno 24 ore prima della fine del periodo.
  Gestione e disdetta si fanno da Impostazioni → il tuo nome → Abbonamenti. Il tracking,
  lo storico, la community e il meteo di base restano gratuiti. Rimborsi e diritto di
  recesso sono gestiti da Apple secondo le sue condizioni.</p>

  <h2>9. Disponibilità e modifiche</h2>
  <p>Il servizio è fornito "così com'è". Possiamo modificarlo, sospenderlo o
  interromperlo; se una modifica è sostanziale e ti riguarda ti avvisiamo nell'app con
  ragionevole anticipo e, per gli abbonati, con la possibilità di disdire.</p>

  <h2>10. Responsabilità</h2>
  <p>Nei limiti consentiti dalla legge non rispondiamo di danni indiretti, perdita di
  dati o mancati guadagni. Nulla in questi termini limita i diritti che la legge
  riconosce ai consumatori.</p>

  <h2>11. Cessazione</h2>
  <p>Puoi smettere di usare Kite quando vuoi ed eliminare l'account dall'app (Profilo →
  Account → Elimina account). Possiamo chiudere un account in caso di violazioni gravi
  o ripetute.</p>

  <h2>12. Legge applicabile</h2>
  <p>Si applica la legge italiana. Per i consumatori resta ferma la competenza del
  foro di residenza o domicilio.</p>
</section>

<section id="en" lang="en">
  <h2>1. Acceptance</h2>
  <p>By using Kite you accept these terms. The service is provided by Enzo Corsiero,
  <a href="mailto:corsiero.enzo@gmail.com">corsiero.enzo@gmail.com</a>.</p>

  <h2>2. What Kite is</h2>
  <p>Kite records kitesurf and wingfoil sessions from Apple Watch and iPhone, computes
  their metrics and lets you share them with other riders. Recording, history, basic
  weather and the community do not require a subscription.</p>

  <h2>3. Accounts</h2>
  <p>Tracking works without an account. An account (Sign in with Apple) is required to
  publish sessions, follow riders, comment and appear in leaderboards. You must be at
  least 16 years old.</p>

  <h2>4. Measurements</h2>
  <p>Jump height, airtime, speed and distance are estimates from consumer sensors
  (GPS, barometer, accelerometer). They are indicative values with a tolerance stated
  in the app (typically ±0.2 m on height) and are not suitable for official
  competition, certification or records.</p>

  <h2>5. Water safety</h2>
  <p>Kite is not a safety device and not a navigation aid. It does not replace your own
  judgement, condition assessment or proper equipment. You ride at your own risk.</p>

  <h2>6. Your content</h2>
  <p>Your content stays yours. You grant us a non-exclusive, royalty-free licence,
  limited to displaying it inside Kite to the audience you choose and in leaderboards.
  Removing the content ends that licence going forward.</p>

  <h2>7. Acceptable use</h2>
  <p>Do not post unlawful, abusive or infringing content, harass other riders, falsify
  metrics or sessions, attempt to access other people's data, or scrape the service.
  We may remove content or suspend accounts that break these rules.</p>

  <h2>8. Kite Pro subscription</h2>
  <p>Advanced features require Kite Pro: €4.99 per month or €34.99 per year. Purchases
  are made through Apple and renew automatically; your Apple ID is charged at
  confirmation and at each renewal unless cancelled at least 24 hours before the period
  ends. Manage or cancel in Settings → your name → Subscriptions. Tracking, history,
  community and basic weather stay free.</p>

  <h2>9. Availability and changes</h2>
  <p>The service is provided "as is". We may change, suspend or discontinue it; we give
  reasonable notice in the app for substantial changes affecting you.</p>

  <h2>10. Liability</h2>
  <p>To the extent permitted by law we are not liable for indirect damages, data loss
  or lost profits. Nothing here limits mandatory consumer rights.</p>

  <h2>11. Termination</h2>
  <p>You can stop using Kite at any time and delete your account in the app (Profile →
  Account → Delete account). We may close accounts for serious or repeated violations.</p>

  <h2>12. Governing law</h2>
  <p>Italian law applies; consumers keep the jurisdiction of their place of residence.</p>
</section>

<footer>Kite · <a href="index.html">Indice</a> · <a href="privacy.html">Privacy</a> · <a href="support.html">Supporto</a></footer>
</body>
</html>
```

`docs/legal/support.html`:

```html
<!doctype html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Kite — Supporto</title>
<link rel="stylesheet" href="style.css">
</head>
<body>
<h1>Supporto</h1>
<p class="updated">Ultimo aggiornamento: 2026-09-05</p>
<div class="langbar"><a href="#it">Italiano</a><a href="#en">English</a></div>

<section id="it" lang="it">
  <h2>Come contattarci</h2>
  <p>Scrivi a <a href="mailto:corsiero.enzo@gmail.com">corsiero.enzo@gmail.com</a>.
  Rispondiamo entro 5 giorni lavorativi.</p>
  <p>Dall'app: Profilo → Aiuto e supporto. Il messaggio è precompilato con versione
  dell'app, modello di dispositivo e numero di sessioni in coda di pubblicazione:
  sono le tre informazioni che servono quasi sempre per capire cosa è successo.</p>

  <h2>Problemi frequenti</h2>
  <h3>Una sessione registrata sul Watch non compare sull'iPhone</h3>
  <p>Apri Kite sull'orologio e poi sull'iPhone con i due dispositivi vicini: il
  trasferimento riparte da solo. Le sessioni non trasferite non vengono cancellate
  dall'orologio.</p>
  <h3>Le metriche sembrano sbagliate</h3>
  <p>Altezza e tempo di volo sono stime con tolleranza dichiarata (±0,2 m tipici). Se
  la differenza è molto maggiore, scrivici indicando data e ora della sessione.</p>
  <h3>Voglio cancellare il mio account</h3>
  <p>Profilo → Account → Elimina account. La cancellazione è immediata e definitiva:
  rimuove profilo, sessioni pubblicate, tracce, immagine del profilo, commenti e
  reazioni, e revoca l'accesso Sign in with Apple.</p>

  <h2>Privacy e termini</h2>
  <p><a href="privacy.html">Informativa sulla privacy</a> ·
  <a href="terms.html">Termini di servizio</a></p>
</section>

<section id="en" lang="en">
  <h2>Contact</h2>
  <p>Write to <a href="mailto:corsiero.enzo@gmail.com">corsiero.enzo@gmail.com</a>.
  We reply within 5 working days.</p>
  <p>From the app: Profile → Help and support. The message is pre-filled with app
  version, device model and the number of sessions waiting to be published.</p>

  <h2>Common issues</h2>
  <h3>A session recorded on the Watch is missing on iPhone</h3>
  <p>Open Kite on the watch, then on the iPhone, with both devices nearby: the
  transfer resumes on its own. Untransferred sessions are never deleted from the
  watch.</p>
  <h3>The metrics look wrong</h3>
  <p>Height and airtime are estimates with a stated tolerance (typically ±0.2 m). If
  the gap is much larger, write to us with the date and time of the session.</p>
  <h3>I want to delete my account</h3>
  <p>Profile → Account → Delete account. Deletion is immediate and permanent.</p>

  <h2>Privacy and terms</h2>
  <p><a href="privacy.html">Privacy Policy</a> · <a href="terms.html">Terms of Service</a></p>
</section>

<footer>Kite · <a href="index.html">Indice</a> · <a href="privacy.html">Privacy</a> · <a href="terms.html">Termini</a></footer>
</body>
</html>
```

`DEPLOY.md` — aggiungi tre righe alla tabella "Coordinate" (dopo la riga `| Apple Team ID | ... |`):

```markdown
| Privacy Policy URL | https://enzocorsiero.github.io/kite/legal/privacy.html |
| Support URL | https://enzocorsiero.github.io/kite/legal/support.html |
| Termini di servizio | https://enzocorsiero.github.io/kite/legal/terms.html |
```

e, sotto la tabella, la nota:

```markdown
Le tre pagine vivono in `docs/legal/` e sono servite da GitHub Pages
(*Settings → Pages → branch `main`, folder `/docs`*). Sono i valori da incollare
nei campi obbligatori *Privacy Policy URL* e *Support URL* di App Store Connect.
Con un dominio proprio, ricompilare con
`--dart-define=KITE_LEGAL_BASE_URL=https://<dominio>/legal` e aggiornare questa
tabella: `test/legal/legal_docs_test.dart` verifica che i link qui e le costanti
in `lib/config/legal_urls.dart` coincidano.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/legal/legal_docs_test.dart
flutter analyze
```

Atteso: 6 test verdi, 0 issue. Controllo visivo facoltativo delle pagine:
`python3 -m http.server 8000 --directory docs/legal` e apri `http://localhost:8000/`.

- [ ] **Step 5: Commit**

```bash
git add docs/legal/style.css docs/legal/index.html docs/legal/privacy.html \
        docs/legal/terms.html docs/legal/support.html \
        lib/config/legal_urls.dart test/legal/legal_docs_test.dart DEPLOY.md
git commit -m "docs(legal): privacy policy, termini e supporto IT/EN pubblicabili + LegalUrls (C2)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E9.2: Migration `account_privacy` — retention e accesso alle segnalazioni, FK che bloccava la cancellazione, colonne di consenso

**Chiude:** N248
**Files:**
- Create: `supabase/migrations/20260905190000_account_privacy.sql`
- Create: `tool/sql/smoke_account_privacy.sql`
- Modify: `docs/notes/dev-setup.md` (elenco migration applicate: una riga in coda)
**Interfaces:**
- Consumes: `tool/db.sh` (E0.3, stessa CLI `push` / `psql`); migration già applicate fino a `20260905130000_pull_own_sessions.sql` (E1.16).
- Produces: colonne `public.profiles.consent_at timestamptz` e `public.profiles.age_confirmed_at timestamptz` (consumate da E9.6); `public.spot_groups.created_by` **nullable** con FK `on delete set null` (senza cui `auth.admin.deleteUser` di E9.3 fallisce con 23503); policy `reports_select_own` e `reports_delete_own`; funzione `public.purge_expired_reports()` e job pg_cron `purge-expired-reports`.

> Se il timestamp `20260905190000` risulta già usato da un'altra migration del piano al momento dell'esecuzione, usare il primo minuto libero successivo (`20260905191000`, …) e riportarlo in tutti i comandi qui sotto. Una migration già pushata non si modifica mai: si aggiunge un file nuovo.

- [ ] **Step 1: Scrivi il test che fallisce**

`tool/sql/smoke_account_privacy.sql` (stessa tecnica di `tool/sql/smoke_social.sql`: transazione + rollback, utenti finti in `auth.users`, `set local role` + `request.jwt.claims` per impersonare, blocchi `do $$ … $$` come assert):

```sql
-- Smoke test per 20260905190000_account_privacy.sql.
-- `tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_account_privacy.sql`
\set ON_ERROR_STOP on

begin;

-- ============================================================
-- Setup (ruolo postgres)
-- ============================================================
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-0000000000a1', 'reporter@smoke.test'),
  ('b0000000-0000-0000-0000-0000000000b1', 'target@smoke.test');

insert into public.spots (id, name, lat, lon, country, source, attribution)
values ('c0000000-0000-0000-0000-0000000000c1', 'Smoke Spot Privacy', 45.4, 9.2, 'IT', 'community', 'smoke');

insert into public.sessions
  (id, user_id, sport, spot_id, started_at, duration_s, visibility, client_updated_at)
values
  ('sess-privacy-smoke01', 'b0000000-0000-0000-0000-0000000000b1', 'kite',
   'c0000000-0000-0000-0000-0000000000c1', now(), 900, 'public', now());

-- Gruppo creato dal target: dopo la sua cancellazione deve sopravvivere con
-- created_by = null (oggi la FK senza ON DELETE blocca la delete).
insert into public.spot_groups (id, spot_id, name, created_by)
values ('d0000000-0000-0000-0000-0000000000d1', 'c0000000-0000-0000-0000-0000000000c1',
        'Smoke Group Privacy', 'b0000000-0000-0000-0000-0000000000b1');

-- Tre segnalazioni del reporter: una aperta, una risolta di ieri, una
-- risolta da 100 giorni (l'unica che la retention deve rimuovere).
insert into public.reports (id, reporter_id, target_kind, target_id, reason, status, created_at)
values
  ('e0000000-0000-0000-0000-0000000000e1', 'a0000000-0000-0000-0000-0000000000a1',
   'session', 'sess-privacy-smoke01', 'spam', 'open', now()),
  ('e0000000-0000-0000-0000-0000000000e2', 'a0000000-0000-0000-0000-0000000000a1',
   'session', 'sess-privacy-smoke01', 'abuse', 'resolved', now() - interval '1 day'),
  ('e0000000-0000-0000-0000-0000000000e3', 'a0000000-0000-0000-0000-0000000000a1',
   'session', 'sess-privacy-smoke01', 'other', 'resolved', now() - interval '100 days');

-- ============================================================
-- 1. Colonne di consenso su profiles
-- ============================================================
do $$
begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'profiles'
                   and column_name = 'consent_at') then
    raise exception 'profiles.consent_at mancante';
  end if;
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'profiles'
                   and column_name = 'age_confirmed_at') then
    raise exception 'profiles.age_confirmed_at mancante';
  end if;
end $$;

-- ============================================================
-- 2. Il reporter legge e ritira solo le proprie segnalazioni aperte
-- ============================================================
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

do $$
declare n int;
begin
  select count(*) into n from public.reports;
  if n <> 3 then
    raise exception 'il reporter dovrebbe vedere le proprie 3 segnalazioni, ne vede %', n;
  end if;
end $$;

-- Ritiro di una segnalazione aperta: consentito.
delete from public.reports where id = 'e0000000-0000-0000-0000-0000000000e1';
do $$
declare n int;
begin
  select count(*) into n from public.reports where id = 'e0000000-0000-0000-0000-0000000000e1';
  if n <> 0 then raise exception 'ritiro della segnalazione aperta non riuscito'; end if;
end $$;

-- Ritiro di una segnalazione già risolta: la policy non la seleziona, 0 righe.
do $$
declare n int;
begin
  delete from public.reports where id = 'e0000000-0000-0000-0000-0000000000e2';
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'una segnalazione risolta non deve essere cancellabile'; end if;
end $$;

-- Un altro utente non vede le segnalazioni altrui.
select set_config('request.jwt.claims',
  '{"sub":"b0000000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.reports;
  if n <> 0 then raise exception 'segnalazioni altrui visibili (%)', n; end if;
end $$;

-- anon non vede nulla.
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare n int;
begin
  select count(*) into n from public.reports;
  if n <> 0 then raise exception 'anon vede le segnalazioni (%)', n; end if;
end $$;

reset role;

-- ============================================================
-- 3. Retention: solo le risolte da oltre 90 giorni spariscono
-- ============================================================
do $$
declare removed int; remaining int;
begin
  removed := public.purge_expired_reports();
  if removed <> 1 then
    raise exception 'purge_expired_reports doveva rimuovere 1 riga, ne ha rimosse %', removed;
  end if;
  select count(*) into remaining from public.reports
   where id = 'e0000000-0000-0000-0000-0000000000e2';
  if remaining <> 1 then raise exception 'la risolta di ieri non doveva essere toccata'; end if;
end $$;

-- Il job pg_cron esiste.
do $$
begin
  if not exists (select 1 from cron.job where jobname = 'purge-expired-reports') then
    raise exception 'job pg_cron purge-expired-reports non registrato';
  end if;
end $$;

-- ============================================================
-- 4. La cancellazione dell'utente non è più bloccata da spot_groups
-- ============================================================
delete from auth.users where id = 'b0000000-0000-0000-0000-0000000000b1';
do $$
declare owner uuid; n int;
begin
  select created_by into owner from public.spot_groups
   where id = 'd0000000-0000-0000-0000-0000000000d1';
  if owner is not null then
    raise exception 'spot_groups.created_by doveva diventare null, è %', owner;
  end if;
  select count(*) into n from public.profiles where id = 'b0000000-0000-0000-0000-0000000000b1';
  if n <> 0 then raise exception 'profilo non cancellato'; end if;
  select count(*) into n from public.sessions where id = 'sess-privacy-smoke01';
  if n <> 0 then raise exception 'sessioni non cascatate'; end if;
end $$;

rollback;
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_account_privacy.sql
```

Atteso (prima della migration): `ERROR: profiles.consent_at mancante` al blocco 1. Rimuovendo il solo blocco 1 si arriva comunque a `ERROR: function public.purge_expired_reports() does not exist` e, in coda, a `ERROR: update or delete on table "profiles" violates foreign key constraint "spot_groups_created_by_fkey"`.

- [ ] **Step 3: Implementazione minima**

`supabase/migrations/20260905190000_account_privacy.sql`:

```sql
-- Ciclo di vita account e privacy (audit 2026-09-05).
--
-- 1. `reports` non aveva né policy di lettura né di cancellazione: chi
--    segnalava non poteva più vedere né ritirare la propria segnalazione
--    (art. 15/17 GDPR) e le righe risolte restavano per sempre con l'id del
--    segnalante e del segnalato (N248).
-- 2. `spot_groups.created_by` era `not null` senza ON DELETE: qualsiasi
--    tentativo di cancellare un utente che avesse creato un gruppo falliva
--    con 23503, bloccando la Edge Function `delete-account` (N93/N140).
-- 3. `profiles` non aveva dove registrare consenso e conferma dell'età
--    raccolti al primo accesso (A76/N243).

-- ============================================================
-- 1. Consenso e conferma dell'età
-- ============================================================
-- Nullable per definizione: `null` = mai raccolto (account creati prima di
-- questa versione). Nessun default: la data deve essere quella del gesto
-- dell'utente, non quella della migration.
alter table public.profiles
  add column if not exists consent_at timestamptz,
  add column if not exists age_confirmed_at timestamptz;

comment on column public.profiles.consent_at is
  'Momento in cui l''utente ha accettato informativa e termini nella login sheet.';
comment on column public.profiles.age_confirmed_at is
  'Momento in cui l''utente ha confermato di avere l''età minima (16 anni).';

-- ============================================================
-- 2. Il creatore di un gruppo non blocca più la cancellazione
-- ============================================================
-- SET NULL, non CASCADE: il gruppo di uno spot appartiene alla community,
-- non a chi l'ha creato — cancellarlo insieme all'account farebbe sparire
-- il gruppo (e i suoi membri) sotto i piedi di tutti gli altri.
alter table public.spot_groups alter column created_by drop not null;
alter table public.spot_groups drop constraint spot_groups_created_by_fkey;
alter table public.spot_groups
  add constraint spot_groups_created_by_fkey
  foreign key (created_by) references public.profiles(id) on delete set null;

-- `groups_create` continua a esigere created_by = auth.uid() in INSERT: la
-- colonna nullable non apre la creazione di gruppi orfani.

-- ============================================================
-- 3. Accesso e ritiro delle proprie segnalazioni
-- ============================================================
create index if not exists reports_reporter_idx on public.reports (reporter_id, created_at desc);

create policy reports_select_own on public.reports for select to authenticated
  using (reporter_id = auth.uid());

-- Solo finché è aperta: una segnalazione già lavorata dalla moderazione non
-- si cancella con un tap (resta comunque soggetta alla retention sotto).
create policy reports_delete_own on public.reports for delete to authenticated
  using (reporter_id = auth.uid() and status = 'open');

-- ============================================================
-- 4. Retention: 90 giorni dalla risoluzione
-- ============================================================
-- Ritorna il numero di righe rimosse così lo smoke test può verificarlo
-- senza leggere i log del job.
create or replace function public.purge_expired_reports()
returns integer
language plpgsql security definer set search_path = public as $$
declare removed integer;
begin
  with gone as (
    delete from public.reports r
     where (r.status = 'resolved' and r.created_at < now() - interval '90 days')
        -- Segnalazioni su un profilo che nel frattempo è stato cancellato:
        -- non hanno più un soggetto, non devono sopravvivergli.
        or (r.target_kind = 'profile'
            and not exists (select 1 from public.profiles p where p.id::text = r.target_id))
    returning 1
  )
  select count(*) into removed from gone;
  return removed;
end $$;

revoke all on function public.purge_expired_reports() from public, anon, authenticated;

-- Job idempotente: se esiste già (rilancio della migration su un DB nuovo)
-- viene prima rimosso, senza swallow di eccezioni.
select cron.unschedule(jobid) from cron.job where jobname = 'purge-expired-reports';
select cron.schedule('purge-expired-reports', '23 3 * * *',
  $$select public.purge_expired_reports()$$);
```

`docs/notes/dev-setup.md` — in coda all'elenco delle migration applicate:

```markdown
- `20260905190000_account_privacy.sql` — consenso/età su `profiles`, `spot_groups.created_by`
  nullable con `on delete set null` (sblocca la cancellazione account), policy
  `reports_select_own`/`reports_delete_own`, `purge_expired_reports()` + job pg_cron
  giornaliero. Smoke: `tool/sql/smoke_account_privacy.sql`.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
# 1. prova in transazione, senza lasciare traccia
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' \
  -f supabase/migrations/20260905190000_account_privacy.sql -c 'rollback'
# 2. applica
tool/db.sh push
# 3. smoke
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/smoke_account_privacy.sql
```

Atteso: il passo 1 termina con `ROLLBACK` e nessun `ERROR`; `push` elenca `20260905190000_account_privacy.sql` come applicata; lo smoke termina con `ROLLBACK` senza errori (ogni `raise exception` avrebbe interrotto psql con exit code ≠ 0). Verifica finale della retention pianificata:

```bash
tool/db.sh psql -c "select jobname, schedule from cron.job order by jobname"
```

Atteso: due righe, `purge-expired-reports | 23 3 * * *` e `refresh-leaderboard | 17 * * * *`.

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20260905190000_account_privacy.sql \
        tool/sql/smoke_account_privacy.sql docs/notes/dev-setup.md
git commit -m "feat(db): retention e accesso alle segnalazioni, FK spot_groups sbloccata, colonne di consenso (N248)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E9.3: Edge Function `delete-account` — Storage, `auth.users` e revoca del token Apple

**Chiude:** N93
**Files:**
- Create: `supabase/functions/delete-account/lib.ts`
- Create: `supabase/functions/delete-account/lib_test.ts`
- Create: `supabase/functions/delete-account/index.ts`
- Modify: `supabase/config.toml:6-25` (blocco `[functions.delete-account]` in coda al file)
- Modify: `DEPLOY.md` (sezione nuova "Segreti delle Edge Function")
- Test: `supabase/functions/delete-account/lib_test.ts`
**Interfaces:**
- Consumes: migration `20260905190000_account_privacy.sql` (E9.2 — senza `spot_groups.created_by on delete set null` la delete fallisce con 23503); bucket `avatars`/`tracks` e path `<uid>/…` (`20260804113544_core.sql:137-146`); stile della function `weather` (logica pura in `lib.ts`, orchestrazione in `index.ts`).
- Produces: endpoint `POST /functions/v1/delete-account` con body `{"appleAuthorizationCode": "<codice>"|null}` e risposta `200 {"deleted":true,"appleRevoked":bool,"storageRemoved":{"tracks":n,"avatars":n}}`, `401 {"error":"unauthorized"}`, `405 {"error":"method not allowed"}`, `500 {"error":"delete_failed"|"server misconfigured"}`. Firme esportate da `lib.ts`: `bearerToken(header: string | null): string | null`, `deletionTargets(uid: string): { bucket: string; prefix: string }[]`, `objectPaths(prefix: string, entries: { name: string }[]): string[]`, `chunk<T>(items: T[], size: number): T[][]`, `pemToPkcs8(pem: string): Uint8Array`, `base64Url(bytes: Uint8Array): string`, `appleClientSecretClaims(input: AppleSecretInput): AppleClaims`, `signAppleClientSecret(input: AppleSecretInput): Promise<string>`, `tokenExchangeForm(...)`, `revokeForm(...)`. E9.4 (client) chiama solo l'endpoint.

**Prerequisito [UTENTE]:** per la revoca del token Sign in with Apple servono una **chiave privata** e tre identificatori dal Developer Portal (una sola volta):
1. *Certificates, Identifiers & Profiles → Keys → +* , abilita **Sign in with Apple**, configura come primary App ID `com.enzocorsiero.kite`, scarica il file `AuthKey_XXXXXXXXXX.p8` (scaricabile una volta sola) e annota il **Key ID** (`XXXXXXXXXX`).
2. Team ID: `25T7KR6CEZ` (già in `DEPLOY.md`). Client ID: il bundle id `com.enzocorsiero.kite`.
3. Carica i segreti (mai nel repo, mai nel client):
```bash
supabase secrets set APPLE_TEAM_ID=25T7KR6CEZ \
  APPLE_CLIENT_ID=com.enzocorsiero.kite \
  APPLE_KEY_ID=<KEY_ID> \
  APPLE_PRIVATE_KEY="$(cat ~/Downloads/AuthKey_<KEY_ID>.p8)"
supabase functions deploy delete-account
```
Senza questi segreti la function **cancella comunque tutto** e risponde `appleRevoked:false`: la UI di E9.4 lo dice all'utente invece di fingere. I test di questo task sono puri e passano senza alcuna chiave.

- [ ] **Step 1: Scrivi il test che fallisce**

`supabase/functions/delete-account/lib_test.ts` (stesso stile di `supabase/functions/weather/lib_test.ts`: `jsr:@std/assert@1`, nessun accesso a rete o disco):

```ts
import { assertEquals, assertThrows, assert } from 'jsr:@std/assert@1';
import {
  appleClientSecretClaims,
  base64Url,
  bearerToken,
  chunk,
  deletionTargets,
  objectPaths,
  pemToPkcs8,
  revokeForm,
  signAppleClientSecret,
  tokenExchangeForm,
} from './lib.ts';

// --- bearerToken ---

Deno.test('bearerToken estrae il JWT da un header Bearer', () => {
  assertEquals(bearerToken('Bearer abc.def.ghi'), 'abc.def.ghi');
  assertEquals(bearerToken('bearer abc.def.ghi'), 'abc.def.ghi');
});

Deno.test('bearerToken rifiuta header assenti o di altro schema', () => {
  assertEquals(bearerToken(null), null);
  assertEquals(bearerToken(''), null);
  assertEquals(bearerToken('Basic abc'), null);
  assertEquals(bearerToken('Bearer'), null);
  assertEquals(bearerToken('Bearer    '), null);
});

// --- deletionTargets / objectPaths / chunk ---

Deno.test('deletionTargets copre entrambi i bucket con il prefisso dell utente', () => {
  const uid = '11111111-2222-3333-4444-555555555555';
  assertEquals(deletionTargets(uid), [
    { bucket: 'tracks', prefix: `${uid}/` },
    { bucket: 'avatars', prefix: `${uid}/` },
  ]);
});

Deno.test('objectPaths antepone il prefisso e ignora le voci senza nome', () => {
  assertEquals(
    objectPaths('uid/', [{ name: 'a.json.gz' }, { name: '' }, { name: 'b.json.gz' }]),
    ['uid/a.json.gz', 'uid/b.json.gz'],
  );
});

Deno.test('chunk spezza le rimozioni in lotti', () => {
  assertEquals(chunk([1, 2, 3, 4, 5], 2), [[1, 2], [3, 4], [5]]);
  assertEquals(chunk([], 10), []);
  assertThrows(() => chunk([1], 0));
});

// --- PEM / base64url ---

Deno.test('pemToPkcs8 accetta anche il PEM con \\n letterali (secret da CLI)', () => {
  const der = new Uint8Array([1, 2, 3, 4, 5]);
  const body = base64Url(der).replace(/-/g, '+').replace(/_/g, '/') + '===';
  const pem = `-----BEGIN PRIVATE KEY-----\\n${body.slice(0, 4)}\\n${body.slice(4)}\\n-----END PRIVATE KEY-----`;
  const decoded = pemToPkcs8(pem);
  assertEquals(Array.from(decoded).slice(0, 5), [1, 2, 3, 4, 5]);
});

Deno.test('pemToPkcs8 rifiuta una stringa vuota', () => {
  assertThrows(() => pemToPkcs8('-----BEGIN PRIVATE KEY-----\n-----END PRIVATE KEY-----'));
});

Deno.test('base64Url non produce padding né caratteri non URL-safe', () => {
  const encoded = base64Url(new Uint8Array([251, 255, 190, 0]));
  assertEquals(encoded.includes('='), false);
  assertEquals(encoded.includes('+'), false);
  assertEquals(encoded.includes('/'), false);
});

// --- client secret Apple ---

Deno.test('appleClientSecretClaims usa iss=team, sub=clientId, aud Apple e scadenza', () => {
  const claims = appleClientSecretClaims({
    teamId: 'TEAM123456',
    clientId: 'com.enzocorsiero.kite',
    keyId: 'KEY1234567',
    privateKeyPem: 'unused',
    nowS: 1_800_000_000,
    ttlS: 300,
  });
  assertEquals(claims.iss, 'TEAM123456');
  assertEquals(claims.sub, 'com.enzocorsiero.kite');
  assertEquals(claims.aud, 'https://appleid.apple.com');
  assertEquals(claims.iat, 1_800_000_000);
  assertEquals(claims.exp, 1_800_000_300);
});

Deno.test('appleClientSecretClaims rifiuta una scadenza oltre i 6 mesi ammessi da Apple', () => {
  assertThrows(() =>
    appleClientSecretClaims({
      teamId: 'TEAM123456',
      clientId: 'com.enzocorsiero.kite',
      keyId: 'KEY1234567',
      privateKeyPem: 'unused',
      ttlS: 16_000_000,
    })
  );
});

/// Chiave ES256 generata al volo: il test firma davvero e verifica la firma
/// con la chiave pubblica corrispondente — se `signAppleClientSecret`
/// sbagliasse header, encoding o formato della firma, Apple risponderebbe
/// `invalid_client` e qui la verifica fallisce.
Deno.test('signAppleClientSecret produce un JWT ES256 verificabile', async () => {
  const pair = await crypto.subtle.generateKey(
    { name: 'ECDSA', namedCurve: 'P-256' },
    true,
    ['sign', 'verify'],
  );
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey('pkcs8', pair.privateKey));
  let binary = '';
  for (const b of pkcs8) binary += String.fromCharCode(b);
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(binary)}\n-----END PRIVATE KEY-----\n`;

  const jwt = await signAppleClientSecret({
    teamId: 'TEAM123456',
    clientId: 'com.enzocorsiero.kite',
    keyId: 'KEY1234567',
    privateKeyPem: pem,
    nowS: 1_800_000_000,
  });

  const [headerB64, payloadB64, signatureB64] = jwt.split('.');
  const decode = (part: string) =>
    JSON.parse(atob(part.replace(/-/g, '+').replace(/_/g, '/')));
  assertEquals(decode(headerB64), { alg: 'ES256', kid: 'KEY1234567', typ: 'JWT' });
  assertEquals(decode(payloadB64).sub, 'com.enzocorsiero.kite');

  const rawSignature = Uint8Array.from(
    atob(signatureB64.replace(/-/g, '+').replace(/_/g, '/')),
    (c) => c.charCodeAt(0),
  );
  // ES256 = firma raw r||s di 64 byte, non DER: è l'errore classico.
  assertEquals(rawSignature.length, 64);
  const ok = await crypto.subtle.verify(
    { name: 'ECDSA', hash: 'SHA-256' },
    pair.publicKey,
    rawSignature,
    new TextEncoder().encode(`${headerB64}.${payloadB64}`),
  );
  assert(ok, 'firma ES256 non verificabile');
});

// --- form Apple ---

Deno.test('tokenExchangeForm chiede uno scambio authorization_code', () => {
  const form = tokenExchangeForm({
    clientId: 'com.enzocorsiero.kite',
    clientSecret: 'secret.jwt',
    code: 'c001',
  });
  assertEquals(form.get('grant_type'), 'authorization_code');
  assertEquals(form.get('client_id'), 'com.enzocorsiero.kite');
  assertEquals(form.get('client_secret'), 'secret.jwt');
  assertEquals(form.get('code'), 'c001');
});

Deno.test('revokeForm dichiara il tipo di token revocato', () => {
  const form = revokeForm({
    clientId: 'com.enzocorsiero.kite',
    clientSecret: 'secret.jwt',
    token: 'r001',
    tokenTypeHint: 'refresh_token',
  });
  assertEquals(form.get('token'), 'r001');
  assertEquals(form.get('token_type_hint'), 'refresh_token');
  assertEquals(form.get('client_id'), 'com.enzocorsiero.kite');
});
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
deno test supabase/functions/delete-account/lib_test.ts
```

Atteso: `error: Module not found "file:///Users/enzocorsiero/Projects/Personal/kite/supabase/functions/delete-account/lib.ts"`.

- [ ] **Step 3: Implementazione minima**

`supabase/functions/delete-account/lib.ts`:

```ts
// Logica pura della Edge Function `delete-account`: nessuna I/O qui (niente
// fetch, niente client Supabase), solo trasformazioni verificabili con
// `deno test`. index.ts orchestra revoca Apple → Storage → auth.users.
// Stessa divisione di `weather/lib.ts`.

export interface StorageTarget {
  bucket: string;
  prefix: string;
}

/// Bucket e prefissi da svuotare per [uid]. `tracks` prima di `avatars`:
/// le tracce sono il dato personale più sensibile (posizioni), se qualcosa
/// va storto a metà è quello che deve essere già sparito.
export function deletionTargets(uid: string): StorageTarget[] {
  return [
    { bucket: 'tracks', prefix: `${uid}/` },
    { bucket: 'avatars', prefix: `${uid}/` },
  ];
}

/// `storage.list(prefix)` restituisce nomi relativi al prefisso: `remove`
/// vuole invece il path completo.
export function objectPaths(prefix: string, entries: { name: string }[]): string[] {
  return entries
    .filter((entry) => typeof entry.name === 'string' && entry.name.length > 0)
    .map((entry) => `${prefix}${entry.name}`);
}

export function chunk<T>(items: T[], size: number): T[][] {
  if (!Number.isInteger(size) || size <= 0) {
    throw new Error('chunk: size deve essere un intero positivo');
  }
  const out: T[][] = [];
  for (let i = 0; i < items.length; i += size) out.push(items.slice(i, i + size));
  return out;
}

/// `Authorization: Bearer <jwt>` → `<jwt>`; qualunque altra forma → null
/// (il chiamante risponde 401 senza toccare nulla).
export function bearerToken(header: string | null): string | null {
  if (!header) return null;
  const match = /^Bearer\s+(\S+)$/i.exec(header.trim());
  return match ? match[1] : null;
}

// ── Client secret Apple (JWT ES256 firmato con la key .p8) ────────────────

export interface AppleSecretInput {
  teamId: string;
  clientId: string;
  keyId: string;
  privateKeyPem: string;
  /** Secondi epoch; iniettabile per rendere il test deterministico. */
  nowS?: number;
  /** Durata del secret; Apple ammette al massimo 6 mesi (15777000 s). */
  ttlS?: number;
}

export interface AppleClaims {
  iss: string;
  iat: number;
  exp: number;
  aud: string;
  sub: string;
}

const APPLE_MAX_TTL_S = 15_777_000;

export function appleClientSecretClaims(input: AppleSecretInput): AppleClaims {
  const iat = input.nowS ?? Math.floor(Date.now() / 1000);
  const ttl = input.ttlS ?? 300;
  if (!Number.isFinite(ttl) || ttl <= 0 || ttl > APPLE_MAX_TTL_S) {
    throw new Error('client secret ttl fuori range (1..15777000 s)');
  }
  return {
    iss: input.teamId,
    iat,
    exp: iat + ttl,
    aud: 'https://appleid.apple.com',
    sub: input.clientId,
  };
}

export function base64Url(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

/// Il .p8 di Apple è un PKCS#8 PEM. `supabase secrets set` conserva gli a
/// capo, ma copiato da un `.env` può arrivare con `\n` letterali: entrambe
/// le forme devono funzionare, o la revoca fallisce solo in produzione.
export function pemToPkcs8(pem: string): Uint8Array {
  const body = pem
    .replace(/\\n/g, '\n')
    .replace(/-----BEGIN [A-Z ]+-----/g, '')
    .replace(/-----END [A-Z ]+-----/g, '')
    .replace(/\s+/g, '');
  if (body.length === 0) throw new Error('APPLE_PRIVATE_KEY vuota o non in formato PEM');
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

export async function signAppleClientSecret(input: AppleSecretInput): Promise<string> {
  const header = { alg: 'ES256', kid: input.keyId, typ: 'JWT' };
  const claims = appleClientSecretClaims(input);
  const encoder = new TextEncoder();
  const signingInput =
    `${base64Url(encoder.encode(JSON.stringify(header)))}.` +
    `${base64Url(encoder.encode(JSON.stringify(claims)))}`;
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToPkcs8(input.privateKeyPem),
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  );
  // WebCrypto produce già r||s (64 byte), il formato che JWS ES256 richiede.
  const signature = new Uint8Array(
    await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, encoder.encode(signingInput)),
  );
  return `${signingInput}.${base64Url(signature)}`;
}

export const APPLE_TOKEN_URL = 'https://appleid.apple.com/auth/token';
export const APPLE_REVOKE_URL = 'https://appleid.apple.com/auth/revoke';

export function tokenExchangeForm(input: {
  clientId: string;
  clientSecret: string;
  code: string;
}): URLSearchParams {
  return new URLSearchParams({
    client_id: input.clientId,
    client_secret: input.clientSecret,
    code: input.code,
    grant_type: 'authorization_code',
  });
}

export function revokeForm(input: {
  clientId: string;
  clientSecret: string;
  token: string;
  tokenTypeHint: 'refresh_token' | 'access_token';
}): URLSearchParams {
  return new URLSearchParams({
    client_id: input.clientId,
    client_secret: input.clientSecret,
    token: input.token,
    token_type_hint: input.tokenTypeHint,
  });
}
```

`supabase/functions/delete-account/index.ts`:

```ts
// Edge Function `delete-account` (App Store 5.1.1(v), art. 17 GDPR).
// Ordine: revoca Apple → svuota Storage → auth.admin.deleteUser (che
// cascata su profiles → sessions/metrics/comments/reactions/follows/
// reports/blocked_users/group_members). La service_role vive solo qui,
// mai nel client. verify_jwt resta ON: l'header viene comunque riletto per
// ricavare l'uid, non lo si accetta mai dal body.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import {
  APPLE_REVOKE_URL,
  APPLE_TOKEN_URL,
  bearerToken,
  chunk,
  deletionTargets,
  objectPaths,
  revokeForm,
  signAppleClientSecret,
  tokenExchangeForm,
} from './lib.ts';

const REMOVE_BATCH = 100;
const LIST_PAGE = 100;

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

/// Best effort: la cancellazione non deve fermarsi se Apple risponde male o
/// se i segreti non sono ancora configurati — ma il risultato viene detto
/// al client, che lo mostra all'utente (data honesty).
async function revokeAppleToken(code: string): Promise<boolean> {
  const teamId = Deno.env.get('APPLE_TEAM_ID');
  const clientId = Deno.env.get('APPLE_CLIENT_ID');
  const keyId = Deno.env.get('APPLE_KEY_ID');
  const privateKeyPem = Deno.env.get('APPLE_PRIVATE_KEY');
  if (!teamId || !clientId || !keyId || !privateKeyPem) {
    console.error('apple revoke: segreti mancanti, revoca saltata');
    return false;
  }
  try {
    const clientSecret = await signAppleClientSecret({ teamId, clientId, keyId, privateKeyPem });
    const tokenResponse = await fetch(APPLE_TOKEN_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: tokenExchangeForm({ clientId, clientSecret, code }),
    });
    if (!tokenResponse.ok) {
      console.error('apple token exchange fallito', tokenResponse.status, await tokenResponse.text());
      return false;
    }
    const tokens = await tokenResponse.json() as { refresh_token?: string; access_token?: string };
    const token = tokens.refresh_token ?? tokens.access_token;
    if (!token) {
      console.error('apple token exchange senza refresh/access token');
      return false;
    }
    const revokeResponse = await fetch(APPLE_REVOKE_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: revokeForm({
        clientId,
        clientSecret,
        token,
        tokenTypeHint: tokens.refresh_token ? 'refresh_token' : 'access_token',
      }),
    });
    if (!revokeResponse.ok) {
      console.error('apple revoke fallito', revokeResponse.status, await revokeResponse.text());
      return false;
    }
    return true;
  } catch (error) {
    console.error('apple revoke: eccezione', error);
    return false;
  }
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'method not allowed' }, 405);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return jsonResponse({ error: 'server misconfigured' }, 500);
  }

  // L'uid arriva SOLO dal JWT verificato, mai dal body.
  const jwt = bearerToken(req.headers.get('Authorization'));
  if (!jwt) return jsonResponse({ error: 'unauthorized' }, 401);
  const asUser = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: `Bearer ${jwt}` } },
  });
  const { data: userData, error: userError } = await asUser.auth.getUser(jwt);
  const uid = userData?.user?.id;
  if (userError || !uid) {
    console.error('delete-account: JWT non valido', userError);
    return jsonResponse({ error: 'unauthorized' }, 401);
  }

  let appleAuthorizationCode: string | null = null;
  try {
    const body = await req.json() as { appleAuthorizationCode?: unknown };
    if (typeof body?.appleAuthorizationCode === 'string' && body.appleAuthorizationCode.length > 0) {
      appleAuthorizationCode = body.appleAuthorizationCode;
    }
  } catch (error) {
    // Body assente o non JSON: la cancellazione procede senza revoca.
    console.error('delete-account: body non leggibile', error);
  }

  const appleRevoked = appleAuthorizationCode === null
    ? false
    : await revokeAppleToken(appleAuthorizationCode);

  const admin = createClient(supabaseUrl, serviceRoleKey);
  const storageRemoved: Record<string, number> = {};

  for (const target of deletionTargets(uid)) {
    let removed = 0;
    // Pagina finché il prefisso non è vuoto: `remove` elimina le righe già
    // listate, quindi si rilegge sempre dall'offset 0.
    for (;;) {
      const { data: entries, error: listError } = await admin.storage
        .from(target.bucket)
        .list(target.prefix.replace(/\/$/, ''), { limit: LIST_PAGE });
      if (listError) {
        console.error('storage list fallita', target.bucket, listError);
        return jsonResponse({ error: 'delete_failed' }, 500);
      }
      const paths = objectPaths(target.prefix, entries ?? []);
      if (paths.length === 0) break;
      for (const batch of chunk(paths, REMOVE_BATCH)) {
        const { error: removeError } = await admin.storage.from(target.bucket).remove(batch);
        if (removeError) {
          console.error('storage remove fallita', target.bucket, removeError);
          return jsonResponse({ error: 'delete_failed' }, 500);
        }
        removed += batch.length;
      }
    }
    storageRemoved[target.bucket] = removed;
  }

  const { error: deleteError } = await admin.auth.admin.deleteUser(uid);
  if (deleteError) {
    // Mai un 200 "cancellato" se auth.users è ancora lì: il client deve
    // poter dire all'utente che l'account esiste ancora.
    console.error('auth.admin.deleteUser fallita', deleteError);
    return jsonResponse({ error: 'delete_failed' }, 500);
  }

  return jsonResponse({ deleted: true, appleRevoked, storageRemoved }, 200);
});
```

`supabase/config.toml` — in coda al file:

```toml
[functions.delete-account]
# JWT obbligatorio: l'uid da cancellare si ricava dal token, mai dal body.
verify_jwt = true
```

`DEPLOY.md` — sezione nuova, dopo "Comando":

```markdown
## Segreti delle Edge Function

`delete-account` revoca il token Sign in with Apple e per farlo firma un
client secret ES256 con la key `.p8` del Developer Portal. I quattro segreti
si caricano una volta sola e non stanno mai nel repo:

```bash
supabase secrets set APPLE_TEAM_ID=25T7KR6CEZ \
  APPLE_CLIENT_ID=com.enzocorsiero.kite \
  APPLE_KEY_ID=<KEY_ID> \
  APPLE_PRIVATE_KEY="$(cat ~/Downloads/AuthKey_<KEY_ID>.p8)"
supabase functions deploy delete-account
```

Senza di essi la cancellazione funziona comunque (dati e file spariscono) ma
la risposta riporta `appleRevoked: false` e l'app lo dice all'utente.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
deno test supabase/functions/delete-account/lib_test.ts
deno check supabase/functions/delete-account/index.ts
```

Atteso: `ok | 13 passed | 0 failed` e nessun errore di type-check. Deploy e verifica end-to-end (richiede il **[UTENTE]** sopra; senza chiavi Apple si verifica lo stesso tutto il resto):

```bash
supabase functions deploy delete-account
# con un account di prova, il suo access token:
curl -i -X POST "https://xwjmljzunlhhexthtsuf.supabase.co/functions/v1/delete-account" \
  -H "Authorization: Bearer <ACCESS_TOKEN_DI_PROVA>" \
  -H "Content-Type: application/json" -d '{}'
# atteso: 200 {"deleted":true,"appleRevoked":false,"storageRemoved":{"tracks":N,"avatars":M}}
curl -i -X POST "https://xwjmljzunlhhexthtsuf.supabase.co/functions/v1/delete-account" \
  -H "Content-Type: application/json" -d '{}'
# atteso: 401
tool/db.sh psql -c "select count(*) from public.profiles where id = '<UID_DI_PROVA>'"
# atteso: 0
```

- [ ] **Step 5: Commit**

```bash
git add supabase/functions/delete-account/lib.ts \
        supabase/functions/delete-account/lib_test.ts \
        supabase/functions/delete-account/index.ts \
        supabase/config.toml DEPLOY.md
git commit -m "feat(supabase): Edge Function delete-account con revoca Apple e pulizia Storage (N93)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

---

### Task E9.4: "Elimina account" nel Profilo — conferma digitata, stato in volo, pulizia locale, comportamento offline

**Chiude:** N140, N237
**Files:**
- Create: `lib/data/remote/account_deletion.dart`
- Create: `lib/ui/screens/profile/delete_account_sheet.dart`
- Create: `test/data/account_deletion_test.dart`
- Modify: `lib/data/remote/auth_repository.dart:137-165` (nuovo `requestAppleAuthorizationCode()` accanto a `signInWithApple`/`signOut`)
- Modify: `lib/data/session_dao.dart:42-52` (nuovo `forgetRemoteState()` in coda alla classe)
- Modify: `lib/data/sync/outbox_dao.dart:63` (nuovo `clearAll()` dopo `remove`)
- Modify: `lib/ui/screens/profile/profile_screen.dart` — `_AccountSheetState.build` (la `Column` che oggi contiene il solo `profile-signout-row`, introdotta da E4.1) e la lista di import
- Modify: `lib/l10n/app_en.arb`, `lib/l10n/app_it.arb` (13 chiavi `accountDelete*`)
- Test: `test/data/account_deletion_test.dart`, `test/ui/profile_paywall_test.dart`
**Interfaces:**
- Consumes: endpoint di E9.3 `POST /functions/v1/delete-account`, body `{"appleAuthorizationCode": "<codice>"|null}`, risposta `200 {"deleted":true,"appleRevoked":bool,"storageRemoved":{"tracks":n,"avatars":n}}` / `401` / `500`; `Future<void> signOutAction(WidgetRef ref)` e `_AccountSheet`/`_AccountSheetState` con `ValueKey('profile-signout-row')` (E4.1); `KitePreferences.clearOnboardingOwner()` e `AuthRepository.withAuthClient(AuthClient, {AppleCredentialGetter? getAppleCredential})` (E1.7); colonna Drift v3 `Sessions.publishedByUserId` (E1.1); `KiteLog.w/e(String tag, String message, {Object? error, StackTrace? stackTrace})` (E0.7); `AppLocalizations` + `lookupAppLocalizations(Locale)` (E7.1); `supabaseClientProvider`, `authRepositoryProvider`, `kiteDbProvider`, `preferencesProvider`.
- Produces: `enum AccountDeletionFailure { offline, unauthorized, server, network }`; `class AccountDeletionException implements Exception { const AccountDeletionException(this.failure, {this.status}); final AccountDeletionFailure failure; final int? status; }`; `class AccountDeletionResult { const AccountDeletionResult({required bool appleRevoked, required Map<String,int> storageRemoved}); factory AccountDeletionResult.fromJson(Map<String,dynamic>); }`; `AccountDeletionException mapFunctionException(FunctionException error)`; `abstract interface class DeleteAccountApi { Future<AccountDeletionResult> deleteAccount({required String? appleAuthorizationCode}); }` + `SupabaseDeleteAccountApi`; `final deleteAccountApiProvider = Provider<DeleteAccountApi?>`; `Future<AccountDeletionResult> deleteAccountAction(WidgetRef ref)`; `Future<bool> showDeleteAccountSheet(BuildContext, KiteColors)` e `class DeleteAccountSheet` (`lib/ui/screens/profile/delete_account_sheet.dart`); `AuthRepository.requestAppleAuthorizationCode()`; `SessionDao.forgetRemoteState()`; `OutboxDao.clearAll()`; keys `profile-delete-account-row`, `delete-account-confirm-field`, `delete-account-confirm-button`, `delete-account-close-button`; chiavi ARB `accountDelete*`. E9.5 non tocca nulla di questo; E11 cita la voce nel questionario App Store ("Account Deletion: in-app").

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/account_deletion_test.dart` (test puro, nessun widget, nessuna rete):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/account_deletion.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('AccountDeletionResult.fromJson', () {
    test('legge appleRevoked e i contatori per bucket', () {
      final AccountDeletionResult result = AccountDeletionResult.fromJson(const {
        'deleted': true,
        'appleRevoked': true,
        'storageRemoved': {'tracks': 12, 'avatars': 1},
      });
      expect(result.appleRevoked, isTrue);
      expect(result.storageRemoved['tracks'], 12);
      expect(result.storageRemoved['avatars'], 1);
    });

    test('campi assenti o di tipo sbagliato non diventano numeri inventati', () {
      final AccountDeletionResult result =
          AccountDeletionResult.fromJson(const {'deleted': true});
      // Data honesty: nessun conteggio → mappa vuota, mai zeri finti.
      expect(result.appleRevoked, isFalse);
      expect(result.storageRemoved, isEmpty);

      final AccountDeletionResult broken = AccountDeletionResult.fromJson(const {
        'appleRevoked': 'yes',
        'storageRemoved': ['tracks'],
      });
      expect(broken.appleRevoked, isFalse);
      expect(broken.storageRemoved, isEmpty);
    });

    test('un 200 senza deleted:true non è una cancellazione', () {
      expect(
        () => AccountDeletionResult.fromJson(const {'deleted': false}),
        throwsA(isA<AccountDeletionException>().having(
          (AccountDeletionException e) => e.failure,
          'failure',
          AccountDeletionFailure.server,
        )),
      );
    });
  });

  group('mapFunctionException', () {
    test('401 → unauthorized (sessione scaduta, niente da riprovare a vuoto)', () {
      final AccountDeletionException mapped =
          mapFunctionException(const FunctionsHttpException(status: 401));
      expect(mapped.failure, AccountDeletionFailure.unauthorized);
      expect(mapped.status, 401);
    });

    test('500 → server', () {
      expect(
        mapFunctionException(const FunctionsHttpException(status: 500)).failure,
        AccountDeletionFailure.server,
      );
    });

    test('errore di trasporto (status 0) → network', () {
      final AccountDeletionException mapped =
          mapFunctionException(const FunctionsFetchException(details: 'socket'));
      expect(mapped.failure, AccountDeletionFailure.network);
      expect(mapped.status, 0);
    });
  });
}
```

`test/ui/profile_paywall_test.dart` — in cima aggiungi gli import:

```dart
// `show Value`: `package:drift/drift.dart` esporta anche `Column`, che in un
// widget test collide con quella di Flutter.
import 'package:drift/drift.dart' show Value;
import 'package:kite/data/remote/account_deletion.dart';
import 'package:kite/data/sync/outbox_dao.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
```

e, accanto a `_FakeProfileApi` (classe top-level), la fake della function e il credential fisso:

```dart
/// Fake della Edge Function `delete-account`: registra il codice Apple
/// ricevuto e restituisce l'esito che il test vuole verificare.
class _FakeDeleteAccountApi implements DeleteAccountApi {
  _FakeDeleteAccountApi({this.result = const AccountDeletionResult(appleRevoked: true, storageRemoved: {'tracks': 2, 'avatars': 1}), this.error});

  final AccountDeletionResult result;
  final AccountDeletionException? error;

  int calls = 0;
  String? lastAppleAuthorizationCode;

  @override
  Future<AccountDeletionResult> deleteAccount({required String? appleAuthorizationCode}) async {
    calls += 1;
    lastAppleAuthorizationCode = appleAuthorizationCode;
    final AccountDeletionException? failure = error;
    if (failure != null) throw failure;
    return result;
  }
}

const AuthorizationCredentialAppleID _fakeAppleCredential = AuthorizationCredentialAppleID(
  userIdentifier: 'apple-uid',
  givenName: null,
  familyName: null,
  authorizationCode: 'fresh-code',
  email: null,
  identityToken: 'id-token',
  state: null,
);

/// Override "utente collegato con seam Apple iniettato": la sheet di
/// cancellazione chiede un authorization code fresco prima di chiamare la
/// function, e in un widget test il plugin nativo non esiste.
List<Override> _signedInWithAppleSeam(User user) => [
  authRepositoryProvider.overrideWithValue(
    AuthRepository.withAuthClient(
      _FakeAuthClient(user),
      getAppleCredential: ({required String nonce}) async => _fakeAppleCredential,
    ),
  ),
];
```

e il gruppo di test nuovo, in coda al file:

```dart
  group('Elimina account (N140/N237)', () {
    late KiteDb db;
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));

    setUp(() {
      db = KiteDb(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('la sheet account offre la cancellazione e la conferma digitata la abilita', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      final _FakeDeleteAccountApi api = _FakeDeleteAccountApi();
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          ..._signedInWithAppleSeam(_fakeUser('u1')),
          deleteAccountApiProvider.overrideWithValue(api),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-delete-account-row')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile-delete-account-row')));
      await tester.pumpAndSettle();

      // Nessun tap distratto: finché la parola non è esatta il bottone è
      // disabilitato (App Store 5.1.1(v) chiede una conferma esplicita).
      final Finder confirm = find.byKey(const ValueKey('delete-account-confirm-button'));
      expect(tester.widget<KitePrimaryButton>(confirm).onPressed, isNull);

      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), 'elimin');
      await tester.pump();
      expect(tester.widget<KitePrimaryButton>(confirm).onPressed, isNull);
      expect(api.calls, 0);

      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), l10n.accountDeleteConfirmWord);
      await tester.pump();
      expect(tester.widget<KitePrimaryButton>(confirm).onPressed, isNotNull);

      await _settle(tester);
    });

    testWidgets('conferma: chiama la function col codice Apple fresco, ripulisce lo stato locale e resta onesta sull esito', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await prefs.setOnboardingOwnerUid('u1');
      await _insertSession(
        db,
        id: 'published-1',
        sport: Sport.wing,
        startedAt: DateTime.now().subtract(const Duration(days: 2)),
        durationS: 3600,
        maxSpeedMs: 10,
      );
      await (db.update(db.sessions)..where((t) => t.id.equals('published-1'))).write(
        SessionsCompanion(
          syncStatus: const Value('synced'),
          publishedAt: Value(DateTime.now()),
          publishedByUserId: const Value('u1'),
        ),
      );
      await OutboxDao(db).enqueue(kind: 'publish_session', refId: 'published-1', now: DateTime.now(), userId: 'u1');

      final _FakeDeleteAccountApi api = _FakeDeleteAccountApi(
        result: const AccountDeletionResult(appleRevoked: false, storageRemoved: {'tracks': 1, 'avatars': 0}),
      );
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          ..._signedInWithAppleSeam(_fakeUser('u1')),
          deleteAccountApiProvider.overrideWithValue(api),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-delete-account-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), l10n.accountDeleteConfirmWord);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm-button')));
      await tester.pumpAndSettle();

      expect(api.calls, 1);
      expect(api.lastAppleAuthorizationCode, 'fresh-code');

      // Le sessioni NON spariscono dal telefono: sparisce solo lo stato
      // remoto, che non ha più un account a cui riferirsi.
      final SessionRow row = (await db.sessionDao.sessionById('published-1'))!;
      expect(row.syncStatus, 'local');
      expect(row.publishedAt, isNull);
      expect(row.publishedByUserId, isNull);
      expect(await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1))), isEmpty);
      expect(prefs.onboardingOwnerUid, isNull);

      // Revoca Apple fallita lato server → lo diciamo, non lo nascondiamo.
      expect(find.text(l10n.accountDeleteDone), findsOneWidget);
      expect(find.text(l10n.accountDeleteAppleNotRevoked), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('delete-account-close-button')));
      await tester.pumpAndSettle();
      expect(find.byType(DeleteAccountSheet), findsNothing);

      await _settle(tester);
    });

    testWidgets('errore del server: messaggio esplicito e nessuna pulizia locale', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await prefs.setOnboardingOwnerUid('u1');
      final _FakeDeleteAccountApi api = _FakeDeleteAccountApi(
        error: const AccountDeletionException(AccountDeletionFailure.server, status: 500),
      );
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          ..._signedInWithAppleSeam(_fakeUser('u1')),
          deleteAccountApiProvider.overrideWithValue(api),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-delete-account-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), l10n.accountDeleteConfirmWord);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm-button')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.accountDeleteErrorRetry), findsOneWidget);
      expect(find.text(l10n.accountDeleteDone), findsNothing);
      // L'account esiste ancora: guai a ripulire il telefono.
      expect(prefs.onboardingOwnerUid, 'u1');

      await _settle(tester);
    });

    testWidgets('offline: la cancellazione non parte e lo dice', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      // Nessun override di deleteAccountApiProvider: senza backend è `null`
      // (stesso contratto offline-first di ogni superficie remota).
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: _signedInWithAppleSeam(_fakeUser('u1'))),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-delete-account-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), l10n.accountDeleteConfirmWord);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm-button')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.accountDeleteErrorOffline), findsOneWidget);

      await _settle(tester);
    });
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/data/account_deletion_test.dart test/ui/profile_paywall_test.dart
```

Atteso: `Error: Couldn't resolve the package 'kite' … lib/data/remote/account_deletion.dart` (il file non esiste) e, una volta creato, `The getter 'accountDeleteConfirmWord' isn't defined for the class 'AppLocalizations'` / `Found 0 widgets with key [<'profile-delete-account-row'>]`.

- [ ] **Step 3: Implementazione minima**

`lib/data/remote/account_deletion.dart` (nuovo):

```dart
/// Cancellazione dell'account dall'app (App Store Review 5.1.1(v), art. 17
/// GDPR). Il lavoro vero lo fa la Edge Function `delete-account` (E9.3): qui
/// c'è solo il client, la traduzione degli errori in qualcosa di mostrabile e
/// la pulizia dello stato locale *dopo* che il server ha confermato.
///
/// Regola non negoziabile: nessuna riga locale viene toccata prima di un
/// `200 {"deleted": true}`. Un errore di rete a metà non deve lasciare il
/// telefono "ripulito" con l'account ancora vivo sul server.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../db.dart';
import '../providers.dart';
import '../sync/outbox_dao.dart';
import 'auth_actions.dart';
import 'auth_repository.dart';
import 'supabase_providers.dart';

enum AccountDeletionFailure {
  /// Backend non configurato, nessuna connessione, o nessun utente collegato.
  offline,

  /// 401: il JWT non è più valido (sessione scaduta o già revocata).
  unauthorized,

  /// La function ha risposto ma non ha cancellato (5xx, o `deleted != true`).
  server,

  /// La richiesta non è mai arrivata a destinazione.
  network,
}

class AccountDeletionException implements Exception {
  const AccountDeletionException(this.failure, {this.status});

  final AccountDeletionFailure failure;

  /// Status HTTP quando esiste (`0` per un errore di trasporto), `null` se
  /// la richiesta non è nemmeno partita.
  final int? status;

  @override
  String toString() => 'AccountDeletionException($failure, status: $status)';
}

/// Esito riportato dalla function. [appleRevoked] `false` non è un errore:
/// la cancellazione è comunque avvenuta, ma la UI deve dirlo all'utente
/// invece di far finta che Apple sia stata avvisata (data honesty).
class AccountDeletionResult {
  const AccountDeletionResult({
    required this.appleRevoked,
    required this.storageRemoved,
  });

  final bool appleRevoked;

  /// `{'tracks': n, 'avatars': m}`. Vuota se la function non l'ha riportato:
  /// nessun conteggio inventato.
  final Map<String, int> storageRemoved;

  factory AccountDeletionResult.fromJson(Map<String, dynamic> json) {
    if (json['deleted'] != true) {
      throw const AccountDeletionException(AccountDeletionFailure.server);
    }
    final Map<String, int> removed = <String, int>{};
    final Object? raw = json['storageRemoved'];
    if (raw is Map) {
      raw.forEach((Object? key, Object? value) {
        if (key is String && value is int) removed[key] = value;
      });
    }
    return AccountDeletionResult(
      appleRevoked: json['appleRevoked'] == true,
      storageRemoved: Map<String, int>.unmodifiable(removed),
    );
  }
}

/// `functions.invoke` lancia [FunctionsHttpException] su non-2xx e
/// [FunctionsFetchException] (status 0) se la richiesta non parte: una sola
/// mappatura, testata, invece di `if (e.toString().contains(...))` sparsi.
AccountDeletionException mapFunctionException(FunctionException error) {
  if (error is FunctionsFetchException) {
    return AccountDeletionException(AccountDeletionFailure.network, status: error.status);
  }
  if (error.status == 401 || error.status == 403) {
    return AccountDeletionException(AccountDeletionFailure.unauthorized, status: error.status);
  }
  return AccountDeletionException(AccountDeletionFailure.server, status: error.status);
}

/// Contratto agnostico rispetto alla rete (stessa divisione di
/// `WeatherApi`/`SupabaseWeatherApi`): i widget test iniettano una fake, senza
/// mai toccare `supabase_flutter`.
abstract interface class DeleteAccountApi {
  Future<AccountDeletionResult> deleteAccount({required String? appleAuthorizationCode});
}

class SupabaseDeleteAccountApi implements DeleteAccountApi {
  SupabaseDeleteAccountApi(this._client);

  final SupabaseClient _client;

  @override
  Future<AccountDeletionResult> deleteAccount({required String? appleAuthorizationCode}) async {
    final FunctionResponse response;
    try {
      response = await _client.functions.invoke(
        'delete-account',
        body: <String, dynamic>{'appleAuthorizationCode': appleAuthorizationCode},
      );
    } on FunctionException catch (e, st) {
      KiteLog.w('account', 'delete-account ha risposto con errore', error: e, stackTrace: st);
      throw mapFunctionException(e);
    }
    final Object? data = response.data;
    if (data is! Map<String, dynamic>) {
      KiteLog.e('account', 'delete-account: corpo inatteso (${data.runtimeType})');
      throw const AccountDeletionException(AccountDeletionFailure.server, status: 200);
    }
    return AccountDeletionResult.fromJson(data);
  }
}

/// `null` quando [supabaseClientProvider] è `null` — stesso contratto
/// offline-first di ogni altra superficie remota.
final deleteAccountApiProvider = Provider<DeleteAccountApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseDeleteAccountApi(client);
});

/// Ordine: codice Apple fresco (best effort) → function → pulizia locale →
/// signOut. Lancia [AccountDeletionException] finché l'account esiste ancora;
/// una volta che la function ha risposto `deleted: true` non lancia più:
/// ogni fallimento successivo è locale, viene loggato e non può trasformarsi
/// in un "non è stato cancellato" falso.
Future<AccountDeletionResult> deleteAccountAction(WidgetRef ref) async {
  final DeleteAccountApi? api = ref.read(deleteAccountApiProvider);
  final AuthRepository? auth = ref.read(authRepositoryProvider);
  if (api == null || auth == null || auth.currentUser == null) {
    throw const AccountDeletionException(AccountDeletionFailure.offline);
  }

  // Apple accetta solo un authorization code fresco (quello del login è già
  // stato consumato da Supabase). Se l'utente annulla la sheet Apple, o il
  // dispositivo non la offre, si procede comunque: la function risponderà
  // `appleRevoked: false` e la UI lo dirà.
  String? appleAuthorizationCode;
  try {
    appleAuthorizationCode = await auth.requestAppleAuthorizationCode();
  } catch (e, st) {
    KiteLog.w('account', 'authorization code Apple non ottenuto: la revoca sarà saltata', error: e, stackTrace: st);
  }

  final AccountDeletionResult result =
      await api.deleteAccount(appleAuthorizationCode: appleAuthorizationCode);

  // Da qui in poi l'account remoto non esiste più.
  final KiteDb db = ref.read(kiteDbProvider);
  try {
    await db.sessionDao.forgetRemoteState();
    await OutboxDao(db).clearAll();
    await ref.read(preferencesProvider).clearOnboardingOwner();
  } catch (e, st) {
    KiteLog.e('account', 'pulizia locale dopo la cancellazione non riuscita', error: e, stackTrace: st);
  }
  try {
    await signOutAction(ref);
  } catch (e, st) {
    // GoTrue può rispondere 403 al signOut di un utente appena cancellato:
    // la sessione locale è comunque inutilizzabile, non è un errore da
    // mostrare all'utente.
    KiteLog.w('account', 'signOut dopo la cancellazione non riuscito', error: e, stackTrace: st);
  }
  return result;
}
```

`lib/data/remote/auth_repository.dart` — dopo `signInWithApple()` (prima di `signOut()`):

```dart
  /// Authorization code Apple **fresco**, usato solo dalla cancellazione
  /// account: `POST /auth/revoke` di Apple lo esige, e quello ottenuto al
  /// login è già stato consumato da Supabase. Passa dallo stesso seam
  /// [AppleCredentialGetter] di [signInWithApple], quindi i test lo
  /// iniettano senza toccare il plugin nativo. Lancia
  /// [SignInWithAppleAuthorizationException] se l'utente annulla: il
  /// chiamante lo tratta come "revoca non possibile", mai come "non
  /// cancellare".
  Future<String> requestAppleAuthorizationCode() async {
    final AuthorizationCredentialAppleID credential =
        await _getAppleCredential(nonce: hashNonce(generateRawNonce()));
    return credential.authorizationCode;
  }
```

`lib/data/session_dao.dart` — in coda alla classe `SessionDao`:

```dart
  /// Dopo la cancellazione dell'account: le sessioni registrate restano sul
  /// telefono (sono dati dell'utente, e il tracking funziona senza login,
  /// spec §8), ma perdono ogni riferimento a una pubblicazione che sul
  /// server non esiste più. Ritorna il numero di righe aggiornate.
  Future<int> forgetRemoteState() => update(sessions).write(
        const SessionsCompanion(
          syncStatus: Value('local'),
          publishedAt: Value(null),
          publishedByUserId: Value(null),
        ),
      );
```

`lib/data/sync/outbox_dao.dart` — dopo `remove(int id)`:

```dart
  /// Svuota la coda. Unico chiamante: la cancellazione account — ogni entry
  /// punta a un utente che non esiste più, ritentarla produrrebbe solo 401.
  Future<int> clearAll() => delete(syncOutbox).go();
```

`lib/ui/screens/profile/delete_account_sheet.dart` (nuovo):

```dart
/// Sheet di conferma della cancellazione account (N140/N237). Tre stati:
/// conferma (richiede di digitare una parola esatta), in volo, esito.
/// Nessuna scorciatoia: il bottone distruttivo resta disabilitato finché la
/// parola non coincide, e l'esito riporta anche la revoca Apple fallita.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kite_log.dart';
import '../../../data/remote/account_deletion.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/mono_label.dart';

/// `true` se l'account è stato cancellato (il chiamante chiude anche la
/// sheet account sottostante), `false` in ogni altro caso.
Future<bool> showDeleteAccountSheet(BuildContext context, KiteColors colors) async {
  final bool? deleted = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: colors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => DeleteAccountSheet(colors: colors),
  );
  return deleted ?? false;
}

class DeleteAccountSheet extends ConsumerStatefulWidget {
  const DeleteAccountSheet({super.key, required this.colors});

  final KiteColors colors;

  @override
  ConsumerState<DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends ConsumerState<DeleteAccountSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _busy = false;
  AccountDeletionFailure? _failure;
  AccountDeletionResult? _result;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _confirmed(AppLocalizations l10n) =>
      _controller.text.trim().toUpperCase() == l10n.accountDeleteConfirmWord.toUpperCase();

  Future<void> _delete() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final AccountDeletionResult result = await deleteAccountAction(ref);
      if (mounted) setState(() => _result = result);
    } on AccountDeletionException catch (e, st) {
      KiteLog.w('account', 'cancellazione account non riuscita (${e.failure})', error: e, stackTrace: st);
      if (mounted) setState(() => _failure = e.failure);
    } catch (e, st) {
      KiteLog.e('account', 'cancellazione account: errore inatteso', error: e, stackTrace: st);
      if (mounted) setState(() => _failure = AccountDeletionFailure.server);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _errorMessage(AppLocalizations l10n, AccountDeletionFailure failure) {
    switch (failure) {
      case AccountDeletionFailure.offline:
      case AccountDeletionFailure.network:
        return l10n.accountDeleteErrorOffline;
      case AccountDeletionFailure.unauthorized:
        return l10n.accountDeleteErrorSession;
      case AccountDeletionFailure.server:
        return l10n.accountDeleteErrorRetry;
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = widget.colors;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AccountDeletionResult? result = _result;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: result == null
              ? _confirmView(colors, l10n)
              : _doneView(colors, l10n, result),
        ),
      ),
    );
  }

  List<Widget> _confirmView(KiteColors colors, AppLocalizations l10n) {
    final AccountDeletionFailure? failure = _failure;
    return [
      Text(l10n.accountDeleteTitle, style: KiteText.titleSm(color: colors.textPrimary)),
      const SizedBox(height: KiteSpacing.s3),
      Text(l10n.accountDeleteBody, style: KiteText.body(color: colors.textSecondary)),
      const SizedBox(height: KiteSpacing.s3),
      Text(l10n.accountDeleteKeepsLocal, style: KiteText.note(color: colors.textTertiary)),
      const SizedBox(height: KiteSpacing.s5),
      MonoLabel(l10n.accountDeleteConfirmPrompt(l10n.accountDeleteConfirmWord), color: colors.textTertiary),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          border: Border.all(color: colors.hairline),
          borderRadius: BorderRadius.circular(KiteRadii.r2),
        ),
        child: TextField(
          key: const ValueKey('delete-account-confirm-field'),
          controller: _controller,
          enabled: !_busy,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          onChanged: (_) => setState(() {}),
          style: TextStyle(fontFamily: 'IBMPlexMono', fontSize: 13.5, color: colors.textPrimary),
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 13),
            border: InputBorder.none,
          ),
        ),
      ),
      if (failure != null) ...[
        const SizedBox(height: KiteSpacing.s3),
        Text(_errorMessage(l10n, failure), style: KiteText.note(color: colors.alert)),
      ],
      const SizedBox(height: KiteSpacing.s5),
      KitePrimaryButton(
        key: const ValueKey('delete-account-confirm-button'),
        colors: colors,
        label: _busy ? l10n.accountDeleteBusy : l10n.accountDeleteButton,
        onPressed: (_busy || !_confirmed(l10n)) ? null : _delete,
      ),
    ];
  }

  List<Widget> _doneView(KiteColors colors, AppLocalizations l10n, AccountDeletionResult result) {
    return [
      Text(l10n.accountDeleteDone, style: KiteText.titleSm(color: colors.textPrimary)),
      const SizedBox(height: KiteSpacing.s3),
      Text(l10n.accountDeleteDoneBody, style: KiteText.body(color: colors.textSecondary)),
      if (!result.appleRevoked) ...[
        const SizedBox(height: KiteSpacing.s3),
        Text(l10n.accountDeleteAppleNotRevoked, style: KiteText.note(color: colors.alert)),
      ],
      const SizedBox(height: KiteSpacing.s5),
      KitePrimaryButton(
        key: const ValueKey('delete-account-close-button'),
        colors: colors,
        label: l10n.accountDeleteClose,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ];
  }
}
```

`lib/ui/screens/profile/profile_screen.dart` — import nuovo:

```dart
import 'delete_account_sheet.dart';
```

e, dentro `_AccountSheetState.build` (E4.1), subito **dopo** il blocco `Semantics`/`InkWell` con `key: const ValueKey('profile-signout-row')`, la seconda voce della stessa sheet:

```dart
            Container(height: 1, color: colors.hairlineSubtle),
            Semantics(
              button: true,
              label: AppLocalizations.of(context).accountDeleteRow,
              child: InkWell(
                key: const ValueKey('profile-delete-account-row'),
                onTap: _busy
                    ? null
                    : () async {
                        final bool deleted = await showDeleteAccountSheet(context, colors);
                        if (deleted && mounted) Navigator.of(context).pop();
                      },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    AppLocalizations.of(context).accountDeleteRow,
                    style: TextStyle(
                      fontFamily: 'Archivo',
                      fontWeight: FontWeight.w500,
                      fontSize: 13.5,
                      color: colors.alert,
                    ),
                  ),
                ),
              ),
            ),
```

(l'import `package:kite/l10n/app_localizations.dart` è già nel file da E7.)

`lib/l10n/app_en.arb` — 13 chiavi nuove (template, con `@`-metadata):

```json
  "accountDeleteRow": "Delete account",
  "@accountDeleteRow": { "description": "Destructive row in the account sheet" },
  "accountDeleteTitle": "Delete account",
  "@accountDeleteTitle": { "description": "Title of the delete-account confirmation sheet" },
  "accountDeleteBody": "This removes your profile, published sessions, tracks, profile picture, comments and reactions from our servers, and revokes Sign in with Apple. It cannot be undone.",
  "@accountDeleteBody": { "description": "What deleting the account removes" },
  "accountDeleteKeepsLocal": "The sessions recorded on this iPhone stay on this iPhone.",
  "@accountDeleteKeepsLocal": { "description": "Reassurance: local sessions are not wiped" },
  "accountDeleteConfirmWord": "DELETE",
  "@accountDeleteConfirmWord": { "description": "Word the user must type to confirm; uppercase, no spaces" },
  "accountDeleteConfirmPrompt": "Type {word} to confirm",
  "@accountDeleteConfirmPrompt": { "description": "Label above the confirmation field", "placeholders": { "word": { "type": "String" } } },
  "accountDeleteButton": "Delete my account",
  "@accountDeleteButton": { "description": "Destructive confirmation button" },
  "accountDeleteBusy": "Deleting…",
  "@accountDeleteBusy": { "description": "Label of the confirmation button while the request is in flight" },
  "accountDeleteDone": "Account deleted.",
  "@accountDeleteDone": { "description": "Title of the success state" },
  "accountDeleteDoneBody": "Your account and everything published with it are gone from our servers. You can keep recording sessions without an account.",
  "@accountDeleteDoneBody": { "description": "Body of the success state" },
  "accountDeleteAppleNotRevoked": "We could not revoke Sign in with Apple. Remove Kite yourself in Settings › your name › Sign in with Apple.",
  "@accountDeleteAppleNotRevoked": { "description": "Shown when the server reports appleRevoked: false" },
  "accountDeleteErrorOffline": "You need a connection to delete your account. Nothing was deleted.",
  "@accountDeleteErrorOffline": { "description": "Error: offline or transport failure" },
  "accountDeleteErrorSession": "Your session has expired. Sign in again, then retry.",
  "@accountDeleteErrorSession": { "description": "Error: 401/403 from the Edge Function" },
  "accountDeleteErrorRetry": "Deletion failed. Nothing was deleted — please try again.",
  "@accountDeleteErrorRetry": { "description": "Error: the server did not delete the account" },
  "accountDeleteClose": "Close",
  "@accountDeleteClose": { "description": "Button that dismisses the success state" },
```

`lib/l10n/app_it.arb` — le stesse chiavi (senza `@`, come le altre traduzioni):

```json
  "accountDeleteRow": "Elimina account",
  "accountDeleteTitle": "Elimina account",
  "accountDeleteBody": "Rimuove dai nostri server profilo, sessioni pubblicate, tracce, immagine del profilo, commenti e reazioni, e revoca l'accesso Sign in with Apple. Non si può annullare.",
  "accountDeleteKeepsLocal": "Le sessioni registrate su questo iPhone restano su questo iPhone.",
  "accountDeleteConfirmWord": "ELIMINA",
  "accountDeleteConfirmPrompt": "Scrivi {word} per confermare",
  "accountDeleteButton": "Elimina il mio account",
  "accountDeleteBusy": "Eliminazione…",
  "accountDeleteDone": "Account eliminato.",
  "accountDeleteDoneBody": "Il tuo account e tutto ciò che avevi pubblicato non sono più sui nostri server. Puoi continuare a registrare sessioni senza account.",
  "accountDeleteAppleNotRevoked": "Non siamo riusciti a revocare Sign in with Apple. Rimuovi Kite da Impostazioni › il tuo nome › Accedi con Apple.",
  "accountDeleteErrorOffline": "Serve una connessione per eliminare l'account. Non è stato cancellato nulla.",
  "accountDeleteErrorSession": "La sessione è scaduta. Accedi di nuovo e riprova.",
  "accountDeleteErrorRetry": "Eliminazione non riuscita. Non è stato cancellato nulla: riprova.",
  "accountDeleteClose": "Chiudi",
```

> Il footer del Profilo resta quello di E5.3/E7 (`kFootnoteBody`, "Sessions are stored on this device."): E4.1 ha già tolto la promessa falsa e la cancellazione è ora una voce raggiungibile in due tap dal Profilo. Non si rimette una frase nel footnote: la funzione va trovata dove si agisce, non promessa in una nota.

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/data/account_deletion_test.dart test/ui/profile_paywall_test.dart test/l10n/arb_parity_test.dart
flutter analyze
flutter test
```

Atteso: 8 test nuovi verdi (4 unit + 4 widget), parità ARB verde, 0 issue, suite completa verde. Verifica end-to-end sul device Ad Hoc (dopo il deploy di E9.3): Profilo → riga account → *Elimina account* → digita `ELIMINA` → Face ID/Apple sheet → esito; poi

```bash
tool/db.sh psql -c "select count(*) from public.profiles where id = '<UID_DI_PROVA>'"
```

Atteso: `0`, l'app torna in stato ospite e le sessioni locali sono ancora in History con badge "solo su questo telefono".

- [ ] **Step 5: Commit**

```bash
git add lib/data/remote/account_deletion.dart lib/data/remote/auth_repository.dart \
        lib/data/session_dao.dart lib/data/sync/outbox_dao.dart \
        lib/ui/screens/profile/delete_account_sheet.dart lib/ui/screens/profile/profile_screen.dart \
        lib/l10n/app_en.arb lib/l10n/app_it.arb \
        test/data/account_deletion_test.dart test/ui/profile_paywall_test.dart
git commit -m "feat(account): cancellazione account in-app con conferma digitata, revoca Apple e pulizia locale (N140, N237)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E9.5: Privacy, termini e supporto raggiungibili dall'app

**Chiude:** A76, N63
**Files:**
- Modify: `pubspec.yaml:33-51` (dependencies: `url_launcher`), `pubspec.lock`, `ios/Podfile.lock`
- Modify: `lib/config/legal_urls.dart` (nuovo getter `published`)
- Create: `lib/data/support_providers.dart`
- Create: `lib/ui/foundation/widgets/legal_links.dart`
- Modify: `lib/data/sync/outbox_dao.dart` (nuovo `count()` dopo `clearAll()` di E9.4)
- Modify: `lib/ui/screens/profile/profile_screen.dart` — `_SettingsCard.build` (la lista `rows`, `ConsumerWidget` da E4.2) e la lista di import
- Modify: `lib/l10n/app_en.arb`, `lib/l10n/app_it.arb` (14 chiavi `profileLegalRow`/`profileSupportRow`/`legal*`/`support*`)
- Create: `test/ui/legal_links_test.dart`
- Test: `test/ui/legal_links_test.dart`, `test/ui/profile_paywall_test.dart`
**Interfaces:**
- Consumes: `LegalUrls.baseUrl/privacy/terms/support/supportEmail/lastUpdated` (E9.1); `_SettingsRow({required colors, required label, String? subtitle, String? trailingText, VoidCallback? onTap, bool showChevron = true})` e `_SettingsCard extends ConsumerWidget` (E5.3 + E4.2); `appVersionLabelProvider` (E5.3); `kiteDbProvider`, `OutboxDao` (E1); `AppLocalizations` (E7.1); `KiteLog` (E0.7).
- Produces: `typedef UrlOpener = Future<bool> Function(Uri url)`; `final urlOpenerProvider = Provider<UrlOpener>`; `Future<void> openExternal(BuildContext, WidgetRef, Uri)`; `Uri buildSupportMailto({required String email, required String subject, required String body})`; `class LegalLinksRow extends ConsumerWidget { const LegalLinksRow({required KiteColors colors}); }`; `Future<void> showLegalSheet(BuildContext, KiteColors)`; `Future<void> showSupportSheet(BuildContext, KiteColors)`; `final supportDiagnosticsProvider = FutureProvider<String>`; `OutboxDao.count()`; keys `profile-legal-row`, `profile-support-row`, `legal-link-privacy`, `legal-link-terms`, `support-email-button`, `support-faq-link`. E9.6 monta `LegalLinksRow` nella login sheet; E11 riusa `LegalUrls` per i campi di App Store Connect.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/legal_links_test.dart` (test puro sulla costruzione del mailto — nessun widget, nessun canale di piattaforma):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/config/legal_urls.dart';
import 'package:kite/ui/foundation/widgets/legal_links.dart';

void main() {
  group('buildSupportMailto', () {
    test('produce un mailto con oggetto e corpo percent-encoded', () {
      final Uri uri = buildSupportMailto(
        email: 'support@example.com',
        subject: 'Kite — supporto',
        body: 'Ciao,\nnon vedo la sessione di ieri.\n\n---\nKite v1.0.0 (3)',
      );
      expect(uri.scheme, 'mailto');
      expect(uri.path, 'support@example.com');
      // Uri.decodeComponent riporta esattamente ciò che l'utente vedrà
      // aprendo Mail: nessun `+` al posto degli spazi, nessun a-capo perso.
      expect(uri.queryParameters['subject'], 'Kite — supporto');
      expect(uri.queryParameters['body'], contains('non vedo la sessione di ieri.'));
      expect(uri.queryParameters['body'], contains('Kite v1.0.0 (3)'));
      expect(uri.toString(), isNot(contains(' ')));
      expect(uri.toString(), isNot(contains('+')));
    });

    test('il default punta all indirizzo pubblicato nelle pagine legali', () {
      final Uri uri = buildSupportMailto(
        email: LegalUrls.supportEmail,
        subject: 'x',
        body: 'y',
      );
      expect(uri.path, LegalUrls.supportEmail);
    });
  });

  test('LegalUrls.published è vero quando c è una base url', () {
    expect(LegalUrls.published, LegalUrls.baseUrl.isNotEmpty);
  });
}
```

`test/ui/profile_paywall_test.dart` — import nuovi:

```dart
import 'package:kite/config/legal_urls.dart';
import 'package:kite/ui/foundation/widgets/legal_links.dart';
```

e il gruppo nuovo in coda al file:

```dart
  group('Privacy, termini e supporto (A76/N63)', () {
    late KiteDb db;
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));

    setUp(() {
      db = KiteDb(NativeDatabase.memory());
      PackageInfo.setMockInitialValues(
        appName: 'Kite',
        packageName: 'com.enzocorsiero.kite',
        version: '1.0.0',
        buildNumber: '3',
        buildSignature: '',
      );
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('la riga Privacy & termini apre i due documenti pubblicati', (tester) async {
      _useTallSurface(tester);
      final List<Uri> opened = <Uri>[];
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          urlOpenerProvider.overrideWithValue((Uri url) async {
            opened.add(url);
            return true;
          }),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-legal-row')));
      await tester.pumpAndSettle();

      expect(find.textContaining(LegalUrls.lastUpdated), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('legal-link-privacy')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('legal-link-terms')));
      await tester.pumpAndSettle();

      expect(opened, [LegalUrls.privacy, LegalUrls.terms]);

      await _settle(tester);
    });

    testWidgets('link che non si apre: lo diciamo con l URL, mai un tap muto', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          urlOpenerProvider.overrideWithValue((Uri url) async => false),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-legal-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('legal-link-privacy')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.legalOpenFailed(LegalUrls.privacy.toString())), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('la riga supporto dichiara i tempi di risposta e mostra la diagnostica che invia', (tester) async {
      _useTallSurface(tester);
      final List<Uri> opened = <Uri>[];
      final KitePreferences prefs = await _prefsWith({});
      await OutboxDao(db).enqueue(kind: 'publish_session', refId: 's1', now: DateTime.now(), userId: null);

      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          urlOpenerProvider.overrideWithValue((Uri url) async {
            opened.add(url);
            return true;
          }),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-support-row')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.supportReplyPolicy(LegalUrls.supportEmail)), findsOneWidget);
      // Data honesty: la diagnostica mostrata è quella davvero allegata —
      // versione reale (package_info) e coda reale (1 entry).
      expect(find.textContaining('v1.0.0 (3)'), findsOneWidget);
      expect(find.textContaining('queued sessions: 1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('support-email-button')));
      await tester.pumpAndSettle();

      expect(opened.single.scheme, 'mailto');
      expect(opened.single.path, LegalUrls.supportEmail);
      expect(opened.single.queryParameters['body'], contains('v1.0.0 (3)'));

      await tester.tap(find.byKey(const ValueKey('support-faq-link')));
      await tester.pumpAndSettle();
      expect(opened.last, LegalUrls.support);

      await _settle(tester);
    });
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/ui/legal_links_test.dart test/ui/profile_paywall_test.dart
```

Atteso: `Target of URI doesn't exist: 'package:kite/ui/foundation/widgets/legal_links.dart'`; creato il file, `Found 0 widgets with key [<'profile-legal-row'>]`.

- [ ] **Step 3: Implementazione minima**

`pubspec.yaml` (dependencies, dopo `image: ^4.9.1`): `url_launcher: ^6.3.2` (verificato oggi su pub.dev: latest 6.3.2, richiede Dart ≥3.6 / Flutter ≥3.27). Poi `flutter pub get` e `cd ios && pod install`.

`lib/config/legal_urls.dart` — in coda alla classe:

```dart
  /// `false` quando la build è stata compilata con
  /// `--dart-define=KITE_LEGAL_BASE_URL=` (pagine non ancora pubblicate):
  /// la UI mostra allora l'indirizzo e-mail invece di un link che darebbe
  /// 404. Mai un link legale che non porta da nessuna parte.
  static bool get published => baseUrl.isNotEmpty;
```

`lib/data/sync/outbox_dao.dart` — dopo `clearAll()`:

```dart
  /// Numero di operazioni ancora in coda. Usato solo dalla diagnostica
  /// allegata alle richieste di supporto.
  Future<int> count() async =>
      (await (selectOnly(syncOutbox)..addColumns([syncOutbox.id.count()]))
              .getSingle())
          .read(syncOutbox.id.count()) ??
      0;
```

`lib/data/support_providers.dart` (nuovo):

```dart
/// Diagnostica allegata alle richieste di supporto (N63). Tre informazioni
/// e basta — versione, sistema, sessioni ancora in coda di pubblicazione:
/// sono quelle che servono quasi sempre e nessuna è un identificativo
/// dell'utente. Sta in `data/` (non in `ui/`) perché non è copy: è un blocco
/// tecnico che viene incollato tale e quale nell'e-mail, in ogni lingua.
library;

import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_info_providers.dart';
import 'db.dart';
import 'providers.dart';
import 'sync/outbox_dao.dart';

final supportDiagnosticsProvider = FutureProvider<String>((ref) async {
  final String version = await ref.watch(appVersionLabelProvider.future);
  final KiteDb db = ref.watch(kiteDbProvider);
  final int queued = await OutboxDao(db).count();
  return 'Kite $version\n'
      '${Platform.operatingSystem} ${Platform.operatingSystemVersion}\n'
      'queued sessions: $queued';
});
```

`lib/ui/foundation/widgets/legal_links.dart` (nuovo):

```dart
/// Link legali e supporto: l'unico posto da cui l'app apre un URL esterno.
///
/// [urlOpenerProvider] è il seam: in produzione è `url_launcher`, nei test è
/// una funzione che registra gli URI (nessun canale di piattaforma in un
/// widget test). Se l'apertura fallisce lo diciamo mostrando l'URL, così
/// l'utente può copiarlo — mai un tap che non fa niente.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/legal_urls.dart';
import '../../../core/kite_log.dart';
import '../../../data/support_providers.dart';
import '../../../l10n/app_localizations.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_buttons.dart';
import 'kite_context.dart';
import 'mono_label.dart';

typedef UrlOpener = Future<bool> Function(Uri url);

Future<bool> _launchExternal(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

final urlOpenerProvider = Provider<UrlOpener>((ref) => _launchExternal);

/// `mailto:` con oggetto e corpo percent-encoded. Costruito a mano e non con
/// `Uri(queryParameters: …)`: quello codifica gli spazi come `+`, che Mail
/// mostra letteralmente dentro il testo.
Uri buildSupportMailto({
  required String email,
  required String subject,
  required String body,
}) {
  return Uri.parse(
    'mailto:$email'
    '?subject=${Uri.encodeComponent(subject)}'
    '&body=${Uri.encodeComponent(body)}',
  );
}

Future<void> openExternal(BuildContext context, WidgetRef ref, Uri url) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final AppLocalizations l10n = AppLocalizations.of(context);
  final KiteColors colors = context.kiteColors;
  bool ok = false;
  try {
    ok = await ref.read(urlOpenerProvider)(url);
  } catch (e, st) {
    KiteLog.w('legal', 'apertura di $url non riuscita', error: e, stackTrace: st);
  }
  if (ok) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(
          l10n.legalOpenFailed(url.toString()),
          style: KiteText.note(color: colors.textPrimary),
        ),
        backgroundColor: colors.bgRaised,
      ),
    );
}

/// Riga "Informativa · Termini" riusata dalla sheet del Profilo e dalla
/// login sheet (E9.6). Non renderizza nulla se i documenti non sono
/// pubblicati in questa build.
class LegalLinksRow extends ConsumerWidget {
  const LegalLinksRow({super.key, required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!LegalUrls.published) return const SizedBox.shrink();
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Wrap(
      spacing: KiteSpacing.s4,
      runSpacing: KiteSpacing.s2,
      children: [
        _LegalLink(
          key: const ValueKey('legal-link-privacy'),
          colors: colors,
          label: l10n.legalPrivacyLink,
          url: LegalUrls.privacy,
        ),
        _LegalLink(
          key: const ValueKey('legal-link-terms'),
          colors: colors,
          label: l10n.legalTermsLink,
          url: LegalUrls.terms,
        ),
      ],
    );
  }
}

class _LegalLink extends ConsumerWidget {
  const _LegalLink({super.key, required this.colors, required this.label, required this.url});

  final KiteColors colors;
  final String label;
  final Uri url;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Semantics(
      button: true,
      link: true,
      label: label,
      child: InkWell(
        onTap: () => openExternal(context, ref, url),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            style: KiteText.body(color: colors.textPrimary).copyWith(
              decoration: TextDecoration.underline,
              decorationColor: colors.hairlineStrong,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showLegalSheet(BuildContext context, KiteColors colors) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) {
      final AppLocalizations l10n = AppLocalizations.of(sheetContext);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KiteSpacing.s5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.legalSheetTitle, style: KiteText.titleSm(color: colors.textPrimary)),
              const SizedBox(height: KiteSpacing.s3),
              Text(
                l10n.legalUpdated(LegalUrls.lastUpdated),
                style: KiteText.note(color: colors.textTertiary),
              ),
              const SizedBox(height: KiteSpacing.s4),
              if (LegalUrls.published)
                LegalLinksRow(colors: colors)
              else
                Text(
                  l10n.legalUnavailable(LegalUrls.supportEmail),
                  style: KiteText.body(color: colors.textSecondary),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showSupportSheet(BuildContext context, KiteColors colors) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => _SupportSheet(colors: colors),
  );
}

class _SupportSheet extends ConsumerWidget {
  const _SupportSheet({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // `—` finché la diagnostica non è pronta (o se fallisce): mai un numero
    // di sessioni in coda inventato.
    final String diagnostics = ref.watch(supportDiagnosticsProvider).when(
          data: (String value) => value,
          loading: () => '—',
          error: (Object e, StackTrace st) => '—',
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.supportSheetTitle, style: KiteText.titleSm(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              l10n.supportReplyPolicy(LegalUrls.supportEmail),
              style: KiteText.body(color: colors.textSecondary),
            ),
            const SizedBox(height: KiteSpacing.s4),
            MonoLabel(l10n.supportDiagnosticsLabel, color: colors.textTertiary),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairlineSubtle),
                borderRadius: BorderRadius.circular(KiteRadii.r2),
              ),
              child: Text(
                diagnostics,
                style: TextStyle(fontFamily: 'IBMPlexMono', fontSize: 10.5, height: 1.5, color: colors.textSecondary),
              ),
            ),
            const SizedBox(height: KiteSpacing.s4),
            KitePrimaryButton(
              key: const ValueKey('support-email-button'),
              colors: colors,
              label: l10n.supportEmailButton,
              onPressed: () => openExternal(
                context,
                ref,
                buildSupportMailto(
                  email: LegalUrls.supportEmail,
                  subject: l10n.supportMailSubject,
                  body: '\n\n---\n$diagnostics',
                ),
              ),
            ),
            if (LegalUrls.published) ...[
              const SizedBox(height: KiteSpacing.s3),
              _LegalLink(
                key: const ValueKey('support-faq-link'),
                colors: colors,
                label: l10n.supportFaqLink,
                url: LegalUrls.support,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
```

`lib/ui/screens/profile/profile_screen.dart` — import `'../../foundation/widgets/legal_links.dart';` e, in coda alla lista `rows` di `_SettingsCard.build` (dopo la riga `Gear / Quiver`):

```dart
      _SettingsRow(
        key: const ValueKey('profile-legal-row'),
        colors: colors,
        label: l10n.profileLegalRow,
        onTap: () => showLegalSheet(context, colors),
      ),
      _SettingsRow(
        key: const ValueKey('profile-support-row'),
        colors: colors,
        label: l10n.profileSupportRow,
        subtitle: l10n.profileSupportSubtitle,
        onTap: () => showSupportSheet(context, colors),
      ),
```

(`final AppLocalizations l10n = AppLocalizations.of(context);` è già in cima a `_SettingsCard.build` da E7.5.)

`lib/l10n/app_en.arb` (template):

```json
  "profileLegalRow": "Privacy & terms",
  "@profileLegalRow": { "description": "Settings row opening the legal documents" },
  "profileSupportRow": "Help & support",
  "@profileSupportRow": { "description": "Settings row opening the support sheet" },
  "profileSupportSubtitle": "Write to us — we reply within 5 working days",
  "@profileSupportSubtitle": { "description": "Subtitle of the support settings row" },
  "legalSheetTitle": "Privacy & terms",
  "@legalSheetTitle": { "description": "Title of the legal sheet" },
  "legalUpdated": "Last updated {date}",
  "@legalUpdated": { "description": "Date the legal documents were last changed", "placeholders": { "date": { "type": "String" } } },
  "legalPrivacyLink": "Privacy policy",
  "@legalPrivacyLink": { "description": "Link to the privacy policy" },
  "legalTermsLink": "Terms of service",
  "@legalTermsLink": { "description": "Link to the terms of service" },
  "legalUnavailable": "The documents are not published in this build. Write to {email} and we will send them to you.",
  "@legalUnavailable": { "description": "Fallback when no legal base url was compiled in", "placeholders": { "email": { "type": "String" } } },
  "legalOpenFailed": "Could not open {url}",
  "@legalOpenFailed": { "description": "Snackbar shown when the system refuses to open a link", "placeholders": { "url": { "type": "String" } } },
  "supportSheetTitle": "Help & support",
  "@supportSheetTitle": { "description": "Title of the support sheet" },
  "supportReplyPolicy": "Write to {email}. We reply within 5 working days.",
  "@supportReplyPolicy": { "description": "Support contact and stated response time", "placeholders": { "email": { "type": "String" } } },
  "supportDiagnosticsLabel": "Sent with your message",
  "@supportDiagnosticsLabel": { "description": "Label above the diagnostics block" },
  "supportEmailButton": "Write to support",
  "@supportEmailButton": { "description": "Opens the mail app with a prefilled message" },
  "supportFaqLink": "Common issues",
  "@supportFaqLink": { "description": "Link to the support page" },
  "supportMailSubject": "Kite — support",
  "@supportMailSubject": { "description": "Subject line of the prefilled support e-mail" },
```

`lib/l10n/app_it.arb`:

```json
  "profileLegalRow": "Privacy e termini",
  "profileSupportRow": "Aiuto e supporto",
  "profileSupportSubtitle": "Scrivici — rispondiamo entro 5 giorni lavorativi",
  "legalSheetTitle": "Privacy e termini",
  "legalUpdated": "Ultimo aggiornamento {date}",
  "legalPrivacyLink": "Informativa sulla privacy",
  "legalTermsLink": "Termini di servizio",
  "legalUnavailable": "I documenti non sono pubblicati in questa build. Scrivi a {email} e te li mandiamo.",
  "legalOpenFailed": "Impossibile aprire {url}",
  "supportSheetTitle": "Aiuto e supporto",
  "supportReplyPolicy": "Scrivi a {email}. Rispondiamo entro 5 giorni lavorativi.",
  "supportDiagnosticsLabel": "Inviato insieme al messaggio",
  "supportEmailButton": "Scrivi al supporto",
  "supportFaqLink": "Problemi frequenti",
  "supportMailSubject": "Kite — supporto",
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/ui/legal_links_test.dart test/ui/profile_paywall_test.dart test/l10n/arb_parity_test.dart
flutter analyze
flutter test
cd ios && pod install
```

Atteso: 6 test nuovi verdi, parità ARB verde, 0 issue, suite completa verde, `Podfile.lock` con `url_launcher_ios`. Sul device Ad Hoc: Profilo → *Privacy e termini* apre Safari sulle pagine di E9.1; *Aiuto e supporto* apre Mail con oggetto e diagnostica precompilati.

- [ ] **Step 5: Commit**

```bash
git add pubspec.yaml pubspec.lock ios/Podfile.lock lib/config/legal_urls.dart \
        lib/data/support_providers.dart lib/data/sync/outbox_dao.dart \
        lib/ui/foundation/widgets/legal_links.dart lib/ui/screens/profile/profile_screen.dart \
        lib/l10n/app_en.arb lib/l10n/app_it.arb \
        test/ui/legal_links_test.dart test/ui/profile_paywall_test.dart
git commit -m "feat(profile): informativa, termini e supporto raggiungibili dall'app (A76, N63)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E9.6: Consenso, età minima e trasparenza su ciò che l'onboarding rende pubblico

**Chiude:** N243, N247
**Files:**
- Modify: `lib/data/providers.dart` (`KitePreferences`: 3 chiavi e 5 membri nuovi, in coda alla classe)
- Modify: `lib/ui/foundation/widgets/login_sheet.dart:18-30` (copy) e `:109-166` (`build` + gate del bottone Apple)
- Modify: `lib/data/community/profile_repository.dart:422-460` (`pushOnboardingProfileIfNeeded`) e `:629-652` (`profileBootstrapProvider`)
- Modify: `lib/l10n/app_en.arb`, `lib/l10n/app_it.arb` (8 chiavi `login*`)
- Test: `test/ui/login_sheet_test.dart`, `test/data/profile_repository_test.dart`
**Interfaces:**
- Consumes: colonne `public.profiles.consent_at` / `public.profiles.age_confirmed_at` (E9.2); `LegalLinksRow({required KiteColors colors})` (E9.5); `homeSpotIdProvider` e `spotInfoRealProvider(id)` (`lib/data/community/spot_repository.dart`); `KitePreferences.onboardingOwnerUid`/`setOnboardingOwnerUid` (E1.7); `KiteToggle({required colors, required value, required onChanged})`; `AppLocalizations`, `pumpLocalized`/`localizedApp` (E7.1); `KiteLog` (E0.7).
- Produces: `KitePreferences.consentAcceptedAt` / `ageConfirmedAt` (`DateTime?`), `setConsentAccepted(DateTime)`, `shareOnboardingProfile` (`bool`, default `true`), `setShareOnboardingProfile(bool)`; `ProfileRepository.pushOnboardingProfileIfNeeded({..., DateTime? consentAt, DateTime? ageConfirmedAt})`; keys `login-consent-check`, `login-share-toggle`; chiavi ARB `loginConsent*`/`loginShare*`. E11 cita l'età minima 16 nell'age rating della scheda App Store.

**Motivazione della soglia:** 16 anni, la stessa scritta nei testi di E9.1 (art. 8 GDPR, senza abbassamento nazionale applicato) — una sola soglia in tutta l'app e nei documenti, verificata dal test di parità sotto.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/login_sheet_test.dart` — l'helper `_harness({required List<Override> overrides, required void Function(bool) onResult})` è già quello localizzato di E7.1 e passa `overrides` alla `ProviderScope`: basta aggiungere gli import

```dart
import 'package:kite/data/providers.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
```

un helper per le prefs e il gruppo nuovo:

```dart
Future<KitePreferences> _prefsWith(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues({'onboarding_done': true, ...values});
  return KitePreferences(await SharedPreferences.getInstance());
}

  group('consenso, età minima e trasparenza (N243/N247)', () {
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));

    testWidgets('senza spunta il bottone Apple è disabilitato e nessun consenso viene registrato', (tester) async {
      final KitePreferences prefs = await _prefsWith({'pref_display_name': 'Luca Ferrari'});
      await tester.pumpWidget(
        _harness(
          overrides: [
            preferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
          ],
          onResult: (_) {},
        ),
      );
      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      expect(find.text(l10n.loginConsentLabel), findsOneWidget);
      expect(
        tester.widget<SignInWithAppleButton>(find.byType(SignInWithAppleButton)).onPressed,
        isNull,
      );
      expect(prefs.consentAcceptedAt, isNull);
      expect(prefs.ageConfirmedAt, isNull);
    });

    testWidgets('la spunta abilita l accesso e registra i due timestamp', (tester) async {
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(
        _harness(
          overrides: [
            preferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
          ],
          onResult: (_) {},
        ),
      );
      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('login-consent-check')));
      await tester.pump();
      expect(
        tester.widget<SignInWithAppleButton>(find.byType(SignInWithAppleButton)).onPressed,
        isNotNull,
      );

      await tester.tap(find.byType(SignInWithAppleButton));
      await tester.pumpAndSettle();

      // Registrati prima di parlare con Apple: se il login fallisce il
      // consenso resta comunque quello che l'utente ha dato, con la sua ora.
      expect(prefs.consentAcceptedAt, isNotNull);
      expect(prefs.ageConfirmedAt, prefs.consentAcceptedAt);
    });

    testWidgets('dice cosa diventerà pubblico e lascia disattivarlo (N247)', (tester) async {
      final KitePreferences prefs = await _prefsWith({'pref_display_name': 'Luca Ferrari'});
      await tester.pumpWidget(
        _harness(
          overrides: [
            preferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
          ],
          onResult: (_) {},
        ),
      );
      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      expect(find.text(l10n.loginSharePublicTitle), findsOneWidget);
      expect(find.text(l10n.loginShareName('Luca Ferrari')), findsOneWidget);
      expect(find.text(l10n.loginShareHomeSpot(l10n.loginShareNotSet)), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('login-consent-check')));
      await tester.tap(find.byKey(const ValueKey('login-share-toggle')));
      await tester.pump();
      await tester.tap(find.byType(SignInWithAppleButton));
      await tester.pumpAndSettle();

      expect(prefs.shareOnboardingProfile, isFalse);
    });
  });
```

`test/data/profile_repository_test.dart` — import da aggiungere se non già presenti (`flutter_riverpod` per `ProviderContainer`, `shared_preferences`, `supabase_flutter` per `User`, `kite/data/providers.dart`, `kite/data/remote/supabase_providers.dart`) e, nel gruppo di `pushOnboardingProfileIfNeeded`:

```dart
    test('scrive consenso ed età solo se il profilo remoto non li ha (N243)', () async {
      final FakeProfileApi api = FakeProfileApi()..profiles['u1'] = <String, dynamic>{'id': 'u1'};
      final ProfileRepository repo = ProfileRepository(api);
      final DateTime when = DateTime.utc(2026, 9, 5, 10, 30);

      await repo.pushOnboardingProfileIfNeeded(userId: 'u1', consentAt: when, ageConfirmedAt: when);
      expect(api.profiles['u1']!['consent_at'], when.toIso8601String());
      expect(api.profiles['u1']!['age_confirmed_at'], when.toIso8601String());

      await repo.pushOnboardingProfileIfNeeded(
        userId: 'u1',
        consentAt: DateTime.utc(2027),
        ageConfirmedAt: DateTime.utc(2027),
      );
      // Il consenso è un fatto storico: non si riscrive a ogni accesso.
      expect(api.profiles['u1']!['consent_at'], when.toIso8601String());
    });

    test('con shareOnboardingProfile=false il bootstrap non pubblica nome né home spot (N247)', () async {
      SharedPreferences.setMockInitialValues({
        'pref_display_name': 'Luca Ferrari',
        'pref_home_spot': '550e8400-e29b-41d4-a716-446655440000',
        'pref_sport': 'kite',
        'pref_level': 'advanced',
        'pref_share_onboarding_profile': false,
        'pref_consent_at': '2026-09-05T10:30:00.000Z',
        'pref_age_confirmed_at': '2026-09-05T10:30:00.000Z',
      });
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
      final FakeProfileApi api = FakeProfileApi()..profiles['u1'] = <String, dynamic>{'id': 'u1'};
      final User user = User(
        id: 'u1', appMetadata: const {}, userMetadata: const {},
        aud: 'authenticated', createdAt: '2026-09-05T00:00:00.000Z',
      );

      final ProviderContainer container = ProviderContainer(overrides: [
        profileApiProvider.overrideWithValue(api),
        preferencesProvider.overrideWithValue(prefs),
        authUserProvider.overrideWith((ref) => Stream<User?>.value(user)),
      ]);
      addTearDown(container.dispose);

      container.read(profileBootstrapProvider);
      await container.read(authUserProvider.future);
      await pumpEventQueue();

      expect(api.profiles['u1']!.containsKey('display_name'), isFalse);
      expect(api.profiles['u1']!.containsKey('home_spot_id'), isFalse);
      expect(api.profiles['u1']!.containsKey('sports'), isFalse);
      // Il consenso viaggia comunque: è un obbligo, non un contenuto di profilo.
      expect(api.profiles['u1']!['consent_at'], '2026-09-05T10:30:00.000Z');
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/ui/login_sheet_test.dart test/data/profile_repository_test.dart
```

Atteso: `The getter 'loginConsentLabel' isn't defined for the class 'AppLocalizations'`, `No named parameter with the name 'consentAt'`, `The getter 'consentAcceptedAt' isn't defined for the class 'KitePreferences'`.

- [ ] **Step 3: Implementazione minima**

`lib/data/providers.dart` — in coda alla classe `KitePreferences`:

```dart
  static const String _kConsentAt = 'pref_consent_at';
  static const String _kAgeConfirmedAt = 'pref_age_confirmed_at';
  static const String _kShareOnboardingProfile = 'pref_share_onboarding_profile';

  /// Età minima dichiarata nell'informativa e nei termini (E9.1) e
  /// confermata nella login sheet. Una sola costante per tutta l'app.
  static const int minimumAge = 16;

  static DateTime? _parseIso(String? raw) => raw == null ? null : DateTime.tryParse(raw);

  /// Momento in cui l'utente ha accettato informativa e termini, in UTC.
  /// `null` = mai accettato (account creati prima di questa versione
  /// inclusi): la login sheet non lascia procedere finché non lo è.
  DateTime? get consentAcceptedAt => _parseIso(_prefs.getString(_kConsentAt));

  /// Momento in cui ha dichiarato di avere almeno [minimumAge] anni. È la
  /// stessa spunta del consenso, quindi lo stesso istante — colonne
  /// separate perché sono due basi giuridiche diverse.
  DateTime? get ageConfirmedAt => _parseIso(_prefs.getString(_kAgeConfirmedAt));

  Future<void> setConsentAccepted(DateTime when) async {
    final String iso = when.toUtc().toIso8601String();
    await _prefs.setString(_kConsentAt, iso);
    await _prefs.setString(_kAgeConfirmedAt, iso);
  }

  /// `true` (default) = nome, sport, livello e spot di casa dichiarati in
  /// onboarding vengono copiati su `profiles` al primo accesso, dove sono
  /// leggibili dalla community. La login sheet lo dice e lascia
  /// disattivarlo (N247).
  bool get shareOnboardingProfile => _prefs.getBool(_kShareOnboardingProfile) ?? true;
  Future<void> setShareOnboardingProfile(bool value) =>
      _prefs.setBool(_kShareOnboardingProfile, value);
```

`lib/data/community/profile_repository.dart` — `pushOnboardingProfileIfNeeded` guadagna due parametri e due riempimenti (il resto invariato):

```dart
  Future<void> pushOnboardingProfileIfNeeded({
    required String userId,
    String? displayName,
    String? level,
    List<String>? sports,
    String? homeSpotId,
    DateTime? consentAt,
    DateTime? ageConfirmedAt,
  }) async {
    ...
    // Fatti storici: si scrivono una volta e non si riscrivono più, neanche
    // se l'utente riaccetta su un altro dispositivo (la data che conta è la
    // prima).
    if (row['consent_at'] == null && consentAt != null) {
      patch['consent_at'] = consentAt.toUtc().toIso8601String();
    }
    if (row['age_confirmed_at'] == null && ageConfirmedAt != null) {
      patch['age_confirmed_at'] = ageConfirmedAt.toUtc().toIso8601String();
    }
    if (patch.isEmpty) return;
    await _api.updateProfile(userId, patch);
  }
```

`profileBootstrapProvider` (versione E1.7) — il corpo del `unawaited` diventa:

```dart
      final bool share = prefs.shareOnboardingProfile;
      unawaited(() async {
        try {
          await repo.pushOnboardingProfileIfNeeded(
            userId: user.id,
            // N247: senza consenso alla pubblicazione niente nome/spot/
            // sport/livello — restano preferenze locali, come li ha
            // inseriti l'utente prima di avere un account.
            displayName: share ? prefs.displayName : null,
            level: share ? prefs.level : null,
            sports: share ? sportsArrayFromPref(prefs.sport) : null,
            homeSpotId: share ? validHomeSpotId(prefs.homeSpot) : null,
            consentAt: prefs.consentAcceptedAt,
            ageConfirmedAt: prefs.ageConfirmedAt,
          );
          if (owner == null) await prefs.setOnboardingOwnerUid(user.id);
        } catch (e, st) {
          KiteLog.w('profile', 'push onboarding profile fallita per ${user.id}', error: e, stackTrace: st);
        }
      }());
```

`lib/ui/foundation/widgets/login_sheet.dart` — import nuovi (`../../../data/community/spot_repository.dart`, `../../../data/providers.dart`, `../../../l10n/app_localizations.dart`, `legal_links.dart`, `kite_toggle.dart`), stato e blocco di consenso:

```dart
class _LoginSheetState extends ConsumerState<LoginSheet> {
  bool _submitting = false;
  late final KitePreferences _prefs = ref.read(preferencesProvider);
  late bool _consent = _prefs.consentAcceptedAt != null;
  late bool _share = _prefs.shareOnboardingProfile;

  Future<void> _signInWithApple(AuthRepository repo) async {
    setState(() => _submitting = true);
    // Il consenso è un fatto dell'utente, non del server: si registra qui,
    // prima ancora di parlare con Apple, così un login fallito non lo perde.
    await _prefs.setConsentAccepted(DateTime.now());
    await _prefs.setShareOnboardingProfile(_share);
    try {
      ...invariato...
```

e, nel `build`, fra l'explainer e il bottone Apple (dentro `if (!offline) ...[`):

```dart
              const SizedBox(height: KiteSpacing.s4),
              _SharePreview(colors: colors, share: _share, onChanged: (bool v) => setState(() => _share = v)),
              const SizedBox(height: KiteSpacing.s4),
              _ConsentCheck(
                colors: colors,
                value: _consent,
                label: l10n.loginConsentLabel,
                onChanged: (bool v) => setState(() => _consent = v),
              ),
              const SizedBox(height: KiteSpacing.s2),
              LegalLinksRow(colors: colors),
              if (!_consent) ...[
                const SizedBox(height: KiteSpacing.s2),
                Text(l10n.loginConsentRequired, style: KiteText.note(color: colors.textTertiary)),
              ],
              const SizedBox(height: KiteSpacing.s5),
              SizedBox(
                height: 48,
                child: Opacity(
                  opacity: (_submitting || !_consent) ? 0.6 : 1,
                  child: SignInWithAppleButton(
                    onPressed: (_submitting || !_consent) ? null : () => _signInWithApple(repo),
                    ...invariato...
```

più i due widget privati in coda al file:

```dart
/// Casella di consenso: quadrato + spunta, tap target 48, `Semantics`
/// checkbox (VoiceOver deve poter dire "selezionata"/"non selezionata").
class _ConsentCheck extends StatelessWidget {
  const _ConsentCheck({
    required this.colors,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final KiteColors colors;
  final bool value;
  final String label;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: value,
      label: label,
      child: InkWell(
        key: const ValueKey('login-consent-check'),
        onTap: () => onChanged(!value),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: value ? colors.ok : null,
                  border: Border.all(color: value ? colors.ok : colors.hairlineStrong),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: value ? Icon(Icons.check, size: 15, color: colors.bgInk) : null,
              ),
              const SizedBox(width: KiteSpacing.s3),
              Expanded(child: Text(label, style: KiteText.body(color: colors.textPrimary))),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cosa dell'onboarding finirà su `profiles` (leggibile dalla community) al
/// primo accesso, con l'interruttore per non pubblicarlo (N247). Elenca i
/// valori veri, non categorie astratte: se il nome non c'è lo dice.
class _SharePreview extends ConsumerWidget {
  const _SharePreview({required this.colors, required this.share, required this.onChanged});

  final KiteColors colors;
  final bool share;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KitePreferences prefs = ref.watch(preferencesProvider);
    final String? homeSpotId = ref.watch(homeSpotIdProvider);
    final String? homeSpotName = homeSpotId == null
        ? null
        : ref.watch(spotInfoRealProvider(homeSpotId)).valueOrNull?.name;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairlineSubtle),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.loginSharePublicTitle, style: KiteText.body(color: colors.textPrimary)),
          const SizedBox(height: 8),
          Text(
            l10n.loginShareName(prefs.displayName ?? l10n.loginShareNotSet),
            style: KiteText.note(color: colors.textSecondary),
          ),
          Text(
            l10n.loginShareHomeSpot(homeSpotName ?? l10n.loginShareNotSet),
            style: KiteText.note(color: colors.textSecondary),
          ),
          Text(l10n.loginShareSportLevel, style: KiteText.note(color: colors.textSecondary)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(l10n.loginShareToggleLabel, style: KiteText.note(color: colors.textPrimary)),
              ),
              KiteToggle(
                key: const ValueKey('login-share-toggle'),
                colors: colors,
                value: share,
                onChanged: onChanged,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
```

`lib/l10n/app_en.arb` (template):

```json
  "loginConsentLabel": "I am at least 16 and I accept the privacy policy and the terms.",
  "@loginConsentLabel": { "description": "Consent + minimum age checkbox in the login sheet" },
  "loginConsentRequired": "Tick the box to sign in.",
  "@loginConsentRequired": { "description": "Hint shown while the consent box is unticked" },
  "loginSharePublicTitle": "What other riders will see",
  "@loginSharePublicTitle": { "description": "Title of the block listing the profile fields pushed on first sign-in" },
  "loginShareName": "Name: {name}",
  "@loginShareName": { "description": "Display name that becomes public", "placeholders": { "name": { "type": "String" } } },
  "loginShareHomeSpot": "Home spot: {spot}",
  "@loginShareHomeSpot": { "description": "Home spot that becomes public", "placeholders": { "spot": { "type": "String" } } },
  "loginShareSportLevel": "Sport and level",
  "@loginShareSportLevel": { "description": "Third field that becomes public" },
  "loginShareNotSet": "not set",
  "@loginShareNotSet": { "description": "Placeholder when a field has no value yet" },
  "loginShareToggleLabel": "Publish them on my profile",
  "@loginShareToggleLabel": { "description": "Toggle that decides whether onboarding prefs are pushed to profiles" },
```

`lib/l10n/app_it.arb`:

```json
  "loginConsentLabel": "Ho almeno 16 anni e accetto l'informativa sulla privacy e i termini.",
  "loginConsentRequired": "Spunta la casella per accedere.",
  "loginSharePublicTitle": "Cosa vedranno gli altri rider",
  "loginShareName": "Nome: {name}",
  "loginShareHomeSpot": "Spot di casa: {spot}",
  "loginShareSportLevel": "Sport e livello",
  "loginShareNotSet": "non impostato",
  "loginShareToggleLabel": "Pubblicali sul mio profilo",
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/ui/login_sheet_test.dart test/data/profile_repository_test.dart test/l10n/arb_parity_test.dart
flutter analyze
flutter test
```

Atteso: 5 test nuovi verdi, parità ARB verde, 0 issue, suite completa verde. Verifica sul DB dopo un login reale (device Ad Hoc):

```bash
tool/db.sh psql -c "select id, consent_at, age_confirmed_at, display_name, home_spot_id from public.profiles order by consent_at desc nulls last limit 3"
```

Atteso: `consent_at` e `age_confirmed_at` valorizzati con l'ora della spunta; con l'interruttore disattivato `display_name` e `home_spot_id` restano `null`.

- [ ] **Step 5: Commit**

```bash
git add lib/data/providers.dart lib/data/community/profile_repository.dart \
        lib/ui/foundation/widgets/login_sheet.dart lib/l10n/app_en.arb lib/l10n/app_it.arb \
        test/ui/login_sheet_test.dart test/data/profile_repository_test.dart
git commit -m "feat(auth): consenso esplicito, età minima 16 e trasparenza su cosa diventa pubblico al primo accesso (N243, N247)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E9.7: L'avatar pubblico non porta più con sé EXIF e GPS della foto originale

**Chiude:** N238
**Files:**
- Modify: `lib/data/community/profile_repository.dart:265-298` (`compressAvatarBytes`)
- Modify: `lib/ui/screens/profile/profile_screen.dart:510-531` (`_pickAvatar`)
- Test: `test/data/profile_repository_test.dart:100-151` (fixture con GPS + due test nuovi)
**Interfaces:**
- Consumes: `package:image/image.dart` 4.9.x (`ExifData`, `Image.exif`, `IfdDirectory.setGpsLocation`), `image_picker` 1.2.3 (`ImagePicker.pickImage(..., bool requestFullMetadata)`).
- Produces: nessuna firma nuova — `compressAvatarBytes` mantiene la stessa (`Uint8List compressAvatarBytes(Uint8List, {int maxDimension = 512, int maxBytes = 200 * 1024})`) e in più garantisce che l'output non contenga metadati.

**Perché non basta `requestFullMetadata: false`:** su iOS 14+ il picker di galleria passa da `PHPicker`, e `FLTPHPickerSaveImageToPathOperation.m:139` chiama comunque `saveImageWithOriginalImageData:`, che rilegge i metadati originali (`CGImageSourceCopyPropertiesAtIndex`, dizionario GPS incluso) e li reincorpora nel file scritto su disco — indipendentemente dal flag. Il flag va messo lo stesso (evita il prompt Foto sui percorsi legacy e riduce ciò che il plugin copia), ma la garanzia deve stare nel nostro codice, prima dell'upload. `NSPhotoLibraryUsageDescription` resta nel bundle: `image_picker_ios` tocca ancora `PHAsset` su alcuni percorsi, e toglierla trasformerebbe un miglioramento privacy in un crash.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/profile_repository_test.dart` — accanto a `_noisyJpeg`, la fixture con coordinate vere:

```dart
/// Come [_noisyJpeg], ma con un blocco EXIF che contiene le coordinate di
/// casa (il caso reale: un selfie geotaggato scelto come avatar).
Uint8List _geotaggedJpeg({int size = 640}) {
  final img.Image image = img.Image(width: size, height: size);
  img.fill(image, color: img.ColorRgb8(120, 160, 200));
  image.exif.gpsIfd.setGpsLocation(latitude: 37.8712, longitude: 12.4392);
  image.exif.imageIfd.make = 'Apple';
  image.exif.imageIfd.model = 'iPhone 16 Pro';
  return img.encodeJpg(image, quality: 95);
}
```

e i due test nel gruppo `compressAvatarBytes`:

```dart
    test('la fixture geotaggata contiene davvero le coordinate (controllo del controllo)', () {
      final img.Image decoded = img.decodeImage(_geotaggedJpeg())!;
      expect(decoded.exif.gpsIfd.gpsLatitude, isNotNull);
      expect(decoded.exif.gpsIfd.gpsLongitude, isNotNull);
    });

    test('l output non contiene EXIF: niente GPS nel bucket pubblico (N238)', () {
      final img.Image decoded = img.decodeImage(compressAvatarBytes(_geotaggedJpeg()))!;
      expect(decoded.exif.gpsIfd.gpsLatitude, isNull);
      expect(decoded.exif.gpsIfd.gpsLongitude, isNull);
      expect(decoded.exif.imageIfd.make, isNull);
      expect(decoded.exif.imageIfd.model, isNull);
      expect(decoded.exif.isEmpty, isTrue);
    });

    test('anche una foto grande (che passa da copyResize) esce senza metadati', () {
      final img.Image decoded = img.decodeImage(compressAvatarBytes(_geotaggedJpeg(size: 1200)))!;
      expect(decoded.exif.isEmpty, isTrue);
      expect(decoded.width, lessThanOrEqualTo(512));
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/data/profile_repository_test.dart
```

Atteso: i due test nuovi falliscono con `Expected: null / Actual: <37.8712>` su `gpsLatitude` (`copyResize` clona `_exif` e `encodeJpg` riscrive l'IFD GPS); il test "controllo del controllo" passa già.

- [ ] **Step 3: Implementazione minima**

`lib/data/community/profile_repository.dart` — nel doc comment di `compressAvatarBytes` aggiungi il paragrafo e, prima del ciclo di encoding, la riga che azzera i metadati:

```dart
/// **Metadati (N238)**: l'avatar finisce in un bucket pubblico
/// (`avatars`, policy `avatars_read` per chiunque), quindi l'immagine
/// caricata non deve portarsi dietro l'EXIF dell'originale — che su una
/// foto scattata dall'iPhone contiene l'IFD GPS con le coordinate del
/// posto in cui è stata scattata. `decodeImage` conserva l'exif,
/// `copyResize` lo clona (`Image.fromResized`) e `encodeJpg` lo riscrive:
/// l'unico punto in cui si può interrompere la catena è qui, prima della
/// codifica.
Uint8List compressAvatarBytes(
  Uint8List sourceBytes, {
  int maxDimension = 512,
  int maxBytes = 200 * 1024,
}) {
  ...invariato fino a `resized`...

  // Nessun metadato sopravvive: né GPS, né marca/modello, né data di
  // scatto. Assegnazione (non `clear()`) perché sostituisce l'intero
  // contenitore, sub-IFD compresi.
  resized.exif = img.ExifData();

  // 90 down to 20 ...invariato...
```

`lib/ui/screens/profile/profile_screen.dart` — `_pickAvatar`, riga 514:

```dart
      final XFile? file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        // Su iOS 14+ (PHPicker) non basta da solo — la sanificazione vera è
        // in `compressAvatarBytes` — ma evita comunque che il plugin chieda
        // il permesso Foto e copi i metadati sui percorsi legacy.
        requestFullMetadata: false,
      );
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
flutter test test/data/profile_repository_test.dart
flutter analyze
flutter test
```

Atteso: 3 test nuovi verdi, 0 issue, suite verde. Controllo end-to-end (device Ad Hoc, foto geotaggata scelta come avatar):

```bash
curl -s "$(tool/db.sh psql -At -c "select avatar_url from public.profiles where id = '<UID_DI_PROVA>'")" -o /tmp/avatar.jpg
exiftool /tmp/avatar.jpg | grep -i gps || echo "nessun tag GPS"
```

Atteso: `nessun tag GPS` (se `exiftool` non è installato: `mdls -name kMDItemLatitude /tmp/avatar.jpg` → `(null)`).

- [ ] **Step 5: Commit**

```bash
git add lib/data/community/profile_repository.dart lib/ui/screens/profile/profile_screen.dart \
        test/data/profile_repository_test.dart
git commit -m "fix(privacy): avatar caricato senza EXIF/GPS della foto originale (N238)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E9.8: Il bundle iOS dichiara il vero — `PrivacyInfo.xcprivacy`, export compliance, purpose string HealthKit

**Chiude:** N134, N60, N241
**Files:**
- Create: `ios/Runner/PrivacyInfo.xcprivacy`
- Create: `ios/KiteWatch/PrivacyInfo.xcprivacy`
- Create: `tool/add_privacy_manifests.rb`
- Create: `test/tool/ios_privacy_test.dart`
- Modify: `ios/Runner/Info.plist:25-36` (`ITSAppUsesNonExemptEncryption`, via `NSHealthShareUsageDescription` rimossa, `NSHealthUpdateUsageDescription` riscritta)
- Modify: `ios/Runner.xcodeproj/project.pbxproj:600-603`, `:760-763`, `:950-953` (le tre build config del target KiteWatch: rimozione di `INFOPLIST_KEY_NSHealthShareUsageDescription`, riscrittura di `INFOPLIST_KEY_NSHealthUpdateUsageDescription`) + registrazione dei due manifest nelle Resources (via `tool/add_privacy_manifests.rb`)
- Modify: `ios/Runner/en.lproj/InfoPlist.strings`, `ios/Runner/it.lproj/InfoPlist.strings`, `ios/KiteWatch/en.lproj/InfoPlist.strings`, `ios/KiteWatch/it.lproj/InfoPlist.strings` (E7.6)
- Modify: `test/tool/ios_l10n_test.dart:23-34` (`_runnerKeys`/`_watchKeys` senza `NSHealthShareUsageDescription`)
- Test: `test/tool/ios_privacy_test.dart`, `test/tool/ios_l10n_test.dart`
**Interfaces:**
- Consumes: `tool/add_l10n_resources.rb` (E7.6) e `tool/add_source_file.rb` (E3.1) come modello xcodeproj; `.lproj` di E7.6; `ios/KiteWatch/Sensors/WorkoutController.swift:34-45` (share types e `read: []`).
- Produces: `tool/add_privacy_manifests.rb` (idempotente); `PrivacyInfo.xcprivacy` registrati nelle Resources di Runner e KiteWatch; `test/tool/ios_privacy_test.dart` come guardia permanente (fallisce se in futuro il codice nativo usa una required-reason API senza dichiararla **o se un target ne dichiara una che non usa**, e se ricompare una purpose string che promette una lettura HealthKit che non facciamo). E11 compila l'etichetta App Privacy in App Store Connect con esattamente le categorie elencate qui.

**Decisione su HealthKit (N241), motivata:** la lettura della frequenza cardiaca **non** viene aggiunta. `WorkoutController` chiede `requestAuthorization(toShare: shareTypes, read: [])`, nessun modello dell'app ha un campo HR (`TrackPoint`, `WatchPayload`) e nessuna view la mostra: introdurre un read type significherebbe chiedere all'utente dati che non usiamo, contro la minimizzazione. Si allineano quindi le dichiarazioni al codice: `NSHealthShareUsageDescription` sparisce da Runner e dal target watch (la chiave è richiesta da Apple solo se l'app legge; con `read: []` la sheet HealthKit non la mostrerebbe comunque, quindi oggi è solo una dichiarazione falsa nei metadati), e `NSHealthUpdateUsageDescription` viene riscritta per dire esattamente cosa scriviamo. La copy dell'onboarding è già stata corretta da E4.16 ("Heart rate and calories are saved to Health"): il test di questo task la blocca contro regressioni. L'entitlement `com.apple.developer.healthkit` su Runner resta com'è — è una capability, non una dichiarazione di dati raccolti, e toglierla cambierebbe la superficie di firma a ridosso del field test; E11 la rivede insieme al resto della configurazione di release.

> **Deviazione E9.8 su `NSPrivacyAccessedAPITypes` (non vuoto) — dossier dell'implementer, accept del controller di piano ANCORA APERTO.**
> Questo blocco è scritto dall'**implementer** di E9.8 e vale come *richiesta motivata di
> deviazione*, non come ratifica. Il round di fix 2 lo aveva intitolato «Ratifica … decisione
> presa qui»: era un'autocertificazione: chi implementa non può accettare le proprie deviazioni.
> Il round di fix 3 corregge la formulazione e lascia la decisione a chi spetta.
>
> **Accept del controller di piano: ☑ ACCETTATA il 2026-09-10 (stato del branch 07ee0f2).** Si dichiara `NSPrivacyAccessedAPITypes` non vuoto (opzione A): l'app usa davvero due required-reason API — la data di creazione dei file dell'inbox del watch, che vive nel container dell'app (C617.1), e le preferenze di sistema per lo stato del ponte watch, lette e scritte solo da questa app (CA92.1). Entrambe hanno il codice motivazione corretto e sono coperte dal test che verifica la corrispondenza con i sorgenti. L'opzione B (rimuovere quegli usi) non è praticabile: sono funzioni necessarie, non comodità. Costo se sbagliato: nessuno, la dichiarazione è quella che Apple si aspetta per questi usi.
>
> Riga originale, superata: chi accetta sostituisce *questa* riga con
> `☑ ACCETTATA dal controller di piano il <data> (commit <sha>)`. Finché la casella è vuota,
> E9.8 è chiuso nel merito tecnico ma **aperto sulla governance della deviazione**.
>
> **Cosa prescriveva il testo originale del task** (Step 1 e Step 3, qui sotto allineati a ciò
> che è realmente spedito): `<key>NSPrivacyAccessedAPITypes</key><array/>` in entrambi i manifest
> e un test che asserisse `expect(declaredApis, isEmpty)`. Il presupposto veniva dall'audit del
> 2026-09-05 — «Il codice Swift proprio non usa API required-reason … → 0»
> (`docs/notes/2026-09-05-release-audit.md:836`) — ed **era vero allora**: i quattro usi di oggi
> sono entrati nel branch dopo quell'audit, da task successivi di questo stesso piano
> (`5704e95` quarantena inbox → `UserDefaults.standard` in `AppDelegate` e `.creationDateKey` in
> `WatchInbox`; `ac35dff` sport ricordato → `@AppStorage` in `StartView`; `29fbc88` flush con
> rollback → `attributesOfItem` in `CrashSafeStore`; più `.contentModificationDateKey` in
> `AppModel`).
>
> **Cosa è spedito oggi, e perché resta così finché il controller non decide.** Entrambi i target
> dichiarano `NSPrivacyAccessedAPICategoryFileTimestamp` con motivo `C617.1` (timestamp di file
> dentro il container dell'app) e `NSPrivacyAccessedAPICategoryUserDefaults` con motivo `CA92.1`
> (user defaults leggibili e scrivibili solo dall'app stessa); il quarto test di
> `test/tool/ios_privacy_test.dart` è una **guardia di equivalenza per target** — fallisce sia per
> uso non dichiarato sia per dichiarazione senza uso — invece di `expect(declaredApis, isEmpty)`.
> Non è stato riportato all'array vuoto perché quello sarebbe oggi una dichiarazione falsa nel
> manifest e un rifiuto **ITMS-91053** al primo upload: il ripristino alla lettera del testo
> originale è l'unica opzione che l'implementer si è sentito di **non** eseguire in attesa di
> decisione, e la si segnala qui invece di nasconderla.
>
> **Le due opzioni fra cui il controller sceglie:**
> - **A — accettare la deviazione così com'è** (raccomandata dall'implementer): è il secondo ramo
>   che l'audit stesso prevedeva nel proprio fix di N134, «`NSPrivacyAccessedAPITypes` vuoto
>   (**o con i reason code se si aggiungono API**)» (`docs/notes/2026-09-05-release-audit.md:838`).
>   La deviazione è dal testo scritto il 2026-09-05, non dall'intento del piano. Nessun lavoro
>   resta aperto.
> - **B — tornare all'array vuoto onestamente**, cioè rimuovere i quattro usi required-reason
>   (`WatchInbox`, `AppModel`, `CrashSafeStore`, `SportPreference`/`StartView`). Non implementata:
>   sono funzionalità già riviste e approvate in E3 e nei fix watch, toglierle peggiorerebbe il
>   prodotto senza migliorare la dichiarazione, ed è comunque lavoro **fuori scope di E9.8** che
>   andrebbe disposto come task a sé. Solo il controller può disporlo.
>
> **Vincolo a valle, valido in entrambi i casi:** **E11 deve riportare nel questionario App Privacy
> esattamente le categorie e i reason code presenti nei manifest al momento della submission** e
> confrontarli con il *Privacy Report* generato da Archive.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/tool/ios_privacy_test.dart`:

```dart
// Controlli statici sui manifest privacy e sulle purpose string iOS: nessun
// xcodebuild qui (quello è lo Step 4). I .xcprivacy sono plist XML piatti,
// letti con regex come `test/tool/ios_l10n_test.dart` fa con i .strings.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final RegExp _collectedType =
    RegExp(r'<key>NSPrivacyCollectedDataType</key>\s*<string>([^<]+)</string>');
final RegExp _accessedApi =
    RegExp(r'<key>NSPrivacyAccessedAPIType</key>\s*<string>([^<]+)</string>');
final RegExp _accessedApiReasons = RegExp(r'<key>NSPrivacyAccessedAPITypeReasons</key>');

/// API "required reason": se il *nostro* codice nativo ne usa una senza
/// dichiararla, l'upload viene rifiutato con ITMS-91053. Le quattro categorie
/// che possiamo incontrare qui, con i simboli che le tradiscono nel sorgente
/// (`@AppStorage` scrive negli `UserDefaults` standard, quindi conta).
const Map<String, String> _requiredReasonApis = <String, String>{
  'NSPrivacyAccessedAPICategoryUserDefaults': r'\b(UserDefaults|NSUserDefaults|AppStorage)\b',
  'NSPrivacyAccessedAPICategoryFileTimestamp':
      r'\b(attributesOfItem|contentModificationDate|creationDate)\b',
  'NSPrivacyAccessedAPICategorySystemBootTime': r'\b(systemUptime|mach_absolute_time)\b',
  'NSPrivacyAccessedAPICategoryDiskSpace': r'\b(volumeAvailableCapacity|systemFreeSize)\b',
};

/// Sorgenti nativi che finiscono davvero nel bundle di ciascun target:
/// `KiteWatchCore/Sources` è linkato dentro KiteWatch, i suoi `Tests` no.
const Map<String, List<String>> _sourceDirs = <String, List<String>>{
  'Runner': <String>['ios/Runner'],
  'KiteWatch': <String>['ios/KiteWatch', 'ios/KiteWatchCore/Sources'],
};

String _read(String path) {
  final File file = File(path);
  expect(file.existsSync(), isTrue, reason: '$path manca');
  return file.readAsStringSync();
}

Iterable<File> _nativeSources(List<String> dirs) sync* {
  for (final String dir in dirs) {
    for (final FileSystemEntity entity in Directory(dir).listSync(recursive: true)) {
      if (entity is File && (entity.path.endsWith('.swift') || entity.path.endsWith('.m'))) {
        // GeneratedPluginRegistrant è generato da Flutter: i plugin portano
        // il proprio manifest, non è codice nostro.
        if (entity.path.contains('GeneratedPluginRegistrant')) continue;
        yield entity;
      }
    }
  }
}

void main() {
  group('PrivacyInfo.xcprivacy (N134)', () {
    test('entrambi i target hanno un manifest, senza tracking', () {
      for (final String target in ['Runner', 'KiteWatch']) {
        final String manifest = _read('ios/$target/PrivacyInfo.xcprivacy');
        expect(manifest, contains('<key>NSPrivacyTracking</key>'));
        expect(manifest, contains(RegExp(r'<key>NSPrivacyTracking</key>\s*<false/>')),
            reason: '$target: NSPrivacyTracking deve essere false');
        expect(manifest, contains(RegExp(r'<key>NSPrivacyTrackingDomains</key>\s*<array/>')),
            reason: '$target: nessun dominio di tracking');
        expect(manifest, contains('<key>NSPrivacyAccessedAPITypes</key>'));
        expect(manifest, contains('<key>NSPrivacyCollectedDataTypes</key>'));
        // Nessuna categoria dichiarata come usata per tracciare.
        expect(manifest.contains('<key>NSPrivacyCollectedDataTypeTracking</key>\n\t\t\t<true/>'), isFalse);
      }
    });

    test('Runner dichiara esattamente le categorie che l app raccoglie davvero', () {
      final Set<String> declared = _collectedType
          .allMatches(_read('ios/Runner/PrivacyInfo.xcprivacy'))
          .map((RegExpMatch m) => m.group(1)!)
          .toSet();
      expect(declared, {
        'NSPrivacyCollectedDataTypePreciseLocation', // traccia GPS delle sessioni
        'NSPrivacyCollectedDataTypeFitness', // durata, velocità, salti
        'NSPrivacyCollectedDataTypeEmailAddress', // Sign in with Apple
        'NSPrivacyCollectedDataTypeName', // display name
        'NSPrivacyCollectedDataTypeUserID', // uuid dell'account
        'NSPrivacyCollectedDataTypePhotosorVideos', // avatar
        'NSPrivacyCollectedDataTypeOtherUserContent', // commenti, note
        'NSPrivacyCollectedDataTypeCrashData', // Sentry
        'NSPrivacyCollectedDataTypePerformanceData', // Sentry
      });
      // Salute: la scriviamo in HealthKit, non la raccogliamo noi.
      expect(declared, isNot(contains('NSPrivacyCollectedDataTypeHealth')));
    });

    test('KiteWatch dichiara solo ciò che il watch produce', () {
      final Set<String> declared = _collectedType
          .allMatches(_read('ios/KiteWatch/PrivacyInfo.xcprivacy'))
          .map((RegExpMatch m) => m.group(1)!)
          .toSet();
      expect(declared, {
        'NSPrivacyCollectedDataTypePreciseLocation',
        'NSPrivacyCollectedDataTypeFitness',
      });
    });

    // Deviazione dal testo originale di E9.8: `NSPrivacyAccessedAPITypes` NON è
    // vuoto — i due target dichiarano FileTimestamp (C617.1) e UserDefaults
    // (CA92.1) — e questo test è una guardia di equivalenza invece di
    // `expect(declaredApis, isEmpty)`. La deviazione è DICHIARATA e in attesa
    // dell'accept del controller di piano: dossier e casella dell'accept in
    // `docs/superpowers/plans/2026-09-04-kite-release-readiness/E9-account-privacy.md`,
    // blocco «Deviazione E9.8 su NSPrivacyAccessedAPITypes (non vuoto)». Non è
    // una ratifica dell'implementer, che non può accettare le proprie deviazioni.
    // Perché il codice sta così: il testo originale prescriveva l'array vuoto
    // sulla base dell'audit del 2026-09-05 (N134: "il codice Swift proprio non usa
    // API required-reason … → 0"), vero allora — i quattro usi di oggi sono
    // entrati nel branch DOPO (29fbc88, ac35dff, 5704e95). Un array vuoto oggi
    // sarebbe una dichiarazione falsa nel manifest e un rifiuto ITMS-91053
    // all'upload; lo stesso audit prevedeva questa strada ("vuoto o con i reason
    // code se si aggiungono API"). La guardia fallisce sia per uso non dichiarato
    // sia per dichiarazione senza uso, così l'array non può tornare a mentire in
    // nessuna delle due direzioni.
    test('ogni target dichiara esattamente le required-reason API che usa', () {
      for (final MapEntry<String, List<String>> entry in _sourceDirs.entries) {
        final Map<String, List<String>> usedBy = <String, List<String>>{};
        for (final File file in _nativeSources(entry.value)) {
          final String source = file.readAsStringSync();
          _requiredReasonApis.forEach((String category, String pattern) {
            if (RegExp(pattern).hasMatch(source)) {
              (usedBy[category] ??= <String>[]).add(file.path);
            }
          });
        }
        final String manifest = _read('ios/${entry.key}/PrivacyInfo.xcprivacy');
        final Set<String> declared =
            _accessedApi.allMatches(manifest).map((RegExpMatch m) => m.group(1)!).toSet();
        expect(
          declared,
          usedBy.keys.toSet(),
          reason: '${entry.key}: il manifest deve dichiarare (con i suoi '
              'NSPrivacyAccessedAPITypeReasons) esattamente le API usate qui: $usedBy',
        );
        expect(
          _accessedApiReasons.allMatches(manifest).length,
          declared.length,
          reason: '${entry.key}: ogni NSPrivacyAccessedAPIType vuole i suoi motivi',
        );
      }
    });

    test('il pbxproj spedisce entrambi i manifest come risorse', () {
      final String pbx = _read('ios/Runner.xcodeproj/project.pbxproj');
      expect(
        RegExp(r'/\* PrivacyInfo\.xcprivacy in Resources \*/').allMatches(pbx).length,
        greaterThanOrEqualTo(2),
      );
    });
  });

  group('export compliance (N60)', () {
    test('ITSAppUsesNonExemptEncryption è dichiarata e false', () {
      final String plist = _read('ios/Runner/Info.plist');
      expect(
        plist,
        contains(RegExp(r'<key>ITSAppUsesNonExemptEncryption</key>\s*<false/>')),
      );
    });
  });

  group('purpose string HealthKit coerenti col codice (N241)', () {
    test('il watch non chiede alcun read type', () {
      final String swift = _read('ios/KiteWatch/Sensors/WorkoutController.swift');
      expect(swift, contains('read: []'),
          reason: 'se ora leggiamo da HealthKit vanno ripristinate le NSHealthShareUsageDescription');
    });

    test('nessuna NSHealthShareUsageDescription finché non leggiamo', () {
      final List<String> files = [
        'ios/Runner/Info.plist',
        'ios/Runner.xcodeproj/project.pbxproj',
        'ios/Runner/en.lproj/InfoPlist.strings',
        'ios/Runner/it.lproj/InfoPlist.strings',
        'ios/KiteWatch/en.lproj/InfoPlist.strings',
        'ios/KiteWatch/it.lproj/InfoPlist.strings',
      ];
      for (final String path in files) {
        expect(_read(path), isNot(contains('NSHealthShareUsageDescription')), reason: path);
      }
    });

    test('la NSHealthUpdateUsageDescription descrive la scrittura, in entrambe le lingue', () {
      expect(_read('ios/Runner/Info.plist'), contains('<key>NSHealthUpdateUsageDescription</key>'));
      expect(_read('ios/Runner/en.lproj/InfoPlist.strings'), contains('saves the sessions'));
      expect(_read('ios/Runner/it.lproj/InfoPlist.strings'), contains('salva come allenamenti'));
      expect(_read('ios/KiteWatch/it.lproj/InfoPlist.strings'), contains('salva come allenamenti'));
    });

    test('nessuna copy promette una lettura della frequenza cardiaca', () {
      final RegExp lie = RegExp(r'reads (your )?heart rate|legge la frequenza cardiaca', caseSensitive: false);
      final List<String> offenders = <String>[];
      for (final Directory dir in [Directory('lib'), Directory('ios/Runner'), Directory('ios/KiteWatch')]) {
        for (final FileSystemEntity entity in dir.listSync(recursive: true)) {
          if (entity is! File) continue;
          if (!RegExp(r'\.(dart|arb|plist|strings)$').hasMatch(entity.path)) continue;
          if (lie.hasMatch(entity.readAsStringSync())) offenders.add(entity.path);
        }
      }
      expect(offenders, isEmpty, reason: 'copy che promette una lettura HR mai richiesta: $offenders');
    });
  });
}
```

`test/tool/ios_l10n_test.dart` — togli `'NSHealthShareUsageDescription',` da `_runnerKeys` (righe 23-28) e da `_watchKeys` (righe 29-34).

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/ios_privacy_test.dart
```

Atteso: `ios/Runner/PrivacyInfo.xcprivacy manca`; commentando quel gruppo, `Expected: contains <RegExp: pattern=<key>ITSAppUsesNonExemptEncryption</key>\s*<false/>>` e `ios/Runner/Info.plist … contains 'NSHealthShareUsageDescription'`.

- [ ] **Step 3: Implementazione minima**

`ios/Runner/PrivacyInfo.xcprivacy` (nuovo):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<!-- Nessun tracking: nessun IDFA, nessun SDK pubblicitario, nessun
	     collegamento con dati raccolti da altre app o siti. -->
	<key>NSPrivacyTracking</key>
	<false/>
	<key>NSPrivacyTrackingDomains</key>
	<array/>
	<!-- Le required-reason API usate dal codice nativo *nostro*, con i loro
	     motivi (ratifica del round di fix 2, qui sopra). I plugin
	     (shared_preferences_foundation, image_picker_ios, …) portano il
	     proprio manifest. `test/tool/ios_privacy_test.dart` fallisce se
	     questa lista smette di corrispondere ai sorgenti del target. -->
	<key>NSPrivacyAccessedAPITypes</key>
	<array>
		<dict>
			<!-- WatchInbox ordina i payload dell'inbox per `.creationDateKey`;
			     l'inbox vive in Application Support, dentro il container. -->
			<key>NSPrivacyAccessedAPIType</key>
			<string>NSPrivacyAccessedAPICategoryFileTimestamp</string>
			<key>NSPrivacyAccessedAPITypeReasons</key>
			<array>
				<string>C617.1</string>
			</array>
		</dict>
		<dict>
			<!-- AppDelegate: build dell'ultimo requeue quarantena e ack watch
			     pendenti, letti e scritti solo da questa app. -->
			<key>NSPrivacyAccessedAPIType</key>
			<string>NSPrivacyAccessedAPICategoryUserDefaults</string>
			<key>NSPrivacyAccessedAPITypeReasons</key>
			<array>
				<string>CA92.1</string>
			</array>
		</dict>
	</array>
	<key>NSPrivacyCollectedDataTypes</key>
	<array>
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypePreciseLocation</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<true/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypeFitness</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<true/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypeEmailAddress</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<true/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypeName</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<true/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypeUserID</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<true/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypePhotosorVideos</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<true/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypeOtherUserContent</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<true/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
		<!-- Sentry (E0.8): diagnostica non collegata all'account. -->
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypeCrashData</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<false/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypePerformanceData</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<false/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
	</array>
</dict>
</plist>
```

`ios/KiteWatch/PrivacyInfo.xcprivacy` (nuovo) — il watch non ha account: posizione e metriche escono dall'orologio solo verso l'iPhone accoppiato, quindi non sono collegate a un identificativo:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>NSPrivacyTracking</key>
	<false/>
	<key>NSPrivacyTrackingDomains</key>
	<array/>
	<key>NSPrivacyAccessedAPITypes</key>
	<array>
		<dict>
			<!-- AppModel sceglie la sessione da recuperare per data di ultima
			     modifica, CrashSafeStore legge la dimensione del proprio file:
			     entrambi dentro il container dell'app. -->
			<key>NSPrivacyAccessedAPIType</key>
			<string>NSPrivacyAccessedAPICategoryFileTimestamp</string>
			<key>NSPrivacyAccessedAPITypeReasons</key>
			<array>
				<string>C617.1</string>
			</array>
		</dict>
		<dict>
			<!-- `@AppStorage(SportPreference.storageKey)` in StartView: lo
			     sport scelto, letto e scritto solo dal watch. -->
			<key>NSPrivacyAccessedAPIType</key>
			<string>NSPrivacyAccessedAPICategoryUserDefaults</string>
			<key>NSPrivacyAccessedAPITypeReasons</key>
			<array>
				<string>CA92.1</string>
			</array>
		</dict>
	</array>
	<key>NSPrivacyCollectedDataTypes</key>
	<array>
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypePreciseLocation</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<false/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataTypeFitness</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<false/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<false/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
				<string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
			</array>
		</dict>
	</array>
</dict>
</plist>
```

`ios/Runner/Info.plist` — fra `CFBundleVersion` e `LSRequiresIPhoneOS`:

```xml
	<key>ITSAppUsesNonExemptEncryption</key>
	<false/>
```

e, nel blocco `NS*`, la sola chiave Health che resta (rimuovi le due righe di `NSHealthShareUsageDescription`):

```xml
	<key>NSHealthUpdateUsageDescription</key>
	<string>Kite saves the sessions recorded on your Apple Watch as workouts in Health, with the heart rate and calories the watch measures during them.</string>
```

`ios/Runner.xcodeproj/project.pbxproj` — nelle tre build config del target KiteWatch (righe 600-603, 760-763, 950-953) elimina la riga `INFOPLIST_KEY_NSHealthShareUsageDescription = …;` e sostituisci quella `Update` con:

```
				INFOPLIST_KEY_NSHealthUpdateUsageDescription = "Kite saves the sessions recorded on your Apple Watch as workouts in Health, with the heart rate and calories the watch measures during them.";
```

`ios/Runner/en.lproj/InfoPlist.strings` (togli la riga `NSHealthShareUsageDescription`, riscrivi la `Update`):

```
"NSHealthUpdateUsageDescription" = "Kite saves the sessions recorded on your Apple Watch as workouts in Health, with the heart rate and calories the watch measures during them.";
```

`ios/Runner/it.lproj/InfoPlist.strings` e `ios/KiteWatch/it.lproj/InfoPlist.strings`:

```
"NSHealthUpdateUsageDescription" = "Kite salva come allenamenti in Salute le sessioni registrate dall'Apple Watch, con la frequenza cardiaca e le calorie che l'orologio misura durante la sessione.";
```

`ios/KiteWatch/en.lproj/InfoPlist.strings`: stessa riga EN del Runner (le altre chiavi restano invariate in tutti e quattro i file).

`tool/add_privacy_manifests.rb` (nuovo):

```ruby
#!/usr/bin/env ruby
# Registra i due PrivacyInfo.xcprivacy nelle Resources dei target Runner e
# KiteWatch (senza, il file resta nel repo ma non entra nel bundle e il
# Privacy Report di Xcode continua a essere vuoto). Idempotente: rieseguirlo
# non duplica nulla. Uso: ruby tool/add_privacy_manifests.rb
# Stesso stile di tool/add_l10n_resources.rb (gem xcodeproj già richiesta da
# tool/add_watch_target.rb).
require 'xcodeproj'

PROJ_PATH = 'ios/Runner.xcodeproj'
MANIFEST = 'PrivacyInfo.xcprivacy'

proj = Xcodeproj::Project.open(PROJ_PATH)

def add_manifest(proj, target, dir)
  abort("manca ios/#{dir}/#{MANIFEST}") unless File.exist?("ios/#{dir}/#{MANIFEST}")
  group = proj.main_group.find_subpath(dir, true)
  ref = group.files.find { |f| f.display_name == MANIFEST } || group.new_file(MANIFEST)
  return if target.resources_build_phase.files_references.include?(ref)

  target.resources_build_phase.add_file_reference(ref, true)
end

runner = proj.targets.find { |t| t.name == 'Runner' } or abort('target Runner assente')
watch = proj.targets.find { |t| t.name == 'KiteWatch' } or abort('target KiteWatch assente (ruby tool/add_watch_target.rb)')

add_manifest(proj, runner, 'Runner')
add_manifest(proj, watch, 'KiteWatch')

proj.save
puts 'ok'
```

Eseguirlo una volta: `ruby tool/add_privacy_manifests.rb`.

- [ ] **Step 4: Esegui e verifica che passi**

```bash
ruby tool/add_privacy_manifests.rb
plutil -lint ios/Runner/PrivacyInfo.xcprivacy ios/KiteWatch/PrivacyInfo.xcprivacy ios/Runner/Info.plist
for f in ios/Runner/*.lproj/InfoPlist.strings ios/KiteWatch/*.lproj/InfoPlist.strings; do plutil -lint "$f"; done
flutter test test/tool/ios_privacy_test.dart test/tool/ios_l10n_test.dart
flutter analyze
flutter build ios --no-codesign --dart-define-from-file=.env.app
ls build/ios/iphoneos/Runner.app/PrivacyInfo.xcprivacy \
   build/ios/iphoneos/Runner.app/Watch/KiteWatch.app/PrivacyInfo.xcprivacy
```

Atteso: `ok` dallo script, `OK` da ogni `plutil -lint`, 9 test verdi, 0 issue, build riuscita e i due manifest presenti nei bundle. Controllo finale del comportamento HealthKit sul device (nessuna sheet che parli di lettura): avvia una sessione dal Watch → la richiesta HealthKit elenca solo la scrittura (allenamenti, frequenza cardiaca, energia attiva). In Xcode, *Product → Archive → Generate Privacy Report* produce ora un report non vuoto (è il documento da confrontare con l'etichetta App Privacy in E11).

- [ ] **Step 5: Commit**

```bash
git add ios/Runner/PrivacyInfo.xcprivacy ios/KiteWatch/PrivacyInfo.xcprivacy \
        ios/Runner/Info.plist ios/Runner.xcodeproj/project.pbxproj \
        ios/Runner/en.lproj/InfoPlist.strings ios/Runner/it.lproj/InfoPlist.strings \
        ios/KiteWatch/en.lproj/InfoPlist.strings ios/KiteWatch/it.lproj/InfoPlist.strings \
        tool/add_privacy_manifests.rb test/tool/ios_privacy_test.dart test/tool/ios_l10n_test.dart
git commit -m "feat(ios): PrivacyInfo.xcprivacy per Runner e KiteWatch, export compliance e purpose string HealthKit veritiere (N134, N60, N241)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```
