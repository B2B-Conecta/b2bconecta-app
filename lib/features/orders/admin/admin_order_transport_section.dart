import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/layout/glass_dropdown_form_field.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/logistics/carrier_decision.dart';
import 'package:motolink_pro_app/features/logistics/carrier_flete_pago_modo.dart';
import 'package:motolink_pro_app/features/logistics/importer_carrier_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

/// Administración: asigna transporte / registra despacho hacia la tienda.
class AdminOrderTransportSection extends StatefulWidget {
  const AdminOrderTransportSection({
    super.key,
    required this.lines,
    this.onDone,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onDone;

  @override
  State<AdminOrderTransportSection> createState() =>
      _AdminOrderTransportSectionState();
}

class _AdminOrderTransportSectionState
    extends State<AdminOrderTransportSection> {
  bool _loading = true;
  bool _busy = false;
  List<ImporterCarrierModel> _carriers = [];
  String? _error;
  String? _carrierId;
  String? _driverId;
  String? _fleteModo;
  final _notaCtrl = TextEditingController();

  TransactionRequestModel? get _anchor =>
      widget.lines.isEmpty ? null : widget.lines.first;

  bool get _canAssign {
    final st = _anchor?.status;
    return st == TransactionRequestStatus.pendiente ||
        st == TransactionRequestStatus.aprobadoAdmin ||
        st == TransactionRequestStatus.enPreparacion ||
        st == TransactionRequestStatus.pedidoListo;
  }

  bool get _hasCarrierAssigned {
    final a = _anchor;
    if (a == null) return false;
    if (a.carrierDecision != CarrierDecision.selected) return false;
    final name = a.carrierDisplayCompanyName?.trim();
    return name != null && name.isNotEmpty;
  }

  bool get _hasSkippedDispatch =>
      _anchor?.carrierDecision == CarrierDecision.skipped;

  @override
  void initState() {
    super.initState();
    _syncNota();
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminOrderTransportSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lines.map((e) => e.id).join() !=
        widget.lines.map((e) => e.id).join()) {
      _syncNota();
      _load();
    }
  }

  void _syncNota() {
    _notaCtrl.text = _anchor?.transporteAsignacionNota?.trim() ?? '';
  }

  @override
  void dispose() {
    _notaCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final anchor = _anchor;
    if (anchor == null || anchor.customerPickup || !_canAssign) {
      if (mounted) {
        setState(() {
          _loading = false;
          _carriers = [];
          _error = null;
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows =
          await SupabaseService.adminListImporterCarriersForPedido(anchor.id);
      if (!mounted) return;
      setState(() {
        _carriers = rows;
        _carrierId = anchor.importerCarrierId ??
            (rows.isNotEmpty ? rows.first.id : null);
        _driverId = anchor.importerCarrierDriverId;
        _fleteModo = anchor.carrierFletePagoModoSnapshot ??
            (rows.isNotEmpty
                ? rows.first.fletePagoModo
                : CarrierFletePagoModo.incluidoFactura);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
        _carriers = [];
      });
    }
  }

  ImporterCarrierModel? get _selectedCarrier {
    final id = _carrierId;
    if (id == null) return null;
    for (final c in _carriers) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<void> _assignCarrier() async {
    final anchor = _anchor;
    final carrierId = _carrierId;
    if (anchor == null || carrierId == null) return;
    setState(() => _busy = true);
    try {
      await SupabaseService.adminSelectCarrierForPedido(
        requestId: anchor.id,
        carrierId: carrierId,
        driverId: _driverId,
        fletePagoModo: _fleteModo,
        nota: _notaCtrl.text.trim().isEmpty ? null : _notaCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transporte asignado.')),
      );
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendly(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _registerOwnDispatch() async {
    final anchor = _anchor;
    if (anchor == null) return;
    setState(() => _busy = true);
    try {
      await SupabaseService.adminSkipCarrierForPedido(
        requestId: anchor.id,
        nota: _notaCtrl.text.trim().isEmpty ? null : _notaCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Despacho registrado (sin catálogo).')),
      );
      widget.onDone?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendly(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendly(Object e) {
    final s = e.toString();
    final m = RegExp(r'Exception:\s*(.+)').firstMatch(s);
    if (m != null) return m.group(1)!.trim();
    return 'No se pudo asignar el transporte.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final anchor = _anchor;
    if (anchor == null) return const SizedBox.shrink();
    if (anchor.customerPickup) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.surfaceSubtle,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: Text(
          'Retiro en punto acordado · no requiere asignación de transporte.',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.35,
            color: theme.textSecondary,
          ),
        ),
      );
    }

    final decision = anchor.carrierDecision;
    final name = anchor.carrierDisplayCompanyName?.trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Transporte hacia la tienda',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Asigne el envío desde pendiente, durante preparación o cuando esté listo. '
            'Guardar la asignación no cambia el estado logístico del pedido.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _hasCarrierAssigned
                ? 'Asignado: $name'
                : _hasSkippedDispatch
                    ? 'Despacho propio / coordinación sin transportista de catálogo'
                    : 'Pendiente de asignación',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: _hasCarrierAssigned || _hasSkippedDispatch
                  ? theme.successFg
                  : theme.brand,
            ),
          ),
          if (anchor.transporteAsignacionNota?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 4),
            Text(
              anchor.transporteAsignacionNota!.trim(),
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: theme.textSecondary,
              ),
            ),
          ],
          if (!_canAssign) ...[
            const SizedBox(height: 8),
            Text(
              decision == CarrierDecision.selected ||
                      decision == CarrierDecision.skipped
                  ? 'El despacho ya no es editable en este estado.'
                  : 'La asignación se edita mientras el pedido esté pendiente, en preparación o listo para despacho.',
              style: TextStyle(fontSize: 11.5, color: theme.textMuted),
            ),
          ] else ...[
            const SizedBox(height: 10),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else if (_error != null)
              Text(
                _error!,
                style: TextStyle(fontSize: 12, color: theme.brand),
              )
            else ...[
              if (_carriers.isNotEmpty) ...[
                GlassDropdownFormField<String>(
                  value: _carriers.any((c) => c.id == _carrierId)
                      ? _carrierId
                      : null,
                  decoration: InputDecoration(
                    labelText: 'Transportista',
                    filled: true,
                    fillColor: theme.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  items: [
                    for (final c in _carriers)
                      DropdownMenuItem(
                        value: c.id,
                        child: Text(
                          c.coversDestination
                              ? c.companyName
                              : '${c.companyName} (fuera de cobertura)',
                        ),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) => setState(() {
                            _carrierId = v;
                            _driverId = null;
                            final c = _selectedCarrier;
                            _fleteModo = c?.fletePagoModo ??
                                CarrierFletePagoModo.incluidoFactura;
                          }),
                ),
                if (_selectedCarrier != null &&
                    _selectedCarrier!.drivers.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  GlassDropdownFormField<String>(
                    value: _selectedCarrier!.drivers
                            .any((d) => d.id == _driverId)
                        ? _driverId
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Conductor (opcional)',
                      filled: true,
                      fillColor: theme.inputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    items: [
                      for (final d in _selectedCarrier!.drivers)
                        DropdownMenuItem(
                          value: d.id,
                          child: Text(d.driverName),
                        ),
                    ],
                    onChanged:
                        _busy ? null : (v) => setState(() => _driverId = v),
                  ),
                ],
                const SizedBox(height: 8),
                GlassDropdownFormField<String>(
                  value: _fleteModo,
                  decoration: InputDecoration(
                    labelText: 'Modo de flete',
                    filled: true,
                    fillColor: theme.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: CarrierFletePagoModo.incluidoFactura,
                      child: Text('Incluido en factura'),
                    ),
                    DropdownMenuItem(
                      value: CarrierFletePagoModo.pagoSeparado,
                      child: Text('Pago separado'),
                    ),
                  ],
                  onChanged:
                      _busy ? null : (v) => setState(() => _fleteModo = v),
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: _notaCtrl,
                enabled: !_busy,
                maxLines: 2,
                style: TextStyle(color: theme.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Nota de despacho / guía',
                  hintText: 'Ej. Guía, empresa propia, ventana de entrega…',
                  filled: true,
                  fillColor: theme.inputFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (_carriers.isNotEmpty)
                FilledButton.icon(
                  onPressed: _busy || _carrierId == null ? null : _assignCarrier,
                  icon: const MaterialLucideIcon(
                    Icons.local_shipping_outlined,
                    size: 18,
                  ),
                  label: Text(
                    _hasCarrierAssigned
                        ? 'Cambiar transportista'
                        : 'Asignar transportista',
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.brand,
                    foregroundColor: theme.surfaceCard,
                  ),
                ),
              if (_carriers.isNotEmpty) const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _registerOwnDispatch,
                icon: const MaterialLucideIcon(Icons.inventory_2_outlined, size: 18),
                label: Text(
                  _carriers.isEmpty
                      ? 'Registrar despacho B2B / coordinación'
                      : _hasSkippedDispatch
                          ? 'Actualizar despacho sin catálogo'
                          : 'Registrar despacho sin catálogo',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textPrimary,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
