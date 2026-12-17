import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/cart/product_line_order_qty.dart';
import 'package:motolink_pro_app/features/catalog/combined_minimum.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/product_stock_rules.dart';

void main() {
  group('ProductLineOrderQty', () {
    test('piso = MOQ cuando el stock lo cubre y no hay mínimo padre', () {
      final part = PartModel(
        id: 'a',
        nombre: 'A',
        precio: 1,
        stock: 20,
        minOrderQty: 5,
      );
      expect(ProductLineOrderQty.lineFloor(part), 5);
      expect(ProductLineOrderQty.preferredAdd(part, availableStock: 20), 5);
    });

    test('piso = 1 con mínimo padre del proveedor', () {
      final part = PartModel(
        id: 'b',
        nombre: 'B',
        precio: 1,
        stock: 20,
        minOrderQty: 5,
        ownerMinOrderUnits: 10,
      );
      expect(ProductLineOrderQty.lineFloor(part), 1);
      expect(ProductLineOrderQty.preferredAdd(part, availableStock: 20), 5);
    });

    test('piso = 1 si el stock no cubre el MOQ del SKU', () {
      final part = PartModel(
        id: 'c',
        nombre: 'C',
        precio: 1,
        stock: 1,
        minOrderQty: 5,
      );
      expect(ProductLineOrderQty.lineFloor(part), 1);
      expect(ProductLineOrderQty.preferredAdd(part, availableStock: 1), 1);
      expect(ProductLineOrderQty.underSkuMinimumHint(part), isNotNull);
    });

    test('piso = 1 en grupo combinado', () {
      final part = PartModel(
        id: 'd',
        nombre: 'D',
        precio: 1,
        stock: 20,
        minOrderQty: 5,
        combinedMinimum: const CombinedMinimum(
          id: 'g1',
          name: 'Grupo',
          units: 8,
        ),
      );
      expect(ProductLineOrderQty.lineFloor(part), 1);
    });
  });

  group('ProductStockRules.canPurchase', () {
    test('permite compra con remanente bajo el MOQ', () {
      expect(
        ProductStockRules.canPurchase(
          isActive: true,
          stockForSale: 1,
          minOrderQty: 5,
        ),
        isTrue,
      );
      expect(
        ProductStockRules.canPurchase(
          isActive: true,
          stockForSale: 0,
          minOrderQty: 1,
        ),
        isFalse,
      );
    });
  });
}
