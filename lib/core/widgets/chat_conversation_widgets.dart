import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

/// Determina si el compositor debe enviar con Enter (teclado físico / escritorio)
/// o conservar Enter como salto de línea (teclado táctil móvil).
bool defaultChatComposerEnterToSend({required bool mobileStyle}) {
  if (mobileStyle) return false;
  if (kIsWeb) return true;
  return switch (defaultTargetPlatform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux =>
      true,
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia =>
      false,
  };
}

/// Atajo unificado para compositores de chat:
/// - `Enter` envía usando la misma acción que el botón.
/// - `Shift + Enter` inserta salto de línea.
/// - Durante composición IME (`composing`), deja que Enter confirme el texto.
/// - Evita envíos duplicados al mantener Enter presionado o mientras envía.
KeyEventResult handleChatComposerKeyEvent({
  required KeyEvent event,
  required TextEditingController controller,
  required bool canSend,
  required bool sending,
  required bool enterToSend,
  required VoidCallback onSend,
}) {
  if (!enterToSend) return KeyEventResult.ignored;

  final isEnter = event.logicalKey == LogicalKeyboardKey.enter ||
      event.logicalKey == LogicalKeyboardKey.numpadEnter;
  if (!isEnter) return KeyEventResult.ignored;

  // Respetar composición IME activa (dejar que Enter confirme el texto).
  final composing = controller.value.composing;
  if (composing.isValid && !composing.isCollapsed) {
    return KeyEventResult.ignored;
  }

  // Shift + Enter inserta un salto de línea.
  if (HardwareKeyboard.instance.isShiftPressed) {
    return KeyEventResult.ignored;
  }

  // Evitar envíos duplicados al mantener Enter presionado.
  if (event is KeyRepeatEvent) {
    return KeyEventResult.handled;
  }
  if (event is! KeyDownEvent) {
    return KeyEventResult.ignored;
  }

  if (!sending && canSend) {
    onSend();
  }
  return KeyEventResult.handled;
}

class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.onSend,
    required this.sending,
    this.focusNode,
    this.hint = 'Escribe un mensaje…',
    this.leading,
    this.contextNote,
    this.hasAttachment = false,
    this.mobileStyle = false,
    this.enterToSend,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final bool sending;
  final FocusNode? focusNode;
  final String hint;
  final Widget? leading;
  final Widget? contextNote;
  final bool hasAttachment;
  final bool mobileStyle;
  final bool? enterToSend;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  FocusNode? _ownedFocusNode;
  FocusNode? _attachedFocusNode;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_ownedFocusNode ??= FocusNode());

  bool get _enterToSend =>
      widget.enterToSend ??
      defaultChatComposerEnterToSend(mobileStyle: widget.mobileStyle);

  bool get _canSend =>
      widget.hasAttachment || widget.controller.text.trim().isNotEmpty;

  KeyEventResult _onFocusKeyEvent(FocusNode _, KeyEvent event) =>
      handleChatComposerKeyEvent(
        event: event,
        controller: widget.controller,
        canSend: _canSend,
        sending: widget.sending,
        enterToSend: _enterToSend,
        onSend: widget.onSend,
      );

  void _attachKeyHandler() {
    final node = _effectiveFocusNode;
    if (_attachedFocusNode == node) return;
    if (_attachedFocusNode?.onKeyEvent == _onFocusKeyEvent) {
      _attachedFocusNode?.onKeyEvent = null;
    }
    node.onKeyEvent = _onFocusKeyEvent;
    _attachedFocusNode = node;
  }

  @override
  void initState() {
    super.initState();
    _attachKeyHandler();
  }

  @override
  void didUpdateWidget(covariant ChatComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      _attachKeyHandler();
    }
  }

  @override
  void dispose() {
    if (_attachedFocusNode?.onKeyEvent == _onFocusKeyEvent) {
      _attachedFocusNode?.onKeyEvent = null;
    }
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final enterToSend = _enterToSend;
    final focusNode = _effectiveFocusNode;

    return Container(
      margin: widget.mobileStyle ? const EdgeInsets.fromLTRB(8, 4, 8, 8) : null,
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        border: widget.mobileStyle
            ? Border.all(color: theme.borderSubtle)
            : Border(top: BorderSide(color: theme.borderSubtle)),
        borderRadius: widget.mobileStyle ? BorderRadius.circular(26) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.contextNote != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: widget.contextNote,
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (widget.leading != null) ...[
                  widget.leading!,
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    focusNode: focusNode,
                    readOnly: widget.sending,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.newline,
                      style: TextStyle(
                        fontSize: widget.mobileStyle ? 14 : 13.5,
                        color: theme.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: widget.hint,
                        hintStyle: TextStyle(
                          color: widget.mobileStyle
                              ? theme.textSecondary
                              : theme.textMuted,
                        ),
                        filled: true,
                        fillColor: theme.surfaceSubtle,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            widget.mobileStyle ? 24 : 12,
                          ),
                          borderSide: BorderSide(color: theme.borderSubtle),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            widget.mobileStyle ? 24 : 12,
                          ),
                          borderSide: BorderSide(color: theme.borderSubtle),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            widget.mobileStyle ? 24 : 12,
                          ),
                          borderSide:
                              BorderSide(color: theme.brand, width: 1.6),
                        ),
                      ),
                    ),
                ),
                const SizedBox(width: 8),
                ListenableBuilder(
                  listenable: widget.controller,
                  builder: (context, _) {
                    final sendBg =
                        Theme.of(context).brightness == Brightness.dark
                            ? theme.brand
                            : AppColors.primaryAction;
                    final onSendFg = Theme.of(context).colorScheme.onPrimary;
                    final canTap = !widget.sending && _canSend;
                    return Semantics(
                      button: true,
                      enabled: canTap,
                      label: 'Enviar mensaje',
                      child: Tooltip(
                        message:
                            enterToSend ? 'Enviar (Enter)' : 'Enviar mensaje',
                        child: Material(
                          color: canTap ? sendBg : sendBg.withOpacity(0.45),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            focusColor: theme.brand.withOpacity(0.28),
                            onTap: canTap ? widget.onSend : null,
                            child: SizedBox(
                              width: widget.mobileStyle ? 48 : 40,
                              height: widget.mobileStyle ? 48 : 40,
                              child: Center(
                                child: widget.sending
                                    ? SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: onSendFg,
                                        ),
                                      )
                                    : MaterialLucideIcon(
                                        Icons.send_rounded,
                                        size: 18,
                                        color: onSendFg,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ChatConversationNotice extends StatelessWidget {
  const ChatConversationNotice({
    super.key,
    required this.title,
    this.description,
    this.icon,
    this.onRetry,
  });

  final String title;
  final String? description;
  final IconData? icon;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon == null
                ? LucideIcon(
                    LucideGlyph.messageCircle,
                    size: 28,
                    color: theme.textMuted,
                  )
                : MaterialLucideIcon(icon, size: 28, color: theme.textMuted),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: theme.textPrimary,
              ),
            ),
            if (description != null) ...[
              const SizedBox(height: 4),
              Text(
                description!,
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.textSecondary, fontSize: 12),
              ),
            ],
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: const Text('Reintentar')),
          ],
        ),
      ),
    );
  }
}

class ChatTimeline extends StatelessWidget {
  const ChatTimeline({
    super.key,
    required this.itemCount,
    required this.dateAt,
    required this.messageAt,
    this.mobileStyle = false,
  });

  final int itemCount;
  final DateTime? Function(int index) dateAt;
  final Widget Function(int index) messageAt;
  final bool mobileStyle;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return ListView.builder(
      reverse: true,
      primary: false,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        final i = itemCount - 1 - index;
        final date = dateAt(i)?.toLocal();
        final previous = i == 0 ? null : dateAt(i - 1)?.toLocal();
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            children: [
              if (date != null && !DateUtils.isSameDay(date, previous))
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
                  child: Container(
                      padding: mobileStyle
                          ? const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 5)
                          : null,
                      decoration: mobileStyle
                          ? BoxDecoration(
                              color: theme.brandContainer,
                              borderRadius: BorderRadius.circular(20))
                          : null,
                      child: Text(
                        mobileStyle && DateUtils.isSameDay(date, DateTime.now())
                            ? 'Hoy'
                            : formatEsShortDate(date),
                        style: TextStyle(
                          color: theme.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      )),
                ),
              messageAt(i),
            ],
          ),
        );
      },
    );
  }
}

class ChatMessageBubble extends StatelessWidget {
  const ChatMessageBubble({
    super.key,
    required this.mine,
    required this.at,
    required this.child,
    this.author,
    this.channelLabel,
    this.isAction = false,
    this.highlightAction = false,
    this.showDate = false,
    this.use12HourClock = false,
    this.mobileStyle = false,
  });

  final bool mine;
  final DateTime? at;
  final String? author;

  /// Etiqueta de canal opcional (p. ej. hilos históricos o vistas sin encabezado por canal).
  /// Hereda automáticamente contraste `onPrimary` en burbujas salientes azules.
  final String? channelLabel;
  final bool isAction;
  final bool highlightAction;
  final bool showDate;

  /// Hora de 12 horas (`10:32 AM`). El panel estrecho sigue en 24 h.
  final bool use12HourClock;
  final bool mobileStyle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final local = at?.toLocal();
    final formats = MaterialLocalizations.of(context);
    final time = local == null
        ? null
        : use12HourClock
            ? _clock12h(local)
            : formats.formatTimeOfDay(
                TimeOfDay.fromDateTime(local),
                alwaysUse24HourFormat: true,
              );
    return LayoutBuilder(builder: (context, constraints) {
      final maxWidth = (constraints.maxWidth * (isAction ? 0.96 : 0.86))
          .clamp(0.0, 500.0)
          .toDouble();
      final ownPrimary = mobileStyle && mine && (!isAction || highlightAction);
      final Color bubbleBg;
      if (ownPrimary) {
        bubbleBg = isDark ? theme.brand : AppColors.primaryAction;
      } else if (isAction) {
        bubbleBg = theme.surfaceCard;
      } else if (mine) {
        bubbleBg = theme.brandContainer;
      } else {
        bubbleBg = theme.surfaceSubtle;
      }
      final Color primaryFg = ownPrimary ? onPrimary : theme.textPrimary;
      final Color secondaryFg = ownPrimary ? onPrimary : theme.textSecondary;

      return Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: bubbleBg,
              border: ownPrimary
                  ? null
                  : isAction
                      ? Border.all(color: theme.borderSubtle)
                      : Border.all(
                          color: mine
                              ? theme.brand.withOpacity(0.20)
                              : theme.borderSubtle,
                        ),
              borderRadius: BorderRadius.circular(isAction
                  ? 14
                  : mobileStyle
                      ? 18
                      : 12),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (author != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        author!,
                        style: TextStyle(
                          color: secondaryFg,
                          fontWeight: FontWeight.w700,
                          fontSize: ownPrimary ? 11.5 : 11,
                        ),
                      ),
                    ),
                  if (channelLabel != null && channelLabel!.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        channelLabel!,
                        style: TextStyle(
                          color: secondaryFg,
                          fontWeight: FontWeight.w600,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                  DefaultTextStyle.merge(
                    style: TextStyle(
                      color: primaryFg,
                      fontSize: mobileStyle ? 15 : 13.5,
                      height: 1.35,
                    ),
                    child: SelectionArea(child: child),
                  ),
                  if (time != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        showDate
                            ? '${formatEsShortDate(local!)} · $time'
                            : time,
                        style: TextStyle(
                          color: secondaryFg,
                          fontWeight:
                              ownPrimary ? FontWeight.w500 : FontWeight.w400,
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

String _clock12h(DateTime d) {
  final suffix = d.hour >= 12 ? 'PM' : 'AM';
  final hour12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final min = d.minute.toString().padLeft(2, '0');
  return '$hour12:$min $suffix';
}
