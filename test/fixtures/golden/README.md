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
3. **Prerequisito non ancora implementato — bloccante per questo passo.** Oggi
   l'app non conserva il payload grezzo del watch da nessuna parte: `Sessions`
   persiste solo la traccia *ripulita* (`trackJson`, `encodeTrackCompact`) e le
   metriche; nessuna finestra IMU, nessun `jumpsOnDevice`, nessuna colonna
   `raw_payload_json`. Non esiste alcun `--dart-define` di dump.
   Prima del field test va quindi aggiunto il dump del payload così com'è
   arrivato dal watch (è il deliverable di **E4.9**, che introduce
   `raw_payload_json` e `SessionRepository.reanalyze`), oppure un dump
   equivalente temporaneo nel punto di ingresso
   `SessionRepository.ingestWatchPayload` (`lib/data/session_repository.dart:50`),
   che riceve la mappa JSON completa.
   Senza quel dump questa cartella non può essere popolata: la traccia ripulita
   da sola non basta a rigiocare né il motore metriche né il `JumpDetector`.
4. Copiare il dump qui come `<data>-<spot>-<sport>.json` **avvolgendolo** nella forma:
   `{"payload": <contenuto del dump>, "truth": { … }}`. Il `payload` deve essere
   esattamente ciò che `WatchPayload.toJson()` produce: è lo schema che leggono
   entrambi i loader (`test/fixtures/golden.dart` e `GoldenFixtures.swift`).
5. Compilare `truth` solo con ciò che è stato **misurato**, mai stimato dal codice:
   `jumpCount`, `maneuverCount`, `bestHeightM` (se c'è un riferimento esterno),
   `distanceM` (se c'è una traccia di confronto), `windDeg` e `windKn` osservati.
   Le chiavi assenti non vengono verificate.
6. Facoltativo ma prezioso: `<stesso nome>.imu.jsonl` con lo stream 50 Hz grezzo
   (una riga JSON per campione: `tMs`, `vertG`, `altM`; `altM` può mancare o
   essere `null`, gli altri due no). È l'unico modo di far girare l'algoritmo
   salti Swift sugli stessi dati del Dart — e anche questo stream oggi non è
   esposto da nessun dump: va aggiunto insieme a quello del punto 3.
   Una riga malformata è un errore su **entrambi** i loader, mai una riga
   saltata in silenzio: se i due lati leggessero campioni diversi il confronto
   Dart/Swift non direbbe più nulla.

## Privacy

I golden contengono coordinate reali. Registrarne solo di spot pubblici e non
committare sessioni che partono da casa: tagliare i primi/ultimi minuti prima
di salvare.
