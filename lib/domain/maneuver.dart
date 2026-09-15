enum ManeuverKind {
  tack,
  gybe;

  static ManeuverKind fromName(String name) => ManeuverKind.values.byName(name);
}

class Maneuver {
  final int tStartMs;
  final int tEndMs;

  /// `null` quando la direzione del vento della sessione non è nota: senza
  /// vento reale non si può dire se una virata è una tack o una gybe, e
  /// l'etichetta "per convenzione" (asse + 90°) era sbagliata in circa metà
  /// delle sessioni (N222). Chi mostra "gybes" deve dire "turns" quando
  /// `kind` è nullo, non indovinare.
  final ManeuverKind? kind;

  /// `null` quando la manovra non è giudicabile: senza una velocità di
  /// ingresso o di uscita misurata non si può dire se è riuscita. Succedeva
  /// a ogni manovra che arrivava a fine traccia (o seguita da uno stop),
  /// che finiva nel DB con `exitSpeedMs: 0` e `success: false` per sempre
  /// (A52). Chi conta i successi deve escludere le manovre con `success`
  /// nullo dal denominatore, non contarle come fallite.
  final bool? success;

  final double? entrySpeedMs;
  final double? exitSpeedMs;

  const Maneuver({
    required this.tStartMs,
    required this.tEndMs,
    required this.kind,
    required this.success,
    required this.entrySpeedMs,
    required this.exitSpeedMs,
  });

  /// Copia con l'etichetta [kind] (o senza, passando `null`). Tutto il resto
  /// — tempi, velocità di ingresso/uscita, esito — resta il valore misurato
  /// quando la manovra è stata rilevata: il vento cambia solo l'etichetta,
  /// mai la manovra (N222).
  Maneuver withKind(ManeuverKind? kind) => Maneuver(
        tStartMs: tStartMs,
        tEndMs: tEndMs,
        kind: kind,
        success: success,
        entrySpeedMs: entrySpeedMs,
        exitSpeedMs: exitSpeedMs,
      );

  Map<String, dynamic> toJson() => {
        'tStartMs': tStartMs,
        'tEndMs': tEndMs,
        'kind': kind?.name,
        'success': success,
        'entrySpeedMs': entrySpeedMs,
        'exitSpeedMs': exitSpeedMs,
      };

  factory Maneuver.fromJson(Map<String, dynamic> j) => Maneuver(
        tStartMs: j['tStartMs'] as int,
        tEndMs: j['tEndMs'] as int,
        kind: j['kind'] == null
            ? null
            : ManeuverKind.fromName(j['kind'] as String),
        success: j['success'] as bool?,
        entrySpeedMs: (j['entrySpeedMs'] as num?)?.toDouble(),
        exitSpeedMs: (j['exitSpeedMs'] as num?)?.toDouble(),
      );
}
