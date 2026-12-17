import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/stored_file_page.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_supplier_payment_submission.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'package:motolink_pro_app/features/orders/shared/proveedor_pago_revision_estado.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Pago B2B → importador: comprobante vigente, confirmación/rechazo,
/// evidencia previa conservada y bloqueo en solo lectura tras confirmación.
class ImporterB2bPagoComprobanteSection extends StatefulWidget {
  const ImporterB2bPagoComprobanteSection({
    super.key,
    required this.lines,
    this.onChanged,
    this.highlightReview = false,
    this.submissionsLoader,
    this.onRespondOverride,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onChanged;
  final bool highlightReview;

  /// Cargador inyectable opcional (solo pruebas).
  final Future<List<OrderSupplierPaymentSubmission>> Function(
    List<TransactionRequestModel> lines,
  )? submissionsLoader;

  /// Manejador inyectable opcional de respuesta (solo pruebas).
  final Future<void> Function(
    String requestId,
    String decision,
    String? motivo,
    String? submissionId,
  )? onRespondOverride;

  @override
  State<ImporterB2bPagoComprobanteSection> createState() =>
      _ImporterB2bPagoComprobanteSectionState();
}

class _ImporterB2bPagoComprobanteSectionState
    extends State<ImporterB2bPagoComprobanteSection> {
  bool _busy = false;
  final _motivoCtrl = TextEditingController();
  bool _rejecting = false;
  List<OrderSupplierPaymentSubmission> _submissions = const [];

  TransactionRequestModel? get _ref {
    for (final r in widget.lines) {
      if (r.proveedorPagoConfirmado || r.hasProveedorPagoComprobante) {
        return r;
      }
    }
    return widget.lines.isEmpty ? null : widget.lines.first;
  }

  @override
  void initState() {
    super.initState();
    _loadSubmissions();
  }

  @override
  void didUpdateWidget(covariant ImporterB2bPagoComprobanteSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSig = oldWidget.lines
        .map((l) =>
            '${l.id}|${l.proveedorPagoSubmissionId}|${l.proveedorPagoRevisionEstado}|${l.proveedorPagoComprobanteStoragePath}')
        .join(',');
    final newSig = widget.lines
        .map((l) =>
            '${l.id}|${l.proveedorPagoSubmissionId}|${l.proveedorPagoRevisionEstado}|${l.proveedorPagoComprobanteStoragePath}')
        .join(',');
    if (oldSig != newSig) {
      _loadSubmissions();
    }
  }

  @override
  void dispose() {
    _motivoCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSubmissions() async {
    final r = _ref;
    if (r == null) return;
    try {
      final list = widget.submissionsLoader != null
          ? await widget.submissionsLoader!(widget.lines)
          : await OrdersService.fetchOrderSupplierPaymentSubmissions(
              anchorRequestIds: widget.lines.map((l) => l.id).toList(),
              checkoutGroupId: r.checkoutGroupId ?? r.originalCheckoutGroupId,
              importadorId: r.ownerId,
            );
      if (!mounted) return;
      setState(() => _submissions = list);
    } catch (_) {
      // Mantiene la sección funcional con el estado de la fila principal.
    }
  }

  void _openProof(String path, String? fileName) {
    final clean = path.trim();
    if (clean.isEmpty) return;
    openStoredFile(
      context,
      signedUrl: () => SupabaseService.createSignedUrlForOrderInvoice(clean),
      fileName: fileName,
    );
  }

  String _friendlyError(Object e) {
    final s = e.toString();
    final msg = RegExp(r'message:\s*([^,\n]+)').firstMatch(s)?.group(1) ??
        RegExp(r'Exception:\s*(.+)').firstMatch(s)?.group(1);
    if (msg != null && msg.trim().isNotEmpty) return msg.trim();
    return 'No se pudo registrar su respuesta.';
  }

  Future<void> _confirm(String? activeSubmissionId) async {
    final r = _ref;
    if (r == null || _busy) return;
    setState(() => _busy = true);
    try {
      if (widget.onRespondOverride != null) {
        await widget.onRespondOverride!(
          r.id,
          SupplierPaymentSubmissionStatus.confirmado,
          null,
          activeSubmissionId,
        );
      } else {
        await SupabaseService.importadorRespondePagoB2b(
          requestId: r.id,
          decision: SupplierPaymentSubmissionStatus.confirmado,
          submissionId: activeSubmissionId,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Recepción del pago confirmada. Factura y comprobante quedaron bloqueados en solo lectura.',
          ),
        ),
      );
      await _loadSubmissions();
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject(String? activeSubmissionId) async {
    final r = _ref;
    if (r == null || _busy) return;
    final motivo = _motivoCtrl.text.trim();
    if (motivo.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Indique el motivo del rechazo (mín. 4 caracteres).'),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      if (widget.onRespondOverride != null) {
        await widget.onRespondOverride!(
          r.id,
          SupplierPaymentSubmissionStatus.rechazado,
          motivo,
          activeSubmissionId,
        );
      } else {
        await SupabaseService.importadorRespondePagoB2b(
          requestId: r.id,
          decision: SupplierPaymentSubmissionStatus.rechazado,
          motivo: motivo,
          submissionId: activeSubmissionId,
        );
      }
      if (!mounted) return;
      setState(() {
        _rejecting = false;
        _motivoCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Comprobante rechazado. B2B Conecta podrá reenviar un nuevo comprobante.',
          ),
        ),
      );
      await _loadSubmissions();
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final r = _ref;
    if (r == null) return const SizedBox.shrink();

    final confirmedByAdmin = r.proveedorPagoConfirmado;
    final currentPath = r.proveedorPagoComprobanteStoragePath?.trim();
    final hasProof = currentPath != null && currentPath.isNotEmpty;
    final locked = r.proveedorPagoRecibidoPorMayorista;
    final rejected = !locked && r.proveedorPagoDiferenciaReportada;
    final needsReview =
        !locked && !rejected && r.proveedorPagoPendienteRevisionMayorista;

    final activeSubId = r.proveedorPagoSubmissionId?.trim();
    final currentSubmission = activeSubId != null && activeSubId.isNotEmpty
        ? _submissions.where((s) => s.id == activeSubId).firstOrNull
        : _submissions.firstOrNull;
    final effectiveSubId = currentSubmission?.id ?? activeSubId;

    // Solo el envío vigente en estado pendiente admite decisión del importador.
    final canRespond = needsReview &&
        (currentSubmission == null || currentSubmission.isPending);

    final priorEvidence = _submissions.where((s) {
      if (effectiveSubId != null && effectiveSubId.isNotEmpty) {
        return s.id != effectiveSubId;
      }
      return s.storagePath != currentPath;
    }).toList();

    final hasLegacyPrev = priorEvidence.isEmpty &&
        (r.proveedorPagoComprobantePrevStoragePath?.trim().isNotEmpty ?? false);

    final revisionLabel = locked
        ? 'Recepción del pago confirmada · bloqueado'
        : rejected
            ? 'Comprobante rechazado · esperando nuevo envío'
            : needsReview
                ? 'Comprobante vigente · pendiente de confirmación'
                : ProveedorPagoRevisionEstado.labelEs(
                    r.proveedorPagoRevisionEstado,
                  );

    final highlight = widget.highlightReview || canRespond;

    final Color statusBg;
    final Color statusFg;
    if (locked) {
      statusBg = theme.successBg;
      statusFg = theme.successFg;
    } else if (rejected) {
      statusBg = theme.warningBg;
      statusFg = theme.warningFg;
    } else if (canRespond) {
      statusBg = theme.brandContainer;
      statusFg = theme.brand;
    } else {
      statusBg = theme.surfaceSubtle;
      statusFg = theme.textSecondary;
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: locked
            ? theme.successBg.withOpacity(0.55)
            : highlight
                ? theme.brandContainer.withOpacity(0.45)
                : theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: locked
              ? theme.successFg.withOpacity(0.45)
              : highlight
                  ? theme.brand
                  : rejected
                      ? theme.warningFg.withOpacity(0.45)
                      : theme.borderSubtle,
          width: highlight ? 1.4 : 1,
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
                  'Pago de B2B Conecta a usted',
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
          if (!confirmedByAdmin && !hasProof)
            Text(
              'Aún no hay comprobante de pago enviado por B2B Conecta. '
              'Cuando Administración adjunte el comprobante, aparecerá aquí para su confirmación.',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: theme.textSecondary,
              ),
            )
          else ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Text(
                  revisionLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: statusFg,
                  ),
                ),
              ),
            ),
            if (r.proveedorPagoConfirmadoAt != null) ...[
              const SizedBox(height: 6),
              Text(
                'Enviado por B2B Conecta · ${formatEsShortDateTime12h(r.proveedorPagoConfirmadoAt)}',
                style: TextStyle(fontSize: 11.5, color: theme.textSecondary),
              ),
            ],
            if (r.proveedorPagoRevisionAt != null && (locked || rejected)) ...[
              const SizedBox(height: 2),
              Text(
                '${locked ? 'Confirmado' : 'Rechazado'} por usted · ${formatEsShortDateTime12h(r.proveedorPagoRevisionAt)}',
                style: TextStyle(fontSize: 11.5, color: theme.textSecondary),
              ),
            ],
            if (rejected &&
                (r.proveedorPagoRevisionNota?.trim().isNotEmpty ?? false)) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.warningBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Motivo registrado: ${r.proveedorPagoRevisionNota!.trim()}',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: theme.warningFg,
                  ),
                ),
              ),
            ],
            if (hasProof) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => _openProof(
                    currentPath,
                    r.proveedorPagoComprobanteFileName,
                  ),
                  icon: const MaterialLucideIcon(
                    Icons.receipt_long_outlined,
                    size: 18,
                  ),
                  label: Text(
                    r.proveedorPagoComprobanteFileName?.trim().isNotEmpty ==
                            true
                        ? 'Ver comprobante · ${r.proveedorPagoComprobanteFileName!.trim()}'
                        : 'Ver comprobante de pago',
                  ),
                ),
              ),
            ],
            if (canRespond) ...[
              const SizedBox(height: 12),
              if (!_rejecting)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed:
                          _busy ? null : () => _confirm(effectiveSubId),
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.successFg,
                        foregroundColor: theme.surfaceCard,
                      ),
                      icon: _busy
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: theme.surfaceCard,
                              ),
                            )
                          : const MaterialLucideIcon(
                              Icons.check_circle_outline,
                              size: 18,
                            ),
                      label: const Text('Confirmar recepción del pago'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _rejecting = true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.warningFg,
                        side: BorderSide(
                          color: theme.warningFg.withOpacity(0.45),
                        ),
                      ),
                      icon: const MaterialLucideIcon(
                        Icons.cancel_outlined,
                        size: 18,
                      ),
                      label: const Text('Rechazar comprobante'),
                    ),
                  ],
                )
              else ...[
                TextField(
                  controller: _motivoCtrl,
                  enabled: !_busy,
                  minLines: 2,
                  maxLines: 4,
                  style: TextStyle(color: theme.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Motivo del rechazo',
                    hintText: 'Ej. monto distinto, archivo ilegible, referencia incorrecta…',
                    filled: true,
                    fillColor: theme.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _rejecting = false;
                                  _motivoCtrl.clear();
                                }),
                        child: const Text('Cancelar'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed:
                            _busy ? null : () => _reject(effectiveSubId),
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.warningFg,
                          foregroundColor: theme.surfaceCard,
                        ),
                        child: const Text('Confirmar rechazo'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
            if (priorEvidence.isNotEmpty || hasLegacyPrev) ...[
              const SizedBox(height: 10),
              Divider(height: 1, color: theme.borderSubtle),
              const SizedBox(height: 8),
              Text(
                'Evidencia anterior conservada (solo lectura)',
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
                          onPressed: () =>
                              _openProof(prev.storagePath, prev.fileName),
                          child: const Text('Ver'),
                        ),
                      ],
                    ),
                  )
              else if (hasLegacyPrev)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _openProof(
                      r.proveedorPagoComprobantePrevStoragePath!,
                      r.proveedorPagoComprobantePrevFileName,
                    ),
                    icon: const MaterialLucideIcon(
                      Icons.history_outlined,
                      size: 16,
                    ),
                    label: Text(
                      r.proveedorPagoComprobantePrevFileName
                                  ?.trim()
                                  .isNotEmpty ==
                              true
                          ? 'Ver comprobante anterior · ${r.proveedorPagoComprobantePrevFileName}'
                          : 'Ver comprobante anterior',
                    ),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
