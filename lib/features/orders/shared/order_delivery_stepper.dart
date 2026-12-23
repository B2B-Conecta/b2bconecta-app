import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'order_list_colors.dart';
import 'order_list_entry.dart';
import 'order_logistic_summary.dart';
import 'transaction_request_model.dart';
import 'transaction_request_status.dart';

/// The dispatch journey is independent from the negotiated payment schedule.
class OrderDeliveryStepper extends StatelessWidget {
  const OrderDeliveryStepper({
    super.key,
    required this.lines,
    this.horizontalCompact = false,
    this.desktop = false,
    this.viewerRole = AppHomeRole.aliado,
    this.showMixedBanner = true,
  });
  final List<TransactionRequestModel> lines;
  final bool desktop;
  final bool horizontalCompact;
  final AppHomeRole viewerRole;
  final bool showMixedBanner;

  @override
  Widget build(BuildContext context) {
    final colors = OrderListColors.of(context);
    final phases = lines
        .map((l) => orderShippingPhase(l.status))
        .where((p) => p >= 0)
        .toList();
    if (phases.isEmpty) {
      return Text(
          lines.every((l) => l.status == TransactionRequestStatus.rechazado)
              ? 'Este pedido fue cancelado.'
              : 'El seguimiento aún no está disponible.',
          style: TextStyle(color: colors.secondary, height: 1.4));
    }
    final current = lines.every((l) =>
            l.customerPickup &&
            l.status == TransactionRequestStatus.pedidoListo)
        ? 2
        : phases.reduce((a, b) => a < b ? a : b);
    final logistic = orderLogisticSummary(lines);
    final done = logistic.isFullyDelivered;
    final mixed = lines.any((l) => l.status != lines.first.status);
    final pickup = lines.every((l) => l.customerPickup);
    final names = [
      'Confirmación',
      'Preparación',
      pickup ? 'Listo para retirar' : 'En camino',
      pickup ? 'Retirado' : 'Entrega'
    ];
    const icons = [
      Icons.receipt_long_outlined,
      Icons.inventory_2_outlined,
      Icons.local_shipping_outlined,
      Icons.check_circle_outline
    ];
    Widget node(int i) => Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: i <= current ? colors.accent : colors.surface,
            border: Border.all(
                color: i <= current ? colors.accent : colors.border)),
        child: MaterialLucideIcon(i < current || done ? Icons.check_rounded : icons[i],
            size: 18,
            color: i <= current ? colors.onAccent : colors.secondary));
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 540 ||
          MediaQuery.textScalerOf(context).scale(12) > 17;
      return Semantics(
          label: 'Seguimiento del envío',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (mixed && showMixedBanner)
                Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                        () {
                          if (logistic.isPartialDelivery) {
                            return 'Entrega parcial · ${logistic.providerDeliveredCount} de ${logistic.providerTotalCount} proveedores entregados. Revisa el historial.';
                          }
                          if (logistic.hasStageDiscrepancy) {
                            return viewerRole == AppHomeRole.administrador
                                ? 'Seguimiento por revisar · hay partidas de este proveedor en etapas distintas. Revisa el historial.'
                                : 'Seguimiento en curso · B2B Conecta está conciliando este envío.';
                          }
                          return 'Los productos tienen avances distintos. Revisa el historial.';
                        }(),
                        style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: colors.secondary))),
              if (desktop && constraints.maxWidth >= 760 && MediaQuery.textScalerOf(context).scale(13) <= 15)
                Row(children: [
                  for (var i = 0; i < 4; i++) ...[
                    if (i > 0) Expanded(child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Divider(thickness: 2, color: i <= current ? colors.accent : colors.border))),
                    node(i),
                    const SizedBox(width: 10),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(names[i], style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13,
                          color: i <= current ? colors.accent : colors.secondary)),
                      Text(i < current || done ? 'Completada' : i == current ? 'Etapa actual' : 'Pendiente',
                          style: TextStyle(fontSize: 12, color: colors.secondary)),
                    ]),
                  ],
                ])
              else if (horizontalCompact &&
                  MediaQuery.textScalerOf(context).scale(11) <= 14)
                Column(
                  children: [
                    Row(children: [
                      for (var i = 0; i < 4; i++)
                        Expanded(
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Divider(
                                        height: 1,
                                        thickness: 1,
                                        color: i == 0
                                            ? Colors.transparent
                                            : i <= current
                                                ? colors.accent
                                                : colors.secondary
                                                    .withOpacity(.4))),
                                Expanded(
                                    child: Divider(
                                        height: 1,
                                        thickness: 1,
                                        color: i == 3
                                            ? Colors.transparent
                                            : i < current
                                                ? colors.accent
                                                : colors.secondary
                                                    .withOpacity(.4))),
                              ]),
                              Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: i < current || done
                                      ? colors.accent
                                      : colors.detailSurface,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    width: i == current && !done ? 4 : 1.5,
                                    color: i <= current
                                        ? colors.accent
                                        : colors.secondary.withOpacity(.6),
                                  ),
                                ),
                                child: i < current || done
                                    ? MaterialLucideIcon(Icons.check,
                                        size: 12,
                                        color: colors.dark
                                            ? Colors.black
                                            : Colors.white)
                                    : null,
                              ),
                            ],
                          ),
                        ),
                    ]),
                    const SizedBox(height: 4),
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < 4; i++)
                            Expanded(
                                child: Text(names[i],
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 11,
                                        height: 1.15,
                                        fontWeight: i == current
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: i <= current
                                            ? colors.accent
                                            : colors.ink))),
                        ]),
                  ],
                )
              else if (compact)
                Wrap(spacing: 12, runSpacing: 16, children: [
                  for (var i = 0; i < 4; i++)
                    SizedBox(
                        width: (constraints.maxWidth - 12) / 2,
                        child: Row(children: [
                          node(i),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text(names[i],
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: i == current
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: i <= current
                                          ? colors.accent
                                          : colors.secondary)))
                        ])),
                ])
              else
                Column(children: [
                  Row(children: [
                    for (var i = 0; i < 4; i++) ...[
                      if (i > 0)
                        Expanded(
                            child: Container(
                                height: 2,
                                color: i <= current
                                    ? colors.accent
                                    : colors.border)),
                      node(i),
                    ]
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    for (var i = 0; i < 4; i++)
                      Expanded(
                          child: Text(names[i],
                              textAlign: i == 0
                                  ? TextAlign.left
                                  : i == 3
                                      ? TextAlign.right
                                      : TextAlign.center,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: i == current
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: i <= current
                                      ? colors.accent
                                      : colors.secondary)))
                  ]),
                ]),
            ],
          ));
    });
  }
}
