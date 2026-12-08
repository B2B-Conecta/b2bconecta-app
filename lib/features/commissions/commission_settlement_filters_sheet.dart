import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/layout/adaptive_admin_sheet.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';

import 'commission_settlement_filter_utils.dart';
import 'commission_settlement_list_filter_bar.dart';

class CommissionSettlementFiltersSheet extends StatefulWidget {
  const CommissionSettlementFiltersSheet({
    super.key,
    required this.initial,
    required this.importadorOptions,
  });

  final CommissionSettlementFilters initial;
  final List<CommissionSettlementImporterOption> importadorOptions;

  static Future<CommissionSettlementFilters?> show(
    BuildContext context, {
    required CommissionSettlementFilters initial,
    required List<CommissionSettlementImporterOption> importadorOptions,
  }) async {
    return showAdaptiveAdminSheet<CommissionSettlementFilters>(
      context: context,
      builder: (ctx, _) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: CommissionSettlementFiltersSheet(
              initial: initial,
              importadorOptions: importadorOptions,
            ),
          ),
        ),
      ),
    );
  }

  @override
  State<CommissionSettlementFiltersSheet> createState() =>
      _CommissionSettlementFiltersSheetState();
}

class _CommissionSettlementFiltersSheetState
    extends State<CommissionSettlementFiltersSheet> {
  late CommissionSettlementFilters _draft;
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
    _searchController = TextEditingController(text: widget.initial.searchQuery);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AdminMobileSheetTitle(
            'Filtros de cortes',
            horizontalPadding: 0,
            onClose: () => Navigator.pop(context),
          ),
          const SizedBox(height: 12),
          CommissionSettlementListFilterBar(
            searchController: _searchController,
            filters: _draft,
            importadorOptions: widget.importadorOptions,
            onFiltersChanged: (f) => setState(() => _draft = f),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Flexible(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context, null),
                  child: const Text('Cancelar', textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, _draft),
                  child: const Text('Aplicar filtros',
                      textAlign: TextAlign.center),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
