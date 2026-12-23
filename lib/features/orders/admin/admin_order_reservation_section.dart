import '../shared/order_detail_layout.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/app_date_picker.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_reservation_proposal.dart';
import 'package:motolink_pro_app/features/orders/shared/qty_adjustment_status.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

/// Propuesta y acuerdo de reserva del mayorista (por grupo de proveedor).
/// Único campo editable: «Fecha de vencimiento de la reserva» (cierre 23:59:59 America/Caracas).
class AdminOrderReservationSection extends StatefulWidget {
  const AdminOrderReservationSection({
    super.key,
    required this.lines,
    this.hasAcceptedAdjustment = false,
    this.onDone,
  });

  final List<TransactionRequestModel> lines;
  final bool hasAcceptedAdjustment;
  final VoidCallback? onDone;

  @override
  State<AdminOrderReservationSection> createState() =>
      _AdminOrderReservationSectionState();
}

class _AdminOrderReservationSectionState
    extends State<AdminOrderReservationSection> {
  bool _busy = false;
  DateTime? _pickedDate;

  List<TransactionRequestModel> get _activeLines =>
      activeOrderLines(widget.lines);

  bool get _hasAcceptedAdjustment =>
      widget.hasAcceptedAdjustment ||
      widget.lines
          .any((l) => l.qtyAdjustmentStatus == QtyAdjustmentStatus.aceptado);

  TransactionRequestModel? get _anchor {
    final active = _activeLines;
    if (active.isEmpty) return null;
    for (final line in active) {
      if (line.status != TransactionRequestStatus.rechazado) return line;
    }
    return active.first;
  }

  @override
  void initState() {
    super.initState();
    _syncFromLines();
  }

  @override
  void didUpdateWidget(covariant AdminOrderReservationSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSig = oldWidget.lines
        .map((e) =>
            '${e.id}|${e.reservaPropuestaId}|${e.reservaPropuestaEstado}|${e.reservaVenceAt}')
        .join(',');
    final newSig = widget.lines
        .map((e) =>
            '${e.id}|${e.reservaPropuestaId}|${e.reservaPropuestaEstado}|${e.reservaVenceAt}')
        .join(',');
    if (oldSig != newSig) {
      _syncFromLines();
    }
  }

  void _syncFromLines() {
    final a = _anchor;
    final refInstant = a?.reservaPropuestaVenceAt ?? a?.reservaVenceAt;
    _pickedDate = refInstant == null
        ? null
        : OrderReservationProposal.caracasCalendarDateFromUtc(refInstant);
  }

  Future<void> _pickDate() async {
    final today = OrderReservationProposal.todayCaracas();
    final initial = (_pickedDate != null && !_pickedDate!.isBefore(today))
        ? _pickedDate!
        : today.add(const Duration(days: 2));
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initial,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Fecha de vencimiento de la reserva',
    );
    if (picked == null || !mounted) return;
    setState(
        () => _pickedDate = DateTime(picked.year, picked.month, picked.day));
  }

  Future<void> _sendProposal() async {
    final anchor = _anchor;
    final fecha = _pickedDate;
    if (anchor == null || fecha == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Seleccione la fecha de vencimiento de la reserva.'),
        ),
      );
      return;
    }
    final today = OrderReservationProposal.todayCaracas();
    if (fecha.isBefore(today)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('La fecha de vencimiento no puede ser anterior a hoy.'),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await SupabaseService.adminProponeReservaPedido(
        requestId: anchor.id,
        venceFecha: fecha,
      );
      if (!mounted) return;
      final idempotent = res['idempotent'] == true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            idempotent
                ? 'Esta fecha ya se encuentra pendiente de respuesta en el chat privado.'
                : 'Propuesta de reserva enviada al chat privado con el importador.',
          ),
        ),
      );
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendlyError(Object e) {
    final s = e.toString();
    final msg = RegExp(r'message:\s*([^,\n]+)').firstMatch(s)?.group(1) ??
        RegExp(r'Exception:\s*(.+)').firstMatch(s)?.group(1);
    if (msg != null && msg.trim().isNotEmpty) return msg.trim();
    return 'No se pudo enviar la propuesta de reserva.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final anchor = _anchor;
    if (anchor == null) return const SizedBox.shrink();

    final active = _activeLines;
    final vencida = active.any((l) => l.reservaVencida);
    final aceptadaBloqueada =
        active.every((l) => l.reservaAceptadaBloqueada) && !vencida;
    final pendiente = active.any((l) => l.reservaPropuestaPendiente);
    final rechazada = active.any((l) => l.reservaPropuestaRechazada);

    final acceptedInstant = anchor.reservaVenceAt;
    final acceptedDateLabel = acceptedInstant != null
        ? formatEsShortDate(
            OrderReservationProposal.caracasCalendarDateFromUtc(
                acceptedInstant),
          )
        : null;

    final pendingInstant = anchor.reservaPropuestaVenceAt;
    final pendingDateLabel = pendingInstant != null
        ? formatEsShortDate(
            OrderReservationProposal.caracasCalendarDateFromUtc(pendingInstant),
          )
        : null;

    // Acuerdo aceptado y vigente → bloqueado en solo lectura.
    if (aceptadaBloqueada) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.successBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.successFg.withOpacity(0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                MaterialLucideIcon(
                  Icons.lock_outline,
                  size: 18,
                  color: theme.successFg,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Reserva aceptada por el importador',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: theme.successFg,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Fecha de vencimiento de la reserva: ${acceptedDateLabel ?? '—'}',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: theme.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Acuerdo bloqueado en solo lectura hasta el cierre del día (hora Venezuela).'
              '${anchor.reservaPropuestaRespondidaAt != null ? ' Aceptada el ${formatEsShortDateTime12h(anchor.reservaPropuestaRespondidaAt)}.' : ''}',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: theme.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    final hasPick = _pickedDate != null;
    final dateLabel = hasPick
        ? formatEsShortDate(_pickedDate!)
        : 'Elegir fecha de vencimiento';

    final buttonLabel = vencida
        ? 'Enviar reconfirmación al importador'
        : pendiente
            ? 'Enviar propuesta actualizada'
            : rechazada
                ? 'Enviar nueva propuesta'
                : 'Guardar y enviar propuesta';

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: OrderDesktopFrame.of(context) != null
          ? EdgeInsets.zero
          : const EdgeInsets.all(12),
      decoration: OrderDesktopFrame.of(context) != null
          ? null
          : BoxDecoration(
              color: theme.surfaceSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: vencida
                    ? theme.warningFg.withOpacity(0.55)
                    : pendiente
                        ? theme.brand.withOpacity(0.45)
                        : theme.borderSubtle,
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Reserva al mayorista',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Al guardar y enviar se publica una tarjeta en el chat privado '
            'Admin ↔ Importador de este grupo para su aceptación o rechazo.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          if (_hasAcceptedAdjustment &&
              !pendiente &&
              !vencida &&
              !rechazada) ...[
            const SizedBox(height: 8),
            Container(
              key: const Key('admin-reservation-after-adjustment-banner'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: theme.brandContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Ajuste aceptado · Reserva pendiente: envíe la fecha para confirmar la composición vigente (${active.length} ${active.length == 1 ? 'partida' : 'partidas'}).',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: theme.brand,
                ),
              ),
            ),
          ],
          if (vencida) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: theme.warningBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Reserva vencida${acceptedDateLabel != null ? ' ($acceptedDateLabel)' : ''}: '
                'proponga una nueva fecha para reconfirmar disponibilidad antes del despacho.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: theme.warningFg,
                  height: 1.35,
                ),
              ),
            ),
          ] else if (pendiente) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: theme.brandContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Propuesta vigente enviada (${pendingDateLabel ?? '—'}) · esperando respuesta del importador. '
                'Si envía otra fecha, solo la nueva quedará accionable.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: theme.brand,
                  height: 1.35,
                ),
              ),
            ),
          ] else if (rechazada) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: theme.warningBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Propuesta rechazada por el importador'
                    '${pendingDateLabel != null ? ' ($pendingDateLabel)' : ''}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: theme.warningFg,
                    ),
                  ),
                  if (anchor.reservaPropuestaRechazoNota?.trim().isNotEmpty ??
                      false) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Respuesta: ${anchor.reservaPropuestaRechazoNota!.trim()}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.warningFg,
                        height: 1.3,
                      ),
                    ),
                  ],
                  if (anchor.reservaPropuestaRespondidaAt != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      formatEsShortDateTime12h(
                        anchor.reservaPropuestaRespondidaAt,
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
          ],
          const SizedBox(height: 10),
          Material(
            color: theme.inputFill,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              onTap: _busy ? null : _pickDate,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color:
                        hasPick ? theme.brand.withOpacity(0.5) : theme.border,
                  ),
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Fecha de vencimiento de la reserva',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: theme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            dateLabel,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: theme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    MaterialLucideIcon(
                      Icons.calendar_today_outlined,
                      size: 16,
                      color: theme.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _busy ? null : _sendProposal,
            style: FilledButton.styleFrom(
              backgroundColor: theme.brand,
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
                : const MaterialLucideIcon(Icons.send_outlined, size: 17),
            label: Text(buttonLabel),
          ),
        ],
      ),
    );
  }
}
