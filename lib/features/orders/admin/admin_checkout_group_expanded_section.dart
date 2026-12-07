import 'package:flutter/material.dart';

import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_panel_utils.dart';
import 'admin_order_pre_transit_section.dart';
import 'package:motolink_pro_app/features/payments/admin_pago_revision_section.dart';
import 'package:motolink_pro_app/features/payments/efectivo_respaldo_registrar.dart';
import 'package:motolink_pro_app/features/orders/shared/moroso_order_visual.dart';
import 'package:motolink_pro_app/features/orders/shared/order_return_buttons.dart';

/// Operaciones administrativas de un proveedor del carrito.
class AdminCheckoutGroupExpandedSection extends StatelessWidget {
  const AdminCheckoutGroupExpandedSection({
    super.key,
    required this.lines,
    required this.onRefresh,
    this.onMarcarEnTransito,
    this.morosidadFooter,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback onRefresh;
  final void Function(TransactionRequestModel line)? onMarcarEnTransito;
  final Widget? morosidadFooter;

  @override
  Widget build(BuildContext context) {
    final preTransitLine = lines
        .where((line) =>
            line.status == TransactionRequestStatus.enPreparacion ||
            line.status == TransactionRequestStatus.pedidoListo)
        .firstOrNull;
    final dispatched = lines.where((line) =>
        line.status == TransactionRequestStatus.enTransito ||
        line.status == TransactionRequestStatus.entregado);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (adminCheckoutGroupEsMoroso(lines)) ...[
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
        if (preTransitLine != null && onMarcarEnTransito != null)
          AdminOrderPreTransitSection(
            key: ValueKey(preTransitLine.id),
            request: preTransitLine,
            onRefresh: onRefresh,
            onMarcarEnTransito: () => onMarcarEnTransito!(preTransitLine),
          ),
        for (final line in dispatched.where((line) => line.hasProveedorFactura))
          Padding(
            key: ValueKey('payment-${line.id}'),
            padding: const EdgeInsets.only(bottom: 8),
            child: AdminPagoRevisionSection(
              request: line,
              onRefresh: onRefresh,
              includeSectionTitle: lines.length > 1,
              highlightEntregadoPagado:
                  line.status == TransactionRequestStatus.entregado &&
                      line.pagoEstadoRevisionEfectivo ==
                          PagoRevisionEstado.aprobado,
            ),
          ),
        OrderReturnButtons(
          lines: lines,
          allowReplyAsAliado: false,
          allowReplyAsImportador: false,
        ),
        if (morosidadFooter != null) ...[
          const SizedBox(height: 12),
          morosidadFooter!,
        ],
      ],
    );
  }
}
