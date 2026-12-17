import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'package:motolink_pro_app/core/utils/stored_file_page.dart';

import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_payment_flow_copy.dart';
import 'package:motolink_pro_app/features/orders/shared/order_flow_copy/order_vocab.dart';
import 'package:motolink_pro_app/features/orders/shared/b2b_order_panel_widgets.dart';

/// Factura intermediada por B2B Conecta; el aliado la revisa antes de pagar.
class AliadoImportadorFacturaSection extends StatelessWidget {
  const AliadoImportadorFacturaSection({
    super.key,
    required this.lines,
    this.compact = false,
  });

  final List<TransactionRequestModel> lines;
  final bool compact;

  TransactionRequestModel? get _ref {
    for (final r in lines) {
      if (r.hasFacturaB2bParaMinorista) return r;
    }
    return null;
  }

  Future<void> _abrir(BuildContext context, String path) {
    return openStoredFile(
      context,
      signedUrl: () => SupabaseService.createSignedUrlForOrderInvoice(path),
      fileName: _ref?.facturaB2bFileName,
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _ref;
    final contraEntrega = lines.any((l) => l.esPagoContraEntrega);
    if (r == null) {
      return B2bPanelSectionCard(
        tint: AppColors.warningSurface,
        icon: Icons.receipt_long_outlined,
        title: contraEntrega
            ? OrderPaymentFlowCopy.aliadoEsperaFacturaContraEntrega
            : OrderPaymentFlowCopy.aliadoEsperaFactura,
      );
    }

    final path = r.facturaB2bStoragePath!.trim();
    final name = r.facturaB2bFileName?.trim();

    return B2bPanelSectionCard(
      tint: AppColors.infoSurface,
      icon: Icons.description_outlined,
      title: OrderVocab.facturaB2b,
      subtitle: [
        if (name != null && name.isNotEmpty) name,
        if (r.facturaB2bLiberadaAt != null)
          'Disponible: ${formatEsShortDateTime(r.facturaB2bLiberadaAt)}',
      ].join(' · '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            onPressed: () => _abrir(context, path),
            icon: const MaterialLucideIcon(Icons.visibility_outlined, size: 18),
            label: const Text(OrderPaymentFlowCopy.aliadoVerFactura),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.brandLink,
              minimumSize: b2bActionButtonMinSize(context),
            ),
          ),
          if (!compact) ...[
            const SizedBox(height: 6),
            Text(
              contraEntrega
                  ? OrderPaymentFlowCopy.aliadoFacturaContraEntregaHint
                  : 'Revise el monto antes de registrar su pago en la pasarela de abajo.',
              style: TextStyle(
                fontSize: 10.5,
                height: 1.3,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
