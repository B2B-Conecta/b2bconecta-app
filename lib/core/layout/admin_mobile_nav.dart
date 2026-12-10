import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/aliado_bottom_nav.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_destination.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_nav_badge.dart';
import 'package:motolink_pro_app/core/widgets/confirm_device_sign_out.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

/// Barra móvil del administrador: módulos principales + «Más».
///
/// Por defecto: Inicio · Pedidos · Reportes · Usuarios · Más
/// (Valoraciones, Comisiones, Soporte van al sheet).
class AdminMobileNav extends StatelessWidget {
  const AdminMobileNav({
    super.key,
    required this.currentIndex,
    required this.destinations,
    required this.onSelect,
    this.primaryIndices = const [0, 1, 2, 5],
    this.onOpenAccountMenu,
    this.onSignOut,
    this.navBadges,
    this.resolveNavBadge,
    this.accountSelected = false,
  });

  final int currentIndex;
  final List<ShellDestination> destinations;
  final ValueChanged<int> onSelect;

  /// Índices reales en [destinations] que viven en la barra.
  final List<int> primaryIndices;

  /// Abre Mi cuenta / Ajustes (sin drawer).
  final VoidCallback? onOpenAccountMenu;
  final Future<void> Function()? onSignOut;
  final Listenable? navBadges;
  final ShellNavBadge? Function(Object? key)? resolveNavBadge;
  final bool accountSelected;

  List<int> get _primary {
    return [
      for (final i in primaryIndices)
        if (i >= 0 && i < destinations.length) i,
    ];
  }

  List<int> get _more {
    final primary = _primary.toSet();
    return [
      for (var i = 0; i < destinations.length; i++)
        if (!primary.contains(i)) i,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final moreIdx = _more;
    final selectedIndex = accountSelected || moreIdx.contains(currentIndex)
        ? AliadoBottomNav.adminMoreIndex
        : currentIndex;

    Widget bar() => AliadoBottomNav.admin(
          currentIndex: selectedIndex,
          onTap: (index) => index == AliadoBottomNav.adminMoreIndex
              ? _openMore(context, moreIdx)
              : onSelect(index),
          badgeFor: (index) {
            final badge = index == AliadoBottomNav.adminMoreIndex
                ? _aggregateMoreBadge(moreIdx)
                : resolveNavBadge?.call(destinations[index].badgeKey);
            return badge == null
                ? null
                : ShellNavBadgeView(badge: badge, compact: true);
          },
        );

    if (navBadges == null) return bar();
    return ListenableBuilder(listenable: navBadges!, builder: (_, __) => bar());
  }

  ShellNavBadge? _aggregateMoreBadge(List<int> moreIdx) {
    ShellNavCountBadge? count;
    var dot = false;
    var warn = false;
    for (final i in moreIdx) {
      final b = resolveNavBadge?.call(destinations[i].badgeKey);
      if (b is ShellNavCountBadge && b.visible) {
        count = ShellNavCountBadge((count?.count ?? 0) + b.count);
      } else if (b is ShellNavDotBadge) {
        dot = true;
      } else if (b is ShellNavWarningBadge) {
        warn = true;
      }
    }
    if (count != null && count.visible) return count;
    if (dot) return const ShellNavBadge.dot();
    if (warn) return const ShellNavBadge.warning();
    return null;
  }

  Future<void> _openMore(BuildContext context, List<int> moreIdx) async {
    final theme = B2BThemeExtension.of(context);
    const account = -1;
    const signOut = -2;
    final onSignOut = this.onSignOut;
    final ordered = [...moreIdx]..sort((a, b) {
        const order = ['Soporte', 'Comisiones', 'Valoraciones'];
        return order
            .indexOf(destinations[a].label)
            .compareTo(order.indexOf(destinations[b].label));
      });
    final picked = await showModalBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: theme.dialogSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheet) {
        Widget body() => SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(children: [
                        const Expanded(child: AdminMobileTitle('Más')),
                        IconButton(
                          tooltip: 'Cerrar menú Más',
                          onPressed: () => Navigator.pop(sheet),
                          icon: const LucideIcon(LucideGlyph.close, size: 21),
                        ),
                      ]),
                      if (ordered.isNotEmpty) ...[
                        const _MenuHeading('Gestión'),
                        AdminMobileGroup(children: [
                          for (final index in ordered)
                            _managementRow(sheet, index),
                        ]),
                      ],
                      if (onOpenAccountMenu != null || onSignOut != null) ...[
                        const SizedBox(height: 12),
                        const _MenuHeading('Cuenta'),
                        if (onOpenAccountMenu != null)
                          AdminMobileRow(
                            icon: LucideGlyph.userRound,
                            title: 'Mi cuenta y ajustes',
                            subtitle: 'Perfil y preferencias',
                            onTap: () => Navigator.pop(sheet, account),
                          ),
                        if (onSignOut != null) ...[
                          if (onOpenAccountMenu != null)
                            const SizedBox(height: 8),
                          AdminMobileRow(
                            icon: LucideGlyph.logOut,
                            title: 'Cerrar sesión',
                            danger: true,
                            onTap: () => Navigator.pop(sheet, signOut),
                          ),
                        ],
                      ],
                    ]),
              ),
            );
        final listenable = navBadges;
        return listenable == null
            ? body()
            : ListenableBuilder(
                listenable: listenable, builder: (_, __) => body());
      },
    );
    if (!context.mounted || picked == null) return;
    if (picked == account) {
      onOpenAccountMenu?.call();
    } else if (picked == signOut && onSignOut != null) {
      await confirmDeviceSignOut(context, onSignOut: onSignOut);
    } else {
      onSelect(picked);
    }
  }

  Widget _managementRow(BuildContext sheet, int index) {
    final destination = destinations[index];
    final (icon, subtitle) = switch (destination.label) {
      'Soporte' => (LucideGlyph.headset, 'Reclamos y respuestas'),
      'Comisiones' => (LucideGlyph.badgeDollarSign, 'Cortes y facturas'),
      'Valoraciones' => (LucideGlyph.star, 'Reseñas de pedidos'),
      _ => (
          destination.lucideIcon ?? LucideGlyph.ellipsis,
          destination.subtitle
        ),
    };
    final badge = resolveNavBadge?.call(destination.badgeKey);
    return AdminMobileRow(
      grouped: true,
      icon: icon,
      title: destination.label,
      subtitle: subtitle,
      accessory: badge is ShellNavCountBadge && badge.visible
          ? AdminMobilePill(badge.label, tone: AdminMobilePillTone.warning)
          : ShellNavBadgeView(badge: badge, compact: true),
      onTap: () => Navigator.pop(sheet, index),
    );
  }
}

class _MenuHeading extends StatelessWidget {
  const _MenuHeading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(label,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      );
}
