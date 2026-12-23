import '../shared/order_next_step.dart';
import 'package:flutter/material.dart';
import '../../profile/app_home_role.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/b2b_data_table_shell.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import 'package:motolink_pro_app/core/widgets/aliado_home_header.dart';
import 'package:motolink_pro_app/core/widgets/b2b_header_title.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/order_card_direct_summary.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_launch.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_row.dart';

class AdminMobileOrderSummary extends StatelessWidget {
  const AdminMobileOrderSummary({
    super.key,
    required this.entry,
    this.onOpen,
    this.canCancel = false,
    this.onCancel,
  });

  final OrderListEntry entry;
  final VoidCallback? onOpen;
  final bool canCancel;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final retailer = entry.parties
        .where((party) => party.kind == OrderCardPartyKind.retailer)
        .firstOrNull;
    final supportingStyle = TextStyle(color: theme.textSecondary, fontSize: 12);
    final productCount = entry.products.length;
    final color = entry.statusColor(context);
    return Material(
      color: theme.surfaceCard,
      shape: _orderSurface(theme),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color.withOpacity(.14),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        child: Text(entry.status,
                            style: TextStyle(
                                fontSize: 11,
                                color: color,
                                fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isWebOrderListRuntime
                            ? entry.createdDateLabel
                            : entry.compactDate,
                        style: supportingStyle,
                      ),
                      if (onCancel != null) ...[
                        const SizedBox(width: 4),
                        B2bDataRowActionsMenu(
                          actions: [
                            if (onOpen != null)
                              const B2bDataRowAction(
                                id: 'view',
                                label: 'Ver detalle',
                                glyph: LucideGlyph.eye,
                              ),
                            B2bDataRowAction(
                              id: 'cancel',
                              label: 'Cancelar pedido',
                              glyph: LucideGlyph.circlePause,
                              destructive: canCancel,
                            ),
                          ],
                          onSelected: (id) {
                            if (id == 'view') onOpen?.call();
                            if (id == 'cancel') onCancel?.call();
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Row(children: [
                OrderThumbnail(entry: entry, size: 62),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        productCount > 1
                            ? '${entry.title} y ${productCount - 1} más'
                            : entry.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800),
                      ),
                      Text(entry.reference, style: supportingStyle),
                      if (onOpen != null && retailer != null)
                        Text(retailer.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: supportingStyle),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          text: '${entry.quantity} uds · ',
                          children: [
                            TextSpan(
                              text: entry.amount,
                              style: TextStyle(
                                  color: theme.textPrimary,
                                  fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                        style: supportingStyle,
                      ),
                    ],
                  ),
                ),
                if (onOpen != null) ...[
                  const SizedBox(width: 7),
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: theme.brandContainer,
                    child: LucideIcon(LucideGlyph.arrowRight,
                        size: 17, color: theme.brand),
                  ),
                ],
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

class AdminMobileOrderDetail extends StatefulWidget {
  const AdminMobileOrderDetail({
    super.key,
    required this.entry,
    required this.reference,
    required this.onBack,
    required this.onChat,
    required this.contacts,
    required this.tracking,
    required this.products,
    required this.delivery,
    required this.payment,
    required this.paymentStatus,
    required this.extras,
    required this.orderActions,
    this.step,
    this.onFocusStep,
    this.providerSelector,
    this.onCancel,
    this.onAlert,
    this.targetSection,
    this.targetSectionSerial = 0,
  });

  final OrderListEntry entry;
  final String reference;
  final VoidCallback onBack;
  final VoidCallback onChat;
  final Widget contacts;
  final Widget tracking;
  final Widget products;
  final Widget delivery;
  final Widget payment;
  final Widget orderActions;
  final OrderNextStep? step;
  final ValueChanged<OrderDestination>? onFocusStep;
  final Widget? providerSelector;
  final String paymentStatus;
  final List<Widget> extras;
  final VoidCallback? onCancel;
  final VoidCallback? onAlert;
  final OrderNotificationSection? targetSection;
  final int targetSectionSerial;

  @override
  State<AdminMobileOrderDetail> createState() => _AdminMobileOrderDetailState();
}

enum _OrderAction { manage, alert, cancel }

class _AdminMobileOrderDetailState extends State<AdminMobileOrderDetail> {
  final _trackingKey = GlobalKey();
  final _paymentKey = GlobalKey();
  final _paymentTile = ExpansionTileController();
  final _productsTile = ExpansionTileController();
  final _productsKey = GlobalKey();

  Future<void> _openStep(OrderNextStep step) async {
    final destination = step.destination;
    if (destination == null) return;
    final products = destination == OrderDestination.products;
    final tracking = destination == OrderDestination.tracking;
    if (!tracking) {
      final tile = products ? _productsTile : _paymentTile;
      if (!tile.isExpanded) {
        tile.expand();
        await WidgetsBinding.instance.endOfFrame;
        // Esperar a que el contenido pueda desplazarse dentro de la hoja.
        await Future<void>.delayed(kThemeAnimationDuration);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted ||
            widget.step?.destination != destination ||
            !tile.isExpanded) return;
      }
    }
    if (products || tracking) {
      final ctx = (products ? _productsKey : _trackingKey).currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(ctx,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic);
      }
    } else {
      widget.onFocusStep?.call(destination);
    }
  }

  @override
  void initState() {
    super.initState();
    _applyTargetSection();
  }

  @override
  void didUpdateWidget(covariant AdminMobileOrderDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.targetSection != oldWidget.targetSection ||
        widget.targetSectionSerial != oldWidget.targetSectionSerial) {
      _applyTargetSection();
    }
  }

  void _applyTargetSection() {
    final section = widget.targetSection;
    if (section == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (section) {
        case OrderNotificationSection.tracking:
          if (_trackingKey.currentContext case final ctx?) {
            Scrollable.ensureVisible(
              ctx,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              alignment: 0.06,
            );
          }
        case OrderNotificationSection.reservation:
        case OrderNotificationSection.invoice:
        case OrderNotificationSection.payment:
        case OrderNotificationSection.incidents:
          _openManagement();
        case OrderNotificationSection.chat:
          widget.onChat();
      }
    });
  }

  void _openManagement() {
    _paymentTile.expand();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_paymentKey.currentContext case final anchor?) {
        Scrollable.ensureVisible(
          anchor,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _showActions() async {
    final theme = B2BThemeExtension.of(context);
    final partyKind = widget.providerSelector == null
        ? OrderCardPartyKind.retailer
        : OrderCardPartyKind.wholesaler;
    final counterpart = widget.entry.parties
        .where((party) => party.kind == partyKind)
        .firstOrNull;
    final action = await showModalBottomSheet<_OrderAction>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: theme.dialogSurface,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const Expanded(child: _Title('Gestionar pedido', size: 22)),
                IconButton(
                  tooltip: 'Cerrar gestión',
                  onPressed: () => Navigator.pop(sheet),
                  icon: const LucideIcon(LucideGlyph.close, size: 20),
                ),
              ]),
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                elevation: 0,
                color: theme.brandContainer,
                shape: _orderSurface(theme),
                child: ListTile(
                  title: Text(
                    [
                      widget.reference,
                      if (counterpart != null) counterpart.displayName
                    ].join(' · '),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(widget.entry.status),
                ),
              ),
              _SectionSurface(children: [
                _actionTile(sheet, 'Abrir gestión del pedido',
                    LucideGlyph.clipboardList, _OrderAction.manage),
                if (widget.onAlert != null)
                  _actionTile(sheet, 'Enviar alerta', LucideGlyph.bell,
                      _OrderAction.alert),
              ]),
              if (widget.onCancel != null) ...[
                const SizedBox(height: 10),
                _SectionSurface(children: [
                  _actionTile(sheet, 'Cancelar pedido', LucideGlyph.circleX,
                      _OrderAction.cancel,
                      destructive: true),
                ]),
              ],
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case _OrderAction.manage:
        _openManagement();
      case _OrderAction.alert:
        widget.onAlert?.call();
      case _OrderAction.cancel:
        widget.onCancel?.call();
      case null:
        break;
    }
  }

  Widget _actionTile(
      BuildContext sheet, String text, LucideGlyph glyph, _OrderAction action,
      {bool destructive = false}) {
    final colors = Theme.of(sheet).colorScheme;
    final color = destructive ? colors.error : colors.onSurface;
    return ListTile(
      leading: LucideIcon(glyph, size: 21, color: color),
      title: Text(text,
          style: TextStyle(color: color, fontWeight: FontWeight.w700)),
      trailing: LucideIcon(LucideGlyph.chevronRight, size: 16, color: color),
      onTap: () => Navigator.pop(sheet, action),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final entry = widget.entry;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AliadoHomeHeader(
          collapseProgress: 0,
          identity: (_) => Row(children: [
            _headerAction(
                'Volver a pedidos', LucideGlyph.arrowLeft, widget.onBack),
            const SizedBox(width: 6),
            Expanded(
              child: B2bHeaderTitle(
                title: Text('Pedido ${widget.reference}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
          actions: [
            OrderChatIconButton(
              relatedOrderIds: entry.lines.map((line) => line.id).toList(),
              onOpen: widget.onChat,
              iconColor: Colors.white,
            ),
            _headerAction(
                'Gestionar pedido', LucideGlyph.ellipsis, _showActions),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                12, 12, 12, MediaQuery.paddingOf(context).bottom + 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.providerSelector case final selector?) ...[
                  selector,
                  const SizedBox(height: 10),
                ],
                AdminMobileOrderSummary(entry: entry),
                const SizedBox(height: 12),
                if (widget.step case final step?) ...[
                  OrderNextStepCard(
                      step: step,
                      viewer: AppHomeRole.administrador,
                      onOpen: () => _openStep(step)),
                  const SizedBox(height: 12),
                ],
                widget.orderActions,
                KeyedSubtree(key: _trackingKey, child: widget.tracking),
                const SizedBox(height: 12),
                _SectionSurface(children: [
                  _section('Productos', LucideGlyph.package, widget.products,
                      key: _productsKey,
                      controller: _productsTile,
                      subtitle:
                          '${entry.activeLines.length} ${entry.activeLines.length == 1 ? 'partida' : 'partidas'} · ${entry.quantity} uds'),
                  Divider(height: 1, color: theme.borderSubtle),
                  _section('Entrega', LucideGlyph.truck, widget.delivery,
                      subtitle: entry.activeLines.every((line) => line.customerPickup)
                          ? 'Retiro en tienda'
                          : entry.activeLines.any((line) => line.customerPickup)
                              ? 'Varias modalidades'
                              : 'Envío a la tienda'),
                  Divider(height: 1, color: theme.borderSubtle),
                  _section(
                      'Gestión del pedido',
                      LucideGlyph.clipboardList,
                      widget.payment,
                      key: _paymentKey,
                      controller: _paymentTile,
                      subtitle: widget.paymentStatus),
                  Divider(height: 1, color: theme.borderSubtle),
                  _section(
                      'Partes del pedido', LucideGlyph.users, widget.contacts,
                      subtitle: entry.parties
                          .where((party) =>
                              party.kind == OrderCardPartyKind.retailer)
                          .firstOrNull
                          ?.displayName),
                ]),
                for (final extra in widget.extras) ...[
                  const SizedBox(height: 12),
                  extra
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _headerAction(String tooltip, LucideGlyph glyph, VoidCallback onTap) =>
      IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        icon: LucideIcon(glyph, size: 21, color: Colors.white),
      );

  Widget _section(String title, LucideGlyph glyph, Widget body,
      {Key? key, String? subtitle, ExpansionTileController? controller}) {
    final theme = B2BThemeExtension.of(context);
    return ExpansionTile(
      key: key,
      controller: controller,
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: 12),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      leading: LucideIcon(glyph, size: 20, color: theme.brand),
      title: Text(title,
          style: TextStyle(
              color: theme.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700)),
      subtitle: subtitle == null
          ? null
          : Text(subtitle,
              style: TextStyle(color: theme.textSecondary, fontSize: 12)),
      children: [body],
    );
  }
}

RoundedRectangleBorder _orderSurface(B2BThemeExtension theme) =>
    RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(13),
      side: BorderSide(color: theme.borderSubtle),
    );

class _SectionSurface extends StatelessWidget {
  const _SectionSurface({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Material(
      color: theme.surfaceCard,
      shape: _orderSurface(theme),
      clipBehavior: Clip.antiAlias,
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.label, {this.size = 17});

  final String label;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(label,
            style: TextStyle(fontSize: size, fontWeight: FontWeight.w800)),
      );
}
