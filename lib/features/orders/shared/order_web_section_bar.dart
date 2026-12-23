import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

/// Metadatos de un marcador del detalle de pedido en Web.
class OrderWebSectionMeta<T> {
  const OrderWebSectionMeta({
    required this.section,
    required this.label,
    required this.icon,
    this.badge,
  });

  final T section;
  final String label;
  final LucideGlyph icon;
  final String? badge;
}

/// Barra horizontal de marcadores (carpeta) para el detalle de pedido en Web.
/// Con poco ancho las pestañas se distribuyen en varias filas.
class OrderWebSectionBar<T> extends StatelessWidget {
  const OrderWebSectionBar({
    super.key,
    required this.selected,
    required this.items,
    required this.onSelected,
    this.scrollViewKey,
    this.itemKeyPrefix = 'order-web-tab',
  });

  final T selected;
  final List<OrderWebSectionMeta<T>> items;
  final ValueChanged<T> onSelected;
  final Key? scrollViewKey;
  final String itemKeyPrefix;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.borderSubtle)),
          ),
          child:
              Wrap(key: scrollViewKey, spacing: 16, runSpacing: 6, children: [
            for (final item in items)
              _OrderWebSectionBookmarkPill<T>(
                  key: ValueKey(item.section),
                  meta: item,
                  selected: item.section == selected,
                  itemKeyPrefix: itemKeyPrefix,
                  onTap: () => onSelected(item.section)),
          ]),
        ));
  }
}

class _OrderWebSectionBookmarkPill<T> extends StatelessWidget {
  const _OrderWebSectionBookmarkPill({
    super.key,
    required this.meta,
    required this.selected,
    required this.itemKeyPrefix,
    required this.onTap,
  });

  final OrderWebSectionMeta<T> meta;
  final bool selected;
  final String itemKeyPrefix;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final fg = selected ? theme.brand : theme.textSecondary;
    final textColor = fg;

    return Semantics(
      button: true,
      selected: selected,
      label: meta.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('$itemKeyPrefix-${meta.section}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(9),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: BoxDecoration(
                border: Border(
                    bottom: BorderSide(
                        color: selected ? theme.brand : Colors.transparent,
                        width: 3))),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LucideIcon(meta.icon, size: 17, color: fg),
                const SizedBox(width: 8),
                Text(
                  meta.label,
                  softWrap: false,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: textColor,
                  ),
                ),
                if (meta.badge != null && meta.badge!.trim().isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? theme.brand.withOpacity(0.14)
                          : theme.surfaceCard,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: selected
                            ? theme.brand.withOpacity(0.35)
                            : theme.borderSubtle,
                      ),
                    ),
                    child: Text(
                      meta.badge!,
                      softWrap: false,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: selected ? theme.brand : theme.textMuted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
