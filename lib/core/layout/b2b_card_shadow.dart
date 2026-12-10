import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';

/// Adds the shared card shadow outside a surface that already draws its border.
class B2bCardShadow extends StatelessWidget {
  const B2bCardShadow({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          boxShadow: B2BThemeExtension.cardShadowOf(context),
        ),
        child: child,
      );
}
