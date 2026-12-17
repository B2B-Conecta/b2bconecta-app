import 'package:flutter/widgets.dart';

import 'equal_height_card_row.dart';

/// Small groups of dashboard cards, sized to the tallest card in each row.
class AdminCardGrid extends StatelessWidget {
  const AdminCardGrid({
    super.key,
    required this.columns,
    required this.children,
    this.gap = 10,
  }) : assert(columns > 0);

  final int columns;
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var start = 0; start < children.length; start += columns) ...[
          if (start > 0) SizedBox(height: gap),
          if (columns == 1)
            children[start]
          else
            EqualHeightCardRow(
              children: [
                for (var col = 0; col < columns; col++) ...[
                  if (col > 0) SizedBox(width: gap),
                  if (start + col < children.length)
                    Expanded(child: children[start + col])
                  else
                    const Spacer(),
                ],
              ],
            ),
        ],
      ],
    );
  }
}
