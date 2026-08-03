import 'package:flutter_test/flutter_test.dart';
import 'package:kite/main.dart';

void main() {
  testWidgets('app parte e mostra il titolo', (tester) async {
    await tester.pumpWidget(const KiteApp());
    expect(find.text('Kite'), findsOneWidget);
  });
}
