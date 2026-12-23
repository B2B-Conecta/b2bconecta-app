import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/features/catalog/store_supplier_chat.dart';
import 'package:motolink_pro_app/features/logistics/importer_order_shipping_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_expandable_order_card.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_web_section_bar.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_ops_pipeline.dart';
import 'package:motolink_pro_app/features/orders/admin/transaction_request_admin_sections.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_order_detail_view.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_order_web_section.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_expandable_order_card.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_tracking_summary.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_web_section.dart';
import 'package:motolink_pro_app/features/orders/shared/courier_timeline_widget.dart';
import 'package:motolink_pro_app/features/orders/shared/order_web_section_bar.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_filter_utils.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _makeOrder({
  String id = 'req-1',
  String checkoutGroupId = 'grp-1',
  String ownerId = 'imp-1',
  String ownerBusinessName = 'Distribuidora Andina',
  String aliadoId = 'ali-1',
  String? aliadoBusinessName = 'Repuestos El Rayo CA',
  String? aliadoRif = 'J-31245678-9',
  String? aliadoPhone = '+58 412 555 0199',
  String? aliadoDireccion = 'Av. Principal #45, Taller El Rayo',
  String? aliadoEstado = 'Carabobo',
  String? aliadoCiudad = 'Valencia',
  String status = TransactionRequestStatus.enTransito,
  String? productName = 'Kit de arrastre 428H',
  String? productSku = 'KIT-428H',
  String? adminRutaMapsUrl = 'https://maps.google.com/?q=10.16,-68.0',
  DateTime? createdAt,
  DateTime? facturaB2bLiberadaAt,
  bool? shippingIncluded = true,
  double? shippingCostUsd = 18.0,
  String? pickupDireccion = 'Galpón 4, Zona Industrial Boleíta, Miranda',
  String? carrierCompanyNameSnapshot = 'Fletes B2B Express',
}) {
  return TransactionRequestModel(
    id: id,
    checkoutGroupId: checkoutGroupId,
    productId: 'prod-1',
    aliadoId: aliadoId,
    ownerId: ownerId,
    cantidad: 4,
    precioUnitarioProveedor: 60,
    precioUnitarioAliado: 66,
    precioTotal: 264,
    precioBaseAliadoTotal: 264,
    status: status,
    createdAt: createdAt ?? DateTime.utc(2026, 6, 15, 14, 0),
    productName: productName,
    productSku: productSku,
    ownerBusinessName: ownerBusinessName,
    ownerEstado: 'Miranda',
    aliadoBusinessName: aliadoBusinessName,
    aliadoRif: aliadoRif,
    aliadoPhone: aliadoPhone,
    aliadoDireccion: aliadoDireccion,
    aliadoEstado: aliadoEstado,
    aliadoCiudad: aliadoCiudad,
    tasaBcvAplicada: 60,
    adminRutaMapsUrl: adminRutaMapsUrl,
    facturaB2bLiberadaAt: facturaB2bLiberadaAt,
    shippingIncluded: shippingIncluded,
    shippingCostUsd: shippingCostUsd,
    atEnPreparacion: DateTime.utc(2026, 6, 15, 15, 0),
    atPedidoListo: DateTime.utc(2026, 6, 15, 16, 0),
    atEnTransito: DateTime.utc(2026, 6, 15, 17, 0),
    pickupLabel: 'Almacén Boleíta',
    pickupDireccion: pickupDireccion,
    carrierCompanyNameSnapshot: carrierCompanyNameSnapshot,
  );
}

Widget _wrap(
  Widget child, {
  Size size = const Size(1280, 900),
  ThemeMode themeMode = ThemeMode.light,
  bool scrollable = true,
}) {
  return MaterialApp(
    theme: ThemeData.light(useMaterial3: true).copyWith(
      extensions: const <ThemeExtension<dynamic>>[B2BThemeExtension.light],
    ),
    darkTheme: ThemeData.dark(useMaterial3: true).copyWith(
      extensions: const <ThemeExtension<dynamic>>[B2BThemeExtension.dark],
    ),
    themeMode: themeMode,
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: Scaffold(
        body: scrollable ? SingleChildScrollView(child: child) : child,
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  group('Admin Web section selector (marcadores)', () {
    test('maps every OrderNotificationSection to the right Admin Web tab', () {
      expect(
        adminOrderWebSectionForNotification(OrderNotificationSection.tracking),
        AdminOrderWebSection.tracking,
      );
      expect(
        adminOrderWebSectionForNotification(
          OrderNotificationSection.reservation,
        ),
        AdminOrderWebSection.reservation,
      );
      expect(
        adminOrderWebSectionForNotification(OrderNotificationSection.invoice),
        AdminOrderWebSection.documentsAndPayments,
      );
      expect(
        adminOrderWebSectionForNotification(OrderNotificationSection.payment),
        AdminOrderWebSection.documentsAndPayments,
      );
      expect(
        adminOrderWebSectionForNotification(OrderNotificationSection.incidents),
        AdminOrderWebSection.closing,
      );
      expect(
        adminOrderWebSectionForNotification(null),
        isNull,
      );
    });

    testWidgets(
      'Admin Web shows header + section bar, one section at a time, switches cleanly and preserves active tab on provider switch',
      (tester) async {
        final lineA = _makeOrder(
          id: 'req-a',
          ownerId: 'imp-a',
          ownerBusinessName: 'Mayorista Alfa',
          productName: 'Bujía Iridium CR8EIX',
        );
        final lineB = _makeOrder(
          id: 'req-b',
          ownerId: 'imp-b',
          ownerBusinessName: 'Mayorista Beta',
          productName: 'Cadena Reforzada 520',
        );

        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            AdminExpandableOrderCard(
              request: lineA,
              checkoutGroupLines: [lineA, lineB],
              expanded: true,
              workspaceDetail: true,
              onToggle: () {},
              statusLabel: 'En tránsito',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Selector de marcadores visible en Admin Web con todas las etiquetas.
        expect(find.byType(AdminOrderWebSectionBar), findsOneWidget);
        expect(find.text('Seguimiento'), findsWidgets);
        expect(find.text('Productos'), findsOneWidget);
        expect(find.text('Reserva'), findsOneWidget);
        expect(find.text('Documentos y pagos'), findsOneWidget);
        expect(find.text('Cierre'), findsOneWidget);

        // En «Seguimiento» NO existe el bloque redundante de partidas.
        expect(find.text('Partidas de este proveedor'), findsNothing);
        expect(find.text('Partidas del pedido'), findsNothing);

        // Una sección a la vez: la sección «Productos» aparece al elegir su marcador.
        await tester.tap(find.text('Productos'));
        await tester.pumpAndSettle();
        expect(find.text('Bujía Iridium CR8EIX'), findsWidgets);

        // Al cambiar de proveedor dentro del mismo pedido, conserva el marcador activo («Productos»).
        await tester.tap(find.text('Mayorista Beta'));
        await tester.pumpAndSettle();
        expect(find.text('Cadena Reforzada 520'), findsWidgets);
        Future<void> checkStage(String label, int stage) async {
          await tester.tap(find.text(label).hitTestable().first);
          await tester.pumpAndSettle();
          expect(
              tester
                  .widget<AdminOrderOpsPipeline>(
                      find.byType(AdminOrderOpsPipeline))
                  .visibleStageIndices,
              {stage});
          expect(tester.takeException(), isNull);
        }

        await checkStage('Reserva', 1);
        await checkStage('Documentos y pagos', 2);
        await checkStage('Venta al minorista', 4);
        await checkStage('Transporte', 3);
        await checkStage('Cierre', 5);
        expect(find.text('Control de cierre'), findsOneWidget);
        await checkStage('Factura liberada', 4);
      },
    );

    testWidgets(
      'Admin Web deep-link selects matching section on targetSection update and scrolls pills on narrow Web (780px) without overflow',
      (tester) async {
        final order = _makeOrder(status: TransactionRequestStatus.entregado);
        await tester.binding.setSurfaceSize(const Size(780, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            AdminExpandableOrderCard(
              request: order,
              checkoutGroupLines: [order],
              expanded: true,
              workspaceDetail: true,
              onToggle: () {},
              statusLabel: 'Entregado',
              targetSection: OrderNotificationSection.payment,
              targetSectionSerial: 1,
            ),
            size: const Size(780, 860),
            themeMode: ThemeMode.dark,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AdminOrderWebSectionBar), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Al recibir un aviso hacia incidencias/cierre, cambia al marcador «Cierre».
        await tester.pumpWidget(
          _wrap(
            AdminExpandableOrderCard(
              request: order,
              checkoutGroupLines: [order],
              expanded: true,
              workspaceDetail: true,
              onToggle: () {},
              statusLabel: 'Entregado',
              targetSection: OrderNotificationSection.incidents,
              targetSectionSerial: 2,
            ),
            size: const Size(780, 860),
            themeMode: ThemeMode.dark,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Cierre'), findsWidgets);
        // En «Cierre» NO se renderiza la sección «Productos» ni el stepper de seguimiento.
        expect(find.text('Kit de arrastre 428H'), findsNothing);
      },
    );

    testWidgets(
      'Admin Mobile workspace does NOT render AdminOrderWebSectionBar',
      (tester) async {
        final order = _makeOrder();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            AdminExpandableOrderCard(
              request: order,
              checkoutGroupLines: [order],
              expanded: true,
              workspaceDetail: true,
              mobileWorkspace: true,
              onToggle: () {},
              statusLabel: 'En tránsito',
            ),
            size: const Size(390, 844),
            scrollable: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AdminOrderWebSectionBar), findsNothing);
      },
    );
  });

  group(
    'Importer privacy, tracking cleanup & shipping controls removal (Web & Mobile)',
    () {
      testWidgets(
        'ImporterOrderTrackingSummary omits redundant Partidas list',
        (tester) async {
          final order = _makeOrder();
          await tester.pumpWidget(
            _wrap(
              ImporterOrderTrackingSummary(
                lines: [order],
                uid: 'imp-1',
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Partidas'), findsNothing);
          expect(find.text('Partidas del pedido'), findsNothing);
          expect(find.textContaining('En camino'), findsWidgets);
        },
      );

      testWidgets(
        'CourierTimelineWidget hides Ruta en Maps and retailer wording for Importador on mediated orders',
        (tester) async {
          final order = _makeOrder(
            status: TransactionRequestStatus.enTransito,
            adminRutaMapsUrl: 'https://maps.google.com/?q=10.16,-68.0',
          );
          await tester.pumpWidget(
            _wrap(
              CourierTimelineWidget(
                request: order,
                viewerRole: AppHomeRole.importador,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Ruta en Maps'), findsNothing);
          expect(find.textContaining('tienda minorista'), findsNothing);
        },
      );

      testWidgets(
        'TransactionRequestAliadoContactSection shows B2B Conecta without Aliado PII/copy/Maps on mediated orders, preserves historical',
        (tester) async {
          final mediated = _makeOrder();
          await tester.pumpWidget(
            _wrap(TransactionRequestAliadoContactSection(request: mediated)),
          );
          await tester.pumpAndSettle();

          expect(find.text('B2B Conecta'), findsOneWidget);
          expect(find.textContaining('Repuestos El Rayo'), findsNothing);
          expect(find.textContaining('J-31245678-9'), findsNothing);
          expect(find.textContaining('412 555 0199'), findsNothing);
          expect(find.textContaining('Av. Principal #45'), findsNothing);
          expect(find.textContaining('Maps'), findsNothing);

          final historical = _makeOrder(
            status: TransactionRequestStatus.entregado,
            createdAt: DateTime.utc(2025, 1, 10),
            facturaB2bLiberadaAt: DateTime.utc(2025, 1, 11),
          );
          expect(historical.esPedidoHistoricoPreMediacion, isTrue);
          await tester.pumpWidget(
            _wrap(TransactionRequestAliadoContactSection(request: historical)),
          );
          await tester.pumpAndSettle();

          expect(find.textContaining('Repuestos El Rayo'), findsOneWidget);
        },
      );

      test(
        'TransactionRequestFilterUtils ignores Aliado name/RIF when includeAliadoIdentity is false',
        () {
          final mediated = _makeOrder();
          expect(
            TransactionRequestFilterUtils.matchesSearch(
              mediated,
              'El Rayo',
              includeAliadoIdentity: false,
            ),
            isFalse,
          );
          expect(
            TransactionRequestFilterUtils.matchesSearch(
              mediated,
              'J-31245678-9',
              includeAliadoIdentity: false,
            ),
            isFalse,
          );
          expect(
            TransactionRequestFilterUtils.matchesSearch(
              mediated,
              'B2B Conecta',
              includeAliadoIdentity: false,
            ),
            isTrue,
          );
          expect(
            TransactionRequestFilterUtils.matchesSearch(
              mediated,
              'KIT-428H',
              includeAliadoIdentity: false,
            ),
            isTrue,
          );
        },
      );

      test(
        'StoreSupplierThread masks aliadoName & logo as B2B Conecta when viewer is importador',
        () {
          const thread = StoreSupplierThread(
            id: 't-1',
            aliadoId: 'ali-1',
            importadorId: 'imp-1',
            aliadoName: 'Repuestos El Rayo CA',
            importadorName: 'Distribuidora Andina',
            aliadoLogo: 'logos/el-rayo.png',
          );
          expect(thread.titleFor('imp-1'), 'B2B Conecta');
          expect(thread.logoFor('imp-1'), isNull);
        },
      );

      testWidgets(
        'ImporterOrderShippingSection never shows Envío incluido / Cobro adicional controls on mediated orders, preserves historical',
        (tester) async {
          final mediated = _makeOrder(
            status: TransactionRequestStatus.pendiente,
            shippingIncluded: false,
            shippingCostUsd: 15,
            carrierCompanyNameSnapshot: null,
          );
          await tester.pumpWidget(
            _wrap(ImporterOrderShippingSection(lines: [mediated])),
          );
          await tester.pumpAndSettle();

          expect(find.byType(Switch), findsNothing);
          expect(find.text('Envío incluido'), findsNothing);
          expect(find.text('Cobro adicional de flete'), findsNothing);
          expect(find.text('Guardar flete'), findsNothing);
          expect(find.textContaining('B2B Conecta'), findsWidgets);

          final historical = _makeOrder(
            status: TransactionRequestStatus.entregado,
            createdAt: DateTime.utc(2025, 1, 10),
            facturaB2bLiberadaAt: DateTime.utc(2025, 1, 11),
            shippingIncluded: false,
            shippingCostUsd: 15,
            carrierCompanyNameSnapshot: null,
          );
          expect(historical.esPedidoHistoricoPreMediacion, isTrue);
          await tester.pumpWidget(
            _wrap(ImporterOrderShippingSection(lines: [historical])),
          );
          await tester.pumpAndSettle();

          // En histórico cerrado muestra el resumen histórico de flete (sin edición porque ya cerró).
          expect(find.textContaining('Flete adicional'), findsOneWidget);
        },
      );

      testWidgets(
        'ImporterExpandableOrderCard hides Costo de envío / Coordinación de envío & Aliado PII in Web and Mobile for mediated orders',
        (tester) async {
          final mediated = _makeOrder(
            status: TransactionRequestStatus.enPreparacion,
          );

          // Web (1280px)
          await tester.binding.setSurfaceSize(const Size(1280, 900));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.pumpWidget(
            _wrap(
              ImporterExpandableOrderCard(
                request: mediated,
                checkoutGroupLines: [mediated],
                expanded: true,
                workspaceDetail: true,
                onToggle: () {},
                statusLabel: 'En preparación',
                deliveryActions:
                    ImporterOrderShippingSection(lines: [mediated]),
              ),
              size: const Size(1280, 900),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Costo de envío'), findsNothing);
          expect(find.text('Envío incluido'), findsNothing);
          expect(find.text('Cobro adicional de flete'), findsNothing);
          expect(find.textContaining('Repuestos El Rayo'), findsNothing);
          expect(find.textContaining('J-31245678-9'), findsNothing);
          expect(find.textContaining('412 555 0199'), findsNothing);
          expect(find.textContaining('Av. Principal #45'), findsNothing);
          expect(find.textContaining('B2B Conecta'), findsWidgets);
          expect(find.text('Retiro'), findsOneWidget);
          // Retiro autorizado vive en el marcador «Retiro».
          await tester.tap(find.text('Reserva'));
          await tester.pumpAndSettle();
          expect(find.text('Reserva de mercancía'), findsOneWidget);
          await tester.tap(find.text('Retiro'));
          await tester.pumpAndSettle();
          expect(find.text('Punto de retiro: Almacén Boleíta'), findsOneWidget);
          expect(
            find.textContaining('Galpón 4, Zona Industrial Boleíta'),
            findsOneWidget,
          );
          expect(find.textContaining('Fletes B2B Express'), findsOneWidget);

          // Móvil (390px)
          await tester.binding.setSurfaceSize(const Size(390, 844));
          await tester.pumpWidget(
            _wrap(
              ImporterExpandableOrderCard(
                request: mediated,
                checkoutGroupLines: [mediated],
                expanded: true,
                workspaceDetail: true,
                mobileLayout: true,
                onToggle: () {},
                statusLabel: 'En preparación',
                deliveryActions:
                    ImporterOrderShippingSection(lines: [mediated]),
              ),
              size: const Size(390, 844),
              scrollable: false,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Coordinación de envío'), findsNothing);
          expect(find.text('Costo de envío'), findsNothing);
          expect(find.text('Envío incluido'), findsNothing);
          expect(find.text('Cobro adicional de flete'), findsNothing);
          expect(find.textContaining('Repuestos El Rayo'), findsNothing);
          expect(find.textContaining('J-31245678-9'), findsNothing);
          expect(find.textContaining('412 555 0199'), findsNothing);
          expect(find.textContaining('Av. Principal #45'), findsNothing);
          await tester.scrollUntilVisible(
            find.text('Contacto'),
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('B2B Conecta'), findsWidgets);
        },
      );
    },
  );

  group('Aliado & Importador Web folder markers', () {
    test('maps OrderNotificationSection to Aliado and Importador tabs', () {
      expect(
        aliadoOrderWebSectionForNotification(OrderNotificationSection.tracking),
        AliadoOrderWebSection.tracking,
      );
      expect(
        aliadoOrderWebSectionForNotification(OrderNotificationSection.payment),
        AliadoOrderWebSection.payment,
      );
      expect(
        aliadoOrderWebSectionForNotification(OrderNotificationSection.invoice),
        AliadoOrderWebSection.payment,
      );
      expect(
        aliadoOrderWebSectionForNotification(OrderNotificationSection.chat),
        isNull,
      );
      expect(
        importerOrderWebSectionForNotification(
          OrderNotificationSection.reservation,
        ),
        ImporterOrderWebSection.tracking,
      );
      expect(
        importerOrderWebSectionForNotification(
            OrderNotificationSection.invoice),
        ImporterOrderWebSection.payment,
      );
      expect(importerOrderHasPickupSection(_makeOrder()), isTrue);
      expect(
        importerOrderHasPickupSection(
          _makeOrder(pickupDireccion: null, carrierCompanyNameSnapshot: null),
        ),
        isTrue, // still has pickupLabel from fixture
      );
    });

    testWidgets(
      'Aliado Web shows folder markers, one section at a time, and deep-links to Factura y pago',
      (tester) async {
        final order = _makeOrder();
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            AliadoOrderDetailView(
              lines: [order],
              summary: const Text('Resumen pedido'),
              sectionsBuilder: (context, lines, index, total) {
                return const AliadoOrderDetailSections(
                  payment: Text('Panel pago aliado'),
                  paymentStatus: 'Condición de cobro demo',
                );
              },
              targetSection: OrderNotificationSection.payment,
              targetSectionSerial: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(OrderWebSectionBar<AliadoOrderWebSection>),
            findsOneWidget);
        expect(find.text('Seguimiento'), findsWidgets);
        expect(find.text('Factura y pago'), findsWidgets);
        expect(find.text('Entrega'), findsOneWidget);
        expect(find.text('Panel pago aliado'), findsOneWidget);
        expect(find.text('Kit de arrastre 428H'), findsNothing);

        await tester.tap(find.text('Productos'));
        await tester.pumpAndSettle();
        expect(find.text('Kit de arrastre 428H'), findsWidgets);
        expect(find.text('Panel pago aliado'), findsNothing);
        await tester.tap(find.text('Entrega').hitTestable().first);
        await tester.pumpAndSettle();
        expect(find.text('Estado de entrega'), findsOneWidget);
      },
    );

    testWidgets(
      'Importer Web folder shows markers, keeps Seguimiento by default, opens Retiro, and respects payment deep-link',
      (tester) async {
        final order = _makeOrder(
          status: TransactionRequestStatus.enPreparacion,
        );
        await tester.binding.setSurfaceSize(const Size(780, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            ImporterExpandableOrderCard(
              request: order,
              checkoutGroupLines: [order],
              expanded: true,
              workspaceDetail: true,
              onToggle: () {},
              statusLabel: 'En preparación',
              expandedFooter: const Text('Factura proveedor demo'),
            ),
            size: const Size(780, 860),
            themeMode: ThemeMode.dark,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byType(OrderWebSectionBar<ImporterOrderWebSection>),
          findsOneWidget,
        );
        expect(find.text('Seguimiento'), findsWidgets);
        expect(find.text('Factura y cobro'), findsOneWidget);
        expect(find.text('Retiro'), findsOneWidget);
        expect(find.text('Factura proveedor demo'), findsNothing);

        await tester.tap(find.text('Retiro'));
        await tester.pumpAndSettle();
        expect(find.text('Punto de retiro: Almacén Boleíta'), findsOneWidget);

        await tester.pumpWidget(
          _wrap(
            ImporterExpandableOrderCard(
              request: order,
              checkoutGroupLines: [order],
              expanded: true,
              workspaceDetail: true,
              onToggle: () {},
              statusLabel: 'En preparación',
              expandedFooter: const Text('Factura proveedor demo'),
              targetSection: OrderNotificationSection.payment,
              targetSectionSerial: 2,
            ),
            size: const Size(780, 860),
            themeMode: ThemeMode.dark,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Factura proveedor demo'), findsOneWidget);
        expect(find.text('Punto de retiro: Almacén Boleíta'), findsNothing);
      },
    );

    testWidgets(
      'Importer mobileLayout does not render Web folder markers',
      (tester) async {
        final order = _makeOrder();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            ImporterExpandableOrderCard(
              request: order,
              checkoutGroupLines: [order],
              expanded: true,
              workspaceDetail: true,
              mobileLayout: true,
              onToggle: () {},
              statusLabel: 'En tránsito',
            ),
            size: const Size(390, 844),
            scrollable: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byType(OrderWebSectionBar<ImporterOrderWebSection>),
          findsNothing,
        );
      },
    );
  });
}
