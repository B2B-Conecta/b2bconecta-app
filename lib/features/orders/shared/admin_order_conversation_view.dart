import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/mobile_chat_widgets.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_thread.dart';
import 'package:motolink_pro_app/features/orders/shared/order_motolink_thread_section.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_message_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Logo visible en cabecera Admin según la contraparte del hilo activo.
String? adminOrderChatLogoForThread(OrderChatThread thread) {
  if (thread.counterpartRole == 'importador') {
    return thread.lines.firstOrNull?.ownerLogoStoragePath;
  }
  return thread.lines.firstOrNull?.aliadoLogoStoragePath;
}

/// Pastillas «Minorista» / «Mayorista(s)» y selector por proveedor reutilizables
/// en Centro de Mensajes (Web y Móvil), chat móvil desde Pedidos y chat flotante Web.
class AdminOrderChannelSelector extends StatelessWidget {
  const AdminOrderChannelSelector({
    super.key,
    required this.orderRow,
    required this.selectedPill,
    required this.activeThread,
    required this.unreadForThread,
    required this.onSelectPill,
    required this.onSelectSupplier,
    this.mobile = false,
    this.compact = false,
  });

  final AdminOrderChatRow orderRow;
  final AdminChatAudiencePill selectedPill;
  final OrderChatThread activeThread;
  final int Function(OrderChatThread thread) unreadForThread;
  final ValueChanged<AdminChatAudiencePill> onSelectPill;
  final ValueChanged<OrderChatThread> onSelectSupplier;
  final bool mobile;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final minoristaUnread = unreadForThread(orderRow.retailerThread);
    final mayoristasUnread = orderRow.supplierThreads.fold<int>(
      0,
      (sum, s) => sum + unreadForThread(s),
    );
    final showSuppliers = selectedPill == AdminChatAudiencePill.mayoristas &&
        orderRow.hasMultipleSuppliers;

    return Container(
      color: compact ? null : (mobile ? theme.surfaceCard : null),
      padding: compact
          ? const EdgeInsets.fromLTRB(12, 8, 12, 8)
          : mobile
              ? const EdgeInsets.fromLTRB(12, 6, 12, 10)
              : const EdgeInsets.fromLTRB(14, 2, 14, 10),
      decoration: compact
          ? BoxDecoration(
              color: theme.surfaceCard,
              border: Border(
                bottom: BorderSide(color: theme.borderSubtle),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (orderRow.hasRetailerThread)
                _channelPill(
                  context: context,
                  theme: theme,
                  label: orderRow.retailerPillLabel,
                  selected: selectedPill == AdminChatAudiencePill.minoristas,
                  isMayorista: false,
                  unread: minoristaUnread,
                  onTap: () => onSelectPill(AdminChatAudiencePill.minoristas),
                ),
              if (orderRow.supplierThreads.isNotEmpty)
                _channelPill(
                  context: context,
                  theme: theme,
                  label: orderRow.supplierPillLabel,
                  selected: selectedPill == AdminChatAudiencePill.mayoristas,
                  isMayorista: true,
                  unread: mayoristasUnread,
                  onTap: () => onSelectPill(AdminChatAudiencePill.mayoristas),
                ),
            ],
          ),
          if (showSuppliers) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final supplier in orderRow.supplierThreads)
                  _supplierChip(
                    context: context,
                    theme: theme,
                    supplier: supplier,
                    selected:
                        supplier.counterpartId == activeThread.counterpartId,
                    unread: unreadForThread(supplier),
                    onTap: () => onSelectSupplier(supplier),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _channelPill({
    required BuildContext context,
    required B2BThemeExtension theme,
    required String label,
    required bool selected,
    required bool isMayorista,
    required int unread,
    required VoidCallback onTap,
  }) {
    final accentFg = theme.brand;
    final accentBg = theme.brandContainer;
    final radius = BorderRadius.circular(999);

    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: '$label${selected ? ', seleccionado' : ''}',
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            constraints: BoxConstraints(
              minHeight: compact ? 32 : (mobile ? 36 : 34),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 12,
              vertical: compact ? 5 : 6,
            ),
            decoration: BoxDecoration(
              color: selected ? accentBg : theme.surfaceSubtle,
              borderRadius: radius,
              border: Border.all(
                color: selected ? accentFg : theme.borderSubtle,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected)
                  MaterialLucideIcon(
                    Icons.check_circle_rounded,
                    size: 14,
                    color: accentFg,
                  )
                else
                  LucideIcon(
                    isMayorista ? LucideGlyph.building2 : LucideGlyph.store,
                    size: 14,
                    color: theme.textSecondary,
                  ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: compact ? 12 : 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? accentFg : theme.textPrimary,
                  ),
                ),
                if (unread > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: selected ? accentFg : theme.borderStrong,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      unread > 99 ? '99+' : '$unread',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? Theme.of(context).colorScheme.onPrimary
                            : theme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _supplierChip({
    required BuildContext context,
    required B2BThemeExtension theme,
    required OrderChatThread supplier,
    required bool selected,
    required int unread,
    required VoidCallback onTap,
  }) {
    final radius = BorderRadius.circular(10);
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: '${supplier.counterpartName}${selected ? ', seleccionado' : ''}',
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: selected ? theme.brandContainer : theme.surfaceSubtle,
              borderRadius: radius,
              border: Border.all(
                color: selected ? theme.brand : theme.borderSubtle,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  MaterialLucideIcon(
                    Icons.check_rounded,
                    size: 13,
                    color: theme.brand,
                  ),
                  const SizedBox(width: 4),
                ],
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: compact ? 180 : 220),
                  child: Text(
                    supplier.counterpartName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? theme.brand : theme.textPrimary,
                    ),
                  ),
                ),
                if (unread > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: selected ? theme.brand : theme.borderStrong,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      unread > 99 ? '99+' : '$unread',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? Theme.of(context).colorScheme.onPrimary
                            : theme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Detalle de chat de pedido para Admin con selector de conversación
/// («Minorista» / «Mayorista» o «Mayoristas» + selector de proveedor).
/// Mantiene sincronizados folio, AppBar, contraparte, historial, adjuntos,
/// suscripción Realtime, no leídos y destinatario en Web y Móvil.
class AdminOrderConversationView extends StatefulWidget {
  const AdminOrderConversationView({
    super.key,
    required this.orderRow,
    required this.initialPill,
    this.initialSupplierId,
    this.launchRevision = 0,
    required this.embedded,
    this.notifications,
    required this.unreadForThread,
    required this.logoForThread,
    this.onThreadChanged,
    required this.onOpenOrder,
    this.messageLoader,
    this.siblingLinesLoader,
    this.isThreadHidden,
    this.onToggleThreadVisibility,
  });

  final AdminOrderChatRow orderRow;
  final AdminChatAudiencePill initialPill;
  final String? initialSupplierId;
  final int launchRevision;
  final bool embedded;
  final Listenable? notifications;
  final int Function(OrderChatThread thread) unreadForThread;
  final String? Function(OrderChatThread thread) logoForThread;
  final VoidCallback? onThreadChanged;
  final VoidCallback? Function(OrderChatThread thread) onOpenOrder;
  final Future<List<TransactionRequestMessageModel>> Function(
    List<String> requestIds,
    String? audience,
  )? messageLoader;
  final Future<List<TransactionRequestModel>> Function(
    String transactionRequestId,
  )? siblingLinesLoader;
  final bool Function(OrderChatThread thread)? isThreadHidden;
  final Future<void> Function(OrderChatThread thread)? onToggleThreadVisibility;

  @override
  State<AdminOrderConversationView> createState() =>
      _AdminOrderConversationViewState();
}

class _AdminOrderConversationViewState
    extends State<AdminOrderConversationView> {
  late AdminChatAudiencePill _pill;
  String? _selectedSupplierId;

  AdminChatAudiencePill _resolveEffectivePill(
    AdminOrderChatRow row,
    AdminChatAudiencePill preferred,
  ) {
    if (!row.hasRetailerThread && row.supplierThreads.isNotEmpty) {
      return AdminChatAudiencePill.mayoristas;
    }
    if (preferred == AdminChatAudiencePill.mayoristas &&
        row.supplierThreads.isEmpty &&
        row.hasRetailerThread) {
      return AdminChatAudiencePill.minoristas;
    }
    return preferred;
  }

  @override
  void initState() {
    super.initState();
    _pill = _resolveEffectivePill(widget.orderRow, widget.initialPill);
    _selectedSupplierId = _resolveInitialSupplierId(
      widget.orderRow,
      widget.initialSupplierId,
    );
  }

  String? _resolveInitialSupplierId(AdminOrderChatRow row, String? preferred) {
    final wanted = preferred?.trim();
    if (wanted != null &&
        wanted.isNotEmpty &&
        row.supplierThreads.any((s) => s.counterpartId == wanted)) {
      return wanted;
    }
    return row.supplierThreads.firstOrNull?.counterpartId;
  }

  @override
  void didUpdateWidget(covariant AdminOrderConversationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final orderChanged = oldWidget.orderRow.orderKey != widget.orderRow.orderKey;
    final launchChanged = oldWidget.launchRevision != widget.launchRevision;
    if (orderChanged || launchChanged) {
      _pill = _resolveEffectivePill(widget.orderRow, widget.initialPill);
      _selectedSupplierId = _resolveInitialSupplierId(
        widget.orderRow,
        widget.initialSupplierId,
      );
    } else {
      _pill = _resolveEffectivePill(widget.orderRow, _pill);
      if (_selectedSupplierId != null &&
          !widget.orderRow.supplierThreads
              .any((s) => s.counterpartId == _selectedSupplierId)) {
        _selectedSupplierId =
            widget.orderRow.supplierThreads.firstOrNull?.counterpartId;
      }
    }
  }

  OrderChatThread get _activeThread => widget.orderRow.threadForSelection(
        pill: _pill,
        supplierCounterpartId: _selectedSupplierId,
      );

  void _selectPill(AdminChatAudiencePill pill) {
    if (pill == _pill) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _pill = pill;
      if (pill == AdminChatAudiencePill.mayoristas &&
          (_selectedSupplierId == null ||
              !widget.orderRow.supplierThreads
                  .any((s) => s.counterpartId == _selectedSupplierId))) {
        _selectedSupplierId =
            widget.orderRow.supplierThreads.firstOrNull?.counterpartId;
      }
    });
  }

  void _selectSupplier(OrderChatThread supplier) {
    final cid = supplier.counterpartId;
    if (cid == _selectedSupplierId &&
        _pill == AdminChatAudiencePill.mayoristas) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _pill = AdminChatAudiencePill.mayoristas;
      _selectedSupplierId = cid;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.notifications ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) {
        final thread = _activeThread;
        final canReply = thread.canReply;
        final theme = B2BThemeExtension.of(context);
        final mobile =
            MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
        final openOrderAction = widget.onOpenOrder(thread);
        final roleLabel = thread.counterpartRoleLabel ??
            (_pill == AdminChatAudiencePill.mayoristas
                ? 'Mayorista'
                : 'Minorista');
        final threadHidden = widget.isThreadHidden?.call(thread) ?? false;
        final toggleVisibility = widget.onToggleThreadVisibility == null
            ? null
            : () => widget.onToggleThreadVisibility!(thread);

        if (mobile) {
          return OrderMotolinkThreadSection(
            key: ValueKey('section-${thread.threadKey}'),
            transactionRequestId: thread.primaryRequestId,
            mergedThreadRequestIds:
                thread.requestIds.length > 1 ? thread.requestIds : null,
            orderLines: thread.lines,
            lockedAudience: thread.audience,
            counterpartLabel: thread.counterpartName,
            counterpartId: thread.counterpartId,
            threadDraftKey: thread.threadKey,
            messageLoader: widget.messageLoader,
            siblingLinesLoader: widget.siblingLinesLoader,
            allowReplyAsAliado: false,
            allowReplyAsAdmin: canReply,
            allowReplyAsImportador: false,
            deliveryGrace: thread.inDeliveryGrace,
            expandMessages: true,
            onThreadChanged: widget.onThreadChanged,
            isHiddenFromInbox: threadHidden,
            onToggleInboxVisibility: toggleVisibility,
            mobileAppBarBuilder: (actions) => MobileChatAppBar(
              title: thread.counterpartName,
              subtitle: '$roleLabel · Chat del pedido',
              showAvatar: true,
              logoPath: widget.logoForThread(thread),
              actions: actions,
              automaticallyImplyLeading: !widget.embedded,
            ),
            conversationContext: MobileOrderChatCard(
              thread: thread,
              contextLabel: '$roleLabel · Chat del pedido',
              onOpenOrder: openOrderAction,
            ),
            conversationSubheader: AdminOrderChannelSelector(
              orderRow: widget.orderRow,
              selectedPill: _pill,
              activeThread: thread,
              unreadForThread: widget.unreadForThread,
              onSelectPill: _selectPill,
              onSelectSupplier: _selectSupplier,
              mobile: true,
            ),
          );
        }

        final roleBadgeBg = theme.brandContainer;
        final roleBadgeFg = theme.brand;

        return Scaffold(
          backgroundColor: theme.background,
          appBar: AppBar(
            automaticallyImplyLeading: !widget.embedded,
            backgroundColor: theme.surfaceCard,
            foregroundColor: theme.textPrimary,
            surfaceTintColor: theme.surfaceCard.withOpacity(0),
            elevation: 0,
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    thread.counterpartName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: roleBadgeBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: roleBadgeFg.withOpacity(0.32)),
                  ),
                  child: Text(
                    roleLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: roleBadgeFg,
                    ),
                  ),
                ),
              ],
            ),
          ),
          body: SafeArea(
            top: false,
            child: OrderMotolinkThreadSection(
              key: ValueKey('section-${thread.threadKey}'),
              transactionRequestId: thread.primaryRequestId,
              mergedThreadRequestIds:
                  thread.requestIds.length > 1 ? thread.requestIds : null,
              orderLines: thread.lines,
              lockedAudience: thread.audience,
              counterpartLabel: thread.counterpartName,
              counterpartId: thread.counterpartId,
              threadDraftKey: thread.threadKey,
              messageLoader: widget.messageLoader,
              siblingLinesLoader: widget.siblingLinesLoader,
              allowReplyAsAliado: false,
              allowReplyAsAdmin: canReply,
              allowReplyAsImportador: false,
              deliveryGrace: thread.inDeliveryGrace,
              expandMessages: true,
              onThreadChanged: widget.onThreadChanged,
              isHiddenFromInbox: threadHidden,
              onToggleInboxVisibility: toggleVisibility,
              conversationContext: Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${thread.reference} · ${thread.statusLabel}',
                    style: TextStyle(
                      fontSize: 13,
                      color: theme.textSecondary,
                    ),
                  ),
                  if (openOrderAction != null)
                    TextButton(
                      onPressed: openOrderAction,
                      child: const Text('Ver pedido'),
                    ),
                ],
              ),
              conversationSubheader: AdminOrderChannelSelector(
                orderRow: widget.orderRow,
                selectedPill: _pill,
                activeThread: thread,
                unreadForThread: widget.unreadForThread,
                onSelectPill: _selectPill,
                onSelectSupplier: _selectSupplier,
                mobile: false,
              ),
            ),
          ),
        );
      },
    );
  }
}
