# Protocollo di field test — Apple Watch Ultra + iPhone

Quattordici scenari eseguibili dal founder con il proprio Apple Watch Ultra e il proprio iPhone. Sono i difetti che nessun test automatico può falsificare: perdita di GPS sott'acqua, orologio che si riavvia a metà sessione, telefono fuori portata, batteria su cinque ore, altezza di un salto vero. Ogni scenario dice cosa deve essere già stato fatto (`Richiede`), cosa si guarda, cosa si annota.

Regola d'oro: **si annota anche quando va bene**. Un "OK" senza numeri non è un esito, è un'impressione. Il modulo in fondo (`FR`) è il formato in cui si registrano gli esiti; una copia compilata per uscita va in `docs/notes/field-test-runs/<AAAA-MM-GG>.md`.

Convenzioni: `F<n>` è l'id stabile dello scenario, citabile dal piano e dai commit; `U<n>` rimanda a `docs/notes/prerequisiti-utente.md`; gli uid `A<n>`/`N<n>`/`C<n>` rimandano a `docs/notes/2026-09-05-release-audit.md`.

## Preparazione comune

Da fare **una volta per uscita**, prima di entrare in acqua:

1. **Build tracciabile.** `./scripts/deploy_adhoc.sh --app-id <N>` (richiede U7 e U8) e installazione OTA su iPhone e polso. Annotare la versione e il build number mostrati nel footer del profilo: senza, un esito non è riconducibile a una revisione del codice.
2. **Disinstallare ogni build di debug precedente** dall'iPhone. Il seed di sviluppo (`N177`) vive nello stesso database `kite` della build di distribuzione: se resta, quattro sessioni finte (Lo Stagnone, PB 8,42 m, Punta San Teodoro) compaiono nello storico e possono finire pubblicate nel feed.
3. **Carica**: watch ≥90%, iPhone ≥80%. Modalità Risparmio energetico **disattivata** su entrambi (altrimenti F7 misura il risparmio energetico, non il campionamento adattivo).
4. **Permessi**: alla prima sessione dopo l'installazione, accettare Posizione ("Durante l'uso") e Salute sul watch. Chi vuole verificare il diniego dei permessi lo fa in una sessione dedicata, mai in quella di misura.
5. **Ora e fuso**: entrambi i dispositivi su ora automatica. Annotare l'ora d'inizio dell'uscita a orologio (serve per incrociare i timestamp).
6. **Sentry attivo** (U17): se un crash arriva, l'evento vale più di qualunque descrizione a memoria.

Materiale: telefono in sacchetto stagno o in auto a distanza nota, un secondo dispositivo per gli scenari a due device (F11), blocco note impermeabile o memo vocale per annotare in spiaggia.

---

## Scenari — registrazione al polso

### F1 — Sessione kite completa, dal polso al feed

- **Copre:** A5, A30, N232, N231, N268, N167, N177
- **Richiede:** E3 completo (registrazione watch), E1 (sync), E4 (metadati sessione). Prerequisiti utente U7, U8.
- **Durata:** una sessione reale di 45-90 minuti.

**Precondizioni**

- Preparazione comune eseguita; nessuna sessione in sospeso nell'outbox del watch (l'app al polso si apre su `idle`, non su un riepilogo).
- iPhone acceso, in borsa a riva, app **chiusa** (non in background).

**Passi**

1. Al polso: aprire Kite, scegliere **Kite**, avviare. Annotare l'ora esatta di avvio.
2. Attendere il fix GPS prima di entrare in acqua (l'indicatore di segnale deve essere pieno) e restare fermi 30 secondi in spiaggia: serve una baseline con l'orologio già acceso.
3. Navigare normalmente, con almeno 5 salti volontari e almeno 3 virate/strambate per bordo.
4. Uscire dall'acqua, premere **Stop** e confermare; controllare il riepilogo al polso (durata, distanza, salti, altezza massima) e annotarlo *prima* di guardare il telefono.
5. Aprire l'app sull'iPhone. Attendere l'ingest.
6. Aprire la sessione, compilare note/feeling/gear, pubblicarla con visibilità **Pubblica**.
7. Aprire la tab Feed e verificare che la sessione ci sia, con la traccia reale (non un tracciato decorativo).

**Esito atteso**

- Il riepilogo al polso e il dettaglio sull'iPhone coincidono su durata, distanza, numero di salti e altezza massima (scarti ammessi solo per gli arrotondamenti mostrati).
- La traccia sul telefono inizia dove è iniziata la sessione, non a coordinate (0,0) né in un punto visitato prima dell'avvio (`A5`).
- Il numero di salti sul telefono non è mai **inferiore** a quello del polso: il refiner corregge le altezze, non elimina salti.
- Nessuna sessione fantasma nello storico, nessuna delle quattro sessioni di seed (`N177`).
- Premendo **Stop** l'app al polso resta reattiva: la codifica del payload non blocca la UI (`N268`).

**Da registrare**

- Ora di avvio e di stop, durata, distanza, salti, altezza massima: come letti al polso **e** come letti sull'iPhone.
- Secondi trascorsi fra lo Stop al polso e la comparsa della sessione sull'iPhone.
- Primo punto della traccia sulla mappa: corrisponde al punto di partenza reale? sì/no.
- Screenshot del riepilogo watch e del dettaglio sessione.

---

### F2 — Sessione wing/foil completa

- **Copre:** N172, N87, N236
- **Richiede:** E3 (sport persistito), E2 (rilevamento foil), E5 (nessun "FOIL" sulle sessioni kite).
- **Durata:** una sessione reale di 45-90 minuti.

**Precondizioni**

- F1 già eseguito almeno una volta con esito noto (serve un termine di paragone sullo stesso spot).
- Attrezzatura foil registrata nel quiver, così la sessione può essere collegata alla tavola giusta.

**Passi**

1. Al polso: aprire Kite e verificare che lo sport proposto sia quello dell'ultima sessione (persistenza, `N172`); selezionare **Wing**.
2. Uscire e navigare con almeno 10 minuti continuativi in volo sul foil e almeno 2 minuti di pompaggio/dislocamento.
3. Fermarsi in acqua per 3-4 minuti senza scendere dalla tavola (verifica che il tempo fermo non venga contato come tempo in volo).
4. Rientrare, fermare la sessione, annotare il riepilogo al polso.
5. Sull'iPhone: aprire il dettaglio, collegare l'attrezzatura, controllare il tempo in foil e il confronto con la durata totale.

**Esito atteso**

- Il tempo in foil è plausibile rispetto al vissuto (scarto entro il 15% dalla stima a memoria) e **non** coincide con la durata totale.
- La sessione è etichettata Wing ovunque: home, storico, dettaglio, feed.
- L'altezza dei salti, se mostrata, è preceduta da `≈` (`N236`): è una stima, non una misura certificata.
- Nessun toggle o etichetta "FOIL" compare sulla sessione kite di F1 (`N87`).

**Da registrare**

- Tempo in foil dichiarato dall'app e tempo in foil percepito.
- Sport mostrato in ciascuna delle quattro schermate.
- Screenshot del dettaglio sessione.

---

### F3 — Stop con iPhone irraggiungibile

- **Copre:** A32, A87, N160, N161, N166
- **Richiede:** E3.10 e E3.11 (outbox watch, quarantena inbox, ack senza race).
- **Durata:** 30 minuti di sessione + 10 minuti di verifica.

**Precondizioni**

- iPhone **spento** (non solo lontano: spento) oppure lasciato a casa, fuori dalla portata Bluetooth e da qualunque Wi-Fi condiviso.
- Watch senza connessione cellulare attiva verso l'iPhone.

**Passi**

1. Avviare e completare al polso una sessione di almeno 20 minuti con qualche salto, poi fermarla.
2. Verificare al polso lo stato del trasferimento: deve dichiarare esplicitamente che la sessione è in attesa dell'iPhone, non "inviata" (`N166`).
3. Restare 10 minuti con l'iPhone ancora spento; avviare e completare una **seconda** sessione breve (5 minuti).
4. Accendere l'iPhone senza aprire Kite; attendere 2 minuti.
5. Aprire Kite sull'iPhone.

**Esito atteso**

- Entrambe le sessioni arrivano, nell'ordine in cui sono state registrate, e nessuna delle due va persa (`A32`: la vecchia inbox teneva solo l'ultimo file per avvio).
- Nessun duplicato nello storico dopo la seconda apertura dell'app: l'ack è idempotente (`A87`).
- Al polso l'outbox torna vuota solo **dopo** che le sessioni compaiono sull'iPhone, mai prima.
- Nessuna ritrasmissione integrale di tutto lo storico a ogni riconnessione (`N161`).

**Da registrare**

- Stato mostrato al polso dopo lo stop e dopo la riconnessione (testo esatto).
- Quante sessioni sono arrivate e in quanto tempo dall'apertura dell'app.
- Numero di righe nello storico prima e dopo (per il controllo duplicati).

---

### F4 — Reboot del watch a metà sessione

- **Copre:** N151, N169, A29, N230
- **Richiede:** E3.2 (recovery HKWorkoutSession) e E3.4 (sweep di recovery che non tocca la sessione viva).
- **Durata:** 40 minuti.

**Precondizioni**

- iPhone a riva, raggiungibile.
- Sessione in corso da almeno 15 minuti, con almeno 2 salti già fatti (servono dati da recuperare).

**Passi**

1. Avviare una sessione kite e navigare 15 minuti.
2. Uscire un attimo, tenere premuti insieme corona e tasto laterale finché il watch non si riavvia (spegnimento forzato).
3. Ad avvio completato, riaprire Kite e osservare cosa propone.
4. Se l'app propone di riprendere: riprendere e navigare altri 10 minuti, poi fermare normalmente.
5. Se l'app **non** propone di riprendere: fermare, poi verificare sull'iPhone quante sessioni sono arrivate.
6. Avviare subito una sessione nuova di 5 minuti (verifica del restart rapido, `N169`).

**Esito atteso**

- I dati registrati prima del reboot non vanno persi: arrivano sull'iPhone come sessione completa o come sessione parziale dichiarata tale — mai come sessione dalla durata giusta e traccia vuota.
- Nessuna sessione viene troncata o cancellata dalla sweep di recovery mentre un'altra è in corso (`A29`).
- Il buffer non viene ri-appeso: nessun tratto di traccia duplicato attorno all'istante del reboot (`N230`).
- La sessione avviata subito dopo lo stop usa un workout nuovo e non eredita dati dalla precedente (`N169`).

**Da registrare**

- Ora del reboot, ora di ripresa, durata registrata prima e dopo.
- Cosa ha proposto l'app all'avvio (testo esatto o screenshot).
- Sessioni arrivate sull'iPhone: quante, con quali durate.
- Eventuale evento Sentry.

---

### F5 — Force quit dell'app iPhone prima dell'apertura

- **Copre:** N154, N155
- **Richiede:** E3.10 (handshake `ready` fra Swift e Dart, drain nel ciclo scene).
- **Durata:** 20 minuti.

**Precondizioni**

- Almeno **due** sessioni in attesa nell'outbox del watch (si ottengono con F3, oppure registrandone due con l'iPhone spento).
- App iPhone terminata con lo swipe dal selettore (force quit), non solo in background.

**Passi**

1. Con l'iPhone acceso e l'app terminata, riaccendere il Bluetooth e attendere che i file vengano consegnati (il sistema li consegna anche ad app chiusa).
2. Aprire l'app e cronometrare quanto passa prima che le sessioni compaiano.
3. Fare di nuovo force quit **senza** attendere, riaprire l'app e verificare che non manchi nulla.
4. Mettere l'app in background con il tasto Home, tornare in primo piano e verificare che non compaiano duplicati.

**Esito atteso**

- **Tutte** le sessioni in attesa vengono ingerite in un solo avvio: la vecchia implementazione drenava l'inbox prima che Dart registrasse l'handler e perdeva tutto tranne l'ultimo file (`N155`).
- Il ritorno in primo piano rilancia il drain (`N154`: con `UIScene`, `applicationDidBecomeActive` non viene mai chiamato).
- Nessun duplicato dopo il secondo avvio.

**Da registrare**

- Numero di sessioni in attesa prima e numero arrivate dopo ciascun avvio.
- Secondi dall'apertura alla comparsa.
- Se qualcosa è rimasto indietro: quale sessione e cosa dice lo stato al polso.

---

### F6 — Dropout GPS in acqua

- **Copre:** N157, N317, N307, N156
- **Richiede:** E3.3 (permessi attesi prima di registrare), E3.7 (UI live non agganciata al GPS), E3.9 (altimetro negato).
- **Durata:** 30 minuti.

**Precondizioni**

- Sessione kite avviata normalmente, con fix GPS acquisito.
- Water Lock inserito (è la condizione reale d'uso: polso in acqua, schermo bloccato).

**Passi**

1. Navigare 5 minuti normalmente, poi immergere volontariamente il polso e tenerlo sott'acqua a più riprese (bordi con il braccio in acqua, cadute).
2. Osservare al polso, quando lo schermo è visibile, se durata e cronometro continuano ad avanzare durante l'assenza di fix.
3. Provocare almeno un'interruzione lunga (≥60 secondi senza fix): braccio in acqua o corpo fra antenna e cielo.
4. Rientrare, fermare la sessione, annotare durata e distanza al polso.
5. Sull'iPhone: aprire la traccia e cercare i buchi.

**Esito atteso**

- Il cronometro e la durata **non si congelano** durante il dropout: la UI live è agganciata all'orologio, non all'arrivo dei fix (`N157`).
- La distanza non salta: i tratti senza fix non vengono chiusi con una retta che attraversa la spiaggia (plausibilità geometrica, E2).
- Se l'altimetro non è disponibile o è stato negato, l'altezza dei salti mostra `—` e non `0` (`N317`).
- Se la Posizione fosse negata, l'app lo dice e non avvia la registrazione (`N156`, `N307`) — da verificare in una sessione dedicata, revocando il permesso da Impostazioni.

**Da registrare**

- Durata dell'interruzione più lunga (a cronometro) e comportamento della UI durante quell'intervallo.
- Distanza al polso vs distanza sull'iPhone.
- Screenshot della traccia con i buchi cerchiati.
- Numero di salti persi o inventati attorno ai dropout.

---

### F7 — Autonomia su cinque ore

- **Copre:** N152, N36, N168, N164
- **Richiede:** E3.5 (auto-stop con conferma), E3.9 (campionamento adattivo).
- **Durata:** 5 ore continuative di sessione attiva.

**Precondizioni**

- Watch al 100%, Risparmio energetico disattivato, quadrante e luminosità nelle condizioni d'uso abituali.
- Non serve navigare per cinque ore: bastano una sessione avviata e il watch al polso, con almeno due tratti di attività reale (inizio e fine). Il consumo a riposo è comunque rappresentativo del campionamento.

**Passi**

1. Avviare una sessione e annotare la percentuale di batteria.
2. Annotare la percentuale a ogni ora piena (5 letture).
3. All'ora 2 restare inattivi 20 minuti: l'auto-stop deve **chiedere** conferma, non fermare da solo (`N36`, `N168`).
4. Rispondere "continua" e proseguire.
5. Alla quinta ora fermare la sessione e verificare durata e formattazione (ore, non solo minuti — `N164`).

**Esito atteso**

- Consumo ≤18%/ora in media, cioè sessione da 5 ore completabile con margine su un Watch Ultra.
- Il campionamento adattivo riduce la frequenza nei tratti fermi senza perdere l'inizio dei tratti attivi (`N152`).
- L'auto-stop propone, non decide: nessuna sessione chiusa a insaputa dell'utente.
- La durata è mostrata come `4:58` o `4 h 58 m`, mai come `298` minuti o `58:xx` (`N164`).

**Da registrare**

- Sei letture di batteria (0h, 1h, 2h, 3h, 4h, 5h) e la temperatura ambiente.
- Testo esatto della richiesta di auto-stop e istante in cui è comparsa.
- Durata finale come mostrata al polso e sull'iPhone.
- Se il watch si è spento prima delle 5 ore: a che ora e con quale percentuale residua registrata.

---

### F8 — Salti misurati contro un riferimento

- **Copre:** N228, N229, N315, N227, N221
- **Richiede:** il protocollo e il formato di `docs/notes/golden-dataset.md` (E13.4) già scritti, e un riferimento indipendente (U9).
- **Durata:** 60-90 minuti in acqua + 60 minuti di elaborazione.

**Precondizioni**

- Vento stabile 12-20 kt, acqua piatta o onda corta: servono salti ripetibili, non condizioni estreme.
- Riferimento indipendente attivo per l'intera sessione (secondo dispositivo che misura i salti, oppure ripresa video da riva con un riferimento di scala noto — dettagli in `docs/notes/golden-dataset.md`).
- Orologio sincronizzato con il riferimento: annotare l'ora al secondo su entrambi prima di partire.

**Passi**

1. Eseguire almeno 20 salti dichiarati a voce o annotati, alternando: 5 salti bassi (<1 m), 10 salti medi, 5 salti alti quanto possibile.
2. Includere volontariamente almeno 3 **atterraggi morbidi** (in acqua, senza impatto secco): sono il caso che il rilevatore chiude male (`N228`).
3. Includere almeno 2 salti lunghi, con hang time percepito oltre i 4 secondi (`N229`: oltre i 5 secondi di airtime il salto veniva scartato in silenzio).
4. Fermare la sessione e annotare subito, prima di guardare i numeri, quanti salti si crede di aver fatto.
5. Scaricare i dati come descritto in `docs/notes/golden-dataset.md` e compilare il manifest.

**Esito atteso**

- Il numero di salti rilevati è entro ±2 rispetto al conteggio del riferimento, e nessun salto lungo manca all'appello.
- Gli atterraggi morbidi producono un airtime plausibile, non un valore esteso fino al colpo di chop successivo.
- Le altezze non sono sistematicamente più basse del riferimento (`N315`): se lo sono, il bias misurato è esattamente il numero che serve a E2 per correggere la baseline.
- Nessuna schermata dell'app dichiara una tolleranza numerica non ancora calibrata (`N221`): finché il dataset non è elaborato, il testo corretto è "stima non ancora calibrata".

**Da registrare**

- Tabella salto per salto: ora, altezza del riferimento, altezza dell'app, airtime dell'app, tipo di atterraggio (secco/morbido).
- Conteggio percepito, conteggio del riferimento, conteggio dell'app.
- Condizioni: vento (kt), stato del mare, attrezzatura, peso del rider.
- File grezzi archiviati e nome del manifest prodotto.

---

## Come registrare gli esiti

Una copia del modulo per ogni uscita, in `docs/notes/field-test-runs/<AAAA-MM-GG>.md`. Gli scenari non eseguiti si lasciano vuoti, non si dichiarano OK.

### FR — modulo di rapporto

```
# Field test <AAAA-MM-GG> — <spot>

Build: <versione>+<build>  ·  commit: <sha>
Watch: Apple Watch Ultra <modello>, watchOS <versione>, batteria iniziale <n>%
iPhone: <modello>, iOS <versione>
Condizioni: vento <n> kt <direzione>, mare <stato>, aria <n> °C, acqua <n> °C

| Scenario | Esito | Note |
|---|---|---|
| F1 | ok / ko / non eseguito | |
| F2 | | |
| F3 | | |
| F4 | | |
| F5 | | |
| F6 | | |
| F7 | | |
| F8 | | |

## Numeri raccolti
<una riga per ogni voce "Da registrare" degli scenari eseguiti>

## Anomalie
<una riga per anomalia: cosa è successo, a che ora, cosa mostrava lo schermo,
se c'è un evento Sentry e con quale id>

## Difetti nuovi da aprire
<uid provvisorio, file sospetto se noto, come riprodurre>
```
