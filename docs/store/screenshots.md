# Screenshot per App Store Connect — piano e convenzioni

Le taglie richieste cambiano nel tempo: **si leggono in App Store Connect al
momento del caricamento**, non a memoria. La regola che non cambia è che
uno screenshot preso da un simulatore alla risoluzione nativa di quel
modello ha già le dimensioni giuste per quel modello. Quindi si sceglie il
simulatore, non il numero di pixel:

```bash
xcrun simctl list devicetypes | grep -i 'iPhone'   # il modello più grande disponibile
xcrun simctl list devicetypes | grep -i 'Watch'    # l'Apple Watch Ultra
```

Un'app con watch app richiede anche gli screenshot dell'orologio.

## Regole (non negoziabili)

- **Dati veri.** Ogni schermata mostra una sessione reale del dataset di
  riferimento (E13, U9). Niente numeri inventati, niente empty state
  spacciato per schermata piena: è la stessa regola di data honesty del
  prodotto, e uno screenshot che promette un dato che l'app non calcola è
  un rifiuto 2.3.1.
- **Nessun banner ANTEPRIMA visibile.** Una feature ancora mock non va
  fotografata: si fotografa quando è vera.
- Nessun dato personale di terzi nel feed (usare l'account demo).
- Lingua: uno scatto per lingua, `it` ed `en`, con la stessa sessione.

## Cartelle e nomi

```
docs/store/screenshots/<it|en>/<iphone|watch>/<NN>-<slug>.png
```

`NN` è l'ordine in cui appaiono sulla scheda: il primo screenshot è quello
che decide l'installazione.

## Lista degli scatti

| NN | Dispositivo | Schermata | Deve mostrare |
|---|---|---|---|
| 01 | iPhone | Home | sessione più recente con velocità massima e durata reali |
| 02 | iPhone | Dettaglio sessione | mappa con traccia GPS vera e metriche della stessa sessione |
| 03 | iPhone | Replay del salto | l'arco della quota di un salto vero, con altezza e airtime misurati |
| 04 | iPhone | History | almeno cinque sessioni con date diverse |
| 05 | iPhone | History → grafico trend | il grafico in fondo a History, costruito sulle sessioni dell'account demo (non esiste una schermata Trend a sé) |
| 06 | iPhone | Spot e meteo | previsione vento reale di uno spot esistente |
| 07 | iPhone | Community | feed con post dell'account demo |
| 08 | watch | Start | schermata iniziale con lo sport selezionato |
| 09 | watch | In sessione | velocità e battito durante la registrazione |
| 10 | watch | Riepilogo | riepilogo di fine sessione |

## Automazione (E11.11)

Gli scatti 01-07 li produce un test di integrazione che naviga l'app su
simulatore e salva i PNG nei percorsi sopra; 08-10 arrivano dal simulatore
watchOS. Fallback manuale, sempre valido:

```bash
xcrun simctl boot 'iPhone 17 Pro Max'   # nome preso dal comando in testa
flutter run --release --dart-define-from-file=.env.app
xcrun simctl io booted screenshot docs/store/screenshots/it/iphone/01-home.png
```

I PNG stanno nel repo (sono l'artefatto che si carica): tenerli sotto i
500 KB l'uno, senza cornici né testo sovrapposto aggiunto a mano.
