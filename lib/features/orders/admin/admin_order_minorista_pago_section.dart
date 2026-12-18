import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/layout/glass_dropdown_form_field.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/minorista_pago_condicion.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_message_audience.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/payments/admin_pago_revision_section.dart';
import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';

/// Cobro a la tienda minorista.
///
/// En el flujo activo el formulario de condición vive retirado; la confirmación
/// de cobro contra entrega queda en Cierre. Los acuerdos históricos se respetan.
class AdminOrderMinoristaPagoSection extends StatefulWidget {
  const AdminOrderMinoristaPagoSection({
    super.key,
    required this.lines,
    this.onDone,
    this.showCondicionForm = false,
    this.showConfirmacionCobro = true,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onDone;

  /// Formulario «Condición de cobro» (retirado del flujo intermediado activo).
  final bool showCondicionForm;

  /// Confirmación de cobro / revisión de comprobante del minorista (Cierre).
  final bool showConfirmacionCobro;

  @override
  State<AdminOrderMinoristaPagoSection> createState() =>
      _AdminOrderMinoristaPagoSectionState();
}

class _AdminOrderMinoristaPagoSectionState
    extends State<AdminOrderMinoristaPagoSection> {
  bool _busy = false;
  final _notaCtrl = TextEditingController();
  final _cobroNotaCtrl = TextEditingController();
  String? _condicion;

  TransactionRequestModel? get _anchor =>
      widget.lines.isEmpty ? null : widget.lines.first;

  @override
  void initState() {
    super.initState();
    _syncFromLines();
  }

  @override
  void didUpdateWidget(covariant AdminOrderMinoristaPagoSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lines.map((e) => e.id).join() !=
        widget.lines.map((e) => e.id).join()) {
      _syncFromLines();
    }
  }

  void _syncFromLines() {
    final a = _anchor;
    _condicion = MinoristaPagoCondicion.effective(a?.minoristaPagoCondicion);
    _notaCtrl.text = a?.minoristaPagoCondicionNota?.trim() ?? '';
  }

  @override
  void dispose() {
    _notaCtrl.dispose();
    _cobroNotaCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final anchor = _anchor;
    final cond = _condicion?.trim();
    if (anchor == null || cond == null || cond.isEmpty) return;

    final prevCond =
        MinoristaPagoCondicion.effective(anchor.minoristaPagoCondicion);
    final prevNota = anchor.minoristaPagoCondicionNota?.trim() ?? '';
    final nextNota = _notaCtrl.text.trim();
    final changed = prevCond != cond || prevNota != nextNota;
    if (!changed) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sin cambios en la condición de cobro.'),
        ),
      );
      return;
    }

    setState(() => _busy = true);
    try {
      await SupabaseService.adminSetMinoristaPagoCondicion(
        requestId: anchor.id,
        condicion: cond,
        nota: nextNota.isEmpty ? null : nextNota,
      );
      await _notifyAliadoCondicion(
        anchor: anchor,
        condicion: cond,
        nota: nextNota.isEmpty ? null : nextNota,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Condición de cobro al minorista guardada.'),
        ),
      );
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendly(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _notifyAliadoCondicion({
    required TransactionRequestModel anchor,
    required String condicion,
    String? nota,
  }) async {
    final label = MinoristaPagoCondicion.labelEs(condicion);
    final buffer = StringBuffer(
      'B2B Conecta actualizó la condición de cobro de este pedido: $label.',
    );
    final note = nota?.trim();
    if (note != null && note.isNotEmpty) {
      buffer.write('\nNota para la tienda: $note');
    }
    await SupabaseService.insertTransactionRequestMessageAsAdmin(
      transactionRequestId: anchor.id,
      body: buffer.toString(),
      audience: OrderMessageAudience.adminAliado,
    );
  }

  TransactionRequestModel? get _confirmableCobroAnchor => widget.lines
      .where((l) =>
          l.pagoEstadoRevisionEfectivo != PagoRevisionEstado.aprobado &&
          (l.status == TransactionRequestStatus.enTransito ||
              l.status == TransactionRequestStatus.enviado ||
              l.status == TransactionRequestStatus.entregado))
      .firstOrNull;

  Future<void> _confirmaCobro() async {
    final anchor = _confirmableCobroAnchor ?? _anchor;
    if (anchor == null) return;
    setState(() => _busy = true);
    try {
      await SupabaseService.adminConfirmaCobroMinorista(
        requestId: anchor.id,
        nota: _cobroNotaCtrl.text.trim().isEmpty
            ? null
            : _cobroNotaCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cobro al minorista confirmado.')),
      );
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendly(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendly(Object e) {
    final s = e.toString();
    final m = RegExp(r'Exception:\s*(.+)').firstMatch(s);
    if (m != null) return m.group(1)!.trim();
    return 'No se pudo actualizar el cobro al minorista.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final anchor = _anchor;
    if (anchor == null) return const SizedBox.shrink();

    final contra = _condicion == MinoristaPagoCondicion.contraEntrega;
    final paymentSummary = orderRetailerPaymentSummary(widget.lines);
    final pagoAprobado = paymentSummary.isFullyApproved;
    final puedeConfirmarCobro = !pagoAprobado && _confirmableCobroAnchor != null;
    final paymentOps = groupRetailerPaymentOperations(widget.lines);
    final showConfirmacion = widget.showConfirmacionCobro &&
        (contra ||
            puedeConfirmarCobro ||
            paymentOps.isNotEmpty ||
            paymentSummary.hasPendingOrUnapproved);

    if (!widget.showCondicionForm && !showConfirmacion) {
      return const SizedBox.shrink();
    }

    return Container(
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
            widget.showCondicionForm
                ? 'Cobro a la tienda minorista'
                : 'Confirmación de cobro al minorista',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            widget.showCondicionForm
                ? 'Default intermediado: contra entrega. Visible para la tienda. '
                    'No expone liquidación ni acuerdos con el proveedor.'
                : 'Confirme el cobro contra entrega y revise el comprobante de la tienda cuando aplique. '
                    'Independiente de la entrega física y del pago al importador.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          if (widget.showCondicionForm) ...[
            const SizedBox(height: 10),
            GlassDropdownFormField<String>(
              value: MinoristaPagoCondicion.values.contains(_condicion)
                  ? _condicion
                  : MinoristaPagoCondicion.contraEntrega,
              decoration: InputDecoration(
                labelText: 'Condición de cobro',
                filled: true,
                fillColor: theme.inputFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              items: [
                for (final c in MinoristaPagoCondicion.values)
                  DropdownMenuItem(
                    value: c,
                    child: Text(MinoristaPagoCondicion.labelEs(c)),
                  ),
              ],
              onChanged: _busy ? null : (v) => setState(() => _condicion = v),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _notaCtrl,
              enabled: !_busy,
              maxLines: 2,
              style: TextStyle(color: theme.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Instrucción / nota a la tienda',
                hintText: contra
                    ? 'Ej. Pague al recibir; B2B confirma el cobro…'
                    : 'Ej. Pague al ver la factura de B2B…',
                filled: true,
                fillColor: theme.inputFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _busy ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: theme.brand,
                foregroundColor: theme.surfaceCard,
              ),
              child: _busy
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: theme.surfaceCard,
                      ),
                    )
                  : const Text('Guardar condición de cobro'),
            ),
          ],
          if (showConfirmacion) ...[
            if (widget.showCondicionForm) ...[
              const SizedBox(height: 14),
              Text(
                'Confirmación de cobro',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: theme.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
            ] else
              const SizedBox(height: 8),
            Text(
              contra
                  ? 'Tras la entrega (o en tránsito si ya cobró), confirme el cobro. '
                      'Si hay comprobante en revisión, puede aprobarlo o rechazarlo aquí.'
                  : 'Puede confirmar el cobro cuando el pedido esté en tránsito o entregado. '
                      'El rechazo del comprobante no revierte un cobro ya confirmado.',
              style: TextStyle(
                fontSize: 11.5,
                color: theme.textSecondary,
                height: 1.3,
              ),
            ),
            if (pagoAprobado) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  MaterialLucideIcon(
                    Icons.check_circle_outline,
                    size: 16,
                    color: theme.successFg,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      paymentSummary.latestApprovedAt != null
                          ? 'Pago confirmado ${formatEsShortDateTime12h(paymentSummary.latestApprovedAt)}'
                          : 'Pago confirmado',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.successFg,
                      ),
                    ),
                  ),
                ],
              ),
            ] else ...[
              if (paymentSummary.isMixed ||
                  paymentSummary.inReviewCount > 0 ||
                  paymentSummary.rejectedCount > 0 ||
                  paymentSummary.isPagoPendiente) ...[
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MaterialLucideIcon(
                      Icons.info_outline,
                      size: 16,
                      color: theme.warningFg,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        paymentSummary.detailLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: theme.warningFg,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              // Un bloque principal por operación real de pago (no por partida).
              for (final (opAnchor, siblings) in paymentOps) ...[
                const SizedBox(height: 10),
                AdminPagoRevisionSection(
                  key: ValueKey(
                    'cobro-op-${retailerPaymentOperationKey(opAnchor)}',
                  ),
                  request: opAnchor,
                  onRefresh: () => widget.onDone?.call(),
                  includeSectionTitle: paymentOps.length > 1,
                  highlightEntregadoPagado:
                      orderGroupFullyDeliveredAndPaid(widget.lines),
                ),
                if (siblings.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Aplica a ${siblings.length} partidas de esta operación de cobro.',
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.textMuted,
                        height: 1.3,
                      ),
                    ),
                  ),
              ],
              if (puedeConfirmarCobro) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _cobroNotaCtrl,
                  enabled: !_busy,
                  maxLines: 2,
                  style: TextStyle(color: theme.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Nota del cobro (opcional)',
                    filled: true,
                    fillColor: theme.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _confirmaCobro,
                    icon: const MaterialLucideIcon(
                      Icons.payments_outlined,
                      size: 16,
                    ),
                    label: const Text('Confirmar cobro'),
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.brand,
                      foregroundColor: theme.surfaceCard,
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
          ],
        ],
      ),
    );
  }
}
