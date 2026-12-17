import 'package:motolink_pro_app/features/orders/shared/order_summary_header.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/features/reputation/order_rating_eligibility.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_panel_utils.dart';
import 'package:motolink_pro_app/features/orders/shared/order_card_collapsible_layout.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_aliado_solicitud_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_detail_layout.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'admin_mobile_order_detail.dart';
import 'admin_order_alert_sheet.dart';
import 'admin_order_provider_selector.dart';
import 'admin_order_tracking.dart';
import 'admin_order_ops_pipeline.dart';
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
  late AdminOrderWebSection _activeWebSection;
  final _trackingSectionKey = GlobalKey();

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
        }
      }
    }
    if (widget.targetSection != oldWidget.targetSection ||
        widget.targetSectionSerial != oldWidget.targetSectionSerial) {
      _scheduleScrollToTracking();
    }
  }

  void _scheduleScrollToTracking() {
    if (widget.mobileWorkspace ||
        widget.targetSection != OrderNotificationSection.tracking) {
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
                .where((entry) =>
                    entry.value.any((line) => line.id == widget.initialOrderLineId))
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
              setState(() => _selectedProvider = key);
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
      lines: orderLines,
      onDone: widget.onRequestMutated,
      allProviders: selector != null,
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
    final desktop =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    final raised = desktop && !widget.mobileWorkspace;
    final alertLine = lines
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
          lines: lines,
          mobile: !desktop,
          onRefresh: widget.onRequestMutated,
        ),
      ),
    );
    final payments = OrderDetailSection(
      title: 'Gestión del pedido',
      icon: Icons.account_tree_outlined,
      raised: raised,
      child: AdminOrderOpsPipeline(
        lines: lines,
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
    final products = OrderDetailSection(
      title: 'Productos / partidas',
      icon: Icons.shopping_bag_outlined,
      raised: raised,
      child: TransactionRequestProductosDesgloseSection(
        lines: lines,
        compact: false,
        viewer: PedidoDesgloseViewer.importador,
        showImporterGroupHeaders: false,
        hideSectionTitle: true,
        showPrecioHelp: false,
      ),
    );
    // Columna der (~40%): entrega, partes, comisión, valoraciones.
    final delivery = OrderDetailSection(
      title: 'Datos de entrega',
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
    final ratings = <Widget>[
      if (lines.any((l) =>
          l.aliadoExperienceSubmittedAt != null ||
          lineaElegibleValoracionAliado(l)))
        OrderDetailSection(
          title: 'Valoración tienda',
          icon: Icons.star_outline,
          raised: raised,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final line in lines.where((l) =>
                  l.aliadoExperienceSubmittedAt != null ||
                  lineaElegibleValoracionAliado(l)))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TransactionRequestAliadoExperienceAdminSection(
                    request: line,
                    hideSectionTitle: true,
                    onMutated: widget.onRequestMutated,
                  ),
                ),
            ],
          ),
        ),
      if (lines.any((l) =>
          lineaElegibleValoracionImportador(l) ||
          l.aliadoExperienceSubmittedAt != null))
        OrderDetailSection(
          title: 'Valoración mayorista',
          icon: Icons.rate_review_outlined,
          raised: raised,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final line in lines.where((l) =>
                  lineaElegibleValoracionImportador(l) ||
                  l.aliadoExperienceSubmittedAt != null))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TransactionRequestImporterRatingAdminSection(
                    request: line,
                    onMutated: widget.onRequestMutated,
                  ),
                ),
            ],
          ),
        ),
    ];

    if (widget.mobileWorkspace) {
      return AdminMobileOrderDetail(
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
            : () => showAdminOrderAlert(context: context, orderId: alertLine.id),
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
        section: AdminOrderWebSection.closing,
        label: 'Cierre',
        icon: LucideGlyph.shieldCheck,
      ),
    ];

    Widget buildActiveWebSection() {
      switch (_activeWebSection) {
        case AdminOrderWebSection.tracking:
          final transportCard = OrderDetailSection(
            title: 'Transporte',
            icon: Icons.local_shipping_outlined,
            raised: raised,
            child: AdminOrderOpsPipeline(
              lines: lines,
              onDone: widget.onRequestMutated,
              showIntro: false,
              visibleStageIndices: const {3},
            ),
          );
          return OrderDetailColumns(
            key: const ValueKey(AdminOrderWebSection.tracking),
            primary: [tracking, transportCard],
            secondary: [delivery, parties],
            mobileOrder: [tracking, transportCard, delivery, parties],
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
              title: 'Reserva y vencimiento',
              icon: Icons.event_outlined,
              raised: raised,
              child: AdminOrderOpsPipeline(
                lines: lines,
                onDone: widget.onRequestMutated,
                showIntro: false,
                visibleStageIndices: const {1},
                targetSection: widget.targetSection,
                targetSectionSerial: widget.targetSectionSerial,
              ),
            ),
          );

        case AdminOrderWebSection.documentsAndPayments:
          return KeyedSubtree(
            key: const ValueKey(AdminOrderWebSection.documentsAndPayments),
            child: OrderDetailSection(
              title: 'Documentos y pagos',
              icon: Icons.receipt_long_outlined,
              raised: raised,
              child: AdminOrderOpsPipeline(
                lines: lines,
                onDone: widget.onRequestMutated,
                paymentActions: paymentActions,
                showIntro: false,
                visibleStageIndices: const {2, 4},
                targetSection: widget.targetSection,
                targetSectionSerial: widget.targetSectionSerial,
              ),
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
                  alertButton: alertButton,
                  showIntro: false,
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
            showLabel: false,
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
            setState(() => _activeWebSection = section);
          },
        ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.topCenter,
            children: [
              ...previousChildren,
              if (currentChild != null) currentChild,
            ],
          ),
          child: buildActiveWebSection(),
        ),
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
      if (r.aliadoExperienceSubmittedAt != null ||
          lineaElegibleValoracionAliado(r)) ...[
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: 'Valoración de la tienda minorista',
          subtitle: r.aliadoExperienceStars != null
              ? '${r.aliadoExperienceStars}/5 post-entrega'
              : (r.aliadoExperienceSubmittedAt != null
                  ? 'Comentario registrado'
                  : 'Pendiente — admin puede registrar'),
          child: TransactionRequestAliadoExperienceAdminSection(
            request: r,
            hideSectionTitle: true,
            onMutated: widget.onRequestMutated,
          ),
        ),
      ],
      if (lineaElegibleValoracionImportador(r) ||
          r.aliadoExperienceSubmittedAt != null) ...[
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: 'Valoración del mayorista',
          subtitle: 'A la tienda minorista de este pedido',
          child: TransactionRequestImporterRatingAdminSection(
            request: r,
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
