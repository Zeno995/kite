import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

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
        try {
          final decoded = (jsonDecode(call.arguments as String) as Map)
              .cast<String, dynamic>();
          final id = await onPayload?.call(decoded);
          _controller.add(decoded);
          return id;
        } on UnsupportedSchemaError catch (e) {
          throw PlatformException(code: 'unsupported_schema', message: '$e');
        } on FormatException catch (e) {
          throw PlatformException(code: 'malformed_payload', message: '$e');
        } on TypeError catch (e) {
          throw PlatformException(code: 'malformed_payload', message: '$e');
        }
      }
      return null;
    });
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
