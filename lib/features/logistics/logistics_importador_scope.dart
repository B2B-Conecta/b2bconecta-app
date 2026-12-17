import 'package:flutter/widgets.dart';

import 'package:motolink_pro_app/features/profile/profile_model.dart';

/// Alcance Admin: gestiona logística de un proveedor concreto.
/// Sin este scope, las pantallas históricas asumían al importador autenticado.
class LogisticsImportadorScope extends InheritedWidget {
  const LogisticsImportadorScope({
    super.key,
    required this.importadorId,
    this.profile,
    required super.child,
  });

  final String importadorId;
  final ProfileModel? profile;

  static LogisticsImportadorScope? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<LogisticsImportadorScope>();
  }

  static String? importadorIdOf(BuildContext context) {
    return maybeOf(context)?.importadorId;
  }

  @override
  bool updateShouldNotify(covariant LogisticsImportadorScope oldWidget) {
    return importadorId != oldWidget.importadorId ||
        profile?.id != oldWidget.profile?.id;
  }
}
