import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/stored_file_actions.dart';
import 'package:motolink_pro_app/core/utils/stored_file_page.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/onboarding/supply_framework_contract_acceptance.dart';
import 'package:motolink_pro_app/features/onboarding/supply_framework_contract_service.dart';
import 'package:motolink_pro_app/features/onboarding/supply_framework_contract_template.dart';

/// Admin: copia exacta aceptada del Contrato Marco (Mayorista).
class OwnerSupplyContractSection extends StatefulWidget {
  const OwnerSupplyContractSection({
    super.key,
    required this.profileId,
    this.accountEmail,
    this.compact = false,
  });

  final String profileId;

  /// Correo de la cuenta (aceptante habitual = el mismo perfil).
  final String? accountEmail;

  final bool compact;

  @override
  State<OwnerSupplyContractSection> createState() =>
      _OwnerSupplyContractSectionState();
}

class _OwnerSupplyContractSectionState extends State<OwnerSupplyContractSection> {
  List<SupplyFrameworkContractAcceptance> _history = const [];
  bool _loading = true;
  String? _error;
  bool _pdfMissing = false;
  bool _historyExpanded = false;
  int _loadGen = 0;

  SupplyFrameworkContractAcceptance? get _active {
    for (final row in _history) {
      if (row.isActive) return row;
    }
    return _history.isEmpty ? null : _history.first;
  }

  List<SupplyFrameworkContractAcceptance> get _superseded =>
      _history.where((e) => !e.isActive).toList(growable: false);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant OwnerSupplyContractSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profileId != widget.profileId) {
      setState(() {
        _history = const [];
        _pdfMissing = false;
        _historyExpanded = false;
        _error = null;
      });
      _load();
    }
  }

  Future<void> _load() async {
    final gen = ++_loadGen;
    final profileId = widget.profileId;
    setState(() {
      _loading = true;
      _error = null;
      _pdfMissing = false;
    });
    try {
      final rows = await SupplyFrameworkContractService.fetchAcceptanceHistory(
        profileId: profileId,
      );
      if (!mounted || gen != _loadGen || profileId != widget.profileId) return;

      SupplyFrameworkContractAcceptance? active;
      for (final row in rows) {
        if (row.isActive) {
          active = row;
          break;
        }
      }
      active ??= rows.isEmpty ? null : rows.first;

      var missing = false;
      if (active != null && active.storagePath.trim().isNotEmpty) {
        missing = !await SupplyFrameworkContractService.isStoredPdfAvailable(
          active.storagePath,
        );
      } else if (active != null) {
        missing = true;
      }

      if (!mounted || gen != _loadGen || profileId != widget.profileId) return;
      setState(() {
        _history = rows;
        _pdfMissing = missing;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _loadGen) return;
      setState(() {
        _history = const [];
        _loading = false;
        _error = e.toString();
      });
    }
  }

  String _acceptorLabel(SupplyFrameworkContractAcceptance row) {
    final email = widget.accountEmail?.trim();
    if (email != null && email.isNotEmpty && row.acceptedBy == widget.profileId) {
      return email;
    }
    if (email != null && email.isNotEmpty) return email;
    return 'Cuenta del proveedor';
  }

  String _fileName(SupplyFrameworkContractAcceptance row) {
    var safe = row.businessName.trim().replaceAll(RegExp(r'[^\w\-]+'), '_');
    if (safe.length > 40) safe = safe.substring(0, 40);
    return 'Contrato_Marco_${safe.isEmpty ? row.id : safe}.pdf';
  }

  Future<void> _open(SupplyFrameworkContractAcceptance row) async {
    try {
      await openStoredFile(
        context,
        signedUrl: () =>
            SupplyFrameworkContractService.createSignedUrl(row.storagePath),
        fileName: _fileName(row),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _pdfMissing = true);
    }
  }

  Future<void> _download(SupplyFrameworkContractAcceptance row) async {
    try {
      final url = await SupplyFrameworkContractService.createSignedUrl(
        row.storagePath,
      );
      if (!mounted) return;
      await downloadStoredFile(url, _fileName(row));
    } catch (_) {
      if (!mounted) return;
      setState(() => _pdfMissing = true);
      final theme = B2BThemeExtension.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Documento no disponible.',
            style: TextStyle(color: theme.textPrimary),
          ),
          backgroundColor: theme.surfaceCard,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final active = _active;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              SupplyFrameworkContractTemplate.title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: theme.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_error != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No se pudo cargar el contrato.',
                    style: TextStyle(fontSize: 12, color: theme.textSecondary),
                  ),
                  TextButton(
                    onPressed: _load,
                    child: const Text('Reintentar'),
                  ),
                ],
              )
            else if (active == null)
              Text(
                'Sin aceptación registrada',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: theme.textSecondary,
                ),
              )
            else ...[
              _StatusLine(
                theme: theme,
                pdfMissing: _pdfMissing,
              ),
              const SizedBox(height: 6),
              Text(
                formatEsShortDateTime(active.acceptedAt.toLocal()),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: theme.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Aceptado por: ${_acceptorLabel(active)}',
                style: TextStyle(fontSize: 12, color: theme.textSecondary),
              ),
              const SizedBox(height: 2),
              Text(
                '${active.businessName} · ${active.rif}',
                style: TextStyle(fontSize: 12, color: theme.textSecondary),
              ),
              if (!active.actsOnOwnBehalf &&
                  (active.representativeName?.trim().isNotEmpty ?? false)) ...[
                const SizedBox(height: 2),
                Text(
                  'Representante: ${active.representativeName}'
                  '${(active.representativeTitle?.trim().isNotEmpty ?? false) ? ' (${active.representativeTitle})' : ''}',
                  style: TextStyle(fontSize: 12, color: theme.textSecondary),
                ),
              ],
              // Versión interna: no se destaca al usuario final del panel.
              Semantics(
                label: 'Plantilla ${active.templateVersion}',
                child: const SizedBox.shrink(),
              ),
              const SizedBox(height: 10),
              if (_pdfMissing)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Documento no disponible',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: theme.warningFg,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Se conserva la evidencia de aceptación. '
                      'La copia en almacenamiento no se pudo abrir.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: theme.textSecondary,
                      ),
                    ),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Reintentar'),
                    ),
                  ],
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => _open(active),
                      icon: LucideIcon(
                        LucideGlyph.fileText,
                        size: 16,
                        color: theme.brand,
                      ),
                      label: const Text('Ver contrato'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _download(active),
                      icon: LucideIcon(
                        LucideGlyph.download,
                        size: 16,
                        color: theme.brand,
                      ),
                      label: const Text('Descargar PDF'),
                    ),
                  ],
                ),
              if (_superseded.isNotEmpty) ...[
                const SizedBox(height: 8),
                Divider(height: 1, color: theme.borderSubtle),
                Theme(
                  data: Theme.of(context).copyWith(
                    dividerColor: theme.borderSubtle.withOpacity(0),
                  ),
                  child: ExpansionTile(
                    initiallyExpanded: _historyExpanded,
                    onExpansionChanged: (v) =>
                        setState(() => _historyExpanded = v),
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: EdgeInsets.zero,
                    title: Text(
                      'Historial (${_superseded.length})',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                    children: [
                      for (final row in _superseded)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                formatEsShortDateTime(row.acceptedAt.toLocal()),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: theme.textPrimary,
                                ),
                              ),
                              Text(
                                '${row.businessName} · ${row.rif}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: theme.textSecondary,
                                ),
                              ),
                              TextButton(
                                onPressed: () => _open(row),
                                child: const Text('Ver copia histórica'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.theme, required this.pdfMissing});

  final B2BThemeExtension theme;
  final bool pdfMissing;

  @override
  Widget build(BuildContext context) {
    final ok = !pdfMissing;
    final bg = ok ? theme.successBg : theme.warningBg;
    final fg = ok ? theme.successFg : theme.warningFg;
    return Align(
      alignment: Alignment.centerLeft,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(
            ok ? 'Aceptado' : 'Aceptado · archivo pendiente',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}
