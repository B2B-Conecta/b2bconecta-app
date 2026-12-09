import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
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
      Icons.lock_outlined: LucideGlyph.lockKeyhole,
      Icons.email_outlined: LucideGlyph.mail,
      Icons.chat_bubble_outline: LucideGlyph.messageCircle,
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

  testWidgets('keeps compact glyphs centered in larger slots', (tester) async {
    const fieldKey = ValueKey('password-field');
    const thumbnailKey = ValueKey('thumbnail');
    const buttonKey = ValueKey('quantity-button');
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: Column(children: [
          const TextField(
            key: fieldKey,
            decoration: InputDecoration(
              prefixIcon: LucideIcon(LucideGlyph.lockKeyhole, size: 17),
            ),
          ),
          const SizedBox.square(
            key: thumbnailKey,
            dimension: 64,
            child: MaterialLucideIcon(Icons.image_outlined, size: 20),
          ),
          SizedBox.square(
            dimension: 48,
            child: IconButton(
              key: buttonKey,
              tooltip: 'Más unidades',
              onPressed: () => taps++,
              icon: const MaterialLucideIcon(Icons.add, size: 16),
            ),
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    Finder svgIn(Key key) => find.descendant(
          of: find.byKey(key),
          matching: find.byType(SvgPicture),
        );

    expect(tester.getSize(svgIn(fieldKey)), const Size.square(17));
    expect(tester.getSize(svgIn(thumbnailKey)), const Size.square(20));
    expect(tester.getCenter(svgIn(thumbnailKey)),
        tester.getCenter(find.byKey(thumbnailKey)));
    expect(tester.getSize(svgIn(buttonKey)), const Size.square(16));
    expect(tester.getSize(find.byKey(buttonKey)), const Size.square(48));
    await tester
        .tapAt(tester.getCenter(find.byKey(buttonKey)) + const Offset(18, 0));
    expect(taps, 1);
  });
}
