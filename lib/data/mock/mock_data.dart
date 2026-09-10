// MOCK fase 2/3 — dati finti, nessun backend
//
// Modelli tipizzati + istanze campione per tutte le feature fase 2/3
// (meteo/forecast, community feed, leaderboard, spot directory, billing —
// il Coach non è più qui: dalla E10.4 legge la Edge Function vera) —
// ui-spec §3 le classifica MOCK: nessun codice reale esiste in
// `lib/` per queste feature, solo dati locali fissi con i VALORI CAMPIONE
// ESATTI riportati nella spec. Dove la spec non fornisce un valore esatto
// (es. le 12 barre orarie del forecast, i nomi degli autori dei commenti)
// il valore è plausibile ma non "campione" — segnalato inline.
//
// Nessuna chiamata di rete da questo file o da `mock_providers.dart`.
library;

import '../../domain/community_models.dart';
import '../../domain/sport.dart';

// `FeedPost`/`Comment` (community feed models, ui-spec §3 5.1/5.2, T10) and
// `WindNow`/`HourlyForecast`/`SpotInfo`/`LeaderboardEntry` (weather/spot/
// leaderboard models, ui-spec §3 1.3/2.1/6.1/7.1, T11) moved to
// `domain/community_models.dart` so the real Supabase-backed
// feed/weather/leaderboard/spot code can share them — re-exported here so
// every existing mock call site (`mock_providers.dart`, this file's own
// sample instances below, every S1/S2/S7/S8 screen that hasn't migrated to
// real data) keeps working unchanged.
export '../../domain/community_models.dart'
    show Comment, FeedPost, HourlyForecast, LeaderboardEntry, SpotInfo, WindNow;

// ── 2.1 Home / 7.1 Spot — meteo live ───────────────────────────────────────

/// Home 2.1: `22 KT`, `GUST 27 · SSE`.
const WindNow mockHomeWindNow = WindNow(
  speedKt: 22,
  gustKt: 27,
  dirLabel: 'SSE',
);

/// Spot 7.1: `22 KT`, `GUST 27 · SSE 152° · 28°C · 1.2 M TIDE`.
const WindNow mockSpotWindNow = WindNow(
  speedKt: 22,
  gustKt: 27,
  dirLabel: 'SSE',
  dirDeg: 152,
  tempC: 28,
  tideM: 1.2,
);

/// 12 barre orarie coerenti con la pillola "BEST 15:00–18:00 · 20–26 KT"
/// (ui-spec 2.1/7.1): i valori dentro la finestra 15–18 sono nel range
/// 20–26 dato dalla spec, il resto è un profilo plausibile (la spec non dà
/// cifra per cifra le altre 8 barre — non è un "valore campione").
const List<HourlyForecast> mockHourlyForecast = [
  HourlyForecast(hourLabel: '08:00', windKt: 12, isBestWindow: false),
  HourlyForecast(hourLabel: '09:00', windKt: 13, isBestWindow: false),
  HourlyForecast(hourLabel: '10:00', windKt: 15, isBestWindow: false),
  HourlyForecast(hourLabel: '11:00', windKt: 16, isBestWindow: false),
  HourlyForecast(hourLabel: '12:00', windKt: 17, isBestWindow: false),
  HourlyForecast(hourLabel: '13:00', windKt: 18, isBestWindow: false),
  HourlyForecast(hourLabel: '14:00', windKt: 19, isBestWindow: false),
  HourlyForecast(hourLabel: '15:00', windKt: 20, isBestWindow: true),
  HourlyForecast(hourLabel: '16:00', windKt: 24, isBestWindow: true),
  HourlyForecast(hourLabel: '17:00', windKt: 26, isBestWindow: true),
  HourlyForecast(hourLabel: '18:00', windKt: 22, isBestWindow: true),
  HourlyForecast(hourLabel: '19:00', windKt: 16, isBestWindow: false),
];

/// Spot 7.1 TUE day-tab — additive: only TODAY existed before S8. No exact
/// sample values given for TUE in the spec (only TODAY's 15–18h/20–26kt
/// window is exact), so this is a plausible, clearly-distinct profile (best
/// window shifted to midday) purely so the day-tab switch visibly swaps the
/// bar data — not a "valore campione".
const List<HourlyForecast> mockHourlyForecastTue = [
  HourlyForecast(hourLabel: '08:00', windKt: 10, isBestWindow: false),
  HourlyForecast(hourLabel: '09:00', windKt: 12, isBestWindow: false),
  HourlyForecast(hourLabel: '10:00', windKt: 14, isBestWindow: false),
  HourlyForecast(hourLabel: '11:00', windKt: 17, isBestWindow: false),
  HourlyForecast(hourLabel: '12:00', windKt: 21, isBestWindow: true),
  HourlyForecast(hourLabel: '13:00', windKt: 24, isBestWindow: true),
  HourlyForecast(hourLabel: '14:00', windKt: 23, isBestWindow: true),
  HourlyForecast(hourLabel: '15:00', windKt: 19, isBestWindow: false),
  HourlyForecast(hourLabel: '16:00', windKt: 16, isBestWindow: false),
  HourlyForecast(hourLabel: '17:00', windKt: 14, isBestWindow: false),
  HourlyForecast(hourLabel: '18:00', windKt: 12, isBestWindow: false),
  HourlyForecast(hourLabel: '19:00', windKt: 10, isBestWindow: false),
];

/// Spot 7.1 WED day-tab — additive, same rationale as
/// [mockHourlyForecastTue]: a lighter, distinct profile (no strong best
/// window) so switching tabs is visibly different from both TODAY and TUE.
const List<HourlyForecast> mockHourlyForecastWed = [
  HourlyForecast(hourLabel: '08:00', windKt: 8, isBestWindow: false),
  HourlyForecast(hourLabel: '09:00', windKt: 9, isBestWindow: false),
  HourlyForecast(hourLabel: '10:00', windKt: 10, isBestWindow: false),
  HourlyForecast(hourLabel: '11:00', windKt: 12, isBestWindow: false),
  HourlyForecast(hourLabel: '12:00', windKt: 13, isBestWindow: false),
  HourlyForecast(hourLabel: '13:00', windKt: 14, isBestWindow: false),
  HourlyForecast(hourLabel: '14:00', windKt: 15, isBestWindow: true),
  HourlyForecast(hourLabel: '15:00', windKt: 16, isBestWindow: true),
  HourlyForecast(hourLabel: '16:00', windKt: 14, isBestWindow: false),
  HourlyForecast(hourLabel: '17:00', windKt: 12, isBestWindow: false),
  HourlyForecast(hourLabel: '18:00', windKt: 10, isBestWindow: false),
  HourlyForecast(hourLabel: '19:00', windKt: 9, isBestWindow: false),
];

/// Pillola verbale sotto il forecast bar — ui-spec §2 "Forecast bar" +
/// 2.1/7.1. Testo esatto.
const String mockBestWindowLabel = 'BEST 15:00–18:00 · 20–26 KT';

/// Solo Spot 7.1: label + grado A+ del "BEST TIME TO GO" callout.
const String mockSpotBestWindowLabel = '15:00–18:00 · 20–26 KT · SSE STEADY';
const String mockSpotBestWindowGrade = 'A+';

// ── 1.3 Onboarding / 2.1 Home / 7.1 Spot — spot directory ──────────────────

/// Onboarding 1.3 sample rows, esatti: Lo Stagnone (pre-selezionato,
/// amber-highlighted) · Marsala IT · 4.2 KM · 840 RIDERS · 22 KT NOW.
final SpotInfo mockSpotLoStagnone = SpotInfo(
  id: 'lo-stagnone',
  name: 'Lo Stagnone',
  cityRegion: 'Marsala, IT',
  distanceKm: 4.2,
  riderCount: 840,
  liveWindKt: 22,
  isHomeSpot: true,
  isSaved: true,
  flatDescriptor: 'FLAT',
  bestDir: 'SSE BEST',
  now: mockSpotWindNow,
  forecast: mockHourlyForecast,
  bestWindowLabel: mockSpotBestWindowLabel,
  bestWindowGrade: mockSpotBestWindowGrade,
  groupName: 'Stagnone Riders',
  memberCount: 840,
  onWaterCount: 11,
  forecastFootnote:
      'Forecast: ICON-EU + local station, refreshed hourly. Reported wind '
      'is the median of live sessions.',
  forecastTue: mockHourlyForecastTue,
  forecastWed: mockHourlyForecastWed,
  todaySessions: mockSpotTodaySessions,
);

/// Onboarding 1.3: Punta San Teodoro · 6.8 KM · 310 RIDERS · 19 KT.
const SpotInfo mockSpotPuntaSanTeodoro = SpotInfo(
  id: 'punta-san-teodoro',
  name: 'Punta San Teodoro',
  cityRegion: 'Olbia, IT',
  distanceKm: 6.8,
  riderCount: 310,
  liveWindKt: 19,
);

/// Onboarding 1.3: Torre Sibiliana · 11 KM · 96 RIDERS · 8 KT (muted, low
/// wind).
const SpotInfo mockSpotTorreSibiliana = SpotInfo(
  id: 'torre-sibiliana',
  name: 'Torre Sibiliana',
  cityRegion: 'Sicilia, IT',
  distanceKm: 11,
  riderCount: 96,
  liveWindKt: 8,
);

final List<SpotInfo> mockNearbySpots = [
  mockSpotLoStagnone,
  mockSpotPuntaSanTeodoro,
  mockSpotTorreSibiliana,
];

/// Lookup by id — usato da `spotInfoProvider(id)` (route `/spot/:id`).
final Map<String, SpotInfo> mockSpotsById = {
  for (final spot in mockNearbySpots) spot.id: spot,
};

// ── 5.1/5.2 Community feed ─────────────────────────────────────────────────
//
// `FeedPost`/`Comment` themselves now live in `domain/community_models.dart`
// (T10) — re-exported above. Only the mock sample instances stay here.

/// Feed 5.1 card 1, valori esatti: WING · 2H AGO ·
/// `7.90 M MAX / 31:02 FOIL / 24.8 KT TOP / 44 PUMP/MIN` ·
/// caption IT · `△42 / ◻7 / ⤴`.
final FeedPost mockFeedPostMarco = FeedPost(
  id: 'feed-marco-1',
  authorId: 'mock-user-marco',
  authorName: 'Marco Fadda',
  sport: Sport.wing,
  spotName: 'Lo Stagnone',
  startedAt: DateTime.utc(2026, 8, 2, 8),
  isSpotRecord: false,
  heightM: 7.90,
  foilTimeS: 1862, // 31:02
  topSpeedKt: 24.8,
  pumpPerMin: 44,
  captionIt: 'Finalmente il gybe in toeside senza cadere...',
  sendItCount: 42,
  commentCount: 7,
);

/// Feed 5.1 card 2 / Post detail 5.2, valori esatti: KITE · 5H AGO ·
/// `13.2 M · SPOT RECORD` · airtime `4.11 S` · dettaglio `31 JUMPS`,
/// `34.2 KT TOP`, `2H04 RIDING` · `▲168 / ◻34 / ⤴`.
final FeedPost mockFeedPostSofia = FeedPost(
  id: 'feed-sofia-1',
  authorId: 'mock-user-sofia',
  authorName: 'Sofia Marino',
  sport: Sport.kite,
  spotName: 'Lo Stagnone',
  startedAt: DateTime.utc(2026, 8, 2, 5),
  isSpotRecord: true,
  heightM: 13.2,
  airtimeS: 4.11,
  jumpsCount: 31,
  topSpeedKt: 34.2,
  durationS: 7440, // 2H04
  sendItCount: 168,
  commentCount: 34,
);

final List<FeedPost> mockFeedPosts = [mockFeedPostMarco, mockFeedPostSofia];

/// Spot 7.1 "TODAY AT THIS SPOT" row 2 — Giulia Rossi, WING · 22:40 FOIL ·
/// 5.60 M, ui-spec's exact sample values for that row. Not part of
/// [mockFeedPosts] (a separate, Feed-screen-only sample set) so this rider
/// doesn't also show up in 5.1/5.2. `startedAt`/`sendItCount`/
/// `commentCount` aren't shown by the mini session row so are left at
/// placeholder/zero values rather than fabricated ones.
final FeedPost mockSpotSessionGiulia = FeedPost(
  id: 'spot-session-giulia',
  authorId: 'mock-user-giulia',
  authorName: 'Giulia Rossi',
  sport: Sport.wing,
  spotName: 'Lo Stagnone',
  startedAt: DateTime.utc(2026, 8, 2, 9),
  isSpotRecord: false,
  heightM: 5.60,
  foilTimeS: 1360, // 22:40
  sendItCount: 0,
  commentCount: 0,
);

/// Spot 7.1 "TODAY AT THIS SPOT" list, exact per ui-spec: row 1 reuses
/// [mockFeedPostMarco] verbatim (`WING · 31:02 FOIL`, `7.90` — identical
/// fields, no need to duplicate the sample), row 2 is
/// [mockSpotSessionGiulia].
final List<FeedPost> mockSpotTodaySessions = [
  mockFeedPostMarco,
  mockSpotSessionGiulia,
];

/// Feed 5.1 live-presence strip: "11 riders on the water at Lo Stagnone
/// now" — record al posto di una classe dedicata (due soli campi, nessuno
/// screen-agent ne ha bisogno altrove).
const ({int riderCount, String spotName}) mockFeedPresence = (
  riderCount: 11,
  spotName: 'Lo Stagnone',
);

/// Post detail 5.2 — 3 commenti campione (IT/EN misti, testo esatto dalla
/// spec; autori/timestamp non specificati lì, quindi plausibili non
/// campione). Il secondo è la risposta dell'autrice del post (Sofia,
/// `isAuthor: true`), coerente col fatto che risponde alla domanda sul kite
/// del primo commento.
final List<Comment> mockPostComments = [
  Comment(
    id: 'comment-1',
    authorId: 'mock-user-luca',
    authorName: 'Luca Ferrari',
    isAuthor: false,
    createdAt: DateTime.utc(2026, 8, 2, 6),
    bodyText: 'Mostruoso. Che kite avevi su?',
  ),
  Comment(
    id: 'comment-2',
    authorId: 'mock-user-sofia',
    authorName: 'Sofia Marino',
    isAuthor: true,
    createdAt: DateTime.utc(2026, 8, 2, 7),
    bodyText: '9 m North Reach, con 24 nodi era al limite 🙂',
  ),
  Comment(
    id: 'comment-3',
    authorId: 'mock-user-kim',
    authorName: 'Kim Larsen',
    isAuthor: false,
    createdAt: DateTime.utc(2026, 8, 2, 8),
    bodyText: 'That landing grade though. Textbook.',
  ),
];

// ── 6.1 Leaderboard ─────────────────────────────────────────────────────────

/// Leaderboard 6.1, valori esatti (spot Lo Stagnone, metrica HEIGHT, ranghi
/// 1-3 + 12-14): #1 Andrea Bianco KITE 12 jumps 14.80 · #2 Sofia Marino KITE
/// 31 jumps 13.20 · #3 Kim Larsen KITE 8 jumps 12.95 · #12 Giulia Rossi WING
/// 6 jumps 9.10 · #13 Marco Fadda WING 9 jumps 8.85 · You #14 8.42.
const List<LeaderboardEntry> mockLeaderboardEntries = [
  LeaderboardEntry(
    rank: 1,
    name: 'Andrea Bianco',
    sport: Sport.kite,
    jumpsCount: 12,
    valueM: 14.80,
  ),
  LeaderboardEntry(
    rank: 2,
    name: 'Sofia Marino',
    sport: Sport.kite,
    jumpsCount: 31,
    valueM: 13.20,
  ),
  LeaderboardEntry(
    rank: 3,
    name: 'Kim Larsen',
    sport: Sport.kite,
    jumpsCount: 8,
    valueM: 12.95,
  ),
  LeaderboardEntry(
    rank: 12,
    name: 'Giulia Rossi',
    sport: Sport.wing,
    jumpsCount: 6,
    valueM: 9.10,
  ),
  LeaderboardEntry(
    rank: 13,
    name: 'Marco Fadda',
    sport: Sport.wing,
    jumpsCount: 9,
    valueM: 8.85,
  ),
  LeaderboardEntry(
    rank: 14,
    name: 'You',
    sport: Sport.wing,
    jumpsCount: 3,
    valueM: 8.42,
    isYou: true,
    weekDeltaLabel: '▲3 THIS WEEK · 0.4 M FROM #13',
  ),
];

/// Leaderboard 6.1 dashed footnote — testo esatto.
const String mockLeaderboardFootnote =
    'Watch-measured only. Sensor-assisted entries are listed separately — '
    "we don't mix tolerances.";

// ── 10.1 Profile / 11.1 Paywall — subscription ─────────────────────────────

/// Stato abbonamento — Profile 10.1 card + Paywall 11.1 pricing.
class SubscriptionStatus {
  const SubscriptionStatus({
    required this.isActive,
    required this.planLabel,
    required this.renewsOnLabel,
    required this.priceLabel,
  });

  final bool isActive;

  /// `Kite Pro`.
  final String planLabel;

  /// `RENEWS 12 SEP` — vuoto finché non esiste un vero rinnovo (E10).
  final String renewsOnLabel;

  /// `39€/YR` — vuoto finché non esiste un vero prezzo pagato (E10).
  final String priceLabel;
}

/// Profile 10.1 — MOCK dietro banner ANTEPRIMA finché E10 non collega
/// StoreKit: nessun abbonamento esiste, quindi inattivo e senza rinnovo/
/// prezzo (data honesty: mai una data o una cifra inventate).
const SubscriptionStatus mockSubscriptionStatus = SubscriptionStatus(
  isActive: false,
  planLabel: 'Kite Pro',
  renewsOnLabel: '',
  priceLabel: '',
);

/// Un beneficio Pro nella griglia 2×2 del Paywall 11.1.
class PaywallBenefit {
  const PaywallBenefit({required this.title, required this.body});

  final String title;
  final String body;
}

/// Paywall 11.1 griglia 2×2 — allineata a spec §9: AI coach, trend
/// avanzati, spot intelligence, export GPX.
const List<PaywallBenefit> mockPaywallBenefits = [
  PaywallBenefit(
    title: 'AI Coach',
    body: 'Patterns and progression pulled from your own sessions.',
  ),
  PaywallBenefit(
    title: 'Deep trends',
    body: 'Season-long charts beyond the free 30-day window.',
  ),
  PaywallBenefit(
    title: 'Spot intelligence',
    body: 'Best periods at your spots, from your history and the community.',
  ),
  PaywallBenefit(
    title: 'GPX export',
    body: 'Take any track with you, in the format every tool reads.',
  ),
];

/// Paywall 11.1 pricing card — listino deciso dal founder (BRIEF):
/// 4,99 €/mese, 34,99 €/anno (−42% rispetto a 12 mensilità). Nessun
/// `trialDays`: non esiste alcuna introductory offer configurata.
class PaywallPricing {
  const PaywallPricing({
    required this.monthlyPriceEur,
    required this.yearlyPriceEur,
    required this.yearlyDiscountPct,
  });

  final double monthlyPriceEur;
  final double yearlyPriceEur;
  final int yearlyDiscountPct;
}

const PaywallPricing mockPaywallPricing = PaywallPricing(
  monthlyPriceEur: 4.99,
  yearlyPriceEur: 34.99,
  yearlyDiscountPct: 42,
);

/// Paywall 11.1 free-tier banner. GPX export NON è qui: spec §3/§9 lo
/// pone nel premium.
const List<String> mockPaywallFreeFeatures = [
  'Jumps',
  'Height',
  'Airtime',
  'Foil time',
  'Speed',
  'Full history',
];
