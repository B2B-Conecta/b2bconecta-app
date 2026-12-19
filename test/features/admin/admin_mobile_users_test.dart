import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/layout/aliado_bottom_nav.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/admin_home_mobile.dart';
import 'package:motolink_pro_app/features/admin/admin_mobile_account_detail.dart';
import 'package:motolink_pro_app/features/admin/admin_users_hub_panel.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pendingId = '03030303-3333-3333-3333-333333333333';
  final now = DateTime.now();
  final profiles = [
    {
      'id': pendingId,
      'business_name': 'Moto Repuestos Centro',
      'email': 'centro@example.test',
      'phone': '+58 4120000000',
      'rif': 'J-12345678-9',
      'ciudad': 'Maracay',
      'role': 'aliado',
      'account_access_status': 'pending_review',
      'kyc_status': 'en_revision',
      'created_at': now.toIso8601String(),
    },
    {
      'id': '02020202-2222-2222-2222-222222222222',
      'business_name': 'Importadora Valencia',
      'role': 'importador',
      'account_access_status': 'active',
      'catalog_verified_at': now.toIso8601String(),
      'catalog_featured_until':
          now.add(const Duration(days: 10)).toIso8601String(),
      'created_at': now.subtract(const Duration(days: 2)).toIso8601String(),
    },
    {
      'id': '01010101-1111-1111-1111-111111111111',
      'business_name': 'Taller Suspendido',
      'role': 'aliado',
      'account_access_status': 'rejected',
      'created_at': now.subtract(const Duration(days: 20)).toIso8601String(),
    },
    for (var index = 0; index < 6; index++)
      {
        'id': 'retailer-$index',
        'business_name': 'Comercio de prueba $index',
        'role': 'aliado',
        'account_access_status': 'active',
        'created_at':
            now.subtract(Duration(days: 30 + index)).toIso8601String(),
      },
  ];
  final requests = <Uri>[];
  final salesWindows = <int>[];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'test-key',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false, detectSessionInUri: false),
      httpClient: MockClient((request) async {
        requests.add(request.url);
        final endpoint = request.url.pathSegments.last;
        if (endpoint == 'admin_list_importer_sales_snapshots') {
          salesWindows.add(jsonDecode(request.body)['p_days'] as int);
        }
        final profileIdFilter = request.url.queryParameters['id'];
        final response = switch (endpoint) {
          'profiles' when profileIdFilter != null =>
            profiles.where((p) => 'eq.${p['id']}' == profileIdFilter).toList(),
          'profiles' || 'owner_list_profiles' => profiles,
          _ => [],
        };
        return http.Response(jsonEncode(response), 200,
            request: request, headers: {'content-type': 'application/json'});
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  for (final (width, height, scale) in [
    (412.0, 924.0, 1.0),
    (390.0, 860.0, 1.0),
    (320.0, 860.0, 1.45),
  ]) {
    testWidgets(
        'mobile users open accounts, profile activity and seals at $width',
        (tester) async {
      salesWindows.clear();
      requests.clear();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, height);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(MainShellTabController.unregister);
      final copiedValues = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedValues.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(MaterialApp(
        theme: withAdminButtonColors(buildAppTheme(), mobile: true),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar: AliadoBottomNav.admin(
              currentIndex: MainShellTabController.adminUsersTabIndex,
              onTap: (_) {},
              badgeFor: (_) => null),
          body: AdminUsersHubPanel(
            viewer: const ProfileModel(
                id: 'admin', role: 'administrador', isOwner: true),
            mobileHeaderBuilder: (search, openSearch, progress) =>
                AdminHomeMobileHeader(
                    sectionTitle: 'Usuarios',
                    sectionMark: LucideGlyph.shieldCheck,
                    search: search,
                    onSearch: openSearch ?? () {},
                    searchLabel: 'Abrir búsqueda de cuentas',
                    collapseProgress: progress,
                    onMessages: () {},
                    onNotifications: () {},
                    unreadMessages: 0,
                    unreadNotifications: 0),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final search =
          find.widgetWithText(TextField, 'Buscar nombre, RIF o correo…');
      expect(
          find.descendant(
              of: search, matching: find.byTooltip('Filtros de cuentas')),
          findsOneWidget);
      final accounts =
          find.byKey(const PageStorageKey('mobile-admin-accounts'));
      tester.view.physicalSize = Size(width, 590);
      await tester.pumpAndSettle();
      await tester.drag(accounts, const Offset(0, -250));
      await tester.pumpAndSettle();
      final openSearch = find.byTooltip('Abrir búsqueda de cuentas');
      expect(search.hitTestable(), findsNothing);
      await tester.tap(openSearch.hitTestable());
      await tester.pumpAndSettle();
      expect(search.hitTestable(), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.drag(accounts, const Offset(0, 420));
      tester.view.physicalSize = Size(width, 860);
      await tester.pumpAndSettle();
      expect(search.hitTestable(), findsOneWidget);

      await tester.tap(find.byTooltip('Filtros de cuentas').hitTestable());
      await tester.pumpAndSettle();
      final viewAccounts = find.text('Ver cuentas');
      await tester.ensureVisible(viewAccounts);
      await tester.pumpAndSettle();
      expect(
          tester.getBottomLeft(find.byType(BottomSheet)).dy -
              tester.getBottomLeft(viewAccounts).dy,
          lessThan(50));
      await tester.tap(viewAccounts.hitTestable());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Invitar').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Invitar usuario').hitTestable(), findsOneWidget);
      expect(find.byType(AdminMobileSheetTitle), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar').hitTestable());
      await tester.pumpAndSettle();

      await tester.enterText(search, 'J-12345678-9');
      await tester.pumpAndSettle();
      expect(find.text('Importadora Valencia'), findsNothing);
      await tester.tap(find.text('Moto Repuestos Centro').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Expediente'), findsOneWidget);
      final documentsSheet = find.byType(BottomSheet);
      expect(documentsSheet, findsOneWidget);
      Navigator.of(tester.element(documentsSheet)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resumen').hitTestable());
      await tester.pumpAndSettle();
      for (final field in ['Correo', 'Teléfono']) {
        await tester.tap(find.byTooltip('Copiar $field').hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('$field copiado'), findsOneWidget);
      }
      expect(copiedValues, ['centro@example.test', '+58 4120000000']);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Teléfono copiado'), findsNothing);
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();

      final detailScroll = find.descendant(
        of: find.byType(AdminMobileAccountDetail),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
          find.text('Revisar documentos').hitTestable(), 100,
          scrollable: detailScroll);
      final kyc = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Revisar documentos'));
      final kycTheme =
          Theme.of(tester.element(find.text('Revisar documentos')));
      expect(
          (kyc.style?.backgroundColor ??
                  kycTheme.filledButtonTheme.style?.backgroundColor)
              ?.resolve(const {}),
          AppColors.primaryAction);
      await tester.tap(find.text('Revisar documentos').hitTestable());
      await tester.pumpAndSettle();
      expect(
          requests.any((uri) =>
              uri.path.endsWith('/profile_documents') &&
              uri.queryParameters['profile_id'] == 'eq.$pendingId'),
          isTrue);
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gestión').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Actividad reciente').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Alta de cuenta').hitTestable(), findsOneWidget);
      final activityList =
          find.byKey(const PageStorageKey('mobile-admin-audit')).hitTestable();
      expect(tester.widget<ListView>(activityList).shrinkWrap, isTrue);
      expect(
          requests.any((uri) =>
              uri.queryParameters['or'] ==
              '(aliado_id.eq.$pendingId,importador_id.eq.$pendingId)'),
          isTrue);
      Navigator.of(tester.element(find.text('Alta de cuenta'))).pop();
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Volver a cuentas'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller?.text, 'J-12345678-9');
      expect(find.text('Moto Repuestos Centro'), findsOneWidget);
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspendidas').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Taller Suspendido'), findsOneWidget);
      expect(find.text('Moto Repuestos Centro'), findsNothing);

      await tester.tap(find.text('Actividad').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Registro de actividad'), findsOneWidget);
      expect(find.text('Taller Suspendido'), findsNothing);
      await tester.tap(find.text('Presencia').hitTestable());
      await tester.pumpAndSettle();
      expect(
          find.byTooltip('Actualizar presencia').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Auditoría').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Registro de actividad'), findsOneWidget);
      await tester.tap(find.text('Últimos 7 días').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Últimos 30 días').hitTestable());
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Taller Suspendido').hitTestable(),
        125,
        scrollable: find.descendant(
          of: find.byKey(const PageStorageKey('mobile-admin-audit')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Taller Suspendido').hitTestable(), findsOneWidget);

      await tester.tap(find.text('Sellos y vitrina').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Visibilidad de mayoristas'), findsOneWidget);
      final filterButton = find.text('Filtros');
      await tester.tap(filterButton.hitTestable());
      await tester.pumpAndSettle();
      final filterSheet = find.byType(BottomSheet);
      expect(filterSheet, findsOneWidget);
      await tester.tap(find.text('Minoristas').hitTestable());
      await tester.tap(find.text('7 días').hitTestable());
      await tester.tap(find.text('Cancelar').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Visibilidad de mayoristas'), findsOneWidget);
      expect(salesWindows, [30]);

      await tester.tap(filterButton.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Minoristas').hitTestable());
      await tester.tap(find.text('7 días').hitTestable());
      await tester.tap(find.text('Aplicar filtros').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Visibilidad de minoristas'), findsOneWidget);
      expect(find.text('Filtros (2)'), findsOneWidget);
      expect(salesWindows, [30, 7]);

      await tester.tap(find.text('Filtros (2)').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mayoristas').hitTestable());
      await tester.tap(find.text('Aplicar filtros').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Visibilidad de mayoristas'), findsOneWidget);
      expect(salesWindows, [30, 7]);
      await tester.tap(find.text('Destacados').hitTestable());
      await tester.pumpAndSettle();
      final supplier = find.text('Importadora Valencia').hitTestable();
      await tester.scrollUntilVisible(
        supplier,
        100,
        scrollable: find.descendant(
          of: find.byKey(const PageStorageKey('mobile-admin-seals')),
          matching: find.byWidgetPredicate((widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down),
        ),
      );
      await tester.tap(supplier);
      await tester.pumpAndSettle();
      expect(find.text('Quitar verificado').hitTestable(), findsOneWidget);
      expect(find.text('Quitar destacado').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
