import 'package:shared_preferences/shared_preferences.dart';

/// Control local: pop-up promocional como máximo 1 vez cada 24 h por campaña.
abstract final class PromoPopupFrequency {
  PromoPopupFrequency._();

  // v2: claves nuevas tras fallos previos que marcaban el pop-up sin mostrarlo.
  static const _prefix = 'promo_popup_shown_v2_';
  static const _dayMs = 24 * 60 * 60 * 1000;

  static String _key(String campaignId, String? profileId) {
    final profile = profileId?.trim() ?? '';
    return '$_prefix${profile.isEmpty ? '' : '${profile}_'}${campaignId.trim()}';
  }

  static Future<bool> shouldShow(String campaignId, {String? profileId}) async {
    final id = campaignId.trim();
    if (id.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt(_key(id, profileId));
    if (last == null) return true;
    return DateTime.now().millisecondsSinceEpoch - last >= _dayMs;
  }

  static Future<void> markShown(String campaignId, {String? profileId}) async {
    final id = campaignId.trim();
    if (id.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _key(id, profileId),
      DateTime.now().millisecondsSinceEpoch,
    );
  }
}
