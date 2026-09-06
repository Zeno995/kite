/// Parametri **reali** con cui la misura viene raccolta, letti dal codice
/// che li impone e non dal mockup. Ogni copy di tolleranza mostrato in app
/// si deriva da qui: finché una tolleranza non è misurata su dati reali,
/// non esiste una costante da mostrare (N221).
library;

/// Frequenza dei campioni CoreMotion sul watch.
/// Fonte: `ios/KiteWatch/Sensors/MotionProvider.swift`,
/// `motionManager.deviceMotionUpdateInterval = 0.02`.
const int kImuSampleHz = 50;

/// I campioni IMU vengono aggregati in finestre da un secondo prima di
/// essere spediti all'app.
/// Fonte: `ios/KiteWatchCore/Sources/KiteWatchCore/ImuAggregator.swift`.
const int kImuWindowMs = 1000;

/// Cadenza tipica dei fix GPS di CoreLocation con
/// `kCLLocationAccuracyBestForNavigation`
/// (`ios/KiteWatch/Sensors/LocationProvider.swift`): circa 1 Hz. È una
/// cadenza osservata, non un periodo garantito — CoreLocation non ne
/// promette nessuno.
const int kGpsNominalHz = 1;

/// Tolleranza sull'altezza dei salti, in metri, **misurata** confrontando
/// le stime del motore con una verità nota. `null` finché il field test
/// (E13) non produce i residui: nessun `±` può comparire in app prima di
/// allora. Quando ci sarà, questo è l'unico posto da cui prenderlo.
const double? kJumpHeightToleranceM = null;
