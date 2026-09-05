# Audit di pubblicabilità Kite — 2026-09-05

Inventario consolidato dei difetti aperti al 2026-09-05 sul branch `feat/release-readiness` (working tree con i fix di agosto non ancora committati). Fonti: audit multi-agente del 2026-08-28 (113 difetti, riverificati uno per uno oggi) e caccia con 16 lenti del 2026-09-05 (419 finding grezzi → dedup → verifica avversariale per file → 240 confermati, più 5 dal critico di completezza). Ogni voce è stata riletta sul codice da un revisore con il mandato di confutarla.

**Totale: 351 difetti** — critical 2, high 43, medium 121, low 185. Per impatto: app_store 18, mvp_feature 34, field_test 10, quality 224, none 65.

Convenzioni uid: `A<n>` = difetto dell'audit 2026-08-28 (n = numero nel report), `N<n>` = nuovo 2026-09-05, `C<n>` = aggiunto dal critico di completezza. Il piano `docs/superpowers/plans/2026-09-04-kite-release-readiness.md` cita questi uid in ogni task.

## Corretti dal 2026-08-28 (nel working tree, da committare)

- A4 — Manca il permesso INTERNET nel manifest Android main: le build di release non hanno rete
- A1 — allowsBackgroundLocationUpdates = true senza background mode "location" nel WKBackgroundModes del watch: crash all'avvio sessione
- A2 — Manca NSMotionUsageDescription nel target watch: CMAltimeter fa crashare l'app (SDK watchOS >= 10.5)
- A7 — Manca NSPhotoLibraryUsageDescription nell'Info.plist iOS con requestFullMetadata attivo
- A31 — Versione del watch app hardcoded: divergera' dalla versione iOS al primo bump e blocca l'upload
- A3 — Migrazione v1→v2 non atomica e non idempotente: un'interruzione a metà rende il DB inapribile per sempre
- A101 — "FULL FORECAST ›" e un controllo morto senza feedback quando non c'e un home spot

## Confutati nella verifica del 2026-09-05 (non sono difetti)

- test/data/session_dao_test.dart — Test dipendente da tempo reale: watchSessions attende un Future.delayed(100ms) invece di un'attesa deterministica — *Snippet confermato: test/data/session_dao_test.dart:55-61 (listen → insertFullSession → Future.delayed(100ms) → expect(events.last, 1)); è l'unico sleep reale in test/. Ma lo scenario di flakiness non*
- supabase/migrations/20260804113544_core.sql — profiles non ha una colonna locale: coach AI (fase 3) e alert vento lato server non sapranno in che lingua rispondere — *Fatti verificati (core.sql:3-12 nessuna colonna locale; lib/data/providers.dart:70-71 locale solo in SharedPreferences; supabase/functions/ contiene solo `weather`) ma non è un difetto del codice esis*
- lib/ui/screens/paywall/paywall_screen.dart — Paywall non conforme a App Review 3.1.2: prezzi/trial da mock, claim "Cancel in two taps, in this app" falso, nessun Rip — *Fatti verificati ma non è un difetto autonomo: è un sottoinsieme integrale di idx 128. paywall_screen.dart:474 copy 'Cancel in two taps, in this app.' è prescritta letteralmente da docs/design/ui-spec*
- lib/ui/shell/app_shell.dart — Tab 'STATS' apre una schermata intitolata 'History', linkata da Home come 'TRENDS ›' e 'ALL N ›': tre nomi per la stessa — *Snippet esiste (app_shell.dart:52 'Stats'; history_screen.dart:451 'History'; home_screen.dart:142/146 'ALL N ›' e :162-163 'TRENDS ›' → KiteRoutes.history) ma è esattamente ciò che prescrive la spec *
- supabase/migrations/20260828090000_integrity_hardening.sql — CHECK aggiunti `NOT VALID` senza bonifica né `VALIDATE`: eventuali righe NaN/fuori range già presenti restano in `leader — *Verificato sul DB live (tool/db.sh psql, sola lettura): `select count(*) from public.session_metrics` = 0 righe, 0 fuori range. Non esistono dati storici da bonificare, quindi lo scenario 'riga NaN/30*
- supabase/migrations/20260804121955_core_hardening.sql — Nessun meccanismo di ban server-side (spec §5 'ban'): nessun flag su `profiles` e nessuna policy INSERT lo controlla, l' — *Snippet verificati: profiles senza flag ban (core.sql:3-12), sessions_insert_own solo identità (core_hardening.sql:16-17), comments_own/reactions_own solo identità+blocchi (social_hardening.sql:31-38)*
- supabase/migrations/20260804113544_core.sql — `gear` leggibile solo dal proprietario: i nomi dell'attrezzatura agganciata a sessioni pubbliche non sono mai risolvibil — *Fatto tecnico corretto: core.sql:116-117 `gear_own for all to authenticated using (user_id = auth.uid())` è l'unica policy su gear, session_gear_visible (131-132) espone i link. Ma non è un difetto ri*
- ios/ExportOptions-AdHoc.plist — ExportOptions contiene nomi di profilo inventati ('Kite Ad Hoc', 'Kite Watch Ad Hoc') invece dei segnaposto che doc e pr — *Nomi NON inventati: sono i nomi reali dei profili installati sul Mac (security cms su ~/Library/MobileDevice/Provisioning Profiles: 'Kite Ad Hoc' → 25T7KR6CEZ.com.enzocorsiero.kite, gta=false; 'Kite W*
- lib/data/sync/sync_service.dart — La traccia GPS integrale (compreso partenza/arrivo = auto/casa) viene caricata su Storage anche per visibilità 'Privata' — *Il codice fa ciò che descrive (sync_service.dart:268-270 upload incondizionato, visibility usata solo a :283), ma non è un difetto rispetto alla spec: l'azione è esplicitamente 'Pubblica sessione' (se*
- supabase/migrations/20260804114313_social.sql — `group_members` leggibile da anon: l'elenco degli user_id membri di ogni gruppo spot (frequentatori abituali di un luogo — *social.sql:109 `members_select … to authenticated, anon using (true)` esiste (social_hardening.sql:9-11 ridefinisce solo members_join). Ma l'esposizione è per design, non un difetto: (1) la spot page *

## Difetti aperti per area

### Watch e nativo iOS (56)

| uid | sev | blocca | sforzo | dove | difetto |
|---|---|---|---|---|---|
| A5 | high | quality | S | `ios/KiteWatch/Sensors/LocationProvider.swift:45` | Fix GPS in cache anteriore allo start schiacciato a tMs=0 invece di essere scartato |
| A6 | high | quality | M | `ios/KiteWatch/Sensors/WorkoutController.swift:103` | workoutSession(_:didFailWithError:) vuoto: la sessione muore in silenzio e l'app resta su recording |
| N36 | high | mvp_feature | M | `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:163` | Auto-stop intelligente con conferma al polso assente (Must §3, §8): la registrazione continua all'infinito |
| N33 | high | app_store | S | `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png:1` | Icona app iOS, watchOS e Android è ancora il placeholder Flutter: blocca la submission App Store (2.3.8) |
| A29 | medium | quality | M | `ios/KiteWatch/AppModel.swift:74` | La sweep di recovery post-crash puo' cancellare lo store della sessione live e far vincere un payload troncato |
| N156 | medium | field_test | M | `ios/KiteWatch/AppModel.swift:90` | Prompt Posizione non atteso e diniego Posizione/HealthKit mai gestito: sessione avviata e Water Lock inserito anche senza permessi |
| N158 | medium | mvp_feature | S | `ios/KiteWatch/AppModel.swift:126` | Nessun feedback aptico al salto (né al nuovo PB): solo testo su schermo spesso spento o in Water Lock |
| N55 | medium | quality | S | `ios/KiteWatch/AppModel.swift:143` | Avvio sessione fallito (`begin` che lancia) torna a idle senza feedback; diniego HealthKit/Posizione mai verificato (nessun check di authorizationStatus né stato d'errore in StartView) |
| N307 | medium | quality | M | `ios/KiteWatch/Sensors/LocationProvider.swift:43` | Watch: stato autorizzazione posizione mai letto (nessun delegate didChangeAuthorization/didFailWithError): con permesso negato la sessione parte, viene enqueuata e persistita su iPhone con track vuota (0 km) senza avviso |
| A30 | medium | quality | S | `ios/KiteWatch/Sensors/LocationProvider.swift:44` | LocationProvider scarta tutti i fix di un batch tranne l'ultimo |
| N317 | medium | quality | M | `ios/KiteWatch/Sensors/MotionProvider.swift:45` | Altimetro negato o in errore ignorato in silenzio: ogni salto viene registrato con altezza 0.0 m |
| N152 | medium | mvp_feature | M | `ios/KiteWatch/Sensors/MotionProvider.swift:51` | Campionamento adattivo (spec §4.1/§12) non implementato: IMU 50Hz, baro e GPS BestForNavigation fissi per tutta la sessione — differito esplicitamente dal piano 1b a dopo il primo field test con misure di consumo |
| N151 | medium | mvp_feature | M | `ios/KiteWatch/Sensors/WorkoutController.swift:23` | Nessuna recovery della HKWorkoutSession dopo crash: la registrazione non riprende e il workout resta orfano in Salute |
| N25 | medium | mvp_feature | S | `ios/KiteWatch/Views/InSessionView.swift:18` | Watch app: nessun Localizable.strings/xcstrings e UI mista IT/EN nelle tre view SwiftUI |
| N59 | medium | mvp_feature | M | `ios/KiteWatch/Views/StartView.swift:5` | Watch: nessun feedback aptico al salto (spec §4.1 'feedback al polso entro 1s') e accuratezza GPS non esposta alla UI; styling dichiarato placeholder (restyling fase 3) |
| N219 | medium | quality | S | `ios/KiteWatchCore/Sources/KiteWatchCore/ImuAggregator.swift:28` | ImuWindow.baroAltM è sample-and-hold dell'ultimo campione del secondo (non max): il refiner Dart pesa al 70% una quota grossolana e sottostima l'altezza dei salti brevi |
| N228 | medium | field_test | M | `ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift:39` | Atterraggi morbidi < 2.0 g non chiudono mai il salto: perso dopo 5 s o airtime/altezza estesi fino al prossimo colpo di chop; landingPeakG on-device = valore di crossing (mitigato dal refiner Dart quando ci sono finestre IMU) |
| N220 | medium | mvp_feature | M | `ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift:43` | Altezza salto = solo barometro sia on-device sia nel refiner Dart (0.7·baro + 0.3·baro): nessuna fusione IMU né sanity check GPS richiesti da spec §3/§4; copy replay 'GPS + accelerometer fusion' falso |
| N157 | medium | quality | S | `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:182` | UI live agganciata ai soli fix GPS: durata e velocità restano a 00:00/0.0 senza fix e nessuno stato GPS/IMU è mostrato |
| N131 | medium | app_store | S | `ios/Runner.xcodeproj/project.pbxproj:666` | App dichiarata nativa iPad (TARGETED_DEVICE_FAMILY 1,2): review su iPad senza Watch pairing e screenshot iPad obbligatori |
| N5 | medium | quality | M | `ios/Runner.xcodeproj/xcshareddata/xcschemes/KiteWatch.xcscheme:30` | Il target watch (AppModel, TransferManager, LocationProvider, MotionProvider, WorkoutController) non ha test target: `<Testables>` vuoto, recovery post-crash e ack mai esercitati |
| C1 | medium | mvp_feature | M | `ios/Runner/AppDelegate.swift:56` | Stato Watch mai rilevato: nessuna lettura di WCSession.isPaired/isWatchAppInstalled né canale verso Dart — utente senza Apple Watch o con watch app non installata vede solo «No sessions yet» senza spiegazione né CTA |
| N155 | medium | field_test | S | `ios/Runner/AppDelegate.swift:84` | Primo drain dell'inbox parte prima che Dart registri il handler: con 2+ file in inbox solo l'ultimo viene ingerito per avvio, gli altri ricevono reply nil |
| N154 | medium | field_test | S | `ios/Runner/AppDelegate.swift:87` | applicationDidBecomeActive non viene mai chiamato con UIScene: il secondo drain dell'inbox watch è codice morto |
| A32 | medium | quality | M | `ios/Runner/AppDelegate.swift:173` | Errori permanenti del payload (unsupported_schema / malformed_payload) ritentati all'infinito: nessuna quarantena in inbox |
| N24 | medium | mvp_feature | M | `ios/Runner/Info.plist:29` | iOS: usage description solo in inglese, nessun InfoPlist.strings/it.lproj, knownRegions = en+Base, nessun CFBundleLocalizations: App Store elenca solo 'English' e i prompt permessi restano EN per utenti IT |
| N197 | low | none | M | `ios/ExportOptions-AdHoc.plist:7` | Manca pipeline scriptata TestFlight/App Store (solo export Ad Hoc, uploadSymbols=false, nessun gate analyze/test): upload possibile solo a mano da Xcode Organizer |
| N242 | low | quality | S | `ios/KiteWatch/AppModel.swift:95` | Toggle 'Apple Health — Optional' persistito ma mai letto (né iPhone né Watch); copy 'Everything works without it' falsa perché la HKWorkoutSession è necessaria al GPS in background |
| N167 | low | quality | M | `ios/KiteWatch/AppModel.swift:156` | Nessun 'Scarta': ogni Start→Stop accidentale genera una sessione sull'iPhone e un workout in Salute |
| N231 | low | quality | S | `ios/KiteWatch/AppModel.swift:156` | Sessione senza campioni o di pochi secondi viene enqueued, ingerita e salvata come sessione 0:00 (stessa radice di idx 167) |
| N268 | low | quality | S | `ios/KiteWatch/AppModel.swift:174` | Stop sessione sul watch: encode JSON di ~1,7 MB (sortedKeys) e scrittura atomica eseguiti in modo sincrono sul main thread dentro stop() |
| N118 | low | none | S | `ios/KiteWatch/Info.plist:12` | `location` in WKBackgroundModes (ios/KiteWatch/Info.plist:12) non è un valore documentato da Apple: residuo ridondante rispetto a UIBackgroundModes, da rimuovere e validare l'archive prima del primo upload TestFlight |
| N57 | low | none | M | `ios/KiteWatch/KiteWatchApp.swift:5` | Action Button Ultra 'marca evento' (spec §4.1) non implementato — rinviato dal piano 1b a dopo il field test |
| N232 | low | quality | S | `ios/KiteWatch/Sensors/LocationProvider.swift:46` | speed = -1 (non disponibile) viene mappata a 0 m/s: il fix conta come 'fermo' e abbassa tempo in movimento, media e foil time invece di essere derivato o ignorato |
| N169 | low | quality | S | `ios/KiteWatch/Sensors/WorkoutController.swift:90` | Restart rapido dopo Stop: endCollection/finishWorkout del delegate .ended agiscono sul builder della NUOVA sessione e il workout precedente non viene salvato |
| N160 | low | quality | S | `ios/KiteWatch/Transfer/TransferManager.swift:91` | Il watch non implementa session(_:didFinish:error:): i transferFile falliti non vengono loggati né ritentati finché non scatta un nuovo activation o cambio di reachability |
| N168 | low | quality | S | `ios/KiteWatch/Views/InSessionView.swift:35` | Stop manuale immediato e irreversibile senza conferma né pausa (mitigato da Water Lock) |
| N164 | low | quality | S | `ios/KiteWatch/Views/InSessionView.swift:67` | Durata formattata mm:ss senza ore: oltre i 60 minuti mostra '75:32' e a 5h '300:00' |
| N236 | low | none | S | `ios/KiteWatch/Views/InSessionView.swift:81` | Watch mostra altezza/airtime on-device (solo baro) senza indicazione di stima; iPhone mostra valori raffinati diversi (fusione 0.7/0.3) |
| N172 | low | quality | S | `ios/KiteWatch/Views/StartView.swift:11` | Sport di default sempre Kite: la scelta non è persistita fra i lanci né allineata al profilo (kite/wing/both) dell'iPhone |
| N163 | low | quality | S | `ios/KiteWatch/Views/StartView.swift:29` | Tap target dei bottoni watch a 44 pt contro i 56×56 richiesti dalla ui-spec per mani bagnate/guanti |
| N166 | low | quality | M | `ios/KiteWatch/Views/SummaryView.swift:17` | Nessuna visibilità sullo stato di trasferimento: enqueue/flush falliti sono silenziosi e il watch non mostra sessioni in attesa di sync |
| N230 | low | quality | S | `ios/KiteWatchCore/Sources/KiteWatchCore/CrashSafeStore.swift:51` | Flush con write parziale non tronca all'offset pre-flush: al retry il buffer viene ri-appeso e la sola recovery post-crash produce track/IMU/salti duplicati |
| N227 | low | quality | S | `ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift:34` | airtime include la latenza spike→freefall (fino a 500 ms): bias sistematico su airtime/PB/total_airtime e gate 300 ms aggirabile con 20 ms di freefall reale |
| N165 | low | quality | S | `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:175` | Distanza live e del summary = Σ speed×dt: sovrastima sui gap GPS e differisce dalla distanza calcolata dall'iPhone |
| N62 | low | quality | M | `ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift:47` | Trasferimento monolitico watch→iPhone (deviazione conscia da spec §4.1, già a backlog): nessun 'riassunto subito, raw in background' |
| N161 | low | quality | S | `ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift:69` | Ogni cambio di reachability ritrasmette per intero i payload già consegnati ma non ancora ackati: nessun backoff né memoria dei transfer completati |
| N229 | low | field_test | S | `ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift:13` | jumpMaxAirtimeMs = 5000 scarta silenziosamente i salti più lunghi (i migliori), aggravato dalla latenza inclusa nell'airtime |
| N4 | low | quality | M | `ios/Runner/AppDelegate.swift:116` | Bridge iOS watch→Dart (inbox spool, drain, ack cumulativo) senza alcun test: RunnerTests è lo stub del template |
| A87 | low | none | S | `ios/Runner/AppDelegate.swift:249` | sendAckViaApplicationContext: read-modify-write da due code diverse e set ackSessionIds mai potato |
| N135 | low | none | S | `ios/Runner/Base.lproj/LaunchScreen.storyboard:22` | Launch screen bianco del template con LaunchImage 1×1 trasparente: flash bianco prima della UI dark |
| N134 | low | none | S | `ios/Runner/Info.plist:4` | Nessun PrivacyInfo.xcprivacy nei target Runner e KiteWatch: dichiarazioni dati raccolti/tracking assenti |
| N60 | low | none | S | `ios/Runner/Info.plist:27` | ITSAppUsesNonExemptEncryption assente: ogni build caricata chiede la dichiarazione export compliance a mano |
| N241 | low | quality | S | `ios/Runner/Info.plist:30` | Purpose string NSHealthShareUsageDescription (Runner + watch) e copy onboarding step 4 dichiarano lettura HR mai richiesta (WorkoutController read: []); la stringa non è mostrata dalla sheet HealthKit, resta incoerenza metadati/copy |
| N132 | low | quality | S | `ios/Runner/Info.plist:64` | Landscape abilitato su iPhone senza lock in Dart: schermate pensate solo portrait ruotano e si rompono |
| N47 | low | quality | L | `ios/Runner/Runner.entitlements:4` | Infrastruttura notifiche assente (nessun aps-environment, nessuna libreria, toggle onboarding 'Notifications' mai collegato a permesso di sistema): prerequisito per alert vento fase 3, NON per push social (esclusi dalla copy prodotto) |

### Dati, sync, auth (68)

| uid | sev | blocca | sforzo | dove | difetto |
|---|---|---|---|---|---|
| A8 | high | quality | S | `lib/data/community/feed_providers.dart:85` | Un errore di rete su blocked_users blocca il feed fino al riavvio: refresh() non recupera |
| A9 | high | quality | M | `lib/data/community/spot_repository.dart:158` | Errori transitori inghiottiti e messi in cache per sempre: mostrati come 'Spot non trovato' / 'nessun risultato' / '0 MEMBRI' |
| A11 | high | quality | M | `lib/data/community/weather_providers.dart:124` | Gli orari del forecast usano il fuso del telefono, non quello dello spot: ore e giorni sbagliati per ogni spot fuori dal fuso dell'utente |
| A10 | high | quality | M | `lib/data/community/weather_providers.dart:202` | Il meteo resta congelato per tutta la vita del processo: weatherProvider non è autoDispose e nessuno lo invalida |
| N140 | high | app_store | L | `lib/data/remote/auth_repository.dart:164` | Nessuna funzione 'Elimina account' (App Store Review 5.1.1(v)): l'unica API account è signOut() e non esiste Edge Function né percorso server per cancellare auth.users e i file traccia |
| A12 | high | quality | S | `lib/data/remote/supabase_providers.dart:88` | Pausa auth (401) irreversibile senza cambio di user id: il worker di sync resta spento per tutta la vita del processo |
| A13 | high | mvp_feature | M | `lib/data/session_dao.dart:20` | Nessun percorso di scrittura per spotId/spotName/notes/feeling fuori dal seed di debug: la classifica per spot è sempre vuota |
| N143 | high | field_test | S | `lib/data/sync/supabase_sync_api.dart:128` | Un refresh token fallito per assenza di rete (AuthRetryableFetchException) viene riclassificato come SyncAuthException: un semplice drain offline con access token scaduto mette in pausa il worker, pausa che per #12 non si sblocca più |
| A35 | medium | quality | S | `lib/data/community/feed_providers.dart:94` | Pull-to-refresh sostituisce il feed già caricato con spinner e, se fallisce, con un errore |
| A34 | medium | quality | M | `lib/data/community/feed_providers.dart:156` | Contatori like/commenti divergenti tra card del feed e post detail |
| A33 | medium | quality | S | `lib/data/community/feed_providers.dart:220` | Callback realtime invoca ref.invalidate su un WidgetRef già disposto (StateError non gestito) |
| N0 | medium | quality | M | `lib/data/community/feed_repository.dart:172` | Tutte le implementazioni reali Supabase*Api (feed, profile, spot, spot-group, leaderboard, weather) hanno zero test: le stringhe PostgREST non sono mai verificate |
| C0 | medium | mvp_feature | S | `lib/data/community/feed_repository.dart:186` | Il Feed community mostra anche le sessioni PRIVATE dell'utente: fetchFeedPage non filtra la visibilità e la RLS `sessions_select_own` restituisce ogni riga propria |
| A36 | medium | quality | M | `lib/data/community/leaderboard_providers.dart:247` | Leaderboard forzata su 'wing' per chi ha scelto 'Both', senza selettore sport né spot |
| N259 | medium | quality | S | `lib/data/community/leaderboard_providers.dart:256` | Leaderboard mai invalidata lato client: family non autoDispose senza refresh/timer, classifica resta quella del primo fetch per tutta la vita del processo nonostante la nota 'aggiornata ogni ora' |
| N238 | medium | quality | S | `lib/data/community/profile_repository.dart:291` | L'avatar pubblico conserva EXIF/GPS della foto originale: compressAvatarBytes clona l'exif e encodeJpg lo riscrive nel bucket `avatars` pubblico (requestFullMetadata:false da solo non basta su PHPicker) |
| A37 | medium | quality | S | `lib/data/community/profile_repository.dart:583` | Dopo follow/unfollow il contatore FOLLOWING del follower resta fermo |
| A38 | medium | quality | S | `lib/data/community/weather_providers.dart:122` | Parsing meteo null-unsafe: un singolo valore mancante annulla l'intero forecast (e resta congelato) |
| N49 | medium | mvp_feature | L | `lib/data/community/weather_providers.dart:202` | Alert vento (fase 3 approvata) assenti: onboarding promette 'Wind alerts for your spot' ma il toggle non è persistito, nessuna soglia utente, nessun job schedulato, nessun canale push |
| C3 | medium | app_store | S | `lib/data/mock/mock_data.dart:633` | Copy Paywall/Profilo in contraddizione con le decisioni di prodotto: «GPX export» elencato fra le feature GRATIS mentre spec §3/§9 lo pone nel premium; prezzo annuale 39 €/−35%/trial 14 gg invece dei 34,99 €/anno decisi |
| N262 | medium | quality | M | `lib/data/session_dao.dart:36` | Traccia GPS 1Hz salvata come JSON testuale a piena precisione (~1,3-1,5 MB/3h) senza gzip né downsampling; watchSessions rilegge tutti i blob a ogni emissione |
| A39 | medium | quality | S | `lib/data/session_dao.dart:49` | watchSessions() rilegge il blob trackJson di ogni sessione a ogni emissione, pur non essendo mai usato dai consumatori |
| A40 | medium | quality | S | `lib/data/session_providers.dart:149` | sessionDetailProvider è una family senza autoDispose: la traccia decodificata di ogni sessione aperta resta in memoria finché l'app vive |
| A41 | medium | quality | S | `lib/data/session_providers.dart:446` | thirtyDayStatsProvider congela DateTime.now() in un Provider non-autoDispose: la tile '30 DAYS' resta bloccata su una finestra temporale vecchia |
| N45 | medium | mvp_feature | L | `lib/data/session_repository.dart:12` | Condizioni meteo mai salvate per sessione: `sessions.conditions` resta null e il quad condizioni in Session Detail mostra "—" per sempre (Diario Must: condizioni) |
| A42 | medium | quality | M | `lib/data/session_repository.dart:13` | Ingest del payload watch (decode + motore metriche + encode) sincrono sull'isolate UI |
| A43 | medium | quality | S | `lib/data/sync/supabase_sync_api.dart:122` | Zero test su SupabaseSyncApi: l'euristica auth-vs-retry non è coperta |
| N141 | medium | mvp_feature | L | `lib/data/sync/sync_api.dart:21` | Manca 'pull own sessions': dopo reinstall o migrazione senza backup iOS lo storico locale resta vuoto anche se sessions/session_metrics/tracks esistono sul server (rinvio documentato da fase 2, mai implementato) |
| A44 | medium | quality | M | `lib/data/sync/sync_service.dart:233` | Outbox senza limite di tentativi né dead-letter: una pubblicazione che fallisce sempre resta 'In coda…' per sempre e l'errore non è leggibile da nessuna parte |
| N142 | medium | mvp_feature | M | `lib/data/sync/sync_service.dart:260` | Outbox e Sessions senza owner: _publish/_pushMeta usano l'utente loggato al drain, non chi ha pubblicato — con il signOut di fase 3 le sessioni in coda di A verrebbero caricate a nome di B |
| N191 | medium | quality | M | `lib/main.dart:19` | Nessun Sentry (spec §4.4), nessun handler globale di errori, zero logging e 17 `catch (_)` muti: errori non fatali invisibili in produzione |
| A46 | medium | quality | S | `lib/main.dart:23` | Build release senza --dart-define: backend spento in silenzio e copy fuorviante nel login sheet |
| N177 | medium | field_test | S | `lib/main.dart:34` | Il seed di debug (Lo Stagnone, PB 8.42 M, Punta San Teodoro) resta nel DB 'kite' condiviso con la release: un device passato da debug a build Ad Hoc mostra e può pubblicare 4 sessioni finte |
| N144 | medium | quality | S | `lib/main.dart:92` | Nessun retry a foreground: il backoff programma nextRetryAt ma nessun timer né listener di connettività richiama drainOnce — la coda riparte solo a start/resume/enqueue/sign-in |
| A47 | medium | mvp_feature | L | `lib/main.dart:105` | Nessuna localizzazione: UI mista inglese/italiano e riga 'Lingua' senza effetto |
| N278 | medium | quality | M | `lib/main.dart:105` | Nessuna gestione del text scaling di sistema: zero `MediaQuery.textScaler`, nessun clamp e nessun test; header di History/Leaderboard/Feed vanno in overflow a 2x |
| N209 | medium | none | L | `lib/platform/watch_sync.dart:16` | Build Android priva di qualsiasi sorgente sessioni (ingest solo via MethodChannel iOS): decisione di prodotto necessaria prima della fase Play Store, non blocca App Store |
| A88 | low | quality | S | `lib/data/community/feed_providers.dart:107` | Un loadMore in volo sovrascrive il risultato di un refresh concluso (refresh silenziosamente perso) |
| N260 | low | none | S | `lib/data/community/feed_providers.dart:138` | feedPost/postComments/miniProfile/profileCounts family senza autoDispose e mai invalidati al riaprire: post e mini-profili riaperti mostrano contatori/commenti stantii |
| N297 | low | none | S | `lib/data/community/feed_providers.dart:165` | toggleReaction/addFeedComment invalidano tramite WidgetRef dopo un await: se il rider esce dal post durante la richiesta, StateError (inghiottita per la reazione, non gestita per il commento) e cache del post non aggiornata |
| N121 | low | none | S | `lib/data/community/feed_providers.dart:200` | Con il nuovo trigger che recide le follow al blocco, il mini-profilo resta su 'FOLLOWING' e il tentativo di ri-follow viene rifiutato dalla RLS con un toast che invita a riprovare |
| N11 | low | none | S | `lib/data/community/feed_providers.dart:216` | subscribePostRealtime non è testabile: usa SupabaseClient direttamente e in ogni test è un no-op |
| N258 | low | none | M | `lib/data/community/feed_providers.dart:220` | Realtime del post: ogni evento su reactions/comments scarta il payload e riscarica post (2 richieste) + lista commenti intera senza debounce (3 richieste/evento/viewer loggato) |
| N257 | low | none | M | `lib/data/community/feed_repository.dart:214` | fetchComments senza limit/paginazione e lista non lazy: ogni evento realtime rifetcha tutti i commenti; oltre max_rows=1000 troncamento silenzioso |
| N23 | low | mvp_feature | M | `lib/data/community/feed_repository.dart:379` | Messaggi utente in italiano dentro le eccezioni del data layer (feed/profile/auth/sync) mostrati verbatim nei toast/inline: da sostituire con codici tipizzati prima della l10n (sotto-voce di audit #47) |
| N270 | low | none | M | `lib/data/community/feed_repository.dart:390` | avatar_url selezionato nel feed e in get_leaderboard ma mai parsato/renderizzato: cerchi vuoti in feed, post detail, commenti e classifica (commenti non lo selezionano affatto) |
| N21 | low | mvp_feature | M | `lib/data/community/feed_repository.dart:483` | Label relative ('2H AGO') e riding-time ('2H04') formattate nel data layer e congelate come String nel modello: prerequisito da rimuovere prima della l10n (sotto-voce di audit #47) |
| N310 | low | quality | S | `lib/data/community/profile_repository.dart:493` | myProfileProvider e profileCountsProvider inghiottono ogni errore e lo mettono in cache: dopo un errore transitorio il Profilo mostra 'Scegli uno username' e 0 follower fino a una mutazione o al riavvio |
| N264 | low | none | S | `lib/data/community/profile_repository.dart:527` | Round trip sequenziali dove potrebbero essere paralleli: mini profilo 4 richieste in serie, counts 2, leaderboard 2, gruppo spot 3 |
| N146 | low | quality | S | `lib/data/community/profile_repository.dart:629` | profileBootstrapProvider spinge le prefs locali di onboarding nel profilo di qualunque utente che faccia login sul device (raggiungibile solo dopo il signOut UI di fase 3) |
| N247 | low | quality | S | `lib/data/community/profile_repository.dart:641` | Nome e home spot inseriti da ospite in onboarding vengono pushati su `profiles` (leggibile da anon) al primo login senza avviso; home_spot_id oggi esposto solo via REST, non in UI |
| A89 | low | quality | S | `lib/data/community/spot_repository.dart:174` | spotSearchProvider: family non-autoDispose keyed sulla query — istanze mai liberate |
| N305 | low | quality | S | `lib/data/community/weather_providers.dart:104` | La cache in-memory del WeatherRepository congela 'Now' e il bucket 'oggi' calcolati al momento della fetch per tutti i 15 minuti del TTL |
| N265 | low | none | S | `lib/data/community/weather_providers.dart:107` | La stessa riga spots viene scaricata 2-3 volte per schermata: spotInfoRealProvider, WeatherRepository.coordinatesFor e leaderboardSpotNameProvider fanno tre fetchById identiche |
| A90 | low | quality | M | `lib/data/community/weather_providers.dart:124` | Le ore del forecast usano il fuso del dispositivo, non quello dello spot |
| N115 | low | none | S | `lib/data/db.dart:120` | onUpgrade avvolge alterTable in una transazione: il `PRAGMA foreign_keys = OFF` interno diventa no-op; la migrazione v1→v2 regge solo perché FK è OFF all'apertura (rischio latente, test interrupted passa solo con session_gear vuota) |
| N253 | low | mvp_feature | M | `lib/data/mock/mock_data.dart:537` | Fase 3: manca opt-in esplicito al Coach e disclosure invio dati a DeepSeek (Cina) richiesti da spec §7; la nota privacy mock non li menziona |
| N46 | low | none | M | `lib/data/remote/auth_repository.dart:137` | Google Sign-In assente (spec §4.3 "Apple + Google"): non blocca il lancio iOS, necessario prima della fase Android |
| A92 | low | none | S | `lib/data/remote/auth_repository.dart:142` | Sign in with Apple senza webAuthenticationOptions: su Android il login lancia sempre un'eccezione |
| N10 | low | quality | S | `lib/data/remote/auth_repository.dart:143` | Percorso di login riuscito non testabile: SignInWithApple.getAppleIDCredential è una chiamata statica senza seam, LoginSheet è testata solo sui dismiss |
| A91 | low | quality | S | `lib/data/remote/auth_repository.dart:145` | Scope fullName richiesto ad Apple e poi scartato (Apple restituisce il nome una sola volta) |
| N261 | low | quality | S | `lib/data/session_providers.dart:82` | sessionsStreamProvider decodifica metricsJson di TUTTE le sessioni sull'isolate UI a ogni emissione dello stream (ogni scrittura su sessions), ricreando N SessionListItem e facendo ricalcolare tutti i provider derivati |
| N149 | low | none | S | `lib/data/sync/supabase_sync_api.dart:22` | Upsert insert-or-ignore senza verifica dell'esito: una riga già esistente sotto un altro utente viene marcata 'synced' senza upload — in pratica raggiungibile solo con gli id fissi del dev seed in build debug |
| A93 | low | quality | S | `lib/data/sync/sync_service.dart:268` | gzip e jsonDecode dell'intera traccia eseguiti in modo sincrono sull'isolate UI durante il drain |
| N150 | low | none | M | `lib/data/sync/sync_service.dart:275` | Pubblicazione non atomica: la riga sessions (anche 'public') è visibile nel feed prima di session_metrics, e resta senza metriche per sempre se upsertMetrics fallisce in modo permanente |
| N114 | low | quality | S | `lib/data/sync/sync_service.dart:304` | Nessun cap client sull'altezza salto (baro) mentre il futuro CHECK max_jump_m<=40 la rifiuterà: publish resta 'In coda…' per sempre (velocità già specchiata da clean_track) |
| N267 | low | none | S | `lib/data/sync/sync_service.dart:352` | SyncService legge l'intera riga (trackJson ~1,3 MB) con sessionById anche per publishSession, updateMeta e _pushMeta che usano solo pochi campi di metadato |
| N147 | low | none | M | `lib/main.dart:24` | Sessione Supabase (access+refresh token) persistita in NSUserDefaults col default di supabase_flutter, non in Keychain |

### Motore metriche e dominio (20)

| uid | sev | blocca | sforzo | dove | difetto |
|---|---|---|---|---|---|
| N223 | high | mvp_feature | M | `lib/domain/session_metrics.dart:7` | VMG/angolo al vento (Must spec §3, promesso nella caption onboarding) non è una metrica: calcolata solo per il flag lowUpwindVmg, mai persistita né mostrata |
| N315 | high | field_test | M | `lib/metrics/jump_refiner.dart:28` | refineJumps sottostima sistematicamente l'altezza salto: baseline dal secondo di stacco (già in aria se stacco non a confine di secondo) e picco da quote di fine secondo che non campionano mai l'apice per airtime < 1 s |
| N222 | high | mvp_feature | M | `lib/metrics/maneuver_detector.dart:53` | Nessuna sorgente di vento reale: tack/gybe e VMG usano vento = asse+90° per convenzione fissa, invertita per ~metà degli orientamenti di spot; 'Gybes landed' conta le virate e la correzione manuale promessa non esiste |
| A14 | high | quality | S | `lib/metrics/maneuver_detector.dart:63` | detectManeuvers non ha gate di velocità: il rumore GPS da fermo genera manovre fantasma |
| N235 | high | mvp_feature | L | `lib/metrics/metrics_engine.dart:12` | Editing/crop della traccia post-sessione (Must spec §3, §8 'anti dati auto/spuri') assente: metriche calcolate una sola volta all'ingest e mai ricalcolabili su un intervallo |
| A45 | medium | quality | S | `lib/domain/weather_utils.dart:66` | La 'BEST WINDOW' ignora l'ora corrente e può indicare una finestra già passata |
| A48 | medium | quality | S | `lib/metrics/clean_track.dart:9` | cleanTrack accetta accuracyM == null, valore che il producer watch usa per "fix non valido" |
| A49 | medium | quality | S | `lib/metrics/clean_track.dart:15` | Il filtro mediano di cleanTrack salta primo e ultimo punto: uno spike agli estremi sopravvive |
| N225 | medium | quality | S | `lib/metrics/error_detector.dart:69` | lowUpwindVmg falso positivo strutturale: vento=asse+90 rende 'in cono' solo il rumore di heading (deviazioni 15-20° dal bordo, cos≤0.57) e con jitter GPS ≥ ±20° a 1 Hz il ratio scende a ~0.30 < 0.4 su bordi dritti senza bolina |
| A50 | medium | quality | S | `lib/metrics/foil_metrics.dart:47` | foil_metrics: una finestra IMU mancante azzera lo stato di pumping e scarta il tempo foil già contato come movimento |
| A51 | medium | quality | S | `lib/metrics/jump_refiner.dart:32` | refineJumps: con airtime < 500 ms la finestra di atterraggio può inglobare la finestra IMU dello stacco |
| N218 | medium | quality | S | `lib/metrics/jump_refiner.dart:32` | Finestra di atterraggio calcolata su tMs di inizio-secondo: quando l'atterraggio cade nella seconda metà del secondo la finestra con l'impatto viene esclusa e landingPeakG è quello post-atterraggio |
| N224 | medium | quality | M | `lib/metrics/maneuver_detector.dart:77` | Virate lente (≤10°/punto) producono manovre di durata zero e duplicate: una sola strambata larga conta due volte con entry/exit misurati dentro la virata |
| A52 | medium | quality | S | `lib/metrics/maneuver_detector.dart:91` | Manovra che si estende fino all'ultimo punto: finestra di uscita vuota, exitSpeedMs 0 e success sempre false |
| A54 | medium | quality | S | `lib/metrics/speed_stats.dart:48` | distanceM somma l'haversine anche da fermo e non valida la geometria dello spostamento |
| A53 | medium | quality | S | `lib/metrics/speed_stats.dart:49` | movingTimeS (e il dt di foil_metrics) accreditano l'intero gap temporale tra due punti |
| C4 | low | quality | S | `lib/domain/session_metrics.dart:30` | Blob metricsJson/trackJson senza lettura versionata: le colonne metricsVersion/trackVersion vengono solo scritte, `SessionMetrics.fromJson` fa cast incondizionati — la prima evoluzione delle metriche (VMG, condizioni) romperà lo storico locale all'aggiornamento |
| N226 | low | quality | S | `lib/metrics/error_detector.dart:46` | touchdownInTurn (concetto wing) è valutato anche per le sessioni kite: un calo baro di 0.5 m del polso in virata genera l'issue su sport sbagliato |
| N266 | low | none | M | `lib/metrics/error_detector.dart:58` | Motore metriche con passate ridondanti e scansioni O(M×N): headings ricalcolati 4 volte, speed stats 2 volte, filtri lineari su tutte le finestre IMU per ogni salto/manovra |
| N319 | low | quality | S | `lib/metrics/metrics_engine.dart:21` | Sessione wing senza finestre IMU: foil metrics a zero invece di assenti, e la media storica viene trascinata verso il basso |

### UI Flutter (129)

| uid | sev | blocca | sforzo | dove | difetto |
|---|---|---|---|---|---|
| N237 | critical | app_store | M | `lib/ui/screens/profile/profile_screen.dart:85` | Nessuna cancellazione account in-app: nessuna RPC/Edge Function, nessuna riga UI, violazione certa di App Store 5.1.1(v) e del diritto all'oblio GDPR |
| N221 | high | app_store | S | `lib/ui/foundation/widgets/tolerance_note.dart:22` | Copy tolleranza in app trascritto dal mockup e falso: '100 Hz' (il watch campiona a 50 Hz), '±0.2 m/±0.05 s/±0.3 kt' e 'Validated against WOO 3.0 over 240 jumps' senza alcuna calibrazione nel repo; ±0.2 anche hard-coded in 4 altre schermate |
| N175 | high | app_store | L | `lib/ui/screens/coach/coach_screen.dart:58` | Tab primaria Coach interamente mock (insight inventati, '14 SESSIONS', badge PRO, chat 'arrivo in fase 3'): fase 3 Coach non implementata, non pubblicabile (Guideline 2.1 + data honesty) |
| A15 | high | quality | S | `lib/ui/screens/feed/feed_screen.dart:148` | context.push('/history') dal Feed dirotta il branch Feed: la tab FEED resta bloccata sulla History |
| N320 | high | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:274` | Il composer dei commenti sta nel bottomNavigationBar dello Scaffold e finisce sotto la tastiera: l'utente scrive alla cieca |
| A16 | high | mvp_feature | L | `lib/ui/screens/gear/gear_screen.dart:340` | Il 'Diario' (quiver, note, sensazioni) è inutilizzabile: CTA senza handler e nessun editor |
| A17 | high | mvp_feature | M | `lib/ui/screens/onboarding/onboarding_flow.dart:80` | Home spot, sport e livello impostabili solo in onboarding, mai più modificabili |
| N128 | high | app_store | L | `lib/ui/screens/paywall/paywall_screen.dart:470` | Paywall mock (fase 3 non iniziata): CTA risponde 'Fase 2 — billing in arrivo', prezzi hardcoded da mock, nessun IAP/restore/link legali → rifiuto App Review 2.1 e 3.1.1/3.1.2 |
| N173 | high | app_store | S | `lib/ui/screens/profile/profile_screen.dart:85` | Footnote del Profilo afferma backup iCloud inesistente e versione 'v0.1.0 (1)' diversa dal build reale 1.0.0+3 (cancellazione account: vedi idx 237) |
| A18 | high | app_store | M | `lib/ui/screens/profile/profile_screen.dart:349` | Nessun logout raggiungibile: AuthRepository.signOut() non ha alcun call site in lib/ |
| A19 | high | app_store | S | `lib/ui/screens/profile/profile_screen.dart:962` | Profilo mostra a tutti un abbonamento Pro "ACTIVE" mock, senza banner ANTEPRIMA |
| N37 | high | mvp_feature | L | `lib/ui/screens/session/session_detail_screen.dart:223` | Editing/crop delle tracce e cancellazione sessione locale assenti (Must §3, §8 "anti dati auto/spuri") |
| A21 | high | quality | S | `lib/ui/screens/session/session_detail_screen.dart:1223` | Il bottom sheet "ALL N JUMPS" non scrolla: i salti oltre l'ottavo sono irraggiungibili |
| A23 | high | quality | S | `lib/ui/screens/session/session_detail_screen.dart:1473` | CTA "Pubblica sessione" preselezionato su Privata e selettore che sparisce al primo tap |
| A22 | high | quality | M | `lib/ui/screens/session/session_detail_screen.dart:1521` | Sessione pubblicata: visibilità non più modificabile e nessun modo di rimuoverla |
| A20 | high | quality | M | `lib/ui/screens/session/session_detail_screen.dart:1528` | `updateMeta` non ha alcun chiamante: la visibilita di una sessione pubblicata non e piu modificabile (impossibile tornare privati) |
| A24 | high | quality | S | `lib/ui/screens/spot/spot_screen.dart:51` | Tab meteo etichettate TODAY/TUE/WED su bucket relativi oggi/+1/+2 |
| N273 | medium | quality | S | `lib/ui/foundation/tokens.dart:157` | Palette light: `signal` #B87500 sotto 4.5:1 (CTA primario testo chiaro su ambra 3.43:1, label ambra 9px 3.4–3.8:1); badge C light 4.22:1; spec dichiara erroneamente 4.5 su bianco |
| N272 | medium | quality | M | `lib/ui/foundation/widgets/forecast_bars.dart:44` | Grafici (forecast oraria in primis, max height, arco replay, traccia, progress bar) senza semantica VoiceOver: i valori non sono mai esposti come testo |
| N276 | medium | quality | S | `lib/ui/foundation/widgets/kite_chips.dart:31` | KiteChip (filtri Feed/Leaderboard/Gear) ha tap target ~28px di altezza, sotto il minimo 48×48 della ui-spec |
| A55 | medium | quality | S | `lib/ui/foundation/widgets/login_sheet.dart:49` | Sheet dismissibile mentre il login e in volo: l'accesso riesce ma ensureSignedIn ritorna false e il chiamante scarta l'azione |
| N53 | medium | quality | M | `lib/ui/foundation/widgets/mini_profile_sheet.dart:100` | Nessuna ricerca rider né liste follower/following: si può seguire solo chi compare nel feed |
| A56 | medium | quality | M | `lib/ui/foundation/widgets/report_block_sheet.dart:134` | Il dialog di blocco promette uno sblocco 'dalle impostazioni' che non esiste |
| A60 | medium | mvp_feature | M | `lib/ui/screens/feed/feed_screen.dart:59` | I filtri SPOT/FOLLOWING del feed non filtrano nulla |
| A59 | medium | quality | S | `lib/ui/screens/feed/feed_screen.dart:67` | "Carica altri": fallimento senza feedback e con eccezione asincrona non gestita |
| A57 | medium | quality | S | `lib/ui/screens/feed/feed_screen.dart:143` | Feed mostra "Il feed è vuoto" quando una pagina intera è filtrata dai blocchi, nascondendo "Carica altri" |
| A58 | medium | quality | S | `lib/ui/screens/feed/feed_screen.dart:328` | Il feed disegna lo stesso tracciato decorativo su ogni post reale |
| N67 | medium | quality | M | `lib/ui/screens/feed/feed_screen.dart:374` | Avatar caricato dal profilo mai mostrato in feed, post detail, commenti e leaderboard (cerchi vuoti) |
| A62 | medium | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:109` | Invio commento: un errore di rete non mostra nulla e lascia un'eccezione async non gestita |
| A63 | medium | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:184` | Errore/loading dei commenti mascherato da "0 comments" |
| N66 | medium | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:334` | Post detail: header autore/spot e riga commento vanno in overflow orizzontale con nomi o spot lunghi |
| A61 | medium | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:414` | Ogni post detail è etichettato "Spot record · height" anche se isSpotRecord è sempre false |
| N179 | medium | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:460` | Post detail disegna per ogni post lo stesso arco di salto trascritto dal mockup, con tick POP/LAND e apice fissi, sotto il numerale reale |
| A64 | medium | quality | S | `lib/ui/screens/gear/gear_screen.dart:347` | "+ ADD GEAR" è un bottone primario finto: nessun onTap, e nessuna via per popolare il quiver in release |
| N50 | medium | mvp_feature | L | `lib/ui/screens/history/history_screen.dart:175` | Trend avanzati (premium fase 3) assenti: History offre solo grafico max height su 8 sessioni + 2 delta tile; benefit 'Deep trends' del paywall senza feature (ui-spec 4.1 vuole i trend dentro History, non una schermata separata) |
| A65 | medium | quality | M | `lib/ui/screens/history/history_screen.dart:231` | History costruisce eagerly tutte le righe sessione: hitch di centinaia di ms su archivi grandi |
| A67 | medium | quality | S | `lib/ui/screens/home/home_screen.dart:49` | Il nome inserito nell'onboarding non compare da nessuna parte: Home e Profile restano hardcoded su 'Rider' |
| N20 | medium | mvp_feature | M | `lib/ui/screens/home/home_screen.dart:212` | Nomi di mese e giorno hardcoded in inglese in 5 file, nessun DateFormat: l'utente IT legge 'TUESDAY 4 SEPTEMBER' |
| A66 | medium | quality | S | `lib/ui/screens/home/home_screen.dart:734` | La Home mostra "0:00 FOIL" per le sessioni kite, che non hanno affatto metriche foil |
| A68 | medium | quality | S | `lib/ui/screens/leaderboard/leaderboard_screen.dart:97` | Leaderboard: loading ed errore collassati su "classifica vuota" senza messaggio |
| N314 | medium | quality | S | `lib/ui/screens/leaderboard/leaderboard_screen.dart:500` | Leaderboard: righe senza unità e valori grezzi (metri/secondi con 2 decimali) per DISTANCE, AIRTIME, FOIL TIME; You card mostra unità ma non converte |
| A69 | medium | quality | S | `lib/ui/screens/onboarding/step3_home_spot.dart:144` | Onboarding step 3: la selezione precedente sopravvive al cambio di ricerca e 'SET AS HOME SPOT' salva uno spot invisibile |
| A70 | medium | quality | S | `lib/ui/screens/onboarding/step4_permissions.dart:70` | Lo step 4 dell'onboarding promette permessi che l'app iPhone non chiede mai |
| A74 | medium | quality | S | `lib/ui/screens/profile/profile_screen.dart:111` | Il Profile mostra l'UUID grezzo dello spot di casa, o inventa 'Lo Stagnone' quando non ne esiste uno |
| A72 | medium | quality | S | `lib/ui/screens/profile/profile_screen.dart:514` | Avatar: immagine scelta senza limiti e decodificata/ricompressa sull'isolate UI |
| A71 | medium | quality | S | `lib/ui/screens/profile/profile_screen.dart:585` | L'avatar nel foglio "Modifica profilo" non si aggiorna dopo un upload riuscito |
| A76 | medium | app_store | M | `lib/ui/screens/profile/profile_screen.dart:788` | Nessuna privacy policy, termini o consenso in tutta l'app |
| A75 | medium | quality | S | `lib/ui/screens/profile/profile_screen.dart:806` | Righe impostazioni inerti; 'Session privacy: FOLLOWERS' contraddice il default reale 'private' |
| A73 | medium | quality | M | `lib/ui/screens/profile/profile_screen.dart:823` | Righe settings con chevron ma senza azione, più valori dichiarati e mai configurabili |
| N240 | medium | mvp_feature | M | `lib/ui/screens/profile/profile_screen.dart:825` | Export GPX (fase 3, premium) non implementato: riga 'Export my data · GPX · CSV' inerte (riga = audit #73), nessun writer né share |
| N178 | medium | quality | S | `lib/ui/screens/session/jump_replay_screen.dart:456` | Jump Replay dichiara 'Altitude reconstructed from GPS + accelerometer fusion' ma disegna una parabola sintetica da altezza/airtime, ignorando il profilo barometrico reale |
| N88 | medium | quality | M | `lib/ui/screens/session/session_detail_screen.dart:277` | Session detail: quad WIND/GUST/DIR/AIR sempre '—' + nota 'Conditions logging arrives with forecast sync'; nessuna colonna conditions in Drift né percorso che popoli `sessions.conditions` (input coach fase 3, spec:124) |
| N65 | medium | mvp_feature | M | `lib/ui/screens/session/session_detail_screen.dart:283` | Nessun modo di eliminare una sessione locale (né da Session detail né da History) |
| N254 | medium | quality | S | `lib/ui/screens/session/session_detail_screen.dart:857` | Mappa traccia (Session detail + Home) ridipinta a ogni frame di scroll: CustomPaint senza RepaintBoundary dentro SingleChildScrollView, con proiezione O(N), nearest-jump O(J×N) e in FOIL un Paint per segmento |
| A77 | medium | quality | S | `lib/ui/screens/session/session_detail_screen.dart:1051` | La hero jump card va in overflow orizzontale con altezze a due cifre o con text scaling di sistema |
| N51 | medium | mvp_feature | L | `lib/ui/screens/spot/spot_screen.dart:184` | Spot intelligence (fase 3) non implementata: 'Today at this spot' codice morto (todaySessions mai popolato), nessuna RPC stat spot né best-time-to-go da storico |
| N274 | low | quality | S | `lib/ui/foundation/tokens.dart:129` | Dark mode: `textTertiary` usato dentro card (bgSurface) e sheet (bgRaised) scende a 4.32:1 e 3.61:1 |
| A94 | low | quality | S | `lib/ui/foundation/tokens.dart:153` | Contrasto insufficiente di textTertiary in light mode, sotto la soglia 4.5:1 della ui-spec |
| N292 | low | quality | S | `lib/ui/foundation/tokens.dart:159` | Bordi hairline (12–24% alpha) a 1.3–2.1:1: campi di input identificati solo dal bordo sotto il 3:1 di WCAG 1.4.11; fix light proposto (.32) insufficiente |
| N29 | low | quality | S | `lib/ui/foundation/typography.dart:111` | Label UI derivate da `enum.name` (7 punti) e liste const (leaderboard_providers.dart:43-47, app_shell.dart:51-55) non estraibili in ARB; `KiteText.uppercase` ok per IT/EN (sotto-caso audit #47) |
| N28 | low | quality | S | `lib/ui/foundation/widgets/back_chevron.dart:43` | Label Semantics/semanticLabel hardcoded in inglese (34 occorrenze in lib/ui, es. back_chevron.dart:43 'Back'): VoiceOver in italiano le legge in inglese — sotto-caso di audit #47 (nessuna localizzazione) |
| N284 | low | quality | S | `lib/ui/foundation/widgets/kite_chips.dart:160` | KiteChip, _Segment e OnboardingSelectableCard/Checkbox non espongono lo stato selected/checked a VoiceOver |
| N271 | low | quality | S | `lib/ui/foundation/widgets/kite_toggle.dart:35` | KiteToggle è un GestureDetector senza Semantics: i toggle permessi dell'onboarding sono invisibili a VoiceOver |
| A96 | low | quality | S | `lib/ui/foundation/widgets/login_sheet.dart:65` | Retry della login sheet dopo la chiusura: setState su State smontato, fallimento silenzioso e retry impossibile |
| A95 | low | quality | S | `lib/ui/foundation/widgets/login_sheet.dart:66` | Il retry "RIPROVA" rientra in _signInWithApple senza guard mounted: dopo la chiusura del sheet l'azione e un no-op silenzioso |
| N286 | low | quality | S | `lib/ui/foundation/widgets/step_indicator.dart:31` | Indicatore di step onboarding senza semantica e step 2–4 senza testo 'Step N of 4': il progresso è invisibile a VoiceOver |
| A97 | low | quality | S | `lib/ui/screens/coach/coach_chat_screen.dart:132` | Chat Coach: nessun auto-scroll dopo l'invio |
| N325 | low | none | S | `lib/ui/screens/feed/feed_screen.dart:64` | Dopo il login dal feed partono due fetch concorrenti della prima pagina |
| N256 | low | none | M | `lib/ui/screens/feed/feed_screen.dart:151` | Feed non lazy: Column in SingleChildScrollView con tutte le pagine accumulate senza cap e sparkline decorativa per card |
| A98 | low | quality | M | `lib/ui/screens/feed/feed_screen.dart:748` | La barra azioni delle card del feed non è interattiva e il glifo send-it deriva da isSpotRecord |
| N282 | low | quality | S | `lib/ui/screens/feed/feed_screen.dart:756` | Glifi Unicode usati come icone (▲ △ ◻ ⤴ ◂◂ ▸▸ ▶ ↑ + —) vengono letti letteralmente da VoiceOver |
| N81 | low | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:231` | Post detail: '▶ REPLAY THIS JUMP' è una CTA morta con toast obsoleto 'Il replay dei salti arriva con la community' (community già live) |
| N80 | low | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:362` | Post detail: menu '⋯' segnala/blocca offerto anche sui propri post e commenti (self-report accettato, self-block fallisce con toast generico) |
| N322 | low | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:657` | Il bottone SEND IT del post detail non mostra se l'utente ha già reagito: il secondo tap toglie la reazione senza preavviso |
| N293 | low | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:674` | Post detail: i chip '◻ N' e '⤴' sono disegnati come bottoni outline ma sono inerti |
| N79 | low | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:721` | Post detail: avatar/nome dei commentatori non tappabili (mini profilo solo per l'autore del post) |
| N277 | low | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:781` | Il bottone '⋯' delle righe commento è 40×40, sotto il minimo 48 |
| N82 | low | quality | S | `lib/ui/screens/feed/post_detail_screen.dart:892` | Post detail: bottone invio commento senza stato disabilitato/spinner durante l'invio |
| N311 | low | quality | S | `lib/ui/screens/gear/gear_screen.dart:176` | Gear mostra l'empty state 'No gear yet' e '0 ITEMS' mentre gli stream drift stanno ancora caricando |
| N187 | low | quality | S | `lib/ui/screens/gear/gear_screen.dart:929` | Footnote 'Insight · Anteprima' del Gear generalizza: 'Your best heights ALL come on X' da un solo PB e chiama 'under-used' l'item con meno sessioni anche se ne ha molte |
| N12 | low | quality | S | `lib/ui/screens/history/history_screen.dart:84` | Orologio non iniettabile in History/Home/Gear/thirtyDayStats: i widget test dipendono da DateTime.now(); monthsAgo (bug #99) è comunque coprivile con unit test puro |
| A99 | low | quality | S | `lib/ui/screens/history/history_screen.dart:309` | Il periodo SEASON di History sfora il mese quando il giorno corrente non esiste nel mese target |
| N287 | low | quality | S | `lib/ui/screens/history/history_screen.dart:451` | Nessun titolo marcato `header: true`: VoiceOver non può navigare per intestazioni |
| N288 | low | quality | S | `lib/ui/screens/history/history_screen.dart:778` | History: righe senza salti a opacità 0.55 portano le caption 8-9px a ~2.2:1 (dark) / ~2.0:1 (light), sotto il ≥4.5:1 e sotto i 9px minimi della ui-spec |
| N180 | low | quality | S | `lib/ui/screens/history/history_screen.dart:832` | Ogni riga di History mostra lo stesso SparkArc decorativo: parabola identica per un salto da 1 m e da 8 m |
| A100 | low | quality | S | `lib/ui/screens/home/home_screen.dart:145` | Home e History mostrano l'empty state "No sessions yet" mentre lo stream sessioni sta ancora caricando |
| N182 | low | quality | S | `lib/ui/screens/home/home_screen.dart:237` | Saluto Home "Wind's up, Rider" è statico: afferma che c'è vento anche con 3 kt o meteo non disponibile |
| N294 | low | quality | S | `lib/ui/screens/home/home_screen.dart:249` | Avatar della Home etichettato `Semantics(label: 'Profile')` ma non interattivo |
| N275 | low | quality | S | `lib/ui/screens/home/home_screen.dart:368` | Home hero: Row numerale/KT/caption senza Flexible va in overflow con Dynamic Type ≥ ~1.5x (con dato) o ~1.8x (caption 'Meteo non disponibile') |
| N71 | low | quality | S | `lib/ui/screens/home/home_screen.dart:401` | Home e Spot: stato di caricamento meteo collassato nella caption di errore 'Meteo non disponibile' |
| N312 | low | quality | S | `lib/ui/screens/home/home_screen.dart:503` | Il tile tratteggiato '+' (aggiungi spot) in Home è un'affordance morta senza handler, con commento obsoleto |
| N189 | low | quality | S | `lib/ui/screens/home/home_screen.dart:1067` | Ore in acqua arrotondate all'intero: sessioni reali sotto i 30 min diventano '0 H' in Home, Profilo e Gear |
| N77 | low | quality | S | `lib/ui/screens/leaderboard/leaderboard_screen.dart:145` | Leaderboard: utente loggato ma senza rank (page.you == null) non vede né card né messaggio |
| A102 | low | quality | S | `lib/ui/screens/leaderboard/leaderboard_screen.dart:195` | Leaderboard: il selettore di spot "CHANGE ›" è un'affordance finta |
| N78 | low | quality | S | `lib/ui/screens/leaderboard/leaderboard_screen.dart:433` | Leaderboard: righe non tappabili, nessun accesso al mini profilo/follow di un rider in classifica |
| N75 | low | quality | S | `lib/ui/screens/onboarding/onboarding_flow.dart:70` | Onboarding: nessun PopScope, il back di sistema (Android) allo step 2-4 chiude l'app invece di tornare allo step precedente |
| N243 | low | none | S | `lib/ui/screens/onboarding/onboarding_flow.dart:73` | Nessuna dichiarazione di età minima (né ToS/consenso, cfr. audit 76): minori possono usare la community senza che il titolare possa dimostrare alcuna verifica — decisione legale, non bug |
| N113 | low | quality | S | `lib/ui/screens/onboarding/onboarding_flow.dart:120` | Onboarding step 3: SKIP dopo aver toccato uno spot non scarta la selezione e lo spot viene comunque salvato come home spot |
| N74 | low | quality | S | `lib/ui/screens/onboarding/step2_level.dart:74` | Onboarding step 2 promette 'hide discouraging leaderboards' ma il livello non è mai letto da get_leaderboard/get_my_rank né dal client |
| N306 | low | none | S | `lib/ui/screens/onboarding/step3_home_spot.dart:97` | Onboarding step 3: durante la ricerca in corso mostra l'intestazione 'Results' vuota senza indicatore di caricamento (step3_home_spot.dart:97-131) |
| N214 | low | quality | S | `lib/ui/screens/onboarding/step4_permissions.dart:94` | Copy iOS/Watch-only non gatata per piattaforma (Apple Health, Location-always, Apple Watch) e sorgente sessione 'WATCH ULTRA' hardcoded in session detail — rilevante solo al lancio Android |
| N27 | low | quality | S | `lib/ui/screens/paywall/paywall_screen.dart:414` | Separatore decimale incoerente: 51 toStringAsFixed con '.' in 14 file, ma il prezzo forza la virgola ('8.42 M' e '4,99 €' nella stessa app), nessun NumberFormat |
| N84 | low | quality | S | `lib/ui/screens/profile/profile_screen.dart:295` | Profilo: icona ingranaggio accanto all'avatar è un bottone visivo senza onTap |
| N85 | low | quality | S | `lib/ui/screens/profile/profile_screen.dart:346` | Profilo loggato: subtitle obsoleto 'profilo completo in arrivo' mentre la sezione profilo reale è già sotto (tap/logout = audit #18) |
| N301 | low | quality | S | `lib/ui/screens/profile/profile_screen.dart:377` | Sezione identità reale: loading e fallimento fetch di myProfileProvider/profileCountsProvider (inghiottiti come null/0 nel provider) mostrati come 'Scegli uno username · 0 follower' e sheet Modifica con campi vuoti |
| N285 | low | quality | S | `lib/ui/screens/profile/profile_screen.dart:631` | Campi 'Nome' e 'Username' del foglio Modifica profilo sono TextField senza label né hint associati |
| N63 | low | none | S | `lib/ui/screens/profile/profile_screen.dart:788` | Supporto in-app (Should, non Must) assente: nessuna riga contatto/ticket nel Profilo |
| A103 | low | quality | M | `lib/ui/screens/profile/profile_screen.dart:812` | Lo stato 'Watch app · ULTRA 2' con pallino verde è hardcoded |
| N289 | low | quality | S | `lib/ui/screens/session/jump_replay_screen.dart:104` | Reduce Motion ignorato: entrance 1400ms, sweep PB 800ms, count-up del numerale e haptic partono sempre |
| N255 | low | quality | S | `lib/ui/screens/session/jump_replay_screen.dart:145` | Jump Replay: setState globale per tick di animazione con ricalcolo di previousBest/popSpeed e 6 TextPainter per paint — inefficienza senza evidenza di jank |
| A104 | low | quality | S | `lib/ui/screens/session/jump_replay_screen.dart:176` | Scrub e play vengono ignorati dall'arco per i primi 1400ms di Jump Replay |
| A105 | low | quality | M | `lib/ui/screens/session/jump_replay_screen.dart:205` | Il pulsante play di Jump Replay non mette mai in pausa e mostra una velocita diversa da quella in esecuzione |
| N279 | low | quality | S | `lib/ui/screens/session/jump_replay_screen.dart:367` | Jump replay: numerale a 90px senza FittedBox va a capo carattere per carattere (righe sovrapposte, height 0.82) con text scaling ≥ ~1.4x o altezze a due cifre |
| N70 | low | quality | S | `lib/ui/screens/session/jump_replay_screen.dart:508` | Jump replay: stati 'Session not found' / 'Jump not found' / 'Could not load' senza alcun pulsante Close (vicolo cieco) |
| A106 | low | quality | M | `lib/ui/screens/session/jump_replay_screen.dart:570` | Affordance morte: condivisione replay con handler vuoto, filtro storico, 'CHANGE' leaderboard, azioni Coach |
| N283 | low | quality | S | `lib/ui/screens/session/jump_replay_screen.dart:1217` | Scrub track dichiarato `slider: true` ma senza value/onIncrease/onDecrease: con VoiceOver non è regolabile e non comunica la posizione |
| N26 | low | quality | S | `lib/ui/screens/session/session_detail_screen.dart:357` | Orari sempre in formato 24h con ':' hardcoded (3 punti) senza rispetto del locale (en_US si aspetta 12h) |
| N181 | low | quality | S | `lib/ui/screens/session/session_detail_screen.dart:562` | Header di ogni sessione mostra 'WATCH ULTRA' hardcoded, anche per Series/SE o sessioni seed |
| N87 | low | quality | S | `lib/ui/screens/session/session_detail_screen.dart:701` | Session detail: toggle SPEED/FOIL sulla mappa mostrato anche per sessioni kite (nessuna metrica foil) |
| A107 | low | quality | S | `lib/ui/screens/session/session_detail_screen.dart:1368` | La conditions row non ha flex nè ellissi: la caption gear lunga va in overflow |
| N19 | low | quality | M | `lib/ui/screens/session/session_detail_screen.dart:1446` | Convenzione EN/IT codificata nei commenti e ~392 find.text su copy letterale nei test: il pass l10n (audit #47) romperà la suite |
| N89 | low | quality | S | `lib/ui/screens/session/session_detail_screen.dart:1497` | Session detail: `_publish` senza catch, un'eccezione di `publishSession` diventa errore async non gestito senza feedback |
| N3 | low | quality | M | `lib/ui/screens/session/session_detail_screen.dart:1506` | Il flusso UI 'Pubblica sessione' (selettore visibilità → SyncService.publishSession → stato In coda/Pubblicata) non ha alcun widget test |
| N183 | low | quality | S | `lib/ui/screens/spot/spot_screen.dart:336` | 'NOW · 22 KT' su Spot/Home è l'ora di previsione Open-Meteo, presentata come vento live/osservato |
| N22 | low | quality | S | `lib/ui/screens/spot/spot_screen.dart:573` | Plurali concatenati senza singolare ('1 MEMBRI', '1 SESSIONS', '1 comments', '1 ITEMS', '1 JUMPS') in 6 schermate; nessun l10n/ICU |
| N281 | low | quality | S | `lib/ui/shell/app_shell.dart:101` | `Semantics(label:)` senza `excludeSemantics`: VoiceOver annuncia label + testo figlio concatenati ('Home HOME', 'SPEED SPEED', 'Step back ◂◂', 'Units Units METRES · KNOTS ›') |
| N280 | low | quality | S | `lib/ui/shell/app_shell.dart:125` | Testo 7.5–8.5px in ~24 punti (esclusa tab bar, 8px da spec) contro 'never below 9px' della ui-spec; TextPainter ignorano textScaler |
| N16 | low | quality | S | `lib/ui/shell/router.dart:127` | Route pushate reali (router.dart:127-168), redirect onboarding→home (:73) e deep link malformato senza test tramite routerProvider |
| A108 | low | quality | S | `lib/ui/shell/router.dart:136` | Route /session/:id/replay/:jumpIndex: int.parse non protetto; l'error screen di default non riporta alla home |

### Backend Supabase e tooling (47)

| uid | sev | blocca | sforzo | dove | difetto |
|---|---|---|---|---|---|
| N93 | critical | app_store | M | `supabase/migrations/20260804113544_core.sql:4` | Nessuna cancellazione account (App Store 5.1.1(v)): nessuna RPC/Edge Function di delete, nessuna revoca token Apple, storage objects orfani |
| N130 | high | field_test | S | `supabase/config.toml:322` | Provider Apple da abilitare sul dashboard Supabase live (prerequisito documentato, non eseguito): Sign in with Apple non funzionante finché non attivato — config.toml è solo locale e non incide sul live |
| N40 | high | mvp_feature | L | `supabase/functions/weather/index.ts:1` | Edge Function `coach` (proxy DeepSeek) e tabella `coach_insights` assenti: Fase 3 Coach senza backend, quota e cache (spec §4 r.91, §5 r.113, §7 r.122-126) |
| A25 | high | quality | S | `supabase/migrations/20260804113544_core.sql:127` | session_metrics senza alcun CHECK: leaderboard manipolabile e NaN che azzera la classifica per tutti |
| A27 | high | quality | S | `supabase/migrations/20260804114313_social.sql:34` | spot_groups senza unique(spot_id): un secondo gruppo rompe per sempre la sezione gruppo dello spot |
| A26 | high | quality | S | `supabase/migrations/20260804114313_social.sql:74` | Il blocco non tocca le follow: chi viene bloccato continua a leggere le sessioni 'followers' |
| N111 | high | app_store | S | `supabase/migrations/20260828090000_integrity_hardening.sql:1` | Migration integrity_hardening mai pushata al DB live: audit 25/26 restano aperti in produzione, nessun passo di push/bonifica/VALIDATE documentato |
| A78 | medium | quality | M | `supabase/functions/weather/index.ts:27` | Edge function meteo senza rate limit né TTL sulla cache: coordinate arbitrarie bruciano la quota Open-Meteo |
| A80 | medium | quality | S | `supabase/functions/weather/index.ts:72` | Nessun timeout sulla fetch verso Open-Meteo né sull'invoke lato client |
| A79 | medium | quality | S | `supabase/functions/weather/index.ts:76` | Su errore upstream la function scarta il payload in cache che ha già in mano e risponde 502 |
| A81 | medium | quality | S | `supabase/functions/weather/lib.ts:109` | mapOpenMeteoResponse non valida i valori: un null upstream produce un payload che fa crashare il parsing client e resta in cache 30 minuti |
| N96 | medium | quality | S | `supabase/migrations/20260804113544_core.sql:44` | `sessions` senza CHECK su `started_at` (futuro) e senza limite superiore su `duration_s`: una sessione datata 2099 resta in cima al feed e in classifica settimanale per sempre |
| N1 | medium | quality | M | `supabase/migrations/20260804113544_core.sql:102` | Nessun test automatico su RLS/policy/RPC SQL (pgTAP) e nessuna verifica che le migration si applichino da zero |
| N239 | medium | quality | M | `supabase/migrations/20260804113544_core.sql:109` | `profiles` leggibile da anon senza restrizione di colonne: home_spot_id, level e sports di ogni utente esportabili in massa con la sola anon key |
| N98 | medium | quality | S | `supabase/migrations/20260804113544_core.sql:138` | Bucket `avatars` (pubblico) e `tracks` senza `file_size_limit` né `allowed_mime_types`: upload di file arbitrari serviti dal dominio del progetto e quota 1GB esauribile da un solo client |
| A82 | medium | app_store | S | `supabase/migrations/20260804114313_social.sql:32` | spot_groups.created_by senza ON DELETE: la cancellazione dell'account fallisce con violazione FK |
| A84 | medium | quality | S | `supabase/migrations/20260804114313_social.sql:67` | contains_banned_word fa match su sottostringa: username e commenti legittimi rifiutati |
| A83 | medium | quality | S | `supabase/migrations/20260804114313_social.sql:88` | Il guest vede sempre 0 follower: follows_select e' concessa solo a authenticated |
| N100 | medium | field_test | S | `supabase/migrations/20260828090000_integrity_hardening.sql:60` | Solo `max_jump_m` (CHECK ≤ 40) non ha cap client: un glitch baro rende la sessione impubblicabile per sempre perché `_guarded` non tratta 23514 come errore permanente |
| N195 | medium | none | S | `tool/db.sh:30` | Nessun backup del DB né dello storage: sul free tier Supabase non esistono backup automatici |
| N6 | low | quality | S | `supabase/functions/weather/index.ts:25` | L'orchestrazione della Edge Function weather (cache hit/miss, 502, upsert best-effort) non è testabile né testata: handler inline in Deno.serve |
| N105 | low | none | S | `supabase/functions/weather/index.ts:25` | Edge Function `weather` senza gestione OPTIONS/CORS e senza controllo del metodo: un preflight riceve 400 |
| N251 | low | none | S | `supabase/functions/weather/index.ts:63` | Edge Function weather inoltra a Open-Meteo lat/lon grezzi anziché arrotondati a 0.05° come la cache key (oggi solo coordinate spot pubbliche: rischio privacy solo per usi futuri con GPS utente) |
| N207 | low | none | S | `supabase/functions/weather/index.ts:73` | Edge function weather: i fallimenti upstream rispondono 502 senza alcun log e la function non è dichiarata in config.toml |
| A109 | low | quality | M | `supabase/functions/weather/lib.ts:98` | Conversione ora locale → UTC con offset scalare: sbagliata di un'ora dopo un cambio di ora legale nella finestra a 3 giorni |
| N97 | low | quality | S | `supabase/migrations/20260804113544_core.sql:7` | `profiles.avatar_url` e `sports` senza CHECK di dominio: l'utente può puntare l'avatar a un URL esterno arbitrario caricato via Image.network da tutti i client (anche anon via get_leaderboard) |
| N103 | low | none | S | `supabase/migrations/20260804113544_core.sql:43` | `sessions.spot_id` e `profiles.home_spot_id` referenziano `spots` senza `ON DELETE`: rimuovere uno spot duplicato/errato fallisce con violazione FK |
| N108 | low | none | M | `supabase/migrations/20260804113544_core.sql:49` | `sessions.conditions jsonb` non è mai scritta né arricchita: colonna morta, le 'condizioni' della sessione (spec §5) non esistono lato server |
| A111 | low | none | S | `supabase/migrations/20260804113544_core.sql:53` | Paginazione del feed senza indice sull'ORDER BY: sort completo a ogni pagina |
| A112 | low | none | S | `supabase/migrations/20260804113544_core.sql:66` | jsonb senza limite di dimensione su session_metrics.metrics e sessions.conditions |
| N148 | low | none | S | `supabase/migrations/20260804113544_core.sql:97` | LWW di update_session_meta cieco al clock del client e senza esito: un client_updated_at futuro (orologio sbagliato) blocca per sempre le modifiche successive mentre il client marca l'entry come riuscita |
| N252 | low | none | S | `supabase/migrations/20260804113544_core.sql:139` | Bucket `avatars` senza policy DELETE: l'utente può solo sovrascrivere la foto, mai rimuoverla; l'URL pubblico resta valido per sempre |
| N44 | low | quality | M | `supabase/migrations/20260804113544_core.sql:144` | Bucket `tracks` leggibile solo dal proprietario: nessuna policy permette a terzi di scaricare la traccia di una sessione pubblica (prerequisito per lo strip traccia opzionale del feed) |
| A110 | low | none | S | `supabase/migrations/20260804113544_core.sql:149` | nearby_spots ignora il parametro p_radius_m (funzione oggi non usata dall'app) |
| N52 | low | none | M | `supabase/migrations/20260804114313_social.sql:27` | Gruppi spot limitati a join/leave + contatore per scelta del piano T12: avatar membri (ui-spec 7.1) e feed di gruppo rinviati a fase 3 ma fuori dal perimetro fase 3 approvato |
| A113 | low | quality | S | `supabase/migrations/20260804114313_social.sql:44` | reports senza vincolo di unicita' ne' indice: duplicati e coda di moderazione non interrogabile |
| N248 | low | none | S | `supabase/migrations/20260804114313_social.sql:44` | `reports` senza retention né accesso per il reporter: segnalazioni (dati su terzi + reporter_id) conservate a tempo indefinito e non consultabili/ritirabili dall'utente |
| N30 | low | none | S | `supabase/migrations/20260804114313_social.sql:64` | banned_words solo EN: 'amministratore', 'staff', 'ufficiale' passano come username; 'moderatore'/'supporto' oggi bloccati solo grazie al match a sottostringa (#84) |
| N249 | low | none | S | `supabase/migrations/20260804114313_social.sql:88` | `follows_select using (true)`: l'intero grafo sociale (chi segue chi) è leggibile da qualsiasi utente autenticato, non solo i contatori |
| N329 | low | none | S | `supabase/migrations/20260804115519_leaderboard.sql:34` | Leaderboard matview espone fino a 60 minuti metriche di sessioni tornate private o cancellate |
| N330 | low | none | S | `supabase/migrations/20260804115519_leaderboard.sql:122` | get_leaderboard/get_my_rank ignorano blocked_users: bloccante e bloccato restano reciprocamente visibili in Classifica (riga non interattiva) |
| N104 | low | none | S | `supabase/migrations/20260804124329_weather_cache.sql:5` | `weather_cache` senza purge: nessun job pg_cron elimina righe scadute (TTL 30 min solo logico), la tabella cresce per ogni cella 0.05° mai richiesta |
| N109 | low | none | S | `supabase/migrations/20260804172633_realtime.sql:4` | Realtime: DELETE su `comments` filtrate per `session_id` mai consegnate (PK `id` + replica identity default) — post aperto non si aggiorna a moderazione/cancellazione commento; la nota in migration è errata |
| N122 | low | none | S | `supabase/migrations/20260828090000_integrity_hardening.sql:24` | Metà migration idempotente (drop … if exists) e metà no (8 ADD CONSTRAINT senza guardia): una ri-esecuzione manuale fallisce al primo ALTER |
| N102 | low | none | S | `supabase/migrations/20260828090000_integrity_hardening.sql:85` | integrity_hardening è l'unica migration funzionale senza smoke SQL in `tool/sql/`: trigger sever-follows, nuova `follows_own` e `sessions_followers_select` non hanno verifica eseguibile |
| N117 | low | none | S | `tool/add_watch_target.rb:21` | tool/add_watch_target.rb non allineato al pbxproj attuale: manca NSMotionUsageDescription, DEVELOPMENT_TEAM, Assets.xcassets e non include i .swift nelle sottocartelle Sensors/Views/Transfer |
| N110 | low | none | S | `tool/db.sh:25` | `tool/db.sh` mette la password del DB nell'URL (visibile in `ps`/history) ed esegue `source .env` come shell |

### Android (6)

| uid | sev | blocca | sforzo | dove | difetto |
|---|---|---|---|---|---|
| N212 | high | app_store | S | `android/app/src/main/AndroidManifest.xml:6` | Icona app = template Flutter su iOS, Watch e Android (nessuna adaptive icon né splash Android 12+): blocca prep App Store |
| A28 | medium | none | M | `android/app/build.gradle.kts:37` | Android release firmato con le chiavi di debug (TODO del template mai risolto) |
| A86 | low | none | M | `android/app/build.gradle.kts:37` | Build di release Android firmata con la debug keystore (template Flutter mai sostituito) |
| N215 | low | quality | S | `android/app/src/main/AndroidManifest.xml:3` | Auto Backup Android non configurato: refresh token Supabase (in DataStore prefs) e intero DB Drift finiscono nel backup Google Drive, con quota 25 MB che può bloccare i backup |
| N213 | low | quality | S | `android/app/src/main/AndroidManifest.xml:4` | Nome app Android 'kite' minuscolo (iOS mostra 'Kite') |
| N216 | low | quality | S | `android/app/src/main/AndroidManifest.xml:7` | Nessun lock portrait: iPhone (Info.plist landscape) e Android ruotano in landscape con UI disegnata solo portrait |

### Build, release, docs, test (25)

| uid | sev | blocca | sforzo | dove | difetto |
|---|---|---|---|---|---|
| N94 | high | mvp_feature | L | `docs/superpowers/specs/2026-08-03-kite-app-design.md:91` | Edge Function `coach` (proxy DeepSeek) e tabella `coach_insights` assenti: il Coach premium non ha alcun backend |
| N95 | high | mvp_feature | L | `docs/superpowers/specs/2026-08-03-kite-app-design.md:139` | Premium senza backend: nessuna tabella entitlement, nessuna Edge Function di verifica JWS StoreKit 2, nessun client IAP (pubspec senza in_app_purchase) |
| C2 | high | app_store | S | `docs/superpowers/specs/2026-08-03-kite-app-design.md:163` | Nessun URL pubblico di Privacy Policy e Support: campi obbligatori in App Store Connect (e requisito HealthKit dichiarato dalla spec §12) — nessuna pagina, dominio o riferimento in tutto il repo |
| N192 | medium | quality | M | `.env.example:6` | Credenziali service_role/DB esposte fuori repo (chat 2026-08-04) senza rotazione documentata; tool/db.sh:25-35 passa la password DB in argv e :19 esegue .env via source |
| N196 | medium | quality | S | `.github/workflows/supabase-keepalive.yml:8` | Keep-alive Supabase solo su GitHub schedule in repo pubblico: disabilitato automaticamente dopo 60gg senza push (ultimo push 2026-08-04 -> scadenza ~2026-10-03) e curl -f senza alert su errore |
| N136 | medium | app_store | M | `DEPLOY.md:1` | Manca tutto il materiale di submission App Store: solo export Ad Hoc (nessun ExportOptions app-store-connect), niente review notes/demo video per il tracking che esiste solo via Apple Watch |
| N233 | medium | quality | L | `test/fixtures/synth.dart:10` | Nessun golden dataset reale né fixture condivise Dart/Swift (spec §6:120, §10:144): synth.dart copre solo 1 Hz allineato al secondo, heading 90/270, virate 22.5°/s |
| N2 | medium | quality | M | `test/ui/feed_test.dart:119` | Nessun test dei percorsi di errore di rete del feed: le fake non lanciano mai su fetchFeedPage/fetchBlockedUserIds, refresh e loadMore falliti non sono coperti |
| N7 | medium | quality | M | `test/ui/home_test.dart:62` | Zero golden test e widget test quasi tutti a 800×600 senza text scaling: overflow e layout su iPhone reale invisibili |
| A85 | low | quality | S | `.github/workflows/supabase-keepalive.yml:1` | Nessuna CI esegue test o analyze: l'unico workflow e' il keep-alive Supabase |
| N206 | low | none | S | `DEPLOY.md:14` | Repo pubblico: DEPLOY.md:13/:89 e scripts/deploy_adhoc.sh:26 esporranno al commit l'URL dell'IPA Store self-hosted e del suo pannello admin |
| N17 | low | quality | M | `analysis_options.yaml:18` | Analyzer con soli lint di default (nessun strict-casts, unawaited_futures/discarded_futures) e nessun gate CI di analyze: Future scartati e cast su JSON remoto passano statisticamente |
| N203 | low | none | S | `pubspec.lock:1` | Dipendenze patch/minor indietro (supabase_flutter 2.16.0->2.17.2 con gotrue/realtime/storage/postgrest, drift, image, go_router 17.5.0), build_daemon 4.1.3 ritirato nel lock, nessun dependabot.yml |
| N202 | low | none | S | `pubspec.yaml:21` | Flutter SDK non pinnato in pubspec/.fvmrc: solo lower bound implicito (>=3.41.0) via pubspec.lock, nessun upper bound né check nel deploy |
| N205 | low | none | S | `scripts/deploy_adhoc.sh:87` | Preflight non controlla ExpirationDate dei profili Ad Hoc: profilo scaduto scoperto solo all'export dopo l'archive |
| N123 | low | none | S | `scripts/deploy_adhoc.sh:97` | Preflight non verifica che l'UDID del watch sia nei profili Ad Hoc: il caso documentato 'watch app assente sul quadrante senza errori' passa verde |
| N204 | low | none | S | `scripts/deploy_adhoc.sh:123` | Deploy con --no-upload produce una IPA con build N+1 senza bumpare pubspec: due IPA diverse con lo stesso CFBundleVersion |
| N119 | low | none | S | `scripts/deploy_adhoc.sh:200` | Login IPA Store: credenziali interpolate nel JSON via heredoc non quotato senza escape (`"`, `\`, `$` rompono il body) |
| N120 | low | none | S | `scripts/deploy_adhoc.sh:225` | Commit 'bump' non path-limited e con `\|\| true`: file già in stage finiscono nel commit e un commit fallito passa come riuscito |
| N116 | low | none | S | `test/data/migration_v2_interrupted_test.dart:115` | Test migrazione interrotta: simula stato reso impossibile dalla transazione e non copre la finestra residua reale (sync_outbox già esistente + user_version=1); commento test da aggiornare |
| N8 | low | quality | M | `test/data/migration_v2_test.dart:8` | Migrazioni Drift senza snapshot drift_dev/SchemaVerifier: DDL v1 duplicato a mano in due test, nessun confronto fresh-create vs migrato (rischio al bump v3) |
| N18 | low | quality | S | `test/data/supabase_env_test.dart:5` | Il bootstrap con backend configurato (Supabase.initialize → supabaseClientProvider) non ha alcun test e la suite assume sempre env vuoto |
| N14 | low | quality | S | `test/data/sync_service_test.dart:49` | FakeSyncApi non fedele al contratto: upsert sovrascrive invece di insert-or-ignore e replaceSessionGear è atomico; nessun test copre un fallimento all'ultimo step (replaceSessionGear) |
| N13 | low | quality | S | `test/data/sync_service_test.dart:90` | Assert debole: il payload gzip caricato su Storage non viene mai decodificato né verificato nei test del sync |
| N295 | low | quality | M | `test/ui/home_test.dart:1` | Nessun test di accessibilità: zero `meetsGuideline` (tap target/contrasto/label), zero pump con textScaler o MediaQuery |

## Dettaglio (evidenza, scenario, fix)

### Watch e nativo iOS

#### A5 · high · `ios/KiteWatch/Sensors/LocationProvider.swift:45`

**Fix GPS in cache anteriore allo start schiacciato a tMs=0 invece di essere scartato**

- Evidenza: ios/KiteWatch/Sensors/LocationProvider.swift:45 invariata: `let tMs = max(0, Int(loc.timestamp.timeIntervalSince(startDate) * 1000))` clampa a 0 il fix in cache anteriore a startDate (riga 29) invece di scartarlo; nessun filtro sull'età del fix. lib/metrics/clean_track.dart:7-12 filtra solo accuracyM/speedMs, nessuna plausibilità geometrica; lib/metrics/speed_stats.dart:48 somma haversineM(prev,p) incondizionatamente → distanceM inflazionata del tragitto casa→spot. LocationProvider.swift non è nel diff del working tree.
- Scenario: Il rider apre l'app watch a casa, poi guida 20 km fino allo spot e avvia la sessione. Il primo fix consegnato è quello in cache di casa (timestamp anteriore → clamped a tMs 0, speed 0, accuracy tipicamente buona). Al secondo punto `distance += haversineM(casa, spot)` ≈ 20.000 m: la tile DISTANCE della sessione e la metrica `distance_m` spedita alla leaderboard remota sono falsate di 20 km.
- Fix: In LocationProvider.locationManager(_:didUpdateLocations:) sostituire il clamp con `let dt = loc.timestamp.timeIntervalSince(startDate); guard dt >= 0 else { return }` e scartare anche fix più vecchi di ~5 s (`Date().timeIntervalSince(loc.timestamp) > 5`). In difesa, in cleanTrack (clean_track.dart:7-12) scartare il punto i se haversineM(prev,p)/((p.tMs-prev.tMs)/1000) > kMaxPlausibleSpeedMs. Aggiungere un test Dart in test/metrics con un primo punto a 20 km dal resto della traccia.

#### A6 · high · `ios/KiteWatch/Sensors/WorkoutController.swift:103`

**workoutSession(_:didFailWithError:) vuoto: la sessione muore in silenzio e l'app resta su recording**

- Evidenza: ios/KiteWatch/Sensors/WorkoutController.swift:103-106: `workoutSession(_:didFailWithError:)` ha ancora solo il commento "errore ignorato deliberatamente per ora", nemmeno un workoutLog.error (a differenza di beginCollection/endCollection/finishWorkout, righe 66-72, 84-99). WorkoutControlling (KiteWatchCore/SessionRecorder.swift:38-41) espone solo begin/end; AppModel.swift:156-186 porta `state` fuori da .recording solo su stop() esplicito. Il catch di beginSession (AppModel.swift:143-152) è a sua volta muto ("nessun canale di errore verso l'utente"). File non toccati nel working tree.
- Scenario: HealthKit termina la sessione a metà (autorizzazione revocata, risorse esaurite, terminazione di sistema). `state` resta `.recording`, `InSessionView` continua a mostrare i tick a polso alzato, ma senza workout session attiva il GPS smette di produrre fix a display spento. Al tap su Stop il payload contiene solo la prima parte della sessione, e viene pubblicato come se fosse completa. Nessun segnale all'utente.
- Fix: Aggiungere `var onFailure: ((Error) -> Void)?` a WorkoutController (o al protocollo WorkoutControlling) e in didFailWithError loggare con workoutLog.error e invocare il callback. In AppModel osservarlo: chiamare stop() (chiude il payload con quanto raccolto, enqueue, `.summary`) e memorizzare un `lastError` mostrato in SummaryView/StartView ("Sessione interrotta da Salute"). Riusare lo stesso canale per il catch di beginSession, oggi silenzioso.

#### N36 · high · `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:163`

**Auto-stop intelligente con conferma al polso assente (Must §3, §8): la registrazione continua all'infinito**

- Evidenza: SessionRecorder.handle(_ LocationSample) (SessionRecorder.swift:163-184) e handle(_ MotionSample) (186-203) non hanno alcun rilevamento di inattività/timeout; l'unico stop è il bottone in InSessionView.swift:35-44 (`model.stop()` immediato, senza conferma). AppModel.stop() (AppModel.swift:156) è chiamato solo da lì.
- Scenario: Rider esce dall'acqua e dimentica lo Stop → GPS+IMU 50Hz restano attivi per ore (batteria a zero), durata e distanza della sessione falsate, esattamente il bug WOO "registrazione infinita" citato come anti-requisito.
- Fix: In SessionRecorder un IdleDetector (speed < soglia moving per N minuti o nessun fix GPS per M minuti) che emette `onIdle`; AppModel mostra prompt con haptic e countdown ("Sessione finita?") e, senza risposta, chiama stop(); Stop manuale con conferma (tap lungo o secondo tap) per evitare stop accidentali con mani bagnate.

#### N33 · high · `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png:1`

**Icona app iOS, watchOS e Android è ancora il placeholder Flutter: blocca la submission App Store (2.3.8)**

- Evidenza: md5 di ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png = c785f8932297af4acd5f5ccb7630f01c, identico al template Flutter (packages/flutter_tools/templates/.../Icon-App-1024x1024@1x.png). Stesso md5 per ios/KiteWatch/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png (10932 byte, aggiunto il 29/08). android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png md5 57838d52c318faff743130c3fcfae0c6 = template Flutter.
- Scenario: Upload su App Store Connect → review 2.3.8/2.1 (placeholder artwork) → rifiuto; su TestFlight l'app appare con l'icona Flutter generica.
- Fix: Produrre l'icona definitiva 1024×1024 (kite mark della ui-spec §04) e generare l'appiconset iOS + watchOS (AppIcon-1024.png) + mipmap Android (flutter_launcher_icons o script); verificare md5 diverso dal template in CI.

#### A29 · medium · `ios/KiteWatch/AppModel.swift:74`

**La sweep di recovery post-crash puo' cancellare lo store della sessione live e far vincere un payload troncato**

- Evidenza: ios/KiteWatch/AppModel.swift:73-76: `Task.detached(priority: .utility) { Self.recoverCrashedSessions(outbox:) }` in init; recoverCrashedSessions (220-247) enumera Documents (223-224) e processa ogni `session-*.jsonl` (226) senza escludere lo store creato da beginSession (114, `newStoreFileURL` 196-200, stessa directory Documents); enqueue (245) + `CrashSafeStore(fileURL: url).clear()` (246) su un file che il recorder vivo sta scrivendo (CrashSafeStore.flush 41-54 ricrea il file col solo buffer, `.started` perso). Lato Dart lib/data/session_dao.dart:38 usa ancora InsertMode.insertOrIgnore (first-write-wins). Nessuna modifica nel working tree.
- Scenario: Cold launch con il task di sweep starvato; l'utente tocca Start ed entro 5 s il recorder flusha `.started` + primi campioni su session-<UUID>.jsonl. La sweep, partendo tardi, enumera anche quel file, ne assembla un payload di ~5 s con lo stesso summary.id della sessione viva, lo mette in outbox (che lo trasferisce subito all'iPhone) e cancella il file. Due ore dopo lo Stop: il payload completo ha lo stesso id e `insertOrIgnore` lo scarta. Nello storico resta una sessione da 00:05 con 0.00 km, e la sessione reale e' persa anche dalla rete di sicurezza crash-safe (nessun `.started` nel file ricreato).
- Fix: Rendere sweep e sessione viva mutuamente esclusive: creare lo store corrente con estensione `.active` (newStoreFileURL) e rinominarlo `.jsonl` solo in stop() se enqueue fallisce (o in un crash, dove resta `.active` e la sweep lo accetta con prefisso diverso solo se non c'è recorder vivo); oppure bloccare `start` finché la sweep non ha finito (flag `isRecovering` accanto a `isStarting`, AppModel.swift:88). In ogni caso mai `clear()` su un file di un CrashSafeStore vivo.

#### N156 · medium · `ios/KiteWatch/AppModel.swift:90`

**Prompt Posizione non atteso e diniego Posizione/HealthKit mai gestito: sessione avviata e Water Lock inserito anche senza permessi**

- Evidenza: AppModel.swift:91 `locationProvider.requestAuthorization()` fire-and-forget; :95 `try? await workoutController.requestAuthorization()` ingoia l'errore; :96 `beginSession` parte comunque; :142 `enableWaterLock()` disabilita il touch subito dopo. LocationProvider.swift:24-36 non legge mai `authorizationStatus` né implementa `locationManagerDidChangeAuthorization`/`didFailWithError` (grep: nessuna occorrenza in ios/KiteWatch). WorkoutController.swift:66-72 logga soltanto un `beginCollection` fallito. InSessionView.swift:13-48 non ha alcuno stato di errore.
- Scenario: Prima sessione: tap su Start, compaiono le sheet HealthKit e Posizione mentre l'app è già su InSessionView con Water Lock attivo (serve ruotare la corona per poter rispondere). Se l'utente nega la posizione, la sessione 'registra' 0.0 nodi e 00:00 per sempre senza messaggio e a fine sessione viene spedito un payload senza traccia.
- Fix: Stato `.requestingPermissions` prima di `.recording`: attendere `locationManagerDidChangeAuthorization` (o `authorizationStatus`) e l'esito HealthKit; su `.denied/.restricted` mostrare schermata 'Abilita Posizione in Impostazioni' e non avviare; inserire Water Lock solo dopo la chiusura dei prompt; loggare/propagare l'errore HealthKit.

#### N158 · medium · `ios/KiteWatch/AppModel.swift:126`

**Nessun feedback aptico al salto (né al nuovo PB): solo testo su schermo spesso spento o in Water Lock**

- Evidenza: AppModel.swift:126-130 `recorder.onJump` aggiorna solo `lastJump`; InSessionView.swift:28-33 lo rende come testo giallo; nessuna chiamata a `WKInterfaceDevice.current().play(_:)` in ios/KiteWatch (grep). Spec §4.1 riga 73 "feedback al polso entro 1s dall'atterraggio (parità con Hoolan)"; ui-spec.md:129 prevede haptic sul watch.
- Scenario: Il rider atterra un salto con polso abbassato/display spento: nessuna vibrazione; il valore compare solo quando guarda lo schermo ed è indistinguibile dal salto precedente. La parità con Hoolan dichiarata in spec non è raggiunta.
- Fix: In `onJump` chiamare `WKInterfaceDevice.current().play(.notification)` sul main thread con throttling ≥1 s e toggle utente; opzionale doppio tap per nuovo record di sessione.

#### N55 · medium · `ios/KiteWatch/AppModel.swift:143`

**Avvio sessione fallito (`begin` che lancia) torna a idle senza feedback; diniego HealthKit/Posizione mai verificato (nessun check di authorizationStatus né stato d'errore in StartView)**

- Evidenza: AppModel.beginSession (AppModel.swift:143-152) nel `catch` azzera recorder/store e rimette `state = .idle` con commento 'nessun canale di errore verso l'utente'; start() (righe 87-98) usa `try?` sull'autorizzazione HealthKit; StartView.swift non ha alcuno stato di errore.
- Scenario: Utente nega HealthKit al primo prompt → ogni tap su Start non fa nulla, senza spiegazione né link alle impostazioni: sembra un'app rotta.
- Fix: Aggiungere `startError: String?` osservabile in AppModel, valorizzarlo nel catch e quando l'autorizzazione è .sharingDenied; StartView mostra alert con istruzioni (Impostazioni › Salute) e riprova.

#### N307 · medium · `ios/KiteWatch/Sensors/LocationProvider.swift:43`

**Watch: stato autorizzazione posizione mai letto (nessun delegate didChangeAuthorization/didFailWithError): con permesso negato la sessione parte, viene enqueuata e persistita su iPhone con track vuota (0 km) senza avviso**

- Evidenza: LocationProvider.swift:8 conforma a CLLocationManagerDelegate ma implementa solo `didUpdateLocations` (43-50): nessun `locationManagerDidChangeAuthorization` né `didFailWithError`; start() (28-37) chiama requestWhenInUseAuthorization e startUpdatingLocation senza leggere `authorizationStatus`. AppModel.start (AppModel.swift:87-98) chiama requestAuthorization e poi beginSession incondizionatamente; state passa a .recording (135). SessionRecorder.stop() (KiteWatchCore/SessionRecorder.swift:157-160) restituisce un payload con `track: []`; AppModel.stop (174-177) lo mette in outbox e mostra SummaryView. Lato iPhone metrics_engine.dart:14-27 → computeSpeedStats ritorna zeri su track vuota (speed_stats.dart:34-37) e insertFullSession persiste la sessione (session_repository.dart:12-21).
- Scenario: Primo Start sul watch: prompt di sistema per la posizione, l'utente tocca "Non consentire" (o il permesso è negato a livello iPhone). InSessionView mostra 0.0 nodi / 00:00 per tutta la sessione, nessun messaggio; allo Stop il summary mostra 0.00 km, il payload viene trasferito e nello storico iPhone compare una sessione reale con 0 km / 0 kn / 0 manovre (numeri falsi, contro la regola data honesty). L'utente non capisce mai che deve andare in Impostazioni > Privacy > Posizione.
- Fix: In LocationProvider implementare `locationManagerDidChangeAuthorization` e `didFailWithError` esponendo `var onAuthorizationDenied: (() -> Void)?` / `var authorizationStatus`; in AppModel.start controllare lo stato prima di beginSession (se .denied/.restricted: non avviare e mostrare in StartView "Posizione disattivata: abilitala in Impostazioni"); in AppModel.stop scartare (o marcare) un payload con track vuota invece di enqueuarlo, mostrando "Nessun dato GPS".

#### A30 · medium · `ios/KiteWatch/Sensors/LocationProvider.swift:44`

**LocationProvider scarta tutti i fix di un batch tranne l'ultimo**

- Evidenza: ios/KiteWatch/Sensors/LocationProvider.swift:44 invariata: `guard let startDate, let loc = locations.last else { return }` — N-1 fix del batch scartati; SessionRecorder.handle(_ sample: LocationSample) (KiteWatchCore/SessionRecorder.swift:163-184) appende un TrackPoint per callback. File non nel diff del working tree.
- Scenario: Quando CoreLocation consegna N>1 fix in un solo callback (polso abbassato/display spento, ripresa dopo throttling), N-1 punti vengono persi definitivamente. Con dt fra punti che passa da ~1s a ~4s: `movingTimeS` accredita blocchi da 4s per singolo punto, `detectManeuvers` (soglia 60° in finestra 15s, richiede track.length>=12) lavora su pochissimi campioni, e in `computeFoilMetrics` il lookup `bySecond[p.tMs ~/ 1000]` fallisce per i secondi senza finestra IMU corrispondente → `inPump = false; continue`, foilTime sottostimato.
- Fix: In locationManager(_:didUpdateLocations:) iterare `for loc in locations` (ordine garantito da CoreLocation) e emettere un LocationSample per ciascuno, applicando per ogni fix il guard dt>=0 del #5 (`continue` invece di `return`).

#### N317 · medium · `ios/KiteWatch/Sensors/MotionProvider.swift:45`

**Altimetro negato o in errore ignorato in silenzio: ogni salto viene registrato con altezza 0.0 m**

- Evidenza: MotionProvider.swift:43-48 `startRelativeAltitudeUpdates` scarta l'errore (`guard let data else { return }`), lastAltM resta 0 (:41); i MotionSample escono con altM 0 (:74). JumpDetector.swift:43 `heightM: max(0, newMax - baseAlt)` = 0; jump_refiner.dart:30,40 baroHeight 0 → heightM 0. CMAltimeter richiede l'autorizzazione Motion & Fitness, ora richiedibile (NSMotionUsageDescription aggiunta, audit #2). Nessun campo nel payload segnala 'quota non disponibile'.
- Scenario: Rider nega 'Movimento e fitness' al primo prompt sul watch: i salti vengono comunque rilevati da vertG ma con 0.0 m, il dettaglio mostra '0.00 Height m · ±0.2', PB e leaderboard ricevono zeri.
- Fix: Controllare CMAltimeter.authorizationStatus e l'errore del callback; propagare un flag `baroAvailable` nel SessionSummary (o baroAltM nil nelle finestre) e rendere Jump.heightM nullable → UI '—' con nota 'altimetro non disponibile'.

#### N152 · medium · `ios/KiteWatch/Sensors/MotionProvider.swift:51`

**Campionamento adattivo (spec §4.1/§12) non implementato: IMU 50Hz, baro e GPS BestForNavigation fissi per tutta la sessione — differito esplicitamente dal piano 1b a dopo il primo field test con misure di consumo**

- Evidenza: MotionProvider.swift:51-52 `deviceMotionUpdateInterval = 0.02` + `startDeviceMotionUpdates` incondizionati; :43-47 altimetro sempre acceso; LocationProvider.swift:16 `kCLLocationAccuracyBestForNavigation` fisso; SessionRecorder.swift:186-203 processa ogni campione senza alcun gate di velocità; nessuna soglia di velocità in ios/KiteWatch o WatchThresholds.swift:3-16. Spec §4.1 riga 75 "Autonomia target 5h+: campionamento adattivo (IMU pieno solo sopra soglia velocità)", §12 riga 164 "il campionamento adattivo è un requisito, non un'ottimizzazione".
- Scenario: Giornata allo spot con 5h di registrazione fra pause a riva e attesa vento: IMU 50Hz + baro + GPS best restano a pieno regime per ore da fermo; la batteria non copre l'autonomia target e la sessione muore con il watch (anti-requisito spec §2 riga 33 'batteria insufficiente per giornata intera').
- Fix: Gate in SessionRecorder (o nei provider) su speedMs: sotto `kMovingSpeedMs` (1.5 m/s, speculare a Dart) per N fix consecutivi ridurre deviceMotion a ~10Hz o fermarlo e riattivare 50Hz al superamento della soglia; ImuAggregator tollera già cadenze variabili. Soglie in WatchThresholds, test del recorder su transizioni fermo→moto con fake provider.

#### N151 · medium · `ios/KiteWatch/Sensors/WorkoutController.swift:23`

**Nessuna recovery della HKWorkoutSession dopo crash: la registrazione non riprende e il workout resta orfano in Salute**

- Evidenza: WorkoutController.swift:23-106 non chiama mai `healthStore.recoverActiveWorkoutSession` e non esiste alcun `WKApplicationDelegate`/`handleActiveWorkoutRecovery` in ios/KiteWatch (grep). AppModel.swift:57-77: `init` fa solo la sweep dei file `session-*.jsonl` (enqueue del payload parziale) e lascia `state = .idle` (riga 22); nessun percorso riporta a `.recording`. Spec §4.1 riga 74 "Buffer su disco con flush ogni 5s + recovery workout dopo crash", §8 riga 131. Il backlog docs/notes/fase1b-vincoli-da-review.md lo cita ma non è nell'audit index.
- Scenario: Watch app crasha (o viene killata) a metà di una sessione di 3h con workout attivo. watchOS rilancia l'app per la recovery: `AppModel.init` spedisce all'iPhone il pezzo flushato e mostra StartView come se non stesse registrando; la HKWorkoutSession resta attiva/orfana (nessuno chiama end/finish). Il rider, polso alzato, vede 'Start' e le ore successive non vengono tracciate finché non se ne accorge.
- Fix: In WorkoutController implementare `healthStore.recoverActiveWorkoutSession { session, error in }` invocata all'avvio (AppModel.init o `WKApplicationDelegateAdaptor.handleActiveWorkoutRecovery`), riassegnare delegate e `associatedWorkoutBuilder()`, riprendere `SessionRecorder` sullo stesso store (append, non nuovo file) e portare `state` a `.recording` con avviso 'Sessione ripresa'; se non recuperabile chiudere pulito con endCollection/finishWorkout.

#### N25 · medium · `ios/KiteWatch/Views/InSessionView.swift:18`

**Watch app: nessun Localizable.strings/xcstrings e UI mista IT/EN nelle tre view SwiftUI**

- Evidenza: InSessionView.swift:18 `Text("nodi")`, :22 label "durata", :38 `Text("Stop")`; StartView.swift:15 `Text("Kite")`, :20-21 "Kite"/"Wing", :27 `Text("Start")`; SummaryView.swift:19 `Text("Sessione conclusa")`, :24-27 "Durata"/"Distanza"/"Salti"/"Salto max", :32 `Text("Fine")`. `find ios -name 'Localizable*'` vuoto; nessun `String(localized:)`/NSLocalizedString in ios/KiteWatch (grep). Le `Text("literal")` SwiftUI sono LocalizedStringKey ma senza tabella non risolvono nulla.
- Scenario: Rider inglese al polso: 'Start' → durante la sessione '12.4 nodi · durata' → 'Stop' → 'Sessione conclusa / Durata / Salti / Salto max / Fine'. Rider italiano vede 'Start'/'Stop'/'Wing' in inglese.
- Fix: Aggiungere ios/KiteWatch/Localizable.xcstrings (it+en) al target KiteWatch con le 12 chiavi; le stringhe composte (`statColumn(label:)`, `statRow(label:)`) passano `LocalizedStringKey`/`String(localized:)`; `String(format:)` per i numerali può restare con '.' (stile mono) ma va documentato.

#### N59 · medium · `ios/KiteWatch/Views/StartView.swift:5`

**Watch: nessun feedback aptico al salto (spec §4.1 'feedback al polso entro 1s') e accuratezza GPS non esposta alla UI; styling dichiarato placeholder (restyling fase 3)**

- Evidenza: StartView.swift:5-7 'Styling placeholder … la grafica definitiva arriva da un task successivo'; AppModel.swift:126-130 `recorder.onJump` aggiorna solo `lastJump` (nessun WKInterfaceDevice.current().play); nessun indicatore di accuratezza GPS nelle view (LocationProvider.swift:43-50 scarta accuracyM per la UI). ui-spec §04 prevede icone gps lock/water lock a 20px.
- Scenario: Rider con guanti e sole pieno: nessuna vibrazione al salto rilevato (il feedback entro 1s è solo testuale), nessun modo di sapere se il GPS è agganciato prima di partire.
- Fix: Haptic `.notification` su onJump, badge GPS (accuracy < 10 m = lock) su StartView/InSessionView, tipografia/colori da ui-spec, stato water lock.

#### N219 · medium · `ios/KiteWatchCore/Sources/KiteWatchCore/ImuAggregator.swift:28`

**ImuWindow.baroAltM è sample-and-hold dell'ultimo campione del secondo (non max): il refiner Dart pesa al 70% una quota grossolana e sottostima l'altezza dei salti brevi**

- Evidenza: ImuAggregator.swift:28 `lastAlt = altM` a ogni campione e makeWindow (righe 42-43) emette `baroAltM: lastAlt`. Il refiner Dart calcola `peakAlt = windows.map(baroAltM).reduce(max)` (jump_refiner.dart:29) e ha quindi a disposizione UNA quota per secondo, campionata a fine finestra. Un salto di 0.8 s con apice a 10.7 s viene visto solo tramite la quota a 10.999 s (in discesa) e a 11.999 s (atterrato). Inoltre altM è sample-and-hold dell'altimetro (MotionProvider.swift:46,74).
- Scenario: Salto di 0.8 s con apice 1.0 m a t=10.7: la finestra 10000 registra ~0.3 m (quota a 10.999), la 11000 registra 0 → baroHeight 0.3 m, heightM 0.7×0.3+0.3×onDevice: altezza sistematicamente sottostimata per i salti brevi (la maggioranza per un rider intermedio).
- Fix: Tracciare per finestra maxAltM e minAltM (schemaVersion 2 su entrambi i lati, o riusare baroAltM come max della finestra) e usare in Dart il min delle finestre pre-stacco come baseline e il max delle finestre in volo come apice.

#### N228 · medium · `ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift:39`

**Atterraggi morbidi < 2.0 g non chiudono mai il salto: perso dopo 5 s o airtime/altezza estesi fino al prossimo colpo di chop; landingPeakG on-device = valore di crossing (mitigato dal refiner Dart quando ci sono finestre IMU)**

- Evidenza: JumpDetector.swift:39-43: `if vertG >= jumpLandingMinPeakG { state = .riding; return Jump(..., landingPeakG: vertG) }` — nessuna finestra di tracking del picco dopo il crossing. :35-38: senza campione ≥ 2 g lo stato resta airborne finché airtime > 5000 → scartato. Il landingPeakG on-device è il fallback Dart quando mancano finestre (jump_refiner.dart:34-35) ed è per costruzione poco sopra 2.0 → gradeForLandingG A (< 2.5, jump_grade.dart:24).
- Scenario: Atterraggio a 1.8 g su acqua piatta: il salto resta 'in aria' fino a un colpo di chop 3 s dopo (airtime 3.8 s, altezza = max baro nel frattempo) oppure viene scartato; con IMU mancanti tutti gli atterraggi risultano grade A.
- Fix: Dopo il crossing tenere una finestra di ~200 ms per il picco prima di emettere; chiusura alternativa per atterraggi morbidi (vertG ≈ 1 g stabile per 300 ms o quota baro tornata alla baseline).

#### N220 · medium · `ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift:43`

**Altezza salto = solo barometro sia on-device sia nel refiner Dart (0.7·baro + 0.3·baro): nessuna fusione IMU né sanity check GPS richiesti da spec §3/§4; copy replay 'GPS + accelerometer fusion' falso**

- Evidenza: JumpDetector.swift:43 `heightM: max(0, newMax - baseAlt)` è un delta di quota barometrica (altM). jump_refiner.dart:40 `kJumpBaroWeight * baroHeight + (1 - kJumpBaroWeight) * j.heightM` pesa il baro delle finestre con il baro on-device; thresholds.dart:51-53 lo descrive come fusione con la 'stima on-device'. Nessun uso dell'airtime/IMU o del GPS per l'altezza. MotionProvider.swift:43-48: se `CMAltimeter.isRelativeAltitudeAvailable()` è false `lastAltM` resta 0 → tutte le quote 0. jump_replay_screen.dart:456 dichiara 'Altitude reconstructed from GPS + accelerometer fusion'.
- Scenario: Glitch/deriva del barometro (raffica, immersione del polso) → altezza sbagliata senza alcun termine indipendente che la limiti; altimetro non disponibile o non ancora avviato → salti con 'H 0.0m' sul watch e '0.00 M' nell'app, PB 0.00.
- Fix: Aggiungere una stima indipendente dall'airtime (balistica h ≈ g·t²/8 con t = airtime freefall) come secondo termine della fusione e un clamp di plausibilità (es. h ≤ 2× stima balistica); se il baro è assente mostrare '—' invece di 0.00; correggere il copy del replay.

#### N157 · medium · `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:182`

**UI live agganciata ai soli fix GPS: durata e velocità restano a 00:00/0.0 senza fix e nessuno stato GPS/IMU è mostrato**

- Evidenza: SessionRecorder.swift:182 `onTick` è invocato solo in `handle(_ sample: LocationSample)`; il ramo motion (:186-203) non aggiorna elapsedS. InSessionView.swift:13-48 non mostra stato GPS/accuratezza; MotionProvider.swift:50 `guard motionManager.isDeviceMotionAvailable else { return }` disattiva silenziosamente IMU e salti. ui-spec.md:121 prevede un'icona 'GPS lock' con animazione all'acquisizione. Backlog 1b lo cita, audit index no.
- Scenario: Start allo spot con cold-fix GPS di 30-60 s: timer fermo a 00:00 e velocità 0.0, il rider pensa che l'app sia bloccata e ritocca Start/Stop; in un dropout GPS in acqua il timer si congela e riparte a salti.
- Fix: `elapsedS` da Timer 1Hz (o dal tMs dei campioni motion) indipendente dal GPS; indicatore GPS a tre stati (nessun fix / accuratezza > 20 m / ok) e badge 'IMU non disponibile'; velocità '—' se l'ultimo fix è più vecchio di N s.

#### N131 · medium · `ios/Runner.xcodeproj/project.pbxproj:666`

**App dichiarata nativa iPad (TARGETED_DEVICE_FAMILY 1,2): review su iPad senza Watch pairing e screenshot iPad obbligatori**

- Evidenza: `TARGETED_DEVICE_FAMILY = "1,2"` a project.pbxproj:666, 831, 884 (config di progetto ereditate dal target Runner); Info.plist:70-76 dichiara le 4 orientazioni iPad. Su iPad `WCSession.isSupported()` è false → `watchSession = nil` (ios/Runner/AppDelegate.swift:56): nessuna sessione potrà mai arrivare. Nessun layout iPad in lib/ (larghezza di riferimento 402px, paywall_screen.dart:92).
- Scenario: ASC richiede screenshot iPad 13"; il reviewer testa su iPad: layout iPhone stirato, tracking impossibile per assenza di Watch → rischio rifiuto 2.4.1/4.0 e lavoro extra su screenshot.
- Fix: Impostare `TARGETED_DEVICE_FAMILY = 1` (solo iPhone; su iPad gira in compatibilità 'Designed for iPhone') e rimuovere `UISupportedInterfaceOrientations~ipad`; oppure progettare layout iPad e fornire gli screenshot.

#### N5 · medium · `ios/Runner.xcodeproj/xcshareddata/xcschemes/KiteWatch.xcscheme:30`

**Il target watch (AppModel, TransferManager, LocationProvider, MotionProvider, WorkoutController) non ha test target: `<Testables>` vuoto, recovery post-crash e ack mai esercitati**

- Evidenza: KiteWatch.xcscheme:30-31 `<Testables></Testables>`; nessun `KiteWatchTests` nel pbxproj (grep). Logica non banale fuori dal package: AppModel.swift:220-248 `recoverCrashedSessions` (enqueue+clear), :156-186 `stop()` (clear solo dopo enqueue riuscito), TransferManager.swift:77-86 `handleAck` (ackSessionId/ackSessionIds), :59-66 dedup su `outstandingFileTransfers`, LocationProvider.swift:44-49 mapping fix (`max(0, …)`, `locations.last`). Le fixture del package (SessionRecorderTests.swift:6-33) coprono solo i protocolli, non queste classi.
- Scenario: Le regressioni degli audit #5, #6, #29, #30 e qualsiasi modifica alla sweep di recovery si verificano solo sul polso durante il field test.
- Fix: Spostare `recoverCrashedSessions` e `handleAck` nel package come funzioni pure (`SessionRecovery.sweep(directory:outbox:)`, `AckParser.sessionIds(from:)`) con test XCTest; per LocationProvider testare la mappatura `CLLocation → LocationSample` estraendo `static func sample(from: CLLocation, startDate:)`. Aggiungere target `KiteWatchTests` (watchOS unit test bundle) e inserirlo nei Testables dello scheme.

#### C1 · medium · `ios/Runner/AppDelegate.swift:56`

**Stato Watch mai rilevato: nessuna lettura di WCSession.isPaired/isWatchAppInstalled né canale verso Dart — utente senza Apple Watch o con watch app non installata vede solo «No sessions yet» senza spiegazione né CTA**

- Evidenza: AppDelegate.swift:56 usa solo `WCSession.isSupported()`; grep di `isPaired|isWatchAppInstalled|watchAppInstalled|sessionWatchStateDidChange` su ios/Runner e lib → 0 risultati; `MethodChannel('kite/watch_sync')` (lib/platform/watch_sync.dart:16) espone solo `sessionPayload`. Home empty state home_screen.dart:669 «No sessions yet — your first ride will land here»; Profilo riga «Watch app · ULTRA 2» con pallino verde hardcoded (audit #103); onboarding step1_sport.dart:121 promette «Works with Apple Watch alone» ma nessuna schermata dice mai che il Watch è REQUISITO. Nessuna sorgente sessioni alternativa (idx 209).
- Scenario: (a) Utente iPhone senza Apple Watch installa l'app dallo store: completa l'onboarding, non registra mai nulla e l'app non spiega perché. (b) Utente con Watch ma «Installazione automatica app» disattivata nell'app Watch: la watch app non è sul polso, Profilo mostra comunque «ULTRA 2 ●» verde, le sessioni non arrivano mai e non c'è alcun invito ad aprire l'app Watch per installarla. (c) App Review su iPhone senza Watch abbinato vede una tab Home vuota e uno stato watch falso.
- Fix: Esporre da AppDelegate via `kite/watch_sync` un metodo `watchStatus` → {isPaired, isWatchAppInstalled, activationState} e un evento su `sessionWatchStateDidChange(_:)`; provider Dart `watchStatusProvider`; Home empty state a tre rami («Serve un Apple Watch», «Installa Kite dall'app Watch», «Avvia una sessione dal polso»); Profilo riga Watch con stato reale; documentare il requisito Watch nella descrizione App Store.

#### N155 · medium · `ios/Runner/AppDelegate.swift:84`

**Primo drain dell'inbox parte prima che Dart registri il handler: con 2+ file in inbox solo l'ultimo viene ingerito per avvio, gli altri ricevono reply nil**

- Evidenza: AppDelegate.swift:76-85 chiama `drainInbox()` in `didInitializeImplicitFlutterEngine` (engine appena creato, Dart main non ancora eseguito). lib/main.dart:24-33 registra `MethodChannelWatchSync` solo dopo `await Supabase.initialize(...)`. Flutter bufferizza i messaggi senza handler con capacità 1 per canale (sky_engine/lib/ui/channel_buffers.dart:319 `kDefaultBufferSize = 1`) e ai messaggi in overflow risponde `invoke(null)` (:164). AppDelegate.swift:173 `guard let sessionId = result as? String else { return }` tratta nil come non persistito senza ripianificare; con il finding precedente non esiste un secondo drain.
- Scenario: Due sessioni registrate in giornata con iPhone in auto (file arrivati in background senza engine). La sera l'utente apre l'app: drain di 2 file prima del handler → il primo viene scartato dal buffer (reply nil), solo il secondo ingerito; il primo resta in inbox senza ack finché il watch non ritrasmette.
- Fix: Handshake esplicito: Dart, subito dopo `setMethodCallHandler`, invoca `_channel.invokeMethod('ready')`; Swift drena solo su `ready` e su `didReceive`, non in `didInitializeImplicitFlutterEngine`. In alternativa trattare reply nil/FlutterMethodNotImplemented come transitori e ripianificare il drain con `DispatchQueue.main.asyncAfter`.

#### N154 · medium · `ios/Runner/AppDelegate.swift:87`

**applicationDidBecomeActive non viene mai chiamato con UIScene: il secondo drain dell'inbox watch è codice morto**

- Evidenza: ios/Runner/Info.plist:37-57 dichiara `UIApplicationSceneManifest` con `SceneDelegate` (ios/Runner/SceneDelegate.swift:4, sottoclasse di FlutterSceneDelegate). AppDelegate.swift:87-96 fa override di `applicationDidBecomeActive` per chiamare `drainInbox()`; il commento :89-94 gli attribuisce la copertura dei casi 'app rilanciata in background' e 'utente riapre l'app'. Header UIKit SDK iOS 26 UIApplication.h:364-365: "This method is not called if UIScene lifecycle has been adopted" (API_DEPRECATED ios 26.0).
- Scenario: File spoolato in Application Support/watch-inbox mentre l'engine non era pronto, o consegna a Dart fallita in modo transitorio (reply nil/FlutterError). L'utente riapre l'app: nessun drain; la sessione non compare in History finché il watch non ritrasmette (solo se la watch app è viva a un cambio di reachability) o non arriva un altro file.
- Fix: Spostare il drain nel ciclo scene: in SceneDelegate `override func sceneDidBecomeActive(_ scene: UIScene)` (chiamando super) → `(UIApplication.shared.delegate as? AppDelegate)?.drainInbox()`, oppure osservare `UIApplication.didBecomeActiveNotification` in AppDelegate; rimuovere l'override morto.

#### A32 · medium · `ios/Runner/AppDelegate.swift:173`

**Errori permanenti del payload (unsupported_schema / malformed_payload) ritentati all'infinito: nessuna quarantena in inbox**

- Evidenza: ios/Runner/AppDelegate.swift:163-176 invariato: nel completion di invokeMethod `guard let sessionId = result as? String else { return }` (173) tratta FlutterError/nil come transitorio, il file resta in watch-inbox e viene riconsegnato a ogni drainInbox (84, 95, 204). lib/platform/watch_sync.dart:33-39 continua a distinguere `unsupported_schema` e `malformed_payload` come PlatformException, mai lette lato Swift. TransferOutbox.retryPending (KiteWatchCore/TransferOutbox.swift:69-75) ritrasmette senza limite. Nessuna quarantena.
- Scenario: Il watch viene aggiornato a una versione che emette `schemaVersion: 2` prima dell'app iPhone (watchOS installa gli update in autonomia). Ogni sessione finisce in inbox, viene rifiutata con `unsupported_schema`, non viene mai cancellata: viene riletta e ri-decodificata a ogni foreground dell'app, mentre il watch la ritrasferisce a ogni riconnessione. Le sessioni non compaiono nello storico e inbox+outbox crescono a ogni uscita in acqua. Con l'aggiornamento dell'iPhone i file v2 tornano ingeribili e il ciclo si chiude; un payload davvero non parsabile invece resta bloccato per sempre.
- Fix: Nel completion (AppDelegate.swift:163-176): `if let err = result as? FlutterError, ["unsupported_schema","malformed_payload"].contains(err.code)` → spostare il file in `watch-inbox/quarantine/` (drainInbox enumera solo la root, quindi non viene più ritentato) e loggare con os_log; per `malformed_payload` chiamare comunque `sendAck(<sessionId dal nome file>)` così l'outbox del watch rilascia il payload. Lasciare in inbox solo FlutterMethodNotImplemented/nil/errori DB.

#### N24 · medium · `ios/Runner/Info.plist:29`

**iOS: usage description solo in inglese, nessun InfoPlist.strings/it.lproj, knownRegions = en+Base, nessun CFBundleLocalizations: App Store elenca solo 'English' e i prompt permessi restano EN per utenti IT**

- Evidenza: ios/Runner/Info.plist:29-36 NSHealthShareUsageDescription, NSHealthUpdateUsageDescription, NSLocationWhenInUseUsageDescription, NSPhotoLibraryUsageDescription tutte con testo EN; ios/Runner.xcodeproj/project.pbxproj:370 `developmentRegion = en`, :372-375 `knownRegions = (en, Base)`; target watch pbxproj:600-603 (e 760-763, 950-953) INFOPLIST_KEY_NS*UsageDescription in EN. `find ios -name '*.strings' -o -name '*.xcstrings' -o -name '*.lproj' | grep -v Pods` → solo ios/Runner/Base.lproj (LaunchScreen/Main storyboard). Nessuna chiave CFBundleLocalizations in Info.plist.
- Scenario: Utente con iPhone in italiano: prompt 'Kite uses your location while the app is open…' e 'Kite reads your heart rate…' in inglese; scheda App Store 'Lingue: Inglese' anche dopo aver localizzato la UI Flutter, perché il bundle non dichiara `it`.
- Fix: pbxproj: aggiungere `it` a knownRegions; Info.plist: `CFBundleLocalizations` [en, it]; creare ios/Runner/en.lproj/InfoPlist.strings e it.lproj/InfoPlist.strings con le 4 chiavi NS*UsageDescription (+ NSMotionUsageDescription) e aggiungerli al target Runner; per KiteWatch spostare le INFOPLIST_KEY_* in InfoPlist.strings localizzati del target watch. Verificare con `plutil` e con Settings → Lingua dopo l'install Ad Hoc.

#### N197 · low · `ios/ExportOptions-AdHoc.plist:7`

**Manca pipeline scriptata TestFlight/App Store (solo export Ad Hoc, uploadSymbols=false, nessun gate analyze/test): upload possibile solo a mano da Xcode Organizer**

- Evidenza: ios/ExportOptions-AdHoc.plist:7 method `release-testing`; scripts/deploy_adhoc.sh:126-130 è l'unico percorso di build; DEPLOY.md documenta solo l'OTA self-hosted; spec §10/§11 (docs/superpowers/specs/2026-08-03-kite-app-design.md:147,155) richiedono beta TestFlight; nessun ExportOptions app-store, fastlane, altool/notarytool o API key ASC nel repo; grep 'flutter test|flutter analyze' in scripts/deploy_adhoc.sh e DEPLOY.md vuoto.
- Scenario: Per far provare l'app a rider fuori dai 100 device Ad Hoc o mandarla in review non esiste un percorso riproducibile: ogni upload va fatto a mano da Xcode Organizer, senza verifica di test/analyze e senza dSYM (uploadSymbols=false).
- Fix: Aggiungere ios/ExportOptions-AppStore.plist (method app-store, uploadSymbols true) e scripts/deploy_testflight.sh: `flutter analyze && flutter test`, `flutter build ipa --export-options-plist`, `xcrun altool --upload-app --apiKey/--apiIssuer` con chiavi lette da .env; riusare i check post-build del deploy Ad Hoc.

#### N242 · low · `ios/KiteWatch/AppModel.swift:95`

**Toggle 'Apple Health — Optional' persistito ma mai letto (né iPhone né Watch); copy 'Everything works without it' falsa perché la HKWorkoutSession è necessaria al GPS in background**

- Evidenza: onboarding_flow.dart:64 `_healthOn = false`, :88 `prefs.setPermHealth(_healthOn)`; providers.dart:83-85 getter `permHealth`; grep -rn 'permHealth|permLocation' lib (escluso providers.dart) → nessun consumer. AppModel.swift:91-95 chiama `locationProvider.requestAuthorization()` e `workoutController.requestAuthorization()` incondizionatamente e :117-118 costruisce sempre il recorder con `workoutController`; nessun application context con la preferenza viene inviato al watch (AppDelegate.swift invia solo ack, :226,:254). Step 4 dice 'Everything works without it' (step4_permissions.dart:96-97).
- Scenario: Utente lascia 'Apple Health' su OFF in onboarding; al primo Start sul Watch compare comunque il prompt HealthKit e, se accetta per fretta, ogni sessione viene scritta in Salute con HR e calorie: la scelta espressa nell'app non è rispettata e la 'consent UI' è decorativa.
- Fix: Propagare `permHealth` al watch via `updateApplicationContext` (o rimuovere il toggle dall'onboarding e lasciarlo al prompt di sistema); nel watch, se OFF, saltare `requestAuthorization`/`begin` HealthKit e usare solo CoreLocation+CoreMotion (con `allowsBackgroundLocationUpdates` richiede comunque workout session: documentare che HealthKit è necessario per il GPS in background e riformulare come 'necessario', non 'optional').

#### N167 · low · `ios/KiteWatch/AppModel.swift:156`

**Nessun 'Scarta': ogni Start→Stop accidentale genera una sessione sull'iPhone e un workout in Salute**

- Evidenza: AppModel.swift:156-177 enqueue incondizionato del payload; WorkoutController.swift:84-100 salva sempre il workout in `finishWorkout`; SummaryView.swift:29-38 offre solo 'Fine'; nessuna durata minima in AppModel o SessionRecorder.
- Scenario: Tocco involontario su Start a riva, Stop dopo 20 s: appare una sessione da 0 km nello storico e un allenamento 'Surf' da 20 s in Salute.
- Fix: Soglia minima (< 60 s o 0 fix) → prompt 'Scartare?'; bottone 'Scarta' nel summary che elimina file outbox/store e cancella il workout appena salvato.

#### N231 · low · `ios/KiteWatch/AppModel.swift:156`

**Sessione senza campioni o di pochi secondi viene enqueued, ingerita e salvata come sessione 0:00 (stessa radice di idx 167)**

- Evidenza: AppModel.swift:156-177 `stop()` enqueue sempre il payload; il guard `hasSample` esiste solo nella recovery (AppModel.swift:232-238). session_repository.dart:12-21 ingerisce qualsiasi payload; analyzeSession con track vuota produce metriche a zero (speed_stats.dart:34-37, foil_metrics.dart:34-36). Nessun controllo su durationS o track.isEmpty in tutta la catena.
- Scenario: Tap Start per errore e Stop dopo 3 s in spiaggia: Home mostra 'ultima sessione 0.0 kt, 0.00 km, 0:00', History e statistiche 30 giorni contano una sessione in più; se pubblicata finisce nel feed.
- Fix: In stop(): se track.isEmpty && jumps.isEmpty o durationS < 60 chiedere conferma 'Scartare la sessione?' (default scarta) e non enqueue; lato Dart rifiutare (ack senza insert) payload senza campioni.

#### N268 · low · `ios/KiteWatch/AppModel.swift:174`

**Stop sessione sul watch: encode JSON di ~1,7 MB (sortedKeys) e scrittura atomica eseguiti in modo sincrono sul main thread dentro stop()**

- Evidenza: `AppModel.stop()` (AppModel.swift:156-186) chiama `recorder.stop()` (che fa `store.flush()` sincrono, SessionRecorder.swift:132) e poi `transferManager.outbox.enqueue(payload)` (174) → `TransferOutbox.enqueue` esegue `payload.jsonData().write(to:url, options: .atomic)` dentro `queue.sync` (TransferOutbox.swift:47-53), con `JSONEncoder` `.sortedKeys` (Payload.swift:76-80) su 10.8k TrackPoint + 10.8k ImuWindow. `stop()` è invocato dal bottone UI (main thread); solo la recovery post-crash è stata spostata su `Task.detached` (60-77) con la stessa motivazione (watchdog/UI bloccata).
- Scenario: Fine di una sessione di 3h: il tap 'Stop' congela l'interfaccia del watch per il tempo di encode+scrittura di ~1,7 MB su CPU watchOS (stimabile in centinaia di ms fino a >1 s), prima che compaia il summary.
- Fix: Spostare `recorder.stop()`+`enqueue` in un `Task.detached(priority: .userInitiated)` mostrando subito uno stato 'saving…', poi pubblicare `.summary` sul main actor; in alternativa serializzare il payload incrementalmente (già disponibile come JSONL nello store) senza ricodificare tutto.

#### N118 · low · `ios/KiteWatch/Info.plist:12`

**`location` in WKBackgroundModes (ios/KiteWatch/Info.plist:12) non è un valore documentato da Apple: residuo ridondante rispetto a UIBackgroundModes, da rimuovere e validare l'archive prima del primo upload TestFlight**

- Evidenza: ios/KiteWatch/Info.plist:5-8 dichiara `UIBackgroundModes = [location]` (la chiave che CoreLocation legge, come spiega DEPLOY.md:112-117 e deploy_adhoc.sh:150-158) e in più :9-13 aggiunge `location` a `WKBackgroundModes` accanto a `workout-processing`. La verifica del pacchetto nello script controlla solo UIBackgroundModes.
- Scenario: Valore non riconosciuto in WKBackgroundModes: nel migliore dei casi ignorato, nel peggiore segnalato come 'Invalid Info.plist value' dalla validazione di App Store Connect al primo upload TestFlight, dopo che l'Ad Hoc ha sempre funzionato.
- Fix: Rimuovere `location` da WKBackgroundModes lasciandolo in UIBackgroundModes; validare l'archive con Transporter/`xcrun altool --validate-app` prima del field test.

#### N57 · low · `ios/KiteWatch/KiteWatchApp.swift:5`

**Action Button Ultra 'marca evento' (spec §4.1) non implementato — rinviato dal piano 1b a dopo il field test**

- Evidenza: KiteWatchApp.swift:5-22 non registra alcun App Intent/`WKApplicationDelegate`; grep -ri 'ActionButton|AppIntent' su ios/KiteWatch → 0; StoreEvent (CrashSafeStore.swift:12-17) non ha un caso 'marker'.
- Scenario: Rider Ultra preme l'Action Button dopo un trick per marcarlo → nessuna reazione; impossibile ritrovare il momento nel replay.
- Fix: App Intent 'Marca evento' assegnabile all'Action Button (watchOS 10+), che appende `.marker(tMs)` allo store e al payload (schemaVersion 2 con fallback Dart), mostrato come marker sulla traccia.

#### N232 · low · `ios/KiteWatch/Sensors/LocationProvider.swift:46`

**speed = -1 (non disponibile) viene mappata a 0 m/s: il fix conta come 'fermo' e abbassa tempo in movimento, media e foil time invece di essere derivato o ignorato**

- Evidenza: LocationProvider.swift:46 `let speedMs = loc.speed < 0 ? 0 : loc.speed`. In Dart il punto passa cleanTrack (clean_track.dart:10 `speedMs >= 0`) e viene trattato come fermo in speed_stats.dart:49-53 (movingMs/avg) e foil_metrics.dart:46,51 (nessun foil time per quel secondo); il filtro mediano (clean_track.dart:16-22) lo appiattisce solo se isolato. Live: SessionRecorder.swift:177 somma 0 alla distanza.
- Scenario: Serie di fix con speed non valida durante una planata: 'Foil time', 'Pump / min' (per minuto di movimento) e la media velocità scendono; la velocità live sul watch mostra 0.0 nodi.
- Fix: Emettere il campione con speed nil (schema: speedMs opzionale) o, in cleanTrack, ricalcolare speed = haversine/dt quando il valore è invalido; scartare in avg/moving i punti senza velocità valida.

#### N169 · low · `ios/KiteWatch/Sensors/WorkoutController.swift:90`

**Restart rapido dopo Stop: endCollection/finishWorkout del delegate .ended agiscono sul builder della NUOVA sessione e il workout precedente non viene salvato**

- Evidenza: WorkoutController.swift:84-90 nel delegate `.ended` legge `self?.builder` dentro il completion asincrono di `endCollection`; `begin(sport:)` a :52-58 sovrascrive `self.session`/`self.builder` senza attendere la chiusura precedente; AppModel.finish() (:189-191) e start() non impongono attesa.
- Scenario: Stop → Fine → Start entro poche centinaia di ms (utente che corregge uno stop accidentale): `finishWorkout` viene invocata sul builder appena avviato → errore HealthKit e workout della nuova sessione non salvato.
- Fix: Catturare `let builder = self.builder` all'inizio del delegate e usarlo nei completion; opzionale, rifiutare `begin` finché `finishWorkout` precedente non è completata.

#### N160 · low · `ios/KiteWatch/Transfer/TransferManager.swift:91`

**Il watch non implementa session(_:didFinish:error:): i transferFile falliti non vengono loggati né ritentati finché non scatta un nuovo activation o cambio di reachability**

- Evidenza: TransferManager.swift:91-116 implementa solo activationDidCompleteWith, sessionReachabilityDidChange, didReceiveMessage, didReceiveApplicationContext; nessun `didFinish` né os_log in tutto il file (grep). Il retry dipende esclusivamente da `retryPending()` a :102/:106.
- Scenario: Transfer fallisce (es. WCErrorCodeTransferTimedOut con telefono fuori range per ore): nessuna traccia nei log, nessun retry immediato; la sessione riparte solo al prossimo cambio di reachability e solo se la watch app è ancora in esecuzione.
- Fix: Implementare `session(_:didFinish fileTransfer:error:)`: os_log dell'esito e, su errore, `outbox.retryPending()` con backoff (30 s → 5 min).

#### N168 · low · `ios/KiteWatch/Views/InSessionView.swift:35`

**Stop manuale immediato e irreversibile senza conferma né pausa (mitigato da Water Lock)**

- Evidenza: InSessionView.swift:35-44 il bottone rosso chiama direttamente `model.stop()`; AppModel.swift:156-186 termina workout e sensori senza possibilità di ripresa; nessun `session.pause()`/`resume()` in WorkoutController.swift. Spec §8 riga 132 prevede conferma al polso.
- Scenario: Dopo aver sbloccato la corona per guardare la velocità, un dito bagnato tocca Stop: la sessione viene chiusa a metà giornata e il resto finisce in una seconda sessione separata.
- Fix: Conferma a due passi (long-press o alert 'Terminare?') e/o pausa/riprendi con `HKWorkoutSession.pause()/resume()`.

#### N164 · low · `ios/KiteWatch/Views/InSessionView.swift:67`

**Durata formattata mm:ss senza ore: oltre i 60 minuti mostra '75:32' e a 5h '300:00'**

- Evidenza: InSessionView.swift:67-70 `let m = model.elapsedS / 60` formattato `%02d:%02d`; SummaryView.swift:56-58 identico; spec §4.1 riga 75 target sessioni 5h+.
- Scenario: Sessione di 1h15: il polso mostra 75:32, ambiguo rispetto a 1:15; il summary idem.
- Fix: `DateComponentsFormatter` (.positional, unità h/m/s) o formato h:mm:ss quando elapsedS ≥ 3600.

#### N236 · low · `ios/KiteWatch/Views/InSessionView.swift:81`

**Watch mostra altezza/airtime on-device (solo baro) senza indicazione di stima; iPhone mostra valori raffinati diversi (fusione 0.7/0.3)**

- Evidenza: InSessionView.swift:80-81 e SummaryView.swift:69-73 formattano `jump.heightM`/`airtimeMs` di `jumpsOnDevice` (JumpDetector.swift:42-43); l'app mostra `refineJumps` (jump_refiner.dart:37-42: heightM fusa 0.7/0.3, landingPeakG da finestre). Nessuna etichetta 'stima' sul watch, nessun aggiornamento del summary dopo l'ack.
- Scenario: Sul polso il rider legge 'H 2.4m · 0.8s', sull'iPhone lo stesso salto vale 1.9 m · 0.80 s: percezione di inaffidabilità della misura, contraria al posizionamento 'precisione pro'.
- Fix: Etichettare i valori del watch come stima live (es. '≈') e/o applicare sul watch la stessa fusione del refiner (le finestre IMU sono già disponibili in SessionRecorder), oppure inviare al watch i valori raffinati con l'ack.

#### N172 · low · `ios/KiteWatch/Views/StartView.swift:11`

**Sport di default sempre Kite: la scelta non è persistita fra i lanci né allineata al profilo (kite/wing/both) dell'iPhone**

- Evidenza: StartView.swift:11 `@State private var selectedSport: Sport = .kite` ricreato a ogni apparizione; nessun UserDefaults/AppStorage in ios/KiteWatch (grep); AppDelegate.swift:247-252 invia al watch solo `ackSessionIds`, mai le preferenze.
- Scenario: Wingfoiler apre l'app di fretta e preme Start: la sessione viene registrata come kite, il motore Dart non calcola le metriche foil (lib/metrics/metrics_engine.dart:20-22) e la classifica wing non la conta.
- Fix: Persistere l'ultimo sport in `@AppStorage` e, opzionalmente, inviare il sport preferito via `updateApplicationContext` dall'iPhone.

#### N163 · low · `ios/KiteWatch/Views/StartView.swift:29`

**Tap target dei bottoni watch a 44 pt contro i 56×56 richiesti dalla ui-spec per mani bagnate/guanti**

- Evidenza: StartView.swift:29 e :44 `minHeight: 44`; InSessionView.swift:40; SummaryView.swift:34. docs/design/ui-spec.md:96 e :301 "min tap target 48×48 (Watch 56×56)"; spec §4.1 riga 76 "tap target grandi (mani bagnate/guanti)".
- Scenario: Con guanti in neoprene il tap su Stop/Start manca il bersaglio o colpisce il selettore sport adiacente (spacing 8 pt).
- Fix: `minHeight: 56`, sport picker a piena larghezza su due righe o `Picker` nativo; verifica su 41/45/49 mm.

#### N166 · low · `ios/KiteWatch/Views/SummaryView.swift:17`

**Nessuna visibilità sullo stato di trasferimento: enqueue/flush falliti sono silenziosi e il watch non mostra sessioni in attesa di sync**

- Evidenza: AppModel.swift:174-176 `try? transferManager.outbox.enqueue(payload)` senza feedback; :178-185 flush fallito → `state = .idle` senza messaggio (il summary sparisce). SummaryView.swift:17-42 e StartView.swift:13-36 non espongono `outbox.pendingSessionIds` (TransferOutbox.swift:77) né `isReachable`; nessun os_log sul percorso transfer.
- Scenario: iPhone lasciato a casa: l'utente tocca 'Fine' e non sa se/quando la sessione arriverà; nel field test un transfer bloccato non è diagnosticabile dal polso.
- Fix: Riga 'In attesa di sync: N' su StartView/Summary da `pendingSessionIds` + reachability; alert su flush/enqueue fallito; os_log sul percorso transfer.

#### N230 · low · `ios/KiteWatchCore/Sources/KiteWatchCore/CrashSafeStore.swift:51`

**Flush con write parziale non tronca all'offset pre-flush: al retry il buffer viene ri-appeso e la sola recovery post-crash produce track/IMU/salti duplicati**

- Evidenza: CrashSafeStore.swift:34-56: `buffer.removeAll()` (riga 55) avviene solo dopo un `write` riuscito; su errore di `h.write(contentsOf:)` (riga 51) i byte già scritti restano nel file e il buffer intero viene riscritto al prossimo flush. SessionRecorder.swift:214 `try? store.flush()` ritenta ogni 5 s con lo stesso buffer. PayloadAssembler.swift:42-49 appende ogni `.track/.imu/.jump` senza deduplica; refineJumps (jump_refiner.dart:17-20) e insertFullSession non deduplicano per tMs.
- Scenario: Errore I/O transitorio (spazio, watchdog) durante un flush periodico, poi crash della sessione: la recovery ricostruisce un payload con 2× salti (stesso tTakeoffMs), IMU e track duplicati → jump_count doppio in Home/leaderboard, 'ALL N JUMPS' con doppioni.
- Fix: Scrivere ogni flush su offset noto: su errore troncare il file all'offset pre-flush (o scrivere in un file temporaneo e concatenare) prima di ritentare; in PayloadAssembler/refineJumps deduplicare per (tMs) e per (tTakeoffMs).

#### N227 · low · `ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift:34`

**airtime include la latenza spike→freefall (fino a 500 ms): bias sistematico su airtime/PB/total_airtime e gate 300 ms aggirabile con 20 ms di freefall reale**

- Evidenza: JumpDetector.swift:20 salva t0 allo spike ≥ 2.5 g; :27-28 entra in airborne al primo campione ≤ 0.6 g entro 500 ms (WatchThresholds.swift:9) mantenendo t0; :34 `airtime = tMs - t0`. JumpDetectorTests.swift:32 lo certifica: 800 ms di freefall → atteso 820. Il valore è mostrato a 2 decimali (session_detail_screen.dart:1082, jump_replay_screen.dart:313), usato per il PB (session_providers.dart:354) e sommato in total_airtime_s (sync_service.dart:296,308). Anche il gate kJumpMinAirtimeMs 300 (WatchThresholds.swift:11, thresholds.dart:16) viene confrontato con un airtime che include la latenza.
- Scenario: Pop reale di 0.9 s con freefall rilevato 400 ms dopo lo spike: airtime 1.30 s in app (+44%), PB airtime e classifica AIRTIME falsati; uno spike da chop seguito da 450 ms di braccio in discesa e un colpo supera i 300 ms 'di volo' con 20 ms di freefall.
- Fix: Memorizzare tFreefall al passaggio in airborne e calcolare airtime = tLanding - tFreefall (tTakeoffMs può restare t0 per il replay); applicare il gate minimo sul freefall puro; aggiornare i test Swift.

#### N165 · low · `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:175`

**Distanza live e del summary = Σ speed×dt: sovrastima sui gap GPS e differisce dalla distanza calcolata dall'iPhone**

- Evidenza: SessionRecorder.swift:175-178 accumula `sample.speedMs * dtS` senza limite su dt; SummaryView.swift:61-63 mostra `model.distanceM`; lato Dart `computeSpeedStats` usa haversine (lib/metrics/speed_stats.dart:47). Backlog 1b lo cita, audit index no.
- Scenario: Dropout GPS di 90 s seguito da un fix a 8 m/s → +720 m fantasma; il watch dice 12,4 km e l'app iPhone 11,1 km per la stessa sessione.
- Fix: Cap su dt (≤ 3 s) o haversine fra fix consecutivi con gate di accuratezza; nel summary preferire il valore ricalcolato dal payload.

#### N62 · low · `ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift:47`

**Trasferimento monolitico watch→iPhone (deviazione conscia da spec §4.1, già a backlog): nessun 'riassunto subito, raw in background'**

- Evidenza: TransferOutbox.enqueue (TransferOutbox.swift:47-53) scrive un solo file `<sessionId>.json` con l'intero WatchPayload e lo invia via `sendPayloadFile` → TransferManager.swift:65 `transferFile`; nessun invio separato del summary (nessun transferUserInfo/sendMessage con il riassunto); deviazione dichiarata in docs/notes/fase1b-vincoli-da-review.md.
- Scenario: Sessione di 4 ore (track 1Hz + IMU 1s = migliaia di righe): l'iPhone non mostra nulla finché il file intero non è trasferito, anche per decine di minuti se il telefono non è raggiungibile.
- Fix: Alla stop inviare subito il SessionSummary via transferUserInfo (riga placeholder in Drift con syncStatus 'partial'), e il payload completo via transferFile; ingest Dart che promuove la riga quando arriva il raw.

#### N161 · low · `ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift:69`

**Ogni cambio di reachability ritrasmette per intero i payload già consegnati ma non ancora ackati: nessun backoff né memoria dei transfer completati**

- Evidenza: TransferOutbox.swift:69-75 `retryPending` reinvia tutti i file presenti; TransferManager.swift:61-64 salta solo i transfer in volo (`outstandingFileTransfers`), non quelli già consegnati e in attesa di ack Dart; :105-107 chiama `retryPending` a ogni `sessionReachabilityDidChange`. L'ack parte solo quando l'app iPhone viene aperta (AppDelegate.swift:147-178). Distinto dall'audit 32 (errori permanenti lato iPhone).
- Scenario: Sessione di 4h (~4 MB JSON) consegnata all'iPhone in background; finché l'utente non apre l'app, ogni foreground/background dell'app iPhone o oscillazione Bluetooth fa rispedire il file intero via BLE dal watch, consumando batteria su entrambi i device.
- Fix: Annotare per sessionId `lastTransferCompletedAt` (da `didFinish`) e ritrasmettere solo se più vecchio di N minuti; backoff esponenziale su `retryPending`.

#### N229 · low · `ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift:13`

**jumpMaxAirtimeMs = 5000 scarta silenziosamente i salti più lunghi (i migliori), aggravato dalla latenza inclusa nell'airtime**

- Evidenza: JumpDetector.swift:35-38: `if airtime > jumpMaxAirtimeMs { state = .riding; return nil }` — nessun log né candidato conservato. WatchThresholds.swift:12-13 dichiara il range 3000-8000 da tarare. Con la latenza stacco→freefall inclusa (finding airtime) un hangtime reale di 4.6 s può superare i 5 s.
- Scenario: Rider intermedio in progressione fa il suo primo salto da 5+ s di hangtime: il watch non lo registra (nessun feedback), il PB non compare e la sessione ha un salto in meno.
- Fix: Alzare la soglia (es. 10 000 ms) e/o conservare il candidato con flag 'non confermato' invece di scartarlo; tarare col golden dataset.

#### N4 · low · `ios/Runner/AppDelegate.swift:116`

**Bridge iOS watch→Dart (inbox spool, drain, ack cumulativo) senza alcun test: RunnerTests è lo stub del template**

- Evidenza: AppDelegate.swift:116-138 `copyToInbox`, :147-178 `drainInbox` (set `inboxDeliveryInFlight`, ack solo su reply String), :247-257 merge `ackSessionIds` read-modify-write. Tutte `private`/static dentro AppDelegate, dipendenti da `WCSessionFile` non costruibile. ios/RunnerTests/RunnerTests.swift:7-10 contiene solo `testExample()` vuoto; Runner.xcscheme:40-52 referenzia solo RunnerTests.
- Scenario: Regressioni su: file inbox cancellato senza ack, doppia consegna concorrente, perdita di un ack quando due arrivano ravvicinati (audit #87), retry infinito su unsupported_schema (#32). Nessuna di queste è rilevabile senza device.
- Fix: Estrarre `WatchInbox` (init(directory:), `spool(data:sessionId:) -> URL`, `pending() -> [URL]`, `markDelivered`, `mergeAck(existing:[String], new:) -> [String]`) in un file puro Foundation (o nel package KiteWatchCore con platform iOS) e testarlo in RunnerTests con directory temporanea; AppDelegate diventa solo colla. Aggiungere RunnerTests al job CI (`xcodebuild test -scheme Runner -destination 'platform=iOS Simulator,name=iPhone 16'`).

#### A87 · low · `ios/Runner/AppDelegate.swift:249`

**sendAckViaApplicationContext: read-modify-write da due code diverse e set ackSessionIds mai potato**

- Evidenza: ios/Runner/AppDelegate.swift:247-257 invariato: read-modify-write su `watchSession.applicationContext["ackSessionIds"]` senza sincronizzazione; chiamato dal completion di invokeMethod (main, 175→219-233) e dall'errorHandler di sendMessage (225-229, coda WatchConnectivity). Nessuna potatura del set. Lato watch TransferManager.handleAck (Transfer/TransferManager.swift:77-86) itera l'intero array a ogni consegna e acknowledge su id sconosciuto è no-op (TransferOutbox.swift:59-65) — auto-riparazione confermata.
- Scenario: Due ack quasi simultanei (una sessione il cui `sendMessage` fallisce e finisce nell'errorHandler sulla coda WC, un'altra non reachable che chiama il fallback dal main thread) leggono lo stesso `applicationContext` e l'ultima scrittura sovrascrive l'altra: l'id perdente non raggiunge il watch in questo giro, che alla prossima riconnessione ritrasferisce inutilmente il payload gia' persistito (l'iPhone lo re-ingesta a vuoto e lo ri-acka). Batteria e banda sprecate, nessuna perdita dati.
- Fix: Marshalare sendAckViaApplicationContext su DispatchQueue.main.async (o una coda seriale dedicata `ackQueue`) e tenere il set pendente in UserDefaults app-owned invece di rileggerlo da applicationContext; limitare l'array agli ultimi 50 id (FIFO) prima di updateApplicationContext.

#### N135 · low · `ios/Runner/Base.lproj/LaunchScreen.storyboard:22`

**Launch screen bianco del template con LaunchImage 1×1 trasparente: flash bianco prima della UI dark**

- Evidenza: LaunchScreen.storyboard:22 `backgroundColor red=1 green=1 blue=1`; `LaunchImage.png` è 1×1 gray+alpha da 68 byte (default Flutter, README del template ancora presente in LaunchImage.imageset/). L'app usa `themeMode: ThemeMode.system` con `kiteDarkTheme` (main.dart:107-109) e sfondi `bgInk`.
- Scenario: All'avvio in dark mode: schermata bianca vuota per ~1s poi UI nera — percepito come sfarfallio/scarsa qualità in review e dagli utenti.
- Fix: Launch screen con colore di sfondo brand (bgInk / adattivo via named color nell'asset catalog) e logo Kite centrato; sostituire i 3 PNG LaunchImage.

#### N134 · low · `ios/Runner/Info.plist:4`

**Nessun PrivacyInfo.xcprivacy nei target Runner e KiteWatch: dichiarazioni dati raccolti/tracking assenti**

- Evidenza: `find . -name '*.xcprivacy'` → nessun file in ios/. Il codice Swift proprio non usa API required-reason (`grep UserDefaults|attributesOfItem|stat(|systemUptime|volumeAvailableCapacity ios/Runner ios/KiteWatch ios/KiteWatchCore` → 0), quindi ITMS-91053 oggi non scatta; i plugin (shared_preferences_foundation, image_picker_ios) portano il proprio manifest.
- Scenario: Il Privacy Report generato da Xcode risulta vuoto per i target dell'app; l'etichetta App Privacy in ASC (posizione precisa, Salute & Fitness, ID utente, email SIWA, foto, contenuti utente) va compilata a mano e resta senza riscontro nel bundle; se in futuro il codice nativo userà UserDefaults/file timestamp l'upload verrà rifiutato.
- Fix: Aggiungere `PrivacyInfo.xcprivacy` a Runner e KiteWatch con `NSPrivacyTracking=false`, `NSPrivacyCollectedDataTypes` coerenti con l'etichetta ASC e `NSPrivacyAccessedAPITypes` vuoto (o con i reason code se si aggiungono API).

#### N60 · low · `ios/Runner/Info.plist:27`

**ITSAppUsesNonExemptEncryption assente: ogni build caricata chiede la dichiarazione export compliance a mano**

- Evidenza: ios/Runner/Info.plist (righe 1-78) non contiene ITSAppUsesNonExemptEncryption; nessun INFOPLIST_KEY_ITSAppUsesNonExemptEncryption in ios/Runner.xcodeproj/project.pbxproj (grep INFOPLIST_KEY → solo Health/Location/Motion/WK*).
- Scenario: Upload TestFlight/App Store → build 'Missing Compliance', distribuzione bloccata finché non si risponde nel portale a ogni build.
- Fix: Aggiungere `<key>ITSAppUsesNonExemptEncryption</key><false/>` in Info.plist (solo HTTPS standard).

#### N241 · low · `ios/Runner/Info.plist:30`

**Purpose string NSHealthShareUsageDescription (Runner + watch) e copy onboarding step 4 dichiarano lettura HR mai richiesta (WorkoutController read: []); la stringa non è mostrata dalla sheet HealthKit, resta incoerenza metadati/copy**

- Evidenza: ios/Runner/Info.plist:29-30 e pbxproj:600/760/950 `NSHealthShareUsageDescription = 'Kite reads your heart rate…save it with your session'`. WorkoutController.swift:34-38 shareTypes = workout/heartRate/activeEnergy solo in scrittura; :44 `requestAuthorization(toShare: Self.shareTypes, read: [])`. TrackPoint (track_point.dart:1-7) e WatchPayload (watch_payload.dart:15-21) non hanno campo HR; grep -i 'heartRate|bpm' in lib/ e InSessionView.swift → nessuna lettura/visualizzazione. Onboarding step 4 (step4_permissions.dart:96-97) ripete 'reads heart rate'.
- Scenario: Il revisore confronta la purpose string con il comportamento (5.1.1(i): le stringhe devono descrivere in modo accurato l'uso): l'app dichiara lettura e conservazione di dati sanitari che non avviene → richiesta di chiarimento/rifiuto; l'utente EU crede che l'HR sia registrato con la sessione (informativa inesatta).
- Fix: Riscrivere NSHealthShareUsageDescription/NSHealthUpdateUsageDescription in coerenza col codice ('Kite salva le sessioni come allenamenti in Salute, con frequenza cardiaca e calorie rilevate dal Watch') o, se la lettura HR è voluta, aggiungere read type e campo `hrBpm` nel payload. Allineare il copy di step4_permissions.dart:95-97.

#### N132 · low · `ios/Runner/Info.plist:64`

**Landscape abilitato su iPhone senza lock in Dart: schermate pensate solo portrait ruotano e si rompono**

- Evidenza: Info.plist:64-69 `UISupportedInterfaceOrientations` include LandscapeLeft/Right; `grep -rn setPreferredOrientations|DeviceOrientation lib/` → 0 risultati; main.dart:19-46 non imposta alcun lock. UI dimensionata su 402px portrait (paywall_screen.dart:92, tolleranze overflow già note in audit 77/107).
- Scenario: Reviewer ruota l'iPhone su Onboarding/Session detail/Paywall → altezza ~375pt con footer sticky e griglie fisse → overflow/clipping visibili (2.1/4.0 qualità).
- Fix: Rimuovere le due voci Landscape da `UISupportedInterfaceOrientations` (o `SystemChrome.setPreferredOrientations([portraitUp])` in `main()`), mantenendo le 4 orientazioni iPad solo se si resta iPad-native.

#### N47 · low · `ios/Runner/Runner.entitlements:4`

**Infrastruttura notifiche assente (nessun aps-environment, nessuna libreria, toggle onboarding 'Notifications' mai collegato a permesso di sistema): prerequisito per alert vento fase 3, NON per push social (esclusi dalla copy prodotto)**

- Evidenza: Runner.entitlements:4-11 contiene solo applesignin e healthkit; pubspec.yaml non ha firebase_messaging/flutter_local_notifications; grep -ri 'firebase|notification' su lib/ → solo il toggle UI dell'onboarding (step4_permissions.dart:83-88, onboarding_flow.dart:63); nessuna tabella device_tokens nelle migrations.
- Scenario: Un rider commenta la sessione di un altro → nessuna notifica; il toggle 'Notifications' dell'onboarding non chiede mai il permesso di sistema (cfr. 70) e gli alert vento non hanno un canale di consegna.
- Fix: Aggiungere FCM (firebase_messaging) con capability Push + aps-environment, tabella `device_tokens(user_id, token, platform)`, Database Webhook/Edge Function su insert in comments/reactions/follows che invia via FCM HTTP v1; richiesta permesso reale dallo step 4.

### Dati, sync, auth

#### A8 · high · `lib/data/community/feed_providers.dart:85`

**Un errore di rete su blocked_users blocca il feed fino al riavvio: refresh() non recupera**

- Evidenza: lib/data/community/feed_providers.dart non modificato nel working tree (git status pulito per il file). :43-48 `blockedUserIdsProvider` è `FutureProvider` NON autoDispose; :85 `build()` fa `await ref.watch(blockedUserIdsProvider.future)`; :92-103 `refresh()` azzera `_cursor`, mette `AsyncValue.loading()` e a :98 fa `await ref.read(blockedUserIdsProvider.future)` senza alcun `invalidate`. Unico `ref.invalidate(blockedUserIdsProvider)` in tutto lib/ è :202 (`blockUserAndRefreshFeed`). lib/data/remote/auth_repository.dart:120-122 `userChanges` è `.distinct((p,n) => p?.id == n?.id)` → un TOKEN_REFRESHED non ricalcola nulla. UI: lib/ui/screens/feed/feed_screen.dart:91-93 `RefreshIndicator(onRefresh: refresh())`, :140-141 ramo `error` → `_FeedMessage(_kLoadErrorText)`. flutter_riverpod 2.6.1 (pubspec.lock:345-349): un FutureProvider fallito resta in cache finché non viene invalidato.
- Scenario: Rete instabile all'apertura della tab Feed: la query su `blocked_users` fallisce → feed in errore. Tornata la linea, ogni pull-to-refresh (il RefreshIndicator c'è, feed_screen.dart:91, e avvolge anche il ramo error) rilegge il future fallito in cache e ripropone l'errore. Il feed resta rotto per tutta la sessione.
- Fix: In `FeedPostsNotifier.refresh()` (feed_providers.dart:92-103) aggiungere `ref.invalidate(blockedUserIdsProvider);` prima della `read(...future)` a :98; in aggiunta rendere `blockedUserIdsProvider` (:43-48) tollerante: `try { return await repo.fetchBlockedUserIds(userId); } catch (_) { return const {}; }` così un errore sui blocchi non rende irreversibile lo stato del feed. Test: in test/ui/feed_test.dart far fallire `fetchBlockedUserIds` la prima volta e verificare che un pull-to-refresh successivo mostri i post.

#### A9 · high · `lib/data/community/spot_repository.dart:158`

**Errori transitori inghiottiti e messi in cache per sempre: mostrati come 'Spot non trovato' / 'nessun risultato' / '0 MEMBRI'**

- Evidenza: lib/data/community/spot_repository.dart:158-167 `spotInfoRealProvider` = `FutureProvider.family` non autoDispose con `catch (_) { return null; }`; :174-182 `spotSearchProvider` idem con `return const []`; :305-314 `spotGroupProvider` idem con `return null`; uniche invalidazioni :326 e :334 (solo spotGroupProvider dopo join/leave). `grep -rn 'autoDispose\|keepAlive' lib/` → nessuna dichiarazione (solo commenti 'non-autoDispose'). Consumatori invariati: lib/ui/screens/spot/spot_screen.dart:148 (ramo `error:` → `_kNotFoundText`, irraggiungibile perché il provider non lancia mai) e :150 (`spot == null` → 'Spot non trovato.'), :544-546 (`group?.memberCount ?? 0`, `group?.isMember ?? false`), lib/ui/screens/onboarding/step3_home_spot.dart:97-98 ('Nessuno spot trovato.' su lista vuota). Working tree: `git diff --stat` non tocca spot_repository.dart; il diff di step3_home_spot.dart cambia solo il bottone 'Continue without one'.
- Scenario: App aperta con connessione appena persa: `spotInfoRealProvider(homeSpotId)` fallisce → `null` in cache. Tornata la linea, ogni navigazione a /spot/<homeSpotId> continua a mostrare 'Spot non trovato.'. Idem in onboarding: cerca 'stagnone' offline → 'nessun risultato'; riconnesso, ridigitando esattamente 'stagnone' la family è già risolta e il messaggio resta.
- Fix: 1) Dichiarare `spotInfoRealProvider`, `spotSearchProvider`, `spotGroupProvider` come `FutureProvider.autoDispose.family` e rimuovere i `catch (_)` che collassano errore e assenza sullo stesso `null`/`[]` (lasciar propagare l'eccezione). 2) In spot_screen.dart:141-150 usare `spotAsync.when` con ramo `error` reale: messaggio 'Impossibile caricare lo spot' + bottone 'Riprova' che fa `ref.invalidate(spotInfoRealProvider(widget.spotId))`; riservare 'Spot non trovato.' al solo `data(null)`. 3) In `_GroupRow` (spot_screen.dart:544-546) distinguere loading/errore da 'nessun gruppo' (nascondere il conteggio o mostrare '—' invece di '0 MEMBRI' e non offrire 'Unisciti' finché lo stato non è noto). 4) In step3_home_spot.dart:88-99 gestire `resultsAsync.hasError` con messaggio 'Ricerca non riuscita. Riprova.' distinto da 'Nessuno spot trovato.'. Aggiornare test/data/spot_repository_test.dart e test/ui/onboarding_test.dart.

#### A11 · high · `lib/data/community/weather_providers.dart:124`

**Gli orari del forecast usano il fuso del telefono, non quello dello spot: ore e giorni sbagliati per ogni spot fuori dal fuso dell'utente**

- Evidenza: supabase/functions/weather/lib.ts:12-16 `NormalizedPayload` = `{fetchedAt, source, hourly}`: nessun campo fuso; :98-102 `localNaiveToUtcIso` converte in UTC con `utc_offset_seconds` e il commento :95-96 dichiara che il client 'fa i conti senza conoscere il fuso dello spot'. Client lib/data/community/weather_providers.dart:124 `DateTime.parse(row['time'] as String).toUtc().toLocal()` (fuso del dispositivo); da lì `_hourLabel` :180-181, bucket giornalieri :149-155 su `DateTime(nowLocal.year, ...)`, e `bestWindow` (lib/domain/weather_utils.dart:69, filtro 8-20 sulle label). Nessuna modifica nel working tree a questi file. Stesso difetto di audit 90 (duplicato a severità diversa).
- Scenario: Utente in Europe/Rome (UTC+2 in agosto) apre lo spot di Jericoacoara (UTC-3): il vento delle 14:00 locali brasiliane compare sotto l'etichetta 19:00; `bestWindow` filtra 08:00-20:00 di Roma, cioè le 03:00-15:00 brasiliane — include la notte allo spot ed esclude la termica pomeridiana; le ore di fine giornata del terzo giorno finiscono in `offset == 3` e vengono scartate dai bucket, mentre la tab TODAY mescola ore che allo spot appartengono a due giorni diversi.
- Fix: Server (lib.ts:105-117): aggiungere a ogni riga `localTime: t` (la stringa naive locale che Open-Meteo restituisce già con `timezone=auto`) e al payload `utcOffsetSeconds: data.utc_offset_seconds` e `timezone: data.timezone` (aggiungere `timezone: string` a `OpenMeteoResponse`); aggiornare `NormalizedHourly`/`NormalizedPayload` e lib_test.ts. Client: `WeatherApi.fetchHourly` restituisce anche l'offset; in `_map` costruire `local` da `DateTime.parse(row['localTime'])` (naive = ora di orologio dello spot) per label e bucket, tenere `DateTime.parse(row['time']).toUtc()` per il confronto 'now', e calcolare `nowAtSpot = _now().toUtc().add(Duration(seconds: utcOffsetSeconds))` per `today` e per il candidato 'Now'. Aggiornare test/data/weather_providers_test.dart (`_hourAtLocal` deve emettere anche `localTime`). Chiude insieme 11, 90 e — usando le ore locali per-riga di Open-Meteo, DST-aware — anche 109.

#### A10 · high · `lib/data/community/weather_providers.dart:202`

**Il meteo resta congelato per tutta la vita del processo: weatherProvider non è autoDispose e nessuno lo invalida**

- Evidenza: lib/data/community/weather_providers.dart:202-210 `weatherProvider` ancora `FutureProvider.family<WeatherSnapshot?, String>` non autoDispose con `catch (_) { return null; }`. `grep -rn 'invalidate(' lib/` → nessuna invalidazione di weatherProvider/weatherRepositoryProvider; `grep -rn RefreshIndicator lib/` → solo lib/ui/screens/feed/feed_screen.dart:91; lib/main.dart:92-94 `didChangeAppLifecycleState` chiama solo `_kickSync()`. TTL 15 min del repository (weather_providers.dart:95, :104-106) irraggiungibile per lo stesso spotId. Consumatori leggono `valueOrNull`: home_screen.dart:72-76, spot_screen.dart:152-153. Il diff non committato di home_screen.dart (righe 112-135) collassa solo la fascia spot senza home spot, non tocca il refresh. Backlog docs/notes/fase1b-vincoli-da-review.md:40 ancora aperto.
- Scenario: Due scenari, entrambi raggiungibili: (a) l'utente apre l'app alle 09:00 in spiaggia con 12 kt sull'home spot, la mette in background e la riapre alle 17:00 con il processo ancora vivo — vento «ora» e best window sono ancora quelli del mattino, nessun gesto nell'app li aggiorna; (b) la prima fetch fallisce perché la rete è assente, lo spot mostra «Meteo non disponibile» e continua a mostrarlo anche dopo che la connessione è tornata, finché l'utente non killa l'app.
- Fix: 1) `weatherProvider` → `FutureProvider.autoDispose.family` con `final link = ref.keepAlive(); Timer(const Duration(minutes: 15), link.close);` (allineato a `_ttl`) così ogni rientro in Home/Spot dopo la scadenza rifà la fetch. 2) In lib/main.dart:92-94 aggiungere `ref.invalidate(weatherProvider)` su `AppLifecycleState.resumed` accanto a `_kickSync()`. 3) Togliere il `catch (_) → null` (o loggarlo e rilanciare) e in home_screen.dart:72-76 / spot_screen.dart:152-153 distinguere `isLoading` (skeleton/'—') da `hasError` ('Meteo non disponibile' + tap 'Riprova' → `ref.invalidate(weatherProvider(id))`). 4) Aggiungere `RefreshIndicator` su Home e Spot (`SingleChildScrollView` già presente in spot_screen.dart) che invalida weather + spotInfo. Test: test/data/weather_providers_test.dart + widget test che verifica la rifetch dopo invalidate.

#### N140 · high · `lib/data/remote/auth_repository.dart:164`

**Nessuna funzione 'Elimina account' (App Store Review 5.1.1(v)): l'unica API account è signOut() e non esiste Edge Function né percorso server per cancellare auth.users e i file traccia**

- Evidenza: AuthRepository espone solo signInWithApple()/signOut() (auth_repository.dart:137-164); grep su lib/ e supabase/ per deleteUser/delete account/deleteAccount/delete_user: zero risultati; supabase/functions contiene solo `weather`; il client non può cancellare auth.users con anon key (serve service_role, mai nel client per vincolo). Lato DB: profiles→sessions→session_metrics cascadano (core.sql:3,41,57) ma gli oggetti in storage `tracks/<uid>/…` (core.sql:138-146) non vengono rimossi da alcun cascade e spot_groups.created_by senza ON DELETE blocca la delete (audit #82).
- Scenario: Utente crea account con Sign in with Apple, pubblica sessioni (traccia GPS gzip in Storage), poi vuole cancellare l'account: nessuna voce in Profile/Impostazioni (profile_screen.dart:319-352 _AccountRow senza azioni). Apple richiede dal 2022 la cancellazione in-app per ogni app con creazione account → rigetto in review; inoltre dati GPS personali restano sul server senza possibilità di cancellazione (GDPR).
- Fix: Edge Function `delete-account` (service_role lato server, JWT dell'utente verificato): cancella `storage.objects` in `tracks/<uid>/` e `avatars/<uid>/`, applica il fix FK di #82, poi `auth.admin.deleteUser(uid)`; client: riga 'Elimina account' in Profile con conferma, invoke della function, `signOut()`, reset dello stato sync locale (`syncStatus='local'`, `publishedAt=null`). Aggiungere anche la revoca del token Apple (`POST /auth/revoke`) richiesta da Apple per SIWA.

#### A12 · high · `lib/data/remote/supabase_providers.dart:88`

**Pausa auth (401) irreversibile senza cambio di user id: il worker di sync resta spento per tutta la vita del processo**

- Evidenza: lib/data/remote/auth_repository.dart:120-122: `userChanges` applica ancora `.distinct((previous, next) => previous?.id == next?.id)`. lib/data/remote/supabase_providers.dart:87-99: `syncResumeProvider` ascolta `authUserProvider` (alimentato da quello stream) ed è l'unico chiamante di `resumeAfterAuth()` (grep su lib/: solo supabase_providers.dart:93). lib/data/sync/sync_service.dart:70,89-91,192: `_authPaused` azzerato solo da `resumeAfterAuth`, `drainOnce` esce subito se paused; sync_service.dart:224-227 setta la pausa su SyncAuthException. lib/main.dart:98-100: `_kickSync` chiama solo `drainOnce()`, mai `resumeAfterAuth`. test/data/sync_resume_provider_test.dart:157 emette `signedIn` come PRIMA emissione dello stream (passa il distinct); nessun test con initialSession seguito da tokenRefreshed dello stesso id.
- Scenario: Utente loggato, sessione accodata mentre e offline. L'app resta in background oltre la scadenza del JWT (default Supabase 1h). Al ritorno in foreground `didChangeAppLifecycleState(resumed)` chiama `_kickSync()` -> `drainOnce()` -> `uploadTrack` con access token scaduto -> `StorageException` 401 (o `PostgrestException` con messaggio contenente 'jwt') -> `_guarded` (supabase_sync_api.dart:117-130) lo converte in `SyncAuthException` -> `_authPaused = true`. Subito dopo supabase_flutter rinnova il token da solo: l'evento `tokenRefreshed` porta lo stesso user id, `.distinct` lo scarta, `syncResumeProvider` non scatta. Da quel momento ogni foreground, ogni `publishSession` (il suo `_kick()` chiama `drainOnce()` che esce subito) e ogni kick di `main.dart` sono no-op silenziosi. La scheda sessione mostra 'In coda…' indefinitamente e l'unico rimedio non documentato e il force-quit dell'app.
- Fix: (1) In `main.dart._kickSync()` (main.dart:98-100) chiamare `sync.resumeAfterAuth()` prima di `drainOnce()` quando `ref.read(authUserProvider).valueOrNull != null`. (2) In `syncResumeProvider` ascoltare direttamente `AuthRepository`/`onAuthStateChange` (senza il `.distinct` di auth_repository.dart:120-122) filtrando su `tokenRefreshed`/`signedIn`/`initialSession` con sessione non nulla; in alternativa sostituire il bool `_authPaused` con `DateTime? _authPausedUntil` (~60 s) in SyncService. (3) Aggiungere a test/data/sync_resume_provider_test.dart un caso che emette `initialSession(user-1)` e poi `tokenRefreshed(user-1)` e pretende il re-drain.

#### A13 · high · `lib/data/session_dao.dart:20`

**Nessun percorso di scrittura per spotId/spotName/notes/feeling fuori dal seed di debug: la classifica per spot è sempre vuota**

- Evidenza: lib/data/session_dao.dart:20-40: `insertFullSession` unico writer (nessun update/`updateAnnotations`, grep lib/ test/). Chiamanti in lib/: lib/data/session_repository.dart:15-19 (non passa spotName/notes/spotId) e lib/dev/dev_seed.dart:46-51 dietro `if (!kDebugMode) return;` (dev_seed.dart:40). `spotId` mai scritto in lib/ (grep: solo db.dart:21/125, db.g.dart, lettura in sync_service.dart:280 → sync_api.dart:120). `SessionSummary` (lib/domain/session_summary.dart:3-7) non trasporta spot. `updateMeta` senza chiamanti (grep lib/: solo commento main.dart:53). lib/data/community/leaderboard_providers.dart:264-269 passa sempre `spotId: homeSpotId`; supabase/migrations/20260804115519_leaderboard.sql:128,145 filtra `lb.spot_key = coalesce(p_spot, '00000000-...')`. Fallback UI invariati: lib/ui/screens/history/history_screen.dart:774 `'Unnamed spot'`, lib/ui/screens/home/home_screen.dart:734 `'—'`.
- Scenario: Utente completa l'onboarding scegliendo 'Lo Stagnone' come spot di casa, registra e pubblica 10 sessioni dall'orologio. Apre Leaderboard: la riga selettore mostra correttamente 'Lo Stagnone' (`leaderboardSpotNameProvider` risolve il nome dal repository spot), ma la lista è sempre vuota per ogni periodo e ogni metrica, perché `get_leaderboard(p_spot: <uuid Lo Stagnone>)` non trova righe: tutte le sue sessioni sono state caricate con `spot_id NULL`. In parallelo Home e History mostrano '—' / 'Unnamed spot' come nome spot per ogni sessione e non esiste alcuna UI per correggerlo (nessun writer di spotName/notes/feeling collegato alle schermate).
- Fix: (1) Aggiungere a `SessionDao` un `updateAnnotations({id, spotId, spotName, notes, feeling})` e un editor in Session Detail (stesso punto in cui cablare `SyncService.updateMeta`); oppure risolvere lo spot all'ingest confrontando il primo TrackPoint con gli spot noti (`SpotRepository` oggi espone solo `searchByName`/`fetchById`, spot_repository.dart:42-45: serve una `nearby` lato API o un match locale su lat/lon degli spot cache). (2) Finché non esiste un writer, in `leaderboardProvider` (leaderboard_providers.dart:265-271) passare `spotId: null` (classifica globale già supportata dalla matview) o nascondere la riga spot, per non mostrare una classifica strutturalmente vuota.

#### N143 · high · `lib/data/sync/supabase_sync_api.dart:128`

**Un refresh token fallito per assenza di rete (AuthRetryableFetchException) viene riclassificato come SyncAuthException: un semplice drain offline con access token scaduto mette in pausa il worker, pausa che per #12 non si sblocca più**

- Evidenza: `_guarded` fa `on AuthException catch (e) { throw SyncAuthException(e.message); }` senza distinguere il sottotipo (supabase_sync_api.dart:128-129); `AuthRetryableFetchException extends AuthException` (gotrue-2.26.0/lib/src/types/auth_exception.dart:55) ed è lanciata su errori di rete (gotrue fetch.dart:46,53,204); supabase-2.14.0/lib/src/supabase_client.dart:262-281 `_getAccessToken` chiama `refreshSession()` prima di ogni request se il token è scaduto e fa `rethrow` quando il refresh fallisce e il token è realmente scaduto; `_processEntry` mette `_authPaused = true` (sync_service.dart:224-227); jwt_expiry = 3600 (supabase/config.toml); la ripresa dipende da un cambio di user id (auth_repository.dart:122 `.distinct` su id, supabase_providers.dart:88-98).
- Scenario: Rider riapre l'app allo spot dopo >1h (token scaduto), niente segnale, tocca 'Pubblica sessione': il refresh fallisce → SyncAuthException → worker in pausa. Tornato a casa il token si rinnova (evento tokenRefreshed con lo stesso id, filtrato), ogni drainOnce esce alla riga 192: la sessione resta 'In coda…' fino a un force-quit dell'app. Scenario quotidiano, non di bordo.
- Fix: In `_guarded`: `on AuthRetryableFetchException { rethrow; }` (→ backoff) prima del catch generico; trattare come auth solo `AuthSessionMissingException`, `statusCode == '401'`/`PGRST301`; aggiungere `on SocketException/ClientException → rethrow` esplicito. Test unitario (chiude anche #43) che costruisce AuthRetryableFetchException e verifica che NON produca SyncAuthException. Applicare comunque il fix di #12.

#### A35 · medium · `lib/data/community/feed_providers.dart:94`

**Pull-to-refresh sostituisce il feed già caricato con spinner e, se fallisce, con un errore**

- Evidenza: feed_providers.dart:92-103 `refresh()`: :93 `_cursor = null;` :94 `state = const AsyncValue.loading();` (nessun `copyWithPrevious`), poi :95 `state = await AsyncValue.guard(...)` che su errore sostituisce lo stato con `AsyncError`. feed_screen.dart:135-141 `feedAsync.when(loading: spinner centrale, error: _FeedMessage(_kLoadErrorText), data: ...)` senza `skipLoadingOnRefresh`/`skipError`: durante il refresh la lista sparisce, su errore resta solo il messaggio.
- Scenario: L'utente ha caricato 40 post (prima pagina + "Carica altri"), entra in una zona senza campo e fa pull-to-refresh: i 40 post spariscono e resta "Non è stato possibile caricare il feed.", con la paginazione da rifare da capo.
- Fix: In `refresh()` usare `state = const AsyncValue<FeedPostsState>.loading().copyWithPrevious(state);` e in caso di errore ripristinare il valore precedente (`final prev = state.valueOrNull; final next = await AsyncValue.guard(...); state = next.hasError && prev != null ? AsyncError(next.error!, next.stackTrace!).copyWithPrevious(AsyncData(prev)) : next;`). In feed_screen.dart:135 passare `skipLoadingOnRefresh: true` (default) e `skipError: true` quando `feedAsync.hasValue`, mostrando l'errore via SnackBar dal `onRefresh`. Ripristinare `_cursor` solo dopo un refresh riuscito.

#### A34 · medium · `lib/data/community/feed_providers.dart:156`

**Contatori like/commenti divergenti tra card del feed e post detail**

- Evidenza: feed_providers.dart:156-166 `toggleReaction` invalida solo `feedPostProvider(sessionId)` (:165); :173-180 `addFeedComment` invalida `postCommentsProvider` e `feedPostProvider` (:178-179). `feedPostsProvider` (:130-132) è `AsyncNotifierProvider` non autoDispose e non viene mai invalidato da queste mutazioni (unico invalidate :203). `FeedPostsNotifier` non ha alcun metodo `patchPost` (grep su lib/: nessuna occorrenza). La card mostra proprio quei contatori: feed_screen.dart:766 `'$sendItGlyph ${post.sendItCount}'`, :771 `'◻ ${post.commentCount}'`.
- Scenario: Post con '42 SEND IT': l'utente lo apre, tocca SEND IT, il detail passa a 43. Torna al feed: la card mostra ancora 42 (idem il contatore commenti dopo aver commentato), a tempo indefinito.
- Fix: Aggiungere a `FeedPostsNotifier` (feed_providers.dart:66-128) `void patchPost(String sessionId, {int sendItDelta = 0, int commentDelta = 0})` che, se `state.valueOrNull` contiene il post, sostituisce la `FeedPost` con una copia aggiornata (serve un `copyWith` o costruttore completo in lib/domain/community_models.dart). Chiamarlo da `toggleReaction` (:165, delta ±1 in base a `currentlyReacted`) e da `addFeedComment` (:178, +1). Non usare `ref.invalidate(feedPostsProvider)` che perderebbe le pagine caricate. Test widget: apri post, SEND IT, torna al feed, la card mostra il contatore aggiornato.

#### A33 · medium · `lib/data/community/feed_providers.dart:220`

**Callback realtime invoca ref.invalidate su un WidgetRef già disposto (StateError non gestito)**

- Evidenza: feed_providers.dart:216 `subscribePostRealtime(WidgetRef ref, String sessionId)` cattura il WidgetRef dello State; :220-223 `onChange` chiama `ref.invalidate(feedPostProvider(sessionId))` e `ref.invalidate(postCommentsProvider(sessionId))`; :251-253 la callback di unsubscribe fa solo `unawaited(client.removeChannel(channel))`, nessun flag disposed. lib/ui/screens/feed/post_detail_screen.dart:81 subscribe in `initState`, :86 unsubscribe in `dispose`. flutter_riverpod-2.6.1/lib/src/consumer.dart:548-551 `_assertNotDisposed()` lancia `StateError('Cannot use "ref" after the widget was disposed.')` e :630-633 `invalidate()` la chiama. realtime_client-2.11.0/lib/src/realtime_channel.dart:964-1000 `trigger()` non controlla `_state == leaving` e invoca i binding `postgres_changes`; realtime_client.dart:461-504 `onConnMessage` chiama `channel.trigger` senza try/catch attorno. Finestra di corsa confermata invariata.
- Scenario: L'utente tocca SEND IT (insert su `reactions`) e subito dopo torna indietro: il broadcast dell'INSERT arriva mentre il phx_leave è ancora in volo, `onChange` chiama `ref.invalidate(feedPostProvider(...))` su un ref disposto e viene lanciato 'Cannot use "ref" after the widget was disposed.' come errore non gestito nell'handler del websocket.
- Fix: In `subscribePostRealtime` (feed_providers.dart:216-254) aggiungere `var disposed = false;`, in `onChange` fare `if (disposed) return;`, e nella callback restituita (:251) settare `disposed = true` prima di `removeChannel`. In alternativa firmare la funzione con `ProviderContainer container` (`ProviderScope.containerOf(context, listen: false)` da post_detail_screen.dart:81) e invalidare via container. Test unitario sul flag disposed con un fake channel non necessario: basta un test che chiami la callback e poi `onChange` senza eccezione.

#### N0 · medium · `lib/data/community/feed_repository.dart:172`

**Tutte le implementazioni reali Supabase*Api (feed, profile, spot, spot-group, leaderboard, weather) hanno zero test: le stringhe PostgREST non sono mai verificate**

- Evidenza: feed_repository.dart:172-175 `_kFeedSelect` con hint `profiles!sessions_user_id_fkey!inner` e :195 filtro `.or('started_at.lt.$ts,and(started_at.eq.$ts,id.lt.$id)')`; profile_repository.dart:190 `.count(CountOption.exact).eq(...)`; spot_repository.dart:235-262; leaderboard_providers.dart:96-121 `rpc('get_leaderboard'...)`; weather_providers.dart:35-39 `functions.invoke`. In test/ ogni suite usa Fake*Api (feed_repository_test.dart:12, spot_repository_test.dart:8, leaderboard_providers_test.dart:8, weather_providers_test.dart:7, profile_repository_test.dart:9). Il commit 18a573a («feed ambiguo (300)») documenta che l'embed ambiguo PGRST201 è stato scoperto solo live.
- Scenario: Una modifica alla select/or/rpc (nome colonna, hint FK, formato timestamp del cursore) passa 360 test verdi e rompe feed/leaderboard/meteo in produzione, come già successo con l'HTTP 300.
- Fix: Contract test per ogni Supabase*Api costruendo `SupabaseClient(url, key, httpClient: MockClient(...))` (package http) e asserendo path/query/headers (es. `select=`, `or=`, `order=`, `Prefer: resolution=ignore-duplicates`, body rpc `p_spot: null`). In aggiunta una suite integration opzionale (`flutter test --dart-define=SUPABASE_URL=http://127.0.0.1:54321 ...` tag `integration`) contro `supabase start` locale con seed di 2 profili/sessioni che esegua davvero fetchFeedPage/fetchComments/get_leaderboard.

#### C0 · medium · `lib/data/community/feed_repository.dart:186`

**Il Feed community mostra anche le sessioni PRIVATE dell'utente: fetchFeedPage non filtra la visibilità e la RLS `sessions_select_own` restituisce ogni riga propria**

- Evidenza: feed_repository.dart:186-201 `fetchFeedPage` = `from('sessions').select(_kFeedSelect)` + order/limit, nessun filtro `visibility`; il commento a :83-85 dice esplicitamente «RLS is the visibility filter (own + public + followers)». supabase/migrations/20260804121955_core_hardening.sql:14-15 `sessions_select_own ... using (user_id = auth.uid())` senza condizione su visibility. `FeedRepository.fetchFeed` (feed_repository.dart:304-323) applica solo il filtro blocked. In feed_screen.dart/post_detail_screen.dart nessun riferimento a `visibility`/proprietario (grep 'private|visibility|isOwn' → 0 hit) — la card non distingue un post proprio privato da uno pubblico.
- Scenario: Rider pubblica una sessione scegliendo «Privata» (default del selettore, audit #23). Apre il tab Feed («social stream of other riders' sessions», ui-spec 5.1): la propria sessione privata compare come post fra quelli pubblici, con contatori SEND IT/commenti e menu ⋯; l'utente deduce che sia visibile a tutti (o pubblica commenti su un post che nessun altro vedrà). Con `followers` idem. Non esiste alcun badge «Privata/Solo tu».
- Fix: In `fetchFeedPage` escludere le proprie righe non pubbliche: `.or('visibility.eq.public,visibility.eq.followers,user_id.neq.<me>')` (o filtro client in `fetchFeed` su `row['user_id']==me && visibility!='public'`), oppure mostrarle con badge visibilità esplicito («Solo tu» / «Follower») e senza azioni social; aggiungere test in test/ui/feed_test.dart con una riga propria `visibility: 'private'`.

#### A36 · medium · `lib/data/community/leaderboard_providers.dart:247`

**Leaderboard forzata su 'wing' per chi ha scelto 'Both', senza selettore sport né spot**

- Evidenza: lib/data/community/leaderboard_providers.dart:247-250: `leaderboardSportProvider` è ancora `declared == 'kite' ? Sport.kite : Sport.wing` ('both'/unset → wing). lib/ui/screens/leaderboard/leaderboard_screen.dart:15-19 dichiara esplicitamente 'no sport selector'; `_SpotSelectorRow` (leaderboard_screen.dart:164-207) è un `Container` con testo 'CHANGE ›' (riga 195) senza InkWell/onTap (grep onTap nel file: solo BackChevron riga 121).
- Scenario: Rider che in onboarding sceglie 'Both' e in pratica fa kite apre le Leaderboards: vede la classifica wing, la propria card 'You' vuota o assente perché non ha metriche wing, e nessun controllo per passare a kite. Tocca 'CHANGE ›' accanto allo spot: nessuna reazione.
- Fix: Aggiungere un toggle KITE/WING nella leaderboard (default = sport dichiarato; per 'both' aprire sullo sport con sessioni locali effettive, derivabile da `sessionsStreamProvider`) e includere lo sport nella `LeaderboardQuery` (leaderboard_providers.dart:226-238). Cablare 'CHANGE ›' su `spotSearchProvider`/`searchByName` esistente con uno stato locale di spot selezionato che sovrascrive `homeSpotIdProvider`, oppure rimuovere l'affordance finché non è cablata.

#### N259 · medium · `lib/data/community/leaderboard_providers.dart:256`

**Leaderboard mai invalidata lato client: family non autoDispose senza refresh/timer, classifica resta quella del primo fetch per tutta la vita del processo nonostante la nota 'aggiornata ogni ora'**

- Evidenza: `leaderboardProvider` è `FutureProvider.family<LeaderboardPage, LeaderboardQuery>` non autoDispose (leaderboard_providers.dart:256-272), keyed su 3 periodi × 5 metriche = 15 istanze possibili, ognuna trattenuta dal `ProviderContainer` per la vita del processo; `grep -rn 'invalidate(leaderboard' lib` → nessun risultato. Lo schermo non ha RefreshIndicator (leaderboard_screen.dart:106-158) e mostra la nota 'Solo sessioni pubbliche · aggiornata ogni ora' (56) mentre il server rinfresca la matview ogni ora (`cron.schedule('refresh-leaderboard', '17 * * * *')`, supabase/migrations/20260804115519_leaderboard.sql:111-112). Anche `leaderboardSpotNameProvider` (277-284) è cache permanente.
- Scenario: Rider apre la classifica al mattino, pubblica una sessione con nuovo PB, torna in classifica nel pomeriggio: vede ancora i dati del mattino (nessun cambio di posizione, You card ferma) finché non uccide l'app; stesso per i 15 combo period/metric già visitati.
- Fix: Dichiarare `FutureProvider.autoDispose.family` con `ref.keepAlive()` a scadenza (es. `Timer(5 min, link.close)`), aggiungere `RefreshIndicator` sullo schermo e `ref.invalidate(leaderboardProvider)` su `AppLifecycleState.resumed` (main.dart:92) e dopo un publish riuscito.

#### N238 · medium · `lib/data/community/profile_repository.dart:291`

**L'avatar pubblico conserva EXIF/GPS della foto originale: compressAvatarBytes clona l'exif e encodeJpg lo riscrive nel bucket `avatars` pubblico (requestFullMetadata:false da solo non basta su PHPicker)**

- Evidenza: profile_screen.dart:514 `ImagePicker().pickImage(source: ImageSource.gallery)` senza `requestFullMetadata: false` (default true, image_picker_platform_interface image_options.dart:18). image_picker_ios 0.8.13+6 FLTImagePickerPlugin.m:149 chiede il permesso Foto e a :574-577 recupera il PHAsset; FLTImagePickerPhotoAssetUtil.m `saveImageWithOriginalImageData` estrae i metadati e li reincorpora nel file (`imageFromImage:withMetaData`, FLTImagePickerMetaDataUtil.m:52-68). Poi compressAvatarBytes (profile_repository.dart:265-298): image 4.9.1 `decodeImage` → _jpeg_quantize_io.dart getImageFromJpeg `..exif = ExifData.from(jpeg.exif)` (azzera solo orientation), `copyResize` → `Image.fromResized` clona `_exif` (image.dart:116), `encodeJpg` → jpeg_encoder.dart:61 `_writeExif(fp, image.exif)` che scrive anche l'IFD GPS (exif_data.dart:130,175-176). Upload su bucket `avatars` pubblico (core.sql:138) con `avatars_read` per tutti (core.sql:139) e URL pubblico esposto in `profiles.avatar_url`.
- Scenario: Rider sceglie come avatar un selfie scattato a casa con geotag attivo; il JPEG caricato a `avatars/<uid>/avatar.jpg` contiene lat/lon della sua abitazione; chiunque scarichi l'URL pubblico (feed, leaderboard, REST anon) legge le coordinate con un qualsiasi lettore EXIF.
- Fix: In `_pickAvatar` passare `requestFullMetadata: false` (niente permesso Foto, niente metadati); in `compressAvatarBytes` azzerare i metadati prima della codifica: `resized.exif = ExifData();` (o `encodeJpg` su un'immagine senza exif). Aggiungere test che decodifica l'output e asserisce `exif.isEmpty`. Rimuovere `NSPhotoLibraryUsageDescription` se non più necessaria.

#### A37 · medium · `lib/data/community/profile_repository.dart:583`

**Dopo follow/unfollow il contatore FOLLOWING del follower resta fermo**

- Evidenza: lib/data/community/profile_repository.dart:574-585: `toggleFollowAction` invalida solo `miniProfileProvider(targetUserId)` e `profileCountsProvider(targetUserId)` (righe 583-584). `ProfileRepository.counts` (393-397) calcola anche `following` via `countFollowing`. `profileCountsProvider` (506-514) è `FutureProvider.family` non autoDispose. lib/ui/screens/profile/profile_screen.dart:375 legge `profileCountsProvider(userId)` con l'id del follower (passato da riga 198 `authUser.id`): entry mai invalidata.
- Scenario: L'utente ha FOLLOWING 7, apre la mini-profile sheet di un rider dal feed e tocca 'Segui'. Tornando alla tab Profilo, FOLLOWING mostra ancora 7 invece di 8, fino al riavvio dell'app.
- Fix: In `toggleFollowAction` (profile_repository.dart:583-584) aggiungere `ref.invalidate(profileCountsProvider(userId));` e `ref.invalidate(miniProfileProvider(userId));` per l'id del follower.

#### A38 · medium · `lib/data/community/weather_providers.dart:122`

**Parsing meteo null-unsafe: un singolo valore mancante annulla l'intero forecast (e resta congelato)**

- Evidenza: lib/data/community/weather_providers.dart:120-129 list-comprehension con cast rigidi `DateTime.parse(row['time'] as String)`, `(row['windKn'] as num)`, `(row['gustKn'] as num)`, `(row['dirDeg'] as num)`: una riga con `null` lancia TypeError e abbatte l'intera lista; l'eccezione risale a :205-209 `catch (_) { return null; }`. Server supabase/functions/weather/lib.ts:109-115 mappa posizionalmente senza controlli di null/lunghezza. Nessuna modifica nel working tree.
- Scenario: Open-Meteo restituisce `null` per `wind_gusts_10m` a un'ora qualsiasi: il client lancia 'type Null is not a subtype of type num', `weatherProvider` cattura e ritorna `null`, Home e Spot mostrano 'Meteo non disponibile' per tutte le 72 ore fino al riavvio dell'app, pur essendo valido il 99% dei dati.
- Fix: In `_map` (weather_providers.dart:120-129) sostituire la comprehension con un ciclo che fa `final Object? t = row['time']; final Object? w = row['windKn']; ...; if (t is! String || w is! num || g is! num || d is! num) continue;` e `DateTime.tryParse`; se dopo il filtro `local` è vuoto restituire null. Aggiungere test in test/data/weather_providers_test.dart con una riga a `gustKn: null` che verifica snapshot non nullo con 1 ora in meno. Lato server vedi audit 81.

#### N49 · medium · `lib/data/community/weather_providers.dart:202`

**Alert vento (fase 3 approvata) assenti: onboarding promette 'Wind alerts for your spot' ma il toggle non è persistito, nessuna soglia utente, nessun job schedulato, nessun canale push**

- Evidenza: weather_providers.dart:202 `weatherProvider` è l'unico consumo del meteo, on-demand; grep -ri 'wind alert|windAlert|alertThreshold' su lib/ → solo il copy dell'onboarding (step4_permissions.dart:85 'Wind alerts for your spot'); l'unico cron server è refresh-leaderboard (leaderboard.sql:111); nessuna tabella di alert nelle migrations.
- Scenario: Rider attiva le notifiche in onboarding aspettandosi 'Wind alerts for your spot' → non riceverà mai nulla.
- Fix: Tabella `wind_alerts(user_id, spot_id, min_kn, dirs[], enabled)`, pg_cron ogni ora che confronta forecast (weather_cache/Open-Meteo) con le soglie e accoda push (dipende dal finding FCM), sheet impostazioni alert in Spot/Profilo; gate premium secondo spec §9.

#### C3 · medium · `lib/data/mock/mock_data.dart:633`

**Copy Paywall/Profilo in contraddizione con le decisioni di prodotto: «GPX export» elencato fra le feature GRATIS mentre spec §3/§9 lo pone nel premium; prezzo annuale 39 €/−35%/trial 14 gg invece dei 34,99 €/anno decisi**

- Evidenza: mock_data.dart:626-634 `mockPaywallFreeFeatures = ['Jumps','Height','Airtime','Foil time','Speed','Full history','GPX export']` reso in paywall_screen.dart:271 sotto «Tracking stays free. Forever.»; mock_data.dart:618-621 `monthlyPriceEur: 4.99, yearlyPriceEur: 39, yearlyDiscountPct: 35, trialDays: 14`; mock_data.dart:564-570 Profilo «Kite Pro · ACTIVE · RENEWS 12 SEP · 39€/YR». Spec :46 «premium = AI coach, trend avanzati, spot intelligence, export GPX» e :139 «Premium ~34,99€/anno o 4,99€/mese»; BRIEF: prezzi 34,99 €/anno, 4,99 €/mese. La ui-spec 11.1 (docs/design/ui-spec.md:287) ha trascritto il mockup con GPX free: la contraddizione mockup↔spec non è mai stata risolta.
- Scenario: Fase 3 collega StoreKit mantenendo questo copy: il paywall promette «GPX export» gratis mentre l'export viene venduto come premium (idx 240) → violazione data-honesty e Guideline 3.1.1/2.3.1 (funzionalità promesse non corrispondenti); prezzo mostrato 39 € vs prodotto ASC a 34,99 €; «Try Pro free for 14 days» senza introductory offer configurata → rifiuto in review o reclami.
- Fix: Decisione founder: GPX export gratis o premium (aggiornare spec o copy). Allineare `PaywallPricing` ai prodotti reali (34,99/4,99) e, quando arriva StoreKit, leggere prezzi/trial da `ProductDetails` localizzati invece di costanti; rimuovere il trial dal copy finché non esiste un'offerta introduttiva; aggiornare test/ui/profile_paywall_test.dart.

#### N262 · medium · `lib/data/session_dao.dart:36`

**Traccia GPS 1Hz salvata come JSON testuale a piena precisione (~1,3-1,5 MB/3h) senza gzip né downsampling; watchSessions rilegge tutti i blob a ogni emissione**

- Evidenza: `insertFullSession` salva `trackJson: jsonEncode(cleanedTrack.map((p) => p.toJson()).toList())` (session_dao.dart:36) in una colonna `text()` (db.dart:17); `TrackPoint.toJson` emette 6 campi con `lat`/`lon`/`speedMs` a piena precisione e chiavi `accuracyM`/`baroAltM` anche quando null (track_point.dart:27-34). Campionamento GPS 1Hz (spec §4 riga 72; LocationProvider.swift:43-50 emette un fix per callback) → 10.800 punti per 3h. Misura probe: sessione zigzag 3h → trackJson 1.338.123 B; payload watch (`WatchPayload.toJson`, con imu 1/s) 1.744.905 B per 10.920 punti; gzip della stessa traccia 122 KB (×11). `SELECT *` di `watchSessions` (vedi #39) e `sessionById` rileggono questi blob integralmente.
- Scenario: Rider con 100 sessioni in un anno: DB locale ~130 MB (incluso nel backup iCloud), ogni emissione dello stream trasferisce ~130 MB di stringhe dall'isolate DB a quello UI, ogni trasferimento watch→iPhone sposta 1,7 MB via WatchConnectivity per una traccia che compressa pesa 120 KB.
- Fix: Ridurre precisione a 6 decimali per lat/lon (≈11 cm) e 2 per speed, omettere chiavi null, e salvare la traccia come BLOB gzip (`blob()` + `gzip.encode` già usato in sync_service.dart:268) o downsampled; lato watch inviare il payload gzip (WCSession transferFile accetta qualunque file) e decomprimere in `drainInbox`/Dart.

#### A39 · medium · `lib/data/session_dao.dart:49`

**watchSessions() rilegge il blob trackJson di ogni sessione a ogni emissione, pur non essendo mai usato dai consumatori**

- Evidenza: lib/data/session_dao.dart:49-51: `watchSessions()` è ancora `select(sessions)..orderBy(...)).watch()` (SELECT * incluso `track_json`). lib/data/session_providers.dart:65-77: `SessionListItem.fromRow` non legge `trackJson`; lib/data/session_providers.dart:82-87 `sessionsStreamProvider` mappa ogni emissione con quel factory. Nessun indice su `started_at` (db.dart non dichiara Index).
- Scenario: Utente con uno storico maturo (30-50 sessioni lunghe, decine di MB di track_json). Ogni apertura della Home e ogni tap su 'Pubblica sessione' fa rileggere e trasferire sul main isolate l'intero contenuto di `track_json` di tutte le sessioni — dati che nessun consumatore dello stream legge — con jank e pressione GC crescenti man mano che lo storico cresce, fino a rischio OOM su dispositivi entry-level.
- Fix: Sostituire `select(sessions)` in `watchSessions()` con `selectOnly(sessions)..addColumns([id, sport, startedAt, durationS, spotName, metricsJson, visibility, syncStatus, publishedAt])` e mappare direttamente a `SessionListItem` (spostando il factory a lavorare su `TypedResult`), lasciando `sessionById` a SELECT *. Opzionale: `@TableIndex` su `started_at`.

#### A40 · medium · `lib/data/session_providers.dart:149`

**sessionDetailProvider è una family senza autoDispose: la traccia decodificata di ogni sessione aperta resta in memoria finché l'app vive**

- Evidenza: lib/data/session_providers.dart:149-167: `sessionDetailProvider` è ancora `FutureProvider.family<SessionDetail?, String>` senza `.autoDispose`; decodifica l'intera `track` (135-137). Nessun `ref.invalidate(sessionDetailProvider(...))` in lib/ (grep: usi solo in home_screen.dart:90, session_detail_screen.dart:66, jump_replay_screen.dart:272). lib/ui/screens/home/home_screen.dart:88-92: la Home lo osserva per l'ultima sessione solo per estrarre `track`.
- Scenario: Utente scorre lo storico e apre in sequenza 15-20 sessioni: ogni tap crea una entry di family che decodifica e trattiene per sempre la traccia completa (~0,5-1,5 MB di heap Dart ciascuna, secondo la durata). Tornando indietro nulla viene rilasciato, il processo cresce monotonicamente per tutta la vita dell'app e diventa un candidato privilegiato alla terminazione in background su dispositivi con poca RAM, perdendo lo stato di navigazione. In più la Home paga a ogni avvio una decodifica sincrona sul main isolate di ~11k punti per una thumbnail di 88 px.
- Fix: Dichiarare `FutureProvider.autoDispose.family` (eventualmente con `ref.keepAlive()` temporizzato per il back immediato tra Session Detail e Jump Replay). Per la Home esporre un provider dedicato che legge solo `trackJson` dell'ultima sessione e lo sottocampiona per la thumbnail, invece di riusare `sessionDetailProvider`.

#### A41 · medium · `lib/data/session_providers.dart:446`

**thirtyDayStatsProvider congela DateTime.now() in un Provider non-autoDispose: la tile '30 DAYS' resta bloccata su una finestra temporale vecchia**

- Evidenza: lib/data/session_providers.dart:441-448: `thirtyDayStatsProvider` è un `Provider` sincrono non autoDispose che legge `DateTime.now()` nel corpo (riga 446) e dipende solo da `sessionsStreamProvider`. Nessun `clockProvider`/`todayProvider`/`nowProvider` in lib/ (grep vuoto). lib/ui/screens/home/home_screen.dart:62 calcola `now` a ogni build della Home mentre riga 83 consuma il valore memoizzato del provider; main.dart:92-94 intercetta `resumed` ma non invalida nulla.
- Scenario: Utente apre l'app il 1° del mese: la tile mostra '14 SESSIONS · 31 H ON WATER'. Lascia l'app in background (processo vivo, caso comune su iOS) e la riapre due settimane dopo senza aver registrato né pubblicato nulla: la tile continua a mostrare 14 sessioni e 31 h, benché metà di quelle sessioni sia ormai fuori dalla finestra dei 30 giorni, e la Home rinfresca nel frattempo l'etichetta relativa dell'ultima sessione ('15 DAYS AGO'), rendendo l'incoerenza visibile. Il numero corretto compare solo dopo la prima nuova scrittura sulla tabella `sessions`.
- Fix: Introdurre un `todayProvider` (data locale) invalidato in `main.dart.didChangeAppLifecycleState(resumed)` e/o al cambio giorno, e far osservare quel provider a `thirtyDayStatsProvider` via `ref.watch` al posto di `DateTime.now()`; usare lo stesso provider per `now` in HomeScreen per coerenza.

#### N45 · medium · `lib/data/session_repository.dart:12`

**Condizioni meteo mai salvate per sessione: `sessions.conditions` resta null e il quad condizioni in Session Detail mostra "—" per sempre (Diario Must: condizioni)**

- Evidenza: ingestWatchPayload (session_repository.dart:12-21) salva solo summary/metrics/track; la tabella Drift Sessions (db.dart:9-55) non ha una colonna condizioni; RemoteSession.toJson (sync_api.dart:116-128) non invia `conditions` pur esistendo `sessions.conditions jsonb` (core.sql:49); session_detail_screen.dart:11-20 documenta il quad wind/gust/dir/temp come placeholder e riga 275 mostra la nota 'Conditions logging arrives with forecast sync.'
- Scenario: Il rider apre la sessione di ieri per capire con che vento ha fatto il PB → tutte le condizioni sono '—'; il Coach non può correlare prestazioni e vento (input richiesto dalla spec §7).
- Fix: Colonna `conditionsJson` in Sessions (schema v3 + migration), snapshot al momento dell'ingest (lat/lon del primo fix → WeatherRepository/edge `weather` con ora della sessione, con retry quando torna la rete), invio in RemoteSession e visualizzazione reale nel quad.

#### A42 · medium · `lib/data/session_repository.dart:13`

**Ingest del payload watch (decode + motore metriche + encode) sincrono sull'isolate UI**

- Evidenza: lib/platform/watch_sync.dart:25-42: handler del MethodChannel fa `jsonDecode(call.arguments as String)` (28) e `await onPayload?.call(decoded)` (30) sull'isolate UI. lib/data/session_repository.dart:12-21: `WatchPayload.fromJson` + `analyzeSession` + `insertFullSession` (che fa due `jsonEncode`, session_dao.dart:35-36) senza isolate. grep `compute(`/`Isolate.run`/`Isolate.spawn` su lib/: zero occorrenze. ios/Runner/AppDelegate.swift:153-176: `drainInbox` invoca `sessionPayload` per ogni file in ciclo.
- Scenario: Sessione di 4h a 1 Hz ≈ 14.400 TrackPoint + 14.400 ImuWindow ≈ qualche MB di JSON. All'apertura dell'app il drain consegna il file e l'isolate UI si blocca per l'intera pipeline (decode + analisi + re-encode), con un picco di memoria che tiene insieme stringa grezza, Map decodificata, oggetti, traccia pulita e JSON re-encodato. Con più sessioni recuperate dopo un crash del watch, `drainInbox` le consegna in fila e i blocchi si sommano.
- Fix: In `SessionRepository.ingestWatchPayload` spostare `WatchPayload.fromJson` + `analyzeSession` + i due `jsonEncode` in `Isolate.run` (o `compute` nel layer platform, dove Flutter è già importato), restituendo al main isolate solo le stringhe già serializzate da passare a un nuovo `insertFullSessionEncoded`. L'ack resta post-persistenza.

#### A43 · medium · `lib/data/sync/supabase_sync_api.dart:122`

**Zero test su SupabaseSyncApi: l'euristica auth-vs-retry non è coperta**

- Evidenza: lib/data/sync/supabase_sync_api.dart:117-131: `_guarded` classifica ancora con `e.code == '401' || e.message.toLowerCase().contains('jwt')` (riga 121), commento 'Known heuristic, not a guarantee' (104-116). grep `supabase_sync_api` su test/: nessun file; listing test/data/ non contiene `supabase_sync_api_test.dart`; test/data/sync_service_test.dart e sync_resume_provider_test.dart usano fake `SyncApi` che lanciano `SyncAuthException` già confezionata (sync_resume_provider_test.dart:82).
- Scenario: Due modi di sbagliare, entrambi silenziosi. (a) Un errore permanente 42501 (violazione RLS) il cui messaggio contenga 'jwt' verrebbe classificato come auth → il worker si mette in pausa e nessuna sessione viene più pubblicata fino a un nuovo sign-in. (b) Un JWT scaduto la cui risposta PostgREST porti un `code` diverso da '401' e un messaggio senza la parola 'jwt' non viene riconosciuto → l'entry va in backoff e ritenta all'infinito senza che `resumeAfterAuth` sia mai invocato.
- Fix: Aggiungere `test/data/supabase_sync_api_test.dart` che esercita `_guarded` (renderlo `@visibleForTesting` o testare via un `SupabaseClient` con `http.MockClient`) costruendo `PostgrestException(code: 'PGRST301', message: 'JWT expired')`, `PostgrestException(code: '42501', message: 'permission denied ... jwt')`, `StorageException(statusCode: '401')` e `AuthException`, asserendo la classificazione; valutare di stringere l'euristica a codici noti (`PGRST301`, `PGRST303`) invece del match su 'jwt'.

#### N141 · medium · `lib/data/sync/sync_api.dart:21`

**Manca 'pull own sessions': dopo reinstall o migrazione senza backup iOS lo storico locale resta vuoto anche se sessions/session_metrics/tracks esistono sul server (rinvio documentato da fase 2, mai implementato)**

- Evidenza: L'interfaccia SyncApi (sync_api.dart:21-63) ha solo metodi di scrittura (upsert*/uploadTrack/updateSessionMeta); SessionDao (session_dao.dart:20-51) ha solo insertFullSession/allSessions/sessionById/watchSessions; grep `from('sessions')` in lib/: solo feed_repository.dart:186,207 (feed, select limitato a metriche denormalizzate); grep `.download(`/`from('tracks')`: zero. `track_ref` viene scritto (sync_service.dart:311) ma mai letto. docs/notes/fase1b-vincoli-da-review.md elenca esplicitamente '"Pull own sessions" (ripopolare il locale dopo reinstall) … fuori scope fase 2'. Il watch cancella il payload dopo l'ack (TransferOutbox.swift:59-65), quindi non esiste altra copia.
- Scenario: Rider con 40 sessioni pubblicate cambia iPhone senza ripristino da backup (o disinstalla/reinstalla): al login lo storico, i PB, le statistiche 30 giorni e il gear sono vuoti; il server ha sessions+session_metrics+tracks ma l'app non ha alcun codice per scaricarli. Il feed mostra ancora le sue sessioni pubblicate ma il dettaglio locale non esiste. 'Zero perdita dati' (spec §8) non è soddisfatto per il caso reinstall.
- Fix: Aggiungere a SyncApi `fetchOwnSessions(userId)` (sessions + session_metrics(metrics, metrics_version, track_ref, track_version) where user_id = uid) e `downloadTrack(trackRef)`; `SyncService.pullOwnSessions()` invocato da syncResumeProvider al sign-in e al primo avvio: per ogni id assente in locale, gunzip della traccia, `insertFullSession` con visibility/publishedAt/clientUpdatedAt/`syncStatus='synced'` dal server, controllo di `metrics.v`/track_version. Test con FakeSyncApi che simula un DB locale vuoto.

#### A44 · medium · `lib/data/sync/sync_service.dart:233`

**Outbox senza limite di tentativi né dead-letter: una pubblicazione che fallisce sempre resta 'In coda…' per sempre e l'errore non è leggibile da nessuna parte**

- Evidenza: lib/data/sync/sync_service.dart:233-248: `_scheduleRetry` incrementa `attempts` e riprogramma con backoff cap 300 s senza soglia di abbandono; nessun `kMaxAttempts`/stato `'failed'` in lib/ (grep vuoto). lib/data/sync/outbox_dao.dart:40-44: `dueEntries` restituisce l'entry per sempre una volta scaduto `nextRetryAt`. `lastError`/`attempts` mai letti in lib/ui/ (grep vuoto). lib/ui/screens/session/session_detail_screen.dart:1521-1542: CTA 'Pubblica sessione' solo per `syncStatus == 'local'`, altrimenti `_SyncStatusRow` (1551-1572) che conosce solo 'In coda…'/'Pubblicata'. sync_service.dart:112-114: `publishSession` no-op se già `queued`. `OutboxDao.pendingFor` (outbox_dao.dart:30-35) ancora presente e senza chiamanti.
- Scenario: Utente pubblica una sessione e il backend la rifiuta per un motivo permanente (violazione RLS, vincolo su una colonna, quota Storage esaurita, `spot_id` inesistente lato server). L'eccezione non è una `SyncAuthException`, quindi finisce nel ramo backoff. Da lì in poi, per sempre: Session Detail mostra 'In coda…' senza spiegazione, la sessione non compare mai nel feed né nella classifica, l'app ritenta ogni ~5 minuti a ogni avvio e a ogni resume consumando batteria e rete, e l'utente non ha alcun modo di vedere l'errore, riprovare deliberatamente o riportare la sessione a 'local' per ripubblicarla con un'altra visibilità.
- Fix: In `_scheduleRetry` introdurre `kMaxAttempts` (es. 8): superato, rimuovere l'entry e portare `sessions.syncStatus` a `'failed'` conservando `lastError` (nuova colonna o riuso di `notes` no: aggiungere `sync_error` in una migrazione v3). Esporre `lastError`/`attempts` via un provider (query su `sync_outbox` per `refId`) e far rendere a `_SyncStatusRow` uno stato errore con azione 'Riprova' che rimette l'entry in coda o riporta la riga a `'local'`. Rimuovere `OutboxDao.pendingFor`.

#### N142 · medium · `lib/data/sync/sync_service.dart:260`

**Outbox e Sessions senza owner: _publish/_pushMeta usano l'utente loggato al drain, non chi ha pubblicato — con il signOut di fase 3 le sessioni in coda di A verrebbero caricate a nome di B**

- Evidenza: Sessions (db.dart:9-55) non ha alcuna colonna owner/user id; `_publish` legge `_currentUserId()` a drain time (sync_service.dart:260-262, 270, 277) via `ref.read(authUserProvider)` live (supabase_providers.dart:71); `publishSession` (sync_service.dart:107-134) non salva chi ha pubblicato; `_pushMeta` idem (:356-358). `publishSession` esce se `syncStatus == 'synced'` (:112) e la UI mostra 'Pubblicata' per qualunque riga synced (session_detail_screen.dart:1542) indipendentemente dall'account. Nessun reset locale su sign-out (signOut senza call site, #18; nessun listener su user null in syncResumeProvider :88-90).
- Scenario: A pubblica offline 3 sessioni (in coda); A esce (quando #18 sarà implementato) o il telefono passa a B che fa login: il drain carica tracce in `tracks/<B>/…` e `sessions.user_id = B` → le sessioni GPS di A compaiono nel feed/leaderboard a nome di B. Inoltre B vede in History tutte le sessioni locali di A, con badge 'Pubblicata' su quelle già sincronizzate da A, senza poterle ripubblicare né distinguere.
- Fix: Catturare l'owner nella transazione di `publishSession` (colonna `publishedByUserId` su Sessions, o `userId` sull'entry outbox) e in `_publish`/`_pushMeta` usare quello: se `current != publishedBy` lanciare SyncAuthException (resta in coda finché non torna quell'account) e mostrare 'Pubblicata con un altro account'. Definire la policy di sign-out (le sessioni tracciate restano del device; le righe synced di un altro owner vengono mostrate come locali/non ripubblicabili). Test: enqueue con user-1, drain con user-2 → nessun upload.

#### N191 · medium · `lib/main.dart:19`

**Nessun Sentry (spec §4.4), nessun handler globale di errori, zero logging e 17 `catch (_)` muti: errori non fatali invisibili in produzione**

- Evidenza: lib/main.dart:19-46 non installa runZonedGuarded, FlutterError.onError né PlatformDispatcher.instance.onError (grep su lib/ vuoto); grep sentry|crashlytics|firebase in pubspec.yaml e lib/ vuoto; spec docs/superpowers/specs/2026-08-03-kite-app-design.md:102 'Sentry (free tier): telemetria errori'; grep debugPrint(|print(|log( in lib/ = zero call site; 17 catch (_) muti: report_block_sheet.dart:110,155; mini_profile_sheet.dart:107; login_sheet.dart:79; profile_screen.dart:520,551; post_detail_screen.dart:98; spot_screen.dart:521,533; jump_replay_screen.dart:242; weather_providers.dart:207; profile_repository.dart:273,499,511; spot_repository.dart:164,179,311. docs/notes/fase1b-vincoli-da-review.md:46 lo ammette ('catch (_) bare sistemico... aggiungere almeno logging'). ios/ExportOptions-AdHoc.plist:24-25 uploadSymbols=false.
- Scenario: Al field test un payload watch o una risposta Supabase inattesa lancia TypeError -> l'app mostra 'Meteo non disponibile' / 'Spot non trovato' / retry generico o crasha: nessuno stack trace, nessun log, nessun report; il bug non è riproducibile né diagnosticabile.
- Fix: Aggiungere sentry_flutter (free tier) con dsn via --dart-define, wrappare runApp in SentryFlutter.init + runZonedGuarded, impostare FlutterError.onError e PlatformDispatcher.onError; introdurre un logger (package:logging) e sostituire ogni catch (_) con catch (e, st) che logga/riporta; uploadSymbols=true e dSYM verso Sentry.

#### A46 · medium · `lib/main.dart:23`

**Build release senza --dart-define: backend spento in silenzio e copy fuorviante nel login sheet**

- Evidenza: Parte processo mitigata: nuovo scripts/deploy_adhoc.sh:65-71 muore in preflight se manca .env.app o le due chiavi, e :126-130 passa `--dart-define-from-file`; DEPLOY.md:109-111 documenta il rischio offline-only. Parte codice invariata: lib/main.dart:23-30 (`git diff lib/main.dart` vuoto) parte offline-only senza alcun guard (grep kReleaseMode in lib/ → solo dev_seed.dart:40); lib/ui/foundation/widgets/login_sheet.dart:26-28 `_kOfflineExplainer` 'Serve una connessione per accedere' e :114/:131 `offline = repo == null` dipende solo dalla config compile-time; docs/notes/dev-setup.md:12 documenta ancora solo `flutter run`. Il percorso Xcode > Archive / `flutter build ipa` manuale resta esposto (ios/Flutter/Generated.xcconfig:11 riusa i DART_DEFINES dell'ultima build).
- Scenario: Il dev archivia con Xcode (Product > Archive) o esegue 'flutter build ipa --release' senza --dart-define-from-file=.env.app e carica su TestFlight. Build sana all'apparenza, zero crash e zero log: i tester vedono feed e leaderboard vuoti, nessun meteo, e al tap su 'Continua con Apple' la sheet non mostra nemmeno il bottone, solo 'Serve una connessione per accedere' pur essendo online.
- Fix: 1) lib/main.dart: `assert`/StateError o schermata di errore quando `kReleaseMode && !SupabaseEnv.configured` (oppure banner visibile 'Backend non configurato in questa build'). 2) login_sheet.dart: separare la copy 'backend non configurato' da 'offline' (oggi la seconda è falsa: non c'è alcun check di rete). 3) dev-setup.md: aggiungere il comando di release e il rimando a DEPLOY.md/scripts/deploy_adhoc.sh, avvisando di non archiviare da Xcode senza rigenerare Generated.xcconfig.

#### N177 · medium · `lib/main.dart:34`

**Il seed di debug (Lo Stagnone, PB 8.42 M, Punta San Teodoro) resta nel DB 'kite' condiviso con la release: un device passato da debug a build Ad Hoc mostra e può pubblicare 4 sessioni finte**

- Evidenza: main.dart:31 `KiteDb(driftDatabase(name: 'kite'))` stesso nome in ogni build; :34 `await seedDevDataIfEmpty(db)`. dev_seed.dart:40 `if (!kDebugMode) return;` (non gira in release, ma non rimuove nulla); :41-42 seed solo se DB vuoto; :134-183 sessioni id 'dev-seed-wing-pb' (8.42 M, 'Lo Stagnone'), 'dev-seed-kite-1' ('Punta San Teodoro'), ecc. supabase/migrations/20260804113544_core.sql:40 `sessions.id text … char_length between 8 and 64` → gli id 'dev-seed-*' sono pubblicabili; sync_service.dart non filtra alcun prefisso. DEPLOY.md: nessuna istruzione di disinstallare/wipe prima dell'Ad Hoc (grep uninstall/disinstall/debug → nulla di pertinente).
- Scenario: Founder fa `flutter run` (debug) sul suo iPhone → DB seedato; poi installa la build Ad Hoc con lo stesso bundle id: Home mostra 'LO STAGNONE · 2H21 · 8.42 M PB', Profilo PB 8.42, History 4 sessioni mai fatte; se tocca 'Pubblica' su una di esse finisce nel feed e nella leaderboard pubblica (`leaderboard_mv` su visibility='public') con un salto inventato.
- Fix: In `main()` fuori da kDebugMode: `DELETE FROM sessions WHERE id LIKE 'dev-seed-%'` (+ gear 'dev-seed-gear-%') prima di runApp; in alternativa usare `driftDatabase(name: kDebugMode ? 'kite-dev' : 'kite')`. Difesa in profondità: `SyncService.publishSession` rifiuta id con prefisso 'dev-seed-'. Aggiungere a DEPLOY.md il passo 'disinstalla la build debug prima del field test'.

#### N144 · medium · `lib/main.dart:92`

**Nessun retry a foreground: il backoff programma nextRetryAt ma nessun timer né listener di connettività richiama drainOnce — la coda riparte solo a start/resume/enqueue/sign-in**

- Evidenza: Trigger di drain: main.dart:69-70 (post-frame), :92-94 (solo AppLifecycleState.resumed), sync_service.dart:174-181 (_kick dopo enqueue), supabase_providers.dart:97 (sign-in). La libreria dichiara 'no real Timer/Future.delayed anywhere' (sync_service.dart:6-9); grep `Timer(`/`Timer.periodic`/`connectivity` in lib/: unico Timer è il debounce di step3_home_spot.dart:76; nessun package connectivity in pubspec.yaml. `_scheduleRetry` (:233-248) rinvia di 10s…300s ma nessuno legge la scadenza.
- Scenario: Pubblicazione con segnale intermittente: primo tentativo fallisce, nextRetryAt = +10s; l'utente resta nell'app a guardare il dettaglio sessione o il feed per 20 minuti: nessun nuovo tentativo, 'In coda…' fisso. Riparte solo quando manda l'app in background e la riapre.
- Fix: Fuori da SyncService (che resta puro): in `_KiteAppState` (o un piccolo `SyncScheduler`) dopo ogni drainOnce leggere il minimo `nextRetryAt` dall'outbox e armare un `Timer` che richiami drainOnce; cancellarlo su pause/dispose. Opzionale: `connectivity_plus.onConnectivityChanged` → drainOnce. Test con clock iniettato.

#### A47 · medium · `lib/main.dart:105`

**Nessuna localizzazione: UI mista inglese/italiano e riga 'Lingua' senza effetto**

- Evidenza: `find . -name '*.arb'` → nessun file; lib/l10n e l10n.yaml assenti; pubspec.yaml:30-50 senza flutter_localizations/intl. lib/main.dart:105-111 `MaterialApp.router` solo title/theme/darkTheme/themeMode/routerConfig. lib/data/providers.dart:71-72 `locale`/`setLocale`: `setLocale` non ha alcun call site (grep lib/). lib/ui/screens/profile/profile_screen.dart:127 `_localeLabel` e :796-797 riga 'Lingua / Language' senza azione. Copy mista: login_sheet.dart:18-30 in italiano, profilo/home in inglese.
- Scenario: Utente italiano apre l'app: onboarding e profilo sono in inglese, feed, sheet di login e sezione di pubblicazione in italiano. In Settings legge 'Lingua / Language: ITALIANO', prova a toccarla per cambiarla e la riga non reagisce; anche se reagisse, nulla nell'app leggerebbe quella preferenza.
- Fix: Aggiungere flutter_localizations + intl, l10n.yaml e lib/l10n/app_it.arb + app_en.arb; estrarre le stringhe hardcoded (login sheet, feed, pubblicazione, onboarding, home, history, gear, profile, spot, coach); in main.dart impostare `localizationsDelegates`, `supportedLocales: [Locale('it'), Locale('en')]` e `locale: prefs.locale == null ? null : Locale(prefs.locale!)` leggendo un provider che si invalida su `setLocale`; collegare la riga 'Lingua' del profilo a un selettore che chiama `setLocale`. Decisione founder: IT+EN dal lancio → Must.

#### N278 · medium · `lib/main.dart:105`

**Nessuna gestione del text scaling di sistema: zero `MediaQuery.textScaler`, nessun clamp e nessun test; header di History/Leaderboard/Feed vanno in overflow a 2x**

- Evidenza: Grep in lib/ di `textScaler|textScaleFactor|withClampedTextScaling`: 0 risultati; main.dart:105-111 `MaterialApp.router` senza `builder`. Grep in test/ di `MediaQuery|textScaler`: 0. Row senza Flexible con testo a larghezza intrinseca: history_screen.dart:443-466 (Column titolo+caption '214 SESSIONS · 31 H ON WATER' 10px accanto a `_FilterButton` 48px: ≈168px a 1x, 336px a 2x su 287 disponibili); leaderboard_screen.dart:119-125 (`Text('Leaderboards', titleLg 25px)` non Flexible: ≈165+60px, a 2x ≈390 > 335); feed_screen.dart:105-116 (`Row(spaceBetween, [Text('Feed'), KiteFilterRow(Wrap)])`: il Wrap non è Flexible, a 2x ≈376 > 335). La spec budgetta già +35% per IT (ui-spec.md:96), che si somma allo scaling.
- Scenario: Utente con 'Testo più grande' AX2 (≈2x) apre History: la caption sessioni/ore sfora sotto il bottone filtro; in Leaderboards il titolo esce dal bordo; in Feed i chip SPOT/FOLLOWING escono a destra. Con IT attivo (+35%) lo stesso accade già a ~1.5x.
- Fix: 1) In `MaterialApp.router` aggiungere `builder: (ctx, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.6, child: child!)` come rete di sicurezza; 2) rendere Flexible/ellipsis i titoli e le caption degli header citati; 3) aggiungere un test parametrico che pompa Home/History/Leaderboard/Feed/Session Detail con `MediaQuery(data: MediaQueryData(textScaler: TextScaler.linear(2.0)))` a 375×667 e asserisce nessun overflow.

#### N209 · medium · `lib/platform/watch_sync.dart:16`

**Build Android priva di qualsiasi sorgente sessioni (ingest solo via MethodChannel iOS): decisione di prodotto necessaria prima della fase Play Store, non blocca App Store**

- Evidenza: lib/platform/watch_sync.dart:16 `MethodChannel('kite/watch_sync')` è l'unico produttore di sessioni; lib/main.dart:33 lo registra; lib/data/session_repository.dart:12 `ingestWatchPayload` è l'unico write path. Il lato nativo esiste solo in ios/Runner/AppDelegate.swift:78 (`FlutterMethodChannel(name: "kite/watch_sync"...)`). android/app/src/main/kotlin/com/enzocorsiero/kite/MainActivity.kt:5 è `class MainActivity : FlutterActivity()` vuota, nessun plugin di location/sensori in pubspec.yaml:30-50, nessun permesso location in android/app/src/main/AndroidManifest.xml:2. Empty state home_screen.dart:669 e history_screen.dart:516: 'No sessions yet — your first ride will land here'. Spec §3 Must: 'Tracking watch-only' (docs/superpowers/specs/2026-08-03-kite-app-design.md:39); nessuna decisione documentata su come Android ottiene sessioni.
- Scenario: Utente Android installa l'app, completa l'onboarding (che promette 'Works with Apple Watch alone', step1_sport.dart:121) → Home/History/Stats/Gear restano vuoti per sempre; Feed/Leaderboard visibili ma senza login utilizzabile (vedi finding SIWA). L'app non può svolgere la funzione Must del prodotto.
- Fix: Decisione di prodotto prima della fase Android: (a) tracking da telefono (geolocator + foreground service `location` + ACCESS_FINE_LOCATION/FOREGROUND_SERVICE_LOCATION + barometro via sensors_plus) riusando `analyzeSession`, oppure (b) Android come 'companion/viewer' con copy esplicito negli empty state e onboarding ('Il tracking richiede Apple Watch'), oppure (c) Wear OS. In ogni caso rimuovere dalla build Android le promesse Watch/Health.

#### A88 · low · `lib/data/community/feed_providers.dart:107`

**Un loadMore in volo sovrascrive il risultato di un refresh concluso (refresh silenziosamente perso)**

- Evidenza: feed_providers.dart:107-127 `loadMore()`: :108 `final current = state.valueOrNull;` catturato prima degli await (:114 blocked, :115-119 fetchFeed), :121-123 scrive `AsyncData(FeedPostsState(posts: [...current.posts, ...page.posts], ...))` senza rileggere lo stato. `refresh()` (:92-103) non consulta `_loadingMore` né incrementa alcun contatore di generazione: un refresh completato durante un loadMore in volo viene sovrascritto dal risultato di quest'ultimo.
- Scenario: L'utente tocca 'Carica altri' e, mentre la richiesta è in volo, fa pull-to-refresh. Nel frattempo è stato pubblicato un post nuovo: il refresh mostra la pagina 1 aggiornata, poi ~200ms dopo il loadMore rimpiazza lo stato con la vecchia pagina 1 (senza il post nuovo) + pagina 2. Il pull-to-refresh sembra non aver fatto nulla.
- Fix: Aggiungere `int _generation = 0;` al notifier, incrementarlo in `refresh()` (:92) e in `build()`; in `loadMore()` catturare `final gen = _generation;` prima degli await e dopo la fetch fare `if (gen != _generation) return;` prima di scrivere lo stato (:121). In alternativa serializzare `refresh` e `loadMore` con un unico `Completer` lock. Test unitario con `FakeFeedApi` a latenza controllata.

#### N260 · low · `lib/data/community/feed_providers.dart:138`

**feedPost/postComments/miniProfile/profileCounts family senza autoDispose e mai invalidati al riaprire: post e mini-profili riaperti mostrano contatori/commenti stantii**

- Evidenza: `feedPostProvider` e `postCommentsProvider` sono `FutureProvider.family` non autoDispose keyed su sessionId (feed_providers.dart:138-149); `profileCountsProvider` e `miniProfileProvider` idem keyed su userId (profile_repository.dart:506-514, 527-538). Le uniche invalidazioni sono legate a mutazioni proprie (toggleReaction 165, addFeedComment 178-179, toggleFollowAction 583-584) o al realtime del post aperto: `miniProfileProvider(userId)` di un altro rider non viene mai rinfrescato (i suoi follower/following restano quelli della prima apertura), e ogni `PostDetail` + `List<Comment>` (potenzialmente 1000 righe, vedi fetchComments) resta vivo nel container dopo il pop dello schermo.
- Scenario: Sessione d'uso lunga: 80 post aperti e 40 profili toccati → 80 PostDetail + 80 liste commenti + 40 MiniProfileData trattenuti fino al kill dell'app; riaprendo il mini profilo di un rider seguito da altri, i contatori restano fermi al valore visto ore prima.
- Fix: Rendere `.autoDispose` le quattro family (con `ref.keepAlive()` temporizzato di pochi minuti per il back immediato), così il pop dello schermo libera memoria e la riapertura rifetcha; invalidare `miniProfileProvider`/`profileCountsProvider` all'apertura del sheet.

#### N297 · low · `lib/data/community/feed_providers.dart:165`

**toggleReaction/addFeedComment invalidano tramite WidgetRef dopo un await: se il rider esce dal post durante la richiesta, StateError (inghiottita per la reazione, non gestita per il commento) e cache del post non aggiornata**

- Evidenza: feed_providers.dart:156-166 `toggleReaction(WidgetRef ref, ...)`: :164 `await repo.toggleReaction(...)` poi :165 `ref.invalidate(feedPostProvider(sessionId))`; :173-180 `addFeedComment(WidgetRef ref, ...)`: :177 `await repo.addComment(...)` poi :178-179 due `ref.invalidate`. flutter_riverpod-2.6.1 consumer.dart:630-633 `invalidate` chiama `_assertNotDisposed` (:548-551) che lancia `StateError` se `!context.mounted`. Chiamanti: post_detail_screen.dart:91-107 `_handleSendIt` ha `catch (_)` (:98) → errore inghiottito ma invalidate mai eseguita, quindi `feedPostProvider` (non autoDispose, :138) resta con `reacted` e conteggio vecchi; :109-124 `_handleSend` cattura solo `FeedValidationException` (:119) → la StateError diventa eccezione async non gestita.
- Scenario: Rider tocca SEND IT e torna indietro subito (rete lenta). La reazione viene scritta sul server; al ritorno della risposta `ref.invalidate` lancia StateError perché il widget è smontato: nel caso reazione l'errore è ignorato e riaprendo il post si vede lo stato non reagito con il conteggio vecchio; nel caso commento resta un'eccezione non gestita nel log.
- Fix: Firmare `toggleReaction`/`addFeedComment` con `Ref`/`ProviderContainer` invece di `WidgetRef` (in post_detail_screen leggere una volta `ProviderScope.containerOf(context, listen: false)` e passarlo), oppure prima delle `invalidate` controllare `if (!ref.context.mounted) return;`. In `_handleSend` (post_detail_screen.dart:115-123) aggiungere un `catch (_)` generico con toast, come già fatto in `_handleSendIt` (copre anche #62).

#### N121 · low · `lib/data/community/feed_providers.dart:200`

**Con il nuovo trigger che recide le follow al blocco, il mini-profilo resta su 'FOLLOWING' e il tentativo di ri-follow viene rifiutato dalla RLS con un toast che invita a riprovare**

- Evidenza: integrity_hardening.sql:99-102 cancella le follow in entrambe le direzioni all'insert su blocked_users; :112-121 la nuova follows_own rifiuta l'insert verso un utente bloccato. Lato client blockUserAndRefreshFeed (feed_providers.dart:200-204) invalida solo blockedUserIdsProvider e feedPostsProvider, non miniProfileProvider/profileCountsProvider (invalidati solo da toggleFollowAction, profile_repository.dart:587-588). follow() (profile_repository.dart:210-214) gestisce solo 23505; mini_profile_sheet.dart:106-116 mostra 'Aggiornamento non riuscito. Riprova.' per ogni altro errore.
- Scenario: Utente A segue B, lo blocca dal mini-profilo: il bottone resta FOLLOWING e i contatori invariati; tocca FOLLOWING → unfollow no-op → FOLLOW → 42501 RLS → toast 'Riprova' su un'azione che non può mai riuscire.
- Fix: In blockUserAndRefreshFeed invalidare anche miniProfileProvider(targetUserId) e profileCountsProvider(targetUserId) (e quelli dell'utente corrente); nascondere/disabilitare FOLLOW per gli utenti in blockedUserIdsProvider; mappare 42501 su un messaggio dedicato.

#### N11 · low · `lib/data/community/feed_providers.dart:216`

**subscribePostRealtime non è testabile: usa SupabaseClient direttamente e in ogni test è un no-op**

- Evidenza: feed_providers.dart:216-218 `final SupabaseClient? client = ref.read(supabaseClientProvider); if (client == null) return () {};` — in tutta la suite `supabaseClientProvider` è null (supabase_env_test.dart:5-11), quindi le righe :220-253 (canale, filtri, callback con `ref.invalidate`, removeChannel) non vengono mai eseguite.
- Scenario: Il bug #33 (callback su WidgetRef già disposto) e qualunque regressione nel nome canale/filtro `session_id` non hanno copertura.
- Fix: Introdurre `abstract interface class PostRealtimeApi { VoidCallback subscribe(String sessionId, void Function() onChange); }` con impl Supabase e provider overridabile; il callback deve controllare `ref.mounted`/usare un `ProviderSubscription`. Test: fake che memorizza il callback, lo invoca dopo dispose del widget → nessuna eccezione; prima del dispose → provider invalidati.

#### N258 · low · `lib/data/community/feed_providers.dart:220`

**Realtime del post: ogni evento su reactions/comments scarta il payload e riscarica post (2 richieste) + lista commenti intera senza debounce (3 richieste/evento/viewer loggato)**

- Evidenza: `subscribePostRealtime` registra `onChange` su `PostgresChangeEvent.all` per `comments` e `reactions` (feed_providers.dart:225-249); `onChange` fa `ref.invalidate(feedPostProvider(sessionId))` e `ref.invalidate(postCommentsProvider(sessionId))` (220-223). `feedPostProvider` riscarica la riga con `_kFeedSelect` (5 embed, feed_repository.dart:172-175, 205-212) + `fetchReactedSessionIds` (335-339); `postCommentsProvider` riscarica tutti i commenti (nessun limite, 214-222). Il payload dell'evento (`PostgresChangePayload`, con `newRecord`/`oldRecord`) non viene usato per aggiornare lo stato in loco.
- Scenario: Post virale con 60 reazioni/minuto e 20 viewer aperti: 60×2×20 = 2.400 richieste/minuto verso PostgREST solo per contatori, con download ripetuto dell'intera lista commenti; egress e rate del free tier bruciati, UI che lampeggia (provider in loading a ogni invalidate).
- Fix: Usare il payload dell'evento: su `reactions` INSERT/DELETE aggiornare `sendItCount`/`reacted` in loco (patch dello stato); su `comments` INSERT appendere il nuovo record (serve `profiles` join: fare una singola fetch della sola riga nuova per id) invece di ricaricare tutto; debounce (es. 500 ms) delle invalidazioni residue.

#### N257 · low · `lib/data/community/feed_repository.dart:214`

**fetchComments senza limit/paginazione e lista non lazy: ogni evento realtime rifetcha tutti i commenti; oltre max_rows=1000 troncamento silenzioso**

- Evidenza: `SupabaseFeedApi.fetchComments` esegue `from('comments').select(...).eq('session_id', id).order('created_at')` senza `.limit`/`.range` (feed_repository.dart:214-222; gli unici `.limit` del layer community sono a feed_repository.dart:200 e spot_repository.dart:62). `post_detail_screen.dart` monta tutti i commenti con un `for` in `Column` dentro `SingleChildScrollView` (245-269) e mostra `comments.length` come contatore (239, 243). `supabase/config.toml:18` `max_rows = 1000` (default PostgREST anche in hosted): la risposta viene tagliata a 1000 righe senza alcun segnale al client.
- Scenario: Post con 1.500 commenti: apertura scarica 1000 righe (embed profili incluso), costruisce 1000 `_CommentRow` in un frame, mostra '1000 comments' invece di 1500 e i commenti più recenti (ordinamento asc) non compaiono mai; ogni evento realtime rifà lo stesso download completo.
- Fix: Paginare i commenti con keyset su `(created_at, id)` e `.limit(50)` (più recenti prima o 'Carica altri' in fondo), rendere la lista lazy (`SliverList.builder`) e prendere il contatore da `comments(count)` del post (già nel select del feed) invece di `comments.length`.

#### N23 · low · `lib/data/community/feed_repository.dart:379`

**Messaggi utente in italiano dentro le eccezioni del data layer (feed/profile/auth/sync) mostrati verbatim nei toast/inline: da sostituire con codici tipizzati prima della l10n (sotto-voce di audit #47)**

- Evidenza: feed_repository.dart:379 `FeedValidationException('Il commento deve avere tra 1 e 500 caratteri.')`, :384 'Linguaggio non consentito.'; profile_repository.dart:350 'Nome utente non valido — 3-20 caratteri, minuscole/numeri/underscore.', :356 'Nome già in uso', :358 'Non consentito', :409 'Segnalazione non valida.'; auth_repository.dart:153 'Apple non ha restituito un identity token.'; sync_service.dart:262 e :358 'Non autenticato.'. Consumo in UI: post_detail_screen.dart:120 `_showToast(context, e.message)`, profile_screen.dart:519 e :550 `_error = e.message`. feed_repository.dart:494-497 esplicita che data/ non dipende da ui/, quindi AppLocalizations non è raggiungibile da qui.
- Scenario: Utente EN scrive un commento di 600 caratteri: toast 'Il commento deve avere tra 1 e 500 caratteri.'; sceglie uno username già preso: 'Nome già in uso' nel foglio 'Modifica profilo' in inglese.
- Fix: Sostituire il messaggio con un codice tipizzato (`enum FeedError {commentLength, moderated}`, `ProfileError {usernameFormat, usernameTaken, usernameRejected, invalidReport}`, `AuthError.noIdentityToken`) nell'eccezione; in UI una funzione `l10n.errorText(code)` che mappa il codice alla chiave ARB. Aggiornare i test che asseriscono il testo (post_detail/profile).

#### N270 · low · `lib/data/community/feed_repository.dart:390`

**avatar_url selezionato nel feed e in get_leaderboard ma mai parsato/renderizzato: cerchi vuoti in feed, post detail, commenti e classifica (commenti non lo selezionano affatto)**

- Evidenza: `_kFeedSelect` include `profiles!...(username,display_name,avatar_url)` (feed_repository.dart:173) e `get_leaderboard` restituisce `avatar_url` (20260804115519_leaderboard.sql:120), ma `_parsePost` (390-421) e `_parseEntry` (leaderboard_providers.dart:194-209) non leggono il campo e `FeedPost`/`LeaderboardEntry` non hanno un avatarUrl (community_models.dart:27-46, 236-260). Le UI disegnano `Container(shape: circle, color: bgRaised)` vuoti: feed_screen.dart:374-382, post_detail_screen.dart:322-331 e 721-725 (commenti), leaderboard_screen.dart:293-301 e 467-471. Le uniche `Image.network` (profile_screen.dart:468, mini_profile_sheet.dart:251) non passano `cacheWidth`/`cacheHeight`: il JPEG 512px caricato dall'utente viene decodificato a 512×512 (~1 MB RGBA) per cerchi da 40-72 px.
- Scenario: L'utente carica un avatar dal profilo e non lo rivede mai nel feed, nei commenti o in classifica; l'egress per `avatar_url` è pagato a ogni pagina del feed senza beneficio.
- Fix: Aggiungere `avatarUrl` a `FeedPost`/`Comment`/`LeaderboardEntry`, popolarlo nei parser e renderizzarlo con un widget avatar condiviso che usa `Image.network(url, cacheWidth: (size*dpr).round())` (o `ResizeImage`) con placeholder e `errorBuilder`; oppure smettere di selezionare `avatar_url` finché non serve.

#### N21 · low · `lib/data/community/feed_repository.dart:483`

**Label relative ('2H AGO') e riding-time ('2H04') formattate nel data layer e congelate come String nel modello: prerequisito da rimuovere prima della l10n (sotto-voce di audit #47)**

- Evidenza: feed_repository.dart:483-490 `_timeAgoLabel` ritorna 'NOW'/'${m}M AGO'/'${h}H AGO'/'${d}D AGO'/'${w}W AGO' e viene scritto in `FeedPost.timeAgoLabel` (402) e `Comment.timeAgoLabel` (432) — campi String in lib/domain/community_models.dart:59 e :108; feed_repository.dart:494-497 documenta che data/ non può dipendere da ui/ (quindi niente BuildContext/AppLocalizations). Analogo in home_screen.dart:705-708 `_relativeDayLabel` 'TODAY'/'YESTERDAY'/'$days DAYS AGO' e feed_repository.dart:498-502 `_ridingTimeLabel` '2H04'.
- Scenario: Utente IT vede nel feed 'LO STAGNONE · 3D AGO' e nei commenti '45M AGO'; cambiando lingua dal profilo le card già caricate restano in inglese perché la stringa è nel modello, non ricalcolata dalla view.
- Fix: Nel modello tenere `DateTime startedAt`/`createdAt` (già disponibili nelle row) e rimuovere `timeAgoLabel`; formattare nella UI con chiavi ARB plurali (`{n, plural, =1{1 ora fa} other{{n} ore fa}}` / 'ora'); stesso per `_relativeDayLabel` in Home.

#### N310 · low · `lib/data/community/profile_repository.dart:493`

**myProfileProvider e profileCountsProvider inghiottono ogni errore e lo mettono in cache: dopo un errore transitorio il Profilo mostra 'Scegli uno username' e 0 follower fino a una mutazione o al riavvio**

- Evidenza: lib/data/community/profile_repository.dart:493-502: `myProfileProvider` (`FutureProvider` non autoDispose) fa `catch (_) { return null; }`. Righe 506-514: `profileCountsProvider` (`FutureProvider.family` non autoDispose) fa `catch (_) { return ProfileCounts(0, 0); }`. Invalidati solo dopo mutazioni (righe 549, 557, 565, 583-584). lib/ui/screens/profile/profile_screen.dart:373-377: `profile?.username != null ? '@…' : 'Scegli uno username'` e counts con fallback 0/0, senza distinguere loading/errore.
- Scenario: L'utente apre la tab Profilo con rete instabile: la fetch di `profiles` fallisce una volta. `myProfileProvider` risolve `null` e viene cacheato: la riga identità mostra 'Scegli uno username' e '0 follower' anche se l'utente ha username e follower, e resta così finché non modifica il profilo o riavvia l'app — in contrasto con la regola 'data honesty' (mai numeri inventati).
- Fix: Non catturare l'eccezione (lasciare `AsyncError`) e far rendere alla riga identità uno stato 'non disponibile · riprova' con `ref.invalidate(myProfileProvider)`; oppure `autoDispose` + retry al rientro nella tab. Stesso trattamento per `profileCountsProvider` (mostrare '—' invece di 0 su errore).

#### N264 · low · `lib/data/community/profile_repository.dart:527`

**Round trip sequenziali dove potrebbero essere paralleli: mini profilo 4 richieste in serie, counts 2, leaderboard 2, gruppo spot 3**

- Evidenza: `miniProfileProvider`: `await repo.fetchProfile` (530) → `await repo.counts` (532, che internamente fa `await countFollowers` poi `await countFollowing`, 393-397) → `await repo.isFollowing` (536): 4 RTT in serie. `LeaderboardRepository.fetch`: `await fetchLeaderboard` (160-166) poi `await fetchMyRank` (174-179). `SpotGroupRepository.fetch`: `fetchGroupBySpot` → `countMembers` → `isMember` (spot_repository.dart:274-281). Nessun `Future.wait`.
- Scenario: Su rete mobile con 300 ms di RTT il mini profilo appare dopo ~1,2 s di spinner invece di ~0,3-0,6 s; classifica e card gruppo idem.
- Fix: `Future.wait` sulle chiamate indipendenti (profile+counts+isFollowing; leaderboard+myRank; count+isMember dopo il groupId) o una RPC/`select` con embed `follows(count)` che restituisca tutto in una richiesta.

#### N146 · low · `lib/data/community/profile_repository.dart:629`

**profileBootstrapProvider spinge le prefs locali di onboarding nel profilo di qualunque utente che faccia login sul device (raggiungibile solo dopo il signOut UI di fase 3)**

- Evidenza: `ref.listen(authUserProvider, …)` chiama `pushOnboardingProfileIfNeeded(userId: user.id, displayName: prefs.displayName, level: prefs.level, sports: …, homeSpotId: …)` a OGNI utente non nullo (profile_repository.dart:629-650); le prefs sono device-scoped e non hanno alcun metodo di reset né owner (providers.dart:31-92); `handle_new_user` crea il profilo con tutte le colonne null (core.sql:78-83), quindi il fill 'solo se null' scatta sempre per un account nuovo.
- Scenario: A completa l'onboarding con nome 'Enzo' e home spot Lo Stagnone; presta il telefono a B (o A esce e B entra): il profilo pubblico di B mostra display_name 'Enzo', il livello e lo spot di A, visibili a tutta la community nel feed/leaderboard.
- Fix: Salvare in prefs `pref_onboarding_owner_uid` alla prima push riuscita e spingere solo se assente o uguale a `user.id`; in alternativa fare la push una sola volta dal flusso di onboarding/login esplicito e non da un listener globale. Al sign-out azzerare displayName locale. Test: due utenti consecutivi sullo stesso container → seconda push non avviene.

#### N247 · low · `lib/data/community/profile_repository.dart:641`

**Nome e home spot inseriti da ospite in onboarding vengono pushati su `profiles` (leggibile da anon) al primo login senza avviso; home_spot_id oggi esposto solo via REST, non in UI**

- Evidenza: profile_repository.dart:629-652 `profileBootstrapProvider` ascolta `authUserProvider` e al primo utente non-null chiama `pushOnboardingProfileIfNeeded` con `prefs.displayName`, `level`, `sports`, `homeSpot` (:641-649), riempiendo `profiles` (leggibile da anon, core.sql:109). step4_permissions.dart:228 hint 'Your name (optional)' e step3 'SET AS HOME SPOT' non dicono che i valori saranno visibili nella community; login_sheet.dart:19-21 parla solo di 'pubblicare e seguire'.
- Scenario: Utente inserisce nome e cognome reali e lo spot sotto casa in onboarding (ospite, dati locali); mesi dopo accede con Apple solo per fare backup di una sessione privata: nome reale e spot di casa diventano leggibili da chiunque nel feed/mini-profilo e via REST.
- Fix: Nel login sheet mostrare cosa verrà pubblicato ('Il tuo nome "X" e lo spot di casa saranno visibili agli altri rider') con possibilità di modificare/omettere; oppure non pushare `home_spot_id` automaticamente (tenerlo locale finché l'utente non lo rende pubblico dal Profilo).

#### A89 · low · `lib/data/community/spot_repository.dart:174`

**spotSearchProvider: family non-autoDispose keyed sulla query — istanze mai liberate**

- Evidenza: lib/data/community/spot_repository.dart:174-182 `spotSearchProvider = FutureProvider.family<List<SpotInfo>, String>` non autoDispose, keyed sulla query; unico consumatore lib/ui/screens/onboarding/step3_home_spot.dart:90 `ref.watch(spotSearchProvider(_query))` con debounce 300 ms (:27, :74-79). `grep -rn autoDispose lib/` → nessuna dichiarazione. Il diff non committato di step3_home_spot.dart non cambia il provider.
- Scenario: Digitando "lo stagnone" con pause si materializzano 2-4 istanze ("lo", "lo stag", "lo stagnone"), tutte trattenute per il resto della vita del processo; cancellando e cercando altri spot le istanze si accumulano senza tetto. Ricercando più tardi lo stesso testo viene restituito il risultato cache-ato invece di una query fresca su `spots`.
- Fix: Dichiarare `FutureProvider.autoDispose.family<List<SpotInfo>, String>` (stesso trattamento per `spotInfoRealProvider` :158 e `spotGroupProvider` :305, e per `weatherProvider` con keepAlive a tempo — vedi audit 9/10). Nessun test da cambiare: gli override in test/ui/onboarding_test.dart agiscono su `spotRepositoryProvider`.

#### N305 · low · `lib/data/community/weather_providers.dart:104`

**La cache in-memory del WeatherRepository congela 'Now' e il bucket 'oggi' calcolati al momento della fetch per tutti i 15 minuti del TTL**

- Evidenza: lib/data/community/weather_providers.dart:101-117 `fetch` restituisce `cached.snapshot` (:104-106) senza ricalcolare nulla; lo snapshot memorizzato (:114-115) è il risultato di `_map(rows, now)` dove `now` è l'istante della fetch: `nowHour` (:134-141) e `today` (:149) sono derivati da quel `nowLocal` e non dai `rows` grezzi. Quindi anche dopo il fix di audit 10 (autoDispose/invalidate) un rientro entro 15 minuti serve il vento 'Now' dell'ora della fetch e, a cavallo di mezzanotte, il bucket `hourly` (tab TODAY / hero Home) del giorno precedente.
- Scenario: Utente apre lo Spot alle 23:55 (fetch, cache), torna in Home alle 00:05: con il provider invalidato su resume il repository risponde dalla cache — la hero mostra come 'oggi' il bucket di ieri e il 'Now' delle 23:00; la tab TODAY della pagina Spot resta sul giorno passato fino allo scadere dei 15 minuti.
- Fix: Memorizzare in `_CacheEntry` la lista `List<Map<String, dynamic>> rows` (o i `_LocalHour` già parsati) invece dello snapshot, e in `fetch` fare sempre `return _map(cachedRows, _now())` — `_map` è O(72) e non costa nulla; test in test/data/weather_providers_test.dart: due `fetch` entro il TTL con `clock` avanzato di un'ora devono dare `now.speedKt` diverso.

#### N265 · low · `lib/data/community/weather_providers.dart:107`

**La stessa riga spots viene scaricata 2-3 volte per schermata: spotInfoRealProvider, WeatherRepository.coordinatesFor e leaderboardSpotNameProvider fanno tre fetchById identiche**

- Evidenza: Spot screen: `ref.watch(spotInfoRealProvider(widget.spotId))` (spot_screen.dart:141) e `ref.watch(weatherProvider(widget.spotId))` (152) → `WeatherRepository.fetch` chiama `_spotRepo.coordinatesFor(spotId)` (weather_providers.dart:107) → `_api.fetchById` (spot_repository.dart:111-118), stessa query di `spotInfoRealProvider` (158-167). Home fa lo stesso per l'home spot (home_screen.dart:71, 74) e la leaderboard aggiunge una terza `repo.fetchById(homeSpotId)` in `leaderboardSpotNameProvider` (leaderboard_providers.dart:277-284). `_kSpotSelect` include già `lat,lon` (spot_repository.dart:48).
- Scenario: Ogni apertura di Home/Spot/Leaderboard con home spot impostato genera 2-3 SELECT identiche su `spots` verso Supabase; il meteo attende una RTT extra prima di chiamare la Edge Function.
- Fix: Esporre le coordinate dentro `SpotInfo` (o un provider `spotRowProvider` unico, autoDispose con keepAlive) e far leggere `WeatherRepository.fetch` e la leaderboard da quello invece di rifare la query.

#### A90 · low · `lib/data/community/weather_providers.dart:124`

**Le ore del forecast usano il fuso del dispositivo, non quello dello spot**

- Evidenza: Duplicato di audit 11 (stessa riga, stesso meccanismo). lib/data/community/weather_providers.dart:124 `.toUtc().toLocal()` invariato; lib.ts:12-16 `NormalizedPayload` senza fuso; lib.ts:86 `utc_offset_seconds` letto ma non propagato (solo usato in :111 per la conversione). Nessuna modifica nel working tree.
- Scenario: Rider italiano con home spot Lo Stagnone in viaggio in Brasile (5 ore di scarto): la Home mostra il forecast dello spot con le ore traslate — la BEST WINDOW reale 17:00-18:00 appare come 12:00-13:00, e le ore serali dello spot finiscono nel bucket del giorno precedente o fuori dalla finestra 08-20 di `bestWindow`.
- Fix: Stesso fix di audit 11 (propagare `localTime` per riga + `utcOffsetSeconds`/`timezone` nel payload, client che etichetta/bucketizza sull'ora dello spot). Chiudere 90 insieme a 11.

#### N115 · low · `lib/data/db.dart:120`

**onUpgrade avvolge alterTable in una transazione: il `PRAGMA foreign_keys = OFF` interno diventa no-op; la migrazione v1→v2 regge solo perché FK è OFF all'apertura (rischio latente, test interrupted passa solo con session_gear vuota)**

- Evidenza: db.dart:120 `m.database.transaction(() async { await m.alterTable(...) })`. drift 2.34.3 migration.dart:161-176: alterTable legge `PRAGMA foreign_keys` e, se ON, emette `PRAGMA foreign_keys = OFF` PRIMA di aprire la propria transazione; dentro una transazione già aperta sqlite ignora il pragma. Verificato con sqlite3 CLI: `PRAGMA foreign_keys=ON; … BEGIN; PRAGMA foreign_keys=OFF; DROP TABLE p;` → 'FOREIGN KEY constraint failed (19)' con figli presenti. Oggi in produzione FK è OFF durante onUpgrade (main.dart:31 `driftDatabase(name:'kite')` senza setup; beforeOpen db.dart:154 accende FK solo dopo). Nel test test/data/migration_v2_interrupted_test.dart la seconda apertura gira invece con FK ON (stessa connessione raw) e passa solo perché session_gear è vuota.
- Scenario: Se in futuro si abilita FK nel `setup` della connessione (pattern comune) o si riapre un DB già con FK ON avendo righe in session_gear, `DROP TABLE sessions` fallisce, la transazione va in rollback a ogni avvio e l'app non apre più il DB.
- Fix: In onUpgrade: `await customStatement('PRAGMA foreign_keys = OFF')` prima della transazione e `= ON` dopo (pattern documentato in drift migration.dart:595-613), oppure `assert` che foreign_keys sia 0 all'ingresso; aggiungere al test un caso con una riga in session_gear.

#### N253 · low · `lib/data/mock/mock_data.dart:537`

**Fase 3: manca opt-in esplicito al Coach e disclosure invio dati a DeepSeek (Cina) richiesti da spec §7; la nota privacy mock non li menziona**

- Evidenza: mock_data.dart:536-539 `mockCoachPrivacyNote`; coach_chat_screen.dart:118,165 la mostra come footnote (dietro banner ANTEPRIMA). Spec kite-app-design.md:99 'DeepSeek… server in Cina — vincolo privacy esplicito' e :126 'opt-in esplicito alla prima attivazione'. Nessuna Edge Function `coach` in supabase/functions.
- Scenario: Fase 3 collega la chat a DeepSeek riusando il testo esistente: l'utente EU non è informato del trasferimento extra-UE (art. 13(1)(f), art. 44 ss.) e non esprime alcun opt-in, contro la decisione di prodotto.
- Fix: Definire già ora la copy definitiva: 'Il Coach invia a DeepSeek (Cina) solo metriche pseudonimizzate: mai nome, email o posizione precisa' + schermata di attivazione con consenso salvato in `profiles.coach_opt_in_at`; la Edge Function `coach` deve rifiutare se il flag è nullo.

#### N46 · low · `lib/data/remote/auth_repository.dart:137`

**Google Sign-In assente (spec §4.3 "Apple + Google"): non blocca il lancio iOS, necessario prima della fase Android**

- Evidenza: AuthRepository espone solo `signInWithApple()` (auth_repository.dart:137-162); pubspec.yaml:30-50 non contiene google_sign_in; login_sheet.dart:146 renderizza solo SignInWithAppleButton; nessuna configurazione provider Google nel repo.
- Scenario: Utente Android (fase 3) o utente iOS senza Apple ID utilizzabile non può accedere alla community; su Android Sign in with Apple oggi lancia eccezione (difetto 92).
- Fix: Aggiungere google_sign_in + `signInWithGoogle()` (idToken/accessToken → signInWithIdToken provider google, nonce), bottone nel login sheet, provider Google abilitato nel dashboard Supabase con client id iOS/Android.

#### A92 · low · `lib/data/remote/auth_repository.dart:142`

**Sign in with Apple senza webAuthenticationOptions: su Android il login lancia sempre un'eccezione**

- Evidenza: lib/data/remote/auth_repository.dart:141-148: chiamata con soli `scopes` e `nonce`, nessun `webAuthenticationOptions`. grep `webAuthenticationOptions|Platform.isAndroid` su lib/: zero. pubspec.lock: sign_in_with_apple 8.1.0, sign_in_with_apple_platform_interface 2.0.0; ~/.pub-cache/hosted/pub.dev/sign_in_with_apple_platform_interface-2.0.0/lib/method_channel_sign_in_with_apple.dart:43-46 lancia `Exception('webAuthenticationOptions argument must be provided on Android.')`. Android resta fuori target (BRIEF: iOS+Watch prima).
- Scenario: In un build Android, qualunque azione community (pubblica sessione, commenta, reagisce) apre il login sheet via `ensureSignedIn`; `signInWithApple()` lancia una `Exception` generica — non `SignInWithAppleAuthorizationException`, quindi non trattata come 'annullato' — il sheet mostra l'errore con RIPROVA e ogni retry rilancia la stessa eccezione. Nessuna via d'uscita.
- Fix: Quando si apre il target Android: passare `webAuthenticationOptions: WebAuthenticationOptions(clientId: <Service ID Apple>, redirectUri: <callback Supabase>)` oppure, nel login sheet, su `Platform.isAndroid` mostrare copy 'accesso non disponibile su Android' invece dell'errore generico con RIPROVA infinito.

#### N10 · low · `lib/data/remote/auth_repository.dart:143`

**Percorso di login riuscito non testabile: SignInWithApple.getAppleIDCredential è una chiamata statica senza seam, LoginSheet è testata solo sui dismiss**

- Evidenza: auth_repository.dart:143-149 `await SignInWithApple.getAppleIDCredential(...)` chiamata statica dentro `signInWithApple()`; test/ui/login_sheet_test.dart:13-16 «never on an actual Apple round trip (not possible in a widget test)»; i 3 test (:68-148) asseriscono solo `result == false` e la presenza del bottone; `_signInWithApple` (login_sheet.dart:65+) e il `pop(true)` non sono mai eseguiti.
- Scenario: I bug #55 (sheet dismissibile durante il login → ensureSignedIn false), #95/#96 (retry dopo chiusura) non hanno test di regressione possibili; anche l'aggiunta di `webAuthenticationOptions` (#92) resterebbe non verificata.
- Fix: Iniettare `Future<AuthorizationCredentialAppleID> Function({required String nonce}) getAppleCredential` in `AuthRepository` (default = SignInWithApple.getAppleIDCredential) e `signInWithIdToken` già su AuthClient; test: credential fake → `signInWithIdToken` chiamato con `nonce == rawNonce` e `idToken`; widget test LoginSheet: tap Apple → pop(true) → `ensureSignedIn` true; cancel → nessun retry; errore → 'Accesso non riuscito.' + RIPROVA.

#### A91 · low · `lib/data/remote/auth_repository.dart:145`

**Scope fullName richiesto ad Apple e poi scartato (Apple restituisce il nome una sola volta)**

- Evidenza: lib/data/remote/auth_repository.dart:141-148: `getAppleIDCredential` richiede ancora `AppleIDAuthorizationScopes.email` e `fullName`; di `credential` viene letto solo `identityToken` (riga 150); `signInWithIdToken` (157-161) non riceve il nome. grep `givenName|familyName` su lib/ e test/: zero occorrenze.
- Scenario: Un utente salta il campo "Nome" in onboarding (opzionale), poi accede con Apple concedendo nome e cognome nella schermata di consenso. Il nome viene scartato: `pushOnboardingProfileIfNeeded` (profile_repository.dart:431-459) riceve `prefs.displayName` vuoto e non scrive `display_name`, che resta `null`; in feed, commenti, leaderboard e mini-profilo compare "Rider" (`Profile.displayLabel`, profile_repository.dart:58-64) finche l'utente non apre Profilo -> riga identita -> campo 'Nome' e lo digita. Rifare logout/login non aiuterebbe (Apple non ripete il nome), e all'utente sembra di averlo gia fornito.
- Fix: Far restituire a `signInWithApple()` `credential.givenName`/`familyName` normalizzati e, se `KitePreferences.displayName` è vuoto, salvarli in prefs prima che `profileBootstrapProvider` (profile_repository.dart:111-135) esegua `pushOnboardingProfileIfNeeded`; oppure rimuovere lo scope `fullName` dalla richiesta.

#### N261 · low · `lib/data/session_providers.dart:82`

**sessionsStreamProvider decodifica metricsJson di TUTTE le sessioni sull'isolate UI a ogni emissione dello stream (ogni scrittura su sessions), ricreando N SessionListItem e facendo ricalcolare tutti i provider derivati**

- Evidenza: `sessionsStreamProvider` mappa ogni emissione con `rows.map(SessionListItem.fromRow).toList()` (session_providers.dart:82-87); `fromRow` fa `jsonDecode(row.metricsJson)` + `SessionMetrics.fromJson` (71-73) per ogni riga, sincrono sull'isolate UI. Lo stream drift `watchSessions()` (session_dao.dart:49-51) riemette a ogni scrittura su `sessions` (ingest, `SyncService._publish` 334-336, `publishSession` 117-124, `updateMeta` 151-158). A valle ricalcolano `profileStatsProvider` (339), `gearRollupProvider` (231), `thirtyDayStatsProvider` (441) e una istanza `isAllTimePbProvider` per sessione mostrata (383). Misura probe: sessione wing 3h con 119 manovre e 22 salti → metricsJson 17,8 KB; decode ×200 righe = 47 ms su VM desktop JIT (più lento su device), ripetuto integralmente a ogni emissione. Complementare a #39 (che riguarda la lettura del blob trackJson dal DB, non la decodifica delle metriche).
- Scenario: Archivio di 200 sessioni, drain dell'outbox che sincronizza 5 sessioni in coda: 5 scritture consecutive → 5 emissioni → 5 × (200 jsonDecode + rebuild di Home/History/Detail + ricalcolo di tutti i rollup) in pochi secondi, con hitch visibili durante la navigazione.
- Fix: Cache per riga: mantenere una `Map<String, SessionListItem>` nel provider e riusare l'item quando `metricsJson`/`syncStatus`/`visibility` non sono cambiati (confronto stringa), oppure decodificare lazy con `late final` nel modello; in alternativa proiettare nella query solo le colonne denormalizzate necessarie a lista/rollup (best height, jump count, foil time, durata) aggiunte in una migration v3.

#### N149 · low · `lib/data/sync/supabase_sync_api.dart:22`

**Upsert insert-or-ignore senza verifica dell'esito: una riga già esistente sotto un altro utente viene marcata 'synced' senza upload — in pratica raggiungibile solo con gli id fissi del dev seed in build debug**

- Evidenza: `upsert(..., ignoreDuplicates: true)` su sessions/session_metrics/gear senza `.select()` (supabase_sync_api.dart:19-44); `sessions.id text primary key` globale, non scoped per utente (core.sql:39-41); `_publish` scrive `syncStatus='synced'` incondizionatamente (sync_service.dart:334-336); id fissi del dev seed condivisi da ogni installazione debug (`dev-seed-wing-pb` dev_seed.dart:134, gear `dev-seed-gear-*` :101-104). FakeSyncApi nei test non modella il caso 'ignorato' (sync_service_test.dart:49-61).
- Scenario: Due tester con build debug pubblicano entrambi 'dev-seed-wing-pb': per il secondo `upsertSession`/`upsertMetrics` rispondono 201 vuoto, `replaceSessionGear` fallisce la RLS (core_hardening.sql:36-38) → retry perenne (#44); senza gear la riga viene marcata 'Pubblicata' pur non esistendo sul server a suo nome.
- Fix: `upsert(...).select('id,user_id')` e considerare errore permanente (nuovo `SyncPermanentException`, gestita dal dead-letter di #44) una risposta vuota o con `user_id != me`; rendere gli id del dev seed univoci per installazione (prefisso UUID).

#### A93 · low · `lib/data/sync/sync_service.dart:268`

**gzip e jsonDecode dell'intera traccia eseguiti in modo sincrono sull'isolate UI durante il drain**

- Evidenza: lib/data/sync/sync_service.dart:265-268: `_publish` esegue `jsonDecode(row.metricsJson)` e `gzip.encode(utf8.encode(row.trackJson))` in modo sincrono; grep `Isolate.run|compute(` su lib/: zero. Innescato da main.dart:93 (`resumed`) e da `_kick()` (sync_service.dart:174-181) sull'isolate UI; `drainOnce` (195-204) cicla in sequenza su tutte le entry dovute e ogni retry ricomprime (nessun blob gzip persistito nell'outbox, outbox_dao.dart:16-24).
- Scenario: Rider torna dalla spiaggia con piu sessioni lunghe accodate offline e riapre l'app appena riprende la rete. Al ritorno in foreground il drain parte subito sull'isolate UI e comprime le tracce una dopo l'altra prima di ogni upload: frame droppati / scroll a scatti per alcune decine di ms per sessione, che si sommano con il numero di entry in coda e si ripetono a ogni ciclo di retry (ogni tentativo riparte dalla gzip integrale).
- Fix: `final List<int> gzipBytes = await Isolate.run(() => gzip.encode(utf8.encode(trackJson)));` (dart:isolate, per non introdurre Flutter in SyncService) e idealmente anche il `jsonDecode` delle metriche; opzionale: memorizzare il blob gzip nell'entry outbox per non ripagare il costo a ogni retry.

#### N150 · low · `lib/data/sync/sync_service.dart:275`

**Pubblicazione non atomica: la riga sessions (anche 'public') è visibile nel feed prima di session_metrics, e resta senza metriche per sempre se upsertMetrics fallisce in modo permanente**

- Evidenza: Ordine fisso uploadTrack → upsertSession → upsertMetrics → gear (sync_service.dart:270-332); nessuna RPC transazionale server-side; il feed legge `session_metrics(...)` come embed opzionale (feed_repository.dart:174) e `_parsePost` usa `metrics?['max_jump_m']` (feed_repository.dart:392-406) → card senza altezza/velocità. I CHECK di 20260828090000_integrity_hardening.sql (non ancora applicati) trasformano un valore fuori range in fallimento permanente di upsertMetrics.
- Scenario: Rete cade tra upsertSession e upsertMetrics: la sessione pubblica compare nel feed di tutti con '—' su ogni metrica fino al retry (10s…5min); se upsertMetrics fallisce per CHECK/RLS resta così per sempre, in classifica non appare e non c'è modo di rimuoverla (#22).
- Fix: RPC `publish_session(p_session jsonb, p_metrics jsonb, p_gear jsonb, p_gear_ids text[])` security definer che inserisce tutto in una transazione (on conflict do nothing sulla sessione, verifica `user_id = auth.uid()`), chiamata dopo l'upload traccia; in alternativa inserire la sessione come 'private' e alzare la visibilità con update_session_meta solo dopo le metriche.

#### N114 · low · `lib/data/sync/sync_service.dart:304`

**Nessun cap client sull'altezza salto (baro) mentre il futuro CHECK max_jump_m<=40 la rifiuterà: publish resta 'In coda…' per sempre (velocità già specchiata da clean_track)**

- Evidenza: sync_service.dart:300-310 invia `maxJumpM`, `maxSpeedKn`, `totalAirtimeS` grezzi; jump_refiner.dart:40 calcola `heightM = 0.7*baroHeight + 0.3*j.heightM` senza alcun cap (baroHeight = peak-baseline, solo `max(0, …)` alla riga 30). La migration integrity_hardening.sql:56-61 rifiuta max_jump_m > 40, :31-36 max_speed_kn > 80. supabase_sync_api.dart:120-124 rilancia ogni PostgrestException non-auth (un 23514 check_violation incluso) e sync_service.dart:233-247 `_scheduleRetry` lo ritenta con backoff illimitato.
- Scenario: Un'oscillazione barometrica (porta della cabina, cambio pressione) produce un salto di 45 m; l'utente pubblica: upload traccia ok, upsert sessione ok, upsert metrics → 23514 → 'In coda…' per sempre, sessione remota senza metrics (fantasma nel feed/leaderboard), retry ogni 5 min a vita.
- Fix: Prima di accodare: clamp/validazione client con le stesse soglie (thresholds.dart: aggiungere kMaxPlausibleJumpM=40, kMaxPlausibleAirtimeS…) e scarto dei salti implausibili; in SupabaseSyncApi classificare 23514/23502/22P02 come `SyncPermanentException` e in SyncService marcare l'entry come dead-letter con errore leggibile (collegato ad audit 44).

#### N267 · low · `lib/data/sync/sync_service.dart:352`

**SyncService legge l'intera riga (trackJson ~1,3 MB) con sessionById anche per publishSession, updateMeta e _pushMeta che usano solo pochi campi di metadato**

- Evidenza: `sessionById` è `select(sessions)..where(...)` → `SELECT *` (session_dao.dart:46-47). Viene chiamata in `publishSession` (sync_service.dart:110, servono solo syncStatus/publishedAt), `updateMeta` (147, serve solo publishedAt), `_pushMeta` (352, servono notes/feeling/visibility/clientUpdatedAt) e `_publish` (256, unico caso in cui trackJson serve davvero). Dimensione blob: 1,34 MB per 3h (probe).
- Scenario: Ogni modifica di note/feeling/visibilità di una sessione pubblicata e ogni retry di `update_session_meta` rileggono 1,3 MB dal DB, li copiano dall'isolate DB a quello UI e li scartano; su una coda di retry (backoff #44) il costo si ripete a ogni tentativo.
- Fix: Aggiungere al DAO una query proiettata (`selectOnly(sessions)..addColumns([...])` senza `trackJson`/`metricsJson`) per i percorsi metadato, riservando `sessionById` a `_publish` e al detail.

#### N147 · low · `lib/main.dart:24`

**Sessione Supabase (access+refresh token) persistita in NSUserDefaults col default di supabase_flutter, non in Keychain**

- Evidenza: `Supabase.initialize(url:, publishableKey:)` senza `authOptions` (main.dart:24-29); supabase_flutter-2.16.0/lib/src/supabase.dart:126-131 imposta `SharedPreferencesLocalStorage(persistSessionKey: 'sb-<host>-auth-token')` quando localStorage è null; grep `authOptions|FlutterAuthClientOptions|secure_storage` in lib/ e pubspec.yaml: zero. Refresh token con rotazione ma senza scadenza (config.toml `enable_refresh_token_rotation = true`).
- Scenario: Backup iTunes non cifrato, device jailbroken o dump del container app: il refresh token in `Library/Preferences/*.plist` consente di ottenere sessioni valide indefinitamente per l'account (takeover), senza che l'utente possa revocare (nessun signOut/global).
- Fix: Passare `authOptions: FlutterAuthClientOptions(localStorage: SecureLocalStorage())` con un `LocalStorage` basato su `flutter_secure_storage` (Keychain, `accessibility: first_unlock_this_device`), migrando la sessione esistente al primo avvio.

### Motore metriche e dominio

#### N223 · high · `lib/domain/session_metrics.dart:7`

**VMG/angolo al vento (Must spec §3, promesso nella caption onboarding) non è una metrica: calcolata solo per il flag lowUpwindVmg, mai persistita né mostrata**

- Evidenza: session_metrics.dart:7-12 ha speed/jumps/maneuvers/foil/issues, nessun campo VMG o angolo al vento. upwindVmgStats/upwindVmgMs (maneuver_detector.dart:120-146) sono chiamati solo da error_detector.dart:67 per produrre l'issue booleana. grep 'vmg' in lib/ui: zero risultati; i tile wing in session_detail_screen.dart:406-450 sono foil/speed/pump/gybes. Spec §3 Must: 'Metriche wingfoil: ... VMG/angolo al vento'.
- Scenario: Rider wing apre il dettaglio sessione cercando la VMG promessa dalla spec: non esiste alcun valore né trend; il coach fase 3 non potrà riceverla dalle metriche persistite.
- Fix: Aggiungere a SessionMetrics un blocco `upwind: {vmgMs, avgAngleDeg, pointCount, windDeg, windSource}` (metricsVersion bump + fromJson tollerante), popolarlo in analyzeSession e mostrare un tile 'VMG kt · angolo' con '—' quando pointCount < kMinUpwindPoints.

#### N315 · high · `lib/metrics/jump_refiner.dart:28`

**refineJumps sottostima sistematicamente l'altezza salto: baseline dal secondo di stacco (già in aria se stacco non a confine di secondo) e picco da quote di fine secondo che non campionano mai l'apice per airtime < 1 s**

- Evidenza: jump_refiner.dart:21-24 filtra `w.tMs >= tTakeoffMs - kJumpPreTakeoffMs`; ImuAggregator.swift:42 emette `tMs: second * 1000` e :28/:43 `baroAltM = lastAlt` (ultimo campione del secondo, non il massimo). Quindi con stacco a 30100 la finestra 29000 è esclusa (29000 < 29100) e `windows.first` (:28) è la finestra 30000, la cui quota è quella di fine secondo (mid-air o post-atterraggio); `peakAlt` (:29) è il max delle quote di fine secondo. Peso 0.7 al baro (:40, thresholds.dart:53). JumpDetector.swift:33,43 calcola già on-device `max(0, newMax - baseAlt)` a 50 Hz ma riceve solo 0.3. Fixture synth.dart:69-70 usa `takeoffMs = w.tMs` (multiplo di 1000): test allineato per costruzione (jump_refiner_test.dart:11). Simulazione con il codice reale (dart script scratchpad): salto 3.0 m, stima on-device 3.0 → refined 0.90 m per airtime ≤ 800 ms a qualsiasi fase, 0.90-2.17 m a 1.5 s, 0.90-2.70 m a 2.5 s, 1.55-2.83 m a 4 s.
- Scenario: Rider fa un pop da 2 m con airtime 700 ms, stacco a +100 ms nel secondo: baseline = quota post-atterraggio, peak = idem → baroHeight 0 → heightM = 0.3 × 2.0 = 0.6 m mostrato nella hero card con '±0.2'. Big air da 4 m / 2.5 s → 1.2-3.6 m a seconda della fase. PB, leaderboard e feed ricevono valori sottostimati fino al 70%.
- Fix: (1) Baseline = finestra del secondo PRECEDENTE a `tTakeoffMs ~/ 1000` (es. filtro `w.tMs >= ((tTakeoffMs - kJumpPreTakeoffMs) ~/ 1000) * 1000`); (2) ImuAggregator emette anche `baroMaxAltM`/`baroMinAltM` per finestra (schema v2) oppure eliminare la ricostruzione per-secondo e usare come primaria la stima on-device 50 Hz (già barometrica), tenendo le finestre solo per landingPeakG; (3) fixture con stacco fuori dal confine di secondo.

#### N222 · high · `lib/metrics/maneuver_detector.dart:53`

**Nessuna sorgente di vento reale: tack/gybe e VMG usano vento = asse+90° per convenzione fissa, invertita per ~metà degli orientamenti di spot; 'Gybes landed' conta le virate e la correzione manuale promessa non esiste**

- Evidenza: maneuver_detector.dart:53 `windDeg = (estimateTravelAxisDeg(track) + 90) % 360`, righe 95-97 kind = tack se angleDiff(midHeading, windDeg) ≤ 90 altrimenti gybe; righe 8-11 'LIMITE NOTO... può risultare invertita; la UI futura permetterà la correzione manuale' — nessuna correzione esiste. session_detail_screen.dart:423-427 costruisce 'Gybes landed' filtrando `kind == gybe`. error_detector.dart:58 usa lo stesso windDeg per il cono di bolina (:132-135). Una direzione vento reale è già disponibile nell'app: weather_utils.dart:30-33 (`dirDeg` dal servizio meteo per lo spot).
- Scenario: Sessione wing con 12 strambate e 12 virate: a seconda del segno casuale dell'asse la UI mostra '12/12 GYBES LANDED' calcolato sulle virate, e la VMG 'di bolina' sui bordi di poppa; sessioni diverse dello stesso spot possono avere convenzioni opposte, rendendo trend e leaderboard non confrontabili.
- Fix: Passare a analyzeSession un hint di direzione vento (forecast dello spot all'orario di inizio, o home spot) e scegliere fra asse+90 e asse-90 il lato più vicino all'hint; persistere windDeg e la sorgente nelle metriche; esporre correzione manuale nel dettaglio sessione con ricalcolo (metricsVersion+1).

#### A14 · high · `lib/metrics/maneuver_detector.dart:63`

**detectManeuvers non ha gate di velocità: il rumore GPS da fermo genera manovre fantasma**

- Evidenza: lib/metrics/maneuver_detector.dart invariato dall'audit (`git log 9036d1a..HEAD -- lib/metrics` vuoto, working tree pulito su lib/metrics). Ricerca soglia :61-68, estensione `end` :85-88 ed emissione :98-105 senza alcun controllo su speedMs; il gate `track[i].speedMs < kMovingSpeedMs` esiste solo in estimateTravelAxisDeg :30 e upwindVmgStats :129. Consumer: session_detail_screen.dart:423-428 (Gybes landed), error_detector.dart:64-67 (excludeRanges).
- Scenario: Rider avvia la sessione e resta fermo 5 minuti (montaggio in spiaggia o attesa di vento in acqua): detectManeuvers emette 4-6 manovre inesistenti con entry/exit di pochi decimi di m/s, kind casuale e success prevalentemente true. session_detail_screen.dart:423-429 le conta nel tile "Gybes landed" (es. 8/11 invece di 6/6 su 6 strambate reali tutte riuscite); in più i loro tStartMs/tEndMs entrano negli excludeRanges di error_detector.dart:64-67, sottraendo punti validi alla statistica VMG di bolina.
- Fix: In detectManeuvers saltare i punti con speedMs < kMovingSpeedMs sia nel loop di ricerca (:61-68) sia nell'estensione di end (:85-88) e non emettere la Maneuver se entry < kMovingSpeedMs (:98). Aggiungere test in test/metrics/maneuver_detector_test.dart con traccia stazionaria a jitter (speed 0-0.5 m/s) che attende zero manovre.

#### N235 · high · `lib/metrics/metrics_engine.dart:12`

**Editing/crop della traccia post-sessione (Must spec §3, §8 'anti dati auto/spuri') assente: metriche calcolate una sola volta all'ingest e mai ricalcolabili su un intervallo**

- Evidenza: metrics_engine.dart:12-28 analyzeSession è chiamata solo da session_repository.dart:14 al momento dell'ingest; session_dao.dart:20-40 insertOrIgnore first-write-wins; nessuna API che riesegua l'analisi su [from,to] né UI di trim (grep 'crop|trim' in lib: solo String.trim). Il payload grezzo (imu, jumpsOnDevice) non viene conservato: solo metricsJson e cleanedTrack (session_dao.dart:35-36), quindi un ricalcolo futuro non avrebbe le finestre IMU.
- Scenario: Sessione con 20 minuti di tragitto in auto/gommone registrati: velocità massima 60 kt e 15 km spuri restano per sempre in PB, storico e leaderboard; l'utente non può tagliare la traccia come promesso dalla spec.
- Fix: Persistere anche il payload grezzo (o imu+jumpsOnDevice) in una colonna/blob, esporre `reanalyze(sessionId, fromMs, toMs)` che filtra track/imu/jumps e riesegue analyzeSession con metricsVersion+1 e re-sync; UI di trim con anteprima sulla mappa.

#### A45 · medium · `lib/domain/weather_utils.dart:66`

**La 'BEST WINDOW' ignora l'ora corrente e può indicare una finestra già passata**

- Evidenza: lib/domain/weather_utils.dart:66-91 `bestWindow(List<HourlyForecast> hours)` filtra solo per fascia 8-20 (:69) e non riceve alcun 'now'. lib/data/community/weather_providers.dart:151-155 mette in `buckets[0]` tutte le ore con `offset == 0` incluse quelle passate; :165-178 `_toForecast` marca `isBestWindow` su quel bucket. Consumatori invariati: home_screen.dart:323-337 (`bestIdx`, `windowLabel`) e :431 (striscia su tutto il bucket), spot_screen.dart:429 `bestWindow(forecast)`. test/domain/weather_utils_test.dart:11-78 non ha alcun caso con ora corrente.
- Scenario: Rider apre l'app alle 19:00 per decidere se andare in acqua: la hero card del suo home spot annuncia 'BEST WINDOW 10:00–11:00' ed evidenzia in ambra due barre della mattina già trascorsa, invece di indicare la finestra utile residua o dire che per oggi è finita.
- Fix: Aggiungere a `bestWindow` il parametro opzionale `int? nowHour` e scartare le coppie con `_hourOf(end) <= nowHour` (o `< nowHour` se si vuole includere l'ora in corso); in `WeatherRepository._map` passare `nowLocal.hour` solo per `buckets[0]` (`_toForecast(buckets[0], nowHour: nowLocal.hour)`), null per +1/+2; in spot_screen.dart:429 passare `dayIndex == 0 ? DateTime.now().hour : null`. In Home (home_screen.dart:324) troncare `forecast` alle ore >= ora corrente o etichettare 'Nessuna finestra utile oggi' quando `best == null`. Test: caso 'alle 19:00 con picco alle 10-11 → null' e 'alle 15:00 → 17-18' in weather_utils_test.dart.

#### A48 · medium · `lib/metrics/clean_track.dart:9`

**cleanTrack accetta accuracyM == null, valore che il producer watch usa per "fix non valido"**

- Evidenza: lib/metrics/clean_track.dart:9 accetta ancora `p.accuracyM == null`. Producer invariato: ios/KiteWatch/Sensors/LocationProvider.swift:47 mappa horizontalAccuracy < 0 a nil; ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:163-168 persiste il TrackPoint tal quale. test/metrics/clean_track_test.dart:31 codifica ancora il contratto invertito.
- Scenario: Se CoreLocation consegna un CLLocation con horizontalAccuracy < 0 (coordinate non valide), LocationProvider lo mappa con accuracyM: null; il punto supera il gate di clean_track.dart:9 e finisce in computeSpeedStats (haversine + max speed), in _headings (bearing) e in estimateTravelAxisDeg, inquinando distanza, velocità massima e rilevamento manovre senza alcun segnale.
- Fix: LocationProvider.swift:44 aggiungere `guard loc.horizontalAccuracy >= 0 else { return }` (un solo contratto: nil non viene mai prodotto); in cleanTrack scartare `accuracyM == null` e riscrivere clean_track_test.dart:31 come test di scarto.

#### A49 · medium · `lib/metrics/clean_track.dart:15`

**Il filtro mediano di cleanTrack salta primo e ultimo punto: uno spike agli estremi sopravvive**

- Evidenza: lib/metrics/clean_track.dart:15 `out = [filtered.first]` e :24 `out.add(filtered.last)` grezzi; ciclo mediano :16 da 1 a length-2. speed_stats.dart:45 prende il max su tutta la traccia; session_providers.dart:359-360 lo promuove a topSpeedKt.
- Scenario: Il primo (o l'ultimo) fix conservato dopo i filtri porta una speedMs spuria ma < 40 m/s — p.es. un fix in cache con la velocità dell'auto verso lo spot. cleanTrack lo lascia grezzo, maxSpeedMs assume quel valore e profileStatsProvider (session_providers.dart:359-366) lo pubblica come topSpeedKt all-time, non correggibile se non cancellando la sessione.
- Fix: Replicare il bordo: primo = mediana [p0,p0,p1], ultimo = mediana [pn-2,pn-1,pn-1]; test con spike in posizione 0 e n-1.

#### N225 · medium · `lib/metrics/error_detector.dart:69`

**lowUpwindVmg falso positivo strutturale: vento=asse+90 rende 'in cono' solo il rumore di heading (deviazioni 15-20° dal bordo, cos≤0.57) e con jitter GPS ≥ ±20° a 1 Hz il ratio scende a ~0.30 < 0.4 su bordi dritti senza bolina**

- Evidenza: maneuver_detector.dart:53 vento = asse+90 per costruzione ⇒ l'heading medio è a 90° dal vento; upwindVmgStats (:132-135) include i punti entro kUpwindConeDeg 75° (thresholds.dart:69) e somma speed·cos(toWind); error_detector.dart:69-73 emette l'issue se vmg/avgMoving < kLowVmgRatio 0.4 (thresholds.dart:43) con count ≥ 30. Probe sul motore reale: bordi 90/270 a 10 m/s con jitter di heading ±20° a 1 Hz (rumore GPS realistico), nessuna bolina → count 74, vmg 3.53, avg 9.85, ratio 0.36 → `issues = (lowUpwindVmg)`. L'issue è persistita in metricsJson e spedita in `metrics` a Supabase (sync_service.dart:310).
- Scenario: Ogni sessione con bordi dritti e normale rumore GPS riceve l'errore 'bolina inefficiente' nei dati che alimenteranno il coach (spec §7 'consigli su errori rilevati'): feedback sbagliato e non falsificabile dall'utente.
- Fix: Calcolare l'efficienza di bolina come VMG/velocità sugli stessi punti (non contro la media di sessione), richiedere un angolo minimo dal vento (es. toWind ≤ 60°) e una sorgente di vento reale; finché manca, non emettere l'issue.

#### A50 · medium · `lib/metrics/foil_metrics.dart:47`

**foil_metrics: una finestra IMU mancante azzera lo stato di pumping e scarta il tempo foil già contato come movimento**

- Evidenza: lib/metrics/foil_metrics.dart:46 `if (p.speedMs >= kMovingSpeedMs) movingMs += dt` eseguito prima del ramo :47-50 `if (w == null) { inPump = false; continue; }`: il secondo senza finestra IMU diluisce foilRatio e spezza il burst di pumping. Consumer: session_detail_screen.dart:418-421, history_screen.dart:347-349.
- Scenario: Sessione wing in cui la consegna dei campioni CoreMotion sulla main queue si interrompe a intermittenza (display spento / UI occupata) e manca circa 1 finestra IMU ogni 4 secondi: i secondi senza finestra alzano movingMs ma non foilMs, quindi "Foil time · %" scende in modo sistematico, e ogni buco che cade dentro un burst di pumping riavvia il conteggio raddoppiando "Pump / min" (session_detail_screen.dart:419-421 e history_screen.dart:349).
- Fix: Nel ramo `w == null` non azzerare inPump (solo `continue`) e non accreditare movingMs (spostare :46 dopo il check, o accumulare un `unknownMs` separato). Opzionale: lookup finestra più vicina entro ±1 s. Test con buco IMU a metà burst.

#### A51 · medium · `lib/metrics/jump_refiner.dart:32`

**refineJumps: con airtime < 500 ms la finestra di atterraggio può inglobare la finestra IMU dello stacco**

- Evidenza: lib/metrics/jump_refiner.dart:32 `w.tMs >= j.tTakeoffMs + j.airtimeMs - kJumpLandingWindowPreMs`; thresholds.dart:89 kJumpLandingWindowPreMs=500, :16 kJumpMinAirtimeMs=300; ImuAggregator.swift:42 tMs = second*1000. Fixture test/fixtures/synth.dart:84 airtime 800: caso non coperto.
- Scenario: Pop da 350 ms con stacco a t = 30 100 ms (picco 4.5 g nella finestra IMU tMs 30 000) e atterraggio morbido 2.2 g. landingFrom = 30 100 + 350 - 500 = 29 950, quindi la finestra 30 000 rientra nel filtro e `reduce(max)` seleziona 4.5 g. error_detector.dart:39-43 (kHardLandingG 4.0) emette hardLanding e gradeForLandingG declassa il salto a grade C in session_detail_screen.dart:463 e :1031.
- Fix: Selezionare la finestra che contiene l'istante di atterraggio `((tTakeoffMs + airtimeMs) ~/ 1000) * 1000` e la successiva, invece del filtro a soglia; clamp `landingFrom = max(tTakeoff + airtime ~/ 2, tTakeoff + airtime - 500)`. Test con airtime 350 ms e stacco a +100 ms nel secondo.

#### N218 · medium · `lib/metrics/jump_refiner.dart:32`

**Finestra di atterraggio calcolata su tMs di inizio-secondo: quando l'atterraggio cade nella seconda metà del secondo la finestra con l'impatto viene esclusa e landingPeakG è quello post-atterraggio**

- Evidenza: jump_refiner.dart:31-33 filtra `w.tMs >= landing - kJumpLandingWindowPreMs` (500 ms). Una finestra copre [tMs, tMs+1000) (ImuAggregator.swift:17-23,42), quindi se landing = 11900 la soglia è 11400 e la finestra 11000, che contiene l'impatto a 11.9 s, è esclusa; restano 12000/13000 (crociera). Probe sul motore reale: finestra 11000 con vertPeakG 5.0 → landingPeakG raffinato 1.2. gradeForLandingG (jump_grade.dart:24-26) dà A invece di C; error_detector.dart:40 non emette hardLanding. Non è il caso #51 (che riguarda l'inclusione dello stacco per airtime < 500 ms).
- Scenario: Salto con atterraggio a t=11.9 s e impatto 5 g: la finestra 11000 è scartata, il grade risulta A, 'Clean landings %' e hardLanding sono falsi per circa metà dei salti (tutti quelli con frazione di secondo di atterraggio > 0.5).
- Fix: Selezionare le finestre che si SOVRAPPONGONO all'intervallo [landing-500, landing+2000]: `w.tMs + 1000 > landing - kJumpLandingWindowPreMs && w.tMs <= landing + kJumpPostLandingMs`; test con atterraggi a frazione 0.1/0.6/0.9 s.

#### N224 · medium · `lib/metrics/maneuver_detector.dart:77`

**Virate lente (≤10°/punto) producono manovre di durata zero e duplicate: una sola strambata larga conta due volte con entry/exit misurati dentro la virata**

- Evidenza: maneuver_detector.dart:76-82 cerca `start` come primo k con `angleDiffDeg(hs[k-1], hs[k]) > kHeadingStableDeg` (10°, thresholds.dart:60): se la rotazione è graduale nessun k lo supera e `start = found`; righe 84-88 estendono `end` solo finché il delta per punto > 10°, quindi `end = start`. Il ciclo riprende da `end + 6` (riga 106) mentre la rotazione continua e trova una seconda 'manovra'. Probe sul motore reale: virata 90→270 a 8°/s → 2 manovre, entrambe con tStartMs == tEndMs (durata 0), entry 8.0 / exit 8.0. Con durata 0 error_detector.dart:47-49 (`windows.length < 2`) non valuta mai touchdownInTurn e l'excludeRange per la VMG è un singolo istante.
- Scenario: Wing foiler che strambata larga a 8°/s (tipico su foil, 20+ s): il tile 'Gybes landed' mostra 2 strambate per ognuna reale, success calcolato su velocità interne alla virata, touchdown in virata mai rilevato.
- Fix: Definire start come l'ultimo punto stabile prima dell'inizio della rotazione cumulativa (camminare indietro da `found` finché angleDiff(hs[k], hs[found]) ≥ soglia/2), end come il primo punto dopo `found` in cui l'heading resta entro kHeadingStableDeg per N punti consecutivi, e scartare/unire manovre con tEnd-tStart < 1 s o sovrapposte entro kManeuverWindowMs.

#### A52 · medium · `lib/metrics/maneuver_detector.dart:91`

**Manovra che si estende fino all'ultimo punto: finestra di uscita vuota, exitSpeedMs 0 e success sempre false**

- Evidenza: lib/metrics/maneuver_detector.dart:85-88 il loop termina anche per `end + 1 == track.length`; :91-92 `_avgSpeed(track, end+1, end+1+5)` su range vuoto ritorna 0 (:47 `count == 0 ? 0`); :102 `success = entry > 0 && exit / entry >= 0.5` → false; :104 exitSpeedMs 0 persistito.
- Scenario: Il rider fa l'ultima strambata e resta fermo 20 s prima di premere stop: gli heading da fermo restano instabili, `end` corre fino all'ultimo punto, exit = 0, success = false e exitSpeedMs = 0 finiscono nel DB. Il tile "Gybes landed" (session_detail_screen.dart:426-429) mostra 5/6 = 83% invece di 6/6, e il valore resta errato per sempre nello storico.
- Fix: _avgSpeed → `double?` (null se count == 0); se exit è null non emettere la manovra o marcarla `success: null`/escluderla dal denominatore in session_detail_screen.dart:426-428. Test: traccia che termina con 10 punti stazionari dopo una virata.

#### A54 · medium · `lib/metrics/speed_stats.dart:48`

**distanceM somma l'haversine anche da fermo e non valida la geometria dello spostamento**

- Evidenza: lib/metrics/speed_stats.dart:48 `distance += haversineM(...)` senza gate, :49 subito sotto applica kMovingSpeedMs solo al tempo. cleanTrack (:7-12) non valida la coerenza spostamento/dt. Il valore va al backend: sync_service.dart:303 → sync_api.dart:173 `distance_m`.
- Scenario: Kiter avvia la sessione in spiaggia e monta l'ala per 25 minuti con il Watch che registra: a 1 Hz il jitter fra fix consecutivi si somma linearmente in distanceM, e session_detail_screen.dart:641 mostra chilometri mai percorsi nel tile distanza; lo stesso valore gonfiato viene poi sincronizzato al backend community.
- Fix: Gate `if (p.speedMs >= kMovingSpeedMs)` anche sulla distanza; in cleanTrack scartare il punto se `haversineM(prev,p)/dtS > kMaxPlausibleSpeedMs`. Test con 300 s di jitter da fermo → distanza ≈ 0.

#### A53 · medium · `lib/metrics/speed_stats.dart:49`

**movingTimeS (e il dt di foil_metrics) accreditano l'intero gap temporale tra due punti**

- Evidenza: lib/metrics/speed_stats.dart:49 `movingMs += p.tMs - prev.tMs` senza cap; lib/metrics/foil_metrics.dart:44 `dt = p.tMs - track[i-1].tMs`, :46 e :52 sommano dt intero. Nessuna soglia di gap in thresholds.dart.
- Scenario: Sessione wing di 40 minuti con ~10 minuti di punti rimossi da cleanTrack per accuratezza degradata: alla ripresa il primo punto valido è in movimento e i 600 000 ms del buco vengono accreditati interi, portando movingTimeS a ~2400 s invece di ~1800 s. "Pump / min" scende di ~25% (60 pump reali → 1.5/min invece di 2/min) e history_screen.dart:349 propaga l'errore nella media di tutte le sessioni wing.
- Fix: Aggiungere `kMaxSampleGapMs = 5000` in thresholds.dart; in computeSpeedStats e computeFoilMetrics saltare l'accredito di tempo (e distanza) quando dt > kMaxSampleGapMs. Test con buco di 600 s.

#### C4 · low · `lib/domain/session_metrics.dart:30`

**Blob metricsJson/trackJson senza lettura versionata: le colonne metricsVersion/trackVersion vengono solo scritte, `SessionMetrics.fromJson` fa cast incondizionati — la prima evoluzione delle metriche (VMG, condizioni) romperà lo storico locale all'aggiornamento**

- Evidenza: session_metrics.dart:30-44 `fromJson` richiede `speed`, `jumps`, `maneuvers`, `issues` con `as Map`/`as List` non nullable; session_providers.dart:71-73 e :132-137 decodificano senza guardare `row.metricsVersion`; grep `metricsVersion|trackVersion` in lib → usati solo in sync_service.dart:302,310,312 e sync_api.dart (scrittura). db.dart:48-51 documenta le colonne come «per far evolvere il formato senza rompere le sessioni già salvate», ma nessun parser le consulta e nessun test in test/ congela un blob v1.
- Scenario: Fase 3 aggiunge VMG/angolo al vento a SessionMetrics (idx 223) o `conditions` (idx 88) con un nuovo campo obbligatorio nel `fromJson`: al primo avvio dopo l'update `sessionsStreamProvider` decodifica TUTTE le righe locali → `TypeError` su ogni sessione registrata con la build precedente → Home/History/Profilo in stato di errore permanente (nessuna migrazione dei blob, nessun fallback).
- Fix: Parser versionato: `SessionMetrics.fromJson(json, version: row.metricsVersion)` con default per i campi assenti (`j['issues'] as List? ?? const []`), bump `metricsVersion` a ogni modifica del blob e migrazione lazy alla lettura; fixture `test/fixtures/metrics_v1.json` congelata con test «una riga v1 si decodifica ancora».

#### N226 · low · `lib/metrics/error_detector.dart:46`

**touchdownInTurn (concetto wing) è valutato anche per le sessioni kite: un calo baro di 0.5 m del polso in virata genera l'issue su sport sbagliato**

- Evidenza: metrics_engine.dart:24-25 chiama detectIssues senza sport; error_detector.dart:46-55 applica kTurnTouchdownDropM a tutte le manovre; thresholds.dart:39-40 documenta la soglia come 'touch-down (wing)'. computeFoilMetrics è invece già gated su Sport.wing (metrics_engine.dart:21-23).
- Scenario: Kiter fa una virata abbassando il braccio col watch (quota relativa barometrica del polso scende 0.5 m): la sessione kite riceve 'touchdownInTurn', dato privo di senso per il kite che finirà nel prompt del coach.
- Fix: Passare `sport` a detectIssues e saltare il blocco touchdown per Sport.kite (e in prospettiva usare min/max baro per finestra, vedi ImuAggregator).

#### N266 · low · `lib/metrics/error_detector.dart:58`

**Motore metriche con passate ridondanti e scansioni O(M×N): headings ricalcolati 4 volte, speed stats 2 volte, filtri lineari su tutte le finestre IMU per ogni salto/manovra**

- Evidenza: `_headings(track)` (bearing con trigonometria per punto, maneuver_detector.dart:14-22) è ricalcolato in `estimateTravelAxisDeg` (28), in `detectManeuvers` (52) che a sua volta richiama `estimateTravelAxisDeg` (53), di nuovo in `detectIssues` via `estimateTravelAxisDeg` (error_detector.dart:58) e in `upwindVmgStats` (maneuver_detector.dart:125). `computeSpeedStats(track)` è eseguito in metrics_engine.dart:18 e di nuovo in error_detector.dart:68. `refineJumps` filtra tutta la lista `imu` per ogni salto (jump_refiner.dart:21-25, O(salti×N)); `detectIssues` filtra tutta `imu` per ogni manovra (error_detector.dart:47-48, O(manovre×N)); `upwindVmgStats` valuta `excludeRanges.any` per ogni punto (131, O(N×manovre)). Con N=10.800, 119 manovre e 22 salti (probe): ~2,6 M iterazioni solo per queste scansioni; `analyzeSession` misurato 83 ms su VM desktop.
- Scenario: Ingest di una sessione di 3h con molte virate: decine di milioni di operazioni evitabili sull'isolate UI (vedi #42) prima che il watch riceva l'ack; con l'ingest spostato su isolate resta comunque tempo CPU/batteria sprecato a ogni sessione ricevuta.
- Fix: Calcolare headings, asse di navigazione e speed stats una sola volta in `analyzeSession` e passarli alle funzioni; indicizzare `imu` per secondo (`bySecond` esiste già in foil_metrics.dart:37) e usare ricerca binaria/slicing per le finestre di salto/manovra; sostituire `excludeRanges.any` con un array booleano per punto.

#### N319 · low · `lib/metrics/metrics_engine.dart:21`

**Sessione wing senza finestre IMU: foil metrics a zero invece di assenti, e la media storica viene trascinata verso il basso**

- Evidenza: metrics_engine.dart:21-23 chiama sempre computeFoilMetrics per wing; foil_metrics.dart:34-36 ritorna FoilMetrics(0,0,0) se `imu.isEmpty`; MotionProvider.swift:50 `guard isDeviceMotionAvailable else { return }` esce in silenzio. session_detail_screen.dart:407-409 mostra '0:00' e 'Foil time · 0%'; history_screen.dart:338-346 include la sessione nelle medie (`foil != null` è vero) con foilRatio 0.
- Scenario: Sessione wing registrata senza campioni IMU: il dettaglio mostra 0:00 di foil e 0 pump/min come dato reale, e la media 'foil %' dello storico cala per una sessione senza dato.
- Fix: Ritornare `foil: null` quando `imu.isEmpty`; nella UI mostrare '—' per foil null ed escludere dalle medie di history.

### UI Flutter

#### N237 · critical · `lib/ui/screens/profile/profile_screen.dart:85`

**Nessuna cancellazione account in-app: nessuna RPC/Edge Function, nessuna riga UI, violazione certa di App Store 5.1.1(v) e del diritto all'oblio GDPR**

- Evidenza: grep -rniE 'delete_account|deleteAccount|deleteUser|admin\.deleteUser' su lib/, supabase/, ios/, docs/ → zero risultati. supabase/functions contiene solo `weather`. Le migration hanno solo `on delete cascade` da auth.users→profiles→sessions (core.sql:4,41) ma nessuna funzione che elimini auth.users (richiede service_role, mai nel client). Il footnote del Profilo (profile_screen.dart:84-86, renderizzato a :210) promette 'Delete your account any time, no email required' e ui-spec.md:282 lo prevede. Nessuna revoca del token Sign in with Apple (auth_repository.dart:137-162 gestisce solo sign-in/signOut). docs/notes/fase1b-vincoli-da-review.md:44 cita solo il signOut.
- Scenario: Utente crea account con Apple, pubblica sessioni, vuole eliminare tutto: nessuna azione disponibile; App Review (5.1.1(v): le app con creazione account devono offrire cancellazione in-app, incluso revoke token Sign in with Apple) rifiuta la build; l'utente EU non può esercitare l'art. 17 GDPR.
- Fix: Edge Function `delete-account` (verify_jwt ON, service_role server-side): 1) revoca token Apple via https://appleid.apple.com/auth/revoke; 2) rimuove `tracks/<uid>/*` e `avatars/<uid>/avatar.jpg` da Storage; 3) `auth.admin.deleteUser(uid)` (cascade su profiles/sessions/comments/follows/reactions/reports/blocked_users) dopo aver reso `spot_groups.created_by` ON DELETE SET NULL/CASCADE (audit #82). Riga 'Elimina account' nel Profilo con dialog di conferma, poi signOut locale e wipe del DB Drift opzionale. Aggiornare il footnote con testo veritiero.

#### N221 · high · `lib/ui/foundation/widgets/tolerance_note.dart:22`

**Copy tolleranza in app trascritto dal mockup e falso: '100 Hz' (il watch campiona a 50 Hz), '±0.2 m/±0.05 s/±0.3 kt' e 'Validated against WOO 3.0 over 240 jumps' senza alcuna calibrazione nel repo; ±0.2 anche hard-coded in 4 altre schermate**

- Evidenza: tolerance_note.dart:21-27 (copy canonico) mostrato in profile_screen.dart:149 ('Measurement & tolerance'), session_detail_screen.dart:281, jump_replay_screen.dart:456-457 e :676 ('METRES · ±0.2'). Realtà nel codice: MotionProvider.swift:51 `deviceMotionUpdateInterval = 0.02` = 50 Hz, non 100; quota baro a 1 finestra/secondo (ImuAggregator.swift:42); nessun dataset di calibrazione (test/fixtures contiene solo synth.dart sintetico; ios/KiteWatchCore/Tests solo stream sintetici); nessun confronto WOO. thresholds.dart:2-3 ammette 'valori iniziali euristici da tarare'. Viola la regola data-honesty del brief e svuota il Must 'tolleranza dichiarata in app' (spec §3, §6).
- Scenario: L'utente legge in Profile e in ogni dettaglio sessione che l'altezza è ±0.2 m validata su 240 salti contro WOO; i finding 1-4 mostrano errori di ordine del metro. Un beta tester con un WOO confronta e trova incoerenza: perdita di credibilità del brand 'affidabilità' e claim comparativo non sostenibile.
- Fix: Sostituire subito il copy con testo onesto ('Stima non ancora calibrata su dati reali; tolleranza in definizione col field test'), rimuovere il riferimento a WOO e il '100 Hz'; dopo la calibrazione (finding golden dataset) derivare i ± dai residui misurati e mostrarli come costanti in thresholds.dart.

#### N175 · high · `lib/ui/screens/coach/coach_screen.dart:58`

**Tab primaria Coach interamente mock (insight inventati, '14 SESSIONS', badge PRO, chat 'arrivo in fase 3'): fase 3 Coach non implementata, non pubblicabile (Guideline 2.1 + data honesty)**

- Evidenza: app_shell.dart:54 `_KiteTabItem('Coach', KiteIcon.coach)` = quarta tab. coach_screen.dart:58-59 legge `coachInsightsProvider`/`coachInsightsSessionCountProvider` (mock_providers.dart:72-78 → mock_data.dart:421-476: 'You land 40% harder coming out of toeside gybes', 'Foil time up 18%', '9 m is two sessions away', count 14). coach_screen.dart:157 `'$insightCount NEW INSIGHTS FROM $sessionCount SESSIONS'`; :168 `_ProBadge` mostra 'PRO' a ogni utente (:174-199). coach_chat_screen.dart:52 `_kThinkingReply = 'Coach is thinking… (arrivo in fase 3)'` appesa a ogni invio (:91-101); :165 nota privacy 'Coach only reads your own session data…' su feature inesistente. step2_level.dart:94-96 'This only shapes what Coach says to you'. Banner ANTEPRIMA presente (coach_screen:94, chat:148).
- Scenario: Reviewer apre la tab Coach: vede analisi 'dei tuoi 14 sessioni' con un solo/zero sessioni reali, badge PRO senza abbonamento, chatta e riceve 'arrivo in fase 3'. Apple 2.1 vieta demo/placeholder; l'utente reale legge diagnosi tecniche inventate sul proprio riding.
- Fix: Prima della submission: (a) fase 3 — Edge Function `coach` (DeepSeek, metriche pseudonimizzate) che genera insight reali dalle sessioni locali, empty state '—/Servono almeno N sessioni' quando mancano dati; oppure (b) feature flag che rimuove la tab Coach e la route /coach/chat dal build App Store. Rimuovere il badge PRO finché non esiste entitlement; togliere la frase su Coach da step2_level.

#### A15 · high · `lib/ui/screens/feed/feed_screen.dart:148`

**context.push('/history') dal Feed dirotta il branch Feed: la tab FEED resta bloccata sulla History**

- Evidenza: Working tree: lib/ui/screens/feed e lib/data/community non modificati (git status vuoto). feed_screen.dart:148 ancora `onGoToSessions: () => context.push(KiteRoutes.history)`. router.dart:93-100: `/history` è la root di uno StatefulShellBranch; app_shell.dart:32-37 fa `goBranch(index, initialLocation: index == currentIndex)`, quindi il reset del branch avviene solo ri-toccando la tab attiva. I siti confrontabili usano `context.go`: home_screen.dart:146 e :163, spot_screen.dart:189. Nessun test sul routerProvider reale per questo CTA (feed_test.dart:342-376 usa router piatto).
- Scenario: Utente loggato con feed vuoto, tab FEED → tocca 'VAI ALLE SESSIONI' (feed_screen.dart:243). Vede la History mentre la tab bar evidenzia ancora FEED. Tocca STATS, poi torna su FEED: il Feed non ricompare, resta la History senza alcun pulsante indietro. Esce solo ri-toccando FEED da FEED (reset del branch) o con la swipe-back iOS.
- Fix: Sostituire feed_screen.dart:148 con `context.go(KiteRoutes.history)`. Aggiungere test di regressione che monta `routerProvider` reale, va su /feed con feed vuoto + signed-in, tocca 'VAI ALLE SESSIONI' e asserisce `navigationShell.currentIndex == 1` / location `/history`.

#### N320 · high · `lib/ui/screens/feed/post_detail_screen.dart:274`

**Il composer dei commenti sta nel bottomNavigationBar dello Scaffold e finisce sotto la tastiera: l'utente scrive alla cieca**

- Evidenza: post_detail_screen.dart:274-281: `bottomNavigationBar: SafeArea(top: false, child: _Composer(...))`, Scaffold senza `resizeToAvoidBottomInset` esplicito (default true). Flutter 3.41.7 scaffold.dart `_ScaffoldLayout.performLayout` righe 1036-1056: `bottom = size.height`, bottomNavigationBar posizionato a `bottom - bottomWidgetsHeight`; solo il body usa `minInsets.bottom` (righe 1085-1091). Probe eseguito in package scratchpad (`probe_pkg/test/probe_test.dart`) con `viewInsets.bottom = 300` su 800×600: BAR = Rect(0,540,800,600), BODY = Rect(0,0,800,300) → la barra resta sotto l'inset tastiera. Stesso pattern in coach_chat_screen.dart:173.
- Scenario: Rider apre un post, tocca 'Add a comment…': la tastiera iOS si apre e copre TextField e bottone ↑. Il testo digitato non è visibile; l'unico invio possibile è il tasto 'send' della tastiera (onSubmitted riga 857). Con feedback zero l'utente crede che il composer sia sparito.
- Fix: Avvolgere il composer in `Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom))` dentro il `bottomNavigationBar`, oppure spostarlo nel body come ultimo figlio di una `Column(Expanded(scroll), _Composer)` così il resize del body lo porta sopra la tastiera. Applicare lo stesso fix a coach_chat_screen.dart:173. Test widget con `MediaQuery.copyWith(viewInsets: bottom 300)` che asserisce `getRect(composer).bottom <= screenHeight - 300`.

#### A16 · high · `lib/ui/screens/gear/gear_screen.dart:340`

**Il 'Diario' (quiver, note, sensazioni) è inutilizzabile: CTA senza handler e nessun editor**

- Evidenza: lib/ui/screens/gear/gear_screen.dart:286-317 `_AddButton` è una `Semantics(label:'Add gear')` + Container senza alcun GestureDetector/onTap (commento 288-289 'Deliberately has no onTap'); :340-372 CTA '+ ADD GEAR' dell'empty state è `Semantics(button:true)` + `DecoratedBox` senza handler (commento 340-346 lo dichiara visual-only). grep `.notes|.feeling` su lib/ui/ → 0 risultati; `updateMeta` (lib/data/sync/sync_service.dart:141) senza call site in lib/ui. Uniche insert su GearItems/SessionGear: lib/dev/dev_seed.dart:88 e :98, dietro `if (!kDebugMode) return;` (dev_seed.dart:40). Spec §3 Must: 'Diario: attrezzatura usata (quiver), condizioni, note, sensazioni' (docs/superpowers/specs/2026-08-03-kite-app-design.md:44).
- Scenario: Nuovo utente apre YOU → Gear / Quiver e trova 'No gear yet — add your quiver' con un grosso bottone ambra '+ ADD GEAR'. Lo preme: nessun feedback, nessuna schermata, nemmeno un ripple. Idem per il '+' in alto a destra. Il quiver resta vuoto per sempre (salvo dev_seed in debug) e la card gear del dettaglio sessione non mostrerà mai nulla; note e feeling restano permanentemente null.
- Fix: Implementare sheet crea/modifica/ritira gear (kind/name/sizeLabel su GearItems, DAO insert/update) dietro `_AddButton` (gear_screen.dart:280) e la CTA dell'empty state (:347); nel dettaglio sessione aggiungere editor note/feeling + picker gear (SessionGear) cablato su `SyncService.updateMeta`. Aggiungere widget test: tap '+ ADD GEAR' apre la sheet, salvataggio → riga in lista.

#### A17 · high · `lib/ui/screens/onboarding/onboarding_flow.dart:80`

**Home spot, sport e livello impostabili solo in onboarding, mai più modificabili**

- Evidenza: grep `setSport(|setLevel(|setHomeSpot(` su lib/: unici call site lib/ui/screens/onboarding/onboarding_flow.dart:75,76,80. Router: lib/ui/shell/router.dart:73 `if (onboardingDone && goingToOnboarding) return KiteRoutes.home;` (senso unico). Profile `_SettingsCard` (lib/ui/screens/profile/profile_screen.dart:780-834): righe Units, Lingua/Language, Appearance, Session privacy, Watch app, Measurement & tolerance, Export my data, Gear/Quiver — nessuna riga Home spot/Sport/Livello. Aggravante nel working tree: step3_home_spot.dart:145-146 CTA primaria 'Continue without one' rende lo skip la via principale, e home_screen.dart:121-133 collassa l'intera fascia spot quando `homeSpotId == null` → chi salta lo step non ha più alcuna affordance in tutta l'app per impostare uno spot (meteo per spot = Must, spec:45).
- Scenario: Rider salta lo step 'Your home spot' o si trasferisce di spot. Da quel momento la hero card di Home mostra permanentemente lo spot vuoto e 'Meteo non disponibile', il link 'FULL FORECAST ›' è un no-op silenzioso, la leaderboard resta su 'Tutti gli spot' e la pagina Spot è irraggiungibile. Lo stesso vale per uno sport o un livello dichiarati male: nessuna schermata dell'app permette di correggerli.
- Fix: Aggiungere in `_SettingsCard` tre `_SettingsRow` con onTap: 'Home spot' (sheet di ricerca riusando `spotSearchProvider` + `prefs.setHomeSpot`, con invalidazione di `homeSpotIdProvider`), 'Sport' (`setSport`, invalidare `leaderboardSportProvider`), 'Livello' (`setLevel`). In Home, quando `homeSpotId == null`, mostrare una CTA 'Imposta home spot' che apre la stessa sheet invece del nulla. Test: cambiare spot da Profile → Home mostra il nuovo nome.

#### N128 · high · `lib/ui/screens/paywall/paywall_screen.dart:470`

**Paywall mock (fase 3 non iniziata): CTA risponde 'Fase 2 — billing in arrivo', prezzi hardcoded da mock, nessun IAP/restore/link legali → rifiuto App Review 2.1 e 3.1.1/3.1.2**

- Evidenza: CTA `KitePrimaryButton(... onPressed: () => _showBillingSnack(...))` (riga 467-471) mostra lo snack `_kBillingComingSoon = 'Fase 2 — billing in arrivo'` (riga 47). Prezzi da `mockPaywallPricing` (lib/data/mock/mock_data.dart:617-622: 4.99 €/mese, 39 €/anno, trial 14 gg — diversi dalla decisione 34,99 €/anno) formattati in EUR hardcoded (`_euroLabel`, riga 415). Nessun package IAP in pubspec.yaml (righe 36-50). Raggiungibile dalla card abbonamento del Profile (`context.push(KiteRoutes.paywall)`, profile_screen.dart:967). Testo 'Cancel in two taps, in this app.' (riga 474) promette una gestione che non esiste.
- Scenario: Reviewer apre Profile → tocca la card 'Kite Pro' → paywall con prezzi → tocca il CTA → toast 'Fase 2 — billing in arrivo' → rifiuto per 2.1 (contenuto demo/incompleto) e 3.1.1/3.1.2 (abbonamento presentato senza IAP, senza restore, senza link Termini/Privacy).
- Fix: Fase 3: `in_app_purchase` con prodotti auto-renewable (mensile/annuale) creati in ASC, prezzi letti da StoreKit (localizzati), bottone 'Ripristina acquisti', link EULA + Privacy Policy nel paywall, validazione lato Supabase. Finché non è reale: rimuovere la route `/paywall` e la card abbonamento dal Profile (non basta il banner ANTEPRIMA per la review).

#### N173 · high · `lib/ui/screens/profile/profile_screen.dart:85`

**Footnote del Profilo afferma backup iCloud inesistente e versione 'v0.1.0 (1)' diversa dal build reale 1.0.0+3 (cancellazione account: vedi idx 237)**

- Evidenza: profile_screen.dart:84-86 `_kFootnote = 'v0.1.0 (1) · Sessions stored on device and in your iCloud. Delete your account any time, no email required.'`, renderizzato a riga 209-212. ios/Runner/Runner.entitlements contiene solo `com.apple.developer.applesignin` e `healthkit`, nessun iCloud/ubiquity; Info.plist non ha chiavi iCloud. `grep -rni deleteAccount|delete_account|elimina account` su lib/ e supabase/ → 0 risultati (supabase/functions contiene solo `weather`); auth_repository.dart non ha alcun metodo di cancellazione. pubspec.yaml:19 `version: 1.0.0+3` (commit 'bump: build 3'), non 0.1.0 (1).
- Scenario: Utente (o reviewer Apple) legge nel Profilo che può 'cancellare l'account in qualsiasi momento' e che le sessioni sono su iCloud: cerca il comando e non esiste; l'app usa Sign in with Apple quindi Apple richiede un flusso di cancellazione in-app → rifiuto in review. Versione mostrata diversa da quella del build.
- Fix: 1) Rimuovere la frase iCloud (o implementare davvero il backup). 2) Implementare 'Elimina account': Edge Function `delete_account` (service_role, `auth.admin.deleteUser` + cascade già presente su profiles) + riga Settings con conferma + signOut locale + wipe DB/prefs. 3) Leggere versione/build da `package_info_plus` invece della costante.

#### A18 · high · `lib/ui/screens/profile/profile_screen.dart:349`

**Nessun logout raggiungibile: AuthRepository.signOut() non ha alcun call site in lib/**

- Evidenza: grep -rn signOut lib/ → solo lib/data/remote/auth_repository.dart:36 (interfaccia), :64 (adapter), :164 (AuthRepository.signOut): zero call site. grep -rniE 'logout|Esci|Elimina account|deleteAccount' lib/ supabase/ = 0. profile_screen.dart:349 `onTap: signedIn ? null : onSignInTap` — da loggati la riga account è inerte; doc comment :45 "no tap action yet". `_SettingsCard` :788-834 non ha alcuna riga account. Peggio: il footer `_kFootnote` :84-86 dichiara "Delete your account any time, no email required" senza che esista alcuna cancellazione.
- Scenario: L'utente accede con Sign in with Apple per pubblicare una sessione, poi presta o vende il telefono, o vuole passare a un altro Apple ID. Va su Profilo: la riga account mostra la sua email con il pallino verde ma non e cliccabile (`onTap: null`), e in Settings non esiste nessuna voce di uscita. Chi ha il telefono resta loggato sul suo account community e puo pubblicare, commentare e seguire a suo nome. Unica via d'uscita: disinstallare l'app. In piu, un'app che consente la creazione di account senza offrire la cancellazione dell'account e un blocco noto in App Review (Guideline 5.1.1(v)).
- Fix: 1) `_AccountRow` (profile_screen.dart:317-353): da loggati `onTap` apre un ActionSheet con "Esci" → `await ref.read(authRepositoryProvider)?.signOut()`; poi `ref.invalidate` di myProfileProvider, feedPostsProvider, blockedUserIdsProvider, leaderboard/spot-group provider (authUserProvider emette già null via userChanges). Decidere esplicitamente il destino dell'outbox non pubblicata (sync_service). 2) "Elimina account": RPC/Edge Function `delete_account` (service_role lato server, cascata su profiles/sessions/follows/blocked_users/reports + storage avatars) + voce in settings con doppia conferma; obbligatoria per App Review 5.1.1(v). 3) Aggiornare `test/ui/profile_paywall_test.dart` (account row) e correggere il footer :85-86.

#### A19 · high · `lib/ui/screens/profile/profile_screen.dart:962`

**Profilo mostra a tutti un abbonamento Pro "ACTIVE" mock, senza banner ANTEPRIMA**

- Evidenza: profile_screen.dart:166-168 `ref.watch(subscriptionStatusProvider)` → mock_providers.dart:96-97 → mock_data.dart:565-570 `isActive: true, planLabel: 'Kite Pro', renewsOnLabel: 'RENEWS 12 SEP', priceLabel: '39€/YR'`. `_SubscriptionCard` :962 `statusWord = isActive ? 'ACTIVE' : 'INACTIVE'`, :997 stampa `'$statusWord · renewsOnLabel · priceLabel'` incondizionatamente. grep PreviewBanner lib/ → nessuna occorrenza in profile_screen.dart (solo coach_screen, coach_chat_screen, paywall_screen). test/ui/profile_paywall_test.dart:334 congela `'ACTIVE · RENEWS 12 SEP · 39€/YR'`.
- Scenario: Utente appena installata l'app, mai passato dal paywall e senza alcun sistema di billing esistente: apre la tab YOU e sotto SETTINGS legge "Kite Pro / ACTIVE · RENEWS 12 SEP · 39€/YR". Nessun banner sulla schermata segnala che è un mock; crede di avere un abbonamento a pagamento attivo in rinnovo il 12 settembre.
- Fix: Fino al billing StoreKit (fase 3): in `ProfileScreen.build` montare `PreviewBanner(colors: colors, text: 'Anteprima · billing in arrivo')` sopra `_SubscriptionCard` (:207) e portare `mockSubscriptionStatus` a `isActive: false` con `renewsOnLabel`/`priceLabel` vuoti (renderizzare la seconda riga solo se non vuoti). Aggiornare profile_paywall_test.dart:328-334. Nota: il prezzo mock '39€/YR' contraddice anche il listino deciso (34,99 €/anno).

#### N37 · high · `lib/ui/screens/session/session_detail_screen.dart:223`

**Editing/crop delle tracce e cancellazione sessione locale assenti (Must §3, §8 "anti dati auto/spuri")**

- Evidenza: _MapPlate (session_detail_screen.dart:223, 616) è solo visualizzazione; SessionDao (session_dao.dart:20-51) espone solo insertFullSession/allSessions/sessionById/watchSessions, nessun update di track/metrics né delete; SyncService.updateMeta (sync_service.dart:141-164) tocca solo notes/feeling/visibility. grep -ri 'crop|trim' su lib/ → nessuna implementazione.
- Scenario: Il rider dimentica il Watch acceso in auto verso casa: la sessione include 20 km a 90 km/h → top speed e distanza assurde, PB falsi, leaderboard inquinata; non può né tagliare la coda né eliminare la sessione.
- Fix: Sheet 'Modifica traccia' con range slider su tMs (anteprima sulla mappa) → `analyzeSession` sul sottoinsieme → SessionDao.replaceTrackAndMetrics (nuovo metodo) consentito solo se publishedAt==null (immutabilità post-publish); per sessioni pubblicate: delete remoto (policy sessions_delete_own esiste) + ripubblicazione. Aggiungere SessionDao.deleteSession con conferma.

#### A21 · high · `lib/ui/screens/session/session_detail_screen.dart:1223`

**Il bottom sheet "ALL N JUMPS" non scrolla: i salti oltre l'ottavo sono irraggiungibili**

- Evidenza: lib/ui/screens/session/session_detail_screen.dart:1204 `showModalBottomSheet<void>(` senza `isScrollControlled`; :1213-1215 `Column(mainAxisSize: MainAxisSize.min` ; :1223 `for (var i = 0; i < jumps.length; i++) ...[` costruisce `_JumpRow` eager; nessun `ListView`/`SingleChildScrollView`/`DraggableScrollableSheet` nel builder (grep su file: gli unici SingleChildScrollView sono a :201, il corpo schermata). `_HeroJumpCard.onReplay` naviga ancora sempre su `bestJumpIndex` (:253-255); `_TopBar` di jump_replay_screen.dart:530-575 espone solo `onClose`, nessun prev/next. test/ui/session_detail_test.dart non ha test sul sheet (grep 'Scrollable'/'All .* jumps' → 0).
- Scenario: Sessione con 20 salti su iPhone 14 (390x844). L'utente tocca "ALL 20 JUMPS": il sheet apre e mostra i salti #1..#8; in debug compare la striscia di overflow, in release il resto viene clippato in silenzio. Il sheet non scrolla, quindi i salti #9..#20 non sono raggiungibili in nessun modo e il Jump Replay per quei salti diventa inaccessibile, in contraddizione con la label "ALL 20 JUMPS" appena toccata.
- Fix: In `_showJumpsSheet` (session_detail_screen.dart:1198-1240): `isScrollControlled: true`, avvolgere in `ConstrainedBox(maxHeight: MediaQuery.sizeOf(context).height * 0.85)` e sostituire il `for` con `ListView.separated` (header `MonoLabel('All N jumps')` fisso sopra, `Expanded`/`Flexible` sulla lista). Test widget con 20 salti su 390x844: `find.descendant(of: BottomSheet, matching: Scrollable)` trova 1 widget e `tester.takeException()` è null; scroll fino a 'Jump 20'.

#### A23 · high · `lib/ui/screens/session/session_detail_screen.dart:1473`

**CTA "Pubblica sessione" preselezionato su Privata e selettore che sparisce al primo tap**

- Evidenza: session_detail_screen.dart:1473 `int _segmentIndex = 0;`, :1479 `_segmentIndex = _indexForVisibility(widget.visibility);` con `widget.visibility` da :153 `liveSelf?.visibility ?? 'private'` → indice 0 = 'Privata' (`_kVisibilityLabels` :1444) per ogni sessione mai pubblicata. `_publish` :1509-1512 chiama `sync.publishSession(widget.sessionId, _kVisibilityValues[_segmentIndex])`; sync_service.dart:120 scrive `syncStatus: const Value('queued')` → `neverPublished` diventa false e il segmented control sparisce (:1528-1542). Nessuna modifica nel working tree su questo file (git status non lo elenca).
- Scenario: L'utente apre la sessione PB e tocca 'Pubblica sessione' senza notare il segmented control (l'affordance primaria è il bottone). La sessione va in queued→synced, la UI mostra 'Pubblicata' col pallino verde, traccia e metriche consumano banda e quota Storage/DB, ma la riga non compare né in `leaderboard_mv` né nel feed (RLS), e non esiste più alcun controllo per cambiare la visibilità.
- Fix: In `_PublishSectionState.initState` (session_detail_screen.dart:1476-1480) preselezionare 'followers' (o 'public') quando `widget.syncStatus == 'local'` e la visibilità è ancora il default 'private'; aggiungere sotto il selettore una caption che spiega cosa vede chi ('Privata: solo tu — non compare in classifica/feed'). Combinare col fix di #20 (selettore persistente dopo la pubblicazione). Test: sessione mai pubblicata → selectedIndex != 0; tap 'Pubblica sessione' accoda con la visibilità mostrata.

#### A22 · high · `lib/ui/screens/session/session_detail_screen.dart:1521`

**Sessione pubblicata: visibilità non più modificabile e nessun modo di rimuoverla**

- Evidenza: Stessa catena di #20: session_detail_screen.dart:1521 `neverPublished`, :1528 `if (neverPublished)`, :1541-1542 else → `_SyncStatusRow` ('In coda…'/'Pubblicata', :1551-1572) di sola lettura. `visibility` arriva da :153 `liveSelf?.visibility ?? 'private'` e `syncStatus` da :154. Nessun call site di `updateMeta` in lib/ (grep) e nessuna API client di delete remoto: grep -rn -i 'delete.*account|deleteUser|delete_user' lib/ supabase/ → 0 hit; sync_service.dart:95-175 espone solo publishSession/updateMeta.
- Scenario: Rider seleziona 'Pubblica' invece di 'Follower' e conferma. La traccia GPS del suo spot e le metriche diventano visibili anche ad anon (policy `sessions_public_select`). Riaprendo il dettaglio, il segmented control è sparito e resta solo il pallino verde 'Pubblicata': non ha alcun modo in-app di riportare la sessione a Privata né di rimuoverla dalla community.
- Fix: Oltre al selettore post-pubblicazione (#20): aggiungere in `_PublishSection` un'azione distruttiva 'Rimuovi dalla community' che accoda un nuovo kind outbox `delete_session_remote` (SyncService + SyncApi + SupabaseSyncApi: `delete from sessions where id = :id` via policy `sessions_own`), rimette `syncStatus='local'` e `publishedAt=null` sulla riga locale lasciando intatti traccia e metriche. Dialog di conferma. Test su SyncService per il nuovo kind.

#### A20 · high · `lib/ui/screens/session/session_detail_screen.dart:1528`

**`updateMeta` non ha alcun chiamante: la visibilita di una sessione pubblicata non e piu modificabile (impossibile tornare privati)**

- Evidenza: lib/ui/screens/session/session_detail_screen.dart:1521 `final bool neverPublished = widget.syncStatus == 'local';`, :1528 `if (neverPublished) ...[` racchiude KiteSegmentedControl (1529-1534) e KiteOutlineButton 'Pubblica sessione' (1536-1540); ramo else :1541-1542 solo `_SyncStatusRow`. `grep -rn updateMeta lib/ test/` (escluso sync_service.dart): unico riferimento in lib/ è il commento lib/main.dart:53; chiamate solo in test/data/sync_service_test.dart:443,476. `OutboxDao.pendingFor` (lib/data/sync/outbox_dao.dart:30) ancora senza chiamanti (solo commento sync_service.dart:126). `SyncService.updateMeta` (sync_service.dart:141-162) fa `_outboxDao.enqueue` incondizionato a :161. Nessuna UI notes/feeling in lib/ui/.
- Scenario: Utente apre la sessione, sceglie 'Pubblica' con visibilita 'Pubblica' e la pubblica. Poi si accorge di aver esposto traccia GPS e spot di casa e vuole rimetterla su 'Privata'. Riapre la scheda: `syncStatus` ora e 'queued'/'synced', quindi il segmented control Privata/Follower/Pubblica non viene piu costruito e resta solo la riga 'Pubblicata'. Non esiste alcuna schermata dell'app che permetta di abbassare la visibilita, ne di cancellare la sessione dal feed pubblico, pur essendo la funzionalita implementata interamente lato client e lato server (con tanto di policy di sicurezza dedicate).
- Fix: In `_PublishSectionState.build` (session_detail_screen.dart:1519-1546) rendere `KiteSegmentedControl` sempre visibile; quando `!neverPublished` l'`onChanged` deve chiamare `ref.read(syncServiceProvider)!.updateMeta(widget.sessionId, visibility: _kVisibilityValues[i])` (con `ensureSignedIn` gate) e mostrare `_SyncStatusRow` sotto. In `SyncService.updateMeta` (sync_service.dart:161) usare `OutboxDao.pendingFor(kind: update_session_meta, refId)` per non accodare duplicati. Aggiungere sezione notes/feeling (TextField + rating) cablata su `updateMeta`. Test widget: sessione 'synced' mostra il selettore e il tap accoda `update_session_meta`.

#### A24 · high · `lib/ui/screens/spot/spot_screen.dart:51`

**Tab meteo etichettate TODAY/TUE/WED su bucket relativi oggi/+1/+2**

- Evidenza: lib/ui/screens/spot/spot_screen.dart:51 `const List<String> _kDayTabLabels = ['TODAY', 'TUE', 'WED'];` ancora costante; usata a :441 `MonoLabel('${_kDayTabLabels[dayIndex]} · KT')` e :443-448 `KiteSegmentedControl(labels: _kDayTabLabels ...)`. I bucket sono relativi: spot_screen.dart:154-156 `[weather.hourly, weather.hourlyTue, weather.hourlyWed]`; lib/data/community/weather_providers.dart:149-154 `today = DateTime(nowLocal...)`, `offset = day.difference(today).inDays`, bucket 0/1/2; :159-161 li assegna a hourly/hourlyTue/hourlyWed. Nessun `_abbrev`/`weekday` nel file (grep → 0).
- Scenario: Venerdì un rider apre lo spot per pianificare il weekend, tocca "TUE" e vede in realtà le previsioni di sabato, con l'intestazione della card che conferma "TUE · KT". Pianifica (o rinuncia a) una sessione basandosi sul giorno sbagliato.
- Fix: Sostituire la costante con una funzione `List<String> _dayTabLabels(DateTime nowLocal)` → `['TODAY', 'TOMORROW', abbrev(nowLocal.add(2 giorni))]` (abbrev EN/IT a 3 lettere, coerente col fuso dello spot quando #11 sarà risolto); usarla sia nel titolo (:441) sia nel segmented control (:445). Rinominare `hourlyTue/hourlyWed` in `hourlyDay1/hourlyDay2` in `WeatherSnapshot`. Test spot_test.dart: con clock finto di venerdì la seconda tab è 'TOMORROW'/'SAT', mai 'TUE'.

#### N273 · medium · `lib/ui/foundation/tokens.dart:157`

**Palette light: `signal` #B87500 sotto 4.5:1 (CTA primario testo chiaro su ambra 3.43:1, label ambra 9px 3.4–3.8:1); badge C light 4.22:1; spec dichiara erroneamente 4.5 su bianco**

- Evidenza: tokens.dart:146 `bgInk: #F2F5F4`, :147 `bgSurface: #FFFFFF`, :157 `signal: #B87500`. Rapporti WCAG calcolati (script scratchpad/contrast.py): signal su bgInk 3.43:1, su bianco 3.76:1, su bgRaised 2.84:1; testo bgInk su fondo signal (KitePrimaryButton, kite_buttons.dart:45-47 `backgroundColor: colors.signal, foregroundColor: colors.bgInk`, label 11px) 3.43:1. ui-spec.md:56 dichiara 'Darkened … for 4.5:1 on white' ma il valore misurato è 3.76. Testo 9–9.5px in signal: home_screen.dart:356 (MonoLabel 'Home spot'), :449 (window label), spot_screen.dart:336, post_detail_screen.dart:414, session_detail_screen.dart:998, history_screen.dart:583, app_shell.dart:100 (tab attiva 8px), forecast_bars.dart:91, leaderboard_screen.dart:289/325. grade_badge.dart:26 alert su alert@16%: light 4.22:1. Spec ui-spec.md:96 'contrast ≥4.5:1 body'.
- Scenario: Dispositivo in light mode ('sunlight') sulla spiaggia: il bottone CONTINUE / START RIDING / SEND IT ha testo scuro su ambra a 3.4:1, e tutte le etichette ambra 9px (HOME SPOT, BEST WINDOW, NEW PB, tab attiva) sono sotto soglia — proprio nella condizione di massima luce per cui il tema è pensato.
- Fix: Scurire `KiteColors.light.signal` fino a ≥4.5:1 su #F2F5F4 e su bianco (es. ~#8F5B00, verificare 4.5:1 anche per bgInk-su-signal del bottone) o usare testo bianco sul bottone in light; alzare l'alpha del fondo badge C a ~0.25 o usare `alert` più scuro in light; aggiungere test in tokens_test.dart che asserisca i rapporti WCAG per ogni coppia testo/fondo usata.

#### N272 · medium · `lib/ui/foundation/widgets/forecast_bars.dart:44`

**Grafici (forecast oraria in primis, max height, arco replay, traccia, progress bar) senza semantica VoiceOver: i valori non sono mai esposti come testo**

- Evidenza: Grep su lib/ di `semanticsBuilder|MergeSemantics|ExcludeSemantics|semanticsLabel|semanticsValue`: 0 risultati. Grafici senza Semantics: forecast_bars.dart:44-65 (Row di Container per ora, solo etichette ore ogni 3h a spot_screen.dart:420-422, nessuna a home_screen.dart:431), wind_rose.dart:37 CustomPaint, history_screen.dart:592 `_MaxHeightPainter`, coach_screen.dart:445, jump_replay_screen.dart:407 `_AltitudeArcPainter`, session_detail_screen.dart:650-669 `_TrackPainter` (modalità FOIL = colore cyan vs grigio, senza legenda), home_screen.dart:762, post_detail_screen.dart:459, gear_screen.dart:640-668, coach_chat_screen.dart:345-363, metric_tile.dart:214 `LinearProgressIndicator` senza `semanticsLabel/semanticsValue`.
- Scenario: Utente VoiceOver apre la Home o lo Spot: della previsione oraria (feature Must) sente solo 'BEST WINDOW 15–18' quando esiste; nessun valore orario, nessuna direzione vento dalla rosa, nessun trend in History, nessuna altezza dell'arco nel replay — i grafici sono buchi muti nell'ordine di lettura.
- Fix: Aggiungere a ogni chart un `Semantics(label: <riassunto testuale>)` (es. ForecastBars: 'Vento orario: 08 12kt, 09 14kt… finestra migliore 15–18'; WindRose: 'Direzione vento SSE, 157°'; MaxHeight: 'Ultime 8 sessioni: 6.1, 7.2… m, PB 8.42'), passare `semanticsLabel/semanticsValue` al LinearProgressIndicator, e marcare come decorativi (ExcludeSemantics) gli sparkline puramente ornamentali.

#### N276 · medium · `lib/ui/foundation/widgets/kite_chips.dart:31`

**KiteChip (filtri Feed/Leaderboard/Gear) ha tap target ~28px di altezza, sotto il minimo 48×48 della ui-spec**

- Evidenza: kite_chips.dart:31-35 `InkWell(onTap, child: Container(padding: EdgeInsets.symmetric(horizontal: 11, vertical: 8), child: Text(fontSize: 9.5)))` — nessun ConstrainedBox/minHeight (a differenza di `_ToggleChip` session_detail_screen.dart:768-769 e `_TapLink` home_screen.dart:634-635 che padano a 48). Altezza risultante ≈ 9.5×1.3 + 16 ≈ 28px. Usato via KiteFilterRow in feed_screen.dart:109-114 (SPOT/FOLLOWING), leaderboard_screen.dart:129-134 (5 chip metrica), gear_screen.dart:167-173 (5 categorie). ui-spec.md:96 'min tap target 48×48'.
- Scenario: Sulla leaderboard, con mani bagnate o guanti, l'utente prova a toccare 'AIRTIME' e manca il chip alto 28px; VoiceOver/Switch Control segnalano target sotto la HIG (44pt).
- Fix: In KiteChip avvolgere il Container in `ConstrainedBox(constraints: BoxConstraints(minHeight: 48))` con `alignment: center` (mantenendo il disegno del chip a 28px) oppure aumentare il padding verticale; coprire con `expectLater(tester, meetsGuideline(iOSTapTargetGuideline))` nei test dei tre screen.

#### A55 · medium · `lib/ui/foundation/widgets/login_sheet.dart:49`

**Sheet dismissibile mentre il login e in volo: l'accesso riesce ma ensureSignedIn ritorna false e il chiamante scarta l'azione**

- Evidenza: login_sheet.dart:40-48 `showModalBottomSheet<bool>` senza `isDismissible`/`enableDrag` (default true); :49 `return signedIn ?? false;` — nessuna riconciliazione con lo stato auth reale. `_submitting` (:63) influenza solo `Opacity` :145 e `onPressed: null` :150-152; nessun `PopScope`. `_signInWithApple` :68-70: se il sheet è già chiuso `if (!mounted) return;` salta il `pop(true)` ma la sessione Supabase è ormai persistita (auth_repository.dart:157-161). Chiamanti che scartano l'azione su false: session_detail_screen.dart:1503, feed_screen.dart:63, post_detail_screen.dart:93/112, spot_screen.dart:516, mini_profile_sheet.dart:102, report_block_sheet.dart:103/125.
- Scenario: Su rete lenta l'utente tocca "Pubblica sessione", completa Sign in with Apple con Face ID, il foglio nativo si chiude e resta il LoginSheet con il bottone sbiadito mentre la POST a /auth/v1/token e in volo; per impazienza lo trascina via. `_publish` (lib/ui/screens/session/session_detail_screen.dart:1503-1504) riceve `signedIn == false` e fa `return` dentro il `try`: `sync.publishSession` non viene mai chiamata, la sessione non entra in outbox e nessun messaggio spiega perche. Il Profilo intanto mostra l'account collegato: l'utente e loggato ma la sua sessione non e stata pubblicata. Stesso esito per ogni altro chiamante del gate (feed_screen.dart:63, post_detail_screen.dart:93 e 112, spot_screen.dart:516, mini_profile_sheet.dart:102, report_block_sheet.dart:103 e 125).
- Fix: (1) login_sheet.dart:49 → `return signedIn ?? (ref.read(authRepositoryProvider)?.currentUser != null);` (`currentUser` è sincrono, auth_repository.dart:124). (2) In `_LoginSheetState.build` avvolgere il body in `PopScope(canPop: !_submitting)` e/o passare `isDismissible: false, enableDrag: false` in `ensureSignedIn` mentre `_submitting`. Test in test/ui/login_sheet_test.dart per il caso dismiss-durante-request.

#### N53 · medium · `lib/ui/foundation/widgets/mini_profile_sheet.dart:100`

**Nessuna ricerca rider né liste follower/following: si può seguire solo chi compare nel feed**

- Evidenza: grep -ri 'searchUsers|searchProfiles|followersList|FollowersScreen' su lib/ → 0; ProfileApi (profile_repository.dart:127-131) ha solo count/isFollowing/follow/unfollow; mini_profile_sheet.dart:199-201 mostra i contatori Follower/Following come celle statiche; il follow avviene solo da _handleFollowTap (riga 100) aperto dal feed/commenti.
- Scenario: Un amico dice 'seguimi su Kite' → non esiste un modo per cercarlo per username; i contatori follower non aprono nulla.
- Fix: RPC `search_profiles(p_query)` (ilike su username/display_name, limit 20) + campo ricerca nel Feed; RPC/select `followers_of`/`following_of` con schermata lista (tap sui contatori); riuso di MiniProfileSheet.

#### A56 · medium · `lib/ui/foundation/widgets/report_block_sheet.dart:134`

**Il dialog di blocco promette uno sblocco 'dalle impostazioni' che non esiste**

- Evidenza: report_block_sheet.dart:134 copy invariata: 'Non vedrai più i suoi contenuti. Puoi sbloccarlo in seguito dalle impostazioni.' grep -rniE 'unblock|sblocc' lib/ supabase/ → solo quella riga. profile_repository.dart:140 (interfaccia) e :241-243 (insert su blocked_users) espongono solo `block`; nessuna delete. `_SettingsCard` profile_screen.dart:788-834 senza riga 'Utenti bloccati'. Policy `blocked_own ... for all` (social.sql:114) consentirebbe già la delete.
- Scenario: Rider blocca per sbaglio un compagno di spot dal mini-profilo (la voce è adiacente a 'Segnala'), rassicurato dal dialog che potrà sbloccarlo dalle impostazioni. In YOU non esiste nessuna sezione utenti bloccati: da quel momento non vede più post né commenti di quella persona e non può nemmeno raggiungerne il mini-profilo dal feed, perché i suoi post sono filtrati via da `blockedUserIdsProvider`.
- Fix: Aggiungere `unblock({blockerId, blockedId})` a `ProfileApi`/`SupabaseProfileApi`/`ProfileRepository` (delete su blocked_users where blocker_id/blocked_id) + `unblockUserAndRefreshFeed` in feed_providers.dart (invalidate blockedUserIdsProvider + feedPostsProvider come blockUserAndRefreshFeed :200-202). Nuova riga 'Utenti bloccati' in `_SettingsCard` che apre una lista (query blocked_users join profiles) con azione Sblocca. Quick-fix alternativo: correggere la copy :134.

#### A60 · medium · `lib/ui/screens/feed/feed_screen.dart:59`

**I filtri SPOT/FOLLOWING del feed non filtrano nulla**

- Evidenza: feed_screen.dart:57-59: `_filterIndex` commentato 'Visual only'; righe 109-114 `KiteFilterRow(labels: ['SPOT','FOLLOWING'], onChanged: (i) => setState(() => _filterIndex = i))` — unico uso. feed_providers.dart:86, 99, 115: `repo.fetchFeed(limit:, blockedUserIds:)` senza filtro; feed_repository.dart:90 `fetchFeedPage({before, limit})` non ha parametri spot/following. ui-spec.md:238 dichiara il feed 'filterable by spot/following'.
- Scenario: Rider apre Feed, vede una lista mista di sessioni pubbliche di sconosciuti e tocca FOLLOWING per vedere solo chi segue: la chip si accende ma la lista resta identica, stessi post nello stesso ordine. Ripete il tap credendo di aver sbagliato mira.
- Fix: Rendere `feedPostsProvider` una family (o aggiungere `FeedFilter` allo stato del notifier) e propagare il filtro a `FeedApi.fetchFeedPage`: SPOT → `.eq('spot_id', homeSpotId)` (chip disabilitata se `homeSpotId == null`), FOLLOWING → `.inFilter('user_id', followeeIds)` letti da `follows`. Se fuori scope immediato: rimuovere/disabilitare le chip invece di lasciarle interattive senza effetto.

#### A59 · medium · `lib/ui/screens/feed/feed_screen.dart:67`

**"Carica altri": fallimento senza feedback e con eccezione asincrona non gestita**

- Evidenza: feed_screen.dart:67-74: `_handleLoadMore` ha solo `try { await ...loadMore(); } finally {...}`, nessun `catch`; invocato come `onPressed` a riga 174 con Future non osservato. feed_providers.dart:113-126: `loadMore` ha anch'esso solo `try/finally`. Contrasto con post_detail_screen.dart:96-106 (`_handleSendIt` con catch + toast).
- Scenario: Con connessione instabile l'utente preme "Carica altri": l'etichetta lampeggia e torna com'era, nessun post nuovo, nessun messaggio. Ripreme più volte credendo che il feed sia finito o che l'app sia bloccata.
- Fix: Aggiungere in `_handleLoadMore` un `catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(... 'Impossibile caricare altri post. Riprova.') }` prima del `finally`; opzionalmente in `loadMore()` catturare e lasciare lo stato corrente intatto. Test con `_FakeFeedApi` che lancia sulla seconda pagina: nessuna eccezione da `takeException`, SnackBar visibile.

#### A57 · medium · `lib/ui/screens/feed/feed_screen.dart:143`

**Feed mostra "Il feed è vuoto" quando una pagina intera è filtrata dai blocchi, nascondendo "Carica altri"**

- Evidenza: feed_screen.dart:143-149: `if (state.posts.isEmpty) return _EmptyFeed(...)` senza guardare `state.hasMore`; il bottone 'Carica altri' vive solo nel ramo non-vuoto (righe 169-175). feed_repository.dart:309-316: taglia a `limit` e POI filtra `blockedUserIds`; `hasMore` (riga 310) riflette solo il server. feed_providers.dart:76-89/92-103/107-127: nessun ciclo che garantisca almeno un post visibile.
- Scenario: L'utente segue pochi rider e blocca il più prolifico. Le prime 20 righe restituite dal server (limit+1 = 21, `hasMore` true) sono tutte sue: `posts` esce vuoto. Il feed mostra "Il feed è vuoto — segui altri rider o pubblica una sessione" con la CTA "Vai alle sessioni", nonostante nelle pagine successive ci siano post visibili, e nessuna interazione permette di arrivarci.
- Fix: In feed_screen.dart:143 mostrare `_EmptyFeed` solo se `state.posts.isEmpty && !state.hasMore`; con lista vuota e `hasMore` true renderizzare comunque il bottone 'Carica altri'. In aggiunta (M): in `FeedPostsNotifier.build/refresh/loadMore` ciclare `repo.fetchFeed` finché `page.posts.isNotEmpty || !page.hasMore`, così il filtro client-side non produce mai una pagina visibile vuota. Test: 21 righe server tutte di un autore bloccato + 1 visibile in pagina 2.

#### A58 · medium · `lib/ui/screens/feed/feed_screen.dart:328`

**Il feed disegna lo stesso tracciato decorativo su ogni post reale**

- Evidenza: feed_screen.dart:325-328: `if (post.isSpotRecord) _HeroRecordInline else [_MapSparklineStrip(colors: colors), ...]`; `_MapSparklineStrip` (458-483) e `_TrackSparklinePainter` (491-554) hanno solo `trackColor`/`dotColor`, path e cerchi a coordinate costanti (`p(14,68)`, `p(96,32)`, `p(274,30)`), doc 485-490 'transcribed from the mockup's SVG path'. feed_repository.dart:403-405: `isSpotRecord: false` sempre. Banner ANTEPRIMA rimosso (doc di libreria righe 10-12).
- Scenario: Un rider scorre il feed: ogni card mostra la stessa identica polilinea sul plate `bg.map` con i due punti amber nelle stesse posizioni. Interpreta il disegno come la traccia GPS della sessione di quel rider su quello spot.
- Fix: Rimuovere `_MapSparklineStrip` da `_FeedCard` (riga 328) e il painter finché non esiste una serie reale; in alternativa passare a `_TrackSparklinePainter` una `List<Offset>` derivata da dati veri (richiede colonna/aggregato server-side, non presente in `_kFeedSelect` 172-175). Rispetta la regola data-honesty del brief.

#### N67 · medium · `lib/ui/screens/feed/feed_screen.dart:374`

**Avatar caricato dal profilo mai mostrato in feed, post detail, commenti e leaderboard (cerchi vuoti)**

- Evidenza: feed_repository.dart:173 la select include `avatar_url` ma `FeedPost` (community_models.dart:27-46) non ha alcun campo avatar e il mapping a 399/430 usa solo `_authorName`; la select commenti (feed_repository.dart:218) non chiede avatar_url; leaderboard_providers.dart:195-202 mappa solo display_name sebbene l'RPC restituisca avatar_url (leaderboard.sql:120-122) e `LeaderboardEntry` (community_models.dart:247-267) non abbia il campo. UI: feed_screen.dart:374-382, post_detail_screen.dart:322-330 e 721-725, leaderboard_screen.dart:293-301 e 467-471 sono `Container` vuoti. Solo profile_screen.dart:405 e mini_profile_sheet.dart:149 rendono l'immagine.
- Scenario: Utente carica l'avatar da 'Modifica profilo' (upload riuscito, bucket `avatars`), apre il feed: la propria card e quelle degli altri mostrano un cerchio grigio; la funzione avatar risulta inutile fuori dal profilo.
- Fix: Aggiungere `avatarUrl` a FeedPost/Comment/LeaderboardEntry, selezionarlo nelle query (comments: `profiles!inner(username,display_name,avatar_url)`), rendere un `_AvatarCircle` condiviso con fallback iniziale.

#### A62 · medium · `lib/ui/screens/feed/post_detail_screen.dart:109`

**Invio commento: un errore di rete non mostra nulla e lascia un'eccezione async non gestita**

- Evidenza: post_detail_screen.dart:115-123: `_handleSend` cattura solo `on FeedValidationException catch (e)`; nessun `catch (_)`. feed_repository.dart:276-282: `addComment` rilancia ogni `PostgrestException` con codice != 23514; errori di rete risalgono identici. Call site `onSend: _handleSend` (riga 279) scarta il Future. `_handleSendIt` (96-106) ha invece il catch + toast.
- Scenario: L'utente scrive un commento e tocca invia su rete instabile. La richiesta fallisce: nessuna SnackBar, il testo resta nel composer (`_composerController.clear()` alla riga 115 non viene mai raggiunto), il bottone torna attivo. L'utente ritocca invia più volte senza feedback; in console appare un'eccezione asincrona non gestita.
- Fix: Aggiungere dopo `on FeedValidationException` un `catch (_) { if (mounted) _showToast(context, 'Non è stato possibile inviare il commento. Riprova.'); }`. Test: `_FakeFeedApi` con `throwOnComment`, verificare `takeException() == null` e SnackBar presente, testo del composer non svuotato.

#### A63 · medium · `lib/ui/screens/feed/post_detail_screen.dart:184`

**Errore/loading dei commenti mascherato da "0 comments"**

- Evidenza: post_detail_screen.dart:183-184: `ref.watch(postCommentsProvider(widget.postId)).valueOrNull ?? const []` collassa loading/error su lista vuota; riga 239 `commentCount: comments.length`; riga 243 `MonoLabel('${comments.length} comments')`. `post.commentCount` (feed_repository.dart:420, `_extractCount(row['comments'])`) è disponibile ma ignorato.
- Scenario: Un post ha 12 commenti ma la query su `comments` fallisce (RLS, rete): la schermata mostra "0 comments" e la chip `◻ 0` con zero righe. L'utente crede che nessuno abbia commentato e ne scrive uno duplicato. Lo stesso stato lampeggia a ogni apertura del post mentre la query è in volo.
- Fix: Usare `ref.watch(postCommentsProvider(id)).when(loading: skeleton, error: copy + retry (`ref.invalidate`), data: lista)`; nei contatori (`_ReactionBar` e header) mostrare `post.commentCount` finché la lista non è in `data`.

#### N66 · medium · `lib/ui/screens/feed/post_detail_screen.dart:334`

**Post detail: header autore/spot e riga commento vanno in overflow orizzontale con nomi o spot lunghi**

- Evidenza: post_detail_screen.dart:313-361: `Expanded(child: Row(children:[avatar, SizedBox, Column(children:[Text(authorName), Text('$spotName · $timeAgo')])]))` — la Column non è in Expanded/Flexible e i Text non hanno maxLines/overflow; stesso pattern in `_CommentRow` 732-759 (Row con Text(authorName)+badge+Text(timeAgo) senza Flexible). Limiti: core.sql:6 display_name fino a 40 char, core.sql:16 spots.name `text` senza limite. La feed card invece avvolge in Expanded (feed_screen.dart:386).
- Scenario: Post da spot 'Lido di Camaiore – Foce del Fosso dell'Abate' o autore con display name di 35 caratteri: la Row eccede la larghezza → strisce giallo/nere di RenderFlex overflow in release e testo tagliato; peggiora con text scaling di sistema.
- Fix: Wrappare la Column in `Expanded` e i Text in `maxLines: 1, overflow: TextOverflow.ellipsis`; in `_CommentRow` mettere `Flexible` sul nome autore.

#### A61 · medium · `lib/ui/screens/feed/post_detail_screen.dart:414`

**Ogni post detail è etichettato "Spot record · height" anche se isSpotRecord è sempre false**

- Evidenza: post_detail_screen.dart:228-232: `_RecordCard` montata incondizionatamente; riga 414 `MonoLabel('Spot record · height', color: colors.signal)` costante; riga 442 stampa `'${post.airtimeS?...  ?? '—'} S AIRTIME'` e feed_repository.dart:411 `airtimeS: null` sempre; `_RecordArcPainter` 483-541 con `p(24,84)`, `quadraticBezierTo(p(165,-14)...)` fissi. feed_repository.dart:405 `isSpotRecord: false`, `fetchPost` (330-342) usa lo stesso `_parsePost`.
- Scenario: Un rider apre dal feed un salto qualsiasi da 3.1 m: legge "SPOT RECORD · HEIGHT / 3.1 / METRES ±0.2" con arco amber. Apre un altro post da 1.8 m e legge di nuovo "SPOT RECORD". Nessuno dei due lo è; la community si costruisce aspettative su un'etichetta fabbricata, contro la regola "mai dati inventati" del piano di fase 2.
- Fix: Etichetta condizionale: `MonoLabel(post.isSpotRecord ? 'Spot record · height' : 'Best jump · height')`; nascondere la riga AIRTIME quando `airtimeS == null` invece di '— S AIRTIME'; rimuovere `_RecordArcPainter` (o sostituirlo con placeholder) finché non c'è un profilo altimetrico reale.

#### N179 · medium · `lib/ui/screens/feed/post_detail_screen.dart:460`

**Post detail disegna per ogni post lo stesso arco di salto trascritto dal mockup, con tick POP/LAND e apice fissi, sotto il numerale reale**

- Evidenza: post_detail_screen.dart:456-466 `CustomPaint(painter: _RecordArcPainter(...))` senza alcun parametro dal post; :480-482 doc 'Transcribed from the mockup's SVG (~line 611, viewBox 330×92)'; :514-516 arco fisso `moveTo(24,84) quadraticBezierTo(165,-14 → 306,84)`, :525 apice fisso `(165,15)`, :527-530 tick 'pop' fisso. Il card è etichettato 'Spot record · height' (:414, già audit 61) con altezza reale a :420.
- Scenario: Utente apre un post con salto da 1.2 m e uno da 9 m: vede lo stesso grafico con apice, take-off e atterraggio identici, interpretandolo come profilo del salto pubblicato.
- Fix: Rimuovere `_RecordArcPainter` dal post reale, oppure sostituirlo con `SparkArc` parametrizzato su heightM/airtimeS (stessa formula del replay) e didascalia 'stilizzato'; nascondere i tick POP/LAND che non hanno dato dietro.

#### A64 · medium · `lib/ui/screens/gear/gear_screen.dart:347`

**"+ ADD GEAR" è un bottone primario finto: nessun onTap, e nessuna via per popolare il quiver in release**

- Evidenza: lib/ui/screens/gear/gear_screen.dart:347-372 invariato: `Semantics(button: true, label: 'Add gear')` avvolge `SizedBox`+`DecoratedBox(color: colors.signal)` con testo '+ ADD GEAR' e nessun GestureDetector/InkWell; `_AddButton` :297-315 `Semantics(label:'Add gear')` senza `button:true` e senza handler. Inserts su gearItems solo in lib/dev/dev_seed.dart:88/:98 dietro kDebugMode (:40).
- Scenario: Un utente su TestFlight/App Store apre YOU → Gear / Quiver: vede "No gear yet — add your quiver" e un grosso bottone ambra "+ ADD GEAR". Lo tocca ripetutamente e non succede nulla; anche il `+` in alto a destra è inerte. Non esiste nessun'altra schermata per aggiungere attrezzatura, quindi Gear e la riga gear del Session Detail restano permanentemente vuote.
- Fix: Finché #16 non è implementato: togliere `button: true` (gear_screen.dart:348) e usare `KitePrimaryButton(onPressed: null)` o copy 'In arrivo'; rimuovere `_AddButton` dall'header (:280). Quando arriva la sheet gear di #16, cablare entrambi.

#### N50 · medium · `lib/ui/screens/history/history_screen.dart:175`

**Trend avanzati (premium fase 3) assenti: History offre solo grafico max height su 8 sessioni + 2 delta tile; benefit 'Deep trends' del paywall senza feature (ui-spec 4.1 vuole i trend dentro History, non una schermata separata)**

- Evidenza: history_screen.dart:96-118 costruisce solo `chartHeights` (ultime 8 sessioni con salti) e riga 175 `_MaxHeightChartCard`; 119-121 delta tile da `_wingAverages`; il bottone filtro è visual-only (righe 470-474); Home 'TRENDS ›' porta qui (home_screen.dart:163). Nessuna schermata trend per velocità, foil time, pump, gybe success, confronto per spot/sport.
- Scenario: Utente Pro cerca la progressione di velocità o foil time negli ultimi 6 mesi o il confronto tra spot → non esiste; il benefit 'Deep trends' del paywall non ha una feature dietro.
- Fix: TrendsScreen (route /trends) con selettore metrica (altezza, airtime, top speed, foil %, pump/min, % gybe) × periodo, serie per sessione con media mobile, breakdown per spot e per sport, timeline PB; provider puri testabili su sessionsStreamProvider; gate entitlement.

#### A65 · medium · `lib/ui/screens/history/history_screen.dart:231`

**History costruisce eagerly tutte le righe sessione: hitch di centinaia di ms su archivi grandi**

- Evidenza: lib/ui/screens/history/history_screen.dart:159-251 lista = `SingleChildScrollView` + `Column` con `for (final group in groups)` (:218) e `for (var i...)` (:221-246) che costruisce eagerly una `_SessionRow` per sessione; ogni riga fa `ref.watch(isAllTimePbProvider(group.sessions[i].id))` (:231-235); `_SessionRow` contiene un `SparkArc` CustomPaint (:832-837). Nessun builder pigro.
- Scenario: Rider con 300 sessioni in archivio apre la tab STATS e tocca il segmento "ALL TIME": vengono costruite e laid-out 300 `_SessionRow` (300 CustomPaint) in un singolo frame — 357 ms misurati in widget test debug su desktop, alcuni frame persi anche in release su telefono. Lo stesso lavoro si ripete a ogni pubblicazione di sessione, perche la riscrittura di `syncStatus` riemette lo stream drift e ricostruisce tutte le righe.
- Fix: Sostituire con `CustomScrollView` + `SliverList.builder` (header segmented/chart/tiles in `SliverToBoxAdapter`, gruppi mensili come SliverList con header); calcolare `profile.bestHeightM` una volta nel build e usare `isPbHeight(_bestHeight(s), profile.bestHeightM)` (format.dart) invece di un provider family per riga.

#### A67 · medium · `lib/ui/screens/home/home_screen.dart:49`

**Il nome inserito nell'onboarding non compare da nessuna parte: Home e Profile restano hardcoded su 'Rider'**

- Evidenza: lib/ui/screens/home/home_screen.dart:49 `const String _riderName = 'Rider';` usato a :114 (`_Header(riderName: _riderName)`) → saluto "Wind's up, Rider" (:237) e iniziale avatar (:217). lib/ui/screens/profile/profile_screen.dart:81 `const String _riderName = 'Rider'`, usato a :231 (iniziale) e :266 (nome). Il getter esiste: lib/data/providers.dart:77 `String? get displayName`, scritto da onboarding_flow.dart:86. Doc comment home_screen.dart:19-22 ('has no name/display-name field today') obsoleto.
- Scenario: L'utente scrive 'Enzo' nello step 4 e tocca 'Start riding'. La Home lo saluta con "Wind's up, Rider", il Profile mostra l'avatar 'R' e il nome 'Rider'. Se resta offline o non fa login, il nome appena inserito non appare in nessun punto dell'app.
- Fix: In HomeScreen.build leggere `ref.watch(preferencesProvider).displayName` (fallback 'Rider' se null/vuoto) e passarlo a `_Header`; in Profile preferire `myProfileProvider.valueOrNull?.displayName ?? prefs.displayName ?? 'Rider'`. Aggiornare i doc comment obsoleti (home_screen.dart:19-22, :47-48; profile_screen.dart:80). Test: prefs con displayName 'Enzo' → "Wind's up, Enzo".

#### N20 · medium · `lib/ui/screens/home/home_screen.dart:212`

**Nomi di mese e giorno hardcoded in inglese in 5 file, nessun DateFormat: l'utente IT legge 'TUESDAY 4 SEPTEMBER'**

- Evidenza: home_screen.dart:190-213 `_weekdays`/`_months` ('TUESDAY'…'DECEMBER') e `_dateLabel` = '${_weekdays[now.weekday-1]} ${now.day} ${_months[now.month-1]}'; history_screen.dart:53-66 `_monthNames` ('JANUARY'…), 275 `_dayMonthLabel`, 277 `_monthYearLabel`, 773 `kMonthAbbrevs[session.startedAt.month-1]`; lib/ui/foundation/format.dart:20-33 `kMonthAbbrevs` ('JAN'…'DEC'); session_detail_screen.dart:355 `'${startedAt.day} ${kMonthAbbrevs[...]}'`; gear_screen.dart:610 `kMonthAbbrevs[m.month-1]`. `grep DateFormat lib/` vuoto; intl non è dipendenza.
- Scenario: Dispositivo in italiano: Home mostra 'TUESDAY 4 SEPTEMBER', History 'SEPTEMBER 2026' e '4 SEP', dettaglio sessione '4 SEP · 10:12–12:30', grafico gear con 'SEP/OCT'. Ordine giorno-mese non cambia per en_US (che si aspetta 'SEP 4').
- Fix: Con intl: `DateFormat.MMMEd(locale)`, `DateFormat.yMMMM(locale)`, `DateFormat.MMM(locale)` (toUpperCase per lo stile mono), passando `Localizations.localeOf(context).toString()`; eliminare le 4 liste hardcoded; test con locale it e en.

#### A66 · medium · `lib/ui/screens/home/home_screen.dart:734`

**La Home mostra "0:00 FOIL" per le sessioni kite, che non hanno affatto metriche foil**

- Evidenza: lib/ui/screens/home/home_screen.dart:738 `final int foilTimeS = session.metrics.foil?.foilTimeS ?? 0;` e :841-845 `_MiniStat(value: _foilTimeLabel(foilTimeS), label: 'Foil')` renderizzata incondizionatamente. lib/metrics/metrics_engine.dart:21-23 popola `foil` solo per `Sport.wing` → per ogni sessione kite la card mostra '0:00 FOIL'. (Riga slittata da 734 a 738.)
- Scenario: Un kitesurfer registra una sessione kite di 2 ore. Nella card "last session" della Home legge la mini-stat `0:00` sotto la label `FOIL`: il dato mancante (foil mai misurato per quello sport) e indistinguibile da una misura reale pari a zero, sulla schermata principale dell'app, per il 100% delle sessioni kite.
- Fix: In `_LastSessionCard.build` (home_screen.dart:839-853): se `session.metrics.foil == null` omettere la mini-stat FOIL e mostrare in sua vece una stat kite (es. `jumps.length` JUMPS o max height) oppure '—'; aggiungere test con sessione kite: `find.text('0:00')` → findsNothing.

#### A68 · medium · `lib/ui/screens/leaderboard/leaderboard_screen.dart:97`

**Leaderboard: loading ed errore collassati su "classifica vuota" senza messaggio**

- Evidenza: lib/ui/screens/leaderboard/leaderboard_screen.dart:97-98 `final LeaderboardPage page = pageAsync.valueOrNull ?? const LeaderboardPage(entries: [], you: null);` — AsyncLoading e AsyncError collassano su pagina vuota; `_RankedList.build` :388 `if (rows.isEmpty) return const SizedBox.shrink();`. Unici stati alternativi: `_OfflineCard` (:143-144) e `_SignInCard` (:145-146). Nessuno spinner né copy di errore/vuoto.
- Scenario: La RPC `get_leaderboard` fallisce (matview non aggiornata, timeout, permessi): l'utente vede una classifica completamente vuota sotto la nota di aggiornamento e conclude che nessuno al suo spot ha pubblicato sessioni. Cambiando metrica o periodo il risultato resta vuoto, senza mai un messaggio.
- Fix: Sostituire con `pageAsync.when(loading: () => spinner/skeleton, error: (_, __) => KiteCard 'Classifica non disponibile. Riprova.' + retry `ref.invalidate(leaderboardProvider(query))`, data: (page) => ...)`; nel ramo data con `entries.isEmpty` mostrare copy esplicita 'Nessuna sessione pubblicata per questo periodo'. Test con override che lancia → copy errore visibile.

#### N314 · medium · `lib/ui/screens/leaderboard/leaderboard_screen.dart:500`

**Leaderboard: righe senza unità e valori grezzi (metri/secondi con 2 decimali) per DISTANCE, AIRTIME, FOIL TIME; You card mostra unità ma non converte**

- Evidenza: leaderboard_screen.dart:500-508 `_RankedRow` rende solo `entry.valueM.toStringAsFixed(2)` senza `unitLabel` (che invece `_YouCard` riceve e mostra, :148 e :346-354). I valori arrivano grezzi dalla RPC (leaderboard_providers.dart:207 `valueM: (row['value'] as num).toDouble()`) con unità M/S/KT/M/S (leaderboard_providers.dart:44-48): per DISTANCE (`distance_m`) e AIRTIME/FOIL TIME (`*_s`) la riga mostra es. '15230.00' o '4523.00' senza unità.
- Scenario: Rider seleziona il chip DISTANCE: la lista mostra '01 Marco 15230.00', '02 Anna 12040.00' senza 'M' né conversione in km; con FOIL TIME mostra '4523.00' invece di '1h15'.
- Fix: Passare `metric` a `_RankedList`/`_RankedRow` e formattare per metrica: height `x.xx M`, speed `x.x KT`, distance `x.x KM`, airtime/foil `mm:ss` (o `h:mm`); applicare la stessa formattazione a `_YouCard`. Test: chip DISTANCE → testo contiene 'KM'.

#### A69 · medium · `lib/ui/screens/onboarding/step3_home_spot.dart:144`

**Onboarding step 3: la selezione precedente sopravvive al cambio di ricerca e 'SET AS HOME SPOT' salva uno spot invisibile**

- Evidenza: Working tree ha cambiato solo il footer: lib/ui/screens/onboarding/step3_home_spot.dart:145-146 `label: selectedSpotId == null ? 'Continue without one' : 'Set as home spot'`, `onPressed: selectedSpotId == null ? onSkip : onContinue`. La selezione vive ancora nel parent (onboarding_flow.dart:58 `_homeSpotId`, aggiornato solo da `onSelect` :118); `_onChanged` (:74-79) aggiorna solo `_query`; `onSelect` è ancora `ValueChanged<String>` (:49), quindi nessuna deselezione possibile. Cambiando query o svuotando il campo, la lista viene sostituita dallo `statusMessage` (:118-127) o da risultati non evidenziati (:135), ma il bottone resta 'SET AS HOME SPOT' attivo e `onContinue` salva il vecchio id (onboarding_flow.dart:80). Test onboarding_test.dart (165,194,212,247,284): nessuno ri-digita dopo una selezione.
- Scenario: L'utente cerca 'stagnone', seleziona 'Lo Stagnone', poi cambia idea e digita 'punta'. Compaiono i risultati di Punta San Teodoro, nessuno evidenziato, ma 'SET AS HOME SPOT' è ancora attivo: lo tocca credendo di confermare la nuova ricerca e finisce l'onboarding con Lo Stagnone come spot di casa. Variante identica svuotando il campo: appare 'Cerca uno spot per nome.', nessuna riga a schermo, e il bottone salva comunque lo spot precedente.
- Fix: Portare `onSelect` a `ValueChanged<String?>` e in `_onChanged` (step3_home_spot.dart:74) chiamare `widget.onSelect(null)` quando la query cambia (parent azzera `_homeSpotId`); in alternativa abilitare 'Set as home spot' solo se `results.any((s) => s.id == widget.selectedSpotId)`. Aggiungere test: seleziona 'Lo Stagnone', digita 'punta' → CTA torna 'CONTINUE WITHOUT ONE' e `setHomeSpot` non viene chiamato.

#### A70 · medium · `lib/ui/screens/onboarding/step4_permissions.dart:70`

**Lo step 4 dell'onboarding promette permessi che l'app iPhone non chiede mai**

- Evidenza: lib/ui/screens/onboarding/step4_permissions.dart:67-78 card 'Location — always' con `onChanged: null` (toggle bloccato ON), :80-89 'Notifications' ('Wind alerts for your spot'), :91-100 'Apple Health'; doc comment :1-5 'never calls a platform permission API itself'. pubspec.yaml dependencies: nessun plugin permessi/notifiche/geolocalizzazione. grep `CLLocationManager|UNUserNotificationCenter|HKHealthStore|requestAuthorization` su ios/Runner/AppDelegate.swift → 0. ios/Runner/Runner.entitlements: solo applesignin + healthkit, nessun aps-environment. ios/Runner/Info.plist:33 solo `NSLocationWhenInUseUsageDescription`, nessuna chiave Always né UIBackgroundModes. Lato watch ios/KiteWatch/Sensors/LocationProvider.swift:25,30 `requestWhenInUseAuthorization()` (mai 'always'). I toggle persistiti `permLocation`/`permHealth` (onboarding_flow.dart:87-88) hanno solo getter (providers.dart:83,89) e nessun lettore. ui-spec.md:209 dichiara lo step 'REAL — map directly to real iOS permission APIs': il codice contraddice la spec.
- Scenario: Primo avvio su iPhone: l'utente legge 'Location — always … Required for reliability' con toggle ON e 'Wind alerts for your spot', tocca 'Start riding' e non vede mai un prompt di sistema. In Impostazioni iOS l'app risulta senza permesso di localizzazione e senza notifiche; nessuna wind alert arriverà mai. La sola richiesta reale (when-in-use + HealthKit) avviene sull'app Watch, non qui.
- Fix: Allineare la copy al codice: 'Location' senza 'always' con body 'richiesta dall'app Watch al primo avvio sessione'; rimuovere la card Notifications (o marcarla 'Presto' senza toggle) finché non esiste infrastruttura push; Apple Health: precisare che il prompt arriva sul Watch. Rimuovere i pref `permLocation`/`permHealth` mai letti o cablarli a qualcosa. Aggiornare ui-spec.md:209 e onboarding_test.dart:309 ('3 toggles, location locked on').

#### A74 · medium · `lib/ui/screens/profile/profile_screen.dart:111`

**Il Profile mostra l'UUID grezzo dello spot di casa, o inventa 'Lo Stagnone' quando non ne esiste uno**

- Evidenza: profile_screen.dart:111-114 `_homeSpotName`: `if (homeSpotId == null) return mockSpotLoStagnone.name; return mockSpotsById[homeSpotId]?.name ?? homeSpotId;`; usato in `_IdentityHeader` :232-235 con `.toUpperCase()`. `mockSpotsById` (mock_data.dart:170-172) ha chiavi slug 'lo-stagnone'/'punta-san-teodoro'/'torre-sibiliana' (:117,:144,:155); `KitePreferences.homeSpot` dopo T11 contiene un UUID (spot_repository.dart:25-35 `validHomeSpotId`). `_IdentityHeader` è StatelessWidget (:223) e riceve solo `prefs`. Il working tree ha cambiato home_screen.dart (collassa la fascia spot senza home spot) ma non profile_screen.dart. Doc comment :106-110 ancora falso.
- Scenario: Onboarding: l'utente cerca e seleziona uno spot reale (es. id `550e8400-e29b-41d4-a716-446655440000`). Tab YOU → sotto il nome legge `WING · INTERMEDIATE · 550E8400-E29B-41D4-A716-446655440000`. Secondo caso: l'utente fa SKIP allo step 3 e il Profile gli attribuisce comunque 'LO STAGNONE' come spot di casa — dato fabbricato, contro la regola di data-honesty che home_screen.dart applica già al proprio hero.
- Fix: Trasformare `_IdentityHeader` in ConsumerWidget: `final id = ref.watch(homeSpotIdProvider); final name = id == null ? null : ref.watch(spotInfoRealProvider(id)).valueOrNull?.name;` e caption con `name ?? '—'` (nessun fallback Lo Stagnone). Rimuovere import mock_data.dart se non più usato altrove nel file, aggiornare il doc comment :106-110 e il test in profile_paywall_test.dart che assume 'LO STAGNONE'.

#### A72 · medium · `lib/ui/screens/profile/profile_screen.dart:514`

**Avatar: immagine scelta senza limiti e decodificata/ricompressa sull'isolate UI**

- Evidenza: profile_screen.dart:514 `ImagePicker().pickImage(source: ImageSource.gallery)` senza maxWidth/maxHeight/imageQuality; :516 `file.readAsBytes()`; :517 `uploadAvatarAction` → profile_repository.dart:377 `compressAvatarBytes(bytes)` chiamata sincrona; :265-298 `img.decodeImage`, `img.copyResize`, fino a 8 `img.encodeJpg` tutti sull'isolate UI, nessun `compute`/`Isolate.run` (grep negativo nel file).
- Scenario: L'utente sceglie una foto da 48 MP: `decodeImage` deve allocare il bitmap decompresso (~8000×6000×4 ≈ 190 MB) e l'interfaccia si blocca per secondi, con il solo feedback dell'opacità 0.5; su un dispositivo con poca RAM l'app può essere terminata dall'OS prima dell'upload.
- Fix: profile_screen.dart:514 → `pickImage(source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024, imageQuality: 85)`; in `ProfileRepository.uploadAvatar` (:377) → `await Isolate.run(() => compressAvatarBytes(bytes))` (funzione pura, trasferibile) e rifiutare input > ~10 MB con ProfileValidationException.

#### A71 · medium · `lib/ui/screens/profile/profile_screen.dart:585`

**L'avatar nel foglio "Modifica profilo" non si aggiorna dopo un upload riuscito**

- Evidenza: profile_screen.dart:385-394 apre `_EditProfileSheet(userId: userId, profile: profile)` catturando `profile` una volta; `_EditProfileSheetState.build` :585 disegna `_AvatarCircle(... avatarUrl: widget.profile?.avatarUrl ...)` senza alcun `ref.watch(myProfileProvider)`. `uploadAvatarAction` profile_repository.dart:560-566 invalida `myProfileProvider` ma il sheet non ne dipende. Unici stati locali toccati: `_pickingAvatar`/`_error` (:527-529).
- Scenario: L'utente apre Modifica profilo, tocca l'avatar, sceglie una foto: l'opacità torna a 1, nessun errore compare, ma il cerchio resta vuoto o con la vecchia immagine. Convinto del fallimento ripete l'operazione due o tre volte (ricaricando ogni volta su Storage) prima di chiudere il foglio e scoprire che l'avatar era già cambiato.
- Fix: In `_EditProfileSheetState.build` (profile_screen.dart:561): `final Profile? p = ref.watch(myProfileProvider).valueOrNull ?? widget.profile;` e usare `p?.avatarUrl` a :585. Aggiungere test widget: dopo upload il nuovo URL è visibile nel sheet.

#### A76 · medium · `lib/ui/screens/profile/profile_screen.dart:788`

**Nessuna privacy policy, termini o consenso in tutta l'app**

- Evidenza: grep -rniE 'privacy polic|informativa|termini|terms of|eula|consenso|gdpr|url_launcher' lib/ pubspec.yaml → solo i falsi positivi 'deterministic' (sync_service.dart:14, weather_utils.dart:61); `url_launcher` non è in pubspec.yaml. `_SettingsCard` profile_screen.dart:788-834 nessuna riga Privacy/Termini; login_sheet.dart:124-161 nessun link legale sopra il bottone Apple; onboarding invariato. L'app usa HealthKit (watch) e carica tracce GPS + UGC.
- Scenario: Al primo Sign in with Apple e alla prima pubblicazione, l'utente carica sessioni con coordinate GPS del proprio spot su un backend senza aver mai visto un'informativa né dato un consenso. In review, la combinazione HealthKit + account + UGC senza privacy policy raggiungibile in-app blocca la pubblicazione (Guideline 5.1.1/5.1.3).
- Fix: Pubblicare privacy policy + termini (URL statico), aggiungere `url_launcher` e una riga 'Privacy & termini' in `_SettingsCard`; link nello sheet di login sotto `_kExplainer` (login_sheet.dart:130-133); consenso esplicito registrato (pref locale + colonna `consent_at` su profiles) prima della prima `publishSession`. Compilare anche App Privacy nutrition labels in App Store Connect.

#### A75 · medium · `lib/ui/screens/profile/profile_screen.dart:806`

**Righe impostazioni inerti; 'Session privacy: FOLLOWERS' contraddice il default reale 'private'**

- Evidenza: profile_screen.dart:804-809 `_SettingsRow(label: 'Session privacy', subtitle: 'Who sees your tracks by default', trailingText: 'FOLLOWERS')` letterale, senza onTap. Default reale: lib/data/db.dart:25-26 `visibility => text().withDefault(const Constant('private'))`. Nessuna preferenza di default privacy in KitePreferences (grep). Righe Units/Lingua/Appearance/Export senza onTap come in #73.
- Scenario: Utente apre YOU, legge 'Session privacy: FOLLOWERS' e conclude che le sue tracce sono già condivise con i follower, mentre in realtà ogni sessione resta privata finché non la pubblica esplicitamente una per una. Poi tocca 'Units' per passare a mph/piedi e 'Export my data · GPX · CSV': nessuna delle due righe reagisce, senza alcun feedback che spieghi perché.
- Fix: Immediato: trailingText 'PRIVATE' (allineato a db.dart:26) o rimuovere la riga. Completo: aggiungere `KitePreferences.defaultVisibility` (+ setter), picker nella riga, e usarla come indice iniziale del selettore di visibilità in session_detail_screen (`_indexForVisibility`). Il resto delle righe inerti è coperto da #73.

#### A73 · medium · `lib/ui/screens/profile/profile_screen.dart:823`

**Righe settings con chevron ma senza azione, più valori dichiarati e mai configurabili**

- Evidenza: profile_screen.dart:788-834: righe senza `onTap` = Units (:789-793), Lingua / Language (:794-798), Appearance (:799-803), Session privacy (:804-809), Watch app (:810-816), Export my data (:823-827); con onTap solo Measurement & tolerance (:821) e Gear / Quiver (:832). `_SettingsRow` :884 `InkWell(onTap: onTap)` e :936 `trailingText == null ? '›' : '$trailingText ›'` disegna sempre il chevron. `setUnits`/`setLocale` esistono (lib/data/providers.dart:68,72) ma grep in lib/ non trova call site. Nessun export GPX/CSV in lib/ (solo copy in paywall_screen.dart).
- Scenario: Un utente vuole esportare le sue tracce prima di cambiare telefono: va in YOU → SETTINGS → "Export my data — GPX · CSV ›", tocca la riga con il chevron e non accade nulla. Stessa cosa per passare da metri a piedi o per cambiare la privacy di default delle sessioni, valore che l'app dichiara "FOLLOWERS" senza che sia né letto né scrivibile.
- Fix: `_SettingsRow` (:855-950): quando `onTap == null` omettere il chevron (o ridurre opacità) e `Semantics(button:false)`. Units: onTap → picker metric/imperial che chiama `prefs.setUnits` + conversioni reali nei formatter (format.dart espone solo kMsToKt). Lingua: picker it/en su `setLocale` (dipende da #47 l10n). Rimuovere 'Export my data' finché l'export GPX (fase 3) non esiste, oppure trailing 'IN ARRIVO'. Appearance: cablare a ThemeMode reale o rimuovere.

#### N240 · medium · `lib/ui/screens/profile/profile_screen.dart:825`

**Export GPX (fase 3, premium) non implementato: riga 'Export my data · GPX · CSV' inerte (riga = audit #73), nessun writer né share**

- Evidenza: profile_screen.dart:823-827 `_SettingsRow(label: 'Export my data', trailingText: 'GPX · CSV')` senza `onTap`. grep -rniE 'gpx|export' lib → solo copy di paywall/mock; nessun writer GPX/JSON, nessun `share_plus` in pubspec.yaml. I dati esistono localmente (`Sessions.trackJson`/`metricsJson`, db.dart:16-17) e remotamente (`tracks/<uid>/<sessionId>.json.gz`, supabase_sync_api.dart:64). Correlato ad audit #73 (righe inerti) ma qui manca un requisito legale/Must fase 3.
- Scenario: Utente chiede una copia delle sue sessioni (o vuole migrarle a Strava/altro): tocca 'Export my data', non accade nulla; il titolare non ha alcun meccanismo, nemmeno manuale, per soddisfare l'art. 20 GDPR.
- Fix: Implementare export locale senza backend: per sessione `GPX 1.1` da `trackJson` (trkpt lat/lon/time, extension speed) e `JSON` completo (summary+metrics); 'Export my data' produce uno zip con tutte le sessioni + profilo e apre la share sheet (share_plus). Test unitario sul writer GPX con fixture.

#### N178 · medium · `lib/ui/screens/session/jump_replay_screen.dart:456`

**Jump Replay dichiara 'Altitude reconstructed from GPS + accelerometer fusion' ma disegna una parabola sintetica da altezza/airtime, ignorando il profilo barometrico reale**

- Evidenza: jump_replay_screen.dart:455-458 caption 'Altitude reconstructed from GPS + accelerometer fusion. Shaded band = ±0.2 m tolerance.'; :768-775 doc di `_AltitudeArcPainter`: 'A stylised parabola from the jump's own height/airtime — h(t) = 4·H·(t/T)·(1 − t/T) — not a physically-simulated trajectory'; :408-410 riceve solo `heightM`/`airtimeS`. Le finestre IMU con `baroAltM` esistono nel dominio (dev_seed.dart:216-222 `ImuWindow(... baroAltM)`, jump_refiner usa il baro) ma non sono passate al painter.
- Scenario: Rider scrubba il replay per capire dove ha perso quota o se l'apice è stato precoce: la curva è sempre una parabola simmetrica identica per ogni salto della stessa altezza, quindi legge come 'ricostruzione dai sensori' una forma inventata.
- Fix: Cambiare la caption in 'Profilo stilizzato da altezza e airtime misurati' oppure passare al painter le `ImuWindow.baroAltM` nell'intervallo [tTakeoff, tTakeoff+airtime] (già disponibili in `SessionDetail`/payload) e disegnare la polilinea reale, con fallback alla parabola solo quando mancano campioni.

#### N88 · medium · `lib/ui/screens/session/session_detail_screen.dart:277`

**Session detail: quad WIND/GUST/DIR/AIR sempre '—' + nota 'Conditions logging arrives with forecast sync'; nessuna colonna conditions in Drift né percorso che popoli `sessions.conditions` (input coach fase 3, spec:124)**

- Evidenza: session_detail_screen.dart:1372-1381 quattro `_ConditionCell` fisse a '—' (1414-1416); 275-278 nota inline che promette la feature; il meteo esiste già (`weatherProvider`, weather_providers.dart) e lato server `sessions.conditions jsonb` è previsto (core.sql:66, vedi #112) ma nessun percorso lo popola.
- Scenario: Ogni sessione mostra una riga di placeholder e una promessa; il rider non può correlare salto/velocità alle condizioni del giorno.
- Fix: All'ingest (o al primo open) salvare uno snapshot meteo per spot/ora di inizio in `Sessions.conditionsJson`, renderlo nella row e includerlo nel publish (`conditions`).

#### N65 · medium · `lib/ui/screens/session/session_detail_screen.dart:283`

**Nessun modo di eliminare una sessione locale (né da Session detail né da History)**

- Evidenza: session_detail_screen.dart:201-294 il body ha solo `_PublishSection` come azione; history_screen.dart:228-245 le righe hanno solo `onTap: context.push(sessionDetail)`; `grep -rn "deleteSession|deleteWhere|\.delete(" lib/data` trova solo delete su tabelle remote (supabase_sync_api.dart:49, feed_repository.dart:261, profile_repository.dart:222, spot_repository.dart:262), nessun delete su `Sessions` locale.
- Scenario: Rider avvia una sessione di prova sul Watch (o dimentica il tracking acceso in auto): la sessione fantasma resta per sempre in History, altera '30 DAYS', PB, media foil e ordinal 'Session N'; nessuna via per rimuoverla senza reinstallare.
- Fix: Azione 'Elimina sessione' (menu ⋯ o bottone distruttivo con conferma) in Session detail + swipe-to-delete in History; `SessionDao.deleteSession(id)` (Sessions + SessionGear + outbox) e, se già pubblicata, enqueue di un `delete_session` remoto.

#### N254 · medium · `lib/ui/screens/session/session_detail_screen.dart:857`

**Mappa traccia (Session detail + Home) ridipinta a ogni frame di scroll: CustomPaint senza RepaintBoundary dentro SingleChildScrollView, con proiezione O(N), nearest-jump O(J×N) e in FOIL un Paint per segmento**

- Evidenza: `_SessionDetailBody` vive in un `SingleChildScrollView` (session_detail_screen.dart:201); il plate è `CustomPaint(painter: _TrackPainter(...))` (649-669) senza RepaintBoundary/isComplex. `_TrackPainter.paint` (855-963) rifà a ogni chiamata: bounding box + `project()` su ogni punto (858-891), path completo (883-900), in FOIL un `canvas.drawLine` con `Paint()` nuovo per ogni segmento (902-914), per ogni salto un `track.reduce` lineare (918-926) e un `TextPainter..layout()` (951-961). Flutter SDK 3.41.7: `_RenderSingleChildViewport._hasScrolled` → `markNeedsPaint()` (single_child_scroll_view.dart:402-404) e `RenderCustomPaint.paint` chiama sempre `_paintWithPainter` (custom_paint.dart:639-641): senza repaint boundary il painter riesegue `paint()` a ogni frame di scroll, indipendentemente da `shouldRepaint`. Stesso pattern su Home: `SingleChildScrollView` (home_screen.dart:104) + `_SessionMapPainter` (762-771, 962-1025: 10.8k `project` + `reduce` per salto 1017-1024) + `WindRose` con TextPainter per paint (wind_rose.dart:116-126). Misura (probe in scratchpad, VM desktop JIT): sessione 3h a 1Hz = 10.800 punti; la sola aritmetica projection+22×reduce costa 2,7 ms/frame prima ancora di tessellare 10.8k segmenti; a 120Hz (iPhone ProMotion) il budget è 8,3 ms.
- Scenario: Utente apre il dettaglio di una sessione di 3h (10.800 punti, 20 salti) e scrolla la pagina: ogni frame di scroll rilancia proiezione di 10.800 punti + 20×10.800 confronti + tessellazione path; in modalità FOIL anche 10.800 allocazioni Paint + drawLine. Scroll a scatti (jank) su ProMotion; sulla Home lo stesso a ogni scroll con l'ultima sessione.
- Fix: 1) Avvolgere i CustomPaint delle mappe in `RepaintBoundary` (o `CustomPaint(isComplex: true, willChange: false)`) così lo scroll non rilancia `paint()`. 2) Precalcolare una volta (nel widget, memoizzato su `identical(track)`) i punti proiettati/il `Path` e gli indici dei punti di stacco (ricerca binaria su `tMs` invece di `reduce`), sottocampionando a ≤400 punti per un plate di 170px. 3) In FOIL disegnare due `Path` (on/off foil) con due Paint invece di N drawLine. 4) Cache del TextPainter della scala/`N`.

#### A77 · medium · `lib/ui/screens/session/session_detail_screen.dart:1051`

**La hero jump card va in overflow orizzontale con altezze a due cifre o con text scaling di sistema**

- Evidenza: session_detail_screen.dart:1051 `child: Row(` in `_HeroJumpCard` con `crossAxisAlignment: CrossAxisAlignment.end`; figli: Column numerale `_heroHeightStyle` fontSize 56 (:1054-1063, :1009 `fontSize: 56`), `SizedBox(width: 14)` :1065, `SizedBox(width: 100, height: 56, child: SparkArc)` :1066-1070, `const Spacer()` :1072, Column airtime/grade :1073-1105. Nessun `Flexible`/`FittedBox` in quella Row (grep 'Flexible|FittedBox' sul file → 0 hit). `_BestJumpRow` :994-1000 Row spaceBetween con due MonoLabel senza Flexible.
- Scenario: Salto da 12.40 m (ordinario nel big air) su iPhone SE/13 mini (375pt) o anche su un iPhone 14/15 standard (390pt): la hero card mostra le barre gialle/nere in debug e in release taglia il bordo destro del blocco airtime/landing grade. Lo stesso accade con qualunque altezza a 4 caratteri non appena l'utente alza la dimensione testo di sistema (rotto gia a 1.3x su 375pt).
- Fix: In `_HeroJumpCard` (session_detail_screen.dart:1051-1105): `Flexible` sulla Column del numerale con `FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.bottomLeft)` sul Text dell'altezza; `Flexible(flex: 2)` al posto di `SizedBox(width: 100)` per SparkArc (con `LayoutBuilder` o `ConstrainedBox(maxWidth: 100)`); rimuovere lo `Spacer` usando `mainAxisAlignment: spaceBetween`. In `_BestJumpRow` (:994) avvolgere il primo MonoLabel in `Flexible` con `overflow: ellipsis`. Test parametrico 320/375/390pt × textScaler 1.0/1.3 con heightM=12.40 che asserisce `takeException() == null`.

#### N51 · medium · `lib/ui/screens/spot/spot_screen.dart:184`

**Spot intelligence (fase 3) non implementata: 'Today at this spot' codice morto (todaySessions mai popolato), nessuna RPC stat spot né best-time-to-go da storico**

- Evidenza: spot_screen.dart:13-22 documenta che todaySessions/★ SAVED/'BEST TIME TO GO' non hanno backend; riga 184 `if (spot.todaySessions.isNotEmpty)` non è mai vera perché SpotRepository._parse (spot_repository.dart:120-132) costruisce SpotInfo senza todaySessions; SpotApi (spot_repository.dart:38-46) ha solo searchByName/fetchById; nessuna RPC di statistiche spot nelle migrations (spec §5 'spots … stat aggregate').
- Scenario: Utente apre la pagina del suo spot → solo meteo e gruppo: nessun 'oggi 11 rider in acqua', nessun periodo migliore, nessun record/PB di spot (feature premium 'spot intelligence' della fase 3).
- Fix: RPC `spot_stats(p_spot)` (sessioni totali/ultimi 30gg, mese/ora migliori incrociando session_metrics e weather_cache, record spot) e `spot_sessions_today(p_spot)` (sessioni visibili di oggi) → SpotInfo.todaySessions/bestWindow; sezione 'Intelligence' gated premium.

#### N274 · low · `lib/ui/foundation/tokens.dart:129`

**Dark mode: `textTertiary` usato dentro card (bgSurface) e sheet (bgRaised) scende a 4.32:1 e 3.61:1**

- Evidenza: tokens.dart:127 `bgSurface #121A1F`, :128 `bgRaised #1D2A31`, :129 `textTertiary #6E8188`. Rapporti calcolati: tertiary/bgSurface 4.32:1, tertiary/bgRaised 3.61:1 (light: 4.45 e 3.35). Call site su bgSurface (KiteCard): home_screen.dart:833 metaCaption 10px, :893 MonoLabel 9px, :408 caption hero 11px; session_detail_screen.dart:1091/1109 'Airtime s'/'Landing'; feed_screen.dart:407 (9px), :660 (8px); paywall_screen.dart:508+526 label MONTHLY 9px. Su bgRaised (showModalBottomSheet backgroundColor bgRaised): session_detail_screen.dart:1206+1218-1221/1279/1306 (sheet ALL N JUMPS), profile_screen.dart:132+623 e :387+623 (tolerance sheet, edit profile labels), mini_profile_sheet.dart:27+173/284, report_block_sheet.dart:51+180. Il finding #94 copre solo light su bgInk; questo è dark su superfici.
- Scenario: Utente apre 'ALL 12 JUMPS' in Session Detail (sheet bgRaised): rank '#7' e airtime '2.10 S' in textTertiary 11px stanno a 3.6:1; nella card Last session della Home la caption 'LO STAGNONE · 2H21 · 3 JUMPS' a 10px è a 4.3:1 — sotto la soglia della spec anche in dark.
- Fix: Introdurre una variante `textTertiaryOnRaised` (o promuovere a `textMuted` #8FA1A9, 5.5:1 su bgRaised) per ogni testo tertiary che vive su bgSurface/bgRaised; in alternativa schiarire `textTertiary` dark a ≥ #7A8D94 (≥4.5 su bgSurface) e usare textMuted nei sheet.

#### A94 · low · `lib/ui/foundation/tokens.dart:153`

**Contrasto insufficiente di textTertiary in light mode, sotto la soglia 4.5:1 della ui-spec**

- Evidenza: tokens.dart:146 light `bgInk: 0xFFF2F5F4`, :153 `textTertiary: 0xFF6B7A80`, :154 `textMuted: 0xFF516269`. Ricalcolo WCAG: textTertiary/bgInk = 4.06:1 (< 4.5), textMuted/bgInk = 5.8:1; peggio su bgRaised `0xFFD9E1E3` (:148) dove textTertiary scende a 3.35:1 — usato nei bottom sheet (login_sheet.dart:42, report_block_sheet.dart:51/:140/:180, edit profile :387). `KiteText.note` è Plex Mono 9.5 (typography.dart:115-118), usato per il footer profilo (:211) e le empty/error copy.
- Scenario: Rider in spiaggia col sole a picco — il caso d'uso per cui esiste il tema 'SUN BOOST' — apre lo Storico senza sessioni o incappa in un errore di rete e non riesce a leggere la nota che gli spiega cosa sta succedendo, proprio nella condizione ambientale peggiore.
- Fix: Scurire `KiteColors.light.textTertiary` (tokens.dart:153) a un valore ≥4.5:1 anche su bgRaised (es. ~#556369 → ~4.5 su D9E1E3, ~5.5 su F2F5F4), oppure usare `textMuted` per empty/error copy, footer e testi nei sheet. Aggiungere un test unit che calcola i rapporti dei token light/dark contro bgInk/bgRaised.

#### N292 · low · `lib/ui/foundation/tokens.dart:159`

**Bordi hairline (12–24% alpha) a 1.3–2.1:1: campi di input identificati solo dal bordo sotto il 3:1 di WCAG 1.4.11; fix light proposto (.32) insufficiente**

- Evidenza: tokens.dart:159-161 hairline rgba(255,255,255,.14)/.24/.08 e :175-177 light rgba(0,0,0,.12)/.14/.10. Rapporti calcolati su bgInk: dark hairline 1.46:1, hairlineStrong 2.12:1; light hairline 1.31:1, hairlineStrong 1.37:1. Usati come unico confine di controlli: step3_home_spot.dart:161-166 e step4_permissions.dart:209-214 (campi testo, border hairline), post_detail_screen.dart:876-883 e coach_chat_screen.dart:495-502 (composer), kite_chips.dart:44 (chip inattivo), kite_buttons.dart:89 (outline button), _GroupActionButton spot_screen.dart:626.
- Scenario: Sulla spiaggia in light mode l'utente non distingue il perimetro del campo 'Search spots by name' né dei bottoni outline 'Accedi'/'Pubblica sessione' dallo sfondo: i controlli sembrano testo sciolto.
- Fix: Alzare `hairlineStrong` a ≥3:1 per i confini di controlli interattivi (dark ≈ rgba(255,255,255,.38), light ≈ rgba(0,0,0,.32)) mantenendo `hairline` per divisori decorativi; aggiungere fill bgSurface ai campi di input.

#### N29 · low · `lib/ui/foundation/typography.dart:111`

**Label UI derivate da `enum.name` (7 punti) e liste const (leaderboard_providers.dart:43-47, app_shell.dart:51-55) non estraibili in ARB; `KiteText.uppercase` ok per IT/EN (sotto-caso audit #47)**

- Evidenza: typography.dart:111 `static String uppercase(String text) => text.toUpperCase()`; `sport.name.toUpperCase()` in history_screen.dart:776, feed_screen.dart:440, home_screen.dart:920, leaderboard_screen.dart:447-448, session_detail_screen.dart:595, spot_screen.dart:698; `grep -rn 'toUpperCase()' lib/` = 23. Anche le etichette dell'enum LeaderboardMetric vivono nel data layer (leaderboard_providers.dart:46-50 'HEIGHT','AIRTIME','FOIL TIME') e le tab della shell sono una lista const (app_shell.dart:51-55 'Home','Stats','Feed','Coach','You').
- Scenario: Con l'aggiunta di nuove lingue/valori (es. sport 'both' o etichette con 'i' in locale turco) la UI mostra il nome tecnico dell'enum; le etichette enum e const non possono ricevere AppLocalizations senza refactor.
- Fix: Mappare gli enum a chiavi ARB tramite extension `label(AppLocalizations l10n)`; `KiteText.uppercase` → `toUpperCase()` resta accettabile per it/en ma documentarlo; trasformare le liste const di label in getter che ricevono l10n.

#### N28 · low · `lib/ui/foundation/widgets/back_chevron.dart:43`

**Label Semantics/semanticLabel hardcoded in inglese (34 occorrenze in lib/ui, es. back_chevron.dart:43 'Back'): VoiceOver in italiano le legge in inglese — sotto-caso di audit #47 (nessuna localizzazione)**

- Evidenza: `grep -rn 'Semantics(' lib/ui` = 38; back_chevron.dart:43 `label: 'Back'`; history_screen.dart:782 `label: '$spotLabel, $valueStr metres'`; session_detail_screen.dart:1261 `'Jump $rank, ${…} metres'`; post_detail_screen.dart:894 'Send comment', :364/:777 'More'; jump_replay_screen.dart:1096 'Step back', :1133 'Step forward', :1218 'Scrub jump replay'; home_screen.dart:250 'Profile', :743 'Last session — $spotLabel'; mini_profile_sheet.dart:183 'More'.
- Scenario: Utente non vedente con iPhone in italiano: VoiceOver pronuncia 'Back button', 'Send comment button' con voce italiana.
- Fix: Estrarre le label Semantics nelle stesse ARB (chiavi a11y_*), inclusi i placeholder per numeri e unità.

#### N284 · low · `lib/ui/foundation/widgets/kite_chips.dart:160`

**KiteChip, _Segment e OnboardingSelectableCard/Checkbox non espongono lo stato selected/checked a VoiceOver**

- Evidenza: kite_chips.dart:31-57 KiteChip: InkWell + Text, nessun `Semantics(selected:)`; :160-181 `_Segment` idem (attivo solo per colore/peso font); onboarding_common.dart:227-247 `OnboardingSelectableCard` InkWell senza `selected/checked`, e `OnboardingCheckbox` :252-290 è un Container con Text '✓' solo se selezionato (letto come 'check mark'). Confronto: `_ToggleChip` session_detail_screen.dart:761-764 espone correttamente `selected: active`.
- Scenario: Utente VoiceOver nell'onboarding step 1: sente 'Wingfoil, FOIL TIME · PUMP RATE…' e 'Kitesurf, …' senza sapere quale sport è selezionato; in Leaderboard non sa se è attivo HEIGHT o AIRTIME né WEEK o MONTH.
- Fix: Avvolgere KiteChip/_Segment in `Semantics(button: true, selected: selected, label: label, excludeSemantics: true)` e OnboardingSelectableCard in `Semantics(checked: selected, inMutuallyExclusiveGroup: true)`; marcare OnboardingCheckbox come `ExcludeSemantics`.

#### N271 · low · `lib/ui/foundation/widgets/kite_toggle.dart:35`

**KiteToggle è un GestureDetector senza Semantics: i toggle permessi dell'onboarding sono invisibili a VoiceOver**

- Evidenza: kite_toggle.dart:35-40 `GestureDetector(onTap: ..., behavior: opaque, child: SizedBox(48x48, child: AnimatedContainer...)))` — nessun `Semantics(toggled:, label:)`, nessun testo figlio; il titolo della card ('Notifications', 'Apple Health') è un Text separato in step4_permissions.dart:147-155 non associato al controllo (KiteToggle montato a step4_permissions.dart:157). Grep `Semantics|semanticLabel` in kite_toggle.dart: 0 risultati.
- Scenario: Utente VoiceOver in onboarding step 4: scorre sulla card 'Apple Health' e sente solo il titolo e il body; il nodo del toggle viene annunciato come elemento senza nome/stato (o saltato), non sa se è ON/OFF e non capisce che sia attivabile; disattivare Notifications diventa impossibile senza vista.
- Fix: Avvolgere il GestureDetector in `Semantics(toggled: value, enabled: onChanged != null, label: <titolo card>, onTap: ...)` (aggiungere parametro `semanticLabel` a KiteToggle e passare `title` da `_PermissionCard`), oppure usare `Switch.adaptive` con `MergeSemantics` sulla riga titolo+toggle.

#### A96 · low · `lib/ui/foundation/widgets/login_sheet.dart:65`

**Retry della login sheet dopo la chiusura: setState su State smontato, fallimento silenzioso e retry impossibile**

- Evidenza: Stesso codice di #95: login_sheet.dart:66 `setState(() => _submitting = true)` non guardato; :103 `onPressed: () => _signInWithApple(repo)` sulla SnackBar mostrata dal messenger dell'app (:91). Nessuna modifica nel working tree (file non in git status).
- Scenario: Sign in with Apple fallisce (rifiuto Supabase/token mancante) → compare la SnackBar "Accesso non riuscito. RIPROVA" (durata 4s) → l'utente chiude la sheet con swipe-down → tocca RIPROVA entro quei 4 secondi. Il sign-in non riparte, l'utente non riceve alcun feedback e in console appare un errore non gestito da `setState()` su uno `State` smontato.
- Fix: Vedi #95 (duplicato dello stesso difetto): aggiungere guard `mounted` a :65 o rimuovere l'azione RIPROVA / spostarla in `ensureSignedIn`.

#### A95 · low · `lib/ui/foundation/widgets/login_sheet.dart:66`

**Il retry "RIPROVA" rientra in _signInWithApple senza guard mounted: dopo la chiusura del sheet l'azione e un no-op silenzioso**

- Evidenza: login_sheet.dart:65-66 `_signInWithApple` apre con `setState(() => _submitting = true);` senza guard `mounted` (gli altri punti :69, :85, :89 sono guardati). `_showRetry` :91 `ScaffoldMessenger.of(context)` (messenger di MaterialApp, sopravvive al sheet) e :100-104 `SnackBarAction(onPressed: () => _signInWithApple(repo))`. lib/main.dart: grep runZonedGuarded/FlutterError.onError = 0 → l'errore async resta solo in console.
- Scenario: Utente tocca "Pubblica" -> si apre il LoginSheet -> tocca il bottone Apple -> il login fallisce (provider Apple non configurato su Supabase, rete assente, AuthException). Compare la SnackBar "Accesso non riuscito." con RIPROVA, renderizzata dallo Scaffold sottostante. L'utente chiude il sheet (swipe down o tap fuori) e, entro i 4 secondi in cui la SnackBar e ancora visibile, tocca RIPROVA: non succede assolutamente nulla (log "Unhandled Exception: setState() called after dispose()" in console), invece di riaprire il flusso di login. L'utente deve tornare indietro e ripetere l'azione che aveva richiesto l'accesso.
- Fix: Minimo: `if (!mounted) return;` come prima riga di `_signInWithApple` (:65). Meglio: spostare SnackBar+RIPROVA in `ensureSignedIn` (chiude il loop riaprendo il sheet) o rimuovere `action:` dalla SnackBar. Coincide con #96: un solo fix chiude entrambi.

#### N286 · low · `lib/ui/foundation/widgets/step_indicator.dart:31`

**Indicatore di step onboarding senza semantica e step 2–4 senza testo 'Step N of 4': il progresso è invisibile a VoiceOver**

- Evidenza: step_indicator.dart:30-46 rende solo `Row` di `Container(height: 2)` colorati, nessuna `Semantics`; il testo 'Step 1 of 4' esiste solo in step1_sport.dart:38, mentre step2_level.dart:65-71, step3_home_spot.dart:106-114 e step4_permissions.dart:53-59 partono direttamente dall'H1.
- Scenario: Utente VoiceOver alla schermata 'Where are you now?' non sa di essere a 2 di 4 né quanti passi mancano; le barre ambra sono l'unico indizio e sono mute.
- Fix: In StepIndicator avvolgere la Row in `Semantics(label: 'Step $currentStep of $stepCount', excludeSemantics: true)` (progress semantics), oppure ripristinare la MonoLabel 'Step N of 4' in tutti gli step.

#### A97 · low · `lib/ui/screens/coach/coach_chat_screen.dart:132`

**Chat Coach: nessun auto-scroll dopo l'invio**

- Evidenza: lib/ui/screens/coach/coach_chat_screen.dart:131-132 `Expanded(child: SingleChildScrollView(` senza `controller`; `_appendExchange` :91-101 fa solo `setState` accodando due `CoachMessage`; `dispose` :83-86 dispone solo `_inputController`; grep 'ScrollController|animateTo|jumpTo|addPostFrameCallback' sul file → 0 hit. Banner anteprima ancora presente (`PreviewBanner` :147-151).
- Scenario: L'utente scrive una domanda nella barra in basso e preme ↑: il campo si svuota e la tastiera si chiude, ma la vista resta ferma dov'era e né la sua bolla né la risposta "Coach is thinking…" sono visibili. Sembra che l'invio non abbia funzionato finché non scorre a mano.
- Fix: Aggiungere `final ScrollController _scroll = ScrollController();` in `_CoachChatScreenState`, passarlo a `SingleChildScrollView(controller: _scroll)` (:132), disporlo in `dispose` (:83), e in `_appendExchange` dopo `setState` fare `WidgetsBinding.instance.addPostFrameCallback((_) { if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: 250ms, curve: kiteCurve); })`. Test coach_test.dart: dopo send la bolla utente è visibile (`tester.getRect` dentro viewport).

#### N325 · low · `lib/ui/screens/feed/feed_screen.dart:64`

**Dopo il login dal feed partono due fetch concorrenti della prima pagina**

- Evidenza: feed_screen.dart:62-65 `_handleSignIn`: `if (signedIn) await ref.read(feedPostsProvider.notifier).refresh()`. feed_providers.dart:79 `ref.watch(authUserProvider)` in `FeedPostsNotifier.build` già ri-esegue il build al cambio di utente; `refresh()` (92-103) rifà la stessa query e riscrive `_cursor` (87 e 100) con l'ultimo risultato arrivato.
- Scenario: Utente signed-out tocca 'Accedi' nel feed vuoto e completa il login: la prima pagina viene richiesta due volte (build + refresh), doppio egress su free tier e doppio spinner.
- Fix: Rimuovere la `refresh()` esplicita in `_handleSignIn` (il `ref.watch(authUserProvider)` basta) oppure togliere il watch e affidarsi alla refresh esplicita, non entrambi.

#### N256 · low · `lib/ui/screens/feed/feed_screen.dart:151`

**Feed non lazy: Column in SingleChildScrollView con tutte le pagine accumulate senza cap e sparkline decorativa per card**

- Evidenza: `SingleChildScrollView` (feed_screen.dart:94-102) con `Column` e `for (int i = 0; i < state.posts.length; i++) _FeedCard(...)` (151-167): nessun `ListView.builder`/`SliverList`. Ogni card monta `_MapSparklineStrip` → `CustomPaint(_TrackSparklinePainter)` (458-481). `FeedPostsNotifier.loadMore` accumula senza limite `[...current.posts, ...page.posts]` (feed_providers.dart:121-123) e il provider è `AsyncNotifierProvider` non autoDispose (130-132): la lista cresce di 20 per ogni 'Carica altri' e resta in memoria per tutta la vita del processo. Stesso difetto strutturale già rilevato per History (#65) ma su file/schermata diversi.
- Scenario: Utente tocca 'Carica altri' 10 volte: 200 `_FeedCard` (ognuna con ClipRRect, KiteCard, CustomPaint, 4 celle metriche, action bar) vengono costruite e layoutate in un solo frame a ogni append e a ogni rebuild (sign-in, blocco, pull-to-refresh); ogni frame di scroll ripaint 200 sparkline. Hitch di centinaia di ms e uso memoria crescente senza mai liberarsi tornando alla tab.
- Fix: Sostituire con `CustomScrollView` + `SliverList.builder` (header/chip row come `SliverToBoxAdapter`), mantenendo `RefreshIndicator`; caricare la pagina successiva su `ScrollController` vicino al fondo; limitare le pagine trattenute (es. tenere solo le ultime 5 pagine o svuotare lo stato quando la tab Feed non è visibile) e rimuovere lo strip decorativo (#58) fino a dati reali.

#### A98 · low · `lib/ui/screens/feed/feed_screen.dart:748`

**La barra azioni delle card del feed non è interattiva e il glifo send-it deriva da isSpotRecord**

- Evidenza: feed_screen.dart:748-779 `_ActionBar`, riga 756 `final String sendItGlyph = post.isSpotRecord ? '▲' : '△';`; `_ActionCell` 792-816 è `ConstrainedBox/Center/Text` senza GestureDetector; il `GestureDetector(behavior: opaque)` della card (313-315) assorbe ogni tap → post detail. feed_repository.dart:405 `isSpotRecord: false`; `FeedPost` (community_models.dart:27-66) non ha campo `reacted`; `FeedApi.fetchReactedSessionIds` (feed_repository.dart:106-109) esiste ma `fetchFeed` (309-323) non lo usa.
- Scenario: Un rider tocca "△ 12" su una card per mettere un send-it rapido dal feed e viene portato nel post detail. Anche dopo aver reagito dal detail, tornando al feed il glifo resta il triangolo vuoto, come se la reazione non fosse registrata.
- Fix: Aggiungere `reacted` a `FeedPost` (o un `Set<String> reactedIds` in `FeedPostsState`) popolato in `fetchFeed` con una chiamata batched a `fetchReactedSessionIds(userId, ids)`; derivare il glifo da quello stato; rendere la cella send-it un tap target che chiama `toggleReaction` e invalida `feedPostsProvider`, oppure togliere l'aspetto bottone alle tre celle. Rimuovere `⤴` finché share non esiste.

#### N282 · low · `lib/ui/screens/feed/feed_screen.dart:756`

**Glifi Unicode usati come icone (▲ △ ◻ ⤴ ◂◂ ▸▸ ▶ ↑ + —) vengono letti letteralmente da VoiceOver**

- Evidenza: feed_screen.dart:756-774 `'$sendItGlyph ${post.sendItCount}'`, `'◻ ${post.commentCount}'`, `'⤴'` in Text senza Semantics; post_detail_screen.dart:657 label bottone `'▲ send it · $sendItCount'` (KitePrimaryButton → 'BLACK UP-POINTING TRIANGLE SEND IT'), :662-664 '◻ N' e '⤴'; jump_replay_screen.dart:249-251 rateLabel '▶ 0.25× SLOW', :1095/:1132 '◂◂'/'▸▸'; session_detail_screen.dart:1129 '▶ REPLAY'; home_screen.dart:521 '+' decorativo senza semantica; delta_chip.dart:41-43 '▲ 1.2' (nessun 'up/down'); history_screen.dart:782 label `'$spotLabel, $valueStr metres'` → 'Unnamed spot, — metres' per sessioni senza salti.
- Scenario: Utente VoiceOver nel post: 'black up-pointing triangle SEND IT punto 168, pulsante', poi 'white medium square 3', 'arrow pointing rightwards then curving upwards'; in History sente 'dash metres' invece di 'nessun salto'.
- Fix: Per ogni glifo passare una label parlante: `Semantics(label: 'Send it, 168', excludeSemantics: true)`, DeltaChip → `Semantics(label: 'su 1.2')`, rateLabel → 'Play a 0.25x', '◻ N' → 'N commenti', History → 'nessun salto'; usare `KiteIcon` al posto dei caratteri dove possibile.

#### N81 · low · `lib/ui/screens/feed/post_detail_screen.dart:231`

**Post detail: '▶ REPLAY THIS JUMP' è una CTA morta con toast obsoleto 'Il replay dei salti arriva con la community' (community già live)**

- Evidenza: post_detail_screen.dart:42 `_kReplayToastText`, 231 `onReplay: () => _showToast(...)`, 469-473 `KiteOutlineButton` sempre abilitato.
- Scenario: Utente preme il bottone outline ben visibile sotto la card record e riceve un messaggio che rimanda a una fase già consegnata.
- Fix: Nascondere il bottone finché non esiste replay remoto (i metrics pubblicati non includono la traccia) oppure copy onesto 'Replay disponibile solo per le tue sessioni' con link alla sessione locale se è propria.

#### N80 · low · `lib/ui/screens/feed/post_detail_screen.dart:362`

**Post detail: menu '⋯' segnala/blocca offerto anche sui propri post e commenti (self-report accettato, self-block fallisce con toast generico)**

- Evidenza: post_detail_screen.dart:362-374 `onMore` sempre attivo sull'header; 775-787 idem sui commenti; report_block_sheet.dart:187-192 mostra 'Blocca utente' senza controllo self; social.sql:60 `check (blocker_id <> blocked_id)` → l'insert fallisce e appare 'Blocco non riuscito. Riprova.' (report_block_sheet.dart:158). mini_profile_sheet.dart:592 già nasconde '⋯' per `isSelf`.
- Scenario: Autore apre il proprio post, tocca ⋯ → 'Blocca utente' → conferma → errore incomprensibile; oppure 'Segnala' → crea un report contro sé stesso nella coda moderazione.
- Fix: Nascondere '⋯' (o le voci) quando `authorId == authUserProvider.id`, come nel mini profile sheet; opzionalmente mostrare lì 'Elimina commento' per i propri commenti.

#### N322 · low · `lib/ui/screens/feed/post_detail_screen.dart:657`

**Il bottone SEND IT del post detail non mostra se l'utente ha già reagito: il secondo tap toglie la reazione senza preavviso**

- Evidenza: post_detail_screen.dart:236-241 passa `detail.reacted` solo all'handler `_handleSendIt(detail.reacted)`; `_ReactionBar` (637-668) non riceve `reacted` e la label a riga 657 è sempre `'▲ send it · $sendItCount'`, stesso `KitePrimaryButton` in entrambi gli stati. `PostDetail.reacted` esiste (feed_repository.dart:70-75).
- Scenario: Rider ha già messo send-it a un post; lo riapre, vede lo stesso bottone amber '▲ SEND IT · 169', lo tocca per 'confermare' e il contatore scende a 168: la reazione è stata rimossa.
- Fix: Passare `reacted` a `_ReactionBar` e variare label/stile (es. '▲ sent it · N' pieno vs '△ send it · N' outline). Test: con `api.reactions` contenente 'me', asserire la label 'sent'.

#### N293 · low · `lib/ui/screens/feed/post_detail_screen.dart:674`

**Post detail: i chip '◻ N' e '⤴' sono disegnati come bottoni outline ma sono inerti**

- Evidenza: post_detail_screen.dart:662-664 `_ReactionCountChip(text: '◻ $commentCount')`, `_ReactionCountChip(text: '⤴')`; :674-703 Container con `border: hairlineStrong`, `minHeight: 48`, stesso aspetto degli outline button, nessun GestureDetector/Semantics; il commento :670-673 li dichiara 'display-only'. (Distinto da #98, che riguarda la barra azioni delle card nel Feed.)
- Scenario: L'utente tocca '⤴' per condividere il post o '◻ 3' per andare ai commenti: nessuna reazione, nessun feedback; con VoiceOver i due elementi non sono nemmeno annunciati come inattivi.
- Fix: Renderli reali (scroll ai commenti / share_plus) o spogliarli dell'aspetto di bottone (nessun bordo, testo tertiary) con `Semantics(label: 'N commenti')`.

#### N79 · low · `lib/ui/screens/feed/post_detail_screen.dart:721`

**Post detail: avatar/nome dei commentatori non tappabili (mini profilo solo per l'autore del post)**

- Evidenza: post_detail_screen.dart:721-725 avatar commento è un `Container` senza gesture; l'header (316-332) ha invece GestureDetector → showMiniProfileSheet.
- Scenario: Utente vuole seguire chi ha commentato: nessuna via se non trovare un suo post.
- Fix: GestureDetector sull'avatar/nome del commento → `showMiniProfileSheet(context, ref, userId: comment.authorId)`.

#### N277 · low · `lib/ui/screens/feed/post_detail_screen.dart:781`

**Il bottone '⋯' delle righe commento è 40×40, sotto il minimo 48**

- Evidenza: post_detail_screen.dart:775-787 `Semantics(button: true, label: 'More', child: GestureDetector(child: SizedBox(width: 40, height: 40, ...)))`, mentre lo stesso controllo nell'header è 48×48 (post_detail_screen.dart:368-370) e in mini_profile_sheet.dart:187-189.
- Scenario: L'utente vuole segnalare un commento offensivo: il bersaglio da 40pt accanto a testo è facile da mancare, e il tap finisce sul testo del commento senza effetto.
- Fix: Portare SizedBox a 48×48 (icona resta 14px centrata) e allineare con `Padding` negativo/`Transform` se serve mantenere l'ingombro visivo.

#### N82 · low · `lib/ui/screens/feed/post_detail_screen.dart:892`

**Post detail: bottone invio commento senza stato disabilitato/spinner durante l'invio**

- Evidenza: post_detail_screen.dart:892-917 `GestureDetector(onTap: onSend)` sempre attivo e stesso aspetto; `_sending` (71, 114-122) non è passato a `_Composer` né usato nel suo build.
- Scenario: Rete lenta: l'utente preme ↑ più volte, nessun feedback visivo (il guard `_sending` evita duplicati ma l'utente non sa che sta inviando).
- Fix: Passare `sending` a `_Composer`, disabilitare il tap e mostrare opacità 0.5/CircularProgressIndicator nel bottone.

#### N311 · low · `lib/ui/screens/gear/gear_screen.dart:176`

**Gear mostra l'empty state 'No gear yet' e '0 ITEMS' mentre gli stream drift stanno ancora caricando**

- Evidenza: gear_screen.dart:176-177 `rollups.isEmpty ? _EmptyState(colors: colors)` e header :162 `itemCount: rollups.length`; `gearRollupProvider` (lib/data/session_providers.dart:231-237) fa `ref.watch(_gearItemsStreamProvider).valueOrNull ?? const []` (e idem per sessionGear/sessions), quindi AsyncLoading è indistinguibile da lista vuota. Stesso pattern del #100 ma su una terza schermata non citata nell'indice.
- Scenario: Utente con quiver popolato (oggi solo in debug) apre YOU → Gear: primo frame mostra '0 ITEMS · 0 H TRACKED' e 'No gear yet — add your quiver' finché lo stream drift non emette; con la futura sheet gear (#16) il flash sarà visibile a ogni apertura.
- Fix: Esporre in `gearRollupProvider` (o in un provider wrapper) lo stato AsyncValue e in `_GearScreenState.build` usare `.when(loading: placeholder, data: ...)` prima di decidere `_EmptyState`.

#### N187 · low · `lib/ui/screens/gear/gear_screen.dart:929`

**Footnote 'Insight · Anteprima' del Gear generalizza: 'Your best heights ALL come on X' da un solo PB e chiama 'under-used' l'item con meno sessioni anche se ne ha molte**

- Evidenza: gear_screen.dart:907-914 prende il primo item la cui bestHeightM == PB assoluto; :916-922 `underused` = item con `sessionCount` minimo tra gli altri, senza soglia; :928-931 copy 'Your best heights all come on the ${pbItem.gear.name}. The ${underused.gear.name} is under-used — N sessions.'
- Scenario: Quiver con 2 ali: 6.0 (1 sessione, PB) e 4.5 (12 sessioni): il testo dice che 'tutti' i migliori salti arrivano con la 6.0 e che la 4.5 è sottoutilizzata.
- Fix: Copy fattuale: 'Il tuo PB (X m) è arrivato con {gear}.'; 'under-used' solo se sessionCount ≤ 20% del totale e ≥ 2 item; altrimenti omettere la frase.

#### N12 · low · `lib/ui/screens/history/history_screen.dart:84`

**Orologio non iniettabile in History/Home/Gear/thirtyDayStats: i widget test dipendono da DateTime.now(); monthsAgo (bug #99) è comunque coprivile con unit test puro**

- Evidenza: history_screen.dart:84 `final DateTime now = DateTime.now();` (usato da `_rangeFor` :299-320), session_providers.dart:446 `DateTime.now()` in thirtyDayStatsProvider, gear_screen.dart:628 `DateTime.now()`. Test: history_test.dart:98 `now = DateTime.now()`, gear_test.dart:96 idem, profile_paywall_test.dart:276; le fixture sono relative all'ora della macchina.
- Scenario: Il bug #99 (SEASON sfora il mese quando il giorno non esiste nel mese target, es. 31 → mese da 30 giorni) può essere coperto solo se il test gira proprio in quei giorni; i test MONTH/SEASON hanno esito dipendente dalla data di esecuzione (fixture a -45/-60/-200 giorni sono al limite delle finestre).
- Fix: Aggiungere `final clockProvider = Provider<DateTime Function()>((_) => DateTime.now);` in data/providers.dart; History/Home/Gear/thirtyDayStats leggono `ref.watch(clockProvider)()`; nei test override con orario fisso (es. `DateTime(2026, 8, 31, 12)`) e aggiungere i casi di confine (31 gennaio→SEASON, cambio anno).

#### A99 · low · `lib/ui/screens/history/history_screen.dart:309`

**Il periodo SEASON di History sfora il mese quando il giorno corrente non esiste nel mese target**

- Evidenza: lib/ui/screens/history/history_screen.dart:310-311 `monthsAgo(now, 6)` / `monthsAgo(now, 12)` con `now` grezzo (giorno del mese incluso); lib/ui/foundation/format.dart:56 `return DateTime(year, month, from.day, ...)` preserva `from.day` e Dart normalizza l'overflow (documentato nel doc comment :41-51, che cita proprio la mitigazione usata da gear_screen.dart:602 `DateTime(now.year, now.month)`). Nessun test di History sui bordi di mese (history_test.dart:160-365).
- Scenario: Il 31 agosto 2026 l'utente seleziona SEASON in History. `monthsAgo(2026-08-31, 6)` calcola DateTime(2026, 2, 31), che Dart normalizza in 2026-03-03. La finestra corrente parte dal 3 marzo invece che da fine febbraio: le sessioni del 28 feb – 2 mar spariscono dal grafico, dai gruppi mensili e dalle medie, e finiscono conteggiate nella finestra "precedente". I chip delta "Avg foil time" / "Pump / min avg" confrontano quindi 180 giorni contro 184.
- Fix: In `_rangeFor(_Period.season)` (history_screen.dart:309-316) usare `monthsAgo(DateTime(now.year, now.month), 6/12)` oppure clampare `from.day` ai giorni del mese target dentro `monthsAgo`; test unitario su 2026-08-31, 2026-03-31, 2026-10-31 verificando `previousEnd == currentStart`.

#### N287 · low · `lib/ui/screens/history/history_screen.dart:451`

**Nessun titolo marcato `header: true`: VoiceOver non può navigare per intestazioni**

- Evidenza: Grep lib/ di `header: true`: 0 risultati. Titoli di schermata renderizzati come Text semplici: history_screen.dart:451 'History', feed_screen.dart:108 'Feed', leaderboard_screen.dart:123, gear_screen.dart:266, coach_screen.dart:149, session_detail_screen.dart:536, spot_screen.dart:251, onboarding H1 (step1_sport.dart:40); le section label ('Last session', '30 days', 'Settings') sono MonoLabel senza semantica di intestazione.
- Scenario: Utente VoiceOver usa il rotore 'Intestazioni' per saltare a 'Settings' nel Profilo o a '30 DAYS' in Home: il rotore è vuoto e deve scorrere elemento per elemento tutta la pagina.
- Fix: Avvolgere titoli e section label in `Semantics(header: true, child: ...)` (o aggiungere un parametro `isHeader` a MonoLabel).

#### N288 · low · `lib/ui/screens/history/history_screen.dart:778`

**History: righe senza salti a opacità 0.55 portano le caption 8-9px a ~2.2:1 (dark) / ~2.0:1 (light), sotto il ≥4.5:1 e sotto i 9px minimi della ui-spec**

- Evidenza: history_screen.dart:778-779 `Opacity(opacity: hasJumps ? 1.0 : 0.55, ...)` applicato a tutta la riga; dentro, testo textTertiary a 8–9px (:816-823 mese, :857-864 meta 'WING · 2H10', :886-893 'NO JUMPS'). textTertiary #6E8188 al 55% su bgInk #0B0F12 ≈ #414E53 → 2.24:1; in light 1.99:1 (script scratchpad/contrast.py). ui-spec.md:173 chiede `opacity:.55`, ma la regola ≥4.5:1 (ui-spec.md:96) è violata.
- Scenario: Rider wing (che non salta mai) apre History: ogni sua sessione è una riga sbiadita in cui data, durata e 'NO JUMPS' sono illeggibili a 2:1 — proprio l'utente wing ha tutto lo storico attenuato.
- Fix: Non attenuare l'intera riga: applicare l'opacità solo allo sparkline e al valore '—', mantenendo testi a piena opacità (o usare textMuted); in alternativa alzare l'opacità a ≥0.85 per i testi.

#### N180 · low · `lib/ui/screens/history/history_screen.dart:832`

**Ogni riga di History mostra lo stesso SparkArc decorativo: parabola identica per un salto da 1 m e da 8 m**

- Evidenza: history_screen.dart:829-838 `SparkArc(color: colors.measure, progress: hasJumps ? 1.0 : 0.0, showApexDot: hasJumps, strokeWidth: 1.4)` — nessun input dal salto. spark_arc.dart:84-87 'a stylised quadratic jump arc, not a physically-accurate trajectory', controllo fisso `Offset(size.width/2, -size.height*0.12)`.
- Scenario: L'utente scorre lo storico e percepisce l'arco come mini-profilo del miglior salto; tutte le righe con salti sono uguali, quindi il glifo comunica un dato che non esiste.
- Fix: Scalare l'altezza dell'apice con `bestHeight / profile.bestHeightM` (0..1) o sostituire con un'icona statica senza semantica di dato.

#### A100 · low · `lib/ui/screens/home/home_screen.dart:145`

**Home e History mostrano l'empty state "No sessions yet" mentre lo stream sessioni sta ancora caricando**

- Evidenza: lib/ui/screens/home/home_screen.dart:82 `final List<SessionListItem> sessions = sessionsAsync.valueOrNull ?? const [];` → :85-87 `lastSession = null` durante AsyncLoading → :149-150 `_EmptyLastSessionCard` ('No sessions yet — your first ride will land here', :669). Lo stesso file protegge correttamente solo il link 'ALL N ›' con `sessionsAsync.when(loading: () => null)` (:141-145). lib/ui/screens/history/history_screen.dart:86-87 `ref.watch(sessionsStreamProvider).valueOrNull ?? const []` → :157-158 `allSessions.isEmpty ? _EmptyState` e header '0 SESSIONS · 0 H ON WATER' (:152-154) in loading.
- Scenario: Cold start con archivio popolato: il primo frame della Home mostra "No sessions yet — your first ride will land here" al posto della card dell'ultima sessione, poi la sostituisce quando la query drift emette. Con centinaia di sessioni (decodifica JSON delle metriche per riga) il flash dura ben oltre un frame. Identico entrando nella tab STATS. Per chi ha appena registrato la prima sessione, il messaggio e indistinguibile da "la sessione e andata persa".
- Fix: Home: `sessionsAsync.when(loading: skeleton/SizedBox, error: card errore, data: (list) => list.isEmpty ? _EmptyLastSessionCard : _LastSessionCard)`; History: stesso `when` attorno a :157 e header con count nullo in loading. Test con stream che non emette: `find.text('No sessions yet…')` → findsNothing.

#### N182 · low · `lib/ui/screens/home/home_screen.dart:237`

**Saluto Home "Wind's up, Rider" è statico: afferma che c'è vento anche con 3 kt o meteo non disponibile**

- Evidenza: home_screen.dart:236-237 `Text("Wind's up, $riderName", …)` nel `_Header`, che riceve solo `riderName` e `now` (:177-186), mai il `WindNow`; l'hero sotto può mostrare '—'/'Meteo non disponibile' (:372, :401-402).
- Scenario: Giornata senza vento o senza home spot: la prima riga dell'app dice 'Wind's up'.
- Fix: Passare `wind?.speedKt` all'header: 'Wind's up' solo se ≥ soglia (es. 12 kt), altrimenti saluto neutro ('Ciao, {nome}'); usare `prefs.displayName` (cfr. audit 67).

#### N294 · low · `lib/ui/screens/home/home_screen.dart:249`

**Avatar della Home etichettato `Semantics(label: 'Profile')` ma non interattivo**

- Evidenza: home_screen.dart:249-270 `Semantics(label: 'Profile', child: Container(38×38, child: Text(initial)))` senza GestureDetector/onTap né `button`; l'unico accesso al profilo è la tab 'You' (app_shell.dart:55).
- Scenario: Utente VoiceOver sente 'Profile, R' in alto a destra, fa doppio tap aspettandosi il profilo: nulla; l'utente vedente tocca l'avatar (affordance standard) senza effetto.
- Fix: Collegare `onTap: () => navigationShell/`context.go(KiteRoutes.profile)` con `Semantics(button: true)`, oppure marcare l'avatar `ExcludeSemantics` se resta decorativo.

#### N275 · low · `lib/ui/screens/home/home_screen.dart:368`

**Home hero: Row numerale/KT/caption senza Flexible va in overflow con Dynamic Type ≥ ~1.5x (con dato) o ~1.8x (caption 'Meteo non disponibile')**

- Evidenza: home_screen.dart:368-413: `Row(crossAxisAlignment: end, children: [Text(44px), SizedBox(5), Text('KT'), SizedBox(8), Padding(child: Text(caption 11px))])` — nessun Flexible/Expanded/ellipsis; la Row sta in una Column dentro `Expanded` (352) affiancata a `WindRose(size: 56)` (417-421). Larghezza utile su iPhone SE: 375-40 gutter-2 bordo-32 padding-56 rosa ≈ 245px. Con `wind == null` la caption è 'Meteo non disponibile' (21 caratteri mono): a 1.0x ≈ 173px, a 1.5x ≈ 255px > 245 → RenderFlex overflow; con dato ('22' + 'KT' + 'GUST 27 · SSE') overflow a 2.0x. Nessun `MediaQuery.textScaler` in lib/ (grep 0).
- Scenario: Rider con testo grande (AX1/AX2 su iOS, comune tra over-40) apre la Home con home spot impostato e meteo offline: la caption 'Meteo non disponibile' viene troncata di netto (in release l'overflow è clippato) e il numero del vento può uscire dalla card.
- Fix: Rendere la caption `Flexible(child: Text(..., maxLines: 2, overflow: ellipsis))` o spostarla su una riga propria (come fa spot_screen.dart:370-378), e avvolgere il numerale in `FittedBox(fit: scaleDown)`; aggiungere un widget test a textScaler 2.0 su 375pt.

#### N71 · low · `lib/ui/screens/home/home_screen.dart:401`

**Home e Spot: stato di caricamento meteo collassato nella caption di errore 'Meteo non disponibile'**

- Evidenza: home_screen.dart:72-76 `weatherAsync.valueOrNull` scarta loading/error; 401-402 `wind == null ? _kNoWeatherCaption`; 419 WindRose a 0° (freccia N) senza dato; spot_screen.dart:152-153, 315-316 e 450-453 identico.
- Scenario: Ogni cold start con home spot impostato: la hero mostra '—', freccia Nord e 'Meteo non disponibile' per la durata della fetch (edge function + Open-Meteo), poi il numero compare; l'utente percepisce un errore intermittente.
- Fix: Usare `weatherAsync.when` (o `isLoading`) e mostrare 'Caricamento…'/skeleton durante il fetch; riservare 'Meteo non disponibile' a error/data null; nascondere la WindRose senza dato.

#### N312 · low · `lib/ui/screens/home/home_screen.dart:503`

**Il tile tratteggiato '+' (aggiungi spot) in Home è un'affordance morta senza handler, con commento obsoleto**

- Evidenza: home_screen.dart:489-497 `_SecondarySpotsRow` rende solo `_AddSpotTile`; :503-533 `_AddSpotTile` è `SizedBox`+`CustomPaint`+`Text('+')` senza GestureDetector né Semantics; doc comment :500-502 giustifica l'assenza di rotta con 'onboarding 1.3's search field is itself purely visual', affermazione falsa dal T11 (step3_home_spot.dart:1-11 ricerca reale). Renderizzato solo con home spot impostato (:121-133).
- Scenario: Rider con home spot impostato vede sotto l'hero un riquadro tratteggiato '+' grande 52px, lo tocca aspettandosi di aggiungere un secondo spot: nessuna reazione, nessun feedback.
- Fix: Rimuovere `_SecondarySpotsRow`/`_AddSpotTile` finché non esiste un flusso multi-spot, oppure cablarlo alla sheet di scelta spot proposta per #17; aggiornare il commento :500-502.

#### N189 · low · `lib/ui/screens/home/home_screen.dart:1067`

**Ore in acqua arrotondate all'intero: sessioni reali sotto i 30 min diventano '0 H' in Home, Profilo e Gear**

- Evidenza: home_screen.dart:1067 `'${stats.hoursOnWater.round()} H'`; profile_screen.dart:695 `'${stats.hoursOnWater.round()}'` unit 'H'; gear_screen.dart:726-727 `'${item.hoursTracked.round()} H'`; history_screen.dart:454 `${totalHours.round()} H ON WATER`.
- Scenario: Primo utente fa una sessione di 25 minuti: Home '30 DAYS' mostra '1 SESSIONS · 0 H', Profilo 'On water 0 H' — dato reale mostrato come zero.
- Fix: Helper `formatHours(double h)` → '<1h: NN MIN', '1–10h: 1 decimale', '>10h: intero'; usarlo nei 4 call site.

#### N77 · low · `lib/ui/screens/leaderboard/leaderboard_screen.dart:145`

**Leaderboard: utente loggato ma senza rank (page.you == null) non vede né card né messaggio**

- Evidenza: leaderboard_screen.dart:143-148 catena `if (offline) … else if (!signedIn) … else if (page.you != null)`: per signedIn && you == null non viene renderizzato nulla al posto della You card.
- Scenario: Nuovo iscritto senza sessioni pubbliche apre la classifica: solo la lista altrui, nessuna indicazione del perché non compare né di come entrare.
- Fix: Aggiungere un ramo `else` con KiteCard 'Non sei ancora in classifica — pubblica una sessione pubblica' + link a History.

#### A102 · low · `lib/ui/screens/leaderboard/leaderboard_screen.dart:195`

**Leaderboard: il selettore di spot "CHANGE ›" è un'affordance finta**

- Evidenza: lib/ui/screens/leaderboard/leaderboard_screen.dart:164-207 `_SpotSelectorRow` è `Container` → `Row` di `KiteIcon`, `Text(spotName)`, `Text('CHANGE ›')` (:194-202) senza GestureDetector/InkWell/Semantics button; commento :161-162 'visual only — spot switching itself out of scope'. Lo spot arriva solo da `homeSpotIdProvider` (lib/data/community/leaderboard_providers.dart:264, :278); `LeaderboardQuery` (:227) non ha campo spot.
- Scenario: Un rider in trasferta vuole la classifica dello spot dove si trova: vede la riga con nome dello spot e "CHANGE ›", la tocca ripetutamente senza effetto, e non esiste nessun altro punto in app per cambiare lo scope della classifica.
- Fix: Rimuovere il testo 'CHANGE ›' (leaderboard_screen.dart:194-202) lasciando la riga come intestazione, oppure aggiungere `spotId` a `LeaderboardQuery` (leaderboard_providers.dart:227) con default `homeSpotIdProvider` e aprire dalla riga una sheet di ricerca spot (riuso `spotSearchProvider`). Spec Must 'leaderboard per spot/periodo' (spec:43) resta coperta dallo home spot finché #17 non è chiuso.

#### N78 · low · `lib/ui/screens/leaderboard/leaderboard_screen.dart:433`

**Leaderboard: righe non tappabili, nessun accesso al mini profilo/follow di un rider in classifica**

- Evidenza: leaderboard_screen.dart:433-513 `_RankedRow` senza GestureDetector/InkWell; `LeaderboardEntry` (community_models.dart:247-267) non trasporta `userId` sebbene l'RPC restituisca `user_id` (leaderboard.sql:120); il mapping leaderboard_providers.dart:195-202 lo scarta.
- Scenario: Rider vede il #1 del suo spot e vuole seguirlo: deve trovare un suo post nel feed; dalla classifica non può fare nulla.
- Fix: Aggiungere `userId` a LeaderboardEntry, wrappare la riga in InkWell → `showMiniProfileSheet(context, ref, userId:)`.

#### N75 · low · `lib/ui/screens/onboarding/onboarding_flow.dart:70`

**Onboarding: nessun PopScope, il back di sistema (Android) allo step 2-4 chiude l'app invece di tornare allo step precedente**

- Evidenza: onboarding_flow.dart:70-71 `_next/_back` solo tramite bottoni; `grep -rn "PopScope|WillPopScope" lib` → 0 risultati; router.dart:77-80 `/onboarding` è una route singola senza stack interno.
- Scenario: Su Android l'utente allo step 3 preme back per correggere il livello: l'app va in background/chiude e riparte dallo step 1 (stato locale perso).
- Fix: Avvolgere `OnboardingFlow` in `PopScope(canPop: _step == 1, onPopInvokedWithResult: (didPop, _) { if (!didPop) _back(); })`.

#### N243 · low · `lib/ui/screens/onboarding/onboarding_flow.dart:73`

**Nessuna dichiarazione di età minima (né ToS/consenso, cfr. audit 76): minori possono usare la community senza che il titolare possa dimostrare alcuna verifica — decisione legale, non bug**

- Evidenza: onboarding_flow.dart:73-92 `_finish` persiste solo sport/livello/home spot/nome/toggle; step1-4 non contengono alcun campo età/data di nascita (grep -rniE 'età|age|birth|minor' lib → nessun risultato). login_sheet.dart:18-21 apre direttamente Sign in with Apple. config.toml:278-281 hook `before_user_created` commentato. Community con UGC (comments, social.sql:18) e sessioni pubbliche con spot+orario (core.sql:43-46).
- Scenario: Tredicenne installa l'app, accede con l'Apple ID familiare, pubblica sessioni pubbliche con spot e orario e riceve commenti da sconosciuti: trattamento di dati di minore senza consenso del genitore, senza che il titolare possa dimostrare alcuna verifica.
- Fix: Aggiungere alla login sheet una conferma obbligatoria 'Ho almeno 16 anni (14 in Italia)' con link all'informativa, salvata in `profiles.age_confirmed_at`; rating App Store coerente (12+/17+ per UGC); in alternativa data di nascita con blocco sotto soglia.

#### N113 · low · `lib/ui/screens/onboarding/onboarding_flow.dart:120`

**Onboarding step 3: SKIP dopo aver toccato uno spot non scarta la selezione e lo spot viene comunque salvato come home spot**

- Evidenza: onboarding_flow.dart:118 `onSelect` scrive `_homeSpotId`; :120 `onSkip: _next` avanza senza azzerarlo; :79-80 `_finish` chiama `prefs.setHomeSpot(homeSpotId)` se non null. Con la nuova CTA (step3_home_spot.dart:145-146) 'Continue without one' compare SOLO quando `selectedSpotId == null`; una volta selezionato l'unico modo per 'proseguire senza' è il link SKIP (step3:105), che non pulisce nulla.
- Scenario: Utente cerca 'Stagnone', tocca la card, ci ripensa e preme SKIP → step 4 → FINISH: la Home mostra la fascia home spot 'Lo Stagnone' che non voleva, e non esiste UI per rimuoverla (audit 17).
- Fix: `onSkip: () => setState(() { _homeSpotId = null; _step += 1; })` per lo step 3; aggiungere un test in test/ui/onboarding_test.dart 'tap su risultato + SKIP non persiste homeSpot'.

#### N74 · low · `lib/ui/screens/onboarding/step2_level.dart:74`

**Onboarding step 2 promette 'hide discouraging leaderboards' ma il livello non è mai letto da get_leaderboard/get_my_rank né dal client**

- Evidenza: step2_level.dart:73-76 copy 'to hide leaderboards you'd find discouraging'; leaderboard_providers.dart:247-272 la query usa solo sport, spot e userId; `grep -i level supabase/migrations/20260804115519_leaderboard.sql` → 0 risultati.
- Scenario: Rider 'Learning' sceglie il livello aspettandosi una classifica filtrata e trova la stessa top globale.
- Fix: Rimuovere la promessa dal copy (tenere solo 'calibrate Coach advice') o implementare un filtro/sezione per livello lato RPC.

#### N306 · low · `lib/ui/screens/onboarding/step3_home_spot.dart:97`

**Onboarding step 3: durante la ricerca in corso mostra l'intestazione 'Results' vuota senza indicatore di caricamento (step3_home_spot.dart:97-131)**

- Evidenza: lib/ui/screens/onboarding/step3_home_spot.dart:93-99 `statusMessage` è '' quando `_query` non è vuota, online e `resultsAsync.isLoading` (la condizione `results.isEmpty && !resultsAsync.isLoading` è falsa); :118-140 con `statusMessage.isEmpty` viene renderizzato `MonoLabel('Results')` seguito da zero `_SpotRow` (`results` = `valueOrNull ?? const []`, :91). Nessun `CircularProgressIndicator`/skeleton nel file. Il diff non committato di questo file (bottone 'Continue without one') non tocca questa logica.
- Scenario: Utente digita 'stagnone' con rete lenta: per 1-3 s vede l'etichetta 'Results' e nulla sotto, indistinguibile da 'nessun risultato' finché la risposta non arriva; se la rete è assente e il timeout è lungo (vedi audit 80) l'attesa è indefinita e muta.
- Fix: In `build` aggiungere un ramo `resultsAsync.isLoading && _query.isNotEmpty` che mostra `MonoLabel('Searching…')` (o un `LinearProgressIndicator` sottile sotto il campo) al posto dell'intestazione 'Results'; test in test/ui/onboarding_test.dart con un `Completer` non completato nel fake repository.

#### N214 · low · `lib/ui/screens/onboarding/step4_permissions.dart:94`

**Copy iOS/Watch-only non gatata per piattaforma (Apple Health, Location-always, Apple Watch) e sorgente sessione 'WATCH ULTRA' hardcoded in session detail — rilevante solo al lancio Android**

- Evidenza: step4_permissions.dart:70-73 'Location — always … session started on the Watch', :94-97 'Apple Health'; step1_sport.dart:121 'Works with Apple Watch alone.'; profile_screen.dart:344 label `'Account Apple collegato'`; profile_screen.dart:812-815 riga 'Watch app · ULTRA 2' con pallino verde (audit 103); session_detail_screen.dart:562 `'WATCH ULTRA'` hardcoded come sorgente di ogni sessione. Nessun `Platform.isAndroid`/`defaultTargetPlatform` in lib/ oltre a theme.dart:137.
- Scenario: Utente Android: onboarding chiede consenso ad 'Apple Health' e promette un Watch; il profilo dichiara 'Watch app ULTRA 2' connesso; ogni dettaglio sessione (anche una futura sessione da telefono) è etichettato 'WATCH ULTRA'. Violazione data-honesty e confusione.
- Fix: Gate con `defaultTargetPlatform`/`Platform.isIOS`: nascondere card Health/Watch su Android, copy step1 neutro, riga Watch solo iOS; l'etichetta sorgente in session detail deve derivare dal payload (`deviceModel`/`source` nel WatchPayload schema) o essere omessa.

#### N27 · low · `lib/ui/screens/paywall/paywall_screen.dart:414`

**Separatore decimale incoerente: 51 toStringAsFixed con '.' in 14 file, ma il prezzo forza la virgola ('8.42 M' e '4,99 €' nella stessa app), nessun NumberFormat**

- Evidenza: paywall_screen.dart:411-420 `_euroLabel` → `value.toStringAsFixed(2).replaceAll('.', ',')` + ' €'; `grep -rn toStringAsFixed lib/` = 51 occorrenze in 14 file (es. home_screen.dart:730 `heroHeight?.toStringAsFixed(2)`, session_detail_screen.dart:186/1261, jump_replay_screen.dart:696/713); nessun NumberFormat (intl assente). docs/design/ui-spec.md:246 usa '13.2' per i numerali e :282/mock_data.dart:601 '4,99€' per i prezzi: convenzione mista da fissare.
- Scenario: Utente IT legge '8.42 M' e subito sotto '4,99 €'; utente EN legge '4,99 €' (che in en è ambiguo). Con IAP StoreKit reale il prezzo arriverà già localizzato da `ProductDetails.price`, rendendo `_euroLabel` obsoleto.
- Fix: Decidere nella ui-spec: numerali mono sempre con '.' (documentato) e prezzi da StoreKit (`product.price` localizzato) — rimuovere `_euroLabel`; oppure `NumberFormat.decimalPatternDigits(locale, decimalDigits: 2)` ovunque.

#### N84 · low · `lib/ui/screens/profile/profile_screen.dart:295`

**Profilo: icona ingranaggio accanto all'avatar è un bottone visivo senza onTap**

- Evidenza: profile_screen.dart:289-304 `Container` bordato con `KiteIcon.gear`, commento 'Decorative only', nessun GestureDetector; stesso stile dei bottoni reali (`BackChevron`, `_AddButton`).
- Scenario: Utente tocca l'ingranaggio per le impostazioni: nulla. (Diverso da #73 che riguarda le righe settings.)
- Fix: Rimuovere l'icona o farla scrollare alla sezione Settings / aprire il foglio 'Modifica profilo'.

#### N85 · low · `lib/ui/screens/profile/profile_screen.dart:346`

**Profilo loggato: subtitle obsoleto 'profilo completo in arrivo' mentre la sezione profilo reale è già sotto (tap/logout = audit #18)**

- Evidenza: profile_screen.dart:344-349 subtitle 'Community collegata · profilo completo in arrivo' e `onTap: null` quando signedIn; `_SettingsRow` 936 rende comunque '›'; la sezione profilo reale (T12) è renderizzata subito sotto (196-199).
- Scenario: Utente loggato legge che il profilo 'arriva' mentre è già editabile nella riga successiva; tocca la riga con chevron e non succede nulla (nessun logout: vedi #18).
- Fix: Aggiornare il subtitle (es. l'email/Apple ID) e usare la riga per 'Esci' (signOut) o rimuovere il chevron.

#### N301 · low · `lib/ui/screens/profile/profile_screen.dart:377`

**Sezione identità reale: loading e fallimento fetch di myProfileProvider/profileCountsProvider (inghiottiti come null/0 nel provider) mostrati come 'Scegli uno username · 0 follower' e sheet Modifica con campi vuoti**

- Evidenza: profile_screen.dart:373 `ref.watch(myProfileProvider).valueOrNull` e :374-376 `profileCountsProvider(userId).valueOrNull ?? ProfileCounts(0,0)`; :377 `profile?.username != null ? '@…' : 'Scegli uno username'`. Nessun ramo `isLoading`/`hasError`. A :392-393 il sheet viene aperto con `profile: null` in quei casi, quindi i campi Nome/Username (:494-497) risultano vuoti anche se l'utente ha già un profilo.
- Scenario: Rete lenta o errore Supabase: l'utente loggato con username già scelto vede 'Scegli uno username · 0 follower · 0 following', apre 'Modifica' e trova i campi vuoti; se salva un nome diverso sovrascrive il display name senza aver mai visto quello attuale.
- Fix: Distinguere gli stati: `AsyncValue.when` con skeleton/'—' in loading e 'Profilo non disponibile · riprova' in errore; disabilitare 'Modifica' finché il profilo non è caricato (o passare al sheet il valore aggiornato via `ref.watch`, come nel fix di #71).

#### N285 · low · `lib/ui/screens/profile/profile_screen.dart:631`

**Campi 'Nome' e 'Username' del foglio Modifica profilo sono TextField senza label né hint associati**

- Evidenza: profile_screen.dart:620-640 `_EditField`: `MonoLabel(label)` separato (623) e `TextField(decoration: InputDecoration(isDense, contentPadding, border: none))` (631-639) senza `labelText`/`hintText`; gli altri campi dell'app usano `hintText` (step3_home_spot.dart:184, step4_permissions.dart:228, post_detail_screen.dart:866).
- Scenario: Utente VoiceOver apre 'Modifica profilo': i due campi vengono annunciati come 'campo di testo' anonimi; non sa quale sia il nome e quale lo username, rischiando di inviare lo username nel campo sbagliato (errore 'Nome già in uso' fuorviante).
- Fix: Passare `decoration: InputDecoration(labelText: label)` o `hintText: label`, oppure avvolgere il Column in `MergeSemantics` con `Semantics(textField: true, label: label)`.

#### N63 · low · `lib/ui/screens/profile/profile_screen.dart:788`

**Supporto in-app (Should, non Must) assente: nessuna riga contatto/ticket nel Profilo**

- Evidenza: _SettingsCard rows (profile_screen.dart:788-830): Units, Lingua, Appearance, Session privacy, Watch app, Measurement & tolerance, Export my data, Gear/Quiver — nessuna riga di supporto; grep -ri 'support|assistenza|feedback' su lib/ui → 0 azioni.
- Scenario: Utente con sessione persa o sync bloccata non ha alcun modo di contattare il supporto dall'app, contraddicendo l'anti-requisito 'supporto inesistente'.
- Fix: Riga 'Aiuto e supporto' → mailto/form con diagnostica allegata (versione, watch, stato outbox) o link a un canale; policy di risposta dichiarata nella pagina.

#### A103 · low · `lib/ui/screens/profile/profile_screen.dart:812`

**Lo stato 'Watch app · ULTRA 2' con pallino verde è hardcoded**

- Evidenza: profile_screen.dart:810-816 `_SettingsRow(label: 'Watch app', trailingText: 'ULTRA 2', trailingColor: colors.ok, trailingDotColor: colors.ok)` costanti; doc comment :34-36 'static for now'. Lato nativo AppDelegate.swift:56 `watchSession = WCSession.isSupported() ? .default : nil`, delegate :183-196, ma il canale `kite/watch_sync` (:78-80; lib/platform/watch_sync.dart:16) trasporta solo `sessionPayload`: nessun metodo che esponga isPaired/isWatchAppInstalled/activationState a Flutter.
- Scenario: Utente installa solo l'app iPhone, o l'app watch non si installa sul suo Watch: nessuna sessione arriva mai. Apre YOU per capire perché e legge 'Watch app: ULTRA 2' con pallino verde, cioè 'abbinata e funzionante'; non ha alcun modo di diagnosticare il problema e conclude che l'app è rotta.
- Fix: Aggiungere al MethodChannel `kite/watch_sync` un metodo `getWatchState` (e/o push `watchStateChanged` da `activationDidCompleteWith`/`sessionWatchStateDidChange`) che restituisca {isPaired, isWatchAppInstalled, activationState}; provider `watchStateProvider` in lib/platform; riga 'Watch app' con valori 'ABBINATO' (ok) / 'NON ABBINATO' (alert) / '—' se non supportato, e onTap con istruzioni. Aggiornare profile_paywall_test.dart:323.

#### N289 · low · `lib/ui/screens/session/jump_replay_screen.dart:104`

**Reduce Motion ignorato: entrance 1400ms, sweep PB 800ms, count-up del numerale e haptic partono sempre**

- Evidenza: jump_replay_screen.dart:104-125 `_entrance = AnimationController(duration: 1400ms)..forward()` in initState, :127-142 `_pbSweep`, :657 numerale interpolato `heightM * t`, :239-245 `HapticFeedback.lightImpact` all'apice; nessuna lettura di `MediaQuery.disableAnimationsOf(context)` / `accessibleNavigation` in lib/ (grep 0). Anche KiteToggle (kite_toggle.dart:44-47) e RefreshIndicator animano incondizionatamente.
- Scenario: Utente con 'Riduci movimento' attivo (vestibolare) apre un replay: per 1.4 s il numero conta da 0.00 a 8.42, l'arco si traccia, la banda appare, poi la barra ambra scorre sul numerale; con VoiceOver il valore letto durante l'entrance è quello intermedio.
- Fix: In `_buildBody` leggere `MediaQuery.disableAnimationsOf(context)`: se true impostare `_entrance.value = 1.0` (e `_pbSweep.value = 1.0`) senza `forward()`, mostrare subito il valore finale e saltare il count-up; disabilitare l'haptic in accessibleNavigation.

#### N255 · low · `lib/ui/screens/session/jump_replay_screen.dart:145`

**Jump Replay: setState globale per tick di animazione con ricalcolo di previousBest/popSpeed e 6 TextPainter per paint — inefficienza senza evidenza di jank**

- Evidenza: `_onTick` fa `setState(() {})` (145-147) ed è listener di `_entrance` (104-107) e `_pbSweep` (127-130); il controller di playback fa `setState` a ogni frame (221-228). Ogni build ricalcola `_previousBestExcludingThisJump(allSessions, ...)` (320-324 → 477-490: doppio ciclo su tutte le sessioni × salti) e `_popSpeedKt(detail, jump)` (331 → 496-504: `detail.track.reduce` su tutta la traccia), poi ricostruisce l'albero completo (347-467). `_AltitudeArcPainter.paint` (819-1003) chiama `_paintLabel` 7 volte per frame (845-857, 884-891, 950-956, 975-981), ognuna con `TextPainter..layout()` nuovo (1005-1025). Misura probe: `reduce` su 10.800 punti ×60 frame = 3 ms su VM desktop; su device AOT il costo per frame di rebuild+layout è dello stesso ordine del budget 8,3 ms a 120Hz.
- Scenario: Utente apre il replay di un salto di una sessione da 10.800 punti con 200 sessioni in archivio: per 1,4 s di entrance, 0,8 s di sweep PB e fino a 20 s di playback a 0,25×, ogni frame ricostruisce tutta la schermata, scandisce 200×N salti e 10.800 punti, e rilayouta 7 testi: animazione 'hero' a scatti proprio dove la spec §1.7 chiede fluidità.
- Fix: Calcolare `previousBest`/`popSpeedKt`/`grade` una sola volta in `didChangeDependencies`/`ref.listen` (o in un provider derivato) e non nel build; sostituire `setState` globale con `AnimatedBuilder`/`ListenableBuilder` che avvolgono solo `_NumeralBlock`, il `CustomPaint` dell'arco e la scrub-row; pre-layoutare i TextPainter delle etichette statiche (assi, POP/LAND/APEX) nel costruttore del painter o in cache.

#### A104 · low · `lib/ui/screens/session/jump_replay_screen.dart:176`

**Scrub e play vengono ignorati dall'arco per i primi 1400ms di Jump Replay**

- Evidenza: lib/ui/screens/session/jump_replay_screen.dart:176-177 `double get _revealProgress => _entrance.isCompleted ? _scrubProgress : _arcReveal.value;`; `_setScrub` :185-195 chiama solo `_stopPlayback()` (:183 `_playback?.stop()`) e non tocca `_entrance`; `_togglePlay` :205-234 idem; `_step` :203 passa da `_setScrub`. `_scrubProgress = 1.0` iniziale a :97. Entrance 1400ms creata a :104-107 con `_entrance.forward()` :125.
- Scenario: L'utente apre il Jump Replay e nei primi 1.4 s trascina la manopola all'inizio: manopola e label vanno a `0.00 S`, ma l'arco continua la traccia automatica fino a completarsi, poi al completamento dell'entrance sparisce di colpo tornando a zero. Identico premendo play entro il primo secondo e mezzo: il playback parte e il tempo scorre, ma l'arco resta guidato dall'entrance. Il controllo appare rotto/desincronizzato.
- Fix: Aggiungere `void _finishEntrance() { if (!_entrance.isCompleted) { _entrance.stop(); _entrance.value = 1.0; } }` e chiamarlo all'inizio di `_setScrub` (:185) e `_togglePlay` (:205), così `_revealProgress`/`_bandOpacity`/`_gradeOpacity` (:176-181) passano subito al ramo scrub; `_maybeStartPbSweep` riceve comunque `completed` dal set value=1.0. Test jump_replay_test.dart: drag a t=400ms → `revealProgress` del painter == `_scrubProgress`.

#### A105 · low · `lib/ui/screens/session/jump_replay_screen.dart:205`

**Il pulsante play di Jump Replay non mette mai in pausa e mostra una velocita diversa da quella in esecuzione**

- Evidenza: jump_replay_screen.dart:205-234 `_togglePlay`: nessun ramo pausa — :216 `_playback?.dispose()`, :218-221 nuovo `AnimationController`, :230-233 `setState { _rateIndex = nextRateIndex; ... }`, :234 `controller.forward()`. Nessun `isAnimating`/'Pause' nel file (grep → 0). Label `_rateLabel` :247-252 mostra il rate *successivo* (commento :206-209 lo dichiara voluto). Transport :1097-1123: `Semantics(label: 'Play')` fisso, `rateLabel` come testo del bottone.
- Scenario: L'utente avvia il replay a 0.25x per studiare la fase di stallo e a meta arco vuole fermarsi sull'apice. Tocca di nuovo ▶: invece di mettere in pausa, il replay riparte dalla posizione corrente a 0.5x e la label passa a "▶ 1×". Durante la riproduzione la label non descrive nè la velocita in esecuzione nè, in modo evidente, quella successiva.
- Fix: Separare play/pause dal ciclo rate in `_ScrubAndTransport` (jump_replay_screen.dart:1060-1140): bottone centrale → `_playback?.isAnimating == true ? _playback!.stop() : _startPlayback(rate)` con label/icona `▶`/`❚❚` e `Semantics(label: isPlaying ? 'Pause' : 'Play')`; rate su chip dedicati `0.25×/0.5×/1×` (KiteSegmentedControl o `_TransportButton` piccoli) che evidenziano il rate corrente; `_rateLabel` (:247) diventa il rate in uso. Aggiornare test :212-240 ('playback runs to completion') e aggiungere test pausa.

#### N279 · low · `lib/ui/screens/session/jump_replay_screen.dart:367`

**Jump replay: numerale a 90px senza FittedBox va a capo carattere per carattere (righe sovrapposte, height 0.82) con text scaling ≥ ~1.4x o altezze a due cifre**

- Evidenza: jump_replay_screen.dart:366-367 `Stack(clipBehavior: Clip.hardEdge, children: [_NumeralBlock(...)])` dentro Padding 20 (365); `_NumeralBlock` 661-673 `Text(displayed.toStringAsFixed(2), fontSize: 90, letterSpacing: -0.055*90)` senza FittedBox. Larghezza '12.40' a 90px mono ≈ 5×54−25 ≈ 245px su 335 disponibili (375−40); a 1.5x ≈ 370px > 335 → il testo non può andare a capo e lo Stack lo clippa senza errore visibile.
- Scenario: Rider con AX1 apre il replay del salto da 12.40 m: legge '2.4' o '12.4' con le cifre esterne mozzate — il numero più importante della schermata è sbagliato a occhio.
- Fix: Avvolgere il Text in `FittedBox(fit: BoxFit.scaleDown)` con `SizedBox(width: double.infinity)` e rimuovere la dipendenza dal clip dello Stack (che serve solo allo sweep PB: usare `ClipRect` solo attorno al `_PbSweepPainter`).

#### N70 · low · `lib/ui/screens/session/jump_replay_screen.dart:508`

**Jump replay: stati 'Session not found' / 'Jump not found' / 'Could not load' senza alcun pulsante Close (vicolo cieco)**

- Evidenza: jump_replay_screen.dart:508-524 `_StatusMessage` è solo un `Text` centrato; la `_TopBar` con il bottone Close è costruita solo dentro `_buildBody` (352-357), quindi `_close` (254-260) non è raggiungibile in quegli stati. Confronto: session_detail_screen.dart:102-128 include `BackChevron` nel suo `_StatusMessage`.
- Scenario: Sessione con 3 salti, replay aperto sul salto #3, poi la sessione viene re-ingestata/aggiornata con 2 salti (o deep link a un indice errato): schermo nero immersivo con la sola scritta 'Jump not found.' e nessun controllo; su iOS resta solo lo swipe-back di sistema, assente se la route è la prima dello stack.
- Fix: Aggiungere `_ChromeButton` Close (o `BackChevron`) dentro `_StatusMessage`, con lo stesso fallback `_close`.

#### A106 · low · `lib/ui/screens/session/jump_replay_screen.dart:570`

**Affordance morte: condivisione replay con handler vuoto, filtro storico, 'CHANGE' leaderboard, azioni Coach**

- Evidenza: jump_replay_screen.dart:565-572 `_ChromeButton(semanticLabel: 'Share', onTap: () {}, ...)` con commento :568-569 'Visual only for now'; `_ChromeButton` :578-600 usa `GestureDetector(behavior: opaque, onTap: onTap)` e `Semantics(button: true)`: tocco riconosciuto, nessun effetto. `share_plus` non presente in pubspec.yaml (grep → 0). Altri tre casi (history `_FilterButton`, leaderboard 'CHANGE ›' = #102, coach `_PatternActions`) fuori dai file di questo gruppo.
- Scenario: Rider batte il proprio record, apre il replay del salto e tocca l'icona di condivisione in alto a destra per mandarlo agli amici: l'InkWell reagisce ma non compare nessun foglio di condivisione e non arriva nessun messaggio d'errore. Riprova più volte prima di rinunciare.
- Fix: Scelta minima: `onTap` nullable in `_ChromeButton` (jump_replay_screen.dart:578-600) con `Semantics(enabled: false)` e opacità ridotta, e passare `onTap: null` a :570. Scelta completa (fase 3, 'Replay export' venduto dal paywall): aggiungere `share_plus`, render dell'arco+numerale via `RepaintBoundary.toImage` e `Share.shareXFiles`, con sheet nativo. Test: tap su 'Share' non lascia eccezioni e, nella variante disabilitata, `Semantics` riporta enabled=false.

#### N283 · low · `lib/ui/screens/session/jump_replay_screen.dart:1217`

**Scrub track dichiarato `slider: true` ma senza value/onIncrease/onDecrease: con VoiceOver non è regolabile e non comunica la posizione**

- Evidenza: jump_replay_screen.dart:1217-1225 `Semantics(label: 'Scrub jump replay', slider: true, child: GestureDetector(onTapDown/onHorizontalDragStart/Update ...))` — nessun `value`, `increasedValue/decreasedValue`, `onIncrease/onDecrease`; i gesti di drag non sono esposti come azioni semantiche. Il tempo corrente è in un Text separato (1075-1079).
- Scenario: Utente VoiceOver seleziona 'Scrub jump replay, regolatore' e fa swipe su/giù (gesto standard per gli slider iOS): non succede nulla e non viene annunciato alcun valore; deve trovare i bottoni Step back/forward per muoversi.
- Fix: Aggiungere `value: '${elapsedS.toStringAsFixed(2)} s di ${airtimeS}'`, `onIncrease: () => onScrub(progress + 1/30)`, `onDecrease: () => onScrub(progress - 1/30)` e `increasedValue/decreasedValue` coerenti.

#### N26 · low · `lib/ui/screens/session/session_detail_screen.dart:357`

**Orari sempre in formato 24h con ':' hardcoded (3 punti) senza rispetto del locale (en_US si aspetta 12h)**

- Evidenza: session_detail_screen.dart:356-357 `hm()` = '${t.hour.padLeft(2,'0')}:${t.minute…}', :993 `takeoffAt.hour…:…minute`; lib/data/community/weather_providers.dart:180-181 `_hourLabel` idem (usato per le barre forecast e 'BEST WINDOW 15:00–18:00' in home_screen.dart:334-337). Nessun `DateFormat.Hm/jm`.
- Scenario: Utente en_US vede '15:00–18:00' e '10:12' dove il sistema mostra '3:00 PM'; accettabile per stile mono ma non coerente con l'impostazione 24h/12h del dispositivo.
- Fix: `DateFormat.jm(locale)` (rispetta 12/24h del locale) o mantenere 24h ma documentarlo nella ui-spec; centralizzare in format.dart.

#### N181 · low · `lib/ui/screens/session/session_detail_screen.dart:562`

**Header di ogni sessione mostra 'WATCH ULTRA' hardcoded, anche per Series/SE o sessioni seed**

- Evidenza: session_detail_screen.dart:561-569 `Text('WATCH ULTRA', …)` costante nel `_Header`; `WatchPayload`/`SessionSummary` (domain/watch_payload.dart, session_summary.dart) non hanno alcun campo modello device; nessun `WKInterfaceDevice.model` nel payload watch.
- Scenario: Rider con Apple Watch Series 9 o SE apre una sessione: vede 'WATCH ULTRA' come dispositivo di registrazione.
- Fix: Aggiungere `deviceModel` a `SessionSummary` (watch: `WKInterfaceDevice.current().model`), persistere in `Sessions`, mostrarlo; finché assente mostrare 'APPLE WATCH' o '—'. Stessa famiglia di audit 103 ma file diverso.

#### N87 · low · `lib/ui/screens/session/session_detail_screen.dart:701`

**Session detail: toggle SPEED/FOIL sulla mappa mostrato anche per sessioni kite (nessuna metrica foil)**

- Evidenza: session_detail_screen.dart:689-709 `_MapPlate` rende sempre i due `_ToggleChip`; `_TrackPainter` 901-915 in modalità FOIL ricolora per `kFoilMinSpeedMs`; `_metricTiles` (406) distingue invece il sport. Correlato a #66 (Home '0:00 FOIL' per kite).
- Scenario: Kiter tocca FOIL sulla propria sessione: la traccia si colora per soglia di velocità foil, dato privo di significato per il kite.
- Fix: Passare `sport` a `_MapPlate` e nascondere il chip FOIL (forzando `_MapMode.speed`) quando `sport != Sport.wing`.

#### A107 · low · `lib/ui/screens/session/session_detail_screen.dart:1368`

**La conditions row non ha flex nè ellissi: la caption gear lunga va in overflow**

- Evidenza: session_detail_screen.dart:1368 `child: Row(` in `_ConditionsRow` con `mainAxisAlignment: spaceBetween`; Row interna :1372-1381 (4 `_ConditionCell` con `SizedBox(width: 18)` fissi) e `Text(gearText, textAlign: right, ...)` :1383-1393 senza `Flexible`, `maxLines`, `overflow`. `_gearCaption` :367-372 concatena `'${g.sizeLabel.toUpperCase()} ${g.name.toUpperCase()}'` per gear con `join('\n')`; nome gear libero dall'utente.
- Scenario: L'utente registra nel quiver un'ala con nome descrittivo lungo (es. "Armstrong HA 1125 Front Wing", size "1125") e la collega a una sessione. Aprendo la Session Detail su un telefono da 375pt (iPhone SE/13 mini) la riga condizioni mostra la striscia di overflow in debug e in release taglia la coda del nome gear, che non puo nemmeno ellissizzare nè andare a capo. Con nomi piu lunghi l'overflow cresce di ~5.4 px per carattere.
- Fix: In `_ConditionsRow` (session_detail_screen.dart:1368-1394): avvolgere la Row delle 4 celle in `Flexible` e il `Text(gearText)` in `Flexible(child: Text(..., maxLines: 3, overflow: TextOverflow.ellipsis))`; opzionale `SizedBox(width: 12)` tra i due. Test di layout a 320/375pt con nome gear 40+ caratteri: `takeException() == null`.

#### N19 · low · `lib/ui/screens/session/session_detail_screen.dart:1446`

**Convenzione EN/IT codificata nei commenti e ~392 find.text su copy letterale nei test: il pass l10n (audit #47) romperà la suite**

- Evidenza: session_detail_screen.dart:1446-1448 doc comment: 'Italian copy (T8/T9 convention: community-facing UI is Italian even though the rest of this app is English)'; feed_repository.dart:478-482 '…not translated prose (same non-localized convention as SSE/GUST 27 wind labels)'; profile_screen.dart:121-126 dichiara la riga Lingua 'not a working language switch today'. Test: `grep -rn "find.text(" test/` = 448 occorrenze in 16 file; 22 asserzioni su copy IT/EN letterale in 9 file (es. test/ui/login_sheet_test.dart:102 `expect(find.text('Accedi'), findsOneWidget)`, test/ui/feed_test.dart:581 idem). Nessun test verifica parità di chiavi tra lingue (non esistono ARB).
- Scenario: Un agente estrae le stringhe in ARB: 448 find.text con copy letterale falliscono o, peggio, restano verdi solo perché il test pompa senza delegates (default EN) mascherando le traduzioni mancanti in IT. Le convenzioni nei commenti spingono nuovi task a continuare a scrivere copy IT hardcoded per la community.
- Fix: Rimuovere/aggiornare i tre commenti-convenzione; introdurre in test/ un helper `pumpApp(locale: Locale('it'))` che monta MaterialApp con AppLocalizations.localizationsDelegates; sostituire i find.text letterali con `find.text(l10n.accedi)` o con Key; aggiungere test/l10n/arb_parity_test.dart (stesse chiavi in app_en/app_it, placeholder identici) e far fallire la build se `untranslated-messages-file` non è vuoto.

#### N89 · low · `lib/ui/screens/session/session_detail_screen.dart:1497`

**Session detail: `_publish` senza catch, un'eccezione di `publishSession` diventa errore async non gestito senza feedback**

- Evidenza: session_detail_screen.dart:1496-1515 `try { … await sync.publishSession(...) } finally { … }` senza `catch`; sync_service.dart:107-134 esegue una transazione Drift + enqueue outbox che può lanciare (DB bloccato/corrotto).
- Scenario: Errore DB durante la transazione: il bottone torna 'Pubblica sessione' come se nulla fosse, nessun SnackBar, eccezione in console.
- Fix: Aggiungere `catch (_)` → SnackBar 'Pubblicazione non riuscita. Riprova.' (stesso idioma di spot_screen `_toast`).

#### N3 · low · `lib/ui/screens/session/session_detail_screen.dart:1506`

**Il flusso UI 'Pubblica sessione' (selettore visibilità → SyncService.publishSession → stato In coda/Pubblicata) non ha alcun widget test**

- Evidenza: session_detail_screen.dart:1444 `_kVisibilityLabels`, :1506-1512 `ref.read(syncServiceProvider)` + `sync.publishSession(...)`, :1538 CTA 'Pubblica sessione', :1560 label 'In coda…'/'Pubblicata'. `grep publishSession|syncServiceProvider test/ui/` → nessun risultato; test/ui/session_detail_test.dart copre solo hero/PB/track/gear. `syncServiceProvider` è overridabile (supabase_providers.dart:64-73) e `FakeSyncApi` esiste già in test/data/sync_service_test.dart:18.
- Scenario: Bug UI come il selettore che sparisce al primo tap e il default 'Privata' (audit #23) o la visibilità non più modificabile (#20/#22) restano invisibili ai test; una regressione nel wiring provider→service non viene rilevata.
- Fix: Nuovo test/ui/session_publish_test.dart: override `syncServiceProvider` con `SyncService(db, api: FakeSyncApi, currentUserId: () => 'me', autoDrain: false)` + `_signedInOverrides`; scenari: scelta 'Pubblica' → tap CTA → outbox ha 1 entry e riga `queued` → `drainOnce()` → UI mostra 'Pubblicata'; signed-out → apre LoginSheet; visibilità modificabile dopo publish via updateMeta.

#### N183 · low · `lib/ui/screens/spot/spot_screen.dart:336`

**'NOW · 22 KT' su Spot/Home è l'ora di previsione Open-Meteo, presentata come vento live/osservato**

- Evidenza: spot_screen.dart:336 `MonoLabel('Now', …)` sopra `w.speedKt`; home_screen.dart:356-403 hero 'Home spot' con numerale e 'GUST … · SSE'. weather_providers.dart:131-147: `nowHour` = ultima entry oraria del forecast `<= nowLocal` (o la prima futura), `WindNow(speedKt: nowHour.windKn.round(), …)`. step3_home_spot.dart:112 promette 'live wind'. Nessuna stazione/osservazione reale.
- Scenario: Rider al parcheggio confronta '22 KT NOW' con il vento reale di 8 kt: il numero è il modello di previsione dell'ora corrente, non una misura; l'etichetta NOW lo fa passare per dato live.
- Fix: Etichetta 'PREVISTO ORA'/'FORECAST NOW' + micro-copy 'Open-Meteo' sotto il numerale; cambiare la copy onboarding in 'previsioni' invece di 'live wind'.

#### N22 · low · `lib/ui/screens/spot/spot_screen.dart:573`

**Plurali concatenati senza singolare ('1 MEMBRI', '1 SESSIONS', '1 comments', '1 ITEMS', '1 JUMPS') in 6 schermate; nessun l10n/ICU**

- Evidenza: spot_screen.dart:573 `'$memberCount MEMBRI'` (nessun singolare); history_screen.dart:454 `'$totalSessions SESSIONS · ${totalHours.round()} H ON WATER'`; post_detail_screen.dart:243 `'${comments.length} comments'`; gear_screen.dart:269 `'$itemCount ITEMS · … H TRACKED'`; leaderboard_screen.dart:447 `'${entry.sport.name.toUpperCase()} · ${entry.jumpsCount} JUMPS'`; coach_screen.dart:157 `'$insightCount NEW INSIGHTS FROM $sessionCount SESSIONS'`. Solo home_screen.dart:737, session_detail_screen.dart:686/1150 e gear_screen.dart:926-927 gestiscono il singolare con ternario `== 1 ? '' : 'S'` — pattern non estendibile all'italiano (salto/salti, membro/membri).
- Scenario: Gruppo spot con un solo iscritto → '1 MEMBRI'; post con un commento → '1 comments'; History con una sola sessione nel mese → '1 SESSIONS · 2 H ON WATER'; quiver con un solo item → '1 ITEMS'.
- Fix: Chiavi ARB con ICU plural (`"members": "{n, plural, =1{1 MEMBRO} other{{n} MEMBRI}}"`, con placeholder int) per tutti i 9 punti elencati; rimuovere i ternari 'S' manuali.

#### N281 · low · `lib/ui/shell/app_shell.dart:101`

**`Semantics(label:)` senza `excludeSemantics`: VoiceOver annuncia label + testo figlio concatenati ('Home HOME', 'SPEED SPEED', 'Step back ◂◂', 'Units Units METRES · KNOTS ›')**

- Evidenza: Flutter concatena le label dei nodi compatibili (`SemanticsConfiguration.absorb` → `_concatAttributedString`, flutter/packages/flutter/lib/src/semantics/semantics.dart:6757). Grep lib/ di `excludeSemantics|ExcludeSemantics|MergeSemantics`: 0. Casi: app_shell.dart:101-127 (label 'Home' + Text 'HOME'); home_screen.dart:628-647 `_TapLink` label == text (doppio 'FULL FORECAST ›'); session_detail_screen.dart:761-779 `_ToggleChip`; spot_screen.dart:615-629 ('JOIN' ×2), :660-671 ('All sessions' + 'ALL ›'); jump_replay_screen.dart:1165-1179 ('Step back' + '◂◂'), :1101-1114 ('Play' + '▶ 0.25× SLOW'); post_detail_screen.dart:892-908 ('Send comment' + '↑'); coach_chat_screen.dart:511-528; profile_screen.dart:881-883 `_SettingsRow` (label già composta + tutti i Text della riga); feed_screen.dart:310-312 (`_FeedCard` label + ogni testo della card).
- Scenario: Utente VoiceOver sulla tab bar sente 'Home HOME, selezionato, pulsante'; nel replay 'Step back, black left-pointing pointer black left-pointing pointer, pulsante'; nelle impostazioni ogni riga viene letta due volte — esperienza verbosa e confusa.
- Fix: Dove la label riassume già il contenuto usare `Semantics(excludeSemantics: true, ...)` (tab bar, TapLink, ToggleChip, transport buttons, send); dove il contenuto figlio è informativo (card, righe) togliere la label ridondante e usare `MergeSemantics` + `ExcludeSemantics` sui soli glifi decorativi.

#### N280 · low · `lib/ui/shell/app_shell.dart:125`

**Testo 7.5–8.5px in ~24 punti (esclusa tab bar, 8px da spec) contro 'never below 9px' della ui-spec; TextPainter ignorano textScaler**

- Evidenza: ui-spec.md:83 'Never below 9px, never below 4.5:1'. Occorrenze: app_shell.dart:125 tab label 8px; forecast_bars.dart:75 ore 8px; history_screen.dart:729 asse 7.5px, :821 e :891 8px; feed_screen.dart:444, :658, :717 8px; post_detail_screen.dart:811 'AUTHOR' 7.5px; session_detail_screen.dart:783 8.5px, :956 scala mappa 8.5px, :1429 8px; home_screen.dart:924 8.5px; jump_replay_screen.dart:1017 label chart 8px; leaderboard_screen.dart:351 8px; gear_screen.dart:482 8.5px, :678 8px; profile_screen.dart:767 8.5px; coach_screen.dart:191, :320 8.5px, :555 7.5px; coach_chat_screen.dart:384 8px. Le label dentro TextPainter (history :729, coach :555, jump_replay :1017, session_detail :956) non seguono nemmeno `MediaQuery.boldText`/textScaler.
- Scenario: Utente over-40 senza occhiali sulla spiaggia: '15:10 / 17:31', 'AUTHOR', '2 M' sull'asse e le etichette delle tab a 8px sono illeggibili; le label disegnate via TextPainter restano piccole anche con Dynamic Type al massimo.
- Fix: Alzare al floor di 9px (KiteText.label) tutte le occorrenze e, per i TextPainter, moltiplicare la fontSize per `MediaQuery.textScalerOf(context).scale(1)` passato al painter; aggiungere un lint/test che cerchi `fontSize: [0-8]` in lib/ui.

#### N16 · low · `lib/ui/shell/router.dart:127`

**Route pushate reali (router.dart:127-168), redirect onboarding→home (:73) e deep link malformato senza test tramite routerProvider**

- Evidenza: router.dart:127-168 definisce 8 route fuori dallo shell; router_test.dart:135-149 costruisce un GoRouter isolato con solo /history e /session/:id; feed_test.dart:301-320, coach_test.dart:23-37, profile_paywall_test.dart:165-178 idem con mini-router locali. Nessun test naviga `/onboarding` con `onboarding_done=true` (router.dart:73) né un deep link malformato (nessun `errorBuilder`, :66-170).
- Scenario: Un typo in un path del router reale (es. `/session/:id/replay/:jumpIndex` → `:index`) o la rimozione del `redirect` passa la suite verde; l'apertura di `/session/x/replay/abc` crasha (audit #108) senza test.
- Fix: Estendere router_test.dart usando `routerProvider` reale: `router.go(KiteRoutes.jumpReplay('dev-seed-wing-pb', 0))` → JumpReplayScreen; `router.go('/spot/<uuid>')`, `/post/x`, `/paywall` (fullscreenDialog), `/coach/chat`; `go('/onboarding')` con onboardingDone → Home; `go('/session/x/replay/abc')` → error screen con CTA Home (dopo aver aggiunto errorBuilder).

#### A108 · low · `lib/ui/shell/router.dart:136`

**Route /session/:id/replay/:jumpIndex: int.parse non protetto; l'error screen di default non riporta alla home**

- Evidenza: lib/ui/shell/router.dart:136 `jumpIndex: int.parse(state.pathParameters['jumpIndex']!),` invariato; nessun `errorBuilder`/`onException` nel router (grep → solo `redirect` :68 e `initialLocation: KiteRoutes.home` :67); nessuna GoRoute con path '/' (route table :77-168). `KiteRoutes` :39-62 non definisce '/'. test/ui/router_test.dart non copre il replay con parametro non numerico (grep 'replay|jumpIndex|FormatException' → 0).
- Scenario: Oggi latente. Diventa raggiungibile appena si abilitano universal link/`flutter_deeplinking_enabled` (previsti dalla condivisione post/sessioni della fase community): un URL con jumpIndex corrotto o troncato apre uno schermo d'errore Flutter invece di una pagina gestita. Già oggi, un qualunque path non mappato porta all'error screen di go_router il cui unico pulsante ('Home') naviga su `/`, rotta inesistente: l'utente resta bloccato sulla schermata d'errore.
- Fix: router.dart:136 → `jumpIndex: int.tryParse(state.pathParameters['jumpIndex'] ?? '') ?? -1` (JumpReplayScreen già gestisce indice fuori range). Aggiungere al `GoRouter` (:66) `errorBuilder: (ctx, state) => KiteErrorScreen(onHome: () => ctx.go(KiteRoutes.home))` oppure una `GoRoute(path: '/', redirect: (_, __) => KiteRoutes.home)`. Test router_test.dart: `go('/session/x/replay/abc')` non lancia e mostra 'Jump not found.'; `go('/nope')` → tap 'Home' porta a /home.

### Backend Supabase e tooling

#### N93 · critical · `supabase/migrations/20260804113544_core.sql:4`

**Nessuna cancellazione account (App Store 5.1.1(v)): nessuna RPC/Edge Function di delete, nessuna revoca token Apple, storage objects orfani**

- Evidenza: Lo schema ha solo la catena FK `profiles.id references auth.users(id) on delete cascade` (core.sql:4) ma nulla la innesca: `supabase/functions/` contiene solo `weather`; grep su lib/ per `deleteUser|rpc('delete` = 0 risultati; `lib/data/remote/auth_repository.dart:164` espone solo `signOut()`. I bucket `avatars`/`tracks` (core.sql:138-146) hanno path `<uid>/...` ma nessun trigger/funzione rimuove `storage.objects` alla cancellazione del profilo (storage.objects non cascata da auth.users). `docs/notes/fase1b-vincoli-da-review.md:44` cita 5.1.1 solo per il signOut.
- Scenario: Utente crea account con Sign in with Apple, pubblica sessioni e avatar, poi vuole eliminare l'account: nessuna via in app (né server). In review Apple (Guideline 5.1.1(v), obbligatoria da giugno 2022 per app con creazione account) → rifiuto certo. Anche cancellando l'utente da Studio, `tracks/<uid>/*.json.gz` e `avatars/<uid>/avatar.jpg` restano a consumare il GB free.
- Fix: Edge Function `delete-account` (verify_jwt ON, ricava uid dal JWT): 1) revoca token Apple via `https://appleid.apple.com/auth/revoke` (client_secret JWT firmato con la key .p8 nei secret, requisito Apple per SIWA); 2) `storage.remove` di tutti gli oggetti sotto `tracks/<uid>/` e `avatars/<uid>/` con service_role; 3) `auth.admin.deleteUser(uid)` che cascata su profiles/sessions/etc (prima applicare il fix #82 su spot_groups.created_by). Client: voce 'Elimina account' nel Profile con conferma, poi signOut + wipe del DB locale.

#### N130 · high · `supabase/config.toml:322`

**Provider Apple da abilitare sul dashboard Supabase live (prerequisito documentato, non eseguito): Sign in with Apple non funzionante finché non attivato — config.toml è solo locale e non incide sul live**

- Evidenza: supabase/config.toml:322-324 `[auth.external.apple] enabled = false`, `client_id = ""`. docs/notes/fase1b-vincoli-da-review.md:55 elenca 'Dashboard Supabase → Authentication → Providers → Apple → ON, con com.enzocorsiero.kite tra gli Authorized Client IDs' tra i 'Prerequisiti utente per il field test' (non spuntato). Il client usa `signInWithIdToken(provider: OAuthProvider.apple, ...)` (auth_repository.dart:157-161). Stato del dashboard live non verificabile dal repo.
- Scenario: Utente/reviewer tocca 'Sign in with Apple' → Apple restituisce il token → GoTrue risponde errore provider disabilitato → sheet mostra 'Accesso non riuscito.' (login_sheet.dart:30) → community, follow, publish inutilizzabili → rifiuto 2.1 (feature non funzionante). Un `supabase config push` con questo file disabiliterebbe il provider anche se attivato a mano.
- Fix: Abilitare Apple nel dashboard live con Authorized Client ID `com.enzocorsiero.kite` (e `com.enzocorsiero.kite.watchkitapp` se servirà); allineare config.toml (`enabled = true`, `client_id = "com.enzocorsiero.kite"`); test e2e del login prima della submission.

#### N40 · high · `supabase/functions/weather/index.ts:1`

**Edge Function `coach` (proxy DeepSeek) e tabella `coach_insights` assenti: Fase 3 Coach senza backend, quota e cache (spec §4 r.91, §5 r.113, §7 r.122-126)**

- Evidenza: `ls supabase/functions` → solo `weather`; nessuna migration crea `coach_insights` (spec §5) né tabelle di quota; grep -ri 'deepseek|coach' su supabase/ → 0 risultati. La spec §4.3/§7 richiede Edge Function `coach` con prompt strutturato, id pseudonimo, cache per sessione e max N richieste/giorno.
- Scenario: Fase 3: nessun backend a cui collegare Coach/chat; senza rate limit e cache un abuso del client brucia il budget DeepSeek; senza pseudonimizzazione server-side il vincolo privacy (server in Cina) non è garantito.
- Fix: Creare supabase/functions/coach (verify_jwt ON): input {sessionId|periodo, aggregati metriche, meteo, livello}, check entitlement + quota giornaliera in `coach_quota(user_id, day, count)`, cache in `coach_insights(user_id, scope_key, payload, created_at)`, chiamata DeepSeek con hash(user_id) come id e mai PII/geo precisa; test Deno del prompt builder.

#### A25 · high · `supabase/migrations/20260804113544_core.sql:127`

**session_metrics senza alcun CHECK: leaderboard manipolabile e NaN che azzera la classifica per tutti**

- Evidenza: Fix SQL presente nel working tree (file untracked): supabase/migrations/20260828090000_integrity_hardening.sql:24-76 aggiunge 8 CHECK NOT VALID su session_metrics (range + <> 'NaN'). NON applicata al DB live: `tool/db.sh psql` su supabase_migrations.schema_migrations restituisce ultima versione 20260804172633 (realtime) e pg_constraint su session_metrics mostra solo session_metrics_pkey/session_metrics_session_id_fkey. Lato client nulla è cambiato: lib/data/community/leaderboard_providers.dart:207 `valueM: (row['value'] as num).toDouble()` e :186 idem per get_my_rank, senza guardia isFinite; leaderboard_screen.dart:98 degrada ancora a pagina vuota su errore. Nessuno smoke test in tool/sql/ per la nuova migration (6 file, fino a smoke_spot_groups.sql).
- Scenario: Un utente autenticato pubblica una sessione qualsiasi con visibility='public', poi manda a mano `POST /rest/v1/session_metrics {"session_id":"<la sua>","metrics":{},"max_jump_m":"NaN"}`: `metrics_own_write` passa (la sessione e' sua). Al refresh orario del cron ('17 * * * *') quella riga entra in `leaderboard_mv` con value NaN e rank 1 su ogni periodo, incluso 'all'. Da quel momento `get_leaderboard` restituisce come prima riga un value che PostgREST serializza come stringa "NaN": il cast in `_parseEntry` esplode e la schermata Classifica mostra 0 righe per quella combinazione periodo/sport/metrica/spot a TUTTI gli utenti, permanentemente. Variante piu' banale e senza rottura: `"max_jump_m":999` mette l'utente al primo posto per sempre, senza alcun modo di rimuoverlo se non a mano sul DB.
- Fix: 1) `tool/db.sh push` (usa --db-url da .env, non serve `supabase link`), poi verificare i dati e `alter table public.session_metrics validate constraint session_metrics_*`. 2) Rendere difensivo il parsing in leaderboard_providers.dart:186 e :207: `final num? v = row['value'] as num?; if (v == null || !v.toDouble().isFinite) return null` e scartare la riga invece di far esplodere l'intero provider. 3) Aggiungere tool/sql/smoke_integrity_hardening.sql (insert NaN/999 su session_metrics deve fallire con 23514).

#### A27 · high · `supabase/migrations/20260804114313_social.sql:34`

**spot_groups senza unique(spot_id): un secondo gruppo rompe per sempre la sezione gruppo dello spot**

- Evidenza: Invariato. social.sql:34 `unique (spot_id, name)` (non su spot_id); social.sql:108 `groups_create ... for insert to authenticated with check (created_by = auth.uid())` ancora presente (confermato live: pg_policy elenca groups_create {authenticated}); 20260804160613_spot_groups_rpc.sql:35 `select id ... where spot_id = p_spot_id limit 1` senza order by e :45-47 insert non idempotente. La migration di hardening non tocca spot_groups. Client: spot_repository.dart:235 `.maybeSingle()`, :305-314 `catch (_) { return null; }`; spot_screen.dart:544-546 `group?.memberCount ?? 0` / `isMember ?? false`, :573 '$memberCount MEMBRI', :588-590 bottone join sempre attivo.
- Scenario: Un autenticato manda `POST /rest/v1/spot_groups {"spot_id":"<spot popolare>","name":"Gruppo B","created_by":"<il suo uid>"}` — `groups_create` lo accetta. Da quel momento `fetchGroupBySpot` per quello spot riceve 2 righe, `.maybeSingle()` lancia il 406 sintetico, `spotGroupProvider` lo converte in `null` e la card gruppo di quello spot mostra "0 MEMBRI / Unisciti" a ogni utente, per sempre: nessuno vede piu' il conteggio reale ne' esce mai dallo stato "non sei membro", e i tap su Unisciti aggiungono righe in `group_members` su un gruppo scelto in modo non deterministico. Nessun errore visibile, nessun modo di ripararlo dal client.
- Fix: Nuova migration: dedup righe spot_groups per spot_id (tenere la più vecchia, spostare group_members sull'id superstite), `alter table public.spot_groups add constraint spot_groups_spot_uniq unique (spot_id)`, `drop policy groups_create on public.spot_groups`, riscrivere join_spot_group con `insert ... on conflict (spot_id) do nothing returning id` + fallback select + insert member `on conflict do nothing` (chiude anche la race del primo join in docs/notes/fase1b-vincoli-da-review.md:47). Client: in spot_repository.dart:305-314 distinguere errore da 'nessun gruppo' (AsyncError -> nascondere la card invece di mostrare 0 MEMBRI).

#### A26 · high · `supabase/migrations/20260804114313_social.sql:74`

**Il blocco non tocca le follow: chi viene bloccato continua a leggere le sessioni 'followers'**

- Evidenza: Fix SQL completo nel working tree: 20260828090000_integrity_hardening.sql:85-102 trigger security definer `blocked_users_sever_follows` che cancella le follow in entrambe le direzioni; :112-121 nuova `follows_own` con `not public.is_blocked_by(followee_id)` e not exists su blocked_users; :125-134 nuova `sessions_followers_select` con `and not public.is_blocked_by(user_id)`. NON applicato: sul DB live `select tgname from pg_trigger where tgname='blocked_users_sever_follows'` restituisce 0 righe e schema_migrations si ferma a 20260804172633. Il punto 4 del fix (followee che rimuove un proprio follower) non è stato fatto: social.sql:90 `follows_del ... using (follower_id = auth.uid())` invariato. Client: profile_repository.dart:210-217 `follow()` gestisce solo 23505, mini_profile_sheet.dart:108-111 mostra 'Aggiornamento non riuscito. Riprova.' su ogni altro errore.
- Scenario: Alice pubblica con visibility='followers'. Bob la segue, la molesta, Alice lo blocca dal mini-profilo: viene inserita solo la riga in `blocked_users`, la riga `follows (bob -> alice)` resta. Bob continua a vedere nel feed ogni nuova sessione followers-only di Alice (spot, orario, metriche), e Alice non puo' rimuoverlo perche' `follows_del` ammette la delete solo a `follower_id = auth.uid()`. Variante speculare, altrettanto reale: Bob non segue Alice, viene bloccato, poi fa `POST /rest/v1/follows {follower_id: bob, followee_id: alice}` — `follows_own` non guarda `blocked_users` — e ottiene accesso ai contenuti followers-only proprio dopo il blocco.
- Fix: 1) `tool/db.sh push`. 2) Opzionale ma consigliato: nuova migration `drop policy follows_del; create policy follows_del on public.follows for delete to authenticated using (follower_id = auth.uid() or followee_id = auth.uid())` + azione UI 'Rimuovi follower'. 3) Dopo il push, un utente bloccato che preme Follow riceve 42501 dalla nuova policy: in profile_repository.dart:210-217 mappare 42501 su un'eccezione dedicata e in mini_profile_sheet.dart:108-111 mostrare 'Non disponibile' invece di invitare a riprovare. 4) Smoke test: block -> follow sparisce; insert follows verso chi ti ha bloccato -> 42501.

#### N111 · high · `supabase/migrations/20260828090000_integrity_hardening.sql:1`

**Migration integrity_hardening mai pushata al DB live: audit 25/26 restano aperti in produzione, nessun passo di push/bonifica/VALIDATE documentato**

- Evidenza: Il file esiste solo nel working tree (git status: `?? supabase/migrations/20260828090000_integrity_hardening.sql`), il BRIEF dichiara la migration «scritta ma MAI applicata». Contiene i CHECK su session_metrics (righe 24-76), il trigger blocked_users_sever_follows (99-102) e le policy follows_own/sessions_followers_select (112-134) che chiudono i difetti 25 e 26. Nessun workflow CI la applica (.github ha solo il keep-alive, audit 85). Inoltre i CHECK sono `not valid` (righe 11-13): eventuali righe NaN già presenti restano e continuano a schiacciare leaderboard_mv finché non si esegue una bonifica + VALIDATE CONSTRAINT, passo non incluso nella migration.
- Scenario: Un client con anon key inserisce oggi in session_metrics max_jump_m = NaN o 999: accettato, la matview leaderboard_mv ordina NaN come massimo e la classifica di tutti è falsata. Un utente bloccato che già seguiva il blocker continua a leggere le sue sessioni 'followers'. Lo stato 'done' nell'audit è quindi solo su carta.
- Fix: `supabase db push` (dopo `supabase migration list` per confermare che le 8 precedenti coincidano), poi una migration successiva o uno script di bonifica che elimini/azzeri le righe fuori range e promuova i CHECK con `alter table ... validate constraint`. Aggiornare l'audit: 25/26 done solo a push avvenuto.

#### A78 · medium · `supabase/functions/weather/index.ts:27`

**Edge function meteo senza rate limit né TTL sulla cache: coordinate arbitrarie bruciano la quota Open-Meteo**

- Evidenza: supabase/functions/weather/index.ts:27 `validateCoords` (lib.ts:48-67) controlla solo presenza/numericità/range planetario; nessun lookup su `spots`, nessun contatore per uid/IP; :32 `cacheKey` su griglia 0.05°; :95-100 upsert senza alcuna pulizia. supabase/migrations/20260804124329_weather_cache.sql:5-9 crea solo `cache_key/payload/fetched_at` senza indice su `fetched_at` né pg_cron; `grep -n -i 'weather\|cron' supabase/migrations/20260828090000_integrity_hardening.sql` → nessuna riga (la nuova migration non committata non tocca weather_cache). supabase/config.toml: nessuna sezione `[functions.weather]` → verify_jwt default ON con anon key legacy JWT (prefisso `eyJ` in .env.app), che è nel binario per design (lib/data/remote/supabase_env.dart:1-4).
- Scenario: Chi estrae la anon key dal binario cicla `GET /functions/v1/weather?lat=<random>&lon=<random>` con `Authorization: Bearer <anon>`. Ogni coppia cade in una cella diversa della griglia 0.05° (~26M celle), quindi la cache non assorbe nulla e ogni richiesta è una fetch verso Open-Meteo. Esaurita la quota giornaliera, `upstream.ok` è false e index.ts:76 risponde 502 a tutti: Home e Spot mostrano «Meteo non disponibile» per il resto della giornata (e, per via del provider mai invalidato, fino al riavvio dell'app). In parallelo `weather_cache` accumula decine di MB/giorno di righe che nessuno cancella.
- Fix: 1) Nuova migration: `create index weather_cache_fetched_at_idx on public.weather_cache(fetched_at)` + `select cron.schedule('weather_cache_gc', '17 * * * *', $$delete from public.weather_cache where fetched_at < now() - interval '6 hours'$$)` (abilitare `pg_cron` se assente). 2) index.ts: accettare `spot_id` (uuid) invece di lat/lon liberi — il client ha già `SpotRepository.coordinatesFor` (spot_repository.dart:111-118) ma la function può leggere lat/lon da `spots` con il client service_role e rispondere 400 se lo spot non esiste; aggiornare `SupabaseWeatherApi.fetchHourly` (weather_providers.dart:34-39) a passare `spot_id`. 3) Opzionale: tabella `weather_rate` (uid/ip, window_start, count) con limite ~60/h per chiave. Aggiornare lib_test.ts e i test Dart.

#### A80 · medium · `supabase/functions/weather/index.ts:72`

**Nessun timeout sulla fetch verso Open-Meteo né sull'invoke lato client**

- Evidenza: supabase/functions/weather/index.ts:72 `upstream = await fetch(forecastUrl.toString())` senza `signal`. Client lib/data/community/weather_providers.dart:35-39 `_client.functions.invoke('weather', method: HttpMethod.get, queryParameters: ...)` senza `.timeout(...)`; `grep -rn timeout lib/` → nessun risultato. `functions_client-2.6.4/lib/src/functions_client.dart:90-98` conferma che `invoke` non espone alcun parametro di timeout. Consumatori leggono `valueOrNull` (home_screen.dart:76, spot_screen.dart:153) → loading indistinguibile da assenza dato.
- Scenario: Blocco di rete verso Open-Meteo (connessione TCP aperta, nessun byte): la richiesta dell'utente resta pendente, Home e Spot mostrano «Meteo non disponibile» indistinguibile dal caricamento, e la situazione non si sblocca nemmeno quando l'upstream torna, perché il Future del provider resta appeso per tutta la vita del processo. Lato server ogni richiesta in questo stato tiene occupato un worker della Edge Function.
- Fix: Server: `await fetch(forecastUrl.toString(), { signal: AbortSignal.timeout(5000) })` — il `catch` a index.ts:73 gestisce già l'AbortError. Client: in `fetchHourly` (weather_providers.dart:35) `await _client.functions.invoke(...).timeout(const Duration(seconds: 10))`; il `TimeoutException` arriva al provider e, con il fix di audit 10, diventa uno stato di errore ritentabile.

#### A79 · medium · `supabase/functions/weather/index.ts:76`

**Su errore upstream la function scarta il payload in cache che ha già in mano e risponde 502**

- Evidenza: supabase/functions/weather/index.ts:44-48 legge `cached`; :58-60 lo serve solo se `isFresh`; i tre rami di fallimento :73-74 (fetch lancia), :76-77 (`!upstream.ok`), :83-84 (json non parsabile) e il quarto :90-92 (mapping fallito) rispondono `502 {error:'upstream'}` senza mai riconsiderare `cached`. Nessuna modifica nel working tree (supabase/functions/weather/ contiene solo index.ts, lib.ts, lib_test.ts invariati).
- Scenario: Open-Meteo ha un blip di due minuti o rate-limita l'IP di uscita degli Edge Runtime. Un utente che 31 minuti prima aveva caricato il forecast dello Stagnone riapre l'app: invece del forecast di mezz'ora fa — perfettamente utilizzabile per una previsione oraria — riceve un 502 e vede «Meteo non disponibile», e non lo rivede più finché non riavvia l'app.
- Fix: In index.ts estrarre `const serveStale = () => cached && isFresh(cached.fetched_at, new Date(), STALE_TTL_MS) ? jsonResponse({ ...(cached.payload as NormalizedPayload), cached: true, stale: true }, 200) : jsonResponse({ error: 'upstream' }, 502);` e usarla nei quattro rami; aggiungere in lib.ts `STALE_TTL_MS = 6h` e un terzo parametro `ttlMs` a `isFresh` (test in lib_test.ts). Client: `SupabaseWeatherApi.fetchHourly` legge `stale`/`fetchedAt` e `WeatherSnapshot` espone `fetchedAt` per una caption 'dato di N min fa' in Home/Spot.

#### A81 · medium · `supabase/functions/weather/lib.ts:109`

**mapOpenMeteoResponse non valida i valori: un null upstream produce un payload che fa crashare il parsing client e resta in cache 30 minuti**

- Evidenza: supabase/functions/weather/lib.ts:105-117 `mapOpenMeteoResponse` destruttura `data.hourly` e mappa `time.map((t, i) => ({ windKn: wind_speed_10m[i], gustKn: wind_gusts_10m[i], dirDeg: wind_direction_10m[i] }))` senza `Array.isArray`, senza confronto di lunghezza, senza `Number.isFinite`; index.ts:88-93 il try/catch non intercetta un `null` assegnato a un campo `number`; :95-100 il payload viene upsertato in cache e :58-60 riservito per 30 min (`CACHE_TTL_MS`, lib.ts:18). lib_test.ts:91-135 copre solo payload ben formati. Client cast rigido weather_providers.dart:125-127.
- Scenario: Open-Meteo risponde 200 con `wind_gusts_10m: [19.8, null, 20.1, ...]`. La function considera valida la risposta, normalizza `gustKn: null` e lo mette in cache. Ogni utente che apre quello spot nei 30 minuti successivi riceve il payload avvelenato dalla cache server, il client lancia `type 'Null' is not a subtype of type 'num'` e vede «Meteo non disponibile» per l'intero spot; riaprire la schermata non serve (cache server) e, per il finding sul provider mai invalidato, nemmeno tornare indietro e rientrare.
- Fix: In `mapOpenMeteoResponse`: `const series = [time, wind_speed_10m, wind_gusts_10m, wind_direction_10m]; if (!series.every(Array.isArray) || series.some(s => s.length !== time.length)) throw new Error('malformed hourly');` poi costruire `hourly` con un ciclo che salta gli indici dove `![w, g, d].every(Number.isFinite) || typeof t !== 'string'`; se `hourly.length === 0` con `time.length > 0` lanciare (→ 502 da index.ts:90-92, niente cache avvelenata). Aggiungere in lib_test.ts i casi 'null in una serie → riga saltata' e 'serie più corta → throw'. Lato client vedi audit 38.

#### N96 · medium · `supabase/migrations/20260804113544_core.sql:44`

**`sessions` senza CHECK su `started_at` (futuro) e senza limite superiore su `duration_s`: una sessione datata 2099 resta in cima al feed e in classifica settimanale per sempre**

- Evidenza: core.sql:44-45: `started_at timestamptz not null`, `duration_s integer not null check (duration_s >= 0)`; `sessions_insert_own` (20260804121955_core_hardening.sql:16-17) verifica solo `user_id = auth.uid()`. Il feed ordina `order('started_at', ascending: false)` (lib/data/community/feed_repository.dart:196-197) e `leaderboard_mv` filtra `started_at >= date_trunc('week', now())` (20260804115519_leaderboard.sql:40,45) senza bound superiore. La migration integrity_hardening (non applicata) copre solo `session_metrics`, non `sessions`.
- Scenario: Un utente con orologio sbagliato (o malevolo via REST con la anon key + JWT proprio) pubblica una sessione `started_at = 2099-01-01`, `duration_s = 99999999`: appare per sempre come primo post del feed di tutti, con 'riding time' assurdo, e i suoi valori restano nella classifica 'week'/'month' a tempo indefinito.
- Fix: Nuova migration: `alter table public.sessions add constraint sessions_started_at_plausible check (started_at between '2020-01-01' and now() + interval '1 day') not valid; add constraint sessions_duration_plausible check (duration_s <= 86400) not valid; add constraint sessions_published_at_plausible check (published_at <= now() + interval '1 day') not valid;` e in `leaderboard_mv` aggiungere `and s.started_at <= now()` nel CTE base. Client: in `_publish` rifiutare/clampare started_at futuri prima dell'upsert.

#### N1 · medium · `supabase/migrations/20260804113544_core.sql:102`

**Nessun test automatico su RLS/policy/RPC SQL (pgTAP) e nessuna verifica che le migration si applichino da zero**

- Evidenza: RLS deny-by-default è vincolo del brief; policy definite in core.sql:102-110+, social.sql:83-113, social_hardening.sql, spot_groups_rpc.sql:25-50, integrity_hardening.sql:1 (mai applicata). Non esiste supabase/tests/ (ls vuoto), nessun file *.sql di test, nessun `supabase test db` documentato in docs/notes/dev-setup.md:22-40 (solo `tool/db.sh push` diretto sul remoto).
- Scenario: Una nuova migration allarga per errore una policy (es. `using (true)` su sessions) o rompe l'ordine delle dipendenze: `tool/db.sh push` la applica direttamente sul progetto LIVE senza alcun controllo; leak di sessioni private o migration parzialmente applicata.
- Fix: Aggiungere supabase/tests/database/*.sql in pgTAP: per ogni tabella `set role anon`/`authenticated` + `set request.jwt.claims` e assert `results_eq` su select/insert (sessioni private invisibili, blocked→follow recisa, update_session_meta LWW, join_spot_group crea 1 gruppo). Job CI: `supabase db start && supabase db reset && supabase test db`. Regola: `tool/db.sh push` solo dopo CI verde.

#### N239 · medium · `supabase/migrations/20260804113544_core.sql:109`

**`profiles` leggibile da anon senza restrizione di colonne: home_spot_id, level e sports di ogni utente esportabili in massa con la sola anon key**

- Evidenza: core.sql:109 `create policy profiles_select on public.profiles for select to authenticated, anon using (true)` senza restrizione di colonne. Il client seleziona esplicitamente `home_spot_id,level,sports` (profile_repository.dart:143). La riga profilo viene creata per ogni signup (`handle_new_user`, core.sql:78-85) e `home_spot_id` viene riempito automaticamente al primo login (profile_repository.dart:455-457, 641-649), anche per chi pubblica solo sessioni private. config.toml:18 `max_rows = 1000` → paginazione REST sufficiente a esportare tutti i profili. Nessuna impostazione di visibilità del profilo.
- Scenario: Chiunque estragga la anon key dal binario esegue `GET /rest/v1/profiles?select=id,username,display_name,avatar_url,home_spot_id` e ottiene, per ogni utente registrato, lo spot 'di casa' con le sue coordinate (spots leggibile da anon, core.sql:113) senza che l'utente abbia mai scelto di rendere pubblico nulla.
- Fix: Nuova migration: `revoke select (home_spot_id, level, sports) on public.profiles from anon, authenticated` e vista `public_profiles(id, username, display_name, avatar_url)` per feed/leaderboard/mini-profile; il proprio profilo completo tramite RPC security definer `get_my_profile()` (auth.uid()). Aggiornare `_kProfileSelect` e `miniProfileProvider`. In alternativa, impostazione 'Mostra home spot sul profilo' (default off) con colonna `home_spot_public`.

#### N98 · medium · `supabase/migrations/20260804113544_core.sql:138`

**Bucket `avatars` (pubblico) e `tracks` senza `file_size_limit` né `allowed_mime_types`: upload di file arbitrari serviti dal dominio del progetto e quota 1GB esauribile da un solo client**

- Evidenza: core.sql:138 `insert into storage.buckets (id, name, public) values ('avatars','avatars',true), ('tracks','tracks',false)` senza `file_size_limit`/`allowed_mime_types`; `avatars_write_own` (core.sql:140-141) e `tracks_own` (144-146) vincolano solo la cartella `(storage.foldername(name))[1] = uid`, non nome file, mime o dimensione. `supabase/config.toml:118` `file_size_limit = "50MiB"` vale solo per lo stack locale. La compressione ≤200KB (lib/data/community/profile_repository.dart:271-273) è solo client-side. Nessuna policy DELETE su `avatars`. Nessun consumer legge mai `tracks` (grep `from('tracks')` solo in supabase_sync_api.dart:67 upload).
- Scenario: Un autenticato carica `avatars/<uid>/page.html` o un video da 50MB: viene servito pubblicamente da `<project>.supabase.co/storage/v1/object/public/avatars/...` (hosting abusivo) e 20 upload esauriscono il GB free bloccando tutte le pubblicazioni (l'upload della traccia è il primo step obbligatorio di `_publish`, sync_service.dart:270).
- Fix: Migration: `update storage.buckets set file_size_limit = 262144, allowed_mime_types = '{image/jpeg}' where id = 'avatars'; update storage.buckets set file_size_limit = 5242880, allowed_mime_types = '{application/gzip}' where id = 'tracks';` + policy `avatars_delete_own for delete to authenticated using (bucket_id='avatars' and foldername[1]=uid)`; vincolare il nome in `avatars_write_own` a `name = auth.uid()::text || '/avatar.jpg'`.

#### A82 · medium · `supabase/migrations/20260804114313_social.sql:32`

**spot_groups.created_by senza ON DELETE: la cancellazione dell'account fallisce con violazione FK**

- Evidenza: Invariato: social.sql:32 `created_by uuid not null references public.profiles(id)` senza on delete; tutte le altre FK verso profiles sono cascade (core.sql:31,41; social.sql:2-3,12,21,38,46,56-57). core.sql:4 profiles -> auth.users cascade, quindi la delete utente aborta. join_spot_group scrive created_by = auth.uid() (spot_groups_rpc.sql:45-47). Nessuna migration nel working tree lo corregge; nessun flusso di cancellazione account in lib/ (grep deleteUser/deleteAccount: 0 risultati). Stessa classe: core.sql:27 profiles_home_spot_fk e core.sql:43 sessions.spot_id senza on delete.
- Scenario: Un utente e' il primo a fare 'Unisciti' su uno spot: `join_spot_group` crea la riga in `spot_groups` con `created_by = lui` (20260804160613_spot_groups_rpc.sql:45-47). Piu' tardi si chiede la cancellazione dell'account: `auth.admin.deleteUser(uid)` o il delete dal dashboard fallisce con `update or delete on table "profiles" violates foreign key constraint ... on table "spot_groups"`, e l'utente resta incancellabile finche' qualcuno non riassegna o cancella a mano il gruppo sul DB.
- Fix: Nuova migration: `alter table public.spot_groups alter column created_by drop not null; alter table public.spot_groups drop constraint spot_groups_created_by_fkey; alter table public.spot_groups add constraint spot_groups_created_by_fkey foreign key (created_by) references public.profiles(id) on delete set null;` (confermare il nome con `tool/db.sh psql -c '\d public.spot_groups'`). Da fare prima di implementare il delete-account richiesto da App Store 5.1.1(v); smoke test che cancella un utente creatore di gruppo.

#### A84 · medium · `supabase/migrations/20260804114313_social.sql:67`

**contains_banned_word fa match su sottostringa: username e commenti legittimi rifiutati**

- Evidenza: Invariato: social.sql:64 wordlist ('admin','moderator','support','kiteapp'); :65-68 `lower(p_text) like '%'||b.word||'%'` senza confini di parola né escape di %/_; :69 comments_clean; :70-71 username_clean. Catena client confermata: feed_repository.dart (23514 -> FeedModerationException, copy 'Linguaggio non consentito.'), profile_repository.dart:161 (23514 -> ProfileUsernameRejectedException) e :357.
- Scenario: Username 'badminton_pro' — valido rispetto al regex `^[a-z0-9_]{3,20}$` — viene rifiutato dal CHECK `username_clean` perche' contiene 'admin', e l'utente riceve un secco 'Non consentito' senza sapere perche'. Stesso effetto sui commenti: 'great support from the crew' viola `comments_clean` e l'app accusa l'utente di 'Linguaggio non consentito.' per una frase innocua. Nessuna delle due copy dice quale parola sia il problema, quindi il rifiuto e' irreparabile dal punto di vista dell'utente.
- Fix: Nuova migration: (a) per comments, `create or replace function contains_banned_word` con match su confine di parola e pattern escapato: `lower(p_text) ~ ('\y' || regexp_replace(b.word, '([\.^$|()\[\]*+?{}\\])', '\\\1', 'g') || '\y')`; (b) per username una funzione separata `username_impersonates(text)` con match di prefisso (`lower(username) like b.word||'%'`) o lista dedicata, e ricreare username_clean su quella. Smoke test: 'badminton_pro' passa, 'admin123' bloccato, commento 'great support' passa.

#### A83 · medium · `supabase/migrations/20260804114313_social.sql:88`

**Il guest vede sempre 0 follower: follows_select e' concessa solo a authenticated**

- Evidenza: Invariato: social.sql:88 `create policy follows_select on public.follows for select to authenticated using (true)`; live pg_policy conferma polroles {authenticated}. Client: profile_repository.dart:190 e :195 count su follows; :506-514 profileCountsProvider `catch (_) => ProfileCounts(0,0)`; :532 miniProfileProvider legge counts senza login; mini_profile_sheet.dart:199-201 mostra 'Follower'/'Following'; feed_screen.dart:162 e post_detail_screen.dart:205 aprono la sheet senza ensureSignedIn.
- Scenario: Un utente non loggato apre l'app, scorre il feed pubblico, tocca l'avatar di un rider: la sheet mini-profilo mostra '0 Follower - 0 Following' anche per un profilo con centinaia di follower. Nessun errore, nessun retry, nessuna indicazione che il dato non sia disponibile. Basta fare login e riaprire la stessa sheet per vedere i numeri corretti.
- Fix: Nuova migration: `drop policy follows_select on public.follows; create policy follows_select on public.follows for select to authenticated, anon using (true);`. In profile_repository.dart:506-514 restituire `null` (non 0) su repo assente/errore e mostrare '—' in mini_profile_sheet.dart:199-201 e nel Profile (regola data honesty).

#### N100 · medium · `supabase/migrations/20260828090000_integrity_hardening.sql:60`

**Solo `max_jump_m` (CHECK ≤ 40) non ha cap client: un glitch baro rende la sessione impubblicabile per sempre perché `_guarded` non tratta 23514 come errore permanente**

- Evidenza: integrity_hardening.sql:56-61 vincola `max_jump_m` a [0,40] (e analoghi per speed/distance/airtime). Il client calcola `heightM = kJumpBaroWeight * baroHeight + ...` con `baroHeight = max(0.0, peakAlt - baseline)` senza cap superiore (lib/metrics/jump_refiner.dart:30,40) e invia `maxJumpM` grezzo (lib/data/sync/sync_service.dart:283-291). `_guarded` (lib/data/sync/supabase_sync_api.dart:117-131) riclassifica solo 401/JWT come auth: un `PostgrestException` 23514 viene rilanciato e `_scheduleRetry` (sync_service.dart:233-248) lo ritenta con backoff illimitato.
- Scenario: Glitch barometrico durante una sessione → salto stimato 55 m → dopo l'applicazione della migration `upsertMetrics` fallisce con check_violation ad ogni retry; la sessione resta 'In coda…' per sempre (nessun dead-letter, vedi #44) e l'utente non vede alcun motivo.
- Fix: Client: prima dell'upsert scartare/marcare i salti con `heightM > 40` (e clampare distance/airtime/foil ai limiti server) in un unico validatore condiviso con i CHECK; in `_guarded` trattare 23514/23503/42501 come errori permanenti (quarantena outbox + messaggio). Server: nella migration documentare i limiti in un commento leggibile dal client (o esporli via RPC `metric_limits()`).

#### N195 · medium · `tool/db.sh:30`

**Nessun backup del DB né dello storage: sul free tier Supabase non esistono backup automatici**

- Evidenza: tool/db.sh:30-40 espone solo `push` e `psql`; nessuno script pg_dump in tool/ o scripts/ (ls); l'unico workflow è .github/workflows/supabase-keepalive.yml; spec §12 (docs/superpowers/specs/2026-08-03-kite-app-design.md:161) cita i limiti free tier ma nessun piano di backup; gli spot vengono importati da Overpass con tool/import_spots.dart (ore di import).
- Scenario: Una migration errata, un `tool/db.sh psql` con DELETE sbagliato o la pausa/cancellazione del progetto free tier cancella profiles/sessions/spots e i file del bucket tracks: nessun punto di ripristino.
- Fix: Aggiungere `tool/db.sh dump` (pg_dump -Fc --no-owner con data nel nome) e un workflow settimanale che esegue pg_dump + `supabase storage cp -r` verso un artifact cifrato/bucket privato; documentare il restore in DEPLOY.md.

#### N6 · low · `supabase/functions/weather/index.ts:25`

**L'orchestrazione della Edge Function weather (cache hit/miss, 502, upsert best-effort) non è testabile né testata: handler inline in Deno.serve**

- Evidenza: index.ts:25-108 tutta la logica (select cache :44-60, fetch upstream :70-78, json/map :80-93, upsert :95-105) vive dentro la closure di `Deno.serve`, con `createClient` e `fetch` globali non iniettabili. lib_test.ts:1-9 importa solo lib.ts (roundCoord/cacheKey/validateCoords/isFresh/mapOpenMeteoResponse).
- Scenario: I bug #78, #79, #80 (nessun rate limit/TTL, cache scartata su errore upstream, nessun timeout) sono esattamente nel codice non coperto; una regressione (es. cache mai scritta per typo in `onConflict`) passa `deno test` verde.
- Fix: Estrarre `export async function handleWeather(req: Request, deps: { db: CacheStore; fetchUpstream: (url: URL) => Promise<Response>; now: () => Date }): Promise<Response>` in handler.ts; index.ts diventa `Deno.serve(req => handleWeather(req, realDeps))`. Test in handler_test.ts con fake store/fetch: cache fresca → 200 cached:true senza fetch; stale + upstream ok → upsert chiamato; upstream 500 con cache stale → risposta stale (fix #79); lat/lon invalidi → 400.

#### N105 · low · `supabase/functions/weather/index.ts:25`

**Edge Function `weather` senza gestione OPTIONS/CORS e senza controllo del metodo: un preflight riceve 400**

- Evidenza: index.ts:18-23 `jsonResponse` emette solo `Content-Type`; il handler (25-31) non controlla `req.method` né risponde a OPTIONS: una preflight entra in `validateCoords` (lib.ts:48-53) e ottiene `400 {error:'missing lat/lon'}`. Nessun header `Access-Control-Allow-*` in tutto il file.
- Scenario: Irrilevante per l'app nativa iOS/Android odierna; qualunque futuro target web/PWA, test da browser o pagina di debug fallisce in preflight. Il controllo del metodo mancante accetta anche POST/DELETE.
- Fix: In cima al handler: `if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders }); if (req.method !== 'GET') return jsonResponse({error:'method'}, 405);` e includere `corsHeaders` (`Access-Control-Allow-Origin`, `-Headers: authorization, apikey, content-type`) in `jsonResponse`.

#### N251 · low · `supabase/functions/weather/index.ts:63`

**Edge Function weather inoltra a Open-Meteo lat/lon grezzi anziché arrotondati a 0.05° come la cache key (oggi solo coordinate spot pubbliche: rischio privacy solo per usi futuri con GPS utente)**

- Evidenza: index.ts:2 commenta 'chiave lat/lon arrotondati a 0.05°'; :32 `cacheKey(lat, lon)` arrotonda (lib.ts:21-36) ma :63-64 `forecastUrl.searchParams.set('latitude', String(lat))` usa i valori originali. Oggi il client invia le coordinate dello spot (weather_providers.dart:107-112, `coordinatesFor`), quindi dato pubblico, ma qualunque futuro uso con posizione utente trasmetterebbe la posizione precisa a un terzo; inoltre due chiamate con coordinate diverse ma stessa chiave servono il primo payload.
- Scenario: Fase 3 'alert vento'/'spot vicini' passa la posizione GPS dell'utente alla function: Open-Meteo riceve la posizione esatta pur essendo dichiarata l'anonimizzazione a ~5 km.
- Fix: Usare `roundCoord(lat)`/`roundCoord(lon)` (già esportate da lib.ts) nei parametri della richiesta upstream; test in lib_test.ts.

#### N207 · low · `supabase/functions/weather/index.ts:73`

**Edge function weather: i fallimenti upstream rispondono 502 senza alcun log e la function non è dichiarata in config.toml**

- Evidenza: index.ts:73-75, :83-85, :90-93 ritornano `{error:'upstream'}` senza console.error (loggati solo gli errori cache a :55 e :104); config.toml letto per intero: nessun blocco `[functions.weather]` (verify_jwt affidato al default, cfr. commento index.ts:4); lato client weather_providers.dart:207 `catch (_)` -> null.
- Scenario: Open-Meteo rinomina un campo -> mapOpenMeteoResponse lancia -> tutti vedono 'Meteo non disponibile' e nei log Supabase compaiono solo 502 senza causa.
- Fix: `console.error('weather upstream', {status, message})` in ogni catch e campo `reason` nella risposta; dichiarare `[functions.weather] verify_jwt = true` in config.toml e il comando di deploy in DEPLOY.md.

#### A109 · low · `supabase/functions/weather/lib.ts:98`

**Conversione ora locale → UTC con offset scalare: sbagliata di un'ora dopo un cambio di ora legale nella finestra a 3 giorni**

- Evidenza: supabase/functions/weather/lib.ts:98-102 `localNaiveToUtcIso(localTime, utcOffsetSeconds)` applica l'unico scalare `data.utc_offset_seconds` (:111) a tutte le 72 ore; index.ts:67-68 chiede `forecast_days=3` con `timezone=auto`, quindi la finestra può contenere una transizione DST che lo scalare non rappresenta. lib_test.ts:91-126 testa solo offset costanti. Nessuna modifica nel working tree.
- Scenario: Sabato 24 ottobre 2026 un utente guarda il forecast a 3 giorni di uno spot europeo. Domenica 25 alle 03:00 locali finisce il DST (UTC+2 → UTC+1), ma la function converte anche le ore di domenica pomeriggio e di lunedì usando +2. Tutte le ore dopo la transizione risultano etichettate un'ora prima del reale, e la BEST WINDOW calcolata su quelle etichette slitta di conseguenza.
- Fix: Con il fix di audit 11 (propagare la stringa `localTime` naive per riga, che Open-Meteo produce già DST-aware) il client etichetta e bucketizza sulle ore locali dello spot e il problema dell'offset scalare scompare per label/bestWindow; per il campo UTC `time` (usato solo per il 'Now'), chiedere a Open-Meteo `timezone=UTC` in una seconda serie o accettare l'errore di 1h solo sull'ora 'Now' nelle 2 giornate di transizione. In alternativa server-side: usare `Intl.DateTimeFormat('en-US', { timeZone: data.timezone, ... })` per convertire ogni timestamp con la tz IANA. Test lib_test.ts con un fixture a cavallo del 25/10/2026.

#### N97 · low · `supabase/migrations/20260804113544_core.sql:7`

**`profiles.avatar_url` e `sports` senza CHECK di dominio: l'utente può puntare l'avatar a un URL esterno arbitrario caricato via Image.network da tutti i client (anche anon via get_leaderboard)**

- Evidenza: core.sql:7 `avatar_url text` senza CHECK; core.sql:10 `sports text[]` senza CHECK di dominio; `profiles_update_own` (core.sql:110-111) consente l'update di qualunque colonna. Il client legge `avatar_url` per ogni rider e lo carica direttamente: `lib/ui/foundation/widgets/mini_profile_sheet.dart:251` e `lib/ui/screens/profile/profile_screen.dart:468` `Image.network(url)`; `get_leaderboard` (leaderboard.sql:122) lo restituisce anche ad anon.
- Scenario: Un utente fa `PATCH /rest/v1/profiles?id=eq.<me>` con `avatar_url = https://attacker.tld/pixel.jpg` (o un'immagine offensiva): ogni utente che apre il suo mini-profilo/leaderboard scarica contenuto non moderato e rivela il proprio IP al server terzo; nessun filtro server-side lo impedisce.
- Fix: Migration: `alter table public.profiles add constraint avatar_url_own_bucket check (avatar_url is null or avatar_url ~ ('^https://[a-z0-9]+\.supabase\.co/storage/v1/object/public/avatars/' || id::text || '/'))` (o salvare solo l'object path e comporre l'URL nel client con `getPublicUrl`); `add constraint sports_domain check (sports <@ array['kite','wing']::text[] and cardinality(sports) <= 2)`.

#### N103 · low · `supabase/migrations/20260804113544_core.sql:43`

**`sessions.spot_id` e `profiles.home_spot_id` referenziano `spots` senza `ON DELETE`: rimuovere uno spot duplicato/errato fallisce con violazione FK**

- Evidenza: core.sql:43 `spot_id uuid references public.spots(id)` e core.sql:26-27 `profiles_home_spot_fk ... references public.spots(id)` senza clausola on delete (NO ACTION); `spot_groups.spot_id` invece è `on delete cascade` (20260804114313_social.sql:29). `tool/import_spots.dart` fa solo upsert (`on_conflict=osm_id`, merge-duplicates), quindi la pulizia di spot OSM errati è manuale.
- Scenario: L'admin cancella da Studio uno spot OSM duplicato ('Lo Stagnone' doppio): la DELETE fallisce con 23503 se anche un solo profilo lo ha come home spot o una sessione lo referenzia.
- Fix: Nuova migration: `alter table public.sessions drop constraint sessions_spot_id_fkey, add constraint sessions_spot_id_fkey foreign key (spot_id) references public.spots(id) on delete set null; alter table public.profiles drop constraint profiles_home_spot_fk, add constraint profiles_home_spot_fk foreign key (home_spot_id) references public.spots(id) on delete set null;` + `create index sessions_spot_idx on public.sessions (spot_id)`.

#### N108 · low · `supabase/migrations/20260804113544_core.sql:49`

**`sessions.conditions jsonb` non è mai scritta né arricchita: colonna morta, le 'condizioni' della sessione (spec §5) non esistono lato server**

- Evidenza: core.sql:49 `conditions jsonb`; `RemoteSession.toJson` (lib/data/sync/sync_api.dart:116-128) non include `conditions`; nessun trigger/funzione popola la colonna dal meteo (grep `conditions` in supabase/ = solo la definizione); `update_session_meta` (core.sql:88-98) non la tocca. Spec §5:108 elenca 'condizioni' fra i campi di sessions.
- Scenario: Il post detail della community non potrà mai mostrare vento/raffiche/direzione della sessione altrui (già assente nel feed), e il futuro Coach (spec §7 'condizioni meteo del giorno') non ha dati storici da cui partire.
- Fix: O popolare `conditions` al publish (client: snapshot `WindNow` dello spot al momento della sessione, con CHECK `pg_column_size(conditions) <= 2048` come in #112) oppure un trigger/Edge step che, dato `spot_id`+`started_at`, salvi il valore da `weather_cache`; altrimenti rimuovere la colonna per onestà dello schema.

#### A111 · low · `supabase/migrations/20260804113544_core.sql:53`

**Paginazione del feed senza indice sull'ORDER BY: sort completo a ogni pagina**

- Evidenza: Invariato: core.sql:53-54 unici indici `(user_id, started_at desc)` e `(visibility, started_at desc)`; live pg_indexes su public.sessions: sessions_feed_idx, sessions_user_started_idx, sessions_pkey. Query feed feed_repository.dart:195-199 `.or('started_at.lt...,and(started_at.eq...,id.lt...)')` + `.order('started_at', desc).order('id', desc)` senza filtro su visibility; hardening non aggiunge indici.
- Scenario: Latente. Con qualche decina di migliaia di sessioni pubblicate, ogni pagina del feed (20 righe, `FeedRepository.pageSize`) costringe a scandire e riordinare l'intero insieme di righe visibili invece di leggere le prime 20 in ordine di indice; il costo cresce linearmente con la tabella, sul free tier senza margine.
- Fix: Nuova migration: `create index sessions_feed_keyset_idx on public.sessions (started_at desc, id desc);`. Latente finché il DB è piccolo.

#### A112 · low · `supabase/migrations/20260804113544_core.sql:66`

**jsonb senza limite di dimensione su session_metrics.metrics e sessions.conditions**

- Evidenza: Invariato: core.sql:49 `conditions jsonb` e :66 `metrics jsonb not null` senza CHECK di dimensione; 20260828090000_integrity_hardening.sql:24-76 vincola solo le colonne numeriche, non i jsonb. Scrittura diretta dal client autenticato: supabase_sync_api.dart:19-30 upsert su sessions/session_metrics.
- Scenario: Un utente autenticato pubblica sessioni proprie e per ognuna manda un `POST /rest/v1/session_metrics` con un blob `metrics` da qualche MB: nessun CHECK lo ferma e la riga passa `metrics_own_write` (la sessione e' sua). Con poche centinaia di insert il database free tier (500 MB) si riempie, e da quel momento ogni scrittura di ogni utente fallisce. Lo stesso risultato e' oggi raggiungibile anche senza blob giganti, ma richiede ordini di grandezza piu' richieste.
- Fix: Nuova migration: `alter table public.session_metrics add constraint metrics_size check (pg_column_size(metrics) <= 65536) not valid; alter table public.sessions add constraint conditions_size check (conditions is null or pg_column_size(conditions) <= 8192) not valid;` poi validate. Resta aperto il tema quota righe/utente.

#### N148 · low · `supabase/migrations/20260804113544_core.sql:97`

**LWW di update_session_meta cieco al clock del client e senza esito: un client_updated_at futuro (orologio sbagliato) blocca per sempre le modifiche successive mentre il client marca l'entry come riuscita**

- Evidenza: RPC: `update … where … and client_updated_at <= p_client_updated_at` e `returns void` (core.sql:88-98); `_pushMeta` invia `row.clientUpdatedAt` dal clock locale (sync_service.dart:361-367) e `_processEntry` rimuove l'entry a prescindere dalle righe aggiornate (:223); nessuna lettura di un esito. `clientUpdatedAt` è scritto da `_now()` (:150-157) = DateTime.now del device.
- Scenario: Telefono con data impostata avanti di un anno per un giorno: l'utente cambia visibilità → server salva client_updated_at 2027; ripristinata la data, ogni modifica successiva (notes/feeling/visibilità) è un no-op silenzioso: il dettaglio locale mostra il nuovo valore, feed e altri utenti vedono il vecchio, senza errore né retry. Si manifesta appena #20/#22 rendono raggiungibile updateMeta.
- Fix: RPC: `p_client_updated_at := least(p_client_updated_at, now() + interval '5 minutes')`, `returns integer` con `get diagnostics v_count = row_count`; client: se 0 righe, riallineare la riga locale (pull dei metadati) o marcare l'entry con lastError visibile; test SQL.

#### N252 · low · `supabase/migrations/20260804113544_core.sql:139`

**Bucket `avatars` senza policy DELETE: l'utente può solo sovrascrivere la foto, mai rimuoverla; l'URL pubblico resta valido per sempre**

- Evidenza: core.sql:139-143 definisce solo `avatars_read`, `avatars_write_own` (insert) e `avatars_update_own` (update); nessuna `for delete`. profile_repository.dart:376-382 `uploadAvatar` con `upsert: true`; nessuna funzione `removeAvatar` né riga UI (grep -rn "remove(" lib → nessun call site Storage).
- Scenario: Utente carica per sbaglio una foto del volto e vuole tornare all'avatar anonimo: impossibile; anche impostando `avatar_url = null` il file resterebbe scaricabile all'URL noto.
- Fix: Policy `avatars_delete_own` (`(storage.foldername(name))[1] = auth.uid()::text`), metodo `removeAvatar` che chiama `storage.from('avatars').remove([path])` e azzera `avatar_url`, azione 'Rimuovi foto' nello sheet Modifica profilo.

#### N44 · low · `supabase/migrations/20260804113544_core.sql:144`

**Bucket `tracks` leggibile solo dal proprietario: nessuna policy permette a terzi di scaricare la traccia di una sessione pubblica (prerequisito per lo strip traccia opzionale del feed)**

- Evidenza: core.sql:144-146 `create policy tracks_own on storage.objects for all to authenticated using (bucket_id = 'tracks' and (storage.foldername(name))[1] = auth.uid()::text)` — unica policy sul bucket; feed_repository.dart (FeedApi, righe 81-131) non ha alcun metodo di download traccia; ui-spec §2 'Feed card' prevede il track sparkline reale. Il difetto 58 descrive il sintomo UI (tracciato decorativo), non la causa lato storage.
- Scenario: Rider A pubblica una sessione 'public'; rider B apre il post → nessun modo di leggere <uidA>/<sessionId>.json.gz (403) → sparkline finto o vuoto per sempre.
- Fix: Policy select aggiuntiva su storage.objects per bucket 'tracks' quando esiste una `sessions` visibile al chiamante con id = split_part(name,'/',2) senza estensione (o RPC che restituisce signed URL solo se la sessione è visibile); poi FeedApi.downloadTrack + cache locale per il feed/post detail.

#### A110 · low · `supabase/migrations/20260804113544_core.sql:149`

**nearby_spots ignora il parametro p_radius_m (funzione oggi non usata dall'app)**

- Evidenza: Invariato: core.sql:149-150 firma con `p_radius_m double precision default 100000`, corpo :154-162 filtra con box fisso ±1.5° (:160-161) e usa p_radius_m in nessun punto; nessun wrap sull'antimeridiano. Nessun chiamante in lib/ (spot_repository.dart:3 lo esclude esplicitamente); unico uso tool/sql/smoke_core.sql:56.
- Scenario: Nessun impatto utente allo stato attuale. Il difetto si materializza appena qualcuno usera' la RPC (fase 3, quando arrivera' la geolocalizzazione): `rpc('nearby_spots', {p_lat: 45.4, p_lon: 12.3, p_radius_m: 5000, p_limit: 25})` per 'spot entro 5 km' restituisce i primi 25 spot ordinati per distanza dentro un rettangolo di circa 330 km di lato, quindi spot a 90 km presentati come vicini, e cambiare p_radius_m non cambia nulla nella risposta. A lon 179.5 il range 178..181 non trova nulla oltre i 180.
- Fix: Prima di usarla in fase 3 (spot intelligence/geolocalizzazione): nuova migration con `create or replace function public.nearby_spots` che deriva il box dal raggio (`p_radius_m/111320.0` lat, `p_radius_m/(111320.0*greatest(cos(radians(p_lat)),0.01))` lon), avvolge in sottoquery e filtra `where distance_m <= p_radius_m`, gestendo lon oltre ±180; aggiornare smoke_core.sql con un caso 'spot a 90 km escluso con raggio 5 km'.

#### N52 · low · `supabase/migrations/20260804114313_social.sql:27`

**Gruppi spot limitati a join/leave + contatore per scelta del piano T12: avatar membri (ui-spec 7.1) e feed di gruppo rinviati a fase 3 ma fuori dal perimetro fase 3 approvato**

- Evidenza: SpotGroupApi (spot_repository.dart:210-226) espone solo fetchGroupBySpot/countMembers/isMember/joinGroup/leaveGroup; _GroupRow in spot_screen.dart mostra nome spot, '$memberCount MEMBRI' e un bottone JOIN/LEAVE; tabelle spot_groups/group_members (social.sql:27-42) hanno role admin ma nessuna RPC di moderazione/gestione; nessun feed filtrato per gruppo (i filtri SPOT/FOLLOWING del feed sono inerti, cfr. 60).
- Scenario: Utente entra nel gruppo dello spot → non vede chi sono i membri, non vede le loro sessioni, non può fare nulla come admin: la community 'gruppi spot' (Must) è di fatto vuota.
- Fix: RPC `group_members_list(p_group)` con profili, schermata gruppo (membri + sessioni recenti dei membri allo spot, via sessions visibili), azioni admin minime (rimuovi membro) e filtro feed per gruppo.

#### A113 · low · `supabase/migrations/20260804114313_social.sql:44`

**reports senza vincolo di unicita' ne' indice: duplicati e coda di moderazione non interrogabile**

- Evidenza: Invariato: social.sql:44-53 reports senza unique su (reporter_id, target_kind, target_id), target_id text libero, nessun indice oltre la PK (live pg_indexes: solo reports_pkey); :113 reports_insert solo `reporter_id = auth.uid()`; nessuna policy select. Client profile_repository.dart:226-238 insertReport senza guardia 23505 (a differenza di follow :210-217 e block :243-247).
- Scenario: Caso benigno e certo: lo stesso utente tocca due volte 'Segnala' sullo stesso profilo (o segnala di nuovo dopo giorni) e crea due righe identiche, che chi modera dal dashboard non ha modo di distinguere da due segnalazioni indipendenti. Caso malevolo: un loop di `POST /rest/v1/reports {"reporter_id":"<suo uid>","target_kind":"profile","target_id":"<uid vittima>","reason":"abuse"}` riempie la coda di migliaia di duplicati contro la stessa vittima, senza indice per filtrarli.
- Fix: Nuova migration: `alter table public.reports add constraint reports_uniq unique (reporter_id, target_kind, target_id); create index reports_open_idx on public.reports (status, created_at desc) where status = 'open';`. Contestualmente in profile_repository.dart:226-238 catturare PostgrestException 23505 come no-op (stesso pattern di follow/block), altrimenti la seconda segnalazione mostra un errore.

#### N248 · low · `supabase/migrations/20260804114313_social.sql:44`

**`reports` senza retention né accesso per il reporter: segnalazioni (dati su terzi + reporter_id) conservate a tempo indefinito e non consultabili/ritirabili dall'utente**

- Evidenza: social.sql:44-53 tabella con `status open/resolved` e `note` fino a 500 char; :113 unica policy `reports_insert`; nessuna policy select/delete; nessun job pg_cron oltre a `refresh-leaderboard` (leaderboard.sql:111). profile_repository.dart:226-238 inserisce report senza `note`.
- Scenario: Utente segnala per errore un rider, vuole ritirare la segnalazione o sapere cosa ha inviato (art. 15 GDPR): impossibile dall'app; le segnalazioni risolte restano per sempre con id del segnalante e del segnalato.
- Fix: Policy `reports_select_own`/`reports_delete_own` (`reporter_id = auth.uid()`, solo status open); job pg_cron che elimina i report `resolved` dopo 90 giorni; documentare la retention nell'informativa.

#### N30 · low · `supabase/migrations/20260804114313_social.sql:64`

**banned_words solo EN: 'amministratore', 'staff', 'ufficiale' passano come username; 'moderatore'/'supporto' oggi bloccati solo grazie al match a sottostringa (#84)**

- Evidenza: social.sql:63-64 `create table public.banned_words (word text primary key); insert … values ('admin'),('moderator'),('support'),('kiteapp')`; :65-71 `contains_banned_word` usata dai CHECK su comments.body e profiles.username; nessuna colonna lingua; supabase/migrations/20260828090000_integrity_hardening.sql non tocca banned_words (grep vuoto). Il difetto noto 84 riguarda il match a sottostringa, non la copertura linguistica.
- Scenario: Un utente italiano registra username 'moderatore_kite' o 'supporto' e impersona lo staff nei commenti; per app bilingue la lista anti-impersonificazione deve coprire entrambe le lingue.
- Fix: Nuova migration: aggiungere termini IT (amministratore, moderatore, supporto, staff, ufficiale, kite_app) e valutare colonna `lang`/`scope` ('username'|'comment') coerente col fix del difetto 84.

#### N249 · low · `supabase/migrations/20260804114313_social.sql:88`

**`follows_select using (true)`: l'intero grafo sociale (chi segue chi) è leggibile da qualsiasi utente autenticato, non solo i contatori**

- Evidenza: social.sql:88 `create policy follows_select on public.follows for select to authenticated using (true)`. Il client ne ha bisogno solo per count e per `isFollowing` di se stesso (profile_repository.dart:189-207). L'unica altra copertura (audit #83) riguarda il guest che vede 0 follower.
- Scenario: Un utente autenticato esegue `GET /rest/v1/follows?select=follower_id,followee_id` e ricostruisce le relazioni di tutti gli iscritti (chi frequenta chi, gruppi di amici), informazione che nessuna schermata dell'app espone.
- Fix: Restringere a `follower_id = auth.uid() or followee_id = auth.uid()`; esporre i contatori pubblici via RPC security definer `follow_counts(p_user uuid)` (usabile anche da anon, risolvendo #83).

#### N329 · low · `supabase/migrations/20260804115519_leaderboard.sql:34`

**Leaderboard matview espone fino a 60 minuti metriche di sessioni tornate private o cancellate**

- Evidenza: leaderboard_mv filtra `where s.visibility = 'public'` solo al momento del refresh (leaderboard.sql:34) e il refresh è il cron orario '17 * * * *' (leaderboard.sql:111-112). update_session_meta (core.sql:93-97) cambia visibility subito e sessions_delete_own (20260804121955_core_hardening.sql:18-19) cancella subito, ma get_leaderboard/get_my_rank (leaderboard.sql:117-147, security definer, granted ad anon) leggono la matview senza ricontrollare la visibilità corrente.
- Scenario: Rider pubblica una sessione public, poi la mette private (o la elimina) dal detail; per il resto dell'ora la sua riga con nome, avatar e valore resta visibile a chiunque (anche anon) in Classifica, mentre feed e metriche sono già nascosti dalla RLS.
- Fix: In get_leaderboard e get_my_rank aggiungere `and exists (select 1 from public.sessions s where s.user_id = lb.user_id and s.sport = lb.sport and s.visibility = 'public' and (lb.spot_id is null or s.spot_id = lb.spot_id))` così l'utente sparisce non appena non ha più sessioni public in quello scope; documentare il residuo ≤1h nel footnote UI già esistente (docs/notes/fase1b-vincoli-da-review.md:50).

#### N330 · low · `supabase/migrations/20260804115519_leaderboard.sql:122`

**get_leaderboard/get_my_rank ignorano blocked_users: bloccante e bloccato restano reciprocamente visibili in Classifica (riga non interattiva)**

- Evidenza: get_leaderboard (leaderboard.sql:122-130) e get_my_rank (:140-146) sono security definer e filtrano solo period/sport/metric/spot_key; nessun riferimento a blocked_users né a is_blocked_by (social_hardening.sql:22-28). Il blocco è applicato in lettura solo a comments_select (social.sql:99-102) e, nel working tree, a sessions_followers_select (integrity_hardening.sql:125-134); il feed filtra lato client (feed_repository.dart:239-245).
- Scenario: Alice blocca Bob dal mini-profilo; apre Classifica e trova comunque la riga di Bob con nome e avatar, e Bob vede quella di Alice. Toccando l'avatar si riapre il mini-profilo del bloccato.
- Fix: Nella funzione security definer (che bypassa la RLS di blocked_users, quindi vede entrambe le direzioni) aggiungere `and not exists (select 1 from public.blocked_users b where (b.blocker_id = auth.uid() and b.blocked_id = lb.user_id) or (b.blocker_id = lb.user_id and b.blocked_id = auth.uid()))`; con auth.uid() null (anon) il filtro è neutro.

#### N104 · low · `supabase/migrations/20260804124329_weather_cache.sql:5`

**`weather_cache` senza purge: nessun job pg_cron elimina righe scadute (TTL 30 min solo logico), la tabella cresce per ogni cella 0.05° mai richiesta**

- Evidenza: weather_cache.sql:5-9 tabella senza TTL fisico; index.ts:95-100 fa solo upsert per `cache_key`, mai delete; l'unico job pg_cron è `refresh-leaderboard` (20260804115519_leaderboard.sql:111-112). Ogni payload contiene 72 entry orarie (index.ts:65-67, `forecast_days=3`).
- Scenario: Con coordinate libere accettate dalla function (#78) un client può creare decine di migliaia di celle distinte (~6KB l'una) che restano nel DB free tier per sempre; anche in uso legittimo la tabella accumula ogni spot mai aperto senza mai svuotarsi.
- Fix: Nuova migration: `select cron.schedule('purge-weather-cache', '30 3 * * *', $$delete from public.weather_cache where fetched_at < now() - interval '24 hours'$$);` (pg_cron già installato) e indice `weather_cache_fetched_idx on (fetched_at)`.

#### N109 · low · `supabase/migrations/20260804172633_realtime.sql:4`

**Realtime: DELETE su `comments` filtrate per `session_id` mai consegnate (PK `id` + replica identity default) — post aperto non si aggiorna a moderazione/cancellazione commento; la nota in migration è errata**

- Evidenza: realtime.sql:2-4 aggiunge `comments`/`reactions` alla publication senza `replica identity full` e la nota ammette il limite; il client filtra proprio per `session_id` (lib/data/community/feed_providers.dart:230-235 `PostgresChangeFilter(column: 'session_id')`). Per `comments` la PK è `id` (social.sql:19) → l'old record di una DELETE non contiene `session_id` e il filtro non matcha; per `reactions` la PK include `session_id` quindi funziona.
- Scenario: Oggi nessun client cancella commenti (policy `comments_del` esiste, social.sql:105, ma nessuna UI): appena arriverà la cancellazione/moderazione, gli altri utenti con il post aperto continueranno a vedere il commento rimosso finché non riaprono la schermata.
- Fix: Nuova migration: `alter table public.comments replica identity full;` (tabella piccola, costo WAL trascurabile) oppure creare un indice unique `(session_id, id)` e `replica identity using index`.

#### N122 · low · `supabase/migrations/20260828090000_integrity_hardening.sql:24`

**Metà migration idempotente (drop … if exists) e metà no (8 ADD CONSTRAINT senza guardia): una ri-esecuzione manuale fallisce al primo ALTER**

- Evidenza: Righe 24-76: otto `alter table … add constraint … not valid` senza controllo di esistenza (Postgres non ha ADD CONSTRAINT IF NOT EXISTS); righe 99, 112, 125 usano `drop … if exists` prima delle create. Il file è applicato via CLI in transazione, ma tool/db.sh e psql sono in uso nel progetto (BRIEF: psql presente).
- Scenario: Applicazione manuale con psql su un DB dove la prima ALTER era già passata (o esecuzione due volte in locale): errore 'constraint already exists' e le policy successive non vengono aggiornate.
- Fix: Avvolgere ogni ADD CONSTRAINT in `do $$ begin if not exists (select 1 from pg_constraint where conname = '…') then … end if; end $$;` oppure documentare che il file va applicato solo via `supabase db push`.

#### N102 · low · `supabase/migrations/20260828090000_integrity_hardening.sql:85`

**integrity_hardening è l'unica migration funzionale senza smoke SQL in `tool/sql/`: trigger sever-follows, nuova `follows_own` e `sessions_followers_select` non hanno verifica eseguibile**

- Evidenza: `tool/sql/` contiene smoke per core, core_hardening, social, social_hardening, leaderboard, spot_groups (ls tool/sql). Nessun `smoke_integrity_hardening.sql` per il trigger `blocked_users_sever_follows` (integrity_hardening.sql:85-102), la policy `follows_own` con `is_blocked_by` (112-121), `sessions_followers_select` (125-134) e gli 8 CHECK.
- Scenario: La migration viene applicata al DB live (mai eseguita finora) e un errore semantico (es. il trigger non cancella la follow inversa, o un CHECK rifiuta dati legittimi) passa inosservato fino al field test.
- Fix: Creare `tool/sql/smoke_integrity_hardening.sql` sul pattern di smoke_social_hardening: A segue B e B segue A; A blocca B → entrambe le righe follows sparite; B non può re-inserire follow verso A (insufficient_privilege); B non vede più la sessione 'followers' di A; insert su session_metrics con `max_jump_m = 'NaN'` e `avg > max` → check_violation.

#### N117 · low · `tool/add_watch_target.rb:21`

**tool/add_watch_target.rb non allineato al pbxproj attuale: manca NSMotionUsageDescription, DEVELOPMENT_TEAM, Assets.xcassets e non include i .swift nelle sottocartelle Sensors/Views/Transfer**

- Evidenza: DEPLOY.md:134 «Se un giorno si rigenera il target watch, tool/add_watch_target.rb li riapplica». Lo script (righe 21-43) imposta SUPPORTED_PLATFORMS e versioni ma non `INFOPLIST_KEY_NSMotionUsageDescription` (presente solo nel pbxproj alle righe 603/763/953), non aggiunge `Assets.xcassets` alla Resources phase (pbxproj:403, phase 8FAAEA63 del target KiteWatch), non DEVELOPMENT_TEAM; add_entitlements.rb (45-64) copre Health/Location/entitlements ma nemmeno lui NSMotion.
- Scenario: Rigenerazione del target dopo un conflitto sul pbxproj: build ok, crash SIGABRT su CMAltimeter al primo Start (audit 2 riaperto) e watch senza icona.
- Fix: Aggiungere allo script `s['INFOPLIST_KEY_NSMotionUsageDescription']`, `DEVELOPMENT_TEAM`, e `watch.resources_build_phase.add_file_reference(group.new_file('Assets.xcassets'))`; oppure rimuovere la promessa da DEPLOY.md.

#### N110 · low · `tool/db.sh:25`

**`tool/db.sh` mette la password del DB nell'URL (visibile in `ps`/history) ed esegue `source .env` come shell**

- Evidenza: tool/db.sh:25 `DB_URL="postgresql://postgres:${SUPABASE_DB_PASSWORD}@db...."` passata come argomento a `supabase db push --db-url` (32) e `psql "$DB_URL"` (35); righe 17-20 `set -a; source "$env_file"` esegue qualunque contenuto di `.env`. Già annotato come backlog in docs/notes/fase1b-vincoli-da-review.md:51 ma mai risolto e non presente nell'audit.
- Scenario: Su una macchina condivisa/CI la password del Postgres di produzione compare in `ps aux` e nella history della shell per tutta la durata del push; un `.env` manomesso esegue comandi arbitrari.
- Fix: Usare `PGPASSWORD` in env (o `~/.pgpass`) e URL senza credenziali; leggere `.env` con un parser chiave=valore (come `_loadEnv` di tool/import_spots.dart) invece di `source`.

### Android

#### N212 · high · `android/app/src/main/AndroidManifest.xml:6`

**Icona app = template Flutter su iOS, Watch e Android (nessuna adaptive icon né splash Android 12+): blocca prep App Store**

- Evidenza: AndroidManifest.xml:6 `android:icon="@mipmap/ic_launcher"`; md5 di android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png = 57838d52c318faff743130c3fcfae0c6 identico a $FLUTTER/packages/flutter_tools/templates/app/android.tmpl/.../mipmap-xxxhdpi/ic_launcher.png; dimensioni file 442/544/721/1031/1443 B = template. `ls android/app/src/main/res/` → nessuna `mipmap-anydpi-v26` (adaptive icon) né `values-v31` (splash API 31+); drawable/launch_background.xml:4 bianco fisso. pubspec.yaml: nessun `flutter_launcher_icons`/`flutter_native_splash`. Anche ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png md5 c785f8932297af4acd5f5ccb7630f01c = template Flutter (module/ios/host_app_ephemeral).
- Scenario: Su Android 8+ l'icona legacy viene ritagliata dentro la maschera adaptive con bordo bianco; su Android 12+ lo splash di sistema mostra il logo Flutter. Store listing Play/App Store con icona placeholder: App Store Review rifiuta contenuti placeholder (2.3.x/4), Play accetta ma l'app è irriconoscibile.
- Fix: Icona definitiva 1024×1024 + `flutter_launcher_icons` (adaptive foreground/background/monochrome, `min_sdk_android: 24`) e `flutter_native_splash` (android_12 section); rigenerare anche AppIcon iOS/watch.

#### A28 · medium · `android/app/build.gradle.kts:37`

**Android release firmato con le chiavi di debug (TODO del template mai risolto)**

- Evidenza: android/app/build.gradle.kts:33-39 invariato: `signingConfig = signingConfigs.getByName("debug")` alla riga 37 con il TODO del template (riga 35). Nessun `signingConfigs.create("release")`, nessuna lettura di key.properties; `ls android/key.properties` → file inesistente; android/.gitignore:12-14 ignora key.properties/*.jks/*.keystore ma nulla li carica.
- Scenario: Alla prima distribuzione Android ('flutter build appbundle --release') Play Console rifiuta il bundle perche' firmato con la chiave di debug. Nel frattempo, ogni APK release generato con questa configurazione e condiviso direttamente (sideload, link diretto) e' sovrascrivibile da chiunque ricompili con la debug keystore standard, che il sistema accetta come stesso autore.
- Fix: Generare upload keystore (keytool), creare android/key.properties (gitignored) con storeFile/storePassword/keyAlias/keyPassword; in build.gradle.kts leggere il file con `Properties()` prima di `android {}`, definire `signingConfigs { create("release") { ... } }` e assegnarlo a `buildTypes.release.signingConfig`; se il file manca far fallire la build release con `error(...)` invece di ricadere su debug. Non blocca iOS/App Store: serve solo al primo upload su Play Console (Android è post-MVP).

#### A86 · low · `android/app/build.gradle.kts:37`

**Build di release Android firmata con la debug keystore (template Flutter mai sostituito)**

- Evidenza: Stesso fatto di audit 28: android/app/build.gradle.kts:37 `signingConfig = signingConfigs.getByName("debug")` invariato, nessun signingConfigs.create("release"), nessun key.properties nel working tree (ls → inesistente).
- Scenario: `flutter build apk --release` / `appbundle --release` produce un artefatto firmato in debug: l'upload su Play Console viene rigettato ("You uploaded an APK signed with a debug certificate") e la pipeline di rilascio Android e' bloccata; per la beta via link diretto l'identita' di firma dipende da un keystore locale non riproducibile.
- Fix: Vedi audit 28 (duplicato): keystore di upload + key.properties + signingConfigs.create("release") con fallimento esplicito se mancano le proprietà. Da fare prima del primo upload su Play Console.

#### N215 · low · `android/app/src/main/AndroidManifest.xml:3`

**Auto Backup Android non configurato: refresh token Supabase (in DataStore prefs) e intero DB Drift finiscono nel backup Google Drive, con quota 25 MB che può bloccare i backup**

- Evidenza: AndroidManifest.xml:3-6 `<application>` senza `android:allowBackup`, `android:dataExtractionRules` o `fullBackupContent` (default allowBackup=true); nessuna dir `res/xml/`. supabase_flutter-2.16.0/lib/src/supabase.dart:126-131: default `SharedPreferencesLocalStorage` (persistSessionKey `sb-<host>-auth-token`) → shared_preferences_android-2.4.23 usa DataStore (SharedPreferencesPlugin.kt:41-42), incluso nel backup. main.dart:31 `driftDatabase(name: 'kite')` → DB in app files dir, anch'esso incluso; sessions.trackJson blob per ogni sessione (audit 39).
- Scenario: Cambio telefono/restore: la sessione auth viene ripristinata su un device diverso senza nuovo login; archivio sessioni > 25 MB → Android smette silenziosamente di fare backup dell'app.
- Fix: `android:dataExtractionRules="@xml/data_extraction_rules"` + `fullBackupContent` che escludono `datastore/`/`shared_prefs` (o `allowBackup="false"`); valutare `flutter_secure_storage` come `localStorage` in `FlutterAuthClientOptions`.

#### N213 · low · `android/app/src/main/AndroidManifest.xml:4`

**Nome app Android 'kite' minuscolo (iOS mostra 'Kite')**

- Evidenza: AndroidManifest.xml:4 `android:label="kite"`; verificato in `aapt2 dump badging` → application-label:'kite' per tutte le locale. ios/Runner/Info.plist:9-10 `CFBundleDisplayName` = 'Kite'; lib/main.dart:106 `title: 'Kite'`.
- Scenario: Launcher e Recenti Android mostrano 'kite' in minuscolo, diverso da iOS e dal nome di listing.
- Fix: `android:label="Kite"` (o `@string/app_name` con values/strings.xml per IT/EN).

#### N216 · low · `android/app/src/main/AndroidManifest.xml:7`

**Nessun lock portrait: iPhone (Info.plist landscape) e Android ruotano in landscape con UI disegnata solo portrait**

- Evidenza: AndroidManifest.xml:7-15 `<activity>` senza `android:screenOrientation`; grep `setPreferredOrientations|DeviceOrientation` in lib/ → zero; ios/Runner/Info.plist:64-69 include LandscapeLeft/Right. docs/design/ui-spec.md: nessuna menzione di landscape/portrait (grep vuoto). Layout a larghezza fissa già fragili in portrait (audit 77, 107).
- Scenario: Telefono ruotato → hero jump card, conditions row e tab bar 5 colonne si ridisegnano in landscape non previsto; overflow già noti peggiorano.
- Fix: `SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp])` in main.dart prima di runApp + `android:screenOrientation="portrait"` e rimozione delle orientazioni landscape da Info.plist (iPhone).

### Build, release, docs, test

#### N94 · high · `docs/superpowers/specs/2026-08-03-kite-app-design.md:91`

**Edge Function `coach` (proxy DeepSeek) e tabella `coach_insights` assenti: il Coach premium non ha alcun backend**

- Evidenza: Spec §4.3:91 elenca `coach` fra le Edge Functions e §5:113 la tabella `coach_insights`; §7 richiede id pseudonimo, cache per sessione, max N richieste/giorno per utente, opt-in esplicito. `ls supabase/functions/` = solo `weather`; grep `DEEPSEEK|coach` in supabase/, tool/, .github/ = 0 risultati; nessuna migration crea `coach_insights` né una tabella di quota/consenso. La chiave `DEEPSEEK_API_KEY` è nei secret Supabase (BRIEF) senza alcun consumer.
- Scenario: Fase 3: la schermata Coach oggi è mock dietro banner ANTEPRIMA; senza function, tabella cache, contatore quota e flag di consenso non esiste il percorso server-side su cui costruirla, e il lancio MVP (spec §11: 'lancio pubblico coincide con fine fase 3') resta bloccato.
- Fix: Migration: `coach_insights(id, user_id fk cascade, session_id fk cascade null, period text, prompt_hash text, body jsonb, created_at)` RLS select own; `coach_quota(user_id pk, day date, calls int)`; `profiles.coach_consent_at timestamptz`. Edge Function `coach` (Deno): auth via JWT, verifica consenso + entitlement premium + quota giornaliera, costruisce prompt solo da metriche pseudonimizzate (mai username/email/lat-lon), chiama DeepSeek con timeout, salva in cache per (user, session, prompt_hash), restituisce il testo. Test Deno del prompt builder (assenza PII).

#### N95 · high · `docs/superpowers/specs/2026-08-03-kite-app-design.md:139`

**Premium senza backend: nessuna tabella entitlement, nessuna Edge Function di verifica JWS StoreKit 2, nessun client IAP (pubspec senza in_app_purchase)**

- Evidenza: Spec §9:139-140 definisce il premium; la decisione vincolante nel BRIEF sostituisce RevenueCat con 'validazione nostra'. Nessuna migration crea tabelle `subscriptions`/`entitlements`, nessuna Edge Function per App Store Server API / verifica JWS delle transazioni, nessuna colonna su `profiles` (core.sql:3-12) che indichi lo stato premium; `supabase/functions/` = solo `weather`.
- Scenario: Fase 3: il paywall StoreKit conclude l'acquisto sul device ma il server (e la futura `coach`) non ha alcuna fonte di verità per il gating; qualunque gate solo client è aggirabile e un ripristino acquisti su altro device non ha stato remoto.
- Fix: Migration `entitlements(user_id pk fk cascade, product_id text, original_transaction_id text unique, expires_at timestamptz, environment text, updated_at)` RLS select own, scrittura solo service_role; Edge Function `verify-purchase` che riceve il JWS signedTransaction da StoreKit 2, lo verifica con le root CA Apple, e fa upsert; Edge Function/endpoint per App Store Server Notifications V2 (rinnovi/rimborsi); RPC `has_premium()` security definer usata da `coach`.

#### C2 · high · `docs/superpowers/specs/2026-08-03-kite-app-design.md:163`

**Nessun URL pubblico di Privacy Policy e Support: campi obbligatori in App Store Connect (e requisito HealthKit dichiarato dalla spec §12) — nessuna pagina, dominio o riferimento in tutto il repo**

- Evidenza: Spec :163 «App Store: HealthKit richiede privacy policy e giustificazione d'uso». grep `https?://…(privacy|support|terms|legal|policy)` su lib, docs, DEPLOY.md, README.md, ios, android → 0 risultati; grep `privacy|support|terms|gdpr` in docs/notes, docs/superpowers/plans, DEPLOY.md → solo riferimenti a `UnsupportedSchemaError`. README.md è ancora il template Flutter (:1-17). L'unico URL esterno del progetto è l'IPA Store self-hosted (DEPLOY.md:13, scripts/deploy_adhoc.sh:26). Distinto da audit #76 (assenza di privacy policy/consenso IN-APP): qui manca l'artefatto ospitato richiesto dal form di submission e dal beta review TestFlight.
- Scenario: Compilazione della scheda App Store Connect: il campo «Privacy Policy URL» è obbligatorio per salvare la versione (e per TestFlight external testing); senza un URL raggiungibile la submission non parte. App Review verifica inoltre che le app HealthKit espongano la policy sia nella scheda sia in-app.
- Fix: Pubblicare una pagina statica (es. GitHub Pages sul repo o dominio proprio) con Privacy Policy (dati: posizione/traccia GPS, HealthKit workout, avatar, Sign in with Apple, Supabase eu-west-1, Open-Meteo, futuro DeepSeek con opt-in — cfr. idx 253) + pagina Support (email/ticket, cfr. idx 63) + Terms; salvare gli URL in DEPLOY.md e linkarli dal Profilo (audit #76).

#### N192 · medium · `.env.example:6`

**Credenziali service_role/DB esposte fuori repo (chat 2026-08-04) senza rotazione documentata; tool/db.sh:25-35 passa la password DB in argv e :19 esegue .env via source**

- Evidenza: .env.example:6-7 definisce SUPABASE_SERVICE_ROLE_KEY e SUPABASE_DB_PASSWORD; tool/db.sh:25 costruisce DB_URL con la password in chiaro e la passa come argomento a `supabase db push --db-url` (:32) e `psql` (:35) -> leggibile in ps e nella history; tool/db.sh:19 `source "$env_file"` esegue .env come shell (backlog docs/notes/fase1b-vincoli-da-review.md:51 lo riconosce). docs/notes/dev-setup.md:3-7 non documenta alcuna rotazione. La anon key JWT è hardcoded in .github/workflows/supabase-keepalive.yml:20 e cotta in ogni IPA via --dart-define-from-file (scripts/deploy_adhoc.sh:129): una rotazione del JWT secret invalida entrambe.
- Scenario: Chi ha accesso alla trascrizione della chat/log usa la service_role sul progetto live xwjmljzunlhhexthtsuf: bypass RLS totale (sessioni private, bucket tracks, profili) e accesso superuser al DB con la password.
- Fix: Subito: reset password DB dal dashboard (indipendente dal JWT). Poi migrare alle nuove API key Supabase (sb_publishable_/sb_secret_) così la secret si ruota senza toccare i client; aggiornare workflow keep-alive e rebuild; in tool/db.sh usare PGPASSWORD/.pgpass invece dell'URL in argv e parsare .env senza source; scrivere il runbook di rotazione in docs/notes/dev-setup.md.

#### N196 · medium · `.github/workflows/supabase-keepalive.yml:8`

**Keep-alive Supabase solo su GitHub schedule in repo pubblico: disabilitato automaticamente dopo 60gg senza push (ultimo push 2026-08-04 -> scadenza ~2026-10-03) e curl -f senza alert su errore**

- Evidenza: `gh repo view --json isPrivate,visibility` -> PUBLIC (origin git@github.com:Zeno995/kite.git); GitHub disabilita automaticamente gli scheduled workflow nei repo pubblici dopo 60 giorni senza attività; ultimo push su origin/develop datato 2026-08-04 (git log origin/develop), i commit 'bump: build 2/3' sono solo locali; cron `0 8 * * 1,4` (:9) con `curl -f` (:19) che su 4xx/5xx fallisce senza alcuna notifica oltre alla mail GitHub.
- Scenario: Nessun push entro inizio ottobre 2026 -> schedule disabilitata -> dopo 7 giorni Supabase mette in pausa il progetto -> login, feed, meteo e sync falliscono per tutti i tester (backend 'spento in silenzio', main.dart:21-30) finché qualcuno riattiva a mano.
- Fix: Spostare (o duplicare) il ping su un cron esterno già operato (n8n sull'host dell'IPA store) con alert su fallimento; nel workflow aggiungere un job che notifichi (issue/mail) su errore; documentare in DEPLOY.md il vincolo dei 60 giorni.

#### N136 · medium · `DEPLOY.md:1`

**Manca tutto il materiale di submission App Store: solo export Ad Hoc (nessun ExportOptions app-store-connect), niente review notes/demo video per il tracking che esiste solo via Apple Watch**

- Evidenza: DEPLOY.md:1-4 'Deploy Kite — Ad Hoc OTA'; unico export options `ios/ExportOptions-AdHoc.plist`; scripts/deploy_adhoc.sh esporta Ad Hoc. Il tracking esiste solo via watch (`MethodChannelWatchSync`, main.dart:33): senza Watch la Home/History restano vuote.
- Scenario: Reviewer senza Apple Watch abbinato non può generare sessioni → 'unable to review' o rifiuto 2.1 se mancano demo video e note; l'upload va fatto a mano da Xcode.
- Fix: Aggiungere `ios/ExportOptions-AppStore.plist` (method app-store-connect) e target nello script; preparare review notes (account Apple di test, spiegazione Watch), video demo della sessione watch→iPhone, screenshot iPhone 6.9"/6.5" e watch.

#### N233 · medium · `test/fixtures/synth.dart:10`

**Nessun golden dataset reale né fixture condivise Dart/Swift (spec §6:120, §10:144): synth.dart copre solo 1 Hz allineato al secondo, heading 90/270, virate 22.5°/s**

- Evidenza: test/fixtures contiene solo synth.dart (+ synth_test.dart): stacchi a `takeoffMs = w.tMs` con tMs multiplo di 1000 (synth.dart:70-72,54), heading solo 90/270 (:66,130), 1 Hz perfetto, virate a 22.5°/s (:95-99). I test Swift (JumpDetectorTests.swift:6-25, SessionRecorderTests.swift:53-71) usano stream sintetici propri, non condivisi col Dart. Spec §10: 'fixture GPX/IMU reali (golden dataset); algoritmo salti Swift con stesse fixture condivise'. I probe di questo audit (stacco a 10300 ms, atterraggio a 11900, virata 8°/s, jitter ±20°) falliscono tutti pur con 360 test verdi.
- Scenario: Ogni ritaratura delle soglie (thresholds.dart / WatchThresholds.swift) passa i test ma può peggiorare il comportamento su dati reali; la 'tolleranza dichiarata' non può essere misurata.
- Fix: Registrare sessioni reali Watch Ultra (JSONL da CrashSafeStore + payload) e versionarle in test/fixtures/golden/, caricate sia da flutter test sia dal package Swift (Resources); aggiungere subito fixture sintetiche con stacco/atterraggio a frazioni di secondo, virate lente e jitter di heading.

#### N2 · medium · `test/ui/feed_test.dart:119`

**Nessun test dei percorsi di errore di rete del feed: le fake non lanciano mai su fetchFeedPage/fetchBlockedUserIds, refresh e loadMore falliti non sono coperti**

- Evidenza: test/ui/feed_test.dart:119-135 `_FakeFeedApi.fetchFeedPage` e :175 `fetchBlockedUserIds` non hanno alcun flag throw (solo `throwOnReact` :181); idem test/data/feed_repository_test.dart:25. In lib/data/community/feed_providers.dart:85 `await ref.watch(blockedUserIdsProvider.future)` in build, :92-103 `refresh()` con `AsyncValue.loading()` e :107-127 `loadMore()` senza catch: nessun test esercita un'eccezione qui.
- Scenario: Un errore transitorio su blocked_users o sulla pagina feed lascia lo schermo in errore/loading (audit #8, #35, #59) e nessun test lo rileva; ogni futura regressione nel recovery passa verde.
- Fix: Aggiungere a _FakeFeedApi `Object? failNextFetchFeedPage`, `failNextFetchBlocked` e test: (a) build fallisce → UI mostra errore + retry, poi pull-to-refresh riesce; (b) refresh fallisce con lista già caricata → lista resta visibile + snackbar; (c) loadMore fallisce → `CARICA ALTRI` resta e mostra feedback; (d) `takeException()` isNull in tutti i casi.

#### N7 · medium · `test/ui/home_test.dart:62`

**Zero golden test e widget test quasi tutti a 800×600 senza text scaling: overflow e layout su iPhone reale invisibili**

- Evidenza: `grep matchesGoldenFile test/` → nessun risultato. `physicalSize` impostato solo in test/ui/jump_replay_test.dart:60 e test/ui/profile_paywall_test.dart:246; `textScaler`/`textScaleFactor` mai usati in test/. home_test.dart:62, history_test.dart:26, session_detail_test.dart:25, feed_test.dart:295 pumpano `MaterialApp(home: …)` alla surface di default (800×600 logici, più larga di un iPhone 390pt).
- Scenario: Overflow orizzontali reali (audit #77 hero jump card, #107 conditions row) non producono alcuna eccezione nei test perché la superficie è più larga del telefono; con Dynamic Type 1.3× l'app va in overflow e nessun test lo vede.
- Fix: Helper `pumpPhone(tester, widget, {double textScale = 1.0})` che imposta `tester.view.physicalSize = Size(390*3, 844*3)`, `devicePixelRatio = 3` e `MediaQuery(textScaler: TextScaler.linear(textScale))`; eseguire i test di Session detail/Feed/Home/Spot anche a 1.3× e asserire `tester.takeException() == null`. Aggiungere golden per i widget di foundation (MetricTile, GradeBadge, ForecastBars, hero card) con `flutter_test_config.dart` che carica Archivo/IBMPlexMono via `FontLoader` da assets/fonts/, `--update-goldens` in repo.

#### A85 · low · `.github/workflows/supabase-keepalive.yml:1`

**Nessuna CI esegue test o analyze: l'unico workflow e' il keep-alive Supabase**

- Evidenza: .github/workflows contiene solo supabase-keepalive.yml (trigger :7-10 schedule + workflow_dispatch, nessun push/pull_request, unico step curl :16-20). Nessun codemagic.yaml/.circleci/.gitlab-ci.yml/fastlane. Test esistenti non eseguiti da nessuna CI: 46 file test/**/*.dart (incluso il nuovo test/data/migration_v2_interrupted_test.dart), 8 file ios/KiteWatchCore/Tests/KiteWatchCoreTests/*.swift, supabase/functions/weather/lib_test.ts. ios/Runner.xcodeproj/xcshareddata/xcschemes/KiteWatch.xcscheme:30-31 `<Testables>` vuoto.
- Scenario: Un commit su develop rompe un lint o un test (es. metrics/jump_refiner) e nulla lo segnala: il branch resta apparentemente verde e la regressione arriva alla build TestFlight successiva. Con 47 file di test gia' scritti il costo di eseguirli in CI e' minimo e oggi il valore e' interamente affidato alla disciplina manuale.
- Fix: Aggiungere .github/workflows/ci.yml su push/pull_request: job ubuntu con subosito/flutter-action (versione 3.41.x pinnata) → `flutter pub get`, `flutter analyze --fatal-infos`, `flutter test`; job macos-latest → `swift test --package-path ios/KiteWatchCore`; job denoland/setup-deno → `deno test supabase/functions/weather/lib_test.ts`. Opzionale: popolare Testables dello scheme KiteWatch.

#### N206 · low · `DEPLOY.md:14`

**Repo pubblico: DEPLOY.md:13/:89 e scripts/deploy_adhoc.sh:26 esporranno al commit l'URL dell'IPA Store self-hosted e del suo pannello admin**

- Evidenza: DEPLOY.md:14 `https://n8n.srv1478214.hstgr.cloud/apps`, :78 URL del pannello admin; scripts/deploy_adhoc.sh:26 `IPA_STORE_URL`; repo GitHub PUBLIC (gh repo view). File oggi untracked ma destinati al commit.
- Scenario: Chiunque trova la pagina di login admin e la dashboard OTA con le build interne: bersaglio per credential stuffing e leak delle IPA di test.
- Fix: Spostare l'URL in `IPA_STORE_URL` nel .env delle credenziali (fuori repo), lasciare DEPLOY.md generico; in alternativa rendere privato il repo.

#### N17 · low · `analysis_options.yaml:18`

**Analyzer con soli lint di default (nessun strict-casts, unawaited_futures/discarded_futures) e nessun gate CI di analyze: Future scartati e cast su JSON remoto passano statisticamente**

- Evidenza: analysis_options.yaml:10 `include: package:flutter_lints/flutter.yaml`, :18-20 blocco `rules:` con sole righe commentate; nessuna sezione `analyzer: language:`. Gli audit #59 e #62 descrivono future non gestiti in feed_screen/post_detail; lib/ usa cast `as Map`/`as List` su risposte remote (leaderboard_providers.dart:106,120; spot_repository.dart:257).
- Scenario: Nuove chiamate fire-and-forget senza `unawaited`/catch e cast su JSON remoto passano `flutter analyze` con 0 issue e falliscono a runtime.
- Fix: In analysis_options.yaml: `analyzer: language: {strict-casts: true, strict-inference: true, strict-raw-types: true}` e `linter: rules: [unawaited_futures, discarded_futures, avoid_dynamic_calls, cancel_subscriptions, close_sinks, use_build_context_synchronously]`; annotare i punti intenzionali (main.dart:99 `_kickSync`) con `unawaited(...)`; gate CI `flutter analyze --fatal-infos`.

#### N203 · low · `pubspec.lock:1`

**Dipendenze patch/minor indietro (supabase_flutter 2.16.0->2.17.2 con gotrue/realtime/storage/postgrest, drift, image, go_router 17.5.0), build_daemon 4.1.3 ritirato nel lock, nessun dependabot.yml**

- Evidenza: `flutter pub outdated`: supabase_flutter 2.16.0->2.17.2 (gotrue 2.26.0->2.27.2, realtime_client 2.11.0->2.13.0, storage_client 2.6.0->2.8.0, postgrest 2.8.0->2.9.1), drift 2.34.3->2.34.4, image 4.9.1->4.9.2; major disponibili go_router 17.3.0->18.0.1 e flutter_riverpod 2.6.1->3.4.3; sign_in_with_apple 8.1.0->8.2.0 non risolvibile coi vincoli attuali; output: 'build_daemon 4.1.3 is retracted'; .github/ contiene solo workflows/.
- Scenario: Fix di auth refresh/riconnessione realtime nei client Supabase non arrivano; un pacchetto ritirato resta bloccato nel lock; nessuna notifica automatica di aggiornamenti.
- Fix: `flutter pub upgrade` per i patch risolvibili, `dart pub upgrade build_daemon`, aggiungere .github/dependabot.yml (package-ecosystem pub, weekly); pianificare a parte le migrazioni riverpod 3 e go_router 18.

#### N202 · low · `pubspec.yaml:21`

**Flutter SDK non pinnato in pubspec/.fvmrc: solo lower bound implicito (>=3.41.0) via pubspec.lock, nessun upper bound né check nel deploy**

- Evidenza: pubspec.yaml:21-22 `environment: sdk: ^3.11.5` senza vincolo `flutter:`; nessun .fvmrc/.tool-versions/.flutter-version (ls); build attuale con Flutter 3.41.7 (flutter --version); scripts/deploy_adhoc.sh non verifica la versione.
- Scenario: Altro Mac/CI con Flutter diverso -> engine/plugin diversi, Podfile.lock e Generated.xcconfig cambiano, IPA non riproducibile e comportamento watch-sync potenzialmente diverso.
- Fix: Aggiungere `flutter: ">=3.41.7 <3.42.0"` in environment, un .fvmrc (o .tool-versions) con 3.41.7 e un check `flutter --version` nel preflight di deploy.

#### N205 · low · `scripts/deploy_adhoc.sh:87`

**Preflight non controlla ExpirationDate dei profili Ad Hoc: profilo scaduto scoperto solo all'export dopo l'archive**

- Evidenza: find_adhoc_profile (:87-107) verifica application-identifier, ProvisionedDevices e get-task-allow ma non ExpirationDate (grep vuoto) mentre DEPLOY.md:15 annota scadenza a 12 mesi; :225 `git commit ... || true`; nessun `git tag` (git tag vuoto); :27 `CREDENTIALS_ENV="$HOME/Projects/Personal/ipa-store/credentials/.env"`.
- Scenario: Profilo scaduto -> preflight passa -> 20 minuti di archive -> export fallisce; commit fallito (hook/indice sporco) ignorato -> pubspec bumpato su disco ma non committato, la build caricata non è tracciabile a un commit.
- Fix: Confrontare `PlistBuddy Print :ExpirationDate` con la data corrente; rimuovere `|| true` e creare `git tag build/$NEW_BUILD`; rendere CREDENTIALS_ENV sovrascrivibile via variabile d'ambiente.

#### N123 · low · `scripts/deploy_adhoc.sh:97`

**Preflight non verifica che l'UDID del watch sia nei profili Ad Hoc: il caso documentato 'watch app assente sul quadrante senza errori' passa verde**

- Evidenza: deploy_adhoc.sh:97 verifica solo che `:ProvisionedDevices` esista; DEPLOY.md:52-56 e ExportOptions-AdHoc.plist:28-32 spiegano che servono DUE UDID (iPhone e Watch) in ENTRAMBI i profili e che l'assenza del watch è silente. Il conteggio dei device è già disponibile nel plist decodificato ma non viene usato.
- Scenario: Profilo creato con il solo iPhone: preflight verde, build e upload ok, l'app si installa sul telefono e la watch app non compare mai; nessun log lo dice.
- Fix: Contare le voci di ProvisionedDevices (`PlistBuddy -c 'Print :ProvisionedDevices'` | grep -c) e pretendere ≥ 2, o confrontare con un `WATCH_UDID` configurato in .env.

#### N204 · low · `scripts/deploy_adhoc.sh:123`

**Deploy con --no-upload produce una IPA con build N+1 senza bumpare pubspec: due IPA diverse con lo stesso CFBundleVersion**

- Evidenza: scripts/deploy_adhoc.sh:120-123 calcola NEW_BUILD, :128 `--build-number="$NEW_BUILD"`, ma il bump di pubspec.yaml avviene solo a :223 dopo l'upload; con --no-upload lo script esce a :178-182 senza bump.
- Scenario: Tester installa l'IPA --no-upload (build 4) via Xcode; il deploy reale successivo genera un'altra build 4 con codice diverso -> iOS/watchOS la considerano identica: la watch app non si aggiorna (proprio il difetto che :160-164 vuole evitare) e l'OTA può non reinstallare.
- Fix: Bumpare pubspec anche con --no-upload (commit solo dopo upload) oppure includere `git rev-parse --short HEAD` nel log e rifiutare --no-upload se esiste già un artefatto con lo stesso build number.

#### N119 · low · `scripts/deploy_adhoc.sh:200`

**Login IPA Store: credenziali interpolate nel JSON via heredoc non quotato senza escape (`"`, `\`, `$` rompono il body)**

- Evidenza: scripts/deploy_adhoc.sh:199-201 heredoc `{"email":"$IPA_STORE_EMAIL","password":"$IPA_STORE_PASSWORD"}` con espansione bash; nessun escaping. La riga 203 muore con «Login all'IPA Store fallito (HTTP 400)».
- Scenario: Password generata con caratteri `"` o `\` nel .env dello store: ogni deploy si ferma al login con un 400 che sembra un problema server.
- Fix: Costruire il body con `jq -n --arg e "$IPA_STORE_EMAIL" --arg p "$IPA_STORE_PASSWORD" '{email:$e,password:$p}'` (o python3 json.dumps) e passarlo su stdin.

#### N120 · low · `scripts/deploy_adhoc.sh:225`

**Commit 'bump' non path-limited e con `|| true`: file già in stage finiscono nel commit e un commit fallito passa come riuscito**

- Evidenza: scripts/deploy_adhoc.sh:225 `git add pubspec.yaml && git commit -q -m "bump: build $NEW_BUILD" || true` — stesso pattern che DEPLOY.md (sezione 'Perché non ipa-store/scripts/deploy.sh', punto 3) critica nell'altro script. Il commit include qualunque cosa fosse già in stage e avviene su qualsiasi branch. Inoltre con `--no-upload` (righe 178-182) l'IPA viene prodotta con NEW_BUILD ma pubspec non viene toccato: due IPA diverse possono uscire con lo stesso CFBundleVersion.
- Scenario: Sviluppatore con modifiche in stage lancia il deploy: il commit 'bump: build 5' porta con sé i file in stage; oppure un hook fa fallire il commit e lo script dichiara 'Fatto' con pubspec modificato ma non committato.
- Fix: `git commit -q -m ... -- pubspec.yaml` (path-limited) senza `|| true`, e pre-check `git diff --cached --quiet`; documentare che `--no-upload` riusa il build number o bumpare anche lì.

#### N116 · low · `test/data/migration_v2_interrupted_test.dart:115`

**Test migrazione interrotta: simula stato reso impossibile dalla transazione e non copre la finestra residua reale (sync_outbox già esistente + user_version=1); commento test da aggiornare**

- Evidenza: Il test fa `DROP TABLE sync_outbox` + `user_version = 1` (righe 115-116). Con la transazione di db.dart:120-147 i due passi sono atomici, quindi quello stato non può più verificarsi. La finestra che resta è drift engines.dart:557-562: commit della transazione → beforeOpen → crash prima di setSchemaVersion, cioè sessions v2 + sync_outbox esistente + user_version=1. Quel percorso dipende da `CREATE TABLE IF NOT EXISTS` (drift migration.dart:319) e dal fatto che alterTable ri-eseguito non copia le newColumns (migration.dart alterTable: 'New columns without a transformer have a default value, so we don't include them') — nessuno dei due è asserito.
- Scenario: Una futura versione di drift o una modifica al TableMigration (es. spostare una colonna da newColumns a columnTransformer) rompe la ri-esecuzione senza che alcun test lo segnali.
- Fix: Aggiungere un secondo test che dopo la prima apertura resetti SOLO `PRAGMA user_version = 1` lasciando sync_outbox, e verifichi riapertura, dati e versione 2.

#### N8 · low · `test/data/migration_v2_test.dart:8`

**Migrazioni Drift senza snapshot drift_dev/SchemaVerifier: DDL v1 duplicato a mano in due test, nessun confronto fresh-create vs migrato (rischio al bump v3)**

- Evidenza: migration_v2_test.dart:8-12 «Non usa gli helper generati di drift_dev schema-verification: costruisce a mano un DB in-memory con il DDL v1 (ricavato da git show 16614c6)»; stesso DDL duplicato in migration_v2_interrupted_test.dart:22-48. Nessuna directory drift_schemas/ (ls fallisce). db.dart:102 `schemaVersion => 2`, :106-148 onUpgrade solo `from < 2`.
- Scenario: La fase 3 (alert vento, export, premium) porterà v3: senza snapshot v2 il prossimo test di migrazione dovrà ricopiare a mano il DDL v2 (rischio di divergenza) e non esiste un test che verifichi che un DB creato da zero (onCreate) coincida con uno migrato v1→v2→v3.
- Fix: `dart run drift_dev schema dump lib/data/db.dart drift_schemas/drift_schema_v2.json` (e ricostruire v1 da 16614c6), `dart run drift_dev schema generate drift_schemas/ test/drift/generated/`; test con `SchemaVerifier(GeneratedHelper())`: `final db = KiteDb(await verifier.startAt(1)); await verifier.migrateAndValidate(db, 2);` più `schemaAt(2)` vs fresh create. Regola nel piano fase 3: ogni bump di schemaVersion aggiunge lo snapshot.

#### N18 · low · `test/data/supabase_env_test.dart:5`

**Il bootstrap con backend configurato (Supabase.initialize → supabaseClientProvider) non ha alcun test e la suite assume sempre env vuoto**

- Evidenza: supabase_env_test.dart:5-11 asserisce `SupabaseEnv.configured == false`; main.dart:23-30 `if (SupabaseEnv.configured) await Supabase.initialize(...)` e supabase_providers.dart:19-21 `SupabaseEnv.configured ? Supabase.instance.client : null` — `configured` deriva da `String.fromEnvironment` (supabase_env.dart:6-7), non overridabile: l'intero ramo online di main() e il fatto che `Supabase.instance` sia inizializzato prima dei provider non sono coperti. Lanciare `flutter test --dart-define-from-file=.env.app` fa fallire supabase_env_test e `supabaseClientProvider` in ogni widget test.
- Scenario: Un refactor che sposti `Supabase.initialize` dopo `runApp` o cambi il parametro (`publishableKey` vs `anonKey`) non viene rilevato: l'app release parte, `Supabase.instance` lancia e tutte le feature community risultano offline (cfr. #46).
- Fix: Rendere `SupabaseEnv` un oggetto iniettabile (`supabaseEnvProvider`) e `supabaseClientProvider` dipendente da esso; test unit: env fake configurato + `Supabase.initialize(url: 'http://localhost', anonKey: 'x', httpClient: MockClient)` → provider non null; rimuovere l'assert 'configured è false' o proteggerlo con `skip:` se define presente.

#### N14 · low · `test/data/sync_service_test.dart:49`

**FakeSyncApi non fedele al contratto: upsert sovrascrive invece di insert-or-ignore e replaceSessionGear è atomico; nessun test copre un fallimento all'ultimo step (replaceSessionGear)**

- Evidenza: sync_service_test.dart:49-54 `upsertSession` fa `sessions[s.id] = s` (overwrite) e :74-78 `replaceSessionGear` assegna la lista in un colpo; supabase_sync_api.dart:19-23 usa `ignoreDuplicates: true` (seconda upsert ignorata) e :47-56 esegue `delete` poi `insert` in due richieste separate (non atomiche, nessuna policy update su sessions/session_metrics per contratto sync_api.dart:9-13).
- Scenario: Un futuro cambiamento che faccia ripubblicare con dati diversi (es. visibilità cambiata prima del retry) passerebbe il test «no duplication» (sync_service_test.dart:260-313) ma sul server la seconda scrittura verrebbe ignorata; un fallimento fra delete e insert di session_gear lascia i link vuoti e nessun test lo modella.
- Fix: Rendere la fake fedele: `upsertSession` → `sessions.putIfAbsent(s.id, () => s)` (e idem metrics/gear); `replaceSessionGear` con hook `failAfterDelete` per simulare il gap; aggiungere test: retry dopo `upsertSession` riuscito con riga locale cambiata → il remoto mantiene il primo valore; failAfterDelete → l'entry viene ritentata e i link ripristinati.

#### N13 · low · `test/data/sync_service_test.dart:90`

**Assert debole: il payload gzip caricato su Storage non viene mai decodificato né verificato nei test del sync**

- Evidenza: sync_service_test.dart:23 `uploadedTracks` e :90 `uploadedTracks[path] = gzipBytes` sono l'unico uso: nessun `expect` legge `uploadedTracks`. In sync_service.dart:268 `gzip.encode(utf8.encode(row.trackJson))` e :270 upload: contenuto, versione traccia (`trackVersion` :312) e coerenza con `cleanedTrack` non sono asseriti.
- Scenario: Se `_publish` caricasse la traccia grezza invece di quella pulita, un buffer vuoto o JSON non decodificabile, tutti i test resterebbero verdi (verificano solo il path `user-1/<id>.json.gz`).
- Fix: Nel test happy path: `final bytes = fake.uploadedTracks['user-1/$id.json.gz']!; final json = jsonDecode(utf8.decode(gzip.decode(bytes))) as List; expect(json.length, analyzed.cleanedTrack.length); expect(json.first['tMs'], analyzed.cleanedTrack.first.tMs);` e verificare `fake.metrics[id]!.trackVersion == 1`.

#### N295 · low · `test/ui/home_test.dart:1`

**Nessun test di accessibilità: zero `meetsGuideline` (tap target/contrasto/label), zero pump con textScaler o MediaQuery**

- Evidenza: Grep in test/ di `meetsGuideline|androidTapTargetGuideline|iOSTapTargetGuideline|textContrastGuideline|labeledTapTargetGuideline|textScaler|MediaQuery|disableAnimations`: 0 risultati sui 16 file di test/ui (home_test.dart, history_test.dart, session_detail_test.dart, …); tokens_test.dart:17 verifica solo l'hex di `signal` light, non il rapporto di contrasto (che è 3.43–3.76:1).
- Scenario: Le regressioni di questa lente (chip a 28px, CTA a 3.4:1, overflow a 2x, toggle muti) passano tutti i 360 test verdi; ogni fix futuro può reintrodurle senza segnale.
- Fix: Aggiungere per ogni screen test `await expectLater(tester, meetsGuideline(iOSTapTargetGuideline)); … meetsGuideline(labeledTapTargetGuideline); … meetsGuideline(textContrastGuideline)` con `SemanticsHandle`, un test a `TextScaler.linear(2.0)` su 375×667 senza overflow, e in tokens_test un calcolo WCAG ≥4.5 per le coppie testo/fondo usate.
