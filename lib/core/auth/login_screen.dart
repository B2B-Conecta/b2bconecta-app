import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/widgets/app_notice_message.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/app/app_scaffold_messenger.dart';
import 'package:motolink_pro_app/app/config/terms_config.dart';
import 'package:motolink_pro_app/features/referrals/referral_invite_storage.dart';
import 'package:motolink_pro_app/app/config/public_auth_route.dart';
import 'package:motolink_pro_app/app/config/public_legal_route.dart';
import 'package:motolink_pro_app/core/auth/browser_location.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/document_pick_utils.dart';
import 'package:motolink_pro_app/features/referrals/referral_invite_config.dart';
import 'package:motolink_pro_app/features/ads/ad_attribution_storage.dart';
import 'package:motolink_pro_app/features/ads/meta_pixel.dart';
import 'package:motolink_pro_app/features/kyc/aliado_doc_type.dart';
import 'package:motolink_pro_app/features/onboarding/entrepreneur_register_section.dart';
import 'package:motolink_pro_app/features/onboarding/pending_signup_role_storage.dart';
import 'auth_service.dart';
import 'gmail_account.dart';
import 'package:motolink_pro_app/features/onboarding/entrepreneur_signup_draft.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/features/onboarding/open_public_legal.dart';
import 'auth_link_utils.dart';
import 'login_forgot_password_dialog.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/motolink_pro_logo.dart';
import 'package:motolink_pro_app/features/referrals/referral_qr_scan_sheet.dart';
import 'package:motolink_pro_app/core/widgets/theme_mode_bubble.dart';

enum _AuthMode { login, register }

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this.initialErrorMessage,
    this.offerResendSignupConfirmation = false,
    this.authCallbackKind = AuthCallbackKind.other,
    this.startInRegister = false,
  });

  /// Mensaje de error tras abrir un enlace Auth inválido o expirado.
  final String? initialErrorMessage;

  /// Mostrar CTA para reenviar correo de confirmación (signup).
  final bool offerResendSignupConfirmation;

  /// Contexto del callback Auth (signup vs recovery) para el banner.
  final AuthCallbackKind authCallbackKind;

  /// `/registro` y anuncios: abrir el formulario de cuenta, no el login.
  final bool startInRegister;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _referralController = TextEditingController();
  final _phoneController = TextEditingController();
  final _rifController = TextEditingController();
  final _cedulaController = TextEditingController();
  final _locationController = TextEditingController();
  late _AuthMode _mode;
  PublicSignupRole _signupRole = PublicSignupRole.aliado;
  bool _entrepreneurEnabled = false;
  final List<PickedDocumentBytes> _localPhotos = [];
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _resendingConfirm = false;
  bool _dismissLinkBanner = false;

  bool get _isEntrepreneurSignup =>
      _mode == _AuthMode.register &&
      _signupRole == PublicSignupRole.aliado &&
      _entrepreneurEnabled;

  bool get _showLinkBanner {
    if (_dismissLinkBanner) return false;
    final msg = widget.initialErrorMessage?.trim() ?? '';
    return msg.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    _mode = widget.startInRegister ? _AuthMode.register : _AuthMode.login;
    // El error del enlace se muestra en banner (no SnackBar de «recuperación»).
    if (widget.startInRegister) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncBrowserPath(_AuthMode.register);
        trackRegistrationStarted();
      });
    }
    _bootstrapReferralFromUrl();
    AdAttributionStorage.captureFromUri(Uri.base);
  }

  void _syncBrowserPath(_AuthMode mode) {
    final target = mode == _AuthMode.register ? PublicAuthRoute.path : '/';
    final current = Uri.base.path;
    final normalized = current.length > 1 && current.endsWith('/')
        ? current.substring(0, current.length - 1)
        : current;
    if (normalized == target) return;
    final params = Map<String, String>.from(Uri.base.queryParameters)
      ..remove('registro');
    final query = params.isEmpty ? '' : Uri(queryParameters: params).query;
    replaceBrowserPath(target, query: query);
  }

  /// Flutter web pisa `history` con el nombre de la ruta del Navigator.
  /// Cambiar solo el formulario deja la barra en `/`.
  void _goToMode(_AuthMode mode) {
    final routeName = ModalRoute.of(context)?.settings.name;
    final onRegister = PublicAuthRoute.shouldOpenRegister(routeName: routeName);
    if (mode == _AuthMode.register && !onRegister) {
      Navigator.of(context).pushReplacementNamed(PublicAuthRoute.path);
      return;
    }
    if (mode == _AuthMode.login && onRegister) {
      Navigator.of(context).pushReplacementNamed('/');
      return;
    }
    _syncBrowserPath(mode);
    setState(() => _mode = mode);
    if (mode == _AuthMode.register) {
      trackRegistrationStarted();
    }
  }

  Future<void> _bootstrapReferralFromUrl() async {
    final fromUrl = ReferralInviteConfig.codeFromUri(Uri.base);
    final pending = await ReferralInviteStorage.peekPendingCode();
    final code = fromUrl ?? pending;
    if (code == null || code.isEmpty) return;
    await ReferralInviteStorage.savePendingCode(code);
    if (!mounted) return;
    setState(() => _referralController.text = code);
    if (fromUrl != null) _goToMode(_AuthMode.register);
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _referralController.dispose();
    _phoneController.dispose();
    _rifController.dispose();
    _cedulaController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  void _showSnackBar(String message, {bool isError = false}) {
    final messenger =
        scaffoldMessengerKey.currentState ?? ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: isError
            ? AppNoticeMessage.error(message)
            : AppNoticeMessage.success(message),
      ),
    );
  }

  Future<void> _resendSignupConfirmation() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !_validateEmail(email)) {
      _showSnackBar(
        'Ingresa el correo con el que te registraste para reenviar la confirmación.',
        isError: true,
      );
      return;
    }
    setState(() => _resendingConfirm = true);
    try {
      await AuthService.resendSignupConfirmation(email);
      if (!mounted) return;
      _showSnackBar(
        'Te enviamos un nuevo correo de confirmación. Ábrelo en este mismo navegador o en la app donde te registraste.',
      );
      setState(() => _dismissLinkBanner = true);
    } on AuthException catch (e) {
      if (!mounted) return;
      _showSnackBar(
        AuthService.mapAuthErrorMessage(
          e.message,
          kind: AuthCallbackKind.signup,
        ),
        isError: true,
      );
    } catch (_) {
      if (!mounted) return;
      _showSnackBar('No se pudo reenviar el correo. Intenta de nuevo.',
          isError: true);
    } finally {
      if (mounted) setState(() => _resendingConfirm = false);
    }
  }

  Widget _buildAuthLinkBanner() {
    final theme = B2BThemeExtension.of(context);
    final msg = widget.initialErrorMessage?.trim() ?? '';
    final signup = widget.offerResendSignupConfirmation ||
        widget.authCallbackKind == AuthCallbackKind.signup;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      decoration: BoxDecoration(
        color: theme.warningBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 20, color: theme.warningFg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  msg,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: theme.warningFg,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Cerrar',
                onPressed: () => setState(() => _dismissLinkBanner = true),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close, size: 18, color: theme.warningFg),
              ),
            ],
          ),
          if (signup) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed:
                      _resendingConfirm ? null : _resendSignupConfirmation,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.brand,
                    foregroundColor: theme.surfaceCard,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(
                    _resendingConfirm ? 'Enviando…' : 'Reenviar confirmación',
                  ),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _mode = _AuthMode.login;
                      _dismissLinkBanner = true;
                    });
                    _syncBrowserPath(_AuthMode.login);
                  },
                  child: Text(
                    'Ir a iniciar sesión',
                    style: TextStyle(
                      color: theme.brand,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  bool _validateEmail(String email) {
    final emailRegex = RegExp(r'^[\w.+-]+@[\w.-]+\.[a-zA-Z]{2,}$');
    return emailRegex.hasMatch(email);
  }

  Future<void> _login() async {
    await GmailSignupIntent.clear();
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      _showSnackBar('Por favor, completa todos los campos', isError: true);
      return;
    }
    if (!_validateEmail(email)) {
      _showSnackBar('Ingresa un correo electrónico válido', isError: true);
      return;
    }
    if (password.length < 6) {
      _showSnackBar('La contraseña debe tener al menos 6 caracteres',
          isError: true);
      return;
    }

    setState(() => _isLoading = true);
    try {
      await AuthService.signInWithPassword(email: email, password: password);
    } on AuthException catch (e) {
      debugPrint('[signIn] ${e.message} code=${e.code}');
      _showSnackBar(_passwordLoginErrorMessage(e), isError: true);
    } catch (e, stackTrace) {
      debugPrint('[signIn] $e\n$stackTrace');
      _showSnackBar('Ocurrió un error inesperado.', isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Mensaje tras fallo de email/contraseña.
  ///
  /// Supabase no distingue «contraseña incorrecta» de «cuenta solo Google»
  /// (`invalid_credentials`); en web de escritorio se añade la pista de OAuth
  /// sin consultar el proveedor del correo.
  String _passwordLoginErrorMessage(AuthException e) {
    final mapped = AuthService.mapAuthErrorMessage(e.message, code: e.code);
    final desktopWeb = kIsWeb &&
        MediaQuery.sizeOf(context).width >= AppBreakpoints.authDesktop;
    final looksInvalidCredentials = (e.code?.toLowerCase() ==
            'invalid_credentials') ||
        mapped == 'Correo o contraseña incorrectos.';
    if (desktopWeb && looksInvalidCredentials) {
      return 'Correo o contraseña incorrectos. Si te registraste con Google, '
          'usa Continuar con Google.';
    }
    return mapped;
  }

  Future<void> _register() async {
    if (_gmailOnlyDesktop) {
      _showSnackBar(
        'En escritorio la cuenta se crea con Continuar con Gmail.',
        isError: true,
      );
      return;
    }
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmPasswordController.text;
    final isEntrepreneur = _isEntrepreneurSignup;

    if (email.isEmpty || password.isEmpty || confirm.isEmpty) {
      _showSnackBar('Completa todos los campos', isError: true);
      return;
    }
    if (!_validateEmail(email)) {
      _showSnackBar('Ingresa un correo electrónico válido', isError: true);
      return;
    }
    if (password.length < 6) {
      _showSnackBar('La contraseña debe tener al menos 6 caracteres',
          isError: true);
      return;
    }
    if (password != confirm) {
      _showSnackBar('Las contraseñas no coinciden', isError: true);
      return;
    }

    if (isEntrepreneur) {
      final phone = _phoneController.text.trim();
      final rif = _rifController.text.trim();
      final cedula = _cedulaController.text.trim();
      final location = _locationController.text.trim();
      if (phone.isEmpty || rif.isEmpty || cedula.isEmpty || location.isEmpty) {
        _showSnackBar(
          'Completa teléfono, RIF, cédula y ubicación.',
          isError: true,
        );
        return;
      }
    }

    setState(() => _isLoading = true);
    try {
      final referral =
          ReferralInviteConfig.normalizeCode(_referralController.text);
      if (referral.isNotEmpty) {
        await ReferralInviteStorage.savePendingCode(referral);
      }
      final pendingRole = _signupRole == PublicSignupRole.importador
          ? 'importador'
          : 'aliado';
      if (!isEntrepreneur) {
        await PendingSignupRoleStorage.save(pendingRole);
      } else {
        await PendingSignupRoleStorage.clear();
      }

      final res = await AuthService.signUpWithPassword(
        email: email,
        password: password,
        referralCode: referral.isEmpty ? null : referral,
      );
      if (!mounted) return;

      if (isEntrepreneur) {
        if (res.session == null) {
          _showSnackBar(
            'Revisa tu correo para confirmar la cuenta. Luego inicia sesión '
            'para completar tu alta de emprendedor.',
            isError: false,
          );
          return;
        }
        await SupabaseService.completeEntrepreneurRegistration(
          phone: _phoneController.text.trim(),
          rif: _rifController.text.trim(),
          cedula: _cedulaController.text.trim(),
          direccion: _locationController.text.trim(),
          termsVersion: TermsConfig.currentVersion,
        );
        await _uploadEntrepreneurPhotosIfAny();
        if (!mounted) return;
        _showSnackBar('Cuenta emprendedor creada. Bienvenido.');
        return;
      }

      if (res.session != null) {
        _showSnackBar('Cuenta creada. Bienvenido.');
      } else {
        _showSnackBar(
          'Revisa tu correo para confirmar la cuenta antes de iniciar sesión.',
          isError: false,
        );
      }
    } on AuthException catch (e) {
      debugPrint('[signUp] ${e.message}');
      _showSnackBar(AuthService.mapAuthErrorMessage(e.message), isError: true);
    } catch (e, stackTrace) {
      debugPrint('[signUp] $e\n$stackTrace');
      _showSnackBar('No se pudo completar el registro.', isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _uploadEntrepreneurPhotosIfAny() async {
    final slots = AliadoDocType.photoSlotsFor(AliadoDocType.storePhotoBase);
    for (var i = 0; i < _localPhotos.length && i < slots.length; i++) {
      final photo = _localPhotos[i];
      try {
        await SupabaseService.uploadMyProfileDocument(
          docType: slots[i],
          bytes: photo.bytes,
          fileName: photo.fileName,
        );
      } catch (e, st) {
        debugPrint('[entrepreneur photos] $e\n$st');
      }
    }
  }

  Future<void> _pickEntrepreneurPhoto() async {
    if (_localPhotos.length >= 3 || _isLoading) return;
    final picked = await pickKycDocumentBytes(context);
    if (!mounted || picked == null) return;
    setState(() => _localPhotos.add(picked));
  }

  bool get _gmailOnlyDesktop =>
      MediaQuery.sizeOf(context).width >= AppBreakpoints.authDesktop;

  Future<void> _signInWithGoogle() async {
    final gmailSignup = _mode == _AuthMode.register && _gmailOnlyDesktop;
    if (_mode == _AuthMode.register) {
      if (_isEntrepreneurSignup) {
        final phone = _phoneController.text.trim();
        final rif = _rifController.text.trim();
        final cedula = _cedulaController.text.trim();
        final location = _locationController.text.trim();
        if (phone.isEmpty || rif.isEmpty || cedula.isEmpty || location.isEmpty) {
          _showSnackBar(
            'Completa teléfono, RIF, cédula y ubicación.',
            isError: true,
          );
          return;
        }
        await EntrepreneurSignupDraft.save(
          phone: phone,
          rif: rif,
          cedula: cedula,
          direccion: location,
        );
        await PendingSignupRoleStorage.clear();
      } else {
        final pendingRole = _signupRole == PublicSignupRole.importador
            ? 'importador'
            : 'aliado';
        await PendingSignupRoleStorage.save(pendingRole);
      }
      trackRegistrationStarted();
    }
    if (gmailSignup) {
      await GmailSignupIntent.mark();
    } else {
      await GmailSignupIntent.clear();
    }
    setState(() => _isLoading = true);
    try {
      final referral =
          ReferralInviteConfig.normalizeCode(_referralController.text);
      final launched = await AuthService.signInWithGoogle(
        referralCode: referral.isEmpty ? null : referral,
        returnPath:
            _mode == _AuthMode.register ? PublicAuthRoute.path : null,
      );
      if (!launched) {
        await GmailSignupIntent.clear();
        if (mounted) _showSnackBar('No se pudo abrir Google.', isError: true);
      }
    } on AuthException catch (e) {
      debugPrint('[google] ${e.message}');
      await GmailSignupIntent.clear();
      if (!mounted) return;
      _showSnackBar(AuthService.mapAuthErrorMessage(e.message), isError: true);
    } catch (e, stackTrace) {
      debugPrint('[google] $e\n$stackTrace');
      await GmailSignupIntent.clear();
      if (!mounted) return;
      _showSnackBar('No se pudo continuar con Google.', isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    final result = await showLoginForgotPasswordDialog(
      context,
      initialEmail: _emailController.text.trim(),
    );
    if (!mounted || result == null) return;
    _showSnackBar(result.message, isError: result.isError);
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      prefixIcon: MaterialLucideIcon(
        prefixIcon,
        size: 18,
        color: AppColors.textSecondary,
      ),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: AppColors.fieldFill,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.borderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.borderSubtle),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.brand, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
    );
  }

  Widget _buildAuthHeader({required bool compact}) {
    final logoHeight = compact ? 88.0 : MotoLinkProLogoHeights.login;
    return Column(
      children: [
        // El PNG ya incluye «B2B CONECTA»; no repetir el nombre en texto.
        MotoLinkProLogo(height: logoHeight),
        SizedBox(height: compact ? 18 : 22),
        Text(
          _mode == _AuthMode.login
              ? 'Ingrese a su cuenta'
              : 'Cree su cuenta B2B',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            color: AppColors.textSecondary,
            height: 1.35,
          ),
        ),
      ],
    );
  }

  Widget _buildFormFields({required bool gmailOnly}) {
    final showEntrepreneurExtras = _isEntrepreneurSignup;
    final theme = B2BThemeExtension.of(context);
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (gmailOnly) ...[
            Text(
              'En escritorio la cuenta se crea solo con Gmail.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Usa un correo @gmail.com. Si eliges otra cuenta de Google, el registro no se completa.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: theme.textMuted,
              ),
            ),
            const SizedBox(height: 18),
          ],
          if (_mode == _AuthMode.register) ...[
            PublicSignupRoleSection(
              role: _signupRole,
              entrepreneurEnabled: _entrepreneurEnabled,
              enabled: !_isLoading,
              onRoleChanged: (role) {
                if (_isLoading) return;
                setState(() {
                  _signupRole = role;
                  if (role == PublicSignupRole.importador) {
                    _entrepreneurEnabled = false;
                  }
                });
              },
              onEntrepreneurChanged: (v) {
                if (_isLoading) return;
                setState(() => _entrepreneurEnabled = v);
              },
            ),
            const SizedBox(height: 18),
          ],
          if (gmailOnly) ...[
            if (showEntrepreneurExtras)
              EntrepreneurSignupFields(
                phoneController: _phoneController,
                rifController: _rifController,
                cedulaController: _cedulaController,
                locationController: _locationController,
                photos: _localPhotos,
                onAddPhoto: _pickEntrepreneurPhoto,
                onRemovePhoto: (i) {
                  if (_isLoading) return;
                  setState(() => _localPhotos.removeAt(i));
                },
                enabled: !_isLoading,
              ),
          ] else ...[
          TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            decoration: _inputDecoration(
              hint: 'Correo electrónico',
              prefixIcon: Icons.email_outlined,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            autofillHints: _mode == _AuthMode.login
                ? const [AutofillHints.password]
                : const [AutofillHints.newPassword],
            textInputAction: _mode == _AuthMode.login
                ? TextInputAction.done
                : TextInputAction.next,
            onSubmitted:
                _mode == _AuthMode.login && !_isLoading ? (_) => _login() : null,
            decoration: _inputDecoration(
              hint: 'Contraseña',
              prefixIcon: Icons.lock_outlined,
              suffixIcon: IconButton(
                icon: MaterialLucideIcon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
                onPressed: () {
                  setState(() => _obscurePassword = !_obscurePassword);
                },
              ),
            ),
          ),
          if (_mode == _AuthMode.register) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _confirmPasswordController,
              obscureText: _obscureConfirm,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.next,
              decoration: _inputDecoration(
                hint: 'Confirmar contraseña',
                prefixIcon: Icons.lock_outlined,
                suffixIcon: IconButton(
                  icon: MaterialLucideIcon(
                    _obscureConfirm
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  onPressed: () {
                    setState(() => _obscureConfirm = !_obscureConfirm);
                  },
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: showEntrepreneurExtras
                  ? Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: EntrepreneurSignupFields(
                        phoneController: _phoneController,
                        rifController: _rifController,
                        cedulaController: _cedulaController,
                        locationController: _locationController,
                        photos: _localPhotos,
                        onAddPhoto: _pickEntrepreneurPhoto,
                        onRemovePhoto: (i) {
                          if (_isLoading) return;
                          setState(() => _localPhotos.removeAt(i));
                        },
                        enabled: !_isLoading,
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: TextField(
                        controller: _referralController,
                        textCapitalization: TextCapitalization.characters,
                        textInputAction: TextInputAction.done,
                        onSubmitted: !_isLoading ? (_) => _register() : null,
                        decoration: _inputDecoration(
                          hint: 'Código de vendedor / referido (opcional)',
                          prefixIcon: Icons.qr_code_2_outlined,
                          suffixIcon: IconButton(
                            tooltip: 'Escanear QR',
                            onPressed: _isLoading
                                ? null
                                : () async {
                                    final code =
                                        await ReferralQrScanSheet.scan(context);
                                    if (!mounted || code == null) return;
                                    setState(() {
                                      _referralController.text = code;
                                    });
                                  },
                            icon: const Icon(Icons.photo_camera_outlined),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
          ],
        ],
      ),
    );
  }

  Widget _buildPrimaryButton() {
    return SizedBox(
      height: 52,
      child: ElevatedButton(
        onPressed: _isLoading
            ? null
            : () {
                if (_mode == _AuthMode.login) {
                  _login();
                } else {
                  _register();
                }
              },
        style: ElevatedButton.styleFrom(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: _isLoading
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 3,
                ),
              )
            : Text(
                _mode == _AuthMode.login ? 'Iniciar sesión' : 'Crear cuenta',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }

  Widget _buildGoogleButton({required bool gmailOnly}) {
    final theme = B2BThemeExtension.of(context);
    final onBrand = Theme.of(context).colorScheme.onPrimary;
    final showDesktopGoogleHint = kIsWeb &&
        !gmailOnly &&
        _mode == _AuthMode.login &&
        MediaQuery.sizeOf(context).width >= AppBreakpoints.authDesktop;
    final button = OutlinedButton(
          onPressed: _isLoading ? null : _signInWithGoogle,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
            side: BorderSide(color: AppColors.borderSubtle),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isLoading && gmailOnly)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: gmailOnly ? onBrand : theme.brand,
                  ),
                )
              else
                const _GoogleMark(),
              const SizedBox(width: 10),
              Flexible(
                child:                 Text(
                  _isLoading && gmailOnly
                      ? 'Abriendo Gmail…'
                      : (gmailOnly
                          ? 'Continuar con Gmail'
                          : 'Continuar con Google'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: gmailOnly ? onBrand : null,
                  ),
                ),
              ),
            ],
          ),
        );
    if (!gmailOnly) {
      // Web escritorio: sin separador «o»; el espacio y la ayuda bastan.
      // Móvil / web estrecha: se conserva el separador actual.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!showDesktopGoogleHint) ...[
            Row(
              children: [
                Expanded(child: Divider(color: AppColors.borderSubtle)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    'o',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(child: Divider(color: AppColors.borderSubtle)),
              ],
            ),
            const SizedBox(height: 12),
          ] else
            const SizedBox(height: 10),
          button,
          if (showDesktopGoogleHint) ...[
            const SizedBox(height: 10),
            Text(
              '¿Te registraste con Google? Continúa con Google. La contraseña de Google no se usa en este formulario.',
              textAlign: TextAlign.center,
              softWrap: true,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: theme.textSecondary,
              ),
            ),
          ],
        ],
      );
    }
    return SizedBox(
      height: 52,
      child: FilledButton(
        onPressed: _isLoading ? null : _signInWithGoogle,
        style: FilledButton.styleFrom(
          backgroundColor: theme.brand,
          foregroundColor: onBrand,
          disabledBackgroundColor: theme.brand.withOpacity(0.6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: button.child ?? const SizedBox.shrink(),
      ),
    );
  }

  Widget _buildFooterLinks({required bool gmailOnly}) {
    return Column(
      children: [
        if (_mode == _AuthMode.login && !gmailOnly) ...[
          TextButton(
            onPressed: _isLoading ? null : _showForgotPasswordDialog,
            child: Text(
              '¿Olvidó su contraseña?',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
        _mode == _AuthMode.login
            ? Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '¿No tiene cuenta? ',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 15,
                    ),
                  ),
                  TextButton(
                    onPressed: _isLoading
                        ? null
                        : () => _goToMode(_AuthMode.register),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'Regístrese',
                      style: TextStyle(
                        color: AppColors.brand,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              )
            : Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '¿Ya tiene cuenta? ',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 15,
                    ),
                  ),
                  TextButton(
                    onPressed: _isLoading
                        ? null
                        : () => _goToMode(_AuthMode.login),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'Inicie sesión',
                      style: TextStyle(
                        color: AppColors.brand,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            TextButton(
              onPressed: () => openPublicLegal(context, PublicLegalKind.terms),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Términos',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              '·',
              style: TextStyle(color: AppColors.textMuted),
            ),
            TextButton(
              onPressed: () =>
                  openPublicLegal(context, PublicLegalKind.privacy),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Privacidad',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAuthCard({
    required bool showHeader,
    required bool gmailOnly,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? AppColors.surfaceTinted : AppColors.white,
      elevation: 0,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.borderSubtle),
          boxShadow: AppDecorations.cardShadow,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 32, 28, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showHeader) ...[
                // Desktop: logo va en el panel izquierdo; aquí solo el subtítulo.
                Text(
                  gmailOnly
                      ? (_mode == _AuthMode.login
                          ? 'Ingrese con Gmail'
                          : 'Cree su cuenta con Gmail')
                      : (_mode == _AuthMode.login
                          ? 'Ingrese a su cuenta'
                          : 'Cree su cuenta B2B'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 28),
              ],
              if (_showLinkBanner) ...[
                _buildAuthLinkBanner(),
                const SizedBox(height: 16),
              ],
              _buildFormFields(gmailOnly: gmailOnly),
              if (!gmailOnly) ...[
                const SizedBox(height: 24),
                _buildPrimaryButton(),
              ],
              if (gmailOnly ||
                  _mode == _AuthMode.login ||
                  !_isEntrepreneurSignup) ...[
                const SizedBox(height: 14),
                _buildGoogleButton(gmailOnly: gmailOnly),
              ],
              const SizedBox(height: 8),
              _buildFooterLinks(gmailOnly: gmailOnly),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBrandingPanel() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.black,
            AppColors.brandBlue,
            AppColors.brandAccent,
          ],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const MotoLinkProLogo(height: 64, forceWhite: true),
              const SizedBox(height: 28),
              const Text(
                'Marketplace B2B\npara repuestos',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: AppColors.white,
                  height: 1.15,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Conecte importadores y tiendas minoristas en un solo lugar: '
                'catálogo, pedidos, reputación y operaciones.',
                style: TextStyle(
                  fontSize: 15.5,
                  height: 1.5,
                  color: AppColors.white.withOpacity(0.88),
                ),
              ),
              const SizedBox(height: 32),
              const _BrandingBullet(
                icon: Icons.inventory_2_outlined,
                label: 'Inventario y catálogo centralizado',
              ),
              const SizedBox(height: 12),
              const _BrandingBullet(
                icon: Icons.local_shipping_outlined,
                label: 'Seguimiento de encomiendas en tiempo real',
              ),
              const SizedBox(height: 12),
              const _BrandingBullet(
                icon: Icons.verified_user_outlined,
                label: 'KYC y operaciones seguras',
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop =
                  constraints.maxWidth >= AppBreakpoints.authDesktop;

              if (isDesktop) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 5, child: _buildBrandingPanel()),
                    Expanded(
                      flex: 4,
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 40,
                            vertical: 32,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: AppBreakpoints.authFormMaxWidth,
                            ),
                            child: _buildAuthCard(
                              showHeader: true,
                              gmailOnly: _mode == _AuthMode.register,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }

              return Center(
                child: SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppBreakpoints.authFormMaxWidth,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildAuthHeader(compact: false),
                        const SizedBox(height: 28),
                        _buildAuthCard(showHeader: false, gmailOnly: false),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
                child: const ThemeModeBubble(compact: true),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandingBullet extends StatelessWidget {
  const _BrandingBullet({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: Colors.white, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: Colors.white.withOpacity(0.95),
            ),
          ),
        ),
      ],
    );
  }
}

class _GoogleMark extends StatelessWidget {
  const _GoogleMark();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 18,
      height: 18,
      child: CustomPaint(painter: _GoogleMarkPainter()),
    );
  }
}

class _GoogleMarkPainter extends CustomPainter {
  const _GoogleMarkPainter();

  static const _blue = Color(0xFF4285F4);
  static const _red = Color(0xFFEA4335);
  static const _yellow = Color(0xFFFBBC05);
  static const _green = Color(0xFF34A853);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.18;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    paint.color = _blue;
    canvas.drawArc(rect, -0.45, 1.7, false, paint);
    paint.color = _green;
    canvas.drawArc(rect, 1.25, 1.15, false, paint);
    paint.color = _yellow;
    canvas.drawArc(rect, 2.4, 0.95, false, paint);
    paint.color = _red;
    canvas.drawArc(rect, 3.35, 1.15, false, paint);

    paint
      ..color = _blue
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * 0.46, size.height * 0.40, size.width * 0.50, stroke),
        Radius.circular(stroke / 4),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
