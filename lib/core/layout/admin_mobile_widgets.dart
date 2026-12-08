import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/scroll_compact_layout.dart';
import 'package:motolink_pro_app/core/widgets/aliado_home_header.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_metrics.dart';
import 'package:motolink_pro_app/core/widgets/aliado_header_search.dart';
import 'package:motolink_pro_app/core/widgets/b2b_header_title.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

typedef AdminMobileHeaderBuilder = Widget Function(
  Widget? search,
  VoidCallback? openSearch,
  double progress,
);

class AdminMobileSearchLayout extends StatefulWidget {
  const AdminMobileSearchLayout({
    super.key,
    required this.headerBuilder,
    required this.controller,
    required this.hint,
    required this.searchLabel,
    required this.child,
    this.onChanged,
    this.onFilters,
    this.filterLabel = 'Filtros',
    this.filterCount = 0,
  });

  final AdminMobileHeaderBuilder headerBuilder;
  final TextEditingController controller;
  final String hint;
  final String searchLabel;
  final Widget child;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onFilters;
  final String filterLabel;
  final int filterCount;

  @override
  State<AdminMobileSearchLayout> createState() =>
      _AdminMobileSearchLayoutState();
}

class _AdminMobileSearchLayoutState extends State<AdminMobileSearchLayout> {
  final _progress = ValueNotifier(0.0);

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  Widget _search({
    bool autofocus = false,
    required VoidCallback onSearch,
    VoidCallback? onFilters,
  }) =>
      AliadoHeaderSearch(
        controller: widget.controller,
        hint: widget.hint,
        searchLabel: widget.searchLabel,
        filterLabel: widget.filterLabel,
        filterCount: widget.filterCount,
        autofocus: autofocus,
        onSearch: onSearch,
        onFilters: onFilters,
        onChanged: widget.onChanged,
        onClear: () {
          widget.controller.clear();
          widget.onChanged?.call('');
        },
      );

  Future<void> _openSearch() async {
    final openFilters = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
          child: _search(
            autofocus: true,
            onSearch: () => Navigator.pop(sheet, false),
            onFilters: widget.onFilters == null
                ? null
                : () => Navigator.pop(sheet, true),
          ),
        ),
      ),
    );
    if (mounted && openFilters == true) widget.onFilters?.call();
  }

  @override
  Widget build(BuildContext context) => ScrollCompactLayout(
        scrollProgress: _progress,
        builder: (_, __) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ValueListenableBuilder<double>(
              valueListenable: _progress,
              child: _search(
                onSearch: () => FocusManager.instance.primaryFocus?.unfocus(),
                onFilters: widget.onFilters,
              ),
              builder: (_, progress, search) =>
                  widget.headerBuilder(search, _openSearch, progress),
            ),
            Expanded(child: widget.child),
          ],
        ),
      );
}

class AdminMobileSectionHeader extends StatelessWidget {
  const AdminMobileSectionHeader(
      {super.key,
      required this.title,
      required this.onBack,
      this.search,
      this.collapseProgress = 0,
      this.onSearch,
      this.searchLabel = 'Buscar',
      this.actions = const []});

  final String title;
  final VoidCallback onBack;
  final Widget? search;
  final double collapseProgress;
  final VoidCallback? onSearch;
  final String searchLabel;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => AliadoHomeHeader(
        collapseProgress: collapseProgress,
        identity: (_) => Row(children: [
          IconButton(
            onPressed: onBack,
            tooltip: 'Volver',
            icon: const LucideIcon(LucideGlyph.arrowLeft,
                size: 21, color: Colors.white),
          ),
          const SizedBox(width: 6),
          Expanded(
              child: B2bHeaderTitle(
                  title: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          height: 1.18,
                          fontWeight: FontWeight.w800)))),
        ]),
        searchAction: onSearch == null
            ? null
            : IconButton(
                onPressed: onSearch,
                tooltip: searchLabel,
                icon: const LucideIcon(LucideGlyph.search,
                    size: 21, color: Colors.white),
              ),
        actions: actions,
        search: search == null
            ? null
            : Align(alignment: Alignment.topCenter, child: search),
      );
}

AppBar adminMobilePageAppBar(
  BuildContext context,
  String title, {
  List<Widget> actions = const [],
}) =>
    AppBar(
      backgroundColor: AliadoHomeHeader.surfaceColor(context),
      foregroundColor: Colors.white,
      titleTextStyle: const TextStyle(
        color: Colors.white,
        fontSize: 17,
        fontWeight: FontWeight.w800,
      ),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: AliadoHeaderMetrics.toolbarHeight(context),
      shape:
          const RoundedRectangleBorder(borderRadius: AliadoHomeHeader.radius),
      leading: IconButton(
        tooltip: 'Volver',
        onPressed: () => Navigator.maybePop(context),
        icon: const LucideIcon(LucideGlyph.arrowLeft, size: 21),
      ),
      titleSpacing: 6,
      title: B2bHeaderTitle(
        title: Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white)),
      ),
      actions: actions,
    );

class AdminMobileGroup extends StatelessWidget {
  const AdminMobileGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Material(
      color: theme.surfaceCard,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: theme.borderSubtle),
          borderRadius: BorderRadius.circular(13)),
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            Divider(height: 1, thickness: 1, color: theme.borderSubtle),
          children[i],
        ],
      ]),
    );
  }
}

enum AdminMobilePillTone { success, warning, danger, neutral }

class AdminMobilePill extends StatelessWidget {
  const AdminMobilePill(this.label, {super.key, required this.tone});

  final String label;
  final AdminMobilePillTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final colors = Theme.of(context).colorScheme;
    final (background, foreground) = switch (tone) {
      AdminMobilePillTone.success => (theme.successBg, theme.successFg),
      AdminMobilePillTone.warning => (theme.warningBg, theme.warningFg),
      AdminMobilePillTone.danger => (
          colors.errorContainer,
          colors.onErrorContainer
        ),
      AdminMobilePillTone.neutral => (theme.surfaceSubtle, theme.textSecondary),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(label,
            style: TextStyle(
                color: foreground, fontSize: 12, fontWeight: FontWeight.w700)),
      ),
    );
  }
}

class AdminMobileTitle extends StatelessWidget {
  const AdminMobileTitle(this.text, {super.key, this.fontSize = 20});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(text,
            style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w800)),
      );
}

class AdminMobileSheetTitle extends StatelessWidget {
  const AdminMobileSheetTitle(
    this.title, {
    super.key,
    required this.onClose,
    this.horizontalPadding = 16,
  });

  final String title;
  final VoidCallback? onClose;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(
            left: horizontalPadding, right: horizontalPadding / 2),
        child: Row(
          children: [
            Expanded(child: AdminMobileTitle(title)),
            IconButton(
              tooltip: 'Cerrar',
              onPressed: onClose,
              icon: const LucideIcon(LucideGlyph.close, size: 20),
            ),
          ],
        ),
      );
}

class AdminMobileChips<T> extends StatelessWidget {
  const AdminMobileChips(
      {super.key,
      required this.options,
      required this.value,
      required this.onChanged,
      this.enabled = true,
      this.alignment = WrapAlignment.start,
      this.horizontalPadding = 11});

  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final WrapAlignment alignment;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) => Wrap(
        alignment: alignment,
        spacing: 6,
        runSpacing: 2,
        children: [
          for (final option in options.entries)
            AdminMobileFilterChip(
              label: option.value,
              selected: option.key == value,
              onPressed: enabled ? () => onChanged(option.key) : null,
              horizontalPadding: horizontalPadding,
            ),
        ],
      );
}

class AdminMobileFilterChip extends StatelessWidget {
  const AdminMobileFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.horizontalPadding = 11,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPressed;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 36),
          padding:
              EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 5),
          backgroundColor:
              selected ? AppColors.primaryAction : theme.surfaceCard,
          foregroundColor: selected ? Colors.white : theme.textPrimary,
          side: BorderSide(
              color: selected ? AppColors.primaryAction : theme.borderStrong),
          shape: const StadiumBorder(),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
        ),
        child: Text(label),
      ),
    );
  }
}

enum AdminMobileRowAppearance { standard, storefront, summary, tile }

class AdminMobileRow extends StatelessWidget {
  const AdminMobileRow(
      {super.key,
      required this.icon,
      required this.title,
      this.subtitle,
      this.badges = const [],
      this.trailing,
      this.accessory,
      this.supporting,
      this.grouped = false,
      this.appearance = AdminMobileRowAppearance.standard,
      this.onTap});

  final LucideGlyph icon;
  final String title;
  final String? subtitle;
  final List<Widget> badges;
  final String? trailing;
  final Widget? accessory;
  final Widget? supporting;
  final bool grouped;
  final AdminMobileRowAppearance appearance;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final (iconSize, glyphSize, verticalPadding) = switch (appearance) {
      AdminMobileRowAppearance.storefront => (46.0, 24.0, 9.0),
      AdminMobileRowAppearance.summary => (52.0, 27.0, 16.0),
      AdminMobileRowAppearance.tile => (39.0, 22.0, 10.0),
      AdminMobileRowAppearance.standard => (40.0, 21.0, 11.0),
    };
    final standard = appearance == AdminMobileRowAppearance.standard;
    final row = Semantics(
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding:
                EdgeInsets.symmetric(horizontal: 11, vertical: verticalPadding),
            child: Row(children: [
              Container(
                width: iconSize,
                height: iconSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.brandContainer,
                  borderRadius: BorderRadius.circular(
                      appearance == AdminMobileRowAppearance.tile
                          ? 9
                          : iconSize / 2),
                ),
                child: LucideIcon(icon, size: glyphSize, color: theme.brand),
              ),
              const SizedBox(width: 11),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(title,
                        style: TextStyle(
                            fontSize:
                                appearance == AdminMobileRowAppearance.summary
                                    ? 17
                                    : standard
                                        ? 14
                                        : 15,
                            fontWeight: FontWeight.w800)),
                    if (subtitle case final text?) ...[
                      const SizedBox(height: 2),
                      Text(text,
                          style: TextStyle(
                              fontSize: standard ? 12 : 13,
                              color: theme.textSecondary)),
                    ],
                    if (badges.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Wrap(spacing: 5, runSpacing: 4, children: badges),
                    ],
                    if (supporting case final widget?) ...[
                      const SizedBox(height: 5),
                      widget
                    ],
                  ])),
              if (trailing case final text?) ...[
                const SizedBox(width: 6),
                Text(text,
                    style: TextStyle(fontSize: 12, color: theme.textSecondary)),
              ],
              if (accessory case final widget?) ...[
                const SizedBox(width: 6),
                widget
              ],
              if (onTap != null) ...[
                const SizedBox(width: 4),
                LucideIcon(LucideGlyph.chevronRight,
                    size: 18, color: theme.textSecondary),
              ],
            ]),
          ),
        ));
    if (grouped) return row;
    return Material(
      color: theme.surfaceCard,
      shape: RoundedRectangleBorder(
        side: BorderSide(
            color: standard ? theme.borderSubtle : theme.borderStrong),
        borderRadius: BorderRadius.circular(standard ? 13 : 12),
      ),
      clipBehavior: Clip.antiAlias,
      child: row,
    );
  }
}
