import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/features/orders/shared/order_adjustment_draft.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Administración: revisión y gestión intermediada de ajustes de cantidad
/// (`en_revision_b2b`, `correccion_proveedor`, `pendiente_aliado`, `rechazado_aliado`).
class AdminOrderQtyAdjustmentSection extends StatefulWidget {
  const AdminOrderQtyAdjustmentSection({
    super.key,
    required this.lines,
    required this.onMutated,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback onMutated;

  static bool hasOpenAdjustment(List<TransactionRequestModel> lines) =>
      lines.any((l) => l.qtyAdjustmentAbierto);

  @override
  State<AdminOrderQtyAdjustmentSection> createState() =>
      _AdminOrderQtyAdjustmentSectionState();
}

class _AdminOrderQtyAdjustmentSectionState
    extends State<AdminOrderQtyAdjustmentSection> {
  bool _busy = false;

  Future<void> _sendToAliado(String proposalId) async {
    if (_busy) return;
    final note = await _promptOptionalText(
      title: 'Enviar ajuste al aliado',
      hint: 'Nota opcional visible para el aliado (no incluye el motivo interno)',
      confirmLabel: 'Enviar ajuste al aliado',
    );
    if (note == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await OrdersService.adminSendQtyAdjustmentToAliado(
        proposalId: proposalId,
        aliadoNote: note.isEmpty ? null : note,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ajuste enviado al aliado.')),
      );
      widget.onMutated();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo enviar al aliado: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestCorrection(String proposalId) async {
    if (_busy) return;
    final reason = await _promptOptionalText(
      title: 'Pedir corrección al proveedor',
      hint: 'Indica qué debe ajustar el proveedor antes de enviarlo al aliado',
      confirmLabel: 'Pedir corrección al proveedor',
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await OrdersService.adminRequestQtyAdjustmentCorrection(
        proposalId: proposalId,
        reason: reason.isEmpty ? null : reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Corrección solicitada al proveedor.')),
      );
      widget.onMutated();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo pedir corrección: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _dismissRejected(String proposalId) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await OrdersService.adminDismissRejectedQtyAdjustment(
        proposalId: proposalId,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('El pedido continúa con las cantidades originales.'),
        ),
      );
      widget.onMutated();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cerrar el ajuste rechazado: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _promptOptionalText({
    required String title,
    required String hint,
    required String confirmLabel,
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final theme = B2BThemeExtension.of(ctx);
        return AlertDialog(
          backgroundColor: theme.dialogSurface,
          title: Text(title, style: TextStyle(color: theme.textPrimary)),
          content: TextField(
            controller: controller,
            maxLines: 3,
            maxLength: 300,
            decoration: InputDecoration(
              hintText: hint,
              filled: true,
              fillColor: theme.inputFill,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    );
    controller.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final openLines =
        widget.lines.where((l) => l.qtyAdjustmentAbierto).toList();
    if (openLines.isEmpty) return const SizedBox.shrink();

    final byProposal = <String, List<TransactionRequestModel>>{};
    for (final line in openLines) {
      final key = line.qtyAdjustmentProposalId ?? line.id;
      byProposal.putIfAbsent(key, () => []).add(line);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in byProposal.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _proposalCard(context, entry.key, entry.value),
          ),
      ],
    );
  }

  Widget _proposalCard(
    BuildContext context,
    String proposalId,
    List<TransactionRequestModel> group,
  ) {
    final theme = B2BThemeExtension.of(context);
    final anchor = group.first;
    final quote = anchor.proposalCatalogSummary ?? const <String, dynamic>{};
    final currency = anchor.amountCurrencyLabel;
    final note = anchor.qtyAdjustmentNote?.trim();
    final minIssues = (quote['minimum_issues'] as List? ?? const [])
        .map((e) => e.toString())
        .where((e) => e.trim().isNotEmpty)
        .toList();
    final additions = (quote['items'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();

    final originalSubtotal =
        group.fold<double>(0, (sum, l) => sum + l.precioTotal);
    final proposedSubtotal = reviewedProductSubtotal(quote) ??
        group.fold<double>(0, (sum, l) {
          final offered = l.qtyAdjustmentOffered ?? l.cantidad;
          final unit = l.cantidad == 0 ? 0.0 : l.precioTotal / l.cantidad;
          return sum + offered * unit;
        });
    final delta = proposedSubtotal - originalSubtotal;

    final (badgeText, badgeBg, badgeFg) = anchor.qtyAdjustmentEnRevisionB2b
        ? ('En revisión por B2B', theme.warningBg, theme.warningFg)
        : anchor.qtyAdjustmentPendienteAliado
            ? ('Enviado al aliado', theme.brandContainer, theme.brand)
            : anchor.qtyAdjustmentCorreccionProveedor
                ? (
                    'Corrección solicitada al proveedor',
                    theme.surfaceSubtle,
                    theme.textSecondary,
                  )
                : (
                    'Rechazado por el aliado',
                    theme.warningBg,
                    theme.warningFg,
                  );

    return DecoratedBox(
      key: Key('admin-qty-adj-$proposalId'),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Ajuste de cantidad · ${anchor.operationalSupplierName}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
              ],
            ),
            const SizedBox(height: 10),
            for (final line in group)
              _lineRow(
                theme,
                line,
                substituted: additions.any((a) => a['replaces']?.toString() == line.id),
              ),
            for (final item in additions) _additionRow(theme, item, currency),
            Divider(height: 18, color: theme.borderSubtle),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Impacto en subtotal',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                ),
                Text(
                  '${formatRefAmount(originalSubtotal)} → ${formatRefAmount(proposedSubtotal)} $currency '
                  '(${delta >= 0 ? '+' : ''}${formatRefAmount(delta)} $currency)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: delta > 0.005 ? theme.warningFg : theme.textPrimary,
                  ),
                ),
              ],
            ),
            if (delta > 0.005) ...[
              const SizedBox(height: 8),
              Container(
                key: Key('admin-qty-adj-increase-$proposalId'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.warningBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Este ajuste supera el subtotal original en +${formatRefAmount(delta)} $currency. Verifica el impacto antes de enviarlo al aliado.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: theme.warningFg,
                  ),
                ),
              ),
            ],
            if (note != null && note.isNotEmpty) ...[
              const SizedBox(height: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    'Motivo interno: $note',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: theme.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
            if (minIssues.isNotEmpty) ...[
              const SizedBox(height: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.warningBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Mínimos con faltante (no se ajustan automáticamente):',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: theme.warningFg,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final issue in minIssues)
                        Text(
                          '• $issue',
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.warningFg,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            if (anchor.qtyAdjustmentEnRevisionB2b &&
                anchor.qtyAdjustmentProposalId != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _sendToAliado(anchor.qtyAdjustmentProposalId!),
                    child: const Text('Enviar ajuste al aliado'),
                  ),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () =>
                            _requestCorrection(anchor.qtyAdjustmentProposalId!),
                    child: const Text('Pedir corrección al proveedor'),
                  ),
                ],
              ),
            ] else if (anchor.qtyAdjustmentRechazadoAliado &&
                anchor.qtyAdjustmentProposalId != null) ...[
              const SizedBox(height: 12),
              Text(
                'El aliado rechazó el ajuste y se conservan las cantidades originales. Decide cómo continuar:',
                style: TextStyle(fontSize: 12, color: theme.textSecondary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () =>
                            _requestCorrection(anchor.qtyAdjustmentProposalId!),
                    child: const Text('Pedir corrección al proveedor'),
                  ),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () =>
                            _dismissRejected(anchor.qtyAdjustmentProposalId!),
                    child: const Text('Continuar con cantidades originales'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _lineRow(
    B2BThemeExtension theme,
    TransactionRequestModel line, {
    bool substituted = false,
  }) {
    final original = line.qtyAdjustmentSolicitadaSnapshot ?? line.cantidad;
    final offered = line.qtyAdjustmentOffered ?? line.cantidad;
    final changed = offered != original;
    final sku = line.productSku?.trim();
    final qtyLabel = !changed
        ? '$original uds (sin cambio)'
        : offered == 0
            ? '$original → 0 (${substituted ? 'Sustituido' : 'Retirado'})'
            : '$original → $offered uds';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.etiquetaProductoAliado,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.textPrimary,
                  ),
                ),
                if (sku != null && sku.isNotEmpty)
                  Text(
                    'SKU: $sku',
                    style: TextStyle(fontSize: 11.5, color: theme.textMuted),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            qtyLabel,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: changed ? FontWeight.w800 : FontWeight.w500,
              color: changed ? theme.warningFg : theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _additionRow(
    B2BThemeExtension theme,
    Map<String, dynamic> item,
    String currency,
  ) {
    final name = item['name']?.toString() ?? 'Producto';
    final sku = item['sku']?.toString();
    final qty = item['qty'] ?? 0;
    final unit = (item['unit'] as num?)?.toDouble() ?? 0;
    final isSub = item['kind'] == 'substitute';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${isSub ? 'Sustitución' : 'Complemento'}: $name'
              '${sku != null && sku.isNotEmpty ? ' ($sku)' : ''}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: theme.textPrimary,
              ),
            ),
          ),
          Text(
            '+$qty uds · ${formatRefAmount(unit * (qty as num).toDouble())} $currency',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: theme.brand,
            ),
          ),
        ],
      ),
    );
  }
}
