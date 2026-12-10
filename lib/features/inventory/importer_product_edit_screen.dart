import 'package:motolink_pro_app/core/layout/glass_dropdown_form_field.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/catalog_taxonomy.dart';
import 'package:motolink_pro_app/features/catalog/product_share_sheet.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/bcv_base_price.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/adaptive_admin_sheet.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/importer_workflow_app_bar.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/profile/profile_service.dart';
import 'product_min_order_qty.dart';
import 'product_custom_fields_section.dart';
import 'product_delete_outcome_sheet.dart';
import 'product_image_gallery_editor.dart';
import 'importer_product_price_preview.dart';
import 'inventory_qr_label.dart';
import 'inventory_combined_minimums_screen.dart';
import 'inventory_service.dart';

/// Posición del producto dentro del inventario filtrado/ordenado actual.
class ImporterInventoryEditNav {
  const ImporterInventoryEditNav({
    required this.index,
    required this.total,
    required this.resolveAdjacent,
  });

  /// Índice 0-based en el conjunto filtrado.
  final int index;
  final int total;

  /// `-1` = anterior, `+1` = siguiente.
  final Future<PartModel?> Function(int delta) resolveAdjacent;

  bool get hasPrevious => index > 0;
  bool get hasNext => total > 0 && index < total - 1;
  String get positionLabel => 'Producto ${index + 1} de $total';
}

/// Sesión de edición que permite Anterior/Siguiente sin romper el resultado del pop.
class ImporterProductEditSession extends StatefulWidget {
  const ImporterProductEditSession({
    super.key,
    required this.initial,
    required this.listNavFor,
    this.onProductFocused,
  });

  final PartModel? initial;
  final ImporterInventoryEditNav? Function(PartModel part) listNavFor;

  /// Notifica a la lista qué producto está activo (para sincronizar página).
  final ValueChanged<PartModel>? onProductFocused;

  @override
  State<ImporterProductEditSession> createState() =>
      _ImporterProductEditSessionState();
}

class _ImporterProductEditSessionState extends State<ImporterProductEditSession> {
  late PartModel? _current = widget.initial;

  @override
  void initState() {
    super.initState();
    final current = _current;
    if (current != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onProductFocused?.call(current);
      });
    }
  }

  Future<void> _goAdjacent(int delta) async {
    final current = _current;
    if (current == null) return;
    final nav = widget.listNavFor(current);
    if (nav == null) return;
    if ((delta < 0 && !nav.hasPrevious) || (delta > 0 && !nav.hasNext)) {
      return;
    }
    final neighbor = await nav.resolveAdjacent(delta);
    if (!mounted || neighbor == null) return;
    setState(() => _current = neighbor);
    widget.onProductFocused?.call(neighbor);
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOutCubic,
      child: ImporterProductEditScreen(
        key: ValueKey(current?.id ?? 'new'),
        initial: current,
        listNav: current == null ? null : widget.listNavFor(current),
        onNavigateAdjacent: current == null ? null : _goAdjacent,
        saveResult: current,
      ),
    );
  }
}

/// Crear o editar un producto del inventario (importador).
class ImporterProductEditScreen extends StatefulWidget {
  const ImporterProductEditScreen({
    super.key,
    this.initial,
    this.listNav,
    this.onNavigateAdjacent,
    this.saveResult,
  });

  /// `null` = alta manual nueva.
  final PartModel? initial;

  /// Navegación Anterior/Siguiente sobre la lista filtrada del inventario.
  final ImporterInventoryEditNav? listNav;

  /// Cambia al vecino dentro de la misma ruta (vía [ImporterProductEditSession]).
  final Future<void> Function(int delta)? onNavigateAdjacent;

  /// Valor de `pop` al guardar con éxito (p. ej. el producto activo de la sesión).
  final Object? saveResult;

  @override
  State<ImporterProductEditScreen> createState() =>
      _ImporterProductEditScreenState();
}

class _ImporterProductEditScreenState extends State<ImporterProductEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _skuController;
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late final TextEditingController _priceController;
  late final TextEditingController _bsPriceController;
  double? _tasaBcv;
  late final TextEditingController _salePriceController;
  late final TextEditingController _stockController;
  late final TextEditingController _minOrderQtyController;
  String? _categoryFamily;
  String? _subcategory;
  late final TextEditingController _compatController;
  List<ProductImageEditSlot> _imageSlots = [];
  bool _isActive = true;
  bool _hasWarranty = false;
  bool _saving = false;
  bool _exportingLabel = false;
  bool _pagoSoloDivisas = false;
  bool _sourceSegmentation = false;
  bool _publishAsPlatform = false;
  double _platformMarkupPct = 0;
  late final TextEditingController _sourceSupplierController;
  Map<String, dynamic> _customFields = const {};

  bool get _isEdit => widget.initial != null && widget.initial!.id.isNotEmpty;
  bool _navigating = false;

  bool get _canBrowseList =>
      _isEdit && widget.listNav != null && widget.listNav!.total > 0;

  bool _formIsDirty() {
    final p = widget.initial;
    if (p == null) return true;
    final priceText = p.precio.toStringAsFixed(2);
    final saleText =
        p.salePriceUsd != null ? p.salePriceUsd!.toStringAsFixed(2) : '';
    final minText = ProductMinOrderQty.isSupplierDefined(p.minOrderQty)
        ? '${p.minOrderQty}'
        : '';
    final path = canonicalCatalogCategory(p.category) ??
        classifyCatalogProduct(p.category, p.nombre);
    final family = path == null ? null : categoryFamily(path);
    final leaf = path == null || path == family ? null : categoryLeaf(path);
    final initialUrls = p.imageUrls;
    final currentUrls = [
      for (final slot in _imageSlots)
        if (slot.url case final url? when url.isNotEmpty) url,
    ];
    return _skuController.text.trim() != p.sku ||
        _nameController.text.trim() != p.nombre ||
        _descController.text.trim() != (p.descripcion ?? '') ||
        _priceController.text.trim() != priceText ||
        _salePriceController.text.trim() != saleText ||
        _stockController.text.trim() != '${p.stock}' ||
        _minOrderQtyController.text.trim() != minText ||
        _compatController.text.trim() != (p.compatibilidad ?? '') ||
        _sourceSupplierController.text.trim() !=
            (p.sourceSupplierName ?? '').trim() ||
        _categoryFamily != family ||
        _subcategory != leaf ||
        _isActive != p.isActive ||
        _hasWarranty != p.hasWarranty ||
        !_mapEquals(_customFields, p.customFields) ||
        !listEquals(currentUrls, initialUrls) ||
        _imageSlots.any((slot) => slot.pendingBytes != null);
  }

  bool _mapEquals(Map<String, dynamic> a, Map<String, dynamic>? b) {
    final other = b ?? const <String, dynamic>{};
    if (a.length != other.length) return false;
    for (final entry in a.entries) {
      if (other[entry.key]?.toString() != entry.value?.toString()) return false;
    }
    return true;
  }

  Future<bool> _confirmDiscardChanges() async {
    final theme = B2BThemeExtension.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: theme.dialogSurface,
        title: Text('Cambios sin guardar',
            style: TextStyle(color: theme.textPrimary)),
        content: Text(
          'Si continúas, se descartarán los cambios de este producto.',
          style: TextStyle(color: theme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Seguir editando'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    return discard == true;
  }

  Future<void> _navigateAdjacent(int delta) async {
    final nav = widget.listNav;
    final go = widget.onNavigateAdjacent;
    if (!_canBrowseList || nav == null || go == null || _saving || _navigating) {
      return;
    }
    if (delta < 0 && !nav.hasPrevious) return;
    if (delta > 0 && !nav.hasNext) return;
    if (_formIsDirty()) {
      final discard = await _confirmDiscardChanges();
      if (!discard || !mounted) return;
    }
    setState(() => _navigating = true);
    try {
      await go(delta);
    } finally {
      if (mounted) setState(() => _navigating = false);
    }
  }

  Future<void> _downloadQrLabel() async {
    setState(() => _exportingLabel = true);
    try {
      await InventoryQrLabel.download([widget.initial!]);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo descargar la etiqueta QR.')),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingLabel = false);
    }
  }

  String? get _selectedCategory {
    final family = _categoryFamily;
    final child = _subcategory;
    if (family == null) return null;
    return child == null ? family : categoryPath(family, child);
  }

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    _skuController = TextEditingController(text: p?.sku ?? '');
    _nameController = TextEditingController(text: p?.nombre ?? '');
    _descController = TextEditingController(text: p?.descripcion ?? '');
    _priceController = TextEditingController(
      text: p != null ? p.precio.toStringAsFixed(2) : '',
    );
    _bsPriceController = TextEditingController();
    _salePriceController = TextEditingController(
      text: p?.salePriceUsd != null ? p!.salePriceUsd!.toStringAsFixed(2) : '',
    );
    _stockController = TextEditingController(
      text: p != null ? '${p.stock}' : '',
    );
    _minOrderQtyController = TextEditingController(
      text: p != null && ProductMinOrderQty.isSupplierDefined(p.minOrderQty)
          ? '${p.minOrderQty}'
          : '',
    );
    final path = canonicalCatalogCategory(p?.category) ??
        classifyCatalogProduct(p?.category, p?.nombre ?? '');
    if (path != null) {
      _categoryFamily = categoryFamily(path);
      if (path != _categoryFamily) _subcategory = categoryLeaf(path);
    }
    _compatController = TextEditingController(text: p?.compatibilidad ?? '');
    _imageSlots = (p?.imageUrls ?? const [])
        .map((u) => ProductImageEditSlot.url(u))
        .toList();
    if (_imageSlots.isEmpty && (p?.coverImageUrl ?? '').isNotEmpty) {
      _imageSlots = [ProductImageEditSlot.url(p!.coverImageUrl!)];
    }
    _isActive = p?.isActive ?? true;
    _hasWarranty = p?.hasWarranty ?? false;
    _customFields = Map<String, dynamic>.from(p?.customFields ?? const {});
    _sourceSupplierController = TextEditingController(
      text: p?.sourceSupplierName?.trim() ?? '',
    );
    for (final controller in [
      _priceController,
      _salePriceController,
      _minOrderQtyController,
    ]) {
      controller.addListener(_onPreviewChanged);
    }
    _loadTasaBcv();
    _loadPagoSoloDivisas();
  }

  Future<void> _loadPagoSoloDivisas() async {
    try {
      final profile = await ProfileService.fetchMyProfile();
      if (!mounted) return;
      setState(() {
        _pagoSoloDivisas = profile?.pagoSoloDivisas ?? false;
        _sourceSegmentation = profile?.sourceSupplierSegmentation ?? false;
        _publishAsPlatform = profile?.catalogPublishAsPlatform ?? false;
        _platformMarkupPct =
            (profile?.platformCatalogMarkupPct ?? 0).clamp(0, 500);
      });
    } catch (_) {
      // Conserva el valor por defecto (modo REF + Bs).
    }
  }

  void _onPreviewChanged() {
    _syncBsPrice();
    if (mounted) setState(() {});
  }

  Future<void> _loadTasaBcv() async {
    final rate = await BcvBasePrice.currentRate();
    if (!mounted) return;
    setState(() => _tasaBcv = rate);
    _syncBsPrice();
  }

  void _syncBsPrice() {
    final next = _bsTextFor(parsePreviewMoney(_priceController.text));
    if (_bsPriceController.text == next) return;
    _bsPriceController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  String _bsTextFor(double? refUsd) {
    final bs = BcvBasePrice.bsForRef(refUsd, _tasaBcv);
    if (bs == null) return '';
    return formatVesAmount(bs);
  }

  @override
  void dispose() {
    for (final controller in [
      _priceController,
      _salePriceController,
      _minOrderQtyController,
    ]) {
      controller.removeListener(_onPreviewChanged);
    }
    _skuController.dispose();
    _nameController.dispose();
    _descController.dispose();
    _priceController.dispose();
    _bsPriceController.dispose();
    _salePriceController.dispose();
    _stockController.dispose();
    _minOrderQtyController.dispose();
    _compatController.dispose();
    _sourceSupplierController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final valid = _formKey.currentState?.validate() ?? false;
    final missingSku = _skuController.text.trim().isEmpty;
    final missingName = _nameController.text.trim().isEmpty;
    if (!valid || missingSku || missingName) {
      if (MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu) {
        final message = switch ((missingSku, missingName)) {
          (true, true) => 'Completa el SKU y el nombre.',
          (true, false) => 'Completa el SKU.',
          (false, true) => 'Completa el nombre.',
          (false, false) => 'Revisa los campos marcados.',
        };
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final price = double.tryParse(
      _priceController.text.trim().replaceAll(',', '.'),
    );
    final stock = int.tryParse(_stockController.text.trim());
    if (price == null || price < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Precio inválido.')),
      );
      return;
    }
    if (stock == null || stock < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Stock inválido.')),
      );
      return;
    }
    final minRaw = _minOrderQtyController.text.trim();
    final minParsed = minRaw.isEmpty ? null : int.tryParse(minRaw);
    if (minRaw.isNotEmpty &&
        (minParsed == null || minParsed < ProductMinOrderQty.absoluteFloor)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'La cantidad mínima de pedido no puede ser menor a ${ProductMinOrderQty.absoluteFloor}.',
          ),
        ),
      );
      return;
    }
    final minOrderQty = ProductMinOrderQty.resolve(minParsed);
    // Solo-divisas: un solo precio USD; se limpia cualquier oferta previa.
    double? salePrice;
    if (!_pagoSoloDivisas) {
      final saleRaw = _salePriceController.text.trim();
      if (saleRaw.isNotEmpty) {
        salePrice = double.tryParse(saleRaw.replaceAll(',', '.'));
        if (salePrice == null || salePrice <= 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Precio USD inválido.')),
          );
          return;
        }
        if (salePrice >= price) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'El precio USD debe ser menor que el precio REF.',
              ),
            ),
          );
          return;
        }
      }
    }
    setState(() => _saving = true);
    try {
      final imageUrls = await resolveProductImageEditSlots(
        slots: _imageSlots,
        upload: (bytes, ext, slot) => SupabaseService.uploadProductImage(
          bytes: bytes,
          fileExtension: ext,
          productId: _isEdit ? widget.initial!.id : null,
          slot: slot,
        ),
      );

      final sourceSupplier = _sourceSupplierController.text.trim();
      if (_isEdit) {
        await SupabaseService.updateProduct(
          productId: widget.initial!.id,
          sku: _skuController.text.trim(),
          name: _nameController.text.trim(),
          description: _descController.text.trim(),
          priceUsd: price,
          salePriceUsd: salePrice,
          clearSalePrice: salePrice == null,
          clearDiscountRules: true,
          stock: stock,
          minOrderQty: minOrderQty,
          category: _selectedCategory,
          compatibility: _compatController.text.trim(),
          imageUrls: imageUrls,
          isActive: _isActive,
          hasWarranty: _hasWarranty,
          customFields: _customFields,
          sourceSupplierName: sourceSupplier,
          clearSourceSupplierName: sourceSupplier.isEmpty,
        );
      } else {
        final productId = await SupabaseService.insertProduct(
          sku: _skuController.text.trim(),
          name: _nameController.text.trim(),
          description: _descController.text.trim(),
          priceUsd: price,
          salePriceUsd: salePrice,
          stock: stock,
          minOrderQty: minOrderQty,
          category: _selectedCategory,
          compatibility: _compatController.text.trim(),
          imageUrls: imageUrls,
          isActive: _isActive,
          hasWarranty: _hasWarranty,
          customFields: _customFields,
          sourceSupplierName: sourceSupplier.isEmpty ? null : sourceSupplier,
        );
        await _suggestCombinedMinimum(productId, _selectedCategory);
      }
      if (!mounted) return;
      Navigator.of(context).pop(widget.saveResult ?? true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo guardar: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _suggestCombinedMinimum(
      String productId, String? category) async {
    if (category == null) return;
    final hasMatch =
        await InventoryService.hasCombinedMinimumInCategory(category);
    if (!mounted || !hasMatch) return;
    final manage = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Incluir en un mínimo combinable'),
        content:
            const Text('Ya tienes un grupo con referencias de esta categoría.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Ahora no'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ver grupos'),
          ),
        ],
      ),
    );
    if (!mounted || manage != true) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) =>
          InventoryCombinedMinimumsScreen(suggestedProductId: productId),
    ));
  }

  Future<void> _deleteProduct() async {
    if (!_isEdit) return;
    final name = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()
        : widget.initial!.nombre;
    final confirmed = await showAdaptiveAdminSheet<bool>(
      context: context,
      builder: (ctx, _) {
        final bottom = MediaQuery.viewInsetsOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 12 + bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Eliminar producto',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                'Se quita del inventario y del catálogo. No se puede deshacer.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Eliminar'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      final result = await SupabaseService.deleteProduct(
        productId: widget.initial!.id,
        label: name,
      );
      if (!mounted) return;
      if (result.allSucceeded) {
        Navigator.of(context).pop(true);
        return;
      }
      if (result.hasBlocked) {
        final action = await showProductDeleteOutcomeSheet(
          context: context,
          result: result,
        );
        if (!mounted) return;
        if (action == ProductDeleteOutcomeAction.pauseBlocked) {
          try {
            await SupabaseService.setProductsActiveBulk(
              productIds: result.blockedIds,
              isActive: false,
            );
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Producto pausado. Ya no aparece en el catálogo.',
                ),
                behavior: SnackBarBehavior.floating,
              ),
            );
            Navigator.of(context).pop(true);
            return;
          } catch (pauseError) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('No se pudo pausar: $pauseError')),
            );
          }
        }
        return;
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo eliminar: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _dec(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: AppColors.fieldFill,
      border: OutlineInputBorder(
        borderRadius: AppDecorations.radius12,
        borderSide: BorderSide.none,
      ),
    );
  }

  Widget _buildShareButton() {
    final product = widget.initial;
    if (product == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: OutlinedButton.icon(
        onPressed: () => showProductShareSheet(context, product),
        icon: const MaterialLucideIcon(Icons.ios_share_rounded, size: 18),
        label: const Text('Compartir producto'),
      ),
    );
  }

  Widget _buildVisibilitySwitch({bool compact = false}) {
    return SwitchTheme(
      data: SwitchThemeData(
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.borderSubtle;
          }
          return AppColors.brand.withOpacity(0.85);
        }),
        trackOutlineWidth: WidgetStateProperty.all(1.8),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return Colors.grey.shade400;
          }
          if (states.contains(WidgetState.selected)) {
            return AppColors.brand;
          }
          return Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.brand.withOpacity(0.22);
          }
          return Colors.transparent;
        }),
      ),
      child: SwitchListTile(
        contentPadding: compact
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 2)
            : EdgeInsets.zero,
        tileColor: compact ? B2BThemeExtension.of(context).surfaceCard : null,
        shape: compact
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))
            : null,
        title: Text(
          _isActive ? 'Publicado' : 'Pausado',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: _isActive ? AppColors.successGreen : AppColors.brandAccent,
          ),
        ),
        subtitle: Text(
          _isActive ? 'Visible en el catálogo.' : 'Oculto del catálogo.',
          style: const TextStyle(fontSize: 12),
        ),
        value: _isActive,
        onChanged: _saving ? null : (v) => setState(() => _isActive = v),
      ),
    );
  }

  Widget _buildImageSection({bool compact = false}) {
    return ProductImageGalleryEditor(
      slots: _imageSlots,
      enabled: !_saving,
      compact: compact,
      onChanged: (next) => setState(() => _imageSlots = next),
    );
  }

  Widget _buildMainFields({bool technical = true, bool compact = false}) {
    const gap = SizedBox(height: 12);
    final priceLabel = _pagoSoloDivisas ? 'Precio USD' : 'Precio REF';
    final price = TextFormField(
      controller: _priceController,
      decoration: _dec(priceLabel),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
      ],
    );
    final stock = TextFormField(
      controller: _stockController,
      decoration: _dec('Stock'),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    );
    final combined = widget.initial?.combinedMinimum;
    final minimumHelp = combined == null
        ? 'Vacío = desde ${ProductMinOrderQty.platformDefault} unidad.'
        : 'Se aplica si quitas la referencia del grupo.';
    final minimum = TextFormField(
      controller: _minOrderQtyController,
      decoration: _dec(
        compact ? 'Mínimo' : 'Mínimo individual por referencia',
        hint: compact ? null : 'Vacío = 1',
      ).copyWith(helperText: compact ? null : minimumHelp),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      validator: (v) {
        final raw = v?.trim() ?? '';
        if (raw.isEmpty) return null;
        final n = int.tryParse(raw);
        if (n == null || n < ProductMinOrderQty.absoluteFloor) {
          return 'Mínimo ${ProductMinOrderQty.absoluteFloor}';
        }
        return null;
      },
    );
    final basePreview = parsePreviewMoney(_priceController.text);
    final publishedPreview = basePreview == null
        ? null
        : (!_publishAsPlatform || _platformMarkupPct <= 0)
            ? basePreview
            : ((basePreview * (1 + _platformMarkupPct / 100)) * 10000)
                    .round() /
                10000;
    final priceDetails = <Widget>[
      if (!_pagoSoloDivisas) ...[
        TextFormField(
          controller: _salePriceController,
          enabled: !_saving,
          decoration: _dec(
            'Precio USD',
            hint: 'Opcional · promoción, menor que el REF',
          ).copyWith(helperText: 'Opcional. Vacío = solo REF.'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
          ],
        ),
        gap,
        TextFormField(
          controller: _bsPriceController,
          readOnly: true,
          enableInteractiveSelection: true,
          decoration: _dec(
            'Precio (Bs)',
            hint: _tasaBcv == null ? 'No disponible' : null,
          ).copyWith(helperText: 'Calculado sobre el REF.'),
        ),
        gap,
      ],
      ImporterProductPricePreview(
        listPriceUsd: publishedPreview,
        salePriceUsd: _pagoSoloDivisas
            ? null
            : parsePreviewMoney(_salePriceController.text),
        quantity: combined != null
            ? ProductMinOrderQty.platformFloor
            : ProductMinOrderQty.resolve(
                int.tryParse(_minOrderQtyController.text.trim())),
        pagoSoloDivisas: _pagoSoloDivisas,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: _skuController,
          decoration: _dec('SKU', hint: 'Ej: REP-CG150-001'),
          textCapitalization: TextCapitalization.characters,
          validator: (v) {
            if (v == null || v.trim().isEmpty) return 'SKU obligatorio';
            return null;
          },
        ),
        gap,
        TextFormField(
          controller: _nameController,
          decoration: _dec('Nombre'),
          textCapitalization: TextCapitalization.sentences,
          validator: (v) {
            if (v == null || v.trim().isEmpty) return 'Nombre obligatorio';
            return null;
          },
        ),
        gap,
        if (compact)
          LayoutBuilder(builder: (context, constraints) {
            if (constraints.maxWidth < 272 ||
                MediaQuery.textScalerOf(context).scale(14) > 19) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [price, gap, stock, gap, minimum],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: price),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: stock),
                const SizedBox(width: 8),
                Expanded(flex: 4, child: minimum),
              ],
            );
          })
        else ...[
          price,
          gap,
          ...priceDetails,
          gap,
          stock,
          gap,
          minimum,
        ],
        if (compact)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Mínimo individual. $minimumHelp',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (combined != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Grupo ${combined.name} · ${combined.catalogLabel}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (compact) ...[
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 10),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: Text(
              _pagoSoloDivisas
                  ? 'Vista previa del precio'
                  : 'Precios y descuentos',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            children: priceDetails,
          ),
        ],
        if (technical) ...[
          const SizedBox(height: 8),
          _technicalBlock(inline: false),
        ],
      ],
    );
  }

  Widget _technicalBlock({required bool inline}) {
    final fields = _technicalFields();
    if (inline) {
      final theme = B2BThemeExtension.of(context);
      return Material(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Detalles',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: theme.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              ...fields,
            ],
          ),
        ),
      );
    }
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(top: 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      clipBehavior: Clip.none,
      title: const Text(
        'Detalles',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: const Text(
        'Opcional',
        style: TextStyle(fontSize: 12),
      ),
      children: fields,
    );
  }

  List<Widget> _technicalFields() {
    return [
      TextFormField(
        controller: _descController,
        decoration: _dec('Descripción'),
        maxLines: 3,
      ),
      const SizedBox(height: 12),
      GlassDropdownFormField<String>(
        value: _categoryFamily,
        isExpanded: true,
        decoration: _dec('Categoría'),
        validator: (value) => value == null ? 'Selecciona una categoría' : null,
        items: [
          for (final family in catalogTaxonomy.keys)
            DropdownMenuItem(
              value: family,
              child: Text(catalogCategoryDisplayLabel(family)),
            ),
        ],
        onChanged: _saving
            ? null
            : (value) => setState(() {
                  _categoryFamily = value;
                  _subcategory = null;
                }),
      ),
      if (_categoryFamily != null) ...[
        const SizedBox(height: 12),
        GlassDropdownFormField<String>(
          key: ValueKey(_categoryFamily),
          value: _subcategory ?? '',
          isExpanded: true,
          decoration: _dec('Subcategoría'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Sin especificar')),
            for (final child in catalogTaxonomy[_categoryFamily]!)
              DropdownMenuItem(value: child, child: Text(child)),
          ],
          onChanged: _saving
              ? null
              : (value) =>
                  setState(() => _subcategory = value == '' ? null : value),
        ),
      ],
      const SizedBox(height: 12),
      TextFormField(
        controller: _compatController,
        decoration: _dec('Compatibilidad'),
      ),
      if (_sourceSegmentation) ...[
        const SizedBox(height: 12),
        TextFormField(
          controller: _sourceSupplierController,
          decoration: _dec(
            'Proveedor tercero origen (interno)',
            hint: 'Solo visible en gestión interna',
          ),
        ),
      ],
      const SizedBox(height: 12),
      ProductCustomFieldsEditor(
        initial: _customFields,
        enabled: !_saving,
        onChanged: (fields) => _customFields = fields,
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text(
          'Garantía',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: const Text(
          'Sello visible en el catálogo.',
          style: TextStyle(fontSize: 12),
        ),
        value: _hasWarranty,
        onChanged: _saving ? null : (v) => setState(() => _hasWarranty = v),
      ),
    ];
  }

  Widget _buildListNavBar({required bool compact}) {
    final nav = widget.listNav;
    if (!_canBrowseList || nav == null) return const SizedBox.shrink();
    final theme = B2BThemeExtension.of(context);
    final busy = _saving || _navigating;
    Widget sideButton({
      required String label,
      required LucideGlyph glyph,
      required bool enabled,
      required VoidCallback onPressed,
      required bool leadingIcon,
      required bool showLabel,
    }) {
      final onTap = busy || !enabled ? null : onPressed;
      if (!showLabel) {
        return IconButton(
          tooltip: label,
          onPressed: onTap,
          color: theme.brand,
          disabledColor: theme.textMuted,
          icon: LucideIcon(glyph, size: 20),
        );
      }
      return TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: theme.brand,
          disabledForegroundColor: theme.textMuted,
          minimumSize: Size(compact ? 96 : 108, compact ? 44 : 40),
          padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 12),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leadingIcon) ...[
              LucideIcon(glyph,
                  size: 18,
                  color: onTap == null ? theme.textMuted : theme.brand),
              const SizedBox(width: 6),
            ],
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (!leadingIcon) ...[
              const SizedBox(width: 6),
              LucideIcon(glyph,
                  size: 18,
                  color: onTap == null ? theme.textMuted : theme.brand),
            ],
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 10 : 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.surfaceSubtle,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6 : 10,
            vertical: compact ? 4 : 6,
          ),
          child: LayoutBuilder(builder: (context, constraints) {
            final labelScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final showLabels = constraints.maxWidth >= 280 * labelScale;
            return Row(
              children: [
                sideButton(
                  label: 'Anterior',
                  glyph: LucideGlyph.chevronLeft,
                  enabled: nav.hasPrevious,
                  onPressed: () => _navigateAdjacent(-1),
                  leadingIcon: true,
                  showLabel: showLabels,
                ),
                Expanded(
                  child: Text(
                    nav.positionLabel,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: theme.textSecondary,
                      fontWeight: FontWeight.w600,
                      fontSize: compact ? 12.5 : 13,
                    ),
                  ),
                ),
                sideButton(
                  label: 'Siguiente',
                  glyph: LucideGlyph.chevronRight,
                  enabled: nav.hasNext,
                  onPressed: () => _navigateAdjacent(1),
                  leadingIcon: false,
                  showLabel: showLabels,
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _buildFormActions({required bool desktop, bool showSave = true}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        desktop
            ? Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child:
                          Text(_isEdit ? 'Guardar cambios' : 'Crear producto'),
                    ),
                  ),
                  if (_isEdit) ...[
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _deleteProduct,
                      icon: MaterialLucideIcon(Icons.delete_outline,
                          color: Colors.red.shade700),
                      label: Text(
                        'Eliminar',
                        style: TextStyle(color: Colors.red.shade700),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        side: BorderSide(color: Colors.red.shade300),
                      ),
                    ),
                  ],
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showSave)
                    ElevatedButton(
                      onPressed: _saving ? null : _save,
                      child:
                          Text(_isEdit ? 'Guardar cambios' : 'Crear producto'),
                    ),
                  if (_isEdit) ...[
                    if (showSave) const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _deleteProduct,
                      icon: MaterialLucideIcon(Icons.delete_outline,
                          color: Colors.red.shade700),
                      label: Text(
                        'Eliminar producto',
                        style: TextStyle(color: Colors.red.shade700),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: Colors.red.shade300),
                      ),
                    ),
                  ],
                ],
              ),
      ],
    );
  }

  Widget _galleryCard() {
    final theme = B2BThemeExtension.of(context);
    return Material(
      color: theme.surfaceCard,
      borderRadius: BorderRadius.circular(16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildVisibilitySwitch(),
              const SizedBox(height: 8),
              _buildImageSection(),
              _buildShareButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFormContent({
    required bool desktop,
    required bool compact,
    required double bottomInset,
  }) {
    if (desktop) {
      return Form(
        key: _formKey,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final three = constraints.maxWidth >= 1080;
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppBreakpoints.productDetailMaxWidth,
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(28, 20, 28, 32 + bottomInset),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildListNavBar(compact: false),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 4, child: _galleryCard()),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildMainFields(technical: !three),
                                _buildFormActions(desktop: true),
                              ],
                            ),
                          ),
                          if (three) ...[
                            const SizedBox(width: 20),
                            Expanded(
                              flex: 4,
                              child: _technicalBlock(inline: true),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
    }

    return Form(
      key: _formKey,
      child: ListView(
        padding: compact
            ? EdgeInsets.fromLTRB(14, 12, 14, 20 + bottomInset)
            : EdgeInsets.fromLTRB(20, 16, 20, 32 + bottomInset),
        children: [
          _buildListNavBar(compact: compact),
          if (compact) ...[
            _buildImageSection(compact: true),
            const SizedBox(height: 12),
            _buildVisibilitySwitch(compact: true),
          ] else ...[
            _buildVisibilitySwitch(),
            const SizedBox(height: 8),
            _buildImageSection(),
          ],
          const SizedBox(height: 12),
          _buildMainFields(compact: compact),
          if (!compact || _isEdit)
            _buildFormActions(desktop: false, showSave: !compact),
        ],
      ),
    );
  }

  Widget _buildFormBody({required bool compact}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= AppBreakpoints.b2bDesktop;
        return _buildFormContent(
          desktop: desktop,
          compact: compact,
          bottomInset: MediaQuery.paddingOf(context).bottom,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= AppBreakpoints.b2bDesktop;
    final compact = width < AppBreakpoints.mobileMenu;
    final label = _isEdit ? 'Editar producto' : 'Añadir producto';
    final dark = Theme.of(context).brightness == Brightness.dark;
    final actions = <Widget>[
      if (_isEdit && !wide)
        IconButton(
          tooltip: 'Imprimir etiqueta QR',
          onPressed: _saving || _exportingLabel ? null : _downloadQrLabel,
          icon: compact
              ? const LucideIcon(LucideGlyph.scanLine, size: 21)
              : const MaterialLucideIcon(Icons.qr_code_2),
        ),
      if (_isEdit)
        IconButton(
          tooltip: 'Compartir producto',
          onPressed: () => showProductShareSheet(
            context,
            widget.initial!,
          ),
          icon: const MaterialLucideIcon(Icons.ios_share_rounded),
        ),
    ];
    return Scaffold(
      extendBody: compact,
      backgroundColor: AppColors.background,
      appBar: importerWorkflowAppBar(
        context,
        label,
        desktop: () => AppBar(
          backgroundColor: AppColors.surfaceTinted,
          surfaceTintColor: Colors.transparent,
          title: Text(label),
          actions: actions,
        ),
        actions: actions,
      ),
      body: _buildFormBody(compact: compact),
      bottomNavigationBar: compact
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    shadows: [
                      if (!_saving)
                        BoxShadow(
                          color: dark
                              ? const Color(0x66000000)
                              : const Color(0x40003280),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                    ],
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        _saving
                            ? 'Guardando…'
                            : (_isEdit ? 'Guardar cambios' : 'Crear producto'),
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}
