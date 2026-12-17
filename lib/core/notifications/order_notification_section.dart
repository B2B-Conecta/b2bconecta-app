import 'package:motolink_pro_app/features/profile/app_home_role.dart';

/// Sección destino dentro de la ficha de un pedido al abrir una notificación.
enum OrderNotificationSection {
  /// Seguimiento / estado logístico / transporte.
  tracking,

  /// Reserva y fecha de vencimiento del mayorista.
  reservation,

  /// Factura del proveedor o factura B2B al minorista.
  invoice,

  /// Comprobante o confirmación de pago / cobro.
  payment,

  /// Cierre, hitos e incidencias (entrega fallida / cobro pendiente / morosidad).
  incidents,

  /// Chat privado del pedido (con hilo exacto según contraparte).
  chat,
}

/// Tipos de notificación que pertenecen al ciclo de vida de pedidos.
///
/// Fuente única usada por la bandeja (filtro «Pedidos»), contadores y rutas.
bool isOrderLifecycleNotificationType(String type) {
  final t = type.trim().toLowerCase();
  if (t.isEmpty) return false;
  return const {
        'pedido',
        'nuevo_pedido',
        'order_created',
        'order_updated',
        'envio',
        'pago',
        'supervision',
        'validacion',
        'morosidad',
        'alerta_pedido',
        'incidencia_pedido',
        'reserva_propuesta',
        'reserva_respuesta',
        'factura_proveedor_recibida',
        'factura_proveedor_revisada',
        'pago_proveedor_revision',
        'pago_proveedor_confirmado',
        'pago_proveedor_diferencia',
        'mensaje',
        'mensaje_pedido',
        'chat_pedido',
        'recordatorio_mensaje',
      }.contains(t) ||
      t.contains('pedido') ||
      t.contains('order') ||
      t.startsWith('reserva_') ||
      t.startsWith('factura_proveedor_') ||
      t.startsWith('pago_proveedor_');
}

/// Resuelve la sección exacta del pedido que debe abrir un aviso según rol y tipo.
OrderNotificationSection? orderNotificationSectionFor({
  required AppHomeRole homeRole,
  required String type,
  String? title,
}) {
  final t = type.trim().toLowerCase();
  final lowerTitle = (title ?? '').trim().toLowerCase();

  switch (t) {
    case 'mensaje':
    case 'mensaje_pedido':
    case 'chat_pedido':
    case 'recordatorio_mensaje':
      return OrderNotificationSection.chat;

    case 'reserva_propuesta':
    case 'reserva_respuesta':
      return OrderNotificationSection.reservation;

    case 'factura_proveedor_recibida':
    case 'factura_proveedor_revisada':
      return OrderNotificationSection.invoice;

    case 'pago_proveedor_revision':
    case 'pago_proveedor_confirmado':
    case 'pago_proveedor_diferencia':
      return OrderNotificationSection.payment;

    case 'incidencia_pedido':
    case 'morosidad':
      return OrderNotificationSection.incidents;

    case 'pago':
      if (lowerTitle.contains('factura')) {
        return OrderNotificationSection.invoice;
      }
      return OrderNotificationSection.payment;

    case 'envio':
    case 'pedido':
    case 'supervision':
    case 'validacion':
    case 'alerta_pedido':
      if (lowerTitle.contains('incidencia') ||
          lowerTitle.contains('entrega fallida')) {
        return homeRole == AppHomeRole.administrador
            ? OrderNotificationSection.incidents
            : OrderNotificationSection.tracking;
      }
      if (lowerTitle.contains('factura')) {
        return OrderNotificationSection.invoice;
      }
      if (lowerTitle.contains('comprobante') || lowerTitle.contains('pago')) {
        return OrderNotificationSection.payment;
      }
      if (lowerTitle.contains('entrega física confirmada') &&
          homeRole == AppHomeRole.administrador) {
        return OrderNotificationSection.incidents;
      }
      return OrderNotificationSection.tracking;

    default:
      return null;
  }
}

/// Etiqueta legible de una sección para mensajes de respaldo.
String orderNotificationSectionLabel(OrderNotificationSection section) =>
    switch (section) {
      OrderNotificationSection.tracking => 'Seguimiento',
      OrderNotificationSection.reservation => 'Reserva',
      OrderNotificationSection.invoice => 'Factura',
      OrderNotificationSection.payment => 'Pago',
      OrderNotificationSection.incidents => 'Cierre e incidencias',
      OrderNotificationSection.chat => 'Chat privado',
    };
