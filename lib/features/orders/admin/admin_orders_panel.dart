import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_list_heading.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'dart:async';
import 'package:http/http.dart' as http;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/features/kyc/admin_aliado_morosidad_flag.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_search.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_panel_utils.dart';
import 'package:motolink_pro_app/features/orders/shared/aliado_order_grouping.dart';
import 'package:motolink_pro_app/core/notifications/notification_related_order_match.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_pedidos_filters_draft.dart';
import 'package:motolink_pro_app/features/orders/shared/importer_order_date.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_filter_utils.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_pedidos_filters_sheet.dart'
    show formatImporterPedidosFilterDate;
import 'admin_checkout_group_expanded_section.dart';
import 'admin_expandable_order_card.dart';
import 'admin_mobile_order_detail.dart';
import 'admin_motolink_anula_pedido_dialog.dart';
import 'admin_order_cancel_policy.dart';
import 'admin_order_pre_transit_section.dart';
import 'admin_order_provider_selector.dart';
import 'admin_orders_filters_dialog.dart';
import 'package:motolink_pro_app/features/kyc/admin_aliado_morosidad_actions.dart';
import 'package:motolink_pro_app/features/payments/admin_pago_revision_section.dart';
import 'package:motolink_pro_app/features/payments/efectivo_respaldo_registrar.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';
import 'package:motolink_pro_app/features/orders/shared/order_card_collapsible_layout.dart'
    show OrderSectionHelp;
import 'package:motolink_pro_app/features/orders/shared/order_return_buttons.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/features/profile/profile_section_helpers.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_filter_bar.dart';
import 'package:motolink_pro_app/features/orders/shared/order_signal_filters.dart';
import 'package:motolink_pro_app/features/orders/shared/order_priority_controls.dart';
import 'package:motolink_pro_app/features/orders/shared/order_workspace.dart';
import 'package:motolink_pro_app/core/widgets/admin_list_skeleton.dart';
import 'package:motolink_pro_app/features/orders/shared/pedidos_scope_bar.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/layout/b2b_data_table_shell.dart';
import 'package:motolink_pro_app/features/payments/pago_metodo.dart';

/// Alias de producto del módulo Pedidos (`/admin/orders`).
typedef OrdersModule = AdminOrdersPanel;

/// Bandeja admin unificada: pedidos en curso, cerrados o todos, con filtros por estado.
class AdminOrdersPanel extends StatefulWidget {
  const AdminOrdersPanel({super.key, this.mobileHeaderBuilder});

  final Widget Function(
          Widget search, VoidCallback openSearch, double progress)?
      mobileHeaderBuilder;

  @override
  State<AdminOrdersPanel> createState() => _AdminOrdersPanelState();
}

class _AdminOrdersPanelState extends State<AdminOrdersPanel> {
  List<TransactionRequestModel> _rows = [];
  bool _loading = true;
  int _loadGeneration = 0;
  String? _error;
  String? _expandedRequestId;
  String? _initialOrderLineId;
  OrderNotificationSection? _targetNotificationSection;
  int _targetSectionSerial = 0;
  late final TextEditingController _searchCtrl;
  String? _statusFilter;
  String? _anularMotolinkBusyId;
  bool _morosoOnly = false;
  bool _creditOnly = false;
  bool _replacementOnly = false;
  Map<String, AdminAliadoMorosidadFlag>? _morosidadFlags;
  PedidosListScope _scope = PedidosListScope.enCurso;
  bool _pendingOnly = false;
  bool _pendingFirst = true;
  DateTime? _dateFrom;
  DateTime? _dateTo;
  RealtimeChannel? _ordersChannel;
  Timer? _realtimeDebounce;

  /// Multi-select: `aprobado` | `pendiente` | `pago_movil` | `divisas`.
  final Set<String> _paymentFilters = {};

  /// Multi-select: `revision` | `preparacion` | `transito` | `entregado`.
  final Set<String> _fulfillmentFilters = {};

  String get _emptyMessage => switch (_scope) {
        PedidosListScope.enCurso => 'No hay pedidos en curso.',
        PedidosListScope.entregados => 'No hay pedidos entregados.',
        PedidosListScope.cancelados => 'No hay pedidos cancelados.',
        PedidosListScope.todos => 'No hay pedidos.',
      };

  bool get _showMorosoChip =>
      _scope == PedidosListScope.entregados || _scope == PedidosListScope.todos;

  bool get _mobile => widget.mobileHeaderBuilder != null;

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController();
    MainShellTabController.registerAdminPedidosBandejaNotificationHandler(
      _onBandejaNotificationFromMain,
    );
    MainShellTabController.registerAdminChatOrderHandler(
      _openPendingOrderFromChat,
    );
    _subscribeOrdersRealtime();
    _load();
  }

  void _subscribeOrdersRealtime() {
    if (_ordersChannel != null) return;
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return;
    final channel =
        SupabaseAccess.client.channel('admin-orders-realtime-$uid-$hashCode');
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'transaction_requests',
      callback: (_) {
        _realtimeDebounce?.cancel();
        _realtimeDebounce = Timer(const Duration(milliseconds: 320), () {
          if (mounted) unawaited(_load(silent: true));
        });
      },
    );
    channel.subscribe();
    _ordersChannel = channel;
  }

  @override
  void dispose() {
    _realtimeDebounce?.cancel();
    final channel = _ordersChannel;
    _ordersChannel = null;
    if (channel != null) {
      unawaited(SupabaseAccess.unsubscribeChannel(channel));
    }
    MainShellTabController.registerAdminPedidosBandejaNotificationHandler(null);
    MainShellTabController.registerAdminChatOrderHandler(null);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onBandejaNotificationFromMain() {
    final pending = MainShellTabController.consumePendingAdminPedidosScope();
    final pendingOnly =
        MainShellTabController.consumePendingAdminPedidosPendingOnly();
    final hasRelatedId =
        MainShellTabController.peekPendingNotificationRelatedId() != null;
    if (MainShellTabController.peekPendingNotificationType() ==
        MainShellTabController.orderFromChatSource) {
      _clearFilters(reload: false);
      unawaited(_load());
      return;
    }
    if (pending != null || pendingOnly || hasRelatedId) {
      setState(() {
        if (pending != null) {
          _scope = switch (pending) {
            AdminPedidosNotificationScope.enCurso => PedidosListScope.enCurso,
            AdminPedidosNotificationScope.cerrados =>
              PedidosListScope.entregados,
          };
        }
        _statusFilter = null;
        _morosoOnly = false;
        _creditOnly = false;
        _replacementOnly = false;
        _dateFrom = null;
        _dateTo = null;
        _paymentFilters.clear();
        _fulfillmentFilters.clear();
        if (hasRelatedId && _searchCtrl.text.isNotEmpty) {
          _searchCtrl.clear();
        }
        if (pendingOnly && !hasRelatedId) {
          _scope = PedidosListScope.todos;
          _pendingOnly = true;
        } else {
          _pendingOnly = false;
        }
      });
    }
    unawaited(_load(silent: _rows.isNotEmpty));
  }

  PedidosListScope _scopeForOrderGroup(List<TransactionRequestModel> group) {
    final logistic = orderLogisticSummary(group);
    if (logistic.isFullyDelivered) return PedidosListScope.entregados;
    if (logistic.isFullyCancelled) return PedidosListScope.cancelados;
    return PedidosListScope.enCurso;
  }

  void _openGroupAtSection(
    List<TransactionRequestModel> group,
    OrderNotificationSection section, {
    String? lineId,
  }) {
    if (group.isEmpty) return;
    final key = checkoutGroupExpandKey(group);
    setState(() {
      _scope = _scopeForOrderGroup(group);
      _pendingOnly = false;
      _expandedRequestId = key;
      _initialOrderLineId = lineId ?? group.first.id;
      _targetNotificationSection = section;
      _targetSectionSerial++;
    });
  }

  void _tryExpandFromPendingNotification() {
    final pending = MainShellTabController.peekPendingNotificationRelatedId();
    if (pending == null) return;
    if (MainShellTabController.peekPendingNotificationType() ==
        MainShellTabController.orderFromChatSource) {
      final group = _allOrderGroups
          .where((group) => group.any((line) =>
              transactionRequestMatchesNotificationRelatedId(line, pending)))
          .firstOrNull;
      MainShellTabController.consumePendingNotificationRelatedId();
      MainShellTabController.consumePendingNotificationType();
      MainShellTabController.consumePendingNotificationSection();
      MainShellTabController.consumePendingNotificationChannelAudience();
      if (group == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se encontró el pedido del chat.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        setState(() {
          _scope = _scopeForOrderGroup(group);
          _pendingOnly = false;
          _expandedRequestId = checkoutGroupExpandKey(group);
          _initialOrderLineId = pending;
          _targetNotificationSection = OrderNotificationSection.tracking;
          _targetSectionSerial++;
        });
      }
      return;
    }
    if (MainShellTabController.peekPendingOpenOrderFromChat()) return;
    final match = findTransactionForNotificationRelatedId(_rows, pending);
    final expandId = adminExpandRequestIdForNotification(_rows, pending);
    if (expandId != null && match != null) {
      final section =
          MainShellTabController.consumePendingNotificationSection() ??
              OrderNotificationSection.tracking;
      MainShellTabController.consumePendingNotificationRelatedId();
      MainShellTabController.consumePendingNotificationType();
      MainShellTabController.consumePendingNotificationChannelAudience();
      final fullGroup = _allOrderGroups
          .where((g) => g.any((l) => l.id == match.id))
          .firstOrNull;
      final group = fullGroup ?? [match];
      final matchesExactLine = _rows.any((r) => r.id == pending);
      final targetLine = matchesExactLine ? pending : match.id;
      final targetProviderLines =
          group.where((l) => l.ownerId == match.ownerId).toList();
      final isCancelledGroup = targetProviderLines.isNotEmpty &&
          targetProviderLines
              .every((l) => l.status == TransactionRequestStatus.rechazado);
      final sectionUnavailable = isCancelledGroup &&
          (section == OrderNotificationSection.reservation ||
              section == OrderNotificationSection.invoice ||
              section == OrderNotificationSection.payment);

      setState(() {
        _scope = _scopeForOrderGroup(group);
        _pendingOnly = false;
        _expandedRequestId = checkoutGroupExpandKey(group);
        _initialOrderLineId = targetLine;
        _targetNotificationSection =
            sectionUnavailable ? OrderNotificationSection.tracking : section;
        _targetSectionSerial++;
      });
      if (sectionUnavailable && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'La sección «${orderNotificationSectionLabel(section)}» ya no está '
              'disponible porque el pedido fue cancelado; abrimos su ficha.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    if (!_loading) {
      MainShellTabController.consumePendingNotificationRelatedId();
      MainShellTabController.consumePendingNotificationType();
      MainShellTabController.consumePendingNotificationSection();
      MainShellTabController.consumePendingNotificationChannelAudience();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'El pedido asociado a este aviso ya no está disponible.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _openPendingOrderFromChat() {
    if (!MainShellTabController.peekPendingOpenOrderFromChat()) return;
    final pending = MainShellTabController.peekPendingNotificationRelatedId();
    if (pending == null) {
      MainShellTabController.consumePendingOpenOrderFromChat();
      return;
    }
    final needsReload = _scope != PedidosListScope.todos ||
        _searchCtrl.text.trim().isNotEmpty ||
        _statusFilter != null ||
        _morosoOnly ||
        _creditOnly ||
        _replacementOnly ||
        _pendingOnly ||
        _dateFrom != null ||
        _dateTo != null ||
        _paymentFilters.isNotEmpty ||
        _fulfillmentFilters.isNotEmpty;
    if (needsReload) {
      setState(() {
        _scope = PedidosListScope.todos;
        _pendingOnly = false;
        _statusFilter = null;
        _morosoOnly = false;
        _creditOnly = false;
        _replacementOnly = false;
        _dateFrom = null;
        _dateTo = null;
        _paymentFilters.clear();
        _fulfillmentFilters.clear();
        if (_searchCtrl.text.isNotEmpty) _searchCtrl.clear();
      });
      _load(silent: _rows.isNotEmpty);
      return;
    }
    if (_loading) return;
    _finishPendingChatOrder();
  }

  void _finishPendingChatOrder() {
    if (!MainShellTabController.peekPendingOpenOrderFromChat()) return;
    final pending = MainShellTabController.peekPendingNotificationRelatedId();
    if (pending == null) {
      MainShellTabController.consumePendingOpenOrderFromChat();
      return;
    }
    final expandId = adminExpandRequestIdForNotification(_rows, pending);
    MainShellTabController.consumePendingOpenOrderFromChat();
    MainShellTabController.consumePendingNotificationRelatedId();
    if (expandId == null) {
      showOrderChatNotice(orderChatUnavailableMessage);
      return;
    }
    setState(() {
      _expandedRequestId = expandId;
      _initialOrderLineId = pending;
    });
  }

  Future<void> _load({bool silent = false}) async {
    final generation = ++_loadGeneration;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      late final List<TransactionRequestModel> rows;
      try {
        rows = await SupabaseService.fetchUnifiedTransactionRequestsForAdmin();
      } catch (error) {
        final transient = error is TimeoutException ||
            error is http.ClientException ||
            (error is PostgrestException &&
                const {'408', '502', '503', '504', '57014', 'PGRST003'}
                    .contains(error.code));
        if (!transient) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 600));
        if (!mounted || generation != _loadGeneration) return;
        rows = await SupabaseService.fetchUnifiedTransactionRequestsForAdmin();
      }

      Map<String, AdminAliadoMorosidadFlag>? flags;
      try {
        flags = await SupabaseService.adminAliadosPedidosMorososFlags();
      } catch (_) {
        // Keep the order view usable while suspension status is unavailable.
      }

      if (!mounted || generation != _loadGeneration) return;
      final pending = MainShellTabController.peekPendingNotificationRelatedId();
      var scope = _scope;
      if (pending != null && scope == PedidosListScope.entregados) {
        final match = findTransactionForNotificationRelatedId(rows, pending);
        if (match?.status == TransactionRequestStatus.rechazado) {
          scope = PedidosListScope.cancelados;
        }
      }
      final prevExpanded = _expandedRequestId;
      setState(() {
        _rows = rows;
        _morosidadFlags = flags;
        _scope = scope;
        _loading = false;
        _error = null;
        _expandedRequestId = prevExpanded;
      });
      _tryExpandFromPendingNotification();
      if (MainShellTabController.peekPendingOpenOrderFromChat()) {
        _openPendingOrderFromChat();
      }
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      if (silent && _rows.isNotEmpty && !_loading) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _silentRefresh() {
    unawaited(_load(silent: true));
  }

  ImporterPedidosFiltersDraft _currentFiltersDraft() {
    return ImporterPedidosFiltersDraft(
      dateFrom: _dateFrom,
      dateTo: _dateTo,
      morosoOnly: _morosoOnly,
      creditOnly: _creditOnly,
      replacementOnly: _replacementOnly,
    );
  }

  void _clearFilters({bool reload = true}) {
    _searchCtrl.clear();
    setState(() {
      _expandedRequestId = null;
      _initialOrderLineId = null;
      _statusFilter = null;
      _scope = PedidosListScope.todos;
      _morosoOnly = false;
      _creditOnly = false;
      _replacementOnly = false;
      _dateFrom = null;
      _dateTo = null;
      _paymentFilters.clear();
      _fulfillmentFilters.clear();
      _pendingOnly = false;
    });
    if (reload && (_rows.isEmpty || _loading)) _load();
  }

  bool? _showQuickFilters;
  bool get _quickFiltersVisible =>
      _showQuickFilters ??
      (_paymentFilters.isNotEmpty || _fulfillmentFilters.isNotEmpty);

  void _togglePaymentFilter(String key) {
    setState(() {
      _expandedRequestId = null;
      if (!_paymentFilters.add(key)) _paymentFilters.remove(key);
    });
  }

  void _toggleFulfillmentFilter(String key) {
    setState(() {
      _expandedRequestId = null;
      if (!_fulfillmentFilters.add(key)) _fulfillmentFilters.remove(key);
    });
  }

  bool _groupMatchesPayment(List<TransactionRequestModel> group) {
    if (_paymentFilters.isEmpty) return true;
    final pay = orderRetailerPaymentSummary(group);
    return _paymentFilters.any((f) {
      switch (f) {
        case 'aprobado':
          return pay.isFullyApproved;
        case 'pendiente':
          // Pastilla «Pago pendiente»: saldo por cobrar sin cobro confirmado.
          return pay.hasPendingOrUnapproved;
        case 'pago_movil':
          return group.any((r) => r.pagoMetodo?.trim() == PagoMetodo.pagoMovil);
        case 'divisas':
          return group.any(
            (r) => PagoMetodo.qualifiesForUsdDiscount(r.pagoMetodo),
          );
        default:
          return false;
      }
    });
  }

  bool _groupMatchesFulfillment(List<TransactionRequestModel> group) {
    if (_fulfillmentFilters.isEmpty) return true;
    final logistic = orderLogisticSummary(group);
    return _fulfillmentFilters.any((f) {
      switch (f) {
        case 'revision':
          return group
              .any((r) => r.status == TransactionRequestStatus.pendiente);
        case 'preparacion':
          return group.any((r) =>
              r.status == TransactionRequestStatus.enPreparacion ||
              r.status == TransactionRequestStatus.pedidoListo ||
              r.status == TransactionRequestStatus.aprobadoAdmin);
        case 'transito':
          return group.any((r) =>
              r.status == TransactionRequestStatus.enTransito ||
              r.status == TransactionRequestStatus.enviado);
        case 'entregado':
          return logistic.isFullyDelivered;
        default:
          return false;
      }
    });
  }

  void _applyFiltersDraft(ImporterPedidosFiltersDraft draft) {
    setState(() {
      _expandedRequestId = null;
      if (draft.morosoOnly) {
        _scope = PedidosListScope.todos;
      }
      _dateFrom = draft.dateFrom;
      _dateTo = draft.dateTo;
      _morosoOnly = draft.morosoOnly;
      _creditOnly = draft.creditOnly;
      _replacementOnly = draft.replacementOnly;
    });
  }

  Future<void> _openPedidosFiltersSheet() async {
    final narrow = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    if (narrow) {
      await _openMobileFiltersSheet();
      return;
    }
    final draft = await AdminOrdersFiltersDialog.show(
      context,
      initial: _currentFiltersDraft(),
    );
    if (draft == null || !mounted) return;
    _applyFiltersDraft(draft);
  }

  /// BottomSheet móvil: estado, pago, encomienda y periodo en un solo panel.
  Future<void> _openMobileFiltersSheet() async {
    final theme = B2BThemeExtension.of(context);
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: theme.dialogSurface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModal) {
            void refreshModal() => setModal(() {});

            Widget section(String title, List<Widget> children) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: theme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 2, children: children),
                  ],
                ),
              );
            }

            AdminMobileFilterChip pill({
              required String label,
              required bool selected,
              required VoidCallback onTap,
            }) {
              return AdminMobileFilterChip(
                label: label,
                selected: selected,
                onPressed: onTap,
              );
            }

            final pendingBase = filterOrderGroupsBySignals(
              _groupsMatchingSearch(),
              creditOnly: _creditOnly,
              replacementOnly: _replacementOnly,
            );
            final pendingCount = pendingBase
                .where((g) => OrderListEntry(g).awaitingConfirmation)
                .length;

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  10,
                  16,
                  16 + MediaQuery.viewInsetsOf(ctx).bottom,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                              child: AdminMobileTitle('Filtrar pedidos')),
                          IconButton(
                            tooltip: 'Cerrar',
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const LucideIcon(LucideGlyph.close, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      section('Estado del listado', [
                        pill(
                          label: 'Todos',
                          selected:
                              !_pendingOnly && _scope == PedidosListScope.todos,
                          onTap: () {
                            _onScopeChanged(PedidosListScope.todos);
                            refreshModal();
                          },
                        ),
                        pill(
                          label: pendingCount > 0
                              ? 'Por gestionar ($pendingCount)'
                              : 'Por gestionar',
                          selected: _pendingOnly,
                          onTap: () {
                            _showPendingOrders();
                            refreshModal();
                          },
                        ),
                        pill(
                          label: 'En curso',
                          selected: !_pendingOnly &&
                              _scope == PedidosListScope.enCurso,
                          onTap: () {
                            _onScopeChanged(PedidosListScope.enCurso);
                            refreshModal();
                          },
                        ),
                        pill(
                          label: 'Entregados',
                          selected: !_pendingOnly &&
                              _scope == PedidosListScope.entregados,
                          onTap: () {
                            _onScopeChanged(PedidosListScope.entregados);
                            refreshModal();
                          },
                        ),
                        pill(
                          label: 'Cancelados',
                          selected: !_pendingOnly &&
                              _scope == PedidosListScope.cancelados,
                          onTap: () {
                            _onScopeChanged(PedidosListScope.cancelados);
                            refreshModal();
                          },
                        ),
                      ]),
                      section('Estado de pago', [
                        for (final e in const [
                          ('aprobado', 'Aprobado'),
                          ('pendiente', 'Pago pendiente'),
                          ('pago_movil', 'Pago Móvil'),
                          ('divisas', 'Divisas'),
                        ])
                          pill(
                            label: e.$2,
                            selected: _paymentFilters.contains(e.$1),
                            onTap: () {
                              _togglePaymentFilter(e.$1);
                              refreshModal();
                            },
                          ),
                      ]),
                      section('Estado de encomienda', [
                        for (final e in const [
                          ('revision', 'Nuevo en revisión'),
                          ('preparacion', 'En preparación'),
                          ('transito', 'En tránsito'),
                          ('entregado', 'Entregado'),
                        ])
                          pill(
                            label: e.$2,
                            selected: _fulfillmentFilters.contains(e.$1),
                            onTap: () {
                              _toggleFulfillmentFilter(e.$1);
                              refreshModal();
                            },
                          ),
                      ]),
                      OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.of(ctx).pop();
                          final draft = await AdminOrdersFiltersDialog.show(
                            context,
                            initial: _currentFiltersDraft(),
                          );
                          if (draft == null || !mounted) return;
                          _applyFiltersDraft(draft);
                        },
                        icon: const LucideIcon(LucideGlyph.calendar, size: 17),
                        label: const Text('Período y más filtros'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.textPrimary,
                          side: BorderSide(color: theme.borderStrong),
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                _clearFilters();
                                Navigator.of(ctx).pop();
                              },
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                                side: BorderSide(color: theme.borderStrong),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 6),
                              ),
                              child: const Text('Limpiar filtros',
                                  textAlign: TextAlign.center),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              onPressed: () => Navigator.of(ctx).pop(),
                              style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(44)),
                              child: const Text('Listo'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _dateFilterChipLabel() {
    final from = _dateFrom;
    final to = _dateTo;
    if (from != null && to != null) {
      return '${formatImporterPedidosFilterDate(from)} – ${formatImporterPedidosFilterDate(to)}';
    }
    if (from != null) {
      return 'Desde ${formatImporterPedidosFilterDate(from)}';
    }
    return 'Hasta ${formatImporterPedidosFilterDate(to!)}';
  }

  Widget _activeFilterChip({
    required String label,
    required VoidCallback onDeleted,
    Color? accent,
  }) {
    final color = accent ?? AppColors.brandAccent;
    return InputChip(
      label: Text(label),
      deleteIcon: const Icon(Icons.close, size: 16),
      onDeleted: onDeleted,
      backgroundColor: color.withOpacity(0.12),
      side: BorderSide(color: color.withOpacity(0.35)),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget? _buildActiveFilterChipsRow() {
    final draft = _currentFiltersDraft();
    final chips = <Widget>[];
    if (draft.morosoOnly) {
      chips.add(_activeFilterChip(
        label: 'Pago pendiente',
        accent: Colors.red.shade800,
        onDeleted: () => setState(() => _morosoOnly = false),
      ));
    }
    if (draft.hasDateFilter) {
      chips.add(_activeFilterChip(
        label: _dateFilterChipLabel(),
        onDeleted: () => setState(() {
          _dateFrom = null;
          _dateTo = null;
        }),
      ));
    }
    if (draft.creditOnly) {
      chips.add(_activeFilterChip(
        label: 'Saldo aplicado',
        onDeleted: () => setState(() => _creditOnly = false),
      ));
    }
    if (draft.replacementOnly) {
      chips.add(_activeFilterChip(
        label: 'Cambio de producto',
        onDeleted: () => setState(() => _replacementOnly = false),
      ));
    }
    if (chips.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...chips,
          TextButton(
            onPressed: _clearFilters,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Limpiar',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  void _onScopeChanged(PedidosListScope next) {
    setState(() {
      _expandedRequestId = null;
      _scope = next;
      _pendingOnly = false;
      _statusFilter = null;
      if (next != PedidosListScope.entregados &&
          next != PedidosListScope.todos) {
        _morosoOnly = false;
      }
    });
  }

  void _showPendingOrders() {
    setState(() {
      _expandedRequestId = null;
      _scope = PedidosListScope.todos;
      _statusFilter = null;
      _pendingOnly = true;
    });
  }

  /// Agrupa siempre sobre el conjunto completo autorizado antes de filtrar por pestaña/estado.
  List<List<TransactionRequestModel>> get _allOrderGroups {
    final sorted = List<TransactionRequestModel>.of(_rows)
      ..sort(ImporterOrderDate.compareByFechaReciente);
    return groupAdminOrdersForDisplay(sorted);
  }

  List<TransactionRequestModel>? get _selectedFullGroup {
    final key = _expandedRequestId;
    if (key == null) return null;
    for (final group in _allOrderGroups) {
      if (checkoutGroupExpandKey(group) == key ||
          group.any((line) => line.id == key)) {
        return group;
      }
    }
    return null;
  }

  bool _groupMatchesDateAndStatus(List<TransactionRequestModel> group) {
    if (_dateFrom != null || _dateTo != null) {
      final inRange = TransactionRequestFilterUtils.apply(
        group,
        searchQuery: '',
        statusFilter: null,
        dateFrom: _dateFrom,
        dateTo: _dateTo,
        useOrderPanelDate: true,
      );
      if (inRange.isEmpty) return false;
    }
    if (_statusFilter != null && _statusFilter!.isNotEmpty) {
      if (!group.any((r) => r.status == _statusFilter)) return false;
    }
    return true;
  }

  List<List<TransactionRequestModel>> _groupsMatchingSearch({
    bool applyScope = true,
  }) {
    final query = _searchCtrl.text.trim();
    return _allOrderGroups.where((group) {
      if (!_groupMatchesDateAndStatus(group)) return false;
      if (applyScope && !orderGroupMatchesScope(group, _scope)) return false;
      if (query.isNotEmpty &&
          !group.any((line) =>
              TransactionRequestFilterUtils.matchesSearch(line, query))) {
        return false;
      }
      return true;
    }).toList();
  }

  String? _initialLineForSearch(List<TransactionRequestModel> group) {
    final query = _searchCtrl.text.trim();
    if (query.isEmpty) return null;
    final matchingLines = group
        .where(
            (line) => TransactionRequestFilterUtils.matchesSearch(line, query))
        .toList();
    return adminOrderProviders(matchingLines).values.singleOrNull?.first.id;
  }

  List<List<TransactionRequestModel>> get _displayGroups {
    var groups = _groupsMatchingSearch();
    if (_showMorosoChip && _morosoOnly) {
      groups = groups.where((g) => g.any((r) => r.esPedidoMoroso)).toList();
    }
    groups = filterOrderGroupsBySignals(
      groups,
      creditOnly: _creditOnly,
      replacementOnly: _replacementOnly,
    );
    if (_pendingOnly) {
      groups =
          groups.where((g) => OrderListEntry(g).awaitingConfirmation).toList();
    }
    groups = groups
        .where(_groupMatchesPayment)
        .where(_groupMatchesFulfillment)
        .toList();
    if (_pendingFirst) groups = prioritizePendingOrders(groups);
    return groups;
  }

  List<TransactionRequestModel> _pendingSuspendedLines(
    List<TransactionRequestModel> group,
  ) {
    final blockedSuppliers = {
      for (final line in group)
        if (line.hasBillingOrPaymentForSuspendedCancellation) line.ownerId,
    };
    return group
        .where((line) =>
            line.puedeAnularPorCuentaSuspendida &&
            !blockedSuppliers.contains(line.ownerId))
        .toList();
  }

  Future<void> _cancelSuspendedGroup(
    BuildContext context,
    List<TransactionRequestModel> visibleGroup, {
    String? scopeBadge,
  }) async {
    if (_anularMotolinkBusyId != null) return;
    final anchor = visibleGroup.first;
    final groupId = anchor.checkoutGroupId ?? anchor.originalCheckoutGroupId;
    final siblings = groupId == null
        ? visibleGroup
        : _rows
            .where((line) =>
                line.aliadoId == anchor.aliadoId &&
                (line.checkoutGroupId ?? line.originalCheckoutGroupId) ==
                    groupId)
            .toList();
    final candidates = _pendingSuspendedLines(siblings);
    final messenger = ScaffoldMessenger.of(context);
    if (candidates.isEmpty) {
      messenger.showSnackBar(const SnackBar(
        content: Text('No hay partidas pendientes sin factura ni pago.'),
      ));
      return;
    }

    final suppliers = {
      for (final line in candidates)
        line.ownerId: line.ownerBusinessName ?? 'Proveedor',
    };
    final visibleProviders = {for (final line in visibleGroup) line.ownerId};
    final focusedSupplierId = visibleProviders.length == 1 &&
            suppliers.containsKey(visibleProviders.first)
        ? visibleProviders.first
        : null;
    final totalProvidersCount =
        {for (final line in siblings) line.ownerId}.length;
    final result = await showAdminMotolinkAnulaPedidoDialog(
      context,
      scopeBadge: scopeBadge,
      suppliers: suppliers,
      initialSupplierId: focusedSupplierId,
      scopeBadgeBuilder: (selectedId) => adminCancelScopeSummary(
        eligibleSuppliers: suppliers,
        selectedSupplierId: selectedId,
        totalProvidersCount: totalProvidersCount,
      ).badge,
      descriptionBuilder: (selectedId) {
        final summary = adminCancelScopeSummary(
          eligibleSuppliers: suppliers,
          selectedSupplierId: selectedId,
          totalProvidersCount: totalProvidersCount,
        );
        return 'La cuenta del minorista está suspendida. ${summary.detail} '
            'Se cancelarán únicamente partidas pendientes sin factura ni pago. '
            'La cuenta seguirá suspendida.';
      },
      confirmLabelBuilder: (selectedId) => adminCancelScopeSummary(
        eligibleSuppliers: suppliers,
        selectedSupplierId: selectedId,
        totalProvidersCount: totalProvidersCount,
      ).confirmLabel,
      description: 'La cuenta del minorista está suspendida. '
          'Se cancelarán las partidas pendientes sin factura ni pago '
          'del almacén seleccionado. La cuenta seguirá suspendida.',
    );
    if (result == null || !mounted || _anularMotolinkBusyId != null) return;

    setState(() => _anularMotolinkBusyId = anchor.id);
    try {
      final count = await OrdersService.adminAnulaPendientesCuentaSuspendida(
        requestIds: [
          for (final line in candidates)
            if (result.supplierId == null || line.ownerId == result.supplierId)
              line.id,
        ],
        motivo: result.motivo,
      );
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(count == 1
            ? 'Se anuló 1 partida pendiente.'
            : 'Se anularon $count partidas pendientes.'),
      ));
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('No se pudo anular: $e')));
    } finally {
      if (mounted) setState(() => _anularMotolinkBusyId = null);
    }
  }

  Future<void> _cancelGroup(
    BuildContext context,
    List<TransactionRequestModel> group,
  ) async {
    final assessment = evaluateAdminOrderCancel(group);
    switch (assessment.kind) {
      case AdminOrderCancelKind.suspendedPending:
        await _cancelSuspendedGroup(
          context,
          group,
          scopeBadge: assessment.scopeBadgeLabel,
        );
        return;
      case AdminOrderCancelKind.activeOrderAnnulment:
        final anchor = group.firstWhere(
          (line) => line.motolinkPuedeAnularComoAdmin,
          orElse: () => group.first,
        );
        await _anularPedidoPorMotolink(
          context,
          anchor,
          groupLines: group,
          assessment: assessment,
        );
        return;
      case AdminOrderCancelKind.blockedPendingActiveAccount:
      case AdminOrderCancelKind.blockedSuspendedWithBilling:
      case AdminOrderCancelKind.requiresIncidentDelivered:
      case AdminOrderCancelKind.alreadyCancelled:
        final openRecommended = await showAdminOrderCancelBlockedDialog(
          context,
          assessment: assessment,
          orderReference: OrderListEntry(group).reference,
        );
        if (!mounted || !openRecommended) return;
        _openGroupAtSection(
          group,
          assessment.recommendedSection ?? OrderNotificationSection.tracking,
        );
        return;
    }
  }

  bool _groupHasOperational(List<TransactionRequestModel> g) => g.any(
        (r) => TransactionRequestStatus.isAdminBandejaOperational(r.status),
      );

  bool _groupCanAnular(List<TransactionRequestModel> group) =>
      _pendingSuspendedLines(group).isNotEmpty || _canCancelOrder(group);

  /// Pedido (una o varias partidas) anulable por Admin vía RPC de grupo.
  bool _canCancelOrder(List<TransactionRequestModel> group) {
    final anulables =
        group.where((line) => line.motolinkPuedeAnularComoAdmin).toList();
    return anulables.isNotEmpty;
  }

  String _adminAnulaErrorMessage(Object error) {
    final raw = error.toString();
    if (raw.contains('varias partidas') ||
        raw.contains('anulación individual')) {
      return 'Este pedido tiene varias partidas. Actualiza la app o aplica la '
          'migración de anulación por carrito; luego anula de nuevo el pedido completo.';
    }
    if (raw.contains('no entregado') ||
        raw.contains('en este estado') ||
        raw.contains('en curso')) {
      return 'No se puede anular este pedido en su estado actual.';
    }
    final match = RegExp(r'message:\s*([^,\)]+)').firstMatch(raw);
    if (match != null) {
      final extracted = match.group(1)?.trim();
      if (extracted != null && extracted.isNotEmpty) return extracted;
    }
    return raw;
  }

  Future<void> _anularPedidoPorMotolink(
    BuildContext context,
    TransactionRequestModel r, {
    List<TransactionRequestModel>? groupLines,
    AdminOrderCancelAssessment? assessment,
  }) async {
    if (_anularMotolinkBusyId != null) return;
    final passedLines = groupLines ?? [r];
    final groupId = r.checkoutGroupId ?? r.originalCheckoutGroupId;
    final fullCheckoutLines = groupId == null
        ? passedLines
        : _rows
            .where((line) =>
                line.aliadoId == r.aliadoId &&
                (line.checkoutGroupId ?? line.originalCheckoutGroupId) ==
                    groupId)
            .toList();
    final effectiveFullGroup =
        fullCheckoutLines.isNotEmpty ? fullCheckoutLines : passedLines;
    final eval = assessment ?? evaluateAdminOrderCancel(effectiveFullGroup);
    final eligibleSuppliers =
        adminAnulableSuppliersForGroup(effectiveFullGroup);
    final totalProvidersCount =
        {for (final line in effectiveFullGroup) line.ownerId}.length;
    final passedProviders = {for (final line in passedLines) line.ownerId};
    final initialSupplierId = passedProviders.length == 1 &&
            eligibleSuppliers.containsKey(passedProviders.first)
        ? passedProviders.first
        : (eligibleSuppliers.containsKey(r.ownerId)
            ? r.ownerId
            : (eligibleSuppliers.isNotEmpty
                ? eligibleSuppliers.keys.first
                : null));

    final m = await showAdminMotolinkAnulaPedidoDialog(
      context,
      suppliers: eligibleSuppliers,
      initialSupplierId: initialSupplierId,
      scopeBadge: eval.scopeBadgeLabel,
      scopeBadgeBuilder: (selectedId) => adminCancelScopeSummary(
        eligibleSuppliers: eligibleSuppliers,
        selectedSupplierId: selectedId,
        totalProvidersCount: totalProvidersCount,
      ).badge,
      descriptionBuilder: (selectedId) {
        final summary = adminCancelScopeSummary(
          eligibleSuppliers: eligibleSuppliers,
          selectedSupplierId: selectedId,
          totalProvidersCount: totalProvidersCount,
        );
        final affectedLines = adminAnulableLinesForScope(
          effectiveFullGroup,
          supplierId: selectedId,
        );
        final countLabel = affectedLines.length == 1
            ? '1 partida elegible'
            : '${affectedLines.length} partidas elegibles';
        return '${summary.detail} ($countLabel). '
            'Se notificará a la tienda minorista y al proveedor afectado. '
            'Si ya se había descontado inventario, se reintegra la cantidad.';
      },
      confirmLabelBuilder: (selectedId) => adminCancelScopeSummary(
        eligibleSuppliers: eligibleSuppliers,
        selectedSupplierId: selectedId,
        totalProvidersCount: totalProvidersCount,
      ).confirmLabel,
      onRegisterDeliveryFailure: eval.canRegisterDeliveryFailure
          ? () => _openGroupAtSection(
                passedLines,
                OrderNotificationSection.incidents,
                lineId: r.id,
              )
          : null,
      description:
          'Se anularán las partidas elegibles del almacén seleccionado. '
          'Se notificará a la tienda minorista y al proveedor afectado. '
          'Si ya se había descontado inventario, se reintegra la cantidad.',
    );
    if (m == null || !context.mounted || _anularMotolinkBusyId != null) return;

    final chosenSupplierId = m.supplierId;
    final rpcScope = chosenSupplierId == null ? 'checkout' : 'provider';
    final targetLines = adminAnulableLinesForScope(
      effectiveFullGroup,
      supplierId: chosenSupplierId,
    );
    final targetAnchor = targetLines.isNotEmpty
        ? targetLines.first
        : passedLines.firstWhere(
            (line) =>
                chosenSupplierId == null || line.ownerId == chosenSupplierId,
            orElse: () => r,
          );

    setState(() => _anularMotolinkBusyId = targetAnchor.id);
    try {
      await SupabaseService.adminAnulaPedidoPorMotolink(
        transactionRequestId: targetAnchor.id,
        motivo: m.motivo,
        scope: rpcScope,
      );
      if (!context.mounted) return;
      final providerLabel =
          chosenSupplierId == null ? null : eligibleSuppliers[chosenSupplierId];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            rpcScope == 'checkout' && eligibleSuppliers.length > 1
                ? 'Pedido completo anulado (${eligibleSuppliers.length} almacenes elegibles). Se notificó a las partes.'
                : (providerLabel != null
                    ? 'Almacén $providerLabel anulado. Se notificó a las partes.'
                    : 'Pedido anulado. Se notificó a las partes.'),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _load(silent: true);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('No se pudo anular: ${_adminAnulaErrorMessage(e)}')),
      );
    } finally {
      if (mounted) setState(() => _anularMotolinkBusyId = null);
    }
  }

  Future<void> _marcarEnTransito(
    BuildContext context,
    TransactionRequestModel r,
  ) async {
    try {
      await SupabaseService.adminMarcaPedidoEnTransito(requestId: r.id);
      if (!context.mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      await SchedulerBinding.instance.endOfFrame;
      await Future<void>.delayed(Duration.zero);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pedido marcado en tránsito.')),
      );
      await _load(silent: true);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  Widget _buildOperationalSingleFooter(
    BuildContext context,
    TransactionRequestModel r, {
    required bool showCancel,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showCancel) ...[
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _anularMotolinkBusyId != null
                      ? null
                      : () => _anularPedidoPorMotolink(context, r),
                  icon: _anularMotolinkBusyId == r.id
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.gpp_bad_outlined,
                          size: 20, color: Colors.red.shade800),
                  label: Text(
                    _anularMotolinkBusyId == r.id
                        ? 'Anulando…'
                        : 'Anular pedido (B2B Conecta)',
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red.shade800,
                  ),
                ),
              ),
              const ProfileInfoIcon(
                title: 'Anular pedido',
                message: OrderSectionHelp.adminAnularPedido,
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (r.status == TransactionRequestStatus.enTransito ||
            r.status == TransactionRequestStatus.entregado)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: EfectivoRespaldoRegistrar(
              request: r,
              onRegistered: _silentRefresh,
            ),
          ),
        if (r.status == TransactionRequestStatus.pendiente ||
            r.status == TransactionRequestStatus.aprobadoAdmin ||
            r.status == TransactionRequestStatus.enPreparacion ||
            r.status == TransactionRequestStatus.pedidoListo)
          AdminOrderPreTransitSection(
            request: r,
            onRefresh: _silentRefresh,
            onMarcarEnTransito: () => _marcarEnTransito(context, r),
          ),
        if ((r.hasFacturaB2bParaMinorista ||
                r.hasComprobantePago ||
                r.esPagoContraEntrega) &&
            (r.status == TransactionRequestStatus.enTransito ||
                r.status == TransactionRequestStatus.entregado))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AdminPagoRevisionSection(
              request: r,
              onRefresh: _silentRefresh,
              highlightEntregadoPagado: orderGroupFullyDeliveredAndPaid([r]),
            ),
          ),
        OrderReturnButtons(
          lines: [r],
          allowReplyAsAliado: false,
          allowReplyAsImportador: false,
        ),
      ],
    );
  }

  Widget _buildClosedSingleFooter(TransactionRequestModel primary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_morosidadFlags != null && primary.esPedidoMoroso) ...[
          AdminAliadoMorosidadActions(
            aliadoId: primary.aliadoId,
            aliadoName: primary.aliadoBusinessName ?? 'Tienda minorista',
            pedidosSuspendidosMorosidad: _morosidadFlags?[primary.aliadoId]
                    ?.pedidosSuspendidosMorosidad ??
                false,
            onChanged: _silentRefresh,
          ),
          const SizedBox(height: 10),
        ],
        if (primary.hasFacturaB2bParaMinorista ||
            primary.hasComprobantePago ||
            primary.esPagoContraEntrega)
          AdminPagoRevisionSection(
            request: primary,
            onRefresh: _silentRefresh,
            highlightEntregadoPagado:
                orderGroupFullyDeliveredAndPaid([primary]),
          ),
        EfectivoRespaldoRegistrar(
          request: primary,
          onRegistered: _silentRefresh,
        ),
        OrderReturnButtons(
          lines: [primary],
          allowReplyAsAliado: false,
          allowReplyAsImportador: false,
        ),
      ],
    );
  }

  Widget _buildExpandedFooter(
    BuildContext context,
    List<TransactionRequestModel> lines, {
    required bool isCheckoutGroup,
  }) {
    if (isCheckoutGroup) {
      final morosoFooter = _morosidadFlags != null &&
              _showMorosoChip &&
              adminCheckoutGroupEsMoroso(lines)
          ? AdminAliadoMorosidadActions(
              aliadoId: adminCheckoutGroupMorosoRef(lines).aliadoId,
              aliadoName:
                  adminCheckoutGroupMorosoRef(lines).aliadoBusinessName ??
                      'Tienda minorista',
              pedidosSuspendidosMorosidad:
                  _morosidadFlags?[adminCheckoutGroupMorosoRef(lines).aliadoId]
                          ?.pedidosSuspendidosMorosidad ??
                      false,
              onChanged: _silentRefresh,
            )
          : null;
      final showCancel = !_mobile && _canCancelOrder(lines);
      final anchor = lines.firstWhere(
        (line) => line.motolinkPuedeAnularComoAdmin,
        orElse: () => lines.first,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showCancel) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _anularMotolinkBusyId != null
                        ? null
                        : () => _anularPedidoPorMotolink(
                              context,
                              anchor,
                              groupLines: lines,
                            ),
                    icon: _anularMotolinkBusyId == anchor.id
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.gpp_bad_outlined,
                            size: 20,
                            color: Theme.of(context).colorScheme.error,
                          ),
                    label: Text(
                      _anularMotolinkBusyId == anchor.id
                          ? 'Anulando…'
                          : 'Anular pedido (B2B Conecta)',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                const ProfileInfoIcon(
                  title: 'Anular pedido',
                  message: OrderSectionHelp.adminAnularPedido,
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          AdminCheckoutGroupExpandedSection(
            lines: lines,
            onRefresh: _silentRefresh,
            onMarcarEnTransito: _groupHasOperational(lines)
                ? (r) => _marcarEnTransito(context, r)
                : null,
            morosidadFooter: morosoFooter,
          ),
        ],
      );
    }

    final r = lines.single;
    if (TransactionRequestStatus.isAdminBandejaClosed(r.status)) {
      return _buildClosedSingleFooter(r);
    }
    return _buildOperationalSingleFooter(
      context,
      r,
      showCancel: !_mobile && _canCancelOrder(lines),
    );
  }

  Widget _headerSearch({
    required int filterCount,
    bool autofocus = false,
    VoidCallback? onSearch,
    VoidCallback? onFilters,
  }) =>
      AliadoHeaderSearch(
        controller: _searchCtrl,
        hint: 'Buscar pedido, tienda o SKU…',
        searchLabel: 'Buscar pedidos',
        filterLabel: 'Filtros de pedidos',
        filterCount: filterCount,
        autofocus: autofocus,
        onSearch:
            onSearch ?? () => FocusManager.instance.primaryFocus?.unfocus(),
        onFilters: onFilters ?? _openPedidosFiltersSheet,
        onChanged: (_) => setState(() => _expandedRequestId = null),
        onClear: () => setState(() {
          _searchCtrl.clear();
          _expandedRequestId = null;
        }),
      );

  Future<void> _openCompactSearch(int filterCount) async {
    final filters = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
          child: _headerSearch(
            filterCount: filterCount,
            autofocus: true,
            onSearch: () => Navigator.pop(sheet, false),
            onFilters: () => Navigator.pop(sheet, true),
          ),
        ),
      ),
    );
    if (mounted && filters == true) await _openPedidosFiltersSheet();
  }

  @override
  Widget build(BuildContext context) {
    if (!_mobile && _loading && _rows.isEmpty) {
      return const AdminListSkeleton();
    }
    if (!_mobile && _error != null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(_error!),
                    ),
                    TextButton(
                        onPressed: _load, child: const Text('Reintentar')),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }
    // Aunque la consulta del alcance actual venga vacía (p. ej. solo hay
    // entregados y estamos en «En curso»), hay que mostrar la barra de alcance
    // para poder cambiar a Entregados / Cancelados / Todos.
    final groups = _displayGroups;
    final filterBadge = _currentFiltersDraft().activePanelFilterCount;
    final filterCount = filterBadge +
        _paymentFilters.length +
        _fulfillmentFilters.length +
        (_pendingOnly ? 1 : 0) +
        (_scope != PedidosListScope.enCurso && !_pendingOnly ? 1 : 0);
    final activeFilterChips = _buildActiveFilterChipsRow();
    final pendingBase = filterOrderGroupsBySignals(
      _groupsMatchingSearch(applyScope: false),
      creditOnly: _creditOnly,
      replacementOnly: _replacementOnly,
    );
    final pendingCount =
        pendingBase.where((g) => OrderListEntry(g).awaitingConfirmation).length;

    return OrderWorkspace(
      compactDesktopDetail: true,
      viewerRole: AppHomeRole.administrador,
      groups: groups,
      selectedKey: _expandedRequestId,
      selectedGroup: _selectedFullGroup,
      onSelect: (key) {
        FocusManager.instance.primaryFocus?.unfocus();
        final group = _allOrderGroups
            .where((g) => checkoutGroupExpandKey(g) == key)
            .firstOrNull;
        setState(() {
          _expandedRequestId = key;
          _initialOrderLineId =
              group == null ? null : _initialLineForSearch(group);
        });
      },
      onClose: () => setState(() => _expandedRequestId = null),
      onClearFilters: _clearFilters,
      loading: _loading,
      onRefresh: _load,
      emptyMessage: _error != null && groups.isEmpty
          ? 'No pudimos cargar los pedidos.'
          : _loading && groups.isEmpty
              ? 'Cargando pedidos…'
              : groups.isEmpty
                  ? (_pendingOnly
                      ? 'No hay pedidos por gestionar.'
                      : _emptyMessage)
                  : null,
      canCancelGroup: _groupCanAnular,
      onCancelGroup: (g) => _cancelGroup(context, g),
      resetKey: Object.hash(
        _scope,
        _pendingOnly,
        _pendingFirst,
        _statusFilter,
        _morosoOnly,
        _creditOnly,
        _replacementOnly,
        _dateFrom,
        _dateTo,
        _searchCtrl.text,
        Object.hashAll(_paymentFilters),
        Object.hashAll(_fulfillmentFilters),
      ),
      detailBuilder: (group) => _orderDetail(context, group),
      mobileRowBuilder: _mobile
          ? (entry, open) => AdminMobileOrderSummary(
                entry: entry,
                onOpen: open,
                canCancel: _groupCanAnular(entry.lines),
                onCancel: () => _cancelGroup(context, entry.lines),
              )
          : null,
      mobileDetailBuilder:
          _mobile ? (group) => _orderDetail(context, group) : null,
      headerBuilder: !_mobile
          ? null
          : (progress, _) => widget.mobileHeaderBuilder!(
                _headerSearch(filterCount: filterCount),
                () => _openCompactSearch(filterCount),
                progress,
              ),
      controls: LayoutBuilder(
        builder: (context, constraints) {
          if (_mobile) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OrdersListHeading(count: groups.length, countOnly: true),
                OrderPriorityControls(
                  compact: true,
                  glassSort: true,
                  scope: _scope,
                  onScope: _onScopeChanged,
                  pendingOnly: _pendingOnly,
                  pendingCount: pendingCount,
                  onPending: _showPendingOrders,
                  pendingFirst: _pendingFirst,
                  onSort: (value) => setState(() => _pendingFirst = value),
                ),
                if (activeFilterChips != null) activeFilterChips,
                if (_error != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                        onPressed: _load, child: const Text('Reintentar')),
                  ),
              ],
            );
          }
          final mobile = constraints.maxWidth < AppBreakpoints.mobileMenu;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OrdersListHeading(
                  count: groups.length, pendingCount: pendingCount),
              OrderPriorityControls(
                search: (tools) => OrderListFilterBar(
                  inlineTools: tools,
                  softStyle: true,
                  searchFillColor:
                      Theme.of(context).brightness == Brightness.light
                          ? B2BThemeExtension.of(context).surfaceCard
                          : null,
                  searchController: _searchCtrl,
                  onSearchChanged: (_) => setState(() {
                    _expandedRequestId = null;
                  }),
                  hintText: 'Buscar pedido, taller, RIF o SKU…',
                  padding: EdgeInsets.zero,
                  onFilters: _openPedidosFiltersSheet,
                  activeFilterCount: filterCount,
                  filterButtonLabel: mobile ? 'Filtrar' : 'Filtros',
                ),
                extra: TextButton.icon(
                  onPressed: () =>
                      setState(() => _showQuickFilters = !_quickFiltersVisible),
                  icon: Icon(_quickFiltersVisible
                      ? Icons.expand_less
                      : Icons.expand_more),
                  label: Text(_paymentFilters.isEmpty &&
                          _fulfillmentFilters.isEmpty
                      ? 'Pago y envío'
                      : 'Pago y envío (${_paymentFilters.length + _fulfillmentFilters.length})'),
                ),
                scope: _scope,
                onScope: _onScopeChanged,
                pendingOnly: _pendingOnly,
                pendingCount: pendingCount,
                onPending: _showPendingOrders,
                pendingFirst: _pendingFirst,
                onSort: (value) => setState(() => _pendingFirst = value),
              ),
              if (!mobile) ...[
                if (_quickFiltersVisible)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final e in const [
                          ('aprobado', 'Aprobado'),
                          ('pendiente', 'Pago pendiente'),
                          ('pago_movil', 'Pago Móvil'),
                          ('divisas', 'Divisas'),
                        ]) ...[
                          B2bDataTableFilterPill(
                            label: e.$2,
                            selected: _paymentFilters.contains(e.$1),
                            onTap: () => _togglePaymentFilter(e.$1),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Builder(
                          builder: (context) {
                            final t = B2BThemeExtension.of(context);
                            return Container(
                              width: 1,
                              height: 22,
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              color: t.borderSubtle,
                            );
                          },
                        ),
                        const SizedBox(width: 6),
                        for (final e in const [
                          ('revision', 'Nuevo en revisión'),
                          ('preparacion', 'En preparación'),
                          ('transito', 'En tránsito'),
                          ('entregado', 'Entregado'),
                        ]) ...[
                          B2bDataTableFilterPill(
                            label: e.$2,
                            selected: _fulfillmentFilters.contains(e.$1),
                            onTap: () => _toggleFulfillmentFilter(e.$1),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
              ] else ...[
                Align(
                  alignment: Alignment.centerRight,
                  child: PopupMenuButton<bool>(
                    tooltip: 'Ordenar pedidos',
                    initialValue: _pendingFirst,
                    onSelected: (v) => setState(() => _pendingFirst = v),
                    itemBuilder: (_) => [
                      CheckedPopupMenuItem(
                        value: true,
                        checked: _pendingFirst,
                        child: const Text('Pendientes primero'),
                      ),
                      CheckedPopupMenuItem(
                        value: false,
                        checked: !_pendingFirst,
                        child: const Text('Orden habitual'),
                      ),
                    ],
                    child: Builder(
                      builder: (context) {
                        final t = B2BThemeExtension.of(context);
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.swap_vert,
                                  size: 18, color: t.textSecondary),
                              const SizedBox(width: 4),
                              Text(
                                _pendingFirst
                                    ? 'Pendientes primero'
                                    : 'Orden habitual',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: t.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
              if (activeFilterChips != null) activeFilterChips,
            ],
          );
        },
      ),
    );
  }

  Widget _orderDetail(
    BuildContext context,
    List<TransactionRequestModel> group,
  ) {
    final expandKey = checkoutGroupExpandKey(group);
    return AdminExpandableOrderCard(
      key: ValueKey<String>('admin-order-detail-card-$expandKey'),
      workspaceDetail: true,
      request: group.first,
      checkoutGroupLines: group.length > 1 ? group : null,
      initialOrderLineId: _initialOrderLineId,
      targetSection: _targetNotificationSection,
      targetSectionSerial: _targetSectionSerial,
      expanded: true,
      onToggle: () {
        OrderFloatingChat.close();
        setState(() {
          _expandedRequestId = null;
          _targetNotificationSection = null;
        });
      },
      statusLabel: adminCheckoutGroupStatusLabel(group),
      mobileWorkspace: _mobile,
      onMobileCancel: _mobile && _anularMotolinkBusyId == null
          ? () => _cancelGroup(context, group)
          : null,
      checkoutAction: _pendingSuspendedLines(group).isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                onPressed: _anularMotolinkBusyId == null
                    ? () => _cancelSuspendedGroup(context, group)
                    : null,
                icon: const LucideIcon(LucideGlyph.circlePause, size: 18),
                label: const Text('Anular pendientes de cuenta suspendida'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
      expandedFooter: (lines) => _buildExpandedFooter(
        context,
        lines,
        isCheckoutGroup: lines.length > 1,
      ),
      onRequestMutated: _silentRefresh,
    );
  }
}
