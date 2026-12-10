import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/widgets/importer_workflow_app_bar.dart';

import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/commissions/importer_commission_settlements_section.dart';
import 'package:motolink_pro_app/features/kyc/authorization_status_section.dart';
import 'package:motolink_pro_app/features/logistics/importer_carriers_screen.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';
import 'package:motolink_pro_app/features/onboarding/retailer_induction.dart';

import 'account_profile_section.dart';
import 'account_settings_screen.dart';
import 'importer_commercial_settings.dart';
import 'profile_model.dart';

/// Portada de las cuentas habilitadas, con el perfil de cuenta editable.
class ProfileOverview extends StatelessWidget {
  const ProfileOverview({
    super.key,
    required this.profile,
    required this.onEdit,
    required this.onSignOut,
    this.accountActionsInShell = false,
    this.onChanged,
    this.documents,
    this.support,
  });

  final ProfileModel profile;
  final VoidCallback onEdit;
  final VoidCallback onSignOut;

  /// El shell de escritorio ya ofrece seguridad y cierre de sesión permanentes.
  final bool accountActionsInShell;
  final VoidCallback? onChanged;
  final Widget? documents;
  final Widget? support;

  static const _twoColMin = 900.0;

  void _open(BuildContext context, String title, Widget child) {
    final theme = B2BThemeExtension.of(context);
    final wide = MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    if (wide) {
      showDialog<void>(
        context: context,
        barrierColor: theme.textPrimary.withOpacity(0.45),
        builder: (ctx) => Dialog(
          backgroundColor: theme.dialogSurface,
          surfaceTintColor: theme.dialogSurface,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.borderSubtle),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: theme.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar',
                        onPressed: () => Navigator.pop(ctx),
                        icon: MaterialLucideIcon(Icons.close,
                            color: theme.textSecondary),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                    child: child,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (routeContext) => Scaffold(
        appBar: profile.isImportador
            ? importerWorkflowAppBar(routeContext, title)
            : AppBar(title: Text(title)),
        backgroundColor: profile.isImportador ? theme.background : null,
        body: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.all(profile.isImportador ? 14 : 20),
            child: child,
          ),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final ready = profile.isReadyForMainApp &&
        profile.isComplete &&
        !profile.pedidosSuspendidosMorosidad &&
        (!profile.isAliado || profile.kycStatus == 'aprobado');

    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    final accountSection = AccountProfileSection(
      profile: profile,
      onSaved: onChanged,
    );
    final anchoredAccount = profile.isImportador && mobile
        ? ImporterTourAnchor(
            target: ImporterTourTarget.profileData,
            priority: 2,
            advanceOnTap: false,
            child: accountSection,
          )
        : accountSection;

    Widget businessCard() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          anchoredAccount,
          if (ready) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                MaterialLucideIcon(
                  Icons.check_circle_outline,
                  size: 16,
                  color: theme.successFg,
                ),
                const SizedBox(width: 5),
                Text(
                  'Cuenta habilitada',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        ],
      );
    }

    final showShortcuts = !accountActionsInShell ||
        profile.isImportador ||
        profile.isAliado ||
        support != null;

    Widget shortcutsCard() {
      return _surface(
        context,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!accountActionsInShell && !mobile) ...[
              Text(
                'Tu cuenta',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: theme.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              _entry(
                context,
                Icons.manage_accounts_outlined,
                'Cuenta y seguridad',
                'Contraseña y notificaciones',
                () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => const AccountSettingsScreen(),
                  ),
                ),
              ),
            ],
            if (profile.isImportador) ...[
              _commercialEntry(context),
              ImporterTourAnchor(
                target: ImporterTourTarget.shippingSettings,
                child: _entry(
                  context,
                  LucideGlyph.truck,
                  'Envíos y retiro',
                  'Transportistas, puntos de retiro y política de envío',
                  () async {
                    await Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const ImporterCarriersScreen(),
                      ),
                    );
                    if (context.mounted) onChanged?.call();
                  },
                  lucide: true,
                ),
              ),
            ],
            if (profile.isAliado) ...[
              _entry(
                context,
                LucideGlyph.sparkles,
                'Guía de compra',
                'Del catálogo a tu primer pedido',
                () => showRetailerInduction(context, profileId: profile.id),
                lucide: true,
              ),
              _entry(
                context,
                Icons.star_rounded,
                'Mi reputación',
                _reputationSummary,
                MainShellTabController.navigateToReputationTab,
                iconColor: theme.brand,
              ),
              if (accountActionsInShell && support != null) ...[
                Divider(height: 17, color: theme.borderSubtle),
                support!,
              ],
              if (accountActionsInShell)
                _entry(
                  context,
                  LucideGlyph.store,
                  'Ver catálogo de mayoristas',
                  'Explora productos y confirma tu primera compra',
                  MainShellTabController.navigateToAliadoCatalog,
                  lucide: true,
                ),
            ] else if (accountActionsInShell && support != null) ...[
              if (profile.isImportador)
                Divider(height: 17, color: theme.borderSubtle),
              support!,
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mobile) ...[
          AccountProfileOptions(profile: profile),
          const SizedBox(height: 12),
        ],
        if (!ready && documents == null) ...[
          AuthorizationStatusSection(profile: profile),
          const SizedBox(height: 16),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            if (!showShortcuts) {
              return businessCard();
            }
            final twoCol = constraints.maxWidth >= _twoColMin;
            if (!twoCol) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  businessCard(),
                  const SizedBox(height: 12),
                  shortcutsCard(),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: accountActionsInShell ? 5 : 3,
                  child: businessCard(),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: accountActionsInShell ? 3 : 2,
                  child: shortcutsCard(),
                ),
              ],
            );
          },
        ),
        if (documents != null) ...[
          const SizedBox(height: 20),
          Text(
            'Verificación del negocio',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          documents!,
        ],
        if (profile.isImportador) ...[
          const SizedBox(height: 16),
          const ImporterCommissionSettlementsSection(grouped: true),
        ],
        if (!accountActionsInShell && support != null) ...[
          const SizedBox(height: 16),
          support!,
        ],
        if (!accountActionsInShell && !mobile) ...[
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              onPressed: onSignOut,
              style: TextButton.styleFrom(foregroundColor: theme.textSecondary),
              icon: const MaterialLucideIcon(Icons.logout, size: 20),
              label: const Text('Cerrar sesión'),
            ),
          ),
        ],
      ],
    );
  }

  String get _reputationSummary {
    final rolling = profile.ratingAsPayerAvgRolling100;
    final score = rolling ?? profile.ratingAsPayerAvg;
    final count = (rolling != null
            ? profile.ratingAsPayerCountRolling100
            : profile.ratingAsPayerCount) ??
        0;
    if (score == null || count == 0) {
      return 'Aún sin valoraciones · Ver mi reputación';
    }
    return '${score.toStringAsFixed(1).replaceAll('.', ',')} / 5 · $count ${count == 1 ? 'valoración' : 'valoraciones'}';
  }

  Widget _surface(BuildContext context, Widget child) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: child,
    );
  }

  Widget _commercialEntry(BuildContext context) {
    final tile = _entry(
      context,
      Icons.storefront_outlined,
      'Configuración comercial',
      profile.hasPlatformCatalogPermissions
          ? 'Mínimo, publicación y pagos'
          : 'Pedido mínimo y pagos',
      () => _open(
        context,
        'Configuración comercial',
        ImporterCommercialSettings(
          profile: profile,
          onChanged: onChanged,
        ),
      ),
    );
    return ImporterTourAnchor(
      target: ImporterTourTarget.commercialSettings,
      priority: 2,
      child: tile,
    );
  }

  Widget _entry(
    BuildContext context,
    Object icon,
    String title,
    String subtitle,
    VoidCallback onTap, {
    Color? iconColor,
    bool lucide = false,
  }) {
    final theme = B2BThemeExtension.of(context);
    final color = iconColor ?? theme.brand;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: lucide
          ? LucideIcon(icon as LucideGlyph, size: 22, color: color)
          : MaterialLucideIcon(icon as IconData, color: color),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: theme.textPrimary,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: theme.textSecondary),
      ),
      trailing: MaterialLucideIcon(Icons.chevron_right,
          size: 20, color: theme.textMuted),
      onTap: onTap,
    );
  }
}
