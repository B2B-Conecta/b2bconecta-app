import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/admin_action_rules.dart';
import 'package:motolink_pro_app/features/admin/admin_catalog_markup_card.dart';
import 'package:motolink_pro_app/features/commissions/admin_tasa_bcv_card.dart';

/// Configuración operativa global del panel de Admin (Ajustes del sistema → Sistema).
class SystemSettingsTab extends StatelessWidget {
  const SystemSettingsTab({
    super.key,
    required this.viewerRole,
  });

  final String? viewerRole;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final canEdit = AdminActionRules.canEditPlatformConfig(
      viewerRole: viewerRole,
    );

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: theme.surfaceCard,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.borderSubtle),
                  boxShadow: B2BThemeExtension.cardShadowOf(context),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: theme.brandContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: LucideIcon(
                            LucideGlyph.slidersHorizontal,
                            size: 18,
                            color: theme.brand,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Configuración operativa',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: theme.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Parámetros globales vigentes para toda la plataforma.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.35,
                                  color: theme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    AdminTasaBcvCard(canEdit: canEdit),
                    const SizedBox(height: 14),
                    Text(
                      'La tasa global aplica a nuevas conversiones y pedidos en bolívares. '
                      'Los pedidos ya confirmados mantienen su tasa congelada; el recálculo '
                      'puntual de un pedido existente sigue gestionándose desde el detalle del pedido.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: theme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 20),
                    AdminCatalogMarkupCard(canEdit: canEdit),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
