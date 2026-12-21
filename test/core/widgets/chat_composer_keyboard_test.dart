import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/chat_conversation_widgets.dart';

Widget _wrapWithTheme(Widget child, {Brightness brightness = Brightness.light}) {
  final isDark = brightness == Brightness.dark;
  return MaterialApp(
    theme: ThemeData(
      brightness: brightness,
      extensions: <ThemeExtension<dynamic>>[
        isDark ? B2BThemeExtension.dark : B2BThemeExtension.light,
      ],
    ),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  group('ChatComposer keyboard shortcuts & focus', () {
    testWidgets(
      'Enter envía en escritorio/web sin insertar salto de línea y conserva el foco',
      (tester) async {
        final controller = TextEditingController();
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        final sent = <String>[];
        var sending = false;

        await tester.pumpWidget(
          _wrapWithTheme(
            StatefulBuilder(
              builder: (context, setState) {
                return ChatComposer(
                  controller: controller,
                  focusNode: focusNode,
                  enterToSend: true,
                  sending: sending,
                  onSend: () {
                    final text = controller.text.trim();
                    if (text.isEmpty || sending) return;
                    setState(() => sending = true);
                    sent.add(text);
                    controller.clear();
                    setState(() => sending = false);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      focusNode.requestFocus();
                    });
                  },
                );
              },
            ),
          ),
        );

        await tester.tap(find.byType(TextField));
        await tester.pump();
        expect(focusNode.hasFocus, isTrue);

        await tester.enterText(find.byType(TextField), 'Pedido listo');
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(sent, ['Pedido listo']);
        expect(controller.text, isEmpty);
        expect(focusNode.hasFocus, isTrue);
      },
    );

    testWidgets(
      'Shift + Enter inserta salto de línea y no dispara envío',
      (tester) async {
        final controller = TextEditingController(text: 'Línea 1');
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        var sendCount = 0;

        await tester.pumpWidget(
          _wrapWithTheme(
            ChatComposer(
              controller: controller,
              focusNode: focusNode,
              enterToSend: true,
              sending: false,
              onSend: () => sendCount++,
            ),
          ),
        );

        await tester.tap(find.byType(TextField));
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();

        expect(sendCount, 0);
      },
    );

    testWidgets(
      'IME composing activo ignora Enter para permitir confirmar composición',
      (tester) async {
        final controller = TextEditingController.fromValue(
          const TextEditingValue(
            text: 'hola',
            selection: TextSelection.collapsed(offset: 4),
            composing: TextRange(start: 0, end: 4),
          ),
        );
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        var sendCount = 0;

        await tester.pumpWidget(
          _wrapWithTheme(
            ChatComposer(
              controller: controller,
              focusNode: focusNode,
              enterToSend: true,
              sending: false,
              onSend: () => sendCount++,
            ),
          ),
        );

        await tester.tap(find.byType(TextField));
        await tester.pump();

        // Restauramos el rango composing después del tap para simular IME activo.
        controller.value = const TextEditingValue(
          text: 'hola',
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 0, end: 4),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        expect(sendCount, 0);
      },
    );

    testWidgets(
      'Teclado táctil móvil conserva salto de línea, botón Enviar y tooltip sin (Enter)',
      (tester) async {
        final controller = TextEditingController(text: 'Hola móvil');
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        var sendCount = 0;

        await tester.pumpWidget(
          _wrapWithTheme(
            ChatComposer(
              controller: controller,
              focusNode: focusNode,
              mobileStyle: true,
              sending: false,
              onSend: () => sendCount++,
            ),
          ),
        );

        expect(find.byTooltip('Enviar mensaje'), findsOneWidget);
        expect(find.byTooltip('Enviar (Enter)'), findsNothing);

        await tester.tap(find.byType(TextField));
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(sendCount, 0);

        await tester.tap(find.byTooltip('Enviar mensaje'));
        await tester.pump();
        expect(sendCount, 1);
      },
    );

    testWidgets(
      'Evita envíos duplicados al mantener Enter presionado o mientras envía',
      (tester) async {
        final controller = TextEditingController(text: 'Sin duplicar');
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        var sendCount = 0;
        var sending = false;
        final completer = Completer<void>();

        await tester.pumpWidget(
          _wrapWithTheme(
            StatefulBuilder(
              builder: (context, setState) {
                return ChatComposer(
                  controller: controller,
                  focusNode: focusNode,
                  enterToSend: true,
                  sending: sending,
                  onSend: () {
                    if (sending) return;
                    sendCount++;
                    setState(() => sending = true);
                    completer.future.then((_) {
                      if (context.mounted) {
                        setState(() => sending = false);
                      }
                    });
                  },
                );
              },
            ),
          ),
        );

        await tester.tap(find.byType(TextField));
        await tester.pump();

        // KeyDown inicia el envío; KeyRepeat y taps adicionales mientras envía se ignoran.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await tester.tap(find.byTooltip('Enviar (Enter)'));
        await tester.pump();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        expect(sendCount, 1);

        completer.complete();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Envío con adjunto pendiente (sin texto) funciona con Enter',
      (tester) async {
        final controller = TextEditingController();
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        var sendCount = 0;

        await tester.pumpWidget(
          _wrapWithTheme(
            ChatComposer(
              controller: controller,
              focusNode: focusNode,
              enterToSend: true,
              hasAttachment: true,
              sending: false,
              onSend: () => sendCount++,
            ),
          ),
        );

        await tester.tap(find.byType(TextField));
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        expect(sendCount, 1);
      },
    );

    testWidgets(
      'Error recuperable conserva borrador y adjunto para reintentar',
      (tester) async {
        final controller = TextEditingController(text: 'Adjunto factura');
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        var attempts = 0;
        var hasAttachment = true;

        await tester.pumpWidget(
          _wrapWithTheme(
            StatefulBuilder(
              builder: (context, setState) {
                return ChatComposer(
                  controller: controller,
                  focusNode: focusNode,
                  enterToSend: true,
                  hasAttachment: hasAttachment,
                  sending: false,
                  onSend: () {
                    attempts++;
                    if (attempts == 1) {
                      // Simula error de red recuperable: no limpia borrador ni adjunto.
                      return;
                    }
                    controller.clear();
                    setState(() => hasAttachment = false);
                  },
                );
              },
            ),
          ),
        );

        await tester.tap(find.byType(TextField));
        await tester.pump();

        // Primer intento falla: borrador y adjunto intactos.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(attempts, 1);
        expect(controller.text, 'Adjunto factura');
        expect(hasAttachment, isTrue);

        // Reintento exitoso limpia ambos.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(attempts, 2);
        expect(controller.text, isEmpty);
        expect(hasAttachment, isFalse);
      },
    );

    testWidgets(
      'Tooltip Enviar (Enter), etiqueta accesible Enviar mensaje y foco Tab en claro/oscuro',
      (tester) async {
        for (final brightness in Brightness.values) {
          final controller = TextEditingController(text: 'Hola');
          final focusNode = FocusNode();
          addTearDown(controller.dispose);
          addTearDown(focusNode.dispose);

          await tester.pumpWidget(
            _wrapWithTheme(
              ChatComposer(
                controller: controller,
                focusNode: focusNode,
                enterToSend: true,
                sending: false,
                onSend: () {},
              ),
              brightness: brightness,
            ),
          );

          expect(find.byTooltip('Enviar (Enter)'), findsOneWidget);
          expect(find.bySemanticsLabel('Enviar mensaje'), findsOneWidget);

          // Navegación con Tab: TextField -> botón Enviar
          await tester.tap(find.byType(TextField));
          await tester.pump();
          expect(focusNode.hasFocus, isTrue);

          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          expect(focusNode.hasFocus, isFalse);
        }
      },
    );

    test('handleChatComposerKeyEvent respeta KeyRepeatEvent y IME composing', () {
      final controller = TextEditingController.fromValue(
        const TextEditingValue(
          text: 'test',
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 0, end: 4),
        ),
      );
      addTearDown(controller.dispose);

      var calls = 0;

      // IME composing -> ignored
      final composingResult = handleChatComposerKeyEvent(
        event: const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.enter,
          logicalKey: LogicalKeyboardKey.enter,
          timeStamp: Duration.zero,
        ),
        controller: controller,
        canSend: true,
        sending: false,
        enterToSend: true,
        onSend: () => calls++,
      );
      expect(composingResult, KeyEventResult.ignored);
      expect(calls, 0);

      // Sin composing + KeyRepeatEvent -> handled sin enviar
      controller.value = const TextEditingValue(
        text: 'test',
        selection: TextSelection.collapsed(offset: 4),
      );
      final repeatResult = handleChatComposerKeyEvent(
        event: const KeyRepeatEvent(
          physicalKey: PhysicalKeyboardKey.enter,
          logicalKey: LogicalKeyboardKey.enter,
          timeStamp: Duration(milliseconds: 100),
        ),
        controller: controller,
        canSend: true,
        sending: false,
        enterToSend: true,
        onSend: () => calls++,
      );
      expect(repeatResult, KeyEventResult.handled);
      expect(calls, 0);

      // Sin composing + KeyDownEvent -> handled y envía una vez
      final downResult = handleChatComposerKeyEvent(
        event: const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.enter,
          logicalKey: LogicalKeyboardKey.enter,
          timeStamp: Duration(milliseconds: 200),
        ),
        controller: controller,
        canSend: true,
        sending: false,
        enterToSend: true,
        onSend: () => calls++,
      );
      expect(downResult, KeyEventResult.handled);
      expect(calls, 1);
    });

    testWidgets(
      'Cambio de canal en Admin durante envío conserva borrador por canal',
      (tester) async {
        final drafts = <String, String>{
          'admin_aliado': 'Mensaje al minorista',
          'admin_importador': 'Borrador para mayorista',
        };
        var activeChannel = 'admin_aliado';
        final controller = TextEditingController(text: drafts[activeChannel]);
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        var sending = false;
        final sendCompleter = Completer<void>();

        await tester.pumpWidget(
          _wrapWithTheme(
            StatefulBuilder(
              builder: (context, setState) {
                void switchChannel(String next) {
                  drafts[activeChannel] = controller.text;
                  setState(() {
                    activeChannel = next;
                    controller.text = drafts[next] ?? '';
                  });
                }

                Future<void> send() async {
                  if (sending) return;
                  final channelAtSend = activeChannel;
                  setState(() => sending = true);
                  await sendCompleter.future;
                  drafts.remove(channelAtSend);
                  if (context.mounted) {
                    setState(() {
                      sending = false;
                      if (activeChannel == channelAtSend) {
                        controller.clear();
                      }
                    });
                  }
                }

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: () => switchChannel('admin_importador'),
                      child: const Text('Cambiar a Mayorista'),
                    ),
                    ChatComposer(
                      controller: controller,
                      focusNode: focusNode,
                      enterToSend: true,
                      sending: sending,
                      onSend: send,
                    ),
                  ],
                );
              },
            ),
          ),
        );

        await tester.tap(find.byType(TextField));
        await tester.pump();

        // Inicia envío por Enter en canal admin_aliado
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(sending, isTrue);

        // Admin cambia a canal admin_importador mientras el envío está en vuelo
        await tester.tap(find.text('Cambiar a Mayorista'));
        await tester.pump();
        expect(controller.text, 'Borrador para mayorista');

        // Completa el envío de admin_aliado: solo limpia admin_aliado, conserva admin_importador
        sendCompleter.complete();
        await tester.pumpAndSettle();

        expect(drafts.containsKey('admin_aliado'), isFalse);
        expect(controller.text, 'Borrador para mayorista');
      },
    );
  });
}
