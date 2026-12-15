import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import_validator.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import/catalog_import_mapping.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import/catalog_import_result.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/combined_minimum.dart';
import 'package:motolink_pro_app/features/catalog/catalog_taxonomy.dart';
import 'package:motolink_pro_app/features/inventory/inventory_search.dart';
import 'package:motolink_pro_app/features/inventory/product_delete_result.dart';
import 'package:motolink_pro_app/features/inventory/product_image_bulk_result.dart';
import 'package:motolink_pro_app/features/inventory/product_images.dart';
import 'package:motolink_pro_app/features/catalog/product_stock_rules.dart';
import 'package:motolink_pro_app/features/inventory/product_min_order_qty.dart';
import 'package:motolink_pro_app/features/inventory/importer_sales_snapshot.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

class InventoryService {
  InventoryService._();

  static Future<List<CombinedMinimum>> fetchCombinedMinimums() async {
    final rows = await SupabaseAccess.client
        .from('product_minimum_groups')
        .select('id, name, minimum_units')
        .order('name');
    return rows.map(CombinedMinimum.fromJson).nonNulls.toList();
  }

  static Future<bool> hasCombinedMinimumInCategory(String category) async {
    final ownerId = SupabaseAccess.currentUserId;
    if (ownerId == null) return false;
    try {
      final matches = await SupabaseAccess.client
          .from('products')
          .select('id')
          .eq('owner_id', ownerId)
          .not('minimum_group_id', 'is', null)
          .ilike('category', '${categoryFamily(category)}%')
          .limit(1);
      return matches.isNotEmpty;
    } catch (_) {
      // Suggesting a rule is optional after the product has been saved.
      return false;
    }
  }

  static Future<List<PartModel>> fetchCombinedMinimumInventory() async {
    final ownerId = SupabaseAccess.currentUserId;
    if (ownerId == null) return const [];
    const pageSize = 300;
    final products = <PartModel>[];
    while (true) {
      final rows = await SupabaseAccess.client
          .from('products')
          .select('id, name, sku, category, is_active, combined_minimum')
          .eq('owner_id', ownerId)
          .order('name')
          .order('id')
          .range(products.length, products.length + pageSize - 1);
      products.addAll(rows.map(PartModel.fromJson));
      if (rows.length < pageSize) return products;
    }
  }

  static Future<void> saveCombinedMinimum({
    String? id,
    required String? name,
    required int? units,
    required Set<String> productIds,
  }) async {
    await SupabaseAccess.client.rpc('save_product_minimum_group', params: {
      'p_group_id': id,
      'p_name': name,
      'p_minimum_units': units,
      'p_product_ids': productIds.toList(),
    });
  }

  static Future<int> importadorBulkSetUsdPaymentDiscount({
    required double pct,
    required String scope,
  }) async {
    final res = await SupabaseAccess.client.rpc(
      'importador_bulk_set_usd_payment_discount',
      params: <String, dynamic>{
        'p_pct': pct,
        'p_scope': scope,
      },
    );
    if (res is int) return res;
    if (res is num) return res.toInt();
    return int.tryParse(res?.toString() ?? '') ?? 0;
  }

  /// Importador: upsert masivo de productos vía RPC (lotes de ~500 filas).
  static Future<CatalogImportResult> importadorBulkUpsertProducts({
    required List<CatalogImportNormalizedRow> rows,
    CatalogImportOptions options = const CatalogImportOptions(),
  }) async {
    if (rows.isEmpty) {
      return const CatalogImportResult();
    }

    final payload = rows.map((r) => r.toRpcJson()).toList();
    final res = await SupabaseAccess.client.rpc(
      'importador_bulk_upsert_products',
      params: <String, dynamic>{
        'p_rows': payload,
        'p_options': options.toJson(),
      },
    );

    if (res is Map) {
      return CatalogImportResult.fromRpcJson(Map<String, dynamic>.from(res));
    }
    return const CatalogImportResult();
  }

  /// Ejecuta importación flexible completa: parsea en lotes y persiste cada uno.
  static Future<CatalogImportResult> runFlexibleCatalogImport({
    required List<CatalogImportParseBatch> batches,
    CatalogImportOptions options = const CatalogImportOptions(),
  }) async {
    if (options.dryRun) {
      var validationErrors = <CatalogImportRowError>[];
      var validCount = 0;
      for (final batch in batches) {
        validationErrors = [...validationErrors, ...batch.errors];
        validCount += batch.validRows.length;
      }
      return CatalogImportResult(
        skipped: validCount,
        validationErrors: validationErrors,
        dryRun: true,
      );
    }

    var aggregate = const CatalogImportResult();
    for (final batch in batches) {
      aggregate = aggregate.merge(
        CatalogImportResult(
          validationErrors: batch.errors,
        ),
      );
      if (batch.validRows.isEmpty) continue;

      final rpcResult = await importadorBulkUpsertProducts(
        rows: batch.validRows,
        options: options,
      );
      aggregate = aggregate.merge(rpcResult);
    }
    return aggregate;
  }

  /// Importador: datos de cuenta / instrucciones por método de pago.
  static Future<InventoryMetrics> fetchMyInventoryMetrics() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return InventoryMetrics.zero;

    // No depender del límite de filas de PostgREST para los totales ni categorías.
    final list = <dynamic>[];
    const batchSize = 500;
    var offset = 0;
    while (true) {
      final rows = await SupabaseAccess.client
          .from('products')
          .select(
              'stock, is_active, image_url, image_urls, stock_covers_min_order, category, source_supplier_name')
          .eq('owner_id', uid)
          .order('id')
          .range(offset, offset + batchSize - 1);
      if (rows.isEmpty) break;
      list.addAll(rows);
      offset += rows.length;
    }
    final categories = <String>{};
    final sourceSuppliers = <String>{};
    var total = 0;
    var outOfStock = 0;
    var lowStock = 0;
    var paused = 0;
    var withPhotos = 0;
    var withoutPhotos = 0;
    for (final row in list) {
      final m = Map<String, dynamic>.from(row as Map);
      total++;
      final category = m['category']?.toString().trim();
      if (category != null && category.isNotEmpty) categories.add(category);
      final source = m['source_supplier_name']?.toString().trim();
      if (source != null && source.isNotEmpty) sourceSuppliers.add(source);
      final s = m['stock'];
      final stock = s is int ? s : int.tryParse(s?.toString() ?? '') ?? 0;
      if (stock <= 0) outOfStock++;
      if (m['stock_covers_min_order'] != true) lowStock++;
      final ia = m['is_active'];
      final active = ia is bool ? ia : ia?.toString() == 'true';
      if (!active) paused++;
      if (productRowHasPhotos(
        imageUrls: m['image_urls'],
        imageUrl: m['image_url'],
      )) {
        withPhotos++;
      } else {
        withoutPhotos++;
      }
    }
    return InventoryMetrics(
      totalProducts: total,
      categories: (categories.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()))),
      sourceSuppliers: (sourceSuppliers.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()))),
      outOfStock: outOfStock,
      lowStock: lowStock,
      paused: paused,
      withPhotos: withPhotos,
      withoutPhotos: withoutPhotos,
    );
  }

  /// Pedidos en `pendiente` del importador. `null` si la consulta falla.
  static Future<int?> countMyNewOrders() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return null;
    try {
      final count = await SupabaseAccess.client.rpc(
        'count_order_badge',
        params: {'p_scope': 'importador'},
      );
      return (count as num).toInt();
    } catch (_) {
      return null;
    }
  }

  /// Cortes de comisión emitidos y aún sin pagar. `null` si la consulta falla.
  static Future<int?> countMyPendingCommissionInvoices() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return null;
    try {
      final res = await SupabaseAccess.client
          .from('commission_settlements')
          .select('id')
          .eq('importador_id', uid)
          .eq('status', 'emitido')
          .count(CountOption.exact);
      return (res as PostgrestResponse<dynamic>).count;
    } catch (_) {
      return null;
    }
  }

  /// Suma USD de cortes de comisión emitidos y aún sin pagar.
  static Future<double?> sumMyPendingCommissionUsd() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return null;
    try {
      final res = await SupabaseAccess.client
          .from('commission_settlements')
          .select('total_commission_usd')
          .eq('importador_id', uid)
          .eq('status', 'emitido');
      var sum = 0.0;
      for (final row in res as List<dynamic>) {
        final raw = (row as Map)['total_commission_usd'];
        if (raw is num) sum += raw.toDouble();
      }
      return sum;
    } catch (_) {
      return null;
    }
  }

  static Future<ImporterSalesSnapshot> fetchMySalesSnapshot({
    int days = 30,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return ImporterSalesSnapshot.empty;
    final res = await SupabaseAccess.client.rpc(
      'importador_sales_snapshot',
      params: <String, dynamic>{'p_days': days},
    );
    if (res is Map) {
      return ImporterSalesSnapshot.fromJson(Map<String, dynamic>.from(res));
    }
    return ImporterSalesSnapshot.empty;
  }

  static Future<ImporterSalesProductPage> fetchMySalesProductPage({
    required String kind,
    int days = 30,
    String? search,
    int limit = 25,
    int offset = 0,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return const ImporterSalesProductPage();
    final res = await SupabaseAccess.client.rpc(
      'importador_sales_product_page',
      params: <String, dynamic>{
        'p_days': days,
        'p_kind': kind,
        'p_search': search,
        'p_limit': limit,
        'p_offset': offset,
      },
    );
    if (res is Map) {
      return ImporterSalesProductPage.fromJson(Map<String, dynamic>.from(res));
    }
    return const ImporterSalesProductPage();
  }

  /// Uses the sales summary's date and revenue fields, grouped by time interval.
  static Future<ImporterSalesTrend> fetchMySalesTrend(
      {required int days}) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) {
      return (orderCount: 0, buckets: const <ImporterSalesBucket>[]);
    }
    final end = DateTime.now().toUtc();
    final period = days.clamp(1, 90).toInt();
    final start = end.subtract(Duration(days: period));
    final bucketCount = period == 7 ? 7 : 6;
    final bucketMillis = end.difference(start).inMilliseconds ~/ bucketCount;
    final revenue = List<double>.filled(bucketCount, 0);
    final orders = <String>{};
    const pageSize = 500;
    String? lastId;
    while (true) {
      var query = SupabaseAccess.client
          .from('transaction_requests')
          .select('id, checkout_group_id, status, created_at, precio_total_usd')
          .eq('importador_id', uid)
          .gte('created_at', start.toIso8601String())
          .lte('created_at', end.toIso8601String());
      if (lastId != null) query = query.gt('id', lastId);
      final rows = await query.order('id', ascending: true).limit(pageSize);
      if (rows.isEmpty) break;
      for (final row in rows) {
        if (row['status'] == TransactionRequestStatus.rechazado) continue;
        final createdAt = DateTime.parse(row['created_at'] as String);
        final index =
            (createdAt.difference(start).inMilliseconds ~/ bucketMillis)
                .clamp(0, bucketCount - 1)
                .toInt();
        final rawAmount = row['precio_total_usd'];
        revenue[index] += double.tryParse('$rawAmount') ?? 0;
        orders.add((row['checkout_group_id'] ?? row['id']).toString());
      }
      lastId = rows.last['id'] as String;
    }

    DateTime boundary(int i) =>
        start.add(Duration(milliseconds: i * bucketMillis));
    return (
      orderCount: orders.length,
      buckets: [
        for (var i = 0; i < bucketCount; i++)
          (from: boundary(i), to: boundary(i + 1), revenueRef: revenue[i]),
      ],
    );
  }

  /// Cuántos productos coinciden con los mismos filtros que [fetchMyInventory].
  ///
  /// El conteo es el total real, no el tamaño del lote ya descargado.
  static Future<int> countMyInventory({
    String? searchQuery,
    String? category,
    String? sourceSupplierName,
    bool onlyLowStock = false,
    bool onlyOutOfStock = false,
    bool onlyInStock = false,
    bool onlyInactive = false,
    bool onlyActive = false,
    ProductPhotoListFilter photoFilter = ProductPhotoListFilter.all,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return 0;
    dynamic query =
        SupabaseAccess.client.from('products').select('id').eq('owner_id', uid);
    query = _applyMyInventoryFilters(
      query,
      searchQuery: searchQuery,
      category: category,
      sourceSupplierName: sourceSupplierName,
      onlyLowStock: onlyLowStock,
      onlyOutOfStock: onlyOutOfStock,
      onlyInStock: onlyInStock,
      onlyActive: onlyActive,
      onlyInactive: onlyInactive,
      photoFilter: photoFilter,
    );
    final res = await query.count(CountOption.exact);
    return (res as PostgrestResponse<dynamic>).count;
  }

  /// Inventario del importador autenticado (`owner_id = auth.uid()`).
  static Future<List<PartModel>> fetchMyInventory({
    int limit = 200,
    int offset = 0,
    String? searchQuery,
    String? category,
    String? sourceSupplierName,
    bool onlyLowStock = false,
    bool onlyOutOfStock = false,
    bool onlyInStock = false,
    bool onlyInactive = false,
    bool onlyActive = false,
    ProductPhotoListFilter photoFilter = ProductPhotoListFilter.all,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return [];

    dynamic query = SupabaseAccess.client
        .from('products')
        .select(
          '*, profiles!products_owner_id_fkey('
          'business_name, catalog_publish_as_platform, '
          'source_supplier_segmentation)',
        )
        .eq('owner_id', uid);
    query = _applyMyInventoryFilters(
      query,
      searchQuery: searchQuery,
      category: category,
      sourceSupplierName: sourceSupplierName,
      onlyLowStock: onlyLowStock,
      onlyOutOfStock: onlyOutOfStock,
      onlyInStock: onlyInStock,
      onlyInactive: onlyInactive,
      onlyActive: onlyActive,
      photoFilter: photoFilter,
    );

    final response = await query
        .order('name', ascending: true)
        .range(offset, offset + limit - 1);
    final list = response as List<dynamic>;
    return list
        .map((row) => PartModel.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Filtros compartidos por el listado y por el conteo del paginador.
  static dynamic _applyMyInventoryFilters(
    dynamic query, {
    required String? searchQuery,
    required String? category,
    String? sourceSupplierName,
    required bool onlyLowStock,
    required bool onlyOutOfStock,
    required bool onlyInStock,
    required bool onlyInactive,
    required bool onlyActive,
    required ProductPhotoListFilter photoFilter,
  }) {
    final searchOr = InventorySearch.postgrestOrFilter(searchQuery);
    if (searchOr != null) {
      query = query.or(searchOr);
    }

    final cat = category?.trim();
    if (cat != null && cat.isNotEmpty && cat != 'Todas') {
      query = query.eq('category', cat);
    }

    final source = sourceSupplierName?.trim();
    if (source != null && source.isNotEmpty) {
      query = query.ilike('source_supplier_name', source);
    }

    if (onlyLowStock) {
      query = query.eq('stock_covers_min_order', false);
    }

    if (onlyOutOfStock) query = query.lte('stock', 0);
    if (onlyInStock) query = query.gt('stock', 0);

    if (onlyInactive) {
      query = query.eq('is_active', false);
    }

    if (onlyActive) {
      query = query.eq('is_active', true);
    }

    // Misma fila que ya se lee: `image_urls` jsonb y portada `image_url`.
    switch (photoFilter) {
      case ProductPhotoListFilter.all:
        break;
      case ProductPhotoListFilter.withPhotos:
        query = query.or(
          'image_urls.neq.[],and(image_url.not.is.null,image_url.neq.)',
        );
        break;
      case ProductPhotoListFilter.withoutPhotos:
        query = query
            .filter('image_urls', 'eq', '[]')
            .or('image_url.is.null,image_url.eq.');
        break;
    }
    return query;
  }

  /// Loads an inventory product only when it belongs to the signed-in owner.
  static Future<PartModel?> fetchMyProductById(String productId) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return null;
    final row = await SupabaseAccess.client
        .from('products')
        .select()
        .eq('owner_id', uid)
        .eq('id', productId)
        .maybeSingle();
    return row == null ? null : PartModel.fromJson(row);
  }

  static Future<Map<String, dynamic>?> fetchProductDiscountRulesById(
    String productId,
  ) async {
    final row = await SupabaseAccess.client
        .from('products')
        .select('discount_rules')
        .eq('id', productId)
        .maybeSingle();
    if (row == null) return null;
    final raw = row['discount_rules'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return null;
  }

  static Future<String?> findProductIdByOwnerSku(String sku) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return null;
    final s = sku.trim();
    if (s.isEmpty) return null;

    final row = await SupabaseAccess.client
        .from('products')
        .select('id')
        .eq('owner_id', uid)
        .eq('sku', s)
        .maybeSingle();

    if (row == null) return null;
    return Map<String, dynamic>.from(row)['id']?.toString();
  }

  static Future<void> setProductActive({
    required String productId,
    required bool isActive,
  }) async {
    await SupabaseAccess.client.from('products').update({
      'is_active': isActive,
    }).eq('id', productId);
  }

  /// Activa o pausa visibilidad de varios productos del inventario actual.
  ///
  /// El RPC actualiza en una sola sentencia y avisa el catálogo una vez.
  /// Un `inFilter` con todos los ids alarga la URL y dispara un aviso por fila.
  static Future<void> setProductsActiveBulk({
    required List<String> productIds,
    required bool isActive,
  }) async {
    final ids = productIds.where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return;

    await SupabaseAccess.client.rpc(
      'importador_set_products_active',
      params: <String, dynamic>{
        'p_ids': ids,
        'p_active': isActive,
      },
    );
  }

  /// Elimina un producto del inventario del importador (RLS: owner).
  ///
  /// No borra en cascada historial de postventa: un FK `23503` queda en
  /// [ProductDeleteBatchResult.blocked] en lugar de lanzar el error crudo.
  static Future<ProductDeleteBatchResult> deleteProduct({
    required String productId,
    String? label,
  }) {
    final id = productId.trim();
    if (id.isEmpty) return Future.value(const ProductDeleteBatchResult());
    return deleteProductsBulk(
      productIds: [id],
      labelsById:
          label == null || label.trim().isEmpty ? null : {id: label.trim()},
    );
  }

  /// Elimina productos uno a uno para poder reportar éxitos vs bloqueados por FK.
  ///
  /// Reporta los bloqueos por integridad o historial de checkout por producto.
  static Future<ProductDeleteBatchResult> deleteProductsBulk({
    required List<String> productIds,
    Map<String, String>? labelsById,
  }) async {
    final ids =
        productIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return const ProductDeleteBatchResult();

    final deleted = <String>[];
    final blocked = <ProductDeleteBlockedItem>[];

    for (final id in ids) {
      try {
        final removed = await SupabaseAccess.client
            .from('products')
            .delete()
            .eq('id', id)
            .select('id');
        if (removed.isNotEmpty) deleted.add(id);
      } on PostgrestException catch (error) {
        final reason = ProductDeleteErrors.classify(error);
        if (reason == ProductDeleteBlockReason.other) rethrow;
        final label = labelsById?[id]?.trim();
        blocked.add(
          ProductDeleteBlockedItem(
            id: id,
            label: (label != null && label.isNotEmpty) ? label : id,
            reason: reason,
          ),
        );
      }
    }

    return ProductDeleteBatchResult(deletedIds: deleted, blocked: blocked);
  }

  /// Sube una imagen al bucket [product-images] y devuelve la URL pública.
  /// El primer segmento del path debe ser [auth.uid()] (políticas RLS).
  static Future<String> uploadProductImage({
    required Uint8List bytes,
    required String fileExtension,
    String? productId,
    int? slot,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    var ext = fileExtension.replaceAll('.', '').toLowerCase();
    if (ext == 'jpg') ext = 'jpeg';
    const allowed = {'jpeg', 'png', 'webp'};
    if (!allowed.contains(ext)) {
      throw ArgumentError('Usa JPG, PNG o WEBP.');
    }

    final idPart =
        (productId != null && productId.isNotEmpty) ? productId : 'nuevo';
    final slotPart = slot != null && slot >= 1 && slot <= kMaxProductImages
        ? 's${slot}_'
        : '';
    final path =
        '$uid/$idPart/$slotPart${DateTime.now().microsecondsSinceEpoch}.$ext';

    final contentType = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };

    // Path ya es único (timestamp); upsert:true provoca 42P10 en Storage.
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.productImagesBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: contentType),
        );

    return SupabaseAccess.client.storage
        .from(SupabaseAccess.productImagesBucket)
        .getPublicUrl(path);
  }

  static Future<String> insertProduct({
    required String sku,
    required String name,
    String? description,
    required double priceUsd,
    double? salePriceUsd,
    Map<String, dynamic>? discountRules,
    required int stock,
    int minOrderQty = ProductMinOrderQty.platformFloor,
    String? category,
    String? compatibility,
    String? imageUrl,
    List<String>? imageUrls,
    bool isActive = true,
    bool hasWarranty = false,
    Map<String, dynamic>? customFields,
    String? sourceSupplierName,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    if (!ProductStockRules.isValidPublicationStock(stock)) {
      throw ArgumentError('Stock inválido.');
    }

    final payload = <String, dynamic>{
      'owner_id': uid,
      'sku': sku.trim(),
      'name': name.trim(),
      'price_usd': priceUsd,
      'stock': stock,
      'min_order_qty': ProductMinOrderQty.resolve(minOrderQty),
      'is_active': isActive,
      'has_warranty': hasWarranty,
    };
    final d = description?.trim();
    if (d != null && d.isNotEmpty) payload['description'] = d;
    final c = category?.trim();
    if (c != null && c.isNotEmpty) payload['category'] = c;
    final comp = compatibility?.trim();
    if (comp != null && comp.isNotEmpty) payload['compatibility'] = comp;
    final urls = normalizeProductImageUrls(
      imageUrls ??
          (imageUrl != null && imageUrl.trim().isNotEmpty
              ? [imageUrl.trim()]
              : const []),
    );
    if (urls.isNotEmpty) {
      payload['image_urls'] = urls;
      payload['image_url'] = urls.first;
    }
    if (salePriceUsd != null && salePriceUsd > 0) {
      payload['sale_price_usd'] = salePriceUsd;
    }
    if (discountRules != null && discountRules.isNotEmpty) {
      payload['discount_rules'] = discountRules;
    }
    if (customFields != null && customFields.isNotEmpty) {
      payload['custom_fields'] = customFields;
    }
    final source = sourceSupplierName?.trim();
    payload['source_supplier_name'] =
        (source != null && source.isNotEmpty) ? source : null;

    final inserted = await SupabaseAccess.client
        .from('products')
        .insert(payload)
        .select('id')
        .single();
    return Map<String, dynamic>.from(inserted)['id']?.toString() ?? '';
  }

  static Future<void> updateProduct({
    required String productId,
    required String sku,
    required String name,
    String? description,
    required double priceUsd,
    double? salePriceUsd,
    bool clearSalePrice = false,
    Map<String, dynamic>? discountRules,
    bool clearDiscountRules = false,
    required int stock,
    int minOrderQty = ProductMinOrderQty.platformFloor,
    String? category,
    String? compatibility,
    String? imageUrl,
    List<String>? imageUrls,
    required bool isActive,
    bool hasWarranty = false,
    Map<String, dynamic>? customFields,
    bool clearCustomFields = false,
    String? sourceSupplierName,
    bool clearSourceSupplierName = false,
  }) async {
    if (!ProductStockRules.isValidPublicationStock(stock)) {
      throw ArgumentError('Stock inválido.');
    }
    final upd = <String, dynamic>{
      'sku': sku.trim(),
      'name': name.trim(),
      'price_usd': priceUsd,
      'stock': stock,
      'min_order_qty': ProductMinOrderQty.resolve(minOrderQty),
      'is_active': isActive,
      'has_warranty': hasWarranty,
    };
    final d = description?.trim();
    upd['description'] = d;
    final c = category?.trim();
    upd['category'] = c;
    final comp = compatibility?.trim();
    upd['compatibility'] = comp;
    final urls = imageUrls != null
        ? normalizeProductImageUrls(imageUrls)
        : normalizeProductImageUrls(
            imageUrl != null && imageUrl.trim().isNotEmpty
                ? [imageUrl.trim()]
                : const [],
          );
    upd['image_urls'] = urls;
    upd['image_url'] = urls.isEmpty ? null : urls.first;
    if (clearSalePrice) {
      upd['sale_price_usd'] = null;
    } else if (salePriceUsd != null && salePriceUsd > 0) {
      upd['sale_price_usd'] = salePriceUsd;
    }
    if (clearDiscountRules) {
      upd['discount_rules'] = null;
    } else if (discountRules != null) {
      upd['discount_rules'] = discountRules.isEmpty ? null : discountRules;
    }
    if (clearCustomFields) {
      upd['custom_fields'] = <String, dynamic>{};
    } else if (customFields != null) {
      upd['custom_fields'] = customFields;
    }
    if (clearSourceSupplierName) {
      upd['source_supplier_name'] = null;
    } else if (sourceSupplierName != null) {
      final source = sourceSupplierName.trim();
      upd['source_supplier_name'] = source.isEmpty ? null : source;
    }

    await SupabaseAccess.client
        .from('products')
        .update(upd)
        .eq('id', productId);
  }

  static Future<void> setProductImageUrls({
    required String productId,
    required List<String> imageUrls,
  }) async {
    final urls = normalizeProductImageUrls(imageUrls);
    await SupabaseAccess.client.from('products').update({
      'image_urls': urls,
      'image_url': urls.isEmpty ? null : urls.first,
    }).eq('id', productId);
  }

  /// Stable, owner-scoped pages; stays below the API row cap.
  static Stream<List<Map<String, dynamic>>> readMyInventoryPages(String fields,
      {int? limit}) async* {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null)
      throw StateError('Inicia sesión para consultar tu inventario.');
    const pageSize = 500;
    String? lastId;
    var remaining = limit;
    while (remaining == null || remaining > 0) {
      final size =
          remaining == null || remaining >= pageSize ? pageSize : remaining;
      var query = SupabaseAccess.client
          .from('products')
          .select(fields)
          .eq('owner_id', uid);
      if (lastId != null) query = query.gt('id', lastId);
      // The cursor uses `id > lastId`, so pages must advance in ascending order.
      final rows = await query.order('id', ascending: true).limit(size);
      if (rows.isEmpty) return;
      yield rows;
      lastId = rows.last['id'] as String;
      if (remaining != null) remaining -= rows.length;
    }
  }

  /// Mapa sku (lower) → { id, imageUrls } para carga masiva de fotos.
  static Future<Map<String, ProductSkuImageIndexEntry>>
      fetchMyInventorySkuImageIndex({
    int? limit,
  }) async {
    final map = <String, ProductSkuImageIndexEntry>{};
    await for (final page in readMyInventoryPages(
      'id, sku, image_urls, image_url',
      limit: limit,
    )) {
      for (final m in page) {
        final sku = m['sku']?.toString().trim() ?? '';
        if (sku.isEmpty) continue;
        final id = m['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        final urls = parseProductImageUrlsJson(
          m['image_urls'],
          legacyImageUrl: m['image_url']?.toString(),
        );
        map[sku.toLowerCase()] = ProductSkuImageIndexEntry(
          productId: id,
          sku: sku,
          imageUrls: urls,
        );
      }
    }
    return map;
  }

  /// Fills an empty gallery only if it is still empty when the write runs.
  static Future<bool> fillProductGalleryIfEmpty({
    required String productId,
    required List<String> urls,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    final updated = await SupabaseAccess.client
        .from('products')
        .update({'image_urls': urls})
        .eq('id', productId)
        .eq('owner_id', uid)
        .filter('image_urls', 'eq', '[]')
        .or('image_url.is.null,image_url.eq.')
        .select('id');
    return updated.isNotEmpty;
  }

  static Future<ProductImageBulkResult> importadorBulkSetProductImages({
    required List<Map<String, dynamic>> rows,
  }) async {
    if (rows.isEmpty) return const ProductImageBulkResult();

    final res = await SupabaseAccess.client.rpc(
      'importador_bulk_set_product_images',
      params: {'p_rows': rows},
    );

    if (res is! Map) {
      throw StateError('La base no confirmó la actualización de las fotos.');
    }

    final errorsRaw = res['errors'];
    final errors = <ProductImageBulkError>[];
    if (errorsRaw is List) {
      for (final e in errorsRaw) {
        if (e is Map) {
          errors.add(
            ProductImageBulkError(
              sku: e['sku']?.toString(),
              message: e['message']?.toString() ?? 'Error',
            ),
          );
        }
      }
    }

    return ProductImageBulkResult(
      updated: res['updated'] is int
          ? res['updated'] as int
          : int.tryParse(res['updated']?.toString() ?? '') ?? 0,
      skipped: res['skipped'] is int
          ? res['skipped'] as int
          : int.tryParse(res['skipped']?.toString() ?? '') ?? 0,
      errors: errors,
    );
  }

  static Future<void> updateProductPriceAndStock({
    required String productId,
    required double priceUsd,
    required int stock,
    double? salePriceUsd,
    bool clearSalePrice = false,
    Map<String, dynamic>? discountRules,
    bool clearDiscountRules = false,
    bool? hasWarranty,
  }) async {
    final upd = <String, dynamic>{
      'price_usd': priceUsd,
      'stock': stock,
    };
    if (clearSalePrice) {
      upd['sale_price_usd'] = null;
    } else if (salePriceUsd != null && salePriceUsd > 0) {
      upd['sale_price_usd'] = salePriceUsd;
    }
    if (clearDiscountRules) {
      upd['discount_rules'] = null;
    } else if (discountRules != null) {
      upd['discount_rules'] = discountRules.isEmpty ? null : discountRules;
    }
    if (hasWarranty != null) {
      upd['has_warranty'] = hasWarranty;
    }
    await SupabaseAccess.client
        .from('products')
        .update(upd)
        .eq('id', productId);
  }

  /// MotoConecta: pedido directo (sin `sub_orders`, `payment_schedule`, ni FK anidada legacy).
}

class InventoryMetrics {
  const InventoryMetrics({
    required this.totalProducts,
    required this.outOfStock,
    required this.paused,
    this.lowStock = 0,
    this.withPhotos = 0,
    this.withoutPhotos = 0,
    this.categories = const [],
    this.sourceSuppliers = const [],
  });

  static const InventoryMetrics zero = InventoryMetrics(
    totalProducts: 0,
    outOfStock: 0,
    paused: 0,
  );

  final List<String> categories;

  /// Orígenes internos distintos (`source_supplier_name`) del inventario propio.
  final List<String> sourceSuppliers;
  final int totalProducts;
  final int outOfStock;

  /// Stock por debajo del mínimo de pedido (`stock_covers_min_order` falso).
  final int lowStock;
  final int paused;
  final int withPhotos;
  final int withoutPhotos;
}
