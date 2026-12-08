import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/layout/admin_glass_menu.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

class AdminReportTitle extends StatelessWidget {
  const AdminReportTitle(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(label,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: B2BThemeExtension.of(context).textPrimary,
            )),
      );
}

class AdminReportSurface extends StatelessWidget {
  const AdminReportSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Material(
      color: theme.surfaceCard,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.borderStrong),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

typedef AdminReportMetric = ({String label, String value, Color? color});

class AdminReportMetrics extends StatelessWidget {
  const AdminReportMetrics(this.metrics,
      {super.key, this.footer, this.separate = false, this.action});

  final List<AdminReportMetric> metrics;
  final AdminReportMetric? footer;
  final bool separate;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);

    Widget metric(AdminReportMetric data, {bool emphasized = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Column(
            crossAxisAlignment:
                separate ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              Text(data.value,
                  textAlign: separate ? TextAlign.start : TextAlign.center,
                  style: TextStyle(
                      fontSize: emphasized ? 26 : 24,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                      color: data.color ?? theme.textPrimary)),
              const SizedBox(height: 3),
              Text(data.label,
                  textAlign: separate ? TextAlign.start : TextAlign.center,
                  style: TextStyle(fontSize: 13, color: theme.textSecondary)),
            ],
          ),
        );

    if (separate) {
      return Row(
        children: [
          for (var i = 0; i < metrics.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: AdminReportSurface(child: metric(metrics[i]))),
          ],
        ],
      );
    }

    return AdminReportSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (var i = 0; i < metrics.length; i++) ...[
                if (i > 0)
                  Container(width: 1, height: 40, color: theme.borderStrong),
                Expanded(child: metric(metrics[i])),
              ],
            ],
          ),
          if (footer case final total?)
            ColoredBox(
              color: theme.successBg,
              child: metric(total, emphasized: true),
            ),
          if (action case final control?) ...[
            Divider(height: 1, color: theme.borderSubtle),
            Center(child: control),
          ],
        ],
      ),
    );
  }
}

class AdminReportToolbar extends StatelessWidget {
  const AdminReportToolbar(
      {super.key, required this.period, required this.filters});

  final Widget period;
  final Widget filters;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 250) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [period, const SizedBox(height: 6), filters],
            );
          }
          return Row(
            children: [
              Expanded(child: period),
              const SizedBox(width: 10),
              filters,
            ],
          );
        },
      );
}

class AdminMobilePeriodMenu<T> extends StatelessWidget {
  const AdminMobilePeriodMenu({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.dividerBefore,
    this.enabled = true,
  });

  final String label;
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final T? dividerBefore;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return AdminGlassMenu(
      menuChildren: [
        for (final option in options.entries) ...[
          if (option.key == dividerBefore)
            Divider(height: 9, color: theme.borderSubtle),
          Semantics(
            selected: option.key == selected,
            child: MenuItemButton(
              leadingIcon: SizedBox(
                width: 17,
                child: option.key == selected
                    ? LucideIcon(LucideGlyph.check,
                        size: 17, color: theme.brand)
                    : null,
              ),
              onPressed: () => onSelected(option.key),
              child: Text(option.value),
            ),
          ),
        ],
      ],
      builder: (_, controller, __) => Semantics(
        button: true,
        child: InkWell(
          onTap: enabled ? controller.open : null,
          borderRadius: BorderRadius.circular(10),
          child: AdminReportPeriodLabel(label),
        ),
      ),
    );
  }
}

class AdminReportPeriodLabel extends StatelessWidget {
  const AdminReportPeriodLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.surfaceCard,
          border: Border.all(color: theme.borderStrong),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              LucideIcon(LucideGlyph.calendar,
                  size: 17, color: theme.textPrimary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(label,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              LucideIcon(LucideGlyph.chevronDown,
                  size: 15, color: theme.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

class AdminReportFilterButton extends StatelessWidget {
  const AdminReportFilterButton({
    super.key,
    required this.onPressed,
    this.activeCount = 0,
  });

  final VoidCallback? onPressed;
  final int activeCount;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const LucideIcon(LucideGlyph.slidersHorizontal, size: 17),
      label: Text(activeCount > 0 ? 'Filtros ($activeCount)' : 'Filtros'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        foregroundColor: theme.textPrimary,
        backgroundColor:
            activeCount > 0 ? theme.brandContainer : theme.surfaceCard,
        side: BorderSide(color: theme.borderStrong),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

class AdminReportRowIcon extends StatelessWidget {
  const AdminReportRowIcon(this.glyph, {super.key});

  final LucideGlyph glyph;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.brandContainer,
        borderRadius: BorderRadius.circular(9),
      ),
      child: LucideIcon(glyph, size: 21, color: theme.brand),
    );
  }
}
