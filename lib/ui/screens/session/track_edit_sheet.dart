/// Crop post-sessione (spec §3 Must "editing/crop tracce", §8 anti dati
/// spuri): RangeSlider sul raw, anteprima della traccia con la finestra
/// evidenziata, "Applica" → `SessionRepository.reanalyze`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kite_log.dart';
import '../../../data/providers.dart';
import '../../../data/session_providers.dart';
import '../../../data/session_repository.dart';
import '../../../domain/track_point.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

Future<void> showTrackEditSheet(
  BuildContext context,
  WidgetRef ref, {
  required String sessionId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => TrackEditSheet(sessionId: sessionId),
  );
}

String _mmss(int ms) {
  final int s = ms ~/ 1000;
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}

class TrackEditSheet extends ConsumerStatefulWidget {
  const TrackEditSheet({
    super.key,
    required this.sessionId,
    @visibleForTesting this.initialRangeMs,
  });

  final String sessionId;

  /// Solo test: finestra iniziale al posto del crop salvato/intera sessione.
  final (int, int)? initialRangeMs;

  @override
  ConsumerState<TrackEditSheet> createState() => _TrackEditSheetState();
}

class _TrackEditSheetState extends ConsumerState<TrackEditSheet> {
  late final Future<RawSession?> _raw = ref
      .read(sessionRepositoryProvider)
      .rawSession(widget.sessionId);
  RangeValues? _range;
  bool _applying = false;
  String? _error;

  Future<void> _apply(RawSession raw) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final RangeValues range = _range!;
    // Il container è quello della `ProviderScope` sopra la sheet, e sopravvive
    // alla sheet: catturarlo *prima* dell'await è ciò che tiene valido
    // l'invalidate anche se l'utente chiude il bottom sheet (drag o scrim,
    // sempre possibili) mentre gira «Ricalcolo…». Con `ref` disposto
    // l'invalidate lancerebbe, il DB avrebbe le metriche nuove e il dettaglio
    // sotto continuerebbe a mostrare durata e metriche pre-crop
    // (`sessionDetailProvider` è un FutureProvider, non uno stream).
    final ProviderContainer container = ProviderScope.containerOf(
      context,
      listen: false,
    );
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      await ref
          .read(sessionRepositoryProvider)
          .reanalyze(
            widget.sessionId,
            fromMs: range.start.round(),
            toMs: range.end.round(),
          );
      container.invalidate(sessionDetailProvider(widget.sessionId));
      if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
    } on SessionPublishedError catch (e, st) {
      KiteLog.w(
        'track-edit',
        'reanalyze(${widget.sessionId}) su sessione pubblicata',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        setState(() => _error = l10n.trackEditPublishedError);
      }
    } catch (e, st) {
      // Ogni altra causa (riga sparita, payload grezzo assente, errore del
      // motore): messaggio generico con retry. Dedurre «pubblicata» dal solo
      // tipo `StateError` darebbe all'utente una spiegazione falsa e
      // un'azione che non risolve nulla.
      KiteLog.w(
        'track-edit',
        'reanalyze(${widget.sessionId}) fallita',
        error: e,
        stackTrace: st,
      );
      if (mounted) setState(() => _error = l10n.trackEditFailed);
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: FutureBuilder<RawSession?>(
          future: _raw,
          builder: (BuildContext context, AsyncSnapshot<RawSession?> snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final RawSession? raw = snap.data;
            if (raw == null) {
              return Text(
                l10n.trackEditUnavailable,
                style: KiteText.note(color: colors.textMuted),
              );
            }
            final int total = raw.durationMs;
            _range ??= widget.initialRangeMs != null
                ? RangeValues(
                    widget.initialRangeMs!.$1.toDouble(),
                    widget.initialRangeMs!.$2.toDouble(),
                  )
                : RangeValues(
                    (raw.cropFromMs ?? 0).toDouble(),
                    (raw.cropToMs ?? total).toDouble(),
                  );
            final RangeValues range = _range!;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.sessionEditTrack,
                  style: KiteText.titleSm(color: colors.textPrimary),
                ),
                const SizedBox(height: KiteSpacing.s2),
                Text(
                  l10n.trackEditSubtitle,
                  style: KiteText.note(color: colors.textMuted),
                ),
                const SizedBox(height: KiteSpacing.s4),
                SizedBox(
                  height: 140,
                  child: CustomPaint(
                    painter: _CropPreviewPainter(
                      track: raw.payload.track,
                      fromMs: range.start.round(),
                      toMs: range.end.round(),
                      inColor: colors.measure,
                      outColor: colors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(height: KiteSpacing.s3),
                MonoLabel(
                  '${_mmss(range.start.round())} – ${_mmss(range.end.round())}',
                  color: colors.textSecondary,
                ),
                RangeSlider(
                  key: const ValueKey('track-edit-slider'),
                  min: 0,
                  max: total.toDouble(),
                  divisions: total >= 1000 ? total ~/ 1000 : null,
                  values: range,
                  // L'amber di questa schermata è già speso da «Applica»
                  // (ui-spec §1.3 one signal): la finestra selezionata usa
                  // `measure`, lo stesso colore con cui l'anteprima disegna
                  // la traccia dentro la finestra. La parte fuori finestra usa
                  // `textMuted` — come la traccia scartata nell'anteprima —
                  // e non `bgRaised`, che è esattamente lo sfondo della sheet
                  // in entrambi i temi: la barra inattiva sarebbe invisibile e
                  // l'utente non vedrebbe quanto sta tagliando. `textMuted` e
                  // non `textTertiary` per la regola N274 (questa è una sheet
                  // su `bgRaised`), coerente con il resto del file.
                  activeColor: colors.measure,
                  inactiveColor: colors.textMuted,
                  onChanged: (RangeValues v) {
                    if (v.end - v.start < 10000) return; // minimo 10 s
                    setState(() => _range = v);
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: KiteSpacing.s2),
                  Text(_error!, style: KiteText.note(color: colors.alert)),
                ],
                const SizedBox(height: KiteSpacing.s4),
                KitePrimaryButton(
                  key: const ValueKey('track-edit-apply'),
                  colors: colors,
                  label: _applying ? l10n.trackEditApplying : l10n.trackEditApply,
                  onPressed: _applying ? null : () => _apply(raw),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CropPreviewPainter extends CustomPainter {
  const _CropPreviewPainter({
    required this.track,
    required this.fromMs,
    required this.toMs,
    required this.inColor,
    required this.outColor,
  });

  final List<TrackPoint> track;
  final int fromMs;
  final int toMs;
  final Color inColor;
  final Color outColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (track.length < 2) return;
    double minLat = track.first.lat;
    double maxLat = track.first.lat;
    double minLon = track.first.lon;
    double maxLon = track.first.lon;
    for (final TrackPoint p in track) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    final double spanLat = (maxLat - minLat).abs() < 1e-9 ? 1e-9 : maxLat - minLat;
    final double spanLon = (maxLon - minLon).abs() < 1e-9 ? 1e-9 : maxLon - minLon;
    Offset at(TrackPoint p) => Offset(
      (p.lon - minLon) / spanLon * (size.width - 8) + 4,
      (1 - (p.lat - minLat) / spanLat) * (size.height - 8) + 4,
    );
    final Paint inside = Paint()
      ..color = inColor
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final Paint outside = Paint()
      ..color = outColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    for (int i = 1; i < track.length; i++) {
      final bool inRange = track[i].tMs >= fromMs && track[i].tMs <= toMs;
      canvas.drawLine(at(track[i - 1]), at(track[i]), inRange ? inside : outside);
    }
  }

  @override
  bool shouldRepaint(_CropPreviewPainter old) =>
      old.fromMs != fromMs || old.toMs != toMs || old.track != track;
}
