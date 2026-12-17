import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/config/auth_redirect_config.dart';

void main() {
  group('AuthRedirectConfig.resolveRedirectUrl', () {
    test('web uses current origin and optional /registro path', () {
      expect(
        AuthRedirectConfig.resolveRedirectUrl(
          isWeb: true,
          currentOrigin: 'http://localhost:3000',
          envRedirect: 've.com.b2bconecta.app://auth-callback',
          returnPath: '/registro',
        ),
        'http://localhost:3000/registro',
      );
    });

    test('web never falls back to mobile deep link from env', () {
      expect(
        AuthRedirectConfig.resolveRedirectUrl(
          isWeb: true,
          currentOrigin: null,
          envRedirect: 've.com.b2bconecta.app://auth-callback',
        ),
        isNull,
      );
    });

    test('web may use authorized http env when origin missing', () {
      expect(
        AuthRedirectConfig.resolveRedirectUrl(
          isWeb: true,
          currentOrigin: '',
          envRedirect: AuthRedirectConfig.stagingWebRedirectUrl,
          returnPath: '/registro',
        ),
        '${AuthRedirectConfig.stagingWebRedirectUrl}/registro',
      );
    });

    test('mobile uses env deep link', () {
      expect(
        AuthRedirectConfig.resolveRedirectUrl(
          isWeb: false,
          currentOrigin: 'http://localhost:3000',
          envRedirect: AuthRedirectConfig.mobileDeepLink,
        ),
        AuthRedirectConfig.mobileDeepLink,
      );
    });

    test('rejects foreign absolute return path', () {
      expect(
        AuthRedirectConfig.joinOriginAndPath(
          'http://localhost:3000',
          'https://evil.example/phish',
        ),
        'http://localhost:3000',
      );
    });

    test('authorized origins include app and www production', () {
      expect(
        AuthRedirectConfig.isAuthorizedWebOrigin(
          AuthRedirectConfig.productionWebRedirectUrl,
        ),
        isTrue,
      );
      expect(
        AuthRedirectConfig.isAuthorizedWebOrigin(
          AuthRedirectConfig.productionWebWwwRedirectUrl,
        ),
        isTrue,
      );
    });
  });
}
