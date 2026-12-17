import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Tres hitos operativos independientes del pedido intermediado.
abstract final class OrderMilestone {
  static const entregaFisica = 'entrega_fisica';
  static const cobroMinorista = 'cobro_minorista';
  static const pagoProveedor = 'pago_proveedor';

  static String labelEs(String code) => switch (code) {
        entregaFisica => 'Entrega física',
        cobroMinorista => 'Cobro al minorista',
        pagoProveedor => 'Pago al proveedor',
        _ => code,
      };

  static String detalleEs(TransactionRequestModel r, String code) =>
      switch (code) {
        entregaFisica => r.hitoEntregaFisicaConfirmada
            ? 'Confirmada'
            : r.tieneEntregaFallidaRegistrada
                ? 'Fallida (reintento pendiente)'
                : 'Pendiente',
        cobroMinorista => r.hitoCobroMinoristaConfirmado
            ? 'Confirmado'
            : r.entregaFisicaSinCobro
                ? 'Pendiente tras entrega'
                : 'Pendiente',
        pagoProveedor => r.hitoPagoProveedorConfirmado
            ? 'Confirmado'
            : 'Pendiente',
        _ => '—',
      };

  static bool isDone(TransactionRequestModel r, String code) => switch (code) {
        entregaFisica => r.hitoEntregaFisicaConfirmada,
        cobroMinorista => r.hitoCobroMinoristaConfirmado,
        pagoProveedor => r.hitoPagoProveedorConfirmado,
        _ => false,
      };
}

abstract final class OrderAdminIncidentKind {
  static const entregaFallida = 'entrega_fallida';
  static const entregaSinCobro = 'entrega_sin_cobro';

  static String labelEs(String? code) => switch (code?.trim()) {
        entregaFallida => 'Entrega fallida',
        entregaSinCobro => 'Entrega sin cobro',
        _ => 'Incidencia',
      };
}
