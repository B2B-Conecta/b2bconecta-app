import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_recalc_tasa_bcv_button.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

void main() {
  TransactionRequestModel line({
    String id = '11111111-2222-3333-4444-555555555555',
    String ownerId = '11111111-2222-3333-4444-555555555502',
    String ownerName = 'Almacén A',
    String status = 'aprobado_admin',
    double precioTotal = 49.95,
    double? totalRef,
    double? tasa = 40.0,
    DateTime? recalcAt,
    double? totalBs = 1998.0,
    String metodoPagoMoneda = 'BOLIVARES',
    String pagoEstadoRevision = 'pendiente',
    DateTime? pagoAprobadoAt,
    bool canceladoPorAliado = false,
    bool anuladoPorMotolink = false,
  }) {
    return TransactionRequestModel.fromJson({
      'id': id,
      'checkout_group_id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      'aliado_id': '11111111-2222-3333-4444-555555555501',
      'importador_id': ownerId,
      'importador': {'business_name': ownerName},
      'product_id': '11111111-2222-3333-4444-555555555503',
      'status': status,
      'cantidad': 1,
      'precio_total_usd': precioTotal,
      'total_ref': totalRef ?? precioTotal,
      'tasa_bcv_aplicada': tasa,
      'tasa_bcv_recalc_at': recalcAt?.toIso8601String(),
      'total_bs': totalBs,
      'metodo_pago_moneda': metodoPagoMoneda,
      'pago_estado_revision': pagoEstadoRevision,
      'pago_aprobado_at': pagoAprobadoAt?.toIso8601String(),
      'cancelado_por_aliado': canceladoPorAliado,
      'anulado_por_motolink': anuladoPorMotolink,
    });
  }

  Widget wrap(Widget child) => MaterialApp(
        theme: ThemeData.light().copyWith(
          extensions: const [B2BThemeExtension.light],
        ),
        home: Scaffold(body: child),
      );

  test('detecta tasa desactualizada y disponibilidad de un solo uso', () {
    final stale = line(tasa: 889.17, totalBs: 44434.29);
    expect(stale.tasaBcvDesactualizadaRespecto(900.0), isTrue);
    expect(stale.tasaBcvDesactualizadaRespecto(889.17), isFalse);
    expect(stale.tasaBcvRecalcDisponible, isTrue);

    final used = line(
      tasa: 889.17,
      totalBs: 44434.29,
      recalcAt: DateTime.utc(2026, 11, 3),
    );
    expect(used.tasaBcvRecalcDisponible, isFalse);
  });

  test(
      'eligibleLinesForBcvRecalc y computeBcvRecalcPreview excluyen divisas, pagadas y retiradas',
      () {
    final activeBsUnpaid = line(
      id: 'l-bs-ok',
      precioTotal: 100.0,
      tasa: 40.0,
      totalBs: 4000.0,
    );
    final activeBsPaid = line(
      id: 'l-bs-paid',
      precioTotal: 50.0,
      tasa: 40.0,
      totalBs: 2000.0,
      pagoEstadoRevision: 'aprobado',
      pagoAprobadoAt: DateTime.utc(2026, 11, 2),
    );
    final activeDivisas = line(
      id: 'l-div',
      precioTotal: 80.0,
      tasa: 40.0,
      totalBs: null,
      metodoPagoMoneda: 'DIVISAS',
    );
    final retiredBs = line(
      id: 'l-ret',
      status: 'rechazado',
      precioTotal: 30.0,
      tasa: 40.0,
      totalBs: 1200.0,
    );

    final all = [activeBsUnpaid, activeBsPaid, activeDivisas, retiredBs];
    final eligible = eligibleLinesForBcvRecalc(all);
    expect(eligible.map((e) => e.id).toList(), ['l-bs-ok']);

    final preview = computeBcvRecalcPreview(all, 60.0);
    expect(preview.eligibleCount, 1);
    expect(preview.oldBs, closeTo(4000.0, 0.01));
    expect(preview.newBs, closeTo(6000.0, 0.01));
    expect(preview.frozenTasa, closeTo(40.0, 0.0001));
    expect(preview.hasStale, isTrue);
  });

  testWidgets(
      'dos proveedores: recalcular Almacén A no bloquea a Almacén B y la UI muestra importes solo del almacén elegido',
      (tester) async {
    final provALines = [
      line(
        id: 'a-1',
        ownerId: 'prov-a',
        ownerName: 'Almacén A',
        precioTotal: 100.0,
        tasa: 60.0,
        totalBs: 6000.0,
        recalcAt: DateTime.utc(2026, 12, 1),
      ),
    ];
    final provBLines = [
      line(
        id: 'b-1',
        ownerId: 'prov-b',
        ownerName: 'Almacén B',
        precioTotal: 200.0,
        tasa: 40.0,
        totalBs: 8000.0,
      ),
      line(
        id: 'b-divisas',
        ownerId: 'prov-b',
        ownerName: 'Almacén B',
        precioTotal: 50.0,
        tasa: 40.0,
        totalBs: null,
        metodoPagoMoneda: 'DIVISAS',
      ),
    ];

    await tester.pumpWidget(
      wrap(
        Column(
          children: [
            AdminRecalcTasaBcvButton(
              lines: provALines,
              providerName: 'Almacén A',
              liveTasaOverride: 60.0,
            ),
            AdminRecalcTasaBcvButton(
              lines: provBLines,
              providerName: 'Almacén B',
              liveTasaOverride: 60.0,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Almacén A ya usado: muestra aviso solo para Almacén A.
    expect(
      find.textContaining('La tasa BCV del almacén Almacén A ya fue actualizada'),
      findsOneWidget,
    );
    // Almacén B sigue habilitado con su botón y cálculo exacto sobre 1 línea elegible (8.000 -> 12.000 Bs).
    expect(find.text('Actualizar Bs con tasa vigente'), findsOneWidget);
    expect(find.textContaining('1 línea elegible'), findsOneWidget);
    expect(find.textContaining('8.000,00'), findsOneWidget);
    expect(find.textContaining('12.000,00'), findsOneWidget);
  });
}
