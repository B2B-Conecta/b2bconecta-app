import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/admin_card_grid.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/payments/document_type_preference.dart';
import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';

/// Resumen gerencial estático (solo lectura) de Encomiendas.
class ExecutiveSummaryStaticCards extends StatelessWidget {
  const ExecutiveSummaryStaticCards({
    super.key,
    required this.orders,
    this.mobile = false,
  });

  final List<TransactionRequestModel> orders;
  final bool mobile;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    if (orders.isEmpty) {
      return Text(
        'Sin resultados con los filtros actuales.',
        style: TextStyle(color: theme.textSecondary, fontSize: 13),
      );
    }

    final totalRef = orders.fold<double>(0, (s, r) => s + r.precioTotal);
    double? totalBs;
    var hasBs = false;
    var bsSum = 0.0;
    double? bcvRate;
    for (final r in orders) {
      final bs = r.precioTotalBsUi;
      if (bs != null) {
        hasBs = true;
        bsSum += bs;
      }
      bcvRate ??= r.tasaBcvAplicada ?? r.tasaBcvSnapshot;
    }
    if (hasBs) totalBs = bsSum;

    final conFactura = orders.where((r) => r.hasProveedorFactura).length;
    final pagosOk = orders
        .where(
          (r) => r.pagoEstadoRevision?.trim() == PagoRevisionEstado.aprobado,
        )
        .length;
    final entregados = orders
        .where((r) => r.status == TransactionRequestStatus.entregado)
        .length;
    final prefNota = orders
        .where(
          (r) => r.documentTypePreference == DocumentTypePreference.notaEntrega,
        )
        .length;
    final prefFiscal = orders
        .where(
          (r) =>
              r.documentTypePreference == DocumentTypePreference.facturaFiscal,
        )
        .length;
    final prefPend = orders
        .where(
          (r) =>
              r.documentTypePreference == null ||
              r.documentTypePreference!.trim().isEmpty,
        )
        .length;

    String? revenueDetail;
    if (totalBs != null) {
      revenueDetail =
          mobile ? formatVesAmount(totalBs) : formatBsLabel(totalBs);
      if (mobile && bcvRate != null) {
        revenueDetail += ' · BCV ${bcvRate.toStringAsFixed(2)}';
      }
    }
    final cards = <_StaticKpi>[
      _StaticKpi(
        label: 'Pedidos',
        value: '${orders.length}',
        glyph: LucideGlyph.package,
      ),
      _StaticKpi(
        label: 'Total REF / USD',
        value: mobile ? totalRef.toStringAsFixed(2) : formatVesAmount(totalRef),
        subtitle: revenueDetail,
        rate: bcvRate,
        glyph: LucideGlyph.dollarSign,
      ),
      _StaticKpi(
        label: 'Con factura',
        value: '$conFactura',
        glyph: LucideGlyph.fileText,
      ),
      _StaticKpi(
        label: 'Pagos OK',
        value: '$pagosOk',
        glyph: LucideGlyph.circleCheck,
      ),
      _StaticKpi(
        label: 'Entregados',
        value: '$entregados',
        glyph: LucideGlyph.packageCheck,
      ),
      _StaticKpi(
        label: 'Nota / Fiscal / Pend.',
        value: '$prefNota / $prefFiscal / $prefPend',
        glyph: LucideGlyph.scanLine,
      ),
    ];

    if (!mobile) {
      return LayoutBuilder(builder: (context, constraints) {
        const gap = 10.0;
        const minCardWidth = 168.0;
        final columns = const [6, 3, 2, 1].firstWhere((count) =>
            count == 1 ||
            count * minCardWidth + (count - 1) * gap <= constraints.maxWidth);
        return AdminCardGrid(
          columns: columns,
          gap: gap,
          children: [
            for (final card in cards)
              _StaticKpiCard(theme: theme, kpi: card, desktop: true),
          ],
        );
      });
    }
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final card in cards) _StaticKpiCard(theme: theme, kpi: card),
      ],
    );
  }
}

/// Alias de compatibilidad.
typedef ExecutiveSummaryCards = ExecutiveSummaryStaticCards;

class _StaticKpi {
  const _StaticKpi({
    required this.label,
    required this.value,
    required this.glyph,
    this.subtitle,
    this.rate,
  });

  final String label;
  final String value;
  final String? subtitle;
  final double? rate;
  final LucideGlyph glyph;
}

class _StaticKpiCard extends StatelessWidget {
  const _StaticKpiCard({
    required this.theme,
    required this.kpi,
    this.desktop = false,
  });

  final B2BThemeExtension theme;
  final _StaticKpi kpi;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final icon = Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: theme.brandContainer,
        borderRadius: BorderRadius.circular(9),
      ),
      alignment: Alignment.center,
      child: LucideIcon(kpi.glyph, size: 16, color: theme.brand),
    );
    final label = Text(
      kpi.label,
      maxLines: desktop ? null : 2,
      overflow: desktop ? TextOverflow.visible : TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: theme.textSecondary,
        height: 1.25,
      ),
    );
    return Container(
      width: desktop ? null : 168,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
        boxShadow: B2BThemeExtension.cardShadowOf(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (desktop)
            Row(children: [
              icon,
              const SizedBox(width: 8),
              Expanded(child: label)
            ])
          else
            icon,
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              kpi.value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: theme.textPrimary,
                height: 1.15,
              ),
            ),
          ),
          if (!desktop) ...[const SizedBox(height: 4), label],
          if (kpi.subtitle != null) ...[
            const SizedBox(height: 4),
            Row(children: [
              Flexible(
                  child: Text(
                kpi.subtitle!,
                maxLines: desktop ? null : 2,
                overflow:
                    desktop ? TextOverflow.visible : TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: desktop ? theme.textSecondary : theme.textMuted,
                  height: 1.25,
                ),
              )),
              if (desktop && kpi.rate != null)
                Tooltip(
                  message: 'Tasa BCV: Bs ${formatTasaBcvDisplay(kpi.rate!)}',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: LucideIcon(LucideGlyph.info,
                        size: 14, color: theme.brand),
                  ),
                ),
            ]),
          ],
        ],
      ),
    );
  }
}
