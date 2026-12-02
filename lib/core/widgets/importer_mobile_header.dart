import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';

import 'aliado_branded_header.dart';
import 'aliado_home_header.dart';
import 'b2b_header_title.dart';
import 'bcv_rate_badge.dart';
import 'header_icon_button.dart';
import 'lucide_icon.dart';

/// Branded header shared by the wholesaler's mobile tabs.
class ImporterMobileHeader extends StatelessWidget {
  const ImporterMobileHeader({
    super.key,
    required this.profile,
    this.search,
    this.onSearch,
    this.searchActionLabel = 'Abrir búsqueda',
    this.collapseProgress,
    this.onMessagesTap,
    this.onNotificationTap,
    this.unreadMessages = 0,
    this.unreadNotifications = 0,
  });

  final ProfileModel profile;
  final Widget? search;
  final VoidCallback? onSearch;
  final String searchActionLabel;
  final double? collapseProgress;
  final VoidCallback? onMessagesTap;
  final VoidCallback? onNotificationTap;
  final int unreadMessages;
  final int unreadNotifications;

  @override
  Widget build(BuildContext context) {
    final businessName = profile.businessName?.trim();

    return AliadoHomeHeader(
      collapseProgress: collapseProgress,
      identity: (compact) => Row(
        children: [
          Tooltip(
            message: 'Abrir perfil',
            child: InkWell(
              onTap: MainShellTabController.navigateToProfileTab,
              customBorder: const CircleBorder(),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: HeaderBusinessLogo(
                  path: profile.logoStoragePath,
                  size: 38,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: B2bHeaderTitle(
              title: Text(
                businessName == null || businessName.isEmpty
                    ? 'Mi negocio'
                    : businessName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  height: 1.12,
                ),
              ),
              subtitle: compact ||
                      MediaQuery.textScalerOf(context).scale(12) > 18
                  ? null
                  : const Text(
                      'Mayorista',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Color(0xFFE5EFFF), fontSize: 12),
                    ),
              showSignatureWithSubtitle: true,
            ),
          ),
        ],
      ),
      searchAction: search == null
          ? null
          : _toolbarButton(
              label: searchActionLabel,
              icon: LucideGlyph.search,
              onPressed: onSearch,
            ),
      actions: [
        const BcvRateBadge(
          key: ValueKey('importer-header-bcv'),
          alwaysVisible: true,
          iconColor: Colors.white,
          size: Size.square(44),
        ),
        if (onMessagesTap case final openMessages?)
          _toolbarButton(
            key: const ValueKey('importer-header-messages'),
            label: 'Chats',
            icon: LucideGlyph.messageCircle,
            count: unreadMessages,
            onPressed: openMessages,
          ),
        if (onNotificationTap case final openNotifications?)
          ImporterTourAnchor(
            target: ImporterTourTarget.notifications,
            advanceOnTap: false,
            child: _toolbarButton(
              key: const ValueKey('importer-header-notifications'),
              label: 'Notificaciones',
              icon: LucideGlyph.bell,
              count: unreadNotifications,
              onPressed: openNotifications,
            ),
          ),
      ],
      search: search,
    );
  }

  Widget _toolbarButton({
    Key? key,
    required String label,
    required LucideGlyph icon,
    required VoidCallback? onPressed,
    int count = 0,
  }) =>
      HeaderIconButton(
        key: key,
        icon: Icons.circle_outlined,
        iconWidget: LucideIcon(icon, size: 21, color: Colors.white),
        tooltip: count > 0 ? '$label, $count sin leer' : label,
        count: count,
        badgeColor: const Color(0xFF9B3026),
        onPressed: onPressed,
        iconColor: Colors.white,
        size: const Size.square(44),
      );
}
