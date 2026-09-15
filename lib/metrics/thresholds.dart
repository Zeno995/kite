/// Costanti di calibrazione del motore metriche.
/// Valori iniziali euristici: da tarare con il golden dataset di sessioni
/// reali (Watch Ultra) previsto dalla spec §6.
library;

/// Velocità oltre cui un punto GPS è considerato spurio (~78 nodi).
const double kMaxPlausibleSpeedMs = 40;

/// Accuratezza orizzontale GPS oltre cui il punto è scartato.
const double kMaxGpsAccuracyM = 20;

/// Sotto questa velocità il rider è considerato fermo.
const double kMovingSpeedMs = 1.5;

/// Distacco temporale massimo fra due punti traccia consecutivi entro cui
/// l'intervallo è considerato "misurato". Oltre questa soglia c'è un buco
/// (punti scartati da `cleanTrack`, GPS perso, watch in tasca): del tratto
/// mancante non si sa nulla, quindi non viene accreditato né come tempo in
/// movimento né come distanza né come tempo sul foil. 5 s = cinque volte la
/// cadenza nominale a 1 Hz, abbastanza per assorbire un fix saltato senza
/// mai coprire un buco reale. Da N165 non è più una soglia solo Dart: il
/// contatore live del watch applica la stessa regola alla distanza, e il suo
/// gemello è `WatchThresholds.maxSampleGapMs`
/// (ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift) — i due
/// valori sono verificati uguali da test/metrics/track_distance_test.dart.
const int kMaxSampleGapMs = 5000;

/// Airtime minimo perché un candidato salto sia valido (ms). Speculare a
/// `WatchThresholds.jumpMinAirtimeMs`. Dopo N227 si applica al **volo**
/// (primo campione in caduta libera → atterraggio), non a volo + latenza di
/// rilevamento: stesso numero, misura diversa, su entrambi i lati insieme.
const int kJumpMinAirtimeMs = 300;

/// Airtime massimo plausibile per un salto (ms). Speculare a
/// `WatchThresholds.jumpMaxAirtimeMs`: il gate esiste anche qui perché un
/// payload prodotto da una build watch precedente può contenere candidati
/// oltre soglia, e il refiner è l'ultimo posto in cui possono essere fermati
/// prima di PB, classifiche e feed.
const int kJumpMaxAirtimeMs = 10000;

/// Picco G all'atterraggio oltre cui l'atterraggio è "duro".
const double kHardLandingG = 4.0;

/// Velocità minima perché il wing sia considerato in volo sul foil.
const double kFoilMinSpeedMs = 3.0;

/// RMS verticale massimo compatibile col volo sul foil (acqua non toccata).
const double kFoilMaxRmsG = 0.15;

/// RMS verticale minimo che segnala pumping attivo.
const double kPumpMinRmsG = 0.25;

/// Variazione di heading che identifica una manovra (virata/strambata).
const double kManeuverHeadingDeg = 60;

/// Finestra temporale massima di una manovra.
const int kManeuverWindowMs = 15000;

/// Rapporto velocità uscita/ingresso perché la manovra sia "riuscita".
const double kManeuverSuccessSpeedRatio = 0.5;

/// Perdita di quota barometrica in manovra che segnala un touch-down (wing).
const double kTurnTouchdownDropM = 0.5;

/// Efficienza di bolina (VMG / velocità **sugli stessi punti**, cioè il
/// coseno dell'angolo medio dal vento) sotto la quale la bolina è
/// considerata larga: 0,50 ≈ 60° medi dal vento. Sostituisce il vecchio
/// `kLowVmgRatio`, che confrontava la VMG con la velocità media di TUTTA la
/// sessione (bordi di lasco inclusi) e produceva un falso positivo su
/// qualunque sessione con bordi dritti (N225).
const double kMinUpwindEfficiency = 0.5;

/// Numero minimo di punti "di bolina" (entro il cono contro vento, esclusi
/// quelli in manovra) perché la statistica lowUpwindVmg sia significativa.
/// Sotto questa soglia il campione è troppo piccolo/rumoroso per emettere
/// l'issue (unità: conteggio di punti traccia, tipicamente 1 Hz).
const int kMinUpwindPoints = 30;

/// Peso della stima barometrica **ricostruita dalle finestre da 1 s** nella
/// fusione dell'altezza salto; il resto va alla stima on-device del watch,
/// che è un max−min a 50 Hz sullo stesso barometro e quindi più fine.
/// Nessun gemello Swift: la fusione esiste solo nel motore Dart.
const double kJumpWindowBaroWeight = 0.3;

// --- maneuver_detector.dart -----------------------------------------------

/// Variazione di heading punto-punto oltre cui la traccia è considerata
/// ancora "in manovra" (gradi/punto, tipicamente 5-20°). Sotto questa
/// soglia l'heading è considerato stabile (bordo dritto).
const double kHeadingStableDeg = 10;

/// Punti consecutivi che devono restare entro [kHeadingStableDeg] dal primo
/// perché la rotazione sia considerata conclusa. Con traccia a 1 Hz sono 3
/// secondi di bordo dritto: con un punto solo, una virata lenta (rotazione
/// ≤ 10°/punto) veniva chiusa subito e riaperta poco dopo, contando due
/// volte la stessa strambata (N224).
const int kManeuverStablePoints = 3;

/// Durata minima di una manovra credibile (ms). Una virata reale, anche
/// aggressiva, dura secondi: sotto questa soglia si tratta di rumore di
/// heading, non di una manovra (N224 produceva manovre di durata zero).
const int kManeuverMinDurationMs = 2000;

/// Punti saltati dopo la fine di una manovra rilevata (fine manovra +
/// finestra d'uscita), prima di riprendere la ricerca della successiva
/// (conteggio punti, tipicamente 1 Hz).
const int kManeuverSkipPoints = 6;

/// Cono contro vento entro cui un punto è considerato "di bolina" ai fini
/// del calcolo VMG (gradi, tipicamente 60-80°).
const double kUpwindConeDeg = 75;

/// Punti consecutivi dentro il cono di bolina perché il tratto conti come
/// bordo di bolina e non come picco di rumore di heading (conteggio punti,
/// tipicamente 1 Hz → 15 secondi).
const int kMinUpwindRunPoints = 15;

/// Numero di punti usati per la media di velocità di ingresso/uscita di una
/// manovra (conteggio punti, tipicamente 1 Hz).
const int kManeuverSpeedWindowPoints = 5;

/// Differenza massima fra le distanze dei due candidati perpendicolari
/// (asse±90°) dal forecast perché l'asse sia considerato inutile a
/// disambiguare il lato del vento. `a` e `b` sono opposti, quindi le loro
/// distanze dal forecast sommano sempre 180°: una differenza ≤ 20° vuol
/// dire che entrambi distano ~90°, cioè che l'asse è parallelo al vento.
const double kWindAxisAmbiguousDeg = 20;

/// Scarto massimo tollerato fra il candidato scelto (asse±90°) e il
/// forecast. Oltre questo, l'asse non sta affinando il forecast: lo sta
/// **contraddicendo** — e siccome la sola misura reale del vento è il
/// forecast, vince il forecast. Senza questo tetto un asse obliquo (es.
/// forecast 195°, asse 175° → candidati 265° e 85°) faceva restituire un
/// vento a 70° dall'unico dato misurato, con tack/gybe invertite in blocco
/// dal taglio netto a 90° di `detectManeuvers` (N222, fix round 1).
///
/// 45° è il punto in cui il candidato smette di essere "il lato giusto
/// della perpendicolare": entro 45° l'asse resta una lettura plausibile
/// della stessa situazione di vento, oltre significa che almeno una delle
/// due misure è sbagliata, e quella incerta è l'asse (bordi asimmetrici,
/// derive, sessione corta).
const double kWindAxisMaxDeviationDeg = 45;

// --- jump_refiner.dart --------------------------------------------------

/// Margine prima dello stacco incluso nella finestra IMU/baro di un salto
/// (ms). Cattura la baseline pre-decollo.
const int kJumpPreTakeoffMs = 1000;

/// Margine dopo l'atterraggio incluso nella finestra IMU/baro di un salto
/// (ms). Cattura l'assestamento post-atterraggio.
const int kJumpPostLandingMs = 2000;

/// Offset (rispetto alla fine dell'airtime) di inizio della sotto-finestra
/// di atterraggio usata per il picco G (ms). Negativo = anticipa l'inizio
/// della finestra rispetto al momento di atterraggio stimato, per non
/// perdere il picco reale se l'airtime è leggermente sottostimato.
const int kJumpLandingWindowPreMs = 500;

/// Accelerazione di gravità (m/s²), usata dalla stima balistica dell'altezza
/// di salto. Nessun gemello Swift: il watch non fa questo calcolo.
const double kGravityMs2 = 9.80665;

/// Peso della stima balistica (dall'airtime) nella fusione dell'altezza; il
/// resto va alla stima barometrica. È un secondo termine **indipendente dal
/// barometro**, come chiede la spec §3/§4, non la misura primaria: `h = g·t²/8`
/// vale per una parabola simmetrica, mentre l'airtime parte dall'inizio della
/// caduta libera, quindi la stima è prudente per costruzione.
const double kJumpBallisticWeight = 0.25;

/// Latenza massima fra lo spike di stacco e il primo campione in caduta
/// libera (ms). Speculare a `WatchThresholds.jumpFreefallWindowMs`: oltre
/// quella finestra il watch abbandona il candidato, quindi ogni salto che
/// arriva qui ha una latenza compresa fra 0 e questo valore. La latenza non
/// è misurata e non viaggia nel payload (servirebbe `schemaVersion 2`),
/// perciò il volo vero dura fra `airtimeMs` e
/// `airtimeMs + kJumpFreefallLatencyMaxMs`.
const int kJumpFreefallLatencyMaxMs = 500;

/// Tetto di plausibilità dell'altezza, espresso come multiplo della stima
/// balistica del **volo massimo compatibile con la misura**, cioè di
/// `ballisticHeightM(airtimeMs + kJumpFreefallLatencyMaxMs)` (la funzione che
/// lo calcola è `_plausibleCeilingM` in `jump_refiner.dart`). È il freno alla
/// deriva barometrica: raffica, polso immerso, gradiente di pressione.
///
/// **Perché la base è il volo massimo e non `airtimeMs`.** `airtimeMs` conta
/// il solo tempo di caduta libera (N227) e l'altezza cresce col quadrato del
/// tempo, quindi un tetto costruito su `ballisticHeightM(airtimeMs)` tronca i
/// salti corti **genuini**: con `kJumpMinAirtimeMs` = 300 ms e 300 ms di
/// latenza il volo vero dura 600 ms e vale 0,44 m, mentre quel tetto si
/// fermava a 0,22 m. Sarebbe l'errore di onestà speculare alla deriva che il
/// tetto deve fermare — un numero sotto-riportato invece che gonfiato.
///
/// **Perché 1,5 e non 1,0.** La base `g·T²/8` vale per una parabola
/// simmetrica, cioè per un atterraggio alla quota dello stacco. Chi atterra
/// più in alto (cresta d'onda, chop) accorcia il volo a parità di apice, e
/// l'apice supera la base: con T = 1,3 s e 1,5 m di dislivello l'apice vale
/// 2,89 m contro i 2,07 m della base, fattore 1,39. 1,5 copre quel caso più
/// il rumore barometrico, e non di più: per 800 ms di caduta libera il tetto
/// resta a 3,11 m, cioè continua a escludere i 5 m che la fisica non
/// consente. Nessun gemello Swift: il watch non applica nessun tetto.
const double kJumpMaxBallisticRatio = 1.5;

/// Velocità GPS minima attorno allo stacco perché il salto sia plausibile
/// (m/s). Sotto questa soglia il rider non stava planando: il candidato è
/// rumore dell'accelerometro, non un salto.
const double kJumpMinTakeoffSpeedMs = 3.0;

/// Distanza temporale massima fra lo stacco e il fix GPS usato per il sanity
/// check (ms). Oltre, non c'è nessun fix "attorno allo stacco" e il controllo
/// non si esprime.
const int kJumpTakeoffSpeedWindowMs = 2000;

// --- foil_metrics.dart ---------------------------------------------------

/// Margine di velocità sopra kFoilMinSpeedMs entro cui un burst è ancora
/// considerato "pumping" (dislocamento/decollo) e non volo pieno sul foil
/// (m/s, tipicamente 0.5-2.0).
const double kPumpMaxSpeedOverFoilMs = 1.0;

/// Frazione minima del tempo in movimento coperta da finestre IMU perché le
/// metriche foil siano presentabili come misura. Sotto questa soglia la UI
/// mostra `—`: una sessione in cui il 70% dei secondi non ha finestra IMU
/// non ha un "foil time basso", ha un foil time non misurato (A50).
const double kMinFoilCoverage = 0.5;

// --- limiti di pubblicazione ---------------------------------------------

// Limiti specchiati dai CHECK di supabase/migrations/20260828090000_
// integrity_hardening.sql: il client scarta/clampa PRIMA dell'upload, così
// un glitch barometrico non trasforma la pubblicazione in un 23514 perenne.
const double kMaxPlausibleJumpM = 40;
const double kMaxPlausibleSpeedKn = 80;
const double kMaxPlausibleDistanceM = 500000;
const double kMaxPlausibleAirtimeS = 86400;
const double kMaxPlausibleFoilTimeS = 86400;
