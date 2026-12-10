import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/profile/profile_desktop_tab_header.dart';

void main() {
  Future<void> pumpHeader(
    WidgetTester tester, {
    required List<({String label, LucideGlyph icon})> tabs,
    required Brightness brightness,
  }) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: brightness,
          extensions: <ThemeExtension<dynamic>>[
            brightness == Brightness.dark
                ? B2BThemeExtension.dark
                : B2BThemeExtension.light,
          ],
        ),
        home: DefaultTabController(
          length: tabs.length,
          child: Builder(
            builder: (context) {
              final controller = DefaultTabController.of(context);
              return Scaffold(
                body: Column(
                  children: [
                    ProfileDesktopTabHeader(
                      controller: controller,
                      tabs: tabs,
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: controller,
                        children: [
                          for (final tab in tabs)
                            Center(child: Text('${tab.label} body')),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const retailerTabs = <({String label, LucideGlyph icon})>[
    (label: 'Datos del Perfil', icon: LucideGlyph.user),
    (label: 'Verificación KYC', icon: LucideGlyph.userCheck),
    (label: 'Alertas', icon: LucideGlyph.bell),
    (label: 'Seguridad', icon: LucideGlyph.shieldCheck),
  ];

  const wholesalerTabs = <({String label, LucideGlyph icon})>[
    (label: 'Datos del Perfil', icon: LucideGlyph.user),
    (label: 'Alertas', icon: LucideGlyph.bell),
    (label: 'Seguridad', icon: LucideGlyph.shieldCheck),
  ];

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('retailer desktop tabs switch in $brightness', (tester) async {
      await pumpHeader(tester, tabs: retailerTabs, brightness: brightness);
      expect(find.text('Datos del Perfil'), findsOneWidget);
      expect(find.text('Verificación KYC'), findsOneWidget);
      expect(find.text('Alertas'), findsOneWidget);
      expect(find.text('Seguridad'), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);

      await tester.tap(find.text('Seguridad'));
      await tester.pumpAndSettle();
      expect(find.text('Seguridad body'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('wholesaler desktop tabs switch in $brightness',
        (tester) async {
      await pumpHeader(tester, tabs: wholesalerTabs, brightness: brightness);
      expect(find.text('Datos del Perfil'), findsOneWidget);
      expect(find.text('Verificación KYC'), findsNothing);
      expect(find.text('Alertas'), findsOneWidget);
      expect(find.text('Seguridad'), findsOneWidget);

      await tester.tap(find.text('Alertas'));
      await tester.pumpAndSettle();
      expect(find.text('Alertas body'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
