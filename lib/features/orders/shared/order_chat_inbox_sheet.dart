import '../../direct_admin/direct_admin_inbox.dart';
import '../../direct_admin/direct_admin_service.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/core/layout/adaptive_admin_sheet.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/notifications/notification_provider.dart';
import 'package:motolink_pro_app/core/notifications/notifications_service.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_search.dart';
import 'package:motolink_pro_app/core/widgets/app_date_picker.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/catalog/store_supplier_chat.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_thread.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

import 'admin_order_conversation_view.dart';
import 'chat_inbox_visibility.dart';
import 'order_message_audience.dart';
import 'order_motolink_thread_section.dart';
import 'order_return_rules.dart';
import 'order_reservation_proposal.dart';
import 'orders_service.dart';
import 'transaction_request_message_model.dart';
import 'mobile_chat_widgets.dart';

/// Abre la bandeja de chats desde Pedidos. El encabezado ya no lleva el icono.
class OrderChatsEntryButton extends StatelessWidget {
  const OrderChatsEntryButton({super.key, required this.homeRole});

  final AppHomeRole homeRole;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => showOrderChatInboxSheet(
        context: context,
        homeRole: homeRole,
      ),
      icon: const LucideIcon(LucideGlyph.messageCircle, size: 18),
      label: const Text('Chats'),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.brand,
        side: const BorderSide(color: AppColors.brand),
        visualDensity: VisualDensity.compact,
        minimumSize: const Size(0, 36),
      ),
    );
  }
}

enum _ChatKind { pedidos, consultas, directos, todos }

enum _DatePreset { all, today, days7, days30, custom }

Future<void> showOrderChatInboxSheet({
  required BuildContext context,
  required AppHomeRole homeRole,
  Future<List<TransactionRequestModel>> Function()? fetchOrders,
  bool Function()? hasSession,
  bool initialUnreadOnly = false,
  OrderChatLaunchTarget? launchTarget,
}) {
  final theme = B2BThemeExtension.of(context);
  final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
  unawaited(NotificationsService.noteMessageAttention('uso'));

  if (mobile) {
    return Navigator.of(context)
        .push<void>(MaterialPageRoute(
            settings: const RouteSettings(name: orderChatInboxRouteName),
            builder: (pageContext) {
              final inbox = Scaffold(
                backgroundColor: theme.surfaceCard,
                body: OrderChatInboxSheet(
                  homeRole: homeRole,
                  fetchOrders: fetchOrders,
                  hasSession: hasSession,
                  asPage: true,
                  initialUnreadOnly:
                      initialUnreadOnly || (launchTarget?.unreadOnly ?? false),
                  launchTarget: launchTarget,
                ),
              );
              return homeRole == AppHomeRole.administrador
                  ? Theme(
                      data: withAdminButtonColors(Theme.of(pageContext),
                          mobile: true),
                      child: inbox,
                    )
                  : inbox;
            }))
        .whenComplete(() {
      NotificationProvider.active?.reload();
    });
  }

  return Navigator.of(context)
      .push<void>(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: orderChatInboxRouteName),
      builder: (_) => Scaffold(
        backgroundColor: theme.background,
        appBar: AppBar(
          title: Text(
            'Centro de Mensajes B2B',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          backgroundColor: theme.surfaceCard,
          foregroundColor: theme.textPrimary,
          elevation: 0,
          surfaceTintColor: theme.surfaceCard.withOpacity(0),
        ),
        body: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.borderSubtle),
              boxShadow: [
                BoxShadow(
                  color: theme.textPrimary.withOpacity(0.05),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: OrderChatInboxSheet(
                homeRole: homeRole,
                fetchOrders: fetchOrders,
                hasSession: hasSession,
                asPage: true,
                initialUnreadOnly:
                    initialUnreadOnly || (launchTarget?.unreadOnly ?? false),
                launchTarget: launchTarget,
              ),
            ),
          ),
        ),
      ),
    ),
  )
      .whenComplete(() {
    NotificationProvider.active?.reload();
  });
}

/// Bandeja de hilos de pedido (no incluye tickets de soporte).
class OrderChatInboxSheet extends StatefulWidget {
  const OrderChatInboxSheet({
    super.key,
    required this.homeRole,
    this.fetchOrders,
    this.hasSession,
    this.asPage = false,
    this.initialUnreadOnly = false,
    this.launchTarget,
    this.messageLoader,
    this.visibilityLoader,
    this.onPersistVisibility,
    this.directLoader,
  });

  final AppHomeRole homeRole;
  final Future<List<TransactionRequestModel>> Function()? fetchOrders;
  final bool Function()? hasSession;
  final bool asPage;
  final bool initialUnreadOnly;
  final OrderChatLaunchTarget? launchTarget;
  final Future<List<TransactionRequestMessageModel>> Function(
    List<String> requestIds,
    String? audience,
  )? messageLoader;
  final Future<ChatInboxVisibilityState> Function()? visibilityLoader;
  final Future<void> Function(
    String kind,
    String threadKey, {
    required bool hide,
  })? onPersistVisibility;
  final Future<List<ChatRow>> Function()? directLoader;

  @override
  State<OrderChatInboxSheet> createState() => _OrderChatInboxSheetState();
}

class _OrderChatInboxSheetState extends State<OrderChatInboxSheet> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _provider = NotificationProvider.active;
  final _visibilityTick = ValueNotifier<int>(0);
  OrderChatInboxFilter _filter = OrderChatInboxFilter.all;
  int _directRefresh = 0;
  _ChatKind _kind = _ChatKind.pedidos;
  _DatePreset _datePreset = _DatePreset.all;
  DateTime? _customFrom;
  DateTime? _customTo;
  List<OrderChatThread> _threads = [];
  List<AdminOrderChatRow> _adminOrderRows = [];
  List<StoreSupplierInboxItem> _consultas = [];
  Map<String, TransactionRequestMessageModel> _latest = {};
  ChatInboxVisibilityState _visibility = ChatInboxVisibilityState.empty;
  bool _showHidden = false;
  bool _loading = true;
  bool _ordersError = false;
  bool _consultasError = false;
  bool _previewError = false;
  bool _signedOut = false;
  late bool _unreadOnly;
  String? _selectedId;
  AdminChatAudiencePill _selectedOrderInitialPill =
      AdminChatAudiencePill.minoristas;
  String? _selectedOrderInitialSupplierId;
  int _orderLaunchRevision = 0;
  String? _pendingOrderRequestId;
  String? _pendingOrderAudience;
  String? _pendingDirectThreadId;
  Timer? _refreshTimer;
  Set<String> _seenMessageNotifications = {};

  bool get _hasSession =>
      widget.hasSession?.call() ?? SupabaseAccess.currentUserId != null;
  bool get _hasFilters =>
      _datePreset != _DatePreset.all ||
      _showHidden ||
      (_kind == _ChatKind.pedidos && _filter != OrderChatInboxFilter.all);
  bool get _showsDirectInbox =>
      _kind == _ChatKind.todos || _kind == _ChatKind.directos;

  bool get _isAdmin => widget.homeRole == AppHomeRole.administrador;

  bool _isOrderThreadHidden(OrderChatThread thread) => _visibility.isHidden(
        ChatInboxThreadKind.order,
        thread.inboxVisibilityKey(widget.homeRole),
      );

  bool _isConsultaHidden(StoreSupplierInboxItem item) => _visibility.isHidden(
        ChatInboxThreadKind.consultation,
        item.thread.id,
      );

  List<OrderChatThread> get _visibleOrderThreads =>
      _threads.where((t) => !_isOrderThreadHidden(t)).toList(growable: false);

  List<OrderChatThread> get _hiddenOrderThreads =>
      _threads.where(_isOrderThreadHidden).toList(growable: false);

  List<AdminOrderChatRow> get _visibleAdminOrderRows =>
      _isAdmin ? adminOrderChatRowsFromThreads(_visibleOrderThreads) : const [];

  List<AdminOrderChatRow> get _hiddenAdminOrderRows =>
      _isAdmin ? adminOrderChatRowsFromThreads(_hiddenOrderThreads) : const [];

  List<StoreSupplierInboxItem> get _visibleConsultas =>
      _consultas.where((i) => !_isConsultaHidden(i)).toList(growable: false);

  List<StoreSupplierInboxItem> get _hiddenConsultas =>
      _consultas.where(_isConsultaHidden).toList(growable: false);

  Future<ChatInboxVisibilityState?> _loadVisibility() async {
    try {
      if (widget.visibilityLoader != null) {
        return await widget.visibilityLoader!();
      }
      return await ChatInboxVisibilityService.fetchForCurrentUser();
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistVisibility(
    String kind,
    String threadKey, {
    required bool hide,
  }) async {
    if (widget.onPersistVisibility != null) {
      await widget.onPersistVisibility!(kind, threadKey, hide: hide);
      return;
    }
    if (hide) {
      await ChatInboxVisibilityService.hide(kind: kind, threadKey: threadKey);
    } else {
      await ChatInboxVisibilityService.restore(
        kind: kind,
        threadKey: threadKey,
      );
    }
  }

  Future<bool> _toggleConversationVisibility({
    required BuildContext actionContext,
    required String kind,
    required String threadKey,
    required String label,
    required bool embedded,
    String? adminOrderKey,
  }) async {
    final currentlyHidden = _visibility.isHidden(kind, threadKey);
    if (!currentlyHidden) {
      final confirmed = await confirmHideConversationFromInbox(
        actionContext,
        conversationLabel: label,
        isOrderThread: kind == ChatInboxThreadKind.order,
      );
      if (!confirmed || !mounted) return false;
    }
    try {
      await _persistVisibility(kind, threadKey, hide: !currentlyHidden);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo actualizar la visibilidad del chat.'),
          ),
        );
      }
      return false;
    }
    if (!mounted) return true;
    final nextVisibility = currentlyHidden
        ? _visibility.withRestored(kind, threadKey)
        : _visibility.withHidden(kind, threadKey);
    var shouldClearSelection = false;
    var shouldPopPage = false;

    if (kind == ChatInboxThreadKind.order && _isAdmin && adminOrderKey != null) {
      final rowsInCurrentView = _showHidden
          ? adminOrderChatRowsFromThreads(
              _threads
                  .where((t) => nextVisibility.isHidden(
                        ChatInboxThreadKind.order,
                        t.inboxVisibilityKey(widget.homeRole),
                      ))
                  .toList(),
            )
          : adminOrderChatRowsFromThreads(
              _threads
                  .where((t) => !nextVisibility.isHidden(
                        ChatInboxThreadKind.order,
                        t.inboxVisibilityKey(widget.homeRole),
                      ))
                  .toList(),
            );
      final stillInCurrentView =
          rowsInCurrentView.any((r) => r.orderKey == adminOrderKey);
      shouldClearSelection = !stillInCurrentView;
      shouldPopPage = !embedded && !stillInCurrentView;
    } else {
      shouldClearSelection = true;
      shouldPopPage = !embedded;
    }

    setState(() {
      _visibility = nextVisibility;
      if (shouldClearSelection && embedded) {
        _selectedId = null;
      }
    });
    _visibilityTick.value++;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          currentlyHidden
              ? 'Conversación restaurada en tu bandeja.'
              : 'Conversación quitada de tu bandeja.',
        ),
      ),
    );
    if (shouldPopPage && actionContext.mounted) {
      Navigator.of(actionContext).maybePop();
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    final target = widget.launchTarget;
    _unreadOnly = widget.initialUnreadOnly || (target?.unreadOnly ?? false);
    if (_isAdmin && target != null) {
      final directId = target.directThreadId?.trim();
      final orderId = target.orderRequestId?.trim();
      if (directId != null && directId.isNotEmpty) {
        _kind = _ChatKind.directos;
        _pendingDirectThreadId = directId;
      } else if (orderId != null && orderId.isNotEmpty) {
        _kind = _ChatKind.pedidos;
        _pendingOrderRequestId = orderId;
        _pendingOrderAudience = target.adminAudience?.trim();
      }
    }
    _seenMessageNotifications = _messageNotificationIds();
    _provider?.addListener(_onNotifications);
    _load();
  }

  @override
  void dispose() {
    _provider?.removeListener(_onNotifications);
    _refreshTimer?.cancel();
    _visibilityTick.dispose();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Set<String> _messageNotificationIds() => {
        for (final item in _provider?.items ?? const [])
          if (item.type.trim() == 'mensaje' ||
              item.type.trim() == 'mensaje_directo')
            item.id,
      };

  void _onNotifications() {
    final ids = _messageNotificationIds();
    final hasNewMessage = ids.difference(_seenMessageNotifications).isNotEmpty;
    _seenMessageNotifications = ids;
    if (hasNewMessage) _scheduleRefresh();
  }

  void _scheduleRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      if (_loading) {
        _scheduleRefresh();
      } else {
        unawaited(_load(quiet: true));
      }
    });
  }

  Future<void> _load({bool quiet = false}) async {
    if (!_hasSession) {
      setState(() {
        _signedOut = true;
        _loading = false;
        _threads = [];
        _adminOrderRows = [];
        _consultas = [];
        _latest = {};
        _selectedId = null;
      });
      return;
    }
    setState(() {
      _signedOut = false;
      _loading = true;
    });
    final directFuture = _loadConsultas();
    final visibilityFuture = _loadVisibility();
    final orders = await _loadOrders();
    final direct = await directFuture;
    final visibility = await visibilityFuture;
    if (!mounted) return;
    setState(() {
      _ordersError = orders == null;
      _consultasError = direct == null;
      if (orders != null) {
        _threads = orders.threads;
        _adminOrderRows = _isAdmin
            ? adminOrderChatRowsFromThreads(orders.threads)
            : const [];
        _previewError = orders.latest == null;
        if (orders.latest != null) _latest = orders.latest!;
      }
      if (direct != null) _consultas = direct;
      if (visibility != null) _visibility = visibility;
      _loading = false;
    });
    _visibilityTick.value++;
    _resolvePendingOrderLaunch();
    if (!quiet) unawaited(_provider?.reload());
  }

  void _resolvePendingOrderLaunch() {
    final targetReq = _pendingOrderRequestId;
    if (targetReq == null || targetReq.isEmpty || _adminOrderRows.isEmpty) {
      return;
    }
    final match = resolveAdminOrderLaunch(
      rows: _adminOrderRows,
      orderRequestId: targetReq,
      channelAudience: _pendingOrderAudience,
    );
    _pendingOrderRequestId = null;
    _pendingOrderAudience = null;
    if (match == null || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final mobile =
          MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
      final wide = !mobile && widget.asPage;
      unawaited(_open(
        match.row.orderKey,
        wide,
        kind: _ChatKind.pedidos,
        initialPill: match.pill,
        initialSupplierId: match.supplierCounterpartId,
      ));
    });
  }

  Future<
      ({
        List<OrderChatThread> threads,
        Map<String, TransactionRequestMessageModel>? latest
      })?> _loadOrders() async {
    try {
      final rows = await (widget.fetchOrders?.call() ??
          fetchOrdersForChatInbox(widget.homeRole));
      final threads = orderChatThreadsFromOrders(rows, role: widget.homeRole);
      Map<String, TransactionRequestMessageModel>? latest;
      try {
        final requestIds = threads.expand((t) => t.requestIds);
        latest = _isAdmin
            ? await OrdersService.fetchOrderChatPreviewsByAudience(requestIds)
            : await OrdersService.fetchOrderChatPreviews(requestIds);
      } catch (_) {
        // The order list remains useful if previews are temporarily unavailable.
      }
      return (threads: threads, latest: latest);
    } catch (_) {
      return null;
    }
  }

  Future<List<StoreSupplierInboxItem>?> _loadConsultas() async {
    if (_isAdmin) return [];
    try {
      return await StoreSupplierChatService.listInbox();
    } catch (_) {
      return null;
    }
  }

  int _orderUnread(OrderChatThread thread) =>
      _provider?.unreadMensajeCountFor(
        thread.requestIds,
        audience: thread.audience,
      ) ??
      0;
  int _directUnread(String id) => _provider?.unreadDirectChatCountFor(id) ?? 0;

  int _adminRowUnread(AdminOrderChatRow row) =>
      row.allThreads.fold<int>(0, (sum, t) => sum + _orderUnread(t));

  TransactionRequestMessageModel? _adminRowPreview(AdminOrderChatRow row) {
    TransactionRequestMessageModel? latest;
    for (final thread in row.allThreads) {
      final msg = _preview(thread);
      if (msg == null) continue;
      if (latest == null ||
          (msg.createdAt != null &&
              (latest.createdAt == null ||
                  msg.createdAt!.isAfter(latest.createdAt!)))) {
        latest = msg;
      }
    }
    return latest;
  }

  DateTime? _adminRowActivity(AdminOrderChatRow row) =>
      _adminRowPreview(row)?.createdAt ?? row.lines.firstOrNull?.createdAt;

  String _adminRowPreviewText(AdminOrderChatRow row) {
    final message = _adminRowPreview(row);
    final rawBody = message?.body.trim() ?? '';
    final body = OrderReservationProposalCodec.cleanPreview(rawBody);
    return message == null
        ? (_previewError
            ? 'Vista previa no disponible'
            : 'Sin mensajes todavía')
        : OrderReturnRules.parseReturnRequestMessage(rawBody) != null
            ? 'Solicitud de posventa'
            : body.isNotEmpty
                ? body
                : 'Archivo adjunto';
  }

  TransactionRequestMessageModel? _preview(OrderChatThread thread) {
    TransactionRequestMessageModel? latest;
    final aud = thread.audience?.trim();
    for (final id in thread.requestIds) {
      final candidates = <TransactionRequestMessageModel?>[
        if (aud != null && aud.isNotEmpty) ...[
          _latest['$id|$aud'],
          _latest['$id|${OrderMessageAudience.shared}'],
        ] else
          _latest[id],
      ];
      for (final message in candidates) {
        if (message == null) continue;
        if (latest == null ||
            (message.createdAt != null &&
                (latest.createdAt == null ||
                    message.createdAt!.isAfter(latest.createdAt!)))) {
          latest = message;
        }
      }
    }
    return latest;
  }

  DateTime? _activity(OrderChatThread thread) =>
      _preview(thread)?.createdAt ?? thread.lines.firstOrNull?.createdAt;

  (DateTime?, DateTime?) get _range {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (_datePreset) {
      _DatePreset.all => (null, null),
      _DatePreset.today => (today, today),
      _DatePreset.days7 => (
          DateTime(today.year, today.month, today.day - 6),
          today
        ),
      _DatePreset.days30 => (
          DateTime(today.year, today.month, today.day - 29),
          today
        ),
      _DatePreset.custom => (_customFrom, _customTo),
    };
  }

  String _dateLabel(_DatePreset preset) => switch (preset) {
        _DatePreset.all => 'Cualquier fecha',
        _DatePreset.today => 'Hoy',
        _DatePreset.days7 => 'Últimos 7 días',
        _DatePreset.days30 => 'Últimos 30 días',
        _DatePreset.custom => 'Rango personalizado',
      };

  String _statusLabel(OrderChatInboxFilter filter) => switch (filter) {
        OrderChatInboxFilter.active => 'Activos',
        OrderChatInboxFilter.closed => 'Solo lectura',
        _ => 'Cualquier estado',
      };

  void _clear() {
    setState(() {
      _search.clear();
      _unreadOnly = false;
      _showHidden = false;
      _filter = OrderChatInboxFilter.all;
      _datePreset = _DatePreset.all;
      _customFrom = null;
      _customTo = null;
    });
  }

  Future<void> _editFilters() async {
    FocusManager.instance.primaryFocus?.unfocus();
    var status = _filter;
    var date = _datePreset;
    final result =
        await showAdaptiveAdminSheet<(OrderChatInboxFilter, _DatePreset)>(
      context: context,
      desktopMaxWidth: 460,
      builder: (sheet, _) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: StatefulBuilder(
            builder: (context, update) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminMobileSheetTitle(
                  'Filtrar chats',
                  horizontalPadding: 0,
                  onClose: () => Navigator.pop(sheet),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_kind == _ChatKind.pedidos) ...[
                          const AdminMobileTitle('Estado', fontSize: 13),
                          const SizedBox(height: 6),
                          AdminMobileChips<OrderChatInboxFilter>(
                            options: {
                              for (final value in [
                                OrderChatInboxFilter.all,
                                OrderChatInboxFilter.active,
                                OrderChatInboxFilter.closed,
                              ])
                                value: _statusLabel(value),
                            },
                            value: status,
                            onChanged: (value) => update(() => status = value),
                          ),
                          const SizedBox(height: 12),
                        ],
                        const AdminMobileTitle('Fecha de actividad', fontSize: 13),
                        const SizedBox(height: 6),
                        AdminMobileChips<_DatePreset>(
                          options: {
                            for (final value in _DatePreset.values)
                              value: _dateLabel(value),
                          },
                          value: date,
                          onChanged: (value) => update(() => date = value),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(sheet),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        child: const Text('Cancelar'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(sheet, (status, date)),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        child: const Text(
                          'Aplicar filtros',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    if (result.$2 == _DatePreset.custom) {
      final now = DateTime.now();
      final range = await showAppDateRangeDialog(
        context: context,
        firstDate: DateTime(now.year - 2),
        lastDate: now,
        initialFrom: _customFrom,
        initialTo: _customTo,
      );
      if (range == null || !mounted) return;
      _customFrom = range.from;
      _customTo = range.to;
    }
    setState(() {
      _filter = result.$1;
      _datePreset = result.$2;
    });
  }

  bool _matchesDate(DateTime? at) {
    final (from, to) = _range;
    return chatActivityInRange(at: at, from: from, to: to);
  }

  Future<void> _open(
    String id,
    bool wide, {
    _ChatKind? kind,
    AdminChatAudiencePill? initialPill,
    String? initialSupplierId,
  }) async {
    final nextPill = initialPill ?? AdminChatAudiencePill.minoristas;
    if (wide) {
      setState(() {
        _selectedId = id;
        _selectedOrderInitialPill = nextPill;
        _selectedOrderInitialSupplierId = initialSupplierId;
        if (initialPill != null || initialSupplierId != null) {
          _orderLaunchRevision++;
        }
      });
      return;
    }
    final conversationKind = kind ?? _kind;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      settings: const RouteSettings(name: orderChatConversationRouteName),
      builder: (_) => ValueListenableBuilder<int>(
        valueListenable: _visibilityTick,
        builder: (routeContext, _, __) => _conversation(
          id,
          conversationKind,
          embedded: false,
          actionContext: routeContext,
          initialPill: nextPill,
          initialSupplierId: initialSupplierId,
        ),
      ),
    ));
    if (mounted) _scheduleRefresh();
  }

  Widget _conversation(
    String id,
    _ChatKind kind, {
    required bool embedded,
    BuildContext? actionContext,
    AdminChatAudiencePill? initialPill,
    String? initialSupplierId,
  }) {
    final hostContext = actionContext ?? context;
    if (kind == _ChatKind.consultas) {
      final item = _consultas.where((c) => c.thread.id == id).firstOrNull;
      final hidden = _visibility.isHidden(ChatInboxThreadKind.consultation, id);
      final title =
          item?.thread.titleFor(SupabaseAccess.currentUserId) ?? 'Consulta';
      return StoreSupplierChatScreen(
        key: ValueKey('consulta-$id'),
        threadId: id,
        embedded: embedded,
        onActivity: _scheduleRefresh,
        isHiddenFromInbox: hidden,
        onToggleInboxVisibility: () async {
          await _toggleConversationVisibility(
            actionContext: hostContext,
            kind: ChatInboxThreadKind.consultation,
            threadKey: id,
            label: title,
            embedded: embedded,
          );
        },
      );
    }

    if (_isAdmin) {
      final scopedRows =
          _showHidden ? _hiddenAdminOrderRows : _visibleAdminOrderRows;
      final orderRow = scopedRows
              .where((r) =>
                  r.orderKey == id ||
                  r.allRequestIds.contains(id) ||
                  r.allThreads.any((t) => t.threadKey == id))
              .firstOrNull ??
          _adminOrderRows
              .where((r) =>
                  r.orderKey == id ||
                  r.allRequestIds.contains(id) ||
                  r.allThreads.any((t) => t.threadKey == id))
              .firstOrNull;
      if (orderRow == null) {
        return const Center(child: Text('Selecciona una conversación'));
      }
      return AdminOrderConversationView(
        key: ValueKey('admin-order-${orderRow.orderKey}'),
        orderRow: orderRow,
        initialPill: initialPill ?? _selectedOrderInitialPill,
        initialSupplierId: initialSupplierId ?? _selectedOrderInitialSupplierId,
        launchRevision: _orderLaunchRevision,
        embedded: embedded,
        notifications: _provider,
        unreadForThread: _orderUnread,
        logoForThread: _orderLogo,
        onThreadChanged: _scheduleRefresh,
        messageLoader: widget.messageLoader,
        isThreadHidden: _isOrderThreadHidden,
        onToggleThreadVisibility: (thread) async {
          final rolePrefix = thread.counterpartRoleLabel ??
              (thread.counterpartRole == 'importador'
                  ? 'Mayorista'
                  : 'Minorista');
          await _toggleConversationVisibility(
            actionContext: hostContext,
            kind: ChatInboxThreadKind.order,
            threadKey: thread.inboxVisibilityKey(widget.homeRole),
            label:
                '$rolePrefix · ${thread.counterpartName} (${thread.reference})',
            embedded: embedded,
            adminOrderKey: orderRow.orderKey,
          );
        },
        onOpenOrder: (thread) {
          final linked =
              thread.requestIds.any((value) => value.trim().isNotEmpty);
          if (!linked) return null;
          return () => openLinkedOrderFromChat(
                context: hostContext,
                role: widget.homeRole,
                thread: thread,
                presentation: embedded
                    ? OrderChatPresentation.embedded
                    : OrderChatPresentation.page,
              );
        },
      );
    }

    final thread = _threads
        .where((t) => t.threadKey == id || t.primaryRequestId == id)
        .firstOrNull;
    if (thread == null) {
      return const Center(child: Text('Selecciona una conversación'));
    }
    final flags =
        orderChatInboxReplyFlags(role: widget.homeRole, thread: thread);
    final theme = B2BThemeExtension.of(context);
    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    final linkedToOrder =
        thread.requestIds.any((value) => value.trim().isNotEmpty);
    void openOrder() {
      openLinkedOrderFromChat(
        context: hostContext,
        role: widget.homeRole,
        thread: thread,
        presentation: embedded
            ? OrderChatPresentation.embedded
            : OrderChatPresentation.page,
      );
    }

    final openOrderAction = linkedToOrder ? openOrder : null;
    final threadHidden = _isOrderThreadHidden(thread);
    Future<void> toggleOrderVisibility() async {
      await _toggleConversationVisibility(
        actionContext: hostContext,
        kind: ChatInboxThreadKind.order,
        threadKey: thread.inboxVisibilityKey(widget.homeRole),
        label: '${thread.counterpartName} · Pedido ${thread.reference}',
        embedded: embedded,
      );
    }

    if (mobile) {
      return OrderMotolinkThreadSection(
        key: ValueKey('pedido-${thread.threadKey}'),
        transactionRequestId: thread.primaryRequestId,
        mergedThreadRequestIds:
            thread.requestIds.length > 1 ? thread.requestIds : null,
        orderLines: thread.lines,
        lockedAudience: thread.audience,
        counterpartLabel: thread.counterpartName,
        threadDraftKey: thread.threadKey,
        messageLoader: widget.messageLoader,
        allowReplyAsAliado: flags.aliado,
        allowReplyAsAdmin: flags.admin,
        allowReplyAsImportador: flags.importador,
        deliveryGrace: thread.inDeliveryGrace,
        expandMessages: true,
        onThreadChanged: _scheduleRefresh,
        isHiddenFromInbox: threadHidden,
        onToggleInboxVisibility: toggleOrderVisibility,
        mobileAppBarBuilder: (actions) => MobileChatAppBar(
            title: thread.counterpartName,
            subtitle: 'Chat del pedido',
            showAvatar: true,
            logoPath: _orderLogo(thread),
            actions: actions,
            automaticallyImplyLeading: !embedded),
        conversationContext: MobileOrderChatCard(
            thread: thread,
            contextLabel: null,
            onOpenOrder: openOrderAction),
      );
    }

    return Scaffold(
      key: ValueKey('pedido-${thread.threadKey}'),
      backgroundColor: theme.background,
      appBar: AppBar(
        automaticallyImplyLeading: !embedded,
        backgroundColor: theme.surfaceCard,
        foregroundColor: theme.textPrimary,
        surfaceTintColor: theme.surfaceCard.withOpacity(0),
        elevation: 0,
        title: Text(
          thread.counterpartName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: theme.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: OrderMotolinkThreadSection(
          key: ValueKey('section-${thread.threadKey}'),
          transactionRequestId: thread.primaryRequestId,
          mergedThreadRequestIds:
              thread.requestIds.length > 1 ? thread.requestIds : null,
          orderLines: thread.lines,
          lockedAudience: thread.audience,
          counterpartLabel: thread.counterpartName,
          threadDraftKey: thread.threadKey,
          messageLoader: widget.messageLoader,
          allowReplyAsAliado: flags.aliado,
          allowReplyAsAdmin: flags.admin,
          allowReplyAsImportador: flags.importador,
          deliveryGrace: thread.inDeliveryGrace,
          expandMessages: true,
          onThreadChanged: _scheduleRefresh,
          isHiddenFromInbox: threadHidden,
          onToggleInboxVisibility: toggleOrderVisibility,
          conversationContext: widget.homeRole == AppHomeRole.aliado
              ? MobileOrderChatCard(
                  thread: thread, onOpenOrder: openOrderAction)
              : Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${thread.reference} · ${thread.statusLabel}',
                      style: TextStyle(
                          fontSize: 13, color: theme.textSecondary),
                    ),
                    if (openOrderAction != null)
                      TextButton(
                        onPressed: openOrderAction,
                        child: const Text('Ver pedido'),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    final content = ListenableBuilder(
      listenable: _provider ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) => LayoutBuilder(builder: (context, constraints) {
        final wide = !mobile && widget.asPage && constraints.maxWidth >= 768;
        if (_showsDirectInbox && !_signedOut) {
          return _directInbox(mobile: mobile);
        }
        final inbox = _inbox(wide);
        if (!wide) return inbox;
        return Row(
          children: [
            SizedBox(
              width: (constraints.maxWidth * 0.35).clamp(320.0, 420.0),
              child: inbox,
            ),
            VerticalDivider(
              width: 1,
              color: B2BThemeExtension.of(context).borderSubtle,
            ),
            Expanded(
              child: _selectedId == null
                  ? const Center(child: Text('Selecciona una conversación'))
                  : _conversation(_selectedId!, _kind, embedded: true),
            ),
          ],
        );
      }),
    );
    return widget.asPage
        ? SafeArea(top: false, child: content)
        : SizedBox(
            height: MediaQuery.sizeOf(context).height * .82, child: content);
  }

  Widget _desktopChatTabs() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: _chatTabs(mobile: false),
      );

  Widget _chatTabs({required bool mobile}) {
    final theme = B2BThemeExtension.of(context);
    final desktopSelection = Theme.of(context).brightness == Brightness.dark
        ? theme.brand
        : AppColors.primaryAction;
    final tabs = [
      (_ChatKind.todos, 'Todos'),
      (_ChatKind.pedidos, 'Pedidos'),
      if (!_isAdmin) (_ChatKind.consultas, 'Consultas'),
      (_ChatKind.directos, 'Directos'),
    ];
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: mobile ? theme.brandContainer : theme.surfaceSubtle,
            border: Border.all(color: theme.borderSubtle),
            borderRadius: BorderRadius.circular(mobile ? 24 : 12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Row(children: [
              for (final (kind, label) in tabs)
                Expanded(
                  child: Semantics(
                    selected: kind == _kind,
                    child: TextButton(
                      onPressed: () => _selectKind(kind),
                      style: TextButton.styleFrom(
                        minimumSize: Size(0, mobile ? 42 : 36),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(mobile ? 22 : 9)),
                        backgroundColor: kind == _kind
                            ? (mobile
                                ? mobileChatBlue
                                : desktopSelection.withOpacity(.10))
                            : Colors.transparent,
                        foregroundColor: kind == _kind
                            ? (mobile ? Colors.white : desktopSelection)
                            : theme.textPrimary,
                        textStyle: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      child:
                          FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  void _selectKind(_ChatKind kind) {
    if (kind == _kind) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _kind = kind;
      _selectedId = null;
      _search.clear();
    });
  }

  String _orderPreviewText(OrderChatThread thread) {
    final message = _preview(thread);
    final rawBody = message?.body.trim() ?? '';
    final body = OrderReservationProposalCodec.cleanPreview(rawBody);
    return message == null
        ? (_previewError
            ? 'Vista previa no disponible'
            : 'Sin mensajes todavía')
        : OrderReturnRules.parseReturnRequestMessage(rawBody) != null
            ? 'Solicitud de posventa'
            : body.isNotEmpty
                ? body
                : 'Archivo adjunto';
  }

  List<OtherChat> _buildOtherChats({required bool hidden}) {
    final adminRows = hidden ? _hiddenAdminOrderRows : _visibleAdminOrderRows;
    final orderThreads = hidden ? _hiddenOrderThreads : _visibleOrderThreads;
    final consultas = hidden ? _hiddenConsultas : _visibleConsultas;
    return [
      if (_isAdmin)
        for (final row in adminRows)
          (
            id: 'order-${row.orderKey}',
            title: row.listTitle,
            subtitle:
                'Pedido ${row.reference} · ${_adminRowPreviewText(row)}',
            at: _adminRowActivity(row),
            unread: _adminRowUnread(row),
            open: () => _open(row.orderKey, false, kind: _ChatKind.pedidos),
            conversation: () =>
                _conversation(row.orderKey, _ChatKind.pedidos, embedded: true),
          )
      else
        for (final thread in orderThreads)
          (
            id: 'order-${thread.threadKey}',
            title: thread.counterpartName,
            subtitle:
                'Pedido ${thread.reference} · ${_orderPreviewText(thread)}',
            at: _activity(thread),
            unread: _orderUnread(thread),
            open: () => _open(thread.threadKey, false, kind: _ChatKind.pedidos),
            conversation: () => _conversation(
              thread.threadKey,
              _ChatKind.pedidos,
              embedded: true,
            ),
          ),
      for (final item in consultas)
        (
          id: 'consultation-${item.thread.id}',
          title: item.thread.titleFor(SupabaseAccess.currentUserId),
          subtitle: 'Consulta · ${item.lastBody ?? ''}',
          at: item.lastAt,
          unread: _directUnread(item.thread.id),
          open: () => _open(item.thread.id, false, kind: _ChatKind.consultas),
          conversation: () => _conversation(
            item.thread.id,
            _ChatKind.consultas,
            embedded: true,
          ),
        ),
    ];
  }

  Widget _directInbox({required bool mobile}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mobile) _mobileInboxHeader(false),
        Expanded(
          child: DirectAdminInbox(
            key: ValueKey(_kind),
            refreshRevision: _directRefresh,
            admin: _isAdmin,
            initialSelectedThreadId: _pendingDirectThreadId,
            query: _search.text,
            showSearch: !mobile,
            listHeader: mobile ? null : _desktopChatTabs(),
            initialUnreadOnly: _unreadOnly,
            visibility: _visibility,
            showHidden: _showHidden,
            onToggleShowHidden: (value) => setState(() {
              _showHidden = value;
              _selectedId = null;
            }),
            onToggleDirectVisibility: (
              chatContext,
              threadId,
              label, {
              required bool embedded,
            }) async {
              await _toggleConversationVisibility(
                actionContext: chatContext,
                kind: ChatInboxThreadKind.directAdmin,
                threadKey: threadId,
                label: label,
                embedded: embedded,
              );
            },
            onRefreshVisibility: () async {
              final next = await _loadVisibility();
              if (next != null && mounted) {
                setState(() => _visibility = next);
                _visibilityTick.value++;
              }
            },
            directLoader: widget.directLoader,
            others: _kind != _ChatKind.todos
                ? null
                : _buildOtherChats(hidden: false),
            hiddenOthers: _kind != _ChatKind.todos
                ? null
                : _buildOtherChats(hidden: true),
          ),
        ),
      ],
    );
  }

  Widget _inbox(bool wide) {
    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    final adminSource =
        _showHidden ? _hiddenAdminOrderRows : _visibleAdminOrderRows;
    final orderSource =
        _showHidden ? _hiddenOrderThreads : _visibleOrderThreads;
    final consultasSource =
        _showHidden ? _hiddenConsultas : _visibleConsultas;
    final adminOrders = _isAdmin
        ? filterAdminOrderChatRows(
            rows: adminSource,
            query: _search.text,
            filter: _filter,
            unreadForRow: _adminRowUnread,
            activityFor: _adminRowActivity,
          )
            .where((r) =>
                (!_unreadOnly || _adminRowUnread(r) > 0) &&
                _matchesDate(_adminRowActivity(r)))
            .toList()
        : const <AdminOrderChatRow>[];
    final orders = _isAdmin
        ? const <OrderChatThread>[]
        : filterOrderChatThreads(
            threads: orderSource,
            query: _search.text,
            filter: _filter,
            unreadForThread: _orderUnread,
            activityFor: _activity,
          )
            .where((t) =>
                (!_unreadOnly || _orderUnread(t) > 0) &&
                _matchesDate(_activity(t)))
            .toList();
    final query = _search.text.trim().toLowerCase();
    final direct = consultasSource.where((item) {
      final uid = consultasSource.isEmpty ? null : SupabaseAccess.currentUserId;
      final text =
          '${item.thread.titleFor(uid)} ${item.lastProduct ?? ''} ${item.lastBody ?? ''}';
      return text.toLowerCase().contains(query) &&
          (!_unreadOnly || _directUnread(item.thread.id) > 0) &&
          _matchesDate(item.lastAt);
    }).toList()
      ..sort((a, b) {
        final unread = (_directUnread(b.thread.id) > 0 ? 1 : 0)
            .compareTo(_directUnread(a.thread.id) > 0 ? 1 : 0);
        if (unread != 0) return unread;
        final byDate = (b.lastAt?.millisecondsSinceEpoch ?? 0)
            .compareTo(a.lastAt?.millisecondsSinceEpoch ?? 0);
        return byDate == 0 ? a.thread.id.compareTo(b.thread.id) : byDate;
      });
    final isOrders = _kind == _ChatKind.pedidos;
    final hiddenCount =
        isOrders ? _hiddenOrderThreads.length : _hiddenConsultas.length;
    final count = isOrders
        ? (_isAdmin ? adminOrders.length : orders.length)
        : direct.length;
    final hasData = isOrders
        ? (_isAdmin ? adminSource.isNotEmpty : orderSource.isNotEmpty)
        : consultasSource.isNotEmpty;
    final failed = isOrders ? _ordersError : _consultasError;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mobile) _mobileInboxHeader(isOrders),
        if (!mobile && !widget.asPage)
          ListTile(
              title: const Text('Chats'),
              trailing: CloseButton(onPressed: () => Navigator.pop(context))),
        if (!mobile && !_signedOut) _desktopChatTabs(),
        if (!mobile && !_signedOut)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                      child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: isOrders
                          ? 'Pedido, negocio, producto o SKU'
                          : 'Buscar negocio o producto',
                      prefixIcon:
                          const MaterialLucideIcon(Icons.search, size: 20),
                      isDense: true,
                      filled: true,
                      fillColor: B2BThemeExtension.of(context).inputFill,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: B2BThemeExtension.of(context).borderSubtle,
                          )),
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: B2BThemeExtension.of(context).borderSubtle,
                          )),
                    ),
                  )),
                  IconButton(
                    tooltip: 'Actualizar chats',
                    onPressed: _loading ? null : _load,
                    icon: const MaterialLucideIcon(Icons.refresh),
                  ),
                ]),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('No leídos'),
                      selected: _unreadOnly,
                      onSelected: (value) =>
                          setState(() => _unreadOnly = value),
                    ),
                    FilterChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        hiddenCount > 0
                            ? 'Archivados ($hiddenCount)'
                            : 'Archivados',
                      ),
                      selected: _showHidden,
                      onSelected: (value) => setState(() {
                        _showHidden = value;
                        _selectedId = null;
                      }),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor:
                            Theme.of(context).brightness == Brightness.dark
                                ? B2BThemeExtension.of(context).brand
                                : AppColors.primaryAction,
                      ),
                      onPressed: _editFilters,
                      icon: const MaterialLucideIcon(Icons.tune, size: 18),
                      label: const Text('Filtros'),
                    ),
                    if (isOrders && _filter != OrderChatInboxFilter.all)
                      InputChip(
                          label: Text(_statusLabel(_filter)),
                          onDeleted: () => setState(
                              () => _filter = OrderChatInboxFilter.all)),
                    if (_datePreset != _DatePreset.all)
                      InputChip(
                          label: Text(_dateLabel(_datePreset)),
                          onDeleted: () => setState(() {
                                _datePreset = _DatePreset.all;
                                _customFrom = null;
                                _customTo = null;
                              })),
                  ],
                ),
              ],
            ),
          ),
        if (mobile && !_signedOut)
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                  '$count ${count == 1 ? 'conversación' : 'conversaciones'}',
                  style: TextStyle(
                      color: B2BThemeExtension.of(context).textSecondary,
                      fontSize: 13))),
        if (_loading)
          const LinearProgressIndicator(semanticsLabel: 'Actualizando chats')
        else
          const Divider(height: 1),
        if ((failed && hasData) || (isOrders && _previewError && !failed))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(
                failed
                    ? 'No se pudo actualizar la lista.'
                    : 'No se pudieron actualizar las vistas previas.',
                style: TextStyle(color: AppColors.textSecondary)),
          ),
        Expanded(
          child: _signedOut
              ? _notice('Sesión vencida',
                  'Vuelve a iniciar sesión para ver tus mensajes.',
                  glyph: MaterialLucideIcon(Icons.lock_outline,
                      size: 28, color: AppColors.textSecondary))
              : _loading && !hasData
                  ? const Center(child: Text('Cargando conversaciones…'))
                  : failed && !hasData
                      ? _notice('No se pudo cargar',
                          'Intenta volver a cargar las conversaciones.',
                          action: TextButton(
                              onPressed: _load,
                              child: const Text('Reintentar')))
                      : count == 0
                          ? _showHidden && !hasData
                              ? _notice(
                                  'Sin conversaciones archivadas',
                                  'Cuando archives una conversación, '
                                      'podrás desarchivarla desde aquí.',
                                  action: TextButton(
                                    onPressed: () =>
                                        setState(() => _showHidden = false),
                                    child: const Text('Volver a la bandeja'),
                                  ),
                                )
                              : hasData ||
                                      _hasFilters ||
                                      query.isNotEmpty ||
                                      _unreadOnly
                                  ? _notice('Ningún chat coincide',
                                      'Prueba otra búsqueda o limpia los filtros.',
                                      action: TextButton(
                                          onPressed: _clear,
                                          child:
                                              const Text('Limpiar filtros')))
                                  : isOrders
                                      ? _notice('Sin conversaciones',
                                          'El chat se abre cuando hay un pedido.')
                                      : _notice('Sin consultas',
                                          'Las consultas de producto se abren desde el catálogo.')
                          : ListView.separated(
                              key: PageStorageKey(_kind),
                              controller: _scroll,
                              itemCount: count,
                              separatorBuilder: (_, __) => Divider(
                                  height: 1,
                                  indent: mobile ? 84 : 16,
                                  endIndent: 16),
                              itemBuilder: (_, i) => isOrders
                                  ? (_isAdmin
                                      ? _adminOrderTile(adminOrders[i], wide)
                                      : _orderTile(orders[i], wide))
                                  : _directTile(direct[i], wide),
                            ),
        ),
      ],
    );
  }

  Widget _adminOrderTile(AdminOrderChatRow row, bool wide) {
    return _tile(
      id: row.orderKey,
      title: row.listTitle,
      preview: _adminRowPreviewText(row),
      contextLabel: '${row.reference} · ${row.title}',
      at: _adminRowActivity(row),
      unread: _adminRowUnread(row),
      wide: wide,
      logoPath: _orderLogo(row.retailerThread),
    );
  }

  Widget _orderTile(OrderChatThread thread, bool wide) {
    return _tile(
      id: thread.threadKey,
      title: thread.counterpartName,
      preview: _orderPreviewText(thread),
      contextLabel:
          '${thread.reference} · ${thread.title}${!thread.canReply && !_isAdmin ? ' · Solo lectura' : ''}',
      at: _activity(thread),
      unread: _orderUnread(thread),
      wide: wide,
      logoPath: _orderLogo(thread),
      readOnly: !thread.canReply && !_isAdmin,
      mayoristaAccent: _isAdmin && thread.counterpartRole == 'importador',
      archived: _showHidden,
      onToggleArchive: () => unawaited(_toggleConversationVisibility(
        actionContext: context,
        kind: ChatInboxThreadKind.order,
        threadKey: thread.threadKey,
        label: '${thread.counterpartName} · ${thread.reference}',
        embedded: true,
      )),
    );
  }

  Widget _directTile(StoreSupplierInboxItem item, bool wide) {
    final title = item.thread.titleFor(SupabaseAccess.currentUserId);
    return _tile(
      id: item.thread.id,
      title: title,
      preview: item.lastBody?.trim().isNotEmpty == true
          ? item.lastBody!
          : 'Sin mensajes todavía',
      contextLabel: item.lastProduct ?? '',
      at: item.lastAt,
      unread: _directUnread(item.thread.id),
      wide: wide,
      logoPath: item.thread.logoFor(SupabaseAccess.currentUserId),
      archived: _showHidden,
      onToggleArchive: () => unawaited(_toggleConversationVisibility(
        actionContext: context,
        kind: ChatInboxThreadKind.consultation,
        threadKey: item.thread.id,
        label: title,
        embedded: true,
      )),
    );
  }

  Widget _tile({
    required String id,
    required String title,
    required String preview,
    required String contextLabel,
    required DateTime? at,
    required int unread,
    required bool wide,
    String? logoPath,
    bool readOnly = false,
    bool mayoristaAccent = false,
    bool archived = false,
    VoidCallback? onToggleArchive,
  }) {
    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    final theme = B2BThemeExtension.of(context);
    final selected = wide && id == _selectedId;
    final accentBg = theme.brandContainer;
    final accentFg = theme.brand;
    final muted = TextStyle(color: theme.textSecondary, fontSize: 12);
    return Container(
        margin: mobile
            ? const EdgeInsets.symmetric(horizontal: 8, vertical: 2)
            : null,
        child: Material(
          borderRadius: mobile ? BorderRadius.circular(16) : null,
          clipBehavior: mobile ? Clip.antiAlias : Clip.none,
          color: selected || unread > 0
              ? accentBg.withOpacity(selected ? 0.9 : 0.55)
              : Colors.transparent,
          child: InkWell(
            onTap: () => _open(id, wide),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: mobile ? 8 : 16, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (mobile)
                    ChatBusinessAvatar(name: title, logoPath: logoPath)
                  else
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: accentBg,
                      foregroundColor: accentFg,
                      child: Text(title.trim().isEmpty
                          ? '?'
                          : title.trim().characters.first.toUpperCase()),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: mobile ? 15 : null,
                              color: theme.textPrimary,
                              fontWeight: unread > 0
                                  ? FontWeight.w800
                                  : FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: mobile ? 14 : null,
                              color: unread > 0
                                  ? theme.textPrimary
                                  : theme.textSecondary)),
                      if (contextLabel.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                              mobile
                                  ? contextLabel.replaceAll(
                                      ' · Solo lectura', '')
                                  : contextLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: muted),
                        ),
                      if (mobile && readOnly)
                        Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Row(children: [
                              MaterialLucideIcon(Icons.lock_outline,
                                  size: 13, color: theme.textSecondary),
                              const SizedBox(width: 4),
                              Text('Solo lectura', style: muted),
                            ])),
                    ],
                  )),
                  if (at != null || unread > 0) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 82),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (at != null)
                            Tooltip(
                                message: formatEsShortDateTime(at),
                                child: Text(_shortTime(at),
                                    style: muted, textAlign: TextAlign.end)),
                          if (unread > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Badge(
                                  backgroundColor:
                                      mobile && !mayoristaAccent
                                          ? mobileChatBlue
                                          : accentFg,
                                  textColor: theme.surfaceCard,
                                  label: Text(unread > 99 ? '99+' : '$unread')),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (onToggleArchive != null)
                    GlassPopupMenuButton<String>(
                      tooltip: 'Opciones de la conversación',
                      padding: EdgeInsets.zero,
                      icon: MaterialLucideIcon(
                        Icons.more_vert,
                        size: 18,
                        color: theme.textSecondary,
                      ),
                      onSelected: (value) {
                        if (value == 'archive') onToggleArchive();
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem<String>(
                          value: 'archive',
                          child: Text(
                            archived ? 'Desarchivar' : 'Archivar conversación',
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ));
  }

  String? _orderLogo(OrderChatThread thread) {
    if (widget.homeRole == AppHomeRole.aliado) {
      return null;
    }
    if (widget.homeRole == AppHomeRole.importador) {
      return null;
    }
    if (_isAdmin && thread.counterpartRole == 'importador') {
      return thread.lines.firstOrNull?.ownerLogoStoragePath;
    }
    return thread.lines.firstOrNull?.aliadoLogoStoragePath;
  }

  Widget _mobileInboxHeader(bool isOrders) {
    final unread = isOrders
        ? (_isAdmin
            ? _visibleAdminOrderRows
                .where((r) => _adminRowUnread(r) > 0)
                .length
            : _visibleOrderThreads.where((t) => _orderUnread(t) > 0).length)
        : _visibleConsultas
            .where((t) => _directUnread(t.thread.id) > 0)
            .length;
    final hiddenCount =
        isOrders ? _hiddenOrderThreads.length : _hiddenConsultas.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AdminMobileSectionHeader(
        title: 'Chats',
        onBack: () => Navigator.maybePop(context),
        actions: [
          IconButton(
            tooltip: 'Actualizar chats',
            onPressed: _showsDirectInbox
                ? () {
                    if (_kind == _ChatKind.todos) unawaited(_load());
                    setState(() => _directRefresh++);
                  }
                : _loading
                    ? null
                    : _load,
            color: Colors.white,
            disabledColor: Colors.white70,
            icon: const MaterialLucideIcon(Icons.refresh),
          ),
        ],
        search: _signedOut
            ? null
            : AliadoHeaderSearch(
                controller: _search,
                hint: _showsDirectInbox
                    ? 'Buscar conversaciones…'
                    : isOrders
                        ? 'Pedido, negocio, producto o SKU…'
                        : 'Buscar negocio o producto…',
                searchLabel: 'Buscar chats',
                onSearch: () => FocusManager.instance.primaryFocus?.unfocus(),
                onChanged: (_) => setState(() {}),
              ),
      ),
      if (!_signedOut)
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _chatTabs(mobile: true),
                  if (!_showsDirectInbox) const SizedBox(height: 8),
                  if (!_showsDirectInbox)
                    Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilterChip(
                              label: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text('No leídos'),
                                    if (unread > 0) ...[
                                      const SizedBox(width: 6),
                                      Badge(
                                          textColor: Colors.white,
                                          label: Text('$unread'))
                                    ]
                                  ]),
                              selected: _unreadOnly,
                              onSelected: (value) =>
                                  setState(() => _unreadOnly = value)),
                          FilterChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              hiddenCount > 0
                                  ? 'Archivados ($hiddenCount)'
                                  : 'Archivados',
                            ),
                            selected: _showHidden,
                            onSelected: (value) => setState(() {
                              _showHidden = value;
                              _selectedId = null;
                            }),
                          ),
                          OutlinedButton.icon(
                              onPressed: _editFilters,
                              icon: const MaterialLucideIcon(Icons.tune,
                                  size: 18),
                              label: const Text('Filtros')),
                          if (isOrders && _filter != OrderChatInboxFilter.all)
                            InputChip(
                                label: Text(_statusLabel(_filter)),
                                onDeleted: () => setState(
                                    () => _filter = OrderChatInboxFilter.all)),
                          if (_datePreset != _DatePreset.all)
                            InputChip(
                                label: Text(_dateLabel(_datePreset)),
                                onDeleted: () => setState(() {
                                      _datePreset = _DatePreset.all;
                                      _customFrom = null;
                                      _customTo = null;
                                    })),
                        ]),
                ])),
    ]);
  }

  String _shortTime(DateTime at) {
    final local = at.toLocal();
    final now = DateTime.now();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    if (local.year != now.year) return '$day/$month/${local.year}';
    if (local.month != now.month || local.day != now.day) return '$day/$month';
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Widget _notice(String title, String description,
      {Widget? action, Widget? glyph}) {
    final content = Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          glyph ??
              LucideIcon(LucideGlyph.messageCircle,
                  size: 28, color: AppColors.textSecondary),
          const SizedBox(height: 8),
          Text(title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(description,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary)),
          if (action != null) action,
        ],
      ),
    );
    return Center(
        child: MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu
            ? SingleChildScrollView(child: content)
            : content);
  }
}
