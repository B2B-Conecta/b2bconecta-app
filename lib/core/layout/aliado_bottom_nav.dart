import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

import 'package:motolink_pro_app/app/aliado_shell_tabs.dart';
import 'package:motolink_pro_app/app/importer_shell_tabs.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/ios_chrome.dart';
import 'package:motolink_pro_app/features/dashboard/importer_shell_badges.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';
import 'shell/shell_nav_badge.dart';

/// Barra flotante de los portales. El círculo identifica el destino central.
class AliadoBottomNav extends StatelessWidget {
  const AliadoBottomNav({
    super.key,
    required this.currentIndex,
    this.orderBadges,
    required this.onTap,
  })  : _destinations = _items,
        _ordersBadge = null,
        badgeFor = null;

  const AliadoBottomNav.importer({
    super.key,
    required this.currentIndex,
    required this.onTap,
    Widget? ordersBadge,
  })  : _destinations = _importerItems,
        orderBadges = null,
        _ordersBadge = ordersBadge,
        badgeFor = null;

  const AliadoBottomNav.admin({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.badgeFor,
  })  : _destinations = _adminItems,
        orderBadges = null,
        _ordersBadge = null;

  static const adminMoreIndex = -1;

  final int currentIndex;
  final ImporterShellBadges? orderBadges;
  final ValueChanged<int> onTap;
  final List<_AliadoNavItem> _destinations;
  final Widget? _ordersBadge;
  final Widget? Function(int index)? badgeFor;

  static const _adminItems = <_AliadoNavItem>[
    _AliadoNavItem(
        index: MainShellTabController.adminInicioTabIndex,
        label: 'Inicio',
        icon: LucideGlyph.house),
    _AliadoNavItem(
        index: MainShellTabController.adminPedidosTabIndex,
        label: 'Pedidos',
        icon: LucideGlyph.package),
    _AliadoNavItem(
        index: MainShellTabController.adminReportesTabIndex,
        label: 'Reportes',
        icon: LucideGlyph.barChart3,
        circled: true),
    _AliadoNavItem(
        index: MainShellTabController.adminUsersTabIndex,
        label: 'Usuarios',
        icon: LucideGlyph.users),
    _AliadoNavItem(
        index: adminMoreIndex, label: 'Más', icon: LucideGlyph.ellipsis),
  ];

  static const _items = <_AliadoNavItem>[
    _AliadoNavItem(
      index: AliadoShellTabs.inicio,
      label: 'Inicio',
      icon: LucideGlyph.house,
    ),
    _AliadoNavItem(
      index: AliadoShellTabs.pedidos,
      label: 'Pedidos',
      icon: LucideGlyph.package,
    ),
    _AliadoNavItem(
      index: AliadoShellTabs.catalogo,
      label: 'Catálogo',
      icon: LucideGlyph.layoutGrid,
      circled: true,
    ),
    _AliadoNavItem(
      index: AliadoShellTabs.favoritos,
      label: 'Favoritos',
      icon: LucideGlyph.heart,
    ),
    _AliadoNavItem(
      index: AliadoShellTabs.perfil,
      label: 'Perfil',
      icon: LucideGlyph.userRound,
    ),
  ];

  static const _importerItems = <_AliadoNavItem>[
    _AliadoNavItem(
      index: ImporterShellTabs.inicio,
      label: 'Inicio',
      icon: LucideGlyph.house,
      tourTarget: ImporterTourTarget.navHome,
    ),
    _AliadoNavItem(
      index: ImporterShellTabs.inventario,
      label: 'Inventario',
      icon: LucideGlyph.handTruck,
      tourTarget: ImporterTourTarget.navInventory,
    ),
    _AliadoNavItem(
      index: ImporterShellTabs.pedidos,
      label: 'Pedidos',
      icon: LucideGlyph.package,
      circled: true,
      tourTarget: ImporterTourTarget.navOrders,
    ),
    _AliadoNavItem(
      index: ImporterShellTabs.reputacion,
      label: 'Reputación',
      icon: LucideGlyph.star,
      tourTarget: ImporterTourTarget.navReputation,
    ),
    _AliadoNavItem(
      index: ImporterShellTabs.perfil,
      label: 'Perfil',
      icon: LucideGlyph.userRound,
      tourTarget: ImporterTourTarget.navProfile,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final surface = theme.surfaceElevated;
    final tint = surface.withOpacity(highContrast ? 1 : (dark ? .85 : .78));
    final labelExtra =
        (MediaQuery.textScalerOf(context).scale(11) - 11).clamp(0.0, 20.0);
    final height = 74 + labelExtra * 1.2;
    const radius = BorderRadius.all(Radius.circular(26));
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(10, 0, 10, 7),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
                top: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [
                      BoxShadow(
                        color: theme.textPrimary.withOpacity(0.12),
                        blurRadius: 20,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: IosGlass(
                    radius: radius,
                    tint: tint,
                    border: theme.borderStrong.withOpacity(dark ? 0.55 : 1),
                    child: const SizedBox.expand(),
                  ),
                )),
            Material(
              color: Colors.transparent,
              child: Row(children: [
                for (final item in _destinations)
                  Expanded(
                      child: _AliadoNavButton(
                    item: item,
                    orderBadges: item.index == AliadoShellTabs.pedidos
                        ? orderBadges
                        : null,
                    badge: badgeFor?.call(item.index) ??
                        (item.index == ImporterShellTabs.pedidos
                            ? _ordersBadge
                            : null),
                    selected: currentIndex == item.index,
                    onTap: () => onTap(item.index),
                  )),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _AliadoNavItem {
  const _AliadoNavItem({
    required this.index,
    required this.label,
    required this.icon,
    this.circled = false,
    this.tourTarget,
  });

  final int index;
  final String label;
  final LucideGlyph icon;
  final bool circled;
  final ImporterTourTarget? tourTarget;
}

class _AliadoNavButton extends StatelessWidget {
  const _AliadoNavButton({
    required this.item,
    this.orderBadges,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final _AliadoNavItem item;
  final ImporterShellBadges? orderBadges;
  final bool selected;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = selected
        ? (dark ? AppColors.brandAccent : const Color(0xFF0052FF))
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final badges = orderBadges;
    final icon = item.circled
        ? _CatalogCircle(selected: selected, icon: item.icon)
        : LucideIcon(item.icon, size: 22, color: color);
    final button = Semantics(
        button: true,
        selected: selected,
        child: IosPressable(
          onTap: onTap,
          radius: BorderRadius.circular(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (badge case final badge?)
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    icon,
                    Positioned(top: 0, right: -8, child: badge),
                  ],
                )
              else if (badges == null)
                icon
              else
                ListenableBuilder(
                  listenable: badges,
                  builder: (context, _) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      icon,
                      Positioned(
                        right: -12,
                        top: -7,
                        child: ShellNavBadgeView(
                          badge: badges.badgeFor(ImporterShellBadgeKey.pedidos),
                          compact: true,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 3),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    item.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.2,
                      fontFamily: iosChromeFontFallback.first,
                      fontFamilyFallback: iosChromeFontFallback,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 9),
            ],
          ),
        ));
    final target = item.tourTarget;
    return target == null
        ? button
        : ImporterTourAnchor(
            target: target,
            advanceOnTap: false,
            child: button,
          );
  }
}

class _CatalogCircle extends StatelessWidget {
  const _CatalogCircle({
    required this.selected,
    required this.icon,
  });

  final bool selected;
  final LucideGlyph icon;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? theme.brand : theme.brand.withOpacity(0.92),
        border: Border.all(
          color: theme.surfaceCard,
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: theme.brand.withOpacity(0.28),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Center(
        child: LucideIcon(
          icon,
          size: 21,
          color: theme.surfaceCard,
        ),
      ),
    );
  }
}
