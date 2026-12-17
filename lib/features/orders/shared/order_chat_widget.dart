import 'dart:async';

import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/notifications/notification_provider.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_conversation_view.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_thread.dart';
import 'package:motolink_pro_app/features/orders/shared/order_list_entry.dart';
import 'package:motolink_pro_app/features/orders/shared/order_motolink_thread_section.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_message_model.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

/// Host de overlay del chat flotante (escritorio / web).
class OrderFloatingChat {
  OrderFloatingChat._();

  static OverlayEntry? _entry;
  static Completer<void>? _completer;

  static bool get isOpen => _entry != null;

  static Future<void> show({
    required BuildContext context,
    required String transactionRequestId,
    List<String>? mergedThreadRequestIds,
    List<TransactionRequestModel> orderLines = const [],
    List<List<TransactionRequestModel>> supplierThreads = const [],
    int initialSupplierIndex = 0,
    String? initialAdminAudience,
    String? initialSupplierId,
    required bool allowReplyAsAliado,
    required bool allowReplyAsAdmin,
    bool allowReplyAsImportador = false,
    bool deliveryGrace = false,
    String? title,
    VoidCallback? onThreadChanged,
    bool startMinimized = false,
    void Function(BuildContext context, OrderChatThread? activeThread)?
        onOpenOrder,
    Future<List<TransactionRequestMessageModel>> Function(
      List<String> requestIds,
      String? audience,
    )? messageLoader,
    Future<List<TransactionRequestModel>> Function(
      String transactionRequestId,
    )? siblingLinesLoader,
  }) {
    close();
    final overlay = Overlay.of(context, rootOverlay: true);
    final completer = Completer<void>();
    _completer = completer;

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => Navigator(
        // The floating entry is above the page navigator. Its menus must
        // share a navigator with the chat to paint and receive taps above it.
        onGenerateRoute: (_) => _FloatingChatRoute(
          builder: (context) => OrderChatWidget(
            transactionRequestId: transactionRequestId,
            mergedThreadRequestIds: mergedThreadRequestIds,
            orderLines: orderLines,
            supplierThreads: supplierThreads,
            initialSupplierIndex: initialSupplierIndex,
            initialAdminAudience: initialAdminAudience,
            initialSupplierId: initialSupplierId,
            allowReplyAsAliado: allowReplyAsAliado,
            allowReplyAsAdmin: allowReplyAsAdmin,
            allowReplyAsImportador: allowReplyAsImportador,
            deliveryGrace: deliveryGrace,
            title: title,
            onThreadChanged: onThreadChanged,
            initiallyMinimized: startMinimized,
            onOpenOrder: onOpenOrder,
            messageLoader: messageLoader,
            siblingLinesLoader: siblingLinesLoader,
            onDismiss: () {
              close();
              NotificationProvider.active?.reload();
            },
          ),
        ),
      ),
    );
    _entry = entry;
    overlay.insert(entry);
    return completer.future;
  }

  static void close() {
    final entry = _entry;
    _entry = null;
    entry?.remove();
    final c = _completer;
    _completer = null;
    if (c != null && !c.isCompleted) c.complete();
  }
}

class _FloatingChatRoute extends OverlayRoute<void> {
  _FloatingChatRoute({required this.builder});

  final WidgetBuilder builder;

  // With no modal barrier, the order remains interactive around the chat.
  @override
  Iterable<OverlayEntry> createOverlayEntries() => [
        OverlayEntry(builder: builder),
      ];
}

/// Widget flotante minimizable del chat de pedido (`OrderChatWidget`).
class OrderChatWidget extends StatefulWidget {
  const OrderChatWidget({
    super.key,
    required this.transactionRequestId,
    required this.allowReplyAsAliado,
    required this.allowReplyAsAdmin,
    required this.onDismiss,
    this.mergedThreadRequestIds,
    this.orderLines = const [],
    this.supplierThreads = const [],
    this.initialSupplierIndex = 0,
    this.initialAdminAudience,
    this.initialSupplierId,
    this.allowReplyAsImportador = false,
    this.deliveryGrace = false,
    this.title,
    this.onThreadChanged,
    this.initiallyMinimized = false,
    this.onOpenOrder,
    this.messageLoader,
    this.siblingLinesLoader,
  });

  final String transactionRequestId;
  final List<String>? mergedThreadRequestIds;
  final List<TransactionRequestModel> orderLines;

  /// Un hilo por proveedor. Vacío: el chat usa [orderLines].
  final List<List<TransactionRequestModel>> supplierThreads;
  final int initialSupplierIndex;
  final String? initialAdminAudience;
  final String? initialSupplierId;
  final bool allowReplyAsAliado;
  final bool allowReplyAsAdmin;
  final bool allowReplyAsImportador;
  final bool deliveryGrace;
  final String? title;
  final VoidCallback? onThreadChanged;
  final VoidCallback onDismiss;
  final bool initiallyMinimized;
  final void Function(BuildContext context, OrderChatThread? activeThread)?
      onOpenOrder;
  final Future<List<TransactionRequestMessageModel>> Function(
    List<String> requestIds,
    String? audience,
  )? messageLoader;
  final Future<List<TransactionRequestModel>> Function(
    String transactionRequestId,
  )? siblingLinesLoader;

  @override
  State<OrderChatWidget> createState() => _OrderChatWidgetState();
}

class _OrderChatWidgetState extends State<OrderChatWidget> {
  late bool _minimized;
  late int _supplier;
  late AdminChatAudiencePill _adminPill;
  String? _selectedSupplierId;

  AdminOrderChatRow? get _adminOrderRow =>
      widget.allowReplyAsAdmin ? adminOrderChatRowForLines(widget.orderLines) : null;

  OrderChatThread? get _activeAdminThread => _adminOrderRow?.threadForSelection(
        pill: _adminPill,
        supplierCounterpartId: _selectedSupplierId,
      );

  @override
  void initState() {
    super.initState();
    _minimized = widget.initiallyMinimized;
    final last = widget.supplierThreads.length - 1;
    _supplier = last < 0 ? 0 : widget.initialSupplierIndex.clamp(0, last);
    _adminPill = AdminChatAudiencePill.fromAudience(
          widget.initialAdminAudience,
        ) ??
        AdminChatAudiencePill.minoristas;
    _selectedSupplierId = _resolveInitialSupplierId();
  }

  String? _resolveInitialSupplierId() {
    final row = _adminOrderRow;
    if (row == null) return null;
    final wanted = widget.initialSupplierId?.trim();
    if (wanted != null &&
        wanted.isNotEmpty &&
        row.supplierThreads.any((s) => s.counterpartId == wanted)) {
      return wanted;
    }
    return row.supplierThreads.firstOrNull?.counterpartId;
  }

  void _selectAdminPill(AdminChatAudiencePill pill) {
    if (pill == _adminPill) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _adminPill = pill;
      final row = _adminOrderRow;
      if (row != null &&
          pill == AdminChatAudiencePill.mayoristas &&
          (_selectedSupplierId == null ||
              !row.supplierThreads
                  .any((s) => s.counterpartId == _selectedSupplierId))) {
        _selectedSupplierId = row.supplierThreads.firstOrNull?.counterpartId;
      }
    });
  }

  void _selectAdminSupplier(OrderChatThread supplier) {
    final cid = supplier.counterpartId;
    if (cid == _selectedSupplierId &&
        _adminPill == AdminChatAudiencePill.mayoristas) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _adminPill = AdminChatAudiencePill.mayoristas;
      _selectedSupplierId = cid;
    });
  }

  bool get _canSwitch => _adminOrderRow == null && widget.supplierThreads.length > 1;

  List<TransactionRequestModel> get _lines {
    final adminThread = _activeAdminThread;
    if (adminThread != null) return adminThread.lines;
    if (!_canSwitch) return widget.orderLines;
    return widget.supplierThreads[_supplier];
  }

  List<String>? get _mergedIds {
    final adminThread = _activeAdminThread;
    if (adminThread != null) {
      return adminThread.requestIds.length > 1 ? adminThread.requestIds : null;
    }
    final lines = _lines;
    if (_canSwitch) {
      return lines.length > 1 ? lines.map((line) => line.id).toList() : null;
    }
    return widget.mergedThreadRequestIds;
  }

  String get _requestId {
    final adminThread = _activeAdminThread;
    if (adminThread != null) return adminThread.primaryRequestId;
    final lines = _lines;
    if (lines.isNotEmpty) return lines.first.id;
    return widget.transactionRequestId;
  }

  String get _title {
    final adminThread = _activeAdminThread;
    if (adminThread != null) {
      return 'Chat Pedido ${adminThread.reference}';
    }
    final custom = widget.title?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    if (_lines.isEmpty) return 'Chat del pedido';
    final ref = OrderListEntry(
      _lines,
      viewerRole: AppHomeRole.administrador,
    ).reference;
    return 'Chat Pedido $ref';
  }

  AppHomeRole get _viewerRole {
    if (widget.allowReplyAsAdmin) return AppHomeRole.administrador;
    if (widget.allowReplyAsImportador) return AppHomeRole.importador;
    return AppHomeRole.aliado;
  }

  String _warehouseLabel(TransactionRequestModel line) {
    final name = line.displaySupplierName.trim();
    return name.isNotEmpty ? name : 'Almacén';
  }

  String _operationalSupplier(TransactionRequestModel line) {
    final name = line.operationalSupplierName.trim();
    return name.isNotEmpty ? name : 'Mayorista';
  }

  String get _subtitle {
    final adminThread = _activeAdminThread;
    if (adminThread != null) {
      final roleLabel = adminThread.counterpartRoleLabel ??
          (_adminPill == AdminChatAudiencePill.mayoristas
              ? 'Mayorista'
              : 'Minorista');
      return '$roleLabel · ${adminThread.counterpartName}';
    }
    final lines = _lines;
    if (lines.isEmpty) {
      return switch (_viewerRole) {
        AppHomeRole.aliado => 'Almacén',
        AppHomeRole.importador => 'B2B Conecta',
        AppHomeRole.administrador => 'Minorista · Mayorista',
      };
    }
    final line = lines.first;
    final retail = line.aliadoBusinessName?.trim();
    final shop = retail != null && retail.isNotEmpty ? retail : 'Tienda';
    return switch (_viewerRole) {
      // Minorista: solo Almacén [Estado]; sin nombre comercial del proveedor.
      AppHomeRole.aliado => _warehouseLabel(line),
      // Mayorista: en pedido intermediado la contraparte operativa es B2B Conecta.
      AppHomeRole.importador => 'B2B Conecta',
      // Admin sin líneas de fila agrupada: respaldo informativo.
      AppHomeRole.administrador =>
        'Minorista · $shop\nMayorista · ${_operationalSupplier(line)}',
    };
  }

  List<String> get _supplierSwitchLabels {
    if (!_canSwitch) return const [];
    return [
      for (final group in widget.supplierThreads)
        _viewerRole == AppHomeRole.aliado
            ? _warehouseLabel(group.first)
            : _operationalSupplier(group.first),
    ];
  }

  bool get _canReply =>
      widget.allowReplyAsAliado ||
      widget.allowReplyAsAdmin ||
      widget.allowReplyAsImportador;

  List<String> get _relatedIds {
    final merged = _mergedIds;
    if (merged != null && merged.isNotEmpty) return merged;
    final lines = _lines;
    if (lines.isNotEmpty) return lines.map((e) => e.id).toList();
    return [widget.transactionRequestId];
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final bottomPad = MediaQuery.viewInsetsOf(context).bottom;
    final adminRow = _adminOrderRow;
    final activeAdminThread = _activeAdminThread;
    final fabRelatedIds = adminRow?.allRequestIds ?? _relatedIds;
    final provider = NotificationProvider.active;

    return IgnorePointer(
      ignoring: false,
      child: Stack(
        children: [
          // Sin barrier: el detalle del pedido sigue interactivo.
          Positioned(
            right: 24,
            bottom: 24 + bottomPad,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: _minimized
                  ? _Fab(
                      key: const ValueKey('fab'),
                      relatedOrderIds: fabRelatedIds,
                      onOpen: () => setState(() => _minimized = false),
                    )
                  : _Panel(
                      key: const ValueKey('panel'),
                      theme: theme,
                      title: _title,
                      subtitle: _subtitle,
                      supplierNames: _supplierSwitchLabels,
                      selectedSupplier: _supplier,
                      onSupplier: (index) => setState(() => _supplier = index),
                      relatedOrderIds: _relatedIds,
                      unreadAudience: activeAdminThread?.audience,
                      subheader: (adminRow != null && activeAdminThread != null)
                          ? ListenableBuilder(
                              listenable: provider ?? _silent,
                              builder: (context, _) =>
                                  AdminOrderChannelSelector(
                                orderRow: adminRow,
                                selectedPill: _adminPill,
                                activeThread: activeAdminThread,
                                unreadForThread: (t) =>
                                    provider?.unreadMensajeCountFor(
                                      t.requestIds,
                                      audience: t.audience,
                                    ) ??
                                    0,
                                onSelectPill: _selectAdminPill,
                                onSelectSupplier: _selectAdminSupplier,
                                compact: true,
                              ),
                            )
                          : null,
                      onMinimize: () => setState(() => _minimized = true),
                      onClose: widget.onDismiss,
                      onOpenOrder: widget.onOpenOrder == null
                          ? null
                          : () => widget.onOpenOrder!(
                                context,
                                activeAdminThread,
                              ),
                      child: OrderMotolinkThreadSection(
                        key: ValueKey<String>(
                          activeAdminThread != null
                              ? 'float-${activeAdminThread.threadKey}'
                              : 'float-${_mergedIds?.join('-') ?? _requestId}',
                        ),
                        transactionRequestId: _requestId,
                        mergedThreadRequestIds: _mergedIds,
                        orderLines: _lines,
                        lockedAudience: activeAdminThread?.audience,
                        counterpartLabel: activeAdminThread?.counterpartName,
                        counterpartId: activeAdminThread?.counterpartId,
                        threadDraftKey: activeAdminThread?.threadKey,
                        allowReplyAsAliado: widget.allowReplyAsAliado,
                        allowReplyAsAdmin: activeAdminThread != null
                            ? activeAdminThread.canReply
                            : widget.allowReplyAsAdmin,
                        allowReplyAsImportador: widget.allowReplyAsImportador,
                        deliveryGrace: activeAdminThread != null
                            ? activeAdminThread.inDeliveryGrace
                            : widget.deliveryGrace,
                        onThreadChanged: widget.onThreadChanged,
                        messageLoader: widget.messageLoader,
                        siblingLinesLoader: widget.siblingLinesLoader,
                        suppressBuiltinTitle: true,
                        suppressInlineHelp: true,
                        expandMessages: true,
                        emptyHint: _canReply
                            ? '¿Tienes una duda sobre este pedido? Escribe aquí para iniciar la conversación'
                            : null,
                        closedEmptyTitle:
                            _canReply ? null : 'Conversación finalizada',
                        closedEmptyDescription: _canReply
                            ? null
                            : 'Este pedido está cerrado y no tiene mensajes.',
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Fab extends StatelessWidget {
  const _Fab({
    super.key,
    required this.relatedOrderIds,
    required this.onOpen,
  });

  final List<String> relatedOrderIds;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final provider = NotificationProvider.active;
    return ListenableBuilder(
      listenable: provider ?? _silent,
      builder: (context, _) {
        final unread = provider?.unreadMensajeCountFor(relatedOrderIds) ?? 0;
        return Material(
          color: theme.brand,
          elevation: 8,
          shadowColor: theme.textPrimary.withOpacity(0.28),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onOpen,
            child: SizedBox(
              width: 52,
              height: 52,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  LucideIcon(
                    LucideGlyph.messageCircle,
                    size: 22,
                    color: theme.surfaceCard,
                  ),
                  if (unread > 0)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 18,
                          minHeight: 18,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.error,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: theme.surfaceCard,
                            width: 1.5,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          unread > 9 ? '9+' : '$unread',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: theme.surfaceCard,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    super.key,
    required this.theme,
    required this.title,
    required this.subtitle,
    this.supplierNames = const [],
    this.selectedSupplier = 0,
    this.onSupplier,
    required this.relatedOrderIds,
    this.unreadAudience,
    this.subheader,
    required this.onMinimize,
    required this.onClose,
    required this.child,
    this.onOpenOrder,
  });

  final B2BThemeExtension theme;
  final String title;
  final String subtitle;
  final List<String> supplierNames;
  final int selectedSupplier;
  final ValueChanged<int>? onSupplier;
  final List<String> relatedOrderIds;
  final String? unreadAudience;
  final Widget? subheader;
  final VoidCallback onMinimize;
  final VoidCallback onClose;
  final Widget child;
  final VoidCallback? onOpenOrder;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    final width = media.width < 420 ? media.width - 32.0 : 380.0;
    final height = (media.height * 0.72).clamp(420.0, 540.0);

    return Material(
      color: theme.dialogSurface,
      elevation: 16,
      shadowColor: theme.textPrimary.withOpacity(0.32),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.borderStrong),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
              decoration: BoxDecoration(
                color: theme.surfaceCard,
                border: Border(
                  bottom: BorderSide(color: theme.borderSubtle),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: theme.brandContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: LucideIcon(
                      LucideGlyph.messageCircle,
                      size: 18,
                      color: theme.brand,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: theme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: theme.textSecondary,
                          ),
                        ),
                        if (onOpenOrder != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: onOpenOrder,
                              style: TextButton.styleFrom(
                                foregroundColor: theme.brand,
                                minimumSize: const Size(0, 36),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 0),
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('Ver pedido'),
                            ),
                          ),
                        if (supplierNames.length > 1) ...[
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (var i = 0; i < supplierNames.length; i++)
                                  Padding(
                                    padding: EdgeInsets.only(
                                      right: i == supplierNames.length - 1
                                          ? 0
                                          : 6,
                                    ),
                                    child: _SupplierChatChip(
                                      label: supplierNames[i],
                                      selected: i == selectedSupplier,
                                      onTap: () => onSupplier?.call(i),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ListenableBuilder(
                    listenable: NotificationProvider.active ?? _silent,
                    builder: (context, _) {
                      final unread = NotificationProvider.active
                              ?.unreadMensajeCountFor(
                                relatedOrderIds,
                                audience: unreadAudience,
                              ) ??
                          0;
                      if (unread <= 0) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(right: 4, top: 6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.error,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            unread > 9 ? '9+' : '$unread',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: theme.surfaceCard,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: 'Minimizar',
                    onPressed: onMinimize,
                    visualDensity: VisualDensity.compact,
                    icon: LucideIcon(
                      LucideGlyph.minus,
                      size: 16,
                      color: theme.textSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: onClose,
                    visualDensity: VisualDensity.compact,
                    icon: LucideIcon(
                      LucideGlyph.close,
                      size: 16,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (subheader != null) subheader!,
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

class _SupplierChatChip extends StatelessWidget {
  const _SupplierChatChip({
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
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: selected ? theme.brand : theme.borderSubtle,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: selected ? theme.brand : theme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

final ChangeNotifier _silent = ChangeNotifier();
