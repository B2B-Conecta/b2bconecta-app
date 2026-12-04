part of 'importer_inventory_dashboard.dart';

extension on _ImporterInventoryDashboardState {
  Widget _mobileInventory(ProfileModel profile) {
    final theme = B2BThemeExtension.of(context);
    final top = AliadoHeaderMetrics.topInset(context) +
        AliadoHeaderMetrics.toolbarHeight(context);
    const horizontalPadding = 14.0;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        extendBody: true,
        backgroundColor: Colors.transparent,
        body: RefreshIndicator(
          onRefresh: _pullToRefresh,
          edgeOffset: top,
          color: theme.brand,
          child: FutureBuilder<List<PartModel>>(
            future: _partsFuture,
            builder: (context, snapshot) => CustomScrollView(
              controller: _inventoryScrollController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                ImporterMobileHeader(
                  profile: profile,
                  onMessagesTap: widget.onMessagesTap,
                  onNotificationTap: widget.onNotificationTap,
                  unreadMessages: widget.unreadMessages,
                  unreadNotifications: widget.unreadNotifications,
                  onSearch: _revealInventorySearch,
                  search: AliadoHeaderSearch(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    hint: 'Buscar nombre o SKU…',
                    searchLabel: 'Buscar productos',
                    filterLabel: 'Filtrar productos',
                    filterCount: _advancedFilterCount,
                    onSearch: _submitInventorySearch,
                    onClear: () {
                      _searchController.clear();
                      _submitInventorySearch();
                    },
                    onFilters: () {
                      _searchFocus.unfocus();
                      _openFilters();
                    },
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
                    child: Text(
                      'Inventario',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: theme.textPrimary,
                      ),
                    ),
                  ),
                ),
                PinnedHeaderSliver(child: _mobileQuickFilters(theme)),
                SliverToBoxAdapter(child: _mobileInventoryActions(theme)),
                ..._inventoryBodySlivers(
                  snapshot,
                  isDesktop: false,
                  hPad: horizontalPadding,
                  listBottomPadding: 12 + MediaQuery.paddingOf(context).bottom,
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: _inSelectionMode
            ? ImporterTourAnchor(
                target: ImporterTourTarget.inventorySelection,
                advanceOnTap: false,
                child:
                    _buildSelectionBottomBar(isDesktop: false, overlay: false),
              )
            : null,
      ),
    );
  }

  Future<void> _revealInventorySearch() async {
    if (_inventoryScrollController.hasClients) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _inventoryScrollController.jumpTo(0);
      } else {
        await _inventoryScrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    }
    if (mounted) _searchFocus.requestFocus();
  }

  void _submitInventorySearch() {
    _searchFocus.unfocus();
    _reloadInventory(refreshMetrics: false);
    if (_inventoryScrollController.hasClients) {
      _inventoryScrollController.jumpTo(0);
    }
  }

  Widget _mobileQuickFilters(B2BThemeExtension theme) {
    final filters = [
      if (_categoryFilter != 'Todas') _categoryFilter,
      if (_photoFilter == ProductPhotoListFilter.withPhotos) 'Con fotos',
      if (_photoFilter == ProductPhotoListFilter.withoutPhotos) 'Sin fotos',
      if (_filterLowStock) 'No alcanza el mínimo',
    ];
    return ColoredBox(
      color: AppColors.background,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_inSelectionMode)
              Row(
                children: [
                  const Expanded(child: Text('Selecciona los productos')),
                  TextButton(
                    onPressed: () =>
                        _setSelectionMode(_InventorySelectionMode.none),
                    child: const Text('Cancelar'),
                  ),
                ],
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (index, label) in const [
                      (0, 'Todos'),
                      (1, 'Publicados'),
                      (4, 'Sin stock'),
                      (2, 'Pausados'),
                      (3, 'Con stock'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ChoiceChip(
                          label: Text(label),
                          selected: _quickView == index,
                          onSelected: (_) => _selectQuickView(index),
                          showCheckmark: false,
                          backgroundColor: theme.surfaceCard,
                          selectedColor: const Color(0xFF004BDD),
                          shape: const StadiumBorder(),
                          side: BorderSide(
                            color: _quickView == index
                                ? Colors.transparent
                                : theme.borderStrong,
                          ),
                          labelStyle: TextStyle(
                            color: _quickView == index
                                ? Colors.white
                                : theme.textPrimary,
                            fontWeight: _quickView == index
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (filters.isNotEmpty)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      filters.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 12, color: theme.textSecondary),
                    ),
                  ),
                  TextButton(
                    onPressed: _resetFilters,
                    child: const Text('Restablecer'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _mobileInventoryActions(B2BThemeExtension theme) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: FutureBuilder<InventoryMetrics>(
                    future: _metricsFuture,
                    builder: (_, snapshot) => Text(
                      inventoryRegisteredLabel(
                        registered: snapshot.data?.totalProducts,
                        matching: _matchingTotal,
                        filtering: _inventoryFiltersActive,
                      ),
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Actualizar inventario',
                  onPressed: _reload,
                  icon: const LucideIcon(LucideGlyph.refreshCw, size: 18),
                ),
              ],
            ),
            if (!_inSelectionMode)
              LayoutBuilder(
                builder: (context, constraints) {
                  final add = FilledButton.icon(
                    onPressed: () => _openEditor(null),
                    icon: const LucideIcon(LucideGlyph.plus, size: 18),
                    label: const Text('Nuevo producto'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                    ),
                  );
                  final tools = ImporterTourAnchor(
                    target: ImporterTourTarget.inventoryTools,
                    priority: 2,
                    advanceOnTap: false,
                    child: OutlinedButton.icon(
                      onPressed: _openMobileInventoryTools,
                      icon: const LucideIcon(LucideGlyph.wrench, size: 18),
                      label: const Text('Herramientas'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                      ),
                    ),
                  );
                  if (constraints.maxWidth < 280 ||
                      MediaQuery.textScalerOf(context).scale(14) > 21) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [add, const SizedBox(height: 8), tools],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: add),
                      const SizedBox(width: 8),
                      Expanded(child: tools),
                    ],
                  );
                },
              ),
          ],
        ),
      );

  Future<void> _openMobileInventoryTools() async {
    _searchFocus.unfocus();
    ImporterWebInduction.setMobileInventoryToolsOpen(true);
    try {
      ModalRoute<String>? toolsRoute;
      final action = await showModalBottomSheet<String>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheetContext) {
          toolsRoute = ModalRoute.of<String>(sheetContext);
          return const _InventoryToolsSheet();
        },
      );
      await toolsRoute?.completed;
      if (mounted && action != null) await _runInventoryTool(action);
    } finally {
      ImporterWebInduction.setMobileInventoryToolsOpen(false);
    }
  }
}

class _InventoryToolsSheet extends StatelessWidget {
  const _InventoryToolsSheet();

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);

    Widget item(String action, LucideGlyph icon, String label,
            {String? detail}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Material(
            color: theme.surfaceSubtle,
            borderRadius: BorderRadius.circular(12),
            child: ListTile(
              leading: LucideIcon(icon, color: theme.brand, size: 22),
              title: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: detail == null ? null : Text(detail),
              trailing: const LucideIcon(LucideGlyph.chevronRight, size: 18),
              onTap: () => Navigator.pop(context, action),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        );

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .80),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Herramientas de inventario',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar herramientas',
                  onPressed: () => Navigator.maybePop(context),
                  icon: const LucideIcon(LucideGlyph.close, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 8),
            item('import', LucideGlyph.fileText, 'Importar catálogo',
                detail: kIsWeb ? 'Excel, CSV o PDF' : 'Excel o CSV'),
            item('photos', LucideGlyph.image, 'Importar fotos',
                detail: 'Archivo ZIP'),
            item('labels', LucideGlyph.scanLine, 'Etiquetas QR'),
            item('combined-minimums', LucideGlyph.package,
                'Mínimos combinables'),
            item('export', LucideGlyph.download, 'Exportar inventario',
                detail: 'Archivo Excel'),
            const Divider(),
            item('select', LucideGlyph.circlePause, 'Publicar o pausar varios'),
            if (!kIsWeb)
              item('inventory-web', LucideGlyph.externalLink,
                  'Abrir Inventario en la web',
                  detail: 'Importa PDF y prepara fotos automáticamente'),
            ExpansionTile(
              initiallyExpanded: false,
              title: const Text('Más herramientas'),
              children: [
                item('template', LucideGlyph.download, 'Descargar plantilla'),
                item('help', LucideGlyph.circleAlert, 'Ayuda de importación'),
                item('share', LucideGlyph.store, 'Compartir vitrina / QR'),
                item('delete', LucideGlyph.trash2, 'Eliminar varios'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
