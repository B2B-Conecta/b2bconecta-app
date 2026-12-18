import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/stored_file_actions.dart';
import 'package:motolink_pro_app/core/utils/stored_file_frame.dart';
import 'package:motolink_pro_app/core/utils/stored_file_name.dart';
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

/// Factura B2B a la tienda (archivo propio, no el del proveedor).
///
/// [requireReleased] limita la vista al archivo ya liberado (p. ej. Aliado).
Future<void> showOrderFacturaB2bPreview(
  BuildContext context,
  TransactionRequestModel line, {
  bool requireReleased = false,
}) {
  final path = line.facturaB2bStoragePath?.trim();
  if (path == null || path.isEmpty) return Future.value();
  if (requireReleased && !line.hasFacturaB2bParaMinorista) {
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

/// Comprobante de pago B2B → Importador.
Future<void> showOrderProveedorPagoComprobantePreview(
  BuildContext context, {
  required String storagePath,
  String? fileName,
  List<OrderDocumentDetail> details = const [],
}) {
  final path = storagePath.trim();
  if (path.isEmpty) return Future.value();
  return showOrderDocumentPreview(
    context,
    title: 'Comprobante de pago B2B',
    signedUrl: () => SupabaseService.createSignedUrlForOrderInvoice(path),
    fileName: fileName,
    details: details,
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

/// Abre factura o comprobante en un diálogo dentro de la vista del pedido
/// (Web y Móvil). Esc cierra en Web; al cerrar se conserva pestaña y scroll.
Future<void> showOrderDocumentPreview(
  BuildContext context, {
  required String title,
  required Future<String> Function() signedUrl,
  String? fileName,
  List<OrderDocumentDetail> details = const [],
}) {
  final size = MediaQuery.sizeOf(context);
  final desktop = size.width >= AppBreakpoints.mobileMenu;
  final height = size.height;
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) {
      final theme = B2BThemeExtension.of(ctx);
      return Dialog(
        backgroundColor: theme.dialogSurface,
        insetPadding: EdgeInsets.symmetric(
          horizontal: desktop ? 24 : 12,
          vertical: desktop ? 24 : 16,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: desktop ? 720 : size.width,
            maxHeight: math.min(height * (desktop ? 0.86 : 0.92), 760),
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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'No se pudo abrir «$_fileName». Comprueba permisos o reintenta.',
            style: TextStyle(color: theme.warningFg, height: 1.4),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () {
              setState(() {
                _loading = true;
                _error = null;
                _url = null;
              });
              _load();
            },
            icon: LucideIcon(
              LucideGlyph.refreshCw,
              size: 16,
              color: theme.brand,
            ),
            label: const Text('Reintentar'),
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.brand,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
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
                      ? InteractiveViewer(
                          minScale: 0.8,
                          maxScale: 4,
                          child: Image.network(
                            url,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => Center(
                              child: Text(
                                'No se pudo mostrar la imagen.',
                                style: TextStyle(color: theme.textSecondary),
                              ),
                            ),
                          ),
                        )
                      : Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Vista previa no disponible para este formato.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: theme.textSecondary),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _fileName,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: theme.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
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
