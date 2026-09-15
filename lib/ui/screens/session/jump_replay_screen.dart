/// S4 Jump replay (ui-spec §3 3.2 "scrubbable, full-bleed" + §1.7 Motion —
/// this screen literally *is* the full 1400ms jump-replay timeline the spec
/// describes). Class name + constructor signature frozen (referenced by
/// `router.dart`, route `/session/:id/replay/:jumpIndex`).
///
/// REAL — same jump telemetry as 3.1 Session detail
/// (`sessionDetailProvider`/`sessionsStreamProvider`,
/// `data/session_providers.dart`), rendered full-bleed/immersive for a
/// single jump. Grade thresholds/colour shared with 3.1 via `jump_grade.dart`
/// (extracted out of `session_detail_screen.dart` so neither screen
/// duplicates the A/B/C rule).
///
/// Motion (ui-spec §1.7, "Jump replay — 1400ms total"):
/// - 0–120ms: POP tick snaps in, water baseline draws left→right.
/// - 120–900ms: altitude arc traces at the jump's real time-scale; the
///   giant numeral counts up via *direct value interpolation* rendered with
///   tabular figures — never a rolling-odometer digit animation.
/// - 900–1100ms: apex dot/callout settle; the shaded area under the arc
///   fades in behind it at 24% opacity.
/// - 1100–1400ms: the landing grade fades in; a red impact spike is drawn
///   at the landing point when the grade is C.
/// Every phase eases with [kiteCurve] — "instruments don't bounce", no
/// springs anywhere. After the entrance completes, the same arc-draw
/// fraction is driven interactively by the scrub track / transport row
/// instead (frame-by-frame replay), per the screen's own scrub interaction.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/session_providers.dart';
import '../../../domain/jump.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/grade_badge.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/metric_tile.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/tolerance_note.dart';
import '../../shell/router.dart';
import 'jump_grade.dart';
import 'jump_stats.dart';

final class JumpReplayScreen extends ConsumerStatefulWidget {
  const JumpReplayScreen({
    super.key,
    required this.sessionId,
    required this.jumpIndex,
  });

  final String sessionId;
  final int jumpIndex;

  @override
  ConsumerState<JumpReplayScreen> createState() => _JumpReplayScreenState();
}

class _JumpReplayScreenState extends ConsumerState<JumpReplayScreen>
    with TickerProviderStateMixin {
  static const List<double> _playRates = [0.25, 0.5, 1.0];

  /// "step = ~1/30 of airtime" (task brief).
  static const double _stepFraction = 1 / 30;

  late final AnimationController _entrance;
  late final Animation<double> _waterLine;
  late final Animation<double> _arcReveal;
  late final Animation<double> _bandFade;
  late final Animation<double> _gradeFade;

  /// New-PB motion (ui-spec §1.7 "New Personal Best") — a second, separate
  /// 800ms one-shot controller, started only once (via [_maybeStartPbSweep])
  /// after [_entrance] has fully settled and only when this jump is a PB.
  /// Never repeats on subsequent rebuilds/scrubs.
  late final AnimationController _pbSweep;
  late final Animation<double> _pbSweepLine;
  late final Animation<double> _pbFadeStrike;
  late final Animation<double> _pbLabelType;
  bool _pbSweepStarted = false;

  /// Latest `isPb` seen in [_buildBody] — read by [_maybeStartPbSweep] (an
  /// [AnimationStatus] listener, which has no access to the current build's
  /// locals) to decide whether the entrance completing should also kick off
  /// the PB sweep.
  bool _isPbCache = false;

  AnimationController? _playback;

  /// 0..1 fraction of the jump's airtime — drives the arc-draw fraction and
  /// the elapsed-time label once the entrance reveal has finished. Defaults
  /// to fully-drawn (1.0), continuous with where the entrance timeline
  /// leaves the arc (fully traced at 900ms, held through 1400ms).
  ///
  /// `ValueNotifier` e non `setState`: i tick devono ridisegnare solo
  /// numerale, arco e riga di trasporto, non l'intera schermata (N255).
  final ValueNotifier<double> _scrub = ValueNotifier<double>(1.0);
  final ValueNotifier<bool> _playing = ValueNotifier<bool>(false);
  final ValueNotifier<int> _rate = ValueNotifier<int>(0);

  /// Le tre sole isole che un tick può toccare: il palco (numerale + arco),
  /// la riga di trasporto, e la riga stats (solo l'entrance).
  late final Listenable _stage = Listenable.merge([_entrance, _pbSweep, _scrub]);
  late final Listenable _transport = Listenable.merge([_scrub, _playing, _rate]);

  /// N289 — `MediaQuery.disableAnimationsOf` / `accessibleNavigationOf`,
  /// letti in [didChangeDependencies] (in `initState` il context non ha
  /// ancora un MediaQuery).
  bool _reduceMotion = false;
  bool _suppressHaptics = false;
  bool _entranceStarted = false;

  bool _hapticFiredThisPlay = false;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _waterLine = CurvedAnimation(
      parent: _entrance,
      curve: const Interval(0, 120 / 1400, curve: kiteCurve),
    );
    _arcReveal = CurvedAnimation(
      parent: _entrance,
      curve: const Interval(120 / 1400, 900 / 1400, curve: kiteCurve),
    );
    _bandFade = CurvedAnimation(
      parent: _entrance,
      curve: const Interval(900 / 1400, 1100 / 1400, curve: kiteCurve),
    );
    _gradeFade = CurvedAnimation(
      parent: _entrance,
      curve: const Interval(1100 / 1400, 1.0, curve: kiteCurve),
    );
    _entrance.addStatusListener(_maybeStartPbSweep);

    _pbSweep = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _pbSweepLine = CurvedAnimation(
      parent: _pbSweep,
      curve: const Interval(0, 200 / 800, curve: kiteCurve),
    );
    _pbFadeStrike = CurvedAnimation(
      parent: _pbSweep,
      curve: const Interval(200 / 800, 500 / 800, curve: kiteCurve),
    );
    _pbLabelType = CurvedAnimation(
      parent: _pbSweep,
      curve: const Interval(500 / 800, 1.0, curve: kiteCurve),
    );
  }

  /// N289 — Reduce Motion / VoiceOver: l'entrance non si *riproduce*, il suo
  /// valore finale è già lì al primo frame. Qui e non in `initState` perché
  /// il context non ha ancora un MediaQuery a quel punto.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _suppressHaptics = _reduceMotion || MediaQuery.accessibleNavigationOf(context);
    if (_entranceStarted) return;
    _entranceStarted = true;
    if (_reduceMotion) {
      // Impostare `value` porta il controller in stato `completed`, quindi
      // tutti i getter sotto passano già dal ramo "settled".
      _entrance.value = 1.0;
    } else {
      unawaited(_entrance.forward());
    }
  }

  /// Starts the New-PB sweep the first time [_entrance] finishes, provided
  /// this jump is genuinely a PB. Covers the common ordering (data already
  /// loaded well before 1400ms elapses); [_buildBody]'s own fallback check
  /// covers the rarer reverse ordering (data arrives after entrance already
  /// completed).
  void _maybeStartPbSweep(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_pbSweepStarted && _isPbCache) {
      _pbSweepStarted = true;
      _startPbSweep();
    }
  }

  /// Sempre fuori dal frame corrente (mai un `value =`/`forward()` durante la
  /// build) e sempre nel rispetto di Reduce Motion (N289).
  void _startPbSweep() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_reduceMotion) {
        _pbSweep.value = 1.0;
      } else {
        unawaited(_pbSweep.forward());
      }
    });
  }

  @override
  void dispose() {
    _entrance.dispose();
    _pbSweep.dispose();
    _playback?.dispose();
    _scrub.dispose();
    _playing.dispose();
    _rate.dispose();
    super.dispose();
  }

  /// Water-baseline/POP-tick draw progress (0–120ms of the entrance).
  double get _waterLineProgress =>
      _entrance.isCompleted ? 1.0 : _waterLine.value;

  /// Arc-draw fraction — entrance-driven while revealing, scrub-driven once
  /// settled (the entrance's own arc-reveal value is already 1.0 by then, so
  /// there is no discontinuity at the handoff).
  double get _revealProgress =>
      _entrance.isCompleted ? _scrub.value : _arcReveal.value;

  double get _bandOpacity => _entrance.isCompleted ? 1.0 : _bandFade.value;

  double get _gradeOpacity => _entrance.isCompleted ? 1.0 : _gradeFade.value;

  /// A104: scrub e play devono prendere immediatamente il comando dell'arco.
  /// Prima, nei primi 1400ms, `_revealProgress` restava sul ramo entrance:
  /// la manopola andava a 0 ma l'arco continuava la traccia automatica e poi
  /// saltava indietro alla fine dell'entrance.
  void _finishEntrance() {
    if (!_entrance.isCompleted) {
      _entrance.stop();
      _entrance.value = 1.0;
    }
  }

  void _stopPlayback() {
    _playback?.stop();
    _playing.value = false;
  }

  void _setScrub(double value) {
    _finishEntrance();
    _stopPlayback();
    final double clamped = value.clamp(0.0, 1.0);
    // ui-spec §1.7: "haptic tick at apex" — also during manual scrub/step,
    // not just automated playback, whenever the scrub crosses the apex
    // point (either direction).
    if (_crossesApex(_scrub.value, clamped)) {
      _fireApexHaptic();
    }
    _scrub.value = clamped;
  }

  bool _crossesApex(double from, double to) {
    const double apex = 0.5;
    if (from == to) return false;
    return (from < apex && to >= apex) || (from > apex && to <= apex);
  }

  void _step(double delta) => _setScrub(_scrub.value + delta);

  /// A105: play ↔ pausa. Il rate non si cicla più a ogni tap — è un
  /// controllo separato ([_rate]) e la label del bottone dice cosa fa il
  /// prossimo tocco, non quale velocità verrà usata dopo.
  void _togglePlayPause(int airtimeMs) {
    _finishEntrance();
    final AnimationController? current = _playback;
    if (current != null && current.isAnimating) {
      _stopPlayback();
      return;
    }
    _startPlayback(airtimeMs);
  }

  void _startPlayback(int airtimeMs) {
    final double rate = _playRates[_rate.value];
    final double startFrom = _scrub.value >= 0.999 ? 0.0 : _scrub.value;
    final int remainingMs = (airtimeMs * (1 - startFrom) / rate).round();

    _playback?.dispose();
    // ui-spec §1.7: il tick aptico sta *all'apice*. Se il playback riparte
    // già oltre metà airtime (pausa dopo l'apice, o scrub in avanti e poi
    // PLAY) l'apice è alle spalle: la guardia nasce già "sparata", altrimenti
    // il primo callback del controller — dove `t = startFrom >= 0.5` è vero
    // subito — farebbe vibrare a un istante che non è l'apice.
    _hapticFiredThisPlay = startFrom >= 0.5;
    final AnimationController controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: remainingMs.clamp(1, 1 << 30)),
    );
    controller.addListener(() {
      final double t = startFrom + (1 - startFrom) * controller.value;
      if (!_hapticFiredThisPlay && t >= 0.5) {
        _hapticFiredThisPlay = true;
        _fireApexHaptic();
      }
      _scrub.value = t.clamp(0.0, 1.0);
    });
    controller.addStatusListener((AnimationStatus status) {
      if (status == AnimationStatus.completed) _playing.value = false;
    });
    _playback = controller;
    _scrub.value = startFrom;
    _playing.value = true;
    unawaited(controller.forward());
  }

  /// ui-spec §1.7: "haptic tick at apex". Un canale piattaforma assente o
  /// mock (widget test) non deve mai fermare il replay: l'errore va nel log,
  /// il playback continua. N289: con Reduce Motion / VoiceOver attivi niente
  /// tick aptico.
  void _fireApexHaptic() {
    if (_suppressHaptics) return;
    unawaited(
      HapticFeedback.lightImpact().catchError((Object e, StackTrace st) {
        KiteLog.w('replay', 'haptic apex non disponibile', error: e, stackTrace: st);
      }),
    );
  }

  void _close(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(KiteRoutes.sessionDetail(widget.sessionId));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Always the dark palette — never `context.kiteColors`. This screen is
    // the one full-bleed "immersive stage" (ui-spec `bgImmersive`, #07090B)
    // and tokens.dart documents it explicitly staying dark regardless of
    // app theme, "the same convention video players use". Resolving off the
    // ambient theme would render near-black `textPrimary`/`signal` on that
    // near-black stage under device light mode — unreadable.
    const KiteColors colors = KiteColors.dark;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<SessionDetail?> detailAsync = ref.watch(
      sessionDetailProvider(widget.sessionId),
    );
    final List<SessionListItem> allSessions =
        ref.watch(sessionsStreamProvider).valueOrNull ?? const [];

    return Scaffold(
      backgroundColor: colors.bgImmersive,
      body: SafeArea(
        child: detailAsync.when(
          loading: () =>
              Center(child: CircularProgressIndicator(color: colors.signal)),
          error: (error, stack) => _StatusMessage(
            colors: colors,
            message: l10n.jumpReplayErrorLoad,
            onClose: () => _close(context),
          ),
          data: (SessionDetail? detail) {
            if (detail == null) {
              return _StatusMessage(
                colors: colors,
                message: l10n.sessionNotFound,
                onClose: () => _close(context),
              );
            }
            final List<Jump> jumps = detail.metrics.jumps;
            if (widget.jumpIndex < 0 || widget.jumpIndex >= jumps.length) {
              return _StatusMessage(
                colors: colors,
                message: l10n.jumpNotFound,
                onClose: () => _close(context),
              );
            }
            return _buildBody(context, colors, detail, jumps, allSessions);
          },
        ),
      ),
    );
  }

  /// Chiavi del memo: se non cambiano né l'archivio né il salto, le stats
  /// derivate non si ricalcolano (N255).
  List<SessionListItem>? _statsSessions;
  Jump? _statsJump;
  double? _previousBest;
  double? _popSpeedKt;

  void _ensureDerivedStats(
    SessionDetail detail,
    Jump jump,
    List<SessionListItem> allSessions,
  ) {
    if (identical(_statsSessions, allSessions) && identical(_statsJump, jump)) {
      return;
    }
    _statsSessions = allSessions;
    _statsJump = jump;
    // Honest "previous best" — the best height across every OTHER jump in
    // every local session (not merely other sessions: a session with
    // multiple jumps must still compare against its own other jumps).
    _previousBest = previousBestExcludingJump(
      allSessions,
      widget.sessionId,
      jump,
    );
    _popSpeedKt = popSpeedKtAt(detail.track, jump.tTakeoffMs);
  }

  Widget _buildBody(
    BuildContext context,
    KiteColors colors,
    SessionDetail detail,
    List<Jump> jumps,
    List<SessionListItem> allSessions,
  ) {
    final Jump jump = jumps[widget.jumpIndex];
    final double airtimeS = jump.airtimeMs / 1000;
    final JumpGrade grade = gradeForLandingG(jump.landingPeakG);
    final bool isGradeC = grade == JumpGrade.c;
    // N280: le label dell'arco passano da `TextPainter`, che ignora il
    // textScaler dell'albero — il fattore arriva da qui.
    final double textScale = MediaQuery.textScalerOf(context).scale(1);

    _ensureDerivedStats(detail, jump, allSessions);
    final double? previousBest = _previousBest;
    // `previousBest == null` means there is no other jump anywhere to
    // compare against — this jump is trivially the (first-ever) all-time
    // PB, same "no prior best" edge Session Detail's `pbLabel` already
    // treats as a genuine PB (session_detail_screen.dart's
    // `_previousBestExcluding` == null case).
    final bool isPb = previousBest == null || jump.heightM > previousBest;

    // Cache for the status-listener path (see `_maybeStartPbSweep`), and
    // cover the reverse ordering here: if the entrance already finished
    // before the async provider resolved with a genuine PB, kick the sweep
    // off now instead of waiting for a status transition that already fired.
    _isPbCache = isPb;
    if (isPb && _entrance.isCompleted && !_pbSweepStarted) {
      _pbSweepStarted = true;
      _startPbSweep();
    }

    final AppLocalizations l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: _TopBar(
            colors: colors,
            current: widget.jumpIndex + 1,
            total: jumps.length,
            onClose: () => _close(context),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 30, 20, 0),
                  child: ListenableBuilder(
                    listenable: _stage,
                    builder: (BuildContext context, Widget? _) {
                      // N279: niente più `Stack(clipBehavior: Clip.hardEdge)`
                      // attorno al numerale (clippava le cifre esterne senza
                      // alcun errore visibile); il clip serve solo alla
                      // sweep PB, che ora è l'unica cosa dentro un ClipRect.
                      return Stack(
                        children: [
                          _NumeralBlock(
                            colors: colors,
                            heightM: jump.heightM,
                            revealValueT: _entrance.isCompleted
                                ? 1.0
                                : _arcReveal.value,
                            previousBest: previousBest,
                            isPb: isPb,
                            pbStrikeOpacity: _pbFadeStrike.value,
                            pbLabelOpacity: _pbLabelType.value,
                          ),
                          // New-PB sweep — a single amber hairline sweeping
                          // left→right across the numeral block, 0–200ms of
                          // the (separate, post-entrance) PB sweep timeline.
                          Positioned.fill(
                            child: ClipRect(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  painter: _PbSweepPainter(
                                    progress: _pbSweepLine.value,
                                    color: colors.signal,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 34),
                  child: Container(
                    // Mockup's 1px hairlines above/below the arc plate.
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: colors.hairlineSubtle),
                        bottom: BorderSide(color: colors.hairlineSubtle),
                      ),
                    ),
                    child: SizedBox(
                      height: 230,
                      width: double.infinity,
                      child: RepaintBoundary(
                        child: ListenableBuilder(
                          listenable: _stage,
                          builder: (BuildContext context, Widget? _) =>
                              CustomPaint(
                                painter: _AltitudeArcPainter(
                                  heightM: jump.heightM,
                                  airtimeS: airtimeS,
                                  waterLineProgress: _waterLineProgress,
                                  revealProgress: _revealProgress,
                                  bandOpacity: _bandOpacity,
                                  spikeOpacity: isGradeC ? _gradeOpacity : 0,
                                  isGradeC: isGradeC,
                                  signal: colors.signal,
                                  measure: colors.measure,
                                  ok: colors.ok,
                                  alert: colors.alert,
                                  textMuted: colors.textMuted,
                                  // Decorative divider (water baseline), not
                                  // an interactive control's border —
                                  // [hairline], not [hairlineStrong] (fix
                                  // round 1, N292 review: hairlineStrong's
                                  // docstring reserves it for control
                                  // boundaries; this is the chart grid).
                                  popLabel: l10n.jumpReplayPopCaption,
                                  landLabel: l10n.jumpReplayLandCaption,
                                  apexLabel: l10n.jumpReplayApexCaption(
                                    (airtimeS / 2).toStringAsFixed(2),
                                  ),
                                  gridStrong: colors.hairline,
                                  gridSoft: colors.hairlineSubtle,
                                  chartBg: colors.bgInk,
                                  textScale: textScale,
                                ),
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                  child: ListenableBuilder(
                    listenable: _transport,
                    builder: (BuildContext context, Widget? _) =>
                        _ScrubAndTransport(
                          colors: colors,
                          progress: _scrub.value,
                          airtimeS: airtimeS,
                          isPlaying: _playing.value,
                          rateIndex: _rate.value,
                          onScrub: _setScrub,
                          onStepBack: () => _step(-_stepFraction),
                          onStepForward: () => _step(_stepFraction),
                          onPlayPause: () => _togglePlayPause(jump.airtimeMs),
                          onRateChanged: (int i) => _rate.value = i,
                        ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                  child: ListenableBuilder(
                    listenable: _entrance,
                    builder: (BuildContext context, Widget? _) => _MiniStatsRow(
                      colors: colors,
                      airtimeS: airtimeS,
                      popSpeedKt: _popSpeedKt,
                      landingPeakG: jump.landingPeakG,
                      grade: grade,
                      gradeOpacity: _gradeOpacity,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Text(
                    kiteJumpArcNote(l10n),
                    style: KiteText.note(color: colors.textTertiary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ── Status message ─────────────────────────────────────────────────────

/// N70: loading a parte, ogni stato di questa schermata a schermo intero
/// deve avere una via d'uscita — senza il Close l'unico modo di lasciare un
/// "Jump not found." era il gesto di sistema.
class _StatusMessage extends StatelessWidget {
  const _StatusMessage({
    required this.colors,
    required this.message,
    required this.onClose,
  });

  final KiteColors colors;
  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              _ChromeButton(
                key: const Key('jumpReplayCloseButton'),
                colors: colors,
                semanticLabel: AppLocalizations.of(context).a11yClose,
                onTap: onClose,
                child: KiteIcon.close(color: colors.textSecondary, size: 15),
              ),
            ],
          ),
        ),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(KiteSpacing.s5),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: KiteText.note(color: colors.textTertiary),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── Top bar ─────────────────────────────────────────────────────────────

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.colors,
    required this.current,
    required this.total,
    required this.onClose,
  });

  final KiteColors colors;
  final int current;
  final int total;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _ChromeButton(
          key: const Key('jumpReplayCloseButton'),
          colors: colors,
          semanticLabel: AppLocalizations.of(context).a11yClose,
          onTap: onClose,
          child: KiteIcon.close(color: colors.textSecondary, size: 15),
        ),
        Expanded(
          child: Center(
            child: Text(
              AppLocalizations.of(context).jumpReplayCounterCaption(current, total),
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w500,
                fontSize: 9,
                letterSpacing: 0.16 * 9,
                color: colors.textTertiary,
              ),
            ),
          ),
        ),
        _ChromeButton(
          colors: colors,
          semanticLabel: AppLocalizations.of(context).a11yShare,
          // A106: non esiste ancora nessun export del replay (share_plus non
          // è in pubspec e le metriche pubblicate non includono la traccia).
          // Un handler vuoto sotto un `Semantics(button: true)` abilitato è
          // un'affordance che mente: qui il bottone resta visibile ma
          // disabilitato finché l'export non è reale (fase 3 premium).
          onTap: null,
          child: KiteIcon.share(color: colors.textSecondary, size: 15),
        ),
      ],
    );
  }
}

class _ChromeButton extends StatelessWidget {
  const _ChromeButton({
    super.key,
    required this.colors,
    required this.semanticLabel,
    required this.onTap,
    required this.child,
  });

  final KiteColors colors;
  final String semanticLabel;

  /// `null` = disabilitato: nessuna azione semantica, opacità ridotta.
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      // `excludeSemantics` toglie di mezzo il glifo decorativo del child;
      // l'azione di tap va quindi dichiarata qui, non solo sul
      // GestureDetector (che resta l'handler dei tocchi reali).
      onTap: onTap,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.35,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            // Tap target ≥48 (ui-spec global rule) even though the visual
            // chip below is the mock's smaller 30×30 box.
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.all(color: colors.hairlineStrong),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Giant numeral block ────────────────────────────────────────────────

class _NumeralBlock extends StatelessWidget {
  const _NumeralBlock({
    required this.colors,
    required this.heightM,
    required this.revealValueT,
    required this.previousBest,
    required this.isPb,
    required this.pbStrikeOpacity,
    required this.pbLabelOpacity,
  });

  final KiteColors colors;
  final double heightM;

  /// 0..1 — entrance progress driving the numeral count-up (ui-spec §1.7:
  /// "height numeral counts up in tabular figures — no rolling odometer
  /// effect"). Direct value interpolation rendered tabularly, never a
  /// digit-by-digit rolling animation.
  final double revealValueT;
  final double? previousBest;
  final bool isPb;

  /// 0..1 — ui-spec §1.7 "New Personal Best": "200–500ms: previous best
  /// value fades down under the new one, struck through". Driven by the
  /// screen's separate, post-entrance PB-sweep controller.
  final double pbStrikeOpacity;

  /// 0..1 — "500–800ms: 'NEW PB +0.6 M' label types in, mono, one line".
  final double pbLabelOpacity;

  @override
  Widget build(BuildContext context) {
    final double t = revealValueT.clamp(0.0, 1.0);
    final double displayed = heightM * t;

    final AppLocalizations l10n = AppLocalizations.of(context);
    return Column(
      children: [
        // N279: 90px × Dynamic Type non ci stanno in 335 logici — senza
        // FittedBox il numerale andava a capo e veniva clippato in silenzio.
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Text(
              displayed.toStringAsFixed(2),
              textAlign: TextAlign.center,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w600,
                fontSize: 90,
                height: 0.82,
                letterSpacing: -0.055 * 90,
                color: colors.signal,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          l10n.jumpReplayMetresCaption,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w500,
            fontSize: 10,
            letterSpacing: 0.2 * 10,
            color: colors.textMuted,
          ),
        ),
        if (isPb) ...[
          const SizedBox(height: 12),
          // First-ever PB (`previousBest == null`, nothing to compare
          // against): plain "NEW PB" tag, no strikethrough/delta — same
          // uniform edge-case treatment as Session Detail's `pbLabel`
          // (session_detail_screen.dart, `New PB` with no `+Δ M` suffix
          // when its own `_previousBestExcluding` is null).
          if (previousBest != null) ...[
            Opacity(
              opacity: pbStrikeOpacity.clamp(0.0, 1.0),
              child: Text(
                l10n.jumpReplayPreviousBestCaption(
                  previousBest!.toStringAsFixed(2),
                ),
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 11,
                  color: colors.textTertiary,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Opacity(
            opacity: pbLabelOpacity.clamp(0.0, 1.0),
            child: Text(
              previousBest == null
                  ? l10n.sessionNewPbCaption
                  : l10n.sessionNewPbDeltaCaption(
                      (heightM - previousBest!).toStringAsFixed(2),
                    ),
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w600,
                fontSize: 11,
                letterSpacing: 0.08 * 11,
                color: colors.signal,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// New-PB sweep line — ui-spec §1.7: "0–200ms: a single amber hairline
/// sweeps left→right across the metric block". A moving soft-edged bar
/// rather than a hard 1px line, so it reads as a highlight sweep rather than
/// a static rule; no-ops outside its active window so the (always-present)
/// `CustomPaint` costs nothing once the sweep has finished.
class _PbSweepPainter extends CustomPainter {
  const _PbSweepPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1 || size.width <= 0) return;
    final double barWidth = math.min(70.0, size.width);
    final double centerX = progress * size.width;
    final Rect rect = Rect.fromCenter(
      center: Offset(centerX, size.height / 2),
      width: barWidth,
      height: size.height,
    );
    final Paint paint = Paint()
      ..shader = LinearGradient(
        colors: [
          color.withValues(alpha: 0),
          color.withValues(alpha: 0.5),
          color.withValues(alpha: 0),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(covariant _PbSweepPainter oldDelegate) =>
      progress != oldDelegate.progress || color != oldDelegate.color;
}

// ── Altitude arc chart ─────────────────────────────────────────────────

/// Full-width altitude-arc chart — ui-spec §2 "Charts" (`bg.map` plate, max
/// 3 gridlines, no legends, label the line directly) + §3 3.2 (POP/LAND tick
/// markers, APEX callout, shaded area under the arc). A stylised parabola from
/// the jump's own height/airtime — `h(t) = 4·H·(t/T)·(1 − t/T)` — not a
/// physically-simulated trajectory (same "stylised, not physically-accurate"
/// convention `SparkArc` already documents), drawn as a single quadratic
/// Bezier so partial reveal (scrub/entrance) is a cheap De Casteljau split
/// rather than per-frame path-metric sampling.
class _AltitudeArcPainter extends CustomPainter {
  _AltitudeArcPainter({
    required this.heightM,
    required this.airtimeS,
    required this.waterLineProgress,
    required this.revealProgress,
    required this.bandOpacity,
    required this.spikeOpacity,
    required this.isGradeC,
    required this.signal,
    required this.measure,
    required this.ok,
    required this.alert,
    required this.textMuted,
    required this.gridStrong,
    required this.gridSoft,
    required this.chartBg,
    required this.textScale,
    required this.popLabel,
    required this.landLabel,
    required this.apexLabel,
  });

  final double heightM;
  final double airtimeS;

  /// 0..1 — ui-spec §1.7 "0–120ms: take-off tick snaps in, water line draws
  /// left→right". Gates the water-baseline stroke length and the POP tick's
  /// opacity/scale; both stay unpainted at 0 rather than always-on.
  final double waterLineProgress;

  /// 0..1 — arc-draw fraction along the time axis (real time-scale: at 0.5
  /// the curve is drawn from takeoff through exactly half the airtime).
  final double revealProgress;
  final double bandOpacity;
  final double spikeOpacity;
  final bool isGradeC;
  final Color signal;
  final Color measure;
  final Color ok;
  final Color alert;
  final Color textMuted;
  final Color gridStrong;
  final Color gridSoft;
  final Color chartBg;

  /// Dynamic Type del contesto: `TextPainter` non lo legge da solo.
  final double textScale;

  /// Le tre etichette disegnate sull'arco. Arrivano già localizzate dal
  /// chiamante: un `CustomPainter` non ha un `BuildContext` da cui leggere
  /// [AppLocalizations] (E7.5).
  final String popLabel;
  final String landLabel;
  final String apexLabel;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = chartBg);

    final double axisMaxM = math.max(10.0, (heightM / 5).ceilToDouble() * 5);
    const double topPad = 26;
    final double baselineY = size.height - 44;
    final double inset = size.width * (40 / 402);

    double yForHeight(double h) =>
        baselineY - (h / axisMaxM) * (baselineY - topPad);

    final Offset p0 = Offset(inset, baselineY);
    final Offset p2 = Offset(size.width - inset, baselineY);

    // 2 soft gridlines (axisMax, axisMax/2) — always visible; the baseline
    // (3rd gridline, 0M) doubles as the "water line" below, gated instead of
    // painted unconditionally (max 3 gridlines total, ui-spec §2 "Charts").
    final Paint softGrid = Paint()
      ..color = gridSoft
      ..strokeWidth = 1;
    final double topY = yForHeight(axisMaxM);
    final double midY = yForHeight(axisMaxM / 2);
    canvas.drawLine(Offset(0, topY), Offset(size.width, topY), softGrid);
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), softGrid);

    _paintLabel(
      canvas,
      '${axisMaxM.toStringAsFixed(0)} M',
      Offset(14, topY - 11),
      textMuted,
      cacheable: true,
    );
    _paintLabel(
      canvas,
      '${(axisMaxM / 2).toStringAsFixed(0)} M',
      Offset(14, midY - 11),
      textMuted,
      cacheable: true,
    );
    _paintLabel(
      canvas,
      '0',
      Offset(14, baselineY - 11),
      textMuted,
      cacheable: true,
    );

    // Water baseline — ui-spec §1.7 "0–120ms: water line draws left→right".
    // Length gated by [waterLineProgress] instead of always painted at full
    // width.
    final double wp = waterLineProgress.clamp(0.0, 1.0);
    if (wp > 0) {
      canvas.drawLine(
        Offset(0, baselineY),
        Offset(size.width * wp, baselineY),
        Paint()
          ..color = gridStrong
          ..strokeWidth = 1,
      );
    }

    // POP tick (cyan) — "take-off tick snaps in" during the same 0–120ms
    // phase: opacity/scale gated by [waterLineProgress], not always-on.
    if (wp > 0) {
      final double tickHalf = 10 * wp;
      canvas.drawLine(
        Offset(p0.dx, baselineY - tickHalf),
        Offset(p0.dx, baselineY + tickHalf),
        Paint()
          ..color = measure.withValues(alpha: wp)
          ..strokeWidth = 2,
      );
      _paintLabel(
        canvas,
        popLabel,
        Offset(p0.dx, baselineY + 18),
        measure.withValues(alpha: wp),
        center: true,
      );
    }

    final double apexPixelY = yForHeight(heightM);
    // Symmetric quadratic Bezier through (p0, apex-at-midpoint, p2): the
    // control point sits at twice the apex's rise above baseline — the
    // standard identity for a quadratic Bezier whose two endpoints match.
    final Offset control = Offset(
      (p0.dx + p2.dx) / 2,
      2 * apexPixelY - baselineY,
    );

    final double r = revealProgress.clamp(0.0, 1.0);
    // Partial-curve extraction via De Casteljau's algorithm: the sub-curve
    // for parameter range [0, r] of a quadratic Bezier has control q1 and
    // endpoint q2 below.
    final Offset q1 = Offset.lerp(p0, control, r)!;
    final Offset midCp = Offset.lerp(control, p2, r)!;
    final Offset q2 = Offset.lerp(q1, midCp, r)!;

    // Shaded area under the drawn arc down to baseline at 24%
    // opacity (ui-spec §1.7) — decoration, not an error band.
    if (bandOpacity > 0) {
      final Path bandPath = Path()
        ..moveTo(p0.dx, p0.dy)
        ..quadraticBezierTo(q1.dx, q1.dy, q2.dx, q2.dy)
        ..lineTo(q2.dx, baselineY)
        ..lineTo(p0.dx, baselineY)
        ..close();
      canvas.drawPath(
        bandPath,
        Paint()..color = signal.withValues(alpha: 0.24 * bandOpacity),
      );
    }

    if (r > 0) {
      final Path arcPath = Path()
        ..moveTo(p0.dx, p0.dy)
        ..quadraticBezierTo(q1.dx, q1.dy, q2.dx, q2.dy);
      canvas.drawPath(
        arcPath,
        Paint()
          ..color = signal
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }

    // LAND tick (green) — fades in as the arc finishes drawing.
    if (r > 0) {
      final Color landColor = ok.withValues(alpha: r);
      canvas.drawLine(
        Offset(p2.dx, baselineY - 10),
        Offset(p2.dx, baselineY + 10),
        Paint()
          ..color = landColor
          ..strokeWidth = 2,
      );
      _paintLabel(
        canvas,
        landLabel,
        Offset(p2.dx, baselineY + 18),
        landColor,
        center: true,
      );
    }

    // Apex dot + callout — fades in during the second half of the trace.
    final double apexOpacity = ((r - 0.5) / 0.5).clamp(0.0, 1.0);
    if (apexOpacity > 0) {
      final Offset apex = Offset((p0.dx + p2.dx) / 2, apexPixelY);
      canvas.drawCircle(
        apex,
        11,
        Paint()
          ..color = signal.withValues(alpha: 0.35 * apexOpacity)
          ..style = PaintingStyle.stroke,
      );
      canvas.drawCircle(
        apex,
        5,
        Paint()..color = signal.withValues(alpha: apexOpacity),
      );
      _paintLabel(
        canvas,
        apexLabel,
        Offset(apex.dx, apex.dy - 22),
        textMuted.withValues(alpha: apexOpacity),
        center: true,
      );
    }

    // Impact spike — grade C only, drawn in alert red at the landing point
    // (ui-spec §1.7: "impact spike drawn in alert red if grade C").
    if (isGradeC && spikeOpacity > 0) {
      final Path spike = Path()
        ..moveTo(p2.dx - 7, baselineY)
        ..lineTo(p2.dx - 3, baselineY - 18)
        ..lineTo(p2.dx, baselineY - 5)
        ..lineTo(p2.dx + 4, baselineY - 22)
        ..lineTo(p2.dx + 8, baselineY);
      canvas.drawPath(
        spike,
        Paint()
          ..color = alert.withValues(alpha: spikeOpacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  /// Solo le etichette d'asse hanno colore costante ([textMuted]) e testo
  /// stabile fra un frame e l'altro: POP/LAND/APEX hanno alpha animato e
  /// rifarebbero il layout comunque, quindi restano fuori dalla cache.
  ///
  /// La cache è `static` di proposito: il painter viene ricostruito a ogni
  /// tick dentro il `ListenableBuilder` che lo monta, quindi una mappa
  /// d'istanza nascerebbe vuota a ogni frame e non andrebbe mai a segno
  /// (dentro un singolo `paint` le tre chiavi sono già diverse fra loro).
  /// Condivisa fra le istanze, il layout di ogni etichetta d'asse si paga
  /// una volta sola per `(testo, colore, textScale)`.
  static final Map<String, TextPainter> _axisLabelCache = <String, TextPainter>{};

  /// Tetto della cache: le chiavi vive sono pochissime (3 etichette per
  /// altezza d'asse × textScale), ma un tetto evita che salti di altezze
  /// diverse la facciano crescere senza limite per tutta la vita del processo.
  static const int _axisLabelCacheMax = 32;

  void _paintLabel(
    Canvas canvas,
    String text,
    Offset at,
    Color color, {
    bool center = false,
    bool cacheable = false,
  }) {
    final String key = '$text|${color.toARGB32()}|$textScale';
    TextPainter? tp = cacheable ? _axisLabelCache[key] : null;
    if (tp == null) {
      tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontSize: 9 * textScale,
            letterSpacing: 1,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      if (cacheable) {
        if (_axisLabelCache.length >= _axisLabelCacheMax) {
          _axisLabelCache.remove(_axisLabelCache.keys.first)?.dispose();
        }
        _axisLabelCache[key] = tp;
      }
    }
    tp.paint(canvas, center ? Offset(at.dx - tp.width / 2, at.dy) : at);
  }

  @override
  bool shouldRepaint(covariant _AltitudeArcPainter oldDelegate) =>
      heightM != oldDelegate.heightM ||
      airtimeS != oldDelegate.airtimeS ||
      waterLineProgress != oldDelegate.waterLineProgress ||
      revealProgress != oldDelegate.revealProgress ||
      bandOpacity != oldDelegate.bandOpacity ||
      spikeOpacity != oldDelegate.spikeOpacity ||
      isGradeC != oldDelegate.isGradeC ||
      textScale != oldDelegate.textScale ||
      popLabel != oldDelegate.popLabel ||
      landLabel != oldDelegate.landLabel ||
      apexLabel != oldDelegate.apexLabel;
}

// ── Scrub track + transport row ────────────────────────────────────────

class _ScrubAndTransport extends StatelessWidget {
  const _ScrubAndTransport({
    required this.colors,
    required this.progress,
    required this.airtimeS,
    required this.isPlaying,
    required this.rateIndex,
    required this.onScrub,
    required this.onStepBack,
    required this.onStepForward,
    required this.onPlayPause,
    required this.onRateChanged,
  });

  final KiteColors colors;
  final double progress;
  final double airtimeS;
  final bool isPlaying;
  final int rateIndex;
  final ValueChanged<double> onScrub;
  final VoidCallback onStepBack;
  final VoidCallback onStepForward;
  final VoidCallback onPlayPause;
  final ValueChanged<int> onRateChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double p = progress.clamp(0.0, 1.0);
    final double elapsedS = airtimeS * p;
    final double apexS = airtimeS / 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ScrubTrack(
          colors: colors,
          progress: p,
          airtimeS: airtimeS,
          onScrub: onScrub,
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${elapsedS.toStringAsFixed(2)} S',
              key: const Key('jumpReplayElapsedLabel'),
              style: _timeStyle(colors.textTertiary),
            ),
            Text(
              '${apexS.toStringAsFixed(2)} S',
              style: _timeStyle(colors.textPrimary),
            ),
            Text(
              '${airtimeS.toStringAsFixed(2)} S',
              style: _timeStyle(colors.textTertiary),
            ),
          ],
        ),
        const SizedBox(height: 14),
        // A105: la velocità si sceglie e resta visibile, non si cicla a ogni
        // tap sul play mostrando quella successiva.
        KiteSegmentedControl(
          key: const Key('jumpReplayRateControl'),
          colors: colors,
          labels: const ['0.25×', '0.5×', '1×'],
          selectedIndex: rateIndex,
          onChanged: onRateChanged,
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            _TransportButton(
              colors: colors,
              label: '◂◂',
              semanticLabel: l10n.a11yStepBack,
              onTap: onStepBack,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                button: true,
                // A105: la label dice cosa fa il prossimo tocco.
                label: isPlaying ? l10n.a11yPause : l10n.a11yPlay,
                onTap: onPlayPause,
                excludeSemantics: true,
                child: Material(
                  color: colors.signal,
                  borderRadius: BorderRadius.circular(KiteRadii.r1),
                  child: InkWell(
                    key: const Key('jumpReplayPlayButton'),
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                    onTap: onPlayPause,
                    child: SizedBox(
                      height: 54,
                      child: Center(
                        child: Text(
                          isPlaying
                              ? l10n.jumpReplayPauseCta
                              : l10n.jumpReplayPlayCta,
                          style: TextStyle(
                            fontFamily: 'IBMPlexMono',
                            fontWeight: FontWeight.w600,
                            fontSize: 11,
                            letterSpacing: 0.16 * 11,
                            color: colors.onSignal,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            _TransportButton(
              colors: colors,
              label: '▸▸',
              semanticLabel: l10n.a11yStepForward,
              onTap: onStepForward,
            ),
          ],
        ),
      ],
    );
  }

  TextStyle _timeStyle(Color color) => TextStyle(
    fontFamily: 'IBMPlexMono',
    fontWeight: FontWeight.w400,
    fontSize: 9,
    color: color,
  );
}

class _TransportButton extends StatelessWidget {
  const _TransportButton({
    required this.colors,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  final KiteColors colors;
  final String label;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      onTap: onTap,
      // N282 — il figlio è un glifo ('◂◂'): letto letteralmente diventa
      // "black left-pointing double triangle" in coda alla label. Escluso
      // il figlio, l'azione va ridichiarata qui.
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 54,
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairlineStrong),
            borderRadius: BorderRadius.circular(KiteRadii.r1),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontSize: 15,
              color: colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ScrubTrack extends StatelessWidget {
  const _ScrubTrack({
    required this.colors,
    required this.progress,
    required this.airtimeS,
    required this.onScrub,
  });

  final KiteColors colors;
  final double progress;
  final double airtimeS;
  final ValueChanged<double> onScrub;

  /// Stesso passo dei bottoni ◂◂/▸▸ (1/30 dell'airtime).
  static const double _step = 1 / 30;

  String _valueLabel(AppLocalizations l10n, double p) => l10n.a11yScrubValue(
    (airtimeS * p).toStringAsFixed(2),
    airtimeS.toStringAsFixed(2),
  );

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.maxWidth;

        void handle(Offset local) {
          if (width <= 0) return;
          onScrub((local.dx / width).clamp(0.0, 1.0));
        }

        final double left = math.max(0.0, width - 19) * progress;
        final double up = (progress + _step).clamp(0.0, 1.0);
        final double down = (progress - _step).clamp(0.0, 1.0);

        // N283: senza `value`/`increase`/`decrease` VoiceOver annunciava uno
        // slider muto e non regolabile.
        return Semantics(
          label: l10n.a11yScrubReplay,
          slider: true,
          value: _valueLabel(l10n, progress),
          increasedValue: _valueLabel(l10n, up),
          decreasedValue: _valueLabel(l10n, down),
          onIncrease: () => onScrub(up),
          onDecrease: () => onScrub(down),
          child: GestureDetector(
            key: const Key('jumpReplayScrubTrack'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => handle(details.localPosition),
            onHorizontalDragStart: (details) => handle(details.localPosition),
            onHorizontalDragUpdate: (details) => handle(details.localPosition),
            child: SizedBox(
              height: 48,
              child: Center(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: double.infinity,
                      height: 3,
                      decoration: BoxDecoration(
                        color: colors.bgRaised,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: progress,
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: colors.signal,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Positioned(
                      left: left,
                      top: -8,
                      child: Container(
                        width: 19,
                        height: 19,
                        decoration: BoxDecoration(
                          color: colors.signal,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.bgImmersive,
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── 3-up mini stats ─────────────────────────────────────────────────────

class _MiniStatsRow extends StatelessWidget {
  const _MiniStatsRow({
    required this.colors,
    required this.airtimeS,
    required this.popSpeedKt,
    required this.landingPeakG,
    required this.grade,
    required this.gradeOpacity,
  });

  final KiteColors colors;
  final double airtimeS;

  /// `null` when the session has no GPS track — the tile is omitted
  /// entirely rather than showing a fabricated speed (task brief).
  final double? popSpeedKt;
  final double landingPeakG;
  final JumpGrade grade;
  final double gradeOpacity;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final List<Widget> tiles = [
      MetricTile.plain(
        colors: colors,
        value: airtimeS.toStringAsFixed(2),
        label: l10n.metricAirtimeSecondsCaption,
      ),
      if (popSpeedKt != null)
        MetricTile.plain(
          colors: colors,
          value: popSpeedKt!.toStringAsFixed(1),
          label: l10n.metricPopSpeedCaption,
        ),
      Opacity(
        opacity: gradeOpacity,
        child: _ImpactGradeTile(
          colors: colors,
          landingPeakG: landingPeakG,
          grade: grade,
        ),
      ),
    ];

    return Row(
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: tiles[i]),
        ],
      ],
    );
  }
}

/// Impact-G + landing grade cell — ui-spec §3 3.2: "grade-A cell gets a
/// green border per mock". Extends the same colour-by-grade rule to B
/// (neutral) and C (red-tinted) for consistency with `GradeBadge`'s own
/// mapping elsewhere, rather than leaving those two grades unstyled.
class _ImpactGradeTile extends StatelessWidget {
  const _ImpactGradeTile({
    required this.colors,
    required this.landingPeakG,
    required this.grade,
  });

  final KiteColors colors;
  final double landingPeakG;
  final JumpGrade grade;

  @override
  Widget build(BuildContext context) {
    final Color valueColor = gradeTextColor(grade, colors);
    final Color borderColor = switch (grade) {
      JumpGrade.a => colors.ok.withValues(alpha: 0.4),
      JumpGrade.b => colors.hairline,
      JumpGrade.c => colors.alert.withValues(alpha: 0.4),
    };

    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        border: Border.all(color: borderColor),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              text: landingPeakG.toStringAsFixed(1),
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w600,
                fontSize: 17,
                color: valueColor,
              ),
              children: [
                TextSpan(
                  text: 'G',
                  style: TextStyle(fontSize: 9, color: colors.textTertiary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MonoLabel(
                AppLocalizations.of(context).metricImpactCaption,
                color: colors.textTertiary,
                uppercase: false,
              ),
              const SizedBox(width: 6),
              GradeBadge(colors: colors, grade: grade),
            ],
          ),
        ],
      ),
    );
  }
}
