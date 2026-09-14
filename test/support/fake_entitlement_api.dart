import 'package:kite/data/iap/entitlement_api.dart';

/// [EntitlementApi] finta guidata dal test. Le liste pubbliche registrano
/// cosa è stato mandato al server, così i test possono asserire *che il JWS
/// giusto è arrivato a verify_purchase*, non solo l'esito.
class FakeEntitlementApi implements EntitlementApi {
  FakeEntitlementApi({
    this.premium = false,
    this.verifyResult = const PremiumStatus(active: true, productId: 'com.enzocorsiero.kite.pro.yearly'),
    this.verifyError,
    this.hasPremiumError,
  });

  bool premium;
  PremiumStatus verifyResult;

  /// Se valorizzato, [verify] lo rilancia (rete assente, 403, 409…).
  Object? verifyError;

  /// Se valorizzato, [hasPremium] lo rilancia (backend irraggiungibile).
  Object? hasPremiumError;

  final List<String> verifiedJws = <String>[];
  int hasPremiumCalls = 0;

  @override
  Future<bool> hasPremium() async {
    hasPremiumCalls++;
    final Object? err = hasPremiumError;
    if (err != null) throw err;
    return premium;
  }

  @override
  Future<PremiumStatus> verify(String jws) async {
    verifiedJws.add(jws);
    final Object? err = verifyError;
    if (err != null) throw err;
    return verifyResult;
  }
}
