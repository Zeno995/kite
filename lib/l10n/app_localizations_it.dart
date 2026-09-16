// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Italian (`it`).
class AppLocalizationsIt extends AppLocalizations {
  AppLocalizationsIt([String locale = 'it']) : super(locale);

  @override
  String get appTitle => 'Kite';

  @override
  String get tabHome => 'Home';

  @override
  String get tabHomeCaption => 'HOME';

  @override
  String get tabStats => 'Stat';

  @override
  String get tabStatsCaption => 'STAT';

  @override
  String get tabFeed => 'Feed';

  @override
  String get tabFeedCaption => 'FEED';

  @override
  String get tabCoach => 'Coach';

  @override
  String get tabCoachCaption => 'COACH';

  @override
  String get tabYou => 'Tu';

  @override
  String get tabYouCaption => 'TU';

  @override
  String get loginTitle => 'Accedi';

  @override
  String get loginExplainer =>
      'Serve un account per pubblicare e seguire altri rider — il tracking resta libero';

  @override
  String get loginOfflineExplainer =>
      'Accesso non disponibile: questa build è stata compilata senza backend. Il tracking resta libero.';

  @override
  String get loginRetryMessage => 'Accesso non riuscito. Riprova.';

  @override
  String get loginAppleUnavailable =>
      'Su questo dispositivo l\'accesso con Apple non è disponibile. Accedi dall\'iPhone, oppure usa un altro provider.';

  @override
  String get loginGoogleButton => 'Accedi con Google';

  @override
  String get loginGoogleUnavailable =>
      'Su questo dispositivo l\'accesso con Google non è disponibile. Prova un altro modo di accedere, oppure accedi da un altro dispositivo.';

  @override
  String get loginNoProviderAvailable =>
      'Su questo dispositivo non c\'è nessun modo di accedere. Accedi dall\'iPhone per pubblicare e seguire.';

  @override
  String get errorSaveFailedRetry => 'Salvataggio non riuscito. Riprova.';

  @override
  String get profileSettingsLanguage => 'Lingua';

  @override
  String get languageSheetTitle => 'LINGUA';

  @override
  String get languageSystem => 'Sistema';

  @override
  String get languageSystemCaption => 'SISTEMA';

  @override
  String get languageItalian => 'Italiano';

  @override
  String get languageItalianCaption => 'ITALIANO';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageEnglishCaption => 'ENGLISH';

  @override
  String get commonCancel => 'Annulla';

  @override
  String get commonRetry => 'Riprova';

  @override
  String get timeAgoNow => 'ORA';

  @override
  String timeAgoMinutes(int n) {
    return '$n MIN FA';
  }

  @override
  String timeAgoHours(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n ORE FA',
      one: '1 ORA FA',
    );
    return '$_temp0';
  }

  @override
  String timeAgoDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n GIORNI FA',
      one: '1 GIORNO FA',
    );
    return '$_temp0';
  }

  @override
  String timeAgoWeeks(int n) {
    return '$n SETT FA';
  }

  @override
  String get relativeDayToday => 'OGGI';

  @override
  String get relativeDayYesterday => 'IERI';

  @override
  String relativeDayDaysAgo(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n GIORNI FA',
      one: '1 GIORNO FA',
    );
    return '$_temp0';
  }

  @override
  String get errorCommentLength =>
      'Il commento deve avere tra 1 e 500 caratteri.';

  @override
  String get errorCommentModerated => 'Linguaggio non consentito.';

  @override
  String get errorUsernameFormat =>
      'Nome utente non valido — 3-20 caratteri, minuscole/numeri/underscore.';

  @override
  String get errorUsernameTaken => 'Nome già in uso';

  @override
  String get errorUsernameRejected => 'Non consentito';

  @override
  String get errorDisplayNameLength =>
      'Il nome deve avere tra 1 e 40 caratteri.';

  @override
  String get errorInvalidImage => 'Immagine non valida.';

  @override
  String get errorImageTooLarge =>
      'Immagine troppo grande — scegline una più piccola.';

  @override
  String get errorInvalidReport => 'Segnalazione non valida.';

  @override
  String get errorNoIdentityToken =>
      'Apple non ha restituito un identity token.';

  @override
  String get errorNotAuthenticated => 'Non autenticato.';

  @override
  String get errorUnauthorized => 'Sessione scaduta — accedi di nuovo.';

  @override
  String spotMembers(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n MEMBRI',
      one: '1 MEMBRO',
    );
    return '$_temp0';
  }

  @override
  String get spotMembersUnknown => '— MEMBRI';

  @override
  String get spotDayToday => 'OGGI';

  @override
  String get spotDayTomorrow => 'DOMANI';

  @override
  String historyCaption(int n, String hours) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n SESSIONI',
      one: '1 SESSIONE',
    );
    return '$_temp0 · $hours IN ACQUA';
  }

  @override
  String get historyCaptionUnknown => '— SESSIONI · — H IN ACQUA';

  @override
  String postComments(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n commenti',
      one: '1 commento',
    );
    return '$_temp0';
  }

  @override
  String gearCaption(int n, String hours) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n ATTREZZI',
      one: '1 ATTREZZO',
    );
    return '$_temp0 · $hours TRACCIATE';
  }

  @override
  String get gearCaptionUnknown => '— ATTREZZI · — H TRACCIATE';

  @override
  String gearUnderusedSessions(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n sessioni',
      one: '1 sessione',
    );
    return '$_temp0';
  }

  @override
  String leaderboardJumps(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n SALTI',
      one: '1 SALTO',
    );
    return '$_temp0';
  }

  @override
  String coachCaption(int insights, int sessions) {
    String _temp0 = intl.Intl.pluralLogic(
      insights,
      locale: localeName,
      other: '$insights NUOVI INSIGHT',
      one: '1 NUOVO INSIGHT',
    );
    String _temp1 = intl.Intl.pluralLogic(
      sessions,
      locale: localeName,
      other: '$sessions SESSIONI',
      one: '1 SESSIONE',
    );
    return '$_temp0 DA $_temp1';
  }

  @override
  String sessionJumps(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n SALTI',
      one: '1 SALTO',
    );
    return '$_temp0';
  }

  @override
  String sessionAllJumps(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'TUTTI I $n SALTI',
      one: 'TUTTO 1 SALTO',
    );
    return '$_temp0';
  }

  @override
  String get sportKite => 'KITE';

  @override
  String get sportWing => 'WING';

  @override
  String get metricHeight => 'ALTEZZA';

  @override
  String get metricAirtime => 'AIRTIME';

  @override
  String get metricSpeed => 'VELOCITÀ';

  @override
  String get metricDistance => 'DISTANZA';

  @override
  String get metricFoilTime => 'TEMPO FOIL';

  @override
  String get a11yBack => 'Indietro';

  @override
  String get a11yMore => 'Altro';

  @override
  String get a11yProfile => 'Profilo';

  @override
  String get a11ySendComment => 'Invia commento';

  @override
  String get a11ySendingComment => 'Invio in corso';

  @override
  String get a11yStepBack => 'Indietro di un passo';

  @override
  String get a11yStepForward => 'Avanti di un passo';

  @override
  String get a11yScrubReplay => 'Scorri il replay del salto';

  @override
  String a11yLastSession(String spot) {
    return 'Ultima sessione — $spot';
  }

  @override
  String a11yJumpRow(int rank, String metres) {
    return 'Salto $rank, $metres metri';
  }

  @override
  String onboardingStepCaption(int current, int total) {
    return 'PASSO $current DI $total';
  }

  @override
  String a11yStepProgress(int current, int total) {
    return 'Passo $current di $total';
  }

  @override
  String get onboardingSkipCaption => 'SALTA';

  @override
  String get onboardingContinue => 'Continua';

  @override
  String get onboardingSportTitle => 'Cosa navighi?';

  @override
  String get onboardingSportSubtitle =>
      'Decide quali metriche registriamo. Puoi cambiarlo prima di ogni sessione.';

  @override
  String get onboardingSportWing => 'Wingfoil';

  @override
  String get onboardingSportWingCaption =>
      'TEMPO FOIL · PUMP RATE · VIRATE · VMG';

  @override
  String get onboardingSportKite => 'Kitesurf';

  @override
  String get onboardingSportKiteCaption => 'ALTEZZA SALTO · AIRTIME · VELOCITÀ';

  @override
  String get onboardingSportBoth => 'Entrambi';

  @override
  String get onboardingSportBothCaption => 'SCEGLI A OGNI SESSIONE SUL WATCH';

  @override
  String get onboardingSportBothCaptionNoWatch => 'SCEGLI A OGNI SESSIONE';

  @override
  String get onboardingSportFootnote =>
      'Funziona con il solo Apple Watch.\nNessun sensore da comprare.';

  @override
  String get onboardingSportFootnoteNoWatch =>
      'Le sessioni le registra l\'app Kite su Apple Watch.\nQui le vedi, insieme al feed e alle previsioni.';

  @override
  String get onboardingLevelTitle => 'A che punto sei?';

  @override
  String get onboardingLevelSubtitle =>
      'Serve solo a calibrare i consigli del Coach. Non blocca mai una metrica.';

  @override
  String get onboardingLevelLearning => 'Alle prime armi';

  @override
  String get onboardingLevelLearningCaption =>
      'Stai ancora lavorando sulla risalita costante';

  @override
  String get onboardingLevelIntermediate => 'Intermedio';

  @override
  String get onboardingLevelIntermediateCaption =>
      'Navighi su entrambe le mure, salti o foili, insegui i numeri';

  @override
  String get onboardingLevelAdvanced => 'Avanzato';

  @override
  String get onboardingLevelAdvancedCaption =>
      'Trick, salti alti, regate, insegni ad altri';

  @override
  String get onboardingLevelNote =>
      'Il livello non blocca mai una metrica. Cambia solo cosa ti dice il Coach.';

  @override
  String get onboardingSpotTitle => 'Il tuo home spot';

  @override
  String get onboardingSpotSubtitle =>
      'Fissato in dashboard con le previsioni vento e la finestra migliore di oggi.';

  @override
  String get onboardingSpotSetHome => 'Imposta come home spot';

  @override
  String get onboardingSpotContinueWithout => 'Continua senza';

  @override
  String get onboardingPermissionsTitle => 'Due permessi, chiesti sul Watch';

  @override
  String get onboardingPermissionsTitleNoWatch =>
      'Qui non c\'è niente da autorizzare';

  @override
  String get onboardingPermissionsNameHint => 'Il tuo nome (facoltativo)';

  @override
  String get onboardingPermissionsLocationTitle => 'Posizione';

  @override
  String get onboardingPermissionsLocationBody =>
      'Il Watch lo chiede al primo avvio di sessione. Registra la traccia sul Watch stesso — il telefono può restare in furgone.';

  @override
  String get onboardingPermissionsHealthTitle => 'Apple Health';

  @override
  String get onboardingPermissionsHealthBody =>
      'Necessario: ogni sessione è un allenamento Health, ed è ciò che tiene vivo il GPS in background. Battito e calorie finiscono in Health. Il Watch lo chiede alla prima sessione.';

  @override
  String get onboardingPermissionsNoWatchCardTitle =>
      'Questo telefono non registra';

  @override
  String get onboardingPermissionsNoWatchCardBody =>
      'Niente posizione, niente dati salute, nessuna richiesta. Le sessioni arrivano dall\'app Kite su Apple Watch. Qui funzionano feed, classifiche, previsioni del tuo spot e attrezzatura.';

  @override
  String get onboardingPermissionsFinish => 'Inizia a navigare';

  @override
  String get onboardingReliabilityNote =>
      'Le sessioni si registrano sul dispositivo e si sincronizzano dopo. Modalità aereo, telefono scarico, niente campo — non perdi una sessione.';

  @override
  String get spotPickerTitle => 'Scegli uno spot';

  @override
  String get spotSearchHint => 'Cerca uno spot per nome';

  @override
  String get spotSearchResultsCaption => 'RISULTATI';

  @override
  String get spotSearchOffline => 'Serve una connessione per cercare uno spot.';

  @override
  String get spotSearchEmptyPrompt => 'Cerca uno spot per nome.';

  @override
  String get spotSearchSearching => 'Ricerca in corso…';

  @override
  String get spotSearchNoResults => 'Nessuno spot trovato.';

  @override
  String get spotSearchError => 'Ricerca non riuscita. Riprova.';

  @override
  String spotProposeCta(String query) {
    return 'Proponi «$query»';
  }

  @override
  String get spotProposeTitle => 'Proponi uno spot';

  @override
  String get spotProposeNameLabel => 'Nome dello spot';

  @override
  String get spotProposeWhereLabel => 'Dove si trova';

  @override
  String get spotProposeConfirm => 'Proponi';

  @override
  String spotProposeDuplicateQuestion(String name, String km) {
    return 'Intendevi $name, a $km km?';
  }

  @override
  String get spotProposeDuplicateUse => 'Sì, è questo';

  @override
  String get spotProposeDuplicateNone => 'No, è un altro posto';

  @override
  String get spotProposePendingBadge => 'IN ATTESA DI APPROVAZIONE';

  @override
  String spotProposeRejectedBadge(String reason) {
    return 'NON APPROVATO — $reason';
  }

  @override
  String get spotProposeSent =>
      'Proposta inviata. Lo spot è già tuo da usare; sarà visibile a tutti dopo l\'approvazione.';

  @override
  String get spotProposeError =>
      'Non è stato possibile inviare la proposta. Riprova.';

  @override
  String get spotProposeGeocodeError =>
      'Ricerca del luogo non riuscita. Riprova.';

  @override
  String get spotProposeGeocodeEmpty => 'Nessun luogo trovato con questo nome.';

  @override
  String get spotProposeSignInRequired => 'Accedi per proporre uno spot.';

  @override
  String get spotProposeLimitReached =>
      'Hai già 5 proposte in attesa. Aspetta che vengano valutate.';

  @override
  String get spotProposeCheckNameOrLimit =>
      'Proposta non accettata. Controlla il nome, oppure potresti avere già 5 proposte in attesa.';

  @override
  String get spotSessionUnknownTitle => 'Spot non riconosciuto';

  @override
  String get spotSessionUnknownCta => 'Dai un nome a questo posto';

  @override
  String homeGreeting(String name) {
    return 'Ci siamo, $name';
  }

  @override
  String homeGreetingCalm(String name) {
    return 'Ciao, $name';
  }

  @override
  String get homeSetSpotCta => 'Imposta il tuo home spot';

  @override
  String get homeSpotCaption => 'HOME SPOT';

  @override
  String get homeWeatherUnavailable => 'Meteo non disponibile';

  @override
  String get homeWeatherLoading => 'Caricamento…';

  @override
  String get homeSpotErrorNote =>
      'Dati dello spot non caricati — trascina per riprovare.';

  @override
  String homeGustCaption(int gust, String dir) {
    return 'RAFFICA $gust · $dir';
  }

  @override
  String get homeForecastSourceCaption => 'PREVISIONI OPEN-METEO';

  @override
  String homeBestWindowCaption(String from, String to) {
    return 'FINESTRA MIGLIORE $from–$to';
  }

  @override
  String get homeNoWindowTodayCaption => 'NESSUNA FINESTRA UTILE OGGI';

  @override
  String get homeFullForecastLink => 'PREVISIONI COMPLETE ›';

  @override
  String get homeLastSessionCaption => 'ULTIMA SESSIONE';

  @override
  String homeAllSessionsLink(int n) {
    return 'TUTTE $n ›';
  }

  @override
  String get errorSessionsUnavailable =>
      'Sessioni non disponibili — prova a riaprire l\'app';

  @override
  String get homeThirtyDaysCaption => '30 GIORNI';

  @override
  String get homeTrendsLink => 'ANDAMENTI ›';

  @override
  String get homeEmptyWatchNotPaired =>
      'Kite registra dall\'Apple Watch — abbinane uno per iniziare a tracciare';

  @override
  String get homeEmptyWatchUnsupported =>
      'Kite registra da un Apple Watch — questo dispositivo non può abbinarne uno';

  @override
  String get homeEmptyWatchAppNotInstalled =>
      'Installa Kite al polso: app Watch su iPhone → Kite → Installa';

  @override
  String get homeEmptyWatchReady =>
      'Avvia una sessione dal polso — arriva qui quando ti fermi';

  @override
  String get sessionsEmptyNone =>
      'Ancora nessuna sessione — la prima uscita arriverà qui';

  @override
  String get homeEmptyNoSessionSource =>
      'Su questo dispositivo non c\'è tracking — le sessioni le registra l\'app Kite su Apple Watch. Feed, classifiche e previsioni funzionano qui.';

  @override
  String get historyEmptyNoSessionSource =>
      'Niente da mostrare — le sessioni le registra l\'app Kite su Apple Watch, questo dispositivo non può registrarle.';

  @override
  String get sessionNoJumpsCaption => 'NESSUN SALTO';

  @override
  String sessionPbCaption(String unit) {
    return '$unit · PB';
  }

  @override
  String sessionMetaCaption(String spot, String duration, String jumps) {
    return '$spot · $duration · $jumps';
  }

  @override
  String get metricFoilCaption => 'FOIL';

  @override
  String get metricAirtimeSecondsCaption => 'AIRTIME S';

  @override
  String get metricSessionsCaption => 'SESSIONI';

  @override
  String get metricOnWaterCaption => 'IN ACQUA';

  @override
  String get historyTitle => 'Storico';

  @override
  String get historyPeriodMonthCaption => 'MESE';

  @override
  String get historyPeriodSeasonCaption => 'STAGIONE';

  @override
  String get historyPeriodAllTimeCaption => 'SEMPRE';

  @override
  String get historyNoSessionsInPeriod => 'Nessuna sessione in questo periodo';

  @override
  String get historyDeleteSwipeCaption => 'ELIMINA';

  @override
  String historyPbBadge(String value) {
    return 'PB $value';
  }

  @override
  String historyPbBadgeWithDelta(String delta, String value) {
    return '$delta · PB $value';
  }

  @override
  String get sessionUnnamedSpot => 'Spot senza nome';

  @override
  String get metricAvgFoilTimeCaption => 'TEMPO FOIL MEDIO';

  @override
  String get metricPumpPerMinAvgCaption => 'PUMP / MIN MEDIA';

  @override
  String sessionSportDurationCaption(String sport, String duration) {
    return '$sport · $duration';
  }

  @override
  String get a11yFilter => 'Filtro';

  @override
  String get a11yNoJumps => 'nessun salto';

  @override
  String get a11yPersonalBest => 'record personale';

  @override
  String get sessionErrorLoad => 'Impossibile caricare questa sessione.';

  @override
  String get sessionNotFound => 'Sessione non trovata.';

  @override
  String get sessionNewPbCaption => 'NUOVO PB';

  @override
  String sessionNewPbDeltaCaption(String delta) {
    return 'NUOVO PB +$delta M';
  }

  @override
  String sessionDateCaption(
    String date,
    String from,
    String to,
    String duration,
  ) {
    return '$date · $from–$to · $duration';
  }

  @override
  String get sessionCaption => 'SESSIONE';

  @override
  String sessionOrdinalCaption(int n) {
    return 'SESSIONE $n';
  }

  @override
  String sessionWindNotAppliedNote(int deg, String dir, int kt) {
    return 'Vento $deg° ($dir) $kt kt registrato per questa sessione, ma non applicato alle manovre: le virate sono contate, non classificate.';
  }

  @override
  String get sessionWindUnknownNote =>
      'Vento sconosciuto per questa sessione: le virate sono contate, non classificate.';

  @override
  String sessionWindForecastNote(int deg) {
    return 'Vento $deg° dalle previsioni dello spot all\'ora della sessione.';
  }

  @override
  String sessionWindForecastAxisNote(int deg) {
    return 'Vento $deg° — previsioni dello spot, affinate con l\'asse di navigazione di questa sessione.';
  }

  @override
  String metricTopSpeedCaption(String unit) {
    return 'VELOCITÀ MAX $unit';
  }

  @override
  String metricFoilTimeRatioCaption(int pct) {
    return 'TEMPO FOIL · $pct%';
  }

  @override
  String get metricFoilTimeUnknownCaption => 'TEMPO FOIL · —';

  @override
  String get metricPumpPerMinCaption => 'PUMP / MIN';

  @override
  String get metricGybesLandedCaption => 'GYBE RIUSCITE';

  @override
  String get metricTurnsLandedCaption => 'VIRATE RIUSCITE';

  @override
  String get metricJumpsCaption => 'SALTI';

  @override
  String metricAvgHeightCaption(String unit) {
    return 'ALTEZZA MEDIA $unit';
  }

  @override
  String get metricCleanLandingsCaption => 'ATTERRAGGI PULITI';

  @override
  String metricHeightUnitCaption(String unit) {
    return 'ALTEZZA $unit';
  }

  @override
  String get metricLandingCaption => 'ATTERRAGGIO';

  @override
  String get metricUpwindVmgCaption => 'VMG BOLINA KT';

  @override
  String get metricUpwindAngleCaption => 'ANGOLO BOLINA °';

  @override
  String get conditionWindCaption => 'VENTO';

  @override
  String get conditionGustCaption => 'RAFFICA';

  @override
  String get conditionDirCaption => 'DIR';

  @override
  String get conditionAirCaption => 'ARIA';

  @override
  String get sessionNoGpsTrack => 'Nessuna traccia GPS';

  @override
  String sessionMapPillCaption(String distance, String jumps) {
    return '$distance · $jumps ▲';
  }

  @override
  String get mapModeSpeedCaption => 'VELOCITÀ';

  @override
  String get mapModeFoilCaption => 'FOIL';

  @override
  String sessionBestJumpCaption(int index, String time) {
    return 'MIGLIOR SALTO · #$index · $time';
  }

  @override
  String get sessionReplayCta => '▶ REPLAY';

  @override
  String get sessionNoJumps => 'Nessun salto in questa sessione';

  @override
  String sessionJumpsWithoutHeight(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n salti · altezza non misurata',
      one: '1 salto · altezza non misurata',
    );
    return '$_temp0';
  }

  @override
  String get sessionEnableMotionFitness =>
      'Attiva Movimento e fitness sul watch per misurare l\'altezza';

  @override
  String get visibilityPrivate => 'Privata';

  @override
  String get visibilityFollowers => 'Follower';

  @override
  String get visibilityPublic => 'Pubblica';

  @override
  String get visibilityPrivateCaption => 'PRIVATA';

  @override
  String get visibilityFollowersCaption => 'FOLLOWER';

  @override
  String get visibilityPublicCaption => 'PUBBLICA';

  @override
  String get visibilityPrivateNote =>
      'Privata: solo tu. Non compare nel feed né in classifica.';

  @override
  String get visibilityFollowersNote =>
      'Follower: la vedono i rider che ti seguono.';

  @override
  String get visibilityPublicNote =>
      'Pubblica: la vedono tutti e conta per la classifica dello spot.';

  @override
  String get sessionVisibilityChangeFailed => 'Modifica non riuscita. Riprova.';

  @override
  String get sessionPublishFailed => 'Pubblicazione non riuscita. Riprova.';

  @override
  String get sessionUnpublishCta => 'Rimuovi dalla community';

  @override
  String get sessionUnpublishBody =>
      'La sessione sparisce da feed, leaderboard e profilo pubblico. Resta sul tuo telefono e potrai ripubblicarla.';

  @override
  String get commonRemove => 'Rimuovi';

  @override
  String get sessionUnpublishFailed => 'Rimozione non riuscita. Riprova.';

  @override
  String get sessionDiaryCaption => 'DIARIO';

  @override
  String get sessionDiaryFeelingCaption => 'SENSAZIONE';

  @override
  String a11yFeeling(int n) {
    return 'Sensazione $n';
  }

  @override
  String get sessionDiaryNotesCaption => 'NOTE';

  @override
  String get sessionDiaryNotesHint =>
      'Condizioni, cosa ha funzionato, cosa no…';

  @override
  String get sessionDiaryGearCaption => 'GEAR';

  @override
  String get sessionDiaryNoGear =>
      'Nessun gear nel quiver — aggiungilo da Profilo → Gear / Quiver.';

  @override
  String get sessionDiarySaving => 'Salvataggio…';

  @override
  String get sessionDiarySave => 'Salva diario';

  @override
  String gearNameSize(String name, String size) {
    return '$name $size';
  }

  @override
  String get sessionShareCaption => 'CONDIVIDI';

  @override
  String get sessionPublishing => 'Pubblicazione…';

  @override
  String get sessionPublishCta => 'Pubblica sessione';

  @override
  String get sessionRemoving => 'Rimozione…';

  @override
  String get syncStatusFailedCaption => 'PUBBLICAZIONE NON RIUSCITA';

  @override
  String get syncStatusQueuedCaption => 'IN CODA…';

  @override
  String get syncStatusPublishedCaption => 'PUBBLICATA';

  @override
  String get commonRetryCaption => 'RIPROVA';

  @override
  String get sessionDiscardToLocalCaption => 'RIPORTA A LOCALE';

  @override
  String get sessionEditTrack => 'Modifica traccia';

  @override
  String get sessionEditTrackPublishedNote => 'Rimuovi prima dalla community';

  @override
  String get sessionEditTrackUnavailableNote =>
      'Non disponibile per questa sessione';

  @override
  String get sessionExport => 'Esporta GPX + JSON';

  @override
  String get sessionExportFailed => 'Export non riuscito. Riprova.';

  @override
  String get sessionDelete => 'Elimina sessione';

  @override
  String get sessionDeleteBody =>
      'Metriche e PB derivati verranno ricalcolati. Non si può annullare.';

  @override
  String get sessionDeleteBodyPublished =>
      'Verrà rimossa anche dalla community. Metriche e PB derivati verranno ricalcolati. Non si può annullare.';

  @override
  String get commonDelete => 'Elimina';

  @override
  String get sessionDeleteFailed => 'Eliminazione non riuscita. Riprova.';

  @override
  String get trackEditPublishedError =>
      'Sessione pubblicata: rimuovila dalla community prima di modificarla.';

  @override
  String get trackEditFailed => 'Modifica non riuscita. Riprova.';

  @override
  String get trackEditUnavailable =>
      'Modifica non disponibile: questa sessione è stata importata prima che l\'app conservasse la registrazione completa.';

  @override
  String get trackEditSubtitle =>
      'Taglia il tragitto in auto o l\'attesa in spiaggia: metriche e salti vengono ricalcolati solo sull\'intervallo scelto.';

  @override
  String get trackEditApplying => 'Ricalcolo…';

  @override
  String get trackEditApply => 'Applica';

  @override
  String get jumpReplayErrorLoad => 'Impossibile caricare questo salto.';

  @override
  String get jumpNotFound => 'Salto non trovato.';

  @override
  String get a11yClose => 'Chiudi';

  @override
  String get a11yShare => 'Condividi';

  @override
  String get a11yPlay => 'Riproduci';

  @override
  String get a11yPause => 'Pausa';

  @override
  String a11yScrubValue(String elapsed, String total) {
    return '$elapsed s di $total s';
  }

  @override
  String jumpReplayCounterCaption(int current, int total) {
    return 'SALTO $current DI $total';
  }

  @override
  String get jumpReplayMetresCaption => 'METRI';

  @override
  String jumpReplayPreviousBestCaption(String value) {
    return '$value RECORD PRECEDENTE';
  }

  @override
  String get jumpReplayPopCaption => 'POP';

  @override
  String get jumpReplayLandCaption => 'ATTERRAGGIO';

  @override
  String jumpReplayApexCaption(String seconds) {
    return 'APICE $seconds S';
  }

  @override
  String get jumpReplayPlayCta => '▶ PLAY';

  @override
  String get jumpReplayPauseCta => '❚❚ PAUSA';

  @override
  String get metricPopSpeedCaption => 'VELOCITÀ POP KT';

  @override
  String get metricImpactCaption => 'IMPATTO';

  @override
  String get gearTitle => 'Quiver';

  @override
  String get gearCategoryAllCaption => 'TUTTI';

  @override
  String get gearCategoryWingsCaption => 'WING';

  @override
  String get gearCategoryKitesCaption => 'KITE';

  @override
  String get gearCategoryBoardsCaption => 'TAVOLE';

  @override
  String get gearCategoryFoilsCaption => 'FOIL';

  @override
  String get gearKindWingCaption => 'WING';

  @override
  String get gearKindKiteCaption => 'KITE';

  @override
  String get gearKindBoardCaption => 'TAVOLA';

  @override
  String get gearKindFoilCaption => 'FOIL';

  @override
  String get gearMostUsedWingCaption => 'WING PIÙ USATA';

  @override
  String get gearMostUsedKiteCaption => 'KITE PIÙ USATO';

  @override
  String get gearMostUsedBoardCaption => 'TAVOLA PIÙ USATA';

  @override
  String get gearMostUsedFoilCaption => 'FOIL PIÙ USATO';

  @override
  String get gearErrorUnavailable => 'Quiver non disponibile — riapri l\'app';

  @override
  String get gearEmptyCategory => 'Nessun gear in questa categoria';

  @override
  String get gearEmpty => 'Ancora nessun gear — aggiungi il tuo quiver';

  @override
  String get gearAddCta => '+ Aggiungi gear';

  @override
  String get a11yAddGear => 'Aggiungi gear';

  @override
  String a11yEditGear(String name) {
    return 'Modifica $name';
  }

  @override
  String a11yGearRow(String name, String caption) {
    return '$name, $caption';
  }

  @override
  String get metricTimeCaption => 'TEMPO';

  @override
  String get metricBestHeightCaption => 'ALTEZZA MAX';

  @override
  String get gearSessionsPerMonthCaption => 'SESSIONI AL MESE';

  @override
  String gearRowCaption(int n, String hours) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n SESSIONI',
      one: '1 SESSIONE',
    );
    return '$_temp0 · $hours';
  }

  @override
  String gearInsightPbSentence(String value, String name) {
    return 'Il tuo PB ($value m) è arrivato con $name.';
  }

  @override
  String gearInsightUnderused(
    String pb,
    String name,
    String sessions,
    int total,
  ) {
    return '$pb $name è poco usato — $sessions su $total.';
  }

  @override
  String get gearInsightPreviewCaption => 'INSIGHT · ANTEPRIMA';

  @override
  String get gearNameRequired => 'Dagli un nome.';

  @override
  String get gearDeleteFailed => 'Eliminazione non riuscita. Riprova.';

  @override
  String gearDeleteTitle(String name) {
    return 'Eliminare $name?';
  }

  @override
  String get gearDeleteBody =>
      'Sparisce dal quiver e da ogni sessione che lo ha usato, comprese quelle pubblicate. Quelle sessioni conservano tutti i loro dati.';

  @override
  String get gearAddTitle => 'Aggiungi gear';

  @override
  String get gearEditTitle => 'Modifica gear';

  @override
  String get gearNameLabel => 'Nome';

  @override
  String get gearNameHint => 'Duotone Slick';

  @override
  String get gearSizeLabel => 'Taglia';

  @override
  String get gearSaving => 'Salvataggio…';

  @override
  String get gearSave => 'Salva';

  @override
  String get gearDeleteCta => 'Elimina gear';

  @override
  String gearMostUsedOtherCaption(String kind) {
    return 'PIÙ USATO: $kind';
  }

  @override
  String get coachTitle => 'Coach';

  @override
  String get coachPreviewBanner => 'ANTEPRIMA · COACH IN ARRIVO';

  @override
  String get coachProBadge => 'PRO';

  @override
  String get coachDetectedPatternCaption => 'PATTERN RILEVATO';

  @override
  String get coachSeeTheClipsCta => 'GUARDA LE CLIP';

  @override
  String get coachDismissCta => 'IGNORA';

  @override
  String get coachProgressionCaption => 'PROGRESSIONE · 30 GIORNI';

  @override
  String get coachNextMilestoneCaption => 'PROSSIMO TRAGUARDO';

  @override
  String coachMilestoneNowCaption(String value) {
    return '$value M ORA';
  }

  @override
  String coachMilestoneTargetCaption(String value) {
    return '$value M OBIETTIVO';
  }

  @override
  String get coachAskCta => 'Chiedi al Coach';

  @override
  String get coachChatThinking => 'IL COACH STA LEGGENDO…';

  @override
  String coachChatReadingCaption(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'LEGGE LE TUE ULTIME $n SESSIONI',
      one: 'LEGGE LA TUA ULTIMA SESSIONE',
    );
    return '$_temp0';
  }

  @override
  String get coachChatFoilPer15Caption => 'TEMPO FOIL OGNI 15 MIN';

  @override
  String get coachChatHint => 'Chiedi di una sessione…';

  @override
  String get coachAnswerCaption => 'COACH';

  @override
  String coachHeaderSessionsCaption(int sessions) {
    String _temp0 = intl.Intl.pluralLogic(
      sessions,
      locale: localeName,
      other: '$sessions SESSIONI (30 GIORNI)',
      one: '1 SESSIONE (30 GIORNI)',
    );
    return '$_temp0';
  }

  @override
  String coachHeaderInsightsCaption(int insights, int sessions) {
    String _temp0 = intl.Intl.pluralLogic(
      insights,
      locale: localeName,
      other: '$insights INSIGHT',
      one: '1 INSIGHT',
    );
    String _temp1 = intl.Intl.pluralLogic(
      sessions,
      locale: localeName,
      other: '$sessions SESSIONI (30 GIORNI)',
      one: '1 SESSIONE (30 GIORNI)',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String get coachStateOffline => 'Il Coach ha bisogno di una connessione.';

  @override
  String get coachStateSignedOut =>
      'Accedi per far leggere al Coach le tue sessioni.';

  @override
  String get coachStatePremium => 'Il Coach è parte di Kite Pro.';

  @override
  String get coachStateConsent =>
      'Il Coach analizza le tue metriche con un modello esterno. Serve il tuo consenso esplicito.';

  @override
  String get coachStateEmpty => 'Nessun insight per gli ultimi 30 giorni.';

  @override
  String get coachStateError => 'Il Coach non risponde. Riprova tra poco.';

  @override
  String get coachStateQuota => 'Hai raggiunto il limite di richieste di oggi.';

  @override
  String coachStateNotEnough(int min, int have) {
    return 'Servono almeno $min sessioni negli ultimi 30 giorni. Ne hai $have.';
  }

  @override
  String get coachSignInCta => 'ACCEDI';

  @override
  String get coachPaywallCta => 'SCOPRI KITE PRO';

  @override
  String get coachConsentCta => 'ATTIVA IL COACH';

  @override
  String get coachConsentEyebrow => 'COACH · CONSENSO';

  @override
  String get coachConsentDismissCta => 'NON ORA';

  @override
  String get coachConsentRevokeHint =>
      'Puoi revocare il consenso quando vuoi da Profilo → Coach.';

  @override
  String get coachDisclosureTitle => 'Il Coach usa un fornitore esterno';

  @override
  String get coachDisclosureBody =>
      'Per generare gli insight, Kite invia le tue metriche a DeepSeek, un fornitore con server in Cina. Escono dal telefono solo numeri — sessioni, altezza dei salti, velocità, foil time, pump, vento medio — e un identificativo casuale che non è il tuo account.';

  @override
  String get coachDisclosureNever =>
      'Non escono mai nome, email, username, posizione, nome dello spot, tracciato GPS, foto.';

  @override
  String get coachDisclosureShort =>
      'Il Coach invia a DeepSeek (Cina) solo metriche pseudonimizzate: mai nome, email o posizione precisa. Puoi revocare il consenso dal profilo.';

  @override
  String get coachPromptProgress => 'Come sto progredendo nell\'ultimo mese?';

  @override
  String get coachPromptWeakness => 'Qual è il mio punto debole più evidente?';

  @override
  String get coachPromptNextSession =>
      'Che cosa provo nella prossima sessione?';

  @override
  String get coachChatEmpty => 'Chiedi qualcosa sulle tue sessioni.';

  @override
  String get a11ySendMessage => 'Invia';

  @override
  String get paywallHeadline =>
      'Pro è per chi vuole il perché, non solo il cosa.';

  @override
  String get paywallSubhead => 'Quattro cose che i numeri grezzi non ti danno.';

  @override
  String get paywallFreeTitle => 'Il tracking resta gratis. Per sempre.';

  @override
  String paywallFreeFeaturesSentence(String features) {
    return '$features Nessuna prova, nessun limite, nessuna carta.';
  }

  @override
  String get paywallFeatureJumps => 'Salti';

  @override
  String get paywallFeatureHeight => 'Altezza';

  @override
  String get paywallFeatureAirtime => 'Airtime';

  @override
  String get paywallFeatureFoilTime => 'Tempo foil';

  @override
  String get paywallFeatureSpeed => 'Velocità';

  @override
  String get paywallFeatureFullHistory => 'Storico completo';

  @override
  String get paywallBenefitCoachTitle => 'AI Coach';

  @override
  String get paywallBenefitCoachBody =>
      'Pattern e progressione estratti dalle tue sessioni.';

  @override
  String get paywallBenefitTrendsTitle => 'Trend approfonditi';

  @override
  String get paywallBenefitTrendsBody =>
      'Grafici di tutta la stagione, oltre la finestra gratuita di 30 giorni.';

  @override
  String get paywallBenefitSpotTitle => 'Intelligenza sugli spot';

  @override
  String get paywallBenefitSpotBody =>
      'I periodi migliori nei tuoi spot, dal tuo storico e dalla community.';

  @override
  String get paywallBenefitExportTitle => 'Export GPX';

  @override
  String get paywallBenefitExportBody =>
      'Porti via ogni traccia, nel formato che leggono tutti.';

  @override
  String get paywallMonthlyCaption => 'MENSILE';

  @override
  String paywallYearlyCaption(int pct) {
    return 'ANNUALE · −$pct%';
  }

  @override
  String get paywallYearlyPlainCaption => 'ANNUALE';

  @override
  String get paywallGoProCta => 'Passa a Pro';

  @override
  String get paywallRestoreCta => 'Ripristina gli acquisti';

  @override
  String get paywallRetryCta => 'Riprova';

  @override
  String get paywallLoadingPrices => 'Carico i prezzi…';

  @override
  String get paywallActiveTitle => 'Sei su Kite Pro.';

  @override
  String get paywallManageCta => 'Gestisci l’abbonamento';

  @override
  String get paywallRenewalDisclosure =>
      'Abbonamento con rinnovo automatico. Si rinnova se non disdici almeno 24 h prima della fine del periodo. Lo gestisci e lo disdici nell’App Store.';

  @override
  String get paywallTermsLink => 'Termini';

  @override
  String get paywallPrivacyLink => 'Privacy';

  @override
  String paywallLegalFallback(String email) {
    return 'Termini e privacy: $email';
  }

  @override
  String get paywallStoreUnsupported =>
      'Gli acquisti in-app non sono disponibili su questo dispositivo.';

  @override
  String get paywallStoreDisabled =>
      'Gli acquisti in-app sono disattivati su questo dispositivo. Controlla le restrizioni di Tempo di utilizzo, poi riprova.';

  @override
  String get paywallPricesUnavailable =>
      'I prezzi non sono disponibili adesso. Riprova tra un momento.';

  @override
  String get paywallEntitlementUnknown =>
      'Non siamo riusciti a controllare il tuo abbonamento. Se hai già Kite Pro, tocca Ripristina gli acquisti.';

  @override
  String get paywallStatusBuying => 'Apro l’App Store…';

  @override
  String get paywallStatusPending =>
      'In attesa di approvazione. Non è stato addebitato nulla.';

  @override
  String get paywallStatusVerifying => 'Confermo l’acquisto…';

  @override
  String get paywallStatusRestoring => 'Cerco gli acquisti precedenti…';

  @override
  String get paywallFailureStoreUnavailable =>
      'L’App Store non è disponibile su questo dispositivo.';

  @override
  String get paywallFailureNotSignedIn =>
      'Accedi prima: l’abbonamento è legato al tuo account Kite.';

  @override
  String get paywallFailureStoreError =>
      'L’App Store non è riuscito a completare l’acquisto.';

  @override
  String get paywallFailureNetwork =>
      'Nessuna connessione. Non si perde nulla: completiamo l’acquisto appena torni online.';

  @override
  String get paywallFailureInvalidTransaction =>
      'Non siamo riusciti a confermare questo acquisto con Apple.';

  @override
  String get paywallFailureUnknownProduct =>
      'Non possiamo ancora confermare questo abbonamento. Sarà confermato automaticamente.';

  @override
  String get paywallFailureAlreadyLinked =>
      'Questo abbonamento è già collegato a un altro account Kite.';

  @override
  String get paywallFailureServer =>
      'Non siamo riusciti a raggiungere Kite. L’acquisto sarà confermato automaticamente.';

  @override
  String get paywallFailureNotActive => 'Quell’abbonamento non è più attivo.';

  @override
  String get paywallFailureNothingToRestore =>
      'Nessun acquisto da ripristinare su questo ID Apple.';

  @override
  String get paywallFailureUnknown => 'Qualcosa è andato storto.';

  @override
  String get spotOffline => 'Serve una connessione per questo spot.';

  @override
  String get spotNotFound => 'Spot non trovato.';

  @override
  String get spotLoadError => 'Impossibile caricare lo spot.';

  @override
  String get spotWeatherError => 'Meteo non caricato — trascina per riprovare.';

  @override
  String get spotHomeCaption => 'HOME SPOT';

  @override
  String get spotCaption => 'SPOT';

  @override
  String get spotSavedCaption => '★ SALVATO';

  @override
  String get spotForecastNowCaption => 'PREVISIONE ORA';

  @override
  String spotWindDetailCaption(int gust) {
    return 'RAFFICA $gust';
  }

  @override
  String spotTideCaption(String value) {
    return 'MAREA $value M';
  }

  @override
  String get spotForecastProvenance =>
      'Modello Open-Meteo · non una stazione reale';

  @override
  String spotDayKtCaption(String day) {
    return '$day · KT';
  }

  @override
  String get spotGroupLoadError => 'Gruppo non caricato.';

  @override
  String get spotJoinFailed => 'Impossibile unirsi al gruppo. Riprova.';

  @override
  String get spotLeaveFailed => 'Impossibile lasciare il gruppo. Riprova.';

  @override
  String get spotJoinCaption => 'ENTRA';

  @override
  String get spotLeaveCaption => 'ESCI';

  @override
  String get spotTodayCaption => 'OGGI IN QUESTO SPOT';

  @override
  String get spotAllSessionsLink => 'TUTTE ›';

  @override
  String get a11yAllSessions => 'Tutte le sessioni';

  @override
  String spotSessionMetaCaption(String sport, String foilTime) {
    return '$sport · $foilTime FOIL';
  }

  @override
  String get feedTitle => 'Feed';

  @override
  String get feedEmpty =>
      'Il feed è vuoto — segui altri rider o pubblica una sessione';

  @override
  String get feedOffline =>
      'Serve una connessione per il feed — il tracking resta libero offline.';

  @override
  String get feedLoadError => 'Non è stato possibile caricare il feed.';

  @override
  String get feedRefreshError => 'Aggiornamento non riuscito. Riprova.';

  @override
  String get feedLoadMoreError => 'Impossibile caricare altri post. Riprova.';

  @override
  String get feedReactionError =>
      'Non è stato possibile aggiornare la reazione. Riprova.';

  @override
  String get feedNoHomeSpot =>
      'Imposta uno spot di casa in Profilo per filtrare per spot.';

  @override
  String get feedFilterAllCaption => 'TUTTI';

  @override
  String get feedFilterSpotCaption => 'SPOT';

  @override
  String get feedFilterFollowingCaption => 'SEGUITI';

  @override
  String get feedLoadingMore => 'Caricamento…';

  @override
  String get feedLoadMore => 'Carica altri';

  @override
  String get feedGoToSessions => 'Vai alle sessioni';

  @override
  String get feedLeaderboardsLink => 'CLASSIFICHE ›';

  @override
  String get a11yLeaderboards => 'Classifiche';

  @override
  String get a11ySearchRiders => 'Cerca rider';

  @override
  String a11yOpenPost(String name) {
    return 'Apri il post di $name';
  }

  @override
  String a11yOpenProfileOf(String name) {
    return '$name — apri il profilo';
  }

  @override
  String feedPostMetaCaption(String spot, String timeAgo) {
    return '$spot · $timeAgo';
  }

  @override
  String get metricMaxHeightUnitCaption => 'M MAX';

  @override
  String get metricKtTopCaption => 'KT MAX';

  @override
  String get metricPumpPerMinShortCaption => 'PUMP/MIN';

  @override
  String get feedSpotRecordCaption => 'M · RECORD DELLO SPOT';

  @override
  String feedSendItCaption(String glyph, int count) {
    return '$glyph $count';
  }

  @override
  String a11ySendIt(int count) {
    return 'Send it, $count';
  }

  @override
  String a11ySendItDone(int count) {
    return 'Send it, $count, già inviato';
  }

  @override
  String feedCommentsCaption(int count) {
    return '◻ $count';
  }

  @override
  String a11yBusySuffix(String label) {
    return '$label, invio in corso';
  }

  @override
  String get riderSearchTitle => 'Cerca rider';

  @override
  String get riderSearchHint => 'Nome o @username';

  @override
  String get riderSearchOffline => 'Serve una connessione per cercare rider.';

  @override
  String get riderSearchEmptyPrompt => 'Cerca un rider per nome o username.';

  @override
  String get riderSearchError => 'Ricerca non riuscita. Riprova.';

  @override
  String get riderSearchNoResults => 'Nessun rider trovato.';

  @override
  String riderUsernameHandle(String username) {
    return '@$username';
  }

  @override
  String get postOffline =>
      'Serve una connessione per questo post — il tracking resta libero offline.';

  @override
  String get postLoadError => 'Non è stato possibile caricare il post.';

  @override
  String get postNotFound => 'Post non trovato.';

  @override
  String get postCommentError =>
      'Non è stato possibile inviare il commento. Riprova.';

  @override
  String get postCommentsUnavailable => 'Commenti non disponibili.';

  @override
  String get postOlderCommentsError =>
      'Commenti precedenti non caricati. Riprova.';

  @override
  String get postOlderCommentsCaption => 'COMMENTI PRECEDENTI';

  @override
  String get postSpotRecordCaption => 'RECORD DELLO SPOT · ALTEZZA';

  @override
  String get postBestJumpCaption => 'MIGLIOR SALTO · ALTEZZA';

  @override
  String postAirtimeCaption(String seconds) {
    return '$seconds S AIRTIME';
  }

  @override
  String get postOpenSession => 'Apri la sessione';

  @override
  String get metricRidingCaption => 'IN ACQUA';

  @override
  String postSentItCta(int count) {
    return '▲ sent it · $count';
  }

  @override
  String postSendItCta(int count) {
    return '△ send it · $count';
  }

  @override
  String a11ySentIt(int count) {
    return 'Sent it, $count';
  }

  @override
  String get postAuthorBadge => 'AUTORE';

  @override
  String get postComposerHint => 'Aggiungi un commento…';

  @override
  String get leaderboardTitle => 'Classifiche';

  @override
  String get leaderboardFootnote =>
      'Solo sessioni pubbliche · aggiornata ogni ora';

  @override
  String get leaderboardOffline => 'Serve una connessione per la classifica.';

  @override
  String get leaderboardError => 'Classifica non disponibile. Riprova.';

  @override
  String get leaderboardEmpty =>
      'Nessuna sessione pubblicata per questo periodo.';

  @override
  String get leaderboardNoRank =>
      'Non sei ancora in classifica. Pubblica una sessione pubblica per entrarci.';

  @override
  String get leaderboardSignedOut =>
      'Accedi per vedere la tua posizione in classifica.';

  @override
  String get leaderboardMySessions => 'Le mie sessioni';

  @override
  String get leaderboardScopeSheetTitle => 'CLASSIFICA DI';

  @override
  String get leaderboardScopeAllSpots => 'Tutti gli spot';

  @override
  String get leaderboardScopeHomeSpot => 'Il mio home spot';

  @override
  String get leaderboardScopeSearch => 'Cerca uno spot…';

  @override
  String get leaderboardChangeScopeLink => 'CAMBIA ›';

  @override
  String get a11yChangeLeaderboardScope => 'Cambia lo scope della classifica';

  @override
  String get leaderboardPeriodWeekCaption => 'SETTIMANA';

  @override
  String get leaderboardPeriodMonthCaption => 'MESE';

  @override
  String get leaderboardPeriodAllCaption => 'SEMPRE';

  @override
  String leaderboardMetaCaption(String sport, String jumps) {
    return '$sport · $jumps';
  }

  @override
  String get profileFootnote =>
      'Le sessioni sono salvate su questo dispositivo.';

  @override
  String profileVersionFootnote(String version, String note) {
    return '$version · $note';
  }

  @override
  String get sportBothCaption => 'WING + KITE';

  @override
  String get levelCaptionLearning => 'PRIME ARMI';

  @override
  String get levelCaptionIntermediate => 'INTERMEDIO';

  @override
  String get levelCaptionAdvanced => 'AVANZATO';

  @override
  String get visibilityPrivateShort => 'Solo tu';

  @override
  String get visibilityFollowersShort => 'Chi ti segue';

  @override
  String get visibilityPublicShort => 'Tutti, anche senza account';

  @override
  String get unitsMetric => 'Metri · nodi';

  @override
  String get unitsImperial => 'Piedi · mph';

  @override
  String get unitsMetricCaption => 'METRI · NODI';

  @override
  String get unitsImperialCaption => 'PIEDI · MPH';

  @override
  String get profileNoHomeSpot => 'Nessuno spot di casa';

  @override
  String get profileHomeSpotError =>
      'Spot di casa non caricato — controlla la connessione.';

  @override
  String get profileToleranceSheetTitle => 'Misurazione e tolleranza';

  @override
  String get profileSettingsCaption => 'IMPOSTAZIONI';

  @override
  String get a11ySettings => 'Impostazioni';

  @override
  String profileIdentityCaption(String sport, String level, String spot) {
    return '$sport · $level · $spot';
  }

  @override
  String get profileAccountLinked => 'Account collegato';

  @override
  String get profileGuestCaption => 'OSPITE';

  @override
  String get profileCommunityLinked => 'Community collegata';

  @override
  String get profileSignInExplainer =>
      'Accedi per pubblicare e seguire altri rider';

  @override
  String get profileSignOutFailed => 'Uscita non riuscita. Riprova.';

  @override
  String get profileAccountSheetTitle => 'Account';

  @override
  String get profileSignOutExplainer =>
      'Le sessioni registrate e quelle in coda di pubblicazione resteranno sul telefono: verranno pubblicate con il prossimo account che accede.';

  @override
  String get profileSignOut => 'Esci';

  @override
  String get profileSigningOut => 'Uscita…';

  @override
  String get profileUnavailable => 'Profilo non disponibile';

  @override
  String get profilePickUsername => 'Scegli uno username';

  @override
  String profileFollowersCount(String count) {
    return '$count follower';
  }

  @override
  String profileFollowingCount(String count) {
    return '$count seguiti';
  }

  @override
  String get a11yProfileLoading => 'Profilo in caricamento';

  @override
  String get profileEditTitle => 'Modifica profilo';

  @override
  String get profileEditLink => 'MODIFICA ›';

  @override
  String get errorAvatarUpload => 'Caricamento avatar non riuscito. Riprova.';

  @override
  String get profileRemoveAvatar => 'Rimuovi foto';

  @override
  String get errorAvatarRemove => 'Rimozione avatar non riuscita. Riprova.';

  @override
  String get errorSaveFailed => 'Salvataggio non riuscito. Riprova.';

  @override
  String get a11yChangeAvatar => 'Cambia avatar';

  @override
  String get profileNameLabel => 'Nome';

  @override
  String get profileUsernameLabel => 'Username';

  @override
  String get profileSaving => 'Salvataggio…';

  @override
  String get profileSave => 'Salva';

  @override
  String metricBestHeightUnitCaption(String unit) {
    return 'ALTEZZA MAX $unit';
  }

  @override
  String get metricBestAirtimeCaption => 'AIRTIME MAX S';

  @override
  String get profileSettingsSport => 'Sport';

  @override
  String get profileSportSheetTitle => 'SPORT';

  @override
  String get profileSettingsLevel => 'Livello';

  @override
  String get profileLevelSheetTitle => 'LIVELLO';

  @override
  String get profileSettingsHomeSpot => 'Spot di casa';

  @override
  String get profileHomeSpotSubtitle =>
      'Fissato in Home, scope predefinito della classifica';

  @override
  String get profileHomeSpotNotSetCaption => 'NON IMPOSTATO';

  @override
  String get profileSettingsPrivacy => 'Privacy delle sessioni';

  @override
  String get profilePrivacySubtitle => 'Proposta quando pubblichi una sessione';

  @override
  String get profilePrivacySheetTitle => 'PRIVACY DELLE SESSIONI';

  @override
  String get profileSettingsUnits => 'Unità';

  @override
  String get profileUnitsSheetTitle => 'UNITÀ';

  @override
  String get profileSettingsTolerance => 'Misurazione e tolleranza';

  @override
  String get profileToleranceSubtitle => 'Come calcoliamo altezza e airtime';

  @override
  String get profileSettingsExport => 'Esporta i miei dati';

  @override
  String get profileExportSubtitle =>
      'Ogni sessione in GPX + JSON, più il tuo profilo';

  @override
  String get profileExportTrailingCaption => 'GPX · JSON';

  @override
  String get profileSettingsBlocked => 'Utenti bloccati';

  @override
  String get profileSettingsGear => 'Gear / Quiver';

  @override
  String get profileExportFailed => 'Export non riuscito. Riprova.';

  @override
  String get profileExportingTitle => 'Export dei tuoi dati';

  @override
  String get profileExportingSubtitle =>
      'GPX + JSON per ogni sessione, più il tuo profilo';

  @override
  String profileTrailingWithChevron(String text) {
    return '$text ›';
  }

  @override
  String get profileSettingsWatch => 'App Watch';

  @override
  String get watchPairedCaption => 'ABBINATO';

  @override
  String get watchNotPairedCaption => 'NON ABBINATO';

  @override
  String get watchAppNotInstalledCaption => 'APP NON INSTALLATA';

  @override
  String get watchHelpReady =>
      'Il tuo Apple Watch è abbinato e l\'app Kite è installata. Le sessioni arrivano qui da sole quando fermi una registrazione.';

  @override
  String get watchHelpNotPaired =>
      'Nessun Apple Watch è abbinato a questo iPhone. Abbinane uno dall\'app Watch sull\'iPhone, poi installa Kite dalla sua scheda App Store.';

  @override
  String get watchHelpAppNotInstalled =>
      'L\'app Kite per Watch non è installata. Apri l\'app Watch sull\'iPhone, scorri fino ad App disponibili e installa Kite.';

  @override
  String get watchHelpUnsupported =>
      'Questo dispositivo non può abbinare un Apple Watch. Per registrare serve un Apple Watch.';

  @override
  String get watchHelpUnknown =>
      'Lo stato del Watch non è ancora disponibile. Riapri l\'app con l\'Apple Watch vicino.';

  @override
  String get subscriptionActiveCaption => 'ATTIVO';

  @override
  String get subscriptionNotActiveCaption => 'NON ATTIVO';

  @override
  String a11ySubscription(String plan, String status) {
    return '$plan, $status';
  }

  @override
  String get followListFollowersTitle => 'Follower';

  @override
  String get followListFollowingTitle => 'Seguiti';

  @override
  String get followListLoadError => 'Impossibile caricare la lista.';

  @override
  String get followListEmpty => 'Nessuno, per ora.';

  @override
  String get followListLoadMore => 'Carica altri';

  @override
  String get followListLoadingMore => 'Carico…';

  @override
  String get followListLoadMoreError =>
      'Impossibile caricare altri rider. Riprova.';

  @override
  String get blockedUsersTitle => 'Utenti bloccati';

  @override
  String get blockedUsersEmpty => 'Nessun utente bloccato.';

  @override
  String get blockedUnblock => 'Sblocca';

  @override
  String get blockedUnblockFailed => 'Sblocco non riuscito. Riprova.';

  @override
  String get miniProfileUnavailable => 'Profilo non disponibile.';

  @override
  String get miniProfileBlockedNote => 'Non disponibile';

  @override
  String get miniProfileUpdateFailed => 'Aggiornamento non riuscito. Riprova.';

  @override
  String get miniProfileFollowersCaption => 'FOLLOWER';

  @override
  String get miniProfileFollowingCaption => 'SEGUITI';

  @override
  String get miniProfileBlockedCaption => 'UTENTE BLOCCATO';

  @override
  String get miniProfileFollowCaption => 'SEGUI';

  @override
  String get miniProfileFollowingButtonCaption => 'SEGUI GIÀ';

  @override
  String get reportReasonSpam => 'Spam';

  @override
  String get reportReasonAbuse => 'Comportamento offensivo';

  @override
  String get reportReasonFakeData => 'Dati falsi';

  @override
  String get reportReasonOther => 'Altro';

  @override
  String get reportFailed => 'Segnalazione non riuscita. Riprova.';

  @override
  String get blockFailed => 'Blocco non riuscito. Riprova.';

  @override
  String get reportSent => 'Segnalazione inviata.';

  @override
  String get blockUserTitle => 'Blocca utente';

  @override
  String get blockUserBody =>
      'Non vedrai più i suoi contenuti. Puoi sbloccarlo in seguito da Profilo → Utenti bloccati.';

  @override
  String get commonBlock => 'Blocca';

  @override
  String get userBlocked => 'Utente bloccato.';

  @override
  String get reportBlockActionsCaption => 'AZIONI';

  @override
  String get reportUser => 'Segnala';

  @override
  String get reportReasonCaption => 'MOTIVO DELLA SEGNALAZIONE';

  @override
  String get routeNotFound => 'Pagina non trovata.';

  @override
  String get routeGoHome => 'Home';

  @override
  String postCommentsCaption(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n COMMENTI',
      one: '1 COMMENTO',
    );
    return '$_temp0';
  }

  @override
  String get toleranceNoteHeadline =>
      'NOTA DI MISURA — sempre a schermo, mai nascosta:';

  @override
  String toleranceNoteBody(int gpsHz, int imuHz, int windowS) {
    return 'GPS del Watch a circa $gpsHz Hz + IMU a $imuHz Hz, aggregati in finestre da $windowS s. Altezze, airtime e velocità sono stime da questi campioni: la tolleranza non è ancora pubblicata — verrà misurata su sessioni di riferimento prima di comparire qui.';
  }

  @override
  String toleranceNoteInline(int gpsHz, int imuHz) {
    return 'GPS del Watch ~$gpsHz Hz + IMU $imuHz Hz. Tolleranza non ancora misurata.';
  }

  @override
  String get jumpArcNoteDecorative =>
      'Arco stilizzato da altezza e airtime misurati — non è una traccia da sensore. La banda ombreggiata è decorativa, non una banda di misura — tolleranza non ancora misurata.';

  @override
  String jumpArcNoteTolerance(String tolerance) {
    return 'Arco stilizzato da altezza e airtime misurati — non è una traccia da sensore. Banda ombreggiata = tolleranza di $tolerance m.';
  }

  @override
  String get coachPrivacyNote =>
      'Il Coach legge solo i dati delle tue sessioni e il tuo gear. Non vede mai le sessioni private degli altri rider.';

  @override
  String a11yDeltaUp(String value) {
    return 'in aumento di $value';
  }

  @override
  String a11yDeltaDown(String value) {
    return 'in calo di $value';
  }

  @override
  String weatherStaleMinutesCaption(int n) {
    return 'DATO DI $n MIN FA';
  }

  @override
  String weatherStaleHoursCaption(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'DATO DI $n H FA',
      one: 'DATO DI 1 H FA',
    );
    return '$_temp0';
  }

  @override
  String get a11yHourlyWindUnavailable => 'Previsione oraria non disponibile.';

  @override
  String a11yHourlyWindHour(String hour, int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n nodi',
      one: '1 nodo',
    );
    return '$hour $_temp0';
  }

  @override
  String a11yHourlyWind(String hours) {
    return 'Vento orario: $hours.';
  }

  @override
  String a11yHourlyWindWithBest(String hours, String from, String to) {
    return 'Vento orario: $hours. Finestra migliore $from–$to.';
  }

  @override
  String a11yWindFrom(String dir) {
    return 'Vento da $dir.';
  }

  @override
  String a11yWindFromDegrees(String dir, int deg) {
    return 'Vento da $dir, $deg gradi.';
  }

  @override
  String get accountDeleteRow => 'Elimina account';

  @override
  String get accountDeleteTitle => 'Elimina account';

  @override
  String get accountDeleteBody =>
      'Rimuove dai nostri server profilo, sessioni pubblicate, tracce, immagine del profilo, commenti e reazioni, e revoca l\'accesso Sign in with Apple. Non si può annullare.';

  @override
  String get accountDeleteKeepsLocal =>
      'Le sessioni registrate su questo iPhone restano su questo iPhone.';

  @override
  String get accountDeleteConfirmWord => 'ELIMINA';

  @override
  String accountDeleteConfirmPrompt(String word) {
    return 'Scrivi $word per confermare';
  }

  @override
  String get accountDeleteButton => 'Elimina il mio account';

  @override
  String get accountDeleteBusy => 'Eliminazione…';

  @override
  String get accountDeleteDone => 'Account eliminato.';

  @override
  String get accountDeleteDoneBody =>
      'Il tuo account e tutto ciò che avevi pubblicato non sono più sui nostri server. Puoi continuare a registrare sessioni senza account.';

  @override
  String get accountDeleteAppleNotRevoked =>
      'Non siamo riusciti a revocare Sign in with Apple. Rimuovi Kite da Impostazioni › il tuo nome › Accedi con Apple.';

  @override
  String get accountDeleteErrorOffline =>
      'Serve una connessione per eliminare l\'account. Non è stato cancellato nulla.';

  @override
  String get accountDeleteErrorSession =>
      'La sessione è scaduta. Accedi di nuovo e riprova.';

  @override
  String get accountDeleteErrorRetry =>
      'Eliminazione non riuscita. Non è stato cancellato nulla: riprova.';

  @override
  String get accountDeleteClose => 'Chiudi';

  @override
  String get profileLegalRow => 'Privacy e termini';

  @override
  String get profileSupportRow => 'Aiuto e supporto';

  @override
  String get profileSupportSubtitle =>
      'Scrivici — rispondiamo entro 5 giorni lavorativi';

  @override
  String get syncStatusTitle => 'Sincronizzazione';

  @override
  String get syncStatusSubtitle => 'Operazioni non ancora arrivate al server';

  @override
  String syncStatusPendingCaption(int n) {
    return '$n IN SOSPESO';
  }

  @override
  String get syncStatusIntro =>
      'Queste operazioni non sono ancora arrivate al server. Restano in coda e vengono ritentate da sole.';

  @override
  String get syncStatusEmpty => 'Non è rimasto niente in coda.';

  @override
  String get syncStatusSheetQueuedCaption => 'IN CODA';

  @override
  String get syncStatusSheetStoppedCaption => 'PUBBLICAZIONI FERME';

  @override
  String get syncStatusRetryNow => 'Riprova adesso';

  @override
  String get syncStatusRetrying => 'Riprovo…';

  @override
  String syncStatusConsequence(String consequence) {
    return 'Finché non passa: $consequence.';
  }

  @override
  String get syncStatusRetryAuthPaused =>
      'Non ho potuto riprovare: la sessione è scaduta. Accedi di nuovo e la coda riparte da sola.';

  @override
  String get syncStatusRetryBusy =>
      'Una sincronizzazione era già in corso. Non ho ritentato niente — riprova tra un momento.';

  @override
  String get syncStatusRetryFailed => 'La riprova non è partita. Riprova.';

  @override
  String get syncStatusNeverTried => 'In coda, nessun tentativo fallito.';

  @override
  String syncStatusFailedPublish(String date) {
    return 'Pubblicazione non riuscita — $date';
  }

  @override
  String get legalSheetTitle => 'Privacy e termini';

  @override
  String legalUpdated(String date) {
    return 'Ultimo aggiornamento $date';
  }

  @override
  String get legalPrivacyLink => 'Informativa sulla privacy';

  @override
  String get legalTermsLink => 'Termini di servizio';

  @override
  String legalUnavailable(String email) {
    return 'I documenti non sono pubblicati in questa build. Scrivi a $email e te li mandiamo.';
  }

  @override
  String legalOpenFailed(String url) {
    return 'Impossibile aprire $url';
  }

  @override
  String get supportSheetTitle => 'Aiuto e supporto';

  @override
  String supportReplyPolicy(String email) {
    return 'Scrivi a $email. Rispondiamo entro 5 giorni lavorativi.';
  }

  @override
  String get supportDiagnosticsLabel => 'Inviato insieme al messaggio';

  @override
  String get supportEmailButton => 'Scrivi al supporto';

  @override
  String get supportFaqLink => 'Problemi frequenti';

  @override
  String get supportMailSubject => 'Kite — supporto';

  @override
  String get loginConsentLabel =>
      'Ho almeno 16 anni e accetto l\'informativa sulla privacy e i termini.';

  @override
  String get loginConsentRequired => 'Spunta la casella per accedere.';

  @override
  String get loginSharePublicTitle => 'Cosa vedranno gli altri rider';

  @override
  String loginShareName(String name) {
    return 'Nome: $name';
  }

  @override
  String loginShareHomeSpot(String spot) {
    return 'Spot di casa: $spot';
  }

  @override
  String get loginShareSportLevel => 'Sport e livello';

  @override
  String get loginShareNotSet => 'non impostato';

  @override
  String get loginShareToggleLabel => 'Pubblicali sul mio profilo';

  @override
  String get trendMetricHeightChip => 'ALTEZZA';

  @override
  String get trendMetricAirtimeChip => 'AIRTIME';

  @override
  String get trendMetricSpeedChip => 'VELOCITÀ';

  @override
  String get trendMetricFoilChip => 'FOIL %';

  @override
  String get trendMetricPumpChip => 'PUMP';

  @override
  String get trendMetricGybeChip => 'GYBE';

  @override
  String get trendMetricHeightTitle => 'Max altezza';

  @override
  String get trendMetricAirtimeTitle => 'Max airtime';

  @override
  String get trendMetricSpeedTitle => 'Top speed';

  @override
  String get trendMetricFoilTitle => 'Tempo in foil';

  @override
  String get trendMetricPumpTitle => 'Pump al minuto';

  @override
  String get trendMetricGybeTitle => 'Gybe riusciti';

  @override
  String trendChartCaption(String title, int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'ultime $n',
      one: 'ultima sessione',
    );
    return '$title · $_temp0';
  }

  @override
  String get trendNoDataForMetric =>
      'Nessun dato per questa metrica nel periodo';

  @override
  String trendLockedChip(String label) {
    return '$label ✦';
  }

  @override
  String trendLockedChipA11y(String label) {
    return '$label — Kite Pro';
  }

  @override
  String get trendProLabel => 'KITE PRO';

  @override
  String get trendUpsellTitle => 'Trend avanzati con Kite Pro';

  @override
  String get trendUpsellBody =>
      'Airtime, velocità, foil, pump e gybe nel tempo, il meglio per ogni spot e la storia dei tuoi record.';

  @override
  String get trendSpotBreakdownTitle => 'Best per spot';

  @override
  String get trendPbTimelineTitle => 'I tuoi PB nel tempo';

  @override
  String get trendPbTimelineCaption => 'DI SEMPRE, NON SOLO IL PERIODO';

  @override
  String get spotIntelligenceWhenCaption => 'QUANDO SI VA IN ACQUA QUI';

  @override
  String get spotIntelligenceBestWindowLabel => 'Fascia più battuta';

  @override
  String get spotIntelligenceBestMonthLabel => 'Mese più battuto';

  @override
  String get spotIntelligenceRecordsCaption => 'RECORD DELLO SPOT';

  @override
  String get spotIntelligenceRecordJumpLabel => 'Salto più alto (m)';

  @override
  String get spotIntelligenceRecordSpeedLabel => 'Velocità massima (kt)';

  @override
  String get spotIntelligenceSuppressed =>
      'Troppo pochi rider pubblici qui per statistiche anonime.';

  @override
  String spotIntelligenceSummary(int riders, int sessions, int last30) {
    String _temp0 = intl.Intl.pluralLogic(
      riders,
      locale: localeName,
      other: '$riders rider',
      one: '1 rider',
    );
    String _temp1 = intl.Intl.pluralLogic(
      sessions,
      locale: localeName,
      other: '$sessions sessioni pubbliche',
      one: '1 sessione pubblica',
    );
    String _temp2 = intl.Intl.pluralLogic(
      last30,
      locale: localeName,
      other: '$last30 negli ultimi 30 giorni',
      one: '1 negli ultimi 30 giorni',
    );
    return '$_temp0 · $_temp1 · $_temp2';
  }

  @override
  String get spotProLabel => 'KITE PRO';

  @override
  String get spotIntelligenceUpsellTitle =>
      'Intelligence dello spot con Kite Pro';

  @override
  String get spotIntelligenceUpsellBody =>
      'Fascia oraria e mese in cui si va davvero in acqua qui, e i record dello spot.';

  @override
  String get windAlertsTitle => 'Alert vento';

  @override
  String get windAlertsSubtitle => 'Quando il vento sale ai tuoi spot';

  @override
  String get windAlertsEmpty =>
      'Nessun alert. Aprine uno dalla pagina di uno spot.';

  @override
  String windAlertRowCaption(int minKn, String dirs) {
    return 'DA $minKn KT · $dirs';
  }

  @override
  String get windAlertAllDirections => 'TUTTE LE DIREZIONI';

  @override
  String get windAlertDeleteCta => 'ELIMINA';

  @override
  String get windAlertDeleteError =>
      'Non è stato possibile eliminare l\'alert. Riprova.';

  @override
  String get a11yDeleteWindAlert => 'Elimina alert';

  @override
  String get windAlertRowLabel => 'Avvisami quando c\'è vento';

  @override
  String windAlertSheetTitle(String spot) {
    return 'Avvisami a $spot';
  }

  @override
  String get windAlertSheetExplainer =>
      'Una notifica quando la previsione dà almeno due ore sopra la tua soglia, al massimo una ogni 6 ore. Mai fra le 22 e le 7.';

  @override
  String get windAlertThresholdCaption => 'SOGLIA';

  @override
  String get windAlertDirectionsCaption => 'DIREZIONI (VUOTO = TUTTE)';

  @override
  String get windAlertActivateCta => 'Attiva';

  @override
  String get windAlertActivatingCta => 'Attivo…';

  @override
  String get windAlertDeactivateCta => 'Disattiva';

  @override
  String get windAlertSaveError =>
      'Non è stato possibile salvare l\'alert. Riprova.';

  @override
  String get windAlertDeactivateError =>
      'Non è stato possibile disattivare l\'alert. Riprova.';

  @override
  String windAlertOnCaption(int minKn) {
    return 'DA $minKn KT';
  }

  @override
  String get windAlertOffCaption => 'ATTIVA';

  @override
  String get pushDenied =>
      'Le notifiche sono disattivate per Kite in Impostazioni iOS.';

  @override
  String get pushUnsupported =>
      'Le notifiche non sono disponibili su questo dispositivo.';

  @override
  String get a11yIncreaseThreshold => 'Aumenta soglia';

  @override
  String get a11yDecreaseThreshold => 'Diminuisci soglia';
}
