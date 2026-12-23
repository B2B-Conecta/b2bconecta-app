import 'package:motolink_pro_app/features/orders/admin/admin_expandable_order_card.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_expandable_order_card.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_order_detail_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/orders/shared/order_next_step.dart';
import 'package:motolink_pro_app/features/orders/shared/order_detail_layout.dart';
import 'package:motolink_pro_app/features/orders/shared/order_detail_overview.dart';
import 'package:motolink_pro_app/features/orders/shared/order_desktop_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_delivery_stepper.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_reservation_section.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

const admin = AppHomeRole.administrador;
const store = AppHomeRole.aliado;
const supplier = AppHomeRole.importador;
const invoice = {
  'factura_b2b_storage_path': 'public.pdf',
  'factura_b2b_liberada_at': '2026-01-01T10:00:00Z'
};
const proposal = {
  'reserva_propuesta_id': 'proposal',
  'reserva_propuesta_estado': 'pendiente',
  'reserva_propuesta_vence_at': '2099-01-01T03:59:59Z'
};

TransactionRequestModel line([Map<String, dynamic> data = const {}]) =>
    TransactionRequestModel.fromJson({
      'id': 'line',
      'importador_id': 'A',
      'aliado_id': 'store',
      'product_id': 'sku',
      'status': 'pendiente',
      'cantidad': 15,
      'precio_total_usd': 90,
      ...data
    });
OrderNextStep step(AppHomeRole viewer,
        [Map<String, dynamic> data = const {}]) =>
    OrderNextStep.forGroup([line(data)], viewer)!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'https://fixture.supabase.co',
        anonKey: 'test-only',
        debug: false,
        authOptions: const FlutterAuthClientOptions(
            autoRefreshToken: false, detectSessionInUri: false));
  });
  tearDownAll(() => Supabase.instance.dispose());
  testWidgets('Escritorio mantiene separadas las facturas y sus pagos',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final order = line({
      'status': 'en_transito',
      'proveedor_factura_storage_path': 'factura.pdf',
      'proveedor_factura_revisada_at': '2026-01-01T10:00:00Z'
    });
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: OrderDesktopFrame(
                onBack: () {},
                child: SingleChildScrollView(
                    child: AdminExpandableOrderCard(
                        request: order,
                        expanded: true,
                        workspaceDetail: true,
                        onToggle: () {},
                        statusLabel: 'En tránsito'))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Documentos y pagos'));
    await tester.pumpAndSettle();
    final cards = find.byType(OrderDocumentCards);
    expect(tester.widget<OrderDocumentCards>(cards).paymentLabel,
        'Cobro al minorista');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Compra al mayorista'));
    await tester.pumpAndSettle();
    expect(tester.widget<OrderDocumentCards>(cards).paymentLabel,
        'Pago al mayorista');
    await tester.tap(find.text('Ver productos').first);
    await tester.pumpAndSettle();
    expect(find.text('Productos del pedido'), findsOneWidget);
    expect(cards, findsNothing);
    expect(tester.takeException(), isNull);
  });
  for (final role in [admin, supplier, store]) {
    testWidgets('Cabecera integrada y regreso en escritorio · ${role.name}',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var taps = 0;
      for (final width in [840.0, 1360.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: OrderDesktopFrame(
              onBack: () => taps++,
              child: OrderDetailOverview(
                viewerRole: role,
                actionsInHeader: true,
                chatAction: const Text('Chat del pedido'),
                nextStep: '',
                lines: [
                  line({'id': '23600788', 'precio_total_bs': 84577.99})
                ],
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        final title = find.text('Pedido #23600788');
        expect(title, findsOneWidget);
        expect(find.textContaining('15 unidades'), findsOneWidget);
        expect(tester.getCenter(find.byTooltip('Volver a pedidos')).dx,
            lessThan(tester.getCenter(title).dx));
        expect(tester.getCenter(find.text('Chat del pedido')).dx,
            greaterThan(tester.getCenter(title).dx));
        await tester.tap(find.byTooltip('Volver a pedidos'));
        expect(tester.takeException(), isNull);
      }
      expect(taps, 2);
    });
  }
  testWidgets(
      'Documentos abre la venta pendiente y permite consultar la compra',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final order = line({
      'status': 'en_transito',
      'proveedor_factura_storage_path': 'factura.pdf',
      'proveedor_factura_revisada_at': '2026-01-01T10:00:00Z',
    });
    expect(OrderNextStep.forGroup([order], admin)?.destination,
        OrderDestination.sale);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: AdminExpandableOrderCard(
                    request: order,
                    expanded: true,
                    workspaceDetail: true,
                    onToggle: () {},
                    statusLabel: 'En tránsito')))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Documentos y pagos'));
    await tester.pumpAndSettle();
    expect(find.text('Estado de la venta'), findsOneWidget);
    await tester.tap(find.text('Compra al mayorista'));
    await tester.pumpAndSettle();
    expect(find.text('Estado de la compra'), findsOneWidget);
  });
  testWidgets('Cierre distingue entrega completa de parcial sin aprobar pagos',
      (tester) async {
    for (final complete in [false, true]) {
      final group = [
        line({'status': 'entregado'}),
        line({'id': 'other', 'status': complete ? 'entregado' : 'en_transito'})
      ];
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: OrderDesktopSection(
                      lines: group,
                      viewer: admin,
                      step: null,
                      onStep: (_) {},
                      destination: OrderDestination.closing,
                      onSummary: () {},
                      child: const SizedBox.shrink())))));
      expect(
          find.text(complete
              ? '1 de 4 verificaciones completas'
              : '0 de 4 verificaciones completas'),
          findsOneWidget);
      expect(find.text('Mercancía entregada'), findsOneWidget);
    }
  });
  test('En Retiro el pago pendiente no se confunde con la entrega', () {
    final pending = step(supplier, {'status': 'entregado'});
    expect(pending.waitingTitle, 'Pago pendiente de confirmación');
    expect(pending.owner, admin);
    expect(pending.destination, isNull);
  });

  testWidgets('Los tres perfiles ven la diferencia de un ajuste aceptado',
      (tester) async {
    for (final viewer in [admin, supplier, store]) {
      final item = line({
        'qty_adjustment_status': 'aceptado',
        'qty_adjustment_offered': 15,
        'qty_adjustment_solicitada_snapshot': 17
      });
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: OrderDesktopSection(
                      lines: [item],
                      viewer: viewer,
                      step: null,
                      onStep: (_) {},
                      destination: OrderDestination.products,
                      onSummary: () {},
                      child: const SizedBox.shrink())))));
      expect(find.textContaining('17 → 15'), findsOneWidget);
      expect(find.textContaining('-12'), findsOneWidget);
      expect(find.text('Registro del ajuste'), findsOneWidget);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: OrderDesktopFrame(
                      onBack: () {},
                      child: OrderDesktopSection(
                          lines: [item],
                          viewer: viewer,
                          step: null,
                          onStep: (_) {},
                          destination: OrderDestination.products,
                          onSummary: () {},
                          child: const SizedBox.shrink()))))));
      expect(find.text('Diferencia de unidades'), findsOneWidget);
      expect(find.textContaining('17 → 15'), findsOneWidget);
      expect(find.textContaining('-12'), findsOneWidget);
      expect(find.text('Total ajustado'), findsOneWidget);
      expect(find.text('Solicitud original'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
  for (final viewer in [admin, supplier, store]) {
    testWidgets('Resumen de escritorio y privacidad de ${viewer.name}',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final width in [1120.0, 700.0]) {
        tester.view.physicalSize = Size(width, 900);
        var opened = false;
        await tester.pumpWidget(MaterialApp(
          theme: width < 800 ? ThemeData.dark() : ThemeData.light(),
          home: Scaffold(
              body: SingleChildScrollView(
                  child: OrderDesktopSummary(
            lines: [line()],
            viewer: viewer,
            step: step(viewer),
            onStep: (_) {},
            onProducts: () => opened = true,
            onDocuments: () {},
          ))),
        ));
        await tester.pumpAndSettle();
        expect(find.byType(OrderDeliveryStepper), findsOneWidget);
        expect(find.text('Compra y venta'),
            viewer == admin ? findsOneWidget : findsNothing);
        expect(find.text('Pago de B2B'),
            viewer == supplier ? findsOneWidget : findsNothing);
        expect(find.text('Tu compra'),
            viewer == store ? findsOneWidget : findsNothing);
        final products =
            find.text(viewer == store ? 'Tu compra' : 'Productos del pedido');
        final action = find.byType(OrderNextStepCard);
        if (width > 800) {
          expect(tester.getTopLeft(action).dx,
              greaterThan(tester.getTopRight(products).dx));
        } else {
          expect(tester.getBottomLeft(action).dy,
              lessThan(tester.getTopLeft(products).dy));
        }
        final details = find.widgetWithText(TextButton, 'Ver detalle').first;
        await tester.ensureVisible(details);
        await tester.tap(details);
        expect(opened, isTrue);
        expect(tester.takeException(), isNull);
      }
    });
  }
  for (final mobile in [true, false]) {
    Future<void> show(WidgetTester tester, Widget child,
        {bool scaffold = false}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(mobile ? 390 : 1360, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: scaffold ? child : SingleChildScrollView(child: child))));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(OrderNextStepCard).hitTestable());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('Admin abre la reserva desde el paso sugerido, móvil $mobile',
        (tester) async {
      await show(
          tester,
          AdminExpandableOrderCard(
              request: line(),
              expanded: true,
              workspaceDetail: true,
              mobileWorkspace: mobile,
              onToggle: () {},
              statusLabel: 'Pendiente'),
          scaffold: mobile);
      expect(find.text('Fecha de vencimiento de la reserva').hitTestable(),
          findsOneWidget);
    });
    testWidgets(
        'Mayorista abre su factura con la reserva aceptada, móvil $mobile',
        (tester) async {
      var opened = false;
      await show(
          tester,
          ImporterExpandableOrderCard(
              request: line({
                ...proposal,
                'reserva_propuesta_estado': 'aceptada',
                'reserva_vence_at': proposal['reserva_propuesta_vence_at']
              }),
              expanded: true,
              workspaceDetail: true,
              mobileLayout: mobile,
              onToggle: () {},
              statusLabel: 'Pendiente',
              onOpenPayment: () => opened = true,
              expandedFooter: const Text('Factura mayorista de prueba')),
          scaffold: mobile);
      if (mobile) {
        expect(opened, isTrue);
      } else {
        expect(find.text('Factura mayorista de prueba'), findsOneWidget);
      }
    });
    testWidgets('Minorista abre el pago de la entrega correcta, móvil $mobile',
        (tester) async {
      var opened = false;
      await show(
          tester,
          AliadoOrderDetailView(
              lines: [
                line({...invoice, 'status': 'entregado'})
              ],
              summary: const Text('Mi pedido'),
              compact: mobile,
              sectionsBuilder: (_, group, index, total) =>
                  AliadoOrderDetailSections(
                      payment: const Text('Factura minorista de prueba'),
                      paymentStatus: 'Pendiente',
                      onOpenPayment: () => opened = true)));
      if (mobile) {
        expect(opened, isTrue);
      } else {
        expect(find.text('Factura minorista de prueba'), findsOneWidget);
      }
    });
  }

  test('Una propuesta pasa de B2B al comprador o vuelve al mayorista', () {
    for (final row in [
      ('en_revision_b2b', admin),
      ('pendiente_aliado', store),
      ('correccion_proveedor', supplier),
      ('rechazado_aliado', admin)
    ]) {
      final data = {...proposal, 'qty_adjustment_status': row.$1};
      expect(step(admin, data).owner, row.$2);
      expect(step(supplier, data).owner, row.$2);
      expect(step(store, data).owner, row.$2 == store ? store : admin);
      expect(step(store, data).message, isNot(contains('mayorista')));
    }
  });
  test('La reserva solo se ofrece con una propuesta vigente', () {
    expect(step(admin).destination, OrderDestination.reservation);
    expect(step(supplier).owner, admin);
    expect(step(supplier, proposal).owner, supplier);
    expect(step(admin, proposal).owner, supplier);
    expect(
        step(supplier, {
          ...proposal,
          'reserva_propuesta_vence_at': '2020-01-01T03:59:59Z'
        }).owner,
        admin);
    final accepted = {
      ...proposal,
      'reserva_propuesta_estado': 'aceptada',
      'reserva_vence_at': proposal['reserva_propuesta_vence_at']
    };
    expect(step(supplier, accepted).destination, OrderDestination.purchase);
    expect(step(admin, accepted).owner, supplier);
    expect(
        step(store, accepted).message, contains('Disponibilidad confirmada'));
    expect(
        step(store, {
          'reserva_vence_at': proposal['reserva_propuesta_vence_at']
        }).message,
        contains('Disponibilidad confirmada'));
    expect(step(store, {'reserva_vence_at': '2020-01-01T00:00:00Z'}).message,
        contains('validando'));
  });
  test('Un comprobante rechazado después de la entrega vuelve a la tienda', () {
    final data = {
      ...invoice,
      'status': 'entregado',
      'pago_estado_revision': 'rechazado',
    };
    expect(step(admin, data).owner, store);
    expect(step(store, data).destination, OrderDestination.sale);
  });
  test('El minorista ve la entrega y el cobro por separado', () {
    expect(step(store, invoice).owner, admin);
    expect(step(store, {...invoice, 'status': 'en_transito'}).destination,
        OrderDestination.tracking);
    final delivered = {...invoice, 'status': 'entregado'};
    expect(step(store, delivered).destination, OrderDestination.sale);
    expect(
        step(store, {...delivered, 'pago_estado_revision': 'en_revision'})
            .owner,
        admin);
    expect(
        step(store, {...delivered, 'pago_estado_revision': 'aprobado'}).owner,
        isNull);
    expect(
        step(admin, {...delivered, 'pago_estado_revision': 'aprobado'})
            .destination,
        OrderDestination.purchase);
  });
  test('Una incidencia o diferencia de pago sigue abierta tras la entrega', () {
    final delivered = {
      ...invoice,
      'status': 'entregado',
      'proveedor_pago_confirmado_at': '2026-01-01T10:00:00Z',
      'pago_estado_revision': 'aprobado'
    };
    expect(
        step(admin, {...delivered, 'incidencia_entrega_fallida_abierta': true})
            .destination,
        OrderDestination.closing);
    expect(
        step(admin, {
          ...delivered,
          'proveedor_pago_revision_estado': 'diferencia'
        }).destination,
        OrderDestination.purchase);
    expect(step(supplier, delivered).destination, OrderDestination.purchase);
    expect(
        step(admin,
            {...delivered, 'proveedor_pago_revision_estado': 'recibido'}).owner,
        isNull);
  });
  test('Sin mezcla de proveedores ni acciones en cancelados', () {
    final cancelled = line({'status': 'rechazado', ...proposal});
    expect(OrderNextStep.forGroup([cancelled], admin), isNull);
    expect(OrderNextStep.forGroup([cancelled, line()], admin)!.owner, admin);
    expect(
        OrderNextStep.forGroup([
          line(),
          line({'importador_id': 'B'})
        ], store),
        isNull);
  });
  testWidgets('La reserva resume las cantidades vigentes, incluso en móvil',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 320,
                child: SingleChildScrollView(
                    child: ImporterOrderReservationSection(lines: [
                  line(proposal),
                  line({...proposal, 'id': 'other', 'cantidad': 2}),
                  line({...proposal, 'id': 'cancel', 'status': 'rechazado'})
                ]))))));
    expect(find.textContaining('17 unidades de 2 partidas'), findsOneWidget);
    expect(find.text('Aceptar reserva'), findsOneWidget);
    await tester.tap(find.text('Comprobar cantidades'));
    await tester.pumpAndSettle();
    expect(find.text('15 uds.'), findsOneWidget);
    expect(find.text('2 uds.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Solo la parte responsable tiene acceso directo', (tester) async {
    var count = 0;
    for (final role in [supplier, admin]) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SizedBox(
                  width: 300,
                  child: OrderNextStepCard(
                      viewer: role,
                      step: step(role),
                      onOpen: () => count++)))));
      await tester.tap(find.byType(OrderNextStepCard));
      expect(count, role == admin ? 1 : 0);
    }
  });
}
