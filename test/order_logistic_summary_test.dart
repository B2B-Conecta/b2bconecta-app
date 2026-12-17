import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/order_logistic_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _line({
  required String id,
  required String ownerId,
  required String status,
  DateTime? createdAt,
}) {
  return TransactionRequestModel(
    id: id,
    aliadoId: 'aliado-1',
    productId: 'p-$id',
    ownerId: ownerId,
    status: status,
    cantidad: 1,
    precioUnitarioProveedor: 8,
    precioUnitarioAliado: 10,
    precioTotal: 10,
    precioBaseAliadoTotal: 10,
    createdAt: createdAt,
  );
}

void main() {
  test('#50CF4F12-like: one provider with stage discrepancy', () {
    final lines = [
      _line(
          id: 'fc52',
          ownerId: 'c1000001',
          status: TransactionRequestStatus.entregado),
      _line(
          id: 'be87',
          ownerId: 'c1000001',
          status: TransactionRequestStatus.pendiente),
      _line(
          id: '5e7f',
          ownerId: 'c1000001',
          status: TransactionRequestStatus.pendiente),
    ];
    expect(orderLinesByProvider(lines), hasLength(1));
    final s = orderLogisticSummary(lines);
    expect(s.hasStageDiscrepancy, isTrue);
    expect(s.isPartialDelivery, isFalse);
    expect(s.labelForRole(AppHomeRole.administrador), 'Seguimiento por revisar');
    expect(s.labelForRole(AppHomeRole.aliado), 'En curso');
    expect(s.labelForRole(AppHomeRole.importador), 'En curso');
  });

  test('two providers: one delivered → Entrega parcial', () {
    final lines = [
      _line(
          id: 'a1',
          ownerId: 'imp-1',
          status: TransactionRequestStatus.entregado),
      _line(
          id: 'a2',
          ownerId: 'imp-1',
          status: TransactionRequestStatus.entregado),
      _line(
          id: 'b1',
          ownerId: 'imp-2',
          status: TransactionRequestStatus.enTransito),
    ];
    final s = orderLogisticSummary(lines);
    expect(s.isPartialDelivery, isTrue);
    expect(
      s.labelForRole(AppHomeRole.administrador, compact: true),
      'Entrega parcial · 1/2',
    );
  });

  test('two providers in different stages → En curso', () {
    final lines = [
      _line(
          id: 'a1',
          ownerId: 'imp-1',
          status: TransactionRequestStatus.enPreparacion),
      _line(
          id: 'b1',
          ownerId: 'imp-2',
          status: TransactionRequestStatus.enTransito),
    ];
    expect(orderLogisticSummary(lines).label, 'En curso');
  });

  test('createdDateLabel uses earliest created_at', () {
    final lines = [
      _line(
        id: 'later',
        ownerId: 'imp-1',
        status: TransactionRequestStatus.pendiente,
        createdAt: DateTime.utc(2026, 12, 15, 20),
      ),
      _line(
        id: 'earlier',
        ownerId: 'imp-1',
        status: TransactionRequestStatus.pendiente,
        createdAt: DateTime.utc(2026, 12, 15, 18, 50),
      ),
    ];
    final entry = OrderListEntry(lines);
    expect(entry.createdDateLabel, '15/12/2026');
  });
}
