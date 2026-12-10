import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

/// Cabecera de pestañas de Perfil en escritorio: icono, etiqueta e indicador inferior.
class ProfileDesktopTabHeader extends StatelessWidget {
  const ProfileDesktopTabHeader({
    super.key,
    required this.controller,
    required this.tabs,
  });

  final TabController controller;
  final List<({String label, LucideGlyph icon})> tabs;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: theme.borderSubtle),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < tabs.length; i++)
                  _ProfileDesktopTab(
                    label: tabs[i].label,
                    icon: tabs[i].icon,
                    selected: controller.index == i,
                    onTap: () {
                      if (controller.index == i) return;
                      controller.animateTo(
                        i,
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ProfileDesktopTab extends StatelessWidget {
  const _ProfileDesktopTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final LucideGlyph icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final color = selected ? theme.brand : theme.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        hoverColor: theme.brand.withOpacity(0.06),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? theme.brand : theme.brand.withOpacity(0),
                  width: 2,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LucideIcon(icon, size: 16, color: color),
                const SizedBox(width: 8),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: color,
                  ),
                  child: Text(label),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
