/// Campaña promocional E1.2 (banner / popup en catálogo y vallas de terceros).
class PromoCampaignModel {
  const PromoCampaignModel({
    required this.id,
    required this.internalTitle,
    this.displayTitle,
    this.offerCode,
    required this.campaignType,
    required this.imageStoragePath,
    required this.imagePublicUrl,
    this.imageWidth,
    this.imageHeight,
    this.mobileImageStoragePath,
    this.mobileImagePublicUrl,
    this.mobileImageWidth,
    this.mobileImageHeight,
    this.importadorId,
    this.productId,
    this.productIds = const [],
    this.discountPercent,
    this.productDiscountPercents = const {},
    this.productQuantities = const {},
    this.comboCurrencyMode = comboCurrencyUsd,
    this.comboPriceUsd,
    required this.actionType,
    required this.startsAt,
    required this.endsAt,
    required this.priority,
    required this.isActive,
    this.createdAt,
    this.sponsorType = sponsorImportador,
    this.audience = audienceAliado,
    this.advertiserName,
    this.externalUrl,
  });

  static const typeBanner = 'banner';
  static const typePopup = 'popup';
  static const actionNone = 'none';
  static const actionFilterImporter = 'filter_importer';
  static const actionExternalUrl = 'external_url';
  static const actionOpenStore = 'open_store';
  static const actionOpenProduct = 'open_product';
  static const actionOpenCombo = 'open_combo';
  static const comboCurrencyUsd = 'usd';
  static const comboCurrencyRef = 'ref';
  static const comboCurrencyBoth = 'both';

  static const sponsorImportador = 'importador';
  static const sponsorTercero = 'tercero';

  static const audienceAliado = 'aliado';
  static const audienceImportador = 'importador';
  static const audienceAmbos = 'ambos';

  final String id;
  final String internalTitle;
  final String? displayTitle;
  final String? offerCode;
  final String campaignType;
  final String imageStoragePath;
  final String imagePublicUrl;
  final int? imageWidth;
  final int? imageHeight;
  final String? mobileImageStoragePath;
  final String? mobileImagePublicUrl;
  final int? mobileImageWidth;
  final int? mobileImageHeight;

  String imageUrlForWidth(double width) {
    final desktop = imagePublicUrl.trim();
    final mobile = mobileImagePublicUrl?.trim() ?? '';
    if (width < 600 && mobile.isNotEmpty) return mobile;
    if (desktop.isNotEmpty) return desktop;
    return mobile;
  }

  /// Hay creativo usable (desktop o móvil) para mostrar la valla.
  bool get hasDisplayCreative => imageUrlForWidth(1200).isNotEmpty;

  final String? importadorId;

  /// Compat: primer producto de [productIds].
  final String? productId;
  final List<String> productIds;

  /// % general de la valla. Si un producto no tiene el suyo, usa este.
  final double? discountPercent;

  /// % de esta valla por producto. Sin clave hereda [discountPercent].
  /// 0 = ese producto queda sin descuento de esta valla.
  final Map<String, double> productDiscountPercents;

  /// Cantidad fija por SKU de una oferta tipo combo.
  final Map<String, int> productQuantities;

  /// Combos siempre se definen en divisas (USD); se conserva por compatibilidad.
  final String comboCurrencyMode;

  /// Monto promocional fijo del combo en divisas (USD).
  final double? comboPriceUsd;

  int? get fixedComboPriceCents {
    final price = comboPriceUsd;
    return price != null && price.isFinite && price >= 0.01
        ? (price * 100).round()
        : null;
  }

  /// Allocates the fixed total in cents using the same SKU order as checkout.
  int fixedComboLineCents(String productId) {
    final cents = BigInt.from(fixedComboPriceCents!);
    final units = productQuantities.values.fold(0, (sum, qty) => sum + qty);
    final ids = productQuantities.keys.toList()..sort();
    var preceding = 0;
    for (final id in ids) {
      final quantity = productQuantities[id]!;
      if (id == productId) {
        final totalUnits = BigInt.from(units);
        return ((cents * BigInt.from(preceding + quantity) ~/ totalUnits) -
                (cents * BigInt.from(preceding) ~/ totalUnits))
            .toInt();
      }
      preceding += quantity;
    }
    throw ArgumentError.value(productId, 'productId');
  }

  final String actionType;
  final DateTime startsAt;
  final DateTime endsAt;
  final int priority;
  final bool isActive;
  final DateTime? createdAt;
  final String sponsorType;
  final String audience;
  final String? advertiserName;
  final String? externalUrl;

  bool get isBanner => campaignType == typeBanner;
  bool get isPopup => campaignType == typePopup;
  bool get isThirdParty => sponsorType == sponsorTercero;
  bool get isImporterSponsored => sponsorType == sponsorImportador;

  /// Ventana de fechas inclusiva por día local (alineada a Caracas en SQL).
  String scheduleStatus({DateTime? now}) {
    final clock = now ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    final startDay = DateTime(startsAt.year, startsAt.month, startsAt.day);
    final endDay = DateTime(endsAt.year, endsAt.month, endsAt.day);
    if (today.isBefore(startDay)) return 'programada';
    if (today.isAfter(endDay)) return 'vencida';
    return 'vigente';
  }

  bool get isScheduleLive => scheduleStatus() == 'vigente';

  /// Sello corto para el listado admin: flag `is_active`.
  String get adminActiveSealLabel => isActive ? 'Activa' : 'Desactivada';

  /// Sello de calendario cuando la campaña está marcada activa.
  String? get adminScheduleSealLabel {
    if (!isActive) return null;
    return switch (scheduleStatus()) {
      'programada' => 'Programada',
      'vencida' => 'Vencida',
      _ => 'En vitrina',
    };
  }

  List<String> get resolvedProductIds {
    final fromList =
        productIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (fromList.isNotEmpty) return fromList;
    final single = productId?.trim();
    if (single != null && single.isNotEmpty) return [single];
    return const [];
  }

  bool get filtersImporter =>
      actionType == actionFilterImporter &&
      importadorId != null &&
      importadorId!.trim().isNotEmpty;

  bool get opensExternalUrl {
    final url = externalUrl?.trim();
    return actionType == actionExternalUrl && url != null && url.isNotEmpty;
  }

  bool get opensStore =>
      actionType == actionOpenStore &&
      importadorId != null &&
      importadorId!.trim().isNotEmpty;

  bool get opensProduct =>
      (actionType == actionOpenProduct || actionType == actionOpenCombo) &&
      importadorId != null &&
      importadorId!.trim().isNotEmpty &&
      resolvedProductIds.isNotEmpty;

  bool get opensCombo => opensProduct && actionType == actionOpenCombo;

  bool get hasProductDiscount {
    if (resolvedProductIds.isEmpty) return false;
    final general = discountPercent;
    if (general != null && general > 0 && general < 100) return true;
    for (final id in resolvedProductIds) {
      final own = productDiscountPercents[id];
      if (own != null && own > 0 && own < 100) return true;
    }
    return false;
  }

  /// % que ve ese producto en esta valla.
  /// Vacío hereda el general. 0 explícito no hereda y no descuenta.
  double? effectivePercentFor(String productId) {
    final id = productId.trim();
    if (id.isEmpty || !resolvedProductIds.contains(id)) return null;
    if (productDiscountPercents.containsKey(id)) {
      final own = productDiscountPercents[id];
      if (own == null || own <= 0 || own >= 100) return null;
      return own;
    }
    return discountPercent;
  }

  bool get isTappable =>
      filtersImporter || opensExternalUrl || opensStore || opensProduct;

  static Map<String, int> parseProductQuantities(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <String, int>{};
    raw.forEach((key, value) {
      final id = key.toString().trim();
      final qty = value is num ? value.toInt() : int.tryParse('$value');
      if (id.isNotEmpty && qty != null && qty > 0) out[id] = qty;
    });
    return out;
  }

  static String parseComboCurrencyMode(dynamic raw) {
    final mode = raw?.toString().trim().toLowerCase();
    if (mode == comboCurrencyUsd ||
        mode == comboCurrencyRef ||
        mode == comboCurrencyBoth) {
      return mode!;
    }
    return comboCurrencyUsd;
  }

  static double? parseComboPriceUsd(dynamic raw) {
    if (raw == null) return null;
    final n = raw is num
        ? raw.toDouble()
        : double.tryParse(raw.toString().trim().replaceAll(',', '.'));
    if (n == null || n <= 0 || n >= 100000000) return null;
    return double.parse(n.toStringAsFixed(2));
  }

  static double? parseDiscountPercent(dynamic raw) {
    if (raw == null) return null;
    final n = raw is num ? raw.toDouble() : double.tryParse(raw.toString());
    if (n == null || n <= 0 || n >= 100) return null;
    return n;
  }

  /// Campo vacío = sin override. 0 es válido y significa sin descuento.
  static double? parseProductDiscountOverride(String raw) {
    final t = raw.trim().replaceAll(',', '.');
    if (t.isEmpty) return null;
    final n = double.tryParse(t);
    if (n == null || n < 0 || n >= 100) return null;
    return n;
  }

  static bool isBlankOrValidProductDiscountOverride(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return true;
    return parseProductDiscountOverride(t) != null;
  }

  static Map<String, double> parseProductDiscountPercents(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <String, double>{};
    raw.forEach((key, value) {
      final id = key.toString().trim();
      if (id.isEmpty) return;
      final n = value is num
          ? value.toDouble()
          : double.tryParse(value.toString().replaceAll(',', '.'));
      if (n == null || n < 0 || n >= 100) return;
      out[id] = n;
    });
    return out;
  }

  String get destinationCtaLabel {
    if (opensCombo) return 'Ver combo y agregar';
    if (opensProduct) {
      return resolvedProductIds.length > 1
          ? 'Ver ofertas y agregar'
          : 'Ver oferta y agregar';
    }
    if (opensStore) return 'Ver vitrina';
    if (filtersImporter) return 'Ver proveedor';
    return '';
  }

  String get badgeLabel => isThirdParty ? 'Publicidad' : 'Promoción';

  String get promoLabel {
    if (isThirdParty) {
      final adv = advertiserName?.trim();
      if (adv != null && adv.isNotEmpty) return adv;
    }
    final t = displayTitle?.trim();
    if (t != null && t.isNotEmpty) return t;
    return isThirdParty ? 'Anuncio' : 'Promoción';
  }

  static String audienceLabelEs(String? value) {
    switch (value?.trim()) {
      case audienceAliado:
        return 'Solo tiendas minoristas';
      case audienceImportador:
        return 'Solo importadores';
      case audienceAmbos:
        return 'Tiendas tiendas minoristas e importadores';
      default:
        return value ?? '—';
    }
  }

  static List<String> _parseProductIds(dynamic raw, {String? fallbackId}) {
    final out = <String>[];
    if (raw is List) {
      for (final e in raw) {
        final id = e?.toString().trim() ?? '';
        if (id.isNotEmpty && !out.contains(id)) out.add(id);
      }
    }
    if (out.isEmpty) {
      final single = fallbackId?.trim();
      if (single != null && single.isNotEmpty) out.add(single);
    }
    return out;
  }

  factory PromoCampaignModel.fromJson(Map<String, dynamic> json) {
    final single = json['product_id']?.toString();
    final ids = _parseProductIds(json['product_ids'], fallbackId: single);
    return PromoCampaignModel(
      id: json['id']?.toString() ?? '',
      internalTitle: json['internal_title']?.toString() ?? '',
      offerCode: json['offer_code']?.toString(),
      displayTitle: json['display_title']?.toString(),
      campaignType: json['campaign_type']?.toString() ?? typeBanner,
      imageStoragePath: json['image_storage_path']?.toString() ?? '',
      imagePublicUrl: json['image_public_url']?.toString() ?? '',
      imageWidth: (json['image_width'] as num?)?.toInt(),
      imageHeight: (json['image_height'] as num?)?.toInt(),
      mobileImagePublicUrl: json['mobile_image_public_url']?.toString(),
      mobileImageStoragePath: json['mobile_image_storage_path']?.toString(),
      mobileImageWidth: (json['mobile_image_width'] as num?)?.toInt(),
      mobileImageHeight: (json['mobile_image_height'] as num?)?.toInt(),
      importadorId: json['importador_id']?.toString(),
      productId: ids.isEmpty ? single : ids.first,
      productIds: ids,
      discountPercent: parseDiscountPercent(json['discount_percent']),
      productDiscountPercents: parseProductDiscountPercents(
        json['product_discount_percents'],
      ),
      productQuantities: parseProductQuantities(json['product_quantities']),
      comboCurrencyMode: parseComboCurrencyMode(json['combo_currency_mode']),
      comboPriceUsd: parseComboPriceUsd(json['combo_price_usd']),
      actionType: json['action_type']?.toString() ?? actionNone,
      startsAt: DateTime.parse(json['starts_at'].toString()).toLocal(),
      endsAt: DateTime.parse(json['ends_at'].toString()).toLocal(),
      priority: (json['priority'] as num?)?.toInt() ?? 0,
      isActive: json['is_active'] == true,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())?.toLocal()
          : null,
      sponsorType: json['sponsor_type']?.toString() ?? sponsorImportador,
      audience: json['audience']?.toString() ?? audienceAliado,
      advertiserName: json['advertiser_name']?.toString(),
      externalUrl: json['external_url']?.toString(),
    );
  }

  Map<String, double> _productDiscountJson(List<String> ids) {
    if (ids.isEmpty || productDiscountPercents.isEmpty) return const {};
    final out = <String, double>{};
    for (final id in ids) {
      final pct = productDiscountPercents[id];
      if (pct == null || pct < 0 || pct >= 100) continue;
      out[id] = pct;
    }
    return out;
  }

  Map<String, int> _productQuantityJson(List<String> ids) => {
        for (final id in ids)
          if (productQuantities[id] != null && productQuantities[id]! > 0)
            id: productQuantities[id]!,
      };

  Map<String, dynamic> toInsertJson({required String createdBy}) {
    final ids = resolvedProductIds;
    return {
      'internal_title': internalTitle.trim(),
      if (offerCode?.trim().isNotEmpty == true) 'offer_code': offerCode!.trim(),
      'display_title':
          displayTitle?.trim().isEmpty ?? true ? null : displayTitle!.trim(),
      'campaign_type': campaignType,
      'image_storage_path': imageStoragePath,
      'image_public_url': imagePublicUrl,
      'image_width': imageWidth,
      'image_height': imageHeight,
      'mobile_image_public_url': mobileImagePublicUrl?.trim().isNotEmpty == true
          ? mobileImagePublicUrl!.trim()
          : null,
      'mobile_image_storage_path':
          mobileImageStoragePath?.trim().isNotEmpty == true
              ? mobileImageStoragePath!.trim()
              : null,
      'mobile_image_width': mobileImagePublicUrl?.trim().isNotEmpty == true
          ? mobileImageWidth
          : null,
      'mobile_image_height': mobileImagePublicUrl?.trim().isNotEmpty == true
          ? mobileImageHeight
          : null,
      'importador_id': importadorId,
      'product_id': ids.isEmpty ? null : ids.first,
      'product_ids': ids,
      'discount_percent': hasProductDiscount ? discountPercent : null,
      'product_discount_percents': _productDiscountJson(ids),
      'product_quantities': _productQuantityJson(ids),
      'combo_currency_mode':
          actionType == actionOpenCombo ? comboCurrencyUsd : comboCurrencyMode,
      'combo_price_usd': actionType == actionOpenCombo ? comboPriceUsd : null,
      'action_type': actionType,
      'starts_at': startsAt.toUtc().toIso8601String(),
      'ends_at': endsAt.toUtc().toIso8601String(),
      'priority': priority,
      'is_active': isActive,
      'sponsor_type': sponsorType,
      'audience': audience,
      'advertiser_name': advertiserName?.trim().isEmpty ?? true
          ? null
          : advertiserName!.trim(),
      'external_url':
          externalUrl?.trim().isEmpty ?? true ? null : externalUrl!.trim(),
      'created_by': createdBy,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
  }

  Map<String, dynamic> toUpdateJson() {
    final ids = resolvedProductIds;
    return {
      'internal_title': internalTitle.trim(),
      if (offerCode != null)
        'offer_code': offerCode!.trim().isEmpty ? null : offerCode!.trim(),
      'display_title':
          displayTitle?.trim().isEmpty ?? true ? null : displayTitle!.trim(),
      'campaign_type': campaignType,
      'image_storage_path': imageStoragePath,
      'image_public_url': imagePublicUrl,
      'image_width': imageWidth,
      'image_height': imageHeight,
      'mobile_image_public_url': mobileImagePublicUrl?.trim().isNotEmpty == true
          ? mobileImagePublicUrl!.trim()
          : null,
      'mobile_image_storage_path':
          mobileImageStoragePath?.trim().isNotEmpty == true
              ? mobileImageStoragePath!.trim()
              : null,
      'mobile_image_width': mobileImagePublicUrl?.trim().isNotEmpty == true
          ? mobileImageWidth
          : null,
      'mobile_image_height': mobileImagePublicUrl?.trim().isNotEmpty == true
          ? mobileImageHeight
          : null,
      'importador_id': importadorId,
      'product_id': ids.isEmpty ? null : ids.first,
      'product_ids': ids,
      'discount_percent': hasProductDiscount ? discountPercent : null,
      'product_discount_percents': _productDiscountJson(ids),
      'product_quantities': _productQuantityJson(ids),
      'combo_currency_mode':
          actionType == actionOpenCombo ? comboCurrencyUsd : comboCurrencyMode,
      'combo_price_usd': actionType == actionOpenCombo ? comboPriceUsd : null,
      'action_type': actionType,
      'starts_at': startsAt.toUtc().toIso8601String(),
      'ends_at': endsAt.toUtc().toIso8601String(),
      'priority': priority,
      'is_active': isActive,
      'sponsor_type': sponsorType,
      'audience': audience,
      'advertiser_name': advertiserName?.trim().isEmpty ?? true
          ? null
          : advertiserName!.trim(),
      'external_url':
          externalUrl?.trim().isEmpty ?? true ? null : externalUrl!.trim(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
  }

  static DateTime _parseRpcDate(dynamic raw) {
    if (raw == null) return DateTime.now();
    return DateTime.tryParse(raw.toString())?.toLocal() ?? DateTime.now();
  }

  /// Respuesta compacta del RPC aliado / vallas importador.
  factory PromoCampaignModel.fromAliadoRpcJson(Map<String, dynamic> json) {
    final single = json['product_id']?.toString();
    final ids = _parseProductIds(json['product_ids'], fallbackId: single);
    return PromoCampaignModel(
      id: json['id']?.toString() ?? '',
      internalTitle: '',
      offerCode: json['offer_code']?.toString(),
      displayTitle: json['display_title']?.toString(),
      campaignType: json['campaign_type']?.toString() ?? typeBanner,
      imageStoragePath: '',
      imagePublicUrl: json['image_public_url']?.toString() ?? '',
      mobileImagePublicUrl: json['mobile_image_public_url']?.toString(),
      mobileImageStoragePath: json['mobile_image_storage_path']?.toString(),
      importadorId: json['importador_id']?.toString(),
      productId: ids.isEmpty ? single : ids.first,
      productIds: ids,
      discountPercent: parseDiscountPercent(json['discount_percent']),
      productDiscountPercents: parseProductDiscountPercents(
        json['product_discount_percents'],
      ),
      productQuantities: parseProductQuantities(json['product_quantities']),
      comboCurrencyMode: parseComboCurrencyMode(json['combo_currency_mode']),
      comboPriceUsd: parseComboPriceUsd(json['combo_price_usd']),
      actionType: json['action_type']?.toString() ?? actionNone,
      startsAt: _parseRpcDate(json['starts_at']),
      endsAt: _parseRpcDate(json['ends_at']),
      priority: (json['priority'] as num?)?.toInt() ?? 0,
      isActive: true,
      sponsorType: json['sponsor_type']?.toString() ?? sponsorImportador,
      audience: json['audience']?.toString() ?? audienceAliado,
      advertiserName: json['advertiser_name']?.toString(),
      externalUrl: json['external_url']?.toString(),
    );
  }

  /// Respuesta del RPC importador (campañas propias en catálogo aliado).
  factory PromoCampaignModel.fromImportadorRpcJson(Map<String, dynamic> json) {
    return PromoCampaignModel(
      id: json['id']?.toString() ?? '',
      internalTitle: json['internal_title']?.toString() ?? '',
      displayTitle: json['display_title']?.toString(),
      campaignType: json['campaign_type']?.toString() ?? typeBanner,
      imageStoragePath: '',
      imagePublicUrl: json['image_public_url']?.toString() ?? '',
      mobileImagePublicUrl: json['mobile_image_public_url']?.toString(),
      mobileImageStoragePath: json['mobile_image_storage_path']?.toString(),
      importadorId: null,
      actionType: actionNone,
      startsAt: DateTime.parse(json['starts_at'].toString()).toLocal(),
      endsAt: DateTime.parse(json['ends_at'].toString()).toLocal(),
      priority: (json['priority'] as num?)?.toInt() ?? 0,
      isActive: true,
      sponsorType: sponsorImportador,
      audience: audienceAliado,
    );
  }
}
