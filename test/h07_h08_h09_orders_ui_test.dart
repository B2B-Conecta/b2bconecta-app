import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_mobile_order_detail.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_ops_pipeline.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_tracking.dart';
import 'package:motolink_pro_app/features/orders/admin/orders_data_table.dart';
import 'package:motolink_pro_app/features/orders/shared/order_detail_layout.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_row.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

ThemeData _themed(Brightness brightness) {
  return ThemeData(
    brightness: brightness,
    useMaterial3: true,
    extensions: [
      brightness == Brightness.dark
          ? B2BThemeExtension.dark
          : B2BThemeExtension.light,
    ],
  );
}

TransactionRequestModel _line({
  required String id,
  String checkoutGroupId = '50cf4f12-9b8a-4f00-bf76-8a24a11822d4',
  String status = TransactionRequestStatus.pendiente,
  String productName = 'Filtro de aceite',
  DateTime? createdAt,
  DateTime? atEntregado,
}) {
  return TransactionRequestModel(
    id: id,
    aliadoId: 'aliado-1',
    productId: 'prod-$id',
    ownerId: 'imp-delta',
    status: status,
    cantidad: 1,
    precioUnitarioProveedor: 10,
    precioUnitarioAliado: 12,
    precioTotal: 12,
    precioBaseAliadoTotal: 12,
    checkoutGroupId: checkoutGroupId,
    productName: productName,
    productSku: 'SKU-$id',
    ownerBusinessName: 'Repuestos Delta Caracas C.A.',
    ownerEstado: 'Miranda',
    aliadoBusinessName: 'Taller Moto Ruices C.A.',
    createdAt: createdAt ?? DateTime(2026, 12, 15, 10, 0),
    updatedAt: atEntregado ?? DateTime(2026, 12, 15, 10, 0),
    atEntregado: atEntregado,
  );
}

List<TransactionRequestModel> _discrepantOrder50cf4f12() => [
      _line(
        id: '5e7f4cba',
        productName: 'Bujía NGK',
        status: TransactionRequestStatus.pendiente,
        createdAt: DateTime(2026, 12, 15, 9, 30),
      ),
      _line(
        id: 'be879da1',
        productName: 'Pastillas freno',
        status: TransactionRequestStatus.pendiente,
        createdAt: DateTime(2026, 12, 15, 9, 31),
      ),
      _line(
        id: 'fc52c320',
        productName: 'Filtro aceite',
        status: TransactionRequestStatus.entregado,
        createdAt: DateTime(2026, 12, 15, 9, 32),
        atEntregado: DateTime(2026, 12, 16, 14, 0),
      ),
    ];

List<TransactionRequestModel> _closedOrderWithDifferentClosingDate() => [
      _line(
        id: 'closed-1',
        checkoutGroupId: 'aa11bb22-0000-4000-8000-000000000001',
        status: TransactionRequestStatus.entregado,
        createdAt: DateTime(2026, 12, 15, 8, 0),
        atEntregado: DateTime(2026, 12, 16, 18, 0),
      ),
    ];

void main() {
  tearDown(() {
    debugOverrideIsWebOrderList = null;
  });

  group('H-07: Las 5 etapas del flujo de intermediación son legibles sin recorte a 1280×820',
      () {
    for (final brightness in Brightness.values) {
      testWidgets(
          'Admin Web 1280×820 con sidebar expandido (${brightness.name}): «5 Cierre» y todas las etapas caben dentro del contenedor sin recorte',
          (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final lines = _discrepantOrder50cf4f12();
        const containerKey = ValueKey('pipeline-section');

        await tester.pumpWidget(
          MaterialApp(
            theme: _themed(brightness),
            home: Scaffold(
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Sidebar expandido de 250 px como en Admin Web.
                  const SizedBox(width: 250),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: OrderDetailColumns(
                        primary: [
                          Container(
                            key: containerKey,
                            padding: const EdgeInsets.all(16),
                            child: AdminOrderOpsPipeline(
                              lines: lines,
                              showIntro: true,
                            ),
                          ),
                        ],
                        secondary: const [SizedBox(height: 100)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final hostRect = tester.getRect(find.byKey(containerKey));
        for (final label in [
          'Reserva y vencimiento',
          'Compra al mayorista',
          'Transporte',
          'Venta al minorista',
          'Cierre',
        ]) {
          final finder = find.text(label);
          expect(finder, findsAtLeastNWidgets(1));
          final rect = tester.getRect(finder.first);
          expect(
            rect.left,
            greaterThanOrEqualTo(hostRect.left),
            reason: '$label no debe salirse por la izquierda',
          );
          expect(
            rect.right,
            lessThanOrEqualTo(hostRect.right),
            reason: '$label no debe recortarse por la derecha en 1280×820',
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('H-08: Fecha original del pedido una sola vez en Web (ancho y compacto) conservando nativo iOS/Android',
      () {
    for (final windowWidth in [768.0, 900.0, 1018.0, 1280.0]) {
      testWidgets(
          'Admin Web ($windowWidth px con sidebar expandido 250 px): muestra fecha original exactamente una vez',
          (tester) async {
        tester.view.physicalSize = Size(windowWidth, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final lines = _closedOrderWithDifferentClosingDate();

        await tester.pumpWidget(
          MaterialApp(
            theme: _themed(Brightness.light),
            home: Scaffold(
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(width: 250),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: OrdersDataTable(
                        groups: [lines],
                        onOpen: (_) {},
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Fecha original (15/12/2026) visible una sola vez; nunca fecha de cierre (16/12/2026).
        expect(find.text('15/12/2026'), findsOneWidget);
        expect(find.text('16/12/2026'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    for (final role in [AppHomeRole.aliado, AppHomeRole.importador]) {
      for (final table in [true, false]) {
        testWidgets(
            'Web ${role.name} (table=$table): muestra fecha original una sola vez',
            (tester) async {
          tester.view.physicalSize = Size(table ? 1280 : 880, 820);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final entry = OrderListEntry(
            _closedOrderWithDifferentClosingDate(),
            viewerRole: role,
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: _themed(Brightness.light),
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: OrderListRow(
                    entry: entry,
                    table: table,
                    retailerCard: false,
                    selected: false,
                    onOpen: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('15/12/2026'), findsOneWidget);
          expect(find.text('16/12/2026'), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets(
        'Web con ancho móvil (390 px, isWeb=true) vs móvil nativo iOS/Android (390 px, isWeb=false)',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final closedLines = _closedOrderWithDifferentClosingDate();
      final adminEntry =
          OrderListEntry(closedLines, viewerRole: AppHomeRole.administrador);
      final aliadoEntry =
          OrderListEntry(closedLines, viewerRole: AppHomeRole.aliado);

      // 1. Web con ancho móvil: fecha original (15/12/2026) una sola vez.
      debugOverrideIsWebOrderList = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: _themed(Brightness.light),
          home: Scaffold(
            body: Column(
              children: [
                AdminMobileOrderSummary(entry: adminEntry, onOpen: () {}),
                OrderListRow(
                  entry: aliadoEntry,
                  table: false,
                  retailerCard: true,
                  selected: false,
                  onOpen: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('15/12/2026'), findsNWidgets(2));
      expect(find.text('16 dic'), findsNothing);

      // 2. Nativo iOS/Android: conserva compactDate ('16 dic').
      debugOverrideIsWebOrderList = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: _themed(Brightness.light),
          home: Scaffold(
            body: Column(
              children: [
                AdminMobileOrderSummary(entry: adminEntry, onOpen: () {}),
                OrderListRow(
                  entry: aliadoEntry,
                  table: false,
                  retailerCard: true,
                  selected: false,
                  onOpen: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('16 dic'), findsNWidgets(2));
      expect(find.text('15/12/2026'), findsNothing);
    });
  });

  group('H-09: Único aviso «Seguimiento por revisar» en Admin Web y Móvil con motivo y acceso al detalle',
      () {
    for (final brightness in Brightness.values) {
      testWidgets(
          'Admin Web (${brightness.name}): muestra un único «Seguimiento por revisar», motivo y desglose por partida',
          (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final lines = _discrepantOrder50cf4f12();

        await tester.pumpWidget(
          MaterialApp(
            theme: _themed(brightness),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: AdminOrderTracking(lines: lines, mobile: false),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Seguimiento por revisar'), findsOneWidget);
        expect(
          find.textContaining('etapas distintas (1/3 entregadas)'),
          findsOneWidget,
        );
        expect(find.text('Partidas de este proveedor'), findsNothing);
        expect(find.text('Partidas del pedido'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
        'Admin Móvil: único «Seguimiento por revisar» antes y después de abrir el historial',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final lines = _discrepantOrder50cf4f12();

      await tester.pumpWidget(
        MaterialApp(
          theme: _themed(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: AdminOrderTracking(lines: lines, mobile: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Antes de desplegar: exactamente 1 aviso + motivo + acceso directo al historial.
      expect(find.textContaining('Seguimiento por revisar'), findsOneWidget);
      expect(
        find.textContaining('etapas distintas (1/3 entregadas)'),
        findsOneWidget,
      );
      expect(find.text('Ver historial del envío'), findsOneWidget);

      // Pulsar «Ver historial del envío» abre el historial sin duplicar el aviso ni listar partidas redundantes.
      await tester.tap(find.text('Ver historial del envío'));
      await tester.pumpAndSettle();

      expect(find.text('Ocultar historial del envío'), findsOneWidget);
      expect(find.text('Partidas de este proveedor'), findsNothing);
      expect(find.textContaining('Seguimiento por revisar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
