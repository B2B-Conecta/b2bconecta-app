import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/layout/b2b_card_shadow.dart';
import 'package:motolink_pro_app/core/widgets/app_notice_message.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'referral_code_format.dart';
import 'referral_invite_config.dart';
import 'external_referrer_model.dart';
import 'package:motolink_pro_app/features/profile/profile_role_labels.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/admin_mobile_reports_widgets.dart';
import 'package:motolink_pro_app/core/layout/adaptive_admin_sheet.dart';
import 'package:motolink_pro_app/core/layout/list_page_bar.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';

/// Admin: vendedores externos (código + QR) y usuarios referidos.
class AdminReferralsPanel extends StatefulWidget {
  const AdminReferralsPanel({super.key, this.mobile = false});

  final bool mobile;

  @override
  State<AdminReferralsPanel> createState() => _AdminReferralsPanelState();
}

class _AdminReferralsPanelState extends State<AdminReferralsPanel> {
  List<ExternalReferrerModel> _rows = const [];
  bool _loading = true;
  String? _error;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await SupabaseService.listAdminExternalReferrers();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  List<ExternalReferrerModel> get _filtered {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return _rows;
    return _rows.where((r) {
      return r.fullName.toLowerCase().contains(q) ||
          r.phone.toLowerCase().contains(q) ||
          r.email.toLowerCase().contains(q) ||
          r.code.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _copy(String text, String ok) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
  }

  Future<void> _setActive(ExternalReferrerModel row, bool active) async {
    try {
      await SupabaseService.adminUpdateExternalReferrer(
        id: row.id,
        active: active,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: AppNoticeMessage.error(
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
          ),
        ),
      );
    }
  }

  Future<void> _deleteReferrer(ExternalReferrerModel row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Eliminar vendedor'),
          content: Text(
            'Se borrará «${row.fullName}» y el código ${row.code} quedará libre '
            'para una nueva alta.\n\n'
            'Los usuarios que ya se registraron con este código no se eliminan; '
            'solo se desvincula el referido.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade800,
              ),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    try {
      await SupabaseService.adminDeleteExternalReferrer(row.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Vendedor ${row.fullName} eliminado.')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: AppNoticeMessage.error(
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
          ),
        ),
      );
    }
  }

  Future<void> _openCreate() async {
    final created = await showAdaptiveAdminSheet<bool>(
      context: context,
      builder: (ctx, _) => const _ExternalReferrerFormSheet(),
    );
    if (created == true) await _load();
  }

  Future<void> _openDetail(ExternalReferrerModel row) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              bottom: MediaQuery.paddingOf(ctx).bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    row.fullName,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${row.phone} · ${row.email}',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    row.active ? 'Activo' : 'Inactivo',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: row.active
                          ? AppColors.brandBlue
                          : AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: QrImageView(
                      data: ReferralInviteConfig.inviteUrlForCode(row.code),
                      version: QrVersions.auto,
                      size: 200,
                      backgroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    row.code,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ReferralInviteConfig.inviteUrlForCode(row.code),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _copy(row.code, 'Código copiado'),
                        icon: const Icon(Icons.copy_outlined, size: 18),
                        label: const Text('Copiar código'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _copy(
                          ReferralInviteConfig.inviteUrlForCode(row.code),
                          'Enlace copiado',
                        ),
                        icon: const Icon(Icons.link, size: 18),
                        label: const Text('Copiar enlace'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${row.referredCount} registro(s) con este código',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await _openReferred(row);
                          },
                          child: const Text('Ver referidos'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            final ok = await showAdaptiveAdminSheet<bool>(
                              context: context,
                              builder: (_, __) =>
                                  _ExternalReferrerFormSheet(existing: row),
                            );
                            if (ok == true) await _load();
                          },
                          child: const Text('Editar'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _deleteReferrer(row);
                    },
                    icon:
                        Icon(Icons.delete_outline, color: Colors.red.shade800),
                    label: Text(
                      'Eliminar vendedor',
                      style: TextStyle(color: Colors.red.shade800),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openReferred(ExternalReferrerModel row) async {
    try {
      final users = await SupabaseService.listAdminReferredUsers(
        referrerId: row.id,
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (ctx) {
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Referidos de ${row.fullName}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Código ${row.code} · ${row.referredCount} registro(s)',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (users.isEmpty)
                    Text(
                      'Aún no hay registros con este código.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                      ),
                    )
                  else
                    PagedItems(
                      items: users,
                      embedded: true,
                      separator: 8,
                      itemBuilder: (u) {
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            u.businessName ?? 'Sin nombre',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            [
                              if (u.role != null)
                                ProfileRoleLabels.labelEs(u.role),
                              if (u.rif != null) u.rif!,
                              if (u.referredAt != null)
                                formatEsShortDateTime(u.referredAt),
                            ].whereType<String>().join(' · '),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: AppNoticeMessage.error('$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  widget.mobile
                      ? 'No pudimos cargar la red de referidos.'
                      : _error!,
                  textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Reintentar')),
            ],
          ),
        ),
      );
    }

    final rows = _filtered;
    if (widget.mobile) return _buildMobile(context, rows);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Buscar nombre, teléfono, correo o código',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: AppColors.fieldFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _openCreate,
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                label: const Text('Nuevo'),
              ),
              IconButton(
                tooltip: 'Actualizar',
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Registre vendedores externos. Ellos no usan la app: reciben un '
            'código y QR para compartir con nuevas tiendas minoristas/mayoristas. '
            'Desmarque Activo para dejar el código fuera de servicio. '
            'Elimine el vendedor si necesita volver a generar el mismo código.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    _rows.isEmpty
                        ? 'No hay vendedores externos. Cree el primero.'
                        : 'Ningún resultado para la búsqueda.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              : PagedItems(
                  items: rows,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  separator: 12,
                  itemBuilder: (r) {
                    final card = Material(
                      color: AppColors.card,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: B2BThemeExtension.of(context).borderSubtle,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _openDetail(r),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(10, 6, 8, 6),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        r.fullName,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${r.code} · ${r.referredCount} referido(s)',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                      Text(
                                        '${r.phone} · ${r.email}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Column(
                              children: [
                                Checkbox(
                                  value: r.active,
                                  onChanged: (v) => _setActive(r, v ?? false),
                                ),
                                Text(
                                  'Activo',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: r.active
                                        ? AppColors.brandBlue
                                        : AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                            const Icon(
                              Icons.qr_code_2,
                              color: AppColors.brandBlue,
                            ),
                          ],
                        ),
                      ),
                    );
                    return B2bCardShadow(child: card);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildMobile(BuildContext context, List<ExternalReferrerModel> rows) {
    final theme = B2BThemeExtension.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final referred = rows.fold<int>(0, (sum, row) => sum + row.referredCount);
    final active = rows.where((row) => row.active).length;
    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
            sliver: SliverList.list(children: [
              const AdminReportTitle('Red de referidos'),
              const SizedBox(height: 10),
              TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Buscar referente o código…',
                  fillColor: theme.surfaceCard,
                  prefixIcon: LucideIcon(LucideGlyph.search,
                      size: 19, color: theme.textSecondary),
                  suffixIcon: _searchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Borrar búsqueda',
                          onPressed: _searchCtrl.clear,
                          icon: const LucideIcon(LucideGlyph.close, size: 17),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              AdminReportMetrics([
                (label: 'Referidos', value: '$referred', color: null),
                (
                  label: 'Referentes activos',
                  value: '$active',
                  color: theme.successFg
                ),
              ], separate: true),
              const SizedBox(height: 14),
              Row(children: [
                const Expanded(child: AdminReportTitle('Referentes')),
                TextButton.icon(
                  onPressed: _openCreate,
                  icon: const LucideIcon(LucideGlyph.userPlus, size: 17),
                  label: const Text('Nuevo'),
                ),
              ]),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                      _rows.isEmpty
                          ? 'Aún no hay referentes registrados.'
                          : 'No encontramos referentes con esa búsqueda.',
                      style: TextStyle(color: theme.textSecondary)),
                ),
            ]),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 16),
            sliver: SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AdminReportSurface(
                    child: Row(children: [
                      Expanded(
                        child: ListTile(
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 10),
                          leading: const AdminReportRowIcon(LucideGlyph.store),
                          title: Text(row.fullName,
                              style: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w800)),
                          subtitle: Text(
                              '${row.referredCount} ${row.referredCount == 1 ? 'referido' : 'referidos'} · ${row.code}'),
                          trailing: const LucideIcon(LucideGlyph.chevronRight,
                              size: 16),
                          onTap: () => _openDetail(row),
                        ),
                      ),
                      Tooltip(
                        message:
                            row.active ? 'Desactivar código' : 'Activar código',
                        child: Switch(
                          value: row.active,
                          onChanged: (value) => _setActive(row, value),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ExternalReferrerFormSheet extends StatefulWidget {
  const _ExternalReferrerFormSheet({this.existing});

  final ExternalReferrerModel? existing;

  @override
  State<_ExternalReferrerFormSheet> createState() =>
      _ExternalReferrerFormSheetState();
}

class _ExternalReferrerFormSheetState
    extends State<_ExternalReferrerFormSheet> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _notes;
  late bool _active;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.fullName ?? '');
    _phone = TextEditingController(text: e?.phone ?? '');
    _email = TextEditingController(text: e?.email ?? '');
    _notes = TextEditingController(text: e?.notes ?? '');
    _active = e?.active ?? true;
    _name.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      if (widget.existing == null) {
        final created = await SupabaseService.adminCreateExternalReferrer(
          fullName: _name.text,
          phone: _phone.text,
          email: _email.text,
          notes: _notes.text,
        );
        if (!_active) {
          await SupabaseService.adminUpdateExternalReferrer(
            id: created.id,
            active: false,
          );
        }
      } else {
        await SupabaseService.adminUpdateExternalReferrer(
          id: widget.existing!.id,
          fullName: _name.text,
          phone: _phone.text,
          email: _email.text,
          active: _active,
          notes: _notes.text,
        );
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: AppNoticeMessage.error(
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final editing = widget.existing != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              editing ? 'Editar vendedor externo' : 'Nuevo vendedor externo',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nombre *',
                border: OutlineInputBorder(),
              ),
            ),
            if (!editing) ...[
              const SizedBox(height: 8),
              Text(
                'El código será ${ReferralCodeFormat.previewCode(_name.text)}. '
                'Si ese código ya está ocupado, se añade un número '
                '(${ReferralCodeFormat.stemFromName(_name.text)}2.B2B). '
                'Para reutilizar el código original, elimine antes el vendedor anterior.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppColors.textSecondary,
                ),
              ),
            ] else ...[
              const SizedBox(height: 8),
              Text(
                'El código ${widget.existing!.code} no cambia al editar el nombre.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Número / teléfono *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Correo *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notes,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notas (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Activo'),
              subtitle: const Text(
                'Si está inactivo, el código deja de aceptar registros nuevos. '
                'El código sigue ocupado. Para liberarlo, elimine el vendedor.',
              ),
              value: _active,
              onChanged:
                  _busy ? null : (v) => setState(() => _active = v ?? false),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      editing ? 'Guardar cambios' : 'Crear y generar código'),
            ),
          ],
        ),
      ),
    );
  }
}
