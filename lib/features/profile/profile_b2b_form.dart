import 'package:motolink_pro_app/core/widgets/material_lucide_icon.dart';
import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:motolink_pro_app/core/widgets/app_notice_message.dart';
import 'package:geocoding/geocoding.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/app/config/terms_config.dart';
import 'package:motolink_pro_app/features/kyc/account_access_status.dart';
import 'package:motolink_pro_app/features/kyc/kyc_status.dart';
import 'profile_edit_sheet.dart';
import 'profile_model.dart';
import 'profile_overview.dart';
import 'package:motolink_pro_app/core/auth/auth_service.dart';
import 'package:motolink_pro_app/core/data/supabase_service.dart';
import 'package:motolink_pro_app/core/utils/document_pick_utils.dart';
import 'package:motolink_pro_app/app/theme/app_theme.dart';
import 'package:motolink_pro_app/app/theme/theme_controller.dart';
import 'package:motolink_pro_app/core/widgets/motolink_pro_logo.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/features/kyc/profile_kyc_documents_section.dart';
import 'package:motolink_pro_app/features/payments/importer_accepted_pago_metodos_section.dart';
import 'package:motolink_pro_app/features/kyc/authorization_status_section.dart';
import 'package:motolink_pro_app/core/widgets/media_pick_action_chips.dart';
import 'profile_section_helpers.dart';
import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/onboarding/entrepreneur_register_section.dart';
import 'package:motolink_pro_app/features/onboarding/pending_signup_role_storage.dart';
import 'package:motolink_pro_app/features/onboarding/supply_framework_contract_section.dart';
import 'package:motolink_pro_app/features/onboarding/supply_framework_contract_service.dart';
import 'package:motolink_pro_app/features/onboarding/supply_framework_contract_template.dart';
import 'package:motolink_pro_app/features/onboarding/terms_acceptance_section.dart';
import 'package:motolink_pro_app/features/referrals/profile_referral_section.dart';
import 'package:motolink_pro_app/features/cart/min_order_currency.dart';

/// Formulario perfil B2B (referencia: Mi Perfil B2B). Dirección fiscal → `profiles.direccion`.
class ProfileB2BForm extends StatefulWidget {
  const ProfileB2BForm({
    super.key,
    required this.initial,
    required this.onSaved,
    this.showCloseBar = false,
    this.onClose,
    this.onRelatedDataChanged,
    this.onTermsAccepted,
    this.afterReputation,
    this.beforeSignOut,
    this.onEnterApp,
    this.summaryFirst = false,
    this.accountActionsInShell = false,
    this.editingOnly = false,
    this.omitKycDocuments = false,
    this.overviewSupport,
  });

  final ProfileModel? initial;
  final bool summaryFirst;
  final bool accountActionsInShell;
  final bool editingOnly;

  /// KYC vive en pestaña propia del shell de Perfil.
  final bool omitKycDocuments;
  final Widget? overviewSupport;
  final VoidCallback onSaved;

  /// Si es true, muestra una barra superior con botón cerrar (edición empujada).
  final bool showCloseBar;
  final VoidCallback? onClose;

  /// Tras subir documentos KYC u otra acción que requiera refrescar el perfil.
  final VoidCallback? onRelatedDataChanged;

  /// Tras registrar aceptación legal en BD (sin refrescar todo el formulario).
  final VoidCallback? onTermsAccepted;

  /// Contenido opcional justo después de «Ver reputación» (importador).
  final Widget? afterReputation;

  /// Contenido opcional justo encima del botón «Cerrar sesión» (aliado).
  final Widget? beforeSignOut;

  /// Cuando el perfil ya puede entrar al panel (cuenta aprobada / activa).
  final VoidCallback? onEnterApp;

  @override
  State<ProfileB2BForm> createState() => _ProfileB2BFormState();
}

class _ProfileB2BFormState extends State<ProfileB2BForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _businessNameController;
  late final TextEditingController _rifController;
  late final TextEditingController _phoneController;
  late final TextEditingController _estadoController;
  late final TextEditingController _ciudadController;
  late final TextEditingController _fiscalAddressController;
  late final TextEditingController _fiscalMapsUrlController;
  late final TextEditingController _legalContactNameController;
  late final TextEditingController _legalContactEmailController;
  late final TextEditingController _legalContactPhoneController;
  late final TextEditingController _minOrderAmountController;
  late MinOrderCurrency _minOrderCurrency;
  late final TextEditingController _emailDisplayController;
  late final TextEditingController _cedulaController;
  String _role = 'importador';
  bool _entrepreneurEnabled = false;
  bool _saving = false;
  bool _logoBusy = false;

  /// Recrea [AuthorizationStatusSection] al actualizar documentos KYC.
  int _authSectionTick = 0;

  bool _termsAccepted = false;
  bool _submittingImportadorReview = false;
  bool _supplyContractAccepted = false;
  bool _supplyContractLocked = false;

  /// Ancla scroll desde notificaciones KYC → sección documentación aliado.
  final GlobalKey<ProfileKycDocumentsSectionState> _kycDocumentationSectionKey =
      GlobalKey<ProfileKycDocumentsSectionState>();
  final GlobalKey<SupplyFrameworkContractSectionState> _supplyContractKey =
      GlobalKey<SupplyFrameworkContractSectionState>();

  /// Rol ya persistido: el selector no puede cambiarse (RLS / negocio).
  bool get _roleLocked {
    final r = widget.initial?.role?.trim();
    return r != null && r.isNotEmpty;
  }

  /// Onboarding inicial: ocultar secciones del panel principal (p. ej. reputación).
  bool get _isOnboarding => widget.onEnterApp != null;

  /// Solo cuentas ya registradas como broker en BD; el autoregistro no ofrece este rol.
  bool get _showAdministradorRoleOption {
    return widget.initial?.role?.trim().toLowerCase() == 'administrador';
  }

  bool get _persistedAsAliado {
    return widget.initial?.role?.trim().toLowerCase() == 'aliado';
  }

  /// Onboarding sin rol persistido: puede elegir Emprendedor.
  bool get _canChooseEntrepreneur =>
      _isOnboarding && !_roleLocked && !widget.editingOnly;

  bool get _isEntrepreneurPath =>
      _canChooseEntrepreneur &&
      _role.trim().toLowerCase() == 'aliado' &&
      _entrepreneurEnabled;

  bool get _showAliadoKycSection =>
      !_isEntrepreneurPath &&
      (_role.trim().toLowerCase() == 'aliado' || _persistedAsAliado);

  /// Igual que mayorista: pueden guardar el perfil (Maps, domicilio) en cualquier
  /// momento. El envío a revisión es un botón aparte.
  bool get _showGuardarPerfilButton => true;

  bool get _aliadoRegistrationLocked {
    if (!_showAliadoKycSection) return false;
    final kyc = widget.initial?.kycStatus?.trim().toLowerCase();
    final access = widget.initial?.accountAccessStatus?.trim().toLowerCase();
    return kyc == KycStatus.enRevision ||
        kyc == KycStatus.aprobado ||
        access == AccountAccessStatus.pendingReview ||
        access == AccountAccessStatus.active;
  }

  bool get _persistedAsImportador {
    return widget.initial?.role?.trim().toLowerCase() == 'importador';
  }

  bool get _isImportadorRole {
    return _role.trim().toLowerCase() == 'importador' || _persistedAsImportador;
  }

  double _parsedMinOrderAmountRef() {
    final raw = _minOrderAmountController.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return 0;
    return double.tryParse(raw) ?? 0;
  }

  /// Mayorista aún no aprobado: puede completar perfil y enviar a revisión.
  bool get _showImportadorSubmitSection {
    if (!_isImportadorRole) return false;
    final access = widget.initial?.accountAccessStatus?.trim();
    return access == null ||
        access.isEmpty ||
        access == AccountAccessStatus.draft ||
        access == AccountAccessStatus.rejected;
  }

  bool get _requiresTerms {
    final r = _role.trim().toLowerCase();
    return r == 'importador' || r == 'aliado';
  }

  bool get _hasAcceptedTerms => _termsAccepted;

  /// Registro inicial: visible aunque ya aceptó (casilla bloqueada + textos).
  bool get _showTermsSection {
    if (_isEntrepreneurPath) {
      return !(widget.initial?.hasAcceptedCurrentTerms ?? false);
    }
    if (!_requiresTerms || _showAliadoKycSection) return false;
    if (_isOnboarding || _showImportadorSubmitSection) return true;
    return !(widget.initial?.hasAcceptedCurrentTerms ?? false);
  }

  /// Estado, ciudad, dirección fiscal y enlace Maps (misma sección que importador/aliado).
  bool get _requiereUbicacionFiscalCompleta {
    if (_isEntrepreneurPath) return false;
    final r = _role.trim().toLowerCase();
    return r == 'importador' || r == 'aliado';
  }

  void _bumpAuthorizationSection() {
    setState(() => _authSectionTick++);
  }

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _businessNameController =
        TextEditingController(text: i?.businessName ?? '');
    _rifController = TextEditingController(text: i?.rif ?? '');
    _phoneController = TextEditingController(text: i?.phone ?? '');
    _estadoController = TextEditingController(text: i?.estado ?? '');
    _ciudadController = TextEditingController(text: i?.ciudad ?? '');
    _fiscalAddressController = TextEditingController(text: i?.direccion ?? '');
    _fiscalMapsUrlController =
        TextEditingController(text: i?.fiscalMapsUrl ?? '');
    _legalContactNameController =
        TextEditingController(text: i?.legalContactName ?? '');
    _legalContactEmailController =
        TextEditingController(text: i?.legalContactEmail ?? '');
    _legalContactPhoneController =
        TextEditingController(text: i?.legalContactPhone ?? '');
    final minRef = i?.minOrderAmountRef ?? 0;
    _minOrderAmountController = TextEditingController(
      text: minRef > 0 ? minRef.toStringAsFixed(minRef.truncateToDouble() == minRef ? 0 : 2) : '',
    );
    _minOrderCurrency = MinOrderCurrency.parse(i?.minOrderCurrency);
    _emailDisplayController = TextEditingController(
      text: Supabase.instance.client.auth.currentUser?.email ?? '',
    );
    _cedulaController = TextEditingController(text: i?.cedula ?? '');
    final r = i?.role?.trim().toLowerCase();
    if (r == 'importador' || r == 'aliado' || r == 'administrador') {
      _role = r!;
      if (i?.isEntrepreneurRetailer == true) {
        _entrepreneurEnabled = true;
      }
    } else {
      // Onboarding: por defecto Minorista (puede activar Emprendedor).
      _role = 'aliado';
      unawaited(_applyPendingSignupRole());
    }
    _termsAccepted = widget.initial?.hasAcceptedCurrentTerms ?? false;
    if (_persistedAsAliado && !widget.omitKycDocuments) {
      MainShellTabController.registerKycDocumentationSectionKey(
        _kycDocumentationSectionKey,
      );
    }
    _businessNameController.addListener(_onSupplyContractFieldsChanged);
    _rifController.addListener(_onSupplyContractFieldsChanged);
    _legalContactNameController.addListener(_onSupplyContractFieldsChanged);
    unawaited(_loadSupplyContractAcceptance());
  }

  void _onSupplyContractFieldsChanged() {
    if (!_isImportadorRole || !mounted) return;
    if (_supplyContractAccepted && !_supplyContractLocked) {
      setState(() => _supplyContractAccepted = false);
    } else {
      setState(() {});
    }
  }

  Future<void> _loadSupplyContractAcceptance() async {
    if (!_isImportadorRole) return;
    try {
      final row = await SupplyFrameworkContractService.fetchAcceptance();
      if (!mounted || row == null) return;
      final fp = SupplyFrameworkContractTemplate.fingerprint(
        businessName: _businessNameController.text,
        rif: _rifController.text,
        actsOnOwnBehalf: row.actsOnOwnBehalf,
        representativeName: row.representativeName,
        representativeTitle: row.representativeTitle,
      );
      final aligned = row.fingerprint == fp ||
          (row.businessName.trim().toLowerCase() ==
                  _businessNameController.text.trim().toLowerCase() &&
              row.rif.trim().toUpperCase().replaceAll(' ', '') ==
                  _rifController.text.trim().toUpperCase().replaceAll(' ', ''));
      if (!aligned) return;
      setState(() {
        _supplyContractAccepted = true;
        _supplyContractLocked = true;
      });
    } catch (_) {
      // Sin fila o RPC aún no aplicada: el usuario puede generar de nuevo.
    }
  }

  Future<void> _applyPendingSignupRole() async {
    final pending = await PendingSignupRoleStorage.peek();
    if (!mounted || pending == null || _roleLocked) return;
    setState(() => _role = pending);
  }

  @override
  void didUpdateWidget(covariant ProfileB2BForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initial?.termsAcceptedAt !=
            widget.initial?.termsAcceptedAt ||
        oldWidget.initial?.termsVersion != widget.initial?.termsVersion) {
      if (widget.initial?.hasAcceptedCurrentTerms == true) {
        _termsAccepted = true;
      }
    }
    if (oldWidget.initial?.id != widget.initial?.id ||
        oldWidget.initial?.kycStatus != widget.initial?.kycStatus ||
        oldWidget.initial?.accountAccessStatus !=
            widget.initial?.accountAccessStatus) {
      _bumpAuthorizationSection();
    }
  }

  @override
  void dispose() {
    if (_persistedAsAliado && !widget.omitKycDocuments) {
      MainShellTabController.registerKycDocumentationSectionKey(null);
    }
    _businessNameController.removeListener(_onSupplyContractFieldsChanged);
    _rifController.removeListener(_onSupplyContractFieldsChanged);
    _legalContactNameController.removeListener(_onSupplyContractFieldsChanged);
    _businessNameController.dispose();
    _rifController.dispose();
    _phoneController.dispose();
    _estadoController.dispose();
    _ciudadController.dispose();
    _fiscalAddressController.dispose();
    _fiscalMapsUrlController.dispose();
    _legalContactNameController.dispose();
    _legalContactEmailController.dispose();
    _legalContactPhoneController.dispose();
    _minOrderAmountController.dispose();
    _emailDisplayController.dispose();
    _cedulaController.dispose();
    super.dispose();
  }

  Future<void> _pickProfileLogo({
    DocumentPickChannel? channel,
  }) async {
    // Open the picker before any setState/await so iOS Safari keeps the tap
    // as a user gesture (required to show Cámara / Fototeca).
    final Future<PickedDocumentBytes?> pick = channel == null
        ? pickProfileImageBytes(context)
        : pickKycDocument(channel: channel);
    final picked = await pick;
    if (!mounted) return;
    if (picked == null) return;
    final n = picked.fileName.toLowerCase();
    if (n.endsWith('.pdf')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('El logo debe ser una imagen (JPG, PNG, WEBP).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() => _logoBusy = true);
    try {
      final name = picked.fileName.toLowerCase();
      String ext = 'png';
      if (name.endsWith('.jpg') || name.endsWith('.jpeg')) ext = 'jpg';
      if (name.endsWith('.webp')) ext = 'webp';
      await SupabaseService.uploadMyProfileLogo(
        bytes: picked.bytes,
        fileExtension: ext,
      );
      if (!mounted) return;
      widget.onSaved();
      widget.onRelatedDataChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Logo actualizado.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo subir el logo: $e')),
      );
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  Future<void> _clearProfileLogo() async {
    setState(() => _logoBusy = true);
    try {
      await SupabaseService.clearMyProfileLogo();
      if (!mounted) return;
      widget.onSaved();
      widget.onRelatedDataChanged?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  InputDecoration _fieldDecoration(
    String hint, {
    String? label,
    bool readOnly = false,
  }) {
    final theme = B2BThemeExtension.of(context);
    final radius = BorderRadius.circular(12);
    final side = BorderSide(color: theme.borderSubtle);
    return InputDecoration(
      labelText: label,
      floatingLabelBehavior:
          label == null ? FloatingLabelBehavior.never : FloatingLabelBehavior.auto,
      hintText: hint.isEmpty ? null : hint,
      hintStyle: TextStyle(fontSize: 14, color: theme.textMuted),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: theme.textSecondary,
      ),
      floatingLabelStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: theme.brand,
      ),
      filled: true,
      fillColor: readOnly ? theme.surfaceSubtle : theme.inputFill,
      border: OutlineInputBorder(borderRadius: radius, borderSide: side),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: side),
      disabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: side),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: theme.brand, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: theme.brand.withOpacity(0.55)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: theme.brand, width: 1.6),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }

  String? _ubicacionFiscalHelp() {
    switch (_role.trim().toLowerCase()) {
      case 'aliado':
        return 'Estado, ciudad y domicilio fiscal son obligatorios para solicitar pedidos.';
      case 'importador':
        return 'Estado y ciudad aparecen en el catálogo. La dirección fiscal y el enlace Maps son obligatorios para operar.';
      default:
        return null;
    }
  }

  String? _fiscalMapsHelp() {
    switch (_role.trim().toLowerCase()) {
      case 'importador':
        return 'Enlace «Compartir» de Google Maps de su almacén o domicilio fiscal. '
            'Ubica su negocio en el catálogo y permite abrir la dirección desde la app.';
      case 'aliado':
        return 'Enlace «Compartir» de Google Maps de su taller. '
            'Es obligatorio junto con RIF y dirección fiscal.';
      default:
        return 'Enlace público para abrir su domicilio fiscal en el mapa.';
    }
  }

  String _ubicacionSectionSubtitle() {
    final es = _estadoController.text.trim();
    final ci = _ciudadController.text.trim();
    if (es.isEmpty && ci.isEmpty) return 'Toque para completar ubicación';
    if (es.isNotEmpty && ci.isNotEmpty) return '$es · $ci';
    return es.isNotEmpty ? es : ci;
  }

  Widget _reputationTabHint(BuildContext context) {
    return Material(
      color: AppColors.brandBlueContainer.withOpacity(0.35),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: () => MainShellTabController.navigateToReputationTab(),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              MaterialLucideIcon(Icons.star_outline, color: Colors.amber.shade800, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Ver reputación',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const ProfileInfoIcon(
                message:
                    'Valoraciones recibidas, cierres semanales y comentarios están en la pestaña Reputación.',
                title: 'Reputación',
              ),
              MaterialLucideIcon(Icons.chevron_right, color: AppColors.textSecondary, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  bool get _termsPersisted =>
      widget.initial?.hasAcceptedCurrentTerms ?? false;

  /// Persiste términos solo después de que exista/actualice el perfil en BD.
  Future<void> _persistAcceptedTermsIfNeeded() async {
    if (!_requiresTerms) return;
    if (!_hasAcceptedTerms && !_termsPersisted) return;
    if (_termsPersisted) return;
    await SupabaseService.acceptTerms(version: TermsConfig.currentVersion);
  }

  Future<void> _submitEntrepreneur() async {
    final phone = _phoneController.text.trim();
    final rif = _rifController.text.trim();
    final cedula = _cedulaController.text.trim();
    final location = _fiscalAddressController.text.trim();

    if (phone.isEmpty || rif.isEmpty || cedula.isEmpty || location.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: AppNoticeMessage.error(
            'Completa teléfono, RIF, cédula y ubicación.',
          ),
        ),
      );
      return;
    }
    if (!_hasAcceptedTerms && !_termsPersisted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: AppNoticeMessage.error(
            'Debes aceptar los términos y la política de privacidad.',
          ),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final name = _businessNameController.text.trim();
      await SupabaseService.completeEntrepreneurRegistration(
        phone: phone,
        rif: rif,
        cedula: cedula,
        direccion: location,
        businessName: name.isEmpty ? null : name,
        termsVersion: TermsConfig.currentVersion,
      );
      await PendingSignupRoleStorage.clear();
      if (!mounted) return;
      widget.onSaved();
      widget.onEnterApp?.call();
    } catch (e, st) {
      debugPrint('completeEntrepreneurRegistration error: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: AppNoticeMessage.error(
            'No se pudo activar la cuenta emprendedor.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submit() async {
    if (_isEntrepreneurPath) {
      await _submitEntrepreneur();
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    if (_requiresTerms &&
        !_hasAcceptedTerms &&
        _role.trim().toLowerCase() != 'aliado') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Debe aceptar los términos y la política de privacidad para continuar.',
          ),
        ),
      );
      return;
    }

    // Resalta docs iniciales faltantes (no bloquea el guardado de datos).
    if (_showAliadoKycSection) {
      final kyc = _kycDocumentationSectionKey.currentState;
      if (kyc != null && !kyc.areInitialDocsComplete) {
        kyc.highlightMissingRequiredDocs();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = _kycDocumentationSectionKey.currentContext;
          if (ctx != null && ctx.mounted) {
            Scrollable.ensureVisible(
              ctx,
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              alignment: 0.12,
            );
          }
        });
      }
    }

    setState(() => _saving = true);
    try {
      final mapsUrl = SupabaseService.normalizeHttpUrl(
        _fiscalMapsUrlController.text,
      );
      if (mapsUrl != null &&
          mapsUrl != _fiscalMapsUrlController.text.trim()) {
        _fiscalMapsUrlController.text = mapsUrl;
      }
      await SupabaseService.upsertMyProfile(
        businessName: _businessNameController.text,
        rif: _rifController.text,
        role: _role,
        phone: _phoneController.text,
        estado: _estadoController.text,
        ciudad: _ciudadController.text,
        direccion: _fiscalAddressController.text,
        fiscalMapsUrl: mapsUrl ?? _fiscalMapsUrlController.text,
        legalContactName:
            _isImportadorRole ? _legalContactNameController.text : null,
        legalContactEmail:
            _isImportadorRole ? _legalContactEmailController.text : null,
        legalContactPhone:
            _isImportadorRole ? _legalContactPhoneController.text : null,
        minOrderAmountRef:
            _isImportadorRole ? _parsedMinOrderAmountRef() : null,
        minOrderCurrency:
            _isImportadorRole ? _minOrderCurrency.dbValue : null,
        updateMinimumOrder: !widget.editingOnly,
      );
      await PendingSignupRoleStorage.clear();
      await _persistAcceptedTermsIfNeeded();
      await _tryGeocodeAndSaveCoordinates();
      if (!mounted) return;
      widget.onSaved();
    } catch (e, st) {
      debugPrint('upsertMyProfile error: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: AppNoticeMessage.error(
            SupabaseService.profileSaveErrorMessage(e),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut() async {
    await AuthService.signOut();
  }

  Future<void> _submitImportadorForReview() async {
    if (_submittingImportadorReview || _saving) return;
    final termsOk =
        _hasAcceptedTerms || (widget.initial?.hasAcceptedCurrentTerms ?? false);
    if (!termsOk) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Debe aceptar los términos y la política de privacidad antes de enviar.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (!_supplyContractAccepted && !_supplyContractLocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Genere, revise y acepte el Contrato Marco de Suministro antes de enviar.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _submittingImportadorReview = true);
    try {
      final saved = await _persistProfileFromForm(validate: true);
      if (!saved) return;
      if (!_supplyContractLocked) {
        final ok =
            await _supplyContractKey.currentState?.persistAcceptanceIfNeeded() ??
                false;
        if (!ok) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No se pudo registrar la aceptación del Contrato Marco. Intente de nuevo.',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        if (mounted) setState(() => _supplyContractLocked = true);
      }
      await SupabaseService.profileSubmitImportadorForReview();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Solicitud enviada. B2B Conecta revisará su registro de mayorista.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      widget.onSaved();
      widget.onRelatedDataChanged?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: AppNoticeMessage.error(
            SupabaseService.profileSaveErrorMessage(e),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _submittingImportadorReview = false);
    }
  }

  Future<bool> _persistProfileFromForm({bool validate = true}) async {
    if (validate && !_formKey.currentState!.validate()) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Revise los campos del perfil antes de continuar.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return false;
    }
    try {
      final mapsUrl = SupabaseService.normalizeHttpUrl(
        _fiscalMapsUrlController.text,
      );
      if (mapsUrl != null &&
          mapsUrl != _fiscalMapsUrlController.text.trim()) {
        _fiscalMapsUrlController.text = mapsUrl;
      }
      await SupabaseService.upsertMyProfile(
        businessName: _businessNameController.text,
        rif: _rifController.text,
        role: _role,
        phone: _phoneController.text,
        estado: _estadoController.text,
        ciudad: _ciudadController.text,
        direccion: _fiscalAddressController.text,
        fiscalMapsUrl: mapsUrl ?? _fiscalMapsUrlController.text,
        legalContactName:
            _isImportadorRole ? _legalContactNameController.text : null,
        legalContactEmail:
            _isImportadorRole ? _legalContactEmailController.text : null,
        legalContactPhone:
            _isImportadorRole ? _legalContactPhoneController.text : null,
        minOrderAmountRef:
            _isImportadorRole ? _parsedMinOrderAmountRef() : null,
        minOrderCurrency:
            _isImportadorRole ? _minOrderCurrency.dbValue : null,
      );
      await _persistAcceptedTermsIfNeeded();
      await _tryGeocodeAndSaveCoordinates();
      if (!mounted) return false;
      widget.onRelatedDataChanged?.call();
      return true;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.profileSaveErrorMessage(e))),
      );
      return false;
    }
  }

  /// Crea/actualiza borrador mínimo para poder subir documentos KYC en onboarding.
  Future<bool> _ensureProfileForDocumentUpload() async {
    final persisted = await SupabaseService.fetchMyProfile();
    final persistedRole = persisted?.role?.trim().toLowerCase();
    final hasPersistedRole = persistedRole == 'importador' ||
        persistedRole == 'aliado' ||
        persistedRole == 'administrador';
    if (persisted != null && hasPersistedRole) {
      return true;
    }
    final businessName = _businessNameController.text.trim();
    final rif = _rifController.text.trim();
    if (businessName.isEmpty || rif.isEmpty) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Indique nombre del negocio y RIF antes de adjuntar documentos.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return false;
    }
    if (_role.trim().toLowerCase() != 'aliado') return false;
    return _persistProfileFromForm(validate: false);
  }

  /// Geocodifica el domicilio fiscal del importador o aliado (catálogo / proximidad).
  Future<void> _tryGeocodeAndSaveCoordinates() async {
    final role = _role.trim().toLowerCase();
    if (role != 'importador' && role != 'aliado') {
      return;
    }
    final dir = _fiscalAddressController.text.trim();
    final ci = _ciudadController.text.trim();
    final es = _estadoController.text.trim();
    if (dir.isEmpty || ci.isEmpty || es.isEmpty) return;
    try {
      final loc = await locationFromAddress('$dir, $ci, $es, Venezuela');
      if (loc.isEmpty) return;
      final first = loc.first;
      await SupabaseService.updateMyGeolocation(
        latitude: first.latitude,
        longitude: first.longitude,
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (widget.summaryFirst && (_persistedAsAliado || _persistedAsImportador) &&
        widget.initial?.hasActiveAccountAccess == true) {
      return ProfileOverview(
        profile: widget.initial!,
        onEdit: () async {
          await showProfileEditSheet(
            context: context,
            profile: widget.initial!,
            onSaved: widget.onSaved,
            onRelatedDataChanged: widget.onRelatedDataChanged,
          );
          if (mounted && _persistedAsAliado && !widget.omitKycDocuments) {
            MainShellTabController.registerKycDocumentationSectionKey(
                _kycDocumentationSectionKey);
          }
        },
        onSignOut: _signOut,
        accountActionsInShell: widget.accountActionsInShell,
        onChanged: widget.onRelatedDataChanged,
        documents: (_showAliadoKycSection && !widget.omitKycDocuments)
            ? ProfileKycDocumentsSection(
                key: _kycDocumentationSectionKey,
                role: 'aliado',
                profile: widget.initial,
                kycStatus: widget.initial?.kycStatus,
                beforeUpload: _ensureProfileForDocumentUpload,
                beforeSubmitReview: _persistProfileFromForm,
                registrationLocked: _aliadoRegistrationLocked,
                onTermsAccepted: widget.onTermsAccepted,
                onChanged: widget.onRelatedDataChanged,
              )
            : null,
        support: widget.overviewSupport ??
            widget.afterReputation ??
            widget.beforeSignOut,
      );
    }
    final email = _emailDisplayController.text.trim().isEmpty
        ? '—'
        : _emailDisplayController.text.trim();

    final businessName = _businessNameController.text.trim();
    final theme = B2BThemeExtension.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final mobile = width < AppBreakpoints.mobileMenu;
    final wide = width >= AppBreakpoints.mobileMenu;

    return Form(
      key: _formKey,
      child: Padding(
        padding: EdgeInsets.fromLTRB(mobile ? 0 : 4, mobile ? 0 : 4, mobile ? 0 : 4, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showCloseBar) ...[
              Row(
                children: [
                  IconButton(
                    icon: const MaterialLucideIcon(Icons.close),
                    onPressed: widget.onClose,
                    color: AppColors.textPrimary,
                  ),
                  Expanded(
                    child: Text(
                      mobile ? 'Perfil' : 'Mi Perfil B2B',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 17,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
              const SizedBox(height: 8),
            ],
            _ProfileIdentityCard(
              showIdentity: !widget.editingOnly,
              compact: mobile,
              businessName: businessName.isEmpty
                  ? (mobile ? 'Tu negocio' : 'Mi Perfil B2B')
                  : businessName,
              email: email,
              logo: _ProfileLogoBox(
                storagePath: widget.initial?.logoStoragePath,
                size: mobile ? 72 : 84,
              ),
              actions: MediaPickActionChips(
                iconOnly: true,
                imagesOnly: true,
                buttonLabel: 'Cambiar logo',
                busy: _logoBusy,
                enabled: !_saving,
                fileLabel: 'Archivo',
                onCamera: () => _pickProfileLogo(
                  channel: DocumentPickChannel.camera,
                ),
                onGallery: () => _pickProfileLogo(
                  channel: DocumentPickChannel.gallery,
                ),
                onFile: () => _pickProfileLogo(
                  channel: DocumentPickChannel.file,
                ),
                onDelete: (widget.initial?.logoStoragePath != null &&
                        widget.initial!.logoStoragePath!.trim().isNotEmpty)
                    ? _clearProfileLogo
                    : null,
              ),
            ),
            if (widget.onEnterApp != null &&
                (widget.initial?.isReadyForMainApp ?? false)) ...[
              const SizedBox(height: 16),
              _EnterAppBanner(onPressed: widget.onEnterApp!),
            ],
            SizedBox(height: mobile ? 12 : 16),
            ProfileCollapsibleSection(
              title: mobile ? 'Negocio' : 'Datos del negocio',
              subtitle: mobile
                  ? null
                  : (_isEntrepreneurPath
                      ? 'Alta rápida Minorista-Emprendedor'
                      : (businessName.isEmpty
                          ? 'Tipo de cuenta, RIF y contacto'
                          : businessName)),
              initiallyExpanded: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_canChooseEntrepreneur)
                    PublicSignupRoleSection(
                      role: _role.trim().toLowerCase() == 'importador'
                          ? PublicSignupRole.importador
                          : PublicSignupRole.aliado,
                      entrepreneurEnabled: _entrepreneurEnabled,
                      enabled: !_saving,
                      onRoleChanged: (r) {
                        setState(() {
                          _role = r == PublicSignupRole.importador
                              ? 'importador'
                              : 'aliado';
                          if (r == PublicSignupRole.importador) {
                            _entrepreneurEnabled = false;
                          }
                        });
                      },
                      onEntrepreneurChanged: (v) {
                        setState(() => _entrepreneurEnabled = v);
                      },
                    )
                  else if (_roleLocked)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Chip(
                        backgroundColor: theme.brandContainer,
                        side: BorderSide(color: theme.borderSubtle),
                        label: Text(
                          _persistedAsImportador
                              ? 'Mayorista'
                              : _persistedAsAliado
                                  ? (widget.initial?.isEntrepreneurRetailer ==
                                          true
                                      ? 'Minorista-Emprendedor'
                                      : 'Minorista')
                                  : 'Administrador',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: theme.textPrimary,
                          ),
                        ),
                      ),
                    )
                  else ...[
                    Text(
                      'Tipo de cuenta',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _RoleChoiceGrid(
                      compact: mobile,
                      showAdministrador: _showAdministradorRoleOption,
                      role: _role,
                      locked: _roleLocked,
                      saving: _saving,
                      onChanged: (r) => setState(() => _role = r),
                    ),
                  ],
                  SizedBox(height: mobile ? 14 : 18),
                  TextFormField(
                    controller: _businessNameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: _fieldDecoration(
                      mobile
                          ? 'Nombre comercial'
                          : 'Ej: Repuestos La Victoria C.A.',
                      label: mobile
                          ? 'Negocio'
                          : (_isEntrepreneurPath
                              ? 'Nombre del negocio (opcional)'
                              : 'Nombre del negocio'),
                    ),
                    onChanged: (_) => setState(() {}),
                    validator: (v) {
                      if (_isEntrepreneurPath) return null;
                      if (v == null || v.trim().isEmpty) {
                        return 'Campo obligatorio';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _rifController,
                            decoration: _fieldDecoration(
                              'J-12345678-9',
                              label: 'RIF',
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Campo obligatorio';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            decoration: _fieldDecoration(
                              '+58 412…',
                              label: 'Teléfono',
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Campo obligatorio';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    )
                  else ...[
                    TextFormField(
                      controller: _rifController,
                      decoration: _fieldDecoration(
                        'J-12345678-9',
                        label: 'RIF',
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return 'Campo obligatorio';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: _fieldDecoration(
                        '+58 412…',
                        label: 'Teléfono',
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return 'Campo obligatorio';
                        }
                        return null;
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _emailDisplayController,
                    readOnly: true,
                    decoration: _fieldDecoration(
                      '',
                      label: mobile ? 'Correo' : 'Correo electrónico',
                      readOnly: true,
                    ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeInOut,
                    alignment: Alignment.topCenter,
                    child: _isEntrepreneurPath
                        ? Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (wide)
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: TextFormField(
                                          controller: _cedulaController,
                                          decoration: _fieldDecoration(
                                            'V-12345678',
                                            label: 'Cédula de Identidad',
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: TextFormField(
                                          controller: _fiscalAddressController,
                                          maxLines: 2,
                                          decoration: _fieldDecoration(
                                            'Av. Bolívar, Local 4, Valencia',
                                            label: 'Ubicación',
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                else ...[
                                  TextFormField(
                                    controller: _cedulaController,
                                    decoration: _fieldDecoration(
                                      'V-12345678',
                                      label: 'Cédula de Identidad',
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    controller: _fiscalAddressController,
                                    maxLines: 2,
                                    decoration: _fieldDecoration(
                                      'Av. Bolívar, Local 4, Valencia',
                                      label: 'Ubicación',
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: theme.brandContainer,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: theme.borderSubtle,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        LucideIcon(
                                          LucideGlyph.sparkles,
                                          size: 18,
                                          color: theme.brand,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'Entrarás con acceso activo. '
                                            'Tendrás 8 días hábiles para tu primera '
                                            'compra y 8 semanas para completar el expediente.',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              height: 1.4,
                                              color: theme.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
            if (_requiereUbicacionFiscalCompleta) ...[
              const SizedBox(height: 12),
              ProfileCollapsibleSection(
                title: mobile ? 'Ubicación' : 'Ubicación y domicilio fiscal',
                subtitle: mobile ? null : _ubicacionSectionSubtitle(),
                initiallyExpanded: !(widget.initial?.isComplete ?? false),
                infoMessage: mobile ? null : _ubicacionFiscalHelp(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _estadoController,
                              textCapitalization: TextCapitalization.words,
                              decoration: _fieldDecoration(
                                'Miranda',
                                label: 'Estado',
                              ),
                              onChanged: (_) => setState(() {}),
                              validator: (v) {
                                if (!_requiereUbicacionFiscalCompleta) {
                                  return null;
                                }
                                if (v == null || v.trim().isEmpty) {
                                  return 'Indique el estado';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _ciudadController,
                              textCapitalization: TextCapitalization.words,
                              decoration: _fieldDecoration(
                                'Los Teques',
                                label: 'Ciudad',
                              ),
                              onChanged: (_) => setState(() {}),
                              validator: (v) {
                                if (!_requiereUbicacionFiscalCompleta) {
                                  return null;
                                }
                                if (v == null || v.trim().isEmpty) {
                                  return 'Indique la ciudad';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      )
                    else ...[
                      TextFormField(
                        controller: _estadoController,
                        textCapitalization: TextCapitalization.words,
                        decoration: _fieldDecoration(
                          'Miranda',
                          label: 'Estado',
                        ),
                        onChanged: (_) => setState(() {}),
                        validator: (v) {
                          if (!_requiereUbicacionFiscalCompleta) return null;
                          if (v == null || v.trim().isEmpty) {
                            return 'Indique el estado';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _ciudadController,
                        textCapitalization: TextCapitalization.words,
                        decoration: _fieldDecoration(
                          'Los Teques',
                          label: 'Ciudad',
                        ),
                        onChanged: (_) => setState(() {}),
                        validator: (v) {
                          if (!_requiereUbicacionFiscalCompleta) return null;
                          if (v == null || v.trim().isEmpty) {
                            return 'Indique la ciudad';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _fiscalAddressController,
                      maxLines: mobile ? 2 : 3,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: _fieldDecoration(
                        mobile ? 'Calle, local…' : 'Av. Principal, Local 12…',
                        label: mobile ? 'Dirección' : 'Dirección fiscal',
                      ),
                      validator: (v) {
                        if (!_requiereUbicacionFiscalCompleta) return null;
                        if (v == null || v.trim().isEmpty) {
                          return mobile
                              ? 'Indique la dirección'
                              : 'Indique la dirección fiscal (domicilio de la empresa)';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _fiscalMapsUrlController,
                      keyboardType: TextInputType.url,
                      decoration: _fieldDecoration(
                        'maps.app.goo.gl/…',
                        label: mobile ? 'Google Maps' : _fiscalMapsFieldLabel(),
                      ).copyWith(
                        suffixIcon: ProfileInfoIcon(
                          message: _fiscalMapsHelp() ??
                              'Pegue el enlace «Compartir» de Google Maps.',
                          title: 'Google Maps',
                        ),
                      ),
                      validator: (v) {
                        if (!_requiereUbicacionFiscalCompleta) return null;
                        final t = v?.trim() ?? '';
                        if (t.isEmpty) {
                          return mobile
                              ? 'Falta el enlace de Maps'
                              : 'Indique el enlace «Compartir» de Google Maps de su domicilio fiscal';
                        }
                        if (SupabaseService.normalizeHttpUrl(t) == null) {
                          return 'URL de Maps no válida';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ],
            if (_isImportadorRole) ...[
              const SizedBox(height: 12),
              ProfileCollapsibleSection(
                title: 'Referencia legal',
                subtitle: mobile
                    ? 'Nombre, correo y teléfono'
                    : 'Contacto legal de la compañía (obligatorio)',
                initiallyExpanded: true,
                infoMessage: mobile
                    ? null
                    : 'Datos del responsable o contacto legal. El administrador '
                        'los revisará al validar su ingreso.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _legalContactNameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: _fieldDecoration(
                        'Ej: Dra. Ana Pérez',
                        label: 'Nombre',
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        if (!_isImportadorRole) return null;
                        if (v == null || v.trim().isEmpty) {
                          return 'Indique el nombre del contacto legal';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _legalContactEmailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: _fieldDecoration(
                        'legal@empresa.com',
                        label: 'Correo',
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        if (!_isImportadorRole) return null;
                        final t = v?.trim() ?? '';
                        if (t.isEmpty) {
                          return 'Indique el correo del contacto legal';
                        }
                        if (!RegExp(r'^[\w.+-]+@[\w.-]+\.[a-zA-Z]{2,}$')
                            .hasMatch(t)) {
                          return 'Correo no válido';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _legalContactPhoneController,
                      keyboardType: TextInputType.phone,
                      decoration: _fieldDecoration(
                        '+58 412…',
                        label: 'Teléfono',
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        if (!_isImportadorRole) return null;
                        if (v == null || v.trim().isEmpty) {
                          return 'Indique el teléfono del contacto legal';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
              if (!widget.editingOnly) ...[
              const SizedBox(height: 12),
              ProfileCollapsibleSection(
                title: 'Pedido mínimo',
                subtitle: 'Monto mínimo por pedido',
                initiallyExpanded: true,
                infoMessage: mobile
                    ? null
                    : 'Si el carrito no llega a este monto, el aliado no podrá confirmar. '
                        'Vacío = sin mínimo.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<MinOrderCurrency>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: MinOrderCurrency.ref,
                          label: Text('REF'),
                        ),
                        ButtonSegment(
                          value: MinOrderCurrency.usd,
                          label: Text('Divisa'),
                        ),
                      ],
                      selected: {_minOrderCurrency},
                      onSelectionChanged: (s) {
                        setState(() => _minOrderCurrency = s.first);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _minOrderAmountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: _fieldDecoration(
                        'Ej: 100',
                        label: 'Mínimo ${_minOrderCurrency.unitLabel}',
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        if (!_isImportadorRole) return null;
                        final raw = (v ?? '').trim().replaceAll(',', '.');
                        if (raw.isEmpty) return null;
                        final n = double.tryParse(raw);
                        if (n == null) return 'Indique un monto válido';
                        if (n < 0) return 'El mínimo no puede ser negativo';
                        return null;
                      },
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _minOrderCurrency == MinOrderCurrency.usd
                          ? 'Se muestra en USD. El carrito lo compara en REF.'
                          : 'El aliado debe alcanzar este monto en el carrito. Vacío = sin mínimo.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            ],
            if (!_requiereUbicacionFiscalCompleta) ...[
              const SizedBox(height: 12),
              ProfileCollapsibleSection(
                title: mobile ? 'Dirección' : 'Dirección fiscal',
                subtitle: mobile ? null : 'Opcional',
                initiallyExpanded: false,
                child: TextFormField(
                  controller: _fiscalAddressController,
                  maxLines: mobile ? 2 : 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: _fieldDecoration(
                    mobile ? 'Calle, local…' : 'Av. Principal, Local 12…',
                    label: mobile ? 'Dirección' : 'Dirección fiscal',
                  ),
                ),
              ),
            ],
          if (!widget.editingOnly && _roleLocked && _persistedAsImportador) ...[
            const SizedBox(height: 12),
            AuthorizationStatusSection(
              key: ValueKey<int>(_authSectionTick),
              profile: widget.initial,
              termsAcceptedLocally: _hasAcceptedTerms || _termsPersisted,
            ),
          ],
          if (!widget.editingOnly && _persistedAsImportador &&
              widget.initial != null &&
              widget.initial!.hasActiveAccountAccess) ...[
            const SizedBox(height: 12),
            ImporterAcceptedPagoMetodosSection(
              profile: widget.initial!,
              onSaved: widget.onRelatedDataChanged,
            ),
            if (!_isOnboarding) ...[
              const SizedBox(height: 8),
              _reputationTabHint(context),
              if (widget.afterReputation != null) ...[
                const SizedBox(height: 12),
                widget.afterReputation!,
              ],
            ],
          ],
          if (!widget.editingOnly && _showAliadoKycSection) ...[
            const SizedBox(height: 14),
            if (!mobile)
              const ProfileSectionHeader(
                label: 'VERIFICACIÓN',
                infoTitle: 'Verificación',
                infoMessage: AliadoKycSectionHelp.verificacion,
              )
            else
              ProfileSectionHeader(
                label: 'KYC',
                infoTitle: 'Verificación',
                infoMessage: AliadoKycSectionHelp.verificacion,
              ),
            ProfileKycDocumentsSection(
              key: _kycDocumentationSectionKey,
              role: 'aliado',
              profile: widget.initial,
              kycStatus: widget.initial?.kycStatus,
              beforeUpload: _ensureProfileForDocumentUpload,
              beforeSubmitReview: _persistProfileFromForm,
              registrationLocked: _aliadoRegistrationLocked,
              onTermsAccepted: widget.onTermsAccepted,
              onChanged: () {
                _bumpAuthorizationSection();
                widget.onRelatedDataChanged?.call();
              },
            ),
          ],
          if (_showTermsSection) ...[
            const SizedBox(height: 14),
            ProfileSectionHeader(
              label: mobile ? 'TÉRMINOS' : 'TÉRMINOS LEGALES',
              infoTitle: 'Términos y privacidad',
              infoMessage: mobile
                  ? 'Debe aceptar términos y privacidad para usar B2B Conecta.'
                  : 'Tiendas tiendas minoristas e importadores deben aceptar los términos y la '
                      'política de privacidad vigentes antes de usar B2B Conecta.',
            ),
            TermsAcceptanceSection(
              accepted: _termsAccepted || _termsPersisted,
              locked: _termsPersisted,
              onAcceptedChanged: (v) {
                if (!v) return;
                setState(() {
                  _termsAccepted = true;
                  _authSectionTick++;
                });
              },
            ),
            if (_isImportadorRole) ...[
              const SizedBox(height: 12),
              SupplyFrameworkContractSection(
                key: _supplyContractKey,
                businessName: _businessNameController.text,
                rif: _rifController.text,
                legalContactName: _legalContactNameController.text,
                accepted: _supplyContractAccepted || _supplyContractLocked,
                locked: _supplyContractLocked,
                onAcceptedChanged: (v) {
                  setState(() => _supplyContractAccepted = v);
                },
              ),
            ],
          ],
          if (_showImportadorSubmitSection) ...[
            SizedBox(height: mobile ? 18 : 24),
            Text(
              widget.initial?.accountAccessStatus?.trim() ==
                      AccountAccessStatus.rejected
                  ? 'Corrija su perfil y vuelva a enviar la solicitud de ingreso.'
                  : 'Cuando complete su perfil y acepte los términos, envíe su '
                      'solicitud. Un administrador habilitará su acceso.',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: (_saving || _submittingImportadorReview)
                  ? null
                  : _submitImportadorForReview,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: _submittingImportadorReview
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      widget.initial?.accountAccessStatus?.trim() ==
                              AccountAccessStatus.rejected
                          ? (mobile
                              ? 'Reenviar solicitud'
                              : 'Reenviar solicitud de ingreso')
                          : (mobile
                              ? 'Enviar solicitud'
                              : 'Enviar solicitud de ingreso'),
                    ),
            ),
            const SizedBox(height: 8),
          ],
          if (_showGuardarPerfilButton) ...[
            SizedBox(height: mobile ? 18 : 24),
            if (widget.editingOnly)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).maybePop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.textPrimary,
                        side: BorderSide(color: theme.borderStrong),
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Cancelar',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: (_saving || _submittingImportadorReview)
                          ? null
                          : _submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _saving
                          ? SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: theme.surfaceCard,
                              ),
                            )
                          : const Text(
                              'Guardar cambios',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                  ),
                ],
              )
            else
              ElevatedButton(
                onPressed:
                    (_saving || _submittingImportadorReview) ? null : _submit,
                style: ElevatedButton.styleFrom(
                  elevation: 0,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _saving
                    ? SizedBox(
                        height: 22,
                        width: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: theme.surfaceCard,
                        ),
                      )
                    : Text(
                        _isEntrepreneurPath
                            ? (mobile
                                ? 'Activar cuenta'
                                : 'Activar y explorar catálogo')
                            : (mobile ? 'Guardar' : 'Guardar Perfil'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
              ),
          ] else
            const SizedBox(height: 16),
          if (!widget.editingOnly && widget.initial != null &&
              (widget.initial!.isAliado ||
                  widget.initial!.isImportador ||
                  widget.initial!.role?.trim().toLowerCase() ==
                      'administrador')) ...[
            const SizedBox(height: 8),
            ProfileReferralSection(
              profile: widget.initial!,
              onChanged: widget.onRelatedDataChanged ?? widget.onSaved,
            ),
            const SizedBox(height: 8),
          ],
          if (!widget.editingOnly && widget.beforeSignOut != null) ...[
            const SizedBox(height: 12),
            widget.beforeSignOut!,
          ],
          const SizedBox(height: 8),
            if (!widget.editingOnly) TextButton.icon(
              onPressed: _saving ? null : _signOut,
              icon: MaterialLucideIcon(Icons.logout, color: AppColors.textSecondary, size: 20),
              label: Text(
                mobile ? 'Salir' : 'Cerrar Sesión',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _fiscalMapsFieldLabel() {
    switch (_role.trim().toLowerCase()) {
      case 'importador':
        return 'Google Maps · almacén / domicilio';
      case 'aliado':
        return 'Google Maps · taller / domicilio';
      default:
        return 'Google Maps (opcional)';
    }
  }
}

class _ProfileLogoBox extends StatelessWidget {
  const _ProfileLogoBox({this.storagePath, this.size = 84});

  final String? storagePath;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = storagePath?.trim();
    if (p == null || p.isEmpty) {
      return BusinessLogoPlaceholder(size: size);
    }
    final radius = BorderRadius.circular(size * 0.16);
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        width: size,
        height: size,
        child: FutureBuilder<String>(
          future: SupabaseService.createSignedUrlForProfileLogo(p),
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return ColoredBox(
                color: AppColors.brandBlueContainer,
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: ThemeController.instance.isDark
                          ? AppColors.brandAccent
                          : AppColors.brandBlue,
                    ),
                  ),
                ),
              );
            }
            final url = snap.data;
            if (url == null || snap.hasError) {
              return BusinessLogoPlaceholder(size: size);
            }
            return Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => BusinessLogoPlaceholder(size: size),
            );
          },
        ),
      ),
    );
  }
}

class _ProfileIdentityCard extends StatelessWidget {
  const _ProfileIdentityCard({
    required this.businessName,
    required this.email,
    required this.logo,
    required this.actions,
    this.compact = false,
    this.showIdentity = true,
  });

  final String businessName;
  final String email;
  final Widget logo;
  final Widget actions;
  final bool compact;
  final bool showIdentity;

  @override
  Widget build(BuildContext context) {
    if (!showIdentity) {
      return Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center,
        children: [logo, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Logo del negocio', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6), actions,
        ])]);
    }
    final theme = B2BThemeExtension.of(context);
    if (compact) {
      return Material(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
            child: Column(
              children: [
                logo,
                const SizedBox(height: 10),
                actions,
                const SizedBox(height: 12),
                Text(
                  businessName,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  email,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: theme.surfaceCard,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  logo,
                  const SizedBox(height: 10),
                  actions,
                ],
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      businessName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                        color: theme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      email,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleChoiceGrid extends StatelessWidget {
  const _RoleChoiceGrid({
    required this.role,
    required this.locked,
    required this.saving,
    required this.onChanged,
    required this.showAdministrador,
    this.compact = false,
  });

  final String role;
  final bool locked;
  final bool saving;
  final ValueChanged<String> onChanged;
  final bool showAdministrador;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    Widget tile({
      required String value,
      required String label,
      required IconData icon,
    }) {
      return _RoleChoiceTile(
        label: label,
        icon: icon,
        selected: role == value,
        enabled: !locked,
        compact: compact,
        onTap: saving || locked ? null : () => onChanged(value),
      );
    }

    final importador = tile(
      value: 'importador',
      label: compact ? 'Mayorista' : 'Mayorista',
      icon: Icons.local_shipping_outlined,
    );
    final aliado = tile(
      value: 'aliado',
      label: compact ? 'Minorista' : 'Minorista',
      icon: Icons.storefront_outlined,
    );
    final admin = tile(
      value: 'administrador',
      label: compact ? 'Admin' : 'Administrador (broker)',
      icon: Icons.admin_panel_settings_outlined,
    );

    if (!showAdministrador) {
      return Row(
        children: [
          Expanded(child: importador),
          SizedBox(width: compact ? 8 : 10),
          Expanded(child: aliado),
        ],
      );
    }

    if (compact) {
      return Row(
        children: [
          Expanded(child: importador),
          const SizedBox(width: 8),
          Expanded(child: aliado),
          const SizedBox(width: 8),
          Expanded(child: admin),
        ],
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: importador),
            const SizedBox(width: 10),
            Expanded(child: aliado),
          ],
        ),
        const SizedBox(height: 10),
        admin,
      ],
    );
  }
}

class _RoleChoiceTile extends StatelessWidget {
  const _RoleChoiceTile({
    required this.label,
    required this.icon,
    required this.selected,
    this.enabled = true,
    this.compact = false,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final accent = selected ? theme.brand : theme.textSecondary;
    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: EdgeInsets.symmetric(
        vertical: compact ? 10 : 12,
        horizontal: compact ? 6 : 10,
      ),
      decoration: BoxDecoration(
        color: selected ? theme.brandContainer : theme.inputFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? theme.brand : theme.borderSubtle,
          width: selected ? 1.6 : 1,
        ),
      ),
      child: compact
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                MaterialLucideIcon(icon, size: 22, color: accent),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 11.5,
                    color:
                        selected ? theme.textPrimary : theme.textSecondary,
                  ),
                ),
              ],
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                MaterialLucideIcon(icon, size: 20, color: accent),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      height: 1.2,
                      color:
                          selected ? theme.textPrimary : theme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
    );

    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Material(
        color: theme.surfaceCard.withOpacity(0),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: content,
        ),
      ),
    );
  }
}

class _EnterAppBanner extends StatelessWidget {
  const _EnterAppBanner({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.successGreen.withOpacity(0.12),
        borderRadius: AppDecorations.radius12,
        border: Border.all(color: AppColors.successGreen.withOpacity(0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MaterialLucideIcon(Icons.check_circle, color: AppColors.successGreen, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Su cuenta está habilitada',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Ya puede acceder al panel de B2B Conecta con su catálogo, pedidos y operaciones.',
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.successGreen,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const MaterialLucideIcon(Icons.dashboard_outlined, size: 20),
            label: const Text(
              'Entrar a B2B Conecta',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
