import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';

class ImporterPriorityAction {
  const ImporterPriorityAction({
    required this.label,
    required this.value,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.iconColor,
    this.glyph,
    this.cta,
    this.footnote,
    this.attention = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? iconColor;
  final LucideGlyph? glyph;
  final String? cta;
  final String? footnote;

  /// Resalta el valor cuando hay trabajo pendiente.
  final bool attention;
}

/// Accesos del panel del importador. El valor "—" se usa si el conteo falló.
class ImporterPriorityActions extends StatelessWidget {
  const ImporterPriorityActions({
    super.key,
    required this.actions,
    this.mobileHome = false,
  });

  final List<ImporterPriorityAction> actions;
  final bool mobileHome;

  @override
  Widget build(BuildContext context) {
    return Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (actions.isEmpty) return const SizedBox.shrink();
                const gap = 10.0;
                final tileWidth =
                    (constraints.maxWidth - gap * (actions.length - 1)) /
                        actions.length;
                // Las tarjetas comparten altura y crecen con el texto.
                return IntrinsicHeight(
                    child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: gap),
                      Expanded(
                          child: ConstrainedBox(
                              constraints: BoxConstraints(
                                // Un poco más de aire en móvil: valor + label +
                                // footnote/CTA no deben desbordar 1px.
                                minHeight: mobileHome ? 126 : tileWidth,
                              ),
                              child: _priorityCard(i))),
                    ],
                  ],
                ));
              },
            )));
  }

  Widget _priorityCard(int index) {
    final primary = mobileHome && index == 0;
    final card = ImporterPriorityCard(
      action: actions[index],
      mobileHome: mobileHome,
      primary: primary,
    );
    return primary
        ? ImporterTourAnchor(
            target: ImporterTourTarget.homePriorities,
            priority: 2,
            advanceOnTap: false,
            child: card,
          )
        : card;
  }
}

class ImporterPriorityCard extends StatelessWidget {
  const ImporterPriorityCard(
      {super.key,
      required this.action,
      this.compact = false,
      this.mobileHome = false,
      this.primary = false});

  final ImporterPriorityAction action;
  final bool compact;
  final bool mobileHome;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final accent = action.iconColor ?? theme.brand;
    final valueColor = action.attention ? theme.brand : theme.textPrimary;
    final footnoteColor =
        action.footnote == 'Al día' ? theme.successFg : theme.textSecondary;
    Widget glyph() {
      final icon = action.glyph == null
          ? MaterialLucideIcon(action.icon, color: accent, size: compact ? 22 : 20)
          : LucideIcon(action.glyph!, size: compact ? 20 : 18, color: accent);
      return ExcludeSemantics(child: icon);
    }

    Widget valueText(double size) => ExcludeSemantics(
          child: Text(
            action.value,
            maxLines: mobileHome ? null : 1,
            overflow: mobileHome ? null : TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w800,
              color: valueColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );

    final body = Column(
      // En móvil las tarjetas se estiran a la misma altura: el Column debe
      // ocupar todo el alto para que el Spacer no genere overflow de 1px.
      mainAxisSize: mobileHome ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          glyph(),
          const SizedBox(width: 8),
          Flexible(
              child: valueText(mobileHome
                  ? 21
                  : compact
                      ? 26
                      : 24)),
          if (action.attention && !mobileHome) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: theme.brandContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Urgente',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: theme.brand,
                ),
              ),
            ),
          ],
        ]),
        SizedBox(height: mobileHome ? 4 : 6),
        Text(
          action.label,
          maxLines: mobileHome ? 2 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: compact ? 13 : 12,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: theme.textSecondary,
          ),
        ),
        if (action.footnote != null) ...[
          const SizedBox(height: 2),
          Text(
            action.footnote!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: footnoteColor,
            ),
          ),
        ],
        if (action.cta != null) ...[
          if (mobileHome) const Spacer(flex: 1),
          SizedBox(height: mobileHome ? 6 : 6),
          DecoratedBox(
            decoration: BoxDecoration(
              color: primary ? theme.brand : null,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: primary
                  ? const EdgeInsets.symmetric(horizontal: 9, vertical: 6)
                  : EdgeInsets.zero,
              child: Text(
                primary ? action.cta!.replaceFirst(' →', '') : action.cta!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: primary ? theme.surfaceCard : theme.brand,
                ),
              ),
            ),
          ),
        ],
      ],
    );

    final card = Semantics(
      label: '${action.value} ${action.label}',
      button: action.onTap != null,
      child: Material(
        color: primary ? theme.brandContainer : theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: action.onTap,
          hoverColor: theme.brand.withOpacity(0.06),
          borderRadius: BorderRadius.circular(12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Padding(
              padding: EdgeInsets.all(compact ? 14 : 10),
              child: body,
            ),
          ),
        ),
      ),
    );
    return action.tooltip == null
        ? card
        : Tooltip(message: action.tooltip!, child: card);
  }
}
