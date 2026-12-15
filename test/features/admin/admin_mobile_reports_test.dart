import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/layout/aliado_bottom_nav.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/admin_home_mobile.dart';
import 'package:motolink_pro_app/features/admin/admin_mobile_reports_widgets.dart';
import 'package:motolink_pro_app/features/admin/admin_reports_hub_panel.dart';
import 'package:motolink_pro_app/features/admin/admin_reports_hub_section.dart';
import 'package:motolink_pro_app/features/admin/encomiendas_filters_bar.dart';
import 'package:motolink_pro_app/features/admin/encomiendas_orders_table.dart';
import 'package:motolink_pro_app/features/admin/encomiendas_report_excel_service.dart';
import 'package:motolink_pro_app/features/admin/executive_summary_cards.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime.now();
  String date(int days) => now.add(Duration(days: days)).toIso8601String();
  DateTime day(int offset) => DateTime(now.year, now.month, now.day + offset);
  final shippingRequests = <Uri>[];
  late List<Map<String, Object?>> shipments;

  Map<String, Object?> shipment(String id, String status, {DateTime? created}) =>
      {
        'id': id,
        'product_id': id,
        'aliado_id': 'retailer',
        'importador_id': 'supplier',
        'status': status,
        'cantidad': 2,
        'precio_total_usd': 10,
        'created_at': created?.toIso8601String() ?? date(-2),
        'aliado': {'business_name': 'Taller de prueba', 'ciudad': 'Caracas'},
      };

  setUp(() {
    shippingRequests.clear();
    shipments = [
      shipment('SHIP0001', 'en_transito'),
      shipment('SHIP0002', 'entregado'),
    ];
  });

  List<Map<String, Object?>> shipmentsFor(Uri url) {
    final bounds = url.queryParametersAll['created_at'] ?? [];
    return shipments.where((shipment) {
      final created = DateTime.parse(shipment['created_at'] as String);
      return bounds.every((bound) {
        final timestamp =
            DateTime.parse(bound.substring(bound.indexOf('.') + 1));
        return bound.startsWith('gte.')
            ? !created.isBefore(timestamp)
            : created.isBefore(timestamp);
      });
    }).toList();
  }

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'test-key',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false, detectSessionInUri: false),
      httpClient: MockClient((request) async {
        final endpoint = request.url.pathSegments.last;
        if (endpoint == 'transaction_requests') {
          shippingRequests.add(request.url);
        }
        final Object response = switch (endpoint) {
          'transaction_requests' => shipmentsFor(request.url),
          'promo_campaigns' => [
              {
                'id': 'promo-1',
                'internal_title': 'Campaña vigente',
                'is_active': true,
                'starts_at': date(-2),
                'ends_at': date(5)
              },
              {
                'id': 'promo-2',
                'internal_title': 'Campaña futura',
                'is_active': true,
                'starts_at': date(3),
                'ends_at': date(6)
              },
            ],
          'list_admin_external_referrers' => [
              {
                'id': 'ref-1',
                'full_name': 'Referente activo',
                'code': 'ACTIVO',
                'active': true,
                'referred_count': 8
              },
              {
                'id': 'ref-2',
                'full_name': 'Referente inactivo',
                'code': 'PAUSADO',
                'active': false,
                'referred_count': 3
              },
            ],
          'admin_postventa_resumen' => {
              'importers': [
                {
                  'importador_id': 'supplier',
                  'importer_name': 'Proveedor de prueba',
                  'devoluciones': 2,
                  'abiertas': 1,
                  'saldo_vigente': 45
                },
              ],
              'casos': [
                {
                  'id': 'return-1',
                  'product_name': 'Repuesto reciente',
                  'created_at': date(-10),
                  'status': 'abierta'
                },
                {
                  'id': 'return-2',
                  'product_name': 'Repuesto antiguo',
                  'created_at': date(-40),
                  'status': 'rechazada'
                },
              ],
            },
          _ => [],
        };
        return http.Response(jsonEncode(response), 200,
            request: request, headers: {'content-type': 'application/json'});
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  for (final (width, mobile) in [(1440.0, false), (390.0, true)]) {
    testWidgets('Encomiendas uses inclusive calendar days at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(MainShellTabController.unregister);

      shipments = [
        shipment('ONCUTOFF', 'entregado', created: day(-29)),
        shipment('DAYBEFOR', 'entregado', created: day(-30)),
        shipment('ENDOFNOW', 'en_transito',
            created: day(1).subtract(const Duration(microseconds: 1))),
        shipment('TOMORROW', 'en_transito', created: day(1)),
      ];
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(body: AdminReportsHubPanel()),
      ));
      await tester.pumpAndSettle();

      void expectPeriod(int days) {
        expect(
          shippingRequests.last.queryParametersAll['created_at'],
          unorderedEquals([
            'gte.${day(1 - days).toUtc().toIso8601String()}',
            'lt.${day(1).toUtc().toIso8601String()}',
          ]),
        );
      }

      Future<void> selectPeriod(int current, int next) async {
        if (mobile) {
          await tester.tap(find.text('Últimos $current días').hitTestable());
        } else {
          final menu = find.byType(PopupMenuButton<EncomiendasPeriodPreset>);
          expect(tester.widget<PopupMenuButton<EncomiendasPeriodPreset>>(menu).enabled,
              isTrue);
          tester.state<PopupMenuButtonState<EncomiendasPeriodPreset>>(menu)
              .showButtonMenu();
        }
        await tester.pumpAndSettle();
        expect(find.text('Rango personalizado'), findsOneWidget);
        final label = 'Últimos $next días';
        await tester.tap(mobile
            ? find.widgetWithText(MenuItemButton, label)
            : find.widgetWithText(CheckedPopupMenuItem<EncomiendasPeriodPreset>, label));
        await tester.pumpAndSettle();
      }

      expect(find.text('Últimos 30 días'), findsOneWidget);
      expectPeriod(30);
      await selectPeriod(30, 7);
      expectPeriod(7);
      await selectPeriod(7, 90);
      expectPeriod(90);
      await selectPeriod(90, 30);
      expectPeriod(30);

      if (mobile) {
        final metrics = tester.widget<AdminReportMetrics>(
            find.byType(AdminReportMetrics));
        expect(metrics.metrics.map((metric) => metric.value), ['2', '1', '1']);
      } else {
        final summary = tester.widget<ExecutiveSummaryStaticCards>(
            find.byType(ExecutiveSummaryStaticCards));
        expect(summary.orders.map((row) => row.id),
            unorderedEquals(['ONCUTOFF', 'ENDOFNOW']));
      }

      final table = find.byType(EncomiendasOrdersTable);
      await tester.scrollUntilVisible(table, 160,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      final orders = tester.widget<EncomiendasOrdersTable>(table).orders;
      expect(orders.map((row) => row.id),
          unorderedEquals(['ONCUTOFF', 'ENDOFNOW']));
      final workbook = Excel.decodeBytes(
          EncomiendasReportExcelService.buildReportBytes(orders));
      final ids = workbook.tables['Encomiendas']!.rows
          .where((row) => row.isNotEmpty)
          .map((row) => row.first?.value?.toString())
          .skipWhile((value) => value != 'ID pedido')
          .skip(1);
      expect(ids, unorderedEquals(['ONCUTOFF', 'ENDOFNOW']));
    });
  }

  testWidgets('desktop reports raise independent cards', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(MainShellTabController.unregister);

    for (final (section, title) in [
      (AdminReportsHubSection.promos, 'Campaña vigente'),
      (AdminReportsHubSection.referidos, 'Referente activo'),
      (AdminReportsHubSection.devoluciones, 'Proveedor de prueba'),
    ]) {
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: AdminReportsHubPanel(section: section)),
      ));
      await tester.pumpAndSettle();

      final cardTitle = find.text(title);
      expect(cardTitle.hitTestable(), findsOneWidget);
      final sharedShadow =
          B2BThemeExtension.cardShadowOf(tester.element(cardTitle)).single;
      expect(
        find.ancestor(
          of: cardTitle,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is BoxDecoration &&
                ((widget.decoration as BoxDecoration).boxShadow
                        ?.contains(sharedShadow) ??
                    false),
          ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.45)]) {
    testWidgets('mobile reports keep tabs and real filters at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(MainShellTabController.unregister);

      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar: AliadoBottomNav.admin(
            currentIndex: MainShellTabController.adminReportesTabIndex,
            onTap: (_) {},
            badgeFor: (_) => null,
          ),
          body: AdminReportsHubPanel(
            mobileHeader: AdminHomeMobileHeader(
              sectionTitle: 'Reportes',
              sectionMark: LucideGlyph.shieldUser,
              separateSectionMark: true,
              onSearch: () {},
              onMessages: () {},
              onNotifications: () {},
              unreadMessages: 0,
              unreadNotifications: 0,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Resumen de envíos'), findsOneWidget);
      expect(find.text('Últimos 30 días'), findsOneWidget);
      await tester.tap(find.text('Filtros'));
      await tester.pumpAndSettle();
      final filtersSheet = find.byType(BottomSheet);
      expect(filtersSheet, findsOneWidget);
      expect(tester.getBottomLeft(filtersSheet).dy, 820);
      expect(find.text('Filtros avanzados'), findsOneWidget);

      final importerSearch =
          find.widgetWithText(TextField, 'Buscar mayorista…');
      tester.view.viewInsets = const FakeViewPadding(bottom: 360);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(importerSearch, 'Delta');
      await tester.pumpAndSettle();
      final apply = find.widgetWithText(FilledButton, 'Aplicar');
      await tester.ensureVisible(apply);
      await tester.pumpAndSettle();
      expect(apply.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      await tester.tap(find
          .descendant(of: filtersSheet, matching: find.text('Todas'))
          .hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Factura fiscal').last.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(apply.hitTestable());
      await tester.pumpAndSettle();
      expect(filtersSheet, findsNothing);
      await tester.tap(find.text('Filtros (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: filtersSheet, matching: find.text('Limpiar filtros')));
      await tester.pumpAndSettle();
      expect(filtersSheet, findsNothing);
      expect(find.text('Filtros'), findsOneWidget);

      final reportScroll = find.byWidgetPredicate((widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down);
      final export = find.text('Exportar Excel').hitTestable();
      await tester.scrollUntilVisible(export, 100, scrollable: reportScroll);
      expect(export, findsOneWidget);
      final shipment = find.text('#SHIP0001').hitTestable();
      await tester.scrollUntilVisible(shipment, 120, scrollable: reportScroll);
      expect(shipment, findsOneWidget);
      await tester.tap(shipment);
      await tester.pumpAndSettle();
      expect(find.text('Detalle de encomienda').hitTestable(), findsOneWidget);
      expect(
          tester.widget<Text>(find.text('Detalle de encomienda')).style?.color,
          Colors.white);
      expect(find.byTooltip('Copiar ID del pedido'), findsOneWidget);
      await tester.tap(find.byTooltip('Volver').hitTestable());
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(reportScroll).position.jumpTo(0);
      await tester.pumpAndSettle();

      final expandSearch = find.text('Buscar y filtrar por estado');
      final shipmentSearch =
          find.widgetWithText(TextField, 'Producto, SKU o tienda…');
      final filterBar = find.byType(EncomiendasFiltersBar);
      final collapsedHeight = tester.getSize(filterBar).height;
      await tester.tap(expandSearch);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(shipmentSearch.hitTestable(), findsOneWidget);
      final statusFilters = find.descendant(
        of: filterBar,
        matching: find.byWidgetPredicate(
            (widget) => widget is AdminMobileChips<EncomiendasStatusPill>),
      );
      final contentHeight = tester.getSize(shipmentSearch).height +
          tester.getSize(statusFilters).height;
      expect(tester.getSize(filterBar).height - collapsedHeight,
          closeTo(contentHeight + 16, 1));
      await tester.enterText(shipmentSearch, 'sin coincidencias');
      await tester.pumpAndSettle();
      expect(find.text('#SHIP0001'), findsNothing);
      await tester.tap(find.byTooltip('Borrar búsqueda'));
      await tester.pumpAndSettle();
      final status = find.descendant(
        of: statusFilters,
        matching: find.text('Entregados'),
      );
      await tester.scrollUntilVisible(
        status.hitTestable(),
        95,
        scrollable: reportScroll,
      );
      await tester.tap(status.hitTestable());
      await tester.pumpAndSettle();
      expect(shippingRequests.last.queryParameters['status'],
          contains('entregado'));
      tester.state<ScrollableState>(reportScroll).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(expandSearch);
      await tester.pumpAndSettle();
      expect(shipmentSearch.hitTestable(), findsNothing);
      await tester.tap(expandSearch);
      await tester.pumpAndSettle();
      expect(shipmentSearch.hitTestable(), findsOneWidget);
      final shipments = find.text('Envíos del período');
      await tester.scrollUntilVisible(
        shipments.hitTestable(),
        120,
        scrollable: reportScroll,
      );
      await tester.pumpAndSettle();
      expect(shipments.hitTestable(), findsOneWidget);

      await tester.tap(find.text('Promos'));
      await tester.pumpAndSettle();
      expect(find.text('Campaña vigente'), findsOneWidget);
      expect(find.text('Campaña futura'), findsOneWidget);
      await tester.tap(find.text('Nueva campaña').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Guardar campaña').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Activas'));
      await tester.pumpAndSettle();
      expect(find.text('Campaña futura'), findsNothing);
      await tester.tap(find.text('Programadas'));
      await tester.pumpAndSettle();
      expect(find.text('Campaña vigente'), findsNothing);
      expect(find.text('Campaña futura'), findsOneWidget);

      await tester.tap(find.byWidgetPredicate((widget) =>
          widget is OutlinedButton &&
          widget.child is Text &&
          (widget.child as Text).data == 'Referidos'));
      await tester.pumpAndSettle();
      expect(find.text('Red de referidos'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'PAUSADO');
      await tester.pumpAndSettle();
      expect(find.text('Referente activo'), findsNothing);
      expect(find.text('Referente inactivo'), findsOneWidget);
      final inactive = find.text('Referente inactivo').hitTestable();
      await tester.scrollUntilVisible(inactive, 100,
          scrollable: find
              .byWidgetPredicate((widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down)
              .first);
      await tester.tap(inactive);
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      final referredButton = find.text('Ver referidos').hitTestable();
      final referralScroll = find.descendant(
        of: sheet,
        matching: find.byWidgetPredicate((widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down),
      );
      await tester.scrollUntilVisible(referredButton, 120,
          scrollable: referralScroll.first);
      await tester.tap(referredButton);
      await tester.pumpAndSettle();
      const noReferrals = 'Aún no hay registros con este código.';
      expect(find.text(noReferrals).hitTestable(), findsOneWidget);
      expect(
          tester.getBottomLeft(sheet).dy -
              tester.getBottomLeft(find.text(noReferrals)).dy,
          lessThan(45));
      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Devoluciones'));
      await tester.pumpAndSettle();
      expect(find.text('Resumen de postventa'), findsOneWidget);
      expect(find.text('45.00 REF'), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('Proveedor de prueba').hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Proveedor de prueba').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Proveedor de prueba').hitTestable());
      await tester.pumpAndSettle();
      final supplierBalance = find.text('Saldo vigente 45.00 REF');
      expect(supplierBalance.hitTestable(), findsOneWidget);
      expect(
          tester.getBottomLeft(sheet).dy -
              tester.getBottomLeft(supplierBalance).dy,
          lessThan(55));
      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();
      final period = find.text('Últimos 30 días');
      await tester.scrollUntilVisible(period, -150,
          scrollable: find.byType(Scrollable).first);
      await Scrollable.ensureVisible(tester.element(period), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(period.hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(find.widgetWithText(MenuItemButton, 'Últimos 90 días'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
          find.textContaining('Repuesto antiguo'), 100,
          scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Repuesto antiguo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
