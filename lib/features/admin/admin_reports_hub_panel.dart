import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/layout/segmented_filter_bar.dart';
import 'package:motolink_pro_app/features/admin/admin_encomiendas_report_panel.dart';
import 'package:motolink_pro_app/features/admin/admin_promo_campaigns_panel.dart';
import 'package:motolink_pro_app/features/admin/admin_reports_hub_section.dart';
import 'package:motolink_pro_app/features/admin/admin_returns_report_panel.dart';
import 'package:motolink_pro_app/features/referrals/admin_referrals_panel.dart';

/// Hub Reportes: Encomiendas · Promos · Referidos · Devoluciones.
class AdminReportsHubPanel extends StatefulWidget {
  const AdminReportsHubPanel({
    super.key,
    this.section,
    this.onSectionChanged,
    this.mobileHeader,
  });

  final AdminReportsHubSection? section;
  final ValueChanged<AdminReportsHubSection>? onSectionChanged;
  final Widget? mobileHeader;

  @override
  State<AdminReportsHubPanel> createState() => _AdminReportsHubPanelState();
}

class _AdminReportsHubPanelState extends State<AdminReportsHubPanel> {
  late AdminReportsHubSection _section;
  final Set<AdminReportsHubSection> _visited = {
    AdminReportsHubSection.encomiendas,
  };

  bool get _controlled => widget.section != null;

  @override
  void initState() {
    super.initState();
    _section = widget.section ?? AdminReportsHubSection.encomiendas;
    _visited.add(_section);
    MainShellTabController.registerAdminReportsHubDeepLink(_applyDeepLink);
  }

  @override
  void dispose() {
    MainShellTabController.registerAdminReportsHubDeepLink(null);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AdminReportsHubPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final external = widget.section;
    if (external != null && external != _section) {
      _section = external;
      _visited.add(external);
    }
  }

  void _applyDeepLink() {
    final section = MainShellTabController.consumePendingAdminReportsSection();
    if (section != null && mounted) {
      _selectSection(section);
    }
  }

  void _selectSection(AdminReportsHubSection section) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_controlled) {
      widget.onSectionChanged?.call(section);
      setState(() => _visited.add(section));
      return;
    }
    setState(() {
      _section = section;
      _visited.add(section);
    });
    widget.onSectionChanged?.call(section);
  }

  AdminReportsHubSection get _activeSection => widget.section ?? _section;

  @override
  Widget build(BuildContext context) {
    final section = _activeSection;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= AppBreakpoints.adminDesktop;
    final mobile = width < AppBreakpoints.mobileMenu;
    final showSegments = !wide && !mobile;
    final theme = B2BThemeExtension.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mobile && widget.mobileHeader != null) widget.mobileHeader!,
        if (mobile)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: LayoutBuilder(builder: (context, constraints) {
              const gap = 5.0;
              final largeText = MediaQuery.textScalerOf(context).scale(11) > 14;
              final columns = constraints.maxWidth >= 312 && !largeText ? 4 : 2;
              final tabWidth =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final tab in AdminReportsHubSectionLabel.mobileSegments)
                    SizedBox(
                      width: tabWidth,
                      child: Semantics(
                        selected: tab == section,
                        child: OutlinedButton(
                          onPressed: () => _selectSection(tab),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 3, vertical: 6),
                            backgroundColor: tab == section
                                ? AppColors.primaryAction
                                : theme.surfaceCard,
                            foregroundColor: tab == section
                                ? Colors.white
                                : theme.textPrimary,
                            side: BorderSide(
                                color: tab == section
                                    ? AppColors.primaryAction
                                    : theme.borderSubtle),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9)),
                            textStyle: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                          child: Text(tab.labelEs, textAlign: TextAlign.center),
                        ),
                      ),
                    ),
                ],
              );
            }),
          )
        else if (showSegments)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SegmentedFilterBar(
              labels: [
                for (final s in AdminReportsHubSectionLabel.mobileSegments)
                  s.labelEs,
              ],
              selectedIndex: () {
                const mobileSegs = AdminReportsHubSectionLabel.mobileSegments;
                final i = mobileSegs.indexOf(section);
                return i < 0 ? 0 : i;
              }(),
              onSelected: (i) => _selectSection(
                AdminReportsHubSectionLabel.mobileSegments[i],
              ),
            ),
          ),
        Expanded(
          child: IndexedStack(
            index: AdminReportsHubSection.values.indexOf(section),
            children: [
              for (final s in AdminReportsHubSection.values)
                if (_visited.contains(s))
                  switch (s) {
                    AdminReportsHubSection.encomiendas =>
                      AdminEncomiendasReportPanel(
                          embeddedInHub: true, mobile: mobile),
                    AdminReportsHubSection.promos =>
                      AdminPromoCampaignsPanel(mobile: mobile),
                    AdminReportsHubSection.referidos =>
                      AdminReferralsPanel(mobile: mobile),
                    AdminReportsHubSection.devoluciones =>
                      AdminReturnsReportPanel(mobile: mobile),
                  }
                else
                  const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
}
