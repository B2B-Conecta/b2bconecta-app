import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/layout/aliado_bottom_nav.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_search.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/admin_dashboard_stats.dart';
import 'package:motolink_pro_app/features/admin/admin_global_search_modal.dart';
import 'package:motolink_pro_app/features/admin/admin_home_mobile.dart';
import 'package:motolink_pro_app/features/admin/admin_recent_activity.dart';
import 'package:motolink_pro_app/features/admin/admin_revenue_over_time.dart';
import 'package:motolink_pro_app/features/admin/admin_top_products_week.dart';

void main() {
  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.45)]) {
    testWidgets('global search fits its content and keyboard at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAdminGlobalSearchModal(context),
              child: const Text('Abrir búsqueda'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Abrir búsqueda'));
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      final lastShortcut = find.text('Devoluciones en revisión');
      final list = find.descendant(of: sheet, matching: find.byType(ListView));
      expect(lastShortcut.hitTestable(), findsOneWidget);
      final shortcutsBottom = tester.getBottomLeft(lastShortcut).dy;
      expect(tester.getBottomLeft(sheet).dy - shortcutsBottom, lessThan(72));

      tester.view.viewInsets = const FakeViewPadding(bottom: 500);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(list).dy, lessThanOrEqualTo(320));
      await tester.drag(list, const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(lastShortcut.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('mobile admin home scrolls and works at ${width.toInt()} px',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      int? destination;
      var searchOpens = 0;
      MainShellTabController.register((index) => destination = index);
      addTearDown(MainShellTabController.unregister);
      final stats = AdminDashboardStats(
        seed: const AdminDashboardStatsSnapshot(
          activeUsers: 25,
          activeUsersDeltaPct: 0,
          activeOrders: 26,
          activeOrdersDeltaPct: 0,
          revenueUsd: 840,
          revenueDeltaPct: 0,
          bcvRate: null,
          conversionPct: 18.4,
          conversionDeltaPct: 0,
        ),
      );
      final from = DateTime(2026, 11, 1);
      final revenue = AdminRevenueOverTime(
        seed: AdminRevenueOverTimeSnapshot(
          from: from,
          to: from.add(const Duration(days: 29)),
          bcvRate: null,
          points: [
            for (var i = 0; i < 30; i++)
              RevenueDayPoint(
                date: from.add(Duration(days: i)),
                usd: 28,
                previousUsd: 10,
              ),
          ],
        ),
      );
      final activity = AdminRecentActivity(
        seed: AdminRecentActivitySnapshot(items: [
          RecentActivityItem(
            id: 'example',
            kind: RecentActivityKind.orderCreated,
            actorName: 'Taller de prueba',
            description: 'Nuevo pedido',
            at: from,
          ),
        ]),
      );
      final products = AdminTopProductsWeek(
        seed: const AdminTopProductsWeekSnapshot(rows: [
          TopProductWeekRow(
            productKey: 'example',
            name: 'Pastillas de freno',
            unitsSold: 12,
            revenueUsd: 180,
            monthProgress: .5,
            trendPct: 0,
            spark: [],
          ),
        ]),
      );
      addTearDown(stats.dispose);
      addTearDown(revenue.dispose);
      addTearDown(activity.dispose);
      addTearDown(products.dispose);

      await tester.pumpWidget(MaterialApp(
        theme: withAdminButtonColors(buildAppTheme(), mobile: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar: AliadoBottomNav.admin(
            currentIndex: 0,
            onTap: (_) {},
            badgeFor: (_) => null,
          ),
          body: AdminHomeMobile(
            header: AdminHomeMobileHeader(
              onSearch: () => searchOpens++,
              onMessages: () {},
              onNotifications: () {},
              unreadMessages: 0,
              unreadNotifications: 0,
            ),
            stats: stats,
            revenue: revenue,
            activity: activity,
            topProducts: products,
            onRefresh: () async {},
            allowAdminRole: false,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Resumen de operación'), findsOneWidget);
      final shield = find.descendant(
        of: find.byType(AdminHomeMobileHeader),
        matching: find.byWidgetPredicate((widget) =>
            widget is LucideIcon && widget.glyph == LucideGlyph.shieldCheck),
      );
      expect(tester.widget<LucideIcon>(shield).color, Colors.white);
      expect(tester.getSize(shield), const Size.square(31));
      final homeSearch = tester.getSize(find.byType(InputDecorator).first);
      await tester.tap(find.byType(TextField));
      final review = find.widgetWithText(FilledButton, 'Revisar pedidos');
      final reviewMaterial =
          find.descendant(of: review, matching: find.byType(Material));
      expect(tester.widget<Material>(reviewMaterial.first).color,
          AppColors.primaryAction);
      await tester.tap(review);
      expect(destination, MainShellTabController.adminPedidosTabIndex);

      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Pastillas de freno'),
        270,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('12 uds').hitTestable(), findsOneWidget);
      expect(find.text('Inicio').hitTestable(), findsOneWidget);
      expect(find.text('Buscar usuario, pedido o SKU…').hitTestable(),
          findsNothing);
      await tester.tap(find.byTooltip('Búsqueda global'));
      expect(searchOpens, 2);
      expect(tester.takeException(), isNull);

      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: withAdminButtonColors(buildAppTheme(), mobile: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: AliadoHeaderSearch(
            controller: controller,
            hint: 'Buscar pedido, tienda o SKU…',
            onSearch: () {},
            onFilters: () {},
          ),
        ),
      ));
      expect(tester.getSize(find.byType(InputDecorator)), homeSearch);
    });
  }
}
