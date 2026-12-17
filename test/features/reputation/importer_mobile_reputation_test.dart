import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/importer_shell_tabs.dart';
import 'package:motolink_pro_app/core/layout/aliado_bottom_nav.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_metrics.dart';
import 'package:motolink_pro_app/core/widgets/importer_mobile_header.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/reputation/reputation_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _criteria = {
  'product_quality': 'Calidad',
  'dispatch_time': 'Despacho',
  'packaging_condition': 'Empaque',
  'communication': 'Comunicación',
  'supplier_b2b_experience': 'Socio B2B',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
        final body = switch (request.url.pathSegments.last) {
          'app_global_config' => [],
          'get_rating_questionnaire' => {
              'version': 'bucket_v2',
              'questions': [
                for (final entry in _criteria.entries)
                  {'id': entry.key, 'title_es': entry.value},
              ],
            },
          'list_my_reputation_weekly_snapshots' => [
              {
                'week_start': '2026-11-16',
                'avg_overall': 4.5,
                'rating_count': 2
              },
              {'week_start': '2026-11-09', 'avg_overall': 5, 'rating_count': 1},
            ],
          'list_importador_received_ratings' => [
              _rating(4, 'Valencia', 'Buen empaque.', '2026-11-23'),
              _rating(5, 'Caracas', 'Llegó bien protegido.', '2026-11-25'),
            ],
          _ => throw StateError('Solicitud inesperada: ${request.url.path}'),
        };
        return http.Response(jsonEncode(body), 200,
            request: request, headers: {'content-type': 'application/json'});
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  for (final (width, textScale) in [(390.0, 1.0), (320.0, 1.6)]) {
    testWidgets('Reputación mayorista abre listado y detalle a $width px',
        (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var refreshCount = 0;
      var openedChats = 0;
      var openedNotifications = 0;
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar: AliadoBottomNav.importer(
            currentIndex: ImporterShellTabs.reputacion,
            onTap: (_) {},
          ),
          body: ReputationTab(
            profile: const ProfileModel(
              id: 'supplier',
              role: 'importador',
              businessName: 'Repuestos Delta Caracas C.A.',
              ratingAvgReceivedRolling100: 4.5,
              ratingCountReceivedRolling100: 2,
            ),
            homeRole: AppHomeRole.importador,
            onMessagesTap: () => openedChats++,
            unreadMessages: 2,
            onNotificationTap: () => openedNotifications++,
            unreadNotifications: 3,
            onProfileRefresh: () async => refreshCount++,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Mi reputación'), findsOneWidget);
      expect(find.text('Repuestos Delta Caracas C.A.'), findsOneWidget);
      final header = find.byType(ImporterMobileHeader);
      expect(header, findsOneWidget);
      final headerContext = tester.element(header);
      final headerRect = tester.getRect(header);
      expect(
        headerRect.height,
        closeTo(
            AliadoHeaderMetrics.topInset(headerContext) +
                AliadoHeaderMetrics.toolbarHeight(headerContext),
            0.01),
      );
      expect(find.byKey(const ValueKey('importer-header-bcv')), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byTooltip('Abrir búsqueda'), findsNothing);
      await tester.tap(find.byTooltip('Chats, 2 sin leer'));
      await tester.tap(find.byTooltip('Notificaciones, 3 sin leer'));
      expect(openedChats, 1);
      expect(openedNotifications, 1);
      expect(find.text('4,5 / 5'), findsWidgets);
      await tester.tap(find.byTooltip('Actualizar reputación'));
      await tester.pumpAndSettle();
      expect(refreshCount, 1);

      final history = find.text('Ver historial');
      await _reveal(tester, history);
      expect(tester.getRect(header), headerRect);
      await tester.tap(history);
      await tester.pumpAndSettle();
      expect(find.text('Historial semanal'), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      final allReviews = find.text('Ver todas');
      await _reveal(tester, allReviews);
      await tester.tap(allReviews);
      await tester.pumpAndSettle();
      expect(find.text('Valoraciones recibidas'), findsOneWidget);
      expect(find.text('Valoración anónima'), findsWidgets);
      // Escala grande: ListView lazy; viewport alto temporal para ambas filas.
      tester.view.physicalSize = Size(width, 1600);
      await tester.pumpAndSettle();
      final newest = find.text('Llegó bien protegido.');
      final older = find.text('Buen empaque.');
      expect(
          tester.getTopLeft(newest).dy, lessThan(tester.getTopLeft(older).dy));
      tester.view.physicalSize = Size(width, 844);
      await tester.pumpAndSettle();

      final fourStars = find.widgetWithText(ChoiceChip, '4 estrellas');
      await tester.ensureVisible(fourStars);
      await tester.pumpAndSettle();
      await tester.tap(fourStars);
      await tester.pumpAndSettle();
      expect(newest, findsNothing);
      expect(older, findsOneWidget);
      await tester.tap(older);
      await tester.pumpAndSettle();

      expect(find.text('Detalle de la valoración'), findsOneWidget);
      expect(find.text('Comentario'), findsOneWidget);
      expect(find.text('Buen empaque.'), findsOneWidget);
      expect(find.text('Valoración anónima'), findsWidgets);
      await _reveal(tester, find.text('Socio B2B'));
      final back = find.text('Volver a valoraciones');
      await _reveal(tester, back);
      await tester.tap(back);
      await tester.pumpAndSettle();

      expect(
          tester
              .widget<ChoiceChip>(
                find.widgetWithText(ChoiceChip, '4 estrellas'),
              )
              .selected,
          isTrue);
      expect(older, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 180);
  await tester.pumpAndSettle();
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
}

Map<String, Object> _rating(
        int score, String city, String comment, String date) =>
    {
      'id': city,
      'overall_stars': score,
      'comment': comment,
      'answers': {for (final id in _criteria.keys) id: score},
      'submitted_at': date,
      'aliado_label': 'Valoración anónima',
    };
