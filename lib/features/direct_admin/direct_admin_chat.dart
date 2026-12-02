import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/data/supabase_access.dart';
import '../orders/shared/transaction_request_detail_screen.dart';
import '../profile/app_home_role.dart';

import '../../app/app_scaffold_messenger.dart';
import '../../app/theme/b2b_theme_extension.dart';
import '../../core/notifications/notification_provider.dart';
import 'direct_admin_service.dart';

void openDirectNotification(String id) {
  final nav = rootNavigatorKey.currentState;
  if (nav == null || id.isEmpty) return;
  nav.push(MaterialPageRoute<void>(builder: (_) => DirectAdminChat(thread: id)));
}

class DirectContactButton extends StatefulWidget {
  const DirectContactButton({super.key, this.merchant, this.request, this.reference, this.label = 'Escribir a Administración'});
  final String? merchant;
  final String? request;
  final String? reference;
  final String label;
  @override
  State<DirectContactButton> createState() => _ContactState();
}

class _ContactState extends State<DirectContactButton> {
  bool opening = false;
  Future<void> open() async {
    setState(() => opening = true);
    try {
      final id = await DirectAdminService.open(widget.merchant);
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute<void>(
        builder: (_) => DirectAdminChat(thread: id, request: widget.request, reference: widget.reference)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Contacto privado no disponible. Puedes volver a intentarlo.')));
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: opening ? null : open, icon: const Icon(Icons.lock_outline, size: 18),
    label: Text(widget.label));
}

class DirectAdminChat extends StatefulWidget {
  const DirectAdminChat({super.key, required this.thread, this.request, this.reference, this.embedded = false});
  final String thread;
  final String? request;
  final String? reference;
  final bool embedded;
  @override
  State<DirectAdminChat> createState() => _ChatState();
}

class _ChatState extends State<DirectAdminChat> with WidgetsBindingObserver {
  final draft = TextEditingController();
  final scroll = ScrollController();
  late final String? user = DirectAdminService.user;
  late String? request = widget.request;
  List<ChatRow> rows = [];
  ChatRow? contact;
  Timer? timer;
  RealtimeChannel? channel;
  String? error;
  String? sendKey;
  bool busy = false, loading = false, sending = false, more = false;
  int seen = 0;
  bool get visible => mounted && user != null && user == DirectAdminService.user &&
    ModalRoute.of(context)?.isCurrent == true &&
    WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scroll.addListener(markVisible);
    WidgetsBinding.instance.addPostFrameCallback((_) => refresh());
    channel = DirectAdminService.subscribe(widget.thread, () => refresh());
    timer = Timer.periodic(const Duration(seconds: 15), (_) => refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  Future<void> refresh({bool older = false}) async {
    if (!visible || busy) return;
    busy = true;
    try {
      final info = await DirectAdminService.inbox(thread: widget.thread);
      if (info.isEmpty) throw StateError('Acceso');
      final page = await DirectAdminService.messages(widget.thread,
          before: older && rows.isNotEmpty ? rows.last['seq'] as int : null);
      if (!mounted || user != DirectAdminService.user) return;
      final merged = {for (final m in rows) m['seq'] as int: m};
      // More than one page arrived while offline. Start a contiguous window.
      final gap = !older && page.length == 50 && rows.isNotEmpty &&
          (page.last['seq'] as int) > (rows.first['seq'] as int) + 1;
      if (gap) merged.clear();
      for (final m in page) { merged[m['seq'] as int] = m; }
      final sorted = merged.keys.toList()..sort((a,b) => b.compareTo(a));
      setState(() {
        if (older || rows.isEmpty || gap) more = page.length == 50;
        contact = info.first;
        rows = [for (final k in sorted) merged[k]!];
        error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => markVisible());
    } catch (_) {
      if (mounted) setState(() { contact = null; rows = []; error = 'No se pudo abrir la conversación.'; });
    } finally { busy = false; }
  }

  Future<void> markVisible() async {
    if (!visible || loading || rows.isEmpty || !scroll.hasClients || scroll.offset > 4) return;
    final seq = rows.first['seq'] as int;
    if (seq <= seen) return;
    loading = true;
    try {
      await DirectAdminService.read(widget.thread, seq);
      seen = seq;
      await NotificationProvider.active?.reload();
    } catch (_) {
      // Retry on the next visible refresh.
    } finally { loading = false; }
  }

  Future<void> send() async {
    final text = draft.text.trim();
    if (text.isEmpty || sending || contact == null) return;
    setState(() => sending = true);
    sendKey ??= const Uuid().v4();
    try {
      await DirectAdminService.send(widget.thread, sendKey!, text, request);
      if (!mounted) return;
      draft.clear();
      sendKey = null;
      request = null;
      if (scroll.hasClients) scroll.jumpTo(0);
      await refresh();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se confirmó el envío. Puedes reintentarlo.')));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    unawaited(SupabaseAccess.unsubscribeChannel(channel));
    WidgetsBinding.instance.removeObserver(this);
    scroll.dispose();
    draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final isAdminContact = contact?['role'] == 'administrador';
    final name = contact?['name']?.toString() ?? '';
    final title = isAdminContact ? 'Administración B2B Conecta' : name;
    if (user != DirectAdminService.user) return const SizedBox.shrink();
    final body = Column(children: [
      ListTile(leading: Icon(Icons.lock_outline, color: theme.brand),
        title: Text(title.isEmpty ? 'Conversación privada' : title),
        subtitle: Text(isAdminContact ? 'Privado · $name' : 'Conversación privada')),
      const Divider(height: 1),
      Expanded(child: contact == null
        ? Center(child: error == null ? const CircularProgressIndicator() :
            TextButton(onPressed: refresh, child: Text('$error Reintentar')))
        : rows.isEmpty ? const Center(child: Text('Escribe el primer mensaje privado.'))
        : ListView.builder(controller: scroll, reverse: true, padding: const EdgeInsets.all(12),
          itemCount: rows.length + (more ? 1 : 0), itemBuilder: (_, i) {
            if (i == rows.length) return TextButton(onPressed: () => refresh(older: true),
              child: const Text('Ver mensajes anteriores'));
            final row = rows[i];
            final mine = row['sender_id'] == user;
            final order = row['order_request_id'] as String?;
            final at = DateTime.parse(row['created_at'] as String).toLocal();
            return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520),
                child: Card(color: mine ? theme.brandContainer : theme.surfaceCard,
                  child: Padding(padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (order != null) TextButton.icon(
                        icon: const Icon(Icons.receipt_long_outlined, size: 16),
                        label: Text('Pedido #${(row["order_reference"] as String? ?? order).substring(0,8).toUpperCase()}'),
                        onPressed: () {
                          final role = !isAdminContact ? AppHomeRole.administrador :
                            contact?['viewer_role'] == 'aliado' ? AppHomeRole.aliado : AppHomeRole.importador;
                          Navigator.push(context, MaterialPageRoute<void>(builder: (_) =>
                            TransactionRequestDetailScreen(requestId: order, homeRole: role)));
                        }),
                      SelectableText(row['body'] as String),
                      Text(MaterialLocalizations.of(context).formatShortDate(at) + ' · ' +
                        TimeOfDay.fromDateTime(at).format(context), style: Theme.of(context).textTheme.labelSmall),
                    ])))));
          })),
      if (request != null) InputChip(label: Text('Sobre el pedido #${(widget.reference ?? request!).substring(0,8).toUpperCase()}'),
        onDeleted: sending ? null : () => setState(() { request = null; sendKey = null; })),
      SafeArea(top: false, child: Padding(padding: const EdgeInsets.all(10),
        child: Row(children: [
          Expanded(child: TextField(controller: draft, enabled: contact != null && !sending,
            minLines: 1, maxLines: 4, maxLength: 4000,
            onChanged: (_) => setState(() => sendKey = null),
            decoration: const InputDecoration(hintText: 'Escribe un mensaje privado', counterText: ''))),
          IconButton(tooltip: 'Enviar mensaje privado', onPressed:
              contact == null || sending || draft.text.trim().isEmpty ? null : send,
              icon: Icon(Icons.send_outlined, color: theme.brand)),
        ]))),
    ]);
    return widget.embedded ? body : Scaffold(appBar: AppBar(title: const Text('Mensaje directo')),
      body: SafeArea(child: body));
  }
}
