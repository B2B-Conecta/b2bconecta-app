import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

import '../importador/importer_order_payment_status.dart';
import 'order_financial_summary.dart';
import 'order_logistic_summary.dart';
import 'transaction_request_model.dart';
import 'transaction_request_status.dart';

enum OrderDestination {
  products('Ver productos'),
  reservation('Ver reserva'),
  purchase('Factura y cobro'),
  transport('Ver transporte'),
  sale('Factura y pago'),
  closing('Ver cierre'),
  tracking('Ver seguimiento');

  const OrderDestination(this.label);
  final String label;
}

/// Orientación de lectura para el grupo seleccionado. La sección de destino
/// conserva todas las validaciones y es la única que modifica el pedido.
class OrderNextStep {
  const OrderNextStep(this.owner, this.message,
      [this.destination, this.waitingTitle]);
  final String? waitingTitle;
  final AppHomeRole? owner;
  final String message;
  final OrderDestination? destination;

  static OrderNextStep? forGroup(
      List<TransactionRequestModel> group, AppHomeRole viewer) {
    final lines = group
        .where((l) =>
            !l.isRetiredByQtyAdjustment &&
            l.status != TransactionRequestStatus.rechazado)
        .toList();
    if (lines.isEmpty ||
        lines.any((l) =>
            l.ownerId != lines.first.ownerId ||
            l.esPedidoHistoricoPreMediacion)) return null;

    const admin = AppHomeRole.administrador;
    const store = AppHomeRole.aliado;
    const supplier = AppHomeRole.importador;
    final shipping = orderLogisticSummary(lines);
    final delivered = shipping.isFullyDelivered;
    final receiving = lines.any((l) => l.puedeConfirmarRecepcionAliado);
    final inTransit = lines.every((l) =>
        l.status == TransactionRequestStatus.enTransito ||
        l.status == TransactionRequestStatus.enviado);
    final pay = orderRetailerPaymentSummary(lines);
    final invoice = orderB2bInvoiceSummary(lines);
    final needsBuyer = lines.any((l) => l.qtyAdjustmentPendienteAliado);
    final correcting = lines.any((l) => l.qtyAdjustmentCorreccionProveedor);
    final open = lines.any((l) => l.qtyAdjustmentAbierto);
    if (viewer == store) {
      final cashOnDelivery = pay.inReviewCount == 0 &&
          !pay.isFullyApproved &&
          lines.every((l) => l.esPagoContraEntrega);
      if (needsBuyer) {
        return const OrderNextStep(store,
            'Revisa los cambios de productos y cantidades antes de responder.');
      }
      if (open) {
        return const OrderNextStep(
            admin, 'B2B Conecta está validando la disponibilidad.');
      }
      if (shipping.hasStageDiscrepancy ||
          lines.any((l) => l.tieneIncidenciaAdminAbierta)) {
        return const OrderNextStep(
            admin, 'B2B Conecta está revisando la entrega.');
      }
      if (pay.rejectedCount > 0 && invoice.isFullyReleased) {
        return const OrderNextStep(
            store,
            'Revisa el motivo del rechazo y corrige el pago.',
            OrderDestination.sale);
      }
      if (receiving) {
        return OrderNextStep(
            store,
            lines.every((l) => l.customerPickup)
                ? 'Confirma el retiro cuando tengas los productos.'
                : cashOnDelivery
                    ? 'Paga al recibir y confirma la entrega de los productos.'
                    : 'Confirma la recepción cuando llegue el pedido.',
            OrderDestination.tracking);
      }
      if (pay.inReviewCount > 0) {
        return const OrderNextStep(
            admin, 'B2B Conecta está verificando tu pago.');
      }
      if (delivered && pay.isFullyApproved) {
        return const OrderNextStep(null, 'Entrega y pago confirmados.');
      }
      if (!pay.isFullyApproved &&
          invoice.isFullyReleased &&
          (delivered || lines.any((l) => !l.esPagoContraEntrega))) {
        return const OrderNextStep(
            store,
            'Revisa tu factura y registra el pago pendiente.',
            OrderDestination.sale);
      }
      if (delivered) {
        return const OrderNextStep(
            admin, 'B2B Conecta debe completar la facturación.');
      }
      if (lines.every((l) => l.status == TransactionRequestStatus.pendiente)) {
        if (lines
            .every((l) => l.reservaVigente || l.reservaAceptadaBloqueada)) {
          return OrderNextStep(
              admin,
              invoice.isFullyReleased
                  ? 'Disponibilidad confirmada. B2B coordina la entrega.'
                  : 'Disponibilidad confirmada. Falta la factura de B2B.');
        }
        return const OrderNextStep(
            admin, 'B2B Conecta está validando la disponibilidad.');
      }
      return OrderNextStep(
          admin,
          cashOnDelivery
              ? 'B2B Conecta coordina la entrega. Paga al recibir.'
              : 'B2B Conecta está coordinando la entrega.');
    }

    if (viewer == admin && lines.any((l) => l.tieneIncidenciaAdminAbierta)) {
      return const OrderNextStep(
          admin,
          'Revisa la incidencia abierta antes del cierre.',
          OrderDestination.closing);
    }
    if (open) {
      if (viewer == supplier && !correcting && !needsBuyer) {
        return const OrderNextStep(
            admin, 'B2B Conecta está revisando el ajuste.');
      }
      if (viewer == admin && correcting) {
        return const OrderNextStep(
            supplier, 'El mayorista debe corregir su propuesta.');
      }
      if (correcting) {
        return const OrderNextStep(
            supplier,
            'Corrige la propuesta de productos y cantidades.',
            OrderDestination.products);
      }
      if (needsBuyer) {
        return const OrderNextStep(
            store, 'El minorista debe responder al ajuste.');
      }
      return OrderNextStep(
          admin,
          lines.any((l) => l.qtyAdjustmentRechazadoAliado)
              ? 'Revisa el ajuste rechazado por el minorista.'
              : 'Revisa la propuesta de ajuste.',
          OrderDestination.products);
    }
    final purchase = orderSupplierPaymentSummary(lines);
    if (viewer == supplier && purchase.differenceCount > 0) {
      return const OrderNextStep(
          admin, 'B2B Conecta debe revisar la diferencia que reportaste.');
    }
    if (purchase.differenceCount > 0) {
      return const OrderNextStep(
          admin,
          'Revisa la diferencia reportada en el pago al mayorista.',
          OrderDestination.purchase);
    }
    if (viewer == supplier &&
        lines.any((l) => l.proveedorPagoPendienteRevisionMayorista)) {
      return const OrderNextStep(
          supplier,
          'Verifica el pago de B2B y confirma el importe o reporta una diferencia.',
          OrderDestination.purchase);
    }
    if (viewer == admin && pay.inReviewCount > 0) {
      return const OrderNextStep(
          admin, 'Verifica el pago del minorista.', OrderDestination.closing);
    }
    if (viewer == supplier && shipping.hasStageDiscrepancy) {
      return const OrderNextStep(
          admin, 'B2B Conecta está revisando este envío.');
    }
    if (shipping.hasStageDiscrepancy) {
      return const OrderNextStep(
          admin,
          'Revisa las partidas con avances distintos.',
          OrderDestination.tracking);
    }
    if (!delivered && !inTransit) {
      if (lines.any((l) => l.canRespondToReservation)) {
        if (viewer == admin) {
          return const OrderNextStep(supplier,
              'El mayorista debe responder a la propuesta de reserva.');
        }
        return const OrderNextStep(
            supplier,
            'Confirma la disponibilidad hasta la fecha propuesta o rechaza la reserva.',
            OrderDestination.reservation);
      }
      if (lines.any((l) =>
          l.reservaVencida ||
          l.reservaPropuestaRechazada ||
          l.reservaPropuestaPendiente)) {
        if (viewer == supplier) {
          return const OrderNextStep(
              admin, 'B2B Conecta debe proponer otra fecha de reserva.');
        }
        return const OrderNextStep(
            admin,
            'Revisa la vigencia y propón otra fecha de reserva.',
            OrderDestination.reservation);
      }
      if (purchase.invoiceCount == 0) {
        if (lines.every(importerCanAttachInvoice)) {
          if (viewer == admin) {
            return const OrderNextStep(
                supplier, 'El mayorista debe adjuntar su factura.');
          }
          return const OrderNextStep(
              supplier,
              'Adjunta la factura de los productos reservados.',
              OrderDestination.purchase);
        }
        if (!lines
            .every((l) => l.reservaVigente || l.reservaAceptadaBloqueada)) {
          if (viewer == supplier) {
            return const OrderNextStep(admin,
                'B2B Conecta debe proponer una fecha de reserva. Revisa las cantidades mientras tanto.');
          }
          return const OrderNextStep(
              admin,
              'Propón una fecha de reserva al mayorista.',
              OrderDestination.reservation);
        }
      }
    }
    if (viewer == supplier) {
      if (purchase.isFullyReceived) {
        return const OrderNextStep(
            null, 'Pago recibido. B2B Conecta gestiona la entrega.');
      }
      if (lines.every((l) => l.proveedorFacturaRevisada) &&
          purchase.confirmedCount == 0) {
        return OrderNextStep(admin, 'Factura recibida. Falta el pago de B2B.',
            null, delivered ? 'Pago pendiente de confirmación' : null);
      }
      return OrderNextStep(admin, 'B2B Conecta gestiona la compra y el pago.',
          null, delivered ? 'Pago pendiente de confirmación' : null);
    }
    if (lines.any((l) =>
        l.hasProveedorFactura &&
        !l.proveedorFacturaRevisada &&
        !l.proveedorPagoConfirmado)) {
      return const OrderNextStep(
          admin,
          'Revisa y confirma la recepción de la factura del mayorista.',
          OrderDestination.purchase);
    }
    if (!inTransit && !delivered && lines.any((l) => !l.puedeAutorizarRetiro)) {
      return const OrderNextStep(
          admin,
          'Verifica el pago acordado antes del retiro.',
          OrderDestination.purchase);
    }
    if (purchase.invoiceCount > 0 && !invoice.isFullyReleased) {
      return OrderNextStep(
          admin,
          invoice.canRelease
              ? 'Revisa y libera la factura para el minorista.'
              : 'Prepara la factura de B2B para el minorista.',
          OrderDestination.sale);
    }
    if (pay.rejectedCount > 0 && invoice.isFullyReleased) {
      return const OrderNextStep(
          store, 'El minorista debe corregir el pago rechazado.');
    }
    if (delivered) {
      if (!purchase.isFullyConfirmed) {
        return const OrderNextStep(
            admin,
            'Verifica el pago pendiente al mayorista.',
            OrderDestination.purchase);
      }
      if (!pay.isFullyApproved) {
        return const OrderNextStep(
            admin,
            'Revisa el cobro pendiente tras la entrega.',
            OrderDestination.closing);
      }
      if (!purchase.isFullyReceived) {
        return const OrderNextStep(
            supplier, 'El mayorista debe verificar el pago de B2B.');
      }
      return const OrderNextStep(
          null, 'Entrega, cobro y pago al mayorista confirmados.');
    }
    if (receiving) {
      return const OrderNextStep(
          store, 'El minorista debe confirmar la recepción.');
    }
    if (lines.any((l) =>
        !l.customerPickup &&
        !l.carrierDecisionResolved &&
        !l.tieneTransporteAsignadoPorAdmin)) {
      return const OrderNextStep(
          admin,
          'Coordina el transporte para esta entrega.',
          OrderDestination.transport);
    }
    return const OrderNextStep(
        admin,
        'Revisa la preparación y el avance del envío.',
        OrderDestination.tracking);
  }
}

/// Solo lectura. Las decisiones se toman en el detalle del proveedor.
class OrderListNextStep extends StatelessWidget {
  const OrderListNextStep(
      {super.key, required this.lines, required this.viewer});
  final List<TransactionRequestModel> lines;
  final AppHomeRole viewer;
  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final step = OrderNextStep.forGroup(lines, viewer);
    if (step == null) {
      return Text(
          lines.map((l) => l.ownerId).toSet().length > 1
              ? 'Revisar por proveedor'
              : '—',
          style: TextStyle(color: theme.textSecondary));
    }
    final mine = step.owner == viewer;
    return Tooltip(
        message: step.message,
        child: Text(
            mine && step.destination != null
                ? switch (step.destination!) {
                    OrderDestination.products => 'Revisar cantidades',
                    OrderDestination.sale => viewer == AppHomeRole.administrador
                        ? 'Gestionar venta'
                        : 'Revisar pago',
                    OrderDestination.purchase =>
                      viewer == AppHomeRole.administrador
                          ? 'Revisar compra'
                          : 'Factura y cobro',
                    OrderDestination.reservation => 'Revisar reserva',
                    OrderDestination.transport => 'Coordinar transporte',
                    OrderDestination.closing => 'Revisar cierre',
                    OrderDestination.tracking => 'Revisar entrega',
                  }
                : step.message,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontWeight: mine ? FontWeight.w600 : FontWeight.w400,
                fontSize: 12.5,
                height: 1.35,
                color: mine ? theme.brand : theme.textSecondary)));
  }
}

class OrderNextStepCard extends StatelessWidget {
  const OrderNextStepCard(
      {super.key,
      required this.step,
      required this.viewer,
      this.onOpen,
      this.desktop = false,
      this.onInspect,
      this.inspectLabel});
  final bool desktop;
  final VoidCallback? onInspect;
  final String? inspectLabel;
  final OrderNextStep step;
  final AppHomeRole viewer;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final mine = step.owner == viewer;
    final done = step.owner == null;
    final color = done
        ? theme.successFg
        : mine
            ? theme.brand
            : theme.textSecondary;
    final title = mine
        ? 'Tu siguiente acción'
        : switch (step.owner) {
            AppHomeRole.aliado => 'En espera del minorista',
            AppHomeRole.administrador => 'En espera de B2B Conecta',
            AppHomeRole.importador => 'En espera del mayorista',
            null => 'Confirmado',
          };
    final target = step.destination;
    final open = mine && target != null ? onOpen : null;
    if (desktop) {
      final heading = !mine
          ? (done ? 'Gestión completada' : step.waitingTitle ?? 'Por confirmar')
          : switch (target) {
              OrderDestination.products => 'Revisar cantidades',
              OrderDestination.reservation => viewer == AppHomeRole.importador
                  ? 'Responder a la reserva'
                  : 'Gestionar reserva',
              OrderDestination.sale => viewer == AppHomeRole.administrador
                  ? 'Facturar a la tienda'
                  : 'Gestionar pago',
              OrderDestination.purchase => viewer == AppHomeRole.administrador
                  ? 'Revisar compra'
                  : 'Factura y cobro',
              OrderDestination.transport => 'Coordinar entrega',
              OrderDestination.closing => 'Verificar cierre',
              OrderDestination.tracking => 'Revisar seguimiento',
              null => 'Revisar pedido'
            };
      final action = open ?? onInspect;
      final label = open == null
          ? inspectLabel
          : switch (target) {
              OrderDestination.purchase
                  when viewer == AppHomeRole.administrador =>
                'Ver compra',
              OrderDestination.sale when viewer == AppHomeRole.administrador =>
                'Ver venta al minorista',
              _ => target?.label,
            };
      return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: action,
          child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        done ? theme.successBg : theme.brandContainer,
                        Color.alphaBlend(
                            (done ? theme.successBg : theme.brandContainer)
                                .withOpacity(.38),
                            theme.surfaceCard)
                      ]),
                  border: Border.all(color: theme.borderSubtle),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: B2BThemeExtension.cardShadowOf(context)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(children: [
                      MaterialLucideIcon(
                          done
                              ? Icons.check_circle_outline
                              : mine
                                  ? Icons.arrow_circle_right_outlined
                                  : Icons.schedule_outlined,
                          color: done ? theme.successFg : theme.brand,
                          size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(title,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color:
                                      done ? theme.successFg : theme.brand))),
                    ]),
                    const SizedBox(height: 10),
                    Text(heading,
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: theme.textPrimary)),
                    const SizedBox(height: 8),
                    Text(step.message,
                        style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            fontWeight: FontWeight.w400,
                            color: theme.textSecondary)),
                    if (action != null && label != null) ...[
                      const SizedBox(height: 15),
                      FilledButton(
                          style: FilledButton.styleFrom(
                              shape: const StadiumBorder(),
                              minimumSize: const Size(0, 40)),
                          onPressed: action,
                          child: Text(label, textAlign: TextAlign.center)),
                    ]
                  ])));
    }
    return Material(
        color: done
            ? theme.successBg
            : mine
                ? theme.brandContainer
                : theme.surfaceSubtle,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: theme.borderSubtle)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: open,
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MaterialLucideIcon(
                          done
                              ? Icons.check_circle_outline
                              : mine
                                  ? Icons.arrow_circle_right_outlined
                                  : Icons.schedule_outlined,
                          size: 19,
                          color: color),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(title,
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: color)),
                            const SizedBox(height: 3),
                            Text(step.message,
                                style: TextStyle(
                                    fontSize: 13,
                                    height: 1.35,
                                    color: theme.textPrimary)),
                            if (open != null && target != null) ...[
                              const SizedBox(height: 5),
                              Text(
                                  target == OrderDestination.purchase &&
                                          viewer == AppHomeRole.administrador
                                      ? 'Ver compra'
                                      : target.label,
                                  style: TextStyle(
                                      color: theme.brand,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12)),
                            ]
                          ])),
                      if (open != null)
                        MaterialLucideIcon(Icons.chevron_right,
                            size: 18, color: theme.brand),
                    ]))));
  }
}
