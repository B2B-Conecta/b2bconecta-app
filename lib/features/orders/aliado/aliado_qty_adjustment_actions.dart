import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import '../shared/orders_service.dart';
import '../../../core/data/supabase_access.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/inventory/product_images.dart';
import 'package:motolink_pro_app/features/orders/shared/order_adjustment_draft.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_actions_flow_copy.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Aliado: aceptar o rechazar propuesta formal de menor cantidad (estado `pendiente`).
class AliadoQtyAdjustmentActions extends StatefulWidget {
  const AliadoQtyAdjustmentActions({
    super.key,
    required this.request,
    this.proposedLines = const [],
    required this.onChanged,
  });

  final TransactionRequestModel request;
  final List<TransactionRequestModel> proposedLines;
  final VoidCallback onChanged;

  @override
  State<AliadoQtyAdjustmentActions> createState() =>
      _AliadoQtyAdjustmentActionsState();
}

class _AliadoQtyAdjustmentActionsState extends State<AliadoQtyAdjustmentActions> {
  bool _busy = false;

  Future<void> _respond(bool aceptar) async {
    if (_busy || !widget.request.qtyAdjustmentPendienteAliado) return;
    _busy = true;
    if (mounted) setState(() {});
    try {
      final proposalId = widget.request.qtyAdjustmentProposalId;
      final quote = widget.request.proposalCatalogSummary;
      if (proposalId != null && quote != null) {
        await SupabaseAccess.client.rpc('aliado_respond_catalog_adjustment', params: {
          'p_proposal_id': proposalId, 'p_accept': aceptar, 'p_expected': quote,
        });
      } else if (proposalId != null) {
        await OrdersService.respondOrderQuantities(proposalId, aceptar);
      } else {
        await SupabaseService.aliadoRespondeAjusteCantidad(
          transactionRequestId: widget.request.id,
          aceptar: aceptar,
        );
      }
      widget.onChanged();
    } catch (e) {
      _busy = false;
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo enviar la respuesta: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    if (!r.qtyAdjustmentPendienteAliado) return const SizedBox.shrink();

    if (r.proposalCatalogSummary != null) return _catalogReview(context);

    final isBatch = r.qtyAdjustmentProposalId != null;
    final lines = widget.proposedLines.isEmpty ? [r] : widget.proposedLines;
    final changes = lines.where((line) => line.qtyAdjustmentOffered !=
            (line.qtyAdjustmentSolicitadaSnapshot ?? line.cantidad));
    final subtotal = lines.fold<double>(0, (total, line) {
      final offered = line.qtyAdjustmentOffered ?? line.cantidad;
      return total + line.precioTotal * offered / line.cantidad;
    });
    final off = r.qtyAdjustmentOffered;
    final snap = r.qtyAdjustmentSolicitadaSnapshot ?? r.cantidad;
    final note = r.qtyAdjustmentNote?.trim();

    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isBatch ? 'Propuesta de ajuste del pedido' : OrderActionsFlowCopy.qtyTitulo,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: dark
                  ? AppColors.warningAmberOnDark
                  : AppColors.warningAmber,
            ),
          ),
          const SizedBox(height: 6),
          if (isBatch) ...[
            for (final item in (r.proposalCatalogSummary?['items'] as List? ?? const []))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox.square(
                  dimension: 48,
                  child: item['image'] == null ? const MaterialLucideIcon(Icons.add_shopping_cart_outlined)
                      : Image.network(item['image'].toString(), fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const MaterialLucideIcon(Icons.image_outlined)),
                ),
                title: Text('${item["name"]}'),
                subtitle: Text('Agregado · ${item["qty"]} uds. × ${(item["unit"] as num).toStringAsFixed(2)} ${r.amountCurrencyLabel}'),
              ),
            for (final line in changes)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${line.etiquetaProductoAliado} · '
                  '${line.qtyAdjustmentSolicitadaSnapshot ?? line.cantidad} → '
                  '${line.qtyAdjustmentOffered == 0 ? "sin disponibilidad" : "${line.qtyAdjustmentOffered} uds."}',
                ),
              ),
            if (lines.every((line) => line.amountCurrencyLabel == r.amountCurrencyLabel))
              Text(
                'Subtotal propuesto de productos: '
                '${((r.proposalCatalogSummary?['subtotal'] as num?) ?? subtotal).toStringAsFixed(2)} ${r.amountCurrencyLabel}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            const SizedBox(height: 6),
            const Text('Si rechazas la propuesta, se conservan las cantidades originales.'),
          ] else
            Text(
              OrderActionsFlowCopy.qtyCuerpo(snap, off),
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: AppColors.textPrimary,
              ),
            ),
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '${OrderActionsFlowCopy.qtyNotaPrefijo} $note',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _respond(false),
                  child: Text(_busy ? '…' : OrderActionsFlowCopy.qtyRechazar),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                  ),
                  onPressed: _busy ? null : () => _respond(true),
                  child: Text(_busy
                      ? '…'
                      : isBatch ? 'Aceptar propuesta' : OrderActionsFlowCopy.qtyAceptar),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _catalogReview(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final request = widget.request;
    final quote = request.proposalCatalogSummary ?? const <String, dynamic>{};
    final lines = widget.proposedLines.isEmpty ? [request] : widget.proposedLines;
    final changed = lines.where((line) {
      final offered = line.qtyAdjustmentOffered;
      final requested = line.qtyAdjustmentSolicitadaSnapshot ?? line.cantidad;
      return offered != null && offered != requested;
    }).toList();
    final unchanged = lines.where((line) => !changed.contains(line)).toList();
    final items = (quote['items'] as List?) ?? const [];
    final reviewed = reviewedProductSubtotal(quote);
    final currency = request.amountCurrencyLabel;
    final note = request.qtyAdjustmentNote?.trim();
    return Container(
      key: const Key('ally-catalog-review'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Ajuste de cantidad · ${request.displaySupplierName}',
            style: TextStyle(
              color: theme.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 8),
          for (final line in changed)
            _changedLine(
              theme,
              line,
              substituted: items.any((raw) =>
                  raw is Map && raw['replaces']?.toString() == line.id),
            ),
          for (final raw in items)
            if (raw is Map) _addedLine(theme, Map<String, dynamic>.from(raw), lines),
          if (unchanged.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: false,
              title: Text(
                'Productos sin cambios (${unchanged.length})',
                style: TextStyle(color: theme.textSecondary, fontSize: 13),
              ),
              children: [for (final line in unchanged) _changedLine(theme, line)],
            ),
          const SizedBox(height: 6),
          Builder(
            builder: (_) {
              final originalSubtotal =
                  lines.fold<double>(0, (sum, l) => sum + l.precioTotal);
              final reviewedAmt = reviewed ?? 0;
              final delta = reviewedAmt - originalSubtotal;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Subtotal revisado: ${formatRefAmount(reviewedAmt)} $currency'
                    '${quote['units'] is num ? ' · ${quote['units']} uds.' : ''}',
                    key: const Key('ally-reviewed-subtotal'),
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (delta > 0.005) ...[
                    const SizedBox(height: 6),
                    Container(
                      key: const Key('ally-reviewed-increase-banner'),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: theme.warningBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Este ajuste supera el subtotal original en +${formatRefAmount(delta)} $currency.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: theme.warningFg,
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          Text(
            request.shippingSummaryLabel,
            style: TextStyle(color: theme.textSecondary, fontSize: 12),
          ),
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '${OrderActionsFlowCopy.qtyNotaPrefijo} $note',
              style: TextStyle(color: theme.textSecondary, fontSize: 12),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Si rechazas la propuesta, se conservan las cantidades originales.',
            style: TextStyle(color: theme.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: _busy ? null : () => _respond(false),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                child: Text(_busy ? '…' : 'Rechazar ajuste'),
              ),
              FilledButton(
                onPressed: _busy ? null : () => _respond(true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                child: Text(_busy ? '…' : 'Aceptar ajuste'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _changedLine(
    B2BThemeExtension theme,
    TransactionRequestModel line, {
    bool substituted = false,
  }) {
    final requested = line.qtyAdjustmentSolicitadaSnapshot ?? line.cantidad;
    final offered = line.qtyAdjustmentOffered ?? line.cantidad;
    final unit = line.cantidad == 0 ? 0.0 : line.precioTotal / line.cantidad;
    final amount = offered * unit;
    final currency = line.amountCurrencyLabel;
    final status = offered == 0
        ? (substituted ? 'Sustituido' : 'Retirado')
        : offered == requested
            ? 'Sin cambios'
            : 'Cantidad ajustada';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _thumb(theme, productCoverImageUrl(line.productImageUrls)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.etiquetaProductoAliado,
                  style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700),
                ),
                Text(
                  '$requested → ${offered == 0 ? 'sin disponibilidad' : '$offered'} · ${formatRefAmount(amount)} $currency',
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                Text(status, style: TextStyle(color: theme.textPrimary, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _addedLine(
    B2BThemeExtension theme,
    Map<String, dynamic> item,
    List<TransactionRequestModel> lines,
  ) {
    final kind = adjustmentItemKind(item);
    final substitute = kind == 'substitute';
    final replaces = item['replaces']?.toString();
    TransactionRequestModel? replaced;
    for (final line in lines) {
      if (line.id == replaces) replaced = line;
    }
    final qty = item['qty'];
    final unit = (item['unit'] as num?)?.toDouble() ?? 0;
    final currency = widget.request.amountCurrencyLabel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _thumb(theme, item['image']?.toString()),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['name']?.toString() ?? 'Producto',
                  style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700),
                ),
                Text(
                  '$qty uds. × ${formatRefAmount(unit)} $currency',
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                Row(
                  children: [
                    LucideIcon(
                      substitute ? LucideGlyph.arrowLeftRight : LucideGlyph.plus,
                      size: 14,
                      color: theme.brand,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        substitute
                            ? 'Sustitución${replaced == null ? '' : ' de ${replaced.etiquetaProductoAliado}'}'
                            : 'Complemento',
                        style: TextStyle(color: theme.brand, fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumb(B2BThemeExtension theme, String? image) {
    final url = image?.trim();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 48,
        height: 48,
        color: theme.surfaceSubtle,
        child: url == null || url.isEmpty
            ? LucideIcon(LucideGlyph.image, size: 18, color: theme.textMuted)
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    LucideIcon(LucideGlyph.imageOff, size: 18, color: theme.textMuted),
              ),
      ),
    );
  }
}
