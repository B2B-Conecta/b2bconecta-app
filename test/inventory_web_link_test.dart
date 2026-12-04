import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/inventory/inventory_web_link.dart';

void main() {
  test('inventory handoff opens the browser on the matching environment', () {
    final urls = {
      'https://fzugzjcwdzcwfxgviltw.supabase.co': 'app.b2bconecta.com.ve',
      'https://kdrccmqcrruixuworlmz.supabase.co':
          'b2bconecta-app-git-dev-b2bconecta.vercel.app',
    };
    for (final entry in urls.entries) {
      final link = inventoryWebUrl(entry.key)!;
      expect(link.host, entry.value);
      expect(opensImporterInventory(link), isTrue);
    }
    expect(inventoryWebUrl('https://unconfigured.supabase.co'), isNull);
    expect(
      inventoryWebUrl(null, webOrigin: 'http://192.168.1.10:3001'),
      Uri.parse('http://192.168.1.10:3001/?vista=inventario'),
    );
    expect(opensImporterInventory(Uri.parse('/producto/1?vista=inventario')),
        isFalse);
  });
}
