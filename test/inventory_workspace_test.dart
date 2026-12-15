import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/layout/glass_dropdown_form_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:motolink_pro_app/app/importer_shell_tabs.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/layout/aliado_bottom_nav.dart';
import 'package:motolink_pro_app/core/layout/list_page_bar.dart';
import 'package:motolink_pro_app/core/layout/modal_panel_title.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_body_navigator.dart';
import 'package:motolink_pro_app/core/widgets/b2b_header_title.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/dashboard/importer_home_dashboard.dart';
import 'package:motolink_pro_app/features/dashboard/importer_command_palette.dart';
import 'package:motolink_pro_app/features/dashboard/importer_recent_orders_card.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/reputation/reputation_overview.dart';
import 'package:motolink_pro_app/features/inventory/importer_inventory_dashboard.dart';
import 'package:motolink_pro_app/features/inventory/inventory_product_tile.dart';
import 'package:motolink_pro_app/features/inventory/inventory_service.dart';
import 'package:motolink_pro_app/features/inventory/importer_priority_actions.dart';
import 'package:motolink_pro_app/features/inventory/importer_sales_explore.dart';
import 'package:motolink_pro_app/features/inventory/importer_sales_product_sheet.dart';
import 'package:motolink_pro_app/features/inventory/importer_sales_snapshot.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';

Future<void> applyInventoryStockFilter(
  WidgetTester tester,
  String label,
) async {
  await tester.tap(find.byTooltip('Filtrar productos').hitTestable());
  await tester.pumpAndSettle();
  final option = find.widgetWithText(ChoiceChip, label);
  await tester.ensureVisible(option);
  await tester.tap(option.hitTestable());
  await tester.pumpAndSettle();
  expect(tester.widget<ChoiceChip>(option).selected, isTrue);

  final apply = find.widgetWithText(FilledButton, 'Aplicar filtros');
  await tester.ensureVisible(apply);
  await tester.pumpAndSettle();
  await tester.tap(apply.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var rows = <Map<String, dynamic>>[];
  var recentOrders = <Map<String, dynamic>>[];
  var salesRows = <Map<String, dynamic>>[];
  var rankingRows = <Map<String, dynamic>>[];
  Map<String, dynamic>? salesSnapshot;
  int? storeCount = 4;
  final requests = <http.Request>[];
  Map<String, dynamic> product(int i) => {
        'id': 'product-$i',
        'owner_id': 'supplier',
        'name': 'Repuesto $i',
        'sku': 'SKU-$i',
        'price_usd': 52,
        'sale_price_usd': 48,
        'stock': i == 0 ? 0 : 25,
        'min_order_qty': 5,
        'stock_covers_min_order': i != 0,
        'is_active': true,
        'image_urls': <String>[],
        'category': i == 1000 ? 'Coronas especiales' : 'Motor',
      };

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'https://fixture.supabase.co',
        anonKey: 'fixture',
        debug: false,
        authOptions: const FlutterAuthClientOptions(
            detectSessionInUri: false, autoRefreshToken: false),
        httpClient: MockClient((request) async {
          dynamic body;
          if (request.url.path.endsWith('/token')) {
            body = {
              'access_token': 'fixture-token',
              'refresh_token': 'fixture-refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': {
                'id': 'supplier',
                'aud': 'authenticated',
                'app_metadata': {},
                'user_metadata': {},
                'created_at': '2026-11-03T00:00:00Z'
              }
            };
          } else {
            requests.add(request);
            if (request.url.path.endsWith('/importer_daily_store_notice')) {
              body = {'show': false, 'store_count': storeCount};
            } else if (request.url.path
                .endsWith('/importador_sales_product_page')) {
              final params = jsonDecode(request.body) as Map<String, dynamic>;
              final search = (params['p_search'] as String? ?? '').toLowerCase();
              final matches = rankingRows.where((row) =>
                  (row['name'] as String).toLowerCase().contains(search));
              body = {
                'total': matches.length,
                'items': matches
                    .skip(params['p_offset'] as int)
                    .take(params['p_limit'] as int)
                    .toList(),
              };
            } else if (request.url.path
                .endsWith('/importador_sales_snapshot')) {
              body = salesSnapshot ?? <String, dynamic>{};
            } else if (request.url.path.endsWith('/transaction_requests') &&
                request.url.queryParameters['select']?.startsWith(
                      'id,checkout_group_id,status,created_at',
                    ) ==
                    true) {
              final after = request.url.queryParameters['id']?.substring(3);
              body = salesRows
                  .where((row) =>
                      after == null ||
                      (row['id'] as String).compareTo(after) > 0)
                  .toList();
            } else if (request.url.path.endsWith('/transaction_requests') &&
                recentOrders.isNotEmpty) {
              body = recentOrders;
            } else if (request.url.path.endsWith('/rpc/get_my_profile')) {
              body = {
                'id': 'supplier',
                'business_name': 'Proveedor de prueba',
                'role': 'importador'
              };
            } else {
              final query = request.url.queryParameters;
              var matching = rows.where((row) {
                final stock = row['stock'] as int;
                return switch (query['stock']) {
                  'lte.0' => stock <= 0,
                  'gt.0' => stock > 0,
                  _ => true,
                };
              }).toList();
              if (query['category']?.startsWith('eq.') == true) {
                matching = matching
                    .where((row) =>
                        row['category'] == query['category']!.substring(3))
                    .toList();
              }
              final offset = int.tryParse(query['offset'] ?? '') ?? 0;
              final limit =
                  math.min(int.tryParse(query['limit'] ?? '') ?? 75, 75);
              body = matching.skip(offset).take(limit).toList();
              return http.Response(jsonEncode(body), 200,
                  request: request,
                  headers: {
                    'content-type': 'application/json',
                    'content-range': '*/${matching.length}',
                  });
            }
          }
          return http.Response(jsonEncode(body), 200,
              request: request, headers: {'content-type': 'application/json'});
        }));
    await Supabase.instance.client.auth.signInWithPassword(
        email: 'supplier@example.test', password: 'fixture');
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(() {
    rows = List.generate(3, product);
    recentOrders = [];
    salesRows = [];
    rankingRows = [];
    salesSnapshot = null;
    storeCount = 4;
    requests.clear();
  });

  for (final layout in [(320.0, 1.0), (390.0, 1.0), (320.0, 1.6)]) {
    testWidgets('recent orders fill the card at $layout', (tester) async {
      tester.view.physicalSize = Size(layout.$1, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      recentOrders = [
        for (final (index, name)
            in ['Tienda A', 'Distribuidora con un nombre muy largo'].indexed)
          {
            'id': 'order-$index',
            'importador_id': 'supplier',
            'status': 'en_preparacion',
            'precio_total': 477.24,
            'aliado': {'business_name': name},
          },
      ];
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(layout.$2)),
          child: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: ImporterRecentOrdersCard(),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final first = tester.getRect(find.text('Tienda A'));
      final second =
          tester.getRect(find.text('Distribuidora con un nombre muy largo'));
      expect(first.left, 38);
      expect(second.left, first.left);
      final row = find
          .ancestor(of: find.text('Tienda A'), matching: find.byType(InkWell))
          .first;
      expect(tester.getSize(row).width, layout.$1 - 60);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('metrics and real categories include rows beyond the server page limit',
      () async {
    rows = List.generate(1001, product);
    final metrics = await InventoryService.fetchMyInventoryMetrics();
    expect(metrics.totalProducts, 1001);
    expect(metrics.categories, ['Coronas especiales', 'Motor']);
    expect(metrics.outOfStock, 1);
    expect(metrics.withoutPhotos, 1001);
    expect(requests.length, greaterThan(2));
    expect(
        requests
            .every((r) => r.url.queryParameters['owner_id'] == 'eq.supplier'),
        isTrue);
    expect(requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets(
      'inventory opens on products and filters do not reload business data',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ImporterInventoryDashboard())));
    await tester.pumpAndSettle();
    expect(find.text('Inicio rápido'), findsNothing);
    expect(find.text('Desempeño de ventas'), findsNothing);
    expect(find.byType(InventoryProductTile), findsWidgets);
    expect(tester.getTopLeft(find.byType(InventoryProductTile).first).dy,
        lessThan(300));
    expect(
      requests.where((r) => r.url.path.endsWith('/rpc/get_my_profile')),
      hasLength(1),
    );
    final initialRequestCount = requests.length;
    final metricQueries = requests
        .where((r) => (r.url.queryParameters['select'] ?? '')
            .contains('stock_covers_min_order,category'))
        .length;
    await applyInventoryStockFilter(tester, 'Sin stock');
    expect(requests.last.url.queryParameters['stock'], 'lte.0');
    expect(find.widgetWithText(InputChip, 'Sin stock'), findsOneWidget);
    expect(find.text('Repuesto 0'), findsOneWidget);
    expect(find.text('Repuesto 1'), findsNothing);

    await applyInventoryStockFilter(tester, 'Con stock');
    expect(find.widgetWithText(InputChip, 'Con stock'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'Sin stock'), findsNothing);
    expect(requests.last.url.queryParameters['stock'], 'gt.0');
    expect(find.text('Repuesto 0'), findsNothing);
    expect(find.text('Repuesto 1'), findsOneWidget);
    expect(
        requests
            .where((r) => (r.url.queryParameters['select'] ?? '')
                .contains('stock_covers_min_order,category'))
            .length,
        metricQueries);
    expect(
        requests.any((r) =>
            r.url.path.contains('transaction_requests') ||
            r.url.path.contains('commission')),
        isFalse);
    expect(
      requests.skip(initialRequestCount).map((r) => r.url.path),
      everyElement(endsWith('/products')),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [390.0, 1100.0]) {
    testWidgets(
        'inventory keeps search and filters visible on scroll at $width',
        (tester) async {
      rows = List.generate(15, product);
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: ImporterInventoryDashboard())));
      await tester.pumpAndSettle();

      await applyInventoryStockFilter(tester, 'Con stock');
      final search = find.byType(TextField);
      final filter = find.byTooltip('Filtrar productos');
      final initialSearchTop = tester.getTopLeft(search).dy;
      final list = find.byType(CustomScrollView);
      await tester.drag(list, const Offset(0, -420));
      await tester.pumpAndSettle();

      final compactSearchTop = tester.getTopLeft(search).dy;
      expect(compactSearchTop, lessThan(initialSearchTop - 20));
      expect(compactSearchTop, greaterThanOrEqualTo(0));
      expect(filter.hitTestable(), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'Con stock').hitTestable(),
          findsOneWidget);

      tester.widget<CustomScrollView>(list).controller!.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(search).dy, closeTo(initialSearchTop, 1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('real categories can be applied without changing product data',
      (tester) async {
    rows.add(product(1000));
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ImporterInventoryDashboard())));
    await tester.pumpAndSettle();
    expect(
      requests.where((r) => r.url.path.endsWith('/rpc/get_my_profile')),
      hasLength(1),
    );
    await tester.tap(find.byTooltip('Filtrar productos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GlassDropdownFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(
      CheckedPopupMenuItem<DropdownMenuItem<String>>,
      'Coronas especiales',
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar filtros'));
    await tester.pumpAndSettle();
    expect(
        requests.any((r) =>
            r.url.queryParameters['category'] == 'eq.Coronas especiales'),
        isTrue);
    expect(
      requests.where((r) => r.method != 'GET').map((r) => r.url.path),
      [endsWith('/rpc/get_my_profile')],
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final size in [const Size(390, 844), const Size(320, 640)]) {
    testWidgets('mobile induction opens tools and resumes at $size',
        (tester) async {
      rows = List.generate(16, product);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(
        home: ImporterWebTourLayer(
          viewToken: ImporterShellTabs.inventario,
          child: ShellBodyNavigator(
            child: ImporterInventoryDashboard(
              mobileProfile: ProfileModel(id: 'supplier', role: 'importador'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final tools = find.text('Herramientas');
      Future<void> tapGuideButton(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button.hitTestable());
        await tester.pumpAndSettle();
      }

      if (size.width == 320) {
        final inventoryScroll =
            tester.widget<CustomScrollView>(find.byType(CustomScrollView));
        inventoryScroll.controller!.jumpTo(370);
        await tester.pumpAndSettle();
        expect(tools.hitTestable(), findsNothing);
      }
      final requestCount = requests.length;
      unawaited(ImporterWebInduction.show(
        context: tester.element(find.byType(ImporterWebTourLayer)),
        profileId: 'supplier',
      ));
      await tester.pumpAndSettle();
      await tapGuideButton('Siguiente');
      expect(find.text('Paso 2 de 10'), findsOneWidget);
      expect(tools.hitTestable(), findsOneWidget);
      await tester.tap(tools);
      await tester.pumpAndSettle();
      expect(find.text('Herramientas de inventario'), findsOneWidget);
      expect(find.text('Paso 2 de 10'), findsNothing);
      await tester.tap(find.byTooltip('Cerrar herramientas'));
      await tester.pumpAndSettle();
      expect(find.text('Paso 2 de 10'), findsOneWidget);
      await tester.tap(tools.hitTestable());
      await tester.pumpAndSettle();
      final bulk = find.text('Publicar o pausar varios');
      await tester.scrollUntilVisible(
        bulk,
        120,
        scrollable: find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(bulk);
      await tester.pumpAndSettle();
      expect(find.text('Paso 2 de 10'), findsNothing);
      final checkbox = find.byType(Checkbox).hitTestable().first;
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
      expect(find.text('1 seleccionados'), findsOneWidget);
      expect(find.text('Pausar').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Paso 2 de 10'), findsOneWidget);
      expect(tools.hitTestable(), findsOneWidget);
      await tapGuideButton('Siguiente');
      expect(find.text('Paso 3 de 10'), findsOneWidget);
      expect(find.text('Repuesto 2').hitTestable(), findsNothing);
      await tester.tap(tools.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Importar catálogo').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar herramientas'));
      await tester.pumpAndSettle();
      expect(find.text('Paso 3 de 10'), findsOneWidget);
      expect(
          requests.skip(requestCount).where((r) => r.method != 'GET'), isEmpty);
      await tapGuideButton('Saltar');
      expect(tester.takeException(), isNull);
    });
  }

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.6)]) {
    testWidgets('mobile inventory keeps its filters and opens tools at $width',
        (tester) async {
      rows = List.generate(16, product);
      tester.view.physicalSize = Size(width, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar: AliadoBottomNav.importer(
            currentIndex: ImporterShellTabs.inventario,
            onTap: (_) {},
          ),
          body: const ShellBodyNavigator(
            child: Scaffold(
              body: ImporterInventoryDashboard(
                mobileProfile: ProfileModel(
                  id: 'supplier',
                  role: 'importador',
                  businessName: 'Proveedor de prueba',
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Filtrar productos').hitTestable(), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'SKU-1');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(requests.any((r) => r.url.toString().contains('SKU-1')), isTrue);

      final scroll = find.byType(CustomScrollView);
      final nav = find.byType(AliadoBottomNav);
      final ordersTab =
          find.descendant(of: nav, matching: find.text('Pedidos'));
      final navTop = tester.getTopLeft(nav).dy;
      expect(ordersTab.hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Filtrar productos'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cerrar filtros').hitTestable(), findsOneWidget);
      expect(ordersTab.hitTestable(), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Cerrar filtros'));
      await tester.pumpAndSettle();
      expect(ordersTab.hitTestable(), findsOneWidget);
      await applyInventoryStockFilter(tester, 'Con stock');
      expect(tester.getBottomRight(scroll).dy, greaterThan(navTop));
      await tester.drag(scroll, const Offset(0, -440));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.widgetWithText(InputChip, 'Con stock').hitTestable(),
          findsOneWidget);
      await tester.tap(find.byTooltip('Abrir búsqueda'));
      await tester.pumpAndSettle();
      expect(find.text('SKU-1').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Borrar búsqueda'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Restablecer'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Con stock'), findsNothing);

      final controller = tester.widget<CustomScrollView>(scroll).controller!;
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(
          tester.getBottomRight(find.byType(ListPageBar)).dy, lessThan(navTop));
      controller.jumpTo(0);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Herramientas'));
      await tester.pumpAndSettle();
      expect(find.text('Herramientas de inventario'), findsOneWidget);
      expect(find.text('Importar catálogo'), findsOneWidget);
      expect(find.text('Etiquetas QR'), findsOneWidget);
      expect(ordersTab.hitTestable(), findsNothing);
      final toolsScroll = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      );
      final webInventory = find.text('Abrir Inventario en la web');
      await tester.scrollUntilVisible(webInventory, 120,
          scrollable: toolsScroll);
      await Scrollable.ensureVisible(tester.element(webInventory),
          alignment: 0.5);
      await tester.pumpAndSettle();
      expect(webInventory.hitTestable(), findsOneWidget);
      final bulk = find.text('Publicar o pausar varios');
      await Scrollable.ensureVisible(tester.element(bulk), alignment: 0.5);
      await tester.pumpAndSettle();
      expect(bulk.hitTestable(), findsOneWidget);
      await tester.tap(bulk);
      await tester.pumpAndSettle();
      expect(find.text('Selecciona los productos'), findsOneWidget);
      expect(ordersTab.hitTestable(), findsOneWidget);
      expect(tester.getBottomRight(find.text('Pausar')).dy, lessThan(navTop));
      expect(find.text('Cancelar').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      final options = find.byTooltip('Opciones de Repuesto 0');
      for (var step = 0;
          step < 6 && options.hitTestable().evaluate().isEmpty;
          step++) {
        controller.jumpTo((controller.offset + 160)
            .clamp(0.0, controller.position.maxScrollExtent));
        await tester.pumpAndSettle();
      }
      expect(options.hitTestable(), findsOneWidget);
      await tester.tap(options);
      await tester.pumpAndSettle();
      expect(find.text('Pausar producto'), findsOneWidget);
      expect(find.text('Compartir producto'), findsOneWidget);
      await tester.tap(find.text('Editar producto'));
      await tester.pumpAndSettle();
      expect(find.text('Fotos del producto'), findsOneWidget);
      expect(find.text('Producto 1 de 16'), findsOneWidget);
      Finder editNavigation(String label) => scale > 1
          ? find.byTooltip(label).hitTestable()
          : find.widgetWithText(TextButton, label).hitTestable();
      await tester.tap(editNavigation('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Producto 2 de 16'), findsOneWidget);
      await tester.tap(editNavigation('Anterior'));
      await tester.pumpAndSettle();
      expect(find.text('Producto 1 de 16'), findsOneWidget);
      expect(find.text('Guardar cambios').hitTestable(), findsOneWidget);
      expect(tester.getBottomRight(find.byType(ListView).last).dy,
          greaterThan(navTop));
      final saveBottom = tester.getBottomLeft(find.text('Guardar cambios')).dy;
      expect(saveBottom, lessThan(navTop));
      await tester.drag(find.byType(ListView).last, const Offset(0, -480));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('Guardar cambios')).dy, saveBottom);
      expect(find.byTooltip('Imprimir etiqueta QR'), findsOneWidget);
      ShellBodyNavigator.navKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(tester.getBottomRight(scroll).dy, greaterThan(navTop));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Inicio owns business overview and links back to inventory',
      (tester) async {
    int? selected;
    MainShellTabController.register((index) => selected = index);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: ImporterHomeDashboard(
                profile: ProfileModel(id: 'supplier', role: 'importador')))));
    await tester.pumpAndSettle();
    expect(find.text('Pedidos por confirmar'), findsOneWidget);
    expect(find.text('Comisiones por pagar'), findsOneWidget);
    expect(find.text('Salud de inventario'), findsOneWidget);
    expect(find.byType(InventoryProductTile), findsNothing);
    await tester.tap(find.text('Ver productos'));
    await tester.pump();
    expect(selected, ImporterShellTabs.inventario);
    expect(MainShellTabController.importerInventoryRequest.value, 'todos');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    MainShellTabController.unregister();
  });

  for (final mobileLayout in [true, false]) {
    testWidgets(
        'narrow Inicio keeps the expected layout (mobile layout: $mobileLayout)',
        (tester) async {
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var searches = 0;
      var refreshes = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ImporterHomeDashboard(
            profile: const ProfileModel(id: 'supplier', role: 'importador'),
            embedInDesktopShell: !mobileLayout,
            mobileLayout: mobileLayout,
            onSearch: mobileLayout ? () => searches++ : null,
            onRefreshSummary: mobileLayout ? () => refreshes++ : null,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final title = find.text(mobileLayout ? 'Tu negocio, al día' : 'Resumen');
      expect(tester.getTopLeft(title).dx, mobileLayout ? 14 : 0);
      final actions = find.byType(ImporterPriorityCard);
      final first = tester.getTopLeft(actions.at(0));
      final second = tester.getTopLeft(actions.at(1));
      final search = find.text('Pedidos, SKU o tienda…');
      if (mobileLayout) {
        expect(first.dy, second.dy);
        expect(find.text('tiendas activas'), findsOneWidget);
        await tester.tap(
            find.ancestor(of: search, matching: find.byType(TextField)));
        await tester.tap(find.byTooltip('Actualizar resumen'));
        expect(searches, 1);
        expect(refreshes, 1);
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -160),
        );
        await tester.pumpAndSettle();
        expect(search, findsNothing);
        await tester.tap(find.byTooltip('Abrir búsqueda'));
        expect(searches, 2);
      } else {
        expect(first.dy, lessThan(second.dy));
        expect(find.text('tiendas activas'), findsNothing);
        expect(search, findsNothing);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('mobile sales count checkout groups and exclude canceled rows',
      (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final yesterday = DateTime.now().toUtc().subtract(const Duration(days: 1));
    salesRows = [
      for (final (index, amount) in [40, 60, 200].indexed)
        {
          'id': 'line-$index',
          'checkout_group_id': index == 2 ? 'canceled' : 'checkout',
          'status': index == 2 ? 'rechazado' : 'entregado',
          'created_at': yesterday.toIso8601String(),
          'precio_total_usd': amount,
        },
    ];
    salesSnapshot = {
      'days': 30,
      'orders_count': 2,
      'revenue_ref': 100,
      'top_products': [
        {'name': 'Aceite de prueba', 'units': 5},
      ],
    };
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(1.6),
        ),
        child: child!,
      ),
      home: Scaffold(
        extendBody: true,
        bottomNavigationBar: AliadoBottomNav.importer(
          currentIndex: ImporterShellTabs.inicio,
          onTap: (_) {},
        ),
        body: const ImporterHomeDashboard(
          profile: ProfileModel(id: 'supplier', role: 'importador'),
          mobileLayout: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final salesHeading = find.text('Desempeño de ventas');
    await tester.scrollUntilVisible(
      salesHeading,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(tester.element(salesHeading),
        alignment: .25);
    await tester.pumpAndSettle();
    expect(find.text('100.00 REF'), findsOneWidget);
    expect(find.text('1 pedido'), findsOneWidget);
    expect(find.text('Aceite de prueba'), findsOneWidget);
    await tester.tap(find.byTooltip('Período de ventas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Últimos 7 días'));
    await tester.pumpAndSettle();
    expect(find.text('7 días'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('mobile rankings fit short and filtered lists and page long lists',
      (tester) async {
    const screen = Size(390, 844);
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic> ranked(int index) => {
          'product_id': 'rank-$index',
          'name': 'Producto $index',
          'units': 5,
        };
    rankingRows = List.generate(4, ranked);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showImporterSalesProductSheet(
              context: context,
              kind: 'top',
              days: 30,
            ),
            child: const Text('Abrir ranking'),
          ),
        ),
      ),
    ));
    final panel = find.byType(BottomSheet);
    final list = find.byType(ListView);
    final search = find.byType(TextField);
    Future<void> open() async {
      await tester.tap(find.text('Abrir ranking'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('Producto 3').hitTestable(), findsOneWidget);
    final shortHeight = tester.getSize(panel).height;
    expect(shortHeight, lessThan(screen.height * .55));
    expect(tester.getRect(panel).bottom, screen.height);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();

    rankingRows = List.generate(35, ranked);
    await open();
    expect(tester.getSize(panel).height, greaterThan(shortHeight));
    expect(tester.getSize(panel).height, lessThan(screen.height));
    await tester.drag(list, const Offset(0, -680));
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(
      requests.any((request) =>
          request.url.path.endsWith('/importador_sales_product_page') &&
          (jsonDecode(request.body) as Map)['p_offset'] == 25),
      isTrue,
    );

    await tester.enterText(search, 'Sin coincidencias');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Ningún SKU coincide con la búsqueda.'), findsOneWidget);
    expect(tester.getSize(panel).height, lessThan(shortHeight));
    expect(tester.takeException(), isNull);
  });

  testWidgets('sales overlays use a compact title and dismiss independently',
      (tester) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const product = ImporterSalesProductStat(
      productId: 'part',
      name: 'Cadena DID 428',
      units: 20,
      revenue: 100,
    );
    const snapshot = ImporterSalesSnapshot(
      ordersActive: 2,
      ordersCount: 3,
      ordersEntregados: 1,
      unitsSold: 20,
      revenueRef: 100,
      topProducts: [product],
    );

    final overlays = <(String, void Function(BuildContext))>[
      for (final (title, metric) in [
        ('Pedidos en curso', ImporterSalesMetricKind.active),
        ('Pedidos entregados', ImporterSalesMetricKind.delivered),
        ('Unidades vendidas', ImporterSalesMetricKind.units),
        ('Facturado', ImporterSalesMetricKind.revenue),
      ])
        (
          title,
          (context) => showImporterSalesMetricSheet(
                context: context,
                snapshot: snapshot,
                kind: metric,
              ),
        ),
      (
        product.name,
        (context) => showImporterSalesSkuSheet(
              context: context,
              snapshot: snapshot,
              product: product,
              lowRotation: false,
            ),
      ),
      for (final (title, kind) in [
        ('Poca rotación', 'low'),
        ('Más vendidos', 'top')
      ])
        (
          title,
          (context) => showImporterSalesProductSheet(
                context: context,
                kind: kind,
                days: 30,
              ),
        ),
    ];

    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(1.6),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              for (final (index, overlay) in overlays.indexed)
                TextButton(
                  onPressed: () => overlay.$2(context),
                  child: Text('Abrir ${index + 1}'),
                ),
            ],
          ),
        ),
      ),
    ));

    final sheet = find.byType(BottomSheet);
    final heading = find.byType(ModalPanelTitle);
    for (final (index, overlay) in overlays.indexed) {
      await tester.tap(find.text('Abrir ${index + 1}'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: sheet, matching: heading), findsOneWidget);
      expect(find.descendant(of: heading, matching: find.text(overlay.$1)),
          findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.byType(B2bHeaderTitle)),
          findsNothing);
      await tester.tap(find.byTooltip('Cerrar').hitTestable());
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull, reason: overlay.$1);
    }
  });

  testWidgets('mobile search sheet fits shortcuts and scrolls above keyboard',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    rows = List.generate(12, product);
    final keyboardInset = ValueNotifier(0.0);
    addTearDown(keyboardInset.dispose);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => ValueListenableBuilder(
        valueListenable: keyboardInset,
        builder: (context, bottom, _) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(viewInsets: EdgeInsets.only(bottom: bottom)),
          child: child!,
        ),
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showImporterCommandPalette(context),
            child: const Text('Abrir buscador'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Abrir buscador'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(find.text('Comisiones por pagar').hitTestable(), findsOneWidget);
    expect(tester.getSize(sheet).height, lessThan(310));

    keyboardInset.value = 450;
    await tester.enterText(find.byType(TextField), 'Repuesto');
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    final resultScroll = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );
    expect(tester.state<ScrollableState>(resultScroll).position.maxScrollExtent,
        greaterThan(0));
    await tester.scrollUntilVisible(find.text('Repuesto 4'), 100,
        scrollable: resultScroll);
    expect(find.text('Repuesto 4').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('floating wholesale nav keeps destinations and orders badge',
      (tester) async {
    int? selected;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: AliadoBottomNav.importer(
          currentIndex: ImporterShellTabs.inicio,
          onTap: (index) => selected = index,
          ordersBadge: const Text('4 pendientes'),
        ),
      ),
    ));
    const destinations = {
      'Inicio': ImporterShellTabs.inicio,
      'Inventario': ImporterShellTabs.inventario,
      'Pedidos': ImporterShellTabs.pedidos,
      'Reputación': ImporterShellTabs.reputacion,
      'Perfil': ImporterShellTabs.perfil,
    };
    expect(find.text('4 pendientes'), findsOneWidget);
    for (final destination in destinations.entries) {
      await tester.tap(find.text(destination.key));
      expect(selected, destination.value);
    }
    expect(tester.takeException(), isNull);
  });

  for (final layout in [(320.0, 1.0), (390.0, 1.0), (1100.0, 1.0)]) {
    testWidgets('Inicio summary fits ${layout.$1} with text scale ${layout.$2}',
        (tester) async {
      tester.view.physicalSize = Size(layout.$1, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int? selected;
      MainShellTabController.register((index) => selected = index);
      MainShellTabController.registerB2BNavigation(
          home: ImporterShellTabs.inicio,
          pedidos: ImporterShellTabs.pedidos,
          reputation: ImporterShellTabs.reputacion,
          profile: ImporterShellTabs.perfil);
      addTearDown(MainShellTabController.unregister);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: MediaQuery(
                  data: MediaQueryData(
                      size: Size(layout.$1, 900),
                      textScaler: TextScaler.linear(layout.$2)),
                  child: const ImporterHomeDashboard(
                      profile:
                          ProfileModel(id: 'supplier', role: 'importador'))))));
      await tester.pumpAndSettle();
      final cards = find.byType(ImporterPriorityCard);
      final inventory =
          find.byKey(const ValueKey('importer-inventory-summary'));
      expect(cards, findsNWidgets(2));
      expect(inventory, findsOneWidget);
      expect(find.text('Tiendas activas'), findsNothing);
      expect(find.text('Salud de inventario'), findsOneWidget);
      if (layout.$1 >= 768) {
        expect(
            tester.getTopLeft(cards.first).dy, tester.getTopLeft(inventory).dy);
      } else {
        expect(tester.getTopLeft(inventory).dy,
            greaterThan(tester.getTopLeft(cards.first).dy));
      }
      expect(tester.getRect(inventory).right, lessThanOrEqualTo(layout.$1));
      if (layout.$1 >= 1100) {
        expect(tester.getSize(cards.first).height, lessThan(180));
      }
      await tester.tap(find.text('Pedidos por confirmar'));
      await tester.pump();
      expect(selected, ImporterShellTabs.pedidos);
      expect(MainShellTabController.consumeImporterPedidosExploreFilter(),
          'nuevos');
      await tester.tap(find.text('Comisiones por pagar'));
      await tester.pump();
      expect(selected, ImporterShellTabs.perfil);
      expect(MainShellTabController.consumeImporterCommissionPreferPendiente(),
          isTrue);
      await tester.tap(find.byTooltip('Actualizar resumen'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('summary labels remain readable with enlarged text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(1.6)),
                child: Padding(
                    padding: EdgeInsets.all(16),
                    child: ImporterPriorityActions(actions: [
                      ImporterPriorityAction(
                          label: 'Pedidos por confirmar',
                          value: '1000',
                          icon: Icons.inbox_outlined),
                      ImporterPriorityAction(
                          label: 'Comisiones por pagar',
                          value: '20',
                          icon: Icons.receipt_long_outlined),
                      ImporterPriorityAction(
                          label: 'Tiendas activas',
                          value: '99999',
                          icon: Icons.storefront_outlined),
                    ]))))));
    expect(find.text('Pedidos por confirmar'), findsOneWidget);
    expect(find.text('Comisiones por pagar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final importer in [true, false]) {
    testWidgets('reputation panels align on desktop, importer=$importer',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      rows = [];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ReputationOverview(
            profile: ProfileModel(
                id: 'test', role: importer ? 'importador' : 'aliado'),
            isImporter: importer,
            standaloneRetailer: !importer,
            showHeading: false,
            onProfileRefresh: () async {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      Rect card(String title) => tester.getRect(find
          .ancestor(of: find.text(title), matching: find.byType(Container))
          .first);
      final criteria = card('Por criterio');
      final weekly = card('Último cierre disponible');
      expect(criteria.right, lessThan(weekly.left));
      expect(criteria.top, weekly.top);
      expect(criteria.bottom, weekly.bottom);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('sales rankings align panels and actions with unequal lists',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const snapshot = ImporterSalesSnapshot(
      ordersCount: 3,
      ordersEntregados: 1,
      revenueRef: 123456789.50,
      topProducts: [
        ImporterSalesProductStat(productId: 'a', name: 'Aceite', units: 6),
        ImporterSalesProductStat(productId: 'b', name: 'Bujía', units: 2),
      ],
      lowRotation: [
        ImporterSalesProductStat(productId: 'c', name: 'Cadena', units: 0),
      ],
    );
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ImporterSalesSnapshotCard(snapshot: snapshot),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final buttons = find.text('Abrir listado');
    expect(buttons, findsNWidgets(2));
    expect(tester.getTopLeft(buttons.first).dy,
        tester.getTopLeft(buttons.last).dy);
    await tester.tap(find.text('Entregados'));
    await tester.pumpAndSettle();
    final facts = find.descendant(
        of: find.byType(Dialog), matching: find.byType(DecoratedBox));
    Rect fact(String title) => tester.getRect(find
        .ancestor(
            of: find.descendant(
                of: find.byType(Dialog), matching: find.text(title)),
            matching: facts)
        .first);
    expect(fact('Entregados').bottom, fact('Ticket medio').bottom);
    expect(tester.takeException(), isNull);
  });

  for (final width in [768.0, 1100.0, 1440.0]) {
    testWidgets('desktop summary combines inventory in one row at $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int? selected;
      MainShellTabController.register((index) => selected = index);
      addTearDown(MainShellTabController.unregister);
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(
              body: ImporterHomeDashboard(
                  embedInDesktopShell: true,
                  profile: ProfileModel(id: 'supplier', role: 'importador')))));
      await tester.pumpAndSettle();
      final cards = find.byType(ImporterPriorityCard);
      final inventory =
          find.byKey(const ValueKey('importer-inventory-summary'));
      expect(cards, findsNWidgets(2));
      expect(inventory, findsOneWidget);
      expect(find.text('Tiendas activas'), findsNothing);
      expect(
          requests.any((request) =>
              request.url.path.endsWith('/importer_daily_store_notice')),
          isFalse);
      expect(
          tester.getTopLeft(cards.first).dy, tester.getTopLeft(inventory).dy);
      expect(tester.getRect(cards.first).bottom, tester.getRect(inventory).bottom);
      expect(tester.getRect(cards.last).bottom, tester.getRect(inventory).bottom);
      expect(tester.getTopLeft(find.text('Gestionar pedidos →')).dy,
          tester.getTopLeft(find.text('Ver comisiones →')).dy);
      if (width >= 1100) {
        expect(tester.getSize(cards.first).height, lessThan(180));
      }
      expect(tester.getRect(inventory).right, lessThanOrEqualTo(width));
      await tester.tap(find.text('1 sin stock'));
      await tester.pump();
      expect(selected, ImporterShellTabs.inventario);
      expect(
          MainShellTabController.importerInventoryRequest.value, 'sin_stock');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final width in [320.0, 390.0, 1100.0]) {
    for (final dark in [false, true]) {
      testWidgets('product actions stay accessible at $width dark=$dark',
          (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        AppColors.brightness = dark ? Brightness.dark : Brightness.light;
        var shared = false;
        var deleted = false;
        final part = PartModel.fromJson({
          ...product(1),
          'name': 'Disco de freno delantero para motocicleta 245 mm'
        });
        await tester.pumpWidget(MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            home: Scaffold(
                body: MediaQuery(
                    data: MediaQueryData(
                        size: Size(width, 900),
                        textScaler: const TextScaler.linear(1.3)),
                    child: InventoryProductTile(
                        part: part,
                        onEdit: () {},
                        onShare: () => shared = true,
                        onDelete: () => deleted = true,
                        onVisibilityChanged: (_) {})))));
        expect(find.byIcon(Icons.delete_outline), findsNothing);
        expect(find.text('52.00 REF'), findsOneWidget);
        expect(find.text('48.00 USD en divisas'), findsOneWidget);
        final options = find.byTooltip('Opciones de ${part.nombre}');
        await tester.tap(options);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Compartir producto'));
        await tester.pumpAndSettle();
        expect(shared, isTrue);
        expect(deleted, isFalse);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
      'importer shortcuts retain correct destinations after adding Inicio',
      (tester) async {
    int? selected;
    MainShellTabController.register((index) => selected = index);
    MainShellTabController.registerB2BNavigation(
        home: ImporterShellTabs.inicio,
        pedidos: ImporterShellTabs.pedidos,
        reputation: ImporterShellTabs.reputacion,
        profile: ImporterShellTabs.perfil);
    MainShellTabController.navigateToImporterInventory(filter: 'sin_stock');
    expect(selected, ImporterShellTabs.inventario);
    expect(MainShellTabController.importerInventoryRequest.value, 'sin_stock');
    MainShellTabController.navigateToImporterPedidosExplore('nuevos');
    expect(selected, ImporterShellTabs.pedidos);
    expect(
        MainShellTabController.consumeImporterPedidosExploreFilter(), 'nuevos');
    MainShellTabController.navigateToImporterPendingCommissions();
    expect(selected, ImporterShellTabs.perfil);
    expect(MainShellTabController.consumeImporterCommissionPreferPendiente(),
        isTrue);
    MainShellTabController.navigateToImporterInventoryForNotification();
    expect(selected, ImporterShellTabs.inventario);
    MainShellTabController.navigateToImporterHomeForNotification();
    expect(selected, ImporterShellTabs.inicio);
    await tester.pump();
    MainShellTabController.unregister();
  });
}
