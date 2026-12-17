/// Condición de pago al proveedor (Administración, por proveedor del carrito).
abstract final class ProveedorPagoCondicion {
  static const porAcordar = 'por_acordar';
  static const antesDelRetiro = 'antes_del_retiro';
  static const despuesDeEntrega = 'despues_de_entrega';

  static const values = <String>[
    porAcordar,
    antesDelRetiro,
    despuesDeEntrega,
  ];

  static String labelEs(String? code) => switch (code) {
        porAcordar => 'Por acordar',
        antesDelRetiro => 'Antes del retiro',
        despuesDeEntrega => 'Después de la entrega',
        _ => 'Sin registrar',
      };
}

/// Hito de exigibilidad cuando la condición es [ProveedorPagoCondicion.despuesDeEntrega].
abstract final class ProveedorPagoHito {
  static const entregaConfirmada = 'entrega_confirmada';
  static const cobroMinoristaConfirmado = 'cobro_minorista_confirmado';
  static const fechaPactada = 'fecha_pactada';

  static const values = <String>[
    entregaConfirmada,
    cobroMinoristaConfirmado,
    fechaPactada,
  ];

  static String labelEs(String? code) => switch (code) {
        entregaConfirmada => 'Entrega confirmada',
        cobroMinoristaConfirmado => 'Cobro al minorista confirmado',
        fechaPactada => 'Fecha pactada',
        _ => '—',
      };
}
