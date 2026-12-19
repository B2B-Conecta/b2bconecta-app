import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:motolink_pro_app/app/theme/app_dark_tokens.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/theme_controller.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/widgets/theme_mode_bubble.dart';
import 'package:motolink_pro_app/features/admin/admin_users_chrome.dart';
import 'package:motolink_pro_app/features/profile/profile_appearance_tile.dart';

void main() {
  testWidgets(
      'admin móvil mantiene el tamaño táctil en navegadores de escritorio',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 924));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final baseTheme = buildAppTheme().copyWith(
      platform: TargetPlatform.windows,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final desktopTheme = withAdminButtonColors(baseTheme);
    expect(desktopTheme.visualDensity, VisualDensity.compact);
    expect(
        desktopTheme.materialTapTargetSize, MaterialTapTargetSize.shrinkWrap);

    await tester.pumpWidget(MaterialApp(
      theme: withAdminButtonColors(baseTheme, mobile: true),
      home: Scaffold(
        body: Center(
          child: AdminMobileFilterChip(
            label: 'Todas',
            selected: true,
            onPressed: () {},
          ),
        ),
      ),
    ));

    final chip = find.byType(AdminMobileFilterChip);
    final material = find.descendant(of: chip, matching: find.byType(Material));
    expect(tester.getSize(material).height, 36);
    expect(tester.getSize(chip).height, 48);
  });

  testWidgets('Perfil guarda la apariencia y el atajo invierte el tema visible',
      (tester) async {
    SharedPreferences.setMockInitialValues({'app_theme_mode': 'light'});
    final controller = ThemeController.instance;
    controller.attach();
    await controller.load();
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    addTearDown(() => controller.setMode(ThemeMode.light));

    await tester.pumpWidget(ListenableBuilder(
      listenable: controller,
      builder: (_, __) => MaterialApp(
        theme: buildAppTheme(),
        darkTheme: buildAppDarkTheme(),
        themeMode: controller.mode,
        home: const Scaffold(
          body: Column(children: [ThemeModeBubble(), ProfileAppearanceTile()]),
        ),
      ),
    ));
    final prefs = await SharedPreferences.getInstance();
    for (final (label, mode) in [
      ('Oscuro', ThemeMode.dark),
      ('Claro', ThemeMode.light),
      ('Según el dispositivo', ThemeMode.system),
    ]) {
      await tester.tap(find.text('Apariencia'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).hitTestable().last);
      await tester.pumpAndSettle();
      expect(controller.mode, mode);
      expect(prefs.getString('app_theme_mode'), mode.name);
      expect(find.text(label), findsOneWidget);
    }

    await controller.load();
    expect(controller.mode, ThemeMode.system);
    for (final brightness in [Brightness.light, Brightness.dark]) {
      platform.platformBrightnessTestValue = brightness;
      await tester.pumpAndSettle();
      expect(
          Theme.of(tester.element(find.byType(ProfileAppearanceTile)))
              .brightness,
          brightness);
      expect(AppColors.brightness, brightness);
    }
    await tester.tap(find.byTooltip('Activar modo claro'));
    await tester.pumpAndSettle();
    expect(controller.mode, ThemeMode.light);
    expect(prefs.getString('app_theme_mode'), 'light');
    expect(find.text('Claro'), findsOneWidget);
  });

  tearDown(() {
    AppColors.brightness = Brightness.light;
  });

  test('buildAppDarkTheme usa tokens slate (sin negro puro)', () {
    final theme = buildAppDarkTheme();
    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, AppDarkTokens.background);
    expect(theme.colorScheme.primary, AppDarkTokens.brand);
    expect(theme.colorScheme.surface, AppDarkTokens.surface);
    expect(theme.scaffoldBackgroundColor, isNot(Colors.black));
  });

  test('AppColors dark mapea a AppDarkTokens', () {
    AppColors.brightness = Brightness.dark;
    expect(AppColors.background, AppDarkTokens.background);
    expect(AppColors.card, AppDarkTokens.surface);
    expect(AppColors.textPrimary, AppDarkTokens.textPrimary);
    expect(AppColors.textSecondary, AppDarkTokens.textSecondary);
    expect(AppColors.brandLink, AppDarkTokens.brand);
    expect(AppColors.successForeground, AppDarkTokens.successFg);
  });

  test('AdminUsersChrome reacciona al modo del tema', () async {
    SharedPreferences.setMockInitialValues({});
    final controller = ThemeController.instance;
    addTearDown(() => controller.setMode(ThemeMode.light));
    await controller.setMode(ThemeMode.light);
    expect(AdminUsersChrome.brand, const Color(0xFF2563EB));
    expect(AdminUsersChrome.cardColor, Colors.white);

    await controller.setMode(ThemeMode.dark);
    expect(AdminUsersChrome.brand, AppDarkTokens.brand);
    expect(AdminUsersChrome.cardColor, AppDarkTokens.surfaceElevated);
    expect(AdminUsersChrome.titleColor, AppDarkTokens.textPrimary);
  });

  for (final theme in [buildAppTheme(), buildAppDarkTheme()]) {
    testWidgets('primary actions share one blue in ${theme.brightness}',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Column(children: [
            FilledButton(onPressed: () {}, child: const Text('Nuevo producto')),
            ElevatedButton(onPressed: () {}, child: const Text('Guardar')),
            const FilledButton(onPressed: null, child: Text('En espera')),
          ]),
        ),
      ));

      Color? fillOf(Finder button) => tester
          .widget<Material>(
            find.descendant(of: button, matching: find.byType(Material)).first,
          )
          .color;

      const actionBlue = Color(0xFF004BDD);
      expect(fillOf(find.widgetWithText(FilledButton, 'Nuevo producto')),
          actionBlue);
      expect(fillOf(find.byType(ElevatedButton)), actionBlue);
      expect(fillOf(find.widgetWithText(FilledButton, 'En espera')),
          isNot(actionBlue));
      expect(theme.filledButtonTheme.style!.foregroundColor!.resolve({}),
          Colors.white);
      expect(_contrastRatio(Colors.white, actionBlue), greaterThan(4.5));

      final admin = withAdminButtonColors(theme);
      expect(admin.filledButtonTheme.style!.backgroundColor!.resolve({}),
          theme.colorScheme.primary);
      expect(admin.elevatedButtonTheme.style!.backgroundColor!.resolve({}),
          theme.colorScheme.primary);
      final mobileAdmin = withAdminButtonColors(theme, mobile: true);
      expect(mobileAdmin.filledButtonTheme.style!.backgroundColor!.resolve({}),
          actionBlue);
      expect(
          mobileAdmin.elevatedButtonTheme.style!.backgroundColor!.resolve({}),
          actionBlue);
    });
  }

  test('texto primario supera umbral AA (4.5:1) sobre surface', () {
    expect(
      _contrastRatio(AppDarkTokens.textPrimary, AppDarkTokens.surface),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('texto secundario supera umbral AA (4.5:1) sobre surface', () {
    expect(
      _contrastRatio(AppDarkTokens.textSecondary, AppDarkTokens.surface),
      greaterThanOrEqualTo(4.5),
    );
  });
}

double _relativeLuminance(Color c) {
  double channel(int v) {
    final s = v / 255.0;
    return s <= 0.03928
        ? s / 12.92
        : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(c.red) +
      0.7152 * channel(c.green) +
      0.0722 * channel(c.blue);
}

double _contrastRatio(Color fg, Color bg) {
  final l1 = _relativeLuminance(fg);
  final l2 = _relativeLuminance(bg);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}
