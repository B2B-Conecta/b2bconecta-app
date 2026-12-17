/// Canal de visibilidad de un mensaje de pedido (`transaction_request_messages.audience`).
///
/// Nuevos mensajes: solo canales privados Admin↔minorista / Admin↔mayorista.
/// [shared] queda como legado histórico (lectura); no se ofrece en el compositor.
abstract final class OrderMessageAudience {
  /// Legado: visible a minorista y mayorista. No usar en mensajes nuevos.
  static const shared = 'shared';
  static const adminAliado = 'admin_aliado';
  static const adminImportador = 'admin_importador';

  static const all = <String>[shared, adminAliado, adminImportador];

  /// Canales seleccionables al redactar (intermediación).
  static const selectableForCompose = <String>[
    adminAliado,
    adminImportador,
  ];

  static bool isValid(String? value) =>
      all.contains((value ?? '').trim());

  static bool isSelectableForCompose(String? value) =>
      selectableForCompose.contains((value ?? '').trim());

  /// Canal privado por defecto según el rol que escribe (intermediación Admin).
  static String defaultForAuthorRole(String authorRole) {
    switch (authorRole.trim()) {
      case 'aliado':
        return adminAliado;
      case 'importador':
        return adminImportador;
      case 'administrador':
        return adminAliado;
      default:
        return adminAliado;
    }
  }

  /// Normaliza audiencia de escritura: `shared` → canal privado del rol.
  static String normalizeForCompose(String? audience, String authorRole) {
    final raw = (audience ?? '').trim();
    if (isSelectableForCompose(raw)) return raw;
    return defaultForAuthorRole(authorRole);
  }

  static String label(String audience) {
    switch (audience.trim()) {
      case adminAliado:
        return 'Privado · Minorista';
      case adminImportador:
        return 'Privado · Mayorista';
      case shared:
        return 'Compartido (legado)';
      default:
        return audience;
    }
  }
}
