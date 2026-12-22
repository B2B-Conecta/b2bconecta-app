import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_order_cancel_policy.dart';

/// Valor centinela del desplegable para elegir explícitamente todo el pedido.
const String kAdminCancelAllSuppliersValue = '__all_checkout__';

Future<({String motivo, String? supplierId})?>
    showAdminMotolinkAnulaPedidoDialog(
  BuildContext context, {
  required String description,
  Map<String, String> suppliers = const {},
  String? initialSupplierId,
  String? scopeBadge,
  String Function(String? supplierId)? scopeBadgeBuilder,
  String Function(String? supplierId)? descriptionBuilder,
  String Function(String? supplierId)? confirmLabelBuilder,
  bool requireExplicitFullOrderConfirm = true,
  VoidCallback? onRegisterDeliveryFailure,
}) {
  var motivo = '';
  String? supplierId;
  if (suppliers.length == 1) {
    supplierId = suppliers.keys.first;
  } else if (suppliers.length > 1) {
    supplierId = (initialSupplierId != null &&
            suppliers.containsKey(initialSupplierId))
        ? initialSupplierId
        : suppliers.keys.first;
  }
  var confirmFullOrder = false;

  return showDialog<({String motivo, String? supplierId})>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        final theme = B2BThemeExtension.of(dialogContext);
        final scheme = Theme.of(dialogContext).colorScheme;
        final isFullOrderSelection =
            suppliers.length > 1 && supplierId == null;
        final effectiveBadge =
            scopeBadgeBuilder?.call(supplierId) ?? scopeBadge;
        final effectiveDescription =
            descriptionBuilder?.call(supplierId) ?? description;
        final effectiveConfirmLabel =
            confirmLabelBuilder?.call(supplierId) ?? 'Confirmar anulación';
        final needsFullConfirm =
            requireExplicitFullOrderConfirm && isFullOrderSelection;
        final canSubmit =
            motivo.length >= 3 && (!needsFullConfirm || confirmFullOrder);

        return AlertDialog(
          backgroundColor: theme.dialogSurface,
          title: Text(
            'Anular pedido (B2B Conecta)',
            style: TextStyle(color: theme.textPrimary),
          ),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (effectiveBadge != null &&
                  effectiveBadge.trim().isNotEmpty) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: isFullOrderSelection
                        ? scheme.errorContainer
                        : theme.warningBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: (isFullOrderSelection
                              ? scheme.error
                              : theme.warningFg)
                          .withOpacity(0.32),
                    ),
                  ),
                  child: Row(
                    children: [
                      LucideIcon(
                        LucideGlyph.layers,
                        size: 15,
                        color: isFullOrderSelection
                            ? scheme.error
                            : theme.warningFg,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          effectiveBadge.trim(),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isFullOrderSelection
                                ? scheme.error
                                : theme.warningFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                effectiveDescription,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.38,
                  color: theme.textSecondary,
                ),
              ),
              if (onRegisterDeliveryFailure != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.surfaceSubtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '¿Falló un intento de entrega sin anular el pedido?',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: theme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'El flujo previsto para entregas fallidas es abrir una incidencia en Cierre.',
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          onRegisterDeliveryFailure();
                        },
                        icon: const LucideIcon(
                          LucideGlyph.circleAlert,
                          size: 16,
                        ),
                        label: const Text('Ir a incidencia · entrega fallida'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (suppliers.length > 1) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: supplierId ?? kAdminCancelAllSuppliersValue,
                  decoration: const InputDecoration(
                    labelText: 'Alcance de la anulación',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final supplier in suppliers.entries)
                      DropdownMenuItem(
                        value: supplier.key,
                        child: Text(
                          'Solo almacén: ${supplier.value}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    DropdownMenuItem(
                      value: kAdminCancelAllSuppliersValue,
                      child: Text(
                        'Todo el pedido (${suppliers.length} almacenes elegibles)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: (value) {
                    setState(() {
                      supplierId = value == kAdminCancelAllSuppliersValue
                          ? null
                          : value;
                      confirmFullOrder = false;
                    });
                  },
                ),
                const SizedBox(height: 10),
                if (needsFullConfirm) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: scheme.error.withOpacity(0.28),
                      ),
                    ),
                    child: CheckboxListTile(
                      value: confirmFullOrder,
                      onChanged: (v) =>
                          setState(() => confirmFullOrder = v == true),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        'Confirmo que deseo anular todos los almacenes elegibles de este pedido.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: scheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
              TextField(
                onChanged: (value) => setState(() => motivo = value.trim()),
                maxLines: 4,
                maxLength: 4000,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Motivo (obligatorio)',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Volver'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: !canSubmit
                  ? null
                  : () => Navigator.pop(
                        dialogContext,
                        (motivo: motivo, supplierId: supplierId),
                      ),
              child: Text(effectiveConfirmLabel),
            ),
          ],
        );
      },
    ),
  );
}

/// Muestra el motivo cuando el estado actual impide cancelar o requiere una incidencia,
/// ofreciendo la acción ya prevista por el flujo (retorna `true` si el admin elige abrirla).
Future<bool> showAdminOrderCancelBlockedDialog(
  BuildContext context, {
  required AdminOrderCancelAssessment assessment,
  required String orderReference,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final theme = B2BThemeExtension.of(dialogContext);
      final isIncident =
          assessment.kind == AdminOrderCancelKind.requiresIncidentDelivered;
      return AlertDialog(
        backgroundColor: theme.dialogSurface,
        title: Row(
          children: [
            LucideIcon(
              isIncident ? LucideGlyph.circleAlert : LucideGlyph.info,
              size: 20,
              color: isIncident ? theme.warningFg : theme.brand,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                isIncident
                    ? 'Requiere incidencia o postventa'
                    : 'No se puede cancelar $orderReference',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: theme.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          assessment.reason ??
              'Este pedido no puede anularse en su estado actual.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            color: theme.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cerrar'),
          ),
          if (assessment.recommendedActionLabel != null)
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(assessment.recommendedActionLabel!),
            ),
        ],
      );
    },
  );
  return result == true;
}
