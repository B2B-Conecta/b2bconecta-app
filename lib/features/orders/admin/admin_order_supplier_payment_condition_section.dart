import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/document_pick_utils.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_document_preview.dart';
import 'package:motolink_pro_app/features/orders/shared/order_supplier_payment_submission.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'package:motolink_pro_app/features/orders/shared/proveedor_pago_condicion.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Pago al proveedor (por grupo de proveedor):
/// Comprobante B2B → Importador con envío vigente, historial de evidencia previa
/// y bloqueo en solo lectura tras confirmación del importador.
/// La UI de «Condición para autorizar retiro» quedó retirada del flujo activo.
class AdminOrderSupplierPaymentConditionSection extends StatefulWidget {
  const AdminOrderSupplierPaymentConditionSection({
    super.key,
    required this.lines,
    this.onDone,
    this.submissionsLoader,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onDone;

  /// Cargador inyectable opcional (solo pruebas).
  final Future<List<OrderSupplierPaymentSubmission>> Function(
    List<TransactionRequestModel> lines,
  )? submissionsLoader;

  @override
  State<AdminOrderSupplierPaymentConditionSection> createState() =>
      _AdminOrderSupplierPaymentConditionSectionState();
}

class _AdminOrderSupplierPaymentConditionSectionState
    extends State<AdminOrderSupplierPaymentConditionSection> {
  bool _busyProof = false;
  PickedDocumentBytes? _pendingComprobante;
  List<OrderSupplierPaymentSubmission> _submissions = const [];

  List<TransactionRequestModel> get _activeLines {
    final active = activeOrderLines(widget.lines);
    return active.isNotEmpty ? active : widget.lines;
  }

  TransactionRequestModel? get _anchor =>
      _activeLines.isEmpty ? null : _activeLines.first;

  bool get _hasImporterInvoice =>
      _activeLines.any((l) => l.hasProveedorFactura);

  @override
  void initState() {
    super.initState();
    _loadSubmissions();
  }

  @override
  void didUpdateWidget(
    covariant AdminOrderSupplierPaymentConditionSection oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);
    final oldSig = oldWidget.lines
        .map((e) =>
            '${e.id}|${e.proveedorPagoSubmissionId}|${e.proveedorPagoRevisionEstado}|${e.proveedorPagoComprobanteStoragePath}|${e.proveedorFacturaStoragePath}')
        .join(',');
    final newSig = widget.lines
        .map((e) =>
            '${e.id}|${e.proveedorPagoSubmissionId}|${e.proveedorPagoRevisionEstado}|${e.proveedorPagoComprobanteStoragePath}|${e.proveedorFacturaStoragePath}')
        .join(',');
    if (oldSig != newSig) {
      _pendingComprobante = null;
      _loadSubmissions();
    }
  }

  Future<void> _loadSubmissions() async {
    final anchor = _anchor;
    if (anchor == null) return;
    try {
      final list = widget.submissionsLoader != null
          ? await widget.submissionsLoader!(widget.lines)
          : await OrdersService.fetchOrderSupplierPaymentSubmissions(
              anchorRequestIds: widget.lines.map((l) => l.id).toList(),
              checkoutGroupId:
                  anchor.checkoutGroupId ?? anchor.originalCheckoutGroupId,
              importadorId: anchor.ownerId,
            );
      if (!mounted) return;
      setState(() => _submissions = list);
    } catch (_) {
      // Mantiene la ficha utilizable aunque no haya historial adicional.
    }
  }

  Future<void> _pickComprobante() async {
    if (!_hasImporterInvoice) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Espere la factura del importador antes de adjuntar el comprobante.',
          ),
        ),
      );
      return;
    }
    final picked = await pickKycDocumentFromFile();
    if (!mounted || picked == null) return;
    setState(() => _pendingComprobante = picked);
  }

  Future<void> _sendComprobante() async {
    final anchor = _anchor;
    final pending = _pendingComprobante;
    if (anchor == null) return;
    if (!_hasImporterInvoice) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Registre primero la factura del importador a B2B.',
          ),
        ),
      );
      return;
    }
    if (pending == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Adjunte el comprobante de pago (PDF o imagen) antes de enviar.'),
        ),
      );
      return;
    }
    setState(() => _busyProof = true);
    try {
      final uploaded =
          await SupabaseService.adminUploadProveedorPagoComprobante(
        requestId: anchor.id,
        bytes: pending.bytes,
        fileName: pending.fileName,
      );
      await SupabaseService.adminConfirmaPagoProveedor(
        requestId: anchor.id,
        comprobanteStoragePath: uploaded.path,
        comprobanteFileName: uploaded.fileName,
      );
      if (!mounted) return;
      setState(() => _pendingComprobante = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Comprobante enviado al importador para confirmación.'),
        ),
      );
      await _loadSubmissions();
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendly(e))),
      );
    } finally {
      if (mounted) setState(() => _busyProof = false);
    }
  }

  void _openStoredProof(String path, String? fileName) {
    showOrderProveedorPagoComprobantePreview(
      context,
      storagePath: path,
      fileName: fileName,
    );
  }

  String _friendly(Object e) {
    final s = e.toString();
    final msg = RegExp(r'message:\s*([^,\n]+)').firstMatch(s)?.group(1) ??
        RegExp(r'Exception:\s*(.+)').firstMatch(s)?.group(1);
    if (msg != null && msg.trim().isNotEmpty) return msg.trim();
    return 'No se pudo actualizar el pago al proveedor.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final anchor = _anchor;
    if (anchor == null) return const SizedBox.shrink();

    final locked = widget.lines.any((l) => l.proveedorPagoRecibidoPorMayorista);
    final rejected =
        !locked && widget.lines.any((l) => l.proveedorPagoDiferenciaReportada);
    final pendingReview = !locked &&
        !rejected &&
        widget.lines.any((l) => l.proveedorPagoPendienteRevisionMayorista);

    final currentPath = anchor.proveedorPagoComprobanteStoragePath?.trim();
    final hasCurrentProof = currentPath != null && currentPath.isNotEmpty;
    final currentSubId = anchor.proveedorPagoSubmissionId?.trim();

    // Evidencia anterior conservada (rechazos / envíos sustituidos distintos al vigente).
    final priorEvidence = _submissions.where((s) {
      if (currentSubId != null && currentSubId.isNotEmpty) {
        return s.id != currentSubId;
      }
      return s.storagePath != currentPath;
    }).toList();

    final hasLegacyPrev = priorEvidence.isEmpty &&
        (anchor.proveedorPagoComprobantePrevStoragePath?.trim().isNotEmpty ??
            false);

    final historicCond = anchor.tieneProveedorPagoCondicion
        ? ProveedorPagoCondicion.labelEs(anchor.proveedorPagoCondicion)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (historicCond != null) ...[
          Text(
            'Acuerdo histórico de retiro: $historicCond'
            '${anchor.proveedorPagoHito != null ? ' · ${ProveedorPagoHito.labelEs(anchor.proveedorPagoHito)}' : ''}.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: theme.textMuted,
            ),
          ),
          const SizedBox(height: 8),
        ],

        // ── 2) Pago al proveedor: comprobante B2B → Importador ──────────────
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: locked ? theme.successBg : theme.surfaceSubtle,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: locked
                  ? theme.successFg.withOpacity(0.45)
                  : rejected
                      ? theme.warningFg.withOpacity(0.45)
                      : theme.borderSubtle,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  MaterialLucideIcon(
                    locked ? Icons.lock_outline : Icons.payments_outlined,
                    size: 18,
                    color: locked ? theme.successFg : theme.brand,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pago al proveedor (B2B → Importador)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: theme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (locked) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.surfaceCard,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: theme.successFg.withOpacity(0.35)),
                    ),
                    child: Text(
                      'Recepción del pago confirmada · bloqueado en solo lectura',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: theme.successFg,
                      ),
                    ),
                  ),
                ),
                if (anchor.proveedorPagoRevisionAt != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Confirmado por el importador el ${formatEsShortDateTime12h(anchor.proveedorPagoRevisionAt)}.',
                    style: TextStyle(fontSize: 12, color: theme.textSecondary),
                  ),
                ],
                if (hasCurrentProof) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => _openStoredProof(
                        currentPath,
                        anchor.proveedorPagoComprobanteFileName,
                      ),
                      icon: const MaterialLucideIcon(
                        Icons.visibility_outlined,
                        size: 16,
                      ),
                      label: const Text('Ver comprobante'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.brand,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                ],
              ] else ...[
                if (rejected) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.warningBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Comprobante rechazado por el importador',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: theme.warningFg,
                          ),
                        ),
                        if (anchor.proveedorPagoRevisionNota?.trim().isNotEmpty ??
                            false) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Motivo: ${anchor.proveedorPagoRevisionNota!.trim()}',
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.warningFg,
                              height: 1.35,
                            ),
                          ),
                        ],
                        if (anchor.proveedorPagoRevisionAt != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            formatEsShortDateTime12h(
                              anchor.proveedorPagoRevisionAt,
                            ),
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ] else if (pendingReview) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.brandContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Comprobante enviado'
                      '${anchor.proveedorPagoConfirmadoAt != null ? ' el ${formatEsShortDateTime12h(anchor.proveedorPagoConfirmadoAt)}' : ''}'
                      ' · esperando confirmación del importador.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.brand,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ] else if (!_hasImporterInvoice) ...[
                  Text(
                    'Espere la factura del importador a B2B para adjuntar y enviar el comprobante de pago.',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: theme.warningFg,
                    ),
                  ),
                  const SizedBox(height: 8),
                ] else ...[
                  Text(
                    'Adjunte y envíe el comprobante del pago B2B → Importador. '
                    'Al confirmar recepción el importador, factura y comprobante quedarán bloqueados.',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: theme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (hasCurrentProof)
                      OutlinedButton.icon(
                        onPressed: () => _openStoredProof(
                          currentPath,
                          anchor.proveedorPagoComprobanteFileName,
                        ),
                        icon: const MaterialLucideIcon(
                          Icons.visibility_outlined,
                          size: 16,
                        ),
                        label: Text(
                          rejected
                              ? 'Ver comprobante rechazado'
                              : 'Ver comprobante',
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.brand,
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: (_busyProof || !_hasImporterInvoice)
                          ? null
                          : _pickComprobante,
                      icon: const MaterialLucideIcon(
                        Icons.upload_file_outlined,
                        size: 16,
                      ),
                      label: Text(
                        !_hasImporterInvoice
                            ? 'Esperando factura'
                            : _pendingComprobante != null
                                ? 'Archivo listo'
                                : rejected
                                    ? 'Adjuntar nuevo'
                                    : hasCurrentProof
                                        ? 'Reemplazar comprobante'
                                        : 'Adjuntar comprobante',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.brand,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: (_busyProof ||
                              _pendingComprobante == null ||
                              !_hasImporterInvoice)
                          ? null
                          : _sendComprobante,
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.brand,
                        foregroundColor: theme.surfaceCard,
                        disabledBackgroundColor: theme.surfaceCard,
                        disabledForegroundColor: theme.textMuted,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: _busyProof
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: theme.surfaceCard,
                              ),
                            )
                          : const MaterialLucideIcon(
                              Icons.send_outlined,
                              size: 16,
                            ),
                      label: Text(
                        rejected
                            ? 'Reenviar comprobante'
                            : pendingReview
                                ? 'Enviar actualizado'
                                : 'Enviar comprobante',
                      ),
                    ),
                  ],
                ),
                if (_pendingComprobante != null) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _busyProof
                          ? null
                          : () => setState(() => _pendingComprobante = null),
                      child: Text(
                        'Quitar: ${_pendingComprobante!.fileName}',
                        style: TextStyle(
                          color: theme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ],
                if (!_hasImporterInvoice) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Bloqueado: falta la factura del importador.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textMuted,
                    ),
                  ),
                ],
              ],
              if (priorEvidence.isNotEmpty || hasLegacyPrev) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: theme.borderSubtle),
                const SizedBox(height: 8),
                Text(
                  'Evidencia anterior conservada',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: theme.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                if (priorEvidence.isNotEmpty)
                  for (final prev in priorEvidence)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${prev.displayFileName} · ${SupplierPaymentSubmissionStatus.labelEs(prev.status)}'
                              '${prev.rejectionReason != null ? ' (${prev.rejectionReason})' : ''}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: theme.textSecondary,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          TextButton(
                            onPressed: () => _openStoredProof(
                              prev.storagePath,
                              prev.fileName,
                            ),
                            child: const Text('Ver'),
                          ),
                        ],
                      ),
                    )
                else if (hasLegacyPrev)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => _openStoredProof(
                        anchor.proveedorPagoComprobantePrevStoragePath!,
                        anchor.proveedorPagoComprobantePrevFileName,
                      ),
                      icon: const MaterialLucideIcon(
                        Icons.history_outlined,
                        size: 16,
                      ),
                      label: const Text('Ver anterior'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.brand,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
