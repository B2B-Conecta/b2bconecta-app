import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/widgets/importer_workflow_app_bar.dart';

import '../../../app/theme/b2b_theme_extension.dart';
import '../../../core/utils/app_date_format.dart';
import '../../../core/utils/ves_amount_format.dart';
import '../../../core/widgets/lucide_icon.dart';
import '../../payments/importer_order_pago_verification_section.dart';
import '../../payments/mobile_supplier_payment_model.dart';
import '../../payments/pago_metodo.dart';
import '../../payments/pago_revision_estado.dart';
import '../../profile/app_home_role.dart';
import '../shared/order_detail_layout.dart';
import '../shared/order_list_entry.dart';
import '../shared/transaction_request_model.dart';
import 'importer_order_invoice_section.dart';
import 'importer_order_payment_status.dart';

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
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
    final status = ImporterOrderPaymentStatus.of(_lines);
    final ref = _lines.firstWhere((line) => line.hasComprobantePago,
        orElse: () => _lines.first);
    final quote = MobileSupplierPaymentQuote(_lines, ref.pagoMetodo);
    final mixedCurrency = orderHasMixedCurrencies(_lines);
    final agreedCurrency = mixedCurrency
        ? null
        : quote.bolivares
            ? 'BS'
            : orderAmountCurrency(_lines) == 'USD' || ref.pagoMetodo != null
                ? 'USD'
                : null;
    final expected = switch (agreedCurrency) {
      'BS' => quote.payable,
      'USD' when orderAmountCurrency(_lines) == 'USD' =>
        _lines.fold<double>(0, (total, line) => total + line.precioTotal),
      'USD' => quote.payable,
      _ => null,
    };
    final amount = expected == null
        ? entry.amount
        : _formatMoney(expected, agreedCurrency);
    final invoice = OrderDetailSection(
      title: 'Factura del pedido',
      icon: Icons.description_outlined,
      child: ImporterOrderInvoiceSection(
        request: _lines.first,
        invoiceBundleLines: _lines,
        mobileManagement: true,
        onChanged: _refresh,
      ),
    );
    final reviewFirst = status == ImporterOrderPaymentStatus.inReview ||
        status == ImporterOrderPaymentStatus.confirmed ||
        status == ImporterOrderPaymentStatus.rejected ||
        status == ImporterOrderPaymentStatus.mixed;
    final freight =
        _lines.where((line) => line.carrierFletePagoSeparado).toList();
    return Scaffold(
      backgroundColor: theme.background,
      appBar: importerWorkflowAppBar(context, 'Pago y factura'),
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
                    Text(amount,
                        style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    _statusLabel(status),
                    if (_confirmationDate case final confirmed?
                        when status == ImporterOrderPaymentStatus.confirmed)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                            'Confirmado el ${formatEsShortDateTime(confirmed)}',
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
                if (!reviewFirst) ...[invoice, const SizedBox(height: 12)],
                _paymentSection(ref, status, agreedCurrency, expected),
                if (reviewFirst) ...[const SizedBox(height: 12), invoice],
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
    final dates =
        _lines.map((line) => line.pagoAprobadoAt).whereType<DateTime>();
    return dates.fold<DateTime?>(
        null,
        (latest, date) =>
            latest == null || date.isAfter(latest) ? date : latest);
  }

  Widget _statusLabel(ImporterOrderPaymentStatus status) {
    final theme = B2BThemeExtension.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final (icon, foreground, background) = switch (status) {
      ImporterOrderPaymentStatus.confirmed => (
          LucideGlyph.circleCheck,
          dark ? theme.successFg : const Color(0xFF166534),
          theme.successBg
        ),
      ImporterOrderPaymentStatus.rejected => (
          LucideGlyph.circleAlert,
          scheme.onErrorContainer,
          scheme.errorContainer
        ),
      ImporterOrderPaymentStatus.inReview ||
      ImporterOrderPaymentStatus.mixed =>
        (
          LucideGlyph.fileText,
          dark ? theme.warningFg : const Color(0xFF92400E),
          theme.warningBg
        ),
      _ => (LucideGlyph.fileText, theme.textPrimary, theme.surfaceSubtle),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
          color: background, borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LucideIcon(icon, size: 17, color: foreground),
            const SizedBox(width: 7),
            Flexible(
              child: Text(status.label,
                  style: TextStyle(
                      color: foreground, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paymentSection(
      TransactionRequestModel ref,
      ImporterOrderPaymentStatus status,
      String? agreedCurrency,
      double? expected) {
    final declaration = ref.pagoDeclaracion;
    final declared = declaration['amount'];
    final currency = declaration['currency'];
    final declaredCurrency =
        currency == 'BS' || currency == 'USD' ? currency as String : null;
    final reference = declaration['reference'];
    final paidOn = DateTime.tryParse(declaration['paid_on']?.toString() ?? '');
    final note = declaration['note'];
    final rejectionReasons = _lines
        .where((line) =>
            line.pagoEstadoRevisionEfectivo == PagoRevisionEstado.rechazado)
        .map((line) => line.pagoComprobanteRechazoNota?.trim())
        .whereType<String>()
        .where((reason) => reason.isNotEmpty)
        .toSet();
    return OrderDetailSection(
      title: 'Pago de la tienda',
      icon: Icons.receipt_long_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ref.pagoMetodo case final method? when method.trim().isNotEmpty)
            _fact('Método declarado', PagoMetodo.labelEs(method)),
          if (declared is num)
            _fact('Monto declarado',
                _formatMoney(declared.toDouble(), declaredCurrency)),
          if (reference is String && reference.trim().isNotEmpty)
            _fact('Referencia', reference),
          if (paidOn != null)
            _fact('Fecha del pago', formatEsShortDate(paidOn)),
          if (ref.comprobantePagoSubmittedAt case final submitted?)
            _fact('Comprobante registrado', formatEsShortDateTime(submitted)),
          if (note is String && note.trim().isNotEmpty) _fact('Nota', note),
          if (declared is num && expected != null && declaredCurrency != null)
            if (declaredCurrency != agreedCurrency)
              const Text(
                  'El monto se declaró en una moneda distinta a la del pedido.')
            else if ((declared - expected).abs() > .009)
              Text(status == ImporterOrderPaymentStatus.inReview
                  ? 'El monto declarado difiere del importe del pedido. Revisa el comprobante antes de confirmar.'
                  : 'El monto declarado difiere del importe del pedido.'),
          if (status == ImporterOrderPaymentStatus.invoicePending ||
              status == ImporterOrderPaymentStatus.paymentPending)
            const Text('La tienda todavía no ha enviado un comprobante.'),
          if (status == ImporterOrderPaymentStatus.mixed)
            const Text('Las partidas tienen distintos estados de pago.'),
          if (status == ImporterOrderPaymentStatus.rejected ||
              rejectionReasons.isNotEmpty)
            for (final reason in rejectionReasons.isEmpty
                ? ['Sin motivo registrado.']
                : rejectionReasons)
              _fact('Motivo del rechazo', reason),
          ImporterOrderPagoVerificationSection(
            request: _lines.first,
            bundleLines: _lines,
            mobileManagement: true,
            onChanged: _refresh,
          ),
        ],
      ),
    );
  }

  Widget _fact(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: '$label\n'),
          TextSpan(
              text: value, style: const TextStyle(fontWeight: FontWeight.w700)),
        ])),
      );

  static String _formatMoney(double amount, String? currency) =>
      currency == 'BS'
          ? formatBsLabel(amount)
          : '${formatRefAmount(amount)}${currency == 'USD' ? ' USD' : ''}';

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
