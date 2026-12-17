import 'package:motolink_pro_app/app/config/brand_copy.dart';

/// Términos unificados en pedidos.
/// Cara minorista: intermediación = [BrandCopy.name] / «B2B»; almacén = Almacén [Estado].
abstract final class OrderVocab {
  static const importador = 'importador';
  static const aliado = 'aliado';
  static const transportista = 'transportista';

  /// Marca corta en chips/estados del minorista.
  static const b2bShort = 'B2B';

  /// Marca completa en avisos del minorista.
  static const b2b = BrandCopy.name;

  /// Factura que adjunta el proveedor (panel mayorista / Admin).
  static const facturaImportador = 'Factura del proveedor';
  /// Factura vista por el minorista (intermediada).
  static const facturaB2b = 'Factura de $b2b';
  static const facturaFlete = 'Factura del flete';
  static const comprobantePago = 'Comprobante de pago';

  static const seccionPagoFactura = 'Pago y factura';
  static const seccionPagoFlete = 'Pago del flete';
  static const seccionChat = 'Mensajes del pedido';

  static const carrito = 'carrito';
  static const pedido = 'pedido';

  static const chipPagoPendiente = 'Pago pendiente';

  static const aliadoConsultarB2b = 'Consultar a $b2bShort';
  static const aliadoEsperandoB2b = 'Esperando a $b2bShort';
  static const aliadoEsperandoConfirmacionB2b =
      'Esperando la confirmación de $b2bShort.';
  static const aliadoEsperaFacturaB2b =
      '$b2b aún no envía su factura. Podrás registrar el pago cuando esté disponible.';
  static const aliadoImporteB2b = 'Importe a $b2b';
}
