import '../domain/imu_window.dart';

/// Indice delle finestre IMU: lookup per secondo in O(1) e finestra per
/// intervallo in O(log n + k).
///
/// Prima ogni salto (`refineJumps`) e ogni manovra (`detectIssues`)
/// filtravano l'intera lista: con 22 salti e 119 manovre su 10.800 finestre
/// erano milioni di confronti evitabili a ogni sessione ricevuta (N266).
class ImuIndex {
  ImuIndex(List<ImuWindow> windows)
      : _sorted = (List<ImuWindow>.of(windows)
          ..sort((a, b) => a.tMs.compareTo(b.tMs))),
        _bySecond = {for (final ImuWindow w in windows) w.tMs ~/ 1000: w};

  final List<ImuWindow> _sorted;
  final Map<int, ImuWindow> _bySecond;

  bool get isEmpty => _sorted.isEmpty;

  /// Finestra del secondo che contiene [tMs], o `null` se quel secondo non
  /// è stato misurato.
  ImuWindow? at(int tMs) => tMs < 0 ? null : _bySecond[tMs ~/ 1000];

  /// Finestre con `tMs` in `[fromMs, toMs]`, estremi inclusi.
  List<ImuWindow> range(int fromMs, int toMs) {
    if (toMs < fromMs) return const [];
    final int start = _lowerBound(fromMs);
    final List<ImuWindow> out = <ImuWindow>[];
    for (var i = start; i < _sorted.length && _sorted[i].tMs <= toMs; i++) {
      out.add(_sorted[i]);
    }
    return out;
  }

  int _lowerBound(int tMs) {
    var lo = 0;
    var hi = _sorted.length;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (_sorted[mid].tMs < tMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}
