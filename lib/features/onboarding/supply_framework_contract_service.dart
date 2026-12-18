import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/supabase_access.dart';

import 'supply_framework_contract_acceptance.dart';
import 'supply_framework_contract_pdf.dart';
import 'supply_framework_contract_template.dart';

/// Generación, almacenamiento y aceptación del Contrato Marco (mayorista).
abstract final class SupplyFrameworkContractService {
  static const bucket = 'supply-framework-contracts';

  static Future<Uint8List> generatePdfBytes({
    required String businessName,
    required String rif,
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
  }) {
    return SupplyFrameworkContractPdf.build(
      businessName: businessName,
      rif: rif,
      actsOnOwnBehalf: actsOnOwnBehalf,
      representativeName: representativeName,
      representativeTitle: representativeTitle,
    );
  }

  static String presentedText({
    required String businessName,
    required String rif,
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
  }) {
    return SupplyFrameworkContractTemplate.bodyText(
      businessName: businessName,
      rif: rif,
      actsOnOwnBehalf: actsOnOwnBehalf,
      representativeName: representativeName,
      representativeTitle: representativeTitle,
    );
  }

  static Future<String> uploadGeneratedPdf({
    required Uint8List bytes,
    required String fingerprint,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    final safeFp = fingerprint
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .substring(0, fingerprint.length.clamp(0, 80));
    final path =
        '$uid/cms_${DateTime.now().toUtc().millisecondsSinceEpoch}_$safeFp.pdf';
    await SupabaseAccess.client.storage.from(bucket).uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(
            contentType: 'application/pdf',
            upsert: true,
          ),
        );
    return path;
  }

  static Future<String> acceptGeneratedContract({
    required String businessName,
    required String rif,
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
    required String fingerprint,
    required String storagePath,
    required String presentedText,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'accept_importador_supply_contract',
      params: <String, dynamic>{
        'p_business_name': businessName.trim(),
        'p_rif': rif.trim(),
        'p_acts_on_own_behalf': actsOnOwnBehalf,
        'p_representative_name': representativeName?.trim(),
        'p_representative_title': representativeTitle?.trim(),
        'p_template_version': SupplyFrameworkContractTemplate.templateVersion,
        'p_fingerprint': fingerprint,
        'p_storage_path': storagePath,
        'p_presented_text': presentedText,
      },
    );
    return raw?.toString() ?? '';
  }

  static Future<SupplyFrameworkContractAcceptance?> fetchAcceptance({
    String? profileId,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'get_importador_supply_contract_acceptance',
      params: <String, dynamic>{
        'p_profile_id': profileId,
      },
    );
    Map<String, dynamic>? map;
    if (raw is List && raw.isNotEmpty && raw.first is Map) {
      map = Map<String, dynamic>.from(raw.first as Map);
    } else if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    }
    if (map == null || map.isEmpty) return null;
    return SupplyFrameworkContractAcceptance.fromJson(map);
  }

  /// Historial (activa + supersedidas). Admin vía RLS; no reconstruye el PDF.
  static Future<List<SupplyFrameworkContractAcceptance>> fetchAcceptanceHistory({
    required String profileId,
  }) async {
    final id = profileId.trim();
    if (id.isEmpty) return const [];
    final raw = await SupabaseAccess.client
        .from('importador_supply_contract_acceptances')
        .select(
          'id, profile_id, business_name, rif, acts_on_own_behalf, '
          'representative_name, representative_title, template_version, '
          'fingerprint, storage_path, accepted_at, accepted_by, superseded_at',
        )
        .eq('profile_id', id)
        .order('accepted_at', ascending: false);
    return raw
        .map((e) => SupplyFrameworkContractAcceptance.fromJson(
              Map<String, dynamic>.from(e as Map),
            ))
        .where((e) => e.id.isNotEmpty)
        .toList(growable: false);
  }

  static Future<String> createSignedUrl(String storagePath) {
    final p = storagePath.trim();
    if (p.isEmpty) throw ArgumentError('Ruta de contrato vacía.');
    return SupabaseAccess.client.storage
        .from(bucket)
        .createSignedUrl(p, 3600);
  }

  /// Comprueba si la copia en Storage sigue disponible (sin reconstruir).
  static Future<bool> isStoredPdfAvailable(String storagePath) async {
    try {
      await createSignedUrl(storagePath);
      return true;
    } catch (_) {
      return false;
    }
  }
}
