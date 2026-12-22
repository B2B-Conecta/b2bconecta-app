import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/features/orders/shared/orders_service.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

/// Indica si una línea del proveedor seleccionado es elegible para el recálculo
/// de tasa BCV. Espeja exactamente el filtro del servidor en
/// `admin_recalc_pedido_tasa_bcv`:
/// - línea activa (no rechazada, cancelada, anulada ni retirada por ajuste),
/// - en bolívares (nunca `DIVISAS`),
/// - pendiente de cobro (sin pago aprobado).
bool isLineEligibleForBcvRecalc(TransactionRequestModel line) {
  final st = line.status.trim().toLowerCase();
  if (st == TransactionRequestStatus.rechazado ||
      st == 'cancelado' ||
      line.canceladoPorAliado ||
      line.anuladoPorMotolink) {
    return false;
  }

  final currency = (line.metodoPagoMoneda ?? '').trim().toUpperCase();
  if (currency == 'DIVISAS') return false;
  final isBolivares = currency == 'BOLIVARES' ||
      line.totalBs != null ||
      line.tasaBcvAplicada != null;
  if (!isBolivares) return false;

  final paymentReview = (line.pagoEstadoRevision ?? '').trim();
  if (paymentReview == 'aprobado' || line.pagoAprobadoAt != null) {
    return false;
  }

  return true;
}

/// Filtra las líneas del proveedor seleccionado que el servidor recalculará.
List<TransactionRequestModel> eligibleLinesForBcvRecalc(
  List<TransactionRequestModel> lines,
) =>
    lines.where(isLineEligibleForBcvRecalc).toList();

/// Resumen de importes en bolívares calculado estrictamente sobre el mismo
/// subconjunto de líneas elegibles que modificará `admin_recalc_pedido_tasa_bcv`.
({
  double oldBs,
  double newBs,
  double? frozenTasa,
  int eligibleCount,
  bool hasStale,
}) computeBcvRecalcPreview(
  List<TransactionRequestModel> lines,
  double liveTasa,
) {
  final eligible = eligibleLinesForBcvRecalc(lines);
  var oldBs = 0.0;
  var newBs = 0.0;
  double? frozenTasa;
  var hasStale = false;

  for (final l in eligible) {
    oldBs += l.precioTotalBsUi ?? 0;
    final ref = l.totalRef ?? l.precioTotal;
    newBs += double.parse((ref * liveTasa).toStringAsFixed(2));
    if (frozenTasa == null &&
        l.tasaBcvAplicada != null &&
        l.tasaBcvAplicada! > 0) {
      frozenTasa = l.tasaBcvAplicada;
    }
    if (l.tasaBcvAplicada == null ||
        l.tasaBcvDesactualizadaRespecto(liveTasa)) {
      hasStale = true;
    }
  }

  return (
    oldBs: oldBs,
    newBs: newBs,
    frozenTasa: frozenTasa,
    eligibleCount: eligible.length,
    hasStale: hasStale,
  );
}

/// Botón admin: una sola vez por almacén, reaplica la tasa BCV vigente a las
/// líneas activas en bolívares aún no cobradas del proveedor seleccionado.
class AdminRecalcTasaBcvButton extends StatefulWidget {
  const AdminRecalcTasaBcvButton({
    super.key,
    required this.lines,
    this.onDone,
    this.providerName,
    this.liveTasaOverride,
  });

  /// Líneas del proveedor seleccionado (nunca de otros proveedores del carrito).
  final List<TransactionRequestModel> lines;
  final VoidCallback? onDone;
  final String? providerName;

  /// Solo para pruebas: evita consultar `app_global_config` en tests de widget.
  final double? liveTasaOverride;

  @override
  State<AdminRecalcTasaBcvButton> createState() =>
      _AdminRecalcTasaBcvButtonState();
}

class _AdminRecalcTasaBcvButtonState extends State<AdminRecalcTasaBcvButton> {
  double? _liveTasa;
  bool _loadingRate = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadLiveRate();
  }

  @override
  void didUpdateWidget(covariant AdminRecalcTasaBcvButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.liveTasaOverride != widget.liveTasaOverride ||
        oldWidget.lines.map((e) => e.id).join() !=
            widget.lines.map((e) => e.id).join()) {
      _loadLiveRate();
    }
  }

  Future<void> _loadLiveRate() async {
    if (widget.liveTasaOverride != null) {
      setState(() {
        _liveTasa = widget.liveTasaOverride;
        _loadingRate = false;
      });
      return;
    }
    setState(() => _loadingRate = true);
    final rate = await SupabaseService.fetchGlobalTasaBcv();
    if (!mounted) return;
    setState(() {
      _liveTasa = rate;
      _loadingRate = false;
    });
  }

  List<TransactionRequestModel> get _eligible =>
      eligibleLinesForBcvRecalc(widget.lines);

  bool get _alreadyUsed => widget.lines.any((l) => !l.tasaBcvRecalcDisponible);

  String get _ofScopeLabel {
    final name = widget.providerName?.trim() ?? '';
    return name.isEmpty ? 'de este almacén' : 'del almacén $name';
  }

  String get _forScopeLabel {
    final name = widget.providerName?.trim() ?? '';
    return name.isEmpty ? 'este almacén' : 'el almacén $name';
  }

  Future<void> _confirmAndRun() async {
    final live = _liveTasa;
    final eligible = _eligible;
    if (live == null || live <= 0 || eligible.isEmpty) return;

    final preview = computeBcvRecalcPreview(widget.lines, live);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final theme = B2BThemeExtension.of(ctx);
        return AlertDialog(
          backgroundColor: theme.dialogSurface,
          title: Text(
            'Actualizar bolívares $_ofScopeLabel',
            style: TextStyle(color: theme.textPrimary),
          ),
          content: Text(
            'Se reaplicará la tasa BCV vigente una sola vez únicamente sobre '
            '${preview.eligibleCount == 1 ? '1 línea activa en bolívares pendiente de cobro' : '${preview.eligibleCount} líneas activas en bolívares pendientes de cobro'} '
            '$_ofScopeLabel. Los demás almacenes y las líneas en divisas, pagadas o retiradas no se modifican.\n\n'
            'Tasa congelada: ${preview.frozenTasa == null ? '—' : formatVesAmount(preview.frozenTasa!, fractionDigits: 4)}\n'
            'Tasa vigente: ${formatVesAmount(live, fractionDigits: 4)}\n\n'
            'Bs actuales: ${formatBsLabel(preview.oldBs)}\n'
            'Bs nuevos: ${formatBsLabel(preview.newBs)}\n\n'
            'Esta acción no se puede repetir para $_forScopeLabel.',
            style: TextStyle(color: theme.textSecondary, height: 1.38),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Actualizar una vez'),
            ),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await OrdersService.adminRecalcPedidoTasaBcv(
        transactionRequestId: eligible.first.id,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Bolívares $_ofScopeLabel actualizados a ${formatBsLabel(preview.newBs)}.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    if (_loadingRate) return const SizedBox.shrink();

    if (_alreadyUsed) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          'La tasa BCV $_ofScopeLabel ya fue actualizada una vez por administración.',
          style: TextStyle(fontSize: 12.5, color: theme.textSecondary),
        ),
      );
    }

    final live = _liveTasa;
    if (live == null || live <= 0) return const SizedBox.shrink();

    final preview = computeBcvRecalcPreview(widget.lines, live);
    if (preview.eligibleCount == 0 || !preview.hasStale) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: theme.brandContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'La tasa congelada difiere de la vigente. '
                'Puede actualizar los bolívares pendientes $_ofScopeLabel una sola vez '
                '(${preview.eligibleCount == 1 ? '1 línea elegible' : '${preview.eligibleCount} líneas elegibles'}: '
                '${formatBsLabel(preview.oldBs)} → ${formatBsLabel(preview.newBs)}).',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: theme.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  onPressed: _busy ? null : _confirmAndRun,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.currency_exchange, size: 18),
                  label: Text(
                    _busy ? 'Actualizando…' : 'Actualizar Bs con tasa vigente',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
