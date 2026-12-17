import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/catalog/catalog_seller_identity.dart';

void main() {
  group('CatalogSellerIdentity', () {
    test('displaySupplier muestra Almacén [Estado] al minorista', () {
      expect(
        CatalogSellerIdentity.displaySupplier(
          ownerBusinessName: 'Mayorista Norte',
          ownerEstado: 'Lara',
          publishAsPlatform: true,
        ),
        'Almacén Lara',
      );
      expect(
        CatalogSellerIdentity.displaySupplier(
          ownerBusinessName: 'Mayorista Norte',
          ownerEstado: 'Distrito Capital',
          publishAsPlatform: false,
        ),
        'Almacén Distrito Capital',
      );
      expect(
        CatalogSellerIdentity.displaySupplier(
          ownerBusinessName: 'Mayorista Norte',
          ownerEstado: null,
        ),
        'Almacén',
      );
    });

    test('operationalSupplier conserva nombre comercial o marca plataforma', () {
      expect(
        CatalogSellerIdentity.operationalSupplier(
          ownerBusinessName: 'Mayorista Norte',
          publishAsPlatform: true,
        ),
        CatalogSellerIdentity.platformBrand,
      );
      expect(
        CatalogSellerIdentity.operationalSupplier(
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
