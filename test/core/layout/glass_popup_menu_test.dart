import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/core/layout/admin_glass_menu.dart';
import 'package:motolink_pro_app/core/layout/filter_menu_button.dart';
import 'package:motolink_pro_app/core/layout/glass_dropdown_form_field.dart';
import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/widgets/ios_chrome.dart';

void main() {
  for (final edge in [Alignment.topLeft, Alignment.topRight]) {
    testWidgets('floating menus leave space at the screen edge $edge',
        (tester) async {
      const viewport = Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var selected = 0;

      for (final (trigger, surface) in [
        (
          AdminGlassMenu.icon(
            tooltip: 'Acciones de cuenta',
            icon: const Icon(Icons.more_horiz),
            menuChildren: [
              MenuItemButton(
                onPressed: () => selected++,
                child: const Text('Editar expediente'),
              ),
            ],
          ),
          find.byType(GlassMenuSurface),
        ),
        (
          GlassPopupMenuButton<int>(
            tooltip: 'Acciones de cuenta',
            onSelected: (_) => selected++,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 1, child: Text('Editar expediente')),
            ],
          ),
          find.byType(GlassMenuSurface),
        ),
        (
          FilterMenuButton(
            label: 'Acciones de cuenta',
            icon: Icons.filter_list,
            menuChildren: [
              MenuItemButton(
                onPressed: () => selected++,
                child: const Text('Editar expediente'),
              ),
            ],
          ),
          find.byWidgetPredicate(
            (widget) => widget is Material && widget.elevation == 6,
          ),
        ),
      ]) {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: Align(alignment: edge, child: trigger)),
        ));
        final button = trigger is FilterMenuButton
            ? find.text('Acciones de cuenta')
            : find.byTooltip('Acciones de cuenta');
        await tester.tap(button);
        await tester.pumpAndSettle();

        final rect = tester.getRect(surface);
        expect(rect.left, greaterThanOrEqualTo(anchoredMenuScreenInset));
        expect(viewport.width - rect.right,
            greaterThanOrEqualTo(anchoredMenuScreenInset));
        await tester.tap(find.text('Editar expediente'));
        await tester.pumpAndSettle();
        expect(surface, findsNothing);
      }
      expect(selected, 3);
    });
  }

  testWidgets('long menus scroll within the glass card', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 430);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    int? choice;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomRight,
          child: GlassPopupMenuButton<int>(
            tooltip: 'Seleccionar período',
            onSelected: (value) => choice = value,
            itemBuilder: (_) => [
              for (var i = 1; i <= 20; i++)
                PopupMenuItem(value: i, child: Text('Semana $i')),
            ],
          ),
        ),
      ),
    ));
    await tester.tap(find.byTooltip('Seleccionar período'));
    await tester.pumpAndSettle();
    final surface = find.byType(GlassMenuSurface);
    expect(tester.getSize(surface).height, lessThan(300));
    final scrollable = find.descendant(
      of: surface,
      matching: find.byType(Scrollable),
    );
    final last = find.widgetWithText(PopupMenuItem<int>, 'Semana 20');
    await tester.scrollUntilVisible(last, 160, scrollable: scrollable);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(choice, 20);
  });

  testWidgets('an anchored menu animates, keeps its actions and closes',
      (tester) async {
    var edited = 0;
    String? selection;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.centerRight,
          child: GlassPopupMenuButton<String>(
            tooltip: 'Opciones del producto',
            onSelected: (value) => selection = value,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'edit',
                onTap: () => edited++,
                child: const Text('Editar producto'),
              ),
              const PopupMenuItem(
                value: 'pause',
                enabled: false,
                child: Text('Pausar producto'),
              ),
            ],
          ),
        ),
      ),
    ));
    final button = find.byTooltip('Opciones del producto');
    final surface = find.byType(GlassMenuSurface);
    final glass = find.descendant(of: surface, matching: find.byType(IosGlass));

    await tester.tap(button);
    await tester.pump();
    final initialTint = tester.widget<IosGlass>(glass).tint.alpha;
    await tester.pumpAndSettle();
    expect(tester.widget<IosGlass>(glass).tint.alpha, greaterThan(initialTint));
    expect(tester.getTopLeft(surface).dy,
        greaterThan(tester.getTopLeft(button).dy));

    await tester.tap(find.text('Pausar producto'));
    await tester.pumpAndSettle();
    expect(selection, isNull);
    expect(surface, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(surface, findsNothing);

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar producto'));
    await tester.pumpAndSettle();
    expect(surface, findsNothing);
    expect(edited, 1);
    expect(selection, 'edit');
  });

  testWidgets('selector keeps nullable values, validation and accessibility',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 560);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final form = GlobalKey<FormState>();
    final choices = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            highContrast: true,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: form,
              child: GlassDropdownFormField<String>(
                value: null,
                decoration: const InputDecoration(labelText: 'Categoría'),
                items: const [
                  DropdownMenuItem(child: Text('Sin categoría')),
                  DropdownMenuItem(value: 'frenos', child: Text('Frenos')),
                ],
                validator: (value) =>
                    value == null ? 'Elige una categoría' : null,
                onChanged: choices.add,
              ),
            ),
          ),
        ),
      ),
    );
    expect(form.currentState!.validate(), isFalse);
    await tester.pump();
    expect(find.text('Elige una categoría'), findsOneWidget);

    final button = find.byTooltip('Categoría');
    final surface = find.byType(GlassMenuSurface);
    final glass = find.descendant(of: surface, matching: find.byType(IosGlass));
    await tester.tap(button);
    await tester.pump();
    final material = tester.widget<IosGlass>(glass);
    expect(material.blur, isFalse);
    expect(material.tint.alpha, 255);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(
      CheckedPopupMenuItem<DropdownMenuItem<String>>,
      'Frenos',
    ));
    await tester.pumpAndSettle();
    expect(form.currentState!.validate(), isTrue);
    expect(choices, ['frenos']);

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(
      CheckedPopupMenuItem<DropdownMenuItem<String>>,
      'Sin categoría',
    ));
    await tester.pumpAndSettle();
    expect(choices, ['frenos', null]);
    expect(tester.takeException(), isNull);
  });
}
