import '../shared/order_desktop_summary.dart';
import '../shared/order_next_step.dart';
import 'package:motolink_pro_app/features/orders/shared/order_summary_header.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_panel_utils.dart';
import 'package:motolink_pro_app/features/orders/shared/order_card_collapsible_layout.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_aliado_solicitud_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_detail_layout.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/qty_adjustment_status.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'admin_mobile_order_detail.dart';
import 'admin_order_alert_sheet.dart';
import 'admin_order_provider_selector.dart';
import 'admin_order_tracking.dart';
import 'admin_order_ops_pipeline.dart';
import 'admin_order_qty_adjustment_section.dart';
import 'admin_order_ratings_section.dart';
import 'admin_order_web_section_bar.dart';
import 'admin_recalc_tasa_bcv_button.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'transaction_request_admin_sections.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';

/// Alias de producto del detalle de pedido admin (`/admin/orders/detail`).
typedef OrderDetailModule = AdminExpandableOrderCard;

Widget _adminOrderAlertButton(
  BuildContext context,
  TransactionRequestModel request,
) {
  final theme = B2BThemeExtension.of(context);
  return SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      onPressed: () => showAdminOrderAlert(
        context: context,
        orderId: request.id,
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: theme.brand,
        side: BorderSide(color: theme.brand.withOpacity(0.35)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: Icon(Icons.campaign_outlined, color: theme.brand, size: 18),
      label: const Text('Enviar alerta'),
    ),
  );
}

/// Ficha compacta admin: una línea o carrito completo (`checkout_group_id`).
class AdminExpandableOrderCard extends StatefulWidget {
  const AdminExpandableOrderCard({
    super.key,
    required this.request,
    this.checkoutGroupLines,
    this.initialOrderLineId,
    required this.expanded,
    this.highlighted = false,
    required this.onToggle,
    required this.statusLabel,
    this.expandedFooter,
    this.onRequestMutated,
    this.workspaceDetail = false,
    this.mobileWorkspace = false,
    this.onMobileCancel,
    this.checkoutAction,
    this.targetSection,
    this.targetSectionSerial = 0,
  });

  final TransactionRequestModel request;
  final List<TransactionRequestModel>? checkoutGroupLines;
  final String? initialOrderLineId;
  final bool expanded;

  /// Fila elegida en el master-detail de escritorio.
  final bool highlighted;

  /// Detalle a pantalla completa vía [OrderWorkspace] (sin accordion).
  final bool workspaceDetail;
  final bool mobileWorkspace;
  final VoidCallback? onMobileCancel;
  final Widget? checkoutAction;
  final OrderNotificationSection? targetSection;
  final int targetSectionSerial;
  final VoidCallback onToggle;
  final String statusLabel;
  final Widget Function(List<TransactionRequestModel> lines)? expandedFooter;
  final VoidCallback? onRequestMutated;

  @override
  State<AdminExpandableOrderCard> createState() =>
      _AdminExpandableOrderCardState();
}

class _AdminExpandableOrderCardState extends State<AdminExpandableOrderCard> {
  AdminOrderProviderKey? _selectedProvider;
  bool _sale = false;
  late AdminOrderWebSection _activeWebSection;
  final _trackingSectionKey = GlobalKey();
  final _mobilePipeline = GlobalKey<AdminOrderOpsPipelineState>();
  final _pipelines = {
    for (final section in AdminOrderWebSection.values)
      section: GlobalKey<AdminOrderOpsPipelineState>()
  };

  void _openStep(OrderDestination destination) {
    final section = switch (destination) {
      OrderDestination.products => AdminOrderWebSection.products,
      OrderDestination.reservation => AdminOrderWebSection.reservation,
      OrderDestination.purchase ||
      OrderDestination.sale =>
        AdminOrderWebSection.documentsAndPayments,
      OrderDestination.transport => AdminOrderWebSection.transport,
      OrderDestination.closing => AdminOrderWebSection.closing,
      _ => AdminOrderWebSection.tracking,
    };
    setState(() {
      if (section == AdminOrderWebSection.documentsAndPayments) {
        _sale = destination == OrderDestination.sale;
      }
      _activeWebSection = section;
    });
    if (destination == OrderDestination.tracking) {
      _scheduleScrollToTracking(force: true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _activeWebSection != section) return;
      _pipelines[section]?.currentState?.focusStep(destination);
    });
  }

  String _orderIdentity(
    TransactionRequestModel request,
    List<TransactionRequestModel>? groupLines,
  ) {
    final cg = (request.checkoutGroupId?.trim().isNotEmpty ?? false)
        ? request.checkoutGroupId!.trim()
        : (request.originalCheckoutGroupId?.trim() ?? '');
    if (cg.isNotEmpty) return cg;
    if (groupLines != null && groupLines.isNotEmpty) {
      return groupLines.first.id;
    }
    return request.id;
  }

  @override
  void initState() {
    super.initState();
    _activeWebSection =
        adminOrderWebSectionForNotification(widget.targetSection) ??
            AdminOrderWebSection.tracking;
    _scheduleScrollToTracking();
  }

  @override
  void didUpdateWidget(covariant AdminExpandableOrderCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final prevOrder = _orderIdentity(
      oldWidget.request,
      oldWidget.checkoutGroupLines,
    );
    final nextOrder = _orderIdentity(
      widget.request,
      widget.checkoutGroupLines,
    );
    if (prevOrder != nextOrder) {
      _sale = false;
      _selectedProvider = null;
      _activeWebSection =
          adminOrderWebSectionForNotification(widget.targetSection) ??
              AdminOrderWebSection.tracking;
    } else {
      if (widget.initialOrderLineId != oldWidget.initialOrderLineId) {
        _selectedProvider = null;
      }
      if (widget.targetSection != oldWidget.targetSection ||
          widget.targetSectionSerial != oldWidget.targetSectionSerial) {
        final mapped =
            adminOrderWebSectionForNotification(widget.targetSection);
        if (mapped != null) {
          _activeWebSection = mapped;
          if (mapped == AdminOrderWebSection.documentsAndPayments) {
            _sale = false;
          }
        }
      }
    }
    if (widget.targetSection != oldWidget.targetSection ||
        widget.targetSectionSerial != oldWidget.targetSectionSerial) {
      _scheduleScrollToTracking();
    }
  }

  void _scheduleScrollToTracking({bool force = false}) {
    if (widget.mobileWorkspace ||
        (!force && widget.targetSection != OrderNotificationSection.tracking)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _trackingSectionKey.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: 0.06,
      );
    });
  }

  List<TransactionRequestModel> get _allOrderLines {
    final checkoutLines = widget.checkoutGroupLines;
    return checkoutLines != null && checkoutLines.isNotEmpty
        ? checkoutLines
        : [widget.request];
  }

  @override
  Widget build(BuildContext context) {
    final orderLines = _allOrderLines;
    final providers = adminOrderProviders(orderLines);
    final selected = providers.containsKey(_selectedProvider)
        ? _selectedProvider!
        : providers.entries
                .where((entry) => entry.value
                    .any((line) => line.id == widget.initialOrderLineId))
                .firstOrNull
                ?.key ??
            providers.keys.first;
    _selectedProvider = selected;
    final lines = providers[selected]!;
    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    final selector = providers.length > 1
        ? AdminOrderProviderSelector(
            providers: providers,
            selected: selected,
            mobile: mobile,
            onSelected: (key) {
              if (key == selected) return;
              OrderFloatingChat.close();
              setState(() {
                _selectedProvider = key;
                if (_activeWebSection ==
                    AdminOrderWebSection.documentsAndPayments) {
                  _sale = OrderNextStep.forGroup(
                              providers[key]!, AppHomeRole.administrador)
                          ?.destination ==
                      OrderDestination.sale;
                }
              });
            },
          )
        : null;
    final paymentActions = widget.expandedFooter == null
        ? null
        : KeyedSubtree(
            key: ValueKey(selected),
            child: widget.expandedFooter!(lines),
          );
    final recalc = AdminRecalcTasaBcvButton(
      key: ValueKey('recalc_$selected'),
      lines: lines,
      onDone: widget.onRequestMutated,
      providerName: lines.first.ownerBusinessName,
    );

    if (widget.workspaceDetail) {
      return _buildWorkspaceDetail(
        context,
        lines: lines,
        reference: OrderListEntry(orderLines).reference,
        selector: selector,
        paymentActions: paymentActions,
        recalc: recalc,
      );
    }

    final theme = B2BThemeExtension.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.hardEdge,
      color: widget.highlighted ? theme.brandContainer : theme.surfaceCard,
      shape: widget.highlighted
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: theme.brand.withOpacity(0.7),
                width: 1.5,
              ),
            )
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: theme.borderSubtle),
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OrderSummaryHeader(
            lines: orderLines,
            viewerRole: AppHomeRole.administrador,
            expanded: widget.expanded,
            onToggle: widget.onToggle,
            statusLabel: widget.statusLabel,
            showToggle: true,
            detailSummary: false,
            onCancel: null,
            cancelBusy: false,
            chatAction: _chatButton(
              context,
              lines: orderLines,
              initialSupplierId: widget.expanded ? lines.first.ownerId : null,
              showLabel: false,
            ),
          ),
          if (widget.expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: kOrderCardSectionGap),
                  if (selector != null) ...[
                    selector,
                    const SizedBox(height: kOrderCardSectionGap),
                  ],
                  if (widget.checkoutAction case final action?) action,
                  recalc,
                  ..._legacyAccordionSections(lines),
                  const SizedBox(height: kOrderCardSectionGap),
                  OrderCardCollapsibleSection(
                    title: 'Seguimiento',
                    child: AdminOrderTracking(
                      lines: lines,
                      mobile: MediaQuery.sizeOf(context).width <
                          AppBreakpoints.mobileMenu,
                      onRefresh: widget.onRequestMutated,
                    ),
                  ),
                  if (paymentActions != null) ...[
                    const SizedBox(height: 12),
                    paymentActions,
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWorkspaceDetail(
    BuildContext context, {
    required List<TransactionRequestModel> lines,
    required String reference,
    required Widget? selector,
    required Widget? paymentActions,
    required Widget recalc,
  }) {
    final activeLines = activeOrderLines(lines);
    final desktop =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    final raised = desktop && !widget.mobileWorkspace;
    final alertLine = activeLines
        .where((line) =>
            TransactionRequestStatus.isAdminBandejaOperational(line.status))
        .firstOrNull;
    final tracking = KeyedSubtree(
      key: _trackingSectionKey,
      child: OrderDetailSection(
        title: 'Seguimiento',
        icon: Icons.local_shipping_outlined,
        tonal: true,
        raised: raised,
        child: AdminOrderTracking(
          lines: activeLines,
          mobile: !desktop,
          externalProgress: !widget.mobileWorkspace,
          onRefresh: widget.onRequestMutated,
        ),
      ),
    );
    final step = OrderNextStep.forGroup(activeLines, AppHomeRole.administrador);
    final payments = OrderDetailSection(
      title: 'Gestión del pedido',
      icon: Icons.account_tree_outlined,
      raised: raised,
      child: AdminOrderOpsPipeline(
        key: _mobilePipeline,
        lines: activeLines,
        hasAcceptedAdjustment: lines
            .any((l) => l.qtyAdjustmentStatus == QtyAdjustmentStatus.aceptado),
        onDone: widget.onRequestMutated,
        paymentActions: paymentActions,
        alertButton: alertLine == null
            ? null
            : _adminOrderAlertButton(context, alertLine),
        showIntro: !widget.mobileWorkspace,
        targetSection: widget.targetSection,
        targetSectionSerial: widget.targetSectionSerial,
      ),
    );
    final qtyAdjustment =
        AdminOrderQtyAdjustmentSection.hasOpenAdjustment(activeLines)
            ? AdminOrderQtyAdjustmentSection(
                lines: activeLines,
                onMutated: () => widget.onRequestMutated?.call(),
              )
            : null;
    final products = OrderDetailSection(
      title: OrderDesktopFrame.of(context) == null
          ? 'Productos / partidas'
          : 'Productos del pedido',
      icon: Icons.shopping_bag_outlined,
      raised: raised,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (qtyAdjustment != null) qtyAdjustment,
          TransactionRequestProductosDesgloseSection(
            lines: lines,
            compact: false,
            desktopTable: raised,
            viewer: PedidoDesgloseViewer.importador,
            showImporterGroupHeaders: false,
            hideSectionTitle: true,
            showPrecioHelp: false,
          ),
        ],
      ),
    );
    // Columna der (~40%): entrega, partes, comisión, valoraciones.
    final delivery = OrderDetailSection(
      title: OrderDesktopFrame.of(context) == null
          ? 'Datos de entrega'
          : 'Dirección de entrega',
      icon: Icons.location_on_outlined,
      flat: true,
      raised: raised,
      child: _deliveryFor(lines),
    );
    final parties = OrderDetailSection(
      title: 'Partes del pedido',
      icon: Icons.groups_outlined,
      flat: true,
      raised: raised,
      child: TransactionRequestPartiesContactSection(
        request: lines.first,
        embedded: true,
      ),
    );
    final ratingAnchors = AdminOrderRatingsSection.ratingAnchors(lines);
    final ratings = <Widget>[
      if (ratingAnchors.isNotEmpty)
        OrderDetailSection(
          title: 'Valoraciones',
          icon: Icons.star_outline,
          raised: raised,
          child: AdminOrderRatingsSection(
            lines: lines,
            onMutated: widget.onRequestMutated,
          ),
        ),
    ];

    if (widget.mobileWorkspace) {
      return AdminMobileOrderDetail(
        step: step,
        onFocusStep: (destination) =>
            _mobilePipeline.currentState?.focusStep(destination),
        entry: OrderListEntry(lines, viewerRole: AppHomeRole.administrador),
        reference: reference,
        providerSelector: selector,
        orderActions: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.checkoutAction case final action?) action,
            recalc,
          ],
        ),
        onBack: widget.onToggle,
        onChat: () => _openOrderChat(
          context,
          _allOrderLines,
          initialSupplierId: lines.first.ownerId,
        ),
        contacts: parties.child,
        tracking: tracking,
        products: products.child,
        delivery: delivery.child,
        payment: payments.child,
        paymentStatus: orderRetailerPaymentSummary(lines).compactLabel,
        extras: ratings,
        onAlert: alertLine == null
            ? null
            : () =>
                showAdminOrderAlert(context: context, orderId: alertLine.id),
        onCancel: widget.onMobileCancel,
        targetSection: widget.targetSection,
        targetSectionSerial: widget.targetSectionSerial,
      );
    }

    final alertButton =
        alertLine == null ? null : _adminOrderAlertButton(context, alertLine);
    final sectionBarItems = <AdminOrderWebSectionMeta>[
      const AdminOrderWebSectionMeta(
        section: AdminOrderWebSection.tracking,
        label: 'Seguimiento',
        icon: LucideGlyph.truck,
      ),
      AdminOrderWebSectionMeta(
        section: AdminOrderWebSection.products,
        label: 'Productos',
        icon: LucideGlyph.shoppingBag,
        badge: '${lines.length}',
      ),
      const AdminOrderWebSectionMeta(
        section: AdminOrderWebSection.reservation,
        label: 'Reserva',
        icon: LucideGlyph.calendar,
      ),
      const AdminOrderWebSectionMeta(
        section: AdminOrderWebSection.documentsAndPayments,
        label: 'Documentos y pagos',
        icon: LucideGlyph.receiptText,
      ),
      const AdminOrderWebSectionMeta(
        section: AdminOrderWebSection.transport,
        label: 'Transporte',
        icon: LucideGlyph.mapPin,
      ),
      const AdminOrderWebSectionMeta(
        section: AdminOrderWebSection.closing,
        label: 'Cierre',
        icon: LucideGlyph.shieldCheck,
      ),
    ];

    void openDocuments() => setState(() {
          _sale = step?.destination == OrderDestination.sale;
          _activeWebSection = AdminOrderWebSection.documentsAndPayments;
        });

    Widget buildActiveWebSection() {
      switch (_activeWebSection) {
        case AdminOrderWebSection.transport:
          final transportCard = OrderDetailSection(
            title: 'Coordinación del envío',
            icon: Icons.local_shipping_outlined,
            raised: raised,
            child: AdminOrderOpsPipeline(
              lines: lines,
              onDone: widget.onRequestMutated,
              showIntro: false,
              key: _pipelines[_activeWebSection],
              visibleStageIndices: const {3},
            ),
          );
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OrderDetailSection(
                    title: 'Origen de la mercancía',
                    icon: Icons.warehouse_outlined,
                    raised: raised,
                    child: OrderDesktopFrame.of(context) != null
                        ? OrderInfoRow(Icons.warehouse_outlined,
                            lines.first.ownerBusinessName ?? 'Mayorista',
                            subtitle:
                                lines.first.ownerUbicacionFiscalMultilineaEs)
                        : Text([
                            lines.first.ownerBusinessName,
                            lines.first.ownerUbicacionFiscalMultilineaEs
                          ].whereType<String>().join(' · '))),
                const SizedBox(height: 16),
                delivery,
                const SizedBox(height: 16),
                transportCard
              ]);
        case AdminOrderWebSection.tracking:
          return OrderDesktopSummary(
            key: const ValueKey(AdminOrderWebSection.tracking),
            lines: activeLines,
            viewer: AppHomeRole.administrador,
            step: step,
            onStep: _openStep,
            onProducts: () => _openStep(OrderDestination.products),
            onDocuments: openDocuments,
            beforeProducts: [if (qtyAdjustment != null) qtyAdjustment],
            onDelivery: () => _openStep(OrderDestination.transport),
            afterProducts: OrderDesktopFrame.of(context) == null
                ? [delivery, tracking]
                : const [],
            controls:
                OrderDesktopFrame.of(context) == null ? [parties] : const [],
          );

        case AdminOrderWebSection.products:
          return KeyedSubtree(
            key: const ValueKey(AdminOrderWebSection.products),
            child: products,
          );

        case AdminOrderWebSection.reservation:
          return KeyedSubtree(
            key: const ValueKey(AdminOrderWebSection.reservation),
            child: OrderDetailSection(
              title: OrderDesktopFrame.of(context) == null
                  ? 'Reserva y vencimiento'
                  : 'Reserva del pedido',
              icon: Icons.event_outlined,
              raised: raised,
              child: AdminOrderOpsPipeline(
                lines: lines,
                onDone: widget.onRequestMutated,
                showIntro: false,
                key: _pipelines[_activeWebSection],
                visibleStageIndices: const {1},
                targetSection: widget.targetSection,
                targetSectionSerial: widget.targetSectionSerial,
              ),
            ),
          );

        case AdminOrderWebSection.documentsAndPayments:
          return KeyedSubtree(
            key: const ValueKey(AdminOrderWebSection.documentsAndPayments),
            child: AdminOrderOpsPipeline(
              lines: lines,
              onDone: widget.onRequestMutated,
              paymentActions: paymentActions,
              showIntro: false,
              key: _pipelines[_activeWebSection],
              visibleStageIndices: _sale ? const {4} : const {2},
              targetSection: widget.targetSection,
              targetSectionSerial: widget.targetSectionSerial,
              onGoToClosingReview: () {
                setState(
                  () => _activeWebSection = AdminOrderWebSection.closing,
                );
              },
            ),
          );

        case AdminOrderWebSection.closing:
          return Column(
            key: const ValueKey(AdminOrderWebSection.closing),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OrderDetailSection(
                title: 'Cierre e incidencias',
                icon: Icons.verified_outlined,
                raised: raised,
                child: AdminOrderOpsPipeline(
                  lines: lines,
                  onDone: widget.onRequestMutated,
                  desktopClosure: true,
                  showIntro: false,
                  key: _pipelines[_activeWebSection],
                  visibleStageIndices: const {5},
                  targetSection: widget.targetSection,
                  targetSectionSerial: widget.targetSectionSerial,
                ),
              ),
              for (final ratingCard in ratings) ...[
                const SizedBox(height: 12),
                ratingCard,
              ],
            ],
          );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selector != null) ...[
          selector,
          const SizedBox(height: 12),
        ],
        OrderSummaryHeader(
          lines: lines,
          viewerRole: AppHomeRole.administrador,
          expanded: true,
          onToggle: widget.onToggle,
          statusLabel: adminCheckoutGroupStatusLabel(lines),
          showToggle: false,
          detailSummary: true,
          showRoutineGuidance: false,
          actionsInHeader: true,
          onCancel: null,
          cancelBusy: false,
          chatAction: _chatButton(
            context,
            lines: _allOrderLines,
            initialSupplierId: lines.first.ownerId,
            showLabel: true,
          ),
        ),
        const SizedBox(height: 12),
        if (widget.checkoutAction case final action?) action,
        recalc,
        AdminOrderWebSectionBar(
          selected: _activeWebSection,
          items: sectionBarItems,
          onSelected: (section) {
            if (section == _activeWebSection) return;
            if (section == AdminOrderWebSection.documentsAndPayments) {
              openDocuments();
              return;
            }
            setState(() => _activeWebSection = section);
          },
        ),
        const SizedBox(height: 12),
        if (_activeWebSection == AdminOrderWebSection.documentsAndPayments) ...[
          Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12)),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final sale in [false, true])
                  ChoiceChip(
                      shape: const StadiumBorder(),
                      selectedColor: Theme.of(context)
                          .colorScheme
                          .primary
                          .withOpacity(.10),
                      labelStyle: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: _sale == sale
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.onSurfaceVariant),
                      showCheckmark: false,
                      label: Text(
                          sale ? 'Venta al minorista' : 'Compra al mayorista'),
                      selected: _sale == sale,
                      onSelected: (_) => setState(() => _sale = sale)),
              ])),
          const SizedBox(height: 16)
        ],
        if (_activeWebSection == AdminOrderWebSection.tracking) ...[
          buildActiveWebSection(),
          if (OrderDesktopFrame.of(context) != null) ...[
            const SizedBox(height: 18),
            tracking,
            const SizedBox(height: 16),
            OrderHistorySurface(
                child: ExpansionTile(
                    leading: const OrderSectionIcon(Icons.contacts_outlined),
                    title: const Text('Entrega y contactos'),
                    children: [delivery, parties]))
          ]
        ] else
          OrderDesktopSection(
              lines: activeLines,
              viewer: AppHomeRole.administrador,
              step: step,
              onStep: _openStep,
              onSummary: () => _openStep(OrderDestination.tracking),
              destination: switch (_activeWebSection) {
                AdminOrderWebSection.products => OrderDestination.products,
                AdminOrderWebSection.reservation =>
                  OrderDestination.reservation,
                AdminOrderWebSection.documentsAndPayments =>
                  _sale ? OrderDestination.sale : OrderDestination.purchase,
                AdminOrderWebSection.transport => OrderDestination.transport,
                AdminOrderWebSection.closing => OrderDestination.closing,
                AdminOrderWebSection.tracking => OrderDestination.tracking,
              },
              extras: [
                if (_activeWebSection == AdminOrderWebSection.transport)
                  parties,
                if (_activeWebSection == AdminOrderWebSection.closing &&
                    alertButton != null)
                  alertButton
              ],
              child: buildActiveWebSection()),
      ],
    );
  }

  Widget _deliveryFor(List<TransactionRequestModel> lines) {
    final destinations = <(bool, String), List<TransactionRequestModel>>{};
    for (final line in lines) {
      final key = (line.customerPickup, line.destinoEntregaTextoParaMapa);
      (destinations[key] ??= []).add(line);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, group) in destinations.values.indexed) ...[
          if (index > 0) const Divider(height: 18),
          if (destinations.length > 1)
            Text(
              group
                  .map((line) =>
                      line.productName ??
                      line.productSku ??
                      'Partida ${line.id.split('-').first}')
                  .join(' · '),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          TransactionRequestDestinoEntregaSection(
            request: group.first,
            hideSectionTitle: true,
          ),
        ],
      ],
    );
  }

  List<Widget> _legacyAccordionSections(List<TransactionRequestModel> lines) {
    final r = lines.first;
    return [
      OrderCardCollapsibleSection(
        title: 'Partes del pedido',
        subtitle: TransactionRequestPartiesContactSection.partiesSubtitle(r),
        infoMessage:
            'Tienda minorista solicitante e importador proveedor del pedido.',
        child: TransactionRequestPartiesContactSection(
          request: r,
          embedded: true,
        ),
      ),
      const SizedBox(height: kOrderCardSectionGap),
      OrderCardCollapsibleSection(
        title: 'Entrega',
        subtitle: r.destinoEntregaLineaCompactaEs,
        child: _deliveryFor(lines),
      ),
      const SizedBox(height: kOrderCardSectionGap),
      OrderCardCollapsibleSection(
        title: 'Productos',
        subtitle: orderCardProductosSubtitle(
          lines,
          viewer: PedidoDesgloseViewer.importador,
        ),
        initiallyExpanded: orderCardProductsInitiallyExpanded(r.status),
        child: TransactionRequestProductosDesgloseSection(
          lines: lines,
          compact: true,
          viewer: PedidoDesgloseViewer.importador,
          hideSectionTitle: true,
          showPrecioHelp: false,
        ),
      ),
      if (AdminOrderRatingsSection.ratingAnchors(lines).isNotEmpty) ...[
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: 'Valoraciones',
          subtitle: 'Minorista ↔ mayorista · una fila por relación',
          child: AdminOrderRatingsSection(
            lines: lines,
            onMutated: widget.onRequestMutated,
          ),
        ),
      ],
    ];
  }

  Widget _chatButton(
    BuildContext context, {
    required List<TransactionRequestModel> lines,
    String? initialSupplierId,
    required bool showLabel,
  }) {
    return OrderChatIconButton(
      showLabel: showLabel,
      relatedOrderIds: lines.map((e) => e.id).toList(),
      onOpen: () => _openOrderChat(
        context,
        lines,
        initialSupplierId: initialSupplierId,
      ),
    );
  }

  void _openOrderChat(
    BuildContext context,
    List<TransactionRequestModel> lines, {
    String? initialSupplierId,
  }) {
    showOrderChatSheet(
      context: context,
      transactionRequestId: lines.first.id,
      mergedThreadRequestIds:
          lines.length > 1 ? lines.map((e) => e.id).toList() : null,
      orderLines: lines,
      initialSupplierId: initialSupplierId,
      allowReplyAsAliado: false,
      allowReplyAsAdmin: true,
      title: 'Chat del pedido',
      onThreadChanged: widget.onRequestMutated,
    );
  }
}
