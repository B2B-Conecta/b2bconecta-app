import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

import 'aliado_catalog_categories.dart';
import 'aliado_catalog_web_panel.dart';
import 'catalog_category_icon.dart';
import 'catalog_taxonomy.dart';
import 'importer_catalog_logo.dart';
import 'aliado_catalog_filters_draft.dart';
import 'aliado_catalog_reputation_filter_presets.dart';
import 'catalog_filters.dart';
import 'catalog_sort_mode.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/layout/adaptive_admin_sheet.dart';
import 'package:motolink_pro_app/core/layout/list_page_bar.dart';

typedef CatalogFilterCategories = ({
  List<AliadoCatalogCategoryGroup> groups,
  bool showCounts,
});

/// Panel único de filtros del catálogo aliado.
/// Móvil: bottom sheet. Escritorio web: diálogo flotante centrado.
class AliadoCatalogFiltersSheet extends StatefulWidget {
  const AliadoCatalogFiltersSheet({
    super.key,
    required this.initial,
    required this.importers,
    required this.scrollController,
    this.categories = const [],
    this.categoryGroups = const [],
    this.showCategoryCounts = false,
    this.loadingCategories = false,
    this.loadingImporters = false,
    this.importersUnavailable = false,
    this.categoriesUnavailable = false,
    this.onOpenImporterStore,
  });

  final AliadoCatalogFiltersDraft initial;
  final List<ImporterOption> importers;
  final ScrollController? scrollController;
  final List<String> categories;
  final List<AliadoCatalogCategoryGroup> categoryGroups;
  final bool showCategoryCounts;
  final bool loadingCategories;
  final bool loadingImporters;
  final bool importersUnavailable;
  final bool categoriesUnavailable;
  final ValueChanged<String>? onOpenImporterStore;

  static Future<AliadoCatalogFiltersDraft?> show(
    BuildContext context, {
    required AliadoCatalogFiltersDraft initial,
    required List<ImporterOption> importers,
    List<String> categories = const [],
    List<AliadoCatalogCategoryGroup> categoryGroups = const [],
    bool showCategoryCounts = false,
    Future<CatalogFilterCategories?>? pendingCategories,
    Future<List<ImporterOption>>? pendingImporters,
    ValueChanged<String>? onOpenImporterStore,
  }) {
    return showAdaptiveAdminSheet<AliadoCatalogFiltersDraft>(
      context: context,
      showDragHandle: false,
      draggable: true,
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      desktopMaxWidth: 760,
      builder: (_, scrollController) => FutureBuilder<CatalogFilterCategories?>(
        future: pendingCategories,
        builder: (_, tree) => FutureBuilder<List<ImporterOption>>(
          future: pendingImporters,
          builder: (_, suppliers) => AliadoCatalogFiltersSheet(
            initial: initial,
            importers: suppliers.data ?? importers,
            loadingImporters:
                suppliers.connectionState == ConnectionState.waiting,
            importersUnavailable: suppliers.hasError,
            scrollController: scrollController,
            categories: categories,
            categoryGroups: tree.data?.groups ?? categoryGroups,
            showCategoryCounts: tree.data?.showCounts ?? showCategoryCounts,
            loadingCategories: tree.connectionState == ConnectionState.waiting,
            categoriesUnavailable:
                tree.connectionState == ConnectionState.done && !tree.hasData,
            onOpenImporterStore: onOpenImporterStore,
          ),
        ),
      ),
    );
  }

  @override
  State<AliadoCatalogFiltersSheet> createState() =>
      _AliadoCatalogFiltersSheetState();
}

class _AliadoCatalogFiltersSheetState extends State<AliadoCatalogFiltersSheet> {
  late String _category;
  late Set<String> _importerIds;
  late final TextEditingController _estadoController;
  late final TextEditingController _ciudadController;
  late final TextEditingController _minPriceController;
  late final TextEditingController _maxPriceController;
  late final TextEditingController _importerSearchController;
  late CatalogSortMode _sortMode;
  double? _minRatingAvg;
  int? _minRatingCount;
  late bool _onlyWithCommercialDiscount;
  late bool _onlyEnvioIncluido;
  String _importerQuery = '';
  int _importerPage = 0;
  static const _importerPageSize = 5;

  @override
  void initState() {
    super.initState();
    _category = widget.initial.categoryLabel;
    _importerIds = Set<String>.from(widget.initial.importerIds);
    _sortMode = widget.initial.sortMode;
    _minRatingAvg = widget.initial.minOwnerRatingAvg;
    _minRatingCount = widget.initial.minOwnerRatingCount;
    _onlyWithCommercialDiscount = widget.initial.onlyWithCommercialDiscount;
    _onlyEnvioIncluido = widget.initial.onlyEnvioIncluido;
    _estadoController = TextEditingController(text: widget.initial.ownerEstado);
    _ciudadController = TextEditingController(text: widget.initial.ownerCiudad);
    _minPriceController = TextEditingController(text: widget.initial.minPrice);
    _maxPriceController = TextEditingController(text: widget.initial.maxPrice);
    _importerSearchController = TextEditingController();
    _importerSearchController.addListener(() {
      setState(() {
        _importerQuery = _importerSearchController.text.trim().toLowerCase();
        _importerPage = 0;
      });
    });
  }

  @override
  void dispose() {
    _estadoController.dispose();
    _ciudadController.dispose();
    _minPriceController.dispose();
    _maxPriceController.dispose();
    _importerSearchController.dispose();
    super.dispose();
  }

  AliadoCatalogFiltersDraft _buildDraft() {
    return AliadoCatalogFiltersDraft(
      categoryLabel: _category,
      importerIds: Set<String>.from(_importerIds),
      ownerEstado: _estadoController.text,
      ownerCiudad: _ciudadController.text,
      minPrice: _minPriceController.text,
      maxPrice: _maxPriceController.text,
      sortMode: _sortMode,
      minOwnerRatingAvg: _minRatingAvg,
      minOwnerRatingCount: _minRatingCount,
      onlyWithCommercialDiscount: _onlyWithCommercialDiscount,
      onlyEnvioIncluido: _onlyEnvioIncluido,
    );
  }

  void _resetPanel() {
    setState(() {
      _category = kAliadoCatalogAllCategoriesLabel;
      _importerIds.clear();
      _sortMode = CatalogSortMode.defaultMode;
      _minRatingAvg = null;
      _minRatingCount = null;
      _onlyWithCommercialDiscount = false;
      _onlyEnvioIncluido = false;
      _estadoController.clear();
      _ciudadController.clear();
      _minPriceController.clear();
      _maxPriceController.clear();
      _importerSearchController.clear();
    });
  }

  List<ImporterOption> get _visibleImporters {
    if (_importerQuery.isEmpty) return widget.importers;
    return widget.importers.where((o) {
      final haystack = [
        o.displayName,
        o.estado,
        o.ciudad,
      ].whereType<String>().join(' ').toLowerCase();
      return haystack.contains(_importerQuery);
    }).toList();
  }

  Widget _sectionHeader(String title, {IconData? icon, String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppColors.brandBlueContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: MaterialLucideIcon(icon, size: 18, color: AppColors.brandBlue),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
                if (hint != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    hint,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _choiceChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    CatalogCategoryArt? art,
  }) {
    return FilterChip(
      label: art == null
          ? Text(label)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CatalogCategoryIcon(
                  art: art,
                  size: 18,
                  color: selected ? Colors.white : null,
                ),
                const SizedBox(width: 6),
                Flexible(child: Text(label)),
              ],
            ),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: true,
      selectedColor: AppColors.brandBlue,
      checkmarkColor: Colors.white,
      labelStyle: TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 13,
        color: selected ? Colors.white : AppColors.textPrimary,
      ),
      backgroundColor: AppColors.surfaceTinted,
      side: BorderSide(
        color: selected ? AppColors.brandBlue : AppColors.borderSubtle,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    );
  }

  InputDecoration _fieldDecoration({
    required String label,
    String? hint,
    IconData? icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon == null ? null : MaterialLucideIcon(icon, size: 22),
      filled: true,
      fillColor: AppColors.fieldFill,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      isDense: true,
    );
  }

  Widget _sortCard(CatalogSortMode mode) {
    final selected = _sortMode == mode;
    return Material(
      color: selected ? AppColors.brandBlueContainer : AppColors.surfaceTinted,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => setState(() => _sortMode = mode),
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? AppColors.brandBlue.withOpacity(0.55)
                  : AppColors.borderSubtle,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: selected ? AppColors.brandBlue : AppColors.card,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: MaterialLucideIcon(
                  mode.iconData,
                  color: selected ? Colors.white : AppColors.brandBlue,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mode.labelEs,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      mode.subtitleEs,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              MaterialLucideIcon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? AppColors.brandBlue : AppColors.textMuted,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewPadding.bottom;
    final visible = _visibleImporters;
    final importerPage = sliceListPage(
      items: visible,
      pageIndex: _importerPage,
      pageSize: _importerPageSize,
    );
    final importerSummary = _importerIds.isEmpty
        ? 'Todos'
        : '${_importerIds.length} seleccionado${_importerIds.length == 1 ? '' : 's'}';
    final desktop = isAdminDesktopLayout(context);

    return Material(
      color: AppColors.card,
      borderRadius: desktop
          ? BorderRadius.circular(20)
          : const BorderRadius.vertical(top: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(24, desktop ? 20 : 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!desktop) ...[
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.borderSubtle,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Filtros del catálogo',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: desktop ? 20 : 22,
                              letterSpacing: -0.4,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            desktop
                                ? 'Ajuste categoría, orden, reputación y proveedor. Los cambios se aplican al confirmar.'
                                : 'Afiná el catálogo por categoría, orden y proveedor.',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.35,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: MaterialLucideIcon(
                        Icons.close_rounded,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: widget.scrollController,
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
              children: [
                _sectionHeader(
                  'Categoría',
                  icon: Icons.category_outlined,
                  hint: 'Rubros de los productos publicados en el catálogo.',
                ),
                if (widget.categoryGroups.isNotEmpty)
                  AliadoCatalogCategoryTree(
                    families: widget.categoryGroups,
                    selected: _category,
                    showCounts: widget.showCategoryCounts,
                    touchLayout: !desktop,
                    onSelect: (label) => setState(() => _category = label),
                  )
                else if (widget.loadingCategories)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Cargando categorías',
                  )
                else if (widget.categoriesUnavailable)
                  const Text('No se pudieron cargar las categorías.')
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final label in aliadoCatalogCategoryChoices(
                        categories: widget.categories,
                        selected: _category,
                      ))
                        _choiceChip(
                          label: catalogCategoryDisplayLabel(label),
                          art: CatalogCategoryArt.forLabel(label),
                          selected: _category == label,
                          onTap: () => setState(() => _category = label),
                        ),
                    ],
                  ),
                _sectionHeader(
                  'Condiciones rápidas',
                  icon: Icons.local_offer_outlined,
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _choiceChip(
                      label: 'Solo promociones USD',
                      selected: _onlyWithCommercialDiscount,
                      onTap: () => setState(() {
                        _onlyWithCommercialDiscount =
                            !_onlyWithCommercialDiscount;
                      }),
                    ),
                    _choiceChip(
                      label: 'Envío incluido',
                      selected: _onlyEnvioIncluido,
                      onTap: () => setState(() {
                        _onlyEnvioIncluido = !_onlyEnvioIncluido;
                      }),
                    ),
                  ],
                ),
                _sectionHeader(
                  'Orden',
                  icon: Icons.swap_vert_rounded,
                  hint: 'Cómo se listan los productos en el catálogo.',
                ),
                if (desktop)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      const gap = 10.0;
                      final colW = (constraints.maxWidth - gap) / 2;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final mode in CatalogSortMode.values)
                            SizedBox(
                              width: colW,
                              child: _sortCard(mode),
                            ),
                        ],
                      );
                    },
                  )
                else
                  for (final mode in CatalogSortMode.values) ...[
                    _sortCard(mode),
                    const SizedBox(height: 8),
                  ],
                _sectionHeader(
                  'Reputación del proveedor',
                  icon: Icons.star_outline_rounded,
                  hint:
                      'Solo productos de importadores que cumplan el umbral (últ. 100 valoraciones).',
                ),
                Text(
                  'Promedio mínimo',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kAliadoCatalogMinRatingPresets.map((preset) {
                    return _choiceChip(
                      label: preset.label,
                      selected: _minRatingAvg == preset.minAvg,
                      onTap: () =>
                          setState(() => _minRatingAvg = preset.minAvg),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Text(
                  'Cantidad mínima de valoraciones',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kAliadoCatalogMinRatingCountPresets.map((preset) {
                    return _choiceChip(
                      label: preset.label,
                      selected: _minRatingCount == preset.minCount,
                      onTap: () =>
                          setState(() => _minRatingCount = preset.minCount),
                    );
                  }).toList(),
                ),
                _sectionHeader(
                  'Ubicación del proveedor',
                  icon: Icons.place_outlined,
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _estadoController,
                        textCapitalization: TextCapitalization.words,
                        decoration: _fieldDecoration(
                          label: 'Estado',
                          hint: 'Ej. Miranda',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _ciudadController,
                        textCapitalization: TextCapitalization.words,
                        decoration: _fieldDecoration(
                          label: 'Ciudad',
                          hint: 'Ej. Valencia',
                        ),
                      ),
                    ),
                  ],
                ),
                _sectionHeader(
                  'Precio (REF)',
                  icon: Icons.payments_outlined,
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _minPriceController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: _fieldDecoration(label: 'Mínimo'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _maxPriceController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: _fieldDecoration(label: 'Máximo'),
                      ),
                    ),
                  ],
                ),
                _sectionHeader(
                  'Proveedores · $importerSummary',
                  icon: Icons.storefront_outlined,
                  hint:
                      'Solo mayoristas con catálogo publicado. Filtra o abre su vitrina.',
                ),
                TextField(
                  controller: _importerSearchController,
                  decoration: _fieldDecoration(
                    label: 'Buscar',
                    hint: 'Nombre o ciudad…',
                    icon: Icons.search,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    TextButton(
                      onPressed: importerPage.isEmpty
                          ? null
                          : () {
                              setState(() {
                                for (final o in importerPage) {
                                  _importerIds.add(o.id);
                                }
                              });
                            },
                      child: const Text(
                        'Marcar visibles',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _importerIds.isEmpty
                          ? null
                          : () => setState(() => _importerIds.clear()),
                      child: const Text(
                        'Quitar selección',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                if (widget.loadingImporters)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Cargando proveedores',
                  )
                else if (widget.importersUnavailable)
                  const Text('No se pudieron cargar los proveedores.')
                else if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      widget.importers.isEmpty
                          ? 'Ningún proveedor tiene catálogo publicado.'
                          : 'Ningún proveedor coincide con la búsqueda.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  )
                else ...[
                  ListPageBar(
                    total: visible.length,
                    pageIndex: _importerPage,
                    pageSize: _importerPageSize,
                    pageSizeOptions: const [_importerPageSize],
                    onPageIndex: (index) =>
                        setState(() => _importerPage = index),
                    onPageSize: (_) {},
                  ),
                  ...importerPage.map((o) {
                    final checked = _importerIds.contains(o.id);
                    return CheckboxListTile(
                      value: checked,
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            _importerIds.add(o.id);
                          } else {
                            _importerIds.remove(o.id);
                          }
                        });
                      },
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      activeColor: AppColors.brand,
                      title: Text(
                        o.displayName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        o.ubicacionLine,
                        style: const TextStyle(fontSize: 12),
                      ),
                      secondary: widget.onOpenImporterStore == null
                          ? null
                          : IconButton(
                              tooltip: 'Ver perfil',
                              icon: ImporterCatalogLogo(
                                storagePath: o.logoStoragePath,
                                size: 28,
                                fallback: const LucideIcon(LucideGlyph.store),
                              ),
                              onPressed: () =>
                                  widget.onOpenImporterStore!(o.id),
                            ),
                    );
                  }),
                ],
                SizedBox(height: bottom + 8),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.card,
              border: Border(top: BorderSide(color: AppColors.borderSubtle)),
              boxShadow: desktop
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.04),
                        blurRadius: 10,
                        offset: const Offset(0, -2),
                      ),
                    ],
            ),
            padding: EdgeInsets.fromLTRB(
              24,
              14,
              24,
              desktop ? 18 : bottom + 16,
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _resetPanel,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('Restablecer'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: desktop ? 1 : 2,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(_buildDraft()),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('Aplicar filtros'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
