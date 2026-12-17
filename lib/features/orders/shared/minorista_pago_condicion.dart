/// Condición de cobro a la tienda minorista (Administración).
/// Default intermediado: [contraEntrega].
abstract final class MinoristaPagoCondicion {
  static const anticipado = 'anticipado';
  static const contraEntrega = 'contra_entrega';

  static const values = <String>[
    contraEntrega,
    anticipado,
  ];

  /// Valor efectivo: null/vacío → contra entrega (flujo intermediado).
  static String effective(String? code) {
    final c = code?.trim();
    if (c == null || c.isEmpty) return contraEntrega;
    return c;
  }

  static String labelEs(String? code) => switch (effective(code)) {
        anticipado => 'Anticipado',
        contraEntrega => 'Contra entrega',
        _ => 'Contra entrega',
      };

  static String resumenAliadoEs(String? code) => switch (effective(code)) {
        anticipado =>
          'Pago anticipado: registre el pago cuando vea la factura de B2B Conecta.',
        _ =>
          'Pago contra entrega: abone al recibir el pedido. '
              'B2B Conecta confirmará el cobro.',
      };

  static bool isContraEntrega(String? code) =>
      effective(code) == contraEntrega;

  static bool isAnticipado(String? code) => effective(code) == anticipado;
}
