import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_panel_utils.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/pedidos_scope_bar.dart';
import 'package:motolink_pro_app/features/orders/shared/qty_adjustment_status.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/payments/aliado_multi_importer_payment.dart';
import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _line({
  required String id,
  required String ownerId,
  required String status,
  int cantidad = 1,
  double precioTotal = 50,
  double precioUnitarioProveedor = 30,
  double precioUnitarioAliado = 50,
  String? checkoutGroupId = 'cg-pass3',
  String? originalCheckoutGroupId,
  bool canceladoPorAliado = false,
  bool anuladoPorMotolink = false,
  String? qtyAdjustmentStatus,
  int? qtyAdjustmentOffered,
  String? pagoEstadoRevision,
  String? facturaB2bStoragePath,
  DateTime? facturaB2bLiberadaAt,
  String? productName,
}) {
  return TransactionRequestModel(
    id: id,
    aliadoId: 'aliado-1',
    productId: 'prod-$id',
    ownerId: ownerId,
    status: status,
    cantidad: cantidad,
    precioUnitarioProveedor: precioUnitarioProveedor,
    precioUnitarioAliado: precioUnitarioAliado,
    precioTotal: precioTotal,
    precioBaseAliadoTotal: precioTotal,
    checkoutGroupId: checkoutGroupId,
    originalCheckoutGroupId: originalCheckoutGroupId,
    canceladoPorAliado: canceladoPorAliado,
    anuladoPorMotolink: anuladoPorMotolink,
    qtyAdjustmentStatus: qtyAdjustmentStatus,
    qtyAdjustmentOffered: qtyAdjustmentOffered,
    pagoEstadoRevision: pagoEstadoRevision,
    facturaB2bStoragePath: facturaB2bStoragePath,
    facturaB2bLiberadaAt: facturaB2bLiberadaAt,
    productName: productName ?? 'Producto $id',
    createdAt: DateTime.utc(2026, 12, 20, 12),
  );
}

void main() {
  group('Pass 3 — Totales operativos y cancelación parcial por almacén', () {
    test(
      'Almacén A cancelado + Almacén B activo: totales y unidades solo suman B',
      () {
        final aCancelled = _line(
          id: 'a1',
          ownerId: 'imp-a',
          status: TransactionRequestStatus.rechazado,
          cantidad: 4,
          precioTotal: 100,
          checkoutGroupId: null,
          originalCheckoutGroupId: 'cg-pass3',
          anuladoPorMotolink: true,
        );
        final bActive = _line(
          id: 'b1',
          ownerId: 'imp-b',
          status: TransactionRequestStatus.enPreparacion,
          cantidad: 2,
          precioTotal: 60,
          checkoutGroupId: 'cg-pass3',
        );
        final group = [aCancelled, bActive];

        expect(isOrderFullyCancelled(group), isFalse);
        expect(operativeOrderLines(group).map((e) => e.id).toList(), ['b1']);
        expect(adminCheckoutGroupTotalRef(group), 60.0);
        expect(adminCheckoutGroupTotalUds(group), 2);
        expect(orderAmountSummary(group), '60.00 REF');
        expect(
          adminCheckoutGroupResumenLinea(group),
          contains('2 uds'),
        );
        expect(
          adminCheckoutGroupResumenLinea(group),
          contains('60.00 REF'),
        );
        expect(
          adminCheckoutGroupResumenLinea(group),
          isNot(contains('Cancelado')),
        );

        final entry = OrderListEntry(
          group,
          viewerRole: AppHomeRole.administrador,
        );
        expect(entry.quantity, 2);
        expect(entry.amount, '60.00 REF');
        expect(
          orderGroupMatchesScope(group, PedidosListScope.enCurso),
          isTrue,
        );
        expect(
          orderGroupMatchesScope(group, PedidosListScope.cancelados),
          isFalse,
        );
      },
    );

    test(
      'Todos los almacenes cancelados: conserva total histórico de referencia (excluyendo retiradas) y muestra Cancelado',
      () {
        final aRetired = _line(
          id: 'a-ret',
          ownerId: 'imp-a',
          status: TransactionRequestStatus.rechazado,
          cantidad: 2,
          precioTotal: 50,
          checkoutGroupId: null,
          originalCheckoutGroupId: 'cg-pass3',
          qtyAdjustmentStatus: QtyAdjustmentStatus.aceptado,
          qtyAdjustmentOffered: 0,
        );
        final aCancelled = _line(
          id: 'a1',
          ownerId: 'imp-a',
          status: TransactionRequestStatus.rechazado,
          cantidad: 4,
          precioTotal: 100,
          checkoutGroupId: null,
          originalCheckoutGroupId: 'cg-pass3',
          canceladoPorAliado: true,
        );
        final bCancelled = _line(
          id: 'b1',
          ownerId: 'imp-b',
          status: TransactionRequestStatus.rechazado,
          cantidad: 2,
          precioTotal: 60,
          checkoutGroupId: null,
          originalCheckoutGroupId: 'cg-pass3',
          anuladoPorMotolink: true,
        );
        final group = [aRetired, aCancelled, bCancelled];

        expect(isOrderFullyCancelled(group), isTrue);
        // Preserva el importe histórico de los almacenes cancelados (100 + 60 = 160),
        // sin inflarlo con la línea retirada por ajuste (50).
        expect(adminCheckoutGroupTotalRef(group), 160.0);
        expect(adminCheckoutGroupTotalUds(group), 6);
        expect(orderAmountSummary(group), '160.00 REF');
        expect(
          adminCheckoutGroupResumenLinea(group),
          contains('Cancelado'),
        );
        expect(
          adminCheckoutGroupResumenLinea(group),
          contains('160.00 REF'),
        );

        final logistic = orderLogisticSummary(group);
        expect(logistic.isFullyCancelled, isTrue);
        expect(logistic.label, 'Cancelado');

        final entryAdmin = OrderListEntry(
          group,
          viewerRole: AppHomeRole.administrador,
        );
        final entryAliado = OrderListEntry(
          group,
          viewerRole: AppHomeRole.aliado,
        );
        expect(entryAdmin.status, 'Cancelado');
        expect(entryAliado.status, 'Cancelado');
        expect(entryAdmin.amount, '160.00 REF');

        // Nunca incluido en pedidos activos / en curso.
        expect(
          orderGroupMatchesScope(group, PedidosListScope.enCurso),
          isFalse,
        );
        expect(
          orderGroupMatchesScope(group, PedidosListScope.entregados),
          isFalse,
        );
        expect(
          orderGroupMatchesScope(group, PedidosListScope.cancelados),
          isTrue,
        );
      },
    );

    test(
      'Almacén A entregado + Almacén B cancelado: clasifica como Entregado con total solo de A',
      () {
        final aDelivered = _line(
          id: 'a1',
          ownerId: 'imp-a',
          status: TransactionRequestStatus.entregado,
          cantidad: 3,
          precioTotal: 90,
        );
        final bCancelled = _line(
          id: 'b1',
          ownerId: 'imp-b',
          status: TransactionRequestStatus.rechazado,
          cantidad: 5,
          precioTotal: 150,
          checkoutGroupId: null,
          originalCheckoutGroupId: 'cg-pass3',
          anuladoPorMotolink: true,
        );
        final group = [aDelivered, bCancelled];

        final logistic = orderLogisticSummary(group);
        expect(logistic.isFullyDelivered, isTrue);
        expect(logistic.label, 'Entregado');
        expect(
          orderGroupMatchesScope(group, PedidosListScope.entregados),
          isTrue,
        );
        expect(adminCheckoutGroupTotalRef(group), 90.0);
        expect(orderAmountSummary(group), '90.00 REF');
      },
    );
  });

  group('Pass 3 — Fases de pago y subtotales por bloque de almacén', () {
    test(
      'Línea retirada por ajuste no impide pagoConfirmado ni infla subtotal del almacén',
      () {
        final aRetired = _line(
          id: 'a-ret',
          ownerId: 'imp-a',
          status: TransactionRequestStatus.rechazado,
          cantidad: 2,
          precioTotal: 100,
          checkoutGroupId: null,
          originalCheckoutGroupId: 'cg-pass3',
          qtyAdjustmentStatus: QtyAdjustmentStatus.aceptado,
          qtyAdjustmentOffered: 0,
          pagoEstadoRevision: PagoRevisionEstado.pendiente,
        );
        final aPaid = _line(
          id: 'a-act',
          ownerId: 'imp-a',
          status: TransactionRequestStatus.enPreparacion,
          cantidad: 1,
          precioTotal: 50,
          pagoEstadoRevision: PagoRevisionEstado.aprobado,
          facturaB2bStoragePath: 'factura_b2b/a-act/fact.pdf',
          facturaB2bLiberadaAt: DateTime.utc(2026, 12, 20, 14),
        );
        final bCancelled = _line(
          id: 'b1',
          ownerId: 'imp-b',
          status: TransactionRequestStatus.rechazado,
          cantidad: 3,
          precioTotal: 75,
          checkoutGroupId: null,
          originalCheckoutGroupId: 'cg-pass3',
          canceladoPorAliado: true,
        );

        final chunkA = [aRetired, aPaid];
        final chunkB = [bCancelled];

        expect(
          fasePagoBloqueImportador(chunkA),
          AliadoImportadorPagoFase.pagoConfirmado,
        );
        expect(subtotalBloqueImportador(chunkA), 50.0);
        expect(refSubtotalBloqueImportador(chunkA), 50.0);

        expect(
          fasePagoBloqueImportador(chunkB),
          AliadoImportadorPagoFase.cerradoSinPago,
        );
        expect(
          fasePagoBloqueLabelEs(fasePagoBloqueImportador(chunkB)),
          'Cancelado',
        );
        // Bloque cancelado conserva referencia histórica del bloque (75).
        expect(subtotalBloqueImportador(chunkB), 75.0);

        expect(importadoresConPagoConfirmado([chunkA, chunkB]), 1);
      },
    );

    test(
      'Almacén A con factura B2B liberada pendiente de pago + Almacén B en revisión mantienen fases independientes',
      () {
        final chunkA = [
          _line(
            id: 'a1',
            ownerId: 'imp-a',
            status: TransactionRequestStatus.enPreparacion,
            precioTotal: 40,
            pagoEstadoRevision: PagoRevisionEstado.pendiente,
            facturaB2bStoragePath: 'factura_b2b/a1/fact.pdf',
            facturaB2bLiberadaAt: DateTime.utc(2026, 12, 20, 13),
          ),
        ];
        final chunkB = [
          _line(
            id: 'b1',
            ownerId: 'imp-b',
            status: TransactionRequestStatus.enPreparacion,
            precioTotal: 80,
            pagoEstadoRevision: PagoRevisionEstado.enRevision,
            facturaB2bStoragePath: 'factura_b2b/b1/fact.pdf',
            facturaB2bLiberadaAt: DateTime.utc(2026, 12, 20, 13),
          ),
        ];

        expect(
          fasePagoBloqueImportador(chunkA),
          AliadoImportadorPagoFase.pendientePago,
        );
        expect(
          fasePagoBloqueImportador(chunkB),
          AliadoImportadorPagoFase.comprobanteEnRevision,
        );
        expect(subtotalBloqueImportador(chunkA), 40.0);
        expect(subtotalBloqueImportador(chunkB), 80.0);
      },
    );
  });
}
