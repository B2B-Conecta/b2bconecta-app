import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

import '../shared/courier_timeline_widget.dart';
import '../shared/order_delivery_stepper.dart';
import '../shared/order_list_entry.dart';
import '../shared/transaction_request_model.dart';
import '../shared/transaction_request_status.dart';
import 'admin_order_provider_selector.dart';

class AdminOrderTracking extends StatelessWidget {
  const AdminOrderTracking(
      {super.key, required this.lines, required this.mobile});

  final List<TransactionRequestModel> lines;
  final bool mobile;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final theme = B2BThemeExtension.of(context);
    final mixed = lines.map(adminProviderShippingLabel).toSet().length > 1 ||
        lines.any((line) => line.customerPickup != lines.first.customerPickup);
    final histories = <Object, List<TransactionRequestModel>>{};
    for (final line in lines) {
      (histories[_historyKey(line)] ??= []).add(line);
    }

    final history = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, group) in histories.values.indexed) ...[
          if (index > 0) Divider(height: 22, color: theme.borderSubtle),
          if (histories.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.map(_lineLabel).join(' · '),
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.textPrimary)),
                  if (mixed)
                    Text(adminProviderShippingLabel(group.first),
                        style: TextStyle(
                            fontSize: 12, color: theme.textSecondary)),
                ],
              ),
            ),
          CourierTimelineWidget(
            request: group.first,
            viewerRole: AppHomeRole.administrador,
            compact: true,
            embedded: true,
            showHeading: false,
            showProgressBar: false,
            historyOnly: true,
          ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!mixed && orderShippingPhase(lines.first.status) >= 0) ...[
          OrderDeliveryStepper(
            lines: [lines.first],
            horizontalCompact: mobile,
          ),
          const SizedBox(height: 8),
        ],
        if (mobile && !mixed && orderShippingPhase(lines.first.status) >= 0)
          ExpansionTile(
            key: PageStorageKey('admin-tracking-history-${lines.first.id}'),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            title: const Text('Historial del envío',
                style: TextStyle(fontSize: 13)),
            children: [history],
          )
        else
          history,
      ],
    );
  }
}

String _lineLabel(TransactionRequestModel line) {
  final name = line.productName?.trim();
  final sku = line.productSku?.trim();
  final ref = line.id.length > 8 ? line.id.substring(0, 8) : line.id;
  final label = name == null || name.isEmpty ? 'Partida #$ref' : name;
  return sku == null || sku.isEmpty ? label : '$label ($sku)';
}

// Only combine histories whose visible milestones and dispatch details agree.
Object _historyKey(TransactionRequestModel line) {
  if (line.status == TransactionRequestStatus.rechazado) {
    return (
      line.status,
      line.atRechazado ?? line.updatedAt,
      line.canceladoPorAliado,
      line.canceladoPorImportador,
      line.anuladoPorMotolink,
      line.aliadoCancelacionMotivo,
      line.importadorCancelacionMotivo,
      line.motolinkAnulacionMotivo,
    );
  }
  return (
    line.status,
    line.customerPickup,
    line.createdAt,
    line.atEnPreparacion,
    line.atPedidoListo,
    line.atEnTransito,
    line.atEntregado,
    line.resumenProveedoresLineaTimeline,
    line.transitEtaResumenEs,
    line.adminRutaMapsUrl,
  );
}
