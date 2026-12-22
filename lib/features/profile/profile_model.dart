import 'package:motolink_pro_app/features/logistics/envio_politica.dart';
import 'package:motolink_pro_app/features/kyc/account_access_status.dart';
import 'package:motolink_pro_app/app/config/terms_config.dart';
import 'package:motolink_pro_app/features/onboarding/entrepreneur_retailer.dart';
import 'package:motolink_pro_app/features/payments/pago_metodo.dart';
import 'package:motolink_pro_app/features/payments/pago_metodo_instrucciones.dart';
import 'package:motolink_pro_app/features/reputation/rating_dimension_stat_model.dart';

/// Perfil B2B en Supabase (`profiles`), alineado a `auth.users.id`.
class ProfileModel {
  const ProfileModel({
    required this.id,
    this.businessName,
    this.rif,
    this.role,
    this.phone,
    this.createdAt,
    this.creditScore,
    this.creditLimit,
    this.kycStatus,
    this.accountAccessStatus,
    this.termsAcceptedAt,
    this.termsVersion,
    this.accountReviewNote,
    this.primerosPedidosContadoEntregados,
    this.creditoConsumidoAcumulado,
    this.creditoPreactivadoPorAdmin = false,
    this.pedidosSuspendidosMorosidad = false,
    this.estado,
    this.ciudad,
    this.direccion,
    this.legalContactName,
    this.legalContactEmail,
    this.legalContactPhone,
    this.logoStoragePath,
    this.fiscalMapsUrl,
    this.latitude,
    this.longitude,
    this.locationUpdatedAt,
    this.ratingAvgReceived,
    this.ratingCountReceived,
    this.ratingAvgReceivedRolling100,
    this.ratingCountReceivedRolling100,
    this.ratingDimensionsReceivedRolling100 = const {},
    this.ratingAsPayerAvg,
    this.ratingAsPayerCount,
    this.ratingAsPayerAvgRolling100,
    this.ratingAsPayerCountRolling100,
    this.ratingDimensionsAsPayerRolling100 = const {},
    this.acceptedPagoMetodos,
    this.pagoMetodoInstrucciones = const {},
    this.pagoSoloDivisas = false,
    this.envioTipo = EnvioPolitica.noDefinido,
    this.montoMinimoEnvioGratis,
    this.transportistasHabilitados = const [],
    this.envioGratisTodos = false,
    this.envioGratisEstados = const [],
    this.minOrderAmountRef = 0,
    this.minOrderCurrency = 'ref',
    this.minOrderUnits,
    this.catalogFeaturedUntil,
    this.catalogVerifiedAt,
    this.catalogPublishAsPlatform = false,
    this.sourceSupplierSegmentation = false,
    this.platformCatalogMarkupPct = 0,
    this.platformCatalogMarkupOverridePct,
    this.platformCatalogMarkupBulkColumnEnabled = false,
    this.platformCatalogMarkupUpdatedAt,
    this.referralCode,
    this.referredByProfileId,
    this.referredByExternalId,
    this.referredByExternalName,
    this.referredByExternalCode,
    this.referredByExternalPhone,
    this.referredByExternalEmail,
    this.referredAt,
    this.email,
    this.isOwner = false,
    this.deactivatedAt,
    this.cedula,
    this.retailerTier = RetailerTier.standard,
    this.entrepreneurStatus,
    this.entrepreneurRegisteredAt,
    this.firstPurchaseDeadline,
    this.kycCompletionDeadline,
    this.firstPurchaseBusinessDay,
    this.hasSeenEntrepreneurWelcome = false,
  });

  final String id;
  final String? businessName;
  final String? rif;
  final String? cedula;

  /// `importador`, `aliado` o `administrador` (broker B2B Conecta).
  final String? role;
  final String? phone;
  final DateTime? createdAt;

  /// Legado en base de datos; ya no define cupo en la app.
  final int? creditScore;
  final double? creditLimit;

  /// Verificación documental B2B Conecta (`pendiente` … `aprobado`); solo aliados.
  final String? kycStatus;

  /// Acceso a la app (solo aliados): `draft` … `active` | `rejected`.
  final String? accountAccessStatus;

  final DateTime? termsAcceptedAt;
  final String? termsVersion;

  /// Motivo de rechazo admin al solicitar ingreso (aliado).
  final String? accountReviewNote;

  /// Legado en base de datos (`primeros_pedidos_contado_entregados`); ya no usado en reglas de negocio.
  final int? primerosPedidosContadoEntregados;

  /// Legado en base de datos; ya no se usa para cupo en plataforma.
  final double? creditoConsumidoAcumulado;

  /// Legado en base de datos (`credito_preactivado_por_admin`); ya no usado en UI.
  final bool creditoPreactivadoPorAdmin;

  /// B2B Conecta suspendió nuevos pedidos por morosidad (entregas con pago sin aprobar).
  final bool pedidosSuspendidosMorosidad;

  /// Estado / ciudad (Venezuela u otro) para catálogo y pedidos.
  final String? estado;
  final String? ciudad;

  /// Domicilio fiscal / dirección de la empresa (`profiles.direccion`).
  final String? direccion;

  /// Importador: contacto legal — nombre (`profiles.legal_contact_name`).
  final String? legalContactName;

  /// Importador: contacto legal — correo (`profiles.legal_contact_email`).
  final String? legalContactEmail;

  /// Importador: contacto legal — teléfono (`profiles.legal_contact_phone`).
  final String? legalContactPhone;

  /// True si nombre, correo y teléfono legales están completos.
  bool get hasLegalContact {
    final n = legalContactName?.trim();
    final e = legalContactEmail?.trim();
    final p = legalContactPhone?.trim();
    return n != null &&
        n.isNotEmpty &&
        e != null &&
        e.isNotEmpty &&
        p != null &&
        p.isNotEmpty;
  }

  /// Logo del negocio en Storage (`profile-logos/{uid}/...`); opcional.
  final String? logoStoragePath;

  /// Enlace público (p. ej. Google Maps) a la ubicación fiscal; opcional.
  final String? fiscalMapsUrl;

  /// Coordenadas para catálogo por proximidad (GPS aliado o geocodificación de domicilio fiscal).
  final double? latitude;
  final double? longitude;
  final DateTime? locationUpdatedAt;

  /// Promedio 1–5 como proveedor (valoraciones de aliados).
  final double? ratingAvgReceived;
  final int? ratingCountReceived;

  /// Promedio 1–5 sobre las últimas 100 valoraciones (E2.1, catálogo).
  final double? ratingAvgReceivedRolling100;
  final int? ratingCountReceivedRolling100;

  /// Promedios por dimensión bucket_v2 (últ. 100), clave = question id.
  final Map<String, RatingDimensionStatModel> ratingDimensionsReceivedRolling100;

  /// Promedio 1–5 como pagador (valoraciones de importadores; v2 crédito).
  final double? ratingAsPayerAvg;
  final int? ratingAsPayerCount;

  /// Rolling 100 cuando el aliado es valorado por importadores (E2).
  final double? ratingAsPayerAvgRolling100;
  final int? ratingAsPayerCountRolling100;

  /// Dimensiones Comunicación / Pagos (aliado ratee, bucket_v2).
  final Map<String, RatingDimensionStatModel> ratingDimensionsAsPayerRolling100;

  /// Importador: métodos que el aliado puede elegir al pagar (`profiles.accepted_pago_metodos`).
  final List<String>? acceptedPagoMetodos;

  /// Importador: datos de cuenta por método (`profiles.pago_metodo_instrucciones`).
  final Map<String, String> pagoMetodoInstrucciones;

  /// Importador: solo pagos en divisas/USD; sin descuento línea USD en productos.
  final bool pagoSoloDivisas;

  /// `profiles.envio_tipo`. `NO_DEFINIDO` no aparece en la vitrina.
  final String envioTipo;

  /// `profiles.monto_minimo_envio_gratis`.
  final double? montoMinimoEnvioGratis;

  /// `profiles.transportistas_habilitados`.
  final List<String> transportistasHabilitados;

  /// Envío gratis en todos los estados solo si el proveedor lo marcó.
  final bool envioGratisTodos;

  /// Estados donde el envío gratis aplica. Vacío si no hay alcance parcial.
  final List<String> envioGratisEstados;

  /// Piso de compra por importador en REF (`profiles.min_order_amount_ref`). 0 = sin mínimo.
  final double minOrderAmountRef;

  /// Presentación del piso: `ref` o `usd` (`profiles.min_order_currency`).
  final String minOrderCurrency;

  /// Unidades mínimas por pedido (`profiles.min_order_units`).
  /// Null = la plataforma usa 5. Un valor guardado reemplaza ese defecto.
  final int? minOrderUnits;

  /// Mínimo que ve el aliado: el del proveedor, o 5 si no lo configuró.
  int get minOrderUnitsEffective =>
      minOrderUnits != null && minOrderUnits! >= 1 ? minOrderUnits! : 5;

  /// Destacado manual en catálogo (`profiles.catalog_featured_until`).
  final DateTime? catalogFeaturedUntil;

  /// Verificado admin (`profiles.catalog_verified_at`).
  final DateTime? catalogVerifiedAt;

  /// Admin: catálogo público bajo el nombre B2B Conecta.
  final bool catalogPublishAsPlatform;

  /// Admin: segmentar por proveedor tercero en carga masiva / inventario / ajustes.
  final bool sourceSupplierSegmentation;

  /// % efectivo sobre precio base al publicar (administrado por Admin).
  final double platformCatalogMarkupPct;

  /// Override explícito definido por Admin; `null` = hereda el predeterminado global.
  final double? platformCatalogMarkupOverridePct;

  /// Admin: habilita columna opcional de porcentaje en carga masiva CSV/XLSX.
  final bool platformCatalogMarkupBulkColumnEnabled;

  /// Fecha de última actualización administrativa del porcentaje.
  final DateTime? platformCatalogMarkupUpdatedAt;

  bool get hasPlatformCatalogPermissions =>
      catalogPublishAsPlatform || sourceSupplierSegmentation;

  bool get hasMinOrderAmount => minOrderAmountRef > 0;

  bool get isCatalogFeatured {
    final until = catalogFeaturedUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  bool get isCatalogVerified => catalogVerifiedAt != null;

  /// Legado: códigos en perfiles ya no se generan (solo vendedores externos).
  final String? referralCode;

  /// Legado usuario→usuario (`profiles.referred_by_profile_id`).
  final String? referredByProfileId;

  /// Vendedor externo que refirió (`profiles.referred_by_external_id`).
  final String? referredByExternalId;

  /// Datos del vendedor (join admin / opcional).
  final String? referredByExternalName;
  final String? referredByExternalCode;
  final String? referredByExternalPhone;
  final String? referredByExternalEmail;

  final DateTime? referredAt;

  /// Correo de Auth; el owner lo ve en Cuentas y en KYC.
  final String? email;

  /// Propietario de la plataforma. No se muestra como rol en la UI.
  final bool isOwner;

  /// Baja lógica (`profiles.deactivated_at`). No borra `auth.users`.
  final DateTime? deactivatedAt;

  /// `standard` | `entrepreneur` (`profiles.retailer_tier`).
  final String retailerTier;

  final String? entrepreneurStatus;
  final DateTime? entrepreneurRegisteredAt;
  final DateTime? firstPurchaseDeadline;
  final DateTime? kycCompletionDeadline;

  /// Día hábil actual de la ventana de primera compra (1–8), vía admin RPC.
  final int? firstPurchaseBusinessDay;
  final bool hasSeenEntrepreneurWelcome;

  bool get isEntrepreneurRetailer =>
      isAliado &&
      retailerTier.trim().toLowerCase() == RetailerTier.entrepreneur;

  /// Marketplace pausado (caducidad 8 semanas o reactivación pendiente).
  bool get isEntrepreneurMarketplaceLocked =>
      EntrepreneurMarketplaceLock.locksMarketplace(
        isEntrepreneurRetailer: isEntrepreneurRetailer,
        entrepreneurStatus: entrepreneurStatus,
      );

  bool get isEntrepreneurFirstPurchaseLock =>
      EntrepreneurFirstPurchaseProgress.isFirstPurchaseLock(
        entrepreneurStatus: entrepreneurStatus,
        kycCompletionDeadline: kycCompletionDeadline,
      );

  bool get isEntrepreneurFirstPurchaseWarning =>
      isEntrepreneurRetailer &&
      EntrepreneurStatus.isFirstPurchaseWarning(entrepreneurStatus);

  int get entrepreneurFirstPurchaseDayOfEight =>
      EntrepreneurFirstPurchaseProgress.dayOfEight(
        rpcDay: firstPurchaseBusinessDay,
        registeredAt: entrepreneurRegisteredAt,
        createdAt: createdAt,
      );

  bool get needsEntrepreneurWelcome =>
      isEntrepreneurRetailer && !hasSeenEntrepreneurWelcome;

  bool get hasReferralAttribution =>
      (referredByExternalId != null && referredByExternalId!.isNotEmpty) ||
      (referredByProfileId != null && referredByProfileId!.isNotEmpty);

  /// Métodos visibles para aliados según configuración del importador.
  List<String> get effectiveAcceptedPagoMetodos =>
      PagoMetodo.filterByImporterAccepted(
        acceptedPagoMetodos,
        pagoSoloDivisas: pagoSoloDivisas,
      );

  String? pagoInstruccionesFor(String? metodo) =>
      PagoMetodoInstrucciones.forMetodo(pagoMetodoInstrucciones, metodo);

  /// Estado, ciudad y dirección fiscal (domicilio) — requisito para pedidos y perfil completo.
  bool get hasRegisteredLocation {
    final e = estado?.trim();
    final c = ciudad?.trim();
    final d = direccion?.trim();
    return e != null &&
        e.isNotEmpty &&
        c != null &&
        c.isNotEmpty &&
        d != null &&
        d.isNotEmpty;
  }

  /// Enlace «Compartir» de Google Maps u otra URL https al domicilio fiscal (rutas automáticas).
  bool get hasFiscalMapsShareLink {
    final u = fiscalMapsUrl?.trim();
    if (u == null || u.isEmpty) return false;
    final uri = Uri.tryParse(u);
    return uri != null &&
        uri.hasScheme &&
        (uri.scheme == 'http' || uri.scheme == 'https');
  }

  bool get isAliado => role?.trim().toLowerCase() == 'aliado';

  bool get isImportador => role?.trim().toLowerCase() == 'importador';

  bool get isAdministrador => role?.trim().toLowerCase() == 'administrador';

  bool get isDeactivated => deactivatedAt != null;

  bool get hasValidAppRole {
    final r = role?.trim().toLowerCase();
    return r == 'importador' || r == 'aliado' || r == 'administrador';
  }

  /// Perfil listo para entrar al panel principal (post login).
  /// El acceso `active` manda el admin: no se vuelve al registro inicial
  /// si falta Maps u otro campo añadido después.
  bool get isReadyForMainApp {
    if (!hasValidAppRole) return false;
    if (requiresTermsAcceptance && !hasAcceptedCurrentTerms) return false;
    if (!hasActiveAccountAccess) return false;
    return true;
  }

  /// Aliado o mayorista en revisión / rechazado (no borrador ni activo).
  bool get needsPendingReviewScreen {
    if ((!isAliado && !isImportador) || hasActiveAccountAccess) return false;
    final access = accountAccessStatus?.trim();
    return access != null &&
        access.isNotEmpty &&
        access != AccountAccessStatus.draft;
  }

  /// Alias legado.
  bool get needsAliadoPendingReviewScreen => needsPendingReviewScreen;

  /// Aliados e importadores deben aceptar términos vigentes.
  bool get requiresTermsAcceptance => isAliado || isImportador;

  bool get hasActiveAccountAccess => AccountAccessStatus.allowsAppAccess(
        role: role,
        accountAccessStatus: accountAccessStatus,
        deactivatedAt: deactivatedAt,
      );

  bool get hasAcceptedCurrentTerms {
    final v = termsVersion?.trim();
    return termsAcceptedAt != null &&
        v != null &&
        v.isNotEmpty &&
        v == TermsConfig.currentVersion;
  }

  /// Datos mínimos para considerar el perfil listo (catálogo / RLS).
  bool get isComplete {
    final r = role?.trim().toLowerCase();
    final hasRole = r == 'importador' ||
        r == 'aliado' ||
        r == 'administrador';
    final base = businessName != null &&
        businessName!.trim().isNotEmpty &&
        rif != null &&
        rif!.trim().isNotEmpty &&
        hasRole;
    if (!base) return false;
    if (r == 'administrador') return true;
    if (!hasRegisteredLocation) return false;
    // Maps y contacto legal: obligatorios para enviar el registro inicial.
    // Cuentas ya activas no vuelven al onboarding por esos campos.
    if (!hasActiveAccountAccess) {
      if (r == 'importador' || r == 'aliado') {
        if (!hasFiscalMapsShareLink) return false;
      }
      if (r == 'importador' && !hasLegalContact) return false;
    }
    return true;
  }

  /// Adjunta el correo de Auth (p. ej. desde `owner_list_profiles`).
  ProfileModel withAuthEmail(String? value) {
    final next = value?.trim();
    if (next == null || next.isEmpty || next == email) return this;
    return ProfileModel(
      id: id,
      businessName: businessName,
      rif: rif,
      cedula: cedula,
      role: role,
      phone: phone,
      createdAt: createdAt,
      creditScore: creditScore,
      creditLimit: creditLimit,
      kycStatus: kycStatus,
      accountAccessStatus: accountAccessStatus,
      termsAcceptedAt: termsAcceptedAt,
      termsVersion: termsVersion,
      accountReviewNote: accountReviewNote,
      primerosPedidosContadoEntregados: primerosPedidosContadoEntregados,
      creditoConsumidoAcumulado: creditoConsumidoAcumulado,
      creditoPreactivadoPorAdmin: creditoPreactivadoPorAdmin,
      pedidosSuspendidosMorosidad: pedidosSuspendidosMorosidad,
      estado: estado,
      ciudad: ciudad,
      direccion: direccion,
      legalContactName: legalContactName,
      legalContactEmail: legalContactEmail,
      legalContactPhone: legalContactPhone,
      logoStoragePath: logoStoragePath,
      fiscalMapsUrl: fiscalMapsUrl,
      latitude: latitude,
      longitude: longitude,
      locationUpdatedAt: locationUpdatedAt,
      ratingAvgReceived: ratingAvgReceived,
      ratingCountReceived: ratingCountReceived,
      ratingAvgReceivedRolling100: ratingAvgReceivedRolling100,
      ratingCountReceivedRolling100: ratingCountReceivedRolling100,
      ratingDimensionsReceivedRolling100: ratingDimensionsReceivedRolling100,
      ratingAsPayerAvg: ratingAsPayerAvg,
      ratingAsPayerCount: ratingAsPayerCount,
      ratingAsPayerAvgRolling100: ratingAsPayerAvgRolling100,
      ratingAsPayerCountRolling100: ratingAsPayerCountRolling100,
      ratingDimensionsAsPayerRolling100: ratingDimensionsAsPayerRolling100,
      acceptedPagoMetodos: acceptedPagoMetodos,
      pagoMetodoInstrucciones: pagoMetodoInstrucciones,
      pagoSoloDivisas: pagoSoloDivisas,
      minOrderAmountRef: minOrderAmountRef,
      minOrderCurrency: minOrderCurrency,
      minOrderUnits: minOrderUnits,
      catalogFeaturedUntil: catalogFeaturedUntil,
      catalogVerifiedAt: catalogVerifiedAt,
      catalogPublishAsPlatform: catalogPublishAsPlatform,
      sourceSupplierSegmentation: sourceSupplierSegmentation,
      referralCode: referralCode,
      referredByProfileId: referredByProfileId,
      retailerTier: retailerTier,
      entrepreneurStatus: entrepreneurStatus,
      entrepreneurRegisteredAt: entrepreneurRegisteredAt,
      firstPurchaseDeadline: firstPurchaseDeadline,
      kycCompletionDeadline: kycCompletionDeadline,
      firstPurchaseBusinessDay: firstPurchaseBusinessDay,
      hasSeenEntrepreneurWelcome: hasSeenEntrepreneurWelcome,
      referredByExternalId: referredByExternalId,
      referredByExternalName: referredByExternalName,
      referredByExternalCode: referredByExternalCode,
      referredByExternalPhone: referredByExternalPhone,
      referredByExternalEmail: referredByExternalEmail,
      referredAt: referredAt,
      email: next,
      isOwner: isOwner,
      deactivatedAt: deactivatedAt,
    );
  }

  factory ProfileModel.fromJson(Map<String, dynamic> json) {
    double? cl;
    final clRaw = json['credit_limit'];
    if (clRaw is num) {
      cl = clRaw.toDouble();
    } else if (clRaw != null) {
      cl = double.tryParse(clRaw.toString());
    }
    int? cs;
    final csRaw = json['credit_score'];
    if (csRaw is int) {
      cs = csRaw;
    } else if (csRaw != null) {
      cs = int.tryParse(csRaw.toString());
    }
    int? pce;
    final pceRaw = json['primeros_pedidos_contado_entregados'];
    if (pceRaw is int) {
      pce = pceRaw;
    } else if (pceRaw != null) {
      pce = int.tryParse(pceRaw.toString());
    }
    double? cca;
    final ccaRaw = json['credito_consumido_acumulado'];
    if (ccaRaw is num) {
      cca = ccaRaw.toDouble();
    } else if (ccaRaw != null) {
      cca = double.tryParse(ccaRaw.toString());
    }

    final cpaRaw = json['credito_preactivado_por_admin'];
    final cpa = cpaRaw is bool
        ? cpaRaw
        : (cpaRaw?.toString().toLowerCase() == 'true');

    final psmRaw = json['pedidos_suspendidos_morosidad'];
    final psm = psmRaw is bool
        ? psmRaw
        : (psmRaw?.toString().toLowerCase() == 'true');

    return ProfileModel(
      id: json['id']?.toString() ?? '',
      businessName: _text(json['business_name']),
      rif: _text(json['rif']),
      cedula: _text(json['cedula']),
      role: _text(json['role']),
      phone: _text(json['phone']),
      retailerTier: _text(json['retailer_tier']) ?? RetailerTier.standard,
      entrepreneurStatus: _text(json['entrepreneur_status']),
      entrepreneurRegisteredAt: json['entrepreneur_registered_at'] != null
          ? DateTime.tryParse(json['entrepreneur_registered_at'].toString())
          : null,
      firstPurchaseDeadline: json['first_purchase_deadline'] != null
          ? DateTime.tryParse(json['first_purchase_deadline'].toString())
          : null,
      kycCompletionDeadline: json['kyc_completion_deadline'] != null
          ? DateTime.tryParse(json['kyc_completion_deadline'].toString())
          : null,
      firstPurchaseBusinessDay: () {
        final raw = json['first_purchase_business_day'];
        if (raw is int) return raw;
        return int.tryParse(raw?.toString() ?? '');
      }(),
      hasSeenEntrepreneurWelcome: _parseBool(json['has_seen_entrepreneur_welcome']),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      creditScore: cs,
      creditLimit: cl,
      kycStatus: _text(json['kyc_status']),
      accountAccessStatus: _text(json['account_access_status']),
      termsAcceptedAt: json['terms_accepted_at'] != null
          ? DateTime.tryParse(json['terms_accepted_at'].toString())
          : null,
      termsVersion: _text(json['terms_version']),
      accountReviewNote: _text(json['account_review_note']),
      primerosPedidosContadoEntregados: pce,
      creditoConsumidoAcumulado: cca,
      creditoPreactivadoPorAdmin: cpa,
      pedidosSuspendidosMorosidad: psm,
      estado: _text(json['estado']),
      ciudad: _text(json['ciudad']),
      direccion: _text(json['direccion']),
      legalContactName: _text(json['legal_contact_name']) ??
          _text(json['legal_reference']),
      legalContactEmail: _text(json['legal_contact_email']),
      legalContactPhone: _text(json['legal_contact_phone']),
      logoStoragePath: _text(json['logo_storage_path']),
      fiscalMapsUrl: _text(json['fiscal_maps_url']),
      latitude: _asDoubleNullable(json['latitude']),
      longitude: _asDoubleNullable(json['longitude']),
      locationUpdatedAt: json['location_updated_at'] != null
          ? DateTime.tryParse(json['location_updated_at'].toString())
          : null,
      ratingAvgReceived: _asDoubleNullable(json['rating_avg_received']),
      ratingCountReceived: _asIntNullable(json['rating_count_received']),
      ratingAvgReceivedRolling100:
          _asDoubleNullable(json['rating_avg_received_rolling100']),
      ratingCountReceivedRolling100:
          _asIntNullable(json['rating_count_received_rolling100']),
      ratingDimensionsReceivedRolling100:
          RatingDimensionStatModel.mapFromProfileJson(
        json['rating_dimensions_received_rolling100'],
      ),
      ratingAsPayerAvg: _asDoubleNullable(json['rating_as_payer_avg']),
      ratingAsPayerCount: _asIntNullable(json['rating_as_payer_count']),
      ratingAsPayerAvgRolling100:
          _asDoubleNullable(json['rating_as_payer_avg_rolling100']),
      ratingAsPayerCountRolling100:
          _asIntNullable(json['rating_as_payer_count_rolling100']),
      ratingDimensionsAsPayerRolling100:
          RatingDimensionStatModel.mapFromProfileJson(
        json['rating_dimensions_as_payer_rolling100'],
      ),
      acceptedPagoMetodos: parseStringList(json['accepted_pago_metodos']),
      pagoMetodoInstrucciones:
          PagoMetodoInstrucciones.parseMap(json['pago_metodo_instrucciones']),
      pagoSoloDivisas: _parseBool(json['pago_solo_divisas']),
      envioTipo: EnvioPolitica.normalize(json['envio_tipo']),
      montoMinimoEnvioGratis:
          _asDoubleNullable(json['monto_minimo_envio_gratis']),
      transportistasHabilitados:
          EnvioPolitica.parseNombres(json['transportistas_habilitados']),
      envioGratisTodos: _parseBool(json['envio_gratis_todos']),
      envioGratisEstados:
          EnvioPolitica.parseNombres(json['envio_gratis_estados']),
      minOrderAmountRef: _asDoubleNullable(json['min_order_amount_ref']) ?? 0,
      minOrderCurrency: _text(json['min_order_currency']) ?? 'ref',
      minOrderUnits: _positiveIntOrNull(json['min_order_units']),
      catalogFeaturedUntil: json['catalog_featured_until'] != null
          ? DateTime.tryParse(json['catalog_featured_until'].toString())
          : null,
      catalogVerifiedAt: json['catalog_verified_at'] != null
          ? DateTime.tryParse(json['catalog_verified_at'].toString())
          : null,
      catalogPublishAsPlatform: _parseBool(json['catalog_publish_as_platform']),
      sourceSupplierSegmentation:
          _parseBool(json['source_supplier_segmentation']),
      platformCatalogMarkupPct:
          (_asDoubleNullable(json['platform_catalog_markup_pct']) ?? 0)
              .clamp(0, 500)
              .toDouble(),
      platformCatalogMarkupOverridePct:
          _asDoubleNullable(json['platform_catalog_markup_override_pct'])
              ?.clamp(0, 500)
              .toDouble(),
      platformCatalogMarkupBulkColumnEnabled: _parseBool(
        json['platform_catalog_markup_bulk_column_enabled'],
      ),
      platformCatalogMarkupUpdatedAt:
          json['platform_catalog_markup_updated_at'] != null
              ? DateTime.tryParse(
                  json['platform_catalog_markup_updated_at'].toString(),
                )
              : null,
      referralCode: _text(json['referral_code']),
      referredByProfileId: _text(json['referred_by_profile_id']),
      referredByExternalId: _text(json['referred_by_external_id']),
      referredByExternalName: _text(
        _nestedExternal(json)?['full_name'] ?? json['referred_by_external_name'],
      ),
      referredByExternalCode: _text(
        _nestedExternal(json)?['code'] ?? json['referred_by_external_code'],
      ),
      referredByExternalPhone: _text(
        _nestedExternal(json)?['phone'] ?? json['referred_by_external_phone'],
      ),
      referredByExternalEmail: _text(
        _nestedExternal(json)?['email'] ?? json['referred_by_external_email'],
      ),
      referredAt: json['referred_at'] != null
          ? DateTime.tryParse(json['referred_at'].toString())
          : null,
      email: _text(json['email']),
      isOwner: _parseBool(json['is_owner']),
      deactivatedAt: json['deactivated_at'] != null
          ? DateTime.tryParse(json['deactivated_at'].toString())
          : null,
    );
  }

  static Map<String, dynamic>? _nestedExternal(Map<String, dynamic> json) {
    final raw = json['external_referrers'] ?? json['referred_external'];
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    return null;
  }

  static bool _parseBool(dynamic raw) {
    if (raw is bool) return raw;
    return raw?.toString().toLowerCase() == 'true';
  }

  static List<String>? parseStringList(dynamic raw) {
    if (raw == null) return null;
    if (raw is List) {
      final out = raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      return out.isEmpty ? null : out;
    }
    return null;
  }

  static int? _asIntNullable(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString());
  }

  static int? _positiveIntOrNull(dynamic v) {
    final n = _asIntNullable(v);
    if (n == null || n < 1) return null;
    return n;
  }

  static double? _asDoubleNullable(dynamic v) {
    if (v == null || v is bool) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  static String? _text(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }
}
