import 'dart:async' show Timer, unawaited;
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart' show ValueListenable, compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart' show MimeType;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:motolink_pro_app/core/widgets/admin_copy_notice.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';

import 'activity_metrics_grid.dart';
import 'admin_catalog_backup.dart';
import 'admin_catalog_coverage.dart';
import 'admin_catalog_excel.dart';
import 'admin_service.dart';
import 'admin_user_presence_section.dart';
import 'user_presence.dart';
import 'admin_published_catalogs_section.dart';
import 'admin_user_activity_row_model.dart';
import 'admin_users_chrome.dart';
import 'package:motolink_pro_app/features/catalog/catalog_filters.dart';
import 'package:motolink_pro_app/features/profile/profile_role_labels.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/layout/adaptive_admin_sheet.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/layout/b2b_data_table_shell.dart';
import 'package:motolink_pro_app/core/layout/list_page_bar.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/excel_file_export.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_search.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'admin_mobile_reports_widgets.dart';

part 'admin_user_monitoring_mobile.dart';

enum _ActivityPeriod { day, week }

enum _ActivityRoleFilter { all, aliado, importador }

enum _CatalogListFilter { todos, publicados, sinCatalogo }

/// Admin: monitoreo de ingresos y pedidos por aliado/importador.
class AdminUserMonitoringPanel extends StatefulWidget {
  const AdminUserMonitoringPanel({
    super.key,
    this.loadRows,
    this.loadCatalogCoverage,
    this.loadCatalogExport,
    this.loadPresence,
    this.presenceRequest = 0,
    this.showCatalogCoverage = true,
    this.mobileChrome,
    this.mobileCatalogHeader,
    this.mobileVisible = true,
    this.onBackToAudit,
  });

  /// Al cambiar (y ser > 0) abre la presencia con el período «hoy».
  final int presenceRequest;

  /// Incluye métrica y modo Catálogos (Presencia / Reportes).
  final bool showCatalogCoverage;
  final Widget? mobileChrome;
  final Widget Function(Widget search, VoidCallback onBack)?
      mobileCatalogHeader;
  final bool mobileVisible;
  final VoidCallback? onBackToAudit;

  final Future<List<AdminUserActivityRowModel>> Function({
    String? role,
    required String period,
  })? loadRows;
  final Future<AdminCatalogCoverage> Function()? loadCatalogCoverage;
  final Future<List<AdminCatalog>> Function()? loadCatalogExport;
  final Future<List<AdminUserPresenceRow>> Function()? loadPresence;

  @override
  State<AdminUserMonitoringPanel> createState() =>
      _AdminUserMonitoringPanelState();
}

class _AdminUserMonitoringPanelState extends State<AdminUserMonitoringPanel> {
  List<AdminUserActivityRowModel> _rows = const [];
  bool _loading = true;
  String? _error;
  _ActivityPeriod _period = _ActivityPeriod.week;
  _ActivityRoleFilter _roleFilter = _ActivityRoleFilter.all;
  final _searchCtrl = TextEditingController();
  final _listScroll = ScrollController();
  int _pageIndex = 0;
  int _pageSize = listPageSizeOptions.first;
  ActivityMetricFocus _metricFocus = ActivityMetricFocus.none;
  AdminCatalogCoverage? _coverage;
  bool _coverageLoading = true;
  bool _exportingCatalogs = false;
  String? _backupActivity;
  bool _showingCatalogs = false;
  bool _presenceOpen = false;
  _CatalogListFilter _catalogFilter = _CatalogListFilter.todos;
  final _catalogSearchCtrl = TextEditingController();
  int _catalogPageIndex = 0;
  int _catalogPageSize = listPageSizeOptions.first;
  int _activityLoadId = 0;
  final _livePresence = ValueNotifier<List<AdminUserPresenceRow>?>(null);
  Timer? _presenceTimer;
  bool _presenceLoading = false;
  bool _todaySheetOpen = false;
  int _handledPresenceRequest = 0;

  bool get _isMobile => widget.mobileChrome != null;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() => _pageIndex = 0));
    _catalogSearchCtrl.addListener(() {
      setState(() => _catalogPageIndex = 0);
    });
    if (_isMobile || widget.presenceRequest > 0) {
      _presenceOpen = !_isMobile;
      _period = _ActivityPeriod.day;
    }
    _load();
    if (widget.showCatalogCoverage) _loadCoverage();
    _syncPresenceTimer();
  }

  @override
  void didUpdateWidget(covariant AdminUserMonitoringPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mobileVisible != oldWidget.mobileVisible ||
        _isMobile != (oldWidget.mobileChrome != null)) {
      _syncPresenceTimer();
    }
    if (widget.presenceRequest == oldWidget.presenceRequest ||
        widget.presenceRequest <= 0) {
      _maybeOpenRequestedToday();
      return;
    }
    final reload = _period != _ActivityPeriod.day ||
        (_isMobile && _roleFilter != _ActivityRoleFilter.all);
    setState(() {
      _presenceOpen = !_isMobile;
      _showingCatalogs = false;
      _period = _ActivityPeriod.day;
      _pageIndex = 0;
      if (_isMobile) {
        _roleFilter = _ActivityRoleFilter.all;
        _metricFocus = ActivityMetricFocus.none;
      }
    });
    if (_isMobile) _searchCtrl.clear();
    _syncPresenceTimer();
    if (reload || (_isMobile && _error != null)) {
      _load();
    } else {
      _maybeOpenRequestedToday();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _catalogSearchCtrl.dispose();
    _listScroll.dispose();
    _presenceTimer?.cancel();
    _livePresence.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final loadId = ++_activityLoadId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final period = _period == _ActivityPeriod.day ? 'day' : 'week';
      final role = switch (_roleFilter) {
        _ActivityRoleFilter.all => null,
        _ActivityRoleFilter.aliado => 'aliado',
        _ActivityRoleFilter.importador => 'importador',
      };
      final customRows = widget.loadRows;
      final rows = customRows != null
          ? await customRows(role: role, period: period)
          : await SupabaseService.listAdminUserActivityMonitoring(
              role: role,
              period: period,
            );
      if (!mounted || loadId != _activityLoadId) return;
      setState(() {
        _rows = rows;
        _pageIndex = clampListPageIndex(
          pageIndex: _pageIndex,
          total: _filtered.length,
          pageSize: _pageSize,
        );
        _loading = false;
      });
      _maybeOpenRequestedToday();
    } catch (e) {
      if (!mounted || loadId != _activityLoadId) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _refreshAll() async {
    if (_isMobile) {
      await Future.wait<void>([
        _load(),
        if (widget.showCatalogCoverage) _loadCoverage(),
        _loadMobilePresence(),
      ]);
      return;
    }
    await _load();
    if (widget.showCatalogCoverage) await _loadCoverage();
  }

  List<AdminUserActivityRowModel> get _filtered {
    var list = _rows;
    switch (_metricFocus) {
      case ActivityMetricFocus.withLogins:
        list = list.where((r) => r.loginCountPeriod > 0).toList();
      case ActivityMetricFocus.withOrders:
        list = list.where((r) => r.ordersCountPeriod > 0).toList();
      case ActivityMetricFocus.withDelivered:
        list = list.where((r) => r.ordersDeliveredPeriod > 0).toList();
      case ActivityMetricFocus.withVolume:
        list = list.where((r) => r.ordersVolumeUsdPeriod > 0).toList();
      case ActivityMetricFocus.users:
      case ActivityMetricFocus.catalogs:
      case ActivityMetricFocus.none:
        break;
    }
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return list;
    return list.where((r) {
      final name = (r.businessName ?? '').toLowerCase();
      final rif = (r.rif ?? '').toLowerCase();
      final city = (r.ciudad ?? '').toLowerCase();
      final state = (r.estado ?? '').toLowerCase();
      return name.contains(q) ||
          rif.contains(q) ||
          city.contains(q) ||
          state.contains(q);
    }).toList();
  }

  void _onMetricFocus(ActivityMetricFocus focus) {
    if (focus == ActivityMetricFocus.catalogs) {
      if (_coverage == null && !_coverageLoading) {
        unawaited(_loadCoverage());
      }
      setState(() {
        _showingCatalogs = true;
        _catalogFilter = _isMobile
            ? _CatalogListFilter.publicados
            : _CatalogListFilter.todos;
        _catalogSearchCtrl.clear();
        _catalogPageIndex = 0;
        _presenceOpen = false;
        if (!_isMobile) _metricFocus = ActivityMetricFocus.catalogs;
      });
      _syncPresenceTimer();
      return;
    }
    setState(() {
      _showingCatalogs = false;
      _metricFocus = focus;
      _pageIndex = 0;
      if (focus != ActivityMetricFocus.none) _presenceOpen = false;
    });
  }

  String get _periodLabel =>
      _period == _ActivityPeriod.day ? 'hoy' : 'últimos 7 días';

  Future<void> _loadCoverage() async {
    setState(() => _coverageLoading = true);
    try {
      final custom = widget.loadCatalogCoverage;
      final coverage =
          custom != null ? await custom() : await _fetchCatalogCoverage();
      if (!mounted) return;
      setState(() {
        _coverage = coverage;
        _catalogPageIndex = clampListPageIndex(
          pageIndex: _catalogPageIndex,
          total: _catalogRows.length,
          pageSize: _catalogPageSize,
        );
        _coverageLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _coverageLoading = false);
    }
  }

  Future<AdminCatalogCoverage> _fetchCatalogCoverage() async {
    final results = await Future.wait<Object>([
      SupabaseService.fetchImporterOptions(),
      SupabaseService.fetchPublishedCatalogOwnerIds(),
    ]);
    return splitImportersByPublishedCatalog(
      importers: results[0] as List<ImporterOption>,
      publishedOwnerIds: results[1] as Set<String>,
    );
  }

  Future<List<AdminCatalog>> _loadCatalogExport() async {
    final suppliers = await AdminService.listCatalogExportSuppliers();
    final catalogs = <AdminCatalog>[];
    for (final supplier in suppliers) {
      if (!mounted) break;
      final name = supplier.businessName?.trim() ?? '';
      final rif = supplier.rif?.trim() ?? '';
      catalogs.add((
        supplierId: supplier.id,
        businessName: name.isEmpty ? 'Proveedor sin nombre' : name,
        rif: rif.isEmpty ? 'Sin RIF' : rif,
        products: await AdminService.listCatalogExportProducts(supplier.id),
      ));
    }
    return catalogs;
  }

  Future<void> _exportCatalogs() async {
    if (_exportingCatalogs || _backupActivity != null) return;
    setState(() => _exportingCatalogs = true);
    try {
      final catalogs = await (widget.loadCatalogExport ?? _loadCatalogExport)();
      if (!mounted) return;
      if (catalogs.isEmpty) {
        _catalogExportNotice('No hay proveedores para exportar.');
        return;
      }
      final bytes = await compute(buildAdminCatalogExcel, catalogs);
      if (!mounted) return;
      final result = await saveExcelForExport(
        name: 'b2bconecta_catalogos_proveedores',
        bytes: bytes,
      );
      if (!mounted) return;
      final count = catalogs.length;
      _catalogExportNotice(result == ExcelExportResult.cancelled
          ? 'Descarga de catálogos cancelada.'
          : excelExportSavedMessage(
              'Excel exportado con $count ${count == 1 ? 'proveedor' : 'proveedores'}.',
            ));
    } catch (error) {
      debugPrint('Error al exportar catálogos: $error');
      if (mounted) {
        _catalogExportNotice('No se pudo exportar el Excel. Intenta de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _exportingCatalogs = false);
    }
  }

  void _catalogExportNotice(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Widget _catalogExportButton() => OutlinedButton.icon(
        onPressed: _exportingCatalogs || _backupActivity != null ? null : _exportCatalogs,
        icon: _exportingCatalogs
            ? const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const LucideIcon(LucideGlyph.download, size: 17),
        label: Text(_exportingCatalogs ? 'Exportando…' : 'Exportar catálogos'),
      );

  Future<void> _runBackupAction({required bool restore}) async {
    if (_exportingCatalogs || _backupActivity != null) return;
    setState(() => _backupActivity = restore ? 'Leyendo respaldo…' : 'Preparando respaldo…');
    try {
      if (restore) {
        final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['zip'],
          withReadStream: true,
          withData: false,
        );
        if (!mounted || picked == null) return;
        final file = picked.files.single;
        if (file.size > adminCatalogZipLimit) throw const FormatException('El ZIP supera 200 MB.');
        final stream = file.readStream ?? picked.xFiles.single.openRead();
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in stream) {
          if (bytes.length + chunk.length > adminCatalogZipLimit) {
            throw const FormatException('El ZIP supera 200 MB.');
          }
          bytes.add(chunk);
        }
        if (!mounted) return;
        final backup = await compute(readAdminCatalogBackup, bytes.takeBytes());
        final counts = await restoreAdminCatalogBackup(backup, preview: true);
        if (!mounted) return;
        if (counts.inserted + counts.updated == 0) {
          _catalogExportNotice('El respaldo no contiene productos.');
          return;
        }
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Restaurar catálogos'),
            content: Text(
              'Se crearán ${counts.inserted} productos y se actualizarán '
              '${counts.updated}. El respaldo reemplazará los datos y fotos de '
              'los productos que coincidan, conservando la portada y el orden. '
              'La restauración usa los datos originales guardados en el ZIP.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Restaurar'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
        setState(() => _backupActivity = 'Restaurando catálogos…');
        final result = await restoreAdminCatalogBackup(backup, preview: false);
        if (!mounted) return;
        _catalogExportNotice('Restauración completada. ${result.inserted} creados y ${result.updated} actualizados.');
        await _loadCoverage();
      } else {
        final bytes = await exportAdminCatalogBackup();
        if (!mounted) return;
        final result = await saveBytesForExport(
          name: 'b2bconecta_respaldo_catalogos',
          bytes: bytes,
          ext: 'zip',
          mimeType: MimeType.zip,
        );
        if (mounted && result == ExcelExportResult.saved) {
          _catalogExportNotice('Respaldo de catálogos descargado.');
        }
      }
    } on FormatException catch (error) {
      if (mounted) _catalogExportNotice(error.message);
    } catch (error) {
      debugPrint('Error de respaldo de catálogos: $error');
      if (mounted) {
        _catalogExportNotice(
          restore ? 'No se pudo restaurar el respaldo. ${_backupErrorMessage(error)}'
              : 'No se pudo exportar el respaldo. ${_backupErrorMessage(error)}',
        );
      }
    } finally {
      if (mounted) setState(() => _backupActivity = null);
    }
  }

  String _backupErrorMessage(Object error) =>
      error is PostgrestException ? error.message : 'Revisa el archivo o la conexión e intenta de nuevo.';

  Widget _catalogBackupActions() {
    final busy = _exportingCatalogs || _backupActivity != null;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        OutlinedButton(
          onPressed: busy ? null : () => _runBackupAction(restore: false),
          child: const Text('Descargar respaldo ZIP'),
        ),
        OutlinedButton(
          onPressed: busy ? null : () => _runBackupAction(restore: true),
          child: const Text('Restaurar ZIP'),
        ),
        if (_backupActivity case final activity?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(activity, semanticsLabel: activity),
          ),
      ],
    );
  }

  void _setPeriod(_ActivityPeriod period) {
    if (_period == period) return;
    setState(() {
      _period = period;
      _pageIndex = 0;
    });
    _load();
  }

  void _setRole(_ActivityRoleFilter role) {
    if (_roleFilter == role) return;
    setState(() {
      _roleFilter = role;
      _pageIndex = 0;
    });
    _load();
  }

  void _openImporterCatalog(ImporterOption importer) {
    if (_isMobile) {
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (route) => Scaffold(
            backgroundColor: B2BThemeExtension.of(route).background,
            body: AdminPublishedCatalogsSection(
              focusImporter: importer,
              onCloseFocus: () => Navigator.pop(route),
              mobilePage: true,
            ),
          ),
        ),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = B2BThemeExtension.of(ctx);
        final size = MediaQuery.sizeOf(ctx);
        final width = size.width >= 1008 ? 960.0 : size.width - 48;
        return Dialog(
          backgroundColor: theme.dialogSurface,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: theme.border),
          ),
          child: SizedBox(
            width: width < 280 ? 280 : width,
            height: size.height * 0.82,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AdminPublishedCatalogsSection(
                focusImporter: importer,
                onCloseFocus: () => Navigator.pop(ctx),
              ),
            ),
          ),
        );
      },
    );
  }

  void _syncPresenceTimer() {
    final visible = _isMobile && widget.mobileVisible && !_showingCatalogs;
    if (!visible) {
      _presenceTimer?.cancel();
      _presenceTimer = null;
      return;
    }
    if (_presenceTimer != null) return;
    unawaited(_loadMobilePresence());
    _presenceTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_loadMobilePresence());
    });
  }

  Future<void> _loadMobilePresence() async {
    if (_presenceLoading) return;
    _presenceLoading = true;
    try {
      final rows = await (widget.loadPresence ??
          SupabaseService.listAdminUserPresence)();
      if (mounted) _livePresence.value = List.of(rows);
    } catch (_) {
      if (mounted) _livePresence.value = null;
    } finally {
      _presenceLoading = false;
    }
  }

  void _maybeOpenRequestedToday() {
    final request = widget.presenceRequest;
    if (!_isMobile ||
        !widget.mobileVisible ||
        _loading ||
        _error != null ||
        request <= _handledPresenceRequest ||
        _todaySheetOpen) {
      return;
    }
    _handledPresenceRequest = request;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.mobileVisible && !_showingCatalogs) {
        unawaited(_openMobileToday());
      }
    });
  }

  Future<void> _openMobileToday() async {
    if (_todaySheetOpen) return;
    _todaySheetOpen = true;
    try {
      await showAdaptiveAdminSheet<void>(
        context: context,
        builder: (_, __) => _TodayPresenceSheet(
          accounts: _rows.where((row) => row.loginCountToday > 0).toList(),
          presence: _livePresence,
        ),
      );
    } finally {
      _todaySheetOpen = false;
    }
  }

  Future<void> _pickMobileFilters() async {
    final filters = await showAdaptiveAdminSheet<
        ({_ActivityRoleFilter role, String search})>(
      context: context,
      builder: (_, __) => _PresenceFiltersSheet(
        role: _roleFilter,
        search: _searchCtrl.text,
      ),
    );
    if (!mounted || filters == null) return;
    _searchCtrl.text = filters.search;
    _setRole(filters.role);
  }

  Widget _mobilePresence() {
    final theme = B2BThemeExtension.of(context);
    final filtered = _filtered.toList()
      ..sort((a, b) => (b.lastLoginAt?.millisecondsSinceEpoch ?? 0)
          .compareTo(a.lastLoginAt?.millisecondsSinceEpoch ?? 0));
    final page = sliceListPage(
      items: filtered,
      pageIndex: _pageIndex,
      pageSize: _pageSize,
    );
    final today = _rows.where((row) => row.loginCountToday > 0).length;
    final logins = _rows.fold<int>(0, (sum, row) => sum + row.loginCountPeriod);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.mobileChrome!,
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refreshAll,
            child: ListView(
              controller: _listScroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                  12, 0, 12, MediaQuery.paddingOf(context).bottom + 14),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: widget.onBackToAudit,
                    icon: const LucideIcon(LucideGlyph.chevronLeft, size: 17),
                    label: const Text('Auditoría'),
                  ),
                ),
                Row(children: [
                  const Expanded(
                    child: AdminMobileTitle('Presencia', fontSize: 22),
                  ),
                  IconButton(
                    tooltip: 'Actualizar presencia',
                    onPressed: _loading ? null : _refreshAll,
                    icon: LucideIcon(LucideGlyph.refreshCw,
                        size: 19, color: theme.brand),
                  ),
                ]),
                Row(
                  children: [
                    Expanded(
                      child: AdminMobilePeriodMenu<_ActivityPeriod>(
                        label: _period == _ActivityPeriod.day
                            ? 'Hoy'
                            : 'Últimos 7 días',
                        options: const {
                          _ActivityPeriod.day: 'Hoy',
                          _ActivityPeriod.week: 'Últimos 7 días',
                        },
                        selected: _period,
                        onSelected: _setPeriod,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AdminReportFilterButton(
                        onPressed: _pickMobileFilters,
                        activeCount:
                            (_roleFilter == _ActivityRoleFilter.all ? 0 : 1) +
                                (_searchCtrl.text.trim().isEmpty ? 0 : 1),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder(
                  valueListenable: _livePresence,
                  builder: (_, presence, __) {
                    final now = DateTime.now();
                    final online = presence?.where((row) {
                      final role = row.role?.trim().toLowerCase();
                      return row.isOnlineAt(now) &&
                          switch (_roleFilter) {
                            _ActivityRoleFilter.all =>
                              role == 'aliado' || role == 'importador',
                            _ActivityRoleFilter.aliado => role == 'aliado',
                            _ActivityRoleFilter.importador =>
                              role == 'importador',
                          };
                    }).length;
                    return AdminReportMetrics(
                      [
                        (
                          label: 'En línea',
                          value: '${online ?? '—'}',
                          color: null
                        ),
                        (
                          label: 'Ingresaron hoy',
                          value: _loading || _error != null ? '—' : '$today',
                          color: null
                        ),
                        (
                          label: _period == _ActivityPeriod.day
                              ? 'Ingresos'
                              : 'Ingresos en 7 días',
                          value: _loading || _error != null ? '—' : '$logins',
                          color: null
                        ),
                      ],
                      action: TextButton.icon(
                        onPressed: _loading || _error != null
                            ? null
                            : _openMobileToday,
                        label: const Text('Ver ingresos de hoy'),
                        icon: const LucideIcon(LucideGlyph.chevronRight,
                            size: 17),
                        iconAlignment: IconAlignment.end,
                      ),
                    );
                  },
                ),
                if (widget.showCatalogCoverage) ...[
                  const SizedBox(height: 10),
                  AdminMobileRow(
                    icon: LucideGlyph.store,
                    title: 'Catálogos publicados',
                    trailing: _coverageLoading
                        ? '…'
                        : '${_coverage?.published.length ?? '—'}',
                    onTap: () => _onMetricFocus(ActivityMetricFocus.catalogs),
                  ),
                ],
                const SizedBox(height: 14),
                const AdminMobileTitle('Actividad por cuenta'),
                if (_searchCtrl.text.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Búsqueda: ${_searchCtrl.text.trim()}'),
                  ),
                const SizedBox(height: 8),
                if (_loading)
                  const _PresenceLoading()
                else if (_error != null)
                  _PresenceError(
                    message: 'No se pudo cargar la actividad.',
                    onRetry: _load,
                  )
                else if (page.isEmpty)
                  const _PresenceMessage(
                      'Ninguna cuenta coincide con los filtros.')
                else ...[
                  for (final row in page)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _MobileActivityAccount(row: row),
                    ),
                  ListPageBar(
                    total: filtered.length,
                    pageIndex: _pageIndex,
                    pageSize: _pageSize,
                    compact: true,
                    onPageIndex: (index) => setState(() => _pageIndex = index),
                  ),
                ],
                if (!_loading && _error == null)
                  ExpansionTile(
                    title: const Text('Indicadores del período'),
                    tilePadding: EdgeInsets.zero,
                    children: [
                      _summaryRow(
                        users: _rows.length,
                        logins: logins,
                        orders: _rows.fold(
                            0, (sum, row) => sum + row.ordersCountPeriod),
                        delivered: _rows.fold(
                            0, (sum, row) => sum + row.ordersDeliveredPeriod),
                        volumeUsd: _rows.fold(
                            0.0, (sum, row) => sum + row.ordersVolumeUsdPeriod),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _closeMobileCatalogs() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _showingCatalogs = false);
    _syncPresenceTimer();
  }

  Widget _mobileCatalogs() {
    final coverage = _coverage ?? AdminCatalogCoverage.empty;
    final rows = _catalogRows;
    final page = sliceListPage(
      items: rows,
      pageIndex: _catalogPageIndex,
      pageSize: _catalogPageSize,
    );
    final search = AliadoHeaderSearch(
      controller: _catalogSearchCtrl,
      hint: 'Buscar proveedor o ubicación…',
      searchLabel: 'Buscar proveedor o ubicación',
      onSearch: () => FocusManager.instance.primaryFocus?.unfocus(),
      onClear: _catalogSearchCtrl.clear,
    );
    final header =
        widget.mobileCatalogHeader?.call(search, _closeMobileCatalogs) ??
            AdminMobileSectionHeader(
              title: 'Catálogos publicados',
              onBack: _closeMobileCatalogs,
              search: search,
            );
    return PopScope(
      canPop: !widget.mobileVisible,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && widget.mobileVisible) _closeMobileCatalogs();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadCoverage,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                    12, 10, 12, MediaQuery.paddingOf(context).bottom + 14),
                children: [
                  _catalogExportButton(),
                  _catalogBackupActions(),
                  const SizedBox(height: 8),
                  AdminMobileChips(
                    options: {
                      _CatalogListFilter.todos: 'Todos',
                      _CatalogListFilter.publicados: _coverage == null
                          ? 'Publicados'
                          : 'Publicados · ${coverage.published.length}',
                      _CatalogListFilter.sinCatalogo: _coverage == null
                          ? 'Sin catálogo'
                          : 'Sin catálogo · ${coverage.withoutCatalog.length}',
                    },
                    value: _catalogFilter,
                    onChanged: (value) => setState(() {
                      _catalogFilter = value;
                      _catalogPageIndex = 0;
                    }),
                  ),
                  const SizedBox(height: 10),
                  if (_coverageLoading && _coverage == null)
                    const _PresenceLoading()
                  else if (_coverage == null)
                    _PresenceError(
                      message: 'No se pudieron cargar los catálogos.',
                      onRetry: _loadCoverage,
                    )
                  else if (page.isEmpty)
                    const _PresenceMessage(
                        'Ningún proveedor coincide con los filtros.')
                  else ...[
                    for (final item in page)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _MobileCatalogAccount(
                          importer: item.importer,
                          published: item.published,
                          onTap: item.published
                              ? () => _openImporterCatalog(item.importer)
                              : null,
                        ),
                      ),
                    ListPageBar(
                      total: rows.length,
                      pageIndex: _catalogPageIndex,
                      pageSize: _catalogPageSize,
                      compact: true,
                      onPageIndex: (index) =>
                          setState(() => _catalogPageIndex = index),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isMobile) {
      if (widget.showCatalogCoverage && _showingCatalogs) {
        return _mobileCatalogs();
      }
      return _mobilePresence();
    }
    if (widget.showCatalogCoverage && _showingCatalogs) {
      return _catalogLists();
    }

    final theme = B2BThemeExtension.of(context);
    final filtered = _filtered;
    final page = sliceListPage(
      items: filtered,
      pageIndex: _pageIndex,
      pageSize: _pageSize,
    );
    final totalUsers = _rows.length;
    final totalLogins = _rows.fold<int>(0, (s, r) => s + r.loginCountPeriod);
    final totalOrders = _rows.fold<int>(0, (s, r) => s + r.ordersCountPeriod);
    final totalDelivered =
        _rows.fold<int>(0, (s, r) => s + r.ordersDeliveredPeriod);
    final totalVolume = _rows.fold<double>(
      0,
      (s, r) => s + r.ordersVolumeUsdPeriod,
    );

    return RefreshIndicator(
      onRefresh: _refreshAll,
      color: AdminUsersChrome.brand,
      child: ListView(
        controller: _listScroll,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: AdminUsersChrome.card(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            B2bDataTableFilterPill(
                              label: 'Hoy',
                              selected: _period == _ActivityPeriod.day,
                              glyph: LucideGlyph.activity,
                              onTap: () => _setPeriod(_ActivityPeriod.day),
                            ),
                            const SizedBox(width: 6),
                            B2bDataTableFilterPill(
                              label: 'Semana',
                              selected: _period == _ActivityPeriod.week,
                              glyph: LucideGlyph.activity,
                              onTap: () => _setPeriod(_ActivityPeriod.week),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              width: 1,
                              height: 22,
                              color: theme.borderSubtle,
                            ),
                            const SizedBox(width: 10),
                            B2bDataTableFilterPill(
                              label: 'Todos',
                              selected: _roleFilter == _ActivityRoleFilter.all,
                              glyph: LucideGlyph.users,
                              onTap: () => _setRole(_ActivityRoleFilter.all),
                            ),
                            const SizedBox(width: 6),
                            B2bDataTableFilterPill(
                              label: 'Minorista',
                              selected:
                                  _roleFilter == _ActivityRoleFilter.aliado,
                              glyph: LucideGlyph.userRound,
                              onTap: () => _setRole(_ActivityRoleFilter.aliado),
                            ),
                            const SizedBox(width: 6),
                            B2bDataTableFilterPill(
                              label: 'Mayorista',
                              selected:
                                  _roleFilter == _ActivityRoleFilter.importador,
                              glyph: LucideGlyph.store,
                              onTap: () =>
                                  _setRole(_ActivityRoleFilter.importador),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Actualizar',
                      visualDensity: VisualDensity.compact,
                      onPressed: _loading ? null : _refreshAll,
                      icon: LucideIcon(
                        LucideGlyph.refreshCw,
                        size: 16,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _summaryRow(
                  users: totalUsers,
                  logins: totalLogins,
                  orders: totalOrders,
                  delivered: totalDelivered,
                  volumeUsd: totalVolume,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _activityTable(filtered, page),
        ],
      ),
    );
  }

  Widget _activityTable(
    List<AdminUserActivityRowModel> filtered,
    List<AdminUserActivityRowModel> page,
  ) {
    final theme = B2BThemeExtension.of(context);
    final loadingEmpty = _loading && _rows.isEmpty;
    final errorEmpty = _error != null && _rows.isEmpty;
    final noMatches = !loadingEmpty && !errorEmpty && filtered.isEmpty;

    return B2bDataTableShell(
      toolbar: B2bDataTableToolbar(
        searchController: _searchCtrl,
        searchHint: 'Nombre, RIF o ubicación…',
      ),
      header: const B2bDataTableHeader(
        cells: [
          B2bDataTableHeaderCell(label: 'Cuenta', flex: 4),
          B2bDataTableHeaderCell(label: 'Rol', flex: 2),
          B2bDataTableHeaderCell(label: 'Actividad', flex: 4),
          B2bDataTableHeaderCell(label: 'Último acceso', flex: 3),
        ],
      ),
      rows: loadingEmpty || errorEmpty || noMatches
          ? const <Widget>[]
          : [
              for (var i = 0; i < page.length; i++)
                _UserActivityRow(
                  row: page[i],
                  zebra: i.isOdd,
                  isLast: i == page.length - 1,
                ),
            ],
      empty: loadingEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          : errorEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Column(
                    children: [
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed: _load,
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.brand,
                          foregroundColor:
                              Theme.of(context).colorScheme.onPrimary,
                        ),
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Text(
                    'Ningún usuario coincide con los filtros.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.textSecondary,
                    ),
                  ),
                ),
      footer: loadingEmpty || errorEmpty
          ? null
          : ListPageBar(
              total: filtered.length,
              pageIndex: _pageIndex,
              pageSize: _pageSize,
              alwaysShow: filtered.isNotEmpty,
              entityLabel: 'cuentas',
              onPageIndex: (index) => setState(() => _pageIndex = index),
              onPageSize: (size) => setState(() {
                _pageSize = size;
                _pageIndex = 0;
              }),
            ),
    );
  }

  Widget _summaryRow({
    required int users,
    required int logins,
    required int orders,
    required int delivered,
    required double volumeUsd,
  }) {
    final theme = B2BThemeExtension.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ActivityMetricsGrid(
          users: users,
          logins: logins,
          orders: orders,
          delivered: delivered,
          volumeUsd: volumeUsd,
          periodLabel: _periodLabel,
          focus: _metricFocus,
          onFocusChanged: _onMetricFocus,
          showCatalogs: widget.showCatalogCoverage && !_isMobile,
          catalogsLoading: _coverageLoading,
          catalogsCount: _coverage?.published.length,
        ),
        if (_presenceOpen) ...[
          const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.surfaceCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.brand),
              boxShadow:
                  _isMobile ? null : B2BThemeExtension.cardShadowOf(context),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              child: AdminUserPresenceSection(
                loadRows: widget.loadPresence,
                onlyLoggedInToday: true,
                loadTodayLogins: () {
                  final custom = widget.loadRows;
                  if (custom != null) {
                    return custom(role: null, period: 'day');
                  }
                  return SupabaseService.listAdminUserActivityMonitoring(
                    period: 'day',
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }

  List<({ImporterOption importer, bool published})> get _catalogRows {
    final coverage = _coverage ?? AdminCatalogCoverage.empty;
    final q = _catalogSearchCtrl.text.trim().toLowerCase();
    bool matches(ImporterOption i) {
      if (q.isEmpty) return true;
      final name = i.businessName.toLowerCase();
      final estado = (i.estado ?? '').toLowerCase();
      final ciudad = (i.ciudad ?? '').toLowerCase();
      return name.contains(q) || estado.contains(q) || ciudad.contains(q);
    }

    final rows = <({ImporterOption importer, bool published})>[];
    if (_catalogFilter != _CatalogListFilter.sinCatalogo) {
      for (final i in coverage.published) {
        if (matches(i)) rows.add((importer: i, published: true));
      }
    }
    if (_catalogFilter != _CatalogListFilter.publicados) {
      for (final i in coverage.withoutCatalog) {
        if (matches(i)) rows.add((importer: i, published: false));
      }
    }
    rows.sort(
      (a, b) => a.importer.businessName
          .toLowerCase()
          .compareTo(b.importer.businessName.toLowerCase()),
    );
    return rows;
  }

  Widget _catalogLists() {
    final coverage = _coverage ?? AdminCatalogCoverage.empty;
    final rows = _catalogRows;
    final page = sliceListPage(
      items: rows,
      pageIndex: _catalogPageIndex,
      pageSize: _catalogPageSize,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: DecoratedBox(
        decoration: AdminUsersChrome.card(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 14, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Volver a presencia',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      _showingCatalogs = false;
                      _metricFocus = ActivityMetricFocus.none;
                    }),
                    icon: LucideIcon(
                      LucideGlyph.arrowLeft,
                      size: 18,
                      color: AdminUsersChrome.titleColor,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Catálogos publicados',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AdminUsersChrome.titleColor,
                      ),
                    ),
                  ),
                  _catalogExportButton(),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Text(
                'Mayoristas con y sin catálogo publicado.',
                style: TextStyle(fontSize: 12, color: AdminUsersChrome.muted),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                children: [
                  _catalogBackupActions(),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _catalogSearchCtrl,
                    style: const TextStyle(fontSize: 13),
                    decoration: AdminUsersChrome.field(
                      label: 'Buscar',
                      hint: 'Proveedor o ubicación…',
                    ).copyWith(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      prefixIcon: Padding(
                        padding: EdgeInsets.only(left: 10, right: 6),
                        child: LucideIcon(
                          LucideGlyph.search,
                          size: 16,
                          color: AdminUsersChrome.muted,
                        ),
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        B2bDataTableFilterPill(
                          label: 'Todos',
                          selected: _catalogFilter == _CatalogListFilter.todos,
                          glyph: LucideGlyph.users,
                          onTap: () => setState(() {
                            _catalogFilter = _CatalogListFilter.todos;
                            _catalogPageIndex = 0;
                          }),
                        ),
                        const SizedBox(width: 6),
                        B2bDataTableFilterPill(
                          label: 'Publicados · ${coverage.published.length}',
                          selected:
                              _catalogFilter == _CatalogListFilter.publicados,
                          glyph: LucideGlyph.store,
                          onTap: () => setState(() {
                            _catalogFilter = _CatalogListFilter.publicados;
                            _catalogPageIndex = 0;
                          }),
                        ),
                        const SizedBox(width: 6),
                        B2bDataTableFilterPill(
                          label:
                              'Sin catálogo · ${coverage.withoutCatalog.length}',
                          selected:
                              _catalogFilter == _CatalogListFilter.sinCatalogo,
                          glyph: LucideGlyph.package,
                          onTap: () => setState(() {
                            _catalogFilter = _CatalogListFilter.sinCatalogo;
                            _catalogPageIndex = 0;
                          }),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (rows.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Text(
                        'Ningún proveedor coincide con la búsqueda.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: AdminUsersChrome.muted,
                        ),
                      ),
                    )
                  else ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: AdminUsersChrome.border),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          const B2bDataTableHeader(
                            cells: [
                              B2bDataTableHeaderCell(
                                label: 'Mayorista',
                                flex: 4,
                              ),
                              B2bDataTableHeaderCell(
                                label: 'Ubicación',
                                flex: 2,
                              ),
                              B2bDataTableHeaderCell(
                                label: 'Estado',
                                flex: 2,
                              ),
                            ],
                          ),
                          for (var i = 0; i < page.length; i++)
                            _ImporterCatalogRow(
                              importer: page[i].importer,
                              published: page[i].published,
                              zebra: i.isOdd,
                              isLast: i == page.length - 1,
                              onOpenCatalog: page[i].published
                                  ? () => _openImporterCatalog(page[i].importer)
                                  : null,
                            ),
                        ],
                      ),
                    ),
                    ListPageBar(
                      total: rows.length,
                      pageIndex: _catalogPageIndex,
                      pageSize: _catalogPageSize,
                      alwaysShow: rows.isNotEmpty,
                      onPageIndex: (index) =>
                          setState(() => _catalogPageIndex = index),
                      onPageSize: (size) => setState(() {
                        _catalogPageSize = size;
                        _catalogPageIndex = 0;
                      }),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImporterCatalogRow extends StatefulWidget {
  const _ImporterCatalogRow({
    required this.importer,
    required this.published,
    required this.zebra,
    required this.isLast,
    this.onOpenCatalog,
  });

  final ImporterOption importer;
  final bool published;
  final bool zebra;
  final bool isLast;
  final VoidCallback? onOpenCatalog;

  @override
  State<_ImporterCatalogRow> createState() => _ImporterCatalogRowState();
}

class _ImporterCatalogRowState extends State<_ImporterCatalogRow> {
  String? _logoUrl;

  @override
  void initState() {
    super.initState();
    _resolveLogo();
  }

  @override
  void didUpdateWidget(covariant _ImporterCatalogRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.importer.logoStoragePath != widget.importer.logoStoragePath) {
      _resolveLogo();
    }
  }

  Future<void> _resolveLogo() async {
    final path = widget.importer.logoStoragePath?.trim();
    if (path == null || path.isEmpty) {
      if (mounted) setState(() => _logoUrl = null);
      return;
    }
    try {
      final url = await SupabaseService.createSignedUrlForProfileLogo(path);
      if (mounted) setState(() => _logoUrl = url);
    } catch (_) {
      if (mounted) setState(() => _logoUrl = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final name = widget.importer.businessName.trim().isEmpty
        ? 'Sin nombre comercial'
        : widget.importer.businessName.trim();
    final initials = name
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .take(2)
        .map((e) => e[0].toUpperCase())
        .join();
    final location = widget.importer.ubicacionLine;

    final menu = B2bDataRowActionsMenu(
      actions: [
        B2bDataRowAction(
          id: 'open',
          label: widget.published ? 'Ver catálogo' : 'Sin catálogo publicado',
          glyph: LucideGlyph.store,
          enabled: widget.onOpenCatalog != null,
        ),
      ],
      onSelected: (_) => widget.onOpenCatalog?.call(),
    );

    return B2bDataTableZebraRow(
      zebra: widget.zebra,
      isLast: widget.isLast,
      onTap: widget.onOpenCatalog,
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: theme.brandContainer,
                  backgroundImage:
                      _logoUrl != null ? NetworkImage(_logoUrl!) : null,
                  child: _logoUrl == null
                      ? Text(
                          initials.isEmpty ? '?' : initials,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: theme.brand,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              location,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: theme.textSecondary,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: B2bDataStatusBadge(
                label: widget.published ? 'Publicado' : 'Sin catálogo',
                background:
                    widget.published ? theme.successBg : theme.surfaceSubtle,
                foreground:
                    widget.published ? theme.successFg : theme.textMuted,
              ),
            ),
          ),
          SizedBox(width: 48, child: menu),
        ],
      ),
    );
  }
}

class _UserActivityRow extends StatelessWidget {
  const _UserActivityRow({
    required this.row,
    required this.zebra,
    required this.isLast,
  });

  final AdminUserActivityRowModel row;
  final bool zebra;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final location = [
      if ((row.ciudad ?? '').trim().isNotEmpty) row.ciudad!.trim(),
      if ((row.estado ?? '').trim().isNotEmpty) row.estado!.trim(),
    ].join(', ');
    final title = row.businessName?.trim().isNotEmpty == true
        ? row.businessName!.trim()
        : 'Sin nombre comercial';
    final initials = title
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .take(2)
        .map((e) => e[0].toUpperCase())
        .join();
    final rif = (row.rif ?? '').trim();
    final subtitle = [
      if (rif.isNotEmpty) rif,
      if (location.isNotEmpty) location,
    ].join(' · ');
    final role = _activityRoleStyle(row.role, theme);

    final menu = B2bDataRowActionsMenu(
      actions: [
        B2bDataRowAction(
          id: 'copy-name',
          label: 'Copiar nombre',
          glyph: LucideGlyph.user,
        ),
        B2bDataRowAction(
          id: 'copy-rif',
          label: 'Copiar RIF',
          glyph: LucideGlyph.copy,
          enabled: rif.isNotEmpty,
        ),
      ],
      onSelected: (id) {
        switch (id) {
          case 'copy-name':
            _copyValue(context, title, 'Nombre copiado');
          case 'copy-rif':
            _copyValue(context, rif, 'RIF copiado');
        }
      },
    );

    return B2bDataTableZebraRow(
      zebra: zebra,
      isLast: isLast,
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: theme.brandContainer,
                  child: Text(
                    initials.isEmpty ? '?' : initials,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: theme.brand,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.textPrimary,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: B2bDataStatusBadge(
                label: role.label,
                background: role.background,
                foreground: role.foreground,
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: _ActivityKpiLine(row: row),
          ),
          Expanded(
            flex: 3,
            child: Text(
              row.lastLoginAt == null
                  ? 'Sin ingresos'
                  : 'Último ingreso: ${formatEsShortDateTime(row.lastLoginAt)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                height: 1.35,
                color: theme.textSecondary,
              ),
            ),
          ),
          SizedBox(width: 48, child: menu),
        ],
      ),
    );
  }
}

({String label, Color foreground, Color background}) _activityRoleStyle(
  String? role,
  B2BThemeExtension theme,
) {
  switch (role?.trim().toLowerCase()) {
    case 'importador':
      return (
        label: 'Importador',
        foreground: theme.brand,
        background: theme.brandContainer,
      );
    case 'aliado':
      return (
        label: 'Minorista',
        foreground: theme.successFg,
        background: theme.successBg,
      );
    case 'mayorista':
      return (
        label: 'Mayorista',
        foreground: theme.textPrimary,
        background: theme.surfaceSubtle,
      );
    default:
      return (
        label: ProfileRoleLabels.labelEs(role),
        foreground: theme.textSecondary,
        background: theme.surfaceSubtle,
      );
  }
}

class _ActivityKpiLine extends StatelessWidget {
  const _ActivityKpiLine({required this.row});

  final AdminUserActivityRowModel row;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final base = TextStyle(
      fontSize: 12,
      height: 1.35,
      fontWeight: FontWeight.w500,
      color: theme.textSecondary,
    );
    final strong = base.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.textPrimary,
    );

    TextSpan metric(String value, String label) {
      return TextSpan(
        children: [
          TextSpan(text: value, style: strong),
          TextSpan(text: ' $label'),
        ],
      );
    }

    return Text.rich(
      TextSpan(
        style: base,
        children: [
          metric('${row.loginCountPeriod}', 'Ingresos'),
          const TextSpan(text: ' • '),
          metric('${row.ordersCountPeriod}', row.ordersLabel),
          const TextSpan(text: ' • '),
          metric('${row.ordersDeliveredPeriod}', 'Entregados'),
          const TextSpan(text: ' • '),
          metric('${row.ordersInProgressPeriod}', 'En curso'),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

Future<void> _copyValue(BuildContext context, String value, String message) async {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return;
  await copyWithAdminNotice(
    context,
    value: trimmed,
    confirmation: message,
  );
}
