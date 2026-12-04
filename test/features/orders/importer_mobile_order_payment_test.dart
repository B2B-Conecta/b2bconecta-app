import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_mobile_order_payment_screen.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_payment_status.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

TransactionRequestModel _order(
  String id, {
  String state = 'pendiente',
  String owner = 'supplier',
  bool invoice = true,
  bool cash = false,
  bool freight = false,
  String? proof,
}) =>
    TransactionRequestModel.fromJson({
      'id': id,
      'aliado_id': 'buyer',
      'importador_id': owner,
      'product_id': 'product-$id',
      'checkout_group_id': 'sample-checkout',
      'status': 'en_preparacion',
      'cantidad': 5,
      'precio_total_usd': 500,
      'precio_base_aliado_total': 500,
      'metodo_pago_moneda': 'BOLIVARES',
      'total_ref': 500,
      'total_bs': 5000,
      'tasa_bcv_aplicada': 10,
      'discount_rules': {'checkout_pricing_version': 1},
      'aliado': {'business_name': 'Taller Moto Ruices C.A.'},
      if (invoice) ...{
        'proveedor_factura_storage_path': 'buyer/invoice.pdf',
        'proveedor_factura_file_name': 'Factura F-00128.pdf',
      },
      if (freight) ...{
        'carrier_flete_pago_modo_snapshot': 'pago_separado',
        'flete_pago_estado_revision': 'en_revision',
      },
      'pago_metodo': cash ? 'efectivo' : 'pago_movil',
      'pago_estado_revision': state,
      if (state != 'pendiente') ...{
        'comprobante_pago_storage_path': cash ? null : proof ?? 'proof.pdf',
        'pago_declaracion': {
          'reference': '000123',
          'paid_on': '2026-11-20',
          'amount': 4800,
          'currency': 'BS',
        },
      },
      if (state == 'aprobado') 'pago_aprobado_at': '2026-11-21T12:00:00Z',
      if (state == 'rechazado')
        'pago_comprobante_rechazo_nota': 'No se distingue la referencia',
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final writes = <Map<String, dynamic>>[];
  setUpAll(() async {
    dotenv.testLoad(fileInput: '');
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'fixture',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
          detectSessionInUri: false, autoRefreshToken: false),
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/importador_set_pago_revision_estado')) {
          writes.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response('null', 200,
              request: request, headers: {'content-type': 'application/json'});
        }
        final body = {
          'access_token': 'fixture',
          'refresh_token': 'fixture',
          'token_type': 'bearer',
          'expires_in': 3600,
          'user': {
            'id': 'supplier',
            'aud': 'authenticated',
            'app_metadata': {},
            'user_metadata': {},
            'created_at': '2026-11-01T00:00:00Z'
          },
        };
        return http.Response(jsonEncode(body), 200,
            headers: {'content-type': 'application/json'});
      }),
    );
    await Supabase.instance.client.auth.signInWithPassword(
        email: 'supplier@example.test', password: 'fixture');
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(writes.clear);

  Future<void> open(
    WidgetTester tester,
    List<TransactionRequestModel> lines,
    Future<List<TransactionRequestModel>> Function() load,
  ) async {
    tester.view.physicalSize = const Size(320, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: ImporterMobileOrderPaymentScreen(
          initialLines: lines, loadLines: load),
    ));
    await tester.pumpAndSettle();
  }

  test('shortcuts follow actions permitted for these lines', () {
    expect(importerPaymentShortcut([_order('one', invoice: false)]),
        'Adjuntar factura');
    expect(importerPaymentShortcut([_order('one', state: 'en_revision')]),
        'Revisar comprobante');
    expect(
        importerPaymentShortcut(
            [_order('one', state: 'en_revision', cash: true)]),
        'Revisar pago en efectivo');
    expect(importerPaymentShortcut([_order('one', state: 'aprobado')]), isNull);
    expect(
        importerPaymentShortcut([
          _order('one', state: 'en_revision', proof: 'first'),
          _order('two', state: 'en_revision', proof: 'second')
        ]),
        isNull);
  });

  test('invoice and proof priority follow the supplier payment state', () {
    final cases = {
      ImporterOrderPaymentStatus.invoicePending: [_order('one', invoice: false)],
      ImporterOrderPaymentStatus.paymentPending: [_order('one')],
      ImporterOrderPaymentStatus.inReview: [_order('one', state: 'en_revision')],
      ImporterOrderPaymentStatus.confirmed: [_order('one', state: 'aprobado')],
      ImporterOrderPaymentStatus.rejected: [_order('one', state: 'rechazado')],
      ImporterOrderPaymentStatus.mixed: [
        _order('one', state: 'aprobado'),
        _order('two', state: 'en_revision'),
      ],
    };
    for (final entry in cases.entries) {
      final status = ImporterOrderPaymentStatus.of(entry.value);
      expect(status, entry.key);
      expect(
        status.reviewFirst,
        entry.key != ImporterOrderPaymentStatus.invoicePending &&
            entry.key != ImporterOrderPaymentStatus.paymentPending,
      );
    }
  });

  testWidgets('review compares amounts and refreshes just the supplier order',
      (tester) async {
    final initial = [
      _order('one', state: 'en_revision', freight: true),
      _order('two', state: 'en_revision', freight: true),
    ];
    await open(
        tester,
        initial,
        () async => [
              _order('other', owner: 'other-supplier', state: 'en_revision'),
              for (final line in initial)
                _order(line.id,
                    state: writes.isEmpty ? 'en_revision' : 'aprobado',
                    freight: true),
            ]);
    expect(find.text('Pago por revisar'), findsOneWidget);
    expect(find.textContaining('Bs 10.000,00', findRichText: true),
        findsOneWidget);
    expect(
        find.textContaining('Bs 4.800,00', findRichText: true), findsOneWidget);
    expect(find.textContaining('El monto declarado difiere'), findsOneWidget);
    final approve = find.text('Confirmar pago recibido');
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(find.textContaining('Error:'), findsNothing);
    expect(writes.map((call) => call['p_request_id']), ['one', 'two']);
    expect(
        writes.every((call) => call['p_nuevo_estado'] == 'aprobado'), isTrue);
    await tester.drag(find.byType(ListView), const Offset(0, 620));
    await tester.pumpAndSettle();
    expect(find.text('Pago confirmado'), findsOneWidget);
    expect(find.textContaining('Confirmado el'), findsOneWidget);
    expect(approve, findsNothing);
    await tester.scrollUntilVisible(
        find.text('Pago del flete en revisión'), 260);
    expect(find.text('Flete · pago al transportista'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects with a reason and shows the recorded state',
      (tester) async {
    final initial = [_order('one', state: 'en_revision')];
    await open(
        tester,
        initial,
        () async =>
            writes.isEmpty ? initial : [_order('one', state: 'rechazado')]);
    final reject = find.text('Rechazar comprobante');
    await tester.ensureVisible(reject);
    await tester.tap(reject);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField), 'No se distingue la referencia');
    await tester.tap(find.text('Rechazar'));
    await tester.pumpAndSettle();
    expect(writes.single['p_rechazo_nota'], 'No se distingue la referencia');
    expect(find.text('Comprobante rechazado'), findsOneWidget);
    expect(
        find.textContaining('No se distingue la referencia',
            findRichText: true),
        findsOneWidget);
  });

  testWidgets(
      'cash has a distinct approval label and an unavailable order blocks actions',
      (tester) async {
    final initial = [_order('one', state: 'en_revision', cash: true)];
    var available = false;
    await open(tester, initial, () async => available ? initial : []);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.text('Confirmar efectivo recibido'), findsNothing);
    available = true;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmar efectivo recibido'), findsOneWidget);
    expect(find.text('Ver comprobante'), findsNothing);
    expect(writes, isEmpty);
  });
}
