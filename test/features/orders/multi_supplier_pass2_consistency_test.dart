import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/orders/aliado/mobile_cancel_order_screen.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_thread.dart';
import 'package:motolink_pro_app/features/orders/shared/order_motolink_thread_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_message_audience.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/payments/payments_service.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _line({
  required String id,
  required String ownerId,
  String checkoutGroupId = 'cg-pass2-001',
  String aliadoId = 'aliado-1',
  String status = TransactionRequestStatus.enPreparacion,
  String? productName,
  String? ownerBusinessName,
  String? ownerEstado,
  String? qtyAdjustmentStatus,
  String? proveedorFacturaStoragePath,
  String? facturaB2bStoragePath,
  DateTime? facturaB2bLiberadaAt,
}) {
  return TransactionRequestModel(
    id: id,
    aliadoId: aliadoId,
    productId: 'prod-$id',
    ownerId: ownerId,
    checkoutGroupId: checkoutGroupId,
    status: status,
    cantidad: 2,
    precioUnitarioProveedor: 20,
    precioUnitarioAliado: 25,
    precioTotal: 50,
    precioBaseAliadoTotal: 50,
    productName: productName ?? 'Repuesto $id',
    ownerBusinessName: ownerBusinessName ?? 'Importadora $ownerId C.A.',
    ownerEstado: ownerEstado ?? 'Caracas',
    aliadoBusinessName: 'Taller Minorista C.A.',
    qtyAdjustmentStatus: qtyAdjustmentStatus,
    proveedorFacturaStoragePath: proveedorFacturaStoragePath,
    facturaB2bStoragePath: facturaB2bStoragePath,
    facturaB2bLiberadaAt: facturaB2bLiberadaAt,
  );
}

void main() {
  group('Pass 2 · Pago atómico sin borrar comprobante anterior ante fallo', () {
    test(
        'al fallar la RPC atómica conserva el comprobante anterior y solo limpia el nuevo',
        () async {
      final events = <String>[];
      final removed = <List<String>>[];

      await expectLater(
        PaymentsService.runAtomicPaymentProofRegistration(
          newPath: 'req-a1/new_proof.jpg',
          previousPaths: const ['req-a1/old_proof.jpg'],
          uploadNew: () async => events.add('upload:new'),
          commitRpc: () async {
            events.add('rpc:fail');
            throw StateError('RPC failure simulated');
          },
          removeStoragePaths: (paths) async {
            events.add('remove:${paths.join(",")}');
            removed.add(paths);
          },
        ),
        throwsStateError,
      );

      expect(events, ['upload:new', 'rpc:fail', 'remove:req-a1/new_proof.jpg']);
      expect(removed, [
        ['req-a1/new_proof.jpg'],
      ]);
      expect(
        removed.expand((e) => e),
        isNot(contains('req-a1/old_proof.jpg')),
      );
    });

    test(
        'al confirmar la RPC atómica elimina los comprobantes previos solo después del commit',
        () async {
      final events = <String>[];

      await PaymentsService.runAtomicPaymentProofRegistration(
        newPath: 'req-a1/new_proof.jpg',
        previousPaths: const [
          'req-a1/old_proof_1.jpg',
          'req-a1/old_proof_2.jpg',
          'req-a1/new_proof.jpg',
        ],
        uploadNew: () async => events.add('upload:new'),
        commitRpc: () async => events.add('rpc:ok'),
        removeStoragePaths: (paths) async =>
            events.add('remove:${paths.join(",")}'),
      );

      expect(events, [
        'upload:new',
        'rpc:ok',
        'remove:req-a1/old_proof_1.jpg,req-a1/old_proof_2.jpg',
      ]);
    });
  });

  group('Pass 2 · Cancelación atómica por almacén tras ajuste de cantidad', () {
    testWidgets(
        'cancela atómicamente solo líneas activas del almacén A sin tocar línea retirada ni almacén B',
        (tester) async {
      final a1 = _line(
        id: 'a-1',
        ownerId: 'imp-a',
        productName: 'Kit cadena A1',
        // Factura interna del proveedor presente pero SIN factura B2B liberada:
        // el Aliado DEBE poder cancelar.
        proveedorFacturaStoragePath: 'prov/internal_a1.pdf',
      );
      final a2 = _line(
        id: 'a-2',
        ownerId: 'imp-a',
        productName: 'Bujía A2',
        proveedorFacturaStoragePath: 'prov/internal_a2.pdf',
      );
      final a3Retired = _line(
        id: 'a-3-retired',
        ownerId: 'imp-a',
        status: TransactionRequestStatus.rechazado,
        qtyAdjustmentStatus: 'aceptado',
        productName: 'Línea retirada por ajuste',
      );
      final b1 = _line(
        id: 'b-1',
        ownerId: 'imp-b',
        productName: 'Aceite Almacén B',
      );

      final groupCalls = <List<String>>[];
      var singleLineCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: MobileCancelOrderScreen(
            lines: [a1, a2, a3Retired],
            cancelLine: (_, __) async => singleLineCalls++,
            cancelGroup: (supplierActiveLines, reason) async {
              groupCalls.add(supplierActiveLines.map((l) => l.id).toList());
            },
            loadLines: () async => [a1, a2, a3Retired, b1],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField),
        'Necesito cancelar este almacén antes de factura B2B',
      );
      await tester.pump();

      final submitBtn =
          find.widgetWithText(FilledButton, 'Confirmar cancelación');
      await tester.scrollUntilVisible(
        submitBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(singleLineCalls, 0);
      expect(groupCalls, hasLength(1));
      expect(groupCalls.single, ['a-1', 'a-2']);
      expect(groupCalls.single, isNot(contains('a-3-retired')));
      expect(groupCalls.single, isNot(contains('b-1')));
    });

    testWidgets(
        'bloquea la cancelación del Aliado cuando ya existe factura B2B liberada',
        (tester) async {
      final a1WithB2b = _line(
        id: 'a-1',
        ownerId: 'imp-a',
        facturaB2bStoragePath: 'b2b/released.pdf',
        facturaB2bLiberadaAt: DateTime.utc(2026, 12, 20),
      );
      var groupCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: MobileCancelOrderScreen(
            lines: [a1WithB2b],
            cancelLine: (_, __) async {},
            cancelGroup: (_, __) async => groupCalls++,
            loadLines: () async => [a1WithB2b],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField),
        'Intento tardío tras factura B2B',
      );
      await tester.pump();

      final submitBtn =
          find.widgetWithText(FilledButton, 'Confirmar cancelación');
      await tester.scrollUntilVisible(
        submitBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(groupCalls, 0);
      expect(find.textContaining('factura'), findsWidgets);
    });
  });

  group('Pass 2 · Chat Admin ↔ minorista unificado y Admin ↔ proveedor aislado',
      () {
    test(
        'Admin y minorista comparten el mismo alcance al abrir desde almacén A o B, mientras proveedores siguen aislados',
        () {
      final a1 = _line(
        id: 'a-1',
        ownerId: 'imp-a',
        ownerBusinessName: 'Delta Caracas C.A.',
        ownerEstado: 'Caracas',
      );
      final b1 = _line(
        id: 'b-1',
        ownerId: 'imp-b',
        ownerBusinessName: 'Valencia Motors C.A.',
        ownerEstado: 'Carabobo',
      );
      final all = [a1, b1];

      final adminRetailerFromA = scopeAuthorizedOrderLinesForThread(
        allOrderLines: all,
        anchorLines: [a1],
        viewerRole: AppHomeRole.administrador,
        audience: OrderMessageAudience.adminAliado,
      );
      final aliadoFromA = scopeAuthorizedOrderLinesForThread(
        allOrderLines: all,
        anchorLines: [a1],
        viewerRole: AppHomeRole.aliado,
      );
      final aliadoFromB = scopeAuthorizedOrderLinesForThread(
        allOrderLines: all,
        anchorLines: [b1],
        viewerRole: AppHomeRole.aliado,
      );

      expect(adminRetailerFromA.map((l) => l.id), ['a-1', 'b-1']);
      expect(aliadoFromA.map((l) => l.id), ['a-1', 'b-1']);
      expect(aliadoFromB.map((l) => l.id), ['a-1', 'b-1']);

      // Aislamiento estricto Admin ↔ proveedor
      final adminImpA = scopeAuthorizedOrderLinesForThread(
        allOrderLines: all,
        anchorLines: [a1],
        viewerRole: AppHomeRole.administrador,
        audience: OrderMessageAudience.adminImportador,
        counterpartId: 'imp-a',
      );
      final impA = scopeAuthorizedOrderLinesForThread(
        allOrderLines: all,
        anchorLines: [a1],
        viewerRole: AppHomeRole.importador,
      );
      final impB = scopeAuthorizedOrderLinesForThread(
        allOrderLines: all,
        anchorLines: [b1],
        viewerRole: AppHomeRole.importador,
      );

      expect(adminImpA.map((l) => l.id), ['a-1']);
      expect(impA.map((l) => l.id), ['a-1']);
      expect(impB.map((l) => l.id), ['b-1']);

      // Hilo de bandeja del minorista unificado sin exponer razón social de importadores
      final aliadoThreads =
          orderChatThreadsFromOrders(all, role: AppHomeRole.aliado);
      expect(aliadoThreads, hasLength(1));
      expect(aliadoThreads.single.requestIds, ['a-1', 'b-1']);
      expect(aliadoThreads.single.counterpartName, 'B2B Conecta');
      expect(aliadoThreads.single.searchBlob, isNot(contains('delta caracas')));
      expect(aliadoThreads.single.searchBlob, isNot(contains('valencia motors')));
    });
  });
}
