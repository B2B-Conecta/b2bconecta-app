import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/theme_controller.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/theme_mode_bubble.dart';
import 'package:motolink_pro_app/features/admin/admin_settings_tab.dart';
import 'package:motolink_pro_app/features/admin/admin_users_chrome.dart';
import 'package:motolink_pro_app/features/admin/commissions_settings_tab.dart';
import 'package:motolink_pro_app/features/admin/notifications_settings_tab.dart';
import 'package:motolink_pro_app/features/admin/profile_settings_tab.dart';
import 'package:motolink_pro_app/features/admin/security_settings_tab.dart';

/// Hub de cuenta y preferencias admin: Perfil · Notificaciones · Seguridad · Comisiones.
class AdminSettingsHub extends StatefulWidget {
  const AdminSettingsHub({
    super.key,
    this.initialTab = AdminSettingsTab.perfil,
    this.onProfileSaved,
    this.embedded = false,
    this.onMobileBack,
    this.mobileOverview = true,
    this.accountName,
  });

  final AdminSettingsTab initialTab;
  final VoidCallback? onProfileSaved;

  /// Sin Scaffold/AppBar propios: vive dentro del AppShell.
  final bool embedded;
  final VoidCallback? onMobileBack;
  final bool mobileOverview;
  final String? accountName;

  @override
  State<AdminSettingsHub> createState() => _AdminSettingsHubState();
}

class _AdminSettingsHubState extends State<AdminSettingsHub> {
  late AdminSettingsTab _tab;
  AdminSettingsTab? _mobileTab;
  final Set<AdminSettingsTab> _visited = {};

  static const _tabs = <(AdminSettingsTab, LucideGlyph)>[
    (AdminSettingsTab.perfil, LucideGlyph.user),
    (AdminSettingsTab.notificaciones, LucideGlyph.bell),
    (AdminSettingsTab.seguridad, LucideGlyph.shieldCheck),
    (AdminSettingsTab.comisiones, LucideGlyph.badgeDollarSign),
  ];

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _mobileTab = widget.mobileOverview ? null : _tab;
    _visited.add(_tab);
  }

  @override
  void didUpdateWidget(covariant AdminSettingsHub oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _select(widget.initialTab);
    }
    if (oldWidget.mobileOverview != widget.mobileOverview ||
        oldWidget.initialTab != widget.initialTab) {
      _mobileTab = widget.mobileOverview ? null : widget.initialTab;
    }
  }

  void _select(AdminSettingsTab tab) {
    setState(() {
      _tab = tab;
      _visited.add(tab);
    });
  }

  Widget _bodyFor(AdminSettingsTab tab) {
    switch (tab) {
      case AdminSettingsTab.perfil:
        return ProfileSettingsTab(onSaved: widget.onProfileSaved);
      case AdminSettingsTab.notificaciones:
        return const NotificationPreferencesTab();
      case AdminSettingsTab.seguridad:
        return const SecuritySettingsTab();
      case AdminSettingsTab.comisiones:
        return const B2BCommissionsBillingTab();
    }
  }

  Widget _stack() {
    return IndexedStack(
      index: _tab.index,
      sizing: StackFit.expand,
      children: [
        for (final entry in _tabs)
          _visited.contains(entry.$1)
              ? KeyedSubtree(
                  key: ValueKey(entry.$1),
                  child: _bodyFor(entry.$1),
                )
              : const SizedBox.shrink(),
      ],
    );
  }

  void _backMobile() {
    if (_mobileTab == null) {
      widget.onMobileBack?.call();
    } else {
      setState(() => _mobileTab = null);
    }
  }

  Widget _buildMobile(BuildContext context) {
    final tab = _mobileTab;
    final themeController = ThemeController.instance;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final name = widget.accountName?.trim() ?? '';
    const subtitles = {
      AdminSettingsTab.perfil: 'Datos de la cuenta',
      AdminSettingsTab.notificaciones: 'Preferencias de avisos',
      AdminSettingsTab.seguridad: 'Contraseña y sesión',
      AdminSettingsTab.comisiones: 'Preferencias de cobro',
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backMobile();
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AdminMobileSectionHeader(
          title: tab?.label ?? 'Ajustes',
          onBack: _backMobile,
          actions: [
            ListenableBuilder(
              listenable: themeController,
              builder: (context, _) => IconButton(
                tooltip: themeController.isDark
                    ? 'Activar modo claro'
                    : 'Activar modo oscuro',
                color: Colors.white,
                onPressed: themeController.toggle,
                icon: LucideIcon(
                  themeController.isDark ? LucideGlyph.moon : LucideGlyph.sun,
                  size: 20,
                ),
              ),
            ),
          ],
        ),
        Expanded(
          child: tab != null
              ? Padding(
                  padding: EdgeInsets.only(bottom: bottomInset),
                  child: KeyedSubtree(key: ValueKey(tab), child: _bodyFor(tab)))
              : ListView(
                  padding: EdgeInsets.fromLTRB(12, 12, 12, 16 + bottomInset),
                  children: [
                    AdminMobileRow(
                      icon: LucideGlyph.userRound,
                      title: 'Mi cuenta',
                      subtitle: name.isEmpty
                          ? 'Administrador'
                          : '$name · Administrador',
                    ),
                    const SizedBox(height: 10),
                    AdminMobileGroup(children: [
                      for (final (destination, icon) in _tabs)
                        AdminMobileRow(
                          grouped: true,
                          icon: icon,
                          title: destination.label,
                          subtitle: subtitles[destination],
                          onTap: () => setState(() => _mobileTab = destination),
                        ),
                    ]),
                  ],
                ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onMobileBack != null) return _buildMobile(context);
    final strip = _SettingsTabStrip(
      tabs: _tabs,
      selected: _tab,
      onSelected: _select,
    );

    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              color: AdminUsersChrome.cardColor,
              border: Border(
                bottom: BorderSide(color: AdminUsersChrome.border),
              ),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: strip,
          ),
          Expanded(child: _stack()),
        ],
      );
    }

    return Scaffold(
      backgroundColor: AdminUsersChrome.zebra,
      appBar: AppBar(
        backgroundColor: AdminUsersChrome.cardColor,
        foregroundColor: AdminUsersChrome.titleColor,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Ajustes del sistema',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: AdminUsersChrome.titleColor,
          ),
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 12),
            child: ThemeModeBubble(compact: true, toggleOnPress: true),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: strip,
        ),
      ),
      body: SafeArea(child: _stack()),
    );
  }
}

class _SettingsTabStrip extends StatelessWidget {
  const _SettingsTabStrip({
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  final List<(AdminSettingsTab, LucideGlyph)> tabs;
  final AdminSettingsTab selected;
  final ValueChanged<AdminSettingsTab> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AdminUsersChrome.cardColor,
        border: Border(
          bottom: BorderSide(color: AdminUsersChrome.border),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            for (final entry in tabs)
              _TabChip(
                label: entry.$1.label,
                glyph: entry.$2,
                selected: selected == entry.$1,
                onTap: () => onSelected(entry.$1),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.label,
    required this.glyph,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final LucideGlyph glyph;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AdminUsersChrome.brand : AdminUsersChrome.muted;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? AdminUsersChrome.brand : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              LucideIcon(glyph, size: 16, color: color),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
