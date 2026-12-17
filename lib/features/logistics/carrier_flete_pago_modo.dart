/// Cómo se paga el flete del transportista respecto a la factura B2B.
abstract final class CarrierFletePagoModo {
  static const incluidoFactura = 'incluido_factura';
  static const pagoSeparado = 'pago_separado';

  static const values = [incluidoFactura, pagoSeparado];

  static String labelEs(String? code) {
    switch (code?.trim()) {
      case incluidoFactura:
        return 'Incluido en la factura de B2B Conecta';
      case pagoSeparado:
        return 'Pago separado al transportista';
      default:
        return 'Consultar con B2B Conecta';
    }
  }

  static String shortLabelEs(String? code) {
    switch (code?.trim()) {
      case incluidoFactura:
        return 'Flete en factura B2B';
      case pagoSeparado:
        return 'Flete aparte';
      default:
        return 'Flete';
    }
  }
}
