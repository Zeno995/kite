class ImuWindow {
  final int tMs;
  final double vertPeakG;
  final double vertRmsG;

  /// Quota dell'ultimo campione del secondo (sample-and-hold). `null` quando
  /// il barometro non ha prodotto letture (permesso "Movimento e fitness"
  /// negato o altimetro assente).
  ///
  /// Da E3.9 il caso `null` arriva davvero dalla pipeline: `MotionSample.altM`
  /// è opzionale e `MotionProvider` non consegna più `0` quando il barometro
  /// manca. Il flag di sessione che ne discende
  /// (`SessionSummary.baroAvailable`) è ciò che fa mostrare `—` invece di
  /// `0,0` — vedi `analyzeSession`, che senza barometro non produce salti.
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
