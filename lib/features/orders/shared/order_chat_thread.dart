import 'package:motolink_pro_app/features/orders/shared/order_chat_access.dart';
import 'package:motolink_pro_app/features/orders/shared/aliado_order_grouping.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_message_audience.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';

/// Pastilla de selección exclusiva en Centro de Mensajes para Admin.
enum AdminChatAudiencePill {
  minoristas,
  mayoristas;

  String get audience => this == AdminChatAudiencePill.minoristas
      ? OrderMessageAudience.adminAliado
      : OrderMessageAudience.adminImportador;

  String get directRole =>
      this == AdminChatAudiencePill.minoristas ? 'aliado' : 'importador';

  String get label =>
      this == AdminChatAudiencePill.minoristas ? 'Minoristas' : 'Mayoristas';

  static AdminChatAudiencePill? fromAudience(String? raw) {
    switch (raw?.trim()) {
      case OrderMessageAudience.adminImportador:
      case 'importador':
        return AdminChatAudiencePill.mayoristas;
      case OrderMessageAudience.adminAliado:
      case 'aliado':
        return AdminChatAudiencePill.minoristas;
      default:
        return null;
    }
  }
}

/// Destino exacto al abrir el Centro de Mensajes desde una notificación.
class OrderChatLaunchTarget {
  const OrderChatLaunchTarget({
    this.adminAudience,
    this.orderRequestId,
    this.directThreadId,
    this.unreadOnly = false,
  });

  final String? adminAudience;
  final String? orderRequestId;
  final String? directThreadId;
  final bool unreadOnly;

  AdminChatAudiencePill? get pill =>
      AdminChatAudiencePill.fromAudience(adminAudience);
}

String _stableOrderGroupKey(
  List<TransactionRequestModel> lines,
  String fallbackId,
) {
  for (final line in lines) {
    final cg = line.checkoutGroupId?.trim();
    if (cg != null && cg.isNotEmpty) return cg;
    final orig = line.originalCheckoutGroupId?.trim();
    if (orig != null && orig.isNotEmpty) return orig;
  }
  return fallbackId;
}

/// Resuelve el hilo Admin exacto de pedido para una notificación (`related_id` + `channel_audience`).
/// En pedidos con varios mayoristas, `orderRequestId` identifica la línea exacta del proveedor.
OrderChatThread? resolveAdminOrderThreadForNotification({
  required List<OrderChatThread> threads,
  required String orderRequestId,
  String? channelAudience,
}) {
  final rid = orderRequestId.trim();
  if (rid.isEmpty) return null;
  final aud = channelAudience?.trim();
  bool matchesOrder(OrderChatThread t) =>
      t.requestIds.contains(rid) ||
      _stableOrderGroupKey(t.lines, t.primaryRequestId) == rid;
  if (aud != null && aud.isNotEmpty) {
    for (final t in threads) {
      if (t.audience == aud && matchesOrder(t)) return t;
    }
  }
  for (final t in threads) {
    if (matchesOrder(t)) return t;
  }
  return null;
}

/// Agrupación por pedido para la bandeja de Admin (una fila por pedido con sus
/// hilos privados: 1 Minorista + 1 por cada Mayorista participante).
class AdminOrderChatRow {
  const AdminOrderChatRow({
    required this.orderKey,
    required this.retailerThread,
    required this.supplierThreads,
    this.hasRetailerThread = true,
  });

  /// Identificador estable del pedido (`checkout_group_id` o `primaryRequestId`).
  final String orderKey;

  /// Hilo privado Admin ↔ Minorista (`audience = admin_aliado`).
  /// Si [hasRetailerThread] es `false`, actúa solo como referencia de cabecera
  /// de pedido (metadatos comunes) y NO se incluye en [allThreads].
  final OrderChatThread retailerThread;

  /// Indica si el hilo Admin ↔ Minorista forma parte de esta vista (p. ej. no
  /// quitado en la bandeja activa, o quitado en el filtro «Quitadas»).
  final bool hasRetailerThread;

  /// Un hilo privado Admin ↔ Mayorista por proveedor (`audience = admin_importador`).
  final List<OrderChatThread> supplierThreads;

  bool get hasMultipleSuppliers => supplierThreads.length > 1;
  String get retailerPillLabel => 'Minorista';
  String get supplierPillLabel =>
      hasMultipleSuppliers ? 'Mayoristas' : 'Mayorista';

  List<String> get allRequestIds => <String>{
        if (hasRetailerThread) ...retailerThread.requestIds,
        for (final s in supplierThreads) ...s.requestIds,
      }.toList(growable: false);
  String get reference => retailerThread.reference;
  String get title => retailerThread.title;
  String get statusLabel => retailerThread.statusLabel;
  bool get canReply => allThreads.any((t) => t.canReply);
  DateTime? get updatedAt => retailerThread.updatedAt;
  List<TransactionRequestModel> get lines => retailerThread.lines;

  List<OrderChatThread> get allThreads => <OrderChatThread>[
        if (hasRetailerThread) retailerThread,
        ...supplierThreads,
      ];

  /// Título de la fila única de pedido en la bandeja de Admin.
  String get listTitle {
    if (!hasRetailerThread) {
      if (supplierThreads.isEmpty) return retailerThread.counterpartName.trim();
      if (supplierThreads.length == 1) {
        return supplierThreads.first.counterpartName.trim();
      }
      return '${supplierThreads.length} mayoristas';
    }
    final retailer = retailerThread.counterpartName.trim();
    if (supplierThreads.isEmpty) return retailer;
    if (supplierThreads.length == 1) {
      final supplier = supplierThreads.first.counterpartName.trim();
      if (supplier.isEmpty || supplier == retailer) return retailer;
      return '$retailer · $supplier';
    }
    return '$retailer · ${supplierThreads.length} mayoristas';
  }

  /// Texto de búsqueda que abarca pedido, productos, SKU, minorista y todos los mayoristas.
  String get searchBlob {
    final parts = <String>[
      if (hasRetailerThread) retailerThread.searchBlob,
      for (final s in supplierThreads) s.searchBlob,
    ];
    return parts.join(' ');
  }

  /// Devuelve el hilo privado correspondiente a la pastilla y proveedor seleccionados.
  OrderChatThread threadForSelection({
    required AdminChatAudiencePill pill,
    String? supplierCounterpartId,
  }) {
    if (hasRetailerThread &&
        (pill == AdminChatAudiencePill.minoristas || supplierThreads.isEmpty)) {
      return retailerThread;
    }
    if (supplierThreads.isEmpty) return retailerThread;
    final wanted = supplierCounterpartId?.trim();
    if (wanted != null && wanted.isNotEmpty) {
      for (final s in supplierThreads) {
        if (s.counterpartId == wanted || s.threadKey == wanted) return s;
      }
    }
    return supplierThreads.first;
  }
}

/// Construye una fila por pedido para la bandeja de Admin preservando los hilos
/// privados separados (`admin_aliado` y cada `admin_importador`).
List<AdminOrderChatRow> adminOrderChatRowsFromThreads(
  List<OrderChatThread> threads,
) {
  if (threads.isEmpty) return const [];
  final retailers = <String, OrderChatThread>{};
  final suppliers = <String, List<OrderChatThread>>{};
  final orderKeys = <String>[];

  String keyOf(OrderChatThread t) =>
      _stableOrderGroupKey(t.lines, t.primaryRequestId);

  for (final t in threads) {
    final key = keyOf(t);
    if (!orderKeys.contains(key)) orderKeys.add(key);
    if (t.audience == OrderMessageAudience.adminImportador ||
        t.counterpartRole == 'importador') {
      (suppliers[key] ??= <OrderChatThread>[]).add(t);
    } else {
      retailers[key] = t;
    }
  }

  final out = <AdminOrderChatRow>[];
  for (final key in orderKeys) {
    final retailer = retailers[key];
    final sups = suppliers[key] ?? const <OrderChatThread>[];
    if (retailer != null) {
      out.add(AdminOrderChatRow(
        orderKey: key,
        retailerThread: retailer,
        supplierThreads: List<OrderChatThread>.unmodifiable(sups),
        hasRetailerThread: true,
      ));
    } else if (sups.isNotEmpty) {
      out.add(AdminOrderChatRow(
        orderKey: key,
        retailerThread: sups.first,
        supplierThreads: List<OrderChatThread>.unmodifiable(sups),
        hasRetailerThread: false,
      ));
    }
  }
  return out;
}

List<AdminOrderChatRow> adminOrderChatRowsFromOrders(
  List<TransactionRequestModel> orders,
) {
  return adminOrderChatRowsFromThreads(
    orderChatThreadsFromOrders(orders, role: AppHomeRole.administrador),
  );
}

/// Construye el `AdminOrderChatRow` para las líneas de un pedido concreto
/// (usado al abrir el chat desde Pedidos Web/Móvil con pastillas Minorista/Mayorista).
AdminOrderChatRow? adminOrderChatRowForLines(
  List<TransactionRequestModel> orderLines,
) {
  if (orderLines.isEmpty) return null;
  return adminOrderChatRowsFromOrders(orderLines).firstOrNull;
}

List<AdminOrderChatRow> filterAdminOrderChatRows({
  required List<AdminOrderChatRow> rows,
  required String query,
  required OrderChatInboxFilter filter,
  required int Function(AdminOrderChatRow row) unreadForRow,
  DateTime? Function(AdminOrderChatRow row)? activityFor,
}) {
  final q = query.trim().toLowerCase();
  final out = rows.where((r) {
    if (q.isNotEmpty && !r.searchBlob.contains(q)) return false;
    switch (filter) {
      case OrderChatInboxFilter.all:
        return true;
      case OrderChatInboxFilter.active:
        return r.canReply;
      case OrderChatInboxFilter.closed:
        return !r.canReply;
      case OrderChatInboxFilter.unread:
        return unreadForRow(r) > 0;
    }
  }).toList();

  out.sort((a, b) {
    final ua = unreadForRow(a);
    final ub = unreadForRow(b);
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

/// Resuelve pedido, pastilla (`Minorista` vs `Mayorista(s)`) y proveedor exacto
/// para abrir desde una notificación Admin.
({
  AdminOrderChatRow row,
  AdminChatAudiencePill pill,
  String? supplierCounterpartId,
})? resolveAdminOrderLaunch({
  required List<AdminOrderChatRow> rows,
  required String orderRequestId,
  String? channelAudience,
}) {
  final rid = orderRequestId.trim();
  if (rid.isEmpty) return null;
  for (final row in rows) {
    if (!row.allRequestIds.contains(rid) && row.orderKey != rid) continue;
    final aud = channelAudience?.trim();
    if (aud == OrderMessageAudience.adminImportador) {
      final supplier = row.supplierThreads
          .where((s) => s.requestIds.contains(rid))
          .firstOrNull;
      return (
        row: row,
        pill: AdminChatAudiencePill.mayoristas,
        supplierCounterpartId:
            supplier?.counterpartId ?? row.supplierThreads.firstOrNull?.counterpartId,
      );
    }
    return (
      row: row,
      pill: AdminChatAudiencePill.minoristas,
      supplierCounterpartId: row.supplierThreads.firstOrNull?.counterpartId,
    );
  }
  return null;
}

/// Filtro de la bandeja de hilos de pedido.
enum OrderChatInboxFilter {
  all,
  active,
  closed,
  unread,
}

/// Un hilo de chat de pedido.
/// - Para Minorista / Mayorista: líneas del carrito con el mismo importador.
/// - Para Admin: separado por canal privado (`admin_aliado` = 1 hilo por pedido
///   para el minorista; `admin_importador` = 1 hilo por proveedor en el pedido).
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
    this.audience,
    this.counterpartId,
    this.counterpartRole,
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

  /// Canal privado para Admin (`admin_aliado` | `admin_importador`).
  final String? audience;

  /// Identidad estable de la contraparte (`aliado_id` o `importador_id`).
  final String? counterpartId;

  /// Rol de la contraparte (`aliado` | `importador`).
  final String? counterpartRole;

  /// Clave única estable del hilo: pedido + canal + contraparte.
  String get threadKey {
    final aud = audience?.trim() ?? '';
    final cid = counterpartId?.trim() ?? '';
    if (aud.isNotEmpty) {
      final orderKey = _stableOrderGroupKey(lines, primaryRequestId);
      return '$orderKey|$aud|${cid.isEmpty ? primaryRequestId : cid}';
    }
    return primaryRequestId;
  }

  /// Clave canónica alineada con `public.user_chat_inbox_visibility` y el
  /// trigger `mc_unhide_order_chat_on_message` para ocultar/restaurar por usuario
  /// respetando la contraparte exacta en pedidos con varios proveedores.
  String inboxVisibilityKey(AppHomeRole role) {
    final orderKey = _stableOrderGroupKey(lines, primaryRequestId);
    if (role == AppHomeRole.administrador) {
      final aud = audience?.trim().isNotEmpty == true
          ? audience!.trim()
          : (counterpartRole == 'importador'
              ? OrderMessageAudience.adminImportador
              : OrderMessageAudience.adminAliado);
      final fallbackCid = aud == OrderMessageAudience.adminImportador
          ? lines.firstOrNull?.ownerId.trim()
          : lines.firstOrNull?.aliadoId.trim();
      final cid = (counterpartId?.trim().isNotEmpty == true
              ? counterpartId!.trim()
              : (fallbackCid != null && fallbackCid.isNotEmpty
                  ? fallbackCid
                  : primaryRequestId));
      return '$orderKey|$aud|$cid';
    }
    if (role == AppHomeRole.aliado) {
      final aliadoId = lines.firstOrNull?.aliadoId.trim();
      final scopedAliado =
          aliadoId != null && aliadoId.isNotEmpty ? aliadoId : primaryRequestId;
      return '$orderKey|aliado|$scopedAliado';
    }
    final supplierId = lines.firstOrNull?.ownerId.trim();
    final scopedSupplier =
        supplierId != null && supplierId.isNotEmpty ? supplierId : primaryRequestId;
    return '$orderKey|importador|$scopedSupplier';
  }

  /// Etiqueta legible del rol de contraparte para cabeceras Admin.
  String? get counterpartRoleLabel => switch (counterpartRole?.trim()) {
        'aliado' => 'Minorista',
        'importador' => 'Mayorista',
        _ => null,
      };

  String get reference {
    final value = _stableOrderGroupKey(lines, primaryRequestId);
    return '#${value.substring(0, value.length < 8 ? value.length : 8).toUpperCase()}';
  }

  String get searchBlob {
    final parts = <String>[
      title,
      reference,
      counterpartName,
      if (counterpartRoleLabel != null) counterpartRoleLabel!,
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
    if (cart.isEmpty) continue;
    final chunks = groupCheckoutLinesByImportador(cart);
    final groups =
        chunks.isEmpty ? <List<TransactionRequestModel>>[cart] : chunks;

    if (role == AppHomeRole.administrador) {
      // 1) Hilo Admin ↔ Minorista (todo el pedido pertenece al mismo aliado).
      out.add(_adminThreadFromLines(
        cart,
        audience: OrderMessageAudience.adminAliado,
      ));
      // 2) Un hilo Admin ↔ cada Mayorista del pedido (identidad estable ownerId).
      for (final lines in groups) {
        if (lines.isEmpty) continue;
        out.add(_adminThreadFromLines(
          lines,
          audience: OrderMessageAudience.adminImportador,
        ));
      }
      continue;
    }

    if (role == AppHomeRole.aliado) {
      // Chat Admin ↔ Minorista: un único hilo unificado por pedido para que Admin
      // y minorista vean el mismo historial sin importar el almacén.
      out.add(_threadFromLines(cart, role: role));
      continue;
    }

    // Importador: cada almacén mantiene su hilo Admin ↔ Proveedor aislado.
    for (final lines in groups) {
      if (lines.isEmpty) continue;
      out.add(_threadFromLines(lines, role: role));
    }
  }
  return out;
}

OrderChatThread _adminThreadFromLines(
  List<TransactionRequestModel> lines, {
  required String audience,
}) {
  final primary = lines.first;
  final names = lines
      .map((l) => l.productName?.trim())
      .whereType<String>()
      .where((s) => s.isNotEmpty)
      .toList();
  final title = _chatProductTitle(names);

  final isRetailer = audience == OrderMessageAudience.adminAliado;
  final aliado = (primary.aliadoBusinessName ?? '').trim();
  final importerOperational = primary.operationalSupplierName.trim();

  final counterpart = isRetailer
      ? (aliado.isNotEmpty ? aliado : 'Tienda minorista')
      : (importerOperational.isNotEmpty ? importerOperational : 'Mayorista');

  final counterpartId = isRetailer
      ? (primary.aliadoId.trim().isNotEmpty ? primary.aliadoId.trim() : primary.id)
      : (primary.ownerId.trim().isNotEmpty ? primary.ownerId.trim() : primary.id);

  final statuses = lines.map((l) => l.status).toSet();
  final status = statuses.length == 1
      ? statuses.first
      : providerGroupReferenceLine(lines).status;
  final statusLabel = orderLogisticStatusLabelCompact(
    lines,
    role: AppHomeRole.administrador,
  );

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
    statusLabel: statusLabel.isNotEmpty
        ? statusLabel
        : TransactionRequestStatus.labelEs(status),
    canReply: orderLinesAllowChatReply(lines),
    inDeliveryGrace: orderLinesChatDeliveryGrace(lines),
    updatedAt: latest,
    productSku: sku.isEmpty ? null : sku,
    aliadoName: isRetailer && aliado.isNotEmpty ? aliado : null,
    importerName:
        !isRetailer && importerOperational.isNotEmpty ? importerOperational : null,
    lines: lines,
    audience: audience,
    counterpartId: counterpartId,
    counterpartRole: isRetailer ? 'aliado' : 'importador',
  );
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

  final distinctSuppliers = lines
      .map((l) => l.ownerId.trim())
      .where((id) => id.isNotEmpty)
      .toSet();
  final isMultiSupplier = distinctSuppliers.length > 1;
  final importerOperational = primary.operationalSupplierName.trim();
  final importerPublic = primary.displaySupplierName.trim();
  final aliado = (primary.aliadoBusinessName ?? '').trim();
  final counterpart = switch (role) {
    AppHomeRole.aliado => isMultiSupplier
        ? 'B2B Conecta'
        : (importerPublic.isNotEmpty ? importerPublic : 'B2B Conecta'),
    AppHomeRole.importador => 'B2B Conecta',
    AppHomeRole.administrador => () {
        final joined = [
          if (aliado.isNotEmpty) aliado,
          if (importerOperational.isNotEmpty) importerOperational,
        ].join(' · ');
        return joined.isEmpty ? 'Pedido' : joined;
      }(),
  };

  final statuses = lines.map((l) => l.status).toSet();
  final status = statuses.length == 1
      ? statuses.first
      : providerGroupReferenceLine(lines).status;
  final statusLabel = orderLogisticStatusLabelCompact(lines, role: role);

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
    statusLabel: statusLabel.isNotEmpty
        ? statusLabel
        : TransactionRequestStatus.labelEs(status),
    canReply: orderLinesAllowChatReply(lines),
    inDeliveryGrace: orderLinesChatDeliveryGrace(lines),
    updatedAt: latest,
    productSku: sku.isEmpty ? null : sku,
    aliadoName:
        role == AppHomeRole.importador ? null : (aliado.isEmpty ? null : aliado),
    importerName: role == AppHomeRole.aliado
        ? (isMultiSupplier || importerPublic.isEmpty ? null : importerPublic)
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
  int Function(List<String> ids)? unreadFor,
  int Function(OrderChatThread thread)? unreadForThread,
  DateTime? Function(OrderChatThread)? activityFor,
}) {
  int countUnread(OrderChatThread t) =>
      unreadForThread != null ? unreadForThread(t) : (unreadFor?.call(t.requestIds) ?? 0);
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
        return countUnread(t) > 0;
    }
  }).toList();

  out.sort((a, b) {
    final ua = countUnread(a);
    final ub = countUnread(b);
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
