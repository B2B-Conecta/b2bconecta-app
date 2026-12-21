import 'dart:math';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/jwt_clock_skew.dart';
import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/features/payments/payments_service.dart';
import 'package:motolink_pro_app/features/profile/profile_service.dart';
import 'package:motolink_pro_app/features/kyc/kyc_status.dart';
import 'package:motolink_pro_app/features/kyc/kyc_verification_exception.dart';
import 'package:motolink_pro_app/features/profile/profile_location_exception.dart';
import 'package:motolink_pro_app/features/inventory/product_min_order_qty.dart';
import 'package:motolink_pro_app/features/orders/shared/stock_insufficient_exception.dart';
import 'package:motolink_pro_app/features/orders/shared/pedidos_suspendidos_morosidad_exception.dart';
import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';
import 'package:motolink_pro_app/features/orders/shared/order_message_attachment.dart';
import 'package:motolink_pro_app/features/orders/shared/order_message_audience.dart';
import 'package:motolink_pro_app/features/orders/shared/order_reservation_proposal.dart';
import 'package:motolink_pro_app/features/orders/shared/order_supplier_payment_submission.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_message_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

class OrdersService {
  OrdersService._();

  static Future<TransactionRequestModel?> fetchTransactionRequestById(
    String requestId,
  ) async {
    final id = requestId.trim();
    if (id.isEmpty) return null;
    final row = await _readOrders((fields) => SupabaseAccess.client
        .from('transaction_requests')
        .select(fields)
        .eq('id', id)
        .maybeSingle());
    if (row == null) return null;
    final map = Map<String, dynamic>.from(row as Map);
    _sanitizeRowForCurrentViewer(map);
    return TransactionRequestModel.fromJson(map);
  }

  /// Campos internos de la operación B2B ↔ Aliado + destino final de entrega.
  /// El Importador no los recibe en pedidos intermediados.
  static const _trAliadoDocsAndDeliveryFields = '''
    factura_b2b_storage_path,
    factura_b2b_file_name,
    factura_b2b_uploaded_at,
    factura_b2b_liberada_at,
    factura_b2b_liberada_por,
    factura_b2b_liberada_nota,
    pago_metodo,
    pago_declaracion,
    comprobante_pago_storage_path,
    comprobante_pago_file_name,
    comprobante_pago_submitted_at,
    pago_estado_revision,
    pago_comprobante_rechazo_nota,
    pago_aprobado_at,
    destino_entrega_usa_perfil,
    customer_delivery_mode,
    customer_pickup_location_id,
    customer_delivery_snapshot,
    destino_entrega_texto,
    destino_entrega_maps_url,
    minorista_pago_condicion,
    minorista_pago_condicion_nota,
    minorista_pago_condicion_at,
    minorista_pago_condicion_por,
    flete_comprobante_pago_storage_path,
    flete_comprobante_pago_file_name,
    flete_comprobante_submitted_at,
    flete_pago_estado_revision,
    flete_comprobante_rechazo_nota,
    flete_pago_aprobado_at,''';

  static bool _isHistoricalPreMediationRow(Map<String, dynamic> row) {
    final status = row['status']?.toString().trim();
    if (status != TransactionRequestStatus.entregado &&
        status != TransactionRequestStatus.rechazado) {
      return false;
    }
    final hasLib = row['factura_b2b_liberada_at'] != null &&
        row['factura_b2b_liberada_at'].toString().trim().isNotEmpty;
    final hasB2bFile =
        (row['factura_b2b_storage_path']?.toString().trim() ?? '').isNotEmpty;
    final hasProvCond =
        (row['proveedor_pago_condicion']?.toString().trim() ?? '').isNotEmpty;
    final hasProvComp =
        (row['proveedor_pago_comprobante_storage_path']?.toString().trim() ??
                '')
            .isNotEmpty;
    final hasReserva = row['reserva_confirmada_at'] != null &&
        row['reserva_confirmada_at'].toString().trim().isNotEmpty;
    final hasTransp = row['transporte_asignacion_at'] != null &&
        row['transporte_asignacion_at'].toString().trim().isNotEmpty;
    return hasLib &&
        !hasB2bFile &&
        !hasProvCond &&
        !hasProvComp &&
        !hasReserva &&
        !hasTransp;
  }

  /// Privacidad por rol en lecturas compartidas (p. ej. por ID / grupo).
  static void _sanitizeRowForCurrentViewer(Map<String, dynamic> row) {
    _stripProveedorDocsIfViewerIsAliado(row);
    _stripUnreleasedFacturaB2bIfViewerIsAliado(row);
    _stripAliadoDocsAndIdentityIfViewerIsImportador(row);
  }

  /// Privacidad: el minorista no recibe metadatos de la compra al mayorista.
  static void _stripProveedorDocsIfViewerIsAliado(Map<String, dynamic> row) {
    final uid = SupabaseAccess.currentUserId;
    final aliadoId = row['aliado_id']?.toString();
    if (uid == null || aliadoId == null || aliadoId != uid) return;
    for (final key in const [
      'factura_url',
      'reserva_propuesta_id',
      'reserva_propuesta_estado',
      'reserva_propuesta_vence_at',
      'reserva_propuesta_respondida_at',
      'reserva_propuesta_rechazo_nota',
      'proveedor_factura_storage_path',
      'proveedor_factura_file_name',
      'proveedor_factura_submitted_at',
      'proveedor_factura_uploaded_by',
      'proveedor_factura_uploaded_by_role',
      'proveedor_factura_revisada_at',
      'proveedor_factura_revisada_por',
      'proveedor_pago_condicion',
      'proveedor_pago_condicion_nota',
      'proveedor_pago_condicion_at',
      'proveedor_pago_condicion_por',
      'proveedor_pago_hito',
      'proveedor_pago_hito_fecha',
      'proveedor_pago_confirmado_at',
      'proveedor_pago_confirmado_por',
      'proveedor_pago_confirmado_nota',
      'proveedor_pago_referencia',
      'proveedor_pago_comprobante_storage_path',
      'proveedor_pago_comprobante_file_name',
      'proveedor_pago_submission_id',
      'proveedor_pago_revision_estado',
      'proveedor_pago_revision_at',
      'proveedor_pago_revision_por',
      'proveedor_pago_revision_nota',
      'proveedor_pago_comprobante_prev_storage_path',
      'proveedor_pago_comprobante_prev_file_name',
    ]) {
      row[key] = null;
    }
  }

  /// Privacidad: el aliado no recibe ruta/metadatos de `factura_b2b` antes de su liberación.
  static void _stripUnreleasedFacturaB2bIfViewerIsAliado(
    Map<String, dynamic> row,
  ) {
    final uid = SupabaseAccess.currentUserId;
    final aliadoId = row['aliado_id']?.toString();
    if (uid == null || aliadoId == null || aliadoId != uid) return;
    final liberada = row['factura_b2b_liberada_at']?.toString().trim() ?? '';
    if (liberada.isNotEmpty) return;
    row['factura_b2b_storage_path'] = null;
    row['factura_b2b_file_name'] = null;
    row['factura_b2b_uploaded_at'] = null;
  }

  /// Privacidad: en pedidos intermediados el importador no recibe documentos B2B↔Aliado,
  /// identidad comercial del aliado ni su dirección final de entrega.
  static void _stripAliadoDocsAndIdentityIfViewerIsImportador(
    Map<String, dynamic> row,
  ) {
    final uid = SupabaseAccess.currentUserId;
    final importadorId = row['importador_id']?.toString();
    if (uid == null || importadorId == null || importadorId != uid) return;
    row['aliado'] = null;
    if (_isHistoricalPreMediationRow(row)) return;
    for (final key in const [
      'factura_b2b_storage_path',
      'factura_b2b_file_name',
      'factura_b2b_uploaded_at',
      'factura_b2b_liberada_at',
      'factura_b2b_liberada_por',
      'factura_b2b_liberada_nota',
      'pago_metodo',
      'pago_declaracion',
      'comprobante_pago_storage_path',
      'comprobante_pago_file_name',
      'comprobante_pago_submitted_at',
      'pago_estado_revision',
      'pago_comprobante_rechazo_nota',
      'pago_aprobado_at',
      'efectivo_respaldo_storage_path',
      'efectivo_respaldo_file_name',
      'efectivo_respaldo_submitted_at',
      'minorista_pago_condicion',
      'minorista_pago_condicion_nota',
      'minorista_pago_condicion_at',
      'minorista_pago_condicion_por',
      'flete_comprobante_pago_storage_path',
      'flete_comprobante_pago_file_name',
      'flete_comprobante_submitted_at',
      'flete_pago_estado_revision',
      'flete_comprobante_rechazo_nota',
      'flete_pago_aprobado_at',
      'destino_entrega_usa_perfil',
      'destino_entrega_texto',
      'destino_entrega_maps_url',
      'admin_ruta_maps_url',
      'aliado_entrepreneur_badge',
      'customer_delivery_mode',
      'customer_pickup_location_id',
      'customer_delivery_snapshot',
    ]) {
      row[key] = null;
    }
  }

  /// Filas del mismo carrito (`checkout_group_id` / `original_checkout_group_id`) que [requestId], orden cronológico. Sin grupo → una sola fila.
  static Future<List<TransactionRequestModel>>
      fetchCheckoutGroupLinesForTransactionRequest(String requestId) async {
    final primary = await fetchTransactionRequestById(requestId);
    if (primary == null) return const [];
    final cg = (primary.checkoutGroupId?.trim().isNotEmpty == true
            ? primary.checkoutGroupId
            : primary.originalCheckoutGroupId)
        ?.trim();
    if (cg == null || cg.isEmpty) return [primary];
    final response = await _readOrders((fields) => SupabaseAccess.client
        .from('transaction_requests')
        .select(fields)
        .or('checkout_group_id.eq.$cg,original_checkout_group_id.eq.$cg')
        .order('created_at', ascending: true));
    final list = response as List<dynamic>;
    final rows = list.map((row) {
      final map = Map<String, dynamic>.from(row as Map);
      _sanitizeRowForCurrentViewer(map);
      return TransactionRequestModel.fromJson(map);
    }).toList();
    return rows.isEmpty ? [primary] : rows;
  }

  /// Realtime: nuevos mensajes en el hilo de un pedido (misma tabla que inserta el chat).
  /// Si [audience] se indica, ignora inserciones de otros canales privados.
  static RealtimeChannel subscribeToTransactionRequestMessages({
    required String transactionRequestId,
    required void Function() onInsert,
    String? audience,
  }) {
    final id = transactionRequestId.trim();
    if (id.isEmpty) {
      throw ArgumentError('transactionRequestId vacío');
    }
    final expectedAudience = audience?.trim();
    final unique = DateTime.now().microsecondsSinceEpoch;
    final channel = SupabaseAccess.client
        .channel('trm:req:$id:${expectedAudience ?? 'all'}:$unique');
    channel.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'transaction_request_messages',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'transaction_request_id',
        value: id,
      ),
      callback: (payload) {
        if (expectedAudience != null && expectedAudience.isNotEmpty) {
          final incoming =
              payload.newRecord['audience']?.toString().trim() ?? '';
          if (incoming.isNotEmpty &&
              incoming != expectedAudience &&
              incoming != OrderMessageAudience.shared) {
            return;
          }
        }
        onInsert();
      },
    );
    channel.subscribe();
    return channel;
  }

  /// Campos internos de compra (mayorista ↔ B2B). El aliado no los recibe.
  static const _trProveedorDocFields = '''
    reserva_propuesta_id,
    reserva_propuesta_estado,
    reserva_propuesta_vence_at,
    reserva_propuesta_respondida_at,
    reserva_propuesta_rechazo_nota,
    proveedor_factura_storage_path,
    proveedor_factura_file_name,
    proveedor_factura_submitted_at,
    proveedor_factura_uploaded_by,
    proveedor_factura_uploaded_by_role,
    proveedor_factura_revisada_at,
    proveedor_factura_revisada_por,
    proveedor_pago_condicion,
    proveedor_pago_condicion_nota,
    proveedor_pago_condicion_at,
    proveedor_pago_condicion_por,
    proveedor_pago_hito,
    proveedor_pago_hito_fecha,
    proveedor_pago_confirmado_at,
    proveedor_pago_confirmado_por,
    proveedor_pago_confirmado_nota,
    proveedor_pago_referencia,
    proveedor_pago_comprobante_storage_path,
    proveedor_pago_comprobante_file_name,
    proveedor_pago_submission_id,
    proveedor_pago_revision_estado,
    proveedor_pago_revision_at,
    proveedor_pago_revision_por,
    proveedor_pago_revision_nota,
    proveedor_pago_comprobante_prev_storage_path,
    proveedor_pago_comprobante_prev_file_name,''';

  static String _trSelectMotoconecta({
    bool includeBuyerAccess = false,
    bool includeProveedorDocs = true,
    bool includeAliadoDocsAndDelivery = true,
  }) =>
      '''
    id,
    aliado_id,
    importador_id,
    product_id,
    products ( name, sku, discount_rules, image_urls ),
    status,
    cantidad,
    precio_total_usd,
    precio_base_aliado_total,
    precio_unitario_proveedor,
    precio_unitario_aliado,
    metodo_pago_moneda,
    tasa_bcv_aplicada,
    tasa_bcv_recalc_at,
    total_ref,
    total_bs,
    commission_rate_snapshot,
    comision_devengada_usd,
    comision_devengada_at,
    commission_settlement_id,
    qty_adjustment_status,
    qty_adjustment_proposal_id,
    proposal_catalog_summary,
    qty_adjustment_offered,
    qty_adjustment_note,
    qty_adjustment_solicitada_snapshot,
    ${includeProveedorDocs ? 'factura_url,' : ''}
    ${includeProveedorDocs ? _trProveedorDocFields : ''}
    ${includeAliadoDocsAndDelivery ? _trAliadoDocsAndDeliveryFields : ''}
    tiempo_estimado_envio,
    checkout_group_id,
    original_checkout_group_id,
    discount_rules,
    confirmado_por,
    promo_campaign_id,
    promo_campaign:promo_campaigns ( display_title, internal_title, campaign_type ),
    importador_cancelacion_motivo,
    cancelado_por_aliado,
    aliado_cancelacion_motivo,
    aliado_experience_stars,
    aliado_experience_comment,
    aliado_experience_submitted_at,
    transit_eta_days,
    transit_eta_hours,
    transit_eta_set_at,
    at_aprobado_admin,
    at_rechazado,
    at_en_preparacion,
    at_pedido_listo,
    at_en_transito,
    at_entregado,
    postventa_devolucion_at,
    postventa_queja_at,
    postventa_resolucion,
    postventa_credito_monto,
    credito_aplicado_monto,
    importer_carrier_id,
    importer_carrier_driver_id,
    carrier_eta_hours_snapshot,
    carrier_distance_km_snapshot,
    carrier_fee_usd_snapshot,
    carrier_flete_pago_modo_snapshot,
    carrier_selected_at,
    carrier_company_name_snapshot,
    carrier_accepted_pago_metodos_snapshot,
    carrier_pago_instrucciones_snapshot,
    carrier_decision,
    carrier_decision_at,
    shipping_included,
    shipping_cost_usd,
    shipping_cost_bs,
    pickup_location_mode,
    pickup_confirmed_at,
    pickup_label,
    pickup_estado,
    pickup_ciudad,
    pickup_direccion,
    pickup_latitude,
    pickup_longitude,
    pickup_maps_url,
    pickup_location_id,
    pickup_carrier_id,
    reserva_confirmada_at,
    reserva_vence_at,
    reserva_confirmada_por,
    reserva_nota,
    cotizacion_vigencia_nota,
    transporte_asignacion_nota,
    transporte_asignacion_at,
    transporte_asignacion_por,
    entrega_fallida_at,
    entrega_fallida_nota,
    entrega_fallida_por,
    incidencia_entrega_fallida_abierta,
    incidencia_sin_cobro_abierta,
    flete_factura_storage_path,
    flete_factura_file_name,
    flete_factura_submitted_at,
    flete_pago_metodo,
    created_at,
    updated_at,
    aliado_entrepreneur_badge,
    ${includeAliadoDocsAndDelivery ? 'aliado:profiles!transaction_requests_aliado_id_fkey ( business_name, estado, ciudad, logo_storage_path, kyc_status, catalog_verified_at${includeBuyerAccess ? ', account_access_status, deactivated_at' : ''} ),' : ''}
    importer_carrier:importer_carriers!transaction_requests_importer_carrier_id_fkey ( company_name, contact_phone, flete_pago_modo, accepted_pago_metodos, pago_metodo_instrucciones ),
    importador:profiles!transaction_requests_importador_id_fkey ( business_name, estado, ciudad, logo_storage_path, kyc_status, catalog_verified_at, catalog_publish_as_platform, source_supplier_segmentation, accepted_pago_metodos, pago_solo_divisas )
  ''';

  static void _mergeProfileContactIntoEmbed(
    Map<String, dynamic> row,
    String embedKey,
    Map<String, dynamic>? contact,
  ) {
    if (contact == null) return;
    final existing = row[embedKey];
    final map = existing is Map
        ? Map<String, dynamic>.from(existing)
        : <String, dynamic>{};
    for (final key in const [
      'rif',
      'phone',
      'direccion',
      'fiscal_maps_url',
      'latitude',
      'longitude',
      'pago_metodo_instrucciones',
      'legal_contact_name',
      'legal_contact_email',
      'legal_contact_phone',
      'cedula',
    ]) {
      if (contact.containsKey(key)) map[key] = contact[key];
    }
    row[embedKey] = map;
  }

  /// Completa RIF/teléfono/dirección vía RPC (no van en SELECT directo de profiles).
  static Future<List<Map<String, dynamic>>> _enrichOrderRowsWithContacts(
    List<dynamic> raw, {
    bool includeAliadoContact = true,
    bool includeImportadorContact = true,
  }) async {
    final rows = raw
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList(growable: false);
    final ids = <String>{};
    for (final row in rows) {
      if (includeAliadoContact) {
        final a = row['aliado_id']?.toString().trim();
        if (a != null && a.isNotEmpty) ids.add(a);
      }
      if (includeImportadorContact) {
        final i = row['importador_id']?.toString().trim();
        if (i != null && i.isNotEmpty) ids.add(i);
      }
    }
    if (ids.isEmpty) return rows;
    final contacts = await ProfileService.fetchProfilesContact(ids);
    for (final row in rows) {
      if (includeAliadoContact) {
        final a = row['aliado_id']?.toString().trim();
        if (a != null) _mergeProfileContactIntoEmbed(row, 'aliado', contacts[a]);
      }
      if (includeImportadorContact) {
        final i = row['importador_id']?.toString().trim();
        if (i != null) {
          _mergeProfileContactIntoEmbed(row, 'importador', contacts[i]);
        }
      }
    }
    return rows;
  }

  static Future<T> _withOrderContacts<T>(
    T result, {
    bool includeAliadoContact = true,
    bool includeImportadorContact = true,
  }) async {
    if (result is List) {
      final enriched = await _enrichOrderRowsWithContacts(
        result,
        includeAliadoContact: includeAliadoContact,
        includeImportadorContact: includeImportadorContact,
      );
      return enriched as T;
    }
    if (result is Map) {
      final enriched = await _enrichOrderRowsWithContacts(
        [result],
        includeAliadoContact: includeAliadoContact,
        includeImportadorContact: includeImportadorContact,
      );
      return enriched.first as T;
    }
    return result;
  }

  // Keep order reads available while an environment catches up with phase 2.
  static Future<T> _readOrders<T>(
    Future<T> Function(String fields) query, {
    bool includeBuyerAccess = false,
    bool includeProveedorDocs = true,
    bool includeAliadoDocsAndDelivery = true,
    bool includeAliadoContact = true,
    bool includeImportadorContact = true,
  }) async {
    var fields = _trSelectMotoconecta(
      includeBuyerAccess: includeBuyerAccess,
      includeProveedorDocs: includeProveedorDocs,
      includeAliadoDocsAndDelivery: includeAliadoDocsAndDelivery,
    );
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        return await _withOrderContacts(
          await query(fields),
          includeAliadoContact: includeAliadoContact,
          includeImportadorContact: includeImportadorContact,
        );
      } on PostgrestException catch (error) {
        var code = error.code;
        var message = error.message;
        // postgrest 2.x can wrap a maybeSingle schema error as HTTP 400.
        // Recover only the explicit server code; other failures still surface.
        if (code == '400') {
          try {
            final payload = jsonDecode(message);
            if (payload is Map && payload['code'] == '42703') {
              code = '42703';
              message = payload['message'] as String? ?? message;
            }
          } on FormatException {/* Not a wrapped PostgREST error. */}
        }
        if (code != '42703') rethrow;
        if (message.contains('proposal_catalog_summary')) {
          fields = fields.replaceFirst('proposal_catalog_summary,', '');
        } else if (message.contains('qty_adjustment_proposal_id')) {
          fields = fields.replaceFirst('qty_adjustment_proposal_id,', '');
        } else if (message.contains('pago_declaracion')) {
          fields = fields.replaceFirst('pago_declaracion,', '');
        } else if (message
            .contains('transaction_requests.aliado_entrepreneur_badge')) {
          fields = fields.replaceFirst('aliado_entrepreneur_badge,', '');
        } else if ([
          'customer_delivery_mode',
          'customer_pickup_location_id',
          'customer_delivery_snapshot'
        ].any(message.contains)) {
          fields = fields
              .replaceFirst('customer_delivery_mode,', '')
              .replaceFirst('customer_pickup_location_id,', '')
              .replaceFirst('customer_delivery_snapshot,', '');
        } else if ([
          'reserva_propuesta_id',
          'reserva_propuesta_estado',
          'reserva_propuesta_vence_at',
          'reserva_propuesta_respondida_at',
          'reserva_propuesta_rechazo_nota',
          'proveedor_factura_uploaded_by',
          'proveedor_factura_uploaded_by_role',
          'proveedor_factura_revisada_at',
          'proveedor_factura_revisada_por',
          'proveedor_pago_submission_id',
        ].any(message.contains)) {
          fields = fields
              .replaceFirst('reserva_propuesta_id,', '')
              .replaceFirst('reserva_propuesta_estado,', '')
              .replaceFirst('reserva_propuesta_vence_at,', '')
              .replaceFirst('reserva_propuesta_respondida_at,', '')
              .replaceFirst('reserva_propuesta_rechazo_nota,', '')
              .replaceFirst('proveedor_factura_uploaded_by,', '')
              .replaceFirst('proveedor_factura_uploaded_by_role,', '')
              .replaceFirst('proveedor_factura_revisada_at,', '')
              .replaceFirst('proveedor_factura_revisada_por,', '')
              .replaceFirst('proveedor_pago_submission_id,', '');
        } else {
          rethrow;
        }
      }
    }
    return _withOrderContacts(
      await query(fields),
      includeAliadoContact: includeAliadoContact,
      includeImportadorContact: includeImportadorContact,
    );
  }

  /// Solicitudes del aliado autenticado (todas).
  static Future<List<TransactionRequestModel>>
      fetchMyTransactionRequests() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return [];

    final response = await _readOrders(
      (fields) => SupabaseAccess.client
          .from('transaction_requests')
          .select(fields)
          .eq('aliado_id', uid)
          .order('created_at', ascending: false),
      includeProveedorDocs: false,
      includeImportadorContact: false,
    );

    final list = response as List<dynamic>;
    return list.map((row) {
      final map = Map<String, dynamic>.from(row as Map);
      _stripUnreleasedFacturaB2bIfViewerIsAliado(map);
      return TransactionRequestModel.fromJson(map);
    }).toList();
  }

  /// Aliado: pedidos en curso y cerrados (pestaña Pedidos).
  static Future<List<TransactionRequestModel>>
      fetchMyPedidosActivosYCerradosForAliado() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return [];

    final response = await _readOrders(
      (fields) => SupabaseAccess.client
          .from('transaction_requests')
          .select(fields)
          .eq('aliado_id', uid)
          .inFilter(
            'status',
            TransactionRequestStatus.motoconectaAliadoPedidosActivosYCerrados,
          )
          .order('updated_at', ascending: false),
      includeProveedorDocs: false,
      includeImportadorContact: false,
    );

    final list = response as List<dynamic>;
    return list.map((row) {
      final map = Map<String, dynamic>.from(row as Map);
      _stripUnreleasedFacturaB2bIfViewerIsAliado(map);
      return TransactionRequestModel.fromJson(map);
    }).toList();
  }

  /// No aplica en MotoConecta (no hay pestaña «Validados» broker).
  static Future<List<TransactionRequestModel>>
      fetchValidatedTransactionRequestsForImporter() async {
    return [];
  }

  /// Pedidos del importador en fases activas (sin uso directo en UI MotoConecta; ver unificado).
  static Future<List<TransactionRequestModel>>
      fetchActiveTransactionRequestsForImporter() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return [];

    final response = await _readOrders(
      (fields) => SupabaseAccess.client
          .from('transaction_requests')
          .select(fields)
          .eq('importador_id', uid)
          .inFilter(
            'status',
            TransactionRequestStatus.motoconectaAdminOperationalActive,
          )
          .order('updated_at', ascending: false),
      includeAliadoDocsAndDelivery: false,
      includeAliadoContact: false,
    );
    final list = response as List<dynamic>;
    return list.map((row) {
      final map = Map<String, dynamic>.from(row as Map);
      _sanitizeRowForCurrentViewer(map);
      return TransactionRequestModel.fromJson(map);
    }).toList();
  }

  /// Importador: sin `sub_orders` en MotoConecta.
  static Future<List<TransactionRequestModel>>
      fetchSubOrderSlicesForImporterUnified() async {
    return [];
  }

  /// Importador: pedidos simples (vista unificada con histórico).
  static Future<List<TransactionRequestModel>>
      fetchUnifiedTransactionRequestsForImporter({int? limit}) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return [];

    final response = await _readOrders(
      (fields) {
        final query = SupabaseAccess.client
            .from('transaction_requests')
            .select(fields)
            .eq('importador_id', uid)
            .inFilter(
              'status',
              TransactionRequestStatus.motoconectaImporterOrdersUnifiedStatuses,
            )
            .order('updated_at', ascending: false);
        return limit == null ? query : query.limit(limit);
      },
      includeAliadoDocsAndDelivery: false,
      includeAliadoContact: false,
    );
    final list = response as List<dynamic>;
    return list.map((row) {
      final map = Map<String, dynamic>.from(row as Map);
      _sanitizeRowForCurrentViewer(map);
      return TransactionRequestModel.fromJson(map);
    }).toList();
  }

  /// No aplica en MotoConecta (sin estado «validado broker» por producto).
  static Future<List<TransactionRequestModel>>
      fetchValidatedTransactionRequestsForProduct(String productId) async {
    return [];
  }

  /// Bandeja admin: todas las solicitudes.
  static Future<List<TransactionRequestModel>>
      fetchTransactionRequestsForAdmin() async {
    final response = await _readOrders((fields) => SupabaseAccess.client
        .from('transaction_requests')
        .select(fields)
        .order('created_at', ascending: false));

    final list = response as List<dynamic>;
    return list
        .map((row) => TransactionRequestModel.fromJson(
            Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  /// Pedidos en curso (pestaña Pedidos activos — admin).
  static Future<List<TransactionRequestModel>>
      fetchActiveTransactionRequestsForAdmin() async {
    final response = await _readOrders(
        (fields) => SupabaseAccess.client
            .from('transaction_requests')
            .select(fields)
            .inFilter(
              'status',
              TransactionRequestStatus.motoconectaAdminOperationalActive,
            )
            .order('updated_at', ascending: false),
        includeBuyerAccess: true);

    final list = response as List<dynamic>;
    return list
        .map((row) => TransactionRequestModel.fromJson(
            Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  static Future<int> countOrderBadge(String scope) async {
    final count = await SupabaseAccess.client.rpc(
      'count_order_badge',
      params: {'p_scope': scope},
    );
    return (count as num).toInt();
  }

  static Future<int> countActiveTransactionRequestsForAdmin() =>
      countOrderBadge('admin_active');

  static Future<int> countPendingConfirmationOrdersForAdmin() =>
      countOrderBadge('admin_pending');

  /// Pedidos cerrados: entregados o rechazados (admin).
  static Future<List<TransactionRequestModel>>
      fetchClosedTransactionRequestsForAdmin() async {
    final response = await _readOrders(
        (fields) => SupabaseAccess.client
            .from('transaction_requests')
            .select(fields)
            .inFilter('status', TransactionRequestStatus.adminClosedOrders)
            .order('updated_at', ascending: false),
        includeBuyerAccess: true);

    final list = response as List<dynamic>;
    return list
        .map((row) => TransactionRequestModel.fromJson(
            Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  /// Admin: en curso + cerrados (una sola consulta para la bandeja unificada).
  static Future<List<TransactionRequestModel>>
      fetchUnifiedTransactionRequestsForAdmin() async {
    final response = await _readOrders(
        (fields) => SupabaseAccess.client
            .from('transaction_requests')
            .select(fields)
            .inFilter(
                'status', TransactionRequestStatus.adminBandejaUnifiedStatuses)
            .order('updated_at', ascending: false),
        includeBuyerAccess: true);

    final list = response as List<dynamic>;
    return list
        .map((row) => TransactionRequestModel.fromJson(
            Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  /// Reportes admin: encomiendas en un rango de fechas (`created_at`), con filtros opcionales en servidor.
  static Future<List<TransactionRequestModel>>
      fetchTransactionRequestsForAdminReport({
    required DateTime createdFromLocal,
    required DateTime createdToLocal,
    List<String>? statuses,
    String? ownerId,
    int limit = 2500,
  }) async {
    final fromUtc = DateTime(
      createdFromLocal.year,
      createdFromLocal.month,
      createdFromLocal.day,
    ).toUtc();
    final endExclusiveUtc = DateTime(
      createdToLocal.year,
      createdToLocal.month,
      createdToLocal.day + 1,
    ).toUtc();

    final owner = ownerId?.trim();
    final response = await _readOrders((fields) {
      var query = SupabaseAccess.client
          .from('transaction_requests')
          .select(fields)
          .gte('created_at', fromUtc.toIso8601String())
          .lt('created_at', endExclusiveUtc.toIso8601String());

      if (statuses != null && statuses.isNotEmpty) {
        query = query.inFilter('status', statuses);
      }
      if (owner != null && owner.isNotEmpty) {
        query = query.eq('importador_id', owner);
      }

      return query.order('created_at', ascending: false).limit(limit);
    });
    return response.map(TransactionRequestModel.fromJson).toList();
  }

  /// Perfiles aliado e importador (mayorista) para cola de verificación admin.
  /// Incluye datos del vendedor externo si el usuario llegó referido.
  static Future<int> fetchOpenTransactionRequestCountForCurrentAliado() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return 0;

    const exposure =
        TransactionRequestStatus.motoconectaAliadoCreditExposureStatuses;

    final response = await SupabaseAccess.client
        .from('transaction_requests')
        .select('id')
        .eq('aliado_id', uid)
        .inFilter('status', exposure);

    return (response as List<dynamic>).length;
  }

  static Future<void> insertTransactionRequest({
    required String productId,
    required String ownerId,
    required int cantidad,
    required double precioUnitarioProveedor,
    bool destinoEntregaUsaPerfil = true,
    String? destinoEntregaTexto,
    String? destinoEntregaMapsUrl,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    if (!destinoEntregaUsaPerfil) {
      final m = destinoEntregaMapsUrl?.trim() ?? '';
      final u = Uri.tryParse(m);
      if (m.isEmpty ||
          u == null ||
          !u.hasScheme ||
          (u.scheme != 'http' && u.scheme != 'https')) {
        throw ProfileLocationException(
          'Cuando el destino no es el de su perfil, indique un enlace válido de Google Maps '
          '(http o https) además de la dirección.',
        );
      }
    }

    final profile = await ProfileService.fetchMyProfile();
    final role = profile?.role?.trim().toLowerCase();
    if (role != 'aliado') {
      throw StateError(
          'Solo las tiendas minoristas pueden crear solicitudes de pedido.');
    }
    if (profile == null) {
      throw StateError('No se encontró el perfil de la tienda minorista.');
    }
    if (profile.pedidosSuspendidosMorosidad) {
      throw PedidosSuspendidosMorosidadException(
        'B2B Conecta suspendió temporalmente la creación de nuevos pedidos en su cuenta por morosidad. '
        'Complete o regularice los pagos pendientes de pedidos ya entregados; cuando B2B Conecta confirme '
        'y reactive su cuenta, podrá volver a solicitar repuestos.',
      );
    }
    if (!profile.hasRegisteredLocation) {
      throw ProfileLocationException(
        'Registre estado, ciudad y dirección fiscal en Mi perfil para poder solicitar pedidos.',
      );
    }
    if (!profile.hasFiscalMapsShareLink) {
      throw ProfileLocationException(
        'Registre en Mi perfil el enlace «Compartir» de Google Maps de su domicilio fiscal '
        '(URL http o https) para solicitar pedidos con precisión de ruta.',
      );
    }

    // Misma regla en toda la vida del aliado: RIF + domicilio (ya validado arriba); solo
    // documentación explícitamente rechazada bloquea pedidos al contado. KYC completo no es
    // requisito para generar pedidos.
    final rif = profile.rif?.trim();
    if (rif == null || rif.isEmpty) {
      throw KycVerificationException(
        'Registre su RIF comercial en Mi perfil para solicitar pedidos.',
      );
    }
    final ks = profile.kycStatus?.trim();
    if (ks == KycStatus.rechazado) {
      throw KycVerificationException(
        'Su documentación fue rechazada. Actualice los datos en su perfil antes de solicitar pedidos.',
      );
    }

    final unitAliado =
        PaymentsService.calculateAliadoUnitPrice(precioUnitarioProveedor);
    final total = unitAliado * cantidad;

    final prodRes = await SupabaseAccess.client
        .from('products')
        .select('stock, min_order_qty')
        .eq('id', productId)
        .eq('owner_id', ownerId)
        .maybeSingle();
    if (prodRes == null) {
      throw StateError('No se encontró el producto para este importador.');
    }
    final prodMap = Map<String, dynamic>.from(prodRes);
    final stockRaw = prodMap['stock'];
    final stock =
        stockRaw is int ? stockRaw : int.tryParse(stockRaw.toString()) ?? 0;
    if (cantidad > stock) {
      throw StockInsufficientException(
        'Stock insuficiente: hay $stock unidad(es) disponible(s). '
        'Reduzca la cantidad o intente más tarde cuando el importador reponga inventario.',
      );
    }
    final minRaw = prodMap['min_order_qty'];
    final minParsed =
        minRaw is int ? minRaw : int.tryParse(minRaw?.toString() ?? '');
    final minEffective = ProductMinOrderQty.resolve(minParsed);
    if (cantidad < minEffective) {
      throw StockInsufficientException(
        'Cantidad mínima de pedido: $minEffective unidad(es).',
      );
    }

    final otroDestinoTexto = destinoEntregaTexto?.trim();
    if (!destinoEntregaUsaPerfil &&
        (otroDestinoTexto == null || otroDestinoTexto.isEmpty)) {
      throw ArgumentError(
        'Indique la dirección de entrega cuando el destino no es el del perfil.',
      );
    }

    try {
      await SupabaseAccess.client.from('transaction_requests').insert({
        'aliado_id': uid,
        'importador_id': ownerId,
        'product_id': productId,
        'status': TransactionRequestStatus.pendiente,
        'cantidad': cantidad,
        'precio_total_usd': total,
      });
      await SupabaseAccess.client
          .from('products')
          .update({
            'stock': stock - cantidad,
          })
          .eq('id', productId)
          .eq('owner_id', ownerId);
    } on PostgrestException catch (e) {
      final m = e.message.toLowerCase();
      if (m.contains('stock insuficiente')) {
        throw StockInsufficientException(e.message);
      }
      rethrow;
    }
  }

  /// Confirma carrito multi-importador (una fila `transaction_requests` por importador + snapshot BCV).
  static Future<String> checkoutMultiImportadorCart({
    required List<Map<String, dynamic>> lines,
    String moneda = 'BOLIVARES',
    bool destinoEntregaUsaPerfil = true,
    String? destinoEntregaTexto,
    String? destinoEntregaMapsUrl,
    Map<String, String> promoByImportador = const {},
    Map<String, Map<String, String?>> carriersByImportador = const {},
    Map<String, bool> applyCreditByImportador = const {},
    Map<String, String> currencyByImportador = const {},
    String? requestId,
    String? savedAddressId,
    Map<String, Map<String, String>> deliveryByImportador = const {},
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    final profile = await ProfileService.fetchMyProfile();
    if (profile == null || profile.role?.trim().toLowerCase() != 'aliado') {
      throw StateError(
          'Solo las tiendas minoristas pueden confirmar el carrito.');
    }
    if (destinoEntregaUsaPerfil) {
      if (!profile.hasFiscalMapsShareLink) {
        throw ProfileLocationException(
          'Registre en Mi perfil el enlace «Compartir» de Google Maps de su domicilio fiscal.',
        );
      }
    } else {
      final m = destinoEntregaMapsUrl?.trim() ?? '';
      final u = Uri.tryParse(m);
      if (m.isEmpty ||
          u == null ||
          !u.hasScheme ||
          (u.scheme != 'http' && u.scheme != 'https')) {
        throw ProfileLocationException(
          'Indique un enlace válido de Google Maps (http o https) para la entrega alterna.',
        );
      }
    }

    final carrierPayload = <String, dynamic>{};
    for (final entry in carriersByImportador.entries) {
      final imp = entry.key.trim();
      if (imp.isEmpty) continue;
      carrierPayload[imp] = {
        'carrier_id': entry.value['carrier_id'],
        if (entry.value['driver_id'] != null &&
            entry.value['driver_id']!.trim().isNotEmpty)
          'driver_id': entry.value['driver_id'],
      };
    }

    final currencies = currencyByImportador
        .map((key, value) => MapEntry(key.trim(), value.trim().toUpperCase()));
    if (currencies.values
        .any((value) => !['DIVISAS', 'BOLIVARES'].contains(value))) {
      throw ArgumentError('Moneda de pago inválida.');
    }
    final hasCombo = lines.any((line) => line['combo_campaign_id'] != null);
    if (hasCombo && requestId == null) {
      throw ArgumentError('Falta la referencia para confirmar el combo.');
    }
    final mixed = currencies.values.toSet().length > 1;
    final res = await SupabaseAccess.client.rpc(
      hasCombo
          ? 'aliado_checkout_confirmar_combo_v1'
          : requestId != null
              ? 'aliado_checkout_confirmar_v2'
              : mixed
                  ? 'aliado_checkout_proveedores_v1'
                  : 'aliado_checkout_multi_importador_moneda',
      params: <String, dynamic>{
        if (requestId == null)
          'p_moneda': currencies.isNotEmpty && !mixed
              ? currencies.values.first
              : moneda,
        if (mixed || requestId != null) 'p_moneda_by_importador': currencies,
        if (requestId != null) ...{
          'p_request_id': requestId,
          'p_saved_address_id': savedAddressId,
          'p_delivery_by_importador': deliveryByImportador,
        },
        'p_lines': lines,
        'p_destino_entrega_usa_perfil': destinoEntregaUsaPerfil,
        'p_destino_entrega_texto': destinoEntregaTexto,
        'p_destino_entrega_maps_url': destinoEntregaMapsUrl,
        'p_promo_by_importador': promoByImportador,
        'p_carriers_by_importador': carrierPayload,
        'p_apply_credit_by_importador': applyCreditByImportador,
      },
    );
    return res?.toString() ?? '';
  }

  /// Congela moneda, tasa BCV y totales del grupo recién creado.
  /// `p_moneda` es `DIVISAS` o `BOLIVARES`. El total en Bs sale del REF de cada línea.
  static Future<void> freezeCheckoutMoneda({
    required String checkoutGroupId,
    required String moneda,
  }) async {
    final group = checkoutGroupId.trim();
    if (group.isEmpty) {
      throw StateError('El pedido no devolvió un identificador.');
    }
    await SupabaseAccess.client.rpc(
      'aliado_freeze_checkout_moneda',
      params: <String, dynamic>{
        'p_checkout_group_id': group,
        'p_moneda': moneda,
      },
    );
  }

  static Future<void> adminUpdateTransactionRequest({
    required String id,
    required String status,
    String? notasAdmin,
  }) async {
    final payload = <String, dynamic>{
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final n = notasAdmin?.trim();
    if (n != null && n.isNotEmpty) {
      payload['notas_admin'] = n;
    }
    await SupabaseAccess.client
        .from('transaction_requests')
        .update(payload)
        .eq('id', id);
  }

  static Future<void> importerSubmitMotoconectaProveedorFactura({
    required String transactionRequestId,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    final row = await SupabaseAccess.client
        .from('transaction_requests')
        .select('importador_id, status, proveedor_factura_storage_path')
        .eq('id', transactionRequestId)
        .maybeSingle();

    if (row == null) {
      throw StateError('Pedido no encontrado.');
    }
    final m = Map<String, dynamic>.from(row);
    if (m['importador_id']?.toString() != uid) {
      throw StateError('No autorizado a adjuntar factura en este pedido.');
    }
    final st = m['status']?.toString();
    if (st != TransactionRequestStatus.pendiente &&
        st != TransactionRequestStatus.enPreparacion &&
        st != TransactionRequestStatus.pedidoListo) {
      throw StateError(
        'Solo puede adjuntar o actualizar la factura mientras el pedido está pendiente, '
        'en preparación o listo para despacho (antes de marcar en tránsito).',
      );
    }

    final reservaRow = await SupabaseAccess.client
        .from('transaction_requests')
        .select(
          'reserva_propuesta_id, reserva_propuesta_estado, '
          'reserva_confirmada_at, reserva_vence_at, '
          'proveedor_pago_confirmado_at, proveedor_pago_revision_estado',
        )
        .eq('id', transactionRequestId)
        .maybeSingle();
    if (reservaRow != null) {
      await _assertReservaVigenteParaFactura([
        Map<String, dynamic>.from(reservaRow),
      ]);
    }

    final ext = SupabaseAccess.profileDocExtension(fileName);
    if (!SupabaseAccess.isAllowedProfileDocExtension(ext)) {
      throw ArgumentError('Formato no permitido. Use PDF, JPG o PNG.');
    }

    var safeBase = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_').trim();
    if (safeBase.isEmpty) {
      safeBase = 'factura.$ext';
    }

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final path = '$transactionRequestId/${stamp}_$safeBase';
    final oldPath = m['proveedor_factura_storage_path']?.toString().trim();

    final contentType = SupabaseAccess.mimeForProfileDocExtension(ext);
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.orderInvoicesBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: true,
          ),
        );

    try {
      final res = await SupabaseAccess.client.rpc(
        'importer_submit_proveedor_factura_grupo',
        params: <String, dynamic>{
          'p_request_id': transactionRequestId,
          'p_storage_path': path,
          'p_file_name': fileName.trim(),
        },
      );
      final toRemove = <String>{
        if (oldPath != null && oldPath.isNotEmpty) oldPath,
      };
      if (res is Map && res['old_paths'] is List) {
        for (final op in (res['old_paths'] as List)) {
          final s = op?.toString().trim();
          if (s != null && s.isNotEmpty) toRemove.add(s);
        }
      }
      for (final op in toRemove) {
        if (op == path) continue;
        try {
          await SupabaseAccess.client.storage
              .from(SupabaseAccess.orderInvoicesBucket)
              .remove([op]);
        } catch (_) {}
      }
    } catch (_) {
      try {
        await SupabaseAccess.client.storage
            .from(SupabaseAccess.orderInvoicesBucket)
            .remove([path]);
      } catch (_) {}
      rethrow;
    }
  }

  /// Valida el estado persistido de la reserva (y su propuesta en
  /// `order_reservation_proposals`) para todas las líneas activas que recibirán
  /// la factura del importador. Comparte la misma regla que el chat y la ficha.
  static Future<void> _assertReservaVigenteParaFactura(
    List<Map<String, dynamic>> rows,
  ) async {
    final now = DateTime.now().toUtc();
    final proposalIds = <String>{};

    for (final rm in rows) {
      // Solo bloquear cuando el proveedor ya confirmó recepción del pago ('recibido').
      // Si el proveedor rechazó el comprobante B2B ('rechazado'), puede corregir/reemplazar
      // su factura aunque `proveedor_pago_confirmado_at` conserve la marca del envío previo.
      final revEstado = rm['proveedor_pago_revision_estado']
              ?.toString()
              .trim()
              .toLowerCase() ??
          '';
      if (revEstado == 'recibido') {
        throw StateError('Pago confirmado · factura bloqueada en solo lectura.');
      }

      final propuesta =
          rm['reserva_propuesta_estado']?.toString().trim().toLowerCase();
      final venceRaw = rm['reserva_vence_at']?.toString();
      final vence =
          venceRaw == null ? null : DateTime.tryParse(venceRaw)?.toUtc();
      final vencida = vence != null && vence.isBefore(now);
      final aceptada = propuesta == 'aceptada' && !vencida;
      final legacyVigente = (propuesta == null || propuesta.isEmpty) &&
          (rm['reserva_confirmada_at'] != null || vence != null) &&
          !vencida;

      if (!aceptada && !legacyVigente) {
        if (propuesta == 'pendiente') {
          throw StateError(
            'Acepte la reserva propuesta por Administración antes de adjuntar la factura.',
          );
        }
        if (propuesta == 'rechazada') {
          throw StateError(
            'Reserva rechazada. Espere una nueva propuesta de Administración.',
          );
        }
        if (vencida) {
          throw StateError(
            'La reserva está vencida. Reconfirme disponibilidad con Administración.',
          );
        }
        throw StateError(
          'Espere a que Administración proponga y se acepte la reserva.',
        );
      }

      final pid = rm['reserva_propuesta_id']?.toString().trim();
      if (pid != null && pid.isNotEmpty) {
        proposalIds.add(pid);
      }
    }

    if (proposalIds.isEmpty) return;

    final propRows = await SupabaseAccess.client
        .from('order_reservation_proposals')
        .select('id, status, expires_at')
        .inFilter('id', proposalIds.toList());

    final propById = <String, Map<String, dynamic>>{};
    for (final raw in (propRows as List<dynamic>)) {
      if (raw is Map) {
        final m = Map<String, dynamic>.from(raw);
        final id = m['id']?.toString().trim();
        if (id != null && id.isNotEmpty) propById[id] = m;
      }
    }

    for (final pid in proposalIds) {
      final prop = propById[pid];
      if (prop == null) {
        throw StateError(
          'Espere a que Administración proponga y se acepte la reserva.',
        );
      }
      final st = prop['status']?.toString().trim().toLowerCase();
      final expRaw = prop['expires_at']?.toString();
      final exp = expRaw == null ? null : DateTime.tryParse(expRaw)?.toUtc();
      if (st == 'superseded') {
        throw StateError(
          'La reserva anterior quedó reemplazada tras el ajuste. Espere una nueva propuesta de Administración.',
        );
      }
      if (st == 'pendiente') {
        throw StateError(
          'Acepte la reserva propuesta por Administración antes de adjuntar la factura.',
        );
      }
      if (st == 'rechazada') {
        throw StateError(
          'Reserva rechazada. Espere una nueva propuesta de Administración.',
        );
      }
      if (st != 'aceptada') {
        throw StateError(
          'Espere a que Administración proponga y se acepte la reserva.',
        );
      }
      if (exp != null && exp.isBefore(now)) {
        throw StateError(
          'La reserva está vencida. Reconfirme disponibilidad con Administración.',
        );
      }
    }
  }

  /// Mismo archivo de factura del proveedor para todas las líneas del carrito (mismo importador).
  static Future<void> importerSubmitMotoconectaProveedorFacturaBundle({
    required List<String> transactionRequestIds,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    final ids = transactionRequestIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) {
      throw ArgumentError('Debe indicar al menos un pedido.');
    }
    if (ids.length == 1) {
      await importerSubmitMotoconectaProveedorFactura(
        transactionRequestId: ids.single,
        bytes: bytes,
        fileName: fileName,
      );
      return;
    }

    final rows = await SupabaseAccess.client
        .from('transaction_requests')
        .select(
          'id, importador_id, status, proveedor_factura_storage_path, '
          'checkout_group_id, reserva_propuesta_id, reserva_propuesta_estado, '
          'reserva_confirmada_at, reserva_vence_at, '
          'proveedor_pago_confirmado_at, proveedor_pago_revision_estado',
        )
        .inFilter('id', ids);

    final list = rows as List<dynamic>;
    if (list.length != ids.length) {
      throw StateError(
        'No se encontraron todas las líneas del carrito; actualice la lista.',
      );
    }

    final parsed = list
        .map((e) {
          if (e is! Map) return null;
          return Map<String, dynamic>.from(e);
        })
        .whereType<Map<String, dynamic>>()
        .toList();

    String? checkoutGroupId;
    for (final m in parsed) {
      if (m['importador_id']?.toString() != uid) {
        throw StateError('No autorizado: las líneas deben ser de su almacén.');
      }
      final st = m['status']?.toString();
      if (st != TransactionRequestStatus.pendiente &&
          st != TransactionRequestStatus.enPreparacion &&
          st != TransactionRequestStatus.pedidoListo) {
        throw StateError(
          'Solo puede adjuntar la factura mientras todas las líneas están pendientes, '
          'en preparación o listas para despacho.',
        );
      }
      final cg = m['checkout_group_id']?.toString().trim();
      if (cg == null || cg.isEmpty) {
        throw StateError(
          'Las líneas del carrito no comparten checkout; use adjuntar por pedido.',
        );
      }
      checkoutGroupId ??= cg;
      if (checkoutGroupId != cg) {
        throw StateError(
            'Las líneas no pertenecen al mismo carrito (checkout).');
      }
    }

    await _assertReservaVigenteParaFactura(parsed);

    final ext = SupabaseAccess.profileDocExtension(fileName);
    if (!SupabaseAccess.isAllowedProfileDocExtension(ext)) {
      throw ArgumentError('Formato no permitido. Use PDF, JPG o PNG.');
    }

    var safeBase = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_').trim();
    if (safeBase.isEmpty) {
      safeBase = 'factura.$ext';
    }

    final stamp = DateTime.now().microsecondsSinceEpoch;
    // Ruta bajo id de línea ancla: políticas Storage exigen folder = transaction_requests.id
    final anchorId = parsed.first['id']!.toString();
    final path = '$anchorId/${stamp}_$safeBase';

    final oldPaths = <String>{};
    for (final m in parsed) {
      final op = m['proveedor_factura_storage_path']?.toString().trim();
      if (op != null && op.isNotEmpty) {
        oldPaths.add(op);
      }
    }

    final contentType = SupabaseAccess.mimeForProfileDocExtension(ext);
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.orderInvoicesBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: true,
          ),
        );

    try {
      final res = await SupabaseAccess.client.rpc(
        'importer_submit_proveedor_factura_grupo',
        params: <String, dynamic>{
          'p_request_id': anchorId,
          'p_storage_path': path,
          'p_file_name': fileName.trim(),
        },
      );
      if (res is Map && res['old_paths'] is List) {
        for (final op in (res['old_paths'] as List)) {
          final s = op?.toString().trim();
          if (s != null && s.isNotEmpty) oldPaths.add(s);
        }
      }
    } catch (_) {
      try {
        await SupabaseAccess.client.storage
            .from(SupabaseAccess.orderInvoicesBucket)
            .remove([path]);
      } catch (_) {}
      rethrow;
    }

    for (final op in oldPaths) {
      if (op == path) continue;
      try {
        await SupabaseAccess.client.storage
            .from(SupabaseAccess.orderInvoicesBucket)
            .remove([op]);
      } catch (_) {}
    }
  }

  /// Importador: sube o reemplaza la factura al aliado mientras el pedido está en preparación.
  static Future<void> importerSubmitOrderInvoice({
    required String transactionRequestId,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    final row = await SupabaseAccess.client
        .from('transaction_requests')
        .select(
          'owner_id, status, proveedor_factura_storage_path, pago_estado_revision',
        )
        .eq('id', transactionRequestId)
        .maybeSingle();

    if (row == null) {
      throw StateError('Pedido no encontrado.');
    }
    final m = Map<String, dynamic>.from(row);
    if (m['owner_id']?.toString() != uid) {
      throw StateError('No autorizado a adjuntar factura en este pedido.');
    }
    if (m['status']?.toString() != TransactionRequestStatus.enPreparacion) {
      throw StateError(
        'Solo puede adjuntar la factura mientras el pedido está en preparación.',
      );
    }
    final pe = m['pago_estado_revision']?.toString().trim();
    if (pe == PagoRevisionEstado.aprobado) {
      throw StateError(
        'El pago ya fue aprobado; no puede reemplazar la factura.',
      );
    }
    if (pe == PagoRevisionEstado.enRevision) {
      throw StateError(
        'Hay un comprobante en revisión. Espere antes de cambiar la factura.',
      );
    }

    final ext = SupabaseAccess.profileDocExtension(fileName);
    if (!SupabaseAccess.isAllowedProfileDocExtension(ext)) {
      throw ArgumentError('Formato no permitido. Use PDF, JPG o PNG.');
    }

    var safeBase = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_').trim();
    if (safeBase.isEmpty) {
      safeBase = 'factura.$ext';
    }

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final path = '$transactionRequestId/${stamp}_$safeBase';
    final oldPath = m['proveedor_factura_storage_path']?.toString().trim();

    final contentType = SupabaseAccess.mimeForProfileDocExtension(ext);
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.orderInvoicesBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: true,
          ),
        );

    try {
      await SupabaseAccess.client.rpc(
        'importer_submit_proveedor_factura_grupo',
        params: <String, dynamic>{
          'p_request_id': transactionRequestId,
          'p_storage_path': path,
          'p_file_name': fileName.trim(),
        },
      );
    } catch (_) {
      try {
        await SupabaseAccess.client.storage
            .from(SupabaseAccess.orderInvoicesBucket)
            .remove([path]);
      } catch (_) {}
      rethrow;
    }

    if (oldPath != null && oldPath.isNotEmpty && oldPath != path) {
      try {
        await SupabaseAccess.client.storage
            .from(SupabaseAccess.orderInvoicesBucket)
            .remove([oldPath]);
      } catch (_) {}
    }
  }

  /// Importador: define flete incluido o monto USD (+ Bs vía tasa BCV).
  static Future<void> importerSetOrderShipping({
    required List<String> requestIds,
    required bool shippingIncluded,
    double? shippingCostUsd,
  }) async {
    await SupabaseAccess.client.rpc(
      'importer_set_order_shipping',
      params: <String, dynamic>{
        'p_request_ids': requestIds,
        'p_shipping_included': shippingIncluded,
        'p_shipping_cost_usd': shippingCostUsd,
      },
    );
  }

  /// Importador: avance bloqueado (flujo intermediado por B2B Conecta).
  static Future<void> importerMarcaPedidoEnTransito({
    required String requestId,
    required int transitEtaDays,
    required int transitEtaHours,
  }) async {
    throw StateError(
      'El avance del estado del pedido lo gestiona B2B Conecta.',
    );
  }

  /// B2B Conecta: avanza fulfillment (preparación / listo / tránsito).
  static Future<void> adminAvanzaPedidoEstado({
    required String requestId,
    required String nextStatus,
    int transitEtaDays = 0,
    int transitEtaHours = 0,
  }) async {
    await SupabaseAccess.client.rpc(
      'admin_avanza_pedido_estado',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_next_status': nextStatus,
        'p_transit_eta_days': transitEtaDays,
        'p_transit_eta_hours': transitEtaHours,
      },
    );
  }

  /// B2B Conecta: pasa el pedido a `en_transito`. [transitEtaDays]/[transitEtaHours] son opcionales
  /// (por defecto 0); el ETA en vivo se espera en el enlace de Google Maps del pedido.
  static Future<void> adminMarcaPedidoEnTransito({
    required String requestId,
    int transitEtaDays = 0,
    int transitEtaHours = 0,
  }) async {
    await adminAvanzaPedidoEstado(
      requestId: requestId,
      nextStatus: TransactionRequestStatus.enTransito,
      transitEtaDays: transitEtaDays,
      transitEtaHours: transitEtaHours,
    );
  }

  /// B2B Conecta: guarda o borra el enlace de Google Maps de la ruta unificada
  /// (visible a aliado e importador en tránsito).
  static Future<void> adminSetTransactionRequestRutaMapsUrl({
    required String requestId,
    required String? urlOrNull,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    final profile = await ProfileService.fetchMyProfile();
    if (profile?.role?.trim().toLowerCase() != 'administrador') {
      throw StateError('Solo B2B Conecta puede publicar el enlace de ruta.');
    }

    final row = await SupabaseAccess.client
        .from('transaction_requests')
        .select('status')
        .eq('id', requestId)
        .maybeSingle();
    if (row == null) throw StateError('Pedido no encontrado.');
    final st = Map<String, dynamic>.from(row)['status']?.toString();
    if (!TransactionRequestStatus.adminOperationalActive.contains(st)) {
      throw StateError(
        'El enlace de ruta solo se puede editar mientras el pedido está activo en fulfillment.',
      );
    }

    final trimmed = urlOrNull?.trim();
    String? stored;
    if (trimmed == null || trimmed.isEmpty) {
      stored = null;
    } else {
      final uri = Uri.tryParse(trimmed);
      if (uri == null ||
          !uri.hasScheme ||
          (uri.scheme != 'http' && uri.scheme != 'https')) {
        throw ArgumentError(
            'Use una URL http(s) válida o deje el campo vacío.');
      }
      stored = trimmed;
    }

    await SupabaseAccess.client.rpc(
      'admin_set_pedido_ruta_maps_url',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_url': stored,
      },
    );
  }

  static const _trMessagesSelect =
      'id, transaction_request_id, author_id, author_role, body, attachments, audience, created_at';
  static const _trMessagesSelectLegacy =
      'id, transaction_request_id, author_id, author_role, body, created_at';

  /// One latest message per visible order line, without downloading histories.
  static Future<Map<String, TransactionRequestMessageModel>>
      fetchOrderChatPreviews(Iterable<String> requestIds) async {
    final ids = requestIds.toSet().toList();
    final result = <String, TransactionRequestMessageModel>{};
    const relation = 'transaction_request_messages';
    for (var start = 0; start < ids.length; start += 60) {
      final batch = ids.skip(start).take(60).toList();
      final rows = await retryOnJwtIssuedAtFuture(() async => _selectMessages(
            (columns) => SupabaseAccess.client
                .from('transaction_requests')
                .select('id,$relation($columns)')
                .inFilter('id', batch)
                .order('created_at',
                    ascending: false, referencedTable: relation)
                .order('id', ascending: false, referencedTable: relation)
                .limit(1, referencedTable: relation),
          ));
      for (final row in rows as List) {
        final messages = row[relation] as List;
        if (messages.isNotEmpty) {
          result[row['id'] as String] = TransactionRequestMessageModel.fromJson(
              Map<String, dynamic>.from(messages.first as Map));
        }
      }
    }
    return result;
  }

  /// Último mensaje por `(transaction_request_id, audience)` respetando RLS.
  /// Clave del mapa: `'$requestId|$audience'`.
  static Future<Map<String, TransactionRequestMessageModel>>
      fetchOrderChatPreviewsByAudience(Iterable<String> requestIds) async {
    final ids = requestIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return const {};
    final result = <String, TransactionRequestMessageModel>{};
    try {
      for (var start = 0; start < ids.length; start += 100) {
        final batch = ids.skip(start).take(100).toList();
        final rows = await retryOnJwtIssuedAtFuture(
          () async => await SupabaseAccess.client.rpc(
            'fetch_order_chat_previews_by_audience',
            params: {'p_request_ids': batch},
          ),
        );
        for (final raw in rows as List) {
          final msg = TransactionRequestMessageModel.fromJson(
            Map<String, dynamic>.from(raw as Map),
          );
          if (msg.transactionRequestId.isEmpty) continue;
          result['${msg.transactionRequestId}|${msg.audience}'] = msg;
        }
      }
      return result;
    } on PostgrestException catch (e) {
      // Fallback si el RPC aún no está desplegado en un entorno.
      if (e.code != 'PGRST202' && !e.message.contains('fetch_order_chat_previews_by_audience')) {
        rethrow;
      }
      final legacy = await fetchOrderChatPreviews(ids);
      for (final entry in legacy.entries) {
        result['${entry.key}|${entry.value.audience}'] = entry.value;
      }
      return result;
    }
  }

  static Future<List<TransactionRequestMessageModel>>
      fetchTransactionRequestMessages(
    String transactionRequestId, {
    String? audience,
  }) async {
    if (transactionRequestId.isEmpty) return [];
    final channel = audience?.trim();

    return retryOnJwtIssuedAtFuture(() async {
      final response = await _selectMessages((columns) {
        var q = SupabaseAccess.client
            .from('transaction_request_messages')
            .select(columns)
            .eq('transaction_request_id', transactionRequestId);
        if (channel != null && channel.isNotEmpty) {
          q = q.inFilter('audience', <String>[
            channel,
            OrderMessageAudience.shared,
          ]);
        }
        return q.order('created_at', ascending: true);
      });
      final items = _messagesFromRows(response);
      if (channel != null && channel.isNotEmpty) {
        return items
            .where((m) =>
                m.audience == channel ||
                m.audience == OrderMessageAudience.shared)
            .toList();
      }
      return items;
    });
  }

  /// Mensajes de varias líneas del mismo carrito/importador, ordenados por fecha.
  static Future<List<TransactionRequestMessageModel>>
      fetchTransactionRequestMessagesForRequests(
    List<String> transactionRequestIds, {
    String? audience,
  }) async {
    final ids = transactionRequestIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (ids.isEmpty) return [];
    if (ids.length == 1) {
      return fetchTransactionRequestMessages(ids.single, audience: audience);
    }
    final channel = audience?.trim();
    return retryOnJwtIssuedAtFuture(() async {
      final response = await _selectMessages((columns) {
        var q = SupabaseAccess.client
            .from('transaction_request_messages')
            .select(columns)
            .inFilter('transaction_request_id', ids);
        if (channel != null && channel.isNotEmpty) {
          q = q.inFilter('audience', <String>[
            channel,
            OrderMessageAudience.shared,
          ]);
        }
        return q.order('created_at', ascending: true);
      });
      final items = _messagesFromRows(response);
      if (channel != null && channel.isNotEmpty) {
        return items
            .where((m) =>
                m.audience == channel ||
                m.audience == OrderMessageAudience.shared)
            .toList();
      }
      return items;
    });
  }

  static Future<dynamic> _selectMessages(
    dynamic Function(String columns) query,
  ) async {
    try {
      return await query(_trMessagesSelect);
    } on PostgrestException catch (e) {
      final missing = e.code == '42703' ||
          e.message.contains('attachments') ||
          e.message.contains('audience');
      if (!missing) rethrow;
      return query(_trMessagesSelectLegacy);
    }
  }

  static List<TransactionRequestMessageModel> _messagesFromRows(
      dynamic response) {
    final list = response as List<dynamic>;
    return list
        .map(
          (row) => TransactionRequestMessageModel.fromJson(
            Map<String, dynamic>.from(row as Map),
          ),
        )
        .toList();
  }

  /// Un canal Realtime por solicitud; desuscribir cada uno con [SupabaseAccess.unsubscribeChannel].
  static List<RealtimeChannel> subscribeToTransactionRequestMessagesMany({
    required List<String> transactionRequestIds,
    required void Function() onInsert,
    String? audience,
  }) {
    final out = <RealtimeChannel>[];
    for (final raw in transactionRequestIds) {
      final id = raw.trim();
      if (id.isEmpty) continue;
      out.add(
        subscribeToTransactionRequestMessages(
          transactionRequestId: id,
          onInsert: onInsert,
          audience: audience,
        ),
      );
    }
    return out;
  }

  static Future<void> insertTransactionRequestMessageAsImportador({
    required String transactionRequestId,
    required String body,
    List<OrderMessageAttachment> attachments = const [],
    String? messageId,
    String audience = OrderMessageAudience.adminImportador,
  }) =>
      _insertTransactionRequestMessage(
        transactionRequestId: transactionRequestId,
        authorRole: 'importador',
        body: body,
        attachments: attachments,
        messageId: messageId,
        audience: audience,
      );

  /// Administración: propone fecha de vencimiento de reserva (convención America/Caracas 23:59:59)
  /// y envía tarjeta interactiva al chat privado Admin ↔ Importador del grupo exacto.
  static Future<Map<String, dynamic>> adminProponeReservaPedido({
    required String requestId,
    required DateTime venceFecha,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_propone_reserva_pedido',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_vence_fecha': OrderReservationProposal.toIsoDate(venceFecha),
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Importador: acepta o rechaza la propuesta vigente de reserva de su grupo.
  static Future<Map<String, dynamic>> importadorRespondeReservaPropuesta({
    required String proposalId,
    required String decision,
    String? motivo,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'importador_responde_reserva_propuesta',
      params: <String, dynamic>{
        'p_proposal_id': proposalId,
        'p_decision': decision,
        'p_motivo': motivo,
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Propuestas de reserva persistidas por IDs de propuesta o líneas de pedido del grupo.
  static Future<List<OrderReservationProposal>> fetchOrderReservationProposals({
    List<String> proposalIds = const [],
    List<String> anchorRequestIds = const [],
    String? checkoutGroupId,
    String? importadorId,
  }) async {
    try {
      final byId = <String, OrderReservationProposal>{};
      final cleanPropIds = proposalIds
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();
      if (cleanPropIds.isNotEmpty) {
        final rows = await SupabaseAccess.client
            .from('order_reservation_proposals')
            .select()
            .inFilter('id', cleanPropIds)
            .order('created_at', ascending: false);
        for (final raw in rows as List) {
          final p = OrderReservationProposal.fromJson(
            Map<String, dynamic>.from(raw as Map),
          );
          if (p.id.isNotEmpty) byId[p.id] = p;
        }
      }
      final cleanGroup = checkoutGroupId?.trim();
      final cleanImp = importadorId?.trim();
      if (cleanGroup != null &&
          cleanGroup.isNotEmpty &&
          cleanImp != null &&
          cleanImp.isNotEmpty) {
        final rows = await SupabaseAccess.client
            .from('order_reservation_proposals')
            .select()
            .eq('checkout_group_id', cleanGroup)
            .eq('importador_id', cleanImp)
            .order('created_at', ascending: false);
        for (final raw in rows as List) {
          final p = OrderReservationProposal.fromJson(
            Map<String, dynamic>.from(raw as Map),
          );
          if (p.id.isNotEmpty) byId[p.id] = p;
        }
      }
      final cleanAnchors = anchorRequestIds
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();
      if (cleanAnchors.isNotEmpty) {
        final rows = await SupabaseAccess.client
            .from('order_reservation_proposals')
            .select()
            .inFilter('anchor_request_id', cleanAnchors)
            .order('created_at', ascending: false);
        for (final raw in rows as List) {
          final p = OrderReservationProposal.fromJson(
            Map<String, dynamic>.from(raw as Map),
          );
          if (p.id.isNotEmpty) byId[p.id] = p;
        }
      }
      final list = byId.values.toList()
        ..sort((a, b) => (b.proposedAt ?? DateTime(1970))
            .compareTo(a.proposedAt ?? DateTime(1970)));
      return list;
    } on PostgrestException catch (e) {
      if (e.code == '42P01' || e.message.contains('order_reservation_proposals')) {
        return const [];
      }
      rethrow;
    }
  }

  /// Administración: confirma recepción/revisión de la factura del importador (no registra pago).
  static Future<Map<String, dynamic>> adminConfirmaRecepcionFacturaProveedor({
    required String requestId,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_confirma_recepcion_factura_proveedor',
      params: <String, dynamic>{'p_request_id': requestId},
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Administración: carga asistida de la factura del importador (conserva autoría real B2B).
  static Future<Map<String, dynamic>> adminUploadFacturaProveedorAsistida({
    required String requestId,
    required List<int> bytes,
    required String fileName,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    final ext = SupabaseAccess.profileDocExtension(fileName);
    if (!SupabaseAccess.isAllowedProfileDocExtension(ext)) {
      throw ArgumentError('Formato no permitido. Use PDF, JPG o PNG.');
    }

    var safeBase = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_').trim();
    if (safeBase.isEmpty) safeBase = 'factura_importador.$ext';

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final path = 'admin_factura_proveedor/$requestId/${stamp}_$safeBase';
    final contentType = SupabaseAccess.mimeForProfileDocExtension(ext);
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.orderInvoicesBucket)
        .uploadBinary(
          path,
          Uint8List.fromList(bytes),
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: true,
          ),
        );

    final raw = await SupabaseAccess.client.rpc(
      'admin_adjunta_factura_proveedor_asistida',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_storage_path': path,
        'p_file_name': fileName.trim(),
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Envíos persistidos de comprobante B2B → proveedor (conserva evidencia previa).
  static Future<List<OrderSupplierPaymentSubmission>>
      fetchOrderSupplierPaymentSubmissions({
    List<String> anchorRequestIds = const [],
    String? checkoutGroupId,
    String? importadorId,
  }) async {
    try {
      final byId = <String, OrderSupplierPaymentSubmission>{};
      final cleanGroup = checkoutGroupId?.trim();
      final cleanImp = importadorId?.trim();
      if (cleanGroup != null &&
          cleanGroup.isNotEmpty &&
          cleanImp != null &&
          cleanImp.isNotEmpty) {
        final rows = await SupabaseAccess.client
            .from('order_supplier_payment_submissions')
            .select()
            .eq('checkout_group_id', cleanGroup)
            .eq('importador_id', cleanImp)
            .order('submitted_at', ascending: false);
        for (final raw in rows as List) {
          final s = OrderSupplierPaymentSubmission.fromJson(
            Map<String, dynamic>.from(raw as Map),
          );
          if (s.id.isNotEmpty) byId[s.id] = s;
        }
      }
      final cleanAnchors = anchorRequestIds
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();
      if (cleanAnchors.isNotEmpty) {
        final rows = await SupabaseAccess.client
            .from('order_supplier_payment_submissions')
            .select()
            .inFilter('anchor_request_id', cleanAnchors)
            .order('submitted_at', ascending: false);
        for (final raw in rows as List) {
          final s = OrderSupplierPaymentSubmission.fromJson(
            Map<String, dynamic>.from(raw as Map),
          );
          if (s.id.isNotEmpty) byId[s.id] = s;
        }
      }
      final list = byId.values.toList()
        ..sort((a, b) => (b.submittedAt ?? DateTime(1970))
            .compareTo(a.submittedAt ?? DateTime(1970)));
      return list;
    } on PostgrestException catch (e) {
      if (e.code == '42P01' ||
          e.message.contains('order_supplier_payment_submissions')) {
        return const [];
      }
      rethrow;
    }
  }

  /// Importador: confirma recepción del pago o rechaza el comprobante vigente.
  static Future<Map<String, dynamic>> importadorRespondePagoB2b({
    required String requestId,
    required String decision,
    String? motivo,
    String? submissionId,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'importador_responde_pago_b2b',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_decision': decision,
        'p_motivo': motivo,
        'p_submission_id': submissionId,
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Administración: confirma reserva del mayorista y fija vencimiento (por proveedor del carrito).
  static Future<Map<String, dynamic>> adminSetPedidoReserva({
    required String requestId,
    required DateTime venceAt,
    String? nota,
    String? cotizacionVigenciaNota,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_set_pedido_reserva',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_vence_at': venceAt.toUtc().toIso8601String(),
        'p_nota': nota,
        'p_cotizacion_vigencia_nota': cotizacionVigenciaNota,
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> adminClearPedidoReserva({
    required String requestId,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_clear_pedido_reserva',
      params: <String, dynamic>{'p_request_id': requestId},
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Administración: condición de pago al proveedor (por proveedor del carrito).
  static Future<Map<String, dynamic>> adminSetProveedorPagoCondicion({
    required String requestId,
    required String condicion,
    String? nota,
    String? hito,
    DateTime? hitoFecha,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_set_proveedor_pago_condicion',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_condicion': condicion,
        'p_nota': nota,
        'p_hito': hito,
        'p_hito_fecha': hitoFecha?.toUtc().toIso8601String(),
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> adminConfirmaPagoProveedor({
    required String requestId,
    String? nota,
    String? referencia,
    String? comprobanteStoragePath,
    String? comprobanteFileName,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_confirma_pago_proveedor',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_nota': nota,
        'p_referencia': referencia,
        'p_comprobante_path': comprobanteStoragePath,
        'p_comprobante_file_name': comprobanteFileName,
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Mayorista confirma recepción del pago B2B → proveedor.
  static Future<Map<String, dynamic>> importadorConfirmaPagoB2b({
    required String requestId,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'importador_confirma_pago_b2b',
      params: <String, dynamic>{'p_request_id': requestId},
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Mayorista reporta diferencia en el comprobante B2B → proveedor.
  static Future<Map<String, dynamic>> importadorReportaDiferenciaPagoB2b({
    required String requestId,
    required String motivo,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'importador_reporta_diferencia_pago_b2b',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_motivo': motivo,
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Sube comprobante Admin de pago al proveedor (no visible al minorista).
  static Future<({String path, String fileName})>
      adminUploadProveedorPagoComprobante({
    required String requestId,
    required List<int> bytes,
    required String fileName,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    final ext = SupabaseAccess.profileDocExtension(fileName);
    if (!SupabaseAccess.isAllowedProfileDocExtension(ext)) {
      throw ArgumentError('Formato no permitido. Use PDF, JPG o PNG.');
    }

    var safeBase = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_').trim();
    if (safeBase.isEmpty) safeBase = 'comprobante_pago.$ext';

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final path = 'admin_proveedor_pago/$requestId/${stamp}_$safeBase';
    final contentType = SupabaseAccess.mimeForProfileDocExtension(ext);
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.orderInvoicesBucket)
        .uploadBinary(
          path,
          Uint8List.fromList(bytes),
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: true,
          ),
        );
    return (path: path, fileName: fileName.trim());
  }

  static Future<Map<String, dynamic>> adminClearPagoProveedorConfirmacion({
    required String requestId,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_clear_pago_proveedor_confirmacion',
      params: <String, dynamic>{'p_request_id': requestId},
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Administración: cobro a la tienda (anticipado / contra entrega).
  static Future<Map<String, dynamic>> adminSetMinoristaPagoCondicion({
    required String requestId,
    required String condicion,
    String? nota,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_set_minorista_pago_condicion',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_condicion': condicion,
        'p_nota': nota,
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Administración: envía/libera la factura B2B a la tienda.
  /// Sube el archivo de factura B2B (carpeta factura_b2b/{requestId}/).
  static Future<({String path, String fileName})> adminUploadFacturaB2bArchivo({
    required String requestId,
    required List<int> bytes,
    required String fileName,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    final ext = SupabaseAccess.profileDocExtension(fileName);
    if (!SupabaseAccess.isAllowedProfileDocExtension(ext)) {
      throw ArgumentError('Formato no permitido. Use PDF, JPG o PNG.');
    }

    var safeBase = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_').trim();
    if (safeBase.isEmpty) safeBase = 'factura_b2b.$ext';

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final path = 'factura_b2b/$requestId/${stamp}_$safeBase';
    final contentType = SupabaseAccess.mimeForProfileDocExtension(ext);
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.orderInvoicesBucket)
        .uploadBinary(
          path,
          Uint8List.fromList(bytes),
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: true,
          ),
        );

    final raw = await SupabaseAccess.client.rpc(
      'admin_adjuntar_factura_b2b',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_storage_path': path,
        'p_file_name': fileName.trim(),
      },
    );
    if (raw is! Map) {
      throw StateError('No se pudo registrar la factura B2B.');
    }
    return (path: path, fileName: fileName.trim());
  }

  static Future<Map<String, dynamic>> adminLiberaFacturaB2b({
    required String requestId,
    String? nota,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_libera_factura_b2b',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_nota': nota,
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> adminConfirmaCobroMinorista({
    required String requestId,
    String? nota,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_confirma_cobro_minorista',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_nota': nota,
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> adminRegistraEntregaFallida({
    required String requestId,
    String? nota,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_registra_entrega_fallida',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_nota': nota,
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  static Future<List<Map<String, dynamic>>> adminListOrderIncidents({
    String? requestId,
    bool onlyOpen = true,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_list_order_incidents',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_only_open': onlyOpen,
      },
    );
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static Future<Map<String, dynamic>> adminResuelveOrderIncident({
    required String incidentId,
    String? nota,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_resuelve_order_incident',
      params: <String, dynamic>{
        'p_incident_id': incidentId,
        'p_nota': nota,
      },
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  static Future<void> adminSelectCarrierForPedido({
    required String requestId,
    required String carrierId,
    String? driverId,
    String? fletePagoModo,
    String? nota,
  }) async {
    await SupabaseAccess.client.rpc(
      'admin_select_carrier_for_pedido',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_carrier_id': carrierId,
        'p_driver_id': driverId,
        'p_flete_pago_modo': fletePagoModo,
        'p_nota': nota,
      },
    );
  }

  static Future<void> adminSkipCarrierForPedido({
    required String requestId,
    String? nota,
  }) async {
    await SupabaseAccess.client.rpc(
      'admin_skip_carrier_for_pedido',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_nota': nota,
      },
    );
  }

  static Future<Map<String, dynamic>?> fetchOrderPostventaCaso({
    required String transactionRequestId,
    required String kind,
  }) async {
    final row = await SupabaseAccess.client
        .from('order_postventa_casos')
        .select(
          'id, kind, body, opened_role, created_at, product_name, affected_qty, resolution, credit_amount, resolved_at, requested_resolution, evidence, status, rejection_note',
        )
        .eq('transaction_request_id', transactionRequestId)
        .eq('kind', kind)
        .maybeSingle();
    if (row == null) return null;
    return Map<String, dynamic>.from(row);
  }

  static Future<DateTime> registerOrderPostventaCaso({
    required String transactionRequestId,
    required String kind,
    required String body,
    required int affectedQty,
    String? requestedResolution,
    List<OrderMessageAttachment> evidence = const [],
  }) async {
    final res = await SupabaseAccess.client.rpc(
      'register_order_postventa_caso',
      params: <String, dynamic>{
        'p_request_id': transactionRequestId,
        'p_kind': kind,
        'p_body': body.trim(),
        'p_affected_qty': affectedQty,
        'p_requested_resolution': requestedResolution,
        'p_evidence': evidence.map((e) => e.toJson()).toList(),
      },
    );
    if (res is Map && res['created_at'] != null) {
      return DateTime.tryParse(res['created_at'].toString())?.toLocal() ??
          DateTime.now();
    }
    return DateTime.now();
  }

  static Future<
          ({String resolution, double? creditAmount, DateTime? resolvedAt})>
      resolveOrderPostventaCaso({
    required String transactionRequestId,
    required String resolution,
    String? note,
  }) async {
    final res = await SupabaseAccess.client.rpc(
      'resolve_order_postventa_caso',
      params: <String, dynamic>{
        'p_request_id': transactionRequestId,
        'p_resolution': resolution,
        'p_note': note,
      },
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : const {};
    final amount = map['credit_amount'];
    return (
      resolution: map['resolution']?.toString() ?? resolution,
      creditAmount: amount == null ? null : double.tryParse(amount.toString()),
      resolvedAt:
          DateTime.tryParse(map['resolved_at']?.toString() ?? '')?.toLocal(),
    );
  }

  static Future<Map<String, dynamic>?> fetchReplacementOrder(
      String casoId) async {
    final id = casoId.trim();
    if (id.isEmpty) return null;
    final row = await SupabaseAccess.client
        .from('replacement_orders')
        .select('id, status, qty')
        .eq('caso_id', id)
        .maybeSingle();
    if (row == null) return null;
    return Map<String, dynamic>.from(row);
  }

  static Future<String> advanceReplacementOrder({
    required String casoId,
    required String status,
  }) async {
    final res = await SupabaseAccess.client.rpc(
      'advance_replacement_order',
      params: <String, dynamic>{
        'p_caso_id': casoId,
        'p_status': status,
      },
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : const {};
    return map['status']?.toString() ?? status;
  }

  static Future<List<AliadoCreditBalance>>
      fetchAliadoCreditBalancesForImporter() async {
    final res =
        await SupabaseAccess.client.rpc('importer_aliado_credit_balances');
    if (res is! List) return const [];
    return res
        .whereType<Map>()
        .map(
          (row) => AliadoCreditBalance(
            aliadoId: row['aliado_id']?.toString() ?? '',
            aliadoName: 'B2B Conecta',
            remaining: double.tryParse(row['remaining']?.toString() ?? '') ?? 0,
          ),
        )
        .where((row) => row.aliadoId.isNotEmpty && row.remaining > 0)
        .toList();
  }

  static Future<List<ImporterCreditBalance>>
      fetchImporterCreditBalances() async {
    final res =
        await SupabaseAccess.client.rpc('aliado_importer_credit_balances');
    if (res is! List) return const [];
    return res
        .whereType<Map>()
        .map(
          (row) => ImporterCreditBalance(
            importadorId: row['importador_id']?.toString() ?? '',
            importerName: row['importer_name']?.toString() ?? 'Importador',
            remaining: double.tryParse(row['remaining']?.toString() ?? '') ?? 0,
          ),
        )
        .where((row) => row.importadorId.isNotEmpty && row.remaining > 0)
        .toList();
  }

  static Future<Map<String, dynamic>> fetchAdminPostventaResumen() async {
    final res = await SupabaseAccess.client.rpc('admin_postventa_resumen');
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'importers': [], 'casos': []};
  }

  /// Sube evidencia al bucket privado del pedido, sin dejar todavía el mensaje.
  static Future<OrderMessageAttachment> uploadOrderReturnEvidence({
    required String transactionRequestId,
    required Uint8List bytes,
    required String fileName,
    required String mime,
    required String kind,
  }) async {
    final orderId = transactionRequestId.trim();
    if (orderId.isEmpty) {
      throw ArgumentError('Pedido inválido.');
    }
    if (kind != 'image' && kind != 'video') {
      throw ArgumentError('Tipo de adjunto inválido.');
    }
    if (bytes.isEmpty) {
      throw OrderMessageLimitException('El archivo está vacío.');
    }
    if (kind == 'image' && bytes.length > OrderMessageLimits.maxImageBytes) {
      throw OrderMessageLimitException(
        'La foto supera 8 MB después de comprimirla.',
      );
    }
    if (kind == 'video' && bytes.length > OrderMessageLimits.maxVideoBytes) {
      throw OrderMessageLimitException('El video supera 50 MB.');
    }

    final fileId = _newUuidV4();
    final safeName = fileName.trim().isEmpty ? 'archivo' : fileName.trim();
    final path = '$orderId/$fileId/$safeName';
    final attachment = OrderMessageAttachment(
      path: path,
      kind: kind,
      mime: mime,
      name: safeName,
    );
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.orderMessageAttachmentsBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: false),
        );
    return attachment;
  }

  static Future<void> removeOrderReturnEvidence(String storagePath) async {
    final path = storagePath.trim();
    if (path.isEmpty) return;
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.orderMessageAttachmentsBucket)
        .remove([path]);
  }

  static Future<void> insertTransactionRequestMessageAsAliado({
    required String transactionRequestId,
    required String body,
    List<OrderMessageAttachment> attachments = const [],
    String? messageId,
    String audience = OrderMessageAudience.adminAliado,
  }) =>
      _insertTransactionRequestMessage(
        transactionRequestId: transactionRequestId,
        authorRole: 'aliado',
        body: body,
        attachments: attachments,
        messageId: messageId,
        audience: audience,
      );

  static Future<void> insertTransactionRequestMessageAsAdmin({
    required String transactionRequestId,
    required String body,
    List<OrderMessageAttachment> attachments = const [],
    String? messageId,
    String audience = OrderMessageAudience.adminAliado,
  }) =>
      _insertTransactionRequestMessage(
        transactionRequestId: transactionRequestId,
        authorRole: 'administrador',
        body: body,
        attachments: attachments,
        messageId: messageId,
        audience: audience,
      );

  static Future<String> createSignedUrlForOrderMessageAttachment(
    String storagePath,
  ) {
    final path = storagePath.trim();
    return SupabaseAccess.client.storage
        .from(SupabaseAccess.orderMessageAttachmentsBucket)
        .createSignedUrl(path, 3600);
  }

  /// Sube un archivo al bucket privado del pedido y deja el mensaje.
  /// El insert dispara el mismo aviso que un mensaje de texto.
  static Future<void> sendOrderChatAttachment({
    required String transactionRequestId,
    required String authorRole,
    required String body,
    required Uint8List bytes,
    required String fileName,
    required String mime,
    required String kind,
    String? audience,
  }) async {
    final orderId = transactionRequestId.trim();
    if (orderId.isEmpty) {
      throw ArgumentError('Pedido inválido.');
    }
    if (kind != 'image' && kind != 'video') {
      throw ArgumentError('Tipo de adjunto inválido.');
    }
    if (bytes.isEmpty) {
      throw OrderMessageLimitException('El archivo está vacío.');
    }
    if (kind == 'image' && bytes.length > OrderMessageLimits.maxImageBytes) {
      throw OrderMessageLimitException(
        'La foto supera 8 MB después de comprimirla.',
      );
    }
    if (kind == 'video' && bytes.length > OrderMessageLimits.maxVideoBytes) {
      throw OrderMessageLimitException('El video supera 50 MB.');
    }

    final messageId = _newUuidV4();
    final safeName = fileName.trim().isEmpty ? 'archivo' : fileName.trim();
    final path = '$orderId/$messageId/$safeName';
    final attachment = OrderMessageAttachment(
      path: path,
      kind: kind,
      mime: mime,
      name: safeName,
    );

    await SupabaseAccess.client.storage
        .from(SupabaseAccess.orderMessageAttachmentsBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: false),
        );

    try {
      await _insertTransactionRequestMessage(
        transactionRequestId: orderId,
        authorRole: authorRole,
        body: body,
        attachments: [attachment],
        messageId: messageId,
        audience: audience ??
            OrderMessageAudience.defaultForAuthorRole(authorRole),
      );
    } catch (e) {
      try {
        await SupabaseAccess.client.storage
            .from(SupabaseAccess.orderMessageAttachmentsBucket)
            .remove([path]);
      } catch (_) {}
      rethrow;
    }
  }

  static Future<void> _insertTransactionRequestMessage({
    required String transactionRequestId,
    required String authorRole,
    required String body,
    List<OrderMessageAttachment> attachments = const [],
    String? messageId,
    String? audience,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    final text = body.trim();
    if (text.isEmpty && attachments.isEmpty) return;
    if (attachments.length > OrderMessageLimits.maxImagesPerMessage) {
      throw OrderMessageLimitException(
        'Un mensaje admite hasta 3 fotos o 1 video.',
      );
    }
    final videos = attachments.where((a) => a.isVideo).length;
    if (videos > 1 || (videos == 1 && attachments.length > 1)) {
      throw OrderMessageLimitException('Un mensaje admite un solo video.');
    }

    // Intermediación: nuevos mensajes solo en canales privados (shared = legado).
    final channel = OrderMessageAudience.normalizeForCompose(
      audience,
      authorRole,
    );

    final row = <String, dynamic>{
      'transaction_request_id': transactionRequestId,
      'author_id': uid,
      'author_role': authorRole,
      'body': text,
      'audience': channel,
    };
    if (attachments.isNotEmpty) {
      row['attachments'] = attachments.map((a) => a.toJson()).toList();
    }
    final id = messageId?.trim();
    if (id != null && id.isNotEmpty) row['id'] = id;

    await retryOnJwtIssuedAtFuture(() {
      return SupabaseAccess.client
          .from('transaction_request_messages')
          .insert(row);
    });
  }

  static String _newUuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Admin: reaplica una sola vez la tasa BCV vigente a `total_bs` del pedido/grupo.
  static Future<Map<String, dynamic>> adminRecalcPedidoTasaBcv({
    required String transactionRequestId,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'admin_recalc_pedido_tasa_bcv',
      params: <String, dynamic>{'p_request_id': transactionRequestId},
    );
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  /// Admin B2B Conecta: anula un pedido en curso con alcance explícito:
  /// - `'provider'` (por defecto): solo el almacén de [transactionRequestId].
  /// - `'checkout'`: todos los almacenes elegibles del mismo carrito (solo por confirmación explícita).
  static Future<void> adminAnulaPedidoPorMotolink({
    required String transactionRequestId,
    required String motivo,
    String scope = 'provider',
  }) async {
    final t = motivo.trim();
    if (t.length < 3) {
      throw ArgumentError('Indique un motivo de al menos 3 caracteres.');
    }
    final normalizedScope = scope.trim().toLowerCase();
    if (normalizedScope != 'provider' && normalizedScope != 'checkout') {
      throw ArgumentError('Alcance inválido: use provider o checkout.');
    }
    await SupabaseAccess.client.rpc(
      'admin_anula_pedido_por_motolink',
      params: <String, dynamic>{
        'p_request_id': transactionRequestId,
        'p_motivo': t,
        'p_scope': normalizedScope,
      },
    );
  }

  static Future<int> adminAnulaPendientesCuentaSuspendida({
    required List<String> requestIds,
    required String motivo,
  }) async {
    final count = await SupabaseAccess.client.rpc(
      'admin_anula_pendientes_cuenta_suspendida',
      params: {'p_request_ids': requestIds, 'p_motivo': motivo.trim()},
    );
    return (count as num).toInt();
  }

  /// Aliado: cancela pedido en `pendiente` (antes de aprobación B2B Conecta), con motivo.
  static Future<void> aliadoCancelaPedidoPendiente({
    required String transactionRequestId,
    required String motivo,
  }) async {
    final t = motivo.trim();
    if (t.length < 3) {
      throw ArgumentError('Indique un motivo de al menos 3 caracteres.');
    }
    await SupabaseAccess.client.rpc(
      'aliado_cancela_pedido_pendiente',
      params: <String, dynamic>{
        'p_request_id': transactionRequestId,
        'p_motivo': t,
      },
    );
  }

  static Future<void> proposeOrderQuantities({
    required String requestId,
    required Map<String, int> quantities,
    required String note,
    required Map<String, dynamic> additions,
    required Map<String, dynamic> quote,
  }) async {
    await SupabaseAccess.client
        .rpc('importer_propose_catalog_adjustment', params: {
      'p_additions': additions,
      'p_expected': quote,
      'p_request_id': requestId,
      'p_quantities': quantities,
      'p_note': note,
    });
  }

  /// Admin: envía al Aliado un ajuste en estado `en_revision_b2b`.
  static Future<void> adminSendQtyAdjustmentToAliado({
    required String proposalId,
    String? aliadoNote,
  }) async {
    await SupabaseAccess.client.rpc(
      'admin_send_qty_adjustment_to_aliado',
      params: {
        'p_proposal_id': proposalId,
        'p_aliado_note': aliadoNote?.trim(),
      },
    );
  }

  /// Admin: devuelve el ajuste al proveedor solicitando corrección.
  static Future<void> adminRequestQtyAdjustmentCorrection({
    required String proposalId,
    String? reason,
  }) async {
    await SupabaseAccess.client.rpc(
      'admin_request_qty_adjustment_correction',
      params: {
        'p_proposal_id': proposalId,
        'p_reason': reason?.trim(),
      },
    );
  }

  /// Admin: cierra un ajuste rechazado por el Aliado y continúa con cantidades originales.
  static Future<void> adminDismissRejectedQtyAdjustment({
    required String proposalId,
  }) async {
    await SupabaseAccess.client.rpc(
      'admin_dismiss_rejected_qty_adjustment',
      params: {'p_proposal_id': proposalId},
    );
  }

  static Future<void> respondOrderQuantities(
      String proposalId, bool accept) async {
    await SupabaseAccess.client.rpc('aliado_respond_order_quantities', params: {
      'p_proposal_id': proposalId,
      'p_accept': accept,
    });
  }

  /// Importador: propone menor cantidad mientras el pedido está `pendiente` (aliado debe aceptar/rechazar).
  static Future<void> importerProponeAjusteCantidad({
    required String transactionRequestId,
    required int offeredQty,
    String note = '',
  }) async {
    await SupabaseAccess.client.rpc(
      'importer_propone_ajuste_cantidad',
      params: <String, dynamic>{
        'p_request_id': transactionRequestId,
        'p_offered_qty': offeredQty,
        'p_note': note.trim(),
      },
    );
  }

  /// Aliado: responde a la propuesta formal de cantidad del importador.
  static Future<void> aliadoRespondeAjusteCantidad({
    required String transactionRequestId,
    required bool aceptar,
  }) async {
    await SupabaseAccess.client.rpc(
      'aliado_responde_ajuste_cantidad',
      params: <String, dynamic>{
        'p_request_id': transactionRequestId,
        'p_aceptar': aceptar,
      },
    );
  }

  /// Importador: cancela pedido en gestión (pendiente / en preparación / listo), con motivo.
  static Future<void> importerCancelaPedidoEnGestion({
    required String transactionRequestId,
    required String motivo,
  }) async {
    final t = motivo.trim();
    if (t.length < 3) {
      throw ArgumentError('Indique un motivo de al menos 3 caracteres.');
    }
    await SupabaseAccess.client.rpc(
      'importer_cancela_pedido_en_gestion',
      params: <String, dynamic>{
        'p_request_id': transactionRequestId,
        'p_motivo': t,
      },
    );
  }

  /// Importador: acuerda 1–3 cuotas cuya suma = total del pedido; notifica en el chat.
  /// Cierra el pedido (aliado): `en_transito` → `entregado` (RPC en base de datos).
  static Future<void> aliadoMarcarPedidoEntregado(
      String transactionRequestId) async {
    await SupabaseAccess.client.rpc(
      'aliado_marca_pedido_entregado',
      params: {'p_request_id': transactionRequestId},
    );
  }

  /// Cierra todas las líneas `en_transito` | `enviado` del mismo importador en un carrito.
  static Future<int> aliadoMarcarPedidosEntregadosImportadorEnGrupo({
    required String checkoutGroupId,
    required String importadorId,
  }) async {
    final res = await SupabaseAccess.client.rpc(
      'aliado_marca_pedidos_entregados_importador_en_grupo',
      params: <String, dynamic>{
        'p_checkout_group_id': checkoutGroupId,
        'p_importador_id': importadorId,
      },
    );
    if (res is int) return res;
    if (res is num) return res.toInt();
    return int.tryParse(res?.toString() ?? '') ?? 0;
  }

  static Future<void> importerAdvanceTransactionRequest({
    required String id,
    required String newStatus,
    List<String>? batchIds,
  }) async {
    throw StateError(
      'El avance del estado del pedido lo gestiona B2B Conecta.',
    );
  }

  /// Obtiene repuestos desde [products] con paginacion.
  /// Incluye nombre del importador vía FK `owner_id` → `profiles`.
}

class AliadoCreditBalance {
  const AliadoCreditBalance({
    required this.aliadoId,
    required this.aliadoName,
    required this.remaining,
  });

  final String aliadoId;
  final String aliadoName;
  final double remaining;
}

class ImporterCreditBalance {
  const ImporterCreditBalance({
    required this.importadorId,
    required this.importerName,
    required this.remaining,
  });

  final String importadorId;
  final String importerName;
  final double remaining;
}
