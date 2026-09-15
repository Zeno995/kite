// Configurazioni di release che vivono fuori dal codice Dart: pbxproj,
// Info.plist, gradle, config.toml, ExportOptions, script del target watch.
// Nessun test di widget le tocca; se qualcuno le rimette com'erano, il
// difetto si manifesta in review settimane dopo. Qui si rompe subito.
//
// Ogni gruppo cita l'uid del difetto che protegge.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Nome del target watchOS, come in `tool/add_watch_target.rb`.
const String kWatchName = 'KiteWatch';

void main() {
  group('iPhone-only (N131)', () {
    final String pbxproj =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final String infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

    test('nessuna configurazione dichiara la famiglia iPad', () {
      expect(
        pbxproj.contains('TARGETED_DEVICE_FAMILY = "1,2"'),
        isFalse,
        reason: 'Su iPad WCSession.isSupported() è false (AppDelegate.swift:56): '
            'nessuna sessione può arrivare. Dichiararsi nativi iPad obbliga a '
            'screenshot 13" e a un layout che la ui-spec non ha.',
      );
    });

    test('le tre config di progetto iOS dichiarano la famiglia iPhone', () {
      final int iphone =
          RegExp(r'TARGETED_DEVICE_FAMILY = 1;').allMatches(pbxproj).length;
      expect(iphone, 3, reason: 'Debug, Release e Profile a livello di progetto');
    });

    test('i target watch restano sulla famiglia 4', () {
      final int watch =
          RegExp(r'TARGETED_DEVICE_FAMILY = 4;').allMatches(pbxproj).length;
      expect(
        watch,
        6,
        reason: 'KiteWatch e KiteWatchTests, ciascuno in Debug, Release e '
            'Profile (3 + 3): entrambi i target watchOS restano su family 4, '
            'non toccati dal restringimento a iPhone del target Runner.',
      );
    });

    test('Info.plist non dichiara più le orientazioni iPad', () {
      expect(infoPlist.contains('UISupportedInterfaceOrientations~ipad'), isFalse);
      expect(infoPlist.contains('UISupportedInterfaceOrientations'), isTrue,
          reason: 'le orientazioni iPhone restano');
    });

    test('Info.plist non dichiara UIRequiresFullScreen (chiave solo iPad)', () {
      expect(infoPlist.contains('UIRequiresFullScreen'), isFalse);
    });
  });

  group('Launch screen (N135)', () {
    final String storyboard =
        File('ios/Runner/Base.lproj/LaunchScreen.storyboard').readAsStringSync();

    test('lo storyboard non ha più il fondo bianco del template', () {
      expect(storyboard.contains('red="1" green="1" blue="1"'), isFalse,
          reason: 'in dark mode era un flash bianco prima della UI ink');
    });

    test('lo storyboard usa il named color adattivo LaunchBackground', () {
      expect(storyboard, contains('name="LaunchBackground"'));
      expect(storyboard, contains('<namedColor name="LaunchBackground">'));
    });

    test('il colorset esiste con una variante scura pari a bg.ink', () {
      final Map<String, dynamic> colorset = jsonDecode(
        File('ios/Runner/Assets.xcassets/LaunchBackground.colorset/Contents.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      final List<dynamic> colors = colorset['colors'] as List<dynamic>;
      expect(colors, hasLength(2), reason: 'any + dark');

      final Map<String, dynamic> dark = colors.firstWhere((dynamic c) =>
          ((c as Map<String, dynamic>)['appearances'] as List<dynamic>?) != null)
          as Map<String, dynamic>;
      final Map<String, dynamic> components =
          ((dark['color'] as Map<String, dynamic>)['components'])
              as Map<String, dynamic>;
      expect(components['red'], '0x0B');
      expect(components['green'], '0x0F');
      expect(components['blue'], '0x12');
    });

    test('il README del template non è più nell\'imageset', () {
      expect(
        File('ios/Runner/Assets.xcassets/LaunchImage.imageset/README.md')
            .existsSync(),
        isFalse,
      );
    });

    test('Android: lo splash non è più bianco fisso', () {
      for (final String path in <String>[
        'android/app/src/main/res/drawable/launch_background.xml',
        'android/app/src/main/res/drawable-v21/launch_background.xml',
      ]) {
        final String xml = File(path).readAsStringSync();
        expect(xml.contains('@android:color/white'), isFalse, reason: path);
        expect(xml, contains('@color/splash_background'), reason: path);
      }
    });

    test('Android 12+: splash di sistema con il marchio, non il logo Flutter', () {
      for (final String path in <String>[
        'android/app/src/main/res/values-v31/styles.xml',
        'android/app/src/main/res/values-night-v31/styles.xml',
      ]) {
        final String xml = File(path).readAsStringSync();
        expect(xml, contains('android:windowSplashScreenBackground'), reason: path);
        expect(xml, contains('@drawable/ic_launcher_foreground'), reason: path);
      }
    });

    test('splash_background è definito per chiaro e scuro', () {
      expect(File('android/app/src/main/res/values/colors.xml').readAsStringSync(),
          contains('name="splash_background"'));
      final String night = File('android/app/src/main/res/values-night/colors.xml')
          .readAsStringSync();
      expect(night, contains('name="splash_background"'));
      expect(night, contains('#0B0F12'));
    });
  });

  group('Firma release Android (A28, A86)', () {
    final String gradle =
        File('android/app/build.gradle.kts').readAsStringSync();

    test('la release non è più firmata con la debug keystore', () {
      expect(gradle.contains('signingConfigs.getByName("debug")'), isFalse,
          reason: 'Play Console rifiuta un bundle firmato in debug; un APK '
              'sideload così firmato è sovrascrivibile da chiunque.');
    });

    test('esiste una signingConfig "release" alimentata da key.properties', () {
      expect(gradle, contains('create("release")'));
      expect(gradle, contains('key.properties'));
      expect(gradle, contains('signingConfig = signingConfigs.getByName("release")'));
    });

    test('senza key.properties la build di release fallisce, non ricade su debug', () {
      expect(gradle, contains('gradle.taskGraph.whenReady'));
      expect(gradle, contains('GradleException'));
    });

    test('key.properties.example non contiene password né keystore nel repo', () {
      final String example =
          File('android/key.properties.example').readAsStringSync();
      expect(example, contains('storeFile='));
      expect(example, contains('keyAlias='));
      expect(RegExp(r'^storePassword=\s*$', multiLine: true).hasMatch(example),
          isTrue, reason: 'il campo va lasciato vuoto nel file di esempio');
      expect(RegExp(r'^keyPassword=\s*$', multiLine: true).hasMatch(example),
          isTrue);
      final String storeFile = RegExp(r'^storeFile=(.*)$', multiLine: true)
          .firstMatch(example)!
          .group(1)!;
      expect(storeFile.startsWith('/'), isTrue,
          reason: 'percorso assoluto fuori dall\'albero del repo');
      expect(storeFile.contains('/kite/android'), isFalse);
    });

    test('né key.properties né un keystore sono tracciati da git', () {
      final ProcessResult tracked = Process.runSync('git', <String>[
        'ls-files',
        'android/key.properties',
        '*.jks',
        '*.keystore',
      ]);
      expect((tracked.stdout as String).trim(), isEmpty,
          reason: 'il keystore di upload non entra mai nel repo');
    });

    test('lo script di generazione esiste, è eseguibile e non contiene segreti', () {
      final File script = File('scripts/android_release_keystore.sh');
      expect(script.existsSync(), isTrue);
      final String body = script.readAsStringSync();
      expect(body, contains('keytool'));
      expect(body.contains('storePassword=1234'), isFalse);
      final ProcessResult stat =
          Process.runSync('test', <String>['-x', script.path]);
      expect(stat.exitCode, 0, reason: 'chmod +x mancante');
    });

    test('le istruzioni esistono e citano il rischio di perdere il keystore', () {
      final String doc =
          File('docs/notes/android-release-signing.md').readAsStringSync();
      expect(doc.toLowerCase(), contains('backup'));
      expect(doc, contains('key.properties'));
    });
  });

  group('Provider Apple (N130)', () {
    final String config = File('supabase/config.toml').readAsStringSync();

    /// Il blocco `[auth.external.apple]` fino all'intestazione successiva.
    String appleSection() {
      final int start = config.indexOf('[auth.external.apple]');
      expect(start, isNot(-1), reason: 'sezione apple sparita da config.toml');
      final int next = config.indexOf('\n[', start + 1);
      return config.substring(start, next == -1 ? config.length : next);
    }

    test('il provider è abilitato nella config locale', () {
      expect(
        RegExp(r'^enabled = true$', multiLine: true).hasMatch(appleSection()),
        isTrue,
        reason: 'con enabled = false un supabase config push spegnerebbe il '
            'provider anche dopo averlo attivato a mano sul dashboard',
      );
    });

    test('il client id è il bundle id dell\'app host', () {
      expect(
        appleSection(),
        contains('client_id = "com.enzocorsiero.kite"'),
        reason: 'signInWithIdToken valida aud contro gli Authorized Client IDs',
      );
    });

    test('il secret resta una env(), mai in chiaro', () {
      expect(appleSection(),
          contains('secret = "env(SUPABASE_AUTH_EXTERNAL_APPLE_SECRET)"'));
      // multiLine: true è obbligatorio: senza, `^` ancora solo all'inizio di
      // appleSection(), che è sempre `[auth.external.apple]`, e l'asserzione
      // non potrebbe mai fallire. Con multiLine ogni riga del blocco viene
      // testata, quindi un `secret = "valore-in-chiaro"` rompe qui.
      expect(
        RegExp(r'^secret = "(?!env\()', multiLine: true)
            .hasMatch(appleSection()),
        isFalse,
        reason: 'nessuna riga secret = può avere un valore letterale',
      );
    });

    test('.env.example documenta la variabile richiesta da supabase start', () {
      final String example = File('.env.example').readAsStringSync();
      expect(example, contains('SUPABASE_AUTH_EXTERNAL_APPLE_SECRET='));
    });

    test('lo script di verifica esiste, è eseguibile e non contiene chiavi', () {
      final File script = File('scripts/check_apple_provider.sh');
      expect(script.existsSync(), isTrue);
      final String body = script.readAsStringSync();
      expect(body, contains('/auth/v1/settings'));
      expect(body, contains('external.apple'));
      expect(RegExp(r'eyJ[A-Za-z0-9_-]{20,}').hasMatch(body), isFalse,
          reason: 'la anon key si legge da .env.app, non si scrive nello script');
      expect(Process.runSync('test', <String>['-x', script.path]).exitCode, 0,
          reason: 'chmod +x mancante');
    });

    test('la nota operativa elenca i passi del dashboard', () {
      final String doc =
          File('docs/notes/apple-signin-setup.md').readAsStringSync();
      expect(doc, contains('Authorized Client IDs'));
      expect(doc, contains('com.enzocorsiero.kite'));
      expect(doc, contains('scripts/check_apple_provider.sh'));
    });
  });

  group('Deploy Ad Hoc — profili e host privati (N123, N205, N206)', () {
    final String script = File('scripts/deploy_adhoc.sh').readAsStringSync();

    test('il preflight legge scadenza e device dei profili', () {
      expect(script, contains('profile_days_left'),
          reason: 'un Ad Hoc scaduto emerge solo all\'export, dopo l\'archive');
      expect(script, contains('profile_has_device'));
      expect(script, contains('KITE_WATCH_UDID'),
          reason: 'senza il watch nel profilo la watch app non compare, in silenzio');
    });

    test('i segreti dello store non vivono nell\'ambiente della build', () {
      // Il comando, non le due volte che i commenti lo citano.
      final int build = RegExp(r'^flutter build ipa', multiLine: true)
          .firstMatch(script)!
          .start;
      final String beforeBuild = script.substring(0, build);
      expect(beforeBuild, contains('deploy_env_value KITE_WATCH_UDID'),
          reason: 'del file credenziali il preflight ha bisogno di una chiave '
              'sola: l\'UDID del watch');
      expect(beforeBuild, isNot(contains('load_deploy_env')),
          reason: 'caricare tutto il file nel preflight terrebbe '
              'IPA_STORE_PASSWORD viva per i venti minuti di archive, '
              'visibile a xcodebuild, alle pod e a sentry-cli');
      expect(script.indexOf('load_deploy_env IPA_STORE'), greaterThan(build),
          reason: 'le credenziali si leggono nella sezione di upload');
      expect(script, contains('unset IPA_STORE_EMAIL IPA_STORE_PASSWORD'),
          reason: 'dopo il login la sessione è nel cookie: le credenziali '
              'non servono più al resto dello script');
    });

    test('il .env della repo non entra nell\'ambiente della build', () {
      // Il difetto: lo script leggeva tutto .env e esportava ogni chiave nel
      // preflight. SUPABASE_SERVICE_ROLE_KEY e SUPABASE_DB_PASSWORD finivano
      // così nell'ambiente di xcodebuild e di ogni build phase — e le fasi
      // "Thin Binary"/"Run Script" stampano l'ambiente nel .xcactivitylog.
      final int build = RegExp(r'^flutter build ipa', multiLine: true)
          .firstMatch(script)!
          .start;
      expect(RegExp(r'^\s*export ', multiLine: true).hasMatch(script), isFalse,
          reason: 'una variabile esportata la vede ogni processo figlio della '
              'build; se serve a un comando, gliela si passa solo a lui');
      final RegExp load = RegExp(
          r'^load_env_file "\$ROOT/\.env" ([A-Z_ ]+?)( \|\| true)?$',
          multiLine: true);
      final Iterable<RegExpMatch> loads = load.allMatches(script);
      expect(loads.length, 1,
          reason: 'il .env della repo si legge una volta sola, a chiavi scelte');
      expect(loads.first.group(1), 'SENTRY_AUTH_TOKEN SENTRY_ORG SENTRY_PROJECT',
          reason: 'sono le uniche chiavi che servono allo script: le altre nel '
              'file sono la service role key e la password del database');
      expect(loads.first.start, greaterThan(build),
          reason: 'i dSYM si caricano a build finita: prima di allora quelle '
              'tre chiavi non servono a nessuno');
    });

    test('la libreria è sourcata, non copiata', () {
      expect(script, contains('scripts/lib/deploy_lib.sh'));
      expect(File('scripts/lib/deploy_lib.sh').existsSync(), isTrue);
    });

    test('nessun URL di infrastruttura privata hardcoded nello script', () {
      expect(RegExp(r'IPA_STORE_URL="https?://').hasMatch(script), isFalse,
          reason: 'l\'URL dello store vive nel file credenziali, fuori repo');
      expect(script, contains(r'${IPA_STORE_URL'));
      expect(script, contains('KITE_DEPLOY_ENV'),
          reason: 'il percorso delle credenziali deve essere sovrascrivibile');
    });

    test('nessun file tracciato nomina l\'host dello store OTA', () {
      // Il needle è spezzato in due letterali adiacenti (Dart li concatena a
      // compile time): così questo file non contiene la stringa che cerca e
      // non trova sé stesso.
      const String needle = 'srv1478214.hst' 'gr.cloud';
      final ProcessResult tracked = Process.runSync('git', <String>['ls-files']);
      final List<String> hits = <String>[];
      for (final String path in (tracked.stdout as String).split('\n')) {
        if (path.isEmpty) continue;
        final File file = File(path);
        if (!file.existsSync()) continue;
        String content;
        try {
          content = file.readAsStringSync();
        } on FileSystemException {
          continue; // binario (png, keystore): nessun URL da cercare qui
        }
        if (content.contains(needle)) hits.add(path);
      }
      expect(hits, isEmpty,
          reason: 'repo pubblico: l\'host dello store OTA e del suo pannello '
              'admin non vanno esposti — vivono nel file credenziali');
    });

    test('la suite bash della libreria di deploy passa', () {
      final ProcessResult res = Process.runSync(
        'bash',
        <String>['scripts/lib/deploy_lib_test.sh'],
      );
      expect(res.exitCode, 0, reason: '${res.stdout}\n${res.stderr}');
    }, skip: Platform.isMacOS ? null : 'PlistBuddy e date -j esistono solo su macOS');
  });

  group('Backup settimanale del database (review finale, finding 7)', () {
    final String workflow =
        File('.github/workflows/db-backup.yml').readAsStringSync();

    test('il dump passa dal pooler, non da db.<ref>.supabase.co', () {
      // `db.<ref>.supabase.co` risponde ormai solo in IPv6 e i runner
      // ubuntu-latest non hanno IPv6: il job moriva al primo step e l'unico
      // backup del progetto non è mai esistito. Stesso host di tool/db.sh.
      expect(workflow.contains('.supabase.co:5432'), isFalse,
          reason: 'l\'host diretto non è raggiungibile dal runner');
      expect(workflow, contains('pooler.supabase.com'));
      expect(workflow, contains(r'postgresql://postgres.${PROJECT_REF}@'),
          reason: 'sul pooler l\'utente è postgres.<ref>, non postgres');
      expect(workflow, contains(':5432/postgres'),
          reason: 'session mode: la transaction mode (6543) non regge pg_dump');
    });

    test('la password viaggia in PGPASSWORD, non nell\'URL', () {
      expect(workflow, contains(r'export PGPASSWORD="$SUPABASE_DB_PASSWORD"'));
      expect(workflow.contains(r'postgres:${SUPABASE_DB_PASSWORD}@'), isFalse,
          reason: 'nell\'URL un carattere come @ : / # spezza la stringa di '
              'connessione, e argv è leggibile in `ps`');
    });

    test('la regione del pooler ha un default esplicito ed è sovrascrivibile', () {
      expect(workflow, contains(r'${DB_HOST:-aws-0-${DB_REGION:-eu-west-1}.pooler.supabase.com}'),
          reason: 'la regione non si indovina: default eu-west-1 come '
              'tool/db.sh, con SUPABASE_DB_REGION/SUPABASE_DB_HOST a scavalco');
      expect(workflow, contains('manca la variabile di repo SUPABASE_PROJECT_REF'),
          reason: 'senza project ref l\'URL sarebbe malformato: meglio '
              'fermarsi con un messaggio che tentare la connessione');
    });
  });

  group('Deploy Ad Hoc — credenziali, bump e commit (N119, N120, N204)', () {
    final String script = File('scripts/deploy_adhoc.sh').readAsStringSync();
    final String lib = File('scripts/lib/deploy_lib.sh').readAsStringSync();

    test('il body del login non è più un heredoc interpolato', () {
      expect(script, contains('json_login_body'));
      expect(script.contains(r'{"email":"$IPA_STORE_EMAIL"'), isFalse,
          reason: 'una password con " \\ o \$ produceva un 400 che sembrava '
              'un problema del server');
      expect(lib, contains('jq -cn --arg email'));
    });

    test('nessun commit git protetto da || true', () {
      final Iterable<String> commitLines = script
          .split('\n')
          .where((String line) => line.contains('git commit'));
      expect(commitLines.where((String line) => line.contains('|| true')), isEmpty,
          reason: 'un commit fallito non deve passare per riuscito '
              '(gli || true legittimi su codesign restano)');
    });

    test('il commit del bump è path-limited e vive nella libreria', () {
      expect(script, contains('commit_bump'));
      expect(lib, contains('git commit -q -m "bump: build \$1" -- pubspec.yaml'),
          reason: 'senza il pathspec il commit porta con sé i file in stage');
    });

    test('--no-upload brucia il build number invece di riusarlo', () {
      final int start = script.indexOf(r'if ! $DO_UPLOAD; then');
      expect(start, isNot(-1));
      final String block = script.substring(start, script.indexOf('fi', start));
      expect(block, contains('set_pubspec_build'),
          reason: 'due IPA con lo stesso CFBundleVersion e codice diverso: la '
              'watch app non si aggiorna e l\'OTA può non reinstallare');
      expect(block.contains('commit_bump'), isFalse,
          reason: 'il commit resta legato a un upload riuscito');
    });
  });

  group('Pipeline App Store (N197)', () {
    test('ExportOptions App Store: method giusto e simboli caricati', () {
      final String plist =
          File('ios/ExportOptions-AppStore.plist').readAsStringSync();
      expect(plist, contains('<string>app-store-connect</string>'),
          reason: 'nome moderno di app-store (Xcode 15.3+), come '
              'release-testing lo è di ad-hoc');
      expect(
        RegExp(r'<key>uploadSymbols</key>\s*<true/>').hasMatch(plist),
        isTrue,
        reason: 'senza dSYM i crash di TestFlight arrivano non simbolicati',
      );
      expect(plist, contains('<string>25T7KR6CEZ</string>'));
      expect(plist.contains('release-testing'), isFalse);
    });

    test('lo script TestFlight esiste, è eseguibile e non contiene segreti', () {
      final File script = File('scripts/deploy_testflight.sh');
      expect(script.existsSync(), isTrue);
      final String body = script.readAsStringSync();
      expect(Process.runSync('test', <String>['-x', script.path]).exitCode, 0);
      expect(body, contains('ios/ExportOptions-AppStore.plist'));
      expect(body, contains('ASC_KEY_ID'));
      expect(RegExp(r'ASC_KEY_ID="?[0-9A-Z]{8,}').hasMatch(body), isFalse,
          reason: 'le chiavi vivono nel file credenziali, fuori repo');
    });

    test('il gate analyze+test precede l\'archive e non è aggirabile in silenzio', () {
      final String body = File('scripts/deploy_testflight.sh').readAsStringSync();
      // Le righe di commento non contano: l'intestazione dello script nomina
      // sia il gate sia l'archive, e cercare i letterali nel testo intero
      // resterebbe verde anche spostando il gate dopo `flutter build ipa`.
      final List<String> lines = body.split('\n');
      final List<String> commands = lines
          .where((String l) => !l.trimLeft().startsWith('#'))
          .toList(growable: false);
      int commandIndex(String cmd) =>
          commands.indexWhere((String l) => l.contains(cmd));

      final int analyze = commandIndex('flutter analyze');
      final int tests = commandIndex('flutter test');
      final int build = commandIndex('flutter build ipa');
      expect(analyze, isNot(-1), reason: 'nessun `flutter analyze` eseguito');
      expect(tests, isNot(-1), reason: 'nessun `flutter test` eseguito');
      expect(build, isNot(-1), reason: 'nessun `flutter build ipa` eseguito');
      expect(tests, greaterThan(analyze));
      expect(build, greaterThan(tests),
          reason: 'un build number caricato su App Store Connect non si riusa: '
              'il gate deve stare prima dell\'archive');
      // Il gate deve fermare lo script: `|| die`, mai `|| true` e mai un
      // comando lasciato senza conseguenze.
      final Iterable<String> gateLines = commands.where(
          (String l) => l.contains('flutter analyze') || l.contains('flutter test'));
      expect(gateLines.where((String l) => l.contains('|| true')), isEmpty);
      expect(gateLines.where((String l) => !l.contains('|| die')), isEmpty,
          reason: 'senza `|| die` il gate stampa e prosegue');
    });

    test('i due script condividono la verifica del pacchetto', () {
      final String lib = File('scripts/lib/deploy_lib.sh').readAsStringSync();
      expect(lib, contains('verify_bundle_plists'));
      expect(lib, contains('verify_bundle_entitlements'));
      for (final String path in <String>[
        'scripts/deploy_adhoc.sh',
        'scripts/deploy_testflight.sh',
      ]) {
        final String body = File(path).readAsStringSync();
        expect(body, contains('verify_bundle_plists'), reason: path);
        expect(body, contains('verify_bundle_entitlements'), reason: path);
      }
    });

    test('la guardia WKBackgroundModes (N118) vale anche sul percorso App Store',
        () {
      final String lib = File('scripts/lib/deploy_lib.sh').readAsStringSync();
      final String tool = File('tool/check_watch_plist.sh').readAsStringSync();
      // Una sola implementazione: la libreria. Il tool e verify_bundle_plists
      // la chiamano, quindi l'allow-list gira su entrambi i percorsi di deploy
      // — e proprio su quello App Store, dove un valore non documentato
      // diventa un "Invalid Info.plist value" alla validazione.
      expect(lib, contains('verify_watch_plist'));
      expect(lib, contains('WKBackgroundModes'));
      expect(tool, contains('verify_watch_plist'));
      expect(
        RegExp('Print :UIBackgroundModes').allMatches(lib + tool).length,
        1,
        reason: 'il controllo su UIBackgroundModes:location era duplicato '
            'verbatim fra libreria e tool',
      );
    });

    test('DEPLOY.md documenta entrambi i percorsi', () {
      final String doc = File('DEPLOY.md').readAsStringSync();
      expect(doc, contains('TestFlight'));
      expect(doc, contains('scripts/deploy_testflight.sh'));
    });
  });

  group('Generatore del target watch (N117)', () {
    final String pbxproj =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final String addTarget = File('tool/add_watch_target.rb').readAsStringSync();
    final String addEntitlements =
        File('tool/add_entitlements.rb').readAsStringSync();

    /// Le build settings della configurazione [configName] del target
    /// KiteWatch (riconosciuto dal bundle id della watch app).
    ///
    /// Il pbxproj non raggruppa le XCBuildConfiguration per target: quelle
    /// di KiteWatch, KiteWatchTests, Runner e del progetto sono interfogliate
    /// (lo riordina `xcodeproj` a ogni `proj.save`). Il blocco è quindi
    /// ancorato al commento univoco `/* configName */ = {` del record, non
    /// al primo `buildSettings = {` del file: senza l'ancora, un match non
    /// greedy che partisse da un record diverso scavalcherebbe altri blocchi
    /// (e i loro `name = ...;`) fino al primo `name = $configName;` di
    /// *qualunque* target. Il bundle id è confrontato per intero (con il
    /// `;` finale) per non confondere KiteWatch con KiteWatchTests, il cui
    /// bundle id lo contiene come prefisso.
    Map<String, String> watchSettings(String configName) {
      final RegExp block = RegExp(
        '/\\* $configName \\*/ = \\{\\s*isa = XCBuildConfiguration;'
        '(?:\\s*baseConfigurationReference[^;]*;)?\\s*buildSettings = '
        '\\{(.*?)\\};\\s*name = $configName;',
        dotAll: true,
      );
      for (final RegExpMatch match in block.allMatches(pbxproj)) {
        final String body = match.group(1)!;
        if (!body.contains(
            'PRODUCT_BUNDLE_IDENTIFIER = com.enzocorsiero.kite.watchkitapp;')) {
          continue;
        }
        final Map<String, String> settings = <String, String>{};
        for (final RegExpMatch line
            in RegExp(r'^\s*([A-Za-z_0-9]+) = (.*);$', multiLine: true)
                .allMatches(body)) {
          settings[line.group(1)!] = line.group(2)!;
        }
        return settings;
      }
      fail('nessuna config $configName del target KiteWatch nel pbxproj');
    }

    /// Le chiavi che i due generatori scrivono davvero.
    Set<String> generatedKeys() {
      final RegExp assignment = RegExp(r"\['([A-Za-z_0-9]+)'\] =");
      return <String>{
        for (final RegExpMatch m in assignment.allMatches(addTarget))
          m.group(1)!,
        for (final RegExpMatch m in assignment.allMatches(addEntitlements))
          m.group(1)!,
      };
    }

    // Unica chiave del target che nessuno script scrive per nome: la impone
    // `new_target(:application, WATCH_NAME, :watchos, DEPLOYMENT)`.
    const Set<String> derivate = <String>{'WATCHOS_DEPLOYMENT_TARGET'};

    test('i generatori coprono ogni build setting del target watch', () {
      final Set<String> attese = watchSettings('Release').keys.toSet()
        ..removeAll(derivate);
      expect(
        attese.difference(generatedKeys()),
        isEmpty,
        reason: 'rigenerare il target perderebbe queste chiavi: icona, team '
            'di firma e NSMotionUsageDescription (senza cui il primo Start '
            'crasha su CMAltimeter)',
      );
    });

    test('il deployment target del pbxproj coincide con la costante ruby', () {
      expect(watchSettings('Release')['WATCHOS_DEPLOYMENT_TARGET'], '10.0');
      expect(addTarget, contains("DEPLOYMENT = '10.0'"));
    });

    test('DEVELOPMENT_TEAM e VALIDATE_PRODUCT restano fuori dalla Debug', () {
      // Il pbxproj le ha solo in Release e Profile: uno script che le
      // scrivesse su tutte e tre le config farebbe divergere di nuovo.
      expect(watchSettings('Debug').containsKey('DEVELOPMENT_TEAM'), isFalse);
      expect(watchSettings('Debug').containsKey('VALIDATE_PRODUCT'), isFalse);
      expect(addTarget, contains("unless cfg.name == 'Debug'"));
    });

    test('il glob dei sorgenti è ricorsivo e prende tutti i .swift del watch', () {
      expect(addTarget.contains('$kWatchName}/*.swift'), isFalse,
          reason: 'glob non ricorsivo: 7 file su 9 restano fuori dal target');
      expect(addTarget, contains('**/*.swift'));
      final List<String> sources = Directory('ios/KiteWatch')
          .listSync(recursive: true)
          .whereType<File>()
          .map((File f) => f.path)
          .where((String p) => p.endsWith('.swift'))
          .toList();
      expect(sources.length, greaterThanOrEqualTo(9));
      expect(
        sources.where((String p) => p.split('/').length > 3).length,
        greaterThan(0),
        reason: 'Sensors/, Views/, Transfer/ esistono: il glob deve scenderci',
      );
    });

    test('Assets.xcassets entra nella Resources phase del watch', () {
      expect(addTarget, contains('resources_build_phase'));
      expect(addTarget, contains('Assets.xcassets'));
      expect(pbxproj, contains('Assets.xcassets in Resources'),
          reason: 'stato attuale del progetto, che lo script deve riprodurre');
    });

    test('il testo di NSMotionUsageDescription è identico nei due posti', () {
      final String plistText = RegExp(
        r'INFOPLIST_KEY_NSMotionUsageDescription = "([^"]+)";',
      ).firstMatch(pbxproj)!.group(1)!;
      expect(addEntitlements, contains(plistText),
          reason: 'una rigenerazione non deve cambiare il testo che l\'utente '
              'legge nel prompt di sistema');
    });
  });

  group('Nome app Android (N213)', () {
    final String manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    test('il manifest non dichiara più un label letterale', () {
      expect(manifest.contains('android:label="kite"'), isFalse,
          reason: 'launcher e Recenti mostravano "kite" minuscolo contro '
              'il "Kite" di CFBundleDisplayName su iOS');
      expect(RegExp(r'android:label="(?!@string/)').hasMatch(manifest), isFalse,
          reason: 'il nome dell\'app vive in res/values/strings.xml');
    });

    test('il manifest punta a @string/app_name', () {
      expect(manifest, contains('android:label="@string/app_name"'));
    });

    test('app_name è "Kite", identico al display name iOS', () {
      final String strings =
          File('android/app/src/main/res/values/strings.xml').readAsStringSync();
      final RegExpMatch? match =
          RegExp(r'<string name="app_name">([^<]*)</string>').firstMatch(strings);
      expect(match, isNotNull, reason: 'manca la risorsa app_name');
      expect(match!.group(1), 'Kite');

      // Stesso nome su entrambe le piattaforme: un marchio non si traduce,
      // quindi nessun values-it/strings.xml (IT ed EN direbbero "Kite").
      final String infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(
        RegExp(r'<key>CFBundleDisplayName</key>\s*<string>Kite</string>')
            .hasMatch(infoPlist),
        isTrue,
      );
    });
  });

  group('Auto Backup Android (N215)', () {
    final String manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    const String rulesPath =
        'android/app/src/main/res/xml/data_extraction_rules.xml';

    test('il backup su Google Drive è spento esplicitamente', () {
      expect(manifest, contains('android:allowBackup="false"'),
          reason: 'il default è true: senza questa riga il refresh token '
              'Supabase in shared_prefs e kite.sqlite finiscono su Drive');
    });

    test('il manifest dichiara le regole di estrazione dati', () {
      expect(manifest,
          contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
          reason: 'su Android 12+ il trasferimento device-to-device avviene '
              'anche con allowBackup="false": va governato qui');
      expect(File(rulesPath).existsSync(), isTrue);
    });

    test('cloud-backup e device-transfer escludono le credenziali', () {
      final String rules = File(rulesPath).readAsStringSync();
      for (final String section in <String>['cloud-backup', 'device-transfer']) {
        final String? body = RegExp('<$section>(.*?)</$section>', dotAll: true)
            .firstMatch(rules)
            ?.group(1);
        expect(body, isNotNull, reason: 'manca la sezione <$section>');
        // shared_prefs/FlutterSharedPreferences.xml — dove
        // SharedPreferencesLocalStorage scrive "sb-<host>-auth-token"
        // (supabase_flutter 2.16, supabase.dart:126-131).
        expect(body, contains('domain="sharedpref" path="FlutterSharedPreferences.xml"'),
            reason: '$section deve escludere il refresh token');
        // files/datastore/ — backend DataStore dello stesso plugin, usato
        // dal ramo SharedPreferencesAsync.
        expect(body, contains('domain="file" path="datastore"'),
            reason: '$section deve escludere anche il backend DataStore');
      }
    });

    test('il DB Drift non va nel cloud ma segue un trasferimento diretto', () {
      final String rules = File(rulesPath).readAsStringSync();
      final String cloud = RegExp('<cloud-backup>(.*?)</cloud-backup>', dotAll: true)
          .firstMatch(rules)!
          .group(1)!;
      final String transfer =
          RegExp('<device-transfer>(.*?)</device-transfer>', dotAll: true)
              .firstMatch(rules)!
              .group(1)!;
      // getApplicationDocumentsDirectory() su Android è
      // context.getDir("flutter", MODE_PRIVATE) -> app_flutter/, dove
      // drift_flutter mette kite.sqlite (trackJson compresi: quota 25 MB).
      expect(cloud, contains('domain="root" path="app_flutter"'));
      expect(transfer.contains('app_flutter'), isFalse,
          reason: 'le sessioni devono poter seguire l\'utente sul telefono '
              'nuovo: il trasferimento diretto non passa da un server');
    });

    test('nessuna variante di build riaccende il backup', () {
      for (final String path in <String>[
        'android/app/src/debug/AndroidManifest.xml',
        'android/app/src/profile/AndroidManifest.xml',
      ]) {
        expect(File(path).readAsStringSync().contains('allowBackup'), isFalse,
            reason: '$path non deve sovrascrivere la policy di main/');
      }
    });
  });
}
