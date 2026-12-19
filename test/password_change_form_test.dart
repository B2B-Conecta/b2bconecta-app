import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/auth/password_change_autofill.dart';
import 'package:motolink_pro_app/features/profile/account_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> _signIn(String password) {
  return Supabase.instance.client.auth.signInWithPassword(
    email: 'importador1@motoconecta.seed',
    password: password,
  );
}

Future<void> _pumpSecurity(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 900);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: const [B2BThemeExtension.light]),
      home: const Scaffold(
        body: AccountSettingsScreen(
          embedded: true,
          panel: AccountSettingsPanel.security,
          roleLabel: 'Importador',
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _fillPasswordForm(
  WidgetTester tester, {
  required String current,
  required String next,
}) async {
  final fields = find.byType(TextField);
  await tester.enterText(fields.at(0), current);
  await tester.pump();
  await tester.enterText(fields.at(1), next);
  await tester.pump();
  await tester.enterText(fields.at(2), next);
  await tester.pump();
}

Future<void> _submit(WidgetTester tester) async {
  final button = find.text('Actualizar contraseña');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var password = 'importador123';
  const user = {
    'id': 'fixture-importer',
    'email': 'importador1@motoconecta.seed',
    'aud': 'authenticated',
    'app_metadata': {'provider': 'email'},
    'user_metadata': {},
    'created_at': '2026-12-01T00:00:00Z',
  };

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'fixture',
      debug: false,
      httpClient: MockClient((request) async {
        final payload = request.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(request.body) as Map<String, dynamic>;
        const headers = {'content-type': 'application/json'};
        switch ((request.method, request.url.path)) {
          case ('POST', '/auth/v1/token'):
            if (payload['email'] != user['email'] ||
                payload['password'] != password) {
              return http.Response(
                  '{"code":"invalid_credentials","msg":"Invalid login credentials"}',
                  400,
                  headers: headers);
            }
            return http.Response(
                jsonEncode({
                  'access_token': 'fixture-token',
                  'refresh_token': 'fixture-refresh',
                  'token_type': 'bearer',
                  'expires_in': 3600,
                  'user': user,
                }),
                200,
                headers: headers);
          case ('PUT', '/auth/v1/user'):
            password = payload['password'] as String;
            return http.Response(jsonEncode(user), 200, headers: headers);
          default:
            return http.Response('[]', 200, headers: headers);
        }
      }),
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
  });

  setUp(() => password = 'importador123');
  tearDownAll(() => Supabase.instance.dispose());

  testWidgets(
    'wrong current password shows the current-password error',
    (tester) async {
      await tester.runAsync(() => _signIn('importador123'));
      await _pumpSecurity(tester);

      expect(find.byType(PasswordChangeUsernameAnchor), findsOneWidget);
      final anchor = tester.widget<Offstage>(
        find.descendant(
          of: find.byType(PasswordChangeUsernameAnchor),
          matching: find.byType(Offstage),
        ),
      );
      expect(anchor.offstage, isTrue);
      expect(find.text('Cambiar contraseña'), findsOneWidget);
      expect(find.text('Contraseña actual'), findsOneWidget);

      await _fillPasswordForm(
        tester,
        current: 'importador1',
        next: 'Importador456',
      );
      await _submit(tester);

      expect(find.text('La contraseña actual es incorrecta.'), findsOneWidget);
      expect(find.text('Correo o contraseña incorrectos.'), findsNothing);
      expect(password, 'importador123');
    },
  );

  testWidgets(
    'correct current password updates and can be restored',
    (tester) async {
      await tester.runAsync(() => _signIn('importador123'));
      await _pumpSecurity(tester);

      await _fillPasswordForm(
        tester,
        current: 'importador123',
        next: 'Importador456',
      );
      await _submit(tester);
      expect(
          find.text('Contraseña actualizada correctamente.'), findsOneWidget);

      await tester.runAsync(() => _signIn('Importador456'));
      await _pumpSecurity(tester);
      await _fillPasswordForm(
        tester,
        current: 'Importador456',
        next: 'importador123',
      );
      await _submit(tester);
      expect(
          find.text('Contraseña actualizada correctamente.'), findsOneWidget);

      await tester.runAsync(() => _signIn('importador123'));
      expect(
        Supabase.instance.client.auth.currentUser?.email,
        'importador1@motoconecta.seed',
      );
    },
  );
}
