import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_mobile_order_payment_screen.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_invoice_section.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_payment_status.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_reservation_section.dart';
import 'package:motolink_pro_app/features/orders/shared/order_reservation_proposal.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

TransactionRequestModel _makeLine({
  required String id,
  String ownerId = 'imp-1',
  String aliadoId = 'aliado-1',
  String? checkoutGroupId = 'de3c7217-29d6-4742-a154-df4e00e549bc',
  String? originalCheckoutGroupId = 'de3c7217-29d6-4742-a154-df4e00e549bc',
  String status = TransactionRequestStatus.pendiente,
  int cantidad = 5,
  String? qtyAdjustmentStatus,
  int? qtyAdjustmentOffered,
  String? reservaPropuestaId,
  String? reservaPropuestaEstado,
  DateTime? reservaVenceAt,
  DateTime? reservaConfirmadaAt,
  bool proveedorPagoConfirmado = false,
  String? proveedorPagoRevisionEstado,
}) {
  return TransactionRequestModel.fromJson({
    'id': id,
    'aliado_id': aliadoId,
    'importador_id': ownerId,
    'product_id': 'prod-$id',
    'product': {'name': 'Repuesto $id', 'sku': 'SKU-$id'},
    'aliado': {'business_name': 'Taller Moto Centro'},
    'cantidad': cantidad,
    'precio_total_usd': cantidad * 10.0,
    'precio_base_aliado_total': cantidad * 11.0,
    'status': status,
    'created_at': DateTime.utc(2026, 12, 18, 12).toIso8601String(),
    'checkout_group_id': checkoutGroupId,
    'original_checkout_group_id': originalCheckoutGroupId,
    if (qtyAdjustmentStatus != null)
      'qty_adjustment_status': qtyAdjustmentStatus,
    if (qtyAdjustmentOffered != null)
      'qty_adjustment_offered': qtyAdjustmentOffered,
    if (reservaPropuestaId != null)
      'reserva_propuesta_id': reservaPropuestaId,
    if (reservaPropuestaEstado != null)
      'reserva_propuesta_estado': reservaPropuestaEstado,
    if (reservaVenceAt != null)
      'reserva_vence_at': reservaVenceAt.toUtc().toIso8601String(),
    if (reservaConfirmadaAt != null)
      'reserva_confirmada_at': reservaConfirmadaAt.toUtc().toIso8601String(),
    if (proveedorPagoConfirmado)
      'proveedor_pago_confirmado_at': DateTime.now().toUtc().toIso8601String(),
    if (proveedorPagoRevisionEstado != null)
      'proveedor_pago_revision_estado': proveedorPagoRevisionEstado,
  });
}

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  final futureExpiry = DateTime.now().toUtc().add(const Duration(days: 4));
  final pastExpiry = DateTime.now().toUtc().subtract(const Duration(hours: 2));

  group('Importador · Factura tras ajuste aceptado y reserva (#DE3C7217)', () {
    List<TransactionRequestModel> buildDe3c7217Group() {
      // Retired line placed FIRST to guard against order-dependent bugs.
      final retired = _makeLine(
        id: '6e08ab5e-e380-467d-8ee4-566bef01de9f',
        checkoutGroupId: null,
        status: TransactionRequestStatus.rechazado,
        qtyAdjustmentStatus: 'aceptado',
        qtyAdjustmentOffered: 0,
      );
      final activeIds = [
        '0bf20ac0-0000-0000-0000-000000000001',
        '1d9a84d3-0000-0000-0000-000000000002',
        '3cbf86e8-0000-0000-0000-000000000003',
        '46ecfeec-0000-0000-0000-000000000004',
      ];
      return [
        retired,
        for (final id in activeIds)
          _makeLine(
            id: id,
            reservaPropuestaId: '33103e7a-003d-45eb-a402-459920de638d',
            reservaPropuestaEstado: OrderReservationProposalStatus.aceptada,
            reservaVenceAt: futureExpiry,
            reservaConfirmadaAt: DateTime.now().toUtc(),
          ),
      ];
    }

    test('excluye partida retirada de status, shortcut y blockReason', () {
      final group = buildDe3c7217Group();
      expect(group.first.isRetiredByQtyAdjustment, isTrue);
      expect(activeOrderLines(group), hasLength(4));
      expect(importerInvoiceAttachBlockReasonForLines(group), isNull);
      expect(importerPaymentShortcut(group), 'Adjuntar factura');
      expect(
        ImporterOrderPaymentStatus.of(group),
        ImporterOrderPaymentStatus.invoicePending,
      );

      // Once active lines are paid, retired line must NOT produce "mixed".
      final paidGroup = [
        group.first,
        for (final l in group.skip(1))
          _makeLine(
            id: l.id,
            reservaPropuestaId: l.reservaPropuestaId,
            reservaPropuestaEstado: l.reservaPropuestaEstado,
            reservaVenceAt: l.reservaVenceAt,
            reservaConfirmadaAt: l.reservaConfirmadaAt,
            proveedorPagoConfirmado: true,
            proveedorPagoRevisionEstado: 'confirmado',
          ),
      ];
      expect(
        ImporterOrderPaymentStatus.of(paidGroup),
        ImporterOrderPaymentStatus.confirmed,
      );
    });

    testWidgets(
        'Web: habilita botón de adjuntar factura con partida retirada en grupo',
        (tester) async {
      final group = buildDe3c7217Group();
      await tester.pumpWidget(
        _wrap(
          ImporterOrderInvoiceSection(
            request: group.first, // retired line intentionally passed as anchor
            invoiceBundleLines: group,
            onChanged: () {},
          ),
        ),
      );

      expect(find.text('Adjuntar factura (PDF o imagen)'), findsOneWidget);
      expect(
        find.text(
          'Espere a que Administración proponga y se acepte la reserva.',
        ),
        findsNothing,
      );
    });

    testWidgets(
        'Móvil: habilita botón de adjuntar factura con partida retirada en grupo',
        (tester) async {
      final group = buildDe3c7217Group();
      await tester.pumpWidget(
        _wrap(
          ImporterOrderInvoiceSection(
            request: group.first,
            invoiceBundleLines: group,
            mobileManagement: true,
            onChanged: () {},
          ),
        ),
      );

      expect(find.text('Adjuntar factura'), findsOneWidget);
      expect(
        find.text(
          'Espere a que Administración proponga y se acepte la reserva.',
        ),
        findsNothing,
      );
    });

    testWidgets('Reserva compacta ignora partida retirada y muestra aceptada',
        (tester) async {
      final group = buildDe3c7217Group();
      await tester.pumpWidget(
        _wrap(ImporterOrderReservationSection(lines: group)),
      );

      expect(find.text('Reserva aceptada · bloqueada'), findsOneWidget);
    });

    test(
        'conserva motivos específicos: pendiente, rechazada, vencida y post-ajuste',
        () {
      final pending = [
        _makeLine(
          id: 'p1',
          reservaPropuestaId: 'prop-1',
          reservaPropuestaEstado: OrderReservationProposalStatus.pendiente,
          reservaVenceAt: futureExpiry,
        ),
      ];
      expect(
        importerInvoiceAttachBlockReasonForLines(pending),
        'Acepte la reserva propuesta por Administración antes de adjuntar la factura.',
      );

      final rejected = [
        _makeLine(
          id: 'r1',
          reservaPropuestaId: 'prop-2',
          reservaPropuestaEstado: OrderReservationProposalStatus.rechazada,
          reservaVenceAt: futureExpiry,
        ),
      ];
      expect(
        importerInvoiceAttachBlockReasonForLines(rejected),
        'Reserva rechazada. Espere una nueva propuesta de Administración.',
      );

      final expired = [
        _makeLine(
          id: 'e1',
          reservaPropuestaId: 'prop-3',
          reservaPropuestaEstado: OrderReservationProposalStatus.aceptada,
          reservaVenceAt: pastExpiry,
          reservaConfirmadaAt: pastExpiry.subtract(const Duration(days: 1)),
        ),
      ];
      expect(
        importerInvoiceAttachBlockReasonForLines(expired),
        'La reserva está vencida. Reconfirme disponibilidad con Administración.',
      );

      final postAdjustmentPriorCleared = [
        _makeLine(
          id: 'ret-1',
          checkoutGroupId: null,
          status: TransactionRequestStatus.rechazado,
          qtyAdjustmentStatus: 'aceptado',
          qtyAdjustmentOffered: 0,
        ),
        _makeLine(
          id: 'sub-1',
          qtyAdjustmentStatus: 'aceptado',
        ),
      ];
      expect(
        importerInvoiceAttachBlockReasonForLines(postAdjustmentPriorCleared),
        'La composición cambió tras el ajuste. Espere a que Administración proponga y se acepte la nueva reserva.',
      );
    });

    test('multiproveedor: aceptar en proveedor 1 no habilita proveedor 2', () {
      const sharedCheckout = 'multi-checkout-1';
      final prov1 = [
        _makeLine(
          id: 'p1-ret',
          ownerId: 'imp-1',
          checkoutGroupId: null,
          originalCheckoutGroupId: sharedCheckout,
          status: TransactionRequestStatus.rechazado,
          qtyAdjustmentStatus: 'aceptado',
          qtyAdjustmentOffered: 0,
        ),
        _makeLine(
          id: 'p1-sub',
          ownerId: 'imp-1',
          checkoutGroupId: sharedCheckout,
          originalCheckoutGroupId: sharedCheckout,
          reservaPropuestaId: 'prop-p1',
          reservaPropuestaEstado: OrderReservationProposalStatus.aceptada,
          reservaVenceAt: futureExpiry,
          reservaConfirmadaAt: DateTime.now().toUtc(),
        ),
      ];
      final prov2 = [
        _makeLine(
          id: 'p2-active',
          ownerId: 'imp-2',
          checkoutGroupId: sharedCheckout,
          originalCheckoutGroupId: sharedCheckout,
          reservaPropuestaId: 'prop-p2',
          reservaPropuestaEstado: OrderReservationProposalStatus.pendiente,
          reservaVenceAt: futureExpiry,
        ),
      ];

      expect(importerInvoiceAttachBlockReasonForLines(prov1), isNull);
      expect(importerPaymentShortcut(prov1), 'Adjuntar factura');

      expect(
        importerInvoiceAttachBlockReasonForLines(prov2),
        'Acepte la reserva propuesta por Administración antes de adjuntar la factura.',
      );
      expect(importerPaymentShortcut(prov2), isNull);
    });

    testWidgets(
        'Móvil: Factura y cobro se actualiza en vivo al aceptar la reserva en el chat sin recargar',
        (tester) async {
      final retired = _makeLine(
        id: 'ret-live',
        checkoutGroupId: null,
        status: TransactionRequestStatus.rechazado,
        qtyAdjustmentStatus: 'aceptado',
        qtyAdjustmentOffered: 0,
      );
      var accepted = false;

      List<TransactionRequestModel> currentLines() => [
            retired,
            _makeLine(
              id: 'act-live',
              reservaPropuestaId: 'prop-live',
              reservaPropuestaEstado: accepted
                  ? OrderReservationProposalStatus.aceptada
                  : OrderReservationProposalStatus.pendiente,
              reservaVenceAt: futureExpiry,
              reservaConfirmadaAt: accepted ? DateTime.now().toUtc() : null,
            ),
          ];

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: ImporterMobileOrderPaymentScreen(
            initialLines: currentLines(),
            loadLines: () async => currentLines(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Before acceptance: blocked with pending message, no upload button.
      expect(
        find.text(
          'Acepte la reserva propuesta por Administración antes de adjuntar la factura.',
        ),
        findsOneWidget,
      );
      expect(find.text('Adjuntar factura'), findsNothing);

      // Simulate accepting reservation from chat: updates DB + fires OrderReservationSync.
      accepted = true;
      OrderReservationSync.notifyChanged();
      await tester.pumpAndSettle();

      // Live update without reopening or reloading page!
      expect(find.text('Adjuntar factura'), findsOneWidget);
      expect(
        find.text(
          'Acepte la reserva propuesta por Administración antes de adjuntar la factura.',
        ),
        findsNothing,
      );
    });
  });
}
