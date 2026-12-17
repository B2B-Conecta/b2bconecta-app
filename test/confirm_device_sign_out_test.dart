import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/app_scaffold_messenger.dart';
import 'package:motolink_pro_app/core/widgets/confirm_device_sign_out.dart';

void main() {
  testWidgets('sign-out confirmation keeps the login route after auth cleanup',
      (tester) async {
    final logoutRequest = Completer<void>();
    final hasSession = ValueNotifier(true);
    addTearDown(hasSession.dispose);
    await tester.pumpWidget(MaterialApp(
      navigatorKey: rootNavigatorKey,
      home: ValueListenableBuilder(
        valueListenable: hasSession,
        builder: (_, signedIn, __) => Scaffold(
          body: signedIn
              ? const Text('Sesión activa')
              : const Text('Iniciar sesión'),
        ),
      ),
    ));

    rootNavigatorKey.currentState!.push<void>(MaterialPageRoute(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => confirmDeviceSignOut(
            context,
            onSignOut: () => logoutRequest.future,
          ),
          child: const Text('Salir del perfil'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salir del perfil'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
    await tester.pump();
    expect(find.text('Cerrando sesión…'), findsOneWidget);

    // AuthGate switches to login and removes overlays before the server replies.
    hasSession.value = false;
    popNavigationToRoot();
    await tester.pump();
    logoutRequest.complete();
    await tester.pumpAndSettle();

    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
