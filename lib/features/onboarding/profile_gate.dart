import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'aliado_pending_review_screen.dart';
import 'package:motolink_pro_app/app/main_shell.dart';
import 'package:motolink_pro_app/features/catalog/product_share_host.dart';
import 'profile_setup_screen.dart';
import 'legal_acceptance_section.dart';
import 'account_locked_screen.dart';
import 'package:motolink_pro_app/core/data/jwt_clock_skew.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/features/ads/meta_pixel.dart';
import 'package:motolink_pro_app/app/config/terms_config.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/onboarding/entrepreneur_signup_draft.dart';
import 'package:motolink_pro_app/core/widgets/brand_loading_screen.dart';
import '../inventory/inventory_web_link.dart';

/// Tras login: carga `profiles` y muestra onboarding o [MainShell].
class ProfileGate extends StatefulWidget {
  const ProfileGate(
      {super.key, this.startupDisplayElapsed = true, this.launchUri});

  final bool startupDisplayElapsed;
  final Uri? launchUri;

  @override
  State<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<ProfileGate> {
  late Future<ProfileModel?> _profileFuture;
  ProfileModel? _lastProfile;
  bool _termsChecked = false;
  bool _savingTerms = false;
  bool _termsSaveFailed = false;

  @override
  void initState() {
    super.initState();
    _profileFuture = _loadProfile();
  }

  Future<ProfileModel?> _loadProfile() async {
    try {
      final draft = await EntrepreneurSignupDraft.consume();
      if (draft != null) {
        await SupabaseService.completeEntrepreneurRegistration(
          phone: draft['phone']!,
          rif: draft['rif']!,
          cedula: draft['cedula']!,
          direccion: draft['direccion']!,
          termsVersion: TermsConfig.currentVersion,
        );
      }
    } catch (_) {}
    try {
      await SupabaseService.syncMyEntrepreneurExpiry();
    } catch (_) {}
    return SupabaseService.fetchMyProfile();
  }

  void _reloadProfile() {
    setState(() {
      _profileFuture = _loadProfile();
    });
  }

  Future<void> _acceptCurrentTerms() async {
    if (!_termsChecked || _savingTerms) return;
    setState(() {
      _savingTerms = true;
      _termsSaveFailed = false;
    });
    try {
      await SupabaseService.acceptTerms(version: TermsConfig.currentVersion);
      if (mounted) _reloadProfile();
    } catch (_) {
      if (mounted) setState(() => _termsSaveFailed = true);
    } finally {
      if (mounted) setState(() => _savingTerms = false);
    }
  }

  void _maybeTrackCompleteRegistration(ProfileModel? profile) {
    final prev = _lastProfile;
    _lastProfile = profile;
    if (prev == null || profile == null) return;
    if (prev.hasActiveAccountAccess) return;
    if (!profile.hasActiveAccountAccess) return;
    if (!profile.isAliado && !profile.isImportador) return;
    trackCompleteRegistration(userId: profile.id);
  }

  /// El primer frame en web puede medir la vista en 1×1. Un [Column] ahí
  /// desborda; en ese caso no se pinta nada hasta que haya espacio real.
  Widget _gateScaffold({required List<Widget> children}) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 48 || constraints.maxHeight < 48) {
            return const SizedBox.expand();
          }
          return SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: children,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  AppHomeRole _homeRoleFor(ProfileModel profile) {
    switch (profile.role?.trim().toLowerCase()) {
      case 'aliado':
        return AppHomeRole.aliado;
      case 'administrador':
        return AppHomeRole.administrador;
      default:
        return AppHomeRole.importador;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ProfileModel?>(
      future: _profileFuture,
      builder: (context, snapshot) {
        if (!widget.startupDisplayElapsed ||
            snapshot.connectionState == ConnectionState.waiting) {
          return const BrandLoadingScreen();
        }

        if (snapshot.hasError) {
          return _gateScaffold(
            children: [
              MaterialLucideIcon(Icons.error_outline, size: 48, color: Colors.red.shade700),
              const SizedBox(height: 12),
              Text(
                'No se pudo cargar el perfil.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                _profileLoadHint(snapshot.error),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _reloadProfile,
                child: const Text('Reintentar'),
              ),
            ],
          );
        }

        final profile = snapshot.data;
        _maybeTrackCompleteRegistration(profile);

        if (profile == null || !profile.hasValidAppRole) {
          return ProfileSetupScreen(
            initial: profile,
            onProfileComplete: _reloadProfile,
          );
        }

        if (profile.requiresTermsAcceptance && !profile.hasAcceptedCurrentTerms) {
          if (profile.hasActiveAccountAccess) {
            return _gateScaffold(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Términos y privacidad',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 16),
                      LegalAcceptanceSection(
                        accepted: _termsChecked,
                        onAcceptedChanged: (value) {
                          if (!_savingTerms) {
                            setState(() => _termsChecked = value);
                          }
                        },
                        pendingMessage: 'Pulsa Continuar para registrar tu aceptación.',
                      ),
                      if (_termsSaveFailed)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text('No se pudo registrar la aceptación. Intenta de nuevo.'),
                        ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _termsChecked && !_savingTerms
                            ? _acceptCurrentTerms
                            : null,
                        child: Text(_savingTerms ? 'Guardando…' : 'Continuar'),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }
          return ProfileSetupScreen(
            initial: profile,
            onProfileComplete: _reloadProfile,
          );
        }

        if ((profile.isAliado || profile.isImportador) &&
            !profile.hasActiveAccountAccess) {
          if (profile.needsPendingReviewScreen) {
            return AliadoPendingReviewScreen(
              profile: profile,
              onRefresh: _reloadProfile,
            );
          }
          return ProfileSetupScreen(
            initial: profile,
            onProfileComplete: _reloadProfile,
          );
        }

        if (!profile.hasActiveAccountAccess) {
          return const AccountLockedScreen();
        }

        if (profile.isReadyForMainApp) {
          return ProductShareLinkHost(
            viewer: profile,
            child: MainShell(
              homeRole: _homeRoleFor(profile),
              profile: profile,
              openInventory:
                  opensImporterInventory(widget.launchUri ?? Uri.base),
            ),
          );
        }

        return ProfileSetupScreen(
          initial: profile,
          onProfileComplete: _reloadProfile,
        );
      },
    );
  }

  static String _profileLoadHint(Object? error) {
    if (error != null && isJwtIssuedAtFutureError(error)) {
      return 'La sesión tardó un momento en validarse. Toque Reintentar.';
    }
    return 'Toque Reintentar. Si el aviso continúa, inicie sesión de nuevo.';
  }
}
