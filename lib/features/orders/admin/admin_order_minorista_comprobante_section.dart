import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_document_preview.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/payments/admin_pago_revision_section.dart';
import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';

/// Fila(s) compactas del comprobante Aliado → B2B en «Venta al minorista».
/// Una fila por operación de cobro; la aprobación/rechazo vive en Cierre.
class AdminOrderMinoristaComprobanteSection extends StatelessWidget {
  const AdminOrderMinoristaComprobanteSection({
    super.key,
    required this.lines,
    this.onGoToReview,
  });

  final List<TransactionRequestModel> lines;

  /// Cambia a la pestaña/sección Cierre para aprobar o rechazar.
  final VoidCallback? onGoToReview;

  static const double _stackBelowWidth = 520;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final ops = groupRetailerPaymentOperations(lines)
        .where((op) {
          final anchor = op.$1;
          return anchor.hasComprobantePago ||
              anchor.pagoEstadoRevisionEfectivo == PagoRevisionEstado.enRevision ||
              anchor.pagoEstadoRevisionEfectivo == PagoRevisionEstado.rechazado ||
              (anchor.esPagoContraEntrega &&
                  anchor.pagoEstadoRevisionEfectivo ==
                      PagoRevisionEstado.pendiente);
        })
        .toList(growable: false);
    if (ops.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < ops.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _ComprobanteRow(
            anchor: ops[i].$1,
            siblingCount: ops[i].$2.length,
            showOpIndex: ops.length > 1,
            opIndex: i + 1,
            opTotal: ops.length,
            theme: theme,
            stackBelowWidth: _stackBelowWidth,
            onGoToReview: onGoToReview,
          ),
        ],
      ],
    );
  }
}

class _ComprobanteRow extends StatelessWidget {
  const _ComprobanteRow({
    required this.anchor,
    required this.siblingCount,
    required this.showOpIndex,
    required this.opIndex,
    required this.opTotal,
    required this.theme,
    required this.stackBelowWidth,
    this.onGoToReview,
  });

  final TransactionRequestModel anchor;
  final int siblingCount;
  final bool showOpIndex;
  final int opIndex;
  final int opTotal;
  final B2BThemeExtension theme;
  final double stackBelowWidth;
  final VoidCallback? onGoToReview;

  Future<void> _open(BuildContext context) {
    final path = anchor.comprobantePagoStoragePath?.trim();
    if (path == null || path.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No hay archivo de comprobante disponible.',
            style: TextStyle(color: theme.textPrimary),
          ),
        ),
      );
      return Future.value();
    }
    return showOrderPaymentProofPreview(context, anchor);
  }

  (Color bg, Color fg) _badgeColors(String pe) {
    return switch (pe) {
      PagoRevisionEstado.aprobado => (theme.successBg, theme.successFg),
      PagoRevisionEstado.enRevision => (theme.brandContainer, theme.brand),
      PagoRevisionEstado.rechazado => (theme.warningBg, theme.warningFg),
      _ => (theme.warningBg, theme.warningFg),
    };
  }

  @override
  Widget build(BuildContext context) {
    final pe = anchor.pagoEstadoRevisionEfectivo;
    final statusLabel = adminEstadoPagoLabelEs(anchor);
    final (badgeBg, badgeFg) = _badgeColors(pe);
    final submitted = anchor.comprobantePagoSubmittedAt;
    final needsReview = pe == PagoRevisionEstado.enRevision ||
        pe == PagoRevisionEstado.rechazado;
    final hasFile = anchor.hasComprobantePago;

    final title = showOpIndex
        ? 'Comprobante del minorista · operación $opIndex de $opTotal'
        : 'Comprobante del minorista';

    final meta = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: theme.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            statusLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: badgeFg,
            ),
          ),
        ),
        if (submitted != null) ...[
          const SizedBox(height: 4),
          Text(
            'Cargado: ${formatEsShortDateTime(submitted)}',
            style: TextStyle(
              fontSize: 11.5,
              color: theme.textSecondary,
            ),
          ),
        ],
        if (siblingCount > 1) ...[
          const SizedBox(height: 2),
          Text(
            'Aplica a $siblingCount partidas de esta operación de cobro.',
            style: TextStyle(
              fontSize: 11,
              color: theme.textMuted,
            ),
          ),
        ],
      ],
    );

    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (hasFile)
          OutlinedButton.icon(
            onPressed: () => _open(context),
            icon: const MaterialLucideIcon(Icons.visibility_outlined, size: 16),
            label: const Text('Ver comprobante'),
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.brand,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          ),
        if (needsReview && onGoToReview != null)
          FilledButton.icon(
            onPressed: onGoToReview,
            icon: const MaterialLucideIcon(Icons.rate_review_outlined, size: 16),
            label: const Text('Ir a revisión'),
            style: FilledButton.styleFrom(
              backgroundColor: theme.brand,
              foregroundColor: theme.surfaceCard,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          ),
      ],
    );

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
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = constraints.maxWidth < stackBelowWidth;
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                meta,
                if (hasFile || needsReview) ...[
                  const SizedBox(height: 10),
                  actions,
                ],
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: meta),
              if (hasFile || needsReview) ...[
                const SizedBox(width: 12),
                actions,
              ],
            ],
          );
        },
      ),
    );
  }
}
