import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/main_shell_tab.dart';
import '../../app/theme/b2b_theme_extension.dart';
import '../../core/widgets/lucide_icon.dart';
import 'induction_window.dart';

enum RetailerTourStop {
  home,
  catalog,
  product,
  cart,
  address,
  delivery,
  review
}

enum RetailerCartTopic { shipping, minimums, delivery }

final _session = ValueNotifier<({String profileId, int run})?>(null);
int _run = 0;

ValueListenable<Object?> get retailerTourSession => _session;

bool isRetailerTourFor(String profileId) =>
    _session.value?.profileId == profileId;

String _dismissalKey(String profileId) =>
    'retailer_induction_dismissed_$profileId';

Future<void> _dismissRetailerTour() async {
  final session = _session.value;
  if (session == null) return;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_dismissalKey(session.profileId), true);
}

void endRetailerTour({bool remember = false}) {
  if (remember) unawaited(_dismissRetailerTour());
  _session.value = null;
}

void _startRetailerTour(String profileId) {
  _session.value = (profileId: profileId, run: ++_run);
  MainShellTabController.navigateToHomeTab();
}

Future<void> showRetailerInductionIfNeeded(BuildContext context,
    {required String profileId, required DateTime? endsAt}) async {
  if (_session.value != null || !isInductionWindowOpen(endsAt)) return;
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_dismissalKey(profileId)) == true ||
      !context.mounted ||
      _session.value != null ||
      !isInductionWindowOpen(endsAt)) return;
  _startRetailerTour(profileId);
}

Future<void> showRetailerInduction(BuildContext context,
    {required String profileId}) async {
  final start = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Guía de compra'),
      content: const Text(
        'Te acompañamos desde el catálogo hasta la revisión de tu compra.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Ahora no'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Iniciar recorrido'),
        ),
      ],
    ),
  );
  if (context.mounted && start == true) _startRetailerTour(profileId);
}

class RetailerTourButton extends StatelessWidget {
  const RetailerTourButton({super.key, required this.profileId});

  final String profileId;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => showRetailerInduction(context, profileId: profileId),
      icon: const LucideIcon(LucideGlyph.sparkles, size: 18),
      label: const Text('Guía de compra'),
    );
  }
}

class RetailerTourTarget extends StatefulWidget {
  const RetailerTourTarget({super.key, required this.child, this.topic});

  final Widget child;
  final RetailerCartTopic? topic;

  @override
  State<RetailerTourTarget> createState() => _RetailerTourTargetState();
}

class _RetailerTourTargetState extends State<RetailerTourTarget> {
  _RetailerTourScreenState? _tour;

  @override
  Widget build(BuildContext context) {
    _tour = context.findAncestorStateOfType<_RetailerTourScreenState>();
    if (_tour == null) return widget.child;
    _tour!.track(context, widget.topic);
    return SizeChangedLayoutNotifier(child: widget.child);
  }

  @override
  void dispose() {
    _tour?.untrack(context);
    super.dispose();
  }
}

class RetailerTourScreen extends StatefulWidget {
  const RetailerTourScreen({
    super.key,
    required this.stop,
    required this.child,
    this.onNext,
    this.catalogHint,
    this.productHint,
    this.cartBlockedReason,
    this.minimumsMet = true,
    this.enabled = true,
  });

  final RetailerTourStop stop;
  final Widget child;
  final VoidCallback? onNext;
  final String? catalogHint;
  final String? productHint;
  final String? cartBlockedReason;
  final bool minimumsMet;
  final bool enabled;

  @override
  State<RetailerTourScreen> createState() => _RetailerTourScreenState();
}

class _RetailerTourScreenState extends State<RetailerTourScreen> {
  final _layer = GlobalKey();
  final _targets = <BuildContext, RetailerCartTopic?>{};
  RetailerCartTopic _topic = RetailerCartTopic.shipping;
  Rect? _hole;
  bool _queued = false;
  (RetailerTourStop, RetailerCartTopic?)? _revealedTarget;
  int? _runId;

  RetailerCartTopic? get _targetTopic =>
      widget.stop == RetailerTourStop.cart && widget.cartBlockedReason == null
          ? _topic
          : null;

  bool get _visible =>
      _session.value != null &&
      widget.enabled &&
      (ModalRoute.isCurrentOf(context) ?? true);

  @override
  void didUpdateWidget(covariant RetailerTourScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stop != widget.stop ||
        oldWidget.cartBlockedReason != widget.cartBlockedReason) {
      _hole = null;
      _revealedTarget = null;
      if (widget.stop == RetailerTourStop.cart &&
          (oldWidget.stop != widget.stop || widget.cartBlockedReason != null)) {
        _topic = RetailerCartTopic.shipping;
      }
    }
  }

  void track(BuildContext target, RetailerCartTopic? topic) {
    _targets[target] = topic;
    if (_session.value != null) _measure();
  }

  void untrack(BuildContext target) {
    if (_targets.containsKey(target)) {
      _targets.remove(target);
      _measure();
    }
  }

  void _measure() {
    if (_queued || _session.value == null) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (!mounted || !_visible) return;
      final layer = _layer.currentContext?.findRenderObject();
      if (layer is! RenderBox || !layer.hasSize) return;
      final bounds = Offset.zero & layer.size;
      Rect? next;
      BuildContext? offscreen;
      _targets.removeWhere((target, _) => !target.mounted);
      for (final MapEntry(key: target, value: topic) in _targets.entries) {
        if (topic != _targetTopic) continue;
        final box = target.findRenderObject();
        if (box is! RenderBox ||
            !box.attached ||
            !box.hasSize ||
            box.size.isEmpty) continue;
        final offset = box.localToGlobal(Offset.zero, ancestor: layer);
        final rect = (offset & box.size).inflate(4);
        if (!rect.isFinite) continue;
        var visible = rect.intersect(bounds);
        for (RenderObject? parent = box.parent;
            parent != null && parent != layer;
            parent = parent.parent) {
          if (parent is RenderAbstractViewport) {
            visible = visible.intersect(MatrixUtils.transformRect(
              parent.getTransformTo(layer),
              parent.paintBounds,
            ));
          }
        }
        if (visible.width >= 16 &&
            visible.height >= 16 &&
            visible.contains(rect.center)) {
          final cap = bounds.height * .45;
          next = visible.height > cap
              ? Rect.fromLTWH(visible.left, visible.top, visible.width, cap)
              : visible;
          break;
        }
        offscreen ??= target;
      }
      final target = (widget.stop, _targetTopic);
      if (next == null &&
          offscreen != null &&
          (_targetTopic != null || widget.stop == RetailerTourStop.review) &&
          _revealedTarget != target) {
        _revealedTarget = target;
        unawaited(Scrollable.ensureVisible(offscreen, alignment: .25));
        _measure();
      }
      if (_hole != next) setState(() => _hole = next);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _changeTopic(int delta) {
    setState(() {
      _topic = RetailerCartTopic.values[_topic.index + delta];
      _hole = null;
      _revealedTarget = null;
    });
  }

  (String, String) _copy() => switch (widget.stop) {
        RetailerTourStop.home => (
            '1 de 9 · Inicio',
            'Busca por nombre o código, o abre el catálogo. Si hay ofertas vigentes, toca el megáfono de Promociones para verlas.',
          ),
        RetailerTourStop.catalog => (
            '2 de 9 · Catálogo y filtros',
            widget.onNext == null
                ? widget.catalogHint ??
                    'No hay un repuesto disponible para continuar con esta búsqueda. Cambia los filtros o prueba otro nombre o código.'
                : 'Usa los filtros y elige un repuesto. También puedes abrir uno disponible para seguir la guía.',
          ),
        RetailerTourStop.product => (
            '3 de 9 · Ficha y cantidad',
            widget.productHint ??
                'Revisa el mínimo y la disponibilidad del repuesto. Agrégalo a tu bolsa y ábrela para continuar.',
          ),
        RetailerTourStop.cart when widget.cartBlockedReason != null => (
            'Tu bolsa',
            widget.cartBlockedReason!,
          ),
        RetailerTourStop.cart => switch (_topic) {
            RetailerCartTopic.shipping => (
                '4 de 9 · Condiciones de envío',
                'El envío puede estar incluido o tener un costo que depende del proveedor, el monto y el destino.',
              ),
            RetailerCartTopic.minimums => (
                '5 de 9 · Mínimos del proveedor',
                'Revisa cuánto te falta. Si hay un mínimo combinable, puedes sumar unidades de los repuestos elegibles.',
              ),
            RetailerCartTopic.delivery => (
                '6 de 9 · Continuar con la entrega',
                widget.minimumsMet
                    ? 'Elige la moneda que acepta cada proveedor. Puedes cambiarla en Revisión. Pulsa Continuar con la entrega para seguir.'
                    : 'Completa los mínimos pendientes de cada proveedor para habilitar Continuar con la entrega.',
              ),
          },
        RetailerTourStop.address => (
            '7 de 9 · Dirección',
            'Confirma dónde quieres recibir el pedido. Puedes usar tu tienda o elegir otra dirección.',
          ),
        RetailerTourStop.delivery => (
            '8 de 9 · Entrega por proveedor',
            'Revisa el costo y elige entre las opciones de envío o retiro disponibles para cada proveedor.',
          ),
        RetailerTourStop.review => (
            '9 de 9 · Revisión',
            'Verifica cantidades, entrega y totales. Comprueba o cambia la moneda de cada proveedor antes de confirmar. Al cerrar la guía puedes confirmar tu pedido.',
          ),
      };

  List<Widget> _actions() => [
        if (widget.stop == RetailerTourStop.home)
          FilledButton(
            onPressed: MainShellTabController.navigateToAliadoCatalog,
            child: const Text('Abrir catálogo'),
          ),
        if (widget.stop == RetailerTourStop.catalog && widget.onNext != null)
          FilledButton(
            onPressed: widget.onNext,
            child: const Text('Ver repuesto disponible'),
          ),
        if (widget.stop == RetailerTourStop.cart &&
            widget.cartBlockedReason == null) ...[
          if (_topic != RetailerCartTopic.shipping)
            TextButton(
              onPressed: () => _changeTopic(-1),
              child: const Text('Anterior'),
            ),
          if (_topic != RetailerCartTopic.delivery)
            FilledButton(
              onPressed: () => _changeTopic(1),
              child: const Text('Siguiente'),
            ),
        ],
        if (widget.stop == RetailerTourStop.review)
          FilledButton(
            onPressed: () => endRetailerTour(remember: true),
            child: const Text('Terminar guía'),
          ),
      ];

  Widget _card(BuildContext context, double height) {
    final theme = B2BThemeExtension.of(context);
    final (title, message) = _copy();
    final actions = _actions();
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 420, maxHeight: height),
      child: Material(
        color: theme.dialogSurface,
        elevation: 6,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.fromLTRB(14, 4, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title,
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontWeight: FontWeight.w700,
                        )),
                  ),
                  IconButton(
                    tooltip: 'Cerrar guía',
                    onPressed: () => endRetailerTour(remember: true),
                    icon: const MaterialLucideIcon(Icons.close, size: 19),
                  ),
                ],
              ),
              Text(message, style: TextStyle(color: theme.textSecondary)),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 8),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  overflowAlignment: OverflowBarAlignment.end,
                  spacing: 8,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _overlay(BuildContext context, BoxConstraints constraints) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final theme = B2BThemeExtension.of(context);
    final insets = MediaQuery.paddingOf(context);
    final top = insets.top + 12;
    final bottom = constraints.maxHeight - insets.bottom - 12;
    if (bottom <= top) return const SizedBox.shrink();

    final hole = _hole;
    final aboveEnd =
        hole == null ? top : (hole.top - 12).clamp(top, bottom).toDouble();
    final belowStart =
        hole == null ? top : (hole.bottom + 12).clamp(top, bottom).toDouble();
    final above = aboveEnd - top > bottom - belowStart;
    final maxHeight = above ? aboveEnd - top : bottom - belowStart;
    return Stack(
      children: [
        if (hole != null)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _RetailerSpotlight(
                  hole,
                  theme.textPrimary.withOpacity(.32),
                  theme.brand,
                ),
              ),
            ),
          ),
        Positioned(
          left: 12,
          right: 12,
          top: hole == null || above ? null : belowStart,
          bottom: hole == null
              ? constraints.maxHeight - bottom
              : above
                  ? constraints.maxHeight - aboveEnd
                  : null,
          child: Align(child: _card(context, maxHeight)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    return ValueListenableBuilder(
      valueListenable: _session,
      child: widget.child,
      builder: (context, session, screen) {
        if (_runId != session?.run) {
          _runId = session?.run;
          _topic = RetailerCartTopic.shipping;
          _revealedTarget = null;
          _hole = null;
        }
        return Stack(
          key: _layer,
          fit: StackFit.expand,
          children: [
            NotificationListener<SizeChangedLayoutNotification>(
              onNotification: (_) {
                _measure();
                return false;
              },
              child: NotificationListener<ScrollNotification>(
                onNotification: (_) {
                  _measure();
                  return false;
                },
                child: screen!,
              ),
            ),
            if (session != null && widget.enabled && routeIsCurrent)
              Positioned.fill(
                child: LayoutBuilder(builder: (context, constraints) {
                  _measure();
                  return _overlay(context, constraints);
                }),
              ),
          ],
        );
      },
    );
  }
}

class _RetailerSpotlight extends CustomPainter {
  const _RetailerSpotlight(this.hole, this.scrim, this.border);

  final Rect hole;
  final Color scrim;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(hole, const Radius.circular(10));
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(shape);
    canvas.drawPath(mask, Paint()..color = scrim);
    canvas.drawRRect(
      shape,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_RetailerSpotlight oldDelegate) =>
      oldDelegate.hole != hole ||
      oldDelegate.scrim != scrim ||
      oldDelegate.border != border;
}
