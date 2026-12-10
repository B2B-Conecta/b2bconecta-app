import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/layout/modal_panel_title.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

/// Pieza gráfica del enlace público: QR, nombre de B2B Conecta y el URL.
/// Explicación del QR de la vitrina del importador. No forma parte de la imagen.
const importerShareQrHelpText =
    'Este código abre la vitrina pública de tu negocio. Quien lo escanee, o abra el enlace, ve los productos publicados de tu catálogo.\n\n'
    'El enlace no incluye tu sesión ni datos privados de la cuenta. Puedes copiarlo, compartirlo o enviar la imagen del código.\n\n'
    'La imagen exportada muestra el QR y el nombre de B2B Conecta. Si actualizas los productos publicados, quien abra el mismo enlace verá el catálogo vigente.';

Future<void> showShareQrSheet(
  BuildContext context, {
  required String title,
  required String url,
  String heading = 'Compartir QR',
  String? subtitle,
  bool showShareHelp = false,
}) {
  final desktop =
      MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
  if (desktop) {
    final theme = B2BThemeExtension.of(context);
    return showDialog<void>(
      context: context,
      barrierColor: theme.textPrimary.withOpacity(0.45),
      builder: (ctx) {
        final t = B2BThemeExtension.of(ctx);
        return Dialog(
          backgroundColor: t.dialogSurface,
          clipBehavior: Clip.antiAlias,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: t.borderSubtle),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 440,
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
            ),
            child: _ShareQrCard(
              title: title,
              url: url,
              heading: heading,
              subtitle: subtitle,
              asDialog: true,
              showShareHelp: showShareHelp,
            ),
          ),
        );
      },
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: AppBreakpoints.usesMobileShell(context),
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) => _ShareQrCard(
      title: title,
      url: url,
      heading: heading,
      subtitle: subtitle,
      showShareHelp: showShareHelp,
    ),
  );
}

class _ShareQrCard extends StatefulWidget {
  const _ShareQrCard({
    required this.title,
    required this.url,
    required this.heading,
    this.subtitle,
    this.asDialog = false,
    this.showShareHelp = false,
  });

  final String title;
  final String url;
  final String heading;
  final String? subtitle;
  final bool asDialog;
  final bool showShareHelp;

  @override
  State<_ShareQrCard> createState() => _ShareQrCardState();
}

class _ShareQrCardState extends State<_ShareQrCard> {
  final _boundaryKey = GlobalKey();
  bool _sharingImage = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Enlace copiado.')),
    );
  }

  Future<void> _shareLink() async {
    final origin = _origin(context);
    try {
      await Share.share(
        '${widget.title}\n${widget.url}\nÁbrelo en B2B Conecta.',
        subject: widget.title,
        sharePositionOrigin: origin,
      );
    } catch (_) {
      await _copy();
    }
  }

  Future<void> _shareImage() async {
    if (_sharingImage) return;
    final origin = _origin(context);
    setState(() => _sharingImage = true);
    try {
      final boundary = _boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        throw StateError('qr');
      }
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('png');
      await Share.shareXFiles(
        [
          XFile.fromData(
            data.buffer.asUint8List(),
            mimeType: 'image/png',
            name: 'b2b-conecta-qr.png',
          ),
        ],
        text: widget.url,
        sharePositionOrigin: origin,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo compartir la imagen. El enlace sigue disponible para copiarlo.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sharingImage = false);
    }
  }

  Future<void> _showShareHelp() {
    return showDialog<void>(
      context: context,
      builder: (ctx) {
        final t = B2BThemeExtension.of(ctx);
        return AlertDialog(
          backgroundColor: t.dialogSurface,
          surfaceTintColor: t.dialogSurface.withOpacity(0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: t.borderSubtle),
          ),
          title: Text(
            'Cómo funciona Compartir QR',
            style: TextStyle(
              color: t.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
          content: SingleChildScrollView(
            child: Text(
              importerShareQrHelpText,
              style: TextStyle(
                color: t.textSecondary,
                fontSize: 14,
                height: 1.4,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: TextButton.styleFrom(foregroundColor: t.brand),
              child: const Text('Entendido'),
            ),
          ],
        );
      },
    );
  }

  Widget _shareHelpButton(Color color) {
    return IconButton(
      tooltip: 'Cómo funciona Compartir QR',
      onPressed: _showShareHelp,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      icon: Icon(
        Icons.info_outline,
        color: color,
        semanticLabel: 'Cómo funciona Compartir QR',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = widget.subtitle?.trim();
    final theme = B2BThemeExtension.of(context);
    final titleColor =
        widget.asDialog ? theme.textPrimary : AppColors.textPrimary;
    final metaColor =
        widget.asDialog ? theme.textSecondary : AppColors.textSecondary;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, widget.asDialog ? 8 : 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!widget.asDialog)
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppColors.borderSubtle,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            if (widget.asDialog && widget.showShareHelp)
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        widget.heading,
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  _shareHelpButton(theme.textSecondary),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    color: theme.textSecondary,
                    icon: const LucideIcon(LucideGlyph.close, size: 20),
                  ),
                ],
              )
            else if (widget.asDialog)
              ModalPanelTitle(
                widget.heading,
                horizontalPadding: 0,
                fontSize: 18,
                onClose: () => Navigator.of(context).pop(),
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      widget.heading,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (widget.showShareHelp)
                    _shareHelpButton(theme.textSecondary),
                ],
              ),
            const SizedBox(height: 4),
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
            if (subtitle != null && subtitle.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: metaColor),
              ),
            ],
            const SizedBox(height: 16),
            RepaintBoundary(
              key: _boundaryKey,
              child: ColoredBox(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      QrImageView(
                        data: widget.url,
                        version: QrVersions.auto,
                        size: 220,
                        backgroundColor: Colors.white,
                        eyeStyle: const QrEyeStyle(
                          eyeShape: QrEyeShape.square,
                          color: AppColors.brandBlue,
                        ),
                        dataModuleStyle: const QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.square,
                          color: AppColors.brandBlue,
                        ),
                        embeddedImage: const AssetImage(
                          'assets/isotipo-b2b-conecta-blue.png',
                        ),
                        embeddedImageStyle: const QrEmbeddedImageStyle(
                          size: Size(44, 44),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'B2B Conecta',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.brandBlue,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SelectableText(
              widget.url,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: metaColor),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _copy,
                  icon: const MaterialLucideIcon(Icons.link, size: 18),
                  label: const Text('Copiar enlace'),
                ),
                OutlinedButton.icon(
                  onPressed: _shareLink,
                  icon: const MaterialLucideIcon(Icons.ios_share_rounded, size: 18),
                  label: const Text('Compartir enlace'),
                ),
                FilledButton.icon(
                  onPressed: _sharingImage ? null : _shareImage,
                  icon: const MaterialLucideIcon(Icons.qr_code_2, size: 18),
                  label: const Text('Compartir imagen'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Rect? _origin(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}
