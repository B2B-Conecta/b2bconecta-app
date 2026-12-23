import '../shared/order_desktop_summary.dart';
import '../shared/order_next_step.dart';
import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/importer_workflow_app_bar.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import '../shared/order_detail_layout.dart';
import '../shared/order_delivery_stepper.dart';
import '../shared/order_list_colors.dart';
import '../shared/order_list_entry.dart';
import '../shared/order_list_row.dart' show OrderStatusTag;
import '../shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/orders/shared/order_summary_header.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/features/profile/importer_commercial_settings.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/config/brand_copy.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'importer_aliado_solicitud_section.dart';
import 'package:motolink_pro_app/features/catalog/importer_promo_widgets.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';
import 'package:motolink_pro_app/features/orders/shared/order_return_buttons.dart';
import 'package:motolink_pro_app/features/orders/shared/order_card_collapsible_layout.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_status_flow_copy.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';
import 'importer_order_payment_status.dart';
import 'importer_order_qty_adjustment_bar.dart';
import 'importer_order_reservation_section.dart';
import 'importer_order_tracking_summary.dart';
import 'importer_order_web_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_web_section_bar.dart';

/// Ficha de pedido importador: cabecera clara, fecha visible y detalle simplificado.
class ImporterExpandableOrderCard extends StatelessWidget {
  const ImporterExpandableOrderCard({
    super.key,
    required this.request,
    this.checkoutGroupLines,
    required this.expanded,
    this.highlighted = false,
    required this.onToggle,
    required this.statusLabel,
    this.operationalHeadline,
    this.nextStatus,
    this.nextActionLabel,
    this.onAdvance,
    this.canCancelByImporter = false,
    this.cancelBusy = false,
    this.onCancelByImporter,
    this.canNotifyQtyAdjustment = false,
    this.onNotifyQtyAdjustment,
    this.qtyAdjustmentDisabledHint,
    this.expandedFooter,
    this.onOpenPayment,
    this.deliveryActions,
    this.onThreadChanged,
    this.ratingBar,
    this.aliadoCreditRemaining,
    this.workspaceDetail = false,
    this.mobileLayout = false,
    this.targetSection,
    this.targetSectionSerial = 0,
  });

  final TransactionRequestModel request;
  final List<TransactionRequestModel>? checkoutGroupLines;
  final bool expanded;

  /// Fila elegida en el master-detail de escritorio.
  final bool highlighted;

  /// Detalle a pantalla completa vía [OrderWorkspace] (sin accordion).
  final bool workspaceDetail;
  final bool mobileLayout;
  final OrderNotificationSection? targetSection;
  final int targetSectionSerial;
  final VoidCallback onToggle;
  final String statusLabel;
  final String? operationalHeadline;
  final String? nextStatus;
  final String? nextActionLabel;
  final VoidCallback? onAdvance;
  final bool canCancelByImporter;
  final bool cancelBusy;
  final VoidCallback? onCancelByImporter;
  final bool canNotifyQtyAdjustment;
  final VoidCallback? onNotifyQtyAdjustment;
  final String? qtyAdjustmentDisabledHint;
  final Widget? expandedFooter;
  final VoidCallback? onOpenPayment;
  final Widget? deliveryActions;
  final VoidCallback? onThreadChanged;
  final Widget? ratingBar;

  /// Saldo a favor de esta tienda con el proveedor que mira la ficha.
  final double? aliadoCreditRemaining;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final lines = (checkoutGroupLines != null && checkoutGroupLines!.length > 1)
        ? checkoutGroupLines!
        : <TransactionRequestModel>[r];
    final isCheckoutGroup = lines.length > 1;

    final uid = SupabaseService.currentUserId;
    final promoChip = importerPromoChipForLines(lines);

    final pickupSummary = _pickupSummaryLine(lines.first);
    final totalRef = lines.fold<double>(0, (a, x) => a + x.precioTotal);
    final creditApplied = lines.fold<double>(
      0,
      (sum, line) => sum + line.creditoAplicadoMonto,
    );

    final anyEntregadoPago = isCheckoutGroup
        ? lines.every((x) =>
            x.status == TransactionRequestStatus.entregado &&
            x.proveedorPagoConfirmado)
        : (r.status == TransactionRequestStatus.entregado &&
            r.proveedorPagoConfirmado);

    final showBody = workspaceDetail || expanded;
    if (workspaceDetail) {
      final colors = OrderListColors.of(context);
      final web = !mobileLayout &&
          MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
      final step = OrderNextStep.forGroup(lines, AppHomeRole.importador);
      final needsReservation =
          step?.destination == OrderDestination.reservation;
      final productsKey = GlobalKey();
      final products = OrderDetailSection(
        title: OrderDesktopFrame.of(context) == null
            ? 'Productos'
            : 'Productos del pedido',
        raised: web && !mobileLayout,
        icon: Icons.shopping_bag_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ImporterOrderQtyAdjustmentBar(
              lines: lines,
              onRequestAdjustment: onNotifyQtyAdjustment,
              webTourAnchor: web,
            ),
            if (web)
              PedidoProductosWebTable(
                lines: lines,
                viewer: PedidoDesgloseViewer.importador,
              )
            else
              TransactionRequestProductosDesgloseSection(
                lines: lines,
                compact: mobileLayout,
                viewer: PedidoDesgloseViewer.importador,
                hideSectionTitle: true,
                showPrecioHelp: false,
              ),
          ],
        ),
      );
      final isHistoricalOrder =
          lines.any((l) => l.esPedidoHistoricoPreMediacion);
      final effectiveDeliveryActions =
          isHistoricalOrder ? deliveryActions : null;
      final confirmButton =
          nextStatus != null && nextActionLabel != null && onAdvance != null
              ? FilledButton(
                  onPressed: onAdvance,
                  style: mobileLayout
                      ? FilledButton.styleFrom(
                          elevation: 6,
                          shadowColor: colors.dark
                              ? const Color(0x99000000)
                              : const Color(0x59003280),
                          shape: const StadiumBorder(),
                        )
                      : null,
                  child: Text(nextActionLabel!),
                )
              : null;
      final theme = B2BThemeExtension.of(context);
      final actionButtons = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.brandContainer,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.brand.withOpacity(0.28)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.visibility_outlined, size: 18, color: theme.brand),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    OrderStatusFlowCopy.importerStatusReadOnlyBanner,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: theme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (confirmButton != null && !mobileLayout) ...[
            const SizedBox(height: 8),
            web
                ? ImporterTourAnchor(
                    target: ImporterTourTarget.orderAdvance,
                    priority: 2,
                    child: confirmButton,
                  )
                : confirmButton,
          ],
        ],
      );
      final hasAfterSales = lines.any((l) =>
          l.postventaDevolucionAt != null ||
          l.postventaQuejaAt != null ||
          l.postventaResolucion != null);
      final afterSales = OrderDetailSection(
          title: 'Posventa',
          icon: Icons.assignment_return_outlined,
          child: OrderReturnButtons(
              lines: lines,
              allowReplyAsAliado: false,
              allowReplyAsImportador: orderLinesAllowChatReply(lines),
              dispatchReplacementAsImporter: true,
              onChanged: onThreadChanged));
      final notices = <Widget>[
        if (promoChip != null) promoChip,
        if (creditApplied > 0)
          Text('Saldo aplicado: ${formatRefAmount(creditApplied)} REF'),
        if ((aliadoCreditRemaining ?? 0) > 0)
          _OrderCreditNotice(
            amount: aliadoCreditRemaining!,
          ),
        if (web) const _ImporterUnsetConditionsNotice(),
      ];
      final hasReservation = lines.any(
        (l) =>
            (l.reservaPropuestaEstado?.trim().isNotEmpty ?? false) ||
            l.tieneReservaRegistrada,
      );
      if (mobileLayout) {
        final tracking = _ImporterSectionScrollAnchor(
          active: targetSection == OrderNotificationSection.tracking,
          serial: targetSectionSerial,
          child: OrderDetailSection(
            title: 'Seguimiento',
            icon: Icons.local_shipping_outlined,
            tonal: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OrderDeliveryStepper(lines: lines),
                const SizedBox(height: 8),
                ExpansionTile(
                  key: PageStorageKey('importer-history-${r.id}'),
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Historial del envío',
                      style: TextStyle(fontSize: 13)),
                  children: [
                    _SeguimientoBody(
                      lines: lines,
                      isCheckoutGroup: isCheckoutGroup,
                      uid: uid,
                      single: r,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
        final delivery = OrderDetailSection(
          title: 'Retiro y despacho',
          icon: Icons.warehouse_outlined,
          flat: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ImporterPickupLogisticsSection(request: lines.first),
              if (effectiveDeliveryActions != null)
                ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Coordinación de envío',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  maintainState: true,
                  children: [effectiveDeliveryActions],
                ),
            ],
          ),
        );
        const contact = OrderDetailSection(
          title: 'Contacto',
          icon: Icons.support_agent_outlined,
          flat: true,
          child: _ImporterB2bContactCard(),
        );
        final actions = OrderDetailSection(
          title: 'Gestión del pedido',
          icon: Icons.inventory_2_outlined,
          child: actionButtons,
        );
        final reservationSection = hasReservation
            ? _ImporterSectionScrollAnchor(
                active: targetSection == OrderNotificationSection.reservation,
                serial: targetSectionSerial,
                child: OrderDetailSection(
                  title: 'Reserva',
                  icon: Icons.event_outlined,
                  child: ImporterOrderReservationSection(
                    lines: lines,
                    onChanged: onThreadChanged,
                  ),
                ),
              )
            : null;
        final awaitingConfirmation = lines
            .any((line) => line.status == TransactionRequestStatus.pendiente);
        final paymentDetails = _mobilePaymentDetails(lines, colors);
        return _mobileWorkspace(
          context,
          lines: lines,
          colors: colors,
          confirmButton: confirmButton,
          sections: [
            if (step != null && !needsReservation)
              OrderNextStepCard(
                  step: step,
                  viewer: AppHomeRole.importador,
                  onOpen: step.destination == OrderDestination.products
                      ? () {
                          final target = productsKey.currentContext;
                          if (target != null) {
                            Scrollable.ensureVisible(target,
                                duration: const Duration(milliseconds: 280),
                                curve: Curves.easeOutCubic);
                          }
                        }
                      : onOpenPayment),
            ...notices,
            if (reservationSection != null) reservationSection,
            if (!awaitingConfirmation) tracking,
            KeyedSubtree(key: productsKey, child: products),
            if (awaitingConfirmation) delivery,
            if (paymentDetails != null) paymentDetails,
            if (awaitingConfirmation) tracking else delivery,
            actions,
            contact,
            if (hasAfterSales) afterSales,
            if (ratingBar != null) ratingBar!,
          ],
        );
      }
      final showPickup = importerOrderHasPickupSection(lines.first) ||
          (effectiveDeliveryActions != null);
      final trackingFolder = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OrderHistorySurface(
              child: ExpansionTile(
            key: PageStorageKey('importer-history-${r.id}'),
            tilePadding: EdgeInsets.zero,
            title: const Text('Historial del envío',
                style: TextStyle(fontSize: 13)),
            children: [
              _SeguimientoBody(
                lines: lines,
                isCheckoutGroup: isCheckoutGroup,
                uid: uid,
                single: r,
              ),
            ],
          )),
          if (hasAfterSales) ...[
            const SizedBox(height: 12),
            afterSales,
          ],
          if (ratingBar != null) ...[
            const SizedBox(height: 12),
            ratingBar!,
          ],
        ],
      );
      final pickupFolder = OrderDetailSection(
        title: OrderDesktopFrame.of(context) == null
            ? 'Retiro'
            : 'Retiro en almacén',
        icon: Icons.warehouse_outlined,
        raised: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (importerOrderHasPickupSection(lines.first))
              _ImporterPickupLogisticsSection(request: lines.first),
            if (effectiveDeliveryActions != null) ...[
              if (importerOrderHasPickupSection(lines.first))
                const SizedBox(height: 12),
              effectiveDeliveryActions,
            ],
          ],
        ),
      );
      final paymentFolder = expandedFooter is OrderDocumentCards
          ? expandedFooter!
          : OrderDetailSection(
              title: 'Factura y cobro',
              raised: true,
              icon: Icons.account_balance_wallet_outlined,
              child: expandedFooter ?? const SizedBox.shrink(),
            );
      final header = OrderSummaryHeader(
        lines: lines,
        viewerRole: AppHomeRole.importador,
        expanded: true,
        onToggle: onToggle,
        statusLabel: statusLabel,
        showToggle: false,
        detailSummary: true,
        showRoutineGuidance: false,
        actionsInHeader: true,
        onCancel: canCancelByImporter ? onCancelByImporter : null,
        cancelBusy: cancelBusy,
        chatAction: web
            ? ImporterTourAnchor(
                target: ImporterTourTarget.orderChat,
                priority: 2,
                child: OrderChatIconButton(
                  showLabel: true,
                  relatedOrderIds: lines.map((e) => e.id).toList(),
                  onOpen: () => _openChat(context, lines, isCheckoutGroup),
                ),
              )
            : OrderChatIconButton(
                showLabel: false,
                relatedOrderIds: lines.map((e) => e.id).toList(),
                onOpen: () => _openChat(context, lines, isCheckoutGroup),
              ),
      );
      final activeCount = activeOrderLines(lines).length;
      return _ImporterWebFolderDetail(
        orderIdentity: _importerOrderIdentity(r, lines),
        targetSection: targetSection,
        targetSectionSerial: targetSectionSerial,
        showPickup: showPickup,
        header: header,
        step: step,
        notices: notices,
        lines: lines,
        reservation: hasReservation || needsReservation
            ? ImporterOrderReservationSection(
                lines: lines, onChanged: onThreadChanged)
            : null,
        actions: ImporterTourAnchor(
            target: ImporterTourTarget.orderActions, child: actionButtons),
        tracking: trackingFolder,
        products: products,
        payment: paymentFolder,
        pickup: pickupFolder,
        productsBadge: activeCount > 1 ? '$activeCount' : null,
      );
    }
    return Card(
      margin:
          workspaceDetail ? EdgeInsets.zero : const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: highlighted ? AppColors.brandBlueContainer : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(workspaceDetail ? 16 : 14),
        side: BorderSide(
          color: highlighted
              ? AppColors.brand
              : workspaceDetail
                  ? AppColors.borderSubtle
                  : AppColors.borderSubtle,
          width: highlighted ? 1.4 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OrderSummaryHeader(
            lines: lines,
            viewerRole: AppHomeRole.importador,
            expanded: showBody,
            onToggle: onToggle,
            statusLabel: statusLabel,
            showToggle: !workspaceDetail,
            detailSummary: workspaceDetail,
            onCancel: canCancelByImporter ? onCancelByImporter : null,
            cancelBusy: cancelBusy,
            chatAction: OrderChatIconButton(
              showLabel: workspaceDetail,
              relatedOrderIds: lines.map((e) => e.id).toList(),
              onOpen: () => _openChat(context, lines, isCheckoutGroup),
            ),
          ),
          if (nextStatus != null &&
              nextActionLabel != null &&
              onAdvance != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onAdvance,
                  child: Text(nextActionLabel!),
                ),
              ),
            ),
          if (showBody &&
              (canNotifyQtyAdjustment || qtyAdjustmentDisabledHint != null))
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: onNotifyQtyAdjustment,
                    icon: const MaterialLucideIcon(Icons.inventory_2_outlined,
                        size: 19),
                    label: const Text('Solicitar ajuste a B2B'),
                  ),
                  if (qtyAdjustmentDisabledHint != null &&
                      onNotifyQtyAdjustment == null) ...[
                    const SizedBox(height: 4),
                    Text(
                      qtyAdjustmentDisabledHint!,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.3,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          AnimatedSize(
            duration: Duration(milliseconds: workspaceDetail ? 0 : 220),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: showBody
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (promoChip != null) ...[
                          promoChip,
                          const SizedBox(height: 10),
                        ],
                        if (creditApplied > 0) ...[
                          Text(
                              'Saldo aplicado: ${formatRefAmount(creditApplied)} REF'),
                          const SizedBox(height: 10),
                        ],
                        if ((aliadoCreditRemaining ?? 0) > 0) ...[
                          _OrderCreditNotice(amount: aliadoCreditRemaining!),
                          const SizedBox(height: 10),
                        ],
                        _DetailSummaryStrip(
                          destino: pickupSummary,
                          totalRef: totalRef,
                          currencyLabel: orderAmountCurrency(lines),
                          partidas: lines.length,
                          unidades:
                              lines.fold<int>(0, (a, x) => a + x.cantidad),
                        ),
                        if (anyEntregadoPago) ...[
                          const SizedBox(height: 10),
                          OrderCardCompactNoticeChip(
                            label: isCheckoutGroup
                                ? 'Entregado y pagado (línea validada)'
                                : 'Entregado y pagado',
                            icon: Icons.check_circle_outline,
                            color: Colors.green.shade800,
                          ),
                        ],
                        if (lines.any((l) => l.qtyAdjustmentEnRevisionB2b)) ...[
                          const SizedBox(height: 10),
                          const _InfoBanner(
                            color: Colors.amber,
                            text: 'En revisión por B2B',
                          ),
                        ],
                        if (lines.any(
                            (l) => l.qtyAdjustmentCorreccionProveedor)) ...[
                          const SizedBox(height: 10),
                          const _InfoBanner(
                            color: Colors.amber,
                            text:
                                'B2B Conecta solicitó corregir el ajuste. Envía una nueva solicitud.',
                          ),
                        ],
                        if (lines
                            .any((l) => l.qtyAdjustmentPendienteAliado)) ...[
                          const SizedBox(height: 10),
                          _InfoBanner(
                            color: Colors.amber,
                            text: isCheckoutGroup
                                ? 'Ajuste enviado al aliado por B2B Conecta.'
                                : 'Ajuste de cantidad pendiente de confirmación por B2B Conecta antes de «En preparación».',
                          ),
                        ],
                        const SizedBox(height: 12),
                        OrderCardCollapsibleSection(
                          title: 'Pedido intermediado',
                          subtitle: 'Contraparte: ${BrandCopy.name}',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'La operación, el retiro y la entrega corren por '
                                '${BrandCopy.name}. No se muestra identidad comercial '
                                'ni dirección final del cliente.',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.35,
                                  color: B2BThemeExtension.of(context)
                                      .textSecondary,
                                ),
                              ),
                              const SizedBox(height: 10),
                              const _ImporterB2bContactCard(),
                            ],
                          ),
                        ),
                        const SizedBox(height: kOrderCardSectionGap),
                        OrderCardCollapsibleSection(
                          title: 'Productos',
                          subtitle: orderCardProductosSubtitle(
                            lines,
                            viewer: PedidoDesgloseViewer.importador,
                          ),
                          initiallyExpanded: orderCardProductsInitiallyExpanded(
                            lines.first.status,
                          ),
                          child: TransactionRequestProductosDesgloseSection(
                            lines: lines,
                            compact: true,
                            viewer: PedidoDesgloseViewer.importador,
                            hideSectionTitle: true,
                            showPrecioHelp: false,
                          ),
                        ),
                        const SizedBox(height: kOrderCardSectionGap),
                        OrderCardCollapsibleSection(
                          title: 'Seguimiento',
                          subtitle: orderCardTimelineSubtitle(
                            isCheckoutGroup ? lines.first : r,
                          ),
                          initiallyExpanded: orderCardTimelineInitiallyExpanded(
                            isCheckoutGroup ? lines.first : r,
                          ),
                          child: _SeguimientoBody(
                            lines: lines,
                            isCheckoutGroup: isCheckoutGroup,
                            uid: uid,
                            single: r,
                          ),
                        ),
                        const SizedBox(height: kOrderCardSectionGap),
                        OrderCardCollapsibleSection(
                          title: 'Mensajes',
                          subtitle: 'Chat con ${BrandCopy.name}',
                          initiallyExpanded: lines.any(
                            (line) =>
                                (line.postventaDevolucionAt != null &&
                                    line.postventaResolucion == null) ||
                                line.postventaResolucion == 'cambio',
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              OrderOpenChatButton(
                                relatedOrderIds:
                                    lines.map((e) => e.id).toList(),
                                onPressed: () =>
                                    _openChat(context, lines, isCheckoutGroup),
                              ),
                              OrderReturnButtons(
                                lines: lines,
                                allowReplyAsAliado: false,
                                allowReplyAsImportador:
                                    orderLinesAllowChatReply(lines),
                                dispatchReplacementAsImporter: true,
                                onChanged: onThreadChanged,
                              ),
                            ],
                          ),
                        ),
                        if (expandedFooter != null) ...[
                          const SizedBox(height: 12),
                          expandedFooter!,
                        ],
                        if (!workspaceDetail) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: onToggle,
                              icon: const MaterialLucideIcon(
                                  Icons.keyboard_arrow_up,
                                  size: 20),
                              label: const Text('Ocultar detalle'),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (showBody && ratingBar != null) ratingBar!,
        ],
      ),
    );
  }

  Widget? _mobilePaymentDetails(
    List<TransactionRequestModel> lines,
    OrderListColors colors,
  ) {
    if (onOpenPayment == null) return null;
    final status = ImporterOrderPaymentStatus.of(lines);
    return Material(
      color: colors.detailSurface,
      borderRadius: BorderRadius.circular(14),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: LucideIcon(LucideGlyph.fileText, color: colors.accent),
        title: const Text('Pago y factura',
            style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(status.label),
        trailing: const LucideIcon(LucideGlyph.chevronRight, size: 18),
        onTap: onOpenPayment,
      ),
    );
  }

  Widget _mobileWorkspace(
    BuildContext context, {
    required List<TransactionRequestModel> lines,
    required OrderListColors colors,
    required Widget? confirmButton,
    required List<Widget> sections,
  }) {
    final entry = OrderListEntry(lines, viewerRole: AppHomeRole.importador);
    final showOperationalHeadline =
        request.status == TransactionRequestStatus.pedidoListo ||
            request.status == TransactionRequestStatus.enTransito ||
            request.status == TransactionRequestStatus.enviado;
    final pickupLocation = [request.pickupCiudad, request.pickupEstado]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toSet()
        .join(' · ');
    final location = pickupLocation.isNotEmpty
        ? 'Retiro: $pickupLocation'
        : 'Operación intermediada';
    final theme = B2BThemeExtension.of(context);
    void closeOrder() {
      OrderFloatingChat.close();
      onToggle();
    }

    return Scaffold(
      backgroundColor: colors.background,
      extendBody: true,
      appBar: importerWorkflowAppBar(
        context,
        'Pedido ${entry.reference}',
        leading: IconButton(
          tooltip: 'Volver a pedidos',
          onPressed: closeOrder,
          icon: const LucideIcon(LucideGlyph.arrowLeft),
        ),
        actions: [
          ImporterTourAnchor(
            target: ImporterTourTarget.orderChat,
            advanceOnTap: false,
            priority: 2,
            child: OrderChatIconButton(
              relatedOrderIds: lines.map((line) => line.id).toList(),
              onOpen: () => _openChat(context, lines, lines.length > 1),
              iconColor: Colors.white,
            ),
          ),
          if (canCancelByImporter && onCancelByImporter != null)
            GlassPopupMenuButton<String>(
              tooltip: 'Más opciones del pedido',
              enabled: !cancelBusy,
              onSelected: (_) => onCancelByImporter!(),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'cancel',
                  child: Text('Cancelar pedido'),
                ),
              ],
              icon: cancelBusy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const MaterialLucideIcon(Icons.more_horiz,
                      color: Colors.white),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: Builder(
        builder: (context) => SingleChildScrollView(
          key: ValueKey('importer-mobile-order-detail-${entry.reference}'),
          padding: EdgeInsets.fromLTRB(
              12, 12, 12, 16 + MediaQuery.paddingOf(context).bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.detailSurface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: theme.brandContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.handshake_outlined,
                        color: theme.brand,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(entry.provider,
                              style: TextStyle(
                                fontSize: 17,
                                color: colors.ink,
                                fontWeight: FontWeight.w800,
                              )),
                          if (location.isNotEmpty)
                            Text(location,
                                style: TextStyle(color: colors.secondary)),
                          const SizedBox(height: 5),
                          OrderStatusTag(entry: entry, compact: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (operationalHeadline case final headline?
                  when showOperationalHeadline && headline.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
                  child: Text(headline,
                      style: TextStyle(color: colors.secondary, fontSize: 13)),
                ),
              for (final section in sections) ...[
                const SizedBox(height: 10),
                section,
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: confirmButton == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: ImporterTourAnchor(
                    target: ImporterTourTarget.orderAdvance,
                    advanceOnTap: false,
                    child: confirmButton,
                  ),
                ),
              ),
            ),
    );
  }

  void _openChat(
    BuildContext context,
    List<TransactionRequestModel> lines,
    bool isCheckoutGroup,
  ) {
    final active = activeOrderLines(lines);
    final anchor = active.isNotEmpty ? active.first : lines.first;
    showOrderChatSheet(
      context: context,
      transactionRequestId: anchor.id,
      mergedThreadRequestIds:
          isCheckoutGroup ? lines.map((e) => e.id).toList() : null,
      orderLines: lines,
      allowReplyAsAliado: false,
      allowReplyAsAdmin: false,
      allowReplyAsImportador: orderLinesAllowChatReply(lines),
      deliveryGrace: orderLinesChatDeliveryGrace(lines),
      title: 'Chat · ${BrandCopy.name}',
      onThreadChanged: onThreadChanged,
    );
  }

  static String _pickupSummaryLine(TransactionRequestModel line) {
    final label = line.pickupLabel?.trim();
    if (label != null && label.isNotEmpty) {
      return 'Retiro en $label (gestionado por ${BrandCopy.name})';
    }
    final carrier = line.carrierCompanyNameSnapshot?.trim();
    if (carrier != null && carrier.isNotEmpty) {
      return 'Retiro vía $carrier · coordinado por ${BrandCopy.name}';
    }
    return 'Retiro coordinado por ${BrandCopy.name}';
  }
}

class _DetailSummaryStrip extends StatelessWidget {
  const _DetailSummaryStrip({
    required this.destino,
    required this.totalRef,
    required this.partidas,
    required this.unidades,
    this.currencyLabel = 'REF',
  });

  final String destino;
  final double totalRef;
  final String currencyLabel;
  final int partidas;
  final int unidades;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.brandBlue.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.brandBlue.withOpacity(0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            partidas == 1
                ? '1 partida · $unidades uds'
                : '$partidas partidas · $unidades uds',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            '${formatRefAmount(totalRef)} $currencyLabel',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: AppColors.brandBlue,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MaterialLucideIcon(Icons.local_shipping_outlined,
                  size: 15, color: AppColors.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  destino,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.color, required this.text});

  final MaterialColor color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.shade200),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: color.shade900,
        ),
      ),
    );
  }
}

String _importerOrderIdentity(
  TransactionRequestModel request,
  List<TransactionRequestModel> lines,
) {
  final cg = (request.checkoutGroupId?.trim().isNotEmpty ?? false)
      ? request.checkoutGroupId!.trim()
      : (request.originalCheckoutGroupId?.trim() ?? '');
  if (cg.isNotEmpty) return cg;
  if (lines.isNotEmpty) return lines.first.id;
  return request.id;
}

/// Detalle Web Importador: encabezado + marcadores (una sección a la vez).
class _ImporterWebFolderDetail extends StatefulWidget {
  const _ImporterWebFolderDetail({
    required this.orderIdentity,
    required this.targetSection,
    required this.targetSectionSerial,
    required this.showPickup,
    required this.header,
    required this.notices,
    required this.step,
    required this.tracking,
    required this.actions,
    required this.lines,
    required this.reservation,
    required this.products,
    required this.payment,
    required this.pickup,
    this.productsBadge,
  });

  final String orderIdentity;
  final OrderNotificationSection? targetSection;
  final int targetSectionSerial;
  final bool showPickup;
  final Widget header;
  final List<Widget> notices;
  final OrderNextStep? step;
  final Widget tracking;
  final Widget actions;
  final List<TransactionRequestModel> lines;
  final Widget? reservation;
  final Widget products;
  final Widget payment;
  final Widget pickup;
  final String? productsBadge;

  @override
  State<_ImporterWebFolderDetail> createState() =>
      _ImporterWebFolderDetailState();
}

class _ImporterWebFolderDetailState extends State<_ImporterWebFolderDetail> {
  late ImporterOrderWebSection _activeWebSection;
  late String _boundOrderId;

  ImporterOrderWebSection _resolveInitial(OrderNotificationSection? section) {
    final mapped = importerOrderWebSectionForNotification(section);
    if (mapped == ImporterOrderWebSection.pickup && !widget.showPickup) {
      return ImporterOrderWebSection.tracking;
    }
    return mapped ?? ImporterOrderWebSection.tracking;
  }

  @override
  void initState() {
    super.initState();
    _boundOrderId = widget.orderIdentity;
    _activeWebSection = _resolveInitial(widget.targetSection);
  }

  @override
  void didUpdateWidget(covariant _ImporterWebFolderDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.orderIdentity != _boundOrderId) {
      _boundOrderId = widget.orderIdentity;
      _activeWebSection = _resolveInitial(widget.targetSection);
      return;
    }
    if (!widget.showPickup &&
        _activeWebSection == ImporterOrderWebSection.pickup) {
      _activeWebSection = ImporterOrderWebSection.tracking;
    }
    if (widget.targetSection != oldWidget.targetSection ||
        widget.targetSectionSerial != oldWidget.targetSectionSerial) {
      final mapped =
          importerOrderWebSectionForNotification(widget.targetSection);
      if (mapped != null) {
        if (mapped == ImporterOrderWebSection.pickup && !widget.showPickup) {
          _activeWebSection = ImporterOrderWebSection.tracking;
        } else {
          _activeWebSection = mapped;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = <OrderWebSectionMeta<ImporterOrderWebSection>>[
      const OrderWebSectionMeta(
        section: ImporterOrderWebSection.tracking,
        label: 'Seguimiento',
        icon: LucideGlyph.truck,
      ),
      OrderWebSectionMeta(
        section: ImporterOrderWebSection.products,
        label: 'Productos',
        icon: LucideGlyph.package,
        badge: widget.productsBadge,
      ),
      const OrderWebSectionMeta(
          section: ImporterOrderWebSection.reservation,
          label: 'Reserva',
          icon: LucideGlyph.calendar),
      const OrderWebSectionMeta(
        section: ImporterOrderWebSection.payment,
        label: 'Factura y cobro',
        icon: LucideGlyph.receiptText,
      ),
      if (widget.showPickup)
        const OrderWebSectionMeta(
          section: ImporterOrderWebSection.pickup,
          label: 'Retiro',
          icon: LucideGlyph.warehouse,
        ),
    ];

    void open(ImporterOrderWebSection section) =>
        setState(() => _activeWebSection = section);
    void openStep(OrderDestination target) => open(switch (target) {
          OrderDestination.products => ImporterOrderWebSection.products,
          OrderDestination.reservation => ImporterOrderWebSection.reservation,
          OrderDestination.transport when widget.showPickup =>
            ImporterOrderWebSection.pickup,
          OrderDestination.purchase => ImporterOrderWebSection.payment,
          _ => ImporterOrderWebSection.tracking,
        });
    Widget activeChild() {
      switch (_activeWebSection) {
        case ImporterOrderWebSection.reservation:
          return OrderDetailSection(
              title: OrderDesktopFrame.of(context) == null
                  ? 'Reserva de mercancía'
                  : 'Reserva del pedido',
              icon: Icons.event_outlined,
              raised: true,
              child: widget.reservation ??
                  const Text(
                      'Aún no hay una propuesta de reserva para este pedido.'));
        case ImporterOrderWebSection.tracking:
          return Column(
            key: const ValueKey(ImporterOrderWebSection.tracking),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OrderDesktopSummary(
                lines: widget.lines,
                viewer: AppHomeRole.importador,
                step: widget.step,
                onStep: openStep,
                onProducts: () => open(ImporterOrderWebSection.products),
                onDocuments: () => open(ImporterOrderWebSection.payment),
                beforeProducts: [
                  if (widget.reservation case final reservation?)
                    OrderDetailSection(
                        title: 'Reserva del pedido',
                        icon: Icons.shield_outlined,
                        raised: true,
                        child: reservation)
                ],
                controls: [widget.actions],
              ),
              const SizedBox(height: 12),
              widget.tracking,
            ],
          );
        case ImporterOrderWebSection.products:
          return KeyedSubtree(
            key: const ValueKey(ImporterOrderWebSection.products),
            child: widget.products,
          );
        case ImporterOrderWebSection.payment:
          return KeyedSubtree(
            key: const ValueKey(ImporterOrderWebSection.payment),
            child: widget.payment,
          );
        case ImporterOrderWebSection.pickup:
          return KeyedSubtree(
            key: const ValueKey(ImporterOrderWebSection.pickup),
            child: widget.pickup,
          );
      }
    }

    return Column(
      key: ValueKey('importer-web-folder-$_boundOrderId'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.header,
        const SizedBox(height: 16),
        for (final notice in widget.notices) ...[
          notice,
          if (notice is! _ImporterUnsetConditionsNotice)
            const SizedBox(height: 12),
        ],
        OrderWebSectionBar<ImporterOrderWebSection>(
          selected: _activeWebSection,
          items: items,
          onSelected: (section) {
            if (section == _activeWebSection) return;
            setState(() => _activeWebSection = section);
          },
          scrollViewKey: const ValueKey('importer-order-web-section-scroll'),
          itemKeyPrefix: 'importer-order-web-tab',
        ),
        const SizedBox(height: 12),
        if (_activeWebSection == ImporterOrderWebSection.tracking)
          activeChild()
        else
          OrderDesktopSection(
              lines: widget.lines,
              viewer: AppHomeRole.importador,
              step: widget.step,
              onStep: openStep,
              onSummary: () => open(ImporterOrderWebSection.tracking),
              destination: switch (_activeWebSection) {
                ImporterOrderWebSection.products => OrderDestination.products,
                ImporterOrderWebSection.reservation =>
                  OrderDestination.reservation,
                ImporterOrderWebSection.payment => OrderDestination.purchase,
                ImporterOrderWebSection.pickup => OrderDestination.transport,
                ImporterOrderWebSection.tracking => OrderDestination.tracking,
              },
              child: activeChild()),
        if (_activeWebSection == ImporterOrderWebSection.pickup) ...[
          const SizedBox(height: 18),
          widget.tracking
        ],
      ],
    );
  }
}

class _SeguimientoBody extends StatelessWidget {
  const _SeguimientoBody({
    required this.lines,
    required this.isCheckoutGroup,
    required this.uid,
    required this.single,
  });

  final List<TransactionRequestModel> lines;
  final bool isCheckoutGroup;
  final String? uid;
  final TransactionRequestModel single;

  @override
  Widget build(BuildContext context) {
    return ImporterOrderTrackingSummary(
      lines: isCheckoutGroup ? lines : [single],
      uid: uid,
    );
  }
}

class _OrderCreditNotice extends StatelessWidget {
  const _OrderCreditNotice({
    required this.amount,
  });

  final double amount;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.brandContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Row(
          children: [
            MaterialLucideIcon(
              Icons.account_balance_wallet_outlined,
              size: 18,
              color: theme.brand,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Crédito a favor',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                    ),
                  ),
                  Text(
                    '${BrandCopy.name} · ${formatRefAmount(amount)} REF',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: theme.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Información logística autorizada para que el proveedor prepare el retiro.
/// Nunca expone nombre comercial ni dirección final del aliado.
class _ImporterPickupLogisticsSection extends StatelessWidget {
  const _ImporterPickupLogisticsSection({required this.request});

  final TransactionRequestModel request;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final label = request.pickupLabel?.trim();
    final dir = request.pickupDireccion?.trim();
    final cityState = [
      if ((request.pickupCiudad ?? '').trim().isNotEmpty)
        request.pickupCiudad!.trim(),
      if ((request.pickupEstado ?? '').trim().isNotEmpty)
        request.pickupEstado!.trim(),
    ].join(', ');
    final carrier = request.carrierCompanyNameSnapshot?.trim();
    final note = request.transporteAsignacionNota?.trim();
    final eta = request.transitEtaResumenEs?.trim();

    final hasPickupAddress = (label != null && label.isNotEmpty) ||
        (dir != null && dir.isNotEmpty) ||
        cityState.isNotEmpty;
    if (OrderDesktopFrame.of(context) != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OrderInfoRow(
            Icons.warehouse_outlined,
            label != null && label.isNotEmpty
                ? 'Punto de retiro: $label'
                : request.ownerBusinessName ?? 'Almacén',
            subtitle: [
              if (dir != null && dir.isNotEmpty) dir,
              if (cityState.isNotEmpty) cityState
            ].join(' · ')),
        Divider(color: theme.borderSubtle),
        OrderInfoRow(
            Icons.local_shipping_outlined,
            carrier != null && carrier.isNotEmpty
                ? 'Transportista asignado: $carrier'
                : 'Retiro coordinado por B2B Conecta',
            subtitle: [
              if (eta != null && eta.isNotEmpty) 'Tiempo estimado: $eta',
              if (note != null && note.isNotEmpty) 'Nota logística: $note'
            ].join(' · ')),
      ]);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Retiro coordinado por ${BrandCopy.name}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hasPickupAddress
                ? 'Prepare la mercancía en el punto de retiro confirmado de su almacén.'
                : 'Prepare la mercancía en su almacén. ${BrandCopy.name} coordina el retiro y la entrega final.',
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          if (label != null && label.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Punto de retiro: $label',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: theme.textPrimary,
              ),
            ),
          ],
          if (dir != null && dir.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              cityState.isNotEmpty ? '$dir · $cityState' : dir,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: theme.textSecondary,
              ),
            ),
          ] else if (cityState.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              cityState,
              style: TextStyle(
                fontSize: 12,
                color: theme.textSecondary,
              ),
            ),
          ],
          if (carrier != null && carrier.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Transportista asignado: $carrier',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.textPrimary,
              ),
            ),
          ],
          if (eta != null && eta.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Tiempo estimado: $eta',
              style: TextStyle(
                fontSize: 12,
                color: theme.textSecondary,
              ),
            ),
          ],
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Nota logística: $note',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: theme.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Contacto operativo del Mayorista en pedidos intermediados: B2B Conecta.
class _ImporterB2bContactCard extends StatelessWidget {
  const _ImporterB2bContactCard();

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            BrandCopy.name,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Intermediario del pedido. Use el chat del pedido o Soporte '
            'para coordinar retiro, despacho y pagos.',
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Aviso de escritorio cuando el proveedor aún no guardó condiciones mínimas.
class _ImporterUnsetConditionsNotice extends StatefulWidget {
  const _ImporterUnsetConditionsNotice();

  @override
  State<_ImporterUnsetConditionsNotice> createState() =>
      _ImporterUnsetConditionsNoticeState();
}

class _ImporterUnsetConditionsNoticeState
    extends State<_ImporterUnsetConditionsNotice> {
  ProfileModel? _profile;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final profile = await SupabaseService.fetchMyProfile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _ready = true;
      });
    } catch (_) {
      if (mounted) setState(() => _ready = true);
    }
  }

  bool get _hasConditions {
    final profile = _profile;
    if (profile == null) return true;
    final units = profile.minOrderUnits;
    return profile.hasMinOrderAmount || (units != null && units >= 1);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready || _hasConditions || _profile == null) {
      return const SizedBox.shrink();
    }
    final theme = B2BThemeExtension.of(context);
    final profile = _profile!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.surfaceCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sin condiciones mínimas',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: theme.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Este pedido sigue sin monto ni unidades mínimas. '
                'Defínelas para las próximas compras.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: theme.textSecondary,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => ImporterCommercialSettings.openDesktop(
                      context,
                      profile: profile,
                      onChanged: _load,
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.brand,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 0),
                    ),
                    child: const Text(
                      'Definir condiciones',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImporterSectionScrollAnchor extends StatefulWidget {
  const _ImporterSectionScrollAnchor({
    required this.active,
    required this.serial,
    required this.child,
  });

  final bool active;
  final int serial;
  final Widget child;

  @override
  State<_ImporterSectionScrollAnchor> createState() =>
      _ImporterSectionScrollAnchorState();
}

class _ImporterSectionScrollAnchorState
    extends State<_ImporterSectionScrollAnchor> {
  final _key = GlobalKey();
  int _lastSerial = -1;

  @override
  void initState() {
    super.initState();
    _maybeScroll();
  }

  @override
  void didUpdateWidget(covariant _ImporterSectionScrollAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && (widget.serial != _lastSerial || !oldWidget.active)) {
      _maybeScroll();
    }
  }

  void _maybeScroll() {
    if (!widget.active || widget.serial == _lastSerial) return;
    _lastSerial = widget.serial;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _key.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(key: _key, child: widget.child);
  }
}
