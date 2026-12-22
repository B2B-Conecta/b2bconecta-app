import '../../features/direct_admin/direct_admin_service.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'in_app_notification_model.dart';
import 'notifications_service.dart';
import 'notification_deep_link.dart';
import 'order_notification_section.dart';
import 'push_notification_service.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'kyc_notification_match.dart';
import 'importer_mediated_notification_copy.dart';
import 'retailer_notification_copy.dart';

class NotificationProvider extends ChangeNotifier {
  NotificationProvider({
    required this.homeRole,
  }) {
    active = this;
  }

  final AppHomeRole homeRole;

  final List<InAppNotificationModel> _items = <InAppNotificationModel>[];
  final Set<String> _pendingActionIds = <String>{};
  RealtimeChannel? _channel;
  bool _loading = false;
  bool _ready = false;
  bool _startFailed = false;
  bool _disposed = false;
  bool get startFailed => _startFailed;
  String? _error;

  /// Instancia del shell (badges de chat en Pedidos / modal).
  static NotificationProvider? active;

  /// Avisos exclusivos del módulo Comisiones (retirado de la UI).
  static bool isRetiredCommissionType(String type) {
    final t = type.trim().toLowerCase();
    return t == 'comision' || t.startsWith('comision_');
  }

  List<InAppNotificationModel> get items => List<InAppNotificationModel>.unmodifiable(
        _items.where((n) => !isRetiredCommissionType(n.type)),
      );
  bool get isLoading => _loading;
  bool get isReady => _ready;
  String? get error => _error;
  bool get supportsActionRequiredFilter =>
      homeRole == AppHomeRole.administrador;
  Set<String> get pendingActionIds =>
      Set<String>.unmodifiable(_pendingActionIds);
  bool isActionRequired(String notificationId) =>
      _pendingActionIds.contains(notificationId);
  int get pendingActionCount =>
      items.where((n) => _pendingActionIds.contains(n.id)).length;
  int get unreadCount =>
      items.where((n) => !n.isRead).length;

  bool get _maskSupplierIdentity => homeRole == AppHomeRole.aliado;
  bool get _maskRetailerIdentity => homeRole == AppHomeRole.importador;

  InAppNotificationModel _forDisplay(InAppNotificationModel n) {
    if (_maskSupplierIdentity) {
      final pair = RetailerNotificationCopy.sanitizePair(
        title: n.title,
        body: n.body,
        forRetailer: true,
      );
      if (pair.$1 == n.title && pair.$2 == n.body) return n;
      return n.copyWith(title: pair.$1, body: pair.$2);
    }
    if (_maskRetailerIdentity) {
      final pair = ImporterMediatedNotificationCopy.sanitizePair(
        title: n.title,
        body: n.body,
      );
      if (pair.$1 == n.title && pair.$2 == n.body) return n;
      return n.copyWith(title: pair.$1, body: pair.$2);
    }
    return n;
  }

  /// El recordatorio y la alerta manual no suman al badge de mensajes reales.
  static bool countsTowardMessageBadge(String type) {
    return const {'mensaje', 'mensaje_directo'}.contains(type.trim());
  }

  /// El contador de pedidos cuenta filas de pedido, no avisos.
  static bool countsTowardOrderBadge(String type) {
    return const <String>{}.contains(type.trim());
  }

  /// No leídos de pedidos y consultas directas.
  int _privateUnread = 0;
  int _privateGeneration = 0;
  Future<void> _refreshPrivateUnread() async {
    final generation = ++_privateGeneration;
    try {
      final count = await DirectAdminService.unread();
      if (generation == _privateGeneration) _privateUnread = count;
    } catch (_) {
      // The original inbox remains usable while the migration is rolling out.
    }
  }

  int get unreadChatCount => _privateUnread + _items.where((n) {
        return !n.isRead && countsTowardMessageBadge(n.type);
      }).length;

  /// No leídos del ciclo de vida de pedidos (cualquier etapa, no solo «Por gestionar»).
  int get unreadOrderNotificationCount => items
      .where((n) => !n.isRead && isOrderLifecycleNotificationType(n.type))
      .length;

  /// No leídos de reclamos de soporte (`type = soporte`).
  int get unreadSupportCount => _items.where((n) {
        return !n.isRead && n.type.trim() == 'soporte';
      }).length;

  /// No leídos de KYC / cuentas en revisión.
  int get unreadKycCount => _items.where((n) {
        if (n.isRead) return false;
        final t = n.type.trim();
        return t == 'kyc' ||
            t == 'kyc_pendiente' ||
            t == 'cuenta_revision' ||
            t.contains('kyc');
      }).length;

  int unreadMensajeCountFor(
    Iterable<String> relatedIds, {
    String? audience,
  }) {
    return unreadMensajeCount(
      items: _items,
      relatedIds: relatedIds,
      audience: audience,
    );
  }

  int unreadDirectChatCountFor(String threadId) => _items.where((n) =>
      !n.isRead && n.type.trim() == 'mensaje_directo' &&
      n.relatedId?.trim() == threadId).length;

  static int unreadMensajeCount({
    required Iterable<InAppNotificationModel> items,
    required Iterable<String> relatedIds,
    String? audience,
  }) {
    final ids = relatedIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (ids.isEmpty) return 0;
    final expectedAudience = audience?.trim();
    return items.where((n) {
      if (n.isRead || n.type.trim() != 'mensaje') return false;
      final rid = n.relatedId?.trim();
      if (rid == null || !ids.contains(rid)) return false;
      if (expectedAudience != null && expectedAudience.isNotEmpty) {
        return n.channelAudience?.trim() == expectedAudience;
      }
      return true;
    }).length;
  }

  int _pendingActionGeneration = 0;

  Future<void> _refreshPendingActions() async {
    if (!supportsActionRequiredFilter) {
      _pendingActionIds.clear();
      return;
    }
    final generation = ++_pendingActionGeneration;
    final ids = _items.map((n) => n.id).where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) {
      _pendingActionIds.clear();
      return;
    }
    try {
      final pending =
          await NotificationsService.fetchAdminPendingActionNotificationIds(ids);
      if (generation == _pendingActionGeneration) {
        _pendingActionIds
          ..clear()
          ..addAll(pending);
      }
    } catch (_) {
      // Mantiene la bandeja operativa si el RPC aún no está desplegado.
    }
  }

  Future<void> start() async {
    if (_ready || _loading || _disposed) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final list = await SupabaseService.fetchMyNotifications(limit: 120);
      _items
        ..clear()
        ..addAll(list.map(_forDisplay));
      await _refreshPrivateUnread();
      await _enrichOrderContext();
      if (_disposed) return;
      await _refreshPendingActions();
      _channel = SupabaseService.subscribeToMyNotifications(
        onInsert: _onRealtimeInsert,
        onUpdate: _onRealtimeUpdate,
        onDelete: _onRealtimeDelete,
      );
      _ready = true;
      _startFailed = false;
    } catch (e, st) {
      _startFailed = true;
      debugPrint('[NotificationProvider] start failed: $e\n$st');
      _error = 'No se pudieron cargar las notificaciones.';
    } finally {
      _loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> reload() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final list = await SupabaseService.fetchMyNotifications(limit: 120);
      _items
        ..clear()
        ..addAll(list.map(_forDisplay));
      await _refreshPrivateUnread();
      await _enrichOrderContext();
      await _refreshPendingActions();
    } catch (e, st) {
      debugPrint('[NotificationProvider] reload failed: $e\n$st');
      _error = 'No se pudieron actualizar las notificaciones.';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> markAsRead(String notificationId) async {
    if (notificationId.trim().isEmpty) return;
    final idx = _items.indexWhere((n) => n.id == notificationId);
    if (idx < 0 || _items[idx].isRead) return;
    _items[idx] = _items[idx].copyWith(isRead: true);
    notifyListeners();
    try {
      await SupabaseService.markNotificationAsRead(notificationId);
    } catch (_) {
      _items[idx] = _items[idx].copyWith(isRead: false);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> markSelectedAsRead(List<String> notificationIds) async {
    final ids = notificationIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (ids.isEmpty) return;
    final changedIndices = <int>[];
    for (var i = 0; i < _items.length; i++) {
      if (ids.contains(_items[i].id) && !_items[i].isRead) {
        _items[i] = _items[i].copyWith(isRead: true);
        changedIndices.add(i);
      }
    }
    if (changedIndices.isEmpty) return;
    notifyListeners();
    try {
      await NotificationsService.markNotificationsAsRead(ids.toList());
    } catch (_) {
      for (final idx in changedIndices) {
        if (idx < _items.length) {
          _items[idx] = _items[idx].copyWith(isRead: false);
        }
      }
      notifyListeners();
      rethrow;
    }
  }

  Future<void> markAllAsRead() async {
    final anyUnread = _items.any((n) => !n.isRead);
    if (!anyUnread) return;
    for (var i = 0; i < _items.length; i++) {
      if (!_items[i].isRead) {
        _items[i] = _items[i].copyWith(isRead: true);
      }
    }
    notifyListeners();
    try {
      await SupabaseService.markAllNotificationsAsRead();
    } catch (_) {
      await reload();
      rethrow;
    }
  }

  Future<void> deleteOldReadNotifications({int olderThanDays = 30}) async {
    await SupabaseService.deleteOldNotifications(
      olderThanDays: olderThanDays,
      onlyRead: true,
    );
    await reload();
  }

  Future<void> deleteNotification(String notificationId) async {
    final id = notificationId.trim();
    if (id.isEmpty) return;
    await SupabaseService.deleteNotificationsByIds([id]);
    _items.removeWhere((n) => n.id == id);
    _pendingActionIds.remove(id);
    notifyListeners();
  }

  Future<void> deleteNotifications(List<String> notificationIds) async {
    final ids = notificationIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return;
    await SupabaseService.deleteNotificationsByIds(ids);
    _items.removeWhere((n) => ids.contains(n.id));
    _pendingActionIds.removeAll(ids);
    notifyListeners();
  }

  static const messageNotificationTypes = <String>[
    'mensaje',
    'mensaje_directo',
    'admin_directo',
  ];

  Future<void> deleteMessageNotifications() async {
    await SupabaseService.deleteMyNotificationsByTypes(
      messageNotificationTypes,
    );
    final removed = _items
        .where((n) => messageNotificationTypes.contains(n.type.trim()))
        .map((n) => n.id)
        .toSet();
    _items.removeWhere((n) => removed.contains(n.id));
    _pendingActionIds.removeAll(removed);
    notifyListeners();
  }

  Future<void> deleteAllNotifications() async {
    await SupabaseService.deleteAllMyNotifications();
    _items.clear();
    _pendingActionIds.clear();
    notifyListeners();
  }

  Future<void> handleTap(InAppNotificationModel n) async {
    await markAsRead(n.id);
    await NotificationsService.recordNotificationOpened(n.id);
    navigateFromNotificationPayload(
      homeRole: homeRole,
      type: n.type,
      relatedId: n.relatedId,
      title: n.title,
      channelAudience: n.channelAudience,
    );
  }

  void _onRealtimeInsert(InAppNotificationModel n) async {
    if (n.type == 'admin_directo') {
      await _refreshPrivateUnread();
      if (!identical(active, this)) return;
    }
    final display = _forDisplay(n);
    final existingIdx = _items.indexWhere((e) => e.id == display.id);
    if (existingIdx >= 0) {
      _items[existingIdx] = display;
      notifyListeners();
      return;
    }
    _items.insert(0, display);
    _enrichOrderContext();
    _refreshPendingActions().then((_) {
      if (identical(active, this)) notifyListeners();
    });
    notifyListeners();
    final title = display.title.trim().isNotEmpty ? display.title : 'B2B Conecta';
    final body = display.body.trim().isNotEmpty ? display.body : title;
    final accessApproved = isAliadoAccessApprovedNotification(
      type: n.type,
      title: n.title,
    );
    PushNotificationService.instance.showLocalBanner(
      title: accessApproved ? 'Acceso validado' : title,
      body: body,
      type: n.type,
      relatedId: n.relatedId,
      notificationId: n.id,
    );
  }

  void _onRealtimeUpdate(InAppNotificationModel n) {
    final display = _forDisplay(n);
    final idx = _items.indexWhere((e) => e.id == display.id);
    if (idx < 0) {
      _items.insert(0, display);
    } else {
      final prev = _items[idx];
      _items[idx] = display.copyWith(
        productName: display.productName ?? prev.productName,
        aliadoBusinessName:
            display.aliadoBusinessName ?? prev.aliadoBusinessName,
      );
    }
    notifyListeners();
  }

  void _onRealtimeDelete(String notificationId) {
    final before = _items.length;
    _items.removeWhere((e) => e.id == notificationId);
    _pendingActionIds.remove(notificationId);
    if (_items.length != before) {
      notifyListeners();
    }
  }

  @visibleForTesting
  void seedForTesting({
    List<InAppNotificationModel>? items,
    Set<String>? pendingActionIds,
    String? error,
    bool loading = false,
  }) {
    if (items != null) {
      _items
        ..clear()
        ..addAll(items.map(_forDisplay));
    }
    if (pendingActionIds != null) {
      _pendingActionIds
        ..clear()
        ..addAll(pendingActionIds);
    }
    _error = error;
    _loading = loading;
    _ready = true;
    notifyListeners();
  }

  Future<void> _enrichOrderContext() async {
    final uuidRe = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    final ids = _items
        .map((n) => n.relatedId?.trim())
        .whereType<String>()
        .where((e) => e.isNotEmpty && uuidRe.hasMatch(e))
        .toSet()
        .toList();
    if (ids.isEmpty) return;
    final map = await SupabaseService.fetchNotificationOrderSummariesByRequestIds(ids);
    for (var i = 0; i < _items.length; i++) {
      final rid = _items[i].relatedId?.trim();
      if (rid == null || rid.isEmpty) continue;
      final s = map[rid];
      if (s == null) continue;
      _items[i] = _items[i].copyWith(
        productName: s.productName,
        aliadoBusinessName: s.aliadoBusinessName,
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (identical(active, this)) {
      active = null;
    }
    SupabaseService.unsubscribeChannel(_channel);
    _channel = null;
    super.dispose();
  }
}
