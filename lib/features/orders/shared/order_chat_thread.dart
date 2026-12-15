import 'package:motolink_pro_app/features/orders/shared/order_chat_access.dart';
import 'package:motolink_pro_app/features/orders/shared/aliado_order_grouping.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';

/// Filtro de la bandeja de hilos de pedido.
enum OrderChatInboxFilter {
  all,
  active,
  closed,
  unread,
}

/// Un hilo de chat = líneas de un mismo carrito con el mismo importador.
class OrderChatThread {
  const OrderChatThread({
    required this.primaryRequestId,
    required this.requestIds,
    required this.title,
    required this.counterpartName,
    required this.status,
    required this.statusLabel,
    required this.canReply,
    this.inDeliveryGrace = false,
    this.updatedAt,
    this.productSku,
    this.aliadoName,
    this.importerName,
    this.lines = const [],
  });

  final String primaryRequestId;
  final List<String> requestIds;
  final String title;
  final String counterpartName;
  final String status;
  final String statusLabel;
  final bool canReply;

  /// Pedido recibido y todavía dentro de los 7 días de observaciones.
  final bool inDeliveryGrace;
  final DateTime? updatedAt;
  final String? productSku;
  final String? aliadoName;
  final String? importerName;
  final List<TransactionRequestModel> lines;

  String get reference {
    final checkout = lines.isEmpty ? null : lines.first.checkoutGroupId?.trim();
    final value =
        checkout == null || checkout.isEmpty ? primaryRequestId : checkout;
    return '#${value.substring(0, value.length < 8 ? value.length : 8).toUpperCase()}';
  }

  String get searchBlob {
    final parts = <String>[
      title,
      reference,
      counterpartName,
      statusLabel,
      status,
      if (productSku != null) productSku!,
      if (aliadoName != null) aliadoName!,
      if (importerName != null) importerName!,
    ];
    return parts.join(' ').toLowerCase();
  }
}

List<OrderChatThread> orderChatThreadsFromOrders(
  List<TransactionRequestModel> orders, {
  required AppHomeRole role,
}) {
  if (orders.isEmpty) return const [];
  final out = <OrderChatThread>[];
  for (final cart in groupAliadoOrdersByCheckout(orders)) {
    final chunks = groupCheckoutLinesByImportador(cart);
    final groups =
        chunks.isEmpty ? <List<TransactionRequestModel>>[cart] : chunks;
    for (final lines in groups) {
      if (lines.isEmpty) continue;
      out.add(_threadFromLines(lines, role: role));
    }
  }
  return out;
}

OrderChatThread _threadFromLines(
  List<TransactionRequestModel> lines, {
  required AppHomeRole role,
}) {
  final primary = lines.first;
  final names = lines
      .map((l) => l.productName?.trim())
      .whereType<String>()
      .where((s) => s.isNotEmpty)
      .toList();
  final title = _chatProductTitle(names);

  final importerOperational =
      primary.operationalSupplierName.trim();
  final importerPublic = primary.displaySupplierName.trim();
  final aliado = (primary.aliadoBusinessName ?? '').trim();
  final counterpart = switch (role) {
    AppHomeRole.aliado =>
      importerPublic.isNotEmpty ? importerPublic : 'Almacén',
    AppHomeRole.importador => aliado.isNotEmpty ? aliado : 'Tienda minorista',
    AppHomeRole.administrador => () {
        final joined = [
          if (aliado.isNotEmpty) aliado,
          if (importerOperational.isNotEmpty) importerOperational,
        ].join(' · ');
        return joined.isEmpty ? 'Pedido' : joined;
      }(),
  };

  final statuses = lines.map((l) => l.status).toSet();
  final status = statuses.length == 1 ? statuses.first : primary.status;
  final statusLabel = statuses.length == 1
      ? TransactionRequestStatus.labelEs(status)
      : 'Varios estados';

  DateTime? latest;
  for (final l in lines) {
    final t = l.updatedAt ?? l.createdAt;
    if (t == null) continue;
    if (latest == null || t.isAfter(latest)) latest = t;
  }

  final sku = lines
      .map((l) => l.productSku?.trim())
      .whereType<String>()
      .where((s) => s.isNotEmpty)
      .join(' ');

  return OrderChatThread(
    primaryRequestId: primary.id,
    requestIds: lines.map((l) => l.id).toList(growable: false),
    title: title,
    counterpartName: counterpart,
    status: status,
    statusLabel: statusLabel,
    canReply: orderLinesAllowChatReply(lines),
    inDeliveryGrace: orderLinesChatDeliveryGrace(lines),
    updatedAt: latest,
    productSku: sku.isEmpty ? null : sku,
    aliadoName: aliado.isEmpty ? null : aliado,
    importerName: role == AppHomeRole.aliado
        ? (importerPublic.isEmpty ? null : importerPublic)
        : (importerOperational.isEmpty ? null : importerOperational),
    lines: lines,
  );
}

String _chatProductTitle(List<String> names) {
  final unique = <String>[];
  for (final name in names) {
    if (!unique.contains(name)) unique.add(name);
  }
  if (unique.isEmpty) return 'Pedido';
  if (unique.length == 1) return unique.first;
  if (unique.length == 2) return '${unique[0]} · ${unique[1]}';
  return '${unique[0]} · ${unique[1]} y ${unique.length - 2} más';
}

bool chatActivityInRange({
  required DateTime? at,
  DateTime? from,
  DateTime? to,
}) {
  if (from == null && to == null) return true;
  if (at == null) return false;
  final local = at.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  if (from != null) {
    final start = DateTime(from.year, from.month, from.day);
    if (day.isBefore(start)) return false;
  }
  if (to != null) {
    final end = DateTime(to.year, to.month, to.day);
    if (day.isAfter(end)) return false;
  }
  return true;
}

List<OrderChatThread> filterOrderChatThreads({
  required List<OrderChatThread> threads,
  required String query,
  required OrderChatInboxFilter filter,
  required int Function(List<String> ids) unreadFor,
  DateTime? Function(OrderChatThread)? activityFor,
}) {
  final q = query.trim().toLowerCase();
  var out = threads.where((t) {
    if (q.isNotEmpty && !t.searchBlob.contains(q)) return false;
    switch (filter) {
      case OrderChatInboxFilter.all:
        return true;
      case OrderChatInboxFilter.active:
        return t.canReply;
      case OrderChatInboxFilter.closed:
        return !t.canReply;
      case OrderChatInboxFilter.unread:
        return unreadFor(t.requestIds) > 0;
    }
  }).toList();

  out.sort((a, b) {
    final ua = unreadFor(a.requestIds);
    final ub = unreadFor(b.requestIds);
    if (ua > 0 && ub == 0) return -1;
    if (ua == 0 && ub > 0) return 1;
    final ta = activityFor == null ? a.updatedAt : activityFor(a);
    final tb = activityFor == null ? b.updatedAt : activityFor(b);
    if (ta == null && tb == null) return 0;
    if (ta == null) return 1;
    if (tb == null) return -1;
    return tb.compareTo(ta);
  });
  return out;
}

Future<List<TransactionRequestModel>> fetchOrdersForChatInbox(
  AppHomeRole role,
) {
  switch (role) {
    case AppHomeRole.aliado:
      return SupabaseService.fetchMyPedidosActivosYCerradosForAliado();
    case AppHomeRole.importador:
      return SupabaseService.fetchUnifiedTransactionRequestsForImporter();
    case AppHomeRole.administrador:
      return SupabaseService.fetchUnifiedTransactionRequestsForAdmin();
  }
}
