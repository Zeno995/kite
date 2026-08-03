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

/// Airtime minimo perché un candidato salto sia valido.
const int kJumpMinAirtimeMs = 300;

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

/// VMG di bolina sotto questa frazione della velocità media = bolina inefficiente.
const double kLowVmgRatio = 0.4;

/// Peso della quota barometrica nella fusione altezza salto (il resto va
/// alla stima on-device del watch).
const double kJumpBaroWeight = 0.7;
