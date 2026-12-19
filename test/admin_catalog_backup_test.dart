import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/admin/admin_catalog_backup.dart';

Map<String, dynamic> supplier(String id, List<String> photos,
        {String? legacy}) =>
    {
      'supplier_id': id,
      'business_name': 'Proveedor $id',
      'rif': 'J-$id',
      'products': [
        {
          'id': 'producto-$id',
          'sku': '0001',
          'name': 'Producto $id',
          'price_usd': 15,
          'stock': 10,
          'min_order_qty': 1,
          'is_active': true,
          'image_urls': photos,
          'image_url': legacy,
        },
      ],
    };

Uint8List photo(String url) =>
    Uint8List.fromList([255, 216, 255, ...url.codeUnits]);

void main() {
  test(
      'transporta fotos, conserva los slots y separa el mismo SKU por proveedor',
      () async {
    final calls = <String>[];
    final zip = await buildAdminCatalogBackup([
      supplier('A', ['portada', 'lateral', 'detalle']),
      supplier('B', [], legacy: 'lateral'),
    ], fetchPhoto: (url) async {
      calls.add(url);
      return photo(url);
    });
    final contents = readAdminCatalogBackup(zip);
    final rows = [
      for (final catalog in contents.catalogs)
        (catalog['products'] as List).single as Map<String, dynamic>,
    ];
    expect(calls, ['portada', 'lateral', 'detalle']);
    expect(rows.map((row) => row['sku']), ['0001', '0001']);
    expect(contents.catalogs.map((c) => c['supplier_id']), ['A', 'B']);
    expect(contents.photos, hasLength(3));
    expect(
        (rows.first['photos'] as List).map((name) => contents.photos[name]), [
      photo('portada'),
      photo('lateral'),
      photo('detalle'),
    ]);
    expect((rows.last['photos'] as List).single,
        (rows.first['photos'] as List)[1]);
    final files = ZipDecoder().decodeBytes(zip);
    final excel = Excel.decodeBytes(
        files.findFile('catalogos.xlsx')!.content as List<int>);
    final sheet = excel['Proveedor A J-A'];
    expect(sheet.rows[3][8]?.value, TextCellValue('Portada'));
    expect(sheet.rows[4][8]?.value,
        TextCellValue('fotos/${(rows.first['photos'] as List).first}'));
  });

  test('rechaza fotos faltantes y rutas fuera del formato del ZIP', () async {
    final zip = await buildAdminCatalogBackup([
      supplier('A', ['portada']),
    ], fetchPhoto: (url) async => photo(url));
    final files = ZipDecoder().decodeBytes(zip);
    Uint8List incompleteZip({bool extraPath = false}) {
      final incomplete = Archive();
      for (final file
          in files.where((file) => !file.name.startsWith('fotos/'))) {
        final bytes = file.content as List<int>;
        incomplete
            .addFile(ArchiveFile.noCompress(file.name, bytes.length, bytes));
      }
      if (extraPath) {
        incomplete.addFile(ArchiveFile.noCompress(
            '../foto.jpeg', 3, Uint8List.fromList([255, 216, 255])));
      }
      return Uint8List.fromList(ZipEncoder().encode(incomplete)!);
    }

    expect(() => readAdminCatalogBackup(incompleteZip()),
        throwsA(isA<FormatException>()));
    expect(() => readAdminCatalogBackup(incompleteZip(extraPath: true)),
        throwsA(isA<FormatException>()));
  });

  test('una foto inaccesible impide entregar un respaldo incompleto', () async {
    await expectLater(
      buildAdminCatalogBackup([
        supplier('A', ['portada'])
      ], fetchPhoto: (_) async => throw StateError('falló la descarga')),
      throwsA(isA<FormatException>()
          .having((e) => e.message, 'mensaje', contains('SKU 0001'))),
    );
  });
}
