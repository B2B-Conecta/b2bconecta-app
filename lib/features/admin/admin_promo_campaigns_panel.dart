import 'package:motolink_pro_app/core/layout/admin_glass_menu.dart';
import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/layout/b2b_card_shadow.dart';
import 'package:motolink_pro_app/core/widgets/aliado_quick_filter.dart';
import 'admin_mobile_reports_widgets.dart';
import 'package:http/http.dart' as http;

import 'package:motolink_pro_app/features/admin/promo_banner_crop_sheet.dart';
import 'package:motolink_pro_app/features/catalog/catalog_filters.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/catalog/promo_banner_layout.dart';
import 'package:motolink_pro_app/features/catalog/promo_campaign_model.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/adaptive_admin_sheet.dart';
import 'package:motolink_pro_app/core/layout/list_page_bar.dart';
import 'package:motolink_pro_app/core/utils/app_date_format.dart';
import 'package:motolink_pro_app/core/utils/excel_file_export.dart';
import 'package:motolink_pro_app/core/utils/stored_file_actions.dart';
import 'package:motolink_pro_app/core/utils/stored_file_name.dart';
import 'package:motolink_pro_app/core/utils/upload_file_guard.dart';
import 'package:motolink_pro_app/core/widgets/app_date_picker.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';

part 'admin_promo_campaign_editor_web.dart';

String _formatPromoDate(DateTime d) {
  final local = d.toLocal();
  return formatEsShortDateTime(
    DateTime(local.year, local.month, local.day),
  ).split(' ').first;
}

Widget _promoDropdownLabel(String text) {
  return Text(
    text,
    overflow: TextOverflow.ellipsis,
    maxLines: 1,
  );
}

String _productOptionLabel(PartModel part) {
  final sku = part.sku?.trim();
  if (sku != null && sku.isNotEmpty) return '${part.nombre} · $sku';
  return part.nombre;
}

/// Subsección admin: CRUD de campañas promocionales E1.2.
class AdminPromoCampaignsPanel extends StatefulWidget {
  const AdminPromoCampaignsPanel({super.key, this.mobile = false});

  final bool mobile;

  @override
  State<AdminPromoCampaignsPanel> createState() =>
      _AdminPromoCampaignsPanelState();
}

enum _MobileCampaignFilter { all, active, scheduled }

class _AdminPromoCampaignsPanelState extends State<AdminPromoCampaignsPanel> {
  List<PromoCampaignModel> _rows = [];
  List<ImporterOption> _importers = [];
  bool _loading = true;
  String? _error;
  bool _saving = false;
  _MobileCampaignFilter _mobileFilter = _MobileCampaignFilter.all;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        SupabaseService.fetchPromoCampaignsAdmin(),
        SupabaseService.fetchImporterOptions(),
      ]);
      if (!mounted) return;
      setState(() {
        _rows = results[0] as List<PromoCampaignModel>;
        _importers = results[1] as List<ImporterOption>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openEditor({PromoCampaignModel? existing}) async {
    final saved = await showAdaptiveAdminSheet<bool>(
      context: context,
      showDragHandle: !isAdminDesktopLayout(context),
      desktopMaxWidth: 920,
      builder: (ctx, _) => _PromoCampaignEditorSheet(
        existing: existing,
        importers: _importers,
      ),
    );
    if (saved == true) await _bootstrap();
  }

  Future<void> _toggleActive(PromoCampaignModel c) async {
    setState(() => _saving = true);
    try {
      await SupabaseService.updatePromoCampaign(
        id: c.id,
        draft: PromoCampaignModel(
          id: c.id,
          internalTitle: c.internalTitle,
          offerCode: c.offerCode,
          displayTitle: c.displayTitle,
          campaignType: c.campaignType,
          imageStoragePath: c.imageStoragePath,
          imagePublicUrl: c.imagePublicUrl,
          imageWidth: c.imageWidth,
          imageHeight: c.imageHeight,
          mobileImageStoragePath: c.mobileImageStoragePath,
          mobileImagePublicUrl: c.mobileImagePublicUrl,
          mobileImageWidth: c.mobileImageWidth,
          mobileImageHeight: c.mobileImageHeight,
          importadorId: c.importadorId,
          productId: c.productId,
          productIds: c.productIds,
          discountPercent: c.discountPercent,
          productDiscountPercents: c.productDiscountPercents,
          productQuantities: c.productQuantities,
          comboCurrencyMode: c.comboCurrencyMode,
          comboPriceUsd: c.comboPriceUsd,
          actionType: c.actionType,
          startsAt: c.startsAt,
          endsAt: c.endsAt,
          priority: c.priority,
          isActive: !c.isActive,
          createdAt: c.createdAt,
          sponsorType: c.sponsorType,
          audience: c.audience,
          advertiserName: c.advertiserName,
          externalUrl: c.externalUrl,
        ),
      );
      await _bootstrap();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo actualizar: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(PromoCampaignModel c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar campaña'),
        content: Text('¿Eliminar «${c.internalTitle}»?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await SupabaseService.deletePromoCampaign(
        id: c.id,
        imageStoragePath: c.imageStoragePath,
        mobileImageStoragePath: c.mobileImageStoragePath,
      );
      await _bootstrap();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo eliminar: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(widget.mobile ? 'No pudimos cargar las campañas.' : _error!,
                textAlign: TextAlign.center),
            TextButton(onPressed: _bootstrap, child: const Text('Reintentar')),
          ],
        ),
      );
    }

    if (widget.mobile) return _buildMobile(context);
    final theme = B2BThemeExtension.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    LucideIcon(
                      LucideGlyph.megaphone,
                      size: 18,
                      color: theme.brand,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        MediaQuery.sizeOf(context).width < 600
                            ? 'Campañas · catálogo'
                            : 'Campañas para tiendas minoristas e importadores',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : () => _openEditor(),
                icon: LucideIcon(
                  LucideGlyph.megaphone,
                  size: 18,
                  color: theme.surfaceCard,
                ),
                label: const Text('Nueva campaña'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _rows.isEmpty
              ? RefreshIndicator(
                  onRefresh: _bootstrap,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 48),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: theme.surfaceSubtle,
                                shape: BoxShape.circle,
                                border: Border.all(color: theme.borderSubtle),
                              ),
                              alignment: Alignment.center,
                              child: LucideIcon(
                                LucideGlyph.megaphone,
                                size: 32,
                                color: theme.brand,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Sin campañas activas',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: theme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Crea la primera campaña promocional para minoristas e importadores del marketplace.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: theme.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _saving ? null : () => _openEditor(),
                              icon: LucideIcon(
                                LucideGlyph.megaphone,
                                size: 18,
                                color: theme.surfaceCard,
                              ),
                              label: const Text('Nueva campaña'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : PagedItems(
                  items: _rows,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  separator: 12,
                  onRefresh: _bootstrap,
                  itemBuilder: (c) {
                    final imp = _importers
                        .where((o) => o.id == c.importadorId)
                        .map((o) => o.businessName)
                        .firstOrNull;
                    final sponsorLabel =
                        c.isThirdParty ? 'Tercero' : 'Proveedor';
                    final audienceLabel =
                        PromoCampaignModel.audienceLabelEs(c.audience);
                    final card = Card(
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      child: ListTile(
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            c.imagePublicUrl,
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              width: 56,
                              height: 56,
                              color: AppColors.fieldFill,
                              child: const Icon(Icons.image_outlined),
                            ),
                          ),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.internalTitle,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _PromoActiveSeal(active: c.isActive),
                            if (c.adminScheduleSealLabel != null) ...[
                              const SizedBox(width: 6),
                              _PromoScheduleSeal(
                                label: c.adminScheduleSealLabel!,
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(
                          '${c.badgeLabel} · $sponsorLabel · $audienceLabel · '
                          '${c.isBanner ? 'Banner' : 'Pop-up'} · '
                          '${_formatPromoDate(c.startsAt)} – ${_formatPromoDate(c.endsAt)}\n'
                          'Prioridad ${c.priority}'
                          '${c.isThirdParty && c.advertiserName != null ? ' · ${c.advertiserName}' : ''}'
                          '${imp != null ? ' · $imp' : ''}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        isThreeLine: true,
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            switch (v) {
                              case 'edit':
                                await _openEditor(existing: c);
                              case 'toggle':
                                await _toggleActive(c);
                              case 'delete':
                                await _delete(c);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Editar'),
                            ),
                            PopupMenuItem(
                              value: 'toggle',
                              child:
                                  Text(c.isActive ? 'Desactivar' : 'Activar'),
                            ),
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Eliminar'),
                            ),
                          ],
                        ),
                      ),
                    );
                    return B2bCardShadow(child: card);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildMobile(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final rows = switch (_mobileFilter) {
      _MobileCampaignFilter.all => _rows,
      _MobileCampaignFilter.active =>
        _rows.where((c) => c.isActive && c.isScheduleLive).toList(),
      _MobileCampaignFilter.scheduled =>
        _rows.where((c) => c.adminScheduleSealLabel == 'Programada').toList(),
    };
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
          child: Row(children: [
            const Expanded(child: AdminReportTitle('Campañas')),
            const SizedBox(width: 6),
            Flexible(
              child: FilledButton.icon(
                onPressed: _saving ? null : () => _openEditor(),
                style: FilledButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                icon: const LucideIcon(LucideGlyph.plus,
                    size: 17, color: Colors.white),
                label: const Text('Nueva campaña', textAlign: TextAlign.center),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              for (final (filter, label) in const [
                (_MobileCampaignFilter.all, 'Todas'),
                (_MobileCampaignFilter.active, 'Activas'),
                (_MobileCampaignFilter.scheduled, 'Programadas'),
              ])
                AliadoQuickFilterChip(
                  label: label,
                  selected: _mobileFilter == filter,
                  onTap: () => setState(() => _mobileFilter = filter),
                ),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? RefreshIndicator(
                  onRefresh: _bootstrap,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(12, 16, 12, bottom + 16),
                    children: [
                      Text(
                          _rows.isEmpty
                              ? 'Aún no hay campañas.'
                              : 'No hay campañas con este estado.',
                          style: TextStyle(color: theme.textSecondary)),
                    ],
                  ),
                )
              : PagedItems(
                  items: rows,
                  itemKey: (c) => c.id,
                  resetKey: _mobileFilter,
                  padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 16),
                  separator: 8,
                  compactPageBar: true,
                  pagerAtBottom: true,
                  scrollPageBar: true,
                  onRefresh: _bootstrap,
                  itemBuilder: _mobileCampaignCard,
                ),
        ),
      ],
    );
  }

  Widget _mobileCampaignCard(PromoCampaignModel campaign) {
    final theme = B2BThemeExtension.of(context);
    final sponsor = campaign.isThirdParty
        ? campaign.advertiserName
        : _importers
            .where((o) => o.id == campaign.importadorId)
            .map((o) => o.businessName)
            .firstOrNull;
    final schedule = campaign.adminScheduleSealLabel;
    final status =
        schedule == 'En vitrina' ? 'Activa' : schedule ?? 'Desactivada';
    final live = status == 'Activa';
    final image = campaign.imageUrlForWidth(390);
    final imageSize = MediaQuery.sizeOf(context).width >= 360 ? 96.0 : 76.0;
    final placeholder = Container(
      color: theme.brandContainer,
      alignment: Alignment.center,
      child: LucideIcon(LucideGlyph.megaphone, size: 25, color: theme.brand),
    );
    return AdminReportSurface(
      child: Row(children: [
        Expanded(
          child: InkWell(
            onTap: _saving ? null : () => _openEditor(existing: campaign),
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.square(
                    dimension: imageSize,
                    child: image.isEmpty
                        ? placeholder
                        : Image.network(image,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => placeholder),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(campaign.internalTitle,
                          style: TextStyle(
                              color: theme.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w800)),
                      Text(
                          [
                            campaign.isBanner ? 'Banner' : 'Pop-up',
                            if (sponsor != null && sponsor.isNotEmpty) sponsor,
                          ].join(' · '),
                          style: TextStyle(
                              color: theme.textSecondary, fontSize: 12)),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: live ? theme.successBg : theme.brandContainer,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(status,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: live ? theme.successFg : theme.brand,
                            )),
                      ),
                      const SizedBox(height: 3),
                      Text(
                          [
                            if (campaign.opensCombo) 'Combo',
                            if (campaign.comboPriceUsd case final price?)
                              '${price.toStringAsFixed(2)} USD',
                            if (status == 'Programada')
                              _formatPromoDate(campaign.startsAt)
                            else
                              '${_formatPromoDate(campaign.startsAt)} – ${_formatPromoDate(campaign.endsAt)}',
                          ].join(' · '),
                          style: TextStyle(
                              fontSize: 12, color: theme.textSecondary)),
                    ],
                  ),
                ),
              ]),
            ),
          ),
        ),
        AdminGlassMenu.icon(
          tooltip: 'Gestionar campaña',
          enabled: !_saving,
          icon: const LucideIcon(LucideGlyph.ellipsisVertical, size: 18),
          menuChildren: [
            MenuItemButton(
                onPressed: () => _openEditor(existing: campaign),
                child: const Text('Editar')),
            MenuItemButton(
                onPressed: () => _toggleActive(campaign),
                child: Text(campaign.isActive ? 'Desactivar' : 'Activar')),
            MenuItemButton(
                onPressed: () => _delete(campaign),
                child: const Text('Eliminar')),
          ],
        ),
      ]),
    );
  }
}

class _PromoCampaignEditorSheet extends StatefulWidget {
  const _PromoCampaignEditorSheet({
    this.existing,
    required this.importers,
  });

  final PromoCampaignModel? existing;
  final List<ImporterOption> importers;

  @override
  State<_PromoCampaignEditorSheet> createState() =>
      _PromoCampaignEditorSheetState();
}

class _PromoCampaignEditorSheetState extends State<_PromoCampaignEditorSheet> {
  late final TextEditingController _internalTitleCtrl;
  late final TextEditingController _offerCodeCtrl;
  late final TextEditingController _displayTitleCtrl;
  late final TextEditingController _priorityCtrl;
  late final TextEditingController _discountPctCtrl;
  late final TextEditingController _comboPriceUsdCtrl;
  late final TextEditingController _advertiserNameCtrl;
  late final TextEditingController _externalUrlCtrl;
  late String _type;
  late String _actionType;
  late String _sponsorType;
  late String _audience;
  String? _importadorId;
  final Set<String> _selectedProductIds = {};
  final Map<String, TextEditingController> _productPctCtrls = {};
  final Map<String, TextEditingController> _productQtyCtrls = {};
  List<PartModel> _products = const [];
  bool _productsLoading = false;
  late DateTime _startsAt;
  late DateTime _endsAt;
  late bool _isActive;
  String? _imagePath;
  String? _imageUrl;
  int? _imageWidth;
  int? _imageHeight;
  String? _mobileImagePath;
  String? _mobileImageUrl;
  int? _mobileImageWidth;
  int? _mobileImageHeight;
  String? _uploadError;
  bool _uploading = false;
  bool _saving = false;
  String? _downloadingCreative;

  bool get _isThirdParty => _sponsorType == PromoCampaignModel.sponsorTercero;

  /// Toda campaña de proveedor exige `importador_id` (`promo_campaigns_sponsor_rules_chk`).
  bool get _needsImporter => !_isThirdParty;

  bool get _usesProducts =>
      _actionType == PromoCampaignModel.actionOpenProduct ||
      _actionType == PromoCampaignModel.actionOpenCombo;

  void _onSponsorTypeChanged(String? value) {
    if (value == null) return;
    setState(() {
      _sponsorType = value;
      if (_isThirdParty) {
        _importadorId = null;
        _selectedProductIds.clear();
        _products = const [];
        if (_actionType == PromoCampaignModel.actionFilterImporter ||
            _actionType == PromoCampaignModel.actionOpenStore ||
            _actionType == PromoCampaignModel.actionOpenProduct ||
            _actionType == PromoCampaignModel.actionOpenCombo) {
          _actionType = PromoCampaignModel.actionExternalUrl;
        }
        if (_audience == PromoCampaignModel.audienceAliado &&
            widget.existing == null) {
          _audience = PromoCampaignModel.audienceAmbos;
        }
      } else {
        _audience = PromoCampaignModel.audienceAliado;
        if (_actionType == PromoCampaignModel.actionExternalUrl) {
          _actionType = PromoCampaignModel.actionFilterImporter;
        }
        _advertiserNameCtrl.clear();
        _externalUrlCtrl.clear();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _internalTitleCtrl = TextEditingController(text: e?.internalTitle ?? '');
    _offerCodeCtrl = TextEditingController(text: e?.offerCode ?? '');
    _displayTitleCtrl = TextEditingController(text: e?.displayTitle ?? '');
    _advertiserNameCtrl = TextEditingController(text: e?.advertiserName ?? '');
    _externalUrlCtrl = TextEditingController(text: e?.externalUrl ?? '');
    _priorityCtrl = TextEditingController(
      text: '${e?.priority ?? 0}',
    );
    final pct = e?.discountPercent;
    _discountPctCtrl = TextEditingController(
      text: pct == null
          ? ''
          : (pct == pct.roundToDouble()
              ? pct.toStringAsFixed(0)
              : pct.toStringAsFixed(1)),
    );
    final comboPrice = e?.comboPriceUsd;
    _comboPriceUsdCtrl = TextEditingController(
      text: comboPrice == null
          ? ''
          : (comboPrice == comboPrice.roundToDouble()
              ? comboPrice.toStringAsFixed(0)
              : comboPrice.toStringAsFixed(2)),
    );
    _type = e?.campaignType ?? PromoCampaignModel.typeBanner;
    _sponsorType = e?.sponsorType ?? PromoCampaignModel.sponsorImportador;
    _audience = e?.audience ?? PromoCampaignModel.audienceAliado;
    _actionType = e?.actionType ??
        (e == null && _sponsorType == PromoCampaignModel.sponsorTercero
            ? PromoCampaignModel.actionExternalUrl
            : PromoCampaignModel.actionFilterImporter);
    _importadorId = e?.importadorId;
    _selectedProductIds
      ..clear()
      ..addAll(e?.resolvedProductIds ?? const []);
    for (final id in _selectedProductIds) {
      _pctCtrlFor(id);
    }
    final now = DateTime.now();
    _startsAt = e?.startsAt ?? DateTime(now.year, now.month, now.day);
    // Fin inclusivo del día (23:59:59 local) para que el RPC por calendario Caracas
    // y el filtro `ends_at` no caduquen a medianoche del último día.
    final defaultEnd =
        DateTime(now.year, now.month, now.day).add(const Duration(days: 30));
    _endsAt = e?.endsAt ??
        DateTime(defaultEnd.year, defaultEnd.month, defaultEnd.day, 23, 59, 59);
    if (e?.endsAt != null &&
        _endsAt.hour == 0 &&
        _endsAt.minute == 0 &&
        _endsAt.second == 0) {
      _endsAt = DateTime(_endsAt.year, _endsAt.month, _endsAt.day, 23, 59, 59);
    }
    _isActive = e?.isActive ?? true;
    _imagePath = e?.imageStoragePath;
    _imageUrl = e?.imagePublicUrl;
    _imageWidth = e?.imageWidth;
    _imageHeight = e?.imageHeight;
    _mobileImagePath = e?.mobileImageStoragePath;
    _mobileImageUrl = e?.mobileImagePublicUrl;
    _mobileImageWidth = e?.mobileImageWidth;
    _mobileImageHeight = e?.mobileImageHeight;
    if ((_actionType == PromoCampaignModel.actionOpenProduct ||
            _actionType == PromoCampaignModel.actionOpenCombo) &&
        _importadorId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadPublishedProducts();
      });
    }
  }

  Future<void> _loadPublishedProducts() async {
    final importerId = _importadorId?.trim();
    if (importerId == null ||
        importerId.isEmpty ||
        !(_actionType == PromoCampaignModel.actionOpenProduct ||
            _actionType == PromoCampaignModel.actionOpenCombo)) {
      if (!mounted) return;
      setState(() {
        _products = const [];
        _productsLoading = false;
      });
      return;
    }
    setState(() => _productsLoading = true);
    try {
      final all = <PartModel>[];
      var offset = 0;
      const page = 80;
      while (all.length < 400) {
        final batch = await SupabaseService.fetchAdminPublishedCatalog(
          importerId: importerId,
          limit: page,
          offset: offset,
        );
        if (!mounted || _importadorId?.trim() != importerId) return;
        all.addAll(batch);
        if (batch.length < page) break;
        offset += page;
      }
      if (!mounted || _importadorId?.trim() != importerId) return;
      setState(() => _products = all);
    } catch (_) {
      if (!mounted) return;
      setState(() => _products = const []);
    } finally {
      if (mounted && _importadorId?.trim() == importerId) {
        setState(() => _productsLoading = false);
      }
    }
  }

  @override
  void dispose() {
    _internalTitleCtrl.dispose();
    _offerCodeCtrl.dispose();
    _displayTitleCtrl.dispose();
    _priorityCtrl.dispose();
    _discountPctCtrl.dispose();
    _comboPriceUsdCtrl.dispose();
    for (final c in _productPctCtrls.values) {
      c.dispose();
    }
    for (final c in _productQtyCtrls.values) {
      c.dispose();
    }
    _advertiserNameCtrl.dispose();
    _externalUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage({bool mobile = false}) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final f = result.files.single;
    final bytes = f.bytes;
    if (bytes == null || bytes.isEmpty) {
      setState(() {
        _uploadError =
            'No se pudo leer el archivo. En web, elija una imagen JPG/PNG menor a 5 MB.';
      });
      return;
    }

    final CheckedUpload checked;
    try {
      checked = UploadFileGuard.check(bytes, f.name, kind: UploadKind.image);
    } on UploadRejectedException catch (e) {
      setState(() => _uploadError = e.message);
      return;
    }

    if (!mounted) return;
    final desktopEditor = isAdminDesktopLayout(context);
    final isPopup = _type == PromoCampaignModel.typePopup;
    final PromoBannerCropResult prepared;
    if (desktopEditor) {
      setState(() {
        _uploading = true;
        _uploadError = null;
      });
      try {
        await Future<void>.delayed(Duration.zero);
        final size = isPopup
            ? PromoPopupCreativeSpec.recommended(mobile: mobile)
            : mobile
                ? PromoBannerSpec.mobileRecommended
                : PromoBannerSpec.webFrameSize;
        prepared = fitPromoBannerImage(
          checked.bytes,
          width: size.width.toInt(),
          height: size.height.toInt(),
        );
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _uploading = false;
          _uploadError = e
              .toString()
              .replaceFirst(RegExp(r'^(Exception|FormatException): '), '');
        });
        return;
      }
    } else {
      final cropped = await showPromoBannerCropSheet(
        context: context,
        imageBytes: checked.bytes,
        mobile: mobile,
        aspectRatio:
            isPopup ? PromoPopupCreativeSpec.aspect(mobile: mobile) : null,
        minWidth:
            isPopup ? PromoPopupCreativeSpec.minWidth(mobile: mobile) : null,
        minHeight:
            isPopup ? PromoPopupCreativeSpec.minHeight(mobile: mobile) : null,
        recommended:
            isPopup ? PromoPopupCreativeSpec.recommended(mobile: mobile) : null,
        ratioLabel: isPopup ? (mobile ? '4:5' : '3:2') : null,
      );
      if (cropped == null || !mounted) return;
      prepared = cropped;
      setState(() {
        _uploading = true;
        _uploadError = null;
      });
    }
    try {
      final uploaded = await SupabaseService.uploadPromoCampaignImage(
        bytes: prepared.bytes,
        fileExtension: prepared.extension,
        campaignId: widget.existing?.id,
      );
      if (!mounted) return;
      setState(() {
        if (mobile) {
          _mobileImagePath = uploaded.path;
          _mobileImageUrl = uploaded.publicUrl;
          _mobileImageWidth = prepared.width;
          _mobileImageHeight = prepared.height;
        } else {
          _imagePath = uploaded.path;
          _imageUrl = uploaded.publicUrl;
          _imageWidth = prepared.width;
          _imageHeight = prepared.height;
        }
        _uploadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('StateError: ', '');
      setState(() => _uploadError = msg);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickDate({required bool isStart}) async {
    final initial = isStart ? _startsAt : _endsAt;
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 730)),
      helpText: isStart ? 'Desde' : 'Hasta',
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startsAt = DateTime(picked.year, picked.month, picked.day);
        if (_endsAt.isBefore(_startsAt)) {
          _endsAt = _startsAt;
        }
      } else {
        _endsAt = DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
      }
    });
  }

  TextEditingController _pctCtrlFor(String productId) {
    return _productPctCtrls.putIfAbsent(productId, () {
      final saved = widget.existing?.productDiscountPercents[productId];
      final text = saved == null
          ? ''
          : (saved == saved.roundToDouble()
              ? saved.toStringAsFixed(0)
              : saved.toStringAsFixed(1));
      return TextEditingController(text: text);
    });
  }

  TextEditingController _qtyCtrlFor(String productId) {
    return _productQtyCtrls.putIfAbsent(productId, () {
      final saved = widget.existing?.productQuantities[productId];
      return TextEditingController(text: (saved ?? 1).toString());
    });
  }

  Map<String, double> _productDiscountOverrides() {
    final out = <String, double>{};
    for (final id in _selectedProductIds) {
      final raw = _productPctCtrls[id]?.text ?? '';
      final pct = PromoCampaignModel.parseProductDiscountOverride(raw);
      if (pct != null) out[id] = pct;
    }
    return out;
  }

  Map<String, int> _productQuantities() {
    final out = <String, int>{};
    for (final id in _selectedProductIds) {
      final qty = int.tryParse(_qtyCtrlFor(id).text.trim());
      if (qty != null && qty > 0) out[id] = qty;
    }
    return out;
  }

  PromoCampaignModel _buildDraft() {
    final priority = int.tryParse(_priorityCtrl.text.trim()) ?? 0;
    final thirdParty = _isThirdParty;
    final openProduct = !thirdParty &&
        (_actionType == PromoCampaignModel.actionOpenProduct ||
            _actionType == PromoCampaignModel.actionOpenCombo);
    final isCombo = _actionType == PromoCampaignModel.actionOpenCombo;
    // Combos fijan unidades + monto en divisas; el descuento % solo aplica a
    // «Producto(s) específico(s)».
    final discountPct = openProduct && !isCombo
        ? PromoCampaignModel.parseDiscountPercent(_discountPctCtrl.text.trim())
        : null;
    return PromoCampaignModel(
      id: widget.existing?.id ?? '',
      internalTitle: _internalTitleCtrl.text,
      offerCode: _offerCodeCtrl.text.trim().isEmpty &&
              widget.existing?.offerCode == null
          ? null
          : _offerCodeCtrl.text.trim(),
      displayTitle: _displayTitleCtrl.text,
      campaignType: _type,
      imageStoragePath: _imagePath ?? '',
      imagePublicUrl: _imageUrl ?? '',
      imageWidth: _imageWidth,
      imageHeight: _imageHeight,
      mobileImageStoragePath: _mobileImagePath,
      mobileImagePublicUrl: _mobileImageUrl,
      mobileImageWidth: _mobileImageWidth,
      mobileImageHeight: _mobileImageHeight,
      importadorId: _isThirdParty ? null : _importadorId,
      productId: openProduct && _selectedProductIds.isNotEmpty
          ? _selectedProductIds.first
          : null,
      productIds: openProduct ? _selectedProductIds.toList() : const [],
      discountPercent: discountPct,
      productDiscountPercents:
          openProduct && !isCombo ? _productDiscountOverrides() : const {},
      productQuantities: isCombo ? _productQuantities() : const {},
      comboCurrencyMode: PromoCampaignModel.comboCurrencyUsd,
      comboPriceUsd: isCombo
          ? PromoCampaignModel.parseComboPriceUsd(_comboPriceUsdCtrl.text)
          : null,
      actionType: _actionType,
      startsAt: _startsAt,
      endsAt: _endsAt,
      priority: priority,
      isActive: _isActive,
      sponsorType: _sponsorType,
      audience: thirdParty ? _audience : PromoCampaignModel.audienceAliado,
      advertiserName: thirdParty ? _advertiserNameCtrl.text : null,
      externalUrl:
          thirdParty && _actionType == PromoCampaignModel.actionExternalUrl
              ? _externalUrlCtrl.text
              : null,
    );
  }

  Widget _offerCodeField(InputDecoration decoration) => TextField(
        controller: _offerCodeCtrl,
        maxLength: 60,
        decoration: decoration.copyWith(
          helperText:
              'Usa el mismo código en el banner y el pop-up de una oferta.',
          helperMaxLines: 2,
          counterText: '',
        ),
      );

  Future<void> _save() async {
    if (_internalTitleCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Indique un título interno.')),
      );
      return;
    }
    if (_imageUrl == null || _imagePath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Suba una imagen.')),
      );
      return;
    }
    if (_needsImporter &&
        (_importadorId == null || _importadorId!.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Seleccione un proveedor.')),
      );
      return;
    }
    if (!_isThirdParty && _usesProducts) {
      final selected = _selectedProductIds
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final belongs = selected.isNotEmpty &&
          selected.every((id) => _products.any((p) => p.id == id));
      final isCombo = _actionType == PromoCampaignModel.actionOpenCombo;
      final badPct = !isCombo &&
          selected.where((id) {
            final raw = _productPctCtrls[id]?.text ?? '';
            return !PromoCampaignModel.isBlankOrValidProductDiscountOverride(
                raw);
          }).isNotEmpty;
      final badQty = isCombo &&
          selected.any((id) {
            final qty = int.tryParse(_qtyCtrlFor(id).text.trim());
            PartModel? product;
            for (final p in _products) {
              if (p.id == id) product = p;
            }
            return qty == null ||
                qty < 1 ||
                qty > 999999 ||
                qty > (product?.stockForSale ?? 0);
          });
      if (badPct) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'El % de un producto debe estar entre 0 y 99. Vacío usa el general.',
            ),
          ),
        );
        return;
      }
      if (badQty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Ingresa entre 1 y 999.999 unidades por referencia, sin superar el stock.',
            ),
          ),
        );
        return;
      }
      if (isCombo &&
          PromoCampaignModel.parseComboPriceUsd(_comboPriceUsdCtrl.text) ==
              null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Indique el monto final del combo en divisas (USD), mayor que 0.',
            ),
          ),
        );
        return;
      }
      if (_productsLoading || !belongs) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _productsLoading
                  ? 'Espere a que carguen los productos del proveedor.'
                  : 'Seleccione uno o más productos publicados de ese proveedor.',
            ),
          ),
        );
        return;
      }
    }
    if (_isThirdParty && _advertiserNameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Indique el nombre del anunciante.')),
      );
      return;
    }
    if (_isThirdParty &&
        _actionType == PromoCampaignModel.actionExternalUrl &&
        _externalUrlCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Indique la URL externa del anuncio.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final draft = _buildDraft();
      if (widget.existing == null) {
        await SupabaseService.insertPromoCampaign(draft: draft);
      } else {
        await SupabaseService.updatePromoCampaign(
          id: widget.existing!.id,
          draft: draft,
        );
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo guardar: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _close() => Navigator.of(context).pop();

  void _desktopSet(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    if (isAdminDesktopLayout(context)) {
      return buildDesktopPromoEditor(context);
    }
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminMobileSheetTitle(
              widget.existing == null ? 'Nueva campaña' : 'Editar campaña',
              onClose: _saving ? null : _close,
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _internalTitleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Título interno (admin)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _displayTitleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Texto visible (opcional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _offerCodeField(const InputDecoration(
                      labelText: 'Código de oferta (opcional)',
                      border: OutlineInputBorder(),
                    )),
                    const SizedBox(height: 10),
                    AdminGlassSelect<String>(
                      value: _sponsorType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Patrocinador',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: PromoCampaignModel.sponsorImportador,
                          child: _promoDropdownLabel(
                              'Proveedor (catálogo tienda minorista)'),
                        ),
                        DropdownMenuItem(
                          value: PromoCampaignModel.sponsorTercero,
                          child: _promoDropdownLabel(
                              'Tercero (valla publicitaria)'),
                        ),
                      ],
                      onChanged: _onSponsorTypeChanged,
                    ),
                    if (_isThirdParty) ...[
                      const SizedBox(height: 10),
                      AdminGlassSelect<String>(
                        value: _audience,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Audiencia',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: PromoCampaignModel.audienceAliado,
                            child:
                                _promoDropdownLabel('Solo tiendas minoristas'),
                          ),
                          DropdownMenuItem(
                            value: PromoCampaignModel.audienceImportador,
                            child: _promoDropdownLabel('Solo importadores'),
                          ),
                          DropdownMenuItem(
                            value: PromoCampaignModel.audienceAmbos,
                            child: _promoDropdownLabel(
                                'Tiendas tiendas minoristas e importadores'),
                          ),
                        ],
                        onChanged: (v) =>
                            setState(() => _audience = v ?? _audience),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _advertiserNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nombre del anunciante',
                          hintText: 'Ej. Agencia Rápido Express',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    AdminGlassSelect<String>(
                      value: _type,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Tipo',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: PromoCampaignModel.typeBanner,
                          child: _promoDropdownLabel('Banner'),
                        ),
                        DropdownMenuItem(
                          value: PromoCampaignModel.typePopup,
                          child: _promoDropdownLabel('Pop-up'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _type = v ?? _type),
                    ),
                    const SizedBox(height: 10),
                    AdminGlassSelect<String>(
                      value: _actionType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Acción al tocar',
                        border: OutlineInputBorder(),
                      ),
                      items: _isThirdParty
                          ? [
                              DropdownMenuItem(
                                value: PromoCampaignModel.actionExternalUrl,
                                child:
                                    _promoDropdownLabel('Abrir enlace externo'),
                              ),
                              DropdownMenuItem(
                                value: PromoCampaignModel.actionNone,
                                child: _promoDropdownLabel('Solo informativa'),
                              ),
                            ]
                          : [
                              DropdownMenuItem(
                                value: PromoCampaignModel.actionFilterImporter,
                                child: _promoDropdownLabel('Filtrar proveedor'),
                              ),
                              DropdownMenuItem(
                                value: PromoCampaignModel.actionOpenStore,
                                child: _promoDropdownLabel(
                                    'Vitrina del proveedor'),
                              ),
                              DropdownMenuItem(
                                value: PromoCampaignModel.actionOpenProduct,
                                child: _promoDropdownLabel(
                                    'Producto(s) específico(s)'),
                              ),
                              DropdownMenuItem(
                                value: PromoCampaignModel.actionOpenCombo,
                                child: _promoDropdownLabel(
                                    'Combo (cantidades y monto en divisa)'),
                              ),
                              DropdownMenuItem(
                                value: PromoCampaignModel.actionNone,
                                child: _promoDropdownLabel('Solo informativa'),
                              ),
                            ],
                      onChanged: (v) {
                        setState(() {
                          _actionType = v ?? _actionType;
                          if (!_usesProducts) {
                            _selectedProductIds.clear();
                            _products = const [];
                          }
                        });
                        if (_usesProducts) {
                          _loadPublishedProducts();
                        }
                      },
                    ),
                    if (_needsImporter) ...[
                      const SizedBox(height: 10),
                      AdminGlassSelect<String?>(
                        value: _importadorId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Proveedor',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Seleccione…'),
                          ),
                          if (_importadorId != null &&
                              _importadorId!.isNotEmpty &&
                              !widget.importers
                                  .any((o) => o.id == _importadorId))
                            DropdownMenuItem<String?>(
                              value: _importadorId,
                              child: _promoDropdownLabel('Proveedor asignado'),
                            ),
                          ...widget.importers.map(
                            (o) => DropdownMenuItem<String?>(
                              value: o.id,
                              child: _promoDropdownLabel(o.businessName),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          final changed = v != _importadorId;
                          setState(() {
                            _importadorId = v;
                            if (changed) _selectedProductIds.clear();
                          });
                          if (_usesProducts) {
                            _loadPublishedProducts();
                          }
                        },
                      ),
                    ],
                    if (!_isThirdParty && _usesProducts) ...[
                      const SizedBox(height: 10),
                      if (_productsLoading)
                        const LinearProgressIndicator()
                      else ...[
                        InputDecorator(
                          decoration: InputDecoration(
                            labelText: _selectedProductIds.isEmpty
                                ? 'Productos publicados'
                                : 'Productos publicados (${_selectedProductIds.length})',
                            border: const OutlineInputBorder(),
                            helperText: _importadorId == null
                                ? 'Seleccione un proveedor'
                                : _actionType ==
                                        PromoCampaignModel.actionOpenCombo
                                    ? 'Marque cada SKU del combo y defina solo sus unidades fijas.'
                                    : 'Puede marcar uno o varios (ej. 2 cauchos).',
                          ),
                          child: _importadorId == null || _products.isEmpty
                              ? Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  child: Text(
                                    _importadorId == null
                                        ? 'Seleccione un proveedor…'
                                        : 'No hay productos publicados para este proveedor.',
                                    style: TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                )
                              : SizedBox(
                                  height: 280,
                                  child: PagedItems(
                                    items: _products,
                                    itemBuilder: (p) {
                                      final selected =
                                          _selectedProductIds.contains(p.id);
                                      final isCombo = _actionType ==
                                          PromoCampaignModel.actionOpenCombo;
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          CheckboxListTile(
                                            dense: true,
                                            contentPadding: EdgeInsets.zero,
                                            value: selected,
                                            controlAffinity:
                                                ListTileControlAffinity.leading,
                                            title: Text(
                                              _productOptionLabel(p),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  const TextStyle(fontSize: 13),
                                            ),
                                            onChanged: (v) {
                                              setState(() {
                                                if (v == true) {
                                                  _selectedProductIds.add(p.id);
                                                  if (isCombo) {
                                                    _qtyCtrlFor(p.id);
                                                  } else {
                                                    _pctCtrlFor(p.id);
                                                  }
                                                } else {
                                                  _selectedProductIds
                                                      .remove(p.id);
                                                }
                                              });
                                            },
                                          ),
                                          if (selected)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                left: 40,
                                                bottom: 8,
                                              ),
                                              child: isCombo
                                                  ? TextField(
                                                      controller:
                                                          _qtyCtrlFor(p.id),
                                                      keyboardType:
                                                          TextInputType.number,
                                                      decoration:
                                                          InputDecoration(
                                                        isDense: true,
                                                        labelText:
                                                            'Cantidad fija en el combo',
                                                        helperText:
                                                            'Stock disponible: ${p.stockForSale} uds',
                                                        border:
                                                            const OutlineInputBorder(),
                                                      ),
                                                    )
                                                  : TextField(
                                                      controller:
                                                          _pctCtrlFor(p.id),
                                                      keyboardType:
                                                          const TextInputType
                                                              .numberWithOptions(
                                                        decimal: true,
                                                      ),
                                                      decoration:
                                                          const InputDecoration(
                                                        isDense: true,
                                                        labelText:
                                                            '% de este producto',
                                                        hintText:
                                                            'Vacío usa el general',
                                                        helperText:
                                                            '0 lo deja sin descuento de esta valla.',
                                                        border:
                                                            OutlineInputBorder(),
                                                      ),
                                                    ),
                                            ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (_actionType == PromoCampaignModel.actionOpenCombo)
                        TextField(
                          controller: _comboPriceUsdCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Monto final del combo (USD)',
                            hintText: 'Ej. 49.90',
                            helperText:
                                'Precio promocional fijo en divisas para todo el combo.',
                            border: OutlineInputBorder(),
                            suffixText: 'USD',
                          ),
                        )
                      else
                        TextField(
                          controller: _discountPctCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Descuento % en productos (opcional)',
                            hintText: 'Ej. 5',
                            helperText:
                                'Si un producto no tiene el suyo, usa este. 0 en un producto lo deja sin descuento.',
                            border: OutlineInputBorder(),
                          ),
                        ),
                    ],
                    if (_isThirdParty &&
                        _actionType ==
                            PromoCampaignModel.actionExternalUrl) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _externalUrlCtrl,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          labelText: 'URL externa',
                          hintText: 'https://…',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: _priorityCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Prioridad (mayor = primero)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _pickDate(isStart: true),
                            child: Text('Desde ${_formatPromoDate(_startsAt)}'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _pickDate(isStart: false),
                            child: Text('Hasta ${_formatPromoDate(_endsAt)}'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _isActive,
                      onChanged: (v) => setState(() => _isActive = v),
                      title: const Text('Activa'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${_type == PromoCampaignModel.typePopup ? PromoPopupCreativeSpec.guidanceLabel(mobile: false) : PromoBannerSpec.guidanceLabel(mobile: false)}. '
                      '${_type == PromoCampaignModel.typePopup ? PromoPopupCreativeSpec.guidanceLabel(mobile: true) : PromoBannerSpec.guidanceLabel(mobile: true)}. '
                      'Al subir se abre un recorte obligatorio con esa proporción. '
                      'Sin imagen móvil se usa la de escritorio.',
                      style: const TextStyle(fontSize: 12, height: 1.4),
                    ),
                    if (_imageUrl != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _imageWidth != null && _imageHeight != null
                            ? 'Escritorio · ${_imageWidth}×$_imageHeight px'
                            : 'Escritorio · creativo',
                      ),
                      Center(
                        child: AspectRatio(
                          aspectRatio: _type == PromoCampaignModel.typePopup
                              ? PromoPopupCreativeSpec.desktopAspect
                              : PromoBannerSpec.webFrameAspect,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.network(
                              _imageUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Center(
                                  child: Text(
                                      'No se pudo cargar la vista previa.')),
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _uploading || _saving ? null : _pickImage,
                      icon: _uploading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.crop),
                      label: Text(_imageUrl == null
                          ? 'Subir y recortar escritorio'
                          : 'Cambiar y recortar escritorio'),
                    ),
                    if (_imageUrl != null) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _uploading ||
                                _saving ||
                                _downloadingCreative != null
                            ? null
                            : () =>
                                _downloadCreative(_imageUrl!, mobile: false),
                        icon: _downloadingCreative == 'desktop'
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.download_outlined),
                        label: const Text('Descargar'),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text(
                      _mobileImageWidth != null && _mobileImageHeight != null
                          ? 'Móvil · ${_mobileImageWidth}×$_mobileImageHeight px (opcional)'
                          : 'Móvil · imagen opcional',
                    ),
                    if (_mobileImageUrl != null) ...[
                      const SizedBox(height: 8),
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: AspectRatio(
                            aspectRatio: _type == PromoCampaignModel.typePopup
                                ? PromoPopupCreativeSpec.mobileAspect
                                : PromoBannerSpec.mobileAspect,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                _mobileImageUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Center(
                                  child: Text(
                                      'No se pudo cargar la vista previa móvil.'),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                    Wrap(spacing: 8, children: [
                      OutlinedButton.icon(
                        onPressed: _uploading || _saving
                            ? null
                            : () => _pickImage(mobile: true),
                        icon: const Icon(Icons.phone_android),
                        label: Text(_mobileImageUrl == null
                            ? 'Subir y recortar móvil'
                            : 'Cambiar y recortar móvil'),
                      ),
                      if (_mobileImageUrl != null)
                        OutlinedButton.icon(
                          onPressed: _uploading ||
                                  _saving ||
                                  _downloadingCreative != null
                              ? null
                              : () => _downloadCreative(_mobileImageUrl!,
                                  mobile: true),
                          icon: _downloadingCreative == 'mobile'
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.download_outlined),
                          label: const Text('Descargar'),
                        ),
                      if (_mobileImageUrl != null)
                        TextButton(
                          onPressed: _uploading || _saving
                              ? null
                              : () => setState(() {
                                    _mobileImagePath = null;
                                    _mobileImageUrl = null;
                                    _mobileImageWidth = null;
                                    _mobileImageHeight = null;
                                  }),
                          child: const Text('Usar imagen de escritorio'),
                        ),
                    ]),
                    if (_uploadError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _uploadError!,
                        style: TextStyle(
                          color: Colors.red.shade700,
                          fontSize: 12.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: FilledButton(
                onPressed: _saving || _uploading ? null : _save,
                child: Text(_saving
                    ? 'Guardando…'
                    : widget.existing == null
                        ? 'Guardar campaña'
                        : 'Guardar cambios'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PromoActiveSeal extends StatelessWidget {
  const _PromoActiveSeal({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.successGreen : Colors.red.shade700;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          active ? 'Activa' : 'Desactivada',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _PromoScheduleSeal extends StatelessWidget {
  const _PromoScheduleSeal({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final color = switch (label) {
      'En vitrina' => AppColors.brand,
      'Programada' => Colors.orange.shade800,
      _ => Colors.blueGrey.shade700,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ),
    );
  }
}
