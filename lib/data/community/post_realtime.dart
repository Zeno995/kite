/// Seam realtime del post aperto. Prima di questo file la sottoscrizione
/// viveva dentro `feed_providers.dart` con un `SupabaseClient` letto
/// direttamente: in tutta la suite quel client è `null`, quindi il canale, i
/// filtri e la callback non venivano mai eseguiti da un test (N11) e il bug
/// del `WidgetRef` disposto (audit 33) non aveva copertura.
///
/// L'evento porta con sé il minimo che serve a decidere in loco — tabella,
/// tipo di cambiamento e, quando Postgres lo espone, l'autore — così un
/// INSERT su `reactions` costa zero richieste invece di due (N258).
library;

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../remote/supabase_providers.dart';

enum PostRealtimeTable { comments, reactions }

enum PostRealtimeChange { insert, update, delete }

class PostRealtimeEvent {
  const PostRealtimeEvent({required this.table, required this.change, this.userId});

  final PostRealtimeTable table;
  final PostRealtimeChange change;

  /// `null` sui DELETE: senza `REPLICA IDENTITY FULL` Postgres manda solo la
  /// chiave primaria. Chi consuma non deve mai *dipendere* da questo campo,
  /// solo usarlo per riconoscere la propria eco.
  final String? userId;
}

abstract interface class PostRealtimeApi {
  /// Sottoscrive `comments` e `reactions` filtrate su [sessionId]; il
  /// callback restituito chiude il canale.
  VoidCallback subscribe({
    required String sessionId,
    required void Function(PostRealtimeEvent event) onEvent,
  });
}

class SupabasePostRealtimeApi implements PostRealtimeApi {
  SupabasePostRealtimeApi(this._client);

  final SupabaseClient _client;

  @override
  VoidCallback subscribe({
    required String sessionId,
    required void Function(PostRealtimeEvent event) onEvent,
  }) {
    void forward(PostRealtimeTable table, PostgresChangePayload payload) {
      final Map<String, dynamic> record = payload.eventType == PostgresChangeEvent.delete
          ? payload.oldRecord
          : payload.newRecord;
      onEvent(
        PostRealtimeEvent(
          table: table,
          change: switch (payload.eventType) {
            PostgresChangeEvent.insert => PostRealtimeChange.insert,
            PostgresChangeEvent.delete => PostRealtimeChange.delete,
            _ => PostRealtimeChange.update,
          },
          userId: record['user_id'] as String?,
        ),
      );
    }

    PostgresChangeFilter filter() => PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'session_id',
      value: sessionId,
    );

    final RealtimeChannel channel = _client
        .channel('post-$sessionId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'comments',
          filter: filter(),
          callback: (payload) => forward(PostRealtimeTable.comments, payload),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'reactions',
          filter: filter(),
          callback: (payload) => forward(PostRealtimeTable.reactions, payload),
        )
        .subscribe();

    return () {
      _client.removeChannel(channel).ignore();
    };
  }
}

/// `null` quando il backend non è configurato (offline, e ogni widget test che
/// non lo overrida): chi sottoscrive riceve un no-op, senza dover sapere se il
/// realtime sia possibile.
final postRealtimeApiProvider = Provider<PostRealtimeApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabasePostRealtimeApi(client);
});
