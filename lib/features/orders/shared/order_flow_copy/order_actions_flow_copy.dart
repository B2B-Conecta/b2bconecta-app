/// Recepción, cancelación, cantidad, tránsito y bloqueos de avance.
abstract final class OrderActionsFlowCopy {
  // —— Recepción (aliado) ——

  static const recepcionTitulo = '¿Recibió la mercancía?';
  static const recepcionTituloMulti = 'Recepción por entrega';
  static const recepcionIntro =
      'Confirme solo la entrega física cuando el pedido llegue a su taller. '
      'El cobro lo concilia B2B Conecta por separado.';
  static const recepcionIntroMulti =
      'Confirme cada entrega elegible por separado. '
      'El cobro no se confirma automáticamente con la recepción.';
  static const recepcionBoton = 'Confirmar recepción';
  static const recepcionBotonTaller = 'Confirmar en mi taller';

  // —— Cancelación ——

  static const cancelarPedidoTitulo = 'Cancelar pedido';
  static const aliadoCancelarIntro =
      'Puede cancelar mientras B2B Conecta no haya adjuntado su factura. '
      'Indique el motivo; después podrá valorar el servicio.';
  static const importadorCancelarTitulo = 'Cancelar pedido (proveedor)';
  static String importadorCancelarIntro(String productName) =>
      'El pedido de «$productName» se cerrará y se notificará a la tienda minorista y a B2B Conecta. '
      'Indique el motivo; después podrá valorar a la tienda minorista.';
  static const cancelarMotivoLabel = 'Motivo de la cancelación';
  static const cancelarMotivoObligatorio = 'Motivo (obligatorio)';
  static const cancelarConfirmar = 'Confirmar cancelación';
  static const cancelarVolver = 'Volver';

  static const aliadoNoCancelaFactura =
      'No puede cancelar: B2B Conecta ya envió su factura.';
  static const aliadoNoCancelaCantidad =
      'Responda primero a la propuesta de cantidad de B2B.';

  // —— Ajuste de cantidad ——

  static const qtyTitulo = 'Cambio de cantidad propuesto';
  static String qtyCuerpo(int solicitada, int? ofrecida) =>
      'Usted pidió $solicitada uds.; B2B puede enviar ${ofrecida ?? '—'} uds.';
  static const qtyNotaPrefijo = 'Nota de B2B:';
  static const qtyAceptar = 'Aceptar cantidad';
  static const qtyRechazar = 'Rechazar propuesta';
  static const bloqueoQtyPendiente =
      'Espere la respuesta de la tienda minorista sobre la cantidad antes de avanzar el pedido.';

  // —— Tiempo de llegada ——

  static const transitEtaTitulo = 'Tiempo de llegada';
  static const transitEtaIntro =
      'Indique en cuántos días y horas llega el pedido al taller. '
      'La tienda ve este plazo en el seguimiento.';
  static const transitEtaDias = 'Días';
  static const transitEtaHoras = 'Horas';
  static const transitEtaErrorCero =
      'Indique al menos un día o una hora mayor que cero.';
  static const transitEtaConfirmar = 'Guardar y marcar en tránsito';

  // —— Valoración ——

  static const valorarTrasCancelacion = 'Valorar tras la cancelación';
  static const valorarCancelacionSubtitulo =
      'Su motivo quedó registrado. Califique el servicio de B2B Conecta; puede ampliar el comentario.';
  static const valorarServicioTitulo = 'Califique cada aspecto del servicio';
  static const valorarServicioSubtitulo =
      'Deslice cada categoría (1 = Muy mal … 5 = Excelente). '
      'El promedio define la valoración general.';
  static const valoracionEsteImportador = 'Valoración de este almacén';
  static const valoracionEstePedido = 'Valoración de este pedido';

  static const pedidoCanceladoPorImportador = 'Pedido cancelado por B2B';
  static const pagoPendienteBanner =
      'Pedido entregado con pago pendiente. Complete el comprobante o espere '
      'la aprobación de B2B Conecta.';
  static const valorarImportadorTitulo = 'Valorar a B2B Conecta';
  static const valorarAliadoTitulo = 'Valorar a la tienda minorista';
  static const valorarImportadorIntro =
      'Califique cada aspecto del servicio. El promedio es la valoración general.';
  static const valorarAliadoIntro =
      'Califique la experiencia con la tienda minorista en este pedido.';
  static const valorarComentarioOpcional =
      'Puede añadir un comentario opcional.';
  static String valorarImportadoresPendientes(int n) =>
      'Valorar almacenes ($n pendientes)';

  static const pedidoCanceladoValorar =
      'Pedido cancelado. Puede valorar a B2B Conecta.';
  static const valorarPendienteCarrito =
      'Valore cada almacén en su pestaña dentro de este pedido.';

  // —— Carrito multi-importador ——

  static const carritoMultiPagoIntro =
      'B2B Conecta emite la factura de cada almacén y usted paga por separado.';
  static const carritoMultiAvanceDistinto = 'Avance distinto por almacén';
  static String carritoChatImportador(String? nombre) =>
      nombre != null ? 'Mensajes con $nombre' : 'Mensajes de este almacén';
}
