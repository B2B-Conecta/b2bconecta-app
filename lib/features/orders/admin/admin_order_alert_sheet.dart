import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/notifications/push_lock_screen_copy.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';

import 'admin_order_alert_service.dart';

const adminOrderAlertReasons = <(String, String)>[
  ('pago', 'Pago'),
  ('retiro', 'Retiro'),
  ('documentacion', 'Documentación'),
  ('disponibilidad', 'Disponibilidad'),
  ('seguimiento', 'Seguimiento'),
];

Future<void> showAdminOrderAlert({
  required BuildContext context,
  required String orderId,
  AdminOrderAlertService service = const AdminOrderAlertService(),
}) {
  final desktop = MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
  final sheet = AdminOrderAlertSheet(orderId: orderId, service: service);
  if (desktop) {
    return showDialog<void>(
      context: context,
      builder: (context) {
        final theme = B2BThemeExtension.of(context);
        return Dialog(
          backgroundColor: theme.dialogSurface,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: theme.borderSubtle),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
            child: sheet,
          ),
        );
      },
    );
  }
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (context) {
        final theme = B2BThemeExtension.of(context);
        return Scaffold(
          backgroundColor: theme.dialogSurface,
          resizeToAvoidBottomInset: true,
          appBar: AppBar(
            backgroundColor: theme.dialogSurface,
            foregroundColor: theme.textPrimary,
            elevation: 0,
            title: Text(
              'Enviar alerta',
              style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700),
            ),
          ),
          body: sheet,
        );
      },
    ),
  );
}

class AdminOrderAlertSheet extends StatefulWidget {
  const AdminOrderAlertSheet({
    super.key,
    required this.orderId,
    this.service = const AdminOrderAlertService(),
    this.initialHistory = const [],
    this.initialSwitches,
    this.loadRemote = true,
  });

  final String orderId;
  final AdminOrderAlertService service;
  final List<AdminOrderAlertResult> initialHistory;
  final AdminOrderAlertSwitches? initialSwitches;
  final bool loadRemote;

  @override
  State<AdminOrderAlertSheet> createState() => AdminOrderAlertSheetState();
}

class AdminOrderAlertSheetState extends State<AdminOrderAlertSheet> {
  final _body = TextEditingController();
  String _audience = 'ambos';
  String _reason = 'seguimiento';
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _idempotency;
  AdminOrderAlertSwitches _switches = const AdminOrderAlertSwitches(
    manual: false,
    reminders: false,
  );
  List<AdminOrderAlertResult> _history = const [];
  List<AdminOrderAlertRecipient> _lastRecipients = const [];

  @override
  void initState() {
    super.initState();
    _history = widget.initialHistory;
    if (widget.initialSwitches != null) {
      _switches = widget.initialSwitches!;
      _loading = false;
    }
    _body.addListener(() {
      if (mounted) setState(() {});
    });
    if (widget.loadRemote && widget.initialSwitches == null) {
      _reload();
    }
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final switches = await widget.service.switches();
      final history = await widget.service.history(widget.orderId);
      if (!mounted) return;
      setState(() {
        _switches = switches;
        _history = history;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'No se pudo cargar el historial de alertas.';
      });
    }
  }

  Future<void> _toggle(String mechanism, bool enabled) async {
    final previous = _switches;
    setState(() {
      _switches = AdminOrderAlertSwitches(
        manual: mechanism == 'manual_order_alerts' ? enabled : previous.manual,
        reminders: mechanism == 'message_reminders' ? enabled : previous.reminders,
      );
    });
    try {
      await widget.service.setMechanism(mechanism, enabled);
    } catch (_) {
      if (!mounted) return;
      setState(() => _switches = previous);
    }
  }

  Future<void> send() async {
    final text = _body.text.trim();
    if (_sending || !_switches.manual || text.isEmpty) return;
    _sending = true;
    _idempotency ??= const Uuid().v4();
    setState(() => _error = null);
    try {
      final result = await widget.service.send(
        orderId: widget.orderId,
        audience: _audience,
        reason: _reason,
        body: text,
        idempotencyKey: _idempotency!,
      );
      if (!mounted) return;
      setState(() {
        _lastRecipients = result.recipients;
        _sending = false;
        _idempotency = null;
      });
      if (widget.loadRemote) await _reload();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'No se envió la alerta. Revisa que el pedido siga activo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final text = _body.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              Text(
                'Cada mecanismo se activa por separado.',
                style: TextStyle(color: theme.textSecondary, fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Alertas manuales', style: TextStyle(color: theme.textPrimary)),
                subtitle: Text(
                  'Enviar alerta desde el pedido.',
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                value: _switches.manual,
                activeTrackColor: theme.brand.withOpacity(0.45),
                onChanged: _loading ? null : (value) => _toggle('manual_order_alerts', value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Recordatorios de mensajes', style: TextStyle(color: theme.textPrimary)),
                subtitle: Text(
                  'Franjas de 10:30 y 18:30, 72 horas después del primer push aceptado.',
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                value: _switches.reminders,
                activeTrackColor: theme.brand.withOpacity(0.45),
                onChanged: _loading ? null : (value) => _toggle('message_reminders', value),
              ),
              const SizedBox(height: 8),
              Text('Destinatarios', style: TextStyle(color: theme.textSecondary, fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final item in const [('minorista', 'Minorista'), ('mayorista', 'Mayorista'), ('ambos', 'Ambos')])
                    ChoiceChip(
                      label: Text(item.$2),
                      selected: _audience == item.$1,
                      selectedColor: theme.brandContainer,
                      labelStyle: TextStyle(
                        color: _audience == item.$1 ? theme.textPrimary : theme.textSecondary,
                      ),
                      onSelected: (_) => setState(() => _audience = item.$1),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _reason,
                decoration: InputDecoration(
                  labelText: 'Motivo',
                  filled: true,
                  fillColor: theme.inputFill,
                ),
                items: [
                  for (final reason in adminOrderAlertReasons)
                    DropdownMenuItem(value: reason.$1, child: Text(reason.$2)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _reason = value);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _body,
                maxLength: 240,
                minLines: 3,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  labelText: 'Texto del aviso',
                  filled: true,
                  fillColor: theme.inputFill,
                ),
              ),
              const SizedBox(height: 8),
              _Preview(text: text, theme: theme),
              if (_lastRecipients.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Resultado por destinatario', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700)),
                for (final recipient in _lastRecipients)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${_partyLabel(recipient.party)}: ${recipient.outcomeLabel}',
                      style: TextStyle(color: theme.textSecondary, fontSize: 13),
                    ),
                  ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: theme.warningFg, fontSize: 13)),
              ],
              const SizedBox(height: 16),
              Text('Historial', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              if (_loading)
                const LinearProgressIndicator()
              else if (_history.isEmpty)
                Text('Todavía no hay alertas en este pedido.', style: TextStyle(color: theme.textSecondary, fontSize: 13))
              else
                for (final item in _history)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      '${_when(item.createdAt)} · ${_reasonLabel(item.reason)} · ${_partyLabel(item.audience ?? '')}\n${item.body ?? ''}',
                      style: TextStyle(color: theme.textSecondary, fontSize: 13, height: 1.35),
                    ),
                  ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: FilledButton(
            onPressed: _switches.manual && text.isNotEmpty && !_sending ? send : null,
            style: FilledButton.styleFrom(
              backgroundColor: theme.brand,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size(48, 48),
            ),
            child: Text(_sending ? 'Enviando…' : 'Enviar alerta'),
          ),
        ),
      ],
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.text, required this.theme});

  final String text;
  final B2BThemeExtension theme;

  @override
  Widget build(BuildContext context) {
    final notice = text.isEmpty ? 'El texto aparecerá aquí.' : text;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Vista previa', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text('Centro de notificaciones', style: TextStyle(color: theme.textSecondary, fontSize: 12, fontWeight: FontWeight.w600)),
            Text('Aviso de Administración', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600)),
            Text(notice, style: TextStyle(color: theme.textSecondary, fontSize: 13)),
            const SizedBox(height: 8),
            Text('Pantalla bloqueada', style: TextStyle(color: theme.textSecondary, fontSize: 12, fontWeight: FontWeight.w600)),
            Text(PushLockScreenCopy.brand, style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600)),
            Text(PushLockScreenCopy.orderAlert, style: TextStyle(color: theme.textSecondary, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

String _partyLabel(String value) => switch (value) {
      'minorista' => 'Minorista',
      'mayorista' => 'Mayorista',
      'ambos' => 'Ambos',
      _ => value,
    };

String _reasonLabel(String? value) {
  for (final reason in adminOrderAlertReasons) {
    if (reason.$1 == value) return reason.$2;
  }
  return value ?? '';
}

String _when(DateTime? value) {
  if (value == null) return '';
  return formatEsShortDateTime(value);
}
