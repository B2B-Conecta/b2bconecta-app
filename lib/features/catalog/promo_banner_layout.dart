import 'dart:math' as math;
import 'package:flutter/widgets.dart';

/// Proporciones oficiales de vallas (escritorio 7:1, móvil 3:1).
abstract final class PromoBannerSpec {
  static const double desktopAspect = 7;
  static const double mobileAspect = 3;

  /// Ancho a partir del cual se usa creativo y marco de escritorio.
  static const double breakpoint = 600;

  static const Size desktopRecommended = Size(2100, 300);
  static const Size mobileRecommended = Size(1500, 500);

  /// Marco de la valla en Inicio Web y en el editor de escritorio.
  static const double webFrameWidth = 1320;
  static const double webFrameHeight = 493;
  static const double webFrameAspect = webFrameWidth / webFrameHeight;
  static const Size webFrameSize = Size(webFrameWidth, webFrameHeight);

  /// Alto mínimo del recorte web: [desktopMinWidth] a [webFrameAspect].
  static const int webFrameMinHeight = 449;

  /// Mínimos tras el recorte (evita pixelado en pantallas densas).
  static const int desktopMinWidth = 1200;
  static const int desktopMinHeight = 171; // floor(1200 / 7)
  static const int mobileMinWidth = 1200;
  static const int mobileMinHeight = 400; // 1200 / 3

  static double aspectForWidth(double width) =>
      width < breakpoint ? mobileAspect : desktopAspect;

  static bool isMobileVariant(bool mobile) => mobile;

  static double aspectRatio({required bool mobile}) =>
      mobile ? mobileAspect : desktopAspect;

  static int minWidth({required bool mobile}) =>
      mobile ? mobileMinWidth : desktopMinWidth;

  static int minHeight({required bool mobile}) =>
      mobile ? mobileMinHeight : desktopMinHeight;

  static Size recommended({required bool mobile}) =>
      mobile ? mobileRecommended : desktopRecommended;

  static String guidanceLabel({required bool mobile}) {
    final size = recommended(mobile: mobile);
    final ratio = mobile ? '3:1' : '7:1';
    final slot = mobile ? 'Móvil' : 'Escritorio';
    return '$slot: ${size.width.toInt()} × ${size.height.toInt()} px ($ratio)';
  }
}

/// Creatividades para el diálogo central. Se mantienen separadas de las
/// proporciones panorámicas de las vallas del inicio.
abstract final class PromoPopupCreativeSpec {
  static const double desktopAspect = 3 / 2;
  static const double mobileAspect = 4 / 5;
  static const Size desktopRecommended = Size(1200, 800);
  static const Size mobileRecommended = Size(900, 1125);
  static const int desktopMinWidth = 900;
  static const int desktopMinHeight = 600;
  static const int mobileMinWidth = 720;
  static const int mobileMinHeight = 900;

  static double aspect({required bool mobile}) =>
      mobile ? mobileAspect : desktopAspect;

  static Size recommended({required bool mobile}) =>
      mobile ? mobileRecommended : desktopRecommended;

  static int minWidth({required bool mobile}) =>
      mobile ? mobileMinWidth : desktopMinWidth;

  static int minHeight({required bool mobile}) =>
      mobile ? mobileMinHeight : desktopMinHeight;

  static String guidanceLabel({required bool mobile}) {
    final size = recommended(mobile: mobile);
    final ratio = mobile ? '4:5' : '3:2';
    final slot = mobile ? 'Pop-up móvil' : 'Pop-up escritorio';
    return '$slot: ${size.width.toInt()} × ${size.height.toInt()} px ($ratio)';
  }
}

/// Marco del carrusel: proporción fija según el ancho disponible.
Size promoBannerFrameSize(double availableWidth) {
  final width = availableWidth.isFinite && availableWidth > 0
      ? availableWidth
      : PromoBannerSpec.breakpoint;
  final ratio = PromoBannerSpec.aspectForWidth(width);
  final maxHeight = width < PromoBannerSpec.breakpoint ? 180.0 : 220.0;
  final framedWidth = math.min(width, maxHeight * ratio);
  return Size(framedWidth, framedWidth / ratio);
}

/// Compat: conserva la firma antigua usada en tests legacy.
Size promoBannerImageSize(double availableWidth, double aspectRatio) {
  final ratio =
      aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : PromoBannerSpec.mobileAspect;
  final maxHeight =
      availableWidth < PromoBannerSpec.breakpoint ? 180.0 : 220.0;
  final width = math.min(availableWidth, maxHeight * ratio);
  return Size(width, width / ratio);
}

/// Comprueba que el recorte cumple el mínimo de resolución.
String? promoBannerResolutionError({
  required int width,
  required int height,
  required bool mobile,
  int? minWidth,
  int? minHeight,
  Size? recommended,
}) {
  final minW = minWidth ?? PromoBannerSpec.minWidth(mobile: mobile);
  final minH = minHeight ?? PromoBannerSpec.minHeight(mobile: mobile);
  if (width < minW || height < minH) {
    final slot = mobile ? 'móvil' : 'escritorio';
    final size = recommended ?? PromoBannerSpec.recommended(mobile: mobile);
    return 'La imagen $slot queda en $width×$height px. '
        'Use al menos $minW×${minH}px (recomendado '
        '${size.width.toInt()}×${size.height.toInt()}).';
  }
  return null;
}
