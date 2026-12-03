import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'importer_min_order.dart';
import 'cart_draft_storage.dart';
import 'checkout_attempt.dart';

/// Línea del carrito. Sus precios y disponibilidad se actualizan al restaurar.
class CartLine {
  CartLine({
    required this.part,
    required this.quantity,
    required this.precioUnitarioAliadoRef,
    this.unitPriceLocked = false,
  });

  final PartModel part;
  int quantity;

  /// Precio unitario REF/USD base (se recalcula al cambiar cantidad: volumen vs promo).
  double precioUnitarioAliadoRef;

  /// Precio fijado por un combo promocional; no se recalcula ni se re-descuenta.
  bool unitPriceLocked;
}

/// Carrito multi-importador (agrupa por importador en la UI).
class CartService extends ChangeNotifier {
  CartService();

  static final CartService instance = CartService();

  String? _accountKey;
  CartDraftStorage? _storage;
  Future<PartModel?> Function(String)? _loadProduct;
  Future<void> _pendingWrite = Future.value();
  int _generation = 0;
  bool restoring = false;
  String? storageMessage;
  String? restoreMessage;
  bool get canEdit => !restoring && _restoreFailed == false;
  bool _restoreFailed = false;
  int get accountRevision => _generation;
  bool invalidDraft = false;
  CheckoutAttempt? _checkoutAttempt;
  CheckoutAttempt? get pendingCheckoutAttempt => _checkoutAttempt;
  String get checkoutCartSignature {
    final entries = [
      for (final line in _lines) '${line.part.id}:${line.quantity}'
    ]..sort();
    return CheckoutAttempt.signatureFor(
        {'lines': entries, 'campaigns': promoAttributionPayloadForCheckout()});
  }

  /// Isolated by environment and user; changing accounts immediately clears RAM.
  Future<void> openAccount({
    required String? accountKey,
    required CartDraftStorage storage,
    required Future<PartModel?> Function(String) loadProduct,
    bool retry = false,
  }) async {
    if (_accountKey == accountKey && !retry) return;
    final generation = ++_generation;
    _accountKey = accountKey;
    _storage = storage;
    _loadProduct = loadProduct;
    _lines.clear();
    _checkoutAttempt = null;
    _promoCampaignByImportadorId.clear();
    _promoUsdLockImportadorIds.clear();
    _comboPriceUsdByImportadorId.clear();
    _supplierCurrencies.clear();
    storageMessage = null;
    restoreMessage = null;
    _restoreFailed = false;
    invalidDraft = false;
    restoring = accountKey != null;
    notifyListeners();
    if (accountKey == null) return;
    try {
      await _pendingWrite;
      final raw = await storage.read(accountKey);
      if (generation != _generation) return;
      if (raw != null) {
        final draft = jsonDecode(raw) as Map<String, dynamic>;
        if (draft['version'] != 1 || draft['lines'] is! List) {
          throw const FormatException('Carrito incompatible');
        }
        _checkoutAttempt = CheckoutAttempt.fromJson(draft['checkout_attempt']);
        final entries = (draft['lines'] as List).take(200);
        var adjusted = false;
        final restored = <CartLine>[];
        final seen = <String>{};
        for (final entry in entries) {
          final id = entry['id'] as String;
          final quantity = entry['quantity'] as int;
          if (id.isEmpty || quantity < 1 || !seen.add(id)) continue;
          final part = await loadProduct(id);
          if (generation != _generation) return;
          if (part == null ||
              !part.isActive ||
              part.ownerId == null ||
              part.stockForSale < part.minOrderQtyEffective) {
            adjusted = true;
            continue;
          }
          final qty =
              quantity.clamp(part.minOrderQtyEffective, part.stockForSale);
          adjusted = adjusted || qty != quantity;
          final locked = entry is Map && entry['unit_price_locked'] == true;
          final savedUnit = entry is Map && entry['unit_price'] is num
              ? (entry['unit_price'] as num).toDouble()
              : null;
          restored.add(CartLine(
            part: part,
            quantity: qty,
            precioUnitarioAliadoRef: locked &&
                    savedUnit != null &&
                    savedUnit > 0
                ? savedUnit
                : part.precioUnitarioParaAliado(quantity: qty),
            unitPriceLocked: locked && savedUnit != null && savedUnit > 0,
          ));
        }
        if (generation != _generation) return;
        _lines.addAll(restored);
        final campaigns = draft['campaigns'];
        if (campaigns is Map) {
          for (final entry in campaigns.entries) {
            if (entry.key is String &&
                entry.value is String &&
                _lines.any((line) => line.part.ownerId == entry.key)) {
              _promoCampaignByImportadorId[entry.key as String] =
                  entry.value as String;
            }
          }
        }
        final usdLocks = draft['promo_usd_locks'];
        if (usdLocks is List) {
          for (final raw in usdLocks) {
            final id = raw?.toString().trim() ?? '';
            if (id.isNotEmpty &&
                _lines.any((line) => line.part.ownerId == id)) {
              _promoUsdLockImportadorIds.add(id);
              _supplierCurrencies[id] = true;
            }
          }
        }
        final comboPrices = draft['combo_price_usd'];
        if (comboPrices is Map) {
          for (final entry in comboPrices.entries) {
            final id = entry.key?.toString().trim() ?? '';
            final price = entry.value is num
                ? (entry.value as num).toDouble()
                : double.tryParse('${entry.value}');
            if (id.isNotEmpty &&
                price != null &&
                price > 0 &&
                _lines.any((line) => line.part.ownerId == id)) {
              _comboPriceUsdByImportadorId[id] = price;
              _promoUsdLockImportadorIds.add(id);
              _supplierCurrencies[id] = true;
            }
          }
        }
        if (adjusted) {
          restoreMessage =
              'Actualizamos tu carrito según la disponibilidad. Revisa las cantidades y los precios.';
        }
        final currencies = draft['supplier_currencies'];
        if (currencies is Map) {
          for (final entry in currencies.entries) {
            if (entry.key is String &&
                entry.value is bool &&
                _lines.any((line) => line.part.ownerId == entry.key)) {
              final locked = _promoUsdLockImportadorIds.contains(entry.key);
              _supplierCurrencies[entry.key as String] =
                  locked ? true : entry.value as bool;
            }
          }
        }
      }
    } on FormatException {
      if (generation != _generation) return;
      invalidDraft = true;
      _restoreFailed = true;
      storageMessage =
          'El carrito guardado no se puede leer. Puedes iniciar uno nuevo.';
    } on TypeError {
      if (generation != _generation) return;
      invalidDraft = true;
      _restoreFailed = true;
      storageMessage =
          'El carrito guardado no se puede leer. Puedes iniciar uno nuevo.';
    } catch (_) {
      if (generation != _generation) return;
      _restoreFailed = true;
      storageMessage =
          'No pudimos recuperar tu carrito. Reintenta para conservar tus productos.';
    } finally {
      if (generation == _generation) {
        restoring = false;
        notifyListeners();
      }
    }
  }

  Future<void> retryRestore() async {
    final storage = _storage;
    final loader = _loadProduct;
    if (storage == null || loader == null || restoring) return;
    await openAccount(
        accountKey: _accountKey,
        storage: storage,
        loadProduct: loader,
        retry: true);
  }

  void discardInvalidDraft() {
    if (!invalidDraft || restoring) return;
    invalidDraft = false;
    _restoreFailed = false;
    storageMessage = null;
    clear();
  }

  void _prunePromoState() {
    final owners = _lines
        .map((line) => line.part.ownerId?.trim())
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();
    _promoCampaignByImportadorId.removeWhere((id, _) => !owners.contains(id));
    _promoUsdLockImportadorIds.removeWhere((id) => !owners.contains(id));
    _comboPriceUsdByImportadorId.removeWhere((id, _) => !owners.contains(id));
    _supplierCurrencies.removeWhere((id, _) => !owners.contains(id));
    for (final id in _promoUsdLockImportadorIds) {
      _supplierCurrencies[id] = true;
    }
  }

  void _changed({bool prune = true}) {
    if (prune) _prunePromoState();
    notifyListeners();
    final key = _accountKey;
    final storage = _storage;
    if (key == null || storage == null || !canEdit) return;
    final value = jsonEncode({
      'version': 1,
      'lines': [
        for (final line in _lines)
          {
            'id': line.part.id,
            'quantity': line.quantity,
            'unit_price': line.precioUnitarioAliadoRef,
            'unit_price_locked': line.unitPriceLocked,
          }
      ],
      'campaigns': promoAttributionPayloadForCheckout(),
      'promo_usd_locks': _promoUsdLockImportadorIds.toList()..sort(),
      'combo_price_usd': _comboPriceUsdByImportadorId,
      'supplier_currencies': supplierCurrencyPreferences,
      if (_checkoutAttempt != null)
        'checkout_attempt': _checkoutAttempt!.toJson(),
    });
    final generation = _generation;
    _pendingWrite = _pendingWrite.then((_) async {
      await storage.write(key, value);
      if (generation == _generation && storageMessage != null) {
        storageMessage = null;
        notifyListeners();
      }
    }).catchError((Object _) {
      if (generation != _generation) return;
      storageMessage =
          'Tu carrito sigue abierto, pero no se pudo guardar en este dispositivo.';
      notifyListeners();
    });
  }

  Future<void> get saved => _pendingWrite;

  Future<CheckoutAttempt> prepareCheckoutAttempt(String signature,
      {required Future<String?> Function(String id) resolve}) async {
    final generation = _generation;
    final previous = _checkoutAttempt;
    if (previous != null) {
      final orderId = await resolve(previous.id);
      if (generation != _generation) throw StateError('La cuenta cambió.');
      if (orderId != null && orderId.isNotEmpty) {
        throw CheckoutRecoveredException(orderId,
            samePayload: previous.signature == signature);
      }
      _checkoutAttempt = null;
    }
    _checkoutAttempt ??=
        CheckoutAttempt.create(signature, cartSignature: checkoutCartSignature);
    _changed();
    await saved;
    if (generation != _generation || storageMessage != null) {
      throw StateError(
          'No se pudo guardar la confirmación. Intenta de nuevo antes de enviar.');
    }
    return _checkoutAttempt!;
  }

  void completeCheckout() {
    _checkoutAttempt = null;
    clear();
  }

  void acknowledgeCheckout() {
    _checkoutAttempt = null;
    _changed();
  }

  final List<CartLine> _lines = [];
  final Map<String, String> _promoCampaignByImportadorId = {};
  /// Proveedores cuyo carrito incluye un combo promocional (pago solo en USD).
  final Set<String> _promoUsdLockImportadorIds = {};
  /// Monto promocional fijo del combo por proveedor (USD).
  final Map<String, double> _comboPriceUsdByImportadorId = {};
  final Map<String, bool> _supplierCurrencies = {};

  Map<String, bool> get supplierCurrencyPreferences => {
        for (final owner in _lines
            .map((line) => line.part.ownerId)
            .whereType<String>()
            .toSet())
          if (_supplierCurrencies.containsKey(owner) ||
              _promoUsdLockImportadorIds.contains(owner))
            owner: _promoUsdLockImportadorIds.contains(owner)
                ? true
                : _supplierCurrencies[owner]!,
      };

  bool importadorRequiresUsdForPromo(String? importadorId) {
    final id = importadorId?.trim();
    if (id == null || id.isEmpty) return false;
    return _promoUsdLockImportadorIds.contains(id);
  }

  double? comboPriceUsdForImportador(String? importadorId) {
    final id = importadorId?.trim();
    if (id == null || id.isEmpty) return null;
    return _comboPriceUsdByImportadorId[id];
  }

  void setSupplierCurrencies(Map<String, bool> choices) {
    if (!canEdit) return;
    var changed = false;
    for (final entry in choices.entries) {
      final lines =
          _lines.where((line) => line.part.ownerId == entry.key).toList();
      if (lines.isEmpty) continue;
      final usd = entry.value ||
          lines.any((line) => line.part.ownerPagoSoloDivisas) ||
          _promoUsdLockImportadorIds.contains(entry.key);
      if (_supplierCurrencies[entry.key] != usd) {
        _supplierCurrencies[entry.key] = usd;
        changed = true;
      }
    }
    if (changed) _changed();
  }

  List<CartLine> get lines => List.unmodifiable(_lines);

  /// Campaña promocional (E1.2) asociada al pedido por importador, vía CTA del catálogo.
  Map<String, String> get promoCampaignByImportadorId =>
      Map.unmodifiable(_promoCampaignByImportadorId);

  void setPromoAttribution({
    required String importadorId,
    required String campaignId,
    bool requireUsd = false,
    double? comboPriceUsd,
  }) {
    if (!canEdit) return;
    final imp = importadorId.trim();
    final camp = campaignId.trim();
    if (imp.isEmpty || camp.isEmpty) return;
    _promoCampaignByImportadorId[imp] = camp;
    if (requireUsd) {
      _promoUsdLockImportadorIds.add(imp);
      _supplierCurrencies[imp] = true;
      final price = comboPriceUsd;
      if (price != null && price > 0) {
        _comboPriceUsdByImportadorId[imp] = double.parse(price.toStringAsFixed(2));
      }
    }
    // No prune aquí: el combo puede atribuirse justo antes de insertar líneas.
    _changed(prune: false);
  }

  /// Inserta el combo completo, fija precios unitarios y bloquea pago a USD.
  void addPromoComboBundle({
    required String importadorId,
    required String campaignId,
    required double comboPriceUsd,
    required List<({PartModel part, int quantity, double unitPrice})> items,
  }) {
    if (!canEdit || items.isEmpty) return;
    final imp = importadorId.trim();
    final camp = campaignId.trim();
    if (imp.isEmpty || camp.isEmpty || comboPriceUsd <= 0) return;

    for (final item in items) {
      if (item.quantity < 1 || item.unitPrice <= 0) continue;
      _upsertLine(
        item.part,
        delta: item.quantity,
        unitPrice: item.unitPrice,
        lockUnitPrice: true,
        enforceLineMinOrder: false,
        notify: false,
      );
    }
    _promoCampaignByImportadorId[imp] = camp;
    _promoUsdLockImportadorIds.add(imp);
    _comboPriceUsdByImportadorId[imp] =
        double.parse(comboPriceUsd.toStringAsFixed(2));
    _supplierCurrencies[imp] = true;
    _changed();
  }

  String? promoCampaignIdForImportador(String? importadorId) {
    final id = importadorId?.trim();
    if (id == null || id.isEmpty) return null;
    return _promoCampaignByImportadorId[id];
  }

  bool importadorHasPromoAttribution(String? importadorId) =>
      promoCampaignIdForImportador(importadorId) != null;

  /// Mapa listo para RPC checkout (`importador_id` → `campaign_id`).
  Map<String, String> promoAttributionPayloadForCheckout() {
    final owners = _lines
        .map((l) => l.part.ownerId?.trim())
        .whereType<String>()
        .where((e) => e.isNotEmpty)
        .toSet();
    final out = <String, String>{};
    for (final oid in owners) {
      final cid = _promoCampaignByImportadorId[oid];
      if (cid != null && cid.isNotEmpty) out[oid] = cid;
    }
    return out;
  }

  void clearPromoAttributions() {
    if (!canEdit) return;
    if (_promoCampaignByImportadorId.isEmpty &&
        _promoUsdLockImportadorIds.isEmpty &&
        _comboPriceUsdByImportadorId.isEmpty) {
      return;
    }
    _promoCampaignByImportadorId.clear();
    _promoUsdLockImportadorIds.clear();
    _comboPriceUsdByImportadorId.clear();
    _changed();
  }

  int get itemCount => _lines.fold<int>(0, (s, e) => s + e.quantity);

  bool get isEmpty => _lines.isEmpty;

  /// Agrupa líneas por nombre de negocio del importador.
  Map<String, List<CartLine>> get linesGroupedByImporterName {
    final map = <String, List<CartLine>>{};
    for (final line in _lines) {
      final name = line.part.ownerBusinessName?.trim().isNotEmpty == true
          ? line.part.ownerBusinessName!.trim()
          : 'Importador';
      map.putIfAbsent(name, () => []).add(line);
    }
    return map;
  }

  /// Agrupa líneas por `ownerId` del importador (checkout logística).
  Map<String, List<CartLine>> get linesGroupedByImportadorId {
    final map = <String, List<CartLine>>{};
    for (final line in _lines) {
      final id = line.part.ownerId?.trim();
      if (id == null || id.isEmpty) continue;
      map.putIfAbsent(id, () => []).add(line);
    }
    return map;
  }

  /// Stable identity prevents merging distinct businesses with the same name.
  Map<String, List<CartLine>> get supplierGroups {
    final groups = <String, List<CartLine>>{};
    for (final line in _lines) {
      final id = line.part.ownerId?.trim();
      final key = id == null || id.isEmpty ? 'product:${line.part.id}' : id;
      groups.putIfAbsent(key, () => []).add(line);
    }
    return groups;
  }

  String importadorDisplayName(String importadorId) {
    for (final line in _lines) {
      if (line.part.ownerId == importadorId) {
        final name = line.part.ownerBusinessName?.trim();
        if (name != null && name.isNotEmpty) return name;
      }
    }
    return 'Importador';
  }

  void _upsertLine(
    PartModel part, {
    required int delta,
    required double unitPrice,
    bool lockUnitPrice = false,
    bool enforceLineMinOrder = true,
    bool notify = true,
  }) {
    if (!canEdit || !part.isActive || delta < 1) return;
    final maxStock = part.stockForSale;
    final minQty = part.minOrderQtyEffective;
    if (maxStock < 1) return;
    if (enforceLineMinOrder && maxStock < minQty) return;
    final idx = _lines.indexWhere((l) => l.part.id == part.id);
    if (idx >= 0) {
      final existing = _lines[idx];
      final next = existing.quantity + delta;
      existing.quantity = next > maxStock ? maxStock : next;
      if (enforceLineMinOrder && existing.quantity < minQty) {
        existing.quantity = minQty;
      }
      if (lockUnitPrice && unitPrice > 0) {
        existing.precioUnitarioAliadoRef = unitPrice;
        existing.unitPriceLocked = true;
      } else if (!existing.unitPriceLocked) {
        existing.precioUnitarioAliadoRef =
            existing.part.precioUnitarioParaAliado(quantity: existing.quantity);
      }
    } else {
      var q = enforceLineMinOrder && delta < minQty ? minQty : delta;
      if (q > maxStock) q = maxStock;
      if (q < 1) return;
      final cascada = part.precioUnitarioParaAliado(quantity: q);
      final unit = lockUnitPrice && unitPrice > 0
          ? unitPrice
          : (cascada > 0 ? cascada : unitPrice);
      _lines.add(
        CartLine(
          part: part,
          quantity: q,
          precioUnitarioAliadoRef: unit,
          unitPriceLocked: lockUnitPrice && unitPrice > 0,
        ),
      );
    }
    if (notify) _changed();
  }

  void addOrIncrement(
    PartModel part, {
    required double precioUnitarioAliadoRef,
    int delta = 1,
    bool enforceLineMinOrder = true,
    bool useProvidedUnitPrice = false,
  }) {
    _upsertLine(
      part,
      delta: delta,
      unitPrice: precioUnitarioAliadoRef,
      lockUnitPrice: useProvidedUnitPrice,
      enforceLineMinOrder: enforceLineMinOrder,
    );
  }

  /// Adds a campaign item while refreshing the cart line with the campaign's
  /// discounted product snapshot when that SKU is already in the cart.
  void addPromotionalProduct(PartModel part, {required int delta}) {
    if (!canEdit || !part.isActive || delta < 1) return;
    final idx = _lines.indexWhere((line) => line.part.id == part.id);
    if (idx < 0) {
      addOrIncrement(
        part,
        delta: delta,
        precioUnitarioAliadoRef: part.precioUnitarioParaAliado(quantity: delta),
      );
      return;
    }
    final existing = _lines[idx];
    final total = existing.quantity + delta;
    if (part.stockForSale < part.minOrderQtyEffective ||
        total > part.stockForSale) return;
    final quantity = total < part.minOrderQtyEffective
        ? part.minOrderQtyEffective
        : total;
    existing.quantity = quantity;
    if (!existing.unitPriceLocked) {
      existing.precioUnitarioAliadoRef =
          part.precioUnitarioParaAliado(quantity: quantity);
    }
    _changed();
  }

  void removeProduct(String productId) {
    if (!canEdit) return;
    _lines.removeWhere((l) => l.part.id == productId);
    _changed();
  }

  void setQuantity(
    String productId,
    int qty, {
    bool enforceLineMinOrder = true,
  }) {
    if (!canEdit) return;
    final idx = _lines.indexWhere((l) => l.part.id == productId);
    if (idx < 0) return;
    final line = _lines[idx];
    final maxStock = line.part.stockForSale;
    final minQty = line.part.minOrderQtyEffective;
    if (qty < 1) {
      _lines.removeAt(idx);
      _changed();
      return;
    }
    // Cantidades de combo promocional quedan fijas.
    if (line.unitPriceLocked) return;
    var next = enforceLineMinOrder && qty < minQty ? minQty : qty;
    line.quantity = next > maxStock ? maxStock : next;
    line.precioUnitarioAliadoRef =
        line.part.precioUnitarioParaAliado(quantity: line.quantity);
    _changed();
  }

  void clear() {
    if (!canEdit) return;
    _lines.clear();
    _promoCampaignByImportadorId.clear();
    _promoUsdLockImportadorIds.clear();
    _comboPriceUsdByImportadorId.clear();
    _supplierCurrencies.clear();
    _changed();
  }

  /// Suma en REF (fuente de verdad); BS solo en UI con tasa.
  double totalRef() => cartLinesSubtotalRef(_lines);

  List<ImporterMinOrderProgress> importerMinOrderProgress() =>
      importerMinOrderProgressFor(supplierGroups.entries);

  bool get meetsAllImporterMinOrders =>
      importerMinOrderProgress().every((e) => e.meets);
}
