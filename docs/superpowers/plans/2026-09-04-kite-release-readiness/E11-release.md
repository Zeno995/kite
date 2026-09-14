## E11 — Release engineering e preparazione App Store

Portare l'app dallo stato "compila e gira sul mio device" a "caricabile su App Store Connect da uno script riproducibile": famiglia device decisa, icone e launch screen veri generati da un vettore proprietario, firma Android con keystore reale, provider Apple attivo e verificabile sul progetto live, script di deploy Ad Hoc senza le sue cinque trappole, pipeline TestFlight/App Store con gate `analyze`+`test`, generatore del target watch riallineato al progetto, e in `docs/store` tutto il materiale di submission (scheda IT/EN, review notes, checklist, screenshot).

**Ordine e dipendenze:** E11.1 → E11.2 → E11.3 → E11.4 → E11.5 → E11.6 → E11.7 → E11.8 → E11.9 → E11.10 → E11.11.
E11.1 precede E11.2 perché la decisione iPhone-only determina quali taglie di icona il catalogo deve contenere (senza di essa il generatore produrrebbe anche le 5 taglie iPad, che poi andrebbero rimosse). E11.3 riusa il rasterizzatore creato in E11.2. E11.7 riusa `scripts/lib/deploy_lib.sh` creato in E11.6; E11.8 riusa entrambi. E11.11 produce gli screenshot che la scheda di E11.10 richiede.
Dipendenze da altri epic: **E0** (branch `feat/release-readiness`, working tree committato in E0.1 — `DEPLOY.md`, `scripts/deploy_adhoc.sh`, `ios/ExportOptions-AdHoc.plist`, `ios/KiteWatch/Assets.xcassets/` e il pbxproj modificato entrano in git lì, e tutto E11 li modifica; CI di E0.5, che deve eseguire anche i nuovi test in `test/tool/`). **E7** per la scheda store: la terminologia IT/EN di `docs/store` segue le stesse scelte degli ARB. **E9** per gli URL di privacy e termini citati nella scheda e nelle review notes. **E10** per i prezzi mostrati negli screenshot del paywall (finché E10 non è fatto il paywall ha il banner ANTEPRIMA e non va negli screenshot). **E12** consuma l'adaptive icon di E11.2 e la firma di E11.4 per il primo upload su Play Console. **E13** esegue i prerequisiti [UTENTE] elencati qui (Developer Portal, App Store Connect, dashboard Supabase, hosting dei testi legali).
Tutto E11 può girare in parallelo agli epic di prodotto: nessun task tocca `lib/` tranne E11.11 (che aggiunge solo `integration_test/`), quindi non entra in conflitto con E4/E5/E6.

**Difetti coperti**

- E11.1 — N131 app dichiarata nativa iPad (`TARGETED_DEVICE_FAMILY = "1,2"`) senza layout né screenshot iPad, e con `WCSession` inesistente su iPad.
- E11.2 — N33 icona iOS/watchOS/Android = placeholder Flutter (md5 identico al template); N212 nessuna adaptive icon Android e stesso placeholder su tutte e tre le piattaforme.
- E11.3 — N135 launch screen bianco del template con `LaunchImage` 1×1 trasparente: flash bianco prima della UI dark (più lo splash Android 12+ con il logo Flutter, seconda metà di N212).
- E11.4 — A28 e A86 (stesso fatto, due audit): build di release Android firmata con la debug keystore.
- E11.5 — N130 provider Apple disabilitato in `config.toml` e da attivare sul dashboard live: Sign in with Apple non funzionante.
- E11.6 — N123 preflight che non verifica l'UDID del watch nei profili; N205 preflight che ignora la scadenza dei profili; N206 URL dell'IPA Store e del suo pannello admin destinati a un repo pubblico.
- E11.7 — N119 credenziali interpolate in un heredoc senza escape; N120 commit `bump` non path-limited con `|| true`; N204 `--no-upload` che produce una IPA con un build number poi riusato.
- E11.8 — N197 nessuna pipeline scriptata TestFlight/App Store: solo export Ad Hoc, `uploadSymbols=false`, nessun gate `analyze`/`test`.
- E11.9 — N117 `tool/add_watch_target.rb` non allineato al pbxproj attuale (NSMotion, DEVELOPMENT_TEAM, Assets.xcassets, sorgenti nelle sottocartelle).
- E11.10 — N136 manca tutto il materiale di submission (nessun `ExportOptions` App Store — creato in E11.8 — nessuna scheda, nessuna review notes per un'app il cui tracking esiste solo via Apple Watch).
- E11.11 — nessun uid nuovo (completa N136 producendo gli screenshot che la scheda di E11.10 richiede).

Convenzioni comuni a tutti i task E11:

- I test di configurazione vivono in `test/tool/` (precedente: `test/tool/import_spots_test.dart`), girano con `flutter test` dalla root del repo e leggono i file reali con `dart:io`. Sono l'unico modo di far fallire subito un difetto che altrimenti si manifesta in review settimane dopo.
- Gli script bash nuovi stanno in `scripts/`, la logica pura testabile in `scripts/lib/deploy_lib.sh`, i test in `scripts/lib/deploy_lib_test.sh` (bash puro, nessuna dipendenza esterna, si esegue con `bash scripts/lib/deploy_lib_test.sh`).
- Nessun segreto e nessun URL di infrastruttura privata nei file committati: tutto ciò che identifica un host viene letto da `.env` o dal file credenziali fuori repo.
- Ogni azione che richiede un account (Developer Portal, App Store Connect, dashboard Supabase, hosting) è marcata **[UTENTE]** e non blocca né la compilazione né i test del task.

---

### Task E11.1: iPhone-only — `TARGETED_DEVICE_FAMILY = 1` e orientazioni iPad rimosse

**Chiude:** N131
**Files:**
- Modify: `ios/Runner.xcodeproj/project.pbxproj:666` (config di progetto `Profile`), `:831` (`Debug`), `:884` (`Release`) — `TARGETED_DEVICE_FAMILY = "1,2"` → `= 1`
- Modify: `ios/Runner/Info.plist:70-76` (blocco `UISupportedInterfaceOrientations~ipad`, da rimuovere)
- Create: `test/tool/release_config_test.dart`
- Test: `test/tool/release_config_test.dart`
**Interfaces:**
- Consumes: il pbxproj committato in E0.1 (che porta in git `SUPPORTED_PLATFORMS` e le versioni del target watch).
- Produces: `test/tool/release_config_test.dart` con il gruppo `iPhone-only (N131)`; i task E11.3, E11.4, E11.5, E11.8 e E11.9 aggiungono i loro gruppi a **questo stesso file**. Produce inoltre il vincolo su cui E11.2 costruisce il catalogo icone: solo idiom `iphone` + `ios-marketing`, nessuna taglia iPad (20@1x, 40@1x, 76@1x, 76@2x, 83.5@2x).

**Motivazione della scelta (iPhone-only, non layout iPad).** Il tracking di Kite esiste solo attraverso l'Apple Watch: `ios/Runner/AppDelegate.swift:56` istanzia la `WCSession` solo se `WCSession.isSupported()`, che su iPad è sempre `false` — su iPad nessuna sessione potrà mai arrivare e Home/History restano vuote per costruzione. La ui-spec disegna 17 schermate su una larghezza di riferimento di 402 pt e non contiene un solo layout tablet. Dichiararsi nativi iPad significa: screenshot 13" obbligatori in App Store Connect, un reviewer che apre l'app su iPad e trova un layout iPhone stirato senza modo di generare dati, e rischio di rifiuto 2.4.1/4.0. Con `TARGETED_DEVICE_FAMILY = 1` l'app resta comunque installabile su iPad in modalità "Designed for iPhone", senza chiedere screenshot iPad né promettere un'esperienza che non esiste. Se un giorno l'iPad diventa un obiettivo, si riapre da qui con layout e screenshot dedicati.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `test/tool/release_config_test.dart`:

```dart
// Configurazioni di release che vivono fuori dal codice Dart: pbxproj,
// Info.plist, gradle, config.toml, ExportOptions, script del target watch.
// Nessun test di widget le tocca; se qualcuno le rimette com'erano, il
// difetto si manifesta in review settimane dopo. Qui si rompe subito.
//
// Ogni gruppo cita l'uid del difetto che protegge.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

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

    test('il target watch resta sulla famiglia 4', () {
      final int watch =
          RegExp(r'TARGETED_DEVICE_FAMILY = 4;').allMatches(pbxproj).length;
      expect(watch, 3, reason: 'KiteWatch in Debug, Release e Profile');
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
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/release_config_test.dart
```

Attesi 3 fallimenti su 5: `nessuna configurazione dichiara la famiglia iPad` (`Expected: false / Actual: <true>`), `le tre config di progetto iOS dichiarano la famiglia iPhone` (`Expected: <3> / Actual: <0>`), `Info.plist non dichiara più le orientazioni iPad` (`Expected: false / Actual: <true>`).

- [ ] **Step 3: Implementazione minima**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
/usr/bin/sed -i '' 's/TARGETED_DEVICE_FAMILY = "1,2";/TARGETED_DEVICE_FAMILY = 1;/g' \
  ios/Runner.xcodeproj/project.pbxproj
grep -n 'TARGETED_DEVICE_FAMILY' ios/Runner.xcodeproj/project.pbxproj
```

Poi in `ios/Runner/Info.plist` elimina il blocco alle righe 70-76:

```xml
	<key>UISupportedInterfaceOrientations~ipad</key>
	<array>
		<string>UIInterfaceOrientationPortrait</string>
		<string>UIInterfaceOrientationPortraitUpsideDown</string>
		<string>UIInterfaceOrientationLandscapeLeft</string>
		<string>UIInterfaceOrientationLandscapeRight</string>
	</array>
```

così che il file finisca con:

```xml
	<key>UISupportedInterfaceOrientations</key>
	<array>
		<string>UIInterfaceOrientationPortrait</string>
		<string>UIInterfaceOrientationLandscapeLeft</string>
		<string>UIInterfaceOrientationLandscapeRight</string>
	</array>
</dict>
</plist>
```

(Il lock in portrait dell'app Flutter è un difetto diverso, N216, chiuso in E6.4: qui si tocca solo la famiglia di device.)

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/release_config_test.dart      # 5 test verdi
plutil -lint ios/Runner/Info.plist                   # "OK"
xcodebuild -project ios/Runner.xcodeproj -target Runner -configuration Release \
  -showBuildSettings 2>/dev/null | grep TARGETED_DEVICE_FAMILY
```

L'ultimo comando deve stampare `TARGETED_DEVICE_FAMILY = 1`.

- [ ] **Step 5: Commit**

```bash
git add ios/Runner.xcodeproj/project.pbxproj ios/Runner/Info.plist test/tool/release_config_test.dart
git commit -m "$(cat <<'EOF'
fix(ios): restringi l'app a iPhone (TARGETED_DEVICE_FAMILY = 1)

Su iPad WCSession.isSupported() è false: nessuna sessione dal watch può
arrivare e Home/History restano vuote per costruzione. Dichiararsi nativi
iPad obbligava a screenshot 13" e a un layout che la ui-spec non ha.
L'app resta installabile su iPad in "Designed for iPhone".

Chiude: N131

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E11.2: Marchio Kite vettoriale e generatore delle icone (iOS, watchOS, Android)

**Chiude:** N33, N212
**Files:**
- Create: `docs/design/brand/kite_mark.svg` (vettore sorgente, unico posto in cui la geometria del marchio è scritta a mano)
- Create: `tool/src/icon_painter.dart` (rasterizzatore puro, senza Flutter)
- Create: `tool/gen_app_icons.dart` (script che scrive tutti i cataloghi)
- Modify (rigenerati): `ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json` e i 10 PNG iPhone; **eliminati** `Icon-App-20x20@1x.png`, `Icon-App-40x40@1x.png`, `Icon-App-76x76@1x.png`, `Icon-App-76x76@2x.png`, `Icon-App-83.5x83.5@2x.png` (taglie iPad, non più dichiarate dopo E11.1)
- Modify (rigenerato): `ios/KiteWatch/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`
- Modify (rigenerati): `android/app/src/main/res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png`
- Create: `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml`, `android/app/src/main/res/drawable/ic_launcher_foreground.xml`, `android/app/src/main/res/drawable/ic_launcher_monochrome.xml`, `android/app/src/main/res/values/colors.xml`
- Create: `test/tool/icon_painter_test.dart`, `test/tool/app_icons_test.dart`
- Test: `test/tool/icon_painter_test.dart`, `test/tool/app_icons_test.dart`
**Interfaces:**
- Consumes: `package:image` (già dipendenza, `image: ^4.9.1` in `pubspec.yaml:50`), `package:crypto` (`pubspec.yaml:48`) nei test; i token colore di `lib/ui/foundation/tokens.dart:125` (`bgInk` dark `#0B0F12`), `:134` (`signal` dark `#FFC24B`), `:146` (`bgInk` light `#F2F5F4`), `:155` (`signal` light `#B87500`), qui ricopiati come costanti perché `tool/` non importa `lib/ui`.
- Produces:
  - `tool/src/icon_painter.dart`: `img.Image paintKiteMark({required int size, required int fg, int? bg, bool circleBackground = false, double markFraction = 0.62, double bridleAlpha = 0.4})`; costanti `kSignalDark = 0xFFC24B`, `kSignalLight = 0xB87500`, `kInkDark = 0x0B0F12`, `kInkLight = 0xF2F5F4`; `List<int> kiteMarkPngBytes({...})`.
  - `tool/gen_app_icons.dart`: eseguibile `dart run tool/gen_app_icons.dart`, idempotente (riscrive gli stessi byte).
  - E11.3 riusa `paintKiteMark` per le LaunchImage; E12 riusa `mipmap-anydpi-v26/ic_launcher.xml` e `drawable/ic_launcher_monochrome.xml` (icona temata Android 13+).

**Perché un rasterizzatore proprio e non `flutter_launcher_icons`.** Il marchio della ui-spec §04 è fatto di sole rette (rombo + croce): rasterizzarlo analiticamente sono trenta righe di matematica, deterministe e testabili pixel per pixel, mentre aggiungere un package significherebbe comunque partire da un PNG 1024 disegnato altrove (che nessun test può verificare) e accettare i suoi default sulle adaptive icon. Con il generatore in repo, l'icona è riproducibile da chiunque con `dart run` e il test dimostra che non è più il placeholder Flutter.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `docs/design/brand/kite_mark.svg` — è il riferimento leggibile del marchio, citato dal test di tracciabilità:

```xml
<!-- Marchio Kite — ui-spec §04 "Kite logo mark".
     Path 1: canopy (rombo) in signal amber, tratto 1.6.
     Path 2: briglie (croce interna) in amber al 40%, tratto 1.
     Sorgente di verità della geometria: tool/src/icon_painter.dart la
     riproduce in forma parametrica per tutte le taglie del catalogo. -->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 28 28" width="28" height="28">
  <path d="M14 2 L25 14 L14 26 L3 14 Z" fill="none" stroke="#FFC24B" stroke-width="1.6" stroke-linejoin="miter"/>
  <path d="M14 2 L14 26 M3 14 L25 14" stroke="#FFC24B" stroke-opacity="0.4" stroke-width="1"/>
</svg>
```

Crea `test/tool/icon_painter_test.dart`:

```dart
// Rasterizzatore del marchio: geometria e canali, verificati pixel per
// pixel. Nessun file su disco viene toccato qui (quello è
// test/tool/app_icons_test.dart): questi test descrivono la funzione pura.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../tool/src/icon_painter.dart';

void main() {
  group('paintKiteMark — geometria', () {
    const int size = 256;
    final img.Image icon =
        paintKiteMark(size: size, fg: kSignalDark, bg: kInkDark);

    // Coordinate derivate dagli stessi parametri del painter, così il test
    // resta valido se markFraction cambia.
    final double c = (size - 1) / 2;
    final double r = 0.62 * size / 2;

    test('immagine quadrata della taglia richiesta', () {
      expect(icon.width, size);
      expect(icon.height, size);
    });

    test('con sfondo opaco non ha canale alpha (App Store rifiuta l\'alpha)', () {
      expect(icon.numChannels, 3);
    });

    test('gli angoli sono bg.ink', () {
      final img.Pixel p = icon.getPixel(0, 0);
      expect(p.r.round(), 0x0B);
      expect(p.g.round(), 0x0F);
      expect(p.b.round(), 0x12);
    });

    test('il vertice destro del rombo è amber pieno', () {
      final img.Pixel p = icon.getPixel((c + r).round(), c.round());
      expect(p.r.round(), greaterThan(0xE0));
      expect(p.g.round(), greaterThan(0x90));
      expect(p.b.round(), lessThan(0x90));
    });

    test('il centro è sull\'incrocio delle briglie: amber al 40% su ink', () {
      final img.Pixel p = icon.getPixel(c.round(), c.round());
      // 0x0B + (0xFF - 0x0B) * 0.4 ≈ 0x6C
      expect(p.r.round(), inInclusiveRange(0x58, 0x80));
      expect(p.r.round(), lessThan(0xE0), reason: 'non è tratto pieno');
      expect(p.r.round(), greaterThan(0x30), reason: 'non è sfondo nudo');
    });

    test('un punto interno lontano da rombo e briglie resta sfondo', () {
      final img.Pixel p =
          icon.getPixel((c + r * 0.5).round(), (c + r * 0.2).round());
      expect(p.r.round(), 0x0B);
      expect(p.g.round(), 0x0F);
      expect(p.b.round(), 0x12);
    });

    test('un punto esterno al rombo resta sfondo', () {
      final img.Pixel p =
          icon.getPixel((c + r * 0.9).round(), (c + r * 0.9).round());
      expect(p.r.round(), 0x0B);
    });
  });

  group('paintKiteMark — varianti', () {
    test('senza sfondo il canale alpha esiste e gli angoli sono trasparenti', () {
      final img.Image icon = paintKiteMark(size: 128, fg: kSignalDark);
      expect(icon.numChannels, 4);
      expect(icon.getPixel(0, 0).a.round(), 0);
      final double c = (128 - 1) / 2;
      final double r = 0.62 * 128 / 2;
      expect(icon.getPixel((c + r).round(), c.round()).a.round(),
          greaterThan(0xE0));
    });

    test('sfondo circolare: angoli trasparenti, centro opaco', () {
      final img.Image icon = paintKiteMark(
          size: 192, fg: kSignalDark, bg: kInkDark, circleBackground: true);
      expect(icon.numChannels, 4);
      expect(icon.getPixel(2, 2).a.round(), 0);
      expect(icon.getPixel(96, 20).a.round(), greaterThan(0xE0));
    });

    test('marchio chiaro: amber scuro su ink chiaro, per il tema light', () {
      final img.Image icon =
          paintKiteMark(size: 64, fg: kSignalLight, bg: kInkLight);
      expect(icon.getPixel(0, 0).r.round(), 0xF2);
      final double c = (64 - 1) / 2;
      final double r = 0.62 * 64 / 2;
      expect(icon.getPixel((c + r).round(), c.round()).r.round(),
          inInclusiveRange(0x90, 0xC8));
    });

    test('taglie piccole restano leggibili: il tratto è almeno 1 px', () {
      final img.Image icon =
          paintKiteMark(size: 29, fg: kSignalDark, bg: kInkDark);
      final double c = (29 - 1) / 2;
      final double r = 0.62 * 29 / 2;
      expect(icon.getPixel((c + r).round(), c.round()).r.round(),
          greaterThan(0x60));
    });

    test('è deterministico: due chiamate danno gli stessi byte', () {
      final List<int> a = kiteMarkPngBytes(size: 64, fg: kSignalDark, bg: kInkDark);
      final List<int> b = kiteMarkPngBytes(size: 64, fg: kSignalDark, bg: kInkDark);
      expect(a, b);
    });
  });

  group('tracciabilità con il vettore sorgente', () {
    test('kite_mark.svg documenta gli stessi due path e lo stesso amber', () {
      final String svg =
          File('docs/design/brand/kite_mark.svg').readAsStringSync();
      expect(svg, contains('M14 2 L25 14 L14 26 L3 14 Z'));
      expect(svg, contains('M14 2 L14 26 M3 14 L25 14'));
      expect(svg, contains('#FFC24B'));
      expect(kSignalDark, 0xFFC24B);
    });
  });
}
```

Crea `test/tool/app_icons_test.dart`:

```dart
// I file di icona effettivamente su disco. Il difetto che questi test
// impediscono di tornare (N33/N212) è esattamente questo: i PNG del
// template Flutter, con il loro md5 noto, che passano ogni build e fanno
// rifiutare la submission per placeholder artwork (App Store 2.3.8/4.0).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// md5 dei placeholder del template Flutter, misurati sul repo il 2026-09-05.
const String kFlutterIosTemplateMd5 = 'c785f8932297af4acd5f5ccb7630f01c';
const String kFlutterAndroidXxxhdpiTemplateMd5 = '57838d52c318faff743130c3fcfae0c6';

String _md5(String path) => md5.convert(File(path).readAsBytesSync()).toString();

img.Image _decode(String path) {
  final img.Image? decoded = img.decodePng(File(path).readAsBytesSync());
  expect(decoded, isNotNull, reason: '$path non è un PNG valido');
  return decoded!;
}

void main() {
  group('AppIcon iOS (N33)', () {
    const String dir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final Map<String, dynamic> contents = jsonDecode(
      File('$dir/Contents.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final List<dynamic> images = contents['images'] as List<dynamic>;

    test('nessun idiom iPad nel catalogo (l\'app è iPhone-only, N131)', () {
      expect(images.map((dynamic e) => (e as Map<String, dynamic>)['idiom']).toSet(),
          {'iphone', 'ios-marketing'});
    });

    test('ogni voce del catalogo ha un file della taglia dichiarata', () {
      for (final dynamic entry in images) {
        final Map<String, dynamic> e = entry as Map<String, dynamic>;
        final String filename = e['filename'] as String;
        final double base = double.parse((e['size'] as String).split('x').first);
        final int scale = int.parse((e['scale'] as String).replaceAll('x', ''));
        final int px = (base * scale).round();
        final img.Image icon = _decode('$dir/$filename');
        expect(icon.width, px, reason: filename);
        expect(icon.height, px, reason: filename);
      }
    });

    test('le taglie iPad non sono più su disco', () {
      for (final String stale in <String>[
        'Icon-App-20x20@1x.png',
        'Icon-App-40x40@1x.png',
        'Icon-App-76x76@1x.png',
        'Icon-App-76x76@2x.png',
        'Icon-App-83.5x83.5@2x.png',
      ]) {
        expect(File('$dir/$stale').existsSync(), isFalse, reason: stale);
      }
    });

    test('l\'icona 1024 non è il placeholder Flutter', () {
      expect(_md5('$dir/Icon-App-1024x1024@1x.png'),
          isNot(kFlutterIosTemplateMd5));
    });

    test('l\'icona 1024 non ha canale alpha (ITMS-90717)', () {
      expect(_decode('$dir/Icon-App-1024x1024@1x.png').numChannels, 3);
    });
  });

  group('AppIcon watchOS (N33)', () {
    const String path =
        'ios/KiteWatch/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png';

    test('è 1024×1024, opaca e non è il placeholder Flutter', () {
      final img.Image icon = _decode(path);
      expect(icon.width, 1024);
      expect(icon.height, 1024);
      expect(icon.numChannels, 3);
      expect(_md5(path), isNot(kFlutterIosTemplateMd5));
    });
  });

  group('Icona Android (N212)', () {
    const String res = 'android/app/src/main/res';
    const Map<String, int> densities = <String, int>{
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    };

    test('i mipmap legacy hanno la taglia giusta e non sono il template', () {
      densities.forEach((String density, int px) {
        final String path = '$res/mipmap-$density/ic_launcher.png';
        final img.Image icon = _decode(path);
        expect(icon.width, px, reason: density);
        expect(icon.height, px, reason: density);
      });
      expect(_md5('$res/mipmap-xxxhdpi/ic_launcher.png'),
          isNot(kFlutterAndroidXxxhdpiTemplateMd5));
    });

    test('esiste l\'adaptive icon con foreground, background e monochrome', () {
      final String xml =
          File('$res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync();
      expect(xml, contains('<adaptive-icon'));
      expect(xml, contains('@color/ic_launcher_background'));
      expect(xml, contains('@drawable/ic_launcher_foreground'));
      expect(xml, contains('@drawable/ic_launcher_monochrome'),
          reason: 'icona temata Android 13+');
    });

    test('il foreground vettoriale sta nella safe zone 66/108 dp', () {
      final String xml =
          File('$res/drawable/ic_launcher_foreground.xml').readAsStringSync();
      expect(xml, contains('android:viewportWidth="108"'));
      expect(xml, contains('android:viewportHeight="108"'));
      // Il rombo non deve uscire dai 21 dp di margine per lato.
      final Iterable<RegExpMatch> coords =
          RegExp(r'[ML](\d+(?:\.\d+)?),(\d+(?:\.\d+)?)').allMatches(xml);
      expect(coords, isNotEmpty);
      for (final RegExpMatch m in coords) {
        for (final String v in <String>[m.group(1)!, m.group(2)!]) {
          expect(double.parse(v), inInclusiveRange(21, 87));
        }
      }
    });

    test('il colore di sfondo dell\'adaptive icon è bg.ink', () {
      final String colors =
          File('$res/values/colors.xml').readAsStringSync();
      expect(colors, contains('name="ic_launcher_background"'));
      expect(colors, contains('#0B0F12'));
    });
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/icon_painter_test.dart test/tool/app_icons_test.dart
```

Attesi: `icon_painter_test.dart` non compila (`Error: Couldn't resolve the package 'tool/src/icon_painter.dart'` — il file non esiste); `app_icons_test.dart` fallisce con `Cannot open file, path = 'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml'` e, sui due md5, `Expected: not 'c785f8932297af4acd5f5ccb7630f01c'`.

- [ ] **Step 3: Implementazione minima**

Crea `tool/src/icon_painter.dart`:

```dart
// Rasterizzatore del marchio Kite (docs/design/brand/kite_mark.svg,
// ui-spec §04): rombo amber a tratto pieno + croce di briglie al 40%.
//
// Analitico invece che via SVG: il marchio è fatto di sole rette, quindi la
// copertura di ogni pixel si calcola dalla distanza al bordo e il risultato
// è identico byte per byte a ogni esecuzione — condizione per poterlo
// verificare in un test e rigenerarlo senza diff spurii.
//
// Nessun import da lib/: i colori sono ricopiati dai token
// (lib/ui/foundation/tokens.dart:125, :134, :146, :155) e il test di
// tracciabilità in test/tool/icon_painter_test.dart li tiene allineati.
import 'dart:math' as math;

import 'package:image/image.dart' as img;

/// `signal` dark — ui-spec §1.1, tokens.dart:134.
const int kSignalDark = 0xFFC24B;

/// `signal` light — tokens.dart:155 (marchio su fondo chiaro).
const int kSignalLight = 0xB87500;

/// `bg.ink` dark — tokens.dart:125.
const int kInkDark = 0x0B0F12;

/// `bg.ink` light — tokens.dart:146.
const int kInkLight = 0xF2F5F4;

/// Rapporto fra la diagonale del rombo e il lato dell'icona.
const double kDefaultMarkFraction = 0.62;

/// Tratto del canopy rispetto alla semi-diagonale: 1.6/11 nel viewBox 28
/// del vettore sorgente.
const double _strokeOverRadius = 1.6 / 11;

/// Le briglie sono a tratto 1 dove il canopy è 1.6.
const double _bridleOverStroke = 1.0 / 1.6;

int _r(int rgb) => (rgb >> 16) & 0xFF;
int _g(int rgb) => (rgb >> 8) & 0xFF;
int _b(int rgb) => rgb & 0xFF;

/// Copertura antialiasata di un tratto di semi-spessore [halfWidth] a
/// distanza [d] dal suo asse: rampa lineare di 1 px, come farebbe un
/// rasterizzatore vettoriale.
double _coverage(double d, double halfWidth) {
  final double v = halfWidth + 0.5 - d;
  if (v <= 0) return 0;
  if (v >= 1) return 1;
  return v;
}

/// Disegna il marchio centrato su un quadrato di lato [size].
///
/// [fg] e [bg] sono `0xRRGGBB`. Con [bg] `null` lo sfondo è trasparente e
/// l'immagine ha 4 canali; con [bg] opaco l'immagine ne ha 3 — l'icona
/// marketing 1024 di App Store non può contenere alpha (ITMS-90717).
/// Con [circleBackground] lo sfondo è un disco (icone legacy Android, che
/// il launcher non maschera).
img.Image paintKiteMark({
  required int size,
  required int fg,
  int? bg,
  bool circleBackground = false,
  double markFraction = kDefaultMarkFraction,
  double bridleAlpha = 0.4,
}) {
  final bool needsAlpha = bg == null || circleBackground;
  final img.Image out =
      img.Image(width: size, height: size, numChannels: needsAlpha ? 4 : 3);

  final double c = (size - 1) / 2;
  final double radius = markFraction * size / 2;
  final double strokeHalf = radius * _strokeOverRadius / 2;
  final double bridleHalf = strokeHalf * _bridleOverStroke;
  final double discRadius = size / 2 - 0.5;

  final int fr = _r(fg), fgG = _g(fg), fb = _b(fg);
  final int br = bg == null ? 0 : _r(bg);
  final int bgG = bg == null ? 0 : _g(bg);
  final int bb = bg == null ? 0 : _b(bg);

  for (int y = 0; y < size; y++) {
    for (int x = 0; x < size; x++) {
      final double dx = (x - c).abs();
      final double dy = (y - c).abs();

      // Rombo |dx| + |dy| = radius: per un rombo a 45° la distanza
      // euclidea dal bordo è la differenza L1 divisa per √2.
      final double dDiamond = ((dx + dy) - radius).abs() / math.sqrt2;
      final double aCanopy = _coverage(dDiamond, strokeHalf);

      // Briglie: segmento verticale e orizzontale, troncati al rombo.
      final double oy = dy - radius;
      final double dVert = oy <= 0 ? dx : math.sqrt(dx * dx + oy * oy);
      final double ox = dx - radius;
      final double dHorz = ox <= 0 ? dy : math.sqrt(dy * dy + ox * ox);
      final double aBridle =
          _coverage(math.min(dVert, dHorz), bridleHalf) * bridleAlpha;

      // Stesso colore per canopy e briglie: basta comporre le due coperture.
      final double a = aCanopy + aBridle * (1 - aCanopy);

      if (bg == null) {
        out.setPixelRgba(x, y, fr, fgG, fb, (a * 255).round());
        continue;
      }

      final int mr = (fr * a + br * (1 - a)).round();
      final int mg = (fgG * a + bgG * (1 - a)).round();
      final int mb = (fb * a + bb * (1 - a)).round();

      if (!circleBackground) {
        out.setPixelRgb(x, y, mr, mg, mb);
        continue;
      }

      final double dCenter =
          math.sqrt((x - c) * (x - c) + (y - c) * (y - c));
      final double disc = _coverage(dCenter - discRadius + 0.5, 0.5);
      out.setPixelRgba(x, y, mr, mg, mb, (disc * 255).round());
    }
  }
  return out;
}

/// Il PNG codificato, per scriverlo su disco o confrontarlo in un test.
List<int> kiteMarkPngBytes({
  required int size,
  required int fg,
  int? bg,
  bool circleBackground = false,
  double markFraction = kDefaultMarkFraction,
}) =>
    img.encodePng(paintKiteMark(
      size: size,
      fg: fg,
      bg: bg,
      circleBackground: circleBackground,
      markFraction: markFraction,
    ));
```

Crea `tool/gen_app_icons.dart`:

```dart
// Genera tutte le icone dell'app dal marchio di tool/src/icon_painter.dart.
//
// Uso: dart run tool/gen_app_icons.dart   (dalla root del repo)
//
// Idempotente: riscrive gli stessi byte. Va rieseguito solo se cambia il
// marchio; i file prodotti sono committati, così la build non dipende da
// questo script.
import 'dart:convert';
import 'dart:io';

import 'src/icon_painter.dart';

/// Catalogo iPhone-only (E11.1): idiom `iphone` + `ios-marketing`.
const List<(String size, String scale, int px)> _iosIcons =
    <(String, String, int)>[
  ('20x20', '2x', 40),
  ('20x20', '3x', 60),
  ('29x29', '1x', 29),
  ('29x29', '2x', 58),
  ('29x29', '3x', 87),
  ('40x40', '2x', 80),
  ('40x40', '3x', 120),
  ('60x60', '2x', 120),
  ('60x60', '3x', 180),
];

const Map<String, int> _androidDensities = <String, int>{
  'mdpi': 48,
  'hdpi': 72,
  'xhdpi': 96,
  'xxhdpi': 144,
  'xxxhdpi': 192,
};

const List<String> _staleIpadIcons = <String>[
  'Icon-App-20x20@1x.png',
  'Icon-App-40x40@1x.png',
  'Icon-App-76x76@1x.png',
  'Icon-App-76x76@2x.png',
  'Icon-App-83.5x83.5@2x.png',
];

void _write(String path, List<int> bytes) {
  final File f = File(path);
  f.parent.createSync(recursive: true);
  f.writeAsBytesSync(bytes);
  stdout.writeln('  ${f.path} (${bytes.length} B)');
}

void main() {
  if (!Directory('ios/Runner.xcodeproj').existsSync()) {
    stderr.writeln('Eseguire dalla root del repo.');
    exitCode = 1;
    return;
  }

  stdout.writeln('iOS AppIcon');
  const String iosDir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
  final List<Map<String, String>> entries = <Map<String, String>>[];
  for (final (String size, String scale, int px) icon in _iosIcons) {
    final String filename =
        'Icon-App-${icon.$1}@${icon.$2}.png';
    _write('$iosDir/$filename',
        kiteMarkPngBytes(size: icon.$3, fg: kSignalDark, bg: kInkDark));
    entries.add(<String, String>{
      'size': icon.$1,
      'idiom': 'iphone',
      'filename': filename,
      'scale': icon.$2,
    });
  }
  _write('$iosDir/Icon-App-1024x1024@1x.png',
      kiteMarkPngBytes(size: 1024, fg: kSignalDark, bg: kInkDark));
  entries.add(<String, String>{
    'size': '1024x1024',
    'idiom': 'ios-marketing',
    'filename': 'Icon-App-1024x1024@1x.png',
    'scale': '1x',
  });
  for (final String stale in _staleIpadIcons) {
    final File f = File('$iosDir/$stale');
    if (f.existsSync()) {
      f.deleteSync();
      stdout.writeln('  rimosso (taglia iPad): ${f.path}');
    }
  }
  _write(
    '$iosDir/Contents.json',
    utf8.encode(const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
          'images': entries,
          'info': <String, dynamic>{'version': 1, 'author': 'kite'},
        }) +
        '\n'),
  );

  stdout.writeln('watchOS AppIcon');
  _write('ios/KiteWatch/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png',
      kiteMarkPngBytes(size: 1024, fg: kSignalDark, bg: kInkDark));

  stdout.writeln('Android mipmap (legacy, API < 26)');
  _androidDensities.forEach((String density, int px) {
    _write(
      'android/app/src/main/res/mipmap-$density/ic_launcher.png',
      kiteMarkPngBytes(
        size: px,
        fg: kSignalDark,
        bg: kInkDark,
        circleBackground: true,
        // Nel disco il rombo va rimpicciolito per non toccare il bordo.
        markFraction: 0.52,
      ),
    );
  });

  stdout.writeln('Fatto.');
}
```

Crea i tre file XML Android. `android/app/src/main/res/drawable/ic_launcher_foreground.xml` — il marchio riscalato dal viewBox 28 al canvas 108 dell'adaptive icon, dentro la safe zone di 66 dp (fattore 66/28 ≈ 2.357, centro 54):

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- Marchio Kite (docs/design/brand/kite_mark.svg) sul canvas 108×108 delle
     adaptive icon: il rombo sta nella safe zone di 66 dp (margine 21 dp per
     lato), così nessuna maschera del launcher ne taglia le punte. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:pathData="M54,26 L80,54 L54,82 L28,54 Z"
        android:strokeColor="#FFC24B"
        android:strokeWidth="3.8"
        android:strokeLineJoin="miter" />
    <path
        android:pathData="M54,26 L54,82 M28,54 L80,54"
        android:strokeColor="#FFC24B"
        android:strokeAlpha="0.4"
        android:strokeWidth="2.4" />
</vector>
```

`android/app/src/main/res/drawable/ic_launcher_monochrome.xml` (icona temata Android 13+: stessa geometria, tinta applicata dal sistema):

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- Variante monocromatica per le icone temate (Android 13+): il sistema
     ricolora, quindi il tratto è pieno e senza il 40% delle briglie. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108"
    android:tint="#FFFFFF">
    <path
        android:pathData="M54,26 L80,54 L54,82 L28,54 Z"
        android:strokeColor="#FFFFFF"
        android:strokeWidth="3.8"
        android:strokeLineJoin="miter" />
    <path
        android:pathData="M54,26 L54,82 M28,54 L80,54"
        android:strokeColor="#FFFFFF"
        android:strokeWidth="2.4" />
</vector>
```

`android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
```

`android/app/src/main/res/values/colors.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- Colori usati fuori da Flutter (icona, splash di sistema). Restano
     allineati ai token di lib/ui/foundation/tokens.dart. -->
<resources>
    <color name="ic_launcher_background">#0B0F12</color>
</resources>
```

Genera i PNG:

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
dart run tool/gen_app_icons.dart
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/icon_painter_test.dart test/tool/app_icons_test.dart
flutter analyze                       # 0 issue
md5 -q ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png
md5 -q android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png
dart run tool/gen_app_icons.dart && git diff --stat   # idempotenza: nessun diff
```

I due md5 devono essere diversi da `c785f8932297af4acd5f5ccb7630f01c` e da `57838d52c318faff743130c3fcfae0c6`. Tutti i test verdi (12 in `icon_painter_test.dart`, 9 in `app_icons_test.dart`).

Verifica visiva (non automatizzabile, si fa a occhio una volta sola):

```bash
open ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png
open android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png
```

- [ ] **Step 5: Commit**

```bash
git add docs/design/brand/kite_mark.svg tool/src/icon_painter.dart tool/gen_app_icons.dart \
  ios/Runner/Assets.xcassets/AppIcon.appiconset ios/KiteWatch/Assets.xcassets \
  android/app/src/main/res/mipmap-mdpi android/app/src/main/res/mipmap-hdpi \
  android/app/src/main/res/mipmap-xhdpi android/app/src/main/res/mipmap-xxhdpi \
  android/app/src/main/res/mipmap-xxxhdpi android/app/src/main/res/mipmap-anydpi-v26 \
  android/app/src/main/res/drawable/ic_launcher_foreground.xml \
  android/app/src/main/res/drawable/ic_launcher_monochrome.xml \
  android/app/src/main/res/values/colors.xml \
  test/tool/icon_painter_test.dart test/tool/app_icons_test.dart
git commit -m "$(cat <<'EOF'
feat(brand): icone vere per iOS, watchOS e Android dal marchio Kite

Rasterizzatore proprietario (tool/src/icon_painter.dart) che disegna il
rombo + briglie della ui-spec §04 a qualunque taglia, e generatore che
scrive il catalogo iPhone (10 taglie + marketing 1024 senza alpha), la
1024 del watch, i mipmap legacy Android e l'adaptive icon con variante
monocromatica. I PNG del template Flutter, che avrebbero fatto rifiutare
la submission per placeholder artwork, non esistono più.

Chiude: N33, N212

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E11.3: Launch screen e splash coerenti col tema (iOS + Android 12+)

**Chiude:** N135
**Files:**
- Modify: `tool/gen_app_icons.dart` (nuova sezione: LaunchImage iOS in variante chiara e scura)
- Create: `ios/Runner/Assets.xcassets/LaunchBackground.colorset/Contents.json`
- Modify: `ios/Runner/Assets.xcassets/LaunchImage.imageset/Contents.json` e i 3 PNG (`LaunchImage.png`, `@2x`, `@3x`, oggi 68 byte di grigio trasparente 1×1) + 3 nuovi file per l'aspetto scuro; **eliminato** `ios/Runner/Assets.xcassets/LaunchImage.imageset/README.md` (residuo del template)
- Modify: `ios/Runner/Base.lproj/LaunchScreen.storyboard:22` (`backgroundColor` bianco fisso → named color) e `:34-36` (blocco `resources`)
- Modify: `android/app/src/main/res/drawable/launch_background.xml:4`, `android/app/src/main/res/drawable-v21/launch_background.xml:4`
- Modify: `android/app/src/main/res/values/colors.xml` (aggiunta `splash_background`)
- Create: `android/app/src/main/res/values-night/colors.xml`, `android/app/src/main/res/values-v31/styles.xml`, `android/app/src/main/res/values-night-v31/styles.xml`
- Modify: `test/tool/release_config_test.dart` (nuovo gruppo `Launch screen (N135)`)
- Test: `test/tool/release_config_test.dart`, `test/tool/app_icons_test.dart` (nuovo gruppo `LaunchImage`)
**Interfaces:**
- Consumes: `paintKiteMark(...)` / `kiteMarkPngBytes(...)` e le costanti `kSignalDark`, `kSignalLight`, `kInkDark`, `kInkLight` di `tool/src/icon_painter.dart` (E11.2); `@drawable/ic_launcher_foreground` e `@color/ic_launcher_background` (E11.2).
- Produces: named color `LaunchBackground` nell'asset catalog di Runner (usato solo dallo storyboard); `@color/splash_background` in `values/colors.xml` e `values-night/colors.xml`.

L'app gira con `themeMode: ThemeMode.system` (`lib/main.dart:107-109`), quindi il launch screen deve seguire l'apparenza di sistema come fa la UI: fondo `bg.ink` scuro `#0B0F12` in dark, `#F2F5F4` in light, marchio `signal` `#FFC24B` in dark e `#B87500` in light (gli stessi token, stessi rapporti di contrasto della UI). Con il bianco fisso di oggi l'utente in dark mode vede un secondo di schermo bianco vuoto prima della UI nera.

- [ ] **Step 1: Scrivi il test che fallisce**

Aggiungi in coda a `test/tool/release_config_test.dart`, dentro `main()`:

```dart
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
```

e in testa al file aggiungi l'import mancante:

```dart
import 'dart:convert';
```

Aggiungi in coda a `test/tool/app_icons_test.dart`, dentro `main()`:

```dart
  group('LaunchImage (N135)', () {
    const String dir = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
    final Map<String, dynamic> contents =
        jsonDecode(File('$dir/Contents.json').readAsStringSync())
            as Map<String, dynamic>;
    final List<dynamic> images = contents['images'] as List<dynamic>;

    test('sei voci: tre scale × due apparenze', () {
      expect(images, hasLength(6));
      final int dark = images
          .where((dynamic e) =>
              ((e as Map<String, dynamic>)['appearances'] as List<dynamic>?) != null)
          .length;
      expect(dark, 3);
    });

    test('ogni file esiste, ha il canale alpha e la taglia della sua scala', () {
      for (final dynamic entry in images) {
        final Map<String, dynamic> e = entry as Map<String, dynamic>;
        final String filename = e['filename'] as String;
        final int scale = int.parse((e['scale'] as String).replaceAll('x', ''));
        final img.Image image = _decode('$dir/$filename');
        expect(image.width, 96 * scale, reason: filename);
        expect(image.numChannels, 4, reason: '$filename: il marchio è ritagliato');
        expect(image.getPixel(0, 0).a.round(), 0, reason: filename);
      }
    });

    test('non sono più i placeholder 1×1 da 68 byte', () {
      for (final dynamic entry in images) {
        final String filename =
            (entry as Map<String, dynamic>)['filename'] as String;
        expect(File('$dir/$filename').lengthSync(), greaterThan(200),
            reason: filename);
      }
    });
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/release_config_test.dart test/tool/app_icons_test.dart
```

Attesi: `lo storyboard non ha più il fondo bianco del template` → `Expected: false / Actual: <true>`; `il colorset esiste…` e i gruppi Android → `PathNotFoundException: Cannot open file, path = '.../LaunchBackground.colorset/Contents.json'`; in `app_icons_test.dart` → `Expected: <6> / Actual: <3>`.

- [ ] **Step 3: Implementazione minima**

In `tool/gen_app_icons.dart`, prima di `stdout.writeln('Fatto.');`, aggiungi:

```dart
  stdout.writeln('iOS LaunchImage (marchio ritagliato, fondo dal colorset)');
  const String launchDir = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
  final List<Map<String, dynamic>> launchEntries = <Map<String, dynamic>>[];
  for (final int scale in <int>[1, 2, 3]) {
    final String suffix = scale == 1 ? '' : '@${scale}x';
    // Chiaro: amber scuro (signal light) — leggibile su #F2F5F4.
    _write('$launchDir/LaunchImage$suffix.png',
        kiteMarkPngBytes(size: 96 * scale, fg: kSignalLight));
    launchEntries.add(<String, dynamic>{
      'idiom': 'universal',
      'filename': 'LaunchImage$suffix.png',
      'scale': '${scale}x',
    });
    // Scuro: signal amber, lo stesso della UI.
    _write('$launchDir/LaunchImage-Dark$suffix.png',
        kiteMarkPngBytes(size: 96 * scale, fg: kSignalDark));
    launchEntries.add(<String, dynamic>{
      'idiom': 'universal',
      'appearances': <Map<String, String>>[
        <String, String>{'appearance': 'luminosity', 'value': 'dark'},
      ],
      'filename': 'LaunchImage-Dark$suffix.png',
      'scale': '${scale}x',
    });
  }
  _write(
    '$launchDir/Contents.json',
    utf8.encode(const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
          'images': launchEntries,
          'info': <String, dynamic>{'version': 1, 'author': 'kite'},
        }) +
        '\n'),
  );
  final File launchReadme = File('$launchDir/README.md');
  if (launchReadme.existsSync()) {
    launchReadme.deleteSync();
    stdout.writeln('  rimosso (residuo del template): ${launchReadme.path}');
  }
```

Crea `ios/Runner/Assets.xcassets/LaunchBackground.colorset/Contents.json`:

```json
{
  "colors" : [
    {
      "color" : {
        "color-space" : "srgb",
        "components" : {
          "alpha" : "1.000",
          "blue" : "0xF4",
          "green" : "0xF5",
          "red" : "0xF2"
        }
      },
      "idiom" : "universal"
    },
    {
      "appearances" : [
        {
          "appearance" : "luminosity",
          "value" : "dark"
        }
      ],
      "color" : {
        "color-space" : "srgb",
        "components" : {
          "alpha" : "1.000",
          "blue" : "0x12",
          "green" : "0x0F",
          "red" : "0x0B"
        }
      },
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "kite",
    "version" : 1
  }
}
```

In `ios/Runner/Base.lproj/LaunchScreen.storyboard` sostituisci la riga 22:

```xml
                        <color key="backgroundColor" red="1" green="1" blue="1" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>
```

con:

```xml
                        <color key="backgroundColor" name="LaunchBackground"/>
```

e il blocco `resources` (righe 34-36):

```xml
    <resources>
        <image name="LaunchImage" width="168" height="185"/>
    </resources>
```

con:

```xml
    <resources>
        <image name="LaunchImage" width="96" height="96"/>
        <namedColor name="LaunchBackground">
            <color red="0.94901960784313721" green="0.96078431372549022" blue="0.95686274509803926" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>
        </namedColor>
    </resources>
```

Android — `android/app/src/main/res/drawable/launch_background.xml` e `drawable-v21/launch_background.xml` diventano entrambi:

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- Fondo dello splash prima che Flutter disegni il primo frame: segue il
     tema di sistema tramite values/ e values-night/ (bg.ink). -->
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item android:drawable="@color/splash_background" />
</layer-list>
```

`android/app/src/main/res/values/colors.xml` (estende il file creato in E11.2):

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- Colori usati fuori da Flutter (icona, splash di sistema). Restano
     allineati ai token di lib/ui/foundation/tokens.dart. -->
<resources>
    <color name="ic_launcher_background">#0B0F12</color>
    <color name="splash_background">#F2F5F4</color>
</resources>
```

`android/app/src/main/res/values-night/colors.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="splash_background">#0B0F12</color>
</resources>
```

`android/app/src/main/res/values-v31/styles.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- Android 12+ disegna lo splash da sé e ignora windowBackground: senza
     queste chiavi mostra l'icona dell'app (che fino a E11.2 era il logo
     Flutter) su fondo di sistema. -->
<resources>
    <style name="LaunchTheme" parent="@android:style/Theme.Light.NoTitleBar">
        <item name="android:windowSplashScreenBackground">@color/splash_background</item>
        <item name="android:windowSplashScreenAnimatedIcon">@drawable/ic_launcher_foreground</item>
        <item name="android:windowSplashScreenIconBackgroundColor">@color/ic_launcher_background</item>
        <item name="android:windowBackground">@drawable/launch_background</item>
    </style>
    <style name="NormalTheme" parent="@android:style/Theme.Light.NoTitleBar">
        <item name="android:windowBackground">?android:colorBackground</item>
    </style>
</resources>
```

`android/app/src/main/res/values-night-v31/styles.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <style name="LaunchTheme" parent="@android:style/Theme.Black.NoTitleBar">
        <item name="android:windowSplashScreenBackground">@color/splash_background</item>
        <item name="android:windowSplashScreenAnimatedIcon">@drawable/ic_launcher_foreground</item>
        <item name="android:windowSplashScreenIconBackgroundColor">@color/ic_launcher_background</item>
        <item name="android:windowBackground">@drawable/launch_background</item>
    </style>
    <style name="NormalTheme" parent="@android:style/Theme.Black.NoTitleBar">
        <item name="android:windowBackground">?android:colorBackground</item>
    </style>
</resources>
```

Rigenera le immagini:

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
dart run tool/gen_app_icons.dart
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/release_config_test.dart test/tool/app_icons_test.dart
flutter analyze
plutil -lint ios/Runner/Assets.xcassets/LaunchBackground.colorset/Contents.json
```

Tutti verdi. Verifica sul simulatore (una volta, a occhio: il flash bianco non è verificabile da un test):

```bash
flutter run --dart-define-from-file=.env.app -d "iPhone 16 Pro"
# Impostazioni → Aspetto → Scuro, poi rilancia: all'avvio fondo ink e marchio amber
```

- [ ] **Step 5: Commit**

```bash
git add tool/gen_app_icons.dart ios/Runner/Assets.xcassets ios/Runner/Base.lproj/LaunchScreen.storyboard \
  android/app/src/main/res/drawable android/app/src/main/res/drawable-v21 \
  android/app/src/main/res/values android/app/src/main/res/values-night \
  android/app/src/main/res/values-v31 android/app/src/main/res/values-night-v31 \
  test/tool/release_config_test.dart test/tool/app_icons_test.dart
git commit -m "$(cat <<'EOF'
fix(ui): launch screen col marchio e fondo che segue il tema

iOS: named color LaunchBackground (bg.ink chiaro/scuro) al posto del bianco
fisso del template e LaunchImage generate dal marchio nelle due apparenze,
al posto dei tre PNG 1×1 trasparenti da 68 byte. Android: splash su
@color/splash_background e, da API 31, icona di sistema = marchio Kite.

Chiude: N135

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E11.4: Firma di release Android con keystore reale (script + istruzioni, keystore fuori dal repo)

**Chiude:** A28, A86
**Files:**
- Modify: `android/app/build.gradle.kts:1-6` (import), `:22-31` (`defaultConfig`, rimozione del commento del template sull'applicationId), `:33-39` (`buildTypes.release`)
- Create: `android/key.properties.example`
- Create: `scripts/android_release_keystore.sh`
- Create: `docs/notes/android-release-signing.md`
- Modify: `test/tool/release_config_test.dart` (nuovo gruppo `Firma release Android (A28, A86)`)
- Test: `test/tool/release_config_test.dart`
**Interfaces:**
- Consumes: `android/.gitignore:12-14` (già ignora `key.properties`, `**/*.keystore`, `**/*.jks`).
- Produces: `android/key.properties` (mai committato) con le chiavi `storeFile`, `storePassword`, `keyAlias`, `keyPassword`; `scripts/android_release_keystore.sh` (idempotente, si rifiuta di sovrascrivere un keystore esistente); E12 consuma questa configurazione per il primo `flutter build appbundle --release`.

**Prerequisito [UTENTE]:** eseguire `scripts/android_release_keystore.sh` una volta e **conservare il keystore e le password fuori dal repo, con backup** (password manager + copia offline). Un upload keystore perduto significa non poter più aggiornare l'app su Play Console senza passare dal supporto Google; nessuno script può recuperarlo. La registrazione dell'app su Play Console e l'eventuale adesione a Play App Signing restano azioni sul dashboard.

Android è post-MVP (iOS prima), ma la configurazione va fatta adesso perché è l'unica parte di E11 che non si può verificare "il giorno prima": senza `key.properties` la build di release oggi ricade in silenzio sulla debug keystore, e un APK così firmato distribuito per sideload è sovrascrivibile da chiunque ricompili con la debug keystore standard, che il sistema accetta come stesso autore.

- [ ] **Step 1: Scrivi il test che fallisce**

Aggiungi in coda a `test/tool/release_config_test.dart`, dentro `main()`:

```dart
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
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/release_config_test.dart --plain-name 'Firma release Android'
```

Attesi: `la release non è più firmata con la debug keystore` → `Expected: false / Actual: <true>`; gli altri → `PathNotFoundException: Cannot open file, path = 'android/key.properties.example'`.

- [ ] **Step 3: Implementazione minima**

`android/app/build.gradle.kts` diventa:

```kotlin
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Firma di release. Le credenziali stanno in android/key.properties
// (gitignored) e il keystore vive fuori dal repo: vedi
// scripts/android_release_keystore.sh e docs/notes/android-release-signing.md.
// Se il file manca, la build di release si ferma con un messaggio esplicito
// invece di ricadere sulla debug keystore — un artefatto firmato in debug
// viene rifiutato da Play Console e, per il sideload, è sovrascrivibile da
// chiunque ricompili con la debug keystore standard.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}
val hasReleaseKeystore = keystoreProperties.getProperty("storeFile") != null

if (!hasReleaseKeystore) {
    gradle.taskGraph.whenReady {
        val wantsRelease = allTasks.any { task ->
            task.name.contains("Release") &&
                (task.name.startsWith("assemble") ||
                    task.name.startsWith("bundle") ||
                    task.name.startsWith("package"))
        }
        if (wantsRelease) {
            throw GradleException(
                "Build di release senza firma: manca android/key.properties.\n" +
                    "  Genera il keystore di upload con:\n" +
                    "    ./scripts/android_release_keystore.sh\n" +
                    "  Istruzioni: docs/notes/android-release-signing.md"
            )
        }
    }
}

android {
    namespace = "com.enzocorsiero.kite"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.enzocorsiero.kite"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (hasReleaseKeystore) {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

flutter {
    source = "../.."
}
```

`android/key.properties.example`:

```properties
# Copiare in android/key.properties (gitignored) e compilare.
# Generato automaticamente da scripts/android_release_keystore.sh.
#
# Il keystore NON vive nel repo: percorso assoluto, fuori dall'albero di
# lavoro, con backup. Perderlo significa non poter più aggiornare l'app su
# Play Console senza passare dal supporto Google.
storeFile=/Users/<utente>/Keys/kite-upload.jks
storePassword=
keyAlias=kite-upload
keyPassword=
```

`scripts/android_release_keystore.sh`:

```bash
#!/usr/bin/env bash
#
# Genera il keystore di upload per Google Play e scrive android/key.properties.
#
# Il keystore finisce FUORI dal repo (default ~/Keys/kite-upload.jks): il
# repo è pubblico e android/.gitignore protegge solo da una dimenticanza,
# non è un posto dove tenerlo.
#
#   ./scripts/android_release_keystore.sh
#   KEYSTORE_PATH=~/altro/posto/kite.jks ./scripts/android_release_keystore.sh
#
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

KEYSTORE_PATH="${KEYSTORE_PATH:-$HOME/Keys/kite-upload.jks}"
KEY_ALIAS="${KEY_ALIAS:-kite-upload}"
VALIDITY_DAYS="${VALIDITY_DAYS:-10000}"
PROPS="android/key.properties"

die() { printf '\n✗ %s\n' "$*" >&2; exit 1; }
ok()  { printf '  ✓ %s\n' "$*"; }

command -v keytool >/dev/null || die "keytool non trovato (installa un JDK 17)"

# Mai sovrascrivere: un keystore rigenerato è un'identità di firma diversa e
# Play Console rifiuterebbe ogni aggiornamento successivo.
[[ -e "$KEYSTORE_PATH" ]] && die "Esiste già $KEYSTORE_PATH.
   Se è quello giusto, compila $PROPS a mano (vedi android/key.properties.example).
   Non rigenerarlo: sarebbe una firma diversa e gli aggiornamenti verrebbero rifiutati."
[[ -e "$PROPS" ]] && die "Esiste già $PROPS: rimuovilo a mano se vuoi rifarlo."

mkdir -p "$(dirname "$KEYSTORE_PATH")"
chmod 700 "$(dirname "$KEYSTORE_PATH")"

printf 'Password del keystore (non viene mostrata, non finisce in argv): '
read -rs STORE_PASS; printf '\n'
printf 'Ripetila: '
read -rs STORE_PASS2; printf '\n'
[[ "$STORE_PASS" == "$STORE_PASS2" ]] || die "Le due password non coincidono."
[[ ${#STORE_PASS} -ge 12 ]] || die "Almeno 12 caratteri."

# -storepass/-keypass su stdin, mai in riga di comando: argv è leggibile da
# qualunque processo della macchina.
keytool -genkeypair \
  -alias "$KEY_ALIAS" \
  -keyalg RSA -keysize 4096 -validity "$VALIDITY_DAYS" \
  -keystore "$KEYSTORE_PATH" -storetype PKCS12 \
  -dname "CN=Kite, OU=Kite, O=enzo corsiero, C=IT" \
  -storepass:env STORE_PASS -keypass:env STORE_PASS \
  >/dev/null 2>&1 || die "keytool ha fallito"
export STORE_PASS
chmod 600 "$KEYSTORE_PATH"
ok "keystore: $KEYSTORE_PATH"

umask 077
cat > "$PROPS" <<PROPSEOF
# Generato da scripts/android_release_keystore.sh — MAI committare.
storeFile=$KEYSTORE_PATH
storePassword=$STORE_PASS
keyAlias=$KEY_ALIAS
keyPassword=$STORE_PASS
PROPSEOF
chmod 600 "$PROPS"
ok "$PROPS scritto (600, gitignored)"

printf '\nImpronta del certificato (annotala, serve su Play Console):\n'
keytool -list -v -keystore "$KEYSTORE_PATH" -storepass:env STORE_PASS \
  | grep -E 'SHA1:|SHA256:'

cat <<'NOTE'

Adesso, e una volta sola:
  1. copia il keystore e la password in un password manager e su un supporto
     offline. Perso il keystore, gli aggiornamenti dell'app su Play Console
     sono impossibili senza passare dal supporto Google;
  2. verifica con: flutter build appbundle --release --dart-define-from-file=.env.app
NOTE
```

Rendi eseguibile lo script e crea `docs/notes/android-release-signing.md`:

```bash
chmod +x scripts/android_release_keystore.sh
```

```markdown
# Firma di release Android

Il template Flutter firmava la release con la **debug keystore**
(`android/app/build.gradle.kts:37`, difetti A28/A86): Play Console rifiuta
un bundle così firmato, e un APK distribuito per sideload sarebbe
sovrascrivibile da chiunque ricompili con la debug keystore standard, che il
sistema accetta come stesso autore.

## Una volta sola

```bash
./scripts/android_release_keystore.sh
```

Genera `~/Keys/kite-upload.jks` (RSA 4096, validità ~27 anni) e scrive
`android/key.properties` con permessi 600. Entrambi restano fuori dal
controllo di versione: `android/.gitignore` ignora `key.properties`,
`**/*.jks` e `**/*.keystore`, e un test (`test/tool/release_config_test.dart`)
verifica che git non ne tracci nessuno.

## Backup, subito

Copia keystore e password nel password manager **e** su un supporto offline.
È l'unico artefatto di questo repo che non si può rigenerare: un keystore di
upload perduto blocca ogni aggiornamento futuro dell'app su Play Console
finché il supporto Google non interviene.

## Cosa succede senza key.properties

La build di release si ferma prima di iniziare:

```
Build di release senza firma: manca android/key.properties.
```

È voluto: meglio un errore in un secondo che un artefatto firmato male
scoperto al primo upload. `flutter run` e le build di debug non sono toccate.

## Verifica

```bash
flutter build appbundle --release --dart-define-from-file=.env.app
jarsigner -verify -verbose -certs build/app/outputs/bundle/release/app-release.aab | head -20
```

L'output non deve nominare `CN=Android Debug`.

## Play App Signing

Su Play Console conviene attivare Play App Signing: la chiave di upload
generata qui firma solo l'upload, Google ri-firma con la chiave di
distribuzione. In quel caso una chiave di upload compromessa si può
sostituire dal dashboard — la chiave di distribuzione no.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/release_config_test.dart
# Il fallimento esplicito senza keystore (il file non esiste ancora):
flutter build apk --release --dart-define-from-file=.env.app 2>&1 | tail -5
```

I test passano; l'ultimo comando termina con `Build di release senza firma: manca android/key.properties.` invece di produrre un APK firmato in debug. Dopo aver eseguito lo script (passo [UTENTE]) lo stesso comando produce un APK e `jarsigner -verify -certs` non nomina `CN=Android Debug`.

- [ ] **Step 5: Commit**

```bash
git add android/app/build.gradle.kts android/key.properties.example \
  scripts/android_release_keystore.sh docs/notes/android-release-signing.md \
  test/tool/release_config_test.dart
git commit -m "$(cat <<'EOF'
fix(android): firma di release con keystore reale, mai più la debug key

signingConfigs.create("release") alimentata da android/key.properties
(gitignored, keystore fuori dal repo) e fallimento esplicito della build di
release quando il file manca, invece del fallback silenzioso sulla debug
keystore. Script di generazione con password su stdin e istruzioni di
backup.

Chiude: A28, A86

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E11.5: Provider Apple — `config.toml` allineato, verifica scriptata sul progetto live, procedura dashboard

**Chiude:** N130
**Files:**
- Modify: `supabase/config.toml:322-324` (`[auth.external.apple]`: `enabled = false` → `true`, `client_id = ""` → `"com.enzocorsiero.kite"`)
- Modify: `.env.example:1-7` (nuova riga `SUPABASE_AUTH_EXTERNAL_APPLE_SECRET=`)
- Create: `scripts/check_apple_provider.sh`
- Create: `docs/notes/apple-signin-setup.md`
- Modify: `test/tool/release_config_test.dart` (nuovo gruppo `Provider Apple (N130)`)
- Test: `test/tool/release_config_test.dart`
**Interfaces:**
- Consumes: `test/tool/release_config_test.dart` creato in E11.1; `.env.app` prodotto da `tool/gen_env_app.sh:26-29` (chiavi `SUPABASE_URL`, `SUPABASE_ANON_KEY`).
- Produces: `scripts/check_apple_provider.sh` — exit 0 se `external.apple == true` sul progetto live, 1 se il provider è spento (con i passi del dashboard nel messaggio), 2 se la verifica non è stato possibile farla (env mancante, rete, risposta inattesa). E13 (U2) e la checklist pre-submit di E11.10 lo citano come unico modo di dichiarare "fatto" quel prerequisito.

**Prerequisito [UTENTE]:** dashboard Supabase del progetto `xwjmljzunlhhexthtsuf` → *Authentication → Sign In / Providers → Apple* → **Enable Sign in with Apple: ON**, campo *Authorized Client IDs* = `com.enzocorsiero.kite` (il flusso nativo `signInWithIdToken` valida l'`aud` del token contro questa lista; Secret Key / Services ID servono solo al flusso web OAuth, che Kite non usa). È la voce U2 di E13. Nessun file del repo può farlo al posto dell'utente: `supabase/config.toml` configura solo lo stack locale di `supabase start`. Il task resta verde senza: il test è offline e lo script è il modo di verificare quando l'utente avrà agito.

**Perché il codice non basta.** `lib/data/remote/auth_repository.dart:157-161` chiama `signInWithIdToken(provider: OAuthProvider.apple, …)`: se il provider è spento GoTrue risponde `400 {"error":"Unsupported provider: provider is not enabled"}`, l'eccezione risale a `lib/ui/foundation/widgets/login_sheet.dart:30` e l'utente legge solo `Accesso non riuscito.`. Con il login rotto cadono feed, publish, follow e leaderboard: un reviewer Apple lo classifica 2.1 "app incompleta". Il difetto non è nel repo — è nello stato del progetto remoto — quindi l'unica difesa possibile è (a) non far divergere il file locale dallo stato voluto e (b) avere un comando che dice sì/no in due secondi.

- [ ] **Step 1: Scrivi il test che fallisce**

Aggiungi in coda a `test/tool/release_config_test.dart`, dentro `main()`:

```dart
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
      expect(RegExp(r'^secret = "(?!env\()').hasMatch(appleSection()), isFalse);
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
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/release_config_test.dart --plain-name 'Provider Apple'
```

Attesi: `il provider è abilitato nella config locale` → `Expected: <true> / Actual: <false>`; `il client id è il bundle id dell'app host` → `Expected: contains 'client_id = "com.enzocorsiero.kite"'`; `.env.example documenta la variabile` → `Expected: contains 'SUPABASE_AUTH_EXTERNAL_APPLE_SECRET='`; gli ultimi due → `PathNotFoundException: Cannot open file, path = 'scripts/check_apple_provider.sh'` e `… 'docs/notes/apple-signin-setup.md'`.

- [ ] **Step 3: Implementazione minima**

`supabase/config.toml` righe 322-324 diventano:

```toml
[auth.external.apple]
enabled = true
client_id = "com.enzocorsiero.kite"
```

Il resto del blocco (righe 325-334: `secret`, `redirect_uri`, `url`, `skip_nonce_check`, `email_optional`) resta invariato.

Aggiungi in coda a `.env.example`:

```bash
# Richiesto da `supabase start` quando [auth.external.apple].enabled = true.
# Il flusso nativo (signInWithIdToken) NON lo usa: serve solo al flusso web
# OAuth. In locale basta un valore qualsiasi non vuoto.
SUPABASE_AUTH_EXTERNAL_APPLE_SECRET=local-unused
```

Crea `scripts/check_apple_provider.sh` (`chmod +x`):

```bash
#!/usr/bin/env bash
#
# Il provider Apple è attivo sul progetto Supabase LIVE?
#
# supabase/config.toml governa solo lo stack locale di `supabase start`: il
# dashboard è l'unica fonte di verità per il progetto remoto. Finché il
# provider è spento, ogni tentativo di login risponde
#   400 {"error":"Unsupported provider: provider is not enabled"}
# e l'app mostra soltanto «Accesso non riuscito.»
# (lib/ui/foundation/widgets/login_sheet.dart:30): community, publish,
# follow e leaderboard restano inaccessibili senza che nulla dica perché.
#
#   ./scripts/check_apple_provider.sh
#   SUPABASE_URL=… SUPABASE_ANON_KEY=… ./scripts/check_apple_provider.sh
#
# Exit: 0 attivo · 1 spento · 2 verifica non eseguibile (env, rete, formato).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

ENV_APP="${KITE_ENV_APP:-.env.app}"

if [[ -z "${SUPABASE_URL:-}" || -z "${SUPABASE_ANON_KEY:-}" ]]; then
  [[ -f "$ENV_APP" ]] || {
    echo "✗ $ENV_APP mancante: generalo con tool/gen_env_app.sh" >&2
    exit 2
  }
  set -a
  # shellcheck source=/dev/null
  source "$ENV_APP"
  set +a
fi

[[ -n "${SUPABASE_URL:-}" ]]      || { echo "✗ SUPABASE_URL mancante" >&2; exit 2; }
[[ -n "${SUPABASE_ANON_KEY:-}" ]] || { echo "✗ SUPABASE_ANON_KEY mancante" >&2; exit 2; }

BASE="${SUPABASE_URL%/}"

SETTINGS=$(curl -fsS --max-time 15 "$BASE/auth/v1/settings" \
  -H "apikey: $SUPABASE_ANON_KEY") || {
  echo "✗ GoTrue non raggiungibile: $BASE/auth/v1/settings" >&2
  exit 2
}

if command -v jq >/dev/null 2>&1; then
  APPLE=$(printf '%s' "$SETTINGS" | jq -r '.external.apple // "missing"')
else
  APPLE=$(printf '%s' "$SETTINGS" | python3 -c \
    'import json,sys; print(str(json.load(sys.stdin).get("external",{}).get("apple","missing")).lower())')
fi

case "$APPLE" in
  true)
    echo "✓ provider Apple attivo su $BASE"
    ;;
  false|missing)
    cat >&2 <<'MSG'
✗ Provider Apple NON attivo sul progetto live.
  Dashboard Supabase → Authentication → Sign In / Providers → Apple:
    · Enable Sign in with Apple: ON
    · Authorized Client IDs: com.enzocorsiero.kite
  Passi completi e diagnosi: docs/notes/apple-signin-setup.md
MSG
    exit 1
    ;;
  *)
    echo "✗ Risposta inattesa da /auth/v1/settings: external.apple = $APPLE" >&2
    exit 2
    ;;
esac
```

Crea `docs/notes/apple-signin-setup.md`:

````markdown
# Sign in with Apple — cosa deve essere acceso, e dove

Il codice è completo da fase 2 (`lib/data/remote/auth_repository.dart`,
entitlement `com.apple.developer.applesignin` nel progetto, verificato dal
preflight di `scripts/deploy_adhoc.sh`). Quello che manca vive **fuori dal
repo**, in due dashboard.

## 1. Developer Portal — capability sull'App ID

https://developer.apple.com/account/resources/identifiers/list → App ID
`com.enzocorsiero.kite` → capability **Sign in with Apple** attiva (già a
posto secondo `DEPLOY.md`, sezione "Prima volta"). Il watch (`…watchkitapp`)
non ne ha bisogno: il login avviene solo sull'iPhone.

## 2. Dashboard Supabase — provider (il passo mancante)

Progetto `xwjmljzunlhhexthtsuf` → **Authentication → Sign In / Providers →
Apple**:

- *Enable Sign in with Apple*: **ON**
- *Authorized Client IDs*: `com.enzocorsiero.kite`
- *Secret Key (for OAuth)* e *Services ID*: **lasciare vuoti**. Kite usa il
  flusso nativo `signInWithIdToken`: GoTrue verifica la firma del token con
  le chiavi pubbliche Apple e controlla che l'`aud` sia in Authorized Client
  IDs. Secret e Services ID servono al solo flusso web OAuth.

`supabase/config.toml` contiene gli stessi valori (`enabled = true`,
`client_id = "com.enzocorsiero.kite"`) perché serve allo stack locale e
perché un eventuale `supabase config push` non deve rispegnere il provider.
La riga `secret = "env(SUPABASE_AUTH_EXTERNAL_APPLE_SECRET)"` richiede la
variabile in `.env` (vedi `.env.example`): in locale il valore non viene
usato dal flusso nativo.

## 3. Verifica

```bash
./scripts/check_apple_provider.sh
```

Legge `SUPABASE_URL`/`SUPABASE_ANON_KEY` da `.env.app` e interroga
`/auth/v1/settings`, che espone `external.apple`. Exit 0 = attivo, 1 =
spento (con i passi da fare), 2 = verifica non eseguibile.

## Sintomi quando è spento

L'app non distingue "provider spento" da "rete assente": lo sheet mostra
`Accesso non riuscito.` (`lib/ui/foundation/widgets/login_sheet.dart:30`).
Nei log Supabase (Authentication → Logs) compare invece
`Unsupported provider: provider is not enabled`. Se il login fallisce
**dopo** aver acceso il provider, il sospetto successivo è l'`aud` del
token: deve coincidere esattamente con `com.enzocorsiero.kite`.
````

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
chmod +x scripts/check_apple_provider.sh
flutter test test/tool/release_config_test.dart
./scripts/check_apple_provider.sh; echo "exit=$?"
```

I test passano (tutti i gruppi del file, non solo il nuovo). Lo script:
finché il prerequisito [UTENTE] non è eseguito stampa `✗ Provider Apple NON attivo sul progetto live.` ed esce `1` — è il risultato atteso oggi e conferma che la verifica funziona; dopo l'attivazione sul dashboard lo stesso comando stampa `✓ provider Apple attivo su https://xwjmljzunlhhexthtsuf.supabase.co` ed esce `0`. Un exit `2` non è un "no": significa che `.env.app` manca o che la rete non risponde, e va risolto prima di dichiarare qualsiasi cosa.

- [ ] **Step 5: Commit**

```bash
git add supabase/config.toml .env.example scripts/check_apple_provider.sh \
  docs/notes/apple-signin-setup.md test/tool/release_config_test.dart
git commit -m "$(cat <<'EOF'
fix(auth): provider Apple allineato in config.toml e verifica scriptata sul live

config.toml dichiarava enabled = false: un config push avrebbe rispento il
provider anche dopo l'attivazione a mano. Ora enabled = true con client_id
= com.enzocorsiero.kite, e scripts/check_apple_provider.sh interroga
/auth/v1/settings del progetto live per dire in due secondi se il login
Apple può funzionare (exit 1 = spento, con i passi del dashboard).
L'attivazione resta un passo utente: docs/notes/apple-signin-setup.md.

Chiude: N130

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E11.6: `scripts/lib/deploy_lib.sh` — preflight che guarda scadenza e device dei profili, host privato fuori dal repo

**Chiude:** N123, N205, N206
**Files:**
- Create: `scripts/lib/deploy_lib.sh`
- Create: `scripts/lib/deploy_lib_test.sh`
- Modify: `scripts/deploy_adhoc.sh:20-30` (source della libreria, `IPA_STORE_URL` hardcoded rimosso, `CREDENTIALS_ENV` sovrascrivibile), `:54-114` (preflight: config di deploy, `KITE_WATCH_UDID`, nuovo `check_adhoc_profile`), `:184-190` (upload: URL e credenziali dall'env), `:229-231` (messaggio finale)
- Modify: `DEPLOY.md:6-19` (tabella Coordinate senza host), `:87-91` (pannello admin senza URL), `:104-115` (cosa controlla il preflight)
- Modify: `test/tool/release_config_test.dart` (nuovo gruppo `Deploy Ad Hoc — profili e host privati (N123, N205, N206)`)
- Test: `scripts/lib/deploy_lib_test.sh`, `test/tool/release_config_test.dart`
**Interfaces:**
- Consumes: `scripts/deploy_adhoc.sh` e `DEPLOY.md` committati in E0.1; `test/tool/release_config_test.dart` di E11.1.
- Produces: `scripts/lib/deploy_lib.sh` con le funzioni `deploy_env_path`, `load_deploy_env [chiave...]`, `deploy_env_value <chiave>`, `profile_devices`, `profile_has_device`, `profile_expiration_iso`, `profile_days_left <iso> [now_epoch]`. E11.7 e E11.8 aggiungono funzioni a **questo stesso file** e casi a **questa stessa suite**. Produce inoltre il contratto della configurazione fuori repo: `IPA_STORE_URL`, `IPA_STORE_EMAIL`, `IPA_STORE_PASSWORD`, `KITE_WATCH_UDID` (e da E11.8 `ASC_KEY_ID`, `ASC_ISSUER_ID`), lette dal file indicato da `KITE_DEPLOY_ENV`. **Le chiavi si caricano dove servono, non tutte all'inizio:** `load_deploy_env` accetta i nomi delle chiavi da leggere e non esporta nulla nell'ambiente, così un segreto non resta a disposizione dei processi figli (xcodebuild, script delle pod, `sentry-cli`, `altool`) per tutta la durata di una build. Chi aggiunge una chiave in E11.7/E11.8 la carica subito prima di usarla.

**Prerequisito [UTENTE]:** aggiungere al file credenziali (`~/Projects/Personal/ipa-store/credentials/.env`, o quello puntato da `KITE_DEPLOY_ENV`) due righe: `IPA_STORE_URL=…` (l'URL dello store OTA, che esce dal repo con questo task) e `KITE_WATCH_UDID=…` (l'UDID dell'Apple Watch, da Xcode → Window → Devices and Simulators con l'orologio abbinato all'iPhone collegato). Senza `KITE_WATCH_UDID` il preflight si ferma con le istruzioni; niente di ciò che segue dipende da questi valori per compilare o passare i test.

**Le tre trappole, in una riga ciascuna.** (1) Il preflight accetta qualunque profilo con l'array `ProvisionedDevices` presente: se il watch non è fra quei device l'IPA si installa sull'iPhone e la watch app non compare mai sul quadrante — nessun log lo dice, ed è esattamente lo scenario che `DEPLOY.md:63-64` documenta come silente. (2) `ExpirationDate` non viene mai letto: con `CODE_SIGN_STYLE = Automatic` l'archive è firmato con il profilo di development, quindi un Ad Hoc scaduto emerge solo all'export, dopo venti minuti di build. (3) Il repo è pubblico e `scripts/deploy_adhoc.sh:26` più `DEPLOY.md:13`/`:89` porterebbero al primo commit l'host dello store OTA e del suo pannello di login admin.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `scripts/lib/deploy_lib_test.sh` (bash puro, nessuna dipendenza esterna; `chmod +x`):

```bash
#!/usr/bin/env bash
#
# Suite della libreria di deploy. Bash puro, si esegue con:
#   bash scripts/lib/deploy_lib_test.sh
# Nessun accesso di rete, nessun profilo reale: i fixture sono qui sotto.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."

# shellcheck source=scripts/lib/deploy_lib.sh
source scripts/lib/deploy_lib.sh

PASS=0
FAIL=0

check() { # descrizione, atteso, ottenuto
  if [[ "$2" == "$3" ]]; then
    PASS=$((PASS + 1))
    printf '  ✓ %s\n' "$1"
  else
    FAIL=$((FAIL + 1))
    printf '  ✗ %s\n      atteso: [%s]\n    ottenuto: [%s]\n' "$1" "$2" "$3"
  fi
}

# UDID inventati ma con la forma reale (iPhone: 8+16 hex; watch: idem).
readonly PHONE_UDID='00008120-000A2D0E1E38C01E'
readonly WATCH_UDID='00008301-001C55D40C21001E'

fixture_profile() { # $1 = ExpirationDate ISO, $2... = UDID provisionati
  local exp="$1"; shift
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
    '<plist version="1.0">' '<dict>' \
    '	<key>Name</key>' '	<string>Kite Ad Hoc</string>'
  if [[ $# -gt 0 ]]; then
    printf '%s\n' '	<key>ProvisionedDevices</key>' '	<array>'
    local udid
    for udid in "$@"; do printf '		<string>%s</string>\n' "$udid"; done
    printf '%s\n' '	</array>'
  fi
  printf '%s\n' '	<key>ExpirationDate</key>' "	<date>$exp</date>" \
    '</dict>' '</plist>'
}

echo 'profile_devices'
check 'elenca i device provisionati' \
  "$PHONE_UDID
$WATCH_UDID" \
  "$(fixture_profile '2027-01-01T00:00:00Z' "$PHONE_UDID" "$WATCH_UDID" | profile_devices)"
check 'profilo senza array: nessun device' \
  '' "$(fixture_profile '2027-01-01T00:00:00Z' | profile_devices)"

echo 'profile_has_device'
fixture_profile '2027-01-01T00:00:00Z' "$PHONE_UDID" "$WATCH_UDID" \
  | profile_has_device "$WATCH_UDID"
check 'trova il watch fra i device' '0' "$?"
fixture_profile '2027-01-01T00:00:00Z' "$PHONE_UDID" | profile_has_device "$WATCH_UDID"
check 'profilo col solo iPhone: watch assente' '1' "$?"
fixture_profile '2027-01-01T00:00:00Z' | profile_has_device "$WATCH_UDID"
check 'profilo senza device: watch assente' '1' "$?"

echo 'profile_expiration_iso'
check 'legge ExpirationDate' '2027-01-01T00:00:00Z' \
  "$(fixture_profile '2027-01-01T00:00:00Z' "$PHONE_UDID" | profile_expiration_iso)"

echo 'profile_days_left'
NOW=$(TZ=UTC date -j -f '%Y-%m-%dT%H:%M:%SZ' '2026-12-02T00:00:00Z' +%s)
check 'giorni mancanti alla scadenza' '30' \
  "$(profile_days_left '2027-01-01T00:00:00Z' "$NOW")"
check 'profilo scaduto: giorni negativi' '-31' \
  "$(profile_days_left '2026-11-01T00:00:00Z' "$NOW")"
profile_days_left '' "$NOW" >/dev/null
check 'data assente: errore, non zero silenzioso' '2' "$?"
profile_days_left 'mai' "$NOW" >/dev/null
check 'data illeggibile: errore, non zero silenzioso' '2' "$?"

echo 'deploy_env_path'
check 'default fuori dal repo' "$HOME/Projects/Personal/ipa-store/credentials/.env" \
  "$(deploy_env_path)"
check 'sovrascrivibile con KITE_DEPLOY_ENV' '/tmp/kite-deploy.env' \
  "$(KITE_DEPLOY_ENV=/tmp/kite-deploy.env deploy_env_path)"

echo 'load_deploy_env'
TMP_ENV=$(mktemp)
{
  printf 'IPA_STORE_URL=https://example.invalid/apps\n'
  printf 'IPA_STORE_EMAIL=deploy@example.invalid\n'
  printf 'IPA_STORE_PASSWORD=segreto-che-non-deve-girare\n'
  printf 'KITE_WATCH_UDID=%s\n' "$WATCH_UDID"
} >"$TMP_ENV"
(
  KITE_DEPLOY_ENV="$TMP_ENV"
  load_deploy_env
  [[ "${IPA_STORE_URL:-}" == 'https://example.invalid/apps' && "${KITE_WATCH_UDID:-}" == "$WATCH_UDID" ]]
)
check 'legge le variabili del file credenziali' '0' "$?"

# Il punto del caricamento selettivo: il preflight ha bisogno del solo UDID del
# watch, e la password dello store non deve esistere nell'ambiente durante i
# venti minuti di `flutter build ipa`.
check 'carica solo le chiavi richieste' "$WATCH_UDID|assente" \
  "$(
    KITE_DEPLOY_ENV="$TMP_ENV"
    load_deploy_env KITE_WATCH_UDID
    printf '%s|%s' "${KITE_WATCH_UDID:-assente}" "${IPA_STORE_PASSWORD:-assente}"
  )"

# Non esporta: un processo figlio non vede la password nemmeno dopo il load.
check 'le variabili non sono esportate ai processi figli' 'assente' \
  "$(
    KITE_DEPLOY_ENV="$TMP_ENV"
    load_deploy_env
    bash -c 'printf "%s" "${IPA_STORE_PASSWORD:-assente}"'
  )"

# Un file di credenziali non è uno script: niente `source`, niente esecuzione.
printf 'IPA_STORE_EMAIL=$(touch %s)\n' "$TMP_ENV.eseguito" >>"$TMP_ENV"
(
  KITE_DEPLOY_ENV="$TMP_ENV"
  load_deploy_env IPA_STORE_EMAIL >/dev/null 2>&1
)
check 'nessun comando eseguito dal file credenziali' 'no' \
  "$([[ -e "$TMP_ENV.eseguito" ]] && echo si || echo no)"
rm -f "$TMP_ENV.eseguito"

echo 'deploy_env_value'
check 'stampa il valore della chiave' "$WATCH_UDID" \
  "$(KITE_DEPLOY_ENV="$TMP_ENV" deploy_env_value KITE_WATCH_UDID)"
(
  KITE_DEPLOY_ENV="$TMP_ENV"
  deploy_env_value KITE_WATCH_UDID >/dev/null
  [[ -z "${KITE_WATCH_UDID:-}" ]]
)
check 'non lascia nulla nel chiamante' '0' "$?"
KITE_DEPLOY_ENV="$TMP_ENV" deploy_env_value CHIAVE_ASSENTE >/dev/null
check 'chiave assente: exit 2, distinguibile da valore vuoto' '2' "$?"
KITE_DEPLOY_ENV=/tmp/kite-nessun-file-$$ deploy_env_value KITE_WATCH_UDID >/dev/null
check 'file assente: exit 1' '1' "$?"

rm -f "$TMP_ENV"
KITE_DEPLOY_ENV=/tmp/kite-nessun-file-$$ load_deploy_env
check 'file assente: exit 1, nessun crash' '1' "$?"

printf '\n%s passati, %s falliti\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
```

E aggiungi in coda a `test/tool/release_config_test.dart`, dentro `main()`:

```dart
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
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
bash scripts/lib/deploy_lib_test.sh
flutter test test/tool/release_config_test.dart --plain-name 'Deploy Ad Hoc'
```

La suite bash muore subito: `scripts/lib/deploy_lib_test.sh: line 12: scripts/lib/deploy_lib.sh: No such file or directory`. I test Dart falliscono su tutti e cinque: i primi tre perché lo script non nomina `profile_days_left`/`profile_has_device`/`KITE_WATCH_UDID` e contiene `IPA_STORE_URL="https://…"`, il quarto elencando `DEPLOY.md` e `scripts/deploy_adhoc.sh` fra gli `hits` (dopo il commit di E0.1 sono tracciati), il quinto con l'exit code della suite bash.

- [ ] **Step 3: Implementazione minima**

Crea `scripts/lib/deploy_lib.sh` (`chmod +x` non serve: si sourca):

```bash
#!/usr/bin/env bash
# shellcheck shell=bash
#
# Logica pura e riusabile degli script di deploy (Ad Hoc, TestFlight).
# Nessun side effect al source: solo definizioni di funzione, così la suite
# scripts/lib/deploy_lib_test.sh può sourcarla senza eseguire nulla.
#
# Convenzione: le funzioni che leggono un profilo di provisioning prendono
# su stdin l'XML già decodificato (`security cms -D -i <file>.mobileprovision`).

# ------------------------------------------------- configurazione fuori repo
# URL dello store OTA, credenziali e UDID dei device registrati non stanno
# nel repo (pubblico): vivono in un file .env fuori dall'albero di lavoro.
deploy_env_path() {
  printf '%s' "${KITE_DEPLOY_ENV:-$HOME/Projects/Personal/ipa-store/credentials/.env}"
}

# Carica dal file di cui sopra le chiavi richieste (tutte, se non se ne passa
# nessuna) come variabili di shell del chiamante. Ritorna 1 se il file manca.
#
# Due scelte deliberate, entrambe sulla superficie di esposizione dei segreti:
#
#  1. Non `source`: il file viene letto riga per riga. Un `source` eseguirebbe
#     qualunque cosa ci sia dentro (`$(...)`, backtick) con i privilegi di chi
#     lancia il deploy, e un file di credenziali non è uno script.
#  2. Le variabili NON sono esportate. Una password esportata finisce
#     nell'ambiente di ogni processo figlio — xcodebuild, gli script delle pod,
#     sentry-cli — per tutta la durata della build. Qui resta una variabile di
#     shell del solo script chiamante; se un comando ha davvero bisogno di
#     vederla, gliela si passa esplicitamente e solo a lui
#     (`FOO="$FOO" comando`, o su stdin, che è meglio).
#
# Corollario per chi chiama: carica le chiavi nel punto in cui servono, non
# all'inizio, e passa i nomi — `load_deploy_env IPA_STORE_EMAIL IPA_STORE_PASSWORD`.
load_deploy_env() { # $... = chiavi da caricare (default: tutte)
  local _dev_file _dev_line _dev_key _dev_val _dev_arg _dev_wanted
  _dev_file="$(deploy_env_path)"
  [[ -f "$_dev_file" ]] || return 1
  while IFS= read -r _dev_line || [[ -n "$_dev_line" ]]; do
    _dev_line="${_dev_line#"${_dev_line%%[![:space:]]*}"}"   # trim a sinistra
    [[ -z "$_dev_line" || "$_dev_line" == \#* ]] && continue
    [[ "$_dev_line" == *=* ]] || continue
    _dev_key="${_dev_line%%=*}"
    _dev_val="${_dev_line#*=}"
    _dev_key="${_dev_key#export }"
    _dev_key="${_dev_key%"${_dev_key##*[![:space:]]}"}"
    [[ "$_dev_key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    if [[ $# -gt 0 ]]; then
      _dev_wanted=false
      for _dev_arg in "$@"; do
        [[ "$_dev_arg" == "$_dev_key" ]] && { _dev_wanted=true; break; }
      done
      [[ "$_dev_wanted" == true ]] || continue
    fi
    _dev_val="${_dev_val#"${_dev_val%%[![:space:]]*}"}"
    _dev_val="${_dev_val%"${_dev_val##*[![:space:]]}"}"
    if [[ ${#_dev_val} -ge 2 && ( "$_dev_val" == \"*\" || "$_dev_val" == \'*\' ) ]]; then
      _dev_val="${_dev_val:1:${#_dev_val}-2}"
    fi
    printf -v "$_dev_key" '%s' "$_dev_val"
  done < "$_dev_file"
}

# Stampa il valore di una sola chiave, senza lasciare nulla nell'ambiente del
# chiamante (la lettura avviene in una subshell). 1 = file assente,
# 2 = chiave assente: un valore vuoto e una chiave che non c'è sono due cose
# diverse, e il chiamante deve poterle distinguere.
deploy_env_value() { # $1 = KEY
  local _dev_name="$1" _dev_out _dev_rc
  _dev_out=$(
    load_deploy_env "$_dev_name" || exit 1
    _dev_k="$_dev_name"
    [[ -n "${!_dev_k+impostata}" ]] || exit 2
    printf '%s' "${!_dev_k}"
  )
  _dev_rc=$?
  [[ $_dev_rc -eq 0 ]] || return $_dev_rc
  printf '%s' "$_dev_out"
}


# ------------------------------------------------ profili di provisioning
# UDID provisionati, uno per riga. Nessun output se la chiave manca.
profile_devices() {
  /usr/bin/awk '
    /<key>ProvisionedDevices<\/key>/ { want = 1; next }
    want && /<array>/               { inside = 1; want = 0; next }
    inside && /<\/array>/           { exit }
    inside {
      line = $0
      sub(/^[[:space:]]*<string>/, "", line)
      sub(/<\/string>[[:space:]]*$/, "", line)
      if (line != "") print line
    }
  '
}

# 0 se l'UDID è fra i device del profilo, 1 altrimenti.
profile_has_device() { # $1 = UDID
  local udid="$1"
  profile_devices | /usr/bin/grep -qixF "$udid"
}

# Data di scadenza in ISO 8601 (stringa vuota se la chiave manca).
profile_expiration_iso() {
  /usr/bin/awk '
    /<key>ExpirationDate<\/key>/ { want = 1; next }
    want && /<date>/ {
      line = $0
      sub(/^[[:space:]]*<date>/, "", line)
      sub(/<\/date>[[:space:]]*$/, "", line)
      print line
      exit
    }
  '
}

# Giorni mancanti alla scadenza (negativi se già scaduto). Exit 2 se la data
# è vuota o illeggibile: mai zero silenzioso, che il chiamante scambierebbe
# per "scade oggi" e in realtà significa "non lo so".
profile_days_left() { # $1 = ISO 8601 Z, $2 = epoch "adesso" (default: ora)
  local iso="$1" now="${2:-$(date +%s)}" exp
  [[ -n "$iso" ]] || return 2
  exp=$(TZ=UTC date -j -f '%Y-%m-%dT%H:%M:%SZ' "$iso" +%s 2>/dev/null) || return 2
  printf '%s' $(( (exp - now) / 86400 ))
}
```

In `scripts/deploy_adhoc.sh`, righe 20-30, il blocco delle costanti diventa:

```bash
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$PWD"

# shellcheck source=scripts/lib/deploy_lib.sh
source "$ROOT/scripts/lib/deploy_lib.sh"

readonly TEAM_ID="25T7KR6CEZ"
readonly BUNDLE_ID="com.enzocorsiero.kite"
readonly WATCH_BUNDLE_ID="com.enzocorsiero.kite.watchkitapp"
readonly EXPORT_OPTIONS="ios/ExportOptions-AdHoc.plist"
readonly ENV_APP=".env.app"
readonly MIN_FREE_GB=8
# Soglia sotto la quale vale la pena rigenerare i profili prima del prossimo
# giro, invece di scoprirli scaduti alla prima build urgente.
readonly PROFILE_WARN_DAYS=21
```

(`IPA_STORE_URL` e `CREDENTIALS_ENV` spariscono da qui: il primo è un host privato, il secondo è ora `deploy_env_path`.)

Nel preflight, subito dopo il controllo di `$ENV_APP` (righe 65-71), aggiungi:

```bash
# Configurazione che non può stare nel repo: URL dello store OTA, credenziali,
# UDID dei device registrati sul portale Apple.
#
# Qui il preflight legge UNA chiave sola, KITE_WATCH_UDID, che è l'unica che
# serve prima della build. Le credenziali dello store restano sul disco fino
# alla sezione di upload: caricarle adesso significherebbe tenere
# IPA_STORE_PASSWORD viva per tutta la durata di `flutter build ipa` — venti
# minuti di xcodebuild, script delle pod e sentry-cli — invece dei pochi
# secondi della POST di login.
if [[ -f "$(deploy_env_path)" ]]; then
  ok "config di deploy: $(deploy_env_path)"
elif $DO_UPLOAD; then
  die "Config di deploy non trovata in $(deploy_env_path).
   Serve un file .env (fuori dal repo) con IPA_STORE_URL, IPA_STORE_EMAIL,
   IPA_STORE_PASSWORD e KITE_WATCH_UDID. Percorso alternativo: KITE_DEPLOY_ENV=/path/.env"
else
  printf '    ⚠︎ %s\n' "config di deploy assente ($(deploy_env_path)): serve comunque KITE_WATCH_UDID"
fi

# Il file vince sull'ambiente, come faceva il `source` di prima; se il file non
# c'è (o non ha la chiave) resta valido un KITE_WATCH_UDID passato a mano.
WATCH_UDID="$(deploy_env_value KITE_WATCH_UDID || true)"
[[ -n "$WATCH_UDID" ]] || WATCH_UDID="${KITE_WATCH_UDID:-}"
[[ -n "$WATCH_UDID" ]] || die "KITE_WATCH_UDID non impostato.
   È l'UDID dell'Apple Watch, il device che il preflight deve cercare nei due profili Ad Hoc:
   se manca dal profilo, l'IPA si installa sull'iPhone e la watch app non compare mai sul
   quadrante, senza alcun errore. Si legge da Xcode → Window → Devices and Simulators
   con l'orologio abbinato all'iPhone collegato. Va in $(deploy_env_path)."
ok "UDID watch atteso nei profili: $WATCH_UDID"
```

E sostituisci per intero il blocco `find_adhoc_profile` + ciclo (righe 84-114) con:

```bash
# Un profilo Ad Hoc è utilizzabile solo se ha tutte e quattro le proprietà:
# application-identifier corrispondente, get-task-allow disattivato (è ciò
# che distingue un Ad Hoc da un profilo di development), non scaduto, e con
# l'UDID dell'Apple Watch fra i device. Le ultime due passavano prima senza
# essere guardate: la scadenza si scopriva all'export dopo venti minuti di
# archive (CODE_SIGN_STYLE = Automatic firma l'archive con il profilo di
# development), il watch mancante non si scopriva affatto.
check_adhoc_profile() {
  local target_bundle="$1" now name plist appid gta iso days
  local best_name="" best_days="" reasons=""
  now=$(date +%s)
  for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" \
             "$HOME/Library/MobileDevice/Provisioning Profiles"; do
    [[ -d "$dir" ]] || continue
    while IFS= read -r -d '' profile; do
      plist=$(security cms -D -i "$profile" 2>/dev/null) || continue
      appid=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' /dev/stdin <<<"$plist" 2>/dev/null) || continue
      [[ "$appid" == "$TEAM_ID.$target_bundle" ]] || continue
      name=$(/usr/libexec/PlistBuddy -c 'Print :Name' /dev/stdin <<<"$plist" 2>/dev/null) || name="(profilo senza nome)"
      gta=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:get-task-allow' /dev/stdin <<<"$plist" 2>/dev/null) || gta="?"
      if [[ "$gta" != "false" ]]; then
        reasons+="   · $name: profilo di development (get-task-allow = $gta)"$'\n'
        continue
      fi
      iso=$(profile_expiration_iso <<<"$plist")
      if ! days=$(profile_days_left "$iso" "$now"); then
        reasons+="   · $name: ExpirationDate assente o illeggibile ('$iso')"$'\n'
        continue
      fi
      if (( days < 0 )); then
        reasons+="   · $name: scaduto da $(( -days )) giorni ($iso)"$'\n'
        continue
      fi
      if ! profile_has_device "$WATCH_UDID" <<<"$plist"; then
        reasons+="   · $name: l'UDID del watch non è fra i $(profile_devices <<<"$plist" | wc -l | tr -d ' ') device del profilo"$'\n'
        continue
      fi
      best_name="$name"
      best_days="$days"
      break
    done < <(find "$dir" -name '*.mobileprovision' -print0 2>/dev/null)
    [[ -n "$best_name" ]] && break
  done
  [[ -n "$best_name" ]] || die "Nessun profilo Ad Hoc utilizzabile per $target_bundle.
${reasons:-   (nessun profilo installato con application-identifier $TEAM_ID.$target_bundle)}
   Rigenera il profilo su https://developer.apple.com/account/resources/profiles/list
   con iPhone E Apple Watch selezionati, scaricalo e aprilo con doppio click.
   Aggiungere un device richiede di rigenerare entrambi i profili: non si aggiornano da soli."
  printf '%s|%s' "$best_name" "$best_days"
}

for b in "$BUNDLE_ID" "$WATCH_BUNDLE_ID"; do
  found=$(check_adhoc_profile "$b")
  ok "profilo Ad Hoc per $b: ${found%|*} (scade fra ${found#*|} giorni, watch incluso)"
  if (( ${found#*|} <= PROFILE_WARN_DAYS )); then
    printf '    ⚠︎ meno di %s giorni: rigeneralo prima del prossimo giro\n' "$PROFILE_WARN_DAYS"
  fi
done
```

Nella sezione upload (righe 184-190) si leggono le credenziali — qui e non prima, e si cancellano appena il cookie di sessione esiste.

```bash
say "Upload su IPA Store (app id $APP_ID)"
# Solo ora le credenziali lasciano il disco, e come variabili di shell non
# esportate: non entrano nell'ambiente di curl né di nessun altro figlio.
load_deploy_env IPA_STORE_URL IPA_STORE_EMAIL IPA_STORE_PASSWORD \
  || die "Config di deploy non leggibile: $(deploy_env_path)"
[[ -n "${IPA_STORE_URL:-}" && -n "${IPA_STORE_EMAIL:-}" && -n "${IPA_STORE_PASSWORD:-}" ]] \
  || die "IPA_STORE_URL, IPA_STORE_EMAIL o IPA_STORE_PASSWORD mancanti in $(deploy_env_path)"
IPA_STORE_URL="${IPA_STORE_URL%/}"
```

E subito dopo la POST di login, prima di controllarne l'esito:

```bash
# La sessione ora vive nel cookie: le credenziali non servono più a nessuno,
# e il resto dello script (upload, bump, git) gira senza averle in memoria.
unset IPA_STORE_EMAIL IPA_STORE_PASSWORD
```

E il messaggio finale (righe 229-231) resta identico: `$IPA_STORE_URL` è una variabile dello script.

In `DEPLOY.md`, la tabella Coordinate (righe 6-19) diventa:

```markdown
| Campo | Valore |
|---|---|
| Bundle ID | `com.enzocorsiero.kite` |
| Bundle ID watch | `com.enzocorsiero.kite.watchkitapp` |
| Apple Team ID | `25T7KR6CEZ` |
| IPA Store | URL nel file credenziali (`IPA_STORE_URL`) |
| App ID sullo store | _da assegnare alla creazione_ |
| File credenziali | `~/Projects/Personal/ipa-store/credentials/.env`, oppure il percorso in `KITE_DEPLOY_ENV` |
| Chiavi richieste | `IPA_STORE_URL`, `IPA_STORE_EMAIL`, `IPA_STORE_PASSWORD`, `KITE_WATCH_UDID` |
| Profili Ad Hoc | _da creare, vedi sotto_ |
| Scadenza profili | 12 mesi — la controlla il preflight, non serve annotarla |

Il repo è pubblico: né le credenziali né l'URL dello store vanno scritti qui
o negli script. Vivono tutti nel file credenziali, fuori dall'albero di lavoro.
```

La sezione "4. Creare l'app sullo store" (righe 87-91) perde l'URL:

```markdown
### 4. Creare l'app sullo store

Dal pannello admin dello store (`$IPA_STORE_URL/admin`) oppure via API. L'id
assegnato va poi passato con `--app-id`. Caricare anche un'icona PNG 512×512:
senza, durante l'installazione OTA compare un riquadro vuoto.
```

E l'elenco "Cosa controlla il preflight" (righe 104-115) guadagna le due voci nuove:

```markdown
- **config di deploy** leggibile (`IPA_STORE_URL`, credenziali, `KITE_WATCH_UDID`)
- **certificato di distribuzione** nel keychain
- **entrambi i profili Ad Hoc** installati, con `get-task-allow = false`,
  **non scaduti** (avviso sotto i 21 giorni) e con **l'UDID dell'Apple Watch
  fra i device**: è l'unico controllo che intercetta il caso in cui l'app si
  installa sul telefono e sul quadrante non compare nulla, senza errori
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
chmod +x scripts/lib/deploy_lib_test.sh
bash -n scripts/deploy_adhoc.sh && bash -n scripts/lib/deploy_lib.sh
bash scripts/lib/deploy_lib_test.sh
flutter test test/tool/release_config_test.dart
KITE_DEPLOY_ENV=/dev/null ./scripts/deploy_adhoc.sh --no-upload 2>&1 | head -20
```

La suite bash stampa `14 passati, 0 falliti` ed esce 0; `flutter test` è verde. L'ultimo comando si ferma nel preflight con `✗ KITE_WATCH_UDID non impostato.` e le istruzioni — prova che il controllo nuovo è davvero sulla strada del deploy e non solo nel test. Con il file credenziali reale il preflight prosegue e stampa per ciascun bundle `profilo Ad Hoc per …: Kite Ad Hoc (scade fra N giorni, watch incluso)`.

- [ ] **Step 5: Commit**

```bash
git add scripts/lib/deploy_lib.sh scripts/lib/deploy_lib_test.sh \
  scripts/deploy_adhoc.sh DEPLOY.md test/tool/release_config_test.dart
git commit -m "$(cat <<'EOF'
fix(deploy): preflight guarda scadenza e device dei profili, host fuori dal repo

Il preflight accettava qualunque profilo con ProvisionedDevices presente e
non leggeva mai ExpirationDate: profilo senza il watch = app assente dal
quadrante senza errori, profilo scaduto = export fallito dopo l'archive.
Ora l'UDID del watch (KITE_WATCH_UDID) e la scadenza sono condizioni del
preflight, con avviso sotto i 21 giorni. La logica pura vive in
scripts/lib/deploy_lib.sh con la sua suite bash. L'URL dello store OTA e del
suo pannello admin escono da script e DEPLOY.md: repo pubblico.

Chiude: N123, N205, N206

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E11.7: Credenziali senza heredoc, bump del build number onesto, commit del bump path-limited

**Chiude:** N119, N120, N204
**Files:**
- Modify: `scripts/lib/deploy_lib.sh` (funzioni nuove in coda: `json_login_body`, `pubspec_version`, `version_name`, `version_build`, `next_build_number`, `set_pubspec_build`, `commit_bump`)
- Modify: `scripts/lib/deploy_lib_test.sh` (undici casi nuovi in coda, prima del riepilogo)
- Modify: `scripts/deploy_adhoc.sh:116-125` (build number dalla libreria), `:178-182` (`--no-upload`), `:195-203` (body del login), `:222-227` (bump e commit)
- Modify: `DEPLOY.md:28-35` (cosa fa davvero `--no-upload`)
- Modify: `test/tool/release_config_test.dart` (nuovo gruppo `Deploy Ad Hoc — credenziali, bump e commit (N119, N120, N204)`)
- Test: `scripts/lib/deploy_lib_test.sh`, `test/tool/release_config_test.dart`
**Interfaces:**
- Consumes: `scripts/lib/deploy_lib.sh` e la sua suite, creati in E11.6; `scripts/deploy_adhoc.sh` già ripulito dall'host privato.
- Produces: `json_login_body <email> <password>` (JSON su stdout, una riga), `next_build_number <pubspec>` (exit 2 se la versione non finisce con `+<numero>`), `set_pubspec_build <pubspec> <name> <build>`, `commit_bump <build>` (commit del solo `pubspec.yaml`, exit ≠ 0 se fallisce). E11.8 riusa `next_build_number`, `set_pubspec_build` e `commit_bump` per la pipeline TestFlight.

**Tre modi di perdere una giornata.** (1) `scripts/deploy_adhoc.sh:199-201` interpola email e password dentro un heredoc **non quotato**: una password con `"`, `\` o `$` produce un JSON invalido, il server risponde 400 e lo script dice `Login all'IPA Store fallito (HTTP 400)` — che sembra un problema dello store, non della password. (2) `:225` fa `git add pubspec.yaml && git commit … || true`: il commit trascina qualunque file fosse già in stage, e se un hook lo rifiuta lo script stampa comunque `Fatto` lasciando `pubspec.yaml` bumpato ma non committato — cioè una build sullo store non tracciabile a un commit. È lo stesso pattern che `DEPLOY.md:47-48` critica nello script di Fuel. (3) `--no-upload` costruisce l'IPA con `NEW_BUILD` ma esce prima del bump (`:178-182`): il deploy successivo genera una **seconda** build con lo stesso `CFBundleVersion` e codice diverso — iOS e watchOS le considerano identiche, la watch app non si aggiorna e l'OTA può non reinstallare. Esattamente la collisione che il controllo di `:160-164` esiste per evitare.

- [ ] **Step 1: Scrivi il test che fallisce**

Aggiungi in `scripts/lib/deploy_lib_test.sh`, **prima** delle due righe finali di riepilogo:

```bash
echo 'json_login_body'
# Una password realistica generata da un password manager: virgolette,
# backslash, dollaro, backtick e spazio. Nell'heredoc non quotato di prima
# ognuno di questi rompeva il body (il dollaro veniva pure espanso da bash).
BAD_PASS='p"a\s$w`o rd'
BODY=$(json_login_body 'rider+kite@example.test' "$BAD_PASS")
check 'email round-trip' 'rider+kite@example.test' \
  "$(printf '%s' "$BODY" | python3 -c 'import json,sys; print(json.load(sys.stdin)["email"])')"
check 'password round-trip con caratteri speciali' "$BAD_PASS" \
  "$(printf '%s' "$BODY" | python3 -c 'import json,sys; print(json.load(sys.stdin)["password"])')"
check 'body su una riga sola' '1' "$(printf '%s\n' "$BODY" | wc -l | tr -d ' ')"

echo 'next_build_number / set_pubspec_build'
TMP_PUBSPEC=$(mktemp)
printf 'name: kite\nversion: 1.0.0+3\n' >"$TMP_PUBSPEC"
check 'build successivo' '4' "$(next_build_number "$TMP_PUBSPEC")"
check 'nome della versione' '1.0.0' "$(version_name "$(pubspec_version "$TMP_PUBSPEC")")"
set_pubspec_build "$TMP_PUBSPEC" '1.0.0' '4'
check 'pubspec riscritto' 'version: 1.0.0+4' "$(grep '^version:' "$TMP_PUBSPEC")"
printf 'name: kite\nversion: 1.0.0\n' >"$TMP_PUBSPEC"
next_build_number "$TMP_PUBSPEC" >/dev/null
check 'versione senza +N: errore, non build 1' '2' "$?"
rm -f "$TMP_PUBSPEC"

echo 'commit_bump'
REPO=$(mktemp -d)
(
  cd "$REPO" || exit 9
  git init -q .
  git config user.email 'test@example.invalid'
  git config user.name 'Test'
  printf 'version: 1.0.0+3\n' >pubspec.yaml
  printf 'x\n' >altro.txt
  git add pubspec.yaml altro.txt
  git commit -q -m 'initial'
  printf 'version: 1.0.0+4\n' >pubspec.yaml
  printf 'modificato\n' >altro.txt
  git add altro.txt   # file già in stage: lo scenario del difetto
  commit_bump 4
)
check 'commit riuscito' '0' "$?"
check 'messaggio del commit' 'bump: build 4' "$(git -C "$REPO" log -1 --pretty=%s)"
check 'il commit tocca solo pubspec.yaml' 'pubspec.yaml' \
  "$(git -C "$REPO" show --name-only --pretty=format: HEAD | tr -d '\n')"
check 'il file già in stage resta in stage' 'altro.txt' \
  "$(git -C "$REPO" diff --cached --name-only | tr -d '\n')"
rm -rf "$REPO"
```

E in coda a `test/tool/release_config_test.dart`, dentro `main()`:

```dart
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
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
bash scripts/lib/deploy_lib_test.sh
flutter test test/tool/release_config_test.dart --plain-name 'credenziali, bump e commit'
```

La suite bash muore alla prima riga nuova: `scripts/lib/deploy_lib_test.sh: line …: json_login_body: command not found` (e i `check` successivi falliscono con valori vuoti). I quattro test Dart falliscono: `Expected: contains 'json_login_body'`, `Expected: an empty iterable / Actual: ['  git add pubspec.yaml && git commit -q -m "bump: build $NEW_BUILD" || true']`, `Expected: contains 'git commit -q -m "bump: build $1" -- pubspec.yaml'`, `Expected: contains 'set_pubspec_build'`.

- [ ] **Step 3: Implementazione minima**

Aggiungi in coda a `scripts/lib/deploy_lib.sh`:

```bash
# ------------------------------------------------------------------ JSON
# Le credenziali non si interpolano mai a mano in un letterale JSON: una
# password con " \ o $ produce un body invalido e un 400 che sembra un
# problema del server. jq (in /usr/bin su macOS) fa l'escaping corretto;
# python3 è il ripiego.
json_login_body() { # $1 = email, $2 = password
  if command -v jq >/dev/null 2>&1; then
    jq -cn --arg email "$1" --arg password "$2" '{email: $email, password: $password}'
  else
    KITE_JSON_EMAIL="$1" KITE_JSON_PASSWORD="$2" python3 -c \
      'import json, os; print(json.dumps({"email": os.environ["KITE_JSON_EMAIL"], "password": os.environ["KITE_JSON_PASSWORD"]}))'
  fi
}

# -------------------------------------------------------- versione e bump
pubspec_version() { # $1 = percorso di pubspec.yaml
  /usr/bin/grep '^version:' "$1" | head -1 | /usr/bin/sed 's/^version:[[:space:]]*//'
}

version_name()  { printf '%s' "${1%%+*}"; }
version_build() { printf '%s' "${1##*+}"; }

# Build successivo. Exit 2 se la versione non ha la forma <nome>+<numero>:
# meglio fermarsi che partire da un "1" inventato.
next_build_number() { # $1 = percorso di pubspec.yaml
  local version build
  version="$(pubspec_version "$1")"
  build="$(version_build "$version")"
  [[ "$build" =~ ^[0-9]+$ ]] || return 2
  printf '%s' $((build + 1))
}

set_pubspec_build() { # $1 = pubspec, $2 = nome versione, $3 = build
  /usr/bin/sed -i '' "s/^version: .*/version: ${2}+${3}/" "$1"
}

# Commit del solo pubspec.yaml. Il pathspec è la differenza fra "bump: build
# N" e "bump: build N + qualunque cosa fosse in stage": senza, il commit
# porta con sé lavoro non correlato con un messaggio che non lo nomina.
# Nessun `|| true`: un commit fallito (hook, branch protetto, identità git
# assente) deve risalire al chiamante, non finire sotto un "Fatto".
commit_bump() { # $1 = build number
  git commit -q -m "bump: build $1" -- pubspec.yaml
}
```

In `scripts/deploy_adhoc.sh`, il calcolo del build number (righe 116-125) diventa:

```bash
# ------------------------------------------------------------------- build
# Il build number sale in memoria; pubspec.yaml viene toccato solo dopo che
# la IPA esiste. Il commit, invece, solo dopo un upload riuscito: un
# tentativo fallito non deve lasciare un commit "bump" per una build che
# nessuno ha mai visto.
CURRENT_VERSION=$(pubspec_version pubspec.yaml)
VERSION_NAME=$(version_name "$CURRENT_VERSION")
CURRENT_BUILD=$(version_build "$CURRENT_VERSION")
NEW_BUILD=$(next_build_number pubspec.yaml) \
  || die "Versione '$CURRENT_VERSION' senza +<numero> in pubspec.yaml: correggila a mano."
```

Il ramo `--no-upload` (righe 178-182):

```bash
if ! $DO_UPLOAD; then
  # La IPA appena prodotta porta CFBundleVersion = NEW_BUILD. Se pubspec
  # restasse indietro, il prossimo giro produrrebbe una seconda build con lo
  # stesso numero e codice diverso: iOS e watchOS le trattano come identiche,
  # la watch app non si aggiorna e l'OTA può non reinstallare. Il numero è
  # bruciato, quindi si bumpa subito — ma senza commit, che resta legato a
  # un upload riuscito.
  set_pubspec_build pubspec.yaml "$VERSION_NAME" "$NEW_BUILD"
  say "Fatto (nessun upload richiesto)"
  echo "  $IPA_PATH"
  echo "  pubspec.yaml → ${VERSION_NAME}+${NEW_BUILD} (non committato: il build $NEW_BUILD è ormai bruciato)"
  exit 0
fi
```

Il login (righe 195-203):

```bash
# Le credenziali viaggiano su stdin, mai in argv: la riga di comando di curl
# è leggibile da qualunque processo della macchina. E il body lo costruisce
# jq, non un heredoc: una password con " \ o $ romperebbe il JSON.
CODE=$(json_login_body "$IPA_STORE_EMAIL" "$IPA_STORE_PASSWORD" \
  | curl -s -o /dev/null -w '%{http_code}' -X POST "$IPA_STORE_URL/api/auth/login" \
      -H 'Content-Type: application/json' --data-binary @- -c "$COOKIE")
[[ "$CODE" == "200" ]] || die "Login all'IPA Store fallito (HTTP $CODE).
   Se è 400, controlla le credenziali in $(deploy_env_path): il body è JSON valido per costruzione."
```

Il bump finale (righe 222-227):

```bash
# ------------------------------------------------- bump, solo ora che è andata
set_pubspec_build pubspec.yaml "$VERSION_NAME" "$NEW_BUILD"
ok "pubspec.yaml → ${VERSION_NAME}+${NEW_BUILD}"
if $DO_COMMIT; then
  commit_bump "$NEW_BUILD" || die "Commit del bump fallito (hook? identità git?).
   pubspec.yaml è già a ${VERSION_NAME}+${NEW_BUILD} sul disco e la build $NEW_BUILD è sullo
   store: committalo a mano, altrimenti quella build non è tracciabile a un commit."
  ok "commit $(git rev-parse --short HEAD) su $(git rev-parse --abbrev-ref HEAD)"
fi
```

In `DEPLOY.md`, la sezione del comando (righe 28-35):

````markdown
Solo build locale, senza upload:

```bash
./scripts/deploy_adhoc.sh --no-upload
```

Lo script fa preflight, build, verifica del pacchetto, upload, e **solo a
upload riuscito** committa il bump del build number. Il numero, invece, si
incrementa in `pubspec.yaml` non appena la IPA esiste — anche con
`--no-upload`: quella IPA porta già il numero nuovo, e riusarlo per una
build diversa significa una watch app che non si aggiorna e un OTA che non
reinstalla, senza alcun errore visibile.
````

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
bash -n scripts/deploy_adhoc.sh && bash -n scripts/lib/deploy_lib.sh
bash scripts/lib/deploy_lib_test.sh
flutter test test/tool/release_config_test.dart
# Il body del login è valido anche con una password ostile:
bash -c 'source scripts/lib/deploy_lib.sh; json_login_body "a@b.test" "p\"a\\s\$w o rd"' \
  | python3 -m json.tool
```

La suite bash stampa `25 passati, 0 falliti`; `flutter test` è verde; l'ultimo comando stampa il JSON indentato invece di `Expecting value`. Il deploy reale successivo (`./scripts/deploy_adhoc.sh --app-id N`) chiude con `commit <sha> su feat/release-readiness` e `git show --name-only HEAD` elenca il solo `pubspec.yaml`.

- [ ] **Step 5: Commit**

```bash
git add scripts/lib/deploy_lib.sh scripts/lib/deploy_lib_test.sh \
  scripts/deploy_adhoc.sh DEPLOY.md test/tool/release_config_test.dart
git commit -m "$(cat <<'EOF'
fix(deploy): credenziali via jq, commit del bump path-limited, --no-upload onesto

Il body del login era un heredoc non quotato: una password con " \ o $
usciva come JSON invalido e lo script accusava il server (HTTP 400). Il
commit "bump" non era path-limited e finiva con || true: portava con sé i
file in stage e passava per riuscito anche quando falliva. --no-upload
produceva una IPA con build N+1 senza bumpare pubspec, cioè due artefatti
diversi con lo stesso CFBundleVersion.

Chiude: N119, N120, N204

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E11.8: Pipeline TestFlight/App Store — `ExportOptions-AppStore.plist`, gate `analyze`+`test`, simboli caricati

**Chiude:** N197
**Files:**
- Create: `ios/ExportOptions-AppStore.plist`
- Create: `scripts/deploy_testflight.sh`
- Modify: `scripts/lib/deploy_lib.sh` (funzioni nuove: `verify_bundle_plists`, `verify_bundle_entitlements`)
- Modify: `scripts/lib/deploy_lib_test.sh` (cinque casi nuovi, prima del riepilogo)
- Modify: `scripts/deploy_adhoc.sh:136-176` (usa le due funzioni invece dei controlli inline)
- Modify: `DEPLOY.md:1-4` (titolo e cappello: due percorsi, non uno), nuova sezione finale `## TestFlight e App Store`
- Modify: `test/tool/release_config_test.dart` (nuovo gruppo `Pipeline App Store (N197)`)
- Test: `scripts/lib/deploy_lib_test.sh`, `test/tool/release_config_test.dart`
**Interfaces:**
- Consumes: `scripts/lib/deploy_lib.sh` (E11.6) con `next_build_number`, `set_pubspec_build`, `commit_bump` (E11.7); `ios/ExportOptions-AdHoc.plist` come modello del formato.
- Produces: `ios/ExportOptions-AppStore.plist` (`method = app-store-connect`, `uploadSymbols = true`) e `scripts/deploy_testflight.sh` — usati da E11.10 (checklist pre-submit) ed E13 (U19, validazione dell'archive prima del primo upload). Produce inoltre `verify_bundle_plists <Runner.app>` (stampa il `CFBundleVersion` verificato) e `verify_bundle_entitlements <Runner.app>`, condivise dai due script di deploy.

**Prerequisito [UTENTE]:** chiave App Store Connect API (App Store Connect → Users and Access → Integrations → App Store Connect API → **+**, ruolo *App Manager*): scaricare il `.p8` (**una sola volta**) in `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8` e aggiungere `ASC_KEY_ID=…` e `ASC_ISSUER_ID=…` al file credenziali di E11.6. Serve inoltre il record dell'app su App Store Connect (E13, U4): senza, l'upload viene rifiutato con `No suitable application records were found`. Il task compila e passa i test senza nulla di tutto ciò.

**Cosa manca oggi.** L'unico percorso di build è l'export Ad Hoc: `ios/ExportOptions-AdHoc.plist:7` dichiara `release-testing`, non esiste alcun `ExportOptions` App Store, nessun fastlane, nessun `altool`, e `uploadSymbols` è `false` — i crash report di TestFlight arriverebbero senza simboli. Ad Hoc regge 100 device: per far provare l'app a più rider, o semplicemente per mandarla in review, l'unica strada è Xcode Organizer a mano, senza che nulla garantisca che quella build passi `flutter analyze` e `flutter test`. Il gate va **prima** dell'archive perché un build number caricato su App Store Connect non si riusa: una build rotta brucia un numero e venti minuti.

- [ ] **Step 1: Scrivi il test che fallisce**

Aggiungi in `scripts/lib/deploy_lib_test.sh`, prima del riepilogo:

```bash
echo 'verify_bundle_plists'
fake_bundle() { # $1 = dir, $2 = versione host, $3 = versione watch, $4 = "location"|"nessuno"|"senza-watch"
  local root="$1"
  mkdir -p "$root/Payload/Runner.app"
  /usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $2" \
    "$root/Payload/Runner.app/Info.plist" >/dev/null
  [[ "$4" == 'senza-watch' ]] && return 0
  mkdir -p "$root/Payload/Runner.app/Watch/KiteWatch.app"
  local plist="$root/Payload/Runner.app/Watch/KiteWatch.app/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $3" "$plist" >/dev/null
  if [[ "$4" == 'location' ]]; then
    /usr/libexec/PlistBuddy -c 'Add :UIBackgroundModes array' \
      -c 'Add :UIBackgroundModes:0 string location' "$plist" >/dev/null
  fi
}

B1=$(mktemp -d); fake_bundle "$B1" 7 7 location
check 'bundle coerente: stampa la versione verificata' '7' \
  "$(verify_bundle_plists "$B1/Payload/Runner.app" 2>/dev/null)"
B2=$(mktemp -d); fake_bundle "$B2" 7 7 senza-watch
verify_bundle_plists "$B2/Payload/Runner.app" >/dev/null 2>&1
check 'watch app assente: fallisce' '1' "$?"
B3=$(mktemp -d); fake_bundle "$B3" 7 7 nessuno
verify_bundle_plists "$B3/Payload/Runner.app" >/dev/null 2>&1
check 'watch senza UIBackgroundModes:location: fallisce' '1' "$?"
B4=$(mktemp -d); fake_bundle "$B4" 8 7 location
verify_bundle_plists "$B4/Payload/Runner.app" >/dev/null 2>&1
check 'versioni disallineate host/watch: fallisce' '1' "$?"

echo 'verify_bundle_entitlements'
verify_bundle_entitlements "$B1/Payload/Runner.app" >/dev/null 2>&1
check 'bundle non firmato: fallisce invece di passare in silenzio' '1' "$?"
rm -rf "$B1" "$B2" "$B3" "$B4"
```

E in coda a `test/tool/release_config_test.dart`, dentro `main()`:

```dart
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
      final int analyze = body.indexOf('flutter analyze');
      final int tests = body.indexOf('flutter test');
      final int build = body.indexOf('flutter build ipa');
      expect(analyze, isNot(-1));
      expect(tests, greaterThan(analyze));
      expect(build, greaterThan(tests),
          reason: 'un build number caricato su App Store Connect non si riusa: '
              'il gate deve stare prima dell\'archive');
      final Iterable<String> gateLines = body
          .split('\n')
          .where((String l) => l.contains('flutter analyze') || l.contains('flutter test'));
      expect(gateLines.where((String l) => l.contains('|| true')), isEmpty);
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

    test('DEPLOY.md documenta entrambi i percorsi', () {
      final String doc = File('DEPLOY.md').readAsStringSync();
      expect(doc, contains('TestFlight'));
      expect(doc, contains('scripts/deploy_testflight.sh'));
    });
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
bash scripts/lib/deploy_lib_test.sh
flutter test test/tool/release_config_test.dart --plain-name 'Pipeline App Store'
```

La suite bash fallisce sui cinque casi nuovi (`verify_bundle_plists: command not found`, quindi `atteso: [7] ottenuto: []` e `atteso: [1] ottenuto: [127]`). I test Dart: i primi due con `PathNotFoundException: … 'ios/ExportOptions-AppStore.plist'` e `… 'scripts/deploy_testflight.sh'`, il quarto con `Expected: contains 'verify_bundle_plists'`, il quinto con `Expected: contains 'TestFlight'`.

- [ ] **Step 3: Implementazione minima**

Aggiungi in coda a `scripts/lib/deploy_lib.sh`:

```bash
# --------------------------------------------------- verifica del pacchetto
# Tre difetti passano build e firma e si manifestano solo sul device: watch
# app assente dall'IPA, background mode del watch mancante, versioni
# disallineate. Valgono identici per l'IPA Ad Hoc e per quella App Store,
# quindi vivono qui e non in uno dei due script.
# Stampa su stdout il CFBundleVersion verificato; diagnosi su stderr.
verify_bundle_plists() { # $1 = percorso di Payload/Runner.app
  local app="$1" watch="$1/Watch/KiteWatch.app" host_v watch_v
  if [[ ! -d "$watch" ]]; then
    echo "✗ La watch app non è dentro l'IPA ($watch): sul polso non arriverebbe nulla, e nessun errore lo direbbe" >&2
    return 1
  fi
  # CoreLocation, non WatchKit, decide se l'app può tenere su il GPS: il
  # setter di allowsBackgroundLocationUpdates fa un assert su
  # CLClientIsBackgroundable, che legge UIBackgroundModes. WKBackgroundModes
  # non lo soddisfa: senza questa chiave l'app abortisce (SIGABRT) al primo
  # Start, sul device e solo lì.
  if ! /usr/libexec/PlistBuddy -c 'Print :UIBackgroundModes' "$watch/Info.plist" 2>/dev/null \
       | grep -q 'location'; then
    echo "✗ UIBackgroundModes:location assente dall'Info.plist del watch: al tap su Start l'app crasha (assert CoreLocation: \"Application must support the location background mode\")" >&2
    return 1
  fi
  host_v=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Info.plist" 2>/dev/null) \
    || { echo "✗ CFBundleVersion illeggibile in $app/Info.plist" >&2; return 1; }
  watch_v=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$watch/Info.plist" 2>/dev/null) \
    || { echo "✗ CFBundleVersion illeggibile in $watch/Info.plist" >&2; return 1; }
  if [[ "$host_v" != "$watch_v" ]]; then
    echo "✗ Versioni disallineate (host $host_v, watch $watch_v): l'app sul polso non si aggiornerebbe" >&2
    return 1
  fi
  printf '%s' "$host_v"
}

# Entitlements che falliscono a runtime, mai in build. Nessun `|| true`:
# se codesign non riesce a leggerle, la risposta è "non lo so", non "ok".
verify_bundle_entitlements() { # $1 = percorso di Payload/Runner.app
  local app="$1" ent watch_ent
  ent=$(codesign -dv --entitlements :- "$app" 2>/dev/null) \
    || { echo "✗ Entitlements dell'app host illeggibili (bundle non firmato?)" >&2; return 1; }
  grep -q 'com.apple.developer.applesignin' <<<"$ent" \
    || { echo "✗ Sign in with Apple assente dalle entitlements: il login fallirebbe a runtime, non in build" >&2; return 1; }
  grep -q 'com.apple.developer.healthkit' <<<"$ent" \
    || { echo "✗ HealthKit assente dalle entitlements dell'app host" >&2; return 1; }
  watch_ent=$(codesign -dv --entitlements :- "$app/Watch/KiteWatch.app" 2>/dev/null) \
    || { echo "✗ Entitlements del watch illeggibili (bundle non firmato?)" >&2; return 1; }
  grep -q 'com.apple.developer.healthkit' <<<"$watch_ent" \
    || { echo "✗ HealthKit assente dalle entitlements del watch: niente workout session, niente tracking" >&2; return 1; }
}
```

In `scripts/deploy_adhoc.sh` il blocco di verifica (righe 136-176) si riduce a:

```bash
# ------------------------------------------------------- verifica dell'IPA
say "Verifica del pacchetto"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
unzip -q "$IPA_PATH" -d "$WORK"
APP="$WORK/Payload/Runner.app"

BUNDLE_V=$(verify_bundle_plists "$APP") || die "Verifica del pacchetto fallita (motivo qui sopra)"
ok "watch app presente, background mode location, versioni allineate: $BUNDLE_V"
verify_bundle_entitlements "$APP" || die "Verifica delle entitlements fallita (motivo qui sopra)"
ok "entitlements: applesignin + healthkit (host), healthkit (watch)"
```

Crea `ios/ExportOptions-AppStore.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<!-- "app-store-connect" è il nome moderno di app-store (Xcode 15.3+),
	     come "release-testing" lo è di ad-hoc. -->
	<key>method</key>
	<string>app-store-connect</string>

	<key>teamID</key>
	<string>25T7KR6CEZ</string>

	<!--
		Firma automatica, a differenza dell'Ad Hoc: i target sono già su
		CODE_SIGN_STYLE = Automatic nel pbxproj e i profili App Store non
		hanno device da elencare, quindi non c'è nulla da tenere allineato
		a mano. Richiede l'account del team attivo in Xcode → Settings →
		Accounts.
	-->
	<key>signingStyle</key>
	<string>automatic</string>

	<!--
		I dSYM vanno caricati: senza, i crash report di TestFlight e
		Organizer arrivano come indirizzi esadecimali. È la differenza
		principale rispetto all'export Ad Hoc, dove i simboli restano in
		locale.
	-->
	<key>uploadSymbols</key>
	<true/>

	<key>stripSwiftSymbols</key>
	<true/>

	<!-- Esporta soltanto: l'upload lo fa xcrun altool dallo script, che può
	     validare prima e riprovare senza rifare l'archive. -->
	<key>destination</key>
	<string>export</string>

	<key>manageAppVersionAndBuildNumber</key>
	<false/>
</dict>
</plist>
```

Crea `scripts/deploy_testflight.sh` (`chmod +x`):

```bash
#!/usr/bin/env bash
#
# Build App Store di Kite (iPhone + watch app) e upload su App Store Connect
# per TestFlight o per la submission.
#
#   ./scripts/deploy_testflight.sh
#   ./scripts/deploy_testflight.sh --validate-only   # valida, non carica
#   ./scripts/deploy_testflight.sh --no-commit       # nessun commit del bump
#
# Differenze rispetto a deploy_adhoc.sh: nessun profilo Ad Hoc da controllare
# (firma automatica), export con ios/ExportOptions-AppStore.plist,
# uploadSymbols = true, e un gate `flutter analyze` + `flutter test` PRIMA
# dell'archive — un build number caricato su App Store Connect non si riusa,
# quindi una build rotta brucia un numero e venti minuti.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$PWD"

# shellcheck source=scripts/lib/deploy_lib.sh
source "$ROOT/scripts/lib/deploy_lib.sh"

readonly TEAM_ID="25T7KR6CEZ"
readonly EXPORT_OPTIONS="ios/ExportOptions-AppStore.plist"
readonly ENV_APP=".env.app"
readonly MIN_FREE_GB=8

DO_UPLOAD=true
DO_COMMIT=true

while [[ $# -gt 0 ]]; do
  case "$1" in
    --validate-only) DO_UPLOAD=false; shift ;;
    --no-commit)     DO_COMMIT=false; shift ;;
    -h|--help)
      sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) echo "✗ Argomento sconosciuto: $1" >&2; exit 1 ;;
  esac
done

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
ok()  { printf '  ✓ %s\n' "$*"; }
die() { printf '\n✗ %s\n' "$*" >&2; exit 1; }

# ------------------------------------------------------------------- gate
# Prima di tutto, perché è la parte che costa secondi e salva ore.
say "Gate: analyze + test"
flutter analyze || die "flutter analyze ha trovato problemi: si risolvono prima di caricare una build."
flutter test    || die "Test rossi: nessuna build parte da qui."
ok "analyze pulito, test verdi"

# -------------------------------------------------------------- preflight
say "Preflight"

FREE_GB=$(df -g "$ROOT" | awk 'NR==2 {print $4}')
[[ "$FREE_GB" -ge "$MIN_FREE_GB" ]] \
  || die "Solo ${FREE_GB} GB liberi, ne servono ≥ ${MIN_FREE_GB}."
ok "disco: ${FREE_GB} GB liberi"

[[ -f "$ENV_APP" ]] || die "$ENV_APP mancante: genera con tool/gen_env_app.sh"
grep -q '^SUPABASE_URL=' "$ENV_APP" && grep -q '^SUPABASE_ANON_KEY=' "$ENV_APP" \
  || die "$ENV_APP non contiene SUPABASE_URL e SUPABASE_ANON_KEY"
ok "$ENV_APP presente"

[[ -f "$EXPORT_OPTIONS" ]] || die "$EXPORT_OPTIONS mancante"
ok "ExportOptions App Store presente"

security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Distribution.*$TEAM_ID" \
  || die "Nessuna identità 'Apple Distribution' del team $TEAM_ID nel keychain"
ok "certificato di distribuzione presente"

grep -q 'ITSAppUsesNonExemptEncryption' ios/Runner/Info.plist \
  && ok "ITSAppUsesNonExemptEncryption dichiarata" \
  || printf '    ⚠︎ %s\n' "ITSAppUsesNonExemptEncryption assente da ios/Runner/Info.plist: App Store Connect chiederà la conformità crittografica a ogni build"

# La chiave serve anche con --validate-only: altool la richiede per
# entrambe le operazioni.
load_deploy_env ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH \
  || die "Config di deploy non trovata in $(deploy_env_path)"
[[ -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]] \
  || die "ASC_KEY_ID / ASC_ISSUER_ID mancanti in $(deploy_env_path).
   Si creano su App Store Connect → Users and Access → Integrations → App Store Connect API."
ASC_KEY_FILE="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
[[ -f "$ASC_KEY_FILE" ]] \
  || die "Chiave API non trovata in $ASC_KEY_FILE.
   Il .p8 è scaricabile una sola volta: se è perduto, revoca la chiave e creane un'altra."
ok "chiave App Store Connect: $ASC_KEY_ID"

# ------------------------------------------------------------------ build
CURRENT_VERSION=$(pubspec_version pubspec.yaml)
VERSION_NAME=$(version_name "$CURRENT_VERSION")
NEW_BUILD=$(next_build_number pubspec.yaml) \
  || die "Versione '$CURRENT_VERSION' senza +<numero> in pubspec.yaml"

say "Build $VERSION_NAME ($(version_build "$CURRENT_VERSION") → $NEW_BUILD)"
flutter build ipa \
  --release \
  --build-number="$NEW_BUILD" \
  --dart-define-from-file="$ENV_APP" \
  --export-options-plist="$EXPORT_OPTIONS"

IPA_PATH=$(find build/ios/ipa -name '*.ipa' -maxdepth 1 2>/dev/null | head -1)
[[ -n "$IPA_PATH" ]] || die "Nessuna IPA prodotta in build/ios/ipa"
ok "IPA: $IPA_PATH ($(du -h "$IPA_PATH" | cut -f1))"

# ------------------------------------------------- verifica del pacchetto
say "Verifica del pacchetto"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
unzip -q "$IPA_PATH" -d "$WORK"
APP="$WORK/Payload/Runner.app"

BUNDLE_V=$(verify_bundle_plists "$APP") || die "Verifica del pacchetto fallita (motivo qui sopra)"
ok "watch app presente, background mode location, versioni allineate: $BUNDLE_V"
verify_bundle_entitlements "$APP" || die "Verifica delle entitlements fallita (motivo qui sopra)"
ok "entitlements: applesignin + healthkit (host), healthkit (watch)"

# ------------------------------------------------ validazione e caricamento
# La validazione intercetta prima dell'upload ciò che App Store Connect
# segnalerebbe via mail ore dopo: entitlement mancanti, icona non conforme,
# versione del watch disallineata, conformità crittografica non dichiarata.
say "Validazione su App Store Connect"
xcrun altool --validate-app -f "$IPA_PATH" -t ios \
  --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" \
  || die "Validazione fallita: leggi l'errore sopra, la build non è caricabile."
ok "archive valido"

if ! $DO_UPLOAD; then
  # Il numero è bruciato comunque: quella IPA esiste ed è stata validata.
  set_pubspec_build pubspec.yaml "$VERSION_NAME" "$NEW_BUILD"
  say "Fatto (validata, nessun upload)"
  echo "  $IPA_PATH"
  echo "  pubspec.yaml → ${VERSION_NAME}+${NEW_BUILD} (non committato)"
  exit 0
fi

say "Upload su App Store Connect"
xcrun altool --upload-app -f "$IPA_PATH" -t ios \
  --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" \
  || die "Upload fallito: se dice 'No suitable application records were found', manca il record dell'app su App Store Connect."
ok "caricata: la build compare in TestFlight dopo l'elaborazione (10-30 min)"

set_pubspec_build pubspec.yaml "$VERSION_NAME" "$NEW_BUILD"
ok "pubspec.yaml → ${VERSION_NAME}+${NEW_BUILD}"
if $DO_COMMIT; then
  commit_bump "$NEW_BUILD" || die "Commit del bump fallito: pubspec.yaml è a ${VERSION_NAME}+${NEW_BUILD} sul disco, committalo a mano."
  ok "commit $(git rev-parse --short HEAD) su $(git rev-parse --abbrev-ref HEAD)"
fi

say "Fatto"
echo "  App Store Connect → TestFlight → build $NEW_BUILD"
echo "  Ricorda l'export compliance e le note per i tester alla prima build della versione."
```

In `DEPLOY.md`, il cappello (righe 1-4):

```markdown
# Deploy Kite — Ad Hoc OTA e App Store

Due percorsi, stessa app: `scripts/deploy_adhoc.sh` per l'IPA Store
self-hosted (installazione OTA, fino a 100 device registrati) e
`scripts/deploy_testflight.sh` per App Store Connect (TestFlight e
submission). Entrambi includono la watch app: viaggia dentro l'IPA
dell'iPhone e arriva sul polso da sola.
```

E in fondo al file, una sezione nuova:

````markdown
## TestFlight e App Store

```bash
./scripts/deploy_testflight.sh                 # gate, build, valida, carica
./scripts/deploy_testflight.sh --validate-only # senza upload
```

Cosa fa in più rispetto all'Ad Hoc:

1. **Gate `flutter analyze` + `flutter test` prima dell'archive.** Un build
   number caricato su App Store Connect non si riusa mai: una build rotta
   brucia un numero e venti minuti.
2. **Export con `ios/ExportOptions-AppStore.plist`** (`app-store-connect`,
   firma automatica, `uploadSymbols = true`: senza dSYM i crash di TestFlight
   arrivano come indirizzi esadecimali).
3. **`xcrun altool --validate-app` prima dell'upload**, che intercetta subito
   ciò che altrimenti arriva via mail ore dopo.

Serve nel file credenziali: `ASC_KEY_ID`, `ASC_ISSUER_ID`, più il `.p8` in
`~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8` (scaricabile una sola
volta). Il record dell'app su App Store Connect deve esistere prima del
primo upload.
````

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
chmod +x scripts/deploy_testflight.sh
bash -n scripts/deploy_testflight.sh && bash -n scripts/lib/deploy_lib.sh
bash scripts/lib/deploy_lib_test.sh
flutter test test/tool/release_config_test.dart
plutil -lint ios/ExportOptions-AppStore.plist
./scripts/deploy_testflight.sh --help
```

La suite bash stampa `30 passati, 0 falliti`; `flutter test` è verde; `plutil` risponde `OK`; `--help` stampa l'intestazione dello script. Il primo giro reale (dopo la chiave ASC e il record dell'app) si ferma o prosegue con messaggi espliciti: senza chiave → `✗ ASC_KEY_ID / ASC_ISSUER_ID mancanti…`; con tutto a posto → `✓ archive valido` e la build in TestFlight.

- [ ] **Step 5: Commit**

```bash
git add ios/ExportOptions-AppStore.plist scripts/deploy_testflight.sh \
  scripts/lib/deploy_lib.sh scripts/lib/deploy_lib_test.sh \
  scripts/deploy_adhoc.sh DEPLOY.md test/tool/release_config_test.dart
git commit -m "$(cat <<'EOF'
feat(deploy): pipeline TestFlight/App Store con gate analyze+test e dSYM

Esisteva solo l'export Ad Hoc (release-testing, uploadSymbols = false):
per TestFlight o per la review l'unica strada era Xcode Organizer a mano,
senza garanzia che quella build passasse analyze e test.
scripts/deploy_testflight.sh mette il gate prima dell'archive, esporta con
ExportOptions-AppStore.plist (app-store-connect, simboli caricati), valida
con altool e solo dopo carica. La verifica del pacchetto (watch app,
UIBackgroundModes, versioni, entitlements) passa in deploy_lib.sh, condivisa
dai due script.

Chiude: N197

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E11.9: `tool/add_watch_target.rb` riallineato al pbxproj (sorgenti ricorsive, Assets, team, motion)

**Chiude:** N117
**Files:**
- Modify: `tool/add_watch_target.rb:9-13` (costante `TEAM_ID`), `:21-43` (build settings mancanti), `:56-61` (glob ricorsivo dei `.swift` con gruppi annidati, `Assets.xcassets` nella Resources phase)
- Modify: `tool/add_entitlements.rb:18-25` (testo `MOTION_TEXT`), `:45-64` (`INFOPLIST_KEY_NSMotionUsageDescription`)
- Modify: `DEPLOY.md` (sezione "Configurazione del progetto", righe 130-146 nel file originale: la promessa "li riapplica" diventa vera per tutto il target)
- Modify: `test/tool/release_config_test.dart` (nuovo gruppo `Generatore del target watch (N117)`)
- Test: `test/tool/release_config_test.dart`
**Interfaces:**
- Consumes: il pbxproj committato in E0.1 (le tre config del target `KiteWatch`) e `ios/KiteWatch/Assets.xcassets/` (E11.2 vi genera le icone reali).
- Produces: due script di rigenerazione che, eseguiti su un progetto senza target watch, ricostruiscono **tutte** le build settings che il pbxproj ha oggi. Nessun altro task dipende da questo: è l'assicurazione contro il giorno in cui un conflitto sul pbxproj obbliga a rigenerare.

**Il drift, misurato.** La config `Release` del target `KiteWatch` ha 26 build settings; `tool/add_watch_target.rb:21-43` ne scrive 14 e `tool/add_entitlements.rb:45-64` altre 6 (una in comune). Restano fuori: `ASSETCATALOG_COMPILER_APPICON_NAME`, `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME`, `DEVELOPMENT_TEAM`, `INFOPLIST_KEY_NSMotionUsageDescription`, `SKIP_INSTALL`, `VALIDATE_PRODUCT` (`WATCHOS_DEPLOYMENT_TARGET` no: lo scrive `new_target(..., :watchos, DEPLOYMENT)`). In più `:58` usa il glob **non ricorsivo** `ios/KiteWatch/*.swift`: 7 dei 9 sorgenti vivono in `Sensors/`, `Views/`, `Transfer/` e resterebbero fuori dal target. Il risultato di una rigenerazione oggi: build che non compila (rumorosa, va bene) e — una volta aggiunti i file a mano — watch senza icona, senza team di firma e con il crash su `CMAltimeter` al primo Start, perché `NSMotionUsageDescription` non c'è. Il test qui sotto non lascia più che il pbxproj e i generatori divergano in silenzio.

- [ ] **Step 1: Scrivi il test che fallisce**

Aggiungi in coda a `test/tool/release_config_test.dart`, dentro `main()`:

```dart
  group('Generatore del target watch (N117)', () {
    final String pbxproj =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final String addTarget = File('tool/add_watch_target.rb').readAsStringSync();
    final String addEntitlements =
        File('tool/add_entitlements.rb').readAsStringSync();

    /// Le build settings della configurazione [configName] del target
    /// KiteWatch (riconosciuto dal bundle id della watch app).
    Map<String, String> watchSettings(String configName) {
      final RegExp block = RegExp(
        'buildSettings = \\{(.*?)\\};\\s*name = $configName;',
        dotAll: true,
      );
      for (final RegExpMatch match in block.allMatches(pbxproj)) {
        final String body = match.group(1)!;
        if (!body.contains('com.enzocorsiero.kite.watchkitapp')) continue;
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
```

Il gruppo cita il glob non ricorsivo attraverso una costante: dichiarala in cima al file, sotto gli import (minuscola con prefisso `k`, altrimenti `constant_identifier_names` fa fallire `flutter analyze`).

```dart
/// Nome del target watchOS, come in `tool/add_watch_target.rb`.
const String kWatchName = 'KiteWatch';
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/release_config_test.dart --plain-name 'Generatore del target watch'
```

Attesi 5 fallimenti su 6: `i generatori coprono ogni build setting` → `Expected: empty / Actual: {'ASSETCATALOG_COMPILER_APPICON_NAME', 'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME', 'DEVELOPMENT_TEAM', 'INFOPLIST_KEY_NSMotionUsageDescription', 'SKIP_INSTALL', 'VALIDATE_PRODUCT'}`; `DEVELOPMENT_TEAM e VALIDATE_PRODUCT restano fuori dalla Debug` → `Expected: contains "unless cfg.name == 'Debug'"`; `il glob dei sorgenti è ricorsivo` → `Expected: <false> / Actual: <true>`; `Assets.xcassets entra nella Resources phase` → `Expected: contains 'resources_build_phase'`; `il testo di NSMotionUsageDescription` → `Expected: contains 'Kite uses the barometer and motion sensors…'`. Passa solo il test sul deployment target.

- [ ] **Step 3: Implementazione minima**

`tool/add_watch_target.rb`, costanti (righe 9-13):

```ruby
PROJ_PATH = 'ios/Runner.xcodeproj'
WATCH_NAME = 'KiteWatch'
IOS_BUNDLE = 'com.enzocorsiero.kite'
WATCH_BUNDLE = "#{IOS_BUNDLE}.watchkitapp"
DEPLOYMENT = '10.0'
TEAM_ID = '25T7KR6CEZ'
```

Il blocco delle build settings (righe 21-43) diventa:

```ruby
watch.build_configurations.each do |cfg|
  s = cfg.build_settings
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = WATCH_BUNDLE
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['INFOPLIST_KEY_WKApplication'] = 'YES'
  s['INFOPLIST_KEY_WKCompanionAppBundleIdentifier'] = IOS_BUNDLE
  s['INFOPLIST_KEY_CFBundleDisplayName'] = 'Kite'
  s['SWIFT_VERSION'] = '5.0'
  # Versione allineata all'app host: con valori fissi il watch resta indietro
  # a ogni bump del build number e sul polso gira codice vecchio senza dirlo.
  # Richiede il baseConfigurationReference a Flutter/Watch.xcconfig (sotto).
  s['CURRENT_PROJECT_VERSION'] = '$(FLUTTER_BUILD_NUMBER)'
  s['MARKETING_VERSION'] = '$(FLUTTER_BUILD_NAME)'
  s['TARGETED_DEVICE_FAMILY'] = '4'
  s['SDKROOT'] = 'watchos'
  # Le config Profile/Release di progetto impongono SUPPORTED_PLATFORMS =
  # iphoneos e il target watch le eredita: l'archive non risolve WatchKit.
  # Debug non eredita, quindi `flutter run` non mostra mai il problema.
  s['SUPPORTED_PLATFORMS'] = 'watchos watchsimulator'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['ENABLE_PREVIEWS'] = 'YES'
  # Il catalogo di ios/KiteWatch/Assets.xcassets: senza queste due chiavi la
  # watch app si installa senza icona (quadrante con il placeholder grigio) e
  # senza accent color.
  s['ASSETCATALOG_COMPILER_APPICON_NAME'] = 'AppIcon'
  s['ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME'] = 'AccentColor'
  # La watch app è embedded nell'host: non va installata come prodotto a sé.
  s['SKIP_INSTALL'] = 'YES'
  # Solo Release e Profile, come nel pbxproj attuale: in Debug la firma usa
  # l'account attivo in Xcode e la validazione del prodotto rallenta ogni
  # build senza aggiungere nulla.
  unless cfg.name == 'Debug'
    s['DEVELOPMENT_TEAM'] = TEAM_ID
    s['VALIDATE_PRODUCT'] = 'YES'
  end
end
```

Il blocco dei sorgenti (righe 56-61) diventa:

```ruby
# Gruppo e file sorgente (i .swift devono già esistere in ios/KiteWatch/).
# Glob RICORSIVO: 7 dei 9 sorgenti vivono in Sensors/, Views/, Transfer/ e
# con il glob piatto di prima restavano fuori dal target — la build falliva
# su LocationProvider, TransferManager e le tre view.
group = proj.main_group.new_group(WATCH_NAME, WATCH_NAME)
Dir.glob("ios/#{WATCH_NAME}/**/*.swift").sort.each do |path|
  rel = path.sub("ios/#{WATCH_NAME}/", '')
  dest = group
  File.dirname(rel).split('/').each do |segment|
    next if segment == '.'
    dest = dest.groups.find { |g| g.display_name == segment } ||
           dest.new_group(segment, segment)
  end
  ref = dest.new_file(File.basename(path))
  watch.add_file_references([ref])
end

# Catalogo asset nella Resources phase: senza, la build passa e la watch app
# arriva sul polso senza icona.
assets = group.new_file('Assets.xcassets')
watch.resources_build_phase.add_file_reference(assets)
```

In `tool/add_entitlements.rb`, aggiungi il testo accanto agli altri (righe 18-25):

```ruby
MOTION_TEXT =
  'Kite uses the barometer and motion sensors to measure jump height and ' \
  'airtime during a session.'
```

e la chiave nel ciclo del target watch (dopo `INFOPLIST_KEY_NSLocationWhenInUseUsageDescription`, riga 50):

```ruby
  # CMAltimeter e CMMotionManager senza questa chiave: SIGABRT al primo
  # Start, sul device e solo lì (in simulatore i sensori non partono).
  s['INFOPLIST_KEY_NSMotionUsageDescription'] = MOTION_TEXT
```

Aggiorna anche l'intestazione del file (riga 2): «Aggiunge entitlement HealthKit + permessi runtime (Health/Location/Motion)».

In `DEPLOY.md`, la sezione "Configurazione del progetto" perde la promessa parziale:

```markdown
## Configurazione del progetto: cosa i generatori ricostruiscono

`tool/add_watch_target.rb` e `tool/add_entitlements.rb` ricreano il target
`KiteWatch` **per intero** se un conflitto sul `project.pbxproj` obbliga a
rigenerarlo: tutte le build settings che il progetto ha oggi (icona, team,
`SKIP_INSTALL`, usage description comprese quelle di Motion), i sorgenti
anche nelle sottocartelle `Sensors/`, `Views/`, `Transfer/`, e
`Assets.xcassets` nella Resources phase. Il test
`test/tool/release_config_test.dart` (gruppo *Generatore del target watch*)
fallisce se pbxproj e generatori tornano a divergere.

Due settings meritano comunque una spiegazione, perché non sono ovvie:

**`SUPPORTED_PLATFORMS = "watchos watchsimulator"`.** Le config Profile e
Release di progetto impongono `iphoneos` e il target watch le ereditava:
l'archive non risolveva `WatchKit`. In Debug non si eredita nulla, quindi
`flutter run` non mostrava mai il problema.

**Versione allineata all'host.** `CURRENT_PROJECT_VERSION` e
`MARKETING_VERSION` del watch prendono `$(FLUTTER_BUILD_NUMBER)` e
`$(FLUTTER_BUILD_NAME)` via `ios/Flutter/Watch.xcconfig`, che include
`Generated.xcconfig`. Con i valori fissi di prima, al secondo deploy
l'iPhone saliva di build e il watch restava indietro: sul polso girava
codice vecchio senza dirlo.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
ruby -c tool/add_watch_target.rb && ruby -c tool/add_entitlements.rb
flutter test test/tool/release_config_test.dart
# Idempotenza reale, sul progetto vero:
ruby tool/add_watch_target.rb; echo "exit=$?"
ruby tool/add_entitlements.rb
git diff --stat ios/Runner.xcodeproj/project.pbxproj
```

`ruby -c` risponde `Syntax OK` su entrambi; `flutter test` è verde. `add_watch_target.rb` si ferma con `target già esistente` ed `exit=1` (la guardia di idempotenza). `add_entitlements.rb` stampa `OK: entitlements + usage description + background mode impostati su Runner e KiteWatch` e `git diff --stat` non elenca nulla: le chiavi che scrive ora — Motion compresa — sono già identiche a quelle nel progetto. Se `xcodeproj` riordina il file senza cambiarne il contenuto, `git checkout -- ios/Runner.xcodeproj/project.pbxproj` rimette il file com'era: il valore del passo è la prova che lo script gira e produce gli stessi valori.

- [ ] **Step 5: Commit**

```bash
git add tool/add_watch_target.rb tool/add_entitlements.rb DEPLOY.md \
  test/tool/release_config_test.dart
git commit -m "$(cat <<'EOF'
fix(tool): i generatori del target watch ricostruiscono il pbxproj com'è oggi

I due script scrivevano 19 delle 26 build settings del target KiteWatch e
raccoglievano i sorgenti con un glob piatto, mentre 7 dei 9 .swift stanno in
Sensors/, Views/ e Transfer/. Una rigenerazione avrebbe prodotto un target
che non compila e, una volta rattoppato, una watch app senza icona, senza
team di firma e con SIGABRT al primo Start (NSMotionUsageDescription
mancante). Ora coprono icona, accent color, DEVELOPMENT_TEAM e
VALIDATE_PRODUCT (solo Release/Profile), SKIP_INSTALL, Motion,
Assets.xcassets nella Resources phase e i sorgenti ricorsivi; un test
fallisce se pbxproj e generatori tornano a divergere.

Chiude: N117

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E11.10: `docs/store` — scheda IT/EN, review notes, piano screenshot, checklist pre-submit

**Chiude:** N136
**Files:**
- Create: `docs/store/listing.it.md`
- Create: `docs/store/listing.en.md`
- Create: `docs/store/review-notes.md`
- Create: `docs/store/screenshots.md`
- Create: `docs/store/pre-submit-checklist.md`
- Create: `test/tool/store_listing_test.dart`
- Modify: `DEPLOY.md` (sezione "TestFlight e App Store" di E11.8: rimando a `docs/store/`)
- Test: `test/tool/store_listing_test.dart`
**Interfaces:**
- Consumes: `LegalUrls` da `lib/config/legal_urls.dart` (E9.1: `baseUrl`, `privacy`, `terms`, `support`, `supportEmail`) — gli URL della scheda non si riscrivono a mano, si confrontano con quelli; `ios/ExportOptions-AppStore.plist` e `scripts/deploy_testflight.sh` (E11.8) e `scripts/check_apple_provider.sh` (E11.5), citati come comandi di verifica nella checklist; la terminologia IT/EN degli ARB di E7; i prezzi di E10 (34,99 €/anno, 4,99 €/mese).
- Produces: `docs/store/screenshots.md` con la lista degli scatti, i nomi dei file e la convenzione di cartelle che E11.11 automatizza; `docs/store/pre-submit-checklist.md`, l'unica lista che dice "si può inviare" ed è verificabile comando per comando; `docs/store/review-notes.md`, il testo da incollare in App Store Connect (E13, U10).

**Prerequisito [UTENTE]:** (a) creare l'account Apple di prova che le review notes descrivono e conservarne le credenziali nel password manager — **non** nel repo, che è pubblico: in App Store Connect si incollano nei campi *Sign-in required → User name / Password*; (b) registrare il video demo di una sessione watch→iPhone (E13, U10) e caricarlo dove le note lo linkano; (c) compilare App Privacy e la dichiarazione crittografica (E13, U22). Il task compila e passa i test senza nulla di tutto ciò.

**Perché senza questo materiale la review si ferma.** Il tracking di Kite esiste solo attraverso l'Apple Watch (`lib/main.dart:33` registra `MethodChannelWatchSync`; il seed di sviluppo è `if (!kDebugMode) return;` in `lib/dev/dev_seed.dart:40`): un revisore che apre la build su un iPhone senza orologio abbinato vede Home e History vuote e non ha modo di popolarle. Senza review notes che lo spieghino, senza un account demo con sessioni già dentro e senza un video, l'esito standard è "unable to review" o un rifiuto 2.1. Il resto dei campi obbligatori — nome, sottotitolo, keywords, descrizione, categoria, fascia d'età, URL di supporto e privacy — oggi non esiste in nessun file del repo.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `test/tool/store_listing_test.dart`:

```dart
// La scheda App Store vive nel repo, non in una bozza dentro App Store
// Connect: così i limiti di lunghezza si scoprono qui e non incollando il
// testo il giorno della submission, e gli URL restano legati a LegalUrls.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/config/legal_urls.dart';

/// Limiti dei campi App Store Connect, in caratteri.
const Map<String, int> _limits = <String, int>{
  'name': 30,
  'subtitle': 30,
  'promotional_text': 170,
  'keywords': 100,
};

const int _descriptionLimit = 4000;

/// I campi del blocco ```yaml in testa al file.
Map<String, String> _fields(String path) {
  final String body = File(path).readAsStringSync();
  final RegExpMatch? block =
      RegExp(r'```yaml\n(.*?)```', dotAll: true).firstMatch(body);
  expect(block, isNotNull, reason: '$path senza blocco yaml dei campi');
  final Map<String, String> fields = <String, String>{};
  for (final RegExpMatch line
      in RegExp(r'^([a-z_]+): "(.*)"$', multiLine: true)
          .allMatches(block!.group(1)!)) {
    fields[line.group(1)!] = line.group(2)!;
  }
  return fields;
}

/// Il corpo della sezione che inizia con [heading], fino al `##` successivo.
String _section(String path, String heading) {
  final String body = File(path).readAsStringSync();
  final int start = body.indexOf(heading);
  expect(start, isNot(-1), reason: '$path senza sezione "$heading"');
  final int end = body.indexOf('\n## ', start + heading.length);
  return body.substring(start + heading.length, end == -1 ? body.length : end).trim();
}

void main() {
  const Map<String, String> descriptionHeading = <String, String>{
    'docs/store/listing.it.md': '## Descrizione',
    'docs/store/listing.en.md': '## Description',
  };

  group('Scheda App Store IT/EN (N136)', () {
    for (final String path in descriptionHeading.keys) {
      test('$path — ogni campo entro il limite di App Store Connect', () {
        final Map<String, String> fields = _fields(path);
        for (final MapEntry<String, int> limit in _limits.entries) {
          final String? value = fields[limit.key];
          expect(value, isNotNull, reason: '$path senza campo ${limit.key}');
          expect(value!.trim(), isNotEmpty);
          expect(value.length, lessThanOrEqualTo(limit.value),
              reason: '${limit.key} = ${value.length} caratteri, '
                  'il massimo è ${limit.value}');
        }
      });

      test('$path — categoria, fascia d\'età e lingua dichiarate', () {
        final Map<String, String> fields = _fields(path);
        expect(fields['category_primary'], isNotEmpty);
        expect(fields['age_rating'], '4+');
        expect(fields['primary_language'], isNotEmpty);
      });

      test('$path — gli URL vengono da LegalUrls, non riscritti a mano', () {
        final Map<String, String> fields = _fields(path);
        expect(fields['support_url'], LegalUrls.support.toString());
        expect(fields['privacy_url'], LegalUrls.privacy.toString());
        expect(fields['marketing_url'], LegalUrls.baseUrl);
      });

      test('$path — keywords: ≤100 caratteri, senza spazi e senza duplicati', () {
        final String keywords = _fields(path)['keywords']!;
        expect(keywords.contains(', '), isFalse,
            reason: 'lo spazio dopo la virgola consuma caratteri utili');
        final List<String> words = keywords.split(',');
        expect(words.toSet().length, words.length, reason: 'keyword duplicata');
        expect(words.any((String w) => w.trim().isEmpty), isFalse);
      });

      test('$path — la descrizione dice subito che serve un Apple Watch', () {
        final String description = _section(path, descriptionHeading[path]!);
        expect(description.length, lessThanOrEqualTo(_descriptionLimit));
        expect(description.substring(0, 500), contains('Apple Watch'),
            reason: 'il tracking esiste solo via watch: dirlo dopo 3000 '
                'caratteri significa recensioni a una stella e rifiuti 2.1');
      });

      test('$path — se nomina Pro, dichiara i prezzi esatti', () {
        final String description = _section(path, descriptionHeading[path]!);
        if (description.contains('Kite Pro')) {
          expect(description, contains('34,99'));
          expect(description, contains('4,99'));
          expect(description.toLowerCase(), contains('automatic'),
              reason: 'rinnovo automatico va dichiarato nella descrizione');
        }
      });
    }

    test('nome e categoria coincidono fra le due lingue', () {
      final Map<String, String> it = _fields('docs/store/listing.it.md');
      final Map<String, String> en = _fields('docs/store/listing.en.md');
      expect(it['name'], en['name']);
      expect(it['category_primary'], en['category_primary']);
      expect(it['age_rating'], en['age_rating']);
    });
  });

  group('Review notes (N136)', () {
    final String notes = File('docs/store/review-notes.md').readAsStringSync();

    test('spiegano il vincolo Apple Watch e come aggirarlo per la review', () {
      expect(notes, contains('Apple Watch'));
      expect(notes.toLowerCase(), contains('demo account'));
      expect(notes.toLowerCase(), contains('video'));
    });

    test('coprono i punti che la review controlla sempre', () {
      // Confronto case-insensitive: le note usano intestazioni maiuscole
      // (SUBSCRIPTION) e forme flesse (deletion).
      final String lower = notes.toLowerCase();
      for (final String topic in <String>[
        'Sign in with Apple', 'delet', 'HealthKit', 'location', 'subscription',
      ]) {
        expect(lower, contains(topic.toLowerCase()),
            reason: 'review notes senza "$topic"');
      }
      expect(notes, contains(LegalUrls.supportEmail));
    });

    test('nessuna credenziale nel repo pubblico', () {
      expect(RegExp(r'(?i)password\s*[:=]\s*\S').hasMatch(notes), isFalse,
          reason: 'le credenziali dell\'account demo si incollano in App '
              'Store Connect, non si committano');
    });
  });

  group('Screenshot e checklist (N136)', () {
    test('il piano screenshot elenca scatti, cartelle e regola dei dati veri', () {
      final String plan = File('docs/store/screenshots.md').readAsStringSync();
      expect(plan, contains('xcrun simctl'));
      expect(plan, contains('docs/store/screenshots/'));
      expect(RegExp(r'^\| ?0[1-9]', multiLine: true).allMatches(plan).length,
          greaterThanOrEqualTo(8),
          reason: 'lista numerata degli scatti, iPhone + watch');
      expect(plan, contains('ANTEPRIMA'),
          reason: 'nessuno screenshot di una feature ancora mock');
    });

    test('la checklist è verificabile: ogni voce ha un comando o un dove', () {
      final String checklist =
          File('docs/store/pre-submit-checklist.md').readAsStringSync();
      final List<String> items = checklist
          .split('\n')
          .where((String l) => l.trimLeft().startsWith('- [ ]'))
          .toList();
      expect(items.length, greaterThanOrEqualTo(12));
      for (final String item in items) {
        expect(item.contains('`') || item.contains('App Store Connect'), isTrue,
            reason: 'voce senza comando né posto dove guardare: $item');
      }
      for (final String must in <String>[
        'scripts/check_apple_provider.sh',
        'scripts/deploy_testflight.sh',
        'flutter test',
        '5.1.1',
      ]) {
        expect(checklist, contains(must));
      }
    });
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/store_listing_test.dart
```

Ogni test fallisce con `PathNotFoundException: Cannot open file, path = 'docs/store/listing.it.md'` (e omologhi per gli altri quattro file). Se `lib/config/legal_urls.dart` non esiste ancora, il file non compila: E9.1 va fatto prima, come dichiarato in Consumes.

- [ ] **Step 3: Implementazione minima**

Crea `docs/store/listing.it.md`:

````markdown
# Scheda App Store — italiano (lingua principale)

Campi da incollare in App Store Connect → l'app → Distribution →
*App Information* e *Italian (Italy)*. I limiti di lunghezza li verifica
`test/tool/store_listing_test.dart`: se una modifica sfora, il test lo dice
qui e non App Store Connect il giorno della submission.

```yaml
name: "Kite — Kitesurf & Wing"
subtitle: "Sessioni, vento e progressi"
promotional_text: "Premi Start sul polso e vai in acqua: velocità, salti e traccia GPS della sessione ti aspettano sull’iPhone appena esci."
keywords: "kite,kitesurf,wingfoil,wing,foil,vento,meteo,gps,velocita,salti,airtime,spot,tracker,surf"
category_primary: "Health & Fitness"
category_secondary: "Sports"
age_rating: "4+"
primary_language: "Italian (Italy)"
support_url: "https://enzocorsiero.github.io/kite/legal/support.html"
marketing_url: "https://enzocorsiero.github.io/kite/legal"
privacy_url: "https://enzocorsiero.github.io/kite/legal/privacy.html"
copyright: "2026 Enzo Corsiero"
```

(Se `LegalUrls.baseUrl` cambia — dominio proprio invece di GitHub Pages —
questi tre URL vanno riallineati: il test li confronta uno per uno.)

## Descrizione

Kite trasforma ogni sessione di kitesurf e wing foil in numeri che puoi
guardare la sera stessa.

PER REGISTRARE SERVE UN APPLE WATCH
Il tracking parte dall'orologio: premi Start sul polso, lascia l'iPhone nel
borsone e vai in acqua. Quando torni, la sessione è già sul telefono. Senza
un Apple Watch abbinato l'app non può registrare nulla — il resto (storico,
community, meteo) funziona lo stesso.

IN ACQUA
• Velocità istantanea, massima e media
• Distanza e tempo effettivo di navigazione
• Salti: altezza e airtime, da barometro e accelerometro del watch
• Frequenza cardiaca, salvata come allenamento in Salute

DOPO LA SESSIONE
• Traccia GPS sulla mappa, con replay del percorso
• Storico completo, disponibile anche offline
• Confronto fra sessioni e progressi nel tempo
• Vento e meteo dello spot, prima e dopo

COMMUNITY
Pubblica una sessione, segui altri rider, guarda le classifiche del tuo
spot. Tracciare e rivedere le tue sessioni non richiede un account:
l'accesso serve solo per la parte social.

GRATIS SUL SERIO
Tracking, storico, mappa, community e meteo di base non costano nulla e non
hanno limiti di sessioni.

KITE PRO (facoltativo)
Coach personale sulle tue metriche, trend avanzati, spot intelligence,
export GPX e alert vento. 4,99 € al mese o 34,99 € all'anno, con rinnovo
automatico: si disdice quando si vuole dalle impostazioni dell'Apple ID.

I dati di posizione e salute restano tuoi: nessuna pubblicità, nessuna
profilazione, nessuna vendita a terzi.

## Novità di questa versione

Prima versione pubblica di Kite.

## Note di compilazione

- Il paragrafo KITE PRO va rimosso se la build inviata non contiene ancora
  gli acquisti in-app: descrivere funzioni assenti è un rifiuto 2.3.1.
- Il nome (30 caratteri) e il sottotitolo (30) sono i due campi che gli
  utenti leggono nei risultati di ricerca: si cambiano solo con una nuova
  versione, non a build già inviata.
````

Crea `docs/store/listing.en.md`, stessa struttura in inglese:

````markdown
# App Store listing — English (U.S.)

Fields for App Store Connect → the app → Distribution → *English (U.S.)*.
Lengths are checked by `test/tool/store_listing_test.dart`.

```yaml
name: "Kite — Kitesurf & Wing"
subtitle: "Sessions, wind and progress"
promotional_text: "Press Start on your wrist and go: speed, jumps and the GPS track of your session are on your iPhone the moment you come out."
keywords: "kite,kitesurf,wingfoil,wing,foil,wind,weather,gps,speed,jumps,airtime,spot,tracker,surf"
category_primary: "Health & Fitness"
category_secondary: "Sports"
age_rating: "4+"
primary_language: "English (U.S.)"
support_url: "https://enzocorsiero.github.io/kite/legal/support.html"
marketing_url: "https://enzocorsiero.github.io/kite/legal"
privacy_url: "https://enzocorsiero.github.io/kite/legal/privacy.html"
copyright: "2026 Enzo Corsiero"
```

## Description

Kite turns every kitesurf and wing foil session into numbers you can look
at the same evening.

AN APPLE WATCH IS REQUIRED FOR TRACKING
Recording starts on the watch: press Start on your wrist, leave the iPhone
in your bag and hit the water. When you come back, the session is already
on your phone. Without a paired Apple Watch the app cannot record anything —
everything else (history, community, weather) still works.

ON THE WATER
• Live, top and average speed
• Distance and actual riding time
• Jumps: height and airtime, from the watch barometer and accelerometer
• Heart rate, saved as a workout in Health

AFTER THE SESSION
• GPS track on the map, with route replay
• Full history, available offline
• Session-to-session comparison and progress over time
• Spot wind and weather, before and after

COMMUNITY
Publish a session, follow other riders, check your spot leaderboards.
Tracking and reviewing your own sessions needs no account: signing in is
only for the social part.

FREE, REALLY
Tracking, history, map, community and basic weather cost nothing, with no
cap on sessions.

KITE PRO (optional)
Personal coach on your own metrics, advanced trends, spot intelligence, GPX
export and wind alerts. 4,99 € per month or 34,99 € per year, auto-renewing:
cancel any time from your Apple ID settings.

Your location and health data stay yours: no ads, no profiling, no selling
to third parties.

## What's new

First public release of Kite.

## Notes

- Remove the KITE PRO paragraph if the submitted build does not include the
  in-app purchases yet: describing features that are not there is a 2.3.1
  rejection.
````

Crea `docs/store/review-notes.md`:

```markdown
# Review notes — testo da incollare in App Store Connect

Il campo *App Review Information → Notes* accetta testo semplice. Qui sotto
c'è la versione da copiare (in inglese: la legge il revisore). Le
credenziali dell'account demo **non stanno in questo file**: il repo è
pubblico. Si incollano nei campi *Sign-in required → User name / Password*
e vivono nel password manager.

---

Kite is a session tracker for kitesurfing and wing foiling.

IMPORTANT — HOW TRACKING WORKS
Sessions are recorded by the Apple Watch app, not by the iPhone. The rider
presses Start on the watch, leaves the phone on the beach and rides; the
watch records GPS, barometer, motion and heart rate, and transfers the
session to the iPhone over WatchConnectivity when the app is reachable. On
an iPhone with no paired Apple Watch, the History and Home screens are
empty by design — there is no way to create a session from the phone.

HOW TO REVIEW WITHOUT AN APPLE WATCH
1. Sign in with the demo account provided in the Sign-in required fields.
   It already contains several completed sessions, so History, session
   detail (map, replay, metrics), community feed and leaderboards are all
   populated.
2. The attached demo video shows a full real session: Start on the watch,
   riding, Stop, and the session appearing on the iPhone.

SIGN IN WITH APPLE AND ACCOUNT DELETION
Sign in with Apple is the only sign-in method; it is required only for the
community features. Tracking, history and weather work without an account.
Account deletion is inside the app: Profile → Settings → Delete account. It
removes the account and its content and revokes the Apple token
(guideline 5.1.1(v)).

PERMISSIONS
- Location: requested on the watch, used during a session to compute speed,
  distance and the GPS track. The location background mode keeps the GPS
  running while the watch screen is off; it is not used outside a session.
- HealthKit: heart rate is read during a session and the session is written
  back as a workout. No health data leaves the device except the aggregated
  session metrics the rider chooses to publish.
- Motion: barometer and accelerometer are used to measure jump height and
  airtime.

SUBSCRIPTION
Kite Pro is an auto-renewable subscription (monthly and yearly). Nothing
that exists in the free app is put behind it: tracking, history, community
and basic weather stay free. Sandbox testing works with the account above.

CONTACT
corsiero.enzo@gmail.com — we answer within one working day.

---

## Da preparare prima di incollare (voci [UTENTE])

- Account demo con almeno 5 sessioni pubblicate, di cui una con salti e una
  senza (E13, U10). Le sessioni si creano con il watch reale: il seed di
  sviluppo è disattivato in release (`lib/dev/dev_seed.dart:40`).
- Video demo: registrazione schermo dell'iPhone più ripresa del polso, dal
  tap su Start alla sessione visibile sul telefono. Caricato dove le note lo
  linkano, o allegato in *App Review Information → Attachment*.
- Se la build non contiene ancora gli acquisti in-app, togliere il paragrafo
  SUBSCRIPTION.
```

Crea `docs/store/screenshots.md`:

````markdown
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
| 03 | iPhone | Replay | il percorso in riproduzione, non l'arco decorativo |
| 04 | iPhone | History | almeno cinque sessioni con date diverse |
| 05 | iPhone | Trend | grafico costruito sulle sessioni dell'account demo |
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
````

Crea `docs/store/pre-submit-checklist.md`:

```markdown
# Checklist pre-submit

Da percorrere per intero prima di premere *Add for Review*. Ogni voce ha un
comando o un posto preciso dove guardare: se non è verificabile, non è una
voce di questa lista.

## Build

- [ ] `flutter analyze` senza issue e `flutter test` verde sul commit che si invia
- [ ] `./scripts/deploy_testflight.sh --validate-only` termina con `archive valido`
- [ ] Il build number della IPA è maggiore di ogni build già caricata (lo garantisce `next_build_number`, si verifica in App Store Connect → TestFlight)
- [ ] La watch app è dentro l'IPA e ha lo stesso `CFBundleVersion` dell'host (lo dice `verify_bundle_plists` nel log dello script)
- [ ] La build di TestFlight registra una sessione vera dal watch e la sincronizza sull'iPhone (sul device: `MethodChannelWatchSync` non esiste in simulatore)

## Backend e account

- [ ] `./scripts/check_apple_provider.sh` esce 0 (provider Apple attivo sul progetto live)
- [ ] Login Apple provato sulla build TestFlight, non solo con `flutter run` in debug
- [ ] Cancellazione account provata end-to-end: Profilo → Impostazioni → Elimina account (Edge Function `delete-account`, guideline 5.1.1(v))
- [ ] Account demo di `docs/store/review-notes.md` funzionante, con le sessioni già caricate

## Scheda e materiali

- [ ] `flutter test test/tool/store_listing_test.dart` verde (limiti dei campi e URL)
- [ ] URL legali raggiungibili: `curl -sfI "$(grep '^privacy_url' docs/store/listing.it.md | cut -d'"' -f2)" | head -1`
- [ ] Screenshot iPhone e watch caricati, nell'ordine di `docs/store/screenshots.md`, senza banner ANTEPRIMA
- [ ] Review notes incollate in App Store Connect, credenziali demo nei campi *Sign-in required*
- [ ] Video demo della sessione watch→iPhone allegato — App Store Connect → App Review Information → Attachment
- [ ] Paragrafo Kite Pro in `docs/store/listing.it.md` e `.en.md` presente **solo se** la build contiene davvero gli acquisti

## Dichiarazioni

- [ ] App Privacy compilata e coerente con la privacy policy pubblicata (posizione precisa, dati salute, identificativo, contenuti generati; nessun tracking pubblicitario) — App Store Connect → App Privacy
- [ ] Export compliance dichiarata (`ITSAppUsesNonExemptEncryption`)
- [ ] Prezzi degli abbonamenti a 34,99 €/anno e 4,99 €/mese, con i prodotti in stato *Ready to Submit* — App Store Connect → Subscriptions
- [ ] Contatto di review aggiornato, telefono ed email che qualcuno legge davvero — App Store Connect → App Review Information
```

In `DEPLOY.md`, in fondo alla sezione "TestFlight e App Store", aggiungi:

```markdown
Il materiale di submission (scheda IT/EN, review notes, piano screenshot,
checklist) vive in `docs/store/`. La checklist è l'ultima cosa da
percorrere prima di *Add for Review*.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/store_listing_test.dart
flutter analyze
# Controllo indipendente delle lunghezze, senza fidarsi del test:
awk -F'"' '/^(name|subtitle|promotional_text|keywords):/ {printf "%-20s %d\n", $1, length($2)}' \
  docs/store/listing.it.md docs/store/listing.en.md
```

I test passano; `flutter analyze` resta a 0 issue; l'ultimo comando stampa `name: 22`, `subtitle: 27`, `promotional_text: 120`, `keywords: 89` (IT) e `27 / 124 / 87` (EN) — tutti sotto i limiti 30/30/170/100.

- [ ] **Step 5: Commit**

```bash
git add docs/store/listing.it.md docs/store/listing.en.md \
  docs/store/review-notes.md docs/store/screenshots.md \
  docs/store/pre-submit-checklist.md test/tool/store_listing_test.dart DEPLOY.md
git commit -m "$(cat <<'EOF'
docs(store): scheda IT/EN, review notes, piano screenshot e checklist pre-submit

Del materiale obbligatorio per la submission non esisteva nulla: nessuna
descrizione, nessuna keyword, nessuna review notes per un'app il cui
tracking esiste solo attraverso l'Apple Watch — un revisore senza orologio
abbinato apre Home e History vuote e non ha modo di popolarle.
docs/store/ contiene ora i campi App Store Connect nelle due lingue (con i
limiti di lunghezza verificati da un test e gli URL legati a LegalUrls), le
note di review con account demo e video, il piano degli scatti che E11.11
automatizza e la checklist verificabile comando per comando.

Chiude: N136

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```
