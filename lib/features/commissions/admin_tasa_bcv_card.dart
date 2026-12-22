import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/bcv_base_price.dart';
import 'package:motolink_pro_app/core/utils/ves_amount_format.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/unified_action_dialog.dart';
import 'package:motolink_pro_app/features/commissions/bcv_reference_rate_service.dart';
import 'package:motolink_pro_app/features/commissions/commissions_service.dart';

/// Estado operativo de la tasa BCV global mostrada en [AdminTasaBcvCard].
enum TasaBcvCardStatus {
  vigente,
  desactualizada,
  sincronizacionFallida,
  sinTasa,
}

/// Valida texto ingresado manualmente para la tasa BCV.
/// Retorna el valor numérico válido o un mensaje de error en español.
({double? value, String? error}) validateManualTasaBcvInput(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return (value: null, error: 'Indique una tasa BCV.');
  }
  final parsed = parseVesOrEnDecimal(trimmed);
  if (parsed == null || !parsed.isFinite) {
    return (
      value: null,
      error: 'Formato inválido. Use solo números (ej. 54,2500 o 54.25).',
    );
  }
  if (parsed < CommissionsService.minValidTasaBcv) {
    return (value: null, error: 'La tasa debe ser mayor a 0.');
  }
  if (parsed > CommissionsService.maxValidTasaBcv) {
    return (
      value: null,
      error: 'La tasa excede el rango permitido (máximo 10.000.000 VES/REF).',
    );
  }
  return (value: parsed, error: null);
}

/// Etiqueta legible para la fuente o método de actualización de la tasa BCV.
String formatTasaBcvSourceLabel(String? source) {
  switch (source?.trim().toLowerCase()) {
    case 'sync_bcv':
      return 'Sincronización oficial (BCV / bcv.today)';
    case 'cron_bcv':
      return 'Sincronización automática (BCV)';
    case 'manual':
      return 'Actualización manual (Admin)';
    default:
      return 'Registro de plataforma';
  }
}

/// Tarjeta compacta de gestión de la tasa BCV global en el panel de Admin.
class AdminTasaBcvCard extends StatefulWidget {
  const AdminTasaBcvCard({
    super.key,
    required this.canEdit,
    this.onRateChanged,
    this.loadRecord,
    this.syncFromOfficial,
    this.saveManualRate,
    this.nowProvider,
  });

  /// Sincronizar o fijar la tasa global. Sin permiso la tarjeta es de solo lectura.
  final bool canEdit;
  final ValueChanged<double?>? onRateChanged;

  /// Dependencias inyectables (por defecto usan [SupabaseService]).
  final Future<GlobalTasaBcvRecord?> Function()? loadRecord;
  final Future<double?> Function()? syncFromOfficial;
  final Future<void> Function(double tasa)? saveManualRate;
  final DateTime Function()? nowProvider;

  @override
  State<AdminTasaBcvCard> createState() => _AdminTasaBcvCardState();
}

class _AdminTasaBcvCardState extends State<AdminTasaBcvCard> {
  bool _loading = true;
  bool _busy = false;
  bool _syncing = false;
  bool _syncFailed = false;
  String? _error;
  double? _rate;
  DateTime? _updatedAt;
  String? _effectiveDate;
  String? _source;

  DateTime _nowUtc() => (widget.nowProvider?.call() ?? DateTime.now()).toUtc();

  bool get _hasValidRate => _rate != null && _rate! > 0;

  TasaBcvCardStatus get _status {
    if (_syncFailed) return TasaBcvCardStatus.sincronizacionFallida;
    if (!_hasValidRate) return TasaBcvCardStatus.sinTasa;
    if (SupabaseService.globalTasaBcvNeedsDailySync(
      _updatedAt,
      utcNow: _nowUtc(),
    )) {
      return TasaBcvCardStatus.desactualizada;
    }
    return TasaBcvCardStatus.vigente;
  }

  Future<GlobalTasaBcvRecord?> _fetchRecord() {
    final loader = widget.loadRecord;
    if (loader != null) return loader();
    return SupabaseService.fetchGlobalTasaBcvRecord();
  }

  Future<double?> _runSync() {
    final syncer = widget.syncFromOfficial;
    if (syncer != null) return syncer();
    return SupabaseService.syncGlobalTasaBcvFromReference();
  }

  Future<void> _runSaveManual(double value) {
    final saver = widget.saveManualRate;
    if (saver != null) return saver(value);
    return SupabaseService.adminSetTasaBcv(value, source: 'manual');
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rec = await _fetchRecord();
      if (!mounted) return;
      setState(() {
        _rate = rec != null && rec.tasa > 0 ? rec.tasa : null;
        _updatedAt = rec != null && rec.tasa > 0 ? rec.updatedAt : null;
        _effectiveDate = rec != null && rec.tasa > 0 ? rec.effectiveDate : null;
        _source = rec != null && rec.tasa > 0 ? rec.source : null;
        _syncFailed = false;
        _loading = false;
      });
      widget.onRateChanged?.call(_rate);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo consultar la tasa BCV guardada: $e';
        _loading = false;
      });
    }
  }

  Future<void> _refreshFromBcv() async {
    if (!widget.canEdit || _busy) return;
    setState(() {
      _busy = true;
      _syncing = true;
      _error = null;
    });
    try {
      final synced = await _runSync();
      if (!mounted) return;
      if (synced == null || !synced.isFinite || synced <= 0) {
        setState(() {
          _syncFailed = true;
          _error = _hasValidRate
              ? 'No se pudo consultar la fuente oficial del BCV. Se conserva la tasa anterior (${formatTasaBcvDisplay(_rate!, fractionDigits: 4)} VES/REF).'
              : 'No se pudo consultar la fuente oficial del BCV. Intente nuevamente o ingrese la tasa manualmente.';
        });
        return;
      }

      if (widget.loadRecord == null) {
        BcvBasePrice.invalidate();
        await BcvBasePrice.refresh(force: true);
      }
      final rec = await _fetchRecord();
      if (!mounted) return;
      setState(() {
        _rate = rec?.tasa ?? synced;
        _updatedAt = rec?.updatedAt ?? _nowUtc();
        _effectiveDate = rec?.effectiveDate;
        _source = rec?.source ?? 'sync_bcv';
        _syncFailed = false;
        _error = null;
      });
      widget.onRateChanged?.call(_rate);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Tasa BCV sincronizada: ${formatTasaBcvDisplay(_rate!, fractionDigits: 4)} VES/REF.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncFailed = true;
        _error = _hasValidRate
            ? 'Error al sincronizar con BCV ($e). Se conserva la tasa anterior (${formatTasaBcvDisplay(_rate!, fractionDigits: 4)} VES/REF).'
            : 'Error al sincronizar con BCV: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _syncing = false;
        });
      }
    }
  }

  Future<void> _openManualDialog() async {
    if (!widget.canEdit || _busy) return;
    final initial =
        _hasValidRate ? formatVesAmount(_rate!, fractionDigits: 4) : '';
    final candidate = await UnifiedActionDialog.show<double>(
      context: context,
      builder: (ctx) => _ManualTasaBcvDialog(initialText: initial),
    );
    if (candidate == null || !mounted) return;

    final confirmed = await UnifiedActionDialog.show<bool>(
      context: context,
      builder: (ctx) => _ConfirmManualTasaDialog(
        previousRate: _hasValidRate ? _rate : null,
        nextRate: candidate,
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _syncing = false;
      _error = null;
    });
    try {
      await _runSaveManual(candidate);
      if (widget.loadRecord == null) {
        BcvBasePrice.invalidate();
        await BcvBasePrice.refresh(force: true);
      }
      final rec = await _fetchRecord();
      if (!mounted) return;
      setState(() {
        _rate = rec?.tasa ?? candidate;
        _updatedAt = rec?.updatedAt ?? _nowUtc();
        _effectiveDate = rec?.effectiveDate;
        _source = rec?.source ?? 'manual';
        _syncFailed = false;
        _error = null;
      });
      widget.onRateChanged?.call(_rate);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Tasa BCV actualizada manualmente a ${formatTasaBcvDisplay(_rate!, fractionDigits: 4)} VES/REF.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo guardar la tasa manual: $e';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo guardar la tasa manual: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openBcvOfficial() async {
    final ok = await launchUrl(
      Uri.parse(BcvReferenceRateService.bcvOfficialUrl),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo abrir el sitio oficial del BCV.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    final status = _status;

    final (statusLabel, statusBg, statusFg, statusGlyph) = switch (status) {
      TasaBcvCardStatus.vigente => (
          'Vigente',
          theme.successBg,
          theme.successFg,
          LucideGlyph.circleCheck,
        ),
      TasaBcvCardStatus.desactualizada => (
          'Desactualizada',
          theme.warningBg,
          theme.warningFg,
          LucideGlyph.clock,
        ),
      TasaBcvCardStatus.sincronizacionFallida => (
          'Sincronización fallida',
          errorColor.withOpacity(0.12),
          errorColor,
          LucideGlyph.triangleAlert,
        ),
      TasaBcvCardStatus.sinTasa => (
          'Sin tasa disponible',
          errorColor.withOpacity(0.12),
          errorColor,
          LucideGlyph.circleAlert,
        ),
    };

    final fechaValor = BcvReferenceRateService.formatFechaValorEs(_effectiveDate);

    return Material(
      color: theme.surfaceCard,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: _loading
            ? SizedBox(
                height: 72,
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.brand,
                    ),
                  ),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: theme.brandContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: LucideIcon(
                          LucideGlyph.badgeDollarSign,
                          size: 18,
                          color: theme.brand,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Tasa BCV global',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: theme.textSecondary,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusBg,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      LucideIcon(
                                        statusGlyph,
                                        size: 12,
                                        color: statusFg,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        statusLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: statusFg,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _hasValidRate
                                  ? '${formatTasaBcvDisplay(_rate!, fractionDigits: 4)} VES / REF'
                                  : 'Sin tasa disponible',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: _hasValidRate
                                    ? theme.textPrimary
                                    : errorColor,
                                height: 1.15,
                              ),
                            ),
                            if (_hasValidRate) ...[
                              const SizedBox(height: 2),
                              Text(
                                '1 USD / REF = ${formatBsLabel(_rate!, fractionDigits: 4)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: theme.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _MetaRow(
                          label: 'Actualización',
                          value: _updatedAt != null
                              ? formatEsShortDateTime(_updatedAt)
                              : 'Sin registro',
                        ),
                        if (fechaValor != null) ...[
                          const SizedBox(height: 4),
                          _MetaRow(
                            label: 'Fecha valor BCV',
                            value: fechaValor,
                          ),
                        ],
                        const SizedBox(height: 4),
                        _MetaRow(
                          label: 'Fuente',
                          value: _hasValidRate
                              ? formatTasaBcvSourceLabel(_source)
                              : '—',
                        ),
                      ],
                    ),
                  ),
                  if (status == TasaBcvCardStatus.sinTasa && _error == null) ...[
                    const SizedBox(height: 10),
                    _StatusNotice(
                      message:
                          'No hay una tasa BCV configurada. Las conversiones y el checkout en bolívares permanecen bloqueados hasta registrar una tasa válida.',
                      background: errorColor.withOpacity(0.10),
                      foreground: errorColor,
                      glyph: LucideGlyph.circleAlert,
                    ),
                  ] else if (status == TasaBcvCardStatus.desactualizada &&
                      _error == null) ...[
                    const SizedBox(height: 10),
                    _StatusNotice(
                      message:
                          'La tasa guardada corresponde a un día anterior. Sincronice con BCV o actualícela manualmente.',
                      background: theme.warningBg,
                      foreground: theme.warningFg,
                      glyph: LucideGlyph.clock,
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    _StatusNotice(
                      message: _error!,
                      background: errorColor.withOpacity(0.10),
                      foreground: errorColor,
                      glyph: LucideGlyph.triangleAlert,
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (widget.canEdit)
                        FilledButton.icon(
                          onPressed: _busy ? null : _refreshFromBcv,
                          icon: _busy && _syncing
                              ? SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: theme.surfaceCard,
                                  ),
                                )
                              : LucideIcon(
                                  LucideGlyph.refreshCw,
                                  size: 14,
                                  color: theme.surfaceCard,
                                ),
                          label: Text(
                            _busy && _syncing
                                ? 'Sincronizando…'
                                : (_syncFailed
                                    ? 'Reintentar sincronización'
                                    : 'Sincronizar con BCV'),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: theme.brand,
                            foregroundColor: theme.surfaceCard,
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      if (widget.canEdit)
                        _OutlineAction(
                          label: _busy && !_syncing
                              ? 'Guardando…'
                              : 'Actualizar manualmente',
                          glyph: LucideGlyph.pencil,
                          onPressed: _busy ? null : _openManualDialog,
                        ),
                      _OutlineAction(
                        label: 'BCV oficial',
                        glyph: LucideGlyph.externalLink,
                        onPressed: _openBcvOfficial,
                      ),
                    ],
                  ),
                  if (!widget.canEdit) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Solo lectura: únicamente un administrador autorizado puede actualizar la tasa BCV global.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: theme.textSecondary,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusNotice extends StatelessWidget {
  const _StatusNotice({
    required this.message,
    required this.background,
    required this.foreground,
    required this.glyph,
  });

  final String message;
  final Color background;
  final Color foreground;
  final LucideGlyph glyph;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: LucideIcon(glyph, size: 14, color: foreground),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OutlineAction extends StatelessWidget {
  const _OutlineAction({
    required this.label,
    required this.glyph,
    this.onPressed,
  });

  final String label;
  final LucideGlyph glyph;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: LucideIcon(glyph, size: 14, color: theme.brand),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: theme.brand,
        ),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: theme.brand,
        side: BorderSide(color: theme.borderStrong),
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

class _ManualTasaBcvDialog extends StatefulWidget {
  const _ManualTasaBcvDialog({required this.initialText});

  final String initialText;

  @override
  State<_ManualTasaBcvDialog> createState() => _ManualTasaBcvDialogState();
}

class _ManualTasaBcvDialogState extends State<_ManualTasaBcvDialog> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final result = validateManualTasaBcvInput(_ctrl.text);
    if (result.error != null || result.value == null) {
      setState(() => _error = result.error ?? 'Indique una tasa válida.');
      return;
    }
    Navigator.of(context).pop(result.value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return UnifiedActionDialog(
      title: 'Actualizar tasa BCV manualmente',
      subtitle:
          'Ingrese la tasa vigente en VES por 1 USD / REF. Se pedirá confirmación antes de guardar.',
      glyph: LucideGlyph.pencil,
      tone: UnifiedActionTone.info,
      primaryLabel: 'Continuar',
      onPrimary: _submit,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            style: TextStyle(color: theme.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              labelText: 'VES por 1 REF',
              hintText: 'Ej. 54,2500',
              filled: true,
              fillColor: theme.inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: theme.borderSubtle),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: theme.borderSubtle),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: theme.brand, width: 1.4),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConfirmManualTasaDialog extends StatelessWidget {
  const _ConfirmManualTasaDialog({
    required this.previousRate,
    required this.nextRate,
  });

  final double? previousRate;
  final double nextRate;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final prevLabel = previousRate != null && previousRate! > 0
        ? '${formatTasaBcvDisplay(previousRate!, fractionDigits: 4)} VES/REF'
        : 'Sin tasa previa';
    final nextLabel =
        '${formatTasaBcvDisplay(nextRate, fractionDigits: 4)} VES/REF';

    return UnifiedActionDialog(
      title: 'Confirmar cambio de tasa BCV',
      subtitle: 'Verifique el valor antes de aplicarlo a la plataforma.',
      glyph: LucideGlyph.triangleAlert,
      tone: UnifiedActionTone.warning,
      primaryLabel: 'Confirmar y guardar',
      onPrimary: () => Navigator.of(context).pop(true),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tasa anterior: $prevLabel',
                  style: TextStyle(fontSize: 12.5, color: theme.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  'Nueva tasa: $nextLabel',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Esta tasa se usará para nuevas conversiones y pedidos en bolívares. '
            'Los pedidos ya confirmados conservan su tasa congelada.',
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
