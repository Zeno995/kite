/// S1 Onboarding (ui-spec §3 1.1-1.4 + §4: "4 steps · zero typing except
/// spot search · every step skippable except sport"). Rewritten in place by
/// the S1 screen-agent; class name below is frozen (referenced by
/// `router.dart`).
///
/// All 4 steps' selections live as local state here and only flow into
/// `preferencesProvider` once, at the very end ([_finish]) — matching the
/// flow's single completion moment (there's no reason to persist a
/// half-finished onboarding). Step 4 (A70/N242) shows no permission toggles
/// at all: the iPhone app never calls a platform permission API, so there
/// is no user intent to persist here — the two real prompts (CoreLocation
/// when-in-use, HealthKit workout) are raised by the Watch app itself at
/// the first session start.
///
/// Step 3 (home spot) is real search as of T11 — no more pre-selected mock
/// default: [_homeSpotId] starts `null` and only [prefs.setHomeSpot] gets
/// called at all if the user actually picked a search result (T11 contract:
/// "si può proseguire senza spot", via SKIP).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/providers.dart';
import '../../../platform/host_platform.dart';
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

  /// `null` — nothing picked yet (T11: real search replaces the old
  /// pre-selected mock "nearby" default; the user searches and picks, or
  /// SKIPs entirely).
  String? _homeSpotId;

  /// T12 — `KitePreferences.displayName`, only written in [_finish] if
  /// non-empty (contract: field is optional, never forces a name).
  String _displayName = '';

  void _next() => setState(() => _step += 1);
  void _back() => setState(() => _step -= 1);

  Future<void> _finish() async {
    final KitePreferences prefs = ref.read(preferencesProvider);
    await prefs.setSport(_sport);
    await prefs.setLevel(_level);
    // `null` — the user SKIPped step 3 without picking a search result —
    // leaves the pref unset entirely, never writes a placeholder id.
    final String? homeSpotId = _homeSpotId;
    if (homeSpotId != null) await prefs.setHomeSpot(homeSpotId);
    // T12 — name is optional, never forced. No permission prefs to write
    // (A70/N242): the iPhone app requests nothing itself.
    final String trimmedName = _displayName.trim();
    if (trimmedName.isNotEmpty) await prefs.setDisplayName(trimmedName);
    await prefs.setOnboardingDone(true);
    if (!mounted) return;
    context.go(KiteRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kiteColors;
    // Una sola lettura per l'intero flusso: gli step restano StatelessWidget
    // e un test li pompa nelle due varianti senza ProviderScope (N214).
    final bool hasWatch = ref.watch(hostPlatformProvider).isIos;
    final Widget step = switch (_step) {
      1 => SportStep(
        colors: colors,
        hasWatch: hasWatch,
        selectedSport: _sport,
        onSelect: (String v) => setState(() => _sport = v),
        onContinue: _next,
      ),
      2 => LevelStep(
        colors: colors,
        selectedLevel: _level,
        onSelect: (String v) => setState(() => _level = v),
        onContinue: _next,
        onSkip: _next,
        onBack: _back,
      ),
      3 => HomeSpotStep(
        colors: colors,
        selectedSpotId: _homeSpotId,
        onSelect: (String? v) => setState(() => _homeSpotId = v),
        onContinue: _next,
        // N113 — "prosegui senza" deve davvero scartare: sia il link SKIP
        // sia la CTA "Continue without one" passano di qui, e `_finish`
        // scriverebbe altrimenti lo spot toccato per sbaglio.
        onSkip: () => setState(() {
          _homeSpotId = null;
          _step += 1;
        }),
        onBack: _back,
      ),
      _ => PermissionsStep(
        colors: colors,
        hasWatch: hasWatch,
        displayName: _displayName,
        onDisplayNameChanged: (String v) => _displayName = v,
        onFinish: _finish,
        onBack: _back,
      ),
    };
    // N75: il back di sistema (Android, gesto iOS) torna allo step
    // precedente invece di chiudere l'app e perdere lo stato locale.
    return PopScope(
      canPop: _step == 1,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) _back();
      },
      child: step,
    );
  }
}
