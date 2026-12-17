/// Separación entre cara pública al minorista y datos internos (Admin / ops).
///
/// El minorista solo ve [warehouseLabel] (`Almacén [Estado]`). El nombre
/// comercial, RIF y contacto quedan para administración.
class CatalogSellerIdentity {
  CatalogSellerIdentity._();

  /// Nombre comercial público de la plataforma (ops / branding interno).
  static const platformBrand = 'B2B Conecta';

  /// Prefijo de la etiqueta de almacén vista por el minorista.
  static const warehousePrefix = 'Almacén';

  /// Clave reservada en `products.custom_fields` (carga masiva → columna).
  static const sourceSupplierCustomFieldKey = '_source_supplier_name';

  /// Etiqueta pública: `Almacén Lara`, o solo `Almacén` si no hay estado.
  static String warehouseLabel({String? estado, String fallback = warehousePrefix}) {
    final e = estado?.trim();
    if (e != null && e.isNotEmpty) return '$warehousePrefix $e';
    final f = fallback.trim();
    return f.isEmpty ? warehousePrefix : f;
  }

  /// Cara minorista / catálogo público / pedidos del aliado.
  ///
  /// [ownerBusinessName] y [publishAsPlatform] se conservan por compatibilidad
  /// de llamadas; la cara pública ya no revela identidad comercial.
  static String displaySupplier({
    required String? ownerBusinessName,
    String? ownerEstado,
    bool publishAsPlatform = false,
    String fallback = warehousePrefix,
  }) {
    // Identidad comercial / marca plataforma: solo Admin y paneles ops.
    // ignore: unused_local_variable
    final _ = (ownerBusinessName, publishAsPlatform);
    return warehouseLabel(estado: ownerEstado, fallback: fallback);
  }

  /// Cara interna (Admin / gestión operativa): nombre comercial real.
  static String operationalSupplier({
    required String? ownerBusinessName,
    bool publishAsPlatform = false,
    String fallback = 'Mayorista',
  }) {
    if (publishAsPlatform) return platformBrand;
    final n = ownerBusinessName?.trim();
    if (n != null && n.isNotEmpty) return n;
    return fallback;
  }

  /// Cara interna (Admin / gestión operativa).
  static String? sourceSupplier({
    required String? sourceSupplierName,
    bool segmentationEnabled = true,
  }) {
    if (!segmentationEnabled) return null;
    final n = sourceSupplierName?.trim();
    if (n == null || n.isEmpty) return null;
    return n;
  }

  /// Etiqueta corta para chips de ops (inventario / ajustes).
  static String sourceSupplierLabel(String name) => 'Origen · $name';
}
