import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/features/orders/shared/courier_timeline_widget.dart';
import 'package:motolink_pro_app/features/orders/shared/order_delivery_stepper.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_status_flow_copy.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

/// Seguimiento Mayorista: un historial consolidado por su grupo proveedor.
class ImporterOrderTrackingSummary extends StatelessWidget {
  const ImporterOrderTrackingSummary({
    super.key,
    required this.lines,
    this.uid,
  });

  final List<TransactionRequestModel> lines;
  final String? uid;

  DateTime? _lastChangeAt(TransactionRequestModel r) {
    final candidates = <DateTime?>[
      r.atEntregado,
      r.atEnTransito,
      r.atPedidoListo,
      r.atEnPreparacion,
      r.atAprobadoAdmin,
      r.updatedAt,
      r.createdAt,
    ];
    DateTime? latest;
    for (final d in candidates) {
      if (d == null) continue;
      if (latest == null || d.isAfter(latest)) latest = d;
    }
    return latest;
  }

  String? _nextAction(String status) {
    return switch (status) {
      TransactionRequestStatus.pendiente ||
      TransactionRequestStatus.aprobadoAdmin =>
        'Espere a que B2B Conecta inicie la preparación.',
      TransactionRequestStatus.enPreparacion =>
        'Prepare la mercancía; B2B marcará «listo para recolección».',
      TransactionRequestStatus.pedidoListo =>
        'Espere el retiro o despacho que gestiona B2B Conecta.',
      TransactionRequestStatus.enTransito ||
      TransactionRequestStatus.enviado =>
        'La tienda confirmará la recepción. Sin acción logística de su parte.',
      TransactionRequestStatus.entregado =>
        'Pedido recibido. Revise posventa si la tienda reporta algo.',
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    if (lines.isEmpty) return const SizedBox.shrink();

    final summary = orderLogisticSummary(lines);
    final ref = providerGroupReferenceLine(lines);
    final stage =
        summary.labelForRole(AppHomeRole.importador);
    final lastAt = _lastChangeAt(ref);
    final next =
        summary.hasStageDiscrepancy ? null : _nextAction(ref.status);
    final phase = orderShippingPhase(ref.status);
    final discrepancy = summary.hasStageDiscrepancy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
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
                'Etapa actual: $stage',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: theme.textPrimary,
                ),
              ),
              if (lastAt != null && !discrepancy) ...[
                const SizedBox(height: 4),
                Text(
                  'Último cambio · ${formatEsShortDateTime(lastAt)}',
                  style: TextStyle(fontSize: 11.5, color: theme.textMuted),
                ),
              ],
              if (next != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Siguiente: $next',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: theme.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                OrderStatusFlowCopy.importerStatusReadOnlyBanner,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: theme.textMuted,
                ),
              ),
            ],
          ),
        ),
        if (discrepancy) ...[
          const SizedBox(height: 8),
          Text(
            'Seguimiento en curso · B2B Conecta está conciliando este envío.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: theme.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (phase >= 0) ...[
          const SizedBox(height: 10),
          OrderDeliveryStepper(
            lines: lines,
            horizontalCompact: true,
            viewerRole: AppHomeRole.importador,
          ),
        ],
        const SizedBox(height: 4),
        Theme(
          data: Theme.of(context).copyWith(
            dividerColor: theme.borderSubtle.withOpacity(0),
          ),
          child: ExpansionTile(
            key: PageStorageKey('importer-tracking-history-${ref.id}'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 4),
            initiallyExpanded: false,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text(
              'Historial del envío',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: theme.textPrimary,
              ),
            ),
            children: [
              CourierTimelineWidget(
                request: ref,
                groupLines: lines,
                compact: true,
                viewerRole: AppHomeRole.importador,
                showHeading: false,
                historyOnly: true,
                showProgressBar: false,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
