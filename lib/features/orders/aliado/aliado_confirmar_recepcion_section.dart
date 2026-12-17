import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/features/orders/shared/aliado_order_grouping.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_actions_flow_copy.dart';

/// Tarjeta independiente de recepción física (debajo del seguimiento).
class AliadoConfirmarRecepcionSection extends StatelessWidget {
  const AliadoConfirmarRecepcionSection({
    super.key,
    required this.bloques,
    this.confirmedLines = const [],
  });

  final List<AliadoConfirmarRecepcionBloque> bloques;
  final List<TransactionRequestModel> confirmedLines;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final hasConfirm = bloques.isNotEmpty;
    final hasConfirmed = confirmedLines.isNotEmpty;
    if (!hasConfirm && !hasConfirmed) return const SizedBox.shrink();

    final varios = bloques.length > 1;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12, bottom: 4),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: theme.successBg.withOpacity(0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MaterialLucideIcon(
                Icons.inventory_2_outlined,
                color: theme.successFg,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  hasConfirm
                      ? (varios
                          ? OrderActionsFlowCopy.recepcionTituloMulti
                          : OrderActionsFlowCopy.recepcionTitulo)
                      : 'Recepción confirmada',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: theme.successFg,
                  ),
                ),
              ),
            ],
          ),
          if (hasConfirm) ...[
            const SizedBox(height: 6),
            Text(
              varios
                  ? OrderActionsFlowCopy.recepcionIntroMulti
                  : OrderActionsFlowCopy.recepcionIntro,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: theme.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            ...List.generate(bloques.length, (i) {
              final b = bloques[i];
              return Padding(
                padding:
                    EdgeInsets.only(bottom: i < bloques.length - 1 ? 14 : 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (b.entregaLabel != null &&
                        b.entregaLabel!.trim().isNotEmpty) ...[
                      Text(
                        b.entregaLabel!.trim(),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          color: theme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton.icon(
                      onPressed:
                          b.busy || !b.puedeConfirmar ? null : b.onConfirmar,
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.successFg,
                        foregroundColor: theme.surfaceCard,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: b.busy
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: theme.surfaceCard,
                              ),
                            )
                          : const MaterialLucideIcon(
                              Icons.inventory_2_outlined,
                              size: 20,
                            ),
                      label: Text(
                        b.busy
                            ? 'Confirmando…'
                            : varios
                                ? OrderActionsFlowCopy.recepcionBoton
                                : OrderActionsFlowCopy.recepcionBotonTaller,
                      ),
                    ),
                    if (b.pagoPendienteEnTransito) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Puede confirmar la recepción aunque el cobro siga pendiente. '
                        'B2B Conecta lo concilia aparte.',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),
          ],
          if (hasConfirmed) ...[
            if (hasConfirm) const SizedBox(height: 12),
            for (final line in confirmedLines) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: theme.surfaceCard,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Row(
                  children: [
                    Icon(Icons.check_circle, size: 18, color: theme.successFg),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Recepción confirmada'
                        '${line.atEntregado != null ? ' · ${formatEsShortDateTime(line.atEntregado)}' : ''}'
                        '${_entregaLineHint(line)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: theme.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  static String _entregaLineHint(TransactionRequestModel line) {
    final name = line.productName?.trim();
    if (name == null || name.isEmpty) return '';
    return ' · $name';
  }
}

/// Datos de un bloque «confirmar recepción» (una entrega / grupo autorizado).
class AliadoConfirmarRecepcionBloque {
  const AliadoConfirmarRecepcionBloque({
    this.entregaLabel,
    required this.busy,
    required this.puedeConfirmar,
    required this.onConfirmar,
    this.pagoPendienteEnTransito = false,
  });

  /// Qué entrega se confirma (sin identidad del proveedor).
  final String? entregaLabel;
  final bool busy;
  final bool puedeConfirmar;
  final VoidCallback onConfirmar;
  final bool pagoPendienteEnTransito;
}

/// Construye bloques de recepción solo para partidas elegibles en servidor.
List<AliadoConfirmarRecepcionBloque> aliadoRecepcionBloquesDesdePedido({
  required List<TransactionRequestModel> lines,
  required bool Function(TransactionRequestModel line) lineaPuedeConfirmar,
  required bool Function(List<TransactionRequestModel> chunk)
      chunkPuedeConfirmar,
  required String? Function(List<TransactionRequestModel> chunk)
      busyKeyForChunk,
  required String? entregaBusyId,
  required void Function(TransactionRequestModel line) onConfirmarLinea,
  required void Function(List<TransactionRequestModel> chunk) onConfirmarChunk,
}) {
  final enTransito = lines.where((r) => r.puedeConfirmarRecepcionAliado);
  if (enTransito.isEmpty) return const [];

  final porImp = <String, List<TransactionRequestModel>>{};
  final order = <String>[];
  for (final r in enTransito) {
    final k = r.ownerId.trim().isEmpty ? r.id : r.ownerId.trim();
    porImp.putIfAbsent(k, () {
      order.add(k);
      return <TransactionRequestModel>[];
    });
    porImp[k]!.add(r);
  }

  final out = <AliadoConfirmarRecepcionBloque>[];
  final multiImp = order.length > 1;
  var entregaIndex = 0;

  for (final k in order) {
    final chunk = porImp[k]!;
    final ref = chunk.first;
    final key = busyKeyForChunk(chunk);
    final busy = key != null && entregaBusyId == key;
    entregaIndex++;

    final products = chunk
        .map((l) => l.productName?.trim())
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .take(2)
        .join(' · ');
    final label = multiImp
        ? 'Entrega $entregaIndex'
            '${products.isEmpty ? '' : ' · $products'}'
            '${chunk.length > 1 ? ' (${chunk.length} partidas)' : ''}'
        : (chunk.length > 1
            ? 'Esta entrega · ${chunk.length} partidas'
                '${products.isEmpty ? '' : ' ($products)'}'
            : 'Esta entrega${products.isEmpty ? '' : ' · $products'}');

    // Siempre confirmar por grupo proveedor: evita actualizar solo la 1.ª partida.
    out.add(
      AliadoConfirmarRecepcionBloque(
        entregaLabel: label,
        busy: busy,
        puedeConfirmar: chunkPuedeConfirmar(chunk) ||
            (chunk.length == 1 && lineaPuedeConfirmar(ref)),
        onConfirmar: () => onConfirmarChunk(chunk),
        pagoPendienteEnTransito:
            chunk.any((r) => r.pagoMotolinkPendienteEnTransito),
      ),
    );
  }
  return out;
}

/// Grupos de proveedor con recepción completamente confirmada (una entrada por grupo).
List<TransactionRequestModel> aliadoRecepcionConfirmadas(
  List<TransactionRequestModel> lines,
) {
  final out = <TransactionRequestModel>[];
  for (final group in groupCheckoutLinesByImportador(lines)) {
    final active = group
        .where((r) => r.status != TransactionRequestStatus.rechazado)
        .toList();
    if (active.isEmpty) continue;
    if (active.every((r) => r.status == TransactionRequestStatus.entregado)) {
      active.sort((a, b) {
        final atA = a.atEntregado ?? a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final atB = b.atEntregado ?? b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return atB.compareTo(atA);
      });
      out.add(active.first);
    }
  }
  return out;
}
