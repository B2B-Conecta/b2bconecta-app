import 'order_item_model.dart';
import 'package:motolink_pro_app/features/kyc/account_access_status.dart';
import 'package:motolink_pro_app/features/inventory/product_images.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/catalog/catalog_seller_identity.dart';
import 'qty_adjustment_status.dart';
import 'package:motolink_pro_app/features/payments/pago_metodo.dart';
import 'package:motolink_pro_app/features/payments/pago_metodo_instrucciones.dart';
import 'package:motolink_pro_app/features/logistics/carrier_flete_pago_modo.dart';
import 'package:motolink_pro_app/features/logistics/carrier_decision.dart';
import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';
import 'transaction_request_status.dart';
import 'order_flow_copy/order_vocab.dart';
import 'order_flow_copy/order_status_flow_copy.dart';
import 'package:motolink_pro_app/core/utils/business_calendar.dart';
import 'order_payment_pricing.dart';
import '../../../core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/features/inventory/product_volume_tiers.dart';

/// Partidas activas del pedido (excluye las retiradas/sustituidas al aceptar un ajuste de cantidad).
/// Si todas las líneas fueran retiradas (caso degenerado), devuelve todas para no perder el pedido.
List<TransactionRequestModel> activeOrderLines(
  Iterable<TransactionRequestModel> lines,
) {
  final all = lines.toList();
  final active = all.where((l) => !l.isRetiredByQtyAdjustment).toList();
  return active.isEmpty ? all : active;
}

/// True cuando la partida está retirada por ajuste o cancelada/anulada/rechazada.
bool isCancelledOrRetiredOrderLine(TransactionRequestModel line) =>
    line.isRetiredByQtyAdjustment ||
    line.status == TransactionRequestStatus.rechazado ||
    line.status.trim().toLowerCase() == 'cancelado' ||
    line.canceladoPorAliado ||
    line.canceladoPorImportador ||
    line.anuladoPorMotolink;

/// True cuando todas las partidas no retiradas del pedido están canceladas/anuladas.
bool isOrderFullyCancelled(Iterable<TransactionRequestModel> lines) {
  final nonRetired = activeOrderLines(lines);
  return nonRetired.isNotEmpty &&
      nonRetired.every(isCancelledOrRetiredOrderLine);
}

/// Partidas operativas para totales, unidades y resúmenes de importe:
/// - Excluye partidas retiradas por ajuste y almacenes cancelados cuando hay
///   almacenes activos/entregados en el pedido.
/// - Si TODOS los almacenes del pedido están cancelados, conserva las partidas
///   no retiradas como referencia histórica de importe.
List<TransactionRequestModel> operativeOrderLines(
  Iterable<TransactionRequestModel> lines,
) {
  final nonRetired = activeOrderLines(lines);
  final open = nonRetired
      .where((l) => !isCancelledOrRetiredOrderLine(l))
      .toList(growable: false);
  return open.isEmpty ? nonRetired : open;
}

/// Partidas retiradas o sustituidas al aceptar un ajuste de cantidad (solo trazabilidad/historial).
List<TransactionRequestModel> retiredByQtyAdjustmentLines(
  Iterable<TransactionRequestModel> lines,
) {
  return lines.where((l) => l.isRetiredByQtyAdjustment).toList();
}

bool orderHasMixedCurrencies(Iterable<TransactionRequestModel> lines) {
  final active = operativeOrderLines(lines);
  return active.map((line) => line.amountCurrencyLabel).toSet().length > 1;
}

String orderAmountCurrency(Iterable<TransactionRequestModel> lines) {
  final active = operativeOrderLines(lines);
  return orderHasMixedCurrencies(active)
      ? 'MIXTO'
      : active.isNotEmpty &&
              active.every((line) => line.amountCurrencyLabel == 'USD')
          ? 'USD'
          : 'REF';
}

/// Never add REF and USD into a single currency label for a mixed checkout.
String orderAmountSummary(Iterable<TransactionRequestModel> lines) {
  final active = operativeOrderLines(lines);
  if (!orderHasMixedCurrencies(active)) {
    return '${formatRefAmount(active.fold<double>(0, (sum, line) => sum + line.precioTotal))} ${orderAmountCurrency(active)}';
  }
  final dollars = active.where((line) => line.amountCurrencyLabel == 'USD');
  final reference = active.where((line) => line.amountCurrencyLabel == 'REF');
  final usd = formatRefAmount(
      dollars.fold<double>(0, (sum, line) => sum + line.precioTotal));
  final bs = reference.every((line) => line.precioTotalBsUi != null)
      ? formatBsLabel(
          reference.fold<double>(0, (sum, line) => sum + line.precioTotalBsUi!))
      : '${formatRefAmount(reference.fold<double>(0, (sum, line) => sum + line.precioTotal))} REF';
  return '$usd USD + $bs';
}

/// Fila de `transaction_requests` con joins opcionales (producto, aliado, importador).
class TransactionRequestModel {
  const TransactionRequestModel({
    required this.id,
    required this.aliadoId,
    required this.productId,
    required this.ownerId,
    required this.status,
    required this.cantidad,
    required this.precioUnitarioProveedor,
    required this.precioUnitarioAliado,
    required this.precioTotal,
    required this.precioBaseAliadoTotal,
    this.stockDescontadoEn,
    this.notasAdmin,
    this.canceladoPorAliado = false,
    this.aliadoCancelacionMotivo,
    this.canceladoPorImportador = false,
    this.importadorCancelacionMotivo,
    this.anuladoPorMotolink = false,
    this.motolinkAnulacionMotivo,
    this.createdAt,
    this.updatedAt,
    this.atAprobadoAdmin,
    this.atRechazado,
    this.atEnPreparacion,
    this.atPedidoListo,
    this.atEnTransito,
    this.atEntregado,
    this.postventaDevolucionAt,
    this.postventaQuejaAt,
    this.postventaResolucion,
    this.postventaCreditoMonto,
    this.creditoAplicadoMonto = 0,
    this.productName,
    this.productSku,
    this.productImageUrls = const <String>[],
    this.sourceSupplierName,
    this.aliadoBusinessName,
    this.aliadoRif,
    this.aliadoPhone,
    this.aliadoEstado,
    this.aliadoCiudad,
    this.aliadoDireccion,
    this.aliadoFiscalMapsUrl,
    this.aliadoLatitude,
    this.aliadoLongitude,
    this.aliadoLogoStoragePath,
    this.aliadoKycStatus,
    this.aliadoCatalogVerifiedAt,
    this.aliadoEntrepreneurBadge = false,
    this.aliadoAccessSuspended = false,
    this.ownerBusinessName,
    this.ownerRif,
    this.ownerPhone,
    this.ownerEstado,
    this.ownerCiudad,
    this.ownerDireccion,
    this.ownerFiscalMapsUrl,
    this.ownerLatitude,
    this.ownerLongitude,
    this.ownerLogoStoragePath,
    this.ownerKycStatus,
    this.ownerCatalogVerifiedAt,
    this.ownerCatalogPublishAsPlatform = false,
    this.ownerSourceSupplierSegmentation = false,
    this.proveedorFacturaStoragePath,
    this.proveedorFacturaFileName,
    this.proveedorFacturaSubmittedAt,
    this.proveedorFacturaUploadedBy,
    this.proveedorFacturaUploadedByRole,
    this.proveedorFacturaRevisadaAt,
    this.proveedorFacturaRevisadaPor,
    this.facturaB2bStoragePath,
    this.facturaB2bFileName,
    this.facturaB2bUploadedAt,
    this.facturaB2bLiberadaAt,
    this.facturaB2bLiberadaPor,
    this.facturaB2bLiberadaNota,
    this.transitEtaDays,
    this.transitEtaHours,
    this.transitEtaSetAt,
    this.pagoMetodo,
    this.pagoDeclaracion = const {},
    this.comprobantePagoStoragePath,
    this.comprobantePagoFileName,
    this.comprobantePagoSubmittedAt,
    this.pagoEstadoRevision,
    this.pagoComprobanteRechazoNota,
    this.pagoAprobadoAt,
    this.efectivoRespaldoStoragePath,
    this.efectivoRespaldoFileName,
    this.efectivoRespaldoSubmittedAt,
    this.destinoEntregaUsaPerfil = true,
    this.customerDeliveryMode = 'DELIVERY',
    this.customerDeliverySnapshot = const {},
    this.customerPickupLocationId,
    this.destinoEntregaTexto,
    this.destinoEntregaMapsUrl,
    this.adminRutaMapsUrl,
    this.documentTypePreference,
    this.aliadoExperienceStars,
    this.aliadoExperienceComment,
    this.aliadoExperienceSubmittedAt,
    this.tasaBcvSnapshot,
    this.metodoPagoMoneda,
    this.tasaBcvAplicada,
    this.tasaBcvRecalcAt,
    this.reservaConfirmadaAt,
    this.reservaVenceAt,
    this.reservaConfirmadaPor,
    this.reservaNota,
    this.cotizacionVigenciaNota,
    this.reservaPropuestaId,
    this.reservaPropuestaEstado,
    this.reservaPropuestaVenceAt,
    this.reservaPropuestaRespondidaAt,
    this.reservaPropuestaRechazoNota,
    this.proveedorPagoCondicion,
    this.proveedorPagoCondicionNota,
    this.proveedorPagoCondicionAt,
    this.proveedorPagoCondicionPor,
    this.proveedorPagoHito,
    this.proveedorPagoHitoFecha,
    this.proveedorPagoConfirmadoAt,
    this.proveedorPagoConfirmadoPor,
    this.proveedorPagoConfirmadoNota,
    this.proveedorPagoReferencia,
    this.proveedorPagoComprobanteStoragePath,
    this.proveedorPagoComprobanteFileName,
    this.proveedorPagoSubmissionId,
    this.proveedorPagoRevisionEstado,
    this.proveedorPagoRevisionAt,
    this.proveedorPagoRevisionPor,
    this.proveedorPagoRevisionNota,
    this.proveedorPagoComprobantePrevStoragePath,
    this.proveedorPagoComprobantePrevFileName,
    this.minoristaPagoCondicion,
    this.minoristaPagoCondicionNota,
    this.minoristaPagoCondicionAt,
    this.minoristaPagoCondicionPor,
    this.transporteAsignacionNota,
    this.transporteAsignacionAt,
    this.transporteAsignacionPor,
    this.entregaFallidaAt,
    this.entregaFallidaNota,
    this.entregaFallidaPor,
    this.incidenciaEntregaFallidaAbierta = false,
    this.incidenciaSinCobroAbierta = false,
    this.totalRef,
    this.totalBs,
    this.importerViewOrderItems = const <OrderItemModel>[],
    this.facturaUrl,
    this.checkoutGroupId,
    this.originalCheckoutGroupId,
    this.confirmadoPor,
    this.discountRules,
    this.productDiscountRules,
    this.commissionRateSnapshot = 0.05,
    this.comisionDevengadaUsd,
    this.comisionDevengadaAt,
    this.commissionSettlementId,
    this.qtyAdjustmentStatus,
    this.qtyAdjustmentProposalId,
    this.proposalCatalogSummary,
    this.qtyAdjustmentOffered,
    this.qtyAdjustmentNote,
    this.qtyAdjustmentSolicitadaSnapshot,
    this.promoCampaignId,
    this.promoCampaignDisplayTitle,
    this.ownerAcceptedPagoMetodos,
    this.ownerPagoMetodoInstrucciones = const {},
    this.ownerPagoSoloDivisas = false,
    this.importerCarrierId,
    this.importerCarrierDriverId,
    this.carrierCompanyName,
    this.carrierEtaHoursSnapshot,
    this.carrierDistanceKmSnapshot,
    this.carrierFeeUsdSnapshot,
    this.carrierFletePagoModoSnapshot,
    this.carrierSelectedAt,
    this.fleteFacturaStoragePath,
    this.fleteFacturaFileName,
    this.fleteFacturaSubmittedAt,
    this.carrierAcceptedPagoMetodos,
    this.carrierPagoMetodoInstrucciones = const {},
    this.carrierCompanyNameSnapshot,
    this.carrierAcceptedPagoMetodosSnapshot,
    this.carrierPagoInstruccionesSnapshot = const {},
    this.fletePagoMetodo,
    this.fleteComprobantePagoStoragePath,
    this.fleteComprobantePagoFileName,
    this.fleteComprobanteSubmittedAt,
    this.fletePagoEstadoRevision,
    this.fleteComprobanteRechazoNota,
    this.fletePagoAprobadoAt,
    this.carrierDecision = CarrierDecision.notApplicable,
    this.carrierDecisionAt,
    this.pickupLocationMode,
    this.pickupConfirmedAt,
    this.pickupLabel,
    this.pickupEstado,
    this.pickupCiudad,
    this.pickupDireccion,
    this.pickupLatitude,
    this.pickupLongitude,
    this.pickupMapsUrl,
    this.pickupLocationId,
    this.pickupCarrierId,
    this.shippingIncluded,
    this.shippingCostUsd,
    this.shippingCostBs,
  });

  final String id;
  final String aliadoId;
  final String productId;
  final String ownerId;
  final String status;
  final int cantidad;
  final double precioUnitarioProveedor;
  final double precioUnitarioAliado;
  final double precioTotal;

  /// Total REF al checkout (sin descuento divisas; se aplica al declarar método de pago).
  final double precioBaseAliadoTotal;

  /// Inventario descontado al avanzar el pedido (referencia operativa).
  final DateTime? stockDescontadoEn;

  final String? notasAdmin;
  final bool canceladoPorAliado;
  final String? aliadoCancelacionMotivo;
  final bool canceladoPorImportador;
  final String? importadorCancelacionMotivo;
  final bool anuladoPorMotolink;
  final String? motolinkAnulacionMotivo;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? atAprobadoAdmin;
  final DateTime? atRechazado;
  final DateTime? atEnPreparacion;
  final DateTime? atPedidoListo;
  final DateTime? atEnTransito;
  final DateTime? atEntregado;

  /// Devolución anotada en el pedido. No cambia [status].
  final DateTime? postventaDevolucionAt;

  /// Queja anotada en el pedido. No cambia [status].
  final DateTime? postventaQuejaAt;

  /// `cambio`, `credito` o `rechazo` cuando el proveedor ya respondió.
  final String? postventaResolucion;

  /// Crédito REF anotado para el próximo pedido con este proveedor.
  final double? postventaCreditoMonto;

  /// Saldo a favor ya descontado de esta línea.
  final double creditoAplicadoMonto;
  final String? productName;
  final String? productSku;

  /// Portadas desde `products.image_urls` (join del listado; puede estar vacío en pedidos históricos).
  final List<String> productImageUrls;

  /// Origen interno (`products.source_supplier_name`); no se muestra al minorista.
  final String? sourceSupplierName;

  final String? aliadoBusinessName;
  final String? aliadoRif;
  final String? aliadoPhone;

  /// Ubicación fiscal del aliado (desde `profiles` al listar el pedido).
  final String? aliadoEstado;
  final String? aliadoCiudad;
  final String? aliadoDireccion;
  final String? aliadoFiscalMapsUrl;
  final double? aliadoLatitude;
  final double? aliadoLongitude;
  final String? aliadoLogoStoragePath;
  final String? aliadoKycStatus;

  /// Sello Verificado (admin) del aliado; independiente de KYC.
  final DateTime? aliadoCatalogVerifiedAt;

  /// Sello Emprendedor visible solo en pedidos vinculados (importador/admin).
  final bool aliadoEntrepreneurBadge;
  final bool aliadoAccessSuspended;

  final String? ownerBusinessName;
  final String? ownerRif;
  final String? ownerPhone;
  final String? ownerEstado;
  final String? ownerCiudad;
  final String? ownerDireccion;
  final String? ownerFiscalMapsUrl;
  final double? ownerLatitude;
  final double? ownerLongitude;
  final String? ownerLogoStoragePath;
  final String? ownerKycStatus;

  /// Sello Verificado (admin) del mayorista; independiente de KYC.
  final DateTime? ownerCatalogVerifiedAt;

  /// Catálogo público bajo marca B2B Conecta.
  final bool ownerCatalogPublishAsPlatform;

  /// Segmentación interna por proveedor tercero.
  final bool ownerSourceSupplierSegmentation;

  bool get aliadoCatalogVerified => aliadoCatalogVerifiedAt != null;
  bool get ownerCatalogVerified => ownerCatalogVerifiedAt != null;

  /// Nombre público al minorista: `Almacén [Estado]`.
  String get displaySupplierName => CatalogSellerIdentity.displaySupplier(
        ownerBusinessName: ownerBusinessName,
        ownerEstado: ownerEstado,
        publishAsPlatform: ownerCatalogPublishAsPlatform,
      );

  /// Nombre comercial / marca (Admin y ops).
  String get operationalSupplierName =>
      CatalogSellerIdentity.operationalSupplier(
        ownerBusinessName: ownerBusinessName,
        publishAsPlatform: ownerCatalogPublishAsPlatform,
        fallback: 'Importador',
      );

  /// Origen interno visible en Admin / ajustes / inventario operativo.
  String? get sourceSupplier => CatalogSellerIdentity.sourceSupplier(
        sourceSupplierName: sourceSupplierName,
        segmentationEnabled: ownerSourceSupplierSegmentation ||
            (sourceSupplierName?.trim().isNotEmpty ?? false),
      );

  /// Métodos de pago que acepta el importador de este pedido.
  final List<String>? ownerAcceptedPagoMetodos;

  /// Datos de cuenta del importador por método de pago.
  final Map<String, String> ownerPagoMetodoInstrucciones;

  /// Importador: solo pagos en divisas/USD.
  final bool ownerPagoSoloDivisas;

  final String? importerCarrierId;
  final String? importerCarrierDriverId;
  final String? carrierCompanyName;
  final double? carrierEtaHoursSnapshot;
  final double? carrierDistanceKmSnapshot;
  final double? carrierFeeUsdSnapshot;
  final String? carrierFletePagoModoSnapshot;
  final DateTime? carrierSelectedAt;
  final String? fleteFacturaStoragePath;
  final String? fleteFacturaFileName;
  final DateTime? fleteFacturaSubmittedAt;
  final List<String>? carrierAcceptedPagoMetodos;
  final Map<String, String> carrierPagoMetodoInstrucciones;
  final String? carrierCompanyNameSnapshot;
  final List<String>? carrierAcceptedPagoMetodosSnapshot;
  final Map<String, String> carrierPagoInstruccionesSnapshot;
  final String? fletePagoMetodo;
  final String? fleteComprobantePagoStoragePath;
  final String? fleteComprobantePagoFileName;
  final DateTime? fleteComprobanteSubmittedAt;
  final String? fletePagoEstadoRevision;
  final String? fleteComprobanteRechazoNota;
  final DateTime? fletePagoAprobadoAt;

  final String carrierDecision;
  final DateTime? carrierDecisionAt;
  final String? pickupLocationMode;
  final DateTime? pickupConfirmedAt;
  final String? pickupLabel;
  final String? pickupEstado;
  final String? pickupCiudad;
  final String? pickupDireccion;
  final double? pickupLatitude;
  final double? pickupLongitude;
  final String? pickupMapsUrl;
  final String? pickupLocationId;
  final String? pickupCarrierId;
  final String customerDeliveryMode;
  final Map<String, dynamic> customerDeliverySnapshot;
  final String? customerPickupLocationId;
  bool get customerPickup => customerDeliveryMode == 'PICKUP';
  String get checkoutDeliveryAddress => [
        customerDeliverySnapshot['estado'],
        customerDeliverySnapshot['ciudad'],
        customerDeliverySnapshot['direccion']
      ].whereType<String>().where((s) => s.trim().isNotEmpty).join('\n');

  /// Flete a criterio del proveedor (`null` = aún no definido en el pedido).
  final bool? shippingIncluded;
  final double? shippingCostUsd;
  final double? shippingCostBs;

  bool get shippingConfigured => shippingIncluded != null;

  bool get hasExtraShippingCost =>
      shippingIncluded == false &&
      shippingCostUsd != null &&
      shippingCostUsd! > 0;

  String get shippingSummaryLabel {
    if (shippingIncluded == true) return 'Envío incluido por ${OrderVocab.b2b}';
    if (shippingIncluded == false) {
      final usd = shippingCostUsd;
      if (usd == null) return 'Flete adicional (monto por definir)';
      final usdLabel = '${usd.toStringAsFixed(2)} USD';
      final bs = shippingCostBs;
      if (bs == null) return 'Flete adicional: $usdLabel';
      return 'Flete adicional: $usdLabel · Bs ${bs.toStringAsFixed(2)}';
    }
    return 'Flete: lo define ${OrderVocab.b2b} en el pedido';
  }

  /// Total mercancía + flete (USD/REF).
  double get grandTotalUsd {
    final base = totalRef ?? precioTotal;
    if (shippingIncluded == false && shippingCostUsd != null) {
      return base + shippingCostUsd!;
    }
    return base;
  }

  /// Total mercancía + flete en Bs (si hay tasa o monto congelado).
  double? get grandTotalBs {
    final productBs = precioTotalBsUi;
    if (shippingIncluded == true || shippingIncluded == null) return productBs;
    final ship = shippingCostBs;
    if (productBs == null && ship == null) return null;
    return (productBs ?? 0) + (ship ?? 0);
  }

  bool get hasPickupConfirmed => pickupConfirmedAt != null;

  bool get carrierDecisionResolved =>
      CarrierDecision.isResolved(carrierDecision);

  bool get aliadoDebeDecidirTransportista =>
      !customerPickup &&
      status == TransactionRequestStatus.pedidoListo &&
      carrierDecision == CarrierDecision.pending;

  bool get importadorPuedeConfirmarRecoleccion =>
      !customerPickup &&
      status == TransactionRequestStatus.pedidoListo &&
      carrierDecision != CarrierDecision.pending &&
      importadorTransporteResueltoPorAliado &&
      !hasPickupConfirmed;

  /// Recolección visible solo tras decisión del aliado (elegir, omitir o sin catálogo).
  bool get importadorMuestraSeccionRecoleccion =>
      !customerPickup &&
      status == TransactionRequestStatus.pedidoListo &&
      carrierDecision != CarrierDecision.pending &&
      importadorTransporteResueltoPorAliado;

  bool get importadorTransporteResueltoPorAliado =>
      carrierDecision == CarrierDecision.selected ||
      carrierDecision == CarrierDecision.skipped ||
      carrierDecision == CarrierDecision.notApplicable;

  /// Factura digital del importador (Storage `order-invoices`).
  final String? proveedorFacturaStoragePath;
  final String? proveedorFacturaFileName;
  final DateTime? proveedorFacturaSubmittedAt;
  final String? proveedorFacturaUploadedBy;
  final String? proveedorFacturaUploadedByRole;
  final DateTime? proveedorFacturaRevisadaAt;
  final String? proveedorFacturaRevisadaPor;

  /// Factura emitida por B2B para la tienda (archivo propio; no es la del proveedor).
  final String? facturaB2bStoragePath;
  final String? facturaB2bFileName;
  final DateTime? facturaB2bUploadedAt;

  /// Admin envió/liberó la factura B2B a la tienda minorista.
  final DateTime? facturaB2bLiberadaAt;
  final String? facturaB2bLiberadaPor;
  final String? facturaB2bLiberadaNota;

  /// Estimación de tránsito (registra B2B Conecta al pasar a `en_transito`).
  final int? transitEtaDays;
  final int? transitEtaHours;
  final DateTime? transitEtaSetAt;

  /// Pago del aliado: método, comprobante (`order-payment-proofs`) y revisión.
  final String? pagoMetodo;
  final String? comprobantePagoStoragePath;
  final String? comprobantePagoFileName;
  final DateTime? comprobantePagoSubmittedAt;
  final String? pagoEstadoRevision;
  final String? pagoComprobanteRechazoNota;
  final DateTime? pagoAprobadoAt;

  /// Foto respaldo de cobro en efectivo (`order-payment-proofs`), registra B2B Conecta.
  final String? efectivoRespaldoStoragePath;
  final String? efectivoRespaldoFileName;
  final DateTime? efectivoRespaldoSubmittedAt;

  /// Destino de entrega para esta orden (perfil fiscal u otro + Maps opcional).
  final bool destinoEntregaUsaPerfil;
  final String? destinoEntregaTexto;
  final String? destinoEntregaMapsUrl;

  /// URL de Google Maps de la ruta publicada por B2B Conecta (visible en tránsito).
  final String? adminRutaMapsUrl;

  /// A6: nota de entrega vs factura fiscal; `null` hasta que el aliado elija.
  final String? documentTypePreference;

  final int? aliadoExperienceStars;
  final String? aliadoExperienceComment;
  final DateTime? aliadoExperienceSubmittedAt;

  /// Tasa BCV fijada al confirmar el pedido (VES por unidad REF). Cálculos de negocio en REF.
  final double? tasaBcvSnapshot;

  /// Moneda elegida en el carrito: `DIVISAS` o `BOLIVARES`.
  final String? metodoPagoMoneda;
  final Map<String, dynamic> pagoDeclaracion;

  /// Tasa BCV congelada al confirmar (`transaction_requests.tasa_bcv_aplicada`).
  final double? tasaBcvAplicada;

  /// Si no es null, un admin ya reaplicó la tasa vigente una vez.
  final DateTime? tasaBcvRecalcAt;

  /// Confirmación de reserva del mayorista (Administración). Independiente de tasa/cotización.
  final DateTime? reservaConfirmadaAt;

  /// Vencimiento de la reserva de mercancía (no es vigencia de precio/tasa Bs).
  final DateTime? reservaVenceAt;

  final String? reservaConfirmadaPor;
  final String? reservaNota;

  /// Nota aparte: vigencia de cotización/precio o tasa; no confundir con [reservaVenceAt].
  final String? cotizacionVigenciaNota;

  /// Propuesta vigente de reserva en chat privado Admin ↔ Importador.
  final String? reservaPropuestaId;
  final String? reservaPropuestaEstado;
  final DateTime? reservaPropuestaVenceAt;
  final DateTime? reservaPropuestaRespondidaAt;
  final String? reservaPropuestaRechazoNota;

  /// Condición de pago al proveedor (Admin): por_acordar | antes_del_retiro | despues_de_entrega.
  final String? proveedorPagoCondicion;
  final String? proveedorPagoCondicionNota;
  final DateTime? proveedorPagoCondicionAt;
  final String? proveedorPagoCondicionPor;

  /// Hito de exigibilidad (solo despues_de_entrega).
  final String? proveedorPagoHito;
  final DateTime? proveedorPagoHitoFecha;

  /// Confirmación de que Admin pagó al proveedor.
  final DateTime? proveedorPagoConfirmadoAt;
  final String? proveedorPagoConfirmadoPor;
  final String? proveedorPagoConfirmadoNota;

  /// Referencia bancaria / operación del pago B2B → proveedor.
  final String? proveedorPagoReferencia;

  /// Comprobante Admin (Storage); no visible al minorista.
  final String? proveedorPagoComprobanteStoragePath;
  final String? proveedorPagoComprobanteFileName;
  final String? proveedorPagoSubmissionId;

  /// Revisión del mayorista: pendiente | recibido | rechazado | diferencia.
  final String? proveedorPagoRevisionEstado;
  final DateTime? proveedorPagoRevisionAt;
  final String? proveedorPagoRevisionPor;
  final String? proveedorPagoRevisionNota;
  final String? proveedorPagoComprobantePrevStoragePath;
  final String? proveedorPagoComprobantePrevFileName;

  /// Condición de cobro a la tienda (Admin): anticipado | contra_entrega.
  final String? minoristaPagoCondicion;
  final String? minoristaPagoCondicionNota;
  final DateTime? minoristaPagoCondicionAt;
  final String? minoristaPagoCondicionPor;

  /// Nota de transporte/despacho registrada por Administración.
  final String? transporteAsignacionNota;
  final DateTime? transporteAsignacionAt;
  final String? transporteAsignacionPor;

  /// Entrega física fallida (intento); no confirma recepción ni cobros.
  final DateTime? entregaFallidaAt;
  final String? entregaFallidaNota;
  final String? entregaFallidaPor;

  /// Denorm Admin: incidencias abiertas.
  final bool incidenciaEntregaFallidaAbierta;
  final bool incidenciaSinCobroAbierta;

  /// BCV reference total, independent of a new order's USD payment incentive.
  final double? totalRef;

  /// Total en bolívares congelado: precio REF de la línea × [tasaBcvAplicada].
  final double? totalBs;

  final List<OrderItemModel> importerViewOrderItems;

  /// URL pública de factura / documento del importador (`transaction_requests.factura_url`).
  final String? facturaUrl;

  /// Varios ítems del mismo carrito comparten este UUID (`transaction_requests.checkout_group_id`).
  final String? checkoutGroupId;

  /// Conservado si la línea se desvinculó del carrito al cancelar/rechazar (`checkout_group_id` pasa a null).
  final String? originalCheckoutGroupId;

  /// Operador importador que aprueba pago / primera gestión auditada (`transaction_requests.confirmado_por`).
  final String? confirmadoPor;

  /// Tasa B2B Conecta al checkout (fracción; 0.05 = 5 %).
  final double commissionRateSnapshot;

  /// Comisión devengada al marcar Recibido (Minuta #7 C1).
  final double? comisionDevengadaUsd;
  final DateTime? comisionDevengadaAt;
  final String? commissionSettlementId;

  /// Propuesta formal de menos unidades (`pendiente_aliado` hasta respuesta del aliado).
  final String? qtyAdjustmentStatus;
  final String? qtyAdjustmentProposalId;
  final Map<String,dynamic>? proposalCatalogSummary;
  final int? qtyAdjustmentOffered;
  final String? qtyAdjustmentNote;
  final int? qtyAdjustmentSolicitadaSnapshot;

  /// Partida retirada o sustituida al aceptar un ajuste de cantidad (`status = rechazado`,
  /// `qty_adjustment_status = aceptado`, `qty_adjustment_offered = 0`).
  /// Se conserva en historial para trazabilidad pero queda fuera del pedido activo.
  bool get isRetiredByQtyAdjustment =>
      status == TransactionRequestStatus.rechazado &&
      qtyAdjustmentStatus == QtyAdjustmentStatus.aceptado &&
      qtyAdjustmentOffered == 0;
  final String? promoCampaignId;
  final String? promoCampaignDisplayTitle;

  /// Reglas comerciales vigentes del producto (join `products.discount_rules`).
  final Map<String, dynamic>? productDiscountRules;

  bool get bajoPromocionCatalogo =>
      promoCampaignId != null && promoCampaignId!.trim().isNotEmpty;

  bool get hasCheckoutPriceSnapshot =>
      discountRules?['checkout_pricing_version']?.toString() == '1';

  bool get hasAppliedVolumeDiscount =>
      (appliedVolumeDiscountPctFromSnapshot(discountRules) ?? 0) > 0;

  String get amountCurrencyLabel =>
      hasCheckoutPriceSnapshot && metodoPagoMoneda == 'DIVISAS' ? 'USD' : 'REF';

  double get refBaseTotalForPago => OrderPaymentPricing.refBaseTotal(
        precioTotal: precioTotal,
        precioBaseAliadoTotal: precioBaseAliadoTotal,
      );

  List<String> get metodosPagoPermitidos => PagoMetodo.filterByImporterAccepted(
        ownerAcceptedPagoMetodos,
        pagoSoloDivisas: ownerPagoSoloDivisas,
      )
          .where((method) =>
              !hasCheckoutPriceSnapshot ||
              (metodoPagoMoneda == 'DIVISAS'
                  ? PagoMetodo.qualifiesForUsdDiscount(method)
                  : PagoMetodo.isBolivares(method)))
          .toList();

  String? pagoInstruccionesImportadorFor(String? metodo) =>
      PagoMetodoInstrucciones.forMetodo(ownerPagoMetodoInstrucciones, metodo);

  /// Snapshot del pedido o, si falta el % divisas, reglas actuales del producto.
  Map<String, dynamic>? get effectiveDiscountRulesForPago {
    if (hasCheckoutPriceSnapshot) return const {};
    if (parseUsdPaymentDiscountPct(discountRules) != null) {
      return discountRules;
    }
    if (parseUsdPaymentDiscountPct(productDiscountRules) != null) {
      return productDiscountRules;
    }
    return discountRules ?? productDiscountRules;
  }

  bool get tieneDescuentoDivisasDisponible =>
      !ownerPagoSoloDivisas &&
      parseUsdPaymentDiscountPct(effectiveDiscountRulesForPago) != null;

  double totalForPagoMetodo(String? metodo) =>
      OrderPaymentPricing.totalForPagoMetodo(
        refBaseTotal: refBaseTotalForPago,
        discountRules: effectiveDiscountRulesForPago,
        pagoMetodo: metodo,
        ownerPagoSoloDivisas: ownerPagoSoloDivisas,
      );

  /// Tras registrar comprobante con método en divisas/efectivo con descuento.
  bool get tieneDescuentoDivisasAplicadoEnPedido {
    if (!PagoMetodo.qualifiesForUsdDiscount(pagoMetodo)) return false;
    return precioTotal < refBaseTotalForPago - 0.0001;
  }

  String get promoCampaignEtiqueta {
    final t = promoCampaignDisplayTitle?.trim();
    if (t != null && t.isNotEmpty) return t;
    return 'Promoción';
  }

  bool get qtyAdjustmentEnRevisionB2b =>
      qtyAdjustmentStatus == QtyAdjustmentStatus.enRevisionB2b;

  bool get qtyAdjustmentCorreccionProveedor =>
      qtyAdjustmentStatus == QtyAdjustmentStatus.correccionProveedor;

  bool get qtyAdjustmentPendienteAliado =>
      qtyAdjustmentStatus == QtyAdjustmentStatus.pendienteAliado;

  bool get qtyAdjustmentRechazadoAliado =>
      qtyAdjustmentStatus == QtyAdjustmentStatus.rechazadoAliado;

  bool get qtyAdjustmentAbierto =>
      QtyAdjustmentStatus.isOpen(qtyAdjustmentStatus);

  /// Comisión estimada sobre el total (referencia antes del devengo).
  double get comisionEstimadaUsd =>
      (precioTotal * commissionRateSnapshot * 100).round() / 100;

  bool get comisionDevengada =>
      comisionDevengadaAt != null && (comisionDevengadaUsd ?? 0) > 0;

  /// Reglas comerciales snapshot JSON al checkout (p. ej. tramos por volumen).
  final Map<String, dynamic>? discountRules;

  /// El aliado puede confirmar recepción cuando el pedido está en tránsito o enviado.
  bool get puedeConfirmarRecepcionAliado =>
      (customerPickup && status == TransactionRequestStatus.pedidoListo) ||
      status == TransactionRequestStatus.enTransito ||
      status == TransactionRequestStatus.enviado;

  int get _etaDaysCoalesced => transitEtaDays ?? 0;
  int get _etaHoursCoalesced => transitEtaHours ?? 0;

  /// Hay al menos un día o una hora de ETA registrada.
  bool get hasTransitEta => _etaDaysCoalesced > 0 || _etaHoursCoalesced > 0;

  bool get hasAdminRutaMapsUrl =>
      adminRutaMapsUrl != null && adminRutaMapsUrl!.trim().isNotEmpty;

  /// Texto breve en español, p. ej. «2 días y 4 horas» o «6 horas».
  String? get transitEtaResumenEs {
    if (!hasTransitEta) return null;
    final parts = <String>[];
    final d = _etaDaysCoalesced;
    final h = _etaHoursCoalesced;
    if (d > 0) {
      parts.add(d == 1 ? '1 día' : '$d días');
    }
    if (h > 0) {
      parts.add(h == 1 ? '1 hora' : '$h horas');
    }
    return parts.join(' y ');
  }

  bool get hasProveedorFactura =>
      proveedorFacturaStoragePath != null &&
      proveedorFacturaStoragePath!.trim().isNotEmpty;

  bool get hasFacturaB2bArchivo =>
      facturaB2bStoragePath != null &&
      facturaB2bStoragePath!.trim().isNotEmpty;

  /// Factura B2B visible para la tienda (archivo propio + liberación Admin).
  bool get hasFacturaB2bParaMinorista =>
      hasFacturaB2bArchivo && facturaB2bLiberadaAt != null;

  /// Liberada en el pasado sin archivo B2B propio (no reclasificar).
  bool get facturaB2bLiberacionAmbiguoHistorico =>
      facturaB2bLiberadaAt != null && !hasFacturaB2bArchivo;

  bool get facturaB2bPendienteLiberacion =>
      hasFacturaB2bArchivo && facturaB2bLiberadaAt == null;

  bool get facturaB2bFaltaArchivo => !hasFacturaB2bArchivo;

  bool get hasFleteFactura =>
      fleteFacturaStoragePath != null &&
      fleteFacturaStoragePath!.trim().isNotEmpty;

  bool get hasImporterCarrierSelected =>
      importerCarrierId != null && importerCarrierId!.trim().isNotEmpty;

  bool get carrierFletePagoSeparado =>
      carrierFletePagoModoSnapshot == CarrierFletePagoModo.pagoSeparado;

  bool get aliadoMuestraSeccionFleteSeparado =>
      hasImporterCarrierSelected &&
      carrierFletePagoSeparado &&
      status != TransactionRequestStatus.rechazado;

  bool get hasFleteComprobantePago =>
      fleteComprobantePagoStoragePath != null &&
      fleteComprobantePagoStoragePath!.trim().isNotEmpty;

  String get fletePagoEstadoRevisionEfectivo {
    final r = fletePagoEstadoRevision?.trim();
    if (r == null || r.isEmpty) return PagoRevisionEstado.pendiente;
    return r;
  }

  bool get fletePagoAprobadoPorImportador =>
      fletePagoEstadoRevisionEfectivo == PagoRevisionEstado.aprobado;

  List<String> get metodosFletePagoPermitidos =>
      PagoMetodo.filterByImporterAccepted(carrierAcceptedPagoMetodosEffective);

  List<String>? get carrierAcceptedPagoMetodosEffective {
    final snap = carrierAcceptedPagoMetodosSnapshot;
    if (snap != null && snap.isNotEmpty) return snap;
    return carrierAcceptedPagoMetodos;
  }

  Map<String, String> get carrierPagoInstruccionesEffective {
    if (carrierPagoInstruccionesSnapshot.isNotEmpty) {
      return carrierPagoInstruccionesSnapshot;
    }
    return carrierPagoMetodoInstrucciones;
  }

  String? get carrierDisplayCompanyName {
    final snap = carrierCompanyNameSnapshot?.trim();
    if (snap != null && snap.isNotEmpty) return snap;
    return carrierCompanyName?.trim();
  }

  String? pagoInstruccionesCarrierFor(String? metodo) =>
      PagoMetodoInstrucciones.forMetodo(
          carrierPagoInstruccionesEffective, metodo);

  bool get aliadoPuedeElegirTransportista =>
      status == TransactionRequestStatus.pedidoListo &&
      carrierDecision == CarrierDecision.pending;

  /// Negocio nota vs factura fiscal: solo en el chat con el importador (sin selector en app).
  bool get aliadoDebeElegirDocumentTypeAntesDePago => false;

  bool get hasComprobantePago =>
      comprobantePagoStoragePath != null &&
      comprobantePagoStoragePath!.trim().isNotEmpty;

  bool get hasEfectivoRespaldo =>
      efectivoRespaldoStoragePath != null &&
      efectivoRespaldoStoragePath!.trim().isNotEmpty;

  /// Factura B2B liberada y/o comprobante de la tienda (venta al minorista).
  bool get tieneDocumentacionFacturaPago =>
      hasFacturaB2bParaMinorista || hasComprobantePago;

  /// Pedido entregado con venta documentada sin pago de la tienda aprobado.
  bool get pagoImportadorPendienteTrasEntrega {
    if (status != TransactionRequestStatus.entregado) return false;
    if (!hasFacturaB2bParaMinorista && !esPagoContraEntrega) return false;
    final pe = pagoEstadoRevision?.trim();
    if (pe == PagoRevisionEstado.aprobado) return false;
    return true;
  }

  /// Pedido entregado con factura de flete (pago separado) sin aprobación del importador.
  bool get pagoFletePendienteTrasEntrega {
    if (status != TransactionRequestStatus.entregado) return false;
    if (!carrierFletePagoSeparado) return false;
    if (!hasFleteFactura) return false;
    return !fletePagoAprobadoPorImportador;
  }

  /// Pedido entregado con alguna factura asociada sin pagar por completo.
  bool get pagoMotolinkPendienteTrasEntrega =>
      pagoImportadorPendienteTrasEntrega || pagoFletePendienteTrasEntrega;

  /// En tránsito (o legado enviado) con factura B2B / flete sin pago completo.
  bool get pagoMotolinkPendienteEnTransito {
    if (status != TransactionRequestStatus.enTransito &&
        status != TransactionRequestStatus.enviado) {
      return false;
    }
    if (hasFacturaB2bParaMinorista || esPagoContraEntrega) {
      final pe = pagoEstadoRevision?.trim();
      if (pe != PagoRevisionEstado.aprobado) return true;
    }
    if (carrierFletePagoSeparado &&
        hasFleteFactura &&
        !fletePagoAprobadoPorImportador) {
      return true;
    }
    return false;
  }

  /// Entregado, con el pago de la tienda a B2B aprobado.
  bool get pedidoEntregadoYPagado {
    if (status != TransactionRequestStatus.entregado) return false;
    if (pagoEstadoRevision?.trim() != PagoRevisionEstado.aprobado) return false;
    if (carrierFletePagoSeparado &&
        hasFleteFactura &&
        !fletePagoAprobadoPorImportador) {
      return false;
    }
    return true;
  }

  /// Tras entrega, pago aún no aprobado y ya transcurrieron 3+ días hábiles (excl. sáb/dom) desde el día de entrega.
  bool get pagoPendienteRiesgoCuentaTresDiasHabiles {
    if (!pagoMotolinkPendienteTrasEntrega) return false;
    final at = atEntregado;
    if (at == null) return false;
    return businessDaysElapsedAfterUtcDate(at.toUtc()) >= 3;
  }

  /// Entregado con pago aún no aprobado (morosidad operativa).
  bool get esPedidoMoroso => pagoMotolinkPendienteTrasEntrega;

  /// Total en bolívares. Si el pedido congeló [totalBs], ese monto manda.
  double? get precioTotalBsUi {
    if (totalBs != null) return totalBs;
    final rate = tasaBcvAplicada ?? tasaBcvSnapshot;
    if (rate == null) return null;
    return precioTotal * rate;
  }

  /// Admin: aún no se usó el recálculo único de tasa.
  bool get tasaBcvRecalcDisponible => tasaBcvRecalcAt == null;

  /// Hay reserva registrada (confirmación y/o vencimiento).
  bool get tieneReservaRegistrada =>
      reservaConfirmadaAt != null || reservaVenceAt != null;

  /// Reserva con vencimiento ya pasado → exige reconfirmación antes de despacho.
  bool get reservaVencida {
    final vence = reservaVenceAt;
    if (vence == null) return false;
    return vence.toUtc().isBefore(DateTime.now().toUtc());
  }

  /// Reserva activa (registrada y no vencida).
  bool get reservaVigente =>
      tieneReservaRegistrada && !reservaVencida;

  /// Propuesta de reserva enviada por Admin, esperando respuesta del importador.
  bool get reservaPropuestaPendiente =>
      reservaPropuestaEstado?.trim().toLowerCase() == 'pendiente';

  bool get canRespondToReservation =>
      reservaPropuestaPendiente &&
      (reservaPropuestaId?.trim().isNotEmpty ?? false) &&
      (reservaPropuestaVenceAt?.isAfter(DateTime.now()) ?? false) &&
      status != TransactionRequestStatus.rechazado &&
      status != TransactionRequestStatus.entregado &&
      !isRetiredByQtyAdjustment;

  /// Propuesta de reserva aceptada por el importador y vigente (fecha bloqueada).
  bool get reservaAceptadaBloqueada =>
      reservaPropuestaEstado?.trim().toLowerCase() == 'aceptada' &&
      !reservaVencida;

  /// Propuesta de reserva rechazada por el importador (Admin puede proponer otra fecha).
  bool get reservaPropuestaRechazada =>
      reservaPropuestaEstado?.trim().toLowerCase() == 'rechazada';

  /// Factura del importador cargada en modo asistido por B2B (conserva autoría real).
  bool get proveedorFacturaCargadaPorB2b =>
      proveedorFacturaUploadedByRole?.trim().toLowerCase() == 'administrador';

  /// Admin confirmó recepción/revisión de la factura del importador (no registra pago).
  bool get proveedorFacturaRevisada => proveedorFacturaRevisadaAt != null;

  /// Factura y comprobante B2B → proveedor bloqueados en solo lectura tras confirmación del importador.
  bool get proveedorCompraBloqueada => proveedorPagoRecibidoPorMayorista;

  bool get tieneProveedorPagoCondicion =>
      proveedorPagoCondicion != null &&
      proveedorPagoCondicion!.trim().isNotEmpty;

  bool get proveedorPagoConfirmado => proveedorPagoConfirmadoAt != null;

  bool get hasProveedorPagoComprobante =>
      proveedorPagoComprobanteStoragePath != null &&
      proveedorPagoComprobanteStoragePath!.trim().isNotEmpty;

  /// Admin registró pago y hay algo que el mayorista debe revisar.
  bool get proveedorPagoPendienteRevisionMayorista =>
      proveedorPagoConfirmado &&
      (proveedorPagoRevisionEstado == null ||
          proveedorPagoRevisionEstado!.trim().isEmpty ||
          proveedorPagoRevisionEstado!.trim().toLowerCase() == 'pendiente');

  bool get proveedorPagoRecibidoPorMayorista =>
      proveedorPagoRevisionEstado?.trim().toLowerCase() == 'recibido';

  bool get proveedorPagoDiferenciaReportada {
    final s = proveedorPagoRevisionEstado?.trim().toLowerCase();
    return s == 'rechazado' || s == 'diferencia';
  }

  /// Cobro a la tienda al recibir. Default intermediado: contra entrega.
  bool get esPagoContraEntrega {
    final c = minoristaPagoCondicion?.trim();
    if (c == null || c.isEmpty) return true;
    return c == 'contra_entrega';
  }

  bool get tieneTransporteAsignadoPorAdmin =>
      transporteAsignacionAt != null ||
      (transporteAsignacionNota != null &&
          transporteAsignacionNota!.trim().isNotEmpty) ||
      (carrierDecision == CarrierDecision.selected &&
          transporteAsignacionPor != null);

  /// Hito 1: entrega física al minorista (status entregado).
  bool get hitoEntregaFisicaConfirmada =>
      status == TransactionRequestStatus.entregado;

  /// Hito 2: cobro al minorista confirmado por B2B (independiente de la entrega).
  bool get hitoCobroMinoristaConfirmado =>
      pagoEstadoRevisionEfectivo == PagoRevisionEstado.aprobado;

  /// Hito 3: pago de B2B al proveedor (independiente de entrega y cobro).
  bool get hitoPagoProveedorConfirmado => proveedorPagoConfirmado;

  bool get entregaFisicaSinCobro =>
      hitoEntregaFisicaConfirmada && !hitoCobroMinoristaConfirmado;

  bool get tieneEntregaFallidaRegistrada => entregaFallidaAt != null;

  bool get tieneIncidenciaAdminAbierta =>
      incidenciaEntregaFallidaAbierta || incidenciaSinCobroAbierta;

  /// Motivo de bloqueo de autorización de retiro (UI Admin); null si puede autorizar.
  ///
  /// La UI de «Condición para autorizar retiro» está retirada del flujo activo.
  /// Solo bloquea cuando hay un acuerdo histórico «Antes del retiro» sin pago
  /// confirmado, o reserva vencida. «Por acordar» / sin condición ya no bloquea
  /// ni convierte el pago al mayorista en prepago obligatorio.
  String? get bloqueoAutorizacionRetiro {
    if (reservaVencida) {
      return 'La reserva está vencida. Reconfirme disponibilidad antes de autorizar el retiro.';
    }
    final cond = proveedorPagoCondicion?.trim();
    if (cond == null || cond.isEmpty || cond == 'por_acordar') {
      return null;
    }
    if (cond == 'antes_del_retiro' && !proveedorPagoConfirmado) {
      return 'Condición histórica «Antes del retiro»: confirme el pago al proveedor.';
    }
    // «Después de la entrega» e hitos incompletos no bloquean el tránsito.
    return null;
  }

  bool get puedeAutorizarRetiro => bloqueoAutorizacionRetiro == null;

  /// Admin: la tasa congelada difiere de [liveRate] (tolerancia BCV).
  bool tasaBcvDesactualizadaRespecto(double? liveRate) {
    if (liveRate == null || liveRate <= 0) return false;
    final frozen = tasaBcvAplicada;
    if (frozen == null || frozen <= 0) return false;
    return (frozen - liveRate).abs() > 0.00005;
  }

  /// Aliado: puede cancelar mientras el pedido sigue pendiente de gestión del importador.
  bool get aliadoPuedeCancelarAntesDeGestionImportadores =>
      aliadoPuedeCancelarHastaFacturaProveedor;

  /// Distingue registros históricos cerrados pre-mediación del flujo intermediado
  /// (paridad con `public._tr_is_historical_pre_mediation`).
  bool get esPedidoHistoricoPreMediacion =>
      (status == TransactionRequestStatus.entregado ||
          status == TransactionRequestStatus.rechazado) &&
      facturaB2bLiberadaAt != null &&
      !hasFacturaB2bArchivo &&
      (proveedorPagoCondicion?.trim().isEmpty ?? true) &&
      !hasProveedorPagoComprobante &&
      reservaConfirmadaAt == null &&
      transporteAsignacionAt == null;

  /// Pedido operado bajo flujo intermediado B2B Conecta.
  bool get esPedidoIntermediado => !esPedidoHistoricoPreMediacion;

  /// Factura del proveedor ya cargada en el pedido.
  bool get tieneProveedorFacturaEmitida =>
      proveedorFacturaStoragePath != null &&
      proveedorFacturaStoragePath!.trim().isNotEmpty;

  /// Aliado: cancelar mientras la venta aún no tiene factura B2B liberada
  /// (no depende de documentos internos del mayorista).
  bool get aliadoPuedeCancelarHastaFacturaProveedor =>
      !hasFacturaB2bParaMinorista &&
      status != TransactionRequestStatus.entregado &&
      status != TransactionRequestStatus.enTransito &&
      status != TransactionRequestStatus.enviado &&
      status != TransactionRequestStatus.rechazado &&
      !anuladoPorMotolink &&
      !qtyAdjustmentAbierto;

  /// Distingue rechazo inicial, anulación B2B Conecta (post-aprobación) y cancelación por aliado.
  String statusLabelEs({bool aliadoViewer = false}) {
    if (status == TransactionRequestStatus.rechazado && canceladoPorAliado) {
      return aliadoViewer
          ? 'Cancelada por usted'
          : 'Cancelada por la tienda minorista';
    }
    if (status == TransactionRequestStatus.rechazado &&
        canceladoPorImportador) {
      return aliadoViewer
          ? 'Cancelada por ${OrderVocab.b2bShort}'
          : 'Cancelada por el proveedor';
    }
    if (status == TransactionRequestStatus.rechazado && anuladoPorMotolink) {
      return 'Anulada por B2B Conecta';
    }
    if (aliadoViewer && status == TransactionRequestStatus.entregado) {
      return 'Recibido';
    }
    return TransactionRequestStatus.labelEs(status);
  }

  /// Etiqueta visible en listas y chips; incluye «Moroso» hasta aprobar el pago.
  String statusLabelConMorosidad({bool aliadoViewer = false}) {
    final base = statusLabelEs(aliadoViewer: aliadoViewer);
    if (!esPedidoMoroso) return base;
    if (base.contains(OrderVocab.chipPagoPendiente)) return base;
    return '$base${OrderStatusFlowCopy.morosoListSuffix}';
  }

  /// Admin puede anular con motivo: alineado a `admin_anula_pedido_por_motolink` (no pendiente ni entregado).
  bool get motolinkPuedeAnularComoAdmin {
    return TransactionRequestStatus.adminAnulablePorMotolinkStatuses
        .contains(status);
  }

  // The server rechecks the account, the order and any payment under lock.
  bool get puedeAnularPorCuentaSuspendida =>
      aliadoAccessSuspended &&
      status == TransactionRequestStatus.pendiente &&
      !hasBillingOrPaymentForSuspendedCancellation;

  bool get hasBillingOrPaymentForSuspendedCancellation =>
      hasFacturaB2bArchivo ||
      hasFacturaB2bParaMinorista ||
      hasComprobantePago ||
      comprobantePagoSubmittedAt != null ||
      pagoAprobadoAt != null ||
      pagoEstadoRevisionEfectivo == PagoRevisionEstado.enRevision ||
      pagoEstadoRevisionEfectivo == PagoRevisionEstado.aprobado ||
      (efectivoRespaldoStoragePath?.trim().isNotEmpty ?? false) ||
      efectivoRespaldoSubmittedAt != null ||
      hasFleteFactura ||
      fleteFacturaSubmittedAt != null ||
      hasFleteComprobantePago ||
      fleteComprobanteSubmittedAt != null ||
      fletePagoAprobadoAt != null ||
      fletePagoEstadoRevisionEfectivo == PagoRevisionEstado.enRevision ||
      fletePagoAprobadoPorImportador ||
      creditoAplicadoMonto > 0;

  /// Ubicación de recolección (snapshot confirmado o perfil importador).
  String? get ownerUbicacionFiscalMultilineaEs {
    if (hasPickupConfirmed) {
      final parts = <String>[];
      final label = pickupLabel?.trim();
      final e = pickupEstado?.trim();
      final c = pickupCiudad?.trim();
      final d = pickupDireccion?.trim();
      if (label != null && label.isNotEmpty) parts.add(label);
      if (e != null && e.isNotEmpty) parts.add(e);
      if (c != null && c.isNotEmpty) parts.add(c);
      if (d != null && d.isNotEmpty) parts.add(d);
      if (parts.isNotEmpty) return parts.join('\n');
    }
    final parts = <String>[];
    final e = ownerEstado?.trim();
    final c = ownerCiudad?.trim();
    final d = ownerDireccion?.trim();
    if (e != null && e.isNotEmpty) parts.add(e);
    if (c != null && c.isNotEmpty) parts.add(c);
    if (d != null && d.isNotEmpty) parts.add(d);
    if (parts.isEmpty) return null;
    return parts.join('\n');
  }

  /// Una línea para URLs de mapas / geocodificación (origen recolección).
  String get ownerUbicacionUnaLineaParaMapa {
    if (hasPickupConfirmed) {
      final m = pickupDireccion?.trim();
      if (m != null && m.isNotEmpty) {
        final city = pickupCiudad?.trim();
        final state = pickupEstado?.trim();
        final extra =
            [city, state].whereType<String>().where((s) => s.isNotEmpty);
        if (extra.isNotEmpty) {
          return '$m, ${extra.join(', ')}';
        }
        return m;
      }
      final label = pickupLabel?.trim();
      if (label != null && label.isNotEmpty) return label;
    }
    final m = ownerUbicacionFiscalMultilineaEs?.trim();
    if (m != null && m.isNotEmpty) {
      return m.replaceAll('\n', ', ');
    }
    final bn = ownerBusinessName?.trim();
    if (bn != null && bn.isNotEmpty) return bn;
    return 'Almacén importador';
  }

  /// Texto breve de proveedor(es) importador para la línea de tiempo (p. ej. admin).
  String? get resumenProveedoresLineaTimeline {
    final o = ownerBusinessName?.trim();
    if (o != null && o.isNotEmpty) return o;
    return null;
  }

  int get totalUnidadesAliado => cantidad;

  int get lineasProductoCount => 1;

  List<OrderItemModel> orderItemsParaVistaImportador(String? importadorUserId) {
    if (importerViewOrderItems.isNotEmpty) return importerViewOrderItems;
    return const <OrderItemModel>[];
  }

  /// Partidas para desglose en pantalla (order_items o datos de la fila).
  List<PedidoProductoLineUi> lineasProductoDesglose({
    String? forImportadorUserId,
  }) {
    final items = orderItemsParaVistaImportador(forImportadorUserId);
    if (items.isNotEmpty) {
      return items.map(PedidoProductoLineUi.fromOrderItem).toList();
    }
    final nm = productName?.trim();
    return [
      PedidoProductoLineUi(
        nombre: (nm != null && nm.isNotEmpty) ? nm : 'Producto',
        sku: productSku,
        cantidad: cantidad,
        precioRef: precioTotal,
        imageUrl: productCoverImageUrl(productImageUrls),
      ),
    ];
  }

  /// Cabecera corta para fichas importador con desglose por líneas.
  String tituloPedidoImportador(List<OrderItemModel> lines) {
    if (lines.isEmpty) {
      final p = productName?.trim();
      if (p != null && p.isNotEmpty) return p;
      return 'Producto';
    }
    if (lines.length == 1) {
      final n = lines.first.productName?.trim();
      if (n != null && n.isNotEmpty) return n;
      return '1 partida';
    }
    final names = lines
        .map((e) => e.productName?.trim())
        .whereType<String>()
        .where((n) => n.isNotEmpty)
        .take(2)
        .toList();
    if (names.length >= 2) {
      return '${names[0]} · ${names[1]}'
          '${lines.length > 2 ? ' +${lines.length - 2}' : ''}';
    }
    if (names.length == 1) return '${names[0]} +${lines.length - 1} más';
    return '${lines.length} partidas';
  }

  int totalUnidadesImportador(List<OrderItemModel> lines) {
    if (lines.isEmpty) return cantidad;
    return lines.fold<int>(0, (a, e) => a + e.cantidad);
  }

  /// Cabecera en listas y resumen: evita «multi-importador» cuando solo hay un almacén (`sub_orders`).
  String get tituloFichaPrincipalPedido {
    final p = productName?.trim();
    if (p != null && p.isNotEmpty) return p;
    return 'Producto';
  }

  List<String> get nombresProductosOrdenAliado {
    final p = productName?.trim();
    return (p != null && p.isNotEmpty) ? <String>[p] : <String>[];
  }

  /// Productos en cabeceras de lista (aliado): nombres reales, no solo el almacén.
  String get etiquetaProductoAliado {
    final names = nombresProductosOrdenAliado;
    if (names.isNotEmpty) {
      if (names.length == 1) return names.first;
      return '${names[0]} · ${names[1]}${names.length > 2 ? ' +${names.length - 2}' : ''}';
    }
    final p = productName?.trim();
    if (p != null && p.isNotEmpty) return p;
    return 'Producto';
  }

  /// Producto(s) en cabeceras de lista (importador): partidas del subpedido o nombre en fila.
  String etiquetaProductoImportador(String? importadorUserId) {
    final lines = orderItemsParaVistaImportador(importadorUserId);
    if (lines.isNotEmpty) {
      return tituloPedidoImportador(lines);
    }
    final p = productName?.trim();
    if (p != null && p.isNotEmpty) return p;
    return 'Producto';
  }

  /// Identificación en el flujo del pedido (importador): **ítem(s)** primero, almacén después.
  /// Si hay origen interno, lo anexa sin duplicar el resumen general del pedido.
  String etiquetaGestionLineaImportador(String? importadorUserId) {
    final prod = etiquetaProductoImportador(importadorUserId);
    final source = sourceSupplier;
    if (source != null && source.isNotEmpty && !prod.contains(source)) {
      return '$prod · ${CatalogSellerIdentity.sourceSupplierLabel(source)}';
    }
    final imp = ownerBusinessName?.trim();
    if (imp != null && imp.isNotEmpty && imp != prod && !prod.contains(imp)) {
      return '$prod · $imp';
    }
    return prod;
  }

  /// Identificación en el flujo (aliado): **ítem(s) solicitados** primero, importador después.
  /// Usa [displaySupplierName] (puede ser B2B Conecta) sin exponer origen interno.
  String etiquetaGestionLineaAliado() {
    final prod = etiquetaProductoAliado;
    final imp = displaySupplierName;
    if (imp.isNotEmpty && !prod.contains(imp)) {
      return '$prod · $imp';
    }
    return prod;
  }

  /// Título de estructura para la ficha admin: distingue N importadores vs 1 importador y M productos.
  String get estructuraPedidoAdminBreve =>
      'Un importador · 1 partida (producto en catálogo)';

  /// Dirección fiscal del aliado cuando el pedido usa perfil (texto multilínea).
  String? get aliadoDireccionFiscalMultilineaEs {
    if (!destinoEntregaUsaPerfil) return null;
    final parts = <String>[];
    final e = aliadoEstado?.trim();
    final c = aliadoCiudad?.trim();
    final d = aliadoDireccion?.trim();
    if (e != null && e.isNotEmpty) parts.add(e);
    if (c != null && c.isNotEmpty) parts.add(c);
    if (d != null && d.isNotEmpty) parts.add(d);
    if (parts.isEmpty) return null;
    return parts.join('\n');
  }

  /// Texto de destino de entrega (Bloque A2: fiscal o alternativo).
  String get destinoEntregaTextoParaMapa {
    if (checkoutDeliveryAddress.isNotEmpty) {
      return checkoutDeliveryAddress.replaceAll('\n', ', ');
    }
    if (destinoEntregaUsaPerfil) {
      return aliadoDireccionFiscalMultilineaEs?.trim().isNotEmpty == true
          ? aliadoDireccionFiscalMultilineaEs!.replaceAll('\n', ', ')
          : 'Dirección fiscal de la tienda minorista';
    }
    final t = destinoEntregaTexto?.trim();
    if (t != null && t.isNotEmpty) return t;
    return 'Destino indicado por la tienda minorista';
  }

  /// Una línea para fichas compactas de pedido.
  String get destinoEntregaLineaCompactaEs {
    if (customerPickup) {
      return 'Retiro en tienda · ${customerDeliverySnapshot['label'] ?? 'Proveedor'}';
    }
    if (checkoutDeliveryAddress.isNotEmpty) {
      return 'Entrega: ${checkoutDeliveryAddress.replaceAll('\n', ' · ')}';
    }
    if (destinoEntregaUsaPerfil) {
      final e = aliadoEstado?.trim();
      final c = aliadoCiudad?.trim();
      if ((e != null && e.isNotEmpty) || (c != null && c.isNotEmpty)) {
        final bits = <String>[];
        if (e != null && e.isNotEmpty) bits.add(e);
        if (c != null && c.isNotEmpty) bits.add(c);
        return 'Entrega: ${bits.join(' · ')}';
      }
      return 'Entrega: dirección fiscal del perfil';
    }
    final t = destinoEntregaTexto?.trim();
    if (t != null && t.isNotEmpty) {
      if (t.length <= 48) return 'Entrega: $t';
      return 'Entrega: ${t.substring(0, 46)}…';
    }
    return 'Entrega: otro destino';
  }

  /// `pendiente` si aún no hay estado persistido en servidor.
  String get pagoEstadoRevisionEfectivo {
    final r = pagoEstadoRevision?.trim();
    if (r == null || r.isEmpty) return PagoRevisionEstado.pendiente;
    return r;
  }

  /// Mensaje corto para el aliado en fases donde puede declarar o gestionar el pago.
  String? get aliadoPagoEstadoResumenEs {
    if (status == TransactionRequestStatus.rechazado) return null;
    if (!TransactionRequestStatus.aliadoDeclaracionPagoMultietapa
        .contains(status)) {
      return null;
    }
    if (status == TransactionRequestStatus.entregado) {
      if (pagoEstadoRevisionEfectivo == PagoRevisionEstado.aprobado) {
        return 'Entrega confirmada · pago validado por ${OrderVocab.b2b}.';
      }
      if (esPagoContraEntrega) {
        return 'Entrega confirmada · pendiente de cobro contra entrega por ${OrderVocab.b2b}.';
      }
      return 'Entrega confirmada · pendiente de validación del pago por ${OrderVocab.b2b}.';
    }
    if (esPagoContraEntrega &&
        pagoEstadoRevisionEfectivo != PagoRevisionEstado.aprobado) {
      if (!hasFacturaB2bParaMinorista) {
        return 'Pago contra entrega · espere la factura/confirmación de ${OrderVocab.b2b}.';
      }
      if (status == TransactionRequestStatus.enTransito ||
          status == TransactionRequestStatus.enviado) {
        return 'En camino · pague al recibir (contra entrega). ${OrderVocab.b2b} confirmará el cobro.';
      }
      return 'Pago contra entrega · revise la factura de ${OrderVocab.b2b}; abone al recibir.';
    }
    if (!hasFacturaB2bParaMinorista) {
      return 'Espere la factura de ${OrderVocab.b2b} para registrar método y comprobante.';
    }
    final metodo = pagoMetodo?.trim();
    if (metodo == PagoMetodo.efectivo) {
      switch (pagoEstadoRevisionEfectivo) {
        case PagoRevisionEstado.pendiente:
          return 'Factura de ${OrderVocab.b2b} lista · declare pago en efectivo; puede adjuntar una foto opcional.';
        case PagoRevisionEstado.enRevision:
          return hasComprobantePago
              ? 'Pago en efectivo en revisión por ${OrderVocab.b2b}.'
              : 'Pago en efectivo declarado · ${OrderVocab.b2b} confirmará la recepción.';
        case PagoRevisionEstado.rechazado:
          return 'Pago no confirmado · puede declarar de nuevo o adjuntar una foto.';
        case PagoRevisionEstado.aprobado:
          return 'Pago en efectivo confirmado por ${OrderVocab.b2b}.';
        default:
          return null;
      }
    }
    switch (pagoEstadoRevisionEfectivo) {
      case PagoRevisionEstado.pendiente:
        return 'Factura de ${OrderVocab.b2b} lista · realice el pago y adjunte el comprobante.';
      case PagoRevisionEstado.enRevision:
        return 'Comprobante en revisión por ${OrderVocab.b2b}.';
      case PagoRevisionEstado.rechazado:
        return 'Comprobante no aceptado · puede enviar otro.';
      case PagoRevisionEstado.aprobado:
        return 'Pago confirmado por ${OrderVocab.b2b}.';
      default:
        return null;
    }
  }

  /// Resumen de transporte visible al minorista (sin datos internos del proveedor).
  String? get aliadoTransporteResumenEs {
    if (customerPickup) return 'Retiro en punto acordado.';
    if (carrierDecision == CarrierDecision.selected) {
      final name = carrierDisplayCompanyName?.trim();
      if (name != null && name.isNotEmpty) {
        return 'Transporte asignado: $name.';
      }
      return 'Transporte asignado por ${OrderVocab.b2b}.';
    }
    if (carrierDecision == CarrierDecision.skipped) {
      final nota = transporteAsignacionNota?.trim();
      if (nota != null && nota.isNotEmpty) {
        return 'Envío gestionado por ${OrderVocab.b2b}: $nota';
      }
      return 'Envío gestionado por ${OrderVocab.b2b}.';
    }
    if (status == TransactionRequestStatus.pedidoListo ||
        status == TransactionRequestStatus.enPreparacion) {
      return 'Transporte pendiente de asignación por ${OrderVocab.b2b}.';
    }
    return null;
  }

  /// B2B Conecta puede subir foto respaldo del cobro en efectivo si aplica.
  bool get puedeRegistrarRespaldoEfectivo {
    if (pagoMetodo?.trim() != PagoMetodo.efectivo) return false;
    if (hasEfectivoRespaldo) return false;
    if (status == TransactionRequestStatus.enPreparacion ||
        status == TransactionRequestStatus.pedidoListo) {
      return pagoEstadoRevision?.trim() == PagoRevisionEstado.aprobado;
    }
    if (status == TransactionRequestStatus.enTransito) return true;
    if (status == TransactionRequestStatus.entregado) return true;
    return false;
  }

  factory TransactionRequestModel.fromJson(Map<String, dynamic> json) {
    final products = json['products'];
    String? productName;
    String? productSku;
    List<String> productImageUrls = const <String>[];
    Map<String, dynamic>? productDiscountRules;
    Map<String, dynamic>? productMap;
    if (products is Map) {
      productMap = Map<String, dynamic>.from(products);
    } else if (products is List &&
        products.isNotEmpty &&
        products.first is Map) {
      productMap = Map<String, dynamic>.from(products.first as Map);
    }
    if (productMap != null) {
      final pm = productMap;
      productName = pm['name']?.toString();
      final s = pm['sku']?.toString().trim();
      productSku = (s != null && s.isNotEmpty) ? s : null;
      productImageUrls = parseProductImageUrlsJson(pm['image_urls']);
      productDiscountRules = parseDiscountRulesMap(pm['discount_rules']);
    }

    Map<String, dynamic>? aliadoMap;
    final aliadoRaw = json['aliado'];
    if (aliadoRaw is Map) {
      aliadoMap = Map<String, dynamic>.from(aliadoRaw);
    }

    Map<String, dynamic>? ownerMap;
    final ownerRaw = json['owner'];
    if (ownerRaw is Map) {
      ownerMap = Map<String, dynamic>.from(ownerRaw);
    }
    final importadorRaw = json['importador'];
    if (ownerMap == null && importadorRaw is Map) {
      ownerMap = Map<String, dynamic>.from(importadorRaw);
    }

    Map<String, dynamic>? carrierMap;
    final carrierRaw = json['importer_carrier'];
    if (carrierRaw is Map) {
      carrierMap = Map<String, dynamic>.from(carrierRaw);
    }

    final cant = _asInt(json['cantidad']);
    final precioTotalVal =
        _asDouble(json['precio_total'] ?? json['precio_total_usd']);
    final unitProv = json['precio_unitario_proveedor'];
    final unitAli = json['precio_unitario_aliado'];
    final unitFallback = cant > 0 ? precioTotalVal / cant : precioTotalVal;
    var precioUnitarioProveedor = _asDouble(unitProv);
    var precioUnitarioAliado = _asDouble(unitAli);
    if (precioUnitarioProveedor == 0 && precioUnitarioAliado == 0) {
      precioUnitarioProveedor = unitFallback;
      precioUnitarioAliado = unitFallback;
    } else if (precioUnitarioProveedor == 0) {
      precioUnitarioProveedor = unitFallback;
    } else if (precioUnitarioAliado == 0) {
      precioUnitarioAliado = unitFallback;
    }

    if ((productName == null || productName.isEmpty) && importadorRaw is Map) {
      final im = Map<String, dynamic>.from(importadorRaw);
      final bn = im['business_name']?.toString().trim();
      productName = (bn != null && bn.isNotEmpty) ? 'Pedido · $bn' : 'Pedido';
    }

    return TransactionRequestModel(
      id: json['id']?.toString() ?? '',
      aliadoId: json['aliado_id']?.toString() ?? '',
      productId: json['product_id']?.toString() ?? '',
      ownerId: json['owner_id']?.toString() ??
          json['importador_id']?.toString() ??
          '',
      status: json['status']?.toString() ?? 'pendiente',
      cantidad: cant,
      precioUnitarioProveedor: precioUnitarioProveedor,
      precioUnitarioAliado: precioUnitarioAliado,
      precioTotal: precioTotalVal,
      precioBaseAliadoTotal: () {
        final v = json['precio_base_aliado_total'];
        if (v == null) return precioTotalVal;
        return _asDouble(v);
      }(),
      stockDescontadoEn: _parseDate(json['stock_descontado_en']),
      notasAdmin: _nullableText(json['notas_admin']),
      canceladoPorAliado: json['cancelado_por_aliado'] == true,
      aliadoCancelacionMotivo: _nullableText(json['aliado_cancelacion_motivo']),
      canceladoPorImportador:
          _nullableText(json['importador_cancelacion_motivo']) != null,
      importadorCancelacionMotivo:
          _nullableText(json['importador_cancelacion_motivo']),
      anuladoPorMotolink: json['anulado_por_motolink'] == true,
      motolinkAnulacionMotivo: _nullableText(json['motolink_anulacion_motivo']),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
      atAprobadoAdmin: _parseDate(json['at_aprobado_admin']),
      atRechazado: _parseDate(json['at_rechazado']),
      atEnPreparacion: _parseDate(json['at_en_preparacion']),
      atPedidoListo: _parseDate(json['at_pedido_listo']),
      atEnTransito: _parseDate(json['at_en_transito']),
      atEntregado: _parseDate(json['at_entregado']),
      postventaDevolucionAt: _parseDate(json['postventa_devolucion_at']),
      postventaQuejaAt: _parseDate(json['postventa_queja_at']),
      postventaResolucion: _nullableText(json['postventa_resolucion']),
      postventaCreditoMonto: _asNullableDouble(json['postventa_credito_monto']),
      creditoAplicadoMonto:
          _asNullableDouble(json['credito_aplicado_monto']) ?? 0,
      productName: productName,
      productSku: productSku,
      productImageUrls: productImageUrls,
      sourceSupplierName: _nullableText(productMap?['source_supplier_name']),
      aliadoBusinessName: _nullableText(aliadoMap?['business_name']),
      aliadoRif: _nullableText(aliadoMap?['rif']),
      aliadoPhone: _nullableText(aliadoMap?['phone']),
      aliadoEstado: _nullableText(aliadoMap?['estado']),
      aliadoCiudad: _nullableText(aliadoMap?['ciudad']),
      aliadoDireccion: _nullableText(aliadoMap?['direccion']),
      aliadoFiscalMapsUrl: _nullableText(aliadoMap?['fiscal_maps_url']),
      aliadoLatitude: _asNullableDouble(aliadoMap?['latitude']),
      aliadoLongitude: _asNullableDouble(aliadoMap?['longitude']),
      aliadoLogoStoragePath: _nullableText(aliadoMap?['logo_storage_path']),
      aliadoKycStatus: _nullableText(aliadoMap?['kyc_status']),
      aliadoCatalogVerifiedAt: _parseDate(aliadoMap?['catalog_verified_at']),
      aliadoEntrepreneurBadge: json['aliado_entrepreneur_badge'] == true,
      aliadoAccessSuspended:
          aliadoMap?['account_access_status'] == AccountAccessStatus.rejected &&
              aliadoMap?['deactivated_at'] == null,
      ownerBusinessName: _nullableText(ownerMap?['business_name']),
      ownerRif: _nullableText(ownerMap?['rif']),
      ownerPhone: _nullableText(ownerMap?['phone']),
      ownerEstado: _nullableText(ownerMap?['estado']),
      ownerCiudad: _nullableText(ownerMap?['ciudad']),
      ownerDireccion: _nullableText(ownerMap?['direccion']),
      ownerFiscalMapsUrl: _nullableText(ownerMap?['fiscal_maps_url']),
      ownerLatitude: _asNullableDouble(ownerMap?['latitude']),
      ownerLongitude: _asNullableDouble(ownerMap?['longitude']),
      ownerLogoStoragePath: _nullableText(ownerMap?['logo_storage_path']),
      ownerKycStatus: _nullableText(ownerMap?['kyc_status']),
      ownerCatalogVerifiedAt: _parseDate(ownerMap?['catalog_verified_at']),
      ownerCatalogPublishAsPlatform:
          ownerMap?['catalog_publish_as_platform'] == true ||
              ownerMap?['catalog_publish_as_platform']
                      ?.toString()
                      .toLowerCase() ==
                  'true',
      ownerSourceSupplierSegmentation:
          ownerMap?['source_supplier_segmentation'] == true ||
              ownerMap?['source_supplier_segmentation']
                      ?.toString()
                      .toLowerCase() ==
                  'true',
      ownerAcceptedPagoMetodos:
          ProfileModel.parseStringList(ownerMap?['accepted_pago_metodos']),
      ownerPagoMetodoInstrucciones: PagoMetodoInstrucciones.parseMap(
        ownerMap?['pago_metodo_instrucciones'],
      ),
      ownerPagoSoloDivisas: ownerMap?['pago_solo_divisas'] is bool
          ? ownerMap!['pago_solo_divisas'] as bool
          : ownerMap?['pago_solo_divisas']?.toString().toLowerCase() == 'true',
      importerCarrierId: _nullableText(json['importer_carrier_id']),
      importerCarrierDriverId:
          _nullableText(json['importer_carrier_driver_id']),
      carrierCompanyName: _nullableText(carrierMap?['company_name']),
      carrierEtaHoursSnapshot:
          _asNullableDouble(json['carrier_eta_hours_snapshot']),
      carrierDistanceKmSnapshot:
          _asNullableDouble(json['carrier_distance_km_snapshot']),
      carrierFeeUsdSnapshot:
          _asNullableDouble(json['carrier_fee_usd_snapshot']),
      carrierFletePagoModoSnapshot:
          _nullableText(json['carrier_flete_pago_modo_snapshot']),
      carrierSelectedAt: _parseDate(json['carrier_selected_at']),
      fleteFacturaStoragePath:
          _nullableText(json['flete_factura_storage_path']),
      fleteFacturaFileName: _nullableText(json['flete_factura_file_name']),
      fleteFacturaSubmittedAt: _parseDate(json['flete_factura_submitted_at']),
      carrierAcceptedPagoMetodos:
          ProfileModel.parseStringList(carrierMap?['accepted_pago_metodos']),
      carrierPagoMetodoInstrucciones: PagoMetodoInstrucciones.parseMap(
        carrierMap?['pago_metodo_instrucciones'],
      ),
      carrierCompanyNameSnapshot:
          _nullableText(json['carrier_company_name_snapshot']),
      carrierAcceptedPagoMetodosSnapshot: ProfileModel.parseStringList(
        json['carrier_accepted_pago_metodos_snapshot'],
      ),
      carrierPagoInstruccionesSnapshot: PagoMetodoInstrucciones.parseMap(
        json['carrier_pago_instrucciones_snapshot'],
      ),
      fletePagoMetodo: _nullableText(json['flete_pago_metodo']),
      fleteComprobantePagoStoragePath:
          _nullableText(json['flete_comprobante_pago_storage_path']),
      fleteComprobantePagoFileName:
          _nullableText(json['flete_comprobante_pago_file_name']),
      fleteComprobanteSubmittedAt:
          _parseDate(json['flete_comprobante_submitted_at']),
      fletePagoEstadoRevision:
          _nullableText(json['flete_pago_estado_revision']),
      fleteComprobanteRechazoNota:
          _nullableText(json['flete_comprobante_rechazo_nota']),
      fletePagoAprobadoAt: _parseDate(json['flete_pago_aprobado_at']),
      carrierDecision:
          json['carrier_decision']?.toString() ?? CarrierDecision.notApplicable,
      carrierDecisionAt: _parseDate(json['carrier_decision_at']),
      pickupLocationMode: _nullableText(json['pickup_location_mode']),
      customerDeliveryMode:
          json['customer_delivery_mode'] as String? ?? 'DELIVERY',
      customerPickupLocationId: json['customer_pickup_location_id'] as String?,
      customerDeliverySnapshot: json['customer_delivery_snapshot'] is Map
          ? Map<String, dynamic>.from(json['customer_delivery_snapshot'] as Map)
          : const {},
      pickupConfirmedAt: _parseDate(json['pickup_confirmed_at']),
      pickupLabel: _nullableText(json['pickup_label']),
      pickupEstado: _nullableText(json['pickup_estado']),
      pickupCiudad: _nullableText(json['pickup_ciudad']),
      pickupDireccion: _nullableText(json['pickup_direccion']),
      pickupLatitude: _asNullableDouble(json['pickup_latitude']),
      pickupLongitude: _asNullableDouble(json['pickup_longitude']),
      pickupMapsUrl: _nullableText(json['pickup_maps_url']),
      pickupLocationId: _nullableText(json['pickup_location_id']),
      pickupCarrierId: _nullableText(json['pickup_carrier_id']),
      shippingIncluded: json['shipping_included'] is bool
          ? json['shipping_included'] as bool
          : null,
      shippingCostUsd: _asNullableDouble(json['shipping_cost_usd']),
      shippingCostBs: _asNullableDouble(json['shipping_cost_bs']),
      proveedorFacturaStoragePath:
          _nullableText(json['proveedor_factura_storage_path']),
      proveedorFacturaFileName:
          _nullableText(json['proveedor_factura_file_name']),
      proveedorFacturaSubmittedAt:
          _parseDate(json['proveedor_factura_submitted_at']),
      proveedorFacturaUploadedBy:
          _nullableText(json['proveedor_factura_uploaded_by']),
      proveedorFacturaUploadedByRole:
          _nullableText(json['proveedor_factura_uploaded_by_role']),
      proveedorFacturaRevisadaAt:
          _parseDate(json['proveedor_factura_revisada_at']),
      proveedorFacturaRevisadaPor:
          _nullableText(json['proveedor_factura_revisada_por']),
      facturaB2bStoragePath:
          _nullableText(json['factura_b2b_storage_path']),
      facturaB2bFileName: _nullableText(json['factura_b2b_file_name']),
      facturaB2bUploadedAt: _parseDate(json['factura_b2b_uploaded_at']),
      facturaB2bLiberadaAt: _parseDate(json['factura_b2b_liberada_at']),
      facturaB2bLiberadaPor: _nullableText(json['factura_b2b_liberada_por']),
      facturaB2bLiberadaNota: _nullableText(json['factura_b2b_liberada_nota']),
      transitEtaDays: _asNullableInt(json['transit_eta_days']),
      transitEtaHours: _asNullableInt(json['transit_eta_hours']),
      transitEtaSetAt: _parseDate(json['transit_eta_set_at']),
      pagoMetodo: _nullableText(json['pago_metodo']),
      comprobantePagoStoragePath:
          _nullableText(json['comprobante_pago_storage_path']),
      comprobantePagoFileName:
          _nullableText(json['comprobante_pago_file_name']),
      comprobantePagoSubmittedAt:
          _parseDate(json['comprobante_pago_submitted_at']),
      pagoEstadoRevision: _nullableText(json['pago_estado_revision']),
      pagoComprobanteRechazoNota:
          _nullableText(json['pago_comprobante_rechazo_nota']),
      pagoAprobadoAt: _parseDate(json['pago_aprobado_at']),
      efectivoRespaldoStoragePath:
          _nullableText(json['efectivo_respaldo_storage_path']),
      efectivoRespaldoFileName:
          _nullableText(json['efectivo_respaldo_file_name']),
      efectivoRespaldoSubmittedAt:
          _parseDate(json['efectivo_respaldo_submitted_at']),
      destinoEntregaUsaPerfil: json['destino_entrega_usa_perfil'] != false,
      destinoEntregaTexto: _nullableText(json['destino_entrega_texto']),
      destinoEntregaMapsUrl: _nullableText(json['destino_entrega_maps_url']),
      adminRutaMapsUrl: _nullableText(json['admin_ruta_maps_url']),
      documentTypePreference: _nullableText(json['document_type_preference']),
      aliadoExperienceStars: _asNullableInt(json['aliado_experience_stars']),
      aliadoExperienceComment: _nullableText(json['aliado_experience_comment']),
      aliadoExperienceSubmittedAt:
          _parseDate(json['aliado_experience_submitted_at']),
      tasaBcvSnapshot: _asNullableDouble(json['tasa_bcv_snapshot']),
      metodoPagoMoneda: _nullableText(json['metodo_pago_moneda']),
      pagoDeclaracion: json['pago_declaracion'] is Map
          ? Map<String, dynamic>.from(json['pago_declaracion'] as Map)
          : const {},
      tasaBcvAplicada: _asNullableDouble(json['tasa_bcv_aplicada']),
      tasaBcvRecalcAt: _parseDate(json['tasa_bcv_recalc_at']),
      reservaConfirmadaAt: _parseDate(json['reserva_confirmada_at']),
      reservaVenceAt: _parseDate(json['reserva_vence_at']),
      reservaConfirmadaPor: _nullableText(json['reserva_confirmada_por']),
      reservaNota: _nullableText(json['reserva_nota']),
      cotizacionVigenciaNota: _nullableText(json['cotizacion_vigencia_nota']),
      reservaPropuestaId: _nullableText(json['reserva_propuesta_id']),
      reservaPropuestaEstado: _nullableText(json['reserva_propuesta_estado']),
      reservaPropuestaVenceAt: _parseDate(json['reserva_propuesta_vence_at']),
      reservaPropuestaRespondidaAt:
          _parseDate(json['reserva_propuesta_respondida_at']),
      reservaPropuestaRechazoNota:
          _nullableText(json['reserva_propuesta_rechazo_nota']),
      proveedorPagoCondicion: _nullableText(json['proveedor_pago_condicion']),
      proveedorPagoCondicionNota:
          _nullableText(json['proveedor_pago_condicion_nota']),
      proveedorPagoCondicionAt: _parseDate(json['proveedor_pago_condicion_at']),
      proveedorPagoCondicionPor:
          _nullableText(json['proveedor_pago_condicion_por']),
      proveedorPagoHito: _nullableText(json['proveedor_pago_hito']),
      proveedorPagoHitoFecha: _parseDate(json['proveedor_pago_hito_fecha']),
      proveedorPagoConfirmadoAt:
          _parseDate(json['proveedor_pago_confirmado_at']),
      proveedorPagoConfirmadoPor:
          _nullableText(json['proveedor_pago_confirmado_por']),
      proveedorPagoConfirmadoNota:
          _nullableText(json['proveedor_pago_confirmado_nota']),
      proveedorPagoReferencia:
          _nullableText(json['proveedor_pago_referencia']),
      proveedorPagoComprobanteStoragePath:
          _nullableText(json['proveedor_pago_comprobante_storage_path']),
      proveedorPagoComprobanteFileName:
          _nullableText(json['proveedor_pago_comprobante_file_name']),
      proveedorPagoSubmissionId:
          _nullableText(json['proveedor_pago_submission_id']),
      proveedorPagoRevisionEstado:
          _nullableText(json['proveedor_pago_revision_estado']),
      proveedorPagoRevisionAt:
          _parseDate(json['proveedor_pago_revision_at']),
      proveedorPagoRevisionPor:
          _nullableText(json['proveedor_pago_revision_por']),
      proveedorPagoRevisionNota:
          _nullableText(json['proveedor_pago_revision_nota']),
      proveedorPagoComprobantePrevStoragePath:
          _nullableText(json['proveedor_pago_comprobante_prev_storage_path']),
      proveedorPagoComprobantePrevFileName:
          _nullableText(json['proveedor_pago_comprobante_prev_file_name']),
      minoristaPagoCondicion: _nullableText(json['minorista_pago_condicion']),
      minoristaPagoCondicionNota:
          _nullableText(json['minorista_pago_condicion_nota']),
      minoristaPagoCondicionAt:
          _parseDate(json['minorista_pago_condicion_at']),
      minoristaPagoCondicionPor:
          _nullableText(json['minorista_pago_condicion_por']),
      transporteAsignacionNota:
          _nullableText(json['transporte_asignacion_nota']),
      transporteAsignacionAt: _parseDate(json['transporte_asignacion_at']),
      transporteAsignacionPor:
          _nullableText(json['transporte_asignacion_por']),
      entregaFallidaAt: _parseDate(json['entrega_fallida_at']),
      entregaFallidaNota: _nullableText(json['entrega_fallida_nota']),
      entregaFallidaPor: _nullableText(json['entrega_fallida_por']),
      incidenciaEntregaFallidaAbierta:
          json['incidencia_entrega_fallida_abierta'] == true,
      incidenciaSinCobroAbierta: json['incidencia_sin_cobro_abierta'] == true,
      totalRef: _asNullableDouble(json['total_ref']),
      totalBs: _asNullableDouble(json['total_bs']),
      importerViewOrderItems:
          _parseImporterViewOrderItems(json['_importer_view_order_items']),
      facturaUrl: _nullableText(json['factura_url']),
      checkoutGroupId: _nullableText(json['checkout_group_id']),
      originalCheckoutGroupId:
          _nullableText(json['original_checkout_group_id']),
      confirmadoPor: _nullableText(json['confirmado_por']),
      discountRules: parseDiscountRulesMap(json['discount_rules']),
      productDiscountRules: productDiscountRules,
      commissionRateSnapshot: () {
        final v = json['commission_rate_snapshot'];
        if (v is num) return v.toDouble();
        return double.tryParse(v?.toString() ?? '') ?? 0.05;
      }(),
      comisionDevengadaUsd: () {
        final v = json['comision_devengada_usd'];
        if (v == null) return null;
        if (v is num) return v.toDouble();
        return double.tryParse(v.toString());
      }(),
      comisionDevengadaAt: _parseDate(json['comision_devengada_at']),
      commissionSettlementId: _nullableText(json['commission_settlement_id']),
      qtyAdjustmentStatus: _nullableText(json['qty_adjustment_status']),
      qtyAdjustmentProposalId: _nullableText(json['qty_adjustment_proposal_id']),
      proposalCatalogSummary: json['proposal_catalog_summary'] as Map<String,dynamic>?,
      qtyAdjustmentOffered: _asNullableInt(json['qty_adjustment_offered']),
      qtyAdjustmentNote: _nullableText(json['qty_adjustment_note']),
      qtyAdjustmentSolicitadaSnapshot:
          _asNullableInt(json['qty_adjustment_solicitada_snapshot']),
      promoCampaignId: _nullableText(json['promo_campaign_id']),
      promoCampaignDisplayTitle: () {
        final pc = json['promo_campaign'];
        if (pc is Map) {
          final m = Map<String, dynamic>.from(pc);
          final display = m['display_title']?.toString().trim();
          if (display != null && display.isNotEmpty) return display;
          final internal = m['internal_title']?.toString().trim();
          if (internal != null && internal.isNotEmpty) return internal;
        }
        return null;
      }(),
    );
  }

  static List<OrderItemModel> _parseImporterViewOrderItems(dynamic v) {
    if (v is! List) return const <OrderItemModel>[];
    return v
        .map((e) {
          if (e is! Map) return null;
          return OrderItemModel.fromJson(Map<String, dynamic>.from(e));
        })
        .whereType<OrderItemModel>()
        .toList();
  }

  static int? _asNullableInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    return int.tryParse(v.toString());
  }

  static double? _asNullableDouble(dynamic v) {
    if (v == null || v is bool) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  static int _asInt(dynamic v) {
    if (v is int) return v;
    return int.tryParse(v?.toString() ?? '') ?? 0;
  }

  static double _asDouble(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? 0;
  }

  static String? _nullableText(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  static DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    return DateTime.tryParse(v.toString());
  }
}

/// Cabecera compacta: mismo carrito (`checkout_group_id`), varias filas (vista importador).
String tituloCheckoutGrupoImportador(
  List<TransactionRequestModel> lines,
  String? importadorUserId,
) {
  if (lines.isEmpty) return 'Pedido';
  if (lines.length == 1) {
    return lines.single.etiquetaProductoImportador(importadorUserId);
  }
  final labels = <String>[];
  for (final l in lines) {
    final e = l.etiquetaProductoImportador(importadorUserId);
    if (e != 'Producto') labels.add(e);
  }
  if (labels.length >= 2) {
    return '${labels[0]} · ${labels[1]}${lines.length > 2 ? ' +${lines.length - 2}' : ''}';
  }
  if (labels.length == 1) return '${labels[0]} +${lines.length - 1} más';
  return '${lines.length} productos · mismo carrito';
}

/// Cabecera compacta: mismo carrito, varias filas (vista aliado).
String tituloCheckoutGrupoAliado(List<TransactionRequestModel> lines) {
  if (lines.isEmpty) return 'Pedido';
  if (lines.length == 1) return lines.single.etiquetaProductoAliado;
  final labels = lines
      .map((l) => l.etiquetaProductoAliado)
      .where((s) => s != 'Producto')
      .toList();
  if (labels.length >= 2) {
    return '${labels[0]} · ${labels[1]}${lines.length > 2 ? ' +${lines.length - 2}' : ''}';
  }
  if (labels.length == 1) return '${labels[0]} +${lines.length - 1} más';
  return '${lines.length} productos · un carrito';
}

/// Rango del ciclo logístico (alineado con [CourierTimelineWidget]).
int motoconectaEnvioTimelineRank(String status) {
  switch (status) {
    case TransactionRequestStatus.pendiente:
      return 0;
    case TransactionRequestStatus.enPreparacion:
      return 1;
    case TransactionRequestStatus.pedidoListo:
      return 2;
    case TransactionRequestStatus.enTransito:
    case TransactionRequestStatus.enviado:
      return 3;
    case TransactionRequestStatus.entregado:
      return 4;
    case TransactionRequestStatus.rechazado:
      return -1;
    default:
      return 0;
  }
}

/// Misma fase logística en todas las líneas → un solo timeline en la ficha.
/// Trata `en_transito` y `enviado` como equivalentes para no duplicar bloques vacíos.
bool checkoutGroupMismoEstadoEnvio(List<TransactionRequestModel> lines) {
  if (lines.length <= 1) return true;
  if (lines.any((e) => e.status == TransactionRequestStatus.rechazado)) {
    return lines.every((e) => e.status == TransactionRequestStatus.rechazado);
  }
  final rank0 = motoconectaEnvioTimelineRank(lines.first.status);
  return lines.every((e) => motoconectaEnvioTimelineRank(e.status) == rank0);
}
