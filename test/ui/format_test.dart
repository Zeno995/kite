import 'package:flutter_test/flutter_test.dart';
import 'package:kite/ui/foundation/format.dart';

void main() {
  test('dayTabLabels: TODAY, TOMORROW, then the real weekday of +2 (A24)', () {
    // 2026-08-07 è venerdì → +2 = domenica.
    expect(dayTabLabels(DateTime(2026, 8, 7)), ['TODAY', 'TOMORROW', 'SUN']);
    // Martedì → giovedì: mai 'TUE'/'WED' fissi.
    expect(dayTabLabels(DateTime(2026, 8, 4)), ['TODAY', 'TOMORROW', 'THU']);
    // Attraversa il cambio mese.
    expect(dayTabLabels(DateTime(2026, 8, 31)), ['TODAY', 'TOMORROW', 'WED']);
  });
}
