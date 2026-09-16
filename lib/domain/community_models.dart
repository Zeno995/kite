/// Community feed + weather/leaderboard/spot domain models (ui-spec §3
/// 1.3/2.1/5.1/5.2/6.1/7.1) — promoted out of `data/mock/mock_data.dart`
/// (T10 for [FeedPost]/[Comment], T11 for [WindNow]/[HourlyForecast]/
/// [SpotInfo]/[LeaderboardEntry]) so both the mock sample screens and the
/// real Supabase-backed data
/// (`data/community/feed_repository.dart`, `.../weather_providers.dart`,
/// `.../leaderboard_providers.dart`, `.../spot_repository.dart`) share one
/// definition instead of two copies drifting apart. Field lists/types/
/// required-ness are frozen exactly as they were in the mock file — nothing
/// about any class's shape changed, only its location — **except**
/// [LeaderboardEntry.jumpsCount], which T11 widens `int` → `int?`: the real
/// `get_leaderboard`/`get_my_rank` RPCs (T5) never return a jump count (no
/// such column exists in `leaderboard_mv`), and global-constraints.md's data
/// -honesty rule ("mai dati inventati") forbids fabricating a `0`/guessed
/// value for a real entry — every existing mock instance keeps compiling
/// unchanged since a literal `int` is a valid `int?`.
library;

import 'sport.dart';

/// A single feed post — one published session, shown either as a card in
/// the feed list (5.1) or expanded in post detail (5.2). A field a given
/// post doesn't have (e.g. a kite session has no [foilTimeS]) stays `null`
/// rather than a fabricated value (data-honesty rule, global-constraints.md)
/// — every screen already renders `null` as `—`.
class FeedPost {
  const FeedPost({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.sport,
    required this.spotName,
    required this.startedAt,
    required this.isSpotRecord,
    required this.sendItCount,
    required this.commentCount,
    this.heightM,
    this.airtimeS,
    this.foilTimeS,
    this.topSpeedKt,
    this.pumpPerMin,
    this.jumpsCount,
    this.durationS,
    this.captionIt,
    this.avatarUrl,
    this.reacted = false,
  });

  final String id;

  /// `profiles.id` of the post's author — T12: needed to open the mini
  /// profile sheet from an avatar tap and to target report/block at the
  /// right user. `profiles!inner` in the feed select guarantees every real
  /// row has one; the 3 mock instances (`mock_data.dart`) carry a plausible
  /// mock id, never a fabricated-looking real uuid.
  final String authorId;
  final String authorName;

  /// `profiles.avatar_url` dell'autore — già selezionato da `_kFeedSelect`
  /// (`feed_repository.dart:173`) ma prima mai letto (N270). `null` = nessun
  /// avatar caricato: la UI mostra l'iniziale, mai un cerchio muto.
  final String? avatarUrl;
  final Sport sport;
  final String spotName;

  /// `sessions.started_at`, UTC — the feed card formats "2H AGO" from it at
  /// render time (`KiteL10n.timeAgo`, E7.3) so a language switch re-labels
  /// cards that are already loaded, and `data/` carries no copy.
  final DateTime startedAt;

  /// Selects the feed card's inline "hero jump card" variant (ui-spec §2
  /// "Feed card") instead of the 4-metric grid. Real posts (T10) never set
  /// this `true` — spot-record detection has no backend yet, so it would be
  /// a fabricated signal; only the mock sample data (Sofia's card) uses it.
  final bool isSpotRecord;

  final double? heightM;
  final double? airtimeS;
  final int? foilTimeS;
  final double? topSpeedKt;
  final int? pumpPerMin;
  final int? jumpsCount;

  /// `sessions.duration_s` — rendered as `2H04` by `KiteL10n.duration`;
  /// `null` only for the mock rows that never show a riding time.
  final int? durationS;
  final String? captionIt;
  final int sendItCount;
  final int commentCount;

  /// A98 — il rider loggato ha già messo send-it su questo post. Popolato in
  /// batch da `FeedRepository.fetchFeed` (una sola
  /// `FeedApi.fetchReactedSessionIds` per pagina, mai N+1); `false` da
  /// sloggati, dove nessuna reazione è attribuibile. È l'unica sorgente del
  /// glifo pieno/vuoto nella action bar della card: prima lo si derivava da
  /// [isSpotRecord], che con i dati reali è sempre `false`.
  final bool reacted;

  /// `31:02` from [foilTimeS] — mm:ss, no screen re-implements this.
  String? get foilTimeLabel {
    final int? seconds = foilTimeS;
    if (seconds == null) return null;
    final int m = seconds ~/ 60;
    final int s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  /// Copia con i soli contatori sociali e [reacted] cambiati — l'unica cosa
  /// che una mutazione (SEND IT, nuovo commento) può muovere su un post già
  /// in lista. Serve a `FeedPostsNotifier.patchPost` per allineare la card
  /// senza buttare via le pagine caricate (audit 34).
  FeedPost copyWith({int? sendItCount, int? commentCount, bool? reacted}) => FeedPost(
    id: id,
    authorId: authorId,
    authorName: authorName,
    sport: sport,
    spotName: spotName,
    startedAt: startedAt,
    isSpotRecord: isSpotRecord,
    sendItCount: sendItCount ?? this.sendItCount,
    commentCount: commentCount ?? this.commentCount,
    heightM: heightM,
    airtimeS: airtimeS,
    foilTimeS: foilTimeS,
    topSpeedKt: topSpeedKt,
    pumpPerMin: pumpPerMin,
    jumpsCount: jumpsCount,
    durationS: durationS,
    captionIt: captionIt,
    avatarUrl: avatarUrl,
    reacted: reacted ?? this.reacted,
  );
}

/// A single comment under a post (5.2).
class Comment {
  const Comment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.isAuthor,
    required this.createdAt,
    required this.bodyText,
    this.avatarUrl,
  });

  final String id;

  /// `profiles.id` of the comment's author — T12, same reasoning as
  /// [FeedPost.authorId] (mini profile / report / block targeting).
  final String authorId;
  final String authorName;
  final String? avatarUrl;

  /// `AUTHOR` badge — the comment is from the post's own author.
  final bool isAuthor;

  /// `comments.created_at`, UTC — same reasoning as [FeedPost.startedAt]:
  /// the row formats "4H AGO" at render time, the model carries no copy.
  final DateTime createdAt;
  final String bodyText;
}

// ── 2.1 Home / 7.1 Spot — meteo live ───────────────────────────────────────

/// Condizioni vento "adesso" — Home hero (2.1) e Spot hero (7.1). Promoted
/// unchanged from `data/mock/mock_data.dart` (T11) — the real
/// `data/community/weather_providers.dart` maps the `weather` Edge
/// Function's current hour into this same shape.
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

  /// `null` per Home (la spec non dà i gradi lì, solo la sigla `SSE`) — la
  /// versione reale lo popola sempre (il payload meteo ha sempre `dirDeg`).
  final int? dirDeg;

  /// Solo Spot 7.1 (`28°C`) — nessuna fonte reale in T11 (Open-Meteo qui
  /// espone solo vento), resta sempre `null` per i dati reali.
  final int? tempC;

  /// Solo Spot 7.1 (`1.2 M TIDE`) — nessuna fonte reale in T11, resta
  /// sempre `null` per i dati reali.
  final double? tideM;
}

/// Un'ora della barra forecast (Home strip + Spot 7.1 TODAY/TUE/WED).
/// Promoted unchanged from `data/mock/mock_data.dart` (T11).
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

// ── 1.3 Onboarding / 2.1 Home / 7.1 Spot — spot directory ──────────────────

/// Uno spot (onboarding search, Home home-spot hero, pagina Spot 7.1).
/// Promoted unchanged from `data/mock/mock_data.dart` (T11) — the real
/// `data/community/spot_repository.dart` only ever populates a subset of
/// these fields ([id]/[name]/[cityRegion]/[isHomeSpot] today; every other
/// field has no backend source yet in fase 2 and stays at its default
/// rather than a fabricated value, data-honesty rule). Campi non pertinenti
/// a un dato contesto restano `null` piuttosto che inventare un valore.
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
    this.memberCount,
    this.forecastFootnote,
    this.forecastTue = const [],
    this.forecastWed = const [],
    this.status = 'public',
    this.adminArea,
    this.rejectedReason,
  });

  final String id;
  final String name;

  /// `'Marsala, IT'` nel mock; per i dati reali (`spots.country`) — la
  /// colonna non distingue città/paese, quindi vale il solo country (o `—`
  /// se assente, mai un valore inventato).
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

  final int? memberCount;
  final String? forecastFootnote;

  /// Spot 7.1 TUE/WED day-tabs — additive fields (only [forecast]/TODAY
  /// existed before S8's day-tab switcher).
  final List<HourlyForecast> forecastTue;
  final List<HourlyForecast> forecastWed;

  /// `'public'` | `'pending'` | `'rejected'` — la visibilità server-side.
  /// Un `pending` che arriva fin qui è, per costruzione della RLS, **uno spot
  /// proposto da chi sta guardando**: nessun altro lo vede.
  final String status;

  /// Regione amministrativa (`spots.admin_area`), quando c'è. È ciò che
  /// distingue in lista due spot omonimi: `country` da solo mostrava `—` su
  /// 278 righe su 290.
  final String? adminArea;

  /// Motivo del rifiuto (`spots.rejected_reason`), quando lo stato e'
  /// `'rejected'`. La spec §7.4 lo pretende in lista: senza motivo l'utente
  /// ripropone lo stesso spot identico la settimana dopo.
  final String? rejectedReason;

  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected';
}

// ── 6.1 Leaderboard ─────────────────────────────────────────────────────────

/// Una riga classifica — `isYou` promuove la riga a card separata in cima
/// (ui-spec §2 "Leaderboard row"). Promoted from `data/mock/mock_data.dart`
/// (T11) — see this file's own library doc comment for the one deliberate
/// widening ([jumpsCount] `int` → `int?`).
class LeaderboardEntry {
  const LeaderboardEntry({
    required this.rank,
    required this.name,
    required this.sport,
    required this.jumpsCount,
    required this.valueM,
    this.userId,
    this.isYou = false,
    this.weekDeltaLabel,
    this.avatarUrl,
  });

  final int rank;
  final String name;
  final Sport sport;

  /// `user_id` della RPC `get_leaderboard` (N78): serve ad aprire il mini
  /// profilo dalla riga. `null` solo sulle istanze mock di
  /// `data/mock/mock_data.dart` (nessun utente reale dietro) e sulla riga
  /// "You" sintetizzata da `get_my_rank`, che non è tappabile.
  final String? userId;

  /// `avatar_url` restituito da `get_leaderboard`
  /// (`20260804115519_leaderboard.sql:120`).
  final String? avatarUrl;

  /// `null` per le righe reali (T11): nessuna delle RPC `get_leaderboard`/
  /// `get_my_rank` (T5) restituisce un conteggio salti — mai un valore
  /// inventato (global-constraints.md). Le sole istanze mock continuano a
  /// valorizzarlo.
  final int? jumpsCount;
  final double valueM;
  final bool isYou;

  /// Solo la riga "You": `▲3 THIS WEEK · 0.4 M FROM #13`. Sempre `null`
  /// per le righe reali (T11) — nessun calcolo del delta esiste lato
  /// server.
  final String? weekDeltaLabel;
}
