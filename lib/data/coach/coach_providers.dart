/// Gate e provider di schermata del Coach (E10.4). La logica di rete sta in
/// `coach_repository.dart` (E10.3), qui vive solo la decisione "che cosa può
/// vedere questo utente adesso" — pura e testabile senza widget — più i
/// provider che le schermate 8.1/8.2 consumano.
///
/// Nessun dato inventato: il conteggio sessioni viene da
/// `sessionsStreamProvider`, il livello/sport dalle preferenze reali, gli
/// insight dalla Edge Function. Se manca un ingrediente si mostra lo stato
/// corrispondente, mai un contenuto di esempio.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/coach_models.dart';
import '../../domain/sport.dart';
import '../iap/iap_providers.dart';
import '../providers.dart';
import '../remote/supabase_providers.dart';
import '../session_providers.dart';
import 'coach_repository.dart';

/// Ordine di valutazione: il primo gate che blocca vince. È l'ordine in cui
/// l'utente può *agire*: senza rete non serve parlare di abbonamento, senza
/// login non esiste un entitlement da leggere, e così via.
enum CoachGate { offline, signedOut, notPremium, noConsent, notEnoughSessions, ready }

CoachGate coachGateFor({
  required bool online,
  required bool signedIn,
  required bool premium,
  required bool consent,
  required int recentSessionCount,
}) {
  if (!online) return CoachGate.offline;
  if (!signedIn) return CoachGate.signedOut;
  if (!premium) return CoachGate.notPremium;
  if (!consent) return CoachGate.noConsent;
  if (recentSessionCount < kCoachMinSessions) return CoachGate.notEnoughSessions;
  return CoachGate.ready;
}

/// Finestra di analisi: le sessioni degli ultimi [days] giorni, nell'ordine
/// (decrescente) in cui arrivano dal DAO.
List<SessionListItem> coachRecentSessions(
  List<SessionListItem> all, {
  required DateTime now,
  int days = 30,
}) {
  final DateTime cutoff = now.subtract(Duration(days: days));
  return all.where((SessionListItem s) => !s.startedAt.isBefore(cutoff)).toList();
}

/// `'both'` non è uno sport per il prompt (il DB accetta solo `kite`/`wing`):
/// si usa lo sport della sessione più recente, e in assenza di sessioni il
/// default dichiarato dall'onboarding 1.1 (wing).
Sport coachSportFor(String? sportPref, List<SessionListItem> recent) {
  switch (sportPref) {
    case 'kite':
      return Sport.kite;
    case 'wing':
      return Sport.wing;
    default:
      if (recent.isEmpty) return Sport.wing;
      SessionListItem latest = recent.first;
      for (final SessionListItem s in recent) {
        if (s.startedAt.isAfter(latest.startedAt)) latest = s;
      }
      return latest.sport;
  }
}

/// Solo i tre valori ammessi da `profiles.level` (core.sql:9); qualunque
/// altra cosa (pref legacy, valore corrotto) vale `intermediate`.
String coachLevelFor(String? levelPref) {
  const Set<String> allowed = {'learning', 'intermediate', 'advanced'};
  return allowed.contains(levelPref) ? levelPref! : 'intermediate';
}

final Provider<List<SessionListItem>> coachRecentSessionsProvider =
    Provider<List<SessionListItem>>((ref) {
      final List<SessionListItem> all =
          ref.watch(sessionsStreamProvider).valueOrNull ?? const [];
      // N12: "adesso" passa sempre da `clockProvider`, mai da `DateTime.now()`
      // diretto, così un test può fissare la finestra dei 30 giorni.
      return coachRecentSessions(all, now: ref.watch(clockProvider)());
    });

final Provider<int> coachSessionCountProvider = Provider<int>(
  (ref) => ref.watch(coachRecentSessionsProvider).length,
);

final Provider<CoachGate> coachGateProvider = Provider<CoachGate>((ref) {
  return coachGateFor(
    online: ref.watch(coachRepositoryProvider) != null,
    signedIn: ref.watch(authUserProvider).valueOrNull != null,
    premium: ref.watch(premiumEntitlementProvider).valueOrNull ?? false,
    consent: ref.watch(coachConsentProvider).valueOrNull ?? false,
    recentSessionCount: ref.watch(coachSessionCountProvider),
  );
});

/// Insight del periodo. `autoDispose`: uscendo dalla tab si libera, e il
/// rientro rilegge (la cache vera vive lato server, `coach_insights`, quindi
/// un secondo giro non consuma quota — E10.1/E10.2).
final AutoDisposeFutureProvider<CoachResult> coachInsightsProvider =
    FutureProvider.autoDispose<CoachResult>((ref) async {
      final CoachRepository? repo = ref.watch(coachRepositoryProvider);
      if (repo == null) throw const CoachUnavailableException();
      final List<SessionListItem> sessions = ref.watch(coachRecentSessionsProvider);
      final KitePreferences prefs = ref.watch(preferencesProvider);
      return repo.insights(
        sessions: sessions,
        sport: coachSportFor(prefs.sport, sessions),
        level: coachLevelFor(prefs.level),
      );
    });

/// Una domanda della chat 8.2. Rilancia le eccezioni di
/// `coach_repository.dart`: la schermata le traduce in copy leggibile.
Future<CoachInsight> coachAnswerAction(WidgetRef ref, String question) {
  final CoachRepository? repo = ref.read(coachRepositoryProvider);
  if (repo == null) throw const CoachUnavailableException();
  final List<SessionListItem> sessions = ref.read(coachRecentSessionsProvider);
  final KitePreferences prefs = ref.read(preferencesProvider);
  return repo.answer(
    question: question,
    sessions: sessions,
    sport: coachSportFor(prefs.sport, sessions),
    level: coachLevelFor(prefs.level),
  );
}
