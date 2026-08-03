import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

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

  MethodChannelWatchSync() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sessionPayload') {
        final decoded =
            (jsonDecode(call.arguments as String) as Map).cast<String, dynamic>();
        _controller.add(decoded);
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
