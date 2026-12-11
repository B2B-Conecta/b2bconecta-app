import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/cart/min_order_currency.dart';
import 'package:motolink_pro_app/features/payments/importer_accepted_pago_metodos_section.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'importer_platform_catalog_commercial_card.dart';
import 'profile_model.dart';
import 'profile_service.dart';

class ImporterCommercialSettings extends StatefulWidget {
  const ImporterCommercialSettings(
      {super.key, required this.profile, this.onChanged, this.mobileLayout = false});
  final ProfileModel profile;
  final VoidCallback? onChanged;
  final bool mobileLayout;

  /// Diálogo de escritorio con la sección de monto mínimo.
  static Future<void> openDesktop(
    BuildContext context, {
    required ProfileModel profile,
    VoidCallback? onChanged,
  }) {
    final theme = B2BThemeExtension.of(context);
    return showDialog<void>(
      context: context,
      barrierColor: theme.textPrimary.withOpacity(0.45),
      builder: (ctx) => Dialog(
        backgroundColor: theme.dialogSurface,
        surfaceTintColor: theme.dialogSurface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: theme.borderSubtle),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Configuración comercial',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: theme.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.pop(ctx),
                      icon: MaterialLucideIcon(Icons.close, color: theme.textSecondary),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  child: ImporterCommercialSettings(
                    profile: profile,
                    onChanged: onChanged,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  State<ImporterCommercialSettings> createState() =>
      _ImporterCommercialSettingsState();
}

class _ImporterCommercialSettingsState
    extends State<ImporterCommercialSettings> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late MinOrderCurrency _currency;
  late double _savedAmount;
  late MinOrderCurrency _savedCurrency;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _savedAmount = widget.profile.minOrderAmountRef;
    _savedCurrency = MinOrderCurrency.parse(widget.profile.minOrderCurrency);
    _currency = _savedCurrency;
    _amount = TextEditingController(text: _savedAmount.toStringAsFixed(2));
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double? get _value =>
      double.tryParse(_amount.text.trim().replaceAll(',', '.'));

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ProfileService.updateMyMinimumOrder(
          amount: _value!, currency: _currency.dbValue);
      if (!mounted) return;
      _savedAmount = _value!;
      _savedCurrency = _currency;
      widget.onChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pedido mínimo guardado.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(SupabaseService.profileSaveErrorMessage(error))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _cancel() {
    setState(() {
      _amount.text = _savedAmount.toStringAsFixed(2);
      _currency = _savedCurrency;
    });
    _form.currentState?.reset();
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final desktop = !widget.mobileLayout &&
        MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (desktop)
        _ImporterMinUsdSection(
          profile: widget.profile,
          onChanged: widget.onChanged,
        )
      else
        _MobileCommercialCard(
          featured: true,
          child: Form(
              key: _form,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Pedido mínimo',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: theme.textPrimary,
                        )),
                    const SizedBox(height: 4),
                    Text('0 = sin mínimo.',
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.textSecondary,
                        )),
                    const SizedBox(height: 12),
                    SegmentedButton<MinOrderCurrency>(
                        style: ButtonStyle(
                          backgroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? theme.brandContainer
                                : theme.surfaceCard,
                          ),
                          foregroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? theme.brand
                                : theme.textPrimary,
                          ),
                          side: WidgetStatePropertyAll(
                            BorderSide(color: theme.borderStrong),
                          ),
                          shape: WidgetStatePropertyAll(
                            RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        segments: const [
                          ButtonSegment(
                              value: MinOrderCurrency.ref, label: Text('REF')),
                          ButtonSegment(
                              value: MinOrderCurrency.usd, label: Text('USD')),
                        ],
                        selected: {_currency},
                        onSelectionChanged: _saving
                            ? null
                            : (values) =>
                                setState(() => _currency = values.first)),
                    const SizedBox(height: 12),
                    TextFormField(
                        controller: _amount,
                        enabled: !_saving,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Monto mínimo en ${_currency.unitLabel}',
                          filled: true,
                          fillColor: theme.inputFill,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: theme.borderSubtle),
                          ),
                        ),
                        validator: (_) =>
                            _value == null || !_value!.isFinite || _value! < 0
                                ? 'Indique un monto válido, mayor o igual a 0.'
                                : null),
                    const SizedBox(height: 12),
                    _MobileCommercialActions(
                      onCancel: _saving ? null : _cancel,
                      onSave: _saving ? null : _save,
                      saveLabel: _saving ? 'Guardando…' : 'Guardar mínimo',
                    ),
                  ])),
        ),
      SizedBox(height: desktop ? 20 : 12),
      if (desktop)
        _ImporterMinUnitsSection(
          profile: widget.profile,
          onChanged: widget.onChanged,
        )
      else
        _MobileCommercialCard(
          child: _ImporterMinUnitsSection(
            profile: widget.profile,
            onChanged: widget.onChanged,
          ),
        ),
      if (widget.profile.hasPlatformCatalogPermissions) ...[
        SizedBox(height: desktop ? 16 : 12),
        ImporterPlatformCatalogCommercialCard(
          profile: widget.profile,
          onChanged: widget.onChanged,
          wrapInMobileCard: !desktop,
        ),
      ],
      SizedBox(height: desktop ? 16 : 12),
      ImporterAcceptedPagoMetodosSection(
        profile: widget.profile,
        onSaved: widget.onChanged,
        commercialMobile: !desktop,
      ),
    ]);
  }
}

class _MobileCommercialCard extends StatelessWidget {
  const _MobileCommercialCard({required this.child, this.featured = false});

  final Widget child;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color:
                featured ? theme.brand.withOpacity(.42) : theme.borderSubtle),
      ),
      child: child,
    );
  }
}

class _MobileCommercialActions extends StatelessWidget {
  const _MobileCommercialActions({
    required this.onCancel,
    required this.onSave,
    required this.saveLabel,
  });

  final VoidCallback? onCancel;
  final VoidCallback? onSave;
  final String saveLabel;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    const padding = EdgeInsets.symmetric(horizontal: 8, vertical: 10);
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: onCancel,
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.brand,
              side: BorderSide(color: theme.brand.withOpacity(.45)),
              minimumSize: const Size(0, 44),
              padding: padding,
              shape: shape,
            ),
            child: const Text('Cancelar', textAlign: TextAlign.center),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton.icon(
            onPressed: onSave,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: padding,
              shape: shape,
            ),
            icon: const LucideIcon(LucideGlyph.check, size: 16),
            label: Text(saveLabel, textAlign: TextAlign.center),
          ),
        ),
      ],
    );
  }
}

/// Monto mínimo en USD. Solo se pinta en el panel de escritorio.
class _ImporterMinUsdSection extends StatefulWidget {
  const _ImporterMinUsdSection({required this.profile, this.onChanged});

  final ProfileModel profile;
  final VoidCallback? onChanged;

  @override
  State<_ImporterMinUsdSection> createState() => _ImporterMinUsdSectionState();
}

class _ImporterMinUsdSectionState extends State<_ImporterMinUsdSection> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late String _savedText;
  bool _saving = false;

  bool get _hasOwnUsd =>
      widget.profile.minOrderAmountRef > 0 &&
      MinOrderCurrency.parse(widget.profile.minOrderCurrency) ==
          MinOrderCurrency.usd;

  @override
  void initState() {
    super.initState();
    _savedText =
        _hasOwnUsd ? widget.profile.minOrderAmountRef.toStringAsFixed(2) : '';
    _amount = TextEditingController(text: _savedText);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double? get _value {
    final raw = _amount.text.trim();
    if (raw.isEmpty) return 0;
    return double.tryParse(raw.replaceAll(',', '.'));
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final amount = _value;
    if (amount == null) return;
    setState(() => _saving = true);
    try {
      await ProfileService.updateMyMinimumOrder(
          amount: amount, currency: 'usd');
      if (!mounted) return;
      _savedText = amount <= 0 ? '' : amount.toStringAsFixed(2);
      widget.onChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(amount <= 0
            ? 'Sin monto propio: los pedidos no exigen un piso.'
            : 'Monto mínimo guardado.'),
      ));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(SupabaseService.profileSaveErrorMessage(error)),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _cancel() {
    setState(() => _amount.text = _savedText);
    _form.currentState?.reset();
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final own = _value != null && _value! > 0;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Monto mínimo en USD',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Si dejas el campo vacío, tus pedidos no tienen monto mínimo. '
            'El número que guardes se exige en el carrito web.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _amount,
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Monto mínimo en USD',
              helperText: own
                  ? 'Los pedidos por debajo de este monto no se confirman.'
                  : 'Vacío: no hay monto mínimo.',
              filled: true,
              fillColor: theme.inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: theme.borderSubtle),
              ),
            ),
            validator: (_) {
              final raw = _amount.text.trim();
              if (raw.isEmpty) return null;
              final n = double.tryParse(raw.replaceAll(',', '.'));
              if (n == null || !n.isFinite || n < 0) {
                return 'Indique un monto válido, mayor o igual a 0.';
              }
              return null;
            },
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: _saving ? null : _cancel,
                style: TextButton.styleFrom(
                  foregroundColor: theme.textSecondary,
                  minimumSize: const Size(0, 40),
                ),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                child: Text(_saving ? 'Guardando…' : 'Guardar mínimo'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Mínimo de unidades por pedido.
class _ImporterMinUnitsSection extends StatefulWidget {
  const _ImporterMinUnitsSection({required this.profile, this.onChanged});

  final ProfileModel profile;
  final VoidCallback? onChanged;

  @override
  State<_ImporterMinUnitsSection> createState() =>
      _ImporterMinUnitsSectionState();
}

class _ImporterMinUnitsSectionState extends State<_ImporterMinUnitsSection> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _units;
  int? _saved;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _saved = widget.profile.minOrderUnits;
    _units = TextEditingController(text: _saved?.toString() ?? '');
  }

  @override
  void didUpdateWidget(covariant _ImporterMinUnitsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.minOrderUnits != widget.profile.minOrderUnits &&
        !_saving) {
      _saved = widget.profile.minOrderUnits;
      _units.text = _saved?.toString() ?? '';
    }
  }

  @override
  void dispose() {
    _units.dispose();
    super.dispose();
  }

  int? get _value {
    final raw = _units.text.trim();
    if (raw.isEmpty) return null;
    return int.tryParse(raw);
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ProfileService.updateMyMinimumOrderUnits(_value);
      if (!mounted) return;
      _saved = _value;
      widget.onChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_value == null
            ? 'Sin unidades mínimas: los pedidos no exigen un piso.'
            : 'Mínimo de $_value unidades guardado.'),
      ));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(SupabaseService.profileSaveErrorMessage(error))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _cancel() {
    setState(() => _units.text = _saved?.toString() ?? '');
    _form.currentState?.reset();
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final own = _value != null && _value! >= 1;
    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Unidades mínimas por pedido',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Suma todas las unidades de tu catálogo en un mismo pedido, '
            'aunque sean de varios productos. Si no escribes un número, '
            'no hay mínimo de unidades.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _units,
            enabled: !_saving,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'Unidades mínimas',
              helperText: own
                  ? 'Este pedido debe sumar al menos ${_value!} unidades.'
                  : 'Vacío: no hay mínimo de unidades.',
              filled: true,
              fillColor: theme.inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: theme.borderSubtle),
              ),
            ),
            validator: (_) {
              final raw = _units.text.trim();
              if (raw.isEmpty) return null;
              final n = int.tryParse(raw);
              if (n == null || n < 1) return 'Indica un entero de 1 o más.';
              return null;
            },
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          if (mobile)
            _MobileCommercialActions(
              onCancel: _saving ? null : _cancel,
              onSave: _saving ? null : _save,
              saveLabel: _saving ? 'Guardando…' : 'Guardar unidades',
            )
          else
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: _saving ? null : _cancel,
                  style: TextButton.styleFrom(
                    foregroundColor: theme.textSecondary,
                    minimumSize: const Size(0, 40),
                  ),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  child: Text(_saving ? 'Guardando…' : 'Guardar unidades'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
