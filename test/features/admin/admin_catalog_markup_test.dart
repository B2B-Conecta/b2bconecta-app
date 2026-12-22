import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/b2b_data_table_shell.dart';
import 'package:motolink_pro_app/features/admin/admin_catalog_markup_card.dart';
import 'package:motolink_pro_app/features/admin/admin_settings_hub.dart';
import 'package:motolink_pro_app/features/admin/admin_settings_tab.dart';
import 'package:motolink_pro_app/features/admin/catalog_publication_markup_service.dart';
import 'package:motolink_pro_app/features/catalog/part_model.dart';
import 'package:motolink_pro_app/features/commissions/admin_tasa_bcv_card.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import/catalog_import_mapping.dart';
import 'package:motolink_pro_app/features/inventory/catalog_import_validator.dart';
import 'package:motolink_pro_app/features/inventory/excel_catalog_service.dart';
import 'package:motolink_pro_app/features/profile/importer_platform_catalog_commercial_card.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

void main() {
  Widget wrap(Widget child, {bool dark = false, double width = 1000}) {
    final base = dark ? ThemeData.dark() : ThemeData.light();
    return MaterialApp(
      theme: base.copyWith(
        extensions: [
          dark ? B2BThemeExtension.dark : B2BThemeExtension.light,
        ],
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Center(
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );
  }

  group('Fórmula y validación de porcentaje de publicación', () {
    test('6) calcula precio publicado preservando precio base', () {
      expect(computeCatalogPublishedPriceUsd(100, 0), 100);
      expect(computeCatalogPublishedPriceUsd(40, 25), 50);
      expect(computeCatalogPublishedPriceUsd(12.5, 10), 13.75);

      const part = PartModel(
        id: 'p1',
        nombre: 'Aceite 4T',
        precio: 40.0,
        stock: 10,
        ownerCatalogPublishAsPlatform: true,
        ownerPlatformCatalogMarkupPct: 25.0,
      );
      expect(part.precio, 40.0);
      expect(part.publishedListPriceUsd, 50.0);
    });

    test('5) valida rangos 0..500 y rechaza porcentajes inválidos', () {
      expect(validateCatalogMarkupPctInput('0').value, 0);
      expect(validateCatalogMarkupPctInput('12,5').value, 12.5);
      expect(validateCatalogMarkupPctInput('500').value, 500);
      expect(validateCatalogMarkupPctInput('').error, isNotNull);
      expect(validateCatalogMarkupPctInput('-1').error, isNotNull);
      expect(validateCatalogMarkupPctInput('501').error, isNotNull);
      expect(validateCatalogMarkupPctInput('abc').error, isNotNull);
    });
  });

  group('Carga masiva CSV/XLSX', () {
    test('4) plantilla omite columna por defecto y la incluye cuando Admin la habilita',
        () {
      final defaultHeaders = ExcelCatalogService.headersForExport();
      expect(
        defaultHeaders.contains(ExcelCatalogService.publishMarkupHeader),
        isFalse,
      );

      final enabledHeaders = ExcelCatalogService.headersForExport(
        includePublishMarkup: true,
      );
      expect(
        enabledHeaders.contains(ExcelCatalogService.publishMarkupHeader),
        isTrue,
      );

      final csvDisabled = utf8.decode(
        ExcelCatalogService.buildCsvTemplateBytes(),
      );
      expect(csvDisabled.contains('porcentaje_publicacion'), isFalse);

      final csvEnabled = utf8.decode(
        ExcelCatalogService.buildCsvTemplateBytes(
          includePublishMarkup: true,
          effectivePublishMarkupPct: 15,
        ),
      );
      expect(csvEnabled.contains('porcentaje_publicacion'), isTrue);
      expect(csvEnabled.trim().endsWith(',15'), isTrue);
    });

    test('5) validador rechaza porcentaje inválido y sanea custom_fields preservando precio base',
        () {
      const mapping = CatalogImportMapping(
        file: CatalogImportFileMeta(
          name: 'test.csv',
          format: CatalogImportFileFormat.csv,
        ),
        columnMap: {
          'sku': CatalogImportColumnBinding(source: 'sku'),
          'name': CatalogImportColumnBinding(source: 'nombre'),
          'price_usd': CatalogImportColumnBinding(source: 'precio'),
          'stock': CatalogImportColumnBinding(source: 'stock'),
          'publish_markup_pct': CatalogImportColumnBinding(
            source: 'porcentaje_publicacion',
          ),
        },
        customFieldsMap: {
          'publish_markup_pct': CatalogImportColumnBinding(
            source: 'porcentaje_publicacion',
          ),
        },
        options: CatalogImportOptions(),
      );

      final rowValid = CatalogImportValidator.mapRawRow(
        rowIndex: 2,
        rawByHeader: const {
          'sku': 'SKU-1',
          'nombre': 'Filtro',
          'precio': '20.00',
          'stock': '5',
          'porcentaje_publicacion': '15',
        },
        mapping: mapping,
      )!;
      final rowInvalid = CatalogImportValidator.mapRawRow(
        rowIndex: 3,
        rawByHeader: const {
          'sku': 'SKU-2',
          'nombre': 'Bujía',
          'precio': '10.00',
          'stock': '5',
          'porcentaje_publicacion': '999',
        },
        mapping: mapping,
      )!;
      final rowEmpty = CatalogImportValidator.mapRawRow(
        rowIndex: 4,
        rawByHeader: const {
          'sku': 'SKU-3',
          'nombre': 'Cadena',
          'precio': '30.00',
          'stock': '5',
          'porcentaje_publicacion': '',
        },
        mapping: mapping,
      )!;

      final batch = CatalogImportValidator.validateBatch([
        rowValid,
        rowInvalid,
        rowEmpty,
      ]);

      expect(batch.validRows.length, 2);
      expect(batch.validRows.first.priceUsd, 20.0);
      final rpcJson = batch.validRows.first.toRpcJson();
      expect(rpcJson['price_usd'], 20.0);
      expect(rpcJson['custom_fields'], isNull);

      expect(batch.errors.length, 1);
      expect(batch.errors.first.code, 'INVALID_PUBLISH_MARKUP_PCT');
    });
  });

  group('AdminCatalogMarkupCard', () {
    testWidgets(
      '1 & 2) Admin edita proveedor, restablece al global y muestra vista previa compacta',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var settings = CatalogMarkupSettings(
          globalDefaultPct: 10,
          globalUpdatedAt: DateTime.utc(2026, 12, 21, 14, 0),
          globalUpdatedByName: 'Admin Principal',
          suppliers: const [
            SupplierCatalogMarkupEntry(
              id: 'imp-1',
              businessName: 'Importadora Alfa',
              catalogPublishAsPlatform: true,
              effectivePct: 10,
              overridePct: null,
              bulkColumnEnabled: false,
            ),
          ],
          recentAudit: [
            CatalogMarkupAuditEntry(
              id: 'aud-1',
              scope: 'global',
              action: 'set_global',
              previousPct: 0,
              newPct: 10,
              changedByName: 'Admin Principal',
              changedAt: DateTime.utc(2026, 12, 21, 14, 0),
            ),
          ],
        );

        await tester.pumpWidget(
          wrap(
            AdminCatalogMarkupCard(
              canEdit: true,
              loadSettings: () async => settings,
              saveGlobalDefault: (pct) async {
                settings = CatalogMarkupSettings(
                  globalDefaultPct: pct,
                  suppliers: [
                    for (final s in settings.suppliers)
                      SupplierCatalogMarkupEntry(
                        id: s.id,
                        businessName: s.businessName,
                        catalogPublishAsPlatform: s.catalogPublishAsPlatform,
                        effectivePct: s.overridePct ?? pct,
                        overridePct: s.overridePct,
                        bulkColumnEnabled: s.bulkColumnEnabled,
                      ),
                  ],
                  recentAudit: settings.recentAudit,
                );
              },
              saveSupplierOverride: (id, overridePct) async {
                settings = CatalogMarkupSettings(
                  globalDefaultPct: settings.globalDefaultPct,
                  suppliers: [
                    for (final s in settings.suppliers)
                      s.id == id
                          ? SupplierCatalogMarkupEntry(
                              id: s.id,
                              businessName: s.businessName,
                              catalogPublishAsPlatform:
                                  s.catalogPublishAsPlatform,
                              effectivePct:
                                  overridePct ?? settings.globalDefaultPct,
                              overridePct: overridePct,
                              bulkColumnEnabled: s.bulkColumnEnabled,
                            )
                          : s,
                  ],
                  recentAudit: settings.recentAudit,
                );
              },
              toggleBulkColumn: (id, enabled) async {
                settings = CatalogMarkupSettings(
                  globalDefaultPct: settings.globalDefaultPct,
                  suppliers: [
                    for (final s in settings.suppliers)
                      s.id == id
                          ? SupplierCatalogMarkupEntry(
                              id: s.id,
                              businessName: s.businessName,
                              catalogPublishAsPlatform:
                                  s.catalogPublishAsPlatform,
                              effectivePct: s.effectivePct,
                              overridePct: s.overridePct,
                              bulkColumnEnabled: enabled,
                            )
                          : s,
                  ],
                  recentAudit: settings.recentAudit,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Importadora Alfa'), findsOneWidget);
        expect(find.text('Usa global'), findsOneWidget);
        expect(find.text('Base 100 USD → 110 USD'), findsOneWidget);
        expect(find.byType(B2bDataTableHeader), findsOneWidget);

        // Editar porcentaje del proveedor -> 25%
        await tester.tap(find.byKey(const ValueKey('supplier_edit_btn_imp-1')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.byType(TextField),
          ),
          '25',
        );
        await tester.tap(find.text('Guardar porcentaje'));
        await tester.pumpAndSettle();

        expect(find.text('Personalizado'), findsOneWidget);
        expect(find.text('25%'), findsOneWidget);
        expect(find.text('Base 100 USD → 125 USD'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('supplier_reset_btn_imp-1')),
          findsOneWidget,
        );

        // Restablecer al valor global -> 10%
        await tester.tap(
          find.byKey(const ValueKey('supplier_reset_btn_imp-1')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restablecer'));
        await tester.pumpAndSettle();

        expect(find.text('Usa global'), findsOneWidget);
        expect(find.text('Base 100 USD → 110 USD'), findsOneWidget);
      },
    );

    testWidgets(
      'búsqueda, filtros Todos/Personalizados/Usan global y estado vacío con limpiar filtros',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const settings = CatalogMarkupSettings(
          globalDefaultPct: 15,
          suppliers: [
            SupplierCatalogMarkupEntry(
              id: 'imp-1',
              businessName: 'Repuestos Delta',
              catalogPublishAsPlatform: false,
              effectivePct: 15,
              overridePct: null,
              bulkColumnEnabled: false,
            ),
            SupplierCatalogMarkupEntry(
              id: 'imp-2',
              businessName: 'Distribuidora Omega',
              catalogPublishAsPlatform: true,
              effectivePct: 25,
              overridePct: 25,
              bulkColumnEnabled: true,
            ),
            SupplierCatalogMarkupEntry(
              id: 'imp-3',
              businessName: 'Motopartes Los Teques',
              catalogPublishAsPlatform: false,
              effectivePct: 15,
              overridePct: null,
              bulkColumnEnabled: false,
            ),
          ],
        );

        await tester.pumpWidget(
          wrap(
            AdminCatalogMarkupCard(
              canEdit: true,
              loadSettings: () async => settings,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('3 proveedores'), findsOneWidget);
        expect(find.text('Todos (3)'), findsOneWidget);
        expect(find.text('Personalizados (1)'), findsOneWidget);
        expect(find.text('Usan global (2)'), findsOneWidget);

        // Filtrar solo Personalizados
        await tester.tap(find.text('Personalizados (1)'));
        await tester.pumpAndSettle();
        expect(find.text('1 de 3 proveedores'), findsOneWidget);
        expect(find.text('Distribuidora Omega'), findsOneWidget);
        expect(find.text('Repuestos Delta'), findsNothing);

        // Filtrar solo Usan global
        await tester.tap(find.text('Usan global (2)'));
        await tester.pumpAndSettle();
        expect(find.text('2 de 3 proveedores'), findsOneWidget);
        expect(find.text('Repuestos Delta'), findsOneWidget);
        expect(find.text('Motopartes Los Teques'), findsOneWidget);
        expect(find.text('Distribuidora Omega'), findsNothing);

        // Buscar por nombre dentro de Usan global
        await tester.enterText(find.byType(TextField), 'Delta');
        await tester.pumpAndSettle();
        expect(find.text('1 de 3 proveedores'), findsOneWidget);
        expect(find.text('Repuestos Delta'), findsOneWidget);
        expect(find.text('Motopartes Los Teques'), findsNothing);

        // Búsqueda sin coincidencias -> estado vacío útil + Limpiar filtros
        await tester.enterText(find.byType(TextField), 'Inexistente');
        await tester.pumpAndSettle();
        expect(
          find.text('No se encontraron proveedores con esos filtros.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Limpiar filtros'));
        await tester.pumpAndSettle();

        expect(find.text('3 proveedores'), findsOneWidget);
        expect(find.text('Repuestos Delta'), findsOneWidget);
        expect(find.text('Distribuidora Omega'), findsOneWidget);
        expect(find.text('Motopartes Los Teques'), findsOneWidget);
      },
    );

    testWidgets(
      'interruptor de columna masiva actualiza solo la fila seleccionada sin afectar otras',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final toggledIds = <String>[];
        var settings = const CatalogMarkupSettings(
          globalDefaultPct: 10,
          suppliers: [
            SupplierCatalogMarkupEntry(
              id: 'imp-1',
              businessName: 'Proveedor Uno',
              catalogPublishAsPlatform: false,
              effectivePct: 10,
              bulkColumnEnabled: false,
            ),
            SupplierCatalogMarkupEntry(
              id: 'imp-2',
              businessName: 'Proveedor Dos',
              catalogPublishAsPlatform: false,
              effectivePct: 20,
              overridePct: 20,
              bulkColumnEnabled: false,
            ),
          ],
        );

        await tester.pumpWidget(
          wrap(
            AdminCatalogMarkupCard(
              canEdit: true,
              loadSettings: () async => settings,
              toggleBulkColumn: (id, enabled) async {
                toggledIds.add('$id:$enabled');
                settings = CatalogMarkupSettings(
                  globalDefaultPct: settings.globalDefaultPct,
                  suppliers: [
                    for (final s in settings.suppliers)
                      s.id == id
                          ? SupplierCatalogMarkupEntry(
                              id: s.id,
                              businessName: s.businessName,
                              catalogPublishAsPlatform:
                                  s.catalogPublishAsPlatform,
                              effectivePct: s.effectivePct,
                              overridePct: s.overridePct,
                              bulkColumnEnabled: enabled,
                            )
                          : s,
                  ],
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Cambiar interruptor solo en Proveedor Dos
        await tester.tap(
          find.byKey(const ValueKey('supplier_bulk_switch_imp-2')),
        );
        await tester.pumpAndSettle();

        expect(toggledIds, ['imp-2:true']);
        final sw1 = tester.widget<Switch>(
          find.byKey(const ValueKey('supplier_bulk_switch_imp-1')),
        );
        final sw2 = tester.widget<Switch>(
          find.byKey(const ValueKey('supplier_bulk_switch_imp-2')),
        );
        expect(sw1.value, isFalse);
        expect(sw2.value, isTrue);
      },
    );

    testWidgets(
      'responsive móvil compacto sin desbordamiento + paginación de listado largo',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final manySuppliers = List.generate(
          11,
          (i) => SupplierCatalogMarkupEntry(
            id: 'imp-${i + 1}',
            businessName: 'Proveedor Comercial ${i + 1} C.A.',
            catalogPublishAsPlatform: false,
            effectivePct: i.isEven ? 15 : 22,
            overridePct: i.isEven ? null : 22,
            bulkColumnEnabled: i % 3 == 0,
          ),
        );

        await tester.pumpWidget(
          wrap(
            AdminCatalogMarkupCard(
              canEdit: true,
              loadSettings: () async => CatalogMarkupSettings(
                globalDefaultPct: 15,
                suppliers: manySuppliers,
              ),
            ),
            width: 360,
          ),
        );
        await tester.pumpAndSettle();

        // En móvil no renderiza cabecera de columnas de escritorio ni overflow
        expect(find.byType(B2bDataTableHeader), findsNothing);
        expect(tester.takeException(), isNull);

        // Solo dibuja la página 1 (8 de 11 proveedores)
        expect(find.text('Proveedor Comercial 1 C.A.'), findsOneWidget);
        expect(find.text('Proveedor Comercial 8 C.A.'), findsOneWidget);
        expect(find.text('Proveedor Comercial 9 C.A.'), findsNothing);
        expect(find.text('Mostrando 1–8 de 11 proveedores'), findsOneWidget);
        expect(find.text('1 / 2'), findsOneWidget);

        // Avanzar a la página 2
        final nextBtn = find.byTooltip('Siguiente');
        await tester.ensureVisible(nextBtn);
        await tester.tap(nextBtn);
        await tester.pumpAndSettle();

        expect(find.text('Proveedor Comercial 9 C.A.'), findsOneWidget);
        expect(find.text('Proveedor Comercial 11 C.A.'), findsOneWidget);
        expect(find.text('Proveedor Comercial 1 C.A.'), findsNothing);
        expect(find.text('Mostrando 9–11 de 11 proveedores'), findsOneWidget);
        expect(find.text('2 / 2'), findsOneWidget);
      },
    );

    testWidgets('estados de carga, lista vacía y modo solo lectura en tema oscuro',
        (tester) async {
      final completer = Completer<CatalogMarkupSettings>();
      await tester.pumpWidget(
        wrap(
          AdminCatalogMarkupCard(
            canEdit: false,
            loadSettings: () => completer.future,
          ),
          dark: true,
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete(
        const CatalogMarkupSettings(
          globalDefaultPct: 12,
          suppliers: [],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Editar global'), findsNothing);
      expect(find.text('Editar %'), findsNothing);
      expect(
        find.text('No hay proveedores activos para mostrar.'),
        findsOneWidget,
      );
      expect(find.textContaining('Solo lectura'), findsOneWidget);
    });
  });

  group('Vista del proveedor (solo lectura) y coexistencia con BCV en Sistema', () {
    testWidgets('8) ImporterPlatformCatalogCommercialCard es solo lectura y muestra porcentaje efectivo',
        (tester) async {
      const supplier = ProfileModel(
        id: 'imp-1',
        role: 'importador',
        businessName: 'Importadora Gamma',
        platformCatalogMarkupPct: 18,
        platformCatalogMarkupOverridePct: 18,
        platformCatalogMarkupBulkColumnEnabled: true,
      );

      await tester.pumpWidget(
        wrap(
          const ImporterPlatformCatalogCommercialCard(
            profile: supplier,
            wrapInMobileCard: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Solo lectura · Admin'), findsOneWidget);
      expect(find.text('18%'), findsOneWidget);
      expect(find.textContaining('118.00 USD'), findsOneWidget);
      expect(find.textContaining('columna de porcentaje habilitada'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Guardar publicación'), findsNothing);
    });

    testWidgets('9) pestaña Sistema integra tasa BCV y porcentaje de publicación juntos',
        (tester) async {
      const admin = ProfileModel(
        id: 'admin-1',
        role: 'administrador',
        businessName: 'Admin',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light().copyWith(
            extensions: const [B2BThemeExtension.light],
          ),
          home: const AdminSettingsHub(
            initialTab: AdminSettingsTab.sistema,
            accountProfile: admin,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(AdminTasaBcvCard), findsOneWidget);
      expect(find.byType(AdminCatalogMarkupCard), findsOneWidget);
      expect(find.text('Comisiones'), findsNothing);
    });
  });
}
