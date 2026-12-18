import 'package:motolink_pro_app/core/layout/admin_glass_menu.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/core/layout/list_page_bar.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/admin_list_skeleton.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/segmented_filter_bar.dart';
import 'package:motolink_pro_app/features/admin/unified_action_dialog.dart';
import 'package:motolink_pro_app/features/support/support_ticket_category.dart';
import 'package:motolink_pro_app/features/support/support_ticket_detail_screen.dart';
import 'package:motolink_pro_app/features/support/support_ticket_model.dart';
import 'package:motolink_pro_app/features/support/support_ticket_status.dart';

enum _AdminSupportFilter {
  /// Abiertos + en revisión (coincide con el badge del sidebar).
  atencion,
  abiertos,
  enRevision,
  cerrados,
  todos,
}

/// Ancho mínimo para lista + detalle lado a lado.
const double _kMasterDetailMinWidth = 840;
const double _kMasterListMinWidth = 340;
const double _kMasterListFlex = 35;

/// Admin: bandeja de reclamos / Centro de Resolución B2B.
class AdminSupportTicketsPanel extends StatefulWidget {
  const AdminSupportTicketsPanel({
    super.key,
    this.onMobileBack,
    this.isActive = true,
  });

  final VoidCallback? onMobileBack;
  final bool isActive;

  @override
  State<AdminSupportTicketsPanel> createState() =>
      _AdminSupportTicketsPanelState();
}

class _AdminSupportTicketsPanelState extends State<AdminSupportTicketsPanel> {
  List<SupportTicketModel> _rows = [];
  bool _loading = true;
  String? _error;
  String? _selectedTicketId;
  bool _masterDetail = false;
  _AdminSupportFilter _filter = _AdminSupportFilter.todos;
  bool _entryFilterPending = false;
  int _loadVersion = 0;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    MainShellTabController.registerAdminSupportNotificationDeepLink(
      _onSupportNotificationDeepLink,
    );
    if (widget.isActive) _enter();
  }

  @override
  void didUpdateWidget(covariant AdminSupportTicketsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) _enter();
  }

  _AdminSupportFilter get _defaultFilter => _countAtencion > 0
      ? _AdminSupportFilter.atencion
      : _AdminSupportFilter.todos;

  void _enter() {
    // La primera carga de esta entrada ajusta el filtro con los datos actuales.
    _entryFilterPending =
        !MainShellTabController.consumePendingSupportAttentionOnly();
    _filter =
        _entryFilterPending ? _defaultFilter : _AdminSupportFilter.atencion;
    _load();
  }

  void _selectFilter(_AdminSupportFilter filter) {
    _entryFilterPending = false;
    setState(() => _filter = filter);
  }

  @override
  void dispose() {
    MainShellTabController.registerAdminSupportNotificationDeepLink(null);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSupportNotificationDeepLink({bool allowReload = true}) {
    if (!widget.isActive) return;
    if (MainShellTabController.consumePendingSupportAttentionOnly()) {
      _selectFilter(_AdminSupportFilter.atencion);
    }
    final pending = MainShellTabController.peekPendingSupportTicketId() ??
        MainShellTabController.peekPendingNotificationRelatedId();
    if (pending == null) return;
    final ticket = _rows.where((t) => t.id == pending).firstOrNull;
    if (ticket != null) {
      MainShellTabController.consumePendingSupportTicketId();
      MainShellTabController.consumePendingNotificationRelatedId();
      if (widget.onMobileBack != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openDetail(ticket);
        });
      } else {
        setState(() => _selectedTicketId = pending);
      }
    } else if (allowReload && !_loading) {
      _load();
    }
  }

  Future<void> _load({bool silent = false}) async {
    final version = ++_loadVersion;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      // Siempre todos: KPIs y pestañas se resuelven en cliente.
      final rows = await SupabaseService.listSupportTicketsForAdmin(
        openOnly: false,
      );
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _rows = rows;
        _loading = false;
        if (widget.isActive && _entryFilterPending) {
          _filter = _defaultFilter;
          _entryFilterPending = false;
        }
        if (_selectedTicketId != null &&
            !_rows.any((t) => t.id == _selectedTicketId)) {
          _selectedTicketId = null;
        }
      });
      _onSupportNotificationDeepLink(allowReload: false);
    } catch (e) {
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  int get _countAbiertos =>
      _rows.where((t) => t.status == SupportTicketStatus.abierto).length;

  int get _countEnRevision =>
      _rows.where((t) => t.status == SupportTicketStatus.enRevision).length;

  int get _countResueltosHoy {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return _rows.where((t) {
      if (!t.isClosed) return false;
      final closed = t.closedAt?.toLocal() ?? t.updatedAt?.toLocal();
      if (closed == null) return false;
      final d = DateTime(closed.year, closed.month, closed.day);
      return d == today;
    }).length;
  }

  List<SupportTicketModel> get _tabRows {
    switch (_filter) {
      case _AdminSupportFilter.atencion:
        return _rows
            .where(
              (t) =>
                  t.status == SupportTicketStatus.abierto ||
                  t.status == SupportTicketStatus.enRevision,
            )
            .toList();
      case _AdminSupportFilter.abiertos:
        return _rows
            .where((t) => t.status == SupportTicketStatus.abierto)
            .toList();
      case _AdminSupportFilter.enRevision:
        return _rows
            .where((t) => t.status == SupportTicketStatus.enRevision)
            .toList();
      case _AdminSupportFilter.cerrados:
        return _rows.where((t) => t.isClosed).toList();
      case _AdminSupportFilter.todos:
        return _rows;
    }
  }

  int get _countAtencion => _countAbiertos + _countEnRevision;

  List<SupportTicketModel> get _filteredRows {
    final q = _searchCtrl.text.trim().toLowerCase();
    final base = _tabRows;
    if (q.isEmpty) return base;
    return base
        .where(
          (t) =>
              t.subject.toLowerCase().contains(q) ||
              t.creatorDisplayName.toLowerCase().contains(q) ||
              t.categoryLabel.toLowerCase().contains(q) ||
              t.id.toLowerCase().contains(q),
        )
        .toList();
  }

  Future<void> _openDetail(SupportTicketModel ticket) async {
    if (_masterDetail && widget.onMobileBack == null) {
      setState(() => _selectedTicketId = ticket.id);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SupportTicketDetailScreen(
          ticket: ticket,
          isAdminView: true,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openManualTicketDialog() async {
    final created = await UnifiedActionDialog.show<bool>(
      context: context,
      builder: (ctx) => _AdminManualTicketDialog(
        onCreated: () => Navigator.of(ctx).pop(true),
      ),
    );
    if (created == true && mounted) await _load();
  }

  Widget _buildMobile(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final rows = _filteredRows;
    return AdminMobileSearchLayout(
      controller: _searchCtrl,
      hint: 'Buscar reclamo…',
      searchLabel: 'Buscar reclamos',
      onChanged: (_) => setState(() {}),
      headerBuilder: (search, openSearch, progress) => AdminMobileSectionHeader(
        title: 'Soporte',
        onBack: widget.onMobileBack!,
        search: search,
        collapseProgress: progress,
        onSearch: openSearch,
        searchLabel: 'Abrir búsqueda de reclamos',
      ),
      child: RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 7, 12, 5),
                  sliver: SliverList.list(children: [
                    AdminMobileChips(
                        options: {
                          _AdminSupportFilter.todos: 'Todos',
                          _AdminSupportFilter.abiertos: 'Abiertos',
                          _AdminSupportFilter.enRevision: 'En revisión',
                          if (_filter == _AdminSupportFilter.atencion)
                            _AdminSupportFilter.atencion: 'Por atender',
                          if (_filter == _AdminSupportFilter.cerrados)
                            _AdminSupportFilter.cerrados: 'Resueltos',
                        },
                        value: _filter,
                        onChanged: _selectFilter),
                    Row(children: [
                      const Expanded(child: AdminMobileTitle('Reclamos')),
                      AdminGlassMenu.icon(
                        tooltip: 'Más opciones de soporte',
                        icon: const LucideIcon(LucideGlyph.ellipsis, size: 22),
                        menuChildren: [
                          MenuItemButton(
                            onPressed: () =>
                                _selectFilter(_AdminSupportFilter.atencion),
                            child: const Text('Por atender'),
                          ),
                          MenuItemButton(
                            onPressed: () =>
                                _selectFilter(_AdminSupportFilter.cerrados),
                            child: const Text('Resueltos'),
                          ),
                        ],
                      ),
                      IconButton(
                          tooltip: 'Nuevo reclamo',
                          onPressed: _openManualTicketDialog,
                          icon: LucideIcon(LucideGlyph.plus,
                              size: 21, color: theme.brand)),
                    ]),
                    if (_loading && rows.isEmpty)
                      const AdminListSkeleton(
                          padding: EdgeInsets.zero,
                          itemCount: 3,
                          shrinkWrap: true)
                    else if (_error != null)
                      _ErrorState(
                          message: 'No se pudieron cargar los reclamos.',
                          onRetry: _load)
                    else if (rows.isEmpty)
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 18),
                          child:
                              Text('Ningún reclamo coincide con los filtros.')),
                  ])),
              SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                      12, 0, 12, 16 + MediaQuery.paddingOf(context).bottom),
                  sliver: SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (_, index) {
                      final ticket = rows[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: AdminMobileRow(
                          icon: LucideGlyph.headset,
                          title: ticket.subject,
                          subtitle: ticket.creatorDisplayName,
                          badges: [
                            AdminMobilePill(
                              ticket.isClosed
                                  ? 'Resuelto'
                                  : SupportTicketStatus.labelEs(ticket.status),
                              tone: ticket.isClosed
                                  ? AdminMobilePillTone.success
                                  : AdminMobilePillTone.warning,
                            )
                          ],
                          onTap: () => _openDetail(ticket),
                        ),
                      );
                    },
                  )),
            ],
          )),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onMobileBack != null) return _buildMobile(context);
    final theme = B2BThemeExtension.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SupportHeader(
            abiertos: _countAbiertos,
            enRevision: _countEnRevision,
            resueltosHoy: _countResueltosHoy,
            onNewTicket: _openManualTicketDialog,
            onRefresh: _load,
          ),
          const SizedBox(height: 14),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _masterDetail = constraints.maxWidth >= _kMasterDetailMinWidth;
                final listW = _masterDetail
                    ? (constraints.maxWidth * (_kMasterListFlex / 100))
                        .clamp(_kMasterListMinWidth, 420.0)
                    : constraints.maxWidth;
                final shell = DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.surfaceCard,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: theme.borderSubtle),
                    boxShadow: [
                      BoxShadow(
                        color: theme.textPrimary.withOpacity(
                          Theme.of(context).brightness == Brightness.dark
                              ? 0.28
                              : 0.05,
                        ),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: _masterDetail
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: listW,
                                child: _buildListPane(theme),
                              ),
                              VerticalDivider(
                                width: 1,
                                thickness: 1,
                                color: theme.borderSubtle,
                              ),
                              Expanded(child: _buildDetailPane(theme)),
                            ],
                          )
                        : _buildListPane(theme),
                  ),
                );
                return shell;
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailPane(B2BThemeExtension theme) {
    final selected = _rows.where((t) => t.id == _selectedTicketId).firstOrNull;
    if (selected == null) {
      return const _ResolutionEmptyState();
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: SupportTicketDetailScreen(
        key: ValueKey<String>('support-detail-${selected.id}'),
        ticket: selected,
        isAdminView: true,
        embedded: true,
        onTicketChanged: () => _load(silent: true),
      ),
    );
  }

  Widget _buildListPane(B2BThemeExtension theme) {
    final visible = _filteredRows;
    return ColoredBox(
      color: theme.surfaceCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
              decoration: InputDecoration(
                hintText: 'Buscar por asunto, ID o empresa…',
                hintStyle: TextStyle(
                  color: theme.textMuted,
                  fontSize: 13.5,
                ),
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 6),
                  child: LucideIcon(
                    LucideGlyph.search,
                    size: 18,
                    color: theme.textSecondary,
                  ),
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 36,
                  minHeight: 36,
                ),
                filled: true,
                fillColor: theme.inputFill,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: theme.brand, width: 1.2),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu
                ? _WebSupportFilters(
                    labels: [
                      'Por atender ($_countAtencion)',
                      'Abiertos ($_countAbiertos)',
                      'En revisión ($_countEnRevision)',
                      'Cerrados',
                      'Todos',
                    ],
                    selectedIndex: _filter.index,
                    onSelected: (index) =>
                        _selectFilter(_AdminSupportFilter.values[index]),
                  )
                : SegmentedFilterBar(
                    labels: [
                      'Por atender ($_countAtencion)',
                      'Abiertos ($_countAbiertos)',
                      'En revisión ($_countEnRevision)',
                      'Cerrados',
                      'Todos',
                    ],
                    selectedIndex: _filter.index,
                    onSelected: (index) =>
                        _selectFilter(_AdminSupportFilter.values[index]),
                  ),
          ),
          Expanded(
            child: _loading
                ? const AdminListSkeleton(
                    padding: EdgeInsets.fromLTRB(14, 4, 14, 16),
                  )
                : _error != null
                    ? _ErrorState(message: _error!, onRetry: _load)
                    : visible.isEmpty
                        ? RefreshIndicator(
                            onRefresh: _load,
                            color: theme.brand,
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: const [
                                SizedBox(height: 48),
                                _InboxEmptyState(),
                              ],
                            ),
                          )
                        : PagedItems<SupportTicketModel>(
                            items: visible,
                            itemKey: (t) => t.id,
                            resetKey: '${_filter.name}|${_searchCtrl.text}',
                            padding: const EdgeInsets.fromLTRB(10, 4, 10, 16),
                            separator: 6,
                            onRefresh: _load,
                            itemBuilder: (t) => _SupportTicketTile(
                              ticket: t,
                              selected:
                                  _selectedTicketId == t.id && _masterDetail,
                              showOpenHint: !_masterDetail,
                              onTap: () => _openDetail(t),
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

// ─── Header + KPIs ───────────────────────────────────────────────────────────

class _SupportHeader extends StatelessWidget {
  const _SupportHeader({
    required this.abiertos,
    required this.enRevision,
    required this.resueltosHoy,
    required this.onNewTicket,
    required this.onRefresh,
  });

  final int abiertos;
  final int enRevision;
  final int resueltosHoy;
  final VoidCallback onNewTicket;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 720;
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Soporte',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: theme.textPrimary,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Reclamos · atención a talleres y proveedores',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: theme.textSecondary,
          ),
        ),
      ],
    );

    final pills = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _KpiPill(
          label: 'Abiertos',
          value: abiertos,
          foreground: theme.brand,
          background: theme.brandContainer,
        ),
        _KpiPill(
          label: 'En revisión',
          value: enRevision,
          foreground: theme.textPrimary,
          background: theme.surfaceSubtle,
        ),
        _KpiPill(
          label: 'Resueltos hoy',
          value: resueltosHoy,
          foreground: theme.successFg,
          background: theme.successBg,
        ),
        IconButton(
          tooltip: 'Actualizar',
          onPressed: onRefresh,
          style: IconButton.styleFrom(
            minimumSize: const Size(
              AppBreakpoints.minTouchTarget,
              AppBreakpoints.minTouchTarget,
            ),
          ),
          icon: LucideIcon(
            LucideGlyph.refreshCw,
            size: 18,
            color: theme.textSecondary,
          ),
        ),
        FilledButton.icon(
          onPressed: onNewTicket,
          style: FilledButton.styleFrom(
            backgroundColor: theme.brand,
            foregroundColor: theme.surfaceCard,
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: LucideIcon(
            LucideGlyph.plus,
            size: 16,
            color: theme.surfaceCard,
          ),
          label: Text(
            narrow ? 'Nuevo' : 'Nuevo ticket manual',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: theme.surfaceCard,
            ),
          ),
        ),
      ],
    );

    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          titleBlock,
          const SizedBox(height: 12),
          pills,
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: titleBlock),
        const SizedBox(width: 12),
        pills,
      ],
    );
  }
}

class _KpiPill extends StatelessWidget {
  const _KpiPill({
    required this.label,
    required this.value,
    required this.foreground,
    required this.background,
  });

  final String label;
  final int value;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: foreground.withOpacity(0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$value',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: foreground,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Ticket row ──────────────────────────────────────────────────────────────

class _SupportTicketTile extends StatelessWidget {
  const _SupportTicketTile({
    required this.ticket,
    required this.selected,
    required this.showOpenHint,
    required this.onTap,
  });

  final SupportTicketModel ticket;
  final bool selected;
  final bool showOpenHint;
  final VoidCallback onTap;

  String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      final s = parts.first;
      return s.substring(0, s.length >= 2 ? 2 : 1).toUpperCase();
    }
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  String get _roleLabel =>
      ticket.authorRole == 'importador' ? 'Mayorista' : 'Minorista';

  String get _excerpt {
    final cat = ticket.categoryLabel;
    return '$cat · ${_roleLabel.toLowerCase()}';
  }

  bool get _urgent =>
      !ticket.isClosed &&
      (ticket.category == SupportTicketCategory.pago ||
          ticket.category == SupportTicketCategory.kyc);

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final desktop =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    final t = ticket;
    final when = t.updatedAt ?? t.createdAt;
    final whenLabel =
        desktop ? formatEsShortDateTime12h(when) : _relativeEs(when);

    return Material(
      color: selected ? theme.brandContainer : theme.surfaceCard,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: Duration(milliseconds: desktop ? 180 : 0),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color:
                  selected ? theme.brand.withOpacity(0.55) : theme.borderSubtle,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: theme.brandContainer,
                    child: Text(
                      _initials(t.creatorDisplayName),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: theme.brand,
                      ),
                    ),
                  ),
                  Positioned(
                    right: -4,
                    bottom: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: theme.surfaceSubtle,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: theme.borderSubtle),
                      ),
                      child: Text(
                        _roleLabel == 'Mayorista' ? 'May' : 'Min',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          color: theme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.creatorDisplayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: theme.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          whenLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: theme.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      t.subject,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: theme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _excerpt,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: theme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (_urgent)
                          _StatusChip(
                            label: 'Urgente',
                            foreground: Theme.of(context).colorScheme.error,
                            background: Theme.of(context)
                                .colorScheme
                                .error
                                .withOpacity(0.12),
                          ),
                        _StatusChip.fromTicket(t, theme),
                      ],
                    ),
                    if (selected && showOpenHint) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Toque para abrir la conversación',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: theme.brand,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.foreground,
    required this.background,
  });

  factory _StatusChip.fromTicket(
    SupportTicketModel t,
    B2BThemeExtension theme,
  ) {
    if (t.isClosed) {
      return _StatusChip(
        label: 'Resuelto',
        foreground: theme.successFg,
        background: theme.successBg,
      );
    }
    if (t.status == SupportTicketStatus.enRevision) {
      return _StatusChip(
        label: 'En revisión',
        foreground: theme.textPrimary,
        background: theme.surfaceSubtle,
      );
    }
    return _StatusChip(
      label: 'Abierto',
      foreground: theme.brand,
      background: theme.brandContainer,
    );
  }

  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: foreground,
        ),
      ),
    );
  }
}

// ─── Empty / error / placeholder ─────────────────────────────────────────────

class _InboxEmptyState extends StatelessWidget {
  const _InboxEmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: theme.surfaceSubtle,
              shape: BoxShape.circle,
              border: Border.all(color: theme.borderSubtle),
            ),
            alignment: Alignment.center,
            child: LucideIcon(
              LucideGlyph.inbox,
              size: 28,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Bandeja al día',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'No hay reclamos pendientes en esta categoría',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: theme.textSecondary,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _ResolutionEmptyState extends StatelessWidget {
  const _ResolutionEmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return ColoredBox(
      color: theme.surfaceCard,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            margin: const EdgeInsets.all(24),
            padding: const EdgeInsets.fromLTRB(28, 32, 28, 28),
            decoration: BoxDecoration(
              color: theme.surfaceSubtle,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: theme.brandContainer,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: LucideIcon(
                    LucideGlyph.messagesSquare,
                    size: 32,
                    color: theme.brand,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Centro de Resolución B2B',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Selecciona un reclamo de la bandeja para ver la '
                  'conversación, responder al taller o proveedor y '
                  'cerrar el ticket cuando quede resuelto.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: theme.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final err = Theme.of(context).colorScheme.error;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LucideIcon(LucideGlyph.circleAlert, size: 28, color: err),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: err, fontSize: 13),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.textPrimary,
                side: BorderSide(color: theme.borderStrong),
              ),
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Nuevo ticket manual ─────────────────────────────────────────────────────

class _AdminManualTicketDialog extends StatefulWidget {
  const _AdminManualTicketDialog({required this.onCreated});

  final VoidCallback onCreated;

  @override
  State<_AdminManualTicketDialog> createState() =>
      _AdminManualTicketDialogState();
}

class _AdminManualTicketDialogState extends State<_AdminManualTicketDialog> {
  final _subjectCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  String _category = SupportTicketCategory.plataforma;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final subject = _subjectCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (subject.isEmpty || body.isEmpty) {
      setState(() => _error = 'Asunto y descripción son obligatorios.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SupabaseService.createSupportTicket(
        subject: subject,
        category: _category,
        body: body,
      );
      if (!mounted) return;
      widget.onCreated();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return UnifiedActionDialog(
      title: 'Nuevo ticket manual',
      subtitle: 'Registra un reclamo interno o de seguimiento.',
      glyph: LucideGlyph.messageSquarePlus,
      tone: UnifiedActionTone.info,
      maxWidth: 480,
      busy: _busy,
      primaryEnabled: !_busy,
      primaryLabel: 'Crear ticket',
      onPrimary: _submit,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminGlassSelect<String>(
            value: _category,
            decoration: InputDecoration(
              labelText: 'Categoría',
              filled: true,
              fillColor: theme.inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            items: [
              for (final c in SupportTicketCategory.all)
                DropdownMenuItem(
                  value: c,
                  child: Text(SupportTicketCategory.labelEs(c)),
                ),
            ],
            onChanged: _busy
                ? null
                : (v) {
                    if (v != null) setState(() => _category = v);
                  },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _subjectCtrl,
            enabled: !_busy,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Asunto',
              filled: true,
              fillColor: theme.inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _bodyCtrl,
            enabled: !_busy,
            minLines: 3,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Descripción / primer mensaje',
              alignLabelWithHint: true,
              filled: true,
              fillColor: theme.inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Fila web de pastillas con scroll horizontal, flechas y rueda/trackpad.
///
/// El listado maestro es estrecho: sin flechas ni puente de rueda→horizontal
/// las pastillas finales (p. ej. «Cerrados») quedan recortadas sin forma
/// descubrible de llegar a ellas.
class _WebSupportFilters extends StatefulWidget {
  const _WebSupportFilters({
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  State<_WebSupportFilters> createState() => _WebSupportFiltersState();
}

class _WebSupportFiltersState extends State<_WebSupportFilters> {
  final _scroll = ScrollController();
  final _pillKeys = <int, GlobalKey>{};
  bool _canScrollLeft = false;
  bool _canScrollRight = false;
  bool _overflows = false;
  double _lastViewport = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_syncEdges);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncEdges();
      _ensureSelectedVisible();
    });
  }

  @override
  void didUpdateWidget(covariant _WebSupportFilters oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex ||
        oldWidget.labels.length != widget.labels.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncEdges();
        if (oldWidget.selectedIndex != widget.selectedIndex) {
          _ensureSelectedVisible();
        }
      });
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_syncEdges);
    _scroll.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(int index) =>
      _pillKeys.putIfAbsent(index, GlobalKey.new);

  void _syncEdges() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final left = pos.pixels > 0.5;
    final right = pos.pixels < pos.maxScrollExtent - 0.5;
    final overflows = pos.maxScrollExtent > 0.5;
    if (left != _canScrollLeft ||
        right != _canScrollRight ||
        overflows != _overflows) {
      setState(() {
        _canScrollLeft = left;
        _canScrollRight = right;
        _overflows = overflows;
      });
    }
  }

  Future<void> _ensureSelectedVisible() async {
    final ctx = _keyFor(widget.selectedIndex).currentContext;
    if (ctx == null) return;
    await Scrollable.ensureVisible(
      ctx,
      alignment: 0.15,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
    if (mounted) _syncEdges();
  }

  Future<void> _nudge(bool forward) async {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final step = (pos.viewportDimension * 0.72).clamp(96.0, 220.0);
    final target = (pos.pixels + (forward ? step : -step))
        .clamp(0.0, pos.maxScrollExtent);
    await _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
    if (mounted) _syncEdges();
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scroll.hasClients) return;
    final delta =
        event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()
            ? event.scrollDelta.dx
            : event.scrollDelta.dy;
    if (delta == 0) return;
    final pos = _scroll.position;
    final next = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    if (next == pos.pixels) return;
    _scroll.jumpTo(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        if ((constraints.maxWidth - _lastViewport).abs() > 0.5) {
          _lastViewport = constraints.maxWidth;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _syncEdges();
            _ensureSelectedVisible();
          });
        }

        return SizedBox(
          height: 40,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Listener(
                onPointerSignal: _onPointerSignal,
                child: ScrollConfiguration(
                  behavior: const _WebFilterScrollBehavior(),
                  child: SingleChildScrollView(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    // Padding simétrico solo si hay overflow: las flechas
                    // van en overlay y no cambian al ir a izquierda/derecha.
                    padding: EdgeInsets.symmetric(
                      horizontal: _overflows ? 28 : 0,
                    ),
                    child: Row(
                      children: [
                        for (var i = 0; i < widget.labels.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          KeyedSubtree(
                            key: _keyFor(i),
                            child: _WebFilterPill(
                              label: widget.labels[i],
                              selected: i == widget.selectedIndex,
                              onTap: () => widget.onSelected(i),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              // Flechas en overlay: no reservan hueco fijo → sin salto al
              // aparecer/desaparecer; el padding del scroll las deja usable.
              if (_canScrollLeft)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: _WebFilterScrollArrow(
                    theme: theme,
                    forward: false,
                    onPressed: () => _nudge(false),
                  ),
                ),
              if (_canScrollRight)
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: _WebFilterScrollArrow(
                    theme: theme,
                    forward: true,
                    onPressed: () => _nudge(true),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _WebFilterScrollBehavior extends MaterialScrollBehavior {
  const _WebFilterScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}

class _WebFilterScrollArrow extends StatelessWidget {
  const _WebFilterScrollArrow({
    required this.theme,
    required this.forward,
    required this.onPressed,
  });

  final B2BThemeExtension theme;
  final bool forward;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label =
        forward ? 'Ver más filtros' : 'Ver filtros anteriores';
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: theme.surfaceCard,
          elevation: 0,
          shape: CircleBorder(
            side: BorderSide(color: theme.borderSubtle),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(
              width: 28,
              height: 28,
              child: Center(
                child: LucideIcon(
                  forward ? LucideGlyph.chevronRight : LucideGlyph.chevronLeft,
                  size: 16,
                  color: theme.brand,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WebFilterPill extends StatelessWidget {
  const _WebFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final onBrand = Theme.of(context).colorScheme.onPrimary;
    return Focus(
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.space) {
          onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      onFocusChange: (hasFocus) {
        if (!hasFocus) return;
        final target = context;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!target.mounted) return;
          Scrollable.ensureVisible(
            target,
            alignment: 0.2,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          );
        });
      },
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasFocus;
          return Material(
            color: theme.surfaceCard.withOpacity(0),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(999),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: selected ? theme.brand : theme.surfaceSubtle,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: focused
                        ? theme.brand
                        : (selected ? theme.brand : theme.borderSubtle),
                    width: focused ? 1.6 : 1,
                  ),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? onBrand : theme.textSecondary,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

String _relativeEs(DateTime? dt) {
  if (dt == null) return '—';
  final local = dt.toLocal();
  final d = DateTime.now().difference(local);
  if (d.inSeconds < 45) return 'Ahora';
  if (d.inMinutes < 60) return 'Hace ${d.inMinutes}m';
  if (d.inHours < 24) return 'Hace ${d.inHours}h';
  if (d.inDays < 7) return 'Hace ${d.inDays}d';
  return formatEsShortDateTime(local);
}
