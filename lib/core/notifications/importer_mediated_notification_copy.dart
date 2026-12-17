import 'package:motolink_pro_app/app/config/brand_copy.dart';

/// Sanitiza avisos del Mayorista en pedidos intermediados.
///
/// Cubre historial/push residuales que aún nombren a la tienda minorista o
/// reutilicen copy de cobro minorista→B2B.
abstract final class ImporterMediatedNotificationCopy {
  static final _retailerNamePatterns = <RegExp>[
    RegExp(r'\bde\s+una\s+tienda\s+minorista\b', caseSensitive: false),
    RegExp(r'\bde\s+la\s+tienda\b', caseSensitive: false),
    RegExp(r'\bLa\s+tienda\s+[^.·—,]{2,80}', caseSensitive: false),
    RegExp(
      r'\b(?:solicitó|adjuntó|declaró)\s+[^.·—,]{2,80}?\s+(?:para\s+revisar|un\s+comprobante)',
      caseSensitive: false,
    ),
  ];

  static String sanitize(String text) {
    if (text.isEmpty) return text;
    var out = text;

    const pairs = <(String, String)>[
      ('Nuevo pedido vía B2B Conecta', 'B2B Conecta solicita confirmar el pedido'),
      (
        'Comprobante de pago de B2B Conecta',
        'B2B Conecta compartió un comprobante de pago',
      ),
      ('Comprobante de pago recibido', 'Aviso de cobro (revisión Admin)'),
      ('Pago en efectivo declarado', 'Aviso de cobro en efectivo (revisión Admin)'),
      ('Confirme cuando haya recibido el dinero.',
          'B2B Conecta revisará el cobro de la tienda.'),
      ('adjuntó un comprobante para revisar',
          'envió un comprobante a B2B Conecta'),
      ('gestiona el pedido', 'solicita confirmar el pedido'),
    ];
    for (final (from, to) in pairs) {
      out = out.replaceAll(from, to);
    }

    // «… de {Nombre comercial} —» → «… —» (evita filtrar PII de tienda).
    out = out.replaceAllMapped(
      RegExp(r'\s+de\s+[^—·\n]{2,80}\s+[—·]\s*', caseSensitive: false),
      (_) => ' — ',
    );

    for (final re in _retailerNamePatterns) {
      out = out.replaceAll(re, BrandCopy.name);
    }

    // Compacta espacios dobles tras sustituciones.
    out = out.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    return out;
  }

  static (String title, String body) sanitizePair({
    required String title,
    required String body,
  }) =>
      (sanitize(title), sanitize(body));
}
