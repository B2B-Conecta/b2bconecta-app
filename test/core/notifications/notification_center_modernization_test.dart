import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/notifications/in_app_notification_model.dart';
import 'package:motolink_pro_app/core/notifications/notification_center_popover.dart';
import 'package:motolink_pro_app/core/notifications/notification_center_sheet.dart';
import 'package:motolink_pro_app/core/notifications/notification_provider.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

InAppNotificationModel _notif({
  required String id,
  required String title,
  required String body,
  required String type,
  bool isRead = false,
  String? relatedId,
}) {
  return InAppNotificationModel(
    id: id,
    userId: 'user-1',
    title: title,
    body: body,
    type: type,
    isRead: isRead,
    createdAt: DateTime(2026, 12, 21, 9, 30),
    relatedId: relatedId,
  );
}

Widget _wrap(Widget child, {bool dark = false}) {
  return MaterialApp(
    theme: dark ? buildAppDarkTheme() : buildAppTheme(),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'Web Admin Popover: muestra Requieren acción, respeta estado real de tarea y menú por fila en modo oscuro',
      (tester) async {
    final provider = NotificationProvider(homeRole: AppHomeRole.administrador);
    addTearDown(provider.dispose);

    final kycItem = _notif(
      id: 'n-kyc',
      title: 'Nueva cuenta por revisar',
      body: 'Tienda Norte envió su expediente.',
      type: 'kyc',
      isRead: true, // ya leída, pero la tarea sigue pendiente
      relatedId: '11111111-1111-4111-8111-111111111111',
    );
    final infoItem = _notif(
      id: 'n-info',
      title: 'Tasa BCV actualizada',
      body: 'Referencia del día disponible.',
      type: 'tasa_bcv',
      isRead: false,
    );
    provider.seedForTesting(
      items: [kycItem, infoItem],
      pendingActionIds: {'n-kyc'},
    );

    await tester.pumpWidget(
      _wrap(
        dark: true,
        SizedBox(
          width: 400,
          height: 540,
          child: NotificationCenterPopover(
            provider: provider,
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Todas'), findsOneWidget);
    expect(find.text('No leídas (1)'), findsOneWidget);
    expect(find.text('Requieren acción (1)'), findsOneWidget);

    // Filtrar por Requieren acción: la tarea leída pero pendiente sigue visible
    await tester.tap(find.text('Requieren acción (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Nueva cuenta por revisar'), findsOneWidget);
    expect(find.text('Tasa BCV actualizada'), findsNothing);

    // Al resolverse la tarea en BD (desaparece de pendingActionIds), sale de la vista
    provider.seedForTesting(
      items: [kycItem, infoItem],
      pendingActionIds: const <String>{},
    );
    await tester.pumpAndSettle();
    expect(
      find.text('No hay avisos que requieran acción pendiente.'),
      findsOneWidget,
    );

    // Volver a Todas y abrir menú por fila del aviso no leído
    await tester.tap(find.text('Todas'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Acciones del aviso').last);
    await tester.pumpAndSettle();
    expect(find.text('Marcar como leída'), findsOneWidget);
    expect(find.text('Seleccionar'), findsOneWidget);
    expect(find.text('Eliminar'), findsOneWidget);
  });

  testWidgets(
      'Web Aliado/Importador: oculta Requieren acción y KYC, muestra barra contextual de selección y estado de error',
      (tester) async {
    final provider = NotificationProvider(homeRole: AppHomeRole.aliado);
    addTearDown(provider.dispose);

    provider.seedForTesting(
      items: [
        _notif(
          id: 'n-1',
          title: 'Pedido actualizado',
          body: 'Tu pedido está en camino.',
          type: 'envio',
          isRead: false,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrap(
        SizedBox(
          width: 400,
          height: 540,
          child: NotificationCenterPopover(
            provider: provider,
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Requieren acción'), findsNothing);
    expect(find.text('KYC / Usuarios'), findsNothing);
    expect(find.text('Marcar todas como leídas (1)'), findsOneWidget);

    // Entrar en selección múltiple desde menú por fila
    await tester.tap(find.byTooltip('Acciones del aviso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seleccionar'));
    await tester.pumpAndSettle();

    expect(find.text('1 seleccionada'), findsOneWidget);
    expect(find.text('Marcar como leídas (1)'), findsOneWidget);
    expect(find.text('Eliminar (1)'), findsOneWidget);

    // Estado de error con botón Reintentar
    provider.seedForTesting(
      items: const [],
      error: 'No se pudieron cargar las notificaciones.',
    );
    await tester.pumpAndSettle();
    expect(find.text('Reintentar'), findsOneWidget);
  });

  testWidgets(
      'Mobile Sheet: filtros unificados, Requieren acción para Admin y menú visible por fila',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final provider = NotificationProvider(homeRole: AppHomeRole.administrador);
    addTearDown(provider.dispose);

    provider.seedForTesting(
      items: [
        _notif(
          id: 'n-pay',
          title: 'Comprobante por revisar',
          body: 'Revisa el comprobante del pedido.',
          type: 'pago',
          isRead: false,
          relatedId: '22222222-2222-4222-8222-222222222222',
        ),
      ],
      pendingActionIds: {'n-pay'},
    );

    await tester.pumpWidget(
      _wrap(
        NotificationCenterSheet(provider: provider),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Todas'), findsOneWidget);
    expect(find.text('No leídas (1)'), findsOneWidget);
    expect(find.text('Requieren acción (1)'), findsOneWidget);
    expect(find.text('Leídas'), findsOneWidget);

    // Botón de menú visible por fila en Móvil
    expect(find.byTooltip('Opciones del aviso'), findsOneWidget);
    await tester.tap(find.byTooltip('Opciones del aviso'));
    await tester.pumpAndSettle();
    expect(find.text('Marcar como leída'), findsOneWidget);
    expect(find.text('Eliminar'), findsOneWidget);
  });
}
