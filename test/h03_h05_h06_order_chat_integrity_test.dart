import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/chat_conversation_widgets.dart';
import 'package:motolink_pro_app/features/orders/shared/mobile_chat_widgets.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_thread.dart';
import 'package:motolink_pro_app/features/orders/shared/order_message_audience.dart';
import 'package:motolink_pro_app/features/orders/shared/order_motolink_thread_section.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_message_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _line({
  required String id,
  required String checkoutGroupId,
  String aliadoId = 'c2000001-0000-4000-8000-000000000001',
  String aliadoName = 'Taller Moto Ruices C.A.',
  String ownerId = 'c1000001-0000-4000-8000-000000000001',
  String ownerName = 'Repuestos Delta Caracas C.A.',
  String ownerEstado = 'Miranda',
  String status = TransactionRequestStatus.pendiente,
  String? originalCheckoutGroupId,
}) {
  return TransactionRequestModel(
    id: id,
    aliadoId: aliadoId,
    productId: 'prod-$id',
    ownerId: ownerId,
    status: status,
    cantidad: 1,
    precioUnitarioProveedor: 10,
    precioUnitarioAliado: 12,
    precioTotal: 12,
    precioBaseAliadoTotal: 12,
    checkoutGroupId: checkoutGroupId,
    originalCheckoutGroupId: originalCheckoutGroupId,
    productName: 'Repuesto $id',
    ownerBusinessName: ownerName,
    ownerEstado: ownerEstado,
    aliadoBusinessName: aliadoName,
    updatedAt: DateTime.utc(2026, 12, 16, 13, 0),
  );
}

List<TransactionRequestModel> _order50cf4f12() => [
      _line(
        id: '5e7f4cba-0000-4000-8000-000000000001',
        checkoutGroupId: '50cf4f12-9b8a-4f00-bf76-8a24a11822d4',
        status: TransactionRequestStatus.pendiente,
      ),
      _line(
        id: 'be879da1-0000-4000-8000-000000000002',
        checkoutGroupId: '50cf4f12-9b8a-4f00-bf76-8a24a11822d4',
        status: TransactionRequestStatus.pendiente,
      ),
      _line(
        id: 'fc52c320-0000-4000-8000-000000000003',
        checkoutGroupId: '50cf4f12-9b8a-4f00-bf76-8a24a11822d4',
        status: TransactionRequestStatus.entregado,
      ),
    ];

List<TransactionRequestMessageModel> _messages50cf4f12() => [
      TransactionRequestMessageModel(
        id: 'msg-1',
        transactionRequestId: 'be879da1-0000-4000-8000-000000000002',
        authorId: 'c2000001-0000-4000-8000-000000000001',
        authorRole: 'aliado',
        body: 'hola',
        audience: OrderMessageAudience.adminAliado,
        createdAt: DateTime.utc(2026, 12, 16, 12, 30),
      ),
      TransactionRequestMessageModel(
        id: 'msg-2',
        transactionRequestId: 'fc52c320-0000-4000-8000-000000000003',
        authorId: 'c3000003-0000-4000-8000-000000000003',
        authorRole: 'administrador',
        body: 'Como andas',
        audience: OrderMessageAudience.adminAliado,
        createdAt: DateTime.utc(2026, 12, 16, 12, 32),
      ),
      TransactionRequestMessageModel(
        id: 'msg-3',
        transactionRequestId: 'fc52c320-0000-4000-8000-000000000003',
        authorId: 'c3000003-0000-4000-8000-000000000003',
        authorRole: 'administrador',
        body: 'hola proveedor',
        audience: OrderMessageAudience.adminImportador,
        createdAt: DateTime.utc(2026, 12, 16, 12, 34),
      ),
      TransactionRequestMessageModel(
        id: 'msg-4',
        transactionRequestId: 'fc52c320-0000-4000-8000-000000000003',
        authorId: 'c1000001-0000-4000-8000-000000000001',
        authorRole: 'importador',
        body: 'buenas buenas',
        audience: OrderMessageAudience.adminImportador,
        createdAt: DateTime.utc(2026, 12, 16, 12, 36),
      ),
    ];

List<TransactionRequestModel> _twoSupplierOrder() => [
      _line(
        id: 'sup-a-1',
        checkoutGroupId: '22aa0011-0000-4000-8000-000000000000',
        ownerId: 'imp-delta',
        ownerName: 'Repuestos Delta Caracas C.A.',
        ownerEstado: 'Miranda',
        status: TransactionRequestStatus.pendiente,
      ),
      _line(
        id: 'sup-a-2',
        checkoutGroupId: '22aa0011-0000-4000-8000-000000000000',
        ownerId: 'imp-delta',
        ownerName: 'Repuestos Delta Caracas C.A.',
        ownerEstado: 'Miranda',
        status: TransactionRequestStatus.entregado,
      ),
      _line(
        id: 'sup-b-1',
        checkoutGroupId: '22aa0011-0000-4000-8000-000000000000',
        ownerId: 'imp-valencia',
        ownerName: 'Importadora Valencia C.A.',
        ownerEstado: 'Carabobo',
        status: TransactionRequestStatus.enPreparacion,
      ),
    ];

List<TransactionRequestMessageModel> _filterMessages(
  List<TransactionRequestMessageModel> all,
  List<String> requestIds,
  String? audience,
) {
  final set = requestIds.toSet();
  return all
      .where((m) =>
          set.contains(m.transactionRequestId) &&
          (audience == null || audience.isEmpty || m.audience == audience))
      .toList();
}

void main() {
  setUp(() {
    OrderMotolinkThreadSection.clearSavedDrafts();
    OrderMotolinkThreadSection.clearSavedAttachments();
  });

  group('H-03: Hidratación completa del historial sin perder partidas por pestaña',
      () {
    test('scopeAuthorizedOrderLinesForThread aísla por proveedor y conserva todas las líneas del minorista',
        () {
      final all = _twoSupplierOrder();
      final onlyPendingA = [all.first];

      final adminRetailer = scopeAuthorizedOrderLinesForThread(
        allOrderLines: all,
        anchorLines: onlyPendingA,
        viewerRole: AppHomeRole.administrador,
        audience: OrderMessageAudience.adminAliado,
      );
      expect(adminRetailer.map((l) => l.id), ['sup-a-1', 'sup-a-2', 'sup-b-1']);

      final adminSupplierA = scopeAuthorizedOrderLinesForThread(
        allOrderLines: all,
        anchorLines: onlyPendingA,
        viewerRole: AppHomeRole.administrador,
        audience: OrderMessageAudience.adminImportador,
        counterpartId: 'imp-delta',
      );
      expect(adminSupplierA.map((l) => l.id), ['sup-a-1', 'sup-a-2']);

      final aliadoUnified = scopeAuthorizedOrderLinesForThread(
        allOrderLines: all,
        anchorLines: onlyPendingA,
        viewerRole: AppHomeRole.aliado,
      );
      expect(aliadoUnified.map((l) => l.id), ['sup-a-1', 'sup-a-2', 'sup-b-1']);

      final importerA = scopeAuthorizedOrderLinesForThread(
        allOrderLines: all,
        anchorLines: onlyPendingA,
        viewerRole: AppHomeRole.importador,
      );
      expect(importerA.map((l) => l.id), ['sup-a-1', 'sup-a-2']);
    });

    testWidgets(
        '#50CF4F12 abierto desde pestaña parcial (solo pendientes) hidrata fc52c320 y recupera el historial completo en Móvil',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final allLines = _order50cf4f12();
      final partialEnCurso = allLines
          .where((l) => l.status == TransactionRequestStatus.pendiente)
          .toList();
      final allMessages = _messages50cf4f12();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: OrderMotolinkThreadSection(
              transactionRequestId: partialEnCurso.first.id,
              mergedThreadRequestIds: partialEnCurso.map((l) => l.id).toList(),
              orderLines: partialEnCurso,
              lockedAudience: OrderMessageAudience.adminImportador,
              counterpartId: 'c1000001-0000-4000-8000-000000000001',
              counterpartLabel: 'Repuestos Delta Caracas C.A.',
              allowReplyAsAliado: false,
              allowReplyAsAdmin: true,
              expandMessages: true,
              siblingLinesLoader: (_) async => allLines,
              messageLoader: (ids, audience) async =>
                  _filterMessages(allMessages, ids, audience),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Antes se perdía porque ambos mensajes de admin_importador viven en fc52c320 (entregado).
      expect(find.text('hola proveedor'), findsOneWidget);
      expect(find.text('buenas buenas'), findsOneWidget);
      expect(find.text('Como andas'), findsNothing);
    });
  });

  group('H-06: Atribución exacta de burbujas en Web y Móvil conservando privacidad',
      () {
    test('Admin identifica al Importador por rol o authorId y nunca cae a B2B Conecta ni Tienda minorista',
        () {
      final lines = _order50cf4f12();
      final messages = _messages50cf4f12();
      final importerMsg = messages[3];
      final adminMsg = messages[2];
      final aliadoMsg = messages[0];

      for (final desktop in [true, false]) {
        expect(
          resolveOrderChatBubbleAuthor(
            message: importerMsg,
            orderLines: lines,
            viewerRole: AppHomeRole.administrador,
            mine: false,
            desktop: desktop,
          ),
          'Repuestos Delta Caracas C.A. · Importador',
        );
        // Incluso si orderLines llega vacío, un mensaje de importador queda identificado como Importador.
        expect(
          resolveOrderChatBubbleAuthor(
            message: importerMsg,
            orderLines: const [],
            viewerRole: AppHomeRole.administrador,
            mine: false,
            desktop: desktop,
          ),
          'Importador',
        );
        // Aunque authorRole venga vacío, se infiere por authorId == ownerId.
        final legacyRoleEmpty = TransactionRequestMessageModel(
          id: 'legacy-imp',
          transactionRequestId: importerMsg.transactionRequestId,
          authorId: importerMsg.authorId,
          authorRole: '',
          body: 'confirmado',
          audience: OrderMessageAudience.adminImportador,
          createdAt: DateTime.utc(2026, 12, 16, 12, 40),
        );
        expect(
          resolveOrderChatBubbleAuthor(
            message: legacyRoleEmpty,
            orderLines: lines,
            viewerRole: AppHomeRole.administrador,
            mine: false,
            desktop: desktop,
          ),
          'Repuestos Delta Caracas C.A. · Importador',
        );
        expect(
          resolveOrderChatBubbleAuthor(
            message: adminMsg,
            orderLines: lines,
            viewerRole: AppHomeRole.administrador,
            mine: true,
            desktop: desktop,
          ),
          'B2B Conecta',
        );
        expect(
          resolveOrderChatBubbleAuthor(
            message: aliadoMsg,
            orderLines: lines,
            viewerRole: AppHomeRole.administrador,
            mine: false,
            desktop: desktop,
          ),
          'Taller Moto Ruices C.A. · Minorista',
        );
      }
    });

    test('Aliado e Importador mantienen privacidad estricta en Web y Móvil', () {
      final lines = _order50cf4f12();
      final messages = _messages50cf4f12();
      final importerMsg = messages[3];
      final aliadoMsg = messages[0];

      for (final desktop in [true, false]) {
        // Aliado nunca ve el nombre comercial del mayorista.
        final aliadoSeesImporter = resolveOrderChatBubbleAuthor(
          message: importerMsg,
          orderLines: lines,
          viewerRole: AppHomeRole.aliado,
          mine: false,
          desktop: desktop,
        );
        expect(aliadoSeesImporter, isNot(contains('Repuestos Delta')));
        expect(aliadoSeesImporter, 'Almacén Miranda');

        // Importador nunca ve el nombre comercial del minorista.
        final importerSeesAliado = resolveOrderChatBubbleAuthor(
          message: aliadoMsg,
          orderLines: lines,
          viewerRole: AppHomeRole.importador,
          mine: false,
          desktop: desktop,
        );
        expect(importerSeesAliado, 'B2B Conecta');
      }
    });
  });

  group('H-05: Pastillas Minorista/Mayorista sincronizan AppBar, folio, historial y borradores desde Pedidos',
      () {
    testWidgets(
        'Pedidos Móvil (#50CF4F12): cambiar de Minorista a Mayorista actualiza AppBar, historial, autor y borrador manteniendo el folio',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final lines = _order50cf4f12();
      final messages = _messages50cf4f12();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showOrderChatSheet(
                    context: context,
                    transactionRequestId: lines.first.id,
                    mergedThreadRequestIds: lines.map((l) => l.id).toList(),
                    orderLines: lines,
                    allowReplyAsAliado: false,
                    allowReplyAsAdmin: true,
                    messageLoader: (ids, audience) async =>
                        _filterMessages(messages, ids, audience),
                  ),
                  child: const Text('Abrir chat pedido'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir chat pedido'));
      await tester.pumpAndSettle();

      // AppBar inicial: Minorista (Taller Moto Ruices C.A.) + folio #50CF4F12.
      final appBarBefore =
          tester.widget<MobileChatAppBar>(find.byType(MobileChatAppBar));
      expect(appBarBefore.title, 'Taller Moto Ruices C.A.');
      expect(appBarBefore.subtitle, 'Minorista · Chat del pedido');
      expect(find.textContaining('#50CF4F12'), findsAtLeastNWidgets(1));
      expect(find.text('hola'), findsOneWidget);
      expect(find.text('Como andas'), findsOneWidget);
      expect(find.text('buenas buenas'), findsNothing);

      // Escribimos borrador en Minorista.
      await tester.enterText(find.byType(TextField), 'Borrador minorista');
      await tester.pump();

      // Cambiamos a Mayorista.
      await tester.tap(find.bySemanticsLabel('Mayorista'));
      await tester.pumpAndSettle();

      // AppBar cambia inmediatamente al Importador real; folio sigue siendo #50CF4F12.
      final appBarAfter =
          tester.widget<MobileChatAppBar>(find.byType(MobileChatAppBar));
      expect(appBarAfter.title, 'Repuestos Delta Caracas C.A.');
      expect(appBarAfter.subtitle, 'Mayorista · Chat del pedido');
      expect(find.textContaining('#50CF4F12'), findsAtLeastNWidgets(1));

      // Historial y atribución exacta de burbujas en Mayorista.
      expect(find.text('hola proveedor'), findsOneWidget);
      expect(find.text('buenas buenas'), findsOneWidget);
      expect(find.text('Como andas'), findsNothing);
      expect(
        find.text('Repuestos Delta Caracas C.A. · Importador'),
        findsOneWidget,
      );
      expect(find.text('B2B Conecta'), findsOneWidget);

      // Borrador aislado por hilo.
      expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '');
      await tester.enterText(find.byType(TextField), 'Borrador mayorista');
      await tester.pump();

      // Volver a Minorista restaura AppBar y borrador original.
      await tester.tap(find.bySemanticsLabel('Minorista'));
      await tester.pumpAndSettle();
      final appBarBack =
          tester.widget<MobileChatAppBar>(find.byType(MobileChatAppBar));
      expect(appBarBack.title, 'Taller Moto Ruices C.A.');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'Borrador minorista',
      );
    });

    for (final brightness in Brightness.values) {
      testWidgets(
          'Pedidos Web flotante (${brightness.name}, 2 proveedores): conserva folio, actualiza encabezado y aísla hilos por proveedor',
          (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(OrderFloatingChat.close);

        final lines = _twoSupplierOrder();
        final messages = [
          TransactionRequestMessageModel(
            id: 'r1',
            transactionRequestId: 'sup-b-1',
            authorId: 'c2000001-0000-4000-8000-000000000001',
            authorRole: 'aliado',
            body: 'Mensaje minorista general',
            audience: OrderMessageAudience.adminAliado,
            createdAt: DateTime.utc(2026, 12, 16, 10, 0),
          ),
          TransactionRequestMessageModel(
            id: 'a1',
            transactionRequestId: 'sup-a-2',
            authorId: 'imp-delta',
            authorRole: 'importador',
            body: 'Respuesta Delta',
            audience: OrderMessageAudience.adminImportador,
            createdAt: DateTime.utc(2026, 12, 16, 10, 5),
          ),
          TransactionRequestMessageModel(
            id: 'b1',
            transactionRequestId: 'sup-b-1',
            authorId: 'imp-valencia',
            authorRole: 'importador',
            body: 'Respuesta Valencia',
            audience: OrderMessageAudience.adminImportador,
            createdAt: DateTime.utc(2026, 12, 16, 10, 10),
          ),
        ];

        final theme = ThemeData(
          brightness: brightness,
          useMaterial3: true,
          extensions: [
            brightness == Brightness.dark
                ? B2BThemeExtension.dark
                : B2BThemeExtension.light,
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showOrderChatSheet(
                    context: context,
                    transactionRequestId: lines.first.id,
                    mergedThreadRequestIds: lines.map((l) => l.id).toList(),
                    orderLines: lines,
                    initialSupplierId: 'imp-valencia',
                    allowReplyAsAliado: false,
                    allowReplyAsAdmin: true,
                    messageLoader: (ids, audience) async =>
                        _filterMessages(messages, ids, audience),
                  ),
                  child: const Text('Abrir flotante'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Abrir flotante'));
        await tester.pumpAndSettle();

        // Folio + subtítulo dinámico inicial (Minorista).
        expect(find.text('Chat Pedido #22AA0011'), findsOneWidget);
        expect(find.text('Minorista · Taller Moto Ruices C.A.'), findsOneWidget);
        expect(find.text('Mensaje minorista general'), findsOneWidget);
        expect(find.text('Respuesta Delta'), findsNothing);

        // Cambiar a Mayoristas: preselecciona imp-valencia y actualiza encabezado e historial.
        await tester.tap(find.bySemanticsLabel('Mayoristas'));
        await tester.pumpAndSettle();

        expect(find.text('Chat Pedido #22AA0011'), findsOneWidget);
        expect(find.text('Mayorista · Importadora Valencia C.A.'), findsOneWidget);
        expect(find.text('Respuesta Valencia'), findsOneWidget);
        expect(find.text('Respuesta Delta'), findsNothing);
        expect(
          find.text('Importadora Valencia C.A. · Importador'),
          findsOneWidget,
        );

        // Cambiar de proveedor a Repuestos Delta.
        await tester.tap(find.bySemanticsLabel('Repuestos Delta Caracas C.A.'));
        await tester.pumpAndSettle();

        expect(find.text('Chat Pedido #22AA0011'), findsOneWidget);
        expect(
          find.text('Mayorista · Repuestos Delta Caracas C.A.'),
          findsOneWidget,
        );
        expect(find.text('Respuesta Delta'), findsOneWidget);
        expect(find.text('Respuesta Valencia'), findsNothing);
        expect(
          find.text('Repuestos Delta Caracas C.A. · Importador'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Notificaciones y «Ver pedido» en pedidos multi-proveedor', () {
    test('resolveAdminOrderLaunch resuelve tanto por id de línea como por checkout_group_id',
        () {
      final rows = adminOrderChatRowsFromOrders(_twoSupplierOrder());

      final byLine = resolveAdminOrderLaunch(
        rows: rows,
        orderRequestId: 'sup-b-1',
        channelAudience: OrderMessageAudience.adminImportador,
      );
      expect(byLine, isNotNull);
      expect(byLine!.pill, AdminChatAudiencePill.mayoristas);
      expect(byLine.supplierCounterpartId, 'imp-valencia');

      final byCheckout = resolveAdminOrderLaunch(
        rows: rows,
        orderRequestId: '22aa0011-0000-4000-8000-000000000000',
        channelAudience: OrderMessageAudience.adminAliado,
      );
      expect(byCheckout, isNotNull);
      expect(byCheckout!.pill, AdminChatAudiencePill.minoristas);
    });

    test('orderChatDestinationId conserva checkout para grupo general y línea exacta con preferLineId',
        () {
      final lines = _twoSupplierOrder();
      expect(
        orderChatDestinationId(
          role: AppHomeRole.administrador,
          order: lines[2],
          requestIds: lines.map((l) => l.id).toList(),
        ),
        '22aa0011-0000-4000-8000-000000000000',
      );
      expect(
        orderChatDestinationId(
          role: AppHomeRole.administrador,
          order: lines[2],
          requestIds: [lines[2].id, 'sup-b-2'],
          preferLineId: true,
        ),
        'sup-b-1',
      );
    });
  });

  testWidgets('ChatMessageBubble de Admin saliente queda alineado a la derecha aunque uid sea null',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final lines = _order50cf4f12();
    final messages = _messages50cf4f12();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: OrderMotolinkThreadSection(
            transactionRequestId: lines.first.id,
            mergedThreadRequestIds: lines.map((l) => l.id).toList(),
            orderLines: lines,
            lockedAudience: OrderMessageAudience.adminImportador,
            counterpartId: 'c1000001-0000-4000-8000-000000000001',
            counterpartLabel: 'Repuestos Delta Caracas C.A.',
            allowReplyAsAliado: false,
            allowReplyAsAdmin: true,
            expandMessages: true,
            messageLoader: (ids, audience) async =>
                _filterMessages(messages, ids, audience),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final adminBubble = tester.widget<ChatMessageBubble>(
      find.ancestor(
        of: find.text('hola proveedor'),
        matching: find.byType(ChatMessageBubble),
      ),
    );
    final importerBubble = tester.widget<ChatMessageBubble>(
      find.ancestor(
        of: find.text('buenas buenas'),
        matching: find.byType(ChatMessageBubble),
      ),
    );
    expect(adminBubble.mine, isTrue);
    expect(adminBubble.author, 'B2B Conecta');
    expect(importerBubble.mine, isFalse);
    expect(importerBubble.author, 'Repuestos Delta Caracas C.A. · Importador');
  });

  testWidgets(
      'Mensajes históricos compartidos (shared) siguen visibles para Admin con etiqueta de legado sin mezclar canales privados',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final lines = _order50cf4f12();
    final messages = [
      ..._messages50cf4f12(),
      TransactionRequestMessageModel(
        id: 'legacy-shared-1',
        transactionRequestId: 'be879da1-0000-4000-8000-000000000002',
        authorId: 'c1000001-0000-4000-8000-000000000001',
        authorRole: 'importador',
        body: 'Histórico legado compartido',
        audience: OrderMessageAudience.shared,
        createdAt: DateTime.utc(2026, 12, 16, 12, 0),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: OrderMotolinkThreadSection(
            transactionRequestId: lines.first.id,
            mergedThreadRequestIds: lines.map((l) => l.id).toList(),
            orderLines: lines,
            lockedAudience: OrderMessageAudience.adminImportador,
            counterpartId: 'c1000001-0000-4000-8000-000000000001',
            counterpartLabel: 'Repuestos Delta Caracas C.A.',
            allowReplyAsAliado: false,
            allowReplyAsAdmin: true,
            expandMessages: true,
            messageLoader: (ids, audience) async {
              final set = ids.toSet();
              return messages
                  .where((m) =>
                      set.contains(m.transactionRequestId) &&
                      (audience == null ||
                          audience.isEmpty ||
                          m.audience == audience ||
                          m.audience == OrderMessageAudience.shared))
                  .toList();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Histórico legado compartido'), findsOneWidget);
    expect(find.text('Compartido (legado)'), findsOneWidget);
    expect(find.text('buenas buenas'), findsOneWidget);
    // Canal opuesto sigue estrictamente aislado.
    expect(find.text('Como andas'), findsNothing);
  });
}
