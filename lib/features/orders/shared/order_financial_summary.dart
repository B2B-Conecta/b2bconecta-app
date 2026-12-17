import 'package:flutter/foundation.dart';
import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';

import 'order_logistic_summary.dart';
import 'transaction_request_model.dart';
import 'transaction_request_status.dart';

/// Estado derivado del cobro de B2B Conecta a la tienda minorista (Aliado).
enum OrderRetailerPaymentState {
  cancelled,
  approved,
  partialInReview,
  partialRejected,
  partialPending,
  inReview,
  rejected,
  moroso,
  pending,
}

@immutable
class OrderRetailerPaymentSummary {
  const OrderRetailerPaymentSummary({
    required this.state,
    required this.activeCount,
    required this.approvedCount,
    required this.inReviewCount,
    required this.rejectedCount,
    required this.pendingCount,
    required this.morosoCount,
    this.uniformMethod,
    this.latestApprovedAt,
    this.contraEntrega = false,
    this.anyDelivered = false,
  });

  final OrderRetailerPaymentState state;
  final int activeCount;
  final int approvedCount;
  final int inReviewCount;
  final int rejectedCount;
  final int pendingCount;
  final int morosoCount;
  final String? uniformMethod;
  final DateTime? latestApprovedAt;
  final bool contraEntrega;
  final bool anyDelivered;

  bool get isFullyApproved =>
      activeCount > 0 && state == OrderRetailerPaymentState.approved;

  bool get isMixed =>
      state == OrderRetailerPaymentState.partialInReview ||
      state == OrderRetailerPaymentState.partialRejected ||
      state == OrderRetailerPaymentState.partialPending;

  bool get hasPendingOrUnapproved =>
      activeCount > 0 && !isFullyApproved;

  /// Saldo por cobrar sin comprobante vigente en revisión ni rechazo vigente.
  bool get isPagoPendiente =>
      state == OrderRetailerPaymentState.pending ||
      state == OrderRetailerPaymentState.moroso ||
      state == OrderRetailerPaymentState.partialPending;

  /// Etiqueta corta para chips / columnas de tabla Admin.
  String get compactLabel => switch (state) {
        OrderRetailerPaymentState.cancelled => 'Cancelado',
        OrderRetailerPaymentState.approved => 'Pago confirmado',
        OrderRetailerPaymentState.partialInReview =>
          'Parcial · comprobante en revisión',
        OrderRetailerPaymentState.partialRejected =>
          'Parcial · comprobante rechazado',
        OrderRetailerPaymentState.partialPending => 'Pago pendiente parcial',
        OrderRetailerPaymentState.inReview => 'Comprobante en revisión',
        OrderRetailerPaymentState.rejected => 'Comprobante rechazado',
        OrderRetailerPaymentState.moroso => 'Pago pendiente',
        OrderRetailerPaymentState.pending =>
          contraEntrega && !anyDelivered
              ? 'Pendiente · contra entrega'
              : 'Pago pendiente',
      };

  /// Detalle legible para secciones de cobro e hitos en Admin.
  String get detailLabel => switch (state) {
        OrderRetailerPaymentState.cancelled => 'Pedido cancelado',
        OrderRetailerPaymentState.approved => 'Pago confirmado',
        OrderRetailerPaymentState.partialInReview =>
          'Parcial · $approvedCount/$activeCount confirmadas ($inReviewCount en revisión)',
        OrderRetailerPaymentState.partialRejected =>
          'Parcial · $approvedCount/$activeCount confirmadas ($rejectedCount rechazado)',
        OrderRetailerPaymentState.partialPending =>
          'Pago pendiente parcial · $approvedCount/$activeCount confirmadas',
        OrderRetailerPaymentState.inReview => 'Comprobante en revisión',
        OrderRetailerPaymentState.rejected => 'Comprobante rechazado',
        OrderRetailerPaymentState.moroso => 'Pago pendiente',
        OrderRetailerPaymentState.pending =>
          contraEntrega && !anyDelivered
              ? 'Pendiente · contra entrega'
              : 'Pago pendiente',
      };
}

/// Clave estable de una operación de cobro Aliado → B2B (no usa SKU ni índice).
String retailerPaymentOperationKey(TransactionRequestModel line) {
  final path = line.comprobantePagoStoragePath?.trim() ?? '';
  if (path.isNotEmpty) return 'path:$path';
  final submission =
      line.pagoDeclaracion['submission_id']?.toString().trim() ?? '';
  if (submission.isNotEmpty) return 'sub:$submission';
  final pe = line.pagoEstadoRevisionEfectivo;
  final metodo = line.pagoMetodo?.trim() ?? '';
  return 'state:$pe|method:$metodo';
}

/// Ancla + hermanas de cada operación de pago real (para un solo bloque UI).
List<(TransactionRequestModel anchor, List<TransactionRequestModel> siblings)>
    groupRetailerPaymentOperations(List<TransactionRequestModel> lines) {
  final eligible = lines
      .where((l) =>
          l.status != TransactionRequestStatus.rechazado &&
          (l.hasFacturaB2bParaMinorista ||
              l.hasComprobantePago ||
              l.esPagoContraEntrega))
      .toList(growable: false);
  if (eligible.isEmpty) return const [];

  final byKey = <String, List<TransactionRequestModel>>{};
  for (final line in eligible) {
    byKey
        .putIfAbsent(retailerPaymentOperationKey(line), () => [])
        .add(line);
  }

  final groups = <(TransactionRequestModel, List<TransactionRequestModel>)>[];
  for (final siblings in byKey.values) {
    siblings.sort((a, b) => a.id.compareTo(b.id));
    final anchor = siblings.firstWhere(
      (l) => l.hasComprobantePago,
      orElse: () => siblings.first,
    );
    groups.add((anchor, List<TransactionRequestModel>.unmodifiable(siblings)));
  }
  groups.sort((a, b) => a.$1.id.compareTo(b.$1.id));
  return groups;
}

/// Estado derivado del pago de B2B Conecta al proveedor (Importador).
enum OrderSupplierPaymentState {
  cancelled,
  receivedBySupplier,
  differenceReported,
  partialConfirmed,
  confirmedPendingReview,
  invoiceReceived,
  missingInvoice,
}

@immutable
class OrderSupplierPaymentSummary {
  const OrderSupplierPaymentSummary({
    required this.state,
    required this.activeCount,
    required this.confirmedCount,
    required this.receivedCount,
    required this.differenceCount,
    required this.invoiceCount,
    this.latestConfirmedAt,
  });

  final OrderSupplierPaymentState state;
  final int activeCount;
  final int confirmedCount;
  final int receivedCount;
  final int differenceCount;
  final int invoiceCount;
  final DateTime? latestConfirmedAt;

  bool get isFullyConfirmed =>
      activeCount > 0 && confirmedCount == activeCount;

  bool get isFullyReceived =>
      activeCount > 0 &&
      state == OrderSupplierPaymentState.receivedBySupplier;

  String get badgeLabel => switch (state) {
        OrderSupplierPaymentState.cancelled => 'Cancelado',
        OrderSupplierPaymentState.receivedBySupplier => 'Pago confirmado',
        OrderSupplierPaymentState.differenceReported => 'Comprobante rechazado',
        OrderSupplierPaymentState.partialConfirmed =>
          'Pago parcial ($confirmedCount/$activeCount)',
        OrderSupplierPaymentState.confirmedPendingReview =>
          'Pendiente revisión',
        OrderSupplierPaymentState.invoiceReceived => 'Factura recibida',
        OrderSupplierPaymentState.missingInvoice => 'Sin factura mayorista',
      };

  String get milestoneDetail => switch (state) {
        OrderSupplierPaymentState.cancelled => 'Cancelado',
        OrderSupplierPaymentState.receivedBySupplier =>
          'Confirmado y recibido',
        OrderSupplierPaymentState.differenceReported =>
          'Comprobante rechazado',
        OrderSupplierPaymentState.partialConfirmed =>
          'Parcial ($confirmedCount/$activeCount confirmadas)',
        OrderSupplierPaymentState.confirmedPendingReview => 'Confirmado',
        OrderSupplierPaymentState.invoiceReceived => 'Pendiente',
        OrderSupplierPaymentState.missingInvoice => 'Pendiente',
      };
}

/// Estado derivado de la factura oficial B2B → tienda minorista.
enum OrderB2bInvoiceState {
  cancelled,
  ambiguousHistoric,
  released,
  partialReleased,
  readyToRelease,
  missingFile,
}

@immutable
class OrderB2bInvoiceSummary {
  const OrderB2bInvoiceSummary({
    required this.state,
    required this.activeCount,
    required this.releasedCount,
    required this.fileCount,
    this.latestReleasedAt,
    this.fileAnchor,
  });

  final OrderB2bInvoiceState state;
  final int activeCount;
  final int releasedCount;
  final int fileCount;
  final DateTime? latestReleasedAt;
  final TransactionRequestModel? fileAnchor;

  bool get isFullyReleased =>
      activeCount > 0 && state == OrderB2bInvoiceState.released;

  bool get canRelease =>
      state == OrderB2bInvoiceState.readyToRelease ||
      state == OrderB2bInvoiceState.partialReleased;

  String get badgeLabel => switch (state) {
        OrderB2bInvoiceState.cancelled => 'Pedido cancelado',
        OrderB2bInvoiceState.ambiguousHistoric => 'Histórico ambiguo',
        OrderB2bInvoiceState.released => 'Liberada',
        OrderB2bInvoiceState.partialReleased =>
          'Liberada parcial ($releasedCount/$activeCount)',
        OrderB2bInvoiceState.readyToRelease => 'Lista para liberar',
        OrderB2bInvoiceState.missingFile => 'Falta factura de B2B',
      };
}

OrderRetailerPaymentSummary orderRetailerPaymentSummary(
  List<TransactionRequestModel> lines,
) {
  final active = lines
      .where((l) => l.status != TransactionRequestStatus.rechazado)
      .toList(growable: false);
  if (active.isEmpty) {
    return const OrderRetailerPaymentSummary(
      state: OrderRetailerPaymentState.cancelled,
      activeCount: 0,
      approvedCount: 0,
      inReviewCount: 0,
      rejectedCount: 0,
      pendingCount: 0,
      morosoCount: 0,
    );
  }

  var approved = 0;
  var inReview = 0;
  var rejected = 0;
  var pending = 0;
  var moroso = 0;
  var deliveredUnpaidNoReview = 0;
  DateTime? latestApproved;
  final methods = <String>{};
  var contraCount = 0;
  var deliveredCount = 0;

  for (final l in active) {
    final m = l.pagoMetodo?.trim();
    if (m != null && m.isNotEmpty) methods.add(m);
    if (l.esPagoContraEntrega) contraCount++;
    if (l.status == TransactionRequestStatus.entregado) deliveredCount++;
    final pe = l.pagoEstadoRevisionEfectivo;
    switch (pe) {
      case PagoRevisionEstado.aprobado:
        approved++;
        final at = l.pagoAprobadoAt;
        if (at != null &&
            (latestApproved == null || at.isAfter(latestApproved))) {
          latestApproved = at;
        }
      case PagoRevisionEstado.enRevision:
        inReview++;
      case PagoRevisionEstado.rechazado:
        rejected++;
      default:
        pending++;
        if (l.esPedidoMoroso) {
          moroso++;
          deliveredUnpaidNoReview++;
        }
    }
  }

  final uniformMethod = methods.length == 1 ? methods.single : null;
  final total = active.length;
  final OrderRetailerPaymentState state;
  if (approved == total) {
    state = OrderRetailerPaymentState.approved;
  } else if (approved > 0) {
    if (inReview > 0) {
      state = OrderRetailerPaymentState.partialInReview;
    } else if (rejected > 0) {
      state = OrderRetailerPaymentState.partialRejected;
    } else {
      state = OrderRetailerPaymentState.partialPending;
    }
  } else if (inReview > 0) {
    state = OrderRetailerPaymentState.inReview;
  } else if (rejected > 0) {
    state = OrderRetailerPaymentState.rejected;
  } else if (deliveredUnpaidNoReview > 0) {
    state = OrderRetailerPaymentState.moroso;
  } else {
    state = OrderRetailerPaymentState.pending;
  }

  return OrderRetailerPaymentSummary(
    state: state,
    activeCount: total,
    approvedCount: approved,
    inReviewCount: inReview,
    rejectedCount: rejected,
    pendingCount: pending,
    morosoCount: moroso,
    uniformMethod: uniformMethod,
    latestApprovedAt: latestApproved,
    contraEntrega: contraCount == total,
    anyDelivered: deliveredCount > 0,
  );
}

OrderSupplierPaymentSummary orderSupplierPaymentSummary(
  List<TransactionRequestModel> lines,
) {
  final active = lines
      .where((l) => l.status != TransactionRequestStatus.rechazado)
      .toList(growable: false);
  if (active.isEmpty) {
    return const OrderSupplierPaymentSummary(
      state: OrderSupplierPaymentState.cancelled,
      activeCount: 0,
      confirmedCount: 0,
      receivedCount: 0,
      differenceCount: 0,
      invoiceCount: 0,
    );
  }

  var confirmed = 0;
  var received = 0;
  var diff = 0;
  var invoices = 0;
  DateTime? latestConfirmed;

  for (final l in active) {
    if (l.hasProveedorFactura) invoices++;
    if (l.proveedorPagoDiferenciaReportada) diff++;
    if (l.proveedorPagoRecibidoPorMayorista) received++;
    if (l.proveedorPagoConfirmado) {
      confirmed++;
      final at = l.proveedorPagoConfirmadoAt;
      if (at != null &&
          (latestConfirmed == null || at.isAfter(latestConfirmed))) {
        latestConfirmed = at;
      }
    }
  }

  final total = active.length;
  final OrderSupplierPaymentState state;
  if (diff > 0) {
    state = OrderSupplierPaymentState.differenceReported;
  } else if (received == total) {
    state = OrderSupplierPaymentState.receivedBySupplier;
  } else if (confirmed == total) {
    state = OrderSupplierPaymentState.confirmedPendingReview;
  } else if (confirmed > 0) {
    state = OrderSupplierPaymentState.partialConfirmed;
  } else if (invoices > 0) {
    state = OrderSupplierPaymentState.invoiceReceived;
  } else {
    state = OrderSupplierPaymentState.missingInvoice;
  }

  return OrderSupplierPaymentSummary(
    state: state,
    activeCount: total,
    confirmedCount: confirmed,
    receivedCount: received,
    differenceCount: diff,
    invoiceCount: invoices,
    latestConfirmedAt: latestConfirmed,
  );
}

OrderB2bInvoiceSummary orderB2bInvoiceSummary(
  List<TransactionRequestModel> lines,
) {
  final active = lines
      .where((l) => l.status != TransactionRequestStatus.rechazado)
      .toList(growable: false);
  if (active.isEmpty) {
    return const OrderB2bInvoiceSummary(
      state: OrderB2bInvoiceState.cancelled,
      activeCount: 0,
      releasedCount: 0,
      fileCount: 0,
    );
  }

  if (active.any((l) => l.facturaB2bLiberacionAmbiguoHistorico)) {
    return OrderB2bInvoiceSummary(
      state: OrderB2bInvoiceState.ambiguousHistoric,
      activeCount: active.length,
      releasedCount: 0,
      fileCount: active.where((l) => l.hasFacturaB2bArchivo).length,
      fileAnchor:
          active.where((l) => l.hasFacturaB2bArchivo).firstOrNull ?? active.first,
    );
  }

  var released = 0;
  var files = 0;
  DateTime? latestReleased;
  TransactionRequestModel? fileAnchor;

  for (final l in active) {
    if (l.hasFacturaB2bArchivo) {
      files++;
      fileAnchor ??= l;
    }
    if (l.hasFacturaB2bParaMinorista) {
      released++;
      final at = l.facturaB2bLiberadaAt;
      if (at != null &&
          (latestReleased == null || at.isAfter(latestReleased))) {
        latestReleased = at;
      }
    }
  }

  final total = active.length;
  final OrderB2bInvoiceState state;
  if (released == total) {
    state = OrderB2bInvoiceState.released;
  } else if (released > 0) {
    state = OrderB2bInvoiceState.partialReleased;
  } else if (files > 0) {
    state = OrderB2bInvoiceState.readyToRelease;
  } else {
    state = OrderB2bInvoiceState.missingFile;
  }

  return OrderB2bInvoiceSummary(
    state: state,
    activeCount: total,
    releasedCount: released,
    fileCount: files,
    latestReleasedAt: latestReleased,
    fileAnchor: fileAnchor ?? active.first,
  );
}

/// True solo cuando TODO el grupo está entregado sin discrepancia y cobrado.
bool orderGroupFullyDeliveredAndPaid(List<TransactionRequestModel> lines) {
  if (lines.isEmpty) return false;
  return orderLogisticSummary(lines).isFullyDelivered &&
      orderRetailerPaymentSummary(lines).isFullyApproved;
}

/// True solo cuando TODO el grupo del importador está entregado y pagado por B2B.
bool orderGroupFullyDeliveredAndSupplierPaid(
  List<TransactionRequestModel> lines,
) {
  if (lines.isEmpty) return false;
  return orderLogisticSummary(lines).isFullyDelivered &&
      orderSupplierPaymentSummary(lines).isFullyConfirmed;
}
