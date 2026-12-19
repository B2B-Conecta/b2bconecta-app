import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/cart/cart_service.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/product_detail_purchase_controls.dart';
import 'package:motolink_pro_app/features/catalog/product_stock_summary.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

const buyer =
    ProfileModel(id: 'ally', role: 'aliado', accountAccessStatus: 'active');
const part = PartModel(
    id: 'product',
    nombre: 'Disco',
    ownerId: 'supplier',
    precio: 52,
    salePriceUsd: 48,
    stock: 30,
    stockReserved: 5,
    minOrderQty: 5);

Future<void> pumpControls(WidgetTester tester, CartService cart,
    {PartModel product = part,
    ProfileModel profile = buyer,
    VoidCallback? onOpen,
    double scale = 1,
    bool dark = false,
    bool compact = false}) async {
  await tester.pumpWidget(MaterialApp(
      theme: dark ? buildAppDarkTheme() : buildAppTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Scaffold(
          body: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: ProductDetailPurchaseControls(
                      part: product,
                      profile: profile,
                      cart: cart,
                      compact: compact,
                      onOpenCart: onOpen ?? () {},
                      onAsk: () {}))))));
  await tester.pump();
}

void main() {
  for (final compact in [true, false]) {
    testWidgets(
        'quantity fades in, opens cart without adding twice, and resets: $compact',
        (tester) async {
      final cart = CartService();
      var opened = 0;
      await pumpControls(tester, cart,
          compact: compact, onOpen: () => opened++);
      expect(find.byType(TextField), findsNothing);
      final icon = find.descendant(
          of: find.byKey(const Key('product-purchase-action')),
          matching: find.byType(LucideIcon));
      expect(tester.widget<LucideIcon>(icon).glyph, LucideGlyph.handbag);
      await tester.tap(find.byKey(const Key('product-purchase-action')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.byType(TextField), findsOneWidget);
      final fade = find
          .ancestor(
              of: find.byType(TextField), matching: find.byType(FadeTransition))
          .first;
      expect(tester.widget<FadeTransition>(fade).opacity.value,
          inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(tester.element(find.byType(TextField)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('product-purchase-action')));
      expect(opened, 1);
      expect(cart.itemCount, 5);
      cart.removeProduct(part.id);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text(compact ? 'Agregar' : 'Agregar al carrito'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('switching SKU keeps separate quantities and supplier minimums',
      (tester) async {
    final cart = CartService();
    final first = part.copyWith(id: 'variant-two', minOrderQty: 2);
    final second = part.copyWith(id: 'variant-one', minOrderQty: 1);
    await pumpControls(tester, cart, product: first, compact: true);
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pumpAndSettle();
    expect(cart.itemCount, 2);
    ScaffoldMessenger.of(
            tester.element(find.byKey(const Key('product-purchase-action'))))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '9');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(cart.itemCount, 9);
    await pumpControls(tester, cart, product: second, compact: true);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester
        .ensureVisible(find.byKey(const Key('product-purchase-action')));
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pumpAndSettle();
    expect(
        cart.lines.singleWhere((line) => line.part.id == first.id).quantity, 9);
    expect(cart.lines.singleWhere((line) => line.part.id == second.id).quantity,
        1);
    await pumpControls(tester, cart, product: first, compact: true);
    await tester.pumpAndSettle();
    expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text, '9');
    expect(cart.itemCount, 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'compact reveals quantity and changes to Ver carrito after adding',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cart = CartService();
    await pumpControls(tester, cart, compact: true);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Agregar'), findsOneWidget);
    final slot = find.byKey(const Key('compact-purchase-slot'));
    final height = tester.getSize(slot).height;
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pumpAndSettle();
    expect(cart.itemCount, 5);
    expect(find.text('En tu carrito: 5 unidades'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const Key('product-purchase-action')),
            matching: find.text('Ver carrito')),
        findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.getSize(slot).height, closeTo(height, .1));
    ScaffoldMessenger.of(tester.element(slot)).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Aumentar cantidad'));
    await tester.tap(find.byTooltip('Aumentar cantidad'), warnIfMissed: false);
    await tester.pump();
    expect(cart.itemCount, 6);
    await tester.enterText(find.byType(TextField), '12');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(cart.itemCount, 12);
    expect(tester.takeException(), isNull);
  });

  testWidgets('add the minimum, then edit the cart in place and open it',
      (tester) async {
    final cart = CartService();
    var opened = false;
    await pumpControls(tester, cart, onOpen: () => opened = true);
    expect(find.text('Añadirás 5 unidades'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pumpAndSettle();
    expect(cart.itemCount, 5);
    ScaffoldMessenger.of(tester.element(find.byType(TextField)))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '12');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(cart.itemCount, 12);
    expect(find.text('En tu carrito: 12 unidades'), findsOneWidget);
    await tester.tap(find.byTooltip('Aumentar cantidad'));
    await tester.pump();
    expect(cart.itemCount, 13);
    cart.setQuantity(part.id, 20);
    await tester.pump();
    expect(find.text('En tu carrito: 20 unidades'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '18');
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    expect(opened, isTrue);
    expect(cart.itemCount, 18);
    expect(tester.takeException(), isNull);
  });

  testWidgets('out of range entry explains minimum and available stock',
      (tester) async {
    final cart = CartService();
    await pumpControls(tester, cart);
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.textContaining('Mínimo 5 unidades.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '999');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Disponibles 25 unidades.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pump();
    expect(cart.itemCount, 25);
    expect(tester.takeException(), isNull);
  });

  testWidgets('adding while typing commits the visible quantity',
      (tester) async {
    final cart = CartService();
    await pumpControls(tester, cart);
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '17');
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pump();
    expect(cart.itemCount, 17);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stepping while typing starts from the visible quantity',
      (tester) async {
    final cart = CartService();
    await pumpControls(tester, cart);
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '17');
    await tester.tap(find.byTooltip('Aumentar cantidad'));
    await tester.pump();
    expect(find.text('En tu carrito: 18 unidades'), findsOneWidget);
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pump();
    expect(cart.itemCount, 18);
    expect(tester.takeException(), isNull);
  });

  for (final product in [
    part.copyWith(stock: 0),
    part.copyWith(isActive: false)
  ]) {
    testWidgets(
        'unavailable product cannot add or edit: ${product.stock}, ${product.isActive}',
        (tester) async {
      final cart = CartService();
      await pumpControls(tester, cart, product: product);
      expect(find.byType(TextField), findsNothing);
      expect(
          tester
              .widget<FilledButton>(
                  find.byKey(const Key('product-purchase-action')))
              .onPressed,
          isNull);
      expect(cart.isEmpty, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('detail adds the last units below the SKU minimum',
      (tester) async {
    final cart = CartService();
    await pumpControls(tester, cart, product: part.copyWith(stock: 8));
    await tester.tap(find.byKey(const Key('product-purchase-action')));
    await tester.pumpAndSettle();
    expect(cart.lines.single.quantity, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'restoring cart blocks addition and a suspended account cannot edit an existing line',
      (tester) async {
    final cart = CartService()..restoring = true;
    await pumpControls(tester, cart);
    expect(find.text('Recuperando…'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    cart.restoring = false;
    cart.addOrIncrement(part, delta: 8, precioUnitarioAliadoRef: 52);
    await pumpControls(tester, cart,
        profile: const ProfileModel(
            id: 'ally',
            role: 'aliado',
            accountAccessStatus: 'active',
            pedidosSuspendidosMorosidad: true));
    expect(find.text('En tu carrito: 8 unidades'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(
        tester
            .widget<FilledButton>(
                find.byKey(const Key('product-purchase-action')))
            .onPressed,
        isNotNull);
    expect(find.text('Ver carrito'), findsOneWidget);
    expect(cart.itemCount, 8);
  });

  for (final scenario in [
    (size: const Size(390, 844), scale: 1.0, dark: false),
    (size: const Size(320, 640), scale: 1.6, dark: true),
    (size: const Size(568, 320), scale: 1.0, dark: false),
    (size: const Size(1440, 900), scale: 1.0, dark: false),
  ]) {
    testWidgets('purchase controls fit $scenario', (tester) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      AppColors.brightness = scenario.dark ? Brightness.dark : Brightness.light;
      addTearDown(() => AppColors.brightness = Brightness.light);
      await pumpControls(tester, CartService(),
          scale: scenario.scale, dark: scenario.dark);
      expect(find.text('Agregar al carrito'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('compact added controls fit $scenario', (tester) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final cart = CartService();
      await pumpControls(tester, cart,
          compact: true, scale: scenario.scale, dark: scenario.dark);
      await tester.tap(find.byKey(const Key('product-purchase-action')));
      await tester.pumpAndSettle();
      expect(cart.itemCount, 5);
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'short stock and minimum use the same amber and dark stock is readable',
      (tester) async {
    AppColors.brightness = Brightness.dark;
    addTearDown(() => AppColors.brightness = Brightness.light);
    await tester.pumpWidget(MaterialApp(
        theme: buildAppDarkTheme(),
        home: Scaffold(
            body: Column(children: [
          const ProductStockSummary(part: part),
          ProductStockSummary(part: part.copyWith(stock: 8)),
        ]))));
    final enough = tester.widget<Text>(find.text('25 en stock')).style!.color!;
    final background = AppColors.card;
    final contrast = (enough.computeLuminance() + .05) /
        (background.computeLuminance() + .05);
    expect(contrast, greaterThanOrEqualTo(4.5));
    expect(find.text('Bajo stock · 3'), findsOneWidget);
    expect(find.text('Mín. 5 uds'), findsNWidgets(2));
  });
}
