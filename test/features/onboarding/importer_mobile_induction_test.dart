import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Desktop inventory guide blocks product visibility changes',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var changes = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Builder(builder: (context) {
        return ImporterWebTourLayer(
          child: Scaffold(
            body: Column(children: [
              TextButton(
                onPressed: () =>
                    unawaited(ImporterWebInduction.showInventory(context)),
                child: const Text('Guía de inventario'),
              ),
              const SizedBox(height: 220),
              ImporterTourAnchor(
                target: ImporterTourTarget.inventoryAvailability,
                child: Switch(value: true, onChanged: (_) => changes++),
              ),
            ]),
          ),
        );
      }),
    ));
    await tester.tap(find.text('Guía de inventario'));
    await tester.pumpAndSettle();
    expect(find.text('Disponibilidad del producto'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.byType(Switch)));
    await tester.pumpAndSettle();
    expect(changes, 0);
    expect(find.text('Disponibilidad del producto'), findsOneWidget);
    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();
    expect(find.text('Carga masiva'), findsOneWidget);
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    expect(changes, 1);
  });

  for (final size in [const Size(320, 640), const Size(390, 844)]) {
    testWidgets('La guía mayorista deja libre el control a ${size.width}px',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var openedTools = 0;
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: Builder(builder: (context) {
          return ImporterWebTourLayer(
            child: Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () => unawaited(ImporterWebInduction.show(
                      context: context,
                      profileId: 'supplier',
                    )),
                    child: const Text('Ver inducción'),
                  ),
                  const ImporterTourAnchor(
                    target: ImporterTourTarget.homePriorities,
                    child: SizedBox(width: 180, height: 90),
                  ),
                  const Spacer(),
                  ImporterTourAnchor(
                    target: ImporterTourTarget.inventoryTools,
                    advanceOnTap: false,
                    child: FilledButton(
                      onPressed: () async {
                        openedTools++;
                        ImporterWebInduction.setMobileInventoryToolsOpen(true);
                        try {
                          await showModalBottomSheet<void>(
                            context: context,
                            builder: (sheetContext) => TextButton(
                              onPressed: () => Navigator.pop(sheetContext),
                              child: const Text('Cerrar herramientas'),
                            ),
                          );
                        } finally {
                          ImporterWebInduction.setMobileInventoryToolsOpen(
                            false,
                          );
                        }
                      },
                      child: const Text('Herramientas'),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          );
        }),
      ));
      final screen = tester.element(find.byType(Scaffold));
      await tester.tap(find.text('Ver inducción'));
      await tester.pumpAndSettle();
      expect(tester.element(find.byType(Scaffold)), same(screen));
      expect(find.text('Opciones de inicio'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Paso 1 de 10')).dy,
        greaterThan(140),
      );

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Disponibilidad del producto'), findsOneWidget);
      expect(
        tester.getBottomRight(find.text('Siguiente')).dy,
        lessThan(tester.getTopLeft(find.text('Herramientas')).dy),
      );
      await tester.tap(find.text('Herramientas'));
      await tester.pumpAndSettle();
      expect(openedTools, 1);
      expect(find.text('Paso 2 de 10'), findsNothing);
      await tester.tap(find.text('Cerrar herramientas'));
      await tester.pumpAndSettle();
      expect(find.text('Paso 2 de 10'), findsOneWidget);

      await tester.tap(find.text('Anterior'));
      await tester.pumpAndSettle();
      expect(find.text('Paso 1 de 10'), findsOneWidget);
      await tester.tap(find.text('Saltar'));
      await tester.pumpAndSettle();
      expect(find.text('Paso 1 de 10'), findsNothing);

      final context = tester.element(find.byType(ImporterWebTourLayer));
      await ImporterWebInduction.showIfNeeded(
        context: context,
        profileId: 'supplier',
        endsAt: DateTime.now().add(const Duration(hours: 48)),
      );
      await tester.pumpAndSettle();
      expect(ImporterWebInduction.isActive, isFalse);
      await tester.tap(find.text('Ver inducción'));
      await tester.pumpAndSettle();
      expect(find.text('Paso 1 de 10'), findsOneWidget);
      const remainingSteps = [
        'Disponibilidad del producto',
        'Carga masiva',
        'Acciones del pedido',
        'Chat y notificaciones',
        'Valoraciones',
        'Datos del perfil',
        'Condiciones mínimas',
        'Envíos y retiro',
        'Alertas y notificaciones',
      ];
      for (final (index, title) in remainingSteps.indexed) {
        await tester.ensureVisible(find.text('Siguiente'));
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();
        expect(find.text('Paso ${index + 2} de 10'), findsOneWidget);
        expect(find.text(title), findsOneWidget);
      }
      await tester.ensureVisible(find.text('Listo'));
      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(ImporterWebInduction.isActive, isFalse);
      expect(tester.element(find.byType(Scaffold)), same(screen));
      expect(tester.takeException(), isNull);
    });
  }
}
