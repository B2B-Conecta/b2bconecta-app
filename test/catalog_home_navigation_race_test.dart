import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/features/catalog/aliado_catalog_branded_header.dart';
import 'package:motolink_pro_app/features/catalog/aliado_catalog_filters_sheet.dart';
import 'package:motolink_pro_app/features/catalog/aliado_catalog_web_panel.dart';
import 'package:motolink_pro_app/features/catalog/catalog_filters.dart';
import 'package:motolink_pro_app/features/catalog/home_screen.dart';
import 'package:motolink_pro_app/features/catalog/product_detail_screen.dart';
import 'package:motolink_pro_app/features/onboarding/retailer_induction.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

void main() {
  final initialRows = Completer<http.Response>();
  var initialStarted = false;
  var searched = false;
  Completer<void>? categoriesGate;
  var categoryRequests = 0;
  var stockRequests = 0;
  List<Map<String, dynamic>>? guideProducts;
  List<Map<String, dynamic>> activePromos = [];
  http.Response response(dynamic data, http.Request request) => http.Response(
      jsonEncode(data), 200,
      request: request,
      headers: {'content-type': 'application/json', 'content-range': '0-0/1'});
  Map<String, dynamic> product(String id, String name) => {
        'id': id,
        'name': name,
        'price_usd': 12,
        'stock': 30,
        'is_active': true,
        'min_order_qty': 5,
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
          final path = request.url.path;
          if (path.endsWith('/get_active_promo_campaigns_for_aliado')) {
            return response(activePromos, request);
          }
          if (path.endsWith('/search_catalog_product_ids')) {
            return response([
              {'product_id': 'oil', 'score': 1.0}
            ], request);
          }
          if (path.endsWith('/get_active_promo_product_discounts')) {
            return response({}, request);
          }
          final select = request.url.queryParameters['select'] ?? '';
          if (categoriesGate != null) {
            if (path.endsWith('/aliado_catalog_categories')) {
              categoryRequests++;
              await categoriesGate!.future;
              return response([
                {'category': 'Frenos'}
              ], request);
            }
            if (path.endsWith('/products') &&
                select.startsWith('id,name,description,sku,category')) {
              stockRequests++;
              return response([
                {'id': 'brake', 'name': 'Disco de freno', 'category': 'Frenos'},
              ], request);
            }
          }
          if (path.endsWith('/products') && select.startsWith('*')) {
            if (guideProducts case final products?) {
              if (request.url.queryParameters.containsKey('owner_id')) {
                return response([], request);
              }
              return response(products, request);
            }
            if (request.url.queryParameters.containsKey('id')) {
              searched = true;
              return response([product('oil', 'Aceite de moto')], request);
            }
            initialStarted = true;
            return initialRows.future;
          }
          return response([], request);
        }));
  });
  tearDownAll(() => Supabase.instance.dispose());
  tearDown(MainShellTabController.unregister);

  Future<Completer<void>> mountCatalogWithSlowCategories(
      WidgetTester tester) async {
    categoryRequests = 0;
    stockRequests = 0;
    final gate = categoriesGate = Completer<void>();
    guideProducts = [product('brake', 'Disco de freno')];
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
      categoriesGate = null;
      guideProducts = null;
    });
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(
      home: HomeScreen(
        profile: ProfileModel(
            id: 'retailer', role: 'aliado', accountAccessStatus: 'active'),
        homeRole: AppHomeRole.aliado,
      ),
    ));
    await tester.pump();
    return gate;
  }

  testWidgets('rapid taps open one filter immediately and reuse category data',
      (tester) async {
    final gate = await mountCatalogWithSlowCategories(tester);
    final open = tester
        .widget<AliadoCatalogBrandedHeader>(
            find.byType(AliadoCatalogBrandedHeader))
        .onOpenFilters!;
    await tester.tap(find.byTooltip('Filtros del catálogo'));
    // Simula más pulsaciones antes de que se pinte la barrera del modal.
    for (var i = 0; i < 10; i++) {
      open();
    }
    await tester.pump();
    final panels = find.byType(AliadoCatalogFiltersSheet, skipOffstage: false);
    expect(panels, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<AliadoCatalogFiltersSheet>(panels).loadingCategories,
        isTrue);
    final shipping =
        find.descendant(of: panels, matching: find.text('Envío incluido'));
    await tester.ensureVisible(shipping);
    await tester.tap(shipping);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(panels, findsOneWidget);
    expect(find.byType(AliadoCatalogCategoryTree), findsOneWidget);
    await tester.tap(find.text('Aplicar filtros'));
    await tester.pumpAndSettle();
    expect(panels, findsNothing);
    expect(find.byTooltip('Filtros del catálogo (1 activos)'), findsOneWidget);
    await tester.tap(find.byTooltip('Filtros del catálogo (1 activos)'));
    await tester.pumpAndSettle();
    expect(panels, findsOneWidget);
    expect(categoryRequests, 1);
    expect(stockRequests, 1);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(panels, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'closing filters from Inicio before loading prevents a late popup',
      (tester) async {
    final gate = await mountCatalogWithSlowCategories(tester);
    MainShellTabController.navigateToAliadoCatalog(openFilters: true);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final panels = find.byType(AliadoCatalogFiltersSheet, skipOffstage: false);
    expect(panels, findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    gate.complete();
    await tester.pumpAndSettle();
    expect(panels, findsNothing);
    await tester.tap(find.byTooltip('Filtros del catálogo'));
    await tester.pumpAndSettle();
    expect(panels, findsOneWidget);
    expect(find.byType(AliadoCatalogCategoryTree), findsOneWidget);
    expect(categoryRequests, 1);
    expect(stockRequests, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('catalog guide offers an available product after loading',
      (tester) async {
    guideProducts = [
      {
        ...product('sold-out', 'Bujía agotada'),
        'owner_id': 'supplier',
        'stock': 0
      },
      {...product('available', 'Bujía disponible'), 'owner_id': 'supplier'},
    ];
    addTearDown(() {
      guideProducts = null;
      endRetailerTour();
    });
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(
      home: HomeScreen(
        profile: ProfileModel(
            id: 'retailer', role: 'aliado', accountAccessStatus: 'active'),
        homeRole: AppHomeRole.aliado,
      ),
    ));
    await showRetailerInductionIfNeeded(
      tester.element(find.byType(HomeScreen)),
      profileId: 'retailer',
      endsAt: DateTime.now().add(const Duration(hours: 1)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver repuesto disponible'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final detail =
        tester.widget<ProductDetailScreen>(find.byType(ProductDetailScreen));
    expect(detail.part.id, 'available');
    expect(find.text('3 de 9 · Ficha y cantidad'), findsOneWidget);
  });

  testWidgets('leaving the catalog cancels a pending promotion popup',
      (tester) async {
    final now = DateTime.now();
    activePromos = [
      {
        'id': 'scheduled-promo',
        'campaign_type': 'popup',
        'image_public_url': 'https://fixture.supabase.co/promo.png',
        'starts_at': now.subtract(const Duration(days: 1)).toIso8601String(),
        'ends_at': now.add(const Duration(days: 1)).toIso8601String(),
      },
    ];
    guideProducts = [product('tire', 'Caucho disponible')];
    addTearDown(() {
      activePromos = [];
      guideProducts = null;
    });
    await tester.pumpWidget(const MaterialApp(
      home: HomeScreen(
        profile: ProfileModel(id: 'retailer', role: 'aliado'),
        homeRole: AppHomeRole.aliado,
        embedInDesktopShell: true,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Caucho disponible'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'late initial catalog response cannot overwrite a search from Inicio',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: HomeScreen(
            profile: ProfileModel(id: 'retailer', role: 'aliado'),
            homeRole: AppHomeRole.aliado,
            embedInDesktopShell: true)));
    await tester.pump();
    expect(initialStarted, isTrue);
    MainShellTabController.navigateToAliadoCatalog(
        filters: const CatalogFilters(searchQuery: 'aceite'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(searched, isTrue);
    initialRows.complete(response(
        [product('old', 'LED de otra consulta')],
        http.Request(
            'GET', Uri.parse('https://fixture.supabase.co/rest/v1/products'))));
    await tester.pumpAndSettle();
    expect(find.text('Aceite de moto'), findsOneWidget);
    expect(find.text('LED de otra consulta'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
