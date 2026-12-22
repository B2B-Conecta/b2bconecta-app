import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/direct_admin/direct_admin_inbox.dart';
import 'package:motolink_pro_app/features/orders/shared/chat_inbox_visibility.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_inbox_sheet.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_thread.dart';
import 'package:motolink_pro_app/features/orders/shared/order_message_audience.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_message_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

TransactionRequestModel _line({
  required String id,
  required String checkoutGroupId,
  required String aliadoId,
  required String aliadoName,
  required String ownerId,
  required String importerName,
  required String productName,
  String status = TransactionRequestStatus.enPreparacion,
  DateTime? updatedAt,
}) {
  return TransactionRequestModel(
    id: id,
    productId: 'prod-$id',
    aliadoId: aliadoId,
    ownerId: ownerId,
    cantidad: 2,
    precioUnitarioProveedor: 10,
    precioUnitarioAliado: 12,
    precioTotal: 24,
    precioBaseAliadoTotal: 24,
    status: status,
    productName: productName,
    ownerBusinessName: importerName,
    aliadoBusinessName: aliadoName,
    checkoutGroupId: checkoutGroupId,
    createdAt: updatedAt ?? DateTime.utc(2026, 12, 16, 12),
    updatedAt: updatedAt ?? DateTime.utc(2026, 12, 16, 12),
  );
}

List<TransactionRequestModel> _twoSupplierOrder() => [
      _line(
        id: 'line-a1',
        checkoutGroupId: '50cf4f12-0000-4000-8000-000000000001',
        aliadoId: 'aliado-ruices',
        aliadoName: 'Taller Moto Ruices C.A.',
        ownerId: 'imp-delta',
        importerName: 'Repuestos Delta Caracas C.A.',
        productName: 'Pastillas freno Ferodo',
      ),
      _line(
        id: 'line-b1',
        checkoutGroupId: '50cf4f12-0000-4000-8000-000000000001',
        aliadoId: 'aliado-ruices',
        aliadoName: 'Taller Moto Ruices C.A.',
        ownerId: 'imp-valencia',
        importerName: 'Importadora Valencia C.A.',
        productName: 'Cable acelerador 1.35 m',
      ),
    ];

ThemeData _themed(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    extensions: [isDark ? B2BThemeExtension.dark : B2BThemeExtension.light],
  );
}

Widget _wrap({
  required Widget child,
  Brightness brightness = Brightness.light,
}) {
  return MaterialApp(
    theme: _themed(brightness),
    home: Scaffold(body: child),
  );
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  group('Canonical inbox visibility keys & multi-supplier row splitting', () {
    test('OrderChatThread.inboxVisibilityKey aligns with DB trigger keys', () {
      final orders = _twoSupplierOrder();
      final adminThreads = orderChatThreadsFromOrders(
        orders,
        role: AppHomeRole.administrador,
      );
      expect(adminThreads, hasLength(3));

      final retailer = adminThreads.firstWhere(
        (t) => t.audience == OrderMessageAudience.adminAliado,
      );
      final delta = adminThreads.firstWhere(
        (t) =>
            t.audience == OrderMessageAudience.adminImportador &&
            t.counterpartId == 'imp-delta',
      );
      final valencia = adminThreads.firstWhere(
        (t) =>
            t.audience == OrderMessageAudience.adminImportador &&
            t.counterpartId == 'imp-valencia',
      );

      expect(
        retailer.inboxVisibilityKey(AppHomeRole.administrador),
        '50cf4f12-0000-4000-8000-000000000001|admin_aliado|aliado-ruices',
      );
      expect(
        delta.inboxVisibilityKey(AppHomeRole.administrador),
        '50cf4f12-0000-4000-8000-000000000001|admin_importador|imp-delta',
      );
      expect(
        valencia.inboxVisibilityKey(AppHomeRole.administrador),
        '50cf4f12-0000-4000-8000-000000000001|admin_importador|imp-valencia',
      );

      final aliadoThreads = orderChatThreadsFromOrders(
        orders,
        role: AppHomeRole.aliado,
      );
      expect(aliadoThreads, hasLength(1));
      expect(
        aliadoThreads.single.inboxVisibilityKey(AppHomeRole.aliado),
        '50cf4f12-0000-4000-8000-000000000001|aliado|aliado-ruices',
      );
      expect(
        aliadoThreads.single.requestIds,
        unorderedEquals(['line-a1', 'line-b1']),
      );

      final impThreads = orderChatThreadsFromOrders(
        [orders.last],
        role: AppHomeRole.importador,
      );
      expect(
        impThreads.single.inboxVisibilityKey(AppHomeRole.importador),
        '50cf4f12-0000-4000-8000-000000000001|importador|imp-valencia',
      );
    });

    test(
      'hiding ONE supplier in multi-supplier order splits active vs hidden rows without duplicating threads or losing order access',
      () {
        final orders = _twoSupplierOrder();
        final allThreads = orderChatThreadsFromOrders(
          orders,
          role: AppHomeRole.administrador,
        );
        const valenciaKey =
            '50cf4f12-0000-4000-8000-000000000001|admin_importador|imp-valencia';
        final visibility = ChatInboxVisibilityState.empty.withHidden(
          ChatInboxThreadKind.order,
          valenciaKey,
        );

        final visibleThreads = allThreads
            .where(
              (t) => !visibility.isHidden(
                ChatInboxThreadKind.order,
                t.inboxVisibilityKey(AppHomeRole.administrador),
              ),
            )
            .toList();
        final hiddenThreads = allThreads
            .where(
              (t) => visibility.isHidden(
                ChatInboxThreadKind.order,
                t.inboxVisibilityKey(AppHomeRole.administrador),
              ),
            )
            .toList();

        final activeRows = adminOrderChatRowsFromThreads(visibleThreads);
        final hiddenRows = adminOrderChatRowsFromThreads(hiddenThreads);

        expect(activeRows, hasLength(1));
        expect(activeRows.single.hasRetailerThread, isTrue);
        expect(activeRows.single.supplierThreads.map((s) => s.counterpartId), [
          'imp-delta',
        ]);

        expect(hiddenRows, hasLength(1));
        expect(hiddenRows.single.hasRetailerThread, isFalse);
        expect(hiddenRows.single.supplierThreads.map((s) => s.counterpartId), [
          'imp-valencia',
        ]);
        expect(hiddenRows.single.listTitle, 'Importadora Valencia C.A.');

        // Order detail still constructs full row with retailer + both suppliers.
        final orderDetailRow = adminOrderChatRowForLines(orders)!;
        expect(orderDetailRow.hasRetailerThread, isTrue);
        expect(orderDetailRow.supplierThreads, hasLength(2));
      },
    );
  });

  group('Web & Mobile inbox UI: hide, restore, and auto-reappear', () {
    testWidgets(
      'Web Admin multi-supplier: hides ONLY selected supplier with confirmation, restores from Archivados, and respects Dark theme',
      (tester) async {
        final orders = _twoSupplierOrder();
        var serverVisibility = ChatInboxVisibilityState.empty;
        final persistLog = <(String, String, bool)>[];
        final messages = <TransactionRequestMessageModel>[
          TransactionRequestMessageModel(
            id: 'm-1',
            transactionRequestId: 'line-a1',
            authorId: 'aliado-ruices',
            authorRole: 'aliado',
            body: 'Hola MotoLink, consulta tienda',
            audience: OrderMessageAudience.adminAliado,
            createdAt: DateTime.utc(2026, 12, 16, 13),
          ),
          TransactionRequestMessageModel(
            id: 'm-2',
            transactionRequestId: 'line-b1',
            authorId: 'imp-valencia',
            authorRole: 'importador',
            body: 'Confirmado lote Valencia',
            audience: OrderMessageAudience.adminImportador,
            createdAt: DateTime.utc(2026, 12, 16, 14),
          ),
        ];

        _setViewport(tester, const Size(1280, 820));

        await tester.pumpWidget(
          _wrap(
            brightness: Brightness.dark,
            child: OrderChatInboxSheet(
              homeRole: AppHomeRole.administrador,
              asPage: true,
              hasSession: () => true,
              fetchOrders: () async => orders,
              visibilityLoader: () async => serverVisibility,
              onPersistVisibility: (kind, key, {required hide}) async {
                persistLog.add((kind, key, hide));
                serverVisibility = hide
                    ? serverVisibility.withHidden(kind, key)
                    : serverVisibility.withRestored(kind, key);
              },
              messageLoader: (requestIds, audience) async => messages
                  .where(
                    (m) =>
                        requestIds.contains(m.transactionRequestId) &&
                        (audience == null || m.audience == audience),
                  )
                  .toList(),
              directLoader: () async => const [],
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Select the order row first, switch to Mayoristas pill, then pick Supplier B (Importadora Valencia C.A.)
        await tester.tap(find.textContaining('50CF4F12').first);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Mayoristas'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Importadora Valencia C.A.').last);
        await tester.pumpAndSettle();
        expect(find.text('Confirmado lote Valencia'), findsOneWidget);

        // Open conversation menu -> Archivar conversación
        await tester.tap(find.byTooltip('Opciones del chat'));
        await tester.pumpAndSettle();
        expect(find.text('Archivar conversación'), findsOneWidget);
        await tester.tap(find.text('Archivar conversación'));
        await tester.pumpAndSettle();

        // Confirmation dialog clearly explains per-user visibility & history retention
        expect(find.text('Archivar conversación'), findsWidgets);
        expect(find.textContaining('solo a tu bandeja'), findsOneWidget);
        expect(find.textContaining('historial'), findsOneWidget);
        expect(find.textContaining('mensaje nuevo'), findsOneWidget);

        // Confirm hide
        await tester.tap(find.text('Archivar conversación').last);
        await tester.pumpAndSettle();

        // Exact key for Supplier B persisted
        expect(persistLog, [
          (
            ChatInboxThreadKind.order,
            '50cf4f12-0000-4000-8000-000000000001|admin_importador|imp-valencia',
            true,
          ),
        ]);

        // Active inbox still shows the order with Minorista + Delta, NOT Valencia
        expect(find.text('Archivados (1)'), findsOneWidget);
        expect(find.text('Repuestos Delta Caracas C.A.'), findsWidgets);
        expect(find.text('Importadora Valencia C.A.'), findsNothing);

        // Switch to Archivados filter -> ONLY Valencia appears, select it, then restore
        await tester.tap(find.text('Archivados (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Importadora Valencia C.A.'), findsWidgets);
        expect(find.text('Repuestos Delta Caracas C.A.'), findsNothing);
        await tester.tap(find.text('Importadora Valencia C.A.').first);
        await tester.pumpAndSettle();

        // Open conversation menu -> Desarchivar
        await tester.tap(find.byTooltip('Opciones del chat'));
        await tester.pumpAndSettle();
        expect(find.text('Desarchivar'), findsOneWidget);
        await tester.tap(find.text('Desarchivar'));
        await tester.pumpAndSettle();

        expect(persistLog.last, (
          ChatInboxThreadKind.order,
          '50cf4f12-0000-4000-8000-000000000001|admin_importador|imp-valencia',
          false,
        ));
        expect(find.text('Sin conversaciones archivadas'), findsOneWidget);

        // Return to active inbox -> Valencia pill is back under Mayoristas!
        await tester.tap(find.text('Archivados'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('50CF4F12').first);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Mayoristas'));
        await tester.pumpAndSettle();
        expect(find.text('Importadora Valencia C.A.'), findsWidgets);
      },
    );

    testWidgets(
      'Mobile Importador: hides order thread from menu, shows in Archivados, and reappears when incoming message unhides it on server',
      (tester) async {
        final order = _twoSupplierOrder().last;
        var serverVisibility = ChatInboxVisibilityState.empty;

        _setViewport(tester, const Size(390, 844));

        await tester.pumpWidget(
          _wrap(
            child: OrderChatInboxSheet(
              homeRole: AppHomeRole.importador,
              asPage: true,
              hasSession: () => true,
              fetchOrders: () async => [order],
              visibilityLoader: () async => serverVisibility,
              onPersistVisibility: (kind, key, {required hide}) async {
                serverVisibility = hide
                    ? serverVisibility.withHidden(kind, key)
                    : serverVisibility.withRestored(kind, key);
              },
              messageLoader: (requestIds, audience) async => [
                TransactionRequestMessageModel(
                  id: 'm-imp',
                  transactionRequestId: order.id,
                  authorId: 'admin-1',
                  authorRole: 'administrador',
                  body: '¿Listo para despacho?',
                  audience: OrderMessageAudience.adminImportador,
                  createdAt: DateTime.utc(2026, 12, 16, 15),
                ),
              ],
              directLoader: () async => const [],
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap thread in mobile inbox list to push full-screen conversation
        await tester.tap(find.textContaining('50CF4F12').first);
        await tester.pumpAndSettle();
        expect(find.text('¿Listo para despacho?'), findsOneWidget);

        // Open mobile overflow menu -> Archivar conversación
        await tester.tap(find.byTooltip('Opciones del chat'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archivar conversación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archivar conversación').last);
        await tester.pumpAndSettle();

        // Popped back to list: active list has no thread, Archivados (1) shows it
        expect(find.text('Archivados (1)'), findsOneWidget);

        // Simulate DB trigger removing the hidden row when a new message arrives
        serverVisibility = ChatInboxVisibilityState.empty;
        await tester.tap(find.byTooltip('Actualizar chats'));
        await tester.pumpAndSettle();

        // Thread automatically reappeared in active inbox and Archivados count is 0
        expect(find.text('Archivados (1)'), findsNothing);
        expect(find.text('Archivados'), findsOneWidget);
        expect(find.textContaining('50CF4F12'), findsWidgets);
      },
    );

    testWidgets(
      'DirectAdminInbox: hides direct chat for current user only, excludes from unread counts, and restores from Archivados',
      (tester) async {
        final directRow = <String, dynamic>{
          'id': 'dir-thread-1',
          'name': 'Taller Moto Ruices C.A.',
          'role': 'aliado',
          'unread': 2,
          'last_body': 'Hola, tengo una consulta directa',
          'last_at': DateTime.utc(2026, 12, 16, 16).toIso8601String(),
        };

        var visibility = ChatInboxVisibilityState.empty;
        var showHidden = false;
        int? lastAliadoUnread;

        _setViewport(tester, const Size(1280, 820));

        await tester.pumpWidget(
          _wrap(
            child: StatefulBuilder(
              builder: (context, setState) {
                return DirectAdminInbox(
                  admin: true,
                  directLoader: () async => [directRow],
                  visibility: visibility,
                  showHidden: showHidden,
                  onRoleUnreadsChanged: (a, _) => lastAliadoUnread = a,
                  onToggleShowHidden: (v) => setState(() => showHidden = v),
                  onToggleDirectVisibility:
                      (chatContext, threadId, label, {embedded = false}) async {
                    final alreadyHidden = visibility.isHidden(
                      ChatInboxThreadKind.directAdmin,
                      threadId,
                    );
                    if (!alreadyHidden) {
                      final ok = await confirmHideConversationFromInbox(
                        chatContext,
                        conversationLabel: label,
                        isOrderThread: false,
                      );
                      if (!ok) return;
                    }
                    setState(() {
                      visibility = alreadyHidden
                          ? visibility.withRestored(
                              ChatInboxThreadKind.directAdmin,
                              threadId,
                            )
                          : visibility.withHidden(
                              ChatInboxThreadKind.directAdmin,
                              threadId,
                            );
                    });
                  },
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Taller Moto Ruices C.A.'), findsWidgets);
        expect(find.text('Archivados'), findsOneWidget);
        expect(lastAliadoUnread, 2);

        // Select the direct thread row first, then hide via DirectAdminChat header menu
        await tester.tap(find.text('Taller Moto Ruices C.A.').first);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byTooltip('Opciones del chat'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Archivar conversación'), findsOneWidget);
        await tester.tap(find.text('Archivar conversación'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Archivar conversación').last);
        await tester.pumpAndSettle();

        // Removed from active inbox, excluded from unread badge, moved to Archivados (1)
        expect(find.text('Archivados (1)'), findsOneWidget);
        expect(find.text('Taller Moto Ruices C.A.'), findsNothing);
        expect(lastAliadoUnread, 0);

        // Toggle Archivados -> shows direct thread, select it, then restore via header menu
        await tester.tap(find.text('Archivados (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Taller Moto Ruices C.A.'), findsWidgets);
        await tester.tap(find.text('Taller Moto Ruices C.A.').first);
        await tester.pump(const Duration(milliseconds: 300));

        // Restore via header menu
        await tester.tap(find.byTooltip('Opciones del chat'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Desarchivar'), findsOneWidget);
        await tester.tap(find.text('Desarchivar'));
        await tester.pumpAndSettle();

        // Back to active inbox!
        expect(find.text('No tienes conversaciones archivadas.'), findsOneWidget);
        await tester.tap(find.text('Archivados'));
        await tester.pumpAndSettle();
        expect(find.text('Taller Moto Ruices C.A.'), findsWidgets);
        expect(lastAliadoUnread, 2);
      },
    );
  });
}
