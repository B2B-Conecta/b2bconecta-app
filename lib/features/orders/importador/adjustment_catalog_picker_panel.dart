import 'dart:async';

import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/importador/adjustment_catalog_matcher.dart';

class ConfirmedCatalogSelection {
  const ConfirmedCatalogSelection({
    required this.candidate,
    required this.quantity,
  });

  final AdjustmentCatalogCandidate candidate;
  final int quantity;
}

class AdjustmentCatalogPickerPanel extends StatefulWidget {
  const AdjustmentCatalogPickerPanel({
    super.key,
    required this.ownerId,
    required this.currency,
    required this.excludedIds,
    required this.originalSubtotal,
    required this.currentProposedSubtotal,
    required this.onConfirm,
    required this.onClose,
    this.targetProductId,
    this.targetName,
    this.targetSku,
    this.missingUnits,
    this.missingValue,
    this.embedded = false,
    this.candidatesLoader,
    this.targetLoader,
  });

  final String ownerId;
  final String currency;
  final Set<String> excludedIds;
  final double originalSubtotal;
  final double currentProposedSubtotal;
  final ValueChanged<ConfirmedCatalogSelection> onConfirm;
  final VoidCallback onClose;

  /// Contexto cuando se abre desde «Buscar alternativa».
  final String? targetProductId;
  final String? targetName;
  final String? targetSku;
  final int? missingUnits;
  final double? missingValue;

  /// `true` cuando se renderiza integrado en el lateral del diálogo Web.
  final bool embedded;

  /// Overrides para pruebas de widgets sin red.
  final Future<List<AdjustmentCatalogCandidate>> Function(String query)?
      candidatesLoader;
  final Future<AdjustmentCatalogCandidate?> Function(String productId)?
      targetLoader;

  bool get isSubstituting => targetProductId != null;

  @override
  State<AdjustmentCatalogPickerPanel> createState() =>
      _AdjustmentCatalogPickerPanelState();
}

class _AdjustmentCatalogPickerPanelState
    extends State<AdjustmentCatalogPickerPanel> {
  final _query = TextEditingController();
  Timer? _timer;
  List<AdjustmentCatalogCandidate> _rows = const [];
  AdjustmentCatalogCandidate? _target;
  final Map<String, int> _qtys = {};
  CatalogSortMode _sort = CatalogSortMode.closestToSubtotal;
  bool _onlyWithinOriginal = false;
  bool _loading = true;
  bool _truncated = false;
  String? _error;
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(covariant AdjustmentCatalogPickerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetProductId != widget.targetProductId ||
        oldWidget.excludedIds.length != widget.excludedIds.length) {
      _init();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    if (widget.targetProductId != null) {
      _target = await _loadTarget(widget.targetProductId!);
    } else {
      _target = null;
    }
    await _run(_query.text.trim());
  }

  Future<AdjustmentCatalogCandidate?> _loadTarget(String productId) async {
    if (widget.targetLoader != null) {
      return widget.targetLoader!(productId);
    }
    try {
      final row = await SupabaseAccess.client
          .from('products')
          .select(
            'id, name, sku, image_url, image_urls, price_usd, sale_price_usd, '
            'stock, stock_reserved, min_order_qty, parent_sku, '
            'variant_attribute_name, variant_attribute_value, variant_attributes, '
            'category, compatibility, minimum_group_id',
          )
          .eq('id', productId)
          .maybeSingle();
      if (row == null) return null;
      return AdjustmentCatalogCandidate.fromMap(
        Map<String, dynamic>.from(row),
        currency: widget.currency,
      );
    } catch (_) {
      return null;
    }
  }

  void _search(String value) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 220), () => _run(value.trim()));
  }

  Future<void> _run(String value) async {
    final ticket = ++_ticket;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      List<AdjustmentCatalogCandidate> rows;
      var truncated = false;
      if (widget.candidatesLoader != null) {
        final raw = await widget.candidatesLoader!(value);
        rows = raw
            .where((c) => !widget.excludedIds.contains(c.id))
            .where((c) {
              if (value.isEmpty) return true;
              final q = value.toLowerCase();
              return c.name.toLowerCase().contains(q) ||
                  c.sku.toLowerCase().contains(q) ||
                  (c.category?.toLowerCase().contains(q) ?? false) ||
                  (c.compatibility?.toLowerCase().contains(q) ?? false) ||
                  (c.variantLabel?.toLowerCase().contains(q) ?? false);
            })
            .toList();
      } else {
        final safe = value.replaceAll(RegExp(r'[%_,]'), '');
        dynamic query = SupabaseAccess.client
            .from('products')
            .select(
              'id, name, sku, image_url, image_urls, price_usd, sale_price_usd, '
              'stock, stock_reserved, min_order_qty, parent_sku, '
              'variant_attribute_name, variant_attribute_value, variant_attributes, '
              'category, compatibility, minimum_group_id',
            )
            .eq('owner_id', widget.ownerId)
            .eq('is_active', true);
        if (safe.isNotEmpty) {
          query = query.or(
            'name.ilike.%$safe%,sku.ilike.%$safe%,compatibility.ilike.%$safe%,category.ilike.%$safe%',
          );
        }
        final response = await query.order('name', ascending: true).limit(60);
        final list = response as List;
        truncated = list.length >= 60;
        rows = <AdjustmentCatalogCandidate>[];
        for (final raw in list) {
          final map = Map<String, dynamic>.from(raw as Map);
          final candidate = AdjustmentCatalogCandidate.fromMap(
            map,
            currency: widget.currency,
          );
          if (candidate.id.isEmpty || widget.excludedIds.contains(candidate.id)) {
            continue;
          }
          // En catálogo libre solo mostrar con stock; en sustitución también mostrar
          // coincidencias relevantes sin stock suficiente para visibilidad clara.
          if (!widget.isSubstituting && !candidate.hasStock) continue;
          rows.add(candidate);
        }
      }

      if (!mounted || ticket != _ticket) return;
      for (final c in rows) {
        _qtys.putIfAbsent(
          c.id,
          () => suggestedInitialQty(
            c,
            missingUnits: widget.isSubstituting ? widget.missingUnits : null,
          ),
        );
      }
      setState(() {
        _rows = rows;
        _truncated = truncated;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _loading = false;
        _error = 'No se pudo consultar el catálogo.';
      });
    }
  }

  int _qtyOf(AdjustmentCatalogCandidate c) =>
      _qtys[c.id] ??
      suggestedInitialQty(
        c,
        missingUnits: widget.isSubstituting ? widget.missingUnits : null,
      );

  void _stepQty(AdjustmentCatalogCandidate c, int delta) {
    final current = _qtyOf(c);
    final max = c.stock > 0 ? c.stock : 0;
    final next = (current + delta).clamp(0, max);
    setState(() => _qtys[c.id] = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final ranked = rankCatalogCandidates(
      _rows,
      originalSubtotal: widget.originalSubtotal,
      currentProposedSubtotal: widget.currentProposedSubtotal,
      qtyFor: _qtyOf,
      target: _target,
      sort: _sort,
      onlyWithinOriginal: _onlyWithinOriginal,
    );
    final currentDiff =
        widget.currentProposedSubtotal - widget.originalSubtotal;

    return Column(
      key: const Key('adjust-catalog-picker-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.embedded ? 14 : 16,
            12,
            8,
            8,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.isSubstituting
                      ? 'Buscar alternativa'
                      : 'Agregar de mi catálogo',
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15.5,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Cerrar selector',
                onPressed: widget.onClose,
                icon: LucideIcon(
                  LucideGlyph.close,
                  size: 18,
                  color: theme.textSecondary,
                ),
              ),
            ],
          ),
        ),
        if (widget.isSubstituting)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Container(
              key: const Key('picker-replacing-context'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.brandContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.brand.withOpacity(0.28)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reemplazando: ${widget.targetName ?? 'Producto'}'
                    '${widget.targetSku?.trim().isNotEmpty == true ? ' (${widget.targetSku})' : ''}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: theme.brand,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Faltan ${widget.missingUnits ?? 0} uds · '
                    'Valor original faltante: ${formatRefAmount(widget.missingValue ?? 0)} ${widget.currency}',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            key: const Key('picker-search-field'),
            controller: _query,
            style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'Nombre, SKU, compatibilidad o categoría',
              hintStyle: TextStyle(color: theme.textMuted, fontSize: 13),
              filled: true,
              fillColor: theme.inputFill,
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: theme.borderSubtle),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: theme.borderSubtle),
              ),
            ),
            onChanged: _search,
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final mode in [
                CatalogSortMode.closestToSubtotal,
                if (widget.isSubstituting) CatalogSortMode.compatibility,
                CatalogSortMode.priceAsc,
                CatalogSortMode.stockDesc,
              ])
                ChoiceChip(
                  label: Text(
                    mode.label,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _sort == mode ? theme.brand : theme.textSecondary,
                      fontWeight:
                          _sort == mode ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  selected: _sort == mode,
                  selectedColor: theme.brandContainer,
                  backgroundColor: theme.surfaceSubtle,
                  side: BorderSide(
                    color: _sort == mode ? theme.brand : theme.borderSubtle,
                  ),
                  onSelected: (_) => setState(() => _sort = mode),
                ),
              FilterChip(
                key: const Key('picker-within-original-filter'),
                label: Text(
                  'Sin superar el original',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: _onlyWithinOriginal
                        ? theme.successFg
                        : theme.textSecondary,
                    fontWeight: _onlyWithinOriginal
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
                selected: _onlyWithinOriginal,
                selectedColor: theme.successBg,
                backgroundColor: theme.surfaceSubtle,
                side: BorderSide(
                  color: _onlyWithinOriginal
                      ? theme.successFg
                      : theme.borderSubtle,
                ),
                onSelected: (v) => setState(() => _onlyWithinOriginal = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          _error!,
                          style: TextStyle(color: theme.warningFg),
                        ),
                      ),
                    )
                  : ranked.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              _onlyWithinOriginal
                                  ? 'Ningún resultado queda dentro del subtotal original. Desactiva el filtro para ver todas las opciones.'
                                  : 'Sin repuestos disponibles con ese criterio.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: theme.textSecondary),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                          itemCount: ranked.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, index) =>
                              _candidateCard(theme, ranked[index]),
                        ),
        ),
        if (_truncated)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Text(
              'Mostrando 60 resultados. Refine la búsqueda para ver otros.',
              style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
            ),
          ),
        Container(
          key: const Key('picker-summary-bar'),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            color: theme.surfaceCard,
            border: Border(top: BorderSide(color: theme.borderSubtle)),
          ),
          child: Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              _summaryItem(
                theme,
                'Subtotal original',
                '${formatRefAmount(widget.originalSubtotal)} ${widget.currency}',
                theme.textPrimary,
              ),
              _summaryItem(
                theme,
                'Subtotal propuesto',
                '${formatRefAmount(widget.currentProposedSubtotal)} ${widget.currency}',
                theme.textPrimary,
              ),
              _summaryItem(
                theme,
                'Diferencia',
                '${currentDiff >= 0 ? '+' : ''}${formatRefAmount(currentDiff)} ${widget.currency}',
                currentDiff > 0.005
                    ? theme.warningFg
                    : currentDiff < -0.005
                        ? theme.textSecondary
                        : theme.successFg,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _candidateCard(
    B2BThemeExtension theme,
    AdjustmentCatalogCandidate c,
  ) {
    final qty = _qtyOf(c);
    final lineEstimate = qty * c.price;
    final proj = ProjectedComparison(
      originalSubtotal: widget.originalSubtotal,
      currentProposedSubtotal: widget.currentProposedSubtotal,
      candidateLineSubtotal: lineEstimate,
    );
    final tier = classifyCandidateCompatibility(c, target: _target);
    final missing = widget.isSubstituting ? (widget.missingUnits ?? 0) : 0;
    final insufficientForMissing =
        widget.isSubstituting && missing > 0 && c.stock < missing;
    final canConfirm = c.coversQty(qty);

    final (tierBg, tierFg) = switch (tier) {
      CompatibilityTier.exactApplication ||
      CompatibilityTier.variantOrSpec =>
        (theme.successBg, theme.successFg),
      CompatibilityTier.categoryOnly => (theme.warningBg, theme.warningFg),
      CompatibilityTier.catalogOther => (theme.surfaceSubtle, theme.textSecondary),
    };

    final deltaLabel = proj.matchesOriginal
        ? 'Iguala subtotal original'
        : proj.exceedsOriginal
            ? 'Excede +${formatRefAmount(proj.excessAmount)} ${widget.currency}'
            : 'Faltan ${formatRefAmount(proj.missingAmount)} ${widget.currency}';
    final deltaColor = proj.matchesOriginal
        ? theme.successFg
        : proj.exceedsOriginal
            ? theme.warningFg
            : theme.textSecondary;

    return Container(
      key: Key('picker-candidate-${c.id}'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _thumb(theme, c.image),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'SKU ${c.sku.isEmpty ? '—' : c.sku}',
                          style: TextStyle(
                            color: theme.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                        if (c.variantLabel != null)
                          _pill(
                            theme.brandContainer,
                            theme.brand,
                            c.variantLabel!,
                          ),
                        if (widget.isSubstituting)
                          _pill(tierBg, tierFg, tier.label),
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${formatRefAmount(c.price)} ${widget.currency}',
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    c.hasStock
                        ? 'Stock: ${c.stock}'
                        : 'Sin stock',
                    style: TextStyle(
                      color: !c.hasStock || insufficientForMissing
                          ? theme.warningFg
                          : theme.textSecondary,
                      fontSize: 11.5,
                      fontWeight: !c.hasStock || insufficientForMissing
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (insufficientForMissing) ...[
            const SizedBox(height: 4),
            Text(
              c.hasStock
                  ? 'Stock parcial (${c.stock} disp. para $missing faltantes).'
                  : 'Sin stock disponible para cubrir esta sustitución.',
              style: TextStyle(
                color: theme.warningFg,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: Key('picker-minus-${c.id}'),
                    tooltip: 'Reducir cantidad',
                    visualDensity: VisualDensity.compact,
                    onPressed: qty > 0 ? () => _stepQty(c, -1) : null,
                    icon: LucideIcon(
                      LucideGlyph.minus,
                      size: 16,
                      color: theme.textPrimary,
                    ),
                  ),
                  Container(
                    key: Key('picker-qty-${c.id}'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.inputFill,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Text(
                      '$qty',
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  IconButton(
                    key: Key('picker-plus-${c.id}'),
                    tooltip: 'Aumentar cantidad',
                    visualDensity: VisualDensity.compact,
                    onPressed: qty < c.stock ? () => _stepQty(c, 1) : null,
                    icon: LucideIcon(
                      LucideGlyph.plus,
                      size: 16,
                      color: theme.textPrimary,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Est. línea: ${formatRefAmount(lineEstimate)} ${widget.currency} · '
                    'Propuesto: ${formatRefAmount(proj.projectedSubtotal)} ${widget.currency}',
                    style: TextStyle(
                      color: theme.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    deltaLabel,
                    key: Key('picker-delta-${c.id}'),
                    style: TextStyle(
                      color: deltaColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              FilledButton(
                key: Key('picker-confirm-${c.id}'),
                onPressed: canConfirm
                    ? () => widget.onConfirm(
                          ConfirmedCatalogSelection(
                            candidate: c,
                            quantity: qty,
                          ),
                        )
                    : null,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                child: const Text('Confirmar'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _thumb(B2BThemeExtension theme, String? url) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 44,
        height: 44,
        color: theme.surfaceSubtle,
        child: url == null || url.isEmpty
            ? Center(
                child: LucideIcon(
                  LucideGlyph.package,
                  size: 18,
                  color: theme.textMuted,
                ),
              )
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Center(
                  child: LucideIcon(
                    LucideGlyph.package,
                    size: 18,
                    color: theme.textMuted,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _pill(Color bg, Color fg, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  Widget _summaryItem(
    B2BThemeExtension theme,
    String label,
    String value,
    Color valueColor,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: theme.textSecondary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}
