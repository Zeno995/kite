import '../metrics/error_detector.dart';
import '../metrics/foil_metrics.dart';
import '../metrics/speed_stats.dart';
import '../metrics/upwind.dart';
import 'jump.dart';
import 'maneuver.dart';
import 'session_wind.dart';

/// Lanciata quando un blob dichiara una versione più recente di quella che
/// questa build sa leggere (app downgrade, o riga sincronizzata da una
/// versione futura via pull).
class UnsupportedMetricsVersion implements Exception {
  const UnsupportedMetricsVersion(this.found);

  final int found;

  @override
  String toString() =>
      'UnsupportedMetricsVersion: $found > ${SessionMetrics.currentVersion}';
}

class SessionMetrics {
  /// Versione del formato di [toJson]. Alzarla a ogni modifica del blob e
  /// gestire il vecchio formato in [fromJson] (lettura lazy, mai migrazione
  /// di massa delle righe locali).
  ///
  /// v2: `maneuvers[].success` / `entrySpeedMs` / `exitSpeedMs` possono
  /// essere assenti (manovra non giudicabile, A52) e `foil` porta i
  /// contatori di copertura IMU (A50). Entrambi i parser restano tolleranti
  /// verso i blob v1 già in DB: nessuna migrazione di massa.
  ///
  /// v3: blocco `wind` e `maneuvers[].kind` che può mancare (N222). In
  /// lettura vale l'invariante «niente vento, niente etichette»: un blob
  /// senza `wind` viene letto con tutti i `kind` a `null`, qualunque cosa
  /// contenga — i blob v1/v2 ne portano sempre uno, scritto dalla vecchia
  /// convenzione `asse+90°`, ed è esattamente l'etichetta che N222 dichiara
  /// non fondata.
  ///
  /// v4: blocco `upwind` (VMG e angolo al vento persistiti, N223), e più
  /// tardi `jumpsWithoutHeight` (N317) — aggiunto **senza** bump: è additivo
  /// e opzionale in lettura (assente = 0), quindi un blob che lo contiene
  /// resta leggibile da qualunque build che sappia leggere v4 e viceversa.
  /// Alzare la versione qui avrebbe reso illeggibile lo storico alle build
  /// precedenti per un contatore che sanno già ignorare.
  static const int currentVersion = 4;

  final SpeedStats speed;
  final List<Jump> jumps;
  final List<Maneuver> maneuvers;
  final FoilMetrics? foil;
  final List<RidingIssue> issues;

  /// Vento della sessione, `null` quando non è noto (nessuno spot risolto o
  /// forecast non disponibile per quell'ora). Da esso dipendono le etichette
  /// tack/gybe delle manovre: se è `null`, `Maneuver.kind` è `null` (N222).
  final SessionWind? wind;

  /// Statistica di bolina (VMG e angolo medio dal vento). `null` quando il
  /// vento non è noto o quando la sessione non contiene bolina misurata
  /// abbastanza (`UpwindStats.isReliable`, cioè `kMinUpwindPoints` punti):
  /// mai zero, che si leggerebbe come "VMG nulla" (N223). Il gate è lo
  /// stesso che decide se la UI mostra il numero o `—`: qui non arriva nulla
  /// che l'app non sia disposta a mostrare.
  final UpwindStats? upwind;

  /// N317: salti rilevati dal watch ma senza altezza misurabile (altimetro
  /// non disponibile). Non entrano in [jumps] — un 0.00 m in PB, medie e
  /// classifiche sarebbe un dato inventato — ma il conteggio resta visibile
  /// in Session Detail.
  final int jumpsWithoutHeight;

  const SessionMetrics({
    required this.speed,
    required this.jumps,
    required this.maneuvers,
    required this.foil,
    required this.issues,
    this.wind,
    this.upwind,
    this.jumpsWithoutHeight = 0,
  });

  Map<String, dynamic> toJson() => {
        'speed': speed.toJson(),
        'jumps': jumps.map((j) => j.toJson()).toList(),
        'maneuvers': maneuvers.map((m) => m.toJson()).toList(),
        'foil': foil?.toJson(),
        'issues': issues.map((i) => i.toJson()).toList(),
        'wind': wind?.toJson(),
        'upwind': upwind?.toJson(),
        'jumpsWithoutHeight': jumpsWithoutHeight,
      };

  /// [version] è `Sessions.metricsVersion` (o `metrics.v` lato server). I
  /// campi lista assenti valgono `[]`, `foil` assente vale `null`: un blob
  /// v1 scritto da una build precedente non può mai rendere illeggibile lo
  /// storico (C4). Solo `speed` resta obbligatorio: senza velocità il blob è
  /// corrotto, non "vecchio".
  factory SessionMetrics.fromJson(
    Map<String, dynamic> j, {
    int version = currentVersion,
  }) {
    if (version > currentVersion) throw UnsupportedMetricsVersion(version);
    final Object? speed = j['speed'];
    if (speed is! Map) {
      throw FormatException('metrics blob senza speed (version $version)');
    }
    final SessionWind? wind = j['wind'] is Map
        ? SessionWind.fromJson((j['wind'] as Map).cast<String, dynamic>())
        : null;
    final List<Maneuver> maneuvers = _list(j['maneuvers'], Maneuver.fromJson);
    return SessionMetrics(
      speed: SpeedStats.fromJson(speed.cast<String, dynamic>()),
      jumps: _list(j['jumps'], Jump.fromJson),
      // Invariante di lettura: senza `wind` nessuna manovra è etichettata.
      // Ogni blob v1/v2 già in DB porta `kind` sempre valorizzato dalla
      // vecchia convenzione `asse+90°` — la moneta truccata che N222 chiude
      // — e nessun blocco `wind`: leggerlo alla lettera farebbe mostrare
      // "gybes landed" proprio sulle sessioni per cui la schermata dichiara
      // di non conoscere il vento. Le etichette senza vento si scartano in
      // lettura, senza migrazione di massa (fix round 1).
      maneuvers: wind == null
          ? [for (final Maneuver m in maneuvers) m.withKind(null)]
          : maneuvers,
      foil: j['foil'] is Map
          ? FoilMetrics.fromJson((j['foil'] as Map).cast<String, dynamic>())
          : null,
      issues: _list(j['issues'], RidingIssue.fromJson),
      wind: wind,
      upwind: j['upwind'] is Map
          ? UpwindStats.fromJson((j['upwind'] as Map).cast<String, dynamic>())
          : null,
      jumpsWithoutHeight: j['jumpsWithoutHeight'] as int? ?? 0,
    );
  }

  static List<T> _list<T>(Object? raw, T Function(Map<String, dynamic>) parse) {
    if (raw is! List) return const [];
    return [
      for (final Object? e in raw)
        if (e is Map) parse(e.cast<String, dynamic>()),
    ];
  }
}
