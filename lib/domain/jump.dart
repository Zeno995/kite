class Jump {
  final int tTakeoffMs;
  final int airtimeMs;
  final double heightM;
  final double landingPeakG;

  const Jump({
    required this.tTakeoffMs,
    required this.airtimeMs,
    required this.heightM,
    required this.landingPeakG,
  });

  Map<String, dynamic> toJson() => {
        'tTakeoffMs': tTakeoffMs,
        'airtimeMs': airtimeMs,
        'heightM': heightM,
        'landingPeakG': landingPeakG,
      };

  factory Jump.fromJson(Map<String, dynamic> j) => Jump(
        tTakeoffMs: j['tTakeoffMs'] as int,
        airtimeMs: j['airtimeMs'] as int,
        heightM: (j['heightM'] as num).toDouble(),
        landingPeakG: (j['landingPeakG'] as num).toDouble(),
      );
}
