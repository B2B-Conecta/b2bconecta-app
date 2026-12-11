import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'dart:async' show scheduleMicrotask, Timer, unawaited;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, SystemUiOverlayStyle;

import 'package:motolink_pro_app/app/aliado_shell_tabs.dart';
import 'importer_shell_tabs.dart';
import 'package:motolink_pro_app/features/dashboard/importer_home_dashboard.dart';
import 'package:motolink_pro_app/features/dashboard/aliado_home_dashboard.dart';
import 'package:motolink_pro_app/features/reputation/reputation_overview.dart';
import 'package:motolink_pro_app/app/config/brand_copy.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/profile/profile_role_labels.dart';
import 'package:motolink_pro_app/features/cart/cart_service.dart';
import 'package:motolink_pro_app/core/notifications/notification_provider.dart';
import 'package:motolink_pro_app/core/notifications/notifications_service.dart';
import 'package:motolink_pro_app/core/notifications/push_notification_service.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/auth/auth_service.dart';
import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'theme/app_theme.dart';
import 'theme/b2b_theme_extension.dart';
import 'theme/theme_controller.dart';
import 'package:motolink_pro_app/core/layout/aliado_bottom_nav.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/features/commissions/admin_commission_settlements_panel.dart';
import 'package:motolink_pro_app/core/layout/admin_desktop_shell.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_nav.dart';
import 'package:motolink_pro_app/core/layout/admin_shell_drawer.dart';
import 'package:motolink_pro_app/core/layout/b2b_desktop_shell.dart';
import 'package:motolink_pro_app/core/layout/responsive_scaffold.dart';
import 'package:motolink_pro_app/core/layout/shell/aliado_shell_search.dart';
import 'package:motolink_pro_app/core/layout/shell/admin_shell_badges.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/layout/shell/admin_shell_top_bar.dart' show AdminShellBreadcrumb, adminShellBreadcrumbsFor;
import 'package:motolink_pro_app/core/layout/shell/shell_body_navigator.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_user_menu.dart';
import 'package:motolink_pro_app/features/onboarding/entrepreneur_rail_status_card.dart';
import 'package:motolink_pro_app/features/onboarding/expired_account_lock_view.dart';
import 'package:motolink_pro_app/features/admin/admin_global_search_modal.dart';
import 'package:motolink_pro_app/features/admin/admin_dashboard_panel.dart';
import 'package:motolink_pro_app/features/admin/admin_home_mobile.dart';
import 'package:motolink_pro_app/features/admin/admin_daily_presence_card.dart';
import 'package:motolink_pro_app/features/admin/user_presence.dart';
import 'package:motolink_pro_app/features/admin/admin_reports_hub_panel.dart';
import 'package:motolink_pro_app/features/admin/admin_reports_hub_section.dart';
import 'package:motolink_pro_app/features/admin/admin_users_hub_panel.dart';
import 'package:motolink_pro_app/features/admin/admin_users_hub_section.dart';
import 'package:motolink_pro_app/features/reputation/admin_order_ratings_panel.dart';
import 'package:motolink_pro_app/features/orders/admin/admin_orders_panel.dart';
import 'package:motolink_pro_app/features/support/admin_support_tickets_panel.dart';
import 'package:motolink_pro_app/core/notifications/kyc_notification_match.dart';
import 'package:motolink_pro_app/features/catalog/importer_store_count_card.dart';
import 'package:motolink_pro_app/features/dashboard/importer_command_palette.dart';
import 'package:motolink_pro_app/features/dashboard/importer_shell_badges.dart';
import 'package:motolink_pro_app/features/kyc/aliado_access_approved_banner.dart';
import 'package:motolink_pro_app/features/onboarding/entrepreneur_welcome_dialog.dart';
import 'package:motolink_pro_app/features/onboarding/retailer_induction.dart';
import 'package:motolink_pro_app/features/onboarding/importer_web_induction.dart';
import 'package:motolink_pro_app/features/onboarding/induction_window.dart';
import 'package:motolink_pro_app/features/orders/aliado/aliado_pedidos_panel.dart';
import 'package:motolink_pro_app/features/orders/importador/importer_active_orders_panel.dart';
import 'main_shell_tab.dart';
import 'package:motolink_pro_app/core/widgets/aliado_branded_header.dart';
import 'package:motolink_pro_app/core/widgets/importer_mobile_header.dart';
import 'package:motolink_pro_app/core/widgets/header_icon_button.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/motolink_app_bar.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_destination.dart';
import 'package:motolink_pro_app/core/layout/shell/shell_nav_badge.dart';
import 'package:motolink_pro_app/core/notifications/notification_center_popover.dart';
import 'package:motolink_pro_app/core/notifications/web_push_enable_banner.dart';
import 'package:motolink_pro_app/features/orders/shared/order_chat_inbox_sheet.dart';
import 'package:motolink_pro_app/features/kyc/entrepreneur_documents_section.dart';
import 'package:motolink_pro_app/features/kyc/profile_kyc_documents_section.dart';
import 'package:motolink_pro_app/features/onboarding/entrepreneur_retailer.dart';
import 'package:motolink_pro_app/features/profile/profile_b2b_form.dart';
import 'package:motolink_pro_app/features/profile/profile_desktop_tab_header.dart';
import 'package:motolink_pro_app/features/profile/account_settings_screen.dart';
import 'package:motolink_pro_app/features/profile/b2b_mobile_profile.dart';
import 'package:motolink_pro_app/features/admin/admin_settings_hub.dart';
import 'package:motolink_pro_app/features/admin/admin_settings_tab.dart';
import 'package:motolink_pro_app/features/cart/cart_screen.dart';
import 'package:motolink_pro_app/features/catalog/aliado_favorites_screen.dart';
import 'package:motolink_pro_app/features/catalog/aliado_favorites_service.dart';
import 'package:motolink_pro_app/features/catalog/home_screen.dart';
import 'package:motolink_pro_app/features/reputation/reputation_tab.dart';
import 'package:motolink_pro_app/features/support/support_tickets_screen.dart';
import 'package:motolink_pro_app/features/support/support_ticket_detail_screen.dart';

/// Shell principal: navegación por rol (admin: pedidos; aliado: catálogo / pedidos / perfil).
class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    required this.homeRole,
    required this.profile,
    this.openInventory = false,
  });

  final AppHomeRole homeRole;
  final ProfileModel profile;
  final bool openInventory;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int _tabIndex = 0;
  AdminUsersHubSection _adminUsersSection = AdminUsersHubSection.cuentas;
  AdminReportsHubSection _adminReportsSection =
      AdminReportsHubSection.encomiendas;
  final _visitedImporterTabs = <int>{ImporterShellTabs.inicio};
  final _visitedAliadoTabs = <int>{AliadoShellTabs.inicio};
  late ProfileModel _profile;
  late final NotificationProvider _notifications;
  AdminShellBadges? _adminShellBadges;
  ImporterShellBadges? _importerShellBadges;
  ImporterShellBadges? _aliadoOrderBadges;
  bool _showAliadoAccessApprovedBanner = false;
  Timer? _presenceTimer;
  String _aliadoAccessApprovedMessage =
      'Su acceso a B2B Conecta está habilitado. Ya puede operar en la plataforma.';
  bool _adminSettingsOpen = false;
  bool _adminSettingsShowOverview = false;
  AdminSettingsTab _adminSettingsTab = AdminSettingsTab.perfil;
  static const _adminPrimaryIndices = [
    MainShellTabController.adminInicioTabIndex,
    MainShellTabController.adminPedidosTabIndex,
    MainShellTabController.adminReportesTabIndex,
    MainShellTabController.adminUsersTabIndex,
  ];
  int _adminPreviousPrimary = MainShellTabController.adminInicioTabIndex;
  bool _entrepreneurWelcomeScheduled = false;
  final _aliadoSearchFocus = FocusNode();
  final _aliadoSearch = AliadoShellSearchController();

  @override
  void initState() {
    super.initState();
    _profile = widget.profile;
    _notifications = NotificationProvider(homeRole: widget.homeRole)
      ..addListener(_onNotificationsChanged);
    unawaited(
      _notifications.start().then((_) {
        if (mounted) _syncAliadoAccessApprovedBanner();
      }),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_showEntryGuides());
    });
    WidgetsBinding.instance.addObserver(this);
    MainShellTabController.registerMessageInboxOpener((unreadOnly) {
      if (!mounted) return;
      unawaited(showOrderChatInboxSheet(
        context: context,
        homeRole: widget.homeRole,
        initialUnreadOnly: unreadOnly,
      ));
    });
    PushNotificationService.instance.registerTapHandler(_onPushNotificationTap);
    unawaited(PushNotificationService.instance.registerForCurrentUser());
    MainShellTabController.register((index) {
      if (mounted) {
        setState(() {
          _tabIndex = index;
          if (widget.homeRole == AppHomeRole.administrador) {
            _adminSettingsOpen = false;
            if (_adminPrimaryIndices.contains(index)) _adminPreviousPrimary = index;
          }
          if (widget.homeRole == AppHomeRole.importador) {
            _visitedImporterTabs.add(index);
          } else if (widget.homeRole == AppHomeRole.aliado) {
            _visitedAliadoTabs.add(index);
          }
        });
        if (widget.homeRole == AppHomeRole.importador) {
          ShellBodyNavigator.popToRoot();
        }
      }
    });
    MainShellTabController.registerNotificationsReload(() {
      if (!mounted) return;
      _notifications.reload();
    });
    if (widget.homeRole == AppHomeRole.aliado) {
      _tabIndex = AliadoShellTabs.inicio;
      MainShellTabController.registerAliadoTabSelection(
          (index) => _onB2bTabSelected(index, AppHomeRole.aliado));
      MainShellTabController.registerB2BNavigation(
        home: AliadoShellTabs.inicio,
        pedidos: AliadoShellTabs.pedidos,
        reputation: AliadoShellTabs.perfil,
        profile: AliadoShellTabs.perfil,
        onReputation: _openAliadoReputation,
      );
      _aliadoOrderBadges = ImporterShellBadges(retailer: true);
      unawaited(_aliadoOrderBadges!.start());
      unawaited(_loadAliadoFavorites());
    } else if (widget.homeRole == AppHomeRole.importador) {
      if (kIsWeb && widget.openInventory) {
        _tabIndex = ImporterShellTabs.inventario;
        _visitedImporterTabs.add(_tabIndex);
      }
      MainShellTabController.registerB2BNavigation(
        home: ImporterShellTabs.inicio,
        pedidos: ImporterShellTabs.pedidos,
        reputation: ImporterShellTabs.reputacion,
        profile: ImporterShellTabs.perfil,
      );
    }
    if (widget.homeRole == AppHomeRole.administrador) {
      MainShellTabController.registerAdminSettingsOpen(_openAdminProfile);
      _adminShellBadges = AdminShellBadges(notifications: _notifications);
      unawaited(_adminShellBadges!.start());
    }
    unawaited(SupabaseService.touchMyPresence());
    _presenceTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      unawaited(SupabaseService.touchMyPresence());
    });
    if (widget.homeRole == AppHomeRole.importador) {
      _importerShellBadges = ImporterShellBadges();
      unawaited(_importerShellBadges!.start());
      unawaited(_ackDailyStoreNotice());
    }
  }

  /// Registra la vista del aviso diario sin mostrarlo: el conteo vive en el rail.
  Future<void> _ackDailyStoreNotice() async {
    final notice = await SupabaseService.fetchImporterDailyStoreNotice();
    if (!mounted || notice.message == null) return;
    unawaited(SupabaseService.ackImporterDailyStoreNotice());
  }

  Future<void> _loadAliadoFavorites() async {
    try {
      await AliadoFavoritesService.instance.refresh();
    } catch (_) {}
  }

  @override
  void dispose() {
    if (widget.homeRole == AppHomeRole.aliado) {
      scheduleMicrotask(endRetailerTour);
    }
    _presenceTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    MainShellTabController.registerMessageInboxOpener(null);
    PushNotificationService.instance.unregisterTapHandler();
    _notifications.removeListener(_onNotificationsChanged);
    _adminShellBadges?.dispose();
    _importerShellBadges?.dispose();
    _aliadoOrderBadges?.dispose();
    _notifications.dispose();
    _aliadoSearchFocus.dispose();
    MainShellTabController.registerAdminSettingsOpen(null);
    MainShellTabController.unregister();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(NotificationsService.noteMessageAttention('foco'));
    }
  }

  void _onPushNotificationTap({
    required String type,
    String? relatedId,
    String? notificationId,
    String? title,
  }) {
    if (notificationId != null && notificationId.trim().isNotEmpty) {
      final id = notificationId.trim();
      unawaited(_notifications.markAsRead(id));
      unawaited(NotificationsService.recordNotificationOpened(id));
    }
    PushNotificationService.navigateTap(
      homeRole: widget.homeRole,
      type: type,
      relatedId: relatedId,
      title: title,
    );
  }

  void _onNotificationsChanged() {
    if (!mounted) return;
    _syncAliadoAccessApprovedBanner();
    setState(() {});
  }

  void _syncAliadoAccessApprovedBanner() {
    if (widget.homeRole != AppHomeRole.aliado) return;
    final pending = _notifications.items.where(
      (n) =>
          !n.isRead &&
          isAliadoAccessApprovedNotification(type: n.type, title: n.title),
    );
    final n = pending.isEmpty ? null : pending.first;
    final show = n != null;
    final raw = n != null && n.body.trim().isNotEmpty
        ? n.body.trim()
        : _aliadoAccessApprovedMessage;
    final message = BrandCopy.display(raw);
    if (show == _showAliadoAccessApprovedBanner &&
        message == _aliadoAccessApprovedMessage) {
      return;
    }
    setState(() {
      _showAliadoAccessApprovedBanner = show;
      _aliadoAccessApprovedMessage = message;
    });
  }

  Future<void> _dismissAliadoAccessApprovedBanner() async {
    final pending = _notifications.items.where(
      (n) =>
          !n.isRead &&
          isAliadoAccessApprovedNotification(type: n.type, title: n.title),
    );
    if (pending.isNotEmpty) {
      try {
        await _notifications.markAsRead(pending.first.id);
      } catch (_) {}
    }
    if (mounted) setState(() => _showAliadoAccessApprovedBanner = false);
  }

  Future<void> _openNotificationCenter([BuildContext? anchor]) async {
    await openNotificationCenter(
      context: context,
      provider: _notifications,
      anchorContext: anchor,
      importer: widget.homeRole == AppHomeRole.importador,
    );
  }

  Future<void> _openMessagesInbox() {
    return showOrderChatInboxSheet(
      context: context,
      homeRole: widget.homeRole,
    );
  }

  Future<void> _refreshProfile() async {
    try {
      await SupabaseService.syncMyEntrepreneurExpiry();
    } catch (_) {}
    final p = await SupabaseService.fetchMyProfile();
    if (!mounted || p == null) return;
    setState(() => _profile = p);
    unawaited(_maybeShowEntrepreneurWelcome());
  }

  Future<void> _showEntryGuides() async {
    final role = widget.homeRole;
    if (role != AppHomeRole.aliado && role != AppHomeRole.importador) return;

    await _maybeShowEntrepreneurWelcome();
    if (!mounted) return;

    final profileId = _profile.id;
    DateTime? endsAt;
    try {
      endsAt = await openMyInductionWindow();
    } catch (error) {
      debugPrint(
          'No se pudo consultar el periodo de inducción: ${error.runtimeType}');
    }
    if (!mounted || _profile.id != profileId) return;
    if (role == AppHomeRole.importador) {
      ImporterWebInduction.rememberProfile(profileId);
      await ImporterWebInduction.showIfNeeded(
        context: context,
        profileId: profileId,
        endsAt: endsAt,
      );
    } else if (!_profile.isEntrepreneurMarketplaceLocked) {
      await showRetailerInductionIfNeeded(
        context,
        profileId: profileId,
        endsAt: endsAt,
      );
    }
  }

  Future<void> _maybeShowEntrepreneurWelcome() async {
    if (widget.homeRole != AppHomeRole.aliado) return;
    if (_entrepreneurWelcomeScheduled) return;
    if (!_profile.needsEntrepreneurWelcome) return;
    _entrepreneurWelcomeScheduled = true;
    await EntrepreneurWelcomeDialog.show(
      context: context,
      onSeen: () {
        unawaited(() async {
          final p = await SupabaseService.fetchMyProfile();
          if (!mounted || p == null) return;
          setState(() => _profile = p);
        }());
      },
    );
    if (mounted && _profile.needsEntrepreneurWelcome) {
      _entrepreneurWelcomeScheduled = false;
    }
  }

  final GlobalKey<ScaffoldState> _adminMobileScaffoldKey =
      GlobalKey<ScaffoldState>();
  final GlobalKey<ScaffoldState> _b2bMobileScaffoldKey =
      GlobalKey<ScaffoldState>();

  void _openAccountSettings({
    AdminSettingsTab initialTab = AdminSettingsTab.perfil,
    bool showOverview = false,
  }) {
    if (widget.homeRole == AppHomeRole.administrador) {
      setState(() {
        _adminSettingsOpen = true;
        _adminSettingsTab = initialTab;
        _adminSettingsShowOverview =
            showOverview || initialTab == AdminSettingsTab.perfil;
      });
      return;
    }
    if (widget.homeRole == AppHomeRole.aliado) {
      _openAliadoProfileTab(
        subTab: MainShellTabController.aliadoProfileSeguridadTab,
      );
      return;
    }
    if (widget.homeRole == AppHomeRole.importador) {
      _openImporterProfileSection(2);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const AccountSettingsScreen(),
      ),
    );
  }

  void _openAliadoProfileTab({
    int subTab = MainShellTabController.aliadoProfileDatosTab,
  }) {
    setState(() {
      _tabIndex = AliadoShellTabs.perfil;
      _visitedAliadoTabs.add(AliadoShellTabs.perfil);
    });
    unawaited(_refreshProfile());
    MainShellTabController.navigateToAliadoProfileSubTab(subTab);
  }

  void _openAdminProfile() {
    _openAccountSettings(initialTab: AdminSettingsTab.perfil);
  }

  void _openNotificationPrefs() {
    if (widget.homeRole == AppHomeRole.aliado) {
      _openAliadoProfileTab(
        subTab: MainShellTabController.aliadoProfileAlertasTab,
      );
      return;
    }
    if (widget.homeRole == AppHomeRole.importador) {
      _openImporterProfileSection(1);
      return;
    }
    _openAccountSettings(initialTab: AdminSettingsTab.notificaciones);
  }

  void _openImporterProfile() => _openImporterProfileSection(0);

  /// Pestañas del Perfil importador: 0 datos, 1 alertas, 2 seguridad.
  void _openImporterProfileSection(int index) {
    final already = _tabIndex == ImporterShellTabs.perfil;
    setState(() {
      _tabIndex = ImporterShellTabs.perfil;
      _visitedImporterTabs.add(ImporterShellTabs.perfil);
    });
    void go() => MainShellTabController.navigateToAliadoProfileSubTab(index);
    if (already) {
      go();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => go());
    }
    unawaited(_refreshProfile());
  }

  void _openImporterCommandPalette() {
    FocusManager.instance.primaryFocus?.unfocus();
    showImporterCommandPalette(context);
  }

  void _syncImporterView() {
    unawaited(_importerShellBadges?.refresh());
    if (_tabIndex == ImporterShellTabs.inicio) {
      MainShellTabController.notifyImporterHomeReload();
    } else if (_tabIndex == ImporterShellTabs.inventario) {
      MainShellTabController.notifyImporterInventoryReload();
    } else if (_tabIndex == ImporterShellTabs.pedidos) {
      MainShellTabController.notifyPedidosReload();
    } else if (_tabIndex == ImporterShellTabs.perfil ||
        _tabIndex == ImporterShellTabs.reputacion) {
      unawaited(_refreshProfile());
    }
  }

  void _handleShellUserMenuAction(ShellUserMenuAction action) {
    switch (action) {
      case ShellUserMenuAction.profile:
        if (widget.homeRole == AppHomeRole.importador) {
          _openImporterProfile();
        } else if (widget.homeRole == AppHomeRole.aliado) {
          _openAliadoProfileTab();
        } else {
          _openAdminProfile();
        }
      case ShellUserMenuAction.accountSettings:
        _openAccountSettings();
      case ShellUserMenuAction.notificationPrefs:
        _openNotificationPrefs();
      case ShellUserMenuAction.signOut:
        unawaited(AuthService.signOut());
    }
  }

  static const _adminPanelDestinations = <AdminShellDestination>[
    AdminShellDestination(
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      lucideIcon: LucideGlyph.layoutDashboard,
      label: 'Inicio',
      title: 'Inicio',
      subtitle: 'Métricas · actividad',
    ),
    AdminShellDestination(
      icon: Icons.local_shipping_outlined,
      selectedIcon: Icons.local_shipping,
      lucideIcon: LucideGlyph.package,
      badgeKey: AdminShellBadgeKey.pedidos,
      label: 'Pedidos',
      title: 'Pedidos',
      subtitle: 'En curso · Cerrados · Todos',
    ),
    AdminShellDestination(
      icon: Icons.analytics_outlined,
      selectedIcon: Icons.analytics,
      lucideIcon: LucideGlyph.barChart3,
      badgeKey: AdminShellBadgeKey.devoluciones,
      label: 'Reportes',
      title: 'Reportes',
      subtitle: 'Encomiendas · promos · referidos · devoluciones',
      children: [
        ShellDestination(
          icon: Icons.local_shipping_outlined,
          selectedIcon: Icons.local_shipping,
          lucideIcon: LucideGlyph.package,
          id: AdminReportsHubSection.encomiendas,
          label: 'Encomiendas',
          title: 'Encomiendas',
          subtitle:
              'Métricas, exportación Excel y detalle de pedidos en el periodo.',
        ),
        ShellDestination(
          icon: Icons.campaign_outlined,
          selectedIcon: Icons.campaign,
          lucideIcon: LucideGlyph.megaphone,
          id: AdminReportsHubSection.promos,
          label: 'Promos',
          title: 'Promos',
          subtitle: 'Campañas y banners promocionales del marketplace.',
        ),
        ShellDestination(
          icon: Icons.group_add_outlined,
          selectedIcon: Icons.group_add,
          lucideIcon: LucideGlyph.users,
          id: AdminReportsHubSection.referidos,
          label: 'Referidos',
          title: 'Referidos',
          subtitle: 'Red de referidos y comisiones de captación.',
        ),
        ShellDestination(
          icon: Icons.assignment_return_outlined,
          selectedIcon: Icons.assignment_return,
          lucideIcon: LucideGlyph.undo2,
          id: AdminReportsHubSection.devoluciones,
          badgeKey: AdminShellBadgeKey.devoluciones,
          label: 'Devoluciones',
          title: 'Devoluciones',
          subtitle: 'Postventa, frecuencia y saldo por importador.',
        ),
      ],
    ),
    AdminShellDestination(
      icon: Icons.star_rate_outlined,
      selectedIcon: Icons.star_rate,
      lucideIcon: LucideGlyph.star,
      label: 'Valoraciones',
      title: 'Valoraciones',
      subtitle: 'Tienda minorista ↔ importador',
    ),
    AdminShellDestination(
      icon: Icons.payments_outlined,
      selectedIcon: Icons.payments,
      lucideIcon: LucideGlyph.zap,
      badgeKey: AdminShellBadgeKey.configuracion,
      label: 'Comisiones',
      title: 'Comisiones',
      subtitle: 'Devengo · cortes · facturación',
    ),
    AdminShellDestination(
      icon: Icons.manage_accounts_outlined,
      selectedIcon: Icons.manage_accounts,
      lucideIcon: LucideGlyph.userRound,
      badgeKey: AdminShellBadgeKey.usuarios,
      label: 'Usuarios',
      title: 'Usuarios',
      subtitle: 'Cuentas · actividad · sellos',
      children: [
        ShellDestination(
          icon: Icons.manage_accounts_outlined,
          selectedIcon: Icons.manage_accounts,
          lucideIcon: LucideGlyph.userRound,
          id: AdminUsersHubSection.cuentas,
          badgeKey: AdminShellBadgeKey.usuarios,
          label: 'Cuentas',
          title: 'Cuentas',
          subtitle: 'Datos fiscales, KYC, roles, alta y baja.',
        ),
        ShellDestination(
          icon: Icons.monitor_heart_outlined,
          selectedIcon: Icons.monitor_heart,
          lucideIcon: LucideGlyph.refreshCw,
          id: AdminUsersHubSection.actividad,
          label: 'Actividad',
          title: 'Actividad',
          subtitle: 'Presencia e ingresos recientes.',
        ),
        ShellDestination(
          icon: Icons.verified_outlined,
          selectedIcon: Icons.verified,
          lucideIcon: LucideGlyph.shieldCheck,
          id: AdminUsersHubSection.sellosYVitrina,
          label: 'Sellos y Vitrina',
          title: 'Sellos y Vitrina',
          subtitle: 'Verificado y Destacado de mayoristas en el marketplace.',
        ),
      ],
    ),
    AdminShellDestination(
      icon: Icons.headset_mic_outlined,
      selectedIcon: Icons.headset_mic,
      lucideIcon: LucideGlyph.headset,
      badgeKey: AdminShellBadgeKey.mensajes,
      label: 'Soporte',
      title: 'Soporte',
      subtitle: 'Reclamos · respuesta',
    ),
  ];

  List<AdminShellDestination> get _adminDestinations => _adminPanelDestinations;

  /// Destinos del rail web (sin Perfil: acceso solo vía tarjeta de cuenta).
  static const _aliadoRailDestinations = <ShellDestination>[
    ShellDestination(
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      lucideIcon: LucideGlyph.layoutDashboard,
      label: 'Inicio',
      title: 'Inicio',
      subtitle: 'Descubre · compra · repón',
      compactHeaderOnScroll: true,
      bottomContentPadding: 8,
    ),
    ShellDestination(
      icon: Icons.shopping_bag_outlined,
      selectedIcon: Icons.shopping_bag,
      lucideIcon: LucideGlyph.handbag,
      label: 'Pedidos',
      title: 'Pedidos',
      badgeKey: ImporterShellBadgeKey.pedidos,
      subtitle: 'En curso · entregas',
      bottomContentPadding: 8,
      compactHeaderOnScroll: true,
    ),
    ShellDestination(
      icon: Icons.grid_view_outlined,
      selectedIcon: Icons.grid_view,
      lucideIcon: LucideGlyph.layoutGrid,
      label: 'Catálogo',
      title: 'Catálogo',
      subtitle: 'Inicio · repuestos · carrito',
      compactHeaderOnScroll: true,
    ),
    ShellDestination(
      icon: Icons.favorite_border,
      selectedIcon: Icons.favorite,
      lucideIcon: LucideGlyph.heart,
      label: 'Favoritos',
      title: 'Favoritos',
      subtitle: 'Repuestos guardados',
    ),
  ];

  static const _aliadoProfileDestination = ShellDestination(
    icon: Icons.person_outline,
    selectedIcon: Icons.person,
    lucideIcon: LucideGlyph.userRound,
    label: 'Perfil',
    title: 'Perfil',
    subtitle: 'Datos · KYC · alertas · seguridad',
  );

  /// Incluye Perfil para drawer móvil / bottom nav.
  static const _aliadoDestinations = <ShellDestination>[
    ..._aliadoRailDestinations,
    _aliadoProfileDestination,
  ];

  static const _importadorRailDestinations = <ShellDestination>[
    ShellDestination(
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      lucideIcon: LucideGlyph.layoutDashboard,
      label: 'Inicio',
      title: 'Inicio',
      subtitle: 'Resumen',
      bottomContentPadding: 8,
    ),
    ShellDestination(
      icon: Icons.inventory_2_outlined,
      selectedIcon: Icons.inventory_2,
      lucideIcon: LucideGlyph.package,
      label: 'Inventario',
      title: 'Inventario',
      subtitle: 'Stock y precios',
      bottomContentPadding: 8,
      compactHeaderOnScroll: true,
    ),
    ShellDestination(
      icon: Icons.shopping_bag_outlined,
      selectedIcon: Icons.shopping_bag,
      lucideIcon: LucideGlyph.handbag,
      badgeKey: ImporterShellBadgeKey.pedidos,
      label: 'Pedidos',
      title: 'Pedidos',
      subtitle: 'Por confirmar',
      bottomContentPadding: 8,
      compactHeaderOnScroll: true,
    ),
    ShellDestination(
      icon: Icons.star_outline,
      selectedIcon: Icons.star,
      lucideIcon: LucideGlyph.star,
      label: 'Reputación',
      title: 'Reputación',
      subtitle: 'Valoraciones',
    ),
  ];

  static const _importadorProfileDestination = ShellDestination(
    icon: Icons.person_outline,
    selectedIcon: Icons.person,
    lucideIcon: LucideGlyph.userRound,
    label: 'Perfil',
    title: 'Perfil',
    subtitle: 'Datos y cuenta',
  );

  List<Widget> _adminPanelWidgets({Widget? mobileHomeHeader, bool usersVisible = false}) {
    return [
      AdminDashboardPanel(
        allowAdminRole: _profile.isOwner,
        mobileHeader: mobileHomeHeader,
      ),
      AdminOrdersPanel(
        mobileHeaderBuilder: mobileHomeHeader == null
            ? null
            : (search, openSearch, progress) => AdminHomeMobileHeader(
                  sectionTitle: 'Pedidos',
                  search: search,
                  onSearch: openSearch,
                  searchLabel: 'Abrir búsqueda de pedidos',
                  collapseProgress: progress,
                  onMessages: _openMessagesInbox,
                  onNotifications: _openNotificationCenter,
                  unreadMessages: _notifications.unreadChatCount,
                  unreadNotifications: _notifications.unreadCount,
                ),
      ),
      AdminReportsHubPanel(
        section: _adminReportsSection,
        mobileHeader: mobileHomeHeader == null
            ? null
            : AdminHomeMobileHeader(
                sectionTitle: 'Reportes',
                sectionMark: LucideGlyph.shieldUser,
                separateSectionMark: true,
                onSearch: _openAdminGlobalSearch,
                onMessages: _openMessagesInbox,
                onNotifications: _openNotificationCenter,
                unreadMessages: _notifications.unreadChatCount,
                unreadNotifications: _notifications.unreadCount,
              ),
        onSectionChanged: (section) {
          if (!mounted) return;
          setState(() => _adminReportsSection = section);
        },
      ),
      AdminOrderRatingsPanel(
        mobile: mobileHomeHeader != null,
        onMobileBack: _leaveAdminMoreDestination,
      ),
      AdminCommissionSettlementsPanel(viewerRole: _profile.role, mobile: mobileHomeHeader != null),
      AdminUsersHubPanel(
        viewer: _profile,
        section: _adminUsersSection,
        mobileVisible: usersVisible,
        mobileCatalogHeader: mobileHomeHeader == null
            ? null
            : (search, onBack) => AdminHomeMobileHeader(
                  sectionTitle: 'Catálogos publicados',
                  search: search,
                  onBack: onBack,
                  onSearch: () =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  onMessages: _openMessagesInbox,
                  onNotifications: _openNotificationCenter,
                  unreadMessages: _notifications.unreadChatCount,
                  unreadNotifications: _notifications.unreadCount,
                ),
        mobileHeaderBuilder: mobileHomeHeader == null
            ? null
            : (search, openSearch, progress) => AdminHomeMobileHeader(
                  sectionTitle: 'Usuarios',
                  sectionMark: LucideGlyph.shieldCheck,
                  search: search,
                  onSearch: openSearch ?? _openAdminGlobalSearch,
                  searchLabel: 'Abrir búsqueda de cuentas',
                  collapseProgress: progress,
                  onMessages: _openMessagesInbox,
                  onNotifications: _openNotificationCenter,
                  unreadMessages: _notifications.unreadChatCount,
                  unreadNotifications: _notifications.unreadCount,
                ),
        onSectionChanged: (section) {
          if (!mounted) return;
          setState(() => _adminUsersSection = section);
        },
      ),
      AdminSupportTicketsPanel(onMobileBack: mobileHomeHeader == null ? null : _leaveAdminMoreDestination),
    ];
  }

  /// Badge del sidebar → chip de atención preactivado en la vista destino.
  void _seedActionableFilterFromAdminNav(int index, {Object? nestedId}) {
    final badges = _adminShellBadges;
    if (badges == null) return;
    if (index == MainShellTabController.adminPedidosTabIndex &&
        badges.activeOrders > 0) {
      MainShellTabController.requestAdminPedidosPendingOnly();
      return;
    }
    if (index == MainShellTabController.adminSupportTabIndex &&
        badges.openSupport > 0) {
      MainShellTabController.requestAdminSupportAttentionOnly();
      return;
    }
    if (index == MainShellTabController.adminUsersTabIndex &&
        badges.pendingKyc > 0) {
      final isCuentas =
          nestedId == null || nestedId == AdminUsersHubSection.cuentas;
      if (isCuentas) {
        MainShellTabController.requestAdminUsersPendingReviewOnly();
      }
      return;
    }
    if (index == MainShellTabController.adminReportesTabIndex &&
        badges.openReturns > 0) {
      // Badge del padre Reportes (y sub-ítem Devoluciones) = casos abiertos.
      if (nestedId == null || nestedId == AdminReportsHubSection.devoluciones) {
        MainShellTabController.requestAdminReturnsOpenOnly();
      }
    }
  }

  void _onAdminDestinationSelected(int i) {
    setState(() {
      _tabIndex = i;
      if (_adminPrimaryIndices.contains(i)) _adminPreviousPrimary = i;
      _adminSettingsOpen = false;
      MainShellTabController.clearAdminBreadcrumbTrail();
    });
    if (i != MainShellTabController.adminSupportTabIndex ||
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu) {
      _seedActionableFilterFromAdminNav(i);
    }
  }

  void _onAdminNestedDestinationSelected(int parent, Object? nestedId) {
    setState(() {
      _tabIndex = parent;
      if (_adminPrimaryIndices.contains(parent)) _adminPreviousPrimary = parent;
      _adminSettingsOpen = false;
      MainShellTabController.clearAdminBreadcrumbTrail();
      if (nestedId is AdminUsersHubSection) {
        _adminUsersSection = nestedId;
      } else if (nestedId is AdminReportsHubSection) {
        _adminReportsSection = nestedId;
      }
    });
    _seedActionableFilterFromAdminNav(parent, nestedId: nestedId);
  }

  void _leaveAdminMoreDestination() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tabIndex = _adminPreviousPrimary;
      _adminSettingsOpen = false;
      MainShellTabController.clearAdminBreadcrumbTrail();
    });
  }

  Widget _adminSettingsBody({bool mobile = false}) {
    return AdminSettingsHub(
      key: ValueKey('admin-settings-$_adminSettingsTab'),
      embedded: true,
      initialTab: _adminSettingsTab,
      onProfileSaved: _refreshProfile,
      onMobileBack: mobile ? () => setState(() => _adminSettingsOpen = false) : null,
      mobileOverview: _adminSettingsShowOverview,
      accountProfile: mobile ? _profile : null,
      accountEmail: mobile ? SupabaseAccess.client.auth.currentUser?.email : null,
    );
  }

  List<AdminShellBreadcrumb> get _adminSettingsBreadcrumbs => [
        AdminShellBreadcrumb(
          label: 'Inicio',
          onTap: () => setState(() {
            _tabIndex = 0;
            _adminSettingsOpen = false;
            MainShellTabController.clearAdminBreadcrumbTrail();
          }),
        ),
        const AdminShellBreadcrumb(label: 'Ajustes del sistema'),
      ];

  List<AdminShellBreadcrumb> _adminShellBreadcrumbs() {
    if (_adminSettingsOpen) return _adminSettingsBreadcrumbs;
    final dest = _adminDestinations;
    final index = _tabIndex.clamp(0, dest.length - 1);
    final crumbs = adminShellBreadcrumbsFor(
      destinations: dest,
      selectedIndex: index,
      nestedId: index == MainShellTabController.adminUsersTabIndex
          ? _adminUsersSection
          : index == MainShellTabController.adminReportesTabIndex
              ? _adminReportsSection
              : null,
      onHome: () => setState(() {
        _tabIndex = 0;
        _adminSettingsOpen = false;
        MainShellTabController.clearAdminBreadcrumbTrail();
      }),
      onSelectParent: (i) => setState(() {
        _tabIndex = i;
        _adminSettingsOpen = false;
        MainShellTabController.clearAdminBreadcrumbTrail();
      }),
    );
    final trail = MainShellTabController.adminBreadcrumbTrail.value;
    if (trail == null) return crumbs;
    if (crumbs.isEmpty) {
      return [AdminShellBreadcrumb(label: trail.leafLabel)];
    }
    final parent = crumbs.removeLast();
    crumbs.add(
      AdminShellBreadcrumb(
        label: parent.label,
        onTap: () {
          trail.onPopToParent?.call();
          MainShellTabController.clearAdminBreadcrumbTrail();
        },
      ),
    );
    crumbs.add(AdminShellBreadcrumb(label: trail.leafLabel));
    return crumbs;
  }

  void _openAdminGlobalSearch() {
    showAdminGlobalSearchModal(context);
  }

  Widget _buildAdminShell() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final mobile = constraints.maxWidth < AppBreakpoints.mobileMenu;
        return Theme(
          data: withAdminButtonColors(Theme.of(context), mobile: mobile),
          child: mobile ? _buildAdminMobileShell() : _buildAdminDesktopShell(),
        );
      },
    );
  }

  Widget _buildAdminDesktopShell() {
    final dest = _adminDestinations;
    final index = _tabIndex.clamp(0, dest.length - 1);
    final panels = _adminPanelWidgets();
    return ListenableBuilder(
      listenable: Listenable.merge([
        ThemeController.instance,
        MainShellTabController.adminBreadcrumbTrail,
      ]),
      builder: (context, _) {
        AppColors.brightness = ThemeController.instance.effectiveBrightness;
        final trail = MainShellTabController.adminBreadcrumbTrail.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const WebPushEnableBanner(),
            Expanded(
              child: AdminDesktopShell(
                selectedIndex: index,
                onDestinationSelected: _onAdminDestinationSelected,
                selectedNestedId:
                    index == MainShellTabController.adminUsersTabIndex
                        ? _adminUsersSection
                        : index == MainShellTabController.adminReportesTabIndex
                            ? _adminReportsSection
                            : null,
                onNestedDestinationSelected: _onAdminNestedDestinationSelected,
                destinations: dest,
                profile: _profile,
                unreadNotifications: _notifications.unreadCount,
                onNotificationTap: _openNotificationCenter,
                onMessagesTap: _openMessagesInbox,
                unreadMessages: _notifications.unreadChatCount,
                onOpenSettings: _openAccountSettings,
                onOpenProfile: _openAdminProfile,
                onOpenNotificationPrefs: _openNotificationPrefs,
                onSignOut: AuthService.signOut,
                navBadges: _adminShellBadges,
                resolveNavBadge: _adminShellBadges?.badgeFor,
                onOpenGlobalSearch: _openAdminGlobalSearch,
                breadcrumbsOverride: _adminShellBreadcrumbs(),
                onBreadcrumbBack: trail?.onBack,
                contentOverride:
                    _adminSettingsOpen ? _adminSettingsBody() : null,
                railStatusBuilder: canQueryAdminPresence(_profile.role)
                    ? (extended) => AdminDailyPresenceCard(
                          extended: extended,
                          darkRail: true,
                          onOpenDetails:
                              MainShellTabController.navigateToAdminPresence,
                        )
                    : null,
                pages: panels,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAdminMobileShell() {
    final dest = _adminDestinations;
    final index = _tabIndex.clamp(0, dest.length - 1);
    final inMoreDestination = !_adminPrimaryIndices.contains(index);
    final panels = _adminPanelWidgets(
      usersVisible: index == MainShellTabController.adminUsersTabIndex &&
          !_adminSettingsOpen,
      mobileHomeHeader: AdminHomeMobileHeader(
        onSearch: _openAdminGlobalSearch,
        onMessages: _openMessagesInbox,
        onNotifications: _openNotificationCenter,
        unreadMessages: _notifications.unreadChatCount,
        unreadNotifications: _notifications.unreadCount,
      ),
    );
    return PopScope(
      canPop: !inMoreDestination || _adminSettingsOpen,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && inMoreDestination && !_adminSettingsOpen) {
          _leaveAdminMoreDestination();
        }
      },
      child: ResponsiveScaffold(
        scaffoldKey: _adminMobileScaffoldKey,
        extendBody: true,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const WebPushEnableBanner(),
            Expanded(
              child: IndexedStack(
                index: _adminSettingsOpen ? panels.length : index,
                children: [
                  for (var i = 0; i < panels.length; i++)
                    if (_adminPrimaryIndices.contains(i) ||
                        panels[i] is AdminOrderRatingsPanel ||
                        i == MainShellTabController.adminSupportTabIndex)
                      panels[i]
                    else
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AdminMobileSectionHeader(
                            title: dest[i].title,
                            onBack: _leaveAdminMoreDestination,
                          ),
                          Expanded(child: panels[i]),
                        ],
                      ),
                  if (_adminSettingsOpen) _adminSettingsBody(mobile: true),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: AdminMobileNav(
          currentIndex: index,
          accountSelected: _adminSettingsOpen,
          destinations: dest,
          primaryIndices: _adminPrimaryIndices,
          onSelect: _onAdminDestinationSelected,
          onOpenAccountMenu: () => _openAccountSettings(showOverview: true),
          onSignOut: AuthService.signOut,
          navBadges: _adminShellBadges,
          resolveNavBadge: _adminShellBadges?.badgeFor,
        ),
      ),
    );
  }

  void _openAliadoCart() {
    if (_profile.isEntrepreneurMarketplaceLocked) {
      setState(() {
        _tabIndex = AliadoShellTabs.inicio;
        _visitedAliadoTabs.add(AliadoShellTabs.inicio);
      });
      return;
    }
    Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CartScreen(
          profile: _profile,
          liveTasaBcv: null,
        ),
      ),
    );
  }

  Widget _aliadoCartTopBarAction() {
    return ListenableBuilder(
      listenable: Listenable.merge([
        CartService.instance,
        ThemeController.instance,
      ]),
      builder: (context, _) {
        final n = CartService.instance.itemCount;
        return HeaderIconButton(
          tooltip: 'Carrito',
          onPressed: _openAliadoCart,
          count: n,
          icon: Icons.shopping_bag_outlined,
          iconWidget: const LucideIcon(LucideGlyph.handbag, size: 22),
        );
      },
    );
  }

  void _onB2bTabSelected(int i, AppHomeRole role) {
    setState(() {
      _tabIndex = i;
      if (role == AppHomeRole.importador) _visitedImporterTabs.add(i);
      if (role == AppHomeRole.aliado) _visitedAliadoTabs.add(i);
    });
    if (role == AppHomeRole.importador) ShellBodyNavigator.popToRoot();
    if (role == AppHomeRole.aliado) {
      if (i == AliadoShellTabs.pedidos) {
        MainShellTabController.notifyPedidosReload();
      }
      if (i == AliadoShellTabs.favoritos) {
        unawaited(_loadAliadoFavorites());
      }
      if (i == AliadoShellTabs.perfil) {
        unawaited(_refreshProfile());
      }
      return;
    }
    if (i == ImporterShellTabs.pedidos && role == AppHomeRole.importador) {
      final pending = _importerShellBadges?.pendingOrders ?? 0;
      final desktop =
          MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
      final fromNotification = desktop &&
          (MainShellTabController.peekPendingNotificationRelatedId() != null ||
              MainShellTabController.peekPendingNotificationType() != null);
      if (!fromNotification && pending > 0) {
        MainShellTabController.setImporterPedidosPreferNuevosFilter(true);
      }
      MainShellTabController.notifyPedidosReload();
      if (!fromNotification && pending > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          MainShellTabController.notifyPedidosDeepLink();
        });
      }
    }
    if (i == ImporterShellTabs.inicio) {
      MainShellTabController.notifyImporterHomeReload();
    }
    if (i == ImporterShellTabs.reputacion || i == ImporterShellTabs.perfil) {
      unawaited(_refreshProfile());
    }
  }

  List<Widget> _b2bPages({
    required AppHomeRole role,
    required bool desktop,
    bool importerMobileLayout = false,
  }) {
    if (role == AppHomeRole.aliado) {
      return _aliadoPages(desktop: desktop);
    }
    final embedded =
        desktop || (role == AppHomeRole.importador && !importerMobileLayout);
    return [
      Scaffold(
        backgroundColor: AppColors.background,
        body: ImporterHomeDashboard(
          profile: _profile,
          embedInDesktopShell: embedded,
          mobileLayout: importerMobileLayout,
          onSearch: importerMobileLayout ? _openImporterCommandPalette : null,
          onMessagesTap: _openMessagesInbox,
          unreadMessages: _notifications.unreadChatCount,
          onNotificationTap: _openNotificationCenter,
          unreadNotifications: _notifications.unreadCount,
          onRefreshSummary: importerMobileLayout ? _syncImporterView : null,
          onProfileRefresh: importerMobileLayout
              ? null
              : () {
                  _refreshProfile();
                },
        ),
      ),
      if (_visitedImporterTabs.contains(ImporterShellTabs.inventario))
        ShellBodyNavigator(
          child: HomeScreen(
            profile: _profile,
            homeRole: role,
            onNotificationTap: _openNotificationCenter,
            unreadNotifications: _notifications.unreadCount,
            onMessagesTap: _openMessagesInbox,
            unreadMessages: _notifications.unreadChatCount,
            embedInDesktopShell: embedded,
          ),
        )
      else
        const SizedBox.shrink(),
      _OrdersTab(
        profile: _profile,
        homeRole: role,
        onNotificationTap: _openNotificationCenter,
        unreadNotifications: _notifications.unreadCount,
        onMessagesTap: _openMessagesInbox,
        unreadMessages: _notifications.unreadChatCount,
        embedInDesktopShell: embedded,
      ),
      ReputationTab(
        profile: _profile,
        homeRole: role,
        onNotificationTap: _openNotificationCenter,
        unreadNotifications: _notifications.unreadCount,
        onMessagesTap: _openMessagesInbox,
        unreadMessages: _notifications.unreadChatCount,
        onProfileRefresh: _refreshProfile,
        embedInDesktopShell: embedded,
      ),
      _ProfileTab(
        profile: _profile,
        homeRole: role,
        isActive: _tabIndex == ImporterShellTabs.perfil,
        onProfileSaved: _refreshProfile,
        onNotificationTap: _openNotificationCenter,
        unreadNotifications: _notifications.unreadCount,
        onMessagesTap: _openMessagesInbox,
        unreadMessages: _notifications.unreadChatCount,
        embedInDesktopShell: embedded,
      ),
    ];
  }

  Widget _aliadoLockedOr(Widget child) {
    if (!_profile.isEntrepreneurMarketplaceLocked) return child;
    return ExpiredAccountLockView(
      profile: _profile,
      onProfileChanged: _refreshProfile,
      embedInShell: true,
    );
  }

  List<Widget> _aliadoPages({required bool desktop}) {
    final embedded = desktop;
    final pages = <Widget>[
      _aliadoLockedOr(
        AliadoHomeDashboard(
          profile: _profile,
          isActiveTab: _tabIndex == AliadoShellTabs.inicio,
          onNotificationTap: _openNotificationCenter,
          unreadNotifications: _notifications.unreadCount,
          onMessagesTap: _openMessagesInbox,
          unreadMessages: _notifications.unreadChatCount,
          embedInDesktopShell: embedded,
        ),
      ),
      _aliadoLockedOr(
        _OrdersTab(
          profile: _profile,
          homeRole: AppHomeRole.aliado,
          onNotificationTap: _openNotificationCenter,
          unreadNotifications: _notifications.unreadCount,
          onMessagesTap: _openMessagesInbox,
          unreadMessages: _notifications.unreadChatCount,
          embedInDesktopShell: embedded,
        ),
      ),
      _aliadoLockedOr(
        HomeScreen(
          profile: _profile,
          homeRole: AppHomeRole.aliado,
          isActiveTab: _tabIndex == AliadoShellTabs.catalogo,
          onNotificationTap: _openNotificationCenter,
          unreadNotifications: _notifications.unreadCount,
          onMessagesTap: _openMessagesInbox,
          unreadMessages: _notifications.unreadChatCount,
          embedInDesktopShell: embedded,
        ),
      ),
      _aliadoLockedOr(
        AliadoFavoritesScreen(
          profile: _profile,
          onNotificationTap: _openNotificationCenter,
          unreadNotifications: _notifications.unreadCount,
          onMessagesTap: _openMessagesInbox,
          unreadMessages: _notifications.unreadChatCount,
          embedInDesktopShell: embedded,
        ),
      ),
      _ProfileTab(
        profile: _profile,
        homeRole: AppHomeRole.aliado,
        onProfileSaved: _refreshProfile,
        onNotificationTap: _openNotificationCenter,
        unreadNotifications: _notifications.unreadCount,
        onMessagesTap: _openMessagesInbox,
        unreadMessages: _notifications.unreadChatCount,
        embedInDesktopShell: embedded,
      ),
    ];
    return [
      for (var i = 0; i < pages.length; i++)
        _visitedAliadoTabs.contains(i) ? pages[i] : const SizedBox.shrink()
    ];
  }

  void _openAliadoReputation() {
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => StatefulBuilder(
        builder: (context, update) => ReputationOverview(
          profile: _profile,
          isImporter: false,
          showHeading: false,
          standaloneRetailer: true,
          onProfileRefresh: () async {
            await _refreshProfile();
            if (context.mounted) update(() {});
          },
        ),
      ),
    ));
  }

  Widget _buildB2bDesktopShell({
    required AppHomeRole role,
    required List<ShellDestination> destinations,
    required String railBadgeLabel,
    List<Widget> trailingActions = const [],
    Widget Function(bool extended)? railStatusBuilder,
    DesktopShellChrome chrome = DesktopShellChrome.light,
    bool showGlobalSearch = false,
    bool showBcvFooter = false,
    VoidCallback? onOpenProfile,
    VoidCallback? onOpenGlobalSearch,
    Listenable? navBadges,
    ShellNavBadge? Function(Object? key)? resolveNavBadge,
    bool accountOpensMenu = false,
    int? pageIndex,
    bool railSelectionActive = true,
    bool accountFooterSelected = false,
    List<AdminShellBreadcrumb>? breadcrumbsOverride,
    Widget? shellSearch,
  }) {
    final railIndex = railSelectionActive
        ? _tabIndex.clamp(0, destinations.isEmpty ? 0 : destinations.length - 1)
        : 0;
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        AppColors.brightness = ThemeController.instance.effectiveBrightness;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const WebPushEnableBanner(),
            if (_showAliadoAccessApprovedBanner && role == AppHomeRole.aliado)
              AliadoAccessApprovedBanner(
                message: _aliadoAccessApprovedMessage,
                onDismiss: _dismissAliadoAccessApprovedBanner,
                compact: true,
              ),
            Expanded(
              child: B2bDesktopShell(
                selectedIndex: railIndex,
                pageIndex: pageIndex ?? _tabIndex,
                railSelectionActive: railSelectionActive,
                accountFooterSelected: accountFooterSelected,
                breadcrumbsOverride: breadcrumbsOverride,
                onDestinationSelected: (i) => _onB2bTabSelected(i, role),
                destinations: destinations,
                // Nuevas instancias de página → IndexedStack redibuja con AppColors actual.
                pages: _b2bPages(role: role, desktop: true),
                profile: _profile,
                unreadNotifications: _notifications.unreadCount,
                onNotificationTap: _openNotificationCenter,
                onMessagesTap: _openMessagesInbox,
                unreadMessages: _notifications.unreadChatCount,
                onOpenSettings: _openAccountSettings,
                onOpenProfile: onOpenProfile ??
                    (role == AppHomeRole.aliado ? _openAliadoProfileTab : null),
                onOpenNotificationPrefs:
                    role == AppHomeRole.aliado || role == AppHomeRole.importador
                        ? _openNotificationPrefs
                        : null,
                onSignOut: AuthService.signOut,
                railBadgeLabel: railBadgeLabel,
                trailingActions: trailingActions,
                railStatusBuilder: railStatusBuilder,
                chrome: chrome,
                showGlobalSearch: showGlobalSearch,
                showBcvFooter: showBcvFooter,
                onOpenGlobalSearch: onOpenGlobalSearch,
                navBadges: navBadges,
                resolveNavBadge: resolveNavBadge,
                accountOpensMenu: accountOpensMenu ||
                    role == AppHomeRole.aliado ||
                    role == AppHomeRole.importador,
                shellSearch: shellSearch,
                importerAccountMenu: role == AppHomeRole.importador,
                searchHint: role == AppHomeRole.importador
                    ? 'Buscar pedidos, SKU o tiendas…'
                    : null,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildB2bMobileShell({
    required AppHomeRole role,
    required List<BottomNavigationBarItem> navItems,
    required List<ShellDestination> destinations,
  }) {
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        AppColors.brightness = ThemeController.instance.effectiveBrightness;
        final theme = B2BThemeExtension.of(context);
        return ResponsiveScaffold(
          scaffoldKey: _b2bMobileScaffoldKey,
          extendBody: role == AppHomeRole.aliado,
          drawer: AdminShellDrawer(
            profile: _profile,
            destinations: destinations,
            selectedIndex: _tabIndex >= 0 && _tabIndex < destinations.length
                ? _tabIndex
                : -1,
            onDestinationSelected: (i) => _onB2bTabSelected(i, role),
            onAction: _handleShellUserMenuAction,
            subtitle: _profile.isEntrepreneurRetailer
                ? 'Portal Minorista-Emprendedor'
                : 'Portal tienda',
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const WebPushEnableBanner(),
              if (_showAliadoAccessApprovedBanner && role == AppHomeRole.aliado)
                AliadoAccessApprovedBanner(
                  message: _aliadoAccessApprovedMessage,
                  onDismiss: _dismissAliadoAccessApprovedBanner,
                  compact: true,
                ),
              Expanded(
                child: IndexedStack(
                  index: _tabIndex,
                  children: _b2bPages(role: role, desktop: false),
                ),
              ),
            ],
          ),
          bottomNavigationBar: role == AppHomeRole.aliado
              ? AliadoBottomNav(
                  currentIndex: _tabIndex,
                  orderBadges: _aliadoOrderBadges,
                  onTap: (i) => _onB2bTabSelected(i, role),
                )
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.surfaceCard,
                    boxShadow: [
                      BoxShadow(
                        color: theme.textPrimary.withOpacity(0.08),
                        blurRadius: 8,
                        offset: const Offset(0, -2),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    top: false,
                    child: SizedBox(
                      height: AppBreakpoints.minTouchTarget + 12,
                      child: BottomNavigationBar(
                        currentIndex: _tabIndex,
                        type: BottomNavigationBarType.fixed,
                        backgroundColor: theme.surfaceCard,
                        selectedItemColor: theme.brand,
                        unselectedItemColor: theme.textSecondary,
                        selectedFontSize: 12,
                        unselectedFontSize: 11,
                        onTap: (i) => _onB2bTabSelected(i, role),
                        items: navItems,
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _buildDefaultShell() {
    final entrepreneur = _profile.isEntrepreneurRetailer;
    final onProfile = _tabIndex == AliadoShellTabs.perfil;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= AppBreakpoints.mobileMenu) {
          return _buildB2bDesktopShell(
            role: AppHomeRole.aliado,
            destinations: _aliadoRailDestinations,
            navBadges: _aliadoOrderBadges,
            resolveNavBadge: _aliadoOrderBadges?.badgeFor,
            railBadgeLabel: entrepreneur
                ? 'Panel Minorista-Emprendedor'
                : 'Panel tienda minorista',
            trailingActions: [
              const IconButton(
                tooltip: 'Actualizar Inicio',
                onPressed: MainShellTabController.notifyAliadoHomeReload,
                icon: LucideIcon(LucideGlyph.refreshCw, size: 18),
              ),
              _aliadoCartTopBarAction(),
            ],
            chrome: entrepreneur
                ? DesktopShellChrome.darkCorporate
                : DesktopShellChrome.light,
            showGlobalSearch: true,
            showBcvFooter: true,
            onOpenGlobalSearch: () {
              _aliadoSearchFocus.requestFocus();
              _aliadoSearch.open();
            },
            shellSearch: AliadoShellSearch(
              focusNode: _aliadoSearchFocus,
              controller: _aliadoSearch,
              profile: _profile,
            ),
            onOpenProfile: _openAliadoProfileTab,
            pageIndex: _tabIndex,
            railSelectionActive: !onProfile,
            accountFooterSelected: onProfile,
            breadcrumbsOverride: onProfile
                ? [
                    AdminShellBreadcrumb(
                      label: 'Inicio',
                      onTap: () => _onB2bTabSelected(
                          AliadoShellTabs.inicio, AppHomeRole.aliado),
                    ),
                    const AdminShellBreadcrumb(label: 'Perfil'),
                  ]
                : null,
            railStatusBuilder: entrepreneur
                ? (extended) => EntrepreneurRailStatusCard(
                      profile: _profile,
                      extended: extended,
                      onOpenProfile: _openAliadoProfileTab,
                    )
                : null,
          );
        }
        return _buildB2bMobileShell(
          role: AppHomeRole.aliado,
          destinations: _aliadoDestinations,
          navItems: [
            for (final destination in _aliadoDestinations)
              BottomNavigationBarItem(
                  icon: MaterialLucideIcon(destination.icon),
                  activeIcon: MaterialLucideIcon(destination.selectedIcon),
                  label: destination.label)
          ],
        );
      },
    );
  }

  Widget _buildImporterMobileShell() {
    const role = AppHomeRole.importador;
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        AppColors.brightness = ThemeController.instance.effectiveBrightness;
        final badges = _importerShellBadges;

        final scaffold = Scaffold(
          extendBody: true,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (kIsWeb) const WebPushEnableBanner(),
              Expanded(
                child: IndexedStack(
                  index: _tabIndex,
                  children: _b2bPages(
                    role: role,
                    desktop: false,
                    importerMobileLayout: true,
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: AliadoBottomNav.importer(
            currentIndex: _tabIndex,
            onTap: (index) => _onB2bTabSelected(index, role),
            ordersBadge: badges == null
                ? null
                : ListenableBuilder(
                    listenable: badges,
                    builder: (_, __) => ShellNavBadgeView(
                      badge: badges.badgeFor(ImporterShellBadgeKey.pedidos),
                      compact: true,
                    ),
                  ),
          ),
        );
        final shell = widget.homeRole == AppHomeRole.importador
            ? ImporterWebTourLayer(viewToken: _tabIndex, child: scaffold)
            : scaffold;
        return kIsWeb
            ? CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.keyK, control: true):
                      _openImporterCommandPalette,
                  const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
                      _openImporterCommandPalette,
                },
                child: Focus(autofocus: true, child: shell),
              )
            : shell;
      },
    );
  }

  Widget _buildImportadorShell() {
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      return _buildImporterMobileShell();
    }
    final onProfile = _tabIndex == ImporterShellTabs.perfil;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= AppBreakpoints.mobileMenu) {
          return _buildB2bDesktopShell(
            role: AppHomeRole.importador,
            destinations: _importadorRailDestinations,
            railBadgeLabel: 'Panel importador',
            chrome: DesktopShellChrome.darkCorporate,
            showGlobalSearch: true,
            showBcvFooter: true,
            onOpenProfile: _openImporterProfile,
            onOpenGlobalSearch: _openImporterCommandPalette,
            navBadges: _importerShellBadges,
            resolveNavBadge: _importerShellBadges?.badgeFor,
            accountOpensMenu: false,
            pageIndex: _tabIndex,
            railSelectionActive: !onProfile,
            accountFooterSelected: onProfile,
            breadcrumbsOverride: onProfile
                ? [
                    AdminShellBreadcrumb(
                      label: 'Inicio',
                      onTap: () => _onB2bTabSelected(
                        ImporterShellTabs.inicio,
                        AppHomeRole.importador,
                      ),
                    ),
                    AdminShellBreadcrumb(
                      label: _importadorProfileDestination.title,
                    ),
                  ]
                : null,
            trailingActions: [
              IconButton(
                tooltip: 'Sincronizar',
                onPressed: _syncImporterView,
                icon: const LucideIcon(LucideGlyph.refreshCw, size: 18),
              ),
            ],
            railStatusBuilder: (extended) =>
                ImporterStoreCountCard(extended: extended),
          );
        }
        return _buildImporterMobileShell();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.homeRole == AppHomeRole.administrador) {
      return _buildAdminShell();
    }
    if (widget.homeRole == AppHomeRole.importador) {
      return _buildImportadorShell();
    }
    return _buildDefaultShell();
  }
}

class _OrdersTab extends StatelessWidget {
  const _OrdersTab({
    required this.profile,
    required this.homeRole,
    required this.onNotificationTap,
    required this.unreadNotifications,
    this.onMessagesTap,
    this.unreadMessages = 0,
    this.embedInDesktopShell = false,
  });

  final ProfileModel profile;
  final AppHomeRole homeRole;
  final VoidCallback onNotificationTap;
  final int unreadNotifications;
  final VoidCallback? onMessagesTap;
  final int unreadMessages;
  final bool embedInDesktopShell;

  @override
  Widget build(BuildContext context) {
    final useBranded = homeRole == AppHomeRole.aliado && !embedInDesktopShell;
    final importerMobile =
        homeRole == AppHomeRole.importador && !embedInDesktopShell;
    final panel = switch (homeRole) {
      AppHomeRole.importador => ImporterActiveOrdersPanel(
          mobileProfile: importerMobile ? profile : null,
          onMessagesTap: onMessagesTap,
          onNotificationTap: onNotificationTap,
          unreadMessages: unreadMessages,
          unreadNotifications: unreadNotifications,
        ),
      AppHomeRole.administrador => const SizedBox.shrink(),
      AppHomeRole.aliado => AliadoPedidosPanel(
          brandedHeaderBuilder: useBranded
              ? (footer, onSearchTap, progress) => AliadoBrandedHeader(
                    profile: profile,
                    onMessagesTap: onMessagesTap,
                    onNotificationTap: onNotificationTap,
                    unreadMessages: unreadMessages,
                    unreadNotifications: unreadNotifications,
                    footer: footer,
                    onSearchTap: onSearchTap,
                    searchCollapseProgress: progress,
                    searchActionLabel: 'Abrir búsqueda de pedidos',
                  )
              : null,
        ),
    };
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: useBranded || importerMobile || embedInDesktopShell
          ? null
          : MotolinkAppBar(
              currentUserProfile: profile,
              logoHeight: MotolinkAppBarLogoSizes.importador,
              onNotificationTap: onNotificationTap,
              unreadNotifications: unreadNotifications,
              onMessagesTap: onMessagesTap,
              unreadMessages: unreadMessages,
            ),
      body: panel,
    );
  }
}

class _ProfileTab extends StatefulWidget {
  const _ProfileTab({
    required this.profile,
    required this.homeRole,
    required this.onProfileSaved,
    required this.onNotificationTap,
    required this.unreadNotifications,
    this.onMessagesTap,
    this.unreadMessages = 0,
    this.embedInDesktopShell = false,
    this.isActive = true,
  });

  final ProfileModel profile;
  final AppHomeRole homeRole;
  final Future<void> Function() onProfileSaved;
  final VoidCallback onNotificationTap;
  final int unreadNotifications;
  final VoidCallback? onMessagesTap;
  final int unreadMessages;
  final bool embedInDesktopShell;
  final bool isActive;

  @override
  State<_ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<_ProfileTab>
    with SingleTickerProviderStateMixin {
  late final TabController _profileTabs;
  final GlobalKey _kycSectionKey = GlobalKey();
  final _mobileProfile = GlobalKey<B2bMobileProfileState>();

  bool get _isAliado => widget.homeRole == AppHomeRole.aliado;
  bool get _usesMobileProfile => !widget.embedInDesktopShell &&
      (_isAliado || widget.homeRole == AppHomeRole.importador) &&
      widget.profile.hasActiveAccountAccess;

  /// Aliado: Datos | KYC | Alertas | Seguridad. Importador: Datos | Alertas | Seguridad.
  int get _tabCount => _isAliado ? 4 : 3;

  @override
  void initState() {
    super.initState();
    _profileTabs = TabController(length: _tabCount, vsync: this);
    if (widget.homeRole == AppHomeRole.aliado ||
        widget.homeRole == AppHomeRole.importador) {
      MainShellTabController.registerB2BSupportNotificationDeepLink(
        _onSupportNotificationDeepLink,
      );
    }
    if (_isAliado || widget.homeRole == AppHomeRole.importador) {
      MainShellTabController.registerAliadoProfileSubTab(_applyProfileSubTab);
    }
    if (_tourOwnsProfileTabs) {
      ImporterWebInduction.listenable.addListener(_syncImporterTourProfileTab);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncImporterTourProfileTab();
      });
    }
    if (_isAliado) {
      MainShellTabController.registerKycDocumentationSectionKey(_kycSectionKey);
    }
  }

  bool get _tourOwnsProfileTabs => widget.homeRole == AppHomeRole.importador;

  void _applyProfileSubTab(int index) {
    if (!mounted) return;
    final i = index.clamp(0, _profileTabs.length - 1);
    final mobileProfile = _mobileProfile.currentState;
    if (mobileProfile != null) {
      // On mobile the tour highlights the Alertas action on the profile.
      if (_isAliado || ImporterWebInduction.profileSubTab != i) {
        mobileProfile.openSection(i);
      }
      return;
    }
    if (_profileTabs.index == i && !_profileTabs.indexIsChanging) return;
    if (ImporterWebInduction.isActive) {
      _profileTabs.animateTo(i, duration: Duration.zero);
    } else {
      _profileTabs.animateTo(i);
    }
  }

  /// El recorrido ya está en Alertas, pero el [TabController] puede seguir
  /// en Datos si el aviso llegó antes de que esta pestaña existiera.
  void _syncImporterTourProfileTab() {
    if (!mounted || !_tourOwnsProfileTabs || _usesMobileProfile) return;
    final want = ImporterWebInduction.profileSubTab;
    if (want == null) return;
    _applyProfileSubTab(want);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final again = ImporterWebInduction.profileSubTab;
      if (again == null) return;
      _applyProfileSubTab(again);
    });
  }

  @override
  void dispose() {
    if (_tourOwnsProfileTabs) {
      ImporterWebInduction.listenable
          .removeListener(_syncImporterTourProfileTab);
    }
    if (_isAliado || widget.homeRole == AppHomeRole.importador) {
      MainShellTabController.registerAliadoProfileSubTab(null);
    }
    if (_isAliado) {
      MainShellTabController.registerKycDocumentationSectionKey(null);
    }
    _profileTabs.dispose();
    if (widget.homeRole == AppHomeRole.aliado ||
        widget.homeRole == AppHomeRole.importador) {
      MainShellTabController.registerB2BSupportNotificationDeepLink(null);
    }
    super.dispose();
  }

  Future<void> _onSupportNotificationDeepLink() async {
    if (!mounted) return;
    await _openSupportTickets(openPendingTicket: true);
  }

  Future<void> _openSupportTickets({bool openPendingTicket = false}) async {
    if (openPendingTicket) {
      final ticketId = MainShellTabController.peekPendingSupportTicketId() ??
          MainShellTabController.peekPendingNotificationRelatedId();
      if (ticketId != null && ticketId.isNotEmpty) {
        MainShellTabController.consumePendingSupportTicketId();
        MainShellTabController.consumePendingNotificationRelatedId();
        final ticket = await SupabaseService.fetchSupportTicketById(ticketId);
        if (!mounted) return;
        if (ticket != null) {
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => SupportTicketDetailScreen(
                ticket: ticket,
                isAdminView: false,
              ),
            ),
          );
          return;
        }
      }
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const SupportTicketsScreen(),
      ),
    );
  }

  Widget _buildSupportEntryCard({bool inProfileGroup = false}) {
    final theme = B2BThemeExtension.of(context);
    if (inProfileGroup) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: LucideIcon(
          LucideGlyph.headset,
          size: 22,
          color: theme.brand,
        ),
        title: Text('Atención al cliente',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: theme.textPrimary,
            )),
        subtitle: Text(
          widget.embedInDesktopShell
              ? 'Reclamos'
              : 'Reclamos con el equipo B2B Conecta.',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: theme.textSecondary),
        ),
        trailing: LucideIcon(LucideGlyph.chevronRight,
            size: 20, color: theme.textMuted),
        onTap: () => _openSupportTickets(),
      );
    }
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openSupportTickets(),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              LucideIcon(
                LucideGlyph.headset,
                size: 28,
                color: theme.brand,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Atención al cliente',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Reclamos con el equipo B2B Conecta.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const MaterialLucideIcon(
                Icons.chevron_right,
                color: AppColors.brand,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scrollPad({required Widget child, double maxWidth = 1120}) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        widget.embedInDesktopShell ? 0 : 20,
        widget.embedInDesktopShell ? 0 : 8,
        widget.embedInDesktopShell ? 0 : 20,
        24 + _navigationInset,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.embedInDesktopShell ? maxWidth : double.infinity,
          ),
          child: child,
        ),
      ),
    );
  }

  double get _navigationInset => !widget.embedInDesktopShell &&
          widget.homeRole != AppHomeRole.administrador
      ? MediaQuery.paddingOf(context).bottom
      : 0;

  @override
  Widget build(BuildContext context) {
    final wantedTab =
        _tourOwnsProfileTabs ? ImporterWebInduction.profileSubTab : null;
    if (!_usesMobileProfile && wantedTab != null && _profileTabs.index != wantedTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncImporterTourProfileTab();
      });
    }
    final showSupportEntry = widget.homeRole == AppHomeRole.aliado ||
        widget.homeRole == AppHomeRole.importador;

    final useBranded =
        widget.homeRole == AppHomeRole.aliado && !widget.embedInDesktopShell;
    final retailerMobile = useBranded && _usesMobileProfile;
    final useImporterHeader = widget.homeRole == AppHomeRole.importador &&
        !widget.embedInDesktopShell;
    final Widget? profileHeader;
    if (useImporterHeader) {
      profileHeader = AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
        ),
        child: ImporterMobileHeader(
          profile: widget.profile,
          sectionIdentity: _usesMobileProfile
              ? B2bProfileTitle(profile: widget.profile)
              : null,
          collapseProgress: 0,
          onMessagesTap: widget.onMessagesTap,
          onNotificationTap: widget.onNotificationTap,
          unreadMessages: widget.unreadMessages,
          unreadNotifications: widget.unreadNotifications,
        ),
      );
    } else if (useBranded) {
      profileHeader = AliadoBrandedHeader(
        profile: widget.profile,
        identity: retailerMobile ? B2bProfileTitle(profile: widget.profile) : null,
        showBcv: !retailerMobile,
        onMessagesTap: widget.onMessagesTap,
        onNotificationTap: widget.onNotificationTap,
        unreadMessages: widget.unreadMessages,
        unreadNotifications: widget.unreadNotifications,
      );
    } else {
      profileHeader = null;
    }
    final theme = B2BThemeExtension.of(context);
    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;

    final profileForm = ProfileB2BForm(
      summaryFirst: true,
      accountActionsInShell: true,
      omitKycDocuments: _isAliado,
      overviewSupport: showSupportEntry
          ? _buildSupportEntryCard(inProfileGroup: true)
          : null,
      key: ValueKey<Object>(
        '${widget.profile.id}_${widget.profile.businessName}_${widget.profile.rif}_${widget.profile.role}_${widget.profile.kycStatus}_${widget.profile.primerosPedidosContadoEntregados}_${widget.profile.creditLimit}_${widget.profile.creditoPreactivadoPorAdmin}_${widget.profile.logoStoragePath}_${widget.profile.fiscalMapsUrl}',
      ),
      initial: widget.profile,
      onRelatedDataChanged: widget.onProfileSaved,
      onSaved: () {
        widget.onProfileSaved();
      },
      beforeSignOut: showSupportEntry && widget.homeRole == AppHomeRole.aliado
          ? _buildSupportEntryCard()
          : null,
      afterReputation: showSupportEntry ? _buildSupportEntryCard() : null,
    );

    final datosBody = _scrollPad(
      child: widget.embedInDesktopShell &&
              widget.homeRole == AppHomeRole.importador
          ? ImporterTourAnchor(
              target: ImporterTourTarget.profileData,
              priority: 2,
              child: profileForm,
            )
          : profileForm,
    );

    final kycContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!retailerMobile) ...[
          Text(
            'Verificación KYC',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          'Sube y gestiona los documentos de tu expediente comercial.',
          style: TextStyle(
            fontSize: 14.5,
            height: 1.45,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 16),
        if (widget.profile.isEntrepreneurRetailer &&
            EntrepreneurDeferredKycDocs.documentsSectionVisible(
              widget.profile.entrepreneurStatus,
            )) ...[
          EntrepreneurDocumentsSection(
            profile: widget.profile,
            onChanged: widget.onProfileSaved,
          ),
          const SizedBox(height: 16),
        ],
        ProfileKycDocumentsSection(
          key: _kycSectionKey,
          role: 'aliado',
          profile: widget.profile,
          kycStatus: widget.profile.kycStatus,
          onChanged: widget.onProfileSaved,
        ),
      ],
    );

    if (_usesMobileProfile) {
      return Scaffold(
        backgroundColor: theme.background,
        body: Column(
          children: [
            profileHeader!,
            Expanded(
              child: B2bMobileProfile(
                key: _mobileProfile,
                profile: widget.profile,
                isActive: widget.isActive,
                onSaved: widget.onProfileSaved,
                onSupport: _openSupportTickets,
                kycContent: _isAliado ? kycContent : null,
              ),
            ),
          ],
        ),
      );
    }

    final kycBody = _scrollPad(maxWidth: 960, child: kycContent);

    Widget settingsPad(AccountSettingsPanel panel) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          widget.embedInDesktopShell ? 0 : 20,
          0,
          widget.embedInDesktopShell ? 0 : 20,
          0,
        ),
        child: AccountSettingsScreen(
          embedded: true,
          panel: panel,
          extraBottomPadding: _navigationInset,
          roleLabel: ProfileRoleLabels.labelEs(widget.profile.role),
          importerAlerts: widget.homeRole == AppHomeRole.importador &&
              panel == AccountSettingsPanel.alerts,
        ),
      );
    }

    final tabViews = <Widget>[
      datosBody,
      if (_isAliado) kycBody,
      settingsPad(AccountSettingsPanel.alerts),
      settingsPad(AccountSettingsPanel.security),
    ];

    final tabs = <Tab>[
      Tab(
        text: mobile ? 'Datos' : 'Datos del Perfil',
        height: 42,
      ),
      if (_isAliado)
        Tab(
          text: mobile ? 'KYC' : 'Verificación KYC',
          height: 42,
        ),
      if (useImporterHeader)
        const Tab(
          height: 42,
          child: ImporterTourAnchor(
            target: ImporterTourTarget.profileAlerts,
            advanceOnTap: false,
            child: Text('Alertas'),
          ),
        )
      else
        const Tab(text: 'Alertas', height: 42),
      const Tab(text: 'Seguridad', height: 42),
    ];

    final desktopTabs = <({String label, LucideGlyph icon})>[
      (label: 'Datos del Perfil', icon: LucideGlyph.user),
      if (_isAliado) (label: 'Verificación KYC', icon: LucideGlyph.userCheck),
      (label: 'Alertas', icon: LucideGlyph.bell),
      (label: 'Seguridad', icon: LucideGlyph.shieldCheck),
    ];

    final profileBody = SafeArea(
      top: profileHeader == null && !widget.embedInDesktopShell,
      bottom: widget.embedInDesktopShell ||
          widget.homeRole == AppHomeRole.administrador,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.embedInDesktopShell)
            ProfileDesktopTabHeader(
              controller: _profileTabs,
              tabs: desktopTabs,
            )
          else
            Padding(
              padding: EdgeInsets.fromLTRB(
                widget.embedInDesktopShell ? 0 : 20,
                widget.embedInDesktopShell ? 0 : 4,
                widget.embedInDesktopShell ? 0 : 20,
                0,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: SizedBox(
                    height: 42,
                    child: TabBar(
                      controller: _profileTabs,
                      isScrollable: true,
                      tabAlignment: TabAlignment.center,
                      labelColor: theme.surfaceCard,
                      unselectedLabelColor: theme.textPrimary,
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: BoxDecoration(
                        color: theme.brand,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      dividerColor: theme.borderSubtle.withOpacity(0),
                      labelStyle: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                      unselectedLabelStyle: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                      splashBorderRadius: BorderRadius.circular(10),
                      tabs: tabs,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Expanded(
            child: TabBarView(
              controller: _profileTabs,
              children: tabViews,
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: theme.background,
      appBar: profileHeader != null || widget.embedInDesktopShell
          ? null
          : MotolinkAppBar(
              currentUserProfile: widget.profile,
              logoHeight: MotolinkAppBarLogoSizes.importador,
              onNotificationTap: widget.onNotificationTap,
              unreadNotifications: widget.unreadNotifications,
              onMessagesTap: widget.onMessagesTap,
              unreadMessages: widget.unreadMessages,
              extraActions: const [],
            ),
      body: profileHeader != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                profileHeader,
                Expanded(child: profileBody),
              ],
            )
          : profileBody,
    );
  }
}
