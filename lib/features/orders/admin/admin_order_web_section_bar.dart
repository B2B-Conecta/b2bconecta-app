import 'package:flutter/material.dart';

import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_web_section_bar.dart';

/// Secciones del detalle de pedido en Admin Web (una sección visible a la vez).
enum AdminOrderWebSection {
  tracking,
  products,
  reservation,
  documentsAndPayments,
  transport,
  closing,
}

/// Mapea una sección destino de notificación al marcador de Admin Web.
AdminOrderWebSection? adminOrderWebSectionForNotification(
  OrderNotificationSection? section,
) {
  if (section == null) return null;
  return switch (section) {
    OrderNotificationSection.tracking => AdminOrderWebSection.tracking,
    OrderNotificationSection.reservation => AdminOrderWebSection.reservation,
    OrderNotificationSection.invoice ||
    OrderNotificationSection.payment =>
      AdminOrderWebSection.documentsAndPayments,
    OrderNotificationSection.incidents => AdminOrderWebSection.closing,
    OrderNotificationSection.chat => null,
  };
}

class AdminOrderWebSectionMeta {
  const AdminOrderWebSectionMeta({
    required this.section,
    required this.label,
    required this.icon,
    this.badge,
  });

  final AdminOrderWebSection section;
  final String label;
  final LucideGlyph icon;
  final String? badge;
}

/// Barra horizontal de marcadores para el detalle de pedido en Admin Web.
/// En Web angosto permite desplazarse horizontalmente sin recortar etiquetas.
class AdminOrderWebSectionBar extends StatelessWidget {
  const AdminOrderWebSectionBar({
    super.key,
    required this.selected,
    required this.items,
    required this.onSelected,
  });

  final AdminOrderWebSection selected;
  final List<AdminOrderWebSectionMeta> items;
  final ValueChanged<AdminOrderWebSection> onSelected;

  @override
  Widget build(BuildContext context) {
    return OrderWebSectionBar<AdminOrderWebSection>(
      selected: selected,
      items: [
        for (final item in items)
          OrderWebSectionMeta<AdminOrderWebSection>(
            section: item.section,
            label: item.label,
            icon: item.icon,
            badge: item.badge,
          ),
      ],
      onSelected: onSelected,
      scrollViewKey: const ValueKey('admin-order-web-section-scroll'),
      itemKeyPrefix: 'admin-order-web-tab',
    );
  }
}
