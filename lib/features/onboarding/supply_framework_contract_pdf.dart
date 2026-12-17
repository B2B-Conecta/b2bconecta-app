import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'supply_framework_contract_template.dart';

/// Genera el PDF del Contrato Marco rellenado (layout alineado a la plantilla).
abstract final class SupplyFrameworkContractPdf {
  /// Azul de título de la plantilla oficial (~marca B2B Conecta).
  static const _titleBlue = PdfColor.fromInt(0xFF0B57D0);

  static Future<Uint8List> build({
    required String businessName,
    required String rif,
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
    DateTime? issuedAt,
  }) async {
    final issued = issuedAt ?? DateTime.now().toUtc();
    final localIssued = issued.toLocal();
    final clauseList = SupplyFrameworkContractTemplate.clauses(
      businessName: businessName,
      rif: rif,
      actsOnOwnBehalf: actsOnOwnBehalf,
      representativeName: representativeName,
      representativeTitle: representativeTitle,
    );
    final sig = SupplyFrameworkContractTemplate.signatureBlock(
      businessName: businessName,
      actsOnOwnBehalf: actsOnOwnBehalf,
      representativeName: representativeName,
      representativeTitle: representativeTitle,
      issuedAt: localIssued,
    );

    pw.MemoryImage? logo;
    try {
      final bytes = await rootBundle.load(
        SupplyFrameworkContractTemplate.logoAssetPath,
      );
      logo = pw.MemoryImage(bytes.buffer.asUint8List());
    } catch (_) {
      logo = null;
    }

    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(48, 40, 48, 44),
        footer: (ctx) => pw.Text(
          'Plantilla ${SupplyFrameworkContractTemplate.templateVersion} · '
          'pág. ${ctx.pageNumber}/${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          textAlign: pw.TextAlign.center,
        ),
        build: (ctx) => [
          if (logo != null) ...[
            pw.Center(
              child: pw.Image(logo, height: 44, fit: pw.BoxFit.contain),
            ),
            pw.SizedBox(height: 14),
          ],
          pw.Text(
            SupplyFrameworkContractTemplate.title,
            style: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: _titleBlue,
            ),
            textAlign: pw.TextAlign.left,
          ),
          pw.SizedBox(height: 18),
          for (final clause in clauseList) ...[
            pw.Text(
              '${clause.number}. ${clause.heading}',
              style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 6),
            for (final paragraph in clause.paragraphs) ...[
              pw.Text(
                paragraph,
                style: const pw.TextStyle(fontSize: 10, height: 1.35),
                textAlign: pw.TextAlign.justify,
              ),
              pw.SizedBox(height: 8),
            ],
            for (final sub in clause.subClauses) ...[
              pw.Padding(
                padding: const pw.EdgeInsets.only(left: 8, bottom: 8),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.SizedBox(
                      width: 28,
                      child: pw.Text(
                        sub.number,
                        style: pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Text(
                        sub.text,
                        style: const pw.TextStyle(fontSize: 10, height: 1.35),
                        textAlign: pw.TextAlign.justify,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            pw.SizedBox(height: 6),
          ],
          pw.SizedBox(height: 10),
          pw.Text(
            'Lugar y fecha: ${sig.placeAndDate}',
            style: const pw.TextStyle(fontSize: 10, height: 1.35),
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            'Por ${SupplyFrameworkContractTemplate.platformLegalName}',
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            '${SupplyFrameworkContractTemplate.platformRepresentativeName}, '
            '${SupplyFrameworkContractTemplate.platformRepresentativeTitle}',
            style: const pw.TextStyle(fontSize: 10),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Firma: aceptación electrónica registrada en la plataforma',
            style: const pw.TextStyle(fontSize: 10),
          ),
          pw.SizedBox(height: 18),
          pw.Text(
            'Por el Proveedor',
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Nombre y cargo: ${sig.providerSignatory}',
            style: const pw.TextStyle(fontSize: 10),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Firma: aceptación electrónica en el registro '
            '(plantilla ${SupplyFrameworkContractTemplate.templateVersion})',
            style: const pw.TextStyle(fontSize: 10),
          ),
        ],
      ),
    );
    return doc.save();
  }
}
