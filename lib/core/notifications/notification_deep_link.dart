import 'package:motolink_pro_app/features/direct_admin/direct_admin_chat.dart';
import 'package:motolink_pro_app/features/catalog/store_supplier_chat.dart';
import 'package:motolink_pro_app/features/admin/admin_users_hub_section.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';

/// Navegación al tocar una notificación (in-app o push del sistema).
void navigateFromNotificationPayload({
  required AppHomeRole homeRole,
  required String type,
  String? relatedId,
  String? title,
}) {
  MainShellTabController.setPendingOpenOrderChat(false);
  MainShellTabController.setPendingNotificationRelatedId(relatedId);
  MainShellTabController.setPendingNotificationType(type);
  final t0 = type.trim();

  if (t0 == 'admin_directo') {
    openDirectNotification((relatedId ?? '').trim());
    return;
  }
  if (t0 == 'soporte') {
    MainShellTabController.setPendingSupportTicketId(relatedId);
    switch (homeRole) {
      case AppHomeRole.administrador:
        MainShellTabController.navigateToAdminSupportForNotification();
        return;
      case AppHomeRole.aliado:
      case AppHomeRole.importador:
        MainShellTabController.navigateToSupportForNotification();
        return;
    }
  }
  if (t0 == 'kyc' || t0 == 'entrepreneur') {
    switch (homeRole) {
      case AppHomeRole.administrador:
        final userId = (relatedId ?? '').trim();
        MainShellTabController.setPendingKycProfileId(
          userId.isEmpty ? null : userId,
        );
        MainShellTabController.navigateToAdminUsers(
          section: AdminUsersHubSection.cuentas,
          userId: userId.isEmpty ? null : userId,
          pendingReviewOnly: true,
        );
        return;
      case AppHomeRole.aliado:
      case AppHomeRole.importador:
        MainShellTabController.navigateToProfileKycDocumentation();
        return;
    }
  }
  if (t0 == 'credito' && homeRole == AppHomeRole.administrador) {
    MainShellTabController.navigateToAdminActivosForNotification();
    return;
  }
  if (t0 == 'supervision' && homeRole == AppHomeRole.administrador) {
    MainShellTabController.navigateToAdminActivosForNotification();
    return;
  }
  if (t0 == 'actividad') {
    final related = (relatedId ?? '').trim();
    if (related == 'registro') {
      if (homeRole == AppHomeRole.administrador) {
        MainShellTabController.navigateToAdminUsers(
          section: AdminUsersHubSection.cuentas,
          pendingReviewOnly: true,
        );
        return;
      }
      MainShellTabController.navigateToProfileKycDocumentation();
      return;
    }
    // Nuevo registro / ficha de usuario: related_id = userId (UUID).
    if (homeRole == AppHomeRole.administrador &&
        related.isNotEmpty &&
        related != 'registro' &&
        related.contains('-')) {
      MainShellTabController.navigateToAdminUsers(
        section: AdminUsersHubSection.cuentas,
        userId: related,
        pendingReviewOnly: true,
      );
      return;
    }
    MainShellTabController.navigateToHomeTab();
    return;
  }
  if (t0 == 'alerta_pedido') {
    switch (homeRole) {
      case AppHomeRole.aliado:
      case AppHomeRole.importador:
        MainShellTabController.navigateToPedidosForNotification();
        return;
      case AppHomeRole.administrador:
        MainShellTabController.navigateToAdminActivosForNotification();
        return;
    }
  }
  if (t0 == 'recordatorio_mensaje') {
    final raw = (relatedId ?? '').trim();
    if (raw.startsWith('pedido:')) {
      final orderId = raw.substring('pedido:'.length).trim();
      MainShellTabController.setPendingNotificationRelatedId(orderId);
      MainShellTabController.setPendingOpenOrderChat(true);
      MainShellTabController.navigateToPedidosForNotification();
      return;
    }
    if (raw.startsWith('directo:')) {
      openDirectNotification(raw.substring('directo:'.length).trim());
      return;
    }
    if (raw.startsWith('consulta:')) {
      openStoreSupplierChat(raw.substring('consulta:'.length).trim());
      return;
    }
    MainShellTabController.setPendingNotificationRelatedId(null);
    MainShellTabController.setPendingOpenOrderChat(false);
    MainShellTabController.openPendingMessagesInbox();
    return;
  }
  if (t0 == 'mensaje_directo') {
    final threadId = (relatedId ?? '').trim();
    if (threadId.isNotEmpty &&
        (homeRole == AppHomeRole.aliado ||
            homeRole == AppHomeRole.importador)) {
      openStoreSupplierChat(threadId);
    }
    return;
  }
  if (t0 == 'mensaje') {
    switch (homeRole) {
      case AppHomeRole.aliado:
      case AppHomeRole.importador:
        MainShellTabController.setPendingOpenOrderChat(true);
        MainShellTabController.navigateToPedidosForNotification();
        return;
      case AppHomeRole.administrador:
        MainShellTabController.navigateToAdminActivosForNotification();
        return;
    }
  }
  if (t0 == 'comision') {
    MainShellTabController.setPendingCommissionSettlementId(relatedId);
    switch (homeRole) {
      case AppHomeRole.administrador:
        MainShellTabController.navigateToAdminComisionesForNotification();
        return;
      case AppHomeRole.importador:
        MainShellTabController
            .navigateToImporterCommissionSettlementsForNotification();
        return;
      case AppHomeRole.aliado:
        return;
    }
  }
  if (t0 == 'catalogo' && homeRole == AppHomeRole.aliado) {
    MainShellTabController.navigateToAliadoCatalog();
    return;
  }
  if ((t0 == 'reputacion' || t0 == 'valoracion') &&
      homeRole == AppHomeRole.importador) {
    MainShellTabController.navigateToReputationTab();
    return;
  }
  if (t0 == 'promocion' || t0 == 'inventario') {
    switch (homeRole) {
      case AppHomeRole.importador:
        if (t0 == 'inventario') {
          MainShellTabController.navigateToImporterInventoryForNotification();
        } else {
          MainShellTabController.navigateToImporterHomeForNotification();
        }
        return;
      case AppHomeRole.aliado:
        MainShellTabController.navigateToHomeTab();
        return;
      case AppHomeRole.administrador:
        return;
    }
  }
  if (t0 == 'morosidad') {
    switch (homeRole) {
      case AppHomeRole.aliado:
        MainShellTabController.navigateToPedidosForNotification();
        return;
      case AppHomeRole.importador:
        MainShellTabController.setPendingImporterPedidosPreferCerradosFilter();
        MainShellTabController.navigateToPedidosForNotification();
        return;
      case AppHomeRole.administrador:
        MainShellTabController.navigateToAdminCerradosForNotification();
        return;
    }
  }
  if (t0 == 'envio') {
    switch (homeRole) {
      case AppHomeRole.aliado:
        MainShellTabController.navigateToPedidosForNotification();
        return;
      case AppHomeRole.importador:
        MainShellTabController.setImporterPedidosPreferNuevosFilter(true);
        MainShellTabController.navigateToPedidosForNotification();
        return;
      case AppHomeRole.administrador:
        MainShellTabController.navigateToAdminActivosForNotification();
        return;
    }
  }
  if (t0 == 'pedido') {
    switch (homeRole) {
      case AppHomeRole.aliado:
      case AppHomeRole.importador:
        MainShellTabController.navigateToPedidosForNotification();
        return;
      case AppHomeRole.administrador:
        MainShellTabController.navigateToAdminPedidosPendingConfirmation();
        return;
    }
  }
  if (t0 == 'pago') {
    switch (homeRole) {
      case AppHomeRole.aliado:
        MainShellTabController.navigateToPedidosForNotification();
        return;
      case AppHomeRole.importador:
        MainShellTabController.setImporterPedidosPreferEnProcesoFilter();
        MainShellTabController.navigateToPedidosForNotification();
        return;
      case AppHomeRole.administrador:
        MainShellTabController.navigateToAdminPedidosPendingConfirmation();
        return;
    }
  }

  final legacyOrderAsActive = homeRole == AppHomeRole.administrador &&
      t0 == 'envio' &&
      (title?.trim() == 'Nueva solicitud por validar');
  if (homeRole == AppHomeRole.administrador &&
      (t0 == 'validacion' || legacyOrderAsActive)) {
    MainShellTabController.navigateToAdminPedidosPendingConfirmation();
    return;
  }

  switch (homeRole) {
    case AppHomeRole.administrador:
      MainShellTabController.navigateToAdminActivosForNotification();
      return;
    case AppHomeRole.aliado:
      MainShellTabController.navigateToPedidosForNotification();
      return;
    case AppHomeRole.importador:
      MainShellTabController.navigateToPedidosForNotification();
      return;
  }
}
