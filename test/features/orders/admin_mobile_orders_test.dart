import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_list_heading.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/aliado_bottom_nav.dart';
import 'package:motolink_pro_app/core/layout/b2b_data_table_shell.dart';
import 'package:motolink_pro_app/core/widgets/app_date_picker.dart';
import 'package:motolink_pro_app/core/widgets/ios_chrome.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/admin_home_mobile.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_checkout_group_expanded_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_expandable_order_card.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_mobile_order_detail.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_provider_selector.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_ops_pipeline.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_tracking.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_orders_panel.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_orders_filters_dialog.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_recalc_tasa_bcv_button.dart';
import 'package:motolink_pro_app/features/orders/admin/orders_data_table.dart';
import 'package:motolink_pro_app/features/orders/admin/transaction_request_admin_sections.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_aliado_solicitud_section.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_pedidos_filters_draft.dart';
import 'package:motolink_pro_app/features/orders/shared/courier_timeline_widget.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_inbox_sheet.dart';
import 'package:motolink_pro_app/features/orders/shared/order_delivery_stepper.dart';
import 'package:motolink_pro_app/features/orders/shared/order_priority_controls.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, Object?> line(String id, String name, String sku,
          {String? group,
          String supplier = 'mayorista',
          String status = 'pendiente'}) =>
      {
        'id': id,
        'checkout_group_id': group,
        'aliado_id': 'minorista',
        'importador_id': supplier,
        'product_id': id,
        'status': status,
        'cantidad': 5,
        'precio_total_usd': 60,
        'products': {'name': name, 'sku': sku},
        'aliado': {'business_name': 'Taller de prueba'},
        'importador': {'business_name': supplier},
        'created_at': '2026-11-25T00:00:00Z',
      };

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'test-only-key',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false, detectSessionInUri: false),
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/token')) {
          return http.Response(
            jsonEncode({
              'access_token': 'fixture-token',
              'refresh_token': 'fixture-refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': {
                'id': 'admin',
                'aud': 'authenticated',
                'app_metadata': {},
                'user_metadata': {},
                'created_at': '2026-11-25T00:00:00Z',
              },
            }),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/admin_aliados_pedidos_morosos_flags')) {
          return http.Response('{"message":"No disponible"}', 503,
              request: request, headers: {'content-type': 'application/json'});
        }
        final rows = request.url.path.endsWith('/transaction_requests')
            ? [
                line('AAAA0001', 'Disco de freno', 'DISCO-001'),
                line('BBBB0002', 'Cadena de prueba', 'CADENA-002',
                    group: 'GRUPO001'),
                line('CCCC0003', 'Aceite de prueba', 'ACEITE-003',
                    group: 'GRUPO001',
                    supplier: 'segundo proveedor',
                    status: 'en_preparacion'),
              ]
            : [];
        final idFilter = request.url.queryParameters['id'];
        final matched = idFilter != null && idFilter.startsWith('eq.')
            ? rows.where((row) => row['id'] == idFilter.substring(3)).toList()
            : rows;
        return http.Response(jsonEncode(matched), 200,
            request: request, headers: {'content-type': 'application/json'});
      }),
    );
    await Supabase.instance.client.auth
        .signInWithPassword(email: 'admin@example.test', password: 'fixture');
  });
  tearDownAll(() => Supabase.instance.dispose());

  for (final (width, allChats) in [
    (390.0, true),
    (390.0, false),
    (1360.0, false),
  ]) {
    testWidgets('Ver pedido opens the chat supplier at $width ($allChats)',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(MainShellTabController.unregister);
      const supplier = 'segundo proveedor';
      final order = TransactionRequestModel.fromJson(
        line('CCCC0003', 'Aceite de prueba', 'ACEITE-003',
            group: 'GRUPO001', supplier: supplier, status: 'en_preparacion'),
      );
      int? selectedTab;
      MainShellTabController.register((index) => selectedTab = index);

      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) {
            void openChats() => showOrderChatInboxSheet(
                  context: context,
                  homeRole: AppHomeRole.administrador,
                  hasSession: () => true,
                  fetchOrders: () async => [order],
                );
            return Scaffold(
              floatingActionButton: FloatingActionButton(
                onPressed: openChats,
                child: const Text('Abrir chats'),
              ),
              body: AdminOrdersPanel(
                mobileHeaderBuilder: width >= 768
                    ? null
                    : (search, openSearch, progress) => AdminHomeMobileHeader(
                          sectionTitle: 'Pedidos',
                          onSearch: openSearch,
                          onMessages: openChats,
                          onNotifications: () {},
                          unreadMessages: 0,
                          unreadNotifications: 0,
                          search: search,
                          collapseProgress: progress,
                        ),
              ),
            );
          },
        ),
      ));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byType(TextField), 'pedido oculto por filtro');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.tap(find.text('Abrir chats'));
      await tester.pumpAndSettle();

      if (allChats) {
        await tester.tap(find.text('Todos'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.textContaining(supplier).hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text(width < 768 ? 'Ver pedido →' : 'Ver pedido'));
      await tester.pumpAndSettle();

      expect(selectedTab, MainShellTabController.adminPedidosTabIndex);
      expect(find.byType(OrderChatInboxSheet), findsNothing);
      final detail = find.byType(AdminExpandableOrderCard);
      expect(detail, findsOneWidget);
      expect(tester.widget<AdminExpandableOrderCard>(detail).initialOrderLineId,
          order.id);
      final tracking = find.descendant(
        of: detail,
        matching: find.byType(AdminOrderTracking),
      );
      expect(tester.widget<AdminOrderTracking>(tracking).lines.single.id,
          order.id);
      expect(tester.takeException(), isNull);
    });
  }

  for (final reduceMotion in [false, true]) {
    testWidgets(
        'orders calendar keeps filters with reduced motion $reduceMotion',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 560);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, 1);
      final chosen = DateTime(now.year, now.month, 9);
      ImporterPedidosFiltersDraft? applied;

      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduceMotion,
            highContrast: reduceMotion,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                applied = await AdminOrdersFiltersDialog.show(
                  context,
                  initial: ImporterPedidosFiltersDraft(dateFrom: start),
                );
              },
              child: const Text('Abrir filtros'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('Abrir filtros'));
      await tester.pumpAndSettle();
      final fromField = find.widgetWithText(FilterDateField, 'Desde');
      await tester.ensureVisible(fromField);
      await tester.tap(fromField);
      await tester.pump();
      final glass = find.byType(IosGlass);
      final slide =
          find.ancestor(of: glass, matching: find.byType(SlideTransition));
      expect(slide, reduceMotion ? findsNothing : findsOneWidget);
      if (!reduceMotion) {
        expect(tester.widget<SlideTransition>(slide).position.value.dy,
            greaterThan(0));
      }
      await tester.pumpAndSettle();
      final surface = tester.widget<IosGlass>(glass);
      expect(surface.blur, !reduceMotion);
      expect(surface.tint.alpha < 255, !reduceMotion);
      await tester.tap(find.descendant(of: glass, matching: find.text('9')));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Aceptar'));
      await tester.pumpAndSettle();
      expect(find.text(formatAppFilterDate(chosen)), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Aplicar filtros'));
      await tester.pumpAndSettle();
      expect(applied?.dateFrom, chosen);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'desktop orders align filters and table on a white surface',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(MainShellTabController.unregister);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AdminOrdersPanel())),
    );
    await tester.pumpAndSettle();

    final search = find.byType(TextField);
    final header = find.byType(B2bDataTableHeader);
    final filters = find.ancestor(
      of: find.text('Filtros'),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
    );
    final headerRect = tester.getRect(header);
    expect(tester.getRect(search).left, headerRect.left);
    expect(tester.getRect(filters).right, headerRect.right);
    expect(tester.getRect(find.byType(OrderPriorityControls)).left,
        headerRect.left);

    final searchBackground = find
        .ancestor(
          of: search,
          matching: find.byType(ColoredBox),
        )
        .first;
    final theme = B2BThemeExtension.of(tester.element(header));
    expect(
        tester.widget<ColoredBox>(searchBackground).color, Colors.white);
    expect(
        tester.widget<TextField>(search).decoration?.fillColor, Colors.white);

    final headerBackground = find
        .descendant(
          of: header,
          matching: find.byType(Container),
        )
        .first;
    final decoration =
        tester.widget<Container>(headerBackground).decoration! as BoxDecoration;
    expect(decoration.color, theme.tableHeaderBg);
    final tableFrame = find.ancestor(
      of: header,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).boxShadow?.isNotEmpty == true,
      ),
    );
    expect(tableFrame, findsOneWidget);
    expect(tester.getRect(tableFrame).left, headerRect.left);
    expect(tester.getRect(tableFrame).right, headerRect.right);
    final scrollView = find.ancestor(
      of: tableFrame,
      matching: find.byType(SingleChildScrollView),
    );
    final viewport = tester.getRect(scrollView);
    expect(headerRect.left - viewport.left, greaterThanOrEqualTo(10));
    expect(viewport.right - headerRect.right, greaterThanOrEqualTo(10));
    final rowBackgrounds = tester
        .widgetList<AnimatedContainer>(find.descendant(
          of: find.byType(B2bDataTableShell),
          matching: find.byType(AnimatedContainer),
        ))
        .map((row) => (row.decoration as BoxDecoration?)?.color);
    expect(
        rowBackgrounds, containsAll([theme.tableRowEven, theme.tableRowOdd]));
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop scopes the entire detail to the selected supplier',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    TransactionRequestModel delivered(
            String id, String name, String supplier, String deliveredAt) =>
        TransactionRequestModel.fromJson({
          ...line(id, name, 'SKU-$id',
              supplier: supplier, group: 'GRUPO001', status: 'entregado'),
          'at_entregado': deliveredAt,
          'destino_entrega_usa_perfil': false,
          'destino_entrega_texto': 'Entrega de $supplier',
        });
    final first =
        delivered('A', 'Cadena', 'Proveedor A', '2026-11-25T10:00:00Z');
    final second =
        delivered('B', 'Aceite', 'Proveedor B', '2026-11-26T14:00:00Z');
    final third =
        delivered('C', 'Disco', 'Proveedor B', '2026-11-27T15:00:00Z');
    final fourth =
        delivered('D', 'Filtro', 'Proveedor B', '2026-11-27T15:00:00Z');
    final cancelled = TransactionRequestModel.fromJson({
      ...line('E', 'Guaya', 'SKU-E',
          supplier: 'Proveedor B', group: 'GRUPO001', status: 'rechazado'),
      'at_rechazado': '2026-11-27T16:00:00Z',
    });

    Future<void> open(List<TransactionRequestModel> lines) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminExpandableOrderCard(
              workspaceDetail: true,
              request: first,
              checkoutGroupLines: lines,
              expanded: true,
              onToggle: () {},
              statusLabel: 'Varios estados',
              expandedFooter: (selected) => AdminCheckoutGroupExpandedSection(
                lines: selected,
                onRefresh: () {},
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final tracking = find.byType(AdminOrderTracking);
    Finder inside(Finder element) =>
        find.descendant(of: tracking, matching: element);
    List<CourierTimelineWidget> histories() => tester
        .widgetList<CourierTimelineWidget>(
            inside(find.byType(CourierTimelineWidget)))
        .toList();

    Future<void> expandHistory() async {
      final history = inside(find.text('Historial del envío'));
      await tester.ensureVisible(history);
      await tester.tap(history);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(AdminOrderProviderSelector));
      await tester.pumpAndSettle();
    }

    await open([first, second, third, fourth, cancelled]);
    expect(histories(), isEmpty);
    await expandHistory();
    expect(histories().single.request.id, first.id);
    final picker = find.byType(AdminOrderProviderSelector);
    expect(picker, findsOneWidget);
    expect(find.text('Entrega de Proveedor A'), findsOneWidget);
    await tester
        .tap(find.descendant(of: picker, matching: find.text('Proveedor B')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Productos').hitTestable());
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TransactionRequestProductosDesgloseSection>(
                find.byType(TransactionRequestProductosDesgloseSection))
            .lines,
        [second, third, fourth, cancelled]);
    await tester.tap(find.text('Documentos y pagos').hitTestable());
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<AdminOrderOpsPipeline>(find.byType(AdminOrderOpsPipeline))
            .lines,
        [second, third, fourth, cancelled]);
    await tester.tap(find.text('Seguimiento').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Entrega de Proveedor A'), findsNothing);
    expect(find.text('Entrega de Proveedor B'), findsOneWidget);
    expect(
        tester
            .widget<TransactionRequestPartiesContactSection>(
                find.byType(TransactionRequestPartiesContactSection))
            .request,
        second);
    final chat = find.byType(OrderChatIconButton);
    expect(tester.widget<OrderChatIconButton>(chat).relatedOrderIds,
        ['A', 'B', 'C', 'D', 'E']);
    expect(
        tester
            .widget<LucideIcon>(
                find.descendant(of: chat, matching: find.byType(LucideIcon)))
            .glyph,
        LucideGlyph.messageCircle);
    expect(
        tester
            .widget<AdminRecalcTasaBcvButton>(
                find.byType(AdminRecalcTasaBcvButton))
            .lines,
        [second, third, fourth, cancelled]);
    await expandHistory();
    expect(histories().single.request.id, second.id);
    expect(histories().single.groupLines, [second, third, fourth, cancelled]);
    final progress = find.byType(OrderDeliveryStepper);
    expect(tester.widget<OrderDeliveryStepper>(progress).lines,
        [second, third, fourth, cancelled]);
    expect(tester.getTopLeft(progress).dy,
        lessThan(tester.getTopLeft(tracking).dy));
    expect(histories().single.groupLines, contains(cancelled));
    expect(histories().every((widget) => !widget.showProgressBar), isTrue);

    // Refresh can reorder the suppliers without changing the selection.
    await open([second, third, fourth, first]);
    expect(histories().single.groupLines, [second, third, fourth]);
    expect(tester.widget<OrderDeliveryStepper>(progress).lines,
        [second, third, fourth]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop SKU search opens the entire mixed-status checkout',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(MainShellTabController.unregister);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AdminOrdersPanel())),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ACEITE-003');
    await tester.pumpAndSettle();

    expect(find.text('#AAAA0001'), findsNothing);
    expect(find.text('120.00 REF'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(OrdersDataTable),
        matching: find.text('En curso'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('#GRUPO001'));
    await tester.pumpAndSettle();

    final detail = find.byType(AdminExpandableOrderCard);
    expect(
      tester
          .widget<AdminExpandableOrderCard>(detail)
          .checkoutGroupLines!
          .map((line) => line.id),
      unorderedEquals(['BBBB0002', 'CCCC0003']),
    );
    final picker = find.byType(AdminOrderProviderSelector);
    AdminOrderProviderSelector selector() =>
        tester.widget<AdminOrderProviderSelector>(picker);
    expect(selector().providers, hasLength(2));
    expect(selector().selected.$1, 'segundo proveedor');
    await tester.tap(
      find.descendant(of: picker, matching: find.text('mayorista')),
    );
    await tester.pumpAndSettle();
    expect(selector().selected.$1, 'mayorista');
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.45)]) {
    testWidgets(
        'admin orders keep the whole checkout and mobile actions at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(MainShellTabController.unregister);

      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar: AliadoBottomNav.admin(
            currentIndex: MainShellTabController.adminPedidosTabIndex,
            onTap: (_) {},
            badgeFor: (_) => null,
          ),
          body: AdminOrdersPanel(
            mobileHeaderBuilder: (search, open, progress) =>
                AdminHomeMobileHeader(
              sectionTitle: 'Pedidos',
              onSearch: open,
              onMessages: () {},
              onNotifications: () {},
              unreadMessages: 0,
              unreadNotifications: 0,
              search: search,
              collapseProgress: progress,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: find.byType(AdminHomeMobileHeader),
              matching: find.text('Pedidos')),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(OrdersListHeading),
              matching: find.text('Pedidos')),
          findsNothing);
      expect(find.text('Por gestionar'), findsOneWidget);
      expect(find.byType(AdminMobileOrderSummary), findsNWidgets(2));
      await tester.tap(find.byTooltip('Filtros de pedidos'));
      await tester.pumpAndSettle();
      final filters = find.byType(BottomSheet);
      expect(find.text('Filtrar pedidos'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Pago Móvil'), findsOneWidget);
      final done = find.descendant(
          of: filters, matching: find.widgetWithText(FilledButton, 'Listo'));
      await tester.ensureVisible(done);
      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(filters, findsNothing);
      await tester.enterText(find.byType(TextField), 'ACEITE-003');
      await tester.pumpAndSettle();

      final card = tester.widget<AdminMobileOrderSummary>(
          find.byType(AdminMobileOrderSummary));
      expect(card.entry.lines, hasLength(2));
      expect(card.entry.amount, '120.00 REF');
      expect(card.entry.status, 'En curso');
      await tester.tap(find.byType(AdminMobileOrderSummary));
      await tester.pumpAndSettle();
      expect(find.text('Pedido #GRUPO001'), findsOneWidget);
      expect(find.text('Partes del pedido'), findsOneWidget);
      final tracking = find.byType(AdminOrderTracking);
      Finder insideTracking(Finder finder) =>
          find.descendant(of: tracking, matching: finder);
      Future<void> tapVisible(Finder finder) async {
        await Scrollable.ensureVisible(tester.element(finder), alignment: .35);
        await tester.pumpAndSettle();
        await tester.tap(finder.hitTestable());
        await tester.pumpAndSettle();
      }

      final picker = find.byType(AdminOrderProviderSelector);
      expect(picker, findsOneWidget);
      expect(tester.widget<AdminOrderProviderSelector>(picker).selected.$1,
          'segundo proveedor');
      Future<void> selectProvider(String name) async {
        await tapVisible(find.byTooltip('Cambiar proveedor'));
        await tapVisible(find.text(name).last);
      }

      await selectProvider('mayorista');
      final historyToggle = insideTracking(find.text('Historial del envío'));
      await tapVisible(historyToggle);
      final timelines = insideTracking(find.byType(CourierTimelineWidget));
      expect(tester.widget<CourierTimelineWidget>(timelines).request.id,
          'BBBB0002');
      await selectProvider('segundo proveedor');
      await tapVisible(historyToggle);
      final history = tester.widget<CourierTimelineWidget>(timelines);
      expect(history.request.id, 'CCCC0003');
      expect(history.showProgressBar, isFalse);
      expect(insideTracking(find.byType(OrderDeliveryStepper)), findsOneWidget);
      expect(
          tester
              .widget<AdminMobileOrderSummary>(
                  find.byType(AdminMobileOrderSummary))
              .entry
              .lines
              .single
              .id,
          'CCCC0003');
      expect(
          tester
              .widget<OrderChatIconButton>(find.byType(OrderChatIconButton))
              .relatedOrderIds,
          ['CCCC0003']);
      await tester.tap(find.byTooltip('Gestionar pedido'));
      await tester.pumpAndSettle();
      expect(find.text('Abrir gestión del pedido'), findsOneWidget);
      expect(find.text('Elegir partida para anular'), findsNothing);
      expect(find.text('Cancelar pedido'), findsOneWidget);
      await tester.tap(find.text('Abrir gestión del pedido'));
      await tester.pumpAndSettle();
      final payment = find.widgetWithText(ExpansionTile, 'Gestión del pedido');
      expect(payment, findsOneWidget);
      expect(
          find.descendant(
              of: payment, matching: find.text('Gestión por proveedor')),
          findsNothing);
      expect(find.textContaining('Anular línea'), findsNothing);
      expect(find.textContaining('Eliminar línea'), findsNothing);
      expect(
          tester
              .widget<AdminOrderOpsPipeline>(find.byType(AdminOrderOpsPipeline))
              .lines
              .single
              .id,
          'CCCC0003');
      expect(find.descendant(of: payment, matching: find.text('Seguimiento')),
          findsNothing);
      await tapVisible(find.text('Partes del pedido'));
      final parties = find.byType(TransactionRequestPartiesContactSection);
      expect(
          tester
              .widget<TransactionRequestPartiesContactSection>(parties)
              .request
              .ownerId,
          'segundo proveedor');
      await tapVisible(find.text('Productos'));
      expect(
          tester
              .widget<TransactionRequestProductosDesgloseSection>(
                  find.byType(TransactionRequestProductosDesgloseSection))
              .lines
              .single
              .id,
          'CCCC0003');
      await tester.tap(find.byTooltip('Volver a pedidos'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminMobileOrderSummary), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'DISCO-001');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AdminMobileOrderSummary));
      await tester.pumpAndSettle();
      expect(find.byType(AdminOrderProviderSelector), findsNothing);
      await tapVisible(find.text('Gestión del pedido'));
      expect(find.text('Eliminar pedido'), findsNothing);
      await tester.tap(find.byTooltip('Gestionar pedido'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelar pedido'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
