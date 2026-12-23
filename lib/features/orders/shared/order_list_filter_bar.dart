import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'order_list_colors.dart';

/// Opción de chip para filtrar por `transaction_requests.status`.
class OrderStatusFilterOption {
  const OrderStatusFilterOption({
    required this.status,
    required this.label,
  });

  final String status;
  final String label;
}

/// Barra de búsqueda y chips de estado (scroll horizontal).
class OrderListFilterBar extends StatefulWidget {
  const OrderListFilterBar({
    super.key,
    required this.searchController,
    required this.onSearchChanged,
    this.hintText = 'Buscar por producto, SKU o empresa',
    this.statusOptions,
    this.selectedStatus,
    this.onStatusChanged,
    this.morosoOnly = false,
    this.onMorosoOnlyChanged,
    this.onFilters,
    this.activeFilterCount = 0,
    this.filterButtonLabel = 'Filtros',
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 8),
    this.softStyle = false,
    this.searchFillColor,
    this.inlineTools,
  });

  final Widget? inlineTools;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final String hintText;
  final List<OrderStatusFilterOption>? statusOptions;
  final String? selectedStatus;
  final ValueChanged<String?>? onStatusChanged;
  final bool morosoOnly;
  final ValueChanged<bool>? onMorosoOnlyChanged;
  final VoidCallback? onFilters;
  final int activeFilterCount;

  /// Texto del botón (p. ej. «Filtrar» en móvil).
  final String filterButtonLabel;
  final EdgeInsetsGeometry padding;
  final bool softStyle;
  final Color? searchFillColor;

  @override
  State<OrderListFilterBar> createState() => _OrderListFilterBarState();
}

class _OrderListFilterBarState extends State<OrderListFilterBar> {
  @override
  void initState() {
    super.initState();
    widget.searchController.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant OrderListFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchController != widget.searchController) {
      oldWidget.searchController.removeListener(_onText);
      widget.searchController.addListener(_onText);
    }
  }

  @override
  void dispose() {
    widget.searchController.removeListener(_onText);
    super.dispose();
  }

  void _onText() => setState(() {});

  bool get _hasStatusFilter =>
      widget.statusOptions != null &&
      widget.statusOptions!.isNotEmpty &&
      widget.onStatusChanged != null;

  bool get _hasMorosoFilter => widget.onMorosoOnlyChanged != null;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(builder: (context, constraints) {
            final colors = OrderListColors.of(context);
            final search = TextField(
              controller: widget.searchController,
              onChanged: widget.onSearchChanged,
              textInputAction: TextInputAction.search,
              style: TextStyle(color: AppColors.textPrimary),
              cursorColor: AppColors.brandAccent,
              decoration: InputDecoration(
                hintText: widget.hintText,
                hintStyle: widget.softStyle
                    ? TextStyle(color: colors.secondary, fontSize: 14)
                    : AppColors.hintStyle,
                prefixIcon: MaterialLucideIcon(Icons.search,
                    color: AppColors.textSecondary),
                suffixIcon: widget.searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const MaterialLucideIcon(Icons.clear, size: 20),
                        color: AppColors.textSecondary,
                        onPressed: () {
                          widget.searchController.clear();
                          widget.onSearchChanged('');
                        },
                      )
                    : null,
                filled: true,
                fillColor: widget.inlineTools != null
                    ? colors.surface
                    : widget.searchFillColor ??
                        (widget.softStyle ? colors.soft : AppColors.fieldFill),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                      color: widget.softStyle
                          ? colors.border
                          : AppColors.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                      color: widget.softStyle
                          ? colors.border
                          : AppColors.borderSubtle),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                      color: AppColors.brandAccent, width: 1.2),
                ),
                isDense: true,
              ),
            );
            if (widget.onFilters == null) return search;
            final filters = OutlinedButton.icon(
              onPressed: widget.onFilters,
              icon: const MaterialLucideIcon(Icons.tune_rounded, size: 18),
              label: Text(widget.activeFilterCount > 0
                  ? '${widget.filterButtonLabel} (${widget.activeFilterCount})'
                  : widget.filterButtonLabel),
              style: OutlinedButton.styleFrom(
                  foregroundColor: widget.softStyle ? colors.accent : null,
                  side: widget.softStyle
                      ? BorderSide(color: colors.border)
                      : null,
                  shape: widget.softStyle
                      ? RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12))
                      : null,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 10)),
            );
            if (widget.inlineTools case final tools?) {
              if (constraints.maxWidth < 960 ||
                  MediaQuery.textScalerOf(context).scale(14) > 16) {
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      search,
                      const SizedBox(height: 8),
                      Wrap(
                          spacing: 8, runSpacing: 8, children: [tools, filters])
                    ]);
              }
              return Row(children: [
                Expanded(child: search),
                const SizedBox(width: 10),
                tools,
                const SizedBox(width: 8),
                filters
              ]);
            }
            if (constraints.maxWidth < 320 ||
                MediaQuery.textScalerOf(context).scale(14) > 19) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    search,
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: filters),
                  ]);
            }
            return Row(children: [
              Expanded(child: search),
              const SizedBox(width: 8),
              filters
            ]);
          }),
          if (_hasStatusFilter || _hasMorosoFilter) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (_hasStatusFilter) ...[
                    FilterChip(
                      label: const Text('Todos'),
                      selected: widget.selectedStatus == null,
                      onSelected: (_) => widget.onStatusChanged!(null),
                      visualDensity: VisualDensity.compact,
                      selectedColor: AppColors.brandBlueContainer,
                      checkmarkColor: AppColors.brandAccent,
                      labelStyle: TextStyle(color: AppColors.textPrimary),
                      side: BorderSide(color: AppColors.borderSubtle),
                      backgroundColor: AppColors.fieldFill,
                    ),
                    const SizedBox(width: 6),
                    ...widget.statusOptions!.map(
                      (o) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          label: Text(o.label,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textPrimary,
                              )),
                          selected: widget.selectedStatus == o.status,
                          onSelected: (_) => widget.onStatusChanged!(o.status),
                          visualDensity: VisualDensity.compact,
                          selectedColor: AppColors.brandBlueContainer,
                          checkmarkColor: AppColors.brandAccent,
                          side: BorderSide(color: AppColors.borderSubtle),
                          backgroundColor: AppColors.fieldFill,
                        ),
                      ),
                    ),
                  ],
                  if (_hasMorosoFilter) ...[
                    if (_hasStatusFilter) const SizedBox(width: 6),
                    FilterChip(
                      label: Text(
                        'Pago pendiente',
                        style: TextStyle(color: AppColors.textPrimary),
                      ),
                      selected: widget.morosoOnly,
                      onSelected: (v) => widget.onMorosoOnlyChanged!(v),
                      visualDensity: VisualDensity.compact,
                      selectedColor: Colors.red.withOpacity(0.25),
                      checkmarkColor: Colors.red.shade300,
                      side: BorderSide(color: AppColors.borderSubtle),
                      backgroundColor: AppColors.fieldFill,
                      avatar: MaterialLucideIcon(
                        Icons.warning_amber_rounded,
                        size: 16,
                        color: widget.morosoOnly
                            ? Colors.red.shade300
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
