import 'package:motolink_pro_app/core/data/supabase_access.dart';

class AdminOrderAlertRecipient {
  const AdminOrderAlertRecipient({
    required this.party,
    required this.outcome,
    this.userId,
    this.notificationId,
  });

  final String party;
  final String outcome;
  final String? userId;
  final String? notificationId;

  String get outcomeLabel => switch (outcome) {
        'encolado' => 'Aviso creado y push encolado',
        'aviso_sin_push' => 'Aviso creado, sin permiso de push',
        'preferencia' => 'Aviso creado, push apagado por el destinatario',
        'bloqueado' => 'Repetido en los últimos 30 minutos',
        'omitido' => 'Esa parte no está en el pedido',
        _ => outcome,
      };
}

class AdminOrderAlertResult {
  const AdminOrderAlertResult({
    required this.alertId,
    required this.repeated,
    required this.partial,
    required this.recipients,
    this.reason,
    this.body,
    this.audience,
    this.createdAt,
  });

  final String? alertId;
  final bool repeated;
  final bool partial;
  final List<AdminOrderAlertRecipient> recipients;
  final String? reason;
  final String? body;
  final String? audience;
  final DateTime? createdAt;

  factory AdminOrderAlertResult.fromJson(Map<String, dynamic> json) {
    final raw = json['recipients'];
    final recipients = raw is List
        ? raw
            .whereType<Map>()
            .map((row) => AdminOrderAlertRecipient(
                  party: row['party']?.toString() ?? '',
                  outcome: row['outcome']?.toString() ?? '',
                  userId: row['user_id']?.toString(),
                  notificationId: row['notification_id']?.toString(),
                ))
            .toList()
        : const <AdminOrderAlertRecipient>[];
    return AdminOrderAlertResult(
      alertId: json['alert_id']?.toString(),
      repeated: json['repeated'] == true,
      partial: json['partial'] == true,
      recipients: recipients,
      reason: json['reason']?.toString(),
      body: json['body']?.toString(),
      audience: json['audience']?.toString(),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
    );
  }
}

class AdminOrderAlertSwitches {
  const AdminOrderAlertSwitches({
    required this.manual,
    required this.reminders,
  });

  final bool manual;
  final bool reminders;
}

class AdminOrderAlertService {
  const AdminOrderAlertService();

  Future<AdminOrderAlertSwitches> switches() async {
    final rows = await SupabaseAccess.client
        .from('alert_mechanism_switches')
        .select('mechanism, enabled');
    var manual = false;
    var reminders = false;
    for (final row in rows as List<dynamic>) {
      final map = Map<String, dynamic>.from(row as Map);
      final enabled = map['enabled'] == true;
      if (map['mechanism'] == 'manual_order_alerts') manual = enabled;
      if (map['mechanism'] == 'message_reminders') reminders = enabled;
    }
    return AdminOrderAlertSwitches(manual: manual, reminders: reminders);
  }

  Future<void> setMechanism(String mechanism, bool enabled) {
    return SupabaseAccess.client.rpc('admin_set_alert_mechanism', params: {
      'p_mechanism': mechanism,
      'p_enabled': enabled,
    });
  }

  Future<List<AdminOrderAlertResult>> history(String orderId) async {
    final data = await SupabaseAccess.client.rpc(
      'admin_list_order_alerts',
      params: {'p_order': orderId},
    );
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((row) => AdminOrderAlertResult.fromJson(
              Map<String, dynamic>.from(row),
            ))
        .toList();
  }

  Future<AdminOrderAlertResult> send({
    required String orderId,
    required String audience,
    required String reason,
    required String body,
    required String idempotencyKey,
  }) async {
    final data = await SupabaseAccess.client.rpc(
      'admin_send_order_alert',
      params: {
        'p_order': orderId,
        'p_audience': audience,
        'p_reason': reason,
        'p_body': body,
        'p_idempotency': idempotencyKey,
      },
    );
    return AdminOrderAlertResult.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }
}
