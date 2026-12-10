import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/catalog/catalog_seller_identity.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';

/// Las acciones secundarias no le quitan ancho al nombre en móvil.
class InventoryProductTile extends StatelessWidget {
  const InventoryProductTile(
      {super.key,
      required this.part,
      required this.onEdit,
      required this.onShare,
      required this.onDelete,
      required this.onVisibilityChanged,
      this.soloDivisas = false,
      this.compactMobile = false,
      this.selecting = false,
      this.selected = false,
      this.onSelect,
      this.guideAvailability = false});

  final PartModel part;
  final VoidCallback onEdit, onShare, onDelete;
  final ValueChanged<bool>? onVisibilityChanged;
  final bool soloDivisas, selecting, selected, compactMobile;
  final VoidCallback? onSelect;

  /// Solo el primer producto del inventario de escritorio señala el interruptor.
  final bool guideAvailability;

  Widget _image({double size = 64}) => ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
          width: size,
          height: size,
          child: part.coverImageUrl?.isNotEmpty == true
              ? Image.network(part.coverImageUrl!,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => _placeholder())
              : _placeholder()));

  Widget _placeholder() => ColoredBox(
      color: AppColors.fieldFill,
      child: LucideIcon(LucideGlyph.image,
          color: AppColors.textSecondary, size: 20));

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final color = part.stock <= 0
        ? Theme.of(context).colorScheme.error
        : !part.stockCoversMinOrder
            ? AppColors.brandAccent
            : AppColors.textSecondary;
    final name =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(part.nombre,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: 15, fontWeight: FontWeight.w700, height: 1.25)),
      const SizedBox(height: 4),
      Text(part.sku?.trim().isNotEmpty == true ? 'SKU ${part.sku}' : 'Sin SKU',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      if (part.sourceSupplier != null) ...[
        const SizedBox(height: 4),
        Text(
          CatalogSellerIdentity.sourceSupplierLabel(part.sourceSupplier!),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: theme.textSecondary,
          ),
        ),
      ],
    ]);
    final price =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${part.precio.toStringAsFixed(2)} ${soloDivisas ? 'USD' : 'REF'}',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      if (!soloDivisas && part.tieneOfertaDirecta)
        Text('${part.salePriceUsd!.toStringAsFixed(2)} USD en divisas',
            style:
                const TextStyle(fontSize: 12, color: AppColors.successGreen)),
    ]);
    final stock =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (compactMobile && part.stock <= 0)
        DecoratedBox(
          decoration: BoxDecoration(
            color: theme.warningBg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(
              'Sin stock',
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        )
      else
        Text(part.stock <= 0 ? 'Sin stock' : '${part.stock} en stock',
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w600, color: color)),
      Text(part.minOrderQtyLabelEs,
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
    ]);
    final visibility = Row(mainAxisSize: MainAxisSize.min, children: [
      Text(part.isActive ? 'Publicado' : 'Pausado',
          style: TextStyle(
              fontSize: 12,
              color: part.isActive
                  ? AppColors.successGreen
                  : AppColors.textSecondary)),
      const SizedBox(width: 4),
      Semantics(
          label: part.isActive
              ? 'Pausar ${part.nombre}'
              : 'Publicar ${part.nombre}',
          child: Switch(value: part.isActive, onChanged: onVisibilityChanged)),
    ]);
    final visibilityControl = guideAvailability
        ? ImporterTourAnchor(
            target: ImporterTourTarget.inventoryAvailability,
            priority: 2,
            child: visibility,
          )
        : visibility;
    final menu = selecting
        ? const SizedBox.shrink()
        : GlassPopupMenuButton<String>(
            tooltip: 'Opciones de ${part.nombre}',
            icon: const MaterialLucideIcon(Icons.more_horiz),
            constraints: const BoxConstraints(minWidth: 180),
            onSelected: (action) {
              switch (action) {
                case 'edit':
                  onEdit();
                case 'share':
                  onShare();
                case 'delete':
                  onDelete();
                case 'visibility':
                  onVisibilityChanged?.call(!part.isActive);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                  value: 'edit', child: Text('Editar producto')),
              const PopupMenuItem(
                  value: 'share', child: Text('Compartir producto')),
              if (compactMobile)
                PopupMenuItem(
                  value: 'visibility',
                  enabled: onVisibilityChanged != null,
                  child: Text(
                      part.isActive ? 'Pausar producto' : 'Publicar producto'),
                ),
              if (compactMobile && !part.hasPhotos)
                const PopupMenuItem(
                  value: 'edit',
                  child: Text('Agregar foto'),
                ),
              PopupMenuItem(
                  value: 'delete',
                  child: Text('Eliminar producto',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error))),
            ],
          );
    if (compactMobile) {
      return _compactTile(context,
          name: name, price: price, stock: stock, menu: menu);
    }
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 720;
      return Material(
          color: AppColors.card,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                  color: selected ? AppColors.brand : AppColors.borderSubtle)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (selecting)
                            Checkbox(
                                value: selected,
                                onChanged: (_) => onSelect?.call()),
                          Expanded(
                              flex: wide ? 4 : 1,
                              child: InkWell(
                                  onTap: selecting ? onSelect : onEdit,
                                  borderRadius: BorderRadius.circular(10),
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 4),
                                      child: Row(children: [
                                        _image(),
                                        const SizedBox(width: 12),
                                        Expanded(child: name)
                                      ])))),
                          if (wide) ...[
                            const SizedBox(width: 16),
                            Expanded(flex: 2, child: price),
                            const SizedBox(width: 12),
                            Expanded(flex: 2, child: stock),
                            if (!selecting) visibilityControl,
                          ],
                          menu,
                        ]),
                    if (!wide) ...[
                      const SizedBox(height: 8),
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: price),
                            const SizedBox(width: 8),
                            Expanded(child: stock),
                          ]),
                    ],
                    if (!wide || !part.hasPhotos)
                      Row(children: [
                        Expanded(
                            child: !part.hasPhotos && !selecting
                                ? Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                        onPressed: onEdit,
                                        icon: const MaterialLucideIcon(
                                            Icons.add_photo_alternate_outlined,
                                            size: 17),
                                        label: const Text('Agregar foto'),
                                        style: TextButton.styleFrom(
                                            minimumSize: const Size(44, 44),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 4))))
                                : const SizedBox.shrink()),
                        if (!wide && !selecting) visibilityControl,
                      ]),
                  ])));
    });
  }

  Widget _compactTile(
    BuildContext context, {
    required Widget name,
    required Widget price,
    required Widget stock,
    required Widget menu,
  }) {
    final theme = B2BThemeExtension.of(context);
    final status = DecoratedBox(
      decoration: BoxDecoration(
        color: part.isActive ? theme.successBg : theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          part.isActive ? 'Publicado' : 'Pausado',
          style: TextStyle(
            color: theme.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );

    return Material(
      color: selected ? theme.brandContainer : theme.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? theme.brand : theme.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          if (selecting)
            Checkbox(
              semanticLabel: 'Seleccionar ${part.nombre}',
              value: selected,
              onChanged: (_) => onSelect?.call(),
            ),
          Expanded(
            child: InkWell(
              onTap: selecting ? onSelect : onEdit,
              child: Padding(
                padding: EdgeInsets.fromLTRB(selecting ? 0 : 8, 8, 0, 8),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final enlarged =
                        MediaQuery.textScalerOf(context).scale(14) > 18;
                    final inlineStatus =
                        !enlarged && constraints.maxWidth >= 270;
                    return Row(
                      children: [
                        _image(size: enlarged || selecting ? 52 : 66),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!selecting && inlineStatus)
                                Row(
                                  children: [
                                    Expanded(child: name),
                                    const SizedBox(width: 4),
                                    status,
                                  ],
                                )
                              else ...[
                                name,
                                if (!selecting) ...[
                                  const SizedBox(height: 4),
                                  status,
                                ],
                              ],
                              const SizedBox(height: 6),
                              if (enlarged || constraints.maxWidth < 180)
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 4,
                                  children: [stock, price],
                                )
                              else
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: stock),
                                    Expanded(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          border: Border(
                                              left: BorderSide(
                                                  color: theme.border)),
                                        ),
                                        child: Padding(
                                          padding:
                                              const EdgeInsets.only(left: 8),
                                          child: price,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        if (!selecting)
                          LucideIcon(
                            LucideGlyph.chevronRight,
                            size: 15,
                            color: theme.textSecondary,
                          )
                        else
                          const SizedBox(width: 8),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          if (!selecting) menu,
        ],
      ),
    );
  }
}
