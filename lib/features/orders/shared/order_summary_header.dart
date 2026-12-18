import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'order_card_direct_summary.dart';
import 'order_financial_summary.dart';
import 'order_flow_copy/order_vocab.dart';
import 'importer_order_date.dart';
import 'order_list_entry.dart';
import 'order_logistic_summary.dart';
import 'transaction_request_model.dart';
import 'transaction_request_status.dart';
import 'order_detail_overview.dart';

/// Presentation only: all business actions remain owned by the order panels.
class OrderSummaryHeader extends StatelessWidget {
  const OrderSummaryHeader(
      {super.key,
      required this.lines,
      required this.viewerRole,
      required this.expanded,
      required this.onToggle,
      required this.statusLabel,
      required this.chatAction,
      this.onCancel,
      this.cancelLabel = 'Cancelar pedido',
      this.showToggle = true,
      this.detailSummary = false,
      this.compactDetail = false,
      this.showRoutineGuidance = true,
      this.actionsInHeader = false,
      this.cancelBusy = false});

  final List<TransactionRequestModel> lines;
  final AppHomeRole viewerRole;
  final bool expanded;
  final VoidCallback onToggle;
  final String statusLabel;
  final Widget? chatAction;
  final VoidCallback? onCancel;
  final String cancelLabel;
  final bool cancelBusy;
  final bool showToggle;
  final bool detailSummary;
  final bool compactDetail;
  final bool showRoutineGuidance;
  final bool actionsInHeader;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final entry = OrderListEntry(lines, viewerRole: viewerRole);
    final logistic = orderLogisticSummary(lines);
    final closed = logistic.isFullyDelivered || logistic.isFullyCancelled;
    final warning = entry.needsAttention;
    final label = entry.status;
    final Color statusColor = entry.statusColor(context);
    final date = ImporterOrderDate.fechaGrupoParaFiltro(lines);
    final quantities = lines.fold<int>(0, (sum, l) => sum + l.cantidad);
    final parties =
        orderCardRelatedParties(lines: lines, viewerRole: viewerRole);
    final partyLabel = parties.isEmpty
        ? 'Pedido'
        : parties.length == 1
            ? parties.first.displayName
            : '${parties.first.displayName} y ${parties.length - 1} más';
    final products = orderCardProductPeeks(lines: lines);
    final title =
        products.isEmpty ? 'Productos del pedido' : products.first.name;
    final pendingQty = lines.any((l) => l.qtyAdjustmentPendienteAliado);
    final step = _nextStep(lines, viewerRole);
    final buttonLabel = expanded
        ? 'Ocultar detalle'
        : pendingQty && viewerRole == AppHomeRole.aliado
            ? 'Revisar cantidad'
            : 'Ver pedido';
    final amount = orderAmountSummary(lines);
    final cancelAction = GlassPopupMenuButton<String>(
      tooltip: 'Más opciones del pedido',
      enabled: !cancelBusy,
      onSelected: (_) => onCancel!(),
      itemBuilder: (_) =>
          [PopupMenuItem(value: 'cancel', child: Text(cancelLabel))],
      icon: cancelBusy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2))
          : const MaterialLucideIcon(Icons.more_horiz),
    );
    if (detailSummary) {
      final deliveredButUnpaid = viewerRole == AppHomeRole.importador
          ? (logistic.isFullyDelivered &&
              !orderGroupFullyDeliveredAndSupplierPaid(lines))
          : (logistic.isFullyDelivered &&
              !orderGroupFullyDeliveredAndPaid(lines));
      return OrderDetailOverview(
          lines: lines,
          compactRetailer: compactDetail,
          actionsInHeader: actionsInHeader,
          viewerRole: viewerRole,
          nextStep: showRoutineGuidance || warning || deliveredButUnpaid
              ? step
              : '',
          chatAction: chatAction,
          cancelAction: onCancel == null ? null : cancelAction);
    }
    final productSummary = InkWell(
      onTap: showToggle ? onToggle : null,
      borderRadius: BorderRadius.circular(4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            detailSummary
                ? '${products.length} ${products.length == 1 ? 'repuesto' : 'repuestos'} · $quantities ${quantities == 1 ? 'unidad' : 'unidades'}'
                : title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 16,
                height: 1.25,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary)),
        if (!detailSummary) ...[
          const SizedBox(height: 5),
          Text(
              '$quantities ${quantities == 1 ? 'unidad' : 'unidades'}${products.length > 1 ? ' · ${products.length} productos' : ''}',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ],
        const SizedBox(height: 4),
        Text(partyLabel,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 13, height: 1.25, color: AppColors.textSecondary)),
      ]),
    );
    Widget amountSummary(CrossAxisAlignment alignment) => Column(
          crossAxisAlignment: alignment,
          children: [
            Text(amount,
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary)),
            if (orderAmountCurrency(lines) == 'REF' &&
                lines.every((l) => l.precioTotalBsUi != null)) ...[
              const SizedBox(height: 3),
              Text(
                  formatBsLabel(lines.fold<double>(
                      0, (sum, l) => sum + l.precioTotalBsUi!)),
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ],
          ],
        );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(
              child: Text(
                  date == null
                      ? 'Fecha no disponible'
                      : ImporterOrderDate.formatFechaPedido(date),
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textSecondary))),
          Expanded(
              child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                        color: statusColor.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(6)),
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: statusColor)),
                  ))),
        ]),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, constraints) {
          final amountWidth = (TextPainter(
            text: TextSpan(
                text: amount,
                style: DefaultTextStyle.of(context)
                    .style
                    .copyWith(fontSize: 18, fontWeight: FontWeight.w700)),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout())
              .width;
          if (constraints.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(18) > 23 ||
              amountWidth > (constraints.maxWidth - 12) * 0.4) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  productSummary,
                  const SizedBox(height: 10),
                  amountSummary(CrossAxisAlignment.start),
                ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: productSummary),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: amountSummary(CrossAxisAlignment.end)),
          ]);
        }),
        if (!detailSummary && step.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MaterialLucideIcon(
                warning
                    ? Icons.info_outline
                    : closed
                        ? Icons.check_circle_outline
                        : Icons.schedule_outlined,
                size: 16,
                color: warning ? scheme.error : AppColors.textSecondary),
            const SizedBox(width: 6),
            Expanded(
                child: Text(step,
                    style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        color:
                            warning ? scheme.error : AppColors.textSecondary))),
          ]),
        ],
        const SizedBox(height: 12),
        if (detailSummary)
          Row(children: [
            Expanded(
                child: Text(step,
                    style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        color:
                            warning ? scheme.error : AppColors.textSecondary))),
            if (chatAction != null) ...[
              const SizedBox(width: 8),
              chatAction!,
            ],
            if (onCancel != null) cancelAction,
          ])
        else
          Row(children: [
            if (showToggle)
              Expanded(
                  child: OutlinedButton(
                onPressed: onToggle,
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: scheme.primary,
                    side: BorderSide(color: AppColors.borderSubtle)),
                child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MaterialLucideIcon(expanded ? Icons.expand_less : Icons.arrow_forward,
                          size: 18),
                      const SizedBox(width: 8),
                      Flexible(
                          child:
                              Text(buttonLabel, textAlign: TextAlign.center)),
                    ]),
              )),
            if (!showToggle)
              Expanded(
                  child: Text(
                      lines.map((line) => line.ownerId).toSet().length > 1
                          ? 'Mensajes del pedido'
                          : OrderVocab.aliadoConsultarB2b,
                      style: TextStyle(
                          fontSize: 13, color: AppColors.textSecondary))),
            if (chatAction != null) ...[
              const SizedBox(width: 8),
              chatAction!,
            ],
            if (onCancel != null) cancelAction,
          ]),
      ]),
    );
  }
}

String _nextStep(List<TransactionRequestModel> lines, AppHomeRole viewer) {
  final r = providerGroupReferenceLine(lines);
  final logistic = orderLogisticSummary(lines);
  if (lines.any((l) => l.qtyAdjustmentEnRevisionB2b) &&
      viewer != AppHomeRole.aliado) {
    return viewer == AppHomeRole.administrador
        ? 'Revisa la solicitud de ajuste de cantidad y decide si enviarla al aliado.'
        : 'En revisión por B2B.';
  }
  if (lines.any((l) => l.qtyAdjustmentCorreccionProveedor) &&
      viewer != AppHomeRole.aliado) {
    return viewer == AppHomeRole.administrador
        ? 'Esperando corrección del ajuste por parte del proveedor.'
        : 'B2B Conecta solicitó corregir el ajuste de cantidad.';
  }
  if (lines.any((l) => l.qtyAdjustmentRechazadoAliado) &&
      viewer == AppHomeRole.administrador) {
    return 'El aliado rechazó el ajuste. Decide si pedir corrección o continuar con las cantidades originales.';
  }
  if (lines.any((l) => l.qtyAdjustmentPendienteAliado)) {
    return viewer == AppHomeRole.aliado
        ? 'Confirma la cantidad propuesta por ${OrderVocab.b2b}.'
        : 'Esperando la respuesta de la tienda sobre la cantidad.';
  }
  if (viewer != AppHomeRole.importador && lines.any((l) => l.esPedidoMoroso)) {
    final pay = orderRetailerPaymentSummary(lines);
    if (pay.inReviewCount > 0) {
      return viewer == AppHomeRole.aliado
          ? 'Tu comprobante está en revisión.'
          : 'Hay un comprobante pendiente de revisión.';
    }
    if (pay.rejectedCount > 0) {
      return viewer == AppHomeRole.aliado
          ? 'Tu comprobante fue rechazado. Puedes reenviarlo.'
          : 'Hay un comprobante rechazado por reenviar.';
    }
    return viewer == AppHomeRole.aliado
        ? 'Revisa el pago pendiente de este pedido.'
        : 'Hay un pago pendiente de confirmar.';
  }
  if (logistic.hasStageDiscrepancy) {
    return viewer == AppHomeRole.administrador
        ? 'Seguimiento por revisar: hay partidas de un mismo proveedor en etapas distintas.'
        : 'B2B Conecta está conciliando el avance de este envío.';
  }
  if (logistic.isPartialDelivery) {
    return viewer == AppHomeRole.aliado
        ? 'Entrega parcial (${logistic.providerDeliveredCount} de ${logistic.providerTotalCount} proveedores). Confirma cada entrega al recibirla.'
        : 'Entrega parcial (${logistic.providerDeliveredCount} de ${logistic.providerTotalCount} proveedores). Consulta cada bloque.';
  }
  if (logistic.isFullyCancelled) {
    return 'Puedes consultar el historial de este pedido.';
  }
  if (logistic.isFullyDelivered) {
    if (viewer == AppHomeRole.importador) {
      return orderGroupFullyDeliveredAndSupplierPaid(lines)
          ? 'Pedido entregado y pago de B2B registrado.'
          : 'Pedido entregado. Revisa la factura y el pago de B2B.';
    }
    return orderGroupFullyDeliveredAndPaid(lines)
        ? 'Compra completada. Tus documentos siguen disponibles.'
        : 'Pedido entregado. Revisa el estado del cobro.';
  }
  if (lines.any((l) => l.status != r.status)) {
    return 'Consulta el avance de los productos del pedido.';
  }
  if (r.status == TransactionRequestStatus.enTransito ||
      r.status == TransactionRequestStatus.enviado) {
    return viewer == AppHomeRole.aliado
        ? 'Confirma la recepción cuando llegue tu pedido.'
        : 'Consulta el seguimiento y la confirmación de entrega.';
  }
  if (viewer == AppHomeRole.aliado) {
    if (r.status == TransactionRequestStatus.pendiente) {
      return OrderVocab.aliadoEsperandoConfirmacionB2b;
    }
    if (r.status == TransactionRequestStatus.pedidoListo) {
      return 'Revisa cómo recibirás tu pedido.';
    }
    return lines.any((l) => l.hasFacturaB2bParaMinorista)
        ? 'Revisa la factura y el estado del pago.'
        : 'Esperando la factura de ${OrderVocab.b2b}.';
  }
  return viewer == AppHomeRole.importador
      ? 'Revisa los productos y el siguiente paso del envío.'
      : 'Revisa las gestiones pendientes de este pedido.';
}
