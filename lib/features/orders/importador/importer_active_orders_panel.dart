import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'dart:async';

import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/layout/scroll_compact_layout.dart';
import '../shared/order_priority_controls.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_list_heading.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_search.dart';
import 'package:motolink_pro_app/core/widgets/importer_mobile_header.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/features/orders/shared/importer_order_advance.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/widgets/admin_list_skeleton.dart';
import 'package:motolink_pro_app/features/orders/shared/aliado_order_grouping.dart';
import 'package:motolink_pro_app/core/notifications/notification_related_order_match.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_filter_utils.dart';
import 'importer_expandable_order_card.dart';
import 'importer_mobile_order_payment_screen.dart';
import 'importer_order_payment_status.dart';
import 'package:motolink_pro_app/features/catalog/importer_promo_widgets.dart';
import 'importer_cancelar_pedido_dialog.dart';
import 'importer_order_invoice_section.dart';
import 'package:motolink_pro_app/features/logistics/importer_order_shipping_section.dart';
import 'package:motolink_pro_app/features/payments/importer_order_pago_verification_section.dart';
import 'package:motolink_pro_app/features/reputation/order_rating_sheet.dart';
import 'importer_notificar_ajuste_cantidad_dialog.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'importer_pedidos_filters_draft.dart';
import 'package:motolink_pro_app/features/orders/shared/importer_order_date.dart';
import 'importer_pedidos_filters_sheet.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_filter_bar.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_row.dart';
import 'package:motolink_pro_app/features/orders/shared/order_signal_filters.dart';
import 'package:motolink_pro_app/features/orders/shared/order_workspace.dart';
import 'package:motolink_pro_app/features/orders/shared/pedidos_scope_bar.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

/// Pedidos del importador: ingreso directo, filtros rápidos y ciclo completo en una sola vista.
class ImporterActiveOrdersPanel extends StatefulWidget {
  const ImporterActiveOrdersPanel({
    super.key,
    this.mobileProfile,
    this.onMessagesTap,
    this.onNotificationTap,
    this.unreadMessages = 0,
    this.unreadNotifications = 0,
  });

  final ProfileModel? mobileProfile;
  final VoidCallback? onMessagesTap;
  final VoidCallback? onNotificationTap;
  final int unreadMessages;
  final int unreadNotifications;

  @override
  State<ImporterActiveOrdersPanel> createState() =>
      _ImporterActiveOrdersPanelState();
}

class _ImporterActiveOrdersPanelState extends State<ImporterActiveOrdersPanel> {
  List<TransactionRequestModel> _rows = [];
  bool _loading = true;
  final Set<String> _qtyAdjustBusy = <String>{};
  String? _error;
  String? _expandedRequestId;
  String? _cancelBusyKey;
  late final TextEditingController _searchCtrl;
  PedidosListScope _scope = PedidosListScope.todos;
  bool _onlyNuevos = false;
  bool _pendingFirst = true;
  bool _morosoOnly = false;
  bool _creditOnly = false;
  bool _replacementOnly = false;
  DateTime? _dateFrom;
  DateTime? _dateTo;
  List<AliadoCreditBalance> _credits = const [];
  bool _tourOpenedDetail = false;

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController();
    ImporterWebInduction.listenable.addListener(_onImporterTour);
    MainShellTabController.registerImporterPedidosReload(() => _load());
    MainShellTabController.registerPedidosNotificationDeepLink(
      _onNotificationPedidosDeepLink,
    );
    MainShellTabController.registerImportadorValidadosNotificationDeepLink(
      _onNotificationPedidosDeepLink,
    );
    _load();
  }

  void _onImporterTour() {
    if (!mounted) return;
    if (!ImporterWebInduction.isActive) _tourOpenedDetail = false;
    if (MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu) return;
    setState(() {
      if (ImporterWebInduction.highlightsPendingRow) {
        _tourOpenedDetail = false;
        _expandedRequestId = null;
      }
    });
  }

  /// En escritorio, el recorrido abre la primera ficha para señalar sus botones.
  void _maybeOpenTourDetail(
    List<List<TransactionRequestModel>> groups,
    bool desktop,
  ) {
    if (!desktop || _tourOpenedDetail || _expandedRequestId != null) return;
    if (!ImporterWebInduction.wantsOrderDetail || groups.isEmpty) return;
    _tourOpenedDetail = true;
    List<TransactionRequestModel>? pending;
    for (final group in groups) {
      if (group
          .any((row) => row.status == TransactionRequestStatus.pendiente)) {
        pending = group;
        break;
      }
    }
    final key = _displayGroupKey(pending ?? groups.first);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _expandedRequestId != null) return;
      setState(() => _expandedRequestId = key);
    });
  }

  @override
  void dispose() {
    ImporterWebInduction.listenable.removeListener(_onImporterTour);
    MainShellTabController.registerImporterPedidosReload(null);
    MainShellTabController.registerPedidosNotificationDeepLink(null);
    MainShellTabController.registerImportadorValidadosNotificationDeepLink(
        null);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onNotificationPedidosDeepLink() {
    _prepareImporterFilterForNotificationDeepLink();
    final search = MainShellTabController.consumeImporterPedidosSearch();
    if (search != null && search.isNotEmpty) {
      setState(() => _searchCtrl.text = search);
    }
    final expanded = _tryApplyExpandFromPendingNotification();
    if (!expanded && !_loading) {
      _load(silent: true);
    } else if (!_loading) {
      _load(silent: true);
    }
    MainShellTabController.consumePendingNotificationType();
  }

  void _prepareImporterFilterForNotificationDeepLink() {
    final explore =
        MainShellTabController.consumeImporterPedidosExploreFilter();
    if (explore != null) {
      setState(() {
        _scope = switch (explore) {
          'cerrados' => PedidosListScope.entregados,
          _ => PedidosListScope.enCurso,
        };
        _onlyNuevos = explore == 'nuevos';
        _morosoOnly = false;
      });
      return;
    }

    if (MainShellTabController.consumeImporterPedidosPreferCerradosFilter()) {
      setState(() {
        _scope = PedidosListScope.entregados;
        _morosoOnly = true;
      });
      return;
    }

    final pending = MainShellTabController.peekPendingNotificationRelatedId();
    if (pending != null) {
      final match = findTransactionForNotificationRelatedId(_rows, pending);
      if (match != null) {
        setState(() {
          _scope = _scopeForOrderStatus(match.status);
          if (_desktopOrders) _onlyNuevos = false;
          if (_scope != PedidosListScope.entregados &&
              _scope != PedidosListScope.cancelados) {
            _morosoOnly = false;
          }
        });
        return;
      }
    }

    final notifType = MainShellTabController.peekPendingNotificationType();
    if (notifType != null) {
      final hint = importerPedidosQuickFilterForNotificationType(notifType);
      if (hint != null) {
        setState(() {
          _scope = _scopeFromHint(hint);
          _morosoOnly = hint == ImporterPedidosQuickFilterHint.cerrados &&
              notifType == 'morosidad';
        });
        return;
      }
    }

    if (MainShellTabController.consumeImporterPedidosPreferEnProcesoFilter()) {
      setState(() {
        _scope = PedidosListScope.enCurso;
        _morosoOnly = false;
      });
      return;
    }

    if (MainShellTabController.consumeImporterPedidosPreferNuevosFilter()) {
      setState(() {
        _scope = PedidosListScope.enCurso;
        _onlyNuevos = true;
        _morosoOnly = false;
      });
    }
  }

  PedidosListScope _scopeForOrderStatus(String status) {
    if (status == TransactionRequestStatus.entregado) {
      return PedidosListScope.entregados;
    }
    if (status == TransactionRequestStatus.rechazado) {
      return PedidosListScope.cancelados;
    }
    return PedidosListScope.enCurso;
  }

  PedidosListScope _scopeFromHint(ImporterPedidosQuickFilterHint hint) {
    switch (hint) {
      case ImporterPedidosQuickFilterHint.nuevos:
      case ImporterPedidosQuickFilterHint.enProceso:
        return PedidosListScope.enCurso;
      case ImporterPedidosQuickFilterHint.cerrados:
        return PedidosListScope.entregados;
    }
  }

  bool get _desktopOrders =>
      MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;

  bool _tryApplyExpandFromPendingNotification() {
    final pending = MainShellTabController.peekPendingNotificationRelatedId();
    if (pending == null || pending.trim().isEmpty) return false;
    final key = _expandKeyForPendingId(pending);
    if (key == null) return false;
    final openChat = MainShellTabController.consumePendingOpenOrderChat();
    MainShellTabController.consumePendingNotificationRelatedId();
    setState(() => _expandedRequestId = key);
    if (openChat) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        openOrderChatForNotification(
          context: context,
          rows: _rows,
          relatedId: pending,
          asAliado: false,
          onThreadChanged: () => _load(silent: true),
        );
      });
    }
    return true;
  }

  void _tryExpandFromPendingNotification() {
    if (MainShellTabController.peekPendingNotificationRelatedId() == null) {
      return;
    }
    _prepareImporterFilterForNotificationDeepLink();
    _tryApplyExpandFromPendingNotification();
    MainShellTabController.consumePendingNotificationType();
  }

  String? _expandKeyForPendingId(String id) {
    for (final group in _groupsForDisplay(_rows)) {
      if (group.any(
          (row) => transactionRequestMatchesNotificationRelatedId(row, id))) {
        return _displayGroupKey(group);
      }
    }
    return null;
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
          await SupabaseService.fetchUnifiedTransactionRequestsForImporter();
      List<AliadoCreditBalance> credits = const [];
      try {
        credits = await OrdersService.fetchAliadoCreditBalancesForImporter();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _credits = credits;
        _loading = false;
      });
      _tryExpandFromPendingNotification();
      final hasPending = rows.any(
        (row) => row.status == TransactionRequestStatus.pendiente,
      );
      if (hasPending &&
          MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu) {
        unawaited(ImporterWebInduction.showFirstOrderIfNeeded(context));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  double? _creditFor(String aliadoId) {
    for (final credit in _credits) {
      if (credit.aliadoId == aliadoId) return credit.remaining;
    }
    return null;
  }

  ImporterPedidosFiltersDraft _currentFiltersDraft() {
    return ImporterPedidosFiltersDraft(
      dateFrom: _dateFrom,
      dateTo: _dateTo,
      morosoOnly: _morosoOnly,
      creditOnly: _creditOnly,
      replacementOnly: _replacementOnly,
      onlyNuevos: _onlyNuevos,
    );
  }

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _expandedRequestId = null;
      _scope = PedidosListScope.todos;
      _onlyNuevos = false;
      _morosoOnly = false;
      _creditOnly = false;
      _replacementOnly = false;
      _dateFrom = null;
      _dateTo = null;
    });
  }

  void _applyFiltersDraft(ImporterPedidosFiltersDraft draft) {
    setState(() {
      _expandedRequestId = null;
      if (draft.onlyNuevos) {
        _scope = PedidosListScope.enCurso;
      } else if (draft.morosoOnly) {
        _scope = PedidosListScope.todos;
      }
      _dateFrom = draft.dateFrom;
      _dateTo = draft.dateTo;
      _morosoOnly = draft.morosoOnly;
      _creditOnly = draft.creditOnly;
      _replacementOnly = draft.replacementOnly;
      _onlyNuevos = draft.onlyNuevos;
    });
  }

  Future<void> _openPedidosFiltersSheet() async {
    final draft = await ImporterPedidosFiltersSheet.show(
      context,
      initial: _currentFiltersDraft(),
      showOnlyNuevos: true,
    );
    if (draft == null || !mounted) return;
    _applyFiltersDraft(draft);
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

  bool _matchesScope(TransactionRequestModel r) {
    switch (_scope) {
      case PedidosListScope.todos:
        return true;
      case PedidosListScope.enCurso:
        return TransactionRequestStatus.aliadoPedidosEnCurso.contains(r.status);
      case PedidosListScope.entregados:
        return r.status == TransactionRequestStatus.entregado;
      case PedidosListScope.cancelados:
        return r.status == TransactionRequestStatus.rechazado;
    }
  }

  List<TransactionRequestModel> get _searched {
    final searched = TransactionRequestFilterUtils.apply(
      _rows,
      searchQuery: _searchCtrl.text,
      statusFilter: null,
      morosoOnly: _morosoOnly,
      dateFrom: _dateFrom,
      dateTo: _dateTo,
      useOrderPanelDate: true,
    );
    return searched..sort(ImporterOrderDate.compareByFechaReciente);
  }

  List<TransactionRequestModel> get _filtered {
    final list = _searched.where(_matchesScope).where((r) {
      if (!_onlyNuevos) return true;
      return r.status == TransactionRequestStatus.pendiente;
    }).toList()
      ..sort(ImporterOrderDate.compareByFechaReciente);
    return list;
  }

  String _rowKey(TransactionRequestModel r) => r.id;

  void _onScopeChanged(PedidosListScope next) {
    setState(() {
      _expandedRequestId = null;
      _onlyNuevos = false;
      _scope = next;
      if (next != PedidosListScope.entregados &&
          next != PedidosListScope.todos) {
        _morosoOnly = false;
      }
    });
  }

  /// Agrupa por `checkout_group_id`; si un grupo tiene estados distintos, muestra tarjetas sueltas.
  List<List<TransactionRequestModel>> _groupsForDisplay(
    List<TransactionRequestModel> filtered,
  ) {
    final buckets = groupAliadoOrdersByCheckout(filtered);
    final out = <List<TransactionRequestModel>>[];
    for (final g in buckets) {
      if (g.length <= 1) {
        out.add(g);
        continue;
      }
      final statuses = g.map((x) => x.status).toSet();
      if (statuses.length == 1) {
        out.add(g);
      } else {
        for (final r in g) {
          out.add(<TransactionRequestModel>[r]);
        }
      }
    }
    return out;
  }

  String _displayGroupKey(List<TransactionRequestModel> g) {
    if (g.length == 1) return _rowKey(g.single);
    return checkoutGroupExpandKey(g);
  }

  Future<void> _advanceGroup(
    BuildContext context,
    List<TransactionRequestModel> g,
    String next,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await advanceImporterOrderGroup(
      context,
      lines: g,
      nextStatus: next,
    );
    if (!mounted) return;
    if (!ok) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          next == TransactionRequestStatus.enTransito
              ? 'Pedido marcado en tránsito. La tienda ya ve el tiempo de llegada.'
              : 'Estado actualizado.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
    await _load(silent: true);
    if (!mounted) return;
  }

  bool _canCancelGroup(List<TransactionRequestModel> g) {
    return g.every(
      (r) =>
          r.status == TransactionRequestStatus.pendiente ||
          r.status == TransactionRequestStatus.enPreparacion ||
          r.status == TransactionRequestStatus.pedidoListo,
    );
  }

  bool _showQtyAdjustmentSection(List<TransactionRequestModel> g) {
    if (!g.every((r) =>
        r.status == TransactionRequestStatus.pendiente &&
        !r.hasProveedorFactura &&
        !r.hasComprobantePago &&
        r.creditoAplicadoMonto <= 0)) {
      return false;
    }
    return !g.any((r) => r.qtyAdjustmentPendienteAliado);
  }

  Future<void> _cancelarGroupAsImporter(
    BuildContext context,
    List<TransactionRequestModel> g,
    String key,
  ) async {
    if (_cancelBusyKey != null) return;
    final draft = await showImporterCancelarPedidoDialog(
      context,
      productName:
          g.length == 1 ? (g.first.productName ?? 'Pedido') : 'carrito',
    );
    if (draft == null) return;
    if (!context.mounted) return;
    setState(() => _cancelBusyKey = key);
    try {
      for (final r in g) {
        await SupabaseService.importerCancelaPedidoEnGestion(
          transactionRequestId: r.id,
          motivo: draft,
        );
      }
      if (!context.mounted) return;
      await _load(silent: true);
      if (!context.mounted) return;
      final refreshed = _rows.where((r) => g.any((x) => x.id == r.id)).toList();
      final primary = refreshed.isNotEmpty ? refreshed.first : g.first;
      final cg = (primary.checkoutGroupId ??
              primary.originalCheckoutGroupId ??
              g.first.checkoutGroupId)
          ?.trim();
      final isBundle = refreshed.length > 1;
      final aid = primary.aliadoId.trim();
      void openRatingSheet() {
        showImporterOrderRatingSheet(
          context,
          request: primary,
          onSubmitted: () => _load(silent: true),
          bundleCheckoutGroupId:
              (isBundle && cg != null && cg.isNotEmpty) ? cg : null,
          bundleAliadoId: (isBundle && aid.isNotEmpty) ? aid : null,
          cancellationReason: draft,
        );
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        openRatingSheet();
      });
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            g.length > 1
                ? 'Carrito cancelado. Complete la valoración de la tienda minorista.'
                : 'Pedido cancelado. Complete la valoración de la tienda minorista.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cancelar: $e')),
      );
    } finally {
      if (mounted) setState(() => _cancelBusyKey = null);
    }
  }

  Future<void> _notificarAjusteCantidad(
    BuildContext context,
    List<TransactionRequestModel> g,
  ) async {
    final key = g.first.checkoutGroupId ?? g.first.id;
    if (!_qtyAdjustBusy.add(key)) return;
    try {
      final draft = await showImporterNotificarAjusteCantidadDialog(context, lines: g);
      if (draft == null || !context.mounted) return;
      await OrdersService.proposeOrderQuantities(
        requestId: g.first.id,
        quantities: draft.quantities,
        additions: draft.additions,
        quote: draft.quote,
        note: draft.note,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Propuesta enviada a la tienda minorista.')),
      );
      await _load(silent: true);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo enviar la propuesta: $e')),
      );
    } finally {
      _qtyAdjustBusy.remove(key);
    }
  }

  Widget _headerSearch({
    bool autofocus = false,
    VoidCallback? onSearch,
    VoidCallback? onFilters,
  }) =>
      AliadoHeaderSearch(
        controller: _searchCtrl,
        hint: 'Buscar pedido, SKU o tienda…',
        searchLabel: 'Buscar pedidos',
        filterLabel: 'Filtros de pedidos',
        filterCount: _currentFiltersDraft().activePanelFilterCount,
        autofocus: autofocus,
        onSearch: onSearch ?? () => FocusScope.of(context).unfocus(),
        onFilters: onFilters ?? _openPedidosFiltersSheet,
        onChanged: (_) => setState(() => _expandedRequestId = null),
        onClear: () => setState(() {
          _searchCtrl.clear();
          _expandedRequestId = null;
        }),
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

  Widget _mobileHeader(ProfileModel profile, double progress) =>
      ImporterMobileHeader(
        profile: profile,
        search: _headerSearch(),
        onSearch: _openCompactSearch,
        collapseProgress: progress,
        searchActionLabel: 'Abrir búsqueda de pedidos',
        onMessagesTap: widget.onMessagesTap,
        onNotificationTap: widget.onNotificationTap,
        unreadMessages: widget.unreadMessages,
        unreadNotifications: widget.unreadNotifications,
      );

  Widget _withMobileHeader(Widget body) {
    final profile = widget.mobileProfile;
    if (profile == null) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_mobileHeader(profile, 0), Expanded(child: body)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.mobileProfile;
    final body = _buildWorkspace(context, profile);
    if (profile == null) return body;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: body,
    );
  }

  Widget _buildWorkspace(BuildContext context, ProfileModel? profile) {
    if (_loading && _rows.isEmpty) {
      return _withMobileHeader(const AdminListSkeleton());
    }
    if (_error != null) {
      return _withMobileHeader(Center(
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
    if (_rows.isEmpty && profile == null) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 100),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                'Sin pedidos asignados',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, height: 1.35),
              ),
            ),
          ],
        ),
      );
    }

    final filtered = _filtered;
    var groups = filterOrderGroupsBySignals(
      _groupsForDisplay(filtered),
      creditOnly: _creditOnly,
      replacementOnly: _replacementOnly,
    );
    if (_pendingFirst) groups = prioritizePendingOrders(groups);
    final pendingCount = filterOrderGroupsBySignals(
      _groupsForDisplay(_searched
          .where((r) => r.status == TransactionRequestStatus.pendiente)
          .toList()),
      creditOnly: _creditOnly,
      replacementOnly: _replacementOnly,
    ).length;
    final filterBadge = _currentFiltersDraft().activePanelFilterCount;
    final activeFilterChips = _buildActiveFilterChipsRow();
    final detailOpen = _expandedRequestId != null;
    _maybeOpenTourDetail(
      groups,
      MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu,
    );

    final workspace = OrderWorkspace(
      viewerRole: AppHomeRole.importador,
      groups: groups,
      selectedKey: _expandedRequestId,
      groupKey: _displayGroupKey,
      onSelect: (key) => setState(() => _expandedRequestId = key),
      onClose: () => setState(() => _expandedRequestId = null),
      onClearFilters: _clearFilters,
      loading: _loading,
      onRefresh: _load,
      resetKey: Object.hash(
        _scope,
        _onlyNuevos,
        _pendingFirst,
        _morosoOnly,
        _creditOnly,
        _replacementOnly,
        _dateFrom,
        _dateTo,
        _searchCtrl.text,
      ),
      detailBuilder: (group) => _orderCard(context, group),
      mobileDetailBuilder: profile == null
          ? null
          : (group) => _orderCard(context, group, mobileLayout: true),
      paymentShortcutBuilder: profile == null
          ? null
          : (group) {
              final label = importerPaymentShortcut(group);
              if (label == null) return null;
              return OrderPaymentShortcutButton(
                onPressed: () => _openMobilePayment(group),
                label: label,
              );
            },
      headerBuilder: profile == null
          ? null
          : (progress, _) => _mobileHeader(profile, progress),
      emptyMessage: _rows.isEmpty ? 'Sin pedidos asignados' : null,
      controls: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (profile != null) ...[
            Builder(
              builder: (context) => ScrollCompactState.of(context)
                  ? const SizedBox.shrink()
                  : const ImporterThirdPartyAdsCarousel(
                      padding: EdgeInsets.only(bottom: 10),
                    ),
            ),
            OrdersListHeading(
              count: groups.length,
              mobileTitle: 'Pedidos recibidos',
            ),
          ] else if (MediaQuery.sizeOf(context).width >=
              AppBreakpoints.mobileMenu)
            Row(
              children: [
                Expanded(
                  child: OrdersListHeading(count: groups.length),
                ),
                ImporterSectionInductionButton(
                  label: 'Inducción de pedidos',
                  onPressed: () => ImporterWebInduction.showOrders(context),
                ),
              ],
            )
          else
            OrdersListHeading(count: groups.length),
          if (profile == null)
            OrderListFilterBar(
              softStyle: true,
              searchController: _searchCtrl,
              onSearchChanged: (_) => setState(() {
                _expandedRequestId = null;
              }),
              hintText: 'Buscar por producto, SKU o tienda minorista…',
              padding: const EdgeInsets.only(bottom: 8),
              onFilters: _openPedidosFiltersSheet,
              activeFilterCount: filterBadge,
            ),
          OrderPriorityControls(
            compact: profile != null,
            pendingLabel: profile != null ? 'Por confirmar' : 'Por gestionar',
            scope: _scope,
            onScope: _onScopeChanged,
            pendingOnly: _onlyNuevos,
            pendingCount: pendingCount,
            onPending: () => setState(() {
              _expandedRequestId = null;
              _scope = PedidosListScope.enCurso;
              _onlyNuevos = true;
            }),
            pendingFirst: _pendingFirst,
            onSort: (value) => setState(() => _pendingFirst = value),
          ),
          if (activeFilterChips != null) activeFilterChips,
        ],
      ),
    );
    if (profile != null) return workspace;
    return ScrollCompactLayout(
        resetKey: _expandedRequestId,
        builder: (context, compact) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!detailOpen && !compact)
                  const ImporterThirdPartyAdsCarousel(
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
                  ),
                Expanded(child: workspace),
              ],
            ));
  }

  void _openMobilePayment(List<TransactionRequestModel> group) {
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ImporterMobileOrderPaymentScreen(
        initialLines: group,
        loadLines: () async => (await Future.wait(group.map(
                (line) => OrdersService.fetchTransactionRequestById(line.id))))
            .whereType<TransactionRequestModel>()
            .toList(),
        onLoaded: (lines) {
          if (!mounted) return;
          final byId = {for (final line in lines) line.id: line};
          setState(() {
            _rows = [for (final row in _rows) byId[row.id] ?? row];
          });
        },
      ),
    ));
  }

  Widget _orderCard(
    BuildContext context,
    List<TransactionRequestModel> g, {
    bool mobileLayout = false,
  }) {
    final primary = g.first;
    final isBundle = g.length > 1;
    final nextBase = TransactionRequestStatus.nextForImporter(primary.status);
    final blockQtyAdj = g.any((r) => r.qtyAdjustmentPendienteAliado);
    final waitingForPickup = g.every((r) =>
        r.customerPickup && r.status == TransactionRequestStatus.pedidoListo);
    final next = (nextBase != null && !blockQtyAdj && !waitingForPickup)
        ? nextBase
        : null;
    final headline =
        TransactionRequestStatus.importerOperationalHeadline(primary.status);
    final rk = _displayGroupKey(g);
    final canCancel = _canCancelGroup(g) &&
        !g.any((line) => line.qtyAdjustmentProposalId != null);
    final showQtyAdj = _showQtyAdjustmentSection(g);
    final desktop = !mobileLayout &&
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    return ImporterExpandableOrderCard(
      workspaceDetail: true,
      mobileLayout: mobileLayout,
      request: primary,
      checkoutGroupLines: isBundle ? g : null,
      ratingBar: g.any(
        (r) =>
            r.status == TransactionRequestStatus.entregado ||
            (r.status == TransactionRequestStatus.rechazado &&
                (r.canceladoPorImportador || r.canceladoPorAliado)),
      )
          ? ImporterOrderRatingBar(
              request: primary,
              lines: g,
              onSubmitted: _load,
              bundleCheckoutGroupId: isBundle ? primary.checkoutGroupId : null,
              bundleAliadoId: isBundle ? primary.aliadoId : null,
            )
          : null,
      expanded: true,
      onToggle: () => setState(() => _expandedRequestId = null),
      statusLabel:
          TransactionRequestStatus.importerFilterStatusLabelEs(primary.status),
      operationalHeadline: waitingForPickup
          ? 'Listo para retirar · El cliente confirma la recepción'
          : headline,
      nextStatus: next,
      nextActionLabel: next != null
          ? TransactionRequestStatus.importerAdvanceButtonLabel(
              next,
              checkoutGroup: isBundle,
            )
          : null,
      onAdvance: next != null ? () => _advanceGroup(context, g, next) : null,
      canCancelByImporter: canCancel,
      cancelBusy: _cancelBusyKey == rk,
      onCancelByImporter: canCancel
          ? () => _cancelarGroupAsImporter(
                context,
                g,
                rk,
              )
          : null,
      canNotifyQtyAdjustment: showQtyAdj,
      onNotifyQtyAdjustment:
          showQtyAdj ? () => _notificarAjusteCantidad(context, g) : null,
      onThreadChanged: _load,
      aliadoCreditRemaining: _creditFor(primary.aliadoId),
      deliveryActions: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ImporterOrderShippingSection(
            lines: g,
            embedded: desktop,
            onChanged: () => _load(silent: true),
          ),
        ],
      ),
      onOpenPayment: mobileLayout ? () => _openMobilePayment(g) : null,
      expandedFooter: mobileLayout
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (g.length == 1) ...[
                  ImporterOrderPagoVerificationSection(
                    compactHelp: true,
                    request: g.single,
                    onChanged: _load,
                  ),
                  ImporterOrderInvoiceSection(
                    useCompactHelp: true,
                    request: g.single,
                    onChanged: _load,
                  ),
                ] else ...[
                  ImporterOrderPagoVerificationSection(
                    compactHelp: true,
                    request: g.first,
                    bundleLines: g,
                    onChanged: _load,
                  ),
                  const SizedBox(height: 12),
                  ImporterOrderInvoiceSection(
                    useCompactHelp: true,
                    request: g.first,
                    invoiceBundleLines: g,
                    onChanged: _load,
                  ),
                ],
              ],
            ),
    );
  }
}
