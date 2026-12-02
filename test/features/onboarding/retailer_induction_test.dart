import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/features/cart/cart_screen.dart';
import 'package:motolink_pro_app/features/cart/cart_service.dart';
import 'package:motolink_pro_app/features/onboarding/retailer_induction.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const profileId = 'test-retailer';
  final endsAt = DateTime.now().add(const Duration(hours: 1));

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => endRetailerTour());

  testWidgets('dismissal is saved per profile and the guide can be reopened',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: const RetailerTourScreen(
        stop: RetailerTourStop.home,
        child: Scaffold(body: RetailerTourButton(profileId: profileId)),
      ),
    ));
    final context = tester.element(find.byType(RetailerTourScreen));
    await showRetailerInductionIfNeeded(context,
        profileId: profileId, endsAt: endsAt);
    await tester.pumpAndSettle();
    expect(find.text('1 de 9 · Inicio'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar guía'));
    await tester.pumpAndSettle();
    await showRetailerInductionIfNeeded(context,
        profileId: profileId, endsAt: endsAt);
    await tester.pumpAndSettle();
    expect(find.text('1 de 9 · Inicio'), findsNothing);
    await showRetailerInductionIfNeeded(context,
        profileId: 'another-retailer', endsAt: endsAt);
    expect(isRetailerTourFor('another-retailer'), isTrue);
    endRetailerTour();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Guía de compra'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Iniciar recorrido'));
    await tester.pumpAndSettle();
    expect(find.text('1 de 9 · Inicio'), findsOneWidget);
  });

  testWidgets('empty catalog and empty cart do not offer irrelevant steps',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cart = CartService.instance..clear();
    addTearDown(cart.clear);

    await tester.pumpWidget(const MaterialApp(
      home: RetailerTourScreen(
        stop: RetailerTourStop.catalog,
        child: Scaffold(body: Text('Sin resultados')),
      ),
    ));
    final context = tester.element(find.byType(RetailerTourScreen));
    await showRetailerInductionIfNeeded(context,
        profileId: profileId, endsAt: endsAt);
    await tester.pumpAndSettle();
    expect(find.text('Ver repuesto disponible'), findsNothing);
    expect(find.textContaining('Cambia los filtros'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(
      home: CartScreen(
        profile: ProfileModel(id: profileId, role: 'aliado'),
        liveTasaBcv: 900,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Tu bolsa está vacía'), findsOneWidget);
    expect(find.textContaining('Agrega un repuesto desde el catálogo'),
        findsOneWidget);
    expect(find.text('Siguiente'), findsNothing);
    expect(find.text('Explorar catálogo').hitTestable(), findsOneWidget);
  });

  testWidgets('the guide leaves the highlighted section clear at 320 px',
      (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const target = Key('shipping-card');
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
        data:
            MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.6)),
        child: child!,
      ),
      home: const RetailerTourScreen(
        stop: RetailerTourStop.cart,
        child: Scaffold(
          body: Center(
            child: RetailerTourTarget(
              topic: RetailerCartTopic.shipping,
              child: SizedBox(key: target, height: 180, width: 300),
            ),
          ),
        ),
      ),
    ));
    final context = tester.element(find.byType(RetailerTourScreen));
    await showRetailerInductionIfNeeded(context,
        profileId: profileId, endsAt: endsAt);
    await tester.pumpAndSettle();
    final guideCard = find.ancestor(
      of: find.text('4 de 9 · Condiciones de envío'),
      matching: find.byType(Material),
    );
    expect(
        tester
            .getRect(guideCard.first)
            .overlaps(tester.getRect(find.byKey(target))),
        isFalse);
    expect(tester.takeException(), isNull);
  });
}
