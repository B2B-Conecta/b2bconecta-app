import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/orders/shared/order_message_audience.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_message_model.dart';

void main() {
  test('default audience routes merchants to private admin channels', () {
    expect(
      OrderMessageAudience.defaultForAuthorRole('aliado'),
      OrderMessageAudience.adminAliado,
    );
    expect(
      OrderMessageAudience.defaultForAuthorRole('importador'),
      OrderMessageAudience.adminImportador,
    );
    expect(
      OrderMessageAudience.defaultForAuthorRole('administrador'),
      OrderMessageAudience.adminAliado,
    );
  });

  test('compose normalizes shared to private channels', () {
    expect(
      OrderMessageAudience.normalizeForCompose(
        OrderMessageAudience.shared,
        'administrador',
      ),
      OrderMessageAudience.adminAliado,
    );
    expect(
      OrderMessageAudience.normalizeForCompose(
        OrderMessageAudience.shared,
        'importador',
      ),
      OrderMessageAudience.adminImportador,
    );
    expect(
      OrderMessageAudience.selectableForCompose,
      isNot(contains(OrderMessageAudience.shared)),
    );
  });

  test('message model parses audience and private flag', () {
    final m = TransactionRequestMessageModel.fromJson({
      'id': '1',
      'transaction_request_id': '2',
      'author_id': '3',
      'author_role': 'administrador',
      'body': 'hola',
      'audience': 'admin_importador',
    });
    expect(m.audience, OrderMessageAudience.adminImportador);
    expect(m.isPrivateAdminChannel, isTrue);

    final legacy = TransactionRequestMessageModel.fromJson({
      'id': '4',
      'transaction_request_id': '2',
      'author_id': '3',
      'author_role': 'administrador',
      'body': 'legado',
      'audience': 'shared',
    });
    expect(legacy.audience, OrderMessageAudience.shared);
    expect(legacy.isPrivateAdminChannel, isFalse);
  });
}
