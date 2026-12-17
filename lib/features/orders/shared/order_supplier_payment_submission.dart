import 'package:flutter/foundation.dart';

/// Estado persistido de cada envío de comprobante B2B → proveedor.
abstract final class SupplierPaymentSubmissionStatus {
  static const pendiente = 'pendiente';
  static const superseded = 'superseded';
  static const confirmado = 'confirmado';
  static const rechazado = 'rechazado';

  static String labelEs(String? raw) {
    return switch (raw?.trim().toLowerCase()) {
      pendiente => 'Pendiente de confirmación',
      superseded => 'Reemplazado',
      confirmado => 'Recepción confirmada',
      rechazado => 'Comprobante rechazado',
      _ => 'Sin estado',
    };
  }
}

/// Envío persistido de comprobante B2B → proveedor (conserva evidencia histórica).
@immutable
class OrderSupplierPaymentSubmission {
  const OrderSupplierPaymentSubmission({
    required this.id,
    required this.anchorRequestId,
    required this.importadorId,
    required this.storagePath,
    required this.submittedBy,
    required this.status,
    this.checkoutGroupId,
    this.fileName,
    this.submittedAt,
    this.respondedBy,
    this.respondedAt,
    this.rejectionReason,
  });

  final String id;
  final String anchorRequestId;
  final String? checkoutGroupId;
  final String importadorId;
  final String storagePath;
  final String? fileName;
  final String submittedBy;
  final DateTime? submittedAt;

  /// `pendiente` | `superseded` | `confirmado` | `rechazado`.
  final String status;
  final String? respondedBy;
  final DateTime? respondedAt;
  final String? rejectionReason;

  bool get isPending => status == SupplierPaymentSubmissionStatus.pendiente;
  bool get isSuperseded => status == SupplierPaymentSubmissionStatus.superseded;
  bool get isConfirmed => status == SupplierPaymentSubmissionStatus.confirmado;
  bool get isRejected => status == SupplierPaymentSubmissionStatus.rechazado;

  String get displayFileName {
    final trimmed = fileName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    final parts = storagePath.split('/');
    return parts.isNotEmpty && parts.last.trim().isNotEmpty
        ? parts.last.trim()
        : 'Comprobante de pago';
  }

  factory OrderSupplierPaymentSubmission.fromJson(Map<String, dynamic> json) {
    return OrderSupplierPaymentSubmission(
      id: json['id']?.toString().trim() ?? '',
      anchorRequestId: json['anchor_request_id']?.toString().trim() ?? '',
      checkoutGroupId: _nullableText(json['checkout_group_id']),
      importadorId: json['importador_id']?.toString().trim() ?? '',
      storagePath: json['storage_path']?.toString().trim() ?? '',
      fileName: _nullableText(json['file_name']),
      submittedBy: json['submitted_by']?.toString().trim() ?? '',
      submittedAt: _parseDate(json['submitted_at']),
      status: json['status']?.toString().trim().toLowerCase() ??
          SupplierPaymentSubmissionStatus.pendiente,
      respondedBy: _nullableText(json['responded_by']),
      respondedAt: _parseDate(json['responded_at']),
      rejectionReason: _nullableText(json['rejection_reason']),
    );
  }

  static String? _nullableText(dynamic v) {
    final s = v?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  static DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString());
  }
}
