import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../layout/app_breakpoints.dart';
import 'aliado_header_metrics.dart';
import 'aliado_home_header.dart';
import 'b2b_header_title.dart';
import 'lucide_icon.dart';

AppBar importerWorkflowAppBar(
  BuildContext context,
  String title, {
  String? subtitle,
  Widget? leading,
  List<Widget>? actions,
  PreferredSizeWidget? bottom,
  bool primary = true,
  AppBar Function()? desktop,
}) {
  final showBack = ModalRoute.of(context)?.impliesAppBarDismissal == true;
  if (MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu) {
    return desktop?.call() ??
        AppBar(
          title: Text(title),
          primary: primary,
          leading: leading,
          actions: actions,
          bottom: bottom,
        );
  }

  const titleSize = 17.0;
  const subtitleSize = 12.0;
  final scale = MediaQuery.textScalerOf(context);
  final textHeight = B2bHeaderTitle.singleLineToolbarHeight(
    context,
    titleFontSize: titleSize,
  );

  return AppBar(
    primary: primary,
    automaticallyImplyLeading: false,
    leading: leading ??
        (showBack
            ? IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.maybePop(context),
                icon: const LucideIcon(LucideGlyph.arrowLeft, size: 21),
              )
            : null),
    titleSpacing: leading != null || showBack ? 4 : 16,
    centerTitle: false,
    toolbarHeight: math.max(
      AliadoHeaderMetrics.toolbarHeight(context),
      textHeight + (subtitle == null ? 0 : scale.scale(subtitleSize) * 1.12),
    ),
    backgroundColor: AliadoHomeHeader.surfaceColor(context),
    foregroundColor: Colors.white,
    elevation: 0,
    scrolledUnderElevation: 0,
    surfaceTintColor: Colors.transparent,
    systemOverlayStyle: SystemUiOverlayStyle.light,
    shape: const RoundedRectangleBorder(borderRadius: AliadoHomeHeader.radius),
    title: B2bHeaderTitle(
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: titleSize,
          fontWeight: FontWeight.w700,
          height: 1.12,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFE5EFFF),
                fontSize: subtitleSize,
                height: 1.12,
              ),
            ),
      showSignatureWithSubtitle: subtitle != null,
    ),
    actions: actions,
    bottom: bottom,
  );
}

Widget importerPanelHeader(
  BuildContext context,
  String title, {
  String closeLabel = 'Cerrar',
  List<Widget>? actions,
}) {
  final bar = importerWorkflowAppBar(
    context,
    title,
    primary: false,
    leading: IconButton(
      tooltip: closeLabel,
      onPressed: () => Navigator.maybePop(context),
      icon: const LucideIcon(LucideGlyph.close, size: 21),
    ),
    actions: actions,
  );
  return SizedBox(height: bar.preferredSize.height, child: bar);
}
