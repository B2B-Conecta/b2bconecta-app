import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/notifications/in_app_notification_model.dart';
import 'package:motolink_pro_app/core/notifications/notification_center_sheet.dart';
import 'package:motolink_pro_app/core/notifications/notification_provider.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/unified_action_dialog.dart';

enum _NotifFilter { all, unread, actionRequired, orders, kycUsers }

enum _RowMenuAction { markRead, select, delete }

enum _BulkMenuAction { selectMode, deleteMessages, deleteOld30, deleteAll }

/// Abre el centro: popover anclado en desktop/web; sheet en móvil.
Future<void> openNotificationCenter({
  required BuildContext context,
  required NotificationProvider provider,
  BuildContext? anchorContext,
  bool importer = false,
}) async {
  final theme = B2BThemeExtension.of(context);
  final width = MediaQuery.sizeOf(context).width;
  final usePopover = width >= AppBreakpoints.mobileMenu;
  if (!usePopover) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: theme.dialogSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
          ),
          child: NotificationCenterSheet(
            provider: provider,
            importer: importer,
          ),
        ),
      ),
    );
    return;
  }

  const panelW = 400.0;
  const panelH = 540.0;
  final overlay = Overlay.of(context, rootOverlay: true)
      .context
      .findRenderObject() as RenderBox?;
  final overlaySize = overlay?.size ?? MediaQuery.sizeOf(context);

  double left;
  double top;
  final box = anchorContext?.findRenderObject();
  if (box is RenderBox && box.hasSize && overlay != null) {
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final anchorRect = Rect.fromLTWH(
      topLeft.dx,
      topLeft.dy,
      box.size.width,
      box.size.height,
    );
    left = anchorRect.right - panelW;
    top = anchorRect.bottom + 8;
  } else {
    left = overlaySize.width - panelW - 24;
    top = 64;
  }
  if (left < 12) left = 12;
  if (left + panelW > overlaySize.width - 12) {
    left = overlaySize.width - panelW - 12;
  }
  final maxTop = math.max(12.0, overlaySize.height - 200);
  top = top.clamp(12.0, maxTop).toDouble();
  final height =
      math.min(panelH, math.max(1.0, overlaySize.height - top - 12));

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Cerrar notificaciones',
    barrierColor: theme.textPrimary.withOpacity(0.10),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (ctx, anim, secondary) {
      return SafeArea(
        child: Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: panelW,
              height: height,
              child: FadeTransition(
                opacity: CurvedAnimation(
                  parent: anim,
                  curve: Curves.easeOutCubic,
                ),
                child: Material(
                  color: theme.dialogSurface.withOpacity(0),
                  elevation: 0,
                  child: Shortcuts(
                    shortcuts: const <ShortcutActivator, Intent>{
                      SingleActivator(LogicalKeyboardKey.escape):
                          DismissIntent(),
                    },
                    child: Actions(
                      actions: <Type, Action<Intent>>{
                        DismissIntent: CallbackAction<DismissIntent>(
                          onInvoke: (_) {
                            Navigator.of(ctx).maybePop();
                            return null;
                          },
                        ),
                      },
                      child: Focus(
                        autofocus: true,
                        child: NotificationCenterPopover(
                          provider: provider,
                          onClose: () => Navigator.of(ctx).maybePop(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Panel flotante 400×540 anclado a la campana (Web / escritorio).
class NotificationCenterPopover extends StatefulWidget {
  const NotificationCenterPopover({
    super.key,
    required this.provider,
    required this.onClose,
  });

  final NotificationProvider provider;
  final VoidCallback onClose;

  @override
  State<NotificationCenterPopover> createState() =>
      _NotificationCenterPopoverState();
}

class _NotificationCenterPopoverState extends State<NotificationCenterPopover> {
  _NotifFilter _filter = _NotifFilter.all;
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  bool get _isAdmin => widget.provider.supportsActionRequiredFilter;

  List<_NotifFilter> get _availableFilters => _isAdmin
      ? const [
          _NotifFilter.all,
          _NotifFilter.unread,
          _NotifFilter.actionRequired,
          _NotifFilter.orders,
          _NotifFilter.kycUsers,
        ]
      : const [
          _NotifFilter.all,
          _NotifFilter.unread,
          _NotifFilter.orders,
        ];

  bool _isOrderType(String type) => isOrderLifecycleNotificationType(type);

  bool _isKycUserType(String type) {
    final t = type.trim().toLowerCase();
    return t == 'kyc' ||
        t == 'entrepreneur' ||
        t.contains('usuario') ||
        t.contains('cuenta') ||
        t.contains('taller') ||
        t == 'account' ||
        t == 'registro';
  }

  List<InAppNotificationModel> _visible(List<InAppNotificationModel> items) {
    return switch (_filter) {
      _NotifFilter.all => items,
      _NotifFilter.unread => items.where((n) => !n.isRead).toList(),
      _NotifFilter.actionRequired =>
        items.where((n) => widget.provider.isActionRequired(n.id)).toList(),
      _NotifFilter.orders => items.where((n) => _isOrderType(n.type)).toList(),
      _NotifFilter.kycUsers =>
        items.where((n) => _isKycUserType(n.type)).toList(),
    };
  }

  String _whenText(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Ahora mismo';
    if (diff.inMinutes < 60) return 'Hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'Hace ${diff.inHours} h';
    if (diff.inDays < 7) return 'Hace ${diff.inDays} d';
    final day = dt.day.toString().padLeft(2, '0');
    final mon = dt.month.toString().padLeft(2, '0');
    return '$day/$mon/${dt.year}';
  }

  Color _avatarBg(String type, B2BThemeExtension theme, Color errorColor) {
    final t = type.trim().toLowerCase();
    if (t == 'kyc' || t == 'pago' || t == 'morosidad') return errorColor;
    if (t == 'envio' || t == 'logistica') return theme.successFg;
    if (t == 'incidencia_pedido' || t == 'pago_proveedor_diferencia') {
      return theme.warningFg;
    }
    return theme.brand;
  }

  LucideGlyph _avatarGlyph(String type) {
    final t = type.trim().toLowerCase();
    if (t == 'kyc') return LucideGlyph.shieldCheck;
    if (t == 'entrepreneur') return LucideGlyph.rocket;
    if (t == 'soporte') return LucideGlyph.headset;
    if (t == 'mensaje' || t == 'admin_directo' || t == 'mensaje_directo') {
      return LucideGlyph.messageCircle;
    }
    if (_isOrderType(t)) return LucideGlyph.shoppingBag;
    if (t == 'tasa_bcv') return LucideGlyph.badgeDollarSign;
    return LucideGlyph.bell;
  }

  void _toggleSelected(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
      if (_selectedIds.isEmpty) _selectionMode = false;
    });
  }

  Future<bool> _confirmBulk({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final ok = await UnifiedActionDialog.show<bool>(
      context: context,
      builder: (ctx) {
        final theme = B2BThemeExtension.of(ctx);
        return UnifiedActionDialog(
          title: title,
          glyph: LucideGlyph.trash2,
          tone: UnifiedActionTone.danger,
          primaryLabel: confirmLabel,
          onPrimary: () => Navigator.of(ctx).pop(true),
          body: Text(
            message,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: theme.textSecondary,
            ),
          ),
        );
      },
    );
    return ok == true;
  }

  Future<void> _deleteSelected() async {
    final count = _selectedIds.length;
    if (count == 0) return;
    final ok = await _confirmBulk(
      title: 'Eliminar $count ${count == 1 ? 'aviso' : 'avisos'}',
      message:
          'Se eliminarán $count ${count == 1 ? 'notificación' : 'notificaciones'} '
          'únicamente de tu bandeja. Esta acción no se puede deshacer.',
      confirmLabel: 'Eliminar ($count)',
    );
    if (!ok) return;
    await widget.provider.deleteNotifications(_selectedIds.toList());
    if (!mounted) return;
    setState(() {
      _selectedIds.clear();
      _selectionMode = false;
    });
  }

  Future<void> _markSelectedRead(List<InAppNotificationModel> all) async {
    final unreadSelected = all
        .where((n) => _selectedIds.contains(n.id) && !n.isRead)
        .map((n) => n.id)
        .toList();
    if (unreadSelected.isEmpty) return;
    await widget.provider.markSelectedAsRead(unreadSelected);
    if (!mounted) return;
    setState(() {
      _selectedIds.clear();
      _selectionMode = false;
    });
  }

  Future<void> _handleBulkMenu(
    _BulkMenuAction action,
    List<InAppNotificationModel> items,
  ) async {
    switch (action) {
      case _BulkMenuAction.selectMode:
        setState(() => _selectionMode = true);
      case _BulkMenuAction.deleteMessages:
        final count = items
            .where((n) => NotificationProvider.messageNotificationTypes
                .contains(n.type.trim()))
            .length;
        if (count == 0) return;
        final ok = await _confirmBulk(
          title: 'Eliminar avisos de mensajes ($count)',
          message:
              'Se borrarán $count avisos de chats únicamente de tu bandeja. '
              'Las conversaciones y el historial se conservan.',
          confirmLabel: 'Eliminar ($count)',
        );
        if (!ok) return;
        await widget.provider.deleteMessageNotifications();
      case _BulkMenuAction.deleteOld30:
        final ok = await _confirmBulk(
          title: 'Eliminar leídas (30+ días)',
          message:
              'Se eliminarán únicamente de tu bandeja las notificaciones '
              'leídas con más de 30 días.',
          confirmLabel: 'Eliminar leídas',
        );
        if (!ok) return;
        await widget.provider.deleteOldReadNotifications(olderThanDays: 30);
      case _BulkMenuAction.deleteAll:
        final count = items.length;
        if (count == 0) return;
        final ok = await _confirmBulk(
          title: 'Eliminar todas ($count)',
          message:
              'Se eliminarán los $count avisos únicamente de tu bandeja. '
              'Esta acción no se puede deshacer.',
          confirmLabel: 'Eliminar ($count)',
        );
        if (!ok) return;
        await widget.provider.deleteAllNotifications();
    }
  }

  String _emptyMessage() => switch (_filter) {
        _NotifFilter.unread => 'No tienes notificaciones sin leer.',
        _NotifFilter.actionRequired =>
          'No hay avisos que requieran acción pendiente.',
        _NotifFilter.orders => 'No hay notificaciones de pedidos.',
        _NotifFilter.kycUsers => 'No hay notificaciones de KYC o usuarios.',
        _NotifFilter.all => 'No hay notificaciones.',
      };

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final errorColor = Theme.of(context).colorScheme.error;

    return AnimatedBuilder(
      animation: widget.provider,
      builder: (context, _) {
        final items = widget.provider.items;
        final existingIds = items.map((e) => e.id).toSet();
        _selectedIds.removeWhere((id) => !existingIds.contains(id));
        if (_selectedIds.isEmpty && _selectionMode && items.isEmpty) {
          _selectionMode = false;
        }
        final visible = _visible(items);
        final unread = widget.provider.unreadCount;
        final actionCount = widget.provider.pendingActionCount;
        final msgCount = items
            .where((n) => NotificationProvider.messageNotificationTypes
                .contains(n.type.trim()))
            .length;
        final selectedUnreadCount = items
            .where((n) => _selectedIds.contains(n.id) && !n.isRead)
            .length;
        final error = widget.provider.error;

        return Container(
          decoration: BoxDecoration(
            color: theme.dialogSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.borderStrong),
            boxShadow: [
              BoxShadow(
                color: theme.textPrimary.withOpacity(0.18),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Notificaciones',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: theme.textPrimary,
                              ),
                            ),
                          ),
                          if (unread > 0) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: theme.brandContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$unread',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: theme.brand,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!_selectionMode && unread > 0)
                      IconButton(
                        tooltip: 'Marcar todas como leídas ($unread)',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => widget.provider.markAllAsRead(),
                        icon: MaterialLucideIcon(
                          Icons.done_all,
                          size: 18,
                          color: theme.brand,
                        ),
                      ),
                    if (!_selectionMode && items.isNotEmpty)
                      GlassPopupMenuButton<_BulkMenuAction>(
                        tooltip: 'Más opciones',
                        icon: MaterialLucideIcon(
                          Icons.more_vert,
                          size: 18,
                          color: theme.textSecondary,
                        ),
                        onSelected: (a) => _handleBulkMenu(a, items),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: _BulkMenuAction.selectMode,
                            child: Text('Seleccionar avisos'),
                          ),
                          if (msgCount > 0)
                            PopupMenuItem(
                              value: _BulkMenuAction.deleteMessages,
                              child: Text(
                                'Eliminar avisos de mensajes ($msgCount)',
                              ),
                            ),
                          const PopupMenuItem(
                            value: _BulkMenuAction.deleteOld30,
                            child: Text('Eliminar leídas (30+ días)'),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: _BulkMenuAction.deleteAll,
                            child: Text(
                              'Eliminar todas (${items.length})',
                              style: TextStyle(
                                color: errorColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    IconButton(
                      tooltip: 'Cerrar notificaciones',
                      onPressed: widget.onClose,
                      icon: MaterialLucideIcon(
                        Icons.close,
                        size: 18,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!_selectionMode && unread > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => widget.provider.markAllAsRead(),
                      style: TextButton.styleFrom(
                        foregroundColor: theme.brand,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const MaterialLucideIcon(Icons.done_all, size: 15),
                      label: Text(
                        'Marcar todas como leídas ($unread)',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              if (_selectionMode)
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                  decoration: BoxDecoration(
                    color: theme.brandContainer,
                    border: Border(
                      top: BorderSide(color: theme.borderSubtle),
                      bottom: BorderSide(color: theme.borderSubtle),
                    ),
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text(
                        '${_selectedIds.length} '
                        '${_selectedIds.length == 1 ? 'seleccionada' : 'seleccionadas'}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: theme.textPrimary,
                        ),
                      ),
                      if (selectedUnreadCount > 0)
                        TextButton(
                          onPressed: () => _markSelectedRead(items),
                          style: TextButton.styleFrom(
                            foregroundColor: theme.brand,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            'Marcar como leídas ($selectedUnreadCount)',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (_selectedIds.isNotEmpty)
                        TextButton(
                          onPressed: _deleteSelected,
                          style: TextButton.styleFrom(
                            foregroundColor: errorColor,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            'Eliminar (${_selectedIds.length})',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      IconButton(
                        tooltip: 'Cancelar selección',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        onPressed: () => setState(() {
                          _selectionMode = false;
                          _selectedIds.clear();
                        }),
                        icon: MaterialLucideIcon(
                          Icons.close,
                          size: 16,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in _availableFilters)
                      _FilterChip(
                        label: switch (f) {
                          _NotifFilter.all => 'Todas',
                          _NotifFilter.unread =>
                            unread > 0 ? 'No leídas ($unread)' : 'No leídas',
                          _NotifFilter.actionRequired => actionCount > 0
                              ? 'Requieren acción ($actionCount)'
                              : 'Requieren acción',
                          _NotifFilter.orders => 'Pedidos',
                          _NotifFilter.kycUsers => 'KYC / Usuarios',
                        },
                        selected: _filter == f,
                        onTap: () => setState(() => _filter = f),
                      ),
                  ],
                ),
              ),
              Divider(height: 1, color: theme.borderSubtle),
              Expanded(
                child: widget.provider.isLoading && items.isEmpty
                    ? Center(
                        child: SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: theme.brand,
                          ),
                        ),
                      )
                    : widget.provider.startFailed
                        ? Center(child: TextButton(
                            onPressed: widget.provider.start,
                            child: const Text('Error al cargar avisos. Reintentar'),
                          ))
                        : error != null && items.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    error,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  OutlinedButton(
                                    onPressed: () => widget.provider.reload(),
                                    child: const Text('Reintentar'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : visible.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Text(
                                    _emptyMessage(),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 4),
                                itemCount: visible.length,
                                separatorBuilder: (_, __) => Divider(
                                  height: 1,
                                  color: theme.borderSubtle,
                                ),
                                itemBuilder: (context, index) {
                                  final n = visible[index];
                                  return _NotifRow(
                                    notification: n,
                                    when: _whenText(n.createdAt),
                                    avatarBg: _avatarBg(
                                      n.type,
                                      theme,
                                      errorColor,
                                    ),
                                    glyph: _avatarGlyph(n.type),
                                    actionRequired:
                                        widget.provider.isActionRequired(n.id),
                                    selectionMode: _selectionMode,
                                    selected: _selectedIds.contains(n.id),
                                    onTap: () async {
                                      if (_selectionMode) {
                                        _toggleSelected(n.id);
                                        return;
                                      }
                                      await widget.provider.handleTap(n);
                                      if (!context.mounted) return;
                                      widget.onClose();
                                    },
                                    onMarkRead: () =>
                                        widget.provider.markAsRead(n.id),
                                    onStartSelect: () {
                                      setState(() {
                                        _selectionMode = true;
                                        _selectedIds.add(n.id);
                                      });
                                    },
                                    onDelete: () =>
                                        widget.provider.deleteNotification(n.id),
                                  );
                                },
                              ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Material(
      color: selected ? theme.brandContainer : theme.surfaceSubtle,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        focusColor: theme.brand.withOpacity(0.16),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? theme.brand : theme.borderSubtle,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: selected ? theme.brand : theme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _NotifRow extends StatelessWidget {
  const _NotifRow({
    required this.notification,
    required this.when,
    required this.avatarBg,
    required this.glyph,
    required this.actionRequired,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onMarkRead,
    required this.onStartSelect,
    required this.onDelete,
  });

  final InAppNotificationModel notification;
  final String when;
  final Color avatarBg;
  final LucideGlyph glyph;
  final bool actionRequired;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onMarkRead;
  final VoidCallback onStartSelect;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    final n = notification;
    return Material(
      color: selected
          ? theme.brandContainer.withOpacity(0.75)
          : (n.isRead ? theme.dialogSurface : theme.surfaceSubtle),
      child: InkWell(
        onTap: onTap,
        focusColor: theme.brand.withOpacity(0.14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selectionMode)
                SizedBox(
                  width: 32,
                  height: 32,
                  child: Checkbox(
                    value: selected,
                    onChanged: (_) => onTap(),
                  ),
                )
              else
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: avatarBg,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: LucideIcon(
                    glyph,
                    size: 15,
                    color: theme.surfaceCard,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (!n.isRead)
                          Container(
                            width: 7,
                            height: 7,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: theme.brand,
                              shape: BoxShape.circle,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            n.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  n.isRead ? FontWeight.w600 : FontWeight.w800,
                              color: theme.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      n.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.3,
                        color: theme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          when,
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.textMuted,
                          ),
                        ),
                        if (actionRequired) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.warningBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Pendiente',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: theme.warningFg,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (!selectionMode)
                GlassPopupMenuButton<_RowMenuAction>(
                  tooltip: 'Acciones del aviso',
                  padding: EdgeInsets.zero,
                  icon: MaterialLucideIcon(
                    Icons.more_vert,
                    size: 16,
                    color: theme.textSecondary,
                  ),
                  onSelected: (action) {
                    switch (action) {
                      case _RowMenuAction.markRead:
                        onMarkRead();
                      case _RowMenuAction.select:
                        onStartSelect();
                      case _RowMenuAction.delete:
                        onDelete();
                    }
                  },
                  itemBuilder: (_) => [
                    if (!n.isRead)
                      const PopupMenuItem(
                        value: _RowMenuAction.markRead,
                        child: Text('Marcar como leída'),
                      ),
                    const PopupMenuItem(
                      value: _RowMenuAction.select,
                      child: Text('Seleccionar'),
                    ),
                    PopupMenuItem(
                      value: _RowMenuAction.delete,
                      child: Text(
                        'Eliminar',
                        style: TextStyle(
                          color: errorColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
