import 'package:flutter/material.dart';

import 'lucide_icon.dart';
import 'aliado_header_metrics.dart';

class AliadoHeaderSearch extends StatelessWidget {
  const AliadoHeaderSearch({
    super.key,
    required TextEditingController this.controller,
    required this.hint,
    required this.onSearch,
    this.onFilters,
    this.filterButtonBuilder,
    this.autofocus = false,
    this.focusNode,
    this.onClear,
    this.onChanged,
    this.filterCount = 0,
    this.searchLabel = 'Buscar en el catálogo',
    this.filterLabel = 'Filtros del catálogo',
  }) : _opensSearchRoute = false;

  const AliadoHeaderSearch.launcher({
    super.key,
    required this.hint,
    required this.onSearch,
    required this.searchLabel,
  })  : controller = null,
        onFilters = null,
        filterButtonBuilder = null,
        autofocus = false,
        focusNode = null,
        onClear = null,
        onChanged = null,
        filterCount = 0,
        filterLabel = 'Filtros',
        _opensSearchRoute = true;

  final TextEditingController? controller;
  final bool _opensSearchRoute;
  final String hint;
  final VoidCallback onSearch;
  final VoidCallback? onFilters;
  final Widget Function(Widget button)? filterButtonBuilder;
  final bool autofocus;
  final FocusNode? focusNode;
  final VoidCallback? onClear;
  final ValueChanged<String>? onChanged;
  final int filterCount;
  final String searchLabel;
  final String filterLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final muted =
        dark ? theme.colorScheme.onSurfaceVariant : const Color(0xFF64748B);
    final fieldHeight = AliadoHeaderMetrics.searchFieldHeight(context);

    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(fieldHeight / 2),
      borderSide: BorderSide.none,
    );
    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      readOnly: _opensSearchRoute,
      canRequestFocus: !_opensSearchRoute,
      onTap: _opensSearchRoute ? onSearch : null,
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      onSubmitted: (_) => onSearch(),
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: muted, fontSize: 14),
        // The decoration sizes its visible surface from the input and icons.
        // Use the leading icon to give it the same height with or without actions.
        prefixIconConstraints:
            BoxConstraints(minWidth: 48, minHeight: fieldHeight),
        prefixIcon: IconButton(
          tooltip: searchLabel,
          onPressed: onSearch,
          icon: LucideIcon(LucideGlyph.search, size: 19, color: muted),
        ),
        suffixIcon: _searchActions(muted),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 9),
        filled: true,
        fillColor: dark ? theme.colorScheme.surface : Colors.white,
        border: outline,
        enabledBorder: outline,
        focusedBorder: outline.copyWith(
          borderSide: BorderSide(color: theme.colorScheme.primary),
        ),
      ),
    );
    return Padding(
      padding: AliadoHeaderMetrics.searchPadding,
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: double.infinity,
          height: fieldHeight,
          child: field,
        ),
      ),
    );
  }

  Widget? _searchActions(Color muted) {
    final filterButton = onFilters == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(right: 4),
            child: IconButton(
              tooltip: filterCount == 0
                  ? filterLabel
                  : '$filterLabel ($filterCount activos)',
              onPressed: onFilters,
              style: IconButton.styleFrom(
                minimumSize: const Size.square(44),
                padding: EdgeInsets.zero,
                foregroundColor: const Color(0xFF245DE6),
              ),
              icon: Badge(
                isLabelVisible: filterCount > 0,
                label: Text('$filterCount'),
                child: const SizedBox.square(
                  dimension: 32,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(0xFF245DE6),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: LucideIcon(LucideGlyph.slidersHorizontal,
                          size: 17, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          );
    final filters = filterButton == null
        ? null
        : filterButtonBuilder?.call(filterButton) ?? filterButton;
    final clear = onClear;
    if (clear == null) return filters;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller!,
      child: filters,
      builder: (context, value, child) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value.text.isNotEmpty)
            IconButton(
              tooltip: 'Borrar búsqueda',
              onPressed: clear,
              icon: LucideIcon(LucideGlyph.close, size: 17, color: muted),
            ),
          if (child != null) child,
        ],
      ),
    );
  }
}
