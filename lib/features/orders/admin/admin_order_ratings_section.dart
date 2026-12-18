import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/orders/admin/transaction_request_admin_sections.dart';
import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';
import 'package:motolink_pro_app/features/reputation/order_rating_eligibility.dart';

/// Una fila por relación de valoración (proveedor ↔ tienda), no por partida.
class AdminOrderRatingsSection extends StatelessWidget {
  const AdminOrderRatingsSection({
    super.key,
    required this.lines,
    this.onMutated,
  });

  final List<TransactionRequestModel> lines;
  final VoidCallback? onMutated;

  /// Ancla por (importador, aliado): prioriza la línea ya valorada.
  static List<TransactionRequestModel> ratingAnchors(
    List<TransactionRequestModel> lines,
  ) {
    final byKey = <String, List<TransactionRequestModel>>{};
    for (final line in lines) {
      final eligible = lineaElegibleValoracionAliado(line) ||
          lineaElegibleValoracionImportador(line) ||
          line.aliadoExperienceSubmittedAt != null;
      if (!eligible) continue;
      final key = '${line.ownerId.trim()}|${line.aliadoId.trim()}';
      (byKey[key] ??= []).add(line);
    }
    final anchors = <TransactionRequestModel>[];
    for (final siblings in byKey.values) {
      siblings.sort((a, b) => a.id.compareTo(b.id));
      final withExp = siblings.where(
        (l) => l.aliadoExperienceSubmittedAt != null,
      );
      anchors.add(withExp.isNotEmpty ? withExp.first : siblings.first);
    }
    anchors.sort((a, b) {
      final an = a.ownerBusinessName?.trim() ?? a.ownerId;
      final bn = b.ownerBusinessName?.trim() ?? b.ownerId;
      final byName = an.toLowerCase().compareTo(bn.toLowerCase());
      if (byName != 0) return byName;
      return a.id.compareTo(b.id);
    });
    return anchors;
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final anchors = ratingAnchors(lines);
    if (anchors.isEmpty) return const SizedBox.shrink();
    final multiProvider = anchors.map((a) => a.ownerId.trim()).toSet().length > 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < anchors.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          if (multiProvider) ...[
            Text(
              anchors[i].ownerBusinessName?.trim().isNotEmpty == true
                  ? anchors[i].ownerBusinessName!.trim()
                  : 'Proveedor',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: theme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
          ],
          if (anchors[i].aliadoExperienceSubmittedAt != null ||
              lineaElegibleValoracionAliado(anchors[i])) ...[
            Text(
              'Minorista → Mayorista',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            TransactionRequestAliadoExperienceAdminSection(
              request: anchors[i],
              hideSectionTitle: true,
              onMutated: onMutated,
            ),
          ],
          if (lineaElegibleValoracionImportador(anchors[i]) ||
              anchors[i].aliadoExperienceSubmittedAt != null) ...[
            const SizedBox(height: 10),
            TransactionRequestImporterRatingAdminSection(
              request: anchors[i],
              onMutated: onMutated,
              titleOverride: 'Mayorista → Minorista',
            ),
          ],
        ],
      ],
    );
  }
}
