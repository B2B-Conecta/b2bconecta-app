/// Estados del ajuste de cantidad intermediado (`transaction_requests.qty_adjustment_status`).
abstract final class QtyAdjustmentStatus {
  static const enRevisionB2b = 'en_revision_b2b';
  static const correccionProveedor = 'correccion_proveedor';
  static const pendienteAliado = 'pendiente_aliado';
  static const aceptado = 'aceptado';
  static const rechazadoAliado = 'rechazado_aliado';
  static const rechazado = 'rechazado';

  static bool isOpen(String? status) =>
      status == enRevisionB2b ||
      status == correccionProveedor ||
      status == pendienteAliado ||
      status == rechazadoAliado;
}
