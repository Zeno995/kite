class ImuWindow {
  final int tMs;
  final double vertPeakG;
  final double vertRmsG;
  final double baroAltM;

  const ImuWindow({
    required this.tMs,
    required this.vertPeakG,
    required this.vertRmsG,
    required this.baroAltM,
  });

  Map<String, dynamic> toJson() => {
        'tMs': tMs,
        'vertPeakG': vertPeakG,
        'vertRmsG': vertRmsG,
        'baroAltM': baroAltM,
      };

  factory ImuWindow.fromJson(Map<String, dynamic> j) => ImuWindow(
        tMs: j['tMs'] as int,
        vertPeakG: (j['vertPeakG'] as num).toDouble(),
        vertRmsG: (j['vertRmsG'] as num).toDouble(),
        baroAltM: (j['baroAltM'] as num).toDouble(),
      );
}
