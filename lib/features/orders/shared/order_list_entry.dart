import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'aliado_order_grouping.dart';
import 'importer_order_date.dart';
import 'order_card_direct_summary.dart';
import 'order_flow_copy/order_vocab.dart';
import 'order_status_label.dart';
import 'order_financial_summary.dart';
import 'order_logistic_summary.dart';
import 'transaction_request_model.dart';
import 'transaction_request_status.dart';
import 'order_list_colors.dart';

/// Override solo para pruebas de widgets (Web con ancho móvil vs nativo iOS/Android).
@visibleForTesting
bool? debugOverrideIsWebOrderList;

/// `true` en ejecución Web (escritorio, Web compacto y Web con ancho móvil).
/// En iOS/Android nativo devuelve `false` para preservar la presentación nativa.
bool get isWebOrderListRuntime => debugOverrideIsWebOrderList ?? kIsWeb;

/// Read-only projection: amounts always retain the order's agreed currency.
class OrderListEntry {
  OrderListEntry(
    this.lines, {
    this.viewerRole = AppHomeRole.aliado,
  });
  final List<TransactionRequestModel> lines;
  final AppHomeRole viewerRole;
  List<TransactionRequestModel> get activeLines => activeOrderLines(lines);
  List<TransactionRequestModel> get operativeLines =>
      operativeOrderLines(lines);
  String get key => checkoutGroupExpandKey(lines);
  String get reference {
    final first = activeLines.first;
    final id = first.checkoutGroupId?.trim();
    final orig = first.originalCheckoutGroupId?.trim();
    final value = (id != null && id.isNotEmpty)
        ? id
        : (orig != null && orig.isNotEmpty)
            ? orig
            : first.id;
    return '#${value.substring(0, value.length < 8 ? value.length : 8).toUpperCase()}';
  }

  List<OrderCardProductPeek> get products =>
      orderCardProductPeeks(lines: operativeLines);
  String get title =>
      products.isEmpty ? 'Productos del pedido' : products.first.name;

  /// Cabecera de columna según quién mira el listado.
  String get partyColumnLabel => switch (viewerRole) {
        AppHomeRole.aliado => 'Almacén',
        AppHomeRole.importador => 'Contraparte',
        AppHomeRole.administrador => 'Partes',
      };

  IconData get partyIcon => switch (viewerRole) {
        AppHomeRole.aliado => Icons.warehouse_outlined,
        AppHomeRole.importador => Icons.handshake_outlined,
        AppHomeRole.administrador => Icons.groups_outlined,
      };

  List<OrderCardRelatedParty> get parties =>
      orderCardRelatedParties(lines: lines, viewerRole: viewerRole);

  /// Contraparte(s) para la fila: proveedor, tienda o ambas (admin).
  String get provider {
    final list = parties;
    if (list.isEmpty) return partyColumnLabel;
    if (list.length == 1) return list.first.displayName;
    if (viewerRole == AppHomeRole.administrador && list.length >= 2) {
      final retailers =
          list.where((p) => p.kind == OrderCardPartyKind.retailer).toList();
      final wholesalers =
          list.where((p) => p.kind == OrderCardPartyKind.wholesaler).toList();
      final left = retailers.isEmpty
          ? list.first.displayName
          : retailers.length == 1
              ? retailers.first.displayName
              : '${retailers.first.displayName} +${retailers.length - 1}';
      final right = wholesalers.isEmpty
          ? (list.length > 1 ? list[1].displayName : '')
          : wholesalers.length == 1
              ? wholesalers.first.displayName
              : '${wholesalers.first.displayName} +${wholesalers.length - 1}';
      if (right.isEmpty) return left;
      return '$left · $right';
    }
    return '${list.first.displayName} +${list.length - 1}';
  }

  String get partyTooltip {
    final list = parties;
    if (list.isEmpty) return partyColumnLabel;
    return list.map((p) => '${p.roleLabel}: ${p.displayName}').join('\n');
  }

  int get quantity => operativeLines.fold(0, (sum, l) => sum + l.cantidad);

  /// Creación original del pedido (mínimo `created_at` del grupo).
  DateTime? get createdAt {
    DateTime? earliest;
    for (final line in lines) {
      final d = line.createdAt;
      if (d == null) continue;
      if (earliest == null || d.isBefore(earliest)) earliest = d;
    }
    return earliest;
  }

  /// Fecha de creación en formato de la app (`dd/MM/yyyy`).
  String get createdDateLabel {
    final value = createdAt;
    return value == null
        ? 'Sin fecha'
        : ImporterOrderDate.formatFechaPedido(value);
  }

  /// Fecha usada en tarjetas/filtros (cierre si cerrado; creación si activo).
  String get date {
    final value = ImporterOrderDate.fechaGrupoParaFiltro(activeLines);
    return value == null
        ? 'Sin fecha'
        : ImporterOrderDate.formatFechaPedido(value);
  }

  String get compactDate {
    final value = ImporterOrderDate.fechaGrupoParaFiltro(activeLines)?.toLocal();
    if (value == null) return 'Sin fecha';
    const months = [
      'ene',
      'feb',
      'mar',
      'abr',
      'may',
      'jun',
      'jul',
      'ago',
      'sep',
      'oct',
      'nov',
      'dic',
    ];
    return '${value.day.toString().padLeft(2, '0')} ${months[value.month - 1]}';
  }

  String get amount => orderAmountSummary(operativeLines);
  String? get bolivares => orderAmountCurrency(operativeLines) == 'REF' &&
          operativeLines.every((l) => l.precioTotalBsUi != null)
      ? formatBsLabel(
          operativeLines.fold<double>(0, (sum, l) => sum + l.precioTotalBsUi!))
      : null;
  bool get needsAttention => viewerRole == AppHomeRole.importador
      ? activeLines.any((l) =>
          l.qtyAdjustmentCorreccionProveedor || l.qtyAdjustmentPendienteAliado)
      : viewerRole == AppHomeRole.administrador
          ? activeLines.any((l) => l.qtyAdjustmentAbierto || l.esPedidoMoroso)
          : activeLines.any((l) => l.qtyAdjustmentPendienteAliado || l.esPedidoMoroso);
  bool get awaitingConfirmation =>
      activeLines.any((l) => l.status == TransactionRequestStatus.pendiente);
  String get status {
    if (viewerRole != AppHomeRole.aliado &&
        activeLines.any((l) => l.qtyAdjustmentEnRevisionB2b)) {
      return 'En revisión por B2B';
    }
    if (viewerRole == AppHomeRole.importador &&
        activeLines.any((l) => l.qtyAdjustmentCorreccionProveedor)) {
      return 'Corregir ajuste';
    }
    if (viewerRole == AppHomeRole.administrador &&
        activeLines.any((l) => l.qtyAdjustmentRechazadoAliado)) {
      return 'Ajuste rechazado';
    }
    if (activeLines.any((l) => l.qtyAdjustmentPendienteAliado)) {
      return 'Revisar cantidad';
    }
    if (viewerRole == AppHomeRole.importador) {
      if (orderGroupFullyDeliveredAndSupplierPaid(activeLines)) {
        return 'Completado';
      }
    } else {
      if (activeLines.any((l) => l.esPedidoMoroso)) {
        // Distingue «Pago pendiente» vs «Comprobante en revisión».
        return orderRetailerPaymentSummary(activeLines).compactLabel;
      }
      if (orderGroupFullyDeliveredAndPaid(activeLines)) return 'Completado';
    }
    final logistic =
        orderLogisticStatusLabelCompact(activeLines, role: viewerRole);
    if (logistic == 'Entrega parcial' ||
        logistic.startsWith('Entrega parcial') ||
        logistic == 'Cancelado' ||
        logistic == 'Anulado' ||
        logistic == 'Entregado' ||
        logistic == 'En curso' ||
        logistic == 'Seguimiento por revisar') {
      return logistic;
    }
    if (activeLines.any((l) => l.status != activeLines.first.status)) {
      return logistic;
    }
    if (awaitingConfirmation && viewerRole == AppHomeRole.aliado) {
      return OrderVocab.aliadoEsperandoB2b;
    }
    return orderStatusLabel(activeLines.first.status);
  }

  Color statusColor(BuildContext context) => OrderListColors.of(context)
      .statusForeground(_preferredStatusColor(context));

  Color _preferredStatusColor(BuildContext context) {
    if (needsAttention) return Theme.of(context).colorScheme.error;
    final logistic = orderLogisticSummary(activeLines);
    if (logistic.isFullyCancelled) {
      return OrderListColors.of(context).secondary;
    }
    if (logistic.label == 'Entregado') {
      return Theme.of(context).brightness == Brightness.dark
          ? Colors.green.shade300
          : Color.lerp(AppColors.successGreen, AppColors.black, .06)!;
    }
    if (logistic.hasStageDiscrepancy ||
        logistic.isPartialDelivery ||
        logistic.label == 'En curso' ||
        logistic.label == 'Por confirmar' ||
        activeLines.every((l) => l.status == TransactionRequestStatus.pendiente)) {
      return Theme.of(context).brightness == Brightness.dark
          ? AppColors.warningAmberOnDark
          : AppColors.warningAmber;
    }
    return OrderListColors.of(context).accent;
  }

  int? get shippingPhase {
    if (needsAttention || activeLines.any((l) => l.status != activeLines.first.status)) {
      return null;
    }
    final phase = orderShippingPhase(activeLines.first.status);
    return phase < 0 ? null : phase;
  }

  IconData get statusIcon {
    if (needsAttention) return Icons.info_outline;
    if (activeLines.any((l) => l.status != activeLines.first.status)) {
      return Icons.swap_horiz;
    }
    return switch (activeLines.first.status) {
      TransactionRequestStatus.pendiente => Icons.schedule_outlined,
      TransactionRequestStatus.rechazado => Icons.block_outlined,
      TransactionRequestStatus.entregado => Icons.check_circle_outline,
      TransactionRequestStatus.enTransito ||
      TransactionRequestStatus.enviado =>
        Icons.local_shipping_outlined,
      _ => Icons.inventory_2_outlined,
    };
  }
}

int orderShippingPhase(String status) => switch (status) {
      TransactionRequestStatus.pendiente => 0,
      TransactionRequestStatus.aprobadoAdmin ||
      TransactionRequestStatus.enPreparacion ||
      TransactionRequestStatus.pedidoListo =>
        1,
      TransactionRequestStatus.enTransito ||
      TransactionRequestStatus.enviado =>
        2,
      TransactionRequestStatus.entregado => 3,
      _ => -1,
    };
