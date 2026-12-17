import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/layout/glass_dropdown_form_field.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/document_pick_utils.dart';
import 'package:motolink_pro_app/core/utils/stored_file_page.dart';
import 'package:motolink_pro_app/core/widgets/app_date_picker.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_supplier_payment_submission.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'package:motolink_pro_app/features/orders/shared/proveedor_pago_condicion.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Pago al proveedor (por grupo de proveedor):
/// 1) Condición compacta para autorizar retiro (sin alterar reglas de retiro).
/// 2) Comprobante B2B → Importador con envío vigente, historial de evidencia previa
///    y bloqueo en solo lectura tras confirmación del importador.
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
  bool _busyCond = false;
  bool _busyProof = false;
  String? _condicion;
  String? _hito;
  DateTime? _hitoFecha;
  PickedDocumentBytes? _pendingComprobante;
  List<OrderSupplierPaymentSubmission> _submissions = const [];

  TransactionRequestModel? get _anchor =>
      widget.lines.isEmpty ? null : widget.lines.first;

  @override
  void initState() {
    super.initState();
    _syncFromLines();
    _loadSubmissions();
  }

  @override
  void didUpdateWidget(
    covariant AdminOrderSupplierPaymentConditionSection oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);
    final oldSig = oldWidget.lines
        .map((e) =>
            '${e.id}|${e.proveedorPagoCondicion}|${e.proveedorPagoHito}|${e.proveedorPagoSubmissionId}|${e.proveedorPagoRevisionEstado}|${e.proveedorPagoComprobanteStoragePath}')
        .join(',');
    final newSig = widget.lines
        .map((e) =>
            '${e.id}|${e.proveedorPagoCondicion}|${e.proveedorPagoHito}|${e.proveedorPagoSubmissionId}|${e.proveedorPagoRevisionEstado}|${e.proveedorPagoComprobanteStoragePath}')
        .join(',');
    if (oldSig != newSig) {
      _syncFromLines();
      _loadSubmissions();
    }
  }

  void _syncFromLines() {
    final a = _anchor;
    _condicion = a?.proveedorPagoCondicion;
    _hito = a?.proveedorPagoHito;
    _hitoFecha = a?.proveedorPagoHitoFecha;
    _pendingComprobante = null;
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
    final picked = await pickKycDocumentFromFile();
    if (!mounted || picked == null) return;
    setState(() => _pendingComprobante = picked);
  }

  Future<void> _pickHitoFecha() async {
    final now = DateTime.now();
    final initial = _hitoFecha ?? now.add(const Duration(days: 7));
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 730)),
      helpText: 'Fecha pactada',
    );
    if (picked == null || !mounted) return;
    setState(() => _hitoFecha = picked);
  }

  Future<void> _saveCondicion() async {
    final anchor = _anchor;
    final cond = _condicion?.trim();
    if (anchor == null || cond == null || cond.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Seleccione la condición de pago.')),
      );
      return;
    }
    setState(() => _busyCond = true);
    try {
      await SupabaseService.adminSetProveedorPagoCondicion(
        requestId: anchor.id,
        condicion: cond,
        hito: cond == ProveedorPagoCondicion.despuesDeEntrega ? _hito : null,
        hitoFecha: cond == ProveedorPagoCondicion.despuesDeEntrega &&
                _hito == ProveedorPagoHito.fechaPactada
            ? _hitoFecha
            : null,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Condición de pago actualizada.')),
      );
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendly(e))),
      );
    } finally {
      if (mounted) setState(() => _busyCond = false);
    }
  }

  Future<void> _sendComprobante() async {
    final anchor = _anchor;
    final pending = _pendingComprobante;
    if (anchor == null) return;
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
    final clean = path.trim();
    if (clean.isEmpty) return;
    openStoredFile(
      context,
      signedUrl: () => SupabaseService.createSignedUrlForOrderInvoice(clean),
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
    final despues = _condicion == ProveedorPagoCondicion.despuesDeEntrega;
    final bloqueo = anchor.bloqueoAutorizacionRetiro;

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── 1) Condición de pago para autorizar retiro (compacta) ────────────
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.surfaceSubtle,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Condición para autorizar retiro',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: theme.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              if (bloqueo != null)
                Text(
                  bloqueo,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.brand,
                    height: 1.35,
                  ),
                )
              else if (anchor.tieneProveedorPagoCondicion)
                Text(
                  'Retiro autorizable (${ProveedorPagoCondicion.labelEs(anchor.proveedorPagoCondicion)})'
                  '${anchor.proveedorPagoHito != null ? ' · ${ProveedorPagoHito.labelEs(anchor.proveedorPagoHito)}' : ''}.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.successFg,
                    height: 1.35,
                  ),
                )
              else
                Text(
                  'Define cuándo se autoriza el retiro; puede enviar el comprobante de pago en cualquier momento.',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: theme.textSecondary,
                  ),
                ),
              if (!locked) ...[
                const SizedBox(height: 10),
                GlassDropdownFormField<String>(
                  value: ProveedorPagoCondicion.values.contains(_condicion)
                      ? _condicion
                      : null,
                  decoration: InputDecoration(
                    labelText: 'Condición',
                    filled: true,
                    fillColor: theme.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  items: [
                    for (final c in ProveedorPagoCondicion.values)
                      DropdownMenuItem(
                        value: c,
                        child: Text(ProveedorPagoCondicion.labelEs(c)),
                      ),
                  ],
                  onChanged: _busyCond
                      ? null
                      : (v) => setState(() {
                            _condicion = v;
                            if (v != ProveedorPagoCondicion.despuesDeEntrega) {
                              _hito = null;
                              _hitoFecha = null;
                            }
                          }),
                ),
                if (despues) ...[
                  const SizedBox(height: 8),
                  GlassDropdownFormField<String>(
                    value: ProveedorPagoHito.values.contains(_hito)
                        ? _hito
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Hito de exigibilidad',
                      filled: true,
                      fillColor: theme.inputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    items: [
                      for (final h in ProveedorPagoHito.values)
                        DropdownMenuItem(
                          value: h,
                          child: Text(ProveedorPagoHito.labelEs(h)),
                        ),
                    ],
                    onChanged: _busyCond ? null : (v) => setState(() => _hito = v),
                  ),
                  if (_hito == ProveedorPagoHito.fechaPactada) ...[
                    const SizedBox(height: 8),
                    Material(
                      color: theme.inputFill,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: _busyCond ? null : _pickHitoFecha,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: theme.border),
                          ),
                          child: Row(
                            children: [
                              MaterialLucideIcon(
                                Icons.event_outlined,
                                size: 18,
                                color: theme.brand,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _hitoFecha == null
                                      ? 'Elegir fecha pactada'
                                      : formatEsShortDate(_hitoFecha!),
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: _busyCond ? null : _saveCondicion,
                    child: _busyCond
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            anchor.tieneProveedorPagoCondicion
                                ? 'Guardar condición'
                                : 'Registrar condición',
                          ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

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
                      icon: const MaterialLucideIcon(Icons.open_in_new, size: 17),
                      label: Text(
                        anchor.proveedorPagoComprobanteFileName
                                    ?.trim()
                                    .isNotEmpty ==
                                true
                            ? 'Ver comprobante · ${anchor.proveedorPagoComprobanteFileName!.trim()}'
                            : 'Ver comprobante de pago',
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
                if (hasCurrentProof) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => _openStoredProof(
                        currentPath,
                        anchor.proveedorPagoComprobanteFileName,
                      ),
                      icon: const MaterialLucideIcon(Icons.open_in_new, size: 17),
                      label: Text(
                        rejected
                            ? 'Ver comprobante rechazado'
                            : 'Ver comprobante vigente',
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                OutlinedButton.icon(
                  onPressed: _busyProof ? null : _pickComprobante,
                  icon: const MaterialLucideIcon(
                    Icons.upload_file_outlined,
                    size: 18,
                  ),
                  label: Text(
                    _pendingComprobante != null
                        ? 'Archivo listo: ${_pendingComprobante!.fileName}'
                        : rejected
                            ? 'Adjuntar nuevo comprobante (PDF o imagen)'
                            : hasCurrentProof
                                ? 'Seleccionar nuevo comprobante (reemplazar)'
                                : 'Adjuntar comprobante de pago (PDF o imagen)',
                  ),
                ),
                if (_pendingComprobante != null) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _busyProof
                          ? null
                          : () => setState(() => _pendingComprobante = null),
                      child: Text(
                        'Quitar archivo seleccionado',
                        style: TextStyle(
                          color: theme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: (_busyProof || _pendingComprobante == null)
                      ? null
                      : _sendComprobante,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.brand,
                    foregroundColor: theme.surfaceCard,
                    disabledBackgroundColor: theme.surfaceCard,
                    disabledForegroundColor: theme.textMuted,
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
                      : const MaterialLucideIcon(Icons.send_outlined, size: 17),
                  label: Text(
                    rejected
                        ? 'Reenviar nuevo comprobante'
                        : pendingReview
                            ? 'Enviar comprobante actualizado'
                            : 'Enviar comprobante al importador',
                  ),
                ),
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
                    child: TextButton.icon(
                      onPressed: () => _openStoredProof(
                        anchor.proveedorPagoComprobantePrevStoragePath!,
                        anchor.proveedorPagoComprobantePrevFileName,
                      ),
                      icon: const MaterialLucideIcon(Icons.history_outlined,
                          size: 16),
                      label: Text(
                        anchor.proveedorPagoComprobantePrevFileName
                                    ?.trim()
                                    .isNotEmpty ==
                                true
                            ? 'Ver comprobante anterior · ${anchor.proveedorPagoComprobantePrevFileName}'
                            : 'Ver comprobante anterior',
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
