import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/inventory/product_min_order_qty.dart';

/// Piso y cantidad preferida de una línea del carrito.
///
/// Convivencia:
/// - **Mínimo padre** (`ownerMinOrderUnits`): las unidades de todos los SKU
///   del proveedor se suman; cada línea puede partir en 1.
/// - **Grupo combinado**: igual, piso 1; el acumulado se valida aparte.
/// - **MOQ por producto**: se exige como piso de línea solo cuando el stock
///   alcanza ese MOQ y no aplica un mínimo padre ni grupo combinado.
/// - **Stock bajo el MOQ del SKU**: se permite 1…stock para no bloquear el
///   remanente; esas unidades cuentan hacia el mínimo del proveedor.
abstract final class ProductLineOrderQty {
  static int lineFloor(PartModel part, {int? availableStock}) {
    final stock = availableStock ?? part.stockForSale;
    if (part.combinedMinimum != null) {
      return ProductMinOrderQty.absoluteFloor;
    }
    final supplierUnits = part.ownerMinOrderUnits;
    if (supplierUnits != null && supplierUnits >= 1) {
      return ProductMinOrderQty.absoluteFloor;
    }
    final moq = part.minOrderQtyEffective;
    if (stock > 0 && stock < moq) {
      return ProductMinOrderQty.absoluteFloor;
    }
    return moq;
  }

  /// Cantidad sugerida al agregar: el MOQ del SKU, o todo el stock si es menor.
  static int preferredAdd(PartModel part, {required int availableStock}) {
    if (availableStock < 1) return 0;
    final preferred = part.minOrderQtyEffective;
    return preferred <= availableStock ? preferred : availableStock;
  }

  /// Mensaje corto cuando el remanente no cubre el MOQ del SKU pero sí se puede pedir.
  static String? underSkuMinimumHint(PartModel part) {
    final stock = part.stockForSale;
    if (stock < 1 || stock >= part.minOrderQtyEffective) return null;
    if (part.ownerMinOrderUnits != null && part.ownerMinOrderUnits! >= 1) {
      return 'Quedan $stock unidad(es). Súmalas con otros productos de este '
          'proveedor para completar el mínimo del pedido.';
    }
    return 'Quedan $stock unidad(es) disponibles. Puedes pedirlas aunque el '
        'mínimo del producto sea mayor.';
  }
}
