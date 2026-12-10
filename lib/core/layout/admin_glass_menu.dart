import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/ios_chrome.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'app_breakpoints.dart';

const double anchoredMenuScreenInset = 12;

class AdminGlassMenu extends StatelessWidget {
  const AdminGlassMenu({
    super.key,
    required this.menuChildren,
    required this.builder,
    this.alignment = AlignmentDirectional.bottomStart,
    this.maxContentHeight,
  });

  final List<Widget> menuChildren;
  final MenuAnchorChildBuilder builder;
  final AlignmentGeometry alignment;
  final double? maxContentHeight;

  static Widget icon({
    required String tooltip,
    required Widget icon,
    required List<Widget> menuChildren,
    bool enabled = true,
  }) =>
      AdminGlassMenu(
        alignment: AlignmentDirectional.bottomEnd,
        menuChildren: menuChildren,
        builder: (_, controller, __) => IconButton(
          tooltip: tooltip,
          icon: icon,
          onPressed: enabled ? controller.open : null,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      alignmentOffset: const Offset(0, 5),
      style: MenuStyle(
        alignment: alignment,
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: anchoredMenuScreenInset),
        ),
      ),
      menuChildren: [
        GlassMenuSurface(
          alignment: alignment,
          child: maxContentHeight == null
              ? _menuContent()
              : ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxContentHeight!),
                  child: SingleChildScrollView(
                    primary: false,
                    child: _menuContent(),
                  ),
                ),
        ),
      ],
      builder: builder,
    );
  }

  Widget _menuContent() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: menuChildren,
      );
}

/// Shared appearance and entrance for anchored menus across the app.
class GlassMenuSurface extends StatelessWidget {
  const GlassMenuSurface({
    super.key,
    required this.child,
    required this.alignment,
  });

  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(12);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 170),
      curve: Curves.easeOutCubic,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: child,
      ),
      builder: (_, progress, child) => Transform.translate(
        offset: Offset(0, -4 * (1 - progress)),
        child: Transform.scale(
          scale: .97 + .03 * progress,
          alignment:
              Alignment(alignment.resolve(Directionality.of(context)).x, -1),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: theme.textPrimary.withOpacity(.12 * progress),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: IosGlass(
              tint: theme.dialogSurface
                  .withOpacity(highContrast ? 1 : .48 + .26 * progress),
              border: theme.borderStrong,
              radius: radius,
              blur: !highContrast,
              child: Opacity(opacity: progress, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class AdminGlassSelect<T> extends StatelessWidget {
  const AdminGlassSelect({
    super.key,
    required this.value,
    required this.decoration,
    required this.items,
    required this.onChanged,
    this.isExpanded = true,
    this.maxMenuHeight,
  });

  final T? value;
  final InputDecoration decoration;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final bool isExpanded;
  final double? maxMenuHeight;

  @override
  Widget build(BuildContext context) {
    if (!AppBreakpoints.usesMobileShell(context)) {
      return DropdownButtonFormField<T>(
        value: value,
        decoration: decoration,
        items: items,
        onChanged: onChanged,
        isExpanded: isExpanded,
      );
    }
    final theme = B2BThemeExtension.of(context);
    final selected = items.where((item) => item.value == value).firstOrNull;
    final enabled = onChanged != null && items.isNotEmpty;
    return AdminGlassMenu(
      maxContentHeight: maxMenuHeight,
      menuChildren: [
        for (final item in items)
          Semantics(
            selected: item == selected,
            child: MenuItemButton(
              leadingIcon: SizedBox(
                width: 17,
                child: item == selected
                    ? LucideIcon(LucideGlyph.check,
                        size: 17, color: theme.brand)
                    : null,
              ),
              onPressed:
                  item.enabled ? () => onChanged?.call(item.value) : null,
              child: item.child,
            ),
          ),
      ],
      builder: (_, controller, __) => Semantics(
        button: true,
        child: InkWell(
          onTap: enabled ? controller.open : null,
          borderRadius: BorderRadius.circular(10),
          child: InputDecorator(
            decoration: decoration.copyWith(
              enabled: enabled,
              filled: true,
              fillColor: theme.surfaceCard,
            ),
            isEmpty: selected == null,
            child: Row(
              children: [
                Expanded(child: selected?.child ?? const SizedBox.shrink()),
                const SizedBox(width: 8),
                LucideIcon(LucideGlyph.chevronDown,
                    size: 17, color: theme.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
