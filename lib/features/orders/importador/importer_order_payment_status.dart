import '../../payments/pago_metodo.dart';
import '../../payments/pago_revision_estado.dart';
import '../shared/transaction_request_model.dart';
import '../shared/transaction_request_status.dart';

enum ImporterOrderPaymentStatus {
  invoicePending('Factura pendiente'),
  paymentPending('Pendiente de pago'),
  inReview('Pago por revisar'),
  confirmed('Pago confirmado'),
  rejected('Comprobante rechazado'),
  mixed('Estados de pago distintos'),
  cancelled('Pedido cancelado');

  const ImporterOrderPaymentStatus(this.label);
  final String label;

  bool get reviewFirst => switch (this) {
        inReview || confirmed || rejected || mixed => true,
        invoicePending || paymentPending || cancelled => false,
      };

  static ImporterOrderPaymentStatus of(List<TransactionRequestModel> lines) {
    if (lines
        .every((line) => line.status == TransactionRequestStatus.rechazado)) {
      return cancelled;
    }
    final states = lines.map((line) => line.pagoEstadoRevisionEfectivo).toSet();
    if (states.length > 1) return mixed;
    return switch (states.single) {
      PagoRevisionEstado.aprobado => confirmed,
      PagoRevisionEstado.rechazado => rejected,
      PagoRevisionEstado.enRevision => inReview,
      _
          when lines.any((line) =>
              line.hasComprobantePago || importerCanReviewPayment(line)) =>
        inReview,
      _ when lines.any((line) => line.hasProveedorFactura) => paymentPending,
      _ => invoicePending,
    };
  }
}

bool importerCanAttachInvoice(TransactionRequestModel line) =>
    line.status == TransactionRequestStatus.pendiente ||
    line.status == TransactionRequestStatus.enPreparacion ||
    line.status == TransactionRequestStatus.pedidoListo;

bool importerCanReviewPayment(TransactionRequestModel line) {
  if (line.status == TransactionRequestStatus.rechazado) return false;
  final state = line.pagoEstadoRevisionEfectivo;
  final eligible = state == PagoRevisionEstado.enRevision ||
      (state == PagoRevisionEstado.pendiente &&
          line.status == TransactionRequestStatus.entregado &&
          line.esPedidoMoroso);
  return eligible &&
      (line.hasComprobantePago ||
          line.pagoMetodo?.trim() == PagoMetodo.efectivo);
}

Set<String> importerPaymentProofPaths(List<TransactionRequestModel> lines) =>
    lines
        .map((line) => line.comprobantePagoStoragePath?.trim())
        .whereType<String>()
        .where((path) => path.isNotEmpty)
        .toSet();

String? importerPaymentShortcut(List<TransactionRequestModel> lines) {
  final status = ImporterOrderPaymentStatus.of(lines);
  if (status == ImporterOrderPaymentStatus.invoicePending &&
      lines.every(importerCanAttachInvoice)) {
    return 'Adjuntar factura';
  }
  if ((status == ImporterOrderPaymentStatus.inReview ||
          status == ImporterOrderPaymentStatus.mixed) &&
      lines.every(importerCanReviewPayment) &&
      importerPaymentProofPaths(lines).length <= 1) {
    return lines.any((line) => line.hasComprobantePago)
        ? 'Revisar comprobante'
        : 'Revisar pago en efectivo';
  }
  return null;
}
