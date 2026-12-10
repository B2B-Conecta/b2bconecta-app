import 'package:motolink_pro_app/core/layout/admin_glass_menu.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/core/widgets/aliado_home_header.dart';
import 'package:motolink_pro_app/core/widgets/b2b_header_title.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/features/admin/admin_mobile_users_widgets.dart';
import 'package:motolink_pro_app/features/kyc/kyc_status.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

class AdminMobileAccountDetail extends StatelessWidget {
  const AdminMobileAccountDetail({
    super.key,
    required this.profile,
    required this.onBack,
    required this.onData,
    required this.onKyc,
    required this.onActivity,
    required this.canReview,
    required this.actions,
  });

  final ProfileModel profile;
  final VoidCallback onBack;
  final VoidCallback onData;
  final VoidCallback? onKyc;
  final VoidCallback onActivity;
  final bool canReview;
  final Map<String, VoidCallback> actions;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AliadoHomeHeader(
        collapseProgress: 0,
        identity: (_) => Row(children: [
          IconButton(
            onPressed: onBack,
            tooltip: 'Volver a cuentas',
            icon: const LucideIcon(LucideGlyph.arrowLeft,
                size: 21, color: Colors.white),
          ),
          const SizedBox(width: 6),
          const Expanded(
              child: B2bHeaderTitle(
                  title: Text('Detalle de cuenta',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          height: 1.18,
                          fontWeight: FontWeight.w800)))),
        ]),
        actions: [
          AdminGlassMenu.icon(
            tooltip: 'Acciones de cuenta',
            enabled: actions.isNotEmpty,
            icon: const LucideIcon(LucideGlyph.ellipsis,
                size: 23, color: Colors.white),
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
              title: 'Datos de la cuenta',
              subtitle: 'Identificación y contacto',
              onTap: onData),
          if (onKyc != null) ...[
            const SizedBox(height: 7),
            AdminMobileRow(
                appearance: AdminMobileRowAppearance.tile,
                icon: LucideGlyph.fileText,
                title: 'Documentos KYC',
                subtitle: KycStatus.labelEs(profile.kycStatus),
                onTap: onKyc),
          ],
          const SizedBox(height: 7),
          AdminMobileRow(
              appearance: AdminMobileRowAppearance.tile,
              icon: LucideGlyph.clock,
              title: 'Actividad reciente',
              subtitle: 'Ver historial',
              onTap: onActivity),
          if (onKyc != null && canReview) ...[
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: onKyc,
              child: const Text('Revisar KYC',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      )),
    ]);
  }
}
