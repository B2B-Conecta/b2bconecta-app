import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'package:flutter/material.dart';

import 'aliado_doc_type.dart';
import 'profile_document_model.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

/// Progreso de requisitos mínimos del aliado (perfil + documentos iniciales).
class AliadoProfileRequirementsProgress {
  const AliadoProfileRequirementsProgress({
    required this.done,
    required this.total,
    required this.rifOk,
    required this.ubicOk,
    required this.mapsOk,
    required this.fotoOk,
    required this.cedulaOk,
    required this.registroOk,
  });

  final int done;
  final int total;
  final bool rifOk;
  final bool ubicOk;
  final bool mapsOk;
  final bool fotoOk;
  final bool cedulaOk;
  final bool registroOk;

  bool get allComplete => done >= total;

  double get fraction => total <= 0 ? 0 : (done / total).clamp(0.0, 1.0);

  String get subtitle {
    if (allComplete) return 'Todos los requisitos completos';
    return '$done de $total completos';
  }

  static AliadoProfileRequirementsProgress compute({
    ProfileModel? profile,
    required List<ProfileDocumentModel> documents,
  }) {
    final p = profile;
    final rifOk = p?.rif?.trim().isNotEmpty == true;
    final ubicOk = p?.hasRegisteredLocation == true;
    final mapsOk = p?.hasFiscalMapsShareLink == true;
    final fotoOk =
        documents.any((d) => d.docType == AliadoDocType.fotoTienda && d.isCurrent);
    final cedulaOk =
        documents.any((d) => AliadoDocType.isCedulaAliadoDoc(d.docType));
    final regOk = documents
        .any((d) => d.docType == AliadoDocType.registroMercantil && d.isCurrent);

    final flags = [rifOk, ubicOk, mapsOk, fotoOk, cedulaOk, regOk];
    return AliadoProfileRequirementsProgress(
      done: flags.where((x) => x).length,
      total: flags.length,
      rifOk: rifOk,
      ubicOk: ubicOk,
      mapsOk: mapsOk,
      fotoOk: fotoOk,
      cedulaOk: cedulaOk,
      registroOk: regOk,
    );
  }
}

/// Checklist: datos del formulario + documentos mínimos del aliado.
class AliadoProfileRequirementsBanner extends StatelessWidget {
  const AliadoProfileRequirementsBanner({
    super.key,
    required this.profile,
    required this.documents,
    this.compact = false,
    this.highlightMissing = false,
  });

  final ProfileModel? profile;
  final List<ProfileDocumentModel> documents;
  final bool compact;
  final bool highlightMissing;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final progress = AliadoProfileRequirementsProgress.compute(
      profile: profile,
      documents: documents,
    );

    Widget row(String label, bool ok) {
      final showErr = highlightMissing && !ok;
      return Padding(
        padding: EdgeInsets.only(bottom: compact ? 3 : 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MaterialLucideIcon(
              ok
                  ? Icons.check_circle
                  : (showErr
                      ? Icons.error_outline
                      : Icons.radio_button_unchecked),
              size: compact ? 15 : 16,
              color: ok
                  ? theme.successFg
                  : (showErr ? theme.brand : theme.textMuted),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: compact ? 11 : 11.5,
                      height: 1.25,
                      color: showErr
                          ? theme.brand
                          : (ok ? theme.textPrimary : theme.textSecondary),
                      fontWeight:
                          ok || showErr ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  if (showErr)
                    Text(
                      'Campo obligatorio',
                      style: TextStyle(
                        fontSize: compact ? 10 : 10.5,
                        height: 1.2,
                        color: theme.brand,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final checklist = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '${progress.subtitle} · ${(progress.fraction * 100).round()}%',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: theme.brand,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress.fraction,
                  minHeight: 8,
                  backgroundColor: theme.surfaceSubtle,
                  color: theme.brand,
                ),
              ),
            ],
          ),
        ),
        row('RIF', progress.rifOk),
        row('Dirección fiscal (estado, ciudad y domicilio)', progress.ubicOk),
        row('Enlace de Google Maps', progress.mapsOk),
        row('Foto de la tienda', progress.fotoOk),
        row('Cédula del propietario', progress.cedulaOk),
        row('Registro mercantil / cámara', progress.registroOk),
      ],
    );

    if (compact) return checklist;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.brandContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: checklist,
      ),
    );
  }
}
