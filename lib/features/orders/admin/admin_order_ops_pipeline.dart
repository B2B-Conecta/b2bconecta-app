import '../shared/order_detail_layout.dart';
import '../shared/order_list_entry.dart';
import '../../profile/app_home_role.dart';
import '../shared/order_next_step.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_factura_b2b_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_flow_blocks.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_incidents_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_milestones_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_minorista_comprobante_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_minorista_pago_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_reservation_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_supplier_payment_condition_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_transport_section.dart';
import 'package:motolink_pro_app/features/logistics/carrier_decision.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/qty_adjustment_status.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

enum _PipelineTone { ready, pending, blocked }

/// Orquestación Admin del pedido intermediado: etapas en secuencia natural.
class AdminOrderOpsPipeline extends StatefulWidget {
  const AdminOrderOpsPipeline({
    super.key,
    required this.lines,
    this.hasAcceptedAdjustment = false,
    this.onDone,
    this.paymentActions,
    this.alertButton,
    this.showIntro = true,
    this.desktopClosure = false,
    this.visibleStageIndices,
    this.targetSection,
    this.targetSectionSerial = 0,
    this.onGoToClosingReview,
  });

  final List<TransactionRequestModel> lines;
  final bool hasAcceptedAdjustment;
  final VoidCallback? onDone;

  /// Footer de fulfillment: factura B2B, avance de estado y revisión de pago.
  final Widget? paymentActions;
  final Widget? alertButton;
  final bool showIntro;
  final bool desktopClosure;

  /// Permite renderizar un subconjunto de etapas (1..5), p. ej. por marcador en Admin Web.
  final Set<int>? visibleStageIndices;

  /// Sección a enfocar suavemente al abrir desde una notificación o CTA.
  final OrderNotificationSection? targetSection;
  final int targetSectionSerial;

  /// Desde Venta → «Ir a revisión» (pestaña Cierre en Web / scroll en Móvil).
  final VoidCallback? onGoToClosingReview;

  @override
  State<AdminOrderOpsPipeline> createState() => AdminOrderOpsPipelineState();
}

class AdminOrderOpsPipelineState extends State<AdminOrderOpsPipeline> {
  final _reservationKey = GlobalKey();
  final _invoiceKey = GlobalKey();
  final _paymentKey = GlobalKey();
  final _incidentsKey = GlobalKey();
  final _transportKey = GlobalKey();
  final _saleKey = GlobalKey();

  void focusStep(OrderDestination destination) {
    final key = switch (destination) {
      OrderDestination.reservation => _reservationKey,
      OrderDestination.purchase => _invoiceKey,
      OrderDestination.transport => _transportKey,
      OrderDestination.sale => _saleKey,
      OrderDestination.closing => _incidentsKey,
      _ => null,
    };
    if (key?.currentContext case final ctx?) {
      Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: 0.06);
    }
  }

  @override
  void initState() {
    super.initState();
    _scheduleScrollToTarget();
  }

  @override
  void didUpdateWidget(covariant AdminOrderOpsPipeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.targetSection != oldWidget.targetSection ||
        widget.targetSectionSerial != oldWidget.targetSectionSerial) {
      _scheduleScrollToTarget();
    }
  }

  void _scheduleScrollToTarget() {
    final section = widget.targetSection;
    if (section == null) return;
    final key = switch (section) {
      OrderNotificationSection.reservation => _reservationKey,
      OrderNotificationSection.invoice => _invoiceKey,
      OrderNotificationSection.payment => _paymentKey,
      OrderNotificationSection.incidents => _incidentsKey,
      OrderNotificationSection.tracking ||
      OrderNotificationSection.chat =>
        null,
    };
    if (key == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = key.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lines;
    final onDone = widget.onDone;
    final paymentActions = widget.paymentActions;
    final alertButton = widget.alertButton;
    final showIntro = widget.showIntro;
    final theme = B2BThemeExtension.of(context);
    if (lines.isEmpty) return const SizedBox.shrink();

    Widget documents(bool sale, Widget invoice, Widget payment) {
      if (OrderDesktopFrame.of(context) == null ||
          widget.visibleStageIndices?.length != 1) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [invoice, const SizedBox(height: 10), payment]);
      }
      return OrderDocumentCards(
          invoice: invoice,
          payment: payment,
          invoiceLabel: sale ? 'Factura de B2B' : 'Factura del mayorista',
          paymentLabel: sale ? 'Cobro al minorista' : 'Pago al mayorista',
          amount: OrderListEntry(lines, viewerRole: AppHomeRole.administrador)
              .amount,
          party: sale
              ? (lines.first.aliadoBusinessName ?? 'Tienda minorista')
              : (lines.first.ownerBusinessName ?? 'Mayorista'),
          status: sale ? 'B2B Conecta → Tienda' : 'Mayorista → B2B Conecta');
    }

    final stages = <_PipelineStageData>[
      _PipelineStageData(
        index: 1,
        sectionKey: _reservationKey,
        title: 'Reserva y vencimiento',
        help: lines.any((l) => l.reservaPropuestaPendiente)
            ? 'El mayorista debe responder a la propuesta.'
            : lines.every((l) => l.reservaVigente || l.reservaAceptadaBloqueada)
                ? 'La mercancía queda apartada según el acuerdo con el mayorista.'
                : 'Consulta la disponibilidad antes de acordar una fecha con el mayorista.',
        tone: _reservaTone(lines),
        badge: _reservaBadge(
          lines,
          hasAcceptedAdjustment: widget.hasAcceptedAdjustment ||
              lines.any(
                  (l) => l.qtyAdjustmentStatus == QtyAdjustmentStatus.aceptado),
        ),
        child: AdminOrderReservationSection(
          lines: lines,
          hasAcceptedAdjustment: widget.hasAcceptedAdjustment,
          onDone: onDone,
        ),
      ),
      _PipelineStageData(
        index: 2,
        sectionKey: _invoiceKey,
        title: 'Compra al mayorista',
        help:
            'Factura del importador a B2B y comprobante de pago B2B → Importador.',
        tone: _compraTone(lines),
        badge: _compraBadge(lines),
        child: AdminOrderFlowBlock(
          title: 'Compra al mayorista',
          subtitle:
              'Operación independiente de la venta a la tienda. Documentos solo visibles para Admin y este proveedor.',
          icon: Icons.inventory_2_outlined,
          child: documents(
            false,
            AdminOrderProveedorFacturaStatus(lines: lines, onDone: onDone),
            KeyedSubtree(
              key: _paymentKey,
              child: AdminOrderSupplierPaymentConditionSection(
                lines: lines,
                onDone: onDone,
              ),
            ),
          ),
        ),
      ),
      _PipelineStageData(
        index: 3,
        sectionKey: _transportKey,
        title: 'Transporte',
        help:
            'Asigne el envío o indíque retiro/coordinación. Solo Administración elige transportista.',
        tone: _transporteTone(lines),
        badge: _transporteBadge(lines),
        child: AdminOrderTransportSection(lines: lines, onDone: onDone),
      ),
      _PipelineStageData(
        index: 4,
        sectionKey: _saleKey,
        title: 'Venta al minorista',
        help:
            'Factura oficial de B2B a la tienda y liberación. El cobro se confirma en Cierre.',
        tone: _facturaTone(lines),
        badge: _facturaBadge(lines),
        child: AdminOrderFlowBlock(
          title: 'Venta al minorista',
          subtitle:
              'La tienda solo ve la factura B2B liberada y su propio comprobante de pago a B2B.',
          icon: Icons.storefront_outlined,
          child: documents(
              true,
              AdminOrderFacturaB2bSection(lines: lines, onDone: onDone),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AdminOrderMinoristaComprobanteSection(
                    lines: lines,
                    onGoToReview: widget.onGoToClosingReview ??
                        () {
                          final ctx = _incidentsKey.currentContext;
                          if (ctx == null) return;
                          Scrollable.ensureVisible(
                            ctx,
                            duration: const Duration(milliseconds: 340),
                            curve: Curves.easeOutCubic,
                            alignment: 0.08,
                          );
                        },
                  ),
                  if (paymentActions != null) ...[
                    const SizedBox(height: 10),
                    paymentActions,
                  ],
                ],
              )),
        ),
      ),
      _PipelineStageData(
        index: 5,
        sectionKey: _incidentsKey,
        title: 'Cierre: entrega, cobro e incidencias',
        help:
            'Confirmar la entrega no registra el cobro ni el pago al mayorista.',
        tone: _cierreTone(lines),
        badge: _cierreBadge(lines),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (alertButton != null) ...[
              alertButton,
              const SizedBox(height: 10),
            ],
            if (!widget.desktopClosure)
              AdminOrderMilestonesSection(lines: lines),
            const SizedBox(height: 10),
            AdminOrderMinoristaPagoSection(
              lines: lines,
              onDone: onDone,
              showCondicionForm: false,
              showConfirmacionCobro: true,
            ),
            const SizedBox(height: 10),
            AdminOrderIncidentsSection(lines: lines, onDone: onDone),
          ],
        ),
      ),
    ];

    final visibleStages = widget.visibleStageIndices == null
        ? stages
        : stages
            .where((s) => widget.visibleStageIndices!.contains(s.index))
            .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showIntro) ...[
          Text(
            'Flujo de intermediación',
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Complete las etapas en orden. Los bloqueos aparecen en cada paso.',
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          _PipelineStrip(stages: stages),
          const SizedBox(height: 14),
        ],
        for (var i = 0; i < visibleStages.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _PipelineStageCard(
              data: visibleStages[i],
              embedded: !showIntro &&
                  visibleStages.length == 1 &&
                  widget.visibleStageIndices != null),
        ],
      ],
    );
  }

  static _PipelineTone _reservaTone(List<TransactionRequestModel> lines) {
    if (lines.any((l) => l.reservaVencida)) return _PipelineTone.blocked;
    if (lines.every((l) => l.reservaAceptadaBloqueada)) {
      return _PipelineTone.ready;
    }
    if (lines.any((l) => l.reservaPropuestaRechazada)) {
      return _PipelineTone.blocked;
    }
    if (lines.any((l) => l.reservaPropuestaPendiente)) {
      return _PipelineTone.pending;
    }
    if (lines.every((l) => l.reservaVigente)) return _PipelineTone.ready;
    if (lines.any((l) => l.tieneReservaRegistrada)) {
      return _PipelineTone.pending;
    }
    return _PipelineTone.pending;
  }

  static String _reservaBadge(
    List<TransactionRequestModel> lines, {
    bool hasAcceptedAdjustment = false,
  }) {
    if (lines.any((l) => l.reservaVencida)) return 'Reserva vencida';
    if (lines.every((l) => l.reservaAceptadaBloqueada)) return 'Aceptada';
    if (lines.any((l) => l.reservaPropuestaRechazada)) return 'Rechazada';
    if (lines.any((l) => l.reservaPropuestaPendiente)) {
      return 'Propuesta enviada';
    }
    if (lines.every((l) => l.reservaVigente)) return 'Vigente';
    if (lines.any((l) => l.tieneReservaRegistrada)) return 'Parcial';
    if (hasAcceptedAdjustment) return 'Ajuste aceptado · Reserva pendiente';
    return 'Pendiente';
  }

  static _PipelineTone _compraTone(List<TransactionRequestModel> lines) {
    // Solo bloquea retiro cuando hay acuerdo histórico «Antes del retiro» sin pago.
    if (lines.any((l) => l.bloqueoAutorizacionRetiro != null)) {
      return _PipelineTone.blocked;
    }
    final supplier = orderSupplierPaymentSummary(lines);
    return switch (supplier.state) {
      OrderSupplierPaymentState.differenceReported => _PipelineTone.blocked,
      OrderSupplierPaymentState.receivedBySupplier => _PipelineTone.ready,
      _ => _PipelineTone.pending,
    };
  }

  static String _compraBadge(List<TransactionRequestModel> lines) {
    if (!lines.any((l) => l.hasProveedorFactura)) {
      return 'Falta factura';
    }
    final bloqueo = lines
        .map((l) => l.bloqueoAutorizacionRetiro)
        .whereType<String>()
        .firstOrNull;
    if (bloqueo != null) return 'Bloquea retiro';
    return orderSupplierPaymentSummary(lines).badgeLabel;
  }

  /// Misma fuente que el cuerpo de [AdminOrderTransportSection]:
  /// transportista guardado, despacho sin catálogo, retiro, o pendiente.
  static bool _transporteAsignadoPersistido(TransactionRequestModel l) {
    if (l.customerPickup) return true;
    if (l.carrierDecision == CarrierDecision.selected) {
      final name = l.carrierDisplayCompanyName?.trim();
      return name != null && name.isNotEmpty;
    }
    return l.carrierDecision == CarrierDecision.skipped;
  }

  static _PipelineTone _transporteTone(List<TransactionRequestModel> lines) {
    final active = lines.where(
      (l) =>
          l.status != TransactionRequestStatus.rechazado &&
          l.status != TransactionRequestStatus.entregado,
    );
    if (active.isEmpty) return _PipelineTone.ready;
    if (active.every(_transporteAsignadoPersistido)) {
      return _PipelineTone.ready;
    }
    return _PipelineTone.pending;
  }

  static String _transporteBadge(List<TransactionRequestModel> lines) {
    final active = lines
        .where(
          (l) =>
              l.status != TransactionRequestStatus.rechazado &&
              l.status != TransactionRequestStatus.entregado,
        )
        .toList();
    if (active.isEmpty) return 'Asignado';
    if (active.every((l) => l.customerPickup)) return 'Retiro';
    if (active.every((l) =>
        l.customerPickup || l.carrierDecision == CarrierDecision.skipped)) {
      return 'Sin catálogo';
    }
    if (active.every(_transporteAsignadoPersistido)) return 'Asignado';
    return 'Pendiente de asignación';
  }

  static _PipelineTone _facturaTone(List<TransactionRequestModel> lines) {
    final inv = orderB2bInvoiceSummary(lines);
    final pay = orderRetailerPaymentSummary(lines);
    if (!lines.any((l) => l.hasProveedorFactura) &&
        inv.state == OrderB2bInvoiceState.missingFile) {
      return _PipelineTone.pending;
    }
    if (inv.state == OrderB2bInvoiceState.ambiguousHistoric || pay.isMixed) {
      return _PipelineTone.blocked;
    }
    if (inv.isFullyReleased && pay.isFullyApproved) {
      return _PipelineTone.ready;
    }
    if (inv.isFullyReleased &&
        !pay.isMixed &&
        pay.inReviewCount == 0 &&
        pay.rejectedCount == 0) {
      return _PipelineTone.ready;
    }
    return _PipelineTone.pending;
  }

  static String _facturaBadge(List<TransactionRequestModel> lines) {
    final inv = orderB2bInvoiceSummary(lines);
    final pay = orderRetailerPaymentSummary(lines);
    if (inv.isFullyReleased) {
      if (pay.isFullyApproved) return 'Liberada · cobro confirmado';
      if (pay.isMixed) return 'Liberada · ${pay.compactLabel.toLowerCase()}';
      if (pay.inReviewCount > 0) {
        return 'Liberada · comprobante en revisión';
      }
      if (pay.rejectedCount > 0) return 'Liberada · comprobante rechazado';
      if (pay.isPagoPendiente) return 'Liberada · pago pendiente';
      return 'Liberada';
    }
    return inv.badgeLabel;
  }

  static _PipelineTone _cierreTone(List<TransactionRequestModel> lines) {
    final logistic = orderLogisticSummary(lines);
    if (logistic.hasStageDiscrepancy) return _PipelineTone.blocked;
    if (logistic.isFullyCancelled) return _PipelineTone.ready;
    if (lines.any((l) =>
        l.tieneIncidenciaAdminAbierta || l.proveedorPagoDiferenciaReportada)) {
      return _PipelineTone.blocked;
    }
    if (logistic.isFullyDelivered) {
      final pay = orderRetailerPaymentSummary(lines);
      final sup = orderSupplierPaymentSummary(lines);
      if (pay.isFullyApproved && sup.isFullyConfirmed && sup.isFullyReceived) {
        return _PipelineTone.ready;
      }
      return _PipelineTone.pending;
    }
    return _PipelineTone.pending;
  }

  static String _cierreBadge(List<TransactionRequestModel> lines) {
    final logistic = orderLogisticSummary(lines);
    if (logistic.hasStageDiscrepancy) return 'Seguimiento por revisar';
    if (logistic.isFullyCancelled) return 'Anulado';
    if (lines.any((l) => l.tieneIncidenciaAdminAbierta)) {
      return 'Incidencia abierta';
    }
    if (lines.any((l) => l.proveedorPagoDiferenciaReportada)) {
      return 'Pago por revisar';
    }
    if (logistic.isPartialDelivery) {
      return 'Entrega parcial · ${logistic.providerDeliveredCount}/${logistic.providerTotalCount}';
    }
    if (logistic.isFullyDelivered) {
      final pay = orderRetailerPaymentSummary(lines);
      final sup = orderSupplierPaymentSummary(lines);
      if (pay.isFullyApproved && sup.isFullyConfirmed) {
        return sup.isFullyReceived
            ? 'Cerrado'
            : 'Pago en revisión del mayorista';
      }
      if (!pay.isFullyApproved) {
        return 'Entregado · ${pay.compactLabel.toLowerCase()}';
      }
      return 'Entregado · pago prov. pendiente';
    }
    return 'En curso';
  }
}

class _PipelineStageData {
  const _PipelineStageData({
    required this.index,
    required this.title,
    required this.help,
    required this.tone,
    required this.badge,
    required this.child,
    this.sectionKey,
  });

  final int index;
  final String title;
  final String help;
  final _PipelineTone tone;
  final String badge;
  final Widget child;
  final GlobalKey? sectionKey;
}

class _PipelineStrip extends StatelessWidget {
  const _PipelineStrip({required this.stages});

  final List<_PipelineStageData> stages;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Wrap(
      spacing: 4,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < stages.length; i++)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StripChip(stage: stages[i]),
              if (i < stages.length - 1)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: theme.textMuted,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _StripChip extends StatelessWidget {
  const _StripChip({required this.stage});

  final _PipelineStageData stage;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final (bg, fg) = _toneColors(theme, stage.tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${stage.index}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: fg,
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              stage.title.split(' · ').first.split(':').first,
              softWrap: false,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: theme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PipelineStageCard extends StatelessWidget {
  const _PipelineStageCard({required this.data, required this.embedded});
  final bool embedded;

  final _PipelineStageData data;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final (badgeBg, badgeFg) = _toneColors(theme, data.tone);
    if (embedded &&
        OrderDesktopFrame.of(context) != null &&
        data.child is AdminOrderFlowBlock &&
        (data.index == 2 || data.index == 4)) {
      return KeyedSubtree(
          key: data.sectionKey,
          child: (data.child as AdminOrderFlowBlock).child);
    }
    if (embedded && data.index == 1)
      return KeyedSubtree(key: data.sectionKey, child: data.child);
    if (embedded) {
      final content = data.child;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DecoratedBox(
                  decoration: BoxDecoration(
                      color: badgeBg, borderRadius: BorderRadius.circular(8)),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      child: Text(data.badge,
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: badgeFg)))),
              if (data.tone == _PipelineTone.blocked)
                Text('Revisa los requisitos antes de avanzar.',
                    style: TextStyle(color: theme.warningFg)),
            ]),
        const SizedBox(height: 10),
        Text(data.help,
            style: TextStyle(
                color: theme.textSecondary, height: 1.4, fontSize: 13)),
        Divider(height: 28, color: theme.borderSubtle),
        KeyedSubtree(
            key: data.sectionKey,
            child: content is AdminOrderFlowBlock ? content.child : content),
      ]);
    }
    final borderColor = switch (data.tone) {
      _PipelineTone.blocked => theme.warningFg.withOpacity(0.45),
      _PipelineTone.pending => theme.brand.withOpacity(0.28),
      _PipelineTone.ready => theme.borderSubtle,
    };

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: theme.brand,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${data.index}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: theme.surfaceCard,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.title,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: theme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        data.help,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      data.badge,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: badgeFg,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (data.tone == _PipelineTone.blocked) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  MaterialLucideIcon(
                    Icons.lock_outline,
                    size: 14,
                    color: theme.warningFg,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Paso con bloqueo: revise la regla antes de avanzar.',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: theme.warningFg,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            KeyedSubtree(key: data.sectionKey, child: data.child),
          ],
        ),
      ),
    );
  }
}

(Color, Color) _toneColors(B2BThemeExtension theme, _PipelineTone tone) {
  return switch (tone) {
    _PipelineTone.ready => (theme.successBg, theme.successFg),
    _PipelineTone.pending => (theme.brandContainer, theme.brand),
    _PipelineTone.blocked => (theme.warningBg, theme.warningFg),
  };
}
