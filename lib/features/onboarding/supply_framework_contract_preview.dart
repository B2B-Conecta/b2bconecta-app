import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';

import 'supply_framework_contract_template.dart';

/// Vista previa del contrato generado (texto) + descarga PDF.
class SupplyFrameworkContractPreviewPage extends StatelessWidget {
  const SupplyFrameworkContractPreviewPage({
    super.key,
    required this.bodyText,
    required this.pdfBytes,
    required this.fileName,
  });

  final String bodyText;
  final Uint8List pdfBytes;
  final String fileName;

  static Future<void> open(
    BuildContext context, {
    required String bodyText,
    required Uint8List pdfBytes,
    required String fileName,
  }) {
    final desktop =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    if (desktop) {
      return showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: B2BThemeExtension.of(ctx).dialogSurface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720, maxHeight: 860),
            child: SupplyFrameworkContractPreviewPage(
              bodyText: bodyText,
              pdfBytes: pdfBytes,
              fileName: fileName,
            ),
          ),
        ),
      );
    }
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SupplyFrameworkContractPreviewPage(
          bodyText: bodyText,
          pdfBytes: pdfBytes,
          fileName: fileName,
        ),
      ),
    );
  }

  Future<void> _download(BuildContext context) async {
    final theme = B2BThemeExtension.of(context);
    try {
      await FileSaver.instance.saveFile(
        name: fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
        bytes: pdfBytes,
        ext: 'pdf',
        mimeType: MimeType.pdf,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Contrato descargado.',
            style: TextStyle(color: theme.textPrimary),
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: theme.surfaceCard,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo descargar: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final isDialog = ModalRoute.of(context)?.isCurrent != true ||
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  SupplyFrameworkContractTemplate.title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Descargar PDF',
                onPressed: () => _download(context),
                icon: Icon(Icons.download_outlined, color: theme.brand),
              ),
              IconButton(
                tooltip: 'Cerrar',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(Icons.close, color: theme.textSecondary),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: theme.borderSubtle),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: SelectableText(
              bodyText,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: theme.textPrimary,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: FilledButton(
            onPressed: () => Navigator.of(context).maybePop(),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Volver al formulario'),
          ),
        ),
      ],
    );

    if (isDialog &&
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu) {
      return Material(
        color: theme.dialogSurface,
        borderRadius: BorderRadius.circular(16),
        child: body,
      );
    }

    return Scaffold(
      backgroundColor: theme.surfaceCard,
      body: SafeArea(child: body),
    );
  }
}
