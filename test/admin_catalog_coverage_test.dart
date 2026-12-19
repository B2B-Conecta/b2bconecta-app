import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/admin/admin_catalog_coverage.dart';
import 'package:motolink_pro_app/features/admin/admin_catalog_excel.dart';
import 'package:motolink_pro_app/features/admin/admin_user_monitoring_panel.dart';
import 'package:motolink_pro_app/features/catalog/catalog_filters.dart';

const _published = ImporterOption(
  id: '11111111-1111-1111-1111-111111111111',
  businessName: 'Repuestos Delta',
);

const _without = ImporterOption(
  id: '22222222-2222-2222-2222-222222222222',
  businessName: 'Accesorios Punto Fijo',
);

void main() {
  test('separa importadores con y sin catálogo publicado', () {
    final coverage = splitImportersByPublishedCatalog(
      importers: const [_published, _without],
      publishedOwnerIds: {_published.id},
    );
    expect(coverage.published.map((e) => e.id), [_published.id]);
    expect(coverage.withoutCatalog.map((e) => e.id), [_without.id]);
  });

  testWidgets('el total de catálogos abre los proveedores', (tester) async {
    final pending = Completer<List<AdminCatalog>>();
    var exports = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminUserMonitoringPanel(
            loadRows: ({role, required period}) async => const [],
            loadCatalogExport: () {
              exports++;
              return pending.future;
            },
            loadCatalogCoverage: () async => const AdminCatalogCoverage(
              published: [_published],
              withoutCatalog: [_without],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1'), findsWidgets);
    await tester.tap(find.byKey(const Key('admin-published-catalogs-stat')));
    await tester.pumpAndSettle();

    expect(find.text('Catálogos publicados'), findsWidgets);
    expect(find.text('Descargar respaldo ZIP'), findsOneWidget);
    expect(find.text('Restaurar ZIP'), findsOneWidget);
    expect(find.text('Repuestos Delta'), findsOneWidget);
    expect(find.text('Accesorios Punto Fijo'), findsOneWidget);
    expect(find.text('Publicado'), findsOneWidget);
    expect(find.text('Sin catálogo'), findsOneWidget);

    await tester.tap(find.text('Publicados · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Repuestos Delta'), findsOneWidget);
    expect(find.text('Accesorios Punto Fijo'), findsNothing);

    await tester.tap(find.text('Sin catálogo · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Repuestos Delta'), findsNothing);
    expect(find.text('Accesorios Punto Fijo'), findsOneWidget);

    await tester.tap(find.text('Exportar catálogos'));
    await tester.pump();
    final exporting = find.ancestor(
      of: find.text('Exportando…'),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
    );
    expect(tester.widget<OutlinedButton>(exporting).onPressed, isNull);
    await tester.tap(exporting);
    expect(exports, 1);
    pending.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('No hay proveedores para exportar.'), findsOneWidget);
    expect(find.text('Exportar catálogos'), findsOneWidget);
  });
}
