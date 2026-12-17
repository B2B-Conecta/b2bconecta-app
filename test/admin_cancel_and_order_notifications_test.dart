import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/notifications/notification_deep_link.dart';
import 'package:motolink_pro_app/core/notifications/notification_provider.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_mobile_order_detail.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_motolink_anula_pedido_dialog.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_cancel_policy.dart';
import 'package:motolink_pro_app/features/orders/admin/orders_data_table.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_thread.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _line({
  required String id,
  String? checkoutGroupId,
  String ownerId = 'imp-1',
  String ownerName = 'Importadora Norte',
  String aliadoId = 'aliado-1',
  String aliadoName = 'Moto Repuestos Sur',
  String status = TransactionRequestStatus.enPreparacion,
  bool aliadoAccessSuspended = false,
  String? facturaB2bStoragePath,
}) {
  return TransactionRequestModel(
    id: id,
    productId: 'prod-$id',
    aliadoId: aliadoId,
    ownerId: ownerId,
    cantidad: 2,
    precioUnitarioProveedor: 20,
    precioUnitarioAliado: 25,
    precioTotal: 50,
    precioBaseAliadoTotal: 50,
    status: status,
    createdAt: DateTime.utc(2026, 6, 1, 12),
    checkoutGroupId: checkoutGroupId,
    productName: 'Kit arrastre $id',
    ownerBusinessName: ownerName,
    aliadoBusinessName: aliadoName,
    aliadoAccessSuspended: aliadoAccessSuspended,
    facturaB2bStoragePath: facturaB2bStoragePath,
  );
}

Widget _wrapApp(Widget child) {
  return MaterialApp(
    theme: ThemeData.light().copyWith(
      extensions: const <ThemeExtension<dynamic>>[B2BThemeExtension.light],
    ),
    home: Scaffold(body: child),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    MainShellTabController.unregister();
    MainShellTabController.registerMessageInboxTargetOpener(null);
    MainShellTabController.consumePendingNotificationType();
    MainShellTabController.consumePendingNotificationRelatedId();
    MainShellTabController.consumePendingNotificationSection();
    MainShellTabController.consumePendingNotificationChannelAudience();
    MainShellTabController.consumePendingOpenOrderChat();
    MainShellTabController.consumePendingOpenImporterPagoRevision();
    MainShellTabController.consumePendingAdminPedidosPendingOnly();
    MainShellTabController.consumeImporterPedidosPreferNuevosFilter();
    MainShellTabController.consumePendingMessageInboxTarget();
  });

  group('AdminOrderCancelPolicy', () {
    test('pedido completo de 1 proveedor en preparación permite anulación total',
        () {
      final assessment = evaluateAdminOrderCancel([
        _line(id: 'l1', status: TransactionRequestStatus.enPreparacion),
      ]);
      expect(assessment.kind, AdminOrderCancelKind.activeOrderAnnulment);
      expect(assessment.canExecuteCancel, isTrue);
      expect(assessment.affectsFullOrder, isTrue);
      expect(assessment.scopeBadgeLabel, 'Alcance: pedido completo');
      expect(assessment.canRegisterDeliveryFailure, isFalse);
    });

    test(
        'pedido multiproveedor con 1 grupo en tránsito y 1 cancelado identifica solo el grupo afectado y habilita incidencia de entrega',
        () {
      final assessment = evaluateAdminOrderCancel([
        _line(
          id: 'l1',
          checkoutGroupId: 'cg-1',
          ownerId: 'imp-1',
          ownerName: 'Importadora Norte',
          status: TransactionRequestStatus.enTransito,
        ),
        _line(
          id: 'l2',
          checkoutGroupId: 'cg-1',
          ownerId: 'imp-2',
          ownerName: 'Importadora Este',
          status: TransactionRequestStatus.rechazado,
        ),
      ]);
      expect(assessment.kind, AdminOrderCancelKind.activeOrderAnnulment);
      expect(assessment.canExecuteCancel, isTrue);
      expect(assessment.affectsFullOrder, isFalse);
      expect(assessment.affectedProviderNames, ['Importadora Norte']);
      expect(assessment.scopeBadgeLabel, contains('solo grupo activo'));
      expect(assessment.scopeBadgeLabel, contains('Importadora Norte'));
      expect(assessment.canRegisterDeliveryFailure, isTrue);
    });

    test(
        'pedido pendiente con cuenta suspendida sin facturación usa anulación por cuenta suspendida',
        () {
      final assessment = evaluateAdminOrderCancel([
        _line(
          id: 'l1',
          status: TransactionRequestStatus.pendiente,
          aliadoAccessSuspended: true,
        ),
      ]);
      expect(assessment.kind, AdminOrderCancelKind.suspendedPending);
      expect(assessment.canExecuteCancel, isTrue);
      expect(assessment.scopeBadgeLabel, contains('pedido completo'));
    });

    test(
        'pedido pendiente con cuenta suspendida pero con factura B2B bloquea y sugiere sección de pago/factura',
        () {
      final assessment = evaluateAdminOrderCancel([
        _line(
          id: 'l1',
          status: TransactionRequestStatus.pendiente,
          aliadoAccessSuspended: true,
          facturaB2bStoragePath: 'facturas/b2b-1.pdf',
        ),
      ]);
      expect(
        assessment.kind,
        AdminOrderCancelKind.blockedSuspendedWithBilling,
      );
      expect(assessment.canExecuteCancel, isFalse);
      expect(
        assessment.recommendedSection,
        anyOf(
          OrderNotificationSection.invoice,
          OrderNotificationSection.payment,
        ),
      );
    });

    test('pedido pendiente de cuenta activa explica el motivo y bloquea', () {
      final assessment = evaluateAdminOrderCancel([
        _line(id: 'l1', status: TransactionRequestStatus.pendiente),
      ]);
      expect(
        assessment.kind,
        AdminOrderCancelKind.blockedPendingActiveAccount,
      );
      expect(assessment.canExecuteCancel, isFalse);
      expect(assessment.reason, isNotNull);
      expect(assessment.recommendedSection, OrderNotificationSection.tracking);
    });

    test('pedido entregado orienta a gestionar incidencia/postventa', () {
      final assessment = evaluateAdminOrderCancel([
        _line(id: 'l1', status: TransactionRequestStatus.entregado),
      ]);
      expect(assessment.kind, AdminOrderCancelKind.requiresIncidentDelivered);
      expect(assessment.canExecuteCancel, isFalse);
      expect(assessment.recommendedSection, OrderNotificationSection.incidents);
      expect(assessment.recommendedActionLabel, isNotNull);
    });

    test('pedido ya cancelado informa estado y no ofrece anulación', () {
      final assessment = evaluateAdminOrderCancel([
        _line(id: 'l1', status: TransactionRequestStatus.rechazado),
      ]);
      expect(assessment.kind, AdminOrderCancelKind.alreadyCancelled);
      expect(assessment.canExecuteCancel, isFalse);
    });
  });

  group('Cancelar pedido visible en Web y Móvil', () {
    testWidgets(
        'OrdersDataTable (Web) muestra Cancelar pedido incluso cuando canCancel es false',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      List<TransactionRequestModel>? cancelledGroup;
      final group = [_line(id: 'l1', status: TransactionRequestStatus.entregado)];

      await tester.pumpWidget(
        _wrapApp(
          OrdersDataTable(
            groups: [group],
            onOpen: (_) {},
            canCancel: (_) => false,
            onCancel: (g) => cancelledGroup = g,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Acciones'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelar pedido'), findsOneWidget);

      await tester.tap(find.text('Cancelar pedido'));
      await tester.pumpAndSettle();
      expect(cancelledGroup, isNotNull);
      expect(cancelledGroup!.first.id, 'l1');
    });

    testWidgets(
        'AdminMobileOrderSummary (Móvil) muestra menú de acciones con Cancelar pedido',
        (tester) async {
      var cancelled = false;
      final group = [_line(id: 'l1', status: TransactionRequestStatus.pendiente)];
      final entry = OrderListEntry(
        group,
        viewerRole: AppHomeRole.administrador,
      );

      await tester.pumpWidget(
        _wrapApp(
          AdminMobileOrderSummary(
            entry: entry,
            onOpen: () {},
            canCancel: false,
            onCancel: () => cancelled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Acciones'));
      await tester.pumpAndSettle();
      expect(find.text('Ver detalle'), findsOneWidget);
      expect(find.text('Cancelar pedido'), findsOneWidget);

      await tester.tap(find.text('Cancelar pedido'));
      await tester.pumpAndSettle();
      expect(cancelled, isTrue);
    });

    testWidgets(
        'showAdminOrderCancelBlockedDialog muestra motivo y acción prevista para entregado',
        (tester) async {
      final assessment = evaluateAdminOrderCancel([
        _line(id: 'l1', status: TransactionRequestStatus.entregado),
      ]);
      bool? navigatedToSuggestedAction;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                navigatedToSuggestedAction =
                    await showAdminOrderCancelBlockedDialog(
                  context,
                  assessment: assessment,
                  orderReference: '#L1',
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();

      expect(find.text('Requiere incidencia o postventa'), findsOneWidget);
      expect(find.text(assessment.reason!), findsOneWidget);
      expect(find.text(assessment.recommendedActionLabel!), findsOneWidget);

      await tester.tap(find.text(assessment.recommendedActionLabel!));
      await tester.pumpAndSettle();
      expect(navigatedToSuggestedAction, isTrue);
    });
  });

  group('Ciclo completo de notificaciones y deep-links por sección', () {
    test('isOrderLifecycleNotificationType incluye todos los eventos del ciclo',
        () {
      const expected = <String>[
        'pedido',
        'envio',
        'pago',
        'validacion',
        'supervision',
        'incidencia_pedido',
        'reserva_propuesta',
        'reserva_respuesta',
        'factura_proveedor_recibida',
        'factura_proveedor_revisada',
        'pago_proveedor_revision',
        'pago_proveedor_confirmado',
        'pago_proveedor_diferencia',
        'morosidad',
        'alerta_pedido',
        'mensaje',
      ];
      for (final type in expected) {
        expect(
          isOrderLifecycleNotificationType(type),
          isTrue,
          reason: 'Debe reconocer $type como evento del ciclo de pedido',
        );
      }
      expect(isOrderLifecycleNotificationType('cuenta_verificada'), isFalse);
    });

    test('orderNotificationSectionFor resuelve cada sección exacta', () {
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.administrador,
          type: 'pedido',
        ),
        OrderNotificationSection.tracking,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.aliado,
          type: 'envio',
        ),
        OrderNotificationSection.tracking,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.importador,
          type: 'reserva_propuesta',
        ),
        OrderNotificationSection.reservation,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.administrador,
          type: 'reserva_respuesta',
        ),
        OrderNotificationSection.reservation,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.administrador,
          type: 'factura_proveedor_recibida',
        ),
        OrderNotificationSection.invoice,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.importador,
          type: 'factura_proveedor_revisada',
        ),
        OrderNotificationSection.invoice,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.administrador,
          type: 'pago',
        ),
        OrderNotificationSection.payment,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.importador,
          type: 'pago_proveedor_revision',
        ),
        OrderNotificationSection.payment,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.administrador,
          type: 'pago_proveedor_confirmado',
        ),
        OrderNotificationSection.payment,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.administrador,
          type: 'pago_proveedor_diferencia',
        ),
        OrderNotificationSection.payment,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.administrador,
          type: 'incidencia_pedido',
        ),
        OrderNotificationSection.incidents,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.administrador,
          type: 'mensaje',
        ),
        OrderNotificationSection.chat,
      );
      expect(
        orderNotificationSectionFor(
          homeRole: AppHomeRole.aliado,
          type: 'validacion',
          title: 'Factura B2B disponible',
        ),
        OrderNotificationSection.invoice,
      );
    });

    test(
        'la bandeja clasifica avisos fuera de Por gestionar sin inflar contadores de recordatorios',
        () {
      expect(isOrderLifecycleNotificationType('pedido'), isTrue);
      expect(isOrderLifecycleNotificationType('envio'), isTrue);
      expect(isOrderLifecycleNotificationType('pago'), isTrue);
      expect(isOrderLifecycleNotificationType('incidencia_pedido'), isTrue);
      expect(isOrderLifecycleNotificationType('reserva_propuesta'), isTrue);
      expect(
        isOrderLifecycleNotificationType('factura_proveedor_recibida'),
        isTrue,
      );
      expect(
        isOrderLifecycleNotificationType('pago_proveedor_revision'),
        isTrue,
      );
      expect(
        NotificationProvider.countsTowardOrderBadge('recordatorio_mensaje'),
        isFalse,
      );
      expect(
        NotificationProvider.countsTowardOrderBadge('alerta_pedido'),
        isFalse,
      );
      expect(NotificationProvider.countsTowardMessageBadge('mensaje'), isTrue);
    });

    test(
        'navigateFromNotificationPayload para Admin no fuerza solo Por gestionar en pedido/pago/envio/incidencia',
        () {
      int? tab;
      MainShellTabController.register((i) => tab = i);

      for (final entry in <String, OrderNotificationSection>{
        'pedido': OrderNotificationSection.tracking,
        'envio': OrderNotificationSection.tracking,
        'pago': OrderNotificationSection.payment,
        'incidencia_pedido': OrderNotificationSection.incidents,
        'reserva_respuesta': OrderNotificationSection.reservation,
        'factura_proveedor_recibida': OrderNotificationSection.invoice,
      }.entries) {
        tab = null;
        navigateFromNotificationPayload(
          homeRole: AppHomeRole.administrador,
          type: entry.key,
          relatedId: 'order-anchor-1',
        );
        expect(tab, MainShellTabController.adminPedidosTabIndex);
        expect(
          MainShellTabController.consumePendingAdminPedidosPendingOnly(),
          isFalse,
          reason: 'Admin ${entry.key} no debe quedar atrapado en Por gestionar',
        );
        expect(
          MainShellTabController.consumePendingNotificationRelatedId(),
          'order-anchor-1',
        );
        expect(
          MainShellTabController.consumePendingNotificationSection(),
          entry.value,
        );
      }
    });

    test(
        'navigateFromNotificationPayload para Importador abre Reserva sin abrir modal de chat encima',
        () {
      int? tab;
      MainShellTabController.register((i) => tab = i);

      navigateFromNotificationPayload(
        homeRole: AppHomeRole.importador,
        type: 'reserva_propuesta',
        relatedId: 'order-anchor-2',
      );
      expect(tab, isNotNull);
      expect(
        MainShellTabController.consumePendingNotificationSection(),
        OrderNotificationSection.reservation,
      );
      expect(MainShellTabController.consumePendingOpenOrderChat(), isFalse);
      expect(
        MainShellTabController.consumeImporterPedidosPreferNuevosFilter(),
        isFalse,
      );
    });

    test(
        'navigateFromNotificationPayload para Admin mensaje selecciona el hilo exacto de la contraparte',
        () {
      OrderChatLaunchTarget? launched;
      MainShellTabController.registerMessageInboxTargetOpener((target) {
        launched = target;
      });

      navigateFromNotificationPayload(
        homeRole: AppHomeRole.administrador,
        type: 'mensaje',
        relatedId: 'order-line-9',
        channelAudience: 'importador',
      );
      expect(launched, isNotNull);
      expect(launched!.orderRequestId, 'order-line-9');
      expect(launched!.adminAudience, 'importador');

      launched = null;
      navigateFromNotificationPayload(
        homeRole: AppHomeRole.administrador,
        type: 'mensaje',
        relatedId: 'order-line-9',
        channelAudience: 'aliado',
      );
      expect(launched, isNotNull);
      expect(launched!.orderRequestId, 'order-line-9');
      expect(launched!.adminAudience, 'aliado');
    });
  });
}
