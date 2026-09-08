import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/feed_repository.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/l10n_ext.dart';

void main() {
  final AppLocalizations it = lookupAppLocalizations(const Locale('it'));
  final AppLocalizations en = lookupAppLocalizations(const Locale('en'));
  final DateTime now = DateTime.utc(2026, 9, 4, 12, 0);

  group('timeAgo — mono caption, plural-aware', () {
    test('under a minute', () {
      expect(en.timeAgo(now.subtract(const Duration(seconds: 10)), now), 'NOW');
      expect(it.timeAgo(now.subtract(const Duration(seconds: 10)), now), 'ORA');
    });
    test('minutes/hours/days/weeks', () {
      expect(en.timeAgo(now.subtract(const Duration(minutes: 45)), now), '45M AGO');
      expect(en.timeAgo(now.subtract(const Duration(hours: 2)), now), '2H AGO');
      expect(en.timeAgo(now.subtract(const Duration(days: 3)), now), '3D AGO');
      expect(en.timeAgo(now.subtract(const Duration(days: 15)), now), '2W AGO');
      expect(it.timeAgo(now.subtract(const Duration(minutes: 45)), now), '45 MIN FA');
      expect(it.timeAgo(now.subtract(const Duration(hours: 1)), now), '1 ORA FA');
      expect(it.timeAgo(now.subtract(const Duration(hours: 2)), now), '2 ORE FA');
      expect(it.timeAgo(now.subtract(const Duration(days: 1)), now), '1 GIORNO FA');
      expect(it.timeAgo(now.subtract(const Duration(days: 3)), now), '3 GIORNI FA');
      expect(it.timeAgo(now.subtract(const Duration(days: 15)), now), '2 SETT FA');
    });
  });

  group('relativeDay (Home last-session badge)', () {
    test('today / yesterday / n days', () {
      expect(en.relativeDay(now, now), 'TODAY');
      expect(en.relativeDay(now.subtract(const Duration(days: 1)), now), 'YESTERDAY');
      expect(en.relativeDay(now.subtract(const Duration(days: 4)), now), '4 DAYS AGO');
      expect(it.relativeDay(now, now), 'OGGI');
      expect(it.relativeDay(now.subtract(const Duration(days: 1)), now), 'IERI');
      expect(it.relativeDay(now.subtract(const Duration(days: 4)), now), '4 GIORNI FA');
    });
  });

  test('duration is locale-independent mono (2H04)', () {
    expect(en.duration(7440), '2H04');
    expect(it.duration(7440), '2H04');
  });

  group('error codes map to localized copy', () {
    test('feed', () {
      expect(it.feedError(FeedErrorCode.commentLength), 'Il commento deve avere tra 1 e 500 caratteri.');
      expect(en.feedError(FeedErrorCode.commentLength), 'Comments must be 1 to 500 characters.');
      expect(en.feedError(FeedErrorCode.moderated), 'That language isn’t allowed.');
    });
    test('profile', () {
      expect(it.profileError(ProfileErrorCode.usernameTaken), 'Nome già in uso');
      expect(en.profileError(ProfileErrorCode.usernameTaken), 'Username already taken');
      expect(en.profileError(ProfileErrorCode.usernameFormat),
          'Invalid username — 3-20 characters, lowercase letters, digits, underscore.');
    });
  });
}
