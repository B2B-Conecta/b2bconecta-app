/// Cálculo local del borrador «Ajustar pedido».
/// La cotización del servidor sigue siendo la autoridad para enviar.
class QtyFieldHistory {
  QtyFieldHistory(this.text);

  String text;
  final List<String> undo = [];

  void replace(String next) {
    if (next == text) return;
    undo.add(text);
    text = next;
  }

  bool revert() {
    if (undo.isEmpty) return false;
    text = undo.removeLast();
    return true;
  }
}

class AdjustmentLineSeed {
  const AdjustmentLineSeed({
    required this.id,
    required this.requested,
    required this.unit,
  });

  final String id;
  final int requested;
  final double unit;
}

class AdjustmentExtraSeed {
  const AdjustmentExtraSeed({
    required this.productId,
    required this.text,
    this.replaces,
  });

  final String productId;
  final String text;
  final String? replaces;
}

class AdjustmentCompose {
  const AdjustmentCompose({
    required this.quantities,
    required this.additions,
    required this.key,
    required this.hasChange,
    required this.units,
    required this.productSubtotal,
    required this.errors,
  });

  final Map<String, int> quantities;
  final Map<String, dynamic> additions;
  final String key;
  final bool hasChange;
  final int units;
  final double productSubtotal;
  final Map<String, String> errors;

  bool get valid => errors.isEmpty;
}

String? adjustmentLiveError({
  required bool added,
  required int requested,
  required String text,
}) {
  if (text.trim().isEmpty) return null;
  return _rangeError(added: added, requested: requested, text: text);
}

String? adjustmentFinalError({
  required bool added,
  required int requested,
  required String text,
}) {
  if (text.trim().isEmpty) return 'Indica la cantidad.';
  return _rangeError(added: added, requested: requested, text: text);
}

String? _rangeError({
  required bool added,
  required int requested,
  required String text,
}) {
  final qty = int.tryParse(text.trim());
  if (qty == null) return 'Ingresa un número entero.';
  if (added) {
    if (qty < 1) return 'La cantidad mínima es 1.';
    return null;
  }
  if (qty < 0) return 'La cantidad no puede ser negativa.';
  if (qty > requested) return 'No puede superar las $requested solicitadas.';
  return null;
}

AdjustmentCompose composeAdjustment({
  required List<AdjustmentLineSeed> lines,
  required Map<String, String> texts,
  required List<AdjustmentExtraSeed> extras,
}) {
  final errors = <String, String>{};
  final quantities = <String, int>{};
  final additions = <String, dynamic>{};
  var units = 0;
  var subtotal = 0.0;
  var changed = false;

  for (final line in lines) {
    final text = texts[line.id] ?? '';
    final error = adjustmentFinalError(
      added: false,
      requested: line.requested,
      text: text,
    );
    if (error != null) {
      errors[line.id] = error;
      continue;
    }
    final qty = int.parse(text.trim());
    units += qty;
    subtotal += qty * line.unit;
    if (qty != line.requested) {
      quantities[line.id] = qty;
      changed = true;
    }
  }

  for (final extra in extras) {
    final error = adjustmentFinalError(
      added: true,
      requested: 1,
      text: extra.text,
    );
    if (error != null) {
      errors[extra.productId] = error;
      continue;
    }
    final qty = int.parse(extra.text.trim());
    units += qty;
    changed = true;
    final replaces = extra.replaces?.trim();
    additions[extra.productId] = replaces == null || replaces.isEmpty
        ? qty
        : <String, dynamic>{'qty': qty, 'replaces': replaces};
  }

  final qKeys = quantities.keys.toList()..sort();
  final aKeys = additions.keys.toList()..sort();
  final key = [
    qKeys.map((id) => '$id:${quantities[id]}').join(','),
    aKeys.map((id) {
      final value = additions[id];
      if (value is Map) return '$id:${value['qty']}@${value['replaces']}';
      return '$id:$value';
    }).join(','),
  ].join('|');

  return AdjustmentCompose(
    quantities: quantities,
    additions: additions,
    key: key,
    hasChange: changed,
    units: units,
    productSubtotal: subtotal,
    errors: errors,
  );
}

bool adjustmentQuoteIsCurrent({
  required Map<String, dynamic>? quote,
  required String? quoteKey,
  required String draftKey,
}) {
  if (quote == null || quoteKey != draftKey) return false;
  final issues = quote['issues'];
  return issues is List && issues.isEmpty;
}

String? adjustmentSendBlock({
  required bool fieldErrors,
  required bool hasChange,
  required bool quoting,
  required bool quoteCurrent,
  required List<String> issues,
}) {
  if (fieldErrors) return 'Revisa las cantidades marcadas.';
  if (!hasChange) return 'No hay cambios respecto al pedido.';
  if (quoting) return 'Actualizando la cotización…';
  if (issues.isNotEmpty) return issues.join(' ');
  if (!quoteCurrent) return 'La cotización no corresponde a este borrador.';
  return null;
}

double? reviewedProductSubtotal(Map<String, dynamic>? quote) {
  final value = quote?['subtotal'];
  if (value is num) return value.toDouble();
  return null;
}

String adjustmentItemKind(Map<dynamic, dynamic> item) {
  final kind = item['kind']?.toString();
  if (kind == 'substitute' || item['replaces'] != null) return 'substitute';
  return 'complement';
}
