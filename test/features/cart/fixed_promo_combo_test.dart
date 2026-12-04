import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/cart/cart_service.dart';
import 'package:motolink_pro_app/features/cart/mobile_checkout_model.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/promo_campaign_model.dart';

import 'cart_draft_test.dart' show MemoryDrafts;

void main() {
  const chains = PartModel(
    id: 'a',
    nombre: 'Cadena',
    precio: 10,
    stock: 20,
    minOrderQty: 5,
    ownerId: 'supplier',
  );
  const discs = PartModel(
    id: 'b',
    nombre: 'Disco',
    precio: 10,
    stock: 4,
    minOrderQty: 10,
    ownerId: 'supplier',
  );
  final now = DateTime.now();
  final combo = PromoCampaignModel(
    id: 'combo',
    internalTitle: 'Combo',
    displayTitle: 'Combo',
    campaignType: PromoCampaignModel.typeBanner,
    imageStoragePath: 'banner.png',
    imagePublicUrl: 'https://example.com/banner.png',
    actionType: PromoCampaignModel.actionOpenCombo,
    startsAt: now.subtract(const Duration(days: 1)),
    endsAt: now.add(const Duration(days: 1)),
    priority: 0,
    isActive: true,
    importadorId: 'supplier',
    productId: chains.id,
    productIds: [chains.id, discs.id],
    productQuantities: {chains.id: 2, discs.id: 3},
    comboPriceUsd: 10.01,
  );

  test('fixed combo keeps loose SKU price and exact total', () {
    final cart = CartService();
    cart.addOrIncrement(chains, delta: 5, precioUnitarioAliadoRef: 10);
    cart.setSupplierCurrencies({'supplier': false});

    expect(cart.setPromoCombo(combo, [discs, chains], 1), isTrue);
    expect(cart.lines.where((line) => line.part.id == chains.id).length, 2);
    expect(cart.lines.first.quantity, 5);
    expect(cart.lines.first.precioUnitarioAliadoRef, 10);
    expect(
        cart.comboPriceUsdForImportador('supplier'), closeTo(10.01, 0.000001));
    expect(cart.supplierCurrencyPreferences['supplier'], isTrue);
    final quote = MobileSupplierTotals(
      lines: cart.lines,
      payUsd: true,
      availableCredit: 0,
    );
    expect(quote.products, closeTo(60.01, 0.000001));
    expect(cart.lines.last.snapshot().checkoutPayload, {
      'product_id': 'a',
      'cantidad': 2,
      'combo_campaign_id': 'combo',
      'combo_price_cents': 1001
    });

    cart.setQuantity(chains.id, 6);
    expect(cart.lines.last.quantity, 2);
    expect(cart.setPromoCombo(combo, [chains, discs], 2), isFalse);
    expect(cart.promoComboCount(combo.id), 1);
    cart.removePromoCombo(combo.id);
    expect(cart.lines.single.quantity, 6);
    expect(cart.supplierCurrencyPreferences['supplier'], isFalse);
  });

  test('restoring keeps loose units when the combo is no longer offered',
      () async {
    final storage = MemoryDrafts();
    final parts = {chains.id: chains, discs.id: discs};
    Future<CartService> openCart(List<PromoCampaignModel> campaigns) async {
      final cart = CartService();
      await cart.openAccount(
        accountKey: 'fixed-combo-qa',
        storage: storage,
        loadProduct: (id) async => parts[id],
        loadPromos: () async => campaigns,
      );
      return cart;
    }

    final first = await openCart([combo]);
    first.addOrIncrement(chains, delta: 5, precioUnitarioAliadoRef: 10);
    expect(first.setPromoCombo(combo, parts.values.toList(), 1), isTrue);
    await first.saved;

    final live = await openCart([combo]);
    expect(live.promoComboCount(combo.id), 1);
    expect(live.lines.where((line) => line.part.id == chains.id), hasLength(2));

    final unavailable = await openCart([]);
    expect(unavailable.promoComboCount(combo.id), 0);
    expect(unavailable.lines.single.part.id, chains.id);
    expect(unavailable.lines.single.quantity, 5);
    expect(unavailable.lines.single.precioUnitarioAliadoRef, 10);
  });

  test('a partial recipe leaves the bag unchanged', () {
    final cart = CartService();
    expect(cart.setPromoCombo(combo, [chains], 1), isFalse);
    expect(cart.isEmpty, isTrue);
    expect(cart.supplierCurrencyPreferences, isEmpty);
  });
}
