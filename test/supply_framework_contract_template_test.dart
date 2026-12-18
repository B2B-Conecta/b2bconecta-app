import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/features/onboarding/supply_framework_contract_template.dart';

void main() {
  test('fingerprint changes when RIF changes', () {
    final a = SupplyFrameworkContractTemplate.fingerprint(
      businessName: 'Repuestos Delta C.A.',
      rif: 'J-123',
      actsOnOwnBehalf: false,
      representativeName: 'Ana Pérez',
      representativeTitle: 'presidenta',
    );
    final b = SupplyFrameworkContractTemplate.fingerprint(
      businessName: 'Repuestos Delta C.A.',
      rif: 'J-999',
      actsOnOwnBehalf: false,
      representativeName: 'Ana Pérez',
      representativeTitle: 'presidenta',
    );
    expect(a, isNot(b));
    expect(a, contains('cms-b2b-proveedores-v1.1-plantilla-registro'));
  });

  test('own-behalf party paragraph omits representative', () {
    final text = SupplyFrameworkContractTemplate.partiesParagraph(
      businessName: 'Juan Proveedor',
      rif: 'V-1',
      actsOnOwnBehalf: true,
    );
    expect(text, contains('que actúa en nombre propio'));
    expect(text, contains('Juan Proveedor, RIF V-1'));
    expect(text, isNot(contains('por medio de')));
    expect(text, contains(SupplyFrameworkContractTemplate.platformLegalName));
    expect(text, contains(SupplyFrameworkContractTemplate.platformRif));
    expect(text, contains('vende y factura la mercancía a B2B Conecta'));
  });

  test('representative party paragraph includes capacity', () {
    final text = SupplyFrameworkContractTemplate.partiesParagraph(
      businessName: 'Almacén XYZ C.A.',
      rif: 'J-508',
      actsOnOwnBehalf: false,
      representativeName: 'Luis Gómez',
      representativeTitle: 'gerente',
    );
    expect(text, contains('que actúa por medio de Luis Gómez, gerente'));
    expect(text, contains('Pedro José Gimeno Pueyo'));
  });

  test('body uses 2.1–2.3 and does not duplicate title or top-level 1–3 under clause 2', () {
    final body = SupplyFrameworkContractTemplate.bodyText(
      businessName: 'Demo Mayorista C.A.',
      rif: 'J-111',
      actsOnOwnBehalf: true,
      issuedAt: DateTime(2026, 12, 17),
    );
    expect(body, startsWith('1. Partes y objeto'));
    expect(body, isNot(contains(SupplyFrameworkContractTemplate.title)));
    expect(body, contains('2. Confirmación, facturación y despacho'));
    expect(body, contains('2.1 '));
    expect(body, contains('2.2 '));
    expect(body, contains('2.3 '));
    expect(body, contains('Anexo Comercial'));
    expect(body, contains('cinco (5) días hábiles'));
    expect(body, contains('5. Vigencia y cierre'));
    expect(body, contains('17/12/2026'));
    expect(body, isNot(contains('[razón social')));
    // No restart of top-level "1." / "2." / "3." as bare clause numbers under §2.
    final clause2Start = body.indexOf('2. Confirmación');
    final clause3Start = body.indexOf('3. Condiciones');
    final underTwo = body.substring(clause2Start, clause3Start);
    expect(underTwo.contains('\n1. '), isFalse);
    expect(RegExp(r'\n2\. [A-ZÁÉÍÓÚ]').hasMatch(underTwo), isFalse);
  });
}
