/// Real profile backend (T12) — own/other-rider identity (username/display
/// name/avatar), follower/following counts + follow/unfollow, moderation
/// (report/block), and the idempotent "push onboarding profile on first
/// login" fill. Same split as `feed_repository.dart`/`spot_repository.dart`:
/// [ProfileApi] is a thin, network-agnostic contract (plain Dart types only,
/// no `supabase_flutter` type in its public surface — a Fake test double
/// never needs to import `supabase_flutter`, same discipline
/// `feed_repository.dart`'s own doc comment documents); [SupabaseProfileApi]
/// is the one real implementation, translating `PostgrestException`s into
/// plain exceptions *before* they cross the interface (identical technique
/// to `FeedApi.addComment`/`FeedModerationException`); [ProfileRepository]
/// owns every business rule (client-side validation, avatar compression,
/// the onboarding-push fill logic).
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../providers.dart';
import '../remote/supabase_providers.dart';
import 'spot_repository.dart' show validHomeSpotId;

// ── Domain-ish value types (locally defined — same convention as
// `feed_repository.dart`'s `FeedPage`/`PostDetail`: API-shape-specific, not
// promoted mock models, so they stay out of `domain/community_models.dart`) ──

/// A resolved profile — own or another rider's. Da E8.6 le due letture non
/// sono più la stessa query: di un altro rider arrivano solo le colonne
/// pubbliche ([ProfileRepository.fetchProfile]), del proprio anche
/// `home_spot_id`/`level`/`sports` ([ProfileRepository.fetchMyProfile]).
class Profile {
  const Profile({
    required this.id,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.homeSpotId,
    this.level,
    this.sports = const [],
  });

  final String id;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final String? homeSpotId;
  final String? level;
  final List<String> sports;

  /// `displayName` if set, else `username`, else the same `'Rider'` fallback
  /// every other real-data screen in this codebase uses
  /// (`feed_repository.dart`'s `_authorName`, `leaderboard_providers.dart`'s
  /// `_parseEntry`).
  String get displayLabel {
    final String? d = displayName;
    if (d != null && d.trim().isNotEmpty) return d;
    final String? u = username;
    if (u != null && u.trim().isNotEmpty) return u;
    return 'Rider';
  }
}

class ProfileCounts {
  const ProfileCounts({required this.followers, required this.following});

  final int followers;
  final int following;
}

/// Why a profile edit (or an avatar/report) was refused — the screen maps it
/// to copy via `AppLocalizations.profileError` (E7.3); `data/` never carries
/// prose.
enum ProfileErrorCode {
  usernameFormat,
  usernameTaken,
  usernameRejected,
  displayNameLength,
  invalidImage,
  imageTooLarge,
  invalidReport,
}

/// Typed failure a screen maps to copy via `AppLocalizations.profileError` —
/// same shape as `feed_repository.dart`'s `FeedValidationException`.
class ProfileValidationException implements Exception {
  const ProfileValidationException(this.code);

  final ProfileErrorCode code;

  @override
  String toString() => 'ProfileValidationException(${code.name})';
}

/// Thrown by [ProfileApi.claimUsername] on `profiles.username`'s unique
/// constraint (23505) — someone already claimed this exact username.
class ProfileUsernameConflictException implements Exception {
  const ProfileUsernameConflictException();
}

/// Thrown by [ProfileApi.claimUsername] on a CHECK violation (23514) —
/// either the format CHECK (`^[a-z0-9_]{3,20}$`, pre-validated client-side
/// so in practice this is always the other one) or `username_clean`'s
/// impersonation list (E8.7's `username_impersonates`: the banned word
/// opens the username or one of its underscore-separated segments), same
/// reasoning
/// `feed_repository.dart`'s `addComment` doc comment gives for its own
/// single catch-all mapping.
class ProfileUsernameRejectedException implements Exception {
  const ProfileUsernameRejectedException();
}

/// Thin, network-agnostic contract for the raw profile/follow/moderation
/// queries.
abstract interface class ProfileApi {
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
  ///
  /// Da `20260908190000_reports_resolved_at_and_consent_read.sql` la mappa
  /// contiene anche `consent_at` e `age_confirmed_at` (ISO-8601 o `null` se
  /// mai raccolti): è l'unico modo per leggerle, perché il `grant select` per
  /// colonna su `profiles` non le include e `profiles_select` è `using (true)`
  /// — concederle in SELECT le esporrebbe a chiunque, per chiunque.
  Future<Map<String, dynamic>?> fetchMyProfile();

  /// Throws [ProfileUsernameConflictException]/[ProfileUsernameRejectedException]
  /// — see their own doc comments. [username] is assumed already
  /// trimmed/lowercased (the repository validates format before ever
  /// calling this).
  Future<void> claimUsername({required String userId, required String username});

  /// Generic profile column patch — used for every write that doesn't need
  /// a translated exception (display name, avatar url, the onboarding
  /// push). Failures propagate unchanged; callers pre-validate what they
  /// send.
  Future<void> updateProfile(String userId, Map<String, dynamic> patch);

  /// Uploads [bytes] (already compressed — [ProfileRepository] never hands
  /// this raw picker bytes) to the `avatars` bucket at `<uid>/avatar.jpg`
  /// and returns the *public* URL (no cache-busting query yet — the
  /// repository appends that).
  Future<String> uploadAvatarBytes({required String userId, required Uint8List bytes});

  /// Cancella `<userId>/avatar.jpg` dal bucket `avatars` (policy
  /// `avatars_delete_own`, E8.6). Non tocca la colonna `avatar_url`:
  /// quello è compito di [ProfileRepository.removeAvatar].
  Future<void> removeAvatarObject(String userId);

  /// Contatori pubblici di [userId] in un solo round trip. Da E8.5
  /// `follows` non è più leggibile in blocco (`follows_select` mostra solo
  /// le righe in cui l'utente è coinvolto), quindi i due `count` REST sono
  /// sostituiti da una RPC security definer, eseguibile anche da anon.
  ///
  /// La RPC è `follow_counts_visible` e non `follow_counts`: quest'ultima
  /// conta *tutte* le righe, mentre le liste dietro i due numeri escludono
  /// i bloccati nelle due direzioni. Chi aveva un blocco leggeva "3
  /// follower" e contava 2 righe — un numero che mente, la stessa classe di
  /// difetto che E8.5b chiude (fix round 1, rilievo 2). I due predicati
  /// sono identici a quelli delle liste, join su `profiles` compresa.
  Future<ProfileCounts> fetchFollowCounts(String userId);
  Future<bool> isFollowing({required String followerId, required String followeeId});

  /// Idempotente su un follow già esistente (23505 assorbito
  /// dall'implementazione). Una RLS che rifiuta la insert — un blocco fra i
  /// due utenti, in una direzione o nell'altra, policy `follows_own` di
  /// `integrity_hardening.sql` — esce come [ProfileBlockedException]:
  /// la traduzione avviene
  /// nell'implementazione, *prima* di attraversare questa interfaccia,
  /// esattamente come per [claimUsername] (nessun tipo di
  /// `supabase_flutter` sulla superficie pubblica).
  Future<void> follow({required String followerId, required String followeeId});

  Future<void> unfollow({required String followerId, required String followeeId});

  /// Idempotent on a report this same user already filed against this same
  /// target (`reports_uniq`, E8.7/A113): the 23505 is absorbed by the
  /// implementation, same as [follow] and [block].
  Future<void> insertReport({
    required String reporterId,
    required String targetKind,
    required String targetId,
    required String reason,
  });

  Future<void> block({required String blockerId, required String blockedId});

  Future<void> unblock({required String blockerId, required String blockedId});

  /// `blocked_users?select=blocked_id,profiles!blocked_users_blocked_id_fkey(id,username,display_name,avatar_url)&blocker_id=eq.<me>`
  /// — il vincolo va nominato: `blocked_users` ha DUE FK verso `profiles`
  /// (blocker/blocked) e PostgREST risponderebbe 300 PGRST201 (stesso caso
  /// di `_kFeedSelect` in feed_repository.dart).
  Future<List<Map<String, dynamic>>> fetchBlockedProfiles(String blockerId);

  /// `profiles?or=(username.ilike.*q*,display_name.ilike.*q*)&limit=20`.
  Future<List<Map<String, dynamic>>> searchProfiles(String query, {int limit = 20});

  /// Chi segue [userId], una pagina alla volta. Da E8.5 `follows` mostra
  /// solo le righe in cui il chiamante è coinvolto, quindi la select con
  /// embed restituiva zero righe a un terzo osservatore: la lista passa
  /// dalla RPC security definer `follow_followers`, che esclude i bloccati
  /// e impone il tetto di pagina server-side (E8.5b). Righe piatte
  /// `{id, username, display_name, avatar_url, followed_at}`, dalla più
  /// recente alla più vecchia.
  ///
  /// [cursor] è l'ultima riga della pagina precedente — timestamp **e** id:
  /// il keyset è composito, o un confine di pagina dentro un gruppo di
  /// follow con lo stesso `created_at` perderebbe le righe restanti del
  /// gruppo (fix round 1, rilievo 3).
  Future<List<Map<String, dynamic>>> fetchFollowers(
    String userId, {
    required int limit,
    FollowCursor? cursor,
  });

  /// Chi [userId] segue — RPC `follow_following`, stesso contratto di
  /// [fetchFollowers].
  Future<List<Map<String, dynamic>>> fetchFollowing(
    String userId, {
    required int limit,
    FollowCursor? cursor,
  });
}

/// La RLS rifiuta il follow con 42501 quando fra i due utenti esiste un
/// blocco, in una direzione o nell'altra (policy `follows_own` di
/// `integrity_hardening.sql`: `not is_blocked_by(followee)` **e** «non l'ho
/// bloccato io»): è un no permanente, non un errore da "riprova" (N121).
/// La copy che ne deriva resta neutra — dire *chi* ha bloccato chi
/// rivelerebbe al bloccato di esserlo (A26).
class ProfileBlockedException implements Exception {
  const ProfileBlockedException();

  @override
  String toString() => 'ProfileBlockedException';
}

/// Solo le colonne su cui `anon`/`authenticated` hanno ancora il SELECT
/// (E8.6/N239). Chiedere `home_spot_id` qui farebbe fallire l'intera query
/// con 42501, non "solo" tornare null su quella colonna.
const String _kProfileSelect = 'id,username,display_name,avatar_url';

/// Quante righe chiede una pagina di follower/seguiti.
const int kFollowListPageSize = 50;

/// Il tetto imposto lato server dalle RPC `follow_followers`/
/// `follow_following` (E8.5b): qualunque `p_limit` più grande viene clampato
/// lì. Il client non chiede mai più di così, altrimenti "la pagina è piena"
/// — il segnale con cui [ProfileRepository] decide se esiste una pagina
/// successiva — non tornerebbe mai vero e la lista si fermerebbe in
/// silenzio a 200 righe accanto a un contatore che ne annuncia di più
/// (fix round 1, rilievo 1).
const int kFollowListServerMaxPageSize = 200;

/// Cursore keyset di una pagina di follower/seguiti: `followed_at` e id
/// dell'ultima riga consegnata. L'id serve: senza, un confine di pagina che
/// cade dentro un gruppo di follow con lo stesso `created_at` (un import,
/// due follow nella stessa transazione) farebbe sparire le righe restanti
/// del gruppo.
///
/// [followedAt] resta la stringa esatta restituita dal server e ci torna
/// identica: un round trip per `DateTime` normalizzerebbe il fuso e la
/// precisione, e un cursore approssimato salta o ripete righe.
class FollowCursor {
  const FollowCursor({required this.followedAt, required this.id});

  final String followedAt;
  final String id;

  @override
  bool operator ==(Object other) =>
      other is FollowCursor && other.followedAt == followedAt && other.id == id;

  @override
  int get hashCode => Object.hash(followedAt, id);

  @override
  String toString() => 'FollowCursor($followedAt, $id)';
}

/// Una pagina di [FollowCursor]-paginated riders. [hasMore] è `true` solo
/// quando il server ha riempito la pagina richiesta: `false` significa
/// "questa è la fine della lista", mai "il client ha smesso di chiedere".
class FollowPage {
  const FollowPage({required this.riders, required this.hasMore, this.nextCursor});

  final List<Profile> riders;
  final bool hasMore;
  final FollowCursor? nextCursor;

  static const FollowPage empty = FollowPage(riders: [], hasMore: false);
}

class SupabaseProfileApi implements ProfileApi {
  SupabaseProfileApi(this._client);

  final SupabaseClient _client;

  @override
  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    return _client.from('profiles').select(_kProfileSelect).eq('id', userId).maybeSingle();
  }

  @override
  Future<Map<String, dynamic>?> fetchMyProfile() async {
    // `params: {}` esplicita, non l'omissione: senza mappa postgrest manda
    // come corpo il letterale `null` invece di `{}`. La funzione non ha
    // argomenti (usa `auth.uid()`), quindi la forma giusta sul filo è
    // l'oggetto vuoto — ed è quella che il contract test asserisce.
    final dynamic result = await _client.rpc<dynamic>('get_my_profile', params: const {});
    final List<Map<String, dynamic>> rows = (result as List).cast<Map<String, dynamic>>();
    return rows.isEmpty ? null : rows.first;
  }

  @override
  Future<void> claimUsername({required String userId, required String username}) async {
    try {
      await _client.from('profiles').update({'username': username}).eq('id', userId);
    } on PostgrestException catch (e) {
      if (e.code == '23505') throw const ProfileUsernameConflictException();
      if (e.code == '23514') throw const ProfileUsernameRejectedException();
      rethrow;
    }
  }

  @override
  Future<void> updateProfile(String userId, Map<String, dynamic> patch) async {
    await _client.from('profiles').update(patch).eq('id', userId);
  }

  @override
  Future<String> uploadAvatarBytes({required String userId, required Uint8List bytes}) async {
    // Path is relative to the `avatars` bucket — *not* prefixed with
    // `avatars/` again (that would make `storage.foldername(name)[1]`
    // equal `'avatars'` instead of the uid, failing the `avatars_write_own`/
    // `avatars_update_own` policies, T3 core migration).
    final String path = '$userId/avatar.jpg';
    await _client.storage
        .from('avatars')
        .uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
        );
    return _client.storage.from('avatars').getPublicUrl(path);
  }

  @override
  Future<void> removeAvatarObject(String userId) async {
    // Stesso path (relativo al bucket) usato in upload: `<uid>/avatar.jpg`.
    await _client.storage.from('avatars').remove(['$userId/avatar.jpg']);
  }

  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async {
    final dynamic result = await _client.rpc<dynamic>(
      'follow_counts_visible',
      params: {'p_user': userId},
    );
    final List<Map<String, dynamic>> rows = (result as List).cast<Map<String, dynamic>>();
    if (rows.isEmpty) return const ProfileCounts(followers: 0, following: 0);
    final Map<String, dynamic> row = rows.first;
    return ProfileCounts(
      followers: (row['followers'] as num?)?.toInt() ?? 0,
      following: (row['following'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<bool> isFollowing({required String followerId, required String followeeId}) async {
    final Map<String, dynamic>? row = await _client
        .from('follows')
        .select('follower_id')
        .eq('follower_id', followerId)
        .eq('followee_id', followeeId)
        .maybeSingle();
    return row != null;
  }

  @override
  Future<void> follow({required String followerId, required String followeeId}) async {
    try {
      await _client.from('follows').insert({'follower_id': followerId, 'followee_id': followeeId});
    } on PostgrestException catch (e) {
      // Already following (racing double tap) — idempotent no-op, same
      // spirit as `SupabaseFeedApi.addReaction`'s identical 23505 guard.
      if (e.code == '23505') return;
      // RLS rejection: a block between the two users, either direction
      // (policy `follows_own`, `integrity_hardening.sql`). Translated here,
      // before crossing the interface, same as `claimUsername`'s
      // 23505/23514 (N121, A26).
      if (e.code == '42501') throw const ProfileBlockedException();
      rethrow;
    }
  }

  @override
  Future<void> unfollow({required String followerId, required String followeeId}) async {
    await _client.from('follows').delete().eq('follower_id', followerId).eq('followee_id', followeeId);
  }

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
      // Già segnalato da questo utente (`reports_uniq`, E8.7/A113): la
      // segnalazione c'è già, per chi l'ha inviata è un successo — stesso
      // guard 23505 di `follow` e `block`.
      if (e.code != '23505') rethrow;
      KiteLog.i('profile', 'report duplicato ignorato: $targetKind/$targetId');
    }
  }

  @override
  Future<void> block({required String blockerId, required String blockedId}) async {
    try {
      await _client.from('blocked_users').insert({'blocker_id': blockerId, 'blocked_id': blockedId});
    } on PostgrestException catch (e) {
      if (e.code != '23505') rethrow;
    }
  }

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

  @override
  Future<List<Map<String, dynamic>>> searchProfiles(String query, {int limit = 20}) async {
    // `,` e `*` sono i due metacaratteri del filtro `or=(...)` di PostgREST:
    // lasciarli passare spezzerebbe la query (o la trasformerebbe in un
    // match su tutto), quindi diventano spazi prima di entrarci.
    final String q = query.replaceAll(',', ' ').replaceAll('*', ' ');
    return _client
        .from('profiles')
        .select(_kProfileSelect)
        .or('username.ilike.*$q*,display_name.ilike.*$q*')
        .order('username')
        .limit(limit);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchFollowers(
    String userId, {
    required int limit,
    FollowCursor? cursor,
  }) => _followList('follow_followers', userId, limit: limit, cursor: cursor);

  @override
  Future<List<Map<String, dynamic>>> fetchFollowing(
    String userId, {
    required int limit,
    FollowCursor? cursor,
  }) => _followList('follow_following', userId, limit: limit, cursor: cursor);

  /// Una pagina di una delle due liste. `p_cursor`/`p_cursor_id` sono null
  /// sulla prima pagina e valorizzati dalle successive ("Carica altri").
  /// Un errore della RPC risale come `PostgrestException` — mai una lista
  /// vuota, che accanto al contatore sarebbe un numero che mente (la
  /// schermata ha il suo stato di errore con retry).
  Future<List<Map<String, dynamic>>> _followList(
    String functionName,
    String userId, {
    required int limit,
    FollowCursor? cursor,
  }) async {
    final dynamic result = await _client.rpc<dynamic>(
      functionName,
      params: {
        'p_user_id': userId,
        'p_limit': limit,
        'p_cursor': cursor?.followedAt,
        'p_cursor_id': cursor?.id,
      },
    );
    return (result as List).cast<Map<String, dynamic>>();
  }
}

// ── Avatar compression (pure Dart, testable — `image` package) ─────────────

/// Resize to max [maxDimension]px on the long side, then re-encode as JPEG
/// at decreasing quality until the result is ≤ [maxBytes] (free-tier storage
/// budget, global-constraints.md: "avatar compressi ≤200KB"). Pure function
/// — no I/O, no Supabase — so a unit test exercises it with a synthetic
/// in-memory image, never a binary asset committed to the repo.
///
/// Throws [ProfileValidationException] if [sourceBytes] doesn't decode as an
/// image at all (corrupt/unsupported format) — `image`'s own format
/// sniffers don't all fail gracefully on garbage input (some throw
/// mid-parse, e.g. a `RangeError` from a truncated PSD-shaped header, rather
/// than returning `null`), so every decode failure is caught here and
/// re-thrown as the one honest, typed exception this function ever
/// produces ([ProfileErrorCode.invalidImage]).
///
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
  img.Image? decoded;
  try {
    decoded = img.decodeImage(sourceBytes);
  } catch (e, st) {
    KiteLog.w('avatar', 'decode immagine fallito', error: e, stackTrace: st);
    decoded = null;
  }
  if (decoded == null) {
    throw const ProfileValidationException(ProfileErrorCode.invalidImage);
  }
  final img.Image resized = (decoded.width > maxDimension || decoded.height > maxDimension)
      ? img.copyResize(
          decoded,
          width: decoded.width >= decoded.height ? maxDimension : null,
          height: decoded.height > decoded.width ? maxDimension : null,
        )
      : decoded;

  // Nessun metadato sopravvive: né GPS, né marca/modello, né data di
  // scatto. Assegnazione (non `clear()`) perché sostituisce l'intero
  // contenitore, sub-IFD compresi.
  resized.exif = img.ExifData();

  // 90 down to 20 in steps of 10 — the last iteration (20) is the floor:
  // whatever it produces is returned even if still over budget (best
  // effort; a 512px-max JPEG at quality 20 is expected to already be well
  // under 200KB in every practical case).
  Uint8List last = img.encodeJpg(resized, quality: 20);
  for (int quality = 90; quality >= 20; quality -= 10) {
    final Uint8List candidate = img.encodeJpg(resized, quality: quality);
    last = candidate;
    if (candidate.lengthInBytes <= maxBytes) return candidate;
  }
  return last;
}

/// Tetto sui byte grezzi accettati dal picker (A72). Oltre questo non si
/// prova nemmeno a decodificare: `img.decodeImage` allocherebbe il bitmap
/// decompresso (una foto da 48 MP ~ 190 MB) prima di scoprire che è troppo
/// grande, e su un telefono con poca RAM l'OS termina l'app.
const int kMaxAvatarSourceBytes = 10 * 1024 * 1024;

/// Seam di compressione — iniettabile perché [compressAvatarInIsolate] gira
/// su un isolate vero, cosa che `testWidgets` (zona a tempo finto) non può
/// attendere: i widget test passano una funzione sincrona.
typedef AvatarCompressor = Future<Uint8List> Function(Uint8List bytes);

/// [compressAvatarBytes] fuori dall'isolate UI (A72) — decodifica, resize e
/// fino a 8 `encodeJpg` sono centinaia di ms su un'immagine grande, e
/// bloccavano l'interfaccia con il solo feedback di un'opacità a 0.5.
/// Funzione pura, quindi trasferibile senza catturare stato.
Future<Uint8List> compressAvatarInIsolate(Uint8List bytes) =>
    Isolate.run(() => compressAvatarBytes(bytes));

/// `'kite'`/`'wing'`/`'both'` (`KitePreferences.sport`'s own stored values)
/// → `profiles.sports` (a `text[]`, T3 core migration — the two shapes
/// aren't the same, so this conversion lives here rather than duplicated at
/// every call site).
List<String> sportsArrayFromPref(String? prefSport) {
  switch (prefSport) {
    case 'kite':
      return const ['kite'];
    case 'wing':
      return const ['wing'];
    case 'both':
      return const ['kite', 'wing'];
    default:
      return const [];
  }
}

/// Username format (`profiles.username`'s own CHECK, T3 core migration) —
/// validated client-side first so the only CHECK failure that can reach
/// [SupabaseProfileApi.claimUsername] in practice is the banned-word one
/// (`username_clean`), same reasoning `feed_repository.dart`'s
/// `FeedRepository.addComment` doc comment gives.
final RegExp kUsernameFormatRe = RegExp(r'^[a-z0-9_]{3,20}$');

class ProfileRepository {
  ProfileRepository(
    this._api, {
    DateTime Function()? now,
    AvatarCompressor? compressAvatar,
  }) : _now = now ?? DateTime.now,
       _compressAvatar = compressAvatar ?? compressAvatarInIsolate;

  final ProfileApi _api;
  final DateTime Function() _now;
  final AvatarCompressor _compressAvatar;

  /// La lettura "di un altro rider" (mini-profilo, ricerca): solo colonne
  /// pubbliche. Prende [userId] esplicitamente, come ogni altro repository
  /// di questo codebase (es. `LeaderboardRepository.fetch`'s
  /// `currentUserId`), invece di tenere lo stato di sessione. Per il proprio
  /// profilo completo c'è [fetchMyProfile] (N239).
  Future<Profile?> fetchProfile(String userId) async {
    final Map<String, dynamic>? row = await _api.fetchProfile(userId);
    if (row == null) return null;
    return _parseProfile(row);
  }

  /// Il proprio profilo, colonne private comprese (N239): `fetchProfile`
  /// non le riceve più nemmeno per se stessi.
  Future<Profile?> fetchMyProfile() async {
    final Map<String, dynamic>? row = await _api.fetchMyProfile();
    if (row == null) return null;
    return _parseProfile(row);
  }

  /// Validates format client-side (fails fast, no round trip for an
  /// obviously-invalid value — same reasoning `FeedRepository.addComment`
  /// gives for its own length pre-check), then maps the server's two
  /// possible rejections to the contract's two required codes.
  Future<void> claimUsername({required String userId, required String username}) async {
    final String trimmed = username.trim().toLowerCase();
    if (!kUsernameFormatRe.hasMatch(trimmed)) {
      throw const ProfileValidationException(ProfileErrorCode.usernameFormat);
    }
    try {
      await _api.claimUsername(userId: userId, username: trimmed);
    } on ProfileUsernameConflictException {
      throw const ProfileValidationException(ProfileErrorCode.usernameTaken);
    } on ProfileUsernameRejectedException {
      throw const ProfileValidationException(ProfileErrorCode.usernameRejected);
    }
  }

  Future<void> setDisplayName({required String userId, required String displayName}) async {
    final String trimmed = displayName.trim();
    if (trimmed.isEmpty || trimmed.length > 40) {
      throw const ProfileValidationException(ProfileErrorCode.displayNameLength);
    }
    await _api.updateProfile(userId, {'display_name': trimmed});
  }

  /// Compresses [bytes] (raw picker output — any size/format `image` can
  /// decode) to the free-tier budget *on a background isolate*
  /// ([compressAvatarInIsolate]), refusing anything over
  /// [kMaxAvatarSourceBytes] before it is ever decoded (A72), uploads it,
  /// then writes
  /// `avatar_url` with a `?v=<now>` cache-busting query (contract:
  /// "`avatar_url` aggiornata con cache-busting") so a client that already
  /// cached the previous image at the same path picks up the new one.
  /// Returns the final busted URL.
  Future<String> uploadAvatar({required String userId, required Uint8List bytes}) async {
    if (bytes.lengthInBytes > kMaxAvatarSourceBytes) {
      throw const ProfileValidationException(ProfileErrorCode.imageTooLarge);
    }
    final Uint8List compressed = await _compressAvatar(bytes);
    final String publicUrl = await _api.uploadAvatarBytes(userId: userId, bytes: compressed);
    final String bustedUrl = '$publicUrl?v=${_now().millisecondsSinceEpoch}';
    await _api.updateProfile(userId, {'avatar_url': bustedUrl});
    return bustedUrl;
  }

  /// Cancella il file dal bucket e solo dopo azzera `avatar_url` (N252).
  /// L'ordine conta: se la remove fallisce, il profilo continua a puntare a
  /// un'immagine che esiste davvero, invece di mostrare un buco lasciando
  /// il file scaricabile all'URL noto.
  Future<void> removeAvatar(String userId) async {
    await _api.removeAvatarObject(userId);
    await _api.updateProfile(userId, {'avatar_url': null});
  }

  /// Nessuna regola di business qui: l'idempotenza sul doppio follow (23505)
  /// e il rifiuto della RLS su un blocco fra i due — [ProfileBlockedException]
  /// (N121), di cui il mini profilo fa un messaggio dedicato invece del
  /// generico "riprova" — sono già tradotti da [SupabaseProfileApi.follow],
  /// prima di attraversare l'interfaccia.
  Future<void> follow({required String followerId, required String followeeId}) =>
      _api.follow(followerId: followerId, followeeId: followeeId);

  Future<void> unfollow({required String followerId, required String followeeId}) =>
      _api.unfollow(followerId: followerId, followeeId: followeeId);

  Future<bool> isFollowing({required String followerId, required String followeeId}) =>
      _api.isFollowing(followerId: followerId, followeeId: followeeId);

  /// Un solo round trip: la RPC `follow_counts` restituisce entrambi i
  /// numeri (N249 — prima erano due `count` REST su `follows`, tabella che
  /// da E8.5 non è più leggibile in blocco; N264, il parallelismo che
  /// serviva quando i round trip erano due, non ha più oggetto).
  Future<ProfileCounts> counts(String userId) => _api.fetchFollowCounts(userId);

  static const Set<String> _kValidTargetKinds = {'session', 'comment', 'profile'};
  static const Set<String> _kValidReasons = {'spam', 'abuse', 'fake_data', 'other'};

  Future<void> report({
    required String reporterId,
    required String targetKind,
    required String targetId,
    required String reason,
  }) async {
    if (!_kValidTargetKinds.contains(targetKind) || !_kValidReasons.contains(reason)) {
      throw const ProfileValidationException(ProfileErrorCode.invalidReport);
    }
    await _api.insertReport(
      reporterId: reporterId,
      targetKind: targetKind,
      targetId: targetId,
      reason: reason,
    );
  }

  Future<void> block({required String blockerId, required String blockedId}) =>
      _api.block(blockerId: blockerId, blockedId: blockedId);

  Future<void> unblock({required String blockerId, required String blockedId}) =>
      _api.unblock(blockerId: blockerId, blockedId: blockedId);

  Future<List<Profile>> blockedProfiles(String blockerId) async {
    final List<Map<String, dynamic>> rows = await _api.fetchBlockedProfiles(blockerId);
    return [
      for (final Map<String, dynamic> row in rows)
        _parseProfile({'id': row['blocked_id'], ...((row['profiles'] as Map?)?.cast<String, dynamic>() ?? const {})}),
    ];
  }

  /// Meno di 2 caratteri ⇒ `[]` senza round trip (una lettera restituirebbe
  /// mezza community).
  Future<List<Profile>> searchProfiles(String query) async {
    final String trimmed = query.trim();
    if (trimmed.length < 2) return const [];
    final List<Map<String, dynamic>> rows = await _api.searchProfiles(trimmed);
    return [for (final Map<String, dynamic> row in rows) _parseProfile(row)];
  }

  /// Una pagina di chi segue [userId]. [cursor] null ⇒ la prima.
  Future<FollowPage> followers(String userId, {FollowCursor? cursor, int limit = kFollowListPageSize}) async {
    final int size = _pageSize(limit);
    return _page(await _api.fetchFollowers(userId, limit: size, cursor: cursor), size);
  }

  /// Una pagina di chi [userId] segue. Stesso contratto di [followers].
  Future<FollowPage> following(String userId, {FollowCursor? cursor, int limit = kFollowListPageSize}) async {
    final int size = _pageSize(limit);
    return _page(await _api.fetchFollowing(userId, limit: size, cursor: cursor), size);
  }

  /// Il server clampa comunque a [kFollowListServerMaxPageSize]; chiedere di
  /// più renderebbe `hasMore` sempre falso (la pagina non risulterebbe mai
  /// piena) e la lista si fermerebbe in silenzio.
  int _pageSize(int limit) => limit.clamp(1, kFollowListServerMaxPageSize);

  /// Righe piatte delle due RPC (`id, username, display_name, avatar_url,
  /// followed_at`): una riga senza `id` verrebbe da un profilo cancellato
  /// fra la insert e la lettura e viene saltata, invece di diventare un
  /// rider senza identità — ma resta contata per il cursore e per
  /// [FollowPage.hasMore], che parlano di righe *server*, non di rider
  /// disegnati.
  FollowPage _page(List<Map<String, dynamic>> rows, int limit) {
    final List<Profile> riders = [
      for (final Map<String, dynamic> row in rows)
        if (row['id'] is String) _parseProfile(row),
    ];
    final Map<String, dynamic>? last = rows.isEmpty ? null : rows.last;
    final Object? followedAt = last?['followed_at'];
    final Object? id = last?['id'];
    final FollowCursor? cursor = (followedAt is String && id is String)
        ? FollowCursor(followedAt: followedAt, id: id)
        : null;
    // Pagina piena ⇒ potrebbe essercene un'altra. Senza cursore utilizzabile
    // non si può chiederla: meglio dire "finita" che offrire un "carica
    // altri" che rileggerebbe la stessa pagina all'infinito.
    return FollowPage(
      riders: riders,
      hasMore: rows.length >= limit && cursor != null,
      nextCursor: cursor,
    );
  }

  /// Idempotent "push onboarding profile on first login" (contract: "update
  /// profiles con i campi da prefs SOLO se i campi remoti sono null — non
  /// sovrascrivere un profilo esistente"). Plain fetch-then-conditional-
  /// update — no dedicated RPC exists for this (unlike `join_spot_group`)
  /// because it only ever *fills gaps* left `null` by `handle_new_user`'s
  /// trigger; it's not a LWW-guarded mutation of already-published data
  /// (that rule is sessions-only, spec §4.2). A second call (e.g. a second
  /// device's first login, or the auth listener firing again) is always a
  /// no-op once every field it could fill is already set.
  Future<void> pushOnboardingProfileIfNeeded({
    required String userId,
    String? displayName,
    String? level,
    List<String>? sports,
    String? homeSpotId,
    DateTime? consentAt,
    DateTime? ageConfirmedAt,
  }) async {
    // È il proprio profilo: serve la RPC, perché level/sports/home_spot_id
    // — esattamente i campi che questa funzione riempie — non arrivano più
    // dalla select REST (N239).
    final Map<String, dynamic>? row = await _api.fetchMyProfile();
    if (row == null) return;

    final Map<String, dynamic> patch = {};
    final String? currentDisplayName = row['display_name'] as String?;
    if ((currentDisplayName == null || currentDisplayName.trim().isEmpty) &&
        displayName != null &&
        displayName.trim().isNotEmpty) {
      patch['display_name'] = displayName.trim();
    }
    if (row['level'] == null && level != null) {
      patch['level'] = level;
    }
    final List<dynamic>? currentSports = row['sports'] as List<dynamic>?;
    if ((currentSports == null || currentSports.isEmpty) && sports != null && sports.isNotEmpty) {
      patch['sports'] = sports;
    }
    if (row['home_spot_id'] == null && homeSpotId != null) {
      patch['home_spot_id'] = homeSpotId;
    }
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

  Profile _parseProfile(Map<String, dynamic> row) {
    return Profile(
      id: row['id'] as String,
      username: row['username'] as String?,
      displayName: row['display_name'] as String?,
      avatarUrl: row['avatar_url'] as String?,
      homeSpotId: row['home_spot_id'] as String?,
      level: row['level'] as String?,
      sports: (row['sports'] as List<dynamic>?)?.cast<String>() ?? const [],
    );
  }
}

// ── Riverpod wiring ─────────────────────────────────────────────────────

/// `null` when [supabaseClientProvider] is `null` — same offline-first
/// contract as every other real community provider in this codebase.
final profileApiProvider = Provider<ProfileApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseProfileApi(client);
});

final profileRepositoryProvider = Provider<ProfileRepository?>((ref) {
  final ProfileApi? api = ref.watch(profileApiProvider);
  return api == null ? null : ProfileRepository(api);
});

/// Il profilo dell'utente autenticato. `null` **solo** quando è davvero
/// assente (sloggato, offline, riga inesistente): un errore di rete resta un
/// `AsyncError` e la UI mostra "Profilo non disponibile · RIPROVA" (N310).
/// Prima un `catch (_)` lo trasformava in `null` e, essendo il provider non
/// autoDispose, quel `null` restava in cache fino al riavvio: il Profilo
/// mostrava "Scegli uno username" a chi lo username ce l'aveva.
/// `autoDispose`: uscendo dalla tab Profilo la entry si libera e al rientro
/// si rifà la fetch (N260).
final myProfileProvider = FutureProvider.autoDispose<Profile?>((ref) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return null;
  return repo.fetchMyProfile();
});

/// Contatori follower/following reali di [userId]. Nessun fallback `0/0` su
/// errore (N310: erano numeri inventati) — l'errore arriva alla UI, che
/// mostra `—`. `autoDispose` per la stessa ragione di [myProfileProvider].
final profileCountsProvider = FutureProvider.autoDispose.family<ProfileCounts, String>((
  ref,
  userId,
) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  if (repo == null) return const ProfileCounts(followers: 0, following: 0);
  try {
    return await repo.counts(userId);
  } catch (e, st) {
    // L'errore resta un errore: "0 follower" è un dato, e l'utente non
    // avrebbe modo di distinguerlo da una fetch fallita (N301/N310).
    KiteLog.w('profile', 'counts follower falliti per $userId', error: e, stackTrace: st);
    rethrow;
  }
});

/// Bundle the mini-profile sheet needs in one round trip of provider reads —
/// profile + counts + whether the signed-in user already follows [userId].
class MiniProfileData {
  const MiniProfileData({required this.profile, required this.counts, required this.isFollowing});

  final Profile profile;
  final ProfileCounts counts;
  final bool isFollowing;
}

/// `null` — offline o l'utente non esiste. `autoDispose` (N260): riaprendo la
/// sheet di un rider i contatori vengono rifatti invece di restare quelli
/// della prima apertura. `fetchProfile` deve precedere le altre due (serve a
/// sapere se il profilo esiste), ma `counts` e `isFollowing` sono
/// indipendenti fra loro e partono insieme (N264).
final miniProfileProvider = FutureProvider.autoDispose.family<MiniProfileData?, String>((
  ref,
  userId,
) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  if (repo == null) return null;
  final Profile? profile = await repo.fetchProfile(userId);
  if (profile == null) return null;
  final String? me = ref.watch(authUserProvider).valueOrNull?.id;
  final (ProfileCounts counts, bool following) = await (
    repo.counts(userId),
    (me == null || me == userId)
        ? Future<bool>.value(false)
        : repo.isFollowing(followerId: me, followeeId: userId),
  ).wait;
  return MiniProfileData(profile: profile, counts: counts, isFollowing: following);
});

/// Claims [username] for the signed-in user, then refreshes [myProfileProvider].
/// Throws [ProfileValidationException] — callers render `error.code` through
/// `AppLocalizations.profileError` (same convention `feed_providers.dart`'s
/// `addFeedComment` documents). No-op when signed out/offline.
Future<void> claimUsernameAction(WidgetRef ref, String username) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.claimUsername(userId: userId, username: username);
  ref.invalidate(myProfileProvider);
}

Future<void> setDisplayNameAction(WidgetRef ref, String displayName) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.setDisplayName(userId: userId, displayName: displayName);
  ref.invalidate(myProfileProvider);
}

Future<void> uploadAvatarAction(WidgetRef ref, Uint8List bytes) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.uploadAvatar(userId: userId, bytes: bytes);
  ref.invalidate(myProfileProvider);
}

/// Rimuove la foto profilo (file + colonna) e rinfresca [myProfileProvider].
/// No-op da sloggati/offline, come ogni altra azione di questo file.
Future<void> removeAvatarAction(WidgetRef ref) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.removeAvatar(userId);
  ref.invalidate(myProfileProvider);
}

/// Toggles follow state on [targetUserId] for the signed-in user, then
/// refreshes both [miniProfileProvider] and [profileCountsProvider] for that
/// target **and** for the signed-in user itself (A37: a follow also moves
/// the follower's own FOLLOWING count). Caller must already have gated this
/// behind `ensureSignedIn` (same "mutations pass through ensureSignedIn"
/// convention every other community mutation in this codebase follows) — a
/// `null` current user here is a defensive no-op.
Future<void> toggleFollowAction(WidgetRef ref, String targetUserId, {required bool currentlyFollowing}) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null || userId == targetUserId) return;
  if (currentlyFollowing) {
    await repo.unfollow(followerId: userId, followeeId: targetUserId);
  } else {
    await repo.follow(followerId: userId, followeeId: targetUserId);
  }
  ref.invalidate(miniProfileProvider(targetUserId));
  ref.invalidate(profileCountsProvider(targetUserId));
  // A37: un follow cambia anche il FOLLOWING *del follower*. Senza queste due
  // righe la tab Profilo restava ferma al valore precedente fino al riavvio.
  ref.invalidate(miniProfileProvider(userId));
  ref.invalidate(profileCountsProvider(userId));
}

Future<void> reportAction(
  WidgetRef ref, {
  required String targetKind,
  required String targetId,
  required String reason,
}) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.report(reporterId: userId, targetKind: targetKind, targetId: targetId, reason: reason);
}

/// Performs the remote block only — **not** the "and refresh the feed" half
/// of the contract ("dopo block → refresh feed"). This function alone was
/// mistakenly treated as the whole story in the first pass (fix round 1,
/// Critical 1): every screen that blocks a user must go through
/// `feed_providers.dart`'s `blockUserAndRefreshFeed` instead, which calls
/// this and then invalidates every cache that block affects
/// (`blockedUserIdsProvider`, `feedPostsProvider`) — see that function's own
/// doc comment for why skipping either invalidation leaves the blocked
/// author's posts visible until the app restarts. Kept here (not moved) so
/// `profile_repository.dart` stays free of a `feed_providers.dart` import
/// (this file has no reason to know about the feed) — `feed_providers.dart`
/// imports this instead.
Future<void> blockAction(WidgetRef ref, String targetUserId) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.block(blockerId: userId, blockedId: targetUserId);
}

/// Rider bloccati dall'utente corrente — `[]` da sloggati/offline. Errori
/// propagati: la schermata mostra retry, niente lista vuota finta.
final blockedProfilesProvider = FutureProvider<List<Profile>>((ref) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  final String? me = ref.watch(authUserProvider).valueOrNull?.id;
  if (repo == null || me == null) return const [];
  return repo.blockedProfiles(me);
});

/// Ricerca rider per nome o username (N53). `[]` da offline: la schermata
/// dice che serve una connessione, non "nessun rider trovato".
final profileSearchProvider = FutureProvider.family<List<Profile>, String>((ref, query) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  if (repo == null) return const [];
  return repo.searchProfiles(query);
});

/// Chiave di [followListProvider]: quale rider e quale delle due liste.
class FollowListArg {
  const FollowListArg({required this.userId, required this.followers});

  final String userId;

  /// `true` → chi segue [userId]; `false` → chi [userId] segue.
  final bool followers;

  @override
  bool operator ==(Object other) =>
      other is FollowListArg && other.userId == userId && other.followers == followers;

  @override
  int get hashCode => Object.hash(userId, followers);

  @override
  String toString() => 'FollowListArg($userId, followers: $followers)';
}

/// Valore di [followListProvider]: le pagine caricate finora, più il segnale
/// "il server ne ha altre". [hasMore] esiste perché la schermata possa dirlo
/// — una lista tagliata in silenzio accanto a un contatore vero è di nuovo
/// un numero che mente (fix round 1, rilievo 1).
class FollowListState {
  const FollowListState({required this.riders, required this.hasMore});

  final List<Profile> riders;
  final bool hasMore;

  static const FollowListState empty = FollowListState(riders: [], hasMore: false);
}

/// Le liste dietro i contatori "follower"/"seguiti" (N53), paginate col
/// cursore keyset delle RPC (E8.5b). `autoDispose` come
/// [profileCountsProvider]: uscendo dalla schermata le pagine si buttano,
/// riaprendola si rilegge invece di mostrare una lista ferma.
class FollowListNotifier extends AutoDisposeFamilyAsyncNotifier<FollowListState, FollowListArg> {
  FollowCursor? _cursor;

  /// `state` resta `AsyncData` per tutta la durata di un [loadMore] (la
  /// lista già caricata non deve sparire sotto le dita), quindi
  /// `state.isLoading` non distingue "sta caricando" da "fermo": ci pensa
  /// questo flag, che impedisce anche il doppio tap.
  bool _loadingMore = false;

  /// Un [loadMore] partito prima di un rebuild e atterrato dopo confronta la
  /// generazione e si arrende, invece di appendere una pagina vecchia sopra
  /// la lista appena riletta.
  int _generation = 0;

  Future<FollowPage> _fetch(ProfileRepository repo, FollowCursor? cursor) => arg.followers
      ? repo.followers(arg.userId, cursor: cursor)
      : repo.following(arg.userId, cursor: cursor);

  @override
  Future<FollowListState> build(FollowListArg arg) async {
    _generation++;
    _cursor = null;
    final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
    if (repo == null) return FollowListState.empty;
    final FollowPage page = await _fetch(repo, null);
    _cursor = page.nextCursor;
    return FollowListState(riders: page.riders, hasMore: page.hasMore);
  }

  /// Appende la pagina successiva. Ritorna `null` quando è andata bene (o
  /// quando non c'era nulla da fare), l'errore altrimenti: la schermata ne
  /// fa un toast senza buttare via le pagine già in mano all'utente.
  Future<Object?> loadMore() async {
    final FollowListState? current = state.valueOrNull;
    final FollowCursor? cursor = _cursor;
    if (_loadingMore || current == null || !current.hasMore || cursor == null) return null;
    final ProfileRepository? repo = ref.read(profileRepositoryProvider);
    if (repo == null) return null;
    final int generation = _generation;
    _loadingMore = true;
    try {
      final FollowPage page = await _fetch(repo, cursor);
      if (generation != _generation) return null;
      _cursor = page.nextCursor ?? _cursor;
      final FollowListState now = state.valueOrNull ?? current;
      // Dedup per id: un follow aggiunto fra una pagina e l'altra sposta il
      // confine e può ripresentare una riga già vista. Meglio saltarla che
      // disegnare due volte lo stesso rider.
      final Set<String> seen = {for (final Profile p in now.riders) p.id};
      state = AsyncData<FollowListState>(
        FollowListState(
          riders: [
            ...now.riders,
            for (final Profile p in page.riders)
              if (seen.add(p.id)) p,
          ],
          hasMore: page.hasMore,
        ),
      );
      return null;
    } catch (e, st) {
      KiteLog.w('profile', 'pagina successiva della lista follow fallita', error: e, stackTrace: st);
      return e;
    } finally {
      _loadingMore = false;
    }
  }
}

final followListProvider =
    AsyncNotifierProvider.autoDispose.family<FollowListNotifier, FollowListState, FollowListArg>(
      FollowListNotifier.new,
    );

Future<void> unblockAction(WidgetRef ref, String targetUserId) async {
  final ProfileRepository? repo = ref.read(profileRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.unblock(blockerId: userId, blockedId: targetUserId);
}

/// Registers a one-shot(ish), idempotent listener on [authUserProvider]:
/// the first time it emits a non-null user, pushes `displayName`/`level`/
/// `sports`/`home_spot` from local prefs into `profiles` (only filling
/// columns still `null` server-side — see
/// `ProfileRepository.pushOnboardingProfileIfNeeded`'s own doc comment).
/// A plain (non-autoDispose) [Provider] — once read once (via
/// `main.dart`'s post-frame callback, mirroring `syncServiceProvider`'s own
/// `_kickSync` wiring), it stays alive for the container's lifetime, so the
/// `ref.listen` registered here keeps firing on every subsequent auth
/// change too (harmless: the push itself is idempotent, a no-op once every
/// fillable field is already set).
final profileBootstrapProvider = Provider<void>((ref) {
  ref.listen<AsyncValue<User?>>(authUserProvider, (AsyncValue<User?>? previous, AsyncValue<User?> next) {
    final User? user = next.valueOrNull;
    if (user == null) return;
    final ProfileRepository? repo = ref.read(profileRepositoryProvider);
    if (repo == null) return;
    final KitePreferences prefs = ref.read(preferencesProvider);
    // N146: le prefs di onboarding sono di CHI ha fatto l'onboarding su
    // questo device, non del device. Senza questo gate un secondo account
    // (prestito del telefono, account di test) si ritrovava nome, livello,
    // sport e spot di casa di un altro rider spinti sul proprio profilo.
    final String? owner = prefs.onboardingOwnerUid;
    if (owner != null && owner != user.id) return;
    unawaited(() async {
      try {
        // L'owner si scrive PRIMA della push, non dopo: se la push fallisce
        // (login offline, 500) e l'owner restasse null, un secondo account
        // sullo stesso device passerebbe il gate qui sopra ed erediterebbe
        // nome, livello, sport e spot di casa di chi ha fatto l'onboarding
        // — cioè N146 riaperto sul percorso d'errore. Il retry dello stesso
        // utente non si perde: il gate lascia passare `owner == user.id` e
        // la push è idempotente, quindi riparte a ogni auth event.
        if (owner == null) await prefs.setOnboardingOwnerUid(user.id);
        // Best-effort — un errore di rete qui non deve mai far crashare
        // l'app (stesso spirito "no crash" di `main.dart`'s `_kickSync`);
        // `validHomeSpotId` guarda anche una pref home-spot legacy non-uuid
        // (`spot_repository.dart`) dal raggiungere la colonna FK uuid.
        final bool share = prefs.shareOnboardingProfile;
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
      } catch (e, st) {
        KiteLog.w('profile', 'push onboarding profilo fallito per ${user.id}', error: e, stackTrace: st);
      }
    }());
  });
});
