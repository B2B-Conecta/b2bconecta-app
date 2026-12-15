/// Reglas de publicación, aviso y compra según el stock disponible.
///
/// La publicación acepta cualquier cantidad entera válida desde 0.
/// El aviso de bajo stock aplica cuando quedan entre 1 y 4 unidades.
abstract final class ProductStockRules {
  /// Por debajo de este umbral, y con stock positivo, se muestra bajo stock.
  static const lowStockBelow = 5;

  static bool isValidPublicationStock(int? stock) =>
      stock != null && stock >= 0;

  static bool isOutOfStock(int stockForSale) => stockForSale <= 0;

  static bool isLowStock(int stockForSale) =>
      stockForSale > 0 && stockForSale < lowStockBelow;

  /// Compra permitida con stock positivo. El MOQ del SKU y el mínimo del
  /// proveedor se validan en carrito/checkout; no bloquean la elegibilidad.
  static bool canPurchase({
    required bool isActive,
    required int stockForSale,
    int minOrderQty = 1,
  }) {
    // [minOrderQty] se conserva por compatibilidad; el remanente bajo el MOQ
    // del SKU puede sumarse al mínimo padre del proveedor.
    if (minOrderQty < 0) return false;
    if (!isActive || isOutOfStock(stockForSale)) return false;
    return true;
  }
}
