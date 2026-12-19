import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_expandable_order_card.dart';
import 'package:motolink_pro_app/features/orders/shared/order_card_direct_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_thread.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _mediatedLine({
  String id = 'fc52c320-81a1-4ed5-bac5-96e230baaf47',
  String status = TransactionRequestStatus.enPreparacion,
}) {
  return TransactionRequestModel(
    id: id,
    aliadoId: 'aliado-1',
    productId: 'prod-1',
    ownerId: 'imp-1',
    status: status,
    cantidad: 4,
    precioUnitarioProveedor: 25,
    precioUnitarioAliado: 30,
    precioTotal: 100,
    precioBaseAliadoTotal: 120,
    productName: 'Kit de arrastre 428',
    productSku: 'KIT-428',
    aliadoBusinessName: 'Taller Moto Ruices C.A.',
    aliadoEstado: 'Miranda',
    aliadoCiudad: 'Caracas',
    aliadoDireccion: 'Av. Francisco de Miranda, Los Ruices, Local 14',
    destinoEntregaTexto: 'Av. Francisco de Miranda, Los Ruices, Local 14',
    ownerBusinessName: 'Repuestos Delta Caracas C.A.',
    ownerEstado: 'Distrito Capital',
    ownerCiudad: 'Caracas',
    pickupLabel: 'Almacén Principal Delta',
    pickupDireccion: 'Zona Industrial Boleíta Sur, Galpón 3',
    pickupCiudad: 'Caracas',
    pickupEstado: 'Distrito Capital',
    carrierCompanyNameSnapshot: 'Envíos Express B2B',
    transporteAsignacionNota: 'Retiro programado 2:00 PM',
    facturaB2bStoragePath: 'factura_b2b/$id/fact.pdf',
    facturaB2bLiberadaAt: DateTime.utc(2026, 12, 15),
    proveedorPagoCondicion: 'despues_de_entrega',
    reservaConfirmadaAt: DateTime.utc(2026, 12, 15),
  );
}

TransactionRequestModel _historicalLine() {
  return TransactionRequestModel(
    id: 'f396f7d7-678f-421c-8c48-1ea917094789',
    aliadoId: 'aliado-1',
    productId: 'prod-hist',
    ownerId: 'imp-1',
    status: TransactionRequestStatus.entregado,
    cantidad: 2,
    precioUnitarioProveedor: 15,
    precioUnitarioAliado: 18,
    precioTotal: 30,
    precioBaseAliadoTotal: 36,
    productName: 'Bujía Iridium',
    facturaB2bLiberadaAt: DateTime.utc(2026, 12, 9),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'fixture',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
  });

  tearDownAll(() => Supabase.instance.dispose());

  test('distinguishes mediated orders from historical pre-mediation records',
      () {
    final mediated = _mediatedLine();
    final historical = _historicalLine();
    final brandNew = TransactionRequestModel(
      id: 'new-order-1',
      aliadoId: 'aliado-1',
      productId: 'prod-new',
      ownerId: 'imp-1',
      status: TransactionRequestStatus.pendiente,
      cantidad: 1,
      precioUnitarioProveedor: 10,
      precioUnitarioAliado: 12,
      precioTotal: 10,
      precioBaseAliadoTotal: 12,
    );

    expect(mediated.esPedidoIntermediado, isTrue);
    expect(mediated.esPedidoHistoricoPreMediacion, isFalse);

    expect(brandNew.esPedidoIntermediado, isTrue);
    expect(brandNew.esPedidoHistoricoPreMediacion, isFalse);

    expect(historical.esPedidoHistoricoPreMediacion, isTrue);
    expect(historical.esPedidoIntermediado, isFalse);
  });

  test(
      'counterparty projection masks retailer from importer while keeping Aliado and Admin views',
      () {
    final line = _mediatedLine();

    final importerEntry =
        OrderListEntry([line], viewerRole: AppHomeRole.importador);
    expect(importerEntry.partyColumnLabel, 'Contraparte');
    expect(importerEntry.provider, 'B2B Conecta');
    expect(importerEntry.provider, isNot(contains('Taller Moto Ruices')));

    final aliadoParties = orderCardRelatedParties(
      lines: [line],
      viewerRole: AppHomeRole.aliado,
    );
    expect(aliadoParties.single.displayName, 'Almacén Distrito Capital');
    expect(
        aliadoParties.single.displayName, isNot(contains('Repuestos Delta')));

    final adminParties = orderCardRelatedParties(
      lines: [line],
      viewerRole: AppHomeRole.administrador,
    );
    expect(adminParties.map((p) => p.displayName), [
      'Taller Moto Ruices C.A.',
      'Repuestos Delta Caracas C.A.',
    ]);
  });

  test('order chat thread hides retailer name from importer', () {
    final line = _mediatedLine();
    final threads = orderChatThreadsFromOrders(
      [line],
      role: AppHomeRole.importador,
    );
    expect(threads, hasLength(1));
    expect(threads.single.counterpartName, 'B2B Conecta');
    expect(threads.single.aliadoName, isNull);
  });

  testWidgets(
      'ImporterExpandableOrderCard hides retailer name and final address in Web and Mobile',
      (tester) async {
    final line = _mediatedLine();

    for (final mobile in [false, true]) {
      tester.view.physicalSize =
          mobile ? const Size(390, 844) : const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [B2BThemeExtension.light]),
          home: Scaffold(
            body: mobile
                ? ImporterExpandableOrderCard(
                    request: line,
                    workspaceDetail: true,
                    mobileLayout: true,
                    expanded: true,
                    onToggle: () {},
                    statusLabel: 'En preparación',
                    nextStatus: null,
                    nextActionLabel: null,
                    onAdvance: null,
                  )
                : SingleChildScrollView(
                    child: ImporterExpandableOrderCard(
                      request: line,
                      workspaceDetail: true,
                      mobileLayout: false,
                      expanded: true,
                      onToggle: () {},
                      statusLabel: 'En preparación',
                      nextStatus: null,
                      nextActionLabel: null,
                      onAdvance: null,
                    ),
                  ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Must NOT leak retailer business name or final delivery address
      expect(find.textContaining('Taller Moto Ruices'), findsNothing);
      expect(find.textContaining('Francisco de Miranda'), findsNothing);
      expect(find.textContaining('Los Ruices'), findsNothing);

      // Must show B2B Conecta counterparty and authorized pickup logistics
      expect(find.textContaining('B2B Conecta'), findsWidgets);
      if (!mobile) {
        await tester.tap(find.text('Retiro').hitTestable());
        await tester.pumpAndSettle();
      } else {
        expect(find.text('Retiro y despacho'), findsOneWidget);
      }
      expect(find.textContaining('Almacén Principal Delta'), findsOneWidget);
      expect(find.textContaining('Envíos Express B2B'), findsOneWidget);
    }
  });
}
