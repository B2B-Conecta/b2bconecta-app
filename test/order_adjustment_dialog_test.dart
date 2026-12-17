import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_qty_adjustment_actions.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_notificar_ajuste_cantidad_dialog.dart';
import 'package:motolink_pro_app/features/orders/shared/qty_adjustment_status.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

TransactionRequestModel sample({
  required String id,
  required String name,
  int cantidad = 4,
  double precio = 40,
  String? image,
  Map<String, dynamic>? summary,
  int? offered,
  int? requested,
}) {
  return TransactionRequestModel(
    id: id,
    aliadoId: 'aliado',
    productId: 'product-$id',
    ownerId: 'proveedor',
    status: 'pendiente',
    cantidad: cantidad,
    precioUnitarioProveedor: precio / cantidad,
    precioUnitarioAliado: precio / cantidad,
    precioTotal: precio,
    precioBaseAliadoTotal: precio,
    productName: name,
    productSku: 'SKU-$id',
    productImageUrls: image == null ? const [] : [image],
    aliadoBusinessName: 'Moto Repuestos Centro',
    qtyAdjustmentStatus: summary == null && id != 'vieja'
        ? null
        : QtyAdjustmentStatus.pendienteAliado,
    qtyAdjustmentProposalId: summary == null ? null : 'proposal-1',
    qtyAdjustmentOffered: offered,
    qtyAdjustmentSolicitadaSnapshot: requested,
    proposalCatalogSummary: summary,
    shippingIncluded: false,
    shippingCostUsd: 8,
  );
}

void main() {
  Future<void> open(
    WidgetTester tester, {
    required Size size,
    required List<TransactionRequestModel> lines,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.light]),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child ?? const SizedBox.shrink(),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showImporterNotificarAjusteCantidadDialog(
                context,
                lines: lines,
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  testWidgets('escritorio, móvil, texto grande y pedido largo no se desbordan', (tester) async {
    final lines = [
      sample(id: 'linea-uno-larga', name: 'Cadena de transmisión reforzada para motos de alto cilindraje'),
      sample(id: 'linea-dos', name: 'Filtro', cantidad: 1, precio: 12),
    ];
    for (final size in const [
      Size(360, 640),
      Size(390, 844),
      Size(768, 1024),
      Size(1280, 800),
    ]) {
      await open(tester, size: size, lines: lines, textScale: size.width == 360 ? 2 : 1);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('adjust-order-sheet')), findsOneWidget);
      expect(find.text('Agregar de mi catálogo'), findsOneWidget);
      expect(find.byKey(const Key('adjust-footer')), findsOneWidget);
      expect(find.textContaining('Ref. linea-un'), findsOneWidget);
      expect(find.textContaining('B2B Conecta'), findsOneWidget);
      expect(find.textContaining('Moto Repuestos Centro'), findsNothing);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
    }

    tester.view.physicalSize = const Size(390, 700);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.dark]),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showImporterNotificarAjusteCantidadDialog(
                context,
                lines: lines,
              ),
              child: const Text('Oscuro'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Oscuro'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('adjust-footer')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editar una línea conserva las demás', (tester) async {
    await open(
      tester,
      size: const Size(390, 844),
      lines: [
        sample(id: 'a', name: 'Pastilla'),
        sample(id: 'b', name: 'Disco', cantidad: 3, precio: 30),
      ],
    );
    await tester.enterText(find.byKey(const Key('adjust-qty-a')), '2');
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const Key('adjust-qty-b'))).controller?.text, '3');
    expect(find.byKey(const Key('adjust-error-a')), findsNothing);
    await tester.enterText(find.byKey(const Key('adjust-qty-a')), '');
    await tester.pump();
    expect(find.byKey(const Key('adjust-error-a')), findsNothing);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(find.text('Indica la cantidad.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('adjust-qty-a')), '9');
    await tester.pump();
    expect(find.text('No puede superar las 4 solicitadas.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('adjust-qty-b'))).controller?.text, '3');
  });

  testWidgets('agotado, deshacer y restablecer', (tester) async {
    await open(
      tester,
      size: const Size(900, 800),
      lines: [sample(id: 'a', name: 'Pastilla')],
    );
    await tester.tap(find.byKey(const Key('adjust-agotado-a')));
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const Key('adjust-qty-a'))).controller?.text, '0');
    expect(find.text('Buscar alternativa'), findsOneWidget);
    await tester.tap(find.byKey(const Key('adjust-undo-a')));
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const Key('adjust-qty-a'))).controller?.text, '4');
    await tester.enterText(find.byKey(const Key('adjust-qty-a')), '1');
    await tester.pump();
    await tester.tap(find.byKey(const Key('adjust-reset')));
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const Key('adjust-qty-a'))).controller?.text, '4');
    expect(find.textContaining('No hay cambios'), findsOneWidget);
  });

  testWidgets('treinta líneas y una sola línea caben en el diálogo', (tester) async {
    await open(
      tester,
      size: const Size(360, 640),
      lines: [sample(id: 'solo', name: 'Única línea')],
    );
    expect(find.byKey(const Key('adjust-qty-solo')), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    await open(
      tester,
      size: const Size(1280, 800),
      lines: [
        for (var i = 0; i < 30; i++)
          sample(id: 'l$i', name: 'Producto con nombre largo número $i', cantidad: 2, precio: 20),
      ],
    );
    await tester.fling(find.byType(ListView).first, const Offset(0, -6000), 4000);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('el aliado distingue complemento, sustitución y lo que no cambió', (tester) async {
    final changed = sample(
      id: 'linea',
      name: 'Pastilla',
      summary: const {
        'subtotal': 18.5,
        'issues': <String>[],
        'items': [
          {'id': 'nuevo', 'name': 'Filtro', 'qty': 1, 'unit': 4, 'image': ''},
          {
            'id': 'alternativa',
            'name': 'Bujía',
            'qty': 1,
            'unit': 6.5,
            'kind': 'substitute',
            'replaces': 'linea',
          },
        ],
      },
      offered: 2,
      requested: 4,
    );
    final same = sample(
      id: 'intacta',
      name: 'Disco',
      cantidad: 3,
      precio: 15,
      summary: changed.proposalCatalogSummary,
      offered: 3,
      requested: 3,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.light]),
        home: Scaffold(
          body: AliadoQtyAdjustmentActions(
            request: changed,
            proposedLines: [changed, same],
            onChanged: () {},
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('ally-catalog-review')), findsOneWidget);
    expect(find.text('Complemento'), findsOneWidget);
    expect(find.textContaining('Sustitución'), findsOneWidget);
    expect(find.textContaining('18.50'), findsOneWidget);
    expect(find.text('Productos sin cambios (1)'), findsOneWidget);
    expect(find.text('Disco'), findsNothing);
    await tester.tap(find.text('Productos sin cambios (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Disco'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [B2BThemeExtension.light]),
        home: Scaffold(
          body: AliadoQtyAdjustmentActions(
            request: sample(id: 'vieja', name: 'Histórica'),
            onChanged: () {},
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('ally-catalog-review')), findsNothing);
    expect(find.text('Cambio de cantidad propuesto'), findsOneWidget);
  });
}
