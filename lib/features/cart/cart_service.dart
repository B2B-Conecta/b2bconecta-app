import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:motolink_pro_app/features/catalog/part_model.dart';
import '../catalog/promo_campaign_model.dart';
import 'importer_min_order.dart';
import 'cart_draft_storage.dart';
import 'checkout_attempt.dart';
import 'product_line_order_qty.dart';

/// Línea del carrito. Sus precios y disponibilidad se actualizan al restaurar.
class CartLine {
  CartLine({
    required this.part,
    required this.quantity,
    required this.precioUnitarioAliadoRef,
    this.comboCampaignId,
    this.comboUnitsPerProduct,
    this.comboPriceCents,
  });

  final PartModel part;
  int quantity;

  /// Precio unitario REF (se recalcula al cambiar cantidad: volumen vs promo).
  double precioUnitarioAliadoRef;
  final String? comboCampaignId;
  final int? comboUnitsPerProduct;
  final int? comboPriceCents;
  bool get unitPriceLocked => isCombo;
  bool get isCombo => comboCampaignId != null;
  String get key => isCombo ? '$comboCampaignId:${part.id}' : part.id;

  Map<String, dynamic> get checkoutPayload => {
        'product_id': part.id,
        'cantidad': quantity,
        if (isCombo) ...{
          'combo_campaign_id': comboCampaignId,
          'combo_price_cents': comboPriceCents,
        } else
          'expected_unit_ref_usd':
              ((precioUnitarioAliadoRef * 10000).round()) / 10000,
      };

  CartLine snapshot() => CartLine(
        part: part,
        quantity: quantity,
        precioUnitarioAliadoRef: precioUnitarioAliadoRef,
        comboCampaignId: comboCampaignId,
        comboUnitsPerProduct: comboUnitsPerProduct,
        comboPriceCents: comboPriceCents,
      );
}

/// Carrito multi-importador (agrupa por importador en la UI).
class CartService extends ChangeNotifier {
  CartService();

  static final CartService instance = CartService();

  String? _accountKey;
  CartDraftStorage? _storage;
  Future<PartModel?> Function(String)? _loadProduct;
  Future<List<PromoCampaignModel>> Function()? _loadPromos;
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
    final entries = [for (final line in _lines) '${line.key}:${line.quantity}']
      ..sort();
    return CheckoutAttempt.signatureFor(
        {'lines': entries, 'campaigns': promoAttributionPayloadForCheckout()});
  }

  /// Isolated by environment and user; changing accounts immediately clears RAM.
  Future<void> openAccount({
    required String? accountKey,
    required CartDraftStorage storage,
    required Future<PartModel?> Function(String) loadProduct,
    Future<List<PromoCampaignModel>> Function()? loadPromos,
    bool retry = false,
  }) async {
    if (_accountKey == accountKey && !retry) return;
    final generation = ++_generation;
    _accountKey = accountKey;
    _storage = storage;
    _loadProduct = loadProduct;
    _loadPromos = loadPromos;
    _lines.clear();
    _checkoutAttempt = null;
    _promoCampaignByImportadorId.clear();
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
        var removedLegacyCombo = false;
        // Avisos por variante (stock cambió): nombran la variante y su disponibilidad.
        final stockNotes = <String>[];
        var otherAdjusted = false;
        final restored = <CartLine>[];
        final seen = <(String?, String)>{};
        final incompleteCombos = <String>{};
        Future<Map<String, PromoCampaignModel>>? promoLoad;
        final comboCampaigns = <String, PromoCampaignModel>{};
        for (final entry in entries) {
          final id = entry['id'] as String;
          final quantity = entry['quantity'] as int;
          final combo = entry['combo'] as String?;
          final perProduct = entry['combo_units'] as int?;
          final cents = entry['combo_price_cents'] as int?;
          if (entry['unit_price_locked'] == true ||
              (combo != null && (loadPromos == null || cents == null))) {
            adjusted = true;
            removedLegacyCombo = true;
            if (combo != null) incompleteCombos.add(combo);
            continue;
          }
          if (id.isEmpty || quantity < 1 || !seen.add((combo, id))) {
            if (combo != null) incompleteCombos.add(combo);
            continue;
          }
          final part = await loadProduct(id);
          if (generation != _generation) return;
          PromoCampaignModel? campaign;
          if (combo != null && loadPromos != null) {
            promoLoad ??= loadPromos().then((promos) => {
                  for (final promo in promos)
                    if (promo.isActive &&
                        promo.isScheduleLive &&
                        promo.opensCombo)
                      promo.id: promo,
                });
            campaign = (await promoLoad)[combo];
            if (generation != _generation) return;
            if (campaign == null ||
                campaign.productQuantities[id] != perProduct ||
                campaign.fixedComboPriceCents != cents ||
                campaign.importadorId != part?.ownerId) {
              incompleteCombos.add(combo);
              continue;
            }
            comboCampaigns[combo] = campaign;
          }
          if (part == null ||
              !part.isActive ||
              part.ownerId == null ||
              (combo == null
                  ? part.stockForSale < 1
                  : perProduct == null ||
                      perProduct < 1 ||
                      quantity % perProduct != 0 ||
                      part.stockForSale < quantity)) {
            adjusted = true;
            if (combo != null) incompleteCombos.add(combo);
            if (combo == null &&
                part != null &&
                part.isActive &&
                part.stockForSale < 1) {
              stockNotes.add(
                  '«${_variantTitle(part)}»: sin stock; se quitó del carrito.');
            } else {
              otherAdjusted = true;
            }
            continue;
          }
          final qty = combo == null
              ? quantity.clamp(
                  ProductLineOrderQty.lineFloor(part),
                  part.stockForSale,
                )
              : quantity;
          if (combo == null && qty != quantity) {
            stockNotes.add(
                '«${_variantTitle(part)}»: pediste $quantity uds y quedan ${part.stockForSale} uds.');
          }
          adjusted = adjusted || qty != quantity;
          restored.add(campaign == null
              ? CartLine(
                  part: part,
                  quantity: qty,
                  precioUnitarioAliadoRef:
                      part.precioUnitarioParaAliado(quantity: qty),
                )
              : _buildComboLine(part, campaign, qty ~/ perProduct!));
        }
        if (generation != _generation) return;
        for (final entry in comboCampaigns.entries) {
          final items =
              restored.where((line) => line.comboCampaignId == entry.key);
          if (items.length != entry.value.productQuantities.length ||
              items
                      .map(
                          (line) => line.quantity ~/ line.comboUnitsPerProduct!)
                      .toSet()
                      .length !=
                  1) {
            incompleteCombos.add(entry.key);
          }
        }
        final stockTotals = <String, int>{};
        for (final line in restored) {
          stockTotals.update(line.part.id, (qty) => qty + line.quantity,
              ifAbsent: () => line.quantity);
        }
        for (final line in restored.where((line) => line.isCombo)) {
          if (stockTotals[line.part.id]! > line.part.stockForSale) {
            incompleteCombos.add(line.comboCampaignId!);
          }
        }
        adjusted = adjusted || incompleteCombos.isNotEmpty;
        restored.removeWhere(
            (line) => incompleteCombos.contains(line.comboCampaignId));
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
        if (adjusted) {
          const generic =
              'Actualizamos tu carrito según la disponibilidad o vigencia de las promociones. Revisa los productos y precios.';
          restoreMessage = removedLegacyCombo
              ? 'Vuelve a agregar los combos anteriores desde Promociones.'
              : [
                  if (stockNotes.isNotEmpty)
                    '${stockNotes.join(' ')} Revisa la cantidad antes de confirmar.',
                  if (stockNotes.isEmpty ||
                      otherAdjusted ||
                      incompleteCombos.isNotEmpty)
                    generic,
                ].join(' ');
        }
        final currencies = draft['supplier_currencies'];
        if (currencies is Map) {
          for (final entry in currencies.entries) {
            if (entry.key is String &&
                entry.value is bool &&
                _lines.any((line) => line.part.ownerId == entry.key)) {
              _supplierCurrencies[entry.key as String] = entry.value as bool;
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
        loadPromos: _loadPromos,
        retry: true);
  }

  void discardInvalidDraft() {
    if (!invalidDraft || restoring) return;
    invalidDraft = false;
    _restoreFailed = false;
    storageMessage = null;
    clear();
  }

  void _changed() {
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
            if (line.isCombo) ...{
              'combo': line.comboCampaignId,
              'combo_units': line.comboUnitsPerProduct,
              'combo_price_cents': line.comboPriceCents,
            },
          }
      ],
      'campaigns': promoAttributionPayloadForCheckout(),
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
  final Map<String, bool> _supplierCurrencies = {};

  Map<String, bool> get supplierCurrencyPreferences => {
        for (final owner in _lines
            .map((line) => line.part.ownerId)
            .whereType<String>()
            .toSet())
          if (_supplierCurrencies.containsKey(owner) ||
              importadorRequiresUsdForPromo(owner))
            owner: importadorRequiresUsdForPromo(owner) ||
                _supplierCurrencies[owner] == true,
      };

  bool importadorRequiresUsdForPromo(String? ownerId) =>
      _lines.any((line) => line.isCombo && line.part.ownerId == ownerId);

  double? comboPriceUsdForImportador(String? ownerId) {
    final items =
        _lines.where((line) => line.isCombo && line.part.ownerId == ownerId);
    if (items.isEmpty) return null;
    return items.fold<double>(0,
        (total, line) => total + line.precioUnitarioAliadoRef * line.quantity);
  }

  void setSupplierCurrencies(Map<String, bool> choices) {
    if (!canEdit) return;
    var changed = false;
    for (final entry in choices.entries) {
      final lines =
          _lines.where((line) => line.part.ownerId == entry.key).toList();
      if (lines.isEmpty || importadorRequiresUsdForPromo(entry.key)) continue;
      final usd =
          entry.value || lines.any((line) => line.part.ownerPagoSoloDivisas);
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
  }) {
    if (!canEdit) return;
    final imp = importadorId.trim();
    final camp = campaignId.trim();
    if (imp.isEmpty || camp.isEmpty) return;
    _promoCampaignByImportadorId[imp] = camp;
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
    if (_promoCampaignByImportadorId.isEmpty) return;
    _promoCampaignByImportadorId.clear();
    _changed();
  }

  int get itemCount => _lines.fold<int>(0, (s, e) => s + e.quantity);

  bool get isEmpty => _lines.isEmpty;

  /// Agrupa líneas por nombre de negocio del importador.
  Map<String, List<CartLine>> get linesGroupedByImporterName {
    final map = <String, List<CartLine>>{};
    for (final line in _lines) {
      final name = line.part.displaySupplierName;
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
        return line.part.displaySupplierName;
      }
    }
    return 'Importador';
  }

  void addOrIncrement(
    PartModel part, {
    required double precioUnitarioAliadoRef,
    int delta = 1,
    bool enforceLineMinOrder = true,
  }) {
    if (!canEdit || !part.isActive || delta < 1) return;
    final maxStock = individualStock(part);
    final minQty = enforceLineMinOrder
        ? ProductLineOrderQty.lineFloor(part, availableStock: maxStock)
        : 1;
    if (maxStock < 1) return;
    final idx = _lines.indexWhere((l) => !l.isCombo && l.part.id == part.id);
    if (idx >= 0) {
      final existing = _lines[idx];
      final next = existing.quantity + delta;
      existing.quantity = next > maxStock ? maxStock : next;
      if (enforceLineMinOrder && existing.quantity < minQty) {
        existing.quantity = minQty > maxStock ? maxStock : minQty;
      }
      existing.precioUnitarioAliadoRef =
          existing.part.precioUnitarioParaAliado(quantity: existing.quantity);
    } else {
      var q = enforceLineMinOrder && delta < minQty ? minQty : delta;
      if (q > maxStock) q = maxStock;
      if (q < 1) return;
      final cascada = part.precioUnitarioParaAliado(quantity: q);
      _lines.add(
        CartLine(
          part: part,
          quantity: q,
          precioUnitarioAliadoRef:
              cascada > 0 ? cascada : precioUnitarioAliadoRef,
        ),
      );
    }
    _changed();
  }

  /// Add units of a regular promotional SKU without touching its combo lines.
  void addPromotionalProduct(PartModel part, {required int delta}) {
    if (!canEdit || !part.isActive || delta < 1) return;
    final existing =
        _lines.indexWhere((line) => !line.isCombo && line.part.id == part.id);
    final stock = individualStock(part);
    final current = existing < 0 ? 0 : _lines[existing].quantity;
    final minimum = ProductLineOrderQty.lineFloor(part, availableStock: stock);
    if (stock < 1 || current + delta > stock) return;
    final quantity = (current + delta).clamp(minimum, stock);
    final line = CartLine(
      part: part,
      quantity: quantity,
      precioUnitarioAliadoRef:
          part.precioUnitarioParaAliado(quantity: quantity),
    );
    if (existing < 0) {
      _lines.add(line);
    } else {
      _lines[existing] = line;
    }
    _changed();
  }

  void removeProduct(String productId) {
    if (!canEdit) return;
    _lines.removeWhere((l) => !l.isCombo && l.part.id == productId);
    _changed();
  }

  /// Completa la selección en una sola actualización de la bolsa.
  bool includePromoProducts({
    required String importerId,
    required String campaignId,
    required List<PartModel> parts,
  }) {
    if (!canEdit || importerId.isEmpty || campaignId.isEmpty || parts.isEmpty) {
      return false;
    }

    final selections = <String, CartLine>{};
    for (final part in parts) {
      final existing =
          _lines.indexWhere((line) => !line.isCombo && line.part.id == part.id);
      final existingQty = existing < 0 ? 0 : _lines[existing].quantity;
      final stock = individualStock(part);
      final minimum =
          ProductLineOrderQty.lineFloor(part, availableStock: stock);
      final preferred =
          ProductLineOrderQty.preferredAdd(part, availableStock: stock);
      final quantity =
          existingQty >= minimum ? existingQty : preferred;
      if (part.id.isEmpty ||
          selections.containsKey(part.id) ||
          !part.isActive ||
          part.ownerId?.trim() != importerId ||
          quantity > stock ||
          quantity < 1) {
        return false;
      }

      selections[part.id] = CartLine(
        part: part,
        quantity: quantity,
        precioUnitarioAliadoRef: part.precioUnitarioParaAliado(
          quantity: quantity,
        ),
      );
    }

    for (var i = 0; i < _lines.length; i++) {
      if (_lines[i].isCombo) continue;
      final replacement = selections.remove(_lines[i].part.id);
      if (replacement != null) _lines[i] = replacement;
    }
    _lines.addAll(selections.values);
    _promoCampaignByImportadorId[importerId] = campaignId;
    _changed();
    return true;
  }

  /// Impide confirmar si alguna línea quedó sin stock o supera lo disponible.
  bool get hasUnavailableStock {
    final totals = <String, int>{};
    for (final line in _lines) {
      if (!line.part.isActive || line.part.stockForSale < 1) return true;
      totals.update(
        line.part.id,
        (quantity) => quantity + line.quantity,
        ifAbsent: () => line.quantity,
      );
    }
    for (final line in _lines) {
      if ((totals[line.part.id] ?? 0) > line.part.stockForSale) return true;
    }
    return false;
  }

  int individualStock(PartModel part) =>
      part.stockForSale -
      _lines
          .where((line) => line.isCombo && line.part.id == part.id)
          .fold(0, (quantity, line) => quantity + line.quantity);

  int maxPromoCombos(PromoCampaignModel campaign, List<PartModel> parts) {
    if (!canEdit ||
        !campaign.opensCombo ||
        campaign.fixedComboPriceCents == null ||
        !campaign.isActive ||
        !campaign.isScheduleLive ||
        parts.length != campaign.productQuantities.length) return 0;
    var maximum = 2147483647;
    final seen = <String>{};
    for (final part in parts) {
      final units = campaign.productQuantities[part.id];
      if (units == null ||
          units < 1 ||
          !seen.add(part.id) ||
          !part.isActive ||
          part.ownerId?.trim() != campaign.importadorId?.trim()) return 0;
      final otherUnits = _lines
          .where((line) =>
              line.comboCampaignId != campaign.id && line.part.id == part.id)
          .fold<int>(0, (qty, line) => qty + line.quantity);
      final remaining = part.stockForSale - otherUnits;
      final available = remaining.clamp(0, 2147483647) ~/ units;
      if (available < maximum) maximum = available;
    }
    return maximum < 0 ? 0 : maximum;
  }

  int promoComboCount(String campaignId) {
    for (final line in _lines) {
      if (line.comboCampaignId == campaignId &&
          line.comboUnitsPerProduct != null) {
        return line.quantity ~/ line.comboUnitsPerProduct!;
      }
    }
    return 0;
  }

  bool setPromoCombo(
      PromoCampaignModel campaign, List<PartModel> parts, int count) {
    if (count < 1 || count > maxPromoCombos(campaign, parts)) return false;
    final selection = <CartLine>[
      for (final source in parts) _buildComboLine(source, campaign, count),
    ];
    _lines.removeWhere((line) => line.comboCampaignId == campaign.id);
    _lines.addAll(selection);
    _changed();
    return true;
  }

  CartLine _buildComboLine(
      PartModel source, PromoCampaignModel campaign, int count) {
    final units = campaign.productQuantities[source.id]!;
    final lineCents = campaign.fixedComboLineCents(source.id);
    final quantity = units * count;
    return CartLine(
      part: source,
      quantity: quantity,
      precioUnitarioAliadoRef: lineCents / units / 100,
      comboCampaignId: campaign.id,
      comboUnitsPerProduct: units,
      comboPriceCents: campaign.fixedComboPriceCents,
    );
  }

  void removePromoCombo(String campaignId) {
    if (!canEdit) return;
    _lines.removeWhere((line) => line.comboCampaignId == campaignId);
    _changed();
  }

  void setQuantity(
    String productId,
    int qty, {
    bool enforceLineMinOrder = true,
  }) {
    if (!canEdit) return;
    final idx = _lines.indexWhere((l) => !l.isCombo && l.part.id == productId);
    if (idx < 0) return;
    final line = _lines[idx];
    final maxStock = individualStock(line.part);
    final minQty = enforceLineMinOrder
        ? ProductLineOrderQty.lineFloor(line.part, availableStock: maxStock)
        : 1;
    if (qty < 1) {
      _lines.removeAt(idx);
      _changed();
      return;
    }
    if (maxStock < 1) return;
    var next = enforceLineMinOrder && qty < minQty ? minQty : qty;
    if (next > maxStock) next = maxStock;
    if (next < 1) return;
    line.quantity = next;
    line.precioUnitarioAliadoRef =
        line.part.precioUnitarioParaAliado(quantity: line.quantity);
    _changed();
  }

  void clear() {
    if (!canEdit) return;
    _lines.clear();
    _promoCampaignByImportadorId.clear();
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

/// Nombre legible de una variante para avisos de stock (p. ej. «Pastillas · Trasero»).
String _variantTitle(PartModel part) {
  final variant = part.variantOptionLabel.trim();
  return variant.isEmpty || variant == part.nombre
      ? part.nombre
      : '${part.nombre} · $variant';
}
