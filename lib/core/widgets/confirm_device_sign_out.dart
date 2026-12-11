import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';

Future<void> confirmDeviceSignOut(
  BuildContext context, {
  required Future<void> Function() onSignOut,
}) async {
  var signingOut = false;
  var failed = false;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (dialog, update) {
        final theme = B2BThemeExtension.of(dialog);

        Future<void> signOut() async {
          if (signingOut) return;
          final dialogRoute = ModalRoute.of(dialog);
          update(() {
            signingOut = true;
            failed = false;
          });
          try {
            await onSignOut();
            // AuthGate can dismiss this route before the request completes.
            // Its widget may still be mounted during the exit animation.
            if (dialogRoute?.isCurrent == true) {
              dialogRoute?.navigator?.pop();
            }
          } catch (_) {
            if (!dialog.mounted || dialogRoute?.isActive != true) return;
            update(() {
              signingOut = false;
              failed = true;
            });
          }
        }

        return PopScope(
          canPop: !signingOut,
          child: AlertDialog(
            backgroundColor: theme.dialogSurface,
            title: Text(
              'Cerrar sesión',
              style: TextStyle(color: theme.textPrimary),
            ),
            content: Text(
              failed
                  ? 'No se pudo cerrar la sesión. Intenta de nuevo.'
                  : '¿Seguro que deseas salir de este dispositivo?',
              style: TextStyle(
                color: failed
                    ? Theme.of(dialog).colorScheme.error
                    : theme.textSecondary,
              ),
            ),
            actions: [
              TextButton(
                onPressed: signingOut ? null : () => Navigator.pop(dialog),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: signingOut ? null : signOut,
                child: Text(signingOut ? 'Cerrando sesión…' : 'Cerrar sesión'),
              ),
            ],
          ),
        );
      },
    ),
  );
}
