import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';

/// Invariante di producibilità di una finestra IMU.
///
/// `CMAltimeter` consegna a ~1 Hz e `MotionProvider` tiene la lettura in
/// sample-and-hold sui campioni a 50 Hz: dentro un secondo una finestra
/// riassume **al più due letture distinte**, e quella di fine secondo
/// (`baroAltM`) è per forza una delle due. Una fixture che ne porta tre non è
/// producibile dalla pipeline reale e proverebbe il motore metriche su un
/// input che non esiste.
///
/// Vive qui, e non dentro un singolo file di test, perché vincola **tutte**
/// le finestre che i test costruiscono: quelle dei builder di `synth.dart` e
/// quelle scritte a mano dentro i test del refiner e del rilevatore di
/// errori. Un'invariante che copre solo i builder non impedisce a una
/// fixture inline di violarla.
///
/// Non vincola i test che esercitano il *contratto dei getter* di
/// [ImuWindow] (`test/domain/imu_window_test.dart`): lì servono tre valori
/// distinti proprio per distinguere `baroMinAltM`/`baroMaxAltM` dal
/// sample-and-hold, e la producibilità non c'entra perché nessun motore
/// legge quelle finestre.
void expectProducibleAt1Hz(Iterable<ImuWindow> windows) {
  for (final ImuWindow w in windows) {
    final Set<double?> letture = <double?>{w.minAltM, w.maxAltM, w.baroAltM};
    expect(letture.length, lessThanOrEqualTo(2),
        reason: 'finestra ${w.tMs}: $letture — tre quote distinte in un '
            'secondo non sono producibili a 1 Hz');
    expect(<double?>{w.minAltM, w.maxAltM}.contains(w.baroAltM), isTrue,
        reason: 'finestra ${w.tMs}: la quota di fine secondo è una delle '
            'letture della finestra, non una terza');
  }
}
