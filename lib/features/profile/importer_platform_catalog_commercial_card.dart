import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/profile/profile_service.dart';

/// % de publicación global para importadores con permisos Admin de catálogo plataforma.
/// La condición de envío vive solo en Envíos y retiro → Política de envío.
class ImporterPlatformCatalogCommercialCard extends StatefulWidget {
  const ImporterPlatformCatalogCommercialCard({
    super.key,
    required this.profile,
    this.onChanged,
    this.wrapInMobileCard = false,
  });

  final ProfileModel profile;
  final VoidCallback? onChanged;

  /// Envuelve en la misma tarjeta móvil que el resto de configuración comercial.
  final bool wrapInMobileCard;

  @override
  State<ImporterPlatformCatalogCommercialCard> createState() =>
      _ImporterPlatformCatalogCommercialCardState();
}

class _ImporterPlatformCatalogCommercialCardState
    extends State<ImporterPlatformCatalogCommercialCard> {
  static const _exampleBaseUsd = 100.0;

  final _form = GlobalKey<FormState>();
  late final TextEditingController _pct;
  late double _savedPct;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _savedPct = widget.profile.platformCatalogMarkupPct.clamp(0, 500);
    _pct = TextEditingController(text: _formatPct(_savedPct));
  }

  @override
  void didUpdateWidget(covariant ImporterPlatformCatalogCommercialCard old) {
    super.didUpdateWidget(old);
    if (old.profile.platformCatalogMarkupPct !=
        widget.profile.platformCatalogMarkupPct) {
      _savedPct = widget.profile.platformCatalogMarkupPct.clamp(0, 500);
      _pct.text = _formatPct(_savedPct);
    }
  }

  @override
  void dispose() {
    _pct.dispose();
    super.dispose();
  }

  String _formatPct(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(2);
  }

  double? get _pctValue {
    final raw = _pct.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return 0;
    return double.tryParse(raw);
  }

  double get _previewResult {
    final pct = (_pctValue ?? 0).clamp(0, 500);
    return ((_exampleBaseUsd * (1 + pct / 100)) * 100).round() / 100;
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final pct = _pctValue;
    if (pct == null) return;
    setState(() => _saving = true);
    try {
      await ProfileService.updateMyPlatformCatalogCommercial(markupPct: pct);
      if (!mounted) return;
      _savedPct = pct.clamp(0, 500);
      _pct.text = _formatPct(_savedPct);
      widget.onChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Porcentaje de publicación guardado.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(SupabaseService.profileSaveErrorMessage(error)),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _cancel() {
    setState(() => _pct.text = _formatPct(_savedPct));
    _form.currentState?.reset();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.profile.hasPlatformCatalogPermissions) {
      return const SizedBox.shrink();
    }

    final theme = B2BThemeExtension.of(context);
    final desktop =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    final body = Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Publicación B2B Conecta',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Aplica de forma global a tus productos bajo los permisos '
            'habilitados desde Administración. La condición de envío se '
            'configura en Envíos y retiro.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _pct,
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
            ],
            decoration: InputDecoration(
              labelText: 'Porcentaje de publicación (%)',
              helperText: '0–500. Se suma al precio base publicado a tiendas.',
              filled: true,
              fillColor: theme.inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: theme.borderSubtle),
              ),
            ),
            onChanged: (_) => setState(() {}),
            validator: (_) {
              final v = _pctValue;
              if (v == null || !v.isFinite || v < 0 || v > 500) {
                return 'Indique un porcentaje entre 0 y 500.';
              }
              return null;
            },
          ),
          const SizedBox(height: 10),
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.successBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.successFg.withOpacity(0.28)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Vista previa',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: theme.successFg,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Base de ejemplo '
                    '${_exampleBaseUsd.toStringAsFixed(2)} USD → '
                    '${_previewResult.toStringAsFixed(2)} USD'
                    '${(_pctValue ?? 0) > 0 ? ' (+${_formatPct((_pctValue ?? 0).clamp(0, 500))}%)' : ''}',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                      color: theme.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (desktop)
            Row(
              children: [
                OutlinedButton(
                  onPressed: _saving ? null : _cancel,
                  child: const Text('Cancelar'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const LucideIcon(LucideGlyph.check, size: 16),
                  label: Text(_saving ? 'Guardando…' : 'Guardar publicación'),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : _cancel,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.brand,
                      side: BorderSide(color: theme.brand.withOpacity(.45)),
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('Cancelar', textAlign: TextAlign.center),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const LucideIcon(LucideGlyph.check, size: 16),
                    label: Text(
                      _saving ? 'Guardando…' : 'Guardar',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );

    if (!widget.wrapInMobileCard) return body;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: body,
    );
  }
}
