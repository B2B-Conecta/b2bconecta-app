import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/main_shell_tab.dart';
import '../../app/theme/app_theme.dart';
import '../../app/theme/b2b_theme_extension.dart';
import '../../core/auth/auth_service.dart';
import '../../core/data/supabase_service.dart';
import '../../core/widgets/admin_copy_notice.dart';
import '../../core/widgets/aliado_branded_header.dart';
import '../../core/widgets/confirm_device_sign_out.dart';
import '../../core/widgets/ios_chrome.dart';
import '../../core/widgets/lucide_icon.dart';
import '../cart/min_order_currency.dart';
import '../kyc/authorization_status_section.dart';
import '../kyc/account_access_status.dart';
import '../kyc/kyc_status.dart';
import '../commissions/importer_commission_settlements_section.dart';
import '../logistics/importer_carriers_screen.dart';
import '../onboarding/importer_web_induction.dart';
import '../onboarding/retailer_induction.dart';
import 'account_profile_section.dart';
import 'account_settings_screen.dart';
import 'profile_appearance_tile.dart';
import 'importer_commercial_settings.dart';
import 'profile_model.dart';

class B2bProfileTitle extends StatelessWidget {
  const B2bProfileTitle({super.key, required this.profile});

  final ProfileModel profile;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        HeaderBusinessAvatar(
          path: profile.logoStoragePath,
          importer: profile.isImportador,
        ),
        SizedBox(width: profile.isImportador ? 8 : 10),
        const Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Perfil',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
              Text(
                'B2B CONECTA',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class B2bMobileProfile extends StatefulWidget {
  const B2bMobileProfile({
    super.key,
    required this.profile,
    required this.onSaved,
    required this.onSupport,
    this.isActive = true,
    this.kycContent,
  });

  final ProfileModel profile;
  final Future<void> Function() onSaved;
  final VoidCallback onSupport;
  final bool isActive;
  final Widget? kycContent;

  @override
  B2bMobileProfileState createState() => B2bMobileProfileState();
}

class B2bMobileProfileState extends State<B2bMobileProfile> {
  bool _panelOpen = false;
  final _profileUpdates = ValueNotifier<int>(0);
  Future<String?>? _deliverySummary;

  @override
  void initState() {
    super.initState();
    if (widget.profile.isImportador) {
      MainShellTabController.registerMobileImporterCommissions(
          _openCommissions);
    }
    if (widget.profile.isImportador && widget.isActive) {
      _deliverySummary = _fetchDeliverySummary();
    }
  }

  @override
  void didUpdateWidget(covariant B2bMobileProfile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.profile.isImportador &&
        widget.isActive &&
        (!oldWidget.isActive || oldWidget.profile.id != widget.profile.id)) {
      _deliverySummary = _fetchDeliverySummary();
    }
    if (oldWidget.profile != widget.profile) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _profileUpdates.value++;
      });
    }
  }

  Future<String?> _fetchDeliverySummary() async {
    try {
      final counts = await Future.wait([
        SupabaseService.listMyImporterCarriers().then(
            (carriers) => carriers.where((carrier) => carrier.isActive).length),
        SupabaseService.listMyImporterPickupLocations()
            .then((points) => points.where((point) => point.isActive).length),
      ]);
      final carriers = counts[0];
      final pickupPoints = counts[1];
      return '$carriers ${carriers == 1 ? 'transportista' : 'transportistas'}'
          ' · $pickupPoints ${pickupPoints == 1 ? 'punto' : 'puntos'} de retiro';
    } catch (_) {
      return null;
    }
  }

  Future<void> _openDelivery() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const ImporterCarriersScreen()),
    );
    if (!mounted) return;
    final summary = _fetchDeliverySummary();
    setState(() {
      _deliverySummary = summary;
    });
    await widget.onSaved();
  }

  Widget _businessSection(BuildContext context) {
    final profile = widget.profile;
    final amount = profile.hasMinOrderAmount
        ? 'Mínimo ${formatMinOrderAmount(profile.minOrderAmountRef, MinOrderCurrency.parse(profile.minOrderCurrency))}'
        : 'Sin monto mínimo';
    final methods = profile.effectiveAcceptedPagoMetodos.length;
    return _card(
      context,
      children: [
        ImporterTourAnchor(
          target: ImporterTourTarget.commercialSettings,
          advanceOnTap: false,
          child: _shortcut(
            context,
            icon: LucideGlyph.slidersHorizontal,
            label: 'Configuración comercial',
            subtitle:
                '$amount · $methods ${methods == 1 ? 'método' : 'métodos'} de pago',
            onTap: () => _showPanel(
              'Configuración comercial',
              (_) => ImporterCommercialSettings(
                profile: widget.profile,
                onChanged: widget.onSaved,
                mobileLayout: true,
              ),
            ),
          ),
        ),
        _divider(context),
        ImporterTourAnchor(
          target: ImporterTourTarget.shippingSettings,
          advanceOnTap: false,
          child: FutureBuilder<String?>(
            future: _deliverySummary,
            builder: (context, snapshot) => _shortcut(
              context,
              icon: LucideGlyph.truck,
              label: 'Envíos y retiros',
              subtitle: snapshot.data ??
                  'Transportistas, puntos de retiro y política de envío',
              onTap: _openDelivery,
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    if (widget.profile.isImportador) {
      MainShellTabController.registerMobileImporterCommissions(null);
    }
    _profileUpdates.dispose();
    super.dispose();
  }

  void _openCommissions() {
    _showPanel(
        'Comisiones', (_) => const ImporterCommissionSettlementsSection());
  }

  // The shell uses the same section indices for incoming notification links.
  void openSection(int index) {
    if (widget.profile.isImportador) {
      if (index == 1) _openSettings('Alertas', AccountSettingsPanel.alerts);
      if (index == 2) _openSettings('Seguridad', AccountSettingsPanel.security);
      return;
    }
    switch (index) {
      case MainShellTabController.aliadoProfileKycTab:
        if (widget.kycContent != null) {
          _showPanel('Documentos KYC', (_) => widget.kycContent!);
        }
      case MainShellTabController.aliadoProfileAlertasTab:
        _openSettings('Alertas', AccountSettingsPanel.alerts);
      case MainShellTabController.aliadoProfileSeguridadTab:
        _openSettings('Seguridad', AccountSettingsPanel.security);
    }
  }

  void _openSettings(String title, AccountSettingsPanel panel) {
    _showPanel(
      title,
      (_) => AccountSettingsScreen(
        embedded: true,
        panel: panel,
        roleLabel:
            widget.profile.isImportador ? 'Mayorista' : 'Tienda minorista',
        importerAlerts:
            widget.profile.isImportador && panel == AccountSettingsPanel.alerts,
        showPanelIntro: false,
      ),
      scrollsInternally: true,
    );
  }

  Future<void> _showPanel(
    String title,
    WidgetBuilder content, {
    bool scrollsInternally = false,
  }) async {
    // The shell can deliver a deep link both now and after the next frame.
    if (!mounted || _panelOpen) return;
    _panelOpen = true;
    final theme = B2BThemeExtension.of(context);
    try {
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        constraints: const BoxConstraints(maxWidth: 600),
        sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : AnimationStyle(
                duration: const Duration(milliseconds: 270),
                reverseDuration: const Duration(milliseconds: 190),
              ),
        builder: (sheetContext) {
          final media = MediaQuery.of(sheetContext);
          return Padding(
            padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (media.size.height * .92 - media.viewInsets.bottom)
                    .clamp(0.0, media.size.height),
              ),
              child: IosGlass(
                tint: theme.dialogSurface.withOpacity(
                  media.highContrast ? 1 : .97,
                ),
                border: theme.borderSubtle,
                radius: const BorderRadius.vertical(top: Radius.circular(22)),
                child: Material(
                  color: Colors.transparent,
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            margin: const EdgeInsets.only(top: 9),
                            width: 34,
                            height: 4,
                            decoration: BoxDecoration(
                              color: theme.borderStrong,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 16, right: 8),
                          child: Row(
                            children: [
                              Expanded(child: _heading(sheetContext, title)),
                              IconButton(
                                tooltip: 'Cerrar',
                                onPressed: () =>
                                    Navigator.of(sheetContext).pop(),
                                icon: const LucideIcon(LucideGlyph.close,
                                    size: 18),
                              ),
                            ],
                          ),
                        ),
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: ValueListenableBuilder(
                              valueListenable: _profileUpdates,
                              builder: (context, _, __) => scrollsInternally
                                  ? content(context)
                                  : SingleChildScrollView(
                                      padding:
                                          const EdgeInsets.only(bottom: 16),
                                      child: content(context),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    } finally {
      _panelOpen = false;
    }
  }

  void _openEdit() {
    _showPanel(
      widget.profile.isImportador ? 'Editar negocio' : 'Editar tienda',
      (_) => AccountProfileSection(
        profile: widget.profile,
        onSaved: widget.onSaved,
        compactEditor: true,
      ),
    );
  }

  void _openDetails() {
    _showPanel(_dataTitle, (context) {
      final profile = widget.profile;
      final maps = Uri.tryParse(profile.fiscalMapsUrl?.trim() ?? '');
      final location = _location(profile);
      return _card(
        context,
        children: [
          _dataRow(context, 'Nombre comercial', profile.businessName),
          _dataRow(context, 'RIF', profile.rif, copyNotice: 'RIF copiado'),
          if ((profile.email ?? '').trim().isNotEmpty)
            _dataRow(context, 'Correo', profile.email,
                copyNotice: 'Correo copiado'),
          _dataRow(context, 'Teléfono', profile.phone,
              copyNotice: 'Teléfono copiado'),
          if (location.isNotEmpty) _dataRow(context, 'Ubicación', location),
          _dataRow(context, 'Dirección fiscal', profile.direccion),
          if (profile.isImportador &&
              profile.legalContactName?.trim().isNotEmpty == true)
            _dataRow(context, 'Contacto legal', profile.legalContactName),
          if (profile.isImportador &&
              profile.legalContactEmail?.trim().isNotEmpty == true)
            _dataRow(context, 'Correo legal', profile.legalContactEmail,
                copyNotice: 'Correo legal copiado'),
          if (profile.isImportador &&
              profile.legalContactPhone?.trim().isNotEmpty == true)
            _dataRow(context, 'Teléfono legal', profile.legalContactPhone,
                copyNotice: 'Teléfono legal copiado'),
          if (maps != null && maps.isScheme('https') && maps.host.isNotEmpty)
            _shortcut(
              context,
              icon: LucideGlyph.mapPin,
              label: 'Ver en Google Maps',
              onTap: () async {
                try {
                  if (await launchUrl(maps,
                      mode: LaunchMode.externalApplication)) {
                    return;
                  }
                } catch (_) {
                  // Show the same message if the platform refuses the link.
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('No se pudo abrir Google Maps.')),
                  );
                }
              },
            ),
        ],
      );
    });
  }

  String get _dataTitle =>
      widget.profile.isImportador ? 'Datos del negocio' : 'Datos de la tienda';

  String _location(ProfileModel profile) => {
        profile.ciudad?.trim(),
        profile.estado?.trim()
      }.whereType<String>().where((part) => part.isNotEmpty).join(', ');

  static Color _accent(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? B2BThemeExtension.of(context).brand
          : AppColors.primaryAction;

  static Widget _heading(BuildContext context, String title) {
    return Text(
      title,
      style: TextStyle(
        color: B2BThemeExtension.of(context).textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        letterSpacing: -.25,
      ),
    );
  }

  Widget _card(BuildContext context, {required List<Widget> children}) {
    final theme = B2BThemeExtension.of(context);
    final radius = BorderRadius.circular(14);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: B2BThemeExtension.cardShadowOf(context),
      ),
      child: Material(
        color: theme.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: theme.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  Widget _divider(BuildContext context) => Divider(
        height: 1,
        indent: 12,
        endIndent: 12,
        color: B2BThemeExtension.of(context).borderSubtle,
      );

  Widget _identityCard(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final profile = widget.profile;
    final name = profile.businessName?.trim();
    final city = profile.ciudad?.trim() ?? '';
    final accent = _accent(context);
    final rolling = profile.ratingAsPayerAvgRolling100;
    final score = rolling ?? profile.ratingAsPayerAvg;
    final count = (rolling != null
            ? profile.ratingAsPayerCountRolling100
            : profile.ratingAsPayerCount) ??
        0;
    final hasRating = score != null && count > 0;
    final reputation = hasRating
        ? '${score.toStringAsFixed(1).replaceAll('.', ',')} · $count ${count == 1 ? 'valoración' : 'valoraciones'}'
        : 'Sin valoraciones';
    return _card(
      context,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
          child: Row(
            children: [
              if (profile.logoStoragePath?.trim().isNotEmpty == true)
                HeaderBusinessLogo(path: profile.logoStoragePath, size: 52)
              else
                CircleAvatar(
                  radius: 26,
                  backgroundColor: theme.brandContainer,
                  child: LucideIcon(
                    profile.isImportador
                        ? LucideGlyph.warehouse
                        : LucideGlyph.store,
                    size: 25,
                    color: accent,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: _heading(
                            context,
                            name == null || name.isEmpty ? 'Mi tienda' : name,
                          ),
                        ),
                        if (profile.isCatalogVerified) ...[
                          const SizedBox(width: 5),
                          Tooltip(
                            message: 'Tienda verificada',
                            child: LucideIcon(
                              LucideGlyph.badgeCheck,
                              size: 17,
                              color: accent,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        profile.isImportador
                            ? 'Mayorista'
                            : profile.isEntrepreneurRetailer
                                ? 'Minorista emprendedor'
                                : 'Tienda minorista',
                        if (city.isNotEmpty) city,
                      ].join(' · '),
                      style:
                          TextStyle(color: theme.textSecondary, fontSize: 12),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: _openEdit,
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  minimumSize: const Size(48, 48),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const LucideIcon(LucideGlyph.pencil, size: 16),
                    const SizedBox(height: 3),
                    Text('Editar',
                        style: Theme.of(context).textTheme.labelMedium),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (!profile.isImportador) ...[
          _divider(context),
          InkWell(
            onTap: MainShellTabController.navigateToReputationTab,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  children: [
                    LucideIcon(LucideGlyph.starFilled,
                        size: 17, color: theme.warningFg),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        reputation,
                        style:
                            TextStyle(color: theme.textSecondary, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Ver reputación',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                            color: accent, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 3),
                    LucideIcon(LucideGlyph.chevronRight,
                        size: 16, color: accent),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _dataRow(
    BuildContext context,
    String label,
    String? value, {
    String? copyNotice,
  }) {
    final theme = B2BThemeExtension.of(context);
    final content = value?.trim() ?? '';
    final canCopy = copyNotice != null && content.isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(left: 12, right: canCopy ? 2 : 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: Text(label, style: TextStyle(color: theme.textSecondary)),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  content.isEmpty ? 'Sin registrar' : content,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: content.isEmpty
                        ? theme.textSecondary
                        : theme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (canCopy)
              IconButton(
                tooltip: 'Copiar $label',
                onPressed: () => copyWithAdminNotice(
                  context,
                  value: content,
                  confirmation: copyNotice,
                ),
                icon: LucideIcon(LucideGlyph.copy,
                    size: 17, color: _accent(context)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _kycStatus(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final profile = widget.profile;
    final (label, background, foreground, icon) = profile.isImportador
        ? (
            AccountAccessStatus.labelEsCompact(profile.accountAccessStatus),
            theme.successBg,
            theme.successFg,
            LucideGlyph.check,
          )
        : switch (profile.kycStatus?.trim()) {
            KycStatus.aprobado => (
                'Al día',
                theme.successBg,
                theme.successFg,
                LucideGlyph.check,
              ),
            KycStatus.enRevision => (
                'En revisión',
                theme.brandContainer,
                _accent(context),
                LucideGlyph.clock,
              ),
            KycStatus.rechazado => (
                'Requiere corrección',
                colorScheme.errorContainer,
                colorScheme.onErrorContainer,
                LucideGlyph.triangleAlert,
              ),
            _ => (
                'Pendiente',
                theme.warningBg,
                theme.warningFg,
                LucideGlyph.clock
              ),
          };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LucideIcon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: foreground,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _shortcut(
    BuildContext context, {
    LucideGlyph? icon,
    required String label,
    required VoidCallback onTap,
    String? subtitle,
    Widget? trailing,
  }) {
    final theme = B2BThemeExtension.of(context);
    return ListTile(
      minTileHeight: 48,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: icon == null
          ? null
          : Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: theme.brandContainer,
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: LucideIcon(icon, size: 18, color: _accent(context)),
            ),
      title: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14,
          color: theme.textPrimary,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(subtitle,
              style: TextStyle(color: theme.textSecondary, fontSize: 12)),
      trailing: trailing ??
          LucideIcon(LucideGlyph.chevronRight,
              size: 16, color: theme.textSecondary),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final theme = B2BThemeExtension.of(context);
    final accent = _accent(context);
    final danger = Theme.of(context).colorScheme.error;
    final importer = profile.isImportador;
    final identity = _identityCard(context);
    final appearance = ProfileAppearanceTile(
      rowBuilder: (icon, label, onTap) => _shortcut(
        context,
        icon: icon,
        label: 'Apariencia',
        subtitle: label,
        onTap: onTap,
      ),
    );

    Widget accountButton(String label, LucideGlyph icon, int section) {
      return OutlinedButton(
        style: OutlinedButton.styleFrom(
          backgroundColor: theme.surfaceCard,
          foregroundColor: accent,
          side: BorderSide(color: accent.withOpacity(.6)),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          minimumSize: const Size(0, 48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: () => openSection(section),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 7,
          children: [
            LucideIcon(icon, size: 17),
            Text(label, textAlign: TextAlign.center),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        14,
        12,
        14,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (importer)
                ImporterTourAnchor(
                  target: ImporterTourTarget.profileData,
                  advanceOnTap: false,
                  child: identity,
                )
              else
                identity,
              if (!profile.isReadyForMainApp ||
                  !profile.isComplete ||
                  profile.pedidosSuspendidosMorosidad) ...[
                const SizedBox(height: 12),
                AuthorizationStatusSection(profile: profile),
              ],
              if (importer) ...[
                const SizedBox(height: 15),
                _heading(context, 'Gestión del negocio'),
                const SizedBox(height: 8),
                _businessSection(context),
              ],
              const SizedBox(height: 12),
              _card(
                context,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 12, right: 4),
                    child: Row(
                      children: [
                        Expanded(child: _heading(context, _dataTitle)),
                        TextButton(
                          onPressed: _openDetails,
                          style: TextButton.styleFrom(foregroundColor: accent),
                          child: const Text('Ver todos'),
                        ),
                      ],
                    ),
                  ),
                  _dataRow(context, 'RIF', profile.rif,
                      copyNotice: 'RIF copiado'),
                  _divider(context),
                  _dataRow(context, 'Teléfono', profile.phone,
                      copyNotice: 'Teléfono copiado'),
                  _divider(context),
                  InkWell(
                    onTap: importer
                        ? () => _showPanel(
                              'Estado de la cuenta',
                              (_) => AuthorizationStatusSection(
                                  profile: widget.profile),
                            )
                        : () => openSection(
                            MainShellTabController.aliadoProfileKycTab),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(importer
                                  ? 'Estado de la cuenta'
                                  : 'Documentos KYC'),
                            ),
                            const SizedBox(width: 8),
                            Flexible(child: _kycStatus(context)),
                            const SizedBox(width: 6),
                            LucideIcon(LucideGlyph.chevronRight,
                                size: 16, color: theme.textSecondary),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              _heading(context, importer ? 'Mi cuenta' : 'Compras y ayuda'),
              const SizedBox(height: 8),
              _card(
                context,
                children: [
                  if (!importer) ...[
                    _shortcut(
                      context,
                      icon: LucideGlyph.layoutGrid,
                      label: 'Catálogo de mayoristas',
                      onTap: MainShellTabController.navigateToAliadoCatalog,
                    ),
                    _divider(context),
                    _shortcut(
                      context,
                      icon: LucideGlyph.sparkles,
                      label: 'Guía de compra',
                      onTap: () =>
                          showRetailerInduction(context, profileId: profile.id),
                    ),
                    _divider(context),
                  ],
                  _shortcut(context,
                      icon: LucideGlyph.headset,
                      label: 'Atención al cliente',
                      onTap: widget.onSupport),
                  if (importer) ...[
                    _divider(context),
                    _shortcut(
                      context,
                      icon: LucideGlyph.percent,
                      label: 'Comisiones',
                      onTap: _openCommissions,
                    ),
                    _divider(context),
                    appearance,
                  ],
                ],
              ),
              const SizedBox(height: 15),
              if (!importer) ...[
                _heading(context, 'Mi cuenta'),
                const SizedBox(height: 8),
                _card(context, children: [appearance]),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: importer
                        ? ImporterTourAnchor(
                            target: ImporterTourTarget.profileAlerts,
                            advanceOnTap: false,
                            child:
                                accountButton('Alertas', LucideGlyph.bell, 1),
                          )
                        : accountButton('Alertas', LucideGlyph.bell,
                            MainShellTabController.aliadoProfileAlertasTab),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                      child: accountButton(
                          'Seguridad',
                          LucideGlyph.lockKeyhole,
                          importer
                              ? 2
                              : MainShellTabController
                                  .aliadoProfileSeguridadTab)),
                ],
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: danger,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => confirmDeviceSignOut(context,
                      onSignOut: AuthService.signOut),
                  icon: const LucideIcon(LucideGlyph.logOut, size: 18),
                  label: const Text('Cerrar sesión'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
