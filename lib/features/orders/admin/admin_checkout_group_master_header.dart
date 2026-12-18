import 'package:flutter/material.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';

import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/orders/shared/admin_order_panel_utils.dart';
import 'package:motolink_pro_app/features/orders/shared/order_card_collapsible_layout.dart';
import 'admin_order_ratings_section.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_counterparty_profile_section.dart';
import 'transaction_request_admin_sections.dart';

/// Cabecera unificada de un carrito admin: aliado, destino y valoración (comisión por proveedor).
class AdminCheckoutGroupMasterHeader extends StatelessWidget {
  const AdminCheckoutGroupMasterHeader({
    super.key,
    required this.lines,
    this.onMutated,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onMutated;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final r = lines.first;
    final hasRatings = AdminOrderRatingsSection.ratingAnchors(lines).isNotEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          adminCheckoutGroupResumenLinea(lines),
          style: TextStyle(
            fontSize: 12,
            height: 1.35,
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: 'Tienda minorista',
          subtitle: orderCardPartySubtitle(
            businessName: r.aliadoBusinessName,
            ciudad: r.aliadoCiudad,
            estado: r.aliadoEstado,
          ),
          infoMessage: 'Taller solicitante del carrito y estado KYC.',
          child: TransactionRequestCounterpartyProfileSection(
            profileId: r.aliadoId,
            partyLabel: 'Tienda minorista',
            businessName: r.aliadoBusinessName,
            rif: r.aliadoRif,
            phone: r.aliadoPhone,
            estado: r.aliadoEstado,
            ciudad: r.aliadoCiudad,
            direccion: r.aliadoDireccion,
            fiscalMapsUrl: r.aliadoFiscalMapsUrl,
            logoStoragePath: r.aliadoLogoStoragePath,
            kycStatus: r.aliadoKycStatus,
            catalogVerifiedAt: r.aliadoCatalogVerifiedAt,
            showEntrepreneurBadge: r.aliadoEntrepreneurBadge,
          ),
        ),
        const SizedBox(height: kOrderCardSectionGap),
        OrderCardCollapsibleSection(
          title: 'Entrega',
          subtitle: r.destinoEntregaLineaCompactaEs,
          child: TransactionRequestDestinoEntregaSection(
            request: r,
            hideSectionTitle: true,
          ),
        ),
        if (hasRatings) ...[
          const SizedBox(height: kOrderCardSectionGap),
          OrderCardCollapsibleSection(
            title: 'Valoraciones',
            subtitle: 'Minorista ↔ mayorista · una fila por relación',
            child: AdminOrderRatingsSection(
              lines: lines,
              onMutated: onMutated,
            ),
          ),
        ],
      ],
    );
  }
}
