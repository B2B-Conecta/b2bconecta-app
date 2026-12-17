import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

class ChatComposer extends StatelessWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.onSend,
    required this.sending,
    this.hint = 'Escribe un mensaje…',
    this.leading,
    this.contextNote,
    this.hasAttachment = false,
    this.mobileStyle = false,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final bool sending;
  final String hint;
  final Widget? leading;
  final Widget? contextNote;
  final bool hasAttachment;
  final bool mobileStyle;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      margin: mobileStyle ? const EdgeInsets.fromLTRB(8, 4, 8, 8) : null,
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        border: mobileStyle
            ? Border.all(color: theme.borderSubtle)
            : Border(top: BorderSide(color: theme.borderSubtle)),
        borderRadius: mobileStyle ? BorderRadius.circular(26) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (contextNote != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: contextNote,
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 4)],
                Expanded(
                  child: TextField(
                    controller: controller,
                    enabled: !sending,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.newline,
                    style: TextStyle(
                      fontSize: mobileStyle ? 14 : 13.5,
                      color: theme.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: hint,
                      hintStyle: TextStyle(
                          color: mobileStyle
                              ? theme.textSecondary
                              : theme.textMuted),
                      filled: true,
                      fillColor: theme.surfaceSubtle,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(mobileStyle ? 24 : 12),
                        borderSide: BorderSide(color: theme.borderSubtle),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(mobileStyle ? 24 : 12),
                        borderSide: BorderSide(color: theme.borderSubtle),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(mobileStyle ? 24 : 12),
                        borderSide: BorderSide(color: theme.brand, width: 1.4),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) {
                    final sendBg =
                        Theme.of(context).brightness == Brightness.dark
                            ? theme.brand
                            : AppColors.primaryAction;
                    final onSendFg = Theme.of(context).colorScheme.onPrimary;
                    return Tooltip(
                      message: 'Enviar mensaje',
                      child: Material(
                        color: sendBg,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: sending ||
                                  (!hasAttachment &&
                                      controller.text.trim().isEmpty)
                              ? null
                              : onSend,
                          child: SizedBox(
                            width: mobileStyle ? 48 : 40,
                            height: mobileStyle ? 48 : 40,
                            child: Center(
                              child: sending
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
