import 'package:motolink_pro_app/features/catalog/catalog_seller_identity.dart';

/// Sanitiza textos de notificación ya persistidos para la cara del minorista.
///
/// Los constructores SQL nuevos usan [CatalogSellerIdentity.warehouseLabel];
/// esto cubre frases residuales («El importador», «del proveedor», etc.) en
/// historial o push locales sin tocar la UI de administración.
abstract final class RetailerNotificationCopy {
  static String sanitize(String text) {
    if (text.isEmpty) return text;
    var out = text;
    const pairs = <(String, String)>[
      ('Factura del proveedor', 'Factura del almacén'),
      ('Pago confirmado por el importador', 'Pago confirmado por B2B Conecta'),
      ('Pago confirmado por el almacén', 'Pago confirmado por B2B Conecta'),
      ('entrega a elección del importador', 'entrega a elección del almacén'),
      ('factura del importador', 'factura del almacén'),
      ('El importador', 'El almacén'),
      ('el importador', 'el almacén'),
      ('El proveedor', 'El almacén'),
      ('el proveedor', 'el almacén'),
      ('Su proveedor', CatalogSellerIdentity.warehousePrefix),
      ('su proveedor', CatalogSellerIdentity.warehousePrefix),
      ('del proveedor', 'del almacén'),
      ('por el proveedor', 'por el almacén'),
      ('Cancelación por proveedor', 'Cancelación por el almacén'),
      ('cancelado por el proveedor', 'cancelado por el almacén'),
      ('canceló el proveedor', 'canceló el almacén'),
    ];
    for (final (from, to) in pairs) {
      out = out.replaceAll(from, to);
    }
    return out;
  }

  /// Aplica [sanitize] a título y cuerpo cuando el destinatario es minorista.
  static (String title, String body) sanitizePair({
    required String title,
    required String body,
    required bool forRetailer,
  }) {
    if (!forRetailer) return (title, body);
    return (sanitize(title), sanitize(body));
  }
}
