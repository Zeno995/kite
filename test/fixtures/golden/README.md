# Golden dataset — sessioni reali registrate col Watch Ultra

Questa cartella è la sola fonte di verità misurata del motore metriche (spec §6, §10).
Finché è vuota, `test/fixtures/golden_test.dart` e `GoldenFixtureTests.swift` si
dichiarano **skipped**: nessuna soglia di `lib/metrics/thresholds.dart` o di
`WatchThresholds.swift` può dirsi tarata.

## Come registrarne uno (protocollo, field test E13)

1. Sessione reale col Watch Ultra, minimo 20 minuti, condizioni annotate a mano
   (spot, vento reale in nodi e direzione, tavola/ala).
2. Durante la sessione contare a voce e annotare subito dopo: numero di salti,
   numero di virate e strambate, salto migliore stimato.
3. A sessione chiusa, con l'app in debug: `flutter run` con `--dart-define=KITE_DUMP_PAYLOAD=1`
   scrive il payload grezzo ricevuto dal watch in `Documents/kite-payload-<id>.json`
   (E4.9 persiste già lo stesso blob in `sessions.raw_payload_json`: in alternativa
   estrarlo da lì con `tool/db.sh`).
4. Copiare il file qui come `<data>-<spot>-<sport>.json` **avvolgendolo** nella forma:
   `{"payload": <contenuto del dump>, "truth": { … }}`.
5. Compilare `truth` solo con ciò che è stato **misurato**, mai stimato dal codice:
   `jumpCount`, `maneuverCount`, `bestHeightM` (se c'è un riferimento esterno),
   `distanceM` (se c'è una traccia di confronto), `windDeg` e `windKn` osservati.
   Le chiavi assenti non vengono verificate.
6. Facoltativo ma prezioso: `<stesso nome>.imu.jsonl` con lo stream 50 Hz grezzo
   (una riga JSON per campione: `tMs`, `vertG`, `altM`). È l'unico modo di far
   girare l'algoritmo salti Swift sugli stessi dati del Dart.

## Privacy

I golden contengono coordinate reali. Registrarne solo di spot pubblici e non
committare sessioni che partono da casa: tagliare i primi/ultimi minuti prima
di salvare.
