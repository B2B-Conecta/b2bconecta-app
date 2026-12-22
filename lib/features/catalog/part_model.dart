import 'package:motolink_pro_app/features/logistics/envio_politica.dart';
import 'package:motolink_pro_app/features/inventory/product_custom_fields.dart';
import 'package:motolink_pro_app/features/inventory/product_images.dart';
import 'package:motolink_pro_app/features/payments/broker_pricing.dart';
import 'package:motolink_pro_app/features/catalog/catalog_seller_identity.dart';
import 'product_catalog_pricing.dart';
import 'combined_minimum.dart';
import 'package:motolink_pro_app/features/catalog/product_stock_rules.dart';
import 'package:motolink_pro_app/features/inventory/product_min_order_qty.dart';
import 'package:motolink_pro_app/features/inventory/product_volume_tiers.dart';
import 'package:motolink_pro_app/features/cart/min_order_currency.dart';

/// Modelo de repuesto. Los datos provienen de la tabla Supabase `products`
/// (`owner_id` → `profiles.id`).
class PartModel {
  const PartModel({
    required this.id,
    this.ownerId,
    this.ownerBusinessName,
    this.ownerLogoStoragePath,
    this.ownerEstado,
    this.ownerCiudad,
    required this.nombre,
    this.descripcion,
    this.compatibilidad,
    required this.precio,
    required this.stock,
    this.stockReserved = 0,
    this.minOrderQty = ProductMinOrderQty.platformFloor,
    this.combinedMinimum,
    this.imagenUrl,
    this.imageUrls = const [],
    this.sku,
    this.isActive = true,
    this.category,
    this.ownerLatitude,
    this.ownerLongitude,
    this.distanceKmFromReference,
    this.ownerRatingAvg,
    this.ownerRatingCount,
    this.ownerCatalogPaidOrders30d,
    this.ownerMinOrderAmountRef = 0,
    this.ownerMinOrderCurrency = MinOrderCurrency.ref,
    this.ownerMinOrderUnits,
    this.ownerCatalogFeaturedUntil,
    this.ownerCatalogVerifiedAt,
    this.ownerCatalogPublishAsPlatform = false,
    this.ownerSourceSupplierSegmentation = false,
    this.ownerPlatformCatalogMarkupPct = 0,
    this.serverPublishedPriceUsd,
    this.serverPublishedSalePriceUsd,
    this.sourceSupplierName,
    this.priceBs,
    this.salePriceUsd,
    this.discountRules,
    this.activeCampaignDiscountPercent,
    this.activePromoCampaignId,
    this.ownerPagoSoloDivisas = false,
    this.ownerEnvioTipo = EnvioPolitica.noDefinido,
    this.ownerEnvioGratisMinimo,
    this.ownerEnvioGratisTodos = false,
    this.ownerEnvioGratisEstados = const [],
    this.ownerTransportistas = const [],
    this.hasWarranty = false,
    this.customFields = const {},
    this.parentSku,
    this.variantAttributeName,
    this.variantAttributeValue,
    this.variantAttributes = const {},
    this.variants = const [],
  });

  final String id;

  /// FK `profiles.id` del importador dueño del stock.
  final String? ownerId;

  /// Nombre comercial del dueño (join `profiles`). Identidad legal / ops.
  final String? ownerBusinessName;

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
      );

  /// Proveedor tercero origen (solo Admin / gestión interna).
  String? get sourceSupplier => CatalogSellerIdentity.sourceSupplier(
        sourceSupplierName: sourceSupplierName,
        segmentationEnabled: ownerSourceSupplierSegmentation ||
            (sourceSupplierName?.trim().isNotEmpty ?? false),
      );

  /// Foto de perfil del importador (`profiles.logo_storage_path`).
  final String? ownerLogoStoragePath;

  /// Ubicación del importador (`profiles.estado` / `ciudad`).
  final String? ownerEstado;
  final String? ownerCiudad;

  final String nombre;
  final String? descripcion;
  final String? compatibilidad;

  /// Precio base REF (`products.price_usd`). El Bs de catálogo sale solo de este monto.
  final double precio;

  /// Bs de solo lectura: `precio` × tasa BCV. La oferta USD no entra en la fórmula.
  double? precioBsConTasa(double? tasaBcv) {
    if (tasaBcv == null || tasaBcv <= 0) return null;
    return precio * tasaBcv;
  }

  /// Reservado. El Bs de la ficha no se guarda: sale de [precioBsConTasa].
  final double? priceBs;
  final int stock;

  /// Unidades apartadas para un cambio. El catálogo vende [stockForSale].
  final int stockReserved;

  int get stockForSale {
    final free = stock - stockReserved;
    return free < 0 ? 0 : free;
  }

  /// Mínimo individual guardado, también cuando se aplica un mínimo combinable.
  final int minOrderQty;
  final CombinedMinimum? combinedMinimum;

  final String? imagenUrl;

  /// Hasta [kMaxProductImages] URLs (`products.image_urls`). Portada = índice 0.
  final List<String> imageUrls;

  /// Llave de negocio por importador (tabla `products.sku`).
  final String? sku;

  /// `false` = modo pausa (no visible para aliados).
  final bool isActive;

  final String? category;

  /// Coordenadas WGS84 del importador (`profiles`), si existen.
  final double? ownerLatitude;
  final double? ownerLongitude;

  /// Distancia al punto de referencia del aliado (GPS); la calcula el cliente al ordenar.
  final double? distanceKmFromReference;

  /// Reputación rolling del importador (`profiles.rating_avg_received_rolling100`, E2.1).
  final double? ownerRatingAvg;
  final int? ownerRatingCount;

  /// Pedidos pagados confirmados por el importador en ventana E1 (`profiles.catalog_paid_orders_30d`).
  final int? ownerCatalogPaidOrders30d;

  /// Piso de compra del importador en REF (`profiles.min_order_amount_ref`).
  final double ownerMinOrderAmountRef;

  /// Presentación del piso (`profiles.min_order_currency`).
  final MinOrderCurrency ownerMinOrderCurrency;

  /// Unidades mínimas por pedido del proveedor (`profiles.min_order_units`).
  /// Null = todavía no lo configuró y aplica el defecto de 5.
  final int? ownerMinOrderUnits;

  /// Destacado admin — dorado (`profiles.catalog_featured_until`).
  final DateTime? ownerCatalogFeaturedUntil;

  /// Verificado admin — azul (`profiles.catalog_verified_at`).
  final DateTime? ownerCatalogVerifiedAt;

  /// Admin: catálogo público bajo marca B2B Conecta.
  final bool ownerCatalogPublishAsPlatform;

  /// Admin: segmentación interna por proveedor tercero.
  final bool ownerSourceSupplierSegmentation;

  /// % global de publicación bajo catálogo plataforma (`profiles.platform_catalog_markup_pct`).
  final double ownerPlatformCatalogMarkupPct;

  /// Precio publicado calculado en servidor (`public.published_price_usd(products)`).
  /// Preserva `precio` (`products.price_usd`) intacto como precio base del proveedor.
  final double? serverPublishedPriceUsd;

  /// Precio oferta publicado calculado en servidor (`public.published_sale_price_usd(products)`).
  final double? serverPublishedSalePriceUsd;

  /// Origen interno (`products.source_supplier_name`).
  final String? sourceSupplierName;

  /// Precio de lista efectivo para minoristas (base proveedor + % administrado por Admin).
  double get publishedListPriceUsd {
    final server = serverPublishedPriceUsd;
    if (server != null && server.isFinite && server >= 0) {
      return ((server * 10000).round()) / 10000;
    }
    final pct = ownerPlatformCatalogMarkupPct.clamp(0, 500).toDouble();
    if (pct <= 0) return precio;
    return ((precio * (1 + pct / 100)) * 10000).round() / 10000;
  }

  /// Precio oferta efectivo en divisas para minoristas (oferta base + % administrado por Admin).
  double? get publishedSalePriceUsd {
    final server = serverPublishedSalePriceUsd;
    if (server != null && server.isFinite && server > 0) {
      return ((server * 10000).round()) / 10000;
    }
    final baseSale = salePriceUsd;
    if (baseSale == null || baseSale <= 0) return null;
    final pct = ownerPlatformCatalogMarkupPct.clamp(0, 500).toDouble();
    if (pct <= 0) return baseSale;
    return ((baseSale * (1 + pct / 100)) * 10000).round() / 10000;
  }

  bool get isCatalogFeatured {
    final until = ownerCatalogFeaturedUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  bool get isCatalogVerified => ownerCatalogVerifiedAt != null;

  bool get hasOwnerMinOrderAmount => ownerMinOrderAmountRef > 0;

  String get ownerMinOrderAmountLabelEs =>
      'Pedido mín. ${formatMinOrderAmount(ownerMinOrderAmountRef, ownerMinOrderCurrency)}';

  /// E4: precio mayorista promocional USD (`products.sale_price_usd`).
  final double? salePriceUsd;

  /// E4: tramos por volumen (`volume_tiers` con `min_units`).
  final Map<String, dynamic>? discountRules;

  /// % de valla activa para este producto (el suyo, o el general de la campaña).
  final double? activeCampaignDiscountPercent;

  /// Campaña de valla que aporta [activeCampaignDiscountPercent].
  final String? activePromoCampaignId;

  /// Importador dueño: solo acepta pagos en divisas (sin descuento línea USD).
  final bool ownerPagoSoloDivisas;

  /// Política de flete del proveedor (`profiles.envio_tipo`).
  final String ownerEnvioTipo;

  /// Monto opcional de envío gratis (`profiles.monto_minimo_envio_gratis`).
  final double? ownerEnvioGratisMinimo;

  /// Envío gratis en todos los estados solo si el proveedor lo marcó.
  final bool ownerEnvioGratisTodos;

  /// Estados donde aplica el envío gratis.
  final List<String> ownerEnvioGratisEstados;

  /// Agencias que el proveedor ofrece.
  final List<String> ownerTransportistas;

  /// Importador habilitó garantía en este producto (`products.has_warranty`).
  final bool hasWarranty;

  /// Campos ERP adicionales (`products.custom_fields`).
  final Map<String, dynamic> customFields;

  /// Agrupa variantes del mismo maestro (`products.parent_sku`). Vacío = producto simple.
  final String? parentSku;

  /// Nombre del atributo (Presentación, Medida, Color).
  /// Con varios ejes: nombres unidos con ` / ` (p. ej. Tamaño / Color).
  final String? variantAttributeName;

  /// Valor visible en el selector (4 Litros, +0.50mm).
  /// Con varios ejes: valores unidos con ` / ` (p. ej. M / Rojo).
  final String? variantAttributeValue;

  /// Mapa de atributos independientes (`products.variant_attributes`).
  /// Ejemplo: `{Tamaño: M, Color: Rojo}`. Vacío = usar nombre/valor legados.
  final Map<String, String> variantAttributes;

  /// Hermanas de catálogo, incluida esta fila, cuando hay más de una opción.
  final List<PartModel> variants;

  /// URL de portada para listados (compat legacy + multi-foto).
  String? get coverImageUrl =>
      productCoverImageUrl(imageUrls, legacy: imagenUrl);

  /// Sin fotos: ni `image_urls` ni la portada legada `image_url`.
  bool get hasPhotos {
    final cover = coverImageUrl?.trim();
    return cover != null && cover.isNotEmpty;
  }

  bool get tieneOfertaDirecta => ProductCatalogPricing.hasDirectSale(
        listPriceUsd: publishedListPriceUsd,
        salePriceUsd: publishedSalePriceUsd,
      );

  bool get tieneDescuentoValla =>
      ProductCatalogPricing.hasCampaignDiscount(activeCampaignDiscountPercent);

  List<ProductVolumeTier> get volumeTiers =>
      parseProductVolumeTiers(discountRules);

  int get minOrderQtyEffective => combinedMinimum == null
      ? ProductMinOrderQty.resolve(minOrderQty)
      : ProductMinOrderQty.platformFloor;

  bool get stockCoversMinOrder => ProductMinOrderQty.stockCovers(
        stock: stockForSale,
        minOrderQty: minOrderQtyEffective,
      );

  bool get isOutOfStock => ProductStockRules.isOutOfStock(stockForSale);

  bool get isLowStock => ProductStockRules.isLowStock(stockForSale);

  bool get canPurchase => ProductStockRules.canPurchase(
        isActive: isActive,
        stockForSale: stockForSale,
        minOrderQty: minOrderQtyEffective,
      );

  /// El proveedor definió un MOQ por encima del piso de 1 unidad.
  bool get hasSupplierMinOrderQty =>
      combinedMinimum != null ||
      ProductMinOrderQty.isSupplierDefined(minOrderQty);

  String get minOrderQtyLabelEs =>
      combinedMinimum?.catalogLabel ?? 'Mín. $minOrderQtyEffective uds';

  bool get hasVariantFamily =>
      parentSku != null && parentSku!.trim().isNotEmpty;

  /// Pertenece a un mínimo compartido (grupo explícito o familia de variantes).
  bool get hasSharedMinimum => combinedMinimum != null || hasVariantFamily;

  /// Opciones para el selector. Una sola fila no abre el selector.
  List<PartModel> get variantChoices =>
      variants.length > 1 ? variants : const [];

  String get variantOptionLabel {
    final value = variantAttributeValue?.trim();
    if (value != null && value.isNotEmpty) return value;
    final code = sku?.trim();
    if (code != null && code.isNotEmpty) return code;
    return nombre;
  }

  String get variantAttributeHeading {
    final names = variantChoices
        .map((option) => option.variantAttributeName?.trim() ?? '')
        .where((name) => name.isNotEmpty)
        .toSet();
    if (names.length == 1) return names.first;
    return 'Opciones';
  }

  /// Precio unitario para aliado sin markup broker (legacy; preferir [precioUnitarioParaAliado]).
  double get precioFinalUnitario =>
      BrokerPricing.finalUnitPrice(publishedListPriceUsd);

  /// Precio de venta al aliado (cascada E4 + valla; sin tramo volumen si [quantity] = 1 en grid).
  double precioUnitarioParaAliado({int quantity = 1}) =>
      ProductCatalogPricing.aliadoUnitRef(
        listPriceUsd: publishedListPriceUsd,
        discountRules: discountRules,
        quantity: quantity,
        campaignDiscountPercent: activeCampaignDiscountPercent,
      );

  factory PartModel.fromJson(Map<String, dynamic> json) {
    // Tabla `products`: owner_id, name, description, compatibility, price_usd, stock, image_url.
    final nombreRaw = json['name'] ?? json['nombre'];
    final descripcionRaw = json['description'] ?? json['descripcion'];
    final compatibilidadRaw = json['compatibility'] ?? json['compatibilidad'];
    final precioRaw = json['price_usd'] ?? json['price'] ?? json['precio'];
    final saleRaw = json['sale_price_usd'];
    final imagenRaw = json['image_url'] ?? json['imagen_url'];
    final imageUrls = parseProductImageUrlsJson(
      json['image_urls'],
      legacyImageUrl: imagenRaw?.toString(),
    );

    final ownerBusinessName = _ownerBusinessNameFromProfiles(json['profiles']);
    final ownerLogoStoragePath =
        _ownerLogoStoragePathFromProfiles(json['profiles']);
    final loc = _ownerLocationFromProfiles(json['profiles']);
    final ownerLatLng = _ownerLatLngFromProfiles(json['profiles']);
    final rep = _ownerReputationFromProfiles(json['profiles']);
    final boost = _ownerCatalogBoostFromProfiles(json['profiles']);
    final minOrder = _ownerMinOrderAmountFromProfiles(json['profiles']);
    final minCurrency = _ownerMinOrderCurrencyFromProfiles(json['profiles']);
    final minUnits = _ownerMinOrderUnitsFromProfiles(json['profiles']);
    final featuredUntil = _ownerFeaturedUntilFromProfiles(json['profiles']);
    final verifiedAt = _ownerVerifiedAtFromProfiles(json['profiles']);
    final soloDivisas = _ownerPagoSoloDivisasFromProfiles(json['profiles']);
    final ownerProfile = _profilesMap(json['profiles']);
    final publishAsPlatform = _parseBool(
      ownerProfile?['catalog_publish_as_platform'],
    );
    final sourceSegmentation = _parseBool(
      ownerProfile?['source_supplier_segmentation'],
    );
    final markupRaw = ownerProfile?['platform_catalog_markup_pct'];
    final markupPct = (markupRaw is num
            ? markupRaw.toDouble()
            : double.tryParse(markupRaw?.toString() ?? '') ?? 0)
        .clamp(0, 500)
        .toDouble();
    final sourceFromColumn = _nullableText(json['source_supplier_name']);
    final customFields = parseProductCustomFieldsJson(json['custom_fields']);
    final sourceFromCustom = _nullableText(
      customFields[CatalogSellerIdentity.sourceSupplierCustomFieldKey],
    );

    final isActiveRaw = json['is_active'];
    final isActive = isActiveRaw is bool
        ? isActiveRaw
        : (isActiveRaw == null ? true : isActiveRaw.toString() == 'true');

    final warrantyRaw = json['has_warranty'];
    final hasWarranty = warrantyRaw is bool
        ? warrantyRaw
        : warrantyRaw?.toString().toLowerCase() == 'true';

    return PartModel(
      id: json['id']?.toString() ?? '',
      ownerId: _nullableUuid(json['owner_id']),
      ownerBusinessName: ownerBusinessName,
      ownerLogoStoragePath: ownerLogoStoragePath,
      ownerEstado: loc.$1,
      ownerCiudad: loc.$2,
      ownerLatitude: ownerLatLng.$1,
      ownerLongitude: ownerLatLng.$2,
      ownerRatingAvg: rep.$1,
      ownerRatingCount: rep.$2,
      ownerCatalogPaidOrders30d: boost,
      ownerMinOrderAmountRef: minOrder,
      ownerMinOrderCurrency: minCurrency,
      ownerMinOrderUnits: minUnits,
      ownerCatalogFeaturedUntil: featuredUntil,
      ownerCatalogVerifiedAt: verifiedAt,
      ownerCatalogPublishAsPlatform: publishAsPlatform,
      ownerPlatformCatalogMarkupPct: markupPct,
      serverPublishedPriceUsd: _asNullableDouble(json['published_price_usd']),
      serverPublishedSalePriceUsd:
          _asNullableDouble(json['published_sale_price_usd']),
      ownerSourceSupplierSegmentation: sourceSegmentation,
      sourceSupplierName: sourceFromColumn ?? sourceFromCustom,
      ownerPagoSoloDivisas: soloDivisas,
      ownerEnvioTipo: EnvioPolitica.normalize(ownerProfile?['envio_tipo']),
      ownerEnvioGratisMinimo:
          _asNullableDouble(ownerProfile?['monto_minimo_envio_gratis']),
      ownerEnvioGratisTodos: ownerProfile?['envio_gratis_todos'] == true ||
          ownerProfile?['envio_gratis_todos']?.toString().toLowerCase() ==
              'true',
      ownerEnvioGratisEstados:
          EnvioPolitica.parseNombres(ownerProfile?['envio_gratis_estados']),
      ownerTransportistas: EnvioPolitica.parseNombres(
          ownerProfile?['transportistas_habilitados']),
      nombre: nombreRaw?.toString() ?? '',
      descripcion: _nullableText(descripcionRaw),
      compatibilidad: _nullableText(compatibilidadRaw),
      precio: _asDouble(precioRaw),
      priceBs: _asNullableDouble(json['price_bs']),
      salePriceUsd: _asNullableDouble(saleRaw),
      discountRules: _discountRulesFromJson(json['discount_rules']),
      stock: _asInt(json['stock']),
      stockReserved: _asInt(json['stock_reserved']),
      minOrderQty: ProductMinOrderQty.resolve(_asInt(json['min_order_qty'])),
      combinedMinimum: CombinedMinimum.fromJson(json['combined_minimum']),
      imagenUrl: productCoverImageUrl(
        imageUrls,
        legacy: _nullableUrl(imagenRaw),
      ),
      imageUrls: imageUrls,
      sku: _nullableText(json['sku']),
      isActive: isActive,
      category: _nullableText(json['category']),
      distanceKmFromReference: null,
      hasWarranty: hasWarranty,
      customFields: customFields,
      parentSku: _nullableText(json['parent_sku']),
      variantAttributeName: _nullableText(json['variant_attribute_name']),
      variantAttributeValue: _nullableText(json['variant_attribute_value']),
      variantAttributes: _variantAttributesFromJson(json['variant_attributes']),
    );
  }

  PartModel copyWith({
    String? id,
    String? ownerId,
    String? ownerBusinessName,
    String? ownerLogoStoragePath,
    String? ownerEstado,
    String? ownerCiudad,
    String? nombre,
    String? descripcion,
    String? compatibilidad,
    double? precio,
    double? priceBs,
    int? stock,
    int? stockReserved,
    int? minOrderQty,
    String? imagenUrl,
    List<String>? imageUrls,
    String? sku,
    bool? isActive,
    String? category,
    double? ownerLatitude,
    double? ownerLongitude,
    double? distanceKmFromReference,
    double? ownerRatingAvg,
    int? ownerRatingCount,
    int? ownerCatalogPaidOrders30d,
    double? ownerMinOrderAmountRef,
    MinOrderCurrency? ownerMinOrderCurrency,
    int? ownerMinOrderUnits,
    DateTime? ownerCatalogFeaturedUntil,
    DateTime? ownerCatalogVerifiedAt,
    bool? ownerCatalogPublishAsPlatform,
    bool? ownerSourceSupplierSegmentation,
    double? ownerPlatformCatalogMarkupPct,
    double? serverPublishedPriceUsd,
    double? serverPublishedSalePriceUsd,
    String? sourceSupplierName,
    double? salePriceUsd,
    Map<String, dynamic>? discountRules,
    double? activeCampaignDiscountPercent,
    String? activePromoCampaignId,
    bool? ownerPagoSoloDivisas,
    String? ownerEnvioTipo,
    double? ownerEnvioGratisMinimo,
    bool? ownerEnvioGratisTodos,
    List<String>? ownerEnvioGratisEstados,
    List<String>? ownerTransportistas,
    bool? hasWarranty,
    Map<String, dynamic>? customFields,
    String? parentSku,
    String? variantAttributeName,
    String? variantAttributeValue,
    Map<String, String>? variantAttributes,
    List<PartModel>? variants,
  }) {
    return PartModel(
      id: id ?? this.id,
      ownerId: ownerId ?? this.ownerId,
      ownerBusinessName: ownerBusinessName ?? this.ownerBusinessName,
      ownerLogoStoragePath: ownerLogoStoragePath ?? this.ownerLogoStoragePath,
      ownerEstado: ownerEstado ?? this.ownerEstado,
      ownerCiudad: ownerCiudad ?? this.ownerCiudad,
      nombre: nombre ?? this.nombre,
      descripcion: descripcion ?? this.descripcion,
      compatibilidad: compatibilidad ?? this.compatibilidad,
      precio: precio ?? this.precio,
      priceBs: priceBs ?? this.priceBs,
      stock: stock ?? this.stock,
      stockReserved: stockReserved ?? this.stockReserved,
      minOrderQty: minOrderQty ?? this.minOrderQty,
      combinedMinimum: combinedMinimum,
      imagenUrl: imagenUrl ?? this.imagenUrl,
      imageUrls: imageUrls ?? this.imageUrls,
      sku: sku ?? this.sku,
      isActive: isActive ?? this.isActive,
      category: category ?? this.category,
      ownerLatitude: ownerLatitude ?? this.ownerLatitude,
      ownerLongitude: ownerLongitude ?? this.ownerLongitude,
      distanceKmFromReference:
          distanceKmFromReference ?? this.distanceKmFromReference,
      ownerRatingAvg: ownerRatingAvg ?? this.ownerRatingAvg,
      ownerRatingCount: ownerRatingCount ?? this.ownerRatingCount,
      ownerCatalogPaidOrders30d:
          ownerCatalogPaidOrders30d ?? this.ownerCatalogPaidOrders30d,
      ownerMinOrderAmountRef:
          ownerMinOrderAmountRef ?? this.ownerMinOrderAmountRef,
      ownerMinOrderCurrency:
          ownerMinOrderCurrency ?? this.ownerMinOrderCurrency,
      ownerMinOrderUnits: ownerMinOrderUnits ?? this.ownerMinOrderUnits,
      ownerCatalogFeaturedUntil:
          ownerCatalogFeaturedUntil ?? this.ownerCatalogFeaturedUntil,
      ownerCatalogVerifiedAt:
          ownerCatalogVerifiedAt ?? this.ownerCatalogVerifiedAt,
      ownerCatalogPublishAsPlatform: ownerCatalogPublishAsPlatform ??
          this.ownerCatalogPublishAsPlatform,
      ownerSourceSupplierSegmentation: ownerSourceSupplierSegmentation ??
          this.ownerSourceSupplierSegmentation,
      ownerPlatformCatalogMarkupPct: ownerPlatformCatalogMarkupPct ??
          this.ownerPlatformCatalogMarkupPct,
      serverPublishedPriceUsd:
          serverPublishedPriceUsd ?? this.serverPublishedPriceUsd,
      serverPublishedSalePriceUsd:
          serverPublishedSalePriceUsd ?? this.serverPublishedSalePriceUsd,
      sourceSupplierName: sourceSupplierName ?? this.sourceSupplierName,
      salePriceUsd: salePriceUsd ?? this.salePriceUsd,
      discountRules: discountRules ?? this.discountRules,
      activeCampaignDiscountPercent:
          activeCampaignDiscountPercent ?? this.activeCampaignDiscountPercent,
      activePromoCampaignId:
          activePromoCampaignId ?? this.activePromoCampaignId,
      ownerPagoSoloDivisas: ownerPagoSoloDivisas ?? this.ownerPagoSoloDivisas,
      ownerEnvioTipo: ownerEnvioTipo ?? this.ownerEnvioTipo,
      ownerEnvioGratisMinimo:
          ownerEnvioGratisMinimo ?? this.ownerEnvioGratisMinimo,
      ownerEnvioGratisTodos:
          ownerEnvioGratisTodos ?? this.ownerEnvioGratisTodos,
      ownerEnvioGratisEstados:
          ownerEnvioGratisEstados ?? this.ownerEnvioGratisEstados,
      ownerTransportistas: ownerTransportistas ?? this.ownerTransportistas,
      hasWarranty: hasWarranty ?? this.hasWarranty,
      customFields: customFields ?? this.customFields,
      parentSku: parentSku ?? this.parentSku,
      variantAttributeName: variantAttributeName ?? this.variantAttributeName,
      variantAttributeValue:
          variantAttributeValue ?? this.variantAttributeValue,
      variantAttributes: variantAttributes ?? this.variantAttributes,
      variants: variants ?? this.variants,
    );
  }

  static Map<String, String> _variantAttributesFromJson(dynamic raw) {
    if (raw == null) return const {};
    if (raw is! Map) return const {};
    final out = <String, String>{};
    for (final entry in raw.entries) {
      final key = entry.key.toString().trim();
      final value = entry.value?.toString().trim() ?? '';
      if (key.isEmpty || value.isEmpty) continue;
      out[key] = value;
    }
    return out;
  }

  static double? _asNullableDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  static Map<String, dynamic>? _discountRulesFromJson(dynamic raw) {
    if (raw == null) return null;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return null;
  }

  static double _ownerMinOrderAmountFromProfiles(dynamic profiles) {
    final m = _profilesMap(profiles);
    if (m == null) return 0;
    final v = m['min_order_amount_ref'];
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? 0;
  }

  static int? _ownerMinOrderUnitsFromProfiles(dynamic profiles) {
    final m = _profilesMap(profiles);
    if (m == null || !m.containsKey('min_order_units')) return null;
    final v = m['min_order_units'];
    if (v == null) return null;
    final n = v is num ? v.toInt() : int.tryParse(v.toString());
    if (n == null || n < 1) return null;
    return n;
  }

  static MinOrderCurrency _ownerMinOrderCurrencyFromProfiles(dynamic profiles) {
    final m = _profilesMap(profiles);
    if (m == null) return MinOrderCurrency.ref;
    return MinOrderCurrency.parse(m['min_order_currency']?.toString());
  }

  static DateTime? _ownerFeaturedUntilFromProfiles(dynamic profiles) {
    final m = _profilesMap(profiles);
    if (m == null) return null;
    final raw = m['catalog_featured_until'];
    if (raw == null) return null;
    return DateTime.tryParse(raw.toString());
  }

  static DateTime? _ownerVerifiedAtFromProfiles(dynamic profiles) {
    final m = _profilesMap(profiles);
    if (m == null) return null;
    final raw = m['catalog_verified_at'];
    if (raw == null) return null;
    return DateTime.tryParse(raw.toString());
  }

  static Map<String, dynamic>? _profilesMap(dynamic profiles) {
    if (profiles == null) return null;
    if (profiles is Map) return Map<String, dynamic>.from(profiles);
    if (profiles is List && profiles.isNotEmpty && profiles.first is Map) {
      return Map<String, dynamic>.from(profiles.first as Map);
    }
    return null;
  }

  static int? _ownerCatalogBoostFromProfiles(dynamic profiles) {
    if (profiles == null) return null;
    Map<String, dynamic>? m;
    if (profiles is Map) {
      m = Map<String, dynamic>.from(profiles);
    } else if (profiles is List &&
        profiles.isNotEmpty &&
        profiles.first is Map) {
      m = Map<String, dynamic>.from(profiles.first as Map);
    }
    if (m == null) return null;
    final v = m['catalog_paid_orders_30d'];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '');
  }

  static bool _ownerPagoSoloDivisasFromProfiles(dynamic profiles) {
    if (profiles == null) return false;
    Map<String, dynamic>? m;
    if (profiles is Map) {
      m = Map<String, dynamic>.from(profiles);
    } else if (profiles is List &&
        profiles.isNotEmpty &&
        profiles.first is Map) {
      m = Map<String, dynamic>.from(profiles.first as Map);
    }
    if (m == null) return false;
    final raw = m['pago_solo_divisas'];
    if (raw is bool) return raw;
    return raw?.toString().toLowerCase() == 'true';
  }

  static (double?, int?) _ownerReputationFromProfiles(dynamic profiles) {
    if (profiles == null) return (null, null);
    Map<String, dynamic>? m;
    if (profiles is Map) {
      m = Map<String, dynamic>.from(profiles);
    } else if (profiles is List &&
        profiles.isNotEmpty &&
        profiles.first is Map) {
      m = Map<String, dynamic>.from(profiles.first as Map);
    }
    if (m == null) return (null, null);
    double? avg;
    final a = m['rating_avg_received_rolling100'] ?? m['rating_avg_received'];
    if (a is num) {
      avg = a.toDouble();
    } else {
      avg = double.tryParse(a?.toString() ?? '');
    }
    int? cnt;
    final c =
        m['rating_count_received_rolling100'] ?? m['rating_count_received'];
    if (c is int) {
      cnt = c;
    } else if (c is num) {
      cnt = c.toInt();
    } else {
      cnt = int.tryParse(c?.toString() ?? '');
    }
    return (avg, cnt);
  }

  static String? _nullableUuid(dynamic v) {
    final s = v?.toString().trim();
    if (s == null || s.isEmpty) return null;
    return s;
  }

  /// PostgREST devuelve `profiles` como objeto anidado al hacer select con join.
  static String? _ownerBusinessNameFromProfiles(dynamic profiles) {
    return _profileFieldFromProfiles(profiles, 'business_name');
  }

  static String? _ownerLogoStoragePathFromProfiles(dynamic profiles) {
    return _profileFieldFromProfiles(profiles, 'logo_storage_path');
  }

  static String? _profileFieldFromProfiles(dynamic profiles, String field) {
    if (profiles == null) return null;
    if (profiles is Map) {
      final m = Map<String, dynamic>.from(profiles);
      return _nullableText(m[field]);
    }
    if (profiles is List && profiles.isNotEmpty) {
      final first = profiles.first;
      if (first is Map) {
        return _nullableText(Map<String, dynamic>.from(first)[field]);
      }
    }
    return null;
  }

  static (double?, double?) _ownerLatLngFromProfiles(dynamic profiles) {
    Map<String, dynamic>? m;
    if (profiles == null) return (null, null);
    if (profiles is Map) {
      m = Map<String, dynamic>.from(profiles);
    } else if (profiles is List && profiles.isNotEmpty) {
      final first = profiles.first;
      if (first is Map) m = Map<String, dynamic>.from(first);
    }
    if (m == null) return (null, null);
    final la = m['latitude'];
    final lo = m['longitude'];
    double? lat;
    double? lng;
    if (la is num) {
      lat = la.toDouble();
    } else if (la != null) {
      lat = double.tryParse(la.toString());
    }
    if (lo is num) {
      lng = lo.toDouble();
    } else if (lo != null) {
      lng = double.tryParse(lo.toString());
    }
    return (lat, lng);
  }

  static (String?, String?) _ownerLocationFromProfiles(dynamic profiles) {
    if (profiles == null) return (null, null);
    Map<String, dynamic>? m;
    if (profiles is Map) {
      m = Map<String, dynamic>.from(profiles);
    } else if (profiles is List && profiles.isNotEmpty) {
      final first = profiles.first;
      if (first is Map) m = Map<String, dynamic>.from(first);
    }
    if (m == null) return (null, null);
    return (_nullableText(m['estado']), _nullableText(m['ciudad']));
  }

  static String? _nullableText(dynamic value) {
    if (value == null) return null;
    final s = value.toString().trim();
    return s.isEmpty ? null : s;
  }

  static bool _parseBool(dynamic value) {
    if (value is bool) return value;
    return value?.toString().toLowerCase() == 'true';
  }

  static String? _nullableUrl(dynamic value) {
    if (value == null) return null;
    final s = value.toString().trim();
    return s.isEmpty ? null : s;
  }

  static double _asDouble(dynamic value) {
    if (value == null) return 0;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0;
  }

  static int _asInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? 0;
  }
}
