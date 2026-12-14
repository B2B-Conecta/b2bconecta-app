import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/app/theme/theme_controller.dart';

/// Control circular de apariencia.
class ThemeModeBubble extends StatelessWidget {
  const ThemeModeBubble({
    super.key,
    this.compact = false,
    this.iconColor,
  });

  final bool compact;

  /// En cabeceras branded (azul), forzar icono claro.
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final controller = ThemeController.instance;
    final size = compact ? 36.0 : 40.0;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = B2BThemeExtension.of(context);
        final onBrand = Theme.of(context).colorScheme.onPrimary;
        final bubble = Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color:
                iconColor != null ? onBrand.withOpacity(0.14) : theme.inputFill,
            border: Border.all(
              color:
                  iconColor != null ? onBrand.withOpacity(0.28) : theme.border,
              width: 1.2,
            ),
            boxShadow: iconColor != null
                ? null
                : [
                    BoxShadow(
                      color: theme.textPrimary.withOpacity(0.08),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: MaterialLucideIcon(
            controller.currentIcon,
            size: compact ? 18 : 20,
            color: iconColor ?? theme.brand,
          ),
        );

        return IconButton(
          tooltip:
              controller.isDark ? 'Activar modo claro' : 'Activar modo oscuro',
          onPressed: controller.toggle,
          style: IconButton.styleFrom(
            padding: EdgeInsets.zero,
            fixedSize: Size.square(size),
          ),
          icon: bubble,
        );
      },
    );
  }
}
