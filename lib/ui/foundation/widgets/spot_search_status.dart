/// Scala di stato (unica) della ricerca spot: debounce, messaggi e ordine
/// dei rami. Vive qui e non dentro una delle due UI perché i chiamanti sono
/// due — l'onboarding (`step3_home_spot.dart`) e la sheet riusabile
/// (`spot_picker_sheet.dart`) — e la copia divergente è già costata una
/// regressione: la sheet, nata come copia dell'onboarding, aveva perso il
/// ramo d'errore e diceva "Nessuno spot trovato." su un errore di rete.
/// Chi aggiunge un ramo lo aggiunge qui e lo ottiene su entrambe.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/community_models.dart';

/// Il campo di ricerca interroga `spotSearchProvider` solo dopo questa pausa:
/// mai una richiesta per battuta.
const Duration kSpotSearchDebounce = Duration(milliseconds: 300);

const String kSpotSearchOfflineMessage =
    'Serve una connessione per cercare uno spot.';
const String kSpotSearchEmptyPromptMessage = 'Cerca uno spot per nome.';
const String kSpotSearchNoResultsMessage = 'Nessuno spot trovato.';

/// Distinto da [kSpotSearchNoResultsMessage]: la query non è mai arrivata a
/// buon fine — dire "Nessuno spot trovato." in quel caso sarebbe una bugia
/// sui dati (audit 9). `spotSearchProvider` propaga apposta l'errore invece
/// di ridurlo a lista vuota (`spot_repository.dart`).
const String kSpotSearchErrorMessage = 'Ricerca non riuscita. Riprova.';

/// Messaggio da mostrare al posto della lista, `''` se la lista va mostrata.
///
/// Ordine deliberato: offline vince su tutto (nessuna query è partita),
/// poi la query vuota, poi **l'errore** su "nessun risultato", che resta
/// l'ultimo ramo e solo a caricamento finito.
String spotSearchStatusMessage({
  required bool offline,
  required String query,
  required AsyncValue<List<SpotInfo>> results,
}) {
  if (offline) return kSpotSearchOfflineMessage;
  if (query.isEmpty) return kSpotSearchEmptyPromptMessage;
  if (results.hasError) return kSpotSearchErrorMessage;
  final List<SpotInfo> spots = results.valueOrNull ?? const <SpotInfo>[];
  if (spots.isEmpty && !results.isLoading) return kSpotSearchNoResultsMessage;
  return '';
}
