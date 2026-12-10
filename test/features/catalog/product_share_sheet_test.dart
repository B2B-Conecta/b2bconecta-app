import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/product_share_sheet.dart';
import 'package:motolink_pro_app/features/catalog/share_qr_sheet.dart';

void main() {
  const part = PartModel(
    id: '11111111-2222-3333-4444-555555555555',
    nombre: 'Aceite Mobil 4T 20W50',
    precio: 8.5,
    stock: 10,
    imagenUrl: 'https://example.test/aceite.jpg',
  );

  testWidgets('desktop share opens a dialog without overflow', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.light]),
        home: Builder(
          builder: (context) {
            hostContext = context;
            return Scaffold(
              body: TextButton(
                onPressed: () => showProductShareSheet(
                  context,
                  part,
                  includeDevLink: true,
                ),
                child: const Text('Abrir'),
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Compartir producto'), findsOneWidget);
    expect(find.text('Aceite Mobil 4T 20W50'), findsOneWidget);
    expect(find.text('Copiar enlace real'), findsOneWidget);
    expect(find.text('Copiar enlace de prueba'), findsOneWidget);
    expect(find.text('Descargar foto'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(hostContext.mounted, isTrue);

    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('desktop share stays inside a short viewport', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 480);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          extensions: const [B2BThemeExtension.dark],
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showProductShareSheet(
                context,
                part,
                includeDevLink: true,
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.takeException(), isNull);

    final dialog = tester.getRect(find.byType(Dialog));
    expect(dialog.top, greaterThanOrEqualTo(0));
    expect(dialog.bottom, lessThanOrEqualTo(480));
  });

  testWidgets('desktop copy link closes the dialog', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.light]),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showProductShareSheet(context, part),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copiar enlace'));
    await tester.pumpAndSettle();

    expect(copied, ['https://app.b2bconecta.com.ve/producto/${part.id}']);
    expect(find.text('Enlace copiado.'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop QR opens as a dialog', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.light]),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showProductShareSheet(context, part),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mostrar QR del producto'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('QR del producto'), findsOneWidget);
    expect(find.text('Aceite Mobil 4T 20W50'), findsOneWidget);
    expect(find.text('Copiar enlace'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('store QR uses the desktop dialog', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.light]),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showShareQrSheet(
                context,
                title: 'Repuestos Delta Caracas C.A.',
                url: 'https://app.b2bconecta.com.ve/tienda/demo',
                subtitle: 'Vitrina del proveedor',
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Compartir QR'), findsOneWidget);
    expect(find.text('Repuestos Delta Caracas C.A.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow layout keeps the bottom sheet', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.light]),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showProductShareSheet(context, part),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Compartir producto'), findsOneWidget);
    expect(find.text('Compartir enlace'), findsOneWidget);
    tester.takeException();
  });

  testWidgets('store QR help stays off unless the importer flow enables it',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.light]),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showShareQrSheet(
                context,
                title: 'Repuestos Delta Caracas C.A.',
                url: 'https://app.b2bconecta.com.ve/tienda/demo',
                subtitle: 'Vitrina del proveedor',
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cómo funciona Compartir QR'), findsNothing);
    expect(find.text('Vitrina del proveedor'), findsOneWidget);
    expect(find.text('Copiar enlace'), findsOneWidget);
  });

  testWidgets('importer QR help opens by tap and keyboard', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.light]),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showShareQrSheet(
                context,
                title: 'Repuestos Delta Caracas C.A.',
                url: 'https://app.b2bconecta.com.ve/tienda/demo',
                subtitle: 'Vitrina del proveedor',
                showShareHelp: true,
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Compartir QR'), findsOneWidget);
    expect(find.text('Repuestos Delta Caracas C.A.'), findsOneWidget);
    expect(find.text('Vitrina del proveedor'), findsOneWidget);
    expect(find.text('Copiar enlace'), findsOneWidget);
    expect(find.text('Compartir enlace'), findsOneWidget);
    expect(find.byTooltip('Cómo funciona Compartir QR'), findsOneWidget);
    expect(find.text(importerShareQrHelpText), findsNothing);

    await tester.tap(find.byTooltip('Cómo funciona Compartir QR'));
    await tester.pumpAndSettle();
    expect(find.text('Cómo funciona Compartir QR'), findsWidgets);
    expect(find.text(importerShareQrHelpText), findsOneWidget);

    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(find.text(importerShareQrHelpText), findsNothing);

    final help = find.byTooltip('Cómo funciona Compartir QR');
    final focusable = find.descendant(
      of: help,
      matching: find.byType(Focus),
    );
    final focusTarget = focusable.evaluate().isEmpty ? help : focusable.first;
    Focus.of(tester.element(focusTarget)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text(importerShareQrHelpText), findsOneWidget);
  });

  testWidgets('importer QR help opens from the mobile sheet', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.dark]),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showShareQrSheet(
                context,
                title: 'Mi vitrina',
                url: 'https://app.b2bconecta.com.ve/tienda/demo',
                subtitle: 'Vitrina del proveedor',
                showShareHelp: true,
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Mi vitrina'), findsOneWidget);
    await tester.tap(find.byTooltip('Cómo funciona Compartir QR'));
    await tester.pumpAndSettle();
    expect(find.text(importerShareQrHelpText), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
