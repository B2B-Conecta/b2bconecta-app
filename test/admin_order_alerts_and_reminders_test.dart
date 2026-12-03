import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/notifications/in_app_notification_model.dart';
import 'package:motolink_pro_app/core/notifications/notification_deep_link.dart';
import 'package:motolink_pro_app/core/notifications/notification_provider.dart';
import 'package:motolink_pro_app/core/notifications/push_lock_screen_copy.dart';
import 'package:motolink_pro_app/core/notifications/push_notification_service.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_alert_service.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_alert_sheet.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

class _QuietAlerts extends AdminOrderAlertService {
  @override
  Future<AdminOrderAlertSwitches> switches() async {
    return const AdminOrderAlertSwitches(manual: true, reminders: false);
  }

  @override
  Future<List<AdminOrderAlertResult>> history(String orderId) async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    MainShellTabController.unregister();
    MainShellTabController.consumePendingNotificationType();
    MainShellTabController.consumePendingNotificationRelatedId();
    MainShellTabController.consumePendingOpenOrderChat();
    MainShellTabController.consumePendingUnreadInbox();
    PushNotificationService.instance.unregisterTapHandler();
  });

  test('el recordatorio no suma pedidos ni mensajes reales', () {
    expect(NotificationProvider.countsTowardOrderBadge('recordatorio_mensaje'), isFalse);
    expect(NotificationProvider.countsTowardOrderBadge('alerta_pedido'), isFalse);
    expect(NotificationProvider.countsTowardMessageBadge('recordatorio_mensaje'), isFalse);
    expect(NotificationProvider.countsTowardMessageBadge('alerta_pedido'), isFalse);
    expect(NotificationProvider.countsTowardMessageBadge('mensaje'), isTrue);
    final reminder = InAppNotificationModel(
      id: '1',
      userId: 'u',
      title: 'Mensajes pendientes',
      body: 'Tienes mensajes pendientes.',
      type: 'recordatorio_mensaje',
      isRead: false,
      createdAt: DateTime.utc(2026, 6, 1),
      relatedId: 'pedido:abc',
    );
    final message = InAppNotificationModel(
      id: '2',
      userId: 'u',
      title: 'Nuevo mensaje',
      body: 'Hola',
      type: 'mensaje',
      isRead: false,
      createdAt: DateTime.utc(2026, 6, 1),
      relatedId: 'abc',
    );
    expect(
      NotificationProvider.unreadMensajeCount(
        items: [reminder, message],
        relatedIds: const ['abc'],
      ),
      1,
    );
  });

  test('en primer plano la alerta abre el pedido y varios hilos van a pendientes', () {
    int? tab;
    MainShellTabController.register((index) => tab = index);
    navigateFromNotificationPayload(
      homeRole: AppHomeRole.aliado,
      type: 'alerta_pedido',
      relatedId: 'order-1',
    );
    expect(tab, isNotNull);
    expect(MainShellTabController.consumePendingNotificationRelatedId(), 'order-1');
    expect(MainShellTabController.consumePendingOpenOrderChat(), isFalse);

    navigateFromNotificationPayload(
      homeRole: AppHomeRole.importador,
      type: 'recordatorio_mensaje',
      relatedId: 'pedido:order-2',
    );
    expect(MainShellTabController.consumePendingNotificationRelatedId(), 'order-2');
    expect(MainShellTabController.consumePendingOpenOrderChat(), isTrue);

    navigateFromNotificationPayload(
      homeRole: AppHomeRole.aliado,
      type: 'recordatorio_mensaje',
      relatedId: 'pendientes',
    );
    expect(MainShellTabController.consumePendingUnreadInbox(), isTrue);
    expect(MainShellTabController.consumePendingNotificationRelatedId(), isNull);
  });

  test('en frío el push espera autenticación y luego abre el pedido', () {
    PushNotificationService.instance.handleExternalTap(
      type: 'alerta_pedido',
      relatedId: 'order-cold',
      notificationId: 'note-1',
    );
    expect(MainShellTabController.peekPendingNotificationType(), isNull);

    int? tab;
    MainShellTabController.register((index) => tab = index);
    PushNotificationService.instance.registerTapHandler(({
      required String type,
      String? relatedId,
      String? notificationId,
      String? title,
    }) {
      navigateFromNotificationPayload(
        homeRole: AppHomeRole.aliado,
        type: type,
        relatedId: relatedId,
        title: title,
      );
    });
    expect(tab, isNotNull);
    expect(MainShellTabController.consumePendingNotificationRelatedId(), 'order-cold');
    expect(PushLockScreenCopy.usesGeneric('alerta_pedido'), isTrue);
    expect(
      PushLockScreenCopy.bodyFor('alerta_pedido', 'Confirma el pago'),
      'Tienes un aviso de Administración.',
    );
  });

  testWidgets('en escritorio la alerta es un diálogo', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(extensions: const [B2BThemeExtension.light]),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showAdminOrderAlert(
              context: context,
              orderId: 'order-1',
              service: _QuietAlerts(),
            ),
            child: const Text('Abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Pantalla bloqueada'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Confirma el retiro de hoy.');
    await tester.pump();
    expect(find.text('Confirma el retiro de hoy.'), findsWidgets);
    expect(find.text('Tienes un aviso de Administración.'), findsOneWidget);
  });

  testWidgets('en móvil la alerta ocupa la pantalla y deja ver el teclado', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(extensions: const [B2BThemeExtension.light]),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showAdminOrderAlert(
              context: context,
              orderId: 'order-1',
              service: _QuietAlerts(),
            ),
            child: const Text('Abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.widgetWithText(AppBar, 'Enviar alerta'), findsOneWidget);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
    expect(scaffold.resizeToAvoidBottomInset, isTrue);
    await tester.enterText(find.byType(TextField), 'Texto con el teclado visible.');
    await tester.pump();
    expect(find.text('Texto con el teclado visible.'), findsWidgets);
  });
}
