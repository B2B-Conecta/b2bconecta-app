import 'dart:async';

import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import '../onboarding/retailer_induction.dart';
import '../cart/cart_product_actions.dart';
import 'package:flutter/material.dart';

import 'aliado_catalog_categories.dart';
import 'catalog_taxonomy.dart';
import 'aliado_catalog_filters_draft.dart';
import 'aliado_catalog_quick_filters.dart';
import 'aliado_catalog_toolbar.dart';
import 'aliado_product_card.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'catalog_filters.dart';
import 'catalog_grid_skeleton.dart';
import 'catalog_route_lock.dart';
import 'catalog_sort_mode.dart';
import 'promo_campaign_model.dart';
import 'part_model.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/cart/cart_service.dart';
import 'package:motolink_pro_app/features/cart/catalog_cart_bar.dart';
import 'package:motolink_pro_app/features/profile/geolocator_service.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/features/admin/admin_catalog_coverage.dart';
import 'package:motolink_pro_app/features/cart/cart_screen.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/app/theme/sync_app_colors_to_theme.dart';
import 'package:motolink_pro_app/core/utils/bcv_base_price.dart';
import 'aliado_catalog_layout.dart';
import 'aliado_catalog_filters_sheet.dart';
import 'aliado_catalog_web_panel.dart';
import 'aliado_promo_campaign_widgets.dart';
import 'aliado_promo_campaign_navigation.dart';
import 'importer_store_profile_screen.dart';
import 'package:motolink_pro_app/features/inventory/importer_inventory_dashboard.dart';
import 'package:motolink_pro_app/core/widgets/header_icon_button.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/motolink_app_bar.dart';
import 'aliado_catalog_branded_header.dart';
import 'product_detail_screen.dart';
import 'sliver_catalog_card_rows.dart';
import 'catalog_browse_layout.dart';
import '../../app/main_shell_tab.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.profile,
    this.homeRole = AppHomeRole.importador,
    this.onNotificationTap,
    this.onMessagesTap,
    this.unreadNotifications = 0,
    this.unreadMessages = 0,
    this.embedInDesktopShell = false,
    this.isActiveTab = true,
  });

  final ProfileModel profile;
  final AppHomeRole homeRole;
  final VoidCallback? onNotificationTap;
  final VoidCallback? onMessagesTap;
  final int unreadNotifications;
  final int unreadMessages;

  /// Sin AppBar propio cuando el shell de escritorio provee chrome.
  final bool embedInDesktopShell;
  final bool isActiveTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver, SyncAppColorsToTheme {
  int _catalogCrossAxisCount = 5;
  final _catalogScrollController = ScrollController();

  int get _catalogPageSize =>
      AliadoCatalogLayout.pageSizeForCount(_catalogCrossAxisCount);

  late Future<List<PartModel>> _partsFuture;
  final List<PartModel> _loadedParts = <PartModel>[];
  bool _hasMoreProducts = true;
  bool _isLoadingMore = false;
  int _productsGeneration = 0;
  int? _catalogTotal;
  CatalogFilters _activeFilters = CatalogFilters.empty;
  Set<String> _selectedImporterIds = {};
  String _selectedCategoryLabel = kAliadoCatalogAllCategoriesLabel;
  List<AliadoCatalogCategoryGroup> _categoryGroups = const [];
  List<AliadoCatalogCategoryGroup> _catalogCategoryTree = const [];

  late final TextEditingController _searchController;
  late final TextEditingController _minPriceController;
  late final TextEditingController _maxPriceController;
  late final TextEditingController _ownerEstadoFilterController;
  late final TextEditingController _ownerCiudadFilterController;
  late final Future<List<ImporterOption>> _importersFuture;
  late final Future<List<PromoCampaignModel>> _promoFuture;
  late final _catalogBootstrap = Future.wait<Object>([
    _importersFuture,
    _promoFuture,
  ]);
  bool _promoPopupCheckScheduled = false;
  Timer? _promoPopupTimer;
  bool _promoPopupOpen = false;
  bool _leftApp = false;
  List<PromoCampaignModel> _popupPromos = const [];

  CatalogSortMode _catalogSortMode = CatalogSortMode.defaultMode;
  double? _minOwnerRatingAvg;
  int? _minOwnerRatingCount;
  bool _onlyWithCommercialDiscount = false;
  bool _onlyEnvioIncluido = false;
  bool _categoryCountsAvailable = false;
  Future<CatalogFilterCategories?>? _categoryLoad;
  DateTime? _categoriesLoadedAt;
  bool _filtersOpen = false;
  bool _desktopFiltersVisible = true;
  double? _allySortLat;
  double? _allySortLng;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _catalogScrollController.addListener(_onCatalogScroll);
    _searchController = TextEditingController();
    _minPriceController = TextEditingController();
    _maxPriceController = TextEditingController();
    _ownerEstadoFilterController = TextEditingController();
    _ownerCiudadFilterController = TextEditingController();
    if (widget.homeRole == AppHomeRole.aliado) {
      final la = widget.profile.latitude;
      final lo = widget.profile.longitude;
      if (la != null && lo != null) {
        _allySortLat = la;
        _allySortLng = lo;
      }
      _importersFuture = _publishedCatalogImporters();
      _promoFuture = SupabaseService.fetchActivePromoCampaignsForAliado();
      _searchController.addListener(_onAliadoSearchTextChanged);
      _partsFuture = _fetchProducts(reset: true);
      _refreshCatalogTotal();
      _loadCatalogCategories();
      MainShellTabController.registerAliadoCatalog(_consumeHomeRequest);
    } else if (widget.homeRole == AppHomeRole.administrador) {
      _importersFuture = Future.value(const []);
      _promoFuture = Future.value(const []);
      _partsFuture = Future.value(const []);
    } else {
      _importersFuture = Future.value(const []);
      _promoFuture = Future.value(const []);
      _partsFuture = Future.value(const []);
    }
  }

  @override
  void dispose() {
    _promoPopupTimer?.cancel();
    if (widget.homeRole == AppHomeRole.aliado) {
      MainShellTabController.registerAliadoCatalog(null);
    }
    WidgetsBinding.instance.removeObserver(this);
    _catalogScrollController.removeListener(_onCatalogScroll);
    _searchController.dispose();
    _minPriceController.dispose();
    _maxPriceController.dispose();
    _ownerEstadoFilterController.dispose();
    _ownerCiudadFilterController.dispose();
    _catalogScrollController.dispose();
    super.dispose();
  }

  void _consumeHomeRequest() {
    final request = MainShellTabController.consumeAliadoCatalogRequest();
    if (!mounted || request == null) return;
    final f = request.filters;
    _searchController.text = f.searchQuery ?? '';
    _minPriceController.text = f.minPrice?.toString() ?? '';
    _maxPriceController.text = f.maxPrice?.toString() ?? '';
    _ownerEstadoFilterController.text = f.ownerEstado ?? '';
    _ownerCiudadFilterController.text = f.ownerCiudad ?? '';
    setState(() {
      _selectedImporterIds = f.effectiveOwnerIds.toSet();
      _selectedCategoryLabel = canonicalCatalogCategory(f.category) ??
          f.category ??
          (f.categoryAnyOf.isEmpty
              ? kAliadoCatalogAllCategoriesLabel
              : categoryFamily(
                  canonicalCatalogCategory(f.categoryAnyOf.first) ??
                      f.categoryAnyOf.first));
      _catalogSortMode = f.sortMode;
      _minOwnerRatingAvg = f.minOwnerRatingAvg;
      _minOwnerRatingCount = f.minOwnerRatingCount;
      _onlyWithCommercialDiscount =
          f.onlyWithCommercialDiscount || f.onlyUsdPromotion;
      _onlyEnvioIncluido = f.onlyEnvioIncluido;
      _activeFilters = f;
      _partsFuture = _fetchProducts(reset: true);
    });
    _refreshCatalogTotal();
    if (_catalogScrollController.hasClients) _catalogScrollController.jumpTo(0);
    if (request.campaign != null) _onPromoCampaignSelected(request.campaign!);
    if (request.openFilters) _openFiltersFromInicio();
  }

  Future<void> _openFiltersFromInicio() async {
    if (widget.embedInDesktopShell) {
      if (mounted) setState(() => _desktopFiltersVisible = true);
      return;
    }
    try {
      await _openCatalogFiltersSheet();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudieron abrir los filtros.')));
    }
  }

  Future<void> _refreshCatalogTotal() async {
    final filters = _activeFilters;
    try {
      final n = await SupabaseService.fetchProductsCount(filters: filters);
      if (!mounted || !identical(filters, _activeFilters)) return;
      setState(() => _catalogTotal = n);
    } catch (_) {
      if (!mounted || !identical(filters, _activeFilters)) return;
      setState(() => _catalogTotal = null);
    }
  }

  CatalogFilters _parseFiltersFromControllers() {
    final min = double.tryParse(_minPriceController.text.replaceAll(',', '.'));
    final max = double.tryParse(_maxPriceController.text.replaceAll(',', '.'));
    double? minP = min;
    double? maxP = max;
    if (minP != null && maxP != null && minP > maxP) {
      final t = minP;
      minP = maxP;
      maxP = t;
    }
    final userQ = _searchController.text.trim();
    final treeIds =
        webProductIdsForSelection(_catalogCategoryTree, _selectedCategoryLabel);
    final productIds = treeIds.isNotEmpty
        ? treeIds
        : (!_categoryCountsAvailable &&
                _activeFilters.category == _selectedCategoryLabel
            ? _activeFilters.productIds
            : const <String>[]);
    final categoryValues = productIds.isNotEmpty
        ? const <String>[]
        : _categoryValuesFor(_selectedCategoryLabel);
    final oe = _ownerEstadoFilterController.text.trim();
    final oc = _ownerCiudadFilterController.text.trim();
    final useNearest = _catalogSortMode == CatalogSortMode.nearest;
    return CatalogFilters(
      searchQuery: userQ.isEmpty ? null : userQ,
      category: productIds.isNotEmpty
          ? _selectedCategoryLabel
          : (categoryValues.length == 1 ? categoryValues.first : null),
      categoryAnyOf: productIds.isNotEmpty
          ? const []
          : (categoryValues.length > 1 ? categoryValues : const []),
      productIds: productIds,
      includeBlankCategory: productIds.isEmpty &&
          _activeFilters.category == _selectedCategoryLabel &&
          _activeFilters.includeBlankCategory,
      ownerIds: _selectedImporterIds.toList(),
      ownerEstado: oe.isEmpty ? null : oe,
      ownerCiudad: oc.isEmpty ? null : oc,
      minPrice: minP,
      maxPrice: maxP,
      onlyActiveProducts: true,
      sortMode: _catalogSortMode,
      sortReferenceLat: useNearest ? _allySortLat : null,
      sortReferenceLng: useNearest ? _allySortLng : null,
      minOwnerRatingAvg: _minOwnerRatingAvg,
      minOwnerRatingCount: _minOwnerRatingCount,
      onlyWithCommercialDiscount: _onlyWithCommercialDiscount,
      onlyUsdPromotion: _onlyWithCommercialDiscount,
      onlyEnvioIncluido: _onlyEnvioIncluido,
      brandField: _activeFilters.brandField,
    );
  }

  void _applyFiltersFromUi() {
    setState(() {
      _activeFilters = _parseFiltersFromControllers();
      _partsFuture = _fetchProducts(reset: true);
    });
    _refreshCatalogTotal();
  }

  AliadoCatalogQuickFilter get _selectedQuickFilter {
    if (_onlyEnvioIncluido) return AliadoCatalogQuickFilter.shippingIncluded;
    if (_catalogSortMode == CatalogSortMode.reputation) {
      return AliadoCatalogQuickFilter.topReputation;
    }
    if (_onlyWithCommercialDiscount) return AliadoCatalogQuickFilter.usdPromo;
    return AliadoCatalogQuickFilter.all;
  }

  void _selectQuickFilter(AliadoCatalogQuickFilter filter) {
    if (filter == _selectedQuickFilter) return;
    setState(() {
      switch (filter) {
        case AliadoCatalogQuickFilter.all:
          _onlyEnvioIncluido = false;
          _onlyWithCommercialDiscount = false;
          if (_catalogSortMode == CatalogSortMode.reputation) {
            _catalogSortMode = CatalogSortMode.defaultMode;
          }
        case AliadoCatalogQuickFilter.usdPromo:
          _onlyEnvioIncluido = false;
          _onlyWithCommercialDiscount = true;
          if (_catalogSortMode == CatalogSortMode.reputation) {
            _catalogSortMode = CatalogSortMode.defaultMode;
          }
        case AliadoCatalogQuickFilter.shippingIncluded:
          _onlyEnvioIncluido = true;
          _onlyWithCommercialDiscount = false;
          if (_catalogSortMode == CatalogSortMode.reputation) {
            _catalogSortMode = CatalogSortMode.defaultMode;
          }
        case AliadoCatalogQuickFilter.topReputation:
          _onlyEnvioIncluido = false;
          _onlyWithCommercialDiscount = false;
          _catalogSortMode = CatalogSortMode.reputation;
      }
    });
    _applyFiltersFromUi();
  }

  Future<void> _openSortSheet() async {
    final next = await showAliadoCatalogSortSheet(
      context: context,
      selected: _catalogSortMode,
    );
    if (!mounted || next == null) return;
    await _applyCatalogSort(next);
  }

  Future<void> _applyCatalogSort(CatalogSortMode next) async {
    if (next == _catalogSortMode) return;
    setState(() => _catalogSortMode = next);
    if (next == CatalogSortMode.nearest) {
      final ok = await _ensureGpsForNearestSort();
      if (!mounted) return;
      if (!ok) {
        setState(() => _catalogSortMode = CatalogSortMode.defaultMode);
        return;
      }
    }
    _applyFiltersFromUi();
  }

  void _showWholeFamily() {
    final label = _selectedCategoryLabel.trim();
    final family = categoryFamily(label);
    if (family.isEmpty ||
        family == label ||
        !catalogTaxonomy.containsKey(family)) {
      _clearFilters();
      return;
    }
    setState(() => _selectedCategoryLabel = family);
    _applyFiltersFromUi();
  }

  Widget _desktopCatalogEmpty(B2BThemeExtension theme) {
    final label = _selectedCategoryLabel.trim();
    final filtered = label.isNotEmpty &&
        label != kAliadoCatalogAllCategoriesLabel;
    final family = categoryFamily(label);
    final child = filtered &&
        family != label &&
        catalogTaxonomy.containsKey(family);
    final title = filtered
        ? 'No hay inventario actual en ${catalogCategoryDisplayLabel(label)}.'
        : 'No hay repuestos disponibles.';
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 64),
        LucideIcon(LucideGlyph.package, size: 28, color: theme.textMuted),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: theme.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          filtered
              ? 'Por ahora no hay productos publicados con stock en esta selección.'
              : 'Cuando haya repuestos publicados, aparecerán aquí.',
          textAlign: TextAlign.center,
          style: TextStyle(color: theme.textSecondary, height: 1.35),
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (child)
              OutlinedButton(
                onPressed: _showWholeFamily,
                style: OutlinedButton.styleFrom(
                  foregroundColor: B2BBrandHero.start,
                  side: const BorderSide(color: B2BBrandHero.start),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text('Ver toda la familia ${catalogCategoryDisplayLabel(family)}'),
              ),
            TextButton(
              onPressed: _clearFilters,
              child: const Text('Restablecer filtros'),
            ),
          ],
        ),
      ],
    );
  }

  void _clearFilters() {
    _searchController.clear();
    _minPriceController.clear();
    _maxPriceController.clear();
    _ownerEstadoFilterController.clear();
    _ownerCiudadFilterController.clear();
    setState(() {
      _selectedImporterIds = {};
      _selectedCategoryLabel = kAliadoCatalogAllCategoriesLabel;
      _catalogSortMode = CatalogSortMode.defaultMode;
      _minOwnerRatingAvg = null;
      _minOwnerRatingCount = null;
      _onlyWithCommercialDiscount = false;
      _onlyEnvioIncluido = false;
      final la = widget.profile.latitude;
      final lo = widget.profile.longitude;
      _allySortLat = la;
      _allySortLng = lo;
      _activeFilters = CatalogFilters.empty;
      _partsFuture = _fetchProducts(reset: true);
    });
    _refreshCatalogTotal();
  }

  void _applyImporterFilterFromPromo(String importadorId) {
    final id = importadorId.trim();
    if (id.isEmpty) return;
    setState(() => _selectedImporterIds = {id});
    _applyFiltersFromUi();
  }

  Future<void> _onPromoCampaignSelected(PromoCampaignModel campaign) async {
    if (campaign.filtersImporter) {
      final importerId = campaign.importadorId!.trim();
      CartService.instance.setPromoAttribution(
        importadorId: importerId,
        campaignId: campaign.id,
      );
      _applyImporterFilterFromPromo(importerId);
      return;
    }
    await openAliadoPromoCampaignDestination(
      context: context,
      campaign: campaign,
      viewer: widget.profile,
      cachedParts: _loadedParts,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _leftApp = true;
      return;
    }
    if (state == AppLifecycleState.resumed && _leftApp) {
      _leftApp = false;
      _maybeShowPromoPopup(_popupPromos);
    }
  }

  Future<void> _maybeShowPromoPopup(List<PromoCampaignModel> popups) async {
    if (!mounted ||
        !widget.isActiveTab ||
        isRetailerTourFor(widget.profile.id) ||
        popups.isEmpty ||
        _promoPopupOpen ||
        _filtersOpen) return;
    _promoPopupOpen = true;
    try {
      final sorted = List<PromoCampaignModel>.from(popups)
        ..sort((a, b) => b.priority.compareTo(a.priority));
      for (final campaign in sorted) {
        if (!campaign.isActive ||
            !campaign.isScheduleLive ||
            !campaign.hasDisplayCreative) continue;
        if (!mounted ||
            !widget.isActiveTab ||
            isRetailerTourFor(widget.profile.id)) return;
        final profileId = widget.profile.id;
        final shown = await showAliadoPromoPopupIfDue(
          context: context,
          campaign: campaign,
          profileId: profileId,
          canPresent: () =>
              mounted &&
              widget.isActiveTab &&
              !_filtersOpen &&
              widget.profile.id == profileId &&
              !isRetailerTourFor(profileId),
          onDismissed: () {},
          onFilterImporter: campaign.filtersImporter ||
                  campaign.opensStore ||
                  campaign.opensProduct
              ? () => _onPromoCampaignSelected(campaign)
              : null,
        );
        if (shown) return;
      }
    } finally {
      _promoPopupOpen = false;
    }
  }

  void _onAliadoSearchTextChanged() {
    if (!mounted || widget.homeRole != AppHomeRole.aliado) return;
    setState(() {});
  }

  /// Misma UX que Inicio: lupa del header compacto abre búsqueda en sheet.
  Future<void> _openCollapsedCatalogSearch(VoidCallback? openFilters) async {
    final filterBadge = _currentFiltersDraft().activePanelFilterCount;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Buscar repuestos',
                  style: Theme.of(sheet).textTheme.titleMedium),
              const SizedBox(height: 10),
              CatalogCollapsingSearchField(
                controller: _searchController,
                autofocus: true,
                filterBadge: filterBadge,
                onSubmitted: () => Navigator.pop(sheet, 'search'),
                onOpenFilters: () => Navigator.pop(sheet, 'filters'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'filters') {
      openFilters?.call();
      return;
    }
    _applyFiltersFromUi();
  }

  AliadoCatalogFiltersDraft _currentFiltersDraft() {
    return AliadoCatalogFiltersDraft(
      categoryLabel: _selectedCategoryLabel,
      importerIds: _selectedImporterIds,
      ownerEstado: _ownerEstadoFilterController.text,
      ownerCiudad: _ownerCiudadFilterController.text,
      minPrice: _minPriceController.text,
      maxPrice: _maxPriceController.text,
      sortMode: _catalogSortMode,
      minOwnerRatingAvg: _minOwnerRatingAvg,
      minOwnerRatingCount: _minOwnerRatingCount,
      onlyWithCommercialDiscount: _onlyWithCommercialDiscount,
      onlyEnvioIncluido: _onlyEnvioIncluido,
    );
  }

  Future<bool> _ensureGpsForNearestSort() async {
    final pos = await GeolocatorService.getCurrentLatLng();
    if (!mounted) return false;
    if (pos == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Active el GPS y conceda permiso de ubicación para ordenar por cercanía.',
          ),
        ),
      );
      return false;
    }

    try {
      await SupabaseService.updateMyGeolocation(
        latitude: pos.lat,
        longitude: pos.lng,
      );
    } catch (_) {}

    if (!mounted) return false;
    setState(() {
      _allySortLat = pos.lat;
      _allySortLng = pos.lng;
    });
    return true;
  }

  Future<void> _applyFiltersDraft(AliadoCatalogFiltersDraft draft) async {
    setState(() {
      _selectedCategoryLabel = draft.categoryLabel;
      _selectedImporterIds = Set<String>.from(draft.importerIds);
      _ownerEstadoFilterController.text = draft.ownerEstado;
      _ownerCiudadFilterController.text = draft.ownerCiudad;
      _minPriceController.text = draft.minPrice;
      _maxPriceController.text = draft.maxPrice;
      _catalogSortMode = draft.sortMode;
      _minOwnerRatingAvg = draft.minOwnerRatingAvg;
      _minOwnerRatingCount = draft.minOwnerRatingCount;
      _onlyWithCommercialDiscount = draft.onlyWithCommercialDiscount;
      _onlyEnvioIncluido = draft.onlyEnvioIncluido;
    });

    if (draft.sortMode == CatalogSortMode.nearest) {
      final ok = await _ensureGpsForNearestSort();
      if (!ok && mounted) {
        setState(() => _catalogSortMode = CatalogSortMode.defaultMode);
      }
    } else {
      final la = widget.profile.latitude;
      final lo = widget.profile.longitude;
      if (la != null && lo != null) {
        setState(() {
          _allySortLat = la;
          _allySortLng = lo;
        });
      }
    }

    if (!mounted) return;
    _applyFiltersFromUi();
  }

  // El índice de existencias se descarga por páginas. Reutilizar tanto la
  // precarga en curso como el último resultado completo durante dos minutos.
  Future<CatalogFilterCategories?>? _loadCatalogCategories() {
    final loadedAt = _categoriesLoadedAt;
    if (loadedAt != null &&
        DateTime.now().difference(loadedAt) < const Duration(minutes: 2)) {
      return null;
    }
    return _categoryLoad ??=
        _fetchCatalogCategories().whenComplete(() => _categoryLoad = null);
  }

  Future<CatalogFilterCategories?> _fetchCatalogCategories() async {
    final stockRequest = SupabaseService.fetchWebCatalogStockIndex()
        .then<List<WebCatalogStockItem>?>((stock) => stock, onError: (_) => null);
    try {
      final rows = await SupabaseService.fetchAliadoCatalogCategories();
      final stock = await stockRequest;
      if (!mounted) return null;
      setState(() {
        _categoryGroups = catalogCategoryFamilies(rows);
        _categoryCountsAvailable = stock != null;
        _catalogCategoryTree = stock == null ||
                (widget.embedInDesktopShell && stock.isEmpty)
            ? webStoreCategoryFamilies(rows, includeEmpty: true)
            : webStoreCategoryFamiliesFromStock(stock, includeEmpty: true);
        _categoriesLoadedAt = stock == null ? null : DateTime.now();
      });
      return (groups: _filterCategories, showCounts: _categoryCountsAvailable);
    } catch (_) {
      // Conservar el último árbol y reintentar en la siguiente apertura.
      return null;
    }
  }

  List<String> _categoryValuesFor(String label) {
    if (_catalogCategoryTree.isEmpty &&
        _activeFilters.category == label &&
        _activeFilters.categoryAnyOf.isNotEmpty) {
      return _activeFilters.categoryAnyOf;
    }
    return catalogValuesForSelection(
      _filterCategories,
      label,
    );
  }

  /// Proveedores con al menos un producto publicado. El resto no aparece
  /// en el filtro ni en el acceso a la vitrina del catálogo del aliado.
  Future<List<ImporterOption>> _publishedCatalogImporters() async {
    final results = await Future.wait<Object>([
      SupabaseService.fetchImporterOptions(maskCommercialIdentity: true),
      SupabaseService.fetchPublishedCatalogOwnerIds(),
    ]);
    return splitImportersByPublishedCatalog(
      importers: results[0] as List<ImporterOption>,
      publishedOwnerIds: results[1] as Set<String>,
    ).published;
  }

  List<AliadoCatalogCategoryGroup> get _filterCategories =>
      _catalogCategoryTree.isEmpty ? _categoryGroups : _catalogCategoryTree;

  Future<void> _openCatalogFiltersSheet([
    List<ImporterOption>? importers,
  ]) async {
    if (!mounted || !widget.isActiveTab || _filtersOpen) return;
    // Reservar la apertura antes de cualquier espera, también desde Inicio.
    _filtersOpen = true;
    try {
      final result = await AliadoCatalogFiltersSheet.show(
        context,
        initial: _currentFiltersDraft(),
        importers: importers ?? const [],
        pendingImporters: importers == null ? _importersFuture : null,
        categoryGroups: _filterCategories,
        showCategoryCounts: _categoryCountsAvailable,
        pendingCategories: _loadCatalogCategories(),
        onOpenImporterStore: (id) {
          if (!mounted) return;
          CatalogRouteLock.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => ImporterStoreProfileScreen(
                importerId: id,
                viewer: widget.profile,
              ),
            ),
          );
        },
      );
      if (result == null || !mounted) return;
      await _applyFiltersDraft(result);
    } finally {
      _filtersOpen = false;
    }
  }

  Future<List<PartModel>> _fetchProducts({required bool reset}) async {
    if (reset) {
      _productsGeneration++;
      _isLoadingMore = false;
      _loadedParts.clear();
      _hasMoreProducts = true;
      if (_catalogScrollController.hasClients) {
        _catalogScrollController.jumpTo(0);
      }
    }
    if (!_hasMoreProducts) return List<PartModel>.unmodifiable(_loadedParts);

    final batch = _catalogPageSize;
    final generation = _productsGeneration;
    final nextBatch = await SupabaseService.fetchParts(
      limit: batch,
      offset: _loadedParts.length,
      filters: _activeFilters,
    );

    // Una búsqueda nueva invalida las cargas anteriores, incluida la inicial.
    if (!mounted || generation != _productsGeneration) {
      return List<PartModel>.unmodifiable(_loadedParts);
    }

    if (nextBatch.length < batch) {
      _hasMoreProducts = false;
    }
    _loadedParts.addAll(nextBatch);
    return List<PartModel>.unmodifiable(_loadedParts);
  }

  void _onCatalogScroll() {
    if (!_catalogScrollController.hasClients) return;
    if (_catalogScrollController.position.extentAfter < 640) {
      _loadMoreProducts();
    }
  }

  /// Siguiente lote al acercarse al final. Si la primera tanda no llena
  /// la pantalla, el frame siguiente vuelve a pedir.
  Future<void> _loadMoreProducts() async {
    if (!mounted || widget.homeRole != AppHomeRole.aliado) return;
    if (_isLoadingMore || !_hasMoreProducts || _loadedParts.isEmpty) return;
    setState(() => _isLoadingMore = true);
    final generation = _productsGeneration;
    try {
      await _fetchProducts(reset: false);
    } catch (_) {
      if (!mounted || generation != _productsGeneration) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudieron cargar más productos.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted && generation == _productsGeneration) {
        setState(() => _isLoadingMore = false);
      }
    }
  }

  InputDecoration _searchDecoration({
    VoidCallback? onOpenFilters,
    int filterBadge = 0,
    bool showFilterButton = true,
  }) {
    Widget? suffix;
    if (onOpenFilters == null) {
      suffix = _searchController.text.trim().isEmpty
          ? null
          : IconButton(
              icon: const MaterialLucideIcon(Icons.clear, size: 20),
              onPressed: () {
                _searchController.clear();
                _applyFiltersFromUi();
              },
            );
    } else {
      final suffixChildren = <Widget>[
        if (_searchController.text.trim().isNotEmpty)
          IconButton(
            icon: const MaterialLucideIcon(Icons.clear, size: 20),
            onPressed: () {
              _searchController.clear();
              _applyFiltersFromUi();
            },
          ),
        if (showFilterButton)
          RetailerTourTarget(
            child: IconButton(
              tooltip: 'Filtros',
              onPressed: onOpenFilters,
              icon: Badge(
                isLabelVisible: filterBadge > 0,
                label: Text('$filterBadge'),
                backgroundColor: AppColors.brand,
                child: MaterialLucideIcon(
                  Icons.tune,
                  color:
                      filterBadge > 0 ? AppColors.brand : AppColors.textSecondary,
                ),
              ),
            ),
          ),
      ];
      if (suffixChildren.isNotEmpty) {
        suffix = Row(mainAxisSize: MainAxisSize.min, children: suffixChildren);
      }
    }

    return InputDecoration(
      hintText: 'Nombre, marca o código…',
      hintStyle: TextStyle(color: AppColors.textSecondary),
      prefixIcon: MaterialLucideIcon(Icons.search, color: AppColors.textSecondary),
      filled: true,
      fillColor: AppColors.fieldFill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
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
        borderSide: const BorderSide(color: AppColors.brand, width: 1.5),
      ),
      suffixIcon: suffix,
    );
  }

  List<String> _desktopCategoryLabels() {
    const preferred = ['Accesorios', 'Frenos', 'Motor', 'Transmisión'];
    final present = _categoryGroups.map((group) => group.label).toSet();
    final ordered = <String>[
      for (final label in preferred)
        if (present.isEmpty || present.contains(label)) label,
      for (final group in _categoryGroups)
        if (!preferred.contains(group.label)) group.label,
    ];
    return [kAliadoCatalogAllCategoriesLabel, ...ordered];
  }

  void _setDesktopCategory(String label) {
    if (label == _selectedCategoryLabel) return;
    setState(() => _selectedCategoryLabel = label);
    _applyFiltersFromUi();
  }

  void _toggleDesktopImporter(String id) {
    setState(() {
      if (!_selectedImporterIds.add(id)) _selectedImporterIds.remove(id);
    });
    _applyFiltersFromUi();
  }

  void _openDesktopStore(String id) {
    CatalogRouteLock.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ImporterStoreProfileScreen(
          importerId: id,
          viewer: widget.profile,
        ),
      ),
    );
  }

  Widget _desktopCatalogBody(List<ImporterOption> importers) {
    final theme = B2BThemeExtension.of(context);
    final draft = _currentFiltersDraft();
    final query = _searchController.text.trim();
    final showReset = draft.hasAnyPanelFilter ||
        _onlyEnvioIncluido ||
        query.isNotEmpty;
    final names = {
      for (final importer in importers) importer.id: importer.displayName,
    };
    final chips = <Widget>[
      if (query.isNotEmpty)
        AliadoCatalogWebChip(
          label: query,
          onDeleted: () {
            _searchController.clear();
            _applyFiltersFromUi();
          },
        ),
      if (draft.hasCategoryFilter)
        AliadoCatalogWebChip(
          label: _selectedCategoryLabel,
          onDeleted: () => _setDesktopCategory(kAliadoCatalogAllCategoriesLabel),
        ),
      if (_onlyWithCommercialDiscount)
        AliadoCatalogWebChip(
          label: 'Promociones USD',
          onDeleted: () {
            setState(() => _onlyWithCommercialDiscount = false);
            _applyFiltersFromUi();
          },
        ),
      if (_onlyEnvioIncluido)
        AliadoCatalogWebChip(
          label: 'Envío incluido',
          onDeleted: () {
            setState(() => _onlyEnvioIncluido = false);
            _applyFiltersFromUi();
          },
        ),
      if (_minPriceController.text.trim().isNotEmpty)
        AliadoCatalogWebChip(
          label: 'Mín. ${_minPriceController.text.trim()} REF',
          onDeleted: () {
            _minPriceController.clear();
            _applyFiltersFromUi();
          },
        ),
      if (_maxPriceController.text.trim().isNotEmpty)
        AliadoCatalogWebChip(
          label: 'Máx. ${_maxPriceController.text.trim()} REF',
          onDeleted: () {
            _maxPriceController.clear();
            _applyFiltersFromUi();
          },
        ),
      for (final id in _selectedImporterIds)
        AliadoCatalogWebChip(
          label: names[id] ?? 'Proveedor',
          onDeleted: () => _toggleDesktopImporter(id),
        ),
      if (_ownerEstadoFilterController.text.trim().isNotEmpty)
        AliadoCatalogWebChip(
          label: _ownerEstadoFilterController.text.trim(),
          onDeleted: () {
            _ownerEstadoFilterController.clear();
            _applyFiltersFromUi();
          },
        ),
      if (_ownerCiudadFilterController.text.trim().isNotEmpty)
        AliadoCatalogWebChip(
          label: _ownerCiudadFilterController.text.trim(),
          onDeleted: () {
            _ownerCiudadFilterController.clear();
            _applyFiltersFromUi();
          },
        ),
      if (_minOwnerRatingAvg != null)
        AliadoCatalogWebChip(
          label: '≥ ${_minOwnerRatingAvg!.toStringAsFixed(1)} ★',
          onDeleted: () {
            setState(() => _minOwnerRatingAvg = null);
            _applyFiltersFromUi();
          },
        ),
      if (_minOwnerRatingCount != null)
        AliadoCatalogWebChip(
          label: '≥ $_minOwnerRatingCount valoraciones',
          onDeleted: () {
            setState(() => _minOwnerRatingCount = null);
            _applyFiltersFromUi();
          },
        ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final filtersOpen = _desktopFiltersVisible && constraints.maxWidth >= 720;
      final gridWidth = constraints.maxWidth - (filtersOpen ? 272 : 0);
      final columns = AliadoCatalogLayout.crossAxisCount(
        gridWidth,
        textScale: MediaQuery.textScalerOf(context).scale(14) / 14,
      );
      _catalogCrossAxisCount = columns;
      final sidebar = AliadoCatalogWebSidebar(
        categories: _desktopCategoryLabels(),
        categoryTree: _catalogCategoryTree,
        selectedCategory: _selectedCategoryLabel,
        onCategory: _setDesktopCategory,
        usdPromo: _onlyWithCommercialDiscount,
        shippingIncluded: _onlyEnvioIncluido,
        onUsdPromo: (value) {
          setState(() => _onlyWithCommercialDiscount = value);
          _applyFiltersFromUi();
        },
        onShippingIncluded: (value) {
          setState(() => _onlyEnvioIncluido = value);
          _applyFiltersFromUi();
        },
        minPrice: _minPriceController,
        maxPrice: _maxPriceController,
        onPrice: _applyFiltersFromUi,
        importers: importers,
        selectedImporterIds: _selectedImporterIds,
        onToggleImporter: _toggleDesktopImporter,
        onOpenStore: _openDesktopStore,
        estado: _ownerEstadoFilterController,
        ciudad: _ownerCiudadFilterController,
        onLocation: _applyFiltersFromUi,
        minRating: _minOwnerRatingAvg,
        onRating: (value) {
          setState(() => _minOwnerRatingAvg = value);
          _applyFiltersFromUi();
        },
        minRatingCount: _minOwnerRatingCount,
        onRatingCount: (value) {
          setState(() => _minOwnerRatingCount = value);
          _applyFiltersFromUi();
        },
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (filtersOpen) SizedBox(width: 272, child: sidebar),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AliadoCatalogWebToolbar(
                      resultLabel:
                          '${_catalogTotal ?? _loadedParts.length} repuestos encontrados',
                      chips: chips,
                      filtersOpen: _desktopFiltersVisible,
                      onToggleFilters: () => setState(
                        () => _desktopFiltersVisible = !_desktopFiltersVisible,
                      ),
                      sortMode: _catalogSortMode,
                      onSort: _applyCatalogSort,
                      showReset: showReset,
                      onReset: _clearFilters,
                    ),
                    if (_catalogSortMode == CatalogSortMode.featured)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.warningBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Text(
                              'Orden Destacados: primero los proveedores con sello dorado por alto volumen.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.35,
                                color: theme.warningFg,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: FutureBuilder<List<PartModel>>(
                        future: _partsFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                                  ConnectionState.waiting &&
                              _loadedParts.isEmpty) {
                            return CatalogGridSkeleton(
                              maxWidth: gridWidth,
                              horizontalPadding: 16,
                            );
                          }
                          if (snapshot.hasError) {
                            return ListView(
                              padding: const EdgeInsets.all(24),
                              children: [
                                const SizedBox(height: 80),
                                Text(
                                  'No se pudieron cargar los repuestos.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: theme.textPrimary),
                                ),
                              ],
                            );
                          }
                          final parts = _loadedParts;
                          if (parts.isEmpty) {
                            return _desktopCatalogEmpty(theme);
                          }
                          if (_hasMoreProducts && !_isLoadingMore) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (!mounted) return;
                              _onCatalogScroll();
                            });
                          }
                          return CustomScrollView(
                            controller: _catalogScrollController,
                            slivers: [
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
                                sliver: SliverCatalogCardRows(
                                  columns: columns,
                                  spacing: 14,
                                  itemCount: parts.length,
                                  itemBuilder: (context, index) {
                                    final part = parts[index];
                                    return AliadoProductCard(
                                      part: part,
                                      profile: widget.profile,
                                      compact: true,
                                      webChrome: true,
                                      showDistanceChips: _activeFilters
                                          .sortByDistanceFromReference,
                                      onTap: () {
                                        CatalogRouteLock.push(
                                          context,
                                          MaterialPageRoute<void>(
                                            builder: (_) => ProductDetailScreen(
                                              part: part,
                                            ),
                                          ),
                                        );
                                      },
                                      onImporterTap: (part.ownerId
                                                  ?.trim()
                                                  .isNotEmpty ??
                                              false)
                                          ? () => _openDesktopStore(
                                              part.ownerId!.trim())
                                          : null,
                                    );
                                  },
                                ),
                              ),
                              if (_isLoadingMore)
                                const SliverToBoxAdapter(
                                  child: Padding(
                                    padding: EdgeInsets.only(bottom: 24),
                                    child: Center(
                                      child: SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: CatalogCartBar(
              onOpen: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CartScreen(profile: widget.profile),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final screen = _buildScreen(context);
    if (widget.homeRole != AppHomeRole.aliado) return screen;
    return FutureBuilder<List<PartModel>>(
      future: _partsFuture,
      builder: (context, snapshot) => ListenableBuilder(
        listenable: CartService.instance,
        child: screen,
        builder: (context, child) {
          final loading = snapshot.connectionState != ConnectionState.done;
          return RetailerTourScreen(
            stop: RetailerTourStop.catalog,
            onNext: !loading && !snapshot.hasError && _tourProduct != null
                ? _openTourProduct
                : null,
            catalogHint: loading
                ? 'Espera a que carguen los repuestos para continuar.'
                : snapshot.hasError
                    ? 'Vuelve a cargar el catálogo para continuar con la guía.'
                    : null,
            child: child!,
          );
        },
      ),
    );
  }

  PartModel? get _tourProduct => _loadedParts.where((part) =>
      CartProductActions.blockReason(
        part: part,
        profile: widget.profile,
        cart: CartService.instance,
      ) == null).firstOrNull;

  void _openTourProduct() {
    final part = _tourProduct;
    if (part == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cuando haya resultados, podrás continuar. Si aplicaste filtros, '
            'prueba quitarlos o cambiar la búsqueda.',
          ),
        ),
      );
      return;
    }
    CatalogRouteLock.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProductDetailScreen(part: part),
      ),
    );
  }

  Widget _buildScreen(BuildContext context) {
    // IndexedStack reutiliza el State: hay que depender del Theme para redibujar.
    AppColors.brightness = Theme.of(context).brightness;
    final appBar = widget.embedInDesktopShell
        ? null
        : MotolinkAppBar(
            currentUserProfile: widget.profile,
            branded: widget.homeRole == AppHomeRole.aliado,
            showBcvRate: widget.homeRole != AppHomeRole.aliado,
            logoHeight: widget.homeRole == AppHomeRole.aliado
                ? MotolinkAppBarLogoSizes.aliado
                : MotolinkAppBarLogoSizes.importador,
            onNotificationTap: widget.onNotificationTap,
            unreadNotifications: widget.unreadNotifications,
            onMessagesTap: widget.onMessagesTap,
            unreadMessages: widget.unreadMessages,
            extraActions: widget.homeRole == AppHomeRole.aliado
                ? [
                    ListenableBuilder(
                      listenable: CartService.instance,
                      builder: (context, _) {
                        final n = CartService.instance.itemCount;
                        return HeaderIconButton(
                          tooltip: 'Bolsa',
                          count: n,
                          iconColor: AppColors.white,
                          icon: Icons.shopping_bag_outlined,
                          iconWidget: const LucideIcon(
                            LucideGlyph.handbag,
                            size: 22,
                            color: AppColors.white,
                          ),
                          onPressed: () {
                            Navigator.of(context).push<bool>(
                              MaterialPageRoute(
                                builder: (_) => CartScreen(
                                  profile: widget.profile,
                                  liveTasaBcv: BcvBasePrice.cachedRate,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ]
                : null,
          );

    if (widget.homeRole == AppHomeRole.administrador) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: appBar,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const MaterialLucideIcon(
                  Icons.admin_panel_settings_outlined,
                  size: 64,
                  color: AppColors.brandBlue,
                ),
                const SizedBox(height: 16),
                Text(
                  'Panel de intermediación',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Revisa y aprueba solicitudes en la pestaña «Bandeja». '
                  'Los importadores solo ven pedidos que B2B Conecta haya validado.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (widget.homeRole == AppHomeRole.importador) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: ImporterInventoryDashboard(
          mobileProfile: widget.embedInDesktopShell ? null : widget.profile,
          onMessagesTap: widget.onMessagesTap,
          onNotificationTap: widget.onNotificationTap,
          unreadMessages: widget.unreadMessages,
          unreadNotifications: widget.unreadNotifications,
        ),
      );
    }

    final filterBadge = _currentFiltersDraft().activePanelFilterCount;
    final useBrandedHeader = widget.homeRole == AppHomeRole.aliado &&
        !widget.embedInDesktopShell;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: useBrandedHeader ? null : appBar,
      body: FutureBuilder<List<Object>>(
        future: _catalogBootstrap,
        builder: (context, bootstrapSnapshot) {
          final importers = bootstrapSnapshot.data != null
              ? bootstrapSnapshot.data![0] as List<ImporterOption>
              : const <ImporterOption>[];
          final promos = bootstrapSnapshot.data != null
              ? bootstrapSnapshot.data![1] as List<PromoCampaignModel>
              : const <PromoCampaignModel>[];
          final popupPromos =
              promos.where((p) => p.isPopup).toList(growable: false);

          if (bootstrapSnapshot.hasData) {
            _popupPromos = popupPromos;
          }
          if (!_promoPopupCheckScheduled &&
              bootstrapSnapshot.hasData &&
              popupPromos.isNotEmpty &&
              widget.isActiveTab) {
            _promoPopupCheckScheduled = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _promoPopupTimer = Timer(const Duration(milliseconds: 450), () {
                if (!widget.isActiveTab || _filtersOpen) {
                  _promoPopupCheckScheduled = false;
                  return;
                }
                unawaited(_maybeShowPromoPopup(_popupPromos));
              });
            });
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              final catalogWidth = constraints.maxWidth;
              final isDesktopCatalog =
                  AliadoCatalogLayout.isDesktop(catalogWidth);
              final crossAxisCount = AliadoCatalogLayout.crossAxisCount(
                  catalogWidth,
                  textScale: MediaQuery.textScalerOf(context).scale(14) / 14);
              final hPad = AliadoCatalogLayout.horizontalPadding(catalogWidth);
              _catalogCrossAxisCount = crossAxisCount;
              void openFilters() => _openCatalogFiltersSheet(
                  bootstrapSnapshot.hasData ? importers : null);

              if (widget.embedInDesktopShell) {
                return _desktopCatalogBody(importers);
              }

              final browse = CatalogBrowseLayout(
                heading: useBrandedHeader
                    ? null
                    : (widget.homeRole == AppHomeRole.aliado
                        ? Padding(
                            padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 0),
                            child: Text(
                              'Catálogo de repuestos',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          )
                        : null),
                search: useBrandedHeader
                    ? null
                    : Padding(
                        padding: EdgeInsets.fromLTRB(
                            hPad, isDesktopCatalog ? 4 : 12, hPad, 8),
                        child: isDesktopCatalog
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _searchController,
                                      textInputAction: TextInputAction.search,
                                      onSubmitted: (_) => _applyFiltersFromUi(),
                                      decoration: _searchDecoration(
                                        onOpenFilters: openFilters,
                                        filterBadge: filterBadge,
                                        showFilterButton: false,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  RetailerTourTarget(
                                    child: OutlinedButton.icon(
                                      onPressed: openFilters,
                                      icon: Badge(
                                        isLabelVisible: filterBadge > 0,
                                        label: Text('$filterBadge'),
                                        child: const MaterialLucideIcon(Icons.tune, size: 20),
                                      ),
                                      label: const Text('Filtros'),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppColors.brandAccent,
                                        backgroundColor: AppColors.fieldFill,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 14,
                                        ),
                                        side: BorderSide(
                                            color: AppColors.borderSubtle),
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : TextField(
                                controller: _searchController,
                                textInputAction: TextInputAction.search,
                                onSubmitted: (_) => _applyFiltersFromUi(),
                                decoration: _searchDecoration(
                                  onOpenFilters: openFilters,
                                  filterBadge: filterBadge,
                                ),
                              ),
                      ),
                quickFilters: widget.homeRole == AppHomeRole.aliado
                    ? Builder(builder: (context) {
                        final brandField = _activeFilters.brandField;
                        final brandChip = brandField == null
                            ? null
                            : InputChip(
                                label: Text(brandField.value,
                                    overflow: TextOverflow.ellipsis),
                                onDeleted: () {
                                  _activeFilters = CatalogFilters.empty;
                                  _applyFiltersFromUi();
                                },
                                deleteButtonTooltipMessage:
                                    'Quitar filtro de marca',
                              );
                        return Padding(
                          padding: EdgeInsets.fromLTRB(
                              hPad, useBrandedHeader ? 14 : 0, hPad, 8),
                          child: useBrandedHeader
                              ? AliadoCatalogToolbar(
                                  selectedFilter: _selectedQuickFilter,
                                  onFilterSelected: _selectQuickFilter,
                                  resultCount:
                                      _catalogTotal ?? _loadedParts.length,
                                  sortMode: _catalogSortMode,
                                  onSortTap: _openSortSheet,
                                  brandChip: brandChip,
                                )
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    AliadoCatalogQuickFilters(
                                      selected: _selectedQuickFilter,
                                      onSelected: _selectQuickFilter,
                                    ),
                                    if (brandChip != null) brandChip,
                                  ],
                                ),
                        );
                      })
                    : null,
                notice: _catalogSortMode == CatalogSortMode.featured &&
                        widget.homeRole == AppHomeRole.aliado
                    ? Padding(
                        padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF6E5),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFFE8A317).withOpacity(0.35),
                            ),
                          ),
                          child: const Row(
                            children: [
                              MaterialLucideIcon(
                                Icons.star_rounded,
                                size: 18,
                                color: Color(0xFFE8A317),
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Orden Destacados: primero los proveedores con '
                                  'sello dorado por alto volumen.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    height: 1.35,
                                    color: Color(0xFF8A5A00),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : null,
                content: FutureBuilder<List<PartModel>>(
                  future: _partsFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting &&
                        _loadedParts.isEmpty) {
                      return CatalogGridSkeleton(
                        maxWidth: catalogWidth,
                        horizontalPadding: hPad,
                      );
                    }
                    if (snapshot.hasError) {
                      return ListView(
                        padding: const EdgeInsets.all(24),
                        children: [
                          const SizedBox(height: 120),
                          MaterialLucideIcon(Icons.error_outline,
                              size: 48, color: Colors.red.shade700),
                          const SizedBox(height: 12),
                          Text(
                            'No se pudieron cargar los repuestos.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${snapshot.error}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      );
                    }
                    final parts = _loadedParts;
                    final resultsLabel =
                        '${_catalogTotal ?? parts.length} repuestos encontrados';
                    final resultsStyle = TextStyle(
                      fontSize: isDesktopCatalog ? 14 : 13,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    );
                    final showInlineResultsMeta = !useBrandedHeader;

                    if (parts.isEmpty) {
                      return ListView(
                        children: [
                          if (showInlineResultsMeta)
                            Padding(
                              padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 8),
                              child: Text(resultsLabel, style: resultsStyle),
                            ),
                          const SizedBox(height: 120),
                          Center(
                            child: Text(
                              _activeFilters.hasAnyFilter
                                  ? 'No encontramos repuestos con esa búsqueda.'
                                  : 'No hay repuestos disponibles.',
                              style: TextStyle(color: AppColors.textSecondary),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Center(
                              child: TextButton.icon(
                            onPressed: _clearFilters,
                            icon: const MaterialLucideIcon(Icons.restart_alt),
                            label: const Text('Ver todos los repuestos'),
                          )),
                        ],
                      );
                    }

                    // Las vallas publicitarias viven solo en Inicio.
                    if (_hasMoreProducts && !_isLoadingMore) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        _onCatalogScroll();
                      });
                    }
                    return CustomScrollView(
                      controller: _catalogScrollController,
                      slivers: [
                        if (showInlineResultsMeta)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                hPad,
                                4,
                                hPad,
                                0,
                              ),
                              child: Text(
                                resultsLabel,
                                style: resultsStyle,
                              ),
                            ),
                          ),
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            hPad,
                            0,
                            hPad,
                            16,
                          ),
                          sliver: SliverLayoutBuilder(
                            builder: (context, sliverConstraints) {
                              final spacing = AliadoCatalogLayout.gridSpacing(
                                catalogWidth,
                              );
                              final showDistance =
                                  _activeFilters.sortByDistanceFromReference;
                              return SliverCatalogCardRows(
                                columns: crossAxisCount,
                                spacing: spacing,
                                itemCount: parts.length,
                                itemBuilder: (context, index) {
                                  final p = parts[index];
                                  return AliadoProductCard(
                                    part: p,
                                    profile: widget.profile,
                                    compact: true,
                                    showDistanceChips: showDistance,
                                    onTap: () {
                                      CatalogRouteLock.push(
                                        context,
                                        MaterialPageRoute<void>(
                                          builder: (ctx) => ProductDetailScreen(
                                            part: p,
                                          ),
                                        ),
                                      );
                                    },
                                    onImporterTap:
                                        (p.ownerId?.trim().isNotEmpty ?? false)
                                            ? () {
                                                CatalogRouteLock.push(
                                                  context,
                                                  MaterialPageRoute<void>(
                                                    builder: (_) =>
                                                        ImporterStoreProfileScreen(
                                                      importerId:
                                                          p.ownerId!.trim(),
                                                      viewer: widget.profile,
                                                    ),
                                                  ),
                                                );
                                              }
                                            : null,
                                  );
                                },
                              );
                            },
                          ),
                        ),
                        if (_isLoadingMore)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.only(bottom: 24),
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
                      ],
                    );
                  },
                ),
                footer: CatalogCartBar(
                    onOpen: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                              builder: (_) =>
                                  CartScreen(profile: widget.profile)),
                        )),
              );

              if (!useBrandedHeader) return browse;

              final brandField = _activeFilters.brandField;
              final brandChip = brandField == null
                  ? null
                  : InputChip(
                      label: Text(brandField.value,
                          overflow: TextOverflow.ellipsis),
                      onDeleted: () {
                        _activeFilters = CatalogFilters.empty;
                        _applyFiltersFromUi();
                      },
                      deleteButtonTooltipMessage: 'Quitar filtro de marca',
                    );
              final featuredNotice =
                  _catalogSortMode == CatalogSortMode.featured
                      ? Padding(
                          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF6E5),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color:
                                    const Color(0xFFE8A317).withOpacity(0.35),
                              ),
                            ),
                            child: const Row(
                              children: [
                                MaterialLucideIcon(
                                  Icons.star_rounded,
                                  size: 18,
                                  color: Color(0xFFE8A317),
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Orden Destacados: primero los proveedores con '
                                    'sello dorado por alto volumen.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      height: 1.35,
                                      color: Color(0xFF8A5A00),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : null;

              return Stack(
                fit: StackFit.expand,
                children: [
                  FutureBuilder<List<PartModel>>(
                    future: _partsFuture,
                    builder: (context, snapshot) {
                      return CustomScrollView(
                        controller: _catalogScrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          AliadoCatalogBrandedHeader(
                            profile: widget.profile,
                            searchController: _searchController,
                            onSearchSubmitted: _applyFiltersFromUi,
                            onOpenSearch: () =>
                                _openCollapsedCatalogSearch(openFilters),
                            onOpenFilters: openFilters,
                            onMessagesTap: widget.onMessagesTap,
                            onNotificationTap: widget.onNotificationTap,
                            unreadMessages: widget.unreadMessages,
                            unreadNotifications: widget.unreadNotifications,
                            filterBadge: filterBadge,
                          ),
                          AliadoCatalogPinnedFiltersHeader(
                            horizontalPadding: hPad,
                            hasBrandChip: brandChip != null,
                            child: AliadoCatalogToolbar(
                              selectedFilter: _selectedQuickFilter,
                              onFilterSelected: _selectQuickFilter,
                              resultCount:
                                  _catalogTotal ?? _loadedParts.length,
                              sortMode: _catalogSortMode,
                              onSortTap: _openSortSheet,
                              brandChip: brandChip,
                            ),
                          ),
                          if (featuredNotice != null)
                            SliverToBoxAdapter(child: featuredNotice),
                          ..._brandedCatalogContentSlivers(
                            snapshot: snapshot,
                            catalogWidth: catalogWidth,
                            hPad: hPad,
                            crossAxisCount: crossAxisCount,
                            navigationInset: MediaQuery.paddingOf(context).bottom,
                          ),
                        ],
                      );
                    },
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: CatalogCartBar(
                      onOpen: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              CartScreen(profile: widget.profile),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  List<Widget> _brandedCatalogContentSlivers({
    required AsyncSnapshot<List<PartModel>> snapshot,
    required double catalogWidth,
    required double hPad,
    required int crossAxisCount,
    required double navigationInset,
  }) {
    if (snapshot.connectionState == ConnectionState.waiting &&
        _loadedParts.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: true,
          child: CatalogGridSkeleton(
            maxWidth: catalogWidth,
            horizontalPadding: hPad,
          ),
        ),
      ];
    }
    if (snapshot.hasError) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                MaterialLucideIcon(Icons.error_outline,
                    size: 48, color: Colors.red.shade700),
                const SizedBox(height: 12),
                Text(
                  'No se pudieron cargar los repuestos.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    final parts = _loadedParts;
    if (parts.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _activeFilters.hasAnyFilter
                    ? 'No encontramos repuestos con esa búsqueda.'
                    : 'No hay repuestos disponibles.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: _clearFilters,
                icon: const MaterialLucideIcon(Icons.restart_alt),
                label: const Text('Ver todos los repuestos'),
              ),
            ],
          ),
        ),
      ];
    }

    if (_hasMoreProducts && !_isLoadingMore) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _onCatalogScroll();
      });
    }

    final showDistance = _activeFilters.sortByDistanceFromReference;
    final spacing = AliadoCatalogLayout.gridSpacing(catalogWidth);
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 16),
        sliver: SliverCatalogCardRows(
          columns: crossAxisCount,
          spacing: spacing,
          itemCount: parts.length,
          itemBuilder: (context, index) {
            final p = parts[index];
            return AliadoProductCard(
              part: p,
              profile: widget.profile,
              compact: true,
              showDistanceChips: showDistance,
              onTap: () {
                CatalogRouteLock.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (ctx) => ProductDetailScreen(part: p),
                  ),
                );
              },
              onImporterTap: (p.ownerId?.trim().isNotEmpty ?? false)
                  ? () {
                      CatalogRouteLock.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => ImporterStoreProfileScreen(
                            importerId: p.ownerId!.trim(),
                            viewer: widget.profile,
                          ),
                        ),
                      );
                    }
                  : null,
            );
          },
        ),
      ),
      if (_isLoadingMore)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(bottom: 24),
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
      SliverToBoxAdapter(child: SizedBox(height: 72 + navigationInset)),
    ];
  }
}
