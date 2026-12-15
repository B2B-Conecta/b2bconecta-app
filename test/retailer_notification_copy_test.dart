import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_pro_app/core/notifications/retailer_notification_copy.dart';

void main() {
  test('sanitize replaces supplier identity phrases for retailers', () {
    expect(
      RetailerNotificationCopy.sanitize(
        'El importador confirmó su comprobante de pago.',
      ),
      'El almacén confirmó su comprobante de pago.',
    );
    expect(
      RetailerNotificationCopy.sanitize('Factura del proveedor disponible'),
      'Factura del almacén disponible',
    );
    expect(
      RetailerNotificationCopy.sanitize('Su proveedor · Cambio en tránsito'),
      'Almacén · Cambio en tránsito',
    );
  });

  test('sanitizePair leaves admin/importer copy untouched', () {
    const title = 'Acme Parts C.A.';
    const body = 'El importador adjuntó la factura.';
    final pair = RetailerNotificationCopy.sanitizePair(
      title: title,
      body: body,
      forRetailer: false,
    );
    expect(pair.$1, title);
    expect(pair.$2, body);
  });
}
