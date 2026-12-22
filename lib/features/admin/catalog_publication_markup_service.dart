import 'package:motolink_pro_app/core/data/supabase_access.dart';

/// Fórmula oficial de precio publicado: `precio_base * (1 + pct / 100)`,
/// redondeado a 4 decimales (coherente con `PartModel.publishedListPriceUsd` y
/// `public.catalog_published_price_usd`).
double computeCatalogPublishedPriceUsd(double basePriceUsd, double markupPct) {
  final pct = markupPct.clamp(0, 500).toDouble();
  if (pct <= 0) return basePriceUsd;
  return ((basePriceUsd * (1 + pct / 100)) * 10000).round() / 10000;
}

/// Valida texto ingresado para el porcentaje de publicación (0–500).
({double? value, String? error}) validateCatalogMarkupPctInput(String raw) {
  final cleaned = raw.trim().replaceAll('%', '').replaceAll(',', '.');
  if (cleaned.isEmpty) {
    return (value: null, error: 'Indique un porcentaje entre 0 y 500.');
  }
  final parsed = double.tryParse(cleaned);
  if (parsed == null || !parsed.isFinite) {
    return (
      value: null,
      error: 'Formato inválido. Use solo números (ej. 10 o 12,5).',
    );
  }
  if (parsed < 0 || parsed > 500) {
    return (value: null, error: 'El porcentaje debe estar entre 0 y 500.');
  }
  return (value: double.parse(parsed.toStringAsFixed(2)), error: null);
}

String formatCatalogMarkupPct(double value) {
  final clamped = value.clamp(0, 500).toDouble();
  if (clamped == clamped.roundToDouble()) return clamped.toStringAsFixed(0);
  return clamped.toStringAsFixed(2);
}

/// Configuración de porcentaje de publicación por proveedor.
class SupplierCatalogMarkupEntry {
  const SupplierCatalogMarkupEntry({
    required this.id,
    required this.businessName,
    required this.catalogPublishAsPlatform,
    required this.effectivePct,
    this.overridePct,
    this.bulkColumnEnabled = false,
    this.updatedAt,
    this.updatedByName,
  });

  final String id;
  final String businessName;
  final bool catalogPublishAsPlatform;
  final double effectivePct;
  final double? overridePct;
  final bool bulkColumnEnabled;
  final DateTime? updatedAt;
  final String? updatedByName;

  bool get usesGlobalDefault => overridePct == null;

  factory SupplierCatalogMarkupEntry.fromJson(Map<String, dynamic> json) {
    double? asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');
    return SupplierCatalogMarkupEntry(
      id: json['id']?.toString() ?? '',
      businessName: json['business_name']?.toString().trim().isNotEmpty == true
          ? json['business_name'].toString().trim()
          : 'Sin nombre',
      catalogPublishAsPlatform: json['catalog_publish_as_platform'] == true,
      effectivePct: (asDouble(json['effective_pct']) ?? 0).clamp(0, 500),
      overridePct: asDouble(json['override_pct'])?.clamp(0, 500).toDouble(),
      bulkColumnEnabled: json['bulk_column_enabled'] == true,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
      updatedByName: json['updated_by_name']?.toString().trim(),
    );
  }
}

/// Registro de auditoría de cambios al porcentaje de publicación.
class CatalogMarkupAuditEntry {
  const CatalogMarkupAuditEntry({
    required this.id,
    required this.scope,
    required this.action,
    this.supplierName,
    this.previousPct,
    this.newPct,
    this.previousBulkColumnEnabled,
    this.newBulkColumnEnabled,
    this.changedByName,
    required this.changedAt,
  });

  final String id;
  final String scope;
  final String action;
  final String? supplierName;
  final double? previousPct;
  final double? newPct;
  final bool? previousBulkColumnEnabled;
  final bool? newBulkColumnEnabled;
  final String? changedByName;
  final DateTime changedAt;

  factory CatalogMarkupAuditEntry.fromJson(Map<String, dynamic> json) {
    double? asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');
    return CatalogMarkupAuditEntry(
      id: json['id']?.toString() ?? '',
      scope: json['scope']?.toString() ?? 'global',
      action: json['action']?.toString() ?? '',
      supplierName: json['supplier_name']?.toString().trim(),
      previousPct: asDouble(json['previous_pct']),
      newPct: asDouble(json['new_pct']),
      previousBulkColumnEnabled: json['previous_bulk_column_enabled'] is bool
          ? json['previous_bulk_column_enabled'] as bool
          : null,
      newBulkColumnEnabled: json['new_bulk_column_enabled'] is bool
          ? json['new_bulk_column_enabled'] as bool
          : null,
      changedByName: json['changed_by_name']?.toString().trim(),
      changedAt: DateTime.tryParse(json['changed_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

/// Snapshot completo de configuración de porcentaje de publicación para Admin.
class CatalogMarkupSettings {
  const CatalogMarkupSettings({
    required this.globalDefaultPct,
    this.globalUpdatedAt,
    this.globalUpdatedByName,
    this.suppliers = const [],
    this.recentAudit = const [],
  });

  final double globalDefaultPct;
  final DateTime? globalUpdatedAt;
  final String? globalUpdatedByName;
  final List<SupplierCatalogMarkupEntry> suppliers;
  final List<CatalogMarkupAuditEntry> recentAudit;

  factory CatalogMarkupSettings.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0;
    final rawSuppliers = json['suppliers'];
    final suppliers = rawSuppliers is List
        ? rawSuppliers
            .whereType<Map>()
            .map((e) => SupplierCatalogMarkupEntry.fromJson(
                Map<String, dynamic>.from(e)))
            .toList()
        : const <SupplierCatalogMarkupEntry>[];
    final rawAudit = json['recent_audit'];
    final audit = rawAudit is List
        ? rawAudit
            .whereType<Map>()
            .map((e) => CatalogMarkupAuditEntry.fromJson(
                Map<String, dynamic>.from(e)))
            .toList()
        : const <CatalogMarkupAuditEntry>[];
    return CatalogMarkupSettings(
      globalDefaultPct: asDouble(json['global_default_pct']).clamp(0, 500),
      globalUpdatedAt: json['global_updated_at'] != null
          ? DateTime.tryParse(json['global_updated_at'].toString())
          : null,
      globalUpdatedByName: json['global_updated_by_name']?.toString().trim(),
      suppliers: suppliers,
      recentAudit: audit,
    );
  }
}

/// Servicio administrativo para consultar y actualizar el porcentaje de publicación.
class CatalogPublicationMarkupService {
  CatalogPublicationMarkupService._();

  static Future<CatalogMarkupSettings> fetchSettings() async {
    final res = await SupabaseAccess.client
        .rpc('admin_get_catalog_markup_settings');
    if (res is Map) {
      return CatalogMarkupSettings.fromJson(Map<String, dynamic>.from(res));
    }
    return const CatalogMarkupSettings(globalDefaultPct: 0);
  }

  static Future<void> setGlobalDefault(double pct) async {
    if (!pct.isFinite || pct < 0 || pct > 500) {
      throw ArgumentError('El porcentaje debe estar entre 0 y 500.');
    }
    await SupabaseAccess.client.rpc(
      'admin_set_global_catalog_markup_pct',
      params: {'p_pct': double.parse(pct.toStringAsFixed(2))},
    );
  }

  static Future<void> setSupplierOverride({
    required String importadorId,
    required double? overridePct,
    bool? bulkColumnEnabled,
  }) async {
    if (overridePct != null &&
        (!overridePct.isFinite || overridePct < 0 || overridePct > 500)) {
      throw ArgumentError('El porcentaje debe estar entre 0 y 500.');
    }
    await SupabaseAccess.client.rpc(
      'admin_set_supplier_catalog_markup_pct',
      params: {
        'p_importador_id': importadorId,
        'p_override_pct': overridePct == null
            ? null
            : double.parse(overridePct.toStringAsFixed(2)),
        'p_bulk_column_enabled': bulkColumnEnabled,
      },
    );
  }

  static Future<void> resetSupplierToGlobal(String importadorId) =>
      setSupplierOverride(importadorId: importadorId, overridePct: null);

  static Future<void> setSupplierBulkColumnEnabled({
    required String importadorId,
    required bool enabled,
  }) async {
    await SupabaseAccess.client.rpc(
      'admin_set_supplier_markup_bulk_column',
      params: {
        'p_importador_id': importadorId,
        'p_enabled': enabled,
      },
    );
  }
}
