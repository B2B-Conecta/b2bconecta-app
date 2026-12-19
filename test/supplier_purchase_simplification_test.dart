import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_flow_blocks.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_ops_pipeline.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_provider_selector.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_reservation_section.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_supplier_payment_condition_section.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_b2b_pago_comprobante_section.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_invoice_section.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_payment_status.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_reservation_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_message_audience.dart';
import 'package:motolink_pro_app/features/orders/shared/order_motolink_thread_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_reservation_proposal.dart';
import 'package:motolink_pro_app/features/orders/shared/order_supplier_payment_submission.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_message_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

TransactionRequestModel _makeLine({
  required String id,
  String ownerId = 'imp-a',
  String ownerName = 'Repuestos Alfa C.A.',
  String aliadoId = 'aliado-1',
  String checkoutGroupId = 'grp-multi-1',
  String status = TransactionRequestStatus.enPreparacion,
  DateTime? reservaConfirmadaAt,
  DateTime? reservaVenceAt,
  String? reservaPropuestaId,
  String? reservaPropuestaEstado,
  DateTime? reservaPropuestaVenceAt,
  DateTime? reservaPropuestaRespondidaAt,
  String? reservaPropuestaRechazoNota,
  String? proveedorFacturaStoragePath,
  String? proveedorFacturaFileName,
  DateTime? proveedorFacturaSubmittedAt,
  String? proveedorFacturaUploadedBy,
  String? proveedorFacturaUploadedByRole,
  DateTime? proveedorFacturaRevisadaAt,
  String? proveedorPagoCondicion,
  String? proveedorPagoHito,
  DateTime? proveedorPagoConfirmadoAt,
  String? proveedorPagoComprobanteStoragePath,
  String? proveedorPagoComprobanteFileName,
  String? proveedorPagoSubmissionId,
  String? proveedorPagoRevisionEstado,
  DateTime? proveedorPagoRevisionAt,
  String? proveedorPagoRevisionNota,
  String? facturaB2bStoragePath,
  DateTime? facturaB2bLiberadaAt,
}) {
  return TransactionRequestModel(
    id: id,
    aliadoId: aliadoId,
    productId: 'prod-$id',
    ownerId: ownerId,
    ownerBusinessName: ownerName,
    aliadoBusinessName: 'Taller Moto Ruices C.A.',
    checkoutGroupId: checkoutGroupId,
    status: status,
    cantidad: 2,
    precioUnitarioProveedor: 50,
    precioUnitarioAliado: 60,
    precioTotal: 100,
    precioBaseAliadoTotal: 120,
    productName: 'Repuesto $id',
    reservaConfirmadaAt: reservaConfirmadaAt,
    reservaVenceAt: reservaVenceAt,
    reservaPropuestaId: reservaPropuestaId,
    reservaPropuestaEstado: reservaPropuestaEstado,
    reservaPropuestaVenceAt: reservaPropuestaVenceAt,
    reservaPropuestaRespondidaAt: reservaPropuestaRespondidaAt,
    reservaPropuestaRechazoNota: reservaPropuestaRechazoNota,
    proveedorFacturaStoragePath: proveedorFacturaStoragePath,
    proveedorFacturaFileName: proveedorFacturaFileName,
    proveedorFacturaSubmittedAt: proveedorFacturaSubmittedAt,
    proveedorFacturaUploadedBy: proveedorFacturaUploadedBy,
    proveedorFacturaUploadedByRole: proveedorFacturaUploadedByRole,
    proveedorFacturaRevisadaAt: proveedorFacturaRevisadaAt,
    proveedorPagoCondicion: proveedorPagoCondicion,
    proveedorPagoHito: proveedorPagoHito,
    proveedorPagoConfirmadoAt: proveedorPagoConfirmadoAt,
    proveedorPagoComprobanteStoragePath: proveedorPagoComprobanteStoragePath,
    proveedorPagoComprobanteFileName: proveedorPagoComprobanteFileName,
    proveedorPagoSubmissionId: proveedorPagoSubmissionId,
    proveedorPagoRevisionEstado: proveedorPagoRevisionEstado,
    proveedorPagoRevisionAt: proveedorPagoRevisionAt,
    proveedorPagoRevisionNota: proveedorPagoRevisionNota,
    facturaB2bStoragePath: facturaB2bStoragePath,
    facturaB2bLiberadaAt: facturaB2bLiberadaAt,
  );
}

Widget _wrapThemed(
  Widget child, {
  Brightness brightness = Brightness.light,
  Size size = const Size(1280, 820),
}) {
  final isDark = brightness == Brightness.dark;
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      theme: (isDark
              ? ThemeData.dark(useMaterial3: true)
              : ThemeData.light(useMaterial3: true))
          .copyWith(
        extensions: [
          isDark ? B2BThemeExtension.dark : B2BThemeExtension.light,
        ],
      ),
      home: Scaffold(body: SingleChildScrollView(child: child)),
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

  group('1. Reserva — convención America/Caracas, único campo, tarjeta chat y bloqueo', () {
    test('convierte fecha calendario a 23:59:59 America/Caracas (UTC-4) con ida y vuelta exacta', () {
      final date = DateTime(2026, 12, 24);
      final expiresUtc = OrderReservationProposal.caracasEndOfDayUtc(date);
      expect(expiresUtc, DateTime.utc(2026, 12, 25, 3, 59, 59));
      final back = OrderReservationProposal.caracasCalendarDateFromUtc(expiresUtc);
      expect(back, DateTime(2026, 12, 24));
      expect(OrderReservationProposal.toIsoDate(date), '2026-12-24');
    });

    test('codec parsea tarjeta de propuesta y limpia marcador interno en previews', () {
      const body =
          'Propuesta de reserva · vence 24/12/2026 [reserva_propuesta:11111111-2222-3333-4444-555555555555]';
      final parsed = OrderReservationProposalCodec.parse(body);
      expect(parsed, isNotNull);
      expect(parsed!.proposalId, '11111111-2222-3333-4444-555555555555');
      expect(parsed.fallbackDateLabel, '24/12/2026');
      expect(
        OrderReservationProposalCodec.cleanPreview(body),
        'Propuesta de reserva · vence 24/12/2026',
      );
    });

    testWidgets('Admin muestra un único campo editable (sin nota ni vigencia cotización)', (tester) async {
      final line = _makeLine(id: 'req-1');
      await tester.pumpWidget(_wrapThemed(AdminOrderReservationSection(lines: [line])));

      expect(find.text('Fecha de vencimiento de la reserva'), findsOneWidget);
      expect(find.text('Guardar y enviar propuesta'), findsOneWidget);
      expect(find.textContaining('Nota de reserva'), findsNothing);
      expect(find.textContaining('Vigencia cotización'), findsNothing);
    });

    testWidgets('Admin bloquea la fecha en solo lectura cuando el importador acepta y sigue vigente', (tester) async {
      final futureVence = OrderReservationProposal.caracasEndOfDayUtc(
        DateTime.now().add(const Duration(days: 5)),
      );
      final line = _makeLine(
        id: 'req-1',
        reservaConfirmadaAt: DateTime.now().toUtc(),
        reservaVenceAt: futureVence,
        reservaPropuestaId: 'prop-1',
        reservaPropuestaEstado: OrderReservationProposalStatus.aceptada,
        reservaPropuestaVenceAt: futureVence,
        reservaPropuestaRespondidaAt: DateTime.now().toUtc(),
      );
      await tester.pumpWidget(_wrapThemed(AdminOrderReservationSection(lines: [line])));

      expect(find.text('Reserva aceptada por el importador'), findsOneWidget);
      expect(find.textContaining('bloqueado en solo lectura'), findsOneWidget);
      expect(find.text('Guardar y enviar propuesta'), findsNothing);
      expect(find.text('Enviar propuesta actualizada'), findsNothing);
    });

    testWidgets('Admin conserva flujo de reconfirmación cuando la reserva aceptada vence', (tester) async {
      final pastVence = DateTime.now().toUtc().subtract(const Duration(days: 2));
      final line = _makeLine(
        id: 'req-1',
        reservaConfirmadaAt: pastVence.subtract(const Duration(days: 3)),
        reservaVenceAt: pastVence,
        reservaPropuestaId: 'prop-old',
        reservaPropuestaEstado: OrderReservationProposalStatus.aceptada,
        reservaPropuestaVenceAt: pastVence,
      );
      await tester.pumpWidget(_wrapThemed(AdminOrderReservationSection(lines: [line])));

      expect(find.textContaining('Reserva vencida'), findsOneWidget);
      expect(find.text('Enviar reconfirmación al importador'), findsOneWidget);
    });

    testWidgets('Admin conserva respuesta de rechazo y permite proponer otra fecha', (tester) async {
      final futureVence = OrderReservationProposal.caracasEndOfDayUtc(
        DateTime.now().add(const Duration(days: 4)),
      );
      final line = _makeLine(
        id: 'req-1',
        reservaPropuestaId: 'prop-rej',
        reservaPropuestaEstado: OrderReservationProposalStatus.rechazada,
        reservaPropuestaVenceAt: futureVence,
        reservaPropuestaRespondidaAt: DateTime.now().toUtc(),
        reservaPropuestaRechazoNota: 'Solo reservamos por 48 horas',
      );
      await tester.pumpWidget(_wrapThemed(AdminOrderReservationSection(lines: [line])));

      expect(find.textContaining('Propuesta rechazada por el importador'), findsOneWidget);
      expect(find.textContaining('Solo reservamos por 48 horas'), findsOneWidget);
      expect(find.text('Enviar nueva propuesta'), findsOneWidget);
    });

    testWidgets('Chat privado muestra tarjeta persistida: solo la propuesta vigente es accionable', (tester) async {
      final future1 = OrderReservationProposal.caracasEndOfDayUtc(
        DateTime.now().add(const Duration(days: 3)),
      );
      final future2 = OrderReservationProposal.caracasEndOfDayUtc(
        DateTime.now().add(const Duration(days: 6)),
      );
      const idOld = '11111111-1111-1111-1111-111111111111';
      const idCur = '22222222-2222-2222-2222-222222222222';
      final line = _makeLine(id: 'req-1', ownerId: 'imp-a');

      final calls = <(String, String, String?)>[];

      await tester.pumpWidget(
        _wrapThemed(
          SizedBox(
            height: 700,
            child: OrderMotolinkThreadSection(
              transactionRequestId: 'req-1',
              allowReplyAsAliado: false,
              allowReplyAsAdmin: false,
              allowReplyAsImportador: true,
              orderLines: [line],
              lockedAudience: OrderMessageAudience.adminImportador,
              expandMessages: true,
              siblingLinesLoader: (_) async => [line],
              messageLoader: (_, __) async => [
                TransactionRequestMessageModel(
                  id: 'm1',
                  transactionRequestId: 'req-1',
                  authorId: 'admin-1',
                  authorRole: 'administrador',
                  audience: OrderMessageAudience.adminImportador,
                  body: 'Propuesta de reserva · vence 20/12/2026 [reserva_propuesta:$idOld]',
                  createdAt: DateTime.utc(2026, 12, 16, 14, 0),
                ),
                TransactionRequestMessageModel(
                  id: 'm2',
                  transactionRequestId: 'req-1',
                  authorId: 'admin-1',
                  authorRole: 'administrador',
                  audience: OrderMessageAudience.adminImportador,
                  body: 'Propuesta de reserva · vence 23/12/2026 [reserva_propuesta:$idCur]',
                  createdAt: DateTime.utc(2026, 12, 16, 15, 0),
                ),
              ],
              reservationProposalLoader: (_, __) async => [
                OrderReservationProposal(
                  id: idCur,
                  anchorRequestId: 'req-1',
                  importadorId: 'imp-a',
                  proposedDate: DateTime(2026, 12, 23),
                  expiresAt: future2,
                  status: OrderReservationProposalStatus.pendiente,
                  proposedBy: 'admin-1',
                  proposedAt: DateTime.utc(2026, 12, 16, 15, 0),
                ),
                OrderReservationProposal(
                  id: idOld,
                  anchorRequestId: 'req-1',
                  importadorId: 'imp-a',
                  proposedDate: DateTime(2026, 12, 20),
                  expiresAt: future1,
                  status: OrderReservationProposalStatus.superseded,
                  proposedBy: 'admin-1',
                  proposedAt: DateTime.utc(2026, 12, 16, 14, 0),
                ),
              ],
              onRespondReservationProposal: (propId, dec, motivo) async {
                calls.add((propId, dec, motivo));
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // La propuesta anterior aparece como reemplazada y SIN botones.
      expect(find.text('Reemplazada por una propuesta posterior'), findsOneWidget);
      // Solo 1 botón «Aceptar reserva» y 1 botón «Rechazar» (sobre la propuesta vigente).
      expect(find.text('Aceptar reserva'), findsOneWidget);
      expect(find.text('Rechazar'), findsOneWidget);

      await tester.tap(find.text('Aceptar reserva'));
      await tester.pumpAndSettle();
      expect(calls, hasLength(1));
      expect(calls.single.$1, idCur);
      expect(calls.single.$2, OrderReservationProposalStatus.aceptada);
    });
  });

  group('2. Factura del proveedor — concentración, autoría asistida y sin registrar pago', () {
    testWidgets('Identifica factura cargada por B2B y permite confirmar recepción sin registrar pago', (tester) async {
      final line = _makeLine(
        id: 'req-inv-1',
        proveedorFacturaStoragePath: 'admin_factura_proveedor/req-inv-1/fac.pdf',
        proveedorFacturaFileName: 'factura_imp.pdf',
        proveedorFacturaSubmittedAt: DateTime.utc(2026, 12, 16, 16, 0),
        proveedorFacturaUploadedBy: 'admin-1',
        proveedorFacturaUploadedByRole: 'administrador',
      );
      expect(line.proveedorFacturaCargadaPorB2b, isTrue);
      expect(line.proveedorPagoConfirmado, isFalse);

      await tester.pumpWidget(
        _wrapThemed(AdminOrderProveedorFacturaStatus(lines: [line])),
      );

      expect(
        find.textContaining('Factura del importador (cargada por B2B)'),
        findsOneWidget,
      );
      expect(find.textContaining('factura_imp.pdf'), findsOneWidget);
      expect(find.text('Ver factura'), findsOneWidget);
      expect(find.text('Confirmar recepción'), findsOneWidget);
    });

    testWidgets('Importador ve confirmación de recepción y bloqueo en solo lectura tras pago confirmado', (tester) async {
      final lockedLine = _makeLine(
        id: 'req-inv-2',
        proveedorFacturaStoragePath: 'req-inv-2/fac.pdf',
        proveedorFacturaFileName: 'mi_factura.pdf',
        proveedorFacturaSubmittedAt: DateTime.utc(2026, 12, 16, 16, 0),
        proveedorFacturaUploadedByRole: 'importador',
        proveedorFacturaRevisadaAt: DateTime.utc(2026, 12, 16, 16, 30),
        proveedorPagoConfirmadoAt: DateTime.utc(2026, 12, 16, 17, 0),
        proveedorPagoRevisionEstado: 'recibido',
      );

      expect(importerCanAttachInvoice(lockedLine), isFalse);

      await tester.pumpWidget(
        _wrapThemed(
          ImporterOrderInvoiceSection(
            request: lockedLine,
            invoiceBundleLines: [lockedLine],
            onChanged: () {},
          ),
          brightness: Brightness.dark,
          size: const Size(390, 844),
        ),
      );

      expect(find.text('Ver factura'), findsOneWidget);
      expect(find.textContaining('B2B Conecta confirmó recepción'), findsOneWidget);
      expect(find.textContaining('bloqueada en solo lectura'), findsOneWidget);
      expect(find.text('Reemplazar archivo'), findsNothing);
      expect(find.text('Adjuntar factura (PDF o imagen)'), findsNothing);
    });
  });

  group('3. Pago al proveedor — rechazo con evidencia conservada, envío vigente y bloqueo tras confirmar', () {
    testWidgets('Importador responde solo sobre envío vigente y conserva evidencia previa rechazada', (tester) async {
      final line = _makeLine(
        id: 'req-pay-1',
        proveedorPagoConfirmadoAt: DateTime.utc(2026, 12, 16, 18, 0),
        proveedorPagoComprobanteStoragePath: 'admin_proveedor_pago/req-pay-1/v2.pdf',
        proveedorPagoComprobanteFileName: 'comprobante_v2.pdf',
        proveedorPagoSubmissionId: 'sub-2',
        proveedorPagoRevisionEstado: 'pendiente',
      );

      final responses = <(String, String, String?, String?)>[];

      await tester.pumpWidget(
        _wrapThemed(
          ImporterB2bPagoComprobanteSection(
            lines: [line],
            submissionsLoader: (_) async => [
              OrderSupplierPaymentSubmission(
                id: 'sub-2',
                anchorRequestId: 'req-pay-1',
                importadorId: 'imp-a',
                storagePath: 'admin_proveedor_pago/req-pay-1/v2.pdf',
                fileName: 'comprobante_v2.pdf',
                submittedBy: 'admin-1',
                submittedAt: DateTime.utc(2026, 12, 16, 18, 0),
                status: SupplierPaymentSubmissionStatus.pendiente,
              ),
              OrderSupplierPaymentSubmission(
                id: 'sub-1',
                anchorRequestId: 'req-pay-1',
                importadorId: 'imp-a',
                storagePath: 'admin_proveedor_pago/req-pay-1/v1.pdf',
                fileName: 'comprobante_v1.pdf',
                submittedBy: 'admin-1',
                submittedAt: DateTime.utc(2026, 12, 16, 17, 0),
                status: SupplierPaymentSubmissionStatus.rechazado,
                rejectionReason: 'Monto incompleto',
              ),
            ],
            onRespondOverride: (reqId, dec, motivo, subId) async {
              responses.add((reqId, dec, motivo, subId));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Único acceso principal al comprobante vigente + evidencia previa en solo lectura.
      expect(find.text('Ver comprobante · comprobante_v2.pdf'), findsOneWidget);
      expect(find.text('Confirmar recepción del pago'), findsOneWidget);
      expect(find.text('Rechazar comprobante'), findsOneWidget);
      expect(find.textContaining('Evidencia anterior conservada'), findsOneWidget);
      expect(find.textContaining('comprobante_v1.pdf'), findsOneWidget);
      expect(find.textContaining('Monto incompleto'), findsOneWidget);

      await tester.tap(find.text('Confirmar recepción del pago'));
      await tester.pumpAndSettle();
      expect(responses, hasLength(1));
      expect(responses.single.$2, SupplierPaymentSubmissionStatus.confirmado);
      expect(responses.single.$4, 'sub-2');
    });

    testWidgets('Admin y Importador bloquean edición tras confirmación y mantienen condición de retiro intacta', (tester) async {
      final lockedLine = _makeLine(
        id: 'req-pay-2',
        proveedorPagoCondicion: 'antes_del_retiro',
        proveedorPagoConfirmadoAt: DateTime.utc(2026, 12, 16, 18, 0),
        proveedorPagoComprobanteStoragePath: 'admin_proveedor_pago/req-pay-2/ok.pdf',
        proveedorPagoComprobanteFileName: 'pago_final.pdf',
        proveedorPagoSubmissionId: 'sub-ok',
        proveedorPagoRevisionEstado: 'recibido',
        proveedorPagoRevisionAt: DateTime.utc(2026, 12, 16, 18, 15),
      );

      // Condición de retiro vigente preservada (antes_del_retiro + pago confirmado => autorizable).
      expect(lockedLine.bloqueoAutorizacionRetiro, isNull);

      await tester.pumpWidget(
        _wrapThemed(
          AdminOrderSupplierPaymentConditionSection(
            lines: [lockedLine],
            submissionsLoader: (_) async => const [],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Recepción del pago confirmada · bloqueado en solo lectura'),
        findsOneWidget,
      );
      expect(find.text('Ver comprobante'), findsOneWidget);
      expect(find.text('Enviar comprobante al importador'), findsNothing);
      expect(find.text('Quitar confirmación'), findsNothing);
      expect(find.textContaining('Referencia / n.º de operación'), findsNothing);
      expect(find.textContaining('Nota del acuerdo'), findsNothing);
    });
  });

  group('4. Pedido con 2 proveedores — aislamiento estricto por grupo de proveedor', () {
    testWidgets('Acciones en Proveedor A no afectan estado ni bloqueo de Proveedor B ni venta B2B→Aliado', (tester) async {
      final futureVence = OrderReservationProposal.caracasEndOfDayUtc(
        DateTime.now().add(const Duration(days: 5)),
      );
      final lineA1 = _makeLine(
        id: 'line-a1',
        ownerId: 'imp-a',
        ownerName: 'Repuestos Alfa C.A.',
        checkoutGroupId: 'grp-2prov',
        reservaConfirmadaAt: DateTime.now().toUtc(),
        reservaVenceAt: futureVence,
        reservaPropuestaId: 'prop-a',
        reservaPropuestaEstado: OrderReservationProposalStatus.aceptada,
        reservaPropuestaVenceAt: futureVence,
        proveedorFacturaStoragePath: 'line-a1/fac_a.pdf',
        proveedorFacturaFileName: 'fac_a.pdf',
        proveedorFacturaRevisadaAt: DateTime.utc(2026, 12, 16, 17, 0),
        proveedorPagoCondicion: 'antes_del_retiro',
        proveedorPagoConfirmadoAt: DateTime.utc(2026, 12, 16, 18, 0),
        proveedorPagoComprobanteStoragePath: 'admin_proveedor_pago/line-a1/pago_a.pdf',
        proveedorPagoComprobanteFileName: 'pago_a.pdf',
        proveedorPagoRevisionEstado: 'recibido',
        facturaB2bStoragePath: 'factura_b2b/line-a1/b2b_a.pdf',
        facturaB2bLiberadaAt: DateTime.utc(2026, 12, 16, 18, 5),
      );
      final lineA2 = _makeLine(
        id: 'line-a2',
        ownerId: 'imp-a',
        ownerName: 'Repuestos Alfa C.A.',
        checkoutGroupId: 'grp-2prov',
        reservaConfirmadaAt: DateTime.now().toUtc(),
        reservaVenceAt: futureVence,
        reservaPropuestaId: 'prop-a',
        reservaPropuestaEstado: OrderReservationProposalStatus.aceptada,
        reservaPropuestaVenceAt: futureVence,
        proveedorFacturaStoragePath: 'line-a1/fac_a.pdf',
        proveedorFacturaFileName: 'fac_a.pdf',
        proveedorFacturaRevisadaAt: DateTime.utc(2026, 12, 16, 17, 0),
        proveedorPagoCondicion: 'antes_del_retiro',
        proveedorPagoConfirmadoAt: DateTime.utc(2026, 12, 16, 18, 0),
        proveedorPagoComprobanteStoragePath: 'admin_proveedor_pago/line-a1/pago_a.pdf',
        proveedorPagoComprobanteFileName: 'pago_a.pdf',
        proveedorPagoRevisionEstado: 'recibido',
        facturaB2bStoragePath: 'factura_b2b/line-a1/b2b_a.pdf',
        facturaB2bLiberadaAt: DateTime.utc(2026, 12, 16, 18, 5),
      );
      final lineB = _makeLine(
        id: 'line-b1',
        ownerId: 'imp-b',
        ownerName: 'Importadora Beta S.A.',
        checkoutGroupId: 'grp-2prov',
        reservaPropuestaId: 'prop-b',
        reservaPropuestaEstado: OrderReservationProposalStatus.pendiente,
        reservaPropuestaVenceAt: futureVence,
        proveedorPagoCondicion: 'antes_del_retiro',
        // Sin pago enviado aún → retiro bloqueado solo en Proveedor B.
      );

      final providers = adminOrderProviders([lineA1, lineA2, lineB]);
      expect(providers.length, 2);

      final groupA = providers.values.firstWhere((g) => g.first.ownerId == 'imp-a');
      final groupB = providers.values.firstWhere((g) => g.first.ownerId == 'imp-b');

      expect(groupA.every((l) => l.reservaAceptadaBloqueada), isTrue);
      expect(groupA.every((l) => l.proveedorCompraBloqueada), isTrue);
      expect(groupA.every((l) => l.bloqueoAutorizacionRetiro == null), isTrue);
      expect(groupA.every((l) => l.hasFacturaB2bParaMinorista), isTrue);

      // Proveedor B sigue completamente independiente: pendiente de reserva;
      // factura bloqueada hasta aceptar; retiro bloqueado por acuerdo histórico.
      expect(groupB.single.reservaPropuestaPendiente, isTrue);
      expect(groupB.single.reservaAceptadaBloqueada, isFalse);
      expect(groupB.single.proveedorCompraBloqueada, isFalse);
      expect(importerCanAttachInvoice(groupB.single), isFalse);
      expect(groupB.single.bloqueoAutorizacionRetiro, isNotNull);

      // Render pipeline completo de Proveedor A y Proveedor B en escritorio y móvil sin desbordes.
      await tester.pumpWidget(
        _wrapThemed(
          AdminOrderOpsPipeline(lines: groupA),
          size: const Size(1280, 820),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Aceptada'), findsOneWidget);
      expect(find.text('Pago confirmado'), findsOneWidget);

      await tester.pumpWidget(
        _wrapThemed(
          ImporterOrderReservationSection(lines: groupB),
          size: const Size(390, 844),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Aceptar reserva'), findsOneWidget);
      expect(find.text('Rechazar'), findsOneWidget);
    });
  });
}
