import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../fixtures/mock_supabase.dart';

/// Fake [ProfileApi] — no network, same technique
/// `test/data/feed_repository_test.dart`'s `FakeFeedApi` uses for [FeedApi].
class FakeProfileApi implements ProfileApi {
  final Map<String, Map<String, dynamic>> profiles = {};
  final Set<String> takenUsernames = {};
  final Set<String> bannedUsernames = {};

  /// (follower, followee) pairs.
  final Set<(String, String)> follows = {};

  final List<Map<String, dynamic>> reports = [];
  final Set<(String, String)> blocks = {};
  final List<String> callLog = [];

  /// Id dell'utente "autenticato" per [fetchMyProfile] — ogni test di
  /// questo file firma `u1`, come `realProfileOverrides` nei test di UI.
  String currentUserId = 'u1';

  /// userId passati a [removeAvatarObject].
  final List<String> removedAvatars = [];

  @override
  Future<Map<String, dynamic>?> fetchMyProfile() async {
    callLog.add('fetchMyProfile');
    final Map<String, dynamic>? row = profiles[currentUserId];
    return row == null ? null : Map<String, dynamic>.of(row);
  }

  @override
  Future<void> removeAvatarObject(String userId) async {
    callLog.add('removeAvatarObject:$userId');
    removedAvatars.add(userId);
  }

  @override
  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    callLog.add('fetchProfile:$userId');
    final Map<String, dynamic>? row = profiles[userId];
    return row == null ? null : Map<String, dynamic>.of(row);
  }

  @override
  Future<void> claimUsername({required String userId, required String username}) async {
    callLog.add('claimUsername:$userId:$username');
    if (bannedUsernames.contains(username)) {
      throw const ProfileUsernameRejectedException();
    }
    if (takenUsernames.contains(username)) {
      throw const ProfileUsernameConflictException();
    }
    takenUsernames.add(username);
    (profiles[userId] ??= {})['username'] = username;
  }

  /// `true` → ogni `updateProfile` lancia, come una push di onboarding fatta
  /// offline o contro un backend in errore.
  bool failUpdateProfile = false;

  @override
  Future<void> updateProfile(String userId, Map<String, dynamic> patch) async {
    callLog.add('updateProfile:$userId:${patch.keys.join(",")}');
    if (failUpdateProfile) {
      throw StateError('updateProfile fallita');
    }
    (profiles[userId] ??= {}).addAll(patch);
  }

  @override
  Future<String> uploadAvatarBytes({required String userId, required Uint8List bytes}) async {
    callLog.add('uploadAvatarBytes:$userId:${bytes.lengthInBytes}');
    return 'https://storage.test/avatars/$userId/avatar.jpg';
  }

  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async {
    callLog.add('fetchFollowCounts:$userId');
    return ProfileCounts(
      followers: follows.where((pair) => pair.$2 == userId).length,
      following: follows.where((pair) => pair.$1 == userId).length,
    );
  }

  @override
  Future<bool> isFollowing({required String followerId, required String followeeId}) async {
    return follows.contains((followerId, followeeId));
  }

  @override
  Future<void> follow({required String followerId, required String followeeId}) async {
    callLog.add('follow:$followerId:$followeeId');
    follows.add((followerId, followeeId));
  }

  @override
  Future<void> unfollow({required String followerId, required String followeeId}) async {
    callLog.add('unfollow:$followerId:$followeeId');
    follows.remove((followerId, followeeId));
  }

  @override
  Future<void> insertReport({
    required String reporterId,
    required String targetKind,
    required String targetId,
    required String reason,
  }) async {
    reports.add({
      'reporter_id': reporterId,
      'target_kind': targetKind,
      'target_id': targetId,
      'reason': reason,
    });
  }

  @override
  Future<void> block({required String blockerId, required String blockedId}) async {
    blocks.add((blockerId, blockedId));
  }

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

  /// `followed_at` di una coppia, quando un test vuole timestamp precisi
  /// (per esempio due follow a pari merito). Senza, se ne sintetizza uno
  /// dall'ordine di inserimento in [follows].
  final Map<(String, String), String> followedAt = {};

  String _followedAt((String, String) pair, int index) =>
      followedAt[pair] ?? DateTime.utc(2026).add(Duration(seconds: index)).toIso8601String();

  /// Righe piatte, come le restituisce la RPC `follow_followers` (E8.5b):
  /// ordinate per `(followed_at, id)` decrescente, tagliate a [limit], e
  /// riprese dal cursore composito quando c'è — il fake pagina come il
  /// server, o un test sulla paginazione proverebbe solo sé stesso.
  List<Map<String, dynamic>> _followRows(
    String userId, {
    required bool asFollowers,
    required int limit,
    FollowCursor? cursor,
  }) {
    final List<Map<String, dynamic>> rows = [];
    int index = 0;
    for (final (String, String) pair in follows) {
      final (String follower, String followee) = pair;
      final String at = _followedAt(pair, index++);
      final bool match = asFollowers ? followee == userId : follower == userId;
      if (!match) continue;
      final String other = asFollowers ? follower : followee;
      rows.add({...?profiles[other], 'id': other, 'followed_at': at});
    }
    rows.sort((Map<String, dynamic> a, Map<String, dynamic> b) {
      final int byTime = (b['followed_at'] as String).compareTo(a['followed_at'] as String);
      return byTime != 0 ? byTime : (b['id'] as String).compareTo(a['id'] as String);
    });
    final Iterable<Map<String, dynamic>> after = cursor == null
        ? rows
        : rows.where((Map<String, dynamic> r) {
            final int byTime = (r['followed_at'] as String).compareTo(cursor.followedAt);
            return byTime != 0 ? byTime < 0 : (r['id'] as String).compareTo(cursor.id) < 0;
          });
    return after.take(limit).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> fetchFollowers(
    String userId, {
    required int limit,
    FollowCursor? cursor,
  }) async {
    callLog.add('fetchFollowers:$userId:$limit:${cursor?.id ?? "-"}');
    return _followRows(userId, asFollowers: true, limit: limit, cursor: cursor);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchFollowing(
    String userId, {
    required int limit,
    FollowCursor? cursor,
  }) async {
    callLog.add('fetchFollowing:$userId:$limit:${cursor?.id ?? "-"}');
    return _followRows(userId, asFollowers: false, limit: limit, cursor: cursor);
  }
}

/// Fake che riproduce la sola cosa che conta di una RLS che rifiuta il
/// follow verso un utente bloccato, così come la vede il repository: la
/// [ProfileBlockedException] già tradotta da `SupabaseProfileApi.follow`
/// (il codice PostgREST `42501` non attraversa mai [ProfileApi], per lo
/// stesso motivo per cui un fake non importa mai `supabase_flutter`).
class _RlsDenyingProfileApi extends FakeProfileApi {
  @override
  Future<void> follow({required String followerId, required String followeeId}) async {
    throw const ProfileBlockedException();
  }
}

/// A synthetic in-memory JPEG — 800×800 filled with per-pixel random noise
/// (a flat fill would already compress trivially small at quality 90, never
/// exercising the quality-lowering loop). No binary asset committed to the
/// repo (contract: "un'immagine sintetica generata nel test").
Uint8List _noisyJpeg({int size = 800}) {
  final img.Image image = img.Image(width: size, height: size);
  final math = 2654435761; // xorshift-ish deterministic "random" seed multiplier.
  int seed = 12345;
  for (int y = 0; y < size; y++) {
    for (int x = 0; x < size; x++) {
      seed = (seed * math + 1) & 0xFFFFFFFF;
      final int r = (seed >> 16) & 0xFF;
      final int g = (seed >> 8) & 0xFF;
      final int b = seed & 0xFF;
      image.setPixelRgb(x, y, r, g, b);
    }
  }
  return img.encodeJpg(image, quality: 100);
}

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

/// Stessa seam minimale di `auth_repository_test.dart` /
/// `sync_resume_provider_test.dart` — uno `Stream<AuthState>` pilotabile,
/// nessun `GoTrueClient` reale.
class _FakeAuthClient implements AuthClient {
  @override
  User? currentUser;

  final StreamController<AuthState> _controller = StreamController<AuthState>.broadcast();

  void emit(AuthState state) => _controller.add(state);

  @override
  Stream<AuthState> get onAuthStateChange => _controller.stream;

  @override
  Future<void> signOut() async {}

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
  }) => throw UnimplementedError('not exercised by this test');

  Future<void> close() => _controller.close();
}

User _user(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

Session _session(User user) => Session(accessToken: 'test-access-token', tokenType: 'bearer', user: user);

void main() {
  group('compressAvatarBytes', () {
    test('resizes to max 512px on the long side', () {
      final Uint8List source = _noisyJpeg(size: 900);
      final Uint8List result = compressAvatarBytes(source);
      final img.Image decoded = img.decodeImage(result)!;
      expect(decoded.width, lessThanOrEqualTo(512));
      expect(decoded.height, lessThanOrEqualTo(512));
    });

    test('re-encodes under the 200KB budget even for a noisy source', () {
      final Uint8List source = _noisyJpeg(size: 900);
      final Uint8List result = compressAvatarBytes(source);
      expect(result.lengthInBytes, lessThanOrEqualTo(200 * 1024));
    });

    test('an image already small stays under budget without needing quality 20', () {
      final img.Image image = img.Image(width: 32, height: 32);
      img.fill(image, color: img.ColorRgb8(80, 120, 200));
      final Uint8List source = img.encodeJpg(image, quality: 100);
      final Uint8List result = compressAvatarBytes(source);
      expect(result.lengthInBytes, lessThanOrEqualTo(200 * 1024));
    });

    test('throws ProfileValidationException on undecodable bytes', () {
      expect(
        () => compressAvatarBytes(Uint8List.fromList([1, 2, 3, 4])),
        throwsA(isA<ProfileValidationException>()),
      );
    });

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
  });

  group('sportsArrayFromPref', () {
    test('maps every KitePreferences.sport value', () {
      expect(sportsArrayFromPref('kite'), ['kite']);
      expect(sportsArrayFromPref('wing'), ['wing']);
      expect(sportsArrayFromPref('both'), ['kite', 'wing']);
      expect(sportsArrayFromPref(null), isEmpty);
      expect(sportsArrayFromPref('garbage'), isEmpty);
    });
  });

  group('ProfileRepository.claimUsername', () {
    test('rejects an invalid format client-side without hitting the network', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await expectLater(
        () => repo.claimUsername(userId: 'u1', username: 'ab'), // too short
        throwsA(isA<ProfileValidationException>()),
      );
      expect(api.callLog, isEmpty);
    });

    test('maps a unique-violation conflict to the usernameTaken code', () async {
      final FakeProfileApi api = FakeProfileApi()..takenUsernames.add('taken');
      final ProfileRepository repo = ProfileRepository(api);

      try {
        await repo.claimUsername(userId: 'u1', username: 'taken');
        fail('expected ProfileValidationException');
      } on ProfileValidationException catch (e) {
        expect(e.code, ProfileErrorCode.usernameTaken);
      }
    });

    test('maps a banned-word CHECK violation to the usernameRejected code', () async {
      final FakeProfileApi api = FakeProfileApi()..bannedUsernames.add('admin123');
      final ProfileRepository repo = ProfileRepository(api);

      try {
        await repo.claimUsername(userId: 'u1', username: 'admin123');
        fail('expected ProfileValidationException');
      } on ProfileValidationException catch (e) {
        expect(e.code, ProfileErrorCode.usernameRejected);
      }
    });

    test('trims + lowercases before claiming', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await repo.claimUsername(userId: 'u1', username: '  RiderOne  ');

      expect(api.profiles['u1']!['username'], 'riderone');
    });
  });

  group('ProfileRepository.setDisplayName', () {
    test('rejects empty/too-long names client-side', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await expectLater(
        () => repo.setDisplayName(userId: 'u1', displayName: '   '),
        throwsA(isA<ProfileValidationException>()),
      );
      await expectLater(
        () => repo.setDisplayName(userId: 'u1', displayName: 'x' * 41),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(api.callLog, isEmpty);
    });

    test('trims and writes a valid name', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await repo.setDisplayName(userId: 'u1', displayName: '  Marco  ');

      expect(api.profiles['u1']!['display_name'], 'Marco');
    });
  });

  group('ProfileRepository.uploadAvatar', () {
    test('compresses, uploads, then writes a cache-busted avatar_url', () async {
      final FakeProfileApi api = FakeProfileApi();
      final DateTime fixedNow = DateTime.utc(2026, 8, 4, 12, 0, 0);
      final ProfileRepository repo = ProfileRepository(api, now: () => fixedNow);

      final String url = await repo.uploadAvatar(userId: 'u1', bytes: _noisyJpeg());

      expect(url, 'https://storage.test/avatars/u1/avatar.jpg?v=${fixedNow.millisecondsSinceEpoch}');
      expect(api.profiles['u1']!['avatar_url'], url);
      // What actually reached uploadAvatarBytes was already compressed —
      // proof this doesn't hand the raw picker bytes straight through.
      expect(
        api.callLog.any((l) => l.startsWith('uploadAvatarBytes:u1:')),
        isTrue,
      );
    });
  });

  group('ProfileRepository.follow/unfollow/counts', () {
    test('follow then unfollow toggles the underlying relation', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      expect(await repo.isFollowing(followerId: 'me', followeeId: 'them'), isFalse);

      await repo.follow(followerId: 'me', followeeId: 'them');
      expect(await repo.isFollowing(followerId: 'me', followeeId: 'them'), isTrue);

      await repo.unfollow(followerId: 'me', followeeId: 'them');
      expect(await repo.isFollowing(followerId: 'me', followeeId: 'them'), isFalse);
    });

    test('follow verso un utente bloccato: ProfileBlockedException arriva al chiamante (N121)', () async {
      final _RlsDenyingProfileApi api = _RlsDenyingProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await expectLater(
        repo.follow(followerId: 'me', followeeId: 'marco'),
        throwsA(isA<ProfileBlockedException>()),
      );
    });

    test('counts reflect real followers/following tallies', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await repo.follow(followerId: 'a', followeeId: 'target');
      await repo.follow(followerId: 'b', followeeId: 'target');
      await repo.follow(followerId: 'target', followeeId: 'c');

      final ProfileCounts counts = await repo.counts('target');
      expect(counts.followers, 2);
      expect(counts.following, 1);
    });
  });

  group('ProfileRepository.report/block', () {
    test('rejects an invalid target kind/reason client-side', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await expectLater(
        () => repo.report(reporterId: 'me', targetKind: 'garbage', targetId: 'x', reason: 'spam'),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(api.reports, isEmpty);
    });

    test('a valid report reaches the api unchanged', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await repo.report(reporterId: 'me', targetKind: 'comment', targetId: 'c1', reason: 'abuse');

      expect(api.reports.single, {
        'reporter_id': 'me',
        'target_kind': 'comment',
        'target_id': 'c1',
        'reason': 'abuse',
      });
    });

    test('block reaches the api', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await repo.block(blockerId: 'me', blockedId: 'them');

      expect(api.blocks, contains(('me', 'them')));
    });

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
  });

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
      expect((await repo.followers('u2')).riders.map((Profile p) => p.id).toSet(), {'u1', 'me'});
      expect((await repo.following('u1')).riders.single.id, 'u2');
    });
  });

  group('liste follower/seguiti via RPC mediata (E8.5b)', () {
    test('followers: RPC follow_followers con user id e limite, righe mappate in Profile', () async {
      final MockSupabase mock = MockSupabase(
        (_) => jsonRows([
          {
            'id': 'u1',
            'username': 'marco',
            'display_name': 'Marco Fadda',
            'avatar_url': null,
            'followed_at': '2026-09-01T10:00:00+00:00',
          },
          {
            'id': 'u2',
            'username': 'sofia',
            'display_name': null,
            'avatar_url': 'https://cdn.test/sofia.jpg',
            'followed_at': '2026-08-30T09:00:00+00:00',
          },
        ]),
      );
      addTearDown(mock.dispose);

      final FollowPage page =
          await ProfileRepository(SupabaseProfileApi(mock.client)).followers('target');
      final List<Profile> riders = page.riders;

      // La lista non è più vuota accanto a un contatore vero (E8.5 aveva
      // reso `follows` illeggibile a un terzo).
      expect(riders.map((Profile p) => p.id), ['u1', 'u2']);
      expect(riders.first.displayName, 'Marco Fadda');
      expect(riders.last.avatarUrl, 'https://cdn.test/sofia.jpg');
      expect(mock.requests, hasLength(1));
      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/rest/v1/rpc/follow_followers');
      expect(req.json, {
        'p_user_id': 'target',
        'p_limit': kFollowListPageSize,
        'p_cursor': null,
        'p_cursor_id': null,
      });
      // Due righe su una pagina da 50: il server non l'ha riempita, non c'è
      // altro da chiedere.
      expect(page.hasMore, isFalse);
      expect(page.nextCursor, const FollowCursor(followedAt: '2026-08-30T09:00:00+00:00', id: 'u2'));
    });

    test('following: RPC follow_following con lo stesso contratto', () async {
      final MockSupabase mock = MockSupabase(
        (_) => jsonRows([
          {
            'id': 'u3',
            'username': 'luca',
            'display_name': 'Luca',
            'avatar_url': null,
            'followed_at': '2026-09-02T08:00:00+00:00',
          },
        ]),
      );
      addTearDown(mock.dispose);

      final List<Profile> riders =
          (await ProfileRepository(SupabaseProfileApi(mock.client)).following('target')).riders;

      expect(riders.single.id, 'u3');
      expect(riders.single.username, 'luca');
      final CapturedRequest req = mock.single;
      expect(req.url.path, '/rest/v1/rpc/follow_following');
      expect(req.json, {
        'p_user_id': 'target',
        'p_limit': kFollowListPageSize,
        'p_cursor': null,
        'p_cursor_id': null,
      });
    });

    test(
      'pagina piena ⇒ hasMore, e la successiva porta il cursore composito '
      '(fix round 1, rilievo 1)',
      () async {
        // Prima pagina piena, seconda con una riga sola: la lista non si
        // ferma in silenzio al tetto di pagina accanto a un contatore più
        // grande.
        final MockSupabase mock = MockSupabase((CapturedRequest req) {
          final int page = req.json['p_cursor'] == null ? 1 : 2;
          return jsonRows(
            page == 1
                ? [
                    for (int i = 0; i < kFollowListPageSize; i++)
                      {
                        'id': 'u$i',
                        'username': 'rider$i',
                        'display_name': null,
                        'avatar_url': null,
                        'followed_at': '2026-09-01T10:00:00+00:00',
                      },
                  ]
                : [
                    {
                      'id': 'last',
                      'username': 'ultimo',
                      'display_name': null,
                      'avatar_url': null,
                      'followed_at': '2026-08-01T10:00:00+00:00',
                    },
                  ],
          );
        });
        addTearDown(mock.dispose);
        final ProfileRepository repo = ProfileRepository(SupabaseProfileApi(mock.client));

        final FollowPage first = await repo.followers('target');
        expect(first.riders, hasLength(kFollowListPageSize));
        expect(first.hasMore, isTrue, reason: 'la pagina è piena: il server ne ha altre');
        // Tutte le righe hanno lo stesso `followed_at`: senza l'id nel
        // cursore la pagina successiva salterebbe il resto del gruppo.
        expect(
          first.nextCursor,
          FollowCursor(followedAt: '2026-09-01T10:00:00+00:00', id: 'u${kFollowListPageSize - 1}'),
        );

        final FollowPage second = await repo.followers('target', cursor: first.nextCursor);
        expect(second.riders.single.id, 'last');
        expect(second.hasMore, isFalse);
        expect(mock.requests, hasLength(2));
        expect(mock.requests.last.json, {
          'p_user_id': 'target',
          'p_limit': kFollowListPageSize,
          'p_cursor': '2026-09-01T10:00:00+00:00',
          'p_cursor_id': 'u${kFollowListPageSize - 1}',
        });
      },
    );

    test('il client non chiede mai più del tetto server (fix round 1, rilievo 1)', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await ProfileRepository(SupabaseProfileApi(mock.client)).followers('target', limit: 5000);

      // Chiedere 5000 con un tetto server a 200 significherebbe "pagina mai
      // piena" ⇒ `hasMore` sempre falso ⇒ lista tagliata in silenzio.
      expect(mock.single.json['p_limit'], kFollowListServerMaxPageSize);
    });

    test('una RPC in errore esce come eccezione, non come lista vuota', () async {
      final MockSupabase mock = MockSupabase(
        (_) => http.Response(
          jsonEncode({'code': '57014', 'message': 'canceling statement due to statement timeout'}),
          500,
          headers: const {'content-type': 'application/json'},
        ),
      );
      addTearDown(mock.dispose);

      final ProfileRepository repo = ProfileRepository(SupabaseProfileApi(mock.client));
      await expectLater(repo.followers('target'), throwsA(isA<PostgrestException>()));
      await expectLater(repo.following('target'), throwsA(isA<PostgrestException>()));
    });
  });

  group('ProfileRepository.pushOnboardingProfileIfNeeded', () {
    test('fills every null column from prefs on a fresh profile', () async {
      final FakeProfileApi api = FakeProfileApi()..profiles['u1'] = {'id': 'u1'};
      final ProfileRepository repo = ProfileRepository(api);

      await repo.pushOnboardingProfileIfNeeded(
        userId: 'u1',
        displayName: 'Marco',
        level: 'intermediate',
        sports: ['wing'],
        homeSpotId: 'spot-1',
      );

      expect(api.profiles['u1']!['display_name'], 'Marco');
      expect(api.profiles['u1']!['level'], 'intermediate');
      expect(api.profiles['u1']!['sports'], ['wing']);
      expect(api.profiles['u1']!['home_spot_id'], 'spot-1');
    });

    test('never overwrites a field that is already set server-side', () async {
      final FakeProfileApi api = FakeProfileApi()
        ..profiles['u1'] = {
          'id': 'u1',
          'display_name': 'Already Set',
          'level': 'advanced',
          'sports': ['kite'],
          'home_spot_id': 'existing-spot',
        };
      final ProfileRepository repo = ProfileRepository(api);

      await repo.pushOnboardingProfileIfNeeded(
        userId: 'u1',
        displayName: 'New Name',
        level: 'learning',
        sports: ['wing'],
        homeSpotId: 'new-spot',
      );

      expect(api.profiles['u1']!['display_name'], 'Already Set');
      expect(api.profiles['u1']!['level'], 'advanced');
      expect(api.profiles['u1']!['sports'], ['kite']);
      expect(api.profiles['u1']!['home_spot_id'], 'existing-spot');
      // No write at all — the whole patch was empty.
      expect(api.callLog.any((l) => l.startsWith('updateProfile:u1:')), isFalse);
    });

    test('a second call after the first fill is a true no-op (idempotent)', () async {
      final FakeProfileApi api = FakeProfileApi()..profiles['u1'] = {'id': 'u1'};
      final ProfileRepository repo = ProfileRepository(api);

      await repo.pushOnboardingProfileIfNeeded(userId: 'u1', displayName: 'Marco');
      final int callsAfterFirst = api.callLog.where((l) => l.startsWith('updateProfile:')).length;

      await repo.pushOnboardingProfileIfNeeded(userId: 'u1', displayName: 'Someone Else');

      final int callsAfterSecond = api.callLog.where((l) => l.startsWith('updateProfile:')).length;
      expect(callsAfterSecond, callsAfterFirst);
      expect(api.profiles['u1']!['display_name'], 'Marco');
    });

    test('no-op when the profile row does not exist', () async {
      final FakeProfileApi api = FakeProfileApi();
      final ProfileRepository repo = ProfileRepository(api);

      await repo.pushOnboardingProfileIfNeeded(userId: 'ghost', displayName: 'X');

      expect(api.profiles, isEmpty);
    });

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
  });

  group('ProfileRepository.fetchProfile', () {
    test('null for an unknown user', () async {
      final ProfileRepository repo = ProfileRepository(FakeProfileApi());
      expect(await repo.fetchProfile('does-not-exist'), isNull);
    });

    test('displayLabel prefers display_name, falls back to username, then Rider', () async {
      final FakeProfileApi api = FakeProfileApi()
        ..profiles['a'] = {'id': 'a', 'display_name': 'Marco', 'username': 'marcof'}
        ..profiles['b'] = {'id': 'b', 'display_name': null, 'username': 'sofiam'}
        ..profiles['c'] = {'id': 'c', 'display_name': null, 'username': null};
      final ProfileRepository repo = ProfileRepository(api);

      expect((await repo.fetchProfile('a'))!.displayLabel, 'Marco');
      expect((await repo.fetchProfile('b'))!.displayLabel, 'sofiam');
      expect((await repo.fetchProfile('c'))!.displayLabel, 'Rider');
    });
  });

  group('profileBootstrapProvider (owner delle prefs di onboarding — N146)', () {
    test('spinge le prefs solo per il primo utente del device (N146)', () async {
      SharedPreferences.setMockInitialValues({'pref_display_name': 'Enzo', 'pref_level': 'intermediate'});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
      final FakeProfileApi api = FakeProfileApi()
        ..profiles['user-A'] = {'id': 'user-A', 'display_name': null, 'level': null, 'sports': <String>[], 'home_spot_id': null}
        ..profiles['user-B'] = {'id': 'user-B', 'display_name': null, 'level': null, 'sports': <String>[], 'home_spot_id': null};
      final _FakeAuthClient auth = _FakeAuthClient();
      addTearDown(auth.close);
      final ProviderContainer container = ProviderContainer(
        overrides: [
          preferencesProvider.overrideWithValue(prefs),
          profileRepositoryProvider.overrideWithValue(ProfileRepository(api)),
          authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(auth)),
        ],
      );
      addTearDown(container.dispose);
      container.read(profileBootstrapProvider);

      // `currentUserId` segue la sessione: da E8.6 la push legge il proprio
      // profilo dalla RPC `get_my_profile`, che sul server è `auth.uid()`.
      api.currentUserId = 'user-A';
      auth.emit(AuthState(AuthChangeEvent.signedIn, _session(_user('user-A'))));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(api.profiles['user-A']!['display_name'], 'Enzo');
      expect(prefs.onboardingOwnerUid, 'user-A');

      api.currentUserId = 'user-B';
      auth.emit(AuthState(AuthChangeEvent.signedIn, _session(_user('user-B'))));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      // Le prefs di onboarding appartengono a user-A: un secondo account
      // sullo stesso device non le eredita.
      expect(api.profiles['user-B']!['display_name'], isNull);
    });

    test('push fallita: l\'owner è comunque user-A, user-B non eredita le prefs (N146)', () async {
      SharedPreferences.setMockInitialValues({'pref_display_name': 'Enzo', 'pref_level': 'intermediate'});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
      final FakeProfileApi api = FakeProfileApi()
        ..failUpdateProfile = true
        ..profiles['user-A'] = {'id': 'user-A', 'display_name': null, 'level': null, 'sports': <String>[], 'home_spot_id': null}
        ..profiles['user-B'] = {'id': 'user-B', 'display_name': null, 'level': null, 'sports': <String>[], 'home_spot_id': null};
      final _FakeAuthClient auth = _FakeAuthClient();
      addTearDown(auth.close);
      final ProviderContainer container = ProviderContainer(
        overrides: [
          preferencesProvider.overrideWithValue(prefs),
          profileRepositoryProvider.overrideWithValue(ProfileRepository(api)),
          authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(auth)),
        ],
      );
      addTearDown(container.dispose);
      container.read(profileBootstrapProvider);

      // user-A logga con la rete giù: la push fallisce.
      api.currentUserId = 'user-A';
      auth.emit(AuthState(AuthChangeEvent.signedIn, _session(_user('user-A'))));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(api.profiles['user-A']!['display_name'], isNull);
      // L'owner si scrive prima della push, quindi il percorso d'errore non
      // lascia le prefs di user-A adottabili da chiunque.
      expect(prefs.onboardingOwnerUid, 'user-A');

      // Rete di nuovo su, ma a loggarsi è un altro account.
      api.failUpdateProfile = false;
      api.currentUserId = 'user-B';
      auth.emit(AuthState(AuthChangeEvent.signedIn, _session(_user('user-B'))));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(api.profiles['user-B']!['display_name'], isNull);

      // Lo stesso user-A invece riprova: il gate lascia passare
      // `owner == user.id` e la push è idempotente.
      api.currentUserId = 'user-A';
      auth.emit(AuthState(AuthChangeEvent.signedIn, _session(_user('user-A'))));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(api.profiles['user-A']!['display_name'], 'Enzo');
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
  });

  group('provider del profilo — errori e round trip (E1.13)', () {
    test('profileCountsProvider propaga l\'errore invece di cacheare 0/0 (N310)', () async {
      final _ThrowingProfileApi api = _ThrowingProfileApi();
      final ProviderContainer container = ProviderContainer(
        overrides: [profileRepositoryProvider.overrideWithValue(ProfileRepository(api))],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(profileCountsProvider('me').future),
        throwsA(isA<SocketExceptionStub>()),
      );
      // E resta un errore anche alla seconda lettura: nessun 0/0 in cache.
      await expectLater(
        container.read(profileCountsProvider('me').future),
        throwsA(isA<SocketExceptionStub>()),
      );
    });

    test('counts passa da un solo round trip (RPC follow_counts_visible, N249)', () async {
      final FakeProfileApi api = FakeProfileApi()
        ..follows.addAll(<(String, String)>{('a', 'u1'), ('b', 'u1'), ('u1', 'c')});
      final ProfileRepository repo = ProfileRepository(api);

      final ProfileCounts counts = await repo.counts('u1');

      expect(counts.followers, 2);
      expect(counts.following, 1);
      expect(api.callLog.where((String c) => c.startsWith('fetchFollowCounts')), hasLength(1));
    });
  });

  group('ProfileRepository.uploadAvatar — compressione fuori dalla UI (A72)', () {
    test('la compressione passa dal seam iniettabile e riceve i byte grezzi', () async {
      final FakeProfileApi api = FakeProfileApi();
      final List<int> seen = [];
      final ProfileRepository repo = ProfileRepository(
        api,
        now: () => DateTime.utc(2026, 8, 4),
        compressAvatar: (Uint8List bytes) async {
          seen.add(bytes.lengthInBytes);
          return Uint8List.fromList(const [1, 2, 3]);
        },
      );

      await repo.uploadAvatar(userId: 'u1', bytes: _noisyJpeg());

      expect(seen, hasLength(1));
      expect(seen.single, greaterThan(1000));
      // Sull'API arrivano i byte compressi, non i grezzi.
      expect(api.callLog, contains('uploadAvatarBytes:u1:3'));
    });

    test('rifiuta un sorgente oltre kMaxAvatarSourceBytes senza decodificarlo', () async {
      final FakeProfileApi api = FakeProfileApi();
      var compressed = false;
      final ProfileRepository repo = ProfileRepository(
        api,
        compressAvatar: (Uint8List bytes) async {
          compressed = true;
          return bytes;
        },
      );

      await expectLater(
        () => repo.uploadAvatar(
          userId: 'u1',
          bytes: Uint8List(kMaxAvatarSourceBytes + 1),
        ),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(compressed, isFalse);
      expect(api.callLog, isEmpty);
    });
  });

  group('profilo proprio e rimozione avatar (E8.6)', () {
    test('fetchMyProfile passa dalla RPC e restituisce le colonne private', () async {
      final FakeProfileApi api = FakeProfileApi()
        ..profiles['u1'] = {
          'id': 'u1',
          'username': 'riderone',
          'home_spot_id': 'spot-1',
          'level': 'intermediate',
          'sports': ['kite'],
        };
      final ProfileRepository repo = ProfileRepository(api);

      final Profile? me = await repo.fetchMyProfile();

      expect(me!.homeSpotId, 'spot-1');
      expect(me.level, 'intermediate');
      expect(me.sports, ['kite']);
      expect(api.callLog, contains('fetchMyProfile'));
    });

    test('fetchProfile di un altro rider non porta più le colonne private', () async {
      // La riga che il server restituisce ora ha solo le colonne pubbliche.
      final FakeProfileApi api = FakeProfileApi()
        ..profiles['other'] = {'id': 'other', 'username': 'sofia', 'display_name': 'Sofia'};
      final ProfileRepository repo = ProfileRepository(api);

      final Profile? other = await repo.fetchProfile('other');

      expect(other!.displayLabel, 'Sofia');
      expect(other.homeSpotId, isNull);
      expect(other.level, isNull);
      expect(other.sports, isEmpty);
    });

    test('removeAvatar cancella il file e poi azzera avatar_url (N252)', () async {
      final FakeProfileApi api = FakeProfileApi()
        ..profiles['u1'] = {'id': 'u1', 'avatar_url': 'https://storage.test/avatars/u1/avatar.jpg?v=1'};
      final ProfileRepository repo = ProfileRepository(api);

      await repo.removeAvatar('u1');

      expect(api.removedAvatars, ['u1']);
      expect(api.profiles['u1']!['avatar_url'], isNull);
      // L'ordine conta: prima il file, poi la colonna.
      expect(
        api.callLog.indexOf('removeAvatarObject:u1') <
            api.callLog.indexOf('updateProfile:u1:avatar_url'),
        isTrue,
      );
    });

    test('se la remove fallisce, avatar_url resta puntato al file esistente', () async {
      final _FailingRemoveApi api = _FailingRemoveApi()
        ..profiles['u1'] = {'id': 'u1', 'avatar_url': 'https://storage.test/avatars/u1/avatar.jpg'};
      final ProfileRepository repo = ProfileRepository(api);

      await expectLater(repo.removeAvatar('u1'), throwsA(isA<Exception>()));
      expect(api.profiles['u1']!['avatar_url'], 'https://storage.test/avatars/u1/avatar.jpg');
    });
  });

}

/// Ogni lettura fallisce — usata per verificare che i provider non
/// trasformino un errore transitorio in un valore finto cacheato.
class _ThrowingProfileApi extends FakeProfileApi {
  @override
  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    callLog.add('fetchProfile:$userId');
    throw const SocketExceptionStub();
  }

  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async =>
      throw const SocketExceptionStub();
}

/// `FakeProfileApi` (riga 8) implementa `ProfileApi` con metodi concreti:
/// `extends` funziona senza modifiche al file esistente.

class SocketExceptionStub implements Exception {
  const SocketExceptionStub();
  @override
  String toString() => 'rete non disponibile';
}

/// Lo Storage rifiuta la remove: `avatar_url` non deve essere azzerata,
/// altrimenti il profilo mostrerebbe un buco con il file ancora scaricabile
/// all'URL noto.
class _FailingRemoveApi extends FakeProfileApi {
  @override
  Future<void> removeAvatarObject(String userId) async => throw Exception('storage down');
}
