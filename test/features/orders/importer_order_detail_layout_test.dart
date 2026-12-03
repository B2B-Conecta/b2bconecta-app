import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/importer_shell_tabs.dart';
import 'package:motolink_pro_app/core/layout/aliado_bottom_nav.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_search.dart';
import 'package:motolink_pro_app/core/widgets/importer_mobile_header.dart';
import 'package:motolink_pro_app/features/orders/shared/order_priority_controls.dart';
import 'package:motolink_pro_app/features/orders/shared/order_workspace.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_list_heading.dart';
import 'package:motolink_pro_app/features/orders/shared/pedidos_scope_bar.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_expandable_order_card.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_mobile_order_payment_screen.dart';
import 'package:motolink_pro_app/features/orders/shared/order_detail_layout.dart';
import 'package:motolink_pro_app/features/orders/shared/order_detail_overview.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_invoice_section.dart';
import 'order_workspace_test.dart' show fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'https://fixture.supabase.co',
        anonKey: 'fixture',
        debug: false,
        authOptions: const FlutterAuthClientOptions(
            detectSessionInUri: false, autoRefreshToken: false));
  });
  tearDownAll(() => Supabase.instance.dispose());
  for (final width in [320.0, 1440.0]) {
    for (final dark in [false, true]) {
      testWidgets('importer detail retains operations at $width dark=$dark',
          (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var advanced = false;
        await tester.pumpWidget(MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            home: Scaffold(
                body: SingleChildScrollView(
                    child: ImporterExpandableOrderCard(
              request: fixture('test'),
              workspaceDetail: true,
              expanded: true,
              onToggle: () {},
              statusLabel: 'Por confirmar',
              nextStatus: 'en_preparacion',
              nextActionLabel: 'Confirmar pedido',
              onAdvance: () => advanced = true,
              expandedFooter: const TextField(
                  decoration: InputDecoration(labelText: 'Factura de prueba')),
              deliveryActions: const Text('Entrega de prueba'),
            )))));
        expect(find.byType(OrderDetailColumns), findsOneWidget);
        expect(find.text('Seguimiento'), findsOneWidget);
        expect(find.text('Productos'), findsOneWidget);
        expect(find.text('Pago y factura'), findsOneWidget);
        expect(find.text('Contacto'), findsOneWidget);
        expect(find.text('Ver chat'), findsNothing);
        final overview = find.byType(OrderDetailOverview);
        final chat = find.byTooltip('Mensajes del pedido');
        expect(chat, findsOneWidget);
        expect(find.text('Mensajes'), findsNothing);
        expect(tester.getTopLeft(chat).dy,
            lessThan(tester.getTopLeft(overview).dy + 65));
        final chatButton =
            find.ancestor(of: chat, matching: find.byType(IconButton)).first;
        expect(tester.getSize(chatButton).width, greaterThanOrEqualTo(44));
        expect(find.descendant(of: overview, matching: find.byType(Divider)),
            findsNothing);
        expect(find.text('Posventa'), findsNothing);
        expect(find.text('Revisa los productos y el siguiente paso del envío.'),
            findsNothing);
        expect(find.byType(TextField), findsOneWidget);
        expect(find.text('Entrega de prueba'), findsOneWidget);
        await tester.ensureVisible(find.text('Confirmar pedido'));
        await tester.tap(find.text('Confirmar pedido'));
        expect(advanced, isTrue);
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets('wholesale mobile search collapses and detail action stays fixed',
      (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final search = TextEditingController();
    addTearDown(search.dispose);
    final groups = List.generate(12, (index) => [fixture('order-$index')]);
    var advanced = false;
    String? selected;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        extendBody: true,
        bottomNavigationBar: AliadoBottomNav.importer(
          currentIndex: ImporterShellTabs.pedidos,
          onTap: (_) {},
        ),
        body: StatefulBuilder(builder: (context, setState) {
          void close() => setState(() => selected = null);
          return OrderWorkspace(
            viewerRole: AppHomeRole.importador,
            groups: groups,
            selectedKey: selected,
            onSelect: (key) => setState(() => selected = key),
            onClose: close,
            onClearFilters: () {},
            onRefresh: () async {},
            resetKey: 'all',
            controls: Column(
              children: [
                OrdersListHeading(
                    count: groups.length, mobileTitle: 'Pedidos recibidos'),
                OrderPriorityControls(
                  compact: true,
                  scope: PedidosListScope.todos,
                  onScope: (_) {},
                  pendingOnly: false,
                  pendingCount: groups.length,
                  onPending: () {},
                  pendingFirst: true,
                  onSort: (_) {},
                ),
              ],
            ),
            headerBuilder: (progress, _) => ImporterMobileHeader(
              key: const ValueKey('wholesale-header'),
              profile: const ProfileModel(id: 'qa', role: 'importador'),
              collapseProgress: progress,
              search: AliadoHeaderSearch(
                controller: search,
                hint: 'Buscar pedido, SKU o tienda…',
                onSearch: () {},
                onFilters: () {},
              ),
              onSearch: () {},
            ),
            detailBuilder: (_) => const Text('Detalle de escritorio'),
            mobileDetailBuilder: (group) => ImporterExpandableOrderCard(
              request: group.first,
              workspaceDetail: true,
              mobileLayout: true,
              expanded: true,
              onToggle: close,
              statusLabel: 'Por confirmar',
              nextStatus: TransactionRequestStatus.enPreparacion,
              nextActionLabel: 'Marcar en preparación',
              onAdvance: () => advanced = true,
              onOpenPayment: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ImporterMobileOrderPaymentScreen(
                    initialLines: group,
                    loadLines: () async => group,
                  ),
                ),
              ),
              deliveryActions: const SizedBox(height: 280),
            ),
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();
    final header = find.byKey(const ValueKey('wholesale-header'));
    final headerHeight = tester.getSize(header).height;
    final list = find.byType(Scrollable).last;
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(25);
    await tester.pumpAndSettle();
    final partialHeight = tester.getSize(header).height;
    expect(partialHeight, lessThan(headerHeight));
    expect(find.byType(AliadoHeaderSearch), findsOneWidget);
    position.jumpTo(130);
    await tester.pumpAndSettle();
    expect(tester.getSize(header).height, lessThan(partialHeight));
    expect(find.byType(AliadoHeaderSearch), findsNothing);
    expect(find.byTooltip('Abrir búsqueda'), findsOneWidget);
    expect(find.text('Todos'), findsOneWidget);

    position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.getSize(header).height, headerHeight);
    await tester.tap(find.textContaining('modelo extra largo order-0'));
    await tester.pumpAndSettle();
    expect(header, findsNothing);
    expect(find.byTooltip('Mensajes del pedido'), findsOneWidget);
    expect(find.text('Detalle de escritorio'), findsNothing);
    final action = find.text('Marcar en preparación');
    expect(action, findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.ancestor(of: action, matching: find.byType(FilledButton)),
    );
    expect(button.style?.elevation?.resolve({}), greaterThan(0));
    final actionPosition = tester.getCenter(action);
    final detailScroll = find.byKey(
      const ValueKey('importer-mobile-order-detail-#ORDER-0'),
    );
    final navTop = tester.getTopLeft(find.byType(AliadoBottomNav)).dy;
    expect(tester.getBottomLeft(detailScroll).dy, greaterThan(navTop));
    expect(tester.getBottomLeft(action).dy, lessThan(navTop));
    await tester.drag(detailScroll, const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(tester.getCenter(action), actionPosition);
    await tester.ensureVisible(find.text('Pago y factura'));
    await tester.tap(find.text('Pago y factura'));
    await tester.pumpAndSettle();
    expect(find.text('Adjuntar factura'), findsOneWidget);
    expect(find.byType(ImporterMobileOrderPaymentScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(action);
    expect(advanced, isTrue);
    await tester.tap(find.byTooltip('Volver a pedidos'));
    await tester.pumpAndSettle();
    expect(find.byType(AliadoHeaderSearch), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invoice action stays visible while help can be expanded',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ImporterOrderInvoiceSection(
                request: fixture('invoice'),
                onChanged: () {},
                useCompactHelp: true))));
    expect(find.text('Adjuntar factura (PDF o imagen)'), findsOneWidget);
    final help = find.text('Instrucciones de factura');
    expect(help, findsOneWidget);
    await tester.tap(help);
    await tester.pumpAndSettle();
    expect(find.text('Adjuntar factura (PDF o imagen)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
