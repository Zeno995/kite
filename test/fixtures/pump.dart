/// Attesa condizionata per i test che non possono `await`are il lavoro che
/// stanno osservando: un drain partito fire-and-forget da un listener
/// Riverpod o dal tick di un timer. Da quando il gzip della traccia gira
/// sempre in `Isolate.run` (A93) quel lavoro include lo spawn di un
/// isolate, che non si chiude in due microtask — sondare l'event loop
/// reale è l'unico modo onesto di aspettarlo, e a differenza di un
/// `Future.delayed` fisso non introduce attese inutili né flake.
library;

import 'package:flutter_test/flutter_test.dart';

Future<void> waitUntil(
  Future<bool> Function() done, {
  String reason = 'condizione mai soddisfatta',
  Duration timeout = const Duration(seconds: 10),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (await done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('waitUntil: $reason (timeout ${timeout.inSeconds}s)');
}
