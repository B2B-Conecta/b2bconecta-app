import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/admin_glass_menu.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/notifications/push_lock_screen_copy.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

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
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: theme.borderSubtle),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                  child: Row(
                    children: [
                      const Expanded(child: AdminMobileTitle('Enviar alerta')),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        tooltip: 'Cerrar',
                        icon: const LucideIcon(LucideGlyph.close, size: 20),
                      ),
                    ],
                  ),
                ),
                Flexible(child: sheet),
              ],
            ),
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
          backgroundColor: theme.background,
          resizeToAvoidBottomInset: true,
          appBar: adminMobilePageAppBar(context, 'Enviar alerta'),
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
        reminders:
            mechanism == 'message_reminders' ? enabled : previous.reminders,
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
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              const AdminMobileTitle('Configuración de alertas', fontSize: 16),
              const SizedBox(height: 8),
              AdminMobileGroup(children: [
                _AlertSwitch(
                  title: 'Alertas manuales',
                  description: 'Permite enviar avisos desde los pedidos.',
                  icon: LucideGlyph.bell,
                  value: _switches.manual,
                  onChanged: _loading
                      ? null
                      : (value) => _toggle('manual_order_alerts', value),
                ),
                _AlertSwitch(
                  title: 'Recordatorios de mensajes',
                  description:
                      'Franjas de 10:30 y 18:30, 72 horas después del primer push aceptado.',
                  icon: LucideGlyph.clock,
                  value: _switches.reminders,
                  onChanged: _loading
                      ? null
                      : (value) => _toggle('message_reminders', value),
                ),
              ]),
              const SizedBox(height: 16),
              const AdminMobileTitle('Redactar aviso', fontSize: 16),
              const SizedBox(height: 8),
              AdminMobileGroup(children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Destinatarios',
                          style: TextStyle(
                              color: theme.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      AdminMobileChips<String>(
                        options: const {
                          'minorista': 'Minorista',
                          'mayorista': 'Mayorista',
                          'ambos': 'Ambos',
                        },
                        value: _audience,
                        onChanged: (value) => setState(() => _audience = value),
                      ),
                      const SizedBox(height: 14),
                      AdminGlassSelect<String>(
                        value: _reason,
                        decoration: _alertField(theme, 'Motivo'),
                        items: [
                          for (final reason in adminOrderAlertReasons)
                            DropdownMenuItem(
                                value: reason.$1, child: Text(reason.$2)),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => _reason = value);
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _body,
                        maxLength: 240,
                        minLines: 2,
                        maxLines: 5,
                        textInputAction: TextInputAction.newline,
                        decoration: _alertField(theme, 'Texto del aviso'),
                      ),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 14),
              _Preview(text: text),
              if (_lastRecipients.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Resultado por destinatario',
                    style: TextStyle(
                        color: theme.textPrimary, fontWeight: FontWeight.w700)),
                for (final recipient in _lastRecipients)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${_partyLabel(recipient.party)}: ${recipient.outcomeLabel}',
                      style:
                          TextStyle(color: theme.textSecondary, fontSize: 13),
                    ),
                  ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!,
                    style: TextStyle(color: theme.warningFg, fontSize: 13)),
              ],
              const SizedBox(height: 16),
              const AdminMobileTitle('Historial', fontSize: 16),
              const SizedBox(height: 8),
              if (_loading)
                const LinearProgressIndicator()
              else
                AdminMobileGroup(children: [
                  if (_history.isEmpty)
                    _AlertDetail(
                      icon: LucideGlyph.clock,
                      title: 'Todavía no hay alertas en este pedido.',
                    )
                  else
                    for (final item in _history)
                      _AlertDetail(
                        icon: LucideGlyph.bell,
                        label: _when(item.createdAt),
                        title:
                            '${_reasonLabel(item.reason)} · ${_partyLabel(item.audience ?? '')}',
                        description: item.body,
                      ),
                ]),
            ],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: theme.surfaceCard,
            border: Border(top: BorderSide(color: theme.borderSubtle)),
          ),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: FilledButton.icon(
              onPressed: _switches.manual && text.isNotEmpty && !_sending
                  ? send
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryAction,
                foregroundColor: Colors.white,
                minimumSize: const Size(48, 46),
              ),
              icon: const LucideIcon(LucideGlyph.send, size: 18),
              label: Text(_sending ? 'Enviando…' : 'Enviar alerta'),
            ),
          ),
        ),
      ],
    );
  }
}

InputDecoration _alertField(B2BThemeExtension theme, String label) =>
    InputDecoration(
      labelText: label,
      alignLabelWithHint: true,
      filled: true,
      fillColor: theme.inputFill,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: theme.borderStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: theme.brand),
      ),
    );

class _AlertSwitch extends StatelessWidget {
  const _AlertSwitch({
    required this.title,
    required this.description,
    required this.icon,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String description;
  final LucideGlyph icon;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      secondary: _AlertIcon(icon),
      title: Text(title,
          style: TextStyle(
              color: theme.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700)),
      subtitle: Text(description,
          style: TextStyle(color: theme.textSecondary, fontSize: 12)),
      value: value,
      activeTrackColor: theme.brand,
      onChanged: onChanged,
    );
  }
}

class _AlertIcon extends StatelessWidget {
  const _AlertIcon(this.glyph);

  final LucideGlyph glyph;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.brandContainer,
        borderRadius: BorderRadius.circular(9),
      ),
      child: LucideIcon(glyph, size: 18, color: theme.brand),
    );
  }
}

class _AlertDetail extends StatelessWidget {
  const _AlertDetail({
    required this.icon,
    required this.title,
    this.label,
    this.description,
  });

  final LucideGlyph icon;
  final String title;
  final String? label;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AlertIcon(icon),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (label case final label?)
                  Text(label,
                      style:
                          TextStyle(color: theme.textSecondary, fontSize: 12)),
                Text(title,
                    style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700)),
                if (description case final description?)
                  Text(description,
                      style:
                          TextStyle(color: theme.textSecondary, fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AdminMobileTitle('Vista previa', fontSize: 16),
        const SizedBox(height: 8),
        AdminMobileGroup(
          children: [
            _AlertDetail(
              icon: LucideGlyph.bell,
              label: 'Centro de notificaciones',
              title: 'Aviso de Administración',
              description: text.isEmpty ? 'El texto aparecerá aquí.' : text,
            ),
            const _AlertDetail(
              icon: LucideGlyph.lockKeyhole,
              label: 'Pantalla bloqueada',
              title: PushLockScreenCopy.brand,
              description: PushLockScreenCopy.orderAlert,
            ),
          ],
        ),
      ],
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
