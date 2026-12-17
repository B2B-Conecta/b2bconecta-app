import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/chat_conversation_widgets.dart';
import 'package:motolink_pro_app/core/notifications/in_app_notification_model.dart';
import 'package:motolink_pro_app/core/notifications/notification_deep_link.dart';
import 'package:motolink_pro_app/core/notifications/notification_provider.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_inbox_sheet.dart';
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
  required String aliadoId,
  required String aliadoName,
  required String ownerId,
  required String importerName,
  required String productName,
  String? productSku,
  String status = TransactionRequestStatus.pendiente,
  DateTime? updatedAt,
}) {
  return TransactionRequestModel(
    id: id,
    productId: 'prod-$id',
    aliadoId: aliadoId,
    ownerId: ownerId,
    cantidad: 2,
    precioUnitarioProveedor: 10,
    precioUnitarioAliado: 12,
    precioTotal: 24,
    precioBaseAliadoTotal: 24,
    status: status,
    productName: productName,
    productSku: productSku,
    ownerBusinessName: importerName,
    aliadoBusinessName: aliadoName,
    checkoutGroupId: checkoutGroupId,
    createdAt: updatedAt ?? DateTime.utc(2026, 12, 16, 12),
    updatedAt: updatedAt ?? DateTime.utc(2026, 12, 16, 12),
  );
}

List<TransactionRequestModel> _singleSupplierOrder50cf4f12() => [
      _line(
        id: 'be879da1-0000-4000-8000-000000000001',
        checkoutGroupId: '50cf4f12-0000-4000-8000-000000000001',
        aliadoId: 'aliado-ruices',
        aliadoName: 'Taller Moto Ruices C.A.',
        ownerId: 'imp-delta',
        importerName: 'Repuestos Delta Caracas C.A.',
        productName: 'Pastillas freno Ferodo',
        productSku: 'FER-001',
      ),
      _line(
        id: 'fc52c320-0000-4000-8000-000000000002',
        checkoutGroupId: '50cf4f12-0000-4000-8000-000000000001',
        aliadoId: 'aliado-ruices',
        aliadoName: 'Taller Moto Ruices C.A.',
        ownerId: 'imp-delta',
        importerName: 'Repuestos Delta Caracas C.A.',
        productName: 'Disco freno delantero',
        productSku: 'DIS-002',
      ),
    ];

List<TransactionRequestModel> _orderWithRetailerAndTwoSuppliers() => [
      _line(
        id: 'line-a1',
        checkoutGroupId: '50cf4f12-0000-4000-8000-000000000001',
        aliadoId: 'aliado-ruices',
        aliadoName: 'Taller Moto Ruices C.A.',
        ownerId: 'imp-delta',
        importerName: 'Repuestos Delta Caracas C.A.',
        productName: 'Pastillas freno Ferodo',
        productSku: 'FER-001',
      ),
      _line(
        id: 'line-a2',
        checkoutGroupId: '50cf4f12-0000-4000-8000-000000000001',
        aliadoId: 'aliado-ruices',
        aliadoName: 'Taller Moto Ruices C.A.',
        ownerId: 'imp-delta',
        importerName: 'Repuestos Delta Caracas C.A.',
        productName: 'Disco freno delantero',
        productSku: 'DIS-002',
      ),
      _line(
        id: 'line-b1',
        checkoutGroupId: '50cf4f12-0000-4000-8000-000000000001',
        aliadoId: 'aliado-ruices',
        aliadoName: 'Taller Moto Ruices C.A.',
        ownerId: 'imp-valencia',
        importerName: 'Importadora Valencia C.A.',
        productName: 'Cable acelerador 1.35 m',
        productSku: 'CAB-003',
      ),
    ];

List<TransactionRequestMessageModel> _fakeMessagesFor({
  required List<String> requestIds,
  required String? audience,
  required List<TransactionRequestMessageModel> all,
}) {
  return all.where((m) {
    if (!requestIds.contains(m.transactionRequestId)) return false;
    if (audience != null && audience.isNotEmpty && m.audience != audience) {
      return false;
    }
    return true;
  }).toList();
}

ThemeData _testTheme(Brightness brightness) => ThemeData(
      useMaterial3: true,
      brightness: brightness,
      extensions: [
        brightness == Brightness.dark
            ? B2BThemeExtension.dark
            : B2BThemeExtension.light,
      ],
    );

void main() {
  tearDown(() {
    MainShellTabController.unregister();
    OrderMotolinkThreadSection.clearSavedDrafts();
  });

  test(
      'agrupación por pedido Admin: 1 fila por pedido, etiqueta singular/plural y 1 hilo por contraparte',
      () {
    final singleRows =
        adminOrderChatRowsFromOrders(_singleSupplierOrder50cf4f12());
    expect(singleRows, hasLength(1));
    expect(singleRows.single.retailerPillLabel, 'Minorista');
    expect(singleRows.single.supplierPillLabel, 'Mayorista');
    expect(singleRows.single.hasMultipleSuppliers, isFalse);

    final multiRows =
        adminOrderChatRowsFromOrders(_orderWithRetailerAndTwoSuppliers());
    expect(multiRows, hasLength(1));
    final row = multiRows.single;
    expect(row.retailerPillLabel, 'Minorista');
    expect(row.supplierPillLabel, 'Mayoristas');
    expect(row.hasMultipleSuppliers, isTrue);
    expect(row.supplierThreads, hasLength(2));
    expect(row.retailerThread.requestIds, ['line-a1', 'line-a2', 'line-b1']);

    final delta =
        row.supplierThreads.firstWhere((t) => t.counterpartId == 'imp-delta');
    final valencia = row.supplierThreads
        .firstWhere((t) => t.counterpartId == 'imp-valencia');
    expect(delta.requestIds, ['line-a1', 'line-a2']);
    expect(valencia.requestIds, ['line-b1']);
    expect(
      {row.retailerThread.threadKey, delta.threadKey, valencia.threadKey}
          .length,
      3,
    );
  });

  test('no leídos se calculan por canal privado sin mezclarse en la misma línea',
      () {
    final notifications = [
      InAppNotificationModel(
        id: 'n1',
        userId: 'admin-1',
        title: 'Nuevo mensaje',
        body: 'hola minorista',
        type: 'mensaje',
        isRead: false,
        createdAt: DateTime.utc(2026, 12, 16, 12, 36),
        relatedId: 'line-a1',
        channelAudience: OrderMessageAudience.adminAliado,
      ),
      InAppNotificationModel(
        id: 'n2',
        userId: 'admin-1',
        title: 'Nuevo mensaje',
        body: 'buenas buenas mayorista',
        type: 'mensaje',
        isRead: false,
        createdAt: DateTime.utc(2026, 12, 16, 12, 37),
        relatedId: 'line-a1',
        channelAudience: OrderMessageAudience.adminImportador,
      ),
      InAppNotificationModel(
        id: 'n3',
        userId: 'admin-1',
        title: 'Nuevo mensaje',
        body: 'otro del segundo mayorista',
        type: 'mensaje',
        isRead: false,
        createdAt: DateTime.utc(2026, 12, 16, 12, 38),
        relatedId: 'line-b1',
        channelAudience: OrderMessageAudience.adminImportador,
      ),
    ];

    expect(
      NotificationProvider.unreadMensajeCount(
        items: notifications,
        relatedIds: const ['line-a1', 'line-a2', 'line-b1'],
        audience: OrderMessageAudience.adminAliado,
      ),
      1,
    );
    expect(
      NotificationProvider.unreadMensajeCount(
        items: notifications,
        relatedIds: const ['line-a1', 'line-a2'],
        audience: OrderMessageAudience.adminImportador,
      ),
      1,
    );
    expect(
      NotificationProvider.unreadMensajeCount(
        items: notifications,
        relatedIds: const ['line-b1'],
        audience: OrderMessageAudience.adminImportador,
      ),
      1,
    );
  });

  test(
      'notificación resuelve pedido, pastilla y proveedor exacto en un pedido con dos mayoristas',
      () {
    final rows =
        adminOrderChatRowsFromOrders(_orderWithRetailerAndTwoSuppliers());

    final launchValencia = resolveAdminOrderLaunch(
      rows: rows,
      orderRequestId: 'line-b1',
      channelAudience: OrderMessageAudience.adminImportador,
    );
    expect(launchValencia, isNotNull);
    expect(launchValencia!.pill, AdminChatAudiencePill.mayoristas);
    expect(launchValencia.supplierCounterpartId, 'imp-valencia');

    final launchMinorista = resolveAdminOrderLaunch(
      rows: rows,
      orderRequestId: 'line-b1',
      channelAudience: OrderMessageAudience.adminAliado,
    );
    expect(launchMinorista, isNotNull);
    expect(launchMinorista!.pill, AdminChatAudiencePill.minoristas);

    OrderChatLaunchTarget? received;
    MainShellTabController.registerMessageInboxTargetOpener((target) {
      received = target;
    });

    navigateFromNotificationPayload(
      homeRole: AppHomeRole.administrador,
      type: 'mensaje',
      relatedId: 'line-b1',
      channelAudience: OrderMessageAudience.adminImportador,
    );
    expect(received?.pill, AdminChatAudiencePill.mayoristas);
    expect(received?.orderRequestId, 'line-b1');

    navigateFromNotificationPayload(
      homeRole: AppHomeRole.administrador,
      type: 'admin_directo',
      relatedId: 'direct-thread-9',
      channelAudience: OrderMessageAudience.adminAliado,
    );
    expect(received?.directThreadId, 'direct-thread-9');
  });

  testWidgets(
      'Web Admin (#50CF4F12, 1 proveedor): sin pastillas en la bandeja; dentro del pedido alterna Minorista/Mayorista conservando el pedido y aislando historial y destinatario',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final allMessages = [
      TransactionRequestMessageModel(
        id: 'm1',
        transactionRequestId: 'be879da1-0000-4000-8000-000000000001',
        authorId: 'aliado-ruices',
        authorRole: 'aliado',
        body: 'hola',
        audience: OrderMessageAudience.adminAliado,
        createdAt: DateTime.utc(2026, 12, 16, 12, 36),
      ),
      TransactionRequestMessageModel(
        id: 'm2',
        transactionRequestId: 'fc52c320-0000-4000-8000-000000000002',
        authorId: 'admin-1',
        authorRole: 'administrador',
        body: 'Como andas',
        audience: OrderMessageAudience.adminAliado,
        createdAt: DateTime.utc(2026, 12, 16, 12, 36, 30),
      ),
      TransactionRequestMessageModel(
        id: 'm3',
        transactionRequestId: 'fc52c320-0000-4000-8000-000000000002',
        authorId: 'imp-delta',
        authorRole: 'importador',
        body: 'buenas buenas',
        audience: OrderMessageAudience.adminImportador,
        createdAt: DateTime.utc(2026, 12, 16, 12, 37),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: _testTheme(Brightness.light),
        home: Scaffold(
          body: OrderChatInboxSheet(
            homeRole: AppHomeRole.administrador,
            asPage: true,
            hasSession: () => true,
            fetchOrders: () async => _singleSupplierOrder50cf4f12(),
            messageLoader: (ids, audience) async => _fakeMessagesFor(
              requestIds: ids,
              audience: audience,
              all: allMessages,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // La bandeja general NO tiene pastillas Minoristas/Mayoristas y muestra 1 sola fila por pedido.
    expect(find.text('Minoristas'), findsNothing);
    expect(find.text('Mayoristas'), findsNothing);
    expect(
      find.text('Taller Moto Ruices C.A. · Repuestos Delta Caracas C.A.'),
      findsOneWidget,
    );

    // Abrir el pedido #50CF4F12.
    await tester.tap(
      find.text('Taller Moto Ruices C.A. · Repuestos Delta Caracas C.A.'),
    );
    await tester.pumpAndSettle();

    // Pastillas en singular dentro del pedido abierto + Ver pedido + historial solo Minorista.
    expect(find.text('Ver pedido'), findsOneWidget);
    expect(find.bySemanticsLabel('Minorista, seleccionado'), findsOneWidget);
    expect(find.bySemanticsLabel('Mayorista'), findsOneWidget);
    expect(find.text('hola'), findsOneWidget);
    expect(find.text('Como andas'), findsOneWidget);
    expect(find.text('buenas buenas'), findsNothing);
    expect(
      find.text('Mensaje privado a Taller Moto Ruices C.A.'),
      findsOneWidget,
    );

    // Escribir borrador en Minorista.
    final minoristaComposer = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          (w.decoration?.hintText ?? '').contains('Taller Moto Ruices'),
    );
    await tester.enterText(minoristaComposer, 'Borrador minorista');
    await tester.pump();

    // Cambiar a Mayorista: permanece en #50CF4F12, cambia contraparte, historial y destino sin arrastrar borrador.
    await tester.tap(find.bySemanticsLabel('Mayorista'));
    await tester.pumpAndSettle();

    expect(find.text('Ver pedido'), findsOneWidget);
    expect(find.bySemanticsLabel('Mayorista, seleccionado'), findsOneWidget);
    expect(find.text('Repuestos Delta Caracas C.A.'), findsAtLeastNWidgets(1));
    expect(find.text('buenas buenas'), findsOneWidget);
    expect(find.text('hola'), findsNothing);
    expect(find.text('Como andas'), findsNothing);
    expect(find.text('Borrador minorista'), findsNothing);
    expect(
      find.text('Mensaje privado a Repuestos Delta Caracas C.A.'),
      findsOneWidget,
    );

    // Regresar a Minorista: recupera su borrador e historial.
    await tester.tap(find.bySemanticsLabel('Minorista'));
    await tester.pumpAndSettle();
    expect(find.text('Borrador minorista'), findsOneWidget);
    expect(find.text('Como andas'), findsOneWidget);
    expect(find.text('buenas buenas'), findsNothing);
  });

  testWidgets(
      'Web Admin (2 proveedores + notificación): pastilla «Mayoristas» con selector de proveedor, historial y borradores aislados',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final allMessages = [
      TransactionRequestMessageModel(
        id: 'm1',
        transactionRequestId: 'line-a1',
        authorId: 'aliado-ruices',
        authorRole: 'aliado',
        body: 'Consulta minorista',
        audience: OrderMessageAudience.adminAliado,
        createdAt: DateTime.utc(2026, 12, 16, 12, 10),
      ),
      TransactionRequestMessageModel(
        id: 'm2',
        transactionRequestId: 'line-a1',
        authorId: 'imp-delta',
        authorRole: 'importador',
        body: 'Respuesta Delta',
        audience: OrderMessageAudience.adminImportador,
        createdAt: DateTime.utc(2026, 12, 16, 12, 20),
      ),
      TransactionRequestMessageModel(
        id: 'm3',
        transactionRequestId: 'line-b1',
        authorId: 'imp-valencia',
        authorRole: 'importador',
        body: 'Respuesta Valencia',
        audience: OrderMessageAudience.adminImportador,
        createdAt: DateTime.utc(2026, 12, 16, 12, 30),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: _testTheme(Brightness.light),
        home: Scaffold(
          body: OrderChatInboxSheet(
            homeRole: AppHomeRole.administrador,
            asPage: true,
            hasSession: () => true,
            fetchOrders: () async => _orderWithRetailerAndTwoSuppliers(),
            launchTarget: const OrderChatLaunchTarget(
              adminAudience: OrderMessageAudience.adminImportador,
              orderRequestId: 'line-b1',
            ),
            messageLoader: (ids, audience) async => _fakeMessagesFor(
              requestIds: ids,
              audience: audience,
              all: allMessages,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Una sola fila en la bandeja para el pedido con 2 mayoristas.
    expect(find.text('Taller Moto Ruices C.A. · 2 mayoristas'), findsOneWidget);
    // Notificación abrió directamente Mayoristas -> Importadora Valencia C.A.
    expect(find.bySemanticsLabel('Mayoristas, seleccionado'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Importadora Valencia C.A., seleccionado'),
      findsOneWidget,
    );
    expect(find.text('Respuesta Valencia'), findsOneWidget);
    expect(find.text('Respuesta Delta'), findsNothing);
    expect(find.text('Consulta minorista'), findsNothing);
    expect(
      find.text('Mensaje privado a Importadora Valencia C.A.'),
      findsOneWidget,
    );
    expect(find.text('Ver pedido'), findsOneWidget);

    // Escribir borrador en Valencia.
    final valenciaComposer = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          (w.decoration?.hintText ?? '').contains('Importadora Valencia'),
    );
    await tester.enterText(valenciaComposer, 'Borrador Valencia');
    await tester.pump();

    // Cambiar al proveedor Repuestos Delta dentro del mismo pedido.
    await tester.tap(find.bySemanticsLabel('Repuestos Delta Caracas C.A.'));
    await tester.pumpAndSettle();

    expect(find.text('Respuesta Delta'), findsOneWidget);
    expect(find.text('Respuesta Valencia'), findsNothing);
    expect(find.text('Borrador Valencia'), findsNothing);
    expect(
      find.text('Mensaje privado a Repuestos Delta Caracas C.A.'),
      findsOneWidget,
    );

    // Cambiar a Minorista dentro del mismo pedido.
    await tester.tap(find.bySemanticsLabel('Minorista'));
    await tester.pumpAndSettle();
    expect(find.text('Consulta minorista'), findsOneWidget);
    expect(find.text('Respuesta Delta'), findsNothing);
    expect(find.text('Borrador Valencia'), findsNothing);

    // Regresar a Mayoristas -> Valencia y verificar borrador conservado.
    await tester.tap(find.bySemanticsLabel('Mayoristas'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Importadora Valencia C.A.'));
    await tester.pumpAndSettle();
    expect(find.text('Borrador Valencia'), findsOneWidget);
    expect(find.text('Respuesta Valencia'), findsOneWidget);
  });

  testWidgets(
      'Móvil Admin (tema oscuro): selector dentro del encabezado del detalle del pedido sin pastillas en la bandeja',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final allMessages = [
      TransactionRequestMessageModel(
        id: 'm1',
        transactionRequestId: 'line-a1',
        authorId: 'aliado-ruices',
        authorRole: 'aliado',
        body: 'Mensaje minorista móvil',
        audience: OrderMessageAudience.adminAliado,
        createdAt: DateTime.utc(2026, 12, 16, 12, 10),
      ),
      TransactionRequestMessageModel(
        id: 'm2',
        transactionRequestId: 'line-b1',
        authorId: 'imp-valencia',
        authorRole: 'importador',
        body: 'Mensaje Valencia móvil',
        audience: OrderMessageAudience.adminImportador,
        createdAt: DateTime.utc(2026, 12, 16, 12, 30),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: _testTheme(Brightness.dark),
        home: Scaffold(
          body: OrderChatInboxSheet(
            homeRole: AppHomeRole.administrador,
            asPage: true,
            hasSession: () => true,
            fetchOrders: () async => _orderWithRetailerAndTwoSuppliers(),
            messageLoader: (ids, audience) async => _fakeMessagesFor(
              requestIds: ids,
              audience: audience,
              all: allMessages,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Bandeja móvil: sin pastillas Minoristas/Mayoristas, 1 fila para el pedido.
    expect(find.text('Minoristas'), findsNothing);
    expect(find.text('Mayoristas'), findsNothing);
    expect(find.text('Taller Moto Ruices C.A. · 2 mayoristas'), findsOneWidget);

    // Tocar la fila abre el detalle con selector Minorista / Mayoristas en el encabezado.
    await tester.tap(find.text('Taller Moto Ruices C.A. · 2 mayoristas'));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Minorista, seleccionado'), findsOneWidget);
    expect(find.bySemanticsLabel('Mayoristas'), findsOneWidget);
    expect(find.text('Mensaje minorista móvil'), findsOneWidget);
    expect(find.text('Mensaje Valencia móvil'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Mayoristas'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Importadora Valencia C.A.'));
    await tester.pumpAndSettle();

    expect(find.text('Mensaje Valencia móvil'), findsOneWidget);
    expect(find.text('Mensaje minorista móvil'), findsNothing);
    expect(
      find.text('Mensaje privado a Importadora Valencia C.A.'),
      findsOneWidget,
    );
  });

  testWidgets('Minorista no ve selector de canales Admin', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: _testTheme(Brightness.light),
        home: Scaffold(
          body: OrderChatInboxSheet(
            homeRole: AppHomeRole.aliado,
            asPage: true,
            hasSession: () => true,
            fetchOrders: () async => _singleSupplierOrder50cf4f12(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Minorista'), findsNothing);
    expect(find.text('Mayorista'), findsNothing);
    expect(find.text('Minoristas'), findsNothing);
    expect(find.text('Mayoristas'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'ChatMessageBubble (${brightness.name}): burbuja saliente azul usa onPrimary en remitente, canal y hora; entrante usa textPrimary/textSecondary',
        (tester) async {
      final themeData = _testTheme(brightness);
      final b2b = themeData.extension<B2BThemeExtension>()!;
      final onPrimary = themeData.colorScheme.onPrimary;

      await tester.pumpWidget(
        MaterialApp(
          theme: themeData,
          home: Scaffold(
            body: Column(
              children: [
                ChatMessageBubble(
                  mine: true,
                  mobileStyle: true,
                  author: 'B2B Conecta',
                  channelLabel: 'Compartido (legado)',
                  at: DateTime(2026, 12, 16, 12, 36),
                  child: const Text('hola'),
                ),
                ChatMessageBubble(
                  mine: false,
                  mobileStyle: true,
                  author: 'Importador',
                  channelLabel: 'Compartido (legado)',
                  at: DateTime(2026, 12, 16, 12, 37),
                  child: const Text('buenas buenas'),
                ),
              ],
            ),
          ),
        ),
      );

      final outgoingAuthor = tester.widget<Text>(find.text('B2B Conecta'));
      final outgoingChannel =
          tester.widget<Text>(find.text('Compartido (legado)').first);
      final outgoingTime = tester.widget<Text>(find.text('12:36'));
      expect(outgoingAuthor.style?.color, onPrimary);
      expect(outgoingChannel.style?.color, onPrimary);
      expect(outgoingTime.style?.color, onPrimary);
      expect(outgoingChannel.style?.color, isNot(b2b.textSecondary));

      final incomingAuthor = tester.widget<Text>(find.text('Importador'));
      final incomingChannel =
          tester.widget<Text>(find.text('Compartido (legado)').last);
      final incomingTime = tester.widget<Text>(find.text('12:37'));
      expect(incomingAuthor.style?.color, b2b.textSecondary);
      expect(incomingChannel.style?.color, b2b.textSecondary);
      expect(incomingTime.style?.color, b2b.textSecondary);
    });
  }

  testWidgets(
      'Hilo privado Admin no repite «Privado · Minorista/Mayorista» en cada burbuja y usa azul uniforme en ambas pastillas',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final themeData = _testTheme(Brightness.light);
    final b2b = themeData.extension<B2BThemeExtension>()!;

    final messages = [
      TransactionRequestMessageModel(
        id: 'm1',
        transactionRequestId: 'fc52c320-0000-4000-8000-000000000002',
        authorId: 'imp-delta',
        authorRole: 'importador',
        body: 'buenas buenas',
        audience: OrderMessageAudience.adminImportador,
        createdAt: DateTime.utc(2026, 12, 16, 12, 37),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: themeData,
        home: Scaffold(
          body: OrderChatInboxSheet(
            homeRole: AppHomeRole.administrador,
            asPage: true,
            hasSession: () => true,
            fetchOrders: () async => _singleSupplierOrder50cf4f12(),
            launchTarget: const OrderChatLaunchTarget(
              adminAudience: OrderMessageAudience.adminImportador,
              orderRequestId: 'fc52c320-0000-4000-8000-000000000002',
            ),
            messageLoader: (ids, audience) async => _fakeMessagesFor(
              requestIds: ids,
              audience: audience,
              all: messages,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // No repite la etiqueta de canal dentro de la burbuja cuando el encabezado ya lo indica.
    expect(find.text('buenas buenas'), findsOneWidget);
    expect(find.text('Privado · Mayorista'), findsNothing);
    expect(find.text('Privado · Minorista'), findsNothing);

    // La pastilla Mayorista seleccionada usa el mismo azul marca (`theme.brand`), no verde.
    final pillText = tester.widget<Text>(
      find.descendant(
        of: find.bySemanticsLabel('Mayorista, seleccionado'),
        matching: find.text('Mayorista'),
      ),
    );
    expect(pillText.style?.color, b2b.brand);

    // La etiqueta de destinatario es discreta (texto secundario sobre superficie neutra).
    final destText = tester.widget<Text>(
      find.text('Mensaje privado a Repuestos Delta Caracas C.A.'),
    );
    expect(destText.style?.color, b2b.textSecondary);
  });
}
