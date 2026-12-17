import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'order_vocab.dart';

/// Factura, comprobante, flete y estados de pago.
abstract final class OrderPaymentFlowCopy {
  // —— Factura del mayorista a B2B (compra; la tienda no la ve) ——

  static const importadorFacturaTitulo = OrderVocab.facturaImportador;
  static const importadorFacturaTituloReferencia =
      '${OrderVocab.facturaImportador} (referencia)';

  static const importadorFacturaAyuda =
      'Adjunte PDF o imagen de su factura a nombre de B2B Conecta. '
      'La necesitará antes de marcar «En tránsito». La tienda no recibe este archivo.';
  static const importadorFacturaAyudaCompacta =
      'Adjunte o actualice su factura a B2B antes de marcar «En tránsito».';
  static const importadorFacturaAyudaCarrito =
      'Un solo archivo para todo el carrito de este proveedor (compra a B2B).';
  static const importadorFacturaSoloLectura = 'Archivo adjunto · solo consulta.';
  static const importadorFacturaExito = 'Factura del proveedor guardada.';
  static const importadorFacturaRegistrada = 'Factura registrada';

  static const aliadoEsperaFactura =
      '${OrderVocab.b2b} aún no envía su factura. Cuando la reciba, '
      'podrá registrar el pago en esta sección.';
  static const aliadoEsperaFacturaContraEntrega =
      '${OrderVocab.b2b} aún no envía la factura o confirmación. '
      'Con pago contra entrega, abone al recibir el pedido.';
  static const aliadoVerFactura = 'Ver factura de ${OrderVocab.b2b}';
  static const aliadoFacturaContraEntregaHint =
      'Revise el monto. El cobro es contra entrega: pague al recibir.';

  static const bloqueoSinFacturaImportador =
      'Adjunte la factura del proveedor antes de marcar «En tránsito».';

  // —— Comprobante de la tienda a B2B (venta; revisa Administración) ——

  static const importadorVerificarPagoTitulo = 'Comprobante de la tienda minorista';
  static const importadorRechazarComprobanteTitulo = 'Rechazar comprobante';
  static const importadorRechazarComprobanteMotivo = 'Motivo (opcional)';

  static String pagoEstadoLabel(String? estado) => switch (estado?.trim()) {
        PagoRevisionEstado.aprobado => 'Pago confirmado',
        PagoRevisionEstado.enRevision => 'En revisión',
        PagoRevisionEstado.rechazado => 'Comprobante rechazado',
        _ => 'Sin comprobante',
      };

  // —— Flete separado ——

  static const seccionFleteTitulo = OrderVocab.seccionPagoFlete;
  static const seccionFleteTituloLargo = 'Flete (pago al transportista)';
  static const importadorFleteAyuda =
      'Pago separado al transportista. Adjunte la factura del flete '
      'además de la de mercancía antes de «En tránsito».';
  static const bloqueoSinFacturaFlete =
      'Adjunte la factura del flete antes de marcar «En tránsito».';

  static const aliadoFleteInstruccion =
      'Pague al transportista según los datos indicados y adjunte el comprobante.';

  // —— Secciones colapsables (aliado) ——

  static const aliadoSeccionPagoSubtitulo =
      'Factura de ${OrderVocab.b2b} y cobro (contra entrega por defecto)';
  static const aliadoSeccionPagoInfo =
      'Revise la factura de ${OrderVocab.b2b}. Por defecto el cobro es contra entrega: '
      'abone al recibir; ${OrderVocab.b2b} confirma el cobro. '
      'Si le indican pago anticipado, registre el comprobante aquí.';

  // —— Moroso / pago pendiente ——

  static String morosoDetalleAliado(TransactionRequestModel r) {
    final impPend = r.pagoImportadorPendienteTrasEntrega;
    final fletePend = r.pagoFletePendienteTrasEntrega;

    if (impPend && fletePend) {
      return 'Faltan dos pagos: comprobante de la factura de ${OrderVocab.b2b} y '
          'pago del flete al transportista. Complételos en las secciones indicadas.';
    }
    if (fletePend) {
      if (!r.hasFleteComprobantePago) {
        return 'Falta el comprobante del flete. Regístrelo en «${OrderVocab.seccionPagoFlete}».';
      }
      if (r.fletePagoEstadoRevisionEfectivo == PagoRevisionEstado.enRevision) {
        return 'Comprobante del flete en revisión por ${OrderVocab.b2b}.';
      }
      if (r.fletePagoEstadoRevisionEfectivo == PagoRevisionEstado.rechazado) {
        return 'Comprobante del flete rechazado. Adjunte uno nuevo en '
            '«${OrderVocab.seccionPagoFlete}».';
      }
      return 'Pago del flete pendiente de confirmación por ${OrderVocab.b2b}.';
    }
    if (!r.hasFacturaB2bParaMinorista) {
      if (r.esPagoContraEntrega) {
        return 'Pedido recibido · cobro contra entrega pendiente de confirmación por ${OrderVocab.b2b}.';
      }
      return 'Pedido recibido. Cuando ${OrderVocab.b2b} envíe su factura, '
          'registre su comprobante en «${OrderVocab.seccionPagoFactura}».';
    }
    if (r.esPagoContraEntrega) {
      return 'Pago contra entrega pendiente de confirmación por ${OrderVocab.b2b}.';
    }
    return 'Pago pendiente de aprobación. Revise o actualice su comprobante '
        'en «${OrderVocab.seccionPagoFactura}».';
  }

  static String morosoDetalleImportador(TransactionRequestModel r) {
    final impPend = r.pagoImportadorPendienteTrasEntrega;
    final fletePend = r.pagoFletePendienteTrasEntrega;

    if (impPend && fletePend) {
      return 'Entregado con pagos pendientes: comprobante de la tienda minorista y pago del flete.';
    }
    if (fletePend) {
      return 'Entregado con pago del flete pendiente de su confirmación.';
    }
    if (!r.hasFacturaB2bParaMinorista && !r.esPagoContraEntrega) {
      return 'Entregado. Administración aún no liberó la factura B2B a la tienda.';
    }
    return 'El pago de la tienda a B2B lo confirma Administración (no este panel).';
  }
}
