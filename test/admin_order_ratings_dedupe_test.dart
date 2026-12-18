import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_ratings_section.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

TransactionRequestModel _line({
  required String id,
  required String ownerId,
  required String aliadoId,
  String? ownerName,
  DateTime? experienceAt,
}) {
  return TransactionRequestModel(
    id: id,
    productId: 'prod-$id',
    aliadoId: aliadoId,
    ownerId: ownerId,
    cantidad: 1,
    precioUnitarioProveedor: 10,
    precioUnitarioAliado: 12,
    precioTotal: 12,
    precioBaseAliadoTotal: 12,
    status: TransactionRequestStatus.entregado,
    checkoutGroupId: 'd07ea253-0000-0000-0000-000000000001',
    ownerBusinessName: ownerName,
    aliadoExperienceSubmittedAt: experienceAt,
  );
}

void main() {
  group('AdminOrderRatingsSection.ratingAnchors', () {
    test('collapses two lines of the same provider into one relation', () {
      final lines = [
        _line(
          id: '11111111-1111-1111-1111-111111111111',
          ownerId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
          aliadoId: 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
          ownerName: 'Proveedor A',
        ),
        _line(
          id: '22222222-2222-2222-2222-222222222222',
          ownerId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
          aliadoId: 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
          ownerName: 'Proveedor A',
        ),
      ];
      final anchors = AdminOrderRatingsSection.ratingAnchors(lines);
      expect(anchors, hasLength(1));
      expect(anchors.single.ownerId, lines.first.ownerId);
    });

    test('keeps one relation per provider when multi-importer', () {
      final lines = [
        _line(
          id: '11111111-1111-1111-1111-111111111111',
          ownerId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
          aliadoId: 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
          ownerName: 'Proveedor A',
        ),
        _line(
          id: '22222222-2222-2222-2222-222222222222',
          ownerId: 'cccccccc-cccc-cccc-cccc-cccccccccccc',
          aliadoId: 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
          ownerName: 'Proveedor B',
        ),
      ];
      final anchors = AdminOrderRatingsSection.ratingAnchors(lines);
      expect(anchors, hasLength(2));
      expect(
        anchors.map((a) => a.ownerBusinessName).toSet(),
        {'Proveedor A', 'Proveedor B'},
      );
    });
  });
}
