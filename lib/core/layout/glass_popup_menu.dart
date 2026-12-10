import 'package:flutter/material.dart';

import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

import 'admin_glass_menu.dart'
    show GlassMenuSurface, anchoredMenuScreenInset;

// Flutter's popup route already leaves 8 logical pixels at the screen edge.
const _popupMenuPadding =
    EdgeInsets.symmetric(horizontal: anchoredMenuScreenInset - 8);

/// Keeps Flutter's anchored popup route, including dismissal and scroll, and
/// paints the same menu surface used in the administrator.
class GlassPopupMenuButton<T> extends StatelessWidget {
  const GlassPopupMenuButton({
    super.key,
    required this.itemBuilder,
    this.initialValue,
    this.onOpened,
    this.onSelected,
    this.tooltip,
    this.padding = const EdgeInsets.all(8),
    this.child,
    this.icon,
    this.offset = const Offset(0, 5),
    this.enabled = true,
    this.constraints,
    this.position = PopupMenuPosition.under,
  });

  final PopupMenuItemBuilder<T> itemBuilder;
  final T? initialValue;
  final VoidCallback? onOpened;
  final PopupMenuItemSelected<T>? onSelected;
  final String? tooltip;
  final EdgeInsetsGeometry padding;
  final Widget? child;
  final Widget? icon;
  final Offset offset;
  final bool enabled;
  final BoxConstraints? constraints;
  final PopupMenuPosition position;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
        itemBuilder: (buttonContext) {
          final items = itemBuilder(buttonContext);
          if (items.isEmpty) return [];
          final box = buttonContext.findRenderObject() as RenderBox?;
          final center = box?.localToGlobal(box.size.center(Offset.zero));
          final opensLeft = center != null &&
              center.dx > MediaQuery.sizeOf(context).width / 2;
          return [
            _GlassPopupEntries(
              items: items,
              initialValue: initialValue,
              alignment: opensLeft ? Alignment.topRight : Alignment.topLeft,
            ),
          ];
        },
        onOpened: onOpened,
        onSelected: onSelected,
        tooltip: tooltip,
        padding: padding,
        icon: child == null
            ? icon ?? const LucideIcon(LucideGlyph.ellipsis, size: 20)
            : null,
        offset: offset,
        enabled: enabled,
        constraints: constraints,
        position: position,
        elevation: 0,
        color: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        menuPadding: _popupMenuPadding,
        popUpAnimationStyle: AnimationStyle.noAnimation,
        child: child,
      );
}

Future<T?> showGlassPopupMenu<T>({
  required BuildContext context,
  required RelativeRect position,
  required List<PopupMenuEntry<T>> items,
}) =>
    showMenu<T>(
      context: context,
      position: position,
      items: [
        _GlassPopupEntries(
          items: items,
          alignment: position.left > position.right
              ? Alignment.topRight
              : Alignment.topLeft,
        ),
      ],
      elevation: 0,
      color: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      menuPadding: _popupMenuPadding,
      popUpAnimationStyle: AnimationStyle.noAnimation,
    );

class _GlassPopupEntries<T> extends PopupMenuEntry<T> {
  const _GlassPopupEntries({
    required this.items,
    required this.alignment,
    this.initialValue,
  });

  final List<PopupMenuEntry<T>> items;
  final Alignment alignment;
  final T? initialValue;

  @override
  double get height => items.fold(8.0, (height, item) => height + item.height);

  // Selection stays on the individual rows. The route anchors to the trigger
  // instead of trying to center the entire glass card as a selected entry.
  @override
  bool represents(T? value) => false;

  @override
  State<_GlassPopupEntries<T>> createState() => _GlassPopupEntriesState<T>();
}

class _GlassPopupEntriesState<T> extends State<_GlassPopupEntries<T>> {
  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return GlassMenuSurface(
      alignment: widget.alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (screen.height * .65).clamp(0, 440).toDouble(),
        ),
        child: SingleChildScrollView(
          primary: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in widget.items)
                if (widget.initialValue != null &&
                    item.represents(widget.initialValue))
                  ColoredBox(
                    color: Theme.of(context).highlightColor,
                    child: item,
                  )
                else
                  item,
            ],
          ),
        ),
      ),
    );
  }
}
