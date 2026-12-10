import 'package:motolink_pro_app/core/layout/glass_dropdown_form_field.dart';
import 'package:motolink_pro_app/features/direct_admin/direct_admin_chat.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'support_ticket_category.dart';
import 'support_ticket_model.dart';
import 'support_ticket_status.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'support_ticket_detail_screen.dart';
import '../../core/layout/app_breakpoints.dart';
import 'mobile_create_support_ticket_screen.dart';
import 'mobile_support_widgets.dart';

part 'support_tickets_mobile.dart';

/// Listado y creación de reclamos (aliado / importador).
class SupportTicketsScreen extends StatefulWidget {
  const SupportTicketsScreen({
    super.key,
    this.relatedTransactionRequestId,
  });

  /// Si se abre desde un pedido, se vincula en backend sin pedir UUID al usuario.
  final String? relatedTransactionRequestId;

  @override
  State<SupportTicketsScreen> createState() => _SupportTicketsScreenState();
}

class _SupportTicketsScreenState extends State<SupportTicketsScreen> {
  static const _openLimit = 3;
  List<SupportTicketModel> _rows = [];
  int _openCount = 0;
  bool _loading = true;
  String? _error;
  SupportTicketFilter _mobileFilter = SupportTicketFilter.all;
  SupportTicketModel? _selectedTicket;
  int _loadVersion = 0;

  void _setMobileFilter(SupportTicketFilter filter) {
    setState(() {
      _mobileFilter = filter;
      _selectedTicket = null;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final version = ++_loadVersion;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        SupabaseService.listMySupportTickets(),
        SupabaseService.countMyOpenSupportTickets(),
      ]);
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _rows = results[0] as List<SupportTicketModel>;
        for (final ticket in _rows) {
          if (ticket.id == _selectedTicket?.id) _selectedTicket = ticket;
        }
        _openCount = results[1] as int;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openCreateSheet() async {
    if (MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu) {
      await _openMobileCreate();
      return;
    }
    final created = await showModalBottomSheet<SupportTicketModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      constraints: const BoxConstraints(maxWidth: 560),
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => _CreateSupportTicketSheet(
        relatedTransactionRequestId: widget.relatedTransactionRequestId,
      ),
    );

    if (mounted && created != null) {
      _setMobileFilter(SupportTicketFilter.open);
      await _openDesktopTicket(created);
    }
  }

  Future<void> _openDesktopTicket(SupportTicketModel ticket) async {
    if (MediaQuery.sizeOf(context).width >= 1000) {
      setState(() => _selectedTicket = ticket);
      await _load();
    } else {
      await _openMobileTicket(ticket);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu) {
      return _buildMobile();
    }
    final active = _mobileFilter == SupportTicketFilter.closed
        ? <SupportTicketModel>[]
        : _rows.where((ticket) => !ticket.isClosed).toList();
    final closed = _mobileFilter == SupportTicketFilter.open
        ? <SupportTicketModel>[]
        : _rows.where((ticket) => ticket.isClosed).toList();
    final selected = _selectedTicket;
    final wide = MediaQuery.sizeOf(context).width >= 1000;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Text('Atención al cliente'),
        actions: [
          const DirectContactButton(),
          IconButton(
            tooltip: 'Actualizar reclamos',
            onPressed: _loading ? null : _load,
            icon: const MaterialLucideIcon(Icons.refresh),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 1280 : 1000),
            child: Row(children: [
              Expanded(
                  flex: 4,
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                      children: [
                        _supportSummary(),
                        const SizedBox(height: 16),
                        Wrap(spacing: 8, children: [
                          for (final (filter, label) in const [
                            (SupportTicketFilter.all, 'Todos'),
                            (SupportTicketFilter.open, 'Abiertos'),
                            (SupportTicketFilter.closed, 'Cerrados'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: _mobileFilter == filter,
                              onSelected: (_) => _setMobileFilter(filter),
                            ),
                        ]),
                        const SizedBox(height: 12),
                        if (_loading)
                          const LinearProgressIndicator(
                            semanticsLabel: 'Cargando reclamos',
                          )
                        else if (_error != null)
                          _messagePanel(
                            icon: Icons.error_outline,
                            title: 'No pudimos cargar tus reclamos',
                            description:
                                'Intenta actualizar para volver a consultarlos.',
                            action: TextButton(
                              onPressed: _load,
                              child: const Text('Reintentar'),
                            ),
                          )
                        else if (_rows.isEmpty)
                          _messagePanel(
                            title: 'Aún no tienes reclamos',
                            description:
                                'Cuando abras un reclamo, podrás seguirlo desde aquí.',
                          )
                        else if (active.isEmpty && closed.isEmpty)
                          _messagePanel(
                            title: 'No hay reclamos en este filtro',
                            description: 'Selecciona otro filtro para verlos.',
                          )
                        else ...[
                          if (active.isNotEmpty) ...[
                            _sectionHeading('Reclamos activos'),
                            for (final ticket in active) _ticketRow(ticket),
                          ],
                          if (closed.isNotEmpty) ...[
                            if (active.isNotEmpty) const SizedBox(height: 14),
                            _sectionHeading('Historial de reclamos'),
                            for (final ticket in closed) _ticketRow(ticket),
                          ],
                        ],
                      ],
                    ),
                  )),
              if (wide) ...[
                const VerticalDivider(width: 1),
                Expanded(
                    flex: 5,
                    child: selected == null
                        ? const Center(
                            child: Text(
                                'Selecciona un reclamo para ver la conversación.'))
                        : SupportTicketDetailScreen(
                            key: ValueKey(selected.id),
                            ticket: selected,
                            isAdminView: false,
                            embedded: true,
                            onTicketChanged: _load,
                          )),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _supportSummary() {
    final atLimit = _openCount >= _openLimit;
    final canCreate = !_loading && _error == null && !atLimit;
    final summary = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Builder(
          builder: (context) {
            final theme = B2BThemeExtension.of(context);
            return Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.brandContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: LucideIcon(
                LucideGlyph.headset,
                size: 22,
                color: theme.brand,
              ),
            );
          },
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '¿Cómo podemos ayudarte?',
                style: TextStyle(
                    fontSize: 22, height: 1.2, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Consulta al equipo B2B Conecta sobre tu cuenta, pagos, pedidos, '
                'verificación o fallas de la plataforma.',
                style: TextStyle(height: 1.4, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
    final action = FilledButton.icon(
      onPressed: canCreate ? _openCreateSheet : null,
      icon: const MaterialLucideIcon(Icons.add_comment_outlined, size: 19),
      label: const Text('Abrir reclamo'),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.fieldFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: LayoutBuilder(builder: (context, constraints) {
          final sideBySide = constraints.maxWidth >= 630 &&
              MediaQuery.textScalerOf(context).scale(14) <= 18;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sideBySide)
                Row(children: [
                  Expanded(child: summary),
                  const SizedBox(width: 24),
                  action,
                ])
              else ...[
                summary,
                const SizedBox(height: 14),
                action,
              ],
              if (!_loading && _error == null) ...[
                Divider(height: 24, color: AppColors.borderSubtle),
                Text(
                  '$_openCount de $_openLimit reclamos abiertos',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (atLimit)
                  Text(
                    'Cierra un reclamo para poder abrir otro.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
              ],
            ],
          );
        }),
      ),
    );
  }

  Color get _accent =>
      AppColors.isDarkOf(context) ? const Color(0xFFB3C8FF) : AppColors.brand;

  Widget _sectionHeading(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Semantics(
          header: true,
          child: Text(title,
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ),
      );

  Widget _messagePanel({
    required String title,
    required String description,
    Widget? action,
    IconData? icon,
  }) =>
      Material(
        color: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: AppColors.borderSubtle),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              icon == null
                  ? LucideIcon(LucideGlyph.messageCircle,
                      color: _accent, size: 28)
                  : MaterialLucideIcon(icon, color: _accent, size: 28),
              const SizedBox(height: 8),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 4),
              Text(description,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary)),
              if (action != null) action,
            ],
          ),
        ),
      );

  Widget _ticketRow(SupportTicketModel ticket) {
    final inReview = ticket.status.trim() == SupportTicketStatus.enRevision;
    final statusColor = ticket.isClosed
        ? AppColors.textSecondary
        : inReview
            ? (AppColors.isDarkOf(context)
                ? AppColors.warningAmberOnDark
                : AppColors.warningAmber)
            : _accent;
    final status = DecoratedBox(
      decoration: BoxDecoration(
        color: statusColor.withOpacity(0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(ticket.statusLabel,
            style: TextStyle(
                color: statusColor, fontSize: 12, fontWeight: FontWeight.w700)),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: _selectedTicket?.id == ticket.id
            ? B2BThemeExtension.of(context).brand.withOpacity(0.08)
            : AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: AppColors.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openDesktopTicket(ticket),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                ticket.isClosed
                    ? MaterialLucideIcon(Icons.check_circle_outline,
                        color: AppColors.textSecondary, size: 22)
                    : LucideIcon(LucideGlyph.messageCircle,
                        color: _accent, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ticket.subject,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 10,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          status,
                          Text(ticket.categoryLabel,
                              style: TextStyle(color: AppColors.textSecondary)),
                          if (ticket.createdAt != null)
                            Text(formatEsShortDateTime(ticket.createdAt),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                MaterialLucideIcon(Icons.chevron_right,
                    color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CreateSupportTicketSheet extends StatefulWidget {
  const _CreateSupportTicketSheet({this.relatedTransactionRequestId});

  final String? relatedTransactionRequestId;

  @override
  State<_CreateSupportTicketSheet> createState() =>
      _CreateSupportTicketSheetState();
}

class _CreateSupportTicketSheetState extends State<_CreateSupportTicketSheet> {
  final _subjectCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  String _category = SupportTicketCategory.plataforma;
  bool _saving = false;
  String? _createdId;

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final id = _createdId ??
          await SupabaseService.createSupportTicket(
            subject: _subjectCtrl.text,
            category: _category,
            body: _bodyCtrl.text,
            relatedTransactionRequestId: widget.relatedTransactionRequestId,
          );
      _createdId = id;
      final ticket = await SupabaseService.fetchSupportTicketById(id);
      if (ticket == null) throw StateError('Reclamo no disponible');
      if (!mounted) return;
      Navigator.pop(context, ticket);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(_createdId != null
                ? 'Tu reclamo se registró. Reintenta abrir la conversación.'
                : supportFailureMessage(e))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Nuevo reclamo',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            const SizedBox(height: 12),
            GlassDropdownFormField<String>(
              value: _category,
              decoration: const InputDecoration(
                labelText: 'Categoría',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final c in SupportTicketCategory.all)
                  DropdownMenuItem(
                    value: c,
                    child: Text(SupportTicketCategory.labelEs(c)),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (v) {
                      if (v != null) setState(() => _category = v);
                    },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _subjectCtrl,
              decoration: const InputDecoration(
                labelText: 'Asunto',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _bodyCtrl,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Describa su incidencia',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Cancelar'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Enviando…' : 'Enviar'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
