import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/core/notifications/in_app_notification_model.dart';
import 'package:motolink_pro_app/core/notifications/notifications_service.dart';
import 'package:motolink_pro_app/features/admin/admin_service.dart';
import 'package:motolink_pro_app/features/admin/incomplete_signup_row.dart';
import 'package:motolink_pro_app/features/admin/admin_user_activity_row_model.dart';
import 'package:motolink_pro_app/features/admin/user_presence.dart';
import 'package:motolink_pro_app/features/catalog/importer_daily_store_notice.dart';
import 'package:motolink_pro_app/features/catalog/aliado_catalog_categories.dart';
import 'package:motolink_pro_app/features/catalog/catalog_filters.dart';
import 'package:motolink_pro_app/features/catalog/catalog_service.dart';
import 'package:motolink_pro_app/features/catalog/importer_store_profile.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/promo_campaign_model.dart';
import 'package:motolink_pro_app/features/commissions/commission_collected_income_report.dart';
import 'package:motolink_pro_app/features/commissions/commission_settlement_document_type.dart';
import 'package:motolink_pro_app/features/commissions/commission_settlement_model.dart';
import 'package:motolink_pro_app/features/commissions/commission_volume_tiers.dart';
import 'package:motolink_pro_app/features/commissions/commissions_service.dart';
import 'package:motolink_pro_app/features/commissions/importer_commission_volume_context.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import/catalog_import_mapping.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import/catalog_import_result.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import_validator.dart';
import 'package:motolink_pro_app/features/inventory/importer_sales_snapshot.dart';
import 'package:motolink_pro_app/features/inventory/inventory_service.dart';
import 'package:motolink_pro_app/features/inventory/product_delete_result.dart';
import 'package:motolink_pro_app/features/inventory/product_image_bulk_result.dart';
import 'package:motolink_pro_app/features/inventory/product_images.dart';
import 'package:motolink_pro_app/features/kyc/admin_aliado_morosidad_flag.dart';
import 'package:motolink_pro_app/features/kyc/kyc_approved_aliado_model.dart';
import 'package:motolink_pro_app/features/kyc/kyc_service.dart';
import 'package:motolink_pro_app/features/kyc/profile_document_model.dart';
import 'package:motolink_pro_app/features/logistics/carrier_flete_pago_modo.dart';
import 'package:motolink_pro_app/features/logistics/importer_carrier_driver_model.dart';
import 'package:motolink_pro_app/features/logistics/importer_carrier_model.dart';
import 'package:motolink_pro_app/features/logistics/importer_pickup_location_model.dart';
import 'package:motolink_pro_app/features/logistics/logistics_service.dart';
import 'package:motolink_pro_app/features/orders/shared/order_message_audience.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_message_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/payments/aliado_pago_frecuente_model.dart';
import 'package:motolink_pro_app/features/payments/payments_service.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/profile/profile_service.dart';
import 'package:motolink_pro_app/features/referrals/admin_referral_row_model.dart';
import 'package:motolink_pro_app/features/referrals/external_referrer_model.dart';
import 'package:motolink_pro_app/features/referrals/referrals_service.dart';
import 'package:motolink_pro_app/features/reputation/admin_order_rating_row_model.dart';
import 'package:motolink_pro_app/features/reputation/aliado_received_rating_model.dart';
import 'package:motolink_pro_app/features/reputation/importador_received_rating_model.dart';
import 'package:motolink_pro_app/features/reputation/rating_questionnaire_model.dart';
import 'package:motolink_pro_app/features/reputation/reputation_service.dart';
import 'package:motolink_pro_app/features/reputation/reputation_weekly_snapshot_model.dart';
import 'package:motolink_pro_app/features/support/support_service.dart';
import 'package:motolink_pro_app/features/support/support_ticket_message_model.dart';
import 'package:motolink_pro_app/features/support/support_ticket_model.dart';

export 'package:motolink_pro_app/core/notifications/notifications_service.dart'
    show NotificationOrderSummary;
export 'package:motolink_pro_app/features/inventory/inventory_service.dart'
    show InventoryMetrics;
export 'package:motolink_pro_app/features/inventory/importer_sales_snapshot.dart'
    show ImporterSalesSnapshot, ImporterSalesProductPage;

/// Compatibility facade. New code should call the domain service directly
/// (`OrdersService`, `CatalogService`, …). Existing `SupabaseService.*` calls
/// keep working.
class SupabaseService {
  SupabaseService._();

  static String? get currentUserId => SupabaseAccess.currentUserId;

  static bool get isLocalSupabase => SupabaseAccess.isLocalSupabase;

  static double get logisticFeeRate => PaymentsService.logisticFeeRate;

  static double calculateAliadoUnitPrice(double precioUnitarioProveedor) =>
      PaymentsService.calculateAliadoUnitPrice(precioUnitarioProveedor);

  static Future<void> unsubscribeChannel(RealtimeChannel? channel) =>
      SupabaseAccess.unsubscribeChannel(channel);

  static Future<List<InAppNotificationModel>> fetchMyNotifications({
    int limit = 100,
  }) =>
      NotificationsService.fetchMyNotifications(limit: limit);

  static Future<void> markNotificationAsRead(String notificationId) =>
      NotificationsService.markNotificationAsRead(notificationId);

  static Future<void> markAllNotificationsAsRead() =>
      NotificationsService.markAllNotificationsAsRead();

  static Future<void> markNotificationsReadForRelatedOrder(
    String transactionRequestId, {
    String? audience,
  }) =>
      NotificationsService.markNotificationsReadForRelatedOrder(
        transactionRequestId,
        audience: audience,
      );

  static Future<void> deleteOldNotifications({
    int olderThanDays = 30,
    bool onlyRead = true,
  }) =>
      NotificationsService.deleteOldNotifications(
          olderThanDays: olderThanDays, onlyRead: onlyRead);

  static Future<void> deleteNotificationsByIds(List<String> notificationIds) =>
      NotificationsService.deleteNotificationsByIds(notificationIds);

  static Future<void> deleteAllMyNotifications() =>
      NotificationsService.deleteAllMyNotifications();

  static Future<void> deleteMyNotificationsByTypes(List<String> types) =>
      NotificationsService.deleteMyNotificationsByTypes(types);

  static Future<TransactionRequestModel?> fetchTransactionRequestById(
    String requestId,
  ) =>
      OrdersService.fetchTransactionRequestById(requestId);

  static Future<List<TransactionRequestModel>>
      fetchCheckoutGroupLinesForTransactionRequest(String requestId) =>
          OrdersService.fetchCheckoutGroupLinesForTransactionRequest(requestId);

  static Future<Map<String, NotificationOrderSummary>>
      fetchNotificationOrderSummariesByRequestIds(
    List<String> requestIds,
  ) =>
          NotificationsService.fetchNotificationOrderSummariesByRequestIds(
              requestIds);

  static RealtimeChannel subscribeToMyNotifications({
    required void Function(InAppNotificationModel notification) onInsert,
    void Function(InAppNotificationModel notification)? onUpdate,
    void Function(String notificationId)? onDelete,
  }) =>
      NotificationsService.subscribeToMyNotifications(
        onInsert: onInsert,
        onUpdate: onUpdate,
        onDelete: onDelete,
      );

  static RealtimeChannel subscribeToTransactionRequestMessages({
    required String transactionRequestId,
    required void Function() onInsert,
    String? audience,
  }) =>
      OrdersService.subscribeToTransactionRequestMessages(
        transactionRequestId: transactionRequestId,
        onInsert: onInsert,
        audience: audience,
      );

  static RealtimeChannel subscribeToMyProfileAccess({
    required void Function() onAccessActive,
  }) =>
      ProfileService.subscribeToMyProfileAccess(onAccessActive: onAccessActive);

  static Future<ProfileModel?> fetchMyProfile() =>
      ProfileService.fetchMyProfile();

  static Future<String?> fetchProfileBusinessName(String profileId) =>
      ProfileService.fetchProfileBusinessName(profileId);

  static Future<ProfileModel?> fetchProfileById(String profileId) =>
      ProfileService.fetchProfileById(profileId);

  static Future<void> updateMyGeolocation({
    required double latitude,
    required double longitude,
  }) =>
      ProfileService.updateMyGeolocation(
          latitude: latitude, longitude: longitude);

  static String? normalizeHttpUrl(String? raw) =>
      ProfileService.normalizeHttpUrl(raw);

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
  }) =>
      ProfileService.upsertMyProfile(
          businessName: businessName,
          rif: rif,
          role: role,
          phone: phone,
          estado: estado,
          ciudad: ciudad,
          direccion: direccion,
          fiscalMapsUrl: fiscalMapsUrl,
          legalContactName: legalContactName,
          legalContactEmail: legalContactEmail,
          legalContactPhone: legalContactPhone,
          minOrderAmountRef: minOrderAmountRef,
          minOrderCurrency: minOrderCurrency,
          updateMinimumOrder: updateMinimumOrder);

  static String profileSaveErrorMessage(Object error) =>
      ProfileService.profileSaveErrorMessage(error);

  static Future<void> importadorSetAcceptedPagoMetodos(
    List<String> metodos,
  ) =>
      PaymentsService.importadorSetAcceptedPagoMetodos(metodos);

  static Future<void> importadorSetPagoSoloDivisas(bool enabled) =>
      PaymentsService.importadorSetPagoSoloDivisas(enabled);

  static Future<int> importadorBulkSetUsdPaymentDiscount({
    required double pct,
    required String scope,
  }) =>
      InventoryService.importadorBulkSetUsdPaymentDiscount(
          pct: pct, scope: scope);

  static Future<CatalogImportResult> importadorBulkUpsertProducts({
    required List<CatalogImportNormalizedRow> rows,
    CatalogImportOptions options = const CatalogImportOptions(),
  }) =>
      InventoryService.importadorBulkUpsertProducts(
          rows: rows, options: options);

  static Future<CatalogImportResult> runFlexibleCatalogImport({
    required List<CatalogImportParseBatch> batches,
    CatalogImportOptions options = const CatalogImportOptions(),
  }) =>
      InventoryService.runFlexibleCatalogImport(
          batches: batches, options: options);

  static Future<void> importadorSetPagoMetodoInstrucciones(
    Map<String, String> instrucciones,
  ) =>
      PaymentsService.importadorSetPagoMetodoInstrucciones(instrucciones);

  static Future<List<AliadoPagoFrecuenteModel>>
      fetchAliadoPagoFrecuenteImportador(String importadorId) =>
          PaymentsService.fetchAliadoPagoFrecuenteImportador(importadorId);

  static Future<String> createSignedUrlForProfileLogo(String storagePath) =>
      ProfileService.createSignedUrlForProfileLogo(storagePath);

  static Future<void> uploadMyProfileLogo({
    required Uint8List bytes,
    required String fileExtension,
  }) =>
      ProfileService.uploadMyProfileLogo(
          bytes: bytes, fileExtension: fileExtension);

  static Future<void> clearMyProfileLogo() =>
      ProfileService.clearMyProfileLogo();

  static Future<List<ImporterOption>> fetchImporterOptions({
    bool maskCommercialIdentity = false,
  }) =>
      CatalogService.fetchImporterOptions(
        maskCommercialIdentity: maskCommercialIdentity,
      );

  static Future<Set<String>> fetchPublishedCatalogOwnerIds() =>
      CatalogService.fetchPublishedCatalogOwnerIds();

  static Future<List<PartModel>> fetchAdminPublishedCatalog({
    required String importerId,
    int limit = 40,
    int offset = 0,
  }) =>
      CatalogService.fetchAdminPublishedCatalog(
        importerId: importerId,
        limit: limit,
        offset: offset,
      );

  static Future<int> countAdminPublishedCatalog({
    required String importerId,
  }) =>
      CatalogService.countAdminPublishedCatalog(importerId: importerId);

  static Future<int> fetchProductsCount({CatalogFilters? filters}) =>
      CatalogService.fetchProductsCount(filters: filters);

  static Future<ImporterStoreProfile?> fetchImporterStoreProfile(
    String importerId,
  ) =>
      CatalogService.fetchImporterStoreProfile(importerId);

  static Future<List<String>> fetchImporterStoreCategories(String importerId) =>
      CatalogService.fetchImporterStoreCategories(importerId);

  static Future<List<String>> fetchAliadoCatalogCategories() =>
      CatalogService.fetchAliadoCatalogCategories();

  static Future<List<WebCatalogStockItem>> fetchWebCatalogStockIndex() =>
      CatalogService.fetchWebCatalogStockIndex();

  static Future<PartModel?> fetchVisibleImporterStoreProduct({
    required String importerId,
    required String productId,
  }) =>
      CatalogService.fetchVisibleImporterStoreProduct(
        importerId: importerId,
        productId: productId,
      );

  static Future<List<PartModel>> fetchVisibleImporterStoreProducts({
    required String importerId,
    required List<String> productIds,
    bool includeBelowIndividualMinimum = false,
  }) =>
      CatalogService.fetchVisibleImporterStoreProducts(
        importerId: importerId,
        productIds: productIds,
        includeBelowIndividualMinimum: includeBelowIndividualMinimum,
      );

  static Future<InventoryMetrics> fetchMyInventoryMetrics() =>
      InventoryService.fetchMyInventoryMetrics();

  static Future<ImporterSalesSnapshot> fetchMySalesSnapshot({int days = 30}) =>
      InventoryService.fetchMySalesSnapshot(days: days);

  static Future<ImporterSalesProductPage> fetchMySalesProductPage({
    required String kind,
    int days = 30,
    String? search,
    int limit = 25,
    int offset = 0,
  }) =>
      InventoryService.fetchMySalesProductPage(
        kind: kind,
        days: days,
        search: search,
        limit: limit,
        offset: offset,
      );

  static Future<DateTime?> adminSetImporterCatalogFeatured({
    required String importadorId,
    required int days,
  }) =>
      CatalogService.adminSetImporterCatalogFeatured(
        importadorId: importadorId,
        days: days,
      );

  static Future<DateTime?> adminSetImporterCatalogVerified({
    required String importadorId,
    required bool verified,
  }) =>
      CatalogService.adminSetImporterCatalogVerified(
        importadorId: importadorId,
        verified: verified,
      );

  static Future<void> adminSetImporterPlatformCatalogPermissions({
    required String importadorId,
    required bool publishAsPlatform,
    required bool sourceSegmentation,
  }) =>
      CatalogService.adminSetImporterPlatformCatalogPermissions(
        importadorId: importadorId,
        publishAsPlatform: publishAsPlatform,
        sourceSegmentation: sourceSegmentation,
      );

  static Future<List<ImporterSalesSnapshot>> adminListImporterSalesSnapshots({
    int days = 30,
    int? limit,
    int offset = 0,
  }) =>
      CatalogService.adminListImporterSalesSnapshots(
        days: days,
        limit: limit,
        offset: offset,
      );

  static Future<int> countMyInventory({
    String? searchQuery,
    String? category,
    String? sourceSupplierName,
    bool onlyLowStock = false,
    bool onlyOutOfStock = false,
    bool onlyInStock = false,
    bool onlyInactive = false,
    bool onlyActive = false,
    ProductPhotoListFilter photoFilter = ProductPhotoListFilter.all,
  }) =>
      InventoryService.countMyInventory(
        searchQuery: searchQuery,
        category: category,
        sourceSupplierName: sourceSupplierName,
        onlyLowStock: onlyLowStock,
        onlyOutOfStock: onlyOutOfStock,
        onlyInStock: onlyInStock,
        onlyInactive: onlyInactive,
        onlyActive: onlyActive,
        photoFilter: photoFilter,
      );

  static Future<List<PartModel>> fetchMyInventory({
    int limit = 200,
    int offset = 0,
    String? searchQuery,
    String? category,
    String? sourceSupplierName,
    bool onlyLowStock = false,
    bool onlyOutOfStock = false,
    bool onlyInStock = false,
    bool onlyInactive = false,
    bool onlyActive = false,
    ProductPhotoListFilter photoFilter = ProductPhotoListFilter.all,
  }) =>
      InventoryService.fetchMyInventory(
          limit: limit,
          offset: offset,
          searchQuery: searchQuery,
          category: category,
          sourceSupplierName: sourceSupplierName,
          onlyLowStock: onlyLowStock,
          onlyOutOfStock: onlyOutOfStock,
          onlyInStock: onlyInStock,
          onlyInactive: onlyInactive,
          onlyActive: onlyActive,
          photoFilter: photoFilter);

  static Future<Map<String, dynamic>?> fetchProductDiscountRulesById(
    String productId,
  ) =>
      InventoryService.fetchProductDiscountRulesById(productId);

  static Future<String?> findProductIdByOwnerSku(String sku) =>
      InventoryService.findProductIdByOwnerSku(sku);

  static Future<void> setProductActive({
    required String productId,
    required bool isActive,
  }) =>
      InventoryService.setProductActive(
          productId: productId, isActive: isActive);

  static Future<void> setProductsActiveBulk({
    required List<String> productIds,
    required bool isActive,
  }) =>
      InventoryService.setProductsActiveBulk(
          productIds: productIds, isActive: isActive);

  static Future<ProductDeleteBatchResult> deleteProduct({
    required String productId,
    String? label,
  }) =>
      InventoryService.deleteProduct(productId: productId, label: label);

  static Future<ProductDeleteBatchResult> deleteProductsBulk({
    required List<String> productIds,
    Map<String, String>? labelsById,
  }) =>
      InventoryService.deleteProductsBulk(
        productIds: productIds,
        labelsById: labelsById,
      );

  static Future<String> uploadProductImage({
    required Uint8List bytes,
    required String fileExtension,
    String? productId,
    int? slot,
  }) =>
      InventoryService.uploadProductImage(
          bytes: bytes,
          fileExtension: fileExtension,
          productId: productId,
          slot: slot);

  static Future<String> insertProduct({
    required String sku,
    required String name,
    String? description,
    required double priceUsd,
    double? salePriceUsd,
    Map<String, dynamic>? discountRules,
    required int stock,
    int minOrderQty = 1,
    String? category,
    String? compatibility,
    String? imageUrl,
    List<String>? imageUrls,
    bool isActive = true,
    bool hasWarranty = false,
    Map<String, dynamic>? customFields,
    String? sourceSupplierName,
  }) =>
      InventoryService.insertProduct(
          sku: sku,
          name: name,
          description: description,
          priceUsd: priceUsd,
          salePriceUsd: salePriceUsd,
          discountRules: discountRules,
          stock: stock,
          minOrderQty: minOrderQty,
          category: category,
          compatibility: compatibility,
          imageUrl: imageUrl,
          imageUrls: imageUrls,
          isActive: isActive,
          hasWarranty: hasWarranty,
          customFields: customFields,
          sourceSupplierName: sourceSupplierName);

  static Future<void> updateProduct({
    required String productId,
    required String sku,
    required String name,
    String? description,
    required double priceUsd,
    double? salePriceUsd,
    bool clearSalePrice = false,
    Map<String, dynamic>? discountRules,
    bool clearDiscountRules = false,
    required int stock,
    int minOrderQty = 1,
    String? category,
    String? compatibility,
    String? imageUrl,
    List<String>? imageUrls,
    required bool isActive,
    bool hasWarranty = false,
    Map<String, dynamic>? customFields,
    bool clearCustomFields = false,
    String? sourceSupplierName,
    bool clearSourceSupplierName = false,
  }) =>
      InventoryService.updateProduct(
          productId: productId,
          sku: sku,
          name: name,
          description: description,
          priceUsd: priceUsd,
          salePriceUsd: salePriceUsd,
          clearSalePrice: clearSalePrice,
          discountRules: discountRules,
          clearDiscountRules: clearDiscountRules,
          stock: stock,
          minOrderQty: minOrderQty,
          category: category,
          compatibility: compatibility,
          imageUrl: imageUrl,
          imageUrls: imageUrls,
          isActive: isActive,
          hasWarranty: hasWarranty,
          customFields: customFields,
          clearCustomFields: clearCustomFields,
          sourceSupplierName: sourceSupplierName,
          clearSourceSupplierName: clearSourceSupplierName);

  static Future<void> setProductImageUrls({
    required String productId,
    required List<String> imageUrls,
  }) =>
      InventoryService.setProductImageUrls(
          productId: productId, imageUrls: imageUrls);

  static Future<Map<String, ProductSkuImageIndexEntry>>
      fetchMyInventorySkuImageIndex({
    int? limit,
  }) =>
          InventoryService.fetchMyInventorySkuImageIndex(limit: limit);

  static Future<ProductImageBulkResult> importadorBulkSetProductImages({
    required List<Map<String, dynamic>> rows,
  }) =>
      InventoryService.importadorBulkSetProductImages(rows: rows);

  static Future<void> updateProductPriceAndStock({
    required String productId,
    required double priceUsd,
    required int stock,
    double? salePriceUsd,
    bool clearSalePrice = false,
    Map<String, dynamic>? discountRules,
    bool clearDiscountRules = false,
    bool? hasWarranty,
  }) =>
      InventoryService.updateProductPriceAndStock(
          productId: productId,
          priceUsd: priceUsd,
          stock: stock,
          salePriceUsd: salePriceUsd,
          clearSalePrice: clearSalePrice,
          discountRules: discountRules,
          clearDiscountRules: clearDiscountRules,
          hasWarranty: hasWarranty);

  static Future<List<TransactionRequestModel>> fetchMyTransactionRequests() =>
      OrdersService.fetchMyTransactionRequests();

  static Future<List<TransactionRequestModel>>
      fetchMyPedidosActivosYCerradosForAliado() =>
          OrdersService.fetchMyPedidosActivosYCerradosForAliado();

  static Future<List<TransactionRequestModel>>
      fetchValidatedTransactionRequestsForImporter() =>
          OrdersService.fetchValidatedTransactionRequestsForImporter();

  static Future<List<TransactionRequestModel>>
      fetchActiveTransactionRequestsForImporter() =>
          OrdersService.fetchActiveTransactionRequestsForImporter();

  static Future<List<TransactionRequestModel>>
      fetchSubOrderSlicesForImporterUnified() =>
          OrdersService.fetchSubOrderSlicesForImporterUnified();

  static Future<List<TransactionRequestModel>>
      fetchUnifiedTransactionRequestsForImporter() =>
          OrdersService.fetchUnifiedTransactionRequestsForImporter();

  static Future<List<TransactionRequestModel>>
      fetchValidatedTransactionRequestsForProduct(String productId) =>
          OrdersService.fetchValidatedTransactionRequestsForProduct(productId);

  static Future<List<TransactionRequestModel>>
      fetchTransactionRequestsForAdmin() =>
          OrdersService.fetchTransactionRequestsForAdmin();

  static Future<List<TransactionRequestModel>>
      fetchActiveTransactionRequestsForAdmin() =>
          OrdersService.fetchActiveTransactionRequestsForAdmin();

  static Future<List<TransactionRequestModel>>
      fetchClosedTransactionRequestsForAdmin() =>
          OrdersService.fetchClosedTransactionRequestsForAdmin();

  static Future<List<TransactionRequestModel>>
      fetchUnifiedTransactionRequestsForAdmin() =>
          OrdersService.fetchUnifiedTransactionRequestsForAdmin();

  static Future<List<TransactionRequestModel>>
      fetchTransactionRequestsForAdminReport({
    required DateTime createdFromLocal,
    required DateTime createdToLocal,
    List<String>? statuses,
    String? ownerId,
    int limit = 2500,
  }) =>
          OrdersService.fetchTransactionRequestsForAdminReport(
              createdFromLocal: createdFromLocal,
              createdToLocal: createdToLocal,
              statuses: statuses,
              ownerId: ownerId,
              limit: limit);

  static Future<List<ProfileModel>> fetchB2BProfilesForAdminKycReview() =>
      KycService.fetchB2BProfilesForAdminKycReview();

  static Future<void> adminSetProfileKycStatus({
    required String profileId,
    required String status,
    String? note,
  }) =>
      KycService.adminSetProfileKycStatus(
          profileId: profileId, status: status, note: note);

  static Future<void> adminSetImportadorAccountAccess({
    required String profileId,
    required String status,
    String? note,
  }) =>
      KycService.adminSetImportadorAccountAccess(
          profileId: profileId, status: status, note: note);

  static Future<Map<String, AdminAliadoMorosidadFlag>>
      adminAliadosPedidosMorososFlags() =>
          KycService.adminAliadosPedidosMorososFlags();

  static Future<void> adminSetAliadoPedidosSuspendidosMorosidad({
    required String aliadoId,
    required bool suspend,
  }) =>
      KycService.adminSetAliadoPedidosSuspendidosMorosidad(
          aliadoId: aliadoId, suspend: suspend);

  static Future<void> adminSetProfileDocumentReviewStatus({
    required String profileId,
    required String docType,
    required String status,
    String? note,
  }) =>
      KycService.adminSetProfileDocumentReviewStatus(
          profileId: profileId, docType: docType, status: status, note: note);

  static Future<void> profileSubmitKycForReview() =>
      KycService.profileSubmitKycForReview();

  static Future<void> profileSubmitImportadorForReview() =>
      KycService.profileSubmitImportadorForReview();

  static Future<void> upsertDevicePushToken({required String token}) =>
      NotificationsService.upsertDevicePushToken(token: token);

  static Future<void> removeDevicePushToken({required String token}) =>
      NotificationsService.removeDevicePushToken(token: token);

  static Future<void> upsertWebPushSubscription({
    required String endpoint,
    required String p256dh,
    required String auth,
    String? userAgent,
    String platform = 'unknown',
    String environment = 'unknown',
  }) =>
      NotificationsService.upsertWebPushSubscription(
        endpoint: endpoint,
        p256dh: p256dh,
        auth: auth,
        userAgent: userAgent,
        platform: platform,
        environment: environment,
      );

  static Future<void> deactivateWebPushSubscription({
    required String endpoint,
  }) =>
      NotificationsService.deactivateWebPushSubscription(endpoint: endpoint);

  static Future<void> deactivateMyWebPushSubscriptions() =>
      NotificationsService.deactivateMyWebPushSubscriptions();

  static Future<void> requestMyWebPushTest() =>
      NotificationsService.requestMyWebPushTest();

  static Future<void> acceptTerms({required String version}) =>
      ProfileService.acceptTerms(version: version);

  static Future<ProfileModel> completeEntrepreneurRegistration({
    required String phone,
    required String rif,
    required String cedula,
    required String direccion,
    String? businessName,
    String? termsVersion,
  }) =>
      ProfileService.completeEntrepreneurRegistration(
        phone: phone,
        rif: rif,
        cedula: cedula,
        direccion: direccion,
        businessName: businessName,
        termsVersion: termsVersion,
      );

  static Future<void> markEntrepreneurWelcomeSeen() =>
      ProfileService.markEntrepreneurWelcomeSeen();

  static Future<String?> syncMyEntrepreneurExpiry() =>
      ProfileService.syncMyEntrepreneurExpiry();

  static Future<String> requestEntrepreneurReactivation() =>
      ProfileService.requestEntrepreneurReactivation();

  static Future<List<ProfileDocumentModel>> fetchMyProfileDocuments() =>
      KycService.fetchMyProfileDocuments();

  static Future<List<ProfileDocumentModel>> fetchProfileDocumentsForProfile(
    String profileId,
  ) =>
      KycService.fetchProfileDocumentsForProfile(profileId);

  static Future<String> createSignedUrlForProfileDocument(
    String storagePath,
  ) =>
      KycService.createSignedUrlForProfileDocument(storagePath);

  static Future<void> uploadMyProfileDocument({
    required String docType,
    required Uint8List bytes,
    required String fileName,
  }) =>
      KycService.uploadMyProfileDocument(
          docType: docType, bytes: bytes, fileName: fileName);

  static Future<int> fetchOpenTransactionRequestCountForCurrentAliado() =>
      OrdersService.fetchOpenTransactionRequestCountForCurrentAliado();

  static Future<void> insertTransactionRequest({
    required String productId,
    required String ownerId,
    required int cantidad,
    required double precioUnitarioProveedor,
    bool destinoEntregaUsaPerfil = true,
    String? destinoEntregaTexto,
    String? destinoEntregaMapsUrl,
  }) =>
      OrdersService.insertTransactionRequest(
          productId: productId,
          ownerId: ownerId,
          cantidad: cantidad,
          precioUnitarioProveedor: precioUnitarioProveedor,
          destinoEntregaUsaPerfil: destinoEntregaUsaPerfil,
          destinoEntregaTexto: destinoEntregaTexto,
          destinoEntregaMapsUrl: destinoEntregaMapsUrl);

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
  }) =>
      OrdersService.checkoutMultiImportadorCart(
          lines: lines,
          moneda: moneda,
          destinoEntregaUsaPerfil: destinoEntregaUsaPerfil,
          destinoEntregaTexto: destinoEntregaTexto,
          destinoEntregaMapsUrl: destinoEntregaMapsUrl,
          promoByImportador: promoByImportador,
          carriersByImportador: carriersByImportador,
          applyCreditByImportador: applyCreditByImportador,
          currencyByImportador: currencyByImportador,
          requestId: requestId,
          savedAddressId: savedAddressId,
          deliveryByImportador: deliveryByImportador);

  static Future<double?> fetchGlobalTasaBcv() =>
      CommissionsService.fetchGlobalTasaBcv();

  static Future<GlobalTasaBcvRecord?> fetchGlobalTasaBcvRecord() =>
      CommissionsService.fetchGlobalTasaBcvRecord();

  static bool globalTasaBcvNeedsDailySync(
    DateTime? updatedAt, {
    DateTime? utcNow,
  }) =>
      CommissionsService.globalTasaBcvNeedsDailySync(
        updatedAt,
        utcNow: utcNow,
      );

  static Future<void> adminSetTasaBcv(
    double tasa, {
    String source = 'manual',
    String? effectiveDate,
  }) =>
      CommissionsService.adminSetTasaBcv(
        tasa,
        source: source,
        effectiveDate: effectiveDate,
      );

  static Future<int> runDailyTasaBcvNotifyIfDue() =>
      CommissionsService.runDailyTasaBcvNotifyIfDue();

  static Future<double?> syncGlobalTasaBcvFromReference() =>
      CommissionsService.syncGlobalTasaBcvFromReference();

  static Future<double> resolveTasaBcvEmision() =>
      CommissionsService.resolveTasaBcvEmision();

  static Future<void> adminUpdateTransactionRequest({
    required String id,
    required String status,
    String? notasAdmin,
  }) =>
      OrdersService.adminUpdateTransactionRequest(
          id: id, status: status, notasAdmin: notasAdmin);

  static Future<String> createSignedUrlForOrderInvoice(String storagePath) =>
      PaymentsService.createSignedUrlForOrderInvoice(storagePath);

  static Future<String> createSignedUrlForComprobantePago(String storagePath) =>
      PaymentsService.createSignedUrlForComprobantePago(storagePath);

  static Future<String> createSignedUrlForEfectivoRespaldo(
          String storagePath) =>
      PaymentsService.createSignedUrlForEfectivoRespaldo(storagePath);

  static Future<void> aliadoSubmitComprobantePago({
    required String transactionRequestId,
    required String metodo,
    required Uint8List bytes,
    required String fileName,
  }) =>
      PaymentsService.aliadoSubmitComprobantePago(
          transactionRequestId: transactionRequestId,
          metodo: metodo,
          bytes: bytes,
          fileName: fileName);

  static Future<void> aliadoSubmitComprobantePagoBundle({
    required List<TransactionRequestModel> lines,
    required String metodo,
    required Uint8List bytes,
    required String fileName,
  }) =>
      PaymentsService.aliadoSubmitComprobantePagoBundle(
          lines: lines, metodo: metodo, bytes: bytes, fileName: fileName);

  static Future<void> aliadoDeclaraPagoEfectivo({
    required String transactionRequestId,
  }) =>
      PaymentsService.aliadoDeclaraPagoEfectivo(
          transactionRequestId: transactionRequestId);

  static Future<void> aliadoDeclaraPagoEfectivoBundle({
    required List<TransactionRequestModel> lines,
  }) =>
      PaymentsService.aliadoDeclaraPagoEfectivoBundle(lines: lines);

  static Future<void> importadorSetPagoRevisionEstadoBundle({
    required List<String> transactionRequestIds,
    required String nuevoEstado,
    String? rechazoNota,
  }) =>
      PaymentsService.importadorSetPagoRevisionEstadoBundle(
          transactionRequestIds: transactionRequestIds,
          nuevoEstado: nuevoEstado,
          rechazoNota: rechazoNota);

  static Future<void> importadorSetPagoRevisionEstado({
    required String transactionRequestId,
    required String nuevoEstado,
    String? rechazoNota,
  }) =>
      PaymentsService.importadorSetPagoRevisionEstado(
          transactionRequestId: transactionRequestId,
          nuevoEstado: nuevoEstado,
          rechazoNota: rechazoNota);

  static Future<void> registrarRespaldoCobroEfectivo({
    required String transactionRequestId,
    required Uint8List bytes,
    required String fileName,
  }) =>
      PaymentsService.registrarRespaldoCobroEfectivo(
          transactionRequestId: transactionRequestId,
          bytes: bytes,
          fileName: fileName);

  static Future<void> adminAprobarPagoAliado(String requestId) =>
      PaymentsService.adminAprobarPagoAliado(requestId);

  static Future<void> adminRechazarComprobantePago({
    required String requestId,
    required String nota,
  }) =>
      PaymentsService.adminRechazarComprobantePago(
          requestId: requestId, nota: nota);

  static Future<void> importerSubmitMotoconectaProveedorFactura({
    required String transactionRequestId,
    required Uint8List bytes,
    required String fileName,
  }) =>
      OrdersService.importerSubmitMotoconectaProveedorFactura(
          transactionRequestId: transactionRequestId,
          bytes: bytes,
          fileName: fileName);

  static Future<void> importerSubmitMotoconectaProveedorFacturaBundle({
    required List<String> transactionRequestIds,
    required Uint8List bytes,
    required String fileName,
  }) =>
      OrdersService.importerSubmitMotoconectaProveedorFacturaBundle(
          transactionRequestIds: transactionRequestIds,
          bytes: bytes,
          fileName: fileName);

  static Future<void> importerSubmitOrderInvoice({
    required String transactionRequestId,
    required Uint8List bytes,
    required String fileName,
  }) =>
      OrdersService.importerSubmitOrderInvoice(
          transactionRequestId: transactionRequestId,
          bytes: bytes,
          fileName: fileName);

  static Future<void> importerMarcaPedidoEnTransito({
    required String requestId,
    required int transitEtaDays,
    required int transitEtaHours,
  }) =>
      OrdersService.importerMarcaPedidoEnTransito(
          requestId: requestId,
          transitEtaDays: transitEtaDays,
          transitEtaHours: transitEtaHours);

  static Future<void> adminAvanzaPedidoEstado({
    required String requestId,
    required String nextStatus,
    int transitEtaDays = 0,
    int transitEtaHours = 0,
  }) =>
      OrdersService.adminAvanzaPedidoEstado(
        requestId: requestId,
        nextStatus: nextStatus,
        transitEtaDays: transitEtaDays,
        transitEtaHours: transitEtaHours,
      );

  static Future<void> adminMarcaPedidoEnTransito({
    required String requestId,
    int transitEtaDays = 0,
    int transitEtaHours = 0,
  }) =>
      OrdersService.adminMarcaPedidoEnTransito(
          requestId: requestId,
          transitEtaDays: transitEtaDays,
          transitEtaHours: transitEtaHours);

  static Future<void> adminSetTransactionRequestRutaMapsUrl({
    required String requestId,
    required String? urlOrNull,
  }) =>
      OrdersService.adminSetTransactionRequestRutaMapsUrl(
          requestId: requestId, urlOrNull: urlOrNull);

  static Future<List<TransactionRequestMessageModel>>
      fetchTransactionRequestMessages(
    String transactionRequestId, {
    String? audience,
  }) =>
          OrdersService.fetchTransactionRequestMessages(
            transactionRequestId,
            audience: audience,
          );

  static Future<List<TransactionRequestMessageModel>>
      fetchTransactionRequestMessagesForRequests(
    List<String> transactionRequestIds, {
    String? audience,
  }) =>
          OrdersService.fetchTransactionRequestMessagesForRequests(
            transactionRequestIds,
            audience: audience,
          );

  static List<RealtimeChannel> subscribeToTransactionRequestMessagesMany({
    required List<String> transactionRequestIds,
    required void Function() onInsert,
    String? audience,
  }) =>
      OrdersService.subscribeToTransactionRequestMessagesMany(
        transactionRequestIds: transactionRequestIds,
        onInsert: onInsert,
        audience: audience,
      );

  static Future<List<KycApprovedAliadoModel>>
      listKycApprovedAliadosForImportador() =>
          KycService.listKycApprovedAliadosForImportador();

  static Future<List<ProfileDocumentModel>> fetchCounterpartyProfileDocuments(
    String counterpartyProfileId,
  ) =>
      KycService.fetchCounterpartyProfileDocuments(counterpartyProfileId);

  static Future<void> insertTransactionRequestMessageAsImportador({
    required String transactionRequestId,
    required String body,
  }) =>
      OrdersService.insertTransactionRequestMessageAsImportador(
          transactionRequestId: transactionRequestId, body: body);

  static Future<void> insertTransactionRequestMessageAsAliado({
    required String transactionRequestId,
    required String body,
  }) =>
      OrdersService.insertTransactionRequestMessageAsAliado(
          transactionRequestId: transactionRequestId, body: body);

  static Future<void> insertTransactionRequestMessageAsAdmin({
    required String transactionRequestId,
    required String body,
    String? audience,
  }) =>
      OrdersService.insertTransactionRequestMessageAsAdmin(
        transactionRequestId: transactionRequestId,
        body: body,
        audience: audience ?? OrderMessageAudience.adminAliado,
      );

  static Future<String> createSignedUrlForOrderMessageAttachment(
    String storagePath,
  ) =>
      OrdersService.createSignedUrlForOrderMessageAttachment(storagePath);

  static Future<void> sendOrderChatAttachment({
    required String transactionRequestId,
    required String authorRole,
    required String body,
    required Uint8List bytes,
    required String fileName,
    required String mime,
    required String kind,
    String? audience,
  }) =>
      OrdersService.sendOrderChatAttachment(
        transactionRequestId: transactionRequestId,
        authorRole: authorRole,
        body: body,
        bytes: bytes,
        fileName: fileName,
        mime: mime,
        kind: kind,
        audience: audience,
      );

  static Future<Map<String, dynamic>> adminProponeReservaPedido({
    required String requestId,
    required DateTime venceFecha,
  }) =>
      OrdersService.adminProponeReservaPedido(
        requestId: requestId,
        venceFecha: venceFecha,
      );

  static Future<Map<String, dynamic>> importadorRespondeReservaPropuesta({
    required String proposalId,
    required String decision,
    String? motivo,
  }) =>
      OrdersService.importadorRespondeReservaPropuesta(
        proposalId: proposalId,
        decision: decision,
        motivo: motivo,
      );

  static Future<Map<String, dynamic>> adminConfirmaRecepcionFacturaProveedor({
    required String requestId,
  }) =>
      OrdersService.adminConfirmaRecepcionFacturaProveedor(
        requestId: requestId,
      );

  static Future<Map<String, dynamic>> adminUploadFacturaProveedorAsistida({
    required String requestId,
    required List<int> bytes,
    required String fileName,
  }) =>
      OrdersService.adminUploadFacturaProveedorAsistida(
        requestId: requestId,
        bytes: bytes,
        fileName: fileName,
      );

  static Future<Map<String, dynamic>> importadorRespondePagoB2b({
    required String requestId,
    required String decision,
    String? motivo,
    String? submissionId,
  }) =>
      OrdersService.importadorRespondePagoB2b(
        requestId: requestId,
        decision: decision,
        motivo: motivo,
        submissionId: submissionId,
      );

  static Future<Map<String, dynamic>> adminSetPedidoReserva({
    required String requestId,
    required DateTime venceAt,
    String? nota,
    String? cotizacionVigenciaNota,
  }) =>
      OrdersService.adminSetPedidoReserva(
        requestId: requestId,
        venceAt: venceAt,
        nota: nota,
        cotizacionVigenciaNota: cotizacionVigenciaNota,
      );

  static Future<Map<String, dynamic>> adminClearPedidoReserva({
    required String requestId,
  }) =>
      OrdersService.adminClearPedidoReserva(requestId: requestId);

  static Future<Map<String, dynamic>> adminSetProveedorPagoCondicion({
    required String requestId,
    required String condicion,
    String? nota,
    String? hito,
    DateTime? hitoFecha,
  }) =>
      OrdersService.adminSetProveedorPagoCondicion(
        requestId: requestId,
        condicion: condicion,
        nota: nota,
        hito: hito,
        hitoFecha: hitoFecha,
      );

  static Future<Map<String, dynamic>> adminConfirmaPagoProveedor({
    required String requestId,
    String? nota,
    String? referencia,
    String? comprobanteStoragePath,
    String? comprobanteFileName,
  }) =>
      OrdersService.adminConfirmaPagoProveedor(
        requestId: requestId,
        nota: nota,
        referencia: referencia,
        comprobanteStoragePath: comprobanteStoragePath,
        comprobanteFileName: comprobanteFileName,
      );

  static Future<({String path, String fileName})>
      adminUploadProveedorPagoComprobante({
    required String requestId,
    required List<int> bytes,
    required String fileName,
  }) =>
      OrdersService.adminUploadProveedorPagoComprobante(
        requestId: requestId,
        bytes: bytes,
        fileName: fileName,
      );

  static Future<Map<String, dynamic>> adminClearPagoProveedorConfirmacion({
    required String requestId,
  }) =>
      OrdersService.adminClearPagoProveedorConfirmacion(requestId: requestId);

  static Future<Map<String, dynamic>> importadorConfirmaPagoB2b({
    required String requestId,
  }) =>
      OrdersService.importadorConfirmaPagoB2b(requestId: requestId);

  static Future<Map<String, dynamic>> importadorReportaDiferenciaPagoB2b({
    required String requestId,
    required String motivo,
  }) =>
      OrdersService.importadorReportaDiferenciaPagoB2b(
        requestId: requestId,
        motivo: motivo,
      );

  static Future<Map<String, dynamic>> adminSetMinoristaPagoCondicion({
    required String requestId,
    required String condicion,
    String? nota,
  }) =>
      OrdersService.adminSetMinoristaPagoCondicion(
        requestId: requestId,
        condicion: condicion,
        nota: nota,
      );

  static Future<({String path, String fileName})> adminUploadFacturaB2bArchivo({
    required String requestId,
    required List<int> bytes,
    required String fileName,
  }) =>
      OrdersService.adminUploadFacturaB2bArchivo(
        requestId: requestId,
        bytes: bytes,
        fileName: fileName,
      );

  static Future<Map<String, dynamic>> adminLiberaFacturaB2b({
    required String requestId,
    String? nota,
  }) =>
      OrdersService.adminLiberaFacturaB2b(
        requestId: requestId,
        nota: nota,
      );

  static Future<Map<String, dynamic>> adminConfirmaCobroMinorista({
    required String requestId,
    String? nota,
  }) =>
      OrdersService.adminConfirmaCobroMinorista(
        requestId: requestId,
        nota: nota,
      );

  static Future<Map<String, dynamic>> adminRegistraEntregaFallida({
    required String requestId,
    String? nota,
  }) =>
      OrdersService.adminRegistraEntregaFallida(
        requestId: requestId,
        nota: nota,
      );

  static Future<List<Map<String, dynamic>>> adminListOrderIncidents({
    String? requestId,
    bool onlyOpen = true,
  }) =>
      OrdersService.adminListOrderIncidents(
        requestId: requestId,
        onlyOpen: onlyOpen,
      );

  static Future<Map<String, dynamic>> adminResuelveOrderIncident({
    required String incidentId,
    String? nota,
  }) =>
      OrdersService.adminResuelveOrderIncident(
        incidentId: incidentId,
        nota: nota,
      );

  static Future<List<ImporterCarrierModel>>
      adminListImporterCarriersForPedido(String requestId) =>
          LogisticsService.adminListImporterCarriersForPedido(requestId);

  static Future<void> adminSelectCarrierForPedido({
    required String requestId,
    required String carrierId,
    String? driverId,
    String? fletePagoModo,
    String? nota,
  }) =>
      OrdersService.adminSelectCarrierForPedido(
        requestId: requestId,
        carrierId: carrierId,
        driverId: driverId,
        fletePagoModo: fletePagoModo,
        nota: nota,
      );

  static Future<void> adminSkipCarrierForPedido({
    required String requestId,
    String? nota,
  }) =>
      OrdersService.adminSkipCarrierForPedido(
        requestId: requestId,
        nota: nota,
      );

  static Future<void> adminAnulaPedidoPorMotolink({
    required String transactionRequestId,
    required String motivo,
    String scope = 'provider',
  }) =>
      OrdersService.adminAnulaPedidoPorMotolink(
        transactionRequestId: transactionRequestId,
        motivo: motivo,
        scope: scope,
      );

  static Future<void> aliadoCancelaPedidoPendiente({
    required String transactionRequestId,
    required String motivo,
  }) =>
      OrdersService.aliadoCancelaPedidoPendiente(
          transactionRequestId: transactionRequestId, motivo: motivo);

  static Future<void> importerProponeAjusteCantidad({
    required String transactionRequestId,
    required int offeredQty,
    String note = '',
  }) =>
      OrdersService.importerProponeAjusteCantidad(
          transactionRequestId: transactionRequestId,
          offeredQty: offeredQty,
          note: note);

  static Future<void> aliadoRespondeAjusteCantidad({
    required String transactionRequestId,
    required bool aceptar,
  }) =>
      OrdersService.aliadoRespondeAjusteCantidad(
          transactionRequestId: transactionRequestId, aceptar: aceptar);

  static Future<void> importerCancelaPedidoEnGestion({
    required String transactionRequestId,
    required String motivo,
  }) =>
      OrdersService.importerCancelaPedidoEnGestion(
          transactionRequestId: transactionRequestId, motivo: motivo);

  static Future<void> aliadoMarcarPedidoEntregado(
          String transactionRequestId) =>
      OrdersService.aliadoMarcarPedidoEntregado(transactionRequestId);

  static Future<int> aliadoMarcarPedidosEntregadosImportadorEnGrupo({
    required String checkoutGroupId,
    required String importadorId,
  }) =>
      OrdersService.aliadoMarcarPedidosEntregadosImportadorEnGrupo(
          checkoutGroupId: checkoutGroupId, importadorId: importadorId);

  static Future<void> aliadoSubmitOrderExperienceImportadorGrupo({
    required String checkoutGroupId,
    required String importadorId,
    required int stars,
    required String comment,
    Map<String, dynamic> answers = const {},
  }) =>
      ReputationService.aliadoSubmitOrderExperienceImportadorGrupo(
          checkoutGroupId: checkoutGroupId,
          importadorId: importadorId,
          stars: stars,
          comment: comment,
          answers: answers);

  static Future<void> aliadoSetDocumentTypePreference({
    required String transactionRequestId,
    required String documentType,
  }) =>
      ReputationService.aliadoSetDocumentTypePreference(
          transactionRequestId: transactionRequestId,
          documentType: documentType);

  static Future<void> aliadoSubmitOrderExperience({
    required String transactionRequestId,
    required int stars,
    required String comment,
    Map<String, dynamic> answers = const {},
  }) =>
      ReputationService.aliadoSubmitOrderExperience(
          transactionRequestId: transactionRequestId,
          stars: stars,
          comment: comment,
          answers: answers);

  static Future<RatingQuestionnaireModel> fetchRatingQuestionnaire({
    required String audience,
  }) =>
      ReputationService.fetchRatingQuestionnaire(audience: audience);

  static Future<List<PromoCampaignModel>>
      fetchActivePromoCampaignsForAliado() =>
          CatalogService.fetchActivePromoCampaignsForAliado();

  static Future<List<PromoCampaignModel>>
      fetchActivePromoCampaignsForImportador() =>
          CatalogService.fetchActivePromoCampaignsForImportador();

  static Future<List<PromoCampaignModel>>
      fetchActivePromoCampaignsForImportadorAds() =>
          CatalogService.fetchActivePromoCampaignsForImportadorAds();

  static Future<List<PromoCampaignModel>> fetchPromoCampaignsAdmin() =>
      CatalogService.fetchPromoCampaignsAdmin();

  static Future<PromoCampaignModel> insertPromoCampaign({
    required PromoCampaignModel draft,
  }) =>
      CatalogService.insertPromoCampaign(draft: draft);

  static Future<PromoCampaignModel> updatePromoCampaign({
    required String id,
    required PromoCampaignModel draft,
  }) =>
      CatalogService.updatePromoCampaign(id: id, draft: draft);

  static Future<void> deletePromoCampaign({
    required String id,
    String? imageStoragePath,
    String? mobileImageStoragePath,
  }) =>
      CatalogService.deletePromoCampaign(
          id: id,
          imageStoragePath: imageStoragePath,
          mobileImageStoragePath: mobileImageStoragePath);

  static Future<({String path, String publicUrl})> uploadPromoCampaignImage({
    required Uint8List bytes,
    required String fileExtension,
    String? campaignId,
  }) =>
      CatalogService.uploadPromoCampaignImage(
          bytes: bytes, fileExtension: fileExtension, campaignId: campaignId);

  static Future<List<ReputationWeeklySnapshotModel>>
      listMyReputationWeeklySnapshots({
    int limit = 12,
  }) =>
          ReputationService.listMyReputationWeeklySnapshots(limit: limit);

  static Future<List<AliadoReceivedRatingModel>> listAliadoReceivedRatings({
    int limit = 30,
    int offset = 0,
  }) =>
      ReputationService.listAliadoReceivedRatings(limit: limit, offset: offset);

  static Future<List<ImportadorReceivedRatingModel>>
      listImportadorReceivedRatings({
    int limit = 30,
    int offset = 0,
  }) =>
          ReputationService.listImportadorReceivedRatings(
              limit: limit, offset: offset);

  static Future<void> logUserLoginEvent({String source = 'app'}) =>
      AdminService.logUserLoginEvent(source: source);

  static Future<void> touchMyPresence() => AdminService.touchMyPresence();

  static Future<ImporterDailyStoreNotice> fetchImporterDailyStoreNotice() =>
      AdminService.fetchImporterDailyStoreNotice();

  static Future<void> ackImporterDailyStoreNotice() =>
      AdminService.ackImporterDailyStoreNotice();

  static Future<List<AdminUserPresenceRow>> listAdminUserPresence() =>
      AdminService.listAdminUserPresence();

  static Future<int?> countMyNewOrders() => InventoryService.countMyNewOrders();

  static Future<int?> countMyPendingCommissionInvoices() =>
      InventoryService.countMyPendingCommissionInvoices();

  static Future<double?> sumMyPendingCommissionUsd() =>
      InventoryService.sumMyPendingCommissionUsd();

  static Future<List<AdminUserActivityRowModel>>
      listAdminUserActivityMonitoring({
    String? role,
    String period = 'week',
  }) =>
          AdminService.listAdminUserActivityMonitoring(
              role: role, period: period);

  static Future<List<ProfileModel>> ownerListProfiles() =>
      AdminService.ownerListProfiles();

  static Future<List<ProfileModel>> adminListEntrepreneurAlerts() =>
      AdminService.adminListEntrepreneurAlerts();

  static Future<void> adminExtendEntrepreneurKyc({
    required String aliadoId,
    int extraDays = 14,
  }) =>
      AdminService.adminExtendEntrepreneurKyc(
        aliadoId: aliadoId,
        extraDays: extraDays,
      );

  static Future<List<ProfileModel>> ownerListProfilesWithDossier() =>
      AdminService.ownerListProfilesWithDossier();

  static Future<List<IncompleteSignupRow>> listIncompleteSignups() =>
      AdminService.listIncompleteSignups();

  static Future<void> banIncompleteSignup({
    required String userId,
    required String note,
  }) =>
      AdminService.banIncompleteSignup(userId: userId, note: note);

  static Future<void> purgeIncompleteSignup({
    required String userId,
    required String confirm,
  }) =>
      AdminService.purgeIncompleteSignup(userId: userId, confirm: confirm);

  static Future<Map<String, String>> ownerAuthEmailsByProfileId() =>
      AdminService.ownerAuthEmailsByProfileId();

  static Future<List<PartModel>> ownerListImporterCatalog({
    required String importerId,
  }) =>
      AdminService.ownerListImporterCatalog(importerId: importerId);

  static Future<int> ownerSetImporterProductsActive({
    required List<String> productIds,
    required bool isActive,
  }) =>
      AdminService.ownerSetImporterProductsActive(
        productIds: productIds,
        isActive: isActive,
      );

  static Future<int> ownerDeleteImporterProducts({
    required List<String> productIds,
  }) =>
      AdminService.ownerDeleteImporterProducts(productIds: productIds);

  static Future<void> ownerSetProfileRole({
    required String profileId,
    required String role,
  }) =>
      AdminService.ownerSetProfileRole(profileId: profileId, role: role);

  static Future<void> ownerSetAccountAccess({
    required String profileId,
    required String status,
    String? note,
  }) =>
      AdminService.ownerSetAccountAccess(
        profileId: profileId,
        status: status,
        note: note,
      );

  static Future<void> ownerDeactivateProfile({
    required String profileId,
    required String note,
  }) =>
      AdminService.ownerDeactivateProfile(profileId: profileId, note: note);

  static Future<void> ownerHardDeleteProfile({
    required String profileId,
    required String confirm,
  }) =>
      AdminService.ownerHardDeleteProfile(
        profileId: profileId,
        confirm: confirm,
      );

  static Future<String> ownerCreateAccount({
    required String email,
    required String password,
    required String role,
    required String businessName,
    String? rif,
    String? phone,
    String? estado,
    String? ciudad,
    String? direccion,
    String? fiscalMapsUrl,
    String? legalContactName,
    String? legalContactEmail,
    String? legalContactPhone,
    bool activate = true,
  }) =>
      AdminService.ownerCreateAccount(
        email: email,
        password: password,
        role: role,
        businessName: businessName,
        rif: rif,
        phone: phone,
        estado: estado,
        ciudad: ciudad,
        direccion: direccion,
        fiscalMapsUrl: fiscalMapsUrl,
        legalContactName: legalContactName,
        legalContactEmail: legalContactEmail,
        legalContactPhone: legalContactPhone,
        activate: activate,
      );

  static Future<void> ownerUpdateAccountDossier({
    required String profileId,
    required String businessName,
    String? rif,
    String? phone,
    String? estado,
    String? ciudad,
    String? direccion,
    String? fiscalMapsUrl,
    String? legalContactName,
    String? legalContactEmail,
    String? legalContactPhone,
  }) =>
      AdminService.ownerUpdateAccountDossier(
        profileId: profileId,
        businessName: businessName,
        rif: rif,
        phone: phone,
        estado: estado,
        ciudad: ciudad,
        direccion: direccion,
        fiscalMapsUrl: fiscalMapsUrl,
        legalContactName: legalContactName,
        legalContactEmail: legalContactEmail,
        legalContactPhone: legalContactPhone,
      );

  static Future<void> ownerUploadProfileDocument({
    required String profileId,
    required String docType,
    required Uint8List bytes,
    required String fileName,
    bool markApproved = true,
  }) =>
      AdminService.ownerUploadProfileDocument(
        profileId: profileId,
        docType: docType,
        bytes: bytes,
        fileName: fileName,
        markApproved: markApproved,
      );

  static Future<void> applyReferralCode(String code) =>
      ReferralsService.applyReferralCode(code);

  static Future<List<ExternalReferrerModel>> listAdminExternalReferrers({
    int limit = 100,
    int offset = 0,
    bool activeOnly = false,
  }) =>
      ReferralsService.listAdminExternalReferrers(
          limit: limit, offset: offset, activeOnly: activeOnly);

  static Future<ExternalReferrerModel> adminCreateExternalReferrer({
    required String fullName,
    required String phone,
    required String email,
    String? notes,
  }) =>
      ReferralsService.adminCreateExternalReferrer(
          fullName: fullName, phone: phone, email: email, notes: notes);

  static Future<ExternalReferrerModel> adminUpdateExternalReferrer({
    required String id,
    String? fullName,
    String? phone,
    String? email,
    bool? active,
    String? notes,
  }) =>
      ReferralsService.adminUpdateExternalReferrer(
          id: id,
          fullName: fullName,
          phone: phone,
          email: email,
          active: active,
          notes: notes);

  static Future<void> adminDeleteExternalReferrer(String id) =>
      ReferralsService.adminDeleteExternalReferrer(id);

  static Future<List<AdminReferralStatRowModel>> listAdminReferralStats({
    int limit = 100,
    int offset = 0,
  }) =>
      ReferralsService.listAdminReferralStats(limit: limit, offset: offset);

  static Future<List<AdminReferredUserRowModel>> listAdminReferredUsers({
    required String referrerId,
    int limit = 100,
    int offset = 0,
  }) =>
      ReferralsService.listAdminReferredUsers(
          referrerId: referrerId, limit: limit, offset: offset);

  static Future<List<AdminOrderRatingRowModel>> listAdminOrderRatings({
    String? importadorId,
    String? aliadoId,
    int limit = 50,
    int offset = 0,
    bool? commentHidden,
  }) =>
      ReputationService.listAdminOrderRatings(
          importadorId: importadorId,
          aliadoId: aliadoId,
          limit: limit,
          offset: offset,
          commentHidden: commentHidden);

  static Future<void> adminSetOrderRatingCommentHidden({
    required String ratingId,
    required bool hidden,
    String? reason,
  }) =>
      ReputationService.adminSetOrderRatingCommentHidden(
          ratingId: ratingId, hidden: hidden, reason: reason);

  static Future<void> adminSubmitOrderRating({
    required String raterRole,
    required String transactionRequestId,
    required int stars,
    required String comment,
    Map<String, dynamic> answers = const {},
  }) =>
      ReputationService.adminSubmitOrderRating(
          raterRole: raterRole,
          transactionRequestId: transactionRequestId,
          stars: stars,
          comment: comment,
          answers: answers);

  static Future<Map<String, dynamic>?> fetchAliadoOrderRatingAnswers({
    required String transactionRequestId,
    String? checkoutGroupId,
    String? importadorId,
  }) =>
      ReputationService.fetchAliadoOrderRatingAnswers(
          transactionRequestId: transactionRequestId,
          checkoutGroupId: checkoutGroupId,
          importadorId: importadorId);

  static String formatOrderRatingAnswersForExportCell(
          Map<String, dynamic> raw) =>
      ReputationService.formatOrderRatingAnswersForExportCell(raw);

  static Future<
      Map<String, String>> fetchAliadoOrderRatingAnswerSummariesForExport(
    List<TransactionRequestModel> rows,
  ) =>
      ReputationService.fetchAliadoOrderRatingAnswerSummariesForExport(rows);

  static Future<void> importerSubmitOrderRating({
    required String transactionRequestId,
    required int stars,
    required String comment,
    Map<String, dynamic> answers = const {},
  }) =>
      ReputationService.importerSubmitOrderRating(
          transactionRequestId: transactionRequestId,
          stars: stars,
          comment: comment,
          answers: answers);

  static Future<void> importerSubmitOrderRatingGrupo({
    required String checkoutGroupId,
    required String aliadoId,
    required int stars,
    required String comment,
    Map<String, dynamic> answers = const {},
  }) =>
      ReputationService.importerSubmitOrderRatingGrupo(
          checkoutGroupId: checkoutGroupId,
          aliadoId: aliadoId,
          stars: stars,
          comment: comment,
          answers: answers);

  static Future<bool> importerHasRatedAliado({
    String? checkoutGroupId,
    String? transactionRequestId,
    required String aliadoId,
  }) =>
      ReputationService.importerHasRatedAliado(
          checkoutGroupId: checkoutGroupId,
          transactionRequestId: transactionRequestId,
          aliadoId: aliadoId);

  static Future<bool> orderRatingExistsForRater({
    required String raterRole,
    required String importadorId,
    required String aliadoId,
    String? checkoutGroupId,
    String? transactionRequestId,
  }) =>
      ReputationService.orderRatingExistsForRater(
          raterRole: raterRole,
          importadorId: importadorId,
          aliadoId: aliadoId,
          checkoutGroupId: checkoutGroupId,
          transactionRequestId: transactionRequestId);

  static Future<void> importerAdvanceTransactionRequest({
    required String id,
    required String newStatus,
    List<String>? batchIds,
  }) =>
      OrdersService.importerAdvanceTransactionRequest(
          id: id, newStatus: newStatus, batchIds: batchIds);

  static Future<List<PartModel>> fetchParts({
    int limit = 6,
    int offset = 0,
    CatalogFilters? filters,
  }) =>
      CatalogService.fetchParts(limit: limit, offset: offset, filters: filters);

  static Future<List<PartModel>> fetchRelatedProducts({
    required PartModel current,
    int limit = 6,
  }) =>
      CatalogService.fetchRelatedProducts(current: current, limit: limit);

  static Future<double> fetchDefaultCommissionRate() =>
      CommissionsService.fetchDefaultCommissionRate();

  static Future<void> adminSetDefaultCommissionRate(double rate) =>
      CommissionsService.adminSetDefaultCommissionRate(rate);

  static Future<void> adminSetImportadorCommissionRate({
    required String importadorId,
    double? rate,
  }) =>
      CommissionsService.adminSetImportadorCommissionRate(
          importadorId: importadorId, rate: rate);

  static Future<List<CommissionVolumeTier>> fetchCommissionVolumeTiers() =>
      CommissionsService.fetchCommissionVolumeTiers();

  static Future<ImporterCommissionVolumeContext?>
      fetchImporterCommissionVolumeContext({
    String? importadorId,
  }) =>
          CommissionsService.fetchImporterCommissionVolumeContext(
              importadorId: importadorId);

  static Future<Map<String, ImporterCommissionVolumeContext>>
      fetchImporterCommissionVolumeContexts(
    Iterable<String> importadorIds,
  ) =>
          CommissionsService.fetchImporterCommissionVolumeContexts(
              importadorIds);

  static Future<void> adminSetCommissionVolumeTiers(
    List<CommissionVolumeTier> tiers,
  ) =>
      CommissionsService.adminSetCommissionVolumeTiers(tiers);

  static Future<List<CommissionSettlementModel>> fetchCommissionSettlements({
    int limit = 80,
  }) =>
      CommissionsService.fetchCommissionSettlements(limit: limit);

  static Future<List<CommissionSettlementLineModel>>
      fetchCommissionSettlementLines(String settlementId) =>
          CommissionsService.fetchCommissionSettlementLines(settlementId);

  static Future<Map<String, dynamic>>
      adminGenerateCommissionSettlementsCurrentWeek() =>
          CommissionsService.adminGenerateCommissionSettlementsCurrentWeek();

  static Future<Map<String, dynamic>> adminGenerateCommissionSettlementsWeek({
    DateTime? weekStart,
  }) =>
      CommissionsService.adminGenerateCommissionSettlementsWeek(
          weekStart: weekStart);

  static Future<String> createSignedUrlForCommissionInvoicePdf(
    String storagePath,
  ) =>
      CommissionsService.createSignedUrlForCommissionInvoicePdf(storagePath);

  static Future<void> generateAndUploadCommissionSettlementInvoicePdf({
    required CommissionSettlementModel settlement,
  }) =>
      CommissionsService.generateAndUploadCommissionSettlementInvoicePdf(
          settlement: settlement);

  static Future<String> peekCommissionSettlementReference(
    CommissionSettlementDocumentType documentType,
  ) =>
      CommissionsService.peekCommissionSettlementReference(documentType);

  static Future<String> adminIssueCommissionSettlement({
    required String settlementId,
    required CommissionSettlementDocumentType documentType,
    String? invoiceReference,
  }) =>
      CommissionsService.adminIssueCommissionSettlement(
          settlementId: settlementId,
          documentType: documentType,
          invoiceReference: invoiceReference);

  static Future<void> importadorSubmitCommissionSettlementPago({
    required String settlementId,
    required Uint8List bytes,
    required String fileName,
  }) =>
      CommissionsService.importadorSubmitCommissionSettlementPago(
          settlementId: settlementId, bytes: bytes, fileName: fileName);

  static Future<void> adminApproveCommissionSettlementPago(
    String settlementId,
  ) =>
      CommissionsService.adminApproveCommissionSettlementPago(settlementId);

  static Future<void> adminRejectCommissionSettlementPago({
    required String settlementId,
    String? nota,
  }) =>
      CommissionsService.adminRejectCommissionSettlementPago(
          settlementId: settlementId, nota: nota);

  static Future<void> adminMarkCommissionSettlementPaid(String settlementId) =>
      CommissionsService.adminMarkCommissionSettlementPaid(settlementId);

  static Future<void> adminCancelCommissionSettlement(String settlementId) =>
      CommissionsService.adminCancelCommissionSettlement(settlementId);

  static Future<CommissionCollectedIncomeReport>
      fetchCollectedCommissionReport({
    required DateTime from,
    required DateTime to,
    String? importadorId,
    CommissionSettlementDocumentType? documentType,
  }) =>
          CommissionsService.fetchCollectedCommissionReport(
            from: from,
            to: to,
            importadorId: importadorId,
            documentType: documentType,
          );

  static Future<List<SupportTicketModel>> listMySupportTickets() =>
      SupportService.listMySupportTickets();

  static Future<List<SupportTicketModel>> listSupportTicketsForAdmin({
    bool openOnly = false,
  }) =>
      SupportService.listSupportTicketsForAdmin(openOnly: openOnly);

  static Future<SupportTicketModel?> fetchSupportTicketById(
    String ticketId,
  ) =>
      SupportService.fetchSupportTicketById(ticketId);

  static Future<int> countMyOpenSupportTickets() =>
      SupportService.countMyOpenSupportTickets();

  static Future<String> createSupportTicket({
    required String subject,
    required String category,
    required String body,
    String? relatedTransactionRequestId,
  }) =>
      SupportService.createSupportTicket(
          subject: subject,
          category: category,
          body: body,
          relatedTransactionRequestId: relatedTransactionRequestId);

  static Future<void> closeSupportTicket(String ticketId) =>
      SupportService.closeSupportTicket(ticketId);

  static Future<void> replySupportTicketAsOwner({
    required String ticketId,
    required String body,
  }) =>
      SupportService.replySupportTicketAsOwner(ticketId: ticketId, body: body);

  static Future<void> adminReplySupportTicket({
    required String ticketId,
    required String body,
  }) =>
      SupportService.adminReplySupportTicket(ticketId: ticketId, body: body);

  static Future<List<SupportTicketMessageModel>> fetchSupportTicketMessages(
    String ticketId,
  ) =>
      SupportService.fetchSupportTicketMessages(ticketId);

  static RealtimeChannel subscribeToSupportTicketMessages({
    required String ticketId,
    required void Function() onInsert,
  }) =>
      SupportService.subscribeToSupportTicketMessages(
          ticketId: ticketId, onInsert: onInsert);

  static Future<List<ImporterCarrierModel>> listMyImporterCarriers() =>
      LogisticsService.listMyImporterCarriers();

  static Future<List<ImporterCarrierModel>> listImporterCarriersForCheckout({
    required String importadorId,
    String? destEstado,
    String? destCiudad,
    double? destLatitude,
    double? destLongitude,
  }) =>
      LogisticsService.listImporterCarriersForCheckout(
          importadorId: importadorId,
          destEstado: destEstado,
          destCiudad: destCiudad,
          destLatitude: destLatitude,
          destLongitude: destLongitude);

  static Future<bool> importadorHasActiveCarriers(String importadorId) =>
      LogisticsService.importadorHasActiveCarriers(importadorId);

  static Future<List<ImporterCarrierModel>> listImporterCarriersForPedido(
    String requestId,
  ) =>
      LogisticsService.listImporterCarriersForPedido(requestId);

  static Future<void> aliadoSelectCarrierForPedido({
    required String requestId,
    required String carrierId,
    String? driverId,
    String? fletePagoModo,
  }) =>
      LogisticsService.aliadoSelectCarrierForPedido(
          requestId: requestId,
          carrierId: carrierId,
          driverId: driverId,
          fletePagoModo: fletePagoModo);

  static Future<void> aliadoSkipCarrierForPedido({
    required String requestId,
  }) =>
      LogisticsService.aliadoSkipCarrierForPedido(requestId: requestId);

  static Future<List<ImporterPickupLocationModel>>
      listMyImporterPickupLocations() =>
          LogisticsService.listMyImporterPickupLocations();

  static Future<String> upsertImporterPickupLocation({
    String? id,
    required String label,
    String? estado,
    String? ciudad,
    required String direccion,
    double? latitude,
    double? longitude,
    String? mapsUrl,
    String? contactName,
    String? contactPhone,
    bool isActive = true,
    bool isDefault = false,
    int sortOrder = 0,
  }) =>
      LogisticsService.upsertImporterPickupLocation(
          id: id,
          label: label,
          estado: estado,
          ciudad: ciudad,
          direccion: direccion,
          latitude: latitude,
          longitude: longitude,
          mapsUrl: mapsUrl,
          contactName: contactName,
          contactPhone: contactPhone,
          isActive: isActive,
          isDefault: isDefault,
          sortOrder: sortOrder);

  static Future<void> setImporterDefaultPickupPreferences({
    required String mode,
    String? pickupLocationId,
  }) =>
      LogisticsService.setImporterDefaultPickupPreferences(
          mode: mode, pickupLocationId: pickupLocationId);

  static Future<void> importerConfirmPickupLocation({
    required String requestId,
    required String mode,
    String? pickupLocationId,
  }) =>
      LogisticsService.importerConfirmPickupLocation(
          requestId: requestId, mode: mode, pickupLocationId: pickupLocationId);

  static Future<
      ({
        String? companyName,
        List<String> acceptedPagoMetodos,
        Map<String, String> pagoInstrucciones,
      })> fetchAliadoPedidoCarrierPagoInfo(
          String requestId) =>
      LogisticsService.fetchAliadoPedidoCarrierPagoInfo(requestId);

  static Future<void> importerSubmitFleteFactura({
    required String transactionRequestId,
    required Uint8List bytes,
    required String fileName,
  }) =>
      LogisticsService.importerSubmitFleteFactura(
          transactionRequestId: transactionRequestId,
          bytes: bytes,
          fileName: fileName);

  static Future<void> aliadoSubmitFleteComprobantePago({
    required String transactionRequestId,
    required String metodo,
    required Uint8List bytes,
    required String fileName,
  }) =>
      LogisticsService.aliadoSubmitFleteComprobantePago(
          transactionRequestId: transactionRequestId,
          metodo: metodo,
          bytes: bytes,
          fileName: fileName);

  static Future<void> importadorSetFletePagoRevisionEstado({
    required String transactionRequestId,
    required String nuevoEstado,
    String? rechazoNota,
  }) =>
      LogisticsService.importadorSetFletePagoRevisionEstado(
          transactionRequestId: transactionRequestId,
          nuevoEstado: nuevoEstado,
          rechazoNota: rechazoNota);

  static Future<String> createImporterCarrier({
    required String companyName,
    required String contactPhone,
    String? contactName,
    String? contactEmail,
    String? contactWhatsapp,
    List<String> coverageEstados = const [],
    List<String> coverageCiudades = const [],
    String? coverageNotes,
    String? baseEstado,
    String? baseCiudad,
    double? baseLatitude,
    double? baseLongitude,
    String? baseMapsUrl,
    List<String> acceptedPagoMetodos = const [],
    Map<String, String> pagoMetodoInstrucciones = const {},
    String fletePagoModo = CarrierFletePagoModo.incluidoFactura,
    double etaBaseHours = 24,
    double etaHoursPerKm = 0.15,
    double? maxCoverageKm,
    double? flatFeeUsd,
    double? pricePerKmUsd,
    String? notes,
    int sortOrder = 0,
  }) =>
      LogisticsService.createImporterCarrier(
          companyName: companyName,
          contactPhone: contactPhone,
          contactName: contactName,
          contactEmail: contactEmail,
          contactWhatsapp: contactWhatsapp,
          coverageEstados: coverageEstados,
          coverageCiudades: coverageCiudades,
          coverageNotes: coverageNotes,
          baseEstado: baseEstado,
          baseCiudad: baseCiudad,
          baseLatitude: baseLatitude,
          baseLongitude: baseLongitude,
          baseMapsUrl: baseMapsUrl,
          acceptedPagoMetodos: acceptedPagoMetodos,
          pagoMetodoInstrucciones: pagoMetodoInstrucciones,
          fletePagoModo: fletePagoModo,
          etaBaseHours: etaBaseHours,
          etaHoursPerKm: etaHoursPerKm,
          maxCoverageKm: maxCoverageKm,
          flatFeeUsd: flatFeeUsd,
          pricePerKmUsd: pricePerKmUsd,
          notes: notes,
          sortOrder: sortOrder);

  static Future<void> updateImporterCarrier({
    required String carrierId,
    required String companyName,
    required String contactPhone,
    String? contactName,
    String? contactEmail,
    String? contactWhatsapp,
    List<String> coverageEstados = const [],
    List<String> coverageCiudades = const [],
    String? coverageNotes,
    String? baseEstado,
    String? baseCiudad,
    double? baseLatitude,
    double? baseLongitude,
    String? baseMapsUrl,
    List<String> acceptedPagoMetodos = const [],
    Map<String, String> pagoMetodoInstrucciones = const {},
    String fletePagoModo = CarrierFletePagoModo.incluidoFactura,
    double etaBaseHours = 24,
    double etaHoursPerKm = 0.15,
    double? maxCoverageKm,
    double? flatFeeUsd,
    double? pricePerKmUsd,
    String? notes,
    bool isActive = true,
    int sortOrder = 0,
  }) =>
      LogisticsService.updateImporterCarrier(
          carrierId: carrierId,
          companyName: companyName,
          contactPhone: contactPhone,
          contactName: contactName,
          contactEmail: contactEmail,
          contactWhatsapp: contactWhatsapp,
          coverageEstados: coverageEstados,
          coverageCiudades: coverageCiudades,
          coverageNotes: coverageNotes,
          baseEstado: baseEstado,
          baseCiudad: baseCiudad,
          baseLatitude: baseLatitude,
          baseLongitude: baseLongitude,
          baseMapsUrl: baseMapsUrl,
          acceptedPagoMetodos: acceptedPagoMetodos,
          pagoMetodoInstrucciones: pagoMetodoInstrucciones,
          fletePagoModo: fletePagoModo,
          etaBaseHours: etaBaseHours,
          etaHoursPerKm: etaHoursPerKm,
          maxCoverageKm: maxCoverageKm,
          flatFeeUsd: flatFeeUsd,
          pricePerKmUsd: pricePerKmUsd,
          notes: notes,
          isActive: isActive,
          sortOrder: sortOrder);

  static Future<void> deleteImporterCarrier(String carrierId) =>
      LogisticsService.deleteImporterCarrier(carrierId);

  static Future<List<ImporterCarrierDriverModel>> listImporterCarrierDrivers(
    String carrierId,
  ) =>
      LogisticsService.listImporterCarrierDrivers(carrierId);

  static Future<String> createImporterCarrierDriver({
    required String carrierId,
    required String driverName,
    String? contactPhone,
    String? licenseId,
    String? notes,
    int sortOrder = 0,
  }) =>
      LogisticsService.createImporterCarrierDriver(
          carrierId: carrierId,
          driverName: driverName,
          contactPhone: contactPhone,
          licenseId: licenseId,
          notes: notes,
          sortOrder: sortOrder);

  static Future<void> updateImporterCarrierDriver({
    required String driverId,
    required String driverName,
    String? contactPhone,
    String? licenseId,
    String? notes,
    bool isActive = true,
    int sortOrder = 0,
  }) =>
      LogisticsService.updateImporterCarrierDriver(
          driverId: driverId,
          driverName: driverName,
          contactPhone: contactPhone,
          licenseId: licenseId,
          notes: notes,
          isActive: isActive,
          sortOrder: sortOrder);

  static Future<void> deleteImporterCarrierDriver(String driverId) =>
      LogisticsService.deleteImporterCarrierDriver(driverId);
}
