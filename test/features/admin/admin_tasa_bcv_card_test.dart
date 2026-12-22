import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/admin/admin_action_rules.dart';
import 'package:motolink_pro_app/features/admin/admin_settings_hub.dart';
import 'package:motolink_pro_app/features/admin/admin_settings_tab.dart';
import 'package:motolink_pro_app/features/commissions/admin_tasa_bcv_card.dart';
import 'package:motolink_pro_app/features/commissions/commissions_service.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

void main() {
  Widget wrap(Widget child, {bool dark = false}) {
    final base = dark ? ThemeData.dark() : ThemeData.light();
    return MaterialApp(
      theme: base.copyWith(
        extensions: [
          dark ? B2BThemeExtension.dark : B2BThemeExtension.light,
        ],
      ),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );
  }

  group('validateManualTasaBcvInput', () {
    test('acepta formatos válidos con punto o coma y rechaza inválidos', () {
      expect(validateManualTasaBcvInput('54,2500').value, closeTo(54.25, 1e-6));
      expect(validateManualTasaBcvInput('54.25').value, closeTo(54.25, 1e-6));
      expect(validateManualTasaBcvInput('').error, isNotNull);
      expect(validateManualTasaBcvInput('0').error, isNotNull);
      expect(validateManualTasaBcvInput('-10').error, isNotNull);
      expect(validateManualTasaBcvInput('abc').error, isNotNull);
      expect(validateManualTasaBcvInput('10000001').error, isNotNull);
    });
  });

  group('AdminTasaBcvCard', () {
    testWidgets('1) muestra tasa guardada con fecha, fuente y estado Vigente',
        (tester) async {
      final nowUtc = DateTime.utc(2026, 12, 21, 16, 0); // 12:00 Caracas
      final updatedAt = DateTime.utc(2026, 12, 21, 14, 30);

      await tester.pumpWidget(
        wrap(
          AdminTasaBcvCard(
            canEdit: true,
            nowProvider: () => nowUtc,
            loadRecord: () async => (
              tasa: 54.25,
              updatedAt: updatedAt,
              effectiveDate: '2026-12-21',
              source: 'sync_bcv',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vigente'), findsOneWidget);
      expect(find.textContaining('54,2500 VES / REF'), findsOneWidget);
      expect(find.textContaining('Sincronización oficial'), findsOneWidget);
      expect(find.textContaining('21/12/2026'), findsNWidgets(2));
      expect(find.text('Sincronizar con BCV'), findsOneWidget);
      expect(find.text('Actualizar manualmente'), findsOneWidget);
    });

    testWidgets('1b) marca Desactualizada si la tasa es de un día anterior',
        (tester) async {
      final nowUtc = DateTime.utc(2026, 12, 21, 16, 0);
      final yesterdayUtc = DateTime.utc(2026, 12, 20, 14, 0);

      await tester.pumpWidget(
        wrap(
          AdminTasaBcvCard(
            canEdit: true,
            nowProvider: () => nowUtc,
            loadRecord: () async => (
              tasa: 52.10,
              updatedAt: yesterdayUtc,
              effectiveDate: '2026-12-20',
              source: 'cron_bcv',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Desactualizada'), findsOneWidget);
      expect(find.textContaining('52,1000 VES / REF'), findsOneWidget);
      expect(find.textContaining('día anterior'), findsOneWidget);
    });

    testWidgets('2) muestra estado Sin tasa disponible cuando no hay registro',
        (tester) async {
      await tester.pumpWidget(
        wrap(
          AdminTasaBcvCard(
            canEdit: true,
            loadRecord: () async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sin tasa disponible'), findsNWidgets(2));
      expect(find.textContaining('bloqueados hasta registrar'), findsOneWidget);
    });

    testWidgets('3) sincronización exitosa actualiza tasa, fuente y estado',
        (tester) async {
      final nowUtc = DateTime.utc(2026, 12, 21, 16, 0);
      GlobalTasaBcvRecord? stored = (
        tasa: 50.0,
        updatedAt: DateTime.utc(2026, 12, 20, 14, 0),
        effectiveDate: '2026-12-20',
        source: 'manual',
      );

      double? reportedRate;
      await tester.pumpWidget(
        wrap(
          AdminTasaBcvCard(
            canEdit: true,
            nowProvider: () => nowUtc,
            onRateChanged: (r) => reportedRate = r,
            loadRecord: () async => stored,
            syncFromOfficial: () async {
              stored = (
                tasa: 55.75,
                updatedAt: nowUtc,
                effectiveDate: '2026-12-21',
                source: 'sync_bcv',
              );
              return 55.75;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Desactualizada'), findsOneWidget);
      await tester.tap(find.text('Sincronizar con BCV'));
      await tester.pumpAndSettle();

      expect(find.text('Vigente'), findsOneWidget);
      expect(find.textContaining('55,7500 VES / REF'), findsOneWidget);
      expect(find.textContaining('Sincronización oficial'), findsOneWidget);
      expect(reportedRate, closeTo(55.75, 1e-6));
    });

    testWidgets(
        '4) sincronización fallida conserva tasa anterior, explica error y permite reintentar',
        (tester) async {
      final nowUtc = DateTime.utc(2026, 12, 21, 16, 0);
      var attempts = 0;
      GlobalTasaBcvRecord stored = (
        tasa: 53.50,
        updatedAt: nowUtc,
        effectiveDate: '2026-12-21',
        source: 'manual',
      );

      await tester.pumpWidget(
        wrap(
          AdminTasaBcvCard(
            canEdit: true,
            nowProvider: () => nowUtc,
            loadRecord: () async => stored,
            syncFromOfficial: () async {
              attempts++;
              if (attempts == 1) return null; // Falla la primera vez
              stored = (
                tasa: 56.20,
                updatedAt: nowUtc,
                effectiveDate: '2026-12-21',
                source: 'sync_bcv',
              );
              return 56.20;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sincronizar con BCV'));
      await tester.pumpAndSettle();

      // Mantiene tasa anterior 53,5000 y muestra error + botón de reintento.
      expect(find.text('Sincronización fallida'), findsOneWidget);
      expect(find.textContaining('53,5000 VES / REF'), findsOneWidget);
      expect(find.textContaining('Se conserva la tasa anterior'), findsOneWidget);
      expect(find.text('Reintentar sincronización'), findsOneWidget);

      // Reintento exitoso recupera estado Vigente y actualiza tasa.
      await tester.tap(find.text('Reintentar sincronización'));
      await tester.pumpAndSettle();

      expect(find.text('Vigente'), findsOneWidget);
      expect(find.textContaining('56,2000 VES / REF'), findsOneWidget);
    });

    testWidgets(
        '5) actualización manual valida formato/rango y exige confirmación antes de guardar',
        (tester) async {
      final nowUtc = DateTime.utc(2026, 12, 21, 16, 0);
      var saveCalls = 0;
      GlobalTasaBcvRecord stored = (
        tasa: 50.0,
        updatedAt: nowUtc,
        effectiveDate: null,
        source: 'manual',
      );

      await tester.pumpWidget(
        wrap(
          AdminTasaBcvCard(
            canEdit: true,
            nowProvider: () => nowUtc,
            loadRecord: () async => stored,
            saveManualRate: (val) async {
              saveCalls++;
              stored = (
                tasa: val,
                updatedAt: nowUtc,
                effectiveDate: null,
                source: 'manual',
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Abrir diálogo manual e intentar guardar valor inválido (0).
      await tester.tap(find.text('Actualizar manualmente'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '0');
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      expect(find.textContaining('mayor a 0'), findsOneWidget);
      expect(saveCalls, 0);

      // Ingresar valor válido -> debe pedir confirmación.
      await tester.enterText(find.byType(TextField), '58,40');
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      expect(find.text('Confirmar cambio de tasa BCV'), findsOneWidget);
      expect(find.textContaining('58,4000 VES/REF'), findsOneWidget);
      expect(saveCalls, 0);

      // Cancelar confirmación no guarda.
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(saveCalls, 0);
      expect(find.textContaining('50,0000 VES / REF'), findsOneWidget);

      // Reabrir, ingresar 58,40 y confirmar -> guarda y actualiza tarjeta.
      await tester.tap(find.text('Actualizar manualmente'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '58,40');
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar y guardar'));
      await tester.pumpAndSettle();

      expect(saveCalls, 1);
      expect(find.textContaining('58,4000 VES / REF'), findsOneWidget);
      expect(find.textContaining('Actualización manual'), findsOneWidget);
    });

    testWidgets(
        '6) usuario sin permisos ve tarjeta en solo lectura sin acciones de escritura',
        (tester) async {
      expect(
        AdminActionRules.canEditPlatformConfig(viewerRole: 'aliado'),
        isFalse,
      );
      expect(
        AdminActionRules.canEditPlatformConfig(viewerRole: 'importador'),
        isFalse,
      );
      expect(
        AdminActionRules.canEditPlatformConfig(viewerRole: 'administrador'),
        isTrue,
      );

      final nowUtc = DateTime.utc(2026, 12, 21, 16, 0);
      await tester.pumpWidget(
        wrap(
          AdminTasaBcvCard(
            canEdit: false,
            nowProvider: () => nowUtc,
            loadRecord: () async => (
              tasa: 54.0,
              updatedAt: nowUtc,
              effectiveDate: '2026-12-21',
              source: 'sync_bcv',
            ),
          ),
          dark: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('54,0000 VES / REF'), findsOneWidget);
      expect(find.text('Sincronizar con BCV'), findsNothing);
      expect(find.text('Actualizar manualmente'), findsNothing);
      expect(find.textContaining('Solo lectura'), findsOneWidget);
    });
  });

  group('AdminSettingsHub → pestaña Sistema', () {
    testWidgets('muestra tarjeta BCV en Sistema y no restaura Comisiones',
        (tester) async {
      const adminProfile = ProfileModel(
        id: 'admin-1',
        role: 'administrador',
        businessName: 'Admin',
        email: 'admin@test.com',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light().copyWith(
            extensions: const [B2BThemeExtension.light],
          ),
          home: const AdminSettingsHub(
            initialTab: AdminSettingsTab.sistema,
            accountProfile: adminProfile,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Sistema'), findsOneWidget);
      expect(find.text('Comisiones'), findsNothing);
      expect(find.text('Configuración operativa'), findsOneWidget);
      expect(find.byType(AdminTasaBcvCard), findsOneWidget);
    });
  });
}
