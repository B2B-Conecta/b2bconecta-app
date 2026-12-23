import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Marcadores del detalle Web de pedido Importador (una sección visible a la vez).
enum ImporterOrderWebSection {
  tracking,
  products,
  reservation,
  payment,
  pickup,
}

/// Mapea una sección destino de notificación al marcador Importador Web.
ImporterOrderWebSection? importerOrderWebSectionForNotification(
  OrderNotificationSection? section,
) {
  if (section == null) return null;
  return switch (section) {
    OrderNotificationSection.tracking ||
    OrderNotificationSection.reservation ||
    OrderNotificationSection.incidents =>
      ImporterOrderWebSection.tracking,
    OrderNotificationSection.invoice ||
    OrderNotificationSection.payment =>
      ImporterOrderWebSection.payment,
    OrderNotificationSection.chat => null,
  };
}

/// Datos o instrucciones autorizadas para preparar el retiro / despacho.
bool importerOrderHasPickupSection(TransactionRequestModel request) {
  final label = request.pickupLabel?.trim();
  final dir = request.pickupDireccion?.trim();
  final city = request.pickupCiudad?.trim();
  final state = request.pickupEstado?.trim();
  final carrier = request.carrierCompanyNameSnapshot?.trim();
  final note = request.transporteAsignacionNota?.trim();
  final eta = request.transitEtaResumenEs?.trim();
  return (label != null && label.isNotEmpty) ||
      (dir != null && dir.isNotEmpty) ||
      (city != null && city.isNotEmpty) ||
      (state != null && state.isNotEmpty) ||
      (carrier != null && carrier.isNotEmpty) ||
      (note != null && note.isNotEmpty) ||
      (eta != null && eta.isNotEmpty);
}
