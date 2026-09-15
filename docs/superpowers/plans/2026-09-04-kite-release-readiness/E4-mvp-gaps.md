## E4 — Funzionalità Must mancanti (MVP)

Chiudere i buchi funzionali "Must" della spec (§3, §8) che oggi sono affordance finte o assenti: logout, impostazioni profilo modificabili, quiver/diario, editing e rimozione di sessioni pubblicate, cancellazione e crop delle sessioni locali, liste bloccati/follower e ricerca rider, filtri reali di feed e leaderboard, permessi onboarding onesti, export GPX/JSON.

**Ordine e dipendenze**: E4.1 → E4.2 → E4.3 → E4.4 → E4.5 → E4.6 → E4.7 → E4.8 → E4.9 → E4.10 → E4.11 → E4.12 → E4.13 → E4.14 → E4.15 → E4.16 → E4.17 → E4.18 (ognuno riusa firme introdotte dal precedente; E4.9 ed E4.16 sono indipendenti e possono anticipare; E4.17 è il debito aperto da E4.2 e va **dopo** E4.13, terzo chiamante della sheet; E4.18 è il debito aperto da E4.4 e va **dopo** E4.7, secondo kind di outbox con lo stesso problema). Va eseguito dopo E0 (working tree committato, `flutter test` verde) e dopo E1 per i task E4.5/E4.12: E1 introduce il percorso di scrittura di `spot_id` (senza di esso il filtro SPOT del feed resta corretto ma vuoto per le sessioni pubblicate senza spot) e deve riusare `SessionDao.updateMeta`/`saveSessionMeta` di E4.5 invece di introdurre un secondo percorso per notes/feeling. Nessuna migration Supabase nuova: `sessions_delete_own`, `tracks_own for all`, `blocked_own for all`, `follows_select`, `profiles_select` esistono già. E7 (l10n) sostituirà le stringhe hardcoded introdotte qui; E9 aggiunge "Elimina account" accanto a "Esci"; E5 tocca le righe `Watch app` e versione footer che qui restano invariate.

**Difetti coperti**

- E4.1 — A18 (nessun logout raggiungibile; footer promette cancellazione inesistente — la cancellazione vera è E9)
- E4.2 — A17 (home spot/sport/livello mai più modificabili), A75 (`Session privacy: FOLLOWERS` falso), N84 (ingranaggio profilo senza onTap)
- E4.3 — A73 (righe settings con chevron ma senza azione; Units mai applicato)
- E4.4 — A64 (`+ ADD GEAR` bottone finto, nessun editor quiver)
- E4.5 — A16 (diario: note/feeling/gear della sessione non editabili, `updateMeta` senza chiamanti)
- E4.6 — A20 (visibilità non modificabile dopo publish; duplicati in outbox)
- E4.7 — A22 (nessun modo di rimuovere una sessione dalla community)
- E4.8 — N65 (nessuna cancellazione di sessione locale)
- E4.9 — N235 (metriche mai ricalcolabili su un intervallo; payload grezzo non conservato)
- E4.10 — N37 (UI di crop/edit traccia assente)
- E4.11 — N240 (export GPX/JSON inesistente, riga `Export my data` inerte)
- E4.12 — A60 (filtri SPOT/FOLLOWING del feed non filtrano)
- E4.13 — A102 (`CHANGE ›` in leaderboard è finto)
- E4.14 — A56 (sblocco promesso "dalle impostazioni" ma inesistente)
- E4.15 — N53 (nessuna ricerca rider, contatori follower/following non apribili)
- E4.16 — A70 (step 4 onboarding promette permessi che l'app iPhone non chiede), N242 (toggle Apple Health decorativo e copy "Everything works without it" falsa)
- E4.17 — nessun difetto d'audit: debito di duplicazione lasciato aperto da E4.2 (ricerca spot in due UI)
- E4.18 — nessun difetto d'audit: debito lasciato aperto da E4.4 (una scrittura di sync che non passa non ha una superficie utente)

---

### Task E4.1: Logout dal profilo (`signOutAction` + sheet account)

**Chiude:** A18
**Files:**
- Create: `lib/data/remote/auth_actions.dart`
- Modify: `lib/ui/screens/profile/profile_screen.dart:84-86` (`_kFootnote`), `:186-190` (call site `_AccountRow`), `:317-353` (`_AccountRow`)
- Test: `test/ui/profile_paywall_test.dart` (fake `_FakeAuthClient` :112-137, nuovo test nel gruppo `ProfileScreen`)
**Interfaces:**
- Consumes: `AuthRepository.signOut()` (`lib/data/remote/auth_repository.dart:164`), `authRepositoryProvider`/`authUserProvider` (`supabase_providers.dart:26,37`), `myProfileProvider`, `profileCountsProvider`, `miniProfileProvider` (`profile_repository.dart:493,506,527`), `blockedUserIdsProvider`, `feedPostsProvider` (`feed_providers.dart:43,130`), `leaderboardProvider` (`leaderboard_providers.dart:256`), `spotGroupProvider` (`spot_repository.dart:305`)
- Produces: `Future<void> signOutAction(WidgetRef ref)` in `lib/data/remote/auth_actions.dart`; `_AccountRow({required onSignInTap, required onSignOutTap})`; key `ValueKey('profile-signout-row')` sulla voce "Esci" della sheet

- [ ] **Step 1: Scrivi il test che fallisce**

In `test/ui/profile_paywall_test.dart` estendi il fake esistente (`_FakeAuthClient`, righe 112-137) con un contatore e aggiungi il test nel gruppo `ProfileScreen (ui-spec §3 10.1)`:

```dart
// dentro class _FakeAuthClient (dopo `final User _user;`)
  int signOutCalls = 0;

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
```

```dart
    testWidgets('signed in: tapping the account row opens the account sheet and Esci signs out', (
      tester,
    ) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      final _FakeAuthClient auth = _FakeAuthClient(_fakeUser('user-1'));

      await tester.pumpWidget(
        _profileApp(
          prefs,
          db,
          extraOverrides: [
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(auth)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Riga account cliccabile anche da loggati (era `onTap: null`).
      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-signout-row')), findsOneWidget);
      expect(find.textContaining('resteranno sul telefono'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile-signout-row')));
      await tester.pumpAndSettle();
      expect(auth.signOutCalls, 1);
      // La sheet si chiude dopo il logout.
      expect(find.byKey(const ValueKey('profile-signout-row')), findsNothing);

      await _settle(tester);
    });

    testWidgets('footer no longer promises an account deletion that does not exist', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      expect(find.textContaining('Delete your account'), findsNothing);
      expect(find.textContaining('iCloud'), findsNothing);

      await _settle(tester);
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/profile_paywall_test.dart` → i due test nuovi falliscono: il primo con `Expected: exactly one matching candidate / Actual: _KeyWidgetFinder:<Found 0 widgets with key [<'profile-signout-row'>]>` (la riga account ha `onTap: null`), il secondo con `Found 1 widget with text containing "Delete your account"`.

- [ ] **Step 3: Implementazione minima**

`lib/data/remote/auth_actions.dart` (nuovo):

```dart
/// Azioni auth a livello app (non di repository): il logout deve
/// invalidare ogni cache che dipende dall'utente corrente, altrimenti
/// feed/leaderboard/profilo restano quelli dell'account precedente finché
/// l'app non viene riavviata. `authUserProvider` emette già `null` da solo
/// via `AuthRepository.userChanges`.
///
/// Outbox: le entry `publish_session`/`update_session_meta` non vengono
/// toccate. Al prossimo drain `SyncService` trova `currentUserId == null`,
/// lancia `SyncAuthException` e si mette in pausa; `syncResumeProvider` lo
/// riattiva al prossimo accesso. Le sessioni in coda restano quindi sul
/// telefono e partono con l'account che farà login — la sheet lo dice
/// all'utente prima del tap su "Esci".
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../community/feed_providers.dart';
import '../community/leaderboard_providers.dart';
import '../community/profile_repository.dart';
import '../community/spot_repository.dart';
import 'auth_repository.dart';
import 'supabase_providers.dart';

Future<void> signOutAction(WidgetRef ref) async {
  final AuthRepository? repo = ref.read(authRepositoryProvider);
  if (repo == null) return;
  await repo.signOut();
  ref.invalidate(myProfileProvider);
  ref.invalidate(profileCountsProvider);
  ref.invalidate(miniProfileProvider);
  ref.invalidate(blockedUserIdsProvider);
  ref.invalidate(feedPostsProvider);
  ref.invalidate(leaderboardProvider);
  ref.invalidate(spotGroupProvider);
}
```

`lib/ui/screens/profile/profile_screen.dart`:

```dart
// riga 84-86 — il footer non promette più una cancellazione che non esiste
// (E9 la aggiunge davvero e ripristina la frase). Nessun iCloud: le
// sessioni stanno sul device e, se pubblicate, sul backend.
const String _kFootnote =
    'v0.1.0 (1) · Sessions are stored on this device; published sessions '
    'are also kept on our servers.';
```

```dart
// import in cima
import 'package:flutter/foundation.dart' show debugPrintStack;
import '../../../data/remote/auth_actions.dart';
```

```dart
// riga 186-190 — call site
              _AccountRow(
                colors: colors,
                user: authUser,
                onSignInTap: () => ensureSignedIn(context, ref),
                onSignOutTap: () => _showAccountSheet(context, ref, colors),
              ),
```

```dart
// sostituisce _AccountRow (righe 317-353)
class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.colors,
    required this.user,
    required this.onSignInTap,
    required this.onSignOutTap,
  });

  final KiteColors colors;
  final User? user;
  final VoidCallback onSignInTap;
  final VoidCallback onSignOutTap;

  @override
  Widget build(BuildContext context) {
    final bool signedIn = user != null;
    return Container(
      key: const ValueKey('profile-account-row'),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairlineSubtle),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      clipBehavior: Clip.antiAlias,
      child: _SettingsRow(
        colors: colors,
        label: signedIn ? (user!.email ?? 'Account Apple collegato') : 'OSPITE',
        subtitle: signedIn
            ? 'Community collegata · tocca per uscire'
            : 'Accedi per pubblicare e seguire altri rider',
        trailingDotColor: signedIn ? colors.ok : null,
        onTap: signedIn ? onSignOutTap : onSignInTap,
      ),
    );
  }
}

/// Sheet account: spiega cosa succede alle sessioni in coda, poi "Esci".
/// "Elimina account" arriva in E9 come seconda voce di questa stessa sheet.
Future<void> _showAccountSheet(BuildContext context, WidgetRef ref, KiteColors colors) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => _AccountSheet(colors: colors),
  );
}

class _AccountSheet extends ConsumerStatefulWidget {
  const _AccountSheet({required this.colors});

  final KiteColors colors;

  @override
  ConsumerState<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends ConsumerState<_AccountSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _signOut() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await signOutAction(ref);
      if (mounted) Navigator.of(context).pop();
    } catch (e, st) {
      debugPrintStack(stackTrace: st, label: 'signOutAction: $e');
      if (mounted) setState(() => _error = 'Uscita non riuscita. Riprova.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = widget.colors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Account', style: KiteText.titleSm(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              'Le sessioni registrate e quelle in coda di pubblicazione '
              'resteranno sul telefono: verranno pubblicate con il prossimo '
              'account che accede.',
              style: KiteText.body(color: colors.textSecondary),
            ),
            if (_error != null) ...[
              const SizedBox(height: KiteSpacing.s3),
              Text(_error!, style: KiteText.note(color: colors.alert)),
            ],
            const SizedBox(height: KiteSpacing.s4),
            Semantics(
              button: true,
              label: 'Esci',
              child: InkWell(
                key: const ValueKey('profile-signout-row'),
                onTap: _busy ? null : _signOut,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _busy ? 'Uscita…' : 'Esci',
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
          ],
        ),
      ),
    );
  }
}
```

Aggiorna il doc comment di libreria (righe 38-45, "no tap action yet") e il test esistente alla riga 340 (`'signed in: account row ...'`) se asserisce `onTap == null`: ora la riga è cliccabile.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/profile_paywall_test.dart` → tutti verdi (inclusi i 2 nuovi). `flutter analyze` → 0 issue.

- [ ] **Step 5: Commit**

```
git add lib/data/remote/auth_actions.dart lib/ui/screens/profile/profile_screen.dart test/ui/profile_paywall_test.dart
git commit -m "feat(profile): logout dalla riga account con sheet e invalidazione cache (A18)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.2: Impostazioni identità modificabili (sport, livello, home spot, privacy default) + CTA home spot in Home

**Chiude:** A17, A75, N84
**Files:**
- Create: `lib/ui/foundation/widgets/choice_sheet.dart`, `lib/ui/foundation/widgets/spot_picker_sheet.dart`
- Modify: `lib/data/providers.dart:38-47` (chiavi) e `:75-78` (nuovo pref `defaultVisibility`), `lib/ui/screens/profile/profile_screen.dart:63` (import mock_data da rimuovere), `:106-114` (`_homeSpotName`), `:158-219` (`ProfileScreen` → stateful con anchor), `:223-308` (`_IdentityHeader`), `:780-853` (`_SettingsCard`), `lib/ui/screens/home/home_screen.dart:121-133`, `lib/ui/screens/session/session_detail_screen.dart:1476-1485` (`initState`/`_indexForVisibility`)
- Test: `test/ui/profile_paywall_test.dart`, `test/ui/home_test.dart`, `test/ui/session_detail_test.dart:22-30` (override prefs)
**Interfaces:**
- Consumes: `spotSearchProvider`, `spotInfoRealProvider`, `homeSpotIdProvider`, `spotRepositoryProvider` (`spot_repository.dart:174,158,151,144`), `KitePreferences.setSport/setLevel/setHomeSpot`, `SpotInfo` (`community_models.dart:168`), `OnboardingSelectableCard` (`onboarding_common.dart:208`)
- Produces: `KitePreferences.defaultVisibility` (`String`, default `'private'`) + `setDefaultVisibility(String)`; `Future<String?> showChoiceSheet(BuildContext, {required String title, required List<ChoiceOption> options, required String? selected})` con `class ChoiceOption { const ChoiceOption(this.value, this.label, {this.caption}); }`; `Future<SpotInfo?> showSpotPickerSheet(BuildContext, WidgetRef)`; keys `profile-sport-row`, `profile-level-row`, `profile-homespot-row`, `profile-privacy-row`, `profile-settings-icon`, `home-set-spot-cta`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/profile_paywall_test.dart` — aggiungi in cima un fake spot api (stesso pattern di `test/ui/onboarding_test.dart:18-39`) e i test nel gruppo `ProfileScreen`. Aggiorna l'asserzione esistente della riga 302-305: `'pref_home_spot': 'lo-stagnone'` è un id legacy non-uuid, quindi trattato come non impostato: la caption diventa `'WING + KITE · ADVANCED · NO HOME SPOT'`.

```dart
import 'package:kite/data/community/spot_repository.dart';

const String _kSpotUuid = '550e8400-e29b-41d4-a716-446655440000';

class _FakeSpotApi implements SpotApi {
  final List<Map<String, dynamic>> rows = [
    {'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.87, 'lon': 12.45, 'country': 'IT'},
  ];

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => [
    for (final row in rows)
      if ((row['name'] as String).toLowerCase().contains(query.toLowerCase())) row,
  ];

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    for (final row in rows) {
      if (row['id'] == id) return row;
    }
    return null;
  }
}
```

```dart
    testWidgets('Sport row opens a picker and persists the choice into prefs', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({'pref_sport': 'wing'});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-sport-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kitesurf'));
      await tester.pumpAndSettle();

      expect(prefs.sport, 'kite');
      expect(find.textContaining('KITE · INTERMEDIATE'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('Session privacy row shows the real default (PRIVATE) and persists a change', (
      tester,
    ) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      expect(find.text('FOLLOWERS ›'), findsNothing);
      expect(find.text('PRIVATE ›'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile-privacy-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Follower'));
      await tester.pumpAndSettle();

      expect(prefs.defaultVisibility, 'followers');
      expect(find.text('FOLLOWERS ›'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('Home spot row: picking a search result persists the uuid and updates the caption', (
      tester,
    ) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(
        _profileApp(
          prefs,
          db,
          extraOverrides: [
            spotRepositoryProvider.overrideWithValue(SpotRepository(_FakeSpotApi())),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('NO HOME SPOT'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile-homespot-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'stag');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lo Stagnone'));
      await tester.pumpAndSettle();

      expect(prefs.homeSpot, _kSpotUuid);
      expect(find.textContaining('LO STAGNONE'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('the cog next to the avatar scrolls to Settings (it is a real button now)', (
      tester,
    ) async {
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      final Finder cog = find.byKey(const ValueKey('profile-settings-icon'));
      expect(tester.getSemantics(cog).hasFlag(SemanticsFlag.isButton), isTrue);
      await tester.tap(cog);
      await tester.pumpAndSettle();
      expect(find.text('Gear / Quiver'), findsOneWidget);
      await _settle(tester);
    });
```

`test/ui/home_test.dart` — nel gruppo `Home spot hero`, nel test `'no home spot set: ...'` (riga 106) aggiungi dopo `expect(find.text('LAST SESSION'), findsOneWidget);`:

```dart
      // Senza home spot la fascia collassa, ma resta UNA affordance per
      // impostarlo (A17): un outline button, mai la tile '+' finta.
      expect(find.byKey(const ValueKey('home-set-spot-cta')), findsOneWidget);
      expect(find.text('SET YOUR HOME SPOT'), findsOneWidget);
```

`test/ui/session_detail_test.dart:22-30` — `_appWith` deve ora fornire anche `preferencesProvider` (la sezione Condividi legge la privacy di default):

```dart
import 'package:shared_preferences/shared_preferences.dart';

Widget _appWith(KiteDb db, String sessionId, {KitePreferences? prefs}) {
  return ProviderScope(
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      if (prefs != null) preferencesProvider.overrideWithValue(prefs),
    ],
    child: MaterialApp(theme: kiteDarkTheme, home: SessionDetailScreen(sessionId: sessionId)),
  );
}

Future<KitePreferences> _prefs([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  return KitePreferences(await SharedPreferences.getInstance());
}
```

e in ogni `tester.pumpWidget(_appWith(db, '...'))` esistente passa `prefs: await _prefs()`. Nuovo test:

```dart
  testWidgets('never-published session pre-selects the default visibility pref', (tester) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(
      _appWith(db, 'dev-seed-wing-pb', prefs: await _prefs({'pref_default_visibility': 'followers'})),
    );
    await tester.pumpAndSettle();

    final KiteSegmentedControl control = tester.widget(find.byType(KiteSegmentedControl));
    expect(control.selectedIndex, 1); // private=0, followers=1, public=2
    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/profile_paywall_test.dart test/ui/home_test.dart test/ui/session_detail_test.dart` → compile error `The getter 'defaultVisibility' isn't defined for the type 'KitePreferences'` e, dopo lo stub, `Found 0 widgets with key [<'profile-sport-row'>]`, `Found 0 widgets with key [<'home-set-spot-cta'>]`.

- [ ] **Step 3: Implementazione minima**

`lib/data/providers.dart` — aggiungi la chiave e il pref:

```dart
  static const String _kDefaultVisibility = 'pref_default_visibility';

  /// Visibilità proposta al primo publish di una sessione:
  /// `'private'` (default, allineato a `Sessions.visibility` in db.dart),
  /// `'followers'` o `'public'`. Solo un default del selettore — non cambia
  /// mai da sola la visibilità di una sessione già pubblicata.
  String get defaultVisibility => _prefs.getString(_kDefaultVisibility) ?? 'private';
  Future<void> setDefaultVisibility(String value) => _prefs.setString(_kDefaultVisibility, value);
```

`lib/ui/foundation/widgets/choice_sheet.dart` (nuovo):

```dart
/// Sheet di scelta singola riusata dalle righe settings (sport, livello,
/// privacy, unità). Ritorna il `value` scelto o `null` se chiusa.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';
import '../typography.dart';
import 'kite_context.dart';
import 'mono_label.dart';

class ChoiceOption {
  const ChoiceOption(this.value, this.label, {this.caption});

  final String value;
  final String label;
  final String? caption;
}

Future<String?> showChoiceSheet(
  BuildContext context, {
  required String title,
  required List<ChoiceOption> options,
  required String? selected,
}) {
  final KiteColors colors = context.kiteColors;
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: colors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MonoLabel(title, color: colors.textTertiary),
            const SizedBox(height: KiteSpacing.s3),
            for (final ChoiceOption option in options)
              Semantics(
                button: true,
                selected: option.value == selected,
                label: option.label,
                child: InkWell(
                  onTap: () => Navigator.of(sheetContext).pop(option.value),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.centerLeft,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(option.label, style: KiteText.body(color: colors.textPrimary)),
                              if (option.caption != null)
                                Text(option.caption!, style: KiteText.note(color: colors.textTertiary)),
                            ],
                          ),
                        ),
                        if (option.value == selected)
                          Text('✓', style: KiteText.body(color: colors.signal)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
```

`lib/ui/foundation/widgets/spot_picker_sheet.dart` (nuovo — stessa ricerca debounced di `step3_home_spot.dart:58-150`, riusata da Profilo, Home ed E4.13 Leaderboard):

```dart
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/community/spot_repository.dart';
import '../../../domain/community_models.dart';
import '../icons.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_context.dart';
import 'mono_label.dart';

const Duration _kDebounce = Duration(milliseconds: 300);

/// Ritorna lo spot scelto o `null` (chiusa senza scelta / offline).
Future<SpotInfo?> showSpotPickerSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<SpotInfo>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => const SpotPickerSheet(),
  );
}

class SpotPickerSheet extends ConsumerStatefulWidget {
  const SpotPickerSheet({super.key});

  @override
  ConsumerState<SpotPickerSheet> createState() => _SpotPickerSheetState();
}

class _SpotPickerSheetState extends ConsumerState<SpotPickerSheet> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(_kDebounce, () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final bool offline = ref.watch(spotRepositoryProvider) == null;
    final AsyncValue<List<SpotInfo>> results = (_query.isEmpty || offline)
        ? const AsyncValue.data(<SpotInfo>[])
        : ref.watch(spotSearchProvider(_query));
    final List<SpotInfo> spots = results.valueOrNull ?? const [];
    final String status = offline
        ? 'Serve una connessione per cercare uno spot.'
        : _query.isEmpty
        ? 'Cerca uno spot per nome.'
        : (spots.isEmpty && !results.isLoading)
        ? 'Nessuno spot trovato.'
        : '';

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
          children: [
            Text('Scegli uno spot', style: KiteText.titleSm(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairline),
                borderRadius: BorderRadius.circular(KiteRadii.r2),
              ),
              child: Row(
                children: [
                  KiteIcon.search(color: colors.textTertiary, size: 18),
                  const SizedBox(width: KiteSpacing.s3),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      onChanged: _onChanged,
                      style: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: 'Search spots by name',
                        hintStyle: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textTertiary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: KiteSpacing.s4),
            if (status.isNotEmpty)
              Text(status, style: KiteText.note(color: colors.textTertiary))
            else ...[
              MonoLabel('Results', color: colors.textTertiary),
              const SizedBox(height: KiteSpacing.s2),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final SpotInfo spot in spots)
                      Semantics(
                        button: true,
                        label: spot.name,
                        child: InkWell(
                          onTap: () => Navigator.of(context).pop(spot),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 48),
                            alignment: Alignment.centerLeft,
                            child: Row(
                              children: [
                                KiteIcon.spot(color: colors.textTertiary, size: 18),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(spot.name, style: KiteText.body(color: colors.textPrimary)),
                                      Text(spot.cityRegion.toUpperCase(), style: KiteText.note(color: colors.textTertiary)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
```

`lib/ui/screens/profile/profile_screen.dart`:

```dart
// rimuovi `import '../../../data/mock/mock_data.dart';` (riga 63) e la
// funzione `_homeSpotName` (righe 106-114); aggiungi:
import '../../../data/community/spot_repository.dart';
import '../../../domain/community_models.dart';
import '../../foundation/widgets/choice_sheet.dart';
import '../../foundation/widgets/spot_picker_sheet.dart';

const List<ChoiceOption> kSportOptions = [
  ChoiceOption('wing', 'Wingfoil'),
  ChoiceOption('kite', 'Kitesurf'),
  ChoiceOption('both', 'Both', caption: 'Pick per session on the Watch'),
];
const List<ChoiceOption> kLevelOptions = [
  ChoiceOption('learning', 'Learning'),
  ChoiceOption('intermediate', 'Intermediate'),
  ChoiceOption('advanced', 'Advanced'),
];
/// Stessi valori wire di `_kVisibilityValues` in session_detail_screen.dart.
const List<ChoiceOption> kVisibilityOptions = [
  ChoiceOption('private', 'Privata', caption: 'Solo tu'),
  ChoiceOption('followers', 'Follower', caption: 'Chi ti segue'),
  ChoiceOption('public', 'Pubblica', caption: 'Tutti, anche senza account'),
];

/// Nome del home spot reale (uuid valido + fetch riuscito) o `null`.
final homeSpotNameProvider = Provider<String?>((ref) {
  final String? id = ref.watch(homeSpotIdProvider);
  if (id == null) return null;
  return ref.watch(spotInfoRealProvider(id)).valueOrNull?.name;
});
```

`ProfileScreen` diventa `ConsumerStatefulWidget` con `final GlobalKey _settingsKey = GlobalKey();` nello state; il `MonoLabel('Settings', ...)` (riga 203) riceve `key: _settingsKey`; `_IdentityHeader` riceve `onSettingsTap: () { final ctx = _settingsKey.currentContext; if (ctx != null) Scrollable.ensureVisible(ctx, duration: KiteDurations.tick, curve: kiteCurve); }`.

`_IdentityHeader` → `ConsumerWidget` con `onSettingsTap`; la caption diventa:

```dart
    final String? spotName = ref.watch(homeSpotNameProvider);
    final String caption =
        '${_sportLabel(prefs.sport)} · '
        '${(prefs.level ?? 'intermediate').toUpperCase()} · '
        '${(spotName ?? 'No home spot').toUpperCase()}';
```

e il `Container` decorativo (righe 289-304) diventa:

```dart
        Semantics(
          button: true,
          label: 'Settings',
          child: InkWell(
            key: const ValueKey('profile-settings-icon'),
            borderRadius: BorderRadius.circular(4),
            onTap: onSettingsTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.hairlineStrong),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: KiteIcon.gear(color: colors.textSecondary, size: 17),
                ),
              ),
            ),
          ),
        ),
```

`_SettingsCard` → `ConsumerWidget`; le righe (780-834) diventano (le righe Units/Lingua/Appearance/Watch/Measurement/Export/Gear restano come sono, E4.3 le tocca):

```dart
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final KitePreferences prefs = ref.watch(preferencesProvider);
    final String? homeSpotName = ref.watch(homeSpotNameProvider);

    Future<void> pick({
      required String title,
      required List<ChoiceOption> options,
      required String? selected,
      required Future<void> Function(String) save,
    }) async {
      final String? value = await showChoiceSheet(context, title: title, options: options, selected: selected);
      if (value == null || value == selected) return;
      await save(value);
      // `KitePreferences` legge live ma è un Provider costante: invalidarlo
      // fa ricostruire chi lo osserva (caption, homeSpotIdProvider,
      // leaderboardSportProvider) senza riavviare l'app.
      ref.invalidate(preferencesProvider);
    }

    final List<Widget> rows = [
      _SettingsRow(
        key: const ValueKey('profile-sport-row'),
        colors: colors,
        label: 'Sport',
        trailingText: _sportLabel(prefs.sport),
        onTap: () => pick(title: 'Sport', options: kSportOptions, selected: prefs.sport ?? 'wing', save: prefs.setSport),
      ),
      _SettingsRow(
        key: const ValueKey('profile-level-row'),
        colors: colors,
        label: 'Level',
        trailingText: (prefs.level ?? 'intermediate').toUpperCase(),
        onTap: () => pick(title: 'Level', options: kLevelOptions, selected: prefs.level ?? 'intermediate', save: prefs.setLevel),
      ),
      _SettingsRow(
        key: const ValueKey('profile-homespot-row'),
        colors: colors,
        label: 'Home spot',
        subtitle: 'Pinned on Home, default scope for the leaderboard',
        trailingText: (homeSpotName ?? 'NOT SET').toUpperCase(),
        onTap: () async {
          final SpotInfo? spot = await showSpotPickerSheet(context, ref);
          if (spot == null) return;
          await prefs.setHomeSpot(spot.id);
          ref.invalidate(preferencesProvider);
        },
      ),
      _SettingsRow(
        key: const ValueKey('profile-privacy-row'),
        colors: colors,
        label: 'Session privacy',
        subtitle: 'Proposed when you publish a session',
        trailingText: prefs.defaultVisibility.toUpperCase(),
        onTap: () => pick(
          title: 'Session privacy',
          options: kVisibilityOptions,
          selected: prefs.defaultVisibility,
          save: prefs.setDefaultVisibility,
        ),
      ),
      // ... righe esistenti Units, Lingua / Language, Appearance, Watch app,
      // Measurement & tolerance, Export my data, Gear / Quiver invariate
      // (la vecchia riga 'Session privacy' con 'FOLLOWERS' letterale, righe
      // 804-809, viene rimossa).
    ];
```

`lib/ui/screens/home/home_screen.dart:121-133` — ramo `else`:

```dart
              ] else ...[
                const SizedBox(height: KiteSpacing.s5),
                KiteOutlineButton(
                  key: const ValueKey('home-set-spot-cta'),
                  colors: colors,
                  label: 'Set your home spot',
                  onPressed: () async {
                    final SpotInfo? spot = await showSpotPickerSheet(context, ref);
                    if (spot == null) return;
                    await ref.read(preferencesProvider).setHomeSpot(spot.id);
                    ref.invalidate(preferencesProvider);
                  },
                ),
              ],
```

(import `../../foundation/widgets/kite_buttons.dart` e `../../foundation/widgets/spot_picker_sheet.dart`, `../../../data/providers.dart`.)

`lib/ui/screens/session/session_detail_screen.dart:1476-1480`:

```dart
  @override
  void initState() {
    super.initState();
    // Mai pubblicata: parte dalla privacy di default scelta in Profilo
    // (A75). Già pubblicata: mostra la visibilità reale della riga.
    final String initial = widget.syncStatus == 'local'
        ? ref.read(preferencesProvider).defaultVisibility
        : widget.visibility;
    _segmentIndex = _indexForVisibility(initial);
  }
```

(import `../../../data/providers.dart`.)

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/profile_paywall_test.dart test/ui/home_test.dart test/ui/session_detail_test.dart test/ui/onboarding_test.dart` → verdi. `flutter analyze` → 0 (il `mock_data.dart` import rimosso non lascia simboli orfani: `subscriptionStatusProvider` viene da `mock_providers.dart`).

- [ ] **Step 5: Commit**

```
git add lib/data/providers.dart lib/ui/foundation/widgets/choice_sheet.dart lib/ui/foundation/widgets/spot_picker_sheet.dart lib/ui/screens/profile/profile_screen.dart lib/ui/screens/home/home_screen.dart lib/ui/screens/session/session_detail_screen.dart test/ui/profile_paywall_test.dart test/ui/home_test.dart test/ui/session_detail_test.dart
git commit -m "feat(profile): sport, livello, home spot e privacy default modificabili; CTA home spot in Home (A17, A75, N84)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.3: Righe settings oneste + unità di misura reali

**Chiude:** A73
**Files:**
- Create: `lib/domain/units.dart`, `test/domain/units_test.dart`
- Modify: `lib/data/providers.dart` (nuovo `unitsProvider` in fondo al file), `lib/ui/screens/profile/profile_screen.dart:116-127` (`_unitsLabel`/`_localeLabel`), `_SettingsCard` righe Units/Lingua/Appearance/Export (post-E4.2), `:648-705` (`_PbGrid`), `:855-950` (`_SettingsRow`), `lib/ui/screens/session/session_detail_screen.dart:389-404` (speed tile), `:640-641` (`_MapPlate` distanceLabel), `:1058-1063` (`_HeroJumpCard` height), `lib/ui/screens/history/history_screen.dart:769-771` (`_SessionRow` value/unit), `lib/ui/screens/home/home_screen.dart:730,849` (`_LastSessionCard`)
- Test: `test/domain/units_test.dart`, `test/ui/profile_paywall_test.dart` (asserzioni 'METRES · KNOTS ›', 'ITALIANO ›' alle righe 320-322)
**Interfaces:**
- Consumes: `KitePreferences.units/setUnits` (`providers.dart:66-68`), `showChoiceSheet` (E4.2), `kMsToKt` (`format.dart:13`)
- Produces: `enum UnitSystem { metric, imperial }` con `UnitSystem.fromPref(String)`; `class UnitFormat { const UnitFormat(this.system); String get heightUnit; String get speedUnit; String get distanceUnit; String height(double m); String speedMs(double ms); String distanceM(double m); }`; `final unitsProvider = Provider<UnitFormat>`; `_SettingsRow` disegna `›` solo se `onTap != null`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/domain/units_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/units.dart';

void main() {
  test('metric keeps m / kt / km', () {
    const UnitFormat u = UnitFormat(UnitSystem.metric);
    expect(u.height(8.42), '8.42');
    expect(u.heightUnit, 'M');
    expect(u.speedMs(10), '19.4'); // 10 m/s = 19.44 kt
    expect(u.speedUnit, 'KT');
    expect(u.distanceM(12345), '12.3');
    expect(u.distanceUnit, 'KM');
  });

  test('imperial converts to ft / mph / mi', () {
    const UnitFormat u = UnitFormat(UnitSystem.imperial);
    expect(u.height(8.42), '27.62'); // 8.42 * 3.2808
    expect(u.heightUnit, 'FT');
    expect(u.speedMs(10), '22.4'); // 10 m/s = 22.37 mph
    expect(u.speedUnit, 'MPH');
    expect(u.distanceM(1609.344), '1.0');
    expect(u.distanceUnit, 'MI');
  });

  test('fromPref maps the stored string, unknown -> metric', () {
    expect(UnitSystem.fromPref('imperial'), UnitSystem.imperial);
    expect(UnitSystem.fromPref('metric'), UnitSystem.metric);
    expect(UnitSystem.fromPref('garbage'), UnitSystem.metric);
  });
}
```

`test/ui/profile_paywall_test.dart` — nel primo test sostituisci le asserzioni delle righe 320-322 e 325 con:

```dart
        expect(find.text('METRES · KNOTS ›'), findsOneWidget); // Units è tappabile
        expect(find.text('ITALIANO'), findsOneWidget); // Lingua è inerte: niente chevron
        expect(find.text('ITALIANO ›'), findsNothing);
        expect(find.text('Appearance'), findsNothing);
        expect(find.text('GPX · CSV'), findsNothing); // E4.11 la ri-attiva con GPX · JSON
```

e aggiungi:

```dart
    testWidgets('Units picker switches the PB grid to feet/mph', (tester) async {
      _useTallSurface(tester);
      await _insertSession(db, id: 's1', sport: Sport.wing, startedAt: DateTime.now(), durationS: 3600, maxSpeedMs: 10,
        jumps: const [Jump(tTakeoffMs: 1000, airtimeMs: 2000, heightM: 8.42, landingPeakG: 1.8)]);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();
      expect(find.text('8.42'), findsOneWidget);

      await tester.tap(find.text('Units'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feet · mph'));
      await tester.pumpAndSettle();

      expect(prefs.units, 'imperial');
      expect(find.text('27.62'), findsOneWidget);
      expect(find.text('BEST HEIGHT FT'), findsOneWidget);
      expect(find.text('22.4'), findsOneWidget);
      expect(find.text('FEET · MPH ›'), findsOneWidget);
      await _settle(tester);
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/domain/units_test.dart test/ui/profile_paywall_test.dart` → `Error: Couldn't resolve the package 'kite/domain/units.dart'`; dopo lo stub: `Found 1 widget with text "ITALIANO ›"`, `Found 0 widgets with text "27.62"`.

- [ ] **Step 3: Implementazione minima**

`lib/domain/units.dart`:

```dart
/// Sistema di unità dell'utente (`KitePreferences.units`). Le metriche sono
/// SEMPRE salvate in SI (m, m/s); la conversione avviene solo alla
/// formattazione, in un unico posto. Puro Dart: nessun import Flutter.
enum UnitSystem {
  metric,
  imperial;

  static UnitSystem fromPref(String value) => value == 'imperial' ? imperial : metric;
}

const double _kMsToKt = 1.9438444924;
const double _kMsToMph = 2.2369362921;
const double _kMToFt = 3.280839895;
const double _kMToMi = 0.000621371192;

class UnitFormat {
  const UnitFormat(this.system);

  final UnitSystem system;

  bool get _imperial => system == UnitSystem.imperial;

  String get heightUnit => _imperial ? 'FT' : 'M';
  String get speedUnit => _imperial ? 'MPH' : 'KT';
  String get distanceUnit => _imperial ? 'MI' : 'KM';

  /// Altezza salto/quota: 2 decimali (stessa precisione di `heightM`).
  String height(double meters, {int decimals = 2}) =>
      (_imperial ? meters * _kMToFt : meters).toStringAsFixed(decimals);

  /// Velocità da m/s: nodi (metric) o mph (imperial), 1 decimale.
  String speedMs(double ms, {int decimals = 1}) =>
      (_imperial ? ms * _kMsToMph : ms * _kMsToKt).toStringAsFixed(decimals);

  /// Distanza da metri: km o miglia, 1 decimale.
  String distanceM(double meters, {int decimals = 1}) =>
      (_imperial ? meters * _kMToMi : meters / 1000).toStringAsFixed(decimals);
}
```

`lib/data/providers.dart` (in fondo):

```dart
/// Formatter unità corrente — si ricostruisce con `preferencesProvider`
/// (che le righe settings invalidano dopo `setUnits`).
final unitsProvider = Provider<UnitFormat>(
  (ref) => UnitFormat(UnitSystem.fromPref(ref.watch(preferencesProvider).units)),
);
```

(import `../domain/units.dart`.)

`profile_screen.dart`:

```dart
const List<ChoiceOption> kUnitsOptions = [
  ChoiceOption('metric', 'Metres · knots'),
  ChoiceOption('imperial', 'Feet · mph'),
];
```

righe della `_SettingsCard` (dopo le 4 di E4.2):

```dart
      _SettingsRow(
        colors: colors,
        label: 'Units',
        trailingText: _unitsLabel(prefs.units),
        onTap: () => pick(title: 'Units', options: kUnitsOptions, selected: prefs.units, save: prefs.setUnits),
      ),
      // Inerte finché E7 non cabla `setLocale` a una localizzazione reale:
      // niente onTap ⇒ niente chevron (vedi _SettingsRow).
      _SettingsRow(colors: colors, label: 'Lingua / Language', trailingText: _localeLabel(prefs.locale)),
      // 'Appearance' rimossa: il tema segue il sistema (main.dart:109
      // `ThemeMode.system`) e non esiste alcuna preferenza da mostrare.
      _SettingsRow(colors: colors, label: 'Watch app', trailingText: 'ULTRA 2', trailingColor: colors.ok, trailingDotColor: colors.ok),
      _SettingsRow(colors: colors, label: 'Measurement & tolerance', subtitle: 'How we compute height and airtime', onTap: () => _showToleranceSheet(context, colors)),
      // 'Export my data' torna in E4.11 con un onTap reale.
      _SettingsRow(key: const ValueKey('profile-gear-row'), colors: colors, label: 'Gear / Quiver', onTap: () => context.push(KiteRoutes.gear)),
```

`_SettingsRow.build` (riga 935-943): il trailing diventa

```dart
              if (trailingText != null || onTap != null)
                Text(
                  onTap == null ? trailingText! : (trailingText == null ? '›' : '$trailingText ›'),
                  style: TextStyle(
                    fontFamily: trailingText == null ? 'Archivo' : 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: trailingText == null ? 13 : 11,
                    color: valueColor,
                  ),
                ),
```

`_PbGrid` diventa `ConsumerWidget` e legge `final UnitFormat units = ref.watch(unitsProvider);`:

```dart
              child: _PbCell(
                key: const ValueKey('profile-pb-best-height'),
                colors: colors,
                value: stats.bestHeightM == null ? '—' : units.height(stats.bestHeightM!),
                label: 'Best height ${units.heightUnit.toLowerCase()}',
                isPb: true,
              ),
// ...
              child: _PbCell(
                colors: colors,
                value: stats.topSpeedKt == null ? '—' : units.speedMs(stats.topSpeedKt! / kMsToKt),
                label: 'Top speed ${units.speedUnit.toLowerCase()}',
              ),
```

(`ProfileStats.topSpeedKt` è già in nodi: si torna a m/s con `kMsToKt` di `format.dart` — import `../../foundation/format.dart`.)

`session_detail_screen.dart`: `_metricTiles` riceve `required UnitFormat units` (chiamata a riga 189 con `units: ref.watch(unitsProvider)`), e:

```dart
  final String topSpeed = units.speedMs(metrics.speed.maxSpeedMs);
  final String speedLabel = 'Top speed ${units.speedUnit.toLowerCase()}';
  final Widget speedTile = topSpeedDeltaKt == null
      ? MetricTile.plain(colors: colors, value: topSpeed, label: speedLabel)
      : MetricTile.delta(
          colors: colors,
          value: topSpeed,
          label: speedLabel,
          deltaValue: units.speedMs(topSpeedDeltaKt.abs() / kMsToKt),
          deltaDirection: topSpeedDeltaKt >= 0 ? DeltaDirection.up : DeltaDirection.down,
        );
```

`_MapPlate` riceve `required UnitFormat units` e `distanceLabel = '${units.distanceM(widget.distanceM)} ${units.distanceUnit}'`; `_HeroJumpCard` riceve `units` e mostra `units.height(jump.heightM)` con `MonoLabel('Height ${units.heightUnit.toLowerCase()} · ±0.2', ...)` (la tolleranza ±0.2 m diventa `±0.7` ft quando imperial: `units.height(0.2, decimals: 1)`).

`history_screen.dart:769-771` (`_SessionRow` diventa `ConsumerWidget`, `units = ref.watch(unitsProvider)`):

```dart
    final String valueStr = bestHeight == null ? '—' : units.height(bestHeight);
    final String unitCaption = !hasJumps ? 'NO JUMPS' : (isPB ? '${units.heightUnit} · PB' : units.heightUnit);
```

`home_screen.dart:730` e `:849` (`_LastSessionCard` → `ConsumerWidget`): `heightStr = heroHeight == null ? '—' : units.height(heroHeight)` e `value: units.speedMs(topSpeedKt / kMsToKt)` con label unità `units.speedUnit`.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/domain/units_test.dart test/ui/profile_paywall_test.dart test/ui/session_detail_test.dart test/ui/history_test.dart test/ui/home_test.dart` → verdi (i test esistenti usano prefs vuote ⇒ metric ⇒ stringhe invariate). `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/domain/units.dart lib/data/providers.dart lib/ui/screens/profile/profile_screen.dart lib/ui/screens/session/session_detail_screen.dart lib/ui/screens/history/history_screen.dart lib/ui/screens/home/home_screen.dart test/domain/units_test.dart test/ui/profile_paywall_test.dart
git commit -m "feat(settings): righe inerti senza chevron, Appearance rimossa, unità metric/imperial applicate ai numeri (A73)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.4: Quiver — editor gear (crea/modifica/elimina) dietro `+` e `+ ADD GEAR`

**Chiude:** A64
**Files:**
- Create: `lib/data/gear_dao.dart`, `lib/ui/screens/gear/gear_edit_sheet.dart`, `test/data/gear_dao_test.dart`
- Modify: `lib/data/db.dart:98-101` (`@DriftDatabase(daos: [SessionDao, GearDao])` + import), `lib/ui/screens/gear/gear_screen.dart:236-317` (`_Header`/`_AddButton`), `:321-378` (`_EmptyState`), `:691-802` (`_GearRow` tap), `:382-461` (`_FeaturedCard` tap)
- Test: `test/data/gear_dao_test.dart`, `test/ui/gear_test.dart`
**Interfaces:**
- Consumes: `GearItems`/`SessionGear` (`db.dart:59-75`), `gearRollupProvider`/`GearRollupItem` (`session_providers.dart:176-241`), `kiteDbProvider`, `KitePrimaryButton`, `KiteFilterRow`, `uuid` (già in pubspec)
- Produces: `class GearDao extends DatabaseAccessor<KiteDb>` con `Future<void> insertGear({required String id, required String kind, required String name, required String sizeLabel})`, `Future<void> updateGear({required String id, required String kind, required String name, required String sizeLabel})`, `Future<void> deleteGear(String id)` (rimuove prima i link `SessionGear`); `KiteDb.gearDao`; `const List<String> kGearKinds = ['wing', 'kite', 'board', 'foil']`; `Future<void> showGearEditSheet(BuildContext context, WidgetRef ref, {GearRow? existing})`; keys `gear-add-button`, `gear-name-field`, `gear-size-field`, `gear-save-button`, `gear-delete-button`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/gear_dao_test.dart`:

```dart
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/metrics/metrics_engine.dart';

import '../fixtures/synth.dart';

void main() {
  late KiteDb db;

  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('insert, update, delete gear; delete also drops session_gear links', () async {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack);

    await db.gearDao.insertGear(id: 'g1', kind: 'wing', name: 'Duotone Slick', sizeLabel: '5.0');
    await db.into(db.sessionGear).insert(
      SessionGearCompanion.insert(sessionId: 'synth-kite-1', gearId: 'g1'));

    await db.gearDao.updateGear(id: 'g1', kind: 'wing', name: 'Duotone Slick', sizeLabel: '6.0');
    final GearRow updated = await (db.select(db.gearItems)..where((t) => t.id.equals('g1'))).getSingle();
    expect(updated.sizeLabel, '6.0');

    await db.gearDao.deleteGear('g1');
    expect(await db.select(db.gearItems).get(), isEmpty);
    // PRAGMA foreign_keys = ON: senza la delete preventiva dei link la
    // cancellazione del gear fallirebbe con FK violation.
    expect(await db.select(db.sessionGear).get(), isEmpty);
  });
}
```

`test/ui/gear_test.dart` — aggiungi (l'harness `_appWith` resta; la sheet non naviga):

```dart
  testWidgets('+ ADD GEAR opens the editor and saving inserts a real quiver item', (tester) async {
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    await tester.tap(find.text('+ ADD GEAR'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('gear-name-field')), findsOneWidget);

    await tester.tap(find.text('KITE'));
    await tester.enterText(find.byKey(const ValueKey('gear-name-field')), 'North Reach');
    await tester.enterText(find.byKey(const ValueKey('gear-size-field')), '9.0');
    await tester.tap(find.byKey(const ValueKey('gear-save-button')));
    await tester.pumpAndSettle();

    final List<GearRow> rows = await db.select(db.gearItems).get();
    expect(rows, hasLength(1));
    expect(rows.single.kind, 'kite');
    expect(rows.single.name, 'North Reach');
    expect(find.text('North Reach'), findsOneWidget);
    expect(find.text('No gear yet — add your quiver'), findsNothing);

    await _settle(tester);
  });

  testWidgets('the header + is a real button too; tapping a row opens the editor and Delete removes it', (
    tester,
  ) async {
    await _insertGear(db, id: 'g1', kind: 'wing', name: 'Duotone Slick 4.5', sizeLabel: '4.5');
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    expect(tester.getSemantics(find.byKey(const ValueKey('gear-add-button'))).hasFlag(SemanticsFlag.isButton), isTrue);

    await tester.tap(find.byKey(const ValueKey('gear-featured-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gear-delete-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(await db.select(db.gearItems).get(), isEmpty);
    expect(find.text('No gear yet — add your quiver'), findsOneWidget);
    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/gear_dao_test.dart test/ui/gear_test.dart` → `The getter 'gearDao' isn't defined for the type 'KiteDb'`; dopo lo stub del DAO: `Found 0 widgets with key [<'gear-name-field'>]` (il bottone non ha handler).

- [ ] **Step 3: Implementazione minima**

`lib/data/gear_dao.dart`:

```dart
import 'package:drift/drift.dart';

import 'db.dart';

part 'gear_dao.g.dart';

/// `GearItems.kind` ammessi (db.dart documenta kite|wing|board; `foil` è
/// stato aggiunto da dev_seed/gear_screen senza schema change).
const List<String> kGearKinds = ['wing', 'kite', 'board', 'foil'];

@DriftAccessor(tables: [GearItems, SessionGear])
class GearDao extends DatabaseAccessor<KiteDb> with _$GearDaoMixin {
  GearDao(super.db);

  Future<void> insertGear({
    required String id,
    required String kind,
    required String name,
    required String sizeLabel,
  }) => into(gearItems).insert(
    GearItemsCompanion.insert(id: id, kind: kind, name: name, sizeLabel: sizeLabel),
  );

  Future<void> updateGear({
    required String id,
    required String kind,
    required String name,
    required String sizeLabel,
  }) => (update(gearItems)..where((t) => t.id.equals(id))).write(
    GearItemsCompanion(kind: Value(kind), name: Value(name), sizeLabel: Value(sizeLabel)),
  );

  /// I link `SessionGear` vanno tolti prima: `PRAGMA foreign_keys = ON`
  /// (db.dart beforeOpen) rifiuterebbe la delete altrimenti. Le sessioni
  /// restano intatte, perdono solo l'annotazione gear.
  Future<void> deleteGear(String id) => transaction(() async {
    await (delete(sessionGear)..where((t) => t.gearId.equals(id))).go();
    await (delete(gearItems)..where((t) => t.id.equals(id))).go();
  });
}
```

`lib/data/db.dart`: `import 'gear_dao.dart';` e `@DriftDatabase(tables: [...], daos: [SessionDao, GearDao])`, poi `dart run build_runner build --delete-conflicting-outputs` (genera `gear_dao.g.dart` e aggiorna `db.g.dart`).

`lib/ui/screens/gear/gear_edit_sheet.dart`:

```dart
library;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show debugPrintStack;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../data/db.dart';
import '../../../data/gear_dao.dart';
import '../../../data/providers.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

Future<void> showGearEditSheet(BuildContext context, WidgetRef ref, {GearRow? existing}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => GearEditSheet(existing: existing),
  );
}

class GearEditSheet extends ConsumerStatefulWidget {
  const GearEditSheet({super.key, this.existing});

  final GearRow? existing;

  @override
  ConsumerState<GearEditSheet> createState() => _GearEditSheetState();
}

class _GearEditSheetState extends ConsumerState<GearEditSheet> {
  late final TextEditingController _name = TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _size = TextEditingController(text: widget.existing?.sizeLabel ?? '');
  late int _kindIndex = kGearKinds.indexOf(widget.existing?.kind ?? 'wing').clamp(0, kGearKinds.length - 1);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _size.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final String name = _name.text.trim();
    final String size = _size.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give it a name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final GearDao dao = ref.read(kiteDbProvider).gearDao;
      final GearRow? existing = widget.existing;
      if (existing == null) {
        await dao.insertGear(id: const Uuid().v4(), kind: kGearKinds[_kindIndex], name: name, sizeLabel: size);
      } else {
        await dao.updateGear(id: existing.id, kind: kGearKinds[_kindIndex], name: name, sizeLabel: size);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e, st) {
      debugPrintStack(stackTrace: st, label: 'GearEditSheet.save: $e');
      if (mounted) setState(() => _error = 'Could not save. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final GearRow? existing = widget.existing;
    if (existing == null) return;
    final KiteColors colors = context.kiteColors;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext d) => AlertDialog(
        backgroundColor: colors.bgRaised,
        title: Text('Delete ${existing.name}?', style: KiteText.titleSm(color: colors.textPrimary)),
        content: Text('Sessions keep their data; only the gear link is removed.',
            style: KiteText.body(color: colors.textSecondary)),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text('Cancel', style: KiteText.body(color: colors.textTertiary))),
          TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text('Delete', style: KiteText.body(color: colors.alert))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(kiteDbProvider).gearDao.deleteGear(existing.id);
      if (mounted) Navigator.of(context).pop();
    } catch (e, st) {
      debugPrintStack(stackTrace: st, label: 'GearEditSheet.delete: $e');
      if (mounted) setState(() => _error = 'Could not delete. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s5, KiteSpacing.s5,
            KiteSpacing.s5 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.existing == null ? 'Add gear' : 'Edit gear', style: KiteText.titleSm(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s4),
            KiteFilterRow(
              colors: colors,
              labels: [for (final k in kGearKinds) k.toUpperCase()],
              selectedIndex: _kindIndex,
              onChanged: (int i) => setState(() => _kindIndex = i),
            ),
            const SizedBox(height: KiteSpacing.s4),
            _Field(colors: colors, label: 'Name', hint: 'Duotone Slick', controller: _name, fieldKey: const ValueKey('gear-name-field')),
            const SizedBox(height: KiteSpacing.s3),
            _Field(colors: colors, label: 'Size', hint: '5.0 / 1120 / 65L', controller: _size, fieldKey: const ValueKey('gear-size-field')),
            if (_error != null) ...[
              const SizedBox(height: KiteSpacing.s3),
              Text(_error!, style: KiteText.note(color: colors.alert)),
            ],
            const SizedBox(height: KiteSpacing.s5),
            KitePrimaryButton(
              key: const ValueKey('gear-save-button'),
              colors: colors,
              label: _busy ? 'Saving…' : 'Save',
              onPressed: _busy ? null : _save,
            ),
            if (widget.existing != null) ...[
              const SizedBox(height: KiteSpacing.s3),
              Semantics(
                button: true,
                label: 'Delete gear',
                child: InkWell(
                  key: const ValueKey('gear-delete-button'),
                  onTap: _busy ? null : _delete,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    child: Text('Delete', style: KiteText.body(color: colors.alert)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.colors, required this.label, required this.hint, required this.controller, required this.fieldKey});

  final KiteColors colors;
  final String label;
  final String hint;
  final TextEditingController controller;
  final Key fieldKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MonoLabel(label, color: colors.textTertiary),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(border: Border.all(color: colors.hairline), borderRadius: BorderRadius.circular(KiteRadii.r2)),
          child: TextField(
            key: fieldKey,
            controller: controller,
            style: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textPrimary),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 13),
              border: InputBorder.none,
              hintText: hint,
              hintStyle: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textTertiary),
            ),
          ),
        ),
      ],
    );
  }
}
```

`gear_screen.dart`:

```dart
import 'gear_edit_sheet.dart';

// _Header: `_AddButton(colors: colors, onTap: onAdd)` con nuovo parametro
// `required VoidCallback onAdd` passato da _GearScreenState:
//   onAdd: () => showGearEditSheet(context, ref),

class _AddButton extends StatelessWidget {
  const _AddButton({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Add gear',
      child: InkWell(
        key: const ValueKey('gear-add-button'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairlineStrong),
                borderRadius: BorderRadius.circular(4),
              ),
              child: KiteIcon.plus(color: colors.textSecondary, size: 18),
            ),
          ),
        ),
      ),
    );
  }
}

// _EmptyState: il DecoratedBox "finto" (righe 347-372) diventa
//   KitePrimaryButton(colors: colors, label: '+ Add gear', onPressed: onAdd),
// con `required VoidCallback onAdd` (KitePrimaryButton uppercasa ⇒ '+ ADD GEAR').

// _FeaturedCard e _GearRow: `required VoidCallback onTap`, il Container
// esterno viene avvolto in `InkWell(onTap: onTap, borderRadius: ...)` con
// `Semantics(button: true, ...)`; call site:
//   onTap: () => showGearEditSheet(context, ref, existing: item.gear),
```

- [ ] **Step 4: Esegui e verifica che passi**

`dart run build_runner build --delete-conflicting-outputs` poi `flutter test test/data/gear_dao_test.dart test/ui/gear_test.dart` → verdi (l'`empty state` test resta verde: '+ ADD GEAR' è la label del bottone reale). `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/data/db.dart lib/data/db.g.dart lib/data/gear_dao.dart lib/data/gear_dao.g.dart lib/ui/screens/gear/gear_edit_sheet.dart lib/ui/screens/gear/gear_screen.dart test/data/gear_dao_test.dart test/ui/gear_test.dart
git commit -m "feat(gear): GearDao + editor quiver dietro + e + ADD GEAR, modifica/elimina da riga (A64)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.5: Diario sessione — note, feeling, gear collegato (`SessionDao.updateMeta`, `saveSessionMeta`)

**Chiude:** A16
**Files:**
- Create: `lib/data/session_meta_actions.dart`
- Modify: `lib/data/session_dao.dart:20-51`, `lib/data/sync/sync_service.dart:141-162` (`updateMeta`), `:316-334` (`_pushMeta`), `lib/ui/screens/session/session_detail_screen.dart:229-291` (body) + nuova `_DiarySection`
- Test: `test/data/sync_service_test.dart` (gruppo `updateMeta`), `test/ui/session_detail_test.dart`
**Interfaces:**
- Consumes: `GearDao`/`kGearKinds` (E4.4), `gearRollupProvider`, `sessionDetailProvider` (`session_providers.dart:149`), `SyncApi.upsertGear/replaceSessionGear` (`sync_api.dart:31-43`), `syncServiceProvider`, `KiteChip`
- Produces: `SessionDao.updateMeta(String id, {String? notes, int? feeling, String? visibility, List<String>? gearIds, required DateTime now})` (transazione; `gearIds` non-null ⇒ replace dei link); `SyncService.updateMeta(id, {notes, feeling, visibility, List<String>? gearIds})`; `Future<void> saveSessionMeta(WidgetRef ref, String sessionId, {String? notes, int? feeling, String? visibility, List<String>? gearIds})` in `lib/data/session_meta_actions.dart` (usa `SyncService` se presente, altrimenti scrive solo in locale, poi invalida `sessionDetailProvider(sessionId)`); keys `diary-feeling-N` (1..5), `diary-notes-field`, `diary-gear-<gearId>`, `diary-save-button`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/sync_service_test.dart` — nel gruppo `updateMeta`:

```dart
    test('gearIds replaces local links; on a published session the drain pushes gear + links', () async {
      final String id = await seedSession();
      await db.gearDao.insertGear(id: 'gear-a', kind: 'kite', name: 'A', sizeLabel: '9');
      await db.gearDao.insertGear(id: 'gear-b', kind: 'kite', name: 'B', sizeLabel: '12');
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);

      await service.updateMeta(id, gearIds: ['gear-a']);
      expect((await db.select(db.sessionGear).get()).map((l) => l.gearId), ['gear-a']);
      expect(fake.callLog, isEmpty); // mai pubblicata: solo locale

      await service.publishSession(id, 'followers');
      await service.drainOnce();
      fake.callLog.clear();

      await service.updateMeta(id, gearIds: ['gear-b'], feeling: 4);
      await service.drainOnce();

      expect((await db.select(db.sessionGear).get()).map((l) => l.gearId), ['gear-b']);
      expect(fake.sessionGearLinks[id], ['gear-b']);
      expect(fake.gear.keys, contains('gear-b'));
      expect(fake.updateSessionMetaCalls.last.feeling, 4);
      expect(fake.callLog, ['updateSessionMeta:$id', 'upsertGear:gear-b', 'replaceSessionGear:$id']);
    });
```

`test/ui/session_detail_test.dart` (backend non configurato ⇒ `syncServiceProvider == null` ⇒ percorso solo-locale):

```dart
  testWidgets('diary: feeling, notes and gear are saved on the local row and re-rendered', (tester) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-kite-1', prefs: await _prefs()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('diary-save-button')));
    await tester.tap(find.byKey(const ValueKey('diary-feeling-4')));
    await tester.enterText(find.byKey(const ValueKey('diary-notes-field')), 'Onshore, gusty');
    // dev seed: dev-seed-kite-1 ha già North Reach 9.0; aggiungiamo la 4.5.
    await tester.tap(find.byKey(const ValueKey('diary-gear-dev-seed-gear-wing-45')));
    await tester.tap(find.byKey(const ValueKey('diary-save-button')));
    await tester.pumpAndSettle();

    final SessionRow row = (await db.sessionDao.sessionById('dev-seed-kite-1'))!;
    expect(row.feeling, 4);
    expect(row.notes, 'Onshore, gusty');
    final links = await (db.select(db.sessionGear)..where((t) => t.sessionId.equals('dev-seed-kite-1'))).get();
    expect(links.map((l) => l.gearId).toSet(), {'dev-seed-gear-kite-90', 'dev-seed-gear-wing-45'});
    // La riga condizioni mostra il gear appena collegato (sessionDetailProvider invalidato).
    expect(find.textContaining('DUOTONE SLICK 4.5'), findsOneWidget);
    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/sync_service_test.dart test/ui/session_detail_test.dart` → `No named parameter with the name 'gearIds'`; poi `Found 0 widgets with key [<'diary-feeling-4'>]`.

- [ ] **Step 3: Implementazione minima**

`lib/data/session_dao.dart` — aggiungi:

```dart
  /// Unico punto di scrittura dei metadati locali (notes/feeling/visibility
  /// + link gear). `gearIds == null` lascia i link intatti; una lista
  /// (anche vuota) li sostituisce. Transazione: mezzo salvataggio non è
  /// uno stato ammesso.
  Future<void> updateMeta(
    String id, {
    String? notes,
    int? feeling,
    String? visibility,
    List<String>? gearIds,
    required DateTime now,
  }) => transaction(() async {
    await (update(sessions)..where((t) => t.id.equals(id))).write(
      SessionsCompanion(
        notes: notes == null ? const Value.absent() : Value(notes),
        feeling: feeling == null ? const Value.absent() : Value(feeling),
        visibility: visibility == null ? const Value.absent() : Value(visibility),
        clientUpdatedAt: Value(now),
      ),
    );
    if (gearIds != null) {
      await (delete(sessionGear)..where((t) => t.sessionId.equals(id))).go();
      for (final String gearId in gearIds) {
        await into(sessionGear).insert(SessionGearCompanion.insert(sessionId: id, gearId: gearId));
      }
    }
  });
```

`lib/data/sync/sync_service.dart:141-162`:

```dart
  Future<void> updateMeta(
    String id, {
    String? notes,
    int? feeling,
    String? visibility,
    List<String>? gearIds,
  }) async {
    final SessionRow? row = await db.sessionDao.sessionById(id);
    if (row == null) return;

    final DateTime now = _now();
    await db.sessionDao.updateMeta(
      id,
      notes: notes,
      feeling: feeling,
      visibility: visibility,
      gearIds: gearIds,
      now: now,
    );

    if (row.publishedAt == null) return;

    await _outboxDao.enqueue(kind: _kKindUpdateSessionMeta, refId: id, now: now);
    _kick();
  }
```

`_pushMeta` (righe 316-334) — dopo `api.updateSessionMeta(...)`:

```dart
    // I link gear fanno parte dei metadati modificabili post-publish (spec
    // §4.2): stessa sequenza idempotente di `_publish`.
    final List<String> gearIds = await _linkedGearIds(row.id);
    if (gearIds.isNotEmpty) {
      final List<GearRow> gearRows = await (db.select(db.gearItems)..where((t) => t.id.isIn(gearIds))).get();
      await api.upsertGear([
        for (final GearRow g in gearRows)
          RemoteGear(id: g.id, userId: userId, kind: g.kind, name: g.name, sizeLabel: g.sizeLabel),
      ]);
    }
    await api.replaceSessionGear(row.id, gearIds);
```

`lib/data/session_meta_actions.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';
import 'remote/supabase_providers.dart';
import 'session_providers.dart';
import 'sync/sync_service.dart';

/// Salva i metadati di una sessione. Con backend configurato passa da
/// `SyncService.updateMeta` (che accoda la sync se pubblicata); senza
/// backend (build offline-only, test) scrive solo in locale — il diario è
/// una funzione base e non dipende da Supabase.
Future<void> saveSessionMeta(
  WidgetRef ref,
  String sessionId, {
  String? notes,
  int? feeling,
  String? visibility,
  List<String>? gearIds,
}) async {
  final SyncService? sync = ref.read(syncServiceProvider);
  if (sync != null) {
    await sync.updateMeta(sessionId, notes: notes, feeling: feeling, visibility: visibility, gearIds: gearIds);
  } else {
    await ref.read(kiteDbProvider).sessionDao.updateMeta(
      sessionId,
      notes: notes,
      feeling: feeling,
      visibility: visibility,
      gearIds: gearIds,
      now: DateTime.now(),
    );
  }
  // `sessionDetailProvider` è one-shot: senza invalidazione note/gear
  // resterebbero quelli letti all'apertura.
  ref.invalidate(sessionDetailProvider(sessionId));
}
```

`session_detail_screen.dart` — nel body, fra le due `ToleranceNote` e `_PublishSection` (dopo riga 281):

```dart
                const SizedBox(height: KiteSpacing.s6),
                _DiarySection(
                  colors: colors,
                  sessionId: sessionId,
                  initialNotes: detail.notes,
                  initialFeeling: liveSelf?.feeling,
                  linkedGearIds: {for (final GearRow g in detail.gear) g.id},
                ),
```

`SessionListItem` (session_providers.dart:27-78) riceve il campo `final int? feeling;` (da `row.feeling`), così il feeling live arriva dallo stream. La sezione:

```dart
// ── Diario (A16 — notes / feeling / gear) ──────────────────────────────────

class _DiarySection extends ConsumerStatefulWidget {
  const _DiarySection({
    required this.colors,
    required this.sessionId,
    required this.initialNotes,
    required this.initialFeeling,
    required this.linkedGearIds,
  });

  final KiteColors colors;
  final String sessionId;
  final String? initialNotes;
  final int? initialFeeling;
  final Set<String> linkedGearIds;

  @override
  ConsumerState<_DiarySection> createState() => _DiarySectionState();
}

class _DiarySectionState extends ConsumerState<_DiarySection> {
  late final TextEditingController _notes = TextEditingController(text: widget.initialNotes ?? '');
  late int? _feeling = widget.initialFeeling;
  late Set<String> _gear = Set.of(widget.linkedGearIds);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await saveSessionMeta(
        ref,
        widget.sessionId,
        notes: _notes.text.trim(),
        feeling: _feeling,
        gearIds: _gear.toList(),
      );
    } catch (e, st) {
      debugPrintStack(stackTrace: st, label: 'saveSessionMeta: $e');
      if (mounted) setState(() => _error = 'Salvataggio non riuscito. Riprova.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = widget.colors;
    final List<GearRollupItem> quiver = ref.watch(gearRollupProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonoLabel('Diario', color: colors.textTertiary),
        const SizedBox(height: 10),
        MonoLabel('Sensazione', color: colors.textMuted),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            for (int f = 1; f <= 5; f++)
              KiteChip(
                key: ValueKey('diary-feeling-$f'),
                colors: colors,
                label: '$f',
                selected: _feeling == f,
                onTap: () => setState(() => _feeling = _feeling == f ? null : f),
              ),
          ],
        ),
        const SizedBox(height: 12),
        MonoLabel('Note', color: colors.textMuted),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(border: Border.all(color: colors.hairline), borderRadius: BorderRadius.circular(KiteRadii.r2)),
          child: TextField(
            key: const ValueKey('diary-notes-field'),
            controller: _notes,
            maxLines: 3,
            maxLength: 500,
            style: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textPrimary),
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              border: InputBorder.none,
              hintText: 'Condizioni, cosa ha funzionato, cosa no…',
              hintStyle: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textTertiary),
            ),
          ),
        ),
        const SizedBox(height: 12),
        MonoLabel('Gear', color: colors.textMuted),
        const SizedBox(height: 6),
        if (quiver.isEmpty)
          Text('Nessun gear nel quiver — aggiungilo da Profilo → Gear / Quiver.',
              style: KiteText.note(color: colors.textTertiary))
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final GearRollupItem item in quiver)
                KiteChip(
                  key: ValueKey('diary-gear-${item.gear.id}'),
                  colors: colors,
                  label: '${item.gear.name} ${item.gear.sizeLabel}',
                  selected: _gear.contains(item.gear.id),
                  onTap: () => setState(() {
                    _gear = _gear.contains(item.gear.id) ? (_gear..remove(item.gear.id)) : (_gear..add(item.gear.id));
                  }),
                ),
            ],
          ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: KiteText.note(color: colors.alert)),
        ],
        const SizedBox(height: 12),
        KiteOutlineButton(
          key: const ValueKey('diary-save-button'),
          colors: colors,
          label: _saving ? 'Salvataggio…' : 'Salva diario',
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}
```

(import `package:flutter/foundation.dart show debugPrintStack`, `../../../data/session_meta_actions.dart`.)

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/data/sync_service_test.dart test/ui/session_detail_test.dart test/data/session_providers_test.dart` → verdi. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/data/session_dao.dart lib/data/session_providers.dart lib/data/session_meta_actions.dart lib/data/sync/sync_service.dart lib/ui/screens/session/session_detail_screen.dart test/data/sync_service_test.dart test/ui/session_detail_test.dart
git commit -m "feat(session): diario note/feeling/gear con SessionDao.updateMeta e sync dei link gear (A16)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.6: Visibilità modificabile dopo la pubblicazione + dedup outbox

**Chiude:** A20
**Files:**
- Modify: `lib/data/sync/sync_service.dart:141-162` (dedup con `pendingFor`), `lib/ui/screens/session/session_detail_screen.dart:1472-1546` (`_PublishSectionState`)
- Test: `test/data/sync_service_test.dart` (gruppo `updateMeta`), `test/ui/session_detail_test.dart`
**Interfaces:**
- Consumes: `OutboxDao.pendingFor` (`outbox_dao.dart:30`), `saveSessionMeta` (E4.5), `ensureSignedIn` (`login_sheet.dart:38`)
- Produces: `_PublishSection` mostra sempre `KiteSegmentedControl`; da pubblicata, `onChanged` chiama `saveSessionMeta(ref, id, visibility: …)` dopo `ensureSignedIn`; key `publish-visibility-control`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/sync_service_test.dart`:

```dart
    test('two updateMeta calls before a drain enqueue ONE update_session_meta entry', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();

      await service.updateMeta(id, visibility: 'followers');
      await service.updateMeta(id, visibility: 'private');

      final OutboxDao outbox = OutboxDao(db);
      final entries = await outbox.dueEntries(DateTime.now().add(const Duration(days: 1)));
      expect(entries.where((e) => e.kind == 'update_session_meta'), hasLength(1));
      await service.drainOnce();
      expect(fake.updateSessionMetaCalls.single.visibility, 'private');
    });
```

`test/ui/session_detail_test.dart`:

```dart
  testWidgets('published session keeps the visibility control and a change is written locally', (tester) async {
    await seedDevDataIfEmpty(db);
    await (db.update(db.sessions)..where((t) => t.id.equals('dev-seed-wing-pb'))).write(
      SessionsCompanion(
        visibility: const Value('public'),
        syncStatus: const Value('synced'),
        publishedAt: Value(DateTime.now()),
      ),
    );
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', prefs: await _prefs()));
    await tester.pumpAndSettle();

    expect(find.text('Pubblicata'), findsOneWidget);
    expect(find.text('PUBBLICA SESSIONE'), findsNothing);
    final Finder control = find.byKey(const ValueKey('publish-visibility-control'));
    expect(control, findsOneWidget);
    expect(tester.widget<KiteSegmentedControl>(control).selectedIndex, 2);

    await tester.ensureVisible(control);
    await tester.tap(find.text('PRIVATA'));
    await tester.pumpAndSettle();

    expect((await db.sessionDao.sessionById('dev-seed-wing-pb'))!.visibility, 'private');
    expect(tester.widget<KiteSegmentedControl>(control).selectedIndex, 0);
    await _settle(tester);
  });
```

(`import 'package:drift/drift.dart' show Value, SessionsCompanion` — attenzione a `hide isNull` come in migration_v2_test.)

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/sync_service_test.dart test/ui/session_detail_test.dart` → `Expected: an object with length of <1> / Actual: ... length 2`; `Found 0 widgets with key [<'publish-visibility-control'>]`.

- [ ] **Step 3: Implementazione minima**

`sync_service.dart` (`updateMeta`, dopo `if (row.publishedAt == null) return;`):

```dart
    // `_pushMeta` invia sempre lo stato locale corrente, quindi una seconda
    // entry per la stessa sessione sarebbe un resend identico: non
    // accodarla (A20). Il kick resta: il drain può essere già passato.
    final SyncOutboxData? pending = await _outboxDao.pendingFor(kind: _kKindUpdateSessionMeta, refId: id);
    if (pending == null) {
      await _outboxDao.enqueue(kind: _kKindUpdateSessionMeta, refId: id, now: now);
    }
    _kick();
```

`session_detail_screen.dart` — `_PublishSectionState`:

```dart
  bool _changingVisibility = false;

  /// Post-publish: la visibilità è un metadato (spec §4.2) e si cambia con
  /// `update_session_meta`; il gate `ensureSignedIn` evita di accodare con
  /// utente nullo (il worker si metterebbe in pausa).
  Future<void> _changeVisibility(int i) async {
    if (_changingVisibility) return;
    final int previous = _segmentIndex;
    setState(() {
      _segmentIndex = i;
      _changingVisibility = true;
    });
    try {
      final bool signedIn = ref.read(syncServiceProvider) == null || await ensureSignedIn(context, ref);
      if (!signedIn) {
        if (mounted) setState(() => _segmentIndex = previous);
        return;
      }
      await saveSessionMeta(ref, widget.sessionId, visibility: _kVisibilityValues[i]);
    } catch (e, st) {
      debugPrintStack(stackTrace: st, label: 'changeVisibility: $e');
      if (mounted) {
        setState(() => _segmentIndex = previous);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Modifica non riuscita. Riprova.', style: KiteText.note(color: colors.textPrimary)), backgroundColor: colors.bgRaised),
        );
      }
    } finally {
      if (mounted) setState(() => _changingVisibility = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = widget.colors;
    final bool neverPublished = widget.syncStatus == 'local';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonoLabel('Condividi', color: colors.textTertiary),
        const SizedBox(height: 10),
        KiteSegmentedControl(
          key: const ValueKey('publish-visibility-control'),
          colors: colors,
          labels: _kVisibilityLabels,
          selectedIndex: _segmentIndex,
          onChanged: neverPublished
              ? (int i) => setState(() => _segmentIndex = i)
              : (int i) => _changeVisibility(i),
        ),
        const SizedBox(height: 12),
        if (neverPublished)
          KiteOutlineButton(
            colors: colors,
            label: _submitting ? 'Pubblicazione…' : 'Pubblica sessione',
            onPressed: _submitting ? null : _publish,
          )
        else
          _SyncStatusRow(colors: colors, queued: widget.syncStatus == 'queued'),
      ],
    );
  }
```

Nota: `widget.visibility` cambia via stream dopo il salvataggio; aggiungi `didUpdateWidget` che riallinea `_segmentIndex` quando `!neverPublished && widget.visibility != oldWidget.visibility && !_changingVisibility`.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/data/sync_service_test.dart test/ui/session_detail_test.dart` → verdi. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/data/sync/sync_service.dart lib/ui/screens/session/session_detail_screen.dart test/data/sync_service_test.dart test/ui/session_detail_test.dart
git commit -m "feat(session): visibilità modificabile dopo publish, una sola entry update_session_meta in outbox (A20)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.7: "Rimuovi dalla community" — kind outbox `delete_session_remote`

**Chiude:** A22
**Files:**
- Modify: `lib/data/sync/sync_api.dart:23-62` (interfaccia), `lib/data/sync/supabase_sync_api.dart:15-48` (implementazione), `lib/data/sync/outbox_dao.dart` (nuovo `removeFor`), `lib/data/sync/sync_service.dart:34-35` (costanti), `:212-229` (`_processEntry`), nuovi `unpublishSession`/`_deleteRemote`, `lib/ui/screens/session/session_detail_screen.dart` (`_PublishSection` ramo pubblicata)
- Test: `test/data/sync_service_test.dart` (`FakeSyncApi` + nuovo gruppo), `test/data/sync_resume_provider_test.dart` (`_FakeSyncApi`: aggiungere il metodo), `test/ui/session_detail_test.dart`
**Interfaces:**
- Consumes: policy `sessions_delete_own` (`20260804121955_core_hardening.sql:18`), `tracks_own for all` (`core.sql:144`), `OutboxDao`
- Produces: `SyncApi.deleteSession({required String sessionId, required String userId})` (DELETE `sessions` + `storage.tracks.remove(['<uid>/<id>.json.gz'])`); `OutboxDao.removeFor({required String refId})`; `SyncService.unpublishSession(String id)`; costante `'delete_session_remote'`; key `publish-unpublish-button`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/sync_service_test.dart` — in `FakeSyncApi`:

```dart
  final List<String> deletedSessions = [];

  @override
  Future<void> deleteSession({required String sessionId, required String userId}) async {
    _maybeThrow('deleteSession');
    deletedSessions.add(sessionId);
    sessions.remove(sessionId);
    metrics.remove(sessionId);
    sessionGearLinks.remove(sessionId);
    uploadedTracks.remove('$userId/$sessionId.json.gz');
    callLog.add('deleteSession:$sessionId');
  }
```

nuovo gruppo:

```dart
  group('unpublishSession', () {
    test('flips the row back to local/private, drops pending entries and deletes remotely', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();
      await service.updateMeta(id, notes: 'x'); // entry update_session_meta pendente

      await service.unpublishSession(id);

      final SessionRow row = (await db.sessionDao.sessionById(id))!;
      expect(row.syncStatus, 'local');
      expect(row.publishedAt, isNull);
      expect(row.visibility, 'private');
      expect(row.notes, 'x'); // metadati e metriche locali intatti
      final OutboxDao outbox = OutboxDao(db);
      final entries = await outbox.dueEntries(DateTime.now().add(const Duration(days: 1)));
      expect(entries.map((e) => e.kind), ['delete_session_remote']);

      await service.drainOnce();
      expect(fake.deletedSessions, [id]);
      expect(fake.sessions.containsKey(id), isFalse);
      expect(fake.uploadedTracks.containsKey('user-1/$id.json.gz'), isFalse);
      expect(await outbox.dueEntries(DateTime.now().add(const Duration(days: 1))), isEmpty);
    });

    test('a never-published session is a no-op', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.unpublishSession(id);
      expect(await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1))), isEmpty);
    });

    test('re-publishing after unpublish orders delete before publish (FIFO)', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();
      fake.callLog.clear();
      await service.unpublishSession(id);
      await service.publishSession(id, 'followers');
      await service.drainOnce();
      expect(fake.callLog.first, 'deleteSession:$id');
      expect(fake.sessions[id]!.visibility, 'followers');
    });
  });
```

`test/ui/session_detail_test.dart`:

```dart
  testWidgets('published session shows "Rimuovi dalla community" (needs a SyncService)', (tester) async {
    await seedDevDataIfEmpty(db);
    await (db.update(db.sessions)..where((t) => t.id.equals('dev-seed-wing-pb'))).write(
      SessionsCompanion(syncStatus: const Value('synced'), publishedAt: Value(DateTime.now())),
    );
    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          preferencesProvider.overrideWithValue(await _prefs()),
          syncServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(theme: kiteDarkTheme, home: const SessionDetailScreen(sessionId: 'dev-seed-wing-pb')),
      ),
    );
    await tester.pumpAndSettle();

    final Finder button = find.byKey(const ValueKey('publish-unpublish-button'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rimuovi'));
    await tester.pumpAndSettle();

    expect((await db.sessionDao.sessionById('dev-seed-wing-pb'))!.syncStatus, 'local');
    expect(find.text('PUBBLICA SESSIONE'), findsOneWidget);
    await _settle(tester);
  });
```

(Importa `FakeSyncApi` da `../data/sync_service_test.dart` — è pubblica; oppure copia la classe nel file, convenzione per-file di questo repo.)

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/sync_service_test.dart test/data/sync_resume_provider_test.dart test/ui/session_detail_test.dart` → `'FakeSyncApi.deleteSession' ('...') isn't a valid override` / `The method 'unpublishSession' isn't defined for the type 'SyncService'`.

- [ ] **Step 3: Implementazione minima**

`sync_api.dart` — nell'interfaccia:

```dart
  /// `DELETE sessions where id = <sessionId>` (policy `sessions_delete_own`;
  /// `session_metrics`/`session_gear`/`reactions`/`comments` cascano) +
  /// rimozione dell'oggetto Storage `tracks/<userId>/<sessionId>.json.gz`.
  /// Idempotente: una riga/oggetto già assente non è un errore.
  Future<void> deleteSession({required String sessionId, required String userId});
```

`supabase_sync_api.dart`:

```dart
  @override
  Future<void> deleteSession({required String sessionId, required String userId}) => _guarded(() async {
    await _client.from('sessions').delete().eq('id', sessionId);
    await _client.storage.from('tracks').remove(['$userId/$sessionId.json.gz']);
  });
```

`outbox_dao.dart`:

```dart
  /// Toglie ogni entry riferita a [refId] (usato da `unpublishSession`:
  /// un publish/update pendente per una sessione che sta per essere
  /// cancellata remotamente non deve più partire).
  Future<void> removeFor({required String refId}) =>
      (delete(syncOutbox)..where((t) => t.refId.equals(refId))).go();
```

`sync_service.dart`:

```dart
const String _kKindDeleteSessionRemote = 'delete_session_remote';

  /// Rimuove la sessione dalla community: la riga locale torna
  /// `local`/`private`/mai pubblicata (metriche, traccia e diario intatti),
  /// le entry pendenti per quell'id vengono scartate e si accoda la delete
  /// remota. Ripubblicare dopo è legittimo: FIFO garantisce delete → publish.
  Future<void> unpublishSession(String id) async {
    var didEnqueue = false;
    await db.transaction(() async {
      final SessionRow? row = await db.sessionDao.sessionById(id);
      if (row == null || (row.publishedAt == null && row.syncStatus == 'local')) return;
      final DateTime now = _now();
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        SessionsCompanion(
          syncStatus: const Value('local'),
          publishedAt: const Value(null),
          visibility: const Value('private'),
          clientUpdatedAt: Value(now),
        ),
      );
      await _outboxDao.removeFor(refId: id);
      await _outboxDao.enqueue(kind: _kKindDeleteSessionRemote, refId: id, now: now);
      didEnqueue = true;
    });
    if (didEnqueue) _kick();
  }

  // in _processEntry:
        case _kKindDeleteSessionRemote:
          await _deleteRemote(entry);

  /// Non legge la riga locale: E4.8 la cancella prima che il drain giri.
  Future<void> _deleteRemote(SyncOutboxData entry) async {
    final String? userId = _currentUserId();
    if (userId == null) throw const SyncAuthException('Non autenticato.');
    await api.deleteSession(sessionId: entry.refId, userId: userId);
  }
```

`session_detail_screen.dart` — nel ramo `else` di `_PublishSectionState.build` (dopo `_SyncStatusRow`):

```dart
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SyncStatusRow(colors: colors, queued: widget.syncStatus == 'queued'),
              const SizedBox(height: 12),
              KiteOutlineButton(
                key: const ValueKey('publish-unpublish-button'),
                colors: colors,
                label: _submitting ? 'Rimozione…' : 'Rimuovi dalla community',
                onPressed: _submitting ? null : _unpublish,
              ),
            ],
          ),
```

```dart
  Future<void> _unpublish() async {
    final KiteColors colors = widget.colors;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext d) => AlertDialog(
        backgroundColor: colors.bgRaised,
        title: Text('Rimuovi dalla community', style: KiteText.titleSm(color: colors.textPrimary)),
        content: Text(
          'La sessione sparisce da feed, leaderboard e profilo pubblico. Resta sul tuo telefono e potrai ripubblicarla.',
          style: KiteText.body(color: colors.textSecondary),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text('Annulla', style: KiteText.body(color: colors.textTertiary))),
          TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text('Rimuovi', style: KiteText.body(color: colors.alert))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _submitting = true);
    try {
      final SyncService? sync = ref.read(syncServiceProvider);
      if (sync == null) return;
      await sync.unpublishSession(widget.sessionId);
      if (mounted) setState(() => _segmentIndex = 0);
    } catch (e, st) {
      debugPrintStack(stackTrace: st, label: 'unpublishSession: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Rimozione non riuscita. Riprova.', style: KiteText.note(color: colors.textPrimary)),
          backgroundColor: colors.bgRaised,
        ));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
```

`test/data/sync_resume_provider_test.dart` `_FakeSyncApi`: aggiungi `@override Future<void> deleteSession({required String sessionId, required String userId}) async {}`.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/data/ test/ui/session_detail_test.dart` → verdi. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/data/sync/sync_api.dart lib/data/sync/supabase_sync_api.dart lib/data/sync/outbox_dao.dart lib/data/sync/sync_service.dart lib/ui/screens/session/session_detail_screen.dart test/data/sync_service_test.dart test/data/sync_resume_provider_test.dart test/ui/session_detail_test.dart
git commit -m "feat(sync): rimozione dalla community via outbox delete_session_remote (A22)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.8: Cancellazione sessione locale (dettaglio + swipe in History)

**Chiude:** N65
**Files:**
- Create: `lib/data/session_delete_action.dart`
- Modify: `lib/data/session_dao.dart` (`deleteSession`), `lib/ui/screens/session/session_detail_screen.dart:489-575` (`_Header` con bottone ⋯) + nuova `_showSessionMoreSheet`, `lib/ui/screens/history/history_screen.dart:218-248` (righe in `Dismissible`)
- Test: `test/data/session_dao_test.dart`, `test/ui/session_detail_test.dart`, `test/ui/history_test.dart`
**Interfaces:**
- Consumes: `SyncService.unpublishSession` (E4.7), `KiteIcon.more` (`icons.dart`), `sessionsStreamProvider`
- Produces: `SessionDao.deleteSession(String id)` (transazione: `SessionGear` poi `Sessions`; non tocca l'outbox); `Future<void> deleteSessionAction(WidgetRef ref, String sessionId)`; `Future<void> showSessionMoreSheet(BuildContext, WidgetRef, {required String sessionId, required bool published})` in `lib/ui/screens/session/session_more_sheet.dart` con voce `session-delete-row` (E4.10 aggiunge `session-edit-track-row`, E4.11 `session-export-row`); key header `session-more-button`; `Dismissible` con key `history-dismiss-<id>`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/session_dao_test.dart`:

```dart
  test('deleteSession rimuove riga e link gear, lascia le altre sessioni', () async {
    for (final s in [buildKiteSession(), buildWingSession()]) {
      final r = analyzeSession(s.payload);
      await db.sessionDao.insertFullSession(
          summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack);
    }
    await db.into(db.gearItems).insert(
        GearItemsCompanion.insert(id: 'g', kind: 'kite', name: 'K', sizeLabel: '9'));
    await db.into(db.sessionGear).insert(
        SessionGearCompanion.insert(sessionId: 'synth-kite-1', gearId: 'g'));

    await db.sessionDao.deleteSession('synth-kite-1');

    expect(await db.sessionDao.sessionById('synth-kite-1'), isNull);
    expect((await db.sessionDao.allSessions()).single.id, 'synth-wing-1');
    expect(await db.select(db.sessionGear).get(), isEmpty);
    expect(await db.select(db.gearItems).get(), hasLength(1)); // il gear resta
  });
```

`test/ui/session_detail_test.dart` (harness con router minimo perché la cancellazione fa `pop`/`go`):

```dart
  testWidgets('⋯ → Elimina sessione → confirm deletes the local row and leaves the screen', (tester) async {
    await seedDevDataIfEmpty(db);
    final GoRouter router = GoRouter(
      initialLocation: '/session/dev-seed-no-jump',
      routes: [
        GoRoute(path: KiteRoutes.home, builder: (c, s) => const Scaffold(body: Text('HOME'))),
        GoRoute(path: '/session/:id', builder: (c, s) => SessionDetailScreen(sessionId: s.pathParameters['id']!)),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [kiteDbProvider.overrideWithValue(db), preferencesProvider.overrideWithValue(await _prefs())],
      child: MaterialApp.router(theme: kiteDarkTheme, routerConfig: router),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('session-more-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('session-delete-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();

    expect(await db.sessionDao.sessionById('dev-seed-no-jump'), isNull);
    expect(find.text('HOME'), findsOneWidget);
    await _settle(tester);
  });
```

`test/ui/history_test.dart`:

```dart
  testWidgets('swipe-to-delete on a history row removes the session after confirmation', (tester) async {
    await _insertSession(db, id: 'a', sport: Sport.wing, startedAt: DateTime.now(), spotName: 'Lo Stagnone', durationS: 3600);
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    await tester.drag(find.byKey(const ValueKey('history-dismiss-a')), const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();

    expect(await db.sessionDao.sessionById('a'), isNull);
    expect(find.text('No sessions in this period'), findsOneWidget);
    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/session_dao_test.dart test/ui/session_detail_test.dart test/ui/history_test.dart` → `The method 'deleteSession' isn't defined for the type 'SessionDao'`; `Found 0 widgets with key [<'session-more-button'>]`; `Found 0 widgets with key [<'history-dismiss-a'>]`.

- [ ] **Step 3: Implementazione minima**

`session_dao.dart`:

```dart
  /// Cancella la sessione e i suoi link gear. NON tocca `SyncOutbox`: una
  /// eventuale `delete_session_remote` accodata da `unpublishSession` deve
  /// sopravvivere alla riga (il drain non ne ha bisogno).
  Future<void> deleteSession(String id) => transaction(() async {
    await (delete(sessionGear)..where((t) => t.sessionId.equals(id))).go();
    await (delete(sessions)..where((t) => t.id.equals(id))).go();
  });
```

`lib/data/session_delete_action.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'db.dart';
import 'providers.dart';
import 'remote/supabase_providers.dart';
import 'session_providers.dart';
import 'sync/sync_service.dart';

/// Cancella una sessione locale. Se era stata pubblicata (o è in coda),
/// prima accoda la delete remota tramite `SyncService.unpublishSession`
/// così la copia server non sopravvive a quella locale. Senza backend
/// configurato una sessione non può mai essere stata pubblicata.
Future<void> deleteSessionAction(WidgetRef ref, String sessionId) async {
  final KiteDb db = ref.read(kiteDbProvider);
  final SessionRow? row = await db.sessionDao.sessionById(sessionId);
  if (row == null) return;
  final SyncService? sync = ref.read(syncServiceProvider);
  if (sync != null && (row.publishedAt != null || row.syncStatus != 'local')) {
    await sync.unpublishSession(sessionId);
  }
  await db.sessionDao.deleteSession(sessionId);
  ref.invalidate(sessionDetailProvider(sessionId));
}
```

`lib/ui/screens/session/session_more_sheet.dart`:

```dart
library;

import 'package:flutter/foundation.dart' show debugPrintStack;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/session_delete_action.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';

Future<void> showSessionMoreSheet(
  BuildContext context,
  WidgetRef ref, {
  required String sessionId,
  required bool published,
}) {
  final KiteColors colors = context.kiteColors;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MonoLabel('Sessione', color: colors.textTertiary),
            const SizedBox(height: KiteSpacing.s3),
            // E4.10: 'Modifica traccia' — E4.11: 'Esporta GPX' vanno qui.
            SessionSheetRow(
              rowKey: const ValueKey('session-delete-row'),
              colors: colors,
              label: 'Elimina sessione',
              destructive: true,
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await confirmAndDeleteSession(context, ref, sessionId: sessionId, published: published);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

Future<bool> confirmAndDeleteSession(
  BuildContext context,
  WidgetRef ref, {
  required String sessionId,
  required bool published,
  bool leaveScreen = true,
}) async {
  final KiteColors colors = context.kiteColors;
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext d) => AlertDialog(
      backgroundColor: colors.bgRaised,
      title: Text('Elimina sessione', style: KiteText.titleSm(color: colors.textPrimary)),
      content: Text(
        published
            ? 'Verrà rimossa anche dalla community. Metriche e PB derivati verranno ricalcolati. Non si può annullare.'
            : 'Metriche e PB derivati verranno ricalcolati. Non si può annullare.',
        style: KiteText.body(color: colors.textSecondary),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text('Annulla', style: KiteText.body(color: colors.textTertiary))),
        TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text('Elimina', style: KiteText.body(color: colors.alert))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  try {
    await deleteSessionAction(ref, sessionId);
  } catch (e, st) {
    debugPrintStack(stackTrace: st, label: 'deleteSessionAction: $e');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Eliminazione non riuscita. Riprova.', style: KiteText.note(color: colors.textPrimary)),
        backgroundColor: colors.bgRaised,
      ));
    }
    return false;
  }
  if (leaveScreen && context.mounted) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(KiteRoutes.home);
    }
  }
  return true;
}

class SessionSheetRow extends StatelessWidget {
  const SessionSheetRow({
    super.key,
    required this.rowKey,
    required this.colors,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
  });

  final Key rowKey;
  final KiteColors colors;
  final String label;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: InkWell(
        key: rowKey,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.centerLeft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(fontFamily: 'Archivo', fontWeight: FontWeight.w500, fontSize: 13.5,
                  color: onTap == null ? colors.textTertiary : (destructive ? colors.alert : colors.textPrimary))),
              if (subtitle != null) Text(subtitle!, style: KiteText.note(color: colors.textTertiary)),
            ],
          ),
        ),
      ),
    );
  }
}
```

`session_detail_screen.dart` — `_Header` riceve `required VoidCallback onMore` e, nella `Column` di destra (righe 555-571), sopra `_SportBadge`:

```dart
            Semantics(
              button: true,
              label: 'More',
              child: InkWell(
                key: const ValueKey('session-more-button'),
                onTap: onMore,
                child: SizedBox(width: 48, height: 48, child: Center(child: KiteIcon.more(color: colors.textSecondary, size: 18))),
              ),
            ),
```

call site (riga 213-221): `onMore: () => showSessionMoreSheet(context, ref, sessionId: sessionId, published: liveSelf?.publishedAt != null || liveSyncStatus != 'local')`.

`history_screen.dart:228-245` — la `_SessionRow` viene avvolta:

```dart
                                  Dismissible(
                                    key: ValueKey('history-dismiss-${group.sessions[i].id}'),
                                    direction: DismissDirection.endToStart,
                                    background: Container(
                                      alignment: Alignment.centerRight,
                                      padding: const EdgeInsets.only(right: 18),
                                      decoration: BoxDecoration(
                                        color: colors.alert.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(KiteRadii.r2),
                                      ),
                                      child: MonoLabel('Elimina', color: colors.alert),
                                    ),
                                    confirmDismiss: (_) => confirmAndDeleteSession(
                                      context,
                                      ref,
                                      sessionId: group.sessions[i].id,
                                      published: group.sessions[i].publishedAt != null,
                                      leaveScreen: false,
                                    ),
                                    child: _SessionRow(...invariato...),
                                  ),
```

(`confirmDismiss` ritorna `true` solo a cancellazione riuscita: la riga sparisce perché lo stream si aggiorna, e `Dismissible` non resta orfano.)

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/data/session_dao_test.dart test/ui/session_detail_test.dart test/ui/history_test.dart` → verdi. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/data/session_dao.dart lib/data/session_delete_action.dart lib/ui/screens/session/session_more_sheet.dart lib/ui/screens/session/session_detail_screen.dart lib/ui/screens/history/history_screen.dart test/data/session_dao_test.dart test/ui/session_detail_test.dart test/ui/history_test.dart
git commit -m "feat(session): elimina sessione locale da dettaglio (⋯) e swipe in History, con delete remota se pubblicata (N65)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.9: Payload grezzo persistito (schema Drift v3) + `SessionRepository.reanalyze`

**Chiude:** N235
**Files:**
- Create: `test/data/migration_v3_test.dart`
- Modify: `lib/data/db.dart:9-57` (colonne `rawPayloadJson`, `cropFromMs`, `cropToMs`), `:98-155` (`schemaVersion => 3`, `onUpgrade`), `lib/data/session_dao.dart:20-40` (`insertFullSession` con `rawPayloadJson`) + nuovo `replaceTrackAndMetrics`, `lib/data/session_repository.dart:1-22`
- Test: `test/data/migration_v3_test.dart`, `test/data/session_repository_test.dart`
**Interfaces:**
- Consumes: `WatchPayload.fromJson/toJson` (`watch_payload.dart:30-55`), `analyzeSession` (`metrics_engine.dart:12`), `TrackPoint`/`ImuWindow`/`Jump` (tMs relativi all'inizio sessione: `session_detail_screen.dart:197-199` usa `startedAt + tTakeoffMs`)
- Produces: colonne `Sessions.rawPayloadJson TEXT NULL`, `Sessions.cropFromMs INT NULL`, `Sessions.cropToMs INT NULL`; `SessionDao.insertFullSession({..., String? rawPayloadJson})`; `SessionDao.replaceTrackAndMetrics({required String id, required DateTime startedAt, required int durationS, required SessionMetrics metrics, required List<TrackPoint> cleanedTrack, required int cropFromMs, required int cropToMs})` (incrementa `metricsVersion`/`trackVersion`); `class RawSession { final WatchPayload payload; final int? cropFromMs; final int? cropToMs; }`; `Future<RawSession?> SessionRepository.rawSession(String id)`; `Future<void> SessionRepository.reanalyze(String id, {required int fromMs, required int toMs})` (lancia `StateError` se pubblicata o senza raw)

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/migration_v3_test.dart` (stessa tecnica di `migration_v2_test.dart:13-18,65-110`: DDL v2 da `git show HEAD:lib/data/db.g.dart`, `PRAGMA user_version = 2`, apertura con `KiteDb`):

```dart
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

const _v2SessionsDdl = '''
CREATE TABLE IF NOT EXISTS sessions (
  id TEXT NOT NULL, sport TEXT NOT NULL, started_at INTEGER NOT NULL,
  duration_s INTEGER NOT NULL, spot_name TEXT, notes TEXT,
  metrics_json TEXT NOT NULL, track_json TEXT NOT NULL, spot_id TEXT,
  visibility TEXT NOT NULL DEFAULT 'private', published_at INTEGER,
  client_updated_at INTEGER, sync_status TEXT NOT NULL DEFAULT 'local',
  feeling INTEGER, metrics_version INTEGER NOT NULL DEFAULT 1,
  track_version INTEGER NOT NULL DEFAULT 1, PRIMARY KEY (id)
);
CREATE TABLE IF NOT EXISTS gear_items (id TEXT NOT NULL, kind TEXT NOT NULL, name TEXT NOT NULL, size_label TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE IF NOT EXISTS session_gear (session_id TEXT NOT NULL REFERENCES sessions (id), gear_id TEXT NOT NULL REFERENCES gear_items (id), PRIMARY KEY (session_id, gear_id));
CREATE TABLE IF NOT EXISTS sync_outbox (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, ref_id TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT, next_retry_at INTEGER, created_at INTEGER NOT NULL);
''';

void main() {
  test('v2 -> v3 aggiunge raw_payload_json/crop_from_ms/crop_to_ms senza toccare i dati', () async {
    final raw = sqlite3.sqlite3.openInMemory();
    raw.execute(_v2SessionsDdl);
    raw.execute("INSERT INTO sessions (id, sport, started_at, duration_s, metrics_json, track_json) "
        "VALUES ('s1', 'kite', 1700000000, 600, '{}', '[]')");
    raw.execute('PRAGMA user_version = 2;');

    final KiteDb db = KiteDb(NativeDatabase.opened(raw));
    final SessionRow row = (await db.sessionDao.sessionById('s1'))!;
    expect(row.rawPayloadJson, isNull);
    expect(row.cropFromMs, isNull);
    expect(row.durationS, 600);
    final int version = (await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version');
    expect(version, 3);
    await db.close();
  });
}
```

`test/data/session_repository_test.dart` — aggiungi:

```dart
  test('ingest conserva il payload grezzo; reanalyze su [0, 60 s] tiene 1 salto e riallinea tMs', () async {
    final s = buildKiteSession(); // 2 salti: takeoff ~30 s e ~92 s
    final String id = await repo.ingestWatchPayload(s.payload.toJson());

    final RawSession? before = await repo.rawSession(id);
    expect(before, isNotNull);
    expect(before!.payload.track.length, s.payload.track.length);
    expect(before.cropFromMs, isNull);

    await repo.reanalyze(id, fromMs: 0, toMs: 60000);

    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    expect(row.durationS, 60);
    expect(row.metricsVersion, 2);
    expect(row.trackVersion, 2);
    expect(row.cropToMs, 60000);
    final SessionMetrics m = SessionMetrics.fromJson((jsonDecode(row.metricsJson) as Map).cast<String, dynamic>());
    expect(m.jumps, hasLength(1));
    final List<dynamic> track = jsonDecode(row.trackJson) as List<dynamic>;
    expect((track.last as Map)['tMs'], lessThanOrEqualTo(60000));
    // Il raw resta integro: un secondo crop riparte sempre dall'intera registrazione.
    expect((await repo.rawSession(id))!.payload.track.length, s.payload.track.length);
  });

  test('reanalyze con fromMs > 0 riallinea startedAt e i tMs a zero', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    await repo.reanalyze(id, fromMs: 62000, toMs: 124000);
    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    expect(row.startedAt.toUtc(), s.payload.summary.startedAt.toUtc().add(const Duration(seconds: 62)));
    final List<dynamic> track = jsonDecode(row.trackJson) as List<dynamic>;
    expect((track.first as Map)['tMs'], 0);
    expect(row.cropFromMs, 62000);
  });

  test('reanalyze rifiuta sessioni pubblicate (immutabilità §4.2) e senza raw', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
      SessionsCompanion(publishedAt: Value(DateTime.now())));
    expect(() => repo.reanalyze(id, fromMs: 0, toMs: 1000), throwsStateError);

    await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
      const SessionsCompanion(publishedAt: Value(null), rawPayloadJson: Value(null)));
    expect(() => repo.reanalyze(id, fromMs: 0, toMs: 1000), throwsStateError);
  });
```

(il file ha già `db`/`repo` in `setUp`; aggiungi gli import `dart:convert`, `package:drift/drift.dart show Value, SessionsCompanion`, `package:kite/domain/session_metrics.dart`.)

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/migration_v3_test.dart test/data/session_repository_test.dart` → `The getter 'rawPayloadJson' isn't defined for the type 'SessionRow'` / `The method 'reanalyze' isn't defined`.

- [ ] **Step 3: Implementazione minima**

`lib/data/db.dart` — nella tabella `Sessions` (dopo `trackVersion`):

```dart
  /// JSON del `WatchPayload` originale (track grezza, finestre IMU, salti
  /// on-device). Serve al crop post-sessione (spec §8): senza le finestre
  /// IMU un ricalcolo su un intervallo non potrebbe rifare `refineJumps`.
  /// `null` per le sessioni importate prima dello schema v3 (per loro il
  /// crop non è disponibile, mai stimato).
  TextColumn get rawPayloadJson => text().nullable()();

  /// Finestra [from, to] in ms (relativa al raw) dell'ultimo crop applicato;
  /// `null` = sessione intera. Solo per pre-popolare l'editor.
  IntColumn get cropFromMs => integer().nullable()();
  IntColumn get cropToMs => integer().nullable()();
```

```dart
  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 2) {
        // ... blocco v1→v2 invariato. NB: `alterTable` ricrea `sessions`
        // dalla definizione Dart CORRENTE, quindi da v1 la tabella nasce
        // già con le colonne v3: niente addColumn in questo ramo.
      } else if (from < 3) {
        await m.addColumn(sessions, sessions.rawPayloadJson);
        await m.addColumn(sessions, sessions.cropFromMs);
        await m.addColumn(sessions, sessions.cropToMs);
      }
    },
    beforeOpen: ... // invariato
  );
```

`lib/data/session_dao.dart`:

```dart
  Future<void> insertFullSession({
    required SessionSummary summary,
    required SessionMetrics metrics,
    required List<TrackPoint> cleanedTrack,
    String? spotName,
    String? notes,
    String? rawPayloadJson,
  }) {
    return into(sessions).insert(
      SessionsCompanion.insert(
        // ... campi invariati ...
        rawPayloadJson: Value(rawPayloadJson),
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  /// Sostituisce traccia pulita + metriche dopo un crop. Il chiamante
  /// (`SessionRepository.reanalyze`) ha già verificato `publishedAt == null`.
  Future<void> replaceTrackAndMetrics({
    required String id,
    required DateTime startedAt,
    required int durationS,
    required SessionMetrics metrics,
    required List<TrackPoint> cleanedTrack,
    required int cropFromMs,
    required int cropToMs,
  }) => transaction(() async {
    final SessionRow row = await (select(sessions)..where((t) => t.id.equals(id))).getSingle();
    await (update(sessions)..where((t) => t.id.equals(id))).write(
      SessionsCompanion(
        startedAt: Value(startedAt),
        durationS: Value(durationS),
        metricsJson: Value(jsonEncode(metrics.toJson())),
        trackJson: Value(jsonEncode(cleanedTrack.map((p) => p.toJson()).toList())),
        metricsVersion: Value(row.metricsVersion + 1),
        trackVersion: Value(row.trackVersion + 1),
        cropFromMs: Value(cropFromMs),
        cropToMs: Value(cropToMs),
        clientUpdatedAt: Value(DateTime.now()),
      ),
    );
  });
```

`lib/data/session_repository.dart`:

```dart
import 'dart:convert';

import '../domain/imu_window.dart';
import '../domain/jump.dart';
import '../domain/session_summary.dart';
import '../domain/track_point.dart';
import '../domain/watch_payload.dart';
import '../metrics/metrics_engine.dart';
import 'db.dart';

class RawSession {
  const RawSession({required this.payload, required this.cropFromMs, required this.cropToMs});

  final WatchPayload payload;
  final int? cropFromMs;
  final int? cropToMs;

  int get durationMs => payload.summary.durationS * 1000;
}

class SessionRepository {
  final KiteDb db;

  SessionRepository(this.db);

  Future<String> ingestWatchPayload(Map<String, dynamic> json) async {
    final payload = WatchPayload.fromJson(json);
    final result = analyzeSession(payload);
    await db.sessionDao.insertFullSession(
      summary: payload.summary,
      metrics: result.metrics,
      cleanedTrack: result.cleanedTrack,
      rawPayloadJson: jsonEncode(json),
    );
    return payload.summary.id;
  }

  /// `null` se la sessione non esiste o è stata importata senza raw.
  Future<RawSession?> rawSession(String id) async {
    final SessionRow? row = await db.sessionDao.sessionById(id);
    final String? raw = row?.rawPayloadJson;
    if (row == null || raw == null) return null;
    return RawSession(
      payload: WatchPayload.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>()),
      cropFromMs: row.cropFromMs,
      cropToMs: row.cropToMs,
    );
  }

  /// Ricalcola metriche e traccia sul sottoinsieme [fromMs, toMs] del raw
  /// (spec §3 "editing/crop tracce", §8). Riallinea i tMs a zero e sposta
  /// `startedAt` così replay e feed restano coerenti. Rifiuta le sessioni
  /// pubblicate: prima `unpublishSession` (E4.7), poi crop, poi ripubblica.
  Future<void> reanalyze(String id, {required int fromMs, required int toMs}) async {
    if (toMs <= fromMs) throw ArgumentError('toMs must be > fromMs');
    final SessionRow? row = await db.sessionDao.sessionById(id);
    if (row == null) throw StateError('session $id not found');
    if (row.publishedAt != null || row.syncStatus != 'local') {
      throw StateError('published sessions are immutable (spec §4.2)');
    }
    final RawSession? raw = await rawSession(id);
    if (raw == null) throw StateError('raw payload missing for $id');

    final WatchPayload full = raw.payload;
    bool inRange(int t) => t >= fromMs && t <= toMs;
    final WatchPayload cropped = WatchPayload(
      summary: SessionSummary(
        id: full.summary.id,
        sport: full.summary.sport,
        startedAt: full.summary.startedAt.add(Duration(milliseconds: fromMs)),
        durationS: (toMs - fromMs) ~/ 1000,
      ),
      track: [
        for (final TrackPoint p in full.track)
          if (inRange(p.tMs))
            TrackPoint(tMs: p.tMs - fromMs, lat: p.lat, lon: p.lon, speedMs: p.speedMs,
                accuracyM: p.accuracyM, baroAltM: p.baroAltM),
      ],
      imu: [
        for (final ImuWindow w in full.imu)
          if (inRange(w.tMs))
            ImuWindow(tMs: w.tMs - fromMs, vertPeakG: w.vertPeakG, vertRmsG: w.vertRmsG, baroAltM: w.baroAltM),
      ],
      jumpsOnDevice: [
        for (final Jump j in full.jumpsOnDevice)
          if (inRange(j.tTakeoffMs))
            Jump(tTakeoffMs: j.tTakeoffMs - fromMs, airtimeMs: j.airtimeMs, heightM: j.heightM, landingPeakG: j.landingPeakG),
      ],
    );
    final result = analyzeSession(cropped);
    await db.sessionDao.replaceTrackAndMetrics(
      id: id,
      startedAt: cropped.summary.startedAt,
      durationS: cropped.summary.durationS,
      metrics: result.metrics,
      cleanedTrack: result.cleanedTrack,
      cropFromMs: fromMs,
      cropToMs: toMs,
    );
  }
}
```

Rigenera con `dart run build_runner build --delete-conflicting-outputs`. Verifica che `test/data/migration_v2_test.dart` e `migration_v2_interrupted_test.dart` restino verdi (aprono v1 con `schemaVersion 3`: ramo `from < 2`, tabella ricreata con le colonne v3, nessun `addColumn` duplicato).

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/data/` → verdi (inclusi migration_v2*, session_dao, sync_service). `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/data/db.dart lib/data/db.g.dart lib/data/session_dao.dart lib/data/session_dao.g.dart lib/data/session_repository.dart test/data/migration_v3_test.dart test/data/session_repository_test.dart
git commit -m "feat(data): schema v3 con payload grezzo e finestra di crop; SessionRepository.reanalyze su intervallo (N235)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.10: Sheet "Modifica traccia" (crop con anteprima e ricalcolo)

**Chiude:** N37
**Files:**
- Create: `lib/ui/screens/session/track_edit_sheet.dart`, `test/ui/track_edit_sheet_test.dart`
- Modify: `lib/ui/screens/session/session_more_sheet.dart` (voce `session-edit-track-row`), `lib/ui/screens/session/session_detail_screen.dart` (call site `showSessionMoreSheet` passa `hasRaw`)
- Test: `test/ui/track_edit_sheet_test.dart`, `test/ui/session_detail_test.dart`
**Interfaces:**
- Consumes: `SessionRepository.rawSession/reanalyze`, `RawSession` (E4.9), `sessionRepositoryProvider` (`providers.dart:11`), `sessionDetailProvider`, `SessionSheetRow` (E4.8)
- Produces: `Future<void> showTrackEditSheet(BuildContext, WidgetRef, {required String sessionId})`; `class TrackEditSheet extends ConsumerStatefulWidget { const TrackEditSheet({required this.sessionId, this.initialRangeMs}); }` (`initialRangeMs` `@visibleForTesting`: `(int, int)?`); keys `track-edit-slider`, `track-edit-apply`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/track_edit_sheet_test.dart`:

```dart
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/session/track_edit_sheet.dart';

import '../fixtures/synth.dart';

void main() {
  late KiteDb db;
  late SessionRepository repo;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
    repo = SessionRepository(db);
  });
  tearDown(() => db.close());

  Widget wrap(Widget child) => ProviderScope(
    overrides: [kiteDbProvider.overrideWithValue(db), sessionRepositoryProvider.overrideWithValue(repo)],
    child: MaterialApp(theme: kiteDarkTheme, home: Scaffold(body: child)),
  );

  testWidgets('shows the raw duration, and Applica re-analyses the chosen window', (tester) async {
    final String id = await repo.ingestWatchPayload(buildKiteSession().payload.toJson());
    await tester.pumpWidget(wrap(TrackEditSheet(sessionId: id, initialRangeMs: (0, 60000))));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('track-edit-slider')), findsOneWidget);
    expect(find.text('00:00 – 01:00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('track-edit-apply')));
    await tester.pumpAndSettle();

    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    expect(row.durationS, 60);
    final SessionMetrics m = SessionMetrics.fromJson((jsonDecode(row.metricsJson) as Map).cast<String, dynamic>());
    expect(m.jumps, hasLength(1));
  });

  testWidgets('a session without raw payload shows the honest unavailable message', (tester) async {
    final s = buildKiteSession();
    final r = analyzeSessionForTest(s); // helper locale: analyzeSession(s.payload)
    await db.sessionDao.insertFullSession(summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack);
    await tester.pumpWidget(wrap(TrackEditSheet(sessionId: s.payload.summary.id)));
    await tester.pumpAndSettle();

    expect(find.textContaining('non disponibile'), findsOneWidget);
    expect(find.byKey(const ValueKey('track-edit-apply')), findsNothing);
  });
}
```

(`analyzeSessionForTest` = `({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) analyzeSessionForTest(SynthSession s) => analyzeSession(s.payload);` con import `package:kite/metrics/metrics_engine.dart`.)

`test/ui/session_detail_test.dart` — nel test `⋯` di E4.8 (o uno nuovo): `expect(find.byKey(const ValueKey('session-edit-track-row')), findsOneWidget);` dopo l'apertura della sheet.

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/track_edit_sheet_test.dart test/ui/session_detail_test.dart` → `Couldn't resolve ... track_edit_sheet.dart`; `Found 0 widgets with key [<'session-edit-track-row'>]`.

- [ ] **Step 3: Implementazione minima**

`lib/ui/screens/session/track_edit_sheet.dart`:

```dart
/// Crop post-sessione (spec §3 Must "editing/crop tracce", §8 anti dati
/// spuri): RangeSlider sul raw, anteprima della traccia con la finestra
/// evidenziata, "Applica" → `SessionRepository.reanalyze`.
library;

import 'package:flutter/foundation.dart' show debugPrintStack, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../data/session_providers.dart';
import '../../../data/session_repository.dart';
import '../../../domain/track_point.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

Future<void> showTrackEditSheet(BuildContext context, WidgetRef ref, {required String sessionId}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => TrackEditSheet(sessionId: sessionId),
  );
}

String _mmss(int ms) {
  final int s = ms ~/ 1000;
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}

class TrackEditSheet extends ConsumerStatefulWidget {
  const TrackEditSheet({super.key, required this.sessionId, @visibleForTesting this.initialRangeMs});

  final String sessionId;

  /// Solo test: finestra iniziale al posto del crop salvato/intera sessione.
  final (int, int)? initialRangeMs;

  @override
  ConsumerState<TrackEditSheet> createState() => _TrackEditSheetState();
}

class _TrackEditSheetState extends ConsumerState<TrackEditSheet> {
  late final Future<RawSession?> _raw = ref.read(sessionRepositoryProvider).rawSession(widget.sessionId);
  RangeValues? _range;
  bool _applying = false;
  String? _error;

  Future<void> _apply(RawSession raw) async {
    final RangeValues range = _range!;
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      await ref.read(sessionRepositoryProvider).reanalyze(
        widget.sessionId,
        fromMs: range.start.round(),
        toMs: range.end.round(),
      );
      ref.invalidate(sessionDetailProvider(widget.sessionId));
      if (mounted) Navigator.of(context).pop();
    } on StateError catch (e, st) {
      debugPrintStack(stackTrace: st, label: 'reanalyze: $e');
      if (mounted) setState(() => _error = 'Sessione pubblicata: rimuovila dalla community prima di modificarla.');
    } catch (e, st) {
      debugPrintStack(stackTrace: st, label: 'reanalyze: $e');
      if (mounted) setState(() => _error = 'Modifica non riuscita. Riprova.');
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: FutureBuilder<RawSession?>(
          future: _raw,
          builder: (BuildContext context, AsyncSnapshot<RawSession?> snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
            }
            final RawSession? raw = snap.data;
            if (raw == null) {
              return Text(
                'Modifica non disponibile: questa sessione è stata importata prima che l\'app conservasse la registrazione completa.',
                style: KiteText.note(color: colors.textTertiary),
              );
            }
            final int total = raw.durationMs;
            _range ??= widget.initialRangeMs != null
                ? RangeValues(widget.initialRangeMs!.$1.toDouble(), widget.initialRangeMs!.$2.toDouble())
                : RangeValues((raw.cropFromMs ?? 0).toDouble(), (raw.cropToMs ?? total).toDouble());
            final RangeValues range = _range!;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Modifica traccia', style: KiteText.titleSm(color: colors.textPrimary)),
                const SizedBox(height: KiteSpacing.s2),
                Text('Taglia il tragitto in auto o l\'attesa in spiaggia: metriche e salti vengono ricalcolati solo sull\'intervallo scelto.',
                    style: KiteText.note(color: colors.textTertiary)),
                const SizedBox(height: KiteSpacing.s4),
                SizedBox(
                  height: 140,
                  child: CustomPaint(
                    painter: _CropPreviewPainter(
                      track: raw.payload.track,
                      fromMs: range.start.round(),
                      toMs: range.end.round(),
                      inColor: colors.measure,
                      outColor: colors.textTertiary,
                    ),
                  ),
                ),
                const SizedBox(height: KiteSpacing.s3),
                MonoLabel('${_mmss(range.start.round())} – ${_mmss(range.end.round())}', color: colors.textSecondary),
                RangeSlider(
                  key: const ValueKey('track-edit-slider'),
                  min: 0,
                  max: total.toDouble(),
                  divisions: total >= 1000 ? total ~/ 1000 : null,
                  values: range,
                  activeColor: colors.signal,
                  inactiveColor: colors.bgRaised,
                  onChanged: (RangeValues v) {
                    if (v.end - v.start < 10000) return; // minimo 10 s
                    setState(() => _range = v);
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: KiteSpacing.s2),
                  Text(_error!, style: KiteText.note(color: colors.alert)),
                ],
                const SizedBox(height: KiteSpacing.s4),
                KitePrimaryButton(
                  key: const ValueKey('track-edit-apply'),
                  colors: colors,
                  label: _applying ? 'Ricalcolo…' : 'Applica',
                  onPressed: _applying ? null : () => _apply(raw),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CropPreviewPainter extends CustomPainter {
  const _CropPreviewPainter({
    required this.track,
    required this.fromMs,
    required this.toMs,
    required this.inColor,
    required this.outColor,
  });

  final List<TrackPoint> track;
  final int fromMs;
  final int toMs;
  final Color inColor;
  final Color outColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (track.length < 2) return;
    double minLat = track.first.lat, maxLat = track.first.lat, minLon = track.first.lon, maxLon = track.first.lon;
    for (final TrackPoint p in track) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    final double spanLat = (maxLat - minLat).abs() < 1e-9 ? 1e-9 : maxLat - minLat;
    final double spanLon = (maxLon - minLon).abs() < 1e-9 ? 1e-9 : maxLon - minLon;
    Offset at(TrackPoint p) => Offset(
      (p.lon - minLon) / spanLon * (size.width - 8) + 4,
      (1 - (p.lat - minLat) / spanLat) * (size.height - 8) + 4,
    );
    final Paint inside = Paint()..color = inColor..strokeWidth = 2..style = PaintingStyle.stroke;
    final Paint outside = Paint()..color = outColor..strokeWidth = 1.5..style = PaintingStyle.stroke;
    for (int i = 1; i < track.length; i++) {
      final bool inRange = track[i].tMs >= fromMs && track[i].tMs <= toMs;
      canvas.drawLine(at(track[i - 1]), at(track[i]), inRange ? inside : outside);
    }
  }

  @override
  bool shouldRepaint(_CropPreviewPainter old) =>
      old.fromMs != fromMs || old.toMs != toMs || old.track != track;
}
```

`session_more_sheet.dart` — `showSessionMoreSheet` riceve `required bool hasRaw` e, prima della riga Elimina:

```dart
            SessionSheetRow(
              rowKey: const ValueKey('session-edit-track-row'),
              colors: colors,
              label: 'Modifica traccia',
              subtitle: published
                  ? 'Rimuovi prima dalla community'
                  : (hasRaw ? null : 'Non disponibile per questa sessione'),
              onTap: (published || !hasRaw)
                  ? null
                  : () {
                      Navigator.of(sheetContext).pop();
                      showTrackEditSheet(context, ref, sessionId: sessionId);
                    },
            ),
```

`session_detail_screen.dart`: `SessionDetail` (session_providers.dart:96-140) espone `final bool hasRaw;` (`row.rawPayloadJson != null`); call site passa `hasRaw: detail.hasRaw`.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/track_edit_sheet_test.dart test/ui/session_detail_test.dart test/data/session_providers_test.dart` → verdi. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/ui/screens/session/track_edit_sheet.dart lib/ui/screens/session/session_more_sheet.dart lib/ui/screens/session/session_detail_screen.dart lib/data/session_providers.dart test/ui/track_edit_sheet_test.dart test/ui/session_detail_test.dart
git commit -m "feat(session): sheet Modifica traccia con anteprima e ricalcolo metriche sull'intervallo (N37)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.11: Export GPX + JSON (share sheet) da Profilo e da singola sessione

**Chiude:** N240
**Files:**
- Create: `lib/export/gpx_writer.dart`, `lib/export/session_export.dart`, `test/export/gpx_writer_test.dart`, `test/export/session_export_test.dart`
- Modify: `pubspec.yaml` (dependencies: `share_plus: ^13.3.0` — versione verificata su pub.dev 2026-09-05, richiede Flutter ≥3.38.1 / Dart ≥3.10: ok con 3.41/3.11), `lib/ui/screens/profile/profile_screen.dart` (`_SettingsCard`: riga `Export my data` con onTap), `lib/ui/screens/session/session_more_sheet.dart` (voce `session-export-row`)
- Test: `test/export/*`, `test/ui/profile_paywall_test.dart`
**Interfaces:**
- Consumes: `Sessions.trackJson/metricsJson/notes/feeling` (`db.dart:15-46`), `SessionGear`/`GearItems`, `KitePreferences` (sport, level, homeSpot, displayName, units), `path_provider` (già in pubspec) per la temp dir
- Produces: `String buildGpx({required String sessionId, required DateTime startedAt, required String sport, String? spotName, required List<TrackPoint> track})`; `class SessionExporter { SessionExporter(this.db, this.prefs); Future<List<File>> writeAll(Directory dir); Future<List<File>> writeOne(Directory dir, String sessionId); }`; `Future<void> exportAllDataAction(WidgetRef ref)` e `Future<void> exportSessionAction(WidgetRef ref, String sessionId)` (creano la temp dir con `getTemporaryDirectory()` e chiamano `SharePlus.instance.share(ShareParams(files: [...], subject: 'Kite export'))`)

- [ ] **Step 1: Scrivi il test che fallisce**

`test/export/gpx_writer_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/export/gpx_writer.dart';

void main() {
  test('writes GPX 1.1 with one trkpt per point, ISO time and speed extension', () {
    final String gpx = buildGpx(
      sessionId: 's1',
      startedAt: DateTime.utc(2026, 8, 2, 15, 10),
      sport: 'wing',
      spotName: 'Lo <Stagnone> & co',
      track: const [
        TrackPoint(tMs: 0, lat: 37.87, lon: 12.45, speedMs: 0),
        TrackPoint(tMs: 1000, lat: 37.8701, lon: 12.4501, speedMs: 8.5, baroAltM: 1.2),
      ],
    );
    expect(gpx, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
    expect(gpx, contains('<gpx version="1.1"'));
    expect(RegExp('<trkpt ').allMatches(gpx).length, 2);
    expect(gpx, contains('<time>2026-08-02T15:10:01.000Z</time>'));
    expect(gpx, contains('<ele>1.2</ele>'));
    expect(gpx, contains('<kite:speed>8.5</kite:speed>'));
    // Escape XML: il nome spot non rompe il documento.
    expect(gpx, contains('Lo &lt;Stagnone&gt; &amp; co'));
    expect(gpx, isNot(contains('<Stagnone>')));
  });

  test('an empty track still yields a valid document with no trkpt', () {
    final String gpx = buildGpx(sessionId: 's', startedAt: DateTime.utc(2026), sport: 'kite', spotName: null, track: const []);
    expect(gpx, contains('</gpx>'));
    expect(gpx, isNot(contains('<trkpt')));
  });
}
```

`test/export/session_export_test.dart`:

```dart
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/export/session_export.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fixtures/synth.dart';

void main() {
  late KiteDb db;
  late Directory dir;

  setUp(() async {
    db = KiteDb(NativeDatabase.memory());
    dir = await Directory.systemTemp.createTemp('kite-export-');
    SharedPreferences.setMockInitialValues({'pref_sport': 'kite', 'pref_level': 'advanced'});
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('writeAll produces one .gpx + one .json per session plus profile.json', () async {
    final SessionRepository repo = SessionRepository(db);
    await repo.ingestWatchPayload(buildKiteSession().payload.toJson());
    await repo.ingestWatchPayload(buildWingSession().payload.toJson());
    await db.sessionDao.updateMeta('synth-kite-1', notes: 'gusty', feeling: 4, now: DateTime.now());
    final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());

    final List<File> files = await SessionExporter(db, prefs).writeAll(dir);

    final Set<String> names = files.map((f) => f.uri.pathSegments.last).toSet();
    expect(names, {'synth-kite-1.gpx', 'synth-kite-1.json', 'synth-wing-1.gpx', 'synth-wing-1.json', 'profile.json'});
    final Map<String, dynamic> kite = jsonDecode(await File('${dir.path}/synth-kite-1.json').readAsString()) as Map<String, dynamic>;
    expect(kite['notes'], 'gusty');
    expect(kite['feeling'], 4);
    expect((kite['metrics'] as Map)['jumps'], hasLength(2));
    final Map<String, dynamic> profile = jsonDecode(await File('${dir.path}/profile.json').readAsString()) as Map<String, dynamic>;
    expect(profile['sport'], 'kite');
    expect(profile['level'], 'advanced');
  });

  test('writeOne exports only that session', () async {
    final SessionRepository repo = SessionRepository(db);
    await repo.ingestWatchPayload(buildKiteSession().payload.toJson());
    final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
    final List<File> files = await SessionExporter(db, prefs).writeOne(dir, 'synth-kite-1');
    expect(files.map((f) => f.uri.pathSegments.last), ['synth-kite-1.gpx', 'synth-kite-1.json']);
  });
}
```

`test/ui/profile_paywall_test.dart` (nel primo test, sostituisce l'asserzione `find.text('GPX · CSV'), findsNothing` di E4.3): `expect(find.text('GPX · JSON ›'), findsOneWidget);`.

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/export test/ui/profile_paywall_test.dart` → `Couldn't resolve the package 'kite/export/gpx_writer.dart'`; `Found 0 widgets with text "GPX · JSON ›"`.

- [ ] **Step 3: Implementazione minima**

`pubspec.yaml` → sotto `image: ^4.9.1` aggiungi `share_plus: ^13.3.0`, poi `flutter pub get`.

`lib/export/gpx_writer.dart`:

```dart
/// GPX 1.1 puro Dart (nessuna dipendenza): un `<trk>` per sessione, un
/// `<trkpt>` per punto con `<time>` assoluto (startedAt + tMs), `<ele>` dal
/// barometro se presente e la velocità in m/s nell'estensione `kite:speed`.
library;

import '../domain/track_point.dart';

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String buildGpx({
  required String sessionId,
  required DateTime startedAt,
  required String sport,
  required String? spotName,
  required List<TrackPoint> track,
}) {
  final DateTime start = startedAt.toUtc();
  final StringBuffer b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<gpx version="1.1" creator="Kite" xmlns="http://www.topografix.com/GPX/1/1" '
        'xmlns:kite="https://kite.app/gpx/1">')
    ..writeln('  <metadata><time>${start.toIso8601String()}</time></metadata>')
    ..writeln('  <trk>')
    ..writeln('    <name>${_esc(spotName ?? sessionId)}</name>')
    ..writeln('    <type>${_esc(sport)}</type>')
    ..writeln('    <trkseg>');
  for (final TrackPoint p in track) {
    final DateTime t = start.add(Duration(milliseconds: p.tMs));
    b.writeln('      <trkpt lat="${p.lat}" lon="${p.lon}">');
    if (p.baroAltM != null) b.writeln('        <ele>${p.baroAltM}</ele>');
    b
      ..writeln('        <time>${t.toIso8601String()}</time>')
      ..writeln('        <extensions><kite:speed>${p.speedMs}</kite:speed></extensions>')
      ..writeln('      </trkpt>');
  }
  b
    ..writeln('    </trkseg>')
    ..writeln('  </trk>')
    ..writeln('</gpx>');
  return b.toString();
}
```

`lib/export/session_export.dart`:

```dart
/// Export locale senza backend (GDPR art. 20 + "export GPX" di spec §9):
/// per ogni sessione un `.gpx` (traccia) e un `.json` (summary, metriche,
/// diario, gear); più `profile.json` con le preferenze. Scrive in una
/// directory passata dal chiamante (test: temp dir; app: `getTemporaryDirectory`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/db.dart';
import '../data/providers.dart';
import '../domain/track_point.dart';
import 'gpx_writer.dart';

class SessionExporter {
  SessionExporter(this.db, this.prefs);

  final KiteDb db;
  final KitePreferences prefs;

  Future<List<File>> writeAll(Directory dir) async {
    final List<SessionRow> rows = await db.sessionDao.allSessions();
    final List<File> files = [];
    for (final SessionRow row in rows) {
      files.addAll(await _writeSession(dir, row));
    }
    files.add(await _writeProfile(dir));
    return files;
  }

  Future<List<File>> writeOne(Directory dir, String sessionId) async {
    final SessionRow? row = await db.sessionDao.sessionById(sessionId);
    if (row == null) return const [];
    return _writeSession(dir, row);
  }

  Future<List<File>> _writeSession(Directory dir, SessionRow row) async {
    final List<TrackPoint> track = (jsonDecode(row.trackJson) as List)
        .map((e) => TrackPoint.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    final List<GearRow> gear = await (db.select(db.gearItems).join([
      innerJoin(db.sessionGear, db.sessionGear.gearId.equalsExp(db.gearItems.id)),
    ])..where(db.sessionGear.sessionId.equals(row.id)))
        .map((r) => r.readTable(db.gearItems))
        .get();

    final File gpx = File('${dir.path}/${row.id}.gpx');
    await gpx.writeAsString(buildGpx(
      sessionId: row.id,
      startedAt: row.startedAt,
      sport: row.sport.name,
      spotName: row.spotName,
      track: track,
    ));
    final File json = File('${dir.path}/${row.id}.json');
    await json.writeAsString(const JsonEncoder.withIndent('  ').convert({
      'id': row.id,
      'sport': row.sport.name,
      'startedAt': row.startedAt.toUtc().toIso8601String(),
      'durationS': row.durationS,
      'spotName': row.spotName,
      'spotId': row.spotId,
      'notes': row.notes,
      'feeling': row.feeling,
      'visibility': row.visibility,
      'publishedAt': row.publishedAt?.toUtc().toIso8601String(),
      'metricsVersion': row.metricsVersion,
      'metrics': jsonDecode(row.metricsJson),
      'gear': [for (final GearRow g in gear) {'id': g.id, 'kind': g.kind, 'name': g.name, 'size': g.sizeLabel}],
    }));
    return [gpx, json];
  }

  Future<File> _writeProfile(Directory dir) async {
    final File f = File('${dir.path}/profile.json');
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert({
      'displayName': prefs.displayName,
      'sport': prefs.sport,
      'level': prefs.level,
      'homeSpotId': prefs.homeSpot,
      'units': prefs.units,
      'defaultVisibility': prefs.defaultVisibility,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
    }));
    return f;
  }
}

Future<void> _share(List<File> files, String subject) async {
  if (files.isEmpty) return;
  await SharePlus.instance.share(ShareParams(
    files: [for (final File f in files) XFile(f.path)],
    subject: subject,
  ));
}

Future<Directory> _exportDir() async {
  final Directory tmp = await getTemporaryDirectory();
  final Directory dir = Directory('${tmp.path}/kite-export');
  if (await dir.exists()) await dir.delete(recursive: true);
  return dir.create(recursive: true);
}

Future<void> exportAllDataAction(WidgetRef ref) async {
  final SessionExporter exporter = SessionExporter(ref.read(kiteDbProvider), ref.read(preferencesProvider));
  await _share(await exporter.writeAll(await _exportDir()), 'Kite — export dati');
}

Future<void> exportSessionAction(WidgetRef ref, String sessionId) async {
  final SessionExporter exporter = SessionExporter(ref.read(kiteDbProvider), ref.read(preferencesProvider));
  await _share(await exporter.writeOne(await _exportDir(), sessionId), 'Kite — sessione $sessionId');
}
```

(Se `innerJoin`/`OrderingTerm` non servono, togli l'import; con `ref.read(kiteDbProvider)` il join usa `db.select(...).join(...)` di drift.)

`profile_screen.dart` — `_SettingsCard` (riga Export, prima di Gear / Quiver):

```dart
      _SettingsRow(
        key: const ValueKey('profile-export-row'),
        colors: colors,
        label: 'Export my data',
        subtitle: 'Every session as GPX + JSON, plus your profile',
        trailingText: 'GPX · JSON',
        onTap: () async {
          try {
            await exportAllDataAction(ref);
          } catch (e, st) {
            debugPrintStack(stackTrace: st, label: 'exportAllDataAction: $e');
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text('Export failed. Try again.', style: KiteText.note(color: colors.textPrimary)),
                backgroundColor: colors.bgRaised,
              ));
            }
          }
        },
      ),
```

`session_more_sheet.dart` — voce fra Modifica traccia ed Elimina:

```dart
            SessionSheetRow(
              rowKey: const ValueKey('session-export-row'),
              colors: colors,
              label: 'Esporta GPX + JSON',
              onTap: () async {
                Navigator.of(sheetContext).pop();
                try {
                  await exportSessionAction(ref, sessionId);
                } catch (e, st) {
                  debugPrintStack(stackTrace: st, label: 'exportSessionAction: $e');
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('Export non riuscito. Riprova.', style: KiteText.note(color: colors.textPrimary)),
                      backgroundColor: colors.bgRaised,
                    ));
                  }
                }
              },
            ),
```

Aggiorna `docs/design/ui-spec.md:281` (`Export my data` → `GPX · JSON`, non CSV: le metriche sono annidate, il CSV le appiattirebbe con perdita).

- [ ] **Step 4: Esegui e verifica che passi**

`flutter pub get && flutter test test/export test/ui/profile_paywall_test.dart test/ui/session_detail_test.dart` → verdi. `flutter analyze` → 0. `cd ios && pod install` (share_plus aggiunge un pod) — la share sheet reale si verifica su device in E13.

- [ ] **Step 5: Commit**

```
git add pubspec.yaml pubspec.lock ios/Podfile.lock lib/export/gpx_writer.dart lib/export/session_export.dart lib/ui/screens/profile/profile_screen.dart lib/ui/screens/session/session_more_sheet.dart docs/design/ui-spec.md test/export/gpx_writer_test.dart test/export/session_export_test.dart test/ui/profile_paywall_test.dart
git commit -m "feat(export): GPX 1.1 + JSON per sessione e export completo con share sheet (N240)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.12: Filtri feed reali — ALL / SPOT / FOLLOWING

**Chiude:** A60
**Files:**
- Modify: `lib/data/community/feed_repository.dart:81-125` (`FeedApi`), `:185-202` (`SupabaseFeedApi.fetchFeedPage`), `:304-324` (`FeedRepository.fetchFeed`), `lib/data/community/feed_providers.dart:50-132` (`FeedFilter`, `feedFilterProvider`, notifier), `lib/ui/screens/feed/feed_screen.dart:56-59,105-116`
- Test: `test/ui/feed_test.dart` (`_FakeFeedApi` :99-214, `_row` :216-246), `test/data/feed_repository_test.dart` (`FakeFeedApi.fetchFeedPage` :25)
**Interfaces:**
- Consumes: policy `follows_select` (`social.sql:88`), `homeSpotIdProvider`, `authUserProvider`, `ensureSignedIn`, `KiteFilterRow`
- Produces: `FeedApi.fetchFeedPage({FeedCursor? before, required int limit, String? spotId, List<String>? authorIds})`; `FeedApi.fetchFolloweeIds(String userId) → Future<List<String>>`; `FeedRepository.fetchFeed({..., String? spotId, List<String>? authorIds})`; `enum FeedFilter { all, spot, following }`; `final feedFilterProvider = StateProvider<FeedFilter>((_) => FeedFilter.all)`; `FeedPostsNotifier` rilegge il filtro via `ref.watch`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/feed_test.dart` — `_FakeFeedApi`:

```dart
  /// follower_id -> followee ids (tabella `follows` finta).
  final Map<String, List<String>> followees = {};

  @override
  Future<List<String>> fetchFolloweeIds(String userId) async => List.of(followees[userId] ?? const []);

  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? spotId,
    List<String>? authorIds,
  }) async {
    final List<Map<String, dynamic>> sorted = List.of(sessions)
      ..sort(/* invariato */);
    final List<Map<String, dynamic>> filtered = [
      for (final row in sorted)
        if ((before == null || _isAfterCursor(row, before)) &&
            (spotId == null || row['spot_id'] == spotId) &&
            (authorIds == null || authorIds.contains(row['user_id'])))
          row,
    ];
    return filtered.take(limit).map(_withLiveCounts).toList();
  }
```

`_row` riceve `String? spotId` e scrive `'spot_id': spotId`. Test nuovi (gruppo FeedScreen):

```dart
    testWidgets('SPOT chip filters to the home spot; FOLLOWING to followed authors + me', (tester) async {
      const String home = '550e8400-e29b-41d4-a716-446655440000';
      const String other = '660e8400-e29b-41d4-a716-446655440000';
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.addAll([
          _row(id: 'p-home', userId: 'u-stranger', spotId: home, authorName: 'Home Rider', startedAt: fixedNow),
          _row(id: 'p-away', userId: 'u-friend', spotId: other, authorName: 'Friend Rider', startedAt: fixedNow.subtract(const Duration(hours: 1))),
          _row(id: 'p-mine', userId: 'me', spotId: null, authorName: 'Me', startedAt: fixedNow.subtract(const Duration(hours: 2))),
        ])
        ..followees['me'] = ['u-friend'];
      SharedPreferences.setMockInitialValues({'pref_home_spot': home});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: [
        ...repoOverride(api),
        ..._signedInOverrides('me'),
        preferencesProvider.overrideWithValue(prefs),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('Home Rider'), findsOneWidget);
      expect(find.text('Friend Rider'), findsOneWidget);
      expect(find.text('Me'), findsOneWidget);

      await tester.tap(find.text('SPOT'));
      await tester.pumpAndSettle();
      expect(find.text('Home Rider'), findsOneWidget);
      expect(find.text('Friend Rider'), findsNothing);
      expect(find.text('Me'), findsNothing);

      await tester.tap(find.text('FOLLOWING'));
      await tester.pumpAndSettle();
      expect(find.text('Home Rider'), findsNothing);
      expect(find.text('Friend Rider'), findsOneWidget);
      expect(find.text('Me'), findsOneWidget);

      await tester.tap(find.text('ALL'));
      await tester.pumpAndSettle();
      expect(find.text('Home Rider'), findsOneWidget);
    });

    testWidgets('SPOT without a home spot explains itself instead of silently doing nothing', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()..sessions.add(_row(id: 'p1', userId: 'u1', startedAt: fixedNow));
      SharedPreferences.setMockInitialValues({});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: [...repoOverride(api), preferencesProvider.overrideWithValue(prefs)]));
      await tester.pumpAndSettle();

      await tester.tap(find.text('SPOT'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Imposta uno spot di casa'), findsOneWidget);
      expect(find.text('Marco Fadda'), findsOneWidget); // resta su ALL
    });
```

(import `package:kite/data/providers.dart` e `package:shared_preferences/shared_preferences.dart`.)

`test/data/feed_repository_test.dart` `FakeFeedApi`: aggiungi i due parametri opzionali e `fetchFolloweeIds` (ritorna `const []`).

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/feed_test.dart test/data/feed_repository_test.dart` → `'_FakeFeedApi.fetchFeedPage' ('...') isn't a valid override of 'FeedApi.fetchFeedPage'`; dopo l'interfaccia: `Found 0 widgets with text "ALL"` / `Found 1 widget with text "Friend Rider"` sotto SPOT.

- [ ] **Step 3: Implementazione minima**

`feed_repository.dart` — interfaccia (riga 90) e implementazione:

```dart
  /// [spotId] → `spot_id = eq.<id>`; [authorIds] → `user_id = in.(…)`.
  /// Entrambi sono filtri di *scope* sopra la RLS, mai di visibilità.
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? spotId,
    List<String>? authorIds,
  });

  /// `follows?select=followee_id&follower_id=eq.<userId>` (policy
  /// `follows_select`, authenticated).
  Future<List<String>> fetchFolloweeIds(String userId);
```

```dart
  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? spotId,
    List<String>? authorIds,
  }) async {
    if (authorIds != null && authorIds.isEmpty) return const [];
    var query = _client.from('sessions').select(_kFeedSelect);
    if (spotId != null) query = query.eq('spot_id', spotId);
    if (authorIds != null) query = query.inFilter('user_id', authorIds);
    if (before != null) {
      final String ts = before.startedAt.toUtc().toIso8601String();
      query = query.or('started_at.lt.$ts,and(started_at.eq.$ts,id.lt.${before.id})');
    }
    final List<Map<String, dynamic>> rows = await query
        .order('started_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows;
  }

  @override
  Future<List<String>> fetchFolloweeIds(String userId) async {
    final List<Map<String, dynamic>> rows =
        await _client.from('follows').select('followee_id').eq('follower_id', userId);
    return [for (final row in rows) row['followee_id'] as String];
  }
```

`FeedRepository.fetchFeed` (riga 304): aggiungi `String? spotId, List<String>? authorIds` e passali a `_api.fetchFeedPage(...)`; nuovo `Future<List<String>> followeeIds(String userId) => _api.fetchFolloweeIds(userId);`.

`feed_providers.dart`:

```dart
import 'spot_repository.dart' show homeSpotIdProvider;

enum FeedFilter { all, spot, following }

/// Scope del feed scelto dalle chip. `all` = lo stream "own + public +
/// followers" che la RLS già fonde (comportamento precedente).
final feedFilterProvider = StateProvider<FeedFilter>((_) => FeedFilter.all);

class FeedPostsNotifier extends AsyncNotifier<FeedPostsState> {
  FeedCursor? _cursor;
  bool _loadingMore = false;
  String? _spotId;
  List<String>? _authorIds;

  /// Risolve filtro → parametri di query. Ritorna `false` se il filtro non
  /// è applicabile (FOLLOWING da sloggati): feed vuoto, mai un errore.
  Future<bool> _resolveScope({required bool watch}) async {
    final FeedFilter filter = watch ? ref.watch(feedFilterProvider) : ref.read(feedFilterProvider);
    _spotId = null;
    _authorIds = null;
    switch (filter) {
      case FeedFilter.all:
        return true;
      case FeedFilter.spot:
        _spotId = watch ? ref.watch(homeSpotIdProvider) : ref.read(homeSpotIdProvider);
        return _spotId != null;
      case FeedFilter.following:
        final String? me = ref.read(authUserProvider).valueOrNull?.id;
        if (me == null) return false;
        final FeedRepository? repo = ref.read(feedRepositoryProvider);
        if (repo == null) return false;
        _authorIds = [...await repo.followeeIds(me), me];
        return true;
    }
  }

  @override
  Future<FeedPostsState> build() async {
    ref.watch(authUserProvider);
    final FeedRepository? repo = ref.watch(feedRepositoryProvider);
    if (repo == null) {
      _cursor = null;
      return FeedPostsState.empty;
    }
    if (!await _resolveScope(watch: true)) return FeedPostsState.empty;
    final Set<String> blocked = await ref.watch(blockedUserIdsProvider.future);
    final FeedPage page = await repo.fetchFeed(
      limit: _kFeedPageSize, blockedUserIds: blocked, spotId: _spotId, authorIds: _authorIds);
    _cursor = page.nextCursor;
    return FeedPostsState(posts: page.posts, hasMore: page.hasMore);
  }
```

`refresh` e `loadMore` passano `spotId: _spotId, authorIds: _authorIds` (refresh richiama `await _resolveScope(watch: false)` prima del fetch).

`feed_screen.dart`:

```dart
const List<(FeedFilter, String)> _kFilters = [
  (FeedFilter.all, 'ALL'),
  (FeedFilter.spot, 'SPOT'),
  (FeedFilter.following, 'FOLLOWING'),
];

  Future<void> _selectFilter(int i) async {
    final FeedFilter filter = _kFilters[i].$1;
    if (filter == FeedFilter.spot && ref.read(homeSpotIdProvider) == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Imposta uno spot di casa in Profilo per filtrare per spot.',
            style: KiteText.note(color: context.kiteColors.textPrimary)),
        backgroundColor: context.kiteColors.bgRaised,
      ));
      return;
    }
    if (filter == FeedFilter.following && !ref.read(isSignedInProvider)) {
      final bool signedIn = await ensureSignedIn(context, ref);
      if (!signedIn) return;
    }
    ref.read(feedFilterProvider.notifier).state = filter;
  }

// nel build, al posto di `_filterIndex`:
    final FeedFilter filter = ref.watch(feedFilterProvider);
    // ...
                    KiteFilterRow(
                      colors: colors,
                      labels: [for (final f in _kFilters) f.$2],
                      selectedIndex: _kFilters.indexWhere((f) => f.$1 == filter),
                      onChanged: _selectFilter,
                    ),
```

Rimuovi `_filterIndex` (righe 57-59) e aggiorna il doc comment di libreria (righe 14-17). Aggiorna `docs/design/ui-spec.md:239` ("SPOT/FOLLOWING filter chip pair" → "ALL/SPOT/FOLLOWING").

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/feed_test.dart test/data/feed_repository_test.dart` → verdi. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/data/community/feed_repository.dart lib/data/community/feed_providers.dart lib/ui/screens/feed/feed_screen.dart docs/design/ui-spec.md test/ui/feed_test.dart test/data/feed_repository_test.dart
git commit -m "feat(feed): filtri ALL/SPOT/FOLLOWING reali (spot_id, follows) nel feed (A60)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.13: Leaderboard — selettore spot reale (`CHANGE ›`)

**Chiude:** A102
**Files:**
- Modify: `lib/data/community/leaderboard_providers.dart:224-238` (`LeaderboardQuery` con `spotId`), `:256-284` (`leaderboardProvider`, `leaderboardSpotNameProvider` → family), `lib/ui/screens/leaderboard/leaderboard_screen.dart:75-80` (stato `_spotId`), `:161-207` (`_SpotSelectorRow` con onTap)
- Test: `test/ui/leaderboard_test.dart` (`_FakeLeaderboardApi.callLog` :29,42 con spotId), `test/data/leaderboard_providers_test.dart` (se costruisce `LeaderboardQuery`)
**Interfaces:**
- Consumes: `showSpotPickerSheet`, `showChoiceSheet`/`ChoiceOption` (E4.2), `homeSpotIdProvider`, `spotInfoRealProvider`
- Produces: `LeaderboardQuery({required period, required metric, required String? spotId})` (`null` = tutti gli spot); `leaderboardSpotNameProvider` diventa `FutureProvider.family<String, String?>`; `_SpotSelectorRow({required spotName, required onTap})` con key `leaderboard-spot-row`; sheet con opzioni `'all'`, `'home'` (se home spot), `'search'`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/leaderboard_test.dart` — nei due `callLog.add` del fake includi lo spot: `callLog.add('fetchLeaderboard:$period:$sport:$metric:${spotId ?? '-'}')` (stesso per `fetchMyRank`); aggiorna le asserzioni esistenti che confrontano stringhe del callLog (`:${spotId ?? '-'}` in coda). Nuovo test:

```dart
    testWidgets('CHANGE › opens the scope sheet; "Tutti gli spot" re-queries with p_spot null', (tester) async {
      const String home = '550e8400-e29b-41d4-a716-446655440000';
      SharedPreferences.setMockInitialValues({'pref_sport': 'kite', 'pref_home_spot': home});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
      final _FakeLeaderboardApi api = _FakeLeaderboardApi();
      await tester.pumpWidget(_wrap(prefs, overrides: [
        leaderboardRepositoryProvider.overrideWithValue(LeaderboardRepository(api)),
      ]));
      await tester.pumpAndSettle();
      expect(api.callLog.last, endsWith(':$home'));

      final Finder row = find.byKey(const ValueKey('leaderboard-spot-row'));
      expect(tester.getSemantics(row).hasFlag(SemanticsFlag.isButton), isTrue);
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tutti gli spot'));
      await tester.pumpAndSettle();

      expect(api.callLog.last, endsWith(':-'));
      expect(find.text('Tutti gli spot'), findsOneWidget); // riga aggiornata
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/leaderboard_test.dart` → `Found 0 widgets with key [<'leaderboard-spot-row'>]`.

- [ ] **Step 3: Implementazione minima**

`leaderboard_providers.dart`:

```dart
class LeaderboardQuery {
  const LeaderboardQuery({required this.period, required this.metric, required this.spotId});

  final LeaderboardPeriod period;
  final LeaderboardMetric metric;

  /// `null` = classifica globale (`p_spot: null`).
  final String? spotId;

  @override
  bool operator ==(Object other) =>
      other is LeaderboardQuery && other.period == period && other.metric == metric && other.spotId == spotId;

  @override
  int get hashCode => Object.hash(period, metric, spotId);
}

// in leaderboardProvider: `spotId: query.spotId` al posto di `homeSpotIdProvider`.

/// Nome dello spot in scope (`null` → 'Tutti gli spot').
final leaderboardSpotNameProvider = FutureProvider.family<String, String?>((ref, spotId) async {
  if (spotId == null) return 'Tutti gli spot';
  final SpotRepository? repo = ref.watch(spotRepositoryProvider);
  if (repo == null) return 'Tutti gli spot';
  final SpotInfo? spot = await repo.fetchById(spotId);
  return spot?.name ?? 'Tutti gli spot';
});
```

`leaderboard_screen.dart` — stato:

```dart
  /// Scope spot: parte dal home spot (comportamento precedente) e cambia
  /// dalla riga `CHANGE ›`. `null` = tutti gli spot.
  late String? _spotId = ref.read(homeSpotIdProvider);

  Future<void> _changeSpot() async {
    final String? homeSpotId = ref.read(homeSpotIdProvider);
    final String? choice = await showChoiceSheet(
      context,
      title: 'Classifica di',
      options: [
        const ChoiceOption('all', 'Tutti gli spot'),
        if (homeSpotId != null) const ChoiceOption('home', 'Il mio home spot'),
        const ChoiceOption('search', 'Cerca uno spot…'),
      ],
      selected: _spotId == null ? 'all' : (_spotId == homeSpotId ? 'home' : 'search'),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'all':
        setState(() => _spotId = null);
      case 'home':
        setState(() => _spotId = homeSpotId);
      case 'search':
        final SpotInfo? spot = await showSpotPickerSheet(context, ref);
        if (spot != null && mounted) setState(() => _spotId = spot.id);
    }
  }
```

nel `build`: `LeaderboardQuery(period: ..., metric: ..., spotId: _spotId)` e `ref.watch(leaderboardSpotNameProvider(_spotId))`; `_SpotSelectorRow(colors: colors, spotName: spotName, onTap: _changeSpot)`.

```dart
class _SpotSelectorRow extends StatelessWidget {
  const _SpotSelectorRow({required this.colors, required this.spotName, required this.onTap});

  final KiteColors colors;
  final String spotName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Change spot',
      child: InkWell(
        key: const ValueKey('leaderboard-spot-row'),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        onTap: onTap,
        child: Container(
          // ... decorazione e Row invariate (righe 172-203) ...
        ),
      ),
    );
  }
}
```

Aggiorna il commento "visual only" (righe 161-162) e `test/data/leaderboard_providers_test.dart` dove costruisce `LeaderboardQuery` (aggiungi `spotId: null`).

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/leaderboard_test.dart test/data/leaderboard_providers_test.dart` → verdi. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/data/community/leaderboard_providers.dart lib/ui/screens/leaderboard/leaderboard_screen.dart test/ui/leaderboard_test.dart test/data/leaderboard_providers_test.dart
git commit -m "feat(leaderboard): scope spot selezionabile (tutti / home / ricerca) dalla riga CHANGE (A102)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.14: Utenti bloccati — lista e sblocco

**Chiude:** A56
**Files:**
- Create: `lib/ui/screens/profile/blocked_users_screen.dart`, `test/ui/blocked_users_test.dart`
- Modify: `lib/data/community/profile_repository.dart:103-141` (`ProfileApi`), `:145-248` (`SupabaseProfileApi`), `:324-421` (`ProfileRepository`), `:599-616` (provider/azioni), `lib/data/community/feed_providers.dart:200-204` (`unblockUserAndRefreshFeed`), `lib/ui/foundation/widgets/report_block_sheet.dart:134` (copy), `lib/ui/shell/router.dart:38-63,149-156` (route), `lib/ui/screens/profile/profile_screen.dart` (`_SettingsCard`: riga `Blocked users` solo da loggati)
- Test: `test/data/profile_repository_test.dart` (`FakeProfileApi`), `test/ui/blocked_users_test.dart`, i fake `_FakeProfileApi` di `test/ui/feed_test.dart:23-92` e `test/ui/profile_paywall_test.dart:32-93` (nuovi metodi)
**Interfaces:**
- Consumes: policy `blocked_own for all` (`social.sql:114`), `profiles_select`, `Profile`/`ProfileRepository`, `blockedUserIdsProvider`, `feedPostsProvider`
- Produces: `ProfileApi.unblock({required String blockerId, required String blockedId})`; `ProfileApi.fetchBlockedProfiles(String blockerId) → Future<List<Map<String, dynamic>>>` (righe `profiles` embed via `profiles!blocked_users_blocked_id_fkey`); `ProfileRepository.unblock(...)`, `ProfileRepository.blockedProfiles(String blockerId) → Future<List<Profile>>`; `final blockedProfilesProvider = FutureProvider<List<Profile>>`; `Future<void> unblockUserAndRefreshFeed(WidgetRef ref, String targetUserId)`; `KiteRoutes.blockedUsers = '/profile/blocked'`; `BlockedUsersScreen`; keys `blocked-row-<id>`, `blocked-unblock-<id>`, `profile-blocked-row`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/profile_repository_test.dart` — in `FakeProfileApi`:

```dart
  @override
  Future<void> unblock({required String blockerId, required String blockedId}) async {
    callLog.add('unblock:$blockerId:$blockedId');
    blocks.remove((blockerId, blockedId));
  }

  @override
  Future<List<Map<String, dynamic>>> fetchBlockedProfiles(String blockerId) async => [
    for (final (String blocker, String blocked) in blocks)
      if (blocker == blockerId)
        {'blocked_id': blocked, 'profiles': profiles[blocked] ?? {'id': blocked}},
  ];
```

e nel gruppo `report/block`:

```dart
    test('blockedProfiles lists the blocked riders and unblock removes the pair', () async {
      final FakeProfileApi api = FakeProfileApi();
      api.profiles['u2'] = {'id': 'u2', 'username': 'sofia', 'display_name': 'Sofia Marino'};
      final ProfileRepository repo = ProfileRepository(api);
      await repo.block(blockerId: 'me', blockedId: 'u2');

      final List<Profile> blocked = await repo.blockedProfiles('me');
      expect(blocked.single.id, 'u2');
      expect(blocked.single.displayLabel, 'Sofia Marino');

      await repo.unblock(blockerId: 'me', blockedId: 'u2');
      expect(await repo.blockedProfiles('me'), isEmpty);
      expect(api.callLog, contains('unblock:me:u2'));
    });
```

`test/ui/blocked_users_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/profile/blocked_users_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/profile_repository_test.dart' show FakeProfileApi;

class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._user);
  final User _user;
  @override
  User? get currentUser => _user;
  @override
  Stream<AuthState> get onAuthStateChange => Stream.value(
    AuthState(AuthChangeEvent.signedIn, Session(accessToken: 't', tokenType: 'bearer', user: _user)));
  @override
  Future<AuthResponse> signInWithIdToken({required OAuthProvider provider, required String idToken, String? nonce}) =>
      throw UnimplementedError();
  @override
  Future<void> signOut() async {}
}

User _user(String id) => User(id: id, appMetadata: const {}, userMetadata: const {}, aud: 'authenticated', createdAt: '2026-08-04T00:00:00.000Z');

void main() {
  testWidgets('lists blocked riders; Sblocca removes the row', (tester) async {
    final FakeProfileApi api = FakeProfileApi();
    api.profiles['u2'] = {'id': 'u2', 'username': 'sofia', 'display_name': 'Sofia Marino'};
    api.profiles['u3'] = {'id': 'u3', 'username': 'kim', 'display_name': null};
    api.blocks.addAll({('me', 'u2'), ('me', 'u3')});

    await tester.pumpWidget(ProviderScope(
      overrides: [
        profileRepositoryProvider.overrideWithValue(ProfileRepository(api)),
        authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_user('me')))),
      ],
      child: MaterialApp(theme: kiteDarkTheme, home: const BlockedUsersScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Sofia Marino'), findsOneWidget);
    expect(find.text('kim'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('blocked-unblock-u2')));
    await tester.pumpAndSettle();

    expect(api.callLog, contains('unblock:me:u2'));
    expect(find.text('Sofia Marino'), findsNothing);
    expect(find.text('kim'), findsOneWidget);
  });

  testWidgets('empty list shows the honest empty state', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        profileRepositoryProvider.overrideWithValue(ProfileRepository(FakeProfileApi())),
        authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_user('me')))),
      ],
      child: MaterialApp(theme: kiteDarkTheme, home: const BlockedUsersScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Nessun utente bloccato.'), findsOneWidget);
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/profile_repository_test.dart test/ui/blocked_users_test.dart` → `'FakeProfileApi.unblock' ... isn't a valid override` / `Couldn't resolve ... blocked_users_screen.dart`.

- [ ] **Step 3: Implementazione minima**

`profile_repository.dart`:

```dart
// ProfileApi
  Future<void> unblock({required String blockerId, required String blockedId});

  /// `blocked_users?select=blocked_id,profiles!blocked_users_blocked_id_fkey(id,username,display_name,avatar_url)&blocker_id=eq.<me>`
  /// — il vincolo va nominato: `blocked_users` ha DUE FK verso `profiles`
  /// (blocker/blocked) e PostgREST risponderebbe 300 PGRST201 (stesso caso
  /// di `_kFeedSelect` in feed_repository.dart).
  Future<List<Map<String, dynamic>>> fetchBlockedProfiles(String blockerId);

// SupabaseProfileApi
  @override
  Future<void> unblock({required String blockerId, required String blockedId}) async {
    await _client.from('blocked_users').delete().eq('blocker_id', blockerId).eq('blocked_id', blockedId);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchBlockedProfiles(String blockerId) async {
    return _client
        .from('blocked_users')
        .select('blocked_id,profiles!blocked_users_blocked_id_fkey(id,username,display_name,avatar_url)')
        .eq('blocker_id', blockerId)
        .order('created_at', ascending: false);
  }

// ProfileRepository
  Future<void> unblock({required String blockerId, required String blockedId}) =>
      _api.unblock(blockerId: blockerId, blockedId: blockedId);

  Future<List<Profile>> blockedProfiles(String blockerId) async {
    final List<Map<String, dynamic>> rows = await _api.fetchBlockedProfiles(blockerId);
    return [
      for (final Map<String, dynamic> row in rows)
        _parseProfile({'id': row['blocked_id'], ...((row['profiles'] as Map?)?.cast<String, dynamic>() ?? const {})}),
    ];
  }

// provider + azione (dopo blockAction)
/// Rider bloccati dall'utente corrente — `[]` da sloggati/offline. Errori
/// propagati: la schermata mostra retry, niente lista vuota finta.
final blockedProfilesProvider = FutureProvider<List<Profile>>((ref) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  final String? me = ref.watch(authUserProvider).valueOrNull?.id;
  if (repo == null || me == null) return const [];
  return repo.blockedProfiles(me);
});

Future<void> unblockAction(WidgetRef ref, String targetUserId) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.unblock(blockerId: userId, blockedId: targetUserId);
}
```

`feed_providers.dart` (dopo `blockUserAndRefreshFeed`):

```dart
/// Speculare a [blockUserAndRefreshFeed]: sblocca e invalida le stesse
/// cache più la lista bloccati.
Future<void> unblockUserAndRefreshFeed(WidgetRef ref, String targetUserId) async {
  await unblockAction(ref, targetUserId);
  ref.invalidate(blockedProfilesProvider);
  ref.invalidate(blockedUserIdsProvider);
  ref.invalidate(feedPostsProvider);
}
```

(import `profile_repository.dart show blockAction, unblockAction, blockedProfilesProvider`.)

`lib/ui/screens/profile/blocked_users_screen.dart`:

```dart
library;

import 'package:flutter/foundation.dart' show debugPrintStack;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/community/feed_providers.dart' show unblockUserAndRefreshFeed;
import '../../../data/community/profile_repository.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../shell/router.dart';

final class BlockedUsersScreen extends ConsumerStatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  ConsumerState<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends ConsumerState<BlockedUsersScreen> {
  final Set<String> _busy = {};

  Future<void> _unblock(String id) async {
    setState(() => _busy.add(id));
    try {
      await unblockUserAndRefreshFeed(ref, id);
    } catch (e, st) {
      debugPrintStack(stackTrace: st, label: 'unblock: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Sblocco non riuscito. Riprova.', style: KiteText.note(color: context.kiteColors.textPrimary)),
          backgroundColor: context.kiteColors.bgRaised,
        ));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final AsyncValue<List<Profile>> blocked = ref.watch(blockedProfilesProvider);
    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s3, KiteSpacing.s5, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                BackChevron(colors: colors, onTap: () => context.canPop() ? context.pop() : context.go(KiteRoutes.profile)),
                const SizedBox(width: 4),
                Text('Utenti bloccati', style: KiteText.titleLg(color: colors.textPrimary)),
              ]),
              const SizedBox(height: KiteSpacing.s5),
              Expanded(
                child: blocked.when(
                  loading: () => Center(child: CircularProgressIndicator(color: colors.signal)),
                  error: (Object e, StackTrace st) => Column(children: [
                    Text('Impossibile caricare la lista.', style: KiteText.note(color: colors.textTertiary)),
                    const SizedBox(height: KiteSpacing.s3),
                    KiteOutlineButton(colors: colors, label: 'Riprova', onPressed: () => ref.invalidate(blockedProfilesProvider)),
                  ]),
                  data: (List<Profile> list) => list.isEmpty
                      ? Text('Nessun utente bloccato.', style: KiteText.note(color: colors.textTertiary))
                      : ListView.separated(
                          itemCount: list.length,
                          separatorBuilder: (_, _) => const SizedBox(height: KiteSpacing.s2),
                          itemBuilder: (BuildContext context, int i) {
                            final Profile p = list[i];
                            return Container(
                              key: ValueKey('blocked-row-${p.id}'),
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(border: Border.all(color: colors.hairline), borderRadius: BorderRadius.circular(KiteRadii.r2)),
                              child: Row(children: [
                                Expanded(child: Text(p.displayLabel, style: KiteText.body(color: colors.textPrimary))),
                                TextButton(
                                  key: ValueKey('blocked-unblock-${p.id}'),
                                  onPressed: _busy.contains(p.id) ? null : () => _unblock(p.id),
                                  child: Text('Sblocca', style: KiteText.body(color: colors.signal)),
                                ),
                              ]),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
```

`router.dart`: `static const String blockedUsers = '/profile/blocked';` + `GoRoute(path: KiteRoutes.blockedUsers, builder: (context, state) => const BlockedUsersScreen())` fra le route top-level.

`profile_screen.dart` `_SettingsCard`: la card riceve `required bool signedIn` (dal `ProfileScreen.build`: `authUser != null`) e aggiunge, prima di `Gear / Quiver`:

```dart
      if (signedIn)
        _SettingsRow(
          key: const ValueKey('profile-blocked-row'),
          colors: colors,
          label: 'Blocked users',
          onTap: () => context.push(KiteRoutes.blockedUsers),
        ),
```

`report_block_sheet.dart:134`: `'Non vedrai più i suoi contenuti. Puoi sbloccarlo in seguito da Profilo → Blocked users.'`.

Fake da aggiornare con i due metodi (`unblock` no-op, `fetchBlockedProfiles` → `const []`): `test/ui/feed_test.dart:_FakeProfileApi`, `test/ui/profile_paywall_test.dart:_FakeProfileApi`.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/data/profile_repository_test.dart test/ui/blocked_users_test.dart test/ui/feed_test.dart test/ui/profile_paywall_test.dart test/ui/router_test.dart` → verdi. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/data/community/profile_repository.dart lib/data/community/feed_providers.dart lib/ui/screens/profile/blocked_users_screen.dart lib/ui/screens/profile/profile_screen.dart lib/ui/foundation/widgets/report_block_sheet.dart lib/ui/shell/router.dart test/data/profile_repository_test.dart test/ui/blocked_users_test.dart test/ui/feed_test.dart test/ui/profile_paywall_test.dart
git commit -m "feat(community): lista utenti bloccati con sblocco e refresh feed (A56)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.15: Ricerca rider + liste follower/following

**Chiude:** N53
**Files:**
- Create: `lib/ui/screens/feed/rider_search_screen.dart`, `lib/ui/screens/profile/follow_list_screen.dart`, `test/ui/rider_search_test.dart`, `test/ui/follow_list_test.dart`
- Modify: `lib/data/community/profile_repository.dart` (`ProfileApi`/`SupabaseProfileApi`/`ProfileRepository`/provider), `lib/ui/shell/router.dart` (route), `lib/ui/screens/feed/feed_screen.dart:105-116` (icona ricerca nell'header), `lib/ui/screens/profile/profile_screen.dart:363-449` (`_RealIdentitySection`: contatori tappabili), `lib/ui/foundation/widgets/mini_profile_sheet.dart:197-203` (`_CountCell` tappabili)
- Test: `test/ui/rider_search_test.dart`, `test/ui/follow_list_test.dart`, `test/data/profile_repository_test.dart`; fake `FakeProfileApi` (3 file) con i nuovi metodi
**Interfaces:**
- Consumes: policy `profiles_select` (`core.sql:109`; se E8 la restringe agli `authenticated`, la ricerca resta dietro `ensureSignedIn` e continua a funzionare), `follows_select`, `showMiniProfileSheet`, `KiteIcon.search`
- Produces: `ProfileApi.searchProfiles(String query, {int limit = 20})`, `ProfileApi.fetchFollowers(String userId)`, `ProfileApi.fetchFollowing(String userId)` (tutte `Future<List<Map<String, dynamic>>>` con righe `profiles`-shaped); `ProfileRepository.searchProfiles(String)`, `.followers(String)`, `.following(String)` → `Future<List<Profile>>`; `profileSearchProvider = FutureProvider.family<List<Profile>, String>`, `followersProvider`/`followingProvider = FutureProvider.family<List<Profile>, String>`; `KiteRoutes.riderSearch = '/riders/search'`, `KiteRoutes.followList(String userId, {required bool followers}) => '/riders/$userId/${followers ? 'followers' : 'following'}'`; `RiderSearchScreen`, `FollowListScreen({required userId, required followers})`; keys `feed-search-button`, `rider-search-field`, `rider-row-<id>`, `profile-followers-count`, `profile-following-count`

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/profile_repository_test.dart` — `FakeProfileApi`:

```dart
  @override
  Future<List<Map<String, dynamic>>> searchProfiles(String query, {int limit = 20}) async {
    callLog.add('searchProfiles:$query');
    final String q = query.toLowerCase();
    return [
      for (final Map<String, dynamic> p in profiles.values)
        if (((p['username'] as String?) ?? '').toLowerCase().contains(q) ||
            ((p['display_name'] as String?) ?? '').toLowerCase().contains(q))
          Map<String, dynamic>.of(p),
    ].take(limit).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> fetchFollowers(String userId) async => [
    for (final (String follower, String followee) in follows)
      if (followee == userId) {'profiles': profiles[follower] ?? {'id': follower}},
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchFollowing(String userId) async => [
    for (final (String follower, String followee) in follows)
      if (follower == userId) {'profiles': profiles[followee] ?? {'id': followee}},
  ];
```

test:

```dart
  group('ProfileRepository.searchProfiles/followers/following', () {
    test('search trims and requires 2+ chars; lists map embedded profiles', () async {
      final FakeProfileApi api = FakeProfileApi();
      api.profiles['u1'] = {'id': 'u1', 'username': 'marco', 'display_name': 'Marco Fadda'};
      api.profiles['u2'] = {'id': 'u2', 'username': 'sofia', 'display_name': 'Sofia Marino'};
      api.follows.addAll({('u1', 'u2'), ('me', 'u2')});
      final ProfileRepository repo = ProfileRepository(api);

      expect(await repo.searchProfiles(' m '), isEmpty);
      expect(api.callLog.where((c) => c.startsWith('searchProfiles')), isEmpty);
      expect((await repo.searchProfiles('mar')).map((p) => p.id), ['u1', 'u2']); // "Marino" matcha
      expect((await repo.followers('u2')).map((p) => p.id).toSet(), {'u1', 'me'});
      expect((await repo.following('u1')).single.id, 'u2');
    });
  });
```

`test/ui/rider_search_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/feed/rider_search_screen.dart';

import '../data/profile_repository_test.dart' show FakeProfileApi;

void main() {
  testWidgets('typing searches (debounced) and rows open the mini profile', (tester) async {
    final FakeProfileApi api = FakeProfileApi();
    api.profiles['u1'] = {'id': 'u1', 'username': 'marco', 'display_name': 'Marco Fadda'};
    await tester.pumpWidget(ProviderScope(
      overrides: [profileRepositoryProvider.overrideWithValue(ProfileRepository(api))],
      child: MaterialApp(theme: kiteDarkTheme, home: const RiderSearchScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Cerca un rider per nome o username.'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('rider-search-field')), 'mar');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(api.callLog.where((c) => c == 'searchProfiles:mar'), hasLength(1));
    expect(find.text('Marco Fadda'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rider-row-u1')));
    await tester.pumpAndSettle();
    expect(find.text('@marco'), findsOneWidget); // MiniProfileSheet
  });
}
```

`test/ui/follow_list_test.dart`:

```dart
  testWidgets('followers list renders the embedded profiles', (tester) async {
    final FakeProfileApi api = FakeProfileApi();
    api.profiles['u1'] = {'id': 'u1', 'username': 'marco', 'display_name': 'Marco Fadda'};
    api.follows.add(('u1', 'me'));
    await tester.pumpWidget(ProviderScope(
      overrides: [profileRepositoryProvider.overrideWithValue(ProfileRepository(api))],
      child: MaterialApp(theme: kiteDarkTheme, home: const FollowListScreen(userId: 'me', followers: true)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Follower'), findsOneWidget);
    expect(find.text('Marco Fadda'), findsOneWidget);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/profile_repository_test.dart test/ui/rider_search_test.dart test/ui/follow_list_test.dart` → override non validi / import non risolti.

- [ ] **Step 3: Implementazione minima**

`profile_repository.dart`:

```dart
// ProfileApi
  /// `profiles?or=(username.ilike.*q*,display_name.ilike.*q*)&limit=20`.
  Future<List<Map<String, dynamic>>> searchProfiles(String query, {int limit = 20});

  /// `follows?select=profiles!follows_follower_id_fkey(id,username,display_name,avatar_url)&followee_id=eq.<id>`
  Future<List<Map<String, dynamic>>> fetchFollowers(String userId);

  /// `follows?select=profiles!follows_followee_id_fkey(...)&follower_id=eq.<id>`
  Future<List<Map<String, dynamic>>> fetchFollowing(String userId);

// SupabaseProfileApi
  static const String _kEmbed = 'id,username,display_name,avatar_url';

  @override
  Future<List<Map<String, dynamic>>> searchProfiles(String query, {int limit = 20}) async {
    final String q = query.replaceAll(',', ' ').replaceAll('*', ' ');
    return _client.from('profiles').select(_kProfileSelect)
        .or('username.ilike.*$q*,display_name.ilike.*$q*')
        .order('username').limit(limit);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchFollowers(String userId) async {
    return _client.from('follows')
        .select('profiles!follows_follower_id_fkey($_kEmbed)')
        .eq('followee_id', userId).order('created_at', ascending: false);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchFollowing(String userId) async {
    return _client.from('follows')
        .select('profiles!follows_followee_id_fkey($_kEmbed)')
        .eq('follower_id', userId).order('created_at', ascending: false);
  }

// ProfileRepository
  /// Meno di 2 caratteri ⇒ `[]` senza round trip (una lettera restituirebbe
  /// mezza community).
  Future<List<Profile>> searchProfiles(String query) async {
    final String trimmed = query.trim();
    if (trimmed.length < 2) return const [];
    final rows = await _api.searchProfiles(trimmed);
    return [for (final row in rows) _parseProfile(row)];
  }

  Future<List<Profile>> followers(String userId) async => _embedded(await _api.fetchFollowers(userId));
  Future<List<Profile>> following(String userId) async => _embedded(await _api.fetchFollowing(userId));

  List<Profile> _embedded(List<Map<String, dynamic>> rows) => [
    for (final Map<String, dynamic> row in rows)
      if (row['profiles'] is Map) _parseProfile((row['profiles'] as Map).cast<String, dynamic>()),
  ];

// provider
final profileSearchProvider = FutureProvider.family<List<Profile>, String>((ref, query) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  if (repo == null) return const [];
  return repo.searchProfiles(query);
});
final followersProvider = FutureProvider.family<List<Profile>, String>((ref, userId) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  if (repo == null) return const [];
  return repo.followers(userId);
});
final followingProvider = FutureProvider.family<List<Profile>, String>((ref, userId) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  if (repo == null) return const [];
  return repo.following(userId);
});
```

`lib/ui/screens/feed/rider_search_screen.dart` (stessa struttura debounced di `SpotPickerSheet`, E4.2):

```dart
final class RiderSearchScreen extends ConsumerStatefulWidget {
  const RiderSearchScreen({super.key});
  @override
  ConsumerState<RiderSearchScreen> createState() => _RiderSearchScreenState();
}

class _RiderSearchScreenState extends ConsumerState<RiderSearchScreen> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() { _debounce?.cancel(); _controller.dispose(); super.dispose(); }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () { if (mounted) setState(() => _query = v.trim()); });
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final bool offline = ref.watch(profileRepositoryProvider) == null;
    final AsyncValue<List<Profile>> results = (_query.length < 2 || offline)
        ? const AsyncValue.data(<Profile>[])
        : ref.watch(profileSearchProvider(_query));
    final List<Profile> riders = results.valueOrNull ?? const [];
    final String status = offline
        ? 'Serve una connessione per cercare rider.'
        : _query.length < 2
        ? 'Cerca un rider per nome o username.'
        : results.hasError
        ? 'Ricerca non riuscita. Riprova.'
        : (riders.isEmpty && !results.isLoading) ? 'Nessun rider trovato.' : '';
    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s3, KiteSpacing.s5, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              BackChevron(colors: colors, onTap: () => context.canPop() ? context.pop() : context.go(KiteRoutes.feed)),
              const SizedBox(width: 4),
              Text('Cerca rider', style: KiteText.titleLg(color: colors.textPrimary)),
            ]),
            const SizedBox(height: KiteSpacing.s4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(border: Border.all(color: colors.hairline), borderRadius: BorderRadius.circular(KiteRadii.r2)),
              child: Row(children: [
                KiteIcon.search(color: colors.textTertiary, size: 18),
                const SizedBox(width: KiteSpacing.s3),
                Expanded(child: TextField(
                  key: const ValueKey('rider-search-field'),
                  controller: _controller, autofocus: true, onChanged: _onChanged,
                  style: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textPrimary),
                  decoration: InputDecoration(isDense: true, border: InputBorder.none, hintText: 'Nome o @username',
                    hintStyle: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textTertiary)),
                )),
              ]),
            ),
            const SizedBox(height: KiteSpacing.s4),
            if (status.isNotEmpty) Text(status, style: KiteText.note(color: colors.textTertiary))
            else Expanded(child: ListView.separated(
              itemCount: riders.length,
              separatorBuilder: (_, _) => const SizedBox(height: KiteSpacing.s2),
              itemBuilder: (BuildContext context, int i) => RiderRow(
                colors: colors, profile: riders[i],
                onTap: () => showMiniProfileSheet(context, ref, userId: riders[i].id),
              ),
            )),
          ]),
        ),
      ),
    );
  }
}

/// Riga rider condivisa con FollowListScreen: avatar iniziale, nome, @username.
class RiderRow extends StatelessWidget {
  const RiderRow({super.key, required this.colors, required this.profile, required this.onTap});
  final KiteColors colors;
  final Profile profile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true, label: profile.displayLabel,
      child: InkWell(
        key: ValueKey('rider-row-${profile.id}'),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(border: Border.all(color: colors.hairline), borderRadius: BorderRadius.circular(KiteRadii.r2)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(profile.displayLabel, style: KiteText.body(color: colors.textPrimary)),
            if (profile.username != null) Text('@${profile.username}', style: KiteText.note(color: colors.textTertiary)),
          ]),
        ),
      ),
    );
  }
}
```

`lib/ui/screens/profile/follow_list_screen.dart`: `FollowListScreen({required this.userId, required this.followers})` — titolo `'Follower'`/`'Following'`, `ref.watch((followers ? followersProvider : followingProvider)(userId))`, `when` con loading/errore+`Riprova`/vuoto `'Nessuno, per ora.'`/lista di `RiderRow` che apre `showMiniProfileSheet`.

`router.dart`: `riderSearch = '/riders/search'`, `followList(...)`, due `GoRoute` (`'/riders/search'` PRIMA di `'/riders/:id/:kind'`; `kind` validato: `state.pathParameters['kind'] == 'followers'`).

`feed_screen.dart` (riga 108): il titolo diventa `Row(children: [Text('Feed', ...), const SizedBox(width: 8), Semantics(button: true, label: 'Cerca rider', child: InkWell(key: const ValueKey('feed-search-button'), onTap: () async { if (await ensureSignedIn(context, ref) && context.mounted) context.push(KiteRoutes.riderSearch); }, child: SizedBox(width: 48, height: 48, child: Center(child: KiteIcon.search(color: colors.textSecondary, size: 18)))))])`.

`profile_screen.dart` `_RealIdentitySection` (riga 422-431): il `Text('${counts.followers} follower · …')` diventa due `GestureDetector` con key `profile-followers-count`/`profile-following-count` che fanno `context.push(KiteRoutes.followList(userId, followers: true/false))`; `mini_profile_sheet.dart` `_CountCell` riceve `onTap` analogo (chiude la sheet con `Navigator.pop` e poi `context.push`).

Fake da aggiornare con i 3 metodi (ritornano `const []`): `test/ui/feed_test.dart:_FakeProfileApi`, `test/ui/profile_paywall_test.dart:_FakeProfileApi`.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/data/profile_repository_test.dart test/ui/rider_search_test.dart test/ui/follow_list_test.dart test/ui/feed_test.dart test/ui/profile_paywall_test.dart test/ui/router_test.dart` → verdi. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/data/community/profile_repository.dart lib/ui/screens/feed/rider_search_screen.dart lib/ui/screens/profile/follow_list_screen.dart lib/ui/screens/feed/feed_screen.dart lib/ui/screens/profile/profile_screen.dart lib/ui/foundation/widgets/mini_profile_sheet.dart lib/ui/shell/router.dart test/data/profile_repository_test.dart test/ui/rider_search_test.dart test/ui/follow_list_test.dart test/ui/feed_test.dart test/ui/profile_paywall_test.dart
git commit -m "feat(community): ricerca rider per nome/username e liste follower/following (N53)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.16: Onboarding step 4 onesto — permessi richiesti dal Watch, niente toggle decorativi

**Chiude:** A70, N242
**Files:**
- Modify: `lib/ui/screens/onboarding/step4_permissions.dart:1-112` (copy/card senza toggle), `:114-175` (`_PermissionCard` → info card), `lib/ui/screens/onboarding/onboarding_flow.dart:60-64,81-88,123-137`, `lib/data/providers.dart:46-47,81-92` (rimozione `permHealth`/`permLocation`), `docs/design/ui-spec.md:206-209`
- Test: `test/ui/onboarding_test.dart:309-341` e `:470-502`
**Interfaces:**
- Consumes: nulla di nuovo. Lato watch NON cambia: `AppModel.start` (`ios/KiteWatch/AppModel.swift:87-98`) continua a richiedere CoreLocation when-in-use + HealthKit incondizionatamente perché la `HKWorkoutSession` è ciò che tiene vivo il GPS in background — è la copy dell'iPhone che si allinea a questo fatto
- Produces: `PermissionsStep({required colors, required displayName, required onDisplayNameChanged, required onFinish, required onBack})` (nessun toggle); `KitePreferences` senza `permHealth`/`permLocation`; step 4 con 2 info card (`Location`, `Apple Health`) e nessuna card Notifications

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/onboarding_test.dart` — sostituisci il test alla riga 309 (`'permissions step renders 3 toggles, location locked on'`) con:

```dart
  testWidgets('permissions step: two info cards, no toggles, no notifications promise', (tester) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('CONTINUE')); // 1 -> 2
    await tester.pumpAndSettle();
    await tester.tap(find.text('SKIP')); // 2 -> 3
    await tester.pumpAndSettle();
    await tester.tap(find.text('SKIP')); // 3 -> 4
    await tester.pumpAndSettle();

    expect(find.byType(KiteToggle), findsNothing);
    expect(find.text('Two permissions, asked on the Watch'), findsOneWidget);
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Apple Health'), findsOneWidget);
    expect(find.textContaining('always'), findsNothing);
    expect(find.text('Notifications'), findsNothing);
    expect(find.textContaining('Everything works without it'), findsNothing);
    expect(find.textContaining('first session'), findsWidgets);
  });
```

e sostituisci il test alla riga 470 (`'the two persisted permission toggles ...'`) con:

```dart
    testWidgets('finishing onboarding writes no permission prefs (they no longer exist)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(prefs, _freshDb()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('CONTINUE'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SKIP'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SKIP'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('START RIDING'));
      await tester.tap(find.text('START RIDING'));
      await tester.pumpAndSettle();

      final SharedPreferences raw = await SharedPreferences.getInstance();
      expect(raw.containsKey('pref_perm_health'), isFalse);
      expect(raw.containsKey('pref_perm_location'), isFalse);
      expect(prefs.onboardingDone, isTrue);
      await _settle(tester);
    });
```

Rimuovi l'import `kite_toggle.dart` se non più usato altrove nel file (`find.byType(KiteToggle)` lo usa ancora: tienilo).

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/onboarding_test.dart` → `Expected: no matching candidates / Actual: ... Found 3 widgets with type "KiteToggle"`.

- [ ] **Step 3: Implementazione minima**

`step4_permissions.dart`:

```dart
/// 1.4 Permissions — "reason before ask", riscritto per dire il vero
/// (A70/N242): l'app iPhone non chiede alcun permesso di sistema. Le due
/// autorizzazioni reali (CoreLocation when-in-use e HealthKit workout)
/// vengono richieste dall'app Watch al primo Start (ios/KiteWatch/
/// AppModel.swift `start`). HealthKit non è opzionale: la HKWorkoutSession è
/// ciò che mantiene attivo il GPS in background sul Watch. Nessuna card
/// Notifications: non esiste infrastruttura push (arriva con gli alert
/// vento, E10). Niente toggle: un interruttore che non comanda nulla è una
/// consent UI decorativa.
library;

import 'package:flutter/material.dart';

import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import 'onboarding_common.dart';

class PermissionsStep extends StatelessWidget {
  const PermissionsStep({
    super.key,
    required this.colors,
    required this.displayName,
    required this.onDisplayNameChanged,
    required this.onFinish,
    required this.onBack,
  });

  final KiteColors colors;
  final String displayName;
  final ValueChanged<String> onDisplayNameChanged;
  final VoidCallback onFinish;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return OnboardingScaffold(
      colors: colors,
      step: 4,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Two permissions, asked on the Watch', style: onboardingH1(color: colors.textPrimary)),
          const SizedBox(height: KiteSpacing.s6),
          _NameField(colors: colors, value: displayName, onChanged: onDisplayNameChanged),
          const SizedBox(height: KiteSpacing.s6),
          _PermissionCard(
            colors: colors,
            icon: KiteIcon.gpsLock(color: colors.ok, size: 22),
            title: 'Location',
            body: 'The Watch asks for it at your first session start. It records your '
                'track on the Watch itself — the phone can stay in the van.',
          ),
          const SizedBox(height: KiteSpacing.s3),
          _PermissionCard(
            colors: colors,
            icon: OnboardingIcons.heart(color: colors.alert, size: 22),
            title: 'Apple Health',
            body: 'Required: every session runs as a Health workout, which is what '
                'keeps GPS alive in the background. Heart rate and calories are '
                'saved to Health. The Watch asks at your first session.',
          ),
          const SizedBox(height: KiteSpacing.s6 + 2),
          OnboardingReliabilityNote(colors: colors),
        ],
      ),
      footer: KitePrimaryButton(colors: colors, label: 'Start riding', onPressed: onFinish),
    );
  }
}

/// Info card: icona + titolo + spiegazione. Nessun toggle (vedi doc di
/// libreria).
class _PermissionCard extends StatelessWidget {
  const _PermissionCard({required this.colors, required this.icon, required this.title, required this.body});

  final KiteColors colors;
  final Widget icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(border: Border.all(color: colors.hairline), borderRadius: BorderRadius.circular(KiteRadii.r2)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            SizedBox(width: 22, height: 22, child: icon),
            const SizedBox(width: KiteSpacing.s3),
            Expanded(child: Text(title, style: TextStyle(fontFamily: 'Archivo', fontWeight: FontWeight.w600, fontSize: 15, color: colors.textPrimary))),
          ]),
          const SizedBox(height: 10),
          Text(body, style: TextStyle(fontFamily: 'Archivo', fontWeight: FontWeight.w400, fontSize: 12, height: 1.5, color: colors.textSecondary)),
        ],
      ),
    );
  }
}
// _NameField invariato (righe 177-239).
```

`onboarding_flow.dart`: rimuovi `_locationOn`, `_notificationsOn`, `_healthOn` (righe 60-64), le due `prefs.setPerm*` (87-88) e i parametri `locationOn/notificationsOn/healthOn/onNotificationsChanged/onHealthChanged` nel `case 4` (129-134); aggiorna il doc comment (righe 9-14). `providers.dart`: rimuovi `_kPermHealth`, `_kPermLocation`, `permHealth/setPermHealth`, `permLocation/setPermLocation` (46-47, 81-92) e la menzione nel doc comment. Rimuovi l'import `kite_toggle.dart` da step4.

`docs/design/ui-spec.md:206-209` (1.4): sostituisci la riga "Data class: REAL — these map directly to real iOS permission APIs" con "Data class: REAL — informational: the two system prompts (CoreLocation when-in-use, HealthKit workout) are raised by the Watch app at the first session start; the iPhone app requests nothing itself and there are no notifications until wind alerts exist."

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/onboarding_test.dart test/ui/router_test.dart` → verdi. `flutter analyze` → 0 (nessun consumer residuo di `permHealth`/`permLocation`: `grep -rn "permHealth\|permLocation" lib test` vuoto).

- [ ] **Step 5: Commit**

```
git add lib/ui/screens/onboarding/step4_permissions.dart lib/ui/screens/onboarding/onboarding_flow.dart lib/data/providers.dart docs/design/ui-spec.md test/ui/onboarding_test.dart
git commit -m "fix(onboarding): step permessi onesto — location/health richiesti dal Watch, niente toggle né notifiche (A70, N242)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E4.17: Debito — l'onboarding step 3 usa `SpotPickerSheet` (una sola UI di ricerca spot)

**Chiude:** debito aperto da E4.2 (review round 1, finding 4) — nessun difetto d'audit numerato.

**Perché esiste.** E4.2 ha creato `lib/ui/foundation/widgets/spot_picker_sheet.dart` copiando quasi verbatim la ricerca di `lib/ui/screens/onboarding/step3_home_spot.dart` (debounce 300 ms, `_onChanged`, scala di stato, campo 13.5 Archivo, riga spot). La copia è divergita subito: aveva perso il ramo `results.hasError` e diceva "Nessuno spot trovato." su un errore di rete (audit 9 riaperto). Il fix di round 1 ha estratto **la parte che aveva mentito** — debounce, testi e ordine dei rami — in `lib/ui/foundation/widgets/spot_search_status.dart`, usata da entrambi. Restano duplicati il **widget** del campo di ricerca (`_SearchField` in step3 vs il `Container`+`TextField` nella sheet) e la riga risultato (`OnboardingSelectableCard` con selezione vs riga 48 pt tappabile). Non è più il difetto che ha causato la regressione, ma è ancora una superficie doppia da tenere allineata.

**Files:**
- Modify: `lib/ui/screens/onboarding/step3_home_spot.dart` (usa il campo/riga condivisi o apre direttamente `showSpotPickerSheet`), `lib/ui/foundation/widgets/spot_picker_sheet.dart` (estrai `SpotSearchField` e `SpotResultRow`, o esponi un `resultBuilder` per la variante "selezionabile" dell'onboarding)
- Test: `test/ui/onboarding_test.dart` (i test di step 3 devono restare verdi **senza** riscritture di asserzione: la copy e gli stati non cambiano)

**Vincolo.** Nessun cambiamento visibile all'onboarding: stesse stringhe, stesso layout a card selezionabili, stesso comportamento del bottone primario ("Continue without one" / "Set as home spot"). È un refactor, non un redesign — se per unificare servisse cambiare la UI dell'onboarding, il task si chiude decidendo di **non** unificare i widget e documentandolo qui.

**Dipendenze.** Dopo E4.13 (la Leaderboard diventa il terzo chiamante di `showSpotPickerSheet`: unificare prima significherebbe rifarlo dopo).

---

### Task E4.18: Debito — una superficie utente per "questa scrittura non è ancora passata al server"

**Chiude:** debito aperto da E4.4 (review round 2 e 3, osservazione ricorrente) — nessun difetto d'audit numerato.

**Perché esiste.** E4.4 ha reso durevole la cancellazione di un gear: la riga locale sparisce subito e una entry `delete_gear` in outbox porta via quella remota. Quando la DELETE remota non passa (permessi, deriva di schema) l'entry non va più in dead-letter, viene *parcheggiata* e ritentata una volta al giorno (`kGearDeleteParkDelay`, `sync_service.dart`). Lo stato quindi non è più **perso** — l'intento resta in coda, il gear resta fuori dal quiver e il fallimento è a log (`KiteLog.e`) — ma l'utente non lo **vede**: nessuna schermata dice "la cancellazione non è ancora arrivata al server". È la stessa lacuna delle sessioni `syncStatus == 'failed'`, che E1.6 ha reso visibili solo dentro il Session Detail: chi non riapre quella sessione non sa che è ferma. Serve un posto unico che risponda a "c'è qualcosa che non è ancora passato?".

> **Aggiornamento 2026-09-08 (review E8.1, round 3).** I kind parcheggiati sono ora **tre**, non
> uno: a `delete_gear` si sono aggiunti `delete_session_remote` (E4.7) e `update_session_meta`
> (E8.1 round 2, rilievo 4 — i metadati locali restano diversi da quelli sul server). La mappa
> autoritativa è `_parkedKindConsequence` in `lib/data/sync/sync_service.dart`, che per ogni kind
> porta già la conseguenza in chiaro: la superficie di E4.18 la legge da lì invece di
> riscriverne una copia. Nessuno dei tre percorsi perde più l'informazione (l'entry resta in coda
> con il suo `last_error`); quello che manca è solo il **vederla**. E8.1 non copre questo debito.


**Files (indicativi, da confermare in fase di brief):**
- Create: una vista dello stato di sync (riga in Profilo → Settings, o sheet "Sync") che legge l'outbox e le sessioni `failed`
- Modify: `lib/data/sync/sync_service.dart` (esporre uno stream/lettura dello stato della coda: quante entry, di che kind, con che `lastError`), `lib/data/sync/outbox_dao.dart`
- Test: widget test sulla nuova superficie (coda vuota → nessun rumore; una `delete_gear` parcheggiata → riga leggibile con il motivo e "Riprova adesso"), test DAO sulla lettura aggregata

**Vincoli.** Data honesty: mai un conteggio inventato, coda vuota = niente riga (non "0 in attesa" mascherato da successo). Nessuna migration. "Riprova adesso" deve passare da `markDueNow` + `drainOnce`, non da un secondo percorso di scrittura. Un errore permanente resta leggibile in chiaro, non "Errore generico".

**Dipendenze.** Dopo E4.7 (introduce `delete_session_remote`, cioè un secondo kind con lo stesso problema: la superficie va disegnata su tutti i kind, non sul solo `delete_gear`) e dopo E8.1 (terzo kind, `update_session_meta`). E7 tradurrà le stringhe.
