import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/stored_file_actions.dart';
import 'package:motolink_pro_app/core/utils/stored_file_frame.dart';
import 'package:motolink_pro_app/core/utils/stored_file_name.dart';
import 'package:motolink_pro_app/core/utils/stored_file_page.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/payments/pago_metodo.dart';

/// Dato corto junto al archivo (método, fecha, estado).
class OrderDocumentDetail {
  const OrderDocumentDetail(this.label, this.value);

  final String label;
  final String value;
}

/// Factura del mayorista (proveedor → B2B), si el pedido ya tiene archivo.
Future<void> showOrderInvoicePreview(
  BuildContext context,
  TransactionRequestModel line,
) {
  final path = line.proveedorFacturaStoragePath?.trim();
  if (path == null || path.isEmpty) return Future.value();
  final received = line.proveedorFacturaSubmittedAt;
  return showOrderDocumentPreview(
    context,
    title: 'Factura',
    signedUrl: () => SupabaseService.createSignedUrlForOrderInvoice(path),
    fileName: line.proveedorFacturaFileName,
    details: [
      if (received != null)
        OrderDocumentDetail('Recibida', formatEsShortDateTime(received)),
    ],
  );
}

/// Factura B2B liberada para la tienda (archivo propio, no el del proveedor).
Future<void> showOrderFacturaB2bPreview(
  BuildContext context,
  TransactionRequestModel line,
) {
  final path = line.facturaB2bStoragePath?.trim();
  if (path == null ||
      path.isEmpty ||
      !line.hasFacturaB2bParaMinorista) {
    return Future.value();
  }
  final liberated = line.facturaB2bLiberadaAt;
  return showOrderDocumentPreview(
    context,
    title: 'Factura B2B',
    signedUrl: () => SupabaseService.createSignedUrlForOrderInvoice(path),
    fileName: line.facturaB2bFileName,
    details: [
      if (liberated != null)
        OrderDocumentDetail('Disponible', formatEsShortDateTime(liberated)),
    ],
  );
}

/// Comprobante de pago del minorista, si el pedido ya tiene archivo.
Future<void> showOrderPaymentProofPreview(
  BuildContext context,
  TransactionRequestModel line,
) {
  final path = line.comprobantePagoStoragePath?.trim();
  if (path == null || path.isEmpty) return Future.value();
  final method = line.pagoMetodo?.trim();
  final submitted = line.comprobantePagoSubmittedAt;
  return showOrderDocumentPreview(
    context,
    title: 'Comprobante de pago',
    signedUrl: () => SupabaseService.createSignedUrlForComprobantePago(path),
    fileName: line.comprobantePagoFileName,
    details: [
      if (method != null && method.isNotEmpty)
        OrderDocumentDetail('Método', PagoMetodo.labelEs(method)),
      if (submitted != null)
        OrderDocumentDetail('Registrado', formatEsShortDateTime(submitted)),
    ],
  );
}

TransactionRequestModel? orderInvoiceLine(Iterable<TransactionRequestModel> lines) {
  for (final line in lines) {
    if (line.hasFacturaB2bParaMinorista) return line;
  }
  return null;
}

TransactionRequestModel? orderPaymentProofLine(
  Iterable<TransactionRequestModel> lines,
) {
  for (final line in lines) {
    if (line.hasComprobantePago) return line;
  }
  return null;
}

/// Abre factura o comprobante.
///
/// En escritorio queda en un diálogo del pedido. En el panel estrecho conserva
/// la pantalla completa que ya usa el móvil.
Future<void> showOrderDocumentPreview(
  BuildContext context, {
  required String title,
  required Future<String> Function() signedUrl,
  String? fileName,
  List<OrderDocumentDetail> details = const [],
}) {
  final desktop =
      MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
  if (!desktop) {
    return openStoredFile(
      context,
      signedUrl: signedUrl,
      fileName: fileName,
    );
  }
  final height = MediaQuery.sizeOf(context).height;
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final theme = B2BThemeExtension.of(ctx);
      return Dialog(
        backgroundColor: theme.dialogSurface,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 720,
            maxHeight: math.min(height * 0.86, 760),
          ),
          child: _OrderDocumentPreview(
            title: title,
            loadUrl: signedUrl,
            fileName: fileName,
            details: details,
          ),
        ),
      );
    },
  );
}

class _OrderDocumentPreview extends StatefulWidget {
  const _OrderDocumentPreview({
    required this.title,
    required this.loadUrl,
    required this.fileName,
    required this.details,
  });

  final String title;
  final Future<String> Function() loadUrl;
  final String? fileName;
  final List<OrderDocumentDetail> details;

  @override
  State<_OrderDocumentPreview> createState() => _OrderDocumentPreviewState();
}

class _OrderDocumentPreviewState extends State<_OrderDocumentPreview> {
  String? _url;
  Object? _error;
  bool _loading = true;
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final url = await widget.loadUrl();
      if (!mounted) return;
      setState(() {
        _url = url;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _download() async {
    final url = _url;
    if (url == null || _downloading) return;
    setState(() => _downloading = true);
    try {
      await downloadStoredFile(url, _fileName);
    } catch (_) {
      if (!mounted) return;
      final theme = B2BThemeExtension.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No se pudo descargar el archivo.',
            style: TextStyle(color: theme.textPrimary),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  String get _fileName {
    final given = widget.fileName?.trim();
    if (given != null && given.isNotEmpty) return given;
    return widget.title;
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Cerrar',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: LucideIcon(LucideGlyph.close, color: theme.textPrimary),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: theme.borderSubtle),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            children: [
              for (final detail in widget.details)
                if (detail.value.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 120,
                          child: Text(
                            detail.label,
                            style: TextStyle(
                              color: theme.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            detail.value,
                            style: TextStyle(
                              color: theme.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              const SizedBox(height: 12),
              _preview(theme),
            ],
          ),
        ),
      ],
    );
  }

  Widget _preview(B2BThemeExtension theme) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null || _url == null) {
      return Text(
        'No pudimos abrir el archivo. Reintenta desde el pedido.',
        style: TextStyle(color: theme.warningFg, height: 1.4),
      );
    }
    final url = _url!;
    final image = storedFileIsImage(_fileName, url);
    final frame = image ? null : buildStoredFileFrame(url);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _fileName,
          style: TextStyle(
            color: theme.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.surfaceSubtle,
              border: Border.all(color: theme.borderSubtle),
            ),
            child: SizedBox(
              height: 360,
              child: frame ??
                  (image
                      ? Image.network(
                          url,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Center(
                            child: Text(
                              'No se pudo mostrar la imagen.',
                              style: TextStyle(color: theme.textSecondary),
                            ),
                          ),
                        )
                      : Center(
                          child: Text(
                            _fileName,
                            style: TextStyle(color: theme.textSecondary),
                          ),
                        )),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _downloading ? null : _download,
            icon: LucideIcon(
              LucideGlyph.download,
              size: 18,
              color: theme.textPrimary,
            ),
            label: const Text('Descargar'),
          ),
        ),
      ],
    );
  }
}
