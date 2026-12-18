import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_qty_adjustment_bar.dart';
import 'package:motolink_pro_app/features/orders/shared/order_reservation_proposal.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

TransactionRequestModel _line({
  required String id,
  String status = TransactionRequestStatus.pendiente,
  int cantidad = 5,
  String? checkoutGroupId = 'de3c7217-29d6-4742-a154-df4e00e549bc',
  String? qtyAdjustmentStatus,
  int? qtyAdjustmentOffered,
  int? qtyAdjustmentSolicitadaSnapshot,
  String? qtyAdjustmentNote,
  Map<String, dynamic>? proposalCatalogSummary,
  String? reservaPropuestaEstado,
  DateTime? reservaVenceAt,
  String? proveedorFacturaStoragePath,
  String? comprobantePagoStoragePath,
  double creditoAplicadoMonto = 0,
}) {
  return TransactionRequestModel.fromJson({
    'id': id,
    'aliado_id': 'aliado-1',
    'importador_id': 'imp-1',
    'product_id': 'prod-$id',
    'product': {'name': 'Repuesto $id', 'sku': 'SKU-$id'},
    'aliado': {'business_name': 'Taller Moto Centro'},
    'cantidad': cantidad,
    'precio_total_usd': cantidad * 10.0,
    'precio_base_aliado_total': cantidad * 11.0,
    'status': status,
    'created_at': DateTime.utc(2026, 12, 18, 12).toIso8601String(),
    'checkout_group_id': checkoutGroupId,
    'original_checkout_group_id': 'de3c7217-29d6-4742-a154-df4e00e549bc',
    if (qtyAdjustmentStatus != null)
      'qty_adjustment_status': qtyAdjustmentStatus,
    if (qtyAdjustmentOffered != null)
      'qty_adjustment_offered': qtyAdjustmentOffered,
    if (qtyAdjustmentSolicitadaSnapshot != null)
      'qty_adjustment_solicitada_snapshot': qtyAdjustmentSolicitadaSnapshot,
    if (qtyAdjustmentNote != null) 'qty_adjustment_note': qtyAdjustmentNote,
    if (proposalCatalogSummary != null)
      'proposal_catalog_summary': proposalCatalogSummary,
    if (reservaPropuestaEstado != null)
      'reserva_propuesta_estado': reservaPropuestaEstado,
    if (reservaVenceAt != null)
      'reserva_vence_at': reservaVenceAt.toUtc().toIso8601String(),
    if (proveedorFacturaStoragePath != null)
      'proveedor_factura_storage_path': proveedorFacturaStoragePath,
    if (comprobantePagoStoragePath != null)
      'comprobante_pago_storage_path': comprobantePagoStoragePath,
    if (creditoAplicadoMonto > 0) 'credito_aplicado_monto': creditoAplicadoMonto,
  });
}

Widget _app({
  required Widget child,
  required Size size,
  bool dark = false,
}) {
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      theme: dark ? buildAppDarkTheme() : buildAppTheme(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  final futureExpiry = DateTime.now().toUtc().add(const Duration(days: 4));

  group('Importador · Acceso independiente de ajuste en Productos (Web y Móvil)',
      () {
    testWidgets(
        'Web: permite nueva solicitud tras ajuste aceptado y advierte sobre reserva aceptada',
        (tester) async {
      var tapped = false;
      final lines = [
        _line(
          id: 'retired-1',
          checkoutGroupId: null,
          status: TransactionRequestStatus.rechazado,
          qtyAdjustmentStatus: 'aceptado',
          qtyAdjustmentOffered: 0,
        ),
        _line(
          id: 'active-1',
          cantidad: 8,
          qtyAdjustmentStatus: 'aceptado',
          reservaPropuestaEstado: OrderReservationProposalStatus.aceptada,
          reservaVenceAt: futureExpiry,
        ),
      ];

      await tester.pumpWidget(
        _app(
          size: const Size(1280, 800),
          child: ImporterOrderQtyAdjustmentBar(
            lines: lines,
            onRequestAdjustment: () => tapped = true,
          ),
        ),
      );

      expect(find.text('Solicitar ajuste a B2B'), findsOneWidget);
      expect(find.text('Ajustar esta compra'), findsNothing);
      expect(
        find.textContaining('Ya existe una reserva aceptada'),
        findsOneWidget,
      );

      await tester.tap(find.text('Solicitar ajuste a B2B'));
      expect(tapped, isTrue);
      // Confirm active lines passed to form start from current active quantity (8),
      // excluding the retired line.
      expect(activeOrderLines(lines).single.cantidad, 8);
    });

    testWidgets(
        'Web: con propuesta pendiente en revisión B2B muestra estado y abre modal «Ver propuesta»',
        (tester) async {
      final lines = [
        _line(
          id: 'p1',
          cantidad: 10,
          qtyAdjustmentStatus: 'en_revision_b2b',
          qtyAdjustmentOffered: 6,
          qtyAdjustmentSolicitadaSnapshot: 10,
          qtyAdjustmentNote: 'Solo 6 disponibles en almacén.',
          proposalCatalogSummary: {
            'subtotal': 60.0,
            'items': [
              {
                'name': 'Kit Cadena DID 428',
                'sku': 'DID-428',
                'previous_qty': 10,
                'qty': 6,
              },
              {
                'name': 'Bujía NGK Alterna',
                'sku': 'NGK-ALT',
                'qty': 4,
                'is_addition': true,
              },
            ],
          },
        ),
      ];

      await tester.pumpWidget(
        _app(
          size: const Size(1280, 800),
          child: ImporterOrderQtyAdjustmentBar(
            lines: lines,
            onRequestAdjustment: () {},
          ),
        ),
      );

      expect(find.text('Propuesta en revisión por B2B Conecta'), findsOneWidget);
      expect(find.text('Ver propuesta'), findsOneWidget);
      expect(find.text('Solicitar ajuste a B2B'), findsNothing);

      await tester.tap(find.text('Ver propuesta'));
      await tester.pumpAndSettle();

      expect(find.text('Propuesta de ajuste enviada a B2B'), findsOneWidget);
      expect(find.text('Kit Cadena DID 428'), findsOneWidget);
      expect(find.text('10 → 6 uds'), findsOneWidget);
      expect(find.text('Bujía NGK Alterna'), findsOneWidget);
      expect(find.text('Sustituto'), findsOneWidget);
      expect(find.text('Solo 6 disponibles en almacén.'), findsOneWidget);

      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('Propuesta de ajuste enviada a B2B'), findsNothing);
    });

    testWidgets(
        'Móvil (tema oscuro): con propuesta enviada al aliado muestra estado y abre sheet «Ver propuesta»',
        (tester) async {
      final lines = [
        _line(
          id: 'p2',
          cantidad: 5,
          qtyAdjustmentStatus: 'pendiente_aliado',
          qtyAdjustmentOffered: 3,
          qtyAdjustmentSolicitadaSnapshot: 5,
          qtyAdjustmentNote: 'Ajuste enviado para aprobación.',
        ),
      ];

      await tester.pumpWidget(
        _app(
          size: const Size(390, 844),
          dark: true,
          child: ImporterOrderQtyAdjustmentBar(
            lines: lines,
            onRequestAdjustment: () {},
          ),
        ),
      );

      expect(
        find.text('Propuesta enviada al aliado por B2B Conecta'),
        findsOneWidget,
      );
      expect(find.text('Ver propuesta'), findsOneWidget);

      await tester.tap(find.text('Ver propuesta'));
      await tester.pumpAndSettle();

      expect(find.text('Propuesta de ajuste enviada a B2B'), findsOneWidget);
      expect(find.text('5 → 3 uds'), findsOneWidget);
      expect(find.text('Ajuste enviado para aprobación.'), findsOneWidget);
    });

    testWidgets(
        'Bloqueos operativos: factura adjunta y etapa avanzada muestran motivo junto a la acción deshabilitada',
        (tester) async {
      final withInvoice = [
        _line(
          id: 'inv-1',
          proveedorFacturaStoragePath: 'inv-1/factura.pdf',
        ),
      ];
      await tester.pumpWidget(
        _app(
          size: const Size(1280, 800),
          child: ImporterOrderQtyAdjustmentBar(
            lines: withInvoice,
            onRequestAdjustment: () {},
          ),
        ),
      );
      expect(
        find.text(
          'Este pedido ya tiene factura adjunta. No se puede solicitar otro ajuste de cantidades.',
        ),
        findsOneWidget,
      );
      final btn = tester.widget<OutlinedButton>(
        find.byWidgetPredicate((w) => w is OutlinedButton),
      );
      expect(btn.onPressed, isNull);

      final inPrep = [
        _line(
          id: 'prep-1',
          status: TransactionRequestStatus.enPreparacion,
        ),
      ];
      await tester.pumpWidget(
        _app(
          size: const Size(390, 844),
          child: ImporterOrderQtyAdjustmentBar(
            lines: inPrep,
            onRequestAdjustment: () {},
          ),
        ),
      );
      expect(
        find.text(
          'Solo se pueden solicitar ajustes mientras el pedido esté pendiente por confirmar.',
        ),
        findsOneWidget,
      );
    });

    test('estado tras ajuste aceptado sin reserva permite nueva solicitud', () {
      final lines = [
        _line(
          id: 'ret-a',
          checkoutGroupId: null,
          status: TransactionRequestStatus.rechazado,
          qtyAdjustmentStatus: 'aceptado',
          qtyAdjustmentOffered: 0,
        ),
        _line(
          id: 'act-a',
          cantidad: 4,
          qtyAdjustmentStatus: 'aceptado',
        ),
      ];
      final state = ImporterQtyAdjustmentState.of(lines);
      expect(state.canRequest, isTrue);
      expect(state.blockReason, isNull);
      expect(
        state.advisoryNote,
        contains('partiendo de las cantidades vigentes'),
      );
    });
  });
}
