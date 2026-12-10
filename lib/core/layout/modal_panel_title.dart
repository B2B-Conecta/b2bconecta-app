import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

/// A title and dismissal control that sit on the surface of a sheet or dialog.
class ModalPanelTitle extends StatelessWidget {
  const ModalPanelTitle(
    this.title, {
    super.key,
    required this.onClose,
    this.subtitle,
    this.horizontalPadding = 16,
    this.fontSize = 20,
  });

  final String title;
  final VoidCallback? onClose;
  final String? subtitle;
  final double horizontalPadding;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: horizontalPadding,
        end: horizontalPadding / 2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: fontSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (subtitle case final description?) ...[
                    const SizedBox(height: 3),
                    Text(
                      description,
                      style: TextStyle(
                        color: theme.textSecondary,
                        fontSize: 13,
                        height: 1.3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Cerrar',
            onPressed: onClose,
            color: theme.textSecondary,
            icon: const LucideIcon(LucideGlyph.close, size: 20),
          ),
        ],
      ),
    );
  }
}
