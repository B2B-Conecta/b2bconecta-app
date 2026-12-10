import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/admin/admin_published_catalogs_section.dart';
import 'package:motolink_pro_app/features/catalog/catalog_filters.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';

const _importerA = '11111111-1111-1111-1111-111111111111';

ImporterOption _importer() {
  return const ImporterOption(
    id: _importerA,
    businessName: 'Mayorista Andino',
  );
}

PartModel _part() {
  return const PartModel(
    id: 'p1',
    ownerId: _importerA,
    nombre: 'Pastilla de freno',
    precio: 12.5,
    stock: 4,
    sku: 'FR-01',
    category: 'Frenos',
    isActive: true,
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required Future<List<PartModel>> Function({
    required String importerId,
    required int limit,
    required int offset,
  }) loadProducts,
  Future<int> Function({required String importerId})? countProducts,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AdminPublishedCatalogsSection(
          loadImporters: () async => [_importer()],
          loadProducts: loadProducts,
          countProducts: countProducts,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('el catálogo móvil confirma la visibilidad desde abajo',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var active = true;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.45),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: AdminPublishedCatalogsSection(
            mobilePage: true,
            loadImporters: () async => [_importer()],
            loadProducts: ({
              required String importerId,
              required int limit,
              required int offset,
            }) async =>
                active ? [_part()] : [],
            countProducts: ({required String importerId}) async =>
                active ? 1 : 0,
            loadCatalog: ({required String importerId}) async =>
                [_part().copyWith(isActive: active)],
            setProductActive: ({
              required List<String> productIds,
              required bool isActive,
            }) async {
              expect(productIds, ['p1']);
              active = isActive;
              return productIds.length;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Catálogos publicados'), findsOneWidget);
    await tester.tap(find.text('Mayorista Andino'));
    await tester.pumpAndSettle();

    final hide = find.widgetWithText(OutlinedButton, 'Ocultar');
    final pager = find.textContaining('1–1 de 1');
    expect(pager, findsOneWidget);
    expect(tester.getTopLeft(pager).dy - tester.getBottomLeft(hide).dy,
        lessThan(60));
    await tester.tap(hide);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Ocultar producto'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(active, isTrue);

    await tester.tap(hide);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Ocultar'));
    await tester.pumpAndSettle();
    expect(find.text('Producto oculto.'), findsOneWidget);
    expect(active, isFalse);

    await tester.tap(find.text('Ocultos'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, 'Mostrar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('un resultado atrasado no cambia la pestaña móvil elegida',
      (tester) async {
    final published = Completer<List<PartModel>>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 375,
          child: AdminPublishedCatalogsSection(
            focusImporter: _importer(),
            mobilePage: true,
            loadProducts: ({
              required String importerId,
              required int limit,
              required int offset,
            }) =>
                published.future,
            countProducts: ({required String importerId}) async => 1,
            loadCatalog: ({required String importerId}) async => [
              _part().copyWith(nombre: 'Producto oculto', isActive: false),
            ],
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('Ocultos'));
    await tester.pumpAndSettle();

    published.complete([_part()]);
    await tester.pumpAndSettle();
    expect(find.text('Producto oculto'), findsOneWidget);
    expect(find.text('Pastilla de freno'), findsNothing);
  });

  testWidgets('la vista móvil conserva búsqueda y detalle de inspección',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdminPublishedCatalogsSection(
          focusImporter: _importer(),
          mobilePage: true,
          loadProducts: ({
            required String importerId,
            required int limit,
            required int offset,
          }) async =>
              [_part()],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Catálogo del mayorista'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'FR-01');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pastilla de freno'));
    await tester.pumpAndSettle();
    expect(find.text('Detalle del repuesto'), findsOneWidget);
    expect(find.text('Agregar'), findsNothing);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('FR-01'), findsOneWidget);
  });

  testWidgets('el admin ve solo los productos del mayorista elegido',
      (tester) async {
    String? queried;
    await _pump(
      tester,
      loadProducts: ({
        required String importerId,
        required int limit,
        required int offset,
      }) async {
        queried = importerId;
        return [_part()];
      },
    );

    expect(find.text('Catálogos publicados'), findsOneWidget);
    await tester.tap(find.text('Mayorista Andino'));
    await tester.pumpAndSettle();

    expect(queried, _importerA);
    expect(find.text('Pastilla de freno'), findsOneWidget);
    expect(find.text('SKU FR-01 · Frenos'), findsOneWidget);
    expect(find.text('Publicados'), findsOneWidget);
    expect(find.text('Ocultos'), findsOneWidget);
    expect(find.text('Editar'), findsNothing);
    expect(find.text('Pausar'), findsNothing);

    await tester.tap(find.text('Pastilla de freno'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Pastilla de freno'), findsWidgets);
    expect(find.text('Agregar al carrito'), findsNothing);
    expect(find.text('Editar producto'), findsNothing);
  });

  testWidgets('mayorista sin publicados muestra el estado vacío',
      (tester) async {
    await _pump(
      tester,
      loadProducts: ({
        required String importerId,
        required int limit,
        required int offset,
      }) async =>
          const [],
    );
    await tester.tap(find.text('Mayorista Andino'));
    await tester.pumpAndSettle();
    expect(
      find.text('Este mayorista no tiene productos publicados.'),
      findsOneWidget,
    );
  });

  testWidgets('un fallo de carga ofrece reintento', (tester) async {
    var calls = 0;
    await _pump(
      tester,
      loadProducts: ({
        required String importerId,
        required int limit,
        required int offset,
      }) async {
        calls++;
        if (calls == 1) throw Exception('red');
        return const [];
      },
    );
    await tester.tap(find.text('Mayorista Andino'));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('admin-catalogs-products-error')), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(
      find.text('Este mayorista no tiene productos publicados.'),
      findsOneWidget,
    );
    expect(calls, 2);
  });

  testWidgets(
    'el paginador muestra el total publicado, no solo el lote cargado',
    (tester) async {
      await _pump(
        tester,
        countProducts: ({required String importerId}) async => 87,
        loadProducts: ({
          required String importerId,
          required int limit,
          required int offset,
        }) async {
          if (offset > 0) return const [];
          return List<PartModel>.generate(
            10,
            (i) => PartModel(
              id: 'p$i',
              ownerId: _importerA,
              nombre: 'Repuesto $i',
              precio: 1,
              stock: 2,
              isActive: true,
            ),
          );
        },
      );
      await tester.tap(find.text('Mayorista Andino'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1–10 de 87'), findsOneWidget);
    },
  );
}
