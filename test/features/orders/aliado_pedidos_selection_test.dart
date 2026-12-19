import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_expandable_order_card.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_pedidos_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _checkout = 'f7a0dbcb-1111-4444-8888-000000000010';
const _closed = 'entregado-a';

Map<String, Object> _line(String id, String name, String status, String date) =>
    {
      'id': id,
      'checkout_group_id': status == 'entregado'
          ? _checkout
          : 'f7a0dbcb-2222-4444-8888-000000000020',
      'aliado_id': 'buyer',
      'importador_id': id,
      'product_id': 'part-$id',
      'products': {'name': name},
      'importador': {'business_name': 'Proveedor $id'},
      'status': status,
      'created_at': date,
      'updated_at': date,
      'cantidad': 5,
      'precio_total_usd': 68.2,
      'precio_unitario_aliado': 13.64,
      'metodo_pago_moneda': 'DIVISAS',
      if (status == 'entregado') ...{
        'at_entregado': date,
        'factura_b2b_storage_path': '$id/factura.pdf',
        'factura_b2b_liberada_at': date,
        'pago_estado_revision': 'pendiente',
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final orders = [
    _line('en-curso', 'Aceite 20W50', 'en_preparacion', '2026-11-20T13:00:00Z'),
    _line(_closed, 'Guaya de croche', 'entregado', '2026-12-02T13:00:00Z'),
    _line('entregado-b', 'Pastillas de freno', 'entregado',
        '2026-12-02T14:00:00Z'),
  ];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'test-only-key',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false, detectSessionInUri: false),
      httpClient: MockClient((request) async {
        final endpoint = request.url.pathSegments.last;
        final payload = switch (endpoint) {
          'token' => {
              'access_token': 'fixture-token',
              'refresh_token': 'fixture-refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': {
                'id': 'buyer',
                'aud': 'authenticated',
                'app_metadata': {},
                'user_metadata': {},
                'created_at': '2026-10-29T00:00:00Z',
              },
            },
          'transaction_requests' => orders,
          'profiles' => [
              {'id': 'buyer', 'role': 'aliado', 'business_name': 'Taller Demo'},
            ],
          _ => const [],
        };
        return http.Response(jsonEncode(payload), 200,
            request: request, headers: {'content-type': 'application/json'});
      }),
    );
    await Supabase.instance.client.auth
        .signInWithPassword(email: 'buyer@example.test', password: 'fixture');
  });
  tearDownAll(() => Supabase.instance.dispose());

  for (final width in [390.0, 1440.0]) {
    testWidgets('abre la tarjeta pulsada de un checkout dividido a $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AliadoPedidosPanel(
            brandedHeaderBuilder:
                width < 768 ? (_, __, ___) => const SizedBox(height: 56) : null,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final activeCard = find.text('Aceite 20W50');
      final closedCard = find.textContaining(
        RegExp('Guaya de croche|Pastillas de freno'),
      );
      expect(activeCard, findsOneWidget);
      expect(closedCard, findsOneWidget);
      expect(find.textContaining('#F7A0DBCB'), findsNWidgets(2));

      await tester.tap(closedCard.hitTestable());
      await tester.pumpAndSettle();
      var detail = tester.widget<AliadoExpandableOrderCard>(
          find.byType(AliadoExpandableOrderCard));
      expect(detail.request.id, isIn([_closed, 'entregado-b']));
      expect(detail.checkoutGroupLines?.map((row) => row.id),
          unorderedEquals([_closed, 'entregado-b']));

      await tester.tap(find.byTooltip('Volver a pedidos'));
      await tester.pumpAndSettle();
      await tester.tap(activeCard.hitTestable());
      await tester.pumpAndSettle();
      detail = tester.widget<AliadoExpandableOrderCard>(
          find.byType(AliadoExpandableOrderCard));
      expect(detail.request.id, 'en-curso');

      MainShellTabController.setPendingNotificationRelatedId('entregado-b');
      MainShellTabController.navigateToPedidosForNotification();
      tester.binding.scheduleFrame();
      await tester.pumpAndSettle();
      expect(MainShellTabController.peekPendingNotificationRelatedId(), isNull);
      detail = tester.widget<AliadoExpandableOrderCard>(
          find.byType(AliadoExpandableOrderCard));
      expect(detail.request.id, _closed);

      MainShellTabController.setPendingNotificationType('morosidad');
      MainShellTabController.setPendingNotificationRelatedId(_checkout);
      MainShellTabController.navigateToPedidosForNotification();
      tester.binding.scheduleFrame();
      await tester.pumpAndSettle();
      expect(MainShellTabController.peekPendingNotificationRelatedId(), isNull);
      detail = tester.widget<AliadoExpandableOrderCard>(
          find.byType(AliadoExpandableOrderCard));
      expect(detail.request.id, _closed);
    });
  }
}
