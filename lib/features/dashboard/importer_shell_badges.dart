import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/core/notifications/notification_provider.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_nav_badge.dart';

/// Badge del rail importador / aliado: pedidos con acción pendiente.
enum ImporterShellBadgeKey { pedidos }

/// Contador en vivo de pedidos con acción pendiente (Realtime + sondeo).
class ImporterShellBadges extends ChangeNotifier {
  ImporterShellBadges({
    this.retailer = false,
    NotificationProvider? notifications,
  }) : _notifications = notifications {
    _notifications?.addListener(_onNotifications);
  }

  final bool retailer;
  final NotificationProvider? _notifications;
  bool _disposed = false;
  Timer? _poll;
  Timer? _debounce;
  RealtimeChannel? _channel;
  bool _started = false;

  int _pendingOrders = 0;

  int get pendingOrders => _pendingOrders;

  ShellNavBadge? badgeFor(Object? key) {
    if (key != ImporterShellBadgeKey.pedidos) return null;
    if (_pendingOrders <= 0) return null;
    return ShellNavBadge.count(_pendingOrders);
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _subscribe();
    _poll = Timer.periodic(const Duration(seconds: 45), (_) {
      unawaited(refresh());
    });
    await refresh();
  }

  void _subscribe() {
    if (_channel != null) return;
    final uid = SupabaseAccess.currentUserId;
    final role = retailer ? 'aliado' : 'importador';
    final channel = SupabaseAccess.client.channel('$role-shell-pedidos');
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'transaction_requests',
      filter: uid == null
          ? null
          : PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: '${role}_id',
              value: uid,
            ),
      callback: (_) => _scheduleRefresh(),
    );
    channel.subscribe();
    _channel = channel;
  }

  void _onNotifications() {
    if (_disposed) return;
    _scheduleRefresh();
  }

  void _scheduleRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      unawaited(refresh());
    });
  }

  Future<void> refresh() async {
    final int count;
    try {
      count = await OrdersService.countOrderBadge(retailer ? 'aliado' : 'importador');
    } catch (_) {
      return;
    }
    if (_disposed || count == _pendingOrders) return;
    _pendingOrders = count;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _notifications?.removeListener(_onNotifications);
    _poll?.cancel();
    _debounce?.cancel();
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      unawaited(SupabaseAccess.unsubscribeChannel(channel));
    }
    super.dispose();
  }
}
