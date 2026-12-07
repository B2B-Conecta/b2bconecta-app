import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/app/app_scaffold_messenger.dart';
import 'login_screen.dart';
import 'package:motolink_pro_app/features/onboarding/public_legal_document_screen.dart';
import 'recover_password_screen.dart';
import 'auth_service.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'gmail_account.dart';
import 'package:motolink_pro_app/core/utils/bcv_base_price.dart';
import 'package:motolink_pro_app/app/config/public_auth_route.dart';
import 'package:motolink_pro_app/app/config/public_legal_route.dart';
import 'auth_callback_status_screen.dart';
import 'auth_incoming_uri.dart';
import 'auth_link_utils.dart';
import 'auth_recovery_storage.dart';
import 'auth_uri_callback_clear_stub.dart'
    if (dart.library.html) 'auth_uri_callback_clear_web.dart';
import '../widgets/brand_loading_screen.dart';
import 'package:motolink_pro_app/features/onboarding/profile_gate.dart';
import 'package:motolink_pro_app/features/profile/profile_service.dart';
import 'package:motolink_pro_app/features/ads/ad_attribution_storage.dart';
import 'package:motolink_pro_app/features/catalog/guest_shared_catalog.dart';
import 'package:motolink_pro_app/features/catalog/importer_store_share_link.dart';
import 'package:motolink_pro_app/features/catalog/product_share_link.dart';

/// Enruta entre login, recuperación de contraseña y app según sesión y evento Auth.
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    this.launchUri,
    this.startInRegister = false,
  });

  /// URI al arrancar (web: `/registro` se pierde si el Navigator vuelve a `/`).
  final Uri? launchUri;

  /// Ruta nombrada `/registro` o `?registro=1`.
  final bool startInRegister;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  static const _authCallbackTimeout = Duration(seconds: 10);

  late final bool _startInRegister;
  late final StreamSubscription<AuthState> _authSub;
  StreamSubscription<Uri>? _deepLinkSub;
  AuthState? _authState;

  /// Tras recovery sigue activo hasta [signedOut] o cambio de contraseña.
  bool _awaitingPasswordRecovery = false;
  bool _guestLeftForAuth = false;
  bool _registerAfterGuest = false;

  /// Resolviendo `?code=` / fragmento Auth al abrir la app (PKCE / implicit).
  bool _resolvingAuthCallback = false;

  /// Espera breve solo cuando hay deep link Auth pendiente (no en arranque normal).
  bool _awaitingInitialAuthEvent = false;

  /// Bootstrap async (móvil: leer intent antes de enrutar).
  bool _bootstrapping = true;

  /// Mensaje de enlace inválido; no se limpia con setState para no recrear [LoginScreen].
  String? _initialLinkError;

  /// Tipo de callback Auth en curso (signup vs recovery) para copy de errores.
  AuthCallbackKind _callbackKind = AuthCallbackKind.other;

  /// Ofrece reenviar confirmación en [LoginScreen] tras fallo de signup.
  bool _offerResendSignup = false;

  bool _bootstrapResolved = false;

  Timer? _authCallbackTimeoutTimer;
  Timer? _startupDisplayTimer;
  bool _startupDisplayElapsed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _startupDisplayTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _startupDisplayElapsed = true);
      });
    });
    _startInRegister = widget.startInRegister ||
        PublicAuthRoute.shouldOpenRegister(
          launchUri: widget.launchUri ?? Uri.base,
        ) ||
        PublicAuthRoute.isRegister(Uri.base);
    unawaited(
      AdAttributionStorage.captureFromUri(widget.launchUri ?? Uri.base),
    );
    if (!ProductShareLink.suppressGuestPreview) {
      unawaited(ProductShareLink.capture(widget.launchUri ?? Uri.base));
      unawaited(ImporterStoreShareLink.capture(widget.launchUri ?? Uri.base));
    }
    if (!kIsWeb) {
      unawaited(() async {
        final initial = await AppLinks().getInitialLink();
        if (initial != null && !ProductShareLink.suppressGuestPreview) {
          await ProductShareLink.capture(initial);
          await ImporterStoreShareLink.capture(initial);
        }
      }());
    }
    WidgetsBinding.instance.addObserver(this);

    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen(
      _onAuthStateChange,
      onError: (Object error, StackTrace stack) {
        // getSessionFromUrl / detectSessionInUri pueden emitir AuthException
        // en el stream; no tumbar la app (Uncaught Error en web).
        debugPrint('AuthGate onAuthStateChange error: $error');
      },
    );

    if (!kIsWeb) {
      _deepLinkSub = AppLinks().uriLinkStream.listen(_onIncomingDeepLink);
    }

    unawaited(_bootstrapAuth());
  }

  Future<void> _bootstrapAuth() async {
    final incomingUri = await resolveIncomingAuthCallbackUri();
    final uri = incomingUri ?? Uri.base;
    final link = parseAuthUriFragment(uri);
    final pendingRecoveryRequest =
        await AuthRecoveryStorage.peekPendingPasswordRecovery();
    final hasIncomingCallback = hasAuthCallbackInUri(uri);

    _callbackKind = link.kind;
    if (pendingRecoveryRequest && link.kind == AuthCallbackKind.other) {
      _callbackKind = AuthCallbackKind.recovery;
    }
    _initialLinkError = link.errorMessage;
    _offerResendSignup = link.isSignupConfirmation && link.errorMessage != null;
    _awaitingPasswordRecovery =
        link.isPasswordRecovery || pendingRecoveryRequest;

    if (_initialLinkError != null) {
      clearAuthUriCallback();
      await _signOutAfterLinkError();
      _bootstrapWithoutCallback(expectAuthCallback: false);
    } else if (hasIncomingCallback) {
      _resolvingAuthCallback = true;
      _startAuthCallbackTimeout();
      await _resolveAuthCallback(uri, link);
    } else if (pendingRecoveryRequest &&
        Supabase.instance.client.auth.currentSession != null) {
      _awaitingPasswordRecovery = true;
      _bootstrapWithoutCallback(expectAuthCallback: false);
    } else if (pendingRecoveryRequest) {
      // Usuario pidió reset; Supabase puede estar procesando el intent en paralelo.
      _awaitingInitialAuthEvent = true;
      _bootstrapResolved = false;
      _startAuthCallbackTimeout(onTimeout: () async {
        final pending =
            await AuthRecoveryStorage.consumePendingPasswordRecovery();
        if (pending && mounted) {
          setState(() {
            _initialLinkError ??=
                'No se recibió el enlace de recuperación. Abre el correo de nuevo o solicita uno nuevo.';
            _awaitingInitialAuthEvent = false;
            _bootstrapResolved = true;
          });
        }
      });
      _bootstrapWithoutCallback(expectAuthCallback: false);
    } else {
      _bootstrapWithoutCallback(expectAuthCallback: false);
    }

    // Sesión ya creada por detectSessionInUri + flag local (p. ej. remount web).
    if (!_awaitingPasswordRecovery &&
        Supabase.instance.client.auth.currentSession != null &&
        await AuthRecoveryStorage.peekPendingPasswordRecovery()) {
      _awaitingPasswordRecovery = true;
    }

    if (mounted) {
      setState(() => _bootstrapping = false);
    }
  }

  void _startAuthCallbackTimeout({Future<void> Function()? onTimeout}) {
    _authCallbackTimeoutTimer?.cancel();
    _authCallbackTimeoutTimer = Timer(_authCallbackTimeout, () async {
      if (!mounted || _bootstrapResolved) return;
      await onTimeout?.call();
      if (!mounted || _bootstrapResolved) return;
      setState(() {
        _resolvingAuthCallback = false;
        _awaitingInitialAuthEvent = false;
        _bootstrapResolved = true;
        _initialLinkError ??=
            'El enlace tardó demasiado en abrirse. Intenta de nuevo desde el correo.';
      });
    });
  }

  void _clearAuthCallbackTimeout() {
    _authCallbackTimeoutTimer?.cancel();
    _authCallbackTimeoutTimer = null;
  }

  void _openRegisterFromGuest() => _openAuthFromGuest(register: true);

  void _openLoginFromGuest() => _openAuthFromGuest(register: false);

  /// Preserves the pending product while leaving its public preview.
  void _openAuthFromGuest({required bool register}) {
    ProductShareLink.suppressGuestPreview = true;
    _guestLeftForAuth = true;
    _registerAfterGuest = register;
    final nav = Navigator.of(context);
    nav.popUntil((route) => route.isFirst);
    if (!register ||
        ModalRoute.of(context)?.settings.name == PublicAuthRoute.path) {
      if (mounted) setState(() {});
      return;
    }
    nav.pushReplacementNamed(PublicAuthRoute.path);
  }

  void _onIncomingDeepLink(Uri uri) {
    if (ProductShareLink.idFromUri(uri) != null) {
      unawaited(ProductShareLink.capture(uri));
    }
    if (ImporterStoreShareLink.idFromUri(uri) != null) {
      unawaited(ImporterStoreShareLink.capture(uri));
    }
    if (!hasAuthCallbackInUri(uri)) return;

    final link = parseAuthUriFragment(uri);
    _callbackKind = link.kind;
    if (link.errorMessage != null) {
      _initialLinkError = link.errorMessage;
      _offerResendSignup = link.isSignupConfirmation;
      unawaited(_signOutAfterLinkError());
      if (mounted) {
        setState(() {
          _bootstrapResolved = true;
          _awaitingInitialAuthEvent = false;
          _resolvingAuthCallback = false;
        });
      }
      return;
    }

    if (link.isPasswordRecovery) {
      _awaitingPasswordRecovery = true;
      _callbackKind = AuthCallbackKind.recovery;
    }

    if (!_resolvingAuthCallback) {
      _resolvingAuthCallback = true;
      unawaited(_resolveAuthCallback(uri, link));
    }
  }

  void _bootstrapWithoutCallback({required bool expectAuthCallback}) {
    final bootSession = Supabase.instance.client.auth.currentSession;
    final hasLinkError = _initialLinkError != null;

    // Solo bloquear si hay callback Auth activo; sesión persistida ≠ deep link pendiente.
    _awaitingInitialAuthEvent = expectAuthCallback &&
        bootSession != null &&
        !_awaitingPasswordRecovery &&
        !hasLinkError;

    _authState = AuthState(
      bootSession != null && !hasLinkError
          ? AuthChangeEvent.initialSession
          : AuthChangeEvent.signedOut,
      hasLinkError ? null : bootSession,
    );
    if (!_awaitingInitialAuthEvent) {
      _bootstrapResolved = true;
    }
  }

  Future<void> _resolveAuthCallback(Uri uri, AuthLinkParseResult link) async {
    try {
      _callbackKind = link.kind;
      // Deja que supabase_flutter detectSessionInUri termine el primer canje PKCE.
      await Future<void>.delayed(const Duration(milliseconds: 200));

      var session = Supabase.instance.client.auth.currentSession;
      var redirectType = link.isPasswordRecovery ? 'recovery' : null;
      final hadCode = uri.queryParameters.containsKey('code');
      final pendingFlag =
          await AuthRecoveryStorage.peekPendingPasswordRecovery();
      if (pendingFlag && _callbackKind == AuthCallbackKind.other) {
        _callbackKind = AuthCallbackKind.recovery;
      }

      if (hadCode && session == null) {
        // Solo canjear si initialize no estableció sesión (evita 2º exchange
        // que borra el code_verifier y lanza "Code verifier could not be found").
        try {
          final response =
              await Supabase.instance.client.auth.getSessionFromUrl(uri);
          session = response.session;
          redirectType = response.redirectType ?? redirectType;
          final rt = (response.redirectType ?? '').toLowerCase();
          if (rt.contains('recovery') || rt.contains('password')) {
            _callbackKind = AuthCallbackKind.recovery;
          } else if (rt.contains('signup') || rt == 'email') {
            _callbackKind = AuthCallbackKind.signup;
          }
        } on AuthException catch (e) {
          _initialLinkError = AuthService.mapAuthErrorMessage(
            e.message,
            kind: _callbackKind,
            pendingPasswordRecovery: pendingFlag,
          );
          _offerResendSignup = _callbackKind == AuthCallbackKind.signup ||
              (!pendingFlag && _callbackKind != AuthCallbackKind.recovery);
          session = Supabase.instance.client.auth.currentSession;
          if (session == null) {
            await _signOutAfterLinkError();
          }
        } catch (e) {
          debugPrint('getSessionFromUrl failed: $e');
          _initialLinkError ??= AuthService.mapAuthErrorMessage(
            e.toString(),
            kind: _callbackKind,
            pendingPasswordRecovery: pendingFlag,
          );
          session = Supabase.instance.client.auth.currentSession;
          if (session == null) {
            await _signOutAfterLinkError();
          }
        }
      } else if (hadCode && session != null) {
        // Ya canjeado por detectSessionInUri; el evento passwordRecovery pudo
        // haberse emitido antes de suscribir AuthGate → confiar en el flag local.
        redirectType ??= pendingFlag ? 'recovery' : null;
      } else if (session != null) {
        redirectType ??= pendingFlag ? 'recovery' : null;
      }

      // Siempre limpiar ?code= / errores de la barra de direcciones.
      clearAuthUriCallback();

      final pendingRecovery = redirectType == 'recovery' ||
          redirectType == 'passwordRecovery' ||
          _awaitingPasswordRecovery ||
          pendingFlag;

      if (session == null) {
        if (_initialLinkError == null && hadCode) {
          _initialLinkError = _callbackKind == AuthCallbackKind.signup
              ? 'No se pudo confirmar el correo. Reenvía el enlace o inicia sesión si ya lo confirmaste.'
              : 'No se pudo abrir el enlace. Solicita uno nuevo desde esta misma web o app.';
          _offerResendSignup = _callbackKind != AuthCallbackKind.recovery;
        }
        if (!mounted) return;
        setState(() {
          _authState = const AuthState(AuthChangeEvent.signedOut, null);
        });
        return;
      }

      if (pendingRecovery) {
        _awaitingPasswordRecovery = true;
        await AuthRecoveryStorage.markPendingPasswordRecovery();
      } else {
        await AuthRecoveryStorage.clearPendingPasswordRecovery();
        _awaitingPasswordRecovery = false;
        _offerResendSignup = false;
        _initialLinkError = null;
      }

      if (!mounted) return;
      setState(() {
        _authState = AuthState(
          pendingRecovery
              ? AuthChangeEvent.passwordRecovery
              : AuthChangeEvent.signedIn,
          session,
        );
      });
    } catch (e) {
      debugPrint('_resolveAuthCallback error: $e');
      _initialLinkError ??= AuthService.mapAuthErrorMessage(
        e.toString(),
        kind: _callbackKind,
      );
      clearAuthUriCallback();
      await _signOutAfterLinkError();
    } finally {
      _clearAuthCallbackTimeout();
      if (mounted) {
        setState(() {
          _resolvingAuthCallback = false;
          _awaitingInitialAuthEvent = false;
          _bootstrapResolved = true;
        });
      }
    }
  }

  Future<void> _signOutAfterLinkError() async {
    await AuthRecoveryStorage.clearPendingPasswordRecovery();
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (_) {
      // La UI ya fuerza pantalla de login sin sesión.
    }
  }

  void _onAuthStateChange(AuthState data) {
    if (data.event == AuthChangeEvent.passwordRecovery &&
        data.session != null) {
      _awaitingPasswordRecovery = true;
      _bootstrapResolved = true;
      _clearAuthCallbackTimeout();
      // No limpiar el flag aquí: debe sobrevivir remounts hasta updatePassword.
      unawaited(AuthRecoveryStorage.markPendingPasswordRecovery());
      _applyAuthState(data);
      return;
    }

    if (_resolvingAuthCallback && !_bootstrapResolved) {
      return;
    }

    if (data.event == AuthChangeEvent.signedOut || data.session == null) {
      _awaitingPasswordRecovery = false;
      _bootstrapResolved = true;
      _clearAuthCallbackTimeout();
      unawaited(AuthRecoveryStorage.clearPendingPasswordRecovery());
      _applyAuthState(data);
      // Cerrar ajustes/perfil apilados para mostrar login de inmediato.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        popNavigationToRoot();
      });
      return;
    }

    if (_awaitingInitialAuthEvent &&
        data.session != null &&
        !_bootstrapResolved) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || _bootstrapResolved) return;
        final pending = await AuthRecoveryStorage.peekPendingPasswordRecovery();
        if (pending) {
          _awaitingPasswordRecovery = true;
        }
        _bootstrapResolved = true;
        _clearAuthCallbackTimeout();
        _applyAuthState(data);
      });
      return;
    }

    if (data.session != null &&
        !_awaitingPasswordRecovery &&
        (data.event == AuthChangeEvent.signedIn ||
            data.event == AuthChangeEvent.initialSession)) {
      unawaited(_applyAuthStateMaybeRecovery(data));
      return;
    }

    _applyAuthState(data);
  }

  Future<void> _finishGmailSignupGate(AuthState data) async {
    final pending = await GmailSignupIntent.consume();
    if (!mounted) return;
    if (pending && !isGmailAddress(data.session?.user.email)) {
      _initialLinkError =
          'Esta cuenta no es de Gmail. El registro en escritorio solo acepta un correo @gmail.com.';
      _offerResendSignup = false;
      unawaited(_signOutAfterLinkError());
      _applyAuthState(
        const AuthState(AuthChangeEvent.signedOut, null),
        skipGmailGate: true,
      );
      return;
    }
    _applyAuthState(data, skipGmailGate: true);
  }

  Future<void> _applyAuthStateMaybeRecovery(AuthState data) async {
    if (!_awaitingPasswordRecovery &&
        await AuthRecoveryStorage.peekPendingPasswordRecovery()) {
      _awaitingPasswordRecovery = true;
    }
    _applyAuthState(data);
  }

  void _applyAuthState(AuthState data, {bool skipGmailGate = false}) {
    final freshSession = data.session != null &&
        (data.event == AuthChangeEvent.signedIn ||
            data.event == AuthChangeEvent.initialSession);
    if (!skipGmailGate && freshSession && !_awaitingPasswordRecovery) {
      unawaited(_finishGmailSignupGate(data));
      return;
    }

    final shouldLogLogin = data.session != null &&
        !_awaitingPasswordRecovery &&
        (data.event == AuthChangeEvent.signedIn ||
            data.event == AuthChangeEvent.initialSession);

    if (shouldLogLogin) {
      final source = data.event == AuthChangeEvent.initialSession
          ? 'session_restore'
          : 'password';
      unawaited(SupabaseService.logUserLoginEvent(source: source));
      unawaited(ProfileService.touchMyLastActive());
    }

    if (mounted) {
      setState(() {
        _authState = data;
        _awaitingInitialAuthEvent = false;
      });
    }
  }

  @override
  void dispose() {
    _startupDisplayTimer?.cancel();
    _clearAuthCallbackTimeout();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_authSub.cancel());
    unawaited(_deepLinkSub?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshSessionIfLoggedIn());
      unawaited(ProfileService.touchMyLastActive());
      // Tasa BCV en vivo: reconsultar al volver a la app.
      if (Supabase.instance.client.auth.currentSession != null) {
        BcvBasePrice.invalidate();
        unawaited(BcvBasePrice.refresh(force: true));
      }
    }
  }

  Future<void> _refreshSessionIfLoggedIn() async {
    final token = Supabase.instance.client.auth.currentSession?.refreshToken;
    if (token == null || token.isEmpty) return;
    try {
      await Supabase.instance.client.auth.refreshSession();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    // Documentos legales públicos (Play Console / enlaces externos) — sin sesión.
    final legalKind = PublicLegalRoute.kindFromUri(Uri.base);
    if (legalKind != null) {
      return PublicLegalDocumentScreen(
        key: ValueKey('legal_${legalKind.name}'),
        kind: legalKind,
      );
    }

    final waiting = _bootstrapping ||
        _authState == null ||
        _resolvingAuthCallback ||
        _awaitingInitialAuthEvent;
    final session = waiting
        ? Supabase.instance.client.auth.currentSession
        : _authState!.session ?? Supabase.instance.client.auth.currentSession;
    final recovery = session != null &&
        shouldForcePasswordRecoveryScreen(
          awaitingPasswordRecovery: _awaitingPasswordRecovery,
          pendingPasswordRecovery: false,
        );
    if (_resolvingAuthCallback || _awaitingInitialAuthEvent) {
      return _callbackKind == AuthCallbackKind.signup
          ? const AuthCallbackStatusScreen.verifyingSignup()
          : const AuthCallbackStatusScreen.verifyingLink();
    }
    if (waiting || (!_startupDisplayElapsed && (session == null || recovery))) {
      return const BrandLoadingScreen();
    }

    if (recovery) {
      return const RecoverPasswordScreen(key: ValueKey('recover_password'));
    }

    if (session != null) {
      ProductShareLink.suppressGuestPreview = false;
      return ProfileGate(
        key: const ValueKey('profile_gate'),
        startupDisplayElapsed: _startupDisplayElapsed,
        launchUri: widget.launchUri,
      );
    }

    final skipGuest = _guestLeftForAuth ||
        widget.startInRegister ||
        ProductShareLink.suppressGuestPreview;
    final sharedProductId = skipGuest
        ? null
        : ProductShareLink.idFromUri(widget.launchUri) ??
            ProductShareLink.idFromUri(Uri.base) ??
            ProductShareLink.pending.value;
    if (sharedProductId != null) {
      return GuestSharedProductScreen(
        key: ValueKey('guest_product_$sharedProductId'),
        productId: sharedProductId,
        onRegister: _openRegisterFromGuest,
        onLogin: _openLoginFromGuest,
      );
    }

    final sharedStoreId = skipGuest
        ? null
        : ImporterStoreShareLink.idFromUri(widget.launchUri) ??
            ImporterStoreShareLink.idFromUri(Uri.base) ??
            ImporterStoreShareLink.pending.value;
    if (sharedStoreId != null) {
      return GuestSupplierStoreScreen(
        key: ValueKey('guest_store_$sharedStoreId'),
        importerId: sharedStoreId,
        onRegister: _openRegisterFromGuest,
        onLogin: _openLoginFromGuest,
      );
    }

    return LoginScreen(
      key: ValueKey(
        (_startInRegister || _registerAfterGuest) ? 'register' : 'login',
      ),
      initialErrorMessage: _initialLinkError,
      offerResendSignupConfirmation: _offerResendSignup,
      authCallbackKind: _callbackKind,
      startInRegister: _startInRegister || _registerAfterGuest,
    );
  }
}
