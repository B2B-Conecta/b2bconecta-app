import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';

/// Marcadores del detalle Web de pedido Aliado (una sección visible a la vez).
enum AliadoOrderWebSection {
  tracking,
  products,
  payment,
  delivery,
}

/// Mapea una sección destino de notificación al marcador Aliado Web.
AliadoOrderWebSection? aliadoOrderWebSectionForNotification(
  OrderNotificationSection? section,
) {
  if (section == null) return null;
  return switch (section) {
    OrderNotificationSection.tracking ||
    OrderNotificationSection.reservation ||
    OrderNotificationSection.incidents =>
      AliadoOrderWebSection.tracking,
    OrderNotificationSection.invoice ||
    OrderNotificationSection.payment =>
      AliadoOrderWebSection.payment,
    OrderNotificationSection.chat => null,
  };
}
