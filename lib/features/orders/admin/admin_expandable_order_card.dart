import 'package:motolink_pro_app/features/orders/shared/order_summary_header.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/features/reputation/order_rating_eligibility.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_panel_utils.dart';
import 'package:motolink_pro_app/features/orders/shared/order_card_collapsible_layout.dart';
import 'package:motolink_pro_app/features/commissions/order_commission_summary.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_aliado_solicitud_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_detail_layout.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';
import 'admin_mobile_order_detail.dart';
import 'admin_order_alert_sheet.dart';
import 'admin_order_provider_selector.dart';
import 'admin_order_tracking.dart';
import 'admin_recalc_tasa_bcv_button.dart';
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

  @override
  void didUpdateWidget(covariant AdminExpandableOrderCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialOrderLineId != oldWidget.initialOrderLineId) {
      _selectedProvider = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final checkoutLines = widget.checkoutGroupLines;
    final orderLines = checkoutLines != null && checkoutLines.isNotEmpty
        ? checkoutLines
        : [widget.request];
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
              lines: widget.expanded ? lines : orderLines,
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
                            AppBreakpoints.mobileMenu),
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
    final theme = B2BThemeExtension.of(context);
    final desktop =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    final raised = desktop && !widget.mobileWorkspace;
    final alertLine = lines
        .where((line) =>
            TransactionRequestStatus.isAdminBandejaOperational(line.status))
        .firstOrNull;
    final tracking = OrderDetailSection(
      title: 'Seguimiento',
      icon: Icons.local_shipping_outlined,
      tonal: true,
      raised: raised,
      child: AdminOrderTracking(lines: lines, mobile: !desktop),
    );
    final payments = OrderDetailSection(
      title: 'Pagos y gestión',
      icon: Icons.payments_outlined,
      raised: raised,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.mobileWorkspace) ...[
            Text(
              'Estado del pago, comprobantes y acciones administrativas.',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (alertLine != null) ...[
            _adminOrderAlertButton(context, alertLine),
            const SizedBox(height: 10),
          ],
          if (paymentActions != null) paymentActions,
        ],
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
    final commission = orderCardCommissionSubtitle(lines) == null
        ? null
        : OrderDetailSection(
            title: 'Comisión B2B',
            icon: Icons.receipt_long_outlined,
            raised: raised,
            child: OrderCommissionSummary(
              lines: orderLinesEligibleForCommission(lines),
              suppressOuterTitle: true,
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
      final paymentStates = lines.map(_mobilePaymentLabel).toSet();
      return AdminMobileOrderDetail(
        entry: OrderListEntry(lines, viewerRole: AppHomeRole.administrador),
        reference: reference,
        providerSelector: selector,
        orderActions: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.checkoutAction case final action?) action,
            recalc
          ],
        ),
        onBack: widget.onToggle,
        onChat: () => _openOrderChat(context, lines),
        contacts: parties.child,
        tracking: tracking,
        products: products.child,
        delivery: delivery.child,
        payment: payments.child,
        paymentStatus:
            paymentStates.length == 1 ? paymentStates.single : 'Varios estados',
        extras: [if (commission != null) commission, ...ratings],
        onAlert: alertLine == null
            ? null
            : () => showAdminOrderAlert(context: context, orderId: alertLine.id),
        onCancel: widget.onMobileCancel,
      );
    }

    final primary = <Widget>[
      tracking,
      products,
      payments,
    ];
    final secondary = <Widget>[
      delivery,
      parties,
      if (commission != null) commission,
      ...ratings,
    ];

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
          chatAction: _chatButton(context, lines: lines, showLabel: false),
        ),
        const SizedBox(height: 12),
        if (widget.checkoutAction case final action?) action,
        recalc,
        OrderDetailColumns(
          primary: primary,
          secondary: secondary,
          mobileOrder: [
            tracking,
            products,
            payments,
            delivery,
            parties,
            if (commission != null) commission,
            ...ratings,
          ],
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
      if (orderCardCommissionSubtitle(lines) != null) ...[
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: 'Comisión B2B Conecta',
          subtitle: orderCardCommissionSubtitle(lines),
          infoMessage:
              'Comisión devengada o estimada según el estado del pedido.',
          child: OrderCommissionSummary(
            lines: orderLinesEligibleForCommission(lines),
            suppressOuterTitle: true,
          ),
        ),
      ],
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
    required bool showLabel,
  }) {
    return OrderChatIconButton(
      showLabel: showLabel,
      relatedOrderIds: lines.map((e) => e.id).toList(),
      onOpen: () => _openOrderChat(context, lines),
    );
  }

  void _openOrderChat(
      BuildContext context, List<TransactionRequestModel> lines) {
    showOrderChatSheet(
      context: context,
      transactionRequestId: lines.first.id,
      mergedThreadRequestIds:
          lines.length > 1 ? lines.map((e) => e.id).toList() : null,
      orderLines: lines,
      allowReplyAsAliado: false,
      allowReplyAsAdmin: true,
      title: 'Chat del pedido',
      onThreadChanged: widget.onRequestMutated,
    );
  }

  static String _mobilePaymentLabel(TransactionRequestModel line) {
    if (line.status == TransactionRequestStatus.rechazado) return 'Cancelado';
    return switch (line.pagoEstadoRevisionEfectivo) {
      PagoRevisionEstado.aprobado => 'Pago confirmado',
      PagoRevisionEstado.enRevision => 'Pago en revisión',
      PagoRevisionEstado.rechazado => 'Pago rechazado',
      _ => line.hasProveedorFactura ? 'Pago pendiente' : 'Factura pendiente',
    };
  }
}
