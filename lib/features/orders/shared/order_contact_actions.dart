import 'dart:convert';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/utils/excel_file_export.dart';

Uri? orderContactMapsUri(String? value) {
  final uri = Uri.tryParse(value?.trim() ?? '');
  if (uri == null || !['http', 'https'].contains(uri.scheme) || uri.host.isEmpty) {
    return null;
  }
  return uri;
}

class OrderContactActions extends StatelessWidget {
  const OrderContactActions({
    super.key,
    this.businessName,
    this.rif,
    this.phone,
    this.fiscalAddress,
    this.mapsUri,
  });

  final String? businessName;
  final String? rif;
  final String? phone;
  final String? fiscalAddress;
  final Uri? mapsUri;

  String get _name => businessName?.trim() ?? '';
  String get _rif => rif?.trim() ?? '';
  String get _phone => phone?.trim() ?? '';
  String get _address => fiscalAddress?.trim() ?? '';

  String get _contactText => [
        if (_name.isNotEmpty) _name,
        if (_rif.isNotEmpty) 'RIF: $_rif',
        if (_phone.isNotEmpty) 'Teléfono: $_phone',
        if (_address.isNotEmpty) 'Dirección fiscal: $_address',
        if (mapsUri != null) 'Mapa: $mapsUri',
      ].join('\n');

  static String _escape(String value) => value
      .replaceAll('\\', r'\\')
      .replaceAll(RegExp(r'\r\n|\r|\n'), r'\n')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,');

  Uint8List _vcard() {
    final name = _escape(_name.isEmpty ? 'Contacto comercial' : _name);
    final phone = _escape(_phone);
    final address = _escape(_address);
    final rif = _escape(_rif);
    final lines = [
      'BEGIN:VCARD',
      'VERSION:3.0',
      'FN:$name',
      'N:$name;;;;',
      if (_name.isNotEmpty) 'ORG:$name',
      if (phone.isNotEmpty) 'TEL;TYPE=WORK:$phone',
      if (address.isNotEmpty) 'ADR;TYPE=WORK:;;$address;;;;',
      if (mapsUri != null) 'URL:$mapsUri',
      if (rif.isNotEmpty) 'NOTE:RIF: $rif',
      'END:VCARD',
    ];
    final card = StringBuffer();
    for (final line in lines) {
      var lineBytes = 0;
      for (final rune in line.runes) {
        final character = String.fromCharCode(rune);
        final characterBytes = utf8.encode(character).length;
        if (lineBytes + characterBytes > 75) {
          card.write('\r\n ');
          lineBytes = 1;
        }
        card.write(character);
        lineBytes += characterBytes;
      }
      card.write('\r\n');
    }
    return Uint8List.fromList(utf8.encode(card.toString()));
  }

  void _feedback(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _copy(BuildContext context) async {
    try {
      await Clipboard.setData(ClipboardData(text: _contactText));
      _feedback(context, 'Datos de contacto copiados.');
    } catch (_) {
      _feedback(context, 'No se pudieron copiar los datos de contacto.');
    }
  }

  Future<void> _export(BuildContext context) async {
    final slug = _name
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final name = slug.isEmpty ? 'contacto-comercial' : slug;
    final bytes = _vcard();
    try {
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        final box = context.findRenderObject() as RenderBox?;
        final origin = box != null && box.hasSize
            ? box.localToGlobal(Offset.zero) & box.size
            : null;
        await Share.shareXFiles(
          [XFile.fromData(bytes, mimeType: 'text/vcard')],
          fileNameOverrides: ['$name.vcf'],
          sharePositionOrigin: origin,
        );
        return;
      }
      final result = await saveBytesForExport(
        name: name,
        bytes: bytes,
        ext: 'vcf',
        mimeType: MimeType.other,
      );
      if (result == ExcelExportResult.saved) {
        _feedback(context, 'Archivo de contacto guardado.');
      }
    } catch (_) {
      _feedback(context, 'No se pudo exportar el contacto.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_contactText.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          TextButton.icon(
            onPressed: () => _copy(context),
            icon: const Icon(Icons.copy_outlined, size: 16),
            label: const Text('Copiar datos'),
          ),
          TextButton.icon(
            onPressed: () => _export(context),
            icon: const Icon(Icons.contact_page_outlined, size: 16),
            label: const Text('Exportar contacto'),
          ),
        ],
      ),
    );
  }
}
