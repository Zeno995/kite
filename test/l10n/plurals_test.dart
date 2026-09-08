import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/leaderboard_providers.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/l10n_ext.dart';

void main() {
  final AppLocalizations it = lookupAppLocalizations(const Locale('it'));
  final AppLocalizations en = lookupAppLocalizations(const Locale('en'));

  group('ICU plurals have a real singular in both languages (N22)', () {
    test('spot members', () {
      expect(it.spotMembers(1), '1 MEMBRO');
      expect(it.spotMembers(840), '840 MEMBRI');
      expect(en.spotMembers(1), '1 MEMBER');
      expect(en.spotMembers(840), '840 MEMBERS');
    });
    test('history caption', () {
      // `hours` è già formattato con la sua unità (`formatHours`): sotto
      // l'ora la caption dice `45 MIN`, mai un `0 H` arrotondato (N189).
      expect(en.historyCaption(1, '2 H'), '1 SESSION · 2 H ON WATER');
      expect(en.historyCaption(214, '486 H'), '214 SESSIONS · 486 H ON WATER');
      expect(it.historyCaption(1, '2 H'), '1 SESSIONE · 2 H IN ACQUA');
      expect(en.historyCaption(1, '45 MIN'), '1 SESSION · 45 MIN ON WATER');
    });
    test('comments header', () {
      expect(en.postComments(1), '1 comment');
      expect(en.postComments(34), '34 comments');
      expect(it.postComments(1), '1 commento');
      expect(it.postComments(34), '34 commenti');
    });
    test('gear caption / leaderboard jumps / coach caption / session jumps', () {
      expect(en.gearCaption(1, '118 H'), '1 ITEM · 118 H TRACKED');
      expect(it.gearCaption(5, '118 H'), '5 ATTREZZI · 118 H TRACCIATE');
      expect(en.leaderboardJumps(1), '1 JUMP');
      expect(it.leaderboardJumps(12), '12 SALTI');
      expect(en.coachCaption(1, 1), '1 NEW INSIGHT FROM 1 SESSION');
      expect(en.coachCaption(3, 14), '3 NEW INSIGHTS FROM 14 SESSIONS');
      expect(en.sessionJumps(1), '1 JUMP');
      expect(it.sessionAllJumps(31), 'TUTTI I 31 SALTI');
      expect(it.sessionAllJumps(1), 'TUTTO 1 SALTO');
    });
  });

  group('enum labels come from the ARB, not enum.name (N29)', () {
    test('sport', () {
      expect(Sport.kite.label(en), 'KITE');
      expect(Sport.wing.label(it), 'WING');
    });
    test('leaderboard metric', () {
      expect(LeaderboardMetric.foilTime.label(en), 'FOIL TIME');
      expect(LeaderboardMetric.foilTime.label(it), 'TEMPO FOIL');
      expect(LeaderboardMetric.height.label(it), 'ALTEZZA');
    });
  });

  group('a11y labels are localized (N28)', () {
    test('back / more / send comment', () {
      expect(it.a11yBack, 'Indietro');
      expect(en.a11yBack, 'Back');
      expect(it.a11ySendComment, 'Invia commento');
      expect(it.a11ySendingComment, 'Invio in corso');
      expect(en.a11ySendingComment, 'Sending comment');
      expect(it.a11yJumpRow(2, '6.10'), 'Salto 2, 6.10 metri');
    });
  });
}
