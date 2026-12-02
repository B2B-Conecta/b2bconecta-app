import 'package:flutter/material.dart';

import 'ios_chrome.dart';
import 'aliado_header_metrics.dart';

/// A single rounded surface owns both toolbar and collapsing search.
class AliadoHomeHeader extends StatelessWidget {
  const AliadoHomeHeader({
    super.key,
    required this.identity,
    required this.actions,
    this.searchAction,
    this.search,
    this.collapseProgress,
  });

  final Widget Function(bool compact) identity;
  final List<Widget> actions;
  final Widget? searchAction;
  final Widget? search;
  final double? collapseProgress;

  static const radius = BorderRadius.vertical(bottom: Radius.circular(24));

  static Color surfaceColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF0A317B)
          : const Color(0xFF004BDD);

  @override
  Widget build(BuildContext context) {
    final delegate = _HeaderDelegate(
      topInset: AliadoHeaderMetrics.topInset(context),
      toolbarHeight: AliadoHeaderMetrics.toolbarHeight(context),
      searchHeight:
          search == null ? 0 : AliadoHeaderMetrics.searchHeight(context),
      search: search,
      toolbar: (progress) {
        final compact = progress > .3;
        final buttons = Row(mainAxisSize: MainAxisSize.min, children: [
          if (searchAction case final action? when compact)
            Opacity(
              opacity: ((progress - .3) / .7).clamp(0, 1),
              child: action,
            ),
          ...actions,
        ]);
        return Padding(
          padding: AliadoHeaderMetrics.toolbarPadding,
          child: Row(children: [
            Expanded(child: identity(compact)),
            buttons,
          ]),
        );
      },
    );
    if (collapseProgress case final progress?) {
      final offset = progress.clamp(0.0, 1.0) * delegate.searchHeight;
      return SizedBox(
        height: delegate.maxExtent - offset,
        child: delegate.build(context, offset, false),
      );
    }
    return SliverPersistentHeader(pinned: true, delegate: delegate);
  }
}

class _HeaderDelegate extends SliverPersistentHeaderDelegate {
  const _HeaderDelegate(
      {required this.topInset,
      required this.toolbarHeight,
      required this.searchHeight,
      required this.toolbar,
      required this.search});
  final double topInset;
  final double toolbarHeight;
  final double searchHeight;
  final Widget Function(double progress) toolbar;
  final Widget? search;
  @override
  double get minExtent => topInset + toolbarHeight;
  @override
  double get maxExtent => minExtent + searchHeight;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    final progress =
        searchHeight == 0 ? 0.0 : (shrinkOffset / searchHeight).clamp(0.0, 1.0);
    final compact = progress > .3;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final opacity = reducedMotion
        ? (compact ? 0.0 : 1.0)
        : 1 - Curves.easeOut.transform((progress / .7).clamp(0.0, 1.0));
    final glass = progress > 0 && !MediaQuery.highContrastOf(context);
    final color = AliadoHomeHeader.surfaceColor(context);
    return IosGlass(
      tint: color.withOpacity(glass ? 1 - .16 * progress : 1),
      border: const Color(0x29FFFFFF),
      radius: AliadoHomeHeader.radius,
      blur: glass,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(fit: StackFit.expand, children: [
          Positioned(
              top: topInset,
              left: 0,
              right: 0,
              height: toolbarHeight,
              child: toolbar(reducedMotion ? (compact ? 1 : 0) : progress)),
          if (search case final searchField? when opacity > 0)
            Positioned(
                top: minExtent,
                left: 0,
                right: 0,
                height: searchHeight,
                child: ExcludeFocus(
                    excluding: compact,
                    child: ExcludeSemantics(
                        excluding: compact,
                        child: IgnorePointer(
                            ignoring: compact,
                            child: Opacity(
                                opacity: opacity, child: searchField))))),
        ]),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _HeaderDelegate oldDelegate) =>
      topInset != oldDelegate.topInset ||
      toolbarHeight != oldDelegate.toolbarHeight ||
      searchHeight != oldDelegate.searchHeight ||
      toolbar != oldDelegate.toolbar ||
      search != oldDelegate.search;
}
