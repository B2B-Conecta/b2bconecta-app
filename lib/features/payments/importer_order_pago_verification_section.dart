import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'mobile_payment_declaration_summary.dart';

import 'package:motolink_pro_app/features/orders/shared/order_document_preview.dart';

import 'pago_metodo.dart';
import 'pago_revision_estado.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/features/ads/meta_pixel.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/features/orders/shared/b2b_order_panel_widgets.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_order_payment_status.dart';

/// Verificación del comprobante declarado por el aliado (Zelle, Pago Móvil, USDT, transferencia, efectivo).
class ImporterOrderPagoVerificationSection extends StatefulWidget {
  const ImporterOrderPagoVerificationSection({
    super.key,
    required this.request,
    required this.onChanged,

    /// En el mismo panel, varias líneas: el padre muestra el producto; oculta el título repetido.
    this.hideMajorTitle = false,
    this.compactHelp = false,
    this.mobileManagement = false,

    /// Mismo carrito e importador: un comprobante y una revisión para todas las líneas.
    this.bundleLines,
  });

  final TransactionRequestModel request;
  final VoidCallback onChanged;
  final bool hideMajorTitle;
  final bool compactHelp;
  final bool mobileManagement;

  /// Si se informa con 2+ filas, la UI y la acción de aprobar/rechazar aplican a todas.
  final List<TransactionRequestModel>? bundleLines;

  @override
  State<ImporterOrderPagoVerificationSection> createState() =>
      _ImporterOrderPagoVerificationSectionState();
}

class _ImporterOrderPagoVerificationSectionState
    extends State<ImporterOrderPagoVerificationSection> {
  bool _busy = false;

  bool get _usaBundle =>
      widget.bundleLines != null && widget.bundleLines!.length > 1;

  List<TransactionRequestModel> get _lines =>
      _usaBundle ? widget.bundleLines! : [widget.request];

  bool get _canReview =>
      _lines.every(importerCanReviewPayment) &&
      importerPaymentProofPaths(_lines).length <= 1;

  Future<void> _abrirComprobante(BuildContext context) {
    return showOrderPaymentProofPreview(context, _comprobanteRefParaAbrir());
  }

  /// Línea de referencia para método, archivo y fechas (tras comprobante unificado debería alinearse).
  TransactionRequestModel _comprobanteRefParaAbrir() {
    if (!_usaBundle) return widget.request;
    final withFile = _lines.where((r) => r.hasComprobantePago).toList();
    return withFile.isNotEmpty ? withFile.first : widget.request;
  }

  Future<void> _setEstado(BuildContext context, String estado) async {
    if (_busy || !_canReview) return;
    final onChanged = widget.onChanged;
    final mobileManagement = widget.mobileManagement;
    String? nota;
    if (estado == PagoRevisionEstado.rechazado) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
              mobileManagement && !_comprobanteRefParaAbrir().hasComprobantePago
                  ? 'Rechazar declaración'
                  : 'Rechazar comprobante'),
          content: TextField(
            onChanged: (value) => nota = value.trim(),
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Motivo (opcional)',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Rechazar'),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted || _busy || !_canReview) return;
    }

    setState(() => _busy = true);
    try {
      final lines = _lines;
      final ids = lines.map((e) => e.id).toList();
      if (_usaBundle) {
        await SupabaseService.importadorSetPagoRevisionEstadoBundle(
          transactionRequestIds: ids,
          nuevoEstado: estado,
          rechazoNota: nota,
        );
      } else {
        await SupabaseService.importadorSetPagoRevisionEstado(
          transactionRequestId: ids.single,
          nuevoEstado: estado,
          rechazoNota: nota,
        );
      }
      if (estado == PagoRevisionEstado.aprobado) {
        final groupId = lines.first.checkoutGroupId?.trim();
        if (groupId != null && groupId.isNotEmpty) {
          trackPurchase(
            orderId: groupId,
            valueUsd: lines.fold<double>(0, (s, l) => s + l.precioTotal),
          );
        } else {
          for (final line in lines) {
            trackPurchase(
              orderId: line.id,
              valueUsd: line.precioTotal,
            );
          }
        }
      }
      if (!context.mounted) {
        if (mobileManagement) onChanged();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            estado == PagoRevisionEstado.aprobado
                ? 'Pago acreditado.'
                : 'Comprobante rechazado.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      onChanged();
    } catch (e) {
      if (mobileManagement) onChanged();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _labelConfirmarPago(TransactionRequestModel r) {
    if (r.pagoMetodo?.trim() == PagoMetodo.efectivo && !r.hasComprobantePago) {
      return 'Confirmar efectivo recibido';
    }
    return 'Confirmar pago recibido';
  }

  static String _etiquetaEstado(String pe) {
    switch (pe) {
      case PagoRevisionEstado.pendiente:
        return 'Pendiente';
      case PagoRevisionEstado.enRevision:
        return 'Por revisar';
      case PagoRevisionEstado.aprobado:
        return 'Acreditado';
      case PagoRevisionEstado.rechazado:
        return 'Rechazado';
      default:
        return pe;
    }
  }

  Widget _paymentHelp(String text, {TextStyle? style}) {
    final message = Text(text, style: style);
    if (!widget.compactHelp) return message;
    return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('Cómo registrar el pago',
            style: TextStyle(fontSize: 12)),
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 8), child: message)
        ]);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mobileManagement) return _mobileActions(context);
    if (_usaBundle) {
      return _buildBundle(context);
    }
    return _buildSingle(context);
  }

  Widget _mobileActions(BuildContext context) {
    final ref = _comprobanteRefParaAbrir();
    final differentProofs = importerPaymentProofPaths(_lines).length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (differentProofs)
          const Text(
              'Las partidas tienen comprobantes distintos. Abre el comprobante de referencia y contacta a soporte si necesitas conciliarlos.'),
        if (ref.hasComprobantePago)
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _abrirComprobante(context),
            icon: const MaterialLucideIcon(Icons.receipt_long_outlined, size: 18),
            label: Text(differentProofs
                ? 'Ver comprobante de referencia'
                : 'Ver comprobante'),
          ),
        if (_canReview) ...[
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _setEstado(context, PagoRevisionEstado.aprobado),
            child: Text(_labelConfirmarPago(ref)),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => _setEstado(context, PagoRevisionEstado.rechazado),
            child: Text(ref.hasComprobantePago
                ? 'Rechazar comprobante'
                : 'Rechazar declaración'),
          ),
        ],
      ],
    );
  }

  Widget _buildBundle(BuildContext context) {
    final ref = _comprobanteRefParaAbrir();

    final pathsDistintos = importerPaymentProofPaths(_lines).length;

    final estadosDistintos =
        _lines.map((e) => e.pagoEstadoRevisionEfectivo).toSet();
    final pe = estadosDistintos.length == 1
        ? estadosDistintos.first
        : ref.pagoEstadoRevisionEfectivo;

    final mostrarAcciones = _canReview;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Comprobante de pago de la tienda minorista',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          if (pathsDistintos > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Hay comprobantes distintos entre líneas (datos anteriores). Use «Ver comprobante»; si no coincide, contacte a B2B Conecta.',
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.amber.shade900,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ),
          if (estadosDistintos.length > 1) ...[
            const SizedBox(height: 4),
            Text(
              'Estado de revisión distinto entre líneas —detalle: '
              '${_lines.map((r) => _etiquetaEstado(r.pagoEstadoRevisionEfectivo)).join(", ")}',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.brandBlue,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 8),
          ],
          Text(
            ref.pagoMetodo != null && ref.pagoMetodo!.trim().isNotEmpty
                ? 'Método declarado: ${PagoMetodo.labelEs(ref.pagoMetodo!)}'
                : 'Método declarado: —',
            style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
          ),
          if (ref.comprobantePagoSubmittedAt != null) ...[
            MobilePaymentDeclarationSummary(request: ref),
            const SizedBox(height: 4),
            Text(
              'Registrado: ${formatEsShortDateTime(ref.comprobantePagoSubmittedAt)}',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            estadosDistintos.length == 1
                ? 'Estado: ${_etiquetaEstado(pe)}'
                : 'Estado (referencia): ${_etiquetaEstado(pe)}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.blueGrey.shade900,
            ),
          ),
          if (pe == PagoRevisionEstado.rechazado &&
              ref.pagoComprobanteRechazoNota != null &&
              ref.pagoComprobanteRechazoNota!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Motivo del rechazo: ${ref.pagoComprobanteRechazoNota}',
              style: TextStyle(
                fontSize: 11,
                color: Colors.red.shade800,
                height: 1.3,
              ),
            ),
          ],
          if (ref.hasComprobantePago) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _abrirComprobante(context),
              icon: const MaterialLucideIcon(Icons.receipt_long_outlined, size: 18),
              label: Text(pathsDistintos > 1
                  ? 'Ver comprobante (referencia)'
                  : 'Ver comprobante'),
            ),
          ],
          if (mostrarAcciones) ...[
            const SizedBox(height: 10),
            B2bActionButtonRow(
              secondary: OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _setEstado(context, PagoRevisionEstado.rechazado),
                child: const Text('Rechazar'),
              ),
              primary: FilledButton(
                onPressed: _busy
                    ? null
                    : () => _setEstado(context, PagoRevisionEstado.aprobado),
                child: Text(_labelConfirmarPago(ref)),
              ),
            ),
          ],
          if (!_lines.any(importerCanReviewPayment))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _paymentHelp(
                ref.pagoMetodo?.trim() == PagoMetodo.efectivo
                    ? 'La tienda minorista puede declarar pago en efectivo desde su ficha del pedido.'
                    : 'La tienda minorista declara método y comprobante en su ficha del pedido.',
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSingle(BuildContext context) {
    final r = widget.request;
    final pe = r.pagoEstadoRevisionEfectivo;
    final mostrarAcciones = importerCanReviewPayment(r);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.hideMajorTitle) ...[
            Text(
              'Pago de la tienda minorista',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            r.pagoMetodo != null && r.pagoMetodo!.trim().isNotEmpty
                ? 'Método declarado: ${PagoMetodo.labelEs(r.pagoMetodo!)}'
                : 'Método declarado: —',
            style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
          ),
          if (r.comprobantePagoSubmittedAt != null) ...[
            const SizedBox(height: 4),
            Text(
              'Registrado: ${formatEsShortDateTime(r.comprobantePagoSubmittedAt)}',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Estado: ${_etiquetaEstado(pe)}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.blueGrey.shade900,
            ),
          ),
          if (pe == PagoRevisionEstado.rechazado &&
              r.pagoComprobanteRechazoNota != null &&
              r.pagoComprobanteRechazoNota!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Motivo del rechazo: ${r.pagoComprobanteRechazoNota}',
              style: TextStyle(
                fontSize: 11,
                color: Colors.red.shade800,
                height: 1.3,
              ),
            ),
          ],
          if (r.hasComprobantePago) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _abrirComprobante(context),
              icon: const MaterialLucideIcon(Icons.receipt_long_outlined, size: 18),
              label: const Text('Ver comprobante'),
            ),
          ],
          if (r.esPedidoMoroso &&
              r.status == TransactionRequestStatus.entregado &&
              mostrarAcciones) ...[
            const SizedBox(height: 6),
            const Text(
              'La tienda minorista recibió el pedido con pago pendiente. Revise el comprobante y confirme el pago.',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: AppColors.brandBlue,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (mostrarAcciones) ...[
            const SizedBox(height: 10),
            B2bActionButtonRow(
              secondary: OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _setEstado(context, PagoRevisionEstado.rechazado),
                child: const Text('Rechazar'),
              ),
              primary: FilledButton(
                onPressed: _busy
                    ? null
                    : () => _setEstado(context, PagoRevisionEstado.aprobado),
                child: Text(_labelConfirmarPago(r)),
              ),
            ),
          ],
          if (!mostrarAcciones &&
              pe != PagoRevisionEstado.aprobado &&
              pe != PagoRevisionEstado.rechazado)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _paymentHelp(
                r.pagoMetodo?.trim() == PagoMetodo.efectivo
                    ? 'La tienda minorista puede declarar pago en efectivo desde su ficha del pedido.'
                    : 'La tienda minorista puede declarar método y adjuntar comprobante desde su ficha del pedido.',
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}
