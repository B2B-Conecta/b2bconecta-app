import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/core/layout/admin_card_grid.dart';
import 'package:motolink_pro_app/features/admin/activity_metrics_grid.dart';
import 'package:motolink_pro_app/features/admin/executive_summary_cards.dart';
import 'package:motolink_pro_app/features/commissions/commission_settlement_model.dart';
import 'package:motolink_pro_app/features/commissions/commissions_kpi_cards.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

void main() {
  Future<void> pumpCards(
      WidgetTester tester, Widget child, double width) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  void expectAlignedRows(WidgetTester tester, int columns) {
    final grid = tester.widget<AdminCardGrid>(find.byType(AdminCardGrid));
    expect(grid.columns, columns);
    final cards = grid.children
        .map((child) => tester.getRect(find.byWidget(child)))
        .toList();
    for (var i = 1; i < cards.length; i++) {
      if (i % columns == 0) {
        expect(cards[i].top, greaterThan(cards[i - 1].bottom));
      } else {
        expect(cards[i].top, cards[i - 1].top);
        expect(cards[i].bottom, cards[i - 1].bottom);
      }
    }
  }

  const summary = ExecutiveSummaryStaticCards(orders: [
    TransactionRequestModel(
      id: 'order',
      aliadoId: 'buyer',
      productId: 'sku',
      ownerId: 'seller',
      status: 'entregado',
      cantidad: 1,
      precioUnitarioProveedor: 7243.06,
      precioUnitarioAliado: 7243.06,
      precioTotal: 7243.06,
      precioBaseAliadoTotal: 7243.06,
      tasaBcvAplicada: 938.40,
      totalBs: 4788042.99,
    ),
  ]);

  for (final (width, columns) in [(1150.0, 6), (900.0, 3), (500.0, 2)]) {
    testWidgets('Encomiendas aligns totals at $width', (tester) async {
      await pumpCards(tester, summary, width);
      expectAlignedRows(tester, columns);
      expect(find.text('7.243,06'), findsOneWidget);
      expect(find.text('Bs 4.788.042,99'), findsOneWidget);
      expect(find.byTooltip('Tasa BCV: Bs 938,40'), findsOneWidget);
    });
  }

  testWidgets('Activity aligns optional subtitles and long labels',
      (tester) async {
    await pumpCards(
        tester,
        ActivityMetricsGrid(
          users: 10,
          logins: 121,
          orders: 22,
          delivered: 12,
          volumeUsd: 9876543,
          periodLabel: 'últimos 30 días',
          focus: ActivityMetricFocus.withOrders,
          onFocusChanged: (_) {},
        ),
        1100);
    expectAlignedRows(tester, 6);
  });

  testWidgets('Commissions align at the minimum row width with a large total',
      (tester) async {
    await pumpCards(
        tester,
        CommissionsKpiCards(
          tasaBcv: 938.4,
          rows: [
            CommissionSettlementModel(
              id: 'statement',
              importadorId: 'seller',
              periodStart: DateTime(2026, 11, 2),
              periodEnd: DateTime(2026, 11, 8),
              totalCommissionUsd: 9876543.21,
              lineCount: 18,
              status: 'emitido',
            ),
          ],
        ),
        720);
    expectAlignedRows(tester, 3);
  });
}
