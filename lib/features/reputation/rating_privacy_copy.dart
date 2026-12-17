/// Copy de privacidad para valoraciones (Aliado / Importador vs Admin).
abstract final class RatingPrivacyCopy {
  /// Etiqueta neutral del autor en superficies no administrativas.
  static const anonymousAuthorLabel = 'Valoración anónima';

  /// Aviso antes de publicar un comentario libre.
  static const commentIdentityNotice =
      'Tu identidad solo es visible para Administración. '
      'Evita incluir datos de contacto en el comentario.';

  /// Título del bloque de comentario en detalle (sin revelar rol del autor).
  static const anonymousCommentHeading = 'Comentario';

  /// Documentación para moderación: el texto libre histórico puede revelar
  /// identidad (teléfono, WhatsApp, nombre propio, etc.). No se reescribe
  /// automáticamente; Admin puede ocultar el comentario con la moderación
  /// vigente (`comment_hidden_*`).
  static const historicalFreeTextModerationNote =
      'Comentarios históricos pueden identificar al autor por su propio texto; '
      'usar moderación de comentario sin alterar el historial.';
}
