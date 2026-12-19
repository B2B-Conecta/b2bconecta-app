import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'in_app_notification_model.dart';
import 'notification_provider.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

enum _ReadFilter {
  all,
  unread,
  read,
}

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

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: AnimatedBuilder(
        animation: widget.provider,
        builder: (context, _) {
          final items = widget.provider.items;
          final visible = switch (_filter) {
            _ReadFilter.unread => items.where((n) => !n.isRead).toList(),
            _ReadFilter.read => items.where((n) => n.isRead).toList(),
            _ReadFilter.all => items,
          };
          final title = _selectionMode
              ? '${_selectedIds.length} seleccionadas'
              : 'Centro de notificaciones';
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
                icon: const MaterialLucideIcon(Icons.close),
              ),
            if (widget.importer && _selectionMode && _selectedIds.isNotEmpty)
              IconButton(
                tooltip: 'Eliminar seleccionadas',
                onPressed: () => _confirmAndDeleteSelected(context),
                icon: const LucideIcon(LucideGlyph.trash2),
              )
            else if (_selectionMode && _selectedIds.isNotEmpty)
              TextButton.icon(
                onPressed: () => _confirmAndDeleteSelected(context),
                icon: MaterialLucideIcon(
                  Icons.delete_outline,
                  size: 18,
                  color: Colors.red.shade700,
                ),
                label: Text(
                  'Eliminar',
                  style: TextStyle(
                    color: Colors.red.shade700,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            if (widget.importer &&
                !_selectionMode &&
                widget.provider.unreadCount > 0)
              IconButton(
                tooltip: 'Marcar todo leído',
                onPressed: () => widget.provider.markAllAsRead(),
                icon: const MaterialLucideIcon(Icons.done_all),
              )
            else if (!_selectionMode && widget.provider.unreadCount > 0)
              TextButton(
                onPressed: () => widget.provider.markAllAsRead(),
                child: const Text('Marcar todo leído'),
              ),
            if (!_selectionMode)
              GlassPopupMenuButton<int>(
                tooltip: 'Más opciones',
                icon: const MaterialLucideIcon(Icons.more_vert),
                onSelected: (value) async {
                  if (value == 1) {
                    setState(() => _selectionMode = true);
                  } else if (value == 0) {
                    await _confirmAndDeleteAll(context);
                  } else if (value == 2) {
                    await _confirmAndDeleteMessages(context);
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
                        'Eliminar todas',
                        style: TextStyle(
                          color: Colors.red.shade700,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (items.any(
                    (n) => NotificationProvider.messageNotificationTypes
                        .contains(n.type.trim()),
                  ))
                    const PopupMenuItem<int>(
                      value: 2,
                      child: Text('Eliminar avisos de mensajes'),
                    ),
                  if (items.isNotEmpty) const PopupMenuDivider(),
                  const PopupMenuItem<int>(
                    value: 30,
                    child: Text('Eliminar viejas (30+ días)'),
                  ),
                  const PopupMenuItem<int>(
                    value: 60,
                    child: Text('Eliminar viejas (60+ días)'),
                  ),
                ],
              ),
          ];
          return SizedBox(
            height: MediaQuery.of(context).size.height * 0.72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 14, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      ...actions,
                      if (widget.importer && !_selectionMode)
                        IconButton(
                          tooltip: 'Cerrar notificaciones',
                          onPressed: () => Navigator.maybePop(context),
                          icon: const LucideIcon(LucideGlyph.close, size: 20),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Todos'),
                        selected: _filter == _ReadFilter.all,
                        onSelected: (_) =>
                            setState(() => _filter = _ReadFilter.all),
                      ),
                      ChoiceChip(
                        label: const Text('No leídos'),
                        selected: _filter == _ReadFilter.unread,
                        onSelected: (_) =>
                            setState(() => _filter = _ReadFilter.unread),
                      ),
                      ChoiceChip(
                        label: const Text('Leídos'),
                        selected: _filter == _ReadFilter.read,
                        onSelected: (_) =>
                            setState(() => _filter = _ReadFilter.read),
                      ),
                    ],
                  ),
                ),
                if (widget.provider.isLoading && items.isEmpty)
                  const Expanded(
                    child: Center(
                      child: CircularProgressIndicator(color: AppColors.brand),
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
                      child: Text(
                        'No tienes notificaciones todavía.',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      itemCount: visible.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, color: Colors.grey.shade200),
                      itemBuilder: (context, index) {
                        final n = visible[index];
                        return ListTile(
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
                                if (_selectedIds.isEmpty)
                                  _selectionMode = false;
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
                              : _typeAvatar(n),
                          title: Text(
                            n.title,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight:
                                  n.isRead ? FontWeight.w600 : FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Text(
                                n.body,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              if (_orderContextLine(n).isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  _orderContextLine(n),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Text(
                                _whenText(n.createdAt),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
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
                                        width: 9,
                                        height: 9,
                                        margin:
                                            const EdgeInsets.only(right: 10),
                                        decoration: const BoxDecoration(
                                          color: AppColors.brand,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    IconButton(
                                      tooltip: 'Eliminar',
                                      icon: MaterialLucideIcon(
                                        Icons.delete_outline_rounded,
                                        size: 21,
                                        color: Colors.red.shade700,
                                      ),
                                      onPressed: () =>
                                          _confirmAndDeleteOne(context, n.id),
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

  Widget _typeAvatar(InAppNotificationModel n) {
    final theme = B2BThemeExtension.of(context);
    final t = n.type.trim();
    late final Widget glyph;
    late final Color bg;
    switch (t) {
      case 'kyc':
        glyph = const MaterialLucideIcon(Icons.verified_user_outlined,
            color: Colors.white, size: 18);
        bg = Colors.red.shade600;
        break;
      case 'entrepreneur':
        glyph =
            const LucideIcon(LucideGlyph.rocket, color: Colors.white, size: 18);
        bg = AppColors.brand;
        break;
      case 'credito':
        glyph = const MaterialLucideIcon(Icons.account_balance_outlined,
            color: Colors.white, size: 18);
        bg = Colors.teal.shade700;
        break;
      case 'morosidad':
        glyph = const MaterialLucideIcon(Icons.warning_amber_rounded,
            color: Colors.white, size: 18);
        bg = Colors.deepOrange.shade700;
        break;
      case 'tasa_bcv':
        glyph =
            const Icon(Icons.currency_exchange, color: Colors.white, size: 18);
        bg = AppColors.brandBlue;
        break;
      case 'pago':
        glyph =
            const MaterialLucideIcon(Icons.payments_outlined, color: Colors.white, size: 18);
        bg = Colors.red.shade700;
        break;
      case 'supervision':
        glyph = const MaterialLucideIcon(Icons.admin_panel_settings_outlined,
            color: Colors.white, size: 18);
        bg = Colors.indigo.shade700;
        break;
      case 'alerta_pedido':
        glyph = MaterialLucideIcon(Icons.campaign_outlined,
            color: theme.surfaceCard, size: 18);
        bg = theme.brand;
        break;
      case 'recordatorio_mensaje':
        glyph = MaterialLucideIcon(Icons.schedule_outlined,
            color: theme.surfaceCard, size: 18);
        bg = theme.brand;
        break;
      case 'mensaje':
      case 'admin_directo':
      case 'mensaje_directo':
        glyph = const LucideIcon(LucideGlyph.messageCircle,
            color: Colors.white, size: 18);
        bg = AppColors.brandBlue;
        break;
      case 'actividad':
        glyph = const MaterialLucideIcon(Icons.notifications_active_outlined,
            color: Colors.white, size: 18);
        bg = AppColors.brandBlue;
        break;
      case 'pedido':
        glyph = const MaterialLucideIcon(Icons.local_shipping_outlined,
            color: Colors.white, size: 18);
        bg = AppColors.brand;
        break;
      case 'envio':
      case 'logistica':
        glyph = const MaterialLucideIcon(Icons.local_shipping_outlined,
            color: Colors.white, size: 18);
        bg = Colors.green.shade600;
        break;
      case 'validacion':
        glyph = const MaterialLucideIcon(Icons.fact_check_outlined,
            color: Colors.white, size: 18);
        bg = AppColors.brandBlue;
        break;
      case 'promocion':
        glyph =
            const MaterialLucideIcon(Icons.campaign_outlined, color: Colors.white, size: 18);
        bg = AppColors.brand;
        break;
      case 'inventario':
        glyph = const MaterialLucideIcon(Icons.inventory_2_outlined,
            color: Colors.white, size: 18);
        bg = AppColors.brand;
        break;
      case 'soporte':
        glyph = const LucideIcon(
          LucideGlyph.headset,
          size: 18,
          color: Colors.white,
        );
        bg = Colors.blue.shade700;
        break;
      default:
        glyph = const MaterialLucideIcon(Icons.notifications_none_outlined,
            color: Colors.white, size: 18);
        bg = AppColors.brandAccent;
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

  Future<void> _confirmAndDeleteAll(BuildContext context) async {
    final ok = await _showDeleteDialog(
      context: context,
      title: 'Eliminar todas las notificaciones',
      message:
          'Se borrarán todas las notificaciones de tu cuenta. Esta acción no se puede deshacer.',
      confirmLabel: 'Eliminar todas',
    );
    if (ok != true) return;
    await widget.provider.deleteAllNotifications();
  }

  Future<void> _confirmAndDeleteMessages(BuildContext context) async {
    final ok = await _showDeleteDialog(
      context: context,
      title: 'Eliminar avisos de mensajes',
      message:
          'Se borrarán los avisos de chats y consultas. Los de pedidos y pagos se conservan. Esta acción no se puede deshacer.',
      confirmLabel: 'Eliminar avisos',
    );
    if (ok != true) return;
    await widget.provider.deleteMessageNotifications();
  }

  Future<void> _confirmAndDeleteOld(BuildContext context, int days) async {
    final ok = await _showDeleteDialog(
      context: context,
      title: 'Eliminar notificaciones viejas',
      message:
          'Se eliminarán notificaciones leídas con más de $days días. Esta acción no se puede deshacer.',
      confirmLabel: 'Eliminar viejas',
    );
    if (ok != true) return;
    await widget.provider.deleteOldReadNotifications(olderThanDays: days);
  }

  Future<void> _confirmAndDeleteOne(BuildContext context, String id) async {
    final ok = await _showDeleteDialog(
      context: context,
      title: 'Eliminar notificación',
      message: 'Esta notificación se eliminará de forma permanente.',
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
      title: 'Eliminar seleccionadas',
      message: 'Se eliminarán $count notificaciones de forma permanente.',
      confirmLabel: 'Eliminar seleccionadas',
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
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceTinted,
        surfaceTintColor: AppColors.brandBlue.withOpacity(0.08),
        icon: const MaterialLucideIcon(
          Icons.delete_forever_rounded,
          size: 36,
          color: AppColors.brand,
        ),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          message,
          style: TextStyle(
            height: 1.35,
            color: AppColors.textSecondary,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        actions: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.brandBlue,
                    side: const BorderSide(
                        color: AppColors.brandBlue, width: 1.2),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text(
                    'Cancelar',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  icon: const MaterialLucideIcon(Icons.delete_outline_rounded, size: 20),
                  label: Text(
                    confirmLabel,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
