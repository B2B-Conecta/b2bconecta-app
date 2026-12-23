import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/layout/list_page_bar.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_detail_chrome.dart';
import 'package:motolink_pro_app/features/orders/admin/orders_data_table.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_widget.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'aliado_order_grouping.dart';
import 'transaction_request_model.dart';
import 'transaction_request_status.dart';
import 'order_list_colors.dart';
import 'order_detail_layout.dart';
import 'order_list_entry.dart';
import 'order_list_row.dart';
import 'package:motolink_pro_app/core/layout/scroll_compact_layout.dart';
export 'order_list_entry.dart';
export 'order_list_row.dart' show OrderStatusTag;

/// Full-width list and dedicated detail, preserving the mounted list on return.
class OrderWorkspace extends StatefulWidget {
  const OrderWorkspace(
      {super.key,
      required this.groups,
      required this.selectedKey,
      required this.onSelect,
      required this.onClose,
      required this.controls,
      required this.detailBuilder,
      required this.onRefresh,
      required this.resetKey,
      required this.onClearFilters,
      this.loading = false,
      this.compactDesktopDetail = false,
      this.viewerRole = AppHomeRole.aliado,
      this.selectedGroup,
      this.groupKey,
      this.emptyMessage,
      this.canCancelGroup,
      this.onCancelGroup,
      this.mobileDetailBuilder,
      this.mobileRowBuilder,
      this.paymentShortcutBuilder,
      this.headerBuilder});
  final List<List<TransactionRequestModel>> groups;
  final String? selectedKey;

  /// Grupo completo autorizado para el detalle abierto (evita recortar por filtro de pestaña).
  final List<TransactionRequestModel>? selectedGroup;
  final ValueChanged<String> onSelect;
  final VoidCallback onClose;
  final Widget controls;
  final Widget Function(List<TransactionRequestModel>) detailBuilder;
  final Widget Function(List<TransactionRequestModel>)? mobileDetailBuilder;
  final Widget Function(OrderListEntry entry, VoidCallback open)?
      mobileRowBuilder;
  final Widget? Function(List<TransactionRequestModel>)? paymentShortcutBuilder;
  final Future<void> Function() onRefresh;
  final Object resetKey;
  final VoidCallback onClearFilters;
  final bool loading;
  final bool compactDesktopDetail;
  final bool Function(List<TransactionRequestModel>)? canCancelGroup;
  final ValueChanged<List<TransactionRequestModel>>? onCancelGroup;
  final AppHomeRole viewerRole;

  /// Clave de fila; por defecto [checkoutGroupExpandKey].
  final String Function(List<TransactionRequestModel>)? groupKey;

  /// Mensaje cuando la lista está vacía (p. ej. alcance sin resultados).
  final String? emptyMessage;
  final Widget Function(double progress, bool detailOpen)? headerBuilder;

  @override
  State<OrderWorkspace> createState() => _OrderWorkspaceState();
}

class _OrderWorkspaceState extends State<OrderWorkspace> {
  final _scrollProgress = ValueNotifier<double>(0);

  @override
  void dispose() {
    _scrollProgress.dispose();
    super.dispose();
  }

  /// Admin: habilita «Cancelar / Suspender» en [OrdersDataTable].

  String _keyOf(List<TransactionRequestModel> g) =>
      (widget.groupKey ?? checkoutGroupExpandKey)(g);

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final OrderWorkspace(
          :groups,
          :selectedKey,
          :resetKey,
          :onClose,
          :onSelect,
          :loading,
          :controls,
          :viewerRole,
          :onClearFilters,
          :emptyMessage,
          :onRefresh,
          :detailBuilder,
          :mobileDetailBuilder,
          :mobileRowBuilder,
          :canCancelGroup,
          :onCancelGroup,
          :headerBuilder
        ) = widget;
        final selected = selectedKey == null
            ? null
            : (widget.selectedGroup ??
                groups.where((g) => _keyOf(g) == selectedKey).firstOrNull);
        final detailOpen = selected != null;
        final selectedEntry = selected == null
            ? null
            : OrderListEntry(selected, viewerRole: viewerRole);
        final publishChrome = selectedEntry != null &&
            widget.compactDesktopDetail &&
            headerBuilder == null &&
            mobileDetailBuilder == null &&
            constraints.maxWidth >= AppBreakpoints.mobileMenu;
        final mobileRetailer =
            headerBuilder != null && viewerRole == AppHomeRole.aliado;
        final compactCards = mobileRetailer || mobileDetailBuilder != null;
        final desktopDetail = widget.compactDesktopDetail &&
            !compactCards &&
            mobileRowBuilder == null &&
            MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
        final useCorporateAdmin =
            viewerRole == AppHomeRole.administrador && mobileRowBuilder == null;
        final adminDesktopList = useCorporateAdmin && !detailOpen;
        final colors = OrderListColors.of(context);
        final background = !desktopDetail || colors.dark
            ? colors.background
            : detailOpen
                ? colors.theme.surfaceSubtle
                : colors.surface;
        const tableShadowPadding = EdgeInsets.fromLTRB(12, 8, 12, 12);
        final horizontalPadding = (constraints.maxWidth >= 700 ? 20.0 : 12.0) -
            (adminDesktopList ? tableShadowPadding.left : 0);
        final navigationInset =
            compactCards ? MediaQuery.paddingOf(context).bottom : 0.0;
        return ScrollCompactLayout(
            resetKey: (selectedKey, resetKey),
            scrollProgress:
                headerBuilder == null || detailOpen ? null : _scrollProgress,
            collapseHeadingWhenCompact: true,
            builder: (context, compact) {
              final body = PopScope<Object?>(
                canPop: !detailOpen,
                onPopInvokedWithResult: (didPop, result) {
                  if (!didPop && detailOpen) {
                    OrderFloatingChat.close();
                    onClose();
                  }
                },
                child: ColoredBox(
                    color: background,
                    child: AnimatedPadding(
                      duration: ScrollCompactLayout.motionDuration(context),
                      curve: Curves.easeOutCubic,
                      padding: detailOpen && mobileDetailBuilder != null
                          ? EdgeInsets.zero
                          : EdgeInsets.fromLTRB(
                              horizontalPadding,
                              desktopDetail && detailOpen
                                  ? 12
                                  : compact || publishChrome
                                      ? 4
                                      : (constraints.maxWidth >= 700 ? 20 : 12),
                              horizontalPadding,
                              detailOpen ? 20 : 4),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (loading)
                              const LinearProgressIndicator(minHeight: 2),
                            if (!detailOpen) ...[
                              if (adminDesktopList)
                                Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: tableShadowPadding.left,
                                  ),
                                  child: controls,
                                )
                              else
                                controls,
                              SizedBox(
                                height:
                                    compactCards || compact || adminDesktopList
                                        ? 4
                                        : 12,
                              ),
                            ],
                            Expanded(
                                child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                  Flexible(
                                      flex: detailOpen ? 0 : 1,
                                      fit: detailOpen
                                          ? FlexFit.loose
                                          : FlexFit.tight,
                                      child: Offstage(
                                          offstage: detailOpen,
                                          child: ConstrainedBox(
                                              constraints: BoxConstraints(
                                                  maxWidth:
                                                      constraints.maxWidth),
                                              child: LayoutBuilder(builder:
                                                  (context, listConstraints) {
                                                if (useCorporateAdmin) {
                                                  return SingleChildScrollView(
                                                    padding: tableShadowPadding,
                                                    child: OrdersDataTable(
                                                      groups: groups,
                                                      selectedKey: selectedKey,
                                                      loading: loading,
                                                      emptyMessage:
                                                          emptyMessage,
                                                      onClearFilters:
                                                          onClearFilters,
                                                      onRefresh: onRefresh,
                                                      resetKey: resetKey,
                                                      canCancel: canCancelGroup,
                                                      onCancel: onCancelGroup,
                                                      onOpen: (g) =>
                                                          onSelect(_keyOf(g)),
                                                    ),
                                                  );
                                                }
                                                final table =
                                                    listConstraints.maxWidth >=
                                                            900 &&
                                                        MediaQuery.textScalerOf(
                                                                    context)
                                                                .scale(14) <
                                                            20;
                                                final guideImporterRow =
                                                    viewerRole ==
                                                        AppHomeRole.importador;
                                                var guidedPending = false;
                                                return Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      if (table)
                                                        OrderListColumnsHeader(
                                                          partyLabel: switch (
                                                              viewerRole) {
                                                            AppHomeRole
                                                                  .aliado =>
                                                              'Almacén',
                                                            AppHomeRole
                                                                  .importador =>
                                                              'Contraparte',
                                                            AppHomeRole
                                                                  .administrador =>
                                                              'Partes',
                                                          },
                                                        ),
                                                      Expanded(
                                                          child: groups.isEmpty
                                                              ? _OrdersEmpty(
                                                                  onClear:
                                                                      onClearFilters,
                                                                  message:
                                                                      emptyMessage,
                                                                )
                                                              : PagedItems<
                                                                  List<
                                                                      TransactionRequestModel>>(
                                                                  items: groups,
                                                                  itemKey:
                                                                      _keyOf,
                                                                  pagerAtBottom:
                                                                      true,
                                                                  compactPageBar:
                                                                      compactCards,
                                                                  scrollPageBar:
                                                                      navigationInset >
                                                                          0,
                                                                  pageSizeOptions:
                                                                      compactCards
                                                                          ? const [
                                                                              10
                                                                            ]
                                                                          : listPageSizeOptions,
                                                                  pageBarBottomPadding:
                                                                      0,
                                                                  separator:
                                                                      table
                                                                          ? 0
                                                                          : 8,
                                                                  pageBarBuilder: (bar) =>
                                                                      _pageFooter(
                                                                          context,
                                                                          bar),
                                                                  resetKey:
                                                                      resetKey,
                                                                  padding: EdgeInsets.only(
                                                                      top: table
                                                                          ? 0
                                                                          : compactCards
                                                                              ? 2
                                                                              : 8,
                                                                      bottom: 8 + navigationInset),
                                                                  onRefresh:
                                                                      onRefresh,
                                                                  itemBuilder:
                                                                      (g) {
                                                                    final entry =
                                                                        OrderListEntry(
                                                                            g,
                                                                            viewerRole:
                                                                                viewerRole);
                                                                    void open() =>
                                                                        onSelect(
                                                                            _keyOf(g));
                                                                    if (mobileRowBuilder
                                                                        case final buildRow?) {
                                                                      return buildRow(
                                                                          entry,
                                                                          open);
                                                                    }
                                                                    final guide =
                                                                        guideImporterRow &&
                                                                            !guidedPending &&
                                                                            entry.awaitingConfirmation;
                                                                    if (guide) {
                                                                      guidedPending =
                                                                          true;
                                                                    }
                                                                    return OrderListRow(
                                                                      entry:
                                                                          entry,
                                                                      table:
                                                                          table,
                                                                      retailerCard:
                                                                          compactCards,
                                                                      paymentAction: widget
                                                                          .paymentShortcutBuilder
                                                                          ?.call(
                                                                              g),
                                                                      guidePending:
                                                                          guide,
                                                                      selected:
                                                                          _keyOf(g) ==
                                                                              selectedKey,
                                                                      onOpen:
                                                                          open,
                                                                    );
                                                                  },
                                                                )),
                                                    ]);
                                              })))),
                                  if (selected != null &&
                                      mobileDetailBuilder != null)
                                    Expanded(
                                      child: KeyedSubtree(
                                        key: ValueKey(_keyOf(selected)),
                                        child: mobileDetailBuilder(selected),
                                      ),
                                    ),
                                  if (selected != null &&
                                      mobileDetailBuilder == null) ...[
                                    Expanded(
                                        flex: 1,
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              if (desktopDetail &&
                                                  publishChrome)
                                                _ImporterOrderChromeBinder(
                                                    reference:
                                                        selectedEntry.reference,
                                                    status:
                                                        selectedEntry.status,
                                                    onClose: _closeDetail),
                                              if (!desktopDetail)
                                                AnimatedPadding(
                                                    duration:
                                                        ScrollCompactLayout
                                                            .motionDuration(
                                                                context),
                                                    curve: Curves.easeOutCubic,
                                                    padding: publishChrome
                                                        ? EdgeInsets.zero
                                                        : EdgeInsets.fromLTRB(
                                                            mobileRetailer
                                                                ? 0
                                                                : 16,
                                                            compact ||
                                                                    mobileRetailer
                                                                ? 0
                                                                : 8,
                                                            8,
                                                            compact ||
                                                                    mobileRetailer
                                                                ? 0
                                                                : 8),
                                                    child: Row(children: [
                                                      if (publishChrome)
                                                        _ImporterOrderChromeBinder(
                                                          reference:
                                                              selectedEntry
                                                                  .reference,
                                                          status: selectedEntry
                                                              .status,
                                                          onClose: _closeDetail,
                                                        ),
                                                      IconButton(
                                                          onPressed: () {
                                                            OrderFloatingChat
                                                                .close();
                                                            onClose();
                                                          },
                                                          tooltip:
                                                              'Volver a pedidos',
                                                          icon: const MaterialLucideIcon(
                                                              Icons
                                                                  .arrow_back)),
                                                      Expanded(
                                                          child: Text(
                                                              'Pedido ${selectedEntry!.reference}',
                                                              style: TextStyle(
                                                                  fontSize: 16,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color: AppColors
                                                                      .textPrimary))),
                                                    ])),
                                              if (!desktopDetail)
                                                SizedBox(
                                                    height:
                                                        compact || publishChrome
                                                            ? 0
                                                            : mobileRetailer
                                                                ? 4
                                                                : 12),
                                              Expanded(
                                                  child: SingleChildScrollView(
                                                      key: ValueKey(
                                                          'order-detail-${_keyOf(selected)}'),
                                                      padding: EdgeInsets.only(
                                                          bottom: 20 +
                                                              navigationInset),
                                                      child: desktopDetail
                                                          ? OrderDesktopFrame(
                                                              onBack: () {
                                                                OrderFloatingChat
                                                                    .close();
                                                                onClose();
                                                              },
                                                              child:
                                                                  detailBuilder(
                                                                      selected))
                                                          : detailBuilder(
                                                              selected))),
                                            ])),
                                  ],
                                ])),
                          ]),
                    )),
              );
              final buildHeader = headerBuilder;
              if (buildHeader == null) return body;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!detailOpen || mobileDetailBuilder == null)
                    ValueListenableBuilder<double>(
                      valueListenable: _scrollProgress,
                      builder: (context, progress, _) =>
                          buildHeader(progress, detailOpen),
                    ),
                  Expanded(key: const ValueKey('order-workspace'), child: body),
                ],
              );
            });
      });

  void _closeDetail() {
    OrderFloatingChat.close();
    widget.onClose();
  }

  Widget _pageFooter(BuildContext context, Widget child) => Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        decoration: BoxDecoration(
          color: OrderListColors.of(context).background,
          border: Border(
              top: BorderSide(color: OrderListColors.of(context).border)),
        ),
        child: child,
      );
}

class _OrdersEmpty extends StatelessWidget {
  const _OrdersEmpty({required this.onClear, this.message});
  final VoidCallback onClear;
  final String? message;
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MaterialLucideIcon(
                      Icons.search_off,
                      size: 32,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      message ?? 'No encontramos pedidos con estos filtros.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: onClear,
                      child: const Text('Ver todos los pedidos'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Shipping progress only; payment is negotiated independently of delivery.
class OrderFulfilmentProgress extends StatelessWidget {
  const OrderFulfilmentProgress(
      {super.key,
      required this.lines,
      this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 16)});
  final List<TransactionRequestModel> lines;
  final EdgeInsetsGeometry padding;
  static int phase(String status) => orderShippingPhase(status);
  @override
  Widget build(BuildContext context) {
    final phases =
        lines.map((l) => phase(l.status)).where((p) => p >= 0).toList();
    if (phases.isEmpty) return const SizedBox.shrink();
    final current = phases.reduce((a, b) => a < b ? a : b);
    final done =
        lines.every((l) => l.status == TransactionRequestStatus.entregado);
    const labels = ['Confirmación', 'Preparación', 'En camino', 'Entrega'];
    return Padding(
        padding: padding,
        child: LayoutBuilder(builder: (context, constraints) {
          final columns = constraints.maxWidth < 390 ||
                  MediaQuery.textScalerOf(context).scale(12) > 16
              ? 2
              : 4;
          return Wrap(runSpacing: 12, children: [
            for (var i = 0; i < labels.length; i++)
              SizedBox(
                  width: constraints.maxWidth / columns,
                  child: Row(children: [
                    MaterialLucideIcon(
                        i < current || done
                            ? Icons.check_circle
                            : i == current
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                        size: 18,
                        color: i <= current
                            ? Theme.of(context).colorScheme.primary
                            : AppColors.textSecondary),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Text(labels[i],
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: i == current
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: i <= current
                                    ? AppColors.textPrimary
                                    : AppColors.textSecondary))),
                  ]))
          ]);
        }));
  }
}

/// Publica el pedido abierto en el encabezado de escritorio, después del frame.
class _ImporterOrderChromeBinder extends StatefulWidget {
  const _ImporterOrderChromeBinder({
    required this.reference,
    required this.status,
    required this.onClose,
  });

  final String reference;
  final String status;
  final VoidCallback onClose;

  @override
  State<_ImporterOrderChromeBinder> createState() =>
      _ImporterOrderChromeBinderState();
}

class _ImporterOrderChromeBinderState
    extends State<_ImporterOrderChromeBinder> {
  void _publish() {
    ImporterOrderDetailChrome.instance.publish(
      reference: widget.reference,
      statusLabel: widget.status,
      onClose: widget.onClose,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _publish();
    });
  }

  @override
  void didUpdateWidget(covariant _ImporterOrderChromeBinder oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _publish();
    });
  }

  @override
  void dispose() {
    ImporterOrderDetailChrome.instance.release(widget.onClose);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
