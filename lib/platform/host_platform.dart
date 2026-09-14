/// Piattaforma ospite, come seam iniettabile (N209).
///
/// Non è uno zucchero su `Platform.isAndroid`: è la risposta a una domanda
/// di prodotto — *questo dispositivo può produrre una sessione?* Oggi la
/// risposta è "solo iOS", perché l'unico produttore è il
/// `MethodChannel('kite/watch_sync')` (`lib/platform/watch_sync.dart`),
/// implementato esclusivamente in `ios/Runner/AppDelegate.swift`. Quando la
/// fase Android sceglierà una sorgente (vedi
/// `docs/notes/2026-09-05-android-fase-successiva.md`), cambia
/// [KiteHostPlatformX.hasSessionSource] e il resto della UI segue.
///
/// La UI legge sempre [hostPlatformProvider], mai `defaultTargetPlatform`
/// diretto: così un widget test può forzare Android con un
/// `overrideWithValue` invece di sporcare
/// `debugDefaultTargetPlatformOverride` (che va ripulito a mano e altera
/// anche transizioni e scrollbar).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum KiteHostPlatform { ios, android, other }

extension KiteHostPlatformX on KiteHostPlatform {
  bool get isIos => this == KiteHostPlatform.ios;

  bool get isAndroid => this == KiteHostPlatform.android;

  /// `true` solo dove esiste un produttore di sessioni. Vedi il doc di
  /// libreria: cambiare questa riga è la decisione di prodotto, non un
  /// dettaglio implementativo.
  bool get hasSessionSource => this == KiteHostPlatform.ios;
}

KiteHostPlatform hostPlatformFromTarget(TargetPlatform platform) =>
    switch (platform) {
      TargetPlatform.iOS => KiteHostPlatform.ios,
      TargetPlatform.android => KiteHostPlatform.android,
      _ => KiteHostPlatform.other,
    };

/// `Provider` (non `const`): il valore è fisso per l'intero processo, ma
/// deve restare sovrascrivibile nei test.
final Provider<KiteHostPlatform> hostPlatformProvider =
    Provider<KiteHostPlatform>(
      (Ref ref) => kIsWeb
          ? KiteHostPlatform.other
          : hostPlatformFromTarget(defaultTargetPlatform),
    );
