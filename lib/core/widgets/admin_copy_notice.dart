import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';

import 'app_notice_message.dart';

OverlayEntry? _currentNotice;
Timer? _dismissNotice;

Future<void> copyWithAdminNotice(
  BuildContext context, {
  required String value,
  required String confirmation,
}) async {
  var copied = true;
  try {
    await Clipboard.setData(ClipboardData(text: value));
  } catch (_) {
    copied = false;
  }
  if (!context.mounted) return;

  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final theme = B2BThemeExtension.of(context);
  final topInset = MediaQuery.viewPaddingOf(context).top;
  final duration = MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 160);

  _dismissNotice?.cancel();
  _currentNotice?.remove();
  final notice = OverlayEntry(
    builder: (_) => Positioned(
      top: topInset + 16,
      left: 16,
      right: 16,
      child: IgnorePointer(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: duration,
              curve: Curves.easeOutCubic,
              builder: (_, opacity, child) => Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(0, -6 * (1 - opacity)),
                  child: child,
                ),
              ),
              child: Material(
                color: theme.surfaceElevated,
                elevation: 6,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: theme.borderStrong),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: DefaultTextStyle(
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      child: copied
                          ? AppNoticeMessage.success(confirmation)
                          : const AppNoticeMessage.error('No se pudo copiar'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(notice);
  _currentNotice = notice;
  _dismissNotice = Timer(const Duration(seconds: 3), () {
    notice.remove();
    _currentNotice = null;
  });
}
