import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'order_list_colors.dart';
import 'order_list_entry.dart';
import 'order_next_step.dart';
import 'transaction_request_status.dart';

class OrderListColumnsHeader extends StatelessWidget {
  const OrderListColumnsHeader({
    super.key,
    this.partyLabel = 'Almacén',
  });

  final String partyLabel;

  @override
  Widget build(BuildContext context) {
    final colors = OrderListColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: DefaultTextStyle(
        style: TextStyle(
            fontSize: 12, fontWeight: FontWeight.w600, color: colors.secondary),
        child: Row(children: [
          for (final col in const [
            ('Pedido', 4),
            ('Producto', 6),
            ('Estado', 5),
            ('Total', 4),
            ('Próximo paso', 6)
          ]) ...[
            Expanded(
                flex: col.$2,
                child: Text(col.$1,
                    textAlign:
                        col.$1 == 'Total' ? TextAlign.right : TextAlign.start)),
            const SizedBox(width: 16)
          ],
          const SizedBox(width: 32),
        ]),
      ),
    );
  }
}

class OrderStatusTag extends StatelessWidget {
  const OrderStatusTag({super.key, required this.entry, this.compact = false});
  final OrderListEntry entry;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final color = entry.statusColor(context);
    final label = compact ? _compactLabel : entry.status;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: compact ? 4 : 6),
      decoration: BoxDecoration(
          color: color.withOpacity(compact ? .14 : .10),
          borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (compact && entry.shippingPhase == 2)
          LucideIcon(LucideGlyph.van, size: 16, color: color)
        else if (compact && entry.shippingPhase == 3)
          LucideIcon(LucideGlyph.circleCheck, size: 16, color: color)
        else
          MaterialLucideIcon(entry.statusIcon, size: 15, color: color),
        const SizedBox(width: 5),
        Flexible(
            child: Text(label,
                style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w600, color: color))),
      ]),
    );
  }

  String get _compactLabel {
    if (entry.viewerRole == AppHomeRole.aliado && entry.shippingPhase == 0) {
      return 'Por confirmar';
    }
    if (entry.viewerRole != AppHomeRole.importador || entry.needsAttention) {
      return entry.status;
    }
    if (entry.lines
        .every((line) => line.status == TransactionRequestStatus.pedidoListo)) {
      return entry.lines.every((line) => line.customerPickup)
          ? 'Listo para retirar'
          : 'Listo para recolección';
    }
    if (entry.lines.every(
        (line) => line.status == TransactionRequestStatus.enPreparacion)) {
      return 'En preparación';
    }
    return entry.shippingPhase == 2 ? 'En tránsito' : entry.status;
  }
}

class OrderListRow extends StatefulWidget {
  const OrderListRow(
      {super.key,
      required this.entry,
      required this.table,
      required this.selected,
      required this.onOpen,
      this.retailerCard = false,
      this.paymentAction,
      this.guidePending = false});
  final OrderListEntry entry;
  final bool table;
  final bool selected;
  final VoidCallback onOpen;
  final bool retailerCard;
  final Widget? paymentAction;

  /// Señala el primer pedido por confirmar en la guía del mayorista.
  final bool guidePending;

  @override
  State<OrderListRow> createState() => _OrderListRowState();
}

class _OrderListRowState extends State<OrderListRow> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final colors = OrderListColors.of(context);
    final entry = widget.entry;
    final active = _hover || _focus || widget.selected;
    final pending = entry.awaitingConfirmation && !entry.needsAttention;
    final retailerCard = widget.retailerCard && !widget.table;
    final baseSurface = widget.table
        ? colors.surface
        : pending
            ? (retailerCard && !colors.dark
                ? const Color(0xFFFFF5E3)
                : colors.pendingSurface)
            : (retailerCard && !colors.dark
                ? const Color(0xFFF2F4F7)
                : colors.surface);
    final reducedMotion = MediaQuery.of(context).disableAnimations;
    final amount =
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text(entry.amount,
          style: TextStyle(
              fontSize: widget.table ? 14 : 17,
              fontWeight: FontWeight.w700,
              color: colors.ink,
              height: 1.25)),
      if (entry.bolivares != null) ...[
        const SizedBox(height: 4),
        Text(entry.bolivares!,
            style: TextStyle(fontSize: 12, color: colors.secondary)),
      ],
    ]);
    final identity =
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      OrderThumbnail(entry: entry),
      const SizedBox(width: 12),
      Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(entry.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: colors.ink)),
        const SizedBox(height: 6),
        // Web (tabla): folio + fecha de creación debajo; meta de unidades aparte.
        if (widget.table) ...[
          Text(entry.reference,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.secondary)),
          const SizedBox(height: 2),
          Text(entry.createdDateLabel,
              style: TextStyle(fontSize: 11, color: colors.secondary)),
          const SizedBox(height: 2),
          Text(
              '${entry.products.length > 1 ? '${entry.products.length} productos · ' : ''}${entry.quantity} ${entry.quantity == 1 ? 'unidad' : 'unidades'}',
              style: TextStyle(fontSize: 12, color: colors.secondary)),
        ] else
          Text(
              '${entry.reference} · ${entry.products.length > 1 ? '${entry.products.length} productos · ' : ''}${entry.quantity} ${entry.quantity == 1 ? 'unidad' : 'unidades'}',
              style: TextStyle(fontSize: 12, color: colors.secondary)),
        if (entry.awaitingConfirmation || entry.needsAttention) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: _MotivePill(
              label: entry.lines.any((l) => l.qtyAdjustmentPendienteAliado)
                  ? 'Revisar cantidad'
                  : entry.lines.any((l) => l.esPedidoMoroso)
                      ? 'Pago por verificar'
                      : entry.awaitingConfirmation
                          ? 'Pendiente de confirmar'
                          : 'Requiere atención',
            ),
          ),
        ],
      ])),
    ]);
    final provider = Tooltip(
      message: entry.partyTooltip,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        MaterialLucideIcon(entry.partyIcon, size: 16, color: colors.secondary),
        const SizedBox(width: 6),
        Expanded(
            child: Text(entry.provider,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13, color: colors.secondary, height: 1.3))),
      ]),
    );
    final arrow = widget.table
        ? SizedBox(
            width: 32,
            child: Icon(Icons.chevron_right, color: colors.secondary, size: 18))
        : Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
                color: active ? colors.accent.withOpacity(.12) : colors.soft,
                borderRadius: BorderRadius.circular(10)),
            child: MaterialLucideIcon(Icons.arrow_forward_rounded,
                size: 17, color: colors.accent),
          );
    final row = Semantics(
      button: true,
      selected: widget.selected,
      label: 'Abrir pedido ${entry.reference}',
      child: AnimatedContainer(
        duration:
            reducedMotion ? Duration.zero : const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: active
              ? Color.alphaBlend(colors.accent.withOpacity(.045), baseSurface)
              : baseSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: _focus
                  ? colors.accent
                  : active
                      ? colors.accent.withOpacity(.35)
                      : retailerCard
                          ? Colors.transparent
                          : colors.border),
        ),
        child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: DecoratedBox(
                decoration: BoxDecoration(
                    border: pending && !widget.table
                        ? Border(
                            left: BorderSide(
                                color: retailerCard && !colors.dark
                                    ? const Color(0xFFFFAB00)
                                    : colors.pendingAccent,
                                width: 3))
                        : null),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    onTap: widget.onOpen,
                    onHover: (value) => setState(() => _hover = value),
                    onFocusChange: (value) => setState(() => _focus = value),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: retailerCard
                          ? const EdgeInsets.fromLTRB(13, 8, 12, 10)
                          : const EdgeInsets.all(16),
                      child: retailerCard
                          ? _RetailerCardContents(
                              entry: entry, paymentAction: widget.paymentAction)
                          : widget.table
                              ? Row(children: [
                                  Expanded(
                                      flex: 4,
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(entry.reference,
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    color: colors.accent)),
                                            const SizedBox(height: 4),
                                            Text(entry.createdDateLabel,
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    color: colors.secondary))
                                          ])),
                                  const SizedBox(width: 16),
                                  Expanded(
                                      flex: 6,
                                      child: Tooltip(
                                          message: entry.partyTooltip,
                                          child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(entry.title,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: colors.ink)),
                                                const SizedBox(height: 4),
                                                Text(
                                                    [
                                                      if (entry.products
                                                              .firstOrNull?.sku
                                                          case final sku?)
                                                        sku,
                                                      if (entry
                                                              .products.length >
                                                          1)
                                                        '+${entry.products.length - 1} más',
                                                      entry.provider
                                                    ].join(' · '),
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                        fontSize: 12,
                                                        color:
                                                            colors.secondary))
                                              ]))),
                                  const SizedBox(width: 16),
                                  Expanded(
                                      flex: 5,
                                      child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: OrderStatusTag(entry: entry))),
                                  const SizedBox(width: 16),
                                  Expanded(flex: 4, child: amount),
                                  const SizedBox(width: 16),
                                  Expanded(
                                      flex: 6,
                                      child: OrderListNextStep(
                                          lines: entry.lines,
                                          viewer: entry.viewerRole)),
                                  const SizedBox(width: 16),
                                  arrow,
                                ])
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                      Row(children: [
                                        Flexible(
                                            child:
                                                OrderStatusTag(entry: entry)),
                                        const SizedBox(width: 12),
                                        Expanded(
                                            child: Text(entry.createdDateLabel,
                                                textAlign: TextAlign.right,
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    color: colors.secondary))),
                                      ]),
                                      const SizedBox(height: 14),
                                      identity,
                                      const SizedBox(height: 14),
                                      LayoutBuilder(
                                          builder: (context, constraints) {
                                        final stack =
                                            constraints.maxWidth < 340 ||
                                                MediaQuery.textScalerOf(context)
                                                        .scale(14) >
                                                    19;
                                        final end = Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.end,
                                            children: [
                                              Flexible(child: amount),
                                              const SizedBox(width: 12),
                                              arrow,
                                            ]);
                                        return stack
                                            ? Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                    provider,
                                                    const SizedBox(height: 12),
                                                    end
                                                  ])
                                            : Row(children: [
                                                Expanded(child: provider),
                                                const SizedBox(width: 12),
                                                Flexible(child: end)
                                              ]);
                                      }),
                                    ]),
                    ),
                  ),
                ))),
      ),
    );
    if (!widget.guidePending) return row;
    return ImporterTourAnchor(
      target: ImporterTourTarget.pendingOrder,
      priority: 2,
      advanceOnTap:
          MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu,
      child: row,
    );
  }
}

class OrderPaymentShortcutButton extends StatelessWidget {
  const OrderPaymentShortcutButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = OrderListColors.of(context);
    final foreground = colors.statusForeground(colors.accent);
    final horizontalPadding =
        MediaQuery.sizeOf(context).width < 360 ? 4.0 : 8.0;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: foreground,
        backgroundColor: foreground.withOpacity(.07),
        side: BorderSide(color: foreground.withOpacity(.28)),
        shape: const StadiumBorder(),
        minimumSize: const Size(0, 32),
        padding:
            EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 5),
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final measure = TextPainter(
            text: TextSpan(
                text: label, style: DefaultTextStyle.of(context).style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final showIcon = measure.width + 18 <= constraints.maxWidth;
          measure.dispose();
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showIcon) ...[
                const MaterialLucideIcon(Icons.receipt_long_outlined, size: 14),
                const SizedBox(width: 4),
              ],
              Flexible(child: Text(label)),
            ],
          );
        },
      ),
    );
  }
}

class _RetailerCardContents extends StatelessWidget {
  const _RetailerCardContents({required this.entry, this.paymentAction});

  final OrderListEntry entry;
  final Widget? paymentAction;

  @override
  Widget build(BuildContext context) {
    final colors = OrderListColors.of(context);
    final compactPayment =
        paymentAction != null && MediaQuery.sizeOf(context).width < 360;
    final meta = TextStyle(
      fontSize: 12.5,
      height: 1.18,
      color: colors.dark ? colors.secondary : const Color(0xFF343E59),
    );
    final units =
        '${entry.quantity} ${entry.quantity == 1 ? 'unidad' : 'unidades'}';
    final totals = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                entry.amount,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: compactPayment ? 14 : 16,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                ),
              ),
              if (entry.bolivares case final amount?)
                Text(
                  amount,
                  style: compactPayment ? meta.copyWith(fontSize: 10.5) : meta,
                  textAlign: TextAlign.right,
                ),
            ],
          ),
        ),
        SizedBox(
            width: paymentAction == null
                ? 10
                : compactPayment
                    ? 4
                    : 6),
        ExcludeSemantics(
          child: CircleAvatar(
            radius: compactPayment ? 12 : 15,
            backgroundColor: colors.dark
                ? colors.accent.withOpacity(.18)
                : const Color(0xFFD7E5FF),
            child: LucideIcon(
              LucideGlyph.arrowRight,
              color: colors.accent,
              size: compactPayment ? 15 : 18,
            ),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: OrderStatusTag(entry: entry, compact: true)),
            const SizedBox(width: 8),
            Tooltip(
              message:
                  isWebOrderListRuntime ? entry.createdDateLabel : entry.date,
              child: Text(
                isWebOrderListRuntime
                    ? entry.createdDateLabel
                    : entry.compactDate,
                style: meta,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OrderThumbnail(
              entry: entry,
              size: paymentAction == null
                  ? 78
                  : compactPayment
                      ? 48
                      : 62,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.12,
                      fontWeight: FontWeight.w800,
                      color: colors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text('${entry.reference} · $units', style: meta),
                  Tooltip(
                    message: entry.partyTooltip,
                    child: Text(
                      entry.provider,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: meta,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (paymentAction case final action?)
                    LayoutBuilder(
                      builder: (context, constraints) => Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: action,
                            ),
                          ),
                          SizedBox(width: compactPayment ? 4 : 6),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: constraints.maxWidth * .54,
                            ),
                            child: totals,
                          ),
                        ],
                      ),
                    )
                  else
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: totals,
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class OrderThumbnail extends StatelessWidget {
  const OrderThumbnail({super.key, required this.entry, this.size = 60});
  final OrderListEntry entry;
  final double size;
  @override
  Widget build(BuildContext context) {
    final colors = OrderListColors.of(context);
    final products = entry.products;
    final image = products.isEmpty ? null : products.first.imageUrl;
    final extra = products.length - 1;
    Widget fallback() => ColoredBox(
        color: colors.soft,
        child: Center(
            child: MaterialLucideIcon(Icons.inventory_2_outlined,
                color: colors.accent.withOpacity(.65), size: 22)));
    return ExcludeSemantics(
        child: SizedBox(
      width: size,
      height: size + 4,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
            bottom: 4,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.border)),
              child: image == null
                  ? fallback()
                  : Padding(
                      padding: const EdgeInsets.all(4),
                      child: Image.network(image,
                          fit: BoxFit.contain,
                          cacheWidth: 144,
                          errorBuilder: (_, __, ___) => fallback())),
            )),
        if (extra > 0)
          Positioned(
              right: -4,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                    color: colors.accent,
                    borderRadius: BorderRadius.circular(5)),
                child: Text('+$extra',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: colors.onAccent)),
              )),
      ]),
    ));
  }
}

class _MotivePill extends StatelessWidget {
  const _MotivePill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: theme.warningBg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: theme.warningFg,
        ),
      ),
    );
  }
}
