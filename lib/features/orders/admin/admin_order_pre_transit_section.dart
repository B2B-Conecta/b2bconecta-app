import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_section_help.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/payments/efectivo_respaldo_registrar.dart';
import 'package:motolink_pro_app/features/profile/profile_section_helpers.dart';

/// Notas de pago pre-tránsito (sin duplicar el avance ni el bloque de
/// comprobante: viven en Seguimiento y en Confirmación de cobro).
class AdminOrderPreTransitSection extends StatelessWidget {
  const AdminOrderPreTransitSection({
    super.key,
    required this.request,
    required this.onRefresh,
    required this.onMarcarEnTransito,
    this.siblingLines = const [],
  });

  final TransactionRequestModel request;
  final List<TransactionRequestModel> siblingLines;
  final VoidCallback onRefresh;
  final VoidCallback onMarcarEnTransito;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final r = request;
    final st = r.status;
    final showFulfillment = st == TransactionRequestStatus.pendiente ||
        st == TransactionRequestStatus.aprobadoAdmin ||
        st == TransactionRequestStatus.enPreparacion ||
        st == TransactionRequestStatus.pedidoListo;
    if (!showFulfillment) {
      return const SizedBox.shrink();
    }

    final paymentScopeLines =
        siblingLines.isEmpty ? <TransactionRequestModel>[r] : siblingLines;
    final paymentSummary = orderRetailerPaymentSummary(paymentScopeLines);
    final hasFacturaB2b =
        paymentScopeLines.any((l) => l.hasFacturaB2bParaMinorista);
    final hasFacturaImportador =
        paymentScopeLines.any((l) => l.hasProveedorFactura);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 20),
        const ProfileSectionHeader(
          label: 'PAGO DE LA TIENDA',
          infoMessage: OrderSectionHelp.adminPreTransit,
          infoTitle: 'Pago de la tienda',
          padding: EdgeInsets.only(bottom: 12, top: 0),
        ),
        Text(
          'El avance del estado está al inicio de Seguimiento. '
          'La revisión del comprobante está en «Venta al minorista → Confirmación de cobro».',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.35,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        if (r.esPagoContraEntrega)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Cobro contra entrega: la tienda paga al recibir. '
              'Confirme el cobro en Confirmación de cobro tras la entrega.',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: theme.successFg,
              ),
            ),
          ),
        if (!hasFacturaB2b)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              hasFacturaImportador
                  ? 'Hay factura del mayorista, pero falta adjuntar y liberar la factura de B2B Conecta para la tienda.'
                  : 'Falta la factura de B2B Conecta liberada; la tienda aún no puede pagar.',
              style: TextStyle(
                fontSize: 11,
                color: theme.textSecondary,
                height: 1.25,
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              'Estado pago del grupo: ${paymentSummary.detailLabel}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: paymentSummary.isMixed ? theme.warningFg : theme.brand,
              ),
            ),
          ),
        EfectivoRespaldoRegistrar(
          request: r,
          onRegistered: onRefresh,
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
