import 'package:flutter/widgets.dart';

/// For small, bounded groups of cards. Each row sizes itself independently.
/// Pass [Expanded] children to keep the existing column widths and flex ratios.
class EqualHeightCardRow extends StatelessWidget {
  const EqualHeightCardRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
}
