import 'package:flutter/material.dart';

/// Campo de usuario oculto para que el gestor de contraseñas rellene
/// la contraseña actual en lugar del nombre de la cuenta.
class PasswordChangeUsernameAnchor extends StatelessWidget {
  const PasswordChangeUsernameAnchor({super.key, required this.email});

  final String email;

  @override
  Widget build(BuildContext context) {
    return Offstage(
      offstage: true,
      child: ExcludeFocus(
        child: TextFormField(
          initialValue: email,
          readOnly: true,
          autofillHints: const [AutofillHints.username, AutofillHints.email],
          decoration: const InputDecoration(
            border: InputBorder.none,
            isCollapsed: true,
          ),
        ),
      ),
    );
  }
}
