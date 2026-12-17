import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';

import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/features/logistics/pickup_location_mode.dart';
import 'transaction_request_model.dart';
import 'transaction_request_status.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'courier_timeline_widget.dart';
import 'order_list_colors.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_transit_eta_banner.dart';
import 'package:motolink_pro_app/features/logistics/importer_confirm_pickup_section.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_aliado_solicitud_section.dart';
import 'aliado_order_grouping.dart';
import 'order_flow_copy/order_actions_flow_copy.dart';
import 'order_flow_copy/order_vocab.dart';
import 'order_pickup_flow_copy.dart';
import 'package:motolink_pro_app/features/reputation/order_rating_eligibility.dart';
import 'order_card_collapsible_layout.dart';
import 'order_financial_summary.dart';
import 'order_logistic_summary.dart';
import 'package:motolink_pro_app/features/orders/admin/transaction_request_admin_sections.dart';

class TransactionRequestDetailScreen extends StatefulWidget {
  const TransactionRequestDetailScreen({
    super.key,
    required this.requestId,
    required this.homeRole,
  });

  final String requestId;
  final AppHomeRole homeRole;

  @override
  State<TransactionRequestDetailScreen> createState() =>
      _TransactionRequestDetailScreenState();
}

enum _NoteCardTone { info, warning, danger }

class _DetailLoad {
  const _DetailLoad({
    required this.primary,
    required this.lines,
  });

  final TransactionRequestModel primary;
  final List<TransactionRequestModel> lines;
}

class _TransactionRequestDetailScreenState
    extends State<TransactionRequestDetailScreen> {
  _DetailLoad? _cached;
  bool _loading = true;
  Object? _error;
  RealtimeChannel? _ordersChannel;
  Timer? _realtimeDebounce;

  @override
  void initState() {
    super.initState();
    _subscribeRealtime();
    unawaited(_refresh());
  }

  void _subscribeRealtime() {
    if (_ordersChannel != null) return;
    final channel = SupabaseAccess.client.channel(
      'order-detail-realtime-${widget.requestId}-$hashCode',
    );
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'transaction_requests',
      callback: (_) {
        _realtimeDebounce?.cancel();
        _realtimeDebounce = Timer(const Duration(milliseconds: 320), () {
          if (mounted) unawaited(_refresh(silent: true));
        });
      },
    );
    channel.subscribe();
    _ordersChannel = channel;
  }

  @override
  void dispose() {
    _realtimeDebounce?.cancel();
    final ch = _ordersChannel;
    _ordersChannel = null;
    if (ch != null) {
      unawaited(SupabaseAccess.unsubscribeChannel(ch));
    }
    super.dispose();
  }

  Future<void> _refresh({bool silent = false}) async {
    if (!silent && _cached == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final loaded = await _loadDetail();
      if (!mounted) return;
      setState(() {
        _cached = loaded;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<_DetailLoad?> _loadDetail() async {
    final lines =
        await SupabaseService.fetchCheckoutGroupLinesForTransactionRequest(
      widget.requestId,
    );
    if (lines.isEmpty) return null;
    TransactionRequestModel primary;
    try {
      primary = lines.firstWhere((e) => e.id == widget.requestId);
    } catch (_) {
      primary = lines.first;
    }
    return _DetailLoad(primary: primary, lines: lines);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'Detalle del pedido',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: Builder(
        builder: (context) {
          if (_loading && _cached == null) {
            return const Center(
              child: CircularProgressIndicator(color: AppColors.brand),
            );
          }
          if (_error != null && _cached == null) {
            return _stateText(
                'No se pudo cargar el pedido.\n$_error');
          }
          final data = _cached;
          if (data == null) {
            return _stateText(
              'No encontramos este pedido o no tienes permisos para verlo.',
            );
          }
          final r = data.primary;
          final lines = data.lines;
          final isGroup = lines.length > 1;
          final anyEntregadoPagado =
              widget.homeRole == AppHomeRole.importador
                  ? orderGroupFullyDeliveredAndSupplierPaid(lines)
                  : orderGroupFullyDeliveredAndPaid(lines);
          final isMediatedImporter =
              widget.homeRole == AppHomeRole.importador &&
                  lines.every((l) => l.esPedidoIntermediado);
          final anyPagoPendienteTrasEntrega = isMediatedImporter
              ? false
              : lines.any((x) => x.pagoMotolinkPendienteTrasEntrega);
          final anyPagoRiesgo = isMediatedImporter
              ? false
              : lines.any(
                  (x) => x.pagoPendienteRiesgoCuentaTresDiasHabiles,
                );
          final anyPedidoListo = lines.any(_mostrarBannerPedidoListo);
          final isAliadoOrAdmin = widget.homeRole == AppHomeRole.aliado ||
              widget.homeRole == AppHomeRole.administrador;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            children: [
              if (isAliadoOrAdmin) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (anyEntregadoPagado)
                      OrderCardCompactNoticeChip(
                        label: 'Entregado y pagado',
                        icon: Icons.check_circle_outline,
                        color: Colors.green.shade800,
                      ),
                    if (anyPagoPendienteTrasEntrega)
                      OrderCardCompactNoticeChip(
                        label: 'Pago pendiente',
                        icon: Icons.payments_outlined,
                        color: Colors.deepOrange.shade800,
                      ),
                    if (anyPagoRiesgo)
                      OrderCardCompactNoticeChip(
                        label: 'Riesgo de restricción',
                        icon: Icons.warning_amber_rounded,
                        color: Colors.red.shade800,
                      ),
                    if (anyPedidoListo)
                      OrderCardCompactNoticeChip(
                        label: 'Listo para recolección',
                        icon: Icons.notifications_active_outlined,
                        color: Colors.teal.shade900,
                      ),
                  ],
                ),
                if (anyEntregadoPagado ||
                    anyPagoPendienteTrasEntrega ||
                    anyPagoRiesgo ||
                    anyPedidoListo)
                  const SizedBox(height: 12),
              ] else ...[
                if (anyEntregadoPagado) ...[
                  _pagoCompletadoBanner(),
                  const SizedBox(height: 12),
                ] else if (anyPagoPendienteTrasEntrega) ...[
                  _pagoPendienteBanner(),
                  if (anyPagoRiesgo) ...[
                    const SizedBox(height: 10),
                    _pagoAtrasoCuentaBanner(),
                  ],
                  const SizedBox(height: 12),
                ],
                if (anyPedidoListo) ...[
                  if (lines.any((x) => x.hasPickupConfirmed))
                    PickupLocationDisplaySection(
                      request: lines.firstWhere(
                        (x) => x.hasPickupConfirmed,
                        orElse: () => r,
                      ),
                    )
                  else
                    _pedidoListoPickupBanner(),
                  const SizedBox(height: 12),
                ],
              ],
              if (lines.any(
                (x) =>
                    x.canceladoPorAliado &&
                    (x.aliadoCancelacionMotivo?.trim().isNotEmpty ?? false),
              )) ...[
                _noteCard(
                  lines
                      .firstWhere(
                        (x) =>
                            x.canceladoPorAliado &&
                            (x.aliadoCancelacionMotivo?.trim().isNotEmpty ??
                                false),
                      )
                      .aliadoCancelacionMotivo!
                      .trim(),
                  title: isMediatedImporter
                      ? 'Pedido cancelado en B2B Conecta'
                      : 'Pedido cancelado por la tienda minorista',
                  tone: _NoteCardTone.warning,
                ),
                const SizedBox(height: 12),
              ],
              if (lines.any(
                (x) =>
                    x.canceladoPorImportador &&
                    (x.importadorCancelacionMotivo?.trim().isNotEmpty ?? false),
              )) ...[
                _noteCard(
                  lines
                      .firstWhere(
                        (x) =>
                            x.canceladoPorImportador &&
                            (x.importadorCancelacionMotivo?.trim().isNotEmpty ??
                                false),
                      )
                      .importadorCancelacionMotivo!
                      .trim(),
                  title: OrderActionsFlowCopy.pedidoCanceladoPorImportador,
                  tone: _NoteCardTone.warning,
                ),
                const SizedBox(height: 12),
              ],
              if (lines.any(
                (x) =>
                    x.anuladoPorMotolink &&
                    (x.motolinkAnulacionMotivo?.trim().isNotEmpty ?? false),
              )) ...[
                _noteCard(
                  lines
                      .firstWhere(
                        (x) =>
                            x.anuladoPorMotolink &&
                            (x.motolinkAnulacionMotivo?.trim().isNotEmpty ??
                                false),
                      )
                      .motolinkAnulacionMotivo!
                      .trim(),
                  title: 'Pedido anulado por B2B Conecta',
                  tone: _NoteCardTone.danger,
                ),
                const SizedBox(height: 12),
              ],
              _summaryCardCompact(r, lines),
              if (isAliadoOrAdmin) ...[
                const SizedBox(height: kOrderCardSectionGap),
                ..._detailCollapsibleSections(r, lines),
              ] else ...[
                if (widget.homeRole == AppHomeRole.importador) ...[
                  const SizedBox(height: 12),
                  isGroup
                      ? ImporterCheckoutBundleSolicitudSection(
                          lines: lines,
                          compact: false,
                        )
                      : ImporterAliadoSolicitudSection(
                          request: r, compact: false),
                ],
                const SizedBox(height: 12),
                _contactByRole(r),
                const SizedBox(height: 12),
                _masInformacionSection(context, r, lines),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _pagoPendienteBanner() {
    return Material(
      color: Colors.deepOrange.shade50,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MaterialLucideIcon(Icons.payments_outlined, color: Colors.deepOrange.shade800),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                OrderActionsFlowCopy.pagoPendienteBanner,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _mostrarBannerPedidoListo(TransactionRequestModel r) {
    if (r.status != TransactionRequestStatus.pedidoListo) return false;
    return widget.homeRole == AppHomeRole.administrador;
  }

  bool _showPickupSection(TransactionRequestModel r) {
    if (r.status == TransactionRequestStatus.pedidoListo) return true;
    return r.hasPickupConfirmed;
  }

  Widget _pedidoListoPickupBanner() {
    return Material(
      color: Colors.teal.shade50,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MaterialLucideIcon(Icons.notifications_active_outlined,
                color: Colors.teal.shade900),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                OrderPickupFlowCopy.detalleListoEsperando,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: Colors.teal.shade900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pagoCompletadoBanner() {
    return Material(
      color: Colors.green.shade50,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MaterialLucideIcon(Icons.check_circle_outline, color: Colors.green.shade800),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Pedido entregado y pagado: B2B Conecta validó el pago.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: Colors.green.shade900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pagoAtrasoCuentaBanner() {
    return Material(
      color: Colors.red.shade50,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MaterialLucideIcon(Icons.warning_amber_rounded, color: Colors.red.shade800),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Han pasado 3 o más días hábiles sin completar el pago. B2B Conecta puede restringir la cuenta '
                'de la tienda minorista para pedidos futuros si no se regulariza.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: Colors.red.shade900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stateText(String t) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Text(
          t,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }

  /// Resumen breve: lo esencial para ubicar el pedido y el estado.
  Widget _summaryCardCompact(
    TransactionRequestModel r,
    List<TransactionRequestModel> lines,
  ) {
    final uid = SupabaseService.currentUserId;
    final isGroup = lines.length > 1;
    final partidas = r.orderItemsParaVistaImportador(uid);
    final String title;
    if (widget.homeRole == AppHomeRole.importador) {
      title = isGroup
          ? tituloCheckoutGrupoImportador(lines, uid)
          : (partidas.isNotEmpty
              ? r.tituloPedidoImportador(partidas)
              : r.etiquetaProductoImportador(uid));
    } else if (isGroup) {
      title = tituloCheckoutGrupoAliado(lines);
    } else {
      title = r.tituloFichaPrincipalPedido;
    }
    final logistic = orderLogisticStatusLabelCompact(
      lines,
      role: widget.homeRole,
    );
    final estadoChip = isGroup && lines.map((e) => e.status).toSet().length > 1
        ? logistic
        : (r.esPedidoMoroso
            ? '${r.statusLabelEs(aliadoViewer: widget.homeRole == AppHomeRole.aliado)} · ${OrderVocab.chipPagoPendiente}'
            : r.statusLabelEs(
                aliadoViewer: widget.homeRole == AppHomeRole.aliado));
    final colors = OrderListColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _chip('Estado: $estadoChip'),
                _chip('Total: ${orderAmountSummary(lines)}'),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              isGroup
                  ? 'Carrito · ${lines.length} línea(s) · ref. ${r.id.substring(0, 8)}…'
                  : 'Ref. pedido: ${r.id.substring(0, 8)}…',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _detailCollapsibleSections(
    TransactionRequestModel r,
    List<TransactionRequestModel> lines,
  ) {
    final isGroup = lines.length > 1;
    final isAliado = widget.homeRole == AppHomeRole.aliado;
    final isAdmin = widget.homeRole == AppHomeRole.administrador;
    final aliadoViewer = isAliado;
    final refLine = lines.first;
    final hasNota = r.notasAdmin != null && r.notasAdmin!.trim().isNotEmpty;
    TransactionRequestModel? expLine;
    for (final x in lines) {
      if (x.aliadoExperienceSubmittedAt != null) {
        expLine = x;
        break;
      }
    }
    if (expLine == null && isAdmin) {
      for (final x in lines) {
        if (lineaElegibleValoracionAliado(x) ||
            lineaElegibleValoracionImportador(x)) {
          expLine = x;
          break;
        }
      }
    }

    final out = <Widget>[
      if (isAliado) ...[
        OrderCardCollapsibleSection(
          title: 'Productos',
          subtitle: orderCardProductosSubtitle(
            lines,
            viewer: PedidoDesgloseViewer.aliado,
          ),
          initiallyExpanded: true,
          child: TransactionRequestProductosDesgloseSection(
            lines: lines,
            compact: true,
            viewer: PedidoDesgloseViewer.aliado,
            showPrecioHelp: false,
            hideSectionTitle: true,
            showImporterGroupHeaders: isGroup,
          ),
        ),
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: 'Almacén',
          subtitle: orderCardPartySubtitle(
            businessName: r.displaySupplierName,
            estado: r.ownerEstado,
          ),
          child: TransactionRequestImporterContactSection(
            request: r,
            embedded: true,
          ),
        ),
      ],
      if (isAdmin) ...[
        OrderCardCollapsibleSection(
          title: 'Partes del pedido',
          subtitle: TransactionRequestPartiesContactSection.partiesSubtitle(r),
          infoMessage:
              'Tienda minorista e importador involucrados en el pedido.',
          child: TransactionRequestPartiesContactSection(
            request: r,
            embedded: true,
          ),
        ),
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: 'Productos',
          subtitle: orderCardProductosSubtitle(
            lines,
            viewer: PedidoDesgloseViewer.importador,
          ),
          initiallyExpanded: true,
          child: TransactionRequestProductosDesgloseSection(
            lines: lines,
            compact: true,
            viewer: PedidoDesgloseViewer.importador,
            hideSectionTitle: true,
            showPrecioHelp: false,
            showImporterGroupHeaders: isGroup,
          ),
        ),
        if (expLine != null) ...[
          const SizedBox(height: kOrderCardSectionGap),
          OrderCardCollapsibleSection(
            title: 'Valoración de la tienda minorista',
            subtitle: expLine.aliadoExperienceStars != null
                ? '${expLine.aliadoExperienceStars}/5 post-entrega'
                : (expLine.aliadoExperienceSubmittedAt != null
                    ? 'Comentario registrado'
                    : 'Pendiente — admin puede registrar'),
            child: TransactionRequestAliadoExperienceAdminSection(
              request: expLine,
              hideSectionTitle: true,
              onMutated: () => unawaited(_refresh(silent: true)),
            ),
          ),
          if (lineaElegibleValoracionImportador(expLine)) ...[
            const SizedBox(height: kOrderCardSectionGap),
            OrderCardCollapsibleSection(
              title: 'Valoración del mayorista',
              subtitle: 'A la tienda minorista de este pedido',
              child: TransactionRequestImporterRatingAdminSection(
                request: expLine,
                onMutated: () => unawaited(_refresh(silent: true)),
              ),
            ),
          ],
        ],
      ],
      if (_showPickupSection(refLine)) ...[
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: OrderPickupFlowCopy.recoleccionTitulo,
          subtitle: refLine.hasPickupConfirmed
              ? PickupLocationMode.labelEs(refLine.pickupLocationMode)
              : OrderPickupFlowCopy.recoleccionPendienteGenerico,
          infoMessage: OrderSectionHelp.puntoRecoleccion,
          initiallyExpanded: refLine.hasPickupConfirmed,
          child: PickupLocationDisplaySection(request: refLine),
        ),
      ],
      if (isAliado || isAdmin) ...[
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: 'Entrega',
          subtitle: refLine.destinoEntregaLineaCompactaEs,
          child: TransactionRequestDestinoEntregaSection(
            request: refLine,
            hideSectionTitle: true,
          ),
        ),
      ],
      const SizedBox(height: kOrderCardSectionGap),
      OrderCardCollapsibleSection(
        title: 'Seguimiento',
        subtitle: orderCardTimelineSubtitle(
          refLine,
          aliadoViewer: aliadoViewer,
        ),
        initiallyExpanded: orderCardTimelineInitiallyExpanded(refLine),
        child: _detailTimelineBlock(lines, aliadoViewer: aliadoViewer),
      ),
      const SizedBox(height: kOrderCardSectionGap),
      OrderCardCollapsibleSection(
        title: 'Referencias',
        subtitle: 'ID · ${r.id.substring(0, 8)}…',
        child: _summaryReferenceBlock(r),
      ),
      if (hasNota) ...[
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: 'Nota de B2B Conecta',
          subtitle: 'Instrucción interna del pedido',
          child: _noteCard(
            r.notasAdmin!.trim(),
            title: 'Nota de B2B Conecta',
            tone: _NoteCardTone.info,
          ),
        ),
      ],
    ];
    return out;
  }

  Widget _detailTimelineBlock(
    List<TransactionRequestModel> lines, {
    required bool aliadoViewer,
  }) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final byProvider = orderLinesByProvider(lines);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, group) in byProvider.values.indexed) ...[
          if (index > 0) const SizedBox(height: 14),
          ..._detailProviderTimeline(group, aliadoViewer: aliadoViewer),
        ],
      ],
    );
  }

  List<Widget> _detailProviderTimeline(
    List<TransactionRequestModel> group, {
    required bool aliadoViewer,
  }) {
    final ref = providerGroupReferenceLine(group);
    final summary = orderLogisticSummary(group);
    final stage = summary.labelForRole(
      aliadoViewer ? AppHomeRole.aliado : widget.homeRole,
    );
    return [
      if (group.length > 1 || summary.hasStageDiscrepancy) ...[
        Text(
          stage,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
            color: AppColors.textPrimary,
          ),
        ),
        if (summary.hasStageDiscrepancy &&
            widget.homeRole != AppHomeRole.administrador) ...[
          const SizedBox(height: 4),
          Text(
            'Seguimiento en curso · B2B Conecta está conciliando este envío.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ],
        if (summary.hasStageDiscrepancy &&
            widget.homeRole == AppHomeRole.administrador) ...[
          const SizedBox(height: 4),
          Text(
            'Seguimiento por revisar',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: AppColors.warningAmber,
            ),
          ),
        ],
        const SizedBox(height: 6),
      ],
      ..._detailEtaBanners(group, homeRole: widget.homeRole),
      if (AliadoTransitEtaBanner.shouldShow(ref)) ...[
        AliadoTransitEtaBanner(
          request: ref,
          importerName: _etaImporterLabel(ref),
        ),
        const SizedBox(height: 8),
      ],
      CourierTimelineWidget(
        request: ref,
        groupLines: group,
        compact: true,
        viewerRole: widget.homeRole,
        showHeading: false,
      ),
    ];
  }

  /// Minorista: Almacén [Estado]. Admin/importador: nombre comercial.
  String? _etaImporterLabel(TransactionRequestModel line) {
    if (widget.homeRole == AppHomeRole.aliado) {
      final n = line.displaySupplierName.trim();
      return n.isEmpty ? null : n;
    }
    final n = line.ownerBusinessName?.trim();
    return (n != null && n.isNotEmpty) ? n : null;
  }

  Widget _masInformacionSection(
    BuildContext context,
    TransactionRequestModel r,
    List<TransactionRequestModel> lines,
  ) {
    final hasNota = r.notasAdmin != null && r.notasAdmin!.trim().isNotEmpty;
    final colors = OrderListColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          leading: Badge(
            isLabelVisible: hasNota,
            smallSize: 7,
            backgroundColor: AppColors.brand,
            child: const MaterialLucideIcon(
              Icons.info_outline_rounded,
              color: AppColors.brandBlue,
            ),
          ),
          title: Text(
            'Más información',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: AppColors.textPrimary,
            ),
          ),
          subtitle: Text(
            'Referencias, entrega, historial y notas',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          children: [
            _summaryReferenceBlock(r),
            const SizedBox(height: 14),
            if (_showPickupSection(r)) ...[
              PickupLocationDisplaySection(request: r),
              const SizedBox(height: 14),
            ],
            if (widget.homeRole == AppHomeRole.aliado ||
                widget.homeRole == AppHomeRole.administrador) ...[
              TransactionRequestDestinoEntregaSection(
                request: r,
              ),
              const SizedBox(height: 14),
            ],
            _detailTimelineBlock(
              lines,
              aliadoViewer: widget.homeRole == AppHomeRole.aliado,
            ),
            if (hasNota) ...[
              const SizedBox(height: 14),
              _noteCard(
                r.notasAdmin!.trim(),
                title: 'Nota de B2B Conecta',
                tone: _NoteCardTone.info,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _summaryReferenceBlock(TransactionRequestModel r) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Referencias',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        SelectableText(
          r.id,
          style: TextStyle(
            fontSize: 12,
            color: AppColors.textPrimary,
            height: 1.35,
          ),
        ),
        if (r.productSku != null && r.productSku!.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'SKU: ${r.productSku}',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _chip('Cantidad: ${r.cantidad}'),
            if (r.precioTotalBsUi != null)
              _chip(
                'Referencia en Bs: ${formatVesAmount(r.precioTotalBsUi!)}',
              ),
          ],
        ),
      ],
    );
  }

  Widget _chip(String label) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surfaceTinted,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.brandBlue,
          ),
        ),
      ),
    );
  }

  Widget _contactByRole(TransactionRequestModel r) {
    switch (widget.homeRole) {
      case AppHomeRole.aliado:
        return TransactionRequestImporterContactSection(
          request: r,
          embedded: false,
        );
      case AppHomeRole.importador:
        return TransactionRequestAliadoContactSection(request: r);
      case AppHomeRole.administrador:
        return TransactionRequestPartiesContactSection(request: r);
    }
  }

  Widget _noteCard(
    String note, {
    required String title,
    _NoteCardTone tone = _NoteCardTone.info,
  }) {
    late Color bg;
    late Color border;
    late Color titleColor;
    switch (tone) {
      case _NoteCardTone.info:
        bg = AppColors.brandBlueContainer;
        border = AppColors.brandAccent.withOpacity(0.35);
        titleColor = AppColors.brandBlue;
      case _NoteCardTone.warning:
        bg = Colors.amber.shade50;
        border = Colors.amber.shade300;
        titleColor = Colors.amber.shade900;
      case _NoteCardTone.danger:
        bg = Colors.red.shade50;
        border = Colors.red.shade200;
        titleColor = Colors.red.shade900;
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 6),
            Text(note, style: const TextStyle(height: 1.35)),
          ],
        ),
      ),
    );
  }
}

List<Widget> _detailEtaBanners(
  List<TransactionRequestModel> lines, {
  required AppHomeRole homeRole,
}) {
  final out = <Widget>[];
  for (final chunk in groupCheckoutLinesByImportador(lines)) {
    if (chunk.isEmpty) continue;
    final ref = chunk.first;
    if (!AliadoTransitEtaBanner.shouldShow(ref)) continue;
    if (out.isNotEmpty) out.add(const SizedBox(height: 8));
    final label = homeRole == AppHomeRole.aliado
        ? ref.displaySupplierName
        : (ref.ownerBusinessName?.trim() ?? '');
    out.add(
      AliadoTransitEtaBanner(
        request: ref,
        importerName: label.isEmpty ? null : label,
      ),
    );
  }
  if (out.isEmpty) return const [];
  return [
    ...out,
    const SizedBox(height: 12),
  ];
}
