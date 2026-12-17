import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_milestone.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Tres hitos independientes: entrega · cobro minorista · pago proveedor.
class AdminOrderMilestonesSection extends StatelessWidget {
  const AdminOrderMilestonesSection({
    super.key,
    required this.lines,
  });

  final List<TransactionRequestModel> lines;

  static DateTime? _latest(Iterable<DateTime?> values) {
    DateTime? best;
    for (final v in values) {
      if (v == null) continue;
      if (best == null || v.isAfter(best)) best = v;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    if (lines.isEmpty) return const SizedBox.shrink();

    final logistic = orderLogisticSummary(lines);
    final retailerPay = orderRetailerPaymentSummary(lines);
    final supplierPay = orderSupplierPaymentSummary(lines);
    final anyEntregaFallida =
        lines.any((l) => l.tieneEntregaFallidaRegistrada && !l.hitoEntregaFisicaConfirmada);
    final anyEntregaSinCobro =
        lines.any((l) => l.entregaFisicaSinCobro || l.incidenciaSinCobroAbierta);

    final entregaDone = logistic.isFullyDelivered;
    final entregaDetail = entregaDone
        ? 'Confirmada'
        : logistic.hasStageDiscrepancy
            ? 'Seguimiento por revisar (${logistic.deliveredCount}/${logistic.totalCount} entregadas)'
            : logistic.isPartialDelivery
                ? 'Entrega parcial (${logistic.providerDeliveredCount}/${logistic.providerTotalCount} proveedores)'
                : logistic.isFullyCancelled
                    ? 'Pedido anulado'
                    : anyEntregaFallida
                        ? 'Fallida (reintento pendiente)'
                        : 'Pendiente';
    final entregaWhen =
        entregaDone ? _latest(lines.map((l) => l.atEntregado)) : null;

    final cobroDone = retailerPay.isFullyApproved;
    final cobroWarn =
        retailerPay.isMixed || retailerPay.rejectedCount > 0 || anyEntregaSinCobro;

    final pagoProvDone = supplierPay.isFullyConfirmed;
    final pagoProvWarn =
        supplierPay.state == OrderSupplierPaymentState.differenceReported ||
            supplierPay.state == OrderSupplierPaymentState.partialConfirmed;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Hitos del pedido (independientes)',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Confirmar la entrega física no marca cobro ni pago al proveedor.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          _MilestoneRow(
            theme: theme,
            code: OrderMilestone.entregaFisica,
            done: entregaDone,
            detail: entregaDetail,
            when: entregaWhen,
            warn: logistic.hasStageDiscrepancy || anyEntregaFallida,
          ),
          const SizedBox(height: 8),
          _MilestoneRow(
            theme: theme,
            code: OrderMilestone.cobroMinorista,
            done: cobroDone,
            detail: retailerPay.detailLabel,
            when: cobroDone ? retailerPay.latestApprovedAt : null,
            warn: cobroWarn,
          ),
          const SizedBox(height: 8),
          _MilestoneRow(
            theme: theme,
            code: OrderMilestone.pagoProveedor,
            done: pagoProvDone,
            detail: supplierPay.milestoneDetail,
            when: pagoProvDone ? supplierPay.latestConfirmedAt : null,
            warn: pagoProvWarn,
          ),
        ],
      ),
    );
  }
}

class _MilestoneRow extends StatelessWidget {
  const _MilestoneRow({
    required this.theme,
    required this.code,
    required this.done,
    required this.detail,
    this.when,
    this.warn = false,
  });

  final B2BThemeExtension theme;
  final String code;
  final bool done;
  final String detail;
  final DateTime? when;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final color = done
        ? theme.successFg
        : warn
            ? theme.brand
            : theme.textSecondary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MaterialLucideIcon(
          done
              ? Icons.check_circle
              : warn
                  ? Icons.error_outline
                  : Icons.radio_button_unchecked,
          size: 18,
          color: color,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                OrderMilestone.labelEs(code),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: theme.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  detail,
                  if (when != null) formatEsShortDateTime12h(when),
                ].join(' · '),
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.3,
                  color: color,
                  fontWeight: warn || done ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
