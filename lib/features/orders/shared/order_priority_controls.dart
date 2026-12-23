import 'package:motolink_pro_app/core/layout/glass_popup_menu.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/layout/admin_glass_menu.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/aliado_quick_filter.dart';
import 'order_list_colors.dart';
import 'order_list_entry.dart';
import 'pedidos_scope_bar.dart';
import 'transaction_request_model.dart';

/// Stable partition: preserve the existing order inside each priority group.
List<List<TransactionRequestModel>> prioritizePendingOrders(
        List<List<TransactionRequestModel>> groups) =>
    [
      ...groups.where((g) => OrderListEntry(g).awaitingConfirmation),
      ...groups.where((g) => !OrderListEntry(g).awaitingConfirmation),
    ];

class OrderPriorityControls extends StatelessWidget {
  const OrderPriorityControls(
      {super.key,
      required this.scope,
      required this.onScope,
      required this.pendingOnly,
      required this.pendingCount,
      required this.onPending,
      required this.pendingFirst,
      required this.onSort,
      this.compact = false,
      this.glassSort = false,
      this.search,
      this.extra,
      this.pendingLabel = 'Por gestionar'});
  final PedidosListScope scope;
  final ValueChanged<PedidosListScope> onScope;
  final bool pendingOnly;
  final int pendingCount;
  final VoidCallback onPending;
  final bool pendingFirst;
  final ValueChanged<bool> onSort;
  final bool compact;
  final bool glassSort;
  final Widget Function(Widget tools)? search;
  final Widget? extra;
  final String pendingLabel;

  @override
  Widget build(BuildContext context) {
    final colors = OrderListColors.of(context);
    Widget chip(String label, IconData icon, bool selected, VoidCallback tap,
        {bool pending = false, int? count, bool showCompactIcon = true}) {
      if (compact) {
        return AliadoQuickFilterChip(
          label: label,
          selected: selected,
          onTap: tap,
          icon: showCompactIcon ? MaterialLucideIcon(icon) : null,
          trailing: count == null
              ? null
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.theme.warningBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text('$count',
                        style: TextStyle(
                            color: colors.pendingAccent,
                            fontSize: 11,
                            height: 1,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
        );
      }
      final tone = pending ? colors.pendingAccent : colors.accent;
      return Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            selected: selected,
            onSelected: (_) => tap(),
            showCheckmark: false,
            avatar: MaterialLucideIcon(icon,
                size: 17, color: selected ? tone : colors.secondary),
            selectedColor: tone.withOpacity(.12),
            backgroundColor: colors.surface,
            side: BorderSide(
                color: selected ? tone.withOpacity(.3) : colors.border),
            label: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(label),
              if (count != null) ...[
                const SizedBox(width: 7),
                Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                        color: colors.pendingAccent.withOpacity(.15),
                        borderRadius: BorderRadius.circular(10)),
                    child: Text('$count',
                        style: TextStyle(
                            color: colors.pendingAccent,
                            fontWeight: FontWeight.w700))),
              ],
            ]),
            labelStyle: TextStyle(
                fontSize: 12,
                color: selected ? tone : colors.secondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500),
            materialTapTargetSize: MaterialTapTargetSize.padded,
          ));
    }

    final chips = <Widget>[
      chip(
          'Todos',
          Icons.receipt_long_outlined,
          !pendingOnly && scope == PedidosListScope.todos,
          () => onScope(PedidosListScope.todos),
          showCompactIcon: false),
      chip(pendingLabel, Icons.schedule_outlined, pendingOnly, onPending,
          pending: true, count: pendingCount),
      chip(
          'En curso',
          Icons.local_shipping_outlined,
          !pendingOnly && scope == PedidosListScope.enCurso,
          () => onScope(PedidosListScope.enCurso)),
      chip(
          'Entregados',
          Icons.check_circle_outline,
          !pendingOnly && scope == PedidosListScope.entregados,
          () => onScope(PedidosListScope.entregados)),
      chip(
          'Cancelados',
          Icons.block_outlined,
          !pendingOnly && scope == PedidosListScope.cancelados,
          () => onScope(PedidosListScope.cancelados)),
    ];
    final tabs = compact
        ? AliadoQuickFilterRow(children: chips)
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: chips),
          );
    final sortLabel = pendingFirst ? 'Pendientes primero' : 'Orden habitual';
    final sort = glassSort
        ? AdminGlassMenu(
            menuChildren: [
              for (final value in [true, false])
                Semantics(
                  selected: value == pendingFirst,
                  child: MenuItemButton(
                    leadingIcon: SizedBox(
                      width: 17,
                      child: value == pendingFirst
                          ? const LucideIcon(LucideGlyph.check, size: 17)
                          : null,
                    ),
                    onPressed: () => onSort(value),
                    child:
                        Text(value ? 'Pendientes primero' : 'Orden habitual'),
                  ),
                ),
            ],
            builder: (_, controller, __) => Semantics(
              button: true,
              label: 'Ordenar pedidos',
              child: InkWell(
                onTap: controller.open,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: AliadoSortLabel(label: sortLabel),
                ),
              ),
            ),
          )
        : GlassPopupMenuButton<bool>(
            tooltip: 'Ordenar pedidos',
            initialValue: pendingFirst,
            onSelected: onSort,
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                  value: true,
                  checked: pendingFirst,
                  child: const Text('Pendientes primero')),
              CheckedPopupMenuItem(
                  value: false,
                  checked: !pendingFirst,
                  child: const Text('Orden habitual')),
            ],
            child: compact
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: AliadoSortLabel(label: sortLabel),
                  )
                : Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      MaterialLucideIcon(Icons.swap_vert,
                          size: 18, color: colors.secondary),
                      const SizedBox(width: 5),
                      if (search == null)
                        Text(sortLabel,
                            style: TextStyle(
                                fontSize: 12, color: colors.secondary)),
                      const SizedBox(width: 4),
                      MaterialLucideIcon(Icons.expand_more,
                          size: 18, color: colors.secondary),
                    ])),
          );
    if (!compact && search != null) {
      final options = <(String, bool, VoidCallback)>[
        (
          'Todos',
          !pendingOnly && scope == PedidosListScope.todos,
          () => onScope(PedidosListScope.todos)
        ),
        ('$pendingLabel ($pendingCount)', pendingOnly, onPending),
        (
          'En curso',
          !pendingOnly && scope == PedidosListScope.enCurso,
          () => onScope(PedidosListScope.enCurso)
        ),
        (
          'Entregados',
          !pendingOnly && scope == PedidosListScope.entregados,
          () => onScope(PedidosListScope.entregados)
        ),
        (
          'Cancelados',
          !pendingOnly && scope == PedidosListScope.cancelados,
          () => onScope(PedidosListScope.cancelados)
        ),
      ];
      final selector = GlassPopupMenuButton<int>(
          tooltip: 'Estado del pedido',
          onSelected: (i) => options[i].$3(),
          itemBuilder: (_) => [
                for (var i = 0; i < options.length; i++)
                  CheckedPopupMenuItem(
                      value: i,
                      checked: options[i].$2,
                      child: Text(options[i].$1))
              ],
          child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
              decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.border)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(options.firstWhere((e) => e.$2).$1,
                    style: TextStyle(
                        color: colors.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
                const SizedBox(width: 22),
                const Icon(Icons.expand_more, size: 18)
              ])));
      return search!(Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [selector, sort, if (extra != null) extra!]));
    }
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 1000 ||
          MediaQuery.textScalerOf(context).scale(12) > 17) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tabs,
              Align(
                  alignment:
                      compact ? Alignment.centerLeft : Alignment.centerRight,
                  child: sort)
            ]);
      }
      return Row(
          children: [Expanded(child: tabs), const SizedBox(width: 12), sort]);
    });
  }
}
