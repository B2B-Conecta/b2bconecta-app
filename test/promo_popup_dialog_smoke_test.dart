import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/catalog/aliado_promo_campaign_widgets.dart';
import 'package:motolink_pro_app/features/catalog/promo_campaign_model.dart';

void main() {
  testWidgets('popup dialog builds on narrow mobile width', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final campaign = PromoCampaignModel(
      id: 'p1',
      internalTitle: 'demo',
      displayTitle: 'Demo popup',
      campaignType: PromoCampaignModel.typePopup,
      imageStoragePath: 'x',
      imagePublicUrl: 'https://example.com/a.jpg',
      mobileImagePublicUrl: 'https://example.com/b.jpg',
      actionType: PromoCampaignModel.actionNone,
      startsAt: DateTime(2026, 11, 20),
      endsAt: DateTime(2026, 12, 20, 23, 59),
      priority: 100,
      isActive: true,
      importadorId: 'imp',
    );

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        return Scaffold(
          body: TextButton(
            onPressed: () => showAliadoPromoPopupDialog(
              context: context,
              campaign: campaign,
            ),
            child: const Text('open'),
          ),
        );
      }),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Cerrar'), findsOneWidget);
    expect(find.text('Demo popup'), findsOneWidget);
  });
}
