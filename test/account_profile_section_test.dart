import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/app/config/terms_config.dart';
import 'package:motolink_pro_app/app/importer_shell_tabs.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/aliado_branded_header.dart';
import 'package:motolink_pro_app/core/widgets/motolink_pro_logo.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/profile/profile_overview.dart';
import 'package:motolink_pro_app/features/profile/b2b_mobile_profile.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_user_menu.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'fixture',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
      httpClient: MockClient((request) async {
        final Object payload;
        if (request.url.path.endsWith('/list_my_importer_carriers')) {
          payload = [
            {
              'id': 'active-carrier',
              'company_name': 'Transporte Delta',
              'is_active': true
            },
            {
              'id': 'inactive-carrier',
              'company_name': 'Transporte anterior',
              'is_active': false
            },
          ];
        } else if (request.url.path
            .endsWith('/list_importer_pickup_locations')) {
          payload = [
            {'id': 'active-pickup', 'label': 'Depósito', 'is_active': true},
          ];
        } else {
          payload = <String, dynamic>{};
        }
        return http.Response(
          jsonEncode(payload),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
  });

  tearDownAll(() => Supabase.instance.dispose());

  testWidgets('mobile profile titles use the business avatar for both roles',
      (tester) async {
    for (final role in ['aliado', 'importador']) {
      final profile = ProfileModel(
        id: role,
        role: role,
        logoStoragePath: '$role/logo.png',
      );
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: B2bProfileTitle(profile: profile))),
      );
      await tester.pumpAndSettle();
      final avatar = tester.widget<HeaderBusinessAvatar>(
        find.byType(HeaderBusinessAvatar),
      );
      expect(avatar.importer, role == 'importador');
      expect(avatar.path, profile.logoStoragePath);
      expect(find.text('Perfil'), findsOneWidget);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: B2bProfileTitle(profile: ProfileModel(id: role, role: role))),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(BusinessLogoPlaceholder), findsOneWidget);
    }
  });

  ProfileModel profileFor(String role) {
    return ProfileModel(
      id: 'account-$role',
      ratingAsPayerAvgRolling100: role == 'aliado' ? 4.5 : null,
      ratingAsPayerCountRolling100: role == 'aliado' ? 8 : null,
      role: role,
      businessName:
          role == 'importador' ? 'Repuestos Delta Caracas C.A.' : 'Taller Demo',
      rif: 'J-401234567',
      phone: '+58 424-1000001',
      estado: 'Distrito Capital',
      ciudad: 'Caracas',
      direccion: 'Av. Principal',
      fiscalMapsUrl: 'https://www.google.com/maps?q=Caracas',
      accountAccessStatus: 'active',
      termsAcceptedAt: DateTime(2026),
      termsVersion: TermsConfig.currentVersion,
      kycStatus: role == 'aliado' ? 'aprobado' : null,
      minOrderAmountRef: role == 'importador' ? 50 : 0,
      acceptedPagoMetodos: role == 'importador'
          ? ['pago_movil', 'transferencia', 'zelle_divisas']
          : null,
      legalContactName: role == 'importador' ? 'Contacto legal' : null,
      legalContactEmail: role == 'importador' ? 'legal@empresa.test' : null,
      legalContactPhone: role == 'importador' ? '+58 424-1000099' : null,
    );
  }

  Future<void> pumpOverview(
    WidgetTester tester, {
    required String role,
    required Size size,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: const <ThemeExtension<dynamic>>[B2BThemeExtension.light],
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProfileOverview(
              profile: profileFor(role),
              accountActionsInShell: size.width >= 900,
              onEdit: () {},
              onSignOut: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpMobileProfile(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
    GlobalKey<B2bMobileProfileState>? key,
    VoidCallback? onSupport,
    String role = 'aliado',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: B2bMobileProfile(
            key: key,
            profile: profileFor(role),
            onSaved: () async {},
            onSupport: onSupport ?? () {},
            kycContent:
                role == 'aliado' ? const Text('Expediente de prueba') : null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void expectCenteredSignOut(WidgetTester tester) {
    final action = find.ancestor(
      of: find.text('Cerrar sesión'),
      matching: find.byWidgetPredicate((widget) => widget is TextButton),
    );
    expect(tester.getCenter(action).dx,
        closeTo(tester.getCenter(find.byType(B2bMobileProfile)).dx, 1));
  }

  testWidgets('retailer profile links, copies data and opens the store editor',
      (tester) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    var reputationOpened = false;
    var supportOpened = false;
    MainShellTabController.registerB2BNavigation(
      home: 0,
      pedidos: 1,
      reputation: 4,
      profile: 4,
      onReputation: () => reputationOpened = true,
    );
    addTearDown(MainShellTabController.unregister);
    await pumpMobileProfile(tester, onSupport: () => supportOpened = true);
    expectCenteredSignOut(tester);

    expect(find.byType(TabBar), findsNothing);
    expect(find.text('4,5 · 8 valoraciones'), findsOneWidget);
    expect(find.text('Al día'), findsOneWidget);
    expect(find.byTooltip('Tienda verificada'), findsNothing);
    await tester.tap(find.text('Ver reputación'));
    expect(reputationOpened, isTrue);
    await tester.tap(find.text('Atención al cliente'));
    expect(supportOpened, isTrue);

    await tester.tap(find.byTooltip('Copiar RIF'));
    await tester.pumpAndSettle();
    expect(copied, 'J-401234567');
    expect(find.text('RIF copiado'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ver todos'));
    await tester.pumpAndSettle();
    expect(find.text('Av. Principal'), findsOneWidget);
    expect(find.text('Ver en Google Maps'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    expect(find.text('Editar tienda'), findsOneWidget);
    expect(find.text('Nombre comercial'), findsOneWidget);
    expect(find.text('Cambiar foto'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retailer panels handle duplicate links and large text',
      (tester) async {
    final key = GlobalKey<B2bMobileProfileState>();
    await pumpMobileProfile(
      tester,
      size: const Size(320, 640),
      textScale: 1.6,
      key: key,
    );

    key.currentState!.openSection(MainShellTabController.aliadoProfileKycTab);
    key.currentState!.openSection(MainShellTabController.aliadoProfileKycTab);
    await tester.pumpAndSettle();
    expect(find.text('Expediente de prueba'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Expediente de prueba'), findsNothing);

    for (final (section, panel) in [
      (MainShellTabController.aliadoProfileAlertasTab, 'Alertas'),
      (MainShellTabController.aliadoProfileSeguridadTab, 'Seguridad'),
    ]) {
      key.currentState!.openSection(section);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cerrar'), findsOneWidget);
      expect(find.text(panel).hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'wholesaler profile shows live terms and preserves its own routes',
      (tester) async {
    final key = GlobalKey<B2bMobileProfileState>();
    await pumpMobileProfile(tester, key: key, role: 'importador');
    expectCenteredSignOut(tester);
    expect(find.text('Mínimo 50 REF · 3 métodos de pago'), findsOneWidget);
    expect(find.text('Envíos y retiros'), findsNothing);
    expect(find.text('1 transportista · 1 punto de retiro'), findsNothing);
    expect(find.text('Activa'), findsOneWidget);
    expect(find.text('Documentos KYC'), findsNothing);
    expect(find.text('Ver reputación'), findsNothing);
    expect(find.text('Comisiones'), findsNothing);

    await tester.tap(find.text('Configuración comercial'));
    await tester.pumpAndSettle();
    expect(find.text('Pedido mínimo'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Estado de la cuenta'));
    await tester.pumpAndSettle();
    expect(find.text('Estado para operar (mayorista)'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();

    key.currentState!.openSection(1);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cerrar'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();

    var selectedTab = -1;
    MainShellTabController.register((index) => selectedTab = index);
    MainShellTabController.registerB2BNavigation(
      home: ImporterShellTabs.inicio,
      pedidos: ImporterShellTabs.pedidos,
      reputation: ImporterShellTabs.reputacion,
      profile: ImporterShellTabs.perfil,
    );
    MainShellTabController
        .navigateToImporterCommissionSettlementsForNotification();
    tester.binding.scheduleFrame();
    await tester.pumpAndSettle();
    expect(selectedTab, ImporterShellTabs.pedidos);
    expect(find.text('Cortes de comisión B2B Conecta'), findsNothing);
    expect(tester.takeException(), isNull);
    MainShellTabController.unregister();
  });

  testWidgets(
      'retailer reputation opens from profile without changing supplier navigation',
      (tester) async {
    var opened = false;
    int? tab;
    MainShellTabController.register((i) => tab = i);
    MainShellTabController.registerB2BNavigation(
        home: 0,
        pedidos: 1,
        reputation: 4,
        profile: 4,
        onReputation: () => opened = true);
    addTearDown(MainShellTabController.unregister);
    await pumpOverview(tester, role: 'aliado', size: const Size(1200, 1400));
    expect(find.text('4,5 / 5 · 8 valoraciones'), findsOneWidget);
    await tester.tap(find.text('Mi reputación'));
    expect(opened, isTrue);
    expect(tab, isNull);
    MainShellTabController.registerB2BNavigation(
        home: 0, pedidos: 2, reputation: 3, profile: 4);
    MainShellTabController.navigateToReputationTab();
    expect(tab, 3);
    await tester.pump();
  });

  for (final role in ['aliado', 'importador']) {
    testWidgets('desktop account profile renders for $role', (tester) async {
      await pumpOverview(tester, role: role, size: const Size(1200, 1400));

      expect(find.text('Perfil de cuenta'), findsOneWidget);
      expect(find.text('Cambiar foto'), findsOneWidget);
      expect(find.text('Restaurar iniciales'), findsOneWidget);
      expect(find.text('Nombre comercial'), findsOneWidget);
      expect(find.text('Correo electrónico'), findsOneWidget);
      expect(
        find.text('El correo de la sesión no se puede cambiar desde aquí.'),
        findsOneWidget,
      );
      expect(find.text('Teléfono de contacto'), findsOneWidget);
      expect(find.text('Datos fiscales y dirección'), findsOneWidget);
      expect(find.text('Guardar cambios'), findsOneWidget);
      expect(find.text('Ajustes del sistema'), findsNothing);
      expect(find.text('Opciones de cuenta'), findsNothing);
      expect(
        find.text('Referencia legal'),
        role == 'importador' ? findsOneWidget : findsNothing,
      );
      expect(find.text('Editar datos'), findsNothing);

      await tester.tap(find.text('Datos fiscales y dirección'));
      await tester.pumpAndSettle();
      expect(find.text('RIF'), findsOneWidget);
      expect(find.text('Dirección fiscal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('mobile account options render for $role', (tester) async {
      await pumpOverview(tester, role: role, size: const Size(390, 1600));

      expect(find.text('Opciones de cuenta'), findsOneWidget);
      expect(find.text('Perfil de cuenta'), findsWidgets);
      expect(find.text('Cuenta y seguridad'), findsOneWidget);
      expect(find.text('Preferencias de notificaciones'), findsOneWidget);
      expect(find.text('Cerrar sesión'), findsOneWidget);
      expect(find.text('Cambiar foto'), findsOneWidget);
      expect(find.text('Datos fiscales y dirección'), findsOneWidget);
      expect(find.text('Guardar cambios'), findsOneWidget);
      expect(find.text('Comisiones'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dark theme keeps account profile readable', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          extensions: const <ThemeExtension<dynamic>>[B2BThemeExtension.dark],
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProfileOverview(
              profile: profileFor('aliado'),
              accountActionsInShell: true,
              onEdit: () {},
              onSignOut: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Perfil de cuenta'), findsOneWidget);
    expect(find.text('Guardar cambios'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('business account menu uses role-safe labels', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: const <ThemeExtension<dynamic>>[B2BThemeExtension.light],
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                showShellUserAccountMenu(
                  context: context,
                  retailerAccountMenu: true,
                );
              },
              child: const Text('Abrir menú'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir menú'));
    await tester.pumpAndSettle();
    expect(find.text('Perfil de cuenta'), findsOneWidget);
    expect(find.text('Cuenta y seguridad'), findsOneWidget);
    expect(find.text('Preferencias de notificaciones'), findsOneWidget);
    expect(find.text('Cerrar sesión'), findsOneWidget);
    expect(find.text('Ajustes del sistema'), findsNothing);
    expect(find.text('Comisiones'), findsNothing);
  });
}
