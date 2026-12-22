import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/profile/app_home_role.dart';

import '../shared/order_logistic_summary.dart';
import '../shared/transaction_request_model.dart';
import '../shared/transaction_request_status.dart';

typedef AdminOrderProviderKey = (String ownerId, String? unassignedLineId);

Map<AdminOrderProviderKey, List<TransactionRequestModel>> adminOrderProviders(
  List<TransactionRequestModel> lines,
) {
  final providers = <AdminOrderProviderKey, List<TransactionRequestModel>>{};
  for (final line in lines) {
    final owner = line.ownerId.trim();
    (providers[(owner, owner.isEmpty ? line.id : null)] ??= []).add(line);
  }
  return providers;
}

class AdminOrderProviderSelector extends StatelessWidget {
  const AdminOrderProviderSelector({
    super.key,
    required this.providers,
    required this.selected,
    required this.onSelected,
    required this.mobile,
  });

  final Map<AdminOrderProviderKey, List<TransactionRequestModel>> providers;
  final AdminOrderProviderKey selected;
  final ValueChanged<AdminOrderProviderKey> onSelected;
  final bool mobile;

  Future<void> _openProviders(BuildContext context) async {
    final theme = B2BThemeExtension.of(context);
    final choice = await showModalBottomSheet<AdminOrderProviderKey>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: theme.dialogSurface,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Proveedores del pedido',
                  style: Theme.of(sheet).textTheme.titleMedium),
              for (final key in providers.keys) ...[
                const SizedBox(height: 8),
                _option(
                  key,
                  onTap: () => Navigator.pop(sheet, key),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (context.mounted && choice != null && choice != selected) {
      onSelected(choice);
    }
  }

  Widget _option(
    AdminOrderProviderKey key, {
    required VoidCallback onTap,
    bool opensMenu = false,
  }) {
    final lines = providers[key]!;
    final name = lines
        .map((line) => line.ownerBusinessName?.trim())
        .whereType<String>()
        .firstWhere((name) => name.isNotEmpty, orElse: () => '');
    final fallback = key.$1.isEmpty
        ? (lines.first.productName ?? lines.first.productSku ?? lines.first.id)
        : null;
    final status = adminProviderGroupShippingLabel(lines);
    return _ProviderOption(
      name: name.isNotEmpty
          ? name
          : fallback == null
              ? 'Proveedor'
              : 'Proveedor · $fallback',
      status: status,
      selected: key == selected,
      opensMenu: opensMenu,
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Proveedores del pedido',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        if (mobile)
          Tooltip(
            message: 'Cambiar proveedor',
            child: _option(selected,
                opensMenu: true, onTap: () => _openProviders(context)),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final key in providers.keys)
                _option(key, onTap: () => onSelected(key)),
            ],
          ),
      ],
    );
  }
}

class _ProviderOption extends StatelessWidget {
  const _ProviderOption({
    required this.name,
    required this.status,
    required this.selected,
    required this.opensMenu,
    required this.onTap,
  });

  final String name;
  final String status;
  final bool selected;
  final bool opensMenu;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final color = status == 'Entregado' || status == 'Retirado'
        ? theme.successFg
        : status.startsWith('Entrega parcial') ||
                status == 'Por confirmar' ||
                status == 'Seguimiento por revisar' ||
                status == 'En curso'
            ? theme.warningFg
            : status == 'Cancelado o rechazado' ||
                    status == 'Cancelado' ||
                    status == 'Anulado'
                ? Theme.of(context).colorScheme.error
                : theme.textSecondary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? theme.brandContainer : theme.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: selected ? theme.brand : theme.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              mainAxisSize: opensMenu ? MainAxisSize.max : MainAxisSize.min,
              children: [
                LucideIcon(
                    selected && !opensMenu
                        ? LucideGlyph.check
                        : LucideGlyph.store,
                    size: 18,
                    color: theme.brand),
                const SizedBox(width: 8),
                Flexible(
                  fit: opensMenu ? FlexFit.tight : FlexFit.loose,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13)),
                      Text(status,
                          style: TextStyle(fontSize: 12, color: color)),
                    ],
                  ),
                ),
                if (opensMenu) ...[
                  const SizedBox(width: 8),
                  LucideIcon(LucideGlyph.chevronDown,
                      size: 18, color: theme.brand),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String adminProviderShippingLabel(TransactionRequestModel line) =>
    switch (line.status) {
      TransactionRequestStatus.pendiente => 'Por confirmar',
      TransactionRequestStatus.pedidoListo when line.customerPickup =>
        'Listo para retirar',
      TransactionRequestStatus.entregado when line.customerPickup => 'Retirado',
      _ => TransactionRequestStatus.labelEs(line.status),
    };

/// Estado de cabecera/listado del grupo proveedor (no la partida más avanzada).
String adminProviderGroupShippingLabel(List<TransactionRequestModel> lines) {
  if (lines.isEmpty) return '';
  return orderLogisticStatusLabelCompact(
    lines,
    role: AppHomeRole.administrador,
  );
}
