import 'catalog_seller_identity.dart';
import 'catalog_sort_mode.dart';

/// Filtros del catálogo de repuestos (consultas a `products`).
class CatalogFilters {
  const CatalogFilters({
    this.searchQuery,
    this.ownerId,
    this.ownerIds = const [],
    this.ownerEstado,
    this.ownerCiudad,
    this.minPrice,
    this.maxPrice,
    this.onlyActiveProducts = true,
    this.sortMode = CatalogSortMode.defaultMode,
    this.sortReferenceLat,
    this.sortReferenceLng,
    this.minOwnerRatingAvg,
    this.minOwnerRatingCount,
    this.onlyWithCommercialDiscount = false,
    this.onlyUsdPromotion = false,
    this.onlyEnvioIncluido = false,
    this.category,
    this.categoryAnyOf = const [],
    this.productIds = const [],
    this.includeBlankCategory = false,
    this.brandField,
  });

  /// Texto libre: nombre del repuesto y ubicación del importador (`profiles.estado` / `ciudad`).
  final String? searchQuery;

  /// `profiles.id` del importador; `null` = todos. Preferir [ownerIds] para varios.
  final String? ownerId;

  /// IDs de importadores a incluir; vacío = sin filtro por proveedor.
  final List<String> ownerIds;

  /// Filtro por estado del importador (`profiles.estado`, ilike).
  final String? ownerEstado;

  /// Filtro por ciudad del importador (`profiles.ciudad`, ilike).
  final String? ownerCiudad;

  /// Precio mínimo en USD (`price_usd`).
  final double? minPrice;

  /// Precio máximo en USD (`price_usd`).
  final double? maxPrice;

  /// Catálogo público (aliados): solo filas con `is_active = true`.
  /// Inventario del importador: `false` para incluir pausados.
  final bool onlyActiveProducts;

  /// Orden de resultados (E2.2): recomendado, cercanía o reputación.
  final CatalogSortMode sortMode;

  /// Punto de referencia para [CatalogSortMode.nearest].
  final double? sortReferenceLat;
  final double? sortReferenceLng;

  /// Umbral mínimo sobre `profiles.rating_avg_received_rolling100` (E2.2).
  final double? minOwnerRatingAvg;

  /// Umbral mínimo sobre `profiles.rating_count_received_rolling100` (E2.2).
  final int? minOwnerRatingCount;

  /// Solo productos con oferta directa (`sale_price_usd`) o tramos por volumen.
  final bool onlyWithCommercialDiscount;

  /// Solo productos con precio USD de promoción (`sale_price_usd` > 0).
  final bool onlyUsdPromotion;

  /// Solo proveedores con flete incluido (`profiles.envio_tipo` = INCLUIDO).
  final bool onlyEnvioIncluido;

  /// Categoría exacta de `products.category` (vitrina de un mayorista).
  final String? category;

  /// Varias escrituras de la misma categoría (singular, plural o typo).
  final List<String> categoryAnyOf;

  /// Productos ya clasificados por la web. Si viene lleno, manda sobre
  /// [category] y [categoryAnyOf].
  final List<String> productIds;

  /// Incluye productos con categoría vacía. Solo lo pide Inicio web en Accesorios.
  final bool includeBlankCategory;
  final MapEntry<String, String>? brandField;

  static const CatalogFilters empty = CatalogFilters(onlyActiveProducts: true);

  /// Vitrina de un mayorista: solo su catálogo activo, opcionalmente una categoría.
  factory CatalogFilters.importerStore({
    required String importerId,
    String? category,
  }) {
    final cat = category?.trim();
    return CatalogFilters(
      ownerId: importerId.trim(),
      onlyActiveProducts: true,
      category: (cat == null || cat.isEmpty) ? null : cat,
    );
  }

  bool get sortByDistanceFromReference =>
      sortMode == CatalogSortMode.nearest &&
      sortReferenceLat != null &&
      sortReferenceLng != null &&
      !sortReferenceLat!.isNaN &&
      !sortReferenceLng!.isNaN;

  bool get hasReputationThreshold =>
      (minOwnerRatingAvg != null && minOwnerRatingAvg! > 0) ||
      (minOwnerRatingCount != null && minOwnerRatingCount! > 0);

  bool get hasAnyFilter {
    final q = searchQuery?.trim();
    return (q != null && q.isNotEmpty) ||
        ownerIds.isNotEmpty ||
        (ownerId != null && ownerId!.trim().isNotEmpty) ||
        (ownerEstado != null && ownerEstado!.trim().isNotEmpty) ||
        (ownerCiudad != null && ownerCiudad!.trim().isNotEmpty) ||
        minPrice != null ||
        maxPrice != null ||
        hasReputationThreshold ||
        onlyWithCommercialDiscount ||
        onlyUsdPromotion ||
        onlyEnvioIncluido ||
        (category != null && category!.trim().isNotEmpty) ||
        categoryAnyOf.isNotEmpty ||
        productIds.isNotEmpty ||
        brandField != null ||
        sortMode != CatalogSortMode.defaultMode;
  }

  List<String> get effectiveOwnerIds {
    if (ownerIds.isNotEmpty) {
      return ownerIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
    final single = ownerId?.trim();
    if (single != null && single.isNotEmpty) return [single];
    return const [];
  }

  CatalogFilters copyWith({
    String? searchQuery,
    String? ownerId,
    List<String>? ownerIds,
    String? ownerEstado,
    String? ownerCiudad,
    double? minPrice,
    double? maxPrice,
    bool? onlyActiveProducts,
    CatalogSortMode? sortMode,
    double? sortReferenceLat,
    double? sortReferenceLng,
    double? minOwnerRatingAvg,
    int? minOwnerRatingCount,
    bool? onlyWithCommercialDiscount,
    bool? onlyUsdPromotion,
    bool? onlyEnvioIncluido,
    String? category,
    List<String>? categoryAnyOf,
    List<String>? productIds,
    bool? includeBlankCategory,
    bool clearSortReference = false,
    bool clearMinOwnerRatingAvg = false,
    bool clearMinOwnerRatingCount = false,
    bool clearCategory = false,
  }) {
    return CatalogFilters(
      searchQuery: searchQuery ?? this.searchQuery,
      ownerId: ownerId ?? this.ownerId,
      ownerIds: ownerIds ?? this.ownerIds,
      ownerEstado: ownerEstado ?? this.ownerEstado,
      ownerCiudad: ownerCiudad ?? this.ownerCiudad,
      minPrice: minPrice ?? this.minPrice,
      maxPrice: maxPrice ?? this.maxPrice,
      onlyActiveProducts: onlyActiveProducts ?? this.onlyActiveProducts,
      sortMode: sortMode ?? this.sortMode,
      sortReferenceLat:
          clearSortReference ? null : (sortReferenceLat ?? this.sortReferenceLat),
      sortReferenceLng:
          clearSortReference ? null : (sortReferenceLng ?? this.sortReferenceLng),
      minOwnerRatingAvg: clearMinOwnerRatingAvg
          ? null
          : (minOwnerRatingAvg ?? this.minOwnerRatingAvg),
      minOwnerRatingCount: clearMinOwnerRatingCount
          ? null
          : (minOwnerRatingCount ?? this.minOwnerRatingCount),
      onlyWithCommercialDiscount:
          onlyWithCommercialDiscount ?? this.onlyWithCommercialDiscount,
      onlyUsdPromotion: onlyUsdPromotion ?? this.onlyUsdPromotion,
      onlyEnvioIncluido: onlyEnvioIncluido ?? this.onlyEnvioIncluido,
      category: clearCategory ? null : (category ?? this.category),
      categoryAnyOf:
          clearCategory ? const [] : (categoryAnyOf ?? this.categoryAnyOf),
      productIds: clearCategory ? const [] : (productIds ?? this.productIds),
      includeBlankCategory: clearCategory
          ? false
          : (includeBlankCategory ?? this.includeBlankCategory),
      brandField: brandField,
    );
  }
}

/// Opción para el desplegable de importador (`profiles`).
class ImporterOption {
  const ImporterOption({
    required this.id,
    required this.businessName,
    this.estado,
    this.ciudad,
    this.catalogFeaturedUntil,
    this.logoStoragePath,
    this.catalogPublishAsPlatform = false,
  });

  final String id;

  /// Nombre legal / comercial del mayorista (ops / Admin).
  final String businessName;
  final String? estado;
  final String? ciudad;
  final DateTime? catalogFeaturedUntil;
  final String? logoStoragePath;

  /// Admin: el minorista ve [displayName] = B2B Conecta.
  final bool catalogPublishAsPlatform;

  /// Nombre público al minorista.
  String get displayName => CatalogSellerIdentity.displaySupplier(
        ownerBusinessName: businessName,
        publishAsPlatform: catalogPublishAsPlatform,
      );

  bool get isCatalogFeatured {
    final until = catalogFeaturedUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  /// Línea corta para tooltip (ubicación del proveedor).
  String get ubicacionLine {
    final e = estado?.trim();
    final c = ciudad?.trim();
    if ((e == null || e.isEmpty) && (c == null || c.isEmpty)) {
      return 'Ubicación no indicada';
    }
    if (e != null && e.isNotEmpty && c != null && c.isNotEmpty) {
      return '$e · $c';
    }
    return e ?? c ?? '';
  }
}
