import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_qty_adjustment_section.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_qty_adjustment_actions.dart';
import 'package:motolink_pro_app/features/orders/importador/adjustment_catalog_matcher.dart';
import 'package:motolink_pro_app/features/orders/importador/adjustment_catalog_picker_panel.dart';
import 'package:motolink_pro_app/features/orders/shared/qty_adjustment_status.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

void main() {
  const target = AdjustmentCatalogCandidate(
    id: 'orig-disco',
    name: 'Disco freno delantero 245 mm',
    sku: 'EBC-MD2001',
    price: 47.0,
    stock: 0,
    category: 'Frenos',
    compatibility: 'Honda CB190R Yamaha FZ16',
    parentSku: 'DISCO-245',
  );

  const closeAlt = AdjustmentCatalogCandidate(
    id: 'alt-close',
    name: 'Disco freno delantero 245 mm Wave',
    sku: 'EBC-MD2001-W',
    price: 46.0,
    stock: 12,
    category: 'Frenos',
    compatibility: 'Honda CB190R',
    parentSku: 'DISCO-245',
    variantLabel: 'Diseño: Wave',
  );

  const exceedAlt = AdjustmentCatalogCandidate(
    id: 'alt-exceed',
    name: 'Disco freno flotante 245 mm Pro',
    sku: 'BRM-245-PRO',
    price: 50.0,
    stock: 8,
    category: 'Frenos',
    compatibility: 'Universal 245mm',
  );

  const noStockAlt = AdjustmentCatalogCandidate(
    id: 'alt-nostock',
    name: 'Disco freno 245 mm Eco',
    sku: 'ECO-245',
    price: 47.0,
    stock: 0,
    category: 'Frenos',
    compatibility: 'Honda CB190R',
  );

  test('#F1CAC382: 545.48 - 310.48 = 235.00 USD y orden por cercanía + filtro sin superar',
      () {
    // Original = 545.48, propuesto tras agotar Disco (5x47=235) = 310.48 -> faltan 235.00
    final gap = const ProjectedComparison(
      originalSubtotal: 545.48,
      currentProposedSubtotal: 310.48,
      candidateLineSubtotal: 0,
    );
    expect(gap.missingAmount, 235.00);
    expect(gap.difference, -235.00);

    // Con 5 uds de closeAlt (5 * 46 = 230): propuesto 540.48, faltan 5.00
    final pClose = ProjectedComparison(
      originalSubtotal: 545.48,
      currentProposedSubtotal: 310.48,
      candidateLineSubtotal: 5 * closeAlt.price,
    );
    expect(pClose.projectedSubtotal, 540.48);
    expect(pClose.missingAmount, 5.00);
    expect(pClose.exceedsOriginal, isFalse);

    // Con 5 uds de exceedAlt (5 * 50 = 250): propuesto 560.48, excede +15.00
    final pExceed = ProjectedComparison(
      originalSubtotal: 545.48,
      currentProposedSubtotal: 310.48,
      candidateLineSubtotal: 5 * exceedAlt.price,
    );
    expect(pExceed.projectedSubtotal, 560.48);
    expect(pExceed.excessAmount, 15.00);
    expect(pExceed.exceedsOriginal, isTrue);

    // Clasificación de compatibilidad: variante vs categoría
    expect(
      classifyCandidateCompatibility(closeAlt, target: target),
      CompatibilityTier.variantOrSpec,
    );
    expect(
      classifyCandidateCompatibility(exceedAlt, target: target),
      CompatibilityTier.categoryOnly,
    );
    expect(
      CompatibilityTier.categoryOnly.label,
      'Compatibilidad por verificar',
    );

    // Orden por más cercano al subtotal + sin superar el original
    final ranked = rankCatalogCandidates(
      const [exceedAlt, noStockAlt, closeAlt],
      originalSubtotal: 545.48,
      currentProposedSubtotal: 310.48,
      qtyFor: (c) => suggestedInitialQty(c, missingUnits: 5),
      target: target,
      sort: CatalogSortMode.closestToSubtotal,
      onlyWithinOriginal: false,
    );
    expect(ranked.first.id, 'alt-close');
    expect(ranked.last.id, 'alt-nostock');

    final withinOnly = rankCatalogCandidates(
      const [exceedAlt, noStockAlt, closeAlt],
      originalSubtotal: 545.48,
      currentProposedSubtotal: 310.48,
      qtyFor: (c) => suggestedInitialQty(c, missingUnits: 5),
      target: target,
      sort: CatalogSortMode.closestToSubtotal,
      onlyWithinOriginal: true,
    );
    expect(withinOnly.any((c) => c.id == 'alt-exceed'), isFalse);
    expect(withinOnly.any((c) => c.id == 'alt-close'), isTrue);
  });

  testWidgets(
      'Selector muestra contexto #F1CAC382, actualiza diferencia al editar cantidad, filtra sin superar y confirma',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    ConfirmedCatalogSelection? confirmed;

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SizedBox(
          width: 600,
          height: 960,
          child: AdjustmentCatalogPickerPanel(
            ownerId: 'imp-1',
            currency: 'USD',
            excludedIds: const {'orig-disco'},
            originalSubtotal: 545.48,
            currentProposedSubtotal: 310.48,
            targetProductId: target.id,
            targetName: target.name,
            targetSku: target.sku,
            missingUnits: 5,
            missingValue: 235.00,
            targetLoader: (_) async => target,
            candidatesLoader: (_) async => const [exceedAlt, noStockAlt, closeAlt],
            onClose: () {},
            onConfirm: (sel) => confirmed = sel,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Contexto visible
    expect(find.textContaining('Faltan 5 uds · Valor original faltante: 235.00 USD'),
        findsOneWidget);
    // Variante y compatibilidad por verificar visibles
    expect(find.text('Diseño: Wave'), findsOneWidget);
    expect(find.text('Variante / misma familia'), findsOneWidget);
    expect(find.text('Compatibilidad por verificar'), findsOneWidget);
    // Diferencias iniciales (5 uds sugeridas para closeAlt -> Faltan 5.00 USD; exceedAlt -> Excede +15.00 USD)
    expect(find.text('Faltan 5.00 USD'), findsOneWidget);
    expect(find.text('Excede +15.00 USD'), findsOneWidget);
    // Sin stock deshabilitado
    final noStockBtn = tester.widget<FilledButton>(
      find.byKey(const Key('picker-confirm-alt-nostock')),
    );
    expect(noStockBtn.onPressed, isNull);

    // Subir cantidad de alt-close de 5 -> 6 (6*46=276 -> 310.48+276=586.48 -> Excede +41.00 USD)
    await tester.tap(find.byKey(const Key('picker-plus-alt-close')));
    await tester.pumpAndSettle();
    expect(find.text('Excede +41.00 USD'), findsOneWidget);

    // Volver a 5 y activar filtro "Sin superar el original"
    await tester.tap(find.byKey(const Key('picker-minus-alt-close')));
    await tester.pumpAndSettle();
    expect(find.text('Faltan 5.00 USD'), findsOneWidget);

    await tester.tap(find.byKey(const Key('picker-within-original-filter')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-candidate-alt-exceed')), findsNothing);
    expect(find.byKey(const Key('picker-candidate-alt-close')), findsOneWidget);

    // Confirmar selección
    await tester.tap(find.byKey(const Key('picker-confirm-alt-close')));
    await tester.pumpAndSettle();
    expect(confirmed, isNotNull);
    expect(confirmed!.candidate.id, 'alt-close');
    expect(confirmed!.quantity, 5);
  });

  testWidgets(
      'Admin y Aliado destacan el incremento cuando el ajuste supera el subtotal original',
      (tester) async {
    const quoteHigher = <String, dynamic>{
      'items': [
        {
          'id': 'alt-exceed',
          'name': 'Disco freno flotante 245 mm Pro',
          'sku': 'BRM-245-PRO',
          'qty': 5,
          'unit': 50.0,
          'kind': 'substitute',
          'replaces': 'l1',
        },
      ],
      'subtotal': 560.48,
      'units': 15,
      'issues': <dynamic>[],
      'minimum_issues': <dynamic>[],
    };
    const usdSnap = {'checkout_pricing_version': 1};
    final line = TransactionRequestModel(
      id: 'l1',
      productId: 'orig-disco',
      aliadoId: 'aliado-1',
      ownerId: 'imp-1',
      ownerEstado: 'Distrito Capital',
      productName: 'Disco freno delantero 245 mm',
      productSku: 'EBC-MD2001',
      cantidad: 5,
      precioUnitarioProveedor: 47,
      precioUnitarioAliado: 47,
      precioTotal: 545.48,
      precioBaseAliadoTotal: 545.48,
      status: TransactionRequestStatus.pendiente,
      metodoPagoMoneda: 'DIVISAS',
      discountRules: usdSnap,
      qtyAdjustmentStatus: QtyAdjustmentStatus.enRevisionB2b,
      qtyAdjustmentProposalId: 'p-inc',
      qtyAdjustmentOffered: 0,
      qtyAdjustmentSolicitadaSnapshot: 5,
      proposalCatalogSummary: quoteHigher,
    );

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: AdminOrderQtyAdjustmentSection(
            lines: [line],
            onMutated: () {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('admin-qty-adj-increase-p-inc')), findsOneWidget);
    expect(find.textContaining('supera el subtotal original en +15.00 USD'),
        findsOneWidget);

    final allyLine = TransactionRequestModel(
      id: 'l1',
      productId: 'orig-disco',
      aliadoId: 'aliado-1',
      ownerId: 'imp-1',
      ownerEstado: 'Distrito Capital',
      productName: 'Disco freno delantero 245 mm',
      productSku: 'EBC-MD2001',
      cantidad: 5,
      precioUnitarioProveedor: 47,
      precioUnitarioAliado: 47,
      precioTotal: 545.48,
      precioBaseAliadoTotal: 545.48,
      status: TransactionRequestStatus.pendiente,
      metodoPagoMoneda: 'DIVISAS',
      discountRules: usdSnap,
      qtyAdjustmentStatus: QtyAdjustmentStatus.pendienteAliado,
      qtyAdjustmentProposalId: 'p-inc',
      qtyAdjustmentOffered: 0,
      qtyAdjustmentSolicitadaSnapshot: 5,
      proposalCatalogSummary: quoteHigher,
    );

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: AliadoQtyAdjustmentActions(
            request: allyLine,
            proposedLines: [allyLine],
            onChanged: () {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ally-reviewed-increase-banner')), findsOneWidget);
    expect(find.textContaining('supera el subtotal original en +15.00 USD'),
        findsOneWidget);
  });
}
