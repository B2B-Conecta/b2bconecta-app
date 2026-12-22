import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/cart/cart_service.dart';
import 'package:motolink_pro_app/features/cart/mobile_checkout_model.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';

void main() {
  group('Admin catalog publication markup — Flutter purchase flow', () {
    test(
      'PartModel.fromJson uses server published_price_usd & published_sale_price_usd while keeping base price intact',
      () {
        final part = PartModel.fromJson({
          'id': 'prod-1',
          'owner_id': 'imp-1',
          'name': 'Kit Freno Delantero',
          'price_usd': 100.0,
          'sale_price_usd': 90.0,
          'published_price_usd': 115.0,
          'published_sale_price_usd': 103.5,
          'stock': 25,
          'is_active': true,
          'profiles': {
            'business_name': 'Bodega Miranda',
            'catalog_publish_as_platform': false,
          },
        });

        // Base prices remain untouched for supplier/inventory views.
        expect(part.precio, 100.0);
        expect(part.salePriceUsd, 90.0);

        // Retailer-facing prices match authoritative server published prices.
        expect(part.publishedListPriceUsd, 115.0);
        expect(part.publishedSalePriceUsd, 103.5);
        expect(part.precioUnitarioParaAliado(quantity: 1), 115.0);
        expect(part.tieneOfertaDirecta, isTrue);
      },
    );

    test(
      'PartModel applies ownerPlatformCatalogMarkupPct fallback even when catalog_publish_as_platform is false',
      () {
        final part = PartModel.fromJson({
          'id': 'prod-fallback',
          'owner_id': 'imp-2',
          'name': 'Bujia Iridium',
          'price_usd': 80.0,
          'sale_price_usd': 72.0,
          'stock': 40,
          'is_active': true,
          'profiles': {
            'catalog_publish_as_platform': false,
            'platform_catalog_markup_pct': 25.0,
          },
        });

        expect(part.precio, 80.0);
        expect(part.salePriceUsd, 72.0);
        expect(part.publishedListPriceUsd, 100.0);
        expect(part.publishedSalePriceUsd, 90.0);
        expect(part.precioUnitarioParaAliado(quantity: 1), 100.0);
      },
    );

    test(
      'Cart, checkoutUnitPrice (BOLIVARES/DIVISAS), and checkoutPayload align on published price with volume discounts',
      () {
        final globalSupplierPart = PartModel.fromJson({
          'id': 'prod-global',
          'owner_id': 'imp-global',
          'name': 'Pastilla Ceramica',
          'price_usd': 100.0,
          'sale_price_usd': 90.0,
          'published_price_usd': 115.0,
          'published_sale_price_usd': 103.5,
          'stock': 50,
          'is_active': true,
          'discount_rules': {
            'volume_tiers': [
              {'min_units': 5, 'percent_discount': 10},
            ],
          },
        });

        final overrideSupplierPart = PartModel.fromJson({
          'id': 'prod-override',
          'owner_id': 'imp-override',
          'name': 'Cadena Reforzada',
          'price_usd': 80.0,
          'published_price_usd': 100.0,
          'stock': 50,
          'is_active': true,
        });

        final cart = CartService();
        cart.addOrIncrement(
          globalSupplierPart,
          precioUnitarioAliadoRef:
              globalSupplierPart.precioUnitarioParaAliado(quantity: 2),
          delta: 2,
        );
        cart.addOrIncrement(
          overrideSupplierPart,
          precioUnitarioAliadoRef:
              overrideSupplierPart.precioUnitarioParaAliado(quantity: 2),
          delta: 2,
        );

        final lineGlobal =
            cart.lines.firstWhere((l) => l.part.id == 'prod-global');
        final lineOverride =
            cart.lines.firstWhere((l) => l.part.id == 'prod-override');

        // Retailer sees and sends exact published REF unit prices.
        expect(lineGlobal.precioUnitarioAliadoRef, 115.0);
        expect(lineGlobal.checkoutPayload['expected_unit_ref_usd'], 115.0);
        expect(checkoutUnitPrice(lineGlobal, payUsd: false), 115.0);
        expect(checkoutUnitPrice(lineGlobal, payUsd: true), 103.5);

        expect(lineOverride.precioUnitarioAliadoRef, 100.0);
        expect(lineOverride.checkoutPayload['expected_unit_ref_usd'], 100.0);
        expect(checkoutUnitPrice(lineOverride, payUsd: false), 100.0);
        expect(checkoutUnitPrice(lineOverride, payUsd: true), 100.0);

        // Reaching volume tier (qty = 5) applies 10% over published price (115 * 0.9 = 103.5), not base (100 * 0.9 = 90).
        cart.setQuantity('prod-global', 5);
        final lineGlobalVol =
            cart.lines.firstWhere((l) => l.part.id == 'prod-global');
        expect(lineGlobalVol.precioUnitarioAliadoRef, 103.5);
        expect(lineGlobalVol.checkoutPayload['expected_unit_ref_usd'], 103.5);
        expect(lineGlobalVol.part.precio, 100.0);
      },
    );

    test(
      'MobileCheckoutTotals computes multi-supplier totals and BCV Bs conversion from published prices',
      () {
        final lineImp1 = CartLine(
          part: PartModel.fromJson({
            'id': 'p1',
            'owner_id': 'imp-1',
            'name': 'Repuesto A',
            'price_usd': 100.0,
            'published_price_usd': 115.0,
            'stock': 20,
            'is_active': true,
          }),
          quantity: 2,
          precioUnitarioAliadoRef: 115.0,
        );

        final lineImp2 = CartLine(
          part: PartModel.fromJson({
            'id': 'p2',
            'owner_id': 'imp-2',
            'name': 'Repuesto B',
            'price_usd': 80.0,
            'published_price_usd': 100.0,
            'stock': 20,
            'is_active': true,
          }),
          quantity: 2,
          precioUnitarioAliadoRef: 100.0,
        );

        final totals = MobileCheckoutTotals(
          lines: [lineImp1, lineImp2],
          payUsd: false,
          payUsdBySupplier: const {'imp-1': false, 'imp-2': true},
          credits: const {'imp-2': 30.0},
          carriers: const {},
          supplierCount: 2,
        );

        // Imp1: 2 * 115 = 230 REF (BOLIVARES)
        // Imp2: 2 * 100 = 200 USD - 30 credit = 170 USD (DIVISAS)
        expect(totals.products, 430.0);
        expect(totals.credit, 30.0);
        expect(totals.netProducts, 400.0);
        expect(totals.netRef, 230.0);
        expect(totals.netUsd, 170.0);

        // Single-supplier BOLIVARES checkout with BCV rate = 50 Bs/USD -> 230 * 50 = 11500 Bs
        final bcvTotals = MobileCheckoutTotals(
          lines: [lineImp1],
          payUsd: false,
          credits: const {},
          carriers: const {},
          pickupSuppliers: const {'imp-1'},
          supplierCount: 1,
          rate: 50.0,
        );
        expect(bcvTotals.netRef, 230.0);
        expect(bcvTotals.estimatedTotal, 230.0);
        expect(bcvTotals.estimatedBs, 11500.0);
      },
    );
  });
}
