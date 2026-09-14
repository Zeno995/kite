/// Il ponte fra StoreKit e la nostra fonte di verità. Due sole operazioni:
/// chiedere al server se l'utente è premium (`public.has_premium()`, E10.11)
/// e consegnargli una transazione firmata perché la verifichi
/// (`verify_purchase`, E10.12).
///
/// Regola che vale per tutto E10: **StoreKit non decide chi è premium**. Dice
/// solo che una transazione esiste; se è valida, a chi appartiene e fino a
/// quando vale lo stabilisce il server, che è l'unico posto in cui anche le
/// notifiche Apple (E10.13) scrivono. Il client non ha mai una via per
/// concedersi il premium da solo.
library;

import 'dart:io' show SocketException;

import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';

/// Stato dell'abbonamento come lo racconta il server dopo una verifica.
class PremiumStatus {
  const PremiumStatus({required this.active, this.productId, this.expiresAt});

  final bool active;
  final String? productId;

  /// Ora locale, `null` per un abbonamento senza scadenza nota. Non viene mai
  /// inventata: se il server non la manda, resta `null` e la UI mostra `—`.
  final DateTime? expiresAt;

  static const PremiumStatus none = PremiumStatus(active: false);
}

/// Perché la verifica non è andata a buon fine. Serve al chiamante per
/// decidere l'unica cosa che conta davvero: se la transazione StoreKit va
/// chiusa (fallimento definitivo) o lasciata aperta perché venga riproposta
/// (fallimento temporaneo).
enum EntitlementFailure {
  /// 401: sessione Supabase assente o scaduta.
  authRequired,

  /// 403 `invalid_transaction`: firma non valida, bundle id diverso.
  invalidTransaction,

  /// 403 `unknown_product`: prodotto fuori dall'allowlist server.
  unknownProduct,

  /// 409: lo stesso abbonamento Apple è già legato a un altro account Kite.
  alreadyLinked,

  /// Rete assente o irraggiungibile: temporaneo, si riproverà.
  network,

  /// 5xx o risposta illeggibile: temporaneo.
  server,
}

class EntitlementVerificationException implements Exception {
  const EntitlementVerificationException(this.failure, [this.detail]);

  final EntitlementFailure failure;
  final String? detail;

  @override
  String toString() =>
      'EntitlementVerificationException(${failure.name}${detail == null ? '' : ', $detail'})';
}

abstract interface class EntitlementApi {
  /// Verità server: `public.has_premium()`.
  Future<bool> hasPremium();

  /// Manda a `verify_purchase` il `serverVerificationData` della transazione
  /// (per StoreKit 2 è la sua `jwsRepresentation`) e restituisce lo stato
  /// appena scritto su `public.entitlements`.
  Future<PremiumStatus> verify(String jws);
}

class SupabaseEntitlementApi implements EntitlementApi {
  SupabaseEntitlementApi(this._client);

  final SupabaseClient _client;

  @override
  Future<bool> hasPremium() async {
    final Object? result = await _client.rpc<Object?>('has_premium');
    return result == true;
  }

  @override
  Future<PremiumStatus> verify(String jws) async {
    final FunctionResponse response;
    try {
      response = await _client.functions.invoke('verify_purchase', body: <String, String>{'jws': jws});
    } on FunctionException catch (e, st) {
      final EntitlementFailure failure = _failureFor(e);
      KiteLog.e(
        'iap',
        'verify_purchase ha risposto ${e.status} (${failure.name})',
        error: e,
        stackTrace: st,
      );
      throw EntitlementVerificationException(failure, 'HTTP ${e.status}');
    } on SocketException catch (e, st) {
      KiteLog.w('iap', 'verify_purchase irraggiungibile', error: e, stackTrace: st);
      throw const EntitlementVerificationException(EntitlementFailure.network);
    } on ClientException catch (e, st) {
      KiteLog.w('iap', 'verify_purchase: chiamata interrotta', error: e, stackTrace: st);
      throw const EntitlementVerificationException(EntitlementFailure.network);
    } catch (e, st) {
      KiteLog.e('iap', 'verify_purchase: errore inatteso', error: e, stackTrace: st);
      throw const EntitlementVerificationException(EntitlementFailure.server);
    }

    final Object? data = response.data;
    if (data is! Map<String, dynamic>) {
      KiteLog.e('iap', 'verify_purchase: corpo inatteso (${data.runtimeType})');
      throw const EntitlementVerificationException(EntitlementFailure.server);
    }
    final Object? expiresAt = data['expiresAt'];
    final Object? productId = data['productId'];
    return PremiumStatus(
      active: data['active'] == true,
      productId: productId is String ? productId : null,
      expiresAt: expiresAt is String ? DateTime.tryParse(expiresAt)?.toLocal() : null,
    );
  }

  /// I codici sono quelli del contratto di E10.12. Il corpo d'errore serve a
  /// distinguere i due 403, che portano a messaggi diversi.
  EntitlementFailure _failureFor(FunctionException e) {
    final Object? details = e.details;
    final Object? code = details is Map ? details['error'] : null;
    return switch (e.status) {
      // `FunctionsFetchException` (fallimento di trasporto, nessuna risposta)
      // arriva qui con status 0: è rete assente, non un rifiuto del server.
      0 => EntitlementFailure.network,
      401 => EntitlementFailure.authRequired,
      403 when code == 'unknown_product' => EntitlementFailure.unknownProduct,
      403 => EntitlementFailure.invalidTransaction,
      409 => EntitlementFailure.alreadyLinked,
      >= 500 => EntitlementFailure.server,
      _ => EntitlementFailure.server,
    };
  }
}
