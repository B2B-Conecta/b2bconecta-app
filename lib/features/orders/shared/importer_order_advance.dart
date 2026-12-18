import 'package:flutter/material.dart';

import 'transaction_request_model.dart';
import 'transaction_request_status.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'order_flow_copy/order_actions_flow_copy.dart';
import 'order_flow_copy/order_payment_flow_copy.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_transit_eta_dialog.dart';

/// Avanza el estado de una o varias líneas del importador (con ETA si pasa a en tránsito).
Future<bool> advanceImporterOrderGroup(
  BuildContext context, {
  required List<TransactionRequestModel> lines,
  required String nextStatus,
}) async {
  final active = activeOrderLines(lines);
  if (active.isEmpty) return false;

  final messenger = ScaffoldMessenger.maybeOf(context);

  for (final r in active) {
    if (r.qtyAdjustmentAbierto) {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text(OrderActionsFlowCopy.bloqueoQtyPendiente),
        ),
      );
      return false;
    }
  }

  if (nextStatus == TransactionRequestStatus.enTransito) {
    for (final r in active) {
      if (!r.hasProveedorFactura) {
        messenger?.showSnackBar(
          const SnackBar(
            content: Text(OrderPaymentFlowCopy.bloqueoSinFacturaImportador),
          ),
        );
        return false;
      }
    }

    final eta = await showImporterTransitEtaDialog(context);
    if (eta == null) return false;
    if (!context.mounted) return false;

    try {
      for (final r in active) {
        await SupabaseService.importerMarcaPedidoEnTransito(
          requestId: r.id,
          transitEtaDays: eta.days,
          transitEtaHours: eta.hours,
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        messenger?.showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
      return false;
    }
  }

  try {
    final ids = active.map((r) => r.id).toList();
    await SupabaseService.importerAdvanceTransactionRequest(
      id: active.first.id,
      newStatus: nextStatus,
      batchIds: ids.length > 1 ? ids : null,
    );
    return true;
  } catch (e) {
    if (context.mounted) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
    return false;
  }
}
