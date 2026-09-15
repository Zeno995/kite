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

## Scenari — account, backend e premium

### F9 — Login Sign in with Apple end-to-end

- **Copre:** N130, N147, N146, A18
- **Richiede:** E1.7 (seam Apple, sessione nel Keychain, owner dell'onboarding) e E4.1 (logout raggiungibile). Prerequisito utente U2 (provider Apple abilitato sul progetto live).
- **Durata:** 30 minuti.

**Precondizioni**

- App installata da build di distribuzione (non da `flutter run`: il flusso Apple si comporta diversamente con l'app firmata in sviluppo su un bundle id diverso).
- Nessuna sessione attiva: se serve, prima eseguire il logout.
- Almeno una sessione registrata **prima** del login (il tracking non richiede account: spec §8).

**Passi**

1. Aprire l'app da sloggati, registrare o avere già in locale una sessione, e verificare che sia visibile nello storico senza alcun login.
2. Profilo → Accedi → Sign in with Apple; scegliere **"Nascondi la mia email"** (è il caso che rompe le assunzioni sull'indirizzo).
3. A login avvenuto, controllare che il nome mostrato sia quello scelto nell'onboarding e non un placeholder.
4. Chiudere l'app con force quit e riaprirla: la sessione deve essere ancora attiva (persistenza nel Keychain, `N147`).
5. Riavviare l'iPhone e riaprire l'app: ancora loggato.
6. Profilo → Esci: verificare che il feed, il profilo e la leaderboard tornino allo stato da sloggati e che le sessioni locali restino.
7. Rifare il login: verificare di ritrovare lo stesso account e le proprie sessioni pubblicate.

**Esito atteso**

- Il login riesce al primo tentativo: se il provider Apple non fosse abilitato sul progetto live si otterrebbe `Unsupported provider: provider is not enabled` (`N130`), che è esattamente ciò che questo scenario esiste per escludere.
- La sessione sopravvive a force quit e a riavvio del telefono.
- Il logout non cancella né pubblica nulla: le sessioni locali restano, l'outbox non pubblicata resta in attesa.
- Le preferenze di onboarding non vengono attribuite a un altro utente dopo il cambio account (`N146`).

**Da registrare**

- Esito di ogni passo, con il testo esatto di eventuali errori.
- Se l'email è nascosta: quale indirizzo relay ha assegnato Apple (serve per riconoscere l'account nel dashboard).
- Numero di sessioni locali prima del login, dopo il login e dopo il logout.

---

### F10 — Publish → feed, con traccia su Storage

- **Copre:** C0, N142, N100, N149, N150, N141
- **Richiede:** E1.4/E1.5 (pubblicazione atomica, outbox con owner), E1.16 (pull delle proprie sessioni), E4.6 (visibilità modificabile).
- **Durata:** 45 minuti.

**Precondizioni**

- F9 superato, account attivo.
- Almeno tre sessioni locali, di cui una registrata **prima** del login.

**Passi**

1. Pubblicare una sessione con visibilità **Privata**; aprire il feed da un altro account (o da sloggati) e verificare che **non** compaia (`C0`).
2. Pubblicare una seconda sessione come **Pubblica**; verificarne la comparsa nel feed e l'apertura del dettaglio con la traccia reale.
3. Mettere l'iPhone in modalità aereo, pubblicare la terza sessione, verificare che l'app dichiari lo stato "in attesa" e non un successo.
4. Riattivare la rete e verificare che la pubblicazione si completi da sola, senza riaprire nulla.
5. Cambiare la visibilità della sessione pubblica in Privata e verificare che sparisca dal feed dell'altro dispositivo.
6. Disinstallare l'app, reinstallarla dalla stessa build, rifare il login: verificare che le sessioni **pubblicate** tornino nello storico (`N141`).

**Esito atteso**

- La sessione privata non è mai visibile ad altri, né nel feed né aprendo l'URL del dettaglio.
- La pubblicazione offline non produce mai un falso successo, e si completa al ritorno della rete senza intervento.
- Nessuna sessione pubblicata a metà: o compaiono riga, metriche e traccia, o non compare nulla (`N150`).
- Dopo la reinstallazione, le sessioni non pubblicate sono perse (è atteso: sono locali) mentre le pubblicate tornano.
- Se una metrica sfora i limiti del server (per esempio un salto oltre 40 m da un glitch barometrico), l'app lo dice e mette la sessione in quarantena con un messaggio comprensibile — non ritenta all'infinito (`N100`).

**Da registrare**

- Per ciascuna delle tre pubblicazioni: esito, secondi impiegati, stato mostrato in UI.
- Cosa si vede dall'altro account per la sessione privata (screenshot).
- Elenco delle sessioni presenti prima e dopo la reinstallazione.

---

### F11 — Realtime su due dispositivi

- **Copre:** A33, N258, N121, A34
- **Richiede:** E1.11 e E1.12 (feed e post aperto, realtime senza callback su ref disposto).
- **Durata:** 30 minuti.

**Precondizioni**

- Due dispositivi con due account distinti (il secondo può essere un iPad o un secondo iPhone; per questo scenario non serve il watch).
- Una sessione pubblica di F10 aperta su entrambi, sulla stessa schermata di dettaglio.

**Passi**

1. Dal dispositivo B commentare il post; osservare il dispositivo A senza toccarlo.
2. Dal dispositivo B mettere una reazione; osservare A.
3. Su A tornare al feed **mentre** B commenta ancora (verifica che nessuna callback arrivi su uno stato già smontato, `A33`).
4. Su A bloccare l'utente B e verificare che i commenti di B spariscano dal post e dal feed (`N121`).
5. Su B pubblicare una sessione nuova mentre A è sul feed: verificare cosa succede senza pull-to-refresh e dopo il pull-to-refresh.

**Esito atteso**

- Commenti e reazioni compaiono su A entro pochi secondi, senza refresh manuale.
- I contatori (commenti, reazioni) sul feed e sul dettaglio restano allineati fra loro (`A34`).
- Uscire dalla schermata durante un aggiornamento non provoca crash né errori: prima della correzione una callback realtime poteva arrivare su un `ref` già disposto.
- Dopo il blocco, i contenuti di B spariscono da entrambe le schermate senza riaprire l'app.

**Da registrare**

- Latenza percepita di ogni aggiornamento (secondi).
- Contatori prima/dopo su entrambi i dispositivi.
- Eventuali crash o eventi Sentry, con l'azione che li ha preceduti.

---

### F12 — Token scaduto e 401 reale

- **Copre:** N143, A12, A44, A8
- **Richiede:** E1.4 (classificazione degli errori: offline ≠ token invalido) ed E1.5 (ripresa dopo 401, dead-letter dell'outbox).
- **Durata:** 40 minuti, con un'attesa lunga.

**Precondizioni**

- Account attivo su un dispositivo, almeno una sessione **non** ancora pubblicata in coda.
- Accesso al dashboard Supabase per revocare le sessioni dell'utente.

**Passi**

1. Mettere l'iPhone in modalità aereo e provare a pubblicare: l'errore deve parlare di rete, non di autenticazione (`N143`: un `AuthRetryableFetchException` da assenza di rete veniva scambiato per 401 e metteva in pausa il worker per sempre).
2. Riattivare la rete: la pubblicazione riparte da sola.
3. Dal dashboard Supabase → Authentication → Users → l'utente → *Sign out user* (revoca dei refresh token).
4. Sul telefono, con l'app aperta, tentare una pubblicazione e un'azione sul feed.
5. Rifare il login e verificare che la coda riparta senza perdere la sessione in attesa.
6. Sfilare la rete a metà di una pubblicazione (aereo durante l'upload della traccia) e ripetere due o tre volte, per vedere se la sessione entra in dead-letter o continua a ritentare.

**Esito atteso**

- Offline e token invalido producono messaggi diversi e comportamenti diversi: il primo ritenta con backoff, il secondo chiede di rientrare.
- Dopo il nuovo login la coda riparte **senza riavviare l'app** (`A12`: la pausa per auth era irreversibile).
- Una sessione che fallisce ripetutamente finisce in dead-letter con un motivo leggibile, non in un ciclo infinito (`A44`).
- Un errore di rete sul feed non lo lascia rotto fino al riavvio: il pull-to-refresh recupera (`A8`).

**Da registrare**

- Testo esatto dei messaggi d'errore nei due casi (offline vs token revocato).
- Se la coda è ripartita da sola dopo il login: sì/no e in quanti secondi.
- Numero di tentativi prima della dead-letter e motivo mostrato.

---

### F13 — Cancellazione dell'account

- **Copre:** N93, N140, N237, A82, A76
- **Richiede:** E9 (Edge Function `delete_account`, riga in Profilo, revoca del token Apple). Prerequisiti utente U11 (chiave SIWA) e U14 (deploy della function).
- **Durata:** 40 minuti. **Irreversibile**: usare un account di prova, mai il proprio.

**Precondizioni**

- Account di prova con: profilo completo con avatar, almeno due sessioni pubblicate con traccia, un commento su un post altrui, un gruppo spot creato da lui (serve a verificare `A82`), un follow e un blocco.
- Un secondo dispositivo loggato con l'account principale, per osservare cosa resta visibile.

**Passi**

1. Dal profilo dell'account di prova: Impostazioni → Elimina account; leggere il testo della conferma e confermare.
2. Osservare cosa fa l'app subito dopo: deve tornare allo stato da sloggati.
3. Dal secondo dispositivo, aggiornare il feed e la pagina dello spot group creato dall'account cancellato.
4. Dal dashboard Supabase, verificare: `auth.users` senza la riga, `profiles`/`sessions`/`comments` senza righe dell'utente, bucket `tracks/<uid>/` e `avatars/<uid>/` vuoti, `spot_groups.created_by` a null per il gruppo creato.
5. Tentare il login con lo stesso Apple ID: deve creare un account **nuovo**, vuoto.
6. Su iPhone: Impostazioni → il proprio nome → Password e sicurezza → App che usano Apple ID: **Kite non deve più comparire** (revoca del token, `N93`).

**Esito atteso**

- Nessun dato dell'utente sopravvive: righe, file traccia e avatar spariscono.
- La cancellazione non fallisce con violazione di chiave esterna sul gruppo spot (`A82`): il gruppo resta, senza autore.
- Il token Apple è revocato: è un requisito esplicito di Apple per le app che usano Sign in with Apple, e la sua assenza è motivo di rifiuto in review (5.1.1(v)).
- I commenti dell'utente cancellato spariscono anche dagli altri dispositivi, senza lasciare righe "utente sconosciuto" con contenuto visibile.

**Da registrare**

- Testo esatto della schermata di conferma.
- Esito di ciascuna delle verifiche del passo 4 (una riga per tabella/bucket).
- Kite compare ancora fra le app collegate all'Apple ID? sì/no.
- Secondi impiegati dalla conferma alla schermata da sloggati.

---

### F14 — Acquisto in sandbox

- **Copre:** N128, C3, A19
- **Richiede:** E10 (paywall StoreKit, entitlement, verifica lato server). Prerequisiti utente U3, U4, U12, U13.
- **Durata:** 45 minuti.

**Precondizioni**

- Prodotti `com.enzocorsiero.kite.pro.monthly` e `com.enzocorsiero.kite.pro.yearly` in stato *Ready to Submit* in App Store Connect.
- Sandbox tester configurato in Impostazioni → App Store → Account Sandbox.
- Account di prova **senza** abbonamento attivo.

**Passi**

1. Aprire il paywall e leggere i prezzi: devono arrivare da StoreKit, non da costanti nel codice, e la percentuale di risparmio deve essere calcolata sui due importi reali (`C3`).
2. Verificare che ci siano i link a informativa privacy e termini e il bottone **Ripristina acquisti**: App Review li controlla sempre.
3. Acquistare l'abbonamento mensile con l'account sandbox.
4. Verificare che le funzioni premium si sblocchino (Coach, trend avanzati, spot intelligence, export GPX) e che il profilo mostri lo stato reale dell'abbonamento, non un "ACTIVE" finto (`A19`).
5. Chiudere l'app forzatamente e riaprirla: l'abbonamento deve risultare ancora attivo, perché lo stato viene dal server e non dalla memoria.
6. Disinstallare, reinstallare, rifare il login e premere **Ripristina acquisti**: l'abbonamento torna.
7. Attendere il rinnovo sandbox (cinque minuti per il mensile) e verificare che l'abbonamento resti; poi disdirlo dalle impostazioni sandbox e verificare che alla scadenza le funzioni premium si richiudano con un messaggio chiaro.

**Esito atteso**

- Nessun prezzo scritto nel codice: se App Store Connect avesse altri importi, il paywall mostrerebbe quelli.
- Nessuna funzione di base (registrazione, storico, community, meteo di base) si chiude dietro il paywall in nessun momento della prova.
- L'abbonamento è verificato dal server: spostare avanti l'orologio del dispositivo non lo prolunga.
- Il ripristino funziona su un'installazione pulita.

**Da registrare**

- Prezzi e valuta mostrati dal paywall, confrontati con quelli in App Store Connect.
- Esito di acquisto, rinnovo, ripristino e scadenza: una riga ciascuno.
- Elenco delle funzioni che si sono sbloccate e di quelle che si sono richiuse.
- Screenshot del paywall e della scheda abbonamento nel profilo.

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
| F9 | | |
| F10 | | |
| F11 | | |
| F12 | | |
| F13 | | |
| F14 | | |

## Numeri raccolti

<una riga per ogni voce "Da registrare" degli scenari eseguiti>

## Anomalie

<una riga per anomalia: cosa è successo, a che ora, cosa mostrava lo schermo,
se c'è un evento Sentry e con quale id>

## Difetti nuovi da aprire

<uid provvisorio, file sospetto se noto, come riprodurre>
```
