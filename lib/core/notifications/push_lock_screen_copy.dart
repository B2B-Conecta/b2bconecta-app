/// Texto visible en la pantalla bloqueada. El detalle queda en el centro de avisos.
abstract final class PushLockScreenCopy {
  static const brand = 'B2B Conecta';
  static const orderAlert = 'Tienes un aviso de Administración.';
  static const messageReminder = 'Tienes mensajes pendientes.';

  static bool usesGeneric(String type) {
    final value = type.trim();
    return value == 'alerta_pedido' || value == 'recordatorio_mensaje';
  }

  static String titleFor(String type, String fallback) {
    return usesGeneric(type) ? brand : fallback;
  }

  static String bodyFor(String type, String fallback) {
    final value = type.trim();
    if (value == 'alerta_pedido') return orderAlert;
    if (value == 'recordatorio_mensaje') return messageReminder;
    return fallback;
  }
}
