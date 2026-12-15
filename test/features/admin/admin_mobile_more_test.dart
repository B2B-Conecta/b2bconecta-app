import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/theme_controller.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_nav.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/layout/admin_glass_detail_dialog.dart';
import 'package:motolink_pro_app/core/layout/admin_glass_menu.dart';
import 'package:motolink_pro_app/core/widgets/chat_conversation_widgets.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_destination.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_nav_badge.dart';
import 'package:motolink_pro_app/features/admin/admin_settings_hub.dart';
import 'package:motolink_pro_app/features/admin/admin_mobile_profile.dart';
import 'package:motolink_pro_app/features/commissions/admin_commission_settlements_panel.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/reputation/admin_order_ratings_panel.dart';
import 'package:motolink_pro_app/features/support/admin_support_tickets_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<Map<String, Object>> supportTickets;
  setUp(() {
    supportTickets = [
      _ticket('t1', 'Consulta de factura', 'abierto'),
      _ticket('t2', 'Actualizar datos', 'en_revision'),
      _ticket('t3', 'Pago verificado', 'cerrado'),
      for (var index = 0; index < 8; index++)
        _ticket('extra-$index', 'Reclamo de prueba $index', 'abierto'),
    ];
  });
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'test-key',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false, detectSessionInUri: false),
      httpClient: MockClient((request) async {
        final endpoint = request.url.pathSegments.last;
        final Object? payload = switch (endpoint) {
          'platform_settings' => const {'value': 0.05},
          'app_global_config' => const {'value_numeric': 123.45},
          'motoconecta_importer_commission_volume_context' => null,
          'commission_settlements' => [
              _cut('c1', 'Importadora Valencia', '2026-11-23', '2026-11-29',
                  'emitido', 100),
              _cut('c2', 'Mayorista de prueba', '2026-11-23', '2026-11-29',
                  'pagado', 55),
              _cut('c3', 'Corte anterior', '2026-11-16', '2026-11-22',
                  'emitido', 50),
            ],
          'list_admin_order_ratings' => [
              _review('r1', 'D9B21ABA-1111', 'Taller Uno', 5),
              _review('r2', 'FA6B6E4C-2222', 'Taller Dos', 4),
            ],
          'support_tickets' => supportTickets,
          _ => const [],
        };
        return http.Response(jsonEncode(payload), 200,
            request: request, headers: {'content-type': 'application/json'});
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  for (final width in [390.0, 1360.0]) {
    testWidgets('Soporte elige el filtro al entrar a $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(MainShellTabController.unregister);
      final mobile = width == 390;
      supportTickets = supportTickets.take(3).toList();

      final showingSupport = ValueNotifier(false);
      addTearDown(showingSupport.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: showingSupport,
            builder: (context, showing, _) => IndexedStack(
              index: showing ? 1 : 0,
              children: [
                const SizedBox.shrink(),
                AdminSupportTicketsPanel(
                  isActive: showing,
                  onMobileBack:
                      mobile ? () => showingSupport.value = false : null,
                ),
              ],
            ),
          ),
        ),
      ));
      showingSupport.value = true;
      await tester.pumpAndSettle();
      expect(find.text('Consulta de factura'), findsOneWidget);
      expect(find.text('Actualizar datos'), findsOneWidget);
      expect(find.text('Pago verificado'), findsNothing);
      expect(
          find.text(mobile ? 'Por atender' : 'Por atender (2)'), findsOneWidget);

      Future<void> selectFilter(String label) async {
        final filter = mobile
            ? find.descendant(
                of: find.byWidgetPredicate((widget) => widget is AdminMobileChips),
                matching: find.text(label),
              )
            : find.text(label);
        await tester.ensureVisible(filter);
        await tester.pumpAndSettle();
        await tester.tap(filter.hitTestable());
        await tester.pumpAndSettle();
      }

      await selectFilter('Todos');
      expect(find.text('Pago verificado'), findsOneWidget);
      supportTickets.removeAt(0);
      if (mobile) {
        unawaited(tester
            .widget<RefreshIndicator>(find.byType(RefreshIndicator))
            .onRefresh());
      } else {
        await tester.tap(find.byTooltip('Actualizar').hitTestable());
      }
      await tester.pumpAndSettle();
      expect(find.text('Consulta de factura'), findsNothing);
      expect(find.text('Actualizar datos'), findsOneWidget);
      expect(find.text('Pago verificado'), findsOneWidget);

      await selectFilter(mobile ? 'En revisión' : 'En revisión (1)');
      expect(find.text('Pago verificado'), findsNothing);
      showingSupport.value = false;
      await tester.pumpAndSettle();
      supportTickets.removeAt(0);
      showingSupport.value = true;
      await tester.pumpAndSettle();
      expect(find.text('Pago verificado'), findsOneWidget);
      expect(find.text('Actualizar datos'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.45)]) {
    testWidgets('Más navega a sus cuatro destinos y conserva filtros a $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(MainShellTabController.unregister);

      var signOutCalls = 0;
      final signOut = Completer<void>();
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: _PreviewShell(onSignOut: () {
          signOutCalls++;
          return signOut.future;
        }),
      ));
      Future<void> open(String title) async {
        await tester.tap(find.text('Más').hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('Gestión'), findsOneWidget);
        expect(find.text('Cuenta'), findsOneWidget);
        await tester.tap(find.text(title).hitTestable());
        await tester.pumpAndSettle();
      }

      await open('Soporte');
      expect(find.text('Consulta de factura'), findsOneWidget);
      expect(find.text('Por atender'), findsOneWidget);
      expect(find.text('Pago verificado'), findsNothing);
      await tester.tap(find.byTooltip('Más opciones de soporte').hitTestable());
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, 'Por atender').hitTestable(),
          findsOneWidget);
      await tester.tap(find.widgetWithText(MenuItemButton, 'Por atender'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Nuevo reclamo').hitTestable());
      await tester.pumpAndSettle();
      final category = find.byType(AdminGlassSelect<String>).hitTestable();
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(MenuItemButton, 'Pago').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Pago').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Cancelar').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Consulta de factura').hitTestable());
      await tester.pumpAndSettle();
      expect(
          tester.widget<Text>(find.text('Reclamo')).style?.color, Colors.white);
      expect(tester.widget<ChatComposer>(find.byType(ChatComposer)).mobileStyle,
          isTrue);
      await tester.tap(find.byTooltip('Opciones del reclamo'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(MenuItemButton, 'Datos del reclamo'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminGlassDetailDialog), findsOneWidget);
      await tester.tap(find.text('Entendido').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Volver').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todos').hitTestable());
      await tester.pumpAndSettle();
      final search = find.widgetWithText(TextField, 'Buscar reclamo…');
      final tickets = find.byType(CustomScrollView).hitTestable();
      await tester.drag(tickets, const Offset(0, -230));
      await tester.pumpAndSettle();
      expect(search.hitTestable(), findsNothing);
      await tester.tap(find.byTooltip('Abrir búsqueda de reclamos'));
      await tester.pumpAndSettle();
      await tester.enterText(search, 'Actualizar');
      await tester.pumpAndSettle();
      expect(find.text('Consulta de factura'), findsNothing);
      await tester.tap(find.byTooltip('Borrar búsqueda').hitTestable());
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.drag(tickets, const Offset(0, 380));
      await tester.pumpAndSettle();
      expect(search.hitTestable(), findsOneWidget);
      await tester.tap(find.text('En revisión').hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.text('Consulta de factura'), findsNothing);
      expect(find.text('Actualizar datos'), findsOneWidget);
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();

      await open('Comisiones');
      expect(find.text('Pendiente de cobro'), findsOneWidget);
      expect(find.text('REF 116.00'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Filtros de cortes').hitTestable());
      await tester.pumpAndSettle();
      final filters = find.byType(BottomSheet);
      expect(tester.takeException(), isNull, reason: 'Al abrir filtros');
      final supplier = find.byType(AdminGlassSelect<String?>).hitTestable();
      await tester.tap(supplier);
      await tester.pumpAndSettle();
      final option =
          find.widgetWithText(MenuItemButton, 'Importadora Valencia');
      expect(tester.takeException(), isNull, reason: 'Al abrir mayoristas');
      expect(option.hitTestable(), findsOneWidget);
      await tester.tap(option.hitTestable());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Al elegir mayorista');
      final applyFilters = find.text('Aplicar filtros');
      final scroll = find.descendant(
        of: filters,
        matching: find.byWidgetPredicate((widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down),
      );
      await tester.scrollUntilVisible(applyFilters.hitTestable(), 120,
          scrollable: scroll);
      expect(
          tester.getBottomLeft(filters).dy -
              tester.getBottomLeft(applyFilters).dy,
          lessThan(60));
      await tester.tap(applyFilters.hitTestable());
      await tester.pumpAndSettle();
      expect(filters, findsNothing);
      expect(tester.takeException(), isNull, reason: 'Al aplicar filtros');
      expect(find.text('Mayorista de prueba'), findsNothing);
      final clearFilters = find.widgetWithText(TextButton, 'Quitar filtros');
      expect(clearFilters, findsOneWidget);
      await tester.ensureVisible(clearFilters);
      await tester.pumpAndSettle();
      await tester.tap(clearFilters.hitTestable());
      await tester.pumpAndSettle();
      final period = find.text('23/11 – 29/11');
      await tester.ensureVisible(period);
      await tester.pumpAndSettle();
      await tester.tap(period.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('16/11 – 22/11 · 2026'));
      await tester.pumpAndSettle();
      expect(find.text('REF 58.00'), findsNWidgets(2));
      expect(find.text('Corte anterior'), findsOneWidget);
      expect(find.text('Importadora Valencia'), findsNothing);
      final incomeTab = find.text('Ingresos');
      await tester.ensureVisible(incomeTab);
      await tester.pumpAndSettle();
      await tester.tap(incomeTab.hitTestable());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Al abrir Ingresos');
      expect(find.text('Ingresos cobrados'), findsOneWidget);
      await tester.tap(find.text('Configuración').hitTestable());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Al abrir Configuración');
      expect(find.text('Configuración de comisiones'), findsOneWidget);
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();

      await open('Valoraciones');
      expect(tester.takeException(), isNull, reason: 'Al abrir Valoraciones');
      final ratingsHeader = find.byType(AdminMobileSectionHeader);
      expect(
          find.descendant(
              of: ratingsHeader,
              matching:
                  find.widgetWithText(TextField, 'Buscar pedido o negocio…')),
          findsOneWidget);
      await tester.tap(find.byTooltip('Filtrar valoraciones'));
      await tester.pumpAndSettle();
      expect(find.text('Tipo de valoración'), findsOneWidget);
      final done = find.widgetWithText(FilledButton, 'Listo');
      await tester.ensureVisible(done);
      await tester.pumpAndSettle();
      await tester.tap(done.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('4 estrellas').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('#D9B21ABA'), findsNothing);
      await tester.tap(find.text('#FA6B6E4C').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Detalle de valoración'), findsOneWidget);
      expect(find.byType(AdminGlassDetailDialog), findsOneWidget);
      expect(find.text('Ocultar comentario'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();

      await open('Perfil');
      expect(find.text('Perfil'), findsOneWidget);
      expect(find.text('MotoLink Operaciones'), findsOneWidget);
      expect(find.text('Cuenta activa'), findsOneWidget);
      final messenger = tester.binding.defaultBinaryMessenger;
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final copyRif = find.byTooltip('Copiar RIF');
      await tester.ensureVisible(copyRif);
      await tester.pumpAndSettle();
      await tester.tap(copyRif.hitTestable());
      await tester.pumpAndSettle();
      expect(copied, 'J-40512236-8');
      expect(find.text('RIF copiado'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Ver todos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver todos').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Datos completos'), findsOneWidget);
      expect(find.text('Av. Principal, local 8'), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar').hitTestable());
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Editar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Editar perfil'), findsOneWidget);
      expect(find.text('Cambiar foto'), findsOneWidget);
      expect(find.text('Restaurar iniciales'), findsOneWidget);
      final email = find.widgetWithText(TextField, 'Correo electrónico');
      expect(tester.widget<TextField>(email).readOnly, isTrue);
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      final controller = ThemeController.instance;
      addTearDown(() => controller.setMode(ThemeMode.light));
      expect(find.byTooltip('Activar modo oscuro').hitTestable(), findsNothing);
      expect(find.byTooltip('Activar modo claro').hitTestable(), findsNothing);
      final appearance = find.text('Apariencia');
      await tester.ensureVisible(appearance);
      await tester.pumpAndSettle();
      await tester.tap(appearance.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oscuro').hitTestable());
      await tester.pumpAndSettle();
      expect(controller.mode, ThemeMode.dark);
      await tester.tap(appearance.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Claro').hitTestable());
      await tester.pumpAndSettle();
      expect(controller.mode, ThemeMode.light);
      await tester.ensureVisible(find.text('Notificaciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Notificaciones').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Perfil'), findsNothing);
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      expect(find.text('Perfil'), findsOneWidget);

      await tester.ensureVisible(find.text('Seguridad'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seguridad').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Cambiar contraseña'), findsOneWidget);
      expect(find.text('Dispositivos y sesiones activas'), findsOneWidget);
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Comisiones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Comisiones').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Método de pago y cuenta asociada'), findsOneWidget);
      expect(find.text('Ver historial completo en Comisiones'), findsOneWidget);
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();

      final profileSignOut = find.ancestor(
        of: find.text('Cerrar sesión'),
        matching: find.byWidgetPredicate((widget) => widget is TextButton),
      );
      await tester.ensureVisible(profileSignOut);
      await tester.pumpAndSettle();
      expect(tester.getCenter(profileSignOut).dx,
          closeTo(tester.getCenter(find.byType(AdminMobileProfile)).dx, 1));
      await tester.tap(profileSignOut);
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(find.text('¿Seguro que deseas salir de este dispositivo?'),
          findsOneWidget);
      expect(signOutCalls, 0);
      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(signOutCalls, 0);
      expect(find.text('Perfil'), findsOneWidget);

      await open('Cerrar sesión');
      final confirm = find.widgetWithText(FilledButton, 'Cerrar sesión');
      await tester.tap(confirm);
      await tester.pump();
      expect(signOutCalls, 1);
      final busyButton = find.widgetWithText(FilledButton, 'Cerrando sesión…');
      expect(tester.widget<FilledButton>(busyButton).onPressed, isNull);
      signOut.complete();
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(signOutCalls, 1);
      expect(tester.takeException(), isNull);
    });
  }
}

Map<String, Object> _ticket(String id, String title, String status) => {
      'id': id,
      'subject': title,
      'status': status,
      'author_role': 'aliado',
      'creator': {'business_name': 'Taller de prueba'},
    };

Map<String, Object> _review(String id, String group, String store, int stars) =>
    {
      'id': id,
      'checkout_group_id': group,
      'aliado_name': store,
      'overall_stars': stars,
      'comment': 'Buena comunicación',
      'rater_role': 'aliado',
    };

Map<String, Object> _cut(String id, String store, String start, String end,
        String status, num total) =>
    {
      'id': id,
      'importador_id': store,
      'period_start': start,
      'period_end': end,
      'total_commission_usd': total,
      'status': status,
      'importador': {'business_name': store},
    };

class _PreviewShell extends StatefulWidget {
  const _PreviewShell({required this.onSignOut});

  final Future<void> Function() onSignOut;

  @override
  State<_PreviewShell> createState() => _PreviewShellState();
}

class _PreviewShellState extends State<_PreviewShell> {
  var _page = 0;
  var _settings = false;

  void _back() => setState(() {
        _page = 0;
        _settings = false;
      });

  @override
  Widget build(BuildContext context) {
    Widget frame(String title, Widget child) => Column(children: [
          AdminMobileSectionHeader(title: title, onBack: _back),
          Expanded(child: child),
        ]);
    return Scaffold(
      extendBody: true,
      body: _settings
          ? AdminSettingsHub(
              onMobileBack: _back,
              onSignOut: widget.onSignOut,
              accountProfile: const ProfileModel(
                id: 'admin-profile',
                role: 'administrador',
                businessName: 'MotoLink Operaciones',
                accountAccessStatus: 'active',
                rif: 'J-40512236-8',
                phone: '0412 555 0182',
                estado: 'Miranda',
                ciudad: 'Caracas',
                direccion: 'Av. Principal, local 8',
                email: 'admin@ejemplo.test',
              ),
            )
          : switch (_page) {
              3 => AdminOrderRatingsPanel(mobile: true, onMobileBack: _back),
              4 => frame(
                  'Comisiones',
                  const AdminCommissionSettlementsPanel(
                      viewerRole: 'administrador', mobile: true)),
              6 => AdminSupportTicketsPanel(onMobileBack: _back),
              _ => const SizedBox.shrink(),
            },
      bottomNavigationBar: AdminMobileNav(
        currentIndex: _page,
        accountSelected: _settings,
        destinations: [
          for (final label in [
            'Inicio',
            'Pedidos',
            'Reportes',
            'Valoraciones',
            'Comisiones',
            'Usuarios',
            'Soporte'
          ])
            ShellDestination(
                icon: Icons.home,
                selectedIcon: Icons.home,
                title: label,
                label: label,
                badgeKey: label),
        ],
        onSelect: (index) => setState(() {
          _page = index;
          _settings = false;
        }),
        onOpenAccountMenu: () => setState(() => _settings = true),
        onSignOut: widget.onSignOut,
        resolveNavBadge: (key) =>
            key == 'Soporte' ? const ShellNavBadge.count(3) : null,
      ),
    );
  }
}
