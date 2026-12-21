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
  bool b2bPaid = false,
  String orderStatus = 'en_preparacion',
  String? reservationStatus,
}) =>
    TransactionRequestModel.fromJson({
      'id': id,
      'aliado_id': 'buyer',
      'importador_id': owner,
      'product_id': 'product-$id',
      'checkout_group_id': 'sample-checkout',
      'status': orderStatus,
      'cantidad': 5,
      'precio_total_usd': 500,
      'precio_base_aliado_total': 500,
      'metodo_pago_moneda': 'BOLIVARES',
      'total_ref': 500,
      'total_bs': 5000,
      'tasa_bcv_aplicada': 10,
      'discount_rules': {'checkout_pricing_version': 1},
      if (reservationStatus != null) ...{
        'reserva_propuesta_estado': reservationStatus,
        'reserva_vence_at': DateTime.now()
            .toUtc()
            .add(const Duration(days: 1))
            .toIso8601String(),
      },
      'aliado': {'business_name': 'Taller Moto Ruices C.A.'},
      if (invoice) ...{
        'proveedor_factura_storage_path': 'buyer/invoice.pdf',
        'proveedor_factura_file_name': 'Factura F-00128.pdf',
      },
      if (freight) ...{
        'carrier_flete_pago_modo_snapshot': 'pago_separado',
        'flete_pago_estado_revision': 'en_revision',
      },
      if (state != 'pendiente')
        'proveedor_pago_confirmado_at': '2026-11-20T12:00:00Z',
      'proveedor_pago_revision_estado': switch (state) {
        'aprobado' => 'recibido',
        'rechazado' => 'rechazado',
        _ => 'pendiente',
      },
      if (state != 'pendiente') ...{
        'proveedor_pago_comprobante_storage_path':
            cash ? null : proof ?? 'proof.pdf',
        'proveedor_pago_referencia': '000123',
        'proveedor_pago_submission_id': 'submission-$id',
      },
      if (state == 'aprobado')
        'proveedor_pago_revision_at': '2026-11-21T12:00:00Z',
      if (state == 'rechazado')
        'proveedor_pago_revision_nota': 'No se distingue la referencia',
      if (b2bPaid) 'proveedor_pago_confirmado_at': '2026-11-21T12:00:00Z',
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
        if (request.url.path.endsWith('/importador_responde_pago_b2b')) {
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
    final unreserved = _order('one', invoice: false);
    final accepted = _order('one', invoice: false, reservationStatus: 'aceptada');
    final pending = _order('two', invoice: false, reservationStatus: 'pendiente');
    expect(importerPaymentShortcut([unreserved]), isNull);
    expect(importerPaymentShortcut([accepted, pending]), isNull);
    expect(importerPaymentShortcut([accepted]), 'Adjuntar factura');
    expect(importerPaymentShortcut([_order('one')]), 'Factura y pago');
    expect(
      importerPaymentShortcut([_order('one', b2bPaid: true)]),
      'Ver pago de B2B',
    );
    expect(
      importerPaymentShortcut([
        accepted,
        _order('two', invoice: false, reservationStatus: 'aceptada'),
      ]),
      'Adjuntar factura',
    );
  });

  test('invoice and proof priority follow the supplier payment state', () {
    final cases = {
      ImporterOrderPaymentStatus.invoicePending: [
        _order('one', invoice: false),
      ],
      ImporterOrderPaymentStatus.paymentPending: [_order('one')],
      ImporterOrderPaymentStatus.confirmed: [_order('one', b2bPaid: true)],
      ImporterOrderPaymentStatus.cancelled: [
        _order('one', orderStatus: 'rechazado', invoice: false),
      ],
      ImporterOrderPaymentStatus.mixed: [
        _order('one', b2bPaid: true),
        _order('two'),
      ],
    };
    for (final entry in cases.entries) {
      expect(ImporterOrderPaymentStatus.of(entry.value), entry.key);
    }
  });

  testWidgets(
      'review confirms the current B2B payment for the selected supplier',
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
    expect(find.text('Comprobante B2B pendiente de tu confirmación'),
        findsOneWidget);
    final approve = find.text('Confirmar recepción del pago');
    await tester.scrollUntilVisible(approve.hitTestable(), 220);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(find.textContaining('Error:'), findsNothing);
    expect(writes.single['p_request_id'], 'one');
    expect(writes.single['p_submission_id'], 'submission-one');
    expect(writes.single['p_decision'], 'confirmado');
    await tester.drag(find.byType(ListView), const Offset(0, 620));
    await tester.pumpAndSettle();
    expect(find.text('Pago de B2B confirmado · cerrado'), findsOneWidget);
    expect(approve, findsNothing);
    expect(find.text('Flete · pago al transportista'), findsNothing);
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
    await tester.scrollUntilVisible(reject.hitTestable(), 220);
    await tester.tap(reject);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField), 'No se distingue la referencia');
    final confirmReject = find.text('Confirmar rechazo');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(confirmReject.hitTestable(), 90,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first);
    await tester.tap(confirmReject);
    await tester.pumpAndSettle();
    expect(writes.single['p_motivo'], 'No se distingue la referencia');
    expect(writes.single['p_decision'], 'rechazado');
    expect(
        find.textContaining('No se distingue la referencia',
            findRichText: true),
        findsOneWidget);
  });

  testWidgets(
      'an unavailable order blocks actions until the supplier can refresh',
      (tester) async {
    final initial = [_order('one', state: 'en_revision', cash: true)];
    var available = false;
    await open(tester, initial, () async => available ? initial : []);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.text('Confirmar recepción del pago'), findsNothing);
    available = true;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.text('Confirmar recepción del pago'), 220);
    expect(find.text('Confirmar recepción del pago'), findsOneWidget);
    expect(find.text('Ver comprobante de pago'), findsNothing);
    expect(writes, isEmpty);
  });
}
