import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/notifications/web_push_environment.dart';
import '../catalog/product_share_link.dart';

const _inventoryDestination = 'inventario';

bool opensImporterInventory(Uri uri) =>
    (uri.path.isEmpty || uri.path == '/') &&
    uri.queryParameters['vista'] == _inventoryDestination;

Uri? inventoryWebUrl(String? supabaseUrl, {String webOrigin = ''}) {
  final origin = webOrigin.isNotEmpty
      ? webOrigin
      : switch (webPushEnvironmentFromSupabaseUrl(supabaseUrl)) {
          WebPushEnvironment.main => ProductShareLink.origin,
          WebPushEnvironment.dev => ProductShareLink.devOrigin,
          _ => '',
        };
  final url = Uri.tryParse(origin);
  if (url == null ||
      (url.scheme != 'https' && url.scheme != 'http') ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty) {
    return null;
  }
  return Uri(
    scheme: url.scheme,
    host: url.host,
    port: url.hasPort ? url.port : null,
    path: '/',
    queryParameters: const {'vista': _inventoryDestination},
  );
}

Future<void> openInventoryOnWeb(BuildContext context) async {
  final target = inventoryWebUrl(
    dotenv.isInitialized ? dotenv.env['NEXT_PUBLIC_SUPABASE_URL'] : null,
    webOrigin: const String.fromEnvironment('INVENTORY_WEB_ORIGIN'),
  );
  if (target != null) {
    try {
      if (await launchUrl(target, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Show the same feedback when a browser cannot be opened.
    }
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(target == null
        ? 'Este entorno no tiene un acceso web configurado.'
        : 'No pudimos abrir Inventario en el navegador.'),
  ));
}
