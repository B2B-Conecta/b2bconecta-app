import 'package:flutter/material.dart';
import '../shared/order_detail_layout.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/document_pick_utils.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_document_preview.dart';
import 'package:motolink_pro_app/features/orders/shared/order_financial_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Adjunta y libera la factura B2B al minorista (archivo propio; no el del mayorista).
class AdminOrderFacturaB2bSection extends StatefulWidget {
  const AdminOrderFacturaB2bSection({
    super.key,
    required this.lines,
    this.onDone,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onDone;

  @override
  State<AdminOrderFacturaB2bSection> createState() =>
      _AdminOrderFacturaB2bSectionState();
}

class _AdminOrderFacturaB2bSectionState
    extends State<AdminOrderFacturaB2bSection> {
  bool _busy = false;

  List<TransactionRequestModel> get _activeLines {
    final active = activeOrderLines(widget.lines);
    return active.isNotEmpty ? active : widget.lines;
  }

  TransactionRequestModel? get _anchor {
    if (_activeLines.isEmpty) return null;
    final firstImp = _activeLines.first.ownerId;
    assert(
      _activeLines.every((l) => l.ownerId == firstImp),
      'AdminOrderFacturaB2bSection requiere líneas de un solo proveedor',
    );
    return orderB2bInvoiceSummary(_activeLines).fileAnchor ??
        _activeLines.first;
  }

  bool get _esperaFacturaImportador =>
      !_activeLines.any((l) => l.hasProveedorFactura);

  String? _blockReason(
    OrderB2bInvoiceSummary summary,
    TransactionRequestModel r,
  ) {
    if (summary.state == OrderB2bInvoiceState.cancelled) {
      return 'Pedido cancelado: no se puede adjuntar ni liberar factura B2B.';
    }
    if (summary.state == OrderB2bInvoiceState.ambiguousHistoric) {
      return 'Registro histórico ambiguo (liberado sin archivo B2B propio). '
          'Adjunte la factura B2B emitida y vuelva a liberar; no se reclasifica solo.';
    }
    if (_esperaFacturaImportador) {
      return 'Esperando factura del importador.';
    }
    if (summary.state == OrderB2bInvoiceState.missingFile &&
        widget.lines.any((l) => l.hasProveedorFactura)) {
      return 'Falta la factura de B2B Conecta. '
          'La factura del mayorista no se libera a la tienda.';
    }
    return null;
  }

  Future<void> _adjuntar() async {
    final anchor = _anchor;
    if (anchor == null || _busy) return;
    final summary = orderB2bInvoiceSummary(widget.lines);
    if (_esperaFacturaImportador ||
        summary.state == OrderB2bInvoiceState.cancelled) {
      final block = _blockReason(summary, anchor);
      if (block != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(block)));
      }
      return;
    }
    setState(() => _busy = true);
    try {
      final picked = await pickKycDocumentFromFile();
      if (picked == null || !mounted) return;
      await SupabaseService.adminUploadFacturaB2bArchivo(
        requestId: anchor.id,
        bytes: picked.bytes,
        fileName: picked.fileName,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Factura B2B adjuntada. Lista para liberar.')),
      );
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo adjuntar la factura B2B: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _libera() async {
    final anchor = _anchor;
    if (anchor == null || _busy) return;
    final summary = orderB2bInvoiceSummary(widget.lines);
    if (summary.fileCount == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _blockReason(summary, anchor) ??
                'Falta la factura de B2B Conecta antes de liberar.',
          ),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await SupabaseService.adminLiberaFacturaB2b(requestId: anchor.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Factura B2B enviada a la tienda minorista.'),
        ),
      );
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo enviar la factura: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openFacturaB2b(TransactionRequestModel r) {
    return showOrderFacturaB2bPreview(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final anchor = _anchor;
    if (anchor == null) return const SizedBox.shrink();

    final summary = orderB2bInvoiceSummary(widget.lines);
    final state = summary.state;
    final waitingImporter = _esperaFacturaImportador &&
        state != OrderB2bInvoiceState.cancelled &&
        state != OrderB2bInvoiceState.released &&
        state != OrderB2bInvoiceState.partialReleased;
    final block = _blockReason(summary, anchor);
    final (badgeLabel, badgeBg, badgeFg) = waitingImporter
        ? (
            'Esperando factura del importador',
            theme.warningBg,
            theme.warningFg,
          )
        : switch (state) {
            OrderB2bInvoiceState.missingFile => (
                'Falta la factura de B2B Conecta',
                theme.warningBg,
                theme.warningFg,
              ),
            OrderB2bInvoiceState.readyToRelease => (
                'Lista para liberar',
                theme.brandContainer,
                theme.brand,
              ),
            OrderB2bInvoiceState.partialReleased => (
                summary.badgeLabel,
                theme.warningBg,
                theme.warningFg,
              ),
            OrderB2bInvoiceState.released => (
                'Liberada',
                theme.successBg,
                theme.successFg,
              ),
            OrderB2bInvoiceState.cancelled => (
                'Pedido cancelado',
                theme.surfaceSubtle,
                theme.textSecondary,
              ),
            OrderB2bInvoiceState.ambiguousHistoric => (
                'Histórico ambiguo',
                theme.warningBg,
                theme.warningFg,
              ),
          };

    final detail = waitingImporter
        ? 'Cuando el importador registre la factura de esta compra, podrá adjuntar '
            'y liberar la factura B2B. Puede avanzar en paralelo con el pago al proveedor.'
        : switch (state) {
            OrderB2bInvoiceState.missingFile =>
              'Adjunte el archivo de factura emitido por B2B para esta tienda. '
                  'No use la factura del mayorista: esa pertenece a la compra.',
            OrderB2bInvoiceState.readyToRelease =>
              'Hay factura B2B adjuntada. Pulse «Liberar factura al minorista» para notificar a la tienda.',
            OrderB2bInvoiceState.partialReleased =>
              'Solo ${summary.releasedCount} de ${summary.activeCount} partidas tienen la factura B2B liberada. '
                  'Pulse «Liberar factura al minorista» para completar el grupo.',
            OrderB2bInvoiceState.released =>
              'Factura B2B liberada a la tienda minorista'
                  '${summary.latestReleasedAt != null ? ' · ${formatEsShortDateTime(summary.latestReleasedAt)}' : ''}.',
            OrderB2bInvoiceState.cancelled =>
              'No aplica liberación en pedidos cancelados.',
            OrderB2bInvoiceState.ambiguousHistoric =>
              'Este pedido quedó liberado antes de la separación documental. '
                  'Adjunte la factura B2B propia y libérela de nuevo.',
          };

    final primaryUpload =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu &&
            !anchor.hasFacturaB2bArchivo;
    final canAttach =
        !waitingImporter && state != OrderB2bInvoiceState.cancelled;
    final canLiberate = !waitingImporter && summary.canRelease;

    final desktop = OrderDesktopFrame.of(context) != null;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: desktop ? EdgeInsets.zero : const EdgeInsets.all(12),
      decoration: desktop
          ? null
          : BoxDecoration(
              color: theme.surfaceSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: canLiberate
                    ? theme.brand.withOpacity(0.4)
                    : theme.borderSubtle,
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!desktop) ...[
            Row(
              children: [
                MaterialLucideIcon(
                  Icons.receipt_long_outlined,
                  size: 18,
                  color: theme.brand,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Factura B2B → tienda minorista',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8)
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                badgeLabel,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: badgeFg,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            detail,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          if (block != null) ...[
            const SizedBox(height: 8),
            Text(
              block,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: theme.warningFg,
              ),
            ),
          ],
          if (anchor.hasFacturaB2bArchivo || canAttach) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (anchor.hasFacturaB2bArchivo)
                  OutlinedButton.icon(
                    onPressed: () => _openFacturaB2b(anchor),
                    icon: const MaterialLucideIcon(
                      Icons.visibility_outlined,
                      size: 16,
                    ),
                    label: const Text('Ver factura'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.brand,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                if (canAttach)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _adjuntar,
                    icon: const MaterialLucideIcon(
                      Icons.upload_file_outlined,
                      size: 16,
                    ),
                    label: Text(
                      anchor.hasFacturaB2bArchivo
                          ? 'Reemplazar factura'
                          : 'Adjuntar factura',
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: primaryUpload ? theme.brand : null,
                      foregroundColor:
                          primaryUpload ? Colors.white : theme.brand,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
          ],
          if (state == OrderB2bInvoiceState.released) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: theme.successBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.successFg.withOpacity(0.28)),
              ),
              child: Row(
                children: [
                  MaterialLucideIcon(
                    Icons.check_circle_outline,
                    size: 16,
                    color: theme.successFg,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      summary.latestReleasedAt != null
                          ? 'Factura liberada al minorista · ${formatEsShortDateTime(summary.latestReleasedAt)}'
                          : 'Factura liberada al minorista',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: theme.successFg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (state != OrderB2bInvoiceState.cancelled) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: (_busy || !canLiberate) ? null : _libera,
                icon: _busy
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: theme.surfaceCard,
                        ),
                      )
                    : const MaterialLucideIcon(Icons.send_outlined, size: 16),
                label: const Text('Liberar factura'),
                style: FilledButton.styleFrom(
                  backgroundColor: theme.brand,
                  foregroundColor: theme.surfaceCard,
                  disabledBackgroundColor: theme.surfaceSubtle,
                  disabledForegroundColor: theme.textMuted,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
            if (!canLiberate && waitingImporter) ...[
              const SizedBox(height: 6),
              Text(
                'Esperando factura del importador.',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: theme.textMuted,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
