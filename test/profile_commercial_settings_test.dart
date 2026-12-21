import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:motolink_pro_app/app/config/terms_config.dart';
import 'package:motolink_pro_app/app/importer_shell_tabs.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/core/auth/auth_service.dart';
import 'package:motolink_pro_app/features/profile/account_settings_screen.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/profile/profile_service.dart';
import 'package:motolink_pro_app/features/profile/profile_overview.dart';
import 'package:motolink_pro_app/features/profile/importer_commercial_settings.dart';
import 'package:motolink_pro_app/core/layout/b2b_desktop_shell.dart';
import 'package:motolink_pro_app/core/layout/shell/desktop_navigation_shell.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_destination.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_user_menu.dart';
import 'package:motolink_pro_app/features/catalog/importer_store_count_card.dart';

void main() {
  final writes = <http.Request>[];
  final signOutRequests = <http.Request>[];
  Completer<void>? firstSignOutRequest;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'https://fixture.supabase.co',
        anonKey: 'fixture',
        debug: false,
        authOptions: const FlutterAuthClientOptions(
            detectSessionInUri: false, autoRefreshToken: false),
        httpClient: MockClient((request) async {
          dynamic body = <String, dynamic>{};
          if (request.url.path.endsWith('/token')) {
            body = {
              'access_token': 'fixture',
              'refresh_token': 'fixture',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': {
                'id': 'supplier',
                'aud': 'authenticated',
                'app_metadata': {},
                'user_metadata': {},
                'created_at': '2026-11-04T00:00:00Z'
              }
            };
          } else if (request.url.path.endsWith('/logout')) {
            signOutRequests.add(request);
            if (signOutRequests.length == 1) firstSignOutRequest?.complete();
            return http.Response('', 204, request: request);
          } else if (request.url.path.endsWith('/profiles')) {
            if (request.method == 'PATCH') writes.add(request);
            body = {
              'id': 'supplier',
              'role': 'importador',
              'business_name': 'Proveedor',
              'rif': 'J-123',
              'account_access_status': 'active',
              'min_order_amount_ref': 90,
              'min_order_currency': 'usd'
            };
          } else if (request.url.path
              .endsWith('/importer_daily_store_notice')) {
            body = {'show': false, 'store_count': 4};
          } else if (request.url.path.endsWith('/commission_settlements')) {
            body = [];
          } else if (request.url.path
                  .endsWith('/importador_set_accepted_pago_metodos') ||
              request.url.path
                  .endsWith('/importador_set_pago_metodo_instrucciones')) {
            writes.add(request);
          }
          return http.Response(jsonEncode(body), 200,
              request: request, headers: {'content-type': 'application/json'});
        }));
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(() async {
    final auth = Supabase.instance.client.auth;
    if (auth.currentSession == null) {
      await auth.signInWithPassword(
          email: 'test@example.test', password: 'fixture');
    }
    writes.clear();
    signOutRequests.clear();
    MainShellTabController.consumeImporterCommissionPreferPendiente();
  });

  test('minimum order update changes only its two fields', () async {
    await ProfileService.updateMyMinimumOrder(amount: 25, currency: 'usd');
    expect(writes, hasLength(1));
    expect(jsonDecode(writes.single.body),
        {'min_order_amount_ref': 25, 'min_order_currency': 'usd'});
    expect(writes.single.url.queryParameters['id'], 'eq.supplier');
    await expectLater(
        ProfileService.updateMyMinimumOrder(
            amount: double.nan, currency: 'ref'),
        throwsArgumentError);
    expect(writes, hasLength(1));
  });

  test('business edits preserve commercial settings', () async {
    await ProfileService.upsertMyProfile(
        businessName: 'Proveedor editado',
        rif: 'J-123',
        role: 'importador',
        updateMinimumOrder: false);
    final payload = jsonDecode(writes.single.body) as Map;
    expect(payload['business_name'], 'Proveedor editado');
    expect(payload.containsKey('min_order_amount_ref'), isFalse);
    expect(payload.containsKey('min_order_currency'), isFalse);
  });

  for (final width in [320.0, 1100.0]) {
    testWidgets('profile and commercial editing remain usable at $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final profile = ProfileModel(
          id: 'supplier',
          role: 'importador',
          businessName: 'Proveedor',
          rif: 'J-123',
          phone: '+58 424 1234567',
          estado: 'Miranda',
          ciudad: 'Caracas',
          direccion: 'Dirección de prueba',
          fiscalMapsUrl: 'https://maps.google.com/?q=Caracas',
          accountAccessStatus: 'active',
          termsAcceptedAt: DateTime(2026),
          termsVersion: TermsConfig.currentVersion,
          minOrderAmountRef: 90,
          minOrderCurrency: 'usd');
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: ProfileOverview(
                      profile: profile,
                      accountActionsInShell: width >= 900,
                      onEdit: () {},
                      onSignOut: () {})))));
      await tester.pumpAndSettle();
      expect(find.text('Cuenta y seguridad'),
          width >= 900 ? findsNothing : findsOneWidget);
      expect(find.text('Cerrar sesión'),
          width >= 900 ? findsNothing : findsOneWidget);
      expect(find.text('Cuenta habilitada'), findsOneWidget);
      expect(find.text('Comisiones'), findsNothing);
      expect(find.text('Cortes de comisión B2B Conecta'), findsNothing);
      var selectedTab = -1;
      MainShellTabController.register((index) => selectedTab = index);
      MainShellTabController.registerB2BNavigation(
        home: ImporterShellTabs.inicio,
        pedidos: ImporterShellTabs.pedidos,
        reputation: ImporterShellTabs.reputacion,
        profile: ImporterShellTabs.perfil,
      );
      MainShellTabController.navigateToImporterPendingCommissions();
      tester.binding.scheduleFrame();
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(selectedTab, ImporterShellTabs.pedidos);
      expect(find.text('Cortes de comisión B2B Conecta'), findsNothing);
      MainShellTabController.unregister();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: ImporterCommercialSettings(profile: profile)))));
      await tester.pumpAndSettle();
      expect(find.text('Métodos de pago y cuentas'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '25,50');
      await tester.tap(find.text('Cancelar').first);
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(find.text('90.00'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '25,50');
      await tester.tap(find.text('Guardar mínimo'));
      await tester.pumpAndSettle();
      expect(jsonDecode(writes.single.body)['min_order_amount_ref'], 25.5);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('mobile payment settings edit and save existing account details',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const profile = ProfileModel(
      id: 'supplier',
      role: 'importador',
      acceptedPagoMetodos: ['pago_movil'],
      pagoMetodoInstrucciones: {'pago_movil': 'Banco de prueba anterior'},
    );
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: EdgeInsets.all(14),
          child: ImporterCommercialSettings(profile: profile),
        ),
      ),
    ));
    final section = find.text('Métodos de pago y cuentas');
    await tester.ensureVisible(section);
    await tester.tap(section);
    await tester.pumpAndSettle();

    final edit = find.text('Editar datos de cuenta');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final instructions =
        find.widgetWithText(TextFormField, 'Datos para transferencia');
    await tester.enterText(instructions, 'Banco de prueba actualizado');
    await tester.pumpAndSettle();
    final save = find.text('Guardar métodos y cuentas');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(writes.map((request) => jsonDecode(request.body)), [
      {
        'p_metodos': ['pago_movil']
      },
      {
        'p_instrucciones': {'pago_movil': 'Banco de prueba actualizado'}
      },
    ]);
    expect(tester.takeException(), isNull);
  });

  for (final width in [1000.0, 1400.0]) {
    for (final role in ['aliado', 'importador']) {
      testWidgets('desktop profile and sign-out work for $role at $width',
          (tester) async {
        tester.view.physicalSize = Size(width, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var index = 0;
        final isImporter = role == 'importador';
        final profile = ProfileModel(
            id: 'supplier',
            role: role,
            businessName: 'Proveedor',
            accountAccessStatus: 'active');
        await tester.pumpWidget(MaterialApp(
            home: StatefulBuilder(
                builder: (context, setState) => B2bDesktopShell(
                    selectedIndex: 0,
                    pageIndex: index,
                    railSelectionActive: index == 0,
                    accountFooterSelected: index == 1,
                    onDestinationSelected: (value) =>
                        setState(() => index = value),
                    destinations: const [
                      ShellDestination(
                          icon: Icons.home_outlined,
                          selectedIcon: Icons.home,
                          label: 'Inicio',
                          title: 'Inicio'),
                    ],
                    pages: [
                      ListView(
                          children: List.generate(
                              30,
                              (i) => SizedBox(
                                  height: 80, child: Text('Contenido $i')))),
                      DefaultTabController(
                        length: 2,
                        child: Column(
                          children: [
                            const TabBar(tabs: [
                              Tab(text: 'Datos del Perfil'),
                              Tab(text: 'Seguridad'),
                            ]),
                            Expanded(
                              child: TabBarView(
                                children: [
                                  SingleChildScrollView(
                                    child: ProfileOverview(
                                      profile: profile,
                                      accountActionsInShell: true,
                                      onEdit: () {},
                                      onSignOut: () {},
                                    ),
                                  ),
                                  const AccountSettingsScreen(
                                    embedded: true,
                                    panel: AccountSettingsPanel.security,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    profile: profile,
                    unreadNotifications: 0,
                    onNotificationTap: (_) {},
                    onOpenProfile: () => setState(() => index = 1),
                    onOpenSettings: () => fail('Expected to open Perfil'),
                    onSignOut: AuthService.signOut,
                    chrome: isImporter
                        ? DesktopShellChrome.darkCorporate
                        : DesktopShellChrome.light,
                    importerAccountMenu: isImporter,
                    railStatusBuilder: isImporter
                        ? (extended) =>
                            ImporterStoreCountCard(extended: extended)
                        : null,
                    railBadgeLabel: 'Panel de prueba'))));
        await tester.pumpAndSettle();
        final accountCard = find.descendant(
          of: find.byType(ShellUserMenu),
          matching: find.byType(InkWell),
        );
        final footerPosition = tester.getRect(accountCard).bottomCenter;
        if (isImporter) expect(find.text('4'), findsOneWidget);
        final firstRow = find.text('Contenido 0').hitTestable();
        expect(firstRow, findsOneWidget);
        await tester.drag(firstRow, const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(firstRow, findsNothing);
        expect(tester.getRect(accountCard).bottomCenter, footerPosition);
        await tester.tap(accountCard);
        await tester.pumpAndSettle();
        expect(tester.getRect(accountCard).bottomCenter, footerPosition);
        expect(find.text('Datos del Perfil'), findsOneWidget);
        if (isImporter) expect(find.text('4'), findsOneWidget);
        expect(find.text('Tu cuenta'), findsNothing);
        final signOut = find.text('Cerrar sesión en este dispositivo');
        expect(signOut, findsNothing);

        await tester.tap(find.widgetWithText(Tab, 'Seguridad'));
        await tester.pumpAndSettle();
        expect(tester.getRect(accountCard).bottomCenter, footerPosition);
        expect(signOut, findsOneWidget);
        await tester.ensureVisible(signOut);
        await tester.runAsync(() async {
          final requestReceived = Completer<void>();
          firstSignOutRequest = requestReceived;
          try {
            await tester.tap(signOut);
            await tester.tap(signOut);
            await requestReceived.future.timeout(const Duration(seconds: 5));
          } finally {
            firstSignOutRequest = null;
          }
        });
        await tester.pumpAndSettle();
        expect(signOutRequests.map((request) => request.method), ['POST']);
        expect(Supabase.instance.client.auth.currentSession, isNull);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
