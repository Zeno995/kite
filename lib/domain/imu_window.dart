class ImuWindow {
  final int tMs;
  final double vertPeakG;
  final double vertRmsG;

  /// Quota dell'ultimo campione del secondo (sample-and-hold). `null` quando
  /// il barometro non ha prodotto letture (permesso "Movimento e fitness"
  /// negato o altimetro assente).
  ///
  /// Attenzione a cosa questo campo garantisce **oggi**: il tipo è opzionale e
  /// il motore Dart non inventa quote, ma il watch non produce ancora `null`
  /// — `MotionSample.altM` è tuttora un `Double` non-opzionale
  /// (`SessionRecorder.swift`) e `MotionProvider` consegna `0` quando il
  /// barometro manca. Il flag di sessione che permetterà alla UI di mostrare
  /// `—` invece di `0,0` (`SessionSummary.baroAvailable`) arriva con E3.9 e in
  /// questo repo non esiste. Il caso `null` è quindi coperto dai test, non
  /// dalla pipeline reale.
  final double? baroAltM;

  /// Estremi misurati **dentro** la finestra. Assenti nei payload prodotti da
  /// build precedenti del watch.
  final double? baroMinAltM;
  final double? baroMaxAltM;

  const ImuWindow({
    required this.tMs,
    required this.vertPeakG,
    required this.vertRmsG,
    required this.baroAltM,
    this.baroMinAltM,
    this.baroMaxAltM,
  });

  /// Quota minima/massima utilizzabile: gli estremi quando ci sono, altrimenti
  /// l'unica quota che quel payload contiene davvero. Mai un 0 di comodo.
  double? get minAltM => baroMinAltM ?? baroAltM;
  double? get maxAltM => baroMaxAltM ?? baroAltM;

  Map<String, dynamic> toJson() => {
        'tMs': tMs,
        'vertPeakG': vertPeakG,
        'vertRmsG': vertRmsG,
        'baroAltM': baroAltM,
        'baroMinAltM': baroMinAltM,
        'baroMaxAltM': baroMaxAltM,
      };

  factory ImuWindow.fromJson(Map<String, dynamic> j) => ImuWindow(
        tMs: j['tMs'] as int,
        vertPeakG: (j['vertPeakG'] as num).toDouble(),
        vertRmsG: (j['vertRmsG'] as num).toDouble(),
        baroAltM: (j['baroAltM'] as num?)?.toDouble(),
        baroMinAltM: (j['baroMinAltM'] as num?)?.toDouble(),
        baroMaxAltM: (j['baroMaxAltM'] as num?)?.toDouble(),
      );
}
