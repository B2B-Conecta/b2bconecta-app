import 'order_flow_copy/order_status_flow_copy.dart';

/// Estados de `transaction_requests` (B2B).
abstract final class TransactionRequestStatus {
  static const pendiente = 'pendiente';
  static const aprobadoAdmin = 'aprobado_admin';
  static const rechazado = 'rechazado';
  static const enPreparacion = 'en_preparacion';
  static const pedidoListo = 'pedido_listo';
  static const enTransito = 'en_transito';
  static const enviado = 'enviado';
  static const entregado = 'entregado';

  /// Aliado: pedidos en curso (excluye cerrados).
  static const List<String> aliadoPedidosEnCurso = [
    pendiente,
    aprobadoAdmin,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
  ];

  /// Importador: en curso (incluye `aprobado_admin` tras gestión Admin).
  static const List<String> importerPedidosEnCurso = [
    pendiente,
    aprobadoAdmin,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
  ];

  /// Aliado: pestaña Pedidos = en curso + cerrados.
  static const List<String> aliadoPedidosActivosYCerrados = [
    pendiente,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
    entregado,
    rechazado,
  ];

  /// Cupo / pedidos abiertos (sin entregado ni rechazado).
  static const List<String> motoconectaAliadoCreditExposureStatuses = [
    pendiente,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
  ];

  /// Estados que suman exposición de cupo (alias; igual que [motoconectaAliadoCreditExposureStatuses]).
  static const List<String> aliadoCreditExposureStatuses = [
    pendiente,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
  ];

  /// Aliado: pedidos visibles (nombre histórico `motoconecta*`).
  static const List<String> motoconectaAliadoPedidosActivosYCerrados = [
    pendiente,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
    entregado,
    rechazado,
  ];

  /// Importador: listado unificado.
  static const List<String> motoconectaImporterOrdersUnifiedStatuses = [
    pendiente,
    aprobadoAdmin,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
    entregado,
    rechazado,
  ];

  /// Admin: pestaña Activos.
  static const List<String> motoconectaAdminOperationalActive = [
    pendiente,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
  ];

  /// Estados donde aplica `admin_anula_pedido_por_motolink`: post primera gestión, no entregado.
  static const List<String> adminAnulablePorMotolinkStatuses = [
    aprobadoAdmin,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
  ];

  /// Listado unificado importador: operación + cerrados (`rechazado`).
  static const List<String> importerOrdersUnifiedStatuses = [
    pendiente,
    aprobadoAdmin,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
    entregado,
    rechazado,
  ];

  /// Admin: pedidos en curso (incluye `pendiente` en bandeja activa).
  static const List<String> adminOperationalActive =
      motoconectaAdminOperationalActive;

  /// Entregados o rechazados (admin — cerrados).
  static const List<String> adminClosedOrders = [
    entregado,
    rechazado,
  ];

  /// Admin: bandeja unificada (operativos en curso + cerrados).
  static List<String> get adminBandejaUnifiedStatuses => [
        ...motoconectaAdminOperationalActive,
        ...adminClosedOrders,
      ];

  static bool isAdminBandejaOperational(String status) =>
      motoconectaAdminOperationalActive.contains(status);

  static bool isAdminBandejaClosed(String status) =>
      adminClosedOrders.contains(status);

  /// Chips de filtro en reportes admin (servidor).
  static const List<String> valuesForReportFilter = [
    pendiente,
    aprobadoAdmin,
    enPreparacion,
    pedidoListo,
    enTransito,
    enviado,
    entregado,
    rechazado,
  ];

  /// Declaración / comprobante de pago multietapa (referencia de modelo legacy).
  static const List<String> aliadoDeclaracionPagoMultietapa = [
    pendiente,
    aprobadoAdmin,
    enPreparacion,
    pedidoListo,
    enTransito,
    entregado,
  ];

  static String labelEs(String status) => OrderStatusFlowCopy.labelEs(status);

  /// `enviado` es el legado de `en_transito`; un solo chip «En tránsito».
  static String canonicalFilterStatus(String status) =>
      status == enviado ? enTransito : status;

  static List<String> distinctFilterStatuses(Iterable<String> statuses) {
    final seen = <String>{};
    final out = <String>[];
    for (final s in statuses) {
      final canonical = canonicalFilterStatus(s);
      if (!seen.add(canonical)) continue;
      out.add(canonical);
    }
    return out;
  }

  static bool matchesStatusFilter(String status, String? filter) {
    if (filter == null || filter.trim().isEmpty) return true;
    return canonicalFilterStatus(status) ==
        canonicalFilterStatus(filter.trim());
  }

  /// Siguiente estado que podía aplicar el importador (legado / solo lectura).
  /// El avance lo gestiona Administración ([nextForAdmin]).
  static String? nextForImporter(String current) => null;

  /// Siguiente estado que puede aplicar B2B Conecta (Administración).
  /// Ciclo: pendiente → en preparación → listo → en tránsito.
  static String? nextForAdmin(String current) {
    switch (current) {
      case pendiente:
      case aprobadoAdmin:
        return enPreparacion;
      case enPreparacion:
        return pedidoListo;
      case pedidoListo:
        return enTransito;
      case enviado:
      case enTransito:
      case entregado:
      case rechazado:
        return null;
      default:
        return null;
    }
  }

  /// Solo el aliado cierra: en tránsito (o legado `enviado`) → `entregado` (recibido).
  static String? nextForAliado(String current) {
    if (current == enTransito || current == enviado) return entregado;
    return null;
  }

  static String importerFilterStatusLabelEs(String status) =>
      OrderStatusFlowCopy.importerFilterLabelEs(status);

  static String actionLabelForNext(String nextStatus) =>
      OrderStatusFlowCopy.actionLabelForNext(nextStatus);

  /// Etiqueta del botón de avance en panel importador (línea o carrito).
  static String importerAdvanceButtonLabel(
    String nextStatus, {
    bool checkoutGroup = false,
  }) =>
      OrderStatusFlowCopy.importerAdvanceButtonLabel(
        nextStatus,
        checkoutGroup: checkoutGroup,
      );

  static String importerOperationalHeadline(String status) =>
      OrderStatusFlowCopy.importerOperationalHeadline(status);

  static String aliadoCollapsedHint(String status) =>
      OrderStatusFlowCopy.aliadoCollapsedHint(status);

  static String importerCollapsedHint(String status) =>
      OrderStatusFlowCopy.importerCollapsedHint(status);

  static String aliadoTrackingHeadline(
    String status, {
    bool canceladoPorAliado = false,
    bool canceladoPorImportador = false,
    bool anuladoPorMotolink = false,
  }) =>
      OrderStatusFlowCopy.aliadoTrackingHeadline(
        status,
        canceladoPorAliado: canceladoPorAliado,
        canceladoPorImportador: canceladoPorImportador,
        anuladoPorMotolink: anuladoPorMotolink,
      );
}
