import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';

/// Scope limited to a full desktop order. Embedded and mobile cards stay compact.
class OrderDesktopFrame extends InheritedWidget {
  const OrderDesktopFrame(
      {super.key, required this.onBack, required super.child});
  final VoidCallback onBack;
  static OrderDesktopFrame? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OrderDesktopFrame>();
  @override
  bool updateShouldNotify(OrderDesktopFrame oldWidget) =>
      oldWidget.onBack != onBack;
}

BoxDecoration desktopOrderSurface(BuildContext context) {
  final theme = B2BThemeExtension.of(context);
  return BoxDecoration(
      color: theme.surfaceCard,
      border: Border.all(color: theme.borderSubtle),
      borderRadius: BorderRadius.circular(14),
      boxShadow: B2BThemeExtension.cardShadowOf(context));
}

class OrderSectionIcon extends StatelessWidget {
  const OrderSectionIcon(this.icon, {super.key});
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
        decoration: BoxDecoration(
            color: theme.brandContainer,
            borderRadius: BorderRadius.circular(9)),
        padding: const EdgeInsets.all(7),
        child: MaterialLucideIcon(icon, size: 18, color: theme.brand));
  }
}

/// Keep the existing expansion controllers and page storage keys.
class OrderHistorySurface extends StatelessWidget {
  const OrderHistorySurface({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (OrderDesktopFrame.of(context) == null) return child;
    return Container(
        decoration: desktopOrderSurface(context),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ExpansionTileTheme(
            data: ExpansionTileTheme.of(context).copyWith(
                shape: const Border(),
                collapsedShape: const Border(),
                iconColor: B2BThemeExtension.of(context).brand),
            child: child));
  }
}

/// Layout split-screen del detalle de pedido (~60 / 40).
class OrderDetailColumns extends StatelessWidget {
  const OrderDetailColumns({
    super.key,
    required this.primary,
    required this.secondary,
    this.mobileOrder,
    this.compact = false,
    this.breakpoint = 720,
    this.gap = 10,
  });

  final List<Widget> primary;
  final List<Widget> secondary;
  final List<Widget>? mobileOrder;
  final bool compact;

  /// Ancho mínimo para 2 columnas (detalle admin suele vivir en panel estrecho).
  final double breakpoint;
  final double gap;

  Widget _stack(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(height: compact ? 10 : gap),
            children[i],
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final useStack = constraints.maxWidth < breakpoint ||
            MediaQuery.textScalerOf(context).scale(14) > 20;
        if (useStack) {
          return _stack(mobileOrder ?? [...primary, ...secondary]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
                flex: OrderDesktopFrame.of(context) == null ? 3 : 17,
                child: _stack(primary)),
            SizedBox(width: gap + 4),
            Expanded(
                flex: OrderDesktopFrame.of(context) == null ? 2 : 10,
                child: _stack(secondary)),
          ],
        );
      },
    );
  }
}

/// Sección / tarjeta del detalle (tokens [B2BThemeExtension]).
class OrderDetailSection extends StatelessWidget {
  const OrderDetailSection({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.tonal = false,
    this.flat = false,
    this.raised = false,
    this.compact = true,
  });

  final String title;
  final Widget child;
  final IconData? icon;
  final bool tonal;
  final bool flat;
  final bool raised;

  /// Padding y tipografía más densos (detalle admin compacto).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final desktop =
        OrderDesktopFrame.of(context) != null && (!flat || raised) && !tonal;
    final pad = desktop
        ? 20.0
        : compact
            ? 14.0
            : 20.0;
    final titleSize = desktop
        ? 16.0
        : compact
            ? 13.5
            : 15.0;
    final gapAfterTitle = compact ? 10.0 : 16.0;

    return Container(
      padding: EdgeInsets.all(pad),
      decoration: desktop
          ? desktopOrderSurface(context)
          : BoxDecoration(
              color: tonal ? theme.surfaceSubtle : theme.surfaceCard,
              border:
                  flat || tonal ? null : Border.all(color: theme.borderSubtle),
              borderRadius: BorderRadius.circular(12),
              boxShadow:
                  raised ? B2BThemeExtension.cardShadowOf(context) : null,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                if (desktop)
                  OrderSectionIcon(icon!)
                else
                  MaterialLucideIcon(icon,
                      size: compact ? 17 : 19, color: theme.brand),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: titleSize,
                    fontWeight: FontWeight.w700,
                    color: theme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (desktop)
            Divider(height: 22, color: theme.borderSubtle)
          else
            SizedBox(height: compact ? 10 : gapAfterTitle),
          child,
        ],
      ),
    );
  }
}

/// Fila de información para las tarjetas de gestión de escritorio.
class OrderInfoRow extends StatelessWidget {
  const OrderInfoRow(this.icon, this.title,
      {super.key, this.subtitle, this.trailing});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(children: [
          Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: theme.brandContainer,
                  borderRadius: BorderRadius.circular(10)),
              child: MaterialLucideIcon(icon, size: 18, color: theme.brand)),
          const SizedBox(width: 12),
          Expanded(
              flex: 3,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            color: theme.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 14)),
                    if (subtitle?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: 4),
                      Text(subtitle!,
                          style: TextStyle(
                              color: theme.textSecondary,
                              fontSize: 13,
                              height: 1.4))
                    ],
                  ])),
          if (trailing case final end?) ...[
            const SizedBox(width: 8),
            Flexible(flex: 2, child: end)
          ]
        ]));
  }
}

class OrderTotalRow extends StatelessWidget {
  const OrderTotalRow(this.label, this.amount, {super.key, this.secondary});
  final String label, amount;
  final String? secondary;
  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
            color: theme.tableHeaderBg,
            borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.textPrimary))),
          Flexible(
              child:
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(amount,
                textAlign: TextAlign.end,
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary)),
            if (secondary case final value?)
              Text(value,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 12, color: theme.textSecondary))
          ]))
        ]));
  }
}

class OrderDocumentCards extends StatelessWidget {
  const OrderDocumentCards(
      {super.key,
      required this.invoice,
      required this.payment,
      required this.invoiceLabel,
      required this.paymentLabel,
      required this.amount,
      required this.party,
      this.status});
  final String invoiceLabel, paymentLabel, amount, party;
  final Widget invoice, payment;
  final String? status;
  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      OrderDetailSection(
          title: invoiceLabel,
          icon: Icons.receipt_long_outlined,
          raised: true,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            OrderInfoRow(Icons.business_outlined, party, subtitle: status),
            Divider(height: 18, color: theme.borderSubtle),
            invoice,
            const SizedBox(height: 12),
            OrderTotalRow('Importe del pedido', amount)
          ])),
      const SizedBox(height: 18),
      OrderDetailSection(
          title: paymentLabel,
          icon: Icons.account_balance_wallet_outlined,
          raised: true,
          child: payment)
    ]);
  }
}
