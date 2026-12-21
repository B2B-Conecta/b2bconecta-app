import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:motolink_pro_app/features/logistics/envio_politica.dart';
import 'package:motolink_pro_app/features/logistics/envio_politica_badge.dart';
import 'catalog_product_price_display.dart';
import 'part_model.dart';
import 'promo_campaign_model.dart';
import 'promo_banner_layout.dart';
import 'promo_popup_frequency.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'product_catalog_pricing.dart';
import '../cart/cart_product_actions.dart';
import '../cart/cart_service.dart';
import '../profile/profile_model.dart';

const _promoMonthShort = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// Remove generic campaign labels only when separated from the actual title.
/// Paid third-party placements retain their advertising disclosure.
String promoBannerCaption(PromoCampaignModel campaign) {
  if (campaign.isThirdParty) {
    final advertiser = campaign.advertiserName?.trim() ?? '';
    return advertiser.isEmpty ? 'Publicidad' : 'Publicidad · $advertiser';
  }
  var title = campaign.promoLabel.trim();
  final prefix = RegExp(r'^(promoci[oó]n|publicidad|anuncio)\s*[-–—:·|]\s*',
      caseSensitive: false);
  final suffix = RegExp(r'\s*[-–—:·|]\s*(promoci[oó]n|publicidad|anuncio)$',
      caseSensitive: false);
  String previous;
  do {
    previous = title;
    title = title.replaceFirst(prefix, '').replaceFirst(suffix, '').trim();
  } while (title != previous);
  return title.isEmpty ? campaign.badgeLabel : title;
}

String _promoDayMonth(DateTime d, {required bool withYear}) {
  final monthDay = '${d.day} ${_promoMonthShort[d.month - 1]}';
  return withYear ? '$monthDay ${d.year}' : monthDay;
}

/// Rango de la valla, en una frase corta.
String promoActivePeriodLabel(DateTime start, DateTime end) {
  final a = DateTime(start.year, start.month, start.day);
  final b = DateTime(end.year, end.month, end.day);
  if (a == b) return 'Solo el ${_promoDayMonth(a, withYear: false)}';
  if (a.year == b.year && a.month == b.month) {
    return 'Del ${a.day} al ${b.day} ${_promoMonthShort[a.month - 1]}';
  }
  if (a.year == b.year) {
    return 'Del ${_promoDayMonth(a, withYear: false)} al ${_promoDayMonth(b, withYear: false)}';
  }
  return 'Del ${_promoDayMonth(a, withYear: true)} al ${_promoDayMonth(b, withYear: true)}';
}

/// Cuánto le queda a la valla, contado desde [now].
String promoPeriodCountdownLabel(
  DateTime start,
  DateTime end, {
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final today = DateTime(clock.year, clock.month, clock.day);
  final startDay = DateTime(start.year, start.month, start.day);
  final endDay = DateTime(end.year, end.month, end.day);
  final daysLeft = endDay.difference(today).inDays;
  final endText = _promoDayMonth(endDay, withYear: endDay.year != today.year);

  if (startDay == endDay) {
    if (daysLeft <= 0) return 'Solo hoy';
    return 'Solo el $endText';
  }
  if (daysLeft <= 0) return 'Termina hoy';
  if (daysLeft == 1) return 'Termina mañana';
  if (daysLeft <= 14) return 'Quedan $daysLeft días';
  return 'Hasta el $endText';
}

/// Frase corta sobre la foto de la valla.
String promoPeriodOnPhotoLabel(
  DateTime start,
  DateTime end, {
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final today = DateTime(clock.year, clock.month, clock.day);
  final startDay = DateTime(start.year, start.month, start.day);
  final endDay = DateTime(end.year, end.month, end.day);
  final daysLeft = endDay.difference(today).inDays;
  final endText = _promoDayMonth(endDay, withYear: endDay.year != today.year);
  if (startDay == endDay && daysLeft <= 0) return 'Solo hoy';
  if (daysLeft <= 0) return 'Termina hoy';
  if (daysLeft == 1) return 'Termina mañana';
  return 'Hasta el $endText';
}

/// Aclara que el precio o la valla dependen de esas fechas.
String promoPeriodFootnote(PromoCampaignModel campaign) {
  if (campaign.hasProductDiscount) {
    return 'El descuento aplica solo mientras esta valla esté vigente.';
  }
  return 'Esta valla se muestra solo en estas fechas.';
}

/// Pastilla de vigencia para banners, pop-ups y la lista de promociones.
class PromoActivePeriodChip extends StatelessWidget {
  const PromoActivePeriodChip({
    super.key,
    required this.startsAt,
    required this.endsAt,
    this.onPhoto = false,
  });

  final DateTime startsAt;
  final DateTime endsAt;
  final bool onPhoto;

  @override
  Widget build(BuildContext context) {
    final fg = onPhoto ? Colors.white : AppColors.brand;
    final headline = onPhoto
        ? promoPeriodOnPhotoLabel(startsAt, endsAt)
        : promoPeriodCountdownLabel(startsAt, endsAt);
    final range = promoActivePeriodLabel(startsAt, endsAt);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: onPhoto
            ? Colors.black.withOpacity(0.62)
            : AppColors.brandBlueContainer,
        borderRadius: BorderRadius.circular(12),
        border: onPhoto
            ? null
            : Border.all(color: AppColors.brand.withOpacity(0.16)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: onPhoto ? 8 : 10,
          vertical: onPhoto ? 4 : 6,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MaterialLucideIcon(Icons.calendar_month_outlined,
                size: 14, color: fg),
            const SizedBox(width: 6),
            Flexible(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: onPhoto ? 11 : 12,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (!onPhoto && headline != range) ...[
                  const SizedBox(height: 1),
                  Text(
                    range,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                      height: 1.15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            )),
          ],
        ),
      ),
    );
  }
}

Future<void> launchPromoCampaignExternalUrl(
  BuildContext context,
  PromoCampaignModel campaign,
) async {
  final raw = campaign.externalUrl?.trim();
  if (raw == null || raw.isEmpty) return;
  final uri = Uri.tryParse(raw);
  if (uri == null || !uri.hasScheme) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Enlace del anuncio no válido.')),
    );
    return;
  }
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No se pudo abrir el enlace.')),
    );
  }
}

/// Creativo de valla. Alto fijo en el padre: en móvil la imagen sin medida
/// colapsa a 0 mientras carga y el pop-up queda en blanco.
class PromoCreativeImage extends StatelessWidget {
  const PromoCreativeImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.mobileUrl,
    this.onLoadFailed,
    this.onImageRatio,
  });

  final String url;
  final BoxFit fit;
  final String? mobileUrl;
  final ValueChanged<String>? onLoadFailed;
  final ValueChanged<double>? onImageRatio;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final logicalWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final cacheWidth = (logicalWidth * dpr).clamp(480.0, 1440.0).round();
        final resolved = constraints.maxWidth < PromoBannerSpec.breakpoint &&
                mobileUrl?.trim().isNotEmpty == true
            ? mobileUrl!
            : url;
        return Image.network(
          resolved,
          width: double.infinity,
          height: double.infinity,
          fit: fit,
          alignment: Alignment.center,
          filterQuality: FilterQuality.medium,
          cacheWidth: cacheWidth,
          gaplessPlayback: true,
          frameBuilder: onImageRatio == null
              ? null
              : (_, child, frame, __) {
                  final pixels = child is Semantics ? child.child : child;
                  if (frame == 0 &&
                      pixels is RawImage &&
                      pixels.image != null) {
                    final image = pixels.image!;
                    final ratio = image.width / image.height;
                    WidgetsBinding.instance
                        .addPostFrameCallback((_) => onImageRatio!(ratio));
                  }
                  return child;
                },
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return _PromoBannerPlaceholder(progress: progress);
          },
          errorBuilder: (_, __, ___) {
            final notify = onLoadFailed;
            if (notify != null) {
              WidgetsBinding.instance
                  .addPostFrameCallback((_) => notify(resolved));
            }
            return const Center(
              child: MaterialLucideIcon(Icons.broken_image_outlined, size: 40),
            );
          },
        );
      },
    );
  }
}

class _PromoBannerPlaceholder extends StatelessWidget {
  const _PromoBannerPlaceholder({this.progress});

  final ImageChunkEvent? progress;

  @override
  Widget build(BuildContext context) {
    final total = progress?.expectedTotalBytes;
    final loaded = progress?.cumulativeBytesLoaded ?? 0;
    final value = total != null && total > 0 ? loaded / total : null;
    return ColoredBox(
      color: AppColors.brandBlueContainer.withOpacity(.55),
      child: Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            value: value,
            color: AppColors.brand,
          ),
        ),
      ),
    );
  }
}

/// Carrusel de vallas publicadas (banner y pop-up) en el catálogo.
class AliadoPromoBannerCarousel extends StatefulWidget {
  const AliadoPromoBannerCarousel({
    super.key,
    required this.campaigns,
    this.onPromoCampaignSelected,
    this.onViewAll,
    this.compact = false,
    this.padding,
  });

  final List<PromoCampaignModel> campaigns;
  final ValueChanged<PromoCampaignModel>? onPromoCampaignSelected;
  final VoidCallback? onViewAll;
  final bool compact;
  final EdgeInsetsGeometry? padding;

  @override
  State<AliadoPromoBannerCarousel> createState() =>
      _AliadoPromoBannerCarouselState();
}

class _AliadoPromoBannerCarouselState extends State<AliadoPromoBannerCarousel> {
  late final PageController _pageController;
  Timer? _autoplay;
  bool _interacting = false;
  int _page = 0;
  final Set<String> _failedImages = {};

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _autoplay = Timer.periodic(const Duration(seconds: 4), (_) => _advance());
  }

  @override
  void didUpdateWidget(covariant AliadoPromoBannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_page >= widget.campaigns.length) {
      _page = 0;
      if (_pageController.hasClients) _pageController.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _autoplay?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  void _advance() {
    if (!mounted || widget.campaigns.length <= 1) return;
    if (_interacting || MediaQuery.disableAnimationsOf(context)) return;
    if (!_pageController.hasClients) return;
    final next = (_page + 1) % widget.campaigns.length;
    _goToPage(next);
  }

  void _goToPage(int page, {bool animate = true}) {
    if (!_pageController.hasClients) return;
    if (!animate || MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(page);
    } else {
      _pageController.animateToPage(page,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic);
    }
  }

  Future<void> _onTap(PromoCampaignModel c) async {
    if (c.filtersImporter || c.opensStore || c.opensProduct) {
      widget.onPromoCampaignSelected?.call(c);
      return;
    }
    if (c.opensExternalUrl) {
      await launchPromoCampaignExternalUrl(context, c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.campaigns;
    if (items.isEmpty) return const SizedBox.shrink();

    final current = items[_page];
    final horizontalPadding = widget.compact ? 0.0 : 16.0;
    return Padding(
      padding: widget.padding ??
          EdgeInsets.fromLTRB(horizontalPadding, 0, horizontalPadding, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          String selectedImage(PromoCampaignModel campaign) {
            final preferred = campaign.imageUrlForWidth(constraints.maxWidth);
            return _failedImages.contains(preferred)
                ? campaign.imagePublicUrl
                : preferred;
          }

          final frame = promoBannerFrameSize(constraints.maxWidth);
          final hasViewAll = items.length > 1 && widget.onViewAll != null;
          final compactAccess = frame.width < PromoBannerSpec.breakpoint;
          final indicatorInset =
              hasViewAll ? (compactAccess ? 62.0 : 132.0) : 12.0;
          return Align(
            alignment: Alignment.center,
            child: SizedBox(
              width: frame.width,
              child: AspectRatio(
                aspectRatio:
                    PromoBannerSpec.aspectForWidth(constraints.maxWidth),
                child: Material(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: MouseRegion(
                    onEnter: (_) => _interacting = true,
                    onExit: (_) => _interacting = false,
                    child: Listener(
                      onPointerDown: (_) => _interacting = true,
                      onPointerUp: (_) => _interacting = false,
                      onPointerCancel: (_) => _interacting = false,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          PageView.builder(
                            controller: _pageController,
                            itemCount: items.length,
                            allowImplicitScrolling: true,
                            physics: items.length <= 1
                                ? const NeverScrollableScrollPhysics()
                                : const PageScrollPhysics(),
                            onPageChanged: (i) => setState(() => _page = i),
                            itemBuilder: (context, index) {
                              final c = items[index];
                              return Semantics(
                                label: '${promoBannerCaption(c)}. '
                                    '${promoActivePeriodLabel(c.startsAt, c.endsAt)}',
                                button: c.isTappable,
                                child: InkWell(
                                  onTap: c.isTappable ? () => _onTap(c) : null,
                                  child: ExcludeSemantics(
                                    child: PromoCreativeImage(
                                      url: selectedImage(c),
                                      fit: BoxFit.cover,
                                      onLoadFailed: (failedUrl) {
                                        if (_failedImages.contains(failedUrl)) {
                                          return;
                                        }
                                        setState(
                                            () => _failedImages.add(failedUrl));
                                      },
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          if (current.isThirdParty)
                            Positioned(
                              top: 8,
                              left: 10,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(.45),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 3),
                                    child: Text('Publicidad',
                                        style: TextStyle(
                                            color: Colors.white, fontSize: 10)),
                                  ),
                                ),
                              ),
                            ),
                          if (items.length > 1)
                            Positioned(
                              bottom: 6,
                              left: indicatorInset,
                              right: indicatorInset,
                              child: Center(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        top: 12,
                                        bottom: 12,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color:
                                                Colors.black.withOpacity(.22),
                                            borderRadius:
                                                BorderRadius.circular(24),
                                          ),
                                        ),
                                      ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children:
                                            List.generate(items.length, (i) {
                                          final selected = i == _page;
                                          return Semantics(
                                            button: true,
                                            selected: selected,
                                            label:
                                                'Promoción ${i + 1} de ${items.length}',
                                            onTap: () =>
                                                _goToPage(i, animate: false),
                                            child: InkWell(
                                              excludeFromSemantics: true,
                                              borderRadius:
                                                  BorderRadius.circular(22),
                                              onTap: () => _goToPage(i,
                                                  animate: FocusManager.instance
                                                          .highlightMode !=
                                                      FocusHighlightMode
                                                          .traditional),
                                              child: SizedBox(
                                                width: 44,
                                                height: 44,
                                                child: Center(
                                                  child: AnimatedContainer(
                                                    duration: MediaQuery
                                                            .disableAnimationsOf(
                                                                context)
                                                        ? Duration.zero
                                                        : const Duration(
                                                            milliseconds: 180),
                                                    curve: Curves.easeOutCubic,
                                                    width: selected ? 24 : 7,
                                                    height: 7,
                                                    decoration: BoxDecoration(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                      color: Colors.white
                                                          .withOpacity(selected
                                                              ? 1
                                                              : .55),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (hasViewAll)
                            Positioned(
                              bottom: 6,
                              right: 8,
                              child: Tooltip(
                                message:
                                    'Ver todas las promociones (${items.length})',
                                child: Semantics(
                                  label:
                                      'Ver todas las promociones (${items.length})',
                                  button: true,
                                  onTap: widget.onViewAll,
                                  excludeSemantics: true,
                                  child: TextButton(
                                    onPressed: widget.onViewAll,
                                    style: TextButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      backgroundColor:
                                          Colors.black.withOpacity(.38),
                                      minimumSize: const Size(44, 44),
                                      padding: EdgeInsets.symmetric(
                                          horizontal: compactAccess ? 10 : 12),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(22)),
                                    ),
                                    child: compactAccess
                                        ? const MaterialLucideIcon(
                                            Icons.grid_view_rounded,
                                            size: 18)
                                        : const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text('Ver todas',
                                                  style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600)),
                                              SizedBox(width: 6),
                                              MaterialLucideIcon(
                                                  Icons.north_east_rounded,
                                                  size: 15),
                                            ],
                                          ),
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
            ),
          );
        },
      ),
    );
  }
}

/// Diálogo promocional reutilizable (automático o bajo demanda del aliado).
///
/// Usa [Dialog] con ancho fijo: [AlertDialog] mide intrínsecos y choca con el
/// [LayoutBuilder] de [PromoCreativeImage] (pantalla en negro / sin contenido).
Future<void> showAliadoPromoPopupDialog({
  required BuildContext context,
  required PromoCampaignModel campaign,
  VoidCallback? onDismissed,
  VoidCallback? onFilterImporter,
}) async {
  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    useRootNavigator: true,
    builder: (ctx) {
      final theme = B2BThemeExtension.of(ctx);
      final size = MediaQuery.sizeOf(ctx);
      final mobile = size.width < PromoBannerSpec.breakpoint;
      final dialogWidth =
          (size.width - 48).clamp(280.0, mobile ? 360.0 : 520.0);
      return Dialog(
        backgroundColor: theme.dialogSurface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: theme.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: dialogWidth,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: PromoPopupCreativeSpec.aspect(mobile: mobile),
                  child: ColoredBox(
                    color: theme.inputFill,
                    child: PromoCreativeImage(
                      url: campaign.imagePublicUrl,
                      mobileUrl: campaign.mobileImagePublicUrl,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: theme.brandContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              campaign.badgeLabel,
                              style: TextStyle(
                                color: theme.brand,
                                fontWeight: FontWeight.w800,
                                fontSize: 11,
                              ),
                            ),
                          ),
                          Text(
                            campaign.isPopup ? 'Pop-up' : 'Banner',
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        campaign.promoLabel,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: theme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      PromoActivePeriodChip(
                        startsAt: campaign.startsAt,
                        endsAt: campaign.endsAt,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        promoPeriodFootnote(campaign),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.3,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Cerrar'),
                        ),
                      ),
                      if (campaign.filtersImporter ||
                          campaign.opensStore ||
                          campaign.opensProduct) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              onFilterImporter?.call();
                            },
                            child: Text(campaign.destinationCtaLabel),
                          ),
                        ),
                      ] else if (campaign.opensExternalUrl) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              Navigator.of(ctx).pop();
                              await launchPromoCampaignExternalUrl(
                                context,
                                campaign,
                              );
                            },
                            child: const Text('Más información'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  onDismissed?.call();
}

/// Muestra pop-up promocional (máx. 1 cada 24 h por campaña).
Future<bool> showAliadoPromoPopupIfDue({
  required BuildContext context,
  required PromoCampaignModel campaign,
  required String profileId,
  required VoidCallback onDismissed,
  bool Function()? canPresent,
  VoidCallback? onFilterImporter,
}) async {
  if (!await PromoPopupFrequency.shouldShow(
    campaign.id,
    profileId: profileId,
  )) {
    return false;
  }
  if (!context.mounted || canPresent?.call() == false) return false;
  try {
    await showAliadoPromoPopupDialog(
      context: context,
      campaign: campaign,
      onDismissed: onDismissed,
      onFilterImporter: onFilterImporter,
    );
  } catch (_) {
    // No marcar como visto si el diálogo no llegó a abrirse.
    return false;
  }
  if (!context.mounted) return true;
  await PromoPopupFrequency.markShown(
    campaign.id,
    profileId: profileId,
  );
  return true;
}

/// Listado bajo demanda: el aliado puede reabrir promociones cerradas.
Future<void> showAliadoActivePromotionsSheet({
  required BuildContext context,
  required List<PromoCampaignModel> campaigns,
  Set<String> seenCampaignIds = const {},
  ValueChanged<PromoCampaignModel>? onCampaignViewed,
  ValueChanged<PromoCampaignModel>? onPromoCampaignSelected,
}) async {
  if (campaigns.isEmpty) return;

  final sorted = List<PromoCampaignModel>.from(campaigns)
    ..sort((a, b) {
      final aSeen = seenCampaignIds.contains(a.id);
      final bSeen = seenCampaignIds.contains(b.id);
      if (aSeen != bSeen) return aSeen ? 1 : -1;
      final priority = b.priority.compareTo(a.priority);
      if (priority != 0) return priority;
      return a.id.compareTo(b.id);
    });

  final selected = await showModalBottomSheet<PromoCampaignModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: B2BThemeExtension.of(context).dialogSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) {
      final theme = B2BThemeExtension.of(ctx);
      final bottom = MediaQuery.paddingOf(ctx).bottom;
      final maxListHeight = MediaQuery.sizeOf(ctx).height * 0.5;
      return Padding(
        padding: EdgeInsets.fromLTRB(0, 12, 0, bottom + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Promociones',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    tooltip: 'Cerrar promociones',
                    icon: const MaterialLucideIcon(Icons.close),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxListHeight),
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                itemCount: sorted.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final c = sorted[i];
                  return Material(
                    color: theme.dialogSurface,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.pop(ctx, c),
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: theme.borderSubtle),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(11),
                              ),
                              child: SizedBox(
                                width: 72,
                                height: 72,
                                child: ColoredBox(
                                  color: AppColors.fieldFill,
                                  child: PromoCreativeImage(
                                    url: c.imagePublicUrl,
                                    mobileUrl: c.mobileImagePublicUrl,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 10, 12, 10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.promoLabel,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    if (!seenCampaignIds.contains(c.id))
                                      Text(
                                        'Nueva',
                                        style: TextStyle(
                                          color:
                                              Theme.of(ctx).colorScheme.error,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    PromoActivePeriodChip(
                                      startsAt: c.startsAt,
                                      endsAt: c.endsAt,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.only(right: 12),
                              child: MaterialLucideIcon(
                                Icons.chevron_right,
                                color: AppColors.brand,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
  if (selected == null || !context.mounted) return;
  onCampaignViewed?.call(selected);
  if (selected.isBanner) {
    if (selected.isTappable) {
      onPromoCampaignSelected?.call(selected);
    } else {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (sheetContext) => SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(child: Text(selected.promoLabel)),
                CloseButton(onPressed: () => Navigator.pop(sheetContext)),
              ]),
              AspectRatio(
                aspectRatio: 2.4,
                child: PromoCreativeImage(
                  url: selected.imagePublicUrl,
                  mobileUrl: selected.mobileImagePublicUrl,
                  fit: BoxFit.contain,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return;
  }
  await showAliadoPromoPopupDialog(
    context: context,
    campaign: selected,
    onFilterImporter:
        selected.filtersImporter || selected.opensStore || selected.opensProduct
            ? () => onPromoCampaignSelected?.call(selected)
            : null,
  );
}

/// Biblioteca de pop-ups activos para que el aliado pueda volver a abrirlos
/// manualmente. La apertura manual no modifica el límite de frecuencia del
/// despliegue automático.
Future<void> showAliadoPromoPopupLibrary({
  required BuildContext context,
  required List<PromoCampaignModel> campaigns,
  ValueChanged<PromoCampaignModel>? onPromoCampaignSelected,
}) async {
  if (campaigns.isEmpty || !context.mounted) return;
  final sorted = List<PromoCampaignModel>.from(campaigns)
    ..sort((a, b) {
      final priority = b.priority.compareTo(a.priority);
      if (priority != 0) return priority;
      return (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0));
    });

  Future<void> openCampaign(PromoCampaignModel campaign) async {
    if (!context.mounted) return;
    await showAliadoPromoPopupDialog(
      context: context,
      campaign: campaign,
      onFilterImporter: campaign.filtersImporter ||
              campaign.opensStore ||
              campaign.opensProduct
          ? () => onPromoCampaignSelected?.call(campaign)
          : null,
    );
  }

  Widget contents(BuildContext routeContext) {
    final theme = B2BThemeExtension.of(routeContext);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Pop-ups disponibles',
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Cerrar',
                onPressed: () => Navigator.pop(routeContext),
                icon: Icon(Icons.close, color: theme.textSecondary),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: Text(
            'Selecciona una valla para volver a ver sus detalles.',
            style: TextStyle(color: theme.textSecondary, fontSize: 13),
          ),
        ),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            itemCount: sorted.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final campaign = sorted[index];
              return Material(
                color: theme.surfaceCard,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    Navigator.pop(routeContext);
                    await Future<void>.delayed(Duration.zero);
                    await openCampaign(campaign);
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.borderSubtle),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.all(9),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: SizedBox(
                            width: 76,
                            height: 66,
                            child: ColoredBox(
                              color: theme.brandContainer,
                              child: PromoCreativeImage(
                                url: campaign.imagePublicUrl,
                                mobileUrl: campaign.mobileImagePublicUrl,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                campaign.promoLabel,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 5),
                              PromoActivePeriodChip(
                                startsAt: campaign.startsAt,
                                endsAt: campaign.endsAt,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.chevron_right, color: theme.brand),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  final desktop = MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
  if (desktop) {
    await showDialog<void>(
      context: context,
      builder: (routeContext) {
        final theme = B2BThemeExtension.of(routeContext);
        return Dialog(
          backgroundColor: theme.dialogSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.borderSubtle),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: MediaQuery.sizeOf(routeContext).height * 0.78,
            ),
            child: contents(routeContext),
          ),
        );
      },
    );
  } else {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: B2BThemeExtension.of(context).dialogSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (routeContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(routeContext).height * 0.82,
          ),
          child: contents(routeContext),
        ),
      ),
    );
  }
}

typedef PromoProductsDestination = ({PartModel? part, bool openBag});

/// Selector de productos de una valla en escritorio y móvil.
Future<PromoProductsDestination?> showAliadoPromoProductsSheet({
  required BuildContext context,
  required PromoCampaignModel campaign,
  required List<PartModel> parts,
  required ProfileModel viewer,
  CartService? cart,
}) async {
  if (parts.isEmpty) return null;

  final desktop = MediaQuery.sizeOf(context).width >= AppBreakpoints.mobileMenu;
  Widget buildContent(BuildContext ctx) {
    final theme = B2BThemeExtension.of(ctx);
    final maxH = MediaQuery.sizeOf(ctx).height * 0.62;
    final comboPrice = campaign.opensCombo ? campaign.comboPriceUsd : null;
    final discountLabel = campaign.productDiscountPercents.isEmpty
        ? ProductCatalogPricing.campaignDiscountChipEs(
            campaign.discountPercent,
          )
        : null;

    return SafeArea(
      child: Padding(
        padding: desktop
            ? const EdgeInsets.all(24)
            : const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!desktop)
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: theme.borderSubtle,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Productos de la promoción',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        campaign.promoLabel,
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      PromoActivePeriodChip(
                        startsAt: campaign.startsAt,
                        endsAt: campaign.endsAt,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        promoPeriodFootnote(campaign),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.3,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar promoción',
                  onPressed: () => Navigator.pop(ctx),
                  visualDensity: VisualDensity.compact,
                  icon: const MaterialLucideIcon(Icons.close),
                ),
              ],
            ),
            if (discountLabel != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF6E5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFFE8A317).withOpacity(0.45),
                    ),
                  ),
                  child: Text(
                    discountLabel,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF8A5A00),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxH),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: parts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final p = parts[i];
                    return _PromoProductPickTile(
                      part: p,
                      unitsPerCombo: campaign.productQuantities[p.id],
                      onTap: () => Navigator.pop<PromoProductsDestination>(
                        ctx,
                        (part: p, openBag: false),
                      ),
                    );
                  },
                ),
              ),
            ),
            if (comboPrice != null) ...[
              const SizedBox(height: 12),
              _PromoComboTotalCard(totalUsd: comboPrice),
            ],
            if (campaign.opensCombo ||
                (campaign.isBanner &&
                    campaign.opensProduct &&
                    campaign.resolvedProductIds.toSet().length > 1)) ...[
              const SizedBox(height: 12),
              _PromoBagAction(
                campaign: campaign,
                parts: parts,
                viewer: viewer,
                cart: cart ?? CartService.instance,
              ),
            ],
          ],
        ),
      ),
    );
  }

  final theme = B2BThemeExtension.of(context);
  if (desktop) {
    return showDialog<PromoProductsDestination>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: theme.dialogSurface,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: buildContent(ctx),
        ),
      ),
    );
  }

  return showModalBottomSheet<PromoProductsDestination>(
    context: context,
    isScrollControlled: true,
    backgroundColor: theme.dialogSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: buildContent,
  );
}

class _PromoBagAction extends StatefulWidget {
  const _PromoBagAction({
    required this.campaign,
    required this.parts,
    required this.viewer,
    required this.cart,
  });

  final PromoCampaignModel campaign;
  final List<PartModel> parts;
  final ProfileModel viewer;
  final CartService cart;

  @override
  State<_PromoBagAction> createState() => _PromoBagActionState();
}

class _PromoBagActionState extends State<_PromoBagAction> {
  bool _added = false;
  late final int _accountRevision = widget.cart.accountRevision;
  late int _comboCount =
      widget.cart.promoComboCount(widget.campaign.id).clamp(1, 999999);

  String? _blockReason() {
    if (widget.cart.accountRevision != _accountRevision) {
      return 'Vuelve a abrir la promoción para continuar con esta cuenta.';
    }
    final campaign = widget.campaign;
    if (!campaign.isActive || !campaign.isScheduleLive) {
      return 'Esta promoción ya no está vigente.';
    }
    final ids = widget.parts.map((part) => part.id).toSet();
    if (!campaign.resolvedProductIds.every(ids.contains)) {
      return 'Algunos productos de la promoción ya no están disponibles.';
    }
    for (final part in widget.parts) {
      if (part.ownerId?.trim() != campaign.importadorId?.trim()) {
        return 'No se pudo verificar el proveedor de ${part.nombre}.';
      }
      if (part.variantChoices.isNotEmpty) {
        return 'Selecciona las opciones de ${part.nombre} desde su ficha.';
      }
      final reason = (campaign.opensCombo
          ? CartProductActions.blockReasonForFamilyLine
          : CartProductActions.blockReason)(
        part: part,
        profile: widget.viewer,
        cart: widget.cart,
      );
      if (reason != null) return '${part.nombre} · $reason';
      final current = CartProductActions.lineFor(part, widget.cart);
      if (current != null && current.quantity > part.stockForSale) {
        return 'Ajusta la cantidad de ${part.nombre} en tu bolsa para continuar.';
      }
    }
    if (campaign.opensCombo &&
        _comboCount > widget.cart.maxPromoCombos(campaign, widget.parts)) {
      return 'El stock disponible no alcanza para esta cantidad de combos.';
    }
    return null;
  }

  void _add() {
    if (_added || _blockReason() != null) return;
    final campaign = widget.campaign;
    final added = campaign.opensCombo
        ? widget.cart.setPromoCombo(campaign, widget.parts, _comboCount)
        : widget.cart.includePromoProducts(
            importerId: widget.campaign.importadorId!.trim(),
            campaignId: widget.campaign.id,
            parts: widget.parts,
          );
    if (added) setState(() => _added = true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.cart,
        builder: (context, _) {
          final added =
              _added && widget.cart.accountRevision == _accountRevision;
          final blocked = added ? null : _blockReason();
          final combo = widget.campaign.opensCombo;
          final maxCombos = combo
              ? widget.cart.maxPromoCombos(widget.campaign, widget.parts)
              : 0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (combo && !added)
                Row(
                  children: [
                    const Expanded(child: Text('Cantidad de combos')),
                    IconButton(
                      tooltip: 'Reducir combos',
                      onPressed: _comboCount > 1
                          ? () => setState(() => _comboCount--)
                          : null,
                      icon: const LucideIcon(LucideGlyph.minus, size: 16),
                    ),
                    Text('$_comboCount'),
                    IconButton(
                      tooltip: 'Aumentar combos',
                      onPressed: _comboCount < maxCombos
                          ? () => setState(() => _comboCount++)
                          : null,
                      icon: const LucideIcon(LucideGlyph.plus, size: 16),
                    ),
                  ],
                ),
              Semantics(
                liveRegion: true,
                child: Text(
                  added
                      ? 'Promoción añadida a tu bolsa.'
                      : blocked ??
                          (combo
                              ? 'Cada combo incluye ${widget.campaign.productQuantities.values.fold<int>(0, (sum, units) => sum + units)} unidades.'
                              : 'Se agrega el mínimo de cada producto. Si ya tienes más unidades, se conservan.'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: added
                    ? () => Navigator.pop<PromoProductsDestination>(
                          context,
                          (part: null, openBag: true),
                        )
                    : blocked == null
                        ? _add
                        : null,
                icon: const LucideIcon(LucideGlyph.handbag, size: 18),
                label: Text(added
                    ? 'Ver bolsa'
                    : combo || widget.campaign.hasProductDiscount
                        ? 'Agregar combo a la bolsa'
                        : 'Agregar todos a la bolsa'),
              ),
            ],
          );
        },
      );
}

class _PromoComboTotalCard extends StatelessWidget {
  const _PromoComboTotalCard({required this.totalUsd});

  final double totalUsd;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.brandContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Monto promocional del combo',
            style: TextStyle(
              color: theme.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${totalUsd.toStringAsFixed(2)} USD',
            style: TextStyle(
              color: theme.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'Precio fijo en divisas definido por la promoción.',
            style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}

class _PromoProductPickTile extends StatelessWidget {
  const _PromoProductPickTile({
    required this.part,
    required this.onTap,
    this.unitsPerCombo,
  });

  final PartModel part;
  final VoidCallback onTap;
  final int? unitsPerCombo;

  @override
  Widget build(BuildContext context) {
    final sku = (part.sku ?? '').trim();
    final cover = part.coverImageUrl?.trim();

    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: cover != null && cover.isNotEmpty
                      ? Image.network(
                          cover,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _thumbPlaceholder(),
                        )
                      : _thumbPlaceholder(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      part.nombre,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        height: 1.25,
                      ),
                    ),
                    if (sku.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        'SKU $sku',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    CatalogProductPriceDisplay(
                      listPriceUsd: part.precio,
                      salePriceUsd: part.publishedSalePriceUsd,
                      quantity: unitsPerCombo ?? part.minOrderQtyEffective,
                      ownerPagoSoloDivisas: part.ownerPagoSoloDivisas,
                      discountRules: unitsPerCombo == null
                          ? part.discountRules
                          : (Map<String, dynamic>.of(
                              part.discountRules ?? const {})
                            ..remove('volume_tiers')),
                      campaignDiscountPercent:
                          part.activeCampaignDiscountPercent,
                      catalogGrid: true,
                      compact: true,
                      showPromotionChips: true,
                    ),
                    const SizedBox(height: 3),
                    Text(
                        unitsPerCombo == null
                            ? part.minOrderQtyLabelEs
                            : '$unitsPerCombo uds. por combo',
                        style: Theme.of(context).textTheme.bodySmall),
                    if (EnvioPolitica.muestraBadge(part.ownerEnvioTipo)) ...[
                      const SizedBox(height: 6),
                      EnvioPoliticaBadge(
                        tipo: part.ownerEnvioTipo,
                        compact: true,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const MaterialLucideIcon(
                Icons.chevron_right_rounded,
                color: AppColors.brand,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _thumbPlaceholder() {
    return ColoredBox(
      color: AppColors.fieldFill,
      child: MaterialLucideIcon(
        Icons.precision_manufacturing_outlined,
        color: AppColors.textSecondary.withOpacity(0.55),
        size: 28,
      ),
    );
  }
}
