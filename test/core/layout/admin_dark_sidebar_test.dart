import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/app/theme/theme_controller.dart';

import 'package:motolink_pro_app/core/layout/admin_desktop_shell.dart';
import 'package:motolink_pro_app/core/layout/shell/admin_shell_top_bar.dart';
import 'package:motolink_pro_app/core/layout/shell/desktop_nav_rail_preference.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_destination.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/theme_mode_bubble.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'desktop_nav_rail_expanded': true,
    });
    await DesktopNavRailPreference.setExpanded(true);
  });

  for (final compact in [false, true]) {
    testWidgets(
        'theme control toggles and saves with one press (compact=$compact)',
        (tester) async {
      final controller = ThemeController.instance;
      await controller.load();
      addTearDown(() => controller.setMode(ThemeMode.light));

      await tester.pumpWidget(ListenableBuilder(
        listenable: controller,
        builder: (context, _) => MaterialApp(
          theme: buildAppTheme(),
          darkTheme: buildAppDarkTheme(),
          themeMode: controller.mode,
          home: Scaffold(
            appBar: compact
                ? AppBar(actions: const [ThemeModeBubble(compact: true)])
                : AdminShellTopBar(
                    breadcrumbs: const [AdminShellBreadcrumb(label: 'Pedidos')],
                    profile: const ProfileModel(
                        id: 'admin-1', role: 'administrador'),
                    unreadNotifications: 0,
                    onNotificationTap: (_) {},
                  ),
          ),
        ),
      ));

      final prefs = await SharedPreferences.getInstance();
      for (final (tooltip, brightness, storedMode) in [
        ('Activar modo oscuro', Brightness.dark, 'dark'),
        ('Activar modo claro', Brightness.light, 'light'),
      ]) {
        await tester.tap(find.byTooltip(tooltip));
        await tester.pumpAndSettle();
        final header = tester.element(find.byType(ThemeModeBubble));
        expect(Theme.of(header).brightness, brightness);
        expect(prefs.getString('app_theme_mode'), storedMode);
        expect(find.byWidgetPredicate((w) => w is PopupMenuItem<ThemeMode>),
            findsNothing);
      }
    });
  }

  testWidgets('admin dark rail paints selected destination in blue fill',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppDarkTheme(),
        home: AdminDesktopShell(
          selectedIndex: 0,
          onDestinationSelected: (_) {},
          destinations: const [
            ShellDestination(
              icon: Icons.local_shipping_outlined,
              selectedIcon: Icons.local_shipping,
              lucideIcon: LucideGlyph.truck,
              label: 'Pedidos',
              title: 'Pedidos',
            ),
            ShellDestination(
              icon: Icons.person_outline,
              selectedIcon: Icons.person,
              lucideIcon: LucideGlyph.settings,
              label: 'Perfil',
              title: 'Perfil',
            ),
          ],
          pages: const [
            ColoredBox(color: Colors.white, child: Text('Pedidos page')),
            ColoredBox(color: Colors.white, child: Text('Perfil page')),
          ],
          profile: const ProfileModel(
            id: 'admin-1',
            role: 'administrador',
            businessName: 'B2B Conecta Ops',
          ),
          unreadNotifications: 0,
          onNotificationTap: (_) {},
          onOpenSettings: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Panel administrador'), findsOneWidget);
    expect(find.text('B2B Conecta Ops'), findsWidgets);

    final materials = tester.widgetList<Material>(
      find.ancestor(
        of: find.text('Pedidos'),
        matching: find.byType(Material),
      ),
    );
    expect(
      materials.any((m) => m.color == B2BThemeExtension.dark.sidebarActiveFill),
      isTrue,
      reason: 'Selected rail tile should use corporate blue fill',
    );
  });
}
