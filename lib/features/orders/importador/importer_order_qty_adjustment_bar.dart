import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

/// Estado operativo del acceso a solicitud de ajuste de cantidades/productos
/// para el Importador dentro de la sección «Productos» (Web y Móvil).
@immutable
class ImporterQtyAdjustmentState {
  const ImporterQtyAdjustmentState({
    required this.canRequest,
    required this.hasPendingProposal,
    required this.hasPendingB2bReview,
    required this.hasPendingAliadoReview,
    required this.needsCorrection,
    required this.hasAcceptedPriorAdjustment,
    required this.hasAcceptedReservation,
    required this.isClosedOrder,
    this.blockReason,
    this.advisoryNote,
  });

  final bool canRequest;
  final bool hasPendingProposal;
  final bool hasPendingB2bReview;
  final bool hasPendingAliadoReview;
  final bool needsCorrection;
  final bool hasAcceptedPriorAdjustment;
  final bool hasAcceptedReservation;
  final bool isClosedOrder;
  final String? blockReason;
  final String? advisoryNote;

  bool get isVisible =>
      hasPendingProposal || canRequest || blockReason != null;

  String get pendingStatusLabel {
    if (hasPendingB2bReview) {
      return 'Propuesta en revisión por B2B Conecta';
    }
    if (hasPendingAliadoReview) {
      return 'Propuesta enviada al aliado por B2B Conecta';
    }
    return 'Propuesta de ajuste pendiente';
  }

  factory ImporterQtyAdjustmentState.of(List<TransactionRequestModel> lines) {
    final active = activeOrderLines(lines);
    final hasPendingB2b = active.any((l) => l.qtyAdjustmentEnRevisionB2b);
    final hasPendingAliado = active.any((l) => l.qtyAdjustmentPendienteAliado);
    final hasPending = hasPendingB2b || hasPendingAliado;
    final needsCorrection =
        active.any((l) => l.qtyAdjustmentCorreccionProveedor);
    final hasAcceptedPrior = lines.any(
      (l) =>
          l.isRetiredByQtyAdjustment ||
          l.qtyAdjustmentStatus?.trim().toLowerCase() == 'aceptado',
    );
    final hasAcceptedRes = active.any(
      (l) =>
          l.reservaAceptadaBloqueada ||
          ((l.reservaPropuestaEstado?.trim().isEmpty ?? true) &&
              l.reservaVigente),
    );
    final hasSupplierInvoice = active.any((l) => l.hasProveedorFactura);
    final hasPaymentOrCredit = active.any(
      (l) => l.hasComprobantePago || l.creditoAplicadoMonto > 0,
    );
    final isPendingStage = active.isNotEmpty &&
        active.every((l) => l.status == TransactionRequestStatus.pendiente);
    final isClosed = active.isEmpty ||
        active.every(
          (l) =>
              l.status == TransactionRequestStatus.entregado ||
              l.status == TransactionRequestStatus.rechazado,
        );

    final canRequest = !hasPending &&
        isPendingStage &&
        !hasSupplierInvoice &&
        !hasPaymentOrCredit;

    String? blockReason;
    if (!canRequest && !hasPending && !isClosed) {
      if (hasSupplierInvoice) {
        blockReason =
            'Este pedido ya tiene factura adjunta. No se puede solicitar otro ajuste de cantidades.';
      } else if (hasPaymentOrCredit) {
        blockReason =
            'Este pedido tiene comprobante de pago o crédito aplicado. Coordine el ajuste con B2B Conecta.';
      } else if (!isPendingStage) {
        blockReason =
            'Solo se pueden solicitar ajustes mientras el pedido esté pendiente por confirmar.';
      }
    }

    String? advisoryNote;
    if (canRequest) {
      if (needsCorrection) {
        advisoryNote =
            'B2B Conecta solicitó corregir el ajuste anterior. Envía una nueva solicitud.';
      } else if (hasAcceptedRes) {
        advisoryNote =
            'Ya existe una reserva aceptada. Si el aliado aprueba un nuevo ajuste, la reserva anterior quedará en historial y Administración deberá proponer una nueva fecha.';
      } else if (hasAcceptedPrior) {
        advisoryNote =
            'El ajuste anterior fue aceptado. Puedes solicitar uno nuevo partiendo de las cantidades vigentes.';
      }
    }

    return ImporterQtyAdjustmentState(
      canRequest: canRequest,
      hasPendingProposal: hasPending,
      hasPendingB2bReview: hasPendingB2b,
      hasPendingAliadoReview: hasPendingAliado,
      needsCorrection: needsCorrection,
      hasAcceptedPriorAdjustment: hasAcceptedPrior,
      hasAcceptedReservation: hasAcceptedRes,
      isClosedOrder: isClosed,
      blockReason: blockReason,
      advisoryNote: advisoryNote,
    );
  }
}

/// Barra de acción independiente dentro de «Productos» (Web y Móvil):
/// - Si hay propuesta pendiente: muestra estado + «Ver propuesta».
/// - Si permite ajuste: muestra «Solicitar ajuste a B2B» (único acceso principal).
/// - Si hay bloqueo operativo: indica el motivo junto a la acción.
class ImporterOrderQtyAdjustmentBar extends StatelessWidget {
  const ImporterOrderQtyAdjustmentBar({
    super.key,
    required this.lines,
    this.onRequestAdjustment,
    this.webTourAnchor = false,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onRequestAdjustment;
  final bool webTourAnchor;

  @override
  Widget build(BuildContext context) {
    final state = ImporterQtyAdjustmentState.of(lines);
    if (!state.isVisible) return const SizedBox.shrink();

    final theme = B2BThemeExtension.of(context);

    if (state.hasPendingProposal) {
      final isB2b = state.hasPendingB2bReview;
      final accentBg = isB2b ? theme.brandContainer : theme.warningBg;
      final accentFg = isB2b ? theme.brand : theme.warningFg;
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: accentBg.withOpacity(0.55),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accentFg.withOpacity(0.35)),
        ),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MaterialLucideIcon(
                  Icons.pending_actions_outlined,
                  size: 18,
                  color: accentFg,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        state.pendingStatusLabel,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: theme.textPrimary,
                        ),
                      ),
                      Text(
                        isB2b
                            ? 'Esperando revisión de Administración antes de enviarlo al aliado.'
                            : 'Esperando respuesta de la tienda minorista.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: () =>
                  showImporterQtyProposalViewerDialog(context, lines: lines),
              icon: const MaterialLucideIcon(Icons.visibility_outlined,
                  size: 17),
              label: const Text('Ver propuesta'),
            ),
          ],
        ),
      );
    }

    final enabled = state.canRequest && onRequestAdjustment != null;
    final button = OutlinedButton.icon(
      onPressed: enabled ? onRequestAdjustment : null,
      icon: const MaterialLucideIcon(Icons.inventory_2_outlined, size: 18),
      label: const Text('Solicitar ajuste a B2B'),
    );
    final anchoredButton = webTourAnchor && enabled
        ? ImporterTourAnchor(
            target: ImporterTourTarget.orderQty,
            priority: 2,
            child: button,
          )
        : button;

    final note = state.blockReason ?? state.advisoryNote;
    final isWarning = state.blockReason != null ||
        state.needsCorrection ||
        state.hasAcceptedReservation;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MaterialLucideIcon(
                    enabled ? Icons.tune_outlined : Icons.info_outline,
                    size: 17,
                    color: enabled ? theme.brand : theme.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      enabled
                          ? '¿Necesitas ajustar cantidades o sustituir un repuesto?'
                          : 'Ajuste de cantidades no disponible',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: theme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (!webTourAnchor || enabled) anchoredButton,
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 6),
            Text(
              note,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                fontWeight: isWarning ? FontWeight.w600 : FontWeight.w400,
                color: isWarning ? theme.warningFg : theme.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Visor modal de solo lectura para una propuesta de ajuste pendiente
/// (en revisión por B2B o enviada al aliado). Reutiliza el resumen persistido.
Future<void> showImporterQtyProposalViewerDialog(
  BuildContext context, {
  required List<TransactionRequestModel> lines,
}) {
  final desktop =
      MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
  if (!desktop) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: B2BThemeExtension.of(context).dialogSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: SingleChildScrollView(
            child: _ProposalSummaryBody(lines: lines),
          ),
        ),
      ),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: B2BThemeExtension.of(ctx).dialogSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: _ProposalSummaryBody(lines: lines),
          ),
        ),
      ),
    ),
  );
}

class _ProposalSummaryBody extends StatelessWidget {
  const _ProposalSummaryBody({required this.lines});

  final List<TransactionRequestModel> lines;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final active = activeOrderLines(lines);
    final state = ImporterQtyAdjustmentState.of(lines);
    final anchor = active.firstWhere(
      (l) => l.proposalCatalogSummary != null,
      orElse: () => active.isNotEmpty ? active.first : lines.first,
    );
    final quote = anchor.proposalCatalogSummary;
    final rawItems = (quote?['items'] as List?) ?? const [];
    final note = active
        .map((l) => l.qtyAdjustmentNote?.trim())
        .whereType<String>()
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    final subtotal = (quote?['subtotal'] as num?)?.toDouble() ??
        (quote?['total_provider'] as num?)?.toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(Icons.assignment_outlined, color: theme.brand, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Propuesta de ajuste enviada a B2B',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: theme.textPrimary,
                ),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: Icon(Icons.close, color: theme.textSecondary, size: 20),
              tooltip: 'Cerrar',
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: state.hasPendingB2bReview
                  ? theme.brandContainer
                  : theme.warningBg,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              state.pendingStatusLabel,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color:
                    state.hasPendingB2bReview ? theme.brand : theme.warningFg,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (rawItems.isNotEmpty)
          ...rawItems.map((entry) {
            final item = entry is Map
                ? Map<String, dynamic>.from(entry)
                : const <String, dynamic>{};
            final name = item['name']?.toString().trim().isNotEmpty == true
                ? item['name'].toString().trim()
                : (item['product_name']?.toString().trim() ?? 'Repuesto');
            final sku = item['sku']?.toString().trim();
            final qty = (item['qty'] as num?)?.toInt() ??
                (item['cantidad'] as num?)?.toInt() ??
                0;
            final prevQty = (item['previous_qty'] as num?)?.toInt() ??
                (item['original_qty'] as num?)?.toInt();
            final isAddition = item['is_addition'] == true ||
                item['kind']?.toString() == 'addition';
            final badge = qty == 0
                ? 'Retirado'
                : isAddition
                    ? 'Sustituto'
                    : (prevQty != null && prevQty != qty
                        ? '$prevQty → $qty uds'
                        : '$qty uds');
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: theme.surfaceSubtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: theme.textPrimary,
                          ),
                        ),
                        if (sku != null && sku.isNotEmpty)
                          Text(
                            'SKU: $sku',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: qty == 0
                          ? theme.warningBg
                          : isAddition
                              ? theme.brandContainer
                              : theme.surfaceCard,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Text(
                      badge,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: qty == 0
                            ? theme.warningFg
                            : isAddition
                                ? theme.brand
                                : theme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            );
          })
        else
          ...active.map((l) {
            final offered = l.qtyAdjustmentOffered ?? l.cantidad;
            final prev = l.qtyAdjustmentSolicitadaSnapshot ?? l.cantidad;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: theme.surfaceSubtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.productName ?? 'Repuesto',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: theme.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    offered == 0
                        ? 'Retirado ($prev → 0)'
                        : '$prev → $offered uds',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: offered == 0 ? theme.warningFg : theme.textPrimary,
                    ),
                  ),
                ],
              ),
            );
          }),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Nota enviada a B2B Conecta',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: theme.textSecondary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  note,
                  style: TextStyle(fontSize: 12.5, color: theme.textPrimary),
                ),
              ],
            ),
          ),
        ],
        if (subtotal != null) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total estimado de la propuesta',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: theme.textSecondary,
                ),
              ),
              Text(
                '${subtotal.toStringAsFixed(2)} ${anchor.amountCurrencyLabel}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: theme.textPrimary,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: theme.brand,
              foregroundColor: theme.surfaceCard,
            ),
            child: const Text('Cerrar'),
          ),
        ),
      ],
    );
  }
}
