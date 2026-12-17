import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'part_model.dart';
import 'product_stock_rules.dart';

/// The same stock meaning and contrast in a catalog card and a product detail.
class ProductStockSummary extends StatelessWidget {
  const ProductStockSummary(
      {super.key, required this.part, this.inline = false, this.minimumColor});
  final PartModel part;
  final Color? minimumColor;

  /// Detalle: Wrap suelto. Ficha catálogo: fila con divisor vertical (mock).
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final theme = B2BThemeExtension.of(context);
    final enough =
        part.isActive && part.stockForSale >= part.minOrderQtyEffective;
    final low =
        part.isActive && ProductStockRules.isLowStock(part.stockForSale);
    final short = part.isActive && part.stockForSale > 0 && !enough;
    final color = !part.isActive || part.isOutOfStock
        ? theme.textSecondary
        : low || short
            ? theme.warningFg
            : enough
                ? dark
                    ? Color.lerp(AppColors.successGreen, AppColors.white, .55)!
                    : theme.successFg
                : theme.textSecondary;
    final label = !part.isActive
        ? 'Producto pausado'
        : part.isOutOfStock
            ? 'Stock agotado'
            : low
                ? 'Bajo stock · ${part.stockForSale}'
                : short
                    ? '${part.stockForSale} disponibles'
                    : '${part.stockForSale} en stock';
    final showMin = part.hasSupplierMinOrderQty;
    final stock = Text(label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: inline ? 14.5 : 12,
            height: inline ? 1.3 : 1.2,
            fontWeight: FontWeight.w700,
            color: color));
    final minimum = Text(
        inline && part.combinedMinimum == null
            ? 'Mín. ${part.minOrderQtyEffective} unidades'
            : part.minOrderQtyLabelEs,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: inline ? 14.5 : 12,
            height: inline ? 1.3 : 1.2,
            fontWeight: FontWeight.w600,
            color: short || low ? color : minimumColor ?? theme.textPrimary));
    final stockGlyph = low || short
        ? LucideGlyph.package
        : enough && !part.isOutOfStock
            ? LucideGlyph.circleCheck
            : LucideGlyph.package;
    if (inline) {
      final detailStock = Align(
        alignment: Alignment.centerLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              LucideIcon(stockGlyph, size: 18, color: color),
              const SizedBox(width: 5),
              stock,
              if (showMin && part.combinedMinimum == null) ...[
                Container(
                  width: 1,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  color: AppColors.divider,
                ),
                minimum,
              ],
            ],
          ),
        ),
      );
      if (part.combinedMinimum == null) return detailStock;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          detailStock,
          const SizedBox(height: 4),
          Text(
            '${part.minOrderQtyLabelEs} · ${part.combinedMinimum!.name}',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
        ],
      );
    }
    // Ficha: ambos textos completos; si no caben, se escala el bloque.
    final cardStock = Text(label,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
            fontSize: 11.5,
            height: 1.2,
            fontWeight: FontWeight.w700,
            color: color));
    final cardMin = Text(part.minOrderQtyLabelEs,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
            fontSize: 11.5,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: short || low ? color : minimumColor ?? theme.textPrimary));
    final card = Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LucideIcon(stockGlyph, size: 14, color: color),
            const SizedBox(width: 4),
            cardStock,
            if (showMin && part.combinedMinimum == null) ...[
              Container(
                width: 1,
                height: 12,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                color: AppColors.divider,
              ),
              cardMin,
            ],
          ],
        ),
      ),
    );
    if (part.combinedMinimum == null) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        card,
        const SizedBox(height: 2),
        Text(
          part.minOrderQtyLabelEs,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: minimumColor ?? Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}
