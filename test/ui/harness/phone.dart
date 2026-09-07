/// Harness condiviso per i widget test (N7/N295): superficie iPhone reale
/// invece dei 800×600 di default, Dynamic Type iniettabile, assert di
/// overflow e linee guida a11y di flutter_test. Nessun golden: i font veri
/// non sono caricati nei test (Ahem), quindi l'overflow si misura con
/// `takeException`, non con i pixel.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// iPhone 14/15 (390×844 @3x).
const Size kPhoneLogicalSize = Size(390, 844);

/// iPhone SE / 13 mini (375×667 @2x) — la superficie più stretta supportata.
const Size kSmallPhoneLogicalSize = Size(375, 667);

/// Da chiamare PRIMA di `pumpWidget`. Ripristina la view a fine test.
void usePhoneSurface(
  WidgetTester tester, {
  Size logical = kPhoneLogicalSize,
  double dpr = 3.0,
}) {
  tester.view.physicalSize = Size(logical.width * dpr, logical.height * dpr);
  tester.view.devicePixelRatio = dpr;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// Imposta il text scale factor di piattaforma (quello che `MediaQueryData.
/// fromView` legge) — vale per tutto l'albero, MaterialApp compresa.
void useTextScale(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Nessuna eccezione di layout (RenderFlex overflow, assert) durante i pump
/// precedenti.
void expectNoOverflow(WidgetTester tester) {
  final dynamic error = tester.takeException();
  expect(error, isNull, reason: 'eccezione di layout: $error');
}

/// Tap target ≥44pt iOS, tap target etichettati, contrasto testo ≥4.5:1
/// ([contrast] false per widget che dipendono da token corretti solo dopo
/// E6.2).
Future<void> expectA11yGuidelines(
  WidgetTester tester, {
  bool contrast = true,
}) async {
  final SemanticsHandle handle = tester.ensureSemantics();
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  if (contrast) {
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }
  handle.dispose();
}
