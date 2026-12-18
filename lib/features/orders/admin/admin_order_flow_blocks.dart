import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_document_preview.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Contenedor visual para separar Compra (mayorista) vs Venta (minorista).
class AdminOrderFlowBlock extends StatelessWidget {
  const AdminOrderFlowBlock({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.icon = Icons.storefront_outlined,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MaterialLucideIcon(icon, size: 18, color: theme.brand),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

/// Consulta y revisión de la factura del importador en «Compra al mayorista».
/// Confirmar recepción nunca registra un pago. La carga asistida quedó retirada.
class AdminOrderProveedorFacturaStatus extends StatefulWidget {
  const AdminOrderProveedorFacturaStatus({
    super.key,
    required this.lines,
    this.onDone,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onDone;

  @override
  State<AdminOrderProveedorFacturaStatus> createState() =>
      _AdminOrderProveedorFacturaStatusState();
}

class _AdminOrderProveedorFacturaStatusState
    extends State<AdminOrderProveedorFacturaStatus> {
  bool _busy = false;

  List<TransactionRequestModel> get _activeLines {
    final active = activeOrderLines(widget.lines);
    return active.isNotEmpty ? active : widget.lines;
  }

  TransactionRequestModel? get _anchor => _activeLines.isEmpty
      ? null
      : _activeLines.firstWhere(
          (l) => l.hasProveedorFactura,
          orElse: () => _activeLines.first,
        );

  String _friendlyError(Object e) {
    final s = e.toString();
    final msg = RegExp(r'message:\s*([^,\n]+)').firstMatch(s)?.group(1) ??
        RegExp(r'Exception:\s*(.+)').firstMatch(s)?.group(1);
    if (msg != null && msg.trim().isNotEmpty) return msg.trim();
    return 'No se pudo completar la acción sobre la factura.';
  }

  Future<void> _confirmReceipt() async {
    final r = _anchor;
    if (r == null || _busy) return;
    setState(() => _busy = true);
    try {
      await SupabaseService.adminConfirmaRecepcionFacturaProveedor(
        requestId: r.id,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Recepción de factura confirmada y notificada al importador (no registra pago).',
          ),
        ),
      );
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final r = _anchor;
    if (r == null) return const SizedBox.shrink();

    final has = r.hasProveedorFactura;
    final reviewed = r.proveedorFacturaRevisada;
    final assistedByB2b = r.proveedorFacturaCargadaPorB2b;
    final locked = widget.lines.any((l) => l.proveedorCompraBloqueada);

    final Color badgeBg;
    final Color badgeFg;
    final String badgeText;

    if (!has) {
      badgeBg = theme.warningBg;
      badgeFg = theme.warningFg;
      badgeText = 'Falta factura del importador';
    } else if (reviewed) {
      badgeBg = theme.successBg;
      badgeFg = theme.successFg;
      badgeText = assistedByB2b
          ? 'Factura del importador (cargada por B2B) · revisada'
          : 'Factura del importador revisada';
    } else {
      badgeBg = theme.brandContainer;
      badgeFg = theme.brand;
      badgeText = assistedByB2b
          ? 'Factura del importador (cargada por B2B) · pendiente de confirmar'
          : 'Factura del importador recibida · pendiente de confirmar';
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: reviewed ? theme.successFg.withOpacity(0.35) : theme.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MaterialLucideIcon(
                Icons.description_outlined,
                size: 18,
                color: reviewed ? theme.successFg : theme.brand,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Factura del importador a B2B',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badgeText,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: badgeFg,
                ),
              ),
            ),
          ),
          if (has) ...[
            const SizedBox(height: 8),
            Text(
              [
                if (r.proveedorFacturaFileName?.trim().isNotEmpty == true)
                  r.proveedorFacturaFileName!.trim(),
                if (r.proveedorFacturaSubmittedAt != null)
                  formatEsShortDateTime12h(r.proveedorFacturaSubmittedAt),
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: theme.textSecondary),
            ),
            if (assistedByB2b) ...[
              const SizedBox(height: 4),
              Text(
                'Autoría registrada: factura del importador cargada por B2B (carga asistida).',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: theme.brand,
                ),
              ),
            ],
            if (reviewed && r.proveedorFacturaRevisadaAt != null) ...[
              const SizedBox(height: 4),
              Text(
                'Recepción confirmada el ${formatEsShortDateTime12h(r.proveedorFacturaRevisadaAt)}. Confirmar la factura no registra un pago.',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: theme.successFg,
                ),
              ),
            ],
            if (locked) ...[
              const SizedBox(height: 4),
              Text(
                'Pago confirmado por el importador · factura bloqueada en solo lectura.',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: theme.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: () => showOrderInvoicePreview(context, r),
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
                if (!reviewed)
                  FilledButton.icon(
                    onPressed: _busy ? null : _confirmReceipt,
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.brand,
                      foregroundColor: theme.surfaceCard,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: _busy
                        ? SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.surfaceCard,
                            ),
                          )
                        : const MaterialLucideIcon(
                            Icons.task_alt_outlined,
                            size: 16,
                          ),
                    label: const Text('Confirmar recepción'),
                  ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 6),
            Text(
              'El importador adjunta su factura a nombre de B2B Conecta en Pedidos '
              'después de aceptar la reserva. Confirmar la factura no registra un pago.',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: theme.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
