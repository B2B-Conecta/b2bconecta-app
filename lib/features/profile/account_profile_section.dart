import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/auth/auth_service.dart';
import 'package:motolink_pro_app/core/layout/app_breakpoints.dart';
import 'package:motolink_pro_app/core/utils/document_pick_utils.dart';
import 'package:motolink_pro_app/core/widgets/app_notice_message.dart';
import 'package:motolink_pro_app/core/widgets/confirm_device_sign_out.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/app/main_shell_tab.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';
import 'package:motolink_pro_app/features/profile/profile_role_labels.dart';
import 'package:motolink_pro_app/features/profile/profile_service.dart';

/// Perfil de cuenta para minorista y mayorista: logo, contacto y datos fiscales.
class AccountProfileSection extends StatefulWidget {
  const AccountProfileSection({
    super.key,
    required this.profile,
    this.onSaved,
    this.compactEditor = false,
  });

  final ProfileModel profile;
  final VoidCallback? onSaved;
  final bool compactEditor;

  @override
  State<AccountProfileSection> createState() => _AccountProfileSectionState();
}

class _AccountProfileSectionState extends State<AccountProfileSection> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _rifCtrl = TextEditingController();
  final _estadoCtrl = TextEditingController();
  final _ciudadCtrl = TextEditingController();
  final _direccionCtrl = TextEditingController();
  final _mapsCtrl = TextEditingController();
  final _legalNameCtrl = TextEditingController();
  final _legalEmailCtrl = TextEditingController();
  final _legalPhoneCtrl = TextEditingController();

  String? _logoUrl;
  Uint8List? _previewBytes;
  String? _previewExt;
  bool _clearLogo = false;
  bool _saving = false;
  bool _touched = false;
  bool _dirty = false;
  bool _fiscalExpanded = false;
  bool _legalExpanded = false;
  String? _nameError;
  String? _mapsError;
  String? _legalEmailError;

  @override
  void initState() {
    super.initState();
    _hydrate();
  }

  @override
  void didUpdateWidget(covariant AccountProfileSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.id != widget.profile.id ||
        (!_dirty &&
            _signature(oldWidget.profile) != _signature(widget.profile))) {
      _hydrate();
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _rifCtrl.dispose();
    _estadoCtrl.dispose();
    _ciudadCtrl.dispose();
    _direccionCtrl.dispose();
    _mapsCtrl.dispose();
    _legalNameCtrl.dispose();
    _legalEmailCtrl.dispose();
    _legalPhoneCtrl.dispose();
    super.dispose();
  }

  String _signature(ProfileModel profile) {
    return [
      profile.businessName,
      profile.phone,
      profile.rif,
      profile.estado,
      profile.ciudad,
      profile.direccion,
      profile.fiscalMapsUrl,
      profile.logoStoragePath,
      profile.legalContactName,
      profile.legalContactEmail,
      profile.legalContactPhone,
      profile.email,
    ].join('|');
  }

  void _hydrate() {
    final profile = widget.profile;
    final email =
        Supabase.instance.client.auth.currentUser?.email ?? profile.email ?? '';
    _nameCtrl.text = profile.businessName?.trim() ?? '';
    _phoneCtrl.text = profile.phone?.trim() ?? '';
    _emailCtrl.text = email;
    _rifCtrl.text = profile.rif?.trim() ?? '';
    _estadoCtrl.text = profile.estado?.trim() ?? '';
    _ciudadCtrl.text = profile.ciudad?.trim() ?? '';
    _direccionCtrl.text = profile.direccion?.trim() ?? '';
    _mapsCtrl.text = profile.fiscalMapsUrl?.trim() ?? '';
    _legalNameCtrl.text = profile.legalContactName?.trim() ?? '';
    _legalEmailCtrl.text = profile.legalContactEmail?.trim() ?? '';
    _legalPhoneCtrl.text = profile.legalContactPhone?.trim() ?? '';
    _previewBytes = null;
    _previewExt = null;
    _clearLogo = false;
    _dirty = false;
    _touched = false;
    _nameError = null;
    _mapsError = null;
    _legalEmailError = null;
    _loadLogo(profile.logoStoragePath);
  }

  Future<void> _loadLogo(String? path) async {
    final trimmed = path?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      if (mounted) setState(() => _logoUrl = null);
      return;
    }
    try {
      final url = await ProfileService.createSignedUrlForProfileLogo(trimmed);
      if (!mounted) return;
      setState(() => _logoUrl = url);
    } catch (_) {
      if (!mounted) return;
      setState(() => _logoUrl = null);
    }
  }

  String get _initials {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return '?';
    final parts =
        name.split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase();
  }

  String get _roleLabel {
    if (widget.profile.isEntrepreneurRetailer) {
      return 'Minorista-Emprendedor';
    }
    return ProfileRoleLabels.labelEs(widget.profile.role);
  }

  void _markDirty() {
    _dirty = true;
    if (_touched) {
      setState(() {
        _nameError = _nameCtrl.text.trim().isEmpty
            ? 'El nombre comercial es obligatorio.'
            : null;
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _pickLogo() async {
    final picked = await pickProfileImageBytes(context);
    if (!mounted || picked == null) return;
    final name = picked.fileName.toLowerCase();
    if (name.endsWith('.pdf')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('El logo debe ser una imagen (JPG, PNG, WEBP).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    var ext = 'png';
    if (name.endsWith('.jpg') || name.endsWith('.jpeg')) ext = 'jpg';
    if (name.endsWith('.webp')) ext = 'webp';
    setState(() {
      _previewBytes = picked.bytes;
      _previewExt = ext;
      _clearLogo = false;
      _dirty = true;
    });
  }

  void _restoreInitials() {
    setState(() {
      _previewBytes = null;
      _previewExt = null;
      _clearLogo = true;
      _dirty = true;
    });
  }

  bool _validate() {
    final nameMissing = _nameCtrl.text.trim().isEmpty;
    final maps = _mapsCtrl.text.trim();
    final mapsInvalid =
        maps.isNotEmpty && ProfileService.normalizeHttpUrl(maps) == null;
    final legalEmail = _legalEmailCtrl.text.trim();
    final legalEmailInvalid = widget.profile.isImportador &&
        legalEmail.isNotEmpty &&
        !RegExp(r'^[\w.+-]+@[\w.-]+\.[a-zA-Z]{2,}$').hasMatch(legalEmail);
    setState(() {
      _touched = true;
      _nameError = nameMissing ? 'El nombre comercial es obligatorio.' : null;
      _mapsError = mapsInvalid ? 'URL de Maps no válida' : null;
      _legalEmailError = legalEmailInvalid ? 'Correo no válido' : null;
      if (mapsInvalid || legalEmailInvalid) {
        _fiscalExpanded = _fiscalExpanded || mapsInvalid;
        _legalExpanded = _legalExpanded || legalEmailInvalid;
      }
    });
    return !nameMissing && !mapsInvalid && !legalEmailInvalid;
  }

  Future<void> _geocode() async {
    final dir = _direccionCtrl.text.trim();
    final city = _ciudadCtrl.text.trim();
    final state = _estadoCtrl.text.trim();
    if (dir.isEmpty || city.isEmpty || state.isEmpty) return;
    try {
      final loc = await locationFromAddress('$dir, $city, $state, Venezuela');
      if (loc.isEmpty) return;
      await ProfileService.updateMyGeolocation(
        latitude: loc.first.latitude,
        longitude: loc.first.longitude,
      );
    } catch (_) {}
  }

  Future<void> _save() async {
    if (_saving || !_validate()) return;
    final role = widget.profile.role?.trim().toLowerCase();
    if (role != 'aliado' && role != 'importador') return;

    setState(() => _saving = true);
    try {
      final maps = _mapsCtrl.text.trim();
      final normalizedMaps =
          maps.isEmpty ? '' : (ProfileService.normalizeHttpUrl(maps) ?? maps);
      await ProfileService.upsertMyProfile(
        businessName: _nameCtrl.text,
        rif: _rifCtrl.text,
        role: role!,
        phone: _phoneCtrl.text,
        estado: _estadoCtrl.text,
        ciudad: _ciudadCtrl.text,
        direccion: _direccionCtrl.text,
        fiscalMapsUrl: normalizedMaps,
        legalContactName:
            widget.profile.isImportador ? _legalNameCtrl.text : null,
        legalContactEmail:
            widget.profile.isImportador ? _legalEmailCtrl.text : null,
        legalContactPhone:
            widget.profile.isImportador ? _legalPhoneCtrl.text : null,
        minOrderAmountRef: widget.profile.minOrderAmountRef,
        minOrderCurrency: widget.profile.minOrderCurrency,
        updateMinimumOrder: false,
      );
      if (_clearLogo) {
        await ProfileService.clearMyProfileLogo();
      } else if (_previewBytes != null && _previewExt != null) {
        await ProfileService.uploadMyProfileLogo(
          bytes: _previewBytes!,
          fileExtension: _previewExt!,
        );
      }
      await _geocode();
      if (!mounted) return;
      _dirty = false;
      widget.onSaved?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cambios guardados.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: AppNoticeMessage.error(
            ProfileService.profileSaveErrorMessage(e),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _decoration(
    B2BThemeExtension theme, {
    required String label,
    String? hint,
    String? errorText,
    bool readOnly = false,
  }) {
    final radius = BorderRadius.circular(12);
    final side = BorderSide(color: theme.borderSubtle);
    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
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
      disabledBorder:
          OutlineInputBorder(borderRadius: radius, borderSide: side),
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

  Widget _logoPreview(B2BThemeExtension theme) {
    final showInitials = _clearLogo ||
        (_previewBytes == null && (_logoUrl == null || _logoUrl!.isEmpty));
    final initials = Text(
      _initials,
      style: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: theme.brand,
      ),
    );
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: theme.brandContainer,
        shape: BoxShape.circle,
        border: Border.all(color: theme.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: showInitials
          ? initials
          : _previewBytes != null
              ? Image.memory(
                  _previewBytes!,
                  fit: BoxFit.cover,
                  width: 72,
                  height: 72,
                )
              : Image.network(
                  _logoUrl!,
                  fit: BoxFit.cover,
                  width: 72,
                  height: 72,
                  errorBuilder: (_, __, ___) => initials,
                ),
    );
  }

  Widget _accordion({
    required B2BThemeExtension theme,
    required String title,
    required String subtitle,
    required bool expanded,
    required ValueChanged<bool> onChanged,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: _saving ? null : () => onChanged(!expanded),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: theme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  child: LucideIcon(
                    LucideGlyph.chevronDown,
                    size: 18,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: expanded
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: child,
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMenu;
    final subtitle = widget.profile.isImportador
        ? 'Nombre comercial, logo y contacto de tu negocio.'
        : 'Nombre comercial, logo y contacto de tu tienda.';

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Container(
          padding:
              EdgeInsets.all(widget.compactEditor ? 4 : (mobile ? 16 : 24)),
          decoration: widget.compactEditor
              ? null
              : BoxDecoration(
                  color: theme.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.borderSubtle),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!widget.compactEditor) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: theme.brandContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: LucideIcon(
                        LucideGlyph.user,
                        size: 18,
                        color: theme.brand,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Perfil de cuenta',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: theme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.35,
                              color: theme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
              ],
              Row(
                children: [
                  _logoPreview(theme),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextButton.icon(
                          onPressed: _saving ? null : _pickLogo,
                          icon: LucideIcon(
                            LucideGlyph.image,
                            size: 16,
                            color: theme.brand,
                          ),
                          label: Text(
                            'Cambiar foto',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: theme.brand,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _saving ? null : _restoreInitials,
                          child: Text(
                            'Restaurar iniciales',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: theme.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _nameCtrl,
                enabled: !_saving,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _markDirty(),
                decoration: _decoration(
                  theme,
                  label: 'Nombre comercial',
                  hint: 'Nombre de tu negocio',
                  errorText: _nameError,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailCtrl,
                readOnly: true,
                enableInteractiveSelection: true,
                decoration: _decoration(
                  theme,
                  label: 'Correo electrónico',
                  readOnly: true,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'El correo de la sesión no se puede cambiar desde aquí.',
                style: TextStyle(fontSize: 12, color: theme.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phoneCtrl,
                enabled: !_saving,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                onChanged: (_) => _markDirty(),
                decoration: _decoration(
                  theme,
                  label: 'Teléfono de contacto',
                  hint: 'Teléfono o WhatsApp del negocio',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Rol: $_roleLabel',
                style: TextStyle(fontSize: 12, color: theme.textSecondary),
              ),
              const SizedBox(height: 8),
              _accordion(
                theme: theme,
                title: 'Datos fiscales y dirección',
                subtitle: 'RIF, estado, ciudad y domicilio fiscal',
                expanded: _fiscalExpanded,
                onChanged: (value) => setState(() => _fiscalExpanded = value),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _rifCtrl,
                      enabled: !_saving,
                      onChanged: (_) => _markDirty(),
                      decoration: _decoration(
                        theme,
                        label: 'RIF',
                        hint: 'J-XXXXXXXXX',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _estadoCtrl,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => _markDirty(),
                      decoration: _decoration(theme, label: 'Estado'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _ciudadCtrl,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => _markDirty(),
                      decoration: _decoration(theme, label: 'Ciudad'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _direccionCtrl,
                      enabled: !_saving,
                      maxLines: 2,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => _markDirty(),
                      decoration: _decoration(
                        theme,
                        label: 'Dirección fiscal',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _mapsCtrl,
                      enabled: !_saving,
                      keyboardType: TextInputType.url,
                      onChanged: (_) => _markDirty(),
                      decoration: _decoration(
                        theme,
                        label: 'Google Maps',
                        hint: 'maps.app.goo.gl/…',
                        errorText: _mapsError,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.profile.isImportador) ...[
                const SizedBox(height: 4),
                _accordion(
                  theme: theme,
                  title: 'Referencia legal',
                  subtitle: 'Nombre, correo y teléfono del contacto legal',
                  expanded: _legalExpanded,
                  onChanged: (value) => setState(() => _legalExpanded = value),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _legalNameCtrl,
                        enabled: !_saving,
                        textCapitalization: TextCapitalization.words,
                        onChanged: (_) => _markDirty(),
                        decoration: _decoration(theme, label: 'Nombre'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _legalEmailCtrl,
                        enabled: !_saving,
                        keyboardType: TextInputType.emailAddress,
                        onChanged: (_) => _markDirty(),
                        decoration: _decoration(
                          theme,
                          label: 'Correo',
                          errorText: _legalEmailError,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _legalPhoneCtrl,
                        enabled: !_saving,
                        keyboardType: TextInputType.phone,
                        onChanged: (_) => _markDirty(),
                        decoration: _decoration(theme, label: 'Teléfono'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Divider(height: 1, color: theme.borderSubtle),
              const SizedBox(height: 16),
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.brand,
                    foregroundColor: theme.surfaceCard,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: _saving
                      ? SizedBox(
                          width: 22,
                          height: 22,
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
          ),
        ),
      ),
    );
  }
}

/// Accesos de cuenta en el perfil móvil de minorista y mayorista.
class AccountProfileOptions extends StatelessWidget {
  const AccountProfileOptions({
    super.key,
    required this.profile,
  });

  final ProfileModel profile;

  void _openAlerts() {
    if (profile.isAliado) {
      MainShellTabController.navigateToAliadoProfileSubTab(
        MainShellTabController.aliadoProfileAlertasTab,
      );
      return;
    }
    MainShellTabController.navigateToAliadoProfileSubTab(1);
  }

  void _openSecurity() {
    if (profile.isAliado) {
      MainShellTabController.navigateToAliadoProfileSubTab(
        MainShellTabController.aliadoProfileSeguridadTab,
      );
      return;
    }
    MainShellTabController.navigateToAliadoProfileSubTab(2);
  }

  @override
  Widget build(BuildContext context) {
    final theme = B2BThemeExtension.of(context);
    final danger = Theme.of(context).colorScheme.error;

    Widget row({
      required LucideGlyph icon,
      required String label,
      required VoidCallback onTap,
      Color? color,
    }) {
      final fg = color ?? theme.textPrimary;
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(
            children: [
              LucideIcon(icon, size: 18, color: fg),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              LucideIcon(
                LucideGlyph.chevronRight,
                size: 16,
                color: theme.textMuted,
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Opciones de cuenta',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          row(
            icon: LucideGlyph.user,
            label: 'Perfil de cuenta',
            onTap: () {
              MainShellTabController.navigateToAliadoProfileSubTab(
                profile.isAliado
                    ? MainShellTabController.aliadoProfileDatosTab
                    : 0,
              );
            },
          ),
          row(
            icon: LucideGlyph.shieldCheck,
            label: 'Cuenta y seguridad',
            onTap: _openSecurity,
          ),
          row(
            icon: LucideGlyph.bell,
            label: 'Preferencias de notificaciones',
            onTap: _openAlerts,
          ),
          Divider(height: 12, color: theme.borderSubtle),
          row(
            icon: LucideGlyph.logOut,
            label: 'Cerrar sesión',
            color: danger,
            onTap: () {
              confirmDeviceSignOut(
                context,
                onSignOut: AuthService.signOut,
              );
            },
          ),
        ],
      ),
    );
  }
}
