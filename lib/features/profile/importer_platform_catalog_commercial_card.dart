import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/catalog_publication_markup_service.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

/// Vista de solo lectura para el proveedor: muestra el porcentaje efectivo de
/// publicación administrado por B2B Conecta y cómo se calcula el precio publicado.
class ImporterPlatformCatalogCommercialCard extends StatelessWidget {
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

  static const _exampleBaseUsd = 100.0;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final effectivePct = profile.platformCatalogMarkupPct.clamp(0, 500).toDouble();
    final isOverride = profile.platformCatalogMarkupOverridePct != null;
    final publishedPreview =
        computeCatalogPublishedPriceUsd(_exampleBaseUsd, effectivePct);
    final pctLabel = formatCatalogMarkupPct(effectivePct);

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Porcentaje de publicación B2B Conecta',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: theme.textPrimary,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: theme.brandContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LucideIcon(
                    LucideGlyph.shieldCheck,
                    size: 12,
                    color: theme.brand,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Solo lectura · Admin',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.brand,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Administrado exclusivamente por B2B Conecta. Tu precio base de inventario '
          'se conserva intacto y el precio publicado se calcula automáticamente.',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.surfaceSubtle,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Porcentaje efectivo:',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                  Text(
                    '$pctLabel%',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                    ),
                  ),
                  Text(
                    isOverride ? '(Personalizado)' : '(Predeterminado global)',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: theme.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Fórmula: Precio publicado = Precio base × (1 + $pctLabel% / 100)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.successBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Ejemplo: Base ${_exampleBaseUsd.toStringAsFixed(2)} USD → '
                  '${publishedPreview.toStringAsFixed(2)} USD'
                  '${effectivePct > 0 ? ' (+$pctLabel%)' : ''}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: theme.successFg,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                profile.platformCatalogMarkupBulkColumnEnabled
                    ? 'Carga masiva CSV/XLSX: columna de porcentaje habilitada solo como referencia '
                        '(el porcentaje efectivo siempre lo controla Administración).'
                    : 'Carga masiva CSV/XLSX: plantilla estándar sin columna de porcentaje.',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  color: theme.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    if (!wrapInMobileCard) return body;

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
