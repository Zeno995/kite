/// Modelli del Coach reale (fase 3). Sostituiscono, per le schermate, i
/// `CoachInsight`/`CoachMessage` mock di `data/mock/mock_data.dart`: qui non
/// esistono barre di confronto, serie di grafico o valori target, perché il
/// Coach reale restituisce testo, non dati numerici da ridisegnare. Un
/// grafico va costruito solo su metriche locali già misurate (E10.5), mai su
/// numeri prodotti da un modello linguistico.
library;

enum CoachInsightKind {
  pattern,
  progression,
  milestone,

  /// Risposta a una domanda in chat (8.2).
  answer;

  static CoachInsightKind fromName(String name) =>
      CoachInsightKind.values.firstWhere(
        (CoachInsightKind k) => k.name == name,
        orElse: () => CoachInsightKind.answer,
      );
}

class CoachInsight {
  const CoachInsight({
    required this.kind,
    required this.headline,
    required this.body,
  });

  final CoachInsightKind kind;
  final String headline;
  final String body;
}

class CoachResult {
  const CoachResult({
    required this.insights,
    required this.cached,
    required this.createdAt,
  });

  final List<CoachInsight> insights;

  /// `true` quando la risposta arriva dalla cache server (`coach_insights`):
  /// nessuna nuova chiamata a DeepSeek, nessun consumo di quota.
  final bool cached;
  final DateTime createdAt;
}
