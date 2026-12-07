/// Separación estricta entre nombre público (`displaySupplier`) y origen interno
/// (`sourceSupplier`) cuando un mayorista publica bajo la marca B2B Conecta.
class CatalogSellerIdentity {
  CatalogSellerIdentity._();

  /// Nombre comercial público de la plataforma.
  static const platformBrand = 'B2B Conecta';

  /// Clave reservada en `products.custom_fields` (carga masiva → columna).
  static const sourceSupplierCustomFieldKey = '_source_supplier_name';

  /// Cara minorista / catálogo público.
  static String displaySupplier({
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
