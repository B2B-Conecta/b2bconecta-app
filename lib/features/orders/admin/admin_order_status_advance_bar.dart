import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

/// Primera acción operativa de Seguimiento: estado actual + próximo avance del
/// grupo de proveedor seleccionado (Web y Móvil).
class AdminOrderStatusAdvanceBar extends StatefulWidget {
  const AdminOrderStatusAdvanceBar({
    super.key,
    required this.lines,
    required this.onRefresh,
    this.onMarcarEnTransito,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback onRefresh;
  final VoidCallback? onMarcarEnTransito;

  @override
  State<AdminOrderStatusAdvanceBar> createState() =>
      _AdminOrderStatusAdvanceBarState();
}

class _AdminOrderStatusAdvanceBarState
    extends State<AdminOrderStatusAdvanceBar> {
  bool _busy = false;

  TransactionRequestModel get _anchor {
    final candidates = widget.lines.where((l) =>
        l.status == TransactionRequestStatus.pendiente ||
        l.status == TransactionRequestStatus.aprobadoAdmin ||
        l.status == TransactionRequestStatus.enPreparacion ||
        l.status == TransactionRequestStatus.pedidoListo);
    return candidates.fold<TransactionRequestModel?>(
          null,
          (best, l) {
            if (best == null) return l;
            return motoconectaEnvioTimelineRank(l.status) <
                    motoconectaEnvioTimelineRank(best.status)
                ? l
                : best;
          },
        ) ??
        widget.lines.first;
  }

  Future<void> _advanceTo(String nextStatus) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final anchor = _anchor;
      if (nextStatus == TransactionRequestStatus.enTransito) {
        if (widget.onMarcarEnTransito != null) {
          widget.onMarcarEnTransito!();
          return;
        }
        await SupabaseService.adminMarcaPedidoEnTransito(requestId: anchor.id);
      } else {
        await SupabaseService.adminAvanzaPedidoEstado(
          requestId: anchor.id,
          nextStatus: nextStatus,
        );
      }
      if (!mounted) return;
      final scope = widget.lines
          .where((l) => l.status == anchor.status || l.id == anchor.id)
          .length;
      final providerName = anchor.ownerBusinessName?.trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextStatus == TransactionRequestStatus.enTransito
                ? 'Pedido marcado en tránsito.'
                : scope > 1
                    ? 'Estado actualizado en $scope partidas'
                        '${providerName != null && providerName.isNotEmpty ? ' de $providerName' : ''}: '
                        '${TransactionRequestStatus.actionLabelForNext(nextStatus)}.'
                    : 'Estado actualizado: ${TransactionRequestStatus.actionLabelForNext(nextStatus)}.',
          ),
        ),
      );
      widget.onRefresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    if (widget.lines.isEmpty) return const SizedBox.shrink();

    final anchor = _anchor;
    final st = anchor.status;
    final next = TransactionRequestStatus.nextForAdmin(st);
    final canAdvance = st == TransactionRequestStatus.pendiente ||
        st == TransactionRequestStatus.aprobadoAdmin ||
        st == TransactionRequestStatus.enPreparacion ||
        st == TransactionRequestStatus.pedidoListo;
    final bloqueoRetiro = anchor.bloqueoAutorizacionRetiro;
    final puedeTransito =
        st == TransactionRequestStatus.pedidoListo && bloqueoRetiro == null;

    String? bloqueoTransito;
    if (st == TransactionRequestStatus.pendiente ||
        st == TransactionRequestStatus.aprobadoAdmin) {
      bloqueoTransito =
          'Avance primero a preparación y luego a «Pedido listo».';
    } else if (st == TransactionRequestStatus.enPreparacion) {
      bloqueoTransito =
          'Marque «Listo para recolección» cuando la mercancía esté lista en despacho.';
    } else if (bloqueoRetiro != null) {
      bloqueoTransito = bloqueoRetiro;
    }

    final providerName = widget.lines.length > 1
        ? (anchor.ownerBusinessName?.trim().isNotEmpty == true
            ? anchor.ownerBusinessName!.trim()
            : null)
        : null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Estado operativo'
            '${providerName != null ? ' · $providerName' : ''}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Estado actual: ${TransactionRequestStatus.labelEs(st)}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: theme.brand,
            ),
          ),
          const SizedBox(height: 8),
          if (!canAdvance || next == null)
            Text(
              st == TransactionRequestStatus.entregado ||
                      st == TransactionRequestStatus.rechazado
                  ? 'Sin avance disponible · estado terminal.'
                  : 'Sin avance disponible en este momento.',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.3,
                color: theme.textSecondary,
              ),
            )
          else if (next == TransactionRequestStatus.enTransito) ...[
            if (puedeTransito)
              FilledButton.icon(
                onPressed: _busy ? null : () => _advanceTo(next),
                icon: const MaterialLucideIcon(
                  Icons.local_shipping_outlined,
                  size: 18,
                ),
                label: const Text('Marcar en tránsito'),
                style: FilledButton.styleFrom(
                  backgroundColor: theme.brand,
                  foregroundColor: theme.surfaceCard,
                ),
              )
            else
              Text(
                bloqueoTransito ?? 'Complete los pasos anteriores.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: theme.textSecondary,
                  height: 1.3,
                ),
              ),
          ] else
            FilledButton.icon(
              onPressed: _busy ? null : () => _advanceTo(next),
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
                      Icons.play_arrow_rounded,
                      size: 18,
                    ),
              label: Text(TransactionRequestStatus.actionLabelForNext(next)),
              style: FilledButton.styleFrom(
                backgroundColor: theme.brand,
                foregroundColor: theme.surfaceCard,
              ),
            ),
        ],
      ),
    );
  }
}
