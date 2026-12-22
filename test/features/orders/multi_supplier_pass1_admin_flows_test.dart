import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_motolink_anula_pedido_dialog.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_cancel_policy.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

TransactionRequestModel _line({
  required String id,
  required String ownerId,
  required String ownerName,
  required String status,
  bool aliadoSuspended = false,
}) {
  return TransactionRequestModel.fromJson({
    'id': id,
    'checkout_group_id': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
    'aliado_id': 'aliado-1',
    'importador_id': ownerId,
    'importador': {'business_name': ownerName},
    'aliado': {
      'business_name': 'Tienda Test',
      'account_access_status': aliadoSuspended ? 'rejected' : 'active',
    },
    'product_id': 'prod-$id',
    'status': status,
    'cantidad': 2,
    'precio_total_usd': 40.0,
  });
}

Widget _wrap(Widget child) => MaterialApp(
      theme: ThemeData.light().copyWith(
        extensions: const [B2BThemeExtension.light],
      ),
      home: Scaffold(body: child),
    );

void main() {
  group('Pasada 1 — Anulación desde Admin multiproveedor', () {
    test(
        'adminAnulableLinesForScope aísla al almacén elegido e incluye su línea pendiente hermana sin tocar el segundo almacén',
        () {
      final group = [
        _line(
          id: 'a-prog',
          ownerId: 'prov-a',
          ownerName: 'Almacén A',
          status: TransactionRequestStatus.enPreparacion,
        ),
        _line(
          id: 'a-pend',
          ownerId: 'prov-a',
          ownerName: 'Almacén A',
          status: TransactionRequestStatus.pendiente,
        ),
        _line(
          id: 'b-prog',
          ownerId: 'prov-b',
          ownerName: 'Almacén B',
          status: TransactionRequestStatus.enPreparacion,
        ),
      ];

      final suppliers = adminAnulableSuppliersForGroup(group);
      expect(suppliers, {'prov-a': 'Almacén A', 'prov-b': 'Almacén B'});

      final onlyA = adminAnulableLinesForScope(group, supplierId: 'prov-a');
      expect(onlyA.map((e) => e.id).toList(), ['a-prog', 'a-pend']);

      final full = adminAnulableLinesForScope(group, supplierId: null);
      expect(full.map((e) => e.id).toList(), ['a-prog', 'a-pend', 'b-prog']);

      final summaryA = adminCancelScopeSummary(
        eligibleSuppliers: suppliers,
        selectedSupplierId: 'prov-a',
        totalProvidersCount: 2,
      );
      expect(summaryA.rpcScope, 'provider');
      expect(summaryA.badge, contains('solo almacén Almacén A'));
      expect(summaryA.confirmLabel, 'Anular solo este almacén');

      final summaryAll = adminCancelScopeSummary(
        eligibleSuppliers: suppliers,
        selectedSupplierId: null,
        totalProvidersCount: 2,
      );
      expect(summaryAll.rpcScope, 'checkout');
      expect(summaryAll.badge, contains('todo el pedido'));
      expect(summaryAll.confirmLabel, 'Anular todo el pedido');
    });

    testWidgets(
        'diálogo multiproveedor preselecciona el almacén enfocado y exige confirmación explícita para todo el pedido',
        (tester) async {
      ({String motivo, String? supplierId})? result;
      const suppliers = {'prov-a': 'Almacén A', 'prov-b': 'Almacén B'};

      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showAdminMotolinkAnulaPedidoDialog(
                  context,
                  suppliers: suppliers,
                  initialSupplierId: 'prov-b',
                  scopeBadgeBuilder: (id) => adminCancelScopeSummary(
                    eligibleSuppliers: suppliers,
                    selectedSupplierId: id,
                    totalProvidersCount: 2,
                  ).badge,
                  descriptionBuilder: (id) => adminCancelScopeSummary(
                    eligibleSuppliers: suppliers,
                    selectedSupplierId: id,
                    totalProvidersCount: 2,
                  ).detail,
                  confirmLabelBuilder: (id) => adminCancelScopeSummary(
                    eligibleSuppliers: suppliers,
                    selectedSupplierId: id,
                    totalProvidersCount: 2,
                  ).confirmLabel,
                  description: '',
                );
              },
              child: const Text('Abrir diálogo'),
            ),
          ),
        ),
      );

      // 1) Abrir con foco en Almacén B -> por defecto solo Almacén B.
      await tester.tap(find.text('Abrir diálogo'));
      await tester.pumpAndSettle();

      expect(find.text('Alcance: solo almacén Almacén B'), findsOneWidget);
      expect(find.text('Anular solo este almacén'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Falta de stock');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anular solo este almacén'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.supplierId, 'prov-b');
      expect(result!.motivo, 'Falta de stock');

      // 2) Reabrir y seleccionar explícitamente todo el pedido -> exige casilla de confirmación.
      result = null;
      await tester.tap(find.text('Abrir diálogo'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todo el pedido (2 almacenes elegibles)').last);
      await tester.pumpAndSettle();

      expect(find.text('Alcance: todo el pedido (2 almacenes)'), findsOneWidget);
      expect(find.text('Anular todo el pedido'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Solicitud expresa');
      await tester.pumpAndSettle();

      // Sin marcar la casilla explícita, el botón sigue deshabilitado.
      final disabledBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Anular todo el pedido'),
      );
      expect(disabledBtn.onPressed, isNull);

      // Al marcar la casilla, se habilita y devuelve supplierId == null (scope checkout).
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anular todo el pedido'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.supplierId, isNull);
      expect(result!.motivo, 'Solicitud expresa');
    });
  });
}
