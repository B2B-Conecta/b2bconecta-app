import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:motolink_pro_app/features/admin/admin_settings_hub.dart';
import 'package:motolink_pro_app/features/admin/admin_settings_tab.dart';

void main() {
  testWidgets('AdminSettingsHub muestra las 4 pestañas sin Comisiones',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AdminSettingsHub(),
      ),
    );
    await tester.pump();

    expect(find.text('Perfil'), findsWidgets);
    expect(find.text('Notificaciones'), findsOneWidget);
    expect(find.text('Seguridad'), findsOneWidget);
    expect(find.text('Sistema'), findsOneWidget);
    expect(find.text('Comisiones'), findsNothing);
    expect(find.text('Ajustes del sistema'), findsOneWidget);
  });

  testWidgets('initialTab Notificaciones selecciona esa pestaña', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AdminSettingsHub(
          initialTab: AdminSettingsTab.notificaciones,
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Notificaciones'), findsWidgets);
  });
}
