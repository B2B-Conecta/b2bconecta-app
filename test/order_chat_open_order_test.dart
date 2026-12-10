import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _order({
  required String id,
  String aliadoId = 'aliado-1',
  String ownerId = 'imp-1',
  String? checkoutGroupId,
}) {
  return TransactionRequestModel(
    id: id,
    aliadoId: aliadoId,
    productId: 'p-$id',
    ownerId: ownerId,
    status: TransactionRequestStatus.entregado,
    cantidad: 1,
    precioUnitarioProveedor: 1,
    precioUnitarioAliado: 1,
    precioTotal: 1,
    precioBaseAliadoTotal: 1,
    checkoutGroupId: checkoutGroupId,
  );
}

void main() {
  test('grouped admin chat opens the checkout detail', () {
    final order = _order(id: 'line-1', checkoutGroupId: 'cart-9');
    expect(
      orderChatDestinationId(
        role: AppHomeRole.administrador,
        order: order,
        requestIds: const ['line-1', 'line-2'],
      ),
      'cart-9',
    );
  });

  test('retailer chat keeps the thread line so the grouped card can expand',
      () {
    final order = _order(id: 'line-1', checkoutGroupId: 'cart-9');
    expect(
      orderChatDestinationId(
        role: AppHomeRole.aliado,
        order: order,
        requestIds: const ['line-1', 'line-2'],
      ),
      'line-1',
    );
  });

  test('single request uses its own id', () {
    final order = _order(id: 'line-1', checkoutGroupId: 'cart-9');
    expect(
      orderChatDestinationId(
        role: AppHomeRole.administrador,
        order: order,
        requestIds: const ['line-1'],
      ),
      'line-1',
    );
  });

  test('retailer access stays on the owning store', () {
    final order = _order(id: 'line-1');
    expect(
      orderChatVisibleToRole(
        order: order,
        role: AppHomeRole.aliado,
        userId: 'aliado-1',
      ),
      isTrue,
    );
    expect(
      orderChatVisibleToRole(
        order: order,
        role: AppHomeRole.aliado,
        userId: 'other-store',
      ),
      isFalse,
    );
    expect(
      orderChatVisibleToRole(
        order: order,
        role: AppHomeRole.administrador,
        userId: 'admin-1',
      ),
      isTrue,
    );
  });

  testWidgets('chat surfaces close without a fixed pop count', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        home: const Scaffold(body: Text('Pedidos')),
      ),
    );

    navKey.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: orderChatInboxRouteName),
        builder: (_) => const Scaffold(body: Text('Bandeja')),
      ),
    );
    await tester.pumpAndSettle();
    navKey.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: orderChatConversationRouteName),
        builder: (_) => const Scaffold(body: Text('Conversación')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Conversación'), findsOneWidget);

    dismissOrderChatPresentation(
      navigator: navKey.currentState!,
      presentation: OrderChatPresentation.page,
      returnToSourceOrder: false,
    );
    await tester.pumpAndSettle();
    expect(find.text('Conversación'), findsNothing);
    expect(find.text('Bandeja'), findsNothing);
    expect(find.text('Pedidos'), findsOneWidget);

    navKey.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: orderChatInboxRouteName),
        builder: (_) => const Scaffold(body: Text('Bandeja')),
      ),
    );
    await tester.pumpAndSettle();
    dismissOrderChatPresentation(
      navigator: navKey.currentState!,
      presentation: OrderChatPresentation.embedded,
      returnToSourceOrder: false,
    );
    await tester.pumpAndSettle();
    expect(find.text('Bandeja'), findsNothing);
    expect(find.text('Pedidos'), findsOneWidget);

    navKey.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'order-detail'),
        builder: (_) => const Scaffold(body: Text('Ficha')),
      ),
    );
    await tester.pumpAndSettle();
    navKey.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: orderChatPageRouteName),
        builder: (_) => const Scaffold(body: Text('Chat del pedido')),
      ),
    );
    await tester.pumpAndSettle();
    dismissOrderChatPresentation(
      navigator: navKey.currentState!,
      presentation: OrderChatPresentation.page,
      returnToSourceOrder: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('Chat del pedido'), findsNothing);
    expect(find.text('Ficha'), findsOneWidget);
  });
}
