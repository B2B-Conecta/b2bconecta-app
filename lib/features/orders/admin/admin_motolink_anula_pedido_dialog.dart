import 'package:flutter/material.dart';

Future<({String motivo, String? supplierId})?>
    showAdminMotolinkAnulaPedidoDialog(
  BuildContext context, {
  required String description,
  Map<String, String> suppliers = const {},
}) {
  var motivo = '';
  String? supplierId;
  return showDialog<({String motivo, String? supplierId})>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Anular pedido (B2B Conecta)'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(description,
                style: const TextStyle(fontSize: 13, height: 1.35)),
            const SizedBox(height: 12),
            if (suppliers.length > 1) ...[
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: '',
                decoration: const InputDecoration(
                  labelText: 'Proveedor',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Todos los proveedores elegibles'),
                  ),
                  for (final supplier in suppliers.entries)
                    DropdownMenuItem(
                      value: supplier.key,
                      child:
                          Text(supplier.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) => supplierId = value == '' ? null : value,
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              onChanged: (value) => setState(() => motivo = value.trim()),
              maxLines: 4,
              maxLength: 4000,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Motivo (obligatorio)',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Volver'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade800,
              foregroundColor: Colors.white,
            ),
            onPressed: motivo.length < 3
                ? null
                : () => Navigator.pop(
                    context, (motivo: motivo, supplierId: supplierId)),
            child: const Text('Confirmar anulación'),
          ),
        ],
      ),
    ),
  );
}
