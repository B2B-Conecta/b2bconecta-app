import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/cart/cart_combined_minimum.dart';
import 'package:motolink_pro_app/features/cart/cart_combined_minimum_dialog.dart';
import 'package:motolink_pro_app/features/cart/cart_draft_storage.dart';
import 'package:motolink_pro_app/features/cart/cart_product_actions.dart';
import 'package:motolink_pro_app/features/cart/cart_quantity_field.dart';
import 'package:motolink_pro_app/features/cart/cart_service.dart';
import 'package:motolink_pro_app/features/cart/product_line_order_qty.dart';
import 'package:motolink_pro_app/features/catalog/combined_minimum.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/variant_cart_picker_sheet.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

const _owner = 'c1000001-0000-4000-8000-000000000001';
const _aliado = ProfileModel(
  id: 'c2000001-0000-4000-8000-000000000001',
  role: 'aliado',
  accountAccessStatus: 'active',
  businessName: 'Taller Moto Ruices C.A.',
);

/// Familia de variantes real del seed (`parent_sku = mobil-4t-20w50`, sin `minimum_group_id`).
PartModel _mobilVariant({
  required String id,
  required String sku,
  required String attribute,
  required double price,
  required double salePrice,
  required int stock,
  required int minOrderQty,
}) {
  return PartModel(
    id: id,
    ownerId: _owner,
    nombre: 'Aceite Mobil 4T 20W50',
    precio: price,
    salePriceUsd: salePrice,
    stock: stock,
    sku: sku,
    parentSku: 'mobil-4t-20w50',
    variantAttributeName: 'Presentación',
    variantAttributeValue: attribute,
    minOrderQty: minOrderQty,
  );
}

class _MemoryDraft implements CartDraftStorage {
  String? value;

  @override
  Future<String?> read(String key) async => value;

  @override
  Future<void> write(String key, String next) async {
    value = next;
  }
}

void main() {
  late Map<String, PartModel> catalog;
  late _MemoryDraft storage;
  late CartService cart;

  PartModel oneL() => catalog['1l']!;
  PartModel fourL() => catalog['4l']!;

  void buildMobilCatalog({int stock1L = 280, int stock4L = 90}) {
    final v1 = _mobilVariant(
      id: '1l',
      sku: 'MOB-4T-20W50-1L',
      attribute: '1 Litro',
      price: 8.5,
      salePrice: 7.9,
      stock: stock1L,
      minOrderQty: 12,
    );
    final v4 = _mobilVariant(
      id: '4l',
      sku: 'MOB-4T-20W50-4L',
      attribute: '4 Litros',
      price: 29.5,
      salePrice: 27.0,
      stock: stock4L,
      minOrderQty: 5,
    );
    final family = [v1, v4];
    catalog = {
      '1l': v1.copyWith(variants: family),
      '4l': v4.copyWith(variants: family),
    };
  }

  Future<void> reload({bool stripVariants = true}) => cart.openAccount(
        accountKey: 'test-aliado',
        storage: storage,
        loadProduct: (id) async {
          final part = catalog[id];
          if (part == null) return null;
          // Simula `fetchCatalogProductById` al recargar: devuelve la fila sin `variants`.
          return stripVariants ? part.copyWith(variants: const []) : part;
        },
        retry: true,
      );

  int qtyOf(String id) =>
      CartProductActions.lineFor(catalog[id]!, cart)?.quantity ?? 0;

  setUp(() async {
    buildMobilCatalog();
    storage = _MemoryDraft();
    cart = CartService();
    await reload(stripVariants: false);
  });

  test(
      'Aceite Mobil 4T 20W50: 6 + 6 cumple mínimo 12, se conserva al editar y recargar, y subtotal USD es 209.40',
      () async {
    expect(
      CartProductActions.upsertQuantity(
        part: oneL(),
        profile: _aliado,
        cart: cart,
        quantity: 6,
        enforceLineMinOrder: false,
      ),
      6,
    );
    expect(
      CartProductActions.upsertQuantity(
        part: fourL(),
        profile: _aliado,
        cart: cart,
        quantity: 6,
        enforceLineMinOrder: false,
      ),
      6,
    );
    expect([qtyOf('1l'), qtyOf('4l')], [6, 6]);
    expect(ProductLineOrderQty.lineFloor(oneL()), 1);
    expect(ProductLineOrderQty.lineFloor(fourL()), 1);

    // Editar con setQuantity (ruta de la bolsa) no sube 6 a 12.
    cart.setQuantity('1l', 6);
    cart.setQuantity('4l', 6);
    expect([qtyOf('1l'), qtyOf('4l')], [6, 6]);

    // Recargar desde borrador (como F5 o al reabrir la bolsa) conserva 6 + 6.
    await reload(stripVariants: true);
    expect([qtyOf('1l'), qtyOf('4l')], [6, 6]);
    expect(cart.restoreMessage, isNull);

    final groups = CartCombinedMinimum.forLines(cart.lines).toList();
    expect(groups, hasLength(1));
    expect(groups.single.meets, isTrue);
    expect(
      groups.single.summaryLabel,
      'Mínimo combinado: 12 uds · 12 seleccionadas',
    );
    expect(CartCombinedMinimum.meetsLines(cart.lines), isTrue);

    final subtotalUsd = cart.lines.fold<double>(
      0,
      (sum, line) =>
          sum + (line.part.salePriceUsd ?? line.part.precio) * line.quantity,
    );
    expect(subtotalUsd, closeTo(209.40, 0.001));
  });

  test('Aceite Mobil 4T 20W50: 6 + 5 conserva cantidades y bloquea con faltante 1',
      () async {
    CartProductActions.upsertQuantity(
      part: oneL(),
      profile: _aliado,
      cart: cart,
      quantity: 6,
      enforceLineMinOrder: false,
    );
    CartProductActions.upsertQuantity(
      part: fourL(),
      profile: _aliado,
      cart: cart,
      quantity: 5,
      enforceLineMinOrder: false,
    );

    await reload(stripVariants: true);
    expect([qtyOf('1l'), qtyOf('4l')], [6, 5]);

    final groups = CartCombinedMinimum.forLines(cart.lines).toList();
    expect(groups, hasLength(1));
    expect(groups.single.units, 11);
    expect(groups.single.missing, 1);
    expect(
      CartCombinedMinimum.missingLabel(groups.single.missing),
      'Falta 1 unidad para el mínimo combinado',
    );
    expect(CartCombinedMinimum.meetsLines(cart.lines), isFalse);
  });

  test('producto sin variantes conserva su mínimo individual de 10', () {
    const single = PartModel(
      id: 'solo',
      ownerId: _owner,
      nombre: 'Bujía NGK sin familia',
      precio: 4,
      stock: 65,
      sku: 'NGK-SOLO',
      minOrderQty: 10,
    );
    final added = CartProductActions.addQuantity(
      part: single,
      profile: _aliado,
      cart: cart,
      quantity: 2,
    );
    expect(added, 10);
    expect(CartProductActions.lineFor(single, cart)?.quantity, 10);
    expect(CartCombinedMinimum.forLines(cart.lines), isEmpty);
  });

  test(
      'productos con el mismo nombre visible pero distinto parent_sku o proveedor no se mezclan',
      () {
    const otherFamily = PartModel(
      id: 'other-family',
      ownerId: _owner,
      nombre: 'Aceite Mobil 4T 20W50',
      precio: 9,
      stock: 40,
      sku: 'MOB-OTRO-1L',
      parentSku: 'mobil-4t-20w50-otro',
      minOrderQty: 10,
    );
    CartProductActions.upsertQuantity(
      part: oneL(),
      profile: _aliado,
      cart: cart,
      quantity: 6,
      enforceLineMinOrder: false,
    );
    CartProductActions.upsertQuantity(
      part: fourL(),
      profile: _aliado,
      cart: cart,
      quantity: 6,
      enforceLineMinOrder: false,
    );
    CartProductActions.upsertQuantity(
      part: otherFamily,
      profile: _aliado,
      cart: cart,
      quantity: 4,
      enforceLineMinOrder: false,
    );

    final groups = CartCombinedMinimum.forLines(cart.lines).toList();
    expect(groups, hasLength(2));
    expect(
      groups.firstWhere((g) => g.rule.id == 'family:mobil-4t-20w50').meets,
      isTrue,
    );
    expect(
      groups
          .firstWhere((g) => g.rule.id == 'family:mobil-4t-20w50-otro')
          .missing,
      6,
    );
    expect(CartCombinedMinimum.meetsLines(cart.lines), isFalse);
  });

  test('stock insuficiente en una variante: se identifica la variante al recargar',
      () async {
    CartProductActions.upsertQuantity(
      part: oneL(),
      profile: _aliado,
      cart: cart,
      quantity: 6,
      enforceLineMinOrder: false,
    );
    CartProductActions.upsertQuantity(
      part: fourL(),
      profile: _aliado,
      cart: cart,
      quantity: 6,
      enforceLineMinOrder: false,
    );

    buildMobilCatalog(stock4L: 4);
    await reload(stripVariants: true);

    expect(qtyOf('1l'), 6);
    expect(qtyOf('4l'), 4);
    expect(cart.restoreMessage, contains('4 Litros'));
    expect(cart.restoreMessage, contains('4 uds'));
  });

  testWidgets(
      'CartQuantityField en variante con 6 uds no ajusta a 12 ni muestra el aviso',
      (tester) async {
    var updated = 6;
    final key = GlobalKey<CartQuantityFieldState>();
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: CartQuantityField(
          key: key,
          quantity: 6,
          minimum: ProductLineOrderQty.lineFloor(oneL()),
          maximum: oneL().stockForSale,
          onChanged: (v) => updated = v,
        ),
      ),
    ));

    final committed = key.currentState!.commit();
    await tester.pump();

    expect(committed, 6);
    expect(updated, 6);
    expect(find.textContaining('Cantidad ajustada'), findsNothing);
  });

  testWidgets(
      'CartCombinedMinimumProgress muestra la indicación exacta para 6 + 6 y 6 + 5 (claro y oscuro)',
      (tester) async {
    const met = CartCombinedMinimum(
      ownerId: _owner,
      rule: CombinedMinimum(
        id: 'family:mobil-4t-20w50',
        name: 'Aceite Mobil 4T 20W50',
        units: 12,
      ),
      units: 12,
      isVariantFamily: true,
    );
    const missingOne = CartCombinedMinimum(
      ownerId: _owner,
      rule: CombinedMinimum(
        id: 'family:mobil-4t-20w50',
        name: 'Aceite Mobil 4T 20W50',
        units: 12,
      ),
      units: 11,
      isVariantFamily: true,
    );

    for (final dark in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        theme: dark ? buildAppDarkTheme() : buildAppTheme(),
        home: const Scaffold(
          body: Column(
            children: [
              CartCombinedMinimumProgress(group: met),
              CartCombinedMinimumProgress(group: missingOne),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        find.text('Mínimo combinado: 12 uds · 12 seleccionadas'),
        findsOneWidget,
      );
      expect(
        find.text('Falta 1 unidad para el mínimo combinado'),
        findsOneWidget,
      );
      expect(find.text('Ver referencias elegibles'), findsNothing);
    }
  });

  testWidgets(
      'selector (Web 900 px y Móvil 390 px): 6 + 5 bloquea con faltante y 6 + 6 confirma',
      (tester) async {
    for (final size in [const Size(900, 1800), const Size(390, 844)]) {
      buildMobilCatalog();
      cart.clear();
      await _openSheet(tester, oneL(), cart, size: size);

      await _setRowQuantity(tester, '1 Litro', 6);
      await _setRowQuantity(tester, '4 Litros', 5);

      expect(
        find.text('Falta 1 unidad para el mínimo combinado'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('variant-cart-confirm')));
      await tester.pumpAndSettle();
      expect(find.byType(VariantCartPickerSheet), findsOneWidget);
      expect(cart.lines, isEmpty);

      // Subir 4 Litros de 5 a 6 → 6 + 6 = 12 → confirma.
      await _setRowQuantity(tester, '4 Litros', 1);
      await tester.tap(find.byKey(const Key('variant-cart-confirm')));
      await tester.pumpAndSettle();
      expect(find.byType(VariantCartPickerSheet), findsNothing);
      expect([qtyOf('1l'), qtyOf('4l')], [6, 6]);
    }
  });
}

Future<void> _openSheet(
  WidgetTester tester,
  PartModel part,
  CartService cart, {
  Size size = const Size(900, 1800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => Scaffold(
                body: VariantCartPickerSheet(
                  part: part,
                  profile: _aliado,
                  cart: cart,
                ),
              ),
            )),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

Future<void> _setRowQuantity(WidgetTester tester, String row, int taps) async {
  final labelY = tester.getCenter(find.textContaining(row).first).dy;
  final count = find.byTooltip('Aumentar').evaluate().length;
  var closest = -1;
  var best = double.infinity;
  for (var i = 0; i < count; i++) {
    final dy = tester.getCenter(find.byTooltip('Aumentar').at(i)).dy;
    final distance = (dy - labelY).abs();
    if (distance < best) {
      best = distance;
      closest = i;
    }
  }
  expect(closest, isNonNegative, reason: 'No hay botón de aumentar para $row');
  for (var i = 0; i < taps; i++) {
    await tester.tap(find.byTooltip('Aumentar').at(closest));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}
