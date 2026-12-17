import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'order_vocab.dart';

/// Etiquetas de estado, titulares y botones de avance del ciclo del pedido.
abstract final class OrderStatusFlowCopy {
  static String labelEs(String status) => switch (status) {
        TransactionRequestStatus.pendiente => 'Nuevo · en revisión',
        TransactionRequestStatus.aprobadoAdmin => 'Aprobado por B2B Conecta',
        TransactionRequestStatus.rechazado => 'Cancelado o rechazado',
        TransactionRequestStatus.enPreparacion => 'En preparación',
        TransactionRequestStatus.pedidoListo => 'Listo para recolección',
        TransactionRequestStatus.enTransito => 'En tránsito',
        TransactionRequestStatus.enviado => 'En tránsito',
        TransactionRequestStatus.entregado => 'Entregado',
        _ => status,
      };

  static String importerFilterLabelEs(String status) =>
      status == TransactionRequestStatus.pendiente
          ? 'Pedido nuevo'
          : labelEs(status);

  static String actionLabelForNext(String nextStatus) => switch (nextStatus) {
        TransactionRequestStatus.enPreparacion => 'Marcar en preparación',
        TransactionRequestStatus.pedidoListo => 'Marcar listo para recolección',
        TransactionRequestStatus.enTransito => 'Marcar en tránsito',
        TransactionRequestStatus.enviado => 'Marcar en tránsito',
        TransactionRequestStatus.entregado => 'Confirmar recepción en su taller',
        _ => 'Avanzar pedido',
      };

  static String importerAdvanceButtonLabel(
    String nextStatus, {
    bool checkoutGroup = false,
  }) {
    if (!checkoutGroup) return actionLabelForNext(nextStatus);
    return switch (nextStatus) {
      TransactionRequestStatus.enPreparacion => 'Preparar carrito',
      TransactionRequestStatus.pedidoListo => 'Listo para recolección',
      TransactionRequestStatus.enTransito => 'Despachar carrito',
      _ => actionLabelForNext(nextStatus),
    };
  }

  static String importerOperationalHeadline(String status) => switch (status) {
        TransactionRequestStatus.entregado => 'Pedido cerrado',
        TransactionRequestStatus.rechazado => '—',
        TransactionRequestStatus.pedidoListo =>
          'Listo · seguimiento en solo lectura · B2B Conecta marca el tránsito',
        TransactionRequestStatus.enTransito ||
        TransactionRequestStatus.enviado =>
          'En tránsito · la tienda minorista confirma la recepción',
        TransactionRequestStatus.enPreparacion =>
          'En preparación · B2B Conecta gestiona el avance',
        TransactionRequestStatus.pendiente =>
          'Nuevo pedido · B2B Conecta marcará la preparación',
        _ => 'Pedido activo · seguimiento en solo lectura',
      };

  static String aliadoTrackingHeadline(
    String status, {
    bool canceladoPorAliado = false,
    bool canceladoPorImportador = false,
    bool anuladoPorMotolink = false,
  }) =>
      switch (status) {
        TransactionRequestStatus.pendiente =>
          'Solicitud enviada · ${OrderVocab.b2b} la revisará',
        TransactionRequestStatus.enPreparacion =>
          '${OrderVocab.b2b} prepara su pedido',
        TransactionRequestStatus.pedidoListo =>
          'Mercancía lista · defina el transporte',
        TransactionRequestStatus.enTransito ||
        TransactionRequestStatus.enviado =>
          'En camino · confirme al recibir en su taller',
        TransactionRequestStatus.entregado => 'Entregado',
        TransactionRequestStatus.rechazado => () {
          if (canceladoPorAliado) return 'Solicitud cancelada por usted';
          if (canceladoPorImportador) {
            return 'Pedido cancelado por ${OrderVocab.b2b}';
          }
          if (anuladoPorMotolink) return 'Pedido anulado por ${OrderVocab.b2b}';
          return 'Pedido rechazado';
        }(),
        _ => '—',
      };

  /// Sufijo en listas cuando hay pago pendiente tras entrega.
  static const morosoListSuffix = ' · ${OrderVocab.chipPagoPendiente}';

  /// Qué puede hacer ahora la tienda, visible sin abrir la ficha.
  static String aliadoCollapsedHint(String status) => switch (status) {
        TransactionRequestStatus.pendiente =>
          '${OrderVocab.b2b} confirma el stock. Abra el detalle para ver el pedido o cancelarlo.',
        TransactionRequestStatus.enPreparacion =>
          '${OrderVocab.b2b} prepara los productos. Abra el detalle para ver el avance.',
        TransactionRequestStatus.pedidoListo =>
          'La mercancía está lista. Abra el detalle para elegir el transporte.',
        TransactionRequestStatus.enTransito ||
        TransactionRequestStatus.enviado =>
          'Va en camino. Abra el detalle y confirme cuando lo reciba en el taller.',
        TransactionRequestStatus.entregado =>
          'Entregado. Durante 7 días, abra el detalle si algo no está bien con el pedido.',
        TransactionRequestStatus.rechazado =>
          'Este pedido no sigue. Abra el detalle para ver el motivo.',
        _ => 'Abra el detalle para ver el seguimiento.',
      };

  /// Proveedor: seguimiento en solo lectura; el avance lo marca B2B Conecta.
  static String importerCollapsedHint(String status) => switch (status) {
        TransactionRequestStatus.pendiente =>
          'Pedido en revisión. B2B Conecta marcará la preparación; usted puede adjuntar factura y consultar el chat.',
        TransactionRequestStatus.enPreparacion =>
          'En preparación. B2B Conecta marcará «listo» cuando corresponda; revise factura y disponibilidad.',
        TransactionRequestStatus.pedidoListo =>
          'Listo para recolección. B2B Conecta marca el tránsito; defina flete o punto de retiro si aplica.',
        TransactionRequestStatus.enTransito ||
        TransactionRequestStatus.enviado =>
          'En tránsito. La tienda confirma la recepción. El detalle muestra el seguimiento.',
        TransactionRequestStatus.entregado =>
          'Pedido recibido. Si la tienda reporta un producto, en el detalle puede cambiarlo o dejarlo como crédito.',
        TransactionRequestStatus.rechazado =>
          'Este pedido no sigue. Abra el detalle para ver el motivo.',
        _ => 'Abra el detalle para ver el seguimiento del pedido.',
      };

  static const importerStatusReadOnlyBanner =
      'Estados del pedido: solo lectura. B2B Conecta marca el avance del fulfillment.';
}
