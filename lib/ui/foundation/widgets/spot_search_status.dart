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

/// Stato della ricerca. Un enum e non il messaggio già formattato: la copy
/// vive nell'ARB (`KiteL10n.spotSearchMessage`) e i chiamanti che devono
/// distinguere un ramo — la sheet mostra RIPROVA solo su [error] — lo fanno
/// sul valore, non confrontando stringhe localizzate (E7.5).
enum SpotSearchStatus {
  /// Nessuna query è mai partita: manca il backend.
  offline,

  /// Non è stato ancora digitato nulla.
  emptyPrompt,

  /// Richiesta in volo e niente ancora da mostrare (N306).
  searching,

  /// La query non è arrivata a buon fine — distinto da [noResults], che
  /// sarebbe una bugia sui dati (audit 9).
  error,

  /// Query completata, zero spot. È anche il ramo su cui il picker offre
  /// "Proponi «query»": è esattamente il momento in cui l'utente italiano
  /// scopriva che il proprio spot non esiste, e fino a qui non aveva nessuna
  /// via d'uscita.
  noResults,

  /// C'è una lista da mostrare: nessun messaggio.
  ready,
}

/// Stato da mostrare al posto della lista ([SpotSearchStatus.ready] se la
/// lista va mostrata).
///
/// Ordine deliberato: offline vince su tutto (nessuna query è partita),
/// poi la query vuota, poi la **ricerca in volo** (finché non c'è ancora
/// nulla da mostrare), poi **l'errore** su "nessun risultato", che resta
/// l'ultimo ramo e solo a caricamento finito.
SpotSearchStatus spotSearchStatus({
  required bool offline,
  required String query,
  required AsyncValue<List<SpotInfo>> results,
}) {
  if (offline) return SpotSearchStatus.offline;
  if (query.isEmpty) return SpotSearchStatus.emptyPrompt;
  // `hasValue` sta a guardia del solo caso in cui la lista precedente vale
  // ancora la pena di mostrarla (refresh della stessa query): al cambio di
  // query il provider è nuovo e non ha valore, quindi si dice "sto cercando".
  if (results.isLoading && !results.hasValue) return SpotSearchStatus.searching;
  if (results.hasError) return SpotSearchStatus.error;
  final List<SpotInfo> spots = results.valueOrNull ?? const <SpotInfo>[];
  if (spots.isEmpty && !results.isLoading) return SpotSearchStatus.noResults;
  return SpotSearchStatus.ready;
}
