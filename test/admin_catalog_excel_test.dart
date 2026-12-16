import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:motolink_pro_app/features/admin/admin_catalog_excel.dart';
import 'package:motolink_pro_app/features/admin/admin_service.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xml/xml.dart';

void main() {
  test('exporta el índice y separa los productos del mismo SKU por proveedor',
      () {
    const part = PartModel(
      id: '1',
      nombre: 'Pastilla',
      sku: '0003',
      precio: 12.5,
      stock: 20,
      minOrderQty: 8,
      category: 'Frenos',
    );
    final bytes = buildAdminCatalogExcel([
      (
        supplierId: 'south',
        businessName: "O'Neill",
        rif: 'J-12345678-2',
        products: [
          part.copyWith(id: '2', isActive: false, salePriceUsd: 10.25),
        ],
      ),
      (
        supplierId: 'north',
        businessName: 'Frenos Norte',
        rif: 'J-12345678-1',
        products: [part],
      ),
    ]);
    final book = Excel.decodeBytes(bytes);
    expect(book.tables.keys, [
      'Índice',
      'Frenos Norte J-12345678-1',
      "O'Neill J-12345678-2",
    ]);
    expect(book.getDefaultSheet(), 'Índice');
    final index = book['Índice'];
    expect(index.rows[1].take(5).map((cell) => cell?.value), [
      TextCellValue('Frenos Norte'),
      TextCellValue('J-12345678-1'),
      const IntCellValue(1),
      const IntCellValue(1),
      const IntCellValue(0),
    ]);
    expect(
      index.rows[2][5]?.value,
      TextCellValue("O'Neill J-12345678-2"),
    );
    final worksheet =
        ZipDecoder().decodeBytes(bytes).findFile('xl/worksheets/sheet1.xml')!;
    final xml = XmlDocument.parse(utf8.decode(worksheet.content as List<int>));
    expect(
      {
        for (final link in xml.findAllElements('hyperlink'))
          link.getAttribute('ref'): link.getAttribute('location'),
      },
      {
        'F2': "'Frenos Norte J-12345678-1'!A1",
        'F3': "'O''Neill J-12345678-2'!A1",
      },
    );

    final north = book['Frenos Norte J-12345678-1'];
    final south = book["O'Neill J-12345678-2"];
    expect(north.rows[4].map((cell) => cell?.value), [
      TextCellValue('0003'),
      TextCellValue('Pastilla'),
      TextCellValue('Frenos'),
      const DoubleCellValue(12.5),
      null,
      const IntCellValue(20),
      const IntCellValue(8),
      TextCellValue('Publicado'),
    ]);
    expect(south.rows[4][7]?.value, TextCellValue('Oculto'));
    expect(south.rows[4][4]?.value, const DoubleCellValue(10.25));
  });

  test('conserva la identidad completa con nombres de hoja largos y repetidos',
      () {
    const name = 'Comercializadora: Accesorios [ / ] para motos 🏍️';
    const missing = (
      supplierId: '3',
      businessName: 'Índice',
      rif: 'Sin RIF',
      products: <PartModel>[],
    );
    final book = Excel.decodeBytes(buildAdminCatalogExcel([
      for (final id in ['1', '2'])
        (
          supplierId: id,
          businessName: name,
          rif: 'J-12345678-1',
          products: const <PartModel>[],
        ),
      missing,
    ]));
    final names = book.tables.keys.toList();
    expect(names.first, 'Índice');
    expect(names, hasLength(4));
    expect(names.map((name) => name.toLowerCase()).toSet(), hasLength(4));
    for (final shortName in names.skip(1).take(2)) {
      expect(shortName.length, lessThanOrEqualTo(31));
      expect(shortName, contains('J-12345678-1'));
      expect(shortName, isNot(matches(RegExp(r'[:\[\]/]'))));
      final sheet = book[shortName];
      expect(sheet.rows[0][1]?.value, TextCellValue(name));
      expect(sheet.rows[1][1]?.value, TextCellValue('J-12345678-1'));
      expect(
          sheet.rows[4][0]?.value, TextCellValue('Sin productos registrados'));
    }
    expect(book[names.last].rows[1][1]?.value, TextCellValue('Sin RIF'));
  });

  test('consulta páginas completas con los RPC administrativos existentes',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'fixture',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
      httpClient: MockClient((request) async {
        requests.add(request);
        final supplierList = request.url.path.endsWith('/owner_list_profiles');
        final query = request.url.queryParameters;
        final (start, end) = query['id'] == null ? (1, 500) : (501, 501);
        final rows = [
          for (var i = start; i <= end; i++)
            if (supplierList)
              {'id': '$i', 'business_name': 'Proveedor $i', 'rif': 'J-$i'}
            else
              {'id': '$i', 'name': 'Repuesto $i', 'is_active': i.isEven},
        ];
        return http.Response(
          jsonEncode(rows),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(() => Supabase.instance.dispose());

    final suppliers = await AdminService.listCatalogExportSuppliers();
    final products = await AdminService.listCatalogExportProducts('501');
    expect(suppliers, hasLength(501));
    expect(suppliers.last.rif, 'J-501');
    expect(products, hasLength(501));
    expect(products.last.isActive, isFalse);
    expect(requests, hasLength(4));
    expect(requests.first.url.queryParameters['role'], 'eq.importador');
    expect(requests.first.url.queryParameters['deactivated_at'], 'is.null');
    expect(requests[1].url.queryParameters['id'], 'gt.500');
    expect(jsonDecode(requests.last.body), {'p_importador_id': '501'});
    expect(requests.last.url.queryParameters['id'], 'gt.500');
  });
}
