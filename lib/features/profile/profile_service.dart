
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/jwt_clock_skew.dart';
import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/features/referrals/referrals_service.dart';
import 'package:motolink_pro_app/features/referrals/referral_invite_storage.dart';
import 'package:motolink_pro_app/features/ads/ad_attribution_storage.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

class ProfileService {
  ProfileService._();

  /// Null vuelve al defecto de 5 unidades. Un entero positivo lo reemplaza.
  static Future<void> updateMyMinimumOrderUnits(int? units) async {
    if (units != null && units < 1) {
      throw ArgumentError('Indique al menos 1 unidad, o déjelo vacío para usar 5.');
    }
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('Inicie sesión para guardar.');
    await SupabaseAccess.client.from('profiles').update({
      'min_order_units': units,
    }).eq('id', uid).select('id').single();
  }

  static Future<void> updateMyMinimumOrder({required double amount, required String currency}) async {
    if (!amount.isFinite || amount < 0 || !{'ref', 'usd'}.contains(currency)) {
      throw ArgumentError('Indique un monto válido y su moneda.');
    }
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('Inicie sesión para guardar.');
    await SupabaseAccess.client.from('profiles').update({
      'min_order_amount_ref': amount, 'min_order_currency': currency,
    }).eq('id', uid).select('id').single();
  }

  /// % de publicación global (permisos de catálogo plataforma).
  /// El envío incluido/aparte se gestiona solo en Política de envío.
  static Future<void> updateMyPlatformCatalogCommercial({
    required double markupPct,
  }) async {
    if (!markupPct.isFinite || markupPct < 0 || markupPct > 500) {
      throw ArgumentError('Indique un porcentaje entre 0 y 500.');
    }
    await SupabaseAccess.client.rpc(
      'importador_set_platform_catalog_commercial',
      params: <String, dynamic>{
        'p_markup_pct': markupPct,
        'p_envio_tipo': null,
      },
    );
  }

  static RealtimeChannel subscribeToMyProfileAccess({
    required void Function() onAccessActive,
  }) {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) {
      throw StateError('No hay sesión activa para escuchar el perfil.');
    }
    final channel = SupabaseAccess.client.channel('profiles:access:$uid');
    channel.onPostgresChanges(
      event: PostgresChangeEvent.update,
      schema: 'public',
      table: 'profiles',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'id',
        value: uid,
      ),
      callback: (payload) {
        final status =
            payload.newRecord['account_access_status']?.toString().trim();
        if (status == 'active') onAccessActive();
      },
    );
    channel.subscribe();
    return channel;
  }

  /// Perfil del usuario autenticado (`id` = `auth.uid()`). `null` si no hay fila.
  /// Usa RPC `get_my_profile` (incluye RIF/teléfono/dirección; no van en SELECT directo).
  static Future<ProfileModel?> fetchMyProfile() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) return null;

    return retryOnJwtIssuedAtFuture(() async {
      final data = await SupabaseAccess.client.rpc('get_my_profile');
      if (data == null) return null;
      if (data is! Map) return null;
      return ProfileModel.fromJson(Map<String, dynamic>.from(data));
    });
  }

  /// Contacto sensible (RIF, teléfono, dirección, coords, instrucciones) si hay
  /// relación comercial, es propio o admin. Clave = profile id.
  static Future<Map<String, Map<String, dynamic>>> fetchProfilesContact(
    Iterable<String> profileIds,
  ) async {
    final ids = profileIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return const {};
    try {
      final res = await SupabaseAccess.client.rpc(
        'get_profiles_contact',
        params: <String, dynamic>{'p_ids': ids},
      );
      final list = res is List
          ? res
          : (res is Map && res['data'] is List ? res['data'] as List : const []);
      final out = <String, Map<String, dynamic>>{};
      for (final row in list) {
        if (row is! Map) continue;
        final m = Map<String, dynamic>.from(row);
        final id = m['id']?.toString().trim() ?? '';
        if (id.isEmpty) continue;
        out[id] = m;
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  /// Nombre de negocio para mostrar en etiquetas de pedido.
  static Future<String?> fetchProfileBusinessName(String profileId) async {
    final id = profileId.trim();
    if (id.isEmpty) return null;
    final row = await SupabaseAccess.client
        .from('profiles')
        .select('business_name')
        .eq('id', id)
        .maybeSingle();
    if (row == null) return null;
    final n = row['business_name']?.toString().trim();
    if (n == null || n.isEmpty) return null;
    return n;
  }

  /// Perfil B2B por id (rutas automáticas, etiquetas).
  /// Columnas sensibles solo si `get_profiles_contact` autoriza la relación.
  static Future<ProfileModel?> fetchProfileById(String profileId) async {
    final id = profileId.trim();
    if (id.isEmpty) return null;
    final uid = SupabaseAccess.currentUserId;
    if (uid != null && uid == id) return fetchMyProfile();

    final row = await SupabaseAccess.client
        .from('profiles')
        .select()
        .eq('id', id)
        .maybeSingle();
    if (row == null) return null;
    final base = Map<String, dynamic>.from(row);
    final contacts = await fetchProfilesContact([id]);
    final contact = contacts[id];
    if (contact != null) {
      base.addAll(contact);
    }
    return ProfileModel.fromJson(base);
  }

  /// Persiste GPS o geocodificación del domicilio fiscal (`profiles.latitude/longitude`).
  static Future<void> updateMyGeolocation({
    required double latitude,
    required double longitude,
  }) async {
    await SupabaseAccess.client.rpc(
      'update_my_geolocation',
      params: <String, dynamic>{
        'p_latitude': latitude,
        'p_longitude': longitude,
      },
    );
  }

  static String? _normalizeB2bRole(String? role) {
    final r = role?.trim().toLowerCase();
    if (r == 'importador' || r == 'aliado' || r == 'administrador') {
      return r;
    }
    return null;
  }

  /// Corrige enlaces pegados sin esquema (`://maps...` o `maps.app.goo.gl/...`).
  static String? normalizeHttpUrl(String? raw) {
    var t = raw?.trim() ?? '';
    if (t.isEmpty) return null;
    if (t.startsWith('://')) {
      t = 'https$t';
    } else if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(t)) {
      t = 'https://$t';
    }
    final u = Uri.tryParse(t);
    if (u == null ||
        !u.hasScheme ||
        (u.scheme != 'http' && u.scheme != 'https')) {
      return null;
    }
    return t;
  }

  /// Crea o actualiza el perfil B2B.
  ///
  /// El campo [role] solo se persiste en el primer alta o si el perfil aún no
  /// tiene rol válido en BD. Tras la primera asignación, los updates omiten
  /// `role` para que no pueda cambiarse desde el cliente.
  static Future<void> upsertMyProfile({
    required String businessName,
    required String rif,
    required String role,
    String? phone,
    String? estado,
    String? ciudad,
    String? direccion,
    String? fiscalMapsUrl,
    String? legalContactName,
    String? legalContactEmail,
    String? legalContactPhone,
    double? minOrderAmountRef,
    String? minOrderCurrency,
    bool updateMinimumOrder = true,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) {
      throw StateError('No hay sesión activa.');
    }

    final requestedRole = _normalizeB2bRole(role);
    if (requestedRole == null ||
        requestedRole == 'administrador') {
      throw ArgumentError(
        'Seleccione un rol válido (importador o tienda minorista) antes de guardar.',
      );
    }

    final existing = await fetchMyProfile();

    final payload = <String, dynamic>{
      'business_name': businessName.trim(),
      'rif': rif.trim(),
    };

    final p = phone?.trim();
    if (p != null && p.isNotEmpty) {
      payload['phone'] = p;
    }

    final es = estado?.trim();
    payload['estado'] = (es == null || es.isEmpty) ? null : es;
    final ci = ciudad?.trim();
    payload['ciudad'] = (ci == null || ci.isEmpty) ? null : ci;
    final dir = direccion?.trim();
    payload['direccion'] = (dir == null || dir.isEmpty) ? null : dir;

    if (requestedRole == 'importador') {
      final ln = legalContactName?.trim();
      final le = legalContactEmail?.trim();
      final lp = legalContactPhone?.trim();
      payload['legal_contact_name'] = (ln == null || ln.isEmpty) ? null : ln;
      payload['legal_contact_email'] = (le == null || le.isEmpty) ? null : le;
      payload['legal_contact_phone'] = (lp == null || lp.isEmpty) ? null : lp;
      if (updateMinimumOrder) {
      final minRef = minOrderAmountRef ?? 0;
      payload['min_order_amount_ref'] = minRef < 0 ? 0 : minRef;
      final cur = (minOrderCurrency ?? 'ref').trim().toLowerCase();
      payload['min_order_currency'] = cur == 'usd' ? 'usd' : 'ref';
      }
    }

    final fmu = normalizeHttpUrl(fiscalMapsUrl);
    if (fmu != null) {
      payload['fiscal_maps_url'] = fmu;
    } else if (fiscalMapsUrl?.trim().isNotEmpty == true) {
      throw ArgumentError(
        'El enlace de Google Maps debe ser una URL http o https.',
      );
    } else {
      payload['fiscal_maps_url'] = null;
    }

    // PostgREST upsert sin `role` en el cuerpo puede dejar `role` en null (23502).
    // Insert incluye rol; update omite rol para no permitir cambiarlo desde el cliente.
    if (existing == null) {
      final attribution = await AdAttributionStorage.peek();
      await SupabaseAccess.client.from('profiles').insert({
        'id': uid,
        ...payload,
        'role': requestedRole,
        if (attribution != null && !attribution.isEmpty)
          ...attribution.toProfileColumns(),
      });
      await AdAttributionStorage.clear();
      final pendingReferral = await ReferralInviteStorage.consumePendingCode();
      if (pendingReferral != null && pendingReferral.isNotEmpty) {
        try {
          await ReferralsService.applyReferralCode(pendingReferral);
        } catch (_) {
          // Código inválido o ya aplicado vía metadata de Auth: no bloquear el alta.
        }
      }
    } else {
      await SupabaseAccess.client
          .from('profiles')
          .update(payload)
          .eq('id', uid);
    }
  }

  /// Mensaje legible para errores al guardar `profiles` (sin detalles Postgres).
  static String profileSaveErrorMessage(Object error) {
    if (error is ArgumentError) {
      final m = error.message?.toString().trim();
      if (m != null && m.isNotEmpty) return m;
      return 'Revise los datos del perfil e intente de nuevo.';
    }
    if (error is StateError) {
      final m = error.message.trim();
      if (m.isNotEmpty) return m;
    }
    if (error is PostgrestException) {
      final code = error.code?.trim();
      final msg = error.message.toLowerCase();
      if (code == '23505' && msg.contains('rif')) {
        return 'Ese RIF ya está registrado en B2B Conecta. Use el RIF fiscal real de su negocio.';
      }
      if (code == '23502' && msg.contains('role')) {
        return 'No se pudo guardar el perfil. Vuelva a seleccionar Importador o Tienda minorista e intente de nuevo.';
      }
      if (code == '42501' ||
          msg.contains('no autorizado') ||
          msg.contains('rol de perfil no permitido')) {
        return 'No se pudo guardar el perfil con esos privilegios. Use Importador o Tienda minorista e intente de nuevo.';
      }
    }
    return 'No se pudo guardar el perfil. Revise los datos e intente de nuevo.';
  }

  /// Actualiza datos de cuenta/ajustes sin tocar el rol.
  static Future<void> updateMyAccountBasics({
    required String businessName,
    String? phone,
    String? rif,
    String? estado,
    String? ciudad,
    String? direccion,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    final name = businessName.trim();
    if (name.isEmpty) {
      throw ArgumentError('El nombre comercial es obligatorio.');
    }
    final p = phone?.trim();
    final r = rif?.trim();
    final es = estado?.trim();
    final ci = ciudad?.trim();
    final dir = direccion?.trim();
    await SupabaseAccess.client.from('profiles').update({
      'business_name': name,
      'phone': (p == null || p.isEmpty) ? null : p,
      if (r != null) 'rif': r.isEmpty ? null : r,
      'estado': (es == null || es.isEmpty) ? null : es,
      'ciudad': (ci == null || ci.isEmpty) ? null : ci,
      'direccion': (dir == null || dir.isEmpty) ? null : dir,
    }).eq('id', uid);
  }

  static final _logoRequests = <(String?, String), Future<String>>{};

  static Future<String> createSignedUrlForProfileLogo(
      String storagePath) async {
    final p = storagePath.trim();
    if (p.isEmpty) {
      throw ArgumentError('Ruta de logo vacía.');
    }
    final key = (SupabaseAccess.currentUserId, p);
    return _logoRequests.putIfAbsent(key, () async {
      try {
        return await _signExistingLogo(p);
      } finally {
        _logoRequests.remove(key);
      }
    });
  }

  static Future<String> _signExistingLogo(String path) async {
    final bucket = SupabaseAccess.client.storage
        .from(SupabaseAccess.profileLogosBucket);
    final split = path.lastIndexOf('/');
    final name = path.substring(split + 1);
    if (name.isEmpty) throw ArgumentError('Nombre de logo vacío.');
    final files = await bucket.list(
      path: split < 0 ? '' : path.substring(0, split),
      searchOptions: SearchOptions(search: name),
    );
    if (!files.any((file) => file.name == name)) {
      throw StateError('Logo no disponible.');
    }
    return bucket.createSignedUrl(path, 3600);
  }

  /// Sube o reemplaza el logo del perfil y actualiza `profiles.logo_storage_path`.
  static Future<void> uploadMyProfileLogo({
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    final ext = fileExtension.trim().toLowerCase().replaceAll('.', '');
    if (ext != 'png' && ext != 'jpg' && ext != 'jpeg' && ext != 'webp') {
      throw ArgumentError('Use PNG, JPG o WEBP.');
    }

    final prof = await fetchMyProfile();
    final oldPath = prof?.logoStoragePath?.trim();

    final path = '$uid/logo_${DateTime.now().microsecondsSinceEpoch}.$ext';
    final ct = ext == 'png'
        ? 'image/png'
        : ext == 'webp'
            ? 'image/webp'
            : 'image/jpeg';
    await SupabaseAccess.client.storage
        .from(SupabaseAccess.profileLogosBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: ct, upsert: true),
        );

    await SupabaseAccess.client.from('profiles').update({
      'logo_storage_path': path,
    }).eq('id', uid);

    if (oldPath != null && oldPath.isNotEmpty && oldPath != path) {
      try {
        await SupabaseAccess.client.storage
            .from(SupabaseAccess.profileLogosBucket)
            .remove([oldPath]);
      } catch (_) {}
    }
  }

  /// Quita el logo personalizado (vuelve al marcador por defecto en la app).
  static Future<void> clearMyProfileLogo() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null) throw StateError('No hay sesión activa.');
    final prof = await fetchMyProfile();
    final oldPath = prof?.logoStoragePath?.trim();
    await SupabaseAccess.client.from('profiles').update({
      'logo_storage_path': null,
    }).eq('id', uid);
    if (oldPath != null && oldPath.isNotEmpty) {
      try {
        await SupabaseAccess.client.storage
            .from(SupabaseAccess.profileLogosBucket)
            .remove([oldPath]);
      } catch (_) {}
    }
  }

  /// Marca que la persona volvió a la app. El servidor ignora llamadas
  /// repetidas dentro de la misma hora.
  static Future<void> touchMyLastActive() async {
    if (SupabaseAccess.client.auth.currentSession == null) return;
    try {
      await SupabaseAccess.client.rpc('touch_my_last_active');
    } catch (_) {}
  }

  /// Importadores (`role = importador`) para el filtro del catálogo.
  static Future<void> acceptTerms({required String version}) async {
    await SupabaseAccess.client.rpc(
      'profile_accept_terms',
      params: <String, dynamic>{'p_version': version.trim()},
    );
  }

  /// Alta rápida Minorista-Emprendedor (RPC security definer).
  static Future<ProfileModel> completeEntrepreneurRegistration({
    required String phone,
    required String rif,
    required String cedula,
    required String direccion,
    String? businessName,
    String? termsVersion,
  }) async {
    final raw = await SupabaseAccess.client.rpc(
      'complete_entrepreneur_registration',
      params: <String, dynamic>{
        'p_phone': phone.trim(),
        'p_rif': rif.trim(),
        'p_cedula': cedula.trim(),
        'p_direccion': direccion.trim(),
        'p_business_name': businessName?.trim(),
        'p_terms_version': termsVersion?.trim(),
      },
    );
    if (raw is Map) {
      return ProfileModel.fromJson(Map<String, dynamic>.from(raw));
    }
    if (raw is List && raw.isNotEmpty && raw.first is Map) {
      return ProfileModel.fromJson(
        Map<String, dynamic>.from(raw.first as Map),
      );
    }
    throw StateError('Respuesta inválida de complete_entrepreneur_registration');
  }

  static Future<void> markEntrepreneurWelcomeSeen() async {
    await SupabaseAccess.client.rpc('mark_entrepreneur_welcome_seen');
  }

  /// Marca `expired_locked` si el plazo KYC de 8 semanas ya venció.
  static Future<String?> syncMyEntrepreneurExpiry() async {
    final res =
        await SupabaseAccess.client.rpc('sync_my_entrepreneur_expiry');
    final s = res?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  /// Ticket de soporte + `reactivation_requested`.
  static Future<String> requestEntrepreneurReactivation() async {
    final res =
        await SupabaseAccess.client.rpc('request_entrepreneur_reactivation');
    return res?.toString() ?? '';
  }
}
