import 'package:flutter/material.dart';

import '../../app/theme/b2b_theme_extension.dart';
import '../../app/theme/theme_controller.dart';
import '../../core/widgets/lucide_icon.dart';

const _choices = [
  (ThemeMode.light, 'Claro', LucideGlyph.sun),
  (ThemeMode.dark, 'Oscuro', LucideGlyph.moon),
  (ThemeMode.system, 'Según el dispositivo', LucideGlyph.smartphone),
];

class ProfileAppearanceTile extends StatelessWidget {
  const ProfileAppearanceTile({super.key, this.rowBuilder});

  final Widget Function(LucideGlyph icon, String label, VoidCallback onTap)?
      rowBuilder;

  Future<void> _choose(BuildContext context) async {
    final controller = ThemeController.instance;
    final mode = await showModalBottomSheet<ThemeMode>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('Apariencia',
                    style: Theme.of(sheetContext).textTheme.titleLarge),
              ),
              for (final (mode, label, icon) in _choices)
                ListTile(
                  leading: LucideIcon(icon, size: 18),
                  title: Text(label),
                  selected: mode == controller.mode,
                  trailing: mode == controller.mode
                      ? const LucideIcon(LucideGlyph.check, size: 18)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, mode),
                ),
            ],
          ),
        ),
      ),
    );
    if (mode != null) await controller.setMode(mode);
  }

  @override
  Widget build(BuildContext context) {
    final controller = ThemeController.instance;
    final theme = B2BThemeExtension.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final (_, label, icon) =
            _choices.firstWhere((choice) => choice.$1 == controller.mode);
        if (rowBuilder case final builder?) {
          return builder(icon, label, () => _choose(context));
        }
        return Material(
          color: theme.surfaceCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: theme.borderSubtle),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: LucideIcon(icon, size: 18, color: theme.brand),
            title: const Text('Apariencia'),
            subtitle: Text(label),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () => _choose(context),
          ),
        );
      },
    );
  }
}
