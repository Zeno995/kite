# Vincoli per il piano 1b (watch app) e fase 2 — dalla review finale fase 1a

Fonte: final whole-branch review del 2026-08-03 (branch feat/fase1a-core).

## Vincolanti per il piano 1b (contratto watch ↔ Dart)

1. **Semantica ack del canale `kite/watch_sync`**: la reply del method call deve
   valere "persistito", non "ricevuto". Lato Dart: rispondere successo solo DOPO
   che `ingestWatchPayload` è completato; lato Swift: il watch conserva il payload
   locale finché non riceve l'ack, poi cancella. Ritrasmissione su mancato ack
   (idempotenza già garantita da `insertOrIgnore`).
2. **Gestione errori di parse lato Dart**: `WatchPayload.fromJson` può lanciare
   `TypeError`/`FormatException` su payload malformati oltre a
   `UnsupportedSchemaError` — il handler del canale deve catturarli e rispondere
   nack (senza crash), lasciando il payload sul watch.
3. **Lifecycle `MethodChannelWatchSync`**: StreamController e handler mai chiusi —
   il consumer (app shell 1b) ne possiede il ciclo di vita.

## Da pianificare in fase 2 (schema/sync)

4. `PRAGMA foreign_keys = ON` in `beforeOpen` (oggi le FK dichiarate non sono applicate).
5. Version marker dentro i blob `metricsJson`/`trackJson` (oggi solo schemaVersion tabellare).
6. Valutare `textEnum` per la colonna `sport` prima della sync Postgres (index-based è fragile).

## Fase calibrazione (dati reali Watch Ultra)

7. Finestra atterraggio salto senza upper bound dedicato (+2000ms): chop slam o
   salto back-to-back può gonfiare `landingPeakG`.
8. Blind spot delle fixture sintetiche: heading solo cardinali 90/270; cadenza
   1Hz perfetta (finestra IMU mancante mid-burst resetta `inPump` e double-conta
   un pump); nessun dropout GPS. Coprire con fixture aggiuntive prima del tuning.
