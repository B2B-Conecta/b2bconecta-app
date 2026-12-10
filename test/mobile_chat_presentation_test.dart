import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/widgets/chat_conversation_widgets.dart';
import 'package:motolink_pro_app/features/orders/shared/mobile_chat_widgets.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_inbox_sheet.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_thread.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_widget.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

const order = TransactionRequestModel(
    id: 'order-123456',
    aliadoId: 'ally',
    productId: 'part',
    ownerId: 'supplier',
    status: 'en_transito',
    cantidad: 5,
    precioUnitarioProveedor: 10,
    precioUnitarioAliado: 10,
    precioTotal: 50,
    precioBaseAliadoTotal: 50,
    ownerBusinessName: 'Repuestos Delta Caracas C.A.',
    productName: 'Caucho Firestone delantero para moto 150 cc');

void main() {
  Future<void> pump(WidgetTester tester, Widget child,
      {double width = 390, double scale = 1, double keyboard = 0}) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        builder: (context, page) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                viewInsets: EdgeInsets.only(bottom: keyboard)),
            child: page!),
        home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }

  for (final size in [(320.0, 1.6), (390.0, 1.0), (1280.0, 1.0)]) {
    testWidgets(
        'inbox adapts to $size and keeps search, filters and consultation tab',
        (tester) async {
      await pump(
          tester,
          OrderChatInboxSheet(
              homeRole: AppHomeRole.aliado,
              asPage: true,
              hasSession: () => true,
              fetchOrders: () async => [order]),
          width: size.$1,
          scale: size.$2);
      expect(tester.takeException(), isNull);
      expect(find.text('Repuestos Delta Caracas C.A.'), findsOneWidget);
      expect(find.text('Filtros'), findsOneWidget);
      expect(find.byType(ChatBusinessAvatar),
          size.$1 < 768 ? findsOneWidget : findsNothing);
      expect(find.text('1 conversación'),
          size.$1 < 768 ? findsOneWidget : findsNothing);
      expect(find.text('B2B CONECTA'),
          size.$1 < 768 ? findsOneWidget : findsNothing);
      Future<void> openFilters() async {
        await tester.tap(find.text('Filtros').hitTestable());
        await tester.pumpAndSettle();
        final title = find.text('Filtrar chats');
        expect(title, findsOneWidget);
        expect(MediaQuery.textScalerOf(tester.element(title)).scale(10),
            closeTo(10 * size.$2, 0.01));
        expect(find.byType(BottomSheet),
            size.$1 < 768 ? findsOneWidget : findsNothing);
        expect(find.byType(Dialog),
            size.$1 < 768 ? findsNothing : findsOneWidget);
      }

      await openFilters();
      await tester.tap(find.text('Solo lectura').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Repuestos Delta Caracas C.A.'), findsOneWidget);

      await openFilters();
      await tester.tap(find.text('Solo lectura').hitTestable());
      await tester.tap(find.text('Últimos 7 días').hitTestable());
      await tester.pumpAndSettle();
      final apply = find.widgetWithText(FilledButton, 'Aplicar filtros');
      await tester.ensureVisible(apply);
      await tester.pumpAndSettle();
      await tester.tap(apply.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Ningún chat coincide'), findsOneWidget);

      await openFilters();
      for (final label in ['Solo lectura', 'Últimos 7 días']) {
        expect(
          tester
              .widget<AdminMobileFilterChip>(
                  find.widgetWithText(AdminMobileFilterChip, label))
              .selected,
          isTrue,
        );
      }
      await tester.tap(find.byTooltip('Cerrar').hitTestable());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Limpiar filtros'));
      await tester.tap(find.text('Limpiar filtros'));
      await tester.pumpAndSettle();
      expect(find.text('Repuestos Delta Caracas C.A.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'no existe');
      await tester.pumpAndSettle();
      expect(find.text('Ningún chat coincide'), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Limpiar filtros'));
      await tester.tap(find.text('Limpiar filtros'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Consultas'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('chat scopes stay in the conversation list on mobile and desktop',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://test.supabase.co',
      anonKey: 'test-key',
      authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false, detectSessionInUri: false),
    );
    addTearDown(() async => Supabase.instance.dispose());
    for (final width in [390.0, 1280.0]) {
      await pump(
        tester,
        OrderChatInboxSheet(
          homeRole: AppHomeRole.aliado,
          asPage: true,
          hasSession: () => true,
          fetchOrders: () async => [order],
        ),
        width: width,
      );
      expect(find.text('Pedidos y consultas'), findsNothing);
      final direct = find.text('Directos');
      expect(direct, findsOneWidget);
      if (width == 390) {
        final search = tester.getRect(find.byType(TextField));
        expect(search.left, 14);
        expect(search.right, width - 14);
        expect(search.height, 54);
        expect(tester.getCenter(direct).dy,
            greaterThan(tester.getCenter(find.text('Chats')).dy));
      } else {
        final search = tester.getRect(find.byType(TextField));
        final tabs = tester.getRect(direct);
        final divider = tester.getRect(find.byType(VerticalDivider));
        expect(tabs.bottom, lessThan(search.top));
        expect(tabs.right, lessThan(divider.left));
        expect(find.text('Selecciona una conversación'), findsOneWidget);
        expect(find.text('Centro de Mensajes B2B'), findsNothing);
      }
      await tester.tap(direct);
      await tester.pumpAndSettle();
      expect(find.text('Sin conversaciones para esta vista.'), findsOneWidget);
      expect(find.text('Directos'), findsOneWidget);
      if (width == 1280) {
        expect(tester.getRect(find.text('Directos')).right,
            lessThan(tester.getRect(find.byType(VerticalDivider)).left));
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Pedidos'));
      await tester.pumpAndSettle();
      expect(find.text('Repuestos Delta Caracas C.A.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('attachment menu is interactive above the floating order chat',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      anonKey: 'fixture',
      authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false, detectSessionInUri: false),
      httpClient: MockClient((request) async => http.Response('[]', 200,
          request: request, headers: {'content-type': 'application/json'})),
    );
    addTearDown(() async => Supabase.instance.dispose());
    addTearDown(OrderFloatingChat.close);
    var backgroundTaps = 0;
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () => OrderFloatingChat.show(
                  context: context,
                  transactionRequestId: order.id,
                  orderLines: const [order],
                  allowReplyAsAliado: true,
                  allowReplyAsAdmin: false,
                ),
                child: const Text('Abrir chat flotante'),
              ),
              TextButton(
                onPressed: () => backgroundTaps++,
                child: const Text('Acción del pedido'),
              ),
            ],
          ),
        ),
      ),
      width: 1280,
    );
    await tester.tap(find.text('Abrir chat flotante'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acción del pedido'));
    expect(backgroundTaps, 1);
    await tester.tap(find.byTooltip('Adjuntar foto o video'));
    await tester.pumpAndSettle();
    for (final label in ['Tomar foto', 'Elegir foto', 'Grabar video', 'Elegir video']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    await tester.tapAt(const Offset(20, 300));
    await tester.pumpAndSettle();
    expect(find.text('Elegir foto'), findsNothing);
    expect(find.byType(OrderChatWidget), findsOneWidget);
    OrderFloatingChat.close();
    await tester.pumpAndSettle();
    expect(find.byType(OrderChatWidget), findsNothing);
  });

  testWidgets('mobile keyboard leaves the inbox usable', (tester) async {
    await pump(
        tester,
        OrderChatInboxSheet(
            homeRole: AppHomeRole.aliado,
            asPage: true,
            hasSession: () => true,
            fetchOrders: () async => [order]),
        width: 320,
        keyboard: 300);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'mobile blue bubbles have white text; desktop keeps its original colors',
      (tester) async {
    for (final mobile in [true, false]) {
      await pump(
          tester,
          ChatMessageBubble(
              mine: true,
              at: DateTime(2026, 11, 20, 10),
              mobileStyle: mobile,
              child: const Text('Gracias, quedo atento.')));
      final textContext = tester.element(find.text('Gracias, quedo atento.'));
      expect(DefaultTextStyle.of(textContext).style.color,
          mobile ? Colors.white : isNot(Colors.white));
      final background = tester
          .widget<DecoratedBox>(find
              .ancestor(
                  of: find.text('Gracias, quedo atento.'),
                  matching: find.byType(DecoratedBox))
              .first)
          .decoration as BoxDecoration;
      expect(background.color, mobile ? mobileChatBlue : isNot(mobileChatBlue));
    }
  });

  testWidgets('selects message text for copying with platform controls',
      (tester) async {
    String? copied;
    final channel =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    channel.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
        () => channel.setMockMethodCallHandler(SystemChannels.platform, null));
    const body = 'Código ABC123 disponible';

    final mobile = defaultTargetPlatform == TargetPlatform.android;
    await pump(
      tester,
      ChatMessageBubble(
        mine: mobile,
        at: DateTime(2026, 11, 20, 10),
        author: 'Repuestos Delta',
        mobileStyle: mobile,
        child: const Text(body),
      ),
      width: mobile ? 390 : 1280,
    );
    final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(body), matching: find.byType(RichText)));
    final start = body.indexOf('ABC123');
    final end = mobile ? start + 'ABC123'.length : body.length;
    final selection = paragraph
        .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end))
        .single
        .toRect();
    Offset positionAt(int index) {
      final caret =
          paragraph.getOffsetForCaret(TextPosition(offset: index), Rect.zero);
      return paragraph.localToGlobal(Offset(caret.dx, selection.center.dy));
    }

    if (mobile) {
      await tester.longPressAt(paragraph.localToGlobal(selection.center));
      await tester.pumpAndSettle();
      expect(paragraph.selections,
          [TextSelection(baseOffset: start, extentOffset: end)]);
      if (!kIsWeb) await tester.tap(find.text('Copy'));
    } else {
      final gesture = await tester.startGesture(positionAt(start),
          kind: PointerDeviceKind.mouse);
      await tester.pump();
      await gesture.moveTo(positionAt(end));
      await gesture.up();
      await tester.pump();
      if (kIsWeb) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      } else {
        final contextClick = await tester.startGesture(
          paragraph.localToGlobal(selection.center),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await contextClick.up();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy'));
      }
    }
    await tester.pumpAndSettle();
    expect(
      find.descendant(
          of: find.byType(ChatMessageBubble),
          matching: find.byType(TextButton)),
      findsNothing,
    );
    if (!(mobile && kIsWeb)) expect(copied, body.substring(start, end));
    expect(tester.takeException(), isNull);
  },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.windows,
      }));

  testWidgets(
      'order context keeps mixed status truth, real navigation and fits enlarged text',
      (tester) async {
    var opened = false;
    final thread = OrderChatThread(
        primaryRequestId: 'order',
        requestIds: const ['order'],
        title: order.productName!,
        counterpartName: 'Delta',
        status: 'mixed',
        statusLabel: 'Varios estados',
        canReply: true,
        lines: const [order]);
    await pump(tester,
        MobileOrderChatCard(thread: thread, onOpenOrder: () => opened = true),
        width: 320, scale: 1.6);
    expect(find.text('Varios estados'), findsOneWidget);
    await tester.tap(find.text('Ver pedido →'));
    expect(opened, isTrue);
    expect(tester.takeException(), isNull);
  });
}
