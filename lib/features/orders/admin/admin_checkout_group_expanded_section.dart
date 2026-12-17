import 'package:flutter/material.dart';

import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_panel_utils.dart';
import 'package:motolink_pro_app/features/payments/efectivo_respaldo_registrar.dart';
import 'package:motolink_pro_app/features/orders/shared/moroso_order_visual.dart';
import 'package:motolink_pro_app/features/orders/shared/order_return_buttons.dart';

/// Operaciones administrativas de un proveedor del carrito.
///
/// La revisión/aprobación/rechazo del comprobante vive en
/// [AdminOrderMinoristaPagoSection] (un bloque por operación real).
/// El avance de estado vive al inicio de Seguimiento.
class AdminCheckoutGroupExpandedSection extends StatelessWidget {
  const AdminCheckoutGroupExpandedSection({
    super.key,
    required this.lines,
    required this.onRefresh,
    @Deprecated('Avance vive en Seguimiento') this.onMarcarEnTransito,
    this.morosidadFooter,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback onRefresh;
  final void Function(TransactionRequestModel line)? onMarcarEnTransito;
  final Widget? morosidadFooter;

  @override
  Widget build(BuildContext context) {
    final dispatched = lines.where((line) =>
        line.status == TransactionRequestStatus.enTransito ||
        line.status == TransactionRequestStatus.entregado);
    final paymentSummary = orderRetailerPaymentSummary(lines);
    final showMorosoNotice =
        paymentSummary.state == OrderRetailerPaymentState.moroso;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showMorosoNotice) ...[
          MorosoOrderDetailNotice(
            request: adminCheckoutGroupMorosoRef(lines),
            compact: true,
          ),
          const SizedBox(height: 10),
        ],
        for (final line in dispatched)
          Padding(
            key: ValueKey(line.id),
            padding: const EdgeInsets.only(bottom: 8),
            child: EfectivoRespaldoRegistrar(
              request: line,
              onRegistered: onRefresh,
            ),
          ),
        OrderReturnButtons(
          lines: lines,
          allowReplyAsAliado: false,
          allowReplyAsImportador: false,
        ),
        if (morosidadFooter != null && showMorosoNotice) ...[
          const SizedBox(height: 12),
          morosidadFooter!,
        ],
      ],
    );
  }
}
