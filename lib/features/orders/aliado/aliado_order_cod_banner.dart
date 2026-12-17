import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_vocab.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Aviso claro de cobro contra entrega (sin datos del proveedor).
class AliadoOrderCodBanner extends StatelessWidget {
  const AliadoOrderCodBanner({
    super.key,
    required this.lines,
  });

  final List<TransactionRequestModel> lines;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    TransactionRequestModel? ref;
    for (final line in lines) {
      if (line.esPagoContraEntrega) {
        ref = line;
        break;
      }
    }
    if (ref == null) return const SizedBox.shrink();

    final nota = ref.minoristaPagoCondicionNota?.trim();
    final transporte = ref.aliadoTransporteResumenEs?.trim();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.successBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.successFg.withOpacity(0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MaterialLucideIcon(
            Icons.payments_outlined,
            size: 20,
            color: theme.successFg,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pago contra entrega',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: theme.successFg,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Abone al recibir el pedido. Confirmar la recepción física '
                  'no valida el cobro: ${OrderVocab.b2b} lo confirma aparte.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: theme.textPrimary,
                  ),
                ),
                if (nota != null && nota.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    nota,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
                if (transporte != null && transporte.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    transporte,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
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
