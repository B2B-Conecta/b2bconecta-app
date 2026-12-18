import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_milestone.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_status.dart';

/// Incidencias Admin: entrega fallida o entrega sin cobro (hasta conciliar).
class AdminOrderIncidentsSection extends StatefulWidget {
  const AdminOrderIncidentsSection({
    super.key,
    required this.lines,
    this.onDone,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onDone;

  @override
  State<AdminOrderIncidentsSection> createState() =>
      _AdminOrderIncidentsSectionState();
}

class _AdminOrderIncidentsSectionState
    extends State<AdminOrderIncidentsSection> {
  bool _loading = true;
  bool _busy = false;
  List<Map<String, dynamic>> _incidents = [];
  final _fallidaNotaCtrl = TextEditingController();
  final _resolveNotaCtrl = TextEditingController();

  TransactionRequestModel? get _anchor =>
      widget.lines.isEmpty ? null : widget.lines.first;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminOrderIncidentsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lines.map((e) => e.id).join() !=
        widget.lines.map((e) => e.id).join()) {
      _load();
    }
  }

  @override
  void dispose() {
    _fallidaNotaCtrl.dispose();
    _resolveNotaCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final anchor = _anchor;
    if (anchor == null) {
      setState(() {
        _loading = false;
        _incidents = [];
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final rows = await SupabaseService.adminListOrderIncidents(
        requestId: anchor.id,
        onlyOpen: false,
      );
      if (!mounted) return;
      setState(() {
        _incidents = rows;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _incidents = [];
        _loading = false;
      });
    }
  }

  Future<void> _registrarFallida() async {
    final anchor = _anchor;
    if (anchor == null) return;
    setState(() => _busy = true);
    try {
      await SupabaseService.adminRegistraEntregaFallida(
        requestId: anchor.id,
        nota: _fallidaNotaCtrl.text.trim().isEmpty
            ? null
            : _fallidaNotaCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Entrega fallida registrada · incidencia abierta.'),
        ),
      );
      _fallidaNotaCtrl.clear();
      await _load();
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

  Future<void> _resolver(String incidentId) async {
    setState(() => _busy = true);
    try {
      await SupabaseService.adminResuelveOrderIncident(
        incidentId: incidentId,
        nota: _resolveNotaCtrl.text.trim().isEmpty
            ? null
            : _resolveNotaCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Incidencia resuelta.')),
      );
      _resolveNotaCtrl.clear();
      await _load();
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
    return 'No se pudo actualizar la incidencia.';
  }

  bool get _puedeRegistrarFallida {
    final st = _anchor?.status;
    return st == TransactionRequestStatus.enTransito ||
        st == TransactionRequestStatus.enviado ||
        st == TransactionRequestStatus.pedidoListo;
  }

  /// Una tarjeta por operación (kind + grupo/proveedor + estado).
  /// Conserva el registro más antiguo de cada grupo (historial duplicado).
  List<Map<String, dynamic>> _dedupeByOperation(
    List<Map<String, dynamic>> rows,
  ) {
    final byKey = <String, Map<String, dynamic>>{};
    for (final row in rows) {
      final kind = row['kind']?.toString() ?? '';
      final status = row['status']?.toString() ?? '';
      final group = row['checkout_group_id']?.toString() ?? '';
      final importer = row['importador_id']?.toString() ?? '';
      final key = '$kind|$status|$group|$importer';
      final prev = byKey[key];
      if (prev == null) {
        byKey[key] = row;
        continue;
      }
      final prevAt = DateTime.tryParse(prev['opened_at']?.toString() ?? '');
      final nextAt = DateTime.tryParse(row['opened_at']?.toString() ?? '');
      if (prevAt == null ||
          (nextAt != null && nextAt.isBefore(prevAt))) {
        byKey[key] = row;
      }
    }
    final out = byKey.values.toList(growable: false);
    out.sort((a, b) {
      final aAt = DateTime.tryParse(a['opened_at']?.toString() ?? '');
      final bAt = DateTime.tryParse(b['opened_at']?.toString() ?? '');
      if (aAt == null && bAt == null) return 0;
      if (aAt == null) return 1;
      if (bAt == null) return -1;
      return bAt.compareTo(aAt);
    });
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final anchor = _anchor;
    if (anchor == null) return const SizedBox.shrink();

    final unique = _dedupeByOperation(_incidents);
    final open = unique
        .where((e) => (e['status']?.toString() ?? '') == 'abierta')
        .toList();
    final closed = unique
        .where((e) => (e['status']?.toString() ?? '') != 'abierta')
        .toList();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: open.isNotEmpty
              ? theme.brand.withOpacity(0.45)
              : theme.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Incidencias de Administración',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.textPrimary,
                  ),
                ),
              ),
              if (open.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: theme.brandContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${open.length} abierta${open.length == 1 ? '' : 's'}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: theme.brand,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Entrega fallida o entrega sin cobro confirmado. '
            'Solo visible y gestionable por Administración.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          if (_loading) ...[
            const SizedBox(height: 12),
            const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ] else ...[
            if (open.isEmpty && closed.isEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Sin incidencias registradas.',
                style: TextStyle(fontSize: 12, color: theme.textMuted),
              ),
            ],
            for (final row in open) ...[
              const SizedBox(height: 10),
              _IncidentCard(
                theme: theme,
                row: row,
                open: true,
                busy: _busy,
                onResolve: () => _resolver(row['id']?.toString() ?? ''),
              ),
            ],
            if (open.isNotEmpty) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _resolveNotaCtrl,
                enabled: !_busy,
                maxLines: 2,
                style: TextStyle(color: theme.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Nota al resolver (opcional)',
                  filled: true,
                  fillColor: theme.inputFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
            if (closed.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Historientes',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: theme.textMuted,
                ),
              ),
              for (final row in closed.take(3)) ...[
                const SizedBox(height: 6),
                _IncidentCard(
                  theme: theme,
                  row: row,
                  open: false,
                  busy: _busy,
                ),
              ],
            ],
          ],
          if (_puedeRegistrarFallida) ...[
            const SizedBox(height: 14),
            Text(
              'Registrar entrega fallida',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: theme.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'No confirma recepción ni cobros. Abre incidencia hasta conciliar.',
              style: TextStyle(
                fontSize: 11.5,
                color: theme.textSecondary,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _fallidaNotaCtrl,
              enabled: !_busy,
              maxLines: 2,
              style: TextStyle(color: theme.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Motivo / detalle',
                hintText: 'Ej. Destinatario ausente, dirección incorrecta…',
                filled: true,
                fillColor: theme.inputFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _registrarFallida,
              icon: const MaterialLucideIcon(
                Icons.report_gmailerrorred_outlined,
                size: 18,
              ),
              label: const Text('Abrir incidencia · entrega fallida'),
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.brand,
                side: BorderSide(color: theme.brand.withOpacity(0.4)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _IncidentCard extends StatelessWidget {
  const _IncidentCard({
    required this.theme,
    required this.row,
    required this.open,
    required this.busy,
    this.onResolve,
  });

  final B2BThemeExtension theme;
  final Map<String, dynamic> row;
  final bool open;
  final bool busy;
  final VoidCallback? onResolve;

  /// Cuerpo legible: en resueltas evita presentar el cobro como pendiente actual.
  static String _displayBody(String raw, {required bool open}) {
    final body = raw.trim();
    if (body.isEmpty || open) return body;
    var text = body;
    text = text.replaceAllMapped(
      RegExp(r'cobro contra entrega pendiente\.?', caseSensitive: false),
      (_) =>
          'el cobro contra entrega estaba pendiente al abrir la incidencia',
    );
    text = text.replaceAllMapped(
      RegExp(
        r'cobro al minorista aún no confirmado\.?',
        caseSensitive: false,
      ),
      (_) =>
          'el cobro al minorista aún no estaba confirmado al abrir la incidencia',
    );
    if (text == body &&
        body.toLowerCase().contains('pendiente') &&
        !body.toLowerCase().contains('estaba pendiente')) {
      return 'Histórico: $body';
    }
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final kind = row['kind']?.toString();
    final body = _displayBody(row['body']?.toString() ?? '', open: open);
    final openedAt = DateTime.tryParse(row['opened_at']?.toString() ?? '');
    final resolvedAt = DateTime.tryParse(row['resolved_at']?.toString() ?? '');
    final resolutionNota = row['resolution_nota']?.toString().trim() ?? '';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MaterialLucideIcon(
                open ? Icons.warning_amber_rounded : Icons.check_circle_outline,
                size: 16,
                color: open ? theme.brand : theme.successFg,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  OrderAdminIncidentKind.labelEs(kind),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: theme.textPrimary,
                  ),
                ),
              ),
              Text(
                open
                    ? (openedAt != null
                        ? 'Abierta ${formatEsShortDateTime12h(openedAt)}'
                        : 'Abierta')
                    : (resolvedAt != null
                        ? 'Resuelta ${formatEsShortDateTime12h(resolvedAt)}'
                        : 'Resuelta'),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: open ? theme.textMuted : theme.successFg,
                ),
              ),
              if (open && onResolve != null)
                TextButton(
                  onPressed: busy ? null : onResolve,
                  child: const Text('Resolver'),
                ),
            ],
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              body,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: theme.textSecondary,
              ),
            ),
          ],
          if (!open && resolutionNota.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Resolución: $resolutionNota',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.3,
                color: theme.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
