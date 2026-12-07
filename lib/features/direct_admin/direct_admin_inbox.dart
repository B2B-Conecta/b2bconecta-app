import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme/b2b_theme_extension.dart';
import '../../core/layout/app_breakpoints.dart';
import '../../core/utils/app_date_format.dart';
import '../../core/widgets/lucide_icon.dart';
import 'direct_admin_chat.dart';
import 'direct_admin_service.dart';

typedef OtherChat = ({
  String id,
  String title,
  String subtitle,
  DateTime? at,
  int unread,
  VoidCallback open,
  Widget Function() conversation,
});

class DirectAdminInbox extends StatefulWidget {
  const DirectAdminInbox({
    super.key,
    required this.admin,
    this.others,
    this.query = '',
    this.showSearch = false,
    this.listHeader,
    this.initialUnreadOnly = false,
    this.refreshRevision = 0,
  });

  final bool admin;
  final List<OtherChat>? others;
  final String query;
  final bool showSearch;
  final Widget? listHeader;
  final bool initialUnreadOnly;
  final int refreshRevision;

  @override
  State<DirectAdminInbox> createState() => _InboxState();
}

class _InboxState extends State<DirectAdminInbox> {
  List<ChatRow> _rows = [];
  String? _role, _selected, _error;
  OtherChat? _selectedOther;
  late bool _unreadOnly = widget.initialUnreadOnly;
  bool _loading = true;
  bool _busy = false;
  String _desktopQuery = '';
  Timer? _timer;
  late final _user = DirectAdminService.user;

  @override
  void initState() {
    super.initState();
    if (_user == null) {
      _loading = false;
      return;
    }
    unawaited(_load());
    _timer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_load());
      }
    });
  }

  @override
  void didUpdateWidget(DirectAdminInbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshRevision != oldWidget.refreshRevision && _user != null) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    try {
      final result = <String, ChatRow>{};
      for (var offset = 0; mounted; offset += 50) {
        final page = await DirectAdminService.inbox(offset: offset);
        for (final row in page) {
          result[row['id'] as String] = row;
        }
        if (page.length < 50) break;
      }
      if (mounted && _user == DirectAdminService.user) {
        setState(() {
          _rows = result.values.toList();
          _error = null;
        });
      }
    } catch (_) {
      if (mounted)
        setState(() => _error = 'No se pudieron cargar los directos.');
    } finally {
      _busy = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _roleLabel(ChatRow row) => switch (row['role']) {
        'importador' => 'Mayorista',
        'aliado' => 'Minorista',
        _ => 'Administración B2B Conecta',
      };

  String _title(ChatRow row) =>
      widget.admin ? row['name'] as String : _roleLabel(row);

  String _subtitle(ChatRow row) =>
      '${widget.admin ? _roleLabel(row) : row['name']} · '
      '${row['last_body'] ?? 'Sin mensajes todavía'}';

  Widget _tile({
    required String title,
    required String subtitle,
    required DateTime? at,
    required int unread,
    required LucideGlyph glyph,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = B2BThemeExtension.of(context);
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      selected: selected,
      selectedTileColor: theme.brandContainer,
      tileColor: unread > 0 ? theme.brandContainer : null,
      leading: CircleAvatar(
        backgroundColor: theme.brandContainer,
        child: LucideIcon(glyph, color: theme.brand, size: 18),
      ),
      title: Text(title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (at != null)
            Text(formatEsShortDate(at.toLocal()),
                style: TextStyle(color: theme.textSecondary, fontSize: 11)),
          if (unread > 0)
            Badge(backgroundColor: theme.brand, label: Text('$unread')),
        ],
      ),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_user != DirectAdminService.user) return const SizedBox.shrink();
    final theme = B2BThemeExtension.of(context);
    final query =
        (widget.showSearch ? _desktopQuery : widget.query).trim().toLowerCase();
    bool matches(String title, String subtitle, int unread) =>
        (!_unreadOnly || unread > 0) &&
        '$title $subtitle'.toLowerCase().contains(query);
    final filtered = _rows.where((row) =>
        (_role == null || _role == row['role']) &&
        matches(_title(row), _subtitle(row), row['unread'] as int));

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= AppBreakpoints.mobileMenu;
      final merged = <({DateTime? at, Widget tile})>[
        for (final row in filtered)
          (
            at: DateTime.tryParse(row['updated_at'] as String? ?? ''),
            tile: _tile(
              title: _title(row),
              subtitle: _subtitle(row),
              at: DateTime.tryParse(row['updated_at'] as String? ?? ''),
              unread: row['unread'] as int,
              glyph: LucideGlyph.lockKeyhole,
              selected: wide && _selected == row['id'],
              onTap: () async {
                final id = row['id'] as String;
                if (wide) {
                  setState(() {
                    _selected = id;
                    _selectedOther = null;
                  });
                  return;
                }
                await Navigator.of(context).push<void>(MaterialPageRoute(
                  builder: (_) => DirectAdminChat(thread: id),
                ));
                if (mounted) unawaited(_load());
              },
            ),
          ),
        for (final chat in widget.others ?? const <OtherChat>[])
          if (matches(chat.title, chat.subtitle, chat.unread))
            (
              at: chat.at,
              tile: _tile(
                title: chat.title,
                subtitle: chat.subtitle,
                at: chat.at,
                unread: chat.unread,
                glyph: LucideGlyph.messageCircle,
                selected: wide && _selectedOther?.id == chat.id,
                onTap: () {
                  if (!wide) return chat.open();
                  setState(() {
                    _selectedOther = chat;
                    _selected = null;
                  });
                },
              ),
            ),
      ]..sort((a, b) => (b.at?.millisecondsSinceEpoch ?? 0)
          .compareTo(a.at?.millisecondsSinceEpoch ?? 0));

      final filters = Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (widget.admin && widget.others == null)
            for (final pair in const [
              ('importador', 'Mayoristas'),
              ('aliado', 'Minoristas'),
            ])
              FilterChip(
                label: Text(pair.$2),
                selected: _role == pair.$1,
                onSelected: (on) => setState(() => _role = on ? pair.$1 : null),
              ),
          FilterChip(
            label: const Text('No leídos'),
            selected: _unreadOnly,
            onSelected: (on) => setState(() => _unreadOnly = on),
          ),
          if (!widget.admin && _user != null) const DirectContactButton(),
        ],
      );

      final scroll = CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.showSearch)
                    Row(children: [
                      Expanded(
                        child: TextField(
                          onChanged: (query) =>
                              setState(() => _desktopQuery = query),
                          decoration: const InputDecoration(
                            hintText: 'Buscar conversaciones…',
                            prefixIcon:
                                LucideIcon(LucideGlyph.search, size: 18),
                            isDense: true,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Actualizar chats',
                        onPressed: _load,
                        icon: const LucideIcon(LucideGlyph.refreshCw, size: 18),
                      ),
                    ]),
                  filters,
                  if (_error != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _load,
                        child: Text('$_error Reintentar'),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (merged.isEmpty && _error == null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: _loading
                    ? const CircularProgressIndicator()
                    : const Text('Sin conversaciones para esta vista.'),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            sliver: SliverList.separated(
              itemCount: merged.length,
              itemBuilder: (_, index) => merged[index].tile,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 64),
            ),
          ),
        ],
      );

      final list = widget.listHeader == null
          ? scroll
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [widget.listHeader!, Expanded(child: scroll)],
            );
      if (!wide) return list;
      return Row(
        children: [
          SizedBox(
              width: (constraints.maxWidth * .35).clamp(320.0, 420.0),
              child: list),
          VerticalDivider(width: 1, color: theme.borderSubtle),
          Expanded(
            child: _selectedOther?.conversation() ??
                (_selected == null
                    ? const Center(child: Text('Selecciona una conversación'))
                    : DirectAdminChat(
                        key: ValueKey(_selected),
                        thread: _selected!,
                        embedded: true,
                      )),
          ),
        ],
      );
    });
  }
}
