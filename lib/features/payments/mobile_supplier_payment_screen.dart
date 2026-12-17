import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'dart:math';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/desktop_workflow.dart';
import 'package:motolink_pro_app/core/widgets/b2b_header_title.dart';
import 'package:flutter/services.dart';
import 'package:file_saver/file_saver.dart';
import '../../app/theme/b2b_theme_extension.dart';
import '../../core/data/supabase_service.dart';
import '../../core/utils/app_date_format.dart';
import '../../core/utils/document_pick_utils.dart';
import '../../core/utils/stored_file_frame.dart';
import '../orders/shared/order_document_preview.dart';
import '../../core/utils/stored_file_actions.dart';
import '../../core/utils/upload_file_guard.dart';
import '../../core/utils/ves_amount_format.dart';
import '../orders/shared/order_flow_copy/order_vocab.dart';
import '../orders/shared/transaction_request_model.dart';
import '../orders/shared/order_payment_pricing.dart';
import '../orders/aliado/aliado_order_cod_banner.dart';
import 'mobile_supplier_payment_model.dart';
import 'pago_metodo.dart';
import 'pago_revision_estado.dart';
import 'payments_service.dart';

typedef SupplierPaymentSubmit = Future<void> Function(
    List<TransactionRequestModel>,
    SupplierPaymentDeclaration,
    PickedDocumentBytes?);

/// Guided payment. The supplied lines always belong to one supplier.
class MobileSupplierPaymentScreen extends StatefulWidget {
  const MobileSupplierPaymentScreen(
      {super.key,
      required this.lines,
      required this.onChanged,
      this.onMessage,
      this.loadLines,
      this.pickProof,
      this.submit,
      this.refreshInterval = const Duration(seconds: 30),
      this.now});
  final List<TransactionRequestModel> lines;
  final VoidCallback onChanged;
  final VoidCallback? onMessage;
  final Future<List<TransactionRequestModel>> Function()? loadLines;
  final Future<PickedDocumentBytes?> Function(DocumentPickChannel)? pickProof;
  final SupplierPaymentSubmit? submit;
  final DateTime Function()? now;
  final Duration? refreshInterval;
  @override
  State<MobileSupplierPaymentScreen> createState() =>
      _MobileSupplierPaymentScreenState();
}

class _MobileSupplierPaymentScreenState
    extends State<MobileSupplierPaymentScreen> with WidgetsBindingObserver {
  static const _blue = Color(0xFF0047E1);
  final _scroll = ScrollController(), _form = GlobalKey<FormState>();
  final _reference = TextEditingController(),
      _amount = TextEditingController(),
      _note = TextEditingController();
  late List<TransactionRequestModel> _lines;
  late DateTime _paidOn;
  String? _method, _error, _submissionId;
  PickedDocumentBytes? _proof;
  String? _pdfUrl;
  int _step = 0;
  bool _sending = false,
      _refreshing = false,
      _picking = false,
      _submitted = false,
      _uncertain = false;
  bool _loadFailed = false;
  Timer? _statusTimer;
  DateTime get _now => (widget.now ?? DateTime.now)();
  TransactionRequestModel get _ref => _lines.first;
  MobileSupplierPaymentQuote get _quote =>
      MobileSupplierPaymentQuote(_lines, _method);
  String get _status => supplierPaymentStatus(_lines);
  bool get _canEdit => supplierPaymentEditable(_lines);
  bool get _reviewing => _lines.any(
      (l) => l.pagoEstadoRevisionEfectivo == PagoRevisionEstado.enRevision);
  bool get _hasSubmission => _lines
      .any((l) => l.comprobantePagoSubmittedAt != null || l.hasComprobantePago);
  B2BThemeExtension get _theme => B2BThemeExtension.of(context);
  Color get _accent => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF85B0FF)
      : _blue;
  Color get _success => Theme.of(context).brightness == Brightness.dark
      ? _theme.successFg
      : const Color(0xFF15803D);

  @override
  void initState() {
    super.initState();
    _lines = List.of(widget.lines);
    _paidOn = DateUtils.dateOnly(_now);
    _reference.text = _ref.pagoDeclaracion['reference'] as String? ?? '';
    _note.text = _ref.pagoDeclaracion['note'] as String? ?? '';
    final savedDate =
        DateTime.tryParse(_ref.pagoDeclaracion['paid_on'] as String? ?? '');
    if (savedDate != null && !savedDate.isAfter(_paidOn)) _paidOn = savedDate;
    final savedAmount = _ref.pagoDeclaracion['amount'];
    if (savedAmount is num) _amount.text = savedAmount.toStringAsFixed(2);
    _syncMethod();
    if (_hasSubmission || _status == 'Pago confirmado') _step = 3;
    WidgetsBinding.instance.addObserver(this);
    if (widget.loadLines != null && widget.refreshInterval != null) {
      _statusTimer = Timer.periodic(widget.refreshInterval!, (_) {
        if (mounted &&
            _step == 3 &&
            ModalRoute.of(context)?.isCurrent == true) {
          _refresh();
        }
      });
    }
    if (widget.loadLines != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    }
  }

  void _syncMethod() {
    final methods = _quote.methods;
    if (_hasSubmission && _reviewing && _ref.pagoMetodo != null) {
      _method = _ref.pagoMetodo;
      return;
    }
    if (_status == 'Pago confirmado' && _ref.pagoMetodo != null) {
      _method = _ref.pagoMetodo;
      return;
    }
    if (!methods.contains(_method)) {
      _method = methods.contains(_ref.pagoMetodo)
          ? _ref.pagoMetodo
          : (methods.isEmpty ? null : methods.first);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _step == 3 && !_sending) {
      _refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusTimer?.cancel();
    _scroll.dispose();
    _reference.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _error = null;
    });
    _showStepFromTop();
  }

  void _showStepFromTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  Future<void> _refresh() async {
    if (_refreshing || _sending || widget.loadLines == null) return;
    setState(() => _refreshing = true);
    try {
      final refreshed = await widget.loadLines!();
      if (!mounted) return;
      final ids = _lines.map((l) => l.id).toSet();
      final supplier = refreshed
          .where((l) =>
              l.ownerId == _ref.ownerId &&
              l.aliadoId == _ref.aliadoId &&
              l.checkoutGroupId == _ref.checkoutGroupId)
          .toList();
      if (supplier.isEmpty ||
          !ids.every((id) => supplier.any((l) => l.id == id))) {
        throw StateError(
            'El pedido cambió. Vuelve al detalle para actualizarlo.');
      }
      final pricesChanged = _lines.length != supplier.length ||
          _lines.any((old) => supplier.any((l) =>
              l.id == old.id &&
              (l.precioTotal != old.precioTotal ||
                  l.totalBs != old.totalBs ||
                  l.metodoPagoMoneda != old.metodoPagoMoneda)));
      setState(() {
        _loadFailed = false;
        _error = null;
        _lines = supplier;
        _syncMethod();
        if (supplier.any((l) =>
            l.pagoDeclaracion['submission_id'] == _submissionId &&
            _submissionId != null)) _submitted = false;
        if (pricesChanged && _step == 2 && !_uncertain) {
          _step = 0;
          _submissionId = null;
          _error = 'El importe cambió. Revisa el resumen antes de continuar.';
        }
        if (_status == 'Pago confirmado') {
          _step = 3;
          _uncertain = false;
          _submitted = false;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadFailed = true;
          _error =
              'No pudimos actualizar el pedido. Reintenta antes de enviar un pago.';
        });
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _draftChanged() {
    if (!_uncertain) _submissionId = null;
  }

  Future<void> _pick(DocumentPickChannel channel) async {
    if (_picking || _sending || _uncertain) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final picked = await (widget.pickProof?.call(channel) ??
          pickKycDocument(channel: channel));
      if (picked == null || !mounted) return;
      final checked = UploadFileGuard.check(picked.bytes, picked.fileName,
          kind: UploadKind.imageOrPdf);
      setState(() {
        _proof = PickedDocumentBytes(
            bytes: checked.bytes, fileName: checked.fileName);
        _pdfUrl = checked.mime == 'application/pdf'
            ? Uri.dataFromBytes(checked.bytes, mimeType: checked.mime)
                .toString()
            : null;
        _submissionId = null;
      });
    } on UploadRejectedException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'No pudimos abrir el archivo. Intenta con otra imagen o PDF.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _send() async {
    if (_sending || _refreshing || _loadFailed) return;
    if (!_form.currentState!.validate()) return;
    if (!_canEdit) {
      _go(3);
      return;
    }
    if (_method != PagoMetodo.efectivo && _proof == null) {
      setState(() => _error = 'Adjunta un comprobante antes de enviarlo.');
      return;
    }
    _submissionId ??= _newId();
    final declaration = SupplierPaymentDeclaration(
        submissionId: _submissionId!,
        method: _method!,
        reference: _reference.text,
        paidOn: _paidOn,
        amount: parseDeclaredPaymentAmount(_amount.text)!,
        currency: _quote.currency,
        previousSubmissionId:
            _ref.pagoDeclaracion['submission_id'] as String? ?? '',
        note: _note.text);
    setState(() {
      _sending = true;
      _error = null;
    });
    var sent = false;
    try {
      if (widget.submit != null) {
        await widget.submit!(_lines, declaration, _proof);
      } else {
        await PaymentsService.submitMobileSupplierPayment(
            lines: _lines, declaration: declaration, proof: _proof);
      }
      if (!mounted) return;
      setState(() {
        _submitted = true;
        _uncertain = false;
        _step = 3;
      });
      FocusScope.of(context).unfocus();
      _showStepFromTop();
      widget.onChanged();
      sent = true;
    } catch (e) {
      if (!mounted) return;
      // Transport failures may have committed; retry exactly the same declaration.
      final known = e.toString().contains('PostgrestException') ||
          e is ArgumentError ||
          e is UploadRejectedException ||
          e is StateError;
      setState(() {
        _uncertain = !known;
        _error = known
            ? 'No se pudo registrar el pago. ${_friendlyError(e)}'
            : 'No recibimos confirmación. Conservamos estos datos: pulsa «Verificar envío» para consultar o reintentar el mismo envío.';
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
    if (sent && mounted) await _refresh();
  }

  String _friendlyError(Object e) {
    final text = e.toString();
    if (text.contains('PGRST202') || text.contains('pago_declaracion')) {
      return 'La función de pagos aún no está habilitada en este entorno.';
    }
    if (e is ArgumentError || e is UploadRejectedException) return text;
    if (text.contains('message:')) {
      return text.split('message:').last.split(', code:').first.trim();
    }
    return 'Actualiza el pedido y revisa los datos antes de reintentar.';
  }

  static String _newId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final h = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<void> _file(TransactionRequestModel line,
      {bool download = false, bool proof = false}) async {
    try {
      final path = proof
          ? line.comprobantePagoStoragePath
          : line.facturaB2bStoragePath;
      if (path == null) return;
      final name = (proof
              ? line.comprobantePagoFileName
              : line.facturaB2bFileName) ??
          (proof ? 'Comprobante' : 'Factura B2B');
      if (download) {
        final url = proof
            ? await SupabaseService.createSignedUrlForComprobantePago(path)
            : await SupabaseService.createSignedUrlForOrderInvoice(path);
        await downloadStoredFile(url, name);
      } else if (!mounted) {
        return;
      } else if (proof) {
        await showOrderPaymentProofPreview(context, line);
      } else {
        await showOrderFacturaB2bPreview(context, line);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No pudimos abrir el archivo. Reintenta.');
      }
    }
  }

  Future<void> _showProof() async {
    final proof = _proof;
    if (proof == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (context) => Scaffold(
              appBar: AppBar(title: Text(proof.fileName)),
              body: _pdfUrl == null
                  ? Center(
                      child:
                          InteractiveViewer(child: Image.memory(proof.bytes)))
                  : Column(children: [
                      Expanded(
                          child: buildStoredFileFrame(_pdfUrl!) ??
                              Center(
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                    const MaterialLucideIcon(Icons.picture_as_pdf_outlined,
                                        size: 64),
                                    Text(proof.fileName),
                                  ]))),
                      SafeArea(
                          child: TextButton(
                              onPressed: () async {
                                try {
                                  await FileSaver.instance.saveFile(
                                      name: 'comprobante',
                                      bytes: proof.bytes,
                                      ext: 'pdf',
                                      mimeType: MimeType.pdf);
                                } catch (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                            content: Text(
                                                'No pudimos guardar el PDF. Reintenta.')));
                                  }
                                }
                              },
                              child: const Text('Guardar PDF para revisarlo'))),
                    ]),
            )));
  }

  Widget _panel(Widget child) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: _theme.surfaceCard, borderRadius: BorderRadius.circular(16)),
      child: child);
  Widget _heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      child: Text(text,
          style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: _theme.textPrimary)));
  Widget _row(String label, String value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Text(label,
                style: TextStyle(color: _theme.textSecondary, fontSize: 13))),
        const SizedBox(width: 10),
        Flexible(
            fit: FlexFit.tight,
            child: Text(value,
                textAlign: TextAlign.right,
                style: TextStyle(
                    color: _theme.textPrimary,
                    fontSize: strong ? 19 : 14,
                    fontWeight: strong ? FontWeight.w800 : FontWeight.w600))),
      ]));
  Widget _notice(String text, {bool warning = false}) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: warning ? _theme.warningBg : _theme.brandContainer,
          borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        MaterialLucideIcon(Icons.info_outline,
            size: 20, color: warning ? _theme.warningFg : _theme.textPrimary),
        const SizedBox(width: 9),
        Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 13, height: 1.35, color: _theme.textPrimary)))
      ]));
  String _money(double? value, {String? currency}) => value == null
      ? 'Importe por confirmar'
      : (currency ?? _quote.currency) == 'BS'
          ? formatBsLabel(value)
          : '${formatRefAmount(value)} USD';

  String _supplierSentenceName(String? name) {
    final value = (name ?? '').trim();
    // Cara minorista: Almacén [Estado]; sin razón social del proveedor.
    final subject = value.isEmpty ? 'este almacén' : value;
    return subject.endsWith('.')
        ? subject.substring(0, subject.length - 1)
        : subject;
  }

  String get _primaryLabel {
    if (_sending) return 'Enviando…';
    return switch (_step) {
      0 when _hasSubmission => 'Ver comprobante',
      0 when !_canEdit => 'Esperando la factura',
      0 when _quote.methods.isEmpty => 'Sin métodos de pago',
      0 => 'Ver métodos de pago',
      1 => 'Ya pagué · Revisar comprobante',
      2 when _uncertain => 'Verificar envío',
      2 when _method == PagoMetodo.efectivo => 'Registrar pago en efectivo',
      2 => 'Enviar comprobante',
      _ => 'Volver al pedido',
    };
  }

  String? get _primaryHint {
    if (_step != 0 || _hasSubmission) return null;
    if (_canEdit && _quote.methods.isNotEmpty) return null;
    if (!_canEdit) {
      return 'Se habilita cuando ${OrderVocab.b2b} adjunte la factura.';
    }
    if (_quote.methods.isEmpty) {
      return 'Este pedido no tiene un método compatible. Consulta a ${OrderVocab.b2bShort}.';
    }
    return null;
  }

  Map<String, dynamic> get _declaration => _submitted
      ? {
          'reference': _reference.text,
          'paid_on': formatEsShortDate(_paidOn),
          'amount': parseDeclaredPaymentAmount(_amount.text),
          'currency': _quote.currency,
          'note': _note.text
        }
      : _ref.pagoDeclaracion;

  Widget _registeredPayment() {
    final reference = (_declaration['reference'] as String? ?? '').trim();
    final paidOn = _declaration['paid_on']?.toString();
    final amount = _declaration['amount'];
    return _panel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Tu comprobante',
          style: TextStyle(
              color: _theme.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 16)),
      const SizedBox(height: 6),
      _paymentBadge(),
      if (_method != null) _row('Método', PagoMetodo.labelEs(_method!)),
      if (amount is num)
        _row('Monto declarado',
            _money(amount.toDouble(), currency: _declaration['currency'] as String?)),
      if (reference.isNotEmpty) _row('Referencia', reference),
      if (paidOn != null && paidOn.isNotEmpty) _row('Fecha del pago', paidOn),
      const SizedBox(height: 8),
      Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48)),
              onPressed: _openReceipt,
              icon: const MaterialLucideIcon(Icons.receipt_long_outlined),
              label: const Text('Ver comprobante'))),
    ]));
  }

  Future<void> _openReceipt() async {
    final desktop =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    final view = _PaymentReceiptView(
      line: _ref,
      method: _method,
      amount: _declaration['amount'] is num
          ? _money((_declaration['amount'] as num).toDouble(),
              currency: _declaration['currency'] as String?)
          : _money(_quote.payable),
      reference: (_declaration['reference'] as String? ?? '').trim(),
      paidOn: _declaration['paid_on']?.toString() ?? '',
      status: _status,
      fullscreen: !desktop,
      headerColor: _blue,
    );
    if (desktop) {
      final height = MediaQuery.sizeOf(context).height;
      await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog(
              backgroundColor: B2BThemeExtension.of(ctx).dialogSurface,
              insetPadding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: 720, maxHeight: min(height * 0.86, 760)),
                  child: view)));
      return;
    }
    await Navigator.of(context).push<void>(MaterialPageRoute(
        fullscreenDialog: true, builder: (_) => view));
  }
  Widget _supplier() =>
      _panel(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        MaterialLucideIcon(Icons.storefront_outlined, color: _accent, size: 25),
        const SizedBox(width: 10),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              _ref.displaySupplierName.isNotEmpty
                  ? _ref.displaySupplierName
                  : 'Almacén',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(
              'Pedido #${(_ref.checkoutGroupId ?? _ref.id).replaceAll('-', '').substring(0, min(8, (_ref.checkoutGroupId ?? _ref.id).replaceAll('-', '').length)).toUpperCase()}',
              style: TextStyle(fontSize: 12, color: _theme.textSecondary)),
          if (_step > 0)
            Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text(_money(_quote.payable),
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800))),
        ])),
      ]));

  Widget _paymentBadge() => Align(
      alignment: Alignment.centerLeft,
      child: Container(
          key: const ValueKey('invoice-payment-status'),
          margin: const EdgeInsets.only(top: 7),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
              color: _status == 'Pago confirmado'
                  ? _theme.successBg
                  : _theme.warningBg,
              borderRadius: BorderRadius.circular(20)),
          child: Text(_status,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _status == 'Pago confirmado'
                      ? _success
                      : _theme.textPrimary))));

  Widget _productPaymentRow(TransactionRequestModel line) {
    final total = OrderPaymentPricing.previewForRequest(
            request: line, pagoMetodo: _method)
        .total;
    final currency = _quote.bolivares ? 'REF' : 'USD';
    final unit = line.cantidad > 0 ? total / line.cantidad : total;
    final amount = Text('${formatRefAmount(total)} $currency',
        textAlign: TextAlign.right,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14));
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 52,
              height: 52,
              child: line.productImageUrls.isEmpty
                  ? const MaterialLucideIcon(Icons.inventory_2_outlined)
                  : Image.network(line.productImageUrls.first,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          const MaterialLucideIcon(Icons.inventory_2_outlined))),
          const SizedBox(width: 10),
          Expanded(child: LayoutBuilder(builder: (context, constraints) {
            final narrow = constraints.maxWidth < 235 ||
                MediaQuery.textScalerOf(context).scale(14) > 18;
            final details =
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(line.productName ?? 'Producto',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(
                  '${line.cantidad} ${line.cantidad == 1 ? 'ud' : 'uds'} × ${formatRefAmount(unit, fractionDigits: (unit * 100 - (unit * 100).round()).abs() > .0001 ? 4 : 2)} $currency',
                  style: TextStyle(
                      fontSize: 12, height: 1.35, color: _theme.textSecondary)),
            ]);
            if (narrow) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [details, const SizedBox(height: 6), amount]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: details),
              const SizedBox(width: 10),
              Flexible(fit: FlexFit.tight, child: amount)
            ]);
          })),
        ]));
  }

  List<Widget> _invoice({Widget? primaryBeforeSummary}) {
    final invoices = <String, TransactionRequestModel>{
      for (final l in _lines)
        if (l.hasFacturaB2bParaMinorista) l.facturaB2bStoragePath!: l
    };
    final contraEntrega = _lines.any((l) => l.esPagoContraEntrega);
    return [
      AliadoOrderCodBanner(lines: _lines),
      if (contraEntrega) const SizedBox(height: 4),
      if (invoices.isEmpty)
        _notice(
          contraEntrega
              ? '${OrderVocab.b2b} aún no envía la factura o confirmación. Con pago contra entrega, abone al recibir.'
              : OrderVocab.aliadoEsperaFacturaB2b,
        ),
      for (final line in invoices.values)
        _panel(
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MaterialLucideIcon(Icons.description_outlined, color: _accent, size: 30),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(line.facturaB2bFileName ?? OrderVocab.facturaB2b,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 16)),
                  _paymentBadge(),
                  if (line.facturaB2bLiberadaAt != null)
                    Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                            'Disponible: ${formatEsShortDate(line.facturaB2bLiberadaAt!)}',
                            style: TextStyle(
                                fontSize: 12, color: _theme.textSecondary))),
                ]))
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 4, children: [
            OutlinedButton.icon(
                onPressed: () => _file(line),
                icon: const MaterialLucideIcon(Icons.visibility_outlined, size: 18),
                label: const Text('Ver factura')),
            OutlinedButton.icon(
                onPressed: () => _file(line, download: true),
                icon: const MaterialLucideIcon(Icons.download_outlined, size: 18),
                label: const Text('Descargar')),
          ]),
        ])),
      if (primaryBeforeSummary != null) ...[
        const SizedBox(height: 8),
        primaryBeforeSummary,
        const SizedBox(height: 16),
      ],
      _heading('Resumen del pedido'),
      _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < _lines.length; i++) ...[
          if (i > 0) const Divider(height: 12),
          _productPaymentRow(_lines[i]),
        ],
        const Divider(height: 18),
        _row('Productos',
            '${formatRefAmount(_quote.productTotal)} ${_quote.bolivares ? 'REF' : 'USD'}'),
        _row(OrderVocab.aliadoImporteB2b, _money(_quote.payable), strong: true),
        if (_quote.bolivares && _quote.rate != null)
          Text(
              'Tasa aplicada: Bs ${formatTasaBcvDisplay(_quote.rate!, fractionDigits: 4)} por REF',
              style: TextStyle(fontSize: 12, color: _theme.textSecondary)),
      ])),
      if (_lines.any((l) => l.aliadoMuestraSeccionFleteSeparado))
        _notice(
            'El flete se paga por separado al transportista. No está incluido en este comprobante.')
      else if (_lines.any((l) => l.hasExtraShippingCost))
        _notice(
            'Hay un cargo de envío informado en el pedido. Comprueba en la factura cómo debes pagarlo; no se suma automáticamente al importe de productos.')
      else if (_ref.customerPickup)
        _notice('Retiro en tienda sin costo de transporte.'),
      _notice(
          'Este pago corresponde únicamente a ${_supplierSentenceName(_ref.displaySupplierName)}. Revisa que el importe coincida con su factura.'),
      if (_hasSubmission) _registeredPayment(),
      if (_quote.methods.isEmpty)
        _notice(
            '${OrderVocab.b2b} no tiene métodos compatibles con la moneda del pedido. Consúltalo antes de pagar.',
            warning: true),
    ];
  }

  static IconData _methodIcon(String method) => switch (method) {
        PagoMetodo.pagoMovil => Icons.phone_android_outlined,
        PagoMetodo.transferencia => Icons.account_balance_outlined,
        PagoMetodo.efectivo => Icons.payments_outlined,
        PagoMetodo.usdt => Icons.currency_exchange_outlined,
        _ => Icons.account_balance_wallet_outlined
      };
  static String _methodDescription(String method) => switch (method) {
        PagoMetodo.pagoMovil => 'Pago desde tu banco en bolívares.',
        PagoMetodo.transferencia =>
          'Transferencia desde tu cuenta en bolívares.',
        PagoMetodo.zelleDivisas => 'Pago en USD a la cuenta indicada.',
        PagoMetodo.usdt => 'Confirma la red y la dirección antes de enviar.',
        PagoMetodo.efectivo => 'Entrega según lo acordado con ${OrderVocab.b2b}.',
        _ => 'Sigue las instrucciones de ${OrderVocab.b2b}.',
      };
  List<Widget> _methods() {
    final methods = _quote.methods;
    final locked = _reviewing && _hasSubmission;
    final details = _ref.pagoInstruccionesImportadorFor(_method)?.trim();
    return [
      _heading(_quote.bolivares
          ? '¿Cómo pagarás en bolívares?'
          : '¿Cómo pagarás en USD?'),
      for (final method in methods)
        Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
                color: _method == method
                    ? _theme.brandContainer
                    : _theme.surfaceCard,
                borderRadius: BorderRadius.circular(14),
                child: RadioListTile<String>(
                  value: method,
                  groupValue: _method,
                  activeColor: _accent,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                          color: _method == method ? _blue : _theme.border)),
                  title: Row(children: [
                    MaterialLucideIcon(_methodIcon(method),
                        color: _theme.textPrimary, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(PagoMetodo.labelEs(method),
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)))
                  ]),
                  subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(_methodDescription(method),
                          style: TextStyle(
                              fontSize: 12,
                              height: 1.35,
                              color: _theme.textSecondary))),
                  onChanged: locked
                      ? null
                      : (value) => setState(() {
                            _method = value;
                            _draftChanged();
                            _amount.clear();
                          }),
                ))),
      if (locked)
        _notice(
            'El comprobante está pendiente de revisión. Puedes corregirlo conservando el mismo método de pago.'),
      if (_method != null)
        _panel(
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Datos para ${PagoMetodo.labelEs(_method!)}',
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          if (details == null || details.isEmpty)
            const Text(
                '${OrderVocab.b2b} aún no registró los datos de este método. Confírmalos por chat antes de pagar.')
          else ...[
            for (final item
                in details.split('\n').where((s) => s.trim().isNotEmpty))
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(item,
                            style:
                                const TextStyle(fontSize: 14, height: 1.4)))),
                IconButton(
                    tooltip: 'Copiar $item',
                    onPressed: () => _copy(item),
                    icon: const MaterialLucideIcon(Icons.copy_outlined, size: 19)),
              ]),
            TextButton.icon(
                onPressed: () => _copy(details),
                icon: const MaterialLucideIcon(Icons.copy_all_outlined, size: 18),
                label: const Text('Copiar todos los datos')),
          ],
        ])),
      _notice(_method == PagoMetodo.efectivo
          ? 'Entrega el efectivo según lo acordado con ${OrderVocab.b2b}. Luego registra el pago; la foto es opcional.'
          : 'Realiza el pago desde tu banco o aplicación y luego adjunta el comprobante. ${OrderVocab.b2b} no realiza la transferencia.'),
      if (_quote.payable == null)
        _notice(
            'Este pedido no tiene una tasa BCV aplicada. Consulta a ${OrderVocab.b2bShort} antes de transferir.',
            warning: true),
    ];
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Datos copiados.')));
  }

  List<Widget> _receipt() => [
        _heading(_method == PagoMetodo.efectivo
            ? 'Registra tu pago en efectivo'
            : 'Revisa tu comprobante'),
        if (_proof != null)
          _panel(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 80,
                height: 110,
                child: _pdfUrl == null
                    ? SizedBox(
                        height: 110,
                        child: Image.memory(_proof!.bytes,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) =>
                                const MaterialLucideIcon(Icons.broken_image_outlined, size: 24)))
                    : Padding(
                        padding: const EdgeInsets.all(16),
                        child: MaterialLucideIcon(Icons.picture_as_pdf_outlined,
                            size: 28, color: _accent))),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(_proof!.fileName,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                      _pdfUrl == null
                          ? 'Imagen adjunta · aún no enviada'
                          : 'PDF adjunto · aún no enviado',
                      style:
                          TextStyle(fontSize: 12, color: _theme.textSecondary)),
                  TextButton.icon(
                      onPressed: _showProof,
                      icon: const MaterialLucideIcon(Icons.visibility_outlined, size: 18),
                      label: const Text('Revisar archivo')),
                ])),
          ])),
        if (!_uncertain)
          Wrap(spacing: 8, runSpacing: 6, children: [
            OutlinedButton.icon(
                onPressed:
                    _picking ? null : () => _pick(DocumentPickChannel.file),
                icon: const MaterialLucideIcon(Icons.attach_file, size: 18),
                label: Text(_proof == null ? 'Adjuntar archivo' : 'Cambiar')),
            OutlinedButton.icon(
                onPressed:
                    _picking ? null : () => _pick(DocumentPickChannel.camera),
                icon: const MaterialLucideIcon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Cámara')),
            OutlinedButton.icon(
                onPressed:
                    _picking ? null : () => _pick(DocumentPickChannel.gallery),
                icon: const MaterialLucideIcon(Icons.photo_library_outlined, size: 18),
                label: const Text('Galería')),
          ]),
        const SizedBox(height: 16),
        TextFormField(
            key: const ValueKey('payment-reference'),
            controller: _reference,
            readOnly: _uncertain,
            maxLength: 100,
            decoration: InputDecoration(
                labelText: _method == PagoMetodo.efectivo
                    ? 'Referencia (opcional)'
                    : 'Referencia de pago'),
            onChanged: (_) => _draftChanged(),
            validator: (value) =>
                _method != PagoMetodo.efectivo && (value ?? '').trim().isEmpty
                    ? 'Indica la referencia del pago.'
                    : null),
        const SizedBox(height: 10),
        OutlinedButton.icon(
            onPressed: _uncertain
                ? null
                : () async {
                    final date = await showDatePicker(
                        context: context,
                        initialDate: _paidOn,
                        firstDate: DateTime(2000),
                        lastDate: DateUtils.dateOnly(_now));
                    if (date != null && mounted) {
                      setState(() {
                        _paidOn = date;
                        _draftChanged();
                      });
                    }
                  },
            icon: const MaterialLucideIcon(Icons.calendar_today_outlined, size: 18),
            label: Text('Fecha del pago: ${formatEsShortDate(_paidOn)}')),
        const SizedBox(height: 12),
        TextFormField(
            key: const ValueKey('payment-amount'),
            controller: _amount,
            readOnly: _uncertain,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: 'Monto pagado (${_quote.bolivares ? 'Bs' : 'USD'})',
                helperMaxLines: 3,
                helperText:
                    'Indica lo que pagaste. Este dato no cambia el importe del pedido.'),
            onChanged: (_) {
              _draftChanged();
              setState(() {});
            },
            validator: (value) => parseDeclaredPaymentAmount(value ?? '') ==
                    null
                ? 'Ingresa un monto mayor que cero, con hasta dos decimales.'
                : null),
        const SizedBox(height: 12),
        _row('Método de pago', PagoMetodo.labelEs(_method!)),
        if (parseDeclaredPaymentAmount(_amount.text) != null &&
            _quote.payable != null &&
            (parseDeclaredPaymentAmount(_amount.text)! - _quote.payable!)
                    .abs() >
                .009)
          _notice(
              'El monto declarado difiere del importe del pedido. ${OrderVocab.b2b} deberá revisar la diferencia.',
              warning: true),
        ExpansionTile(
            title: const Text('Agregar una nota'),
            tilePadding: EdgeInsets.zero,
            children: [
              TextFormField(
                  key: const ValueKey('payment-note'),
                  controller: _note,
                  readOnly: _uncertain,
                  maxLines: 3,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                      labelText: 'Nota para ${OrderVocab.b2b}'),
                  onChanged: (_) => _draftChanged())
            ]),
        _notice(_method == PagoMetodo.efectivo
            ? 'La foto es opcional. ${OrderVocab.b2b} confirmará cuando reciba el efectivo.'
            : 'Revisa el archivo, la referencia y el monto antes de enviarlos. Adjuntar un archivo no confirma el pago.'),
      ];
  List<Widget> _state() {
    final confirmed = _status == 'Pago confirmado';
    final rejected = _status == 'Comprobante rechazado' && !_submitted;
    final submitted = _submitted || _hasSubmission;
    final declaration = _submitted
        ? {
            'reference': _reference.text,
            'paid_on': formatEsShortDate(_paidOn),
            'amount': parseDeclaredPaymentAmount(_amount.text),
            'currency': _quote.currency,
            'note': _note.text
          }
        : _ref.pagoDeclaracion;
    final status = confirmed
        ? 'Pago confirmado'
        : rejected
            ? 'Comprobante rechazado'
            : submitted
                ? 'Pendiente de revisión'
                : _status;
    return [
      Center(
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: MaterialLucideIcon(
                  confirmed
                      ? Icons.check_circle_outline
                      : rejected
                          ? Icons.error_outline
                          : Icons.upload_file_outlined,
                  size: 68,
                  color: confirmed
                      ? _success
                      : rejected
                          ? _theme.warningFg
                          : _accent))),
      Center(
          child: Text(
              confirmed
                  ? 'Tu pago fue confirmado'
                  : rejected
                      ? 'Revisa tu comprobante'
                      : submitted
                          ? (_method == PagoMetodo.efectivo
                              ? 'Pago en efectivo registrado'
                              : 'Comprobante enviado')
                          : 'Estado del pago',
              style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  color: confirmed ? _success : _theme.textPrimary),
              textAlign: TextAlign.center)),
      const SizedBox(height: 8),
      Center(
          child: Text(
              confirmed
                  ? '${OrderVocab.b2b} confirmó la recepción.'
                  : rejected
                      ? 'Consulta el motivo y corrige los datos.'
                      : '${OrderVocab.b2b} debe verificar que recibió tu pago.',
              textAlign: TextAlign.center)),
      const SizedBox(height: 14),
      Center(
          child: Chip(
              label: Text(status),
              labelStyle: confirmed
                  ? TextStyle(color: _success, fontWeight: FontWeight.w600)
                  : null,
              side: confirmed
                  ? BorderSide(color: _success.withOpacity(.24))
                  : null,
              backgroundColor:
                  confirmed ? _theme.successBg : _theme.warningBg)),
      const SizedBox(height: 12),
      _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_ref.facturaB2bFileName ?? 'Pago a ${OrderVocab.b2b}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        _row('Importe del pedido', _money(_quote.payable)),
        if (declaration['amount'] is num)
          _row(
              'Monto declarado',
              _money((declaration['amount'] as num).toDouble(),
                  currency: declaration['currency'] as String?)),
        if ((declaration['reference'] as String? ?? '').isNotEmpty)
          _row('Referencia', declaration['reference'].toString()),
        if (declaration['paid_on'] != null)
          _row('Fecha del pago', declaration['paid_on'].toString()),
        if (_method != null) _row('Método', PagoMetodo.labelEs(_method!)),
        if ((declaration['note'] as String? ?? '').isNotEmpty)
          _row('Nota', declaration['note'].toString()),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          if (_ref.hasFacturaB2bParaMinorista)
            OutlinedButton.icon(
                onPressed: () => _file(_ref),
                icon: const MaterialLucideIcon(Icons.description_outlined, size: 18),
                label: const Text('Ver factura')),
          if (_ref.hasComprobantePago || _hasSubmission)
            OutlinedButton.icon(
                onPressed: _openReceipt,
                icon: const MaterialLucideIcon(Icons.receipt_long_outlined, size: 18),
                label: const Text('Ver comprobante')),
        ]),
      ])),
      _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _timeline(
            _method == PagoMetodo.efectivo
                ? 'Pago declarado'
                : 'Comprobante registrado',
            submitted,
            _ref.comprobantePagoSubmittedAt == null
                ? null
                : formatEsShortDateTime(_ref.comprobantePagoSubmittedAt),
            connected: true,
            completedConnection: confirmed || rejected),
        _timeline(
            rejected ? 'Revisión rechazada' : 'Revisión de ${OrderVocab.b2b}',
            confirmed || rejected,
            confirmed
                ? '${OrderVocab.b2b} completó la revisión.'
                : rejected
                    ? 'Necesita una corrección.'
                    : 'Pendiente de que ${OrderVocab.b2b} confirme.',
            connected: true,
            completedConnection: confirmed,
            attention: rejected),
        _timeline(
            'Pago confirmado',
            confirmed,
            _ref.pagoAprobadoAt == null
                ? 'Aparecerá cuando ${OrderVocab.b2b} lo confirme.'
                : formatEsShortDateTime(_ref.pagoAprobadoAt)),
      ])),
      if (rejected)
        _notice(
            _ref.pagoComprobanteRechazoNota?.trim().isNotEmpty == true
                ? _ref.pagoComprobanteRechazoNota!
                : '${OrderVocab.b2b} rechazó el comprobante. Corrígelo o consulta por chat.',
            warning: true),
      if (widget.loadLines != null)
        OutlinedButton.icon(
            onPressed: _refreshing ? null : _refresh,
            icon: const MaterialLucideIcon(Icons.refresh),
            label: Text(_refreshing ? 'Actualizando…' : 'Actualizar estado')),
      if (_canEdit)
        TextButton(
            onPressed: _loadFailed || _refreshing
                ? null
                : () {
                    setState(() {
                      _submitted = false;
                      _submissionId = null;
                    });
                    _go(1);
                  },
            child: Text(rejected
                ? 'Corregir comprobante'
                : 'Corregir datos o comprobante')),
      _notice(
          'Enviar el comprobante no confirma el pago. El estado cambia cuando ${OrderVocab.b2b} lo aprueba o rechaza.'),
    ];
  }

  Widget _timeline(String title, bool done, String? subtitle,
          {bool connected = false,
          bool completedConnection = false,
          bool attention = false}) =>
      IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
            width: 22,
            child: Column(children: [
              MaterialLucideIcon(
                  attention
                      ? Icons.error_outline
                      : done
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                  color: attention
                      ? _theme.warningFg
                      : done
                          ? _accent
                          : _theme.textSecondary,
                  size: 22),
              if (connected)
                Expanded(
                    child: Center(
                        child: Container(
                            width: 2,
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            color: completedConnection
                                ? _accent
                                : _theme.border))),
            ])),
        const SizedBox(width: 10),
        Expanded(
            child: Padding(
                padding: EdgeInsets.only(bottom: connected ? 22 : 0),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (subtitle != null)
                        Text(subtitle,
                            style: TextStyle(
                                fontSize: 12,
                                height: 1.35,
                                color: _theme.textSecondary))
                    ])))
      ]));
  Future<void> _back() async {
    if (_sending) return;
    if (_step == 1) {
      _go(0);
      return;
    }
    if (_step == 2 && !_uncertain) {
      _go(1);
      return;
    }
    if ((_proof != null || _uncertain) && !_submitted && _step != 3) {
      final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('¿Salir sin enviar?'),
                  content: Text(_uncertain
                      ? 'La confirmación del envío no llegó. Al volver al pedido podrás consultar si quedó registrado.'
                      : 'El archivo y los datos que preparaste aún no se han enviado.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Seguir revisando')),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Salir'))
                  ]));
      if (leave != true || !mounted) return;
    }
    if (mounted) Navigator.pop(context);
  }

  Widget _primaryCta({
    required VoidCallback? onPressed,
    required bool waitingForInvoice,
    required bool desktop,
    required bool centered,
  }) {
    final button = FilledButton(
      style: FilledButton.styleFrom(
          disabledBackgroundColor: desktop && waitingForInvoice
              ? _theme.warningBg
              : _theme.surfaceSubtle,
          disabledForegroundColor: desktop && waitingForInvoice
              ? _theme.textPrimary
              : _theme.textSecondary,
          side: desktop && waitingForInvoice
              ? BorderSide(color: _theme.warningFg)
              : null,
          minimumSize: Size(48, desktop ? 56 : 48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: EdgeInsets.symmetric(
              horizontal: 16, vertical: desktop ? 12 : 13)),
      onPressed: onPressed,
      child: Text(
          desktop
              ? _primaryLabel.replaceFirst(' · ', '\n')
              : _primaryLabel,
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontWeight: FontWeight.w700, fontSize: 15, height: 1.25)),
    );
    final column = Column(
        crossAxisAlignment:
            centered ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
        children: [
          if (centered)
            ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: SizedBox(width: double.infinity, child: button))
          else
            SizedBox(width: double.infinity, child: button),
          if (_primaryHint case final hint?)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(hint,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: _theme.textSecondary,
                        fontSize: 12,
                        height: 1.35))),
        ]);
    if (!centered) return column;
    return Align(alignment: Alignment.center, child: column);
  }

  @override
  Widget build(BuildContext context) {
    final desktop =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    final title = [
      'Pago y factura',
      'Método de pago',
      'Comprobante de pago',
      'Estado del pago'
    ][_step];
    final busy = _sending || _refreshing || _picking || (_loadFailed && _step < 3);
    final waitingForInvoice = _step == 0 && !_hasSubmission && !_canEdit;
    final VoidCallback? primaryAction = busy
        ? null
        : switch (_step) {
            0 when _canEdit && _quote.methods.isNotEmpty => () => _go(1),
            0 when _hasSubmission => _openReceipt,
            1 when _method != null && _quote.payable != null => () {
                if (_amount.text.isEmpty) {
                  _amount.text = _quote.payable!.toStringAsFixed(2);
                }
                _go(2);
              },
            2 => _send,
            3 => () => Navigator.pop(context),
            _ => null,
          };
    final primaryInContent = desktop && _step != 2;
    final primaryCta = _primaryCta(
      onPressed: primaryAction,
      waitingForInvoice: waitingForInvoice,
      desktop: desktop,
      centered: desktop,
    );
    final body = switch (_step) {
      0 => _invoice(primaryBeforeSummary: desktop ? primaryCta : null),
      1 => _methods(),
      2 => _receipt(),
      _ => _state()
    };
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          backgroundColor: _theme.background,
          appBar: desktop
              ? desktopWorkflowAppBar(context, title, onBack: _back)
              : AppBar(
                  backgroundColor: _blue,
                  foregroundColor: Colors.white,
                  surfaceTintColor: Colors.transparent,
                  toolbarHeight:
                      MediaQuery.textScalerOf(context).scale(18) > 23 ? 96 : 72,
                  shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(bottom: Radius.circular(24))),
                  leading: BackButton(onPressed: _sending ? null : _back),
                  title: B2bHeaderTitle(
                    title: Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700)),
                  )),
          body: SafeArea(
              top: false,
              child: DesktopWorkflow(
                useSidePanel: false,
                body: RefreshIndicator(
                    onRefresh: _refresh,
                    child: SingleChildScrollView(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        child: AbsorbPointer(
                            absorbing: _sending || _refreshing,
                            child: Form(
                                key: _form,
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (_error != null)
                                        _notice(_error!, warning: true),
                                      if (_loadFailed)
                                        TextButton.icon(
                                            onPressed:
                                                _refreshing ? null : _refresh,
                                            icon: const MaterialLucideIcon(
                                                Icons.refresh),
                                            label: const Text(
                                                'Reintentar actualización')),
                                      _supplier(),
                                      ...body,
                                      if (primaryInContent && _step != 0) ...[
                                        const SizedBox(height: 16),
                                        primaryCta,
                                      ],
                                      if (widget.onMessage != null) ...[
                                        TextButton.icon(
                                            onPressed: widget.onMessage,
                                            icon: const MaterialLucideIcon(
                                                Icons.chat_bubble_outline,
                                                size: 20),
                                            label: const Text(
                                                OrderVocab.aliadoConsultarB2b)),
                                        const SizedBox(height: 20),
                                      ],
                                    ]))))),
                actions: primaryInContent
                    ? const SizedBox.shrink()
                    : Container(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        decoration: BoxDecoration(
                            color: _theme.surfaceCard,
                            border: Border(
                                top: BorderSide(color: _theme.borderSubtle))),
                        child: primaryCta,
                      ),
              )),
        ));
  }
}

class _PaymentReceiptView extends StatefulWidget {
  const _PaymentReceiptView({
    required this.line,
    required this.method,
    required this.amount,
    required this.reference,
    required this.paidOn,
    required this.status,
    required this.fullscreen,
    required this.headerColor,
  });

  final TransactionRequestModel line;
  final String? method;
  final String amount;
  final String reference;
  final String paidOn;
  final String status;
  final bool fullscreen;
  final Color headerColor;

  @override
  State<_PaymentReceiptView> createState() => _PaymentReceiptViewState();
}

class _PaymentReceiptViewState extends State<_PaymentReceiptView> {
  String? _url;
  Object? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final path = widget.line.comprobantePagoStoragePath?.trim();
    if (path != null && path.isNotEmpty) {
      _loading = true;
      _load(path);
    }
  }

  Future<void> _load(String path) async {
    try {
      final url = await SupabaseService.createSignedUrlForComprobantePago(path);
      if (!mounted) return;
      setState(() {
        _url = url;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  bool _image(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif');
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final confirmed = widget.status == 'Pago confirmado';
    final name = (widget.line.comprobantePagoFileName ?? '').trim();
    final fileName = name.isEmpty ? 'Comprobante' : name;
    final body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.fullscreen)
            Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
                child: Row(children: [
                  Expanded(
                      child: Text('Comprobante de pago',
                          style: TextStyle(
                              color: theme.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800))),
                  IconButton(
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: MaterialLucideIcon(Icons.close, color: theme.textPrimary)),
                ])),
          if (!widget.fullscreen) const Divider(height: 1),
          Expanded(
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  children: [
                Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                            color: confirmed
                                ? theme.successBg
                                : theme.warningBg,
                            borderRadius: BorderRadius.circular(20)),
                        child: Text(widget.status,
                            style: TextStyle(
                                color: confirmed
                                    ? theme.successFg
                                    : theme.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 12)))),
                const SizedBox(height: 12),
                if (widget.method != null)
                  _meta(theme, 'Método', PagoMetodo.labelEs(widget.method!)),
                _meta(theme, 'Monto', widget.amount),
                if (widget.reference.isNotEmpty)
                  _meta(theme, 'Referencia', widget.reference),
                if (widget.paidOn.isNotEmpty)
                  _meta(theme, 'Fecha del pago', widget.paidOn),
                const SizedBox(height: 12),
                _preview(theme, fileName),
              ])),
        ]);
    if (!widget.fullscreen) return body;
    return Scaffold(
        backgroundColor: theme.surfaceCard,
        appBar: AppBar(
            backgroundColor: widget.headerColor,
            foregroundColor: B2BBrandHero.foreground,
            surfaceTintColor: Colors.transparent,
            shape: const RoundedRectangleBorder(
                borderRadius:
                    BorderRadius.vertical(bottom: Radius.circular(24))),
            title: Text('Comprobante de pago',
                style: TextStyle(
                    color: B2BBrandHero.foreground,
                    fontWeight: FontWeight.w700))),
        body: SafeArea(top: false, child: body));
  }

  Widget _meta(B2BThemeExtension theme, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
            width: 120,
            child: Text(label,
                style: TextStyle(color: theme.textSecondary, fontSize: 13))),
        Expanded(
            child: Text(value,
                style: TextStyle(
                    color: theme.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 14))),
      ]));

  Widget _preview(B2BThemeExtension theme, String fileName) {
    if (widget.line.comprobantePagoStoragePath?.trim().isNotEmpty != true) {
      return Text(
          'Este pago no incluye un archivo. Conserva el método, el monto y la referencia.',
          style: TextStyle(color: theme.textSecondary, height: 1.4));
    }
    if (_loading) {
      return const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator()));
    }
    if (_error != null || _url == null) {
      return Text('No pudimos abrir el archivo. Reintenta desde el pedido.',
          style: TextStyle(color: theme.warningFg, height: 1.4));
    }
    final url = _url!;
    final frame = _image(fileName)
        ? null
        : buildStoredFileFrame(url);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(fileName,
          style: TextStyle(
              color: theme.textPrimary, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: DecoratedBox(
              decoration: BoxDecoration(
                  color: theme.surfaceSubtle,
                  border: Border.all(color: theme.borderSubtle)),
              child: SizedBox(
                  height: 280,
                  child: frame ??
                      (_image(fileName)
                          ? Image.network(url,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Center(
                                  child: Text('No se pudo mostrar la imagen.',
                                      style: TextStyle(
                                          color: theme.textSecondary))))
                          : Center(
                              child: Text(fileName,
                                  style: TextStyle(
                                      color: theme.textSecondary))))))),
    ]);
  }
}
