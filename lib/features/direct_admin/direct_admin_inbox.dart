import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme/b2b_theme_extension.dart';
import '../../core/layout/app_breakpoints.dart';
import '../../core/layout/glass_popup_menu.dart';
import '../../core/utils/app_date_format.dart';
import '../../core/widgets/lucide_icon.dart';
import '../../core/widgets/material_lucide_icon.dart';
import '../orders/shared/chat_inbox_visibility.dart';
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
    this.hiddenOthers,
    this.query = '',
    this.showSearch = false,
    this.listHeader,
    this.initialUnreadOnly = false,
    this.refreshRevision = 0,
    this.lockedRole,
    this.initialSelectedThreadId,
    this.onResolvedInitialRole,
    this.onRoleUnreadsChanged,
    this.visibility,
    this.showHidden = false,
    this.onToggleShowHidden,
    this.onToggleDirectVisibility,
    this.onRefreshVisibility,
    this.directLoader,
  });

  final bool admin;
  final List<OtherChat>? others;
  final List<OtherChat>? hiddenOthers;
  final String query;
  final bool showSearch;
  final Widget? listHeader;
  final bool initialUnreadOnly;
  final int refreshRevision;

  /// Rol bloqueado desde las pastillas superiores de Admin (`'aliado'` | `'importador'`).
  final String? lockedRole;

  /// Hilo directo a abrir automáticamente (p. ej. al tocar una notificación).
  final String? initialSelectedThreadId;

  /// Avisa el rol real de [initialSelectedThreadId] si la notificación no traía `channel_audience`.
  final ValueChanged<String>? onResolvedInitialRole;

  /// Reporta no leídos de directos separados por rol para mostrar badges en las pastillas Admin.
  final void Function(int aliadoUnread, int importadorUnread)?
      onRoleUnreadsChanged;

  /// Estado compartido de conversaciones quitadas de la bandeja del usuario.
  final ChatInboxVisibilityState? visibility;
  final bool showHidden;
  final ValueChanged<bool>? onToggleShowHidden;
  final Future<void> Function(
    BuildContext chatContext,
    String threadId,
    String title, {
    required bool embedded,
  })? onToggleDirectVisibility;
  final Future<void> Function()? onRefreshVisibility;

  /// Cargador inyectable opcional de hilos directos (pruebas).
  final Future<List<ChatRow>> Function()? directLoader;

  @override
  State<DirectAdminInbox> createState() => _InboxState();
}

class _InboxState extends State<DirectAdminInbox> {
  List<ChatRow> _rows = [];
  String? _role, _selected, _error;
  OtherChat? _selectedOther;
  late bool _unreadOnly = widget.initialUnreadOnly;
  ChatInboxVisibilityState _localVisibility = ChatInboxVisibilityState.empty;
  bool _localShowHidden = false;
  bool _loading = true;
  bool _busy = false;
  bool _appliedInitialSelection = false;
  String _desktopQuery = '';
  Timer? _timer;
  late final String? _user =
      widget.directLoader != null ? null : DirectAdminService.user;

  String? get _effectiveRole => widget.lockedRole ?? _role;
  ChatInboxVisibilityState get _visibility =>
      widget.visibility ?? _localVisibility;
  bool get _showHidden =>
      widget.onToggleShowHidden != null ? widget.showHidden : _localShowHidden;

  void _setShowHidden(bool value) {
    if (widget.onToggleShowHidden != null) {
      setState(() {
        _selected = null;
        _selectedOther = null;
      });
      widget.onToggleShowHidden!(value);
      return;
    }
    setState(() {
      _localShowHidden = value;
      _selected = null;
      _selectedOther = null;
    });
  }

  bool _isDirectHidden(String threadId) =>
      _visibility.isHidden(ChatInboxThreadKind.directAdmin, threadId);

  Future<void> _toggleDirectVisibility(
    BuildContext chatContext,
    String threadId,
    String title, {
    bool popOnHide = false,
  }) async {
    final external = widget.onToggleDirectVisibility;
    if (external != null) {
      final wasHidden = _isDirectHidden(threadId);
      await external(chatContext, threadId, title, embedded: !popOnHide);
      if (!mounted) return;
      if (_selected == threadId && _isDirectHidden(threadId) != wasHidden) {
        setState(() => _selected = null);
      }
      return;
    }
    final hidden = _isDirectHidden(threadId);
    if (hidden) {
      await ChatInboxVisibilityService.restore(
        kind: ChatInboxThreadKind.directAdmin,
        threadKey: threadId,
      );
      if (!mounted) return;
      setState(() {
        _localVisibility = _localVisibility.withRestored(
          ChatInboxThreadKind.directAdmin,
          threadId,
        );
        if (_selected == threadId) _selected = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Conversación restaurada en tu bandeja.')),
      );
      if (popOnHide && chatContext.mounted) {
        Navigator.of(chatContext).maybePop();
      }
      return;
    }
    final confirmed = await confirmHideConversationFromInbox(
      chatContext,
      conversationLabel: title,
      isOrderThread: false,
    );
    if (!confirmed || !mounted) return;
    await ChatInboxVisibilityService.hide(
      kind: ChatInboxThreadKind.directAdmin,
      threadKey: threadId,
    );
    if (!mounted) return;
    setState(() {
      _localVisibility = _localVisibility.withHidden(
        ChatInboxThreadKind.directAdmin,
        threadId,
      );
      if (_selected == threadId) _selected = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Conversación quitada de tu bandeja.')),
    );
    if (popOnHide && chatContext.mounted) {
      Navigator.of(chatContext).maybePop();
    }
  }

  @override
  void initState() {
    super.initState();
    if (_user == null && widget.directLoader == null) {
      _loading = false;
      return;
    }
    unawaited(_load());
    if (widget.directLoader == null) {
      _timer = Timer.periodic(const Duration(seconds: 8), (_) {
        if (ModalRoute.of(context)?.isCurrent == true &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          unawaited(_load());
        }
      });
    }
  }

  @override
  void didUpdateWidget(DirectAdminInbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lockedRole != oldWidget.lockedRole ||
        widget.showHidden != oldWidget.showHidden) {
      _selected = null;
      _selectedOther = null;
    }
    if (widget.initialSelectedThreadId != oldWidget.initialSelectedThreadId &&
        widget.initialSelectedThreadId != null) {
      _appliedInitialSelection = false;
      _tryApplyInitialSelection();
    }
    if (widget.visibility != oldWidget.visibility) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reportRoleUnreads(_rows);
      });
    }
    if (widget.refreshRevision != oldWidget.refreshRevision &&
        (_user != null || widget.directLoader != null)) {
      unawaited(_load());
    }
  }

  void _reportRoleUnreads(List<ChatRow> rows) {
    final cb = widget.onRoleUnreadsChanged;
    if (cb == null) return;
    var aliado = 0;
    var importador = 0;
    for (final row in rows) {
      final id = row['id']?.toString() ?? '';
      if (_isDirectHidden(id)) continue;
      final count = (row['unread'] as int?) ?? 0;
      if (count <= 0) continue;
      if (row['role'] == 'aliado') {
        aliado += count;
      } else if (row['role'] == 'importador') {
        importador += count;
      }
    }
    cb(aliado, importador);
  }

  void _tryApplyInitialSelection() {
    if (_appliedInitialSelection) return;
    final targetId = widget.initialSelectedThreadId?.trim();
    if (targetId == null || targetId.isEmpty) return;
    final row = _rows.where((r) => r['id'] == targetId).firstOrNull;
    if (row == null) return;
    _appliedInitialSelection = true;
    final role = row['role']?.toString().trim();
    if (role != null &&
        role.isNotEmpty &&
        widget.lockedRole != null &&
        role != widget.lockedRole) {
      widget.onResolvedInitialRole?.call(role);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final wide =
          MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
      if (wide) {
        setState(() {
          _selected = targetId;
          _selectedOther = null;
        });
      } else {
        await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => DirectAdminChat(
            thread: targetId,
            isHiddenFromInbox: _isDirectHidden(targetId),
            onToggleInboxVisibility: (chatContext, label) =>
                _toggleDirectVisibility(
              chatContext,
              targetId,
              label,
              popOnHide: true,
            ),
          ),
        ));
        if (mounted) unawaited(_load());
      }
    });
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    try {
      final List<ChatRow> list;
      if (widget.directLoader != null) {
        list = await widget.directLoader!();
      } else {
        final result = <String, ChatRow>{};
        for (var offset = 0; mounted; offset += 50) {
          final page = await DirectAdminService.inbox(offset: offset);
          for (final row in page) {
            result[row['id'] as String] = row;
          }
          if (page.length < 50) break;
        }
        list = result.values.toList();
      }
      ChatInboxVisibilityState? loadedVisibility;
      if (widget.onRefreshVisibility != null) {
        try {
          await widget.onRefreshVisibility!();
        } catch (_) {
          // Keep current visibility if refresh fails.
        }
      } else if (widget.visibility == null && widget.directLoader == null) {
        try {
          loadedVisibility =
              await ChatInboxVisibilityService.fetchForCurrentUser();
        } catch (_) {
          // Keep previous local visibility state if offline.
        }
      }
      if (mounted &&
          (widget.directLoader != null || _user == DirectAdminService.user)) {
        setState(() {
          _rows = list;
          if (loadedVisibility != null) _localVisibility = loadedVisibility;
          _error = null;
        });
        _reportRoleUnreads(list);
        _tryApplyInitialSelection();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudieron cargar los directos.');
      }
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
    bool mayoristaAccent = false,
    bool archived = false,
    VoidCallback? onToggleArchive,
  }) {
    final theme = B2BThemeExtension.of(context);
    final accentFg = theme.brand;
    final accentBg = theme.brandContainer;
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      contentPadding: const EdgeInsets.only(left: 10, right: 4),
      selected: selected,
      selectedTileColor: accentBg,
      tileColor: unread > 0 ? accentBg.withOpacity(0.55) : null,
      leading: CircleAvatar(
        backgroundColor: accentBg,
        child: LucideIcon(glyph, color: accentFg, size: 18),
      ),
      title: Text(title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w600,
            color: theme.textPrimary,
          )),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: theme.textSecondary),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (at != null)
                Text(formatEsShortDate(at.toLocal()),
                    style: TextStyle(color: theme.textSecondary, fontSize: 11)),
              if (unread > 0)
                Badge(
                  backgroundColor: accentFg,
                  textColor: theme.surfaceCard,
                  label: Text('$unread'),
                ),
            ],
          ),
          if (onToggleArchive != null)
            GlassPopupMenuButton<String>(
              tooltip: 'Opciones de la conversación',
              padding: EdgeInsets.zero,
              icon: MaterialLucideIcon(
                Icons.more_vert,
                size: 18,
                color: theme.textSecondary,
              ),
              onSelected: (value) {
                if (value == 'archive') onToggleArchive();
              },
              itemBuilder: (_) => [
                PopupMenuItem<String>(
                  value: 'archive',
                  child: Text(
                    archived ? 'Desarchivar' : 'Archivar conversación',
                  ),
                ),
              ],
            ),
        ],
      ),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.directLoader == null && _user != DirectAdminService.user) {
      return const SizedBox.shrink();
    }
    final theme = B2BThemeExtension.of(context);
    final query =
        (widget.showSearch ? _desktopQuery : widget.query).trim().toLowerCase();
    bool matches(String title, String subtitle, int unread) =>
        (!_unreadOnly || unread > 0) &&
        '$title $subtitle'.toLowerCase().contains(query);
    final roleFilter = _effectiveRole;
    final roleScopedDirect = _rows.where(
      (row) => roleFilter == null || roleFilter == row['role'],
    );
    final hiddenDirectCount = roleScopedDirect
        .where((row) => _isDirectHidden(row['id']?.toString() ?? ''))
        .length;
    final hiddenOthersList = widget.hiddenOthers ?? const <OtherChat>[];
    final totalHiddenCount = hiddenDirectCount + hiddenOthersList.length;

    final filtered = roleScopedDirect.where((row) {
      final id = row['id']?.toString() ?? '';
      final hidden = _isDirectHidden(id);
      if (hidden != _showHidden) return false;
      return matches(_title(row), _subtitle(row), (row['unread'] as int?) ?? 0);
    });

    final activeOthersSource = _showHidden
        ? hiddenOthersList
        : (widget.others ?? const <OtherChat>[]);

    // Si la conversación seleccionada ya no pertenece a la lista activa, límpiala.
    final activeSelectedDirect = _selected == null
        ? null
        : filtered.where((r) => r['id'] == _selected).firstOrNull;
    final activeOther = _selectedOther == null
        ? null
        : activeOthersSource
            .where((c) => c.id == _selectedOther!.id)
            .firstOrNull;
    final isMayorista = roleFilter == 'importador';

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= AppBreakpoints.mobileMenu;
      final merged = <({DateTime? at, int unread, Widget tile})>[
        for (final row in filtered)
          (
            at: DateTime.tryParse(row['updated_at'] as String? ?? ''),
            unread: (row['unread'] as int?) ?? 0,
            tile: _tile(
              title: _title(row),
              subtitle: _subtitle(row),
              at: DateTime.tryParse(row['updated_at'] as String? ?? ''),
              unread: (row['unread'] as int?) ?? 0,
              glyph: LucideGlyph.lockKeyhole,
              selected: wide && activeSelectedDirect?['id'] == row['id'],
              mayoristaAccent: row['role'] == 'importador',
              archived: _showHidden,
              onToggleArchive: () {
                final id = row['id'] as String;
                unawaited(_toggleDirectVisibility(context, id, _title(row)));
              },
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
                  builder: (_) => DirectAdminChat(
                    thread: id,
                    isHiddenFromInbox: _isDirectHidden(id),
                    onToggleInboxVisibility: (chatContext, label) =>
                        _toggleDirectVisibility(
                      chatContext,
                      id,
                      label,
                      popOnHide: true,
                    ),
                  ),
                ));
                if (mounted) unawaited(_load());
              },
            ),
          ),
        for (final chat in activeOthersSource)
          if (matches(chat.title, chat.subtitle, chat.unread))
            (
              at: chat.at,
              unread: chat.unread,
              tile: _tile(
                title: chat.title,
                subtitle: chat.subtitle,
                at: chat.at,
                unread: chat.unread,
                glyph: LucideGlyph.messageCircle,
                selected: wide && activeOther?.id == chat.id,
                mayoristaAccent: isMayorista,
                onTap: () {
                  if (!wide) return chat.open();
                  setState(() {
                    _selectedOther = chat;
                    _selected = null;
                  });
                },
              ),
            ),
      ]..sort((a, b) {
          if (a.unread > 0 && b.unread == 0) return -1;
          if (a.unread == 0 && b.unread > 0) return 1;
          return (b.at?.millisecondsSinceEpoch ?? 0)
              .compareTo(a.at?.millisecondsSinceEpoch ?? 0);
        });

      final filters = Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (widget.admin &&
              widget.others == null &&
              widget.lockedRole == null)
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
            visualDensity: VisualDensity.compact,
            label: const Text('No leídos'),
            selected: _unreadOnly,
            onSelected: (on) => setState(() => _unreadOnly = on),
          ),
          FilterChip(
            visualDensity: VisualDensity.compact,
            label: Text(
              totalHiddenCount > 0
                  ? 'Archivados ($totalHiddenCount)'
                  : 'Archivados',
            ),
            selected: _showHidden,
            onSelected: _setShowHidden,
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
                          decoration: InputDecoration(
                            hintText: 'Buscar conversaciones…',
                            prefixIcon:
                                const LucideIcon(LucideGlyph.search, size: 18),
                            isDense: true,
                            filled: true,
                            fillColor: theme.inputFill,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: theme.borderSubtle),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: theme.borderSubtle),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Actualizar chats',
                        onPressed: _load,
                        icon: const LucideIcon(LucideGlyph.refreshCw, size: 18),
                      ),
                    ]),
                  if (widget.showSearch) const SizedBox(height: 8),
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
                    : Text(
                        _showHidden
                            ? 'No tienes conversaciones archivadas.'
                            : 'Sin conversaciones para esta vista.',
                        style: TextStyle(color: theme.textSecondary),
                      ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            sliver: SliverList.separated(
              itemCount: merged.length,
              itemBuilder: (_, index) => merged[index].tile,
              separatorBuilder: (_, __) => Divider(
                height: 1,
                indent: 64,
                color: theme.borderSubtle,
              ),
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
      final selectedDirectId = activeSelectedDirect?['id'] as String?;
      return Row(
        children: [
          SizedBox(
              width: (constraints.maxWidth * .35).clamp(320.0, 420.0),
              child: list),
          VerticalDivider(width: 1, color: theme.borderSubtle),
          Expanded(
            child: activeOther?.conversation() ??
                (selectedDirectId == null
                    ? Center(
                        child: Text(
                          'Selecciona una conversación',
                          style: TextStyle(color: theme.textSecondary),
                        ),
                      )
                    : DirectAdminChat(
                        key: ValueKey(selectedDirectId),
                        thread: selectedDirectId,
                        embedded: true,
                        isHiddenFromInbox: _isDirectHidden(selectedDirectId),
                        onToggleInboxVisibility: (chatContext, label) =>
                            _toggleDirectVisibility(
                              chatContext,
                              selectedDirectId,
                              label,
                            ),
                      )),
          ),
        ],
      );
    });
  }
}
