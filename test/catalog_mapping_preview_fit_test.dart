import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import/catalog_import_mapping.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import/catalog_import_result.dart';
import 'package:motolink_pro_app/features/inventory/importer_flexible_import_screen.dart';

void main() {
  for (final width in [1024.0, 1440.0]) {
    testWidgets('catalog import options align at $width', (tester) async {
      tester.view.physicalSize = Size(width, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        home: ImporterFlexibleImportScreen(
          fileName: 'inventario.csv',
          bytes: Uint8List(0),
          fileMeta:
              const CatalogImportFileMeta(format: CatalogImportFileFormat.csv),
          preview: const CatalogImportPreview(
            headers: ['SKU', 'Nombre', 'Precio', 'Stock'],
            sampleRows: [
              {'SKU': 'A', 'Nombre': 'Freno', 'Precio': '12', 'Stock': '5'},
            ],
          ),
          pagoSoloDivisas: false,
        ),
      ));
      await tester.pumpAndSettle();
      Rect tile(String label, Type type) => tester.getRect(find
          .ancestor(of: find.text(label), matching: find.byType(type))
          .first);
      final update = tile('Actualizar todo', InkWell);
      final prices = tile('Solo precio y stock', InkWell);
      expect(update.right, lessThan(prices.left));
      expect(update.bottom, prices.bottom);
      expect(tile('En pausa (recomendado)', InkWell).bottom,
          tile('Visibles en catálogo', InkWell).bottom);
      final products = tile('Productos nuevos', Card);
      final advanced = tile('Opciones avanzadas', Card);
      if (width == 1440) {
        expect(products.right, lessThan(advanced.left));
        expect(products.bottom, advanced.bottom);
      } else {
        expect(products.bottom, lessThan(advanced.top));
      }
      expect(tester.takeException(), isNull);
    });
  }

  test('grows to 7 rows when the mapping card is tall enough', () {
    final fit = catalogMappingPreviewFit(
      mappingHeight: 560,
      previewHeight: 360,
      tableHeight: 220,
      sampleCount: 7,
    );
    expect(fit.rows, 7);
    expect(fit.height, greaterThan(220));
  });

  test('stops at the rows that still fit inside the mapping card', () {
    // chrome = 140. available = 390. (390 - 40 - 14) / 36 = 9.3 → cap 7.
    // A shorter card fits only 6 full rows.
    final fit = catalogMappingPreviewFit(
      mappingHeight: 140 + 40 + 14 + 36 * 6 + 10,
      previewHeight: 360,
      tableHeight: 220,
      sampleCount: 7,
    );
    expect(fit.rows, 6);
  });

  test('stays at 5 rows when one more row would pass the mapping card', () {
    final fit = catalogMappingPreviewFit(
      mappingHeight: 380,
      previewHeight: 360,
      tableHeight: 220,
      sampleCount: 7,
    );
    expect(fit.rows, catalogMappingPreviewInitialRows);
    expect(fit.height, catalogMappingPreviewInitialHeight);
  });

  test('stays at the initial size when the file has only 5 sample rows', () {
    final fit = catalogMappingPreviewFit(
      mappingHeight: 560,
      previewHeight: 360,
      tableHeight: 220,
      sampleCount: 5,
    );
    expect(fit.rows, 5);
    expect(fit.height, 220);
  });
}
