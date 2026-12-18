import 'package:flutter/foundation.dart';

/// Señal local ligera para sincronizar al instante las fichas abiertas de
/// Pedidos / Factura y cobro cuando se acepta, rechaza o propone una reserva
/// desde cualquier superficie (chat embebido, flotante, móvil o bloque rápido).
abstract final class OrderReservationSync {
  static final ValueNotifier<int> _notifier = ValueNotifier<int>(0);

  static ValueListenable<int> get listenable => _notifier;

  static void notifyChanged() {
    _notifier.value = _notifier.value + 1;
  }
}

/// Estado persistido de una propuesta de reserva (Admin ↔ Importador).
abstract final class OrderReservationProposalStatus {
  static const pendiente = 'pendiente';
  static const superseded = 'superseded';
  static const aceptada = 'aceptada';
  static const rechazada = 'rechazada';

  static String labelEs(String? raw) {
    return switch (raw?.trim().toLowerCase()) {
      pendiente => 'Pendiente de respuesta',
      superseded => 'Reemplazada',
      aceptada => 'Reserva aceptada',
      rechazada => 'Propuesta rechazada',
      _ => 'Sin propuesta',
    };
  }
}

/// Propuesta persistida de fecha de vencimiento de reserva por grupo de proveedor.
@immutable
class OrderReservationProposal {
  const OrderReservationProposal({
    required this.id,
    required this.anchorRequestId,
    required this.importadorId,
    required this.proposedDate,
    required this.expiresAt,
    required this.status,
    required this.proposedBy,
    this.checkoutGroupId,
    this.proposedAt,
    this.respondedBy,
    this.respondedAt,
    this.rejectionReason,
    this.messageId,
  });

  final String id;
  final String anchorRequestId;
  final String? checkoutGroupId;
  final String importadorId;

  /// Fecha calendario seleccionada por Admin (convención `America/Caracas`).
  final DateTime proposedDate;

  /// Vencimiento exacto (`23:59:59 America/Caracas` del día [proposedDate]).
  final DateTime expiresAt;

  /// `pendiente` | `superseded` | `aceptada` | `rechazada`.
  final String status;
  final String proposedBy;
  final DateTime? proposedAt;
  final String? respondedBy;
  final DateTime? respondedAt;
  final String? rejectionReason;
  final String? messageId;

  bool get isPending => status == OrderReservationProposalStatus.pendiente;
  bool get isSuperseded => status == OrderReservationProposalStatus.superseded;
  bool get isAccepted => status == OrderReservationProposalStatus.aceptada;
  bool get isRejected => status == OrderReservationProposalStatus.rechazada;

  bool isExpiredAt(DateTime now) => expiresAt.toUtc().isBefore(now.toUtc());

  bool get isExpired => isExpiredAt(DateTime.now());

  /// Solo la propuesta vigente pendiente y no vencida es accionable.
  bool get isActionable => isPending && !isExpired;

  /// Fecha de reserva en formato `dd/MM/yyyy` sin desplazamiento por zona local.
  String get formattedDateEs {
    final d = proposedDate.day.toString().padLeft(2, '0');
    final m = proposedDate.month.toString().padLeft(2, '0');
    final y = proposedDate.year.toString().padLeft(4, '0');
    return '$d/$m/$y';
  }

  /// Formato ISO calendario `YYYY-MM-DD` para enviar al RPC `p_vence_fecha`.
  static String toIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Convierte una fecha calendario al cierre del día en `America/Caracas` (UTC-4).
  /// Paridad exacta con `((p_vence_fecha::timestamp + time '23:59:59') at time zone 'America/Caracas')`.
  static DateTime caracasEndOfDayUtc(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day, 23, 59, 59)
          .add(const Duration(hours: 4));

  /// Extrae la fecha calendario `America/Caracas` (UTC-4) desde un `timestamptz`.
  static DateTime caracasCalendarDateFromUtc(DateTime instant) {
    final ccs = instant.toUtc().subtract(const Duration(hours: 4));
    return DateTime(ccs.year, ccs.month, ccs.day);
  }

  /// Fecha calendario actual en `America/Caracas` (UTC-4).
  static DateTime todayCaracas([DateTime? now]) =>
      caracasCalendarDateFromUtc((now ?? DateTime.now()).toUtc());

  factory OrderReservationProposal.fromJson(Map<String, dynamic> json) {
    final rawDate = json['proposed_date']?.toString().trim() ?? '';
    final expiresAt = DateTime.tryParse(json['expires_at']?.toString() ?? '') ??
        DateTime.now().toUtc();
    DateTime proposedDate;
    final dateMatch = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(rawDate);
    if (dateMatch != null) {
      proposedDate = DateTime(
        int.parse(dateMatch.group(1)!),
        int.parse(dateMatch.group(2)!),
        int.parse(dateMatch.group(3)!),
      );
    } else {
      proposedDate = caracasCalendarDateFromUtc(expiresAt);
    }

    return OrderReservationProposal(
      id: json['id']?.toString().trim() ?? '',
      anchorRequestId: json['anchor_request_id']?.toString().trim() ?? '',
      checkoutGroupId: _nullableText(json['checkout_group_id']),
      importadorId: json['importador_id']?.toString().trim() ?? '',
      proposedDate: proposedDate,
      expiresAt: expiresAt,
      status: json['status']?.toString().trim().toLowerCase() ??
          OrderReservationProposalStatus.pendiente,
      proposedBy: json['proposed_by']?.toString().trim() ?? '',
      proposedAt: _parseDate(json['proposed_at']),
      respondedBy: _nullableText(json['responded_by']),
      respondedAt: _parseDate(json['responded_at']),
      rejectionReason: _nullableText(json['rejection_reason']),
      messageId: _nullableText(json['message_id']),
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

/// Referencia estructurada incrustada en un mensaje del chat privado `admin_importador`.
@immutable
class ParsedReservationProposalMessage {
  const ParsedReservationProposalMessage({
    required this.proposalId,
    required this.fallbackDateLabel,
  });

  final String proposalId;
  final String? fallbackDateLabel;
}

abstract final class OrderReservationProposalCodec {
  static final _tagRe = RegExp(
    r'\[reserva_propuesta:([0-9a-fA-F-]{8,64})\]',
  );
  static final _dateRe = RegExp(r'vence\s+(\d{2}/\d{2}/\d{4})');

  /// Detecta si un mensaje de `transaction_request_messages` corresponde a una tarjeta
  /// de propuesta de reserva.
  static ParsedReservationProposalMessage? parse(String body) {
    final m = _tagRe.firstMatch(body);
    if (m == null) return null;
    final id = m.group(1)?.trim() ?? '';
    if (id.isEmpty) return null;
    final dateMatch = _dateRe.firstMatch(body);
    return ParsedReservationProposalMessage(
      proposalId: id,
      fallbackDateLabel: dateMatch?.group(1),
    );
  }

  /// Texto limpio para vistas previas en bandeja de mensajes (sin marcador interno).
  static String cleanPreview(String body) =>
      body.replaceAll(_tagRe, '').replaceAll(RegExp(r'\s+'), ' ').trim();
}
