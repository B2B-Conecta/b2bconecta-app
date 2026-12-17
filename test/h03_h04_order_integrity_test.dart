import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_checkout_group_expanded_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_factura_b2b_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_milestones_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_ops_pipeline.dart';
import 'package:motolink_pro_app/features/orders/admin/orders_data_table.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_confirmar_recepcion_section.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_panel_utils.dart';
import 'package:motolink_pro_app/features/orders/shared/aliado_order_grouping.dart';
import 'package:motolink_pro_app/features/orders/shared/courier_timeline_widget.dart';
import 'package:motolink_pro_app/features/orders/shared/order_delivery_stepper.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_workspace.dart';
import 'package:motolink_pro_app/features/orders/shared/pedidos_scope_bar.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _line({
  required String id,
  required String status,
  String? checkoutGroupId = '50cf4f12-9b8a-4f00-bf76-8a24a11822d4',
  String? originalCheckoutGroupId,
  String ownerId = 'c1000001-0000-0000-0000-000000000001',
  String aliadoId = 'c2000001-0000-0000-0000-000000000001',
  String productName = 'Repuesto Moto',
  double precioTotal = 100.0,
  String? pagoEstadoRevision = 'aprobado',
  String? pagoAprobadoAt,
  String? facturaB2bStoragePath = 'orders/b2b-factura.pdf',
  String? facturaB2bFileName = 'factura-b2b.pdf',
  String? facturaB2bLiberadaAt = '2026-12-15T22:46:24Z',
  String? proveedorPagoConfirmadoAt = '2026-12-15T22:52:43Z',
  String? proveedorPagoRevisionEstado = 'recibido',
  String? transporteAsignacionAt,
  String? atEnPreparacion,
  String? atPedidoListo,
  String? atEnTransito,
  String? atEntregado,
  String? comprobantePagoStoragePath = 'orders/comprobante.png',
  String? pagoMetodo = 'pago_movil',
}) {
  return TransactionRequestModel.fromJson({
    'id': id,
    'product_id': 'prod-$id',
    'aliado_id': aliadoId,
    'importador_id': ownerId,
    'product_name': productName,
    'importador_business_name': 'Importador $ownerId',
    'aliado_business_name': 'Taller Aliado',
    'cantidad': 1,
    'precio_unitario': precioTotal,
    'precio_total': precioTotal,
    'status': status,
    'checkout_group_id': checkoutGroupId,
    'original_checkout_group_id': originalCheckoutGroupId,
    'pago_estado_revision': pagoEstadoRevision,
    'pago_aprobado_at': pagoAprobadoAt,
    'factura_b2b_storage_path': facturaB2bStoragePath,
    'factura_b2b_file_name': facturaB2bFileName,
    'factura_b2b_liberada_at': facturaB2bLiberadaAt,
    'proveedor_pago_confirmado_at': proveedorPagoConfirmadoAt,
    'proveedor_pago_revision_estado': proveedorPagoRevisionEstado,
    'transporte_asignacion_at': transporteAsignacionAt,
    'at_en_preparacion': atEnPreparacion,
    'at_pedido_listo': atPedidoListo,
    'at_en_transito': atEnTransito,
    'at_entregado': atEntregado,
    'comprobante_pago_storage_path': comprobantePagoStoragePath,
    'pago_metodo': pagoMetodo,
    'created_at': '2026-12-15T20:00:00Z',
  });
}

List<TransactionRequestModel> _case50cf4f12() => [
      _line(
        id: 'be879da1-5320-4e71-ba6b-36ecf6ad8fa2',
        status: 'pendiente',
        productName: 'Kit Arrastre 428',
        precioTotal: 180.0,
        pagoEstadoRevision: 'aprobado',
        pagoAprobadoAt: '2026-12-15T23:20:59Z',
        transporteAsignacionAt: null,
      ),
      _line(
        id: '5e7f4cba-e8fd-4ba1-9e3e-545acea3c284',
        status: 'pendiente',
        productName: 'Pastillas Freno',
        precioTotal: 137.5,
        pagoEstadoRevision: 'en_revision',
        pagoAprobadoAt: null,
        transporteAsignacionAt: null,
      ),
      _line(
        id: 'fc52c320-81a1-4ed5-bac5-96e230baaf47',
        status: 'entregado',
        productName: 'Bujía Iridium',
        precioTotal: 67.5,
        pagoEstadoRevision: 'aprobado',
        pagoAprobadoAt: '2026-12-15T22:48:21Z',
        transporteAsignacionAt: '2026-12-15T23:19:57Z',
        atEntregado: '2026-12-15T23:25:00Z',
      ),
    ];

Widget _wrapThemed(Widget child) {
  return MaterialApp(
    theme: ThemeData.light(useMaterial3: true).copyWith(
      extensions: const [B2BThemeExtension.light],
    ),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  group('H-03 & H-04 — Caso histórico #50CF4F12 (1 proveedor, 3 partidas contradictorias)', () {
    test('mantiene el pedido íntegro en un solo grupo y filtra después de agrupar', () {
      final lines = _case50cf4f12();

      final adminGroups = groupAdminOrdersForDisplay(lines);
      final aliadoGroups = groupAliadoOrdersByCheckout(lines);

      expect(adminGroups, hasLength(1));
      expect(adminGroups.single, hasLength(3));
      expect(aliadoGroups, hasLength(1));
      expect(aliadoGroups.single, hasLength(3));

      // Total íntegro (180 + 137.5 + 67.5 = 385.0), nunca fragmentado en 317.5 + 67.5.
      final entry = OrderListEntry(lines, viewerRole: AppHomeRole.administrador);
      expect(entry.amount, contains('385.00'));
      expect(entry.status, 'Seguimiento por revisar');

      // Filtro por pestaña se aplica al grupo completo: solo En curso y Todos.
      expect(orderGroupMatchesScope(lines, PedidosListScope.todos), isTrue);
      expect(orderGroupMatchesScope(lines, PedidosListScope.enCurso), isTrue);
      expect(orderGroupMatchesScope(lines, PedidosListScope.entregados), isFalse);
      expect(orderGroupMatchesScope(lines, PedidosListScope.cancelados), isFalse);

      // Identidad estable aún si checkout_group_id pasa a original_checkout_group_id.
      final historicLines = [
        _line(
          id: 'h1',
          status: 'pendiente',
          checkoutGroupId: null,
          originalCheckoutGroupId: '50cf4f12-9b8a-4f00-bf76-8a24a11822d4',
        ),
        _line(
          id: 'h2',
          status: 'entregado',
          checkoutGroupId: null,
          originalCheckoutGroupId: '50cf4f12-9b8a-4f00-bf76-8a24a11822d4',
        ),
      ];
      expect(groupAliadoOrdersByCheckout(historicLines), hasLength(1));
      expect(
        checkoutGroupExpandKey(historicLines),
        'g:50cf4f12-9b8a-4f00-bf76-8a24a11822d4',
      );
    });

    test('deriva por separado logística, cobro minorista, pago proveedor y factura B2B', () {
      final lines = _case50cf4f12();

      final logistic = orderLogisticSummary(lines);
      expect(logistic.hasStageDiscrepancy, isTrue);
      expect(logistic.isPartialDelivery, isFalse);
      expect(logistic.isFullyDelivered, isFalse);
      expect(
        orderLogisticStatusLabelCompact(lines, role: AppHomeRole.administrador),
        'Seguimiento por revisar',
      );
      expect(
        orderLogisticStatusLabelCompact(lines, role: AppHomeRole.aliado),
        'En curso',
      );
      expect(
        orderLogisticStatusLabelCompact(lines, role: AppHomeRole.importador),
        'En curso',
      );

      // Cobro al Aliado: 2 aprobadas + 1 en revisión => nunca "Aprobado".
      final retailer = orderRetailerPaymentSummary(lines);
      expect(retailer.state, OrderRetailerPaymentState.partialInReview);
      expect(retailer.isFullyApproved, isFalse);
      expect(retailer.isMixed, isTrue);
      expect(retailer.compactLabel, 'Parcial · en revisión');
      expect(retailer.detailLabel, contains('2/3'));
      expect(retailer.detailLabel, contains('en revisión'));

      // Nunca "Pedido entregado y pagado".
      expect(orderGroupFullyDeliveredAndPaid(lines), isFalse);

      // Pago al proveedor: 3/3 confirmado y recibido por mayorista.
      final supplier = orderSupplierPaymentSummary(lines);
      expect(supplier.state, OrderSupplierPaymentState.receivedBySupplier);
      expect(supplier.isFullyConfirmed, isTrue);
      expect(supplier.isFullyReceived, isTrue);

      // Factura B2B: liberada en las 3 partidas.
      final invoice = orderB2bInvoiceSummary(lines);
      expect(invoice.state, OrderB2bInvoiceState.released);
      expect(invoice.isFullyReleased, isTrue);
      expect(invoice.canRelease, isFalse);

      // Aliado no muestra "Recepción confirmada" sobre un grupo con discrepancia.
      expect(aliadoRecepcionConfirmadas(lines), isEmpty);
    });

    testWidgets('UI Admin en #50CF4F12 elimina contradicciones y conserva eventos históricos',
        (tester) async {
      final lines = _case50cf4f12();

      // 1. Factura B2B liberada: muestra resultado + acciones válidas, sin botón muerto "Liberar".
      await tester.pumpWidget(
        _wrapThemed(AdminOrderFacturaB2bSection(lines: lines)),
      );
      expect(find.textContaining('Factura liberada al minorista'), findsOneWidget);
      expect(find.textContaining('Ver factura B2B'), findsOneWidget);
      expect(find.text('Reemplazar factura B2B'), findsOneWidget);
      expect(find.text('Liberar factura al minorista'), findsNothing);

      // 2. Pipeline operativo: muestra "Seguimiento por revisar", nunca "Parcial".
      await tester.pumpWidget(
        _wrapThemed(AdminOrderOpsPipeline(lines: lines, showIntro: false)),
      );
      expect(find.text('Seguimiento por revisar'), findsOneWidget);
      expect(find.text('Parcial'), findsNothing);

      // 3. Hitos independientes: refleja los 3 hitos sin mezclar.
      await tester.pumpWidget(
        _wrapThemed(AdminOrderMilestonesSection(lines: lines)),
      );
      expect(find.textContaining('Seguimiento por revisar'), findsOneWidget);
      expect(find.textContaining('Parcial · 2/3 aprobadas (1 en revisión)'), findsOneWidget);
      expect(find.textContaining('Confirmado y recibido'), findsOneWidget);

      // 4. Sección expandida: nunca muestra "Pedido entregado y pagado." y muestra estado real.
      await tester.pumpWidget(
        _wrapThemed(
          AdminCheckoutGroupExpandedSection(
            lines: lines,
            onRefresh: () {},
            onMarcarEnTransito: (_) {},
          ),
        ),
      );
      expect(find.text('Pedido entregado y pagado.'), findsNothing);
      expect(find.textContaining('Parcial · 2/3 aprobadas (1 en revisión)'), findsOneWidget);

      // 5. Stepper + CourierTimelineWidget: preserva evento histórico transporte_asignacion_at de fc52c320.
      await tester.pumpWidget(
        _wrapThemed(
          Column(
            children: [
              OrderDeliveryStepper(
                lines: lines,
                viewerRole: AppHomeRole.administrador,
              ),
              CourierTimelineWidget(
                request: lines.first,
                groupLines: lines,
                viewerRole: AppHomeRole.administrador,
              ),
            ],
          ),
        ),
      );
      expect(find.textContaining('Seguimiento por revisar'), findsOneWidget);
      expect(find.text('Transporte asignado'), findsOneWidget);
      expect(
        find.text('Evento histórico registrado en partida del proveedor.'),
        findsOneWidget,
      );
    });

    testWidgets('Tabla Web Admin muestra "Parcial · en revisión" y "Seguimiento por revisar"',
        (tester) async {
      final lines = _case50cf4f12();
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(useMaterial3: true).copyWith(
            extensions: const [B2BThemeExtension.light],
          ),
          home: Scaffold(
            body: OrdersDataTable(
              groups: [lines],
              onOpen: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Parcial · en revisión'), findsOneWidget);
      expect(find.text('Seguimiento por revisar'), findsOneWidget);
      expect(find.text('Aprobado'), findsNothing);
    });
  });

  group('H-03 — Pedido multi-proveedor (2 proveedores): entrega parcial y entrega completa', () {
    const cg = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
    const provA = 'prov-a';
    const provB = 'prov-b';

    test('Entrega parcial con 1/2 entregado, Confirmar recepción actúa sobre grupo elegible, Entregado al completar 2/2', () {
      // Estado 1: Prov A en tránsito, Prov B en preparación.
      final step1 = [
        _line(id: 'a1', checkoutGroupId: cg, ownerId: provA, status: 'en_transito', productName: 'Cadena A1', precioTotal: 50),
        _line(id: 'a2', checkoutGroupId: cg, ownerId: provA, status: 'en_transito', productName: 'Piñón A2', precioTotal: 30),
        _line(id: 'b1', checkoutGroupId: cg, ownerId: provB, status: 'en_preparacion', productName: 'Casco B1', precioTotal: 120),
      ];

      final confirmedChunks = <List<TransactionRequestModel>>[];
      final bloquesStep1 = aliadoRecepcionBloquesDesdePedido(
        lines: step1,
        lineaPuedeConfirmar: (l) => l.puedeConfirmarRecepcionAliado,
        chunkPuedeConfirmar: (c) => c.any((l) => l.puedeConfirmarRecepcionAliado),
        busyKeyForChunk: (c) => c.first.ownerId,
        entregaBusyId: null,
        onConfirmarLinea: (_) {},
        onConfirmarChunk: confirmedChunks.add,
      );
      expect(bloquesStep1, hasLength(1));
      bloquesStep1.single.onConfirmar();
      expect(confirmedChunks.single.map((l) => l.id).toList(), ['a1', 'a2']);

      // Estado 2: Prov A entregado (2 partidas), Prov B en tránsito (1 partida).
      final step2 = [
        _line(id: 'a1', checkoutGroupId: cg, ownerId: provA, status: 'entregado', atEntregado: '2026-12-16T10:00:00Z', productName: 'Cadena A1', precioTotal: 50),
        _line(id: 'a2', checkoutGroupId: cg, ownerId: provA, status: 'entregado', atEntregado: '2026-12-16T10:00:00Z', productName: 'Piñón A2', precioTotal: 30),
        _line(id: 'b1', checkoutGroupId: cg, ownerId: provB, status: 'en_transito', productName: 'Casco B1', precioTotal: 120),
      ];

      final log2 = orderLogisticSummary(step2);
      expect(log2.isPartialDelivery, isTrue);
      expect(log2.isFullyDelivered, isFalse);
      expect(log2.hasStageDiscrepancy, isFalse);
      expect(log2.providerDeliveredCount, 1);
      expect(log2.providerTotalCount, 2);
      expect(orderLogisticStatusLabelCompact(step2, role: AppHomeRole.aliado), 'Entrega parcial · 1/2');
      expect(orderLogisticStatusLabelCompact(step2, role: AppHomeRole.administrador), 'Entrega parcial · 1/2');
      expect(orderGroupMatchesScope(step2, PedidosListScope.enCurso), isTrue);
      expect(orderGroupMatchesScope(step2, PedidosListScope.entregados), isFalse);

      // Total íntegro = 200 USD aunque Prov A ya esté entregado.
      expect(OrderListEntry(step2, viewerRole: AppHomeRole.aliado).amount, contains('200.00'));

      // Aliado ve 1 grupo confirmado (Prov A) y 1 bloque elegible para confirmar (Prov B).
      expect(aliadoRecepcionConfirmadas(step2), hasLength(1));
      expect(aliadoRecepcionConfirmadas(step2).single.ownerId, provA);
      final bloquesStep2 = aliadoRecepcionBloquesDesdePedido(
        lines: step2,
        lineaPuedeConfirmar: (l) => l.puedeConfirmarRecepcionAliado,
        chunkPuedeConfirmar: (c) => c.any((l) => l.puedeConfirmarRecepcionAliado),
        busyKeyForChunk: (c) => c.first.ownerId,
        entregaBusyId: null,
        onConfirmarLinea: (_) {},
        onConfirmarChunk: confirmedChunks.add,
      );
      expect(bloquesStep2, hasLength(1));
      bloquesStep2.single.onConfirmar();
      expect(confirmedChunks.last.map((l) => l.id).toList(), ['b1']);

      // Estado 3: ambos proveedores entregados -> Entregado, mueve a pestaña Entregados.
      final step3 = [
        _line(id: 'a1', checkoutGroupId: cg, ownerId: provA, status: 'entregado', atEntregado: '2026-12-16T10:00:00Z', precioTotal: 50),
        _line(id: 'a2', checkoutGroupId: cg, ownerId: provA, status: 'entregado', atEntregado: '2026-12-16T10:00:00Z', precioTotal: 30),
        _line(id: 'b1', checkoutGroupId: cg, ownerId: provB, status: 'entregado', atEntregado: '2026-12-16T11:00:00Z', precioTotal: 120),
      ];
      final log3 = orderLogisticSummary(step3);
      expect(log3.isFullyDelivered, isTrue);
      expect(log3.isPartialDelivery, isFalse);
      expect(orderLogisticStatusLabelCompact(step3, role: AppHomeRole.aliado), 'Entregado');
      expect(orderGroupMatchesScope(step3, PedidosListScope.enCurso), isFalse);
      expect(orderGroupMatchesScope(step3, PedidosListScope.entregados), isTrue);

      // Estado 4: Prov A entregado, Prov B cancelado -> todos los que debían entregar completaron => Entregado.
      final step4 = [
        _line(id: 'a1', checkoutGroupId: cg, ownerId: provA, status: 'entregado', precioTotal: 50),
        _line(id: 'b1', checkoutGroupId: cg, ownerId: provB, status: 'rechazado', precioTotal: 120),
      ];
      expect(orderLogisticSummary(step4).isFullyDelivered, isTrue);
      expect(orderGroupMatchesScope(step4, PedidosListScope.entregados), isTrue);
      expect(orderGroupMatchesScope(step4, PedidosListScope.enCurso), isFalse);
    });

    testWidgets('OrderWorkspace mantiene viva la ficha abierta aunque el pedido cambie de pestaña',
        (tester) async {
      final fullUpdated = [
        _line(id: 'a1', checkoutGroupId: cg, ownerId: provA, status: 'entregado', precioTotal: 50),
        _line(id: 'b1', checkoutGroupId: cg, ownerId: provB, status: 'entregado', precioTotal: 120),
      ];
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // groups (pestaña "En curso") ya quedó vacío tras entregar, pero selectedGroup mantiene el grupo completo actualizado.
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(useMaterial3: true).copyWith(
            extensions: const [B2BThemeExtension.light],
          ),
          home: Scaffold(
            body: OrderWorkspace(
              groups: const [],
              selectedKey: cg,
              selectedGroup: fullUpdated,
              onSelect: (_) {},
              onClose: () {},
              onClearFilters: () {},
              onRefresh: () async {},
              resetKey: 0,
              controls: const SizedBox.shrink(),
              detailBuilder: (g) => Text(
                'Detalle vivo · ${g.length} partidas · ${orderLogisticStatusLabelCompact(g)}',
              ),
            ),
          ),
        ),
      );

      expect(find.text('Detalle vivo · 2 partidas · Entregado'), findsOneWidget);
    });
  });
}
