import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'order_chat_access.dart';
import 'order_postventa_chat_card.dart';
import 'order_reservation_proposal.dart';
import 'order_reservation_proposal_chat_card.dart';
import 'mobile_postventa_context.dart';
import 'mobile_order_action_widgets.dart';
import 'order_return_rules.dart';
import 'order_message_attachment.dart';
import 'order_message_audience.dart';
import 'orders_service.dart';
import 'transaction_request_model.dart';
import 'order_message_media.dart';
import 'order_message_pick.dart';
import 'transaction_request_message_model.dart';
import 'package:motolink_pro_app/core/data/jwt_clock_skew.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/chat_conversation_widgets.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'order_card_collapsible_layout.dart';
import 'package:motolink_pro_app/features/inventory/product_images.dart';

enum _ChatAction { refresh, help, toggleInboxVisibility }

enum _ChatAttachment { photoCamera, photoGallery, videoCamera, videoGallery }

/// Filtra las líneas de un mismo carrito/pedido para conservar únicamente las
/// partidas autorizadas para el hilo `(pedido, canal, contraparte)`:
/// - Admin + `admin_aliado`: todas las líneas del pedido de ese minorista.
/// - Admin + `admin_importador`: todas las líneas del pedido de ese proveedor.
/// - Aliado / Importador: todas las líneas del pedido de ese proveedor.
List<TransactionRequestModel> scopeAuthorizedOrderLinesForThread({
  required List<TransactionRequestModel> allOrderLines,
  required List<TransactionRequestModel> anchorLines,
  required AppHomeRole viewerRole,
  String? audience,
  String? counterpartId,
}) {
  if (allOrderLines.isEmpty) return anchorLines;
  final aud = audience?.trim();
  final cid = counterpartId?.trim();

  if (viewerRole == AppHomeRole.administrador) {
    if (aud == OrderMessageAudience.adminImportador) {
      final targetOwner = (cid != null && cid.isNotEmpty)
          ? cid
          : anchorLines
              .map((l) => l.ownerId.trim())
              .where((id) => id.isNotEmpty)
              .firstOrNull;
      if (targetOwner == null || targetOwner.isEmpty) return allOrderLines;
      final scoped = allOrderLines
          .where((l) => l.ownerId.trim() == targetOwner)
          .toList();
      return scoped.isNotEmpty ? scoped : anchorLines;
    }
    // Canal Admin ↔ Minorista (`admin_aliado`): incluye todas las partidas del
    // pedido pertenecientes al mismo minorista aunque provengan de varios proveedores.
    final targetAliado = (cid != null && cid.isNotEmpty)
        ? cid
        : anchorLines
            .map((l) => l.aliadoId.trim())
            .where((id) => id.isNotEmpty)
            .firstOrNull;
    if (targetAliado == null || targetAliado.isEmpty) return allOrderLines;
    final scoped = allOrderLines
        .where((l) => l.aliadoId.trim() == targetAliado)
        .toList();
    return scoped.isNotEmpty ? scoped : anchorLines;
  }

  // Minorista (Aliado): comparte exactamente el mismo alcance que Admin en
  // `admin_aliado` — todas las líneas del pedido de ese minorista sin importar
  // desde qué almacén abra el chat.
  if (viewerRole == AppHomeRole.aliado) {
    final targetAliado = anchorLines
        .map((l) => l.aliadoId.trim())
        .where((id) => id.isNotEmpty)
        .firstOrNull;
    if (targetAliado == null || targetAliado.isEmpty) return allOrderLines;
    final scoped = allOrderLines
        .where((l) => l.aliadoId.trim() == targetAliado)
        .toList();
    return scoped.isNotEmpty ? scoped : anchorLines;
  }

  // Importador: estrictamente aislado a su propio almacén dentro del pedido.
  final targetOwner = anchorLines
      .map((l) => l.ownerId.trim())
      .where((id) => id.isNotEmpty)
      .firstOrNull;
  if (targetOwner == null || targetOwner.isEmpty) return allOrderLines;
  final scoped =
      allOrderLines.where((l) => l.ownerId.trim() == targetOwner).toList();
  return scoped.isNotEmpty ? scoped : anchorLines;
}

/// Resuelve el autor visible de una burbuja de chat usando todos los datos
/// disponibles del mensaje (`authorRole`, `authorId`, `transactionRequestId`,
/// `audience`) y las líneas del pedido, preservando la privacidad en Aliado/Importador.
String? resolveOrderChatBubbleAuthor({
  required TransactionRequestMessageModel message,
  required List<TransactionRequestModel> orderLines,
  required AppHomeRole viewerRole,
  required bool mine,
  required bool desktop,
  String? counterpartLabel,
}) {
  final authorId = message.authorId.trim();
  final msgRequestId = message.transactionRequestId.trim();

  TransactionRequestModel? exactLine;
  TransactionRequestModel? authorOwnerLine;
  TransactionRequestModel? authorAliadoLine;
  for (final line in orderLines) {
    if (exactLine == null &&
        msgRequestId.isNotEmpty &&
        line.id.trim() == msgRequestId) {
      exactLine = line;
    }
    if (authorOwnerLine == null &&
        authorId.isNotEmpty &&
        line.ownerId.trim() == authorId) {
      authorOwnerLine = line;
    }
    if (authorAliadoLine == null &&
        authorId.isNotEmpty &&
        line.aliadoId.trim() == authorId) {
      authorAliadoLine = line;
    }
  }

  // 1. Determinar rol canónico del remitente combinando role, authorId y canal.
  String? senderRole;
  if (message.isFromAdmin) {
    senderRole = 'administrador';
  } else if (message.isFromImportador) {
    senderRole = 'importador';
  } else if (message.isFromAliado) {
    senderRole = 'aliado';
  } else if (authorOwnerLine != null) {
    senderRole = 'importador';
  } else if (authorAliadoLine != null) {
    senderRole = 'aliado';
  } else if (!mine &&
      message.audience == OrderMessageAudience.adminImportador) {
    senderRole = 'importador';
  } else if (!mine && message.audience == OrderMessageAudience.adminAliado) {
    senderRole = 'aliado';
  }

  String supplierOperationalName() {
    final candidateLine = authorOwnerLine ??
        exactLine ??
        (orderLines.isNotEmpty ? orderLines.first : null);
    final raw = candidateLine?.operationalSupplierName.trim() ?? '';
    if (raw.isNotEmpty) return raw;
    if (message.audience == OrderMessageAudience.adminImportador) {
      final cp = counterpartLabel?.trim() ?? '';
      if (cp.isNotEmpty) return cp;
    }
    return '';
  }

  String retailerBusinessName() {
    final candidateLine = authorAliadoLine ??
        exactLine ??
        (orderLines.isNotEmpty ? orderLines.first : null);
    final raw = candidateLine?.aliadoBusinessName?.trim() ?? '';
    if (raw.isNotEmpty) return raw;
    if (message.audience == OrderMessageAudience.adminAliado) {
      final cp = counterpartLabel?.trim() ?? '';
      if (cp.isNotEmpty) return cp;
    }
    return '';
  }

  switch (viewerRole) {
    case AppHomeRole.administrador:
      if (senderRole == 'administrador') return 'B2B Conecta';
      if (senderRole == 'importador') {
        final name = supplierOperationalName();
        if (name.isEmpty || name.toLowerCase() == 'importador') {
          return 'Importador';
        }
        return '$name · Importador';
      }
      if (senderRole == 'aliado') {
        final name = retailerBusinessName();
        if (name.isEmpty || name.toLowerCase() == 'tienda minorista') {
          return 'Tienda minorista';
        }
        return '$name · Minorista';
      }
      return 'B2B Conecta';

    case AppHomeRole.aliado:
      if (senderRole == 'administrador') return 'B2B Conecta';
      if (senderRole == 'aliado') {
        if (!desktop) return null;
        final name = retailerBusinessName();
        return name.isNotEmpty ? name : 'Tienda minorista';
      }
      if (senderRole == 'importador') {
        // Privacidad del mayorista frente al minorista: solo almacén/estado.
        final candidateLine = authorOwnerLine ??
            exactLine ??
            (orderLines.isNotEmpty ? orderLines.first : null);
        final warehouse = candidateLine?.displaySupplierName.trim() ?? '';
        return warehouse.isNotEmpty ? warehouse : 'Almacén';
      }
      return 'B2B Conecta';

    case AppHomeRole.importador:
      if (senderRole == 'importador') {
        if (!desktop) return null;
        final name = supplierOperationalName();
        return name.isNotEmpty ? name : 'Importador';
      }
      // Privacidad del minorista frente al mayorista: siempre B2B Conecta.
      return 'B2B Conecta';
  }
}

/// Hilo de pedido intermediado: canales privados Admin↔parte + compartido opcional.
class OrderMotolinkThreadSection extends StatefulWidget {
  const OrderMotolinkThreadSection({
    super.key,
    required this.transactionRequestId,
    required this.allowReplyAsAliado,
    required this.allowReplyAsAdmin,
    this.allowReplyAsImportador = false,
    this.deliveryGrace = false,
    this.onThreadChanged,
    this.suppressBuiltinTitle = false,
    this.suppressInlineHelp = false,
    this.expandMessages = false,
    this.conversationContext,
    this.conversationSubheader,
    this.mobileAppBarBuilder,
    this.emptyHint,
    this.closedEmptyTitle,
    this.closedEmptyDescription,

    /// Varias líneas del mismo importador: vista única; inserción en [transactionRequestId].
    this.mergedThreadRequestIds,
    this.orderLines = const [],

    /// Canal privado bloqueado desde Centro de Mensajes Admin (`admin_aliado` | `admin_importador`).
    /// Cuando se define, lectura, Realtime, envío y lectura de avisos quedan acotados a ese canal.
    this.lockedAudience,

    /// Nombre visible de la contraparte para la etiqueta de destino en el compositor.
    this.counterpartLabel,

    /// Identidad estable de la contraparte (`aliado_id` o `importador_id`) para hidratar
    /// todas las partidas autorizadas del hilo sin cruzar proveedores.
    this.counterpartId,

    /// Clave estable del hilo para aislar borradores y adjuntos por conversación.
    this.threadDraftKey,

    /// Cargador inyectable opcional (p. ej. pruebas de aislamiento por canal).
    this.messageLoader,

    /// Cargador inyectable opcional de líneas hermanas del pedido (pruebas / hidratación).
    this.siblingLinesLoader,

    /// Cargador inyectable opcional de propuestas de reserva (pruebas).
    this.reservationProposalLoader,

    /// Manejador inyectable opcional de respuesta a propuesta de reserva (pruebas).
    this.onRespondReservationProposal,

    /// Visibilidad por usuario en el Centro de Mensajes («Quitar de mi bandeja» / «Restaurar»).
    this.isHiddenFromInbox = false,
    this.onToggleInboxVisibility,
  });

  final String transactionRequestId;
  final bool allowReplyAsAliado;
  final bool allowReplyAsAdmin;
  final bool allowReplyAsImportador;

  /// Pedido ya recibido: el composer sigue abierto dentro de los 7 días.
  final bool deliveryGrace;

  /// Varios ids de `transaction_requests` (mismo importador en un carrito): se listan mensajes juntos.
  final List<String>? mergedThreadRequestIds;

  /// Líneas del pedido, para la foto y la decisión del reporte en el chat.
  final List<TransactionRequestModel> orderLines;

  /// Canal privado bloqueado para Admin (lectura + envío en el mismo canal).
  final String? lockedAudience;

  /// Negocio destino para mostrar «Mensaje privado a …».
  final String? counterpartLabel;

  /// Identidad de contraparte (`aliado_id` / `importador_id`) del hilo activo.
  final String? counterpartId;

  /// Clave estable para aislar el borrador de texto y adjuntos del hilo activo.
  final String? threadDraftKey;

  /// Cargador inyectable opcional (solo pruebas).
  final Future<List<TransactionRequestMessageModel>> Function(
    List<String> requestIds,
    String? audience,
  )? messageLoader;

  /// Cargador inyectable opcional de líneas hermanas del pedido.
  final Future<List<TransactionRequestModel>> Function(
    String transactionRequestId,
  )? siblingLinesLoader;

  /// Cargador inyectable opcional de propuestas de reserva (solo pruebas).
  final Future<List<OrderReservationProposal>> Function(
    List<String> proposalIds,
    List<String> requestIds,
  )? reservationProposalLoader;

  /// Manejador inyectable opcional de respuesta de reserva (solo pruebas).
  final Future<void> Function(
    String proposalId,
    String decision,
    String? motivo,
  )? onRespondReservationProposal;

  /// Limpia borradores en memoria (útil en pruebas).
  @visibleForTesting
  static void clearSavedDrafts() => _OrderMotolinkThreadSectionState._drafts.clear();

  /// Limpia adjuntos preparados en memoria (útil en pruebas).
  @visibleForTesting
  static void clearSavedAttachments() =>
      _OrderMotolinkThreadSectionState._attachments.clear();

  /// Nuevo mensaje (Realtime) u operaciones en el hilo: refresca la ficha del pedido.
  final VoidCallback? onThreadChanged;

  /// Cuando el padre ya mostró el título de sección (p. ej. carrito multi‑línea).
  final bool suppressBuiltinTitle;

  /// La ayuda va en el icono ℹ️ del bloque colapsable padre.
  final bool suppressInlineHelp;

  /// La lista de mensajes ocupa el alto libre y el campo queda abajo.
  final bool expandMessages;
  final Widget? conversationContext;

  /// Bloque opcional debajo del contexto/«Ver pedido» y antes del historial (p. ej. pastillas Admin).
  final Widget? conversationSubheader;

  /// Full-screen mobile chat places its existing actions in the app bar.
  final PreferredSizeWidget Function(List<Widget> actions)? mobileAppBarBuilder;

  /// Texto cuando todavía no hay mensajes y se puede responder.
  final String? emptyHint;

  /// Título del estado vacío cuando el hilo ya no admite respuesta (solo web).
  final String? closedEmptyTitle;

  /// Descripción del estado vacío cuando el hilo ya no admite respuesta.
  final String? closedEmptyDescription;

  final bool isHiddenFromInbox;
  final Future<void> Function()? onToggleInboxVisibility;

  @override
  State<OrderMotolinkThreadSection> createState() =>
      _OrderMotolinkThreadSectionState();
}

class _OrderMotolinkThreadSectionState
    extends State<OrderMotolinkThreadSection> {
  static final Map<String, String> _drafts = <String, String>{};
  static final Map<String, PreparedOrderAttachment> _attachments =
      <String, PreparedOrderAttachment>{};

  final _ctrl = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  List<TransactionRequestMessageModel> _items = [];
  bool _loading = true;
  bool _sending = false;
  bool _pickingAttachment = false;
  String? _error;
  final List<RealtimeChannel> _messageChannels = [];
  final Set<String> _resolvedRequestIds = {};
  String? _resolvingRequestId;
  Map<String, OrderReservationProposal> _reservationProposalsById = const {};
  String? _activeReservationProposalId;
  String? _respondingProposalId;
  int _postventaRevision = 0;
  int _loadGeneration = 0;
  bool _restoringDraft = false;

  /// Líneas e IDs autorizados efectivos del hilo (se hidratan automáticamente
  /// con todas las partidas del pedido/contraparte para no perder historial si
  /// la ficha se abrió desde una pestaña con solo un subconjunto de líneas).
  late List<TransactionRequestModel> _effectiveOrderLines =
      List<TransactionRequestModel>.of(widget.orderLines);
  late List<String> _effectiveRequestIds = _initialRequestIds();
  bool _hydratedSiblings = false;

  /// Solo admin cuando no viene [lockedAudience] (chat embebido en ficha).
  late String _adminAudience = _initialAudience();

  PreparedOrderAttachment? get _attachment => _attachments[_draftKey];

  set _attachment(PreparedOrderAttachment? value) {
    final key = _draftKey;
    if (value == null) {
      _attachments.remove(key);
    } else {
      _attachments[key] = value;
    }
  }

  AppHomeRole get _viewerRole {
    if (widget.allowReplyAsAdmin) return AppHomeRole.administrador;
    if (widget.allowReplyAsImportador) return AppHomeRole.importador;
    return AppHomeRole.aliado;
  }

  List<String> _initialRequestIds() {
    final out = <String>[];
    final seen = <String>{};
    void add(String id) {
      final t = id.trim();
      if (t.isNotEmpty && seen.add(t)) out.add(t);
    }

    if (widget.mergedThreadRequestIds != null) {
      for (final id in widget.mergedThreadRequestIds!) {
        add(id);
      }
    }
    for (final line in widget.orderLines) {
      add(line.id);
    }
    add(widget.transactionRequestId);
    return out;
  }

  void _resetEffectiveThreadLines() {
    _effectiveOrderLines = List<TransactionRequestModel>.of(widget.orderLines);
    _effectiveRequestIds = _initialRequestIds();
    _hydratedSiblings = false;
  }

  String _initialAudience() {
    final locked = widget.lockedAudience?.trim();
    if (locked != null && OrderMessageAudience.isSelectableForCompose(locked)) {
      return locked;
    }
    return OrderMessageAudience.adminAliado;
  }

  /// Canal activo que filtra consulta, Realtime, lectura y envío.
  String? get _effectiveAudience {
    final locked = widget.lockedAudience?.trim();
    if (locked != null && locked.isNotEmpty) return locked;
    if (widget.allowReplyAsAdmin) return _adminAudience;
    return null;
  }

  String get _draftKey {
    final explicit = widget.threadDraftKey?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return '${widget.transactionRequestId}|${_effectiveAudience ?? 'default'}';
  }

  void _onDraftChanged() {
    if (_restoringDraft) return;
    final key = _draftKey;
    if (_ctrl.text.isEmpty) {
      _drafts.remove(key);
    } else {
      _drafts[key] = _ctrl.text;
    }
  }

  void _restoreDraftForCurrentKey() {
    _restoringDraft = true;
    try {
      final saved = _drafts[_draftKey] ?? '';
      _ctrl.value = TextEditingValue(
        text: saved,
        selection: TextSelection.collapsed(offset: saved.length),
      );
    } finally {
      _restoringDraft = false;
    }
  }

  bool get _usaHiloFusionado => _effectiveRequestIds.length > 1;

  @override
  void dispose() {
    _ctrl.removeListener(_onDraftChanged);
    for (final c in _messageChannels) {
      SupabaseService.unsubscribeChannel(c);
    }
    _messageChannels.clear();
    _composerFocus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _unsubscribeAll() {
    for (final c in _messageChannels) {
      SupabaseService.unsubscribeChannel(c);
    }
    _messageChannels.clear();
  }

  void _subscribeChannels() {
    _unsubscribeAll();
    final subscribedGeneration = _loadGeneration;
    final audience = _effectiveAudience;
    void onInsert() {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && subscribedGeneration == _loadGeneration) {
          _load();
          if (widget.expandMessages &&
              ModalRoute.of(context)?.isCurrent == true) {
            unawaited(_refreshReadReceipt());
          }
          widget.onThreadChanged?.call();
        }
      });
      SchedulerBinding.instance.ensureVisualUpdate();
    }

    try {
      final ids = _effectiveRequestIds;
      if (ids.length > 1) {
        _messageChannels.addAll(
          SupabaseService.subscribeToTransactionRequestMessagesMany(
            transactionRequestIds: ids,
            onInsert: onInsert,
            audience: audience,
          ),
        );
      } else {
        _messageChannels.add(
          SupabaseService.subscribeToTransactionRequestMessages(
            transactionRequestId:
                ids.isNotEmpty ? ids.first : widget.transactionRequestId,
            onInsert: onInsert,
            audience: audience,
          ),
        );
      }
    } catch (_) {
      // Realtime unavailable (e.g. uninitialized client in widget tests).
    }
  }

  Future<void> _markNotificationsReadAsync() async {
    final audience = _effectiveAudience;
    final ids = _effectiveRequestIds;
    if (ids.length > 1) {
      for (final id in ids) {
        await SupabaseService.markNotificationsReadForRelatedOrder(
          id,
          audience: audience,
        );
      }
    } else {
      await SupabaseService.markNotificationsReadForRelatedOrder(
        ids.isNotEmpty ? ids.first : widget.transactionRequestId,
        audience: audience,
      );
    }
  }

  Future<void> _refreshReadReceipt() async {
    try {
      await _markNotificationsReadAsync();
      MainShellTabController.requestNotificationsReload();
    } catch (_) {
      // A temporary receipt failure should not block message access.
    }
  }

  @override
  void initState() {
    super.initState();
    _restoreDraftForCurrentKey();
    _ctrl.addListener(_onDraftChanged);
    unawaited(_refreshReadReceipt());
    _subscribeChannels();
    _load();
  }

  @override
  void didUpdateWidget(covariant OrderMotolinkThreadSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldAudience = oldWidget.lockedAudience?.trim();
    final newAudience = widget.lockedAudience?.trim();
    final threadChanged =
        oldWidget.transactionRequestId != widget.transactionRequestId ||
            !_listEq(
              oldWidget.mergedThreadRequestIds,
              widget.mergedThreadRequestIds,
            ) ||
            oldAudience != newAudience ||
            oldWidget.counterpartId != widget.counterpartId ||
            oldWidget.threadDraftKey != widget.threadDraftKey;
    if (threadChanged) {
      if (newAudience != null &&
          OrderMessageAudience.isSelectableForCompose(newAudience)) {
        _adminAudience = newAudience;
      }
      _loadGeneration++;
      _items = [];
      _error = null;
      _resetEffectiveThreadLines();
      _restoreDraftForCurrentKey();
      _unsubscribeAll();
      _subscribeChannels();
      unawaited(_refreshReadReceipt());
      _load();
    }
  }

  void _switchInlineAdminAudience(String channel) {
    if (channel == _adminAudience || widget.lockedAudience != null) return;
    setState(() {
      _adminAudience = channel;
      _loadGeneration++;
      _items = [];
      _error = null;
      _resetEffectiveThreadLines();
    });
    _restoreDraftForCurrentKey();
    _unsubscribeAll();
    _subscribeChannels();
    unawaited(_refreshReadReceipt());
    _load();
  }

  static bool _listEq(List<String>? a, List<String>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<bool> _hydrateAuthorizedSiblingsIfNeeded(
    int gen,
    String? audience,
  ) async {
    if (_hydratedSiblings) return false;
    final loader = widget.siblingLinesLoader ??
        (widget.messageLoader == null
            ? SupabaseService.fetchCheckoutGroupLinesForTransactionRequest
            : null);
    if (loader == null) {
      _hydratedSiblings = true;
      return false;
    }
    final anchorId = widget.transactionRequestId.trim();
    if (anchorId.isEmpty) {
      _hydratedSiblings = true;
      return false;
    }
    try {
      final fetched = await loader(anchorId);
      if (!mounted || gen != _loadGeneration) return false;
      _hydratedSiblings = true;
      if (fetched.isEmpty) return false;

      final scoped = scopeAuthorizedOrderLinesForThread(
        allOrderLines: fetched,
        anchorLines: _effectiveOrderLines,
        viewerRole: _viewerRole,
        audience: audience,
        counterpartId: widget.counterpartId,
      );
      if (scoped.isEmpty) return false;

      final byId = <String, TransactionRequestModel>{
        for (final line in _effectiveOrderLines) line.id: line,
      };
      for (final line in scoped) {
        byId[line.id] = line;
      }

      final nextIds = <String>[];
      final seen = <String>{};
      for (final id in _effectiveRequestIds) {
        final t = id.trim();
        if (t.isNotEmpty && seen.add(t)) nextIds.add(t);
      }
      var discoveredNew = false;
      for (final line in scoped) {
        final t = line.id.trim();
        if (t.isNotEmpty && seen.add(t)) {
          nextIds.add(t);
          discoveredNew = true;
        }
      }

      _effectiveOrderLines = byId.values.toList();
      if (discoveredNew) {
        _effectiveRequestIds = nextIds;
      }
      return discoveredNew;
    } catch (_) {
      // Si falla la hidratación auxiliar (sin sesión o red), conservamos los IDs iniciales.
      return false;
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final gen = ++_loadGeneration;
    final audience = _effectiveAudience;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final discoveredNew =
          await _hydrateAuthorizedSiblingsIfNeeded(gen, audience);
      if (!mounted || gen != _loadGeneration) return;
      if (discoveredNew) {
        _subscribeChannels();
        unawaited(_refreshReadReceipt());
      }

      final ids = _effectiveRequestIds;
      final List<TransactionRequestMessageModel> list;
      if (widget.messageLoader != null) {
        list = await widget.messageLoader!(ids, audience);
      } else if (ids.length > 1) {
        list = await SupabaseService.fetchTransactionRequestMessagesForRequests(
          ids,
          audience: audience,
        );
      } else {
        list = await SupabaseService.fetchTransactionRequestMessages(
          ids.isNotEmpty ? ids.first : widget.transactionRequestId,
          audience: audience,
        );
      }
      if (!mounted || gen != _loadGeneration) return;
      final filtered = (audience != null && audience.isNotEmpty)
          ? list
              .where((m) =>
                  m.audience == audience ||
                  m.audience == OrderMessageAudience.shared)
              .toList()
          : list;
      final proposalIds = <String>[];
      for (final msg in filtered) {
        final parsed = OrderReservationProposalCodec.parse(msg.body);
        if (parsed != null) proposalIds.add(parsed.proposalId);
      }
      var proposalsMap = <String, OrderReservationProposal>{};
      String? activeProposalId;
      if (proposalIds.isNotEmpty ||
          audience == OrderMessageAudience.adminImportador) {
        try {
          final List<OrderReservationProposal> fetchedProposals;
          if (widget.reservationProposalLoader != null) {
            fetchedProposals = await widget.reservationProposalLoader!(
              proposalIds,
              ids,
            );
          } else {
            final firstLine = _effectiveOrderLines.isNotEmpty
                ? _effectiveOrderLines.first
                : null;
            fetchedProposals =
                await OrdersService.fetchOrderReservationProposals(
              proposalIds: proposalIds,
              anchorRequestIds: ids,
              checkoutGroupId: firstLine?.checkoutGroupId ??
                  firstLine?.originalCheckoutGroupId,
              importadorId: firstLine?.ownerId,
            );
          }
          for (final p in fetchedProposals) {
            proposalsMap[p.id] = p;
          }
          for (final p in fetchedProposals) {
            if (p.isPending) {
              activeProposalId = p.id;
              break;
            }
          }
        } catch (_) {
          // Conserva el chat funcional aunque no se puedan leer propuestas.
        }
      }
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _items = filtered;
        _reservationProposalsById = proposalsMap;
        _activeReservationProposalId = activeProposalId;
        _postventaRevision++;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _error = isJwtIssuedAtFutureError(e)
            ? 'El reloj local y Supabase no coinciden. Cierra el chat y ábrelo de nuevo en unos segundos.'
            : 'No se pudieron cargar los mensajes. Toque actualizar para reintentar.';
        _loading = false;
      });
    }
  }

  /// Línea destino al enviar: en hilos Admin fusionados responde en la última
  /// línea activa del hilo (si pertenece al conjunto autorizado) para que la
  /// contraparte reciba en su mismo chat.
  String get _targetRequestIdForSend {
    if (widget.allowReplyAsAdmin && _usaHiloFusionado && _items.isNotEmpty) {
      final lastId = _items.last.transactionRequestId.trim();
      if (lastId.isNotEmpty && _effectiveRequestIds.contains(lastId)) {
        return lastId;
      }
    }
    return widget.transactionRequestId;
  }

  String? get _replyRole {
    if (widget.allowReplyAsAliado) return 'aliado';
    if (widget.allowReplyAsAdmin) return 'administrador';
    if (widget.allowReplyAsImportador) return 'importador';
    return null;
  }

  String _friendlySendError(Object error) {
    final raw = error.toString();
    if (raw.contains('plazo') ||
        raw.contains('7 days') ||
        raw.contains('7 días')) {
      return OrderReturnRules.closedHint;
    }
    return 'No se pudo enviar. Revise su conexión e intente de nuevo.';
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    final attachment = _attachment;
    final role = _replyRole;
    if (_sending ||
        _pickingAttachment ||
        role == null ||
        (text.isEmpty && attachment == null)) {
      return;
    }

    final sendGen = _loadGeneration;
    final draftKeyAtSend = _draftKey;
    final targetRequestId = _targetRequestIdForSend;
    final hadFocus = _composerFocus.hasFocus;
    setState(() => _sending = true);
    try {
      final audience = OrderMessageAudience.normalizeForCompose(
        _effectiveAudience,
        role,
      );
      if (attachment != null) {
        await SupabaseService.sendOrderChatAttachment(
          transactionRequestId: targetRequestId,
          authorRole: role,
          body: text,
          bytes: attachment.bytes,
          fileName: attachment.fileName,
          mime: attachment.mime,
          kind: attachment.kind,
          audience: audience,
        );
      } else if (widget.allowReplyAsAliado) {
        await SupabaseService.insertTransactionRequestMessageAsAliado(
          transactionRequestId: targetRequestId,
          body: text,
        );
      } else if (widget.allowReplyAsAdmin) {
        await SupabaseService.insertTransactionRequestMessageAsAdmin(
          transactionRequestId: targetRequestId,
          body: text,
          audience: audience,
        );
      } else if (widget.allowReplyAsImportador) {
        await SupabaseService.insertTransactionRequestMessageAsImportador(
          transactionRequestId: targetRequestId,
          body: text,
        );
      }
      _drafts.remove(draftKeyAtSend);
      _attachments.remove(draftKeyAtSend);
      if (!mounted || sendGen != _loadGeneration) return;
      _restoringDraft = true;
      _ctrl.clear();
      _restoringDraft = false;
      setState(() {});
      await _load();
      if (mounted && sendGen == _loadGeneration) {
        widget.onThreadChanged?.call();
      }
    } on OrderMessageLimitException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlySendError(e))),
      );
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        if (hadFocus && sendGen == _loadGeneration) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && sendGen == _loadGeneration) {
              _composerFocus.requestFocus();
            }
          });
        }
      }
    }
  }

  Future<void> _pickAttachment({
    required bool video,
    required bool camera,
  }) async {
    if (_sending || _pickingAttachment || _replyRole == null) return;
    final requestId = widget.transactionRequestId;
    final pickDraftKey = _draftKey;
    final pickGen = _loadGeneration;
    setState(() => _pickingAttachment = true);
    try {
      final prepared = video
          ? await prepareOrderChatVideo(fromCamera: camera)
          : await prepareOrderChatImage(fromCamera: camera);
      if (mounted &&
          prepared != null &&
          pickGen == _loadGeneration &&
          pickDraftKey == _draftKey &&
          requestId == widget.transactionRequestId) {
        setState(() => _attachment = prepared);
      }
    } on OrderMessageLimitException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo adjuntar el archivo.')),
      );
    } finally {
      if (mounted) setState(() => _pickingAttachment = false);
    }
  }

  TransactionRequestModel? _lineForMessage(
    TransactionRequestMessageModel message,
    ParsedReturnRequest data,
  ) {
    for (final line in _effectiveOrderLines) {
      if (line.id == message.transactionRequestId) return line;
    }
    final name = data.productName.trim().toLowerCase();
    if (name.isEmpty) return null;
    for (final line in _effectiveOrderLines) {
      final product = (line.productName ?? '').trim().toLowerCase();
      if (product == name) return line;
    }
    return null;
  }

  Future<void> _resolveReturn(
    TransactionRequestModel line,
    String resolution,
    String? note,
  ) async {
    setState(() => _resolvingRequestId = line.id);
    try {
      await OrdersService.resolveOrderPostventaCaso(
        transactionRequestId: line.id,
        resolution: resolution,
        note: note,
      );
      if (!mounted) return;
      setState(() => _resolvedRequestIds.add(line.id));
      await _load();
      widget.onThreadChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Acuerdo registrado en el chat.')),
      );
    } catch (e) {
      if (!mounted) return;
      final raw = e.toString();
      final message =
          RegExp(r'message:\s*([^,\n]+)').firstMatch(raw)?.group(1)?.trim() ??
              'No se pudo registrar el acuerdo.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _resolvingRequestId = null);
    }
  }

  Future<void> _respondReservationProposal(
    String proposalId,
    String decision,
    String? motivo,
  ) async {
    if (_respondingProposalId != null) return;
    setState(() => _respondingProposalId = proposalId);
    try {
      if (widget.onRespondReservationProposal != null) {
        await widget.onRespondReservationProposal!(proposalId, decision, motivo);
      } else {
        await SupabaseService.importadorRespondeReservaPropuesta(
          proposalId: proposalId,
          decision: decision,
          motivo: motivo,
        );
      }
      OrderReservationSync.notifyChanged();
      widget.onThreadChanged?.call();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            decision == OrderReservationProposalStatus.aceptada
                ? 'Reserva aceptada. La fecha quedó bloqueada.'
                : 'Propuesta rechazada. B2B Conecta podrá proponer otra fecha.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final raw = e.toString();
      final message =
          RegExp(r'message:\s*([^,\n]+)').firstMatch(raw)?.group(1)?.trim() ??
              RegExp(r'Exception:\s*(.+)').firstMatch(raw)?.group(1)?.trim() ??
              'No se pudo registrar la respuesta de la reserva.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
      await _load();
    } finally {
      if (mounted) setState(() => _respondingProposalId = null);
    }
  }

  Widget _messageTile(String? uid, int i) {
    final m = _items[i];
    final request = OrderReturnRules.parseReturnRequestMessage(m.body);
    final reservationCard = request == null
        ? OrderReservationProposalCodec.parse(m.body)
        : null;
    final line = request == null ? null : _lineForMessage(m, request);
    final isCurrentUser = uid != null && m.authorId == uid;
    final mine = widget.allowReplyAsAdmin
        ? (m.isFromAdmin ||
            (isCurrentUser && !m.isFromImportador && !m.isFromAliado))
        : isCurrentUser;
    final desktop =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    final author = resolveOrderChatBubbleAuthor(
      message: m,
      orderLines: _effectiveOrderLines,
      viewerRole: _viewerRole,
      mine: mine,
      desktop: desktop,
      counterpartLabel: widget.counterpartLabel,
    );
    final hasLockedChannel = widget.lockedAudience != null &&
        widget.lockedAudience!.trim().isNotEmpty;
    final String? channelLabel;
    if (m.audience == OrderMessageAudience.shared) {
      channelLabel = OrderMessageAudience.label(m.audience);
    } else if (widget.allowReplyAsAdmin &&
        !hasLockedChannel &&
        m.isPrivateAdminChannel) {
      channelLabel = OrderMessageAudience.label(m.audience);
    } else {
      channelLabel = null;
    }
    final isSpecialCard = request != null || reservationCard != null;
    final proposal = reservationCard == null
        ? null
        : _reservationProposalsById[reservationCard.proposalId];
    return ChatMessageBubble(
      mobileStyle: MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu,
      key: ValueKey(m.id),
      mine: mine,
      at: m.createdAt,
      author: author,
      channelLabel: channelLabel,
      isAction: isSpecialCard,
      highlightAction: isSpecialCard,
      showDate: !widget.expandMessages,
      child: reservationCard != null
          ? OrderReservationProposalChatCard(
              proposalId: reservationCard.proposalId,
              proposal: proposal,
              fallbackDateLabel: reservationCard.fallbackDateLabel,
              canRespondAsImporter: widget.allowReplyAsImportador,
              isActiveProposal: proposal != null &&
                  proposal.id == _activeReservationProposalId,
              busy: _respondingProposalId == reservationCard.proposalId,
              onRespond: (decision, reason) => _respondReservationProposal(
                reservationCard.proposalId,
                decision,
                reason,
              ),
            )
          : request == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (m.body.trim().isNotEmpty)
                      Text(m.body, style: const TextStyle(height: 1.35)),
                    OrderMessageMediaStrip(attachments: m.attachments),
                  ],
                )
              : OrderPostventaChatCard(
                  outgoing: mine,
                  orderReference: _effectiveOrderLines.isEmpty
                      ? null
                      : mobileOrderReference(
                          line == null ? _effectiveOrderLines : [line]),
                  data: request,
                  attachments: m.attachments,
                  imageUrl: line == null
                      ? null
                      : productCoverImageUrl(line.productImageUrls),
                  creditAmount: line == null
                      ? 0
                      : OrderReturnRules.creditAmount(
                          unitPrice: line.precioUnitarioAliado,
                          lineTotal: line.precioTotal,
                          lineQty: line.cantidad,
                          affectedQty:
                              request.units > 0 ? request.units : line.cantidad,
                        ),
                  canDecide: widget.allowReplyAsImportador &&
                      line != null &&
                      line.postventaDevolucionAt != null &&
                      line.postventaResolucion == null &&
                      !_resolvedRequestIds.contains(line.id),
                  busy: _resolvingRequestId == line?.id,
                  onResolve: (resolution, note) =>
                      _resolveReturn(line!, resolution, note),
                ),
    );
  }

  void _handleChatAction(_ChatAction action) {
    if (action == _ChatAction.refresh) {
      _load();
      return;
    }
    if (action == _ChatAction.toggleInboxVisibility) {
      final cb = widget.onToggleInboxVisibility;
      if (cb != null) unawaited(cb());
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Chat del pedido'),
        content: const Text(OrderSectionHelp.chatPedido),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  String get _adminComposerHint {
    final target = widget.counterpartLabel?.trim();
    if (widget.lockedAudience != null && target != null && target.isNotEmpty) {
      return 'Mensaje privado a $target…';
    }
    switch (_effectiveAudience) {
      case OrderMessageAudience.adminImportador:
        return 'Mensaje privado al mayorista…';
      default:
        return 'Mensaje privado al minorista…';
    }
  }

  Widget? _composerContextNote(PreparedOrderAttachment? attachment) {
    final showAdminChannels = widget.allowReplyAsAdmin;
    final locked = widget.lockedAudience?.trim();
    final hasLockedChannel = locked != null && locked.isNotEmpty;
    final showGrace = widget.deliveryGrace;
    final showAttachment = attachment != null;
    if (!showAdminChannels && !showGrace && !showAttachment) return null;
    final theme = B2BThemeExtension.of(context);
    final isMayorista = locked == OrderMessageAudience.adminImportador;
    final targetName = widget.counterpartLabel?.trim();
    final destinationLabel = (targetName != null && targetName.isNotEmpty)
        ? 'Mensaje privado a $targetName'
        : (isMayorista
            ? 'Mensaje privado al mayorista'
            : 'Mensaje privado al minorista');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showAdminChannels && hasLockedChannel) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: theme.surfaceSubtle,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MaterialLucideIcon(
                  Icons.lock_outline,
                  size: 13,
                  color: theme.textSecondary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    destinationLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (showGrace || showAttachment) const SizedBox(height: 8),
        ] else if (showAdminChannels) ...[
          Text(
            'Canal intermediado',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final channel in OrderMessageAudience.selectableForCompose)
                ChoiceChip(
                  label: Text(
                    OrderMessageAudience.label(channel),
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  selected: _adminAudience == channel,
                  onSelected: _sending
                      ? null
                      : (_) => _switchInlineAdminAudience(channel),
                  selectedColor: theme.brandContainer,
                  labelStyle: TextStyle(
                    color: _adminAudience == channel
                        ? theme.brand
                        : theme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  side: BorderSide(
                    color: _adminAudience == channel
                        ? theme.brand.withOpacity(0.45)
                        : theme.borderSubtle,
                  ),
                  backgroundColor: theme.surfaceCard,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
            ],
          ),
          if (showGrace || showAttachment) const SizedBox(height: 8),
        ],
        if (showGrace)
          Text(
            orderChatDeliveryGraceHint,
            style: TextStyle(fontSize: 12, color: theme.textSecondary),
          ),
        if (showAttachment)
          Row(
            children: [
              MaterialLucideIcon(
                Icons.attach_file_rounded,
                size: 18,
                color: theme.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  attachment.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.textPrimary),
                ),
              ),
              IconButton(
                tooltip: 'Quitar adjunto',
                onPressed: _sending || _pickingAttachment
                    ? null
                    : () => setState(() => _attachment = null),
                icon: MaterialLucideIcon(
                  Icons.close,
                  size: 18,
                  color: theme.textSecondary,
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _attachmentMenu() {
    final theme = B2BThemeExtension.of(context);
    return GlassPopupMenuButton<_ChatAttachment>(
      tooltip: 'Adjuntar foto o video',
      enabled: !_sending && !_pickingAttachment,
      icon: MaterialLucideIcon(Icons.attach_file_rounded, color: theme.textSecondary),
      position: PopupMenuPosition.over,
      onSelected: (attachment) => _pickAttachment(
        video: attachment == _ChatAttachment.videoCamera ||
            attachment == _ChatAttachment.videoGallery,
        camera: attachment == _ChatAttachment.photoCamera ||
            attachment == _ChatAttachment.videoCamera,
      ),
      itemBuilder: (context) => const [
        PopupMenuItem(
            value: _ChatAttachment.photoCamera, child: Text('Tomar foto')),
        PopupMenuItem(
            value: _ChatAttachment.photoGallery, child: Text('Elegir foto')),
        PopupMenuItem(
            value: _ChatAttachment.videoCamera, child: Text('Grabar video')),
        PopupMenuItem(
            value: _ChatAttachment.videoGallery, child: Text('Elegir video')),
      ],
    );
  }

  Widget _chatMenu() => GlassPopupMenuButton<_ChatAction>(
      tooltip: 'Opciones del chat',
      onSelected: _handleChatAction,
      itemBuilder: (context) => [
            PopupMenuItem(
                value: _ChatAction.refresh,
                enabled: !_loading,
                child: const Text('Actualizar mensajes')),
            if (widget.onToggleInboxVisibility != null)
              PopupMenuItem(
                value: _ChatAction.toggleInboxVisibility,
                child: Text(
                  widget.isHiddenFromInbox
                      ? 'Desarchivar'
                      : 'Archivar conversación',
                ),
              ),
            if (!widget.suppressInlineHelp)
              const PopupMenuItem(
                  value: _ChatAction.help, child: Text('Ayuda del chat')),
          ]);

  @override
  Widget build(BuildContext context) {
    String? uid;
    try {
      uid = SupabaseService.currentUserId;
    } catch (_) {
      uid = null;
    }
    final canReply = _replyRole != null;
    final attachment = _attachment;
    final Widget messages;
    if (_loading && _items.isEmpty) {
      messages = const Center(child: CircularProgressIndicator());
    } else if (_error != null && _items.isEmpty) {
      messages = ChatConversationNotice(
        title: 'No se pudo cargar el chat',
        description: _error,
        icon: Icons.info_outline,
        onRetry: _load,
      );
    } else if (_items.isEmpty) {
      messages = ChatConversationNotice(
        title: canReply
            ? '¿Tienes una duda sobre este pedido?'
            : (widget.closedEmptyTitle ?? 'Este pedido aún no tiene mensajes'),
        description: canReply
            ? (widget.emptyHint ?? 'Escribe aquí para iniciar la conversación.')
            : (widget.closedEmptyDescription ?? widget.emptyHint),
      );
    } else if (widget.expandMessages) {
      messages = ChatTimeline(
        mobileStyle:
            MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu,
        itemCount: _items.length,
        dateAt: (i) => _items[i].createdAt,
        messageAt: (i) => _messageTile(uid, i),
      );
    } else {
      messages = ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, i) => _messageTile(uid, i),
      );
    }
    final hidePanelMenu = widget.suppressBuiltinTitle &&
        widget.suppressInlineHelp &&
        widget.conversationContext == null;
    final mobileAppBar =
        MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu
            ? widget.mobileAppBarBuilder
            : null;
    final content = Column(
      mainAxisSize: widget.expandMessages ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mobileAppBar != null && widget.conversationContext != null)
          widget.conversationContext!,
        if (mobileAppBar != null && widget.conversationSubheader != null)
          widget.conversationSubheader!,
        if ((mobileAppBar != null ||
                (widget.expandMessages &&
                    (widget.allowReplyAsAliado ||
                        widget.orderLines
                            .any((line) => line.aliadoId == uid)))) &&
            (widget.orderLines
                    .any((line) => line.postventaDevolucionAt != null) ||
                _items.any((message) =>
                    OrderReturnRules.parseReturnRequestMessage(message.body) !=
                    null)))
          MobilePostventaContext(
              lines: widget.orderLines, revision: _postventaRevision),
        if (mobileAppBar == null && !hidePanelMenu) ...[
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 14, end: 6),
            child: Row(
              children: [
                Expanded(
                  child: widget.conversationContext ??
                      (widget.suppressBuiltinTitle
                          ? const SizedBox.shrink()
                          : const Text('Chat del pedido',
                              style: TextStyle(fontWeight: FontWeight.w700))),
                ),
                _chatMenu(),
              ],
            ),
          ),
          if (widget.conversationSubheader != null)
            widget.conversationSubheader!,
          const Divider(height: 1),
        ],
        if (_loading && _items.isNotEmpty)
          const LinearProgressIndicator(minHeight: 2),
        if (_error != null && _items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child:
                Text(_error!, style: TextStyle(color: AppColors.textSecondary)),
          ),
        if (widget.expandMessages) Expanded(child: messages) else messages,
        if (canReply)
          ChatComposer(
            mobileStyle:
                MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu,
            controller: _ctrl,
            focusNode: _composerFocus,
            onSend: _send,
            sending: _sending || _pickingAttachment,
            hasAttachment: attachment != null,
            hint: widget.allowReplyAsAdmin
                ? _adminComposerHint
                : 'Escribe un mensaje…',
            leading: _attachmentMenu(),
            contextNote: _composerContextNote(attachment),
          )
        else
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Solo lectura',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
      ],
    );
    if (mobileAppBar == null) return content;
    return Scaffold(
        backgroundColor: B2BThemeExtension.of(context).background,
        appBar: mobileAppBar([_chatMenu()]),
        body: SafeArea(top: false, child: content));
  }
}
