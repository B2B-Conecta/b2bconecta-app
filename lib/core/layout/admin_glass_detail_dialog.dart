import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/ios_chrome.dart';

class AdminGlassDetailDialog extends StatelessWidget {
  const AdminGlassDetailDialog({
    super.key,
    required this.title,
    required this.child,
    required this.actions,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: IosGlass(
        tint: theme.dialogSurface.withOpacity(highContrast ? 1 : .82),
        border: theme.borderStrong,
        radius: BorderRadius.circular(22),
        blur: !highContrast,
        child: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
                  child: child,
                ),
              ),
              Divider(height: 1, color: theme.borderSubtle),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: OverflowBar(
                  spacing: 4,
                  alignment: MainAxisAlignment.end,
                  overflowAlignment: OverflowBarAlignment.end,
                  children: actions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
