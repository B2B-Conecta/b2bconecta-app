import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/orders/shared/order_adjustment_draft.dart';

void main() {
  const lineA = AdjustmentLineSeed(id: 'a', requested: 4, unit: 10);
  const lineB = AdjustmentLineSeed(id: 'b', requested: 3, unit: 5);

  AdjustmentCompose draft({
    String a = '4',
    String b = '3',
    List<AdjustmentExtraSeed> extras = const [],
  }) {
    return composeAdjustment(
      lines: const [lineA, lineB],
      texts: {'a': a, 'b': b},
      extras: extras,
    );
  }

  test('reducir una línea conserva la otra', () {
    final snap = draft(a: '2');
    expect(snap.quantities, {'a': 2});
    expect(snap.units, 5);
    expect(snap.productSubtotal, 35);
    expect(snap.hasChange, isTrue);
    expect(snap.errors, isEmpty);
  });

  test('el campo vacío es intermedio y el valor final vacío es inválido', () {
    expect(
      adjustmentLiveError(added: false, requested: 4, text: ''),
      isNull,
    );
    expect(
      adjustmentFinalError(added: false, requested: 4, text: ''),
      'Indica la cantidad.',
    );
    expect(draft(a: '').errors['a'], 'Indica la cantidad.');
  });

  test('una cantidad mayor a la solicitada se marca junto al control', () {
    expect(
      adjustmentLiveError(added: false, requested: 4, text: '9'),
      'No puede superar las 4 solicitadas.',
    );
  });

  test('agotado, deshacer y restablecer', () {
    final history = QtyFieldHistory('4');
    history.replace('0');
    expect(history.text, '0');
    expect(history.revert(), isTrue);
    expect(history.text, '4');
    history.replace('1');
    history.replace('4');
    expect(history.text, '4');
    expect(draft(a: '4', b: '3').hasChange, isFalse);
  });

  test('complemento y sustitución no comparten la misma forma', () {
    final complement = draft(
      extras: const [AdjustmentExtraSeed(productId: 'p', text: '2')],
    );
    expect(complement.additions['p'], 2);
    final substitute = draft(
      a: '0',
      extras: const [
        AdjustmentExtraSeed(productId: 'p', text: '1', replaces: 'a'),
      ],
    );
    expect(substitute.additions['p'], {'qty': 1, 'replaces': 'a'});
    expect(adjustmentItemKind({'kind': 'substitute', 'replaces': 'a'}), 'substitute');
    expect(adjustmentItemKind({'qty': 1}), 'complement');
  });

  test('una cotización vieja no habilita el envío', () {
    final snap = draft(a: '2');
    expect(
      adjustmentQuoteIsCurrent(quote: const {'issues': []}, quoteKey: 'vieja', draftKey: snap.key),
      isFalse,
    );
    expect(
      adjustmentSendBlock(
        fieldErrors: false,
        hasChange: true,
        quoting: false,
        quoteCurrent: false,
        issues: const [],
      ),
      'La cotización no corresponde a este borrador.',
    );
  });

  test('el subtotal aceptado es el subtotal revisado', () {
    const quote = {'subtotal': 42.5, 'issues': <String>[]};
    expect(reviewedProductSubtotal(quote), 42.5);
    expect(
      adjustmentSendBlock(
        fieldErrors: false,
        hasChange: true,
        quoting: false,
        quoteCurrent: true,
        issues: const [],
      ),
      isNull,
    );
  });

  test('los faltantes de mínimo bloquean el envío', () {
    expect(
      adjustmentSendBlock(
        fieldErrors: false,
        hasChange: true,
        quoting: false,
        quoteCurrent: false,
        issues: const ['Faltan 2 unidades.'],
      ),
      'Faltan 2 unidades.',
    );
  });
}
