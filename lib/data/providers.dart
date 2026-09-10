import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/units.dart';
import 'db.dart';
import 'session_repository.dart';

/// Iniettato da `main()` via `ProviderScope.overrides` una volta pronti
/// `KiteDb` e `SessionRepository`. Nessun default utilizzabile: un uso
/// senza override è un errore di programmazione (wiring mancante), non uno
/// stato "vuoto" da gestire silenziosamente.
final sessionRepositoryProvider = Provider<SessionRepository>((ref) {
  throw UnimplementedError(
    'sessionRepositoryProvider non è stato sovrascritto',
  );
});

/// Iniettato da `main()` insieme a [sessionRepositoryProvider] (stessa
/// istanza `KiteDb` passata al repository). Ogni provider dati reale in
/// `session_providers.dart` legge da qui — mai una seconda connessione al
/// DB. Stesso contratto "throw unless overridden" di sopra.
final kiteDbProvider = Provider<KiteDb>((ref) {
  throw UnimplementedError('kiteDbProvider non è stato sovrascritto');
});

/// Privacy proposta al publish finché l'utente non ne sceglie un'altra in
/// Profilo (A23). Unica risposta dell'app alla domanda "qual è il mio default
/// di privacy": la legge la riga Profilo, la esporta `session_export.dart` e
/// la preseleziona il selettore di publish, che la traduce nel suo indice
/// (`kPublishDefaultVisibilityIndex` in `session_detail_screen.dart`).
/// Condivide, ma resta ristretto ai follower.
const String kDefaultVisibility = 'followers';

/// Wrapper tipizzato su [SharedPreferences] — l'unica superficie da cui le
/// schermate leggono/scrivono preferenze locali (onboarding, sport/livello
/// dichiarati, spot di casa, unità, lingua). Ogni getter legge live
/// dall'istanza sottostante (nessuna cache), quindi il redirect di
/// go_router e le schermate vedono sempre lo stato corrente senza dover
/// invalidare il provider.
class KitePreferences {
  const KitePreferences(this._prefs);

  final SharedPreferences _prefs;

  static const String _kOnboardingDone = 'onboarding_done';
  static const String _kSport = 'pref_sport';
  static const String _kLeaderboardSport = 'pref_leaderboard_sport';
  static const String _kLevel = 'pref_level';
  static const String _kHomeSpot = 'pref_home_spot';
  static const String _kUnits = 'pref_units';
  static const String _kLocale = 'pref_locale';
  static const String _kDisplayName = 'pref_display_name';
  static const String _kOnboardingOwner = 'pref_onboarding_owner_uid';
  static const String _kDefaultVisibility = 'pref_default_visibility';

  /// Gate iniziale del router: `false` finché l'onboarding (S1) non chiama
  /// [setOnboardingDone].
  bool get onboardingDone => _prefs.getBool(_kOnboardingDone) ?? false;
  Future<void> setOnboardingDone(bool value) =>
      _prefs.setBool(_kOnboardingDone, value);

  /// Sport dichiarato in onboarding 1.1 (`'kite'` / `'wing'` / `'both'`).
  String? get sport => _prefs.getString(_kSport);
  Future<void> setSport(String value) => _prefs.setString(_kSport, value);

  /// Sport scelto *nella schermata Leaderboard* (`'kite'` / `'wing'`). È
  /// distinto da [sport] (dichiarazione di onboarding, che ammette `'both'`,
  /// valore che le RPC `get_leaderboard`/`get_my_rank` non accettano):
  /// serve una scelta esplicita e persistente, altrimenti chi dichiara
  /// "Both" resta bloccato su wing (A36).
  String? get leaderboardSport => _prefs.getString(_kLeaderboardSport);
  Future<void> setLeaderboardSport(String value) =>
      _prefs.setString(_kLeaderboardSport, value);

  /// Livello auto-dichiarato in onboarding 1.2 (`'learning'` /
  /// `'intermediate'` / `'advanced'`) — non è un gate metriche, solo tono
  /// del Coach (ui-spec §3 1.2).
  String? get level => _prefs.getString(_kLevel);
  Future<void> setLevel(String value) => _prefs.setString(_kLevel, value);

  /// Id dello spot scelto in onboarding 1.3 come spot di casa.
  String? get homeSpot => _prefs.getString(_kHomeSpot);
  Future<void> setHomeSpot(String value) => _prefs.setString(_kHomeSpot, value);

  /// Visibilità proposta al primo publish di una sessione: `'private'`,
  /// `'followers'` o `'public'`. Solo un default del selettore — non cambia
  /// mai da sola la visibilità di una sessione già pubblicata.
  ///
  /// Fallback: [kDefaultVisibility]. Non è `'private'` (il default di colonna
  /// di `Sessions.visibility` in db.dart): quello descrive una sessione non
  /// ancora pubblicata, non una scelta dell'utente. Con `'private'` qui,
  /// Profilo e export dichiaravano un default più restrittivo di quello che
  /// il selettore di publish applicava davvero (A23, fix round 1) — una
  /// contraddizione sulla privacy, e nella direzione peggiore.
  String get defaultVisibility =>
      _prefs.getString(_kDefaultVisibility) ?? kDefaultVisibility;
  Future<void> setDefaultVisibility(String value) =>
      _prefs.setString(_kDefaultVisibility, value);

  /// `'metric'` (default) o `'imperial'` — Profile → Settings → Units.
  String get units => _prefs.getString(_kUnits) ?? 'metric';
  Future<void> setUnits(String value) => _prefs.setString(_kUnits, value);

  /// Override lingua esplicito (`'it'`/`'en'`); `null` = segue il sistema.
  String? get locale => _prefs.getString(_kLocale);
  Future<void> setLocale(String? value) =>
      value == null ? _prefs.remove(_kLocale) : _prefs.setString(_kLocale, value);

  /// Nome visualizzato scelto in onboarding/profilo, usato dalla community
  /// (feed, leaderboard) una volta pubblicata la prima sessione. `null`
  /// finché l'utente non lo imposta.
  String? get displayName => _prefs.getString(_kDisplayName);
  Future<void> setDisplayName(String value) =>
      _prefs.setString(_kDisplayName, value);

  /// Utente Supabase per cui le prefs di onboarding sono già state spinte
  /// su `profiles` (N146): un secondo account sullo stesso device non le
  /// eredita. `null` finché nessun login ha ancora consumato le prefs.
  /// [clearOnboardingOwner] è il rovescio, consumato dal signOut (E4).
  String? get onboardingOwnerUid => _prefs.getString(_kOnboardingOwner);
  Future<void> setOnboardingOwnerUid(String uid) =>
      _prefs.setString(_kOnboardingOwner, uid);
  Future<void> clearOnboardingOwner() => _prefs.remove(_kOnboardingOwner);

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
}

/// Iniettato da `main()` con l'istanza `SharedPreferences` già caricata
/// (`await SharedPreferences.getInstance()` avviene prima di `runApp`, così
/// il redirect iniziale del router può leggerla in modo sincrono).
final preferencesProvider = Provider<KitePreferences>((ref) {
  throw UnimplementedError('preferencesProvider non è stato sovrascritto');
});

/// Formatter unità corrente — si ricostruisce con `preferencesProvider`
/// (che le righe settings invalidano dopo `setUnits`).
final unitsProvider = Provider<UnitFormat>(
  (ref) => UnitFormat(UnitSystem.fromPref(ref.watch(preferencesProvider).units)),
);

/// Orologio iniettabile (N12): ogni schermata/provider che ragiona su "adesso"
/// (History periodi, Home header, thirtyDayStatsProvider, Gear sessions/
/// month) legge `ref.watch(clockProvider)()` invece di `DateTime.now()`,
/// così i test fissano la data (bordi di mese, cambio anno) con un override.
final clockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// Lingua effettiva dell'app (E7.1): `null` lascia decidere a
/// `MaterialApp.localeListResolutionCallback` sulla base della lingua di
/// sistema; `Locale('it')`/`Locale('en')` sono gli override espliciti scelti
/// dalla riga "Lingua" del profilo. Persistito in [KitePreferences.locale].
final localeProvider = NotifierProvider<LocaleNotifier, Locale?>(
  LocaleNotifier.new,
);

class LocaleNotifier extends Notifier<Locale?> {
  @override
  Locale? build() {
    final String? code = ref.watch(preferencesProvider).locale;
    return code == null ? null : Locale(code);
  }

  Future<void> set(Locale? locale) async {
    await ref.read(preferencesProvider).setLocale(locale?.languageCode);
    state = locale;
  }
}
