import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/admin_service.dart';
import 'package:motolink_pro_app/features/admin/owner_related_orders.dart';
import 'package:motolink_pro_app/features/admin/unified_action_dialog.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_status_flow_copy.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

/// Confirmación de eliminación permanente (libera el correo).
/// Si la cuenta tiene un contrato aceptado, bloquea la purga y ofrece
/// desactivarla conservando el expediente y el correo asociado.
Future<bool?> showDeleteUserDialog({
  required BuildContext context,
  required ProfileModel profile,
  Future<void> Function(String confirm)? onDelete,
  Future<void> Function()? onDeactivate,
  Future<OwnerRelatedOrders> Function(String profileId)? loadRelatedOrders,
}) {
  return UnifiedActionDialog.show<bool>(
    context: context,
    builder: (ctx) => DeleteUserDialog(
      profile: profile,
      onDelete: onDelete,
      onDeactivate: onDeactivate,
      loadRelatedOrders: loadRelatedOrders,
    ),
  );
}

class DeleteUserDialog extends StatefulWidget {
  const DeleteUserDialog({
    super.key,
    required this.profile,
    this.onDelete,
    this.onDeactivate,
    this.loadRelatedOrders,
  });

  final ProfileModel profile;
  final Future<void> Function(String confirm)? onDelete;
  final Future<void> Function()? onDeactivate;
  final Future<OwnerRelatedOrders> Function(String profileId)? loadRelatedOrders;

  @override
  State<DeleteUserDialog> createState() => _DeleteUserDialogState();
}

class _DeleteUserDialogState extends State<DeleteUserDialog> {
  static const _contractBlockedMessage =
      'Esta cuenta tiene un contrato aceptado. Puedes desactivarla y conservar su expediente.';

  bool _busy = false;
  bool _loadingOrders = true;
  String? _ordersError;
  OwnerRelatedOrders _related = OwnerRelatedOrders.empty;
  bool _contractBlocked = false;
  bool _showOrders = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadOrders();
  }

  String get _displayName {
    final name = widget.profile.businessName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final email = widget.profile.email?.trim();
    if (email != null && email.isNotEmpty) return email;
    return 'esta cuenta';
  }

  String get _email {
    final email = widget.profile.email?.trim();
    if (email != null && email.isNotEmpty) return email;
    return widget.profile.id;
  }

  bool get _alreadyDeactivated => widget.profile.deactivatedAt != null;

  bool get _hasAcceptedContract =>
      _contractBlocked || _related.hasAcceptedContract;

  Future<void> _loadOrders() async {
    setState(() {
      _loadingOrders = true;
      _ordersError = null;
    });
    try {
      final loader = widget.loadRelatedOrders;
      final related = loader != null
          ? await loader(widget.profile.id)
          : await AdminService.ownerProfileRelatedOrders(widget.profile.id);
      if (!mounted) return;
      setState(() {
        _related = related;
        _contractBlocked = related.hasAcceptedContract;
        _loadingOrders = false;
      });
    } catch (e, st) {
      debugPrint(
        '[DeleteUserDialog] precheck failed for ${widget.profile.id}: $e\n$st',
      );
      if (!mounted) return;
      setState(() {
        _loadingOrders = false;
        _ordersError =
            'No se pudo revisar pedidos ni contratos asociados. '
            'La validación se aplicará igualmente al intentar eliminar.';
      });
    }
  }

  bool _isAcceptedContractError(Object error) {
    if (error is PostgrestException) {
      final hint = error.hint?.trim().toLowerCase() ?? '';
      if (hint == 'accepted_supply_contract') return true;
      final combined =
          '${error.message} ${error.details ?? ''} $hint'.toLowerCase();
      if (combined.contains('importador_supply_contract_acceptances') ||
          combined.contains('contrato aceptado')) {
        return true;
      }
    }
    final text = error.toString().toLowerCase();
    return text.contains('accepted_supply_contract') ||
        text.contains('importador_supply_contract_acceptances') ||
        text.contains('contrato aceptado');
  }

  String _friendlyDeleteError(Object error) {
    if (error is PostgrestException) {
      final code = error.code?.trim();
      final msg = error.message.toLowerCase();
      if (code == '42501' ||
          msg.contains('no autorizado') ||
          msg.contains('propietario') ||
          msg.contains('propia cuenta')) {
        return 'No tienes permisos para eliminar esta cuenta.';
      }
      if (code == '23503') {
        return 'Esta cuenta tiene registros vinculados que impiden eliminarla. '
            'Puedes desactivarla para conservar su expediente.';
      }
    }
    return 'No se pudo eliminar la cuenta en este momento. '
        'Intenta de nuevo o desactívala para conservar su expediente.';
  }

  Future<void> _confirm() async {
    if (_busy || _loadingOrders) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final onDelete = widget.onDelete;
    try {
      if (onDelete != null) await onDelete(_email);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e, st) {
      debugPrint(
        '[DeleteUserDialog] purge failed for ${widget.profile.id}: $e\n$st',
      );
      if (!mounted) return;
      if (_isAcceptedContractError(e)) {
        setState(() {
          _busy = false;
          _contractBlocked = true;
          _error = null;
        });
        return;
      }
      setState(() {
        _busy = false;
        _error = _friendlyDeleteError(e);
      });
    }
  }

  Future<void> _requestDeactivate() async {
    if (_busy) return;
    final onDeactivate = widget.onDeactivate;
    Navigator.of(context).pop(false);
    if (onDeactivate != null) {
      await onDeactivate();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final errorColor = Theme.of(context).colorScheme.error;

    if (_hasAcceptedContract) {
      final canDeactivate = !_alreadyDeactivated && widget.onDeactivate != null;
      return UnifiedActionDialog(
        title: 'No se puede purgar a $_displayName',
        subtitle: _contractBlockedMessage,
        glyph: LucideGlyph.userMinus,
        tone: UnifiedActionTone.warning,
        profile: widget.profile,
        cancelLabel: 'Cancelar',
        primaryLabel: 'Desactivar cuenta',
        primaryEnabled: canDeactivate,
        busy: _busy,
        onPrimary: canDeactivate ? _requestDeactivate : null,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _contractNotice(theme),
            if (_related.count > 0) ...[
              const SizedBox(height: 10),
              _ordersNotice(theme, errorColor),
            ],
          ],
        ),
      );
    }

    return UnifiedActionDialog(
      title: '¿Eliminar a $_displayName?',
      subtitle:
          'Esta acción eliminará permanentemente su cuenta, expediente, datos '
          'fiscales y acceso, liberando el correo electrónico. No se puede '
          'deshacer.',
      glyph: LucideGlyph.trash2,
      tone: UnifiedActionTone.danger,
      profile: widget.profile,
      primaryLabel: _related.count > 0
          ? 'Eliminar de todas maneras'
          : 'Eliminar y liberar correo',
      primaryEnabled: !_loadingOrders,
      busy: _busy,
      onPrimary: _confirm,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ordersNotice(theme, errorColor),
          if (_error != null) ...[
            const SizedBox(height: 10),
            DecoratedBox(
              decoration: BoxDecoration(
                color: errorColor.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: errorColor.withOpacity(0.35)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: errorColor,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _contractNotice(B2BThemeExtension theme) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.warningBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.warningFg.withOpacity(0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _alreadyDeactivated
                  ? 'Esta cuenta ya está desactivada.'
                  : 'Desactivar conserva el correo asociado.',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: theme.warningFg,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _alreadyDeactivated
                  ? 'Se mantienen intactos el correo asociado, el contrato '
                      'aceptado y los documentos del expediente.'
                  : 'Al desactivar la cuenta se bloquea su acceso, pero se '
                      'conserva el correo asociado, el contrato aceptado y '
                      'todos los documentos del expediente.',
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: theme.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ordersNotice(B2BThemeExtension theme, Color errorColor) {
    if (_loadingOrders) {
      return Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: theme.brand,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Revisando pedidos y contrato asociados…',
              style: TextStyle(fontSize: 12, color: theme.textSecondary),
            ),
          ),
        ],
      );
    }
    if (_ordersError != null) {
      return Text(
        _ordersError!,
        style: TextStyle(
          fontSize: 12,
          height: 1.35,
          color: theme.textSecondary,
        ),
      );
    }
    if (_related.count == 0) {
      return Text(
        'Esta cuenta no tiene pedidos asociados.',
        style: TextStyle(
          fontSize: 12,
          height: 1.35,
          color: theme.textSecondary,
        ),
      );
    }
    final n = _related.count;
    final noun = n == 1 ? 'pedido asociado' : 'pedidos asociados';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: errorColor.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: errorColor.withOpacity(0.32)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _hasAcceptedContract
                  ? 'Esta cuenta también tiene $n $noun que se conservarán '
                      'en el historial al desactivarla.'
                  : 'Esta cuenta tiene $n $noun. Al borrarla, esos pedidos '
                      'también se eliminan.',
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: errorColor,
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: errorColor,
                ),
                onPressed: () => setState(() => _showOrders = !_showOrders),
                child: Text(
                  _showOrders ? 'Ocultar pedidos' : 'Ver pedidos',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            if (_showOrders)
              for (final order in _related.orders) _orderLine(order, theme),
          ],
        ),
      ),
    );
  }

  Widget _orderLine(OwnerRelatedOrder order, B2BThemeExtension theme) {
    final when = _formatDate(order.createdAt);
    final status = OrderStatusFlowCopy.labelEs(order.status);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            order.productName,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          Text(
            [
              order.side,
              if (when.isNotEmpty) when,
              status,
              order.counterpartyName,
            ].join(' · '),
            style: TextStyle(
              fontSize: 11,
              height: 1.3,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime? value) {
    if (value == null) return '';
    final local = value.toLocal();
    final dd = local.day.toString().padLeft(2, '0');
    final mm = local.month.toString().padLeft(2, '0');
    return '$dd/$mm/${local.year}';
  }
}
