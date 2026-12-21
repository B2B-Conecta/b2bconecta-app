
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/core/notifications/in_app_notification_model.dart';
import 'package:motolink_pro_app/features/catalog/catalog_seller_identity.dart';

class NotificationsService {
  NotificationsService._();

  static const _notificationsSelect =
      'id, user_id, title, body, type, is_read, related_id, channel_audience, created_at';

  /// Notificaciones in-app del usuario actual (más recientes primero).
  static Future<List<InAppNotificationModel>> fetchMyNotifications({
    int limit = 100,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return const [];

    final response = await SupabaseAccess.client
        .from('notifications')
        .select(_notificationsSelect)
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(limit);

    final list = response as List<dynamic>;
    return list
        .map((row) => InAppNotificationModel.fromJson(
              Map<String, dynamic>.from(row as Map),
            ))
        .toList();
  }

  /// Apertura autenticada. No cuenta el refresh de sesión ni un push silencioso.
  static Future<void> recordNotificationOpened(String notificationId) async {
    final id = notificationId.trim();
    if (id.isEmpty || SupabaseAccess.currentUserId == null) return;
    try {
      await SupabaseAccess.client.rpc(
        'record_notification_opened',
        params: {'p_notification': id},
      );
    } catch (error, stack) {
      debugPrint('record_notification_opened failed: $error\n$stack');
    }
  }

  /// Foco visible, uso, lectura o respuesta. Ignora heartbeats y refresh.
  static Future<void> noteMessageAttention(String kind) async {
    if (SupabaseAccess.currentUserId == null) return;
    try {
      await SupabaseAccess.client.rpc(
        'note_message_attention',
        params: {'p_kind': kind},
      );
    } catch (error, stack) {
      debugPrint('note_message_attention failed: $error\n$stack');
    }
  }

  /// Marca una notificación como leída.
  static Future<void> markNotificationAsRead(String notificationId) async {
    if (notificationId.trim().isEmpty) return;
    await SupabaseAccess.client
        .from('notifications')
        .update(<String, dynamic>{'is_read': true}).eq('id', notificationId);
  }

  /// Marca un lote de notificaciones del usuario actual como leídas.
  static Future<void> markNotificationsAsRead(
    List<String> notificationIds,
  ) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return;
    final ids = notificationIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return;
    await SupabaseAccess.client
        .from('notifications')
        .update(<String, dynamic>{'is_read': true})
        .eq('user_id', uid)
        .eq('is_read', false)
        .inFilter('id', ids);
  }

  /// Admin: devuelve los IDs de notificaciones cuya tarea vinculada sigue
  /// pendiente según estado real persistido en BD.
  static Future<Set<String>> fetchAdminPendingActionNotificationIds(
    List<String> notificationIds,
  ) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return const <String>{};
    final ids = notificationIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return const <String>{};
    final res = await SupabaseAccess.client.rpc(
      'admin_pending_action_notification_ids',
      params: <String, dynamic>{'p_notification_ids': ids},
    );
    if (res is! List) return const <String>{};
    return res
        .map((e) => e?.toString().trim() ?? '')
        .where((e) => e.isNotEmpty)
        .toSet();
  }

  /// Marca todas las notificaciones del usuario actual como leídas.
  static Future<void> markAllNotificationsAsRead() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return;
    await SupabaseAccess.client
        .from('notifications')
        .update(<String, dynamic>{'is_read': true})
        .eq('user_id', uid)
        .eq('is_read', false);
  }

  /// Marca como leídas las notificaciones de chat/pedido con [related_id] = id de pedido.
  /// Si [audience] se indica (`admin_aliado` | `admin_importador`), solo marca las de ese canal
  /// para no limpiar no leídos del canal opuesto en el mismo pedido.
  static Future<void> markNotificationsReadForRelatedOrder(
    String transactionRequestId, {
    String? audience,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    final rid = transactionRequestId.trim();
    if (uid == null || rid.isEmpty) return;
    final channel = audience?.trim();
    var query = SupabaseAccess.client
        .from('notifications')
        .update(<String, dynamic>{'is_read': true})
        .eq('user_id', uid)
        .eq('related_id', rid)
        .eq('is_read', false);
    if (channel != null && channel.isNotEmpty) {
      query = query.eq('type', 'mensaje').eq('channel_audience', channel);
    }
    await query;
  }

  /// Elimina notificaciones antiguas del usuario actual.
  /// Por defecto borra solo leídas con más de [olderThanDays] días.
  static Future<void> deleteOldNotifications({
    int olderThanDays = 30,
    bool onlyRead = true,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return;
    final days = olderThanDays < 1 ? 1 : olderThanDays;
    final cutoff =
        DateTime.now().toUtc().subtract(Duration(days: days)).toIso8601String();

    dynamic q = SupabaseAccess.client
        .from('notifications')
        .delete()
        .eq('user_id', uid)
        .lt('created_at', cutoff);

    if (onlyRead) {
      q = q.eq('is_read', true);
    }
    await q;
  }

  /// Elimina notificaciones puntuales del usuario actual.
  static Future<void> deleteNotificationsByIds(
      List<String> notificationIds) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return;
    final ids = notificationIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return;
    await SupabaseAccess.client
        .from('notifications')
        .delete()
        .eq('user_id', uid)
        .inFilter('id', ids);
  }

  /// Elimina las notificaciones del usuario cuyo tipo está en [types].
  static Future<void> deleteMyNotificationsByTypes(List<String> types) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return;
    final wanted = types
        .map((type) => type.trim())
        .where((type) => type.isNotEmpty)
        .toSet()
        .toList();
    if (wanted.isEmpty) return;
    await SupabaseAccess.client
        .from('notifications')
        .delete()
        .eq('user_id', uid)
        .inFilter('type', wanted);
  }

  /// Elimina todas las notificaciones del usuario actual.
  static Future<void> deleteAllMyNotifications() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return;
    await SupabaseAccess.client
        .from('notifications')
        .delete()
        .eq('user_id', uid);
  }

  /// Ficha de pedido por ID (respeta RLS del usuario actual).
  static Future<Map<String, NotificationOrderSummary>>
      fetchNotificationOrderSummariesByRequestIds(
    List<String> requestIds,
  ) async {
    final ids = requestIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return const {};

    const selectCols =
        'id, importador_id, '
        'aliado:profiles!transaction_requests_aliado_id_fkey(business_name), '
        'importador:profiles!transaction_requests_importador_id_fkey(business_name, estado)';
    final currentUid = SupabaseAccess.currentUserId;
    final rows = await SupabaseAccess.client
        .from('transaction_requests')
        .select(selectCols)
        .inFilter('id', ids);
    final list = rows as List<dynamic>;
    final out = <String, NotificationOrderSummary>{};
    for (final row in list) {
      final m = Map<String, dynamic>.from(row as Map);
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final isViewerImporter = currentUid != null &&
          m['importador_id']?.toString().trim() == currentUid;
      final prod = m['products'];
      final ali = m['aliado'];
      String? productName;
      String? aliadoBusinessName;
      if (prod is Map) {
        productName = prod['name']?.toString().trim();
      }
      if (productName == null || productName.isEmpty) {
        if (isViewerImporter) {
          productName = 'Pedido · B2B Conecta';
        } else {
          final imp = m['importador'];
          if (imp is Map) {
            // Cara minorista: nunca business_name comercial del mayorista.
            final warehouse = CatalogSellerIdentity.warehouseLabel(
              estado: imp['estado']?.toString(),
            );
            productName = 'Pedido · $warehouse';
          }
        }
      }
      // H-02: el Importador nunca recibe identidad comercial del Aliado.
      if (!isViewerImporter && ali is Map) {
        aliadoBusinessName = ali['business_name']?.toString().trim();
      }
      out[id] = NotificationOrderSummary(
        productName: (productName != null && productName.isNotEmpty)
            ? productName
            : null,
        aliadoBusinessName:
            (aliadoBusinessName != null && aliadoBusinessName.isNotEmpty)
                ? aliadoBusinessName
                : null,
      );
    }
    return out;
  }

  /// Realtime: escucha inserciones, lecturas y borrados de notificaciones del usuario.
  static RealtimeChannel subscribeToMyNotifications({
    required void Function(InAppNotificationModel notification) onInsert,
    void Function(InAppNotificationModel notification)? onUpdate,
    void Function(String notificationId)? onDelete,
  }) {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) {
      throw StateError('No hay sesión activa para escuchar notificaciones.');
    }
    final channel = SupabaseAccess.client.channel('notifications:user:$uid');
    final filter = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'user_id',
      value: uid,
    );
    channel
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'notifications',
        filter: filter,
        callback: (payload) {
          final m = Map<String, dynamic>.from(payload.newRecord);
          onInsert(InAppNotificationModel.fromJson(m));
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'notifications',
        filter: filter,
        callback: (payload) {
          if (onUpdate == null) return;
          final m = Map<String, dynamic>.from(payload.newRecord);
          onUpdate(InAppNotificationModel.fromJson(m));
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.delete,
        schema: 'public',
        table: 'notifications',
        filter: filter,
        callback: (payload) {
          if (onDelete == null) return;
          final id = payload.oldRecord['id']?.toString().trim() ?? '';
          if (id.isNotEmpty) onDelete(id);
        },
      );
    channel.subscribe();
    return channel;
  }

  static String get _pushPlatform {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'unknown';
    }
  }

  /// Registra token FCM del dispositivo actual.
  static Future<void> upsertDevicePushToken({required String token}) async {
    await SupabaseAccess.client.rpc(
      'upsert_device_push_token',
      params: <String, dynamic>{
        'p_token': token.trim(),
        'p_platform': _pushPlatform,
      },
    );
  }

  static Future<void> removeDevicePushToken({required String token}) async {
    await SupabaseAccess.client.rpc(
      'remove_device_push_token',
      params: <String, dynamic>{'p_token': token.trim()},
    );
  }

  static Future<void> upsertWebPushSubscription({
    required String endpoint,
    required String p256dh,
    required String auth,
    String? userAgent,
    String platform = 'unknown',
    String environment = 'unknown',
  }) async {
    await SupabaseAccess.client.rpc(
      'upsert_web_push_subscription',
      params: <String, dynamic>{
        'p_endpoint': endpoint.trim(),
        'p_p256dh': p256dh.trim(),
        'p_auth': auth.trim(),
        'p_user_agent': userAgent,
        'p_platform': platform,
        'p_environment': environment,
      },
    );
  }

  static Future<void> deactivateWebPushSubscription({
    required String endpoint,
  }) async {
    await SupabaseAccess.client.rpc(
      'deactivate_web_push_subscription',
      params: <String, dynamic>{'p_endpoint': endpoint.trim()},
    );
  }

  static Future<void> deactivateMyWebPushSubscriptions() async {
    await SupabaseAccess.client.rpc('deactivate_my_web_push_subscriptions');
  }

  static Future<void> requestMyWebPushTest() async {
    await SupabaseAccess.client.rpc('request_my_web_push_test');
  }
}

class NotificationOrderSummary {
  const NotificationOrderSummary({
    this.productName,
    this.aliadoBusinessName,
  });

  final String? productName;
  final String? aliadoBusinessName;
}
