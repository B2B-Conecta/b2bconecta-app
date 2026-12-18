import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/catalog/catalog_seller_identity.dart';
import 'package:motolink_pro_app/features/inventory/product_images.dart';
import 'package:motolink_pro_app/features/orders/importador/adjustment_catalog_picker_panel.dart';
import 'package:motolink_pro_app/features/orders/shared/order_adjustment_draft.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

class ImporterQuantityAdjustmentDraft {
  const ImporterQuantityAdjustmentDraft({
    required this.quantities,
    required this.note,
    required this.additions,
    required this.quote,
  });

  final Map<String, int> quantities;
  final String note;
  final Map<String, dynamic> additions;
  final Map<String, dynamic> quote;
}

Future<ImporterQuantityAdjustmentDraft?> showImporterNotificarAjusteCantidadDialog(
  BuildContext context, {
  required List<TransactionRequestModel> lines,
}) {
  final desktop =
      MediaQuery.sizeOf(context).width >= AppBreakpoints.adminDesktop;
  if (!desktop) {
    return Navigator.of(context).push<ImporterQuantityAdjustmentDraft>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _AdjustmentForm(lines: lines, fullscreen: true),
      ),
    );
  }
  return showDialog<ImporterQuantityAdjustmentDraft>(
    context: context,
    builder: (ctx) {
      final height = MediaQuery.sizeOf(ctx).height;
      final inset = MediaQuery.viewInsetsOf(ctx).bottom;
      return Dialog(
        insetPadding: EdgeInsets.fromLTRB(24, 24, 24, 24 + inset),
        backgroundColor: B2BThemeExtension.of(ctx).dialogSurface,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 1120,
            maxHeight: math.max(280, math.min((height - inset) * 0.86, 760)),
          ),
          child: _AdjustmentForm(lines: lines, fullscreen: false),
        ),
      );
    },
  );
}

class _ExtraLine {
  _ExtraLine({
    required this.productId,
    required this.name,
    required this.sku,
    required this.image,
    required this.catalogPrice,
    required this.stock,
    required this.replaces,
    required String initialQty,
  }) : history = QtyFieldHistory(initialQty);

  final String productId;
  final String name;
  final String sku;
  final String? image;
  final double catalogPrice;
  final int stock;
  final String? replaces;
  final QtyFieldHistory history;
}

class _AdjustmentForm extends StatefulWidget {
  const _AdjustmentForm({required this.lines, required this.fullscreen});

  final List<TransactionRequestModel> lines;
  final bool fullscreen;

  @override
  State<_AdjustmentForm> createState() => _AdjustmentFormState();
}

class _AdjustmentFormState extends State<_AdjustmentForm> {
  final _note = TextEditingController();
  final _histories = <String, QtyFieldHistory>{};
  final _controllers = <String, TextEditingController>{};
  final _focus = <String, FocusNode>{};
  final _extras = <_ExtraLine>[];
  final _focusStart = <String, String>{};
  final _touched = <String>{};
  Timer? _timer;
  int _generation = 0;
  Map<String, dynamic>? _quote;
  String? _quoteKey;
  bool _quoting = false;
  bool _sending = false;
  bool _revealErrors = false;
  bool _silent = false;
  String? _quoteError;

  @override
  void initState() {
    super.initState();
    for (final line in widget.lines) {
      final history = QtyFieldHistory('${line.cantidad}');
      _histories[line.id] = history;
      _controllers[line.id] = TextEditingController(text: history.text);
      _bindFocus(line.id);
    }
  }

  void _bindFocus(String id) {
    final node = FocusNode();
    node.addListener(() {
      final history = _historyOf(id);
      if (history == null) return;
      if (node.hasFocus) {
        _focusStart[id] = history.text;
        return;
      }
      final start = _focusStart[id];
      if (start != null && start != history.text) history.undo.add(start);
      _touched.add(id);
      if (mounted) setState(() {});
    });
    _focus[id] = node;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _note.dispose();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }

  AdjustmentCompose get _snapshot {
    return composeAdjustment(
      lines: [
        for (final line in widget.lines)
          AdjustmentLineSeed(
            id: line.id,
            requested: line.cantidad,
            unit: line.cantidad == 0 ? 0 : line.precioTotal / line.cantidad,
          ),
      ],
      texts: {for (final line in widget.lines) line.id: _histories[line.id]!.text},
      extras: [
        for (final extra in _extras)
          AdjustmentExtraSeed(
            productId: extra.productId,
            text: extra.history.text,
            replaces: extra.replaces,
          ),
      ],
    );
  }

  void _schedule() {
    final snap = _snapshot;
    _generation++;
    _timer?.cancel();
    if (!snap.valid || !snap.hasChange) {
      setState(() {
        _quote = null;
        _quoteKey = null;
        _quoting = false;
      });
      return;
    }
    if (_quoteKey == snap.key && _quote != null) return;
    final generation = _generation;
    final key = snap.key;
    final quantities = snap.quantities;
    final additions = snap.additions;
    setState(() {
      _quote = null;
      _quoteKey = null;
      _quoting = true;
      _quoteError = null;
    });
    _timer = Timer(const Duration(milliseconds: 350), () {
      _fetch(generation, key, quantities, additions);
    });
  }

  Future<void> _fetch(
    int generation,
    String key,
    Map<String, int> quantities,
    Map<String, dynamic> additions,
  ) async {
    if (!mounted || generation != _generation) return;
    try {
      final raw = await SupabaseAccess.client.rpc('order_proposal_quote', params: {
        'p_request_id': widget.lines.first.id,
        'p_quantities': quantities,
        'p_additions': additions,
      });
      if (!mounted || generation != _generation) return;
      setState(() {
        _quote = Map<String, dynamic>.from(raw as Map);
        _quoteKey = key;
        _quoting = false;
        _quoteError = null;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _quote = null;
        _quoteKey = null;
        _quoting = false;
        _quoteError = 'No se pudo cotizar este borrador. Inténtalo de nuevo.';
      });
    }
  }

  void _write(String id, String next, {required bool remember}) {
    final history = _histories[id];
    if (history == null) return;
    if (remember) {
      history.replace(next);
    } else {
      history.text = next;
    }
    final controller = _controllers[id]!;
    if (controller.text != history.text) {
      _silent = true;
      controller.value = TextEditingValue(
        text: history.text,
        selection: TextSelection.collapsed(offset: history.text.length),
      );
      _silent = false;
    }
    _schedule();
  }

  QtyFieldHistory? _historyOf(String id) {
    final line = _histories[id];
    if (line != null) return line;
    for (final extra in _extras) {
      if (extra.productId == id) return extra.history;
    }
    return null;
  }

  void _step(String id, int delta, {required int min, required int max}) {
    final history = _historyOf(id);
    final controller = _controllers[id];
    if (history == null || controller == null) return;
    final current = int.tryParse(history.text.trim()) ?? min;
    final next = '${(current + delta).clamp(min, max)}';
    history.replace(next);
    if (controller.text != next) {
      _silent = true;
      controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
      _silent = false;
    }
    _schedule();
  }

  void _reset() {
    for (final line in widget.lines) {
      _histories[line.id] = QtyFieldHistory('${line.cantidad}');
      _silent = true;
      _controllers[line.id]!.text = '${line.cantidad}';
      _silent = false;
      _touched.remove(line.id);
    }
    final removed = List<_ExtraLine>.from(_extras);
    setState(() => _extras.clear());
    for (final extra in removed) {
      _touched.remove(extra.productId);
      final controller = _controllers.remove(extra.productId);
      final node = _focus.remove(extra.productId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        controller?.dispose();
        node?.dispose();
      });
    }
    _revealErrors = false;
    _schedule();
  }

  bool _pickerOpen = false;
  String? _pickerReplacesLineId;

  ({
    String? targetProductId,
    String? targetName,
    String? targetSku,
    int? missingUnits,
    double? missingValue,
  }) _pickerContextFor(String? replacesLineId) {
    if (replacesLineId == null) {
      return (
        targetProductId: null,
        targetName: null,
        targetSku: null,
        missingUnits: null,
        missingValue: null,
      );
    }
    TransactionRequestModel? line;
    for (final l in widget.lines) {
      if (l.id == replacesLineId) {
        line = l;
        break;
      }
    }
    if (line == null) {
      return (
        targetProductId: null,
        targetName: null,
        targetSku: null,
        missingUnits: null,
        missingValue: null,
      );
    }
    final currentQty = int.tryParse(_histories[line.id]?.text.trim() ?? '') ?? 0;
    final missing = (line.cantidad - currentQty).clamp(0, line.cantidad);
    final unit = line.cantidad == 0 ? 0.0 : line.precioTotal / line.cantidad;
    return (
      targetProductId: line.productId,
      targetName: line.etiquetaProductoAliado,
      targetSku: line.productSku,
      missingUnits: missing,
      missingValue: missing * unit,
    );
  }

  double get _originalSubtotal =>
      widget.lines.fold<double>(0, (sum, line) => sum + line.precioTotal);

  double get _currentProposedSubtotal {
    final snap = _snapshot;
    final current = adjustmentQuoteIsCurrent(
      quote: _quote,
      quoteKey: _quoteKey,
      draftKey: snap.key,
    );
    return (current ? reviewedProductSubtotal(_quote) : null) ??
        snap.productSubtotal;
  }

  void _applyConfirmedSelection(
    ConfirmedCatalogSelection picked, {
    String? replacesLineId,
  }) {
    final c = picked.candidate;
    final qtyText = '${picked.quantity}';
    // Solo marcar `replaces` para el RPC cuando la línea original quedó en 0.
    String? rpcReplaces;
    if (replacesLineId != null) {
      final origQty =
          int.tryParse(_histories[replacesLineId]?.text.trim() ?? '');
      if (origQty == 0) rpcReplaces = replacesLineId;
    }
    final extra = _ExtraLine(
      productId: c.id,
      name: c.name,
      sku: c.sku,
      image: c.image,
      catalogPrice: c.price,
      stock: c.stock,
      replaces: rpcReplaces,
      initialQty: qtyText,
    );
    _controllers[c.id] = TextEditingController(text: qtyText);
    _bindFocus(c.id);
    setState(() {
      _extras.add(extra);
      _pickerOpen = false;
      _pickerReplacesLineId = null;
    });
    _schedule();
  }

  Future<void> _addFromCatalog({String? replaces}) async {
    final wideWeb =
        !widget.fullscreen && MediaQuery.sizeOf(context).width >= 960;
    if (wideWeb) {
      setState(() {
        _pickerOpen = true;
        _pickerReplacesLineId = replaces;
      });
      return;
    }
    final owner = widget.lines.first.ownerId;
    final currency = widget.lines.first.amountCurrencyLabel;
    final taken = {
      ...widget.lines.map((line) => line.productId),
      ..._extras.map((extra) => extra.productId),
    };
    final ctxInfo = _pickerContextFor(replaces);
    final panel = AdjustmentCatalogPickerPanel(
      ownerId: owner,
      currency: currency,
      excludedIds: taken,
      originalSubtotal: _originalSubtotal,
      currentProposedSubtotal: _currentProposedSubtotal,
      targetProductId: ctxInfo.targetProductId,
      targetName: ctxInfo.targetName,
      targetSku: ctxInfo.targetSku,
      missingUnits: ctxInfo.missingUnits,
      missingValue: ctxInfo.missingValue,
      onClose: () => Navigator.of(context).maybePop(),
      onConfirm: (sel) => Navigator.of(context).pop(sel),
    );
    final picked = widget.fullscreen
        ? await Navigator.of(context).push<ConfirmedCatalogSelection>(
            MaterialPageRoute(
              fullscreenDialog: true,
              builder: (ctx) => Scaffold(
                backgroundColor: B2BThemeExtension.of(ctx).dialogSurface,
                body: SafeArea(child: panel),
              ),
            ),
          )
        : await showDialog<ConfirmedCatalogSelection>(
            context: context,
            builder: (ctx) => Dialog(
              backgroundColor: B2BThemeExtension.of(ctx).dialogSurface,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640, maxHeight: 680),
                child: panel,
              ),
            ),
          );
    if (picked == null || !mounted) return;
    _applyConfirmedSelection(picked, replacesLineId: replaces);
  }

  void _send() {
    if (_sending) return;
    final snap = _snapshot;
    final issues = _currentIssues(snap);
    final block = adjustmentSendBlock(
      fieldErrors: !snap.valid,
      hasChange: snap.hasChange,
      quoting: _quoting,
      quoteCurrent: adjustmentQuoteIsCurrent(
        quote: _quote,
        quoteKey: _quoteKey,
        draftKey: snap.key,
      ),
      issues: issues,
    );
    if (block != null || _quote == null) {
      setState(() => _revealErrors = true);
      return;
    }
    setState(() => _sending = true);
    Navigator.of(context).pop(
      ImporterQuantityAdjustmentDraft(
        quantities: snap.quantities,
        note: _note.text.trim(),
        additions: snap.additions,
        quote: _quote!,
      ),
    );
  }

  List<String> _currentIssues(AdjustmentCompose snap) {
    if (_quote == null || _quoteKey != snap.key) return const [];
    final raw = _quote!['issues'];
    if (raw is! List) return const [];
    return raw.map((item) => item.toString()).toList();
  }

  List<String> _currentMinimumIssues(AdjustmentCompose snap) {
    if (_quote == null || _quoteKey != snap.key) return const [];
    final raw = _quote!['minimum_issues'];
    if (raw is! List) return const [];
    return raw.map((item) => item.toString()).toList();
  }

  Map<String, dynamic>? _quotedItem(String productId) {
    final raw = _quote?['items'];
    if (raw is! List || _quoteKey != _snapshot.key) return null;
    for (final item in raw) {
      if (item is Map && item['id']?.toString() == productId) {
        return Map<String, dynamic>.from(item);
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final body = LayoutBuilder(
      builder: (context, constraints) {
        final showSidePicker =
            !widget.fullscreen && _pickerOpen && constraints.maxWidth >= 820;
        final formColumn = Column(
          key: const Key('adjust-order-sheet'),
          children: [
            _header(theme),
            Expanded(child: _list(theme)),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.max(168, constraints.maxHeight * 0.46),
              ),
              child: SingleChildScrollView(
                child: _footer(
                  theme,
                  showSidePicker ? constraints.maxWidth * 0.5 : constraints.maxWidth,
                ),
              ),
            ),
          ],
        );
        if (!showSidePicker) return formColumn;
        final taken = {
          ...widget.lines.map((line) => line.productId),
          ..._extras.map((extra) => extra.productId),
        };
        final ctxInfo = _pickerContextFor(_pickerReplacesLineId);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: formColumn),
            VerticalDivider(width: 1, thickness: 1, color: theme.borderSubtle),
            Expanded(
              child: AdjustmentCatalogPickerPanel(
                embedded: true,
                ownerId: widget.lines.first.ownerId,
                currency: widget.lines.first.amountCurrencyLabel,
                excludedIds: taken,
                originalSubtotal: _originalSubtotal,
                currentProposedSubtotal: _currentProposedSubtotal,
                targetProductId: ctxInfo.targetProductId,
                targetName: ctxInfo.targetName,
                targetSku: ctxInfo.targetSku,
                missingUnits: ctxInfo.missingUnits,
                missingValue: ctxInfo.missingValue,
                onClose: () => setState(() {
                  _pickerOpen = false;
                  _pickerReplacesLineId = null;
                }),
                onConfirm: (sel) => _applyConfirmedSelection(
                  sel,
                  replacesLineId: _pickerReplacesLineId,
                ),
              ),
            ),
          ],
        );
      },
    );
    if (!widget.fullscreen) {
      return Material(color: theme.dialogSurface, child: body);
    }
    return Scaffold(
      backgroundColor: theme.dialogSurface,
      resizeToAvoidBottomInset: true,
      body: SafeArea(child: body),
    );
  }

  Widget _header(B2BThemeExtension theme) {
    final line = widget.lines.first;
    final ref = line.id.length <= 8 ? line.id : line.id.substring(0, 8);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Solicitar ajuste a B2B',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Ref. $ref · B2B Conecta',
                  style: TextStyle(color: theme.textSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Cerrar',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: LucideIcon(LucideGlyph.close, size: 20, color: theme.textPrimary),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
        ],
      ),
    );
  }

  Widget _list(B2BThemeExtension theme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: _textAction(
            theme,
            key: const Key('adjust-catalog'),
            icon: LucideGlyph.plus,
            label: 'Agregar de mi catálogo',
            onPressed: () => _addFromCatalog(),
          ),
        ),
        const SizedBox(height: 8),
        for (final line in widget.lines) ...[
          _orderLine(theme, line),
          const SizedBox(height: 8),
        ],
        for (final extra in _extras) ...[
          _extraCard(theme, extra),
          const SizedBox(height: 8),
        ],
            TextField(
          controller: _note,
          maxLength: 500,
          minLines: 1,
          maxLines: 3,
          style: TextStyle(color: theme.textPrimary),
          decoration: _fieldDecoration(theme, 'Motivo para Administración'),
        ),
      ],
    );
  }

  Widget _orderLine(
    B2BThemeExtension theme,
    TransactionRequestModel line,
  ) {
    final history = _histories[line.id]!;
    final unit = line.cantidad == 0 ? 0.0 : line.precioTotal / line.cantidad;
    final qty = int.tryParse(history.text.trim());
    final subtotal = qty == null ? null : qty * unit;
    final live = adjustmentLiveError(
      added: false,
      requested: line.cantidad,
      text: history.text,
    );
    final finalError = adjustmentFinalError(
      added: false,
      requested: line.cantidad,
      text: history.text,
    );
    final error = live ??
        (_touched.contains(line.id) || _revealErrors ? finalError : null);
    final status = _lineStatus(qty, line.cantidad);
    return _card(
      theme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _identity(
            theme,
            image: productCoverImageUrl(line.productImageUrls),
            name: line.etiquetaProductoAliado,
            sku: line.productSku,
          ),
          if (line.sourceSupplier != null) ...[
            const SizedBox(height: 6),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.brandContainer.withOpacity(0.55),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  CatalogSellerIdentity.sourceSupplierLabel(
                    line.sourceSupplier!,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: theme.textSecondary,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _meta(theme, 'Solicitadas', '${line.cantidad}'),
              _meta(
                theme,
                'Precio',
                '${formatRefAmount(unit)} ${line.amountCurrencyLabel}',
              ),
              _meta(
                theme,
                'Subtotal',
                subtotal == null
                    ? '—'
                    : '${formatRefAmount(subtotal)} ${line.amountCurrencyLabel}',
              ),
              _status(theme, status.$1, status.$2, status.$3),
            ],
          ),
          const SizedBox(height: 8),
          _stepper(
            theme,
            id: line.id,
            history: history,
            error: error,
            onMinus: () => _step(line.id, -1, min: 0, max: line.cantidad),
            onPlus: () => _step(line.id, 1, min: 0, max: line.cantidad),
            onChanged: (value) => _write(line.id, value, remember: false),
          ),
          Wrap(
            spacing: 4,
            runSpacing: 0,
            children: [
              _textAction(
                theme,
                key: Key('adjust-agotado-${line.id}'),
                icon: LucideGlyph.package,
                label: 'Agotado',
                onPressed: () => _write(line.id, '0', remember: true),
              ),
              _textAction(
                theme,
                key: Key('adjust-undo-${line.id}'),
                icon: LucideGlyph.refreshCw,
                label: 'Deshacer',
                onPressed: history.undo.isEmpty
                    ? null
                    : () {
                        history.revert();
                        _write(line.id, history.text, remember: false);
                      },
              ),
              if (qty != null && qty < line.cantidad)
                _textAction(
                  theme,
                  key: Key('adjust-alternative-${line.id}'),
                  icon: LucideGlyph.search,
                  label: 'Buscar alternativa',
                  onPressed: () => _addFromCatalog(replaces: line.id),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _extraCard(B2BThemeExtension theme, _ExtraLine extra) {
    final quoted = _quotedItem(extra.productId);
    final qty = int.tryParse(extra.history.text.trim());
    final unit = (quoted?['unit'] as num?)?.toDouble() ?? extra.catalogPrice;
    final subtotal = qty == null ? null : qty * unit;
    final currency = widget.lines.first.amountCurrencyLabel;
    final live = adjustmentLiveError(added: true, requested: 1, text: extra.history.text);
    final finalError =
        adjustmentFinalError(added: true, requested: 1, text: extra.history.text);
    final error = live ??
        (_touched.contains(extra.productId) || _revealErrors ? finalError : null);
    final substitute = extra.replaces != null;
    final replaced = substitute
        ? widget.lines.where((line) => line.id == extra.replaces).firstOrNull
        : null;
    return _card(
      theme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _identity(theme, image: extra.image, name: extra.name, sku: extra.sku),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _meta(theme, 'Precio', '${formatRefAmount(unit)} $currency'),
              _meta(theme, 'Stock', '${extra.stock}'),
              _meta(
                theme,
                'Subtotal',
                subtotal == null ? '—' : '${formatRefAmount(subtotal)} $currency',
              ),
              _status(
                theme,
                substitute ? 'Sustitución' : 'Complemento',
                substitute ? LucideGlyph.arrowLeftRight : LucideGlyph.plus,
                theme.brand,
              ),
            ],
          ),
          if (replaced != null) ...[
            const SizedBox(height: 4),
            Text(
              'Reemplaza a ${replaced.etiquetaProductoAliado}',
              style: TextStyle(color: theme.textSecondary, fontSize: 12),
            ),
          ],
          const SizedBox(height: 8),
          _stepper(
            theme,
            id: extra.productId,
            history: extra.history,
            error: error,
            onMinus: () => _step(extra.productId, -1, min: 1, max: math.max(1, extra.stock)),
            onPlus: () => _step(extra.productId, 1, min: 1, max: math.max(1, extra.stock)),
            onChanged: (value) {
              extra.history.text = value;
              _schedule();
            },
          ),
          Wrap(
            children: [
              _textAction(
                theme,
                icon: LucideGlyph.refreshCw,
                label: 'Deshacer',
                onPressed: extra.history.undo.isEmpty
                    ? null
                    : () {
                        extra.history.revert();
                        _silent = true;
                        _controllers[extra.productId]!.text = extra.history.text;
                        _silent = false;
                        _schedule();
                      },
              ),
              _textAction(
                theme,
                icon: LucideGlyph.trash2,
                label: 'Quitar',
                onPressed: () {
                  final controller = _controllers.remove(extra.productId);
                  final node = _focus.remove(extra.productId);
                  setState(() => _extras.remove(extra));
                  _schedule();
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    controller?.dispose();
                    node?.dispose();
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _footer(B2BThemeExtension theme, double width) {
    final snap = _snapshot;
    final issues = _currentIssues(snap);
    final minIssues = _currentMinimumIssues(snap);
    final current = adjustmentQuoteIsCurrent(
      quote: _quote,
      quoteKey: _quoteKey,
      draftKey: snap.key,
    );
    final block = adjustmentSendBlock(
      fieldErrors: !snap.valid,
      hasChange: snap.hasChange,
      quoting: _quoting,
      quoteCurrent: current,
      issues: issues,
    );
    final currency = widget.lines.first.amountCurrencyLabel;
    final original = widget.lines.fold<double>(0, (sum, line) => sum + line.precioTotal);
    final reviewed = current ? reviewedProductSubtotal(_quote) : null;
    final subtotal = reviewed ?? snap.productSubtotal;
    final variation = subtotal - original;
    final shipping = widget.lines.first;
    final narrow = width < 560;
    return Material(
      color: theme.surfaceCard,
      child: Container(
        key: const Key('adjust-footer'),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: theme.borderSubtle)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                _meta(theme, 'Unidades', '${snap.valid ? snap.units : '—'}'),
                _meta(
                  theme,
                  'Subtotal original',
                  '${formatRefAmount(original)} $currency',
                ),
                _meta(
                  theme,
                  'Subtotal propuesto',
                  '${formatRefAmount(subtotal)} $currency',
                ),
                _meta(
                  theme,
                  'Diferencia',
                  '${variation >= 0 ? '+' : ''}${formatRefAmount(variation)} $currency',
                ),
                if (shipping.esPedidoHistoricoPreMediacion)
                  _meta(theme, 'Flete', shipping.shippingSummaryLabel),
              ],
            ),
            if (current && issues.isEmpty && minIssues.isEmpty)
              _banner(theme, theme.successBg, theme.successFg, LucideGlyph.check, 'Mínimos cubiertos'),
            for (final issue in minIssues)
              _banner(theme, theme.warningBg, theme.warningFg, LucideGlyph.triangleAlert, '$issue B2B revisará este faltante.'),
            for (final issue in issues)
              _banner(theme, theme.warningBg, theme.warningFg, LucideGlyph.triangleAlert, issue),
            if (_quoteError != null && block != null)
              _banner(theme, theme.warningBg, theme.warningFg, LucideGlyph.triangleAlert, _quoteError!),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                _textAction(
                  theme,
                  key: const Key('adjust-reset'),
                  icon: LucideGlyph.refreshCw,
                  label: 'Restablecer',
                  onPressed: _sending ? null : _reset,
                ),
                SizedBox(
                  width: narrow ? double.infinity : null,
                  child: FilledButton(
                    key: const Key('adjust-send'),
                    onPressed: block != null || _sending ? null : _send,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(
                      _sending ? 'Enviando…' : 'Solicitar ajuste a B2B',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            if (block != null) ...[
              const SizedBox(height: 6),
              Text(
                block,
                key: const Key('adjust-block'),
                style: TextStyle(color: theme.textSecondary, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stepper(
    B2BThemeExtension theme, {
    required String id,
    required QtyFieldHistory history,
    required String? error,
    required VoidCallback onMinus,
    required VoidCallback onPlus,
    required ValueChanged<String> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _iconAction(theme, LucideGlyph.minus, 'Reducir', onMinus),
            const SizedBox(width: 8),
            SizedBox(
              width: 88,
              child: TextField(
                key: Key('adjust-qty-$id'),
                controller: _controllers[id],
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700),
                decoration: _fieldDecoration(theme, 'Cantidad').copyWith(
                  errorText: null,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                ),
                focusNode: _focus[id],
                onChanged: (value) {
                  if (_silent) return;
                  onChanged(value);
                },
              ),
            ),
            const SizedBox(width: 8),
            _iconAction(theme, LucideGlyph.plus, 'Aumentar', onPlus),
          ],
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              error,
              key: Key('adjust-error-$id'),
              style: TextStyle(color: theme.warningFg, fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _identity(
    B2BThemeExtension theme, {
    required String? image,
    required String name,
    required String? sku,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _photo(theme, image),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                sku == null || sku.trim().isEmpty ? 'Sin SKU' : 'SKU $sku',
                style: TextStyle(color: theme.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _photo(B2BThemeExtension theme, String? image) {
    final url = image?.trim();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 56,
        height: 56,
        color: theme.surfaceSubtle,
        child: url == null || url.isEmpty
            ? LucideIcon(LucideGlyph.image, size: 22, color: theme.textMuted)
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    LucideIcon(LucideGlyph.imageOff, size: 22, color: theme.textMuted),
              ),
      ),
    );
  }

  Widget _card(B2BThemeExtension theme, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: child,
    );
  }

  Widget _meta(B2BThemeExtension theme, String label, String value) {
    return Text.rich(
      TextSpan(
        text: '$label ',
        style: TextStyle(color: theme.textSecondary, fontSize: 12),
        children: [
          TextSpan(
            text: value,
            style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  (String, LucideGlyph, Color) _lineStatus(int? qty, int requested) {
    final theme = B2BThemeExtension.of(context);
    if (qty == null) return ('Pendiente', LucideGlyph.pencil, theme.textSecondary);
    if (qty == 0) return ('Agotado', LucideGlyph.package, theme.warningFg);
    if (qty == requested) return ('Sin cambios', LucideGlyph.check, theme.successFg);
    return ('Reducida', LucideGlyph.trendingDown, theme.warningFg);
  }

  Widget _status(B2BThemeExtension theme, String label, LucideGlyph icon, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LucideIcon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      ],
    );
  }

  Widget _banner(
    B2BThemeExtension theme,
    Color background,
    Color foreground,
    LucideGlyph icon,
    String text,
  ) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LucideIcon(icon, size: 16, color: foreground),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(color: foreground, fontSize: 12))),
        ],
      ),
    );
  }

  Widget _textAction(
    B2BThemeExtension theme, {
    Key? key,
    required LucideGlyph icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return TextButton.icon(
      key: key,
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: theme.brand,
        minimumSize: const Size(48, 48),
      ),
      icon: LucideIcon(icon, size: 16, color: theme.brand),
      label: Text(label),
    );
  }

  Widget _iconAction(
    B2BThemeExtension theme,
    LucideGlyph icon,
    String tooltip,
    VoidCallback onPressed,
  ) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: LucideIcon(icon, size: 18, color: theme.textPrimary),
    );
  }

  InputDecoration _fieldDecoration(B2BThemeExtension theme, String hint) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: theme.borderSubtle),
    );
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: theme.inputFill,
      hintStyle: TextStyle(color: theme.textMuted),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: theme.brand, width: 1.5),
      ),
    );
  }
}
