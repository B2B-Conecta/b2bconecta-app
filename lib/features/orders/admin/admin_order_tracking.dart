import '../shared/order_detail_layout.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

import '../shared/courier_timeline_widget.dart';
import '../shared/order_delivery_stepper.dart';
import '../shared/order_list_entry.dart';
import '../shared/order_logistic_summary.dart';
import '../shared/transaction_request_model.dart';
import 'admin_order_provider_selector.dart';
import 'admin_order_status_advance_bar.dart';

/// Seguimiento Admin: exactamente un bloque por pedido × proveedor,
/// con un único aviso «Seguimiento por revisar» cuando existe discrepancia.
class AdminOrderTracking extends StatefulWidget {
  const AdminOrderTracking({
    super.key,
    required this.lines,
    required this.mobile,
    this.onRefresh,
    this.onMarcarEnTransito,
    this.externalProgress = false,
  });

  final List<TransactionRequestModel> lines;
  final bool mobile;
  final bool externalProgress;
  final VoidCallback? onRefresh;
  final VoidCallback? onMarcarEnTransito;

  @override
  State<AdminOrderTracking> createState() => _AdminOrderTrackingState();
}

class _AdminOrderTrackingState extends State<AdminOrderTracking> {
  ExpansionTileController _historyTileCtrl = ExpansionTileController();
  String? _historyGroup;
  bool _historyExpanded = false;

  void _toggleHistory() {
    if (_historyExpanded) {
      _historyTileCtrl.collapse();
    } else {
      _historyTileCtrl.expand();
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lines;
    final mobile = widget.mobile;
    if (lines.isEmpty) return const SizedBox.shrink();
    final theme = B2BThemeExtension.of(context);
    final byProvider = orderLinesByProvider(lines);
    final multiProvider = byProvider.length > 1;
    final mixedShipping = multiProvider ||
        lines.any((line) => line.customerPickup != lines.first.customerPickup);

    final ref = providerGroupReferenceLine(lines);
    final historyGroup = orderProviderGroupKey(ref);
    if (_historyGroup != historyGroup) {
      _historyGroup = historyGroup;
      _historyTileCtrl = ExpansionTileController();
      _historyExpanded = false;
    }
    final refPhase = orderShippingPhase(ref.status);
    final singleSummary = !multiProvider ? orderLogisticSummary(lines) : null;
    final showTopDiscrepancy =
        singleSummary != null && singleSummary.hasStageDiscrepancy;
    final collapsibleHistory =
        (mobile || widget.externalProgress) && !mixedShipping && refPhase >= 0;

    final history = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, group) in byProvider.values.indexed) ...[
          if (index > 0) Divider(height: 22, color: theme.borderSubtle),
          _ProviderTrackingBlock(
            group: group,
            showProviderName: multiProvider,
            mixedShipping: mixedShipping,
            suppressDiscrepancyNotice: showTopDiscrepancy,
          ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.onRefresh != null) ...[
          AdminOrderStatusAdvanceBar(
            lines: lines,
            onRefresh: widget.onRefresh!,
            onMarcarEnTransito: widget.onMarcarEnTransito,
          ),
          const SizedBox(height: 12),
        ],
        if (showTopDiscrepancy) ...[
          _DiscrepancyNotice(
            summary: singleSummary,
            detailExpanded: collapsibleHistory ? _historyExpanded : null,
            onToggleDetail: collapsibleHistory ? _toggleHistory : null,
          ),
          const SizedBox(height: 10),
        ],
        if (!widget.externalProgress && !mixedShipping && refPhase >= 0) ...[
          OrderDeliveryStepper(
            lines: lines,
            horizontalCompact: mobile,
            viewerRole: AppHomeRole.administrador,
            showMixedBanner: !showTopDiscrepancy,
          ),
          const SizedBox(height: 8),
        ],
        if (collapsibleHistory)
          OrderHistorySurface(
              child: ExpansionTile(
            controller: _historyTileCtrl,
            key: PageStorageKey(
                'admin-tracking-history-${orderProviderGroupKey(ref)}'),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            onExpansionChanged: (expanded) =>
                setState(() => _historyExpanded = expanded),
            title: const Text('Historial del envío',
                style: TextStyle(fontSize: 13)),
            children: [history],
          ))
        else
          history,
      ],
    );
  }
}

class _DiscrepancyNotice extends StatelessWidget {
  const _DiscrepancyNotice({
    required this.summary,
    this.detailExpanded,
    this.onToggleDetail,
  });

  final OrderLogisticSummary summary;
  final bool? detailExpanded;
  final VoidCallback? onToggleDetail;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final countHint = summary.deliveredCount > 0
        ? ' (${summary.deliveredCount}/${summary.totalCount} entregadas)'
        : '';
    final reason = onToggleDetail != null
        ? 'Hay partidas de este proveedor en etapas distintas$countHint.'
        : 'Hay partidas de este proveedor en etapas distintas$countHint. Revisa el historial del envío y la sección Productos.';

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: theme.warningBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.warningFg.withOpacity(0.32)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: MaterialLucideIcon(
              Icons.warning_amber_rounded,
              size: 16,
              color: theme.warningFg,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Seguimiento por revisar',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    fontWeight: FontWeight.w800,
                    color: theme.warningFg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  reason,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: theme.textPrimary,
                  ),
                ),
                if (onToggleDetail != null) ...[
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: onToggleDetail,
                    style: TextButton.styleFrom(
                      foregroundColor: theme.brand,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(
                      detailExpanded == true
                          ? 'Ocultar historial del envío'
                          : 'Ver historial del envío',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProviderTrackingBlock extends StatelessWidget {
  const _ProviderTrackingBlock({
    required this.group,
    required this.showProviderName,
    required this.mixedShipping,
    this.suppressDiscrepancyNotice = false,
  });

  final List<TransactionRequestModel> group;
  final bool showProviderName;
  final bool mixedShipping;
  final bool suppressDiscrepancyNotice;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final summary = orderLogisticSummary(group);
    final ref = providerGroupReferenceLine(group);
    final providerName = group
        .map((line) => line.ownerBusinessName?.trim())
        .whereType<String>()
        .firstWhere((name) => name.isNotEmpty, orElse: () => '');

    final showHeader = (showProviderName && providerName.isNotEmpty) ||
        !summary.hasStageDiscrepancy ||
        (mixedShipping && !showProviderName);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showProviderName && providerName.isNotEmpty)
                  Text(
                    providerName,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                    ),
                  ),
                if (!summary.hasStageDiscrepancy) ...[
                  if (showProviderName && providerName.isNotEmpty)
                    const SizedBox(height: 4),
                  Text(
                    summary.labelForRole(AppHomeRole.administrador),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _statusColor(theme, summary),
                    ),
                  ),
                ],
                if (mixedShipping && !showProviderName)
                  Text(
                    adminProviderShippingLabel(ref),
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        if (summary.hasStageDiscrepancy && !suppressDiscrepancyNotice) ...[
          _DiscrepancyNotice(summary: summary),
          const SizedBox(height: 10),
        ],
        if (mixedShipping && orderShippingPhase(ref.status) >= 0) ...[
          OrderDeliveryStepper(
            lines: group,
            horizontalCompact: true,
            viewerRole: AppHomeRole.administrador,
            showMixedBanner: !summary.hasStageDiscrepancy,
          ),
          const SizedBox(height: 8),
        ],
        CourierTimelineWidget(
          request: ref,
          groupLines: group,
          viewerRole: AppHomeRole.administrador,
          compact: true,
          embedded: true,
          showHeading: false,
          showProgressBar: false,
          historyOnly: true,
        ),
      ],
    );
  }

  Color _statusColor(B2BThemeExtension theme, OrderLogisticSummary summary) {
    if (summary.isFullyDelivered) return theme.successFg;
    if (summary.isPartialDelivery || summary.hasStageDiscrepancy) {
      return theme.warningFg;
    }
    if (summary.isFullyCancelled) {
      return theme.textMuted;
    }
    return theme.textSecondary;
  }
}
