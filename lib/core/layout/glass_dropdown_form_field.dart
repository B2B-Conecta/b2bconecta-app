import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

import 'glass_popup_menu.dart';

/// Form selector with the same anchored popup as contextual actions.
class GlassDropdownFormField<T> extends FormField<T> {
  GlassDropdownFormField({
    super.key,
    required T? value,
    required this.items,
    required this.onChanged,
    this.decoration = const InputDecoration(),
    this.selectedItemBuilder,
    this.hint,
    this.isExpanded = false,
    super.validator,
    super.onSaved,
    super.autovalidateMode,
  }) : super(
          initialValue: value,
          enabled: onChanged != null && items.isNotEmpty,
          builder: (field) => (field as _GlassDropdownFormFieldState<T>)
              .buildSelector(field.context),
        );

  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final InputDecoration decoration;
  final DropdownButtonBuilder? selectedItemBuilder;
  final Widget? hint;
  final bool isExpanded;

  @override
  FormFieldState<T> createState() => _GlassDropdownFormFieldState<T>();
}

class _GlassDropdownFormFieldState<T> extends FormFieldState<T> {
  @override
  GlassDropdownFormField<T> get widget =>
      super.widget as GlassDropdownFormField<T>;

  @override
  void didUpdateWidget(covariant GlassDropdownFormField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialValue != oldWidget.initialValue) {
      setValue(widget.initialValue);
    }
  }

  @override
  void didChange(T? value) {
    super.didChange(value);
    widget.onChanged?.call(value);
  }

  @override
  void reset() {
    super.reset();
    widget.onChanged?.call(value);
  }

  Widget buildSelector(BuildContext context) {
    final items = widget.items;
    final index = items.indexWhere((item) => item.value == value);
    final decoration = widget.decoration.applyDefaults(
      Theme.of(context).inputDecorationTheme,
    );
    final selected = index < 0 ? null : items[index];
    final label = selected == null
        ? widget.hint
        : widget.selectedItemBuilder?.call(context)[index] ?? selected.child;
    final theme = B2BThemeExtension.of(context);

    return Focus(
      canRequestFocus: false,
      child: Builder(
        builder: (context) => LayoutBuilder(
          builder: (context, bounds) =>
              GlassPopupMenuButton<DropdownMenuItem<T>>(
            tooltip: decoration.labelText ?? decoration.hintText,
            enabled: widget.enabled,
            initialValue: selected,
            constraints: bounds.hasBoundedWidth
                ? BoxConstraints.tightFor(width: bounds.maxWidth)
                : null,
            onSelected: (item) {
              if (widget.items.any(
                (option) => option.enabled && option.value == item.value,
              )) {
                didChange(item.value);
              }
            },
            itemBuilder: (_) => [
              for (final item in items)
                CheckedPopupMenuItem<DropdownMenuItem<T>>(
                  value: item,
                  enabled: item.enabled,
                  checked: item == selected,
                  onTap: item.onTap,
                  child: item.child,
                ),
            ],
            child: InputDecorator(
              decoration: decoration.copyWith(
                enabled: widget.enabled,
                errorText: errorText,
              ),
              isEmpty: label == null,
              isFocused: Focus.of(context).hasFocus,
              child: Row(
                mainAxisSize:
                    widget.isExpanded ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  Flexible(child: label ?? const SizedBox.shrink()),
                  const SizedBox(width: 8),
                  LucideIcon(
                    LucideGlyph.chevronDown,
                    size: 17,
                    color:
                        widget.enabled ? theme.textSecondary : theme.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
