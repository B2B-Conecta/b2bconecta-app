import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/features/payments/aliado_pago_frecuente_model.dart';
import 'package:motolink_pro_app/features/payments/pago_revision_estado.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';
import 'package:motolink_pro_app/features/payments/broker_pricing.dart';
import '../../core/utils/document_pick_utils.dart';
import '../../core/utils/upload_file_guard.dart';
import 'mobile_supplier_payment_model.dart';

class PaymentsService {
  PaymentsService._();

  /// Explicit mobile submission; one RPC commits all supplier lines atomically.
  /// Stable file names make a retry safe after an uncertain network response.
  static Future<void> submitMobileSupplierPayment({
    required List<TransactionRequestModel> lines,
    required SupplierPaymentDeclaration declaration,
    PickedDocumentBytes? proof,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    if (lines.isEmpty ||
        !lines.every((line) =>
            line.aliadoId == uid &&
            line.ownerId == lines.first.ownerId &&
            line.checkoutGroupId == lines.first.checkoutGroupId) ||
        lines.map((line) => line.id).toSet().length != lines.length) {
      throw ArgumentError('Elige los productos de un solo proveedor y pedido.');
    }
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(declaration.submissionId)) {
      throw ArgumentError('Referencia de envío inválida.');
    }
    String? path, name;
    if (proof != null) {
      final checked = UploadFileGuard.check(proof.bytes, proof.fileName,
          kind: UploadKind.imageOrPdf);
      name = checked.fileName;
      path =
          '${lines.first.id}/payment_${declaration.submissionId}.${checked.extension}';
      // Reusing this ID is allowed only for the same immutable declaration.
      // Never overwrite a proof already attached to a submitted/approved payment.
      final existing = await SupabaseAccess.client
          .from('transaction_requests')
          .select('pago_declaracion')
          .eq('id', lines.first.id)
          .maybeSingle();
      final sameSubmission =
          (existing?['pago_declaracion'] as Map?)?['submission_id'] ==
              declaration.submissionId;
      if (!sameSubmission) {
        await SupabaseAccess.client.storage
            .from(SupabaseAccess.orderPaymentProofsBucket)
            .uploadBinary(path, checked.bytes,
                fileOptions:
                    FileOptions(contentType: checked.mime, upsert: true));
      }
    }
    await SupabaseAccess.client
        .rpc('aliado_submit_supplier_payment_v1', params: {
      'p_request_ids': lines.map((line) => line.id).toList(),
      'p_metodo': declaration.method,
      'p_declaration': declaration.toJson(),
      'p_storage_path': path,
      'p_file_name': name,
    });
    // Keep previous proofs: deleting one here could break another historical
    // line's attachment or a concurrent supplier review. No removal on errors.
  }

  static double get logisticFeeRate => BrokerPricing.feeRate;

  static double calculateAliadoUnitPrice(double precioUnitarioProveedor) {
    return BrokerPricing.unitPriceForAliado(precioUnitarioProveedor);
  }

  static Future<void> importadorSetAcceptedPagoMetodos(
    List<String> metodos,
  ) async {
    await SupabaseAccess.client.rpc(
      'importador_set_accepted_pago_metodos',
      params: <String, dynamic>{'p_metodos': metodos},
    );
  }

  /// Importador: solo pagos en divisas/USD (quita Bs y descuentos línea USD del catálogo).
  static Future<void> importadorSetPagoSoloDivisas(bool enabled) async {
    await SupabaseAccess.client.rpc(
      'importador_set_pago_solo_divisas',
      params: <String, dynamic>{'p_enabled': enabled},
    );
  }

  /// Importador: actualización masiva de `usd_payment_discount_pct` en productos.
  /// [scope]: `con_descuento` (solo con % previo) o `todos`.
  static Future<void> importadorSetPagoMetodoInstrucciones(
    Map<String, String> instrucciones,
  ) async {
    await SupabaseAccess.client.rpc(
      'importador_set_pago_metodo_instrucciones',
      params: <String, dynamic>{
        'p_instrucciones': instrucciones,
      },
    );
  }

  /// Aliado: métodos usados con frecuencia con un importador (atajos de pago).
  static Future<List<AliadoPagoFrecuenteModel>>
      fetchAliadoPagoFrecuenteImportador(String importadorId) async {
    final res = await SupabaseAccess.client.rpc(
      'aliado_list_pago_frecuente_importador',
      params: <String, dynamic>{'p_importador_id': importadorId},
    );
    final list = res as List<dynamic>;
    return list
        .map((row) => AliadoPagoFrecuenteModel.fromJson(
            Map<String, dynamic>.from(row as Map)))
        .where((e) => e.pagoMetodo.isNotEmpty)
        .toList();
  }

  static Future<String> createSignedUrlForOrderInvoice(
      String storagePath) async {
    return SupabaseAccess.client.storage
        .from(SupabaseAccess.orderInvoicesBucket)
        .createSignedUrl(storagePath, 3600);
  }

  /// Comprobante de pago del aliado (`order-payment-proofs`).
  static Future<String> createSignedUrlForComprobantePago(
      String storagePath) async {
    return SupabaseAccess.client.storage
        .from(SupabaseAccess.orderPaymentProofsBucket)
        .createSignedUrl(storagePath, 3600);
  }

  /// Respaldo fotográfico de cobro en efectivo (mismo bucket; prefijo `efectivo_respaldo_`).
  static Future<String> createSignedUrlForEfectivoRespaldo(
      String storagePath) async {
    return SupabaseAccess.client.storage
        .from(SupabaseAccess.orderPaymentProofsBucket)
        .createSignedUrl(storagePath, 3600);
  }

  /// Ejecuta el ciclo atómico seguro de carga de comprobante:
  /// 1) Sube el nuevo archivo.
  /// 2) Confirma en BD mediante la RPC atómica.
  /// 3) Si falla la RPC, limpia solo el archivo nuevo y preserva intactos los anteriores.
  /// 4) Solo después de confirmar en BD limpia best-effort los archivos previos obsoletos.
  static Future<void> runAtomicPaymentProofRegistration({
    required String newPath,
    required Iterable<String> previousPaths,
    required Future<void> Function() uploadNew,
    required Future<void> Function() commitRpc,
    required Future<void> Function(List<String> paths) removeStoragePaths,
  }) async {
    await uploadNew();
    try {
      await commitRpc();
    } catch (_) {
      try {
        await removeStoragePaths([newPath]);
      } catch (_) {}
      rethrow;
    }
    final obsolete = previousPaths
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty && p != newPath.trim())
        .toSet()
        .toList();
    if (obsolete.isNotEmpty) {
      try {
        await removeStoragePaths(obsolete);
      } catch (_) {}
    }
  }

  static bool _isActiveLineForPayment(TransactionRequestModel line) =>
      line.status != TransactionRequestStatus.rechazado &&
      line.status.trim().toLowerCase() != 'cancelado' &&
      !line.canceladoPorAliado &&
      !line.anuladoPorMotolink &&
      !line.isRetiredByQtyAdjustment;

  /// Aliado: sube foto del comprobante y envía a revisión B2B Conecta.
  /// Nunca elimina el comprobante anterior antes de confirmar el nuevo registro en servidor.
  static Future<void> aliadoSubmitComprobantePago({
    required String transactionRequestId,
    required String metodo,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    final ext = SupabaseAccess.profileDocExtension(fileName);
    if (!SupabaseAccess.isAllowedProfileDocExtension(ext)) {
      throw ArgumentError('Formato no permitido. Use imagen o PDF.');
    }

    var safeBase = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_').trim();
    if (safeBase.isEmpty) safeBase = 'comprobante.$ext';

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final path = '$transactionRequestId/${stamp}_$safeBase';

    String? oldPath;
    final row = await SupabaseAccess.client
        .from('transaction_requests')
        .select('comprobante_pago_storage_path, pago_estado_revision')
        .eq('id', transactionRequestId)
        .eq('aliado_id', uid)
        .maybeSingle();
    if (row != null) {
      final m = Map<String, dynamic>.from(row);
      final pe = m['pago_estado_revision']?.toString().trim();
      if (pe == PagoRevisionEstado.aprobado) {
        throw StateError(
          'El pago ya fue confirmado; no puede modificar el comprobante.',
        );
      }
      final candidate = m['comprobante_pago_storage_path']?.toString().trim();
      if (candidate != null && candidate.isNotEmpty) {
        oldPath = candidate;
      }
    }

    final contentType = SupabaseAccess.mimeForProfileDocExtension(ext);
    final storage =
        SupabaseAccess.client.storage.from(SupabaseAccess.orderPaymentProofsBucket);

    await runAtomicPaymentProofRegistration(
      newPath: path,
      previousPaths: oldPath == null ? const [] : [oldPath],
      uploadNew: () => storage.uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: contentType, upsert: true),
      ),
      commitRpc: () => SupabaseAccess.client.rpc(
        'aliado_registra_comprobante_pago',
        params: <String, dynamic>{
          'p_request_id': transactionRequestId,
          'p_metodo': metodo,
          'p_storage_path': path,
          'p_file_name': fileName.trim(),
        },
      ),
      removeStoragePaths: (paths) => storage.remove(paths),
    );
  }

  /// Aliado: un solo archivo de comprobante aplicado atómicamente en servidor a todas
  /// las líneas activas del mismo carrito e importador (`aliado_registra_comprobante_pago_grupo`).
  /// Preserva el comprobante anterior ante cualquier error.
  static Future<void> aliadoSubmitComprobantePagoBundle({
    required List<TransactionRequestModel> lines,
    required String metodo,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final activeLines = lines.where(_isActiveLineForPayment).toList();
    if (activeLines.isEmpty) {
      throw ArgumentError(
          'No hay líneas activas elegibles para registrar el comprobante.');
    }
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');

    final ids = activeLines.map((e) => e.id).toSet().toList();
    final cg0 = activeLines.first.checkoutGroupId?.trim() ?? '';
    if (activeLines.length > 1) {
      if (cg0.isEmpty) {
        throw StateError(
          'Las líneas deben compartir el mismo carrito (checkout) para un comprobante único.',
        );
      }
      if (!activeLines.every((r) => (r.checkoutGroupId?.trim() ?? '') == cg0)) {
        throw StateError('Todas las líneas deben pertenecer al mismo carrito.');
      }
    }
    final imp0 = activeLines.first.ownerId.trim();
    if (!activeLines.every((r) => r.ownerId.trim() == imp0)) {
      throw StateError('Todas las líneas deben ser del mismo almacén.');
    }
    if (!activeLines.every((r) => r.aliadoId == uid)) {
      throw StateError('No autorizado para alguna de las líneas.');
    }
    final ext = SupabaseAccess.profileDocExtension(fileName);
    if (!SupabaseAccess.isAllowedProfileDocExtension(ext)) {
      throw ArgumentError('Formato no permitido. Use imagen o PDF.');
    }

    var safeBase = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_').trim();
    if (safeBase.isEmpty) safeBase = 'comprobante.$ext';

    final rows = await SupabaseAccess.client
        .from('transaction_requests')
        .select(
            'id, pago_estado_revision, comprobante_pago_storage_path, status')
        .eq('aliado_id', uid)
        .inFilter('id', ids);

    if (rows.length != ids.length) {
      throw StateError('No se encontraron todas las líneas activas del pedido.');
    }
    final oldPaths = <String>{};
    for (final m in rows) {
      final map = Map<String, dynamic>.from(m as Map<dynamic, dynamic>);
      if (map['status']?.toString() == TransactionRequestStatus.rechazado) {
        throw StateError('Una de las líneas está rechazada.');
      }
      final pe = map['pago_estado_revision']?.toString().trim();
      if (pe == PagoRevisionEstado.aprobado) {
        throw StateError(
          'El pago ya fue confirmado en una línea; no puede modificar el comprobante.',
        );
      }
      final op = map['comprobante_pago_storage_path']?.toString().trim();
      if (op != null && op.isNotEmpty) {
        oldPaths.add(op);
      }
    }

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final primaryId = activeLines.first.id;
    final path = '$primaryId/${stamp}_bundle_$safeBase';
    final contentType = SupabaseAccess.mimeForProfileDocExtension(ext);
    final storage =
        SupabaseAccess.client.storage.from(SupabaseAccess.orderPaymentProofsBucket);
    final fname = fileName.trim();

    await runAtomicPaymentProofRegistration(
      newPath: path,
      previousPaths: oldPaths,
      uploadNew: () => storage.uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: contentType, upsert: true),
      ),
      commitRpc: () => SupabaseAccess.client.rpc(
        'aliado_registra_comprobante_pago_grupo',
        params: <String, dynamic>{
          'p_request_ids': ids,
          'p_metodo': metodo,
          'p_storage_path': path,
          'p_file_name': fname,
        },
      ),
      removeStoragePaths: (paths) => storage.remove(paths),
    );
  }

  /// Aliado: declara pago en efectivo sin adjunto obligatorio (B2B Conecta confirma recepción).
  static Future<void> aliadoDeclaraPagoEfectivo({
    required String transactionRequestId,
  }) async {
    if (SupabaseAccess.currentUserId == null) {
      throw StateError('No hay sesión activa.');
    }
    await SupabaseAccess.client.rpc(
      'aliado_declara_pago_efectivo',
      params: <String, dynamic>{'p_request_id': transactionRequestId},
    );
  }

  /// Varias líneas activas del mismo carrito e importador: declara efectivo atómicamente
  /// en una sola RPC (`aliado_declara_pago_efectivo_grupo`).
  static Future<void> aliadoDeclaraPagoEfectivoBundle({
    required List<TransactionRequestModel> lines,
  }) async {
    final activeLines = lines.where(_isActiveLineForPayment).toList();
    if (activeLines.isEmpty) return;
    if (SupabaseAccess.currentUserId == null) {
      throw StateError('No hay sesión activa.');
    }
    if (activeLines.length == 1) {
      await aliadoDeclaraPagoEfectivo(
        transactionRequestId: activeLines.first.id,
      );
      return;
    }
    final ids = activeLines.map((e) => e.id).toSet().toList();
    await SupabaseAccess.client.rpc(
      'aliado_declara_pago_efectivo_grupo',
      params: <String, dynamic>{'p_request_ids': ids},
    );
  }

  /// Importador: mismo estado de revisión del comprobante en todas las líneas del carrito (mismo comprobante).
  static Future<void> importadorSetPagoRevisionEstadoBundle({
    required List<String> transactionRequestIds,
    required String nuevoEstado,
    String? rechazoNota,
  }) async {
    if (transactionRequestIds.isEmpty) return;
    for (final id in transactionRequestIds) {
      await importadorSetPagoRevisionEstado(
        transactionRequestId: id,
        nuevoEstado: nuevoEstado,
        rechazoNota: rechazoNota,
      );
    }
  }

  /// Importador: aprueba o rechaza el comprobante registrado por el aliado (`importador_set_pago_revision_estado`).
  static Future<void> importadorSetPagoRevisionEstado({
    required String transactionRequestId,
    required String nuevoEstado,
    String? rechazoNota,
  }) async {
    if (SupabaseAccess.currentUserId == null) {
      throw StateError('No hay sesión activa.');
    }
    await SupabaseAccess.client.rpc(
      'importador_set_pago_revision_estado',
      params: <String, dynamic>{
        'p_request_id': transactionRequestId,
        'p_nuevo_estado': nuevoEstado,
        'p_rechazo_nota': rechazoNota,
      },
    );
  }

  /// B2B Conecta: sube foto respaldo del cobro en efectivo y registra vía RPC.
  static Future<void> registrarRespaldoCobroEfectivo({
    required String transactionRequestId,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final ext = SupabaseAccess.profileDocExtension(fileName);
    if (!SupabaseAccess.isAllowedProfileDocExtension(ext)) {
      throw ArgumentError('Formato no permitido. Use imagen o PDF.');
    }
    var safeBase = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_').trim();
    if (safeBase.isEmpty) safeBase = 'respaldo.$ext';

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final path = '$transactionRequestId/efectivo_respaldo_${stamp}_$safeBase';

    final contentType = SupabaseAccess.mimeForProfileDocExtension(ext);
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.orderPaymentProofsBucket)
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
        'registrar_respaldo_cobro_efectivo',
        params: <String, dynamic>{
          'p_request_id': transactionRequestId,
          'p_storage_path': path,
          'p_file_name': fileName.trim(),
        },
      );
    } catch (e) {
      try {
        await SupabaseAccess.client.storage
            .from(SupabaseAccess.orderPaymentProofsBucket)
            .remove([path]);
      } catch (_) {}
      rethrow;
    }
  }

  static Future<void> adminAprobarPagoAliado(String requestId) async {
    await SupabaseAccess.client.rpc(
      'admin_aprobar_pago_aliado',
      params: <String, dynamic>{'p_request_id': requestId},
    );
  }

  static Future<void> adminRechazarComprobantePago({
    required String requestId,
    required String nota,
  }) async {
    await SupabaseAccess.client.rpc(
      'admin_rechazar_comprobante_pago',
      params: <String, dynamic>{
        'p_request_id': requestId,
        'p_nota': nota.trim(),
      },
    );
  }
}
