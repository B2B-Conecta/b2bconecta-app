import 'dart:async';
import 'package:flutter/material.dart';
import '../../app/theme/b2b_theme_extension.dart';
import 'direct_admin_chat.dart';
import 'direct_admin_service.dart';

typedef OtherChat = ({String title, String subtitle, DateTime? at, int unread, VoidCallback open});

class DirectAdminInbox extends StatefulWidget {
  const DirectAdminInbox({super.key, required this.admin, this.others});
  final bool admin;
  final List<OtherChat>? others;
  @override
  State<DirectAdminInbox> createState() => _InboxState();
}

class _InboxState extends State<DirectAdminInbox> {
  List<ChatRow> rows = [];
  String? role, selected, error;
  bool unreadOnly = false, loading = true, busy = false;
  Timer? timer;
  late final user = DirectAdminService.user;

  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) load();
    });
  }

  Future<void> load() async {
    if (busy) return;
    busy = true;
    try {
      final result = <String,ChatRow>{};
      for (var offset = 0; mounted; offset += 50) {
        final page = await DirectAdminService.inbox(offset: offset);
        for (final row in page) { result[row['id'] as String] = row; }
        if (page.length < 50) break;
      }
      if (mounted && user == DirectAdminService.user) setState(() { rows = result.values.toList(); error = null; });
    } catch (_) {
      if (mounted) setState(() { error = 'No se pudieron cargar los directos.'; rows = []; selected = null; });
    } finally {
      busy = false;
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() { timer?.cancel(); super.dispose(); }

  Widget directTile(ChatRow r, bool wide) {

            final id = r['id'] as String;
            final label = switch(r['role']) {
              'importador' => 'Mayorista', 'aliado' => 'Minorista', _ => 'Administración B2B Conecta'
            };
            return ListTile(selected: wide && selected == id, leading: Icon(Icons.lock_outline, color: B2BThemeExtension.of(context).brand),
              title: Text(widget.admin ? r['name'] as String : label),
              subtitle: Text('${widget.admin ? label : r["name"]} · ${r["last_body"] ?? ""}',
                maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: (r['unread'] as int) > 0 ? Badge(label: Text('${r["unread"]}')) : null,
              onTap: () async {
                if (wide) { setState(() => selected = id); return; }
                await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DirectAdminChat(thread: id)));
                if (mounted) load();
              });

  }

  @override
  Widget build(BuildContext context) {
    if (user != DirectAdminService.user) return const SizedBox.shrink();

    final filtered = rows.where((r) => (role == null || role == r['role']) &&
      (!unreadOnly || (r['unread'] as int) > 0)).toList();
    return LayoutBuilder(builder: (context,c) {
      final wide = c.maxWidth >= 800;
      final merged = <({DateTime? at, Widget tile})>[
        for (final r in filtered)
          (at: DateTime.tryParse(r['updated_at'] as String), tile: directTile(r, wide)),
        for (final r in widget.others ?? const <OtherChat>[])
          if (!unreadOnly || r.unread > 0)
            (at: r.at, tile: ListTile(leading: const Icon(Icons.chat_bubble_outline),
              title: Text(r.title), subtitle: Text(r.subtitle, maxLines: 2,
                overflow: TextOverflow.ellipsis), onTap: r.open,
              trailing: r.unread == 0 ? null : Badge(label: Text('${r.unread}')))),
      ]..sort((a,b) => (b.at?.millisecondsSinceEpoch ?? 0).compareTo(a.at?.millisecondsSinceEpoch ?? 0));
      final list = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!widget.admin) const DirectContactButton(),
        Padding(padding: const EdgeInsets.all(8), child: Wrap(spacing: 6, children: [
          if (widget.admin && widget.others == null) for (final pair in const [('importador','Mayoristas'),('aliado','Minoristas')])
            FilterChip(label: Text(pair.$2), selected: role == pair.$1,
              onSelected: (on) => setState(() => role = on ? pair.$1 : null)),
          FilterChip(label: const Text('Sin leer'), selected: unreadOnly,
            onSelected: (on) => setState(() => unreadOnly = on)),
        ])),
        Expanded(child: loading ? const Center(child: CircularProgressIndicator()) :
          error != null ? Center(child: TextButton(onPressed: load, child: Text('$error Reintentar'))) :
          merged.isEmpty ? const Center(child: Text('Sin conversaciones para esta vista.')) :
          ListView.builder(itemCount: merged.length, itemBuilder: (_,i) {
            return merged[i].tile;
          })),
      ]);
      if (!wide) return list;
      return Row(children: [
        SizedBox(width: 340, child: list), const VerticalDivider(width: 1),
        Expanded(child: selected == null ? const Center(child: Text('Selecciona una conversación privada.')) :
          DirectAdminChat(key: ValueKey(selected), thread: selected!, embedded: true)),
      ]);
    });
  }
}
