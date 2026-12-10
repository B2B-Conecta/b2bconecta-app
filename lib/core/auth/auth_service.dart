import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_link_utils.dart';
import 'auth_recovery_storage.dart';
import 'package:motolink_pro_app/app/config/auth_redirect_config.dart';
import 'package:motolink_pro_app/core/notifications/push_notification_service.dart';
import 'package:motolink_pro_app/features/referrals/referral_invite_storage.dart';

/// Operaciones de Supabase Auth (login, registro, recuperación, actualización).
class AuthService {
  AuthService._();

  static GoTrueClient get _auth => Supabase.instance.client.auth;

  /// Redirect post-auth (recovery / confirmación).
  ///
  /// En **web** usa el origen actual ([Uri.base.origin]) para que el correo
  /// vuelva a la misma app donde se pidió el enlace (localhost, Vercel o prod).
  /// Ese origen debe estar en Supabase Auth → Redirect URLs
  /// (`config/supabase-auth-redirects.example`).
  ///
  /// En **móvil** usa `.env` → `SUPABASE_AUTH_REDIRECT_URL` (deep link).
  static String? get authRedirectUrl {
    if (kIsWeb) {
      final origin = Uri.base.origin.trim();
      if (origin.isNotEmpty && origin != 'null') return origin;
    }
    final redirect = dotenv.env['SUPABASE_AUTH_REDIRECT_URL']?.trim();
    return redirect != null && redirect.isNotEmpty ? redirect : null;
  }

  /// Orígenes web conocidos (dev / prod / local) — referencia; allow-list en Dashboard.
  static List<String> get knownWebRedirectOrigins => [
        AuthRedirectConfig.stagingWebRedirectUrl,
        AuthRedirectConfig.productionWebRedirectUrl,
        AuthRedirectConfig.localWebRedirectUrl,
        'http://127.0.0.1:3000',
      ];

  static Future<AuthResponse> signInWithPassword({
    required String email,
    required String password,
  }) {
    return _auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  static Future<AuthResponse> signUpWithPassword({
    required String email,
    required String password,
    String? referralCode,
  }) {
    final code = referralCode?.trim().toUpperCase();
    return _auth.signUp(
      email: email.trim(),
      password: password,
      emailRedirectTo: authRedirectUrl,
      data: (code != null && code.isNotEmpty)
          ? <String, dynamic>{'referral_code': code}
          : null,
    );
  }

  /// Google (web y Android). Requiere proveedor Google en Supabase Auth.
  static Future<bool> signInWithGoogle({String? referralCode}) async {
    final code = referralCode?.trim().toUpperCase();
    if (code != null && code.isNotEmpty) {
      await ReferralInviteStorage.savePendingCode(code);
    }
    return _auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: authRedirectUrl,
      authScreenLaunchMode:
          kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
    );
  }

  /// Recovery: [redirectTo] = origen web actual o deep link móvil.
  static Future<void> resetPasswordForEmail(String email) async {
    await AuthRecoveryStorage.markPendingPasswordRecovery();
    await _auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: authRedirectUrl,
    );
  }

  /// Cambia la contraseña del usuario con sesión activa.
  static Future<UserResponse> updatePassword(String newPassword) {
    return _auth.updateUser(UserAttributes(password: newPassword));
  }

  /// Exige la contraseña actual (re-login) antes de guardar la nueva.
  static Future<UserResponse> updatePasswordWithCurrent({
    required String currentPassword,
    required String newPassword,
  }) async {
    final email = _auth.currentUser?.email?.trim();
    if (email == null || email.isEmpty) {
      throw const AuthException('No hay una sesión con correo.');
    }
    await signInWithPassword(email: email, password: currentPassword);
    return updatePassword(newPassword);
  }

  static Future<void> signOut() async {
    await AuthRecoveryStorage.clearPendingPasswordRecovery();
    await PushNotificationService.instance.unregisterCurrentDevice();
    await _auth.signOut();
  }

  /// Reenvía el correo de confirmación de registro (OTP signup).
  static Future<void> resendSignupConfirmation(String email) {
    return _auth.resend(
      type: OtpType.signup,
      email: email.trim(),
      emailRedirectTo: authRedirectUrl,
    );
  }

  /// Error de reautenticación al cambiar la contraseña con sesión activa.
  static String mapPasswordChangeError(AuthException error) {
    final mapped = mapAuthErrorMessage(error.message, code: error.code);
    if (mapped == 'Correo o contraseña incorrectos.') {
      return 'La contraseña actual es incorrecta.';
    }
    return mapped;
  }

  /// Mensajes legibles para [AuthException.message] y respuestas genéricas.
  ///
  /// [kind] evita mostrar copy de «recuperación» en confirmación de registro.
  /// [code] es el [AuthException.code] de GoTrue cuando está disponible.
  static String mapAuthErrorMessage(
    String? raw, {
    AuthCallbackKind kind = AuthCallbackKind.other,
    bool pendingPasswordRecovery = false,
    String? code,
  }) {
    final m = raw?.toLowerCase() ?? '';
    final c = code?.toLowerCase() ?? '';
    if (c == 'invalid_credentials' ||
        (m.contains('invalid') && m.contains('credential'))) {
      return 'Correo o contraseña incorrectos.';
    }
    if (m.contains('email') && m.contains('confirm')) {
      return 'Debes confirmar tu correo antes de iniciar sesión.';
    }
    if (m.contains('already') && m.contains('registered')) {
      return 'Ese correo ya está registrado. Inicia sesión o recupera la contraseña.';
    }
    if (m.contains('user') && m.contains('already')) {
      return 'Ese correo ya está registrado.';
    }
    if (m.contains('too many')) {
      return 'Demasiados intentos. Espera un momento e inténtalo de nuevo.';
    }
    if (m.contains('password') && m.contains('least')) {
      return 'La contraseña no cumple los requisitos mínimos.';
    }
    if (m.contains('signup') && m.contains('disabled')) {
      return 'El registro está deshabilitado en este momento.';
    }
    if (m.contains('code verifier')) {
      final effective =
          pendingPasswordRecovery || kind == AuthCallbackKind.recovery
              ? AuthCallbackKind.recovery
              : kind == AuthCallbackKind.signup
                  ? AuthCallbackKind.signup
                  : AuthCallbackKind.other;
      return switch (effective) {
        AuthCallbackKind.recovery =>
          'Abre el enlace en el mismo navegador (y sitio) donde solicitaste '
              'la recuperación de contraseña.',
        AuthCallbackKind.signup =>
          'Abre el enlace de confirmación en el mismo navegador o app donde '
              'te registraste. Si te registraste en Android, ábrelo desde la app; '
              'si fue en esta web, usa este mismo sitio e inicia sesión tras confirmar.',
        AuthCallbackKind.other =>
          'Abre el enlace en el mismo navegador o app donde lo solicitaste. '
              'Si ya confirmaste el correo, inicia sesión aquí.',
      };
    }
    if (m.contains('provider') && m.contains('not') && m.contains('enable')) {
      return 'El ingreso con Google aún no está habilitado en este entorno.';
    }
    if (m.contains('popup') && m.contains('closed')) {
      return 'Se canceló el ingreso con Google.';
    }
    return raw?.isNotEmpty == true
        ? raw!
        : 'No se pudo completar la operación.';
  }
}
