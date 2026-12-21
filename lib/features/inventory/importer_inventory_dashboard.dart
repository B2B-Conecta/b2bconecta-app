import 'package:motolink_pro_app/core/layout/glass_dropdown_form_field.dart';
import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:motolink_pro_app/features/catalog/catalog_browse_layout.dart';

import 'catalog_import/catalog_import_mapping.dart';
import 'catalog_import/catalog_import_result.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/importer_store_share_link.dart';
import 'package:motolink_pro_app/features/catalog/product_share_sheet.dart';
import 'package:motolink_pro_app/features/catalog/share_qr_sheet.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'importer_product_edit_screen.dart';
import 'inventory_qr_screen.dart';
import 'inventory_combined_minimums_screen.dart';
import 'inventory_web_link.dart';
import 'catalog_document_reader.dart';
import 'excel_catalog_service.dart';
import 'flexible_catalog_import_service.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'importer_bulk_photos_screen.dart';
import 'importer_flexible_import_screen.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/adaptive_admin_sheet.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_metrics.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_search.dart';
import 'package:motolink_pro_app/core/widgets/importer_mobile_header.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/layout/list_page_bar.dart';
import 'package:motolink_pro_app/core/utils/excel_file_export.dart';
import 'package:motolink_pro_app/core/utils/document_pick_utils.dart';
import 'importer_inventory_layout.dart';
import 'inventory_product_tile.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'product_delete_outcome_sheet.dart';
import 'product_delete_result.dart';
import 'product_images.dart';

part 'importer_inventory_mobile.dart';

enum _InventorySelectionMode { none, visibility, delete }

/// Gestión de productos, precios, stock y publicación del importador.
class ImporterInventoryDashboard extends StatefulWidget {
  const ImporterInventoryDashboard({
    super.key,
    this.mobileProfile,
    this.onMessagesTap,
    this.onNotificationTap,
    this.unreadMessages = 0,
    this.unreadNotifications = 0,
  });

  final ProfileModel? mobileProfile;
  final VoidCallback? onMessagesTap;
  final VoidCallback? onNotificationTap;
  final int unreadMessages;
  final int unreadNotifications;

  @override
  State<ImporterInventoryDashboard> createState() =>
      _ImporterInventoryDashboardState();
}

class _ImporterInventoryDashboardState
    extends State<ImporterInventoryDashboard> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _inventoryScrollController = ScrollController();
  Future<InventoryMetrics>? _metricsFuture;
  Future<List<PartModel>>? _partsFuture;
  final List<PartModel> _loadedParts = <PartModel>[];
  int _productPageIndex = 0;
  int _productPageSize = listPageSizeOptions.first;
  int _inventoryRequestId = 0;
  bool _hasMoreInventory = true;
  bool _loadingMoreInventory = false;

  /// Productos que coinciden con la búsqueda y los filtros, no solo el lote cargado.
  int? _matchingTotal;
  String _categoryFilter = 'Todas';
  String _sourceSupplierFilter = '';
  bool _filterLowStock = false;
  bool _filterOutOfStock = false;
  bool _filterInStock = false;
  bool _filterHidden = false;
  bool _filterActiveOnly = false;
  ProductPhotoListFilter _photoFilter = ProductPhotoListFilter.all;
  _InventorySelectionMode _selectionMode = _InventorySelectionMode.none;
  bool _pagoSoloDivisas = false;
  ProfileModel? _priorityProfile;

  bool get _sourceSegmentationEnabled =>
      _priorityProfile?.sourceSupplierSegmentation == true;
  bool get _bulkPublishMarkupColumnEnabled =>
      _priorityProfile?.platformCatalogMarkupBulkColumnEnabled == true;
  final Set<String> _selectedIds = <String>{};
  final Set<String> _togglingProductIds = <String>{};

  bool get _inSelectionMode => _selectionMode != _InventorySelectionMode.none;

  @override
  void initState() {
    super.initState();
    _reload();
    _loadImporterPagoPolicy();
    MainShellTabController.registerImporterInventoryReload(_reload);
    MainShellTabController.importerInventoryRequest
        .addListener(_onInventoryRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onInventoryRequest());
  }

  Future<void> _loadImporterPagoPolicy() async {
    try {
      final profile = await SupabaseService.fetchMyProfile();
      if (!mounted) return;
      setState(() {
        _pagoSoloDivisas = profile?.pagoSoloDivisas ?? false;
        _priorityProfile = profile;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    MainShellTabController.registerImporterInventoryReload(null);
    MainShellTabController.importerInventoryRequest
        .removeListener(_onInventoryRequest);
    _searchController.dispose();
    _searchFocus.dispose();
    _inventoryScrollController.dispose();
    super.dispose();
  }

  void _reload() => _reloadInventory();

  double? _keptInventoryOffset;

  void _reloadInventory(
      {bool preserveScroll = false, bool refreshMetrics = true}) {
    final kept = preserveScroll && _inventoryScrollController.hasClients
        ? _inventoryScrollController.offset
        : null;
    _keptInventoryOffset = kept;
    setState(() {
      if (!preserveScroll) {
        _loadedParts.clear();
        _matchingTotal = null;
      }
      _productPageIndex = 0;
      _hasMoreInventory = true;
      if (refreshMetrics) {
        _metricsFuture = SupabaseService.fetchMyInventoryMetrics();
      }
      _partsFuture = _fetchInventoryPage(
        reset: true,
        preserveScroll: preserveScroll,
      );
    });
  }

  void _restoreInventoryOffset() {
    final kept = _keptInventoryOffset;
    if (kept == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_inventoryScrollController.hasClients) return;
      final max = _inventoryScrollController.position.maxScrollExtent;
      _inventoryScrollController.jumpTo(kept.clamp(0.0, max));
      _keptInventoryOffset = null;
    });
  }

  Future<List<PartModel>> _fetchInventoryPage({
    required bool reset,
    bool preserveScroll = false,
    bool restoreScroll = true,
  }) async {
    final requestId = reset ? ++_inventoryRequestId : _inventoryRequestId;
    if (reset && !preserveScroll) {
      _loadedParts.clear();
      _hasMoreInventory = true;
      if (_inventoryScrollController.hasClients) {
        _inventoryScrollController.jumpTo(0);
      }
    }
    if (reset && preserveScroll) {
      _hasMoreInventory = true;
    }
    if (!_hasMoreInventory) {
      return List<PartModel>.unmodifiable(_loadedParts);
    }

    final searchQuery = _searchController.text;
    final category = _categoryFilter;
    final sourceSupplier = _sourceSegmentationEnabled
        ? _sourceSupplierFilter.trim()
        : '';
    final onlyLowStock = _filterLowStock;
    final onlyOutOfStock = _filterOutOfStock;
    final onlyInactive = _filterHidden;
    final onlyActive = _filterActiveOnly;
    final onlyInStock = _filterInStock;
    final photoFilter = _photoFilter;
    final countFuture = reset
        ? SupabaseService.countMyInventory(
            searchQuery: searchQuery,
            category: category,
            sourceSupplierName:
                sourceSupplier.isEmpty ? null : sourceSupplier,
            onlyLowStock: onlyLowStock,
            onlyOutOfStock: onlyOutOfStock,
            onlyInStock: onlyInStock,
            onlyInactive: onlyInactive,
            onlyActive: onlyActive,
            photoFilter: photoFilter,
          ).then<int?>((value) => value).catchError((_) => null)
        : null;
    final batch = await SupabaseService.fetchMyInventory(
      limit: ImporterInventoryLayout.pageSize,
      offset: reset ? 0 : _loadedParts.length,
      searchQuery: searchQuery,
      category: category,
      sourceSupplierName: sourceSupplier.isEmpty ? null : sourceSupplier,
      onlyLowStock: onlyLowStock,
      onlyOutOfStock: onlyOutOfStock,
      onlyInStock: onlyInStock,
      onlyInactive: onlyInactive,
      onlyActive: onlyActive,
      photoFilter: photoFilter,
    );
    int? matching = _matchingTotal;
    if (countFuture != null) {
      try {
        matching = await countFuture;
      } catch (_) {
        matching = null;
      }
    }
    if (!mounted || requestId != _inventoryRequestId) {
      return List<PartModel>.unmodifiable(_loadedParts);
    }
    if (reset) _matchingTotal = matching;
    _hasMoreInventory = inventoryHasMore(
      loaded: reset ? batch.length : _loadedParts.length + batch.length,
      batchLength: batch.length,
      fetchSize: ImporterInventoryLayout.pageSize,
      matching: reset ? matching : _matchingTotal,
    );
    if (reset) {
      _loadedParts
        ..clear()
        ..addAll(batch);
    } else {
      _loadedParts.addAll(batch);
    }
    if (preserveScroll && restoreScroll) _restoreInventoryOffset();
    if (mounted && requestId == _inventoryRequestId) setState(() {});
    return List<PartModel>.unmodifiable(_loadedParts);
  }

  List<PartModel> get _pageParts => sliceListPage(
        items: _loadedParts,
        pageIndex: _productPageIndex,
        pageSize: _productPageSize,
      );

  Future<void> _openProductPage(int index) async {
    final needed = (index + 1) * _productPageSize;
    while (mounted && _hasMoreInventory && _loadedParts.length < needed) {
      final before = _loadedParts.length;
      await _loadMoreInventory();
      if (_loadedParts.length == before) break;
    }
    if (!mounted) return;
    setState(() {
      _productPageIndex = clampListPageIndex(
        pageIndex: index,
        total: _loadedParts.length,
        pageSize: _productPageSize,
      );
    });
  }

  Future<void> _loadMoreInventory() async {
    if (_loadingMoreInventory || !_hasMoreInventory) return;
    setState(() => _loadingMoreInventory = true);
    try {
      await _fetchInventoryPage(reset: false);
      if (!mounted) return;
      setState(() {});
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudieron cargar más productos.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _loadingMoreInventory = false);
      } else {
        _loadingMoreInventory = false;
      }
    }
  }

  Future<void> _pullToRefresh() async {
    _reload();
    final pending = _partsFuture;
    if (pending != null) await pending;
  }

  double _listBottomPaddingFor(double width) =>
      ImporterInventoryLayout.listBottomPadding(
        width: width,
        bulkMode: _inSelectionMode,
        deleteOnly: _selectionMode == _InventorySelectionMode.delete,
      );

  String _productDeleteLabel(PartModel part) {
    final name = part.nombre.trim();
    if (name.isNotEmpty) return name;
    final sku = part.sku?.trim();
    if (sku != null && sku.isNotEmpty) return sku;
    return 'Producto';
  }

  Future<bool> _confirmDeleteDialog({
    required List<PartModel> products,
  }) async {
    if (products.isEmpty) return false;
    final count = products.length;
    final scrollable = count > 3;
    final result = await showAdaptiveAdminSheet<bool>(
      context: context,
      draggable: scrollable,
      initialChildSize: count > 8 ? 0.82 : 0.68,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (ctx, scroll) {
        final bottom = MediaQuery.viewInsetsOf(ctx).bottom;
        final list = ListView.separated(
          controller: scroll,
          shrinkWrap: !scrollable,
          physics: scrollable ? null : const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          itemCount: products.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (_, index) {
            final part = products[index];
            final sku = part.sku?.trim();
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _productThumbnail(part, desktop: false),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _productDeleteLabel(part),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          height: 1.25,
                        ),
                      ),
                      if (sku != null && sku.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'SKU $sku',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        );

        return Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 12 + bottom),
          child: Column(
            mainAxisSize: scrollable ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                count == 1 ? 'Eliminar producto' : 'Eliminar $count productos',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Se quitan del inventario y del catálogo. No se puede deshacer.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              if (scrollable) Expanded(child: list) else list,
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(count == 1 ? 'Eliminar' : 'Eliminar $count'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        );
      },
    );
    return result ?? false;
  }

  List<PartModel> _partsByIds(Iterable<String> ids) {
    final byId = {for (final part in _loadedParts) part.id: part};
    return [
      for (final id in ids)
        if (byId[id] != null) byId[id]!,
    ];
  }

  Future<void> _applyDeleteResult(ProductDeleteBatchResult result) async {
    if (!mounted) return;
    if (result.hasDeleted) {
      setState(() {
        _selectedIds.removeWhere(result.deletedIds.contains);
        if (_selectedIds.isEmpty) {
          _selectionMode = _InventorySelectionMode.none;
        }
      });
      _reload();
    }

    if (result.hasBlocked) {
      final action = await showProductDeleteOutcomeSheet(
        context: context,
        result: result,
      );
      if (!mounted) return;
      if (action == ProductDeleteOutcomeAction.pauseBlocked) {
        await _pauseBlockedProducts(result.blockedIds);
      }
      return;
    }

    if (result.hasDeleted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.deletedCount == 1
                ? 'Producto eliminado.'
                : '${result.deletedCount} productos eliminados.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _pauseBlockedProducts(List<String> ids) async {
    final targets = ids.where((id) => id.isNotEmpty).toList();
    if (targets.isEmpty) return;
    try {
      await SupabaseService.setProductsActiveBulk(
        productIds: targets,
        isActive: false,
      );
      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            targets.length == 1
                ? 'Producto pausado. Ya no aparece en el catálogo.'
                : '${targets.length} productos pausados. Ya no aparecen en el catálogo.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo pausar: $e')),
      );
    }
  }

  Future<void> _deleteSingle(PartModel part) async {
    final ok = await _confirmDeleteDialog(products: [part]);
    if (!ok || !mounted) return;
    try {
      final result = await SupabaseService.deleteProduct(
        productId: part.id,
        label: _productDeleteLabel(part),
      );
      if (!mounted) return;
      await _applyDeleteResult(result);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo eliminar: $e')),
      );
    }
  }

  Future<void> _deleteSelectedBulk() async {
    if (_selectedIds.isEmpty) return;
    final products = _partsByIds(_selectedIds);
    if (products.isEmpty) return;
    final ok = await _confirmDeleteDialog(products: products);
    if (!ok || !mounted) return;
    final ids = products.map((part) => part.id).toList();
    final labels = {
      for (final part in products) part.id: _productDeleteLabel(part),
    };
    try {
      final result = await SupabaseService.deleteProductsBulk(
        productIds: ids,
        labelsById: labels,
      );
      if (!mounted) return;
      await _applyDeleteResult(result);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo eliminar: $e')),
      );
    }
  }

  Future<void> _startBulkPhotos() async {
    final result = await ImporterBulkPhotosScreen.open(context);
    if (!mounted || result == null) return;
    if (result.updated > 0) {
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Fotos: ${result.updated} producto(s) actualizado(s).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _exportRegisteredInventory() async {
    try {
      final parts = await SupabaseService.fetchMyInventory(limit: 2000);
      if (parts.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No tienes productos registrados para exportar.'),
          ),
        );
        return;
      }
      final bytes = ExcelCatalogService.buildInventoryExportBytes(
        parts,
        includeSourceSupplier: _sourceSegmentationEnabled,
        includePublishMarkup: _bulkPublishMarkupColumnEnabled,
        effectivePublishMarkupPct: _priorityProfile?.platformCatalogMarkupPct,
      );
      final result = await saveExcelForExport(
        name: 'b2bconecta_inventario',
        bytes: bytes,
      );
      if (!mounted) return;
      if (result == ExcelExportResult.cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Exportación de inventario cancelada.')),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            excelExportSavedMessage(
              'Inventario exportado (${parts.length} producto(s)).',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo exportar el inventario: $e')),
      );
    }
  }

  Future<void> _showHelpDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final maxH = MediaQuery.sizeOf(ctx).height * 0.72;
        return AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Carga masiva, en 4 pasos',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
              ),
              const SizedBox(height: 6),
              Text(
                'Sube tu listado, revisa las columnas y publica. '
                'Las tiendas verán el catálogo al instante.',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _helpGuideStep(
                      step: '1',
                      icon: Icons.upload_file_outlined,
                      title: 'Elige tu archivo',
                      body:
                          'Sube el Excel o CSV de tu ERP (Profit, Saint, etc.) '
                          'o descarga la plantilla lista para llenar.',
                    ),
                    _helpGuideStep(
                      step: '2',
                      icon: Icons.view_column_outlined,
                      title: 'Confirma las columnas',
                      body: 'B2B Conecta propone SKU, nombre, precio y stock. '
                          'Si Admin habilitó segmentación, mapea también '
                          'proveedor_tercero (origen interno). '
                          'El resto puede quedar como dato interno.',
                    ),
                    _helpGuideStep(
                      step: '3',
                      icon: Icons.storefront_outlined,
                      title: 'Importa y decide la visibilidad',
                      body:
                          'Puedes elegir pausados o visibles para códigos nuevos, '
                          'o fijarlo fila a fila con la columna activo (si/no). '
                          'Vacío en un SKU existente no cambia su visibilidad.',
                    ),
                    _helpGuideStep(
                      step: '4',
                      icon: Icons.photo_library_outlined,
                      title: 'Añade fotos (opcional)',
                      body: 'ZIP con el nombre del SKU de cada producto: '
                          'ACE-4.jpg, ACE-4_2.jpg, ACE-4_3.jpg (máx. 3). '
                          'En variantes, usa el SKU de cada opción.',
                      isLast: true,
                    ),
                    _helpCallout(
                      icon: Icons.layers_outlined,
                      title: 'Varias presentaciones, una ficha',
                      body:
                          'Mismo parent_sku en varias filas. Un eje: atributo + '
                          'valor_atributo. Varios ejes (talla y color): columna '
                          'atributos, ej. Tamaño:M|Color:Rojo. Cada combinación '
                          'es un SKU; en la vitrina sale una tarjeta con selectores.',
                    ),
                    const SizedBox(height: 10),
                    _helpCallout(
                      icon: Icons.download_outlined,
                      title: 'Edita lo que ya tienes',
                      body:
                          '«Exportar inventario» descarga b2bconecta_inventario.xlsx '
                          'con cantidad_minima, variantes e imagen. Edítalo y '
                          'vuelve a cargarlo.',
                    ),
                    const SizedBox(height: 10),
                    _helpCallout(
                      icon: Icons.tune_outlined,
                      title: 'Pedido mínimo a tu medida',
                      body: 'Si dejas cantidad_minima vacía, queda en 5. '
                          'Si pones 1, 2 u otro valor, esa cantidad manda.',
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Listo'),
            ),
          ],
        );
      },
    );
  }

  Widget _helpGuideStep({
    required String step,
    required IconData icon,
    required String title,
    required String body,
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 14 : 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.brandBlue.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                MaterialLucideIcon(icon, size: 20, color: AppColors.brandBlue),
                Positioned(
                  right: 2,
                  top: 2,
                  child: Container(
                    width: 14,
                    height: 14,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.brandBlue,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      step,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _helpCallout({
    required IconData icon,
    required String title,
    required String body,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.brandBlueContainer.withOpacity(0.35),
        borderRadius: AppDecorations.radius12,
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MaterialLucideIcon(icon, size: 20, color: AppColors.brandBlue),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _downloadImportTemplate() async {
    final wide = MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    final theme = B2BThemeExtension.of(context);
    Widget choices(BuildContext ctx) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Plantilla',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
          ListTile(
            leading: const MaterialLucideIcon(Icons.table_chart_outlined),
            title: const Text('Excel (.xlsx)'),
            subtitle: const Text('Mínimo, variantes e imagen'),
            onTap: () => Navigator.pop(ctx, 'xlsx'),
          ),
          ListTile(
            leading: const MaterialLucideIcon(Icons.description_outlined),
            title: const Text('CSV (.csv)'),
            subtitle: const Text('Mismo layout, separado por coma'),
            onTap: () => Navigator.pop(ctx, 'csv'),
          ),
          const SizedBox(height: 8),
        ],
      );
    }

    final String? choice;
    if (wide) {
      choice = await showDialog<String>(
        context: context,
        barrierColor: theme.textPrimary.withOpacity(0.45),
        builder: (ctx) => Dialog(
          backgroundColor: theme.dialogSurface,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: choices(ctx),
          ),
        ),
      );
    } else {
      choice = await showModalBottomSheet<String>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        backgroundColor: theme.dialogSurface,
        builder: (ctx) => SafeArea(child: choices(ctx)),
      );
    }
    if (choice == null || !mounted) return;
    try {
      if (choice == 'csv') {
        final result = await saveCsvForExport(
          name: 'b2bconecta_plantilla_inventario',
          bytes: ExcelCatalogService.buildCsvTemplateBytes(
            includeSourceSupplier: _sourceSegmentationEnabled,
            includePublishMarkup: _bulkPublishMarkupColumnEnabled,
            effectivePublishMarkupPct:
                _priorityProfile?.platformCatalogMarkupPct,
          ),
        );
        if (!mounted) return;
        if (result == ExcelExportResult.cancelled) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              excelExportSavedMessage('Plantilla CSV descargada.'),
            ),
          ),
        );
        return;
      }
      final result = await saveExcelForExport(
        name: 'b2bconecta_plantilla_inventario',
        bytes: ExcelCatalogService.buildTemplateBytes(
          includeSourceSupplier: _sourceSegmentationEnabled,
          includePublishMarkup: _bulkPublishMarkupColumnEnabled,
          effectivePublishMarkupPct:
              _priorityProfile?.platformCatalogMarkupPct,
        ),
      );
      if (!mounted) return;
      if (result == ExcelExportResult.cancelled) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            excelExportSavedMessage('Plantilla Excel descargada.'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo descargar la plantilla: $e')),
      );
    }
  }

  Future<CatalogDocumentSheet?> _readCatalogSheet(
      PickedDocumentBytes file) async {
    final progress = ValueNotifier('Leyendo ${file.fileName}…');
    final navigator = Navigator.of(context, rootNavigator: true);
    DialogRoute<void>? route;
    route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: B2BThemeExtension.of(context).textPrimary.withOpacity(0.35),
      builder: (_) => PopScope(
        canPop: false,
        child: _CatalogReadProgressDialog(
          fileName: file.fileName,
          progress: progress,
          onCancel: () {
            final current = route;
            if (current != null && current.isActive) {
              navigator.removeRoute(current);
            }
          },
        ),
      ),
    );
    navigator.push(route);
    final activeRoute = route;
    var cancelled = false;
    Object? failure;
    List<CatalogDocumentSheet> sheets = const [];
    try {
      sheets = await readCatalogDocument(file.bytes, file.fileName, (message) {
        if (activeRoute.isActive) progress.value = message;
      });
    } catch (error) {
      failure = error;
    } finally {
      cancelled = !activeRoute.isActive;
      if (activeRoute.isActive) navigator.removeRoute(activeRoute);
      await activeRoute.completed;
      progress.dispose();
    }
    if (cancelled || !mounted) return null;
    if (failure != null) throw failure;
    if (sheets.isEmpty) {
      throw const FormatException(
          'El documento no contiene una tabla utilizable.');
    }
    if (sheets.length == 1) return sheets.single;
    return showDialog<CatalogDocumentSheet>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Selecciona una hoja o tabla'),
        children: [
          for (final sheet in sheets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, sheet),
              child: Text(sheet.name),
            ),
        ],
      ),
    );
  }

  Future<void> _startBulkImport() async {
    final picked = await pickSpreadsheetFile();
    if (picked == null) return;
    var bytes = picked.bytes;
    if (bytes.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudieron leer los datos del archivo. Prueba otra vez.',
          ),
        ),
      );
      return;
    }

    final name = picked.fileName;
    final ext = name.split('.').last.toLowerCase();
    CatalogDocumentSheet? sheet;
    late CatalogImportFileMeta fileMeta;
    late CatalogImportPreview preview;
    while (true) {
      try {
        if (ext == 'xls' || ext == 'pdf') {
          if (!mounted) return;
          sheet = await _readCatalogSheet(picked);
          if (sheet == null || !mounted) return;
          bytes = sheet.csv;
        }
        final prepared = FlexibleCatalogImportService.prepareFile(
          bytes: bytes,
          meta: CatalogImportFileMeta(
            name: name,
            format: ext == 'csv' || sheet != null
                ? CatalogImportFileFormat.csv
                : CatalogImportFileFormat.xlsx,
          ),
          detectHeader: sheet == null,
          sampleRowCount: FlexibleCatalogImportService.mappingPreviewRowCount,
        );
        fileMeta = prepared.file;
        preview = prepared.preview;
        if (preview.headers.isEmpty) {
          throw const FormatException('El archivo no tiene cabeceras.');
        }
        break;
      } catch (e) {
        if (!mounted) return;
        final theme = B2BThemeExtension.of(context);
        final retry = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: theme.dialogSurface,
            title: Text(
              'No se pudo leer el archivo',
              style: TextStyle(color: theme.textPrimary),
            ),
            content: Text(
              'No se importó nada. El archivo sigue seleccionado.\n$e',
              style: TextStyle(color: theme.textSecondary),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cerrar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        );
        if (retry != true || !mounted) return;
      }
    }

    if (!mounted) return;

    final importResult = await ImporterFlexibleImportScreen.open(
      context,
      fileName: name,
      bytes: bytes,
      fileMeta: fileMeta,
      preview: preview,
      pagoSoloDivisas: _pagoSoloDivisas,
      documentPhotos: sheet == null
          ? null
          : (sheet: sheet.name, photos: sheet.photos, issues: sheet.notices),
      sourceRowOffset: sheet?.headerOffset ?? 0,
    );

    if (!mounted || importResult == null) return;
    if (!importResult.dryRun && importResult.successCount > 0) {
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Carga masiva: ${importResult.inserted} nuevo(s), '
            '${importResult.updated} actualizado(s).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  ImporterInventoryEditNav? _listNavFor(PartModel part) {
    final index = _loadedParts.indexWhere((item) => item.id == part.id);
    if (index < 0) return null;
    final total = _matchingTotal ?? _loadedParts.length;
    if (total <= 0) return null;
    return ImporterInventoryEditNav(
      index: index,
      total: total,
      resolveAdjacent: (delta) => _adjacentInventoryPart(part.id, delta),
    );
  }

  /// Alinea el paginador de la lista con el producto activo en el editor.
  void _syncListPageToPart(PartModel part) {
    final index = _loadedParts.indexWhere((item) => item.id == part.id);
    if (index < 0 || _productPageSize <= 0) return;
    _productPageIndex = clampListPageIndex(
      pageIndex: index ~/ _productPageSize,
      total: _pagerTotal > 0 ? _pagerTotal : _loadedParts.length,
      pageSize: _productPageSize,
    );
  }

  Future<PartModel?> _adjacentInventoryPart(String currentId, int delta) async {
    var index = _loadedParts.indexWhere((part) => part.id == currentId);
    if (index < 0) return null;
    final target = index + delta;
    if (target < 0) return null;
    while (mounted && target >= _loadedParts.length && _hasMoreInventory) {
      final before = _loadedParts.length;
      await _loadMoreInventory();
      if (_loadedParts.length == before) break;
    }
    final total = _matchingTotal ?? _loadedParts.length;
    if (target < 0 || target >= _loadedParts.length || target >= total) {
      return null;
    }
    return _loadedParts[target];
  }

  Future<void> _reloadPreservingListContext({PartModel? focusPart}) async {
    if (focusPart != null) _syncListPageToPart(focusPart);
    final pageIndex = _productPageIndex;
    final pageSize = _productPageSize;
    final kept = _inventoryScrollController.hasClients
        ? _inventoryScrollController.offset
        : null;
    _keptInventoryOffset = kept;
    late final Future<List<PartModel>> future;
    setState(() {
      _matchingTotal = null;
      _hasMoreInventory = true;
      _metricsFuture = SupabaseService.fetchMyInventoryMetrics();
      future = _refetchKeepingPage(pageIndex: pageIndex, pageSize: pageSize);
      _partsFuture = future;
    });
    await future;
  }

  Future<List<PartModel>> _refetchKeepingPage({
    required int pageIndex,
    required int pageSize,
  }) async {
    final keptOffset = _keptInventoryOffset;
    await _fetchInventoryPage(
      reset: true,
      preserveScroll: true,
      restoreScroll: false,
    );
    final needed = (pageIndex + 1) * pageSize;
    while (mounted && _hasMoreInventory && _loadedParts.length < needed) {
      final before = _loadedParts.length;
      await _loadMoreInventory();
      if (_loadedParts.length == before) break;
    }
    if (!mounted) {
      return List<PartModel>.unmodifiable(_loadedParts);
    }
    setState(() {
      _productPageIndex = clampListPageIndex(
        pageIndex: pageIndex,
        total: _pagerTotal,
        pageSize: pageSize,
      );
    });
    _keptInventoryOffset = keptOffset;
    _restoreInventoryOffset();
    return List<PartModel>.unmodifiable(_loadedParts);
  }

  Future<void> _openEditor(PartModel? part) async {
    if (part != null) _syncListPageToPart(part);
    final saved = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => part == null
            ? const ImporterProductEditScreen()
            : ImporterProductEditSession(
                initial: part,
                listNavFor: _listNavFor,
                onProductFocused: _syncListPageToPart,
              ),
      ),
    );
    if (!mounted || saved == null || saved == false) return;
    final focus = saved is PartModel ? saved : part;
    await _reloadPreservingListContext(focusPart: focus);
  }

  void _setSelectionMode(_InventorySelectionMode mode) {
    setState(() {
      if (_selectionMode != mode) _selectedIds.clear();
      _selectionMode = mode;
      if (mode == _InventorySelectionMode.none) _selectedIds.clear();
    });
  }

  Future<void> _toggleSelectAllProducts() async {
    while (mounted && _hasMoreInventory) {
      final before = _loadedParts.length;
      await _loadMoreInventory();
      if (!mounted || _loadedParts.length == before) break;
    }
    if (!mounted || _loadedParts.isEmpty) return;
    setState(() {
      final ids = _loadedParts.map((part) => part.id);
      final allSelected =
          _loadedParts.every((part) => _selectedIds.contains(part.id));
      if (allSelected) {
        _selectedIds.removeAll(ids);
      } else {
        _selectedIds.addAll(ids);
      }
    });
  }

  void _toggleRowSelected(PartModel p) {
    setState(() {
      if (_selectedIds.contains(p.id)) {
        _selectedIds.remove(p.id);
      } else {
        _selectedIds.add(p.id);
      }
    });
  }

  void _patchLoadedPartActive(String id, bool isActive) {
    final i = _loadedParts.indexWhere((part) => part.id == id);
    if (i < 0) return;
    _loadedParts[i] = _loadedParts[i].copyWith(isActive: isActive);
  }

  /// Si el filtro activo ya no admite el producto, lo saca de la lista local
  /// sin reiniciar página ni scroll.
  void _dropLoadedPartIfFilteredOut(String id, bool isActive) {
    final excludedByFilter =
        (_filterActiveOnly && !isActive) || (_filterHidden && isActive);
    if (!excludedByFilter) return;
    final removed = _loadedParts.any((part) => part.id == id);
    _loadedParts.removeWhere((part) => part.id == id);
    _selectedIds.remove(id);
    if (removed && _matchingTotal != null && _matchingTotal! > 0) {
      _matchingTotal = _matchingTotal! - 1;
      _hasMoreInventory = _loadedParts.length < _matchingTotal!;
    }
    _productPageIndex = clampListPageIndex(
      pageIndex: _productPageIndex,
      total: _pagerTotal,
      pageSize: _productPageSize,
    );
  }

  int get _pagerTotal => inventoryPagerTotal(
        loaded: _loadedParts.length,
        matching: _matchingTotal,
      );

  bool get _productFiltersActive =>
      _filterOutOfStock ||
      _filterInStock ||
      _filterLowStock ||
      _filterHidden ||
      _filterActiveOnly ||
      _photoFilter != ProductPhotoListFilter.all ||
      _categoryFilter != 'Todas' ||
      _sourceSupplierFilter.trim().isNotEmpty;

  bool get _inventoryFiltersActive =>
      _productFiltersActive || _searchController.text.trim().isNotEmpty;

  void _refreshInventoryMetricsQuietly() {
    _metricsFuture = SupabaseService.fetchMyInventoryMetrics();
  }

  Future<void> _applyBulkVisibility({required bool isActive}) async {
    if (_selectedIds.isEmpty) return;
    final ids = _selectedIds.toList();
    final previousById = <String, bool>{
      for (final part in _loadedParts)
        if (ids.contains(part.id)) part.id: part.isActive,
    };

    setState(() {
      for (final id in ids) {
        _patchLoadedPartActive(id, isActive);
      }
      _selectedIds.clear();
      _selectionMode = _InventorySelectionMode.none;
    });

    try {
      await SupabaseService.setProductsActiveBulk(
        productIds: ids,
        isActive: isActive,
      );
      if (!mounted) return;
      setState(() {
        for (final id in ids) {
          _dropLoadedPartIfFilteredOut(id, isActive);
        }
        _refreshInventoryMetricsQuietly();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isActive
                ? 'Visibilidad activada en ${ids.length} productos.'
                : '${ids.length} productos pausados. Ya no se ven en las tiendas.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        for (final entry in previousById.entries) {
          _patchLoadedPartActive(entry.key, entry.value);
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo actualizar: $e')),
      );
    }
  }

  Future<void> _toggleActive(PartModel part, bool value) async {
    if (part.isActive == value) return;
    final previous = part.isActive;

    setState(() {
      _togglingProductIds.add(part.id);
      _patchLoadedPartActive(part.id, value);
    });

    try {
      await SupabaseService.setProductActive(
        productId: part.id,
        isActive: value,
      );
      if (!mounted) return;
      setState(() {
        _dropLoadedPartIfFilteredOut(part.id, value);
        _refreshInventoryMetricsQuietly();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _patchLoadedPartActive(part.id, previous);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo actualizar: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _togglingProductIds.remove(part.id));
      }
    }
  }

  Widget _productThumbnail(PartModel p, {required bool desktop}) {
    final size = desktop ? 72.0 : 56.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: size,
        height: size,
        child: p.coverImageUrl != null && p.coverImageUrl!.isNotEmpty
            ? Image.network(
                p.coverImageUrl!,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => _thumbPlaceholder(),
              )
            : _thumbPlaceholder(),
      ),
    );
  }

  Widget _thumbPlaceholder() => ColoredBox(
        color: AppColors.fieldFill,
        child: LucideIcon(LucideGlyph.image,
            size: 22, color: AppColors.textSecondary),
      );

  Widget _buildProductTile(
    PartModel p, {
    required bool desktop,
    bool guideAvailability = false,
  }) {
    return InventoryProductTile(
        part: p,
        compactMobile: widget.mobileProfile != null,
        guideAvailability: guideAvailability,
        soloDivisas: _pagoSoloDivisas,
        selecting: _inSelectionMode,
        selected: _selectedIds.contains(p.id),
        onSelect: () => _toggleRowSelected(p),
        onEdit: () => _openEditor(p),
        onShare: () => showProductShareSheet(context, p),
        onDelete: () => _deleteSingle(p),
        onVisibilityChanged: _togglingProductIds.contains(p.id)
            ? null
            : (v) => _toggleActive(p, v));
  }

  Future<void> _shareStoreQr() async {
    final id = SupabaseService.currentUserId;
    if (id == null || id.isEmpty) return;
    final name = _priorityProfile?.businessName?.trim();
    await showShareQrSheet(
      context,
      title: (name == null || name.isEmpty) ? 'Mi vitrina' : name,
      url: ImporterStoreShareLink.urlFor(id),
      subtitle: 'Vitrina del proveedor',
      showShareHelp: true,
    );
  }

  void _onInventoryRequest() {
    if (!mounted) return;
    final request = MainShellTabController.importerInventoryRequest.value;
    if (request == null) return;
    MainShellTabController.importerInventoryRequest.value = null;
    if (request == 'agregar') {
      _openEditor(null);
      return;
    }
    setState(() {
      _searchController.clear();
      _categoryFilter = 'Todas';
      _photoFilter = ProductPhotoListFilter.all;
      _filterLowStock = false;
      _filterHidden = request == 'pausados';
      _filterOutOfStock = request == 'sin_stock';
      _filterActiveOnly = request == 'activos';
      _filterInStock = false;
      final search = MainShellTabController.consumeImporterCatalogSearch();
      if (search != null && search.isNotEmpty) {
        _searchController.text = search;
      }
    });
    _reloadInventory(refreshMetrics: false);
  }

  /// 0 = todos, 1 = publicados, 2 = pausados.
  int get _statusFilterIndex {
    if (_filterActiveOnly) return 1;
    if (_filterHidden) return 2;
    return 0;
  }

  /// 0 = todos, 1 = con stock, 2 = sin stock.
  int get _stockFilterIndex {
    if (_filterInStock) return 1;
    if (_filterOutOfStock) return 2;
    return 0;
  }

  void _applyStatusFilter(int index) {
    _filterActiveOnly = index == 1;
    _filterHidden = index == 2;
  }

  void _applyStockFilter(int index) {
    _filterInStock = index == 1;
    _filterOutOfStock = index == 2;
  }

  void _clearProductFilters({bool clearSearch = false}) {
    setState(() {
      _categoryFilter = 'Todas';
      _sourceSupplierFilter = '';
      _photoFilter = ProductPhotoListFilter.all;
      _filterLowStock = false;
      _applyStatusFilter(0);
      _applyStockFilter(0);
      if (clearSearch) _searchController.clear();
    });
    _reloadInventory(refreshMetrics: false);
  }

  void _resetFilters() => _clearProductFilters(clearSearch: true);

  /// Badge del botón de filtros: todos los criterios del modal.
  int get _advancedFilterCount =>
      (_statusFilterIndex != 0 ? 1 : 0) +
      (_stockFilterIndex != 0 ? 1 : 0) +
      (_filterLowStock ? 1 : 0) +
      (_categoryFilter != 'Todas' ? 1 : 0) +
      (_photoFilter != ProductPhotoListFilter.all ? 1 : 0) +
      (_sourceSupplierFilter.trim().isNotEmpty ? 1 : 0);

  List<({String label, VoidCallback onRemove})> get _activeFilterChips {
    final chips = <({String label, VoidCallback onRemove})>[];
    if (_filterActiveOnly) {
      chips.add((
        label: 'Publicados',
        onRemove: () {
          setState(() => _applyStatusFilter(0));
          _reloadInventory(refreshMetrics: false);
        },
      ));
    }
    if (_filterHidden) {
      chips.add((
        label: 'Pausados',
        onRemove: () {
          setState(() => _applyStatusFilter(0));
          _reloadInventory(refreshMetrics: false);
        },
      ));
    }
    if (_filterInStock) {
      chips.add((
        label: 'Con stock',
        onRemove: () {
          setState(() => _applyStockFilter(0));
          _reloadInventory(refreshMetrics: false);
        },
      ));
    }
    if (_filterOutOfStock) {
      chips.add((
        label: 'Sin stock',
        onRemove: () {
          setState(() => _applyStockFilter(0));
          _reloadInventory(refreshMetrics: false);
        },
      ));
    }
    if (_filterLowStock) {
      chips.add((
        label: 'No alcanza el mínimo',
        onRemove: () {
          setState(() => _filterLowStock = false);
          _reloadInventory(refreshMetrics: false);
        },
      ));
    }
    if (_categoryFilter != 'Todas') {
      final cat = _categoryFilter;
      chips.add((
        label: cat,
        onRemove: () {
          setState(() => _categoryFilter = 'Todas');
          _reloadInventory(refreshMetrics: false);
        },
      ));
    }
    final source = _sourceSupplierFilter.trim();
    if (source.isNotEmpty) {
      chips.add((
        label: 'Origen · $source',
        onRemove: () {
          setState(() => _sourceSupplierFilter = '');
          _reloadInventory(refreshMetrics: false);
        },
      ));
    }
    if (_photoFilter == ProductPhotoListFilter.withPhotos) {
      chips.add((
        label: 'Con fotos',
        onRemove: () {
          setState(() => _photoFilter = ProductPhotoListFilter.all);
          _reloadInventory(refreshMetrics: false);
        },
      ));
    }
    if (_photoFilter == ProductPhotoListFilter.withoutPhotos) {
      chips.add((
        label: 'Sin fotos',
        onRemove: () {
          setState(() => _photoFilter = ProductPhotoListFilter.all);
          _reloadInventory(refreshMetrics: false);
        },
      ));
    }
    return chips;
  }

  Widget _filterSectionTitle(B2BThemeExtension theme, String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 13,
          color: theme.textPrimary,
        ),
      ),
    );
  }

  Widget _filterChoiceWrap({
    required List<(int, String)> options,
    required int selected,
    required ValueChanged<int> onSelect,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (index, label) in options)
          ChoiceChip(
            label: Text(label),
            selected: selected == index,
            showCheckmark: false,
            onSelected: (_) => onSelect(index),
          ),
      ],
    );
  }

  Future<void> _openFilters() async {
    InventoryMetrics? metrics;
    try {
      metrics = await _metricsFuture;
    } catch (_) {/* La hoja sigue siendo usable. */}
    if (!mounted) return;
    const allSourcesLabel = 'Todos';
    final categories =
        <String>{'Todas', ...?metrics?.categories, _categoryFilter}.toList();
    final sourceOptions = <String>{
      allSourcesLabel,
      ...?metrics?.sourceSuppliers,
      if (_sourceSupplierFilter.trim().isNotEmpty) _sourceSupplierFilter.trim(),
    }.toList();
    var category = _categoryFilter;
    var photo = _photoFilter;
    var lowStock = _filterLowStock;
    var statusIndex = _statusFilterIndex;
    var stockIndex = _stockFilterIndex;
    var sourceSupplier = _sourceSupplierFilter.trim().isEmpty
        ? allSourcesLabel
        : _sourceSupplierFilter.trim();
    final applied = await showAdaptiveAdminSheet<bool>(
      context: context,
      draggable: false,
      desktopMaxWidth: 440,
      builder: (ctx, _) => StatefulBuilder(
        builder: (ctx, update) {
          final theme = B2BThemeExtension.of(ctx);
          final bottom = MediaQuery.viewInsetsOf(ctx).bottom;
          return AnimatedPadding(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.fromLTRB(20, 8, 20, 16 + bottom),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        'Filtrar productos',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: theme.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar filtros',
                      onPressed: () => Navigator.pop(ctx),
                      icon: MaterialLucideIcon(
                        Icons.close,
                        color: theme.textPrimary,
                      ),
                    ),
                  ]),
                  _filterSectionTitle(theme, 'Estado'),
                  _filterChoiceWrap(
                    options: const [
                      (0, 'Todos'),
                      (1, 'Publicados'),
                      (2, 'Pausados'),
                    ],
                    selected: statusIndex,
                    onSelect: (i) => update(() => statusIndex = i),
                  ),
                  _filterSectionTitle(theme, 'Stock'),
                  _filterChoiceWrap(
                    options: const [
                      (0, 'Todos'),
                      (1, 'Con stock'),
                      (2, 'Sin stock'),
                    ],
                    selected: stockIndex,
                    onSelect: (i) => update(() => stockIndex = i),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      'No alcanza la compra mínima',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: theme.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      'El stock disponible no cubre el mínimo de unidades del producto.',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.textSecondary,
                      ),
                    ),
                    value: lowStock,
                    onChanged: (value) => update(() => lowStock = value),
                  ),
                  _filterSectionTitle(theme, 'Categoría'),
                  GlassDropdownFormField<String>(
                    value: category,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                    ),
                    items: categories
                        .map((value) => DropdownMenuItem(
                              value: value,
                              child: Text(
                                value,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) update(() => category = value);
                    },
                  ),
                  if (metrics == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'No se pudieron cargar todas las categorías. Actualiza el inventario para reintentar.',
                        style: TextStyle(
                          color: theme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  if (_sourceSegmentationEnabled) ...[
                    _filterSectionTitle(theme, 'Proveedor de origen'),
                    GlassDropdownFormField<String>(
                      value: sourceOptions.contains(sourceSupplier)
                          ? sourceSupplier
                          : allSourcesLabel,
                      isExpanded: true,
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: theme.inputFill,
                      ),
                      items: sourceOptions
                          .map((value) => DropdownMenuItem(
                                value: value,
                                child: Text(
                                  value,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          update(() => sourceSupplier = value);
                        }
                      },
                    ),
                    if (sourceOptions.length <= 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Aún no hay orígenes cargados en tus productos.',
                          style: TextStyle(
                            color: theme.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                  ],
                  _filterSectionTitle(theme, 'Fotos'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in ProductPhotoListFilter.values)
                        ChoiceChip(
                          label: Text(switch (option) {
                            ProductPhotoListFilter.all => 'Todas',
                            ProductPhotoListFilter.withPhotos => 'Con fotos',
                            ProductPhotoListFilter.withoutPhotos => 'Sin fotos',
                          }),
                          selected: photo == option,
                          showCheckmark: false,
                          onSelected: (_) => update(() => photo = option),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(children: [
                    TextButton(
                      onPressed: () => update(() {
                        statusIndex = 0;
                        stockIndex = 0;
                        category = 'Todas';
                        photo = ProductPhotoListFilter.all;
                        lowStock = false;
                        sourceSupplier = allSourcesLabel;
                      }),
                      child: const Text('Restablecer'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Aplicar filtros'),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (applied != true || !mounted) return;
    setState(() {
      _applyStatusFilter(statusIndex);
      _applyStockFilter(stockIndex);
      _categoryFilter = category;
      _photoFilter = photo;
      _filterLowStock = lowStock;
      _sourceSupplierFilter = sourceSupplier == allSourcesLabel
          ? ''
          : sourceSupplier.trim();
    });
    _reloadInventory(refreshMetrics: false);
  }

  Widget _activeFiltersSummaryBar({
    required B2BThemeExtension theme,
    Widget? trailing,
  }) {
    final chips = _activeFilterChips;
    if (_inSelectionMode) {
      return Row(
        children: [
          Expanded(
            child: Text(
              'Selecciona los productos',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: theme.textPrimary,
              ),
            ),
          ),
          TextButton(
            onPressed: () => _setSelectionMode(_InventorySelectionMode.none),
            child: const Text('Cancelar'),
          ),
          if (trailing != null) ...[const SizedBox(width: 4), trailing],
        ],
      );
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: chips.isEmpty
                ? const SizedBox.shrink()
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final chip in chips)
                        InputChip(
                          label: Text(chip.label),
                          onDeleted: chip.onRemove,
                          deleteIconColor: theme.textSecondary,
                          backgroundColor: theme.surfaceSubtle,
                          side: BorderSide(color: theme.borderSubtle),
                          labelStyle: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: theme.textPrimary,
                          ),
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
          ),
          if (chips.isNotEmpty)
            TextButton(
              onPressed: () => _clearProductFilters(),
              child: const Text('Restablecer'),
            ),
          if (trailing != null) ...[const SizedBox(width: 4), trailing],
        ],
      ),
    );
  }

  Future<void> _runInventoryTool(String action) async {
    switch (action) {
      case 'import':
        await _startBulkImport();
      case 'photos':
        await _startBulkPhotos();
      case 'inventory-web':
        await openInventoryOnWeb(context);
      case 'labels':
        await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => InventoryQrScreen(
            onInventoryChanged: () {
              if (mounted) _reload();
            },
          ),
        ));
      case 'combined-minimums':
        await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => const InventoryCombinedMinimumsScreen(),
        ));
        if (mounted) _reload();
      case 'template':
        await _downloadImportTemplate();
      case 'export':
        await _exportRegisteredInventory();
      case 'share':
        await _shareStoreQr();
      case 'select':
        _setSelectionMode(_InventorySelectionMode.visibility);
      case 'delete':
        _setSelectionMode(_InventorySelectionMode.delete);
      case 'help':
        await _showHelpDialog();
    }
  }

  Widget _toolsMenu({required bool compact}) => GlassPopupMenuButton<String>(
        icon: compact ? const MaterialLucideIcon(Icons.more_horiz) : null,
        tooltip: 'Herramientas de inventario',
        onSelected: _runInventoryTool,
        itemBuilder: (menuCtx) {
          final theme = B2BThemeExtension.of(menuCtx);
          PopupMenuEntry<String> header(String label) => PopupMenuItem<String>(
                enabled: false,
                height: 32,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: theme.textMuted,
                  ),
                ),
              );
          return [
            header('Cargar'),
            const PopupMenuItem(
              value: 'import',
              child: Text(
                kIsWeb ? 'Importar Excel / CSV / PDF' : 'Importar Excel / CSV',
              ),
            ),
            const PopupMenuItem(
              value: 'photos',
              child: Text('Importar ZIP de fotos'),
            ),
            const PopupMenuItem(
              value: 'template',
              child: Text('Descargar plantilla'),
            ),
            const PopupMenuItem(
              value: 'help',
              child: Text('Ayuda de importación'),
            ),
            const PopupMenuDivider(),
            header('Compartir'),
            const PopupMenuItem(
                value: 'export', child: Text('Exportar a Excel')),
            const PopupMenuItem(
              value: 'share',
              child: Text('Compartir vitrina / QR'),
            ),
            const PopupMenuDivider(),
            header('Varios'),
            const PopupMenuItem(
              value: 'combined-minimums',
              child: Text('Mínimos combinables'),
            ),
            const PopupMenuItem(
                value: 'labels', child: Text('Imprimir etiquetas QR')),
            const PopupMenuItem(
              value: 'select',
              child: Text('Publicar o pausar varios'),
            ),
            const PopupMenuItem(
                value: 'delete', child: Text('Eliminar varios')),
          ];
        },
        child: compact
            ? null
            : const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  MaterialLucideIcon(Icons.more_horiz, size: 20),
                  SizedBox(width: 6),
                  Text('Herramientas'),
                ])),
      );

  Widget _inventoryBrowseLayout({
    required bool isDesktop,
    required double hPad,
    required Widget content,
  }) {
    return CatalogBrowseLayout(
      heading: Padding(
        padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                  child: FutureBuilder<InventoryMetrics>(
                      future: _metricsFuture,
                      builder: (context, snapshot) => Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!isDesktop)
                                  const Text('Inventario',
                                      style: TextStyle(
                                          fontSize: 21,
                                          fontWeight: FontWeight.w800)),
                                Text(
                                    inventoryRegisteredLabel(
                                      registered: snapshot.hasData
                                          ? snapshot.data!.totalProducts
                                          : null,
                                      matching: _matchingTotal,
                                      filtering: _inventoryFiltersActive,
                                    ),
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary)),
                              ]))),
              if (isDesktop)
                ImporterSectionInductionButton(
                  label: 'Inducción de inventario',
                  onPressed: () => ImporterWebInduction.showInventory(context),
                ),
              IconButton(
                  tooltip: 'Actualizar inventario',
                  onPressed: _reload,
                  icon: const MaterialLucideIcon(Icons.refresh, size: 21)),
              const SizedBox(width: 4),
              FilledButton.icon(
                  onPressed: _inSelectionMode ? null : () => _openEditor(null),
                  icon: const MaterialLucideIcon(Icons.add, size: 18),
                  label: const Text('Agregar'),
                  style:
                      FilledButton.styleFrom(minimumSize: const Size(44, 44))),
            ]),
            const SizedBox(height: 10),
          ],
        ),
      ),
      search: Padding(
        padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) =>
                          _reloadInventory(refreshMetrics: false),
                      decoration: InputDecoration(
                          hintText: 'Buscar nombre o SKU…',
                          prefixIcon: const MaterialLucideIcon(Icons.search, size: 20),
                          filled: true,
                          fillColor: AppColors.fieldFill,
                          suffixIcon: _searchController.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Borrar búsqueda',
                                  onPressed: () {
                                    _searchController.clear();
                                    _reloadInventory(refreshMetrics: false);
                                  },
                                  icon: const MaterialLucideIcon(Icons.close, size: 20)),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none)))),
              const SizedBox(width: 8),
              IconButton.outlined(
                  tooltip: 'Filtrar productos',
                  onPressed: _openFilters,
                  style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                  icon: Badge(
                      isLabelVisible: _advancedFilterCount > 0,
                      label: Text('$_advancedFilterCount'),
                      child: const MaterialLucideIcon(Icons.tune, size: 20))),
            ]),
            const SizedBox(height: 6),
          ],
        ),
      ),
      quickFilters: Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: _activeFiltersSummaryBar(
          theme: B2BThemeExtension.of(context),
          trailing: isDesktop
              ? ImporterTourAnchor(
                  target: ImporterTourTarget.inventoryTools,
                  priority: 1,
                  child: _toolsMenu(compact: false),
                )
              : _toolsMenu(compact: true),
        ),
      ),
      content: content,
    );
  }

  List<Widget> _inventoryBodySlivers(
    AsyncSnapshot<List<PartModel>> snapshot, {
    required bool isDesktop,
    required double hPad,
    required double listBottomPadding,
  }) {
    if (snapshot.connectionState == ConnectionState.waiting &&
        _loadedParts.isEmpty) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: CircularProgressIndicator(color: AppColors.brand),
          ),
        ),
      ];
    }
    if (snapshot.hasError && _loadedParts.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('No se pudieron cargar los productos.'),
              TextButton.icon(
                  onPressed: _reload,
                  icon: const MaterialLucideIcon(Icons.refresh),
                  label: const Text('Reintentar')),
            ]),
          ),
        ),
      ];
    }

    final parts = _pageParts;

    if (parts.isEmpty) {
      final hasFilters = _inventoryFiltersActive;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad + 8),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  MaterialLucideIcon(
                    Icons.inventory_2_outlined,
                    size: 48,
                    color: Colors.grey.shade400,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    hasFilters
                        ? 'Sin resultados con los filtros actuales.'
                        : 'Tu inventario está vacío',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hasFilters
                        ? 'Prueba quitar filtros o actualizar la lista.'
                        : 'Sube el Excel de tu ERP o añade productos uno a uno.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                  if (hasFilters)
                    TextButton(
                        onPressed: _resetFilters,
                        child: const Text('Restablecer filtros')),
                  if (!hasFilters) ...[
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _startBulkImport,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.successGreen,
                        minimumSize: const Size(0, 44),
                      ),
                      icon: const MaterialLucideIcon(Icons.upload_file),
                      label: const Text('Importar productos'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 0),
        sliver: SliverList.separated(
          itemCount: parts.length,
          separatorBuilder: (_, __) => SizedBox(height: isDesktop ? 10 : 8),
          itemBuilder: (context, i) => _buildProductTile(
            parts[i],
            desktop: isDesktop,
            guideAvailability: isDesktop && i == 0,
          ),
        ),
      ),
      if (_loadingMoreInventory)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppColors.brand,
                ),
              ),
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(hPad, 12, hPad, listBottomPadding),
          child: ListPageBar(
            bottomPadding: 0,
            total: _pagerTotal,
            hasMore: _hasMoreInventory,
            pageIndex: _productPageIndex,
            pageSize: _productPageSize,
            onPageIndex: _openProductPage,
            onPageSize: (size) {
              setState(() {
                _productPageSize = size;
                _productPageIndex = 0;
              });
              if (_inventoryScrollController.hasClients) {
                _inventoryScrollController.jumpTo(0);
              }
            },
          ),
        ),
      ),
    ];
  }

  Widget _buildSelectionBottomBar({
    required bool isDesktop,
    bool overlay = true,
  }) {
    final allSelected = _loadedParts.isNotEmpty &&
        !_hasMoreInventory &&
        _loadedParts.every((p) => _selectedIds.contains(p.id));
    final isDelete = _selectionMode == _InventorySelectionMode.delete;
    final hint = isDelete
        ? 'Marca los productos que quieres eliminar.'
        : 'Toca filas o casillas para cambiar visibilidad.';

    final bar = SafeArea(
      top: false,
      child: Material(
        elevation: 12,
        color: AppColors.surfaceTinted,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            isDesktop ? 24 : 12,
            10,
            isDesktop ? 24 : 12,
            12,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isDesktop
                  ? AppBreakpoints.productDetailMaxWidth
                  : double.infinity,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: overlay ? 1 : 2,
                      child: Text(
                        _selectedIds.isEmpty && overlay
                            ? hint
                            : '${_selectedIds.length} seleccionados',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (_loadedParts.isNotEmpty)
                      Flexible(
                        flex: overlay ? 3 : 2,
                        child: TextButton(
                          onPressed: _loadingMoreInventory
                              ? null
                              : _toggleSelectAllProducts,
                          child: Text(
                            allSelected ? 'Quitar todo' : 'Seleccionar todo',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (isDelete)
                  FilledButton.icon(
                    onPressed:
                        _selectedIds.isEmpty ? null : _deleteSelectedBulk,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const MaterialLucideIcon(Icons.delete_outline, size: 18),
                    label: Text(
                      _selectedIds.isEmpty
                          ? 'Eliminar seleccionados'
                          : 'Eliminar ${_selectedIds.length}',
                    ),
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _selectedIds.isEmpty
                              ? null
                              : () => _applyBulkVisibility(isActive: true),
                          icon: const MaterialLucideIcon(
                            Icons.visibility_outlined,
                            size: 18,
                          ),
                          label: Text(
                              overlay ? 'Activar visibilidad' : 'Publicar'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _selectedIds.isEmpty
                              ? null
                              : () => _applyBulkVisibility(isActive: false),
                          icon: const MaterialLucideIcon(
                            Icons.pause_circle_outline,
                            size: 18,
                          ),
                          label: const Text('Pausar'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return overlay ? Positioned(left: 0, right: 0, bottom: 0, child: bar) : bar;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mobileProfile case final profile?) {
      return _mobileInventory(profile);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isDesktop = ImporterInventoryLayout.isDesktop(width);
        final hPad = ImporterInventoryLayout.horizontalPadding(width);
        final listBottomPadding = _listBottomPaddingFor(width);

        return Stack(
          children: [
            _inventoryBrowseLayout(
              isDesktop: isDesktop,
              hPad: hPad,
              content: FutureBuilder<List<PartModel>>(
                future: _partsFuture,
                builder: (context, snapshot) => RefreshIndicator(
                  onRefresh: _pullToRefresh,
                  color: AppColors.brand,
                  child: CustomScrollView(
                    controller: _inventoryScrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: _inventoryBodySlivers(
                      snapshot,
                      isDesktop: isDesktop,
                      hPad: hPad,
                      listBottomPadding: listBottomPadding,
                    ),
                  ),
                ),
              ),
            ),
            if (_inSelectionMode)
              _buildSelectionBottomBar(isDesktop: isDesktop),
          ],
        );
      },
    );
  }
}

@visibleForTesting
Widget catalogReadProgressPreview({
  required String fileName,
  required ValueNotifier<String> progress,
  required VoidCallback onCancel,
}) {
  return _CatalogReadProgressDialog(
    fileName: fileName,
    progress: progress,
    onCancel: onCancel,
  );
}

/// Avance de lectura de Excel, PDF o XLS. En móvil queda anclado abajo.
class _CatalogReadProgressDialog extends StatelessWidget {
  const _CatalogReadProgressDialog({
    required this.fileName,
    required this.progress,
    required this.onCancel,
  });

  final String fileName;
  final ValueNotifier<String> progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Dialog(
      backgroundColor: theme.dialogSurface,
      surfaceTintColor: theme.dialogSurface,
      elevation: 12,
      shadowColor: theme.textPrimary.withOpacity(0.18),
      alignment: mobile ? Alignment.bottomCenter : Alignment.center,
      insetPadding: mobile
          ? EdgeInsets.fromLTRB(12, 12, 12, 12 + bottom)
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: theme.borderSubtle),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: ValueListenableBuilder<String>(
            valueListenable: progress,
            builder: (context, message, _) {
              final fraction = catalogReadPageFraction(message);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.brandContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Center(
                            child: LucideIcon(
                              LucideGlyph.fileText,
                              size: 20,
                              color: theme.brand,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Leyendo archivo',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.textSecondary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: fraction,
                      minHeight: 6,
                      color: theme.brand,
                      backgroundColor: theme.surfaceSubtle,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: onCancel,
                      style: TextButton.styleFrom(
                        foregroundColor: theme.textSecondary,
                        minimumSize: const Size(88, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: theme.borderSubtle),
                        ),
                      ),
                      child: const Text('Cancelar'),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// `página 3 de 7` → 3/7. Sin ese texto la barra sigue indeterminada.
@visibleForTesting
double? catalogReadPageFraction(String message) {
  final match = RegExp(r'página\s+(\d+)\s+de\s+(\d+)').firstMatch(message);
  if (match == null) return null;
  final current = int.tryParse(match.group(1)!);
  final total = int.tryParse(match.group(2)!);
  if (current == null || total == null || total <= 0) return null;
  return (current / total).clamp(0.0, 1.0);
}
