import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/jwt_clock_skew.dart';
import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/features/catalog/aliado_catalog_categories.dart';
import 'package:motolink_pro_app/features/catalog/catalog_filters.dart';
import 'package:motolink_pro_app/features/catalog/catalog_seller_identity.dart';
import 'package:motolink_pro_app/features/logistics/envio_politica.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/promo_campaign_model.dart';
import 'package:motolink_pro_app/features/catalog/catalog_ranking.dart';
import 'package:motolink_pro_app/features/catalog/importer_store_profile.dart';
import 'package:motolink_pro_app/features/catalog/product_variants.dart';
import 'package:motolink_pro_app/features/catalog/related_products.dart';
import 'package:motolink_pro_app/features/inventory/importer_sales_snapshot.dart';
import 'package:motolink_pro_app/features/inventory/product_custom_fields.dart';
import 'package:motolink_pro_app/core/utils/haversine.dart';

class CatalogService {
  CatalogService._();

  static Future<List<PartModel>> fetchCombinedMinimumProducts({
    required String ownerId,
    required String groupId,
    required int offset,
    required int limit,
  }) =>
      retryOnJwtIssuedAtFuture(() async {
        final rows = await SupabaseAccess.client
            .from('products')
            .select('$_catalogProductCols, ${_catalogProfileSelect(CatalogFilters.empty)}')
            .eq('owner_id', ownerId)
            .eq('minimum_group_id', groupId)
            .eq('is_active', true)
            .order('name')
            .order('id')
            .range(offset, offset + limit - 1);
        final parts = rows.map(_partFromCatalogRow).toList();
        return applyPromoDiscountsToParts(
            parts, await fetchActivePromoProductDiscounts());
      });

  static Future<List<PartModel>> fetchHomeNewArrivals() async {
    final rows = await retryOnJwtIssuedAtFuture(() => SupabaseAccess.client
        .from('products')
        .select('$_catalogProductCols, ${_catalogProfileSelect(CatalogFilters.empty)}')
        .eq('is_active', true)
        .order('created_at', ascending: false)
        .order('id')
        .limit(40));
    final products = collapseProductVariants(
        rows.map(_partFromCatalogRow).toList());
    return applyPromoDiscountsToParts(
        products, await fetchActivePromoProductDiscounts());
  }

  /// Selecciones de Inicio: datos y descuentos actuales, respetando RLS.
  /// Mantiene el orden del ranking sin descargar el catálogo completo.
  static Future<List<PartModel>> fetchHomeProducts(
      List<String> productIds) async {
    final ids =
        productIds.where((id) => id.isNotEmpty).toSet().take(24).toList();
    if (ids.isEmpty) return const [];
    return retryOnJwtIssuedAtFuture(() async {
      final rows = await SupabaseAccess.client
          .from('products')
          .select('$_catalogProductCols, ${_catalogProfileSelect(CatalogFilters.empty)}')
          .inFilter('id', ids)
          .eq('is_active', true);
      final parts = {
        for (final row in rows)
          row['id'].toString(): _partFromCatalogRow(row),
      };
      final ordered = [
        for (final id in ids)
          if (parts[id] != null) parts[id]!,
      ];
      return applyPromoDiscountsToParts(
          ordered, await fetchActivePromoProductDiscounts());
    });
  }

  /// [maskCommercialIdentity]: cara minorista — `businessName` = Almacén [Estado],
  /// sin ciudad/logo comerciales. Admin/ops dejan `false` (nombre real).
  static Future<List<ImporterOption>> fetchImporterOptions({
    bool maskCommercialIdentity = false,
  }) async {
    return retryOnJwtIssuedAtFuture(() async {
      final response = await SupabaseAccess.client
          .from('profiles')
          .select(
            'id, business_name, estado, ciudad, catalog_featured_until, '
            'logo_storage_path, catalog_publish_as_platform',
          )
          .eq('role', 'importador')
          .isFilter('deactivated_at', null)
          .order('business_name', ascending: true);
      final list = response as List<dynamic>;
      final options = list
          .map((row) {
            final m = Map<String, dynamic>.from(row as Map);
            final id = m['id']?.toString() ?? '';
            final estado = m['estado']?.toString();
            final rawName = m['business_name']?.toString().trim() ?? '';
            final publish = m['catalog_publish_as_platform'] == true ||
                m['catalog_publish_as_platform']?.toString().toLowerCase() ==
                    'true';
            final name = maskCommercialIdentity
                ? CatalogSellerIdentity.warehouseLabel(estado: estado)
                : rawName;
            return ImporterOption(
              id: id,
              businessName: name,
              estado: estado,
              ciudad: maskCommercialIdentity ? null : m['ciudad']?.toString(),
              catalogFeaturedUntil: m['catalog_featured_until'] != null
                  ? DateTime.tryParse(m['catalog_featured_until'].toString())
                  : null,
              logoStoragePath: maskCommercialIdentity || publish
                  ? null
                  : m['logo_storage_path']?.toString(),
              catalogPublishAsPlatform: publish,
            );
          })
          .where((o) => o.id.isNotEmpty && o.businessName.isNotEmpty)
          .toList();
      options.sort(
        (a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );
      return options;
    });
  }

  /// Catálogo publicado de un mayorista para el panel admin.
  ///
  /// Publicado = `products.is_active` (visible; no está en pausa).
  /// No filtra `stock_covers_min_order`: eso es si se puede comprar, no si está publicado.
  /// La RLS de `products` solo deja leer ajenos cuando `is_active` es verdadero.
  static Future<List<PartModel>> fetchAdminPublishedCatalog({
    required String importerId,
    int limit = 40,
    int offset = 0,
  }) {
    final id = importerId.trim();
    if (id.isEmpty) return Future<List<PartModel>>.value(const []);
    final page = limit < 1 ? 1 : limit;
    final start = offset < 0 ? 0 : offset;
    return retryOnJwtIssuedAtFuture(() async {
      final response = await SupabaseAccess.client
          .from('products')
          .select(
            'id, owner_id, name, sku, category, price_usd, sale_price_usd, '
            'published_price_usd, published_sale_price_usd, '
            'image_url, image_urls, is_active, stock',
          )
          .eq('owner_id', id)
          .eq('is_active', true)
          .order('name', ascending: true)
          .range(start, start + page - 1);
      final list = response as List<dynamic>;
      return list
          .map(
            (row) => PartModel.fromJson(Map<String, dynamic>.from(row as Map)),
          )
          .where(
            (part) => catalogPartBelongsToImporterStore(
              importerId: id,
              ownerId: part.ownerId,
              isActive: part.isActive,
            ),
          )
          .toList();
    });
  }

  /// Conteo exacto de productos publicados de un mayorista (panel admin).
  static Future<int> countAdminPublishedCatalog({
    required String importerId,
  }) {
    final id = importerId.trim();
    if (id.isEmpty) return Future<int>.value(0);
    return retryOnJwtIssuedAtFuture(() async {
      final res = await SupabaseAccess.client
          .from('products')
          .select('id')
          .eq('owner_id', id)
          .eq('is_active', true)
          .count(CountOption.exact);
      return (res as PostgrestResponse<dynamic>).count;
    });
  }

  /// Dueños con al menos un producto publicado (`is_active`).
  static Future<Set<String>> fetchPublishedCatalogOwnerIds() {
    return retryOnJwtIssuedAtFuture(() async {
      final ids = <String>{};
      var start = 0;
      const page = 1000;
      while (start < 20000) {
        final response = await SupabaseAccess.client
            .from('products')
            .select('owner_id')
            .eq('is_active', true)
            .range(start, start + page - 1);
        final list = response as List<dynamic>;
        for (final row in list) {
          final id = (row as Map)['owner_id']?.toString().trim() ?? '';
          if (id.isNotEmpty) ids.add(id);
        }
        if (list.length < page) break;
        start += page;
      }
      return ids;
    });
  }

  /// Número total de filas que cumplen [filters] (respeta RLS).
  static Future<int> fetchProductsCount({CatalogFilters? filters}) {
    return retryOnJwtIssuedAtFuture(
        () => _fetchProductsCount(filters: filters));
  }

  static Future<int> _fetchProductsCount({CatalogFilters? filters}) async {
    final f = filters ?? CatalogFilters.empty;
    final classified = f.productIds;
    if (classified.length > _maxInFilterIds) {
      var total = 0;
      for (var i = 0; i < classified.length; i += _maxInFilterIds) {
        final end = (i + _maxInFilterIds).clamp(0, classified.length);
        total += await _fetchProductsCount(
          filters: f.copyWith(productIds: classified.sublist(i, end)),
        );
      }
      return total;
    }
    final searchPlan = await _resolveCatalogSearch(f);
    if (searchPlan.isEmptyResult) return 0;
    final embed = _catalogProfileSelect(f);
    final ids = searchPlan.productIds;
    if (ids != null && ids.length > _maxInFilterIds) {
      var total = 0;
      for (var i = 0; i < ids.length; i += _maxInFilterIds) {
        final end = (i + _maxInFilterIds).clamp(0, ids.length);
        dynamic q = SupabaseAccess.client.from('products').select('id, $embed');
        q = _applyCatalogFilters(
          q,
          f,
          searchLocationImporterIds: searchPlan.locationImporterIds,
          searchProductIds: ids.sublist(i, end),
          legacySearchVariants: searchPlan.legacySearchVariants,
        );
        final res = await q.count(CountOption.exact);
        total += (res as PostgrestResponse<dynamic>).count;
      }
      return total;
    }
    dynamic q = SupabaseAccess.client.from('products').select('id, $embed');
    q = _applyCatalogFilters(
      q,
      f,
      searchLocationImporterIds: searchPlan.locationImporterIds,
      searchProductIds: ids,
      legacySearchVariants: searchPlan.legacySearchVariants,
    );
    final res = await q.count(CountOption.exact);
    return (res as PostgrestResponse<dynamic>).count;
  }

  static bool _catalogNeedsProfileInner(CatalogFilters filters) {
    final sq = filters.searchQuery?.trim();
    final oe = filters.ownerEstado?.trim();
    final oc = filters.ownerCiudad?.trim();
    return (sq != null && sq.isNotEmpty) ||
        (oe != null && oe.isNotEmpty) ||
        (oc != null && oc.isNotEmpty) ||
        filters.hasReputationThreshold ||
        filters.onlyEnvioIncluido;
  }

  /// Favoritos también une `products` con `profiles`. Hay que nombrar la FK del dueño.
  static const _ownerProfileEmbed = 'profiles!products_owner_id_fkey';

  /// En el filtro el `!` no va: PostgREST lo lee como NOT y busca la columna
  /// `products.profiles`. La pista de la FK queda solo en el `select`.
  static const _ownerProfileFilter = 'profiles';

  /// Columnas de `products` incluyendo precios publicados calculados en servidor
  /// (`public.published_price_usd` / `public.published_sale_price_usd`) sin exponer
  /// columnas sensibles de `profiles`.
  static const _catalogProductCols =
      '*, published_price_usd, published_sale_price_usd';

  static String _catalogProfileSelect(CatalogFilters filters) {
    // Sin RIF/tel/dirección/markup: contacto y markup solo por RPC acotada.
    // Lat/lng sí (ordenación por distancia sobre mayoristas activos).
    const rep =
        'rating_avg_received_rolling100, rating_count_received_rolling100, catalog_paid_orders_30d, min_order_amount_ref, min_order_currency, min_order_units, catalog_featured_until, catalog_verified_at, catalog_publish_as_platform, source_supplier_segmentation';
    final embed = _catalogNeedsProfileInner(filters)
        ? '$_ownerProfileEmbed!inner'
        : _ownerProfileEmbed;
    return '$embed(business_name, logo_storage_path, estado, ciudad, latitude, longitude, pago_solo_divisas, envio_tipo, monto_minimo_envio_gratis, envio_gratis_todos, envio_gratis_estados, transportistas_habilitados, $rep)';
  }

  /// Evita filtrar origen interno y nombre comercial al minorista en vitrina.
  static Map<String, dynamic> _sanitizeCatalogProductRow(Map<String, dynamic> row) {
    final m = Map<String, dynamic>.from(row);
    m.remove('source_supplier_name');
    final cf = m['custom_fields'];
    if (cf is Map) {
      final custom = Map<String, dynamic>.from(cf);
      custom.remove('_source_supplier_name');
      m['custom_fields'] = custom;
    }
    final profiles = m['profiles'];
    if (profiles is Map) {
      final p = Map<String, dynamic>.from(profiles);
      final estado = p['estado']?.toString();
      p['business_name'] = CatalogSellerIdentity.warehouseLabel(estado: estado);
      p['logo_storage_path'] = null;
      p.remove('latitude');
      p.remove('longitude');
      p.remove('ciudad');
      m['profiles'] = p;
    }
    return m;
  }

  static PartModel _partFromCatalogRow(dynamic row) {
    return PartModel.fromJson(
      _sanitizeCatalogProductRow(Map<String, dynamic>.from(row as Map)),
    );
  }

  static Future<List<PromoCampaignModel>>
      fetchActivePromoCampaignsForAliado() async {
    final res = await SupabaseAccess.client
        .rpc('get_active_promo_campaigns_for_aliado');
    final list = SupabaseAccess.decodeRpcJsonArray(res);
    return list
        .map((e) => PromoCampaignModel.fromAliadoRpcJson(
              Map<String, dynamic>.from(e as Map),
            ))
        .where((c) => c.id.isNotEmpty && c.hasDisplayCreative)
        .toList();
  }

  /// Mapa product_id → {campaign_id, discount_percent} de vallas vigentes.
  static Future<Map<String, ({String campaignId, double percent})>>
      fetchActivePromoProductDiscounts() async {
    try {
      final res =
          await SupabaseAccess.client.rpc('get_active_promo_product_discounts');
      if (res is! Map) return const {};
      final out = <String, ({String campaignId, double percent})>{};
      res.forEach((key, value) {
        if (value is! Map) return;
        final id = key.toString().trim();
        if (id.isEmpty) return;
        final pct = PromoCampaignModel.parseDiscountPercent(
          value['discount_percent'],
        );
        final camp = value['campaign_id']?.toString().trim() ?? '';
        if (pct == null || camp.isEmpty) return;
        out[id] = (campaignId: camp, percent: pct);
      });
      return out;
    } catch (_) {
      return const {};
    }
  }

  static List<PartModel> applyPromoDiscountsToParts(
    List<PartModel> parts,
    Map<String, ({String campaignId, double percent})> discounts,
  ) {
    if (discounts.isEmpty || parts.isEmpty) return parts;
    return parts.map((p) => _applyPromoDiscount(p, discounts)).toList();
  }

  static PartModel _applyPromoDiscount(
    PartModel part,
    Map<String, ({String campaignId, double percent})> discounts,
  ) {
    final hit = discounts[part.id];
    final priced = hit == null
        ? part
        : part.copyWith(
            activeCampaignDiscountPercent: hit.percent,
            activePromoCampaignId: hit.campaignId,
          );
    if (priced.variants.isEmpty) return priced;
    return priced.copyWith(
      variants: priced.variants
          .map((option) => _applyPromoDiscount(option, discounts))
          .toList(),
    );
  }

  /// Hermanas activas del mismo `parent_sku`. Una fila simple devuelve vacío.
  static Future<List<PartModel>> fetchVariantFamily(PartModel seed) async {
    final parent = seed.parentSku?.trim();
    final owner = seed.ownerId?.trim();
    if (parent == null || parent.isEmpty || owner == null || owner.isEmpty) {
      return seed.variantChoices;
    }

    final embed = _catalogProfileSelect(CatalogFilters.empty);
    final response = await SupabaseAccess.client
        .from('products')
        .select('$_catalogProductCols, $embed')
        .eq('owner_id', owner)
        .eq('parent_sku', parent.toLowerCase())
        .eq('is_active', true);
    final rows = response as List<dynamic>;
    final parts = rows
        .map(_partFromCatalogRow)
        .where((part) =>
            part.id.isNotEmpty &&
            part.combinedMinimum?.id == seed.combinedMinimum?.id)
        .toList();
    if (parts.length < 2) return seed.variantChoices;
    final options = sortVariantOptions(parts);
    final discounts = await fetchActivePromoProductDiscounts();
    return applyPromoDiscountsToParts(options, discounts);
  }

  static Future<List<PromoCampaignModel>>
      fetchActivePromoCampaignsForImportador() async {
    final res = await SupabaseAccess.client
        .rpc('get_active_promo_campaigns_for_importador');
    final list = SupabaseAccess.decodeRpcJsonArray(res);
    return list
        .map((e) => PromoCampaignModel.fromImportadorRpcJson(
              Map<String, dynamic>.from(e as Map),
            ))
        .where((c) => c.id.isNotEmpty)
        .toList();
  }

  static Future<List<ImporterSalesSnapshot>> adminListImporterSalesSnapshots({
    int days = 30,
    int? limit,
    int offset = 0,
  }) async {
    final res = await SupabaseAccess.client.rpc(
      'admin_list_importer_sales_snapshots',
      params: <String, dynamic>{
        'p_days': days,
        if (limit != null) 'p_limit': limit,
        if (offset > 0) 'p_offset': offset,
      },
    );
    final list = SupabaseAccess.decodeRpcJsonArray(res);
    return list
        .whereType<Map>()
        .map((e) => ImporterSalesSnapshot.fromJson(
              Map<String, dynamic>.from(e),
            ))
        .toList();
  }

  /// Admin: sello Destacado 7/15/30 días, o 0 para quitar.
  static Future<DateTime?> adminSetImporterCatalogFeatured({
    required String importadorId,
    required int days,
  }) async {
    final res = await SupabaseAccess.client.rpc(
      'admin_set_importer_catalog_featured',
      params: <String, dynamic>{
        'p_importador_id': importadorId,
        'p_days': days,
      },
    );
    if (res == null) return null;
    return DateTime.tryParse(res.toString());
  }

  /// Admin: sello Verificado (registro oficial) on/off.
  static Future<DateTime?> adminSetImporterCatalogVerified({
    required String importadorId,
    required bool verified,
  }) async {
    final res = await SupabaseAccess.client.rpc(
      'admin_set_importer_catalog_verified',
      params: <String, dynamic>{
        'p_importador_id': importadorId,
        'p_verified': verified,
      },
    );
    if (res == null) return null;
    return DateTime.tryParse(res.toString());
  }

  /// Admin: publicar catálogo como B2B Conecta + segmentación de origen.
  static Future<void> adminSetImporterPlatformCatalogPermissions({
    required String importadorId,
    required bool publishAsPlatform,
    required bool sourceSegmentation,
  }) async {
    await SupabaseAccess.client.rpc(
      'admin_set_importer_platform_catalog_permissions',
      params: <String, dynamic>{
        'p_importador_id': importadorId.trim(),
        'p_publish_as_platform': publishAsPlatform,
        'p_source_segmentation': sourceSegmentation,
      },
    );
  }

  /// Vallas publicitarias de terceros visibles para importadores.
  static Future<List<PromoCampaignModel>>
      fetchActivePromoCampaignsForImportadorAds() async {
    final res = await SupabaseAccess.client
        .rpc('get_active_promo_campaigns_for_importador_ads');
    final list = SupabaseAccess.decodeRpcJsonArray(res);
    return list
        .map((e) => PromoCampaignModel.fromAliadoRpcJson(
              Map<String, dynamic>.from(e as Map),
            ))
        .where((c) => c.id.isNotEmpty && c.hasDisplayCreative)
        .toList();
  }

  /// E1.2: listado admin de campañas.
  static Future<List<PromoCampaignModel>> fetchPromoCampaignsAdmin() async {
    final res = await SupabaseAccess.client
        .from('promo_campaigns')
        .select()
        .order('priority', ascending: false)
        .order('created_at', ascending: false);
    final list = res as List<dynamic>;
    return list
        .map((row) =>
            PromoCampaignModel.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  static Future<PromoCampaignModel> insertPromoCampaign({
    required PromoCampaignModel draft,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    final payload = draft.toInsertJson(createdBy: uid);
    final row = await SupabaseAccess.client
        .from('promo_campaigns')
        .insert(payload)
        .select()
        .single();
    return PromoCampaignModel.fromJson(Map<String, dynamic>.from(row));
  }

  static Future<PromoCampaignModel> updatePromoCampaign({
    required String id,
    required PromoCampaignModel draft,
  }) async {
    final row = await SupabaseAccess.client
        .from('promo_campaigns')
        .update(draft.toUpdateJson())
        .eq('id', id)
        .select()
        .single();
    return PromoCampaignModel.fromJson(Map<String, dynamic>.from(row));
  }

  static Future<void> deletePromoCampaign({
    required String id,
    String? imageStoragePath,
    String? mobileImageStoragePath,
  }) async {
    await SupabaseAccess.client.from('promo_campaigns').delete().eq('id', id);
    for (final candidate in {imageStoragePath, mobileImageStoragePath}) {
      final path = candidate?.trim();
      if (path != null && path.isNotEmpty) {
        try {
          await SupabaseAccess.client.storage
              .from(SupabaseAccess.promoCampaignsBucket)
              .remove([path]);
        } catch (_) {}
      }
    }
  }

  /// Sube creativo al bucket [promo-campaigns] (solo admin vía RLS).
  static Future<({String path, String publicUrl})> uploadPromoCampaignImage({
    required Uint8List bytes,
    required String fileExtension,
    String? campaignId,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    if (bytes.isEmpty) {
      throw ArgumentError('La imagen está vacía. Pruebe otro archivo.');
    }

    var ext = fileExtension.replaceAll('.', '').toLowerCase();
    if (ext == 'jpg') ext = 'jpeg';
    const allowed = {'jpeg', 'png', 'webp'};
    if (!allowed.contains(ext)) {
      throw ArgumentError('Usa JPG, PNG o WEBP.');
    }

    final idPart =
        (campaignId != null && campaignId.isNotEmpty) ? campaignId : 'nueva';
    final path = '$uid/$idPart/${DateTime.now().microsecondsSinceEpoch}.$ext';

    final contentType = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };

    try {
      await SupabaseAccess.client.storage
          .from(SupabaseAccess.promoCampaignsBucket)
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType, upsert: true),
          );
    } on StorageException catch (e) {
      final hint =
          e.statusCode == '404' || e.message.contains('Bucket not found')
              ? ' Aplique las migraciones Supabase (bucket promo-campaigns).'
              : '';
      throw StateError(
        'No se pudo subir la imagen (${e.statusCode ?? '?'}): '
        '${e.message}.$hint',
      );
    }

    final publicUrl = SupabaseAccess.client.storage
        .from(SupabaseAccess.promoCampaignsBucket)
        .getPublicUrl(path);
    return (path: path, publicUrl: publicUrl);
  }

  static Future<List<PartModel>> fetchParts({
    int limit = 6,
    int offset = 0,
    CatalogFilters? filters,
  }) {
    return retryOnJwtIssuedAtFuture(
      () => _fetchParts(limit: limit, offset: offset, filters: filters),
    );
  }

  /// Productos relacionados vía RPC jerárquico
  /// (`get_related_products_fallback`). Si falla, usa el fallback local
  /// por categoría / proveedor.
  static Future<List<PartModel>> fetchRelatedProducts({
    required PartModel current,
    int limit = 6,
  }) {
    final id = current.id.trim();
    if (id.isEmpty) return Future<List<PartModel>>.value(const []);
    final cap = limit < 1 ? 1 : (limit > 24 ? 24 : limit);
    return retryOnJwtIssuedAtFuture(
      () => _fetchRelatedProducts(current: current, limit: cap),
    );
  }

  static Future<List<PartModel>> _fetchRelatedProducts({
    required PartModel current,
    required int limit,
  }) async {
    try {
      final res = await SupabaseAccess.client.rpc(
        'get_related_products_fallback',
        params: {
          'p_product_id': current.id.trim(),
          'p_limit': limit,
        },
      );
      final orderedIds = <String>[];
      if (res is List) {
        for (final row in res) {
          if (row is! Map) continue;
          final id = row['product_id']?.toString().trim() ?? '';
          if (id.isEmpty || id == current.id || orderedIds.contains(id)) {
            continue;
          }
          orderedIds.add(id);
        }
      }
      if (orderedIds.isNotEmpty) {
        final embed = _catalogProfileSelect(CatalogFilters.empty);
        final response = await SupabaseAccess.client
            .from('products')
            .select('$_catalogProductCols, $embed')
            .inFilter('id', orderedIds)
            .eq('is_active', true)
            .eq('stock_covers_min_order', true);
        final list = response as List<dynamic>;
        final parts = collapseProductVariants([
          for (final row in list)
            if (row is Map) _partFromCatalogRow(row),
        ]).where((part) => part.id.isNotEmpty && part.id != current.id);
        final ordered = orderPartsByIds(
          orderedIds: orderedIds,
          parts: parts.toList(growable: false),
          limit: limit,
        );
        if (ordered.isNotEmpty) {
          final discounts = await fetchActivePromoProductDiscounts();
          return applyPromoDiscountsToParts(ordered, discounts);
        }
      }
    } catch (_) {
      // Fallback local abajo.
    }

    return _fetchRelatedProductsLocal(current: current, limit: limit);
  }

  static Future<List<PartModel>> _fetchRelatedProductsLocal({
    required PartModel current,
    required int limit,
  }) async {
    final category = current.category?.trim();
    final owner = current.ownerId?.trim();
    final CatalogFilters filters;
    if (category != null && category.isNotEmpty) {
      filters = CatalogFilters(category: category);
    } else if (owner != null && owner.isNotEmpty) {
      filters = CatalogFilters(ownerId: owner);
    } else {
      return const [];
    }
    final rows = await _fetchParts(limit: 24, filters: filters);
    return pickRelatedProducts(
      current: current,
      candidates: rows,
      limit: limit,
    );
  }

  static Future<List<PartModel>> _fetchParts({
    int limit = 6,
    int offset = 0,
    CatalogFilters? filters,
  }) async {
    final f = filters ?? CatalogFilters.empty;
    final searchPlan = await _resolveCatalogSearch(f);
    if (searchPlan.isEmptyResult) return [];
    final embed = _catalogProfileSelect(f);
    const cap = 800;
    final list = await _fetchCatalogProductRows(
      embed: embed,
      filters: f,
      searchPlan: searchPlan,
      rowCap: cap,
    );
    final promoDiscounts = await fetchActivePromoProductDiscounts();

    if (f.sortByDistanceFromReference) {
      final refLat = f.sortReferenceLat!;
      final refLng = f.sortReferenceLng!;
      const distanceCompare = comparePartsByDistanceThenCatalogBoost;
      final withDist = constrainCatalogPartsToFilters(
        list.map((row) {
          final p = _partFromCatalogRow(row);
          final km = Haversine.distanceKm(
            refLat,
            refLng,
            p.ownerLatitude,
            p.ownerLongitude,
          );
          return p.copyWith(distanceKmFromReference: km);
        }),
        f,
      );
      final grouped = collapseProductVariants(withDist)..sort(distanceCompare);
      if (offset >= grouped.length) return [];
      final end = (offset + limit).clamp(0, grouped.length);
      return applyPromoDiscountsToParts(
        grouped.sublist(offset, end),
        promoDiscounts,
      );
    }

    final filtered = constrainCatalogPartsToFilters(
      list.map(_partFromCatalogRow),
      f,
    );
    final parts = collapseProductVariants(filtered);
    if (searchPlan.productScores.isNotEmpty) {
      // Con búsqueda textual: priorizar relevancia RPC, el modo de orden como desempate.
      parts.sort((a, b) {
        final sa = searchPlan.productScores[a.id] ?? 0;
        final sb = searchPlan.productScores[b.id] ?? 0;
        final byScore = sb.compareTo(sa);
        if (byScore != 0) return byScore;
        return comparePartsForSortMode(a, b, f.sortMode);
      });
    } else {
      parts.sort((a, b) => comparePartsForSortMode(a, b, f.sortMode));
    }
    if (offset >= parts.length) return [];
    final end = (offset + limit).clamp(0, parts.length);
    return applyPromoDiscountsToParts(
      parts.sublist(offset, end),
      promoDiscounts,
    );
  }

  /// Candidatos del carrusel: complementos por categoría y proveedores con
  /// más pedidos pagados. Quien llama descarta los SKUs que ya están en el pedido.
  static Future<List<PartModel>> fetchCartSuggestionCandidates({
    required List<String> excludeProductIds,
    required List<String> categoryFragments,
  }) {
    return retryOnJwtIssuedAtFuture(
      () => _fetchCartSuggestionCandidates(
        excludeProductIds: excludeProductIds,
        categoryFragments: categoryFragments,
      ),
    );
  }

  static Future<List<PartModel>> _fetchCartSuggestionCandidates({
    required List<String> excludeProductIds,
    required List<String> categoryFragments,
  }) async {
    final plainEmbed = _catalogProfileSelect(CatalogFilters.empty);
    final leaderEmbed = _catalogProfileSelect(
      const CatalogFilters(minOwnerRatingCount: 1),
    );
    final fragments = <String>[];
    for (final raw in categoryFragments) {
      final safe = SupabaseAccess.sanitizeIlike(raw)
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9 ]'), '')
          .trim();
      if (safe.length < 5 || fragments.contains(safe)) continue;
      fragments.add(safe);
      if (fragments.length >= 8) break;
    }

    final excluded = excludeProductIds.toSet();
    final rows = <String, Map<String, dynamic>>{};

    void keep(List<dynamic> response) {
      for (final row in response) {
        if (row is! Map) continue;
        final mapped = Map<String, dynamic>.from(row);
        final id = mapped['id']?.toString() ?? '';
        if (id.isEmpty || excluded.contains(id)) continue;
        rows.putIfAbsent(id, () => mapped);
      }
    }

    if (fragments.isNotEmpty) {
      try {
        dynamic complement = SupabaseAccess.client
            .from('products')
            .select('$_catalogProductCols, $plainEmbed')
            .eq('is_active', true)
            .gt('stock', 0);
        complement = complement.or(
          fragments.map((fragment) => 'category.ilike.*$fragment*').join(','),
        );
        keep(await complement.limit(24) as List<dynamic>);
      } catch (_) {}
    }

    try {
      final leaders = await SupabaseAccess.client
          .from('products')
          .select('$_catalogProductCols, $leaderEmbed')
          .eq('is_active', true)
          .gt('stock', 0)
          .filter('profiles.catalog_paid_orders_30d', 'gte', 3)
          .limit(24);
      keep(leaders as List<dynamic>);
    } catch (_) {}

    if (rows.isEmpty) {
      final fallback = await SupabaseAccess.client
          .from('products')
          .select('$_catalogProductCols, $plainEmbed')
          .eq('is_active', true)
          .gt('stock', 0)
          .limit(24);
      keep(fallback as List<dynamic>);
    }

    if (rows.isEmpty) return const [];

    final parts = collapseProductVariants([
      for (final row in rows.values) _partFromCatalogRow(row),
    ]);
    final discounts = await fetchActivePromoProductDiscounts();
    return applyPromoDiscountsToParts(parts, discounts);
  }

  /// Carga filas del catálogo; parte `id.in` en lotes para no saturar la URL.
  static Future<List<dynamic>> _fetchCatalogProductRows({
    required String embed,
    required CatalogFilters filters,
    required _CatalogSearchPlan searchPlan,
    required int rowCap,
  }) async {
    final classified = filters.productIds;
    if (classified.length > _maxInFilterIds) {
      final out = <dynamic>[];
      final seen = <String>{};
      for (var i = 0;
          i < classified.length && out.length < rowCap;
          i += _maxInFilterIds) {
        final end = (i + _maxInFilterIds).clamp(0, classified.length);
        final rows = await _fetchCatalogProductRows(
          embed: embed,
          filters: filters.copyWith(productIds: classified.sublist(i, end)),
          searchPlan: searchPlan,
          rowCap: rowCap - out.length,
        );
        for (final row in rows) {
          if (row is! Map) continue;
          final id = row['id']?.toString() ?? '';
          if (id.isNotEmpty && !seen.add(id)) continue;
          out.add(row);
          if (out.length >= rowCap) break;
        }
      }
      return out;
    }
    final ids = searchPlan.productIds;
    if (ids == null || ids.length <= _maxInFilterIds) {
      dynamic query =
          SupabaseAccess.client.from('products').select('$_catalogProductCols, $embed');
      query = _applyCatalogFilters(
        query,
        filters,
        searchLocationImporterIds: searchPlan.locationImporterIds,
        searchProductIds: ids,
        legacySearchVariants: searchPlan.legacySearchVariants,
      );
      final response = await query.limit(rowCap);
      return response as List<dynamic>;
    }

    final out = <dynamic>[];
    final seen = <String>{};
    for (var i = 0;
        i < ids.length && out.length < rowCap;
        i += _maxInFilterIds) {
      final end = (i + _maxInFilterIds).clamp(0, ids.length);
      dynamic query =
          SupabaseAccess.client.from('products').select('$_catalogProductCols, $embed');
      query = _applyCatalogFilters(
        query,
        filters,
        searchLocationImporterIds: searchPlan.locationImporterIds,
        searchProductIds: ids.sublist(i, end),
        legacySearchVariants: searchPlan.legacySearchVariants,
      );
      final response = await query.limit(rowCap - out.length);
      for (final row in response as List<dynamic>) {
        if (row is! Map) continue;
        final id = row['id']?.toString() ?? '';
        if (id.isNotEmpty && !seen.add(id)) continue;
        out.add(row);
        if (out.length >= rowCap) break;
      }
    }
    return out;
  }

  /// Evita que `%` y `_` del usuario actúen como comodines en `ilike`.

  /// Variantes ligeras ES (plural/singular) para búsqueda cuando la RPC no está
  /// disponible o como refuerzo del fallback `ilike`.
  static List<String> _catalogSearchTextVariants(String raw) {
    final folded = raw
        .trim()
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('ñ', 'n');
    if (folded.isEmpty) return const [];
    final out = <String>{folded};
    if (folded.length > 4 && folded.endsWith('es')) {
      final stem = folded.substring(0, folded.length - 2);
      if (stem.length >= 3) out.add(stem);
    } else if (folded.length > 4 &&
        folded.endsWith('s') &&
        !folded.endsWith('us') &&
        !folded.endsWith('is')) {
      final stem = folded.substring(0, folded.length - 1);
      if (stem.length >= 3) out.add(stem);
    } else if (folded.length >= 4 && !folded.endsWith('s')) {
      out.add('${folded}s');
      if (RegExp(r'[aeiou]$').hasMatch(folded)) {
        out.add('${folded}es');
      }
    }
    return out.toList();
  }

  /// PostgREST no puede parsear `profiles.estado` / `profiles.ciudad` dentro de
  /// un `or` en `products` (PGRST100). Buscamos importadores cuyo estado o
  /// ciudad coincidan y unimos con `owner_id.in.(…)`.
  static const _maxSearchLocationImporterIds = 120;
  static const _maxFuzzySearchProductIds = 800;

  /// Tope por request `id=in.(…)` para no exceder límites de URL de PostgREST.
  static const _maxInFilterIds = 100;

  /// Plan de búsqueda del catálogo: IDs fuzzy (RPC) o fallback legacy `ilike`.
  static Future<_CatalogSearchPlan> _resolveCatalogSearch(
    CatalogFilters filters,
  ) async {
    final search = filters.searchQuery?.trim();
    if (search == null || search.isEmpty) {
      return const _CatalogSearchPlan();
    }
    final safe = SupabaseAccess.sanitizeIlike(search);
    if (safe.isEmpty) {
      return const _CatalogSearchPlan();
    }

    try {
      final res = await SupabaseAccess.client.rpc(
        'search_catalog_product_ids',
        params: {
          'p_query': safe,
          'p_limit': _maxFuzzySearchProductIds,
          'p_similarity_threshold': 0.45,
        },
      );
      final list = res as List<dynamic>? ?? const [];
      final ids = <String>[];
      final scores = <String, double>{};
      final seen = <String>{};
      for (final row in list) {
        if (row is! Map) continue;
        final id = row['product_id']?.toString().trim() ?? '';
        if (id.isEmpty || !seen.add(id)) continue;
        ids.add(id);
        final rawScore = row['score'];
        final score = rawScore is num
            ? rawScore.toDouble()
            : double.tryParse(rawScore?.toString() ?? '') ?? 0;
        scores[id] = score;
      }
      // RPC respondió: lista vacía = sin resultados (no caer a ilike literal).
      return _CatalogSearchPlan(productIds: ids, productScores: scores);
    } catch (_) {
      // Migración no aplicada en el proyecto al que apunta `.env` (p.ej. staging).
      final locIds = await _importerProfileIdsForSearchLocation(filters);
      return _CatalogSearchPlan(
        locationImporterIds: locIds,
        legacySearchVariants: _catalogSearchTextVariants(safe),
      );
    }
  }

  static Future<List<String>> _importerProfileIdsForSearchLocation(
    CatalogFilters filters,
  ) async {
    final search = filters.searchQuery?.trim();
    if (search == null || search.isEmpty) return const [];
    final safe = SupabaseAccess.sanitizeIlike(search);
    if (safe.isEmpty) return const [];
    final variants = _catalogSearchTextVariants(safe);
    if (variants.isEmpty) return const [];
    try {
      final orParts = <String>[];
      for (final v in variants) {
        orParts.add('estado.ilike.*$v*');
        orParts.add('ciudad.ilike.*$v*');
      }
      final res = await SupabaseAccess.client
          .from('profiles')
          .select('id')
          .eq('role', 'importador')
          .or(orParts.join(','));
      final list = res as List<dynamic>;
      final ids = list
          .map((e) => (e as Map)['id']?.toString().trim() ?? '')
          .where((s) => s.isNotEmpty)
          .toSet()
          .toList();
      if (ids.length > _maxSearchLocationImporterIds) {
        return ids.sublist(0, _maxSearchLocationImporterIds);
      }
      return ids;
    } catch (_) {
      return const [];
    }
  }

  static dynamic _applyCatalogFilters(
    dynamic query,
    CatalogFilters filters, {
    List<String> searchLocationImporterIds = const [],
    List<String>? searchProductIds,
    List<String> legacySearchVariants = const [],
  }) {
    var q = query;
    if (searchProductIds != null) {
      if (searchProductIds.isEmpty) {
        // Sin matches fuzzy: forzar resultado vacío sin escanear catálogo.
        q = q.eq('id', '00000000-0000-0000-0000-000000000000');
      } else {
        q = q.inFilter('id', searchProductIds);
      }
    } else {
      final search = filters.searchQuery?.trim();
      if (search != null && search.isNotEmpty) {
        final safe = SupabaseAccess.sanitizeIlike(search);
        final variants = legacySearchVariants.isNotEmpty
            ? legacySearchVariants
            : _catalogSearchTextVariants(safe);
        if (variants.isNotEmpty) {
          final nameParts = variants.map((v) => 'name.ilike.*$v*').toList();
          if (searchLocationImporterIds.isNotEmpty) {
            final inList = searchLocationImporterIds.join(',');
            nameParts.add('owner_id.in.($inList)');
          }
          if (nameParts.length == 1) {
            q = q.ilike('name', '%${variants.first}%');
          } else {
            q = q.or(nameParts.join(','));
          }
        }
      }
    }
    final est = filters.ownerEstado?.trim();
    if (est != null && est.isNotEmpty) {
      final s = SupabaseAccess.sanitizeIlike(est);
      if (s.isNotEmpty) {
        q = q.filter('$_ownerProfileFilter.estado', 'ilike', '%$s%');
      }
    }
    final ciu = filters.ownerCiudad?.trim();
    if (ciu != null && ciu.isNotEmpty) {
      final s = SupabaseAccess.sanitizeIlike(ciu);
      if (s.isNotEmpty) {
        q = q.filter('$_ownerProfileFilter.ciudad', 'ilike', '%$s%');
      }
    }
    final ownerIds = filters.effectiveOwnerIds;
    if (ownerIds.length == 1) {
      q = q.eq('owner_id', ownerIds.first);
    } else if (ownerIds.length > 1) {
      q = q.inFilter('owner_id', ownerIds);
    }
    if (filters.minPrice != null) {
      q = q.gte('price_usd', filters.minPrice!);
    }
    if (filters.maxPrice != null) {
      q = q.lte('price_usd', filters.maxPrice!);
    }
    if (filters.onlyActiveProducts) {
      q = q.eq('is_active', true);
    }
    final brand = filters.brandField;
    if (brand != null) {
      q = q.contains('custom_fields', {
        brand.key: brand.value,
        kAliadoVisibleCustomFieldKeys: [brand.key],
      });
    }
    final anyOf = [
      for (final value in filters.categoryAnyOf)
        if (value.trim().isNotEmpty) value.trim(),
    ];
    final single =
        (anyOf.length == 1 ? anyOf.first : filters.category)?.trim();
    if (filters.productIds.isNotEmpty) {
      q = q.inFilter('id', filters.productIds);
    } else if (filters.includeBlankCategory) {
      final values = [
        ...anyOf,
        if (anyOf.isEmpty && single != null && single.isNotEmpty) single,
      ];
      final listed = values
          .map((value) => '"${value.replaceAll('"', '')}"')
          .join(',');
      final match = listed.isEmpty
          ? 'category.is.null,category.eq.'
          : 'category.in.($listed),category.is.null,category.eq.';
      q = q.or(match);
    } else if (anyOf.length > 1) {
      q = q.inFilter('category', anyOf);
    } else if (single != null && single.isNotEmpty) {
      q = q.eq('category', single);
    }
    final minAvg = filters.minOwnerRatingAvg;
    if (minAvg != null && minAvg > 0) {
      q = q.filter(
        '$_ownerProfileFilter.rating_avg_received_rolling100',
        'gte',
        minAvg,
      );
    }
    final minCnt = filters.minOwnerRatingCount;
    if (minCnt != null && minCnt > 0) {
      q = q.filter(
        '$_ownerProfileFilter.rating_count_received_rolling100',
        'gte',
        minCnt,
      );
    }
    if (filters.onlyWithCommercialDiscount) {
      q = q.gt('sale_price_usd', 0);
    }
    if (filters.onlyUsdPromotion) {
      q = q.gt('sale_price_usd', 0);
    }
    if (filters.onlyEnvioIncluido) {
      q = q.eq('$_ownerProfileFilter.envio_tipo', EnvioPolitica.incluido);
    }
    // Catálogo B2B: el stock bajo o en cero sigue publicado; la compra se bloquea aparte.
    return q;
  }

  /// Perfil público de un mayorista activo. `null` = no existe o no es visible.
  static Future<ImporterStoreProfile?> fetchImporterStoreProfile(
    String importerId,
  ) {
    final id = importerId.trim();
    if (id.isEmpty) return Future<ImporterStoreProfile?>.value(null);
    return retryOnJwtIssuedAtFuture(() async {
      final res = await SupabaseAccess.client.rpc(
        'aliado_importer_store_profile',
        params: <String, dynamic>{'p_importador_id': id},
      );
      final list = SupabaseAccess.decodeRpcJsonArray(res);
      if (list.isEmpty) return null;
      final row = list.first;
      if (row is! Map) return null;
      final profile = ImporterStoreProfile.fromJson(
        Map<String, dynamic>.from(row),
      );
      if (profile.id.isEmpty) return null;
      return profile;
    });
  }

  /// Productos publicados, para contar familias en la web.
  /// Misma visibilidad que el listado: activos, incluido stock bajo o en cero.
  static Future<List<WebCatalogStockItem>> fetchWebCatalogStockIndex() {
    return retryOnJwtIssuedAtFuture(() async {
      const page = 400;
      final out = <WebCatalogStockItem>[];
      for (var from = 0; from < 4000; from += page) {
        final rows = await SupabaseAccess.client
            .from('products')
            .select('id, name, description, sku, category')
            .eq('is_active', true)
            .order('id')
            .range(from, from + page - 1);
        final list = rows as List<dynamic>;
        for (final row in list) {
          if (row is! Map) continue;
          final id = row['id']?.toString().trim() ?? '';
          if (id.isEmpty) continue;
          out.add(WebCatalogStockItem(
            id: id,
            name: row['name']?.toString() ?? '',
            description: row['description']?.toString() ?? '',
            sku: row['sku']?.toString() ?? '',
            category: row['category']?.toString() ?? '',
          ));
        }
        if (list.length < page) break;
      }
      return out;
    });
  }

  /// Categorías distintas del catálogo visible para la tienda minorista.
  static Future<List<String>> fetchAliadoCatalogCategories() {
    return retryOnJwtIssuedAtFuture(() async {
      final res = await SupabaseAccess.client.rpc('aliado_catalog_categories');
      final list = SupabaseAccess.decodeRpcJsonArray(res);
      final out = <String>[];
      for (final row in list) {
        if (row is! Map) continue;
        final c = row['category']?.toString().trim();
        if (c != null && c.isNotEmpty && !out.contains(c)) out.add(c);
      }
      return out;
    });
  }

  /// Categorías de `products.category` de ese mayorista (catálogo activo).
  static Future<List<String>> fetchImporterStoreCategories(String importerId) {
    final id = importerId.trim();
    if (id.isEmpty) return Future<List<String>>.value(const []);
    return retryOnJwtIssuedAtFuture(() async {
      final res = await SupabaseAccess.client.rpc(
        'aliado_importer_store_categories',
        params: <String, dynamic>{'p_importador_id': id},
      );
      final list = SupabaseAccess.decodeRpcJsonArray(res);
      final out = <String>[];
      for (final row in list) {
        if (row is! Map) continue;
        final c = row['category']?.toString().trim();
        if (c != null && c.isNotEmpty) out.add(c);
      }
      return out;
    });
  }

  /// Ficha pública de un producto activo. No requiere sesión.
  static Future<PartModel?> fetchPublicSharedProduct(String productId) async {
    final id = productId.trim();
    if (id.isEmpty) return null;
    final res = await SupabaseAccess.client.rpc(
      'public_shared_product',
      params: <String, dynamic>{'p_id': id},
    );
    if (res is! Map) return null;
    final part = _partFromCatalogRow(res);
    if (!part.isActive || part.id.isEmpty) return null;
    return part;
  }

  /// Vitrina pública: nombre del proveedor y hasta 40 productos activos.
  static Future<
      ({
        String name,
        String? estado,
        String? ciudad,
        String? logoStoragePath,
        List<PartModel> products,
      })?> fetchPublicSharedStore(String importerId) async {
    final id = importerId.trim();
    if (id.isEmpty) return null;
    final res = await SupabaseAccess.client.rpc(
      'public_shared_store',
      params: <String, dynamic>{'p_importador_id': id},
    );
    if (res is! Map) return null;
    final map = Map<String, dynamic>.from(res);
    final raw = map['products'];
    final products = <PartModel>[];
    if (raw is List) {
      for (final row in raw) {
        if (row is! Map) continue;
        final part = _partFromCatalogRow(row);
        if (part.isActive && part.id.isNotEmpty) products.add(part);
      }
    }
    final estado = map['estado']?.toString();
    final name = CatalogSellerIdentity.warehouseLabel(estado: estado);
    return (
      name: name,
      estado: estado,
      ciudad: null,
      logoStoragePath: null,
      products: products,
    );
  }

  /// Ficha por id, con la sesión actual. `null` si no existe, está en pausa
  /// o la política del catálogo no deja verlo.
  static Future<PartModel?> fetchCatalogProductById(String productId) {
    final id = productId.trim();
    if (id.isEmpty) return Future<PartModel?>.value(null);
    return retryOnJwtIssuedAtFuture(() async {
      final embed = _catalogProfileSelect(CatalogFilters.empty);
      final row = await SupabaseAccess.client
          .from('products')
          .select('$_catalogProductCols, $embed')
          .eq('id', id)
          .maybeSingle();
      if (row == null) return null;
      final part = _partFromCatalogRow(row);
      if (part.isActive) return part;
      final uid = SupabaseAccess.client.auth.currentUser?.id;
      if (uid != null && part.ownerId == uid) return part;
      return null;
    });
  }

  /// Producto de vitrina de un mayorista. `null` si el ID no es suyo o no es visible.
  static Future<PartModel?> fetchVisibleImporterStoreProduct({
    required String importerId,
    required String productId,
  }) {
    final owner = importerId.trim();
    final pid = productId.trim();
    if (owner.isEmpty || pid.isEmpty) {
      return Future<PartModel?>.value(null);
    }
    return retryOnJwtIssuedAtFuture(() async {
      final partsFuture = fetchVisibleImporterStoreProducts(
        importerId: owner,
        productIds: [pid],
      );
      final discountsFuture = fetchActivePromoProductDiscounts();
      late final List<PartModel> parts;
      try {
        parts = await partsFuture;
      } catch (_) {
        await discountsFuture;
        rethrow;
      }
      final discounts = await discountsFuture;
      if (parts.isEmpty) return null;
      final enriched = applyPromoDiscountsToParts(parts, discounts);
      return enriched.isEmpty ? parts.first : enriched.first;
    });
  }

  /// Varios productos de una valla, en una sola lectura.
  ///
  /// El perfil del mayorista y las filas salen en paralelo. No pide el mapa
  /// global de descuentos: quien llama ya tiene el % de la campaña.
  static Future<List<PartModel>> fetchVisibleImporterStoreProducts({
    required String importerId,
    required List<String> productIds,
    bool includeBelowIndividualMinimum = false,
  }) {
    final owner = importerId.trim();
    final ids = <String>[];
    for (final raw in productIds) {
      final id = raw.trim();
      if (id.isNotEmpty && !ids.contains(id)) ids.add(id);
    }
    if (owner.isEmpty || ids.isEmpty) {
      return Future<List<PartModel>>.value(const []);
    }
    return retryOnJwtIssuedAtFuture(() async {
      final embed = _catalogProfileSelect(CatalogFilters.empty);
      final profileFuture = fetchImporterStoreProfile(owner);
      final query = SupabaseAccess.client
          .from('products')
          .select('$_catalogProductCols, $embed')
          .inFilter('id', ids)
          .eq('owner_id', owner)
          .eq('is_active', true);
      // includeBelowIndividualMinimum se conserva por compatibilidad de llamada.
      // La vitrina muestra publicados aunque el stock no alcance el mínimo.
      final rowsFuture = query.then((rows) => rows);
      final profile = await profileFuture;
      final rows = await rowsFuture;
      if (profile == null) return const <PartModel>[];
      final byId = <String, PartModel>{};
      for (final row in rows) {
        final part = _partFromCatalogRow(row);
        if (!catalogPartBelongsToImporterStore(
          importerId: owner,
          ownerId: part.ownerId,
          isActive: part.isActive,
        )) {
          continue;
        }
        byId[part.id] = part;
      }
      return [
        for (final id in ids)
          if (byId.containsKey(id)) byId[id]!,
      ];
    });
  }
}

class _CatalogSearchPlan {
  const _CatalogSearchPlan({
    this.productIds,
    this.locationImporterIds = const [],
    this.legacySearchVariants = const [],
    this.productScores = const {},
  });

  final List<String>? productIds;
  final List<String> locationImporterIds;
  final List<String> legacySearchVariants;
  final Map<String, double> productScores;

  bool get isEmptyResult => productIds != null && productIds!.isEmpty;
}
