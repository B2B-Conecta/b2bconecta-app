import '../shared/order_detail_layout.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_reservation_proposal.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

import '../shared/transaction_request_status.dart';

/// Bloque compacto de reserva para el Importador (Web y Móvil).
/// Muestra el acuerdo bloqueado en solo lectura o permite responder la propuesta vigente.
class ImporterOrderReservationSection extends StatefulWidget {
  const ImporterOrderReservationSection({
    super.key,
    required this.lines,
    this.onChanged,
    this.onOpenChat,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onChanged;
  final VoidCallback? onOpenChat;

  @override
  State<ImporterOrderReservationSection> createState() =>
      _ImporterOrderReservationSectionState();
}

class _ImporterOrderReservationSectionState
    extends State<ImporterOrderReservationSection> {
  bool _busy = false;
  bool _rejecting = false;
  final _motivoCtrl = TextEditingController();

  TransactionRequestModel? get _anchor {
    final active = activeOrderLines(widget.lines);
    final pool = active.isNotEmpty ? active : widget.lines;
    for (final l in pool) {
      if (l.canRespondToReservation) return l;
    }
    for (final l in pool) {
      if (l.reservaPropuestaId != null || l.tieneReservaRegistrada) {
        return l;
      }
    }
    return pool.isEmpty ? null : pool.first;
  }

  @override
  void dispose() {
    _motivoCtrl.dispose();
    super.dispose();
  }

  Future<void> _respond(String decision, {String? motivo}) async {
    final anchor = _anchor;
    final proposalId = anchor?.reservaPropuestaId?.trim();
    if (anchor == null || proposalId == null || proposalId.isEmpty || _busy) {
      return;
    }
    if (!anchor.canRespondToReservation) {
      setState(() => _rejecting = false);
      widget.onChanged?.call();
      return;
    }
    setState(() => _busy = true);
    try {
      await SupabaseService.importadorRespondeReservaPropuesta(
        proposalId: proposalId,
        decision: decision,
        motivo: motivo,
      );
      if (!mounted) return;
      setState(() {
        _rejecting = false;
        _motivoCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            decision == OrderReservationProposalStatus.aceptada
                ? 'Reserva aceptada. La fecha quedó bloqueada.'
                : 'Propuesta rechazada. B2B Conecta podrá proponer otra fecha.',
          ),
        ),
      );
      OrderReservationSync.notifyChanged();
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      final raw = e.toString();
      final msg = RegExp(r'message:\s*([^,\n]+)').firstMatch(raw)?.group(1) ??
          RegExp(r'Exception:\s*(.+)').firstMatch(raw)?.group(1) ??
          'No se pudo registrar su respuesta.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg.trim())),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final anchor = _anchor;
    if (anchor == null) return const SizedBox.shrink();

    final hasProposal = anchor.reservaPropuestaEstado != null &&
        anchor.reservaPropuestaEstado!.trim().isNotEmpty;
    final hasLegacy = anchor.tieneReservaRegistrada;
    if (!hasProposal && !hasLegacy) return const SizedBox.shrink();

    final theme = B2BThemeExtension.of(context);
    final pending = anchor.canRespondToReservation;
    final items = widget.lines.where((l) =>
        !l.isRetiredByQtyAdjustment &&
        l.status != TransactionRequestStatus.rechazado &&
        l.ownerId == anchor.ownerId);
    final units = items.fold<int>(0, (total, l) => total + l.cantidad);
    final acceptedLocked = anchor.reservaAceptadaBloqueada ||
        (!hasProposal && anchor.reservaVigente);
    final expired =
        anchor.reservaVencida || (anchor.reservaPropuestaPendiente && !pending);
    final rejected = anchor.reservaPropuestaRechazada;

    final targetDateUtc =
        anchor.reservaPropuestaVenceAt ?? anchor.reservaVenceAt;
    final dateLabel = targetDateUtc != null
        ? formatEsShortDate(
            OrderReservationProposal.caracasCalendarDateFromUtc(targetDateUtc),
          )
        : '—';

    final Color badgeBg;
    final Color badgeFg;
    final String badgeText;

    if (pending) {
      badgeBg = theme.brandContainer;
      badgeFg = theme.brand;
      badgeText = 'Propuesta pendiente de su respuesta';
    } else if (acceptedLocked) {
      badgeBg = theme.successBg;
      badgeFg = theme.successFg;
      badgeText = 'Reserva aceptada · bloqueada';
    } else if (expired) {
      badgeBg = theme.warningBg;
      badgeFg = theme.warningFg;
      badgeText = 'Reserva vencida · esperando reconfirmación';
    } else if (rejected) {
      badgeBg = theme.warningBg;
      badgeFg = theme.warningFg;
      badgeText = 'Propuesta rechazada';
    } else {
      badgeBg = theme.surfaceSubtle;
      badgeFg = theme.textSecondary;
      badgeText = 'Reserva';
    }

    final desktop = OrderDesktopFrame.of(context) != null;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: desktop ? EdgeInsets.zero : const EdgeInsets.all(12),
      decoration: desktop
          ? null
          : BoxDecoration(
              color: pending
                  ? theme.brandContainer.withOpacity(0.45)
                  : acceptedLocked
                      ? theme.successBg.withOpacity(0.55)
                      : theme.surfaceSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: pending
                    ? theme.brand.withOpacity(0.6)
                    : acceptedLocked
                        ? theme.successFg.withOpacity(0.45)
                        : theme.borderSubtle,
                width: pending ? 1.3 : 1,
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!desktop || pending) ...[
            Row(
              children: [
                MaterialLucideIcon(
                  acceptedLocked ? Icons.lock_outline : Icons.event_outlined,
                  size: 18,
                  color: acceptedLocked ? theme.successFg : theme.brand,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    pending
                        ? 'Confirmar disponibilidad y reservar'
                        : 'Reserva del pedido',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8)
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badgeText,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: badgeFg,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Fecha de vencimiento de la reserva: $dateLabel',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          if (pending) ...[
            const SizedBox(height: 6),
            Text(
                'Al aceptar, confirmas que puedes reservar $units ${units == 1 ? "unidad" : "unidades"} de ${items.length} ${items.length == 1 ? "partida" : "partidas"} hasta esa fecha.',
                style: TextStyle(
                    fontSize: 12, height: 1.4, color: theme.textSecondary)),
          ],
          if (pending)
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              title: Text('Comprobar cantidades',
                  style: TextStyle(
                      color: theme.brand,
                      fontWeight: FontWeight.w700,
                      fontSize: 13)),
              children: [
                for (final item in items)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(
                            child: Text(
                                item.productName ??
                                    item.productSku ??
                                    'Producto',
                                style: TextStyle(
                                    fontSize: 13, color: theme.textPrimary))),
                        const SizedBox(width: 8),
                        Text('${item.cantidad} uds.',
                            style: TextStyle(
                                color: theme.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 13)),
                      ])),
              ],
            ),
          if (anchor.reservaPropuestaRespondidaAt != null &&
              (acceptedLocked || rejected)) ...[
            const SizedBox(height: 4),
            Text(
              '${acceptedLocked ? 'Aceptada' : 'Rechazada'} el ${formatEsShortDateTime12h(anchor.reservaPropuestaRespondidaAt)}',
              style: TextStyle(fontSize: 11.5, color: theme.textSecondary),
            ),
          ],
          if (rejected &&
              (anchor.reservaPropuestaRechazoNota?.trim().isNotEmpty ??
                  false)) ...[
            const SizedBox(height: 4),
            Text(
              'Su respuesta: ${anchor.reservaPropuestaRechazoNota!.trim()}',
              style: TextStyle(
                fontSize: 12,
                color: theme.warningFg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (pending) ...[
            const SizedBox(height: 10),
            if (!_rejecting)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _respond(
                              OrderReservationProposalStatus.aceptada,
                            ),
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.successFg,
                      foregroundColor: theme.surfaceCard,
                    ),
                    icon: _busy
                        ? SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.surfaceCard,
                            ),
                          )
                        : const MaterialLucideIcon(
                            Icons.check_circle_outline,
                            size: 17,
                          ),
                    label: const Text('Aceptar reserva'),
                  ),
                  OutlinedButton.icon(
                    onPressed:
                        _busy ? null : () => setState(() => _rejecting = true),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.warningFg,
                      side:
                          BorderSide(color: theme.warningFg.withOpacity(0.45)),
                    ),
                    icon: const MaterialLucideIcon(
                      Icons.cancel_outlined,
                      size: 17,
                    ),
                    label: const Text('Rechazar'),
                  ),
                  if (widget.onOpenChat != null)
                    TextButton.icon(
                      onPressed: widget.onOpenChat,
                      icon: const MaterialLucideIcon(
                        Icons.chat_bubble_outline,
                        size: 16,
                      ),
                      label: const Text('Ver en chat'),
                    ),
                ],
              )
            else ...[
              TextField(
                controller: _motivoCtrl,
                enabled: !_busy,
                minLines: 2,
                maxLines: 3,
                style: TextStyle(color: theme.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Motivo del rechazo (opcional)',
                  hintText: 'Ej. solo podemos reservar hasta otra fecha…',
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
                      onPressed: _busy
                          ? null
                          : () => _respond(
                                OrderReservationProposalStatus.rechazada,
                                motivo: _motivoCtrl.text.trim().isEmpty
                                    ? null
                                    : _motivoCtrl.text.trim(),
                              ),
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
        ],
      ),
    );
  }
}
