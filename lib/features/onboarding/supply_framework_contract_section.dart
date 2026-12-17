import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/widgets/app_notice_message.dart';

import 'supply_framework_contract_preview.dart';
import 'supply_framework_contract_service.dart';
import 'supply_framework_contract_template.dart';

/// Bloque Mayorista: generar/revisar Contrato Marco + casilla de aceptación.
class SupplyFrameworkContractSection extends StatefulWidget {
  const SupplyFrameworkContractSection({
    super.key,
    required this.businessName,
    required this.rif,
    required this.legalContactName,
    required this.accepted,
    required this.onAcceptedChanged,
    this.locked = false,
  });

  final String businessName;
  final String rif;
  final String legalContactName;
  final bool accepted;
  final ValueChanged<bool> onAcceptedChanged;

  /// Ya hay aceptación persistida alineada a los datos actuales.
  final bool locked;

  @override
  State<SupplyFrameworkContractSection> createState() =>
      SupplyFrameworkContractSectionState();
}

class SupplyFrameworkContractSectionState
    extends State<SupplyFrameworkContractSection> {
  bool _actsOnOwnBehalf = false;
  final _titleCtrl = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _generatedFingerprint;
  Uint8List? _pdfBytes;
  String? _presentedText;
  String? _storagePath;

  @override
  void initState() {
    super.initState();
    _syncOwnBehalfDefault();
  }

  @override
  void didUpdateWidget(covariant SupplyFrameworkContractSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessName != widget.businessName ||
        oldWidget.rif != widget.rif ||
        oldWidget.legalContactName != widget.legalContactName) {
      _invalidateLocalGeneration(reason: 'Datos del negocio actualizados.');
      _syncOwnBehalfDefault();
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  void _syncOwnBehalfDefault() {
    final legal = widget.legalContactName.trim();
    final biz = widget.businessName.trim();
    if (legal.isEmpty) {
      _actsOnOwnBehalf = true;
    } else if (biz.isNotEmpty &&
        legal.toLowerCase() == biz.toLowerCase()) {
      _actsOnOwnBehalf = true;
    }
  }

  String get _fingerprint => SupplyFrameworkContractTemplate.fingerprint(
        businessName: widget.businessName,
        rif: widget.rif,
        actsOnOwnBehalf: _actsOnOwnBehalf,
        representativeName:
            _actsOnOwnBehalf ? null : widget.legalContactName,
        representativeTitle: _actsOnOwnBehalf ? null : _titleCtrl.text,
      );

  bool get _hasFreshGeneration =>
      _generatedFingerprint != null &&
      _generatedFingerprint == _fingerprint &&
      _pdfBytes != null &&
      _presentedText != null;

  void _invalidateLocalGeneration({String? reason}) {
    final had = _hasFreshGeneration || widget.accepted;
    setState(() {
      _generatedFingerprint = null;
      _pdfBytes = null;
      _presentedText = null;
      _storagePath = null;
      _error = reason;
    });
    if (had && widget.accepted && !widget.locked) {
      widget.onAcceptedChanged(false);
    }
  }

  String? _validateInputs() {
    if (widget.businessName.trim().isEmpty) {
      return 'Indique el nombre del negocio (razón social / nombre legal).';
    }
    if (widget.rif.trim().isEmpty) {
      return 'Indique el RIF del negocio.';
    }
    if (!_actsOnOwnBehalf && widget.legalContactName.trim().isEmpty) {
      return 'Complete el nombre en «Referencia legal» o marque que actúa en nombre propio.';
    }
    if (!_actsOnOwnBehalf && _titleCtrl.text.trim().isEmpty) {
      return 'Indique el cargo o calidad del representante.';
    }
    return null;
  }

  Future<void> _generateAndPreview() async {
    final validation = _validateInputs();
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await SupplyFrameworkContractService.generatePdfBytes(
        businessName: widget.businessName,
        rif: widget.rif,
        actsOnOwnBehalf: _actsOnOwnBehalf,
        representativeName:
            _actsOnOwnBehalf ? null : widget.legalContactName,
        representativeTitle: _actsOnOwnBehalf ? null : _titleCtrl.text,
      );
      final text = SupplyFrameworkContractService.presentedText(
        businessName: widget.businessName,
        rif: widget.rif,
        actsOnOwnBehalf: _actsOnOwnBehalf,
        representativeName:
            _actsOnOwnBehalf ? null : widget.legalContactName,
        representativeTitle: _actsOnOwnBehalf ? null : _titleCtrl.text,
      );
      final fp = _fingerprint;
      if (!mounted) return;
      setState(() {
        _pdfBytes = bytes;
        _presentedText = text;
        _generatedFingerprint = fp;
        _storagePath = null;
        _busy = false;
      });
      if (widget.accepted && !widget.locked) {
        widget.onAcceptedChanged(false);
      }
      final safeName = widget.businessName
          .trim()
          .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
          .clampLength(40);
      await SupplyFrameworkContractPreviewPage.open(
        context,
        bodyText: text,
        pdfBytes: bytes,
        fileName: 'Contrato_Marco_B2B_$safeName.pdf',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'No se pudo generar el contrato. Intente de nuevo. ($e)';
      });
    }
  }

  /// Persiste aceptación (upload + RPC). Llamar desde el padre al enviar/guardar términos.
  Future<bool> persistAcceptanceIfNeeded() async {
    if (widget.locked) return true;
    if (!widget.accepted) return false;
    if (!_hasFreshGeneration) {
      setState(() =>
          _error = 'Genere y revise el contrato antes de aceptarlo.');
      return false;
    }
    try {
      var path = _storagePath;
      path ??= await SupplyFrameworkContractService.uploadGeneratedPdf(
        bytes: _pdfBytes!,
        fingerprint: _generatedFingerprint!,
      );
      await SupplyFrameworkContractService.acceptGeneratedContract(
        businessName: widget.businessName,
        rif: widget.rif,
        actsOnOwnBehalf: _actsOnOwnBehalf,
        representativeName:
            _actsOnOwnBehalf ? null : widget.legalContactName,
        representativeTitle: _actsOnOwnBehalf ? null : _titleCtrl.text,
        fingerprint: _generatedFingerprint!,
        storagePath: path,
        presentedText: _presentedText!,
      );
      if (mounted) setState(() => _storagePath = path);
      return true;
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'No se pudo registrar la aceptación: $e');
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final canAccept = _hasFreshGeneration || widget.locked;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: theme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            SupplyFrameworkContractTemplate.title,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Obligatorio para el registro formal de Mayorista. '
            'Se rellena la plantilla oficial con su razón social, RIF y '
            'representación. Parte fija: '
            '${SupplyFrameworkContractTemplate.platformLegalName}, '
            'RIF ${SupplyFrameworkContractTemplate.platformRif}.',
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: _actsOnOwnBehalf,
            onChanged: widget.locked
                ? null
                : (v) {
                    setState(() => _actsOnOwnBehalf = v);
                    _invalidateLocalGeneration();
                  },
            title: Text(
              'Actúo en nombre propio (sin representante)',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: theme.textPrimary,
              ),
            ),
          ),
          if (!_actsOnOwnBehalf) ...[
            Text(
              'Representante: ${widget.legalContactName.trim().isEmpty ? '— (complete Referencia legal)' : widget.legalContactName.trim()}',
              style: TextStyle(fontSize: 12, color: theme.textSecondary),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _titleCtrl,
              enabled: !widget.locked,
              onChanged: (_) => _invalidateLocalGeneration(),
              decoration: InputDecoration(
                labelText: 'Cargo / calidad del representante',
                hintText: 'Ej. presidente, gerente, apoderado',
                isDense: true,
                border: const OutlineInputBorder(),
                filled: true,
                fillColor: theme.inputFill,
              ),
            ),
            const SizedBox(height: 10),
          ],
          OutlinedButton.icon(
            onPressed: (_busy || widget.locked) ? null : _generateAndPreview,
            icon: _busy
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.brand,
                    ),
                  )
                : Icon(Icons.description_outlined, color: theme.brand),
            label: Text(
              _hasFreshGeneration
                  ? 'Volver a generar y revisar contrato'
                  : 'Generar y revisar contrato',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: theme.brand,
              ),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: theme.brand),
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            AppNoticeMessage.error(_error!),
          ],
          if (_hasFreshGeneration && !widget.locked) ...[
            const SizedBox(height: 4),
            Text(
              'Documento generado. Revíselo y acepte abajo.',
              style: TextStyle(fontSize: 11.5, color: theme.textSecondary),
            ),
          ],
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: widget.accepted || widget.locked,
                onChanged: (!canAccept || widget.locked)
                    ? null
                    : (v) {
                        if (v == true) widget.onAcceptedChanged(true);
                      },
                activeColor: theme.brand,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'He leído y acepto el ${SupplyFrameworkContractTemplate.title} '
                    'en nombre del negocio indicado',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      fontWeight: (widget.accepted || widget.locked)
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: (widget.accepted || widget.locked)
                          ? theme.brand
                          : theme.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (widget.locked)
            Text(
              'Aceptación registrada para los datos vigentes del negocio.',
              style: TextStyle(fontSize: 11.5, color: theme.textSecondary),
            ),
        ],
      ),
    );
  }
}

extension on String {
  String clampLength(int max) =>
      length <= max ? this : substring(0, max);
}
