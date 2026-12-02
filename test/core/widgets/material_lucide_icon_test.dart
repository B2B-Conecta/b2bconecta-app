import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';

void main() {
  testWidgets('uses Lucide for navigation, actions and selected states',
      (tester) async {
    final icons = {
      Icons.inventory_2_outlined: LucideGlyph.package,
      Icons.shopping_bag_outlined: LucideGlyph.handbag,
      Icons.receipt_long_outlined: LucideGlyph.receiptText,
      Icons.favorite: LucideGlyph.heartFilled,
      Icons.favorite_border: LucideGlyph.heart,
    };
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        appBar: AppBar(leading: const BackButton()),
        body: IconTheme(
          data: const IconThemeData(size: 18, color: Colors.blue),
          child: Wrap(
            children: [for (final icon in icons.keys) MaterialLucideIcon(icon)],
          ),
        ),
      ),
    ));

    for (final entry in icons.entries) {
      final svg = tester.widget<LucideIcon>(find.descendant(
        of: find.byIcon(entry.key),
        matching: find.byType(LucideIcon),
      ));
      expect(svg.glyph, entry.value);
      expect(svg.size, 18);
      expect(svg.color, Colors.blue);
    }
    final back = tester.widget<LucideIcon>(find.descendant(
      of: find.byType(BackButton),
      matching: find.byType(LucideIcon),
    ));
    expect(back.glyph, LucideGlyph.arrowLeft);
  });
}
