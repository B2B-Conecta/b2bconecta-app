import 'package:motolink_pro_app/features/inventory/product_images.dart';

/// Nivel de coincidencia verificable entre el producto original y una alternativa.
enum CompatibilityTier {
  exactApplication,
  variantOrSpec,
  categoryOnly,
  catalogOther;

  String get label => switch (this) {
        CompatibilityTier.exactApplication => 'Aplicación compatible',
        CompatibilityTier.variantOrSpec => 'Variante / misma familia',
        CompatibilityTier.categoryOnly => 'Compatibilidad por verificar',
        CompatibilityTier.catalogOther => 'Catálogo',
      };
}

enum CatalogSortMode {
  closestToSubtotal,
  compatibility,
  priceAsc,
  stockDesc;

  String get label => switch (this) {
        CatalogSortMode.closestToSubtotal => 'Más cercano al subtotal',
        CatalogSortMode.compatibility => 'Compatibilidad',
        CatalogSortMode.priceAsc => 'Menor precio',
        CatalogSortMode.stockDesc => 'Mayor stock',
      };
}

/// Producto candidato del catálogo del importador para sustitución o complemento.
class AdjustmentCatalogCandidate {
  const AdjustmentCatalogCandidate({
    required this.id,
    required this.name,
    required this.sku,
    required this.price,
    required this.stock,
    this.image,
    this.variantLabel,
    this.parentSku,
    this.category,
    this.compatibility,
    this.minOrderQty = 1,
    this.minimumGroupId,
  });

  final String id;
  final String name;
  final String sku;
  final String? image;
  final double price;
  final int stock;
  final String? variantLabel;
  final String? parentSku;
  final String? category;
  final String? compatibility;
  final int minOrderQty;
  final String? minimumGroupId;

  bool get hasStock => stock > 0;
  bool coversQty(int qty) => qty > 0 && qty <= stock;

  factory AdjustmentCatalogCandidate.fromMap(
    Map<String, dynamic> map, {
    required String currency,
  }) {
    final stock = (map['stock'] as num?)?.toInt() ?? 0;
    final reserved = (map['stock_reserved'] as num?)?.toInt() ?? 0;
    final available = (stock - reserved).clamp(0, 1 << 30);
    final rawPrice = currency == 'USD'
        ? ((map['sale_price_usd'] as num?) ?? (map['price_usd'] as num?) ?? 0)
        : ((map['price_usd'] as num?) ?? 0);
    final images = parseProductImageUrlsJson(
      map['image_urls'],
      legacyImageUrl: map['image_url']?.toString(),
    );
    final vName = map['variant_attribute_name']?.toString().trim() ?? '';
    final vVal = map['variant_attribute_value']?.toString().trim() ?? '';
    String? variant;
    if (vVal.isNotEmpty) {
      variant = vName.isNotEmpty ? '$vName: $vVal' : vVal;
    } else if (map['variant_attributes'] is Map) {
      final attrs = (map['variant_attributes'] as Map)
          .entries
          .where((e) => e.value != null && e.value.toString().trim().isNotEmpty)
          .map((e) => '${e.key}: ${e.value}')
          .join(' · ');
      if (attrs.isNotEmpty) variant = attrs;
    }
    return AdjustmentCatalogCandidate(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Producto',
      sku: map['sku']?.toString() ?? '',
      image: productCoverImageUrl(images),
      price: rawPrice.toDouble(),
      stock: available,
      variantLabel: variant,
      parentSku: _clean(map['parent_sku']),
      category: _clean(map['category']),
      compatibility: _clean(map['compatibility']),
      minOrderQty: ((map['min_order_qty'] as num?)?.toInt() ?? 1).clamp(1, 1 << 20),
      minimumGroupId: _clean(map['minimum_group_id']),
    );
  }

  static String? _clean(Object? raw) {
    final s = raw?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }
}

/// Proyección financiera al considerar agregar/sustituir un candidato con [qty].
class ProjectedComparison {
  const ProjectedComparison({
    required this.originalSubtotal,
    required this.currentProposedSubtotal,
    required this.candidateLineSubtotal,
  });

  final double originalSubtotal;
  final double currentProposedSubtotal;
  final double candidateLineSubtotal;

  double get projectedSubtotal =>
      _round2(currentProposedSubtotal + candidateLineSubtotal);

  /// Diferencia respecto al subtotal original (`< 0` falta, `0` iguala, `> 0` excede).
  double get difference => _round2(projectedSubtotal - originalSubtotal);

  bool get exceedsOriginal => difference > 0.005;
  bool get matchesOriginal => difference.abs() <= 0.005;
  double get missingAmount => difference < -0.005 ? _round2(-difference) : 0;
  double get excessAmount => difference > 0.005 ? difference : 0;

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}

Set<String> _meaningfulTokens(String? text) {
  if (text == null || text.trim().isEmpty) return const {};
  const stop = {
    'para',
    'moto',
    'motos',
    'del',
    'con',
    'sin',
    'por',
    'una',
    'los',
    'las',
    'tipo',
  };
  return text
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((t) => t.length >= 3 && !stop.contains(t))
      .toSet();
}

/// Clasifica la compatibilidad de [candidate] respecto a [target].
CompatibilityTier classifyCandidateCompatibility(
  AdjustmentCatalogCandidate candidate, {
  AdjustmentCatalogCandidate? target,
}) {
  if (target == null) return CompatibilityTier.catalogOther;

  final tParent = target.parentSku?.toLowerCase();
  final cParent = candidate.parentSku?.toLowerCase();
  if (tParent != null && cParent != null && tParent == cParent) {
    return CompatibilityTier.variantOrSpec;
  }

  final targetCompatTokens = _meaningfulTokens(target.compatibility);
  final candCompatTokens = _meaningfulTokens(candidate.compatibility);
  if (targetCompatTokens.isNotEmpty &&
      candCompatTokens.intersection(targetCompatTokens).isNotEmpty) {
    return CompatibilityTier.exactApplication;
  }

  final tCat = target.category?.toLowerCase();
  final cCat = candidate.category?.toLowerCase();
  if (tCat != null && cCat != null && tCat == cCat) {
    return CompatibilityTier.categoryOnly;
  }

  return CompatibilityTier.catalogOther;
}

/// Cantidad inicial sugerida: en sustitución, las unidades faltantes si alcanza el stock.
int suggestedInitialQty(
  AdjustmentCatalogCandidate candidate, {
  int? missingUnits,
}) {
  if (candidate.stock <= 0) return 0;
  if (missingUnits != null && missingUnits > 0) {
    return candidate.stock >= missingUnits ? missingUnits : candidate.stock;
  }
  return 1;
}

/// Filtra y ordena candidatos según compatibilidad, tope de subtotal y criterio elegido.
List<AdjustmentCatalogCandidate> rankCatalogCandidates(
  List<AdjustmentCatalogCandidate> candidates, {
  required double originalSubtotal,
  required double currentProposedSubtotal,
  required int Function(AdjustmentCatalogCandidate) qtyFor,
  AdjustmentCatalogCandidate? target,
  CatalogSortMode sort = CatalogSortMode.closestToSubtotal,
  bool onlyWithinOriginal = false,
}) {
  ProjectedComparison project(AdjustmentCatalogCandidate c) {
    final q = qtyFor(c);
    return ProjectedComparison(
      originalSubtotal: originalSubtotal,
      currentProposedSubtotal: currentProposedSubtotal,
      candidateLineSubtotal: q * c.price,
    );
  }

  final filtered = onlyWithinOriginal
      ? candidates.where((c) => !project(c).exceedsOriginal).toList()
      : List<AdjustmentCatalogCandidate>.from(candidates);

  filtered.sort((a, b) {
    final tierA = classifyCandidateCompatibility(a, target: target).index;
    final tierB = classifyCandidateCompatibility(b, target: target).index;
    final diffA = project(a).difference.abs();
    final diffB = project(b).difference.abs();

    // En sustitución sin búsqueda libre, prioriza siempre stock disponible antes que agotados.
    if (a.hasStock != b.hasStock) {
      return a.hasStock ? -1 : 1;
    }

    return switch (sort) {
      CatalogSortMode.closestToSubtotal => () {
          final byDiff = diffA.compareTo(diffB);
          if (byDiff != 0) return byDiff;
          final byTier = tierA.compareTo(tierB);
          if (byTier != 0) return byTier;
          return a.name.compareTo(b.name);
        }(),
      CatalogSortMode.compatibility => () {
          final byTier = tierA.compareTo(tierB);
          if (byTier != 0) return byTier;
          final byDiff = diffA.compareTo(diffB);
          if (byDiff != 0) return byDiff;
          return a.name.compareTo(b.name);
        }(),
      CatalogSortMode.priceAsc => () {
          final byPrice = a.price.compareTo(b.price);
          if (byPrice != 0) return byPrice;
          return a.name.compareTo(b.name);
        }(),
      CatalogSortMode.stockDesc => () {
          final byStock = b.stock.compareTo(a.stock);
          if (byStock != 0) return byStock;
          return a.name.compareTo(b.name);
        }(),
    };
  });

  return filtered;
}
