import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'pago_metodo.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/profile/profile_section_helpers.dart';

/// Importador: métodos aceptados + datos de cuenta para que el aliado transfiera.
class ImporterAcceptedPagoMetodosSection extends StatefulWidget {
  const ImporterAcceptedPagoMetodosSection({
    super.key,
    required this.profile,
    this.onSaved,
    this.commercialMobile = false,
  });

  final ProfileModel profile;
  final VoidCallback? onSaved;
  final bool commercialMobile;

  @override
  State<ImporterAcceptedPagoMetodosSection> createState() =>
      _ImporterAcceptedPagoMetodosSectionState();
}

class _ImporterAcceptedPagoMetodosSectionState
    extends State<ImporterAcceptedPagoMetodosSection> {
  late Set<String> _selected;
  late Map<String, TextEditingController> _instruccionesControllers;
  late bool _pagoSoloDivisas;
  bool _saving = false;
  bool _dirty = false;
  bool _soloDivisasDirty = false;

  @override
  void initState() {
    super.initState();
    _pagoSoloDivisas = widget.profile.pagoSoloDivisas;
    _selected = _initialSelection(widget.profile);
    _instruccionesControllers = _buildControllers(widget.profile);
  }

  @override
  void didUpdateWidget(covariant ImporterAcceptedPagoMetodosSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.id != widget.profile.id ||
        oldWidget.profile.acceptedPagoMetodos !=
            widget.profile.acceptedPagoMetodos ||
        oldWidget.profile.pagoMetodoInstrucciones !=
            widget.profile.pagoMetodoInstrucciones ||
        oldWidget.profile.pagoSoloDivisas != widget.profile.pagoSoloDivisas) {
      _disposeControllers();
      _pagoSoloDivisas = widget.profile.pagoSoloDivisas;
      _selected = _initialSelection(widget.profile);
      _instruccionesControllers = _buildControllers(widget.profile);
      _dirty = false;
      _soloDivisasDirty = false;
    }
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  void _disposeControllers() {
    for (final c in _instruccionesControllers.values) {
      c.dispose();
    }
  }

  Set<String> _initialSelection(ProfileModel profile) {
    // Sin config guardada: ninguno marcado (los métodos son opcionales).
    final saved = profile.acceptedPagoMetodos;
    if (saved == null || saved.every((m) => m.trim().isEmpty)) {
      return <String>{};
    }
    return PagoMetodo.filterByImporterAccepted(
      saved,
      pagoSoloDivisas: profile.pagoSoloDivisas,
    ).toSet();
  }

  Map<String, TextEditingController> _buildControllers(ProfileModel profile) {
    final map = <String, TextEditingController>{};
    for (final code in PagoMetodo.valuesMotoconecta) {
      map[code] = TextEditingController(
        text: profile.pagoMetodoInstrucciones[code] ?? '',
      );
    }
    return map;
  }

  Map<String, String> _instruccionesToSave() {
    final out = <String, String>{};
    for (final code in _selected) {
      final text = _instruccionesControllers[code]?.text.trim() ?? '';
      if (text.isNotEmpty) {
        out[code] = text;
      }
    }
    return out;
  }

  List<String> get _visibleMetodos {
    if (_pagoSoloDivisas) {
      return PagoMetodo.valuesMotoconecta
          .where((m) => !PagoMetodo.isBolivares(m))
          .toList();
    }
    return PagoMetodo.valuesMotoconecta;
  }

  Future<void> _onSoloDivisasChanged(bool? value) async {
    if (value == null || _saving) return;
    if (value == _pagoSoloDivisas) return;

    if (value) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Solo pagos en divisas (USD)'),
          content: const Text(
            'Las tiendas minoristas ya no podrán pagar en bolívares (Pago Móvil ni transferencia en Bs).\n\n'
            'Los métodos de pago en divisas siguen siendo opcionales.\n\n¿Continuar?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Activar'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    setState(() {
      _pagoSoloDivisas = value;
      _soloDivisasDirty = true;
      if (value) {
        _selected.removeWhere(PagoMetodo.isBolivares);
      }
      _dirty = _dirty || value;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      if (_soloDivisasDirty) {
        await SupabaseService.importadorSetPagoSoloDivisas(_pagoSoloDivisas);
      }
      await SupabaseService.importadorSetAcceptedPagoMetodos(
        _selected.toList(),
      );
      await SupabaseService.importadorSetPagoMetodoInstrucciones(
        _instruccionesToSave(),
      );
      if (!mounted) return;
      setState(() {
        _dirty = false;
        _soloDivisasDirty = false;
      });
      widget.onSaved?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _pagoSoloDivisas
                ? 'Pagos solo en USD activados. Métodos y cuentas actualizados.'
                : 'Métodos y datos de pago actualizados.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  String _pagoSectionSubtitle() {
    final n = _selected.length;
    if (n == 0) return 'Ningún método activo';
    if (n == 1) return '1 método activo';
    return '$n métodos activos';
  }

  @override
  Widget build(BuildContext context) {
    final showSave = _dirty || _soloDivisasDirty;
    final mobile = widget.commercialMobile;
    final theme = B2BThemeExtension.of(context);

    return ProfileCollapsibleSection(
      title: 'Métodos de pago y cuentas',
      subtitle: _pagoSectionSubtitle(),
      leading: mobile
          ? _PaymentMethodIcon(icon: LucideGlyph.creditCard, theme: theme)
          : null,
      initiallyExpanded: false,
      infoMessage:
          'Opcional: active los métodos que acepta y, si quiere, los datos de cada cuenta. '
          'Puede publicar precios REF y USD sin configurar pagos. '
          'La tienda minorista verá estos datos al pagar el pedido.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: mobile ? theme.surfaceSubtle : Colors.white,
            borderRadius: AppDecorations.radius12,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: AppDecorations.radius12,
                border: Border.all(
                  color: mobile
                      ? theme.borderSubtle
                      : _pagoSoloDivisas
                          ? Colors.green.shade400
                          : AppColors.borderSubtle,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: SwitchListTile(
                        value: _pagoSoloDivisas,
                        onChanged: _saving ? null : _onSoloDivisasChanged,
                        contentPadding: EdgeInsets.zero,
                        subtitle: mobile
                            ? const Text(
                                'Limita las opciones de pago de la tienda a divisas.',
                                style: TextStyle(fontSize: 12),
                              )
                            : null,
                        title: const Text(
                          'Solo pagos en divisas (USD)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const ProfileInfoIcon(
                      title: 'Solo pagos en divisas',
                      message:
                          'Si lo activa, las tiendas minoristas solo podrán pagar en Zelle, USDT o efectivo. '
                          'Se ocultan Pago Móvil y transferencia en Bs.',
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          ..._visibleMetodos.map(
            (code) => _ImporterPagoMetodoTile(
              key: ValueKey(code),
              code: code,
              commercialMobile: mobile,
              checked: _selected.contains(code),
              saving: _saving,
              controller: _instruccionesControllers[code]!,
              showUsdDiscountInfo:
                  !_pagoSoloDivisas && PagoMetodo.qualifiesForUsdDiscount(code),
              onCheckedChanged: (v) {
                setState(() {
                  if (v) {
                    _selected.add(code);
                  } else {
                    _selected.remove(code);
                  }
                  _dirty = true;
                });
              },
              onInstructionsChanged: _markDirty,
            ),
          ),
          if (showSave) ...[
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Guardar métodos y cuentas'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ImporterPagoMetodoTile extends StatefulWidget {
  const _ImporterPagoMetodoTile({
    super.key,
    required this.code,
    required this.commercialMobile,
    required this.checked,
    required this.saving,
    required this.controller,
    required this.showUsdDiscountInfo,
    required this.onCheckedChanged,
    required this.onInstructionsChanged,
  });

  final String code;
  final bool commercialMobile;
  final bool checked;
  final bool saving;
  final TextEditingController controller;
  final bool showUsdDiscountInfo;
  final ValueChanged<bool> onCheckedChanged;
  final VoidCallback onInstructionsChanged;

  @override
  State<_ImporterPagoMetodoTile> createState() =>
      _ImporterPagoMetodoTileState();
}

class _ImporterPagoMetodoTileState extends State<_ImporterPagoMetodoTile> {
  bool _detailsOpen = false;

  @override
  void didUpdateWidget(covariant _ImporterPagoMetodoTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.checked && widget.checked) {
      _detailsOpen = true;
    }
    if (!widget.checked) {
      _detailsOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasData = widget.controller.text.trim().isNotEmpty;
    final mobile = widget.commercialMobile;
    final theme = B2BThemeExtension.of(context);
    final detailsLabel =
        _detailsOpen ? 'Ocultar datos de cuenta' : 'Ver datos de cuenta';
    final toggleDetails = widget.saving
        ? null
        : () => setState(() => _detailsOpen = !_detailsOpen);
    final methodIcon = switch (widget.code) {
      PagoMetodo.pagoMovil => LucideGlyph.smartphone,
      PagoMetodo.transferencia => LucideGlyph.landmark,
      _ => LucideGlyph.badgeDollarSign,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: mobile ? theme.surfaceCard : Colors.white,
        borderRadius: AppDecorations.radius12,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: AppDecorations.radius12,
            border: Border.all(
              color: mobile
                  ? theme.borderSubtle
                  : widget.checked
                      ? AppColors.brandBlue.withOpacity(0.35)
                      : AppColors.borderSubtle,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CheckboxListTile(
                value: widget.checked,
                onChanged: widget.saving
                    ? null
                    : (v) => widget.onCheckedChanged(v == true),
                dense: true,
                contentPadding: EdgeInsets.fromLTRB(mobile ? 8 : 4, 0, 8, 0),
                controlAffinity: mobile
                    ? ListTileControlAffinity.trailing
                    : ListTileControlAffinity.leading,
                subtitle: mobile
                    ? Text(
                        PagoMetodo.isBolivares(widget.code)
                            ? 'Bolívares'
                            : 'Divisas',
                        style:
                            TextStyle(fontSize: 12, color: theme.textSecondary),
                      )
                    : null,
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        PagoMetodo.labelEs(widget.code),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (widget.showUsdDiscountInfo)
                      const ProfileInfoIcon(
                        title: 'Descuento en catálogo',
                        message:
                            'Este método puede aplicar al descuento por pago en divisas o efectivo en su catálogo.',
                        iconSize: 16,
                      ),
                  ],
                ),
                secondary: mobile
                    ? _PaymentMethodIcon(icon: methodIcon, theme: theme)
                    : widget.checked
                        ? IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: detailsLabel,
                            onPressed: toggleDetails,
                            icon: MaterialLucideIcon(
                              _detailsOpen
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              color: AppColors.textSecondary,
                            ),
                          )
                        : null,
              ),
              if (mobile && widget.checked)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: toggleDetails,
                    icon: LucideIcon(
                      _detailsOpen
                          ? LucideGlyph.chevronDown
                          : LucideGlyph.chevronRight,
                      size: 16,
                    ),
                    label: Text(!_detailsOpen && hasData
                        ? 'Editar datos de cuenta'
                        : detailsLabel),
                  ),
                ),
              if (!mobile && widget.checked && !_detailsOpen && hasData)
                Padding(
                  padding: const EdgeInsets.fromLTRB(48, 0, 12, 8),
                  child: Text(
                    'Datos registrados · toque ⌄ para editar',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              if (widget.checked && _detailsOpen)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: TextFormField(
                    controller: widget.controller,
                    enabled: !widget.saving,
                    maxLines: 4,
                    minLines: 3,
                    maxLength: 2000,
                    onChanged: (_) => widget.onInstructionsChanged(),
                    decoration: InputDecoration(
                      labelText: 'Datos para transferencia',
                      alignLabelWithHint: true,
                      hintText: PagoMetodo.instructionHintEs(widget.code),
                      hintMaxLines: 6,
                      border: const OutlineInputBorder(),
                      isDense: true,
                      counterText: '',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaymentMethodIcon extends StatelessWidget {
  const _PaymentMethodIcon({required this.icon, required this.theme});

  final LucideGlyph icon;
  final B2BThemeExtension theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: theme.brandContainer,
        borderRadius: BorderRadius.circular(9),
      ),
      child: LucideIcon(icon, size: 18, color: theme.brand),
    );
  }
}
