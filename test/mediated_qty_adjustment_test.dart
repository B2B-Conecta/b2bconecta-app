import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_qty_adjustment_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_reservation_section.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_qty_adjustment_actions.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_aliado_solicitud_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/qty_adjustment_status.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _line({
  required String id,
  required String sku,
  required String name,
  required int cantidad,
  required double unitPrice,
  int? offered,
  String? adjStatus,
  String? note,
  Map<String, dynamic>? summary,
}) {
  return TransactionRequestModel(
    id: id,
    productId: 'prod-$id',
    aliadoId: 'aliado-1',
    ownerId: 'imp-1',
    ownerBusinessName: 'Repuestos Delta Caracas C.A.',
    ownerEstado: 'Distrito Capital',
    productName: name,
    productSku: sku,
    cantidad: cantidad,
    precioUnitarioProveedor: unitPrice,
    precioUnitarioAliado: unitPrice,
    precioTotal: unitPrice * cantidad,
    precioBaseAliadoTotal: unitPrice * cantidad,
    status: TransactionRequestStatus.pendiente,
    checkoutGroupId: 'cg-1',
    qtyAdjustmentStatus: adjStatus,
    qtyAdjustmentProposalId: adjStatus == null ? null : 'prop-1',
    qtyAdjustmentOffered: offered,
    qtyAdjustmentSolicitadaSnapshot: adjStatus == null ? null : cantidad,
    qtyAdjustmentNote: note,
    proposalCatalogSummary: summary,
  );
}

void main() {
  const quoteWithMinIssue = <String, dynamic>{
    'items': <dynamic>[],
    'subtotal': 182.4,
    'units': 11,
    'issues': <dynamic>[],
    'minimum_issues': [
      'Falta 1 unidad para el mínimo combinado de «Aceite Mobil 4T 20W50».',
    ],
  };

  testWidgets(
      'Admin ve comparación por SKU, motivo interno, impacto, mínimos y acciones (claro y oscuro)',
      (tester) async {
    final lines = [
      _line(
        id: 'l1',
        sku: 'MOB-4T-20W50-1L',
        name: 'Aceite Mobil 4T 20W50',
        cantidad: 6,
        unitPrice: 7.9,
        offered: 6,
        adjStatus: QtyAdjustmentStatus.enRevisionB2b,
        note: 'Solo 5 cajas de 4L en almacén',
        summary: quoteWithMinIssue,
      ),
      _line(
        id: 'l2',
        sku: 'MOB-4T-20W50-4L',
        name: 'Aceite Mobil 4T 20W50',
        cantidad: 6,
        unitPrice: 27.0,
        offered: 5,
        adjStatus: QtyAdjustmentStatus.enRevisionB2b,
        note: 'Solo 5 cajas de 4L en almacén',
        summary: quoteWithMinIssue,
      ),
    ];

    for (final dark in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        theme: dark ? buildAppDarkTheme() : buildAppTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminOrderQtyAdjustmentSection(
              lines: lines,
              onMutated: () {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('En revisión por B2B'), findsOneWidget);
      expect(find.textContaining('MOB-4T-20W50-4L'), findsOneWidget);
      expect(find.textContaining('Solo 5 cajas de 4L en almacén'), findsOneWidget);
      expect(find.textContaining('Falta 1 unidad para el mínimo combinado'),
          findsOneWidget);
      expect(find.text('Enviar ajuste al aliado'), findsOneWidget);
      expect(find.text('Pedir corrección al proveedor'), findsOneWidget);
    }
  });

  testWidgets('Admin en estado rechazado_aliado puede pedir corrección o continuar',
      (tester) async {
    final lines = [
      _line(
        id: 'l2',
        sku: 'MOB-4T-20W50-4L',
        name: 'Aceite Mobil 4T 20W50',
        cantidad: 6,
        unitPrice: 27.0,
        offered: 5,
        adjStatus: QtyAdjustmentStatus.rechazadoAliado,
        summary: quoteWithMinIssue,
      ),
    ];

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: AdminOrderQtyAdjustmentSection(
          lines: lines,
          onMutated: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Rechazado por el aliado'), findsOneWidget);
    expect(find.text('Pedir corrección al proveedor'), findsOneWidget);
    expect(find.text('Continuar con cantidades originales'), findsOneWidget);
  });

  testWidgets(
      'Aliado NO ve ajustes en revisión ni corrección; solo ve pendiente_aliado con Almacén [Estado]',
      (tester) async {
    for (final hiddenStatus in [
      QtyAdjustmentStatus.enRevisionB2b,
      QtyAdjustmentStatus.correccionProveedor,
      QtyAdjustmentStatus.rechazadoAliado,
    ]) {
      final line = _line(
        id: 'l2',
        sku: 'MOB-4T-20W50-4L',
        name: 'Aceite Mobil 4T 20W50',
        cantidad: 6,
        unitPrice: 27.0,
        offered: 5,
        adjStatus: hiddenStatus,
        summary: quoteWithMinIssue,
      );
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: AliadoQtyAdjustmentActions(
            request: line,
            proposedLines: [line],
            onChanged: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Aceptar ajuste'), findsNothing);
      expect(find.text('Rechazar ajuste'), findsNothing);
    }

    final visible = _line(
      id: 'l2',
      sku: 'MOB-4T-20W50-4L',
      name: 'Aceite Mobil 4T 20W50',
      cantidad: 6,
      unitPrice: 27.0,
      offered: 5,
      adjStatus: QtyAdjustmentStatus.pendienteAliado,
      summary: quoteWithMinIssue,
    );
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: AliadoQtyAdjustmentActions(
          request: visible,
          proposedLines: [visible],
          onChanged: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Almacén Distrito Capital'), findsOneWidget);
    expect(find.textContaining('Repuestos Delta'), findsNothing);
    expect(find.text('Aceptar ajuste'), findsOneWidget);
    expect(find.text('Rechazar ajuste'), findsOneWidget);
  });

  test('OrderListEntry oculta en_revision_b2b al Aliado y lo muestra a Importador y Admin',
      () {
    final lines = [
      _line(
        id: 'l2',
        sku: 'MOB-4T-20W50-4L',
        name: 'Aceite Mobil 4T 20W50',
        cantidad: 6,
        unitPrice: 27.0,
        offered: 5,
        adjStatus: QtyAdjustmentStatus.enRevisionB2b,
      ),
    ];

    expect(
      OrderListEntry(lines, viewerRole: AppHomeRole.importador).status,
      'En revisión por B2B',
    );
    expect(
      OrderListEntry(lines, viewerRole: AppHomeRole.administrador).status,
      'En revisión por B2B',
    );
    expect(
      OrderListEntry(lines, viewerRole: AppHomeRole.aliado).status,
      isNot('En revisión por B2B'),
    );
    expect(
      OrderListEntry(lines, viewerRole: AppHomeRole.aliado).needsAttention,
      isFalse,
    );
  });

  testWidgets(
      'Tras aceptar ajuste (#165FCE0C), los 3 paneles excluyen la partida retirada de conteos/totales y la conservan en historial',
      (tester) async {
    const usdSnap = {'checkout_pricing_version': 1};
    final active1 = TransactionRequestModel(
      id: 'a1',
      productId: 'p1',
      aliadoId: 'aliado-1',
      ownerId: 'imp-1',
      productName: 'Disco freno delantero 245 mm',
      productSku: 'EBC-MD2001',
      cantidad: 5,
      precioUnitarioProveedor: 47,
      precioUnitarioAliado: 47,
      precioTotal: 235.0,
      precioBaseAliadoTotal: 235.0,
      status: TransactionRequestStatus.pendiente,
      checkoutGroupId: '165fce0c-65db-41cf-91e3-3576bce766c4',
      metodoPagoMoneda: 'DIVISAS',
      discountRules: usdSnap,
    );
    final retired = TransactionRequestModel(
      id: 'r1',
      productId: 'p2',
      aliadoId: 'aliado-1',
      ownerId: 'imp-1',
      productName: 'Batería Yuasa 12N9-BS gel',
      productSku: 'YUASA-12N9-BS',
      cantidad: 5,
      precioUnitarioProveedor: 57,
      precioUnitarioAliado: 57,
      precioTotal: 285.0,
      precioBaseAliadoTotal: 285.0,
      status: TransactionRequestStatus.rechazado,
      originalCheckoutGroupId: '165fce0c-65db-41cf-91e3-3576bce766c4',
      qtyAdjustmentStatus: QtyAdjustmentStatus.aceptado,
      qtyAdjustmentOffered: 0,
      qtyAdjustmentSolicitadaSnapshot: 5,
      metodoPagoMoneda: 'DIVISAS',
      discountRules: usdSnap,
    );
    final active2 = TransactionRequestModel(
      id: 'a2',
      productId: 'p3',
      aliadoId: 'aliado-1',
      ownerId: 'imp-1',
      productName: 'Bobina CDI 2 pin',
      productSku: 'NGK-COP-2P',
      cantidad: 5,
      precioUnitarioProveedor: 5.096,
      precioUnitarioAliado: 5.096,
      precioTotal: 25.48,
      precioBaseAliadoTotal: 25.48,
      status: TransactionRequestStatus.pendiente,
      checkoutGroupId: '165fce0c-65db-41cf-91e3-3576bce766c4',
      metodoPagoMoneda: 'DIVISAS',
      discountRules: usdSnap,
    );
    final substitute = TransactionRequestModel(
      id: 's1',
      productId: 'p4',
      aliadoId: 'aliado-1',
      ownerId: 'imp-1',
      productName: 'Cadena DID 428 × 118 eslabones',
      productSku: 'DID-428-118',
      cantidad: 5,
      precioUnitarioProveedor: 29.5,
      precioUnitarioAliado: 29.5,
      precioTotal: 147.50,
      precioBaseAliadoTotal: 147.50,
      status: TransactionRequestStatus.pendiente,
      checkoutGroupId: '165fce0c-65db-41cf-91e3-3576bce766c4',
      metodoPagoMoneda: 'DIVISAS',
      discountRules: usdSnap,
    );

    final allLines = [active1, retired, active2, substitute];

    for (final role in [
      AppHomeRole.aliado,
      AppHomeRole.administrador,
      AppHomeRole.importador,
    ]) {
      final entry = OrderListEntry(allLines, viewerRole: role);
      expect(entry.products.length, 3);
      expect(entry.products.any((p) => p.sku == 'YUASA-12N9-BS'), isFalse);
      expect(entry.quantity, 15);
      expect(entry.amount, '407.98 USD');
      expect(entry.status, isNot('Seguimiento por revisar'));
    }

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: TransactionRequestProductosDesgloseSection(
            lines: allLines,
            compact: false,
            viewer: PedidoDesgloseViewer.aliado,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Cadena DID 428'), findsOneWidget);
    expect(find.byKey(const Key('retired-adjustment-history')), findsOneWidget);
    expect(find.textContaining('YUASA-12N9-BS'), findsOneWidget);
    expect(find.text('5 uds · Retirada'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: AdminOrderReservationSection(
            lines: [retired, active1, active2, substitute],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('admin-reservation-after-adjustment-banner')),
        findsOneWidget);
    expect(find.textContaining('Ajuste aceptado · Reserva pendiente'),
        findsOneWidget);
    expect(find.textContaining('3 partidas'), findsOneWidget);
    expect(find.text('Guardar y enviar propuesta'), findsOneWidget);
  });
}
