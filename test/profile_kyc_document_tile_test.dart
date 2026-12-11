import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:motolink_pro_app/features/kyc/document_review_status.dart';
import 'package:motolink_pro_app/features/kyc/entrepreneur_documents_section.dart';
import 'package:motolink_pro_app/features/kyc/profile_kyc_document_tile.dart';
import 'package:motolink_pro_app/features/kyc/profile_kyc_documents_section.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

void main() {
  testWidgets('un documento cargado se puede abrir', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfileKycDocumentTile(
            title: 'RIF',
            hasFile: true,
            statusLabel: 'Aprobado',
            effectiveStatus: DocumentReviewStatus.aprobado,
            onView: () => opened++,
            onPickCamera: () {},
            onPickGallery: () {},
            onPickFile: () {},
          ),
        ),
      ),
    );

    final view = find.byTooltip('Ver archivo');
    expect(view, findsOneWidget);
    await tester.tap(view);
    expect(opened, 1);
  });

  group('vista previa desde las secciones KYC', () {
    const path = 'retailer/registro.pdf';
    final signatureRequests = <String>[];
    const profile = ProfileModel(id: 'retailer', role: 'aliado');

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'https://fixture.supabase.co',
        anonKey: 'fixture',
        debug: false,
        authOptions: const FlutterAuthClientOptions(
          detectSessionInUri: false,
          autoRefreshToken: false,
        ),
        httpClient: MockClient((request) async {
          final requestPath = request.url.path;
          final Object body;
          if (requestPath.endsWith('/token')) {
            body = {
              'access_token': 'fixture',
              'refresh_token': 'fixture',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': {'id': profile.id, 'aud': 'authenticated'},
            };
          } else if (requestPath.endsWith('/profile_documents')) {
            body = [
              {
                'id': 'document',
                'profile_id': profile.id,
                'doc_type': 'registro_mercantil',
                'file_name': 'registro.pdf',
                'storage_path': path,
                'review_status': DocumentReviewStatus.aprobado,
              },
            ];
          } else if (requestPath.contains('/object/sign/')) {
            signatureRequests.add(requestPath);
            body = {'signedURL': '/object/sign/profile-documents/$path?token=test'};
          } else {
            body = <Object>[];
          }
          return http.Response(jsonEncode(body), 200,
              headers: {'content-type': 'application/json'}, request: request);
        }),
      );
      await Supabase.instance.client.auth
          .signInWithPassword(email: 'qa@example.test', password: 'fixture');
    });
    tearDownAll(() => Supabase.instance.dispose());

    for (final width in [960.0, 1280.0]) {
      testWidgets('documentos del minorista alineados por fila a $width',
          (tester) async {
        tester.view.physicalSize = Size(width, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProfileKycDocumentsSection(
                  profile: profile,
                  role: 'aliado',
                  kycStatus: null),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        final cards = find.byType(ProfileKycDocumentTile);
        expect(cards.evaluate().length, greaterThanOrEqualTo(2));
        final first = tester.getRect(cards.first);
        final second = tester.getRect(cards.at(1));
        expect(first.right, lessThan(second.left));
        expect(first.top, second.top);
        expect(first.bottom, second.bottom);
        expect(tester.takeException(), isNull);
      });
    }

    for (final deferred in [false, true]) {
      testWidgets(
        'abre el archivo aprobado desde ${deferred ? 'documentos diferidos' : 'registro inicial'}',
        (tester) async {
          signatureRequests.clear();
          tester.view.physicalSize = const Size(320, 760);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: deferred
                    ? const EntrepreneurDocumentsSection(profile: profile)
                    : const ProfileKycDocumentsSection(
                        profile: profile, role: 'aliado', kycStatus: null),
              ),
            ),
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final view = find.byTooltip('Ver archivo');
          expect(view, findsOneWidget);
          await tester.ensureVisible(view);
          await tester.tap(view);
          await tester.pumpAndSettle();
          expect(signatureRequests,
              ['/storage/v1/object/sign/profile-documents/$path']);
          expect(find.text('registro.pdf'), findsOneWidget);
          expect(find.text('Abrir externo'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  testWidgets('sin archivo no aparece ver', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProfileKycDocumentTile(
            title: 'RIF',
            hasFile: false,
            statusLabel: 'Sin archivo',
            effectiveStatus: null,
            onPickCamera: _noop,
            onPickGallery: _noop,
            onPickFile: _noop,
          ),
        ),
      ),
    );

    expect(find.byTooltip('Ver archivo'), findsNothing);
  });

  test('el dueño solo reemplaza documentos pendientes o rechazados', () {
    expect(DocumentReviewStatus.ownerCanReplace(null), isTrue);
    expect(
      DocumentReviewStatus.ownerCanReplace(DocumentReviewStatus.pendiente),
      isTrue,
    );
    expect(
      DocumentReviewStatus.ownerCanReplace(DocumentReviewStatus.rechazado),
      isTrue,
    );
    expect(
      DocumentReviewStatus.ownerCanReplace(DocumentReviewStatus.enRevision),
      isFalse,
    );
    expect(
      DocumentReviewStatus.ownerCanReplace(DocumentReviewStatus.aprobado),
      isFalse,
    );
  });

  testWidgets('un documento aprobado se puede ver y no reemplazar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfileKycDocumentTile(
            title: 'Foto de la tienda',
            hasFile: true,
            statusLabel: 'Aprobado',
            effectiveStatus: DocumentReviewStatus.aprobado,
            reviewNote: 'No debe mostrarse en aprobado',
            showPickActions: false,
            onView: () {},
            onPickCamera: () {},
            onPickGallery: () {},
            onPickFile: () {},
          ),
        ),
      ),
    );

    expect(find.byTooltip('Ver archivo'), findsOneWidget);
    expect(find.text('Reemplazar'), findsNothing);
  });

  testWidgets('un documento rechazado muestra el motivo y permite reenviarlo', (
    tester,
  ) async {
    var picked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfileKycDocumentTile(
            title: 'Registro mercantil / cámara',
            hasFile: true,
            statusLabel: DocumentReviewStatus.labelEs(
              DocumentReviewStatus.rechazado,
            ),
            effectiveStatus: DocumentReviewStatus.rechazado,
            reviewNote: 'La imagen está cortada.',
            onPickCamera: () {},
            onPickGallery: () {},
            onPickFile: () => picked++,
          ),
        ),
      ),
    );

    expect(find.text('La imagen está cortada.'), findsOneWidget);
    final replace = find.text('Reemplazar');
    expect(replace, findsOneWidget);
    await tester.tap(replace);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archivo'));
    await tester.pumpAndSettle();
    expect(picked, 1);
  });
}

void _noop() {}
