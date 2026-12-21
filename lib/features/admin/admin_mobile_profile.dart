import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/b2b_theme_extension.dart';
import '../../core/layout/admin_mobile_widgets.dart';
import '../../core/widgets/admin_copy_notice.dart';
import '../../core/widgets/aliado_branded_header.dart';
import '../../core/widgets/confirm_device_sign_out.dart';
import '../../core/widgets/ios_chrome.dart';
import '../../core/widgets/lucide_icon.dart';
import '../kyc/account_access_status.dart';
import '../profile/profile_model.dart';
import '../profile/profile_appearance_tile.dart';
import 'admin_settings_tab.dart';

class AdminMobileProfile extends StatelessWidget {
  const AdminMobileProfile({
    super.key,
    required this.profile,
    required this.email,
    required this.onEdit,
    required this.onOpenPreference,
    required this.onSignOut,
  });

  final ProfileModel? profile;
  final String? email;
  final VoidCallback onEdit;
  final ValueChanged<AdminSettingsTab> onOpenPreference;
  final Future<void> Function() onSignOut;

  static const _preferences = [
    (
      AdminSettingsTab.sistema,
      LucideGlyph.slidersHorizontal,
      'Tasa BCV y configuración operativa',
    ),
    (
      AdminSettingsTab.notificaciones,
      LucideGlyph.bell,
      'Avisos del sistema y pedidos',
    ),
    (
      AdminSettingsTab.seguridad,
      LucideGlyph.shieldCheck,
      'Contraseña y sesiones',
    ),
  ];

  String get _name {
    final name = profile?.businessName?.trim() ?? '';
    return name.isEmpty ? 'Mi cuenta' : name;
  }

  Future<void> _showDetails(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : AnimationStyle(
              duration: const Duration(milliseconds: 270),
              reverseDuration: const Duration(milliseconds: 190),
            ),
      builder: (sheetContext) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * .85,
        ),
        child: IosGlass(
          tint: theme.dialogSurface
              .withOpacity(MediaQuery.highContrastOf(sheetContext) ? 1 : .97),
          border: theme.borderSubtle,
          radius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: Material(
            color: Colors.transparent,
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AdminMobileSheetTitle(
                      'Datos completos',
                      horizontalPadding: 4,
                      fontSize: 18,
                      onClose: () => Navigator.of(sheetContext).pop(),
                    ),
                    AdminMobileGroup(children: [
                      _AdminProfileField('Nombre comercial', _name),
                      _AdminProfileField('Correo', email, copy: true),
                      _AdminProfileField('Teléfono', profile?.phone,
                          copy: true),
                      _AdminProfileField('RIF', profile?.rif, copy: true),
                      _AdminProfileField('Estado', profile?.estado),
                      _AdminProfileField('Ciudad', profile?.ciudad),
                      _AdminProfileField(
                          'Dirección fiscal', profile?.direccion),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _identity(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final showActive = profile?.hasActiveAccountAccess == true &&
        profile?.accountAccessStatus?.trim() == AccountAccessStatus.active;
    final path = profile?.logoStoragePath;
    final accent = _profileAccent(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
      child: Row(
        children: [
          if (path?.trim().isNotEmpty == true)
            HeaderBusinessLogo(path: path, size: 50)
          else
            CircleAvatar(
              radius: 25,
              backgroundColor: theme.brandContainer,
              child:
                  LucideIcon(LucideGlyph.shieldCheck, size: 24, color: accent),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _name,
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.25,
                  ),
                ),
                const SizedBox(height: 3),
                Text('Administrador',
                    style: TextStyle(color: theme.textSecondary, fontSize: 13)),
                if (showActive) ...[
                  const SizedBox(height: 5),
                  const AdminMobilePill('Cuenta activa',
                      tone: AdminMobilePillTone.success),
                ],
              ],
            ),
          ),
          TextButton(
            onPressed: onEdit,
            style: TextButton.styleFrom(
              foregroundColor: accent,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            ),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LucideIcon(LucideGlyph.pencil, size: 17),
                SizedBox(height: 3),
                Text('Editar'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = _profileAccent(context);
    final error = Theme.of(context).colorScheme.error;
    Widget group(List<Widget> children) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            boxShadow: B2BThemeExtension.cardShadowOf(context),
          ),
          child: AdminMobileGroup(children: children),
        );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          14, 12, 14, 20 + MediaQuery.paddingOf(context).bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              group([_identity(context)]),
              const SizedBox(height: 12),
              group([
                Padding(
                  padding: const EdgeInsets.only(left: 12, right: 6),
                  child: Row(
                    children: [
                      const Expanded(
                        child: AdminMobileTitle('Datos de la cuenta',
                            fontSize: 17),
                      ),
                      const SizedBox(width: 4),
                      TextButton(
                        onPressed: () => _showDetails(context),
                        style: TextButton.styleFrom(
                          foregroundColor: accent,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Ver todos'),
                      ),
                    ],
                  ),
                ),
                _AdminProfileField('Correo', email, copy: true),
                _AdminProfileField('Teléfono', profile?.phone, copy: true),
                _AdminProfileField('RIF', profile?.rif, copy: true),
              ]),
              const SizedBox(height: 16),
              const AdminMobileTitle('Preferencias', fontSize: 17),
              const SizedBox(height: 8),
              group([
                for (final (destination, icon, subtitle) in _preferences)
                  AdminMobileRow(
                    appearance: AdminMobileRowAppearance.tile,
                    grouped: true,
                    icon: icon,
                    title: destination.label,
                    subtitle: subtitle,
                    onTap: () => onOpenPreference(destination),
                  ),
                ProfileAppearanceTile(
                  rowBuilder: (icon, label, onTap) => AdminMobileRow(
                    appearance: AdminMobileRowAppearance.tile,
                    grouped: true,
                    icon: icon,
                    title: 'Apariencia',
                    subtitle: label,
                    onTap: onTap,
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: error,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () =>
                      confirmDeviceSignOut(context, onSignOut: onSignOut),
                  icon: const LucideIcon(LucideGlyph.logOut, size: 18),
                  label: const Text('Cerrar sesión'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Color _profileAccent(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? B2BThemeExtension.of(context).brand
        : AppColors.primaryAction;

class _AdminProfileField extends StatelessWidget {
  const _AdminProfileField(this.label, this.value, {this.copy = false});

  final String label;
  final String? value;
  final bool copy;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final content = value?.trim() ?? '';
    final canCopy = copy && content.isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(left: 12, right: canCopy ? 2 : 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: Text(label, style: TextStyle(color: theme.textSecondary)),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  content.isEmpty ? 'Sin registrar' : content,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: content.isEmpty
                        ? theme.textSecondary
                        : theme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (canCopy)
              IconButton(
                tooltip: 'Copiar $label',
                onPressed: () => copyWithAdminNotice(
                  context,
                  value: content,
                  confirmation: '$label copiado',
                ),
                icon: LucideIcon(LucideGlyph.copy,
                    size: 17, color: _profileAccent(context)),
              ),
          ],
        ),
      ),
    );
  }
}
