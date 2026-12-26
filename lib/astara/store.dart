import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';

import 'config.dart';

/// A subscription as the store offers it.
class Offer {
  const Offer(this.id, this.price);
  final String id;

  /// As the store writes it for this person, such as "4,99 €".
  final String price;
  bool get isAnnual => id == annualSubscription;
}

/// A subscription that is paid for.
class ActiveSubscription {
  const ActiveSubscription({
    required this.store,
    required this.id,
    required this.proof,
  });

  /// `apple` or `google`.
  final String store;
  final String id;

  /// What the server checks with the store.
  final String proof;
}

/// The app store's subscriptions. Tells when [active] changes.
abstract class Subscriptions extends ChangeNotifier {
  ActiveSubscription? active;

  /// Why the last purchase didn't work, until the next.
  String? problem;
  bool isBuying = false;

  Future<void> start();
  Future<List<Offer>> offers();
  Future<void> buy(Offer offer);

  /// Asks the store again what is paid for.
  Future<void> refresh();
}

class StoreSubscriptions extends Subscriptions {
  final _store = InAppPurchase.instance;
  final _details = <String, ProductDetails>{};
  StreamSubscription<List<PurchaseDetails>>? _updates;

  @override
  Future<void> start() async {
    _updates ??= _store.purchaseStream.listen(_updated);
    await refresh();
  }

  @override
  void dispose() {
    _updates?.cancel();
    super.dispose();
  }

  Future<void> _updated(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          continue;
        case PurchaseStatus.error:
          problem = purchase.error?.message ?? 'The purchase did not work.';
        case PurchaseStatus.canceled:
          problem = null;
        case PurchaseStatus.purchased || PurchaseStatus.restored:
          problem = null;
      }
      isBuying = false;
      // The store gives the money back if it never hears of this.
      if (purchase.pendingCompletePurchase) {
        await _store.completePurchase(purchase);
      }
    }
    await refresh();
    notifyListeners();
  }

  @override
  Future<void> refresh() async {
    final ActiveSubscription? now;
    try {
      now = Platform.isAndroid ? await _google() : await _apple();
    } catch (_) {
      return; // What was known still holds.
    }
    if (now?.proof == active?.proof) return;
    active = now;
    notifyListeners();
  }

  Future<ActiveSubscription?> _apple() async {
    // Also works offline.
    for (final t in await SK2Transaction.currentEntitlements()) {
      if (subscriptions.contains(t.productId) && t.receiptData != null) {
        return ActiveSubscription(
          store: 'apple',
          id: t.productId,
          proof: t.receiptData!,
        );
      }
    }
    return null;
  }

  Future<ActiveSubscription?> _google() async {
    if (!await _store.isAvailable()) return active;
    final result = await _store
        .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
        .queryPastPurchases();
    if (result.error != null) return active;
    for (final p in result.pastPurchases) {
      if (!subscriptions.contains(p.productID) ||
          p.status == PurchaseStatus.pending) {
        continue;
      }
      if (p.pendingCompletePurchase) await _store.completePurchase(p);
      return ActiveSubscription(
        store: 'google',
        id: p.productID,
        proof: p.verificationData.serverVerificationData,
      );
    }
    return null;
  }

  @override
  Future<List<Offer>> offers() async {
    try {
      if (!await _store.isAvailable()) return const [];
      final found = await _store.queryProductDetails(subscriptions);
      for (final p in found.productDetails) {
        // Google lists every way to pay for one; the first is the usual.
        _details.putIfAbsent(p.id, () => p);
      }
    } catch (_) {
      return const [];
    }
    return [
      for (final id in [annualSubscription, monthlySubscription])
        if (_details[id] case final p?) Offer(id, p.price),
    ];
  }

  @override
  Future<void> buy(Offer offer) async {
    problem = null;
    isBuying = true;
    notifyListeners();
    try {
      // The plugin's name for everything that isn't used up, subscriptions too.
      await _store.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: _details[offer.id]!),
      );
    } catch (e) {
      isBuying = false;
      problem = 'The store can’t start this purchase right now.';
      notifyListeners();
    }
  }
}
