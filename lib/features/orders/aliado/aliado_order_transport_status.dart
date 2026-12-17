import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

/// Estado de transporte visible al minorista (sin datos privados del proveedor).
class AliadoOrderTransportStatus extends StatelessWidget {
  const AliadoOrderTransportStatus({
    super.key,
    required this.lines,
  });

  final List<TransactionRequestModel> lines;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final r = lines.isEmpty ? null : lines.first;
    if (r == null) return const SizedBox.shrink();
    if (r.customerPickup) return const SizedBox.shrink();

    final show = r.status == TransactionRequestStatus.enPreparacion ||
        r.status == TransactionRequestStatus.pedidoListo ||
        r.status == TransactionRequestStatus.enTransito ||
        r.status == TransactionRequestStatus.enviado ||
        r.aliadoTransporteResumenEs != null;
    if (!show) return const SizedBox.shrink();

    final resumen = r.aliadoTransporteResumenEs ??
        'Transporte pendiente de asignación.';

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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MaterialLucideIcon(
            Icons.local_shipping_outlined,
            size: 18,
            color: theme.brand,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Envío',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  resumen,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
