/// Soglie on-device. Dove esiste l'equivalente, il valore è speculare a
/// lib/metrics/thresholds.dart — mantenerli allineati in fase di calibrazione.
public enum WatchThresholds {
  /// Picco g totale che candida uno stacco (Dart: analogo a kJumpTakeoffPeakG concettuale).
  public static let jumpTakeoffPeakG = 2.5
  /// Sotto questo g totale il rider è in caduta libera (unità g; range 0.3-0.8).
  public static let jumpFreefallMaxG = 0.6
  /// Entro quanto dallo spike deve comparire il freefall (ms; range 200-800).
  public static let jumpFreefallWindowMs = 500
  /// Airtime minimo valido (ms; speculare a kJumpMinAirtimeMs Dart).
  public static let jumpMinAirtimeMs = 300
  /// Airtime (volo puro) oltre cui il candidato è scartato come falso (ms;
  /// range 3000-8000 nella prima stesura, alzato a 10 s con N227/N229: da
  /// quando l'airtime non include più la latenza spike→freefall, 5 s
  /// tagliavano hangtime reali. Oltre i 10 s non c'è più un salto: c'è un
  /// watch caduto o un sensore fermo). Gemello Dart: `kJumpMaxAirtimeMs`.
  public static let jumpMaxAirtimeMs = 10_000
  /// Picco g totale che apre la chiusura del salto come atterraggio
  /// (unità g; range 1.5-3). Gemello Dart: nessuno.
  public static let jumpLandingMinPeakG = 2.0
  /// Dopo il primo campione sopra `jumpLandingMinPeakG`, quanto si continua
  /// a cercare il massimo dell'impatto prima di emettere il salto (ms). Il
  /// campione di attraversamento non è il picco: a 50 Hz il massimo arriva
  /// tipicamente 40-120 ms dopo. Solo watch: il motore Dart vede finestre da
  /// 1 s, non il segnale grezzo.
  public static let jumpLandingPeakWindowMs = 200
  /// Semiampiezza della banda attorno a 1 g entro cui il carico è
  /// "assestato" (unità g). Solo watch, per lo stesso motivo.
  public static let jumpSettledBandG = 0.35
  /// Permanenza continua nella banda assestata che chiude un atterraggio
  /// morbido, cioè uno che non supera mai `jumpLandingMinPeakG` (ms). Solo
  /// watch, per lo stesso motivo.
  public static let jumpSettledMs = 300
  /// Sotto questa velocità il rider è fermo (speculare a kMovingSpeedMs Dart).
  public static let idleSpeedMs = 1.5
  /// Fermo continuo oltre cui proporre lo stop (ms).
  public static let idleAfterMs = 300_000
  /// Nessun fix GPS oltre cui proporre lo stop (ms; watch in tasca/spento).
  public static let gpsSilenceAfterMs = 600_000
  /// Sotto questa durata (s) lo stop propone lo scarto (N167/N231).
  public static let minSessionDurationS = 60
  /// Accuratezza orizzontale entro cui il fix è considerato agganciato (m,
  /// ui-spec §04 icona "gps lock").
  public static let gpsGoodAccuracyM = 20.0
  /// Oltre questa età l'ultimo fix non alimenta più la velocità live: la UI
  /// mostra "—" invece di ripetere un valore vecchio (ms).
  public static let gpsFixStaleAfterMs = 5_000
  /// Oltre questa età il GPS è dichiarato perso in UI (ms).
  public static let gpsLostAfterMs = 30_000
  /// Intervallo minimo fra due feedback aptici di salto (ms).
  public static let jumpHapticMinIntervalMs = 1_000
  /// Buco fra due fix consecutivi oltre cui il segmento NON entra nella
  /// distanza (ms; gemello di `kMaxSampleGapMs` Dart): del tratto mancante
  /// non si sa nulla, e la corda fra i due capi non ne è una stima — sotto-
  /// stimare è una perdita di dato, sovra-stimare è un dato inventato (fix
  /// round 1, rilievo 2: con un buco di 60 s a 9 m/s si aggiungevano 540 m
  /// mai percorsi). Cinque volte la cadenza nominale a 1 Hz: assorbe un fix
  /// saltato senza mai coprire un buco reale.
  public static let maxSampleGapMs = 5_000
  /// Accuratezza orizzontale oltre cui il fix è ignorato dalla distanza (m;
  /// gemello di `kMaxGpsAccuracyM` Dart, il filtro di `cleanTrack`). Distinta
  /// da `gpsGoodAccuracyM`, che dice alla UI se il GPS è agganciato: stesso
  /// numero oggi, due ragioni diverse per cambiarlo.
  public static let maxGpsAccuracyM = 20.0
  /// Velocità oltre cui il fix è considerato spurio (m/s; gemello di
  /// `kMaxPlausibleSpeedMs` Dart).
  public static let maxPlausibleSpeedMs = 40.0
  /// Fermo continuo (sotto `idleSpeedMs`) oltre cui si scende a cadenza eco
  /// (ms). Spec §4.1 "autonomia 5h+: campionamento adattivo", §12 "requisito,
  /// non ottimizzazione". Un minuto: più lungo di qualsiasi pausa di manovra,
  /// molto più corto di un'attesa di vento a riva.
  public static let ecoAfterIdleMs = 60_000
}
