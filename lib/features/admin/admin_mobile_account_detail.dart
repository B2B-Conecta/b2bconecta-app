import 'package:motolink_pro_app/core/layout/admin_glass_menu.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/aliado_home_header.dart';
import 'package:motolink_pro_app/core/widgets/b2b_header_title.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/features/admin/admin_mobile_users_widgets.dart';
import 'package:motolink_pro_app/features/kyc/account_access_status.dart';
import 'package:motolink_pro_app/features/kyc/kyc_status.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

class AdminMobileAccountDetail extends StatelessWidget {
  const AdminMobileAccountDetail({
    super.key,
    required this.profile,
    required this.onBack,
    required this.onResumen,
    required this.onDocumentos,
    required this.onGestion,
    required this.canReview,
    required this.actions,
  });

  final ProfileModel profile;
  final VoidCallback onBack;
  final VoidCallback onResumen;
  final VoidCallback onDocumentos;
  final VoidCallback onGestion;
  final bool canReview;
  final Map<String, VoidCallback> actions;

  bool get _pendingReview =>
      profile.accountAccessStatus == AccountAccessStatus.pendingReview;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AliadoHomeHeader(
        collapseProgress: 0,
        identity: (_) => Row(children: [
          IconButton(
            onPressed: onBack,
            tooltip: 'Volver a cuentas',
            icon: LucideIcon(
              LucideGlyph.arrowLeft,
              size: 21,
              color: theme.surfaceCard,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
              child: B2bHeaderTitle(
                  title: Text(
                      'Expediente',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: theme.surfaceCard,
                          fontSize: 19,
                          height: 1.18,
                          fontWeight: FontWeight.w800)))),
        ]),
        actions: [
          AdminGlassMenu.icon(
            tooltip: 'Acciones de cuenta',
            enabled: actions.isNotEmpty,
            icon: LucideIcon(
              LucideGlyph.ellipsis,
              size: 23,
              color: theme.surfaceCard,
            ),
            menuChildren: [
              for (final action in actions.entries)
                MenuItemButton(
                    onPressed: action.value, child: Text(action.key)),
            ],
          ),
        ],
      ),
      Expanded(
          child: ListView(
        padding: EdgeInsets.fromLTRB(
            12, 12, 12, 18 + MediaQuery.paddingOf(context).bottom),
        children: [
          AdminMobileRow(
            appearance: AdminMobileRowAppearance.summary,
            icon: profile.isAdministrador
                ? LucideGlyph.shieldCheck
                : LucideGlyph.store,
            title: mobileAccountName(profile),
            subtitle: mobileAccountSubtitle(profile),
            badges: [AdminMobileAccountStatus(profile)],
          ),
          const SizedBox(height: 10),
          AdminMobileRow(
              appearance: AdminMobileRowAppearance.tile,
              icon: LucideGlyph.userRound,
              title: 'Resumen',
              subtitle: 'Contacto, fiscal y ubicación',
              onTap: onResumen),
          const SizedBox(height: 7),
          AdminMobileRow(
              appearance: AdminMobileRowAppearance.tile,
              icon: LucideGlyph.fileText,
              title: 'Documentos',
              subtitle: profile.isImportador
                  ? 'Términos y contrato marco'
                  : (profile.isAliado
                      ? KycStatus.labelEs(profile.kycStatus)
                      : 'Términos y privacidad'),
              onTap: onDocumentos),
          const SizedBox(height: 7),
          AdminMobileRow(
              appearance: AdminMobileRowAppearance.tile,
              icon: LucideGlyph.slidersHorizontal,
              title: 'Gestión',
              subtitle: 'Rol, acceso y catálogo',
              onTap: onGestion),
          if (_pendingReview || (profile.isAliado && canReview)) ...[
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: onDocumentos,
              child: Text(
                  _pendingReview ? 'Revisar documentos' : 'Revisar KYC',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      )),
    ]);
  }
}
