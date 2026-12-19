import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var currency = 'DIVISAS';
  var hasEntrepreneurBadgeColumn = true;
  final requests = <Uri>[];
  final contactRequests = <http.Request>[];
  const buyerRif = 'J-12345678-9';
  const supplierPhone = '+584120000000';
  final row = <String, dynamic>{
    'id': 'order',
    'aliado_id': 'buyer',
    'importador_id': 'supplier',
    'product_id': 'product',
    'status': 'pendiente',
    'cantidad': 5,
    'precio_total_usd': 240,
    'precio_base_aliado_total': 240,
    'tasa_bcv_aplicada': 10,
    'total_ref': 260,
    'total_bs': 2600,
    'aliado_entrepreneur_badge': true,
    'discount_rules': {'checkout_pricing_version': 1},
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
                  'id': 'buyer',
                  'aud': 'authenticated',
                  'app_metadata': {},
                  'user_metadata': {},
                  'created_at': '2026-10-29T00:00:00Z'
                },
              }),
              200,
              request: request,
              headers: {'content-type': 'application/json'});
        }
        if (request.url.path.endsWith('/rpc/get_profiles_contact')) {
          contactRequests.add(request);
          return http.Response(
            jsonEncode([
              {'id': 'buyer', 'rif': buyerRif},
              {'id': 'supplier', 'phone': supplierPhone},
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        expect(request.url.path, endsWith('/transaction_requests'));
        requests.add(request.url);
        final selected = request.url.queryParameters['select'] ?? '';
        expect(
          selected,
          isNot(matches(RegExp(r'\b(rif|phone|direccion|fiscal_maps_url)\b'))),
        );
        if (!hasEntrepreneurBadgeColumn &&
            selected.contains('aliado_entrepreneur_badge')) {
          return http.Response(
            jsonEncode({
              'code': '42703',
              'message':
                  'column transaction_requests.aliado_entrepreneur_badge '
                      'does not exist',
            }),
            400,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        // Reproduce PostgREST projection: omitted columns are absent from the response.
        final data = {...row, 'metodo_pago_moneda': currency};
        data.removeWhere(
            (key, _) => !RegExp('(^|,)\\s*$key\\s*(,|\$)').hasMatch(selected));
        final single =
            request.headers['accept']?.contains('vnd.pgrst.object') ?? false;
        return http.Response(jsonEncode(single ? data : [data]), 200,
            request: request, headers: {'content-type': 'application/json'});
      }),
    );
    await Supabase.instance.client.auth
        .signInWithPassword(email: 'buyer@example.test', password: 'fixture');
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(() {
    hasEntrepreneurBadgeColumn = true;
    requests.clear();
    contactRequests.clear();
  });

  void expectOrderContact(TransactionRequestModel order,
      {bool buyer = true, bool supplier = true}) {
    expect(jsonDecode(contactRequests.single.body)['p_ids'],
        unorderedEquals([if (buyer) 'buyer', if (supplier) 'supplier']));
    expect(order.aliadoRif, buyer ? buyerRif : isNull);
    expect(order.ownerPhone, supplier ? supplierPhone : isNull);
  }

  for (final columnExists in [true, false]) {
    test('admin report loads with badge column availability $columnExists',
        () async {
      hasEntrepreneurBadgeColumn = columnExists;
      final orders = await OrdersService.fetchTransactionRequestsForAdminReport(
        createdFromLocal: DateTime(2026, 11, 1),
        createdToLocal: DateTime(2026, 11, 30),
        statuses: ['pendiente'],
        ownerId: ' supplier ',
        limit: 25,
      );

      expect(orders.single.aliadoEntrepreneurBadge, columnExists);
      expectOrderContact(orders.single);
      expect(requests, hasLength(columnExists ? 1 : 2));
      final initial = {...requests.first.queryParametersAll}..remove('select');
      final last = {...requests.last.queryParametersAll}..remove('select');
      expect(last, initial);
      expect(
          last['created_at'],
          unorderedEquals([
            'gte.${DateTime(2026, 11, 1).toUtc().toIso8601String()}',
            'lt.${DateTime(2026, 12, 1).toUtc().toIso8601String()}',
          ]));
      expect(last['status'], ['in.("pendiente")']);
      expect(last['importador_id'], ['eq.supplier']);
      expect(last['order'], [startsWith('created_at.desc')]);
      expect(last['limit'], ['25']);
    });
  }

  final loaders = <String, Future<List<TransactionRequestModel>> Function()>{
    'ally history': OrdersService.fetchMyTransactionRequests,
    'ally orders': OrdersService.fetchMyPedidosActivosYCerradosForAliado,
    'supplier active': OrdersService.fetchActiveTransactionRequestsForImporter,
    'supplier unified':
        OrdersService.fetchUnifiedTransactionRequestsForImporter,
    'admin all': OrdersService.fetchTransactionRequestsForAdmin,
    'admin active': OrdersService.fetchActiveTransactionRequestsForAdmin,
    'admin closed': OrdersService.fetchClosedTransactionRequestsForAdmin,
    'admin unified': OrdersService.fetchUnifiedTransactionRequestsForAdmin,
  };
  for (final entry in loaders.entries) {
    for (final mode in ['DIVISAS', 'BOLIVARES']) {
      test('${entry.key} reads frozen currency and amounts for $mode',
          () async {
        currency = mode;
        final order = (await entry.value()).single;
        expectOrderContact(order,
            buyer: !entry.key.startsWith('supplier'),
            supplier: !entry.key.startsWith('ally'));
        expect(order.metodoPagoMoneda, mode);
        expect(order.amountCurrencyLabel, mode == 'DIVISAS' ? 'USD' : 'REF');
        expect(order.tasaBcvAplicada, 10);
        expect(order.totalRef, 260);
        expect(order.totalBs, 2600);
        expect(order.hasAppliedVolumeDiscount, isFalse);
        expect(
            order.metodosPagoPermitidos,
            mode == 'DIVISAS'
                ? contains('zelle_divisas')
                : contains('pago_movil'));
        expect(
            order.metodosPagoPermitidos,
            mode == 'DIVISAS'
                ? isNot(contains('pago_movil'))
                : isNot(contains('zelle_divisas')));
        expect(requests.last.queryParameters['select'],
            contains('metodo_pago_moneda'));
      });
    }
  }
  test('single order lookup uses the same frozen currency projection',
      () async {
    currency = 'DIVISAS';
    final order = (await OrdersService.fetchTransactionRequestById('order'))!;
    expect(order.amountCurrencyLabel, 'USD');
    expectOrderContact(order);
  });
  test(
      'volume label requires an applied discount, including historical snapshots',
      () {
    for (final pct in [0, 5]) {
      final order = TransactionRequestModel.fromJson({
        ...row,
        'discount_rules': {'applied_volume_discount_pct': pct}
      });
      expect(order.hasAppliedVolumeDiscount, pct > 0);
      expect(order.amountCurrencyLabel, 'REF');
    }
  });
}
