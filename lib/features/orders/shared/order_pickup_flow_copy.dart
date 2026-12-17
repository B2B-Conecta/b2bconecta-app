import 'package:motolink_pro_app/features/logistics/carrier_decision.dart';
import 'transaction_request_model.dart';

/// Textos del flujo pedido listo → transporte → recolección → en tránsito.
abstract final class OrderPickupFlowCopy {
  // —— Aliado: transporte (solo lectura; Admin asigna) ——

  static const aliadoTransporteTitulo = '¿Cómo se entrega este pedido?';
  static const aliadoTransporteIntro =
      'La mercancía está lista en el almacén. B2B Conecta asigna el transporte.';

  static const aliadoTransporteElegidoTitulo = 'Transportista confirmado';
  static String aliadoTransporteElegidoCuerpo(String? carrierName) =>
      '${carrierName ?? 'El transportista asignado'} retirará el pedido. '
      'B2B Conecta le indicará el punto de recolección.';

  static const aliadoTransportePendienteFactura =
      'Cuando B2B Conecta envíe la factura y confirme la recolección, '
      'verá el envío en tránsito.';

  static const aliadoEntregaPropiaTitulo = 'Entrega gestionada por B2B Conecta';
  static const aliadoEntregaPropiaCuerpo =
      'Administración gestiona el despacho sin catálogo de transportistas. '
      'B2B Conecta coordinará el retiro y le indicará el punto de recolección.';

  static const aliadoSkipDialogTitulo =
      '¿Dejamos la entrega a criterio de B2B Conecta?';
  static const aliadoSkipDialogCuerpo =
      'No se usará un transportista del catálogo. '
      'B2B Conecta definirá cómo y dónde se entrega la mercancía.';

  static const aliadoSkipBoton = 'A elección de B2B';
  static const aliadoSkipExito =
      'Listo: B2B Conecta coordinará la entrega. Le avisaremos cuando indique el punto de recolección.';

  static const aliadoElegirTransportista = 'Elegir transportista';
  static const aliadoCambiarTransportista = 'Cambiar transportista';

  static const aliadoSinTransportistasElegiblesTitulo =
      'Sin transportistas para su zona';
  static const aliadoSinTransportistasElegiblesCuerpo =
      'B2B Conecta coordinará el envío a su dirección. '
      'Puede consultar por chat si necesita ajustar la cobertura.';

  static const aliadoFleteFacturaTitulo = '¿Cómo facturar el flete?';
  static const aliadoFleteFacturaIntro =
      'Indique si prefiere una sola factura de B2B Conecta o dos por separado.';
  static const aliadoFleteIncluidoTitulo = 'Una factura con el flete incluido';
  static const aliadoFleteIncluidoCuerpo =
      'B2B Conecta incluirá el monto del transporte en su factura de mercancía.';
  static const aliadoFleteSeparadoTitulo = 'Dos facturas por separado';
  static const aliadoFleteSeparadoCuerpo =
      'Factura de B2B Conecta por la mercancía y factura aparte del transportista.';

  // —— Proveedor (solo lectura): transporte ——

  static const importadorPasoTransporte = 'Paso 1 · Transporte';

  static const importadorEsperaAliadoTitulo = 'Esperando a B2B Conecta';
  static const importadorEsperaAliadoCuerpo =
      'Administración asignará el transportista o registrará el despacho. '
      'Su panel es solo consulta en este paso.';

  static const importadorAliadoSinPlataformaTitulo =
      'Despacho gestionado por B2B Conecta';
  static const importadorAliadoSinPlataformaCuerpo =
      'Administración registró el despacho sin catálogo. '
      'Indique dónde retiran la mercancía cuando se lo soliciten.';

  static const importadorSinTransportistasTitulo =
      'Entrega sin transportista del catálogo';
  static const importadorSinTransportistasCuerpo =
      'No hay transportistas activos en catálogo. '
      'B2B Conecta coordinará el retiro; prepare el punto de recolección.';

  static const importadorTransportistaPendienteTitulo =
      'Transporte pendiente de asignación';
  static const importadorTransportistaPendienteCuerpo =
      'B2B Conecta aún no ha confirmado el transportista del catálogo.';

  static const importadorTransportistaElegidoTitulo =
      'Transportista asignado por B2B Conecta';

  // —— Proveedor: recolección ——

  static const importadorPasoRecoleccion = 'Paso 2 · Punto de recolección';

  static const importadorEsperaParaRecoleccion =
      'Cuando B2B Conecta asigne el transporte, podrá indicar aquí dónde retiran la mercancía.';

  static const importadorRecoleccionTuTurnoTitulo =
      'Indique dónde retiran la mercancía';
  static String importadorRecoleccionConTransportista(String? carrierName) =>
      '${carrierName ?? 'El transportista'} retirará el pedido. Elija la dirección de recolección.';
  static const importadorRecoleccionEntregaAliado =
      'B2B Conecta gestiona el despacho. Indique dónde retiran la mercancía.';
  static const importadorRecoleccionGenerica =
      'Elija si retiran desde su almacén, la base del transportista u otra ubicación guardada.';

  static const importadorRecoleccionBoton = 'Elegir punto de recolección';
  static const importadorRecoleccionExito =
      'Punto de recolección guardado. B2B Conecta podrá marcar «En tránsito» cuando corresponda.';

  static const importadorRecoleccionDialogTitulo = '¿Dónde retiran la mercancía?';
  static const importadorAlmacenSubtitulo =
      'Dirección de su perfil o almacén principal';
  static const importadorBaseTransportistaSubtitulo =
      'Sede o patio del transportista elegido';
  static const importadorUbicacionAlternaSubtitulo =
      'Otra dirección que guardó previamente';

  // —— Compartido: visualización ——

  static const recoleccionTitulo = 'Punto de recolección';
  static const recoleccionPendienteImportador =
      'El almacén aún no indicó dónde retiran la mercancía.';
  static const recoleccionPendienteGenerico =
      'Pendiente de confirmar el punto de recolección.';

  static const abrirMapas = 'Ver en mapas';

  // —— Bloqueos al avanzar ——

  static const bloqueoEsperaAliadoTransporte =
      'Primero B2B Conecta debe asignar el transporte (catálogo o despacho propio).';
  static const bloqueoFaltaRecoleccion =
      'Antes de «En tránsito», confirme el punto de recolección en la sección del pedido.';
  static const bloqueoFaltaTransportista =
      'B2B Conecta debe asignar un transportista del catálogo antes de marcar «En tránsito».';

  // —— Ubicaciones alternas (config) ——

  static const ubicacionesTitulo = 'Puntos de retiro';
  static const ubicacionesIntro =
      'Guarde direcciones adicionales para usarlas al confirmar dónde retiran los pedidos.';
  static const ubicacionesVacias =
      'Aún no tiene ubicaciones guardadas. Puede usar su almacén o la base del transportista.';

  // —— Detalle / admin ——

  static const detalleListoRecoleccion =
      'Pedido listo en el almacén. Coordine el retiro según el punto de recolección indicado.';
  static const detalleListoEsperando =
      'Pedido listo en el almacén. Aún falta confirmar dónde retiran la mercancía.';

  static String importadorRecoleccionCuerpo(TransactionRequestModel r) {
    return switch (r.carrierDecision) {
      CarrierDecision.selected => importadorRecoleccionConTransportista(
          r.carrierDisplayCompanyName,
        ),
      CarrierDecision.skipped => importadorRecoleccionEntregaAliado,
      _ => importadorRecoleccionGenerica,
    };
  }
}
