// Controlli statici sui manifest privacy e sulle purpose string iOS: nessun
// xcodebuild qui (quello è lo Step 4). I .xcprivacy sono plist XML piatti,
// letti con regex come `test/tool/ios_l10n_test.dart` fa con i .strings.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final RegExp _collectedType =
    RegExp(r'<key>NSPrivacyCollectedDataType</key>\s*<string>([^<]+)</string>');
final RegExp _accessedApi =
    RegExp(r'<key>NSPrivacyAccessedAPIType</key>\s*<string>([^<]+)</string>');
final RegExp _accessedApiReasons = RegExp(r'<key>NSPrivacyAccessedAPITypeReasons</key>');

/// API "required reason": se il *nostro* codice nativo ne usa una senza
/// dichiararla, l'upload viene rifiutato con ITMS-91053. Le quattro categorie
/// che possiamo incontrare qui, con i simboli che le tradiscono nel sorgente
/// (`@AppStorage` scrive negli `UserDefaults` standard, quindi conta).
const Map<String, String> _requiredReasonApis = <String, String>{
  'NSPrivacyAccessedAPICategoryUserDefaults': r'\b(UserDefaults|NSUserDefaults|AppStorage)\b',
  'NSPrivacyAccessedAPICategoryFileTimestamp':
      r'\b(attributesOfItem|contentModificationDate|creationDate)\b',
  'NSPrivacyAccessedAPICategorySystemBootTime': r'\b(systemUptime|mach_absolute_time)\b',
  'NSPrivacyAccessedAPICategoryDiskSpace': r'\b(volumeAvailableCapacity|systemFreeSize)\b',
};

/// Sorgenti nativi che finiscono davvero nel bundle di ciascun target:
/// `KiteWatchCore/Sources` è linkato dentro KiteWatch, i suoi `Tests` no.
const Map<String, List<String>> _sourceDirs = <String, List<String>>{
  'Runner': <String>['ios/Runner'],
  'KiteWatch': <String>['ios/KiteWatch', 'ios/KiteWatchCore/Sources'],
};

String _read(String path) {
  final File file = File(path);
  expect(file.existsSync(), isTrue, reason: '$path manca');
  return file.readAsStringSync();
}

Iterable<File> _nativeSources(List<String> dirs) sync* {
  for (final String dir in dirs) {
    for (final FileSystemEntity entity in Directory(dir).listSync(recursive: true)) {
      if (entity is File && (entity.path.endsWith('.swift') || entity.path.endsWith('.m'))) {
        // GeneratedPluginRegistrant è generato da Flutter: i plugin portano
        // il proprio manifest, non è codice nostro.
        if (entity.path.contains('GeneratedPluginRegistrant')) continue;
        yield entity;
      }
    }
  }
}

void main() {
  group('PrivacyInfo.xcprivacy (N134)', () {
    test('entrambi i target hanno un manifest, senza tracking', () {
      for (final String target in ['Runner', 'KiteWatch']) {
        final String manifest = _read('ios/$target/PrivacyInfo.xcprivacy');
        expect(manifest, contains('<key>NSPrivacyTracking</key>'));
        expect(manifest, contains(RegExp(r'<key>NSPrivacyTracking</key>\s*<false/>')),
            reason: '$target: NSPrivacyTracking deve essere false');
        expect(manifest, contains(RegExp(r'<key>NSPrivacyTrackingDomains</key>\s*<array/>')),
            reason: '$target: nessun dominio di tracking');
        expect(manifest, contains('<key>NSPrivacyAccessedAPITypes</key>'));
        expect(manifest, contains('<key>NSPrivacyCollectedDataTypes</key>'));
        // Nessuna categoria dichiarata come usata per tracciare.
        expect(manifest.contains('<key>NSPrivacyCollectedDataTypeTracking</key>\n\t\t\t<true/>'), isFalse);
      }
    });

    test('Runner dichiara esattamente le categorie che l app raccoglie davvero', () {
      final Set<String> declared = _collectedType
          .allMatches(_read('ios/Runner/PrivacyInfo.xcprivacy'))
          .map((RegExpMatch m) => m.group(1)!)
          .toSet();
      expect(declared, {
        'NSPrivacyCollectedDataTypePreciseLocation', // traccia GPS delle sessioni
        'NSPrivacyCollectedDataTypeFitness', // durata, velocità, salti
        'NSPrivacyCollectedDataTypeEmailAddress', // Sign in with Apple
        'NSPrivacyCollectedDataTypeName', // display name
        'NSPrivacyCollectedDataTypeUserID', // uuid dell'account
        'NSPrivacyCollectedDataTypePhotosorVideos', // avatar
        'NSPrivacyCollectedDataTypeOtherUserContent', // commenti, note
        'NSPrivacyCollectedDataTypeCrashData', // Sentry
        'NSPrivacyCollectedDataTypePerformanceData', // Sentry
      });
      // Salute: la scriviamo in HealthKit, non la raccogliamo noi.
      expect(declared, isNot(contains('NSPrivacyCollectedDataTypeHealth')));
    });

    test('KiteWatch dichiara solo ciò che il watch produce', () {
      final Set<String> declared = _collectedType
          .allMatches(_read('ios/KiteWatch/PrivacyInfo.xcprivacy'))
          .map((RegExpMatch m) => m.group(1)!)
          .toSet();
      expect(declared, {
        'NSPrivacyCollectedDataTypePreciseLocation',
        'NSPrivacyCollectedDataTypeFitness',
      });
    });

    // Deviazione dal testo originale di E9.8: `NSPrivacyAccessedAPITypes` NON è
    // vuoto — i due target dichiarano FileTimestamp (C617.1) e UserDefaults
    // (CA92.1) — e questo test è una guardia di equivalenza invece di
    // `expect(declaredApis, isEmpty)`. La deviazione è DICHIARATA e in attesa
    // dell'accept del controller di piano: dossier e casella dell'accept in
    // `docs/superpowers/plans/2026-09-04-kite-release-readiness/E9-account-privacy.md`,
    // blocco «Deviazione E9.8 su NSPrivacyAccessedAPITypes (non vuoto)». Non è
    // una ratifica dell'implementer, che non può accettare le proprie deviazioni.
    // Perché il codice sta così: il testo originale prescriveva l'array vuoto
    // sulla base dell'audit del 2026-09-05 (N134: "il codice Swift proprio non usa
    // API required-reason … → 0"), vero allora — i quattro usi di oggi sono
    // entrati nel branch DOPO (29fbc88, ac35dff, 5704e95). Un array vuoto oggi
    // sarebbe una dichiarazione falsa nel manifest e un rifiuto ITMS-91053
    // all'upload; lo stesso audit prevedeva questa strada ("vuoto o con i reason
    // code se si aggiungono API"). La guardia fallisce sia per uso non dichiarato
    // sia per dichiarazione senza uso, così l'array non può tornare a mentire in
    // nessuna delle due direzioni.
    test('ogni target dichiara esattamente le required-reason API che usa', () {
      for (final MapEntry<String, List<String>> entry in _sourceDirs.entries) {
        final Map<String, List<String>> usedBy = <String, List<String>>{};
        for (final File file in _nativeSources(entry.value)) {
          final String source = file.readAsStringSync();
          _requiredReasonApis.forEach((String category, String pattern) {
            if (RegExp(pattern).hasMatch(source)) {
              (usedBy[category] ??= <String>[]).add(file.path);
            }
          });
        }
        final String manifest = _read('ios/${entry.key}/PrivacyInfo.xcprivacy');
        final Set<String> declared =
            _accessedApi.allMatches(manifest).map((RegExpMatch m) => m.group(1)!).toSet();
        expect(
          declared,
          usedBy.keys.toSet(),
          reason: '${entry.key}: il manifest deve dichiarare (con i suoi '
              'NSPrivacyAccessedAPITypeReasons) esattamente le API usate qui: $usedBy',
        );
        expect(
          _accessedApiReasons.allMatches(manifest).length,
          declared.length,
          reason: '${entry.key}: ogni NSPrivacyAccessedAPIType vuole i suoi motivi',
        );
      }
    });

    test('il pbxproj spedisce entrambi i manifest come risorse', () {
      final String pbx = _read('ios/Runner.xcodeproj/project.pbxproj');
      expect(
        RegExp(r'/\* PrivacyInfo\.xcprivacy in Resources \*/').allMatches(pbx).length,
        greaterThanOrEqualTo(2),
      );
    });
  });

  group('export compliance (N60)', () {
    test('ITSAppUsesNonExemptEncryption è dichiarata e false', () {
      final String plist = _read('ios/Runner/Info.plist');
      expect(
        plist,
        contains(RegExp(r'<key>ITSAppUsesNonExemptEncryption</key>\s*<false/>')),
      );
    });
  });

  group('purpose string HealthKit coerenti col codice (N241)', () {
    test('il watch non chiede alcun read type', () {
      final String swift = _read('ios/KiteWatch/Sensors/WorkoutController.swift');
      expect(swift, contains('read: []'),
          reason: 'se ora leggiamo da HealthKit vanno ripristinate le NSHealthShareUsageDescription');
    });

    test('nessuna NSHealthShareUsageDescription finché non leggiamo', () {
      final List<String> files = [
        'ios/Runner/Info.plist',
        'ios/Runner.xcodeproj/project.pbxproj',
        'ios/Runner/en.lproj/InfoPlist.strings',
        'ios/Runner/it.lproj/InfoPlist.strings',
        'ios/KiteWatch/en.lproj/InfoPlist.strings',
        'ios/KiteWatch/it.lproj/InfoPlist.strings',
      ];
      for (final String path in files) {
        expect(_read(path), isNot(contains('NSHealthShareUsageDescription')), reason: path);
      }
    });

    test('la NSHealthUpdateUsageDescription descrive la scrittura, in entrambe le lingue', () {
      expect(_read('ios/Runner/Info.plist'), contains('<key>NSHealthUpdateUsageDescription</key>'));
      expect(_read('ios/Runner/en.lproj/InfoPlist.strings'), contains('saves the sessions'));
      expect(_read('ios/Runner/it.lproj/InfoPlist.strings'), contains('salva come allenamenti'));
      expect(_read('ios/KiteWatch/it.lproj/InfoPlist.strings'), contains('salva come allenamenti'));
    });

    test('nessuna copy promette una lettura della frequenza cardiaca', () {
      final RegExp lie = RegExp(r'reads (your )?heart rate|legge la frequenza cardiaca', caseSensitive: false);
      final List<String> offenders = <String>[];
      for (final Directory dir in [Directory('lib'), Directory('ios/Runner'), Directory('ios/KiteWatch')]) {
        for (final FileSystemEntity entity in dir.listSync(recursive: true)) {
          if (entity is! File) continue;
          if (!RegExp(r'\.(dart|arb|plist|strings)$').hasMatch(entity.path)) continue;
          if (lie.hasMatch(entity.readAsStringSync())) offenders.add(entity.path);
        }
      }
      expect(offenders, isEmpty, reason: 'copy che promette una lettura HR mai richiesta: $offenders');
    });
  });
}
