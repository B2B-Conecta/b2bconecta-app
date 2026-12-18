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
    final active = activeOrderLines(lines);
    if (active.isEmpty ||
        active
            .every((line) => line.status == TransactionRequestStatus.rechazado)) {
      return cancelled;
    }
    final confirmed = active.map((l) => l.proveedorPagoConfirmado).toSet();
    if (confirmed.length > 1) return mixed;
    if (confirmed.single) return ImporterOrderPaymentStatus.confirmed;
    if (active.any((line) => line.hasProveedorFactura)) {
      return paymentPending;
    }
    return invoicePending;
  }
}

/// Factura del importador tras reserva aceptada (o reserva legacy vigente).
bool importerCanAttachInvoice(TransactionRequestModel line) {
  if (line.isRetiredByQtyAdjustment) return false;
  if (line.proveedorPagoRecibidoPorMayorista) return false;
  final statusOk = line.status == TransactionRequestStatus.pendiente ||
      line.status == TransactionRequestStatus.enPreparacion ||
      line.status == TransactionRequestStatus.pedidoListo;
  if (!statusOk) return false;
  if (line.reservaAceptadaBloqueada) return true;
  // Pedidos legacy sin propuesta de chat: reserva registrada y vigente.
  final propuesta = line.reservaPropuestaEstado?.trim();
  if ((propuesta == null || propuesta.isEmpty) && line.reservaVigente) {
    return true;
  }
  return false;
}

/// Motivo breve cuando la factura aún no se puede adjuntar.
String? importerInvoiceAttachBlockReason(TransactionRequestModel line) {
  if (line.proveedorPagoRecibidoPorMayorista) {
    return 'Pago confirmado · factura en solo lectura.';
  }
  if (importerCanAttachInvoice(line)) return null;
  if (line.reservaPropuestaPendiente) {
    return 'Acepte la reserva propuesta por Administración antes de adjuntar la factura.';
  }
  if (line.reservaPropuestaRechazada) {
    return 'Reserva rechazada. Espere una nueva propuesta de Administración.';
  }
  if (line.reservaVencida) {
    return 'La reserva está vencida. Reconfirme disponibilidad con Administración.';
  }
  return 'Espere a que Administración proponga y se acepte la reserva.';
}

/// Motivo breve para el grupo de líneas de un proveedor (ignora partidas
/// retiradas por ajuste aceptado y conserva el motivo específico de las activas).
String? importerInvoiceAttachBlockReasonForLines(
  List<TransactionRequestModel> lines,
) {
  final active = activeOrderLines(lines);
  if (active.isEmpty) return null;
  if (active.any((l) => l.proveedorPagoRecibidoPorMayorista)) {
    return 'Pago confirmado · factura en solo lectura.';
  }
  if (active.every(importerCanAttachInvoice)) return null;
  final adjustedComposition = lines.any(
    (l) =>
        l.isRetiredByQtyAdjustment ||
        l.qtyAdjustmentStatus?.trim().toLowerCase() == 'aceptado',
  );
  for (final line in active) {
    if (importerCanAttachInvoice(line)) continue;
    if (line.reservaPropuestaPendiente) {
      return 'Acepte la reserva propuesta por Administración antes de adjuntar la factura.';
    }
    if (line.reservaPropuestaRechazada) {
      return 'Reserva rechazada. Espere una nueva propuesta de Administración.';
    }
    if (line.reservaVencida) {
      return 'La reserva está vencida. Reconfirme disponibilidad con Administración.';
    }
    if (adjustedComposition &&
        (line.reservaPropuestaEstado?.trim().isEmpty ?? true) &&
        !line.tieneReservaRegistrada) {
      return 'La composición cambió tras el ajuste. Espere a que Administración proponga y se acepte la nueva reserva.';
    }
    return importerInvoiceAttachBlockReason(line);
  }
  return null;
}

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
  final active = activeOrderLines(lines);
  if (active.isEmpty) return null;
  if (active.any((l) => !l.hasProveedorFactura) &&
      active.every(importerCanAttachInvoice)) {
    return 'Adjuntar factura';
  }
  if (active.any((l) =>
      l.proveedorPagoConfirmado || l.hasProveedorPagoComprobante)) {
    return 'Ver pago de B2B';
  }
  if (active.any((l) => l.hasProveedorFactura)) {
    return 'Factura y pago';
  }
  return null;
}
