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
/// En Web angosto permite desplazarse sin recortar etiquetas ni acciones.
class OrderWebSectionBar<T> extends StatefulWidget {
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
  State<OrderWebSectionBar<T>> createState() => _OrderWebSectionBarState<T>();
}

class _OrderWebSectionBarState<T> extends State<OrderWebSectionBar<T>> {
  final Map<T, GlobalKey> _tabKeys = {};

  GlobalKey _keyFor(T section) =>
      _tabKeys.putIfAbsent(section, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _ensureSelectedVisible();
  }

  @override
  void didUpdateWidget(covariant OrderWebSectionBar<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected) {
      _ensureSelectedVisible();
    }
  }

  void _ensureSelectedVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _keyFor(widget.selected).currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: 0.25,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: SingleChildScrollView(
        key: widget.scrollViewKey,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.items.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              _OrderWebSectionBookmarkPill<T>(
                key: _keyFor(widget.items[i].section),
                meta: widget.items[i],
                selected: widget.items[i].section == widget.selected,
                itemKeyPrefix: widget.itemKeyPrefix,
                onTap: () => widget.onSelected(widget.items[i].section),
              ),
            ],
          ],
        ),
      ),
    );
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
    final bg = selected ? theme.brandContainer : theme.surfaceSubtle;
    final border = selected ? theme.brand : theme.borderSubtle;
    final fg = selected ? theme.brand : theme.textSecondary;
    final textColor = selected ? theme.textPrimary : theme.textSecondary;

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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: border,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LucideIcon(meta.icon, size: 15, color: fg),
                const SizedBox(width: 6),
                Text(
                  meta.label,
                  softWrap: false,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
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
