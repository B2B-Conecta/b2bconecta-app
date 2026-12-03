import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/product_photo_lightbox.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/utils/document_pick_utils.dart';
import 'package:motolink_pro_app/core/utils/upload_file_guard.dart';
import 'product_images.dart';

/// Slot de imagen en edición: URL existente o bytes pendientes de subir.
class ProductImageEditSlot {
  ProductImageEditSlot.url(this.url)
      : pendingBytes = null,
        pendingExt = null;

  ProductImageEditSlot.pending(this.pendingBytes, this.pendingExt) : url = null;

  String? url;
  Uint8List? pendingBytes;
  String? pendingExt;

  bool get hasContent =>
      (url != null && url!.isNotEmpty) ||
      (pendingBytes != null && pendingBytes!.isNotEmpty);
}

/// Editor simple: hasta 3 fotos por producto.
class ProductImageGalleryEditor extends StatelessWidget {
  const ProductImageGalleryEditor({
    super.key,
    required this.slots,
    required this.onChanged,
    this.enabled = true,
    this.compact = false,
  });

  final List<ProductImageEditSlot> slots;
  final ValueChanged<List<ProductImageEditSlot>> onChanged;
  final bool enabled;
  final bool compact;

  Future<void> _pickImage(
    BuildContext context,
    int index, {
    DocumentPickChannel channel = DocumentPickChannel.gallery,
  }) async {
    if (index != slots.length) return;
    try {
      final picked = await pickKycDocument(channel: channel);
      if (picked == null) return;
      final checked = UploadFileGuard.check(
        picked.bytes,
        picked.fileName,
        kind: UploadKind.image,
      );
      final ext = checked.extension == 'jpg' ? 'jpeg' : checked.extension;

      final next = List<ProductImageEditSlot>.from(slots);
      next.add(ProductImageEditSlot.pending(checked.bytes, ext));
      onChanged(next);
    } on UploadRejectedException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo obtener la imagen: $e')),
      );
    }
  }

  void _openZoom(BuildContext context, int index) {
    final images = <ImageProvider<Object>>[];
    var start = 0;
    for (var i = 0; i < slots.length; i++) {
      final slot = slots[i];
      if (!slot.hasContent) continue;
      if (i == index) start = images.length;
      if (slot.pendingBytes != null) {
        images.add(MemoryImage(slot.pendingBytes!));
      } else if (slot.url != null && slot.url!.isNotEmpty) {
        images.add(NetworkImage(slot.url!));
      }
    }
    if (images.isEmpty) return;
    showProductPhotoLightbox(
      context,
      images: images,
      initialIndex: start,
      productName: 'Fotos del producto',
    );
  }

  void _removeAt(int index) {
    final next = List<ProductImageEditSlot>.from(slots);
    if (index < next.length) {
      next.removeAt(index);
      onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = slots.length;
    final canAdd = count < kMaxProductImages;

    if (compact) {
      return _CompactGallery(
        slots: slots,
        onPreview: (index) => _openZoom(context, index),
        onRemove: enabled ? _removeAt : null,
        onAdd: canAdd && enabled ? () => _pickImage(context, count) : null,
        onCamera: canAdd && enabled
            ? () =>
                _pickImage(context, count, channel: DocumentPickChannel.camera)
            : null,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Fotos del producto',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppColors.textSecondary,
              ),
            ),
            const Spacer(),
            Text(
              '$count / $kMaxProductImages',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < kMaxProductImages; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _slotTile(context, i)),
            ],
          ],
        ),
        if (canAdd && enabled) ...[
          const SizedBox(height: 8),
          if (MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _pickImage(
                  context,
                  count,
                  channel: DocumentPickChannel.camera,
                ),
                icon: const MaterialLucideIcon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Tomar foto'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.brand,
                  side: const BorderSide(color: AppColors.brand),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu
                ? 'Toca un recuadro o toma una foto. La primera es la portada.'
                : 'Toca un recuadro para elegir archivo. La primera es la portada.',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
        ],
      ],
    );
  }

  Widget _slotTile(BuildContext context, int index) {
    final hasSlot = index < slots.length && slots[index].hasContent;
    final slot = hasSlot ? slots[index] : null;
    final label = index == 0 ? 'Portada' : '${index + 1}';
    final canAddHere =
        enabled && index == slots.length && index < kMaxProductImages;

    return AspectRatio(
      aspectRatio: 1,
      child: Material(
        color: AppColors.fieldFill,
        borderRadius: AppDecorations.radius12,
        clipBehavior: Clip.antiAlias,
        child: hasSlot && slot != null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    onTap: () => _openZoom(context, index),
                    child: SizedBox.expand(
                      child: slot.pendingBytes != null
                          ? Image.memory(slot.pendingBytes!, fit: BoxFit.cover)
                          : Image.network(
                              slot.url!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _placeholder(label),
                            ),
                    ),
                  ),
                  Positioned(
                    left: 4,
                    bottom: 4,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: B2BThemeExtension.of(context)
                              .surfaceCard
                              .withOpacity(0.9),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: MaterialLucideIcon(
                            Icons.zoom_in,
                            size: 14,
                            color: B2BThemeExtension.of(context).textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (index == 0)
                    Positioned(
                      left: 4,
                      top: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'Portada',
                          style: TextStyle(color: Colors.white, fontSize: 9),
                        ),
                      ),
                    ),
                  if (enabled)
                    Positioned(
                      right: 0,
                      top: 0,
                      child: IconButton(
                        icon: const MaterialLucideIcon(Icons.close, size: 18),
                        color: Colors.white,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black45,
                        ),
                        onPressed: () => _removeAt(index),
                      ),
                    ),
                ],
              )
            : InkWell(
                onTap: canAddHere ? () => _pickImage(context, index) : null,
                child: Opacity(
                  opacity: canAddHere ? 1 : 0.45,
                  child: _placeholder(label),
                ),
              ),
      ),
    );
  }

  Widget _placeholder(String label) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        MaterialLucideIcon(Icons.add_photo_alternate_outlined, color: Colors.grey.shade500),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

class _CompactGallery extends StatefulWidget {
  const _CompactGallery({
    required this.slots,
    required this.onPreview,
    required this.onRemove,
    required this.onAdd,
    required this.onCamera,
  });

  final List<ProductImageEditSlot> slots;
  final ValueChanged<int> onPreview;
  final ValueChanged<int>? onRemove;
  final VoidCallback? onAdd;
  final VoidCallback? onCamera;

  @override
  State<_CompactGallery> createState() => _CompactGalleryState();
}

class _CompactGalleryState extends State<_CompactGallery> {
  int _selected = 0;

  @override
  void didUpdateWidget(covariant _CompactGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.slots.length > oldWidget.slots.length) {
      _selected = widget.slots.length - 1;
    } else if (_selected >= widget.slots.length) {
      _selected = widget.slots.isEmpty ? 0 : widget.slots.length - 1;
    }
  }

  Widget _image(
    BuildContext context, {
    ProductImageEditSlot? slot,
    double iconSize = 30,
  }) {
    final theme = B2BThemeExtension.of(context);
    final placeholder = Center(
      child: LucideIcon(LucideGlyph.image,
          size: iconSize, color: theme.textSecondary),
    );
    final bytes = slot?.pendingBytes;
    final url = slot?.url;
    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(bytes,
          fit: BoxFit.contain, errorBuilder: (_, __, ___) => placeholder);
    }
    if (url != null && url.isNotEmpty) {
      return Image.network(url,
          fit: BoxFit.contain, errorBuilder: (_, __, ___) => placeholder);
    }
    return placeholder;
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final slot = widget.slots.isEmpty ? null : widget.slots[_selected];
    final canPreview = slot?.hasContent == true;
    final preview = AspectRatio(
      aspectRatio: 1,
      child: Material(
        color: theme.brandContainer,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              button: true,
              label: canPreview ? 'Ampliar foto' : 'Agregar foto',
              child: InkWell(
                onTap: canPreview
                    ? () => widget.onPreview(_selected)
                    : widget.onAdd,
                child: Padding(
                  padding: const EdgeInsets.all(7),
                  child: _image(context, slot: slot),
                ),
              ),
            ),
            if (canPreview && _selected == 0)
              Positioned(
                left: 7,
                bottom: 7,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      color: theme.surfaceCard,
                    ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      child: Text('Portada', style: TextStyle(fontSize: 10)),
                    ),
                  ),
                ),
              ),
            if (canPreview && widget.onRemove != null)
              Positioned(
                top: 2,
                right: 2,
                child: IconButton(
                  tooltip: 'Quitar foto',
                  onPressed: () => widget.onRemove?.call(_selected),
                  style:
                      IconButton.styleFrom(backgroundColor: theme.surfaceCard),
                  icon: const LucideIcon(LucideGlyph.close, size: 16),
                ),
              ),
          ],
        ),
      ),
    );
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Fotos del producto',
          style:
              TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w800),
        ),
        Text(
          '${widget.slots.length} de $kMaxProductImages',
          style: TextStyle(color: theme.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final (index, entry) in widget.slots.indexed)
              Semantics(
                button: true,
                selected: index == _selected,
                label: index == 0 ? 'Ver portada' : 'Ver foto ${index + 1}',
                child: Material(
                  color: theme.surfaceCard,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                    side: BorderSide(
                      width: index == _selected ? 2 : 1,
                      color:
                          index == _selected ? theme.brand : theme.borderStrong,
                    ),
                  ),
                  child: InkWell(
                    onTap: () => setState(() => _selected = index),
                    child: SizedBox.square(
                      dimension: 44,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: _image(context, slot: entry, iconSize: 18),
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.onAdd != null)
              IconButton.outlined(
                tooltip: 'Agregar foto',
                onPressed: widget.onAdd,
                icon: const LucideIcon(LucideGlyph.plus, size: 19),
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(44),
                  fixedSize: const Size.square(44),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9)),
                ),
              ),
          ],
        ),
        if (widget.onCamera != null)
          TextButton(
            onPressed: widget.onCamera,
            style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4)),
            child: const Text('Tomar foto'),
          ),
      ],
    );
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 260 ||
          MediaQuery.textScalerOf(context).scale(14) > 21) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 172),
                child: preview),
            const SizedBox(height: 10),
            controls,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: (constraints.maxWidth * .48).clamp(110, 205).toDouble(),
              child: preview),
          const SizedBox(width: 12),
          Expanded(child: controls),
        ],
      );
    });
  }
}

/// Construye la lista final de URLs tras subir pendientes.
Future<List<String>> resolveProductImageEditSlots({
  required List<ProductImageEditSlot> slots,
  required Future<String> Function(Uint8List bytes, String ext, int slot)
      upload,
}) async {
  final urls = <String>[];
  for (var i = 0; i < slots.length && urls.length < kMaxProductImages; i++) {
    final s = slots[i];
    if (s.pendingBytes != null && s.pendingExt != null) {
      urls.add(await upload(s.pendingBytes!, s.pendingExt!, i + 1));
    } else if (s.url != null && s.url!.isNotEmpty) {
      urls.add(s.url!);
    }
  }
  return normalizeProductImageUrls(urls);
}
