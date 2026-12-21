import 'package:motolink_pro_app/features/profile/app_home_role.dart';

import 'transaction_request_model.dart';
import 'transaction_request_status.dart';
import 'aliado_order_grouping.dart';
import 'order_financial_summary.dart';
import 'order_logistic_summary.dart';

/// Agrupa filas del mismo carrito (`checkout_group_id`) para listas admin.
List<List<TransactionRequestModel>> groupAdminOrdersForDisplay(
  List<TransactionRequestModel> flat,
) =>
    groupAliadoOrdersByCheckout(flat);

String adminCheckoutGroupTitle(List<TransactionRequestModel> rawLines) {
  final lines = operativeOrderLines(rawLines);
  if (lines.isEmpty) return 'Pedido';
  if (lines.length == 1) {
    return lines.single.tituloFichaPrincipalPedido;
  }
  final importers =
      lines.map((e) => e.ownerId.trim()).where((s) => s.isNotEmpty).toSet();
  final base = tituloCheckoutGrupoAliado(lines);
  if (importers.length > 1) {
    return '$base · ${importers.length} importadores';
  }
  return base;
}

String adminCheckoutGroupStatusLabel(List<TransactionRequestModel> lines) {
  if (lines.isEmpty) return '';
  final base = orderLogisticStatusLabelCompact(
    lines,
    role: AppHomeRole.administrador,
  );
  final fallida = lines.any((r) => r.incidenciaEntregaFallidaAbierta);
  final sinCobro = lines.any((r) => r.incidenciaSinCobroAbierta);
  if (fallida && sinCobro) return '$base · incidencias';
  if (fallida) return '$base · entrega fallida';
  if (sinCobro) return '$base · sin cobro';
  return base;
}

bool adminCheckoutGroupEsMoroso(List<TransactionRequestModel> lines) {
  // Solo «Pago pendiente» real (sin comprobante en revisión ni rechazo vigente).
  final pay = orderRetailerPaymentSummary(lines);
  return pay.state == OrderRetailerPaymentState.moroso;
}

double adminCheckoutGroupTotalRef(List<TransactionRequestModel> lines) =>
    operativeOrderLines(lines).fold<double>(0, (s, r) => s + r.precioTotal);

int adminCheckoutGroupTotalUds(List<TransactionRequestModel> lines) =>
    operativeOrderLines(lines)
        .fold<int>(0, (s, r) => s + r.totalUnidadesAliado);

String adminCheckoutGroupResumenLinea(List<TransactionRequestModel> rawLines) {
  final lines = operativeOrderLines(rawLines);
  final fullyCancelled = isOrderFullyCancelled(rawLines);
  final uds = adminCheckoutGroupTotalUds(lines);
  final suffix = fullyCancelled ? ' · Cancelado (ref. histórica)' : '';
  if (lines.length == 1) {
    return '$uds uds · Total (tienda minorista) ${orderAmountSummary(lines)}$suffix';
  }
  final importers =
      lines.map((e) => e.ownerId.trim()).where((s) => s.isNotEmpty).toSet();
  return '$uds uds · ${lines.length} líneas · '
      '${importers.length} importador(es) · '
      '${orderAmountSummary(lines)} total$suffix';
}

/// Primera línea morosa del grupo (para banner / acciones).
TransactionRequestModel adminCheckoutGroupMorosoRef(
  List<TransactionRequestModel> lines,
) {
  return lines.firstWhere(
    (r) => r.esPedidoMoroso,
    orElse: () => lines.first,
  );
}

String adminLineStatusChipLabel(TransactionRequestModel r) =>
    TransactionRequestStatus.labelEs(r.status);
