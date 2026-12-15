import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/cart/cart_product_actions.dart';
import 'package:motolink_pro_app/features/cart/cart_service.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/product_stock_rules.dart';
import 'package:motolink_pro_app/features/catalog/aliado_catalog_layout.dart';
import 'package:motolink_pro_app/features/catalog/aliado_product_card.dart';
import 'package:motolink_pro_app/features/catalog/product_detail_purchase_controls.dart';
import 'package:motolink_pro_app/features/catalog/product_stock_summary.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

void main() {
  test('publicación acepta stock menor a 5 y rechaza negativos', () {
    expect(ProductStockRules.isValidPublicationStock(0), isTrue);
    expect(ProductStockRules.isValidPublicationStock(1), isTrue);
    expect(ProductStockRules.isValidPublicationStock(4), isTrue);
    expect(ProductStockRules.isValidPublicationStock(5), isTrue);
    expect(ProductStockRules.isValidPublicationStock(-1), isFalse);
    expect(ProductStockRules.isValidPublicationStock(null), isFalse);
  });

  test('bajo stock es 1 a 4 unidades y stock 0 no se puede comprar', () {
    expect(ProductStockRules.isLowStock(1), isTrue);
    expect(ProductStockRules.isLowStock(4), isTrue);
    expect(ProductStockRules.isLowStock(5), isFalse);
    expect(ProductStockRules.isLowStock(0), isFalse);
    expect(ProductStockRules.isOutOfStock(0), isTrue);
    expect(
      ProductStockRules.canPurchase(
        isActive: true,
        stockForSale: 0,
        minOrderQty: 1,
      ),
      isFalse,
    );
    expect(
      ProductStockRules.canPurchase(
        isActive: true,
        stockForSale: 3,
        minOrderQty: 1,
      ),
      isTrue,
    );
    expect(
      ProductStockRules.canPurchase(
        isActive: true,
        stockForSale: 3,
        minOrderQty: 5,
      ),
      isTrue,
      reason:
          'El remanente bajo el MOQ del SKU puede sumarse al mínimo del proveedor',
    );
  });

  test('carrito no agrega un producto agotado', () {
    const buyer = ProfileModel(
      id: 'ally',
      role: 'aliado',
      accountAccessStatus: 'active',
    );
    const part = PartModel(
      id: 'agotado',
      nombre: 'Filtro',
      ownerId: 'supplier',
      precio: 8,
      stock: 0,
      minOrderQty: 1,
    );
    final cart = CartService();
    expect(
      CartProductActions.blockReason(part: part, profile: buyer, cart: cart),
      'Stock agotado.',
    );
    expect(
      CartProductActions.addMinimum(part: part, profile: buyer, cart: cart),
      0,
    );
    expect(cart.lines, isEmpty);
  });

  testWidgets('vitrina muestra bajo stock y stock agotado', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: const Scaffold(
        body: Column(
          children: [
            ProductStockSummary(
              part: PartModel(
                id: 'low',
                nombre: 'Pastilla',
                precio: 10,
                stock: 3,
                minOrderQty: 1,
              ),
            ),
            ProductStockSummary(
              part: PartModel(
                id: 'empty',
                nombre: 'Disco',
                precio: 10,
                stock: 0,
                minOrderQty: 1,
              ),
            ),
          ],
        ),
      ),
    ));
    expect(find.text('Bajo stock · 3'), findsOneWidget);
    expect(find.text('Stock agotado'), findsOneWidget);
  });

  testWidgets('la ficha de catálogo muestra bajo stock y bloquea stock 0',
      (tester) async {
    const buyer = ProfileModel(
      id: 'ally',
      role: 'aliado',
      accountAccessStatus: 'active',
    );
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SizedBox(
          width: 220,
          height: AliadoCatalogLayout.cardHeight(tileWidth: 220),
          child: const AliadoProductCard(
            part: PartModel(
              id: 'low',
              nombre: 'Pastilla',
              ownerId: 'supplier',
              precio: 10,
              stock: 3,
              minOrderQty: 1,
            ),
            profile: buyer,
            compact: true,
            onTap: _noop,
          ),
        ),
      ),
    ));
    expect(find.text('Bajo stock · 3'), findsOneWidget);
    expect(find.text('Agregar'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SizedBox(
          width: 220,
          height: AliadoCatalogLayout.cardHeight(tileWidth: 220),
          child: const AliadoProductCard(
            part: PartModel(
              id: 'empty',
              nombre: 'Disco',
              ownerId: 'supplier',
              precio: 10,
              stock: 0,
              minOrderQty: 1,
            ),
            profile: buyer,
            compact: true,
            onTap: _noop,
          ),
        ),
      ),
    ));
    expect(find.text('Stock agotado'), findsWidgets);
    final add = tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(add.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('el detalle no permite agregar un producto agotado',
      (tester) async {
    final cart = CartService();
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: ProductDetailPurchaseControls(
          part: const PartModel(
            id: 'empty',
            nombre: 'Disco',
            ownerId: 'supplier',
            precio: 10,
            stock: 0,
            minOrderQty: 1,
          ),
          profile: const ProfileModel(
            id: 'ally',
            role: 'aliado',
            accountAccessStatus: 'active',
          ),
          cart: cart,
          onOpenCart: _noop,
        ),
      ),
    ));
    expect(find.text('Stock agotado'), findsOneWidget);
    final action = tester.widget<FilledButton>(
      find.byKey(const Key('product-purchase-action')),
    );
    expect(action.onPressed, isNull);
    expect(cart.lines, isEmpty);
  });

  test('el carrito acepta stock menor a 5 cuando cubre el mínimo', () {
    final cart = CartService();
    cart.addOrIncrement(
      const PartModel(
        id: 'ok',
        nombre: 'Filtro',
        ownerId: 'supplier',
        precio: 8,
        stock: 4,
        minOrderQty: 1,
      ),
      precioUnitarioAliadoRef: 8,
    );
    expect(cart.lines, isNotEmpty);
    expect(cart.hasUnavailableStock, isFalse);
  });
}

void _noop() {}
