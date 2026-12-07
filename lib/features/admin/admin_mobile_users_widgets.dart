import 'package:flutter/material.dart';

import 'package:motolink_pro_app/core/layout/admin_mobile_widgets.dart';
import 'package:motolink_pro_app/features/kyc/account_access_status.dart';
import 'package:motolink_pro_app/features/kyc/kyc_status.dart';
import 'package:motolink_pro_app/features/profile/profile_model.dart';

String mobileAccountName(ProfileModel profile) {
  final name = profile.businessName?.trim() ?? '';
  final email = profile.email?.trim() ?? '';
  if (name.isNotEmpty) return name;
  return email.isNotEmpty ? email : 'Cuenta sin nombre';
}

String mobileAccountSubtitle(ProfileModel profile) {
  final role = switch (profile) {
    _ when profile.isOwner => 'Super Admin',
    _ when profile.isAdministrador => 'Administración',
    _ when profile.isImportador => 'Mayorista',
    _ when profile.isAliado => 'Tienda minorista',
    _ => 'Usuario',
  };
  final city = profile.ciudad?.trim() ?? '';
  return city.isEmpty ? role : '$role · $city';
}

bool mobileAccountHasPendingKyc(ProfileModel profile) =>
    profile.isAliado &&
    (profile.kycStatus == KycStatus.pendiente ||
        profile.kycStatus == KycStatus.enRevision ||
        (profile.accountAccessStatus == AccountAccessStatus.pendingReview &&
            profile.kycStatus == null));

class AdminMobileAccountStatus extends StatelessWidget {
  const AdminMobileAccountStatus(this.profile, {super.key});

  final ProfileModel profile;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = switch (profile.accountAccessStatus) {
      _ when profile.isDeactivated => (
          'Desactivada',
          AdminMobilePillTone.danger
        ),
      AccountAccessStatus.rejected => (
          'Suspendida',
          AdminMobilePillTone.danger
        ),
      _ when mobileAccountHasPendingKyc(profile) => (
          'KYC pendiente',
          AdminMobilePillTone.warning
        ),
      AccountAccessStatus.pendingReview => (
          'Por revisar',
          AdminMobilePillTone.warning
        ),
      AccountAccessStatus.draft => ('Borrador', AdminMobilePillTone.neutral),
      AccountAccessStatus.active => ('Activa', AdminMobilePillTone.success),
      null when profile.isAdministrador => (
          'Activa',
          AdminMobilePillTone.success
        ),
      _ => ('Sin estado', AdminMobilePillTone.neutral),
    };
    return AdminMobilePill(label, tone: tone);
  }
}
