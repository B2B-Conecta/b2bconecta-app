import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/catalog/catalog_seller_identity.dart';

void main() {
  group('CatalogSellerIdentity', () {
    test('displaySupplier usa marca plataforma cuando publishAsPlatform', () {
      expect(
        CatalogSellerIdentity.displaySupplier(
          ownerBusinessName: 'Mayorista Norte',
          publishAsPlatform: true,
        ),
        CatalogSellerIdentity.platformBrand,
      );
    });

    test('displaySupplier conserva nombre comercial sin permiso', () {
      expect(
        CatalogSellerIdentity.displaySupplier(
          ownerBusinessName: 'Mayorista Norte',
          publishAsPlatform: false,
        ),
        'Mayorista Norte',
      );
    });

    test('sourceSupplier solo con segmento y nombre', () {
      expect(
        CatalogSellerIdentity.sourceSupplier(
          sourceSupplierName: 'Tercero XYZ',
          segmentationEnabled: true,
        ),
        'Tercero XYZ',
      );
      expect(
        CatalogSellerIdentity.sourceSupplier(
          sourceSupplierName: 'Tercero XYZ',
          segmentationEnabled: false,
        ),
        isNull,
      );
    });
  });
}
