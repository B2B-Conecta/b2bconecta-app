part of 'importer_home_dashboard.dart';

extension on _ImporterHomeDashboardState {
  Widget _mobileHome() {
    final theme = B2BThemeExtension.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final typography = Theme.of(context).textTheme.apply(
          fontFamily: iosChromeFontFallback.first,
          fontFamilyFallback: iosChromeFontFallback.sublist(1),
        );

    Widget section(Widget child, {double top = 12}) => SliverPadding(
          padding: EdgeInsets.fromLTRB(14, top, 14, 0),
          sliver: SliverToBoxAdapter(child: child),
        );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Theme(
        data: Theme.of(context).copyWith(textTheme: typography),
        child: ColoredBox(
          color: Theme.of(context).brightness == Brightness.dark
              ? theme.background
              : const Color(0xFFF4F6F9),
          child: RefreshIndicator(
            onRefresh: _refresh,
            edgeOffset: AliadoHeaderMetrics.topInset(context) +
                AliadoHeaderMetrics.toolbarHeight(context),
            color: theme.brand,
            child: CustomScrollView(
              key: const PageStorageKey('importer-mobile-home'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                _mobileHeader(),
                section(
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Tu negocio, al día',
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Ver inducción',
                        onPressed: () => ImporterWebInduction.show(
                          context: context,
                          profileId: widget.profile.id,
                        ),
                        icon: LucideIcon(
                          LucideGlyph.sparkles,
                          size: 18,
                          color: theme.brand,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Actualizar resumen',
                        onPressed: widget.onRefreshSummary ?? _reload,
                        icon: LucideIcon(
                          LucideGlyph.refreshCw,
                          size: 18,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  top: 8,
                ),
                section(
                  FutureBuilder<InventoryMetrics>(
                    future: _metrics,
                    builder: (_, snapshot) => _summary(snapshot),
                  ),
                  top: 0,
                ),
                section(_mobileSetup(urgent: true), top: 0),
                section(
                  ImporterRecentOrdersCard(
                    reloadToken: _revision,
                    mobileHome: true,
                  ),
                ),
                section(_mobileSales(), top: 16),
                section(
                  ImporterActivePromoBanner(
                    key: ValueKey('promos-$_revision'),
                    padding: EdgeInsets.zero,
                    compact: true,
                  ),
                ),
                section(_mobileSetup(urgent: false), top: 0),
                section(
                  ImporterThirdPartyAdsCarousel(
                    key: ValueKey('ads-$_revision'),
                    padding: const EdgeInsets.only(top: 4),
                  ),
                  top: 0,
                ),
                SliverToBoxAdapter(
                  child: SizedBox(height: 18 + bottomInset),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mobileHeader() {
    final onSearch = widget.onSearch;
    final theme = Theme.of(context);
    return ImporterMobileHeader(
      profile: widget.profile,
      onSearch: onSearch,
      onMessagesTap: widget.onMessagesTap,
      onNotificationTap: widget.onNotificationTap,
      unreadMessages: widget.unreadMessages,
      unreadNotifications: widget.unreadNotifications,
      search: Padding(
        padding: AliadoHeaderMetrics.searchPadding,
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: onSearch,
              icon: const LucideIcon(LucideGlyph.search, size: 19),
              label: const Text(
                importerSearchHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                minimumSize: const Size(0, 48),
                backgroundColor: theme.brightness == Brightness.dark
                    ? theme.colorScheme.surface
                    : Colors.white,
                foregroundColor: theme.colorScheme.onSurfaceVariant,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _mobileSetup({required bool urgent}) =>
      FutureBuilder<InventoryMetrics>(
        future: _metrics,
        builder: (_, snapshot) {
          final metrics = snapshot.data;
          if (metrics == null) return const SizedBox.shrink();
          final blocksSelling = !widget.profile.isComplete ||
              metrics.totalProducts <= metrics.paused;
          final checklist = ImporterOnboardingChecklist.evaluate(
            profile: widget.profile,
            metrics: metrics,
          );
          if (checklist.isComplete || urgent != blocksSelling) {
            return const SizedBox.shrink();
          }
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: ImporterOnboardingChecklistCard(
              compact: !urgent,
              checklist: checklist,
              onOpenProfile:
                  MainShellTabController.navigateToProfileKycDocumentation,
              onAddProduct: () =>
                  MainShellTabController.navigateToImporterInventory(
                filter: 'agregar',
              ),
            ),
          );
        },
      );

  Widget _mobileInventorySummary(AsyncSnapshot<InventoryMetrics> snapshot) {
    final theme = B2BThemeExtension.of(context);
    final metrics = snapshot.data;
    final active = metrics == null
        ? 0
        : (metrics.totalProducts - metrics.paused)
            .clamp(0, metrics.totalProducts);
    return DecoratedBox(
      key: const ValueKey('importer-inventory-summary'),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Salud de inventario',
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Flexible(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () =>
                          MainShellTabController.navigateToImporterInventory(),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      child: const Text(
                        'Ver inventario',
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (snapshot.hasError)
              TextButton(
                onPressed: _reload,
                child: const Text('Reintentar cargar inventario'),
              )
            else if (metrics == null)
              const LinearProgressIndicator(minHeight: 2)
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _InventoryCount(
                      count: active,
                      label: 'activos',
                      filter: 'activos',
                      fill: theme.successBg,
                    ),
                  ),
                  Expanded(
                    child: _InventoryCount(
                      count: metrics.outOfStock,
                      label: 'sin stock',
                      filter: 'sin_stock',
                      fill: theme.warningBg,
                      divider: true,
                    ),
                  ),
                  Expanded(
                    child: _InventoryCount(
                      count: metrics.paused,
                      label: 'pausados',
                      filter: 'pausados',
                      fill: theme.surfaceSubtle,
                      divider: true,
                    ),
                  ),
                ],
              ),
              if (metrics.outOfStock > 0)
                TextButton(
                  onPressed: () =>
                      MainShellTabController.navigateToImporterInventory(
                    filter: 'sin_stock',
                  ),
                  child: const Text('Revisar sin stock'),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _mobileSales() => FutureBuilder<ImporterSalesSnapshot>(
        future: _sales,
        builder: (context, snapshot) {
          final theme = B2BThemeExtension.of(context);
          final sales = snapshot.data;
          final current = snapshot.connectionState == ConnectionState.done;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _MobileSalesPanel(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Desempeño de ventas',
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      GlassPopupMenuButton<int>(
                        tooltip: 'Período de ventas',
                        initialValue: _days,
                        onSelected: _changeSalesPeriod,
                        itemBuilder: (_) => [
                          for (final days in [7, 30])
                            PopupMenuItem(
                              value: days,
                              child: Text('Últimos $days días'),
                            ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('$_days días'),
                              const SizedBox(width: 4),
                              const LucideIcon(LucideGlyph.chevronDown,
                                  size: 15),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!current)
                    const LinearProgressIndicator(minHeight: 2)
                  else if (sales == null)
                    TextButton(
                      onPressed: _retrySales,
                      child: const Text('Reintentar cargar ventas'),
                    )
                  else ...[
                    FutureBuilder<ImporterSalesTrend?>(
                      future: _salesTrend,
                      builder: (_, trendSnapshot) {
                        final trend = trendSnapshot.data;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (trendSnapshot.connectionState !=
                                ConnectionState.done)
                              const LinearProgressIndicator(minHeight: 2)
                            else if (trend == null)
                              TextButton(
                                onPressed: _retrySales,
                                child:
                                    const Text('Reintentar cargar el gráfico'),
                              )
                            else if (trend.orderCount == 0)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Text('Sin pedidos en este período.'),
                              )
                            else
                              _SalesBars(buckets: trend.buckets),
                            const Divider(height: 16),
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 12,
                              runSpacing: 4,
                              children: [
                                Text(
                                  '${formatRefAmount(sales.revenueRef)} REF',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 17,
                                  ),
                                ),
                                if (trendSnapshot.connectionState ==
                                        ConnectionState.done &&
                                    trend != null)
                                  Text(
                                    trend.orderCount == 1
                                        ? '1 pedido'
                                        : '${trend.orderCount} pedidos',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          useSafeArea: true,
                          isScrollControlled: true,
                          showDragHandle: true,
                          builder: (sheet) => ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: MediaQuery.sizeOf(sheet).height * .85,
                            ),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                              child: ImporterSalesSnapshotCard(snapshot: sales),
                            ),
                          ),
                        ),
                        child: const Text('Ver desglose'),
                      ),
                    ),
                  ],
                ],
              ),
              if (current && sales != null) ...[
                const SizedBox(height: 12),
                _MobileSalesPanel(
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Más vendidos',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (sales.topProducts.isNotEmpty)
                          Flexible(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: () => showImporterSalesProductSheet(
                                  context: context,
                                  kind: 'top',
                                  days: sales.days,
                                ),
                                child: const Text('Ver todos'),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (sales.topProducts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                            'Aún no hay productos vendidos en este período.'),
                      )
                    else
                      FutureBuilder<Map<String, String>>(
                        future: _salesPhotos,
                        builder: (_, photos) => Column(
                          children: [
                            for (final part in sales.topProducts.take(3))
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: _SalesThumbnail(
                                  url: photos.data?[part.productId],
                                ),
                                title: Text(
                                  part.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                ),
                                trailing: Text(
                                  '${part.units} uds',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                ),
                                onTap: () => showImporterSalesSkuSheet(
                                  context: context,
                                  snapshot: sales,
                                  product: part,
                                  lowRotation: false,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          );
        },
      );
}

class _MobileSalesPanel extends StatelessWidget {
  const _MobileSalesPanel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Material(
      color: theme.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _SalesBars extends StatelessWidget {
  const _SalesBars({required this.buckets});

  final List<ImporterSalesBucket> buckets;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final peak = buckets.fold(0.0,
        (max, bucket) => bucket.revenueRef > max ? bucket.revenueRef : max);
    if (peak <= 0) return const Text('Sin importe registrado en el período.');
    final limit = (peak / 3).ceilToDouble() * 3;
    final dates = MaterialLocalizations.of(context);
    final labelStyle = TextStyle(fontSize: 10, color: theme.textSecondary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('REF', style: labelStyle),
        const SizedBox(height: 4),
        SizedBox(
          height: 104,
          child: Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final fraction in [1, 2 / 3, 1 / 3, 0])
                    Text(
                      formatRefAmount(limit * fraction, fractionDigits: 0),
                      style: labelStyle,
                    ),
                ],
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (var i = 0; i < 4; i++)
                            Divider(height: 1, color: theme.borderSubtle),
                        ],
                      ),
                      Row(
                        children: [
                          for (final bucket in buckets)
                            Expanded(
                              child: Tooltip(
                                message:
                                    '${formatEsShortDateTime(bucket.from)} – '
                                    '${formatEsShortDateTime(bucket.to)} · '
                                    '${formatRefAmount(bucket.revenueRef)} REF',
                                triggerMode: TooltipTriggerMode.tap,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: FractionallySizedBox(
                                    heightFactor: (bucket.revenueRef / limit)
                                        .clamp(0.0, 1.0),
                                    widthFactor: .72,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: theme.brand,
                                        borderRadius:
                                            const BorderRadius.vertical(
                                          top: Radius.circular(4),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(dates.formatShortMonthDay(buckets.first.from.toLocal()),
                style: labelStyle),
            Text(dates.formatShortMonthDay(buckets.last.to.toLocal()),
                style: labelStyle),
          ],
        ),
      ],
    );
  }
}

class _SalesThumbnail extends StatelessWidget {
  const _SalesThumbnail({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final placeholder = Center(
      child:
          LucideIcon(LucideGlyph.package, size: 20, color: theme.textSecondary),
    );
    return SizedBox.square(
      dimension: 44,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: ColoredBox(
          color: theme.surfaceSubtle,
          child: url == null || url!.isEmpty
              ? placeholder
              : Image.network(
                  url!,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => placeholder,
                ),
        ),
      ),
    );
  }
}

class _InventoryCount extends StatelessWidget {
  const _InventoryCount({
    required this.count,
    required this.label,
    required this.filter,
    required this.fill,
    this.divider = false,
  });

  final num count;
  final String label;
  final String filter;
  final Color fill;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: divider ? Border(left: BorderSide(color: theme.border)) : null,
      ),
      child: TextButton(
        onPressed: () =>
            MainShellTabController.navigateToImporterInventory(filter: filter),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          foregroundColor: theme.textPrimary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
