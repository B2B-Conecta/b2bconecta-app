import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/unified_action_dialog.dart';

import 'in_app_notification_model.dart';
import 'notification_provider.dart';

enum _ReadFilter {
  all,
  unread,
  actionRequired,
  read,
}

enum _SheetRowAction { markRead, delete }

class NotificationCenterSheet extends StatefulWidget {
  const NotificationCenterSheet({
    super.key,
    required this.provider,
    this.importer = false,
  });

  final NotificationProvider provider;
  final bool importer;

  @override
  State<NotificationCenterSheet> createState() =>
      _NotificationCenterSheetState();
}

class _NotificationCenterSheetState extends State<NotificationCenterSheet> {
  _ReadFilter _filter = _ReadFilter.all;
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  bool get _isAdmin => widget.provider.supportsActionRequiredFilter;

  String _emptyMessage() => switch (_filter) {
        _ReadFilter.unread => 'No tienes notificaciones sin leer.',
        _ReadFilter.actionRequired =>
          'No hay avisos que requieran acción pendiente.',
        _ReadFilter.read => 'No tienes notificaciones leídas.',
        _ReadFilter.all => 'No tienes notificaciones todavía.',
      };

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final errorColor = Theme.of(context).colorScheme.error;

    return SafeArea(
      top: false,
      child: AnimatedBuilder(
        animation: widget.provider,
        builder: (context, _) {
          final items = widget.provider.items;
          final existingIds = items.map((e) => e.id).toSet();
          _selectedIds.removeWhere((id) => !existingIds.contains(id));
          if (_selectedIds.isEmpty && _selectionMode && items.isEmpty) {
            _selectionMode = false;
          }

          final visible = switch (_filter) {
            _ReadFilter.unread => items.where((n) => !n.isRead).toList(),
            _ReadFilter.actionRequired => items
                .where((n) => widget.provider.isActionRequired(n.id))
                .toList(),
            _ReadFilter.read => items.where((n) => n.isRead).toList(),
            _ReadFilter.all => items,
          };

          final unreadCount = widget.provider.unreadCount;
          final actionCount = widget.provider.pendingActionCount;
          final messageCount = items
              .where((n) => NotificationProvider.messageNotificationTypes
                  .contains(n.type.trim()))
              .length;
          final selectedUnreadCount = items
              .where((n) => _selectedIds.contains(n.id) && !n.isRead)
              .length;
          final error = widget.provider.error;

          final title = _selectionMode
              ? '${_selectedIds.length} '
                  '${_selectedIds.length == 1 ? 'seleccionada' : 'seleccionadas'}'
              : 'Notificaciones';

          final actions = <Widget>[
            if (_selectionMode)
              IconButton(
                tooltip: 'Cancelar selección',
                onPressed: () {
                  setState(() {
                    _selectionMode = false;
                    _selectedIds.clear();
                  });
                },
                icon: MaterialLucideIcon(
                  Icons.close,
                  color: theme.textSecondary,
                ),
              ),
            if (!_selectionMode && unreadCount > 0)
              IconButton(
                tooltip: 'Marcar todas como leídas ($unreadCount)',
                onPressed: () => widget.provider.markAllAsRead(),
                icon: MaterialLucideIcon(
                  Icons.done_all,
                  color: theme.brand,
                ),
              ),
            if (!_selectionMode)
              GlassPopupMenuButton<int>(
                tooltip: 'Más opciones',
                icon: MaterialLucideIcon(
                  Icons.more_vert,
                  color: theme.textSecondary,
                ),
                onSelected: (value) async {
                  if (value == 1) {
                    setState(() => _selectionMode = true);
                  } else if (value == 0) {
                    await _confirmAndDeleteAll(context, items.length);
                  } else if (value == 2) {
                    await _confirmAndDeleteMessages(context, messageCount);
                  } else if (value == 30) {
                    await _confirmAndDeleteOld(context, 30);
                  } else if (value == 60) {
                    await _confirmAndDeleteOld(context, 60);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem<int>(
                    value: 1,
                    child: Text('Seleccionar notificaciones'),
                  ),
                  if (items.isNotEmpty)
                    PopupMenuItem<int>(
                      value: 0,
                      child: Text(
                        'Eliminar todas (${items.length})',
                        style: TextStyle(
                          color: errorColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (messageCount > 0)
                    PopupMenuItem<int>(
                      value: 2,
                      child: Text('Eliminar avisos de mensajes ($messageCount)'),
                    ),
                  if (items.isNotEmpty) const PopupMenuDivider(),
                  const PopupMenuItem<int>(
                    value: 30,
                    child: Text('Eliminar leídas (30+ días)'),
                  ),
                  const PopupMenuItem<int>(
                    value: 60,
                    child: Text('Eliminar leídas (60+ días)'),
                  ),
                ],
              ),
          ];

          return SizedBox(
            height: MediaQuery.of(context).size.height * 0.78,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 10, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: theme.textPrimary,
                          ),
                        ),
                      ),
                      ...actions,
                      if (widget.importer && !_selectionMode)
                        IconButton(
                          tooltip: 'Cerrar notificaciones',
                          onPressed: () => Navigator.maybePop(context),
                          icon: LucideIcon(
                            LucideGlyph.close,
                            size: 20,
                            color: theme.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (_selectionMode)
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                    decoration: BoxDecoration(
                      color: theme.brandContainer,
                      border: Border(
                        top: BorderSide(color: theme.borderSubtle),
                        bottom: BorderSide(color: theme.borderSubtle),
                      ),
                    ),
                    child: Row(
                      children: [
                        if (selectedUnreadCount > 0)
                          TextButton.icon(
                            onPressed: () => _markSelectedAsRead(items),
                            style: TextButton.styleFrom(
                              foregroundColor: theme.brand,
                            ),
                            icon: const MaterialLucideIcon(
                              Icons.done_all,
                              size: 18,
                            ),
                            label: Text(
                              'Marcar como leídas ($selectedUnreadCount)',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        const Spacer(),
                        if (_selectedIds.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => _confirmAndDeleteSelected(context),
                            style: TextButton.styleFrom(
                              foregroundColor: errorColor,
                            ),
                            icon: MaterialLucideIcon(
                              Icons.delete_outline,
                              size: 18,
                              color: errorColor,
                            ),
                            label: Text(
                              'Eliminar (${_selectedIds.length})',
                              style: TextStyle(
                                color: errorColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                Divider(height: 1, color: theme.borderSubtle),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Todas'),
                        selected: _filter == _ReadFilter.all,
                        onSelected: (_) =>
                            setState(() => _filter = _ReadFilter.all),
                      ),
                      ChoiceChip(
                        label: Text(
                          unreadCount > 0
                              ? 'No leídas ($unreadCount)'
                              : 'No leídas',
                        ),
                        selected: _filter == _ReadFilter.unread,
                        onSelected: (_) =>
                            setState(() => _filter = _ReadFilter.unread),
                      ),
                      if (_isAdmin)
                        ChoiceChip(
                          label: Text(
                            actionCount > 0
                                ? 'Requieren acción ($actionCount)'
                                : 'Requieren acción',
                          ),
                          selected: _filter == _ReadFilter.actionRequired,
                          onSelected: (_) => setState(
                            () => _filter = _ReadFilter.actionRequired,
                          ),
                        ),
                      ChoiceChip(
                        label: const Text('Leídas'),
                        selected: _filter == _ReadFilter.read,
                        onSelected: (_) =>
                            setState(() => _filter = _ReadFilter.read),
                      ),
                    ],
                  ),
                ),
                if (widget.provider.isLoading && items.isEmpty)
                  Expanded(
                    child: Center(
                      child: CircularProgressIndicator(color: theme.brand),
                    ),
                  )
                else if (error != null && items.isEmpty)
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              error,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: theme.textSecondary),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: () => widget.provider.reload(),
                              child: const Text('Reintentar'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (widget.provider.startFailed)
                  Expanded(child: Center(child: TextButton(
                    onPressed: widget.provider.start,
                    child: const Text('Error al cargar avisos. Reintentar'),
                  )))
                else if (visible.isEmpty)
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _emptyMessage(),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.textSecondary),
                        ),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      itemCount: visible.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, color: theme.borderSubtle),
                      itemBuilder: (context, index) {
                        final n = visible[index];
                        final actionRequired =
                            widget.provider.isActionRequired(n.id);
                        return ListTile(
                          tileColor: _selectedIds.contains(n.id)
                              ? theme.brandContainer.withOpacity(0.65)
                              : (n.isRead
                                  ? theme.dialogSurface
                                  : theme.surfaceSubtle),
                          onLongPress: () {
                            setState(() {
                              _selectionMode = true;
                              _selectedIds.add(n.id);
                            });
                          },
                          onTap: () async {
                            if (_selectionMode) {
                              setState(() {
                                if (_selectedIds.contains(n.id)) {
                                  _selectedIds.remove(n.id);
                                } else {
                                  _selectedIds.add(n.id);
                                }
                                if (_selectedIds.isEmpty) {
                                  _selectionMode = false;
                                }
                              });
                              return;
                            }
                            await widget.provider.handleTap(n);
                            if (!context.mounted) return;
                            Navigator.of(context).pop();
                          },
                          leading: _selectionMode
                              ? Checkbox(
                                  value: _selectedIds.contains(n.id),
                                  onChanged: (_) {
                                    setState(() {
                                      if (_selectedIds.contains(n.id)) {
                                        _selectedIds.remove(n.id);
                                      } else {
                                        _selectedIds.add(n.id);
                                      }
                                      if (_selectedIds.isEmpty) {
                                        _selectionMode = false;
                                      }
                                    });
                                  },
                                )
                              : _typeAvatar(n, theme, errorColor),
                          title: Text(
                            n.title,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight:
                                  n.isRead ? FontWeight.w600 : FontWeight.w800,
                              color: theme.textPrimary,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Text(
                                n.body,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: theme.textSecondary,
                                ),
                              ),
                              if (_orderContextLine(n).isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  _orderContextLine(n),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.textPrimary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    _whenText(n.createdAt),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: theme.textMuted,
                                    ),
                                  ),
                                  if (actionRequired)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: theme.warningBg,
                                        borderRadius:
                                            BorderRadius.circular(999),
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
                              ),
                            ],
                          ),
                          trailing: _selectionMode
                              ? null
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (!n.isRead)
                                      Container(
                                        width: 8,
                                        height: 8,
                                        margin: const EdgeInsets.only(right: 4),
                                        decoration: BoxDecoration(
                                          color: theme.brand,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    GlassPopupMenuButton<_SheetRowAction>(
                                      tooltip: 'Opciones del aviso',
                                      icon: MaterialLucideIcon(
                                        Icons.more_vert,
                                        size: 20,
                                        color: theme.textSecondary,
                                      ),
                                      onSelected: (action) async {
                                        switch (action) {
                                          case _SheetRowAction.markRead:
                                            await widget.provider
                                                .markAsRead(n.id);
                                          case _SheetRowAction.delete:
                                            await _confirmAndDeleteOne(
                                              context,
                                              n.id,
                                            );
                                        }
                                      },
                                      itemBuilder: (_) => [
                                        if (!n.isRead)
                                          const PopupMenuItem(
                                            value: _SheetRowAction.markRead,
                                            child: Text('Marcar como leída'),
                                          ),
                                        PopupMenuItem(
                                          value: _SheetRowAction.delete,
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
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _typeAvatar(
    InAppNotificationModel n,
    B2BThemeExtension theme,
    Color errorColor,
  ) {
    final t = n.type.trim();
    final fg = theme.surfaceCard;
    late final Widget glyph;
    late final Color bg;
    switch (t) {
      case 'kyc':
        glyph = MaterialLucideIcon(
          Icons.verified_user_outlined,
          color: fg,
          size: 18,
        );
        bg = errorColor;
        break;
      case 'entrepreneur':
        glyph = LucideIcon(LucideGlyph.rocket, color: fg, size: 18);
        bg = theme.brand;
        break;
      case 'credito':
        glyph = MaterialLucideIcon(
          Icons.account_balance_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.successFg;
        break;
      case 'morosidad':
      case 'incidencia_pedido':
      case 'pago_proveedor_diferencia':
        glyph = MaterialLucideIcon(
          Icons.warning_amber_rounded,
          color: fg,
          size: 18,
        );
        bg = theme.warningFg;
        break;
      case 'tasa_bcv':
        glyph = Icon(Icons.currency_exchange, color: fg, size: 18);
        bg = theme.brand;
        break;
      case 'pago':
        glyph = MaterialLucideIcon(
          Icons.payments_outlined,
          color: fg,
          size: 18,
        );
        bg = errorColor;
        break;
      case 'supervision':
        glyph = MaterialLucideIcon(
          Icons.admin_panel_settings_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.brand;
        break;
      case 'alerta_pedido':
        glyph = MaterialLucideIcon(
          Icons.campaign_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.brand;
        break;
      case 'recordatorio_mensaje':
        glyph = MaterialLucideIcon(
          Icons.schedule_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.brand;
        break;
      case 'mensaje':
      case 'admin_directo':
      case 'mensaje_directo':
        glyph = LucideIcon(LucideGlyph.messageCircle, color: fg, size: 18);
        bg = theme.brand;
        break;
      case 'actividad':
        glyph = MaterialLucideIcon(
          Icons.notifications_active_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.brand;
        break;
      case 'pedido':
        glyph = MaterialLucideIcon(
          Icons.local_shipping_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.brand;
        break;
      case 'envio':
      case 'logistica':
        glyph = MaterialLucideIcon(
          Icons.local_shipping_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.successFg;
        break;
      case 'validacion':
        glyph = MaterialLucideIcon(
          Icons.fact_check_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.brand;
        break;
      case 'promocion':
        glyph = MaterialLucideIcon(
          Icons.campaign_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.brand;
        break;
      case 'inventario':
        glyph = MaterialLucideIcon(
          Icons.inventory_2_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.brand;
        break;
      case 'soporte':
        glyph = LucideIcon(LucideGlyph.headset, size: 18, color: fg);
        bg = theme.brand;
        break;
      default:
        glyph = MaterialLucideIcon(
          Icons.notifications_none_outlined,
          color: fg,
          size: 18,
        );
        bg = theme.brand;
    }
    return CircleAvatar(
      radius: 18,
      backgroundColor: bg,
      child: glyph,
    );
  }

  String _whenText(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Ahora mismo';
    if (diff.inMinutes < 60) return 'Hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'Hace ${diff.inHours} h';
    if (diff.inDays < 7) return 'Hace ${diff.inDays} d';
    final day = dt.day.toString().padLeft(2, '0');
    final mon = dt.month.toString().padLeft(2, '0');
    final year = dt.year;
    return '$day/$mon/$year';
  }

  String _orderContextLine(InAppNotificationModel n) {
    final p = n.productName?.trim();
    // H-02: el Importador nunca ve identidad comercial de la tienda minorista.
    final a = widget.importer ? null : n.aliadoBusinessName?.trim();
    if (p != null && p.isNotEmpty && a != null && a.isNotEmpty) {
      return 'Producto: $p · Tienda minorista: $a';
    }
    if (p != null && p.isNotEmpty) return 'Producto: $p';
    if (a != null && a.isNotEmpty) return 'Tienda minorista: $a';
    return '';
  }

  Future<void> _markSelectedAsRead(List<InAppNotificationModel> all) async {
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

  Future<void> _confirmAndDeleteAll(BuildContext context, int count) async {
    if (count == 0) return;
    final ok = await _showDeleteDialog(
      context: context,
      title: 'Eliminar todas ($count)',
      message:
          'Se borrarán $count notificaciones únicamente de tu bandeja. '
          'Esta acción no se puede deshacer.',
      confirmLabel: 'Eliminar ($count)',
    );
    if (ok != true) return;
    await widget.provider.deleteAllNotifications();
  }

  Future<void> _confirmAndDeleteMessages(
    BuildContext context,
    int count,
  ) async {
    if (count == 0) return;
    final ok = await _showDeleteDialog(
      context: context,
      title: 'Eliminar avisos de mensajes ($count)',
      message:
          'Se borrarán $count avisos de chats y consultas únicamente de tu '
          'bandeja. Los pedidos y conversaciones se conservan.',
      confirmLabel: 'Eliminar ($count)',
    );
    if (ok != true) return;
    await widget.provider.deleteMessageNotifications();
  }

  Future<void> _confirmAndDeleteOld(BuildContext context, int days) async {
    final ok = await _showDeleteDialog(
      context: context,
      title: 'Eliminar leídas ($days+ días)',
      message:
          'Se eliminarán únicamente de tu bandeja las notificaciones leídas '
          'con más de $days días. Esta acción no se puede deshacer.',
      confirmLabel: 'Eliminar leídas',
    );
    if (ok != true) return;
    await widget.provider.deleteOldReadNotifications(olderThanDays: days);
  }

  Future<void> _confirmAndDeleteOne(BuildContext context, String id) async {
    final ok = await _showDeleteDialog(
      context: context,
      title: 'Eliminar notificación',
      message:
          'Esta notificación se eliminará únicamente de tu bandeja de forma permanente.',
      confirmLabel: 'Eliminar',
    );
    if (ok != true) return;
    await widget.provider.deleteNotification(id);
  }

  Future<void> _confirmAndDeleteSelected(BuildContext context) async {
    final count = _selectedIds.length;
    if (count == 0) return;
    final ok = await _showDeleteDialog(
      context: context,
      title: 'Eliminar seleccionadas ($count)',
      message:
          'Se eliminarán $count ${count == 1 ? 'notificación' : 'notificaciones'} '
          'únicamente de tu bandeja de forma permanente.',
      confirmLabel: 'Eliminar ($count)',
    );
    if (ok != true) return;
    await widget.provider.deleteNotifications(_selectedIds.toList());
    if (!mounted) return;
    setState(() {
      _selectedIds.clear();
      _selectionMode = false;
    });
  }

  Future<bool?> _showDeleteDialog({
    required BuildContext context,
    required String title,
    required String message,
    required String confirmLabel,
  }) {
    return UnifiedActionDialog.show<bool>(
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
  }
}
