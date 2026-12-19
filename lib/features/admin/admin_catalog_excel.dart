import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:xml/xml.dart';

typedef AdminCatalog = ({
  String supplierId,
  String businessName,
  String rif,
  List<PartModel> products,
});

const _indexName = 'Índice';
const _maxSheetNameLength = 31;

/// Un solo libro con el índice al inicio y el catálogo de cada proveedor.
Uint8List buildAdminCatalogExcel(
  List<AdminCatalog> catalogs, {
  Map<String, List<String>>? photoPaths,
}) {
  final excel = Excel.createExcel();
  excel.rename(excel.getDefaultSheet()!, _indexName);
  final index = excel[_indexName];
  final headerStyle = CellStyle(
    backgroundColorHex: ExcelColor.fromHexString('#0046D5'),
    fontColorHex: ExcelColor.white,
    bold: true,
  );
  final linkStyle = CellStyle(
    fontColorHex: ExcelColor.fromHexString('#0046D5'),
    underline: Underline.Single,
  );
  final usedNames = {_indexName.toLowerCase(), 'history'};
  _writeHeader(
      index,
      0,
      const [
        'Nombre comercial',
        'RIF',
        'Productos',
        'Publicados',
        'Ocultos',
        'Hoja',
      ],
      headerStyle);
  _setColumnWidths(index, const [48, 20, 14, 14, 14, 36]);
  final indexLinks = <XmlElement>[];

  final sorted = [...catalogs]..sort((a, b) {
      final byName =
          a.businessName.toLowerCase().compareTo(b.businessName.toLowerCase());
      if (byName != 0) return byName;
      return a.supplierId.compareTo(b.supplierId);
    });
  for (final catalog in sorted) {
    final sheetName = _supplierSheetName(catalog, usedNames);
    final sheet = excel[sheetName];
    final published = catalog.products.where((part) => part.isActive).length;
    final total = catalog.products.length;
    index.appendRow([
      TextCellValue(catalog.businessName),
      TextCellValue(catalog.rif),
      IntCellValue(total),
      IntCellValue(published),
      IntCellValue(total - published),
      TextCellValue(sheetName),
    ]);
    indexLinks.add(XmlElement(XmlName('hyperlink'), [
      XmlAttribute(XmlName('ref'), 'F${index.maxRows}'),
      XmlAttribute(
          XmlName('location'), "'${sheetName.replaceAll("'", "''")}'!A1"),
    ]));
    index
        .cell(CellIndex.indexByColumnRow(
          columnIndex: 5,
          rowIndex: index.maxRows - 1,
        ))
        .cellStyle = linkStyle;

    sheet.appendRow([
      TextCellValue('Nombre comercial'),
      TextCellValue(catalog.businessName),
    ]);
    sheet.appendRow([TextCellValue('RIF'), TextCellValue(catalog.rif)]);
    _writeHeader(
        sheet,
        3,
        [
          'SKU',
          'Producto',
          'Categoría',
          'Precio base (REF)',
          'Oferta (USD)',
          'Stock',
          'Cantidad mínima',
          'Estado',
          if (photoPaths != null) ...['Portada', 'Foto 2', 'Foto 3'],
        ],
        headerStyle);
    _setColumnWidths(sheet, [
      22,
      49,
      25,
      20,
      17,
      12,
      19,
      15,
      if (photoPaths != null) ...[34, 34, 34],
    ]);
    final products = [...catalog.products]..sort((a, b) {
        final byName = a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());
        if (byName != 0) return byName;
        return a.id.compareTo(b.id);
      });
    for (final part in products) {
      final offer = part.salePriceUsd;
      sheet.appendRow([
        TextCellValue(part.sku ?? ''),
        TextCellValue(part.nombre),
        TextCellValue(part.category ?? ''),
        DoubleCellValue(part.precio),
        offer == null ? null : DoubleCellValue(offer),
        IntCellValue(part.stock),
        IntCellValue(part.minOrderQtyEffective),
        TextCellValue(part.isActive ? 'Publicado' : 'Oculto'),
        if (photoPaths != null)
          for (final path in photoPaths[part.id] ?? const <String>[])
            TextCellValue(path),
      ]);
    }
    if (products.isEmpty) {
      sheet.appendRow([TextCellValue('Sin productos registrados')]);
    }
  }

  final bytes = excel.encode();
  if (bytes == null) throw StateError('No se pudo generar el archivo Excel.');
  return indexLinks.isEmpty
      ? Uint8List.fromList(bytes)
      : _writeIndexHyperlinks(bytes, indexLinks);
}

/// The Excel writer keeps the renamed default sheet in sheet1.xml.
/// Internal hyperlinks in that worksheet need only a location, not a relationship.
Uint8List _writeIndexHyperlinks(List<int> bytes, List<XmlElement> links) {
  final original = ZipDecoder().decodeBytes(bytes);
  final index = original.findFile('xl/worksheets/sheet1.xml')!;
  final document = XmlDocument.parse(utf8.decode(index.content as List<int>));
  final worksheet = document.rootElement;
  final afterData =
      worksheet.children.indexOf(worksheet.getElement('sheetData')!);
  worksheet.children.insert(
    afterData + 1,
    XmlElement(XmlName('hyperlinks'), [], links),
  );
  final xmlBytes = utf8.encode(document.toXmlString());
  final updated = Archive();
  for (final entry in original) {
    updated.addFile(identical(entry, index)
        ? ArchiveFile(index.name, xmlBytes.length, xmlBytes)
        : entry);
  }
  final encoded = ZipEncoder().encode(updated);
  if (encoded == null) throw StateError('No se pudo guardar el índice.');
  return Uint8List.fromList(encoded);
}

void _writeHeader(
  Sheet sheet,
  int row,
  List<String> labels,
  CellStyle style,
) {
  for (final (column, label) in labels.indexed) {
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: column, rowIndex: row))
      ..value = TextCellValue(label)
      ..cellStyle = style;
  }
}

void _setColumnWidths(Sheet sheet, List<double> widths) {
  for (final (column, width) in widths.indexed) {
    sheet.setColumnWidth(column, width);
  }
}

String _supplierSheetName(AdminCatalog catalog, Set<String> usedNames) {
  final name = _cleanSheetName(catalog.businessName);
  final base = name.isEmpty ? 'Proveedor' : name;
  final rif = _shorten(_cleanSheetName(catalog.rif), 21);
  final identifier = rif.isEmpty || catalog.rif == 'Sin RIF' ? '' : ' $rif';
  for (var number = 1;; number++) {
    final suffix = number == 1 ? '' : ' ($number)';
    final room = _maxSheetNameLength - identifier.length - suffix.length;
    final candidate = '${_shorten(base, room)}$identifier$suffix';
    if (usedNames.add(candidate.toLowerCase())) return candidate;
  }
}

String _cleanSheetName(String value) => value
    .replaceAll(RegExp(r'[\x00-\x1F\\/:?*\[\]]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .replaceAll(RegExp(r"^[' ]+|[' ]+$"), '');

String _shorten(String value, int limit) {
  if (value.length <= limit) return value;
  final last = value.codeUnitAt(limit - 1);
  final end = last >= 0xD800 && last <= 0xDBFF ? limit - 1 : limit;
  return value.substring(0, end).replaceAll(RegExp(r"[' ]+$"), '');
}
