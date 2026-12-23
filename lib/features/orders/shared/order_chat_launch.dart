import 'order_detail_layout.dart';
import 'package:flutter/material.dart';
import '../../../core/data/supabase_service.dart';

import 'package:motolink_pro_app/app/app_scaffold_messenger.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/notifications/notification_provider.dart';
import 'package:motolink_pro_app/core/notifications/notification_related_order_match.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/aliado_order_grouping.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_conversation_view.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_access.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_thread.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_widget.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/order_motolink_thread_section.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_message_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'mobile_chat_widgets.dart';
import 'mobile_order_action_widgets.dart';

export 'package:motolink_pro_app/features/orders/shared/order_chat_access.dart';
export 'package:motolink_pro_app/features/orders/shared/order_chat_widget.dart'
    show OrderChatWidget, OrderFloatingChat;

/// Rutas del chat, para cerrarlas según cómo se presentaron.
const orderChatInboxRouteName = 'b2b-order-chat-inbox';
const orderChatConversationRouteName = 'b2b-order-chat-conversation';
const orderChatPageRouteName = 'b2b-order-chat-page';

/// Cómo se mostró la conversación al pulsar «Ver pedido».
enum OrderChatPresentation { embedded, page, floating }

const orderChatUnavailableMessage = 'Este pedido ya no está disponible.';
const orderChatNoAccessMessage = 'No tienes acceso a este pedido.';

/// Identificador real del hilo. Un grupo usa el carrito cuando el panel
/// abre la ficha agrupada; el minorista selecciona la línea del hilo.
String orderChatDestinationId({
  required AppHomeRole role,
  required TransactionRequestModel order,
  required List<String> requestIds,
  bool preferLineId = false,
}) {
  final checkout = order.checkoutGroupId?.trim().isNotEmpty == true
      ? order.checkoutGroupId!.trim()
      : (order.originalCheckoutGroupId?.trim() ?? '');
  if (!preferLineId &&
      role == AppHomeRole.administrador &&
      requestIds.length > 1 &&
      checkout.isNotEmpty) {
    return checkout;
  }
  final id = order.id.trim();
  if (id.isNotEmpty) return id;
  return requestIds
      .map((value) => value.trim())
      .firstWhere((value) => value.isNotEmpty, orElse: () => '');
}

bool orderChatVisibleToRole({
  required TransactionRequestModel order,
  required AppHomeRole role,
  required String? userId,
}) {
  final uid = userId?.trim() ?? '';
  if (uid.isEmpty) return false;
  return switch (role) {
    AppHomeRole.administrador => true,
    AppHomeRole.aliado => order.aliadoId.trim() == uid,
    AppHomeRole.importador => order.ownerId.trim() == uid,
  };
}

void showOrderChatNotice(String message) {
  final messenger = scaffoldMessengerKey.currentState;
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

bool _isOrderChatSurface(Route<dynamic> route) {
  final name = route.settings.name;
  return name == orderChatInboxRouteName ||
      name == orderChatConversationRouteName ||
      name == orderChatPageRouteName;
}

/// Cierra el chat según su presentación, sin un número fijo de pops.
void dismissOrderChatPresentation({
  required NavigatorState navigator,
  required OrderChatPresentation presentation,
  required bool returnToSourceOrder,
}) {
  if (presentation == OrderChatPresentation.floating ||
      OrderFloatingChat.isOpen) {
    OrderFloatingChat.close();
  }
  if (returnToSourceOrder) {
    if (presentation == OrderChatPresentation.page) {
      navigator.popUntil(
        (route) => route.settings.name != orderChatPageRouteName,
      );
    }
    return;
  }
  navigator.popUntil((route) => !_isOrderChatSurface(route));
}

Future<TransactionRequestModel?> _fetchLinkedOrder(
  OrderChatThread thread,
) async {
  final ids = <String>{
    thread.primaryRequestId.trim(),
    ...thread.requestIds.map((id) => id.trim()),
  }..removeWhere((id) => id.isEmpty);
  Object? lastError;
  for (final id in ids) {
    try {
      final row = await SupabaseService.fetchTransactionRequestById(id);
      if (row != null) return row;
    } catch (error) {
      lastError = error;
    }
  }
  if (lastError != null) throw lastError;
  return null;
}

bool _looksLikeAccessDenied(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains('permission') ||
      text.contains('42501') ||
      text.contains('not authorized') ||
      text.contains('row-level security') ||
      text.contains('rls');
}

/// Abre el pedido del hilo en el panel del rol activo.
Future<void> openLinkedOrderFromChat({
  required BuildContext context,
  required AppHomeRole role,
  required OrderChatThread thread,
  required OrderChatPresentation presentation,
  bool returnToSourceOrder = false,
  NavigatorState? navigator,
}) async {
  final host = navigator ?? Navigator.of(context);
  if (returnToSourceOrder) {
    dismissOrderChatPresentation(
      navigator: host,
      presentation: presentation,
      returnToSourceOrder: true,
    );
    return;
  }
  if (thread.requestIds.every((id) => id.trim().isEmpty) &&
      thread.primaryRequestId.trim().isEmpty) {
    return;
  }

  TransactionRequestModel? order;
  try {
    order = await _fetchLinkedOrder(thread);
  } catch (error) {
    showOrderChatNotice(
      _looksLikeAccessDenied(error)
          ? orderChatNoAccessMessage
          : orderChatUnavailableMessage,
    );
    return;
  }
  if (order == null) {
    showOrderChatNotice(orderChatUnavailableMessage);
    return;
  }
  if (!orderChatVisibleToRole(
    order: order,
    role: role,
    userId: SupabaseService.currentUserId,
  )) {
    showOrderChatNotice(orderChatNoAccessMessage);
    return;
  }

  final relatedId = orderChatDestinationId(
    role: role,
    order: order,
    requestIds: thread.requestIds,
    preferLineId: role == AppHomeRole.administrador &&
        thread.counterpartRole == 'importador',
  );
  if (relatedId.isEmpty) {
    showOrderChatNotice(orderChatUnavailableMessage);
    return;
  }

  dismissOrderChatPresentation(
    navigator: host,
    presentation: presentation,
    returnToSourceOrder: false,
  );
  MainShellTabController.navigateToOrderFromChat(
    relatedId: relatedId,
    admin: role == AppHomeRole.administrador,
  );
}

/// Flags de respuesta del hilo, alineados a Pedidos.
({bool aliado, bool admin, bool importador}) orderChatInboxReplyFlags({
  required AppHomeRole role,
  required OrderChatThread thread,
}) {
  return (
    aliado: role == AppHomeRole.aliado && thread.canReply,
    admin: role == AppHomeRole.administrador,
    importador: role == AppHomeRole.importador && thread.canReply,
  );
}

String orderChatTitleForLines(
  List<TransactionRequestModel> lines, {
  String? counterpart,
  AppHomeRole viewerRole = AppHomeRole.administrador,
}) {
  if (lines.isNotEmpty) {
    final ref = OrderListEntry(lines, viewerRole: viewerRole).reference;
    return 'Chat Pedido $ref';
  }
  final name = counterpart?.trim();
  if (name != null && name.isNotEmpty) return 'Chat · $name';
  return 'Chat del pedido';
}

bool _preferFloatingChat(BuildContext context) {
  return MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
}

/// Abre el hilo existente desde la bandeja, con los mismos permisos que Pedidos.
void openOrderChatFromInbox({
  required BuildContext context,
  required AppHomeRole role,
  required OrderChatThread thread,
  VoidCallback? onThreadChanged,
}) {
  final ids = thread.requestIds;
  final merged = ids.length > 1 ? ids : null;
  final title = orderChatTitleForLines(
    thread.lines,
    counterpart: thread.counterpartName,
    viewerRole: role,
  );
  final flags = orderChatInboxReplyFlags(role: role, thread: thread);
  showOrderChatSheet(
    context: context,
    transactionRequestId: thread.primaryRequestId,
    mergedThreadRequestIds: merged,
    orderLines: thread.lines,
    initialAdminAudience: thread.audience,
    initialSupplierId:
        thread.counterpartRole == 'importador' ? thread.counterpartId : null,
    allowReplyAsAliado: flags.aliado,
    allowReplyAsAdmin: flags.admin,
    allowReplyAsImportador: flags.importador,
    deliveryGrace: thread.inDeliveryGrace,
    title: title,
    onThreadChanged: onThreadChanged,
    openedFromOrderDetail: false,
    viewerRole: role,
  );
}

AppHomeRole _chatViewerRole({
  required bool allowReplyAsAliado,
  required bool allowReplyAsAdmin,
  required bool allowReplyAsImportador,
  required List<TransactionRequestModel> orderLines,
  AppHomeRole? viewerRole,
}) {
  if (viewerRole != null) return viewerRole;
  if (allowReplyAsAdmin && !allowReplyAsAliado && !allowReplyAsImportador) {
    return AppHomeRole.administrador;
  }
  if (allowReplyAsAliado) return AppHomeRole.aliado;
  if (allowReplyAsImportador) return AppHomeRole.importador;
  if (allowReplyAsAdmin) return AppHomeRole.administrador;
  return SupabaseService.currentUserId == orderLines.firstOrNull?.aliadoId
      ? AppHomeRole.aliado
      : AppHomeRole.importador;
}

Future<void> showOrderChatSheet({
  required BuildContext context,
  required String transactionRequestId,
  List<String>? mergedThreadRequestIds,
  List<TransactionRequestModel> orderLines = const [],
  List<List<TransactionRequestModel>>? supplierThreads,
  int initialSupplierIndex = 0,
  String? initialAdminAudience,
  String? initialSupplierId,
  required bool allowReplyAsAliado,
  required bool allowReplyAsAdmin,
  bool allowReplyAsImportador = false,
  bool deliveryGrace = false,
  String title = 'Chat del pedido',
  VoidCallback? onThreadChanged,
  bool openedFromOrderDetail = true,
  AppHomeRole? viewerRole,
  Future<List<TransactionRequestMessageModel>> Function(
    List<String> requestIds,
    String? audience,
  )? messageLoader,
  Future<List<TransactionRequestModel>> Function(
    String transactionRequestId,
  )? siblingLinesLoader,
}) {
  final resolvedTitle =
      orderLines.isNotEmpty ? orderChatTitleForLines(orderLines) : title;
  final role = _chatViewerRole(
    allowReplyAsAliado: allowReplyAsAliado,
    allowReplyAsAdmin: allowReplyAsAdmin,
    allowReplyAsImportador: allowReplyAsImportador,
    orderLines: orderLines,
    viewerRole: viewerRole,
  );
  final thread = orderChatThreadsFromOrders(orderLines, role: role).firstOrNull;
  final adminRow = role == AppHomeRole.administrador
      ? adminOrderChatRowForLines(orderLines)
      : null;
  final hostNavigator = Navigator.of(context);
  final canOpenLinkedOrder = thread != null &&
      thread.requestIds.any((id) => id.trim().isNotEmpty) &&
      (role == AppHomeRole.aliado ||
          role == AppHomeRole.administrador ||
          role == AppHomeRole.importador);

  void openOrderForThread(
    BuildContext sheetContext,
    OrderChatThread? activeThread,
    OrderChatPresentation presentation,
  ) {
    final target = activeThread ?? thread;
    if (target == null) {
      if (presentation == OrderChatPresentation.page) {
        Navigator.pop(sheetContext);
      } else {
        OrderFloatingChat.close();
      }
      return;
    }
    if (openedFromOrderDetail ||
        (role == AppHomeRole.importador && openedFromOrderDetail)) {
      dismissOrderChatPresentation(
        navigator: Navigator.of(sheetContext),
        presentation: presentation,
        returnToSourceOrder: true,
      );
      return;
    }
    if (role == AppHomeRole.importador) {
      dismissOrderChatPresentation(
        navigator: hostNavigator,
        presentation: presentation,
        returnToSourceOrder: false,
      );
      MainShellTabController.navigateToOrderFromChat(
        relatedId: orderChatDestinationId(
          role: role,
          order: target.lines.first,
          requestIds: target.requestIds,
        ),
        admin: false,
      );
      return;
    }
    openLinkedOrderFromChat(
      context: sheetContext,
      role: role,
      thread: target,
      presentation: presentation,
      navigator: hostNavigator,
    );
  }

  if (_preferFloatingChat(context)) {
    final showOpenOrder = canOpenLinkedOrder &&
        (role == AppHomeRole.aliado || role == AppHomeRole.administrador);
    return OrderFloatingChat.show(
      context: context,
      transactionRequestId: transactionRequestId,
      mergedThreadRequestIds: mergedThreadRequestIds,
      orderLines: orderLines,
      supplierThreads: supplierThreads ?? const [],
      initialSupplierIndex: initialSupplierIndex,
      initialAdminAudience: initialAdminAudience,
      initialSupplierId: initialSupplierId,
      allowReplyAsAliado: allowReplyAsAliado,
      allowReplyAsAdmin: allowReplyAsAdmin,
      allowReplyAsImportador: allowReplyAsImportador,
      deliveryGrace: deliveryGrace,
      title: resolvedTitle,
      onThreadChanged: onThreadChanged,
      messageLoader: messageLoader,
      siblingLinesLoader: siblingLinesLoader,
      onOpenOrder: showOpenOrder
          ? (sheetContext, activeThread) => openOrderForThread(
                sheetContext,
                activeThread,
                OrderChatPresentation.floating,
              )
          : null,
    );
  }

  final admin = role == AppHomeRole.administrador;
  if (admin && adminRow != null) {
    final initialPill = AdminChatAudiencePill.fromAudience(
          initialAdminAudience,
        ) ??
        AdminChatAudiencePill.minoristas;
    final provider = NotificationProvider.active;
    return Navigator.of(context)
        .push<void>(MaterialPageRoute(
      settings: const RouteSettings(name: orderChatPageRouteName),
      builder: (routeContext) => AdminOrderConversationView(
        orderRow: adminRow,
        initialPill: initialPill,
        initialSupplierId: initialSupplierId,
        embedded: false,
        notifications: provider,
        unreadForThread: (t) =>
            provider?.unreadMensajeCountFor(
              t.requestIds,
              audience: t.audience,
            ) ??
            0,
        logoForThread: adminOrderChatLogoForThread,
        onThreadChanged: onThreadChanged,
        messageLoader: messageLoader,
        siblingLinesLoader: siblingLinesLoader,
        onOpenOrder: (activeThread) {
          final show = openedFromOrderDetail ||
              activeThread.requestIds.any((id) => id.trim().isNotEmpty);
          if (!show) return null;
          return () => openOrderForThread(
                routeContext,
                activeThread,
                OrderChatPresentation.page,
              );
        },
      ),
    ))
        .whenComplete(() {
      NotificationProvider.active?.reload();
    });
  }

  final contextLabel =
      orderLines.any((line) => line.postventaDevolucionAt != null)
          ? 'Posventa · ${mobileOrderReference(orderLines)}'
          : 'Chat del pedido';
  final showOpenOrder = thread != null &&
      (openedFromOrderDetail ||
          role == AppHomeRole.aliado ||
          role == AppHomeRole.administrador ||
          role == AppHomeRole.importador);
  return Navigator.of(context)
      .push<void>(MaterialPageRoute(
          settings: const RouteSettings(name: orderChatPageRouteName),
          builder: (routeContext) => OrderMotolinkThreadSection(
                mobileAppBarBuilder: (actions) => MobileChatAppBar(
                    title: thread?.counterpartName ?? title,
                    subtitle: admin && thread != null ? null : contextLabel,
                    showSignatureWithSubtitle: admin,
                    showAvatar: thread != null,
                    // Minorista e importador en pedido intermediado: sin logo de la contraparte comercial.
                    logoPath: role == AppHomeRole.aliado ||
                            role == AppHomeRole.importador
                        ? null
                        : orderLines.firstOrNull?.aliadoLogoStoragePath,
                    actions: actions),
                transactionRequestId: transactionRequestId,
                mergedThreadRequestIds: mergedThreadRequestIds,
                orderLines: orderLines,
                allowReplyAsAliado: allowReplyAsAliado,
                allowReplyAsAdmin: allowReplyAsAdmin,
                allowReplyAsImportador: allowReplyAsImportador,
                deliveryGrace: deliveryGrace,
                onThreadChanged: onThreadChanged,
                messageLoader: messageLoader,
                siblingLinesLoader: siblingLinesLoader,
                suppressBuiltinTitle: true,
                expandMessages: true,
                conversationContext: thread == null
                    ? null
                    : MobileOrderChatCard(
                        thread: thread,
                        contextLabel: admin ? contextLabel : null,
                        onOpenOrder: showOpenOrder
                            ? () => openOrderForThread(
                                  routeContext,
                                  thread,
                                  OrderChatPresentation.page,
                                )
                            : null),
              )))
      .whenComplete(() {
    NotificationProvider.active?.reload();
  });
}

/// Abre el chat del pedido que coincide con el `related_id` de una notificación.
void openOrderChatForNotification({
  required BuildContext context,
  required List<TransactionRequestModel> rows,
  required String relatedId,
  required bool asAliado,
  VoidCallback? onThreadChanged,
}) {
  final line = findTransactionForNotificationRelatedId(rows, relatedId);
  if (line == null) return;
  List<TransactionRequestModel>? chunk;
  for (final cart in groupAliadoOrdersByCheckout(rows)) {
    if (!cart.any((row) => row.id == line.id)) continue;
    final chunks = groupCheckoutLinesByImportador(cart);
    final groups =
        chunks.isEmpty ? <List<TransactionRequestModel>>[cart] : chunks;
    for (final group in groups) {
      if (group.any((row) => row.id == line.id)) {
        chunk = group;
        break;
      }
    }
  }
  final lines = chunk ?? <TransactionRequestModel>[line];
  final counterpart =
      asAliado ? lines.first.displaySupplierName.trim() : 'B2B Conecta';
  showOrderChatSheet(
    context: context,
    transactionRequestId: lines.first.id,
    mergedThreadRequestIds:
        lines.length > 1 ? lines.map((row) => row.id).toList() : null,
    orderLines: lines,
    allowReplyAsAliado: asAliado && orderLinesAllowChatReply(lines),
    allowReplyAsAdmin: false,
    allowReplyAsImportador: !asAliado && orderLinesAllowChatReply(lines),
    deliveryGrace: orderLinesChatDeliveryGrace(lines),
    title: orderChatTitleForLines(
      lines,
      counterpart: counterpart,
      viewerRole: asAliado ? AppHomeRole.aliado : AppHomeRole.importador,
    ),
    onThreadChanged: onThreadChanged,
  );
}

/// Icono de chat en la ficha cerrada; no expande el pedido.
class OrderChatIconButton extends StatelessWidget {
  const OrderChatIconButton({
    super.key,
    required this.relatedOrderIds,
    required this.onOpen,
    this.showLabel = false,
    this.iconColor,
  });

  final List<String> relatedOrderIds;
  final VoidCallback onOpen;
  final bool showLabel;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final provider = NotificationProvider.active;
    final listenable = provider ?? _silent;
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final unread = provider?.unreadMensajeCountFor(relatedOrderIds) ?? 0;
        final theme = B2BThemeExtension.of(context);
        if (showLabel) {
          return IconButton(
            tooltip: 'Mensajes del pedido',
            onPressed: onOpen,
            style: IconButton.styleFrom(
              foregroundColor: theme.brand,
              minimumSize: const Size(88, 44),
              side: BorderSide(color: theme.borderStrong),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            icon: Row(mainAxisSize: MainAxisSize.min, children: [
              LucideIcon(LucideGlyph.messageCircle,
                  size: 16, color: theme.brand),
              const SizedBox(width: 6),
              Flexible(
                  child: Text(
                      OrderDesktopFrame.of(context) == null
                          ? (unread > 0 ? 'Chat ($unread)' : 'Chat')
                          : unread > 0
                              ? 'Chat del pedido ($unread)'
                              : 'Chat del pedido',
                      style: TextStyle(
                          fontSize: 13,
                          color: theme.brand,
                          fontWeight: FontWeight.w600))),
            ]),
          );
        }
        return IconButton(
          tooltip: unread > 0
              ? 'Mensajes del pedido ($unread sin leer)'
              : 'Mensajes del pedido',
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          visualDensity: VisualDensity.standard,
          onPressed: onOpen,
          icon: Badge(
            isLabelVisible: unread > 0,
            backgroundColor: Theme.of(context).colorScheme.error,
            label: Text(
              unread > 9 ? '9+' : '$unread',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: theme.surfaceCard,
              ),
            ),
            child: LucideIcon(
              LucideGlyph.messageCircle,
              color:
                  iconColor ?? (unread > 0 ? theme.brand : theme.textSecondary),
            ),
          ),
        );
      },
    );
  }
}

/// CTA compacto en la sección Mensajes (no ocupa todo el ancho).
class OrderOpenChatButton extends StatelessWidget {
  const OrderOpenChatButton({
    super.key,
    required this.relatedOrderIds,
    required this.onPressed,
    this.label,
  });

  final List<String> relatedOrderIds;
  final VoidCallback onPressed;

  /// Si viene vacío, el botón conserva el texto «Abrir chat».
  final String? label;

  @override
  Widget build(BuildContext context) {
    final provider = NotificationProvider.active;
    final listenable = provider ?? _silent;
    final theme = B2BThemeExtension.of(context);
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final unread = provider?.unreadMensajeCountFor(relatedOrderIds) ?? 0;
        return Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: onPressed,
            icon: Badge(
              isLabelVisible: unread > 0,
              backgroundColor: Theme.of(context).colorScheme.error,
              label: Text(
                unread > 9 ? '9+' : '$unread',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: theme.surfaceCard,
                ),
              ),
              child: LucideIcon(
                LucideGlyph.messageCircle,
                size: 16,
                color: theme.brand,
              ),
            ),
            label: Text(
              label ?? (unread > 0 ? 'Abrir chat ($unread)' : 'Abrir chat'),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: theme.brand,
              ),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: theme.brandContainer,
              foregroundColor: theme.brand,
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        );
      },
    );
  }
}

final ChangeNotifier _silent = ChangeNotifier();
