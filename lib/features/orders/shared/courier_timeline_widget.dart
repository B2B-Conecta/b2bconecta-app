import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'transaction_request_model.dart';
import 'transaction_request_status.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'b2b_orders_panel_layout.dart';
import 'order_list_colors.dart';
import 'order_logistic_summary.dart';

/// «Recibido» se cierra al tomar el pedido en operación (en preparación o posterior).
bool _recibidoDoneMotoconecta(TransactionRequestModel r) {
  return r.atEnPreparacion != null ||
      r.status == TransactionRequestStatus.enPreparacion ||
      r.status == TransactionRequestStatus.pedidoListo ||
      r.status == TransactionRequestStatus.enTransito ||
      r.status == TransactionRequestStatus.enviado ||
      r.status == TransactionRequestStatus.entregado;
}

String _recibidoSubtitle(TransactionRequestModel r, {AppHomeRole? viewerRole}) {
  if (_recibidoDoneMotoconecta(r)) {
    if (viewerRole == AppHomeRole.importador) {
      return 'B2B Conecta inició la preparación de este pedido';
    }
    return 'B2B Conecta tomó el pedido y está en preparación.';
  }
  if (viewerRole == AppHomeRole.importador) {
    return 'Pedido nuevo · seguimiento en solo lectura; B2B Conecta marca la preparación';
  }
  return 'Solicitud enviada · B2B Conecta confirmará y preparará el pedido.';
}

bool _recibidoDone(TransactionRequestModel r) {
  return _recibidoDoneMotoconecta(r);
}

/// MotoConecta sin columnas `at_*` populadas: decide pasos completados según [TransactionRequestModel.status].
int _motoconectaTimelineRank(String status) {
  switch (status) {
    case TransactionRequestStatus.pendiente:
      return 0;
    case TransactionRequestStatus.aprobadoAdmin:
    case TransactionRequestStatus.enPreparacion:
      return 1;
    case TransactionRequestStatus.pedidoListo:
      return 2;
    case TransactionRequestStatus.enTransito:
    case TransactionRequestStatus.enviado:
      return 3;
    case TransactionRequestStatus.entregado:
      return 4;
    default:
      return 0;
  }
}

bool _pasoPreparacionHecho(TransactionRequestModel r) {
  if (r.atEnPreparacion != null) return true;
  return _motoconectaTimelineRank(r.status) >= 2;
}

bool _pasoListoHecho(TransactionRequestModel r) {
  if (r.atPedidoListo != null) return true;
  return _motoconectaTimelineRank(r.status) >= 3;
}

bool _pasoEnCaminoHecho(TransactionRequestModel r) {
  if (r.atEnTransito != null) return true;
  return _motoconectaTimelineRank(r.status) >= 4;
}

bool _pasoEntregadoHecho(TransactionRequestModel r) {
  if (r.atEntregado != null) return true;
  return r.status == TransactionRequestStatus.entregado;
}

/// Barra superior: avance por fase actual (en preparación ≈ 40 %), no solo pasos con `done`.
double _timelineBarProgress(TransactionRequestModel r) {
  if (r.status == TransactionRequestStatus.rechazado) return 0;
  final rank = _motoconectaTimelineRank(r.status);
  return (rank.clamp(0, 4) + 1) / 5.0;
}

String _enPreparacionSubtitle(
  TransactionRequestModel r, {
  AppHomeRole? viewerRole,
}) {
  if (viewerRole == AppHomeRole.importador) {
    final p = r.resumenProveedoresLineaTimeline;
    if (p != null && p.isNotEmpty) {
      return 'Preparación en su almacén · $p';
    }
    return 'Preparación en su almacén (pedido de la tienda minorista vía B2B Conecta)';
  }
  // Minorista / default: solo Almacén [Estado], nunca business_name.
  final warehouse = r.displaySupplierName.trim();
  if (warehouse.isNotEmpty) {
    return '$warehouse alistando mercancía';
  }
  return 'Almacén alistando mercancía';
}

String _enCaminoRecogidaSubtitle(TransactionRequestModel r) {
  final enRuta = r.status == TransactionRequestStatus.enTransito ||
      r.status == TransactionRequestStatus.enviado;
  if (!enRuta) {
    return 'B2B Conecta marcará «En tránsito» cuando el despacho esté listo.';
  }
  final eta = r.transitEtaResumenEs;
  if (eta != null && r.hasTransitEta) {
    return 'Mercancía en camino · llegada estimada: $eta';
  }
  return 'B2B Conecta despachó la mercancía hacia el taller';
}

String _listoParaDespachoSubtitle(TransactionRequestModel r) {
  return 'Listo para despacho; adjunte la factura si aún falta. B2B Conecta marca el tránsito.';
}

/// Escritorio: `20/11/2026 3:06 PM`. El panel estrecho conserva la hora de 24 h.
String _timelineStamp(BuildContext context, DateTime? at) {
  final desktop = MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
  return desktop ? formatEsShortDateTime12h(at) : formatEsShortDateTime(at);
}

/// Línea de tiempo visual estilo courier (FedEx/DHL) para el ciclo logístico del pedido.
class CourierTimelineWidget extends StatelessWidget {
  const CourierTimelineWidget({
    super.key,
    required this.request,
    this.compact = false,
    this.viewerRole,

    /// En listados con varias líneas, mostrar el título solo en la primera instancia del widget.
    this.showHeading = true,

    /// Dentro de una sección colapsable: sin caja blanca ni sombra extra.
    this.embedded = false,

    /// La barra lineal. En el detalle web ya la cubre el stepper de fases.
    this.showProgressBar = true,
    this.historyOnly = false,

    /// Partidas hermanas del mismo proveedor: conserva eventos históricos aunque la línea de referencia esté atrasada.
    this.groupLines,
  });

  final TransactionRequestModel request;
  final List<TransactionRequestModel>? groupLines;
  final bool compact;

  /// Ajusta copy del paso «En preparación» (p. ej. importador prepara en su almacén).
  final AppHomeRole? viewerRole;

  /// Si es false, no se muestra el rótulo «Seguimiento del envío» (evita duplicados en el mismo panel).
  final bool showHeading;

  /// Sin decoración exterior cuando ya está dentro de otra tarjeta.
  final bool embedded;

  /// Si es false, solo se listan los hitos (la barra vive en el stepper).
  final bool showProgressBar;

  /// Show reached milestones and the current step, without future placeholders.
  final bool historyOnly;

  Future<void> _openMaps(BuildContext context, String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enlace de mapa no válido.')),
      );
      return;
    }
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!context.mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo abrir el mapa.')),
      );
    }
  }

  static DateTime? _earliestDate(Iterable<DateTime?> dates) {
    DateTime? best;
    for (final d in dates) {
      if (d == null) continue;
      if (best == null || d.isBefore(best)) best = d;
    }
    return best;
  }

  static DateTime? _latestDate(Iterable<DateTime?> dates) {
    DateTime? best;
    for (final d in dates) {
      if (d == null) continue;
      if (best == null || d.isAfter(best)) best = d;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final r = request;
    final scope = (groupLines != null && groupLines!.isNotEmpty)
        ? groupLines!
        : <TransactionRequestModel>[r];
    if (scope.every((l) => l.status == TransactionRequestStatus.rechazado)) {
      return _rejectedCard(context, r, showHeading: showHeading);
    }
    final activeScope = scope
        .where((l) => l.status != TransactionRequestStatus.rechazado)
        .toList(growable: false);
    final pool = activeScope.isEmpty ? scope : activeScope;
    final hasDiscrepancy = providerGroupHasStageDiscrepancy(pool);

    final createdAt = _earliestDate(pool.map((l) => l.createdAt)) ?? r.createdAt;
    final atEnPreparacion =
        _earliestDate(pool.map((l) => l.atEnPreparacion)) ?? r.atEnPreparacion;
    final atPedidoListo =
        _earliestDate(pool.map((l) => l.atPedidoListo)) ?? r.atPedidoListo;
    final atTransporteAsignado =
        _earliestDate(pool.map((l) => l.transporteAsignacionAt)) ??
            r.transporteAsignacionAt;
    final atEnTransito =
        _earliestDate(pool.map((l) => l.atEnTransito)) ?? r.atEnTransito;
    final atEntregado =
        _latestDate(pool.map((l) => l.atEntregado)) ?? r.atEntregado;
    final anyEntregadoHistorico = hasDiscrepancy &&
        pool.any((l) => l.status == TransactionRequestStatus.entregado);

    final theme = OrderListColors.of(context).theme;

    final pickup = historyOnly && r.customerPickup;
    final steps = <_CourierStep>[
      _CourierStep(
        icon: Icons.inventory_2_outlined,
        title: 'Recibido',
        subtitle: historyOnly
            ? 'La tienda minorista envió la solicitud.'
            : _recibidoSubtitle(r, viewerRole: viewerRole),
        at: historyOnly ? createdAt : (atEnPreparacion ?? createdAt),
        done: _recibidoDone(r),
        current: r.status == TransactionRequestStatus.pendiente ||
            (historyOnly && r.status == TransactionRequestStatus.aprobadoAdmin),
      ),
      _CourierStep(
        icon: Icons.precision_manufacturing_outlined,
        title: 'En preparación',
        subtitle: hasDiscrepancy && !_pasoPreparacionHecho(r) && atEnPreparacion != null
            ? 'Evento histórico registrado en partida del proveedor.'
            : _enPreparacionSubtitle(r, viewerRole: viewerRole),
        at: atEnPreparacion,
        done: _pasoPreparacionHecho(r),
        current: r.status == TransactionRequestStatus.enPreparacion,
      ),
      _CourierStep(
        icon: Icons.fact_check_outlined,
        title: pickup ? 'Listo para retirar' : 'Listo para despacho',
        subtitle: hasDiscrepancy && !_pasoListoHecho(r) && atPedidoListo != null
            ? 'Evento histórico registrado en partida del proveedor.'
            : (pickup
                ? 'Disponible para retiro en tienda'
                : _listoParaDespachoSubtitle(r)),
        at: atPedidoListo,
        done: _pasoListoHecho(r),
        current: r.status == TransactionRequestStatus.pedidoListo,
      ),
      if (atTransporteAsignado != null)
        _CourierStep(
          icon: Icons.directions_car_outlined,
          title: 'Transporte asignado',
          subtitle: hasDiscrepancy
              ? 'Evento histórico registrado en partida del proveedor.'
              : 'Logística asignada por B2B Conecta.',
          at: atTransporteAsignado,
          done: !hasDiscrepancy,
          current: false,
        ),
      if (!pickup ||
          atEnTransito != null ||
          r.status == TransactionRequestStatus.enTransito ||
          r.status == TransactionRequestStatus.enviado)
        _CourierStep(
          icon: Icons.local_shipping_outlined,
          title: 'En camino',
          subtitle: hasDiscrepancy && !_pasoEnCaminoHecho(r) && atEnTransito != null
              ? 'Evento histórico registrado en partida del proveedor.'
              : (historyOnly && r.status == TransactionRequestStatus.entregado
                  ? 'B2B Conecta despachó la mercancía.'
                  : _enCaminoRecogidaSubtitle(r)),
          at: atEnTransito,
          done: _pasoEnCaminoHecho(r),
          current: r.status == TransactionRequestStatus.enTransito ||
              r.status == TransactionRequestStatus.enviado,
          trailing: r.status == TransactionRequestStatus.enTransito &&
                  r.hasAdminRutaMapsUrl &&
                  !(viewerRole == AppHomeRole.importador &&
                      r.esPedidoIntermediado)
              ? TextButton.icon(
                  onPressed: () => _openMaps(context, r.adminRutaMapsUrl!),
                  icon: const MaterialLucideIcon(Icons.map_outlined, size: 16),
                  label: const Text('Ruta en Maps'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                )
              : null,
        ),
      _CourierStep(
        icon: Icons.home_work_outlined,
        title: pickup ? 'Retirado' : 'Entregado',
        subtitle: anyEntregadoHistorico && !_pasoEntregadoHecho(r)
            ? 'Evento histórico en una partida (otras partidas del proveedor siguen pendientes).'
            : (viewerRole == AppHomeRole.importador && r.esPedidoIntermediado
                ? 'Entrega cerrada por B2B Conecta'
                : (pickup
                    ? 'La tienda minorista retiró el pedido'
                    : 'Cierre en taller de la tienda minorista')),
        at: atEntregado,
        done: _pasoEntregadoHecho(r) && !hasDiscrepancy,
        current: r.status == TransactionRequestStatus.entregado && !hasDiscrepancy,
      ),
    ];

    final barProgress = _timelineBarProgress(r);
    final milestones = historyOnly
        ? steps
            .where((step) => step.done || step.current || step.at != null)
            .toList()
        : steps;

    final headingSize = compact ? 12.5 : 13.5;
    final timelineBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showProgressBar) ...[
          _ProgressBar(
            steps: steps,
            compact: compact,
            progressValue: barProgress,
            showStepIcons: !embedded,
          ),
          SizedBox(height: compact ? 10 : 14),
        ],
        ...List.generate(milestones.length, (i) {
          final s = milestones[i];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (i > 0)
                Divider(
                  height: compact ? 12 : 16,
                  color: AppColors.divider,
                ),
              _StepRow(
                step: s,
                compact: compact,
              ),
            ],
          );
        }),
        if (milestones.isEmpty)
          const Text('Todavía no hay hitos de envío registrados.'),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeading) ...[
          Text(
            'Seguimiento del envío',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: headingSize,
              color: AppColors.textPrimary,
            ),
          ),
          SizedBox(height: compact ? 6 : 8),
        ],
        if (embedded)
          timelineBody
        else
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.borderSubtle),
              boxShadow: [
                BoxShadow(
                  color: theme.textPrimary.withOpacity(0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 10 : 14,
                compact ? 10 : 14,
                compact ? 10 : 14,
                compact ? 10 : 14,
              ),
              child: timelineBody,
            ),
          ),
      ],
    );
  }

  Widget _rejectedCard(
    BuildContext context,
    TransactionRequestModel r, {
    required bool showHeading,
  }) {
    final cancel = r.canceladoPorAliado;
    final cancelImp = r.canceladoPorImportador;
    final m = r.aliadoCancelacionMotivo;
    final mImp = r.importadorCancelacionMotivo;
    final mAnula = r.motolinkAnulacionMotivo;
    final anulM = r.anuladoPorMotolink;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeading) ...[
          Text(
            'Seguimiento del envío',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Material(
          color: Colors.red.shade50,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MaterialLucideIcon(Icons.cancel_outlined,
                        color: Colors.red.shade800),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        anulM
                            ? 'Pedido anulado por B2B Conecta · '
                                '${_timelineStamp(context, r.atRechazado ?? r.updatedAt)}'
                            : (cancelImp
                                ? 'Pedido cancelado por proveedor · '
                                    '${_timelineStamp(context, r.atRechazado ?? r.updatedAt)}'
                                : (cancel
                                    ? 'Solicitud cancelada · '
                                        '${_timelineStamp(context, r.atRechazado ?? r.updatedAt)}'
                                    : 'Pedido rechazado · '
                                        '${_timelineStamp(context, r.atRechazado ?? r.updatedAt)}')),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: Colors.red.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
                if (anulM && mAnula != null && mAnula.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Motivo (B2B Conecta): $mAnula',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.3,
                      color: Colors.red.shade900,
                    ),
                  ),
                ] else if (cancelImp &&
                    mImp != null &&
                    mImp.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Motivo (proveedor): $mImp',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.3,
                      color: Colors.red.shade900,
                    ),
                  ),
                ] else if (cancel && m != null && m.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Motivo registrado: $m',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.3,
                      color: Colors.red.shade900,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CourierStep {
  const _CourierStep({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.at,
    required this.done,
    required this.current,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final DateTime? at;
  final bool done;
  final bool current;
  final Widget? trailing;
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.steps,
    required this.compact,
    required this.progressValue,
    this.showStepIcons = true,
  });

  final List<_CourierStep> steps;
  final bool compact;
  final double progressValue;
  final bool showStepIcons;

  @override
  Widget build(BuildContext context) {
    final density = B2bOrderCardDensityScope.of(context);
    final web = density.isDesktop && compact;
    final progress = progressValue.clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: progress.clamp(0.0, 1.0),
            minHeight: web ? 4 : (compact ? 5 : 7),
            backgroundColor: AppColors.borderSubtle,
            color: AppColors.brand,
          ),
        ),
        if (showStepIcons) ...[
          SizedBox(height: web ? 4 : (compact ? 6 : 8)),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: steps.map((s) {
              final color = s.done
                  ? AppColors.brand
                  : (s.current ? AppColors.brandAccent : AppColors.textMuted);
              return MaterialLucideIcon(
                s.icon,
                size: web ? 14 : (compact ? 18 : 22),
                color: color,
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.compact});

  final _CourierStep step;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final density = B2bOrderCardDensityScope.of(context);
    final web = density.isDesktop && compact;
    final s = step;
    final color = s.done
        ? AppColors.brand
        : (s.current ? AppColors.brandAccent : AppColors.textMuted);
    final iconBox = web ? 26.0 : (compact ? 32.0 : 36.0);
    final iconSize = web ? 13.0 : (compact ? 16.0 : 18.0);
    final titleSize = web ? 11.0 : (compact ? 12.0 : 13.0);
    final subSize = web ? 9.5 : (compact ? 10.0 : 11.0);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: iconBox,
          height: iconBox,
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            shape: BoxShape.circle,
            border: Border.all(color: color.withOpacity(0.5)),
          ),
          child: MaterialLucideIcon(s.icon, size: iconSize, color: color),
        ),
        SizedBox(width: web ? 6 : (compact ? 8 : 10)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: titleSize,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (s.done)
                    MaterialLucideIcon(
                      Icons.check_circle,
                      size: web ? 15 : (compact ? 17 : 19),
                      color: AppColors.brand,
                    ),
                ],
              ),
              Text(
                s.subtitle,
                style: TextStyle(
                  fontSize: subSize,
                  color: AppColors.textSecondary,
                  height: 1.25,
                ),
              ),
              if (s.at != null) ...[
                const SizedBox(height: 2),
                Text(
                  _timelineStamp(context, s.at),
                  style: TextStyle(
                    fontSize: subSize,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
              if (s.trailing != null) ...[
                const SizedBox(height: 4),
                s.trailing!,
              ],
            ],
          ),
        ),
      ],
    );
  }
}
