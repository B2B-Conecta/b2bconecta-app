import '../../payments/pago_metodo.dart';
import '../../payments/pago_revision_estado.dart';
import '../shared/transaction_request_model.dart';
import '../shared/transaction_request_status.dart';

/// Estado de la operación de compra (mayorista ↔ B2B), no del pago de la tienda.
enum ImporterOrderPaymentStatus {
  invoicePending('Factura pendiente'),
  paymentPending('Pago de B2B pendiente'),
  confirmed('Pago de B2B registrado'),
  cancelled('Pedido cancelado'),
  mixed('Estados distintos');

  const ImporterOrderPaymentStatus(this.label);
  final String label;

  static ImporterOrderPaymentStatus of(List<TransactionRequestModel> lines) {
    if (lines
        .every((line) => line.status == TransactionRequestStatus.rechazado)) {
      return cancelled;
    }
    final confirmed = lines.map((l) => l.proveedorPagoConfirmado).toSet();
    if (confirmed.length > 1) return mixed;
    if (confirmed.single) return ImporterOrderPaymentStatus.confirmed;
    if (lines.any((line) => line.hasProveedorFactura)) {
      return paymentPending;
    }
    return invoicePending;
  }
}

bool importerCanAttachInvoice(TransactionRequestModel line) =>
    !line.proveedorPagoRecibidoPorMayorista &&
    (line.status == TransactionRequestStatus.pendiente ||
        line.status == TransactionRequestStatus.enPreparacion ||
        line.status == TransactionRequestStatus.pedidoListo);

/// Legacy helpers for unused verification UI (venta la revisa Admin).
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
  if (lines.any((l) => !l.hasProveedorFactura) &&
      lines.every(importerCanAttachInvoice)) {
    return 'Adjuntar factura';
  }
  if (lines.any((l) => l.proveedorPagoConfirmado || l.hasProveedorPagoComprobante)) {
    return 'Ver pago de B2B';
  }
  if (lines.any((l) => l.hasProveedorFactura)) {
    return 'Factura y pago';
  }
  return null;
}
