import 'package:flutter/foundation.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

import 'pedidos_scope_bar.dart';
import 'transaction_request_model.dart';
import 'transaction_request_status.dart';

/// Resumen logístico de un conjunto de partidas (pedido / grupo / entrega).
@immutable
class OrderLogisticSummary {
  const OrderLogisticSummary({
    required this.label,
    required this.deliveredCount,
    required this.activeCount,
    required this.cancelledCount,
    required this.totalCount,
    this.providerDeliveredCount = 0,
    this.providerActiveCount = 0,
    this.providerTotalCount = 0,
    this.hasStageDiscrepancy = false,
  });

  final String label;
  final int deliveredCount;
  final int activeCount;
  final int cancelledCount;
  final int totalCount;

  /// Conteos a nivel proveedor (pedido × importador).
  final int providerDeliveredCount;
  final int providerActiveCount;
  final int providerTotalCount;

  /// Partidas del mismo proveedor con etapas distintas (dato histórico).
  final bool hasStageDiscrepancy;

  bool get isPartialDelivery =>
      providerTotalCount > 1 &&
      providerDeliveredCount > 0 &&
      providerActiveCount > 0;

  bool get isFullyDelivered =>
      totalCount > 0 &&
      !hasStageDiscrepancy &&
      activeCount == 0 &&
      deliveredCount > 0 &&
      (providerTotalCount <= 1 ||
          (providerActiveCount == 0 && providerDeliveredCount > 0));

  bool get isFullyCancelled =>
      totalCount > 0 && cancelledCount == totalCount;

  /// Etiqueta según rol: Admin ve «Seguimiento por revisar»; Aliado/Importador, neutral.
  String labelForRole(AppHomeRole role, {bool compact = false}) {
    if (hasStageDiscrepancy && !isPartialDelivery) {
      return role == AppHomeRole.administrador
          ? 'Seguimiento por revisar'
          : 'En curso';
    }
    if (compact && isPartialDelivery) {
      return 'Entrega parcial · $providerDeliveredCount/$providerTotalCount';
    }
    return label;
  }
}

/// Clave estable pedido × proveedor (`ownerId`; sin owner → id de partida).
String orderProviderGroupKey(TransactionRequestModel line) {
  final owner = line.ownerId.trim();
  return owner.isEmpty ? line.id : owner;
}

/// Agrupa partidas por proveedor estable dentro del pedido.
Map<String, List<TransactionRequestModel>> orderLinesByProvider(
  List<TransactionRequestModel> lines,
) {
  final out = <String, List<TransactionRequestModel>>{};
  for (final line in lines) {
    (out[orderProviderGroupKey(line)] ??= []).add(line);
  }
  return out;
}

/// Línea de referencia del grupo: la menos avanzada (no asume entrega total).
TransactionRequestModel providerGroupReferenceLine(
  List<TransactionRequestModel> lines,
) {
  assert(lines.isNotEmpty);
  final active = lines
      .where((l) => l.status != TransactionRequestStatus.rechazado)
      .toList();
  final pool = active.isEmpty ? lines : active;
  pool.sort((a, b) {
    final ra = motoconectaEnvioTimelineRank(a.status);
    final rb = motoconectaEnvioTimelineRank(b.status);
    final byRank = ra.compareTo(rb);
    if (byRank != 0) return byRank;
    final aAt = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bAt = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return aAt.compareTo(bAt);
  });
  return pool.first;
}

/// True si hay etapas contradictorias entre partidas activas del mismo proveedor.
bool providerGroupHasStageDiscrepancy(List<TransactionRequestModel> lines) {
  if (lines.length <= 1) return false;
  final active = lines
      .where((l) => l.status != TransactionRequestStatus.rechazado)
      .toList();
  if (active.length <= 1) return false;
  final ranks =
      active.map((l) => motoconectaEnvioTimelineRank(l.status)).toSet();
  return ranks.length > 1;
}

OrderLogisticSummary _summaryForSingleProvider(
  List<TransactionRequestModel> rawLines,
) {
  final lines = activeOrderLines(rawLines);
  var delivered = 0;
  var cancelled = 0;
  var active = 0;
  for (final r in lines) {
    final st = r.status;
    if (st == TransactionRequestStatus.entregado) {
      delivered++;
    } else if (st == TransactionRequestStatus.rechazado) {
      cancelled++;
    } else {
      active++;
    }
  }
  final total = lines.length;
  final discrepancy = providerGroupHasStageDiscrepancy(lines);

  if (cancelled == total) {
    return OrderLogisticSummary(
      label: 'Cancelado',
      deliveredCount: delivered,
      activeCount: active,
      cancelledCount: cancelled,
      totalCount: total,
      providerDeliveredCount: 0,
      providerActiveCount: 0,
      providerTotalCount: 1,
      hasStageDiscrepancy: discrepancy,
    );
  }

  // Entrega completa del grupo solo si todas las partidas activas están entregadas
  // (tolerando hermanas anuladas) y no hay discrepancia interna.
  if (active == 0 && delivered > 0 && !discrepancy) {
    return OrderLogisticSummary(
      label: 'Entregado',
      deliveredCount: delivered,
      activeCount: active,
      cancelledCount: cancelled,
      totalCount: total,
      providerDeliveredCount: 1,
      providerActiveCount: 0,
      providerTotalCount: 1,
      hasStageDiscrepancy: false,
    );
  }

  // Histórico contradictorio (p. ej. 1 entregada + hermanas pendientes):
  // no convertir en «Entrega parcial» de grupo ni en «Entregado».
  if (discrepancy) {
    return OrderLogisticSummary(
      label: 'Seguimiento por revisar',
      deliveredCount: delivered,
      activeCount: active,
      cancelledCount: cancelled,
      totalCount: total,
      providerDeliveredCount: 0,
      providerActiveCount: 1,
      providerTotalCount: 1,
      hasStageDiscrepancy: true,
    );
  }

  final statuses = lines.map((r) => r.status).toSet();
  if (statuses.length == 1) {
    return OrderLogisticSummary(
      label: _shippingLabelForStatus(statuses.single, lines.first),
      deliveredCount: delivered,
      activeCount: active,
      cancelledCount: cancelled,
      totalCount: total,
      providerDeliveredCount: 0,
      providerActiveCount: 1,
      providerTotalCount: 1,
      hasStageDiscrepancy: false,
    );
  }

  final ref = providerGroupReferenceLine(lines);
  return OrderLogisticSummary(
    label: _shippingLabelForStatus(ref.status, ref),
    deliveredCount: delivered,
    activeCount: active,
    cancelledCount: cancelled,
    totalCount: total,
    providerDeliveredCount: 0,
    providerActiveCount: 1,
    providerTotalCount: 1,
    hasStageDiscrepancy: false,
  );
}

String _shippingLabelForStatus(String status, TransactionRequestModel line) {
  return switch (status) {
    TransactionRequestStatus.pendiente => 'Por confirmar',
    TransactionRequestStatus.pedidoListo when line.customerPickup =>
      'Listo para retirar',
    TransactionRequestStatus.entregado when line.customerPickup => 'Retirado',
    _ => TransactionRequestStatus.labelEs(status),
  };
}

/// Deriva la etiqueta de seguimiento. En multiproveedor usa el estado por
/// proveedor (no la partida más avanzada del carrito).
OrderLogisticSummary orderLogisticSummary(List<TransactionRequestModel> rawLines) {
  final lines = activeOrderLines(rawLines);
  if (lines.isEmpty) {
    return const OrderLogisticSummary(
      label: '',
      deliveredCount: 0,
      activeCount: 0,
      cancelledCount: 0,
      totalCount: 0,
    );
  }

  final byProvider = orderLinesByProvider(lines);
  if (byProvider.length <= 1) {
    return _summaryForSingleProvider(lines);
  }

  var deliveredLines = 0;
  var cancelledLines = 0;
  var activeLines = 0;
  var providerDelivered = 0;
  var providerActive = 0;
  var providerCancelled = 0;
  var anyDiscrepancy = false;
  final providerStageLabels = <String>{};

  for (final group in byProvider.values) {
    final s = _summaryForSingleProvider(group);
    deliveredLines += s.deliveredCount;
    cancelledLines += s.cancelledCount;
    activeLines += s.activeCount;
    anyDiscrepancy = anyDiscrepancy || s.hasStageDiscrepancy;
    if (s.isFullyCancelled) {
      providerCancelled++;
    } else if (s.label == 'Entregado') {
      providerDelivered++;
      providerStageLabels.add('Entregado');
    } else {
      providerActive++;
      providerStageLabels.add(s.labelForRole(AppHomeRole.administrador));
    }
  }

  final totalLines = lines.length;
  final providerTotal = byProvider.length;

  if (providerCancelled == providerTotal) {
    return OrderLogisticSummary(
      label: 'Cancelado',
      deliveredCount: deliveredLines,
      activeCount: activeLines,
      cancelledCount: cancelledLines,
      totalCount: totalLines,
      providerDeliveredCount: 0,
      providerActiveCount: 0,
      providerTotalCount: providerTotal,
      hasStageDiscrepancy: anyDiscrepancy,
    );
  }

  // Todos los grupos que debían entregar ya entregaron.
  if (providerDelivered + providerCancelled == providerTotal &&
      providerDelivered > 0) {
    return OrderLogisticSummary(
      label: 'Entregado',
      deliveredCount: deliveredLines,
      activeCount: activeLines,
      cancelledCount: cancelledLines,
      totalCount: totalLines,
      providerDeliveredCount: providerDelivered,
      providerActiveCount: 0,
      providerTotalCount: providerTotal,
      hasStageDiscrepancy: anyDiscrepancy,
    );
  }

  if (providerDelivered > 0 && providerActive > 0) {
    return OrderLogisticSummary(
      label:
          'Entrega parcial · $providerDelivered de $providerTotal proveedores',
      deliveredCount: deliveredLines,
      activeCount: activeLines,
      cancelledCount: cancelledLines,
      totalCount: totalLines,
      providerDeliveredCount: providerDelivered,
      providerActiveCount: providerActive,
      providerTotalCount: providerTotal,
      hasStageDiscrepancy: anyDiscrepancy,
    );
  }

  // Ningún proveedor entregó: misma etapa o «En curso» (etapa por bloque).
  if (providerStageLabels.length == 1 && !anyDiscrepancy) {
    return OrderLogisticSummary(
      label: providerStageLabels.single,
      deliveredCount: deliveredLines,
      activeCount: activeLines,
      cancelledCount: cancelledLines,
      totalCount: totalLines,
      providerDeliveredCount: 0,
      providerActiveCount: providerActive,
      providerTotalCount: providerTotal,
      hasStageDiscrepancy: false,
    );
  }

  return OrderLogisticSummary(
    label: 'En curso',
    deliveredCount: deliveredLines,
    activeCount: activeLines,
    cancelledCount: cancelledLines,
    totalCount: totalLines,
    providerDeliveredCount: providerDelivered,
    providerActiveCount: providerActive,
    providerTotalCount: providerTotal,
    hasStageDiscrepancy: anyDiscrepancy,
  );
}

String orderLogisticStatusLabel(
  List<TransactionRequestModel> lines, {
  AppHomeRole role = AppHomeRole.administrador,
}) =>
    orderLogisticSummary(lines).labelForRole(role);

/// Etiqueta corta para chips / listados.
String orderLogisticStatusLabelCompact(
  List<TransactionRequestModel> lines, {
  AppHomeRole role = AppHomeRole.administrador,
}) {
  final s = orderLogisticSummary(lines);
  return s.labelForRole(role, compact: true);
}

/// Clasifica un pedido completo (ya agrupado) en la pestaña de alcance correcta.
/// Evita fragmentar pedidos con múltiples proveedores o estados contradictorios.
bool orderGroupMatchesScope(
  List<TransactionRequestModel> group,
  PedidosListScope scope,
) {
  if (group.isEmpty) return false;
  if (scope == PedidosListScope.todos) return true;
  final s = orderLogisticSummary(group);
  return switch (scope) {
    PedidosListScope.todos => true,
    PedidosListScope.enCurso => !s.isFullyDelivered && !s.isFullyCancelled,
    PedidosListScope.entregados => s.isFullyDelivered,
    PedidosListScope.cancelados => s.isFullyCancelled,
  };
}
