import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/admin/admin_catalog_coverage.dart';
import 'package:motolink_pro_app/features/admin/admin_user_activity_row_model.dart';
import 'package:motolink_pro_app/features/admin/admin_user_monitoring_panel.dart';
import 'package:motolink_pro_app/features/admin/user_presence.dart';
import 'package:motolink_pro_app/features/catalog/catalog_filters.dart';

void main() {
  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.4)]) {
    testWidgets('mobile presence and catalogs fit at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final clipboard = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final data = call.arguments as Map<Object?, Object?>;
          clipboard.add(data['text'] as String);
        }
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      final now = DateTime.now();
      final periods = <String>[];
      final roles = <String?>[];
      final accounts = [
        AdminUserActivityRowModel(
          profileId: 'taller',
          businessName: 'Taller Moto',
          rif: 'J-12345678-9',
          role: 'aliado',
          loginCountToday: 3,
          loginCountPeriod: 3,
          lastLoginAt: now,
        ),
        AdminUserActivityRowModel(
          profileId: 'proveedor',
          businessName: 'Proveedor Centro',
          role: 'importador',
          loginCountToday: 1,
          loginCountPeriod: 1,
          lastLoginAt: now.subtract(const Duration(hours: 1)),
        ),
      ];
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: AdminUserMonitoringPanel(
            mobileChrome: const Text('Usuarios'),
            loadRows: ({String? role, required String period}) async {
              periods.add(period);
              roles.add(role);
              return accounts
                  .where((row) => role == null || row.role == role)
                  .toList();
            },
            loadPresence: () async => [
              AdminUserPresenceRow(
                profileId: 'taller',
                displayName: 'Taller Moto',
                role: 'aliado',
                lastSeenAt: now.subtract(const Duration(minutes: 1)),
              ),
            ],
            loadCatalogCoverage: () async => const AdminCatalogCoverage(
              published: [
                ImporterOption(
                    id: 'd', businessName: 'Delta', ciudad: 'Caracas'),
              ],
              withoutCatalog: [
                ImporterOption(
                    id: 'c', businessName: 'Centro', ciudad: 'Maracay'),
              ],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(periods, ['day']);
      expect(find.text('Actividad por cuenta'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);

      final account = find.text('Taller Moto');
      if (account.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(account, 100);
      }
      await tester.tap(account);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copiar nombre'));
      await tester.pumpAndSettle();
      expect(find.text('Nombre copiado').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Copiar RIF'));
      await tester.pumpAndSettle();
      expect(find.text('RIF copiado').hitTestable(), findsOneWidget);
      expect(clipboard, ['Taller Moto', 'J-12345678-9']);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      final today = find.text('Ver ingresos de hoy');
      if (today.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(today, 100);
      }
      await tester.tap(today);
      await tester.pumpAndSettle();
      expect(find.text('2 cuentas · Hora de Caracas'), findsOneWidget);
      expect(find.text('Ausente'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'En línea'));
      await tester.pumpAndSettle();
      expect(find.text('Ausente'), findsNothing);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      if (find.text('Hoy').hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.text('Hoy'), -120);
      }
      await tester.tap(find.text('Hoy'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      final week = find.widgetWithText(MenuItemButton, 'Últimos 7 días');
      expect(week.hitTestable(), findsOneWidget);
      await tester.tap(week);
      await tester.pumpAndSettle();
      expect(periods, ['day', 'week']);
      expect(find.text('Ingresos en 7 días'), findsOneWidget);

      await tester.tap(find.text('Filtros'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mayoristas'));
      await tester.ensureVisible(find.text('Aplicar'));
      await tester.tap(find.text('Aplicar'));
      await tester.pumpAndSettle();
      expect(roles.last, 'importador');
      expect(find.text('Filtros (1)'), findsOneWidget);
      expect(find.text('Taller Moto'), findsNothing);

      final catalogs = find.text('Catálogos publicados');
      await tester.ensureVisible(catalogs);
      await tester.tap(catalogs);
      await tester.pumpAndSettle();
      expect(catalogs, findsOneWidget);
      expect(find.text('Exportar catálogos').hitTestable(), findsOneWidget);
      expect(find.text('Descargar respaldo ZIP').hitTestable(), findsOneWidget);
      expect(find.text('Restaurar ZIP').hitTestable(), findsOneWidget);
      expect(find.text('Delta'), findsOneWidget);
      await tester.tap(find.text('Todos'));
      await tester.pumpAndSettle();
      final search = find.byType(TextField);
      await tester.enterText(search, 'Maracay');
      await tester.pumpAndSettle();
      expect(find.text('Centro'), findsOneWidget);
      expect(find.text('Delta'), findsNothing);
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      expect(find.text('Filtros (1)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
