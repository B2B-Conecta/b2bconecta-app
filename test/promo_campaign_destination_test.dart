import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/cart/cart_service.dart';
import 'package:motolink_pro_app/features/catalog/aliado_promo_campaign_widgets.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/promo_campaign_model.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

PromoCampaignModel _campaign({
  String actionType = PromoCampaignModel.actionNone,
  String? importadorId,
  String? productId,
  String? externalUrl,
}) {
  final now = DateTime.utc(2026, 10, 1);
  return PromoCampaignModel(
    id: 'c1',
    internalTitle: 'Valla',
    campaignType: PromoCampaignModel.typeBanner,
    imageStoragePath: 'a.jpg',
    imagePublicUrl: 'https://example.com/a.jpg',
    importadorId: importadorId,
    productId: productId,
    actionType: actionType,
    startsAt: now,
    endsAt: now,
    priority: 1,
    isActive: true,
    externalUrl: externalUrl,
  );
}

void main() {
  test('offer code is optional, decoded for retailers and clearable by admins',
      () {
    const dates = {'starts_at': '2026-12-01', 'ends_at': '2026-12-31'};
    final linked =
        PromoCampaignModel.fromJson({...dates, 'offer_code': ' lanzamiento '});
    expect(
        linked.toInsertJson(createdBy: 'admin')['offer_code'], 'lanzamiento');
    expect(linked.toUpdateJson()['offer_code'], 'lanzamiento');
    expect(
        PromoCampaignModel.fromAliadoRpcJson({
          ...dates,
          'offer_code': 'lanzamiento',
        }).offerCode,
        'lanzamiento');
    expect(
        PromoCampaignModel.fromJson({...dates, 'offer_code': ''})
            .toUpdateJson(),
        containsPair('offer_code', null));
    expect(PromoCampaignModel.fromJson(dates).toUpdateJson(),
        isNot(contains('offer_code')));
  });
  test('una valla informativa sigue sin destino', () {
    final campaign = _campaign();
    expect(campaign.isTappable, isFalse);
    expect(campaign.opensStore, isFalse);
    expect(campaign.opensProduct, isFalse);
    expect(campaign.toUpdateJson()['product_id'], isNull);
  });

  test('filtrar proveedor no exige producto', () {
    final campaign = _campaign(
      actionType: PromoCampaignModel.actionFilterImporter,
      importadorId: 'imp-1',
    );
    expect(campaign.filtersImporter, isTrue);
    expect(campaign.opensStore, isFalse);
    expect(campaign.isTappable, isTrue);
    expect(campaign.destinationCtaLabel, 'Ver proveedor');
    expect(campaign.toUpdateJson()['product_id'], isNull);
  });

  test('el enlace externo se conserva', () {
    final campaign = _campaign(
      actionType: PromoCampaignModel.actionExternalUrl,
      externalUrl: 'https://example.com',
    );
    expect(campaign.opensExternalUrl, isTrue);
    expect(campaign.isTappable, isTrue);
  });

  test('la vitrina exige proveedor y no producto', () {
    expect(
      _campaign(actionType: PromoCampaignModel.actionOpenStore).opensStore,
      isFalse,
    );
    final campaign = _campaign(
      actionType: PromoCampaignModel.actionOpenStore,
      importadorId: 'imp-1',
      productId: 'prod-1',
    );
    expect(campaign.opensStore, isTrue);
    expect(campaign.opensProduct, isFalse);
    expect(campaign.destinationCtaLabel, 'Ver vitrina');
  });

  test('el producto exige proveedor y producto publicado', () {
    expect(
      _campaign(
        actionType: PromoCampaignModel.actionOpenProduct,
        importadorId: 'imp-1',
      ).opensProduct,
      isFalse,
    );
    final campaign = PromoCampaignModel.fromAliadoRpcJson({
      'id': 'c1',
      'display_title': 'Oferta',
      'campaign_type': 'banner',
      'image_public_url': 'https://example.com/a.jpg',
      'importador_id': 'imp-1',
      'product_id': 'prod-1',
      'action_type': 'open_product',
      'priority': 2,
    });
    expect(campaign.opensProduct, isTrue);
    expect(campaign.productId, 'prod-1');
    expect(campaign.destinationCtaLabel, 'Ver oferta y agregar');
    expect(campaign.toInsertJson(createdBy: 'admin')['product_id'], 'prod-1');
  });

  test('editar conserva el producto de la fila', () {
    final campaign = PromoCampaignModel.fromJson({
      'id': 'c1',
      'internal_title': 'Valla',
      'campaign_type': 'banner',
      'image_storage_path': 'a.jpg',
      'image_public_url': 'https://example.com/a.jpg',
      'importador_id': 'imp-1',
      'product_id': 'prod-9',
      'action_type': 'open_product',
      'starts_at': '2026-10-01T00:00:00Z',
      'ends_at': '2026-11-01T00:00:00Z',
      'priority': 0,
      'is_active': true,
    });
    expect(campaign.productId, 'prod-9');
    expect(campaign.toUpdateJson()['importador_id'], 'imp-1');
  });

  const first = PartModel(
    id: 'oil',
    nombre: 'Aceite',
    ownerId: 'imp-1',
    precio: 20,
    stock: 30,
    minOrderQty: 2,
  );
  const second = PartModel(
    id: 'filter',
    nombre: 'Filtro',
    ownerId: 'imp-1',
    precio: 10,
    stock: 30,
    minOrderQty: 3,
    activeCampaignDiscountPercent: 10,
  );
  const viewer =
      ProfileModel(id: 'buyer', role: 'aliado', accountAccessStatus: 'active');

  Future<void> openPromotion(
    WidgetTester tester,
    CartService cart,
    List<PartModel> parts, {
    double width = 390,
    Map<String, int> comboQuantities = const {},
  }) async {
    tester.view.physicalSize = Size(width, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final campaign = PromoCampaignModel(
      id: 'combo',
      internalTitle: 'Aceite y filtro',
      campaignType: PromoCampaignModel.typeBanner,
      imageStoragePath: '',
      imagePublicUrl: '',
      importadorId: 'imp-1',
      productIds: comboQuantities.isEmpty
          ? [first.id, second.id]
          : comboQuantities.keys.toList(),
      productDiscountPercents: {second.id: 10},
      productQuantities: comboQuantities,
      comboPriceUsd: comboQuantities.isEmpty ? null : 42,
      actionType: comboQuantities.isEmpty
          ? PromoCampaignModel.actionOpenProduct
          : PromoCampaignModel.actionOpenCombo,
      startsAt: now.subtract(const Duration(days: 1)),
      endsAt: now.add(const Duration(days: 1)),
      priority: 1,
      isActive: true,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () => showAliadoPromoProductsSheet(
              context: context,
              campaign: campaign,
              parts: parts,
              viewer: viewer,
              cart: cart,
            ),
            child: const Text('Abrir promoción'),
          );
        }),
      ),
    ));
    await tester.tap(find.text('Abrir promoción'));
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 1440.0]) {
    testWidgets('el combo agrega todas las referencias a $width',
        (tester) async {
      final cart = CartService();
      cart.addOrIncrement(first, delta: 4, precioUnitarioAliadoRef: 20);
      var updates = 0;
      cart.addListener(() => updates++);
      await openPromotion(tester, cart, [first, second], width: width);

      final add = find.text('Agregar combo a la bolsa');
      expect(add.hitTestable(), findsOneWidget);
      await tester.tap(add);
      await tester.tap(add, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(cart.lines.map((line) => line.quantity), [4, 3]);
      expect(cart.totalRef(), 107);
      expect(cart.promoAttributionPayloadForCheckout(), {'imp-1': 'combo'});
      expect(updates, 1);
      expect(find.text('Promoción añadida a tu bolsa.'), findsOneWidget);
      expect(find.text('Ver bolsa').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('una referencia ausente bloquea el combo completo',
      (tester) async {
    final cart = CartService();
    await openPromotion(tester, cart, [first]);
    final add = find.ancestor(
      of: find.text('Agregar combo a la bolsa'),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    );
    expect(tester.widget<FilledButton>(add).onPressed, isNull);
    expect(find.textContaining('ya no están disponibles'), findsOneWidget);
    expect(cart.lines, isEmpty);
    expect(cart.promoAttributionPayloadForCheckout(), isEmpty);
  });

  test('el lote con stock insuficiente no cambia ninguna línea', () {
    final cart = CartService();
    final result = cart.includePromoProducts(
      importerId: 'imp-1',
      campaignId: 'combo',
      parts: [first, second.copyWith(stock: 1)],
    );
    expect(result, isFalse);
    expect(cart.lines, isEmpty);
    expect(cart.promoAttributionPayloadForCheckout(), isEmpty);
  });

  testWidgets('dos combos multiplican las 33 unidades sin mezclar SKU sueltos',
      (tester) async {
    const quantities = {
      'oil': 2,
      'filter': 4,
      'ligas': 3,
      'antiespeiche': 5,
      'bandas': 6,
      'mineral': 5,
      'bujias': 6,
      'guayas': 2,
    };
    final parts = [
      for (final id in quantities.keys)
        first.copyWith(id: id, nombre: id, minOrderQty: 7),
    ];
    final cart = CartService();
    cart.addOrIncrement(parts.first, delta: 7, precioUnitarioAliadoRef: 20);
    await openPromotion(tester, cart, parts, comboQuantities: quantities);
    expect(find.text('Cada combo incluye 33 unidades.'), findsOneWidget);
    await tester.tap(find.byTooltip('Aumentar combos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar combo a la bolsa'));
    await tester.pumpAndSettle();

    final lines = cart.lines.where((line) => line.isCombo);
    expect(lines.fold<int>(0, (sum, line) => sum + line.quantity), 66);
    expect(lines.first.checkoutPayload, {
      'product_id': 'oil',
      'cantidad': 4,
      'combo_campaign_id': 'combo',
      'combo_price_cents': 4200,
    });
    expect(cart.lines.singleWhere((line) => !line.isCombo).quantity, 7);
    cart.setQuantity('oil', 2);
    expect(cart.lines.singleWhere((line) => !line.isCombo).quantity, 7);
    expect(cart.lines.firstWhere((line) => line.isCombo).quantity, 4);
    cart.removePromoCombo('combo');
    expect(cart.lines.single.quantity, 7);
  });
}
