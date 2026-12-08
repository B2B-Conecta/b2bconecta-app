part of 'admin_user_monitoring_panel.dart';

class _PresenceSheetBody extends StatelessWidget {
  const _PresenceSheetBody({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .76,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(child: AdminMobileTitle(title)),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        tooltip: 'Cerrar',
                        icon: const LucideIcon(LucideGlyph.close, size: 19),
                      ),
                    ],
                  ),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      );
}

class _PresenceFiltersSheet extends StatefulWidget {
  const _PresenceFiltersSheet({required this.role, required this.search});

  final _ActivityRoleFilter role;
  final String search;

  @override
  State<_PresenceFiltersSheet> createState() => _PresenceFiltersSheetState();
}

class _PresenceFiltersSheetState extends State<_PresenceFiltersSheet> {
  late var _role = widget.role;
  late final _search = TextEditingController(text: widget.search);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _apply() =>
      Navigator.pop(context, (role: _role, search: _search.text.trim()));

  @override
  Widget build(BuildContext context) => _PresenceSheetBody(
        title: 'Filtros de presencia',
        children: [
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _apply(),
            decoration: const InputDecoration(
              labelText: 'Cuenta',
              hintText: 'Nombre, RIF o ubicación…',
              prefixIcon: LucideIcon(LucideGlyph.search, size: 17),
            ),
          ),
          const SizedBox(height: 10),
          const Text('Tipo de cuenta'),
          AdminMobileChips(
            options: const {
              _ActivityRoleFilter.all: 'Todas',
              _ActivityRoleFilter.aliado: 'Minoristas',
              _ActivityRoleFilter.importador: 'Mayoristas',
            },
            value: _role,
            onChanged: (role) => setState(() => _role = role),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: () {
                  _search.clear();
                  setState(() => _role = _ActivityRoleFilter.all);
                },
                child: const Text('Limpiar filtros'),
              ),
              FilledButton(onPressed: _apply, child: const Text('Aplicar')),
            ],
          ),
        ],
      );
}

class _TodayPresenceSheet extends StatefulWidget {
  const _TodayPresenceSheet({required this.accounts, required this.presence});

  final List<AdminUserActivityRowModel> accounts;
  final ValueListenable<List<AdminUserPresenceRow>?> presence;

  @override
  State<_TodayPresenceSheet> createState() => _TodayPresenceSheetState();
}

class _TodayPresenceSheetState extends State<_TodayPresenceSheet> {
  static const _pageSize = 5;
  bool _onlyOnline = false;
  int _pageIndex = 0;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: widget.presence,
        builder: (_, presence, __) {
          final now = DateTime.now();
          final onlineIds = {
            for (final row in presence ?? const <AdminUserPresenceRow>[])
              if (row.isOnlineAt(now)) row.profileId,
          };
          final accounts = widget.accounts
              .where((row) => !_onlyOnline || onlineIds.contains(row.profileId))
              .toList()
            ..sort((a, b) {
              final aOnline = onlineIds.contains(a.profileId);
              final bOnline = onlineIds.contains(b.profileId);
              if (aOnline != bOnline) return aOnline ? -1 : 1;
              return (b.lastLoginAt?.millisecondsSinceEpoch ?? 0)
                  .compareTo(a.lastLoginAt?.millisecondsSinceEpoch ?? 0);
            });
          final pageIndex = clampListPageIndex(
            pageIndex: _pageIndex,
            total: accounts.length,
            pageSize: _pageSize,
          );
          final page = sliceListPage(
            items: accounts,
            pageIndex: pageIndex,
            pageSize: _pageSize,
          );
          final total = widget.accounts.length;
          return _PresenceSheetBody(
            title: 'Ingresaron hoy',
            children: [
              Text(
                '$total ${total == 1 ? 'cuenta' : 'cuentas'} · Hora de Caracas',
                style: TextStyle(
                  color: B2BThemeExtension.of(context).textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: presence == null
                    ? const AdminMobilePill(
                        'Estado en línea no disponible',
                        tone: AdminMobilePillTone.neutral,
                      )
                    : AdminMobilePill(
                        'En línea · Últimos ${userPresenceOnlineWindow.inMinutes} min',
                        tone: AdminMobilePillTone.success,
                      ),
              ),
              AdminMobileChips(
                options: const {false: 'Todas', true: 'En línea'},
                value: _onlyOnline,
                onChanged: (value) => setState(() {
                  _onlyOnline = value;
                  _pageIndex = 0;
                }),
              ),
              const SizedBox(height: 6),
              if (page.isEmpty)
                _PresenceMessage(widget.accounts.isEmpty
                    ? 'Aún no se registran ingresos hoy.'
                    : presence == null
                        ? 'No se pudo verificar quién está en línea.'
                        : 'Ninguna de estas cuentas está en línea.')
              else ...[
                AdminMobileGroup(
                  children: [
                    for (final account in page)
                      AdminMobileRow(
                        icon: LucideGlyph.store,
                        title: _activityAccountName(account),
                        subtitle: ProfileRoleLabels.labelEs(account.role),
                        grouped: true,
                        accessory: _PresenceStatus(
                          online: presence == null
                              ? null
                              : onlineIds.contains(account.profileId),
                        ),
                      ),
                  ],
                ),
                ListPageBar(
                  total: accounts.length,
                  pageIndex: pageIndex,
                  pageSize: _pageSize,
                  compact: true,
                  alwaysShow: true,
                  onPageIndex: (index) => setState(() => _pageIndex = index),
                ),
              ],
            ],
          );
        },
      );
}

class _PresenceStatus extends StatelessWidget {
  const _PresenceStatus({required this.online});

  final bool? online;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final color = online == true ? theme.successFg : theme.textSecondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          switch (online) {
            true => 'En línea',
            false => 'Ausente',
            null => 'Sin estado',
          },
          style: TextStyle(
              color: color, fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

String _activityAccountName(AdminUserActivityRowModel row) {
  final name = row.businessName?.trim() ?? '';
  return name.isEmpty ? 'Sin nombre comercial' : name;
}

class _MobileActivityAccount extends StatelessWidget {
  const _MobileActivityAccount({required this.row});

  final AdminUserActivityRowModel row;

  void _showDetails(BuildContext context) {
    final name = _activityAccountName(row);
    final rif = row.rif?.trim();
    String? notice;
    var copied = false;
    showAdaptiveAdminSheet<void>(
      context: context,
      builder: (_, __) => StatefulBuilder(builder: (sheet, update) {
        Future<void> copy(String value, String confirmation) async {
          var success = false;
          try {
            await Clipboard.setData(ClipboardData(text: value));
            success = true;
          } catch (_) {
            // The browser or operating system can deny clipboard access.
          }
          if (!sheet.mounted) return;
          update(() {
            copied = success;
            notice = success ? confirmation : 'No se pudo copiar';
          });
        }

        return _PresenceSheetBody(
          title: name,
          children: [
            Text(ProfileRoleLabels.labelEs(row.role)),
            if (rif != null && rif.isNotEmpty) Text(rif),
            const SizedBox(height: 12),
            AdminReportMetrics([
              (
                label: row.ordersLabel,
                value: '${row.ordersCountPeriod}',
                color: null
              ),
              (
                label: 'Entregados',
                value: '${row.ordersDeliveredPeriod}',
                color: null
              ),
              (
                label: 'En curso',
                value: '${row.ordersInProgressPeriod}',
                color: null
              ),
            ]),
            const SizedBox(height: 8),
            Text(
                'Volumen entregado: USD ${row.ordersVolumeUsdPeriod.toStringAsFixed(2)}'),
            Wrap(
              spacing: 6,
              children: [
                TextButton.icon(
                  onPressed: () => copy(name, 'Nombre copiado'),
                  icon: const LucideIcon(LucideGlyph.copy, size: 16),
                  label: const Text('Copiar nombre'),
                ),
                if (rif != null && rif.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => copy(rif, 'RIF copiado'),
                    icon: const LucideIcon(LucideGlyph.copy, size: 16),
                    label: const Text('Copiar RIF'),
                  ),
              ],
            ),
            if (notice case final message?)
              Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  liveRegion: true,
                  child: AdminMobilePill(
                    message,
                    tone: copied
                        ? AdminMobilePillTone.success
                        : AdminMobilePillTone.danger,
                  ),
                ),
              ),
          ],
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final count = row.loginCountPeriod;
    final last = row.lastLoginAt?.toUtc().subtract(const Duration(hours: 4));
    final now = DateTime.now().toUtc().subtract(const Duration(hours: 4));
    final localizations = MaterialLocalizations.of(context);
    final stamp = last == null
        ? 'Sin ingresos'
        : localizations.formatTimeOfDay(
            TimeOfDay.fromDateTime(last),
            alwaysUse24HourFormat: true,
          );
    return AdminReportSurface(
      child: InkWell(
        onTap: () => _showDetails(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_activityAccountName(row),
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                      '${ProfileRoleLabels.labelEs(row.role)} · $count ${count == 1 ? 'ingreso' : 'ingresos'}',
                      style:
                          TextStyle(fontSize: 12, color: theme.textSecondary),
                    ),
                  ],
                ),
              ),
              Container(
                  width: 1,
                  height: 32,
                  color: theme.borderSubtle,
                  margin: const EdgeInsets.symmetric(horizontal: 8)),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Último ingreso',
                        style: TextStyle(
                            fontSize: 11, color: theme.textSecondary)),
                    if (last != null && !DateUtils.isSameDay(last, now))
                      Text(localizations.formatShortDate(last),
                          style: TextStyle(
                              fontSize: 11, color: theme.textSecondary)),
                    Text(stamp,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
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

class _MobileCatalogAccount extends StatelessWidget {
  const _MobileCatalogAccount({
    required this.importer,
    required this.published,
    required this.onTap,
  });

  final ImporterOption importer;
  final bool published;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final locations = [importer.ciudad?.trim(), importer.estado?.trim()]
        .whereType<String>()
        .where((value) => value.isNotEmpty)
        .toSet()
        .join(' · ');
    final name = importer.businessName.trim();
    final badge = AdminMobilePill(
      published ? 'Publicado' : 'Sin catálogo',
      tone:
          published ? AdminMobilePillTone.success : AdminMobilePillTone.neutral,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final badgeAtEnd = constraints.maxWidth >= 346 &&
            MediaQuery.textScalerOf(context).scale(12) <= 14;
        return AdminMobileRow(
          icon: LucideGlyph.store,
          title: name.isEmpty ? 'Sin nombre comercial' : name,
          subtitle: locations.isEmpty ? null : locations,
          accessory: badgeAtEnd ? badge : null,
          badges: badgeAtEnd ? const [] : [badge],
          onTap: onTap,
        );
      },
    );
  }
}

class _PresenceLoading extends StatelessWidget {
  const _PresenceLoading();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
}

class _PresenceMessage extends StatelessWidget {
  const _PresenceMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          message,
          style: TextStyle(color: B2BThemeExtension.of(context).textSecondary),
        ),
      );
}

class _PresenceError extends StatelessWidget {
  const _PresenceError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: _PresenceMessage(message)),
          TextButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      );
}
