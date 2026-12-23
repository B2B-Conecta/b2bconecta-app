import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/document_pick_utils.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_document_preview.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_payment_flow_copy.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'importer_order_payment_status.dart';

/// Factura del importador a nombre de B2B Conecta (PDF o imagen).
/// Bloqueada en solo lectura cuando el pago al proveedor fue confirmado.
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

  List<TransactionRequestModel> get _rawLines {
    final b = widget.invoiceBundleLines;
    if (b == null || b.isEmpty)
      return <TransactionRequestModel>[widget.request];
    return b;
  }

  /// Partidas vigentes del grupo del proveedor (excluye partidas retiradas por
  /// ajuste aceptado, que permanecen solo en el historial).
  List<TransactionRequestModel> get _scopeLines => activeOrderLines(_rawLines);

  TransactionRequestModel get _filaFacturaVisual {
    final scope = _scopeLines;
    for (final r in scope) {
      if (r.hasProveedorFactura) return r;
    }
    if (scope.isNotEmpty) return scope.first;
    return widget.request;
  }

  bool get _unArchivoVariasLineas => _scopeLines.length > 1;

  bool get _algunaLineaConFactura =>
      _scopeLines.any((r) => r.hasProveedorFactura);

  bool get _bloqueadaPorPagoConfirmado =>
      _scopeLines.any((r) => r.proveedorCompraBloqueada);

  bool get _todasLineasEditablesFactura =>
      _scopeLines.isNotEmpty &&
      !_bloqueadaPorPagoConfirmado &&
      _scopeLines.every(importerCanAttachInvoice);

  Future<void> _abrirFactura(BuildContext context) {
    return showOrderInvoicePreview(context, _filaFacturaVisual);
  }

  Future<void> _pickAndUploadProveedor(BuildContext context) async {
    if (_busy || !_todasLineasEditablesFactura) return;
    final scope = _scopeLines;
    if (scope.isEmpty) return;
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
      if (scope.length > 1) {
        await SupabaseService.importerSubmitMotoconectaProveedorFacturaBundle(
          transactionRequestIds: scope.map((e) => e.id).toList(),
          bytes: bytes,
          fileName: name,
        );
      } else {
        await SupabaseService.importerSubmitMotoconectaProveedorFactura(
          transactionRequestId: scope.single.id,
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
        SnackBar(content: Text(_friendlyUploadError(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Muestra un mensaje breve y seguro al proveedor sin exponer detalles
  /// internos de base de datos o almacenamiento.
  String _friendlyUploadError(Object error) {
    if (error is StateError) {
      final msg = error.message.trim();
      if (msg.isNotEmpty) return msg;
    }
    if (error is ArgumentError) {
      final msg = error.message?.toString().trim() ?? '';
      if (msg.isNotEmpty) return msg;
    }
    return 'No se pudo registrar la factura en este momento. Intente nuevamente.';
  }

  Widget _statusNotices(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final invoice = _filaFacturaVisual;
    final assistedByB2b = invoice.proveedorFacturaCargadaPorB2b;
    final reviewed = invoice.proveedorFacturaRevisada;
    final locked = _bloqueadaPorPagoConfirmado;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (assistedByB2b) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: theme.brandContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Factura del importador · cargada por B2B',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: theme.brand,
                ),
              ),
            ),
          ),
        ],
        if (reviewed) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.successBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'B2B Conecta confirmó recepción de su factura'
              '${invoice.proveedorFacturaRevisadaAt != null ? ' · ${formatEsShortDateTime12h(invoice.proveedorFacturaRevisadaAt)}' : ''}. '
              'Esto no registra un pago.',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: theme.successFg,
                height: 1.3,
              ),
            ),
          ),
        ],
        if (locked) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              MaterialLucideIcon(
                Icons.lock_outline,
                size: 15,
                color: theme.successFg,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Pago confirmado · factura bloqueada en solo lectura.',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final editable = _todasLineasEditablesFactura;
    final blockReason = importerInvoiceAttachBlockReasonForLines(_rawLines);
    if (widget.mobileManagement) return _mobileActions(context, editable);
    if (!editable && !_algunaLineaConFactura) {
      if (blockReason == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.hideMajorTitle) ...[
            Text(
              OrderPaymentFlowCopy.importadorFacturaTitulo,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: theme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            blockReason,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: theme.warningFg,
            ),
          ),
        ],
      );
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
              color: theme.textPrimary,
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
                    : OrderPaymentFlowCopy.importadorFacturaAyuda),
            style: TextStyle(
              fontSize: 11,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (!editable && blockReason != null && !_algunaLineaConFactura) ...[
          Text(
            blockReason,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: theme.warningFg,
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (_algunaLineaConFactura) ...[
          Text(
            _filaFacturaVisual.proveedorFacturaFileName?.trim().isNotEmpty ==
                    true
                ? 'Archivo: ${_filaFacturaVisual.proveedorFacturaFileName}'
                : OrderPaymentFlowCopy.importadorFacturaRegistrada,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: theme.textPrimary,
            ),
          ),
          Text(
            'Fecha: ${formatEsShortDateTime(_filaFacturaVisual.proveedorFacturaSubmittedAt)}',
            style: TextStyle(fontSize: 11, color: theme.textSecondary),
          ),
          _statusNotices(context),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _abrirFactura(context),
            icon:
                const MaterialLucideIcon(Icons.open_in_new_outlined, size: 18),
            label: const Text('Ver factura'),
          ),
        ],
        if (!soloLectura) ...[
          const SizedBox(height: 8),
          Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: _algunaLineaConFactura &&
                        MediaQuery.sizeOf(context).width >=
                            AppBreakpoints.mobileMenu
                    ? null
                    : double.infinity,
                child: OutlinedButton(
                  onPressed:
                      _busy ? null : () => _pickAndUploadProveedor(context),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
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
                        const MaterialLucideIcon(Icons.upload_file_outlined,
                            size: 20),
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
              )),
        ],
        if (widget.useCompactHelp && !soloLectura)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              'Instrucciones de factura',
              style: TextStyle(fontSize: 12, color: theme.textSecondary),
            ),
            children: [
              Text(
                _unArchivoVariasLineas
                    ? OrderPaymentFlowCopy.importadorFacturaAyudaCarrito
                    : OrderPaymentFlowCopy.importadorFacturaAyudaCompacta,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.35,
                  color: theme.textSecondary,
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _mobileActions(BuildContext context, bool editable) {
    final theme = B2BThemeExtension.of(context);
    final invoice = _filaFacturaVisual;
    final name = invoice.proveedorFacturaFileName?.trim();
    final blockReason = importerInvoiceAttachBlockReasonForLines(_rawLines);
    if (!_algunaLineaConFactura) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            editable
                ? 'Adjunta un PDF o una imagen de su factura a nombre de B2B Conecta.'
                : (blockReason ?? 'Este pedido no tiene factura adjunta.'),
            style: TextStyle(
              color: editable ? theme.textSecondary : theme.warningFg,
              fontWeight: editable ? FontWeight.w400 : FontWeight.w600,
            ),
          ),
          if (editable) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : () => _pickAndUploadProveedor(context),
              style: FilledButton.styleFrom(
                backgroundColor: theme.brand,
                foregroundColor: theme.surfaceCard,
              ),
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
        Text(
          name == null || name.isEmpty ? 'Factura adjunta' : name,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: theme.textPrimary,
          ),
        ),
        if (invoice.proveedorFacturaSubmittedAt case final submitted?)
          Text(
            formatEsShortDateTime(submitted),
            style: TextStyle(fontSize: 12, color: theme.textSecondary),
          ),
        _statusNotices(context),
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
