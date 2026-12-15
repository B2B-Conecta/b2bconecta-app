import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/cart/cart_service.dart';
import 'package:motolink_pro_app/features/cart/importer_min_order.dart';
import 'package:motolink_pro_app/features/cart/product_line_order_qty.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import/catalog_import_field.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import_header_guess.dart';
import 'package:motolink_pro_app/features/inventory/product_min_order_qty.dart';

void main() {
  group('ProductMinOrderQty', () {
    test('sin valor del proveedor queda en 1; si lo define, ese manda', () {
      expect(ProductMinOrderQty.resolve(null), 1);
      expect(ProductMinOrderQty.resolve(0), 1);
      expect(ProductMinOrderQty.acceptsEntered(0), isTrue);
      expect(ProductMinOrderQty.acceptsEntered(null), isTrue);
      expect(ProductMinOrderQty.acceptsEntered(1), isTrue);
      expect(ProductMinOrderQty.acceptsEntered(-1), isFalse);
      expect(ProductMinOrderQty.resolve(1), 1);
      expect(ProductMinOrderQty.resolve(4), 4);
      expect(ProductMinOrderQty.resolve(5), 5);
      expect(ProductMinOrderQty.resolve(12), 12);
      expect(ProductMinOrderQty.isSupplierDefined(null), isFalse);
      expect(ProductMinOrderQty.isSupplierDefined(1), isFalse);
      expect(ProductMinOrderQty.isSupplierDefined(5), isTrue);
    });

    test('stock cubre el mínimo', () {
      expect(
        ProductMinOrderQty.stockCovers(stock: 5, minOrderQty: 5),
        isTrue,
      );
      expect(
        ProductMinOrderQty.stockCovers(stock: 4, minOrderQty: 5),
        isFalse,
      );
      expect(
        ProductMinOrderQty.stockCovers(stock: 2, minOrderQty: 1),
        isTrue,
      );
      expect(
        ProductMinOrderQty.stockCovers(stock: 12, minOrderQty: 6),
        isTrue,
      );
    });
  });

  group('PartModel min_order_qty', () {
    test('fromJson usa 1 si falta; respeta el mínimo del proveedor', () {
      final missing = PartModel.fromJson({
        'id': 'p1',
        'name': 'Caucho',
        'price_usd': 10,
        'stock': 20,
      });
      expect(missing.minOrderQtyEffective, 1);
      expect(missing.hasSupplierMinOrderQty, isFalse);
      expect(missing.stockCoversMinOrder, isTrue);

      final supplierOne = PartModel.fromJson({
        'id': 'p2',
        'name': 'Caucho',
        'price_usd': 10,
        'stock': 3,
        'min_order_qty': 1,
      });
      expect(supplierOne.minOrderQtyEffective, 1);
      expect(supplierOne.stockCoversMinOrder, isTrue);

      final belowStock = PartModel.fromJson({
        'id': 'p3',
        'name': 'Caucho',
        'price_usd': 10,
        'stock': 2,
        'min_order_qty': 3,
      });
      expect(belowStock.minOrderQtyEffective, 3);
      expect(belowStock.hasSupplierMinOrderQty, isTrue);
      expect(belowStock.stockCoversMinOrder, isFalse);
    });
  });

  test('header guess no confunde cantidad_minima con stock', () {
    final guessed = CatalogImportHeaderGuess.suggestAll([
      'sku',
      'nombre',
      'precio',
      'stock',
      'cantidad_minima',
    ]);
    expect(guessed[CatalogImportField.stock.key], 'stock');
    expect(guessed[CatalogImportField.minOrderQty.key], 'cantidad_minima');
  });

  test('carrito arranca en 1 sin MOQ de proveedor y respeta un MOQ mayor', () {
    final part = PartModel(
      id: 'p1',
      nombre: 'Caucho',
      precio: 10,
      stock: 20,
    );
    final cart = CartService.instance;
    cart.clear();
    cart.addOrIncrement(part, precioUnitarioAliadoRef: 11, delta: 1);
    expect(cart.lines, hasLength(1));
    expect(cart.lines.first.quantity, 1);

    cart.setQuantity('p1', 3);
    expect(cart.lines.first.quantity, 3);

    cart.clear();
    final moq = PartModel(
      id: 'p1m',
      nombre: 'Caucho',
      precio: 10,
      stock: 20,
      minOrderQty: 5,
    );
    cart.addOrIncrement(moq, precioUnitarioAliadoRef: 11, delta: 1);
    expect(cart.lines.first.quantity, 5);
    cart.setQuantity('p1m', 3);
    expect(cart.lines.first.quantity, 5);
    cart.setQuantity('p1m', 8);
    expect(cart.lines.first.quantity, 8);
    cart.clear();
  });

  test('carrito respeta un MOQ de 1 definido por el proveedor', () {
    final part = PartModel(
      id: 'p1b',
      nombre: 'Filtro',
      precio: 3,
      stock: 10,
      minOrderQty: 1,
    );
    final cart = CartService.instance;
    cart.clear();
    cart.addOrIncrement(part, precioUnitarioAliadoRef: 3, delta: 1);
    expect(cart.lines, hasLength(1));
    expect(cart.lines.first.quantity, 1);
    cart.clear();
  });

  test('carrito agrega remanente bajo el MOQ del SKU (piso 1)', () {
    final part = PartModel(
      id: 'p2',
      nombre: 'Aceite',
      precio: 4,
      stock: 3,
      minOrderQty: 6,
    );
    final cart = CartService.instance;
    cart.clear();
    cart.addOrIncrement(part, precioUnitarioAliadoRef: 4, delta: 6);
    expect(cart.lines, hasLength(1));
    expect(cart.lines.first.quantity, 3);
    cart.clear();
  });

  test('mínimo padre del proveedor permite combinar SKUs con stock bajo', () {
    final low = PartModel(
      id: 'low',
      nombre: 'Junta',
      precio: 2,
      stock: 1,
      minOrderQty: 5,
      ownerId: 'sup-1',
      ownerMinOrderUnits: 5,
    );
    final other = PartModel(
      id: 'other',
      nombre: 'Filtro',
      precio: 3,
      stock: 10,
      minOrderQty: 2,
      ownerId: 'sup-1',
      ownerMinOrderUnits: 5,
    );
    final cart = CartService.instance;
    cart.clear();
    cart.addOrIncrement(low, precioUnitarioAliadoRef: 2, delta: 1);
    cart.addOrIncrement(other, precioUnitarioAliadoRef: 3, delta: 1);
    expect(cart.lines, hasLength(2));
    expect(cart.lines.firstWhere((l) => l.part.id == 'low').quantity, 1);
    expect(cart.lines.firstWhere((l) => l.part.id == 'other').quantity, 1);
    expect(SupplierOrderMinUnits.selected(cart.lines), 2);
    expect(SupplierOrderMinUnits.meets(cart.lines), isFalse);
    expect(SupplierOrderMinUnits.missing(cart.lines), 3);
    cart.addOrIncrement(other, precioUnitarioAliadoRef: 3, delta: 3);
    expect(SupplierOrderMinUnits.selected(cart.lines), 5);
    expect(SupplierOrderMinUnits.meets(cart.lines), isTrue);
    cart.clear();
  });
}
