import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/account_deletion.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('AccountDeletionResult.fromJson', () {
    test('legge appleRevoked e i contatori per bucket', () {
      final AccountDeletionResult result = AccountDeletionResult.fromJson(const {
        'deleted': true,
        'appleRevoked': true,
        'storageRemoved': {'tracks': 12, 'avatars': 1},
      });
      expect(result.appleRevoked, isTrue);
      expect(result.storageRemoved['tracks'], 12);
      expect(result.storageRemoved['avatars'], 1);
    });

    test('campi assenti o di tipo sbagliato non diventano numeri inventati', () {
      final AccountDeletionResult result =
          AccountDeletionResult.fromJson(const {'deleted': true});
      // Data honesty: nessun conteggio → mappa vuota, mai zeri finti.
      expect(result.appleRevoked, isFalse);
      expect(result.storageRemoved, isEmpty);

      final AccountDeletionResult broken = AccountDeletionResult.fromJson(const {
        'deleted': true,
        'appleRevoked': 'yes',
        'storageRemoved': ['tracks'],
      });
      expect(broken.appleRevoked, isFalse);
      expect(broken.storageRemoved, isEmpty);
    });

    test('un 200 senza deleted:true non è una cancellazione', () {
      expect(
        () => AccountDeletionResult.fromJson(const {'deleted': false}),
        throwsA(isA<AccountDeletionException>().having(
          (AccountDeletionException e) => e.failure,
          'failure',
          AccountDeletionFailure.server,
        )),
      );
    });
  });

  group('mapFunctionException', () {
    test('401 → unauthorized (sessione scaduta, niente da riprovare a vuoto)', () {
      final AccountDeletionException mapped =
          mapFunctionException(const FunctionsHttpException(status: 401));
      expect(mapped.failure, AccountDeletionFailure.unauthorized);
      expect(mapped.status, 401);
    });

    test('500 → server', () {
      expect(
        mapFunctionException(const FunctionsHttpException(status: 500)).failure,
        AccountDeletionFailure.server,
      );
    });

    test('errore di trasporto (status 0) → network', () {
      final AccountDeletionException mapped =
          mapFunctionException(const FunctionsFetchException(details: 'socket'));
      expect(mapped.failure, AccountDeletionFailure.network);
      expect(mapped.status, 0);
    });
  });
}
