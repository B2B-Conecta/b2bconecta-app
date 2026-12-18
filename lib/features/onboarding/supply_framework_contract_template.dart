/// Contrato Marco de Suministro B2B — plantilla de registro (proveedores).
///
/// Fuente oficial:
/// `assets/legal/Contrato_Marco_B2B_Conecta_Proveedores_Plantilla_Registro.pdf`
///
/// Los corchetes de la plantilla se rellenan con datos del alta Mayorista.
/// Identificador interno: [templateVersion].
abstract final class SupplyFrameworkContractTemplate {
  /// Versión interna guardada en cada aceptación.
  static const templateVersion = 'cms-b2b-proveedores-v1.1-plantilla-registro';

  static const title = 'Contrato marco de suministro B2B';

  static const platformLegalName = 'B2B Conecta, C.A.';
  static const platformRif = 'J508513835';
  static const platformRepresentativeName = 'Pedro José Gimeno Pueyo';
  static const platformRepresentativeTitle = 'presidente';

  static const assetPathPlantillaRegistro =
      'assets/legal/Contrato_Marco_B2B_Conecta_Proveedores_Plantilla_Registro.pdf';
  static const assetPath =
      'assets/legal/Contrato_Marco_B2B_Conecta_Proveedores.pdf';
  static const logoAssetPath = 'assets/logo-b2b-conecta-color.png';

  /// Huella de los datos que invalidan una generación previa.
  static String fingerprint({
    required String businessName,
    required String rif,
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
  }) {
    final parts = <String>[
      templateVersion,
      businessName.trim().toLowerCase(),
      rif.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ''),
      actsOnOwnBehalf ? 'own' : 'rep',
      if (!actsOnOwnBehalf) ...[
        (representativeName ?? '').trim().toLowerCase(),
        (representativeTitle ?? '').trim().toLowerCase(),
      ],
    ];
    return parts.join('|');
  }

  /// Cláusula 1 — actuación del Proveedor (relleno de corchetes).
  static String providerCapacityClause({
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
  }) {
    if (actsOnOwnBehalf) {
      return 'que actúa en nombre propio';
    }
    final rep = (representativeName ?? '').trim();
    final title = (representativeTitle ?? '').trim();
    if (title.isEmpty) {
      return 'que actúa por medio de $rep';
    }
    return 'que actúa por medio de $rep, $title';
  }

  /// Párrafo de partes (cláusula 1) con datos del registro.
  static String partiesParagraph({
    required String businessName,
    required String rif,
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
  }) {
    final provider = businessName.trim();
    final providerRif = rif.trim().toUpperCase();
    final capacity = providerCapacityClause(
      actsOnOwnBehalf: actsOnOwnBehalf,
      representativeName: representativeName,
      representativeTitle: representativeTitle,
    );
    return '$platformLegalName, RIF $platformRif, representada por '
        '$platformRepresentativeName, $platformRepresentativeTitle, y '
        '$provider, RIF $providerRif, $capacity, en adelante el Proveedor, '
        'acuerdan el suministro de mercancía para pedidos gestionados por '
        'B2B Conecta. El Proveedor vende y factura la mercancía a B2B Conecta.';
  }

  static String providerSignatoryLabel({
    required String businessName,
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
  }) {
    if (actsOnOwnBehalf) {
      final name = businessName.trim();
      return name.isEmpty ? 'En nombre propio' : '$name (en nombre propio)';
    }
    final rep = (representativeName ?? '').trim();
    final title = (representativeTitle ?? '').trim();
    if (title.isEmpty) return rep;
    return '$rep, $title';
  }

  static String formatIssueDate(DateTime when) =>
      '${when.day.toString().padLeft(2, '0')}/'
      '${when.month.toString().padLeft(2, '0')}/'
      '${when.year}';

  /// Cláusulas estructuradas (misma jerarquía visual que la plantilla PDF).
  ///
  /// Los puntos bajo la cláusula 2 usan 2.1 / 2.2 / 2.3 (en la plantilla Word
  /// aparecen como 1./2./3. anidados; aquí se evita la duplicidad con 1.–5.).
  static List<SupplyFrameworkContractClause> clauses({
    required String businessName,
    required String rif,
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
  }) {
    final parties = partiesParagraph(
      businessName: businessName,
      rif: rif,
      actsOnOwnBehalf: actsOnOwnBehalf,
      representativeName: representativeName,
      representativeTitle: representativeTitle,
    );

    return [
      SupplyFrameworkContractClause(
        number: '1',
        heading: 'Partes y objeto',
        paragraphs: [parties],
      ),
      SupplyFrameworkContractClause(
        number: '2',
        heading: 'Confirmación, facturación y despacho',
        paragraphs: const [],
        subClauses: const [
          SupplyFrameworkContractSubClause(
            number: '2.1',
            text:
                'B2B Conecta solicita al Proveedor que confirme la mercancía, '
                'las cantidades disponibles y el precio acordado. Confirmadas '
                'esas condiciones, el Proveedor emite la factura a nombre de '
                'B2B Conecta.',
          ),
          SupplyFrameworkContractSubClause(
            number: '2.2',
            text:
                'B2B Conecta paga directamente al Proveedor el importe '
                'facturado en el momento acordado para cada pedido. B2B Conecta '
                'asigna el transportista para retirar la mercancía del almacén '
                'del Proveedor conforme a las condiciones acordadas para ese '
                'pedido.',
          ),
          SupplyFrameworkContractSubClause(
            number: '2.3',
            text:
                'El Proveedor prepara y embala la mercancía y la entrega al '
                'transportista designado en el punto convenido. Ambas partes '
                'registran la entrega y cualquier incidencia por el canal '
                'habilitado. Ante faltantes o sustituciones, el Proveedor '
                'informa a B2B Conecta para que coordine y registre la '
                'aceptación del cambio antes de continuar.',
          ),
        ],
      ),
      const SupplyFrameworkContractClause(
        number: '3',
        heading: 'Condiciones de suministro',
        paragraphs: [
          'El Proveedor mantiene actualizados sus datos de producto y '
              'disponibilidad, y responde por la procedencia, conformidad y '
              'garantía de la mercancía suministrada. Los precios de '
              'suministro, mínimos, descuentos al contado y demás beneficios '
              'acordados constarán en el Anexo Comercial aceptado por ambas '
              'partes.',
          'El Proveedor deberá notificar por escrito a B2B Conecta cualquier '
              'ajuste de cantidades disponibles o precios de suministro con al '
              'menos cinco (5) días hábiles de antelación a la fecha propuesta '
              'para su aplicación. B2B Conecta actualizará la plataforma '
              'conforme a los cambios notificados.',
        ],
      ),
      const SupplyFrameworkContractClause(
        number: '4',
        heading: 'Coordinación y confidencialidad',
        paragraphs: [
          'El Proveedor comunicará a B2B Conecta los cambios, reclamos y '
              'devoluciones vinculados a los pedidos de este contrato. Las '
              'partes conservarán la trazabilidad de las operaciones en el '
              'canal habilitado y limitarán el uso de los datos comerciales y '
              'personales a la ejecución del suministro. El Proveedor se '
              'abstendrá de desviar pedidos vinculados al canal.',
        ],
      ),
      const SupplyFrameworkContractClause(
        number: '5',
        heading: 'Vigencia y cierre',
        paragraphs: [
          'El contrato tendrá vigencia indefinida desde su firma o aceptación '
              'electrónica registrada. Cualquiera de las partes podrá '
              'terminarlo con aviso escrito de 30 días. B2B Conecta podrá '
              'suspender nuevos pedidos ante incumplimiento o pausar el '
              'catálogo si el Proveedor rechaza una nueva versión. Las partes '
              'atenderán los pedidos confirmados, reclamos y saldos pendientes '
              'conforme a las condiciones aplicables antes del cierre.',
        ],
      ),
    ];
  }

  static SupplyFrameworkContractSignatureBlock signatureBlock({
    required String businessName,
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
    DateTime? issuedAt,
  }) {
    final when = issuedAt ?? DateTime.now();
    return SupplyFrameworkContractSignatureBlock(
      placeAndDate:
          'Venezuela, ${formatIssueDate(when)} (aceptación electrónica en registro B2B Conecta)',
      providerSignatory: providerSignatoryLabel(
        businessName: businessName,
        actsOnOwnBehalf: actsOnOwnBehalf,
        representativeName: representativeName,
        representativeTitle: representativeTitle,
      ),
    );
  }

  /// Texto plano para vista previa / huella de aceptación (sin título duplicado).
  static String bodyText({
    required String businessName,
    required String rif,
    required bool actsOnOwnBehalf,
    String? representativeName,
    String? representativeTitle,
    DateTime? issuedAt,
  }) {
    final buffer = StringBuffer();
    for (final clause in clauses(
      businessName: businessName,
      rif: rif,
      actsOnOwnBehalf: actsOnOwnBehalf,
      representativeName: representativeName,
      representativeTitle: representativeTitle,
    )) {
      buffer.writeln('${clause.number}. ${clause.heading}');
      for (final p in clause.paragraphs) {
        buffer.writeln(p);
      }
      for (final sub in clause.subClauses) {
        buffer.writeln('${sub.number} ${sub.text}');
      }
      buffer.writeln();
    }

    final sig = signatureBlock(
      businessName: businessName,
      actsOnOwnBehalf: actsOnOwnBehalf,
      representativeName: representativeName,
      representativeTitle: representativeTitle,
      issuedAt: issuedAt,
    );
    buffer.writeln('Lugar y fecha: ${sig.placeAndDate}');
    buffer.writeln('Por $platformLegalName');
    buffer.writeln(
      '$platformRepresentativeName, $platformRepresentativeTitle',
    );
    buffer.writeln('Firma: aceptación electrónica registrada en la plataforma');
    buffer.writeln();
    buffer.writeln('Por el Proveedor');
    buffer.writeln('Nombre y cargo: ${sig.providerSignatory}');
    buffer.writeln(
      'Firma: aceptación electrónica en el registro '
      '(plantilla $templateVersion)',
    );
    return buffer.toString().trimRight();
  }
}

class SupplyFrameworkContractClause {
  const SupplyFrameworkContractClause({
    required this.number,
    required this.heading,
    this.paragraphs = const [],
    this.subClauses = const [],
  });

  final String number;
  final String heading;
  final List<String> paragraphs;
  final List<SupplyFrameworkContractSubClause> subClauses;
}

class SupplyFrameworkContractSubClause {
  const SupplyFrameworkContractSubClause({
    required this.number,
    required this.text,
  });

  final String number;
  final String text;
}

class SupplyFrameworkContractSignatureBlock {
  const SupplyFrameworkContractSignatureBlock({
    required this.placeAndDate,
    required this.providerSignatory,
  });

  final String placeAndDate;
  final String providerSignatory;
}
