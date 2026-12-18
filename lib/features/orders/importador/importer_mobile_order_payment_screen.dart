import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/widgets/importer_workflow_app_bar.dart';

import '../../../app/theme/b2b_theme_extension.dart';
import '../../../core/utils/app_date_format.dart';
import '../../../core/widgets/lucide_icon.dart';
import '../../payments/pago_revision_estado.dart';
import '../../profile/app_home_role.dart';
import '../shared/order_detail_layout.dart';
import '../shared/order_list_entry.dart';
import '../shared/order_reservation_proposal.dart';
import '../shared/transaction_request_model.dart';
import 'importer_b2b_pago_comprobante_section.dart';
import 'importer_order_invoice_section.dart';

class ImporterMobileOrderPaymentScreen extends StatefulWidget {
  const ImporterMobileOrderPaymentScreen({
    super.key,
    required this.initialLines,
    required this.loadLines,
    this.onLoaded,
  });

  final List<TransactionRequestModel> initialLines;
  final Future<List<TransactionRequestModel>> Function() loadLines;
  final ValueChanged<List<TransactionRequestModel>>? onLoaded;

  @override
  State<ImporterMobileOrderPaymentScreen> createState() =>
      _ImporterMobileOrderPaymentScreenState();
}

class _ImporterMobileOrderPaymentScreenState
    extends State<ImporterMobileOrderPaymentScreen> {
  late List<TransactionRequestModel> _lines = widget.initialLines;
  bool _loading = true;
  bool _loadFailed = false;
  int _loadVersion = 0;

  @override
  void initState() {
    super.initState();
    OrderReservationSync.listenable.addListener(_onReservationSync);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void dispose() {
    OrderReservationSync.listenable.removeListener(_onReservationSync);
    super.dispose();
  }

  void _onReservationSync() {
    if (!mounted) return;
    _refresh();
  }

  Future<void> _refresh() async {
    final version = ++_loadVersion;
    if (mounted) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    try {
      final latest = await widget.loadLines();
      final byId = {for (final line in latest) line.id: line};
      final scoped = <TransactionRequestModel>[];
      for (final original in widget.initialLines) {
        final line = byId[original.id];
        if (line == null ||
            line.aliadoId != original.aliadoId ||
            line.ownerId != original.ownerId) {
          throw StateError('El pedido ya no está disponible.');
        }
        scoped.add(line);
      }
      if (version != _loadVersion) return;
      widget.onLoaded?.call(scoped);
      if (mounted) setState(() => _lines = scoped);
    } catch (_) {
      if (mounted && version == _loadVersion) {
        setState(() => _loadFailed = true);
      }
    } finally {
      if (mounted && version == _loadVersion) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final entry = OrderListEntry(_lines, viewerRole: AppHomeRole.importador);
    final active = activeOrderLines(_lines);
    final scope = active.isNotEmpty ? active : _lines;
    final paymentLocked =
        scope.every((l) => l.proveedorPagoRecibidoPorMayorista);
    final paymentRejected =
        !paymentLocked && scope.any((l) => l.proveedorPagoDiferenciaReportada);
    final paymentPendingReview = !paymentLocked &&
        !paymentRejected &&
        scope.any((l) => l.proveedorPagoPendienteRevisionMayorista);
    final paidByB2b = paymentLocked;
    final hasInvoice = scope.any((l) => l.hasProveedorFactura);
    final freight = scope
        .where((line) =>
            line.esPedidoHistoricoPreMediacion &&
            line.carrierFletePagoSeparado)
        .toList();

    return Scaffold(
      backgroundColor: theme.background,
      appBar: importerWorkflowAppBar(context, 'Factura y pago de B2B'),
      body: SafeArea(
        top: false,
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
                14, 14, 14, 20 + MediaQuery.paddingOf(context).bottom),
            children: [
              OrderDetailSection(
                title: entry.provider,
                icon: Icons.storefront_outlined,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Pedido ${entry.reference}',
                        style: TextStyle(color: theme.textSecondary)),
                    const SizedBox(height: 10),
                    Text('Importe del pedido',
                        style: TextStyle(
                            color: theme.textSecondary, fontSize: 13)),
                    const SizedBox(height: 2),
                    Text(entry.amount,
                        style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    _statusChip(
                      paymentLocked
                          ? 'Pago de B2B confirmado · cerrado'
                          : paymentRejected
                              ? 'Comprobante rechazado · esperando reenvío'
                              : paymentPendingReview
                                  ? 'Comprobante B2B pendiente de tu confirmación'
                                  : hasInvoice
                                      ? 'Factura enviada · pago B2B pendiente'
                                      : 'Factura a B2B pendiente',
                      paymentLocked,
                    ),
                    if (_confirmationDate case final confirmed?
                        when paidByB2b)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                            'Registrado el ${formatEsShortDateTime(confirmed)}',
                            style: TextStyle(color: theme.textSecondary)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_loading)
                const LinearProgressIndicator()
              else if (_loadFailed)
                OrderDetailSection(
                  title: 'No se pudo actualizar el pedido',
                  icon: Icons.sync_problem_outlined,
                  child: OutlinedButton(
                    onPressed: _refresh,
                    child: const Text('Reintentar'),
                  ),
                )
              else ...[
                OrderDetailSection(
                  title: 'Su factura a B2B Conecta',
                  icon: Icons.description_outlined,
                  child: ImporterOrderInvoiceSection(
                    request: scope.first,
                    invoiceBundleLines: _lines,
                    mobileManagement: true,
                    onChanged: _refresh,
                  ),
                ),
                const SizedBox(height: 12),
                OrderDetailSection(
                  title: 'Pago de B2B Conecta a usted',
                  icon: Icons.payments_outlined,
                  child: ImporterB2bPagoComprobanteSection(
                    lines: scope,
                    onChanged: _refresh,
                    highlightReview: scope
                        .any((l) => l.proveedorPagoPendienteRevisionMayorista),
                  ),
                ),
                if (freight.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  OrderDetailSection(
                    title: 'Flete · pago al transportista',
                    icon: Icons.local_shipping_outlined,
                    child: Text(_freightStatus(freight)),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  DateTime? get _confirmationDate {
    final dates = _lines
        .map((line) => line.proveedorPagoConfirmadoAt)
        .whereType<DateTime>();
    return dates.fold<DateTime?>(
        null,
        (latest, date) =>
            latest == null || date.isAfter(latest) ? date : latest);
  }

  Widget _statusChip(String label, bool ready) {
    final theme = B2BThemeExtension.of(context);
    final foreground = ready ? theme.successFg : theme.textPrimary;
    final background = ready ? theme.successBg : theme.surfaceSubtle;
    return DecoratedBox(
      decoration: BoxDecoration(
          color: background, borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LucideIcon(
              ready ? LucideGlyph.circleCheck : LucideGlyph.fileText,
              size: 17,
              color: foreground,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(label,
                  style: TextStyle(
                      color: foreground, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  static String _freightStatus(List<TransactionRequestModel> lines) {
    final states =
        lines.map((line) => line.fletePagoEstadoRevisionEfectivo).toSet();
    if (states.length > 1) return 'Estados de pago distintos';
    return switch (states.single) {
      PagoRevisionEstado.aprobado => 'Pago del flete confirmado',
      PagoRevisionEstado.enRevision => 'Pago del flete en revisión',
      PagoRevisionEstado.rechazado => 'Comprobante del flete rechazado',
      _ when lines.any((line) => line.hasFleteComprobantePago) =>
        'Comprobante del flete recibido',
      _ when lines.any((line) => line.hasFleteFactura) =>
        'Pago del flete pendiente',
      _ => 'Factura del flete pendiente',
    };
  }
}
