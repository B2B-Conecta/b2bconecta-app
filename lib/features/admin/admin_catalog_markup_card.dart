import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/b2b_data_table_shell.dart';
import 'package:motolink_pro_app/core/layout/list_page_bar.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/catalog_publication_markup_service.dart';
import 'package:motolink_pro_app/features/admin/unified_action_dialog.dart';

enum _SupplierMarkupFilter { all, custom, global }

/// Sección administrativa de porcentaje de publicación de productos:
/// - Valor global predeterminado
/// - Listado compacto de overrides por proveedor + restablecimiento al global
/// - Toggle de columna opcional en carga masiva por proveedor
/// - Auditoría reciente
class AdminCatalogMarkupCard extends StatefulWidget {
  const AdminCatalogMarkupCard({
    super.key,
    required this.canEdit,
    this.loadSettings,
    this.saveGlobalDefault,
    this.saveSupplierOverride,
    this.toggleBulkColumn,
  });

  final bool canEdit;

  /// Dependencias inyectables (por defecto usan [CatalogPublicationMarkupService]).
  final Future<CatalogMarkupSettings> Function()? loadSettings;
  final Future<void> Function(double pct)? saveGlobalDefault;
  final Future<void> Function(String importadorId, double? overridePct)?
      saveSupplierOverride;
  final Future<void> Function(String importadorId, bool enabled)?
      toggleBulkColumn;

  @override
  State<AdminCatalogMarkupCard> createState() => _AdminCatalogMarkupCardState();
}

class _AdminCatalogMarkupCardState extends State<AdminCatalogMarkupCard> {
  static const _exampleBaseUsd = 100.0;
  static const _pageSize = 8;
  static const _desktopTableBreakpoint = 780.0;

  bool _loading = true;
  bool _globalBusy = false;
  final Set<String> _busySupplierIds = <String>{};
  String? _error;
  CatalogMarkupSettings? _settings;
  final _searchCtrl = TextEditingController();
  _SupplierMarkupFilter _filter = _SupplierMarkupFilter.all;
  int _pageIndex = 0;
  bool _showAudit = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<CatalogMarkupSettings> _fetch() {
    final loader = widget.loadSettings;
    if (loader != null) return loader();
    return CatalogPublicationMarkupService.fetchSettings();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _fetch();
      if (!mounted) return;
      setState(() {
        _settings = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo cargar el porcentaje de publicación: $e';
        _loading = false;
      });
    }
  }

  Future<void> _editGlobalDefault() async {
    if (!widget.canEdit || _globalBusy) return;
    final current = _settings?.globalDefaultPct ?? 0;
    final next = await UnifiedActionDialog.show<double>(
      context: context,
      builder: (ctx) => _MarkupPctEditDialog(
        title: 'Porcentaje global predeterminado',
        subtitle:
            'Se aplica automáticamente a todos los proveedores sin porcentaje personalizado.',
        initialPct: current,
      ),
    );
    if (next == null || !mounted) return;

    setState(() {
      _globalBusy = true;
      _error = null;
    });
    try {
      final saver = widget.saveGlobalDefault;
      if (saver != null) {
        await saver(next);
      } else {
        await CatalogPublicationMarkupService.setGlobalDefault(next);
      }
      final updated = await _fetch();
      if (!mounted) return;
      setState(() => _settings = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Porcentaje global actualizado a ${formatCatalogMarkupPct(next)}%.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo guardar el porcentaje global: $e');
    } finally {
      if (mounted) setState(() => _globalBusy = false);
    }
  }

  Future<void> _editSupplierOverride(SupplierCatalogMarkupEntry supplier) async {
    if (!widget.canEdit || _busySupplierIds.contains(supplier.id)) return;
    final next = await UnifiedActionDialog.show<double>(
      context: context,
      builder: (ctx) => _MarkupPctEditDialog(
        title: 'Porcentaje de ${supplier.businessName}',
        subtitle:
            'Define un porcentaje personalizado (0–500%). No modifica el precio base del proveedor ni pedidos históricos.',
        initialPct: supplier.effectivePct,
      ),
    );
    if (next == null || !mounted) return;

    setState(() {
      _busySupplierIds.add(supplier.id);
      _error = null;
    });
    try {
      final saver = widget.saveSupplierOverride;
      if (saver != null) {
        await saver(supplier.id, next);
      } else {
        await CatalogPublicationMarkupService.setSupplierOverride(
          importadorId: supplier.id,
          overridePct: next,
        );
      }
      final updated = await _fetch();
      if (!mounted) return;
      setState(() => _settings = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Porcentaje de ${supplier.businessName} actualizado a ${formatCatalogMarkupPct(next)}%.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo actualizar al proveedor: $e');
    } finally {
      if (mounted) {
        setState(() => _busySupplierIds.remove(supplier.id));
      }
    }
  }

  Future<void> _resetSupplier(SupplierCatalogMarkupEntry supplier) async {
    if (!widget.canEdit || _busySupplierIds.contains(supplier.id)) return;
    final globalPct = _settings?.globalDefaultPct ?? 0;
    final confirmed = await UnifiedActionDialog.show<bool>(
      context: context,
      builder: (ctx) => UnifiedActionDialog(
        title: 'Restablecer al predeterminado global',
        subtitle: supplier.businessName,
        glyph: LucideGlyph.refreshCw,
        tone: UnifiedActionTone.warning,
        primaryLabel: 'Restablecer',
        onPrimary: () => Navigator.of(ctx).pop(true),
        body: Text(
          'Se eliminará el porcentaje personalizado (${formatCatalogMarkupPct(supplier.effectivePct)}%) '
          'y ${supplier.businessName} heredará el valor global predeterminado '
          '(${formatCatalogMarkupPct(globalPct)}%).',
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: B2BThemeExtension.of(ctx).textSecondary,
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busySupplierIds.add(supplier.id);
      _error = null;
    });
    try {
      final saver = widget.saveSupplierOverride;
      if (saver != null) {
        await saver(supplier.id, null);
      } else {
        await CatalogPublicationMarkupService.resetSupplierToGlobal(
          supplier.id,
        );
      }
      final updated = await _fetch();
      if (!mounted) return;
      setState(() => _settings = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${supplier.businessName} restablecido al valor global (${formatCatalogMarkupPct(globalPct)}%).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo restablecer al proveedor: $e');
    } finally {
      if (mounted) {
        setState(() => _busySupplierIds.remove(supplier.id));
      }
    }
  }

  Future<void> _setBulkColumn(
    SupplierCatalogMarkupEntry supplier,
    bool enabled,
  ) async {
    if (!widget.canEdit || _busySupplierIds.contains(supplier.id)) return;
    setState(() {
      _busySupplierIds.add(supplier.id);
      _error = null;
    });
    try {
      final toggler = widget.toggleBulkColumn;
      if (toggler != null) {
        await toggler(supplier.id, enabled);
      } else {
        await CatalogPublicationMarkupService.setSupplierBulkColumnEnabled(
          importadorId: supplier.id,
          enabled: enabled,
        );
      }
      final updated = await _fetch();
      if (!mounted) return;
      setState(() => _settings = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled
                ? 'Columna de porcentaje habilitada en carga masiva para ${supplier.businessName} (solo lectura).'
                : 'Columna de porcentaje deshabilitada en carga masiva para ${supplier.businessName}.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo cambiar la configuración masiva: $e');
    } finally {
      if (mounted) {
        setState(() => _busySupplierIds.remove(supplier.id));
      }
    }
  }

  List<SupplierCatalogMarkupEntry> _filteredSuppliers(
    List<SupplierCatalogMarkupEntry> all,
  ) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return all.where((s) {
      if (_filter == _SupplierMarkupFilter.custom && s.usesGlobalDefault) {
        return false;
      }
      if (_filter == _SupplierMarkupFilter.global && !s.usesGlobalDefault) {
        return false;
      }
      if (q.isNotEmpty && !s.businessName.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _filter = _SupplierMarkupFilter.all;
      _pageIndex = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    final settings = _settings;

    return Material(
      color: theme.surfaceCard,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: _loading
            ? SizedBox(
                height: 76,
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.brand,
                    ),
                  ),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: theme.brandContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: LucideIcon(
                          LucideGlyph.slidersHorizontal,
                          size: 18,
                          color: theme.brand,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Porcentaje de publicación de productos',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: theme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Control exclusivo de Administración. Se aplica sobre el precio base del proveedor '
                              '(Base × (1 + % / 100)) sin alterar su costo base ni pedidos históricos.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.35,
                                color: theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: errorColor.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: errorColor,
                        ),
                      ),
                    ),
                  ],
                  if (settings != null) ...[
                    const SizedBox(height: 14),
                    _GlobalDefaultBox(
                      theme: theme,
                      globalPct: settings.globalDefaultPct,
                      updatedAt: settings.globalUpdatedAt,
                      updatedByName: settings.globalUpdatedByName,
                      exampleBaseUsd: _exampleBaseUsd,
                      canEdit: widget.canEdit,
                      busy: _globalBusy,
                      onEdit: _editGlobalDefault,
                    ),
                    const SizedBox(height: 18),
                    _buildSuppliersSection(theme, settings.suppliers),
                    if (settings.recentAudit.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _showAudit = !_showAudit),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              LucideIcon(
                                LucideGlyph.clock,
                                size: 14,
                                color: theme.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Auditoría reciente (${settings.recentAudit.length})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ),
                              Icon(
                                _showAudit
                                    ? Icons.expand_less
                                    : Icons.expand_more,
                                size: 18,
                                color: theme.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_showAudit)
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.surfaceSubtle,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: theme.borderSubtle),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final entry in settings.recentAudit)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Text(
                                    _formatAuditLine(entry),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.35,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ],
                  if (!widget.canEdit) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Solo lectura: únicamente un administrador autorizado puede modificar estos porcentajes.',
                      style: TextStyle(fontSize: 11.5, color: theme.textMuted),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _buildSuppliersSection(
    B2BThemeExtension theme,
    List<SupplierCatalogMarkupEntry> allSuppliers,
  ) {
    final totalCount = allSuppliers.length;
    final customCount =
        allSuppliers.where((s) => !s.usesGlobalDefault).length;
    final globalCount = totalCount - customCount;
    final filtered = _filteredSuppliers(allSuppliers);
    final safePage = clampListPageIndex(
      pageIndex: _pageIndex,
      total: filtered.length,
      pageSize: _pageSize,
    );
    final visible = sliceListPage(
      items: filtered,
      pageIndex: safePage,
      pageSize: _pageSize,
    );
    final hasActiveFilters = _searchCtrl.text.trim().isNotEmpty ||
        _filter != _SupplierMarkupFilter.all;

    final resultSummary = hasActiveFilters
        ? '${filtered.length} de $totalCount ${totalCount == 1 ? 'proveedor' : 'proveedores'}'
        : '$totalCount ${totalCount == 1 ? 'proveedor' : 'proveedores'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Configuración por proveedor',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: theme.textPrimary,
              ),
            ),
            Text(
              resultSummary,
              key: const Key('supplier_markup_result_count'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= _desktopTableBreakpoint;
            return B2bDataTableShell(
              showFrame: false,
              padding: EdgeInsets.zero,
              toolbar: totalCount == 0
                  ? null
                  : B2bDataTableToolbar(
                      searchController: _searchCtrl,
                      searchHint: 'Buscar proveedor por nombre…',
                      onSearchChanged: (_) => setState(() => _pageIndex = 0),
                      trailing: _searchCtrl.text.trim().isNotEmpty
                          ? [
                              Tooltip(
                                message: 'Limpiar búsqueda',
                                child: OutlinedButton(
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _pageIndex = 0);
                                  },
                                  style: OutlinedButton.styleFrom(
                                    side: BorderSide(color: theme.borderSubtle),
                                    minimumSize: const Size(38, 38),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: LucideIcon(
                                    LucideGlyph.close,
                                    size: 15,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ),
                            ]
                          : null,
                      filters: [
                        B2bDataTableFilterPill(
                          label: 'Todos ($totalCount)',
                          selected: _filter == _SupplierMarkupFilter.all,
                          onTap: () => setState(() {
                            _filter = _SupplierMarkupFilter.all;
                            _pageIndex = 0;
                          }),
                        ),
                        B2bDataTableFilterPill(
                          label: 'Personalizados ($customCount)',
                          glyph: LucideGlyph.slidersHorizontal,
                          selected: _filter == _SupplierMarkupFilter.custom,
                          onTap: () => setState(() {
                            _filter = _SupplierMarkupFilter.custom;
                            _pageIndex = 0;
                          }),
                        ),
                        B2bDataTableFilterPill(
                          label: 'Usan global ($globalCount)',
                          glyph: LucideGlyph.circleCheck,
                          selected: _filter == _SupplierMarkupFilter.global,
                          onTap: () => setState(() {
                            _filter = _SupplierMarkupFilter.global;
                            _pageIndex = 0;
                          }),
                        ),
                      ],
                    ),
              header: (isDesktop && visible.isNotEmpty)
                  ? B2bDataTableHeader(
                      showTrailingSlot: false,
                      cells: [
                        const B2bDataTableHeaderCell(
                          label: 'Proveedor',
                          flex: 3,
                        ),
                        const B2bDataTableHeaderCell(
                          label: 'Estado',
                          width: 148,
                        ),
                        const B2bDataTableHeaderCell(
                          label: 'Vigente y vista previa',
                          flex: 3,
                        ),
                        const B2bDataTableHeaderCell(
                          label: 'Carga masiva',
                          width: 136,
                        ),
                        if (widget.canEdit)
                          const B2bDataTableHeaderCell(
                            label: 'Acciones',
                            width: 188,
                          ),
                      ],
                    )
                  : null,
              empty: _SupplierMarkupEmptyState(
                theme: theme,
                hasActiveFilters: hasActiveFilters,
                onClearFilters: _clearFilters,
              ),
              rows: [
                for (var i = 0; i < visible.length; i++)
                  _SupplierMarkupRow(
                    key: ValueKey('supplier_markup_row_${visible[i].id}'),
                    theme: theme,
                    supplier: visible[i],
                    exampleBaseUsd: _exampleBaseUsd,
                    zebra: i.isOdd,
                    isLast: i == visible.length - 1,
                    isDesktop: isDesktop,
                    canEdit: widget.canEdit,
                    rowBusy: _busySupplierIds.contains(visible[i].id),
                    onEdit: () => _editSupplierOverride(visible[i]),
                    onReset: () => _resetSupplier(visible[i]),
                    onToggleBulkColumn: (v) => _setBulkColumn(visible[i], v),
                  ),
              ],
              footer: filtered.isEmpty
                  ? null
                  : ListPageBar(
                      total: filtered.length,
                      pageIndex: safePage,
                      pageSize: _pageSize,
                      pageSizeOptions: const [_pageSize],
                      alwaysShow: true,
                      entityLabel: 'proveedores',
                      topPadding: 6,
                      bottomPadding: 2,
                      onPageIndex: (next) => setState(() => _pageIndex = next),
                    ),
            );
          },
        ),
      ],
    );
  }

  String _formatAuditLine(CatalogMarkupAuditEntry e) {
    final who = (e.changedByName?.isNotEmpty == true)
        ? e.changedByName!
        : 'Administración';
    final when = formatEsShortDateTime(e.changedAt);
    final target = e.scope == 'global'
        ? 'Global'
        : (e.supplierName ?? 'Proveedor');
    if (e.action == 'set_bulk_column') {
      final state = e.newBulkColumnEnabled == true ? 'habilitó' : 'deshabilitó';
      return '$when · $who $state columna masiva en $target';
    }
    if (e.action == 'reset_supplier_to_global') {
      return '$when · $who restableció $target al global (${formatCatalogMarkupPct(e.newPct ?? 0)}%)';
    }
    final prev = formatCatalogMarkupPct(e.previousPct ?? 0);
    final next = formatCatalogMarkupPct(e.newPct ?? 0);
    return '$when · $who cambió $target de $prev% a $next%';
  }
}

String _formatCompactUsd(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(2);
}

class _SupplierMarkupEmptyState extends StatelessWidget {
  const _SupplierMarkupEmptyState({
    required this.theme,
    required this.hasActiveFilters,
    required this.onClearFilters,
  });

  final B2BThemeExtension theme;
  final bool hasActiveFilters;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: theme.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.borderSubtle),
            ),
            alignment: Alignment.center,
            child: LucideIcon(
              hasActiveFilters ? LucideGlyph.searchX : LucideGlyph.store,
              size: 18,
              color: theme.textMuted,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasActiveFilters
                ? 'No se encontraron proveedores con esos filtros.'
                : 'No hay proveedores activos para mostrar.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hasActiveFilters
                ? 'Ajusta la búsqueda o restablece el filtro para ver todos los proveedores.'
                : 'Cuando existan proveedores activos aparecerán aquí para configurar su porcentaje.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: theme.textSecondary,
            ),
          ),
          if (hasActiveFilters) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onClearFilters,
              icon: LucideIcon(
                LucideGlyph.filterX,
                size: 14,
                color: theme.brand,
              ),
              label: Text(
                'Limpiar filtros',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: theme.brand,
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: theme.borderStrong),
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GlobalDefaultBox extends StatelessWidget {
  const _GlobalDefaultBox({
    required this.theme,
    required this.globalPct,
    required this.updatedAt,
    required this.updatedByName,
    required this.exampleBaseUsd,
    required this.canEdit,
    required this.busy,
    required this.onEdit,
  });

  final B2BThemeExtension theme;
  final double globalPct;
  final DateTime? updatedAt;
  final String? updatedByName;
  final double exampleBaseUsd;
  final bool canEdit;
  final bool busy;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final preview = computeCatalogPublishedPriceUsd(exampleBaseUsd, globalPct);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Valor global predeterminado',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: theme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${formatCatalogMarkupPct(globalPct)}%',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                    ),
                  ),
                ],
              ),
              if (canEdit)
                FilledButton.icon(
                  onPressed: busy ? null : onEdit,
                  icon: LucideIcon(
                    LucideGlyph.pencil,
                    size: 14,
                    color: theme.surfaceCard,
                  ),
                  label: const Text(
                    'Editar global',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.brand,
                    foregroundColor: theme.surfaceCard,
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Vista previa: Base ${exampleBaseUsd.toStringAsFixed(2)} USD → '
            '${preview.toStringAsFixed(2)} USD',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: theme.brand,
            ),
          ),
          if (updatedAt != null) ...[
            const SizedBox(height: 4),
            Text(
              'Último cambio: ${formatEsShortDateTime(updatedAt)}'
              '${updatedByName != null && updatedByName!.isNotEmpty ? ' · $updatedByName' : ''}',
              style: TextStyle(fontSize: 11.5, color: theme.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

class _SupplierStatusChip extends StatelessWidget {
  const _SupplierStatusChip({
    required this.theme,
    required this.isOverride,
  });

  final B2BThemeExtension theme;
  final bool isOverride;

  @override
  Widget build(BuildContext context) {
    final fg = isOverride ? theme.brand : theme.textSecondary;
    final bg = isOverride ? theme.brandContainer : theme.surfaceSubtle;
    final border = isOverride
        ? theme.brand.withOpacity(0.32)
        : theme.borderSubtle;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LucideIcon(
            isOverride
                ? LucideGlyph.slidersHorizontal
                : LucideGlyph.circleCheck,
            size: 12,
            color: fg,
          ),
          const SizedBox(width: 5),
          Text(
            isOverride ? 'Personalizado' : 'Usa global',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

class _SupplierMarkupRow extends StatelessWidget {
  const _SupplierMarkupRow({
    super.key,
    required this.theme,
    required this.supplier,
    required this.exampleBaseUsd,
    required this.zebra,
    required this.isLast,
    required this.isDesktop,
    required this.canEdit,
    required this.rowBusy,
    required this.onEdit,
    required this.onReset,
    required this.onToggleBulkColumn,
  });

  final B2BThemeExtension theme;
  final SupplierCatalogMarkupEntry supplier;
  final double exampleBaseUsd;
  final bool zebra;
  final bool isLast;
  final bool isDesktop;
  final bool canEdit;
  final bool rowBusy;
  final VoidCallback onEdit;
  final VoidCallback onReset;
  final ValueChanged<bool> onToggleBulkColumn;

  String get _effectivePctText =>
      '${formatCatalogMarkupPct(supplier.effectivePct)}%';

  String get _previewText {
    final preview = computeCatalogPublishedPriceUsd(
      exampleBaseUsd,
      supplier.effectivePct,
    );
    return 'Base ${_formatCompactUsd(exampleBaseUsd)} USD → '
        '${_formatCompactUsd(preview)} USD';
  }

  Widget _buildBulkControl() {
    final statusLabel = supplier.bulkColumnEnabled ? 'Activa' : 'Oculta';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (rowBusy)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: theme.brand,
              ),
            ),
          ),
        Semantics(
          label:
              'Columna de porcentaje en carga masiva para ${supplier.businessName}',
          toggled: supplier.bulkColumnEnabled,
          child: SizedBox(
            height: 36,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Switch.adaptive(
                key: ValueKey('supplier_bulk_switch_${supplier.id}'),
                value: supplier.bulkColumnEnabled,
                onChanged: (canEdit && !rowBusy) ? onToggleBulkColumn : null,
                activeColor: theme.brand,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          statusLabel,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: supplier.bulkColumnEnabled
                ? theme.brand
                : theme.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildActions({required bool isOverride}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          key: ValueKey('supplier_edit_btn_${supplier.id}'),
          onPressed: rowBusy ? null : onEdit,
          icon: LucideIcon(
            LucideGlyph.pencil,
            size: 13,
            color: rowBusy ? theme.textMuted : theme.brand,
          ),
          label: Text(
            'Editar %',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: rowBusy ? theme.textMuted : theme.brand,
            ),
          ),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: theme.borderStrong),
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        if (isOverride) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: 'Restablecer al global',
            child: OutlinedButton(
              key: ValueKey('supplier_reset_btn_${supplier.id}'),
              onPressed: rowBusy ? null : onReset,
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: theme.borderSubtle),
                minimumSize: const Size(36, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Semantics(
                label: 'Restablecer porcentaje de ${supplier.businessName}',
                child: LucideIcon(
                  LucideGlyph.refreshCw,
                  size: 14,
                  color: rowBusy ? theme.textMuted : theme.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOverride = !supplier.usesGlobalDefault;

    return B2bDataTableZebraRow(
      zebra: zebra,
      isLast: isLast,
      padding: isDesktop
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: isDesktop
          ? _buildDesktopRow(isOverride)
          : _buildMobileRow(isOverride),
    );
  }

  Widget _buildDesktopRow(bool isOverride) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          flex: 3,
          child: Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  supplier.businessName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.textPrimary,
                  ),
                ),
                if (supplier.updatedAt != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Act. ${formatEsShortDateTime(supplier.updatedAt)}'
                    '${supplier.updatedByName != null && supplier.updatedByName!.isNotEmpty ? ' · ${supplier.updatedByName}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: theme.textMuted),
                  ),
                ],
              ],
            ),
          ),
        ),
        SizedBox(
          width: 148,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: _SupplierStatusChip(theme: theme, isOverride: isOverride),
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _effectivePctText,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  _previewText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          width: 136,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: _buildBulkControl(),
            ),
          ),
        ),
        if (canEdit)
          SizedBox(
            width: 188,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _buildActions(isOverride: isOverride),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMobileRow(bool isOverride) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                supplier.businessName,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: theme.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _SupplierStatusChip(theme: theme, isOverride: isOverride),
          ],
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 8,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _effectivePctText,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: theme.textPrimary,
              ),
            ),
            Text(
              '·',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: theme.textMuted,
              ),
            ),
            Text(
              _previewText,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.textSecondary,
              ),
            ),
          ],
        ),
        if (supplier.updatedAt != null) ...[
          const SizedBox(height: 2),
          Text(
            'Act. ${formatEsShortDateTime(supplier.updatedAt)}'
            '${supplier.updatedByName != null && supplier.updatedByName!.isNotEmpty ? ' · ${supplier.updatedByName}' : ''}',
            style: TextStyle(fontSize: 11, color: theme.textMuted),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Carga masiva:',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                  ),
                ),
                const SizedBox(width: 4),
                _buildBulkControl(),
              ],
            ),
            if (canEdit) _buildActions(isOverride: isOverride),
          ],
        ),
      ],
    );
  }
}

class _MarkupPctEditDialog extends StatefulWidget {
  const _MarkupPctEditDialog({
    required this.title,
    required this.subtitle,
    required this.initialPct,
  });

  final String title;
  final String subtitle;
  final double initialPct;

  @override
  State<_MarkupPctEditDialog> createState() => _MarkupPctEditDialogState();
}

class _MarkupPctEditDialogState extends State<_MarkupPctEditDialog> {
  static const _exampleBaseUsd = 100.0;
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: formatCatalogMarkupPct(widget.initialPct),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final res = validateCatalogMarkupPctInput(_ctrl.text);
    if (res.error != null || res.value == null) {
      setState(() => _error = res.error ?? 'Porcentaje inválido.');
      return;
    }
    Navigator.of(context).pop(res.value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final parsed = validateCatalogMarkupPctInput(_ctrl.text).value;
    final preview = parsed != null
        ? computeCatalogPublishedPriceUsd(_exampleBaseUsd, parsed)
        : null;

    return UnifiedActionDialog(
      title: widget.title,
      subtitle: widget.subtitle,
      glyph: LucideGlyph.slidersHorizontal,
      tone: UnifiedActionTone.info,
      primaryLabel: 'Guardar porcentaje',
      onPrimary: _submit,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            onSubmitted: (_) => _submit(),
            onChanged: (_) => setState(() => _error = null),
            style: TextStyle(color: theme.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              labelText: 'Porcentaje de publicación (%)',
              helperText: 'Rango permitido: 0 a 500.',
              filled: true,
              fillColor: theme.inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: theme.borderSubtle),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: theme.borderSubtle),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: theme.brand, width: 1.4),
              ),
            ),
          ),
          if (preview != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: theme.successBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Vista previa: Base ${_exampleBaseUsd.toStringAsFixed(2)} USD → '
                '${preview.toStringAsFixed(2)} USD (+${formatCatalogMarkupPct(parsed!)}%)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: theme.successFg,
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
