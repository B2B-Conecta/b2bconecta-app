import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_summary_header.dart';
import 'package:motolink_pro_app/features/orders/shared/order_workspace.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/features/payments/pago_metodo.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/features/payments/aliado_multi_importer_payment.dart';
import 'package:motolink_pro_app/features/orders/shared/aliado_order_grouping.dart';
import 'package:motolink_pro_app/features/orders/shared/b2b_orders_panel_layout.dart';
import 'aliado_multi_importer_order_tabs.dart';
import 'aliado_order_detail_view.dart';
import 'package:motolink_pro_app/features/orders/shared/courier_timeline_widget.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_aliado_solicitud_section.dart';
import 'aliado_transit_eta_banner.dart';
import 'package:motolink_pro_app/features/orders/shared/moroso_order_visual.dart';
import 'package:motolink_pro_app/features/orders/shared/order_card_collapsible_layout.dart';
import 'package:motolink_pro_app/features/orders/admin/transaction_request_admin_sections.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';

/// Ficha compacta para aliado: resumen y detalle con importador y ciclo del envío.
class AliadoExpandableOrderCard extends StatelessWidget {
  const AliadoExpandableOrderCard({
    super.key,
    required this.request,
    this.checkoutGroupLines,
    required this.expanded,
    required this.onToggle,
    required this.statusLabel,
    this.onCancelarSolicitudPendiente,
    this.onCancelarProveedor,
    this.cancelarSolicitudPendienteBusy = false,
    this.expandedLeading,
    this.expandedFooter,
    this.multiImporterPanelBuilder,
    this.ratingBar,
    this.onChatChanged,
    this.workspaceDetail = false,
    this.compactDetail = false,
    this.viewerProfile,
    this.detailSectionsBuilder,
    this.initialOrderLineId,
    this.targetSection,
    this.targetSectionSerial = 0,
  });

  final TransactionRequestModel request;

  /// Varias filas del mismo carrito (mismo `checkout_group_id`). Si es una sola fila, dejar null.
  final List<TransactionRequestModel>? checkoutGroupLines;
  final bool expanded;
  final bool workspaceDetail;
  final bool compactDetail;
  final ProfileModel? viewerProfile;
  final AliadoDetailSectionsBuilder? detailSectionsBuilder;
  final String? initialOrderLineId;
  final OrderNotificationSection? targetSection;
  final int targetSectionSerial;
  final VoidCallback onToggle;
  final String statusLabel;

  /// Contenido al inicio de la ficha expandida (p. ej. confirmar recepción).
  final Widget? expandedLeading;

  /// Solo aplica mientras [TransactionRequestModel.status] es pendiente.
  final VoidCallback? onCancelarSolicitudPendiente;
  final ValueChanged<List<TransactionRequestModel>>? onCancelarProveedor;
  final bool cancelarSolicitudPendienteBusy;
  final Widget? expandedFooter;

  /// CTA de valoración, visible dentro del pedido abierto.
  final Widget? ratingBar;

  /// Tras enviar o recibir un mensaje desde el chat.
  final VoidCallback? onChatChanged;

  /// Carrito multi-importador: factura, pago y mensajes por proveedor (pestañas).
  final Widget Function(
    BuildContext context,
    List<TransactionRequestModel> chunk,
    int importerIndex,
    int importerTotal,
  )? multiImporterPanelBuilder;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final density = B2bOrderCardDensity.of(width);
    final lines = (checkoutGroupLines != null && checkoutGroupLines!.isNotEmpty)
        ? checkoutGroupLines!
        : <TransactionRequestModel>[request];
    final isCheckoutGroup = lines.length > 1;
    final r = request;
    final distinctImporterIds =
        lines.map((e) => e.ownerId.trim()).where((s) => s.isNotEmpty).toSet();

    /// Mismo almacén en todas las líneas: un solo bloque de contacto B2B.
    final consolidarDatosImportador =
        isCheckoutGroup && distinctImporterIds.length <= 1;
    final useMultiImporterTabs =
        isCheckoutGroup && multiImporterPanelBuilder != null;
    final porImportador = useMultiImporterTabs
        ? groupCheckoutLinesByImportador(lines)
        : const <List<TransactionRequestModel>>[];
    bool canCancelActiveLines(List<TransactionRequestModel> source) {
      final active = source
          .where(
            (line) =>
                !line.isRetiredByQtyAdjustment &&
                line.status != TransactionRequestStatus.rechazado &&
                line.status.trim().toLowerCase() != 'cancelado' &&
                !line.canceladoPorAliado &&
                !line.anuladoPorMotolink,
          )
          .toList();
      return active.isNotEmpty &&
          active.every((line) => line.aliadoPuedeCancelarHastaFacturaProveedor);
    }

    // Chat Admin ↔ Minorista: unificado para todo el pedido independientemente
    // del almacén desde el que se abra, alineado con el hilo `admin_aliado` de Admin.
    void openChat(List<TransactionRequestModel> chatLines) {
      final anchor = chatLines.isNotEmpty ? chatLines.first : lines.first;
      final counterpart = distinctImporterIds.length > 1
          ? 'B2B Conecta'
          : anchor.displaySupplierName;
      showOrderChatSheet(
        context: context,
        transactionRequestId: anchor.id,
        mergedThreadRequestIds:
            lines.length > 1 ? lines.map((line) => line.id).toList() : null,
        orderLines: lines,
        allowReplyAsAliado: orderLinesAllowChatReply(lines),
        allowReplyAsAdmin: false,
        deliveryGrace: orderLinesChatDeliveryGrace(lines),
        title: (counterpart.isNotEmpty)
            ? 'Chat · $counterpart'
            : 'Chat del pedido',
        onThreadChanged: onChatChanged,
      );
    }

    final cancelAll = onCancelarSolicitudPendiente != null &&
            canCancelActiveLines(lines)
        ? onCancelarSolicitudPendiente
        : null;
    Widget buildSummary(List<TransactionRequestModel> chatLines,
        {required VoidCallback? onCancel, String cancelLabel = 'Cancelar pedido'}) {
      return OrderSummaryHeader(
        lines: lines,
        viewerRole: AppHomeRole.aliado,
        expanded: expanded,
        onToggle: onToggle,
        statusLabel: statusLabel,
        showToggle: !workspaceDetail,
        detailSummary: workspaceDetail,
        showRoutineGuidance:
            !(workspaceDetail && detailSectionsBuilder != null),
        actionsInHeader: workspaceDetail,
        compactDetail: compactDetail,
        onCancel: onCancel,
        cancelLabel: cancelLabel,
        cancelBusy: cancelarSolicitudPendienteBusy,
        chatAction: OrderChatIconButton(
          showLabel: workspaceDetail && MediaQuery.sizeOf(context).width >= 1000,
          relatedOrderIds: lines.map((line) => line.id).toList(),
          onOpen: () => openChat(chatLines),
        ),
      );
    }

    final summary = buildSummary(lines, onCancel: cancelAll);
    if (workspaceDetail && detailSectionsBuilder != null) {
      return B2bOrderCardDensityScope(
        density: density,
        child: AliadoOrderDetailView(
          key: ValueKey(checkoutGroupExpandKey(lines)),
          lines: lines,
          summary: summary,
          summaryBuilder: (_, selected) {
            final cancelSupplier = onCancelarProveedor;
            return buildSummary(
              selected,
              onCancel: cancelSupplier == null
                  ? cancelAll
                  : canCancelActiveLines(selected)
                      ? () => cancelSupplier(selected)
                      : null,
              cancelLabel:
                  cancelSupplier != null && distinctImporterIds.length > 1
                      ? 'Cancelar a ${selected.first.displaySupplierName}'
                      : 'Cancelar pedido',
            );
          },
          compact: compactDetail,
          viewerProfile: viewerProfile,
          onMessageProvider: openChat,
          sectionsBuilder: detailSectionsBuilder!,
          initialOrderLineId: initialOrderLineId,
          targetSection: targetSection,
          targetSectionSerial: targetSectionSerial,
        ),
      );
    }
    return B2bOrderCardDensityScope(
      density: density,
      child: _AliadoOrderSurface(
        embedded: workspaceDetail,
        margin: EdgeInsets.only(bottom: density.cardMarginBottom),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            summary,
            if (workspaceDetail) OrderFulfilmentProgress(lines: lines),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: expanded
                  ? B2bOrdersPanelLayout.expandedContent(
                      context,
                      Builder(
                        builder: (ctx) {
                          final sectionGap = B2bOrdersPanelLayout.sectionGap(
                            MediaQuery.sizeOf(ctx).width,
                          );
                          return Padding(
                            padding: density.cardExpandedPadding,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!workspaceDetail)
                                  SizedBox(height: sectionGap),
                                // Recepción va debajo del seguimiento (ver bloque Seguimiento).
                                if (!useMultiImporterTabs &&
                                    expandedFooter != null) ...[
                                  if (!workspaceDetail)
                                    SizedBox(height: sectionGap),
                                  expandedFooter!,
                                ],
                                if (lines.any((x) => x.esPedidoMoroso)) ...[
                                  const SizedBox(height: 8),
                                  MorosoOrderCardNotice(
                                    request: lines.firstWhere(
                                      (x) => x.esPedidoMoroso,
                                      orElse: () => lines.first,
                                    ),
                                    expanded: true,
                                    aliadoViewer: true,
                                  ),
                                ],
                                if (isCheckoutGroup) ...[
                                  if (useMultiImporterTabs) ...[
                                    AliadoPedidoMaestroHeader(
                                      allLines: lines,
                                      porImportador: porImportador,
                                    ),
                                    SizedBox(height: sectionGap),
                                  ],
                                  OrderCardCollapsibleSection(
                                    title: 'Entrega',
                                    subtitle: lines
                                        .first.destinoEntregaLineaCompactaEs,
                                    child:
                                        TransactionRequestDestinoEntregaSection(
                                      request: lines.first,
                                      hideSectionTitle: true,
                                    ),
                                  ),
                                  if (!useMultiImporterTabs) ...[
                                    SizedBox(height: sectionGap),
                                    if (consolidarDatosImportador)
                                      OrderCardCollapsibleSection(
                                        title: 'Almacén',
                                        subtitle: orderCardPartySubtitle(
                                          businessName:
                                              lines.first.displaySupplierName,
                                        ),
                                        child:
                                            TransactionRequestImporterContactSection(
                                          request: lines.first,
                                          embedded: true,
                                        ),
                                      ),
                                    if (consolidarDatosImportador)
                                      SizedBox(height: sectionGap),
                                    OrderCardCollapsibleSection(
                                      title: 'Productos',
                                      subtitle: orderCardProductosSubtitle(
                                        lines,
                                        viewer: PedidoDesgloseViewer.aliado,
                                      ),
                                      initiallyExpanded:
                                          orderCardProductsInitiallyExpanded(
                                        lines.first.status,
                                      ),
                                      child:
                                          TransactionRequestProductosDesgloseSection(
                                        lines: lines,
                                        compact: true,
                                        viewer: PedidoDesgloseViewer.aliado,
                                        showPrecioHelp: false,
                                        showImporterGroupHeaders: true,
                                        hideSectionTitle: true,
                                      ),
                                    ),
                                    SizedBox(height: sectionGap),
                                    OrderCardCollapsibleSection(
                                      title: 'Seguimiento',
                                      subtitle: orderCardTimelineSubtitle(
                                        lines.first,
                                        aliadoViewer: true,
                                      ),
                                      initiallyExpanded:
                                          orderCardTimelineInitiallyExpanded(
                                        lines.first,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          ..._aliadoProviderTracking(
                                            lines: lines,
                                            consolidarDatosImportador:
                                                consolidarDatosImportador,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (expandedLeading != null) ...[
                                      SizedBox(height: sectionGap),
                                      expandedLeading!,
                                    ],
                                  ] else ...[
                                    SizedBox(height: sectionGap),
                                    AliadoMultiImporterOrderTabs(
                                      allLines: lines,
                                      porImportador: porImportador,
                                      importerPanelBuilder:
                                          multiImporterPanelBuilder!,
                                    ),
                                  ],
                                ] else ...[
                                  OrderCardCollapsibleSection(
                                    title: 'Almacén',
                                      subtitle: orderCardPartySubtitle(
                                          businessName: r.displaySupplierName,
                                        ),
                                    child:
                                        TransactionRequestImporterContactSection(
                                      request: r,
                                      embedded: true,
                                    ),
                                  ),
                                  SizedBox(height: sectionGap),
                                  OrderCardCollapsibleSection(
                                    title: 'Entrega',
                                    subtitle: r.destinoEntregaLineaCompactaEs,
                                    child:
                                        TransactionRequestDestinoEntregaSection(
                                      request: r,
                                      hideSectionTitle: true,
                                    ),
                                  ),
                                  SizedBox(height: sectionGap),
                                  OrderCardCollapsibleSection(
                                    title: 'Productos',
                                    subtitle: orderCardProductosSubtitle(
                                      [r],
                                      viewer: PedidoDesgloseViewer.aliado,
                                    ),
                                    initiallyExpanded:
                                        orderCardProductsInitiallyExpanded(
                                      r.status,
                                    ),
                                    child:
                                        TransactionRequestProductosDesgloseSection(
                                      lines: <TransactionRequestModel>[r],
                                      compact: true,
                                      viewer: PedidoDesgloseViewer.aliado,
                                      showPrecioHelp: false,
                                      hideSectionTitle: true,
                                    ),
                                  ),
                                  SizedBox(height: sectionGap),
                                  OrderCardCollapsibleSection(
                                    title: 'Seguimiento',
                                    subtitle: orderCardTimelineSubtitle(
                                      r,
                                      aliadoViewer: true,
                                    ),
                                    initiallyExpanded:
                                        orderCardTimelineInitiallyExpanded(r),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        AliadoTransitEtaBanner(request: r),
                                        const SizedBox(height: 8),
                                        CourierTimelineWidget(
                                          request: r,
                                          compact: true,
                                          viewerRole: AppHomeRole.aliado,
                                          showHeading: false,
                                          embedded: true,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (expandedLeading != null) ...[
                                    SizedBox(height: sectionGap),
                                    expandedLeading!,
                                  ],
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            if (expanded && ratingBar != null) ratingBar!,
          ],
        ),
      ),
    );
  }
}

class _AliadoOrderSurface extends StatelessWidget {
  const _AliadoOrderSurface(
      {required this.embedded,
      required this.margin,
      required this.clipBehavior,
      required this.child});
  final bool embedded;
  final EdgeInsetsGeometry margin;
  final Clip clipBehavior;
  final Widget child;
  @override
  Widget build(BuildContext context) => embedded
      ? child
      : Card(margin: margin, clipBehavior: clipBehavior, child: child);
}

/// Un bloque de seguimiento por proveedor (alias de almacén), con partidas debajo.
List<Widget> _aliadoProviderTracking({
  required List<TransactionRequestModel> lines,
  required bool consolidarDatosImportador,
}) {
  final byProvider = orderLinesByProvider(lines);
  final out = <Widget>[];
  var index = 0;
  for (final group in byProvider.values) {
    if (index > 0) {
      out.add(Divider(height: 1, color: AppColors.borderSubtle));
      out.add(const SizedBox(height: 12));
    }
    index++;
    final ref = providerGroupReferenceLine(group);
    final summary = orderLogisticSummary(group);
    final stageLabel = summary.labelForRole(AppHomeRole.aliado);

    if (!consolidarDatosImportador) {
      out.add(TransactionRequestImporterContactSection(
        request: ref,
        embedded: true,
      ));
      out.add(const SizedBox(height: 12));
    }

    if (byProvider.length > 1 || summary.hasStageDiscrepancy) {
      out.add(Text(
        byProvider.length > 1 ? ref.displaySupplierName : 'Esta entrega',
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
      ));
      out.add(const SizedBox(height: 4));
      out.add(Text(
        stageLabel,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.textSecondary,
        ),
      ));
      if (summary.hasStageDiscrepancy) {
        out.add(const SizedBox(height: 4));
        out.add(Text(
          'Seguimiento en curso · B2B Conecta está conciliando este envío.',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.35,
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ));
      }
      out.add(const SizedBox(height: 8));
    }

    out.add(AliadoTransitEtaBanner(request: ref));
    out.add(const SizedBox(height: 8));
    out.add(
      CourierTimelineWidget(
        request: ref,
        groupLines: group,
        compact: true,
        viewerRole: AppHomeRole.aliado,
        showHeading: false,
        embedded: true,
      ),
    );
  }
  return out;
}

class _MultiImporterPagoResumenChip extends StatelessWidget {
  const _MultiImporterPagoResumenChip({required this.lines});

  final List<TransactionRequestModel> lines;

  @override
  Widget build(BuildContext context) {
    final porImp = groupCheckoutLinesByImportador(lines);
    final n = porImp.length;
    if (n < 2) return const SizedBox.shrink();
    final ok = importadoresConPagoConfirmado(porImp);
    final color = ok == n ? Colors.green.shade700 : AppColors.brandBlue;

    return Chip(
      avatar: MaterialLucideIcon(
        ok == n ? Icons.check_circle : Icons.payments_outlined,
        size: 16,
        color: color,
      ),
      label: Text(
        '$n pagos · $ok confirmado${ok == 1 ? '' : 's'}',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
      backgroundColor: color.withOpacity(0.08),
      side: BorderSide(color: color.withOpacity(0.35)),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}

String _lineaPrecioResumenAliado(TransactionRequestModel r) {
  final buf = StringBuffer(
      '${formatRefAmount(r.precioTotal)} ${r.amountCurrencyLabel}');
  if (r.tieneDescuentoDivisasAplicadoEnPedido) {
    buf.write(' (antes ${formatRefAmount(r.refBaseTotalForPago)})');
  }
  if (r.precioTotalBsUi != null) {
    buf.write(' · ~${formatVesAmount(r.precioTotalBsUi!)} Bs');
  }
  return buf.toString();
}

class _DescuentoDivisasFichaChip extends StatelessWidget {
  const _DescuentoDivisasFichaChip({required this.request});

  final TransactionRequestModel request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final metodo = r.pagoMetodo?.trim();
    if (metodo == null || metodo.isEmpty) return const SizedBox.shrink();

    return Align(
      alignment: Alignment.centerLeft,
      child: Chip(
        avatar: MaterialLucideIcon(Icons.savings_outlined,
            size: 16, color: Colors.green.shade800),
        label: Text(
          'Descuento divisas · ${PagoMetodo.labelEs(metodo)}',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: Colors.green.shade900,
          ),
        ),
        backgroundColor: AppColors.successSurface,
        side: BorderSide(color: Colors.green.shade200),
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

String _checkoutGroupResumen(List<TransactionRequestModel> lines) {
  if (lines.isEmpty) return '';
  final uds = lines.fold<int>(0, (a, r) => a + r.cantidad);
  final imp = lines.length;
  final buf = StringBuffer(
    '$imp ${imp == 1 ? "almacén" : "almacenes"} · $uds uds · '
    '${orderAmountSummary(lines)}',
  );
  final bsVals =
      lines.map((r) => r.precioTotalBsUi).whereType<double>().toList();
  if (!orderHasMixedCurrencies(lines) &&
      bsVals.length == lines.length &&
      bsVals.isNotEmpty) {
    final sumBs = bsVals.fold<double>(0, (a, b) => a + b);
    buf.write(' · ~${formatVesAmount(sumBs)} Bs');
  }
  if (lines.any(
    (r) => r.hasAppliedVolumeDiscount,
  )) {
    buf.write(' · descuentos volumen en ficha');
  }
  return buf.toString();
}

List<Widget> _checkoutGroupEtaChips(List<TransactionRequestModel> lines) {
  final porImp = groupCheckoutLinesByImportador(lines);
  final chips = <Widget>[];
  for (final chunk in porImp) {
    if (chunk.isEmpty) continue;
    final ref = chunk.first;
    if (!AliadoTransitEtaBanner.shouldShow(ref)) continue;
    final name = ref.displaySupplierName;
    chips.add(
      AliadoTransitEtaChip(
        request: ref,
        importerName: name,
      ),
    );
  }
  if (chips.isEmpty) return const [];
  return [
    Wrap(
      spacing: 6,
      runSpacing: 4,
      children: chips,
    ),
  ];
}
