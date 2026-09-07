import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'phone.dart';

void main() {
  testWidgets('usePhoneSurface imposta 390×844 logici', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.expand())),
    );
    expect(tester.getSize(find.byType(Scaffold)), const Size(390, 844));
  });

  testWidgets(
    'useTextScale(2.0) raddoppia il testo e takeException rileva un RenderFlex overflow',
    (tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize);
      useTextScale(tester, 2.0);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(children: [Text('X' * 60, maxLines: 1, softWrap: false)]),
          ),
        ),
      );
      final BuildContext ctx = tester.element(find.byType(Row));
      expect(MediaQuery.textScalerOf(ctx).scale(10), 20);
      expect(tester.takeException(), isA<FlutterError>());
    },
  );

  testWidgets('expectA11yGuidelines passa su un bottone 48×48 etichettato', (
    tester,
  ) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 48,
              height: 48,
              child: ElevatedButton(onPressed: () {}, child: const Text('OK')),
            ),
          ),
        ),
      ),
    );
    await expectA11yGuidelines(tester, contrast: false);
  });
}
