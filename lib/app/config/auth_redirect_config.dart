/// URLs de redirect post-auth (OAuth, recovery, confirmación).
///
/// En web la app usa el origen del navegador en runtime; estas constantes
/// documentan los orígenes que deben permanecer en Supabase Auth → Redirect URLs
/// (`config/supabase-auth-redirects.example`). Móvil sigue usando
/// `.env` → `SUPABASE_AUTH_REDIRECT_URL` (deep link PKCE).
abstract final class AuthRedirectConfig {
  /// Staging web (Vercel branch `dev`).
  static const stagingWebRedirectUrl =
      'https://b2bconecta-app-git-dev-b2bconecta.vercel.app';

  /// Production web (host canónico de la app).
  static const productionWebRedirectUrl = 'https://app.b2bconecta.com.ve';

  /// Alias www de producción (también allow-listed).
  static const productionWebWwwRedirectUrl = 'https://www.b2bconecta.com.ve';

  /// Local Flutter web (`scripts/run_web_local.sh`).
  static const localWebRedirectUrl = 'http://localhost:3000';

  static const localLoopbackWebRedirectUrl = 'http://127.0.0.1:3000';

  static const mobileScheme = 've.com.b2bconecta.app';
  static const mobileHost = 'auth-callback';
  static const mobileDeepLink = '$mobileScheme://$mobileHost';

  /// Orígenes web autorizados para retorno OAuth / correo (allow-list de app).
  static const authorizedWebOrigins = <String>[
    localWebRedirectUrl,
    localLoopbackWebRedirectUrl,
    stagingWebRedirectUrl,
    productionWebRedirectUrl,
    productionWebWwwRedirectUrl,
  ];

  /// True si [origin] es un origen http(s) de la app (local / staging / prod).
  static bool isAuthorizedWebOrigin(String? origin) {
    final o = origin?.trim() ?? '';
    if (o.isEmpty) return false;
    for (final allowed in authorizedWebOrigins) {
      if (o == allowed) return true;
    }
    return false;
  }

  /// True si la URL usa esquema http(s) (no deep link móvil).
  static bool isHttpOrigin(String? value) {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty) return false;
    final uri = Uri.tryParse(raw);
    if (uri == null) return false;
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    return uri.host.isNotEmpty;
  }

  /// Une origen + path de retorno (p. ej. `/registro`). Ignora paths ajenos.
  static String joinOriginAndPath(String origin, String? path) {
    final base = origin.trim().replaceAll(RegExp(r'/+$'), '');
    final raw = path?.trim() ?? '';
    if (raw.isEmpty || raw == '/') return base;
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      final asUri = Uri.tryParse(raw);
      if (asUri == null || !isAuthorizedWebOrigin(asUri.origin)) {
        return base;
      }
      if (asUri.origin != base) return base;
      final p = asUri.path.trim();
      if (p.isEmpty || p == '/') return base;
      return '$base$p';
    }
    final normalized = raw.startsWith('/') ? raw : '/$raw';
    final pathOnly = normalized.split('?').first.split('#').first;
    if (pathOnly.isEmpty || pathOnly == '/') return base;
    return '$base$pathOnly';
  }

  /// Resuelve `redirectTo` / `emailRedirectTo` sin depender de Flutter bindings.
  ///
  /// Web: origen actual (o env http autorizado). Nunca deep link móvil.
  /// Móvil: `SUPABASE_AUTH_REDIRECT_URL` o [mobileDeepLink].
  static String? resolveRedirectUrl({
    required bool isWeb,
    required String? currentOrigin,
    String? envRedirect,
    String? returnPath,
  }) {
    if (isWeb) {
      final origin = (currentOrigin ?? '').trim();
      if (isHttpOrigin(origin)) {
        return joinOriginAndPath(origin, returnPath);
      }
      final env = envRedirect?.trim() ?? '';
      if (isHttpOrigin(env)) {
        final envUri = Uri.tryParse(env);
        final envOrigin = envUri?.origin;
        if (envOrigin != null && isAuthorizedWebOrigin(envOrigin)) {
          return joinOriginAndPath(envOrigin, returnPath);
        }
      }
      return null;
    }

    final redirect = envRedirect?.trim() ?? '';
    if (redirect.isNotEmpty) return redirect;
    return mobileDeepLink;
  }
}
