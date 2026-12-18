import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/b2b_orders_panel_layout.dart';
import 'package:motolink_pro_app/features/orders/shared/order_document_preview.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_payment_flow_copy.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_vocab.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Factura intermediada por B2B Conecta; el aliado la revisa antes de pagar.
///
/// Fila compacta alineada con la pasarela de pago: título + fecha a la izquierda,
/// «Ver factura» a la derecha (o debajo si no caben). El nombre del archivo
/// queda en el visor modal.
class AliadoImportadorFacturaSection extends StatelessWidget {
  const AliadoImportadorFacturaSection({
    super.key,
    required this.lines,
    this.compact = false,
  });

  final List<TransactionRequestModel> lines;

  /// Conservado por llamadas existentes; la fila ya es compacta en todos los anchos.
  final bool compact;

  static const double _stackBelowWidth = 520;

  TransactionRequestModel? get _ref {
    for (final r in lines) {
      if (r.hasFacturaB2bParaMinorista) return r;
    }
    return null;
  }

  Future<void> _abrir(BuildContext context) {
    final r = _ref;
    if (r == null) return Future.value();
    return showOrderFacturaB2bPreview(context, r, requireReleased: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final density = B2bOrderCardDensityScope.of(context);
    final r = _ref;
    final contraEntrega = lines.any((l) => l.esPagoContraEntrega);

    if (r == null) {
      return _InvoiceShell(
        theme: theme,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MaterialLucideIcon(
              Icons.receipt_long_outlined,
              size: density.panelCardIconSize,
              color: theme.warningFg,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                contraEntrega
                    ? OrderPaymentFlowCopy.aliadoEsperaFacturaContraEntrega
                    : OrderPaymentFlowCopy.aliadoEsperaFactura,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: density.panelCardTitleSize,
                  height: 1.35,
                  color: theme.textPrimary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final disponible = r.facturaB2bLiberadaAt;

    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < _stackBelowWidth;
        final meta = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              OrderVocab.facturaB2b,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: density.panelCardTitleSize,
                color: theme.textPrimary,
              ),
            ),
            if (disponible != null) ...[
              SizedBox(height: density.isDesktop ? 2 : 4),
              Text(
                'Disponible: ${formatEsShortDateTime(disponible)}',
                style: TextStyle(
                  fontSize: density.panelCardSubtitleSize,
                  height: 1.35,
                  color: theme.textSecondary,
                ),
              ),
            ],
            if (!compact) ...[
              const SizedBox(height: 4),
              Text(
                contraEntrega
                    ? OrderPaymentFlowCopy.aliadoFacturaContraEntregaHint
                    : 'Revise el monto antes de registrar su pago en la pasarela de abajo.',
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.3,
                  color: theme.textSecondary,
                ),
              ),
            ],
          ],
        );

        final leading = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MaterialLucideIcon(
              Icons.description_outlined,
              size: density.panelCardIconSize,
              color: theme.brand,
            ),
            const SizedBox(width: 10),
            Expanded(child: meta),
          ],
        );

        final viewButton = OutlinedButton.icon(
          onPressed: () => _abrir(context),
          icon: MaterialLucideIcon(
            Icons.visibility_outlined,
            size: density.buttonIconSize,
          ),
          label: const Text('Ver factura'),
          style: density.outlinedButtonStyle(foregroundColor: theme.brand),
        );

        return _InvoiceShell(
          theme: theme,
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    leading,
                    const SizedBox(height: 10),
                    viewButton,
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: leading),
                    const SizedBox(width: 12),
                    viewButton,
                  ],
                ),
        );
      },
    );
  }
}

class _InvoiceShell extends StatelessWidget {
  const _InvoiceShell({
    required this.theme,
    required this.child,
  });

  final B2BThemeExtension theme;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Mismo padding/radio que la pasarela de pago (sin centrar ni acortar ancho).
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.brandContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: child,
      ),
    );
  }
}
