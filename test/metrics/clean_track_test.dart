import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/clean_track.dart';

/// Punto di default *valido*: accuratezza 5 m, posizione ferma. I test che
/// vogliono un fix invalido passano `accuracyM: null` esplicitamente.
TrackPoint _p(
  int tMs,
  double speedMs, {
  double? accuracyM = 5,
  double lat = 43.0,
  double lon = 10.0,
}) =>
    TrackPoint(tMs: tMs, lat: lat, lon: lon, speedMs: speedMs, accuracyM: accuracyM);

void main() {
  test('scarta punti con accuratezza GPS oltre soglia', () {
    final List<TrackPoint> out =
        cleanTrack([_p(0, 5, accuracyM: 50), _p(1000, 5, accuracyM: 5)]);
    expect(out, hasLength(1));
    expect(out.single.tMs, 1000);
  });

  test('scarta velocità impossibili (>40 m/s) e negative', () {
    final List<TrackPoint> out = cleanTrack([_p(0, 99), _p(1000, -1), _p(2000, 10)]);
    expect(out, hasLength(1));
    expect(out.single.speedMs, 10);
  });

  test('filtro mediano appiattisce spike isolato di velocità', () {
    final List<TrackPoint> out = cleanTrack([_p(0, 10), _p(1000, 30), _p(2000, 10)]);
    expect(out[1].speedMs, 10); // mediana di [10, 30, 10]
  });

  test('traccia corta (<3 punti) passa invariata dopo i filtri', () {
    final List<TrackPoint> out = cleanTrack([_p(0, 5), _p(1000, 6)]);
    expect(out.map((TrackPoint p) => p.speedMs), [5, 6]);
  });

  // A48 — accuratezza sconosciuta = fix dichiarato non valido dal producer
  test('accuratezza null è scartata: è il valore che il watch usa per «fix non valido»', () {
    expect(cleanTrack([_p(0, 5, accuracyM: null), _p(1000, 5, accuracyM: null)]), isEmpty);

    final List<TrackPoint> mixed = cleanTrack([
      _p(0, 5, accuracyM: null),
      _p(1000, 5),
      _p(2000, 5),
      _p(3000, 5),
    ]);
    expect(mixed, hasLength(3));
    expect(mixed.first.tMs, 1000);
  });

  // A49 — il mediano deve coprire anche il primo e l'ultimo punto
  test('spike di velocità sul PRIMO punto: appiattito dal mediano di bordo', () {
    final List<TrackPoint> out =
        cleanTrack([_p(0, 30), _p(1000, 10), _p(2000, 10), _p(3000, 10)]);
    expect(out.first.speedMs, 10,
        reason: 'un fix in cache con la velocità dell\'auto non può diventare la top speed');
  });

  test('spike di velocità sull\'ULTIMO punto: appiattito dal mediano di bordo', () {
    final List<TrackPoint> out =
        cleanTrack([_p(0, 10), _p(1000, 10), _p(2000, 10), _p(3000, 30)]);
    expect(out.last.speedMs, 10);
  });

  // A49 — semantica di bordo RATIFICATA: mediano a finestra 3 applicato anche
  // ai due estremi con finestra "spostata" ([p0,p1,p2] e [pn-3,pn-2,pn-1]) e
  // finestre lette sempre dall'array PRE-filtro (nessuna cascata).
  // Il letterale [9,10,10,10,11] della prima stesura del brief descriveva una
  // variante diversa (bordi non filtrati + cascata) che lascia in piedi lo
  // spike sul primo punto, quindi non chiude A49 e contraddice i due test di
  // bordo qui sopra: nessuna implementazione può soddisfare entrambi.
  // Non toccare questo atteso senza cambiare la semantica di bordo a monte.
  test('uno spike centrale non sopravvive in nessuna posizione della finestra', () {
    const List<double> input = <double>[9, 10, 35, 10, 11];
    final List<TrackPoint> out = cleanTrack(<TrackPoint>[
      for (int i = 0; i < input.length; i++) _p(i * 1000, input[i]),
    ]);
    final List<double> speeds = out.map((TrackPoint p) => p.speedMs).toList();

    // Finestre: [9,10,35] per i due punti di sinistra, [10,35,10] per il
    // centro, [35,10,11] per i due di destra.
    expect(speeds, <double>[10, 10, 10, 11, 11]);

    // Le due proprietà da cui quel letterale discende, verificate a parte così
    // che una futura variante di bordo non possa passare di soppiatto.
    expect(speeds.contains(35), isFalse,
        reason: 'lo spike non deve sopravvivere in nessuna posizione');
    for (int i = 0; i < speeds.length; i++) {
      final int centre = i == 0 ? 1 : (i == speeds.length - 1 ? speeds.length - 2 : i);
      expect(input.sublist(centre - 1, centre + 2), contains(speeds[i]),
          reason: 'data honesty: ogni velocità in uscita è osservata nella '
              'finestra ORIGINALE attorno al punto, mai un valore inventato '
              'né un valore già filtrato');
    }
  });

  // A54 — plausibilità geometrica
  test('punto geometricamente impossibile scartato (2 km in 1 s)', () {
    final List<TrackPoint> out = cleanTrack([
      _p(0, 10),
      _p(1000, 10, lat: 43.02), // ~2,2 km più a nord in 1 s → 2200 m/s
      _p(2000, 10, lat: 43.0001),
      _p(3000, 10, lat: 43.0002),
    ]);
    expect(out, hasLength(3));
    expect(out.every((TrackPoint p) => p.lat < 43.01), isTrue);
  });

  test('timestamp fermo o all\'indietro scartato (mai una divisione per zero)', () {
    final List<TrackPoint> out = cleanTrack([
      _p(0, 10),
      _p(0, 10, lat: 43.0001), // stesso istante
      _p(1000, 10, lat: 43.0002),
      _p(500, 10, lat: 43.0003), // orologio all'indietro
      _p(2000, 10, lat: 43.0004),
    ]);
    expect(out.map((TrackPoint p) => p.tMs), [0, 1000, 2000]);
  });

  // A54 (avvelenamento dell'ancora) — il primo punto non ha un predecessore
  // contro cui essere validato: un fix in cache in testa diventerebbe l'ancora
  // e scarterebbe tutta la traccia reale che segue.
  test('fix in cache in testa: viene smontato come ancora, la traccia reale sopravvive', () {
    final List<TrackPoint> out = cleanTrack(<TrackPoint>[
      _p(0, 0, lat: 43.02), // fix in cache: 2,2 km a nord, speed 0, accuratezza buona
      for (var s = 1; s <= 5; s++) _p(s * 1000, 10, lat: 43.0 + s * 0.00005),
    ]);
    expect(out.any((TrackPoint p) => p.lat > 43.01), isFalse,
        reason: 'il fix in cache non può restare l\'ancora della traccia');
    expect(out, hasLength(3),
        reason: 'si perdono solo i punti della serie di scarti, non tutta la traccia');
    expect(out.first.tMs, 3000);
    expect(out.last.tMs, 5000);
  });

  test('un solo salto isolato non smonta l\'ancora', () {
    final List<TrackPoint> out = cleanTrack(<TrackPoint>[
      _p(0, 10),
      _p(1000, 10, lat: 43.02), // salto isolato
      _p(2000, 10, lat: 43.0001),
      _p(3000, 10, lat: 43.0002),
    ]);
    expect(out.map((TrackPoint p) => p.tMs), [0, 2000, 3000]);
  });

  test('scarti incoerenti fra loro non smontano l\'ancora', () {
    final List<TrackPoint> out = cleanTrack(<TrackPoint>[
      _p(0, 10),
      _p(1000, 10, lat: 43.02), // 2,2 km a nord
      _p(2000, 10, lat: 42.98), // 4,4 km a sud del precedente: rumore, non traccia
      _p(3000, 10, lat: 43.03), // di nuovo a nord
      _p(4000, 10, lat: 43.0001),
    ]);
    expect(out.map((TrackPoint p) => p.tMs), [0, 4000]);
  });
}
