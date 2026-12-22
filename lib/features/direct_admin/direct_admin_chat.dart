import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/data/supabase_access.dart';
import '../orders/shared/transaction_request_detail_screen.dart';
import '../profile/app_home_role.dart';

import '../../app/app_scaffold_messenger.dart';
import '../../core/utils/app_date_format.dart';
import '../../core/widgets/chat_conversation_widgets.dart';
import '../../app/theme/b2b_theme_extension.dart';
import '../../core/notifications/notification_provider.dart';
import '../../core/notifications/notifications_service.dart';
import '../orders/shared/order_message_attachment.dart';
import '../orders/shared/order_message_media.dart';
import '../orders/shared/order_message_pick.dart';
import '../../core/layout/app_breakpoints.dart';
import '../../core/widgets/lucide_icon.dart';
import '../orders/shared/chat_inbox_visibility.dart';
import '../orders/shared/mobile_chat_widgets.dart';
import 'direct_admin_service.dart';

void openDirectNotification(String id) {
  final nav = rootNavigatorKey.currentState;
  if (nav == null || id.isEmpty) return;
  unawaited(NotificationsService.noteMessageAttention('uso'));
  nav.push(
      MaterialPageRoute<void>(builder: (_) => DirectAdminChat(thread: id)));
}

class DirectContactButton extends StatefulWidget {
  const DirectContactButton(
      {super.key,
      this.merchant,
      this.request,
      this.reference,
      this.label = 'Escribir a Administración',
      this.iconOnly = false});
  final String? merchant;
  final String? request;
  final String? reference;
  final String label;
  final bool iconOnly;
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
      await Navigator.push(
          context,
          MaterialPageRoute<void>(
              builder: (_) => DirectAdminChat(
                  thread: id,
                  request: widget.request,
                  reference: widget.reference)));
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Contacto privado no disponible. Puedes volver a intentarlo.')));
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const icon = LucideIcon(LucideGlyph.lockKeyhole, size: 18);
    if (widget.iconOnly) {
      return IconButton(
        tooltip: widget.label,
        onPressed: opening ? null : open,
        color: Colors.white,
        disabledColor: Colors.white70,
        icon: icon,
      );
    }
    return TextButton.icon(
      onPressed: opening ? null : open,
      icon: icon,
      label: Text(widget.label),
    );
  }
}

class DirectAdminChat extends StatefulWidget {
  const DirectAdminChat({
    super.key,
    required this.thread,
    this.request,
    this.reference,
    this.embedded = false,
    this.isHiddenFromInbox,
    this.onToggleInboxVisibility,
  });
  final String thread;
  final String? request;
  final String? reference;
  final bool embedded;
  final bool? isHiddenFromInbox;
  final Future<void> Function(BuildContext chatContext, String title)?
      onToggleInboxVisibility;
  @override
  State<DirectAdminChat> createState() => _ChatState();
}

enum _DirectChatAction { refresh, toggleInboxVisibility }

class _ChatState extends State<DirectAdminChat> with WidgetsBindingObserver {
  static final Map<String, String> _drafts = <String, String>{};
  static final Map<String, PreparedOrderAttachment> _attachments =
      <String, PreparedOrderAttachment>{};
  static final Map<String, String> _sendKeys = <String, String>{};

  final draft = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  final scroll = ScrollController();
  bool _restoringDraft = false;
  bool _enterToSend = false;
  late final String? user = _safeCurrentUser();

  static String? _safeCurrentUser() {
    try {
      return DirectAdminService.user;
    } catch (_) {
      return null;
    }
  }
  late String? request = widget.request;
  List<ChatRow> rows = [];
  ChatRow? contact;
  Timer? timer;
  RealtimeChannel? channel;
  String? error;
  String? sendKey;
  PreparedOrderAttachment? attachment;
  bool picking = false;
  bool _localHidden = false;
  bool _togglingVisibility = false;

  bool get _effectiveHidden => widget.isHiddenFromInbox ?? _localHidden;

  Future<void> _syncLocalHidden() async {
    if (widget.isHiddenFromInbox != null) return;
    try {
      final hidden = await ChatInboxVisibilityService.isHiddenOnServer(
        kind: ChatInboxThreadKind.directAdmin,
        threadKey: widget.thread,
      );
      if (mounted) setState(() => _localHidden = hidden);
    } catch (_) {
      // Optional standalone state.
    }
  }

  Future<void> _handleVisibilityToggle(String label) async {
    if (_togglingVisibility) return;
    final external = widget.onToggleInboxVisibility;
    if (external != null) {
      await external(context, label);
      return;
    }
    setState(() => _togglingVisibility = true);
    try {
      if (_effectiveHidden) {
        await ChatInboxVisibilityService.restore(
          kind: ChatInboxThreadKind.directAdmin,
          threadKey: widget.thread,
        );
        if (!mounted) return;
        setState(() => _localHidden = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Conversación restaurada en tu bandeja.'),
          ),
        );
      } else {
        final confirmed = await confirmHideConversationFromInbox(
          context,
          conversationLabel: label,
          isOrderThread: false,
        );
        if (!confirmed || !mounted) return;
        await ChatInboxVisibilityService.hide(
          kind: ChatInboxThreadKind.directAdmin,
          threadKey: widget.thread,
        );
        if (!mounted) return;
        setState(() => _localHidden = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Conversación quitada de tu bandeja.'),
          ),
        );
        if (!widget.embedded) {
          Navigator.of(context).maybePop();
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo actualizar la visibilidad del chat.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _togglingVisibility = false);
    }
  }

  Widget _directChatMenu(String label) =>
      GlassPopupMenuButton<_DirectChatAction>(
        tooltip: 'Opciones del chat',
        onSelected: (action) {
          if (action == _DirectChatAction.refresh) {
            unawaited(refresh());
          } else if (action == _DirectChatAction.toggleInboxVisibility) {
            unawaited(_handleVisibilityToggle(label));
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: _DirectChatAction.refresh,
            enabled: !busy,
            child: const Text('Actualizar mensajes'),
          ),
          PopupMenuItem(
            value: _DirectChatAction.toggleInboxVisibility,
            enabled: !_togglingVisibility,
            child: Text(
              _effectiveHidden
                  ? 'Desarchivar'
                  : 'Archivar conversación',
            ),
          ),
        ],
      );

  Future<void> pick(String kind) async {
    if (sending || picking) return;
    setState(() => picking = true);
    try {
      final file = kind == 'image'
          ? await prepareOrderChatImage(fromCamera: false)
          : await prepareOrderChatVideo(fromCamera: false);
      if (mounted && file != null) {
        setState(() {
          attachment = file;
          _attachments[widget.thread] = file;
          sendKey = null;
          _sendKeys.remove(widget.thread);
        });
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(error is OrderMessageLimitException
                ? error.message
                : 'No se pudo leer el archivo.')));
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  bool busy = false, loading = false, sending = false, more = false;
  int seen = 0;
  bool get visible =>
      mounted &&
      user != null &&
      user == _safeCurrentUser() &&
      ModalRoute.of(context)?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _onDraftChanged() {
    if (_restoringDraft) return;
    final key = widget.thread;
    if (draft.text.isEmpty) {
      _drafts.remove(key);
    } else {
      _drafts[key] = draft.text;
    }
    sendKey = null;
    _sendKeys.remove(key);
  }

  void _restoreDraftForThread(String threadId) {
    _restoringDraft = true;
    final saved = _drafts[threadId] ?? '';
    draft.value = TextEditingValue(
      text: saved,
      selection: TextSelection.collapsed(offset: saved.length),
    );
    attachment = _attachments[threadId];
    sendKey = _sendKeys[threadId];
    _restoringDraft = false;
  }

  KeyEventResult _onComposerKeyEvent(FocusNode _, KeyEvent event) =>
      handleChatComposerKeyEvent(
        event: event,
        controller: draft,
        canSend: contact != null &&
            !picking &&
            (draft.text.trim().isNotEmpty || attachment != null),
        sending: sending,
        enterToSend: _enterToSend,
        onSend: send,
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _composerFocus.onKeyEvent = _onComposerKeyEvent;
    _restoreDraftForThread(widget.thread);
    draft.addListener(_onDraftChanged);
    scroll.addListener(markVisible);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(refresh());
      unawaited(_syncLocalHidden());
    });
    if (user != null) {
      channel = DirectAdminService.subscribe(widget.thread, () => refresh());
      timer = Timer.periodic(const Duration(seconds: 15), (_) => refresh());
    }
  }

  @override
  void didUpdateWidget(covariant DirectAdminChat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thread != widget.thread) {
      unawaited(SupabaseAccess.unsubscribeChannel(channel));
      channel = user == null
          ? null
          : DirectAdminService.subscribe(widget.thread, () => refresh());
      _restoreDraftForThread(widget.thread);
      request = widget.request;
      rows = [];
      contact = null;
      error = null;
      seen = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(refresh());
        unawaited(_syncLocalHidden());
      });
    }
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
      if (!mounted || user != _safeCurrentUser()) return;
      final merged = {for (final m in rows) m['seq'] as int: m};
      // More than one page arrived while offline. Start a contiguous window.
      final gap = !older &&
          page.length == 50 &&
          rows.isNotEmpty &&
          (page.last['seq'] as int) > (rows.first['seq'] as int) + 1;
      if (gap) merged.clear();
      for (final m in page) {
        merged[m['seq'] as int] = m;
      }
      final sorted = merged.keys.toList()..sort((a, b) => b.compareTo(a));
      setState(() {
        if (older || rows.isEmpty || gap) more = page.length == 50;
        contact = info.first;
        rows = [for (final k in sorted) merged[k]!];
        error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => markVisible());
    } catch (_) {
      if (mounted)
        setState(() {
          contact = null;
          rows = [];
          error = 'No se pudo abrir la conversación.';
        });
    } finally {
      busy = false;
    }
  }

  Future<void> markVisible() async {
    if (!visible ||
        loading ||
        rows.isEmpty ||
        !scroll.hasClients ||
        scroll.offset > 4) return;
    final seq = rows.first['seq'] as int;
    if (seq <= seen) return;
    loading = true;
    try {
      await DirectAdminService.read(widget.thread, seq);
      seen = seq;
      await NotificationProvider.active?.reload();
    } catch (_) {
      // Retry on the next visible refresh.
    } finally {
      loading = false;
    }
  }

  Future<void> send() async {
    final text = draft.text.trim();
    final file = attachment;
    if ((text.isEmpty && file == null) || sending || picking || contact == null) {
      return;
    }
    final threadAtSend = widget.thread;
    final requestAtSend = request;
    final hadFocus = _composerFocus.hasFocus;
    final keyAtSend = sendKey ?? _sendKeys[threadAtSend] ?? const Uuid().v4();
    sendKey = keyAtSend;
    _sendKeys[threadAtSend] = keyAtSend;
    setState(() => sending = true);
    try {
      if (file == null) {
        await DirectAdminService.send(
          threadAtSend,
          keyAtSend,
          text,
          requestAtSend,
        );
      } else {
        await DirectAdminService.sendMedia(
          threadAtSend,
          keyAtSend,
          text,
          requestAtSend,
          file,
        );
      }
      _drafts.remove(threadAtSend);
      _attachments.remove(threadAtSend);
      _sendKeys.remove(threadAtSend);
      if (!mounted || widget.thread != threadAtSend) return;
      attachment = null;
      _restoringDraft = true;
      draft.clear();
      _restoringDraft = false;
      sendKey = null;
      request = null;
      if (scroll.hasClients) scroll.jumpTo(0);
      await refresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('No se confirmó el envío. Puedes reintentarlo.')));
      }
    } finally {
      if (mounted) {
        setState(() => sending = false);
        if (hadFocus && widget.thread == threadAtSend) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && widget.thread == threadAtSend) {
              _composerFocus.requestFocus();
            }
          });
        }
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    unawaited(SupabaseAccess.unsubscribeChannel(channel));
    WidgetsBinding.instance.removeObserver(this);
    draft.removeListener(_onDraftChanged);
    _composerFocus.dispose();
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
    if (user != _safeCurrentUser()) return const SizedBox.shrink();
    final role = switch (contact?['role']) {
      'aliado' => 'Minorista',
      'importador' => 'Mayorista',
      'administrador' => name,
      _ => '',
    };
    final mobile = !widget.embedded &&
        MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    final conversation = Column(children: [
      if (!mobile)
        ColoredBox(
            color: theme.surfaceCard,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                if (!widget.embedded) const BackButton(),
                CircleAvatar(
                    backgroundColor: theme.brandContainer,
                    child: LucideIcon(
                        isAdminContact
                            ? LucideGlyph.headset
                            : LucideGlyph.store,
                        color: theme.brand,
                        size: 18)),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(title.isEmpty ? 'Mensaje directo' : title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium),
                      Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const LucideIcon(LucideGlyph.lockKeyhole, size: 14),
                            Text(role.isEmpty ? 'Privado' : 'Privado · $role',
                                style: Theme.of(context).textTheme.bodySmall),
                          ]),
                    ])),
                _directChatMenu(
                  title.isEmpty ? 'Mensaje directo' : title,
                ),
              ]),
            )),
      Divider(height: 1, color: theme.borderSubtle),
      Expanded(
          child: contact == null
              ? Center(
                  child: error == null
                      ? const CircularProgressIndicator()
                      : TextButton(
                          onPressed: refresh, child: Text('$error Reintentar')))
              : rows.isEmpty
                  ? const Center(
                      child: Text('Escribe el primer mensaje privado.'))
                  : ListView.builder(
                      controller: scroll,
                      reverse: true,
                      padding: const EdgeInsets.all(12),
                      itemCount: rows.length + (more ? 1 : 0),
                      itemBuilder: (_, i) {
                        if (i == rows.length)
                          return TextButton(
                              onPressed: () => refresh(older: true),
                              child: const Text('Ver mensajes anteriores'));
                        final row = rows[i];
                        final mine = row['sender_id'] == user;
                        final media =
                            OrderMessageAttachment.tryParse(row['media']);
                        final order = row['order_request_id'] as String?;
                        final at = DateTime.parse(row['created_at'] as String)
                            .toLocal();
                        final older = i + 1 < rows.length
                            ? DateTime.parse(
                                    rows[i + 1]['created_at'] as String)
                                .toLocal()
                            : null;
                        final startsDay =
                            older == null || !DateUtils.isSameDay(at, older);
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Column(children: [
                            if (startsDay)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                child: Text(
                                    DateUtils.isSameDay(at, DateTime.now())
                                        ? 'Hoy'
                                        : formatEsShortDate(at),
                                    style:
                                        Theme.of(context).textTheme.labelSmall),
                              ),
                            ChatMessageBubble(
                                mine: mine,
                                at: at,
                                mobileStyle: mobile,
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (order != null)
                                        TextButton.icon(
                                            icon: const Icon(
                                                Icons.receipt_long_outlined,
                                                size: 16),
                                            label: Text(
                                                'Pedido #${(row["order_reference"] as String? ?? order).substring(0, 8).toUpperCase()}'),
                                            onPressed: () {
                                              final role = !isAdminContact
                                                  ? AppHomeRole.administrador
                                                  : contact?['viewer_role'] ==
                                                          'aliado'
                                                      ? AppHomeRole.aliado
                                                      : AppHomeRole.importador;
                                              Navigator.push(
                                                  context,
                                                  MaterialPageRoute<void>(
                                                      builder: (_) =>
                                                          TransactionRequestDetailScreen(
                                                              requestId: order,
                                                              homeRole: role)));
                                            }),
                                      if (media != null)
                                        OrderMessageMediaStrip(
                                            key: ValueKey(media.path),
                                            attachments: [media],
                                            resolveUrl:
                                                DirectAdminService.mediaUrl),
                                      SelectableText(row['body'] as String),
                                    ])),
                          ]),
                        );
                      })),
      Divider(height: 1, color: theme.borderSubtle),
      if (request != null)
        InputChip(
            label: Text(
                'Sobre el pedido #${(widget.reference ?? request!).substring(0, 8).toUpperCase()}'),
            onDeleted: sending
                ? null
                : () => setState(() {
                      request = null;
                      sendKey = null;
                    })),
      if (attachment case final file?)
        ListTile(
          leading: file.kind == 'image'
              ? Image.memory(file.bytes,
                  width: 44, height: 44, cacheWidth: 88, fit: BoxFit.cover)
              : const Icon(Icons.videocam_outlined),
          title: Text(file.kind == 'image' ? 'Foto adjunta' : 'Video adjunto'),
          subtitle:
              Text('${(file.bytes.length / 1048576).toStringAsFixed(1)} MB'),
          trailing: IconButton(
              tooltip: 'Quitar adjunto',
              icon: const Icon(Icons.close),
              onPressed: sending
                  ? null
                  : () => setState(() {
                        attachment = null;
                        _attachments.remove(widget.thread);
                        sendKey = null;
                        _sendKeys.remove(widget.thread);
                      })),
        ),
      SafeArea(
          top: false,
          child: Padding(
              padding: const EdgeInsets.all(10),
              child: Builder(builder: (context) {
                final enterToSend =
                    defaultChatComposerEnterToSend(mobileStyle: mobile);
                _enterToSend = enterToSend;
                return Row(children: [
                  GlassPopupMenuButton<String>(
                    tooltip: 'Adjuntar foto o video',
                    icon: const LucideIcon(LucideGlyph.paperclip, size: 20),
                    enabled: contact != null && !sending && !picking,
                    onSelected: pick,
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'image', child: Text('Elegir foto')),
                      PopupMenuItem(
                          value: 'video', child: Text('Elegir video')),
                    ],
                  ),
                  Expanded(
                    child: TextField(
                      controller: draft,
                      focusNode: _composerFocus,
                      enabled: contact != null,
                      readOnly: sending,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 4000,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        hintText: !isAdminContact && title.isNotEmpty
                            ? 'Mensaje privado a $title…'
                            : 'Escribe un mensaje privado',
                        counterText: '',
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            mobile ? 24 : 12,
                          ),
                          borderSide: BorderSide(
                            color: theme.brand,
                            width: 1.6,
                          ),
                        ),
                        border: mobile
                            ? OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24))
                            : OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: theme.borderSubtle,
                                ),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder<TextEditingValue>(
                      valueListenable: draft,
                      builder: (context, value, _) {
                        final canTap = contact != null &&
                            !sending &&
                            !picking &&
                            (value.text.trim().isNotEmpty ||
                                attachment != null);
                        return Semantics(
                          button: true,
                          enabled: canTap,
                          label: 'Enviar mensaje',
                          child: IconButton.filled(
                            tooltip: enterToSend
                                ? 'Enviar (Enter)'
                                : 'Enviar mensaje',
                            constraints: const BoxConstraints(
                                minWidth: 48, minHeight: 48),
                            onPressed: canTap ? send : null,
                            icon: sending
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : const LucideIcon(LucideGlyph.send, size: 19),
                          ),
                        );
                      }),
                ]);
              }))),
    ]);
    if (widget.embedded) return conversation;
    if (mobile) {
      return Scaffold(
        backgroundColor: theme.background,
        appBar: MobileChatAppBar(
          title: title.isEmpty ? 'Mensaje directo' : title,
          subtitle: 'Chat privado',
          actions: [
            _directChatMenu(title.isEmpty ? 'Mensaje directo' : title),
          ],
        ),
        body: SafeArea(top: false, child: conversation),
      );
    }
    return Scaffold(
        backgroundColor: theme.background,
        body: SafeArea(
          child: LayoutBuilder(builder: (context, constraints) {
            final desktop =
                constraints.maxWidth >= 760 && constraints.maxHeight >= 520;
            return Center(
                child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: 920, maxHeight: desktop ? 820 : double.infinity),
              child: Padding(
                padding: EdgeInsets.all(desktop ? 20 : 0),
                child: Material(
                  color: theme.surfaceCard,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(desktop ? 18 : 0),
                    side: desktop
                        ? BorderSide(color: theme.borderSubtle)
                        : BorderSide.none,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: conversation,
                ),
              ),
            ));
          }),
        ));
  }
}
