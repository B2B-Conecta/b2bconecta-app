import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';

TransactionRequestModel _line({
  required String id,
  required String status,
  String? pagoEstado,
  String? metodo,
  String? proofPath,
  String? proofName,
  String? condicion,
  DateTime? atEntregado,
  String? submissionId,
}) {
  return TransactionRequestModel(
    id: id,
    productId: 'prod-$id',
    aliadoId: 'aliado-1',
    ownerId: 'imp-1',
    cantidad: 1,
    precioUnitarioProveedor: 10,
    precioUnitarioAliado: 12,
    precioTotal: 12,
    precioBaseAliadoTotal: 12,
    status: status,
    checkoutGroupId: '491f5130-f61c-44c5-b08e-031faf891415',
    pagoEstadoRevision: pagoEstado,
    pagoMetodo: metodo,
    comprobantePagoStoragePath: proofPath,
    comprobantePagoFileName: proofName,
    comprobantePagoSubmittedAt:
        proofPath != null ? DateTime.utc(2026, 12, 17, 1, 3) : null,
    minoristaPagoCondicion: condicion ?? 'contra_entrega',
    facturaB2bLiberadaAt: DateTime.utc(2026, 12, 17, 1, 1),
    facturaB2bStoragePath: 'factura_b2b/$id/file.jpg',
    facturaB2bFileName: 'factura.jpg',
    atEntregado: atEntregado,
    pagoDeclaracion: submissionId == null
        ? const {}
        : {'submission_id': submissionId},
  );
}

void main() {
  group('groupRetailerPaymentOperations', () {
    test('collapses 4 lines with the same proof into one operation (#491F5130)',
        () {
      final lines = [
        for (var i = 0; i < 4; i++)
          _line(
            id: 'line-$i',
            status: TransactionRequestStatus.entregado,
            pagoEstado: PagoRevisionEstado.enRevision,
            metodo: 'zelle_divisas',
            proofPath: 'proofs/shared/whatsapp.jpeg',
            proofName: 'WhatsApp Image 2026-12-15 at 15.17.10.jpeg',
            atEntregado: DateTime.utc(2026, 12, 17),
          ),
      ];

      final ops = groupRetailerPaymentOperations(lines);
      expect(ops, hasLength(1));
      expect(ops.single.$2, hasLength(4));
      expect(
        retailerPaymentOperationKey(ops.single.$1),
        'path:proofs/shared/whatsapp.jpeg',
      );

      final summary = orderRetailerPaymentSummary(lines);
      expect(summary.state, OrderRetailerPaymentState.inReview);
      expect(summary.compactLabel, 'Comprobante en revisión');
      expect(summary.detailLabel, 'Comprobante en revisión');
      expect(summary.isPagoPendiente, isFalse);
    });

    test('keeps two real payment operations separate', () {
      final lines = [
        _line(
          id: 'a',
          status: TransactionRequestStatus.entregado,
          pagoEstado: PagoRevisionEstado.enRevision,
          metodo: 'zelle_divisas',
          proofPath: 'proofs/a.jpeg',
          atEntregado: DateTime.utc(2026, 12, 17),
          submissionId: 'sub-a',
        ),
        _line(
          id: 'b',
          status: TransactionRequestStatus.entregado,
          pagoEstado: PagoRevisionEstado.pendiente,
          metodo: 'pago_movil',
          atEntregado: DateTime.utc(2026, 12, 17),
          submissionId: 'sub-b',
        ),
      ];

      final ops = groupRetailerPaymentOperations(lines);
      expect(ops, hasLength(2));

      final summary = orderRetailerPaymentSummary(lines);
      expect(summary.isFullyApproved, isFalse);
      expect(summary.compactLabel, isNot('Pago confirmado'));
    });
  });

  group('Pago pendiente labels', () {
    test('COD before delivery shows Pendiente · contra entrega', () {
      final lines = [
        _line(
          id: 'cod-1',
          status: TransactionRequestStatus.enTransito,
          pagoEstado: PagoRevisionEstado.pendiente,
          condicion: 'contra_entrega',
        ),
      ];
      final summary = orderRetailerPaymentSummary(lines);
      expect(summary.state, OrderRetailerPaymentState.pending);
      expect(summary.compactLabel, 'Pendiente · contra entrega');
      expect(summary.detailLabel, 'Pendiente · contra entrega');
    });

    test('delivered unpaid without proof shows Pago pendiente (not moroso label collision with in-review)',
        () {
      final lines = [
        _line(
          id: 'del-1',
          status: TransactionRequestStatus.entregado,
          pagoEstado: PagoRevisionEstado.pendiente,
          condicion: 'contra_entrega',
          atEntregado: DateTime.utc(2026, 12, 17),
        ),
      ];
      final summary = orderRetailerPaymentSummary(lines);
      expect(summary.state, OrderRetailerPaymentState.moroso);
      expect(summary.compactLabel, 'Pago pendiente');
      expect(summary.isPagoPendiente, isTrue);
    });

    test('approved shows Pago confirmado', () {
      final lines = [
        _line(
          id: 'ok-1',
          status: TransactionRequestStatus.entregado,
          pagoEstado: PagoRevisionEstado.aprobado,
          atEntregado: DateTime.utc(2026, 12, 17),
        ),
      ];
      final summary = orderRetailerPaymentSummary(lines);
      expect(summary.compactLabel, 'Pago confirmado');
      expect(summary.detailLabel, 'Pago confirmado');
    });
  });
}
