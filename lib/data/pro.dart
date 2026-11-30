import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_purchase/in_app_purchase.dart';

class ProAccess extends ChangeNotifier {
  // UNVERIFIED: create and confirm the yearly product on both stores.
  static const productId = String.fromEnvironment(
    'TRAIL_YEARLY_PRODUCT',
    defaultValue: 'trail_offline_pro_yearly',
  );
  static const _verifierUrl = String.fromEnvironment('TRAIL_RECEIPT_VERIFIER');
  final bool _preview =
      kDebugMode && const bool.fromEnvironment('TRAIL_PRO_PREVIEW');
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  ProductDetails? product;
  String? notice;
  bool _disposed = false;
  DateTime? _expiration;

  Uri? get _verifier {
    final uri = Uri.tryParse(_verifierUrl);
    return uri?.scheme == 'https' && uri!.host.isNotEmpty ? uri : null;
  }

  bool get enabled =>
      _preview || (_expiration?.isAfter(DateTime.now()) ?? false);
  bool get configured => _verifier != null;

  Future<void> load() async {
    if (!configured) return;
    final store = InAppPurchase.instance;
    _subscription ??= store.purchaseStream.listen(
      _handle,
      onError: (Object e) {
        _message('The store could not confirm your purchase.');
      },
    );
    if (!await store.isAvailable()) {
      _message('The store is not available on this device.');
      return;
    }
    final result = await store.queryProductDetails({productId});
    product = result.productDetails.firstOrNull;
    _message(product == null ? 'The yearly product was not found.' : null);
    if (product != null) await restore();
  }

  Future<void> _handle(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases.where((p) => p.productID == productId)) {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          _message('Purchase pending.');
        case PurchaseStatus.canceled:
          _message('Purchase canceled.');
        case PurchaseStatus.error:
          _message('The store could not complete the purchase.');
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _verify(purchase);
      }
    }
  }

  Future<void> _verify(PurchaseDetails purchase) async {
    final uri = _verifier;
    if (uri == null) return;
    try {
      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'source': purchase.verificationData.source,
              'productId': purchase.productID,
              'receipt': purchase.verificationData.serverVerificationData,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw const FormatException();
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final expiration = DateTime.tryParse(body['expiresAt'] as String? ?? '');
      if (body['active'] != true ||
          expiration == null ||
          !expiration.isAfter(DateTime.now())) {
        _expiration = null;
        _message('No active yearly subscription was verified.');
        return;
      }
      _expiration = expiration;
      _message(null);
      if (purchase.pendingCompletePurchase) {
        await InAppPurchase.instance.completePurchase(purchase);
      }
    } catch (_) {
      _message('The receipt could not be verified. Try restoring purchases.');
    }
  }

  Future<void> purchase() async {
    final item = product;
    if (!configured || item == null) return;
    await InAppPurchase.instance.buyNonConsumable(
      purchaseParam: PurchaseParam(productDetails: item),
    );
  }

  Future<void> restore() async {
    if (configured) await InAppPurchase.instance.restorePurchases();
  }

  void _message(String? value) {
    if (_disposed) return;
    notice = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
