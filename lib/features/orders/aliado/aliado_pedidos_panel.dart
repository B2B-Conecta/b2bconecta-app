import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import '../shared/order_priority_controls.dart';
import 'package:flutter/material.dart';

import 'aliado_pedidos_filters_draft.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_search.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/orders/shared/aliado_order_grouping.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';
import 'package:motolink_pro_app/core/notifications/notification_related_order_match.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/features/payments/motolink_volume_discount.dart';
import 'aliado_importador_factura_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_actions_flow_copy.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_payment_flow_copy.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_vocab.dart';
import 'package:motolink_pro_app/features/orders/shared/importer_order_date.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_filter_utils.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'mobile_cancel_order_screen.dart';
import 'aliado_expandable_order_card.dart';
import 'aliado_order_detail_view.dart';
import 'aliado_confirmar_recepcion_section.dart';
import 'aliado_order_cod_banner.dart';
import 'aliado_order_transport_status.dart';
import 'package:motolink_pro_app/features/reputation/aliado_experience_utils.dart';
import 'package:motolink_pro_app/features/payments/aliado_order_pago_section.dart';
import 'package:motolink_pro_app/features/payments/mobile_supplier_payment_screen.dart';
import 'package:motolink_pro_app/features/orders/shared/order_payment_pricing.dart';
import 'package:motolink_pro_app/features/reputation/order_rating_sheet.dart';
import 'aliado_qty_adjustment_actions.dart';
import 'package:motolink_pro_app/features/orders/shared/b2b_orders_panel_layout.dart';
import 'package:motolink_pro_app/features/payments/aliado_multi_importer_payment.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/features/orders/shared/order_card_collapsible_layout.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';
import 'package:motolink_pro_app/features/orders/shared/order_replacement_tracker.dart';
import 'package:motolink_pro_app/features/orders/shared/order_return_buttons.dart';
import 'package:motolink_pro_app/features/orders/shared/order_return_rules.dart';
import 'package:motolink_pro_app/features/orders/shared/moroso_order_visual.dart';
import 'aliado_pedidos_filters_sheet.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_filter_bar.dart';
import 'package:motolink_pro_app/features/orders/shared/order_status_label.dart';
import 'package:motolink_pro_app/features/orders/shared/order_signal_filters.dart';
import 'package:motolink_pro_app/features/orders/shared/pedidos_scope_bar.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_list_heading.dart';
import 'package:motolink_pro_app/features/orders/shared/order_workspace.dart';

class AliadoPedidosPanel extends StatefulWidget {
  const AliadoPedidosPanel({super.key, this.brandedHeaderBuilder});

  final Widget Function(
          Widget? footer, VoidCallback? onSearchTap, double progress)?
      brandedHeaderBuilder;

  @override
  State<AliadoPedidosPanel> createState() => _AliadoPedidosPanelState();
}

class _AliadoPedidosPanelState extends State<AliadoPedidosPanel> {
  List<TransactionRequestModel> _rows = [];
  ProfileModel? _profile;
  bool _loading = true;
  String? _error;
  String? _expandedRequestId;
  late final TextEditingController _searchCtrl;
  String? _statusFilter;
  bool _pendingOnly = false;
  bool _pendingFirst = true;
  PedidosListScope _scope = PedidosListScope.todos;
  bool _morosoOnly = false;
  bool _creditOnly = false;
  bool _replacementOnly = false;
  DateTime? _dateFrom;
  DateTime? _dateTo;
  String? _entregaBusyId;
  String? _cancelarBusyId;
  RealtimeChannel? _ordersChannel;
  Timer? _realtimeDebounce;
  String? _initialOrderLineId;
  OrderNotificationSection? _targetNotificationSection;
  int _targetSectionSerial = 0;

  static List<OrderStatusFilterOption> get _statusOptions =>
      TransactionRequestStatus.distinctFilterStatuses(
        TransactionRequestStatus.aliadoPedidosActivosYCerrados,
      )
          .map(
            (s) => OrderStatusFilterOption(
              status: s,
              label: orderStatusLabel(s),
            ),
          )
          .toList();

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController();
    _searchCtrl.addListener(_onSearchTextChanged);
    MainShellTabController.registerPedidosReload(
      () => _load(silent: true),
    );
    MainShellTabController.registerPedidosNotificationDeepLink(
      _onNotificationPedidosDeepLink,
    );
    _subscribeOrdersRealtime();
    _load();
  }

  void _subscribeOrdersRealtime() {
    if (_ordersChannel != null) return;
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return;
    final channel = SupabaseAccess.client.channel('aliado-pedidos-status-$uid');
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'transaction_requests',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'aliado_id',
        value: uid,
      ),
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
    MainShellTabController.registerPedidosReload(null);
    MainShellTabController.registerPedidosNotificationDeepLink(null);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onNotificationPedidosDeepLink() {
    if (MainShellTabController.peekPendingNotificationType() ==
        MainShellTabController.orderFromChatSource) {
      _clearFilters();
    }
    _prepareAliadoFiltersForNotificationDeepLink();
    final expanded = _tryApplyExpandFromPendingNotification();
    if (expanded ||
        MainShellTabController.peekPendingNotificationRelatedId() == null) {
      MainShellTabController.consumePendingNotificationType();
    }
    if (!_loading) _load(silent: true);
  }

  void _prepareAliadoFiltersForNotificationDeepLink() {
    final fromChat = MainShellTabController.peekPendingOpenOrderFromChat();
    if (fromChat && _searchCtrl.text.isNotEmpty) {
      _searchCtrl.clear();
    }
    final notifType = MainShellTabController.peekPendingNotificationType();
    final pending = MainShellTabController.peekPendingNotificationRelatedId();
    final match = pending == null
        ? null
        : findTransactionForNotificationRelatedId(_rows, pending);
    if (notifType == null && match == null && !fromChat) return;
    setState(() {
      if (fromChat) {
        _creditOnly = false;
        _replacementOnly = false;
        _dateFrom = null;
        _dateTo = null;
      }
      if (notifType == 'morosidad') {
        _morosoOnly = true;
        _pendingOnly = false;
        _scope = PedidosListScope.entregados;
      } else if (match != null) {
        _statusFilter = null;
        _morosoOnly = false;
        _pendingOnly = false;
        final fullGroup = _allOrderGroups
            .where((g) => g.any((l) => l.id == match.id))
            .firstOrNull;
        final logistic = orderLogisticSummary(fullGroup ?? [match]);
        _scope = logistic.isFullyDelivered
            ? PedidosListScope.entregados
            : logistic.isFullyCancelled
                ? PedidosListScope.cancelados
                : PedidosListScope.enCurso;
      } else {
        _statusFilter = null;
        _morosoOnly = false;
        _pendingOnly = false;
        _scope = PedidosListScope.todos;
      }
    });
  }

  void _reportMissingChatOrderIfNeeded() {
    if (!MainShellTabController.peekPendingOpenOrderFromChat()) return;
    if (_loading) return;
    if (MainShellTabController.peekPendingNotificationRelatedId() == null) {
      MainShellTabController.consumePendingOpenOrderFromChat();
      return;
    }
    if (_tryApplyExpandFromPendingNotification()) {
      MainShellTabController.consumePendingOpenOrderFromChat();
      return;
    }
    MainShellTabController.consumePendingOpenOrderFromChat();
    MainShellTabController.consumePendingNotificationRelatedId();
    showOrderChatNotice(orderChatUnavailableMessage);
  }

  bool _tryApplyExpandFromPendingNotification({bool reportMissing = false}) {
    final pending = MainShellTabController.peekPendingNotificationRelatedId();
    if (pending == null) return false;
    final candidates =
        MainShellTabController.peekPendingNotificationType() == 'morosidad'
            ? _rows.where((row) => row.esPedidoMoroso).toList()
            : _rows;
    final match =
        candidates.where((row) => row.id == pending.trim()).firstOrNull ??
            findTransactionForNotificationRelatedId(candidates, pending);
    if (match == null) {
      if (reportMissing && !_loading && mounted) {
        MainShellTabController.consumePendingNotificationRelatedId();
        MainShellTabController.consumePendingNotificationSection();
        MainShellTabController.consumePendingNotificationChannelAudience();
        MainShellTabController.consumePendingOpenOrderChat();
        if (MainShellTabController.peekPendingOpenOrderFromChat()) {
          MainShellTabController.consumePendingOpenOrderFromChat();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              'El pedido del aviso ya no está disponible en tu cuenta.',
            ),
          ),
        );
      }
      return false;
    }
    final openChat = MainShellTabController.consumePendingOpenOrderChat();
    final targetSection =
        MainShellTabController.consumePendingNotificationSection();
    MainShellTabController.consumePendingNotificationChannelAudience();
    MainShellTabController.consumePendingNotificationRelatedId();
    if (MainShellTabController.peekPendingOpenOrderFromChat()) {
      MainShellTabController.consumePendingOpenOrderFromChat();
    }
    final fullGroup = _allOrderGroups
        .where((g) => g.any((l) => l.id == match.id))
        .firstOrNull;
    final targetLines = fullGroup ?? [match];
    final supplierChunk = targetLines
        .where((l) => l.ownerId == match.ownerId)
        .toList(growable: false);
    final effectiveChunk = supplierChunk.isEmpty ? [match] : supplierChunk;

    OrderNotificationSection? effectiveSection = targetSection;
    String? fallbackMessage;
    if ((targetSection == OrderNotificationSection.invoice ||
            targetSection == OrderNotificationSection.payment) &&
        effectiveChunk.every(
          (l) =>
              l.status == TransactionRequestStatus.rechazado &&
              !l.hasFacturaB2bParaMinorista &&
              !l.hasComprobantePago,
        )) {
      effectiveSection = OrderNotificationSection.tracking;
      fallbackMessage =
          'La sección de pago o factura ya no está disponible para este pedido. Se abrió la ficha autorizada.';
    }

    setState(() {
      _expandedRequestId =
          fullGroup != null ? checkoutGroupExpandKey(fullGroup) : match.id;
      _initialOrderLineId = match.id;
      _targetNotificationSection = effectiveSection;
      _targetSectionSerial++;
    });

    if (fallbackMessage != null) {
      final msg = fallbackMessage;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(msg),
          ),
        );
      });
    }

    if (openChat || effectiveSection == OrderNotificationSection.chat) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        openOrderChatForNotification(
          context: context,
          rows: _rows,
          relatedId: pending,
          asAliado: true,
          onThreadChanged: _refreshExpandedCard,
        );
      });
    }
    return true;
  }

  void _tryExpandFromPendingNotification() {
    if (MainShellTabController.peekPendingNotificationRelatedId() == null) {
      return;
    }
    _prepareAliadoFiltersForNotificationDeepLink();
    _tryApplyExpandFromPendingNotification(reportMissing: true);
    MainShellTabController.consumePendingNotificationType();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final rows =
          await SupabaseService.fetchMyPedidosActivosYCerradosForAliado();
      final profile = await SupabaseService.fetchMyProfile();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _profile = profile;
        _loading = false;
      });
      _tryExpandFromPendingNotification();
      _reportMissingChatOrderIfNeeded();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  /// Refresca datos sin colapsar la ficha ni mostrar overlay de carga.
  Future<void> _refreshExpandedCard() => _load(silent: true);

  void _onSearchTextChanged() {
    if (mounted) setState(() => _expandedRequestId = null);
  }

  AliadoPedidosFiltersDraft _currentFiltersDraft() {
    return AliadoPedidosFiltersDraft(
      statusFilter: _statusFilter,
      morosoOnly: _morosoOnly,
      creditOnly: _creditOnly,
      replacementOnly: _replacementOnly,
      dateFrom: _dateFrom,
      dateTo: _dateTo,
    );
  }

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _statusFilter = null;
      _pendingOnly = false;
      _pendingOnly = false;
      _scope = PedidosListScope.todos;
      _morosoOnly = false;
      _creditOnly = false;
      _replacementOnly = false;
      _dateFrom = null;
      _dateTo = null;
    });
  }

  void _applyFiltersDraft(AliadoPedidosFiltersDraft draft) {
    setState(() {
      _expandedRequestId = null;
      if (draft.hasStatusFilter || draft.morosoOnly) {
        _pendingOnly = false;
        _scope = PedidosListScope.todos;
      }
      _pendingOnly = false;
      _statusFilter = draft.statusFilter;
      _morosoOnly = draft.morosoOnly;
      _creditOnly = draft.creditOnly;
      _replacementOnly = draft.replacementOnly;
      _dateFrom = draft.dateFrom;
      _dateTo = draft.dateTo;
    });
  }

  Future<void> _openPedidosFiltersSheet() async {
    final result = await AliadoPedidosFiltersSheet.show(
      context,
      initial: _currentFiltersDraft(),
      statusOptions: _statusOptions,
    );
    if (result == null || !mounted) return;
    _applyFiltersDraft(result);
  }

  String? _statusFilterLabel() {
    final s = _statusFilter;
    if (s == null || s.isEmpty) return null;
    for (final o in _statusOptions) {
      if (o.status == s) return o.label;
    }
    return TransactionRequestStatus.labelEs(s);
  }

  String _dateFilterChipLabel() {
    final from = _dateFrom;
    final to = _dateTo;
    if (from != null && to != null) {
      return '${formatAliadoPedidosFilterDate(from)} – ${formatAliadoPedidosFilterDate(to)}';
    }
    if (from != null) {
      return 'Desde ${formatAliadoPedidosFilterDate(from)}';
    }
    return 'Hasta ${formatAliadoPedidosFilterDate(to!)}';
  }

  Widget _activeFilterChip({
    required String label,
    required VoidCallback onDeleted,
    Color? accent,
  }) {
    final color = accent ?? AppColors.brandAccent;
    return InputChip(
      label: Text(label),
      deleteIcon: const MaterialLucideIcon(Icons.close, size: 16),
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

    final statusLabel = _statusFilterLabel();
    if (statusLabel != null) {
      chips.add(_activeFilterChip(
        label: statusLabel,
        onDeleted: () => setState(() => _statusFilter = null),
      ));
    }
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

    if (_creditOnly) {
      chips.add(_activeFilterChip(
          label: 'Saldo aplicado',
          onDeleted: () => setState(() => _creditOnly = false)));
    }
    if (_replacementOnly) {
      chips.add(_activeFilterChip(
          label: 'Cambio de producto',
          onDeleted: () => setState(() => _replacementOnly = false)));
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
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Agrupa siempre por identidad estable del pedido antes de aplicar filtros.
  List<List<TransactionRequestModel>> get _allOrderGroups {
    final sorted = List<TransactionRequestModel>.of(_rows)
      ..sort(ImporterOrderDate.compareByFechaReciente);
    return groupAliadoOrdersByCheckout(sorted);
  }

  bool _groupMatchesBaseFilters(List<TransactionRequestModel> group) {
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
    if (_morosoOnly && !group.any((r) => r.esPedidoMoroso)) return false;
    if (_statusFilter != null &&
        _statusFilter!.isNotEmpty &&
        !group.any((r) => r.status == _statusFilter)) {
      return false;
    }
    final query = _searchCtrl.text.trim();
    if (query.isNotEmpty &&
        !group.any((line) =>
            TransactionRequestFilterUtils.matchesSearch(line, query))) {
      return false;
    }
    return true;
  }

  List<TransactionRequestModel>? get _selectedFullGroup {
    final key = _expandedRequestId;
    if (key == null) return null;
    for (final group in _allOrderGroups) {
      if (_isSelectedGroup(group)) return group;
    }
    return null;
  }

  void _toggleExpand(String id) {
    setState(() {
      _expandedRequestId = _expandedRequestId == id ? null : id;
    });
  }

  bool _isSelectedGroup(List<TransactionRequestModel> group) {
    final key = _expandedRequestId;
    if (key == null) return false;
    return checkoutGroupExpandKey(group) == key ||
        group.any((line) => line.id == key);
  }

  Future<void> _abrirValoracionTrasCancelacionAliado(
    BuildContext context,
    List<TransactionRequestModel> g, {
    required String motivo,
  }) async {
    if (g.isEmpty) return;
    final ref = aliadoLineaReferenciaValoracion(g);
    final cg = (ref.checkoutGroupId ??
            ref.originalCheckoutGroupId ??
            g.first.checkoutGroupId)
        ?.trim();
    final imp = ref.ownerId.trim();
    final label = ref.displaySupplierName;

    if (!context.mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      showAliadoOrderRatingSheet(
        context,
        request: ref,
        onSubmitted: _refreshExpandedCard,
        bundleCheckoutGroupId: (cg != null && cg.isNotEmpty) ? cg : null,
        bundleImportadorId: imp.isNotEmpty ? imp : null,
        importadorLabel: label.isNotEmpty ? label : null,
        cancellationReason: motivo,
      );
    });
  }

  Future<void> _cancelarGrupoPendiente(
    BuildContext context,
    List<TransactionRequestModel> rows,
  ) async {
    if (_cancelarBusyId != null) return;
    final active = rows
        .where(
          (line) =>
              !line.isRetiredByQtyAdjustment &&
              line.status != TransactionRequestStatus.rechazado &&
              line.status.trim().toLowerCase() != 'cancelado' &&
              !line.canceladoPorAliado &&
              !line.anuladoPorMotolink,
        )
        .toList();
    final cancellable = active
        .where((line) => line.aliadoPuedeCancelarHastaFacturaProveedor)
        .toList();
    if (cancellable.isEmpty) return;
    setState(() => _cancelarBusyId = checkoutGroupExpandKey(rows));
    try {
      await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => MobileCancelOrderScreen(
                lines: cancellable,
                cancelLine: (line, reason) =>
                    SupabaseService.aliadoCancelaPedidoPendiente(
                        transactionRequestId: line.id, motivo: reason),
                cancelGroup: (supplierLines, reason) =>
                    SupabaseService.aliadoCancelaPedidoPendiente(
                        transactionRequestId: supplierLines.first.id,
                        motivo: reason),
                loadLines:
                    SupabaseService.fetchMyPedidosActivosYCerradosForAliado,
                onRate: (ratingContext, cancelled, reason) =>
                    _abrirValoracionTrasCancelacionAliado(
                        ratingContext, cancelled,
                        motivo: reason),
                onExplore: () {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                  MainShellTabController.navigateToAliadoCatalog();
                },
              )));
      if (mounted) await _refreshExpandedCard();
    } finally {
      if (mounted) setState(() => _cancelarBusyId = null);
    }
  }

  String _entregaBusyKeyForImportadorChunk(
    List<TransactionRequestModel> chunk,
    String? checkoutGroupId,
  ) {
    final imp = chunk.first.ownerId.trim();
    final cg = checkoutGroupId?.trim();
    if (cg != null && cg.isNotEmpty) return '$cg|$imp';
    return chunk.first.id;
  }

  List<TransactionRequestModel> _lineasEnTransitoOCerrables(
    List<TransactionRequestModel> chunk,
  ) {
    return chunk
        .where(
          (r) => r.puedeConfirmarRecepcionAliado,
        )
        .toList();
  }

  bool _puedeConfirmarRecepcionImportador(
    List<TransactionRequestModel> chunk,
  ) {
    final pend = _lineasEnTransitoOCerrables(chunk);
    if (pend.isEmpty) return false;
    return pend.every((r) => r.puedeConfirmarRecepcionAliado);
  }

  Future<void> _confirmarEntregaGrupoImportador(
    BuildContext context, {
    required List<TransactionRequestModel> chunk,
    required String? checkoutGroupId,
  }) async {
    final key = _entregaBusyKeyForImportadorChunk(chunk, checkoutGroupId);
    if (_entregaBusyId != null) return;
    setState(() => _entregaBusyId = key);
    try {
      final pagoPendienteAntes =
          chunk.any((r) => r.pagoMotolinkPendienteEnTransito);
      final cg = checkoutGroupId?.trim();
      final owner = chunk.first.ownerId.trim();
      if (cg != null && cg.isNotEmpty && owner.isNotEmpty) {
        // Una escritura por pedido × proveedor (todas las partidas confirmables).
        await SupabaseService.aliadoMarcarPedidosEntregadosImportadorEnGrupo(
          checkoutGroupId: cg,
          importadorId: owner,
        );
      } else {
        // Sin grupo: la RPC de una partida hace fan-out a hermanas del mismo proveedor.
        final anchor = chunk.firstWhere(
          (r) => r.puedeConfirmarRecepcionAliado,
          orElse: () => chunk.first,
        );
        await SupabaseService.aliadoMarcarPedidoEntregado(anchor.id);
      }
      MainShellTabController.notifyImporterInventoryReload();
      if (!context.mounted) return;
      if (pagoPendienteAntes) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              OrderReturnRules.receptionConfirmedPagoPendienteHint,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              OrderReturnRules.receptionConfirmedHint,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      await _refreshExpandedCard();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _entregaBusyId = null);
    }
  }

  Future<void> _confirmarEntrega(
    BuildContext context,
    TransactionRequestModel r,
  ) async {
    if (_entregaBusyId != null) return;
    setState(() => _entregaBusyId = r.id);
    try {
      final pagoPendienteAntes = r.pagoMotolinkPendienteEnTransito;
      await SupabaseService.aliadoMarcarPedidoEntregado(r.id);
      MainShellTabController.notifyImporterInventoryReload();
      if (!context.mounted) return;
      if (pagoPendienteAntes) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              OrderReturnRules.receptionConfirmedPagoPendienteHint,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              OrderReturnRules.receptionConfirmedHint,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      await _refreshExpandedCard();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _entregaBusyId = null);
    }
  }

  String _label(TransactionRequestModel r) =>
      orderListStatusLabel(r, aliadoViewer: true);

  String _labelGrupo(List<TransactionRequestModel> g) {
    if (g.isEmpty) return '';
    final logistic = orderLogisticStatusLabelCompact(
      g,
      role: AppHomeRole.aliado,
    );
    if (logistic == 'Entregado' ||
        logistic == 'Cancelado' ||
        logistic == 'Anulado' ||
        logistic == 'En curso' ||
        logistic.startsWith('Entrega parcial')) {
      return logistic;
    }
    final st0 = g.first.status;
    if (g.every((r) => r.status == st0)) return _label(g.first);
    return logistic;
  }

  bool _grupoPuedeCancelar(List<TransactionRequestModel> g) {
    final active = g
        .where(
          (r) =>
              !r.isRetiredByQtyAdjustment &&
              r.status != TransactionRequestStatus.rechazado &&
              r.status.trim().toLowerCase() != 'cancelado' &&
              !r.canceladoPorAliado &&
              !r.anuladoPorMotolink,
        )
        .toList();
    return active.isNotEmpty &&
        active.every((r) => r.aliadoPuedeCancelarHastaFacturaProveedor);
  }

  Widget _buildRecepcionLeading(
    BuildContext context,
    List<TransactionRequestModel> g,
  ) {
    final cg =
        (g.first.checkoutGroupId ?? g.first.originalCheckoutGroupId)?.trim();
    final bloques = aliadoRecepcionBloquesDesdePedido(
      lines: g,
      lineaPuedeConfirmar: (r) => r.puedeConfirmarRecepcionAliado,
      chunkPuedeConfirmar: _puedeConfirmarRecepcionImportador,
      busyKeyForChunk: (chunk) => _entregaBusyKeyForImportadorChunk(chunk, cg),
      entregaBusyId: _entregaBusyId,
      onConfirmarLinea: (r) => _confirmarEntrega(context, r),
      onConfirmarChunk: (chunk) => _confirmarEntregaGrupoImportador(
        context,
        chunk: chunk,
        checkoutGroupId: cg,
      ),
    );
    final confirmed = aliadoRecepcionConfirmadas(g);
    final hasChange = g.any((line) => line.postventaResolucion == 'cambio');
    final recepcion = AliadoConfirmarRecepcionSection(
      bloques: bloques,
      confirmedLines: confirmed,
    );
    if (!hasChange) return recepcion;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        recepcion,
        OrderReplacementTracker(
          lines: g,
          allowImporterAdvance: false,
          allowAliadoAdvance: true,
          onChanged: _refreshExpandedCard,
        ),
      ],
    );
  }

  Widget _wrapExpandedFooter(Widget child) => child;

  Iterable<Widget> _quantityProposals(
      List<TransactionRequestModel> lines) sync* {
    final displayed = <String>{};
    for (final line
        in lines.where((line) => line.qtyAdjustmentPendienteAliado)) {
      final proposalId = line.qtyAdjustmentProposalId;
      if (!displayed.add(proposalId ?? line.id)) continue;
      yield AliadoQtyAdjustmentActions(
        key: ValueKey('qty-adj-${proposalId ?? line.id}'),
        request: line,
        proposedLines: proposalId == null
            ? const []
            : lines
                .where((item) => item.qtyAdjustmentProposalId == proposalId)
                .toList(),
        onChanged: _refreshExpandedCard,
      );
    }
  }

  Widget _orderCardFooter(
    BuildContext context,
    List<TransactionRequestModel> g,
  ) {
    final isMulti = g.length > 1;

    if (!isMulti) {
      final r = g.single;
      final pagoSubtitle = r.aliadoPagoEstadoResumenEs?.trim();
      final sectionGap = B2bOrdersPanelLayout.sectionGap(
        MediaQuery.sizeOf(context).width,
      );
      return _wrapExpandedFooter(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (r.qtyAdjustmentPendienteAliado) ...[
              AliadoQtyAdjustmentActions(
                request: r,
                onChanged: _refreshExpandedCard,
              ),
              SizedBox(height: sectionGap),
            ],
            AliadoOrderCodBanner(lines: [r]),
            if (r.esPagoContraEntrega) SizedBox(height: sectionGap),
            AliadoOrderTransportStatus(lines: [r]),
            if (MediaQuery.sizeOf(context).width >=
                AppBreakpoints.mobileMenu) ...[
              SizedBox(height: sectionGap),
              _AliadoShippingCostSummary(request: r),
            ],
            SizedBox(height: sectionGap),
            OrderCardCollapsibleSection(
              title: OrderVocab.seccionPagoFactura,
              subtitle: pagoSubtitle?.isNotEmpty == true
                  ? pagoSubtitle!
                  : OrderPaymentFlowCopy.aliadoSeccionPagoSubtitulo,
              infoMessage: r.esPagoContraEntrega
                  ? OrderSectionHelp.pagoAliadoContraEntrega
                  : OrderSectionHelp.pagoAliadoMetodo,
              initiallyExpanded: r.hasFacturaB2bParaMinorista &&
                  !orderGroupFullyDeliveredAndPaid([r]),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AliadoImportadorFacturaSection(lines: [r], compact: true),
                  SizedBox(height: sectionGap + 4),
                  _PasarelaPagoMotoLinkCard(
                    lineCount: 1,
                    importerName: r.displaySupplierName,
                    montoRef: r.refBaseTotalForPago > 0
                        ? r.refBaseTotalForPago
                        : r.precioTotal,
                    previewLines: [r],
                    currencyLabel: r.amountCurrencyLabel,
                    childBuilder: (onMetodoPreview) => AliadoOrderPagoSection(
                      key: ValueKey<String>('pago-${r.id}'),
                      request: r,
                      profile: _profile,
                      onChanged: _refreshExpandedCard,
                      onPagoMetodoPreviewChanged: onMetodoPreview,
                      suppressPrimaryTitle: true,
                      suppressNegotiationIntro: true,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: sectionGap),
            OrderCardCollapsibleSection(
              title: 'Mensajes',
              subtitle: 'Hilo con B2B Conecta',
              infoMessage: OrderSectionHelp.chatPedido,
              initiallyExpanded: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OrderOpenChatButton(
                    relatedOrderIds: [r.id],
                    onPressed: () {
                      final counterpart = r.displaySupplierName;
                      showOrderChatSheet(
                        context: context,
                        transactionRequestId: r.id,
                        orderLines: [r],
                        allowReplyAsAliado: orderLinesAllowChatReply([r]),
                        allowReplyAsAdmin: false,
                        deliveryGrace: orderLinesChatDeliveryGrace([r]),
                        title: counterpart.isNotEmpty
                            ? 'Chat · $counterpart'
                            : 'Chat del pedido',
                        onThreadChanged: _refreshExpandedCard,
                      );
                    },
                  ),
                  OrderReturnButtons(
                    lines: [r],
                    allowReplyAsAliado: orderLinesAllowChatReply([r]),
                    allowReplyAsImportador: false,
                    showReplacementTracker: false,
                    onChanged: _refreshExpandedCard,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _multiImporterPanelContent(
    BuildContext context,
    List<TransactionRequestModel> chunk, {
    required int importerIndex,
    required int importerTotal,
    required String? bundleCheckoutGroupId,
  }) {
    final name = chunk.first.displaySupplierName;
    final subtotal = refSubtotalBloqueImportador(chunk);
    final disc = computeVolumeDiscountForLines(chunk);
    final cg = chunk.first.checkoutGroupId?.trim() ?? '';
    final usePagoUnificado = chunk.length > 1 &&
        cg.isNotEmpty &&
        chunk.every(
            (TransactionRequestModel r) => r.checkoutGroupId?.trim() == cg);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildAliadoRatingBar(
          context,
          chunk,
          bundleCheckoutGroupId: bundleCheckoutGroupId,
          importadorId: chunk.first.ownerId,
          importadorLabel: name,
          onExpandCard: null,
        ),
        if (disc != null) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: AppColors.successSurface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Text(
              disc.resumenEs,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.green.shade300
                    : Colors.green.shade900,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        AliadoOrderCodBanner(lines: chunk),
        if (chunk.any((l) => l.esPagoContraEntrega)) const SizedBox(height: 10),
        AliadoOrderTransportStatus(lines: chunk),
        if (MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu) ...[
          const SizedBox(height: 10),
          _AliadoShippingCostSummary(request: chunk.first),
        ],
        const SizedBox(height: 10),
        OrderCardCollapsibleSection(
          title: 'Pago e factura',
          subtitle: fasePagoBloqueLabelEs(fasePagoBloqueImportador(chunk)),
          infoMessage: chunk.any((l) => l.esPagoContraEntrega)
              ? OrderSectionHelp.pagoAliadoContraEntrega
              : OrderSectionHelp.pagoAliadoMetodo,
          initiallyExpanded: chunk.any((l) => l.hasFacturaB2bParaMinorista) &&
              !orderGroupFullyDeliveredAndPaid(chunk),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AliadoImportadorFacturaSection(lines: chunk, compact: true),
              const SizedBox(height: 20),
              _PasarelaPagoMotoLinkCard(
                lineCount: chunk.length,
                singleComprobantePorProveedor: usePagoUnificado,
                importerName: name,
                pagoIndex: importerIndex,
                pagoTotal: importerTotal,
                montoRef: subtotal,
                previewLines: usePagoUnificado ? chunk : null,
                currencyLabel: orderAmountCurrency(chunk),
                childBuilder: usePagoUnificado
                    ? (onMetodoPreview) =>
                        _columnPagoUnificadoImportador(chunk, onMetodoPreview)
                    : null,
                child: usePagoUnificado
                    ? null
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < chunk.length; i++) ...[
                            if (chunk.length > 1) ...[
                              if (i > 0) ...[
                                const SizedBox(height: 8),
                                Divider(height: 1, color: AppColors.divider),
                                const SizedBox(height: 12),
                              ],
                              Text(
                                chunk[i].etiquetaProductoAliado,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: AppColors.brandBlue,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            AliadoOrderPagoSection(
                              request: chunk[i],
                              profile: _profile,
                              onChanged: _refreshExpandedCard,
                              suppressPrimaryTitle: true,
                              suppressNegotiationIntro: true,
                            ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: kOrderCardSectionGap),
        if (chunk.any((l) => l.qtyAdjustmentPendienteAliado)) ...[
          for (final proposal in _quantityProposals(chunk))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: proposal,
            ),
        ],
        OrderCardCollapsibleSection(
          title: 'Mensajes',
          subtitle: chunk.length > 1
              ? OrderActionsFlowCopy.carritoChatImportador(
                  chunk.first.displaySupplierName)
              : 'Hilo con B2B Conecta',
          infoMessage: OrderSectionHelp.chatPedido,
          initiallyExpanded: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OrderOpenChatButton(
                relatedOrderIds: chunk.map((e) => e.id).toList(),
                onPressed: () {
                  final counterpart = chunk.first.displaySupplierName;
                  showOrderChatSheet(
                    context: context,
                    transactionRequestId: chunk.first.id,
                    mergedThreadRequestIds: chunk.length > 1
                        ? chunk.map((e) => e.id).toList()
                        : null,
                    orderLines: chunk,
                    allowReplyAsAliado: orderLinesAllowChatReply(chunk),
                    allowReplyAsAdmin: false,
                    deliveryGrace: orderLinesChatDeliveryGrace(chunk),
                    title: counterpart.isNotEmpty
                        ? 'Chat · $counterpart'
                        : 'Chat del pedido',
                    onThreadChanged: _refreshExpandedCard,
                  );
                },
              ),
              OrderReturnButtons(
                lines: chunk,
                allowReplyAsAliado: orderLinesAllowChatReply(chunk),
                allowReplyAsImportador: false,
                showReplacementTracker: false,
                onChanged: _refreshExpandedCard,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Carrito multi-importador expandido: barra por pestaña; colapsado: resumen en ficha.
  bool _aliadoRatingBarVisibleEnFicha(
    List<TransactionRequestModel> lines, {
    required bool expanded,
  }) {
    if (!lineasEntregadasParaValorar(lines).any((_) => true)) return false;
    final variosImportadores = lines.map((r) => r.ownerId).toSet().length > 1;
    if (variosImportadores && expanded) return false;
    return true;
  }

  Widget _buildAliadoRatingBar(
    BuildContext context,
    List<TransactionRequestModel> lines, {
    String? bundleCheckoutGroupId,
    String? importadorId,
    String? importadorLabel,
    VoidCallback? onExpandCard,
  }) {
    if (!lineasEntregadasParaValorar(lines).any((_) => true)) {
      return const SizedBox.shrink();
    }

    final ref = aliadoLineaReferenciaValoracion(
      lines,
      importadorId: importadorId,
    );
    final pending = aliadoGrupoTieneValoracionPendiente(
      lines,
      importadorId: importadorId,
    );
    final pendingImportadores = aliadoLineasPendientesValoracion(lines)
        .map((r) => r.ownerId)
        .toSet()
        .length;

    String pendingLabel = 'Valorar pedido';
    if (importadorLabel != null && importadorLabel.trim().isNotEmpty) {
      pendingLabel = 'Valorar a ${importadorLabel.trim()}';
    } else if (pendingImportadores > 1) {
      pendingLabel = OrderActionsFlowCopy.valorarImportadoresPendientes(
          pendingImportadores);
    }

    return OrderRatingPendingBar(
      pending: pending,
      completedSummary: !pending && aliadoTieneValoracionRegistrada(ref)
          ? aliadoValoracionResumenCortoEs(ref)
          : null,
      pendingLabel: pendingLabel,
      onTapPending: () {
        if (importadorId == null &&
            pendingImportadores > 1 &&
            onExpandCard != null) {
          onExpandCard();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                OrderActionsFlowCopy.valorarPendienteCarrito,
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        showAliadoOrderRatingSheet(
          context,
          request: ref,
          onSubmitted: _refreshExpandedCard,
          bundleCheckoutGroupId: bundleCheckoutGroupId,
          bundleImportadorId: importadorId,
          importadorLabel: importadorLabel,
        );
      },
      onTapView: !pending
          ? () => showAliadoOrderRatingSheet(
                context,
                request: ref,
                onSubmitted: _refreshExpandedCard,
                bundleCheckoutGroupId: bundleCheckoutGroupId,
                bundleImportadorId: importadorId,
                importadorLabel: importadorLabel,
                readOnly: true,
              )
          : null,
    );
  }

  /// Una pasarela de pago y un comprobante para todas las líneas de este importador (sin plan de cuotas).
  Widget _columnPagoUnificadoImportador(
    List<TransactionRequestModel> chunk,
    ValueChanged<String?> onMetodoPreview,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AliadoOrderPagoSection(
          request: chunk.first,
          profile: _profile,
          onChanged: _refreshExpandedCard,
          onPagoMetodoPreviewChanged: onMetodoPreview,
          pagoBundleLines: chunk,
          suppressPrimaryTitle: true,
          suppressNegotiationIntro: false,
        ),
      ],
    );
  }

  AliadoOrderDetailSections _detailSections(
    BuildContext context,
    List<TransactionRequestModel> chunk,
    int index,
    int total,
    String? checkoutGroupId,
  ) {
    final r = chunk.first;
    final cg = r.checkoutGroupId?.trim() ?? '';
    final unified = chunk.length > 1 &&
        cg.isNotEmpty &&
        chunk.every((line) => line.checkoutGroupId?.trim() == cg);
    final deliveryActions = r.status == TransactionRequestStatus.pedidoListo ||
        r.hasPickupConfirmed ||
        r.aliadoMuestraSeccionFleteSeparado;
    final delivered = lineasEntregadasParaValorar(chunk).isNotEmpty;
    final hasAfterSales =
        delivered || chunk.any((l) => l.postventaDevolucionAt != null);
    return AliadoOrderDetailSections(
      onOpenPayment: () async {
        await Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (paymentContext) => MobileSupplierPaymentScreen(
                  lines: chunk,
                  onChanged: _refreshExpandedCard,
                  loadLines: () => SupabaseService
                      .fetchCheckoutGroupLinesForTransactionRequest(r.id),
                  onMessage: () => showOrderChatSheet(
                    context: paymentContext,
                    transactionRequestId: r.id,
                    mergedThreadRequestIds: chunk.length > 1
                        ? chunk.map((l) => l.id).toList()
                        : null,
                    orderLines: chunk,
                    allowReplyAsAliado: orderLinesAllowChatReply(chunk),
                    allowReplyAsAdmin: false,
                    deliveryGrace: orderLinesChatDeliveryGrace(chunk),
                    title: 'Chat · ${r.displaySupplierName}',
                    onThreadChanged: _refreshExpandedCard,
                  ),
                )));
        if (mounted) _refreshExpandedCard();
      },
      attention: chunk.any((l) => l.qtyAdjustmentPendienteAliado)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _quantityProposals(chunk).toList(),
            )
          : null,
      receipt: _buildRecepcionLeading(context, chunk),
      deliveryActions:
          deliveryActions ? _AliadoShippingCostSummary(request: r) : null,
      paymentStatus: fasePagoBloqueLabelEs(fasePagoBloqueImportador(chunk)),
      paymentOpen: chunk.any((l) => l.hasFacturaB2bParaMinorista) &&
          !orderGroupFullyDeliveredAndPaid(chunk),
      payment: Builder(builder: (context) {
        final invoice =
            AliadoImportadorFacturaSection(lines: chunk, compact: true);
        final payment = _PasarelaPagoMotoLinkCard(
          lineCount: chunk.length,
          singleComprobantePorProveedor: unified,
          importerName: r.displaySupplierName,
          pagoIndex: total > 1 ? index : null,
          pagoTotal: total > 1 ? total : null,
          montoRef: chunk.length == 1
              ? (r.refBaseTotalForPago > 0
                  ? r.refBaseTotalForPago
                  : r.precioTotal)
              : refSubtotalBloqueImportador(chunk),
          previewLines: chunk.length == 1 || unified ? chunk : null,
          currencyLabel: orderAmountCurrency(chunk),
          childBuilder: unified
              ? (onPreview) => _columnPagoUnificadoImportador(chunk, onPreview)
              : chunk.length == 1
                  ? (onPreview) => AliadoOrderPagoSection(
                        key: ValueKey('pago-${r.id}'),
                        request: r,
                        profile: _profile,
                        onChanged: _refreshExpandedCard,
                        onPagoMetodoPreviewChanged: onPreview,
                        suppressPrimaryTitle: true,
                        suppressNegotiationIntro: true,
                      )
                  : null,
          child: !unified && chunk.length > 1
              ? Column(children: [
                  for (final line in chunk)
                    AliadoOrderPagoSection(
                      key: ValueKey('pago-${line.id}'),
                      request: line,
                      profile: _profile,
                      onChanged: _refreshExpandedCard,
                      suppressPrimaryTitle: true,
                      suppressNegotiationIntro: true,
                    ),
                ])
              : null,
        );
        if (OrderDesktopFrame.of(context) == null)
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [invoice, const SizedBox(height: 16), payment]);
        return OrderDocumentCards(
            invoice: invoice,
            payment: payment,
            invoiceLabel: 'Factura de B2B',
            paymentLabel: 'Tu pago',
            party: r.esPedidoHistoricoPreMediacion
                ? r.displaySupplierName
                : 'B2B Conecta',
            amount:
                OrderListEntry(chunk, viewerRole: AppHomeRole.aliado).amount,
            status: fasePagoBloqueLabelEs(fasePagoBloqueImportador(chunk)));
      }),
      afterSales: hasAfterSales
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (delivered)
                _buildAliadoRatingBar(context, chunk,
                    bundleCheckoutGroupId: checkoutGroupId,
                    importadorId: r.ownerId,
                    importadorLabel: r.displaySupplierName),
              OrderReturnButtons(
                lines: chunk,
                allowReplyAsAliado: orderLinesAllowChatReply(chunk),
                allowReplyAsImportador: false,
                showReplacementTracker: false,
                onChanged: _refreshExpandedCard,
              ),
            ])
          : null,
    );
  }

  Widget _buildOrderCard(
    BuildContext context,
    List<TransactionRequestModel> g, {
    bool workspaceDetail = false,
  }) {
    final primary = g.first;
    final expanded = _isSelectedGroup(g);
    final selectionId =
        expanded ? _expandedRequestId! : checkoutGroupExpandKey(g);
    final isMulti = g.length > 1;
    final checkoutGroupId =
        (g.first.checkoutGroupId ?? g.first.originalCheckoutGroupId)?.trim();
    final cgForBundle = (checkoutGroupId != null && checkoutGroupId.isNotEmpty)
        ? checkoutGroupId
        : null;

    return AliadoExpandableOrderCard(
      workspaceDetail: workspaceDetail,
      compactDetail: workspaceDetail && widget.brandedHeaderBuilder != null,
      viewerProfile: _profile,
      initialOrderLineId: expanded ? _initialOrderLineId : null,
      targetSection: expanded ? _targetNotificationSection : null,
      targetSectionSerial: expanded ? _targetSectionSerial : 0,
      detailSectionsBuilder: workspaceDetail
          ? (ctx, chunk, index, total) =>
              _detailSections(ctx, chunk, index, total, cgForBundle)
          : null,
      request: primary,
      checkoutGroupLines: isMulti ? g : null,
      expanded: expanded,
      onToggle: () => _toggleExpand(selectionId),
      statusLabel: isMulti ? _labelGrupo(g) : _label(primary),
      ratingBar: _aliadoRatingBarVisibleEnFicha(
        g,
        expanded: expanded,
      )
          ? _buildAliadoRatingBar(
              context,
              g,
              bundleCheckoutGroupId: cgForBundle,
              onExpandCard: isMulti && cgForBundle != null
                  ? () => _toggleExpand(selectionId)
                  : null,
            )
          : null,
      expandedLeading: _buildRecepcionLeading(context, g),
      onCancelarSolicitudPendiente: _grupoPuedeCancelar(g)
          ? () => _cancelarGrupoPendiente(context, g)
          : null,
      onCancelarProveedor: (chunk) => _cancelarGrupoPendiente(context, chunk),
      cancelarSolicitudPendienteBusy:
          _cancelarBusyId == checkoutGroupExpandKey(g),
      expandedFooter: isMulti ? null : _orderCardFooter(context, g),
      multiImporterPanelBuilder: isMulti
          ? (ctx, chunk, idx, total) => _multiImporterPanelContent(
                ctx,
                chunk,
                importerIndex: idx,
                importerTotal: total,
                bundleCheckoutGroupId: cgForBundle,
              )
          : null,
      onChatChanged: _refreshExpandedCard,
    );
  }

  void _selectScope(PedidosListScope scope) {
    setState(() {
      _expandedRequestId = null;
      _pendingOnly = false;
      _scope = scope;
      _pendingOnly = false;
      if (scope != PedidosListScope.todos) _statusFilter = null;
    });
  }

  Widget _headerSearch({
    bool autofocus = false,
    VoidCallback? onSearch,
    VoidCallback? onFilters,
  }) =>
      AliadoHeaderSearch(
        controller: _searchCtrl,
        hint: 'Buscar pedido o almacén…',
        searchLabel: 'Buscar pedidos',
        filterLabel: 'Filtros de pedidos',
        filterCount: _currentFiltersDraft().activePanelFilterCount,
        autofocus: autofocus,
        onSearch: onSearch ?? () => FocusScope.of(context).unfocus(),
        onFilters: onFilters ?? _openPedidosFiltersSheet,
      );

  Future<void> _openCompactSearch() async {
    final openFilters = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
          child: _headerSearch(
            autofocus: true,
            onSearch: () => Navigator.pop(sheet, false),
            onFilters: () => Navigator.pop(sheet, true),
          ),
        ),
      ),
    );
    if (mounted && openFilters == true) await _openPedidosFiltersSheet();
  }

  Widget _withHeader(Widget body) {
    final buildHeader = widget.brandedHeaderBuilder;
    if (buildHeader == null) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [buildHeader(null, null, 0), Expanded(child: body)],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _rows.isEmpty) {
      return _withHeader(const Center(
        child: CircularProgressIndicator(color: AppColors.brand),
      ));
    }
    if (_error != null) {
      return _withHeader(Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_error!),
            ),
            TextButton(onPressed: _load, child: const Text('Reintentar')),
          ],
        ),
      ));
    }
    if (_rows.isEmpty) {
      return _withHeader(RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 100),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                'Sin pedidos aún',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
      ));
    }

    final filterBadge = _currentFiltersDraft().activePanelFilterCount;
    final activeFilterChips = _buildActiveFilterChipsRow();
    final baseGroups = filterOrderGroupsBySignals(
      _allOrderGroups.where(_groupMatchesBaseFilters).toList(),
      creditOnly: _creditOnly,
      replacementOnly: _replacementOnly,
    );
    final pendingCount =
        baseGroups.where((g) => OrderListEntry(g).awaitingConfirmation).length;
    var visibleGroups =
        baseGroups.where((g) => orderGroupMatchesScope(g, _scope)).toList();
    if (_pendingOnly) {
      visibleGroups = visibleGroups
          .where((g) => OrderListEntry(g).awaitingConfirmation)
          .toList();
    }
    if (_pendingFirst) visibleGroups = prioritizePendingOrders(visibleGroups);
    final selectedFullGroup = _selectedFullGroup;
    final selectedGroupKey = selectedFullGroup == null
        ? null
        : checkoutGroupExpandKey(selectedFullGroup);
    final branded = widget.brandedHeaderBuilder != null;
    return OrderWorkspace(
      compactDesktopDetail: true,
      headerBuilder: !branded
          ? null
          : (progress, detailOpen) => widget.brandedHeaderBuilder!(
                detailOpen ? null : _headerSearch(),
                detailOpen ? null : _openCompactSearch,
                detailOpen ? 0 : progress,
              ),
      groups: visibleGroups,
      groupKey: checkoutGroupExpandKey,
      selectedKey: selectedGroupKey,
      selectedGroup: selectedFullGroup,
      onSelect: (key) {
        FocusScope.of(context).unfocus();
        setState(() => _expandedRequestId = key);
      },
      onClose: () => setState(() => _expandedRequestId = null),
      onClearFilters: _clearFilters,
      loading: _loading,
      onRefresh: _load,
      resetKey: Object.hash(
          _pendingOnly,
          _pendingFirst,
          _scope,
          _statusFilter,
          _morosoOnly,
          _creditOnly,
          _replacementOnly,
          _dateFrom,
          _dateTo,
          _searchCtrl.text),
      detailBuilder: (group) =>
          _buildOrderCard(context, group, workspaceDetail: true),
      controls:
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OrdersListHeading(
          count: visibleGroups.length,
          pendingCount: branded ? null : pendingCount,
          mobileTitle: branded ? 'Mis pedidos' : null,
        ),
        OrderPriorityControls(
          search: !branded
              ? (tools) => OrderListFilterBar(
                    inlineTools: tools,
                    softStyle: true,
                    searchController: _searchCtrl,
                    onSearchChanged: (_) => setState(() {}),
                    hintText: 'Buscar producto, código o almacén…',
                    padding: EdgeInsets.zero,
                    onFilters: _openPedidosFiltersSheet,
                    activeFilterCount: filterBadge,
                  )
              : null,
          scope: _scope,
          onScope: _selectScope,
          pendingOnly: _pendingOnly,
          pendingCount: pendingCount,
          onPending: () => setState(() {
            _expandedRequestId = null;
            _pendingOnly = false;
            _scope = PedidosListScope.todos;
            _statusFilter = null;
            _pendingOnly = true;
          }),
          pendingFirst: _pendingFirst,
          compact: branded,
          onSort: (value) => setState(() => _pendingFirst = value),
        ),
        if (activeFilterChips != null) activeFilterChips,
      ]),
    );
  }
}

/// Contenedor único de pasarela B2B Conecta por bloque importador–aliado en el pie del pedido.
class _PasarelaPagoMotoLinkCard extends StatefulWidget {
  const _PasarelaPagoMotoLinkCard({
    required this.lineCount,
    this.singleComprobantePorProveedor = false,
    this.importerName,
    this.pagoIndex,
    this.pagoTotal,
    this.montoRef,
    this.previewLines,
    this.currencyLabel = 'REF',
    this.childBuilder,
    this.child,
  });

  final int lineCount;
  final bool singleComprobantePorProveedor;
  final String? importerName;
  final int? pagoIndex;
  final int? pagoTotal;
  final double? montoRef;
  final List<TransactionRequestModel>? previewLines;
  final String currencyLabel;
  final Widget Function(ValueChanged<String?> onMetodoPreview)? childBuilder;
  final Widget? child;

  @override
  State<_PasarelaPagoMotoLinkCard> createState() =>
      _PasarelaPagoMotoLinkCardState();
}

class _PasarelaPagoMotoLinkCardState extends State<_PasarelaPagoMotoLinkCard> {
  String? _metodoPreview;

  @override
  void initState() {
    super.initState();
    _metodoPreview = _initialMetodoPreview(widget.previewLines);
  }

  @override
  void didUpdateWidget(covariant _PasarelaPagoMotoLinkCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.previewLines != widget.previewLines) {
      _metodoPreview = _initialMetodoPreview(widget.previewLines);
    }
  }

  static String? _initialMetodoPreview(
    List<TransactionRequestModel>? lines,
  ) {
    if (lines == null || lines.isEmpty) return null;
    final r = lines.first;
    final guardado = r.pagoMetodo?.trim();
    final permitidos = r.metodosPagoPermitidos;
    if (guardado != null &&
        guardado.isNotEmpty &&
        permitidos.contains(guardado)) {
      return guardado;
    }
    return permitidos.isNotEmpty ? permitidos.first : null;
  }

  void _onMetodoPreview(String? metodo) {
    if (_metodoPreview == metodo) return;
    setState(() => _metodoPreview = metodo);
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.previewLines;
    final currency = widget.currencyLabel;
    UsdPaymentDiscountPreview? discountPreview;
    if (lines != null && lines.isNotEmpty && _metodoPreview != null) {
      discountPreview = OrderPaymentPricing.previewForLines(
        lines: lines,
        pagoMetodo: _metodoPreview,
      );
    }

    final montoBase = widget.montoRef;
    final montoMostrar = discountPreview != null && discountPreview.applies
        ? discountPreview.total
        : montoBase;

    final body = widget.childBuilder != null
        ? widget.childBuilder!(_onMetodoPreview)
        : widget.child ?? const SizedBox.shrink();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surfaceTinted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MaterialLucideIcon(
                  Icons.account_balance_wallet_outlined,
                  size: 22,
                  color: AppColors.brandLink,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.pagoIndex != null &&
                                widget.pagoTotal != null &&
                                widget.pagoTotal! > 1
                            ? 'Su pago ${widget.pagoIndex} de ${widget.pagoTotal}'
                            : 'Pasarela de pago B2B Conecta',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (widget.importerName != null &&
                          widget.importerName!.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          widget.importerName!.trim(),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                      if (montoMostrar != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          discountPreview != null && discountPreview.applies
                              ? 'Monto con descuento: ${formatRefAmount(montoMostrar)} $currency'
                              : 'Monto a B2B Conecta: ${formatRefAmount(montoMostrar)} $currency',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: discountPreview != null &&
                                    discountPreview.applies
                                ? (Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? Colors.green.shade300
                                    : Colors.green.shade800)
                                : AppColors.brandLink,
                          ),
                        ),
                        if (discountPreview != null &&
                            discountPreview.applies &&
                            montoBase != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Antes del descuento: ${formatRefAmount(montoBase)} $currency',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: AppColors.textSecondary,
                              decoration: TextDecoration.lineThrough,
                              decorationColor: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 4),
                      Text(
                        widget.singleComprobantePorProveedor
                            ? 'Un solo comprobante cubre todas las líneas de este almacén; '
                                'B2B Conecta lo revisa una vez.'
                            : widget.lineCount > 1
                                ? 'Registre el pago de cada línea de este almacén.'
                                : 'Método y comprobante para B2B Conecta.',
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.35,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            body,
          ],
        ),
      ),
    );
  }
}

/// Resumen de flete intermediado por B2B (sin selección de agencias).
class _AliadoShippingCostSummary extends StatelessWidget {
  const _AliadoShippingCostSummary({required this.request});

  final TransactionRequestModel request;

  @override
  Widget build(BuildContext context) {
    final label = request.shippingConfigured
        ? request.shippingSummaryLabel
        : 'B2B Conecta definirá si el flete va incluido o el monto adicional.';
    final grandUsd = request.grandTotalUsd;
    final grandBs = request.grandTotalBs;

    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MaterialLucideIcon(
              Icons.local_shipping_outlined,
              size: 20,
              color: AppColors.brandLink,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Envío',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (request.hasExtraShippingCost) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Total con flete: ${formatRefAmount(grandUsd)} ${request.amountCurrencyLabel}'
                      '${grandBs != null ? ' · ${formatBsLabel(grandBs)}' : ''}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
