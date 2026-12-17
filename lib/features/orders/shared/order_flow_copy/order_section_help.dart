/// Textos de ayuda (icono ℹ️) en fichas y secciones de pedido.
abstract final class OrderSectionHelp {
  static const aliadoKycCredit =
      'Use este expediente para evaluar solicitudes de crédito B2B con la tienda minorista.';
  static const aliadoCancelPending =
      'Puede cancelar mientras B2B Conecta no haya enviado su factura. Motivo obligatorio.';
  static const adminAnularPedido =
      'Cierra el pedido en curso (todas las partidas activas del mismo carrito); '
      'requiere motivo. El inventario puede revertirse.';
  static const carritoMaestroAliado =
      'Un solo pedido en B2B Conecta: destino y productos compartidos. '
      'Elija un almacén abajo para ver envío, factura y pago.';
  static const chatPedido =
      'B2B Conecta intermedia por canales privados (minorista o mayorista). '
      'Pueden enviarse fotos o video. Tras la recepción el chat sigue 7 días. '
      'Cada mensaje avisa solo a la parte del canal.';
  static const pagoAliadoMetodo =
      'Por defecto el cobro es contra entrega. Revise la factura de B2B Conecta; '
      'si le piden anticipado, elija método y adjunte comprobante.';
  static const pagoAliadoContraEntrega =
      'Pago contra entrega (default): revise la factura o confirmación de B2B Conecta y '
      'abone al recibir. B2B valida el cobro; no verá condiciones internas del proveedor.';
  static const pagoAliadoArchivo =
      'Documentación archivada · solo consulta.';
  static const adminPreTransit =
      'B2B Conecta marca el avance del fulfillment. La factura la adjunta el proveedor; '
      'Admin la envía a la tienda como factura B2B. Cobro al minorista por defecto: '
      'contra entrega; confírmelo al completar la entrega.';
  static const evidenciaPedido =
      'Archivos del pedido (conservados al cerrar). Abrir con enlace temporal.';
  static const cicloEnvioPago =
      'El comprobante y su aprobación quedan en el expediente de pago de la tienda minorista; '
      'no forman parte del cronograma de envío.';
  static const puntoRecoleccion =
      'Dirección donde se retira la mercancía del almacén. '
      'Se confirma cuando el pedido está listo y Administración asignó el transporte.';
}
