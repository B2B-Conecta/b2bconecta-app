import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/catalog/catalog_seller_identity.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

/// Permisos Admin: publicar catálogo como B2B Conecta y segmentar origen interno.
class AdminPlatformCatalogPermissionsSection extends StatefulWidget {
  const AdminPlatformCatalogPermissionsSection({
    super.key,
    required this.profile,
    this.onChanged,
  });

  final ProfileModel profile;
  final VoidCallback? onChanged;

  @override
  State<AdminPlatformCatalogPermissionsSection> createState() =>
      _AdminPlatformCatalogPermissionsSectionState();
}

class _AdminPlatformCatalogPermissionsSectionState
    extends State<AdminPlatformCatalogPermissionsSection> {
  late bool _publishAsPlatform;
  late bool _sourceSegmentation;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _syncFromProfile(widget.profile);
  }

  @override
  void didUpdateWidget(covariant AdminPlatformCatalogPermissionsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.id != widget.profile.id ||
        oldWidget.profile.catalogPublishAsPlatform !=
            widget.profile.catalogPublishAsPlatform ||
        oldWidget.profile.sourceSupplierSegmentation !=
            widget.profile.sourceSupplierSegmentation) {
      _syncFromProfile(widget.profile);
    }
  }

  void _syncFromProfile(ProfileModel p) {
    _publishAsPlatform = p.catalogPublishAsPlatform;
    _sourceSegmentation = p.sourceSupplierSegmentation;
  }

  Future<void> _persist({
    required bool publish,
    required bool segment,
  }) async {
    if (_busy) return;
    final previousPublish = _publishAsPlatform;
    final previousSegment = _sourceSegmentation;
    setState(() {
      _busy = true;
      _publishAsPlatform = publish;
      _sourceSegmentation = segment;
    });
    try {
      await SupabaseService.adminSetImporterPlatformCatalogPermissions(
        importadorId: widget.profile.id,
        publishAsPlatform: publish,
        sourceSegmentation: segment,
      );
      if (!mounted) return;
      widget.onChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            publish
                ? 'Listo: las tiendas verán el catálogo como '
                    '${CatalogSellerIdentity.platformBrand}.'
                : 'Listo: las tiendas verán el nombre del mayorista.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _publishAsPlatform = previousPublish;
        _sourceSegmentation = previousSegment;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudieron guardar los permisos de catálogo.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.profile.isImportador) return const SizedBox.shrink();

    final theme = B2BThemeExtension.of(context);
    final name = widget.profile.businessName?.trim().isNotEmpty == true
        ? widget.profile.businessName!.trim()
        : 'este mayorista';

    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              LucideIcon(
                LucideGlyph.store,
                size: 16,
                color: theme.brand,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Catálogo bajo ${CatalogSellerIdentity.platformBrand}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
              ),
              if (_busy)
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.brand,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Cómo se muestra el catálogo de $name a las tiendas '
            'y cómo lo organizas por dentro.',
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          _PermissionSwitch(
            theme: theme,
            title: 'Mostrar como ${CatalogSellerIdentity.platformBrand}',
            subtitle:
                'Las tiendas ven «${CatalogSellerIdentity.platformBrand}» '
                'en lugar del nombre de $name.',
            value: _publishAsPlatform,
            enabled: !_busy,
            onChanged: (v) => _persist(
              publish: v,
              segment: _sourceSegmentation,
            ),
          ),
          const SizedBox(height: 8),
          _PermissionSwitch(
            theme: theme,
            title: 'Separar por proveedor de origen',
            subtitle:
                'En carga masiva, inventario y ajustes de pedido '
                'puedes filtrar de qué proveedor vino cada producto.',
            value: _sourceSegmentation,
            enabled: !_busy,
            onChanged: (v) => _persist(
              publish: _publishAsPlatform,
              segment: v,
            ),
          ),
        ],
      ),
    );
  }
}

class _PermissionSwitch extends StatelessWidget {
  const _PermissionSwitch({
    required this.theme,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final B2BThemeExtension theme;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: theme.surfaceCard,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? () => onChanged(!value) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: theme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        color: theme.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: value,
                onChanged: enabled ? onChanged : null,
                activeColor: theme.brand,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
