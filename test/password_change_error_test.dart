import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/core/auth/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('maps a rejected current password to the current-password message', () {
    const error = AuthException(
      'Invalid login credentials',
      code: 'invalid_credentials',
    );

    expect(
      AuthService.mapPasswordChangeError(error),
      'La contraseña actual es incorrecta.',
    );
  });

  test('keeps other password change errors mapped as before', () {
    const error = AuthException('Password should be at least 6 characters');

    expect(
      AuthService.mapPasswordChangeError(error),
      'La contraseña no cumple los requisitos mínimos.',
    );
  });
}
