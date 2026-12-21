import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/admin/delete_user_dialog.dart';
import 'package:motolink_pro_app/features/admin/owner_related_orders.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const profile = ProfileModel(
    id: '11111111-1111-1111-1111-111111111111',
    businessName: 'Taller Norte C.A.',
    email: 'norte@taller.ve',
    role: 'aliado',
  );

  const supplierProfile = ProfileModel(
    id: '22222222-2222-2222-2222-222222222222',
    businessName: 'Importadora Sur C.A.',
    email: 'sur@importadora.ve',
    role: 'importador',
  );

  Future<OwnerRelatedOrders> noOrders(String _) async =>
      OwnerRelatedOrders.empty;

  Future<OwnerRelatedOrders> withAcceptedContract(String _) async =>
      const OwnerRelatedOrders(
        count: 0,
        orders: [],
        hasAcceptedContract: true,
        acceptedContractCount: 1,
      );

  Future<OwnerRelatedOrders> withOrders(String _) async =>
      const OwnerRelatedOrders(
        count: 1,
        orders: [
          OwnerRelatedOrder(
            id: 'ord-1',
            status: 'pendiente',
            productName: 'Aceite 20W-50',
            counterpartyName: 'Distribuidora Centro',
            side: 'Como tienda',
          ),
        ],
      );

  Widget wrap(Widget child, {bool dark = false}) {
    return MaterialApp(
      theme: dark ? buildAppDarkTheme() : buildAppTheme(),
      home: Scaffold(body: child),
    );
  }

  test('OwnerRelatedOrders.fromRpc parsea has_accepted_contract', () {
    final parsed = OwnerRelatedOrders.fromRpc({
      'count': 0,
      'orders': <dynamic>[],
      'has_accepted_contract': true,
      'accepted_contract_count': 2,
    });
    expect(parsed.count, 0);
    expect(parsed.hasAcceptedContract, isTrue);
    expect(parsed.acceptedContractCount, 2);
  });

  testWidgets('DeleteUserDialog muestra identidad y confirma purga elegible',
      (tester) async {
    String? confirmed;
    bool? dialogResult;
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              dialogResult = await showDeleteUserDialog(
                context: context,
                profile: profile,
                loadRelatedOrders: noOrders,
                onDelete: (confirm) async {
                  confirmed = confirm;
                },
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.textContaining('¿Eliminar a Taller Norte C.A.?'), findsOneWidget);
    expect(find.text('norte@taller.ve'), findsWidgets);
    expect(
      find.textContaining('eliminará permanentemente'),
      findsOneWidget,
    );
    expect(find.text('Cancelar'), findsOneWidget);
    expect(find.text('Eliminar y liberar correo'), findsOneWidget);

    await tester.tap(find.text('Eliminar y liberar correo'));
    await tester.pumpAndSettle();

    expect(confirmed, 'norte@taller.ve');
    expect(dialogResult, isTrue);
    expect(find.text('¿Eliminar a Taller Norte C.A.?'), findsNothing);
  });

  testWidgets('DeleteUserDialog se cierra con Escape', (tester) async {
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () {
              showDeleteUserDialog(
                context: context,
                profile: profile,
                loadRelatedOrders: noOrders,
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.textContaining('¿Eliminar a'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.textContaining('¿Eliminar a'), findsNothing);
  });

  testWidgets(
      'Cuenta con contrato aceptado bloquea purga y ofrece Desactivar cuenta (Web y Oscuro)',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var deleteCalled = false;
    var deactivateCalled = false;
    bool? dialogResult;

    await tester.pumpWidget(
      wrap(
        dark: true,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              dialogResult = await showDeleteUserDialog(
                context: context,
                profile: supplierProfile,
                loadRelatedOrders: withAcceptedContract,
                onDelete: (_) async => deleteCalled = true,
                onDeactivate: () async => deactivateCalled = true,
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Esta cuenta tiene un contrato aceptado. Puedes desactivarla y conservar su expediente.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('conserva el correo asociado'),
      findsWidgets,
    );
    expect(find.text('Cancelar'), findsOneWidget);
    expect(find.text('Desactivar cuenta'), findsOneWidget);
    expect(find.text('Eliminar y liberar correo'), findsNothing);

    await tester.tap(find.text('Desactivar cuenta'));
    await tester.pumpAndSettle();

    expect(deleteCalled, isFalse);
    expect(deactivateCalled, isTrue);
    expect(dialogResult, isFalse);
  });

  testWidgets(
      'Cuenta con contrato aceptado funciona en Móvil (bottom sheet) y conserva expediente',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var deactivateCalled = false;

    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              await showDeleteUserDialog(
                context: context,
                profile: supplierProfile,
                loadRelatedOrders: withAcceptedContract,
                onDeactivate: () async => deactivateCalled = true,
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Esta cuenta tiene un contrato aceptado. Puedes desactivarla y conservar su expediente.',
      ),
      findsOneWidget,
    );
    expect(find.text('Desactivar cuenta'), findsOneWidget);

    await tester.tap(find.text('Desactivar cuenta'));
    await tester.pumpAndSettle();

    expect(deactivateCalled, isTrue);
  });

  testWidgets(
      'Si aparece contrato aceptado tras prechequeo, backend bloquea y el diálogo cambia a Desactivar cuenta sin detalle técnico',
      (tester) async {
    bool? dialogResult;
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              dialogResult = await showDeleteUserDialog(
                context: context,
                profile: supplierProfile,
                loadRelatedOrders: noOrders,
                onDelete: (_) async {
                  throw const PostgrestException(
                    message:
                        'Esta cuenta tiene un contrato aceptado. Puedes desactivarla y conservar su expediente.',
                    code: 'P0001',
                    hint: 'accepted_supply_contract',
                  );
                },
                onDeactivate: () async {},
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Eliminar y liberar correo'));
    await tester.pumpAndSettle();

    expect(dialogResult, isNull);
    expect(
      find.text(
        'Esta cuenta tiene un contrato aceptado. Puedes desactivarla y conservar su expediente.',
      ),
      findsOneWidget,
    );
    expect(find.text('Desactivar cuenta'), findsOneWidget);
    expect(find.textContaining('PostgrestException'), findsNothing);
    expect(find.textContaining('P0001'), findsNothing);
  });

  testWidgets(
      'Si la purga falla por error inesperado, muestra mensaje accionable y oculta detalle técnico',
      (tester) async {
    bool? dialogResult;
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              dialogResult = await showDeleteUserDialog(
                context: context,
                profile: profile,
                loadRelatedOrders: noOrders,
                onDelete: (_) async {
                  throw const PostgrestException(
                    message: 'RAW_SQL_INTERNAL_DETAIL_999',
                    code: '50000',
                  );
                },
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Eliminar y liberar correo'));
    await tester.pumpAndSettle();

    expect(dialogResult, isNull);
    expect(
      find.textContaining('No se pudo eliminar la cuenta en este momento.'),
      findsOneWidget,
    );
    expect(find.textContaining('RAW_SQL_INTERNAL_DETAIL_999'), findsNothing);
    expect(find.textContaining('PostgrestException'), findsNothing);
  });

  testWidgets('Cuenta con pedidos mantiene advertencia y acción existente',
      (tester) async {
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () {
              showDeleteUserDialog(
                context: context,
                profile: profile,
                loadRelatedOrders: withOrders,
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Esta cuenta tiene 1 pedido asociado.'),
      findsOneWidget,
    );
    expect(find.text('Eliminar de todas maneras'), findsOneWidget);
  });
}
