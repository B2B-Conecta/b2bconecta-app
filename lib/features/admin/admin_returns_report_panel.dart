import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/b2b_data_table_shell.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/admin_list_skeleton.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/features/orders/shared/order_return_rules.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'admin_mobile_reports_widgets.dart';

/// Lectura de devoluciones: frecuencia por importador y saldo vigente.
class AdminReturnsReportPanel extends StatefulWidget {
  const AdminReturnsReportPanel({super.key, this.mobile = false});

  final bool mobile;

  @override
  State<AdminReturnsReportPanel> createState() =>
      _AdminReturnsReportPanelState();
}

class _AdminReturnsReportPanelState extends State<AdminReturnsReportPanel> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _importers = const [];
  List<Map<String, dynamic>> _casos = const [];
  bool _openOnly = false;
  int _recentDays = 30;

  @override
  void initState() {
    super.initState();
    MainShellTabController.registerAdminReturnsOpenOnlyDeepLink(
      _applyPendingOpenOnly,
    );
    _applyPendingOpenOnly();
    _load();
  }

  @override
  void dispose() {
    MainShellTabController.registerAdminReturnsOpenOnlyDeepLink(null);
    super.dispose();
  }

  void _applyPendingOpenOnly() {
    if (!MainShellTabController.consumePendingReturnsOpenOnly()) return;
    if (!mounted) {
      _openOnly = true;
      return;
    }
    setState(() => _openOnly = true);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await OrdersService.fetchAdminPostventaResumen();
      if (!mounted) return;
      setState(() {
        _importers = _maps(data['importers']);
        _casos = _maps(data['casos']);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'No se pudo cargar el reporte de devoluciones.';
      });
    }
  }

  List<Map<String, dynamic>> _maps(dynamic raw) {
    if (raw is! List) return const [];
    return raw.whereType<Map>().map(Map<String, dynamic>.from).toList();
  }

  double _num(dynamic raw) => double.tryParse(raw?.toString() ?? '') ?? 0;

  int _int(dynamic raw) => int.tryParse(raw?.toString() ?? '') ?? 0;

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const AdminListSkeleton(
        showHeader: true,
        padding: EdgeInsets.fromLTRB(16, 12, 16, 24),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              TextButton(onPressed: _load, child: const Text('Reintentar')),
            ],
          ),
        ),
      );
    }

    final totalCasos = _importers.fold<int>(
      0,
      (sum, row) => sum + _int(row['devoluciones']),
    );
    final abiertas = _importers.fold<int>(
      0,
      (sum, row) => sum + _int(row['abiertas']),
    );
    final saldo = _importers.fold<double>(
      0,
      (sum, row) => sum + _num(row['saldo_vigente']),
    );
    final visibleImporters = _openOnly
        ? _importers.where((row) => _int(row['abiertas']) > 0).toList()
        : _importers;
    final visibleCasos = _openOnly
        ? _casos.where((row) => row['status']?.toString() == 'abierta').toList()
        : _casos;

    final theme = B2BThemeExtension.of(context);
    if (widget.mobile) {
      return _buildMobile(
        context,
        totalCasos: totalCasos,
        abiertas: abiertas,
        saldo: saldo,
        importers: visibleImporters,
        cases: visibleCasos,
      );
    }

    Widget sectionTitle(String text) => Text(
          text,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 15,
            color: theme.textPrimary,
          ),
        );

    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverList.list(
              children: [
                Text(
                  'Devoluciones',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Lectura para mediación y postventa. La decisión sigue en el importador.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: theme.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    B2bDataTableFilterPill(
                      label: abiertas > 0
                          ? 'En revisión ($abiertas)'
                          : 'En revisión',
                      selected: _openOnly,
                      onTap: () => setState(() => _openOnly = !_openOnly),
                    ),
                    if (_openOnly)
                      TextButton(
                        onPressed: () => setState(() => _openOnly = false),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          'Limpiar',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: theme.brand,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _Stat(
                        theme: theme,
                        label: 'Casos',
                        value: '$totalCasos',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Stat(
                        theme: theme,
                        label: 'En revisión',
                        value: '$abiertas',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Stat(
                        theme: theme,
                        label: 'Saldo vigente',
                        value: '${formatRefAmount(saldo)} REF',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                sectionTitle('Por importador'),
                const SizedBox(height: 8),
                if (visibleImporters.isEmpty)
                  Text(
                    _openOnly
                        ? 'Ningún importador con casos en revisión.'
                        : 'Todavía no hay devoluciones.',
                    style: TextStyle(color: theme.textSecondary),
                  ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: visibleImporters.length,
              itemBuilder: (context, i) {
                final row = visibleImporters[i];
                return Padding(
                  key: ValueKey<String>(
                    'ret-imp-${row['importador_id'] ?? i}',
                  ),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ImporterCard(
                    row: row,
                    number: _num,
                    count: _int,
                    raised: true,
                  ),
                );
              },
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            sliver: SliverToBoxAdapter(
              child: sectionTitle('Últimas solicitudes'),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList.builder(
              itemCount: visibleCasos.length,
              itemBuilder: (context, i) {
                final row = visibleCasos[i];
                return Padding(
                  key: ValueKey<String>('ret-caso-${row['id'] ?? i}'),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _CaseCard(row: row, number: _num, raised: true),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openMobileFilters() async {
    final selected = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: AdminReportTitle('Filtros de devoluciones')),
              for (final (value, label) in const [
                (false, 'Todas'),
                (true, 'En revisión')
              ])
                ListTile(
                  title: Text(label),
                  selected: value == _openOnly,
                  trailing: value == _openOnly
                      ? const LucideIcon(LucideGlyph.check, size: 19)
                      : null,
                  onTap: () => Navigator.pop(sheet, value),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected != null && mounted) setState(() => _openOnly = selected);
  }

  void _openImporterSummary(Map<String, dynamic> row) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: _ImporterCard(row: row, number: _num, count: _int),
        ),
      ),
    );
  }

  Widget _buildMobile(
    BuildContext context, {
    required int totalCasos,
    required int abiertas,
    required double saldo,
    required List<Map<String, dynamic>> importers,
    required List<Map<String, dynamic>> cases,
  }) {
    final theme = B2BThemeExtension.of(context);
    final today = DateTime.now();
    final firstDay =
        DateTime(today.year, today.month, today.day - _recentDays + 1);
    final recentCases = _recentDays == 0
        ? cases
        : cases.where((row) {
            final date = DateTime.tryParse(row['created_at']?.toString() ?? '');
            return date != null && !date.toLocal().isBefore(firstDay);
          }).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            sliver: SliverList.list(children: [
              AdminReportToolbar(
                period: AdminMobilePeriodMenu<int>(
                  label: _recentDays == 0
                      ? 'Todas las recientes'
                      : 'Últimos $_recentDays días',
                  options: const {
                    7: 'Últimos 7 días',
                    30: 'Últimos 30 días',
                    90: 'Últimos 90 días',
                    0: 'Todas las recientes',
                  },
                  selected: _recentDays,
                  onSelected: (days) => setState(() => _recentDays = days),
                ),
                filters: AdminReportFilterButton(
                  onPressed: _openMobileFilters,
                  activeCount: _openOnly ? 1 : 0,
                ),
              ),
              const SizedBox(height: 6),
              const AdminReportTitle('Resumen de postventa'),
              const SizedBox(height: 2),
              Text('Histórico',
                  style: TextStyle(fontSize: 12, color: theme.textSecondary)),
              const SizedBox(height: 9),
              AdminReportMetrics([
                (label: 'Casos', value: '$totalCasos', color: null),
                (
                  label: 'En revisión',
                  value: '$abiertas',
                  color: theme.warningFg
                ),
              ], footer: (
                label: 'Saldo vigente',
                value: '${formatRefAmount(saldo)} REF',
                color: theme.successFg
              )),
              const SizedBox(height: 17),
              const AdminReportTitle('Por proveedor'),
              if (importers.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                      _openOnly
                          ? 'Ningún proveedor con casos en revisión.'
                          : 'Todavía no hay devoluciones.',
                      style: TextStyle(color: theme.textSecondary)),
                ),
            ]),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverList.builder(
              itemCount: importers.length,
              itemBuilder: (context, index) {
                final row = importers[index];
                final count = _int(row['devoluciones']);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AdminReportSurface(
                    child: ListTile(
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10),
                      leading: const AdminReportRowIcon(LucideGlyph.store),
                      title: Text(
                          row['importer_name']?.toString() ?? 'Proveedor',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 14)),
                      subtitle: Text('$count ${count == 1 ? 'caso' : 'casos'}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                              color: theme.successBg,
                              borderRadius: BorderRadius.circular(9)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 4),
                            child: Text(
                                '${formatRefAmount(_num(row['saldo_vigente']))} REF',
                                style: TextStyle(
                                    color: theme.successFg,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700)),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const LucideIcon(LucideGlyph.chevronRight, size: 16),
                      ]),
                      onTap: () => _openImporterSummary(row),
                    ),
                  ),
                );
              },
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            sliver: SliverList.list(children: [
              const AdminReportTitle('Últimas solicitudes'),
              if (recentCases.isEmpty)
                Text('No hay solicitudes recientes en este período.',
                    style: TextStyle(color: theme.textSecondary)),
            ]),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
                12, 0, 12, 16 + MediaQuery.paddingOf(context).bottom),
            sliver: SliverList.builder(
              itemCount: recentCases.length,
              itemBuilder: (_, index) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _CaseCard(row: recentCases[index], number: _num),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.theme,
    required this.label,
    required this.value,
  });

  final B2BThemeExtension theme;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
        boxShadow: B2BThemeExtension.cardShadowOf(context),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15,
                color: theme.brand,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: theme.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImporterCard extends StatelessWidget {
  const _ImporterCard({
    required this.row,
    required this.number,
    required this.count,
    this.raised = false,
  });

  final Map<String, dynamic> row;
  final double Function(dynamic) number;
  final int Function(dynamic) count;
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final saldo = number(row['saldo_vigente']);
    final theme = B2BThemeExtension.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
        boxShadow: raised ? B2BThemeExtension.cardShadowOf(context) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row['importer_name']?.toString() ?? 'Importador',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: theme.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${count(row['devoluciones'])} devoluciones · '
              '${count(row['abiertas'])} en revisión · '
              '${count(row['creditos'])} créditos · '
              '${count(row['cambios'])} cambios · '
              '${count(row['rechazadas'])} no aceptadas',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Saldo vigente ${formatRefAmount(saldo)} REF',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: theme.brand,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CaseCard extends StatelessWidget {
  const _CaseCard({required this.row, required this.number, this.raised = false});

  final Map<String, dynamic> row;
  final double Function(dynamic) number;
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final when = DateTime.tryParse(row['created_at']?.toString() ?? '');
    final status = _statusLabel(row['status']?.toString());
    final pref = OrderReturnRules.preferenceLabel(
      row['requested_resolution']?.toString(),
    );
    final shipment = OrderReturnRules.replacementStatusLabel(
      row['replacement_status']?.toString(),
    );
    final note = row['rejection_note']?.toString().trim();
    final credit = number(row['credit_amount']);
    final remaining = row['remaining'];
    final theme = B2BThemeExtension.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
        boxShadow: raised ? B2BThemeExtension.cardShadowOf(context) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${row['aliado_name'] ?? 'Tienda'} · ${row['importer_name'] ?? 'Importador'}',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: theme.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${row['product_name'] ?? 'Producto'} · ${row['affected_qty'] ?? 1} uds',
              style: TextStyle(fontSize: 13, color: theme.textPrimary),
            ),
            if (row['status']?.toString() == 'abierta') ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: theme.warningBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Mediación pendiente',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: theme.warningFg,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              [
                status,
                if (pref.isNotEmpty) 'Prefiere $pref',
                if (when != null) formatEsShortDateTime(when.toLocal()),
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: theme.textSecondary),
            ),
            if (credit > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  remaining == null
                      ? 'Crédito ${formatRefAmount(credit)} REF'
                      : 'Crédito ${formatRefAmount(credit)} REF · vigente ${formatRefAmount(number(remaining))} REF'
                          '${row['erp_reference'] == null ? '' : ' · ${row['erp_reference']}'}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: theme.brand,
                  ),
                ),
              ),
            if (shipment.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Cambio: $shipment',
                  style: TextStyle(fontSize: 12.5, color: theme.textPrimary),
                ),
              ),
            if (note != null && note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  note,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: theme.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _statusLabel(String? status) {
    switch (status) {
      case 'abierta':
        return 'En revisión';
      case 'aprobada_credito':
        return 'Crédito aprobado';
      case 'aprobada_cambio':
        return 'Cambio aprobado';
      case 'rechazada':
        return 'No aceptada';
      default:
        return 'Devolución';
    }
  }
}
