// MOCK fase 2/3 — dati finti, nessun backend
//
// Modelli tipizzati + istanze campione per tutte le feature fase 2/3
// (meteo/forecast, community feed, leaderboard, AI Coach, spot directory,
// billing) — ui-spec §3 le classifica MOCK: nessun codice reale esiste in
// `lib/` per queste feature, solo dati locali fissi con i VALORI CAMPIONE
// ESATTI riportati nella spec. Dove la spec non fornisce un valore esatto
// (es. le 12 barre orarie del forecast, i nomi degli autori dei commenti)
// il valore è plausibile ma non "campione" — segnalato inline.
//
// Nessuna chiamata di rete da questo file o da `mock_providers.dart`.
library;

import '../../domain/sport.dart';

// ── 2.1 Home / 7.1 Spot — meteo live ───────────────────────────────────────

/// Condizioni vento "adesso" — Home hero (2.1) e Spot hero (7.1).
class WindNow {
  const WindNow({
    required this.speedKt,
    required this.gustKt,
    required this.dirLabel,
    this.dirDeg,
    this.tempC,
    this.tideM,
  });

  final int speedKt;
  final int gustKt;
  final String dirLabel;

  /// `null` per Home (la spec non dà i gradi lì, solo la sigla `SSE`).
  final int? dirDeg;

  /// Solo Spot 7.1 (`28°C`).
  final int? tempC;

  /// Solo Spot 7.1 (`1.2 M TIDE`).
  final double? tideM;
}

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

/// Un'ora della barra forecast (Home strip + Spot 7.1 TODAY/TUE/WED).
class HourlyForecast {
  const HourlyForecast({
    required this.hourLabel,
    required this.windKt,
    required this.isBestWindow,
  });

  final String hourLabel;
  final int windKt;
  final bool isBestWindow;
}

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

/// Uno spot nella directory mock (onboarding "nearby", Home secondary tiles,
/// pagina Spot 7.1 completa). Campi non pertinenti a un dato contesto
/// restano `null` piuttosto che inventare un valore.
class SpotInfo {
  const SpotInfo({
    required this.id,
    required this.name,
    required this.cityRegion,
    this.distanceKm,
    this.riderCount,
    this.liveWindKt,
    this.isHomeSpot = false,
    this.isSaved = false,
    this.flatDescriptor,
    this.bestDir,
    this.now,
    this.forecast = const [],
    this.bestWindowLabel,
    this.bestWindowGrade,
    this.groupName,
    this.memberCount,
    this.onWaterCount,
    this.forecastFootnote,
    this.forecastTue = const [],
    this.forecastWed = const [],
    this.todaySessions = const [],
  });

  final String id;
  final String name;

  /// `'Marsala, IT'` — onboarding 1.3 / spot 7.1 caption.
  final String cityRegion;

  /// Onboarding 1.3 nearby-spot list (`4.2 KM`).
  final double? distanceKm;

  /// Onboarding 1.3 (`840 RIDERS`) — riusato come `memberCount` su Spot 7.1.
  final int? riderCount;

  /// Onboarding 1.3 / Home secondary tiles (`22 KT NOW`).
  final int? liveWindKt;
  final bool isHomeSpot;

  /// Spot 7.1 `★ SAVED` badge.
  final bool isSaved;

  /// Spot 7.1 caption (`FLAT`).
  final String? flatDescriptor;

  /// Spot 7.1 caption (`SSE BEST`).
  final String? bestDir;
  final WindNow? now;
  final List<HourlyForecast> forecast;
  final String? bestWindowLabel;
  final String? bestWindowGrade;

  /// Spot 7.1 local group (`Stagnone Riders`).
  final String? groupName;
  final int? memberCount;
  final int? onWaterCount;
  final String? forecastFootnote;

  /// Spot 7.1 TUE/WED day-tabs — additive fields (only [forecast]/TODAY
  /// existed before S8's day-tab switcher). See
  /// [mockHourlyForecastTue]/[mockHourlyForecastWed]'s doc comments.
  final List<HourlyForecast> forecastTue;
  final List<HourlyForecast> forecastWed;

  /// Spot 7.1 "TODAY AT THIS SPOT" mini session list — reuses [FeedPost]'s
  /// shape (rider, sport, foil time, height) rather than a new class, since
  /// it already carries every field that list needs. See
  /// [mockSpotTodaySessions]'s doc comment.
  final List<FeedPost> todaySessions;
}

/// Onboarding 1.3 sample rows, esatti: Lo Stagnone (pre-selezionato,
/// amber-highlighted) · Marsala IT · 4.2 KM · 840 RIDERS · 22 KT NOW.
const SpotInfo mockSpotLoStagnone = SpotInfo(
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

const List<SpotInfo> mockNearbySpots = [
  mockSpotLoStagnone,
  mockSpotPuntaSanTeodoro,
  mockSpotTorreSibiliana,
];

/// Lookup by id — usato da `spotInfoProvider(id)` (route `/spot/:id`).
final Map<String, SpotInfo> mockSpotsById = {
  for (final spot in mockNearbySpots) spot.id: spot,
};

// ── 5.1/5.2 Community feed ─────────────────────────────────────────────────

/// Un post del feed — copre sia la card lista (5.1) sia i campi aggiuntivi
/// mostrati solo in dettaglio (5.2). I campi non forniti da un post
/// restano `null` (es. Marco non ha uno `jumpsCount` di dettaglio, Sofia
/// non ha un `pumpPerMin` di card).
class FeedPost {
  const FeedPost({
    required this.id,
    required this.authorName,
    required this.sport,
    required this.spotName,
    required this.timeAgoLabel,
    required this.isSpotRecord,
    required this.sendItCount,
    required this.commentCount,
    this.heightM,
    this.airtimeS,
    this.foilTimeS,
    this.topSpeedKt,
    this.pumpPerMin,
    this.jumpsCount,
    this.ridingTimeLabel,
    this.captionIt,
  });

  final String id;
  final String authorName;
  final Sport sport;
  final String spotName;
  final String timeAgoLabel;

  /// Sofia's card (5.1) usa la variante "hero jump card" invece della
  /// griglia 4-metriche di Marco.
  final bool isSpotRecord;

  final double? heightM;
  final double? airtimeS;
  final int? foilTimeS;
  final double? topSpeedKt;
  final int? pumpPerMin;
  final int? jumpsCount;
  final String? ridingTimeLabel;
  final String? captionIt;
  final int sendItCount;
  final int commentCount;

  /// `31:02` da `foilTimeS` — mm:ss, nessuna schermata deve reimplementare
  /// la formattazione.
  String? get foilTimeLabel {
    final int? seconds = foilTimeS;
    if (seconds == null) return null;
    final int m = seconds ~/ 60;
    final int s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

/// Feed 5.1 card 1, valori esatti: WING · 2H AGO ·
/// `7.90 M MAX / 31:02 FOIL / 24.8 KT TOP / 44 PUMP/MIN` ·
/// caption IT · `△42 / ◻7 / ⤴`.
const FeedPost mockFeedPostMarco = FeedPost(
  id: 'feed-marco-1',
  authorName: 'Marco Fadda',
  sport: Sport.wing,
  spotName: 'Lo Stagnone',
  timeAgoLabel: '2H AGO',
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
const FeedPost mockFeedPostSofia = FeedPost(
  id: 'feed-sofia-1',
  authorName: 'Sofia Marino',
  sport: Sport.kite,
  spotName: 'Lo Stagnone',
  timeAgoLabel: '5H AGO',
  isSpotRecord: true,
  heightM: 13.2,
  airtimeS: 4.11,
  jumpsCount: 31,
  topSpeedKt: 34.2,
  ridingTimeLabel: '2H04',
  sendItCount: 168,
  commentCount: 34,
);

const List<FeedPost> mockFeedPosts = [mockFeedPostMarco, mockFeedPostSofia];

/// Spot 7.1 "TODAY AT THIS SPOT" row 2 — Giulia Rossi, WING · 22:40 FOIL ·
/// 5.60 M, ui-spec's exact sample values for that row. Not part of
/// [mockFeedPosts] (a separate, Feed-screen-only sample set) so this rider
/// doesn't also show up in 5.1/5.2. `timeAgoLabel`/`sendItCount`/
/// `commentCount` aren't shown by the mini session row so are left at
/// placeholder/zero values rather than fabricated ones.
const FeedPost mockSpotSessionGiulia = FeedPost(
  id: 'spot-session-giulia',
  authorName: 'Giulia Rossi',
  sport: Sport.wing,
  spotName: 'Lo Stagnone',
  timeAgoLabel: '',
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
const List<FeedPost> mockSpotTodaySessions = [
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

/// Un commento sotto un post (5.2).
class Comment {
  const Comment({
    required this.id,
    required this.authorName,
    required this.isAuthor,
    required this.timeAgoLabel,
    required this.bodyText,
  });

  final String id;
  final String authorName;

  /// Badge `AUTHOR` — il commento è dell'autore del post.
  final bool isAuthor;
  final String timeAgoLabel;
  final String bodyText;
}

/// Post detail 5.2 — 3 commenti campione (IT/EN misti, testo esatto dalla
/// spec; autori/timestamp non specificati lì, quindi plausibili non
/// campione). Il secondo è la risposta dell'autrice del post (Sofia,
/// `isAuthor: true`), coerente col fatto che risponde alla domanda sul kite
/// del primo commento.
const List<Comment> mockPostComments = [
  Comment(
    id: 'comment-1',
    authorName: 'Luca Ferrari',
    isAuthor: false,
    timeAgoLabel: '4H AGO',
    bodyText: 'Mostruoso. Che kite avevi su?',
  ),
  Comment(
    id: 'comment-2',
    authorName: 'Sofia Marino',
    isAuthor: true,
    timeAgoLabel: '3H AGO',
    bodyText: '9 m North Reach, con 24 nodi era al limite 🙂',
  ),
  Comment(
    id: 'comment-3',
    authorName: 'Kim Larsen',
    isAuthor: false,
    timeAgoLabel: '2H AGO',
    bodyText: 'That landing grade though. Textbook.',
  ),
];

// ── 6.1 Leaderboard ─────────────────────────────────────────────────────────

/// Una riga classifica — `isYou` promuove la riga a card separata in cima
/// (ui-spec §2 "Leaderboard row").
class LeaderboardEntry {
  const LeaderboardEntry({
    required this.rank,
    required this.name,
    required this.sport,
    required this.jumpsCount,
    required this.valueM,
    this.isYou = false,
    this.weekDeltaLabel,
  });

  final int rank;
  final String name;
  final Sport sport;
  final int jumpsCount;
  final double valueM;
  final bool isYou;

  /// Solo la riga "You": `▲3 THIS WEEK · 0.4 M FROM #13`.
  final String? weekDeltaLabel;
}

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

// ── 8.1/8.2 Coach ────────────────────────────────────────────────────────────

enum CoachInsightKind { pattern, progression, milestone }

/// Barra di confronto nella "Detected Pattern" card (8.1).
class CoachComparisonBar {
  const CoachComparisonBar({
    required this.label,
    required this.gradeLabel,
    required this.ratio,
    required this.isPositive,
  });

  final String label;
  final String gradeLabel;

  /// 0–1, lunghezza della barra.
  final double ratio;

  /// Verde (heelside) vs rosso (toeside).
  final bool isPositive;
}

/// Un insight Coach — un solo tipo con campi opzionali per-kind (invece di
/// 3 sottoclassi): il set di card è fisso e piccolo (3), e le schermate lo
/// consumano con uno `switch` su [kind] comunque.
class CoachInsight {
  const CoachInsight({
    required this.kind,
    required this.headline,
    required this.body,
    this.comparisonBars = const [],
    this.chartAnnotation,
    this.chartSeries,
    this.currentValue,
    this.targetValue,
    this.progressRatio,
    this.primaryActionLabel,
  });

  final CoachInsightKind kind;
  final String headline;
  final String body;

  /// Solo [CoachInsightKind.pattern]: HEELSIDE vs TOESIDE.
  final List<CoachComparisonBar> comparisonBars;

  /// Solo [CoachInsightKind.progression]: `20 KT PEAK`.
  final String? chartAnnotation;

  /// Solo [CoachInsightKind.progression] — additive (S9: the line-chart
  /// shape wasn't modelled before this screen existed). Normalized 0–1
  /// points reproducing the mockup's 7-point SVG path (`M10,50 L60,44
  /// L110,30 L160,24 L210,26 L260,40 L310,52`, viewBox 330×68) — the peak
  /// (index 3) is where [chartAnnotation] ("20 KT PEAK") anchors. The spec
  /// gives no exact per-point sample values, only the annotation text +
  /// headline, so this matches the mockup's visual shape rather than
  /// fabricating a precise number — not a "valore campione".
  final List<double>? chartSeries;

  /// Solo [CoachInsightKind.milestone]: `8.42` → `9.00`, barra 78%.
  final double? currentValue;
  final double? targetValue;
  final double? progressRatio;

  /// `SEE THE 6 CLIPS` (pattern) — `null` per progression/milestone (solo
  /// `DISMISS`, sempre disponibile, non modellato qui perché non porta dati).
  final String? primaryActionLabel;
}

/// Coach 8.1 "Detected Pattern", testo/valori esatti: "You land 40% harder
/// coming out of toeside gybes"; HEELSIDE A·1.7G 88% (verde) vs TOESIDE
/// C·2.9G 38% (rosso).
const CoachInsight mockCoachInsightPattern = CoachInsight(
  kind: CoachInsightKind.pattern,
  headline: 'You land 40% harder coming out of toeside gybes',
  body:
      'Landing impact is consistently higher exiting toeside gybes than '
      'heelside — worth a look at your back-foot pressure on entry.',
  comparisonBars: [
    CoachComparisonBar(
      label: 'HEELSIDE',
      gradeLabel: 'A · 1.7G',
      ratio: 0.88,
      isPositive: true,
    ),
    CoachComparisonBar(
      label: 'TOESIDE',
      gradeLabel: 'C · 2.9G',
      ratio: 0.38,
      isPositive: false,
    ),
  ],
  primaryActionLabel: 'SEE THE 6 CLIPS',
);

/// Coach 8.1 "Progression · 30 days", esatti: "Foil time up 18%, but only
/// in 18–22 kt", chart annotato `20 KT PEAK`.
const CoachInsight mockCoachInsightProgression = CoachInsight(
  kind: CoachInsightKind.progression,
  headline: 'Foil time up 18%, but only in 18–22 kt',
  body:
      "Outside that window your foil ratio drops back to where it was a "
      "month ago — the gains haven't generalized yet.",
  chartAnnotation: '20 KT PEAK',
  chartSeries: [0.08, 0.30, 0.78, 1.0, 0.92, 0.42, 0.0],
);

/// Coach 8.1 "Next Milestone", esatti: "9 m is two sessions away",
/// `8.42 M NOW → 9.00 M TARGET`, barra 78%.
const CoachInsight mockCoachInsightMilestone = CoachInsight(
  kind: CoachInsightKind.milestone,
  headline: '9 m is two sessions away',
  body: 'At your current progression rate, 9 m is within reach this season.',
  currentValue: 8.42,
  targetValue: 9.00,
  progressRatio: 0.78,
);

const List<CoachInsight> mockCoachInsights = [
  mockCoachInsightPattern,
  mockCoachInsightProgression,
  mockCoachInsightMilestone,
];

/// Coach 8.1 header caption — `N NEW INSIGHTS FROM N SESSIONS` (N non dato
/// esattamente dalla spec; 14 sessioni riusa il valore esatto di 8.2
/// "READING YOUR LAST 14 SESSIONS").
const int mockCoachInsightsSessionCount = 14;

enum CoachMessageRole { user, coach }

/// Un turno della conversazione Coach (8.2).
class CoachMessage {
  const CoachMessage({
    required this.role,
    required this.text,
    this.embeddedChartValues,
    this.postChartText,
  });

  final CoachMessageRole role;
  final String text;

  /// Barre "FOIL TIME PER 15 MIN" nel messaggio Coach — valori in calo,
  /// l'ultima entra in rosso (ui-spec 8.2). La spec non dà le cifre esatte
  /// delle barre, solo l'andamento; profilo plausibile e decrescente.
  final List<double>? embeddedChartValues;

  /// Prosa che segue il grafico incorporato — additiva (S9: prima di questo
  /// screen il modello aveva un solo blocco di testo, ma il mockup 8.2
  /// mostra prosa → grafico → altra prosa). `null` per i messaggi senza
  /// grafico incorporato.
  final String? postChartText;
}

/// Conversazione 8.2, testo esatto per user/coach (verbatim dal mockup
/// `kite-iphone-screens.dc.html`, non una parafrasi); suggerimenti e nota
/// privacy testo esatto. Il messaggio Coach è diviso in `text` (prosa prima
/// del grafico incorporato) + `postChartText` (prosa dopo) per rispecchiare
/// l'anatomia esatta del mockup — vedi il commento additivo su
/// `CoachMessage.postChartText`.
const List<CoachMessage> mockCoachChat = [
  CoachMessage(
    role: CoachMessageRole.user,
    text: 'Perché ieri il foil time è calato nel finale?',
  ),
  CoachMessage(
    role: CoachMessageRole.coach,
    text:
        'Nell\'ultima mezz\'ora il vento è scesa da 24 a 17 nodi e la tua '
        'pump rate è passata da 44 a 29 al minuto. Non è tecnica: è potenza.',
    embeddedChartValues: [42, 40, 38, 33, 29],
    postChartText:
        'Con 17 nodi ti serve un\'ala più grande o un foil con più portanza. '
        'Nel tuo quiver la 6.0 è al limite: prova a scendere di 2 cm sul mast.',
  ),
];

/// Coach 8.2 header: `READING YOUR LAST 14 SESSIONS`.
const int mockCoachChatSessionCount = 14;

const List<String> mockCoachSuggestedReplies = [
  'Which wing should I buy?',
  'Show my toeside clips',
  'Plan next week',
];

/// Coach 8.2 privacy footnote — testo esatto.
const String mockCoachPrivacyNote =
    'Coach only reads your own session data and gear. It never sees other '
    "riders' private sessions.";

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

  /// `RENEWS 12 SEP`.
  final String renewsOnLabel;

  /// `39€/YR`.
  final String priceLabel;
}

/// Profile 10.1, valori esatti: "Kite Pro · ACTIVE · RENEWS 12 SEP · 39€/YR".
const SubscriptionStatus mockSubscriptionStatus = SubscriptionStatus(
  isActive: true,
  planLabel: 'Kite Pro',
  renewsOnLabel: 'RENEWS 12 SEP',
  priceLabel: '39€/YR',
);

/// Un beneficio Pro nella griglia 2×2 del Paywall 11.1.
class PaywallBenefit {
  const PaywallBenefit({required this.title, required this.body});

  final String title;
  final String body;
}

/// Paywall 11.1 griglia 2×2, titoli esatti (body esplicativo non dato dalla
/// spec — una riga plausibile per titolo).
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
    title: '10-day forecast',
    body: 'Plan the week, not just today.',
  ),
  PaywallBenefit(
    title: 'Replay export',
    body: 'Save any jump replay as a clip.',
  ),
];

/// Paywall 11.1 pricing card, valori esatti: mensile `4,99€`, annuale `39€ ·
/// −35%` (consigliato), trial `14` giorni.
class PaywallPricing {
  const PaywallPricing({
    required this.monthlyPriceEur,
    required this.yearlyPriceEur,
    required this.yearlyDiscountPct,
    required this.trialDays,
  });

  final double monthlyPriceEur;
  final double yearlyPriceEur;
  final int yearlyDiscountPct;
  final int trialDays;
}

const PaywallPricing mockPaywallPricing = PaywallPricing(
  monthlyPriceEur: 4.99,
  yearlyPriceEur: 39,
  yearlyDiscountPct: 35,
  trialDays: 14,
);

/// Paywall 11.1 free-tier reassurance banner — elenco esatto ("Tracking
/// stays free. Forever.").
const List<String> mockPaywallFreeFeatures = [
  'Jumps',
  'Height',
  'Airtime',
  'Foil time',
  'Speed',
  'Full history',
  'GPX export',
];
