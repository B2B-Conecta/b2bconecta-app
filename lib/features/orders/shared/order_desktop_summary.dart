import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

import 'order_card_direct_summary.dart';
import 'order_delivery_stepper.dart';
import 'order_detail_layout.dart';
import 'order_financial_summary.dart';
import 'order_list_entry.dart';
import 'order_logistic_summary.dart';

import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'order_next_step.dart';
import 'transaction_request_model.dart';
import 'qty_adjustment_status.dart';

/// Resumen de lectura del proveedor seleccionado. Las acciones siguen
/// perteneciendo a los paneles de gestión de cada rol.
class OrderDesktopSummary extends StatelessWidget {
  const OrderDesktopSummary({
    super.key,
    required this.lines,
    required this.viewer,
    required this.step,
    required this.onStep,
    required this.onProducts,
    required this.onDocuments,
    this.beforeProducts = const [],
    this.afterProducts = const [],
    this.controls = const [],
    this.onDelivery,
  });

  final List<TransactionRequestModel> lines;
  final AppHomeRole viewer;
  final OrderNextStep? step;
  final ValueChanged<OrderDestination> onStep;
  final VoidCallback onProducts, onDocuments;
  final VoidCallback? onDelivery;
  final List<Widget> beforeProducts, afterProducts, controls;

  @override
  Widget build(BuildContext context) {
    final entry = OrderListEntry(lines, viewerRole: viewer);
    final active = entry.activeLines;
    final admin = viewer == AppHomeRole.administrador;
    final supplier = viewer == AppHomeRole.importador;
    final mediated =
        active.every((line) => !line.esPedidoHistoricoPreMediacion);
    final theme = B2BThemeExtension.of(context);
    final purchase =
        supplier || admin ? orderSupplierPaymentSummary(active) : null;
    final invoice = supplier ? null : orderB2bInvoiceSummary(active);
    final payment = supplier ? null : orderRetailerPaymentSummary(active);
    final first = active.first;
    final primary = [
      ...beforeProducts,
      if (admin && mediated)
        _Panel('Compra y venta', Icons.receipt_long_outlined,
            action: onDocuments,
            label: 'Ver documentos',
            child: Column(children: [
              _Status(
                  Icons.warehouse_outlined,
                  'Compra al mayorista',
                  purchase!.badgeLabel,
                  purchase.invoiceCount > 0 && purchase.differenceCount == 0,
                  subtitle: first.ownerBusinessName),
              Divider(color: theme.borderSubtle),
              _Status(Icons.store_outlined, 'Venta al minorista',
                  invoice!.badgeLabel, invoice.isFullyReleased,
                  subtitle: first.aliadoBusinessName),
            ])),
      _Panel(
          viewer == AppHomeRole.aliado ? 'Tu compra' : 'Productos del pedido',
          Icons.inventory_2_outlined,
          action: onProducts,
          label: 'Ver detalle',
          child: _ProductSummary(entry)),
      ...afterProducts,
    ];
    final inspectDocs = supplier ||
        viewer == AppHomeRole.aliado &&
            !invoice!.isFullyReleased &&
            !orderLogisticSummary(active).isFullyDelivered;
    final secondary = [
      if (step case final next?)
        OrderNextStepCard(
            step: next,
            viewer: viewer,
            desktop: true,
            onOpen: next.destination == null
                ? null
                : () => onStep(next.destination!),
            onInspect: inspectDocs ? onDocuments : onDelivery,
            inspectLabel: supplier
                ? 'Ver factura y cobro'
                : inspectDocs
                    ? 'Ver factura y pago'
                    : 'Ver entrega'),
      if (mediated && admin)
        _Panel('Control del pedido', Icons.fact_check_outlined,
            label: 'Ver cierre',
            action: () => onStep(OrderDestination.closing),
            child: Column(children: [
              for (final item in [
                (
                  'Reserva de mercancía',
                  _reservationLabel(active),
                  OrderDestination.reservation,
                  Icons.event_outlined
                ),
                (
                  'Transporte y entrega',
                  orderLogisticSummary(active).label,
                  OrderDestination.transport,
                  Icons.local_shipping_outlined
                ),
                (
                  'Cobro a la tienda',
                  payment!.compactLabel,
                  OrderDestination.closing,
                  Icons.payments_outlined
                ),
              ])
                InkWell(
                    onTap: () => onStep(item.$3),
                    child: OrderInfoRow(item.$4, item.$1,
                        subtitle: item.$2,
                        trailing: Text(
                            switch (item.$3) {
                              OrderDestination.reservation => 'Revisar ›',
                              OrderDestination.closing => 'Cierre ›',
                              _ => 'Ver ›'
                            },
                            style: TextStyle(
                                color: theme.brand,
                                fontWeight: FontWeight.w600))))
            ])),
      if (mediated && !admin)
        _Panel(supplier ? 'Estado del cobro' : 'Estado del pago',
            Icons.account_balance_wallet_outlined,
            label: 'Ver detalle',
            action: onDocuments,
            child: Column(children: [
              if (supplier)
                _Status(
                    Icons.description_outlined,
                    'Factura a B2B',
                    purchase!.activeCount == 0
                        ? purchase.badgeLabel
                        : purchase.invoiceCount > 0
                            ? 'Adjunta'
                            : 'Pendiente',
                    purchase.invoiceCount > 0)
              else
                _Status(
                    Icons.description_outlined,
                    'Factura de B2B',
                    invoice!.activeCount == 0 ||
                            invoice.isFullyReleased ||
                            invoice.releasedCount > 0
                        ? invoice.badgeLabel
                        : 'Pendiente',
                    invoice.isFullyReleased),
              Divider(color: theme.borderSubtle),
              if (supplier)
                _Status(
                    Icons.payments_outlined,
                    'Pago de B2B',
                    purchase!.state == OrderSupplierPaymentState.invoiceReceived
                        ? 'Pendiente'
                        : purchase.badgeLabel,
                    purchase.isFullyReceived)
              else
                _Status(
                    Icons.payments_outlined,
                    payment!.contraEntrega
                        ? 'Contra entrega'
                        : 'Pago de la tienda',
                    payment.compactLabel,
                    payment.isFullyApproved),
            ])),
      ...controls,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
            color: theme.surfaceCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.borderSubtle),
            boxShadow: B2BThemeExtension.cardShadowOf(context)),
        child: OrderDeliveryStepper(
            lines: active, viewerRole: viewer, desktop: true),
      ),
      const SizedBox(height: 16),
      LayoutBuilder(builder: (context, constraints) {
        final stacked = constraints.maxWidth < 720 ||
            MediaQuery.textScalerOf(context).scale(14) > 20;
        if (stacked || step == null) {
          return OrderDetailColumns(
              primary: primary,
              secondary: secondary,
              gap: 16,
              mobileOrder: [
                if (step != null) secondary.first,
                ...primary,
                ...secondary.skip(step == null ? 0 : 1)
              ]);
        }
        // Solo emparejar el resumen y la acción. Los paneles de gestión
        // inferiores pueden crecer independientemente al desplegarlos.
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Table(
                defaultVerticalAlignment:
                    TableCellVerticalAlignment.intrinsicHeight,
                columnWidths: const {
                  0: FlexColumnWidth(17),
                  1: FixedColumnWidth(20),
                  2: FlexColumnWidth(10)
                },
                children: [
                  TableRow(children: [
                    primary.first,
                    const SizedBox.shrink(),
                    secondary.first
                  ]),
                ],
              ),
              const SizedBox(height: 16),
              OrderDetailColumns(
                  primary: primary.skip(1).toList(),
                  secondary: secondary.skip(1).toList(),
                  gap: 16),
            ]);
      }),
    ]);
  }
}

/// Información del grupo activo, sin mezclar el cobro y la compra.
class OrderDesktopSection extends StatelessWidget {
  const OrderDesktopSection(
      {super.key,
      required this.lines,
      required this.viewer,
      required this.step,
      required this.onStep,
      required this.destination,
      required this.child,
      required this.onSummary,
      this.extras = const []});
  final List<TransactionRequestModel> lines;
  final AppHomeRole viewer;
  final OrderNextStep? step;
  final OrderDestination destination;
  final ValueChanged<OrderDestination> onStep;
  final VoidCallback onSummary;
  final Widget child;
  final List<Widget> extras;

  @override
  Widget build(BuildContext context) {
    final entry = OrderListEntry(lines, viewerRole: viewer);
    final active = entry.activeLines;
    if (active.isEmpty) return child;
    final admin = viewer == AppHomeRole.administrador;
    final supplier = viewer == AppHomeRole.importador;
    final logistics = orderLogisticSummary(active);
    final theme = B2BThemeExtension.of(context);
    final check = destination == OrderDestination.closing;
    final reservation = destination == OrderDestination.reservation;
    final transport = destination == OrderDestination.transport;
    final next = step;
    final divider = Divider(color: theme.borderSubtle, height: 20);
    final purchase =
        supplier || admin ? orderSupplierPaymentSummary(active) : null;
    final invoice = supplier ? null : orderB2bInvoiceSummary(active);
    final payment = supplier ? null : orderRetailerPaymentSummary(active);
    final delivered = logistics.isFullyDelivered;
    final mediated = active.every((l) => !l.esPedidoHistoricoPreMediacion);
    final checks = [
      (
        delivered,
        OrderDestination.transport,
        'Mercancía entregada',
        logistics.label
      ),
      if (mediated && admin) ...[
        (
          invoice!.isFullyReleased,
          OrderDestination.sale,
          'Factura liberada',
          invoice.badgeLabel
        ),
        (
          purchase!.isFullyReceived,
          OrderDestination.purchase,
          'Pago al mayorista confirmado',
          purchase.milestoneDetail
        ),
        (
          payment!.isFullyApproved,
          OrderDestination.sale,
          'Cobro a la tienda aprobado',
          payment.detailLabel
        ),
      ]
    ];
    final desktop = OrderDesktopFrame.of(context) != null;
    final products = destination == OrderDestination.products;
    final buying = destination == OrderDestination.purchase;

    final changes = lines.where((l) =>
        l.qtyAdjustmentOffered != null &&
        (l.qtyAdjustmentStatus == QtyAdjustmentStatus.aceptado ||
            (l.qtyAdjustmentAbierto &&
                (admin ||
                    supplier ||
                    l.qtyAdjustmentPendienteAliado ||
                    l.qtyAdjustmentRechazadoAliado))));
    return OrderDetailColumns(breakpoint: 740, gap: 18, primary: [
      if (check)
        _Panel(desktop ? 'Verificaciones de cierre' : 'Control de cierre',
            Icons.fact_check_outlined,
            label: 'Ver resumen',
            action: onSummary,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                      '${checks.where((c) => c.$1).length} de ${checks.length} verificaciones completas'),
                  for (final c in checks)
                    InkWell(
                        onTap: () => onStep(c.$2),
                        child: OrderInfoRow(
                            c.$1
                                ? Icons.check_circle_outline
                                : Icons.schedule_outlined,
                            c.$3,
                            subtitle: c.$4,
                            trailing: Text('Revisar ›',
                                style: TextStyle(
                                    color: theme.brand,
                                    fontWeight: FontWeight.w600)))),
                  if (active.any((l) =>
                      l.tieneEntregaFallidaRegistrada &&
                      !l.hitoEntregaFisicaConfirmada))
                    const Text('Entrega fallida · revisar reintento'),
                  if (active.any((l) =>
                      l.entregaFisicaSinCobro || l.incidenciaSinCobroAbierta))
                    const Text('Entrega sin cobro · revisar incidencia'),
                ])),
      child,
      if (transport && desktop && !admin)
        _Panel('Coordinación del envío', Icons.local_shipping_outlined,
            label: 'Ver productos',
            action: () => onStep(OrderDestination.products),
            child: Column(children: [
              OrderInfoRow(
                  Icons.local_shipping_outlined,
                  active.first.carrierCompanyNameSnapshot?.trim().isNotEmpty ==
                          true
                      ? active.first.carrierCompanyNameSnapshot!
                      : active.first.customerPickup
                          ? 'Retiro en almacén'
                          : delivered
                              ? 'Entrega completada'
                              : 'Transporte por asignar',
                  subtitle: logistics.label),
              divider,
              OrderInfoRow(Icons.inventory_2_outlined, 'Mercancía',
                  subtitle: '${entry.quantity} uds. · ${entry.title}')
            ])),
      if (reservation)
        _Panel('Acuerdo de disponibilidad', Icons.event_outlined,
            label: 'Ver resumen',
            action: onSummary,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Status(
                      Icons.event_outlined,
                      'Propuesta de B2B',
                      active.any((l) =>
                              l.reservaPropuestaPendiente ||
                              l.reservaPropuestaRespondidaAt != null ||
                              l.tieneReservaRegistrada)
                          ? 'Enviada'
                          : 'Pendiente',
                      false),
                  _Status(
                      Icons.warehouse_outlined,
                      supplier ? 'Tu respuesta' : 'Respuesta del mayorista',
                      _reservationLabel(active),
                      active.every((l) =>
                          l.reservaVigente || l.reservaAceptadaBloqueada)),
                  _Events(active, destination),
                ])),
      if (destination == OrderDestination.products && changes.isNotEmpty)
        OrderDetailSection(
            title: 'Ajustes de cantidad',
            raised: true,
            icon: Icons.swap_horiz,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final l in changes) ...[
                    if (l != changes.first) divider,
                    _Adjustment(line: l)
                  ],
                  if (desktop &&
                      changes.every((l) =>
                          l.qtyAdjustmentStatus ==
                          QtyAdjustmentStatus.aceptado)) ...[
                    divider,
                    OrderTotalRow('Total ajustado', entry.amount)
                  ]
                ])),
    ], secondary: [
      if (next != null)
        OrderNextStepCard(
            step: next,
            viewer: viewer,
            desktop: true,
            onInspect: desktop && next.owner != viewer
                ? (products || transport || reservation
                    ? () => onStep(supplier
                        ? OrderDestination.purchase
                        : OrderDestination.sale)
                    : onSummary)
                : null,
            inspectLabel: products || transport || reservation
                ? (supplier ? 'Ver factura y cobro' : 'Ver factura y pago')
                : 'Ver seguimiento',
            onOpen: next.destination == null || next.destination == destination
                ? null
                : () => onStep(next.destination!)),
      if (desktop && !check && mediated)
        Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: theme.brandContainer.withOpacity(.5),
                borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              MaterialLucideIcon(Icons.info_outline,
                  color: theme.brand, size: 16),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(
                      products
                          ? 'Los cambios de cantidad requieren aceptación antes de actualizar el pedido.'
                          : reservation
                              ? 'La reserva aparta la mercancía hasta el vencimiento acordado.'
                              : transport
                                  ? (supplier
                                      ? 'B2B coordina el retiro y la entrega final.'
                                      : 'Confirma la recepción únicamente cuando tengas la mercancía.')
                                  : admin
                                      ? 'La factura del mayorista es privada. La tienda solo ve la factura de B2B liberada.'
                                      : supplier
                                          ? 'La recepción de la factura y la confirmación del pago se registran por separado.'
                                          : 'La factura y el comprobante de pago se gestionan por separado.',
                      style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: theme.textSecondary)))
            ])),
      if (products)
        _Panel('Registro del ajuste', Icons.history,
            label: 'Ver resumen',
            action: onSummary,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (changes.isEmpty)
                    const Text('Sin ajustes de cantidad en estas partidas.'),
                  for (final l in changes) ...[
                    if (desktop &&
                        l.qtyAdjustmentSolicitadaSnapshot != null) ...[
                      OrderInfoRow(
                          Icons.inventory_2_outlined, 'Solicitud original',
                          subtitle:
                              '${l.qtyAdjustmentSolicitadaSnapshot} uds.'),
                      OrderInfoRow(Icons.swap_horiz, 'Propuesta de ajuste',
                          subtitle: '${l.qtyAdjustmentOffered} uds.'),
                    ],
                    _Status(
                        Icons.swap_horiz,
                        l.productName ?? 'Producto',
                        l.qtyAdjustmentStatus == QtyAdjustmentStatus.aceptado
                            ? 'Aceptado'
                            : l.qtyAdjustmentRechazadoAliado
                                ? 'Rechazado'
                                : l.qtyAdjustmentCorreccionProveedor
                                    ? 'En corrección'
                                    : 'En revisión',
                        l.qtyAdjustmentStatus == QtyAdjustmentStatus.aceptado,
                        subtitle: l.productSku)
                  ],
                  divider,
                  Text('Total actual · ${entry.amount}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ])),
      if (transport)
        _Panel(desktop ? 'Avance logístico' : 'Estado de entrega',
            Icons.local_shipping_outlined,
            label: 'Ver resumen',
            action: onSummary,
            child: Column(children: [
              _Status(
                  Icons.local_shipping_outlined,
                  active.every((l) => l.customerPickup) ? 'Retiro' : 'Envío',
                  logistics.label,
                  delivered),
              _Events(active, destination)
            ])),
      if (reservation ||
          (transport && !desktop) ||
          (desktop && !transport && !products && !check))
        _Panel(
            desktop
                ? (reservation ? 'Mercancía reservable' : 'Resumen')
                : 'Mercancía · ${entry.quantity} uds.',
            Icons.inventory_2_outlined,
            label: 'Ver productos',
            action: () => onStep(OrderDestination.products),
            child: Column(children: [
              for (final p in orderCardProductPeeks(
                  lines: active, importerUserId: active.first.ownerId))
                _Status(Icons.inventory_2_outlined, p.name,
                    '${p.quantity} uds.', false,
                    subtitle: p.sku),
            ])),
      if (!products && !transport && !reservation)
        Builder(builder: (context) {
          final panel = _Panel(
              check
                  ? (desktop ? 'Saldo de la tienda' : 'Cobro de la tienda')
                  : buying
                      ? (supplier ? 'Estado del cobro' : 'Estado de la compra')
                      : admin
                          ? 'Estado de la venta'
                          : 'Estado de tu pago',
              Icons.receipt_long_outlined,
              label: check ? 'Ver documentos' : 'Ver resumen',
              action: check ? () => onStep(OrderDestination.sale) : onSummary,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (mediated && buying && purchase != null) ...[
                      _Status(
                          Icons.description_outlined,
                          supplier ? 'Tu factura' : 'Factura del mayorista',
                          '${purchase.invoiceCount} de ${purchase.activeCount} partidas',
                          purchase.activeCount > 0 &&
                              purchase.invoiceCount == purchase.activeCount),
                      _Status(
                          Icons.payments_outlined,
                          supplier ? 'Pago de B2B' : 'Pago al mayorista',
                          purchase.milestoneDetail,
                          purchase.isFullyReceived),
                    ],
                    if (mediated &&
                        !buying &&
                        invoice != null &&
                        payment != null) ...[
                      if (!check)
                        _Status(Icons.description_outlined, 'Factura de B2B',
                            invoice.badgeLabel, invoice.isFullyReleased),
                      _Status(
                          Icons.payments_outlined,
                          payment.contraEntrega
                              ? 'Contra entrega'
                              : admin
                                  ? 'Cobro al minorista'
                                  : 'Tu pago',
                          payment.compactLabel,
                          payment.isFullyApproved),
                    ],
                    if (!check) _Events(active, destination),
                    divider,
                    Text('Total del pedido · ${entry.amount}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (entry.bolivares case final bs?)
                      Text(bs, style: TextStyle(color: theme.textSecondary)),
                  ]));
          if (!desktop || check) return panel;
          return OrderHistorySurface(
              child: ExpansionTile(
                  leading: const OrderSectionIcon(Icons.history),
                  tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: const Text('Estado e historial de documentos',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  children: [panel]));
        }),
      ...extras,
    ]);
  }
}

String _reservationLabel(List<TransactionRequestModel> lines) {
  if (lines.any((l) => l.reservaPropuestaPendiente)) {
    return 'Pendiente de respuesta';
  }
  if (lines.any((l) => l.reservaVencida)) return 'Vencida';
  if (lines.every((l) => l.reservaVigente || l.reservaAceptadaBloqueada)) {
    return 'Aceptada';
  }
  if (lines.any((l) => l.reservaPropuestaRechazada)) return 'Rechazada';
  return 'Sin confirmar';
}

class _Adjustment extends StatelessWidget {
  const _Adjustment({required this.line});
  final TransactionRequestModel line;
  @override
  Widget build(BuildContext context) {
    final before = line.qtyAdjustmentSolicitadaSnapshot;
    final after = line.qtyAdjustmentOffered!;
    final accepted = line.qtyAdjustmentStatus == QtyAdjustmentStatus.aceptado;
    final difference = before == null ? null : after - before;
    final delta = difference != null &&
            line.cantidad > 0 &&
            line.precioTotal > 0 &&
            line.lineasProductoDesglose().length == 1 &&
            line.cantidad == (accepted ? after : before)
        ? difference * line.precioTotal / line.cantidad
        : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Status(Icons.inventory_2_outlined, 'Cantidad solicitada',
          '${before ?? '—'} uds.', false,
          subtitle: line.productName),
      _Status(Icons.swap_horiz, 'Cantidad propuesta', '$after uds.', accepted,
          subtitle: accepted ? 'Aceptada' : 'En revisión'),
      if (difference != null && OrderDesktopFrame.of(context) != null)
        _Status(
            Icons.compare_arrows,
            'Diferencia de unidades',
            [
              '${difference > 0 ? '+' : ''}$difference uds.',
              if (delta != null)
                '${delta > 0 ? '+' : ''}${formatRefAmount(delta)} ${line.amountCurrencyLabel}'
            ].join(' · '),
            false,
            subtitle: '$before → $after uds.')
      else if (difference != null)
        Text([
          '$before → $after uds. · Diferencia de unidades · ${difference > 0 ? '+' : ''}$difference',
          if (delta != null)
            '${delta > 0 ? '+' : ''}${formatRefAmount(delta)} ${line.amountCurrencyLabel}'
        ].join('   ·   ')),
    ]);
  }
}

class _Events extends StatelessWidget {
  const _Events(this.lines, this.destination);
  final List<TransactionRequestModel> lines;
  final OrderDestination destination;
  @override
  Widget build(BuildContext context) {
    final dates = <(DateTime, String)>{};
    void add(DateTime? date, String label) {
      if (date != null) dates.add((date, label));
    }

    for (final l in lines) {
      switch (destination) {
        case OrderDestination.transport:
          add(l.atEnPreparacion, 'Preparación');
          add(l.atPedidoListo, 'Pedido listo');
          add(l.atEnTransito, 'En camino');
          add(l.atEntregado, 'Entrega');
        case OrderDestination.reservation:
          add(l.reservaPropuestaRespondidaAt, 'Respuesta registrada');
          add(l.reservaConfirmadaAt, 'Reserva confirmada');
        case OrderDestination.purchase:
          add(l.proveedorFacturaSubmittedAt, 'Factura adjunta');
          add(l.proveedorFacturaRevisadaAt, 'Factura revisada');
          add(l.proveedorPagoConfirmadoAt, 'Pago registrado');
          add(l.proveedorPagoRevisionAt, 'Pago revisado');
        case OrderDestination.sale:
          add(l.facturaB2bLiberadaAt, 'Factura liberada');
          add(l.comprobantePagoSubmittedAt, 'Comprobante enviado');
          add(l.pagoAprobadoAt, 'Pago aprobado');
        default:
          break;
      }
    }
    final entries = dates.toList()..sort((a, b) => a.$1.compareTo(b.$1));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final e in entries)
        Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${e.$2} · ${formatEsShortDateTime12h(e.$1)}',
                style: TextStyle(
                    color: B2BThemeExtension.of(context).textSecondary,
                    fontSize: 12))),
    ]);
  }
}

class _Panel extends StatelessWidget {
  const _Panel(this.title, this.icon,
      {required this.child, required this.action, required this.label});
  final String title, label;
  final IconData icon;
  final VoidCallback action;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        decoration: desktopOrderSurface(context),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            OrderSectionIcon(icon),
            const SizedBox(width: 8),
            Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: theme.textPrimary))),
            ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 154),
                child: TextButton(
                    onPressed: action,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text(label, textAlign: TextAlign.end)),
                      const Icon(Icons.chevron_right, size: 16)
                    ]))),
          ]),
          Divider(color: theme.borderSubtle),
          child,
        ]));
  }
}

class _Status extends StatelessWidget {
  const _Status(this.icon, this.title, this.value, this.complete,
      {this.subtitle});
  final IconData icon;
  final String title, value;
  final String? subtitle;
  final bool complete;
  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final warning = value.toLowerCase().contains("pendiente") ||
        value.startsWith("Falta") ||
        value == "Vencida";
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                  color: theme.brandContainer,
                  borderRadius: BorderRadius.circular(10)),
              child: MaterialLucideIcon(icon, color: theme.brand, size: 18)),
          const SizedBox(width: 10),
          Expanded(
              flex: 3,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: theme.textPrimary,
                            fontSize: 14)),
                    if (subtitle?.trim().isNotEmpty == true)
                      Text(subtitle!,
                          style: TextStyle(
                              color: theme.textSecondary, fontSize: 12)),
                  ])),
          const SizedBox(width: 8),
          Expanded(
              flex: 2,
              child: Align(
                  alignment: Alignment.centerRight,
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: complete
                              ? theme.successBg
                              : warning
                                  ? theme.warningBg
                                  : theme.surfaceSubtle,
                          borderRadius: BorderRadius.circular(24)),
                      child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 5),
                          child: Text(value,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: complete
                                      ? theme.successFg
                                      : warning
                                          ? theme.warningFg
                                          : theme.textSecondary)))))),
        ]));
  }
}

class _ProductSummary extends StatelessWidget {
  const _ProductSummary(this.entry);
  final OrderListEntry entry;
  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final products = orderCardProductPeeks(
        lines: entry.activeLines,
        importerUserId: entry.activeLines.first.ownerId);
    Widget cell(String text, {bool start = false, bool muted = false}) =>
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 5),
            child: Text(text,
                textAlign: start ? TextAlign.start : TextAlign.end,
                style: TextStyle(
                    fontSize: muted ? 12 : 13,
                    fontWeight: FontWeight.w600,
                    color: muted ? theme.textSecondary : theme.textPrimary)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Table(
          columnWidths: const {
            0: FlexColumnWidth(2.2),
            1: FlexColumnWidth(.72),
            2: FlexColumnWidth(1.2),
            3: FlexColumnWidth(1.2)
          },
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
                decoration: BoxDecoration(color: theme.tableHeaderBg),
                children: [
                  cell('Producto', start: true, muted: true),
                  cell('Cantidad', muted: true),
                  cell('Precio unit.', muted: true),
                  cell('Subtotal', muted: true)
                ]),
            for (final p in products.take(3))
              TableRow(children: [
                OrderInfoRow(Icons.inventory_2_outlined, p.name,
                    subtitle:
                        p.sku?.isNotEmpty == true ? 'SKU ${p.sku}' : null),
                cell('${p.quantity} uds.'),
                cell(
                    p.quantity > 0
                        ? '${formatRefAmount(p.lineTotalRef / p.quantity)} ${p.currencyLabel}'
                        : '—',
                    muted: true),
                cell('${formatRefAmount(p.lineTotalRef)} ${p.currencyLabel}'),
              ]),
          ]),
      if (products.length > 3)
        cell('Mostrando 3 de ${products.length} productos',
            start: true, muted: true),
      Divider(color: theme.borderSubtle),
      OrderTotalRow('Total de productos', entry.amount,
          secondary: entry.bolivares),
    ]);
  }
}
