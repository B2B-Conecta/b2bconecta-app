/// Revisión del mayorista sobre el pago B2B → proveedor.
abstract final class ProveedorPagoRevisionEstado {
  static const pendiente = 'pendiente';
  static const recibido = 'recibido';
  static const rechazado = 'rechazado';
  static const diferencia = 'diferencia';

  static String labelEs(String? raw) {
    final s = raw?.trim().toLowerCase();
    return switch (s) {
      pendiente => 'Pendiente de confirmación',
      recibido => 'Pago confirmado',
      rechazado => 'Comprobante rechazado',
      diferencia => 'Comprobante rechazado',
      _ => 'Sin revisión',
    };
  }

  static bool isPendiente(String? raw) =>
      (raw?.trim().toLowerCase() ?? pendiente) == pendiente;

  static bool isRecibido(String? raw) =>
      raw?.trim().toLowerCase() == recibido;

  static bool isDiferencia(String? raw) {
    final s = raw?.trim().toLowerCase();
    return s == rechazado || s == diferencia;
  }
}
