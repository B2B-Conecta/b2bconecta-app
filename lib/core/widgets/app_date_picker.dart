import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/ios_chrome.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

const _monthNames = <String>[
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

const _weekdayNames = <String>[
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

const _weekdayInitials = <String>['L', 'M', 'M', 'J', 'V', 'S', 'D'];

/// Calendario de filtros: español, semana desde el lunes y color de marca.
Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String helpText = 'Fecha',
}) {
  final first = _dateOnly(firstDate);
  final last = _dateOnly(lastDate);
  var initial = _dateOnly(initialDate);
  if (initial.isBefore(first)) initial = first;
  if (initial.isAfter(last)) initial = last;

  return _showGlassDateDialog<DateTime>(
    context: context,
    builder: (ctx) => _AppDatePickerDialog(
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: helpText,
    ),
  );
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

String formatAppFilterDate(DateTime d) {
  final local = d.toLocal();
  final dd = local.day.toString().padLeft(2, '0');
  final mm = local.month.toString().padLeft(2, '0');
  return '$dd/$mm/${local.year}';
}

/// Rango Desde / Hasta con el mismo calendario de los filtros de pedidos.
Future<({DateTime from, DateTime to})?> showAppDateRangeDialog({
  required BuildContext context,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? initialFrom,
  DateTime? initialTo,
}) {
  return _showGlassDateDialog<({DateTime from, DateTime to})>(
    context: context,
    builder: (ctx) => _AppDateRangeDialog(
      firstDate: _dateOnly(firstDate),
      lastDate: _dateOnly(lastDate),
      initialFrom: initialFrom == null ? null : _dateOnly(initialFrom),
      initialTo: initialTo == null ? null : _dateOnly(initialTo),
    ),
  );
}

Future<T?> _showGlassDateDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: true).context,
  );
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x61000000),
    pageBuilder: (context, _, __) =>
        themes.wrap(SafeArea(child: builder(context))),
    transitionDuration:
        reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
    transitionBuilder: (context, animation, _, child) {
      if (reduceMotion) return child;
      final progress = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: progress,
        child: SlideTransition(
          position: progress.drive(
            Tween(begin: const Offset(0, .04), end: Offset.zero),
          ),
          child: child,
        ),
      );
    },
  );
}

class _GlassDateDialogSurface extends StatelessWidget {
  const _GlassDateDialogSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: IosGlass(
        tint: theme.dialogSurface.withOpacity(highContrast ? 1 : .82),
        border: theme.borderStrong,
        radius: BorderRadius.circular(22),
        blur: !highContrast,
        child: SingleChildScrollView(primary: false, child: child),
      ),
    );
  }
}

class _AppDateRangeDialog extends StatefulWidget {
  const _AppDateRangeDialog({
    required this.firstDate,
    required this.lastDate,
    required this.initialFrom,
    required this.initialTo,
  });

  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime? initialFrom;
  final DateTime? initialTo;

  @override
  State<_AppDateRangeDialog> createState() => _AppDateRangeDialogState();
}

class _AppDateRangeDialogState extends State<_AppDateRangeDialog> {
  DateTime? _from;
  DateTime? _to;

  @override
  void initState() {
    super.initState();
    _from = widget.initialFrom;
    _to = widget.initialTo;
  }

  Future<void> _pick({required bool isFrom}) async {
    final initial = isFrom
        ? (_from ?? _to ?? DateTime.now())
        : (_to ?? _from ?? DateTime.now());
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initial,
      firstDate: widget.firstDate,
      lastDate: widget.lastDate,
      helpText: isFrom ? 'Desde' : 'Hasta',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _from = picked;
        if (_to != null && _to!.isBefore(picked)) _to = picked;
      } else {
        _to = picked;
        if (_from != null && _from!.isAfter(picked)) _from = picked;
      }
    });
  }

  void _apply() {
    final from = _from;
    final to = _to;
    if (from == null && to == null) {
      Navigator.of(context).pop();
      return;
    }
    final start = from ?? to!;
    final end = to ?? from!;
    Navigator.of(context).pop((from: start, to: end));
  }

  @override
  Widget build(BuildContext context) {
    return _GlassDateDialogSurface(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Fechas',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Elija el inicio y el cierre. Puede usar un solo día.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              FilterDateField(
                label: 'Desde',
                value: _from,
                onTap: () => _pick(isFrom: true),
                onClear: _from == null ? null : () => setState(() => _from = null),
              ),
              const SizedBox(height: 10),
              FilterDateField(
                label: 'Hasta',
                value: _to,
                onTap: () => _pick(isFrom: false),
                onClear: _to == null ? null : () => setState(() => _to = null),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: _apply,
                      child: const Text('Aplicar'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Campo Desde / Hasta usado en los filtros de fecha.
class FilterDateField extends StatelessWidget {
  const FilterDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
    this.emptyLabel = 'Sin límite',
  });

  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final text = value == null ? emptyLabel : formatAppFilterDate(value!);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(color: theme.borderSubtle),
          borderRadius: BorderRadius.circular(10),
          color: theme.inputFill,
        ),
        child: Row(
          children: [
            MaterialLucideIcon(
              Icons.calendar_today_outlined,
              size: 16,
              color: theme.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: theme.textSecondary,
                    ),
                  ),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: theme.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            if (onClear != null)
              IconButton(
                onPressed: onClear,
                icon: LucideIcon(
                  LucideGlyph.close,
                  size: 16,
                  color: theme.textMuted,
                ),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      ),
    );
  }
}

class _AppDatePickerDialog extends StatefulWidget {
  const _AppDatePickerDialog({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    required this.helpText,
  });

  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final String helpText;

  @override
  State<_AppDatePickerDialog> createState() => _AppDatePickerDialogState();
}

class _AppDatePickerDialogState extends State<_AppDatePickerDialog> {
  late DateTime _selected;
  late DateTime _visibleMonth;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialDate;
    _visibleMonth = DateTime(_selected.year, _selected.month);
  }

  bool get _canGoBack {
    final prev = DateTime(_visibleMonth.year, _visibleMonth.month - 1);
    final lastOfPrev = DateTime(prev.year, prev.month + 1, 0);
    return !lastOfPrev.isBefore(widget.firstDate);
  }

  bool get _canGoForward {
    final next = DateTime(_visibleMonth.year, _visibleMonth.month + 1);
    return !next.isAfter(widget.lastDate);
  }

  void _shiftMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + delta);
    });
  }

  String get _headline {
    final name = _weekdayNames[_selected.weekday - 1];
    final month = _monthNames[_selected.month - 1];
    final titled = name[0].toUpperCase() + name.substring(1);
    return '$titled, ${_selected.day} de $month';
  }

  @override
  Widget build(BuildContext context) {
    final year = _visibleMonth.year;
    final month = _visibleMonth.month;
    final firstWeekday = DateTime(year, month, 1).weekday;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final leading = firstWeekday - 1;
    final cells = leading + daysInMonth;

    return _GlassDateDialogSurface(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.helpText,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _headline,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.brand,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_monthNames[month - 1][0].toUpperCase()}${_monthNames[month - 1].substring(1)} $year',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Mes anterior',
                    onPressed: _canGoBack ? () => _shiftMonth(-1) : null,
                    visualDensity: VisualDensity.compact,
                    icon: const MaterialLucideIcon(Icons.chevron_left),
                    color: AppColors.brand,
                  ),
                  IconButton(
                    tooltip: 'Mes siguiente',
                    onPressed: _canGoForward ? () => _shiftMonth(1) : null,
                    visualDensity: VisualDensity.compact,
                    icon: const MaterialLucideIcon(Icons.chevron_right),
                    color: AppColors.brand,
                  ),
                ],
              ),
              Row(
                children: [
                  for (final label in _weekdayInitials)
                    Expanded(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisExtent: 36,
                ),
                itemCount: cells,
                itemBuilder: (context, index) {
                  if (index < leading) return const SizedBox.shrink();
                  final day = index - leading + 1;
                  final date = DateTime(year, month, day);
                  final enabled = !date.isBefore(widget.firstDate) &&
                      !date.isAfter(widget.lastDate);
                  final selected = date == _selected;
                  final today = date == _dateOnly(DateTime.now());
                  return InkWell(
                    onTap: enabled
                        ? () => setState(() => _selected = date)
                        : null,
                    customBorder: const CircleBorder(),
                    child: Center(
                      child: Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected ? AppColors.brand : null,
                          shape: BoxShape.circle,
                          border: !selected && today
                              ? Border.all(color: AppColors.brand)
                              : null,
                        ),
                        child: Text(
                          '$day',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: !enabled
                                ? AppColors.textMuted
                                : selected
                                    ? AppColors.white
                                    : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 4),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancelar'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(_selected),
                    child: const Text(
                      'Aceptar',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
