import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/layout/admin_glass_menu.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';

import 'commission_settlement_document_type.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'commission_settlement_filter_utils.dart';

/// Búsqueda y chips para filtrar cortes de comisión en el panel admin.
class CommissionSettlementListFilterBar extends StatefulWidget {
  const CommissionSettlementListFilterBar({
    super.key,
    required this.searchController,
    required this.filters,
    required this.importadorOptions,
    required this.onFiltersChanged,
  });

  final TextEditingController searchController;
  final CommissionSettlementFilters filters;
  final List<CommissionSettlementImporterOption> importadorOptions;
  final ValueChanged<CommissionSettlementFilters> onFiltersChanged;

  @override
  State<CommissionSettlementListFilterBar> createState() =>
      _CommissionSettlementListFilterBarState();
}

class _CommissionSettlementListFilterBarState
    extends State<CommissionSettlementListFilterBar> {
  @override
  void initState() {
    super.initState();
    widget.searchController.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant CommissionSettlementListFilterBar oldWidget) {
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

  void _patch(
      CommissionSettlementFilters Function(CommissionSettlementFilters f) fn) {
    widget.onFiltersChanged(fn(widget.filters));
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.filters;
    final hasFilters = f.hasActiveFilters;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.searchController,
          onChanged: (v) => _patch((x) => x.copyWithSearch(v)),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Buscar importador, RIF o referencia (ML- o B2B-)',
            hintStyle: AppColors.hintStyle,
            prefixIcon: MaterialLucideIcon(Icons.search,
                color: AppColors.textSecondary),
            suffixIcon: widget.searchController.text.isNotEmpty
                ? IconButton(
                    icon: const MaterialLucideIcon(Icons.clear, size: 20),
                    color: AppColors.textSecondary,
                    onPressed: () {
                      widget.searchController.clear();
                      _patch((x) => x.copyWithSearch(''));
                    },
                  )
                : null,
            filled: true,
            fillColor: AppColors.fieldFill,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.borderSubtle),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.borderSubtle),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide:
                  const BorderSide(color: AppColors.brandBlue, width: 1.2),
            ),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        AdminGlassSelect<String?>(
          value: f.importadorId,
          maxMenuHeight: 245,
          decoration: InputDecoration(
            labelText: 'Importador',
            prefixIcon:
                const MaterialLucideIcon(Icons.storefront_outlined, size: 20),
            filled: true,
            fillColor: AppColors.fieldFill,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.borderSubtle),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.borderSubtle),
            ),
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('Todos los importadores'),
            ),
            ...widget.importadorOptions.map(
              (o) => DropdownMenuItem<String?>(
                value: o.id,
                child: Text(
                  o.businessName,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          onChanged: (v) => _patch((x) => x.copyWithImportadorId(v)),
        ),
        const SizedBox(height: 14),
        const AdminMobileTitle('Estado del corte', fontSize: 13),
        AdminMobileChips<String?>(
          options: const {
            null: 'Todos',
            'borrador': 'Por facturar',
            'emitido': 'Pendiente de pago',
            'pago_revision': 'Pago en revisión',
            'pagado': 'Pagados',
          },
          value: f.status,
          onChanged: (value) => _patch((x) => x.copyWithStatus(value)),
        ),
        const SizedBox(height: 8),
        const AdminMobileTitle('Semana', fontSize: 13),
        AdminMobileChips<CommissionSettlementWeekScope?>(
          options: const {
            null: 'Todas',
            CommissionSettlementWeekScope.current: 'Actual',
            CommissionSettlementWeekScope.previous: 'Anterior',
          },
          value: f.weekScope,
          onChanged: (value) => _patch((x) => x.copyWithWeekScope(value)),
        ),
        const SizedBox(height: 8),
        const AdminMobileTitle('Documento', fontSize: 13),
        AdminMobileChips<CommissionSettlementDocumentType?>(
          options: const {
            null: 'Todos',
            CommissionSettlementDocumentType.fiscalInvoice: 'Factura fiscal',
            CommissionSettlementDocumentType.deliveryNote: 'Nota (NOT)',
          },
          value: f.documentType,
          onChanged: (value) => _patch((x) => x.copyWithDocumentType(value)),
        ),
        if (hasFilters) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                widget.searchController.clear();
                widget.onFiltersChanged(const CommissionSettlementFilters());
              },
              icon: const MaterialLucideIcon(Icons.filter_alt_off, size: 18),
              label: const Text('Limpiar filtros'),
            ),
          ),
        ],
      ],
    );
  }
}

class CommissionSettlementImporterOption {
  const CommissionSettlementImporterOption({
    required this.id,
    required this.businessName,
  });

  final String id;
  final String businessName;
}
