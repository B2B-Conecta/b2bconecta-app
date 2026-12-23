import '../shared/order_desktop_summary.dart';
import '../shared/order_next_step.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import '../shared/order_detail_layout.dart';
export '../shared/order_detail_layout.dart';
import 'package:flutter/material.dart';
import '../shared/order_financial_summary.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/catalog/importer_catalog_logo.dart';
import 'package:motolink_pro_app/features/catalog/importer_store_profile_screen.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/payments/motolink_volume_discount.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:url_launcher/url_launcher.dart';
import '../shared/order_list_colors.dart';
import '../shared/order_list_entry.dart';
import '../shared/order_delivery_stepper.dart';
import '../shared/aliado_order_grouping.dart';
import '../shared/courier_timeline_widget.dart';
import '../shared/moroso_order_visual.dart';
import '../shared/order_logistic_summary.dart';
import '../shared/order_web_section_bar.dart';
import 'package:motolink_pro_app/core/notifications/order_notification_section.dart';
import '../shared/transaction_request_model.dart';
import '../importador/importer_aliado_solicitud_section.dart';
import 'aliado_order_web_section.dart';
import 'aliado_order_cod_banner.dart';
import 'aliado_order_transport_status.dart';
import 'aliado_transit_eta_banner.dart';

/// Operational widgets stay owned by the panel; the detail only arranges them.
class AliadoOrderDetailSections {
  const AliadoOrderDetailSections({
    required this.payment,
    required this.paymentStatus,
    this.paymentOpen = false,
    this.attention,
    this.receipt,
    this.deliveryActions,
    this.afterSales,
    this.onOpenPayment,
  });
  final Widget payment;
  final String paymentStatus;
  final bool paymentOpen;
  final Widget? attention;
  final Widget? receipt;
  final Widget? deliveryActions;
  final Widget? afterSales;
  final VoidCallback? onOpenPayment;
}

typedef AliadoDetailSectionsBuilder = AliadoOrderDetailSections Function(
    BuildContext context,
    List<TransactionRequestModel> lines,
    int index,
    int total);

/// A complete order page: one summary, then fulfilment, products and operations.
class AliadoOrderDetailView extends StatefulWidget {
  const AliadoOrderDetailView({
    super.key,
    required this.lines,
    required this.summary,
    required this.sectionsBuilder,
    this.compact = false,
    this.viewerProfile,
    this.onMessageProvider,
    this.summaryBuilder,
    this.initialOrderLineId,
    this.targetSection,
    this.targetSectionSerial = 0,
  });
  final List<TransactionRequestModel> lines;
  final Widget summary;

  /// Receives the selected supplier so its actions never target other suppliers.
  final Widget Function(
          BuildContext context, List<TransactionRequestModel> selected)?
      summaryBuilder;
  final AliadoDetailSectionsBuilder sectionsBuilder;
  final bool compact;
  final ProfileModel? viewerProfile;
  final ValueChanged<List<TransactionRequestModel>>? onMessageProvider;
  final String? initialOrderLineId;
  final OrderNotificationSection? targetSection;
  final int targetSectionSerial;

  @override
  State<AliadoOrderDetailView> createState() => _AliadoOrderDetailViewState();
}

class _AliadoOrderDetailViewState extends State<AliadoOrderDetailView> {
  String? _owner;
  final _trackingKey = GlobalKey();
  final _receiptKey = GlobalKey();
  final _paymentKey = GlobalKey();
  int _lastSectionSerial = -1;
  late AliadoOrderWebSection _activeWebSection;
  late String _boundOrderId;

  String _orderIdentity(List<TransactionRequestModel> lines) {
    if (lines.isEmpty) return '';
    final first = lines.first;
    final cg = (first.checkoutGroupId?.trim().isNotEmpty ?? false)
        ? first.checkoutGroupId!.trim()
        : (first.originalCheckoutGroupId?.trim() ?? '');
    if (cg.isNotEmpty) return cg;
    return first.id;
  }

  @override
  void initState() {
    super.initState();
    _boundOrderId = _orderIdentity(widget.lines);
    _activeWebSection =
        aliadoOrderWebSectionForNotification(widget.targetSection) ??
            AliadoOrderWebSection.tracking;
    _syncOwnerFromLineId();
    if (widget.compact) _scheduleSectionScroll();
  }

  @override
  void didUpdateWidget(covariant AliadoOrderDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextOrder = _orderIdentity(widget.lines);
    if (nextOrder != _boundOrderId) {
      _boundOrderId = nextOrder;
      _owner = null;
      _activeWebSection =
          aliadoOrderWebSectionForNotification(widget.targetSection) ??
              AliadoOrderWebSection.tracking;
      _syncOwnerFromLineId();
      _lastSectionSerial = -1;
    } else {
      if (widget.initialOrderLineId != oldWidget.initialOrderLineId ||
          widget.targetSectionSerial != oldWidget.targetSectionSerial) {
        _syncOwnerFromLineId();
      }
      if (widget.targetSection != oldWidget.targetSection ||
          widget.targetSectionSerial != oldWidget.targetSectionSerial) {
        final mapped =
            aliadoOrderWebSectionForNotification(widget.targetSection);
        if (mapped != null) {
          _activeWebSection = mapped;
        }
      }
    }
    if (widget.compact &&
        widget.targetSection != null &&
        widget.targetSectionSerial != _lastSectionSerial) {
      _scheduleSectionScroll();
    }
  }

  void _syncOwnerFromLineId() {
    final targetId = widget.initialOrderLineId?.trim();
    if (targetId == null || targetId.isEmpty) return;
    final providers = groupCheckoutLinesByImportador(widget.lines);
    for (final chunk in providers) {
      if (chunk.any((l) => l.id == targetId)) {
        _owner = chunk.first.ownerId;
        return;
      }
    }
  }

  void _scheduleSectionScroll() {
    final section = widget.targetSection;
    if (section == null || widget.targetSectionSerial == _lastSectionSerial) {
      return;
    }
    _lastSectionSerial = widget.targetSectionSerial;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final key = switch (section) {
        OrderNotificationSection.invoice ||
        OrderNotificationSection.payment =>
          _paymentKey,
        OrderNotificationSection.tracking ||
        OrderNotificationSection.reservation ||
        OrderNotificationSection.incidents ||
        OrderNotificationSection.chat =>
          _trackingKey,
      };
      final ctx = key.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final providers = groupCheckoutLinesByImportador(widget.lines);
    final selected = providers.indexWhere((g) => g.first.ownerId == _owner);
    final index = selected < 0 ? 0 : selected;
    final chunk = providers[index];
    final activeChunk = activeOrderLines(chunk);
    final request = activeChunk.first;
    final sections = widget.sectionsBuilder(
        context, activeChunk, index + 1, providers.length);
    final colors = OrderListColors.of(context);
    final volumeDiscount = computeVolumeDiscountForLines(activeChunk);
    final compact = widget.compact;
    final gap = compact ? 10.0 : 16.0;
    final useWebFolder = !compact;

    final trackRef = providerGroupReferenceLine(activeChunk);
    final trackSummary = orderLogisticSummary(activeChunk);
    final step = OrderNextStep.forGroup(activeChunk, AppHomeRole.aliado);
    void openStep([OrderDestination? targetSection]) {
      final payment =
          (targetSection ?? step?.destination) == OrderDestination.sale;
      if (useWebFolder) {
        setState(() => _activeWebSection = payment
            ? AliadoOrderWebSection.payment
            : AliadoOrderWebSection.tracking);
      } else if (payment && sections.onOpenPayment != null) {
        sections.onOpenPayment!();
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final target = payment
            ? _paymentKey.currentContext
            : _receiptKey.currentContext ?? _trackingKey.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(target,
              duration: const Duration(milliseconds: 280),
              alignment: 0.08,
              curve: Curves.easeOutCubic);
        }
      });
    }

    final guidance = [
      if (step != null) ...[
        OrderNextStepCard(
            step: step, viewer: AppHomeRole.aliado, onOpen: openStep),
        SizedBox(height: gap),
      ],
    ];
    final history = OrderHistorySurface(
        child: Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: PageStorageKey('history-${trackRef.id}'),
        dense: compact,
        tilePadding: compact
            ? const EdgeInsets.symmetric(horizontal: 10)
            : EdgeInsets.zero,
        childrenPadding:
            EdgeInsets.fromLTRB(compact ? 10 : 0, 4, compact ? 10 : 0, 6),
        leading: compact
            ? const MaterialLucideIcon(Icons.schedule_outlined, size: 19)
            : null,
        title: Text(compact ? 'Historial del pedido' : 'Historial del envío',
            style: TextStyle(
                fontSize: 13, fontWeight: compact ? FontWeight.w700 : null)),
        children: [
          CourierTimelineWidget(
            request: trackRef,
            groupLines: chunk,
            compact: true,
            viewerRole: AppHomeRole.aliado,
            showHeading: false,
            embedded: true,
            historyOnly: true,
          ),
        ],
      ),
    ));
    final trackingBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          trackSummary.labelForRole(AppHomeRole.aliado),
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: colors.ink,
          ),
        ),
        if (trackSummary.hasStageDiscrepancy) ...[
          const SizedBox(height: 4),
          Text(
            'Seguimiento en curso · B2B Conecta está conciliando este envío.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: colors.secondary,
            ),
          ),
        ],
        const SizedBox(height: 8),
        if (compact)
          OrderDeliveryStepper(
            lines: activeChunk,
            horizontalCompact: compact,
            showMixedBanner: !trackSummary.hasStageDiscrepancy,
            viewerRole: AppHomeRole.aliado,
          ),
        if (!trackSummary.isFullyCancelled && !trackSummary.isFullyDelivered)
          AliadoOrderTransportStatus(lines: activeChunk),
        if (AliadoTransitEtaBanner.shouldShow(trackRef))
          AliadoTransitEtaBanner(request: trackRef),
        if (chunk.any((l) => l.esPedidoMoroso))
          MorosoOrderCardNotice(
            request: chunk.firstWhere((l) => l.esPedidoMoroso),
            expanded: true,
            aliadoViewer: true,
          ),
        if (useWebFolder && sections.receipt != null) ...[
          const SizedBox(height: 12),
          KeyedSubtree(key: _receiptKey, child: sections.receipt!),
        ],
      ],
    );
    final tracking = KeyedSubtree(
      key: _trackingKey,
      child: OrderDetailSection(
        title: 'Seguimiento',
        icon: Icons.local_shipping_outlined,
        tonal: true,
        compact: compact,
        child: trackingBody,
      ),
    );
    final products = OrderDetailSection(
      raised: useWebFolder,
      title: OrderDesktopFrame.of(context) == null ? 'Productos' : 'Tu compra',
      compact: compact,
      icon: Icons.shopping_bag_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TransactionRequestProductosDesgloseSection(
            lines: chunk,
            compact: compact,
            desktopTable: useWebFolder,
            retailerDetail: compact,
            viewer: PedidoDesgloseViewer.aliado,
            hideSectionTitle: true,
            showPrecioHelp: false,
            showImporterGroupHeaders: false,
          ),
          if (volumeDiscount != null) ...[
            const SizedBox(height: 12),
            Text(
              volumeDiscount.resumenEs,
              style: TextStyle(fontSize: 12, color: colors.accent),
            ),
          ],
        ],
      ),
    );
    final warehouseName = request.displaySupplierName.trim().isNotEmpty
        ? request.displaySupplierName.trim()
        : 'Almacén';
    final deliveryLabel = request.customerPickup
        ? 'Retiro en tienda · ${request.customerDeliverySnapshot['label'] ?? 'Almacén'}'
        : request.destinoEntregaUsaPerfil
            ? 'Dirección de tu tienda'
            : 'Dirección alterna';
    final deliveryAddress = request.checkoutDeliveryAddress.isNotEmpty
        ? request.checkoutDeliveryAddress
        : request.destinoEntregaUsaPerfil
            ? request.aliadoDireccionFiscalMultilineaEs ??
                'Dirección de la tienda aún no disponible.'
            : request.destinoEntregaTexto?.trim().isNotEmpty == true
                ? request.destinoEntregaTexto!.trim()
                : 'Otro destino (sin texto guardado)';
    final deliveryBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!useWebFolder &&
            !trackSummary.isFullyCancelled &&
            activeChunk.any((l) =>
                l.esPagoContraEntrega && !l.hitoCobroMinoristaConfirmado)) ...[
          AliadoOrderCodBanner(lines: activeChunk),
          const SizedBox(height: 10),
        ],
        if (useWebFolder) ...[
          Text(
            warehouseName,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: colors.ink,
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (compact)
          _DetailInset(
            child: Row(children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: colors.accent.withOpacity(.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: MaterialLucideIcon(Icons.location_on_outlined,
                    size: 22, color: colors.accent),
              ),
              const SizedBox(width: 9),
              Expanded(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(deliveryLabel,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: colors.ink)),
                  const SizedBox(height: 2),
                  Text(deliveryAddress,
                      style: TextStyle(
                          fontSize: 12, height: 1.25, color: colors.secondary)),
                ],
              )),
            ]),
          )
        else if (OrderDesktopFrame.of(context) != null)
          OrderInfoRow(Icons.store_outlined, deliveryLabel,
              subtitle: deliveryAddress)
        else ...[
          Text(deliveryLabel,
              style: TextStyle(fontSize: 12, color: colors.secondary)),
          const SizedBox(height: 6),
          Text(deliveryAddress,
              style: TextStyle(fontSize: 13, height: 1.5, color: colors.ink)),
        ],
        if (useWebFolder &&
            !trackSummary.isFullyCancelled &&
            activeChunk.any((l) =>
                l.esPagoContraEntrega && !l.hitoCobroMinoristaConfirmado)) ...[
          const SizedBox(height: 12),
          AliadoOrderCodBanner(lines: activeChunk)
        ],
        if (request.customerPickup) ...[
          const Text('Retiro sin costo',
              style: TextStyle(fontWeight: FontWeight.w600)),
          if ((request.customerDeliverySnapshot['instructions'] as String? ??
                  '')
              .isNotEmpty)
            Text(request.customerDeliverySnapshot['instructions'] as String),
        ],
        if (request.customerDeliverySnapshot['maps_url'] case final String maps)
          Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                  icon: const MaterialLucideIcon(Icons.location_on_outlined,
                      size: 18),
                  label: const Text('Ver ubicación de entrega'),
                  onPressed: () async {
                    final uri = Uri.tryParse(maps);
                    if (uri != null &&
                        ['https', 'http'].contains(uri.scheme) &&
                        uri.host.isNotEmpty) {
                      await launchUrl(uri,
                          mode: LaunchMode.externalApplication);
                    }
                  })),
        // En Móvil el flete lo gestiona B2B; no se muestra el bloque «Envío».
        if (!compact &&
            sections.deliveryActions != null &&
            !request.customerPickup) ...[
          const SizedBox(height: 12),
          sections.deliveryActions!,
        ],
        if (useWebFolder && sections.afterSales != null) ...[
          const SizedBox(height: 16),
          sections.afterSales!,
        ],
      ],
    );
    final delivery = OrderDetailSection(
      title: OrderDesktopFrame.of(context) == null
          ? 'Entrega'
          : request.customerPickup
              ? 'Punto de retiro'
              : 'Dirección de entrega',
      compact: compact,
      icon: Icons.location_on_outlined,
      flat: !useWebFolder,
      raised: useWebFolder,
      child: deliveryBody,
    );
    final paymentOpenByNotif =
        widget.targetSection == OrderNotificationSection.invoice ||
            widget.targetSection == OrderNotificationSection.payment;
    // Una sola acción por documento: vive en la tarjeta de factura y en la
    // sección de pago (sin atajos duplicados bajo el título).
    final paymentFolderBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!useWebFolder ||
            providers.length > 1 ||
            sections.paymentStatus !=
                orderRetailerPaymentSummary(activeChunk).compactLabel)
          Text(
            sections.paymentStatus,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: colors.secondary,
            ),
          ),
        const SizedBox(height: 8),
        sections.payment,
      ],
    );
    final payment = KeyedSubtree(
      key: _paymentKey,
      child: useWebFolder && OrderDesktopFrame.of(context) != null
          ? sections.payment
          : useWebFolder
              ? OrderDetailSection(
                  title: 'Factura y pago',
                  raised: true,
                  icon: Icons.account_balance_wallet_outlined,
                  child: paymentFolderBody,
                )
              : compact
                  ? _DetailTile(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          sections.onOpenPayment != null
                              ? ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  leading: const MaterialLucideIcon(
                                      Icons.receipt_long_outlined,
                                      size: 19),
                                  title: Text('Pago y factura',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: colors.ink)),
                                  subtitle: Text(sections.paymentStatus,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: colors.secondary)),
                                  trailing: const MaterialLucideIcon(
                                      Icons.chevron_right),
                                  onTap: sections.onOpenPayment,
                                )
                              : ExpansionTile(
                                  key: PageStorageKey('payment-${request.id}'),
                                  initiallyExpanded: sections.paymentOpen ||
                                      paymentOpenByNotif,
                                  maintainState: true,
                                  dense: true,
                                  tilePadding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  childrenPadding:
                                      const EdgeInsets.fromLTRB(10, 0, 10, 10),
                                  leading: const MaterialLucideIcon(
                                      Icons.receipt_long_outlined,
                                      size: 19),
                                  title: Text('Pago y factura',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: colors.ink)),
                                  subtitle: Text(sections.paymentStatus,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: colors.secondary)),
                                  children: [sections.payment],
                                ),
                        ],
                      ),
                    )
                  : OrderDetailSection(
                      title: 'Pago y factura',
                      icon: Icons.account_balance_wallet_outlined,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(sections.paymentStatus,
                                style: TextStyle(
                                    fontSize: 13,
                                    height: 1.4,
                                    color: colors.secondary)),
                            if (sections.onOpenPayment case final openPayment?)
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: TextButton.icon(
                                  onPressed: openPayment,
                                  icon: const MaterialLucideIcon(
                                      Icons.receipt_long_outlined,
                                      size: 18),
                                  label: const Text('Ver factura y opciones'),
                                ),
                              )
                            else
                              Theme(
                                data: Theme.of(context)
                                    .copyWith(dividerColor: Colors.transparent),
                                child: ExpansionTile(
                                  key: PageStorageKey('payment-${request.id}'),
                                  initiallyExpanded: sections.paymentOpen ||
                                      paymentOpenByNotif,
                                  maintainState: true,
                                  tilePadding: EdgeInsets.zero,
                                  childrenPadding:
                                      const EdgeInsets.only(top: 8),
                                  title: const Text('Ver factura y opciones',
                                      style: TextStyle(fontSize: 13)),
                                  children: [sections.payment],
                                ),
                              ),
                          ]),
                    ),
    );
    final supplier = OrderDetailSection(
      title: 'Contacto',
      compact: compact,
      icon: Icons.storefront_outlined,
      flat: true,
      child: _SupplierContact(
          request: request,
          compact: compact,
          viewerProfile: widget.viewerProfile,
          onMessage: widget.onMessageProvider == null
              ? null
              : () => widget.onMessageProvider!(chunk)),
    );

    Widget buildActiveWebSection() {
      switch (_activeWebSection) {
        case AliadoOrderWebSection.tracking:
          return Column(
            key: const ValueKey(AliadoOrderWebSection.tracking),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OrderDesktopSummary(
                lines: activeChunk,
                viewer: AppHomeRole.aliado,
                step: step,
                onStep: openStep,
                onProducts: () => setState(
                    () => _activeWebSection = AliadoOrderWebSection.products),
                onDocuments: () => setState(
                    () => _activeWebSection = AliadoOrderWebSection.payment),
                onDelivery: () => setState(
                    () => _activeWebSection = AliadoOrderWebSection.delivery),
                afterProducts: [
                  OrderDetailSection(
                      title: request.customerPickup
                          ? 'Punto de retiro'
                          : 'Dirección de entrega',
                      raised: true,
                      icon: Icons.location_on_outlined,
                      child: Text(deliveryAddress)),
                ],
                controls: [
                  KeyedSubtree(key: _trackingKey, child: trackingBody)
                ],
              ),
              const SizedBox(height: 12),
              history,
            ],
          );
        case AliadoOrderWebSection.products:
          return KeyedSubtree(
            key: const ValueKey(AliadoOrderWebSection.products),
            child: products,
          );
        case AliadoOrderWebSection.payment:
          return KeyedSubtree(
            key: const ValueKey(AliadoOrderWebSection.payment),
            child: payment,
          );
        case AliadoOrderWebSection.delivery:
          return KeyedSubtree(
            key: const ValueKey(AliadoOrderWebSection.delivery),
            child: delivery,
          );
      }
    }

    if (useWebFolder) {
      final sectionBarItems = <OrderWebSectionMeta<AliadoOrderWebSection>>[
        const OrderWebSectionMeta(
          section: AliadoOrderWebSection.tracking,
          label: 'Seguimiento',
          icon: LucideGlyph.truck,
        ),
        OrderWebSectionMeta(
          section: AliadoOrderWebSection.products,
          label: 'Productos',
          icon: LucideGlyph.package,
          badge: chunk.length > 1 ? '${chunk.length}' : null,
        ),
        const OrderWebSectionMeta(
          section: AliadoOrderWebSection.payment,
          label: 'Factura y pago',
          icon: LucideGlyph.receiptText,
        ),
        const OrderWebSectionMeta(
          section: AliadoOrderWebSection.delivery,
          label: 'Entrega',
          icon: LucideGlyph.mapPin,
        ),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.summaryBuilder?.call(context, chunk) ?? widget.summary,
          SizedBox(height: gap),
          if (providers.length > 1) ...[
            _ProviderSelector(
              providers: providers,
              selectedOwner: request.ownerId,
              onSelected: (owner) => setState(() => _owner = owner),
            ),
            SizedBox(height: gap),
          ],
          KeyedSubtree(
            key: ValueKey(
                'aliado-supplier-folder-$_boundOrderId-${request.ownerId}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sections.attention != null) ...[
                  sections.attention!,
                  const SizedBox(height: 12),
                ],
                OrderWebSectionBar<AliadoOrderWebSection>(
                  selected: _activeWebSection,
                  items: sectionBarItems,
                  onSelected: (section) {
                    if (section == _activeWebSection) return;
                    setState(() => _activeWebSection = section);
                  },
                  scrollViewKey:
                      const ValueKey('aliado-order-web-section-scroll'),
                  itemKeyPrefix: 'aliado-order-web-tab',
                ),
                const SizedBox(height: 12),
                if (_activeWebSection == AliadoOrderWebSection.tracking)
                  buildActiveWebSection()
                else
                  OrderDesktopSection(
                      lines: activeChunk,
                      viewer: AppHomeRole.aliado,
                      step: step,
                      onStep: (dest) => dest == OrderDestination.products
                          ? setState(() => _activeWebSection =
                              AliadoOrderWebSection.products)
                          : openStep(dest),
                      onSummary: () => setState(() =>
                          _activeWebSection = AliadoOrderWebSection.tracking),
                      destination: switch (_activeWebSection) {
                        AliadoOrderWebSection.products =>
                          OrderDestination.products,
                        AliadoOrderWebSection.payment => OrderDestination.sale,
                        AliadoOrderWebSection.delivery =>
                          OrderDestination.transport,
                        AliadoOrderWebSection.tracking =>
                          OrderDestination.tracking,
                      },
                      child: buildActiveWebSection()),
                if (_activeWebSection == AliadoOrderWebSection.delivery) ...[
                  const SizedBox(height: 16),
                  history
                ],
              ],
            ),
          ),
        ],
      );
    }

    final primary = [
      tracking,
      if (sections.receipt != null) sections.receipt!,
      products,
      payment,
    ];
    final secondary = [delivery, supplier];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      widget.summaryBuilder?.call(context, chunk) ?? widget.summary,
      SizedBox(height: gap),
      if (providers.length > 1) ...[
        _ProviderSelector(
            providers: providers,
            selectedOwner: request.ownerId,
            onSelected: (owner) => setState(() => _owner = owner)),
        SizedBox(height: gap),
      ],
      // Remount supplier-specific forms on selection; an ordinary data refresh
      // keeps their state because this key remains stable.
      KeyedSubtree(
        key: ValueKey('supplier-detail-${request.ownerId}'),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ...guidance,
          if (sections.attention != null) ...[
            sections.attention!,
            const SizedBox(height: 16),
          ],
          OrderDetailColumns(
              primary: primary,
              secondary: secondary,
              compact: compact,
              mobileOrder: [
                tracking,
                if (sections.receipt != null)
                  KeyedSubtree(key: _receiptKey, child: sections.receipt!),
                if (compact) _DetailTile(child: history),
                products,
                delivery,
                payment,
                supplier,
              ]),
          if (sections.afterSales != null) ...[
            const SizedBox(height: 16),
            OrderDetailSection(
                title: 'Después de la entrega',
                icon: Icons.verified_outlined,
                child: sections.afterSales!),
          ],
        ]),
      ),
    ]);
  }
}

class _ProviderSelector extends StatelessWidget {
  const _ProviderSelector(
      {required this.providers,
      required this.selectedOwner,
      required this.onSelected});
  final List<List<TransactionRequestModel>> providers;
  final String selectedOwner;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = OrderListColors.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Text('Almacenes de tu compra',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.ink))),
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (var i = 0; i < providers.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Builder(builder: (context) {
                final provider = providers[i];
                final entry = OrderListEntry(provider);
                final selected = provider.first.ownerId == selectedOwner;
                return Semantics(
                  button: true,
                  selected: selected,
                  child: Material(
                    color: selected ? colors.soft : colors.surface,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                            color: selected ? colors.accent : colors.border)),
                    child: InkWell(
                      onTap: () => onSelected(provider.first.ownerId),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: 240,
                        padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          MaterialLucideIcon(
                              selected
                                  ? Icons.check_circle
                                  : Icons.storefront_outlined,
                              size: 20,
                              color: colors.accent),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(provider.first.displaySupplierName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: colors.ink)),
                                const SizedBox(height: 4),
                                Text(entry.status,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: entry.statusColor(context))),
                              ])),
                        ]),
                      ),
                    ),
                  ),
                );
              }),
            ],
          ])),
    ]);
  }
}

class _DetailTile extends StatelessWidget {
  const _DetailTile({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: OrderListColors.of(context).detailSurface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: child,
        ),
      );
}

class _DetailInset extends StatelessWidget {
  const _DetailInset({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(11),
        ),
        child: child,
      );
}

class _SupplierContact extends StatelessWidget {
  const _SupplierContact({
    required this.request,
    required this.compact,
    this.viewerProfile,
    this.onMessage,
  });
  final TransactionRequestModel request;
  final bool compact;
  final ProfileModel? viewerProfile;
  final VoidCallback? onMessage;

  Widget _compactContact(BuildContext context) {
    final colors = OrderListColors.of(context);
    final name = request.displaySupplierName;
    final profile = viewerProfile;
    final meta = TextStyle(fontSize: 12, color: colors.secondary);
    return _DetailInset(
        child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const ClipOval(
              child: ImporterCatalogLogo(storagePath: null, size: 54)),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name.isEmpty ? 'Almacén' : name,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: colors.ink)),
              Text('Almacén', style: meta),
            ],
          )),
        ]),
        if (onMessage != null) ...[
          const SizedBox(height: 7),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: onMessage,
              icon: const LucideIcon(LucideGlyph.messageCircle, size: 17),
              label: const Text('Mensaje'),
            ),
          ),
        ],
        if (profile != null && request.ownerId.trim().isNotEmpty) ...[
          Divider(height: 10, color: colors.border),
          Center(
              child: TextButton(
            onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
              builder: (_) => ImporterStoreProfileScreen(
                  importerId: request.ownerId, viewer: profile),
            )),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Text('Ver tienda'),
              SizedBox(width: 5),
              MaterialLucideIcon(Icons.arrow_forward, size: 16),
            ]),
          )),
        ],
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = OrderListColors.of(context);
    if (compact) return _compactContact(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          request.displaySupplierName.isNotEmpty
              ? request.displaySupplierName.trim()
              : 'Almacén',
          style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 1.4,
              color: colors.ink)),
      if (onMessage != null) ...[
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: onMessage,
            icon: const LucideIcon(LucideGlyph.messageCircle, size: 17),
            label: const Text('Mensaje'),
          ),
        ),
      ],
    ]);
  }
}
