import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/inventory/product_images.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_catalog_excel.dart';
import 'admin_service.dart';

const adminCatalogZipLimit = 200 * 1024 * 1024;
const _photoLimit = 10 * 1024 * 1024;
const _manifestLimit = 8 * 1024 * 1024;
final _photoName = RegExp(r'^[a-f0-9]{64}\.(jpeg|png|webp)$');
const _fields = [
  'sku',
  'name',
  'category',
  'price_usd',
  'sale_price_usd',
  'stock',
  'min_order_qty',
  'is_active',
  'description',
  'compatibility',
  'has_warranty',
  'custom_fields',
  'discount_rules',
  'source_supplier_name',
  'parent_sku',
  'variant_attribute_name',
  'variant_attribute_value',
  'variant_attributes',
];

typedef CatalogRestoreCounts = ({int inserted, int updated});
typedef CatalogBackupContents = ({
  List<Map<String, dynamic>> catalogs,
  Map<String, Uint8List> photos,
});

Future<Uint8List> exportAdminCatalogBackup() async {
  final suppliers = await AdminService.listCatalogExportSuppliers();
  if (suppliers.isEmpty) {
    throw const FormatException('No hay proveedores para respaldar.');
  }
  final sources = <Map<String, dynamic>>[
    for (final s in suppliers)
      {
        'supplier_id': s.id,
        'business_name': s.businessName ?? 'Proveedor sin nombre',
        'rif': s.rif ?? '',
        'products': await AdminService.listCatalogBackupProducts(s.id),
      },
  ];
  final client = http.Client();
  try {
    return await buildAdminCatalogBackup(sources, fetchPhoto: (url) async {
      final uri = Uri.tryParse(url);
      if (uri == null ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          (uri.scheme != 'https' &&
              !(uri.scheme == 'http' &&
                  (uri.host == 'localhost' || uri.host == '127.0.0.1')))) {
        throw const FormatException('URL de foto inválida.');
      }
      final response = await client
          .send(http.Request('GET', uri))
          .timeout(const Duration(seconds: 25));
      if (response.statusCode != 200 ||
          (response.contentLength ?? 0) > _photoLimit) {
        throw const FormatException('Foto inaccesible o demasiado grande.');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 25))) {
        if (bytes.length + chunk.length > _photoLimit) {
          throw const FormatException('Una foto supera 10 MB.');
        }
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    });
  } finally {
    client.close();
  }
}

Future<Uint8List> buildAdminCatalogBackup(
  List<Map<String, dynamic>> sources, {
  required Future<Uint8List> Function(String url) fetchPhoto,
}) async {
  final catalogs = <Map<String, dynamic>>[];
  final workbook = <AdminCatalog>[];
  final workbookPhotos = <String, List<String>>{};
  final photos = <String, Uint8List>{};
  final knownUrls = <String, String>{};
  var photoBytes = 0;
  for (final source in sources) {
    final products = <Map<String, dynamic>>[];
    final displayProducts = <PartModel>[];
    final skus = <String>{};
    final supplier = source['business_name'] as String;
    for (final row
        in (source['products'] as List).cast<Map<String, dynamic>>()) {
      final part = PartModel.fromJson(row);
      final sku = part.sku?.trim() ?? '';
      if (sku.isEmpty || !skus.add(sku.toLowerCase())) {
        throw FormatException(
            'SKU vacío o repetido en $supplier: ${part.nombre}.');
      }
      final gallery = <String>[];
      for (final url in parseProductImageUrlsJson(
        row['image_urls'],
        legacyImageUrl: row['image_url'] as String?,
      )) {
        try {
          var file = knownUrls[url];
          if (file == null) {
            final bytes = await fetchPhoto(url);
            file = _photoFile(bytes);
            if (!photos.containsKey(file)) {
              photoBytes += bytes.length;
              if (photoBytes > adminCatalogZipLimit) {
                throw const FormatException('El respaldo supera 200 MB.');
              }
              photos[file] = bytes;
            }
            knownUrls[url] = file;
          }
          gallery.add(file);
        } catch (error) {
          final detail = error is FormatException
              ? error.message
              : 'No se pudo descargar.';
          throw FormatException(
              'Foto ${gallery.length + 1} de $supplier, SKU $sku. $detail');
        }
      }
      products.add(
          {for (final field in _fields) field: row[field], 'photos': gallery});
      displayProducts.add(part);
      workbookPhotos[part.id] = [for (final name in gallery) 'fotos/$name'];
    }
    catalogs.add({...source, 'products': products});
    workbook.add((
      supplierId: source['supplier_id'] as String,
      businessName: supplier,
      rif: source['rif'] as String,
      products: displayProducts,
    ));
  }
  final manifest =
      utf8.encode(jsonEncode({'version': 1, 'catalogs': catalogs}));
  if (manifest.length > _manifestLimit) {
    throw const FormatException('Los datos del respaldo superan 8 MB.');
  }
  final excel = buildAdminCatalogExcel(workbook, photoPaths: workbookPhotos);
  if (photoBytes + manifest.length + excel.length > adminCatalogZipLimit) {
    throw const FormatException('El respaldo supera 200 MB.');
  }
  final archive = Archive();
  void add(String name, List<int> bytes) =>
      archive.addFile(ArchiveFile.noCompress(name, bytes.length, bytes));
  add('catalogos.json', manifest);
  add('catalogos.xlsx', excel);
  for (final entry in photos.entries) {
    add('fotos/${entry.key}', entry.value);
  }
  final zip = ZipEncoder().encode(archive);
  if (zip == null || zip.length > adminCatalogZipLimit) {
    throw const FormatException('No se pudo crear un ZIP de hasta 200 MB.');
  }
  return Uint8List.fromList(zip);
}

CatalogBackupContents readAdminCatalogBackup(Uint8List bytes) {
  if (bytes.length > adminCatalogZipLimit) {
    throw const FormatException('El ZIP supera 200 MB.');
  }
  final directory = ZipDirectory.read(InputStream(bytes));
  final entries = <String, Uint8List>{};
  var total = 0;
  for (final header in directory.fileHeaders) {
    final file = header.file!;
    final name = file.filename;
    final isPhoto =
        name.startsWith('fotos/') && _photoName.hasMatch(name.substring(6));
    final raw = file.rawContent!;
    total += raw.length;
    if ((!isPhoto && name != 'catalogos.json' && name != 'catalogos.xlsx') ||
        file.compressionMethod != 0 ||
        (file.flags & 1) != 0 ||
        raw.length != file.uncompressedSize ||
        total > adminCatalogZipLimit ||
        entries.containsKey(name) ||
        (name == 'catalogos.json' && raw.length > _manifestLimit) ||
        (isPhoto && raw.length > _photoLimit)) {
      throw const FormatException(
          'El ZIP no coincide con el formato de respaldo.');
    }
    final content = raw.toUint8List();
    if (getCrc32(content) != file.crc32) {
      throw const FormatException('El ZIP contiene un archivo dañado.');
    }
    entries[name] = content;
  }
  final manifest = entries.remove('catalogos.json');
  if (manifest == null || entries.remove('catalogos.xlsx') == null) {
    throw const FormatException(
        'El respaldo requiere catalogos.xlsx y catalogos.json.');
  }
  final decoded = jsonDecode(utf8.decode(manifest));
  if (decoded is! Map<String, dynamic> ||
      decoded['version'] != 1 ||
      decoded['catalogs'] is! List ||
      (decoded['catalogs'] as List).isEmpty) {
    throw const FormatException('Versión o contenido de respaldo inválido.');
  }
  final catalogs = (decoded['catalogs'] as List).cast<Map<String, dynamic>>();
  final photos = <String, Uint8List>{};
  for (final catalog in catalogs) {
    for (final row
        in (catalog['products'] as List).cast<Map<String, dynamic>>()) {
      final gallery = (row['photos'] as List).cast<String>();
      if (gallery.length > kMaxProductImages) {
        throw const FormatException('Una galería supera 3 fotos.');
      }
      for (final name in gallery) {
        if (photos.containsKey(name)) continue;
        final photo = entries['fotos/$name'];
        if (photo == null || name != _photoFile(photo)) {
          throw FormatException(
              'Foto ausente o alterada en el SKU ${row['sku']}.');
        }
        photos[name] = photo;
      }
    }
  }
  if (photos.length != entries.length) {
    throw const FormatException('El ZIP contiene fotos sin asociar.');
  }
  return (catalogs: catalogs, photos: photos);
}

String _photoFile(Uint8List data) {
  if (data.length > _photoLimit) {
    throw const FormatException('Una foto supera 10 MB.');
  }
  bool matches(int offset, List<int> signature) =>
      data.length >= offset + signature.length &&
      signature.indexed.every((item) => data[offset + item.$1] == item.$2);
  final String extension;
  if (matches(0, [255, 216, 255])) {
    extension = 'jpeg';
  } else if (matches(0, [137, 80, 78, 71, 13, 10, 26, 10])) {
    extension = 'png';
  } else if (matches(0, [82, 73, 70, 70]) && matches(8, [87, 69, 66, 80])) {
    extension = 'webp';
  } else {
    throw const FormatException('Usa fotos JPG, PNG o WEBP.');
  }
  return '${sha256.convert(data)}.$extension';
}

Future<CatalogRestoreCounts> restoreAdminCatalogBackup(
  CatalogBackupContents backup, {
  required bool preview,
}) async {
  final uid = SupabaseAccess.currentUserId;
  if (uid == null) throw StateError('Inicia sesión para restaurar catálogos.');
  final storage =
      SupabaseAccess.client.storage.from(SupabaseAccess.productImagesBucket);
  final bucketUrl = storage.getPublicUrl('').replaceFirst(RegExp(r'/+$'), '');
  if (!preview) {
    final uploads = <String, String>{};
    for (final catalog in backup.catalogs) {
      for (final row
          in (catalog['products'] as List).cast<Map<String, dynamic>>()) {
        for (final (index, photo)
            in (row['photos'] as List).cast<String>().indexed) {
          uploads['${index + 1}-$photo'] = photo;
        }
      }
    }
    for (final upload in uploads.entries) {
      if (SupabaseAccess.currentUserId != uid) {
        throw StateError('Cambió la sesión.');
      }
      final path = '$uid/catalog-restore/${upload.key}';
      final photo = backup.photos[upload.value]!;
      final extension = upload.value.split('.').last;
      try {
        await storage.uploadBinary(path, photo,
            fileOptions: FileOptions(contentType: 'image/$extension'));
      } on StorageException catch (error) {
        if (error.statusCode != '409' && error.error != 'Duplicate') rethrow;
        final existing = await storage.download(path);
        if (sha256.convert(existing) != sha256.convert(photo)) rethrow;
      }
    }
  }
  if (SupabaseAccess.currentUserId != uid) {
    throw StateError('Cambió la sesión.');
  }
  final result = await SupabaseAccess.client.rpc<Map<String, dynamic>>(
    'admin_restore_catalog_backup',
    params: {
      'p_catalogs': backup.catalogs,
      'p_dry_run': preview,
      'p_bucket_url': bucketUrl
    },
  );
  return (
    inserted: result['inserted'] as int,
    updated: result['updated'] as int
  );
}
