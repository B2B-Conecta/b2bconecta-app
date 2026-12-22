import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

enum AdminOrderCancelKind {
  /// Minorista suspendido con partidas pendientes sin factura ni pago.
  suspendedPending,

  /// Pedido en curso con al menos una partida anulable vía `admin_anula_pedido_por_motolink`.
  activeOrderAnnulment,

  /// Pedido nuevo (`pendiente`) de cuenta activa: no admite anulación directa.
  blockedPendingActiveAccount,

  /// Cuenta suspendida con partidas pendientes, pero ya tiene factura/pago/crédito.
  blockedSuspendedWithBilling,

  /// Pedido entregado: no puede anularse; corresponde gestión de cierre / incidencia / devolución.
  requiresIncidentDelivered,

  /// Todas las partidas ya están cerradas como canceladas/rechazadas.
  alreadyCancelled,
}

/// Evaluación de permisos, alcance (pedido completo vs grupo) y acción prevista al cancelar.
class AdminOrderCancelAssessment {
  const AdminOrderCancelAssessment({
    required this.kind,
    required this.affectsFullOrder,
    required this.affectedProviderNames,
    required this.totalProvidersCount,
    required this.canRegisterDeliveryFailure,
    this.reason,
    this.recommendedActionLabel,
    this.recommendedSection,
  });

  final AdminOrderCancelKind kind;

  /// `true` si la anulación alcanza a todos los proveedores del pedido;
  /// `false` si solo alcanza a uno o varios grupos específicos.
  final bool affectsFullOrder;
  final List<String> affectedProviderNames;
  final int totalProvidersCount;

  /// `true` cuando el estado permite registrar incidencia de entrega fallida en vez de anular.
  final bool canRegisterDeliveryFailure;

  /// Motivo claro cuando el estado impide cancelar o requiere incidencia.
  final String? reason;

  /// Texto del CTA hacia la acción prevista por el flujo.
  final String? recommendedActionLabel;

  /// Sección destino en la ficha al ejecutar la acción prevista.
  final OrderNotificationSection? recommendedSection;

  bool get canExecuteCancel =>
      kind == AdminOrderCancelKind.suspendedPending ||
      kind == AdminOrderCancelKind.activeOrderAnnulment;

  /// Etiqueta de alcance visible en el diálogo de confirmación.
  String get scopeBadgeLabel {
    if (kind == AdminOrderCancelKind.suspendedPending) {
      if (affectedProviderNames.length > 1) {
        return 'Alcance: puedes elegir todos o un grupo de proveedor';
      }
      final name = affectedProviderNames.isNotEmpty
          ? affectedProviderNames.first
          : 'proveedor';
      return totalProvidersCount > 1
          ? 'Alcance: solo grupo $name'
          : 'Alcance: pedido completo ($name)';
    }
    if (affectsFullOrder) {
      if (totalProvidersCount > 1) {
        return 'Alcance: pedido completo ($totalProvidersCount proveedores)';
      }
      return 'Alcance: pedido completo';
    }
    final providers = affectedProviderNames.join(', ');
    return affectedProviderNames.length == 1
        ? 'Alcance: solo grupo activo ($providers)'
        : 'Alcance: grupos activos ($providers)';
  }
}

/// Evalúa un grupo de pedido en la bandeja de Admin para la acción «Cancelar pedido».
AdminOrderCancelAssessment evaluateAdminOrderCancel(
  List<TransactionRequestModel> group,
) {
  if (group.isEmpty) {
    return const AdminOrderCancelAssessment(
      kind: AdminOrderCancelKind.alreadyCancelled,
      affectsFullOrder: false,
      affectedProviderNames: [],
      totalProvidersCount: 0,
      canRegisterDeliveryFailure: false,
      reason: 'El pedido ya no está disponible.',
      recommendedActionLabel: 'Cerrar',
    );
  }

  final allProviderIds = {for (final l in group) l.ownerId};
  final providerNameById = <String, String>{
    for (final l in group)
      l.ownerId: (l.ownerBusinessName?.trim().isNotEmpty ?? false)
          ? l.ownerBusinessName!.trim()
          : 'Proveedor',
  };

  // 1) Pendientes de cuenta suspendida sin factura ni pago (permite elegir proveedor).
  final blockedSuppliers = {
    for (final line in group)
      if (line.hasBillingOrPaymentForSuspendedCancellation) line.ownerId,
  };
  final suspendedCandidates = group
      .where((line) =>
          line.puedeAnularPorCuentaSuspendida &&
          !blockedSuppliers.contains(line.ownerId))
      .toList();
  if (suspendedCandidates.isNotEmpty) {
    final affectedIds = {for (final l in suspendedCandidates) l.ownerId};
    return AdminOrderCancelAssessment(
      kind: AdminOrderCancelKind.suspendedPending,
      affectsFullOrder: affectedIds.length == allProviderIds.length &&
          suspendedCandidates.length == group.length,
      affectedProviderNames: [
        for (final id in affectedIds) providerNameById[id] ?? 'Proveedor',
      ],
      totalProvidersCount: allProviderIds.length,
      canRegisterDeliveryFailure: false,
    );
  }

  // 2) Partidas en curso anulables por `admin_anula_pedido_por_motolink`.
  final anulables =
      group.where((line) => line.motolinkPuedeAnularComoAdmin).toList();
  if (anulables.isNotEmpty) {
    final affectedIds = {for (final l in anulables) l.ownerId};
    final canFailDelivery = anulables.any(
      (l) =>
          l.status == TransactionRequestStatus.enTransito ||
          l.status == TransactionRequestStatus.enviado ||
          l.status == TransactionRequestStatus.pedidoListo,
    );
    return AdminOrderCancelAssessment(
      kind: AdminOrderCancelKind.activeOrderAnnulment,
      affectsFullOrder: affectedIds.length == allProviderIds.length &&
          anulables.length == group.length,
      affectedProviderNames: [
        for (final id in affectedIds) providerNameById[id] ?? 'Proveedor',
      ],
      totalProvidersCount: allProviderIds.length,
      canRegisterDeliveryFailure: canFailDelivery,
    );
  }

  // 3) Estados donde no se puede anular o corresponde una incidencia.
  final logistic = orderLogisticSummary(group);
  if (logistic.isFullyCancelled) {
    return AdminOrderCancelAssessment(
      kind: AdminOrderCancelKind.alreadyCancelled,
      affectsFullOrder: true,
      affectedProviderNames: const [],
      totalProvidersCount: allProviderIds.length,
      canRegisterDeliveryFailure: false,
      reason: 'Este pedido ya se encuentra cerrado como cancelado/anulado.',
      recommendedActionLabel: 'Ver detalle del pedido',
      recommendedSection: OrderNotificationSection.tracking,
    );
  }

  if (logistic.isFullyDelivered ||
      group.any((l) => l.status == TransactionRequestStatus.entregado)) {
    final hasUnpaid = group.any(
      (l) =>
          l.status == TransactionRequestStatus.entregado &&
          (l.entregaFisicaSinCobro || l.incidenciaSinCobroAbierta),
    );
    return AdminOrderCancelAssessment(
      kind: AdminOrderCancelKind.requiresIncidentDelivered,
      affectsFullOrder: true,
      affectedProviderNames: const [],
      totalProvidersCount: allProviderIds.length,
      canRegisterDeliveryFailure: false,
      reason: hasUnpaid
          ? 'Este pedido ya tiene entrega física confirmada y cobro pendiente. '
              'No puede anularse; concilia el cobro o gestiona la incidencia en Cierre.'
          : 'Un pedido con entrega física confirmada ya no puede anularse. '
              'Si hubo un inconveniente, abre una incidencia en Cierre o gestiona una devolución.',
      recommendedActionLabel: 'Abrir cierre e incidencias',
      recommendedSection: OrderNotificationSection.incidents,
    );
  }

  final suspendedPendingBlocked = group.any(
    (l) =>
        l.aliadoAccessSuspended &&
        l.status == TransactionRequestStatus.pendiente,
  );
  if (suspendedPendingBlocked) {
    return AdminOrderCancelAssessment(
      kind: AdminOrderCancelKind.blockedSuspendedWithBilling,
      affectsFullOrder: true,
      affectedProviderNames: const [],
      totalProvidersCount: allProviderIds.length,
      canRegisterDeliveryFailure: false,
      reason: 'La cuenta del minorista está suspendida, pero ya existe una '
          'factura, comprobante o crédito registrado en este pedido. '
          'Revísalo en el detalle antes de continuar.',
      recommendedActionLabel: 'Revisar en el detalle',
      recommendedSection: OrderNotificationSection.payment,
    );
  }

  return AdminOrderCancelAssessment(
    kind: AdminOrderCancelKind.blockedPendingActiveAccount,
    affectsFullOrder: true,
    affectedProviderNames: const [],
    totalProvidersCount: allProviderIds.length,
    canRegisterDeliveryFailure: false,
    reason: 'Este pedido está pendiente de primera gestión y no admite '
        'anulación directa por B2B Conecta. Ábrelo para gestionar el avance '
        'o coordinar por el chat privado con las partes.',
    recommendedActionLabel: 'Abrir detalle del pedido',
    recommendedSection: OrderNotificationSection.tracking,
  );
}

/// Devuelve el conjunto exacto de partidas que serán anuladas por
/// `admin_anula_pedido_por_motolink` para el alcance seleccionado:
/// - [supplierId] != null → alcance `'provider'` (solo ese almacén).
/// - [supplierId] == null → alcance `'checkout'` (todos los almacenes elegibles).
///
/// Espeja las reglas del servidor: partidas en curso más partidas `pendiente`
/// elegibles del mismo proveedor (cuenta suspendida sin facturación/pago o
/// proveedor con otra partida en curso).
List<TransactionRequestModel> adminAnulableLinesForScope(
  List<TransactionRequestModel> group, {
  String? supplierId,
}) {
  final scoped = supplierId == null
      ? group
      : group.where((l) => l.ownerId == supplierId).toList();
  if (scoped.isEmpty) return const [];

  final bySupplier = <String, List<TransactionRequestModel>>{};
  for (final line in scoped) {
    bySupplier.putIfAbsent(line.ownerId, () => []).add(line);
  }

  final out = <TransactionRequestModel>[];
  for (final entry in bySupplier.entries) {
    final sLines = entry.value;
    final hasInProgress = sLines.any((l) => l.motolinkPuedeAnularComoAdmin);
    final hasBillingOrPayment =
        sLines.any((l) => l.hasBillingOrPaymentForSuspendedCancellation);
    for (final line in sLines) {
      if (line.motolinkPuedeAnularComoAdmin) {
        out.add(line);
      } else if (line.status == TransactionRequestStatus.pendiente &&
          ((line.aliadoAccessSuspended && !hasBillingOrPayment) ||
              hasInProgress)) {
        out.add(line);
      }
    }
  }
  return out;
}

/// Mapa `ownerId -> nombre de almacén` de proveedores elegibles para
/// `admin_anula_pedido_por_motolink` dentro de un pedido.
Map<String, String> adminAnulableSuppliersForGroup(
  List<TransactionRequestModel> group,
) {
  final eligible = adminAnulableLinesForScope(group);
  final result = <String, String>{};
  for (final line in eligible) {
    result.putIfAbsent(
      line.ownerId,
      () => (line.ownerBusinessName?.trim().isNotEmpty ?? false)
          ? line.ownerBusinessName!.trim()
          : 'Proveedor',
    );
  }
  return result;
}

/// Describe de forma inequívoca el alcance que ejecutará la RPC de anulación
/// para mostrar textos 100% alineados en el diálogo de confirmación.
({
  String rpcScope,
  String badge,
  String detail,
  String confirmLabel,
  bool isFullCheckoutMultiProvider,
}) adminCancelScopeSummary({
  required Map<String, String> eligibleSuppliers,
  required String? selectedSupplierId,
  required int totalProvidersCount,
}) {
  if (selectedSupplierId != null) {
    final name = eligibleSuppliers[selectedSupplierId] ?? 'este almacén';
    final isSingleProviderOrder = totalProvidersCount <= 1;
    return (
      rpcScope: 'provider',
      badge: isSingleProviderOrder
          ? 'Alcance: pedido completo ($name)'
          : 'Alcance: solo almacén $name',
      detail: isSingleProviderOrder
          ? 'Se anularán las partidas elegibles del almacén $name.'
          : 'Afectará únicamente al almacén $name; los demás almacenes del pedido permanecerán intactos.',
      confirmLabel: isSingleProviderOrder
          ? 'Confirmar anulación'
          : 'Anular solo este almacén',
      isFullCheckoutMultiProvider: false,
    );
  }

  final multi = eligibleSuppliers.length > 1;
  final names = eligibleSuppliers.values.join(', ');
  return (
    rpcScope: 'checkout',
    badge: multi
        ? 'Alcance: todo el pedido (${eligibleSuppliers.length} almacenes)'
        : 'Alcance: pedido completo ($names)',
    detail: multi
        ? 'Afectará a todos los almacenes elegibles del pedido ($names). Las partidas ya entregadas o cerradas se conservan.'
        : 'Afectará a las partidas elegibles del pedido ($names).',
    confirmLabel:
        multi ? 'Anular todo el pedido' : 'Confirmar anulación',
    isFullCheckoutMultiProvider: multi,
  );
}
