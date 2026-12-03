import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/core/utils/document_pick_utils.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/features/orders/shared/order_document_preview.dart';

import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_payment_flow_copy.dart';
import 'importer_order_payment_status.dart';

/// Factura del proveedor (PDF o imagen).
class ImporterOrderInvoiceSection extends StatefulWidget {
  const ImporterOrderInvoiceSection({
    super.key,
    required this.request,
    required this.onChanged,
    this.hideMajorTitle = false,

    /// Junto a [hideMajorTitle] en carritos multi-línea: evita repetir el párrafo largo en cada línea.
    this.useCompactHelp = false,
    this.mobileManagement = false,

    /// Mismo carrito (`checkout_group_id`): una factura para todas las líneas; debe incluir [request].
    this.invoiceBundleLines,
  });

  final TransactionRequestModel request;
  final VoidCallback onChanged;
  final bool hideMajorTitle;
  final bool useCompactHelp;
  final bool mobileManagement;
  final List<TransactionRequestModel>? invoiceBundleLines;

  @override
  State<ImporterOrderInvoiceSection> createState() =>
      _ImporterOrderInvoiceSectionState();
}

class _ImporterOrderInvoiceSectionState
    extends State<ImporterOrderInvoiceSection> {
  bool _busy = false;

  TransactionRequestModel get _filaFacturaVisual {
    final b = widget.invoiceBundleLines;
    if (b == null || b.length <= 1) return widget.request;
    for (final r in b) {
      if (r.hasProveedorFactura) return r;
    }
    return widget.request;
  }

  bool get _unArchivoVariasLineas =>
      widget.invoiceBundleLines != null &&
      widget.invoiceBundleLines!.length > 1;

  bool get _algunaLineaConFactura {
    final b = widget.invoiceBundleLines;
    if (b == null || b.length <= 1) return widget.request.hasProveedorFactura;
    return b.any((r) => r.hasProveedorFactura);
  }

  bool get _todasLineasEditablesFactura {
    final b = widget.invoiceBundleLines;
    if (b == null || b.length <= 1) {
      return importerCanAttachInvoice(widget.request);
    }
    return b.every(importerCanAttachInvoice);
  }

  Future<void> _abrirFactura(BuildContext context) {
    return showOrderInvoicePreview(context, _filaFacturaVisual);
  }

  Future<void> _pickAndUploadProveedor(BuildContext context) async {
    if (_busy || !_todasLineasEditablesFactura) return;
    final r = widget.request;
    final bundle = widget.invoiceBundleLines;
    final onChanged = widget.onChanged;
    final mobileManagement = widget.mobileManagement;
    setState(() => _busy = true);
    try {
      final picked = await pickKycDocumentFromFile();
      if (picked == null || !context.mounted || !_todasLineasEditablesFactura) {
        return;
      }
      final bytes = picked.bytes;
      final name = picked.fileName;
      if (bundle != null && bundle.length > 1) {
        await SupabaseService.importerSubmitMotoconectaProveedorFacturaBundle(
          transactionRequestIds: bundle.map((e) => e.id).toList(),
          bytes: bytes,
          fileName: name,
        );
      } else {
        await SupabaseService.importerSubmitMotoconectaProveedorFactura(
          transactionRequestId: r.id,
          bytes: bytes,
          fileName: name,
        );
      }
      if (!context.mounted) {
        if (mobileManagement) onChanged();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(OrderPaymentFlowCopy.importadorFacturaExito),
          behavior: SnackBarBehavior.floating,
        ),
      );
      onChanged();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editable = _todasLineasEditablesFactura;
    if (widget.mobileManagement) return _mobileActions(context, editable);
    if (!editable && !_algunaLineaConFactura) {
      return const SizedBox.shrink();
    }
    final soloLectura = !editable;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.hideMajorTitle) ...[
          Text(
            soloLectura
                ? OrderPaymentFlowCopy.importadorFacturaTituloReferencia
                : OrderPaymentFlowCopy.importadorFacturaTitulo,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
        ],
        if (!widget.useCompactHelp) ...[
          Text(
            soloLectura
                ? OrderPaymentFlowCopy.importadorFacturaSoloLectura
                : (_unArchivoVariasLineas
                    ? OrderPaymentFlowCopy.importadorFacturaAyudaCarrito
                    : (widget.useCompactHelp
                        ? OrderPaymentFlowCopy.importadorFacturaAyudaCompacta
                        : OrderPaymentFlowCopy.importadorFacturaAyuda)),
            style: TextStyle(
              fontSize: 11,
              height: 1.35,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8)
        ],
        if (_algunaLineaConFactura) ...[
          Text(
            _filaFacturaVisual.proveedorFacturaFileName?.trim().isNotEmpty ==
                    true
                ? 'Archivo: ${_filaFacturaVisual.proveedorFacturaFileName}'
                : OrderPaymentFlowCopy.importadorFacturaRegistrada,
            style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
          ),
          Text(
            'Fecha: ${formatEsShortDateTime(_filaFacturaVisual.proveedorFacturaSubmittedAt)}',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _abrirFactura(context),
            icon: const MaterialLucideIcon(Icons.open_in_new_outlined, size: 18),
            label: Text(
              MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu
                  ? 'Ver factura'
                  : 'Ver / descargar',
            ),
          ),
        ],
        if (!soloLectura) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _busy ? null : () => _pickAndUploadProveedor(context),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_busy) ...[
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                  ] else
                    const MaterialLucideIcon(Icons.upload_file_outlined, size: 20),
                  if (!_busy) const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _algunaLineaConFactura
                          ? 'Reemplazar archivo'
                          : 'Adjuntar factura (PDF o imagen)',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (widget.useCompactHelp)
          ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Instrucciones de factura',
                  style: TextStyle(fontSize: 12)),
              children: [
                Text(
                  soloLectura
                      ? OrderPaymentFlowCopy.importadorFacturaSoloLectura
                      : (_unArchivoVariasLineas
                          ? OrderPaymentFlowCopy.importadorFacturaAyudaCarrito
                          : (widget.useCompactHelp
                              ? OrderPaymentFlowCopy
                                  .importadorFacturaAyudaCompacta
                              : OrderPaymentFlowCopy.importadorFacturaAyuda)),
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.35,
                    color: AppColors.textSecondary,
                  ),
                )
              ]),
      ],
    );
  }

  Widget _mobileActions(BuildContext context, bool editable) {
    final invoice = _filaFacturaVisual;
    final name = invoice.proveedorFacturaFileName?.trim();
    if (!_algunaLineaConFactura) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(editable
              ? 'Adjunta un PDF o una imagen para que la tienda pueda consultar la factura.'
              : 'Este pedido no tiene factura adjunta.'),
          if (editable) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : () => _pickAndUploadProveedor(context),
              icon: const MaterialLucideIcon(Icons.upload_file_outlined),
              label: Text(_busy ? 'Preparando factura…' : 'Adjuntar factura'),
            ),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(name == null || name.isEmpty ? 'Factura adjunta' : name,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        if (invoice.proveedorFacturaSubmittedAt case final submitted?)
          Text(formatEsShortDateTime(submitted)),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _abrirFactura(context),
          icon: const MaterialLucideIcon(Icons.open_in_new_outlined, size: 18),
          label: const Text('Ver factura'),
        ),
        if (editable)
          TextButton(
            onPressed: _busy ? null : () => _pickAndUploadProveedor(context),
            child: Text(_busy ? 'Preparando factura…' : 'Reemplazar factura'),
          ),
      ],
    );
  }
}
