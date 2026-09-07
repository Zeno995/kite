import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/kite_log.dart';
import '../domain/watch_payload.dart';

/// Contratto di ricezione sessioni dal watch. Il lato Swift (piano 1b)
/// invia sul canale `kite/watch_sync` il metodo `sessionPayload` con una
/// stringa JSON conforme allo schema WatchPayload v1.
abstract interface class WatchSync {
  Stream<Map<String, dynamic>> incomingPayloads();
}

class MethodChannelWatchSync implements WatchSync {
  static const MethodChannel _channel = MethodChannel('kite/watch_sync');
  final StreamController<Map<String, dynamic>> _controller =
      StreamController.broadcast();
  final Future<String> Function(Map<String, dynamic> payload)? onPayload;

  /// [onPayload] persiste il payload e ritorna l'id sessione: la reply del
  /// canale (=ack verso il watch) parte SOLO dopo che la persistenza è
  /// completata (docs/notes/fase1b-vincoli-da-review.md, vincolo 1).
  MethodChannelWatchSync({this.onPayload}) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sessionPayload') {
        // `malformed_payload` descrive UN PAYLOAD IRRECUPERABILE, e il lato
        // Swift lo tratta come tale: quarantena + ack, cioè il watch svuota
        // l'outbox e quella sessione non tornerà mai più. Ci finiscono i due
        // guasti deterministici, quelli che si ripeterebbero identici a ogni
        // drain: la stringa che non è JSON (qui sotto) e il JSON che non è un
        // WatchPayload (`MalformedPayloadError`, sollevato dal parse di
        // confine dentro `onPayload`). NON ci finisce un
        // `FormatException`/`TypeError` qualsiasi nato dentro `onPayload` —
        // un `DateTime.parse` o un cast sbagliato nella pipeline di ingest è
        // un bug nostro su un payload sano: quello risale non tradotto, il
        // canale risponde con un errore generico e Swift lascia il file in
        // inbox per il prossimo drain.
        final Map<String, dynamic> decoded;
        try {
          decoded = (jsonDecode(call.arguments as String) as Map)
              .cast<String, dynamic>();
        } on FormatException catch (e) {
          throw PlatformException(code: 'malformed_payload', message: '$e');
        } on TypeError catch (e) {
          throw PlatformException(code: 'malformed_payload', message: '$e');
        }

        try {
          final id = await onPayload?.call(decoded);
          _controller.add(decoded);
          return id;
        } on UnsupportedSchemaError catch (e) {
          throw PlatformException(code: 'unsupported_schema', message: '$e');
        } on MalformedPayloadError catch (e) {
          throw PlatformException(code: 'malformed_payload', message: '$e');
        }
      }
      return null;
    });
    unawaited(_announceReady());
  }

  /// N155: il lato Swift tiene i payload in `watch-inbox/` e li consegna solo
  /// dopo questo annuncio. Drenare prima significava spedirli su un canale
  /// senza handler: il buffer di Flutter tiene UN messaggio per canale
  /// (`channel_buffers.dart`, `kDefaultBufferSize = 1`) e risponde `null` a
  /// quelli in overflow, quindi con due sessioni in coda solo l'ultima
  /// veniva ingerita per avvio.
  Future<void> _announceReady() async {
    try {
      await _channel.invokeMethod<void>('ready');
    } catch (e, st) {
      // Nessun bridge nativo (host di test, futuro Android): non c'è inbox
      // da drenare, e non è un errore per l'utente.
      KiteLog.w('watch_sync.ready',
          'annuncio ready al bridge nativo non riuscito',
          error: e, stackTrace: st);
    }
  }

  @override
  Stream<Map<String, dynamic>> incomingPayloads() => _controller.stream;
}

class FakeWatchSync implements WatchSync {
  final StreamController<Map<String, dynamic>> _controller =
      StreamController.broadcast();

  void emit(Map<String, dynamic> payload) => _controller.add(payload);

  @override
  Stream<Map<String, dynamic>> incomingPayloads() => _controller.stream;
}
