import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/auth/password_change_autofill.dart';
import 'package:motolink_pro_app/features/profile/account_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RealHttpOverrides extends HttpOverrides {}

Map<String, String> _readEnv() {
  final file = File('.env');
  final values = <String, String>{};
  for (final line in file.readAsLinesSync()) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final split = trimmed.indexOf('=');
    if (split <= 0) continue;
    values[trimmed.substring(0, split).trim()] =
        trimmed.substring(split + 1).trim();
  }
  return values;
}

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
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    HttpOverrides.global = _RealHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    final env = _readEnv();
    final url = env['NEXT_PUBLIC_SUPABASE_URL'] ?? '';
    final key = env['NEXT_PUBLIC_SUPABASE_PUBLISHABLE_DEFAULT_KEY'] ??
        env['NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY'] ??
        '';
    await Supabase.initialize(
      url: url,
      anonKey: key,
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
  });

  tearDownAll(() async {
    HttpOverrides.global = _RealHttpOverrides();
    try {
      await _signIn('importador123');
    } catch (_) {
      try {
        await _signIn('Importador456');
        await Supabase.instance.client.auth.updateUser(
          UserAttributes(password: 'importador123'),
        );
      } catch (_) {}
    }
    await Supabase.instance.client.auth.signOut();
  });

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
        next: 'importador123',
      );
      await _submit(tester);

      expect(find.text('La contraseña actual es incorrecta.'), findsOneWidget);
      expect(find.text('Correo o contraseña incorrectos.'), findsNothing);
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
