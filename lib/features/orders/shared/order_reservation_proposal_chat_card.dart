import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_reservation_proposal.dart';

/// Tarjeta interactiva de propuesta de reserva dentro del chat privado Admin ↔ Importador.
/// Refleja siempre el estado persistido en servidor y solo permite accionar la propuesta vigente.
class OrderReservationProposalChatCard extends StatefulWidget {
  const OrderReservationProposalChatCard({
    super.key,
    required this.proposalId,
    required this.canRespondAsImporter,
    required this.busy,
    required this.onRespond,
    this.proposal,
    this.fallbackDateLabel,
    this.isActiveProposal = false,
  });

  final String proposalId;
  final OrderReservationProposal? proposal;
  final String? fallbackDateLabel;
  final bool canRespondAsImporter;
  final bool isActiveProposal;
  final bool busy;
  final Future<void> Function(String decision, String? reason) onRespond;

  @override
  State<OrderReservationProposalChatCard> createState() =>
      _OrderReservationProposalChatCardState();
}

class _OrderReservationProposalChatCardState
    extends State<OrderReservationProposalChatCard> {
  bool _rejecting = false;
  final _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitReject() async {
    if (widget.busy) return;
    final reason = _reasonCtrl.text.trim();
    await widget.onRespond(
      OrderReservationProposalStatus.rechazada,
      reason.isEmpty ? null : reason,
    );
    if (mounted) {
      setState(() => _rejecting = false);
      _reasonCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final p = widget.proposal;
    final dateLabel = p?.formattedDateEs ?? widget.fallbackDateLabel ?? '—';

    final isAccepted = p?.isAccepted == true;
    final isRejected = p?.isRejected == true;
    final isSuperseded = p?.isSuperseded == true ||
        (p != null && p.isPending && !widget.isActiveProposal);
    final isExpired = p != null && p.isExpired;
    final actionable = widget.canRespondAsImporter &&
        p != null &&
        p.isActionable &&
        widget.isActiveProposal;

    final Color pillBg;
    final Color pillFg;
    final String pillText;
    final IconData pillIcon;

    if (p == null) {
      pillBg = theme.surfaceSubtle;
      pillFg = theme.textSecondary;
      pillText = 'Cargando estado…';
      pillIcon = Icons.schedule_outlined;
    } else if (isAccepted && !isExpired) {
      pillBg = theme.successBg;
      pillFg = theme.successFg;
      pillText = 'Reserva aceptada · bloqueada';
      pillIcon = Icons.lock_outline;
    } else if (isAccepted && isExpired) {
      pillBg = theme.warningBg;
      pillFg = theme.warningFg;
      pillText = 'Reserva vencida · requiere reconfirmación';
      pillIcon = Icons.event_busy_outlined;
    } else if (isRejected) {
      pillBg = theme.warningBg;
      pillFg = theme.warningFg;
      pillText = 'Propuesta rechazada';
      pillIcon = Icons.cancel_outlined;
    } else if (isSuperseded) {
      pillBg = theme.surfaceSubtle;
      pillFg = theme.textMuted;
      pillText = 'Reemplazada por una propuesta posterior';
      pillIcon = Icons.history_outlined;
    } else if (isExpired) {
      pillBg = theme.warningBg;
      pillFg = theme.warningFg;
      pillText = 'Propuesta vencida';
      pillIcon = Icons.event_busy_outlined;
    } else {
      pillBg = theme.brandContainer;
      pillFg = theme.brand;
      pillText = 'Propuesta vigente · pendiente';
      pillIcon = Icons.event_available_outlined;
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isAccepted && !isExpired
              ? theme.successFg.withOpacity(0.45)
              : actionable
                  ? theme.brand.withOpacity(0.55)
                  : theme.borderSubtle,
          width: actionable || (isAccepted && !isExpired) ? 1.3 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MaterialLucideIcon(
                Icons.event_outlined,
                size: 18,
                color: isAccepted && !isExpired ? theme.successFg : theme.brand,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Propuesta de reserva',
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
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: theme.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Fecha de vencimiento de la reserva',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  dateLabel,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
                Text(
                  'Válida hasta las 11:59 PM (hora Venezuela)',
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: pillBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MaterialLucideIcon(pillIcon, size: 14, color: pillFg),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      pillText,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: pillFg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (p?.respondedAt != null && (isAccepted || isRejected)) ...[
            const SizedBox(height: 6),
            Text(
              '${isAccepted ? 'Aceptada' : 'Rechazada'} el ${formatEsShortDateTime12h(p!.respondedAt)}',
              style: TextStyle(
                fontSize: 11.5,
                color: theme.textSecondary,
              ),
            ),
          ],
          if (isRejected && (p?.rejectionReason?.trim().isNotEmpty ?? false)) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: theme.warningBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Respuesta del importador: ${p!.rejectionReason!.trim()}',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: theme.warningFg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (actionable) ...[
            const SizedBox(height: 8),
            Text(
                'Al aceptar, confirmas la disponibilidad y reservas los productos hasta la fecha indicada.',
                style: TextStyle(
                    fontSize: 12, height: 1.4, color: theme.textSecondary)),
            const SizedBox(height: 10),
            if (!_rejecting)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: widget.busy
                        ? null
                        : () => widget.onRespond(
                              OrderReservationProposalStatus.aceptada,
                              null,
                            ),
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.successFg,
                      foregroundColor: theme.surfaceCard,
                    ),
                    icon: widget.busy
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
                    onPressed: widget.busy
                        ? null
                        : () => setState(() => _rejecting = true),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.warningFg,
                      side: BorderSide(color: theme.warningFg.withOpacity(0.45)),
                    ),
                    icon: const MaterialLucideIcon(
                      Icons.cancel_outlined,
                      size: 17,
                    ),
                    label: const Text('Rechazar'),
                  ),
                ],
              )
            else ...[
              TextField(
                controller: _reasonCtrl,
                enabled: !widget.busy,
                minLines: 2,
                maxLines: 3,
                style: TextStyle(color: theme.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Motivo del rechazo (opcional)',
                  hintText: 'Ej. solo podemos sostener stock hasta otra fecha…',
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
                      onPressed: widget.busy
                          ? null
                          : () => setState(() {
                                _rejecting = false;
                                _reasonCtrl.clear();
                              }),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: widget.busy ? null : _submitReject,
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
