import 'package:flutter/material.dart';

import 'package:motolink_pro_app/features/orders/shared/transaction_request_model.dart';

/// Antes: el minorista elegía transportista en `pedido_listo`.
/// Flujo intermediado: solo Administración asigna el envío.
class AliadoPedidoCarrierSelectionSection extends StatelessWidget {
  const AliadoPedidoCarrierSelectionSection({
    super.key,
    required this.request,
    required this.onChanged,
  });

  final TransactionRequestModel request;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
