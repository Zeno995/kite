/// S1 Onboarding (ui-spec §3 1.1-1.4 + §4: "4 steps · zero typing except
/// spot search · every step skippable except sport"). Rewritten in place by
/// the S1 screen-agent; class name below is frozen (referenced by
/// `router.dart`).
///
/// All 4 steps' selections live as local state here and only flow into
/// `preferencesProvider` once, at the very end ([_finish]) — matching the
/// flow's single completion moment (there's no reason to persist a
/// half-finished onboarding). Permission toggle *intent* has no field in the
/// frozen `KitePreferences` API (only `onboardingDone`/`sport`/`level`/
/// `homeSpot` setters exist there — see providers.dart), so those three
/// booleans stay purely local UI state: the real iOS permission requests
/// happen in the native layer already (per the S1 task brief), this screen
/// only needs to show and let the user shape their stated intent in-flow.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/mock/mock_data.dart';
import '../../../data/mock/mock_providers.dart';
import '../../../data/providers.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../shell/router.dart';
import 'step1_sport.dart';
import 'step2_level.dart';
import 'step3_home_spot.dart';
import 'step4_permissions.dart';

final class OnboardingFlow extends ConsumerStatefulWidget {
  const OnboardingFlow({super.key});

  @override
  ConsumerState<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends ConsumerState<OnboardingFlow> {
  /// 1-based, matches [StepIndicator.currentStep] (imported transitively via
  /// the step widgets).
  int _step = 1;

  /// `'wing'` per ui-spec §3 1.1's interaction note: "first selected item
  /// shown is Wingfoil" — the only step that isn't skippable ships with a
  /// selection already made, so `CONTINUE` is enabled from the first frame.
  String _sport = 'wing';

  /// Pre-selected per ui-spec §3 1.2 sample values ("Intermediate
  /// pre-selected").
  String _level = 'intermediate';

  /// Pre-selected per ui-spec §3 1.3 sample values (Lo Stagnone is "the
  /// pre-selected default", amber-highlighted).
  String _homeSpotId = mockSpotLoStagnone.id;

  /// Required for reliability (ui-spec §3 1.4) — not user-toggleable, so
  /// this never changes; kept `final` rather than mutable `State` field.
  final bool _locationOn = true;
  bool _notificationsOn = true;
  bool _healthOn = false;

  void _next() => setState(() => _step += 1);
  void _back() => setState(() => _step -= 1);

  Future<void> _finish() async {
    final KitePreferences prefs = ref.read(preferencesProvider);
    await prefs.setSport(_sport);
    await prefs.setLevel(_level);
    await prefs.setHomeSpot(_homeSpotId);
    await prefs.setOnboardingDone(true);
    if (!mounted) return;
    context.go(KiteRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kiteColors;
    switch (_step) {
      case 1:
        return SportStep(
          colors: colors,
          selectedSport: _sport,
          onSelect: (String v) => setState(() => _sport = v),
          onContinue: _next,
        );
      case 2:
        return LevelStep(
          colors: colors,
          selectedLevel: _level,
          onSelect: (String v) => setState(() => _level = v),
          onContinue: _next,
          onSkip: _next,
          onBack: _back,
        );
      case 3:
        final List<SpotInfo> spots = ref.watch(nearbySpotsProvider);
        return HomeSpotStep(
          colors: colors,
          spots: spots,
          selectedSpotId: _homeSpotId,
          onSelect: (String v) => setState(() => _homeSpotId = v),
          onContinue: _next,
          onSkip: _next,
          onBack: _back,
        );
      case 4:
      default:
        return PermissionsStep(
          colors: colors,
          locationOn: _locationOn,
          notificationsOn: _notificationsOn,
          healthOn: _healthOn,
          onNotificationsChanged: (bool v) =>
              setState(() => _notificationsOn = v),
          onHealthChanged: (bool v) => setState(() => _healthOn = v),
          onFinish: _finish,
          onBack: _back,
        );
    }
  }
}
