import '../catalog/combined_minimum.dart';
import 'cart_service.dart';

class CartCombinedMinimum {
  const CartCombinedMinimum({
    required this.ownerId,
    required this.rule,
    required this.units,
    this.isVariantFamily = false,
  });

  final String ownerId;
  final CombinedMinimum rule;
  final int units;
  final bool isVariantFamily;

  bool get meets => units >= rule.units;
  int get missing => meets ? 0 : rule.units - units;

  /// Indicación consolidada en la bolsa (p. ej. «Mínimo combinado: 12 uds · 12 seleccionadas»).
  String get summaryLabel =>
      'Mínimo combinado: ${rule.units} uds · $units seleccionadas';

  /// Copy único del faltante de un mínimo compartido (selector y bolsa).
  static String missingLabel(int missing) => missing == 1
      ? 'Falta 1 unidad para el mínimo combinado'
      : 'Faltan $missing unidades para el mínimo combinado';

  static Iterable<CartCombinedMinimum> forLines(Iterable<CartLine> lines) {
    final groups = <(String, String), CartCombinedMinimum>{};
    for (final line in lines) {
      if (line.isCombo) continue;
      final owner = line.part.ownerId;
      if (owner == null || owner.isEmpty) continue;

      final explicit = line.part.combinedMinimum;
      if (explicit != null) {
        final key = (owner, 'group:${explicit.id}');
        final previous = groups[key];
        groups[key] = CartCombinedMinimum(
          ownerId: owner,
          rule: previous != null && previous.rule.units > explicit.units
              ? previous.rule
              : explicit,
          units: (previous?.units ?? 0) + line.quantity,
        );
        continue;
      }

      if (line.part.hasVariantFamily) {
        final supplierUnits = line.part.ownerMinOrderUnits;
        if (supplierUnits != null && supplierUnits >= 1) continue;
        final parent = line.part.parentSku!.trim().toLowerCase();
        var familyMin = line.part.minOrderQtyEffective;
        for (final sibling in line.part.variants) {
          if (sibling.minOrderQtyEffective > familyMin) {
            familyMin = sibling.minOrderQtyEffective;
          }
        }
        final key = (owner, 'family:$parent');
        final previous = groups[key];
        final resolvedMin = previous != null && previous.rule.units > familyMin
            ? previous.rule.units
            : familyMin;
        groups[key] = CartCombinedMinimum(
          ownerId: owner,
          rule: CombinedMinimum(
            id: 'family:$parent',
            name: previous?.rule.name ?? line.part.nombre,
            units: resolvedMin,
          ),
          units: (previous?.units ?? 0) + line.quantity,
          isVariantFamily: true,
        );
      }
    }
    return groups.values.where((group) => group.rule.units >= 2);
  }

  static bool meetsLines(Iterable<CartLine> lines) =>
      forLines(lines).every((group) => group.meets);
}
