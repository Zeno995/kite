import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'session_repository.dart';

/// Iniettato da `main()` via `ProviderScope.overrides` una volta pronti
/// `KiteDb` e `SessionRepository`. Nessun default utilizzabile: un uso
/// senza override è un errore di programmazione (wiring mancante), non uno
/// stato "vuoto" da gestire silenziosamente.
final sessionRepositoryProvider = Provider<SessionRepository>((ref) {
  throw UnimplementedError('sessionRepositoryProvider non è stato sovrascritto');
});
