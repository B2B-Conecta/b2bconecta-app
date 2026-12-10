import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_search.dart';
import 'package:motolink_pro_app/core/widgets/aliado_home_header.dart';
import 'package:motolink_pro_app/core/widgets/b2b_header_title.dart';
import 'package:motolink_pro_app/core/widgets/header_icon_button.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/admin_dashboard_stats.dart';
import 'package:motolink_pro_app/features/admin/admin_entrepreneur_alerts_card.dart';
import 'package:motolink_pro_app/features/admin/admin_recent_activity.dart';
import 'package:motolink_pro_app/features/admin/admin_revenue_over_time.dart';
import 'package:motolink_pro_app/features/admin/admin_top_products_week.dart';
import 'package:motolink_pro_app/features/admin/quick_actions_card.dart';
import 'package:motolink_pro_app/features/admin/revenue_over_time_chart.dart';

class AdminHomeMobileHeader extends StatelessWidget {
  const AdminHomeMobileHeader({
    super.key,
    required this.onSearch,
    required this.onMessages,
    required this.onNotifications,
    required this.unreadMessages,
    required this.unreadNotifications,
    this.search,
    this.collapseProgress,
    this.searchLabel = 'Búsqueda global',
    this.sectionTitle,
    this.sectionMark = LucideGlyph.shieldCheck,
    this.separateSectionMark = false,
    this.onBack,
  });

  final VoidCallback onSearch;
  final VoidCallback onMessages;
  final VoidCallback onNotifications;
  final int unreadMessages;
  final int unreadNotifications;
  final Widget? search;
  final double? collapseProgress;
  final String searchLabel;
  final String? sectionTitle;
  final LucideGlyph sectionMark;
  final bool separateSectionMark;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final headerSearch = search ??
        (sectionTitle == null
            ? AliadoHeaderSearch.launcher(
                hint: 'Buscar usuario, pedido o SKU…',
                onSearch: onSearch,
                searchLabel: 'Abrir búsqueda global',
              )
            : null);
    final actions = [
      _action(LucideGlyph.messageCircle, 'Chats', onMessages, unreadMessages),
      _action(LucideGlyph.bell, 'Notificaciones', onNotifications,
          unreadNotifications),
    ];
    if (onBack case final back?) {
      return AdminMobileSectionHeader(
        title: sectionTitle ?? 'B2B Conecta',
        onBack: back,
        search: headerSearch,
        collapseProgress: collapseProgress ?? 0,
        actions: actions,
      );
    }
    return AliadoHomeHeader(
      collapseProgress: collapseProgress ?? (sectionTitle == null ? null : 0),
      identity: (_) => Row(children: [
        LucideIcon(sectionMark, size: 31, color: Colors.white),
        if (separateSectionMark) ...[
          const SizedBox(width: 11),
          const SizedBox(
            width: 1,
            height: 30,
            child: ColoredBox(color: Color(0xAAFFFFFF)),
          ),
        ],
        const SizedBox(width: 12),
        if (sectionTitle case final title?)
          Expanded(
            child: B2bHeaderTitle(
              title: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: separateSectionMark ? 17 : 19,
                      height: 1.18,
                      fontWeight: FontWeight.w800)),
            ),
          )
        else
          const Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('B2B Conecta',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800)),
                Text('Administrador',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Color(0xFFE5EFFF), fontSize: 12)),
              ],
            ),
          ),
      ]),
      searchAction: sectionTitle == null || search != null
          ? _action(LucideGlyph.search, searchLabel, onSearch)
          : null,
      actions: actions,
      search: headerSearch == null
          ? null
          : Align(alignment: Alignment.topCenter, child: headerSearch),
    );
  }

  Widget _action(LucideGlyph glyph, String label, VoidCallback onTap,
      [int count = 0]) {
    return HeaderIconButton(
      icon: Icons.circle_outlined,
      iconWidget: LucideIcon(glyph, size: 21, color: Colors.white),
      size: const Size.square(44),
      tooltip: count > 0 ? '$label, $count sin leer' : label,
      iconColor: Colors.white,
      count: count,
      badgeColor: const Color(0xFF9B3026),
      onPressed: onTap,
    );
  }
}

class AdminHomeMobile extends StatelessWidget {
  const AdminHomeMobile({
    super.key,
    required this.header,
    required this.stats,
    required this.revenue,
    required this.activity,
    required this.topProducts,
    required this.allowAdminRole,
    required this.onRefresh,
  });

  final Widget header;
  final AdminDashboardStats stats;
  final AdminRevenueOverTime revenue;
  final AdminRecentActivity activity;
  final AdminTopProductsWeek topProducts;
  final bool allowAdminRole;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: CustomScrollView(
        key: const PageStorageKey('admin-home-mobile'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          header,
          SliverPadding(
            padding: EdgeInsets.fromLTRB(14, 10, 14, bottom + 16),
            sliver: SliverList.list(children: [
              Row(children: [
                const Expanded(
                    child: _SectionTitle('Resumen de operación', size: 23)),
                IconButton(
                  tooltip: 'Actualizar resumen',
                  onPressed: onRefresh,
                  icon: const LucideIcon(LucideGlyph.refreshCw, size: 21),
                ),
              ]),
              const SizedBox(height: 8),
              _OperationsSummary(stats: stats),
              const SizedBox(height: 16),
              const AdminEntrepreneurAlertsCard(compact: true),
              const SizedBox(height: 18),
              const _SectionTitle('Accesos rápidos'),
              const SizedBox(height: 8),
              QuickActionsCard(allowAdminRole: allowAdminRole, mobile: true),
              const SizedBox(height: 18),
              const _SectionTitle('Actividad reciente'),
              const SizedBox(height: 8),
              _ActivityPreview(activity: activity),
              const SizedBox(height: 18),
              RevenueOverTimeChart(series: revenue, mobile: true),
              const SizedBox(height: 18),
              const _SectionTitle('Más vendidos de la semana'),
              const SizedBox(height: 8),
              _TopProductsPreview(controller: topProducts),
            ]),
          ),
        ],
      ),
    );
  }
}

class _OperationsSummary extends StatelessWidget {
  const _OperationsSummary({required this.stats});

  final AdminDashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return ListenableBuilder(
      listenable: stats,
      builder: (context, _) {
        final snapshot = stats.snapshot;
        final pending = stats.pendingConfirmation;
        final pendingLabel = switch (pending) {
          null =>
            stats.loading ? 'Consultando pedidos…' : 'Pedidos por confirmar',
          0 => 'Sin pedidos por confirmar',
          1 => '1 pedido por confirmar',
          _ => '$pending pedidos por confirmar',
        };
        final metrics = [
          ('Usuarios activos', '${snapshot.activeUsers}', LucideGlyph.users),
          ('Pedidos activos', '${snapshot.activeOrders}', LucideGlyph.package),
          (
            'Ingresos del mes',
            'USD ${formatVesAmount(snapshot.revenueUsd)}',
            LucideGlyph.dollarSign
          ),
          (
            'Tasa de cierre',
            '${formatVesAmount(snapshot.conversionPct, fractionDigits: 1)} %',
            LucideGlyph.percent
          ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Panel(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color:
                          pending == 0 ? theme.surfaceSubtle : theme.warningBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 13, vertical: 12),
                      child: Row(children: [
                        LucideIcon(LucideGlyph.packageCheck,
                            size: 28, color: theme.brand),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Text(pendingLabel,
                                style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800))),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: MainShellTabController
                        .navigateToAdminPedidosPendingConfirmation,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Revisar pedidos'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const _SectionTitle('Indicadores'),
            const SizedBox(height: 8),
            LayoutBuilder(builder: (context, constraints) {
              const gap = 8.0;
              final narrow = constraints.maxWidth < 280 ||
                  MediaQuery.textScalerOf(context).scale(16) > 25;
              final width = narrow
                  ? constraints.maxWidth
                  : (constraints.maxWidth - gap) / 2;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final (label, value, glyph) in metrics)
                    SizedBox(
                      width: width,
                      child: _Panel(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LucideIcon(glyph, size: 22, color: theme.brand),
                            const SizedBox(height: 5),
                            Text(stats.hasSnapshot ? value : '—',
                                style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    color: theme.textPrimary)),
                            Text(label,
                                style: TextStyle(
                                    fontSize: 13, color: theme.textSecondary)),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            }),
          ],
        );
      },
    );
  }
}

class _ActivityPreview extends StatelessWidget {
  const _ActivityPreview({required this.activity});

  final AdminRecentActivity activity;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return ListenableBuilder(
      listenable: activity,
      builder: (context, _) {
        final snapshot = activity.snapshot;
        final items = snapshot.isFallback
            ? const <RecentActivityItem>[]
            : snapshot.items.take(3).toList();
        return _Panel(
          child: items.isEmpty
              ? _PreviewState(
                  loading: activity.loading,
                  text: 'Aún no hay actividad reciente disponible.')
              : Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: theme.borderSubtle),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(children: [
                          _RowIcon(items[i].kindGlyph),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(items[i].description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                Text(items[i].actorName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: theme.textSecondary,
                                        fontSize: 12)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 92),
                            child: Text(
                                AdminRecentActivity.formatRelativeEs(
                                    items[i].at),
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                    color: theme.textSecondary, fontSize: 11)),
                          ),
                        ]),
                      ),
                    ],
                  ],
                ),
        );
      },
    );
  }
}

class _TopProductsPreview extends StatelessWidget {
  const _TopProductsPreview({required this.controller});

  final AdminTopProductsWeek controller;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final snapshot = controller.snapshot;
        final items = snapshot.isFallback
            ? const <TopProductWeekRow>[]
            : snapshot.rows.take(3).toList();
        return _Panel(
          child: items.isEmpty
              ? _PreviewState(
                  loading: controller.loading,
                  text: 'No hay ventas recientes disponibles.')
              : Column(children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: theme.borderSubtle),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(children: [
                        if (items[i].imageUrl case final url?)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              url,
                              width: 40,
                              height: 40,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) =>
                                  const _RowIcon(LucideGlyph.package),
                            ),
                          )
                        else
                          const _RowIcon(LucideGlyph.package),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Text(items[i].name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700))),
                        const SizedBox(width: 8),
                        DecoratedBox(
                          decoration: BoxDecoration(
                              color: theme.brandContainer,
                              borderRadius: BorderRadius.circular(9)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            child: Text('${items[i].unitsSold} uds',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ]),
                    ),
                  ],
                ]),
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.size = 18});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(text,
            style: TextStyle(
                fontSize: size, fontWeight: FontWeight.w800, height: 1.15)),
      );
}

class _Panel extends StatelessWidget {
  const _Panel(
      {required this.child,
      this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 4)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: child,
    );
  }
}

class _RowIcon extends StatelessWidget {
  const _RowIcon(this.glyph);

  final LucideGlyph glyph;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          color: theme.brandContainer, borderRadius: BorderRadius.circular(9)),
      child: LucideIcon(glyph, size: 20, color: theme.brand),
    );
  }
}

class _PreviewState extends StatelessWidget {
  const _PreviewState({required this.loading, required this.text});

  final bool loading;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : Text(text,
                style: TextStyle(
                    color: B2BThemeExtension.of(context).textSecondary)),
      );
}
