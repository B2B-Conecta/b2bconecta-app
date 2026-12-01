import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

import 'package:motolink_pro_app/app/aliado_shell_tabs.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/ios_chrome.dart';
import 'package:motolink_pro_app/features/dashboard/importer_shell_badges.dart';
import 'shell/shell_nav_badge.dart';

/// Barra de la tienda minorista. El centro es Catálogo, con círculo resaltado.
class AliadoBottomNav extends StatelessWidget {
  const AliadoBottomNav({
    super.key,
    required this.currentIndex,
    this.orderBadges,
    required this.onTap,
  });

  final int currentIndex;
  final ImporterShellBadges? orderBadges;
  final ValueChanged<int> onTap;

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
                for (final item in _items)
                  Expanded(
                      child: _AliadoNavButton(
                    item: item,
                    orderBadges: item.index == AliadoShellTabs.pedidos ? orderBadges : null,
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
  });

  final int index;
  final String label;
  final LucideGlyph icon;
  final bool circled;
}

class _AliadoNavButton extends StatelessWidget {
  const _AliadoNavButton({
    required this.item,
    this.orderBadges,
    required this.selected,
    required this.onTap,
  });

  final _AliadoNavItem item;
  final ImporterShellBadges? orderBadges;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = selected
        ? (dark ? AppColors.brandAccent : const Color(0xFF0052FF))
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final icon = item.icon;
    final orderIcon = LucideIcon(icon, size: 22, color: color);
    final badges = orderBadges;
    return Semantics(
        button: true,
        selected: selected,
        child: IosPressable(
          onTap: onTap,
          radius: BorderRadius.circular(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (item.circled)
                _CatalogCircle(
                  selected: selected,
                  icon: icon,
                )
              else if (badges == null)
                orderIcon
              else
                ListenableBuilder(
                  listenable: badges,
                  builder: (context, _) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      orderIcon,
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
