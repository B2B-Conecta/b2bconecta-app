import 'pago_revision_estado.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

/// Fase del flujo factura proveedor → pago aliado, por bloque importador.
enum AliadoImportadorPagoFase {
  enCurso,
  esperandoFacturaProveedor,
  pendientePago,
  comprobanteEnRevision,
  pagoConfirmado,
  cerradoSinPago,
}

AliadoImportadorPagoFase fasePagoBloqueImportador(
  List<TransactionRequestModel> chunk,
) {
  if (chunk.isEmpty) return AliadoImportadorPagoFase.cerradoSinPago;

  // Evaluar únicamente partidas vigentes (excluye retiradas por ajuste y canceladas).
  final vigentes = chunk
      .where((r) => !isCancelledOrRetiredOrderLine(r))
      .toList(growable: false);
  if (vigentes.isEmpty) return AliadoImportadorPagoFase.cerradoSinPago;

  if (vigentes.every(
    (r) => r.pagoEstadoRevisionEfectivo == PagoRevisionEstado.aprobado,
  )) {
    return AliadoImportadorPagoFase.pagoConfirmado;
  }

  final puedePagar = vigentes.any(
    (r) => TransactionRequestStatus.aliadoDeclaracionPagoMultietapa
        .contains(r.status),
  );
  if (!puedePagar) return AliadoImportadorPagoFase.enCurso;

  final tieneFacturaProveedor =
      vigentes.any((r) => r.hasFacturaB2bParaMinorista);

  if (!tieneFacturaProveedor) {
    return AliadoImportadorPagoFase.esperandoFacturaProveedor;
  }

  final enRevision = vigentes.any(
    (r) =>
        r.pagoEstadoRevisionEfectivo == PagoRevisionEstado.enRevision ||
        (r.hasComprobantePago &&
            r.pagoEstadoRevisionEfectivo == PagoRevisionEstado.pendiente),
  );
  if (enRevision) return AliadoImportadorPagoFase.comprobanteEnRevision;

  return AliadoImportadorPagoFase.pendientePago;
}

bool bloqueImportadorPagoConfirmado(List<TransactionRequestModel> chunk) =>
    fasePagoBloqueImportador(chunk) == AliadoImportadorPagoFase.pagoConfirmado;

String fasePagoBloqueLabelEs(AliadoImportadorPagoFase fase) {
  switch (fase) {
    case AliadoImportadorPagoFase.esperandoFacturaProveedor:
      return 'Esperando factura de B2B';
    case AliadoImportadorPagoFase.pendientePago:
      return 'Tu pago pendiente';
    case AliadoImportadorPagoFase.comprobanteEnRevision:
      return 'Comprobante en revisión';
    case AliadoImportadorPagoFase.pagoConfirmado:
      return 'Pago confirmado';
    case AliadoImportadorPagoFase.enCurso:
      return 'En preparación / envío';
    case AliadoImportadorPagoFase.cerradoSinPago:
      return 'Cancelado';
  }
}

/// Subtotal operativo del bloque importador (excluye líneas retiradas/canceladas;
/// si todo el bloque fue cancelado, conserva el monto histórico de referencia).
double subtotalBloqueImportador(List<TransactionRequestModel> chunk) =>
    operativeOrderLines(chunk).fold<double>(0, (s, r) => s + r.precioTotal);

/// Subtotal REF base (sin descuento divisas) para la pasarela de pago.
double refSubtotalBloqueImportador(List<TransactionRequestModel> chunk) =>
    operativeOrderLines(chunk)
        .fold<double>(0, (s, r) => s + r.refBaseTotalForPago);

/// Cuántos importadores del carrito ya tienen el pago confirmado por el importador.
int importadoresConPagoConfirmado(
  List<List<TransactionRequestModel>> porImportador,
) =>
    porImportador.where(bloqueImportadorPagoConfirmado).length;
