/// Fila de aceptación del Contrato Marco (RPC / tabla).
class SupplyFrameworkContractAcceptance {
  const SupplyFrameworkContractAcceptance({
    required this.id,
    required this.profileId,
    required this.businessName,
    required this.rif,
    required this.actsOnOwnBehalf,
    this.representativeName,
    this.representativeTitle,
    required this.templateVersion,
    required this.fingerprint,
    required this.storagePath,
    required this.acceptedAt,
    required this.acceptedBy,
    this.supersededAt,
  });

  final String id;
  final String profileId;
  final String businessName;
  final String rif;
  final bool actsOnOwnBehalf;
  final String? representativeName;
  final String? representativeTitle;
  final String templateVersion;
  final String fingerprint;
  final String storagePath;
  final DateTime acceptedAt;
  final String acceptedBy;
  final DateTime? supersededAt;

  bool get isActive => supersededAt == null;

  factory SupplyFrameworkContractAcceptance.fromJson(Map<String, dynamic> json) {
    DateTime? parseTs(dynamic raw) {
      final s = raw?.toString();
      if (s == null || s.isEmpty) return null;
      return DateTime.tryParse(s);
    }

    return SupplyFrameworkContractAcceptance(
      id: json['id']?.toString() ?? '',
      profileId: json['profile_id']?.toString() ?? '',
      businessName: json['business_name']?.toString() ?? '',
      rif: json['rif']?.toString() ?? '',
      actsOnOwnBehalf: json['acts_on_own_behalf'] == true,
      representativeName: json['representative_name']?.toString(),
      representativeTitle: json['representative_title']?.toString(),
      templateVersion: json['template_version']?.toString() ?? '',
      fingerprint: json['fingerprint']?.toString() ?? '',
      storagePath: json['storage_path']?.toString() ?? '',
      acceptedAt: parseTs(json['accepted_at']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      acceptedBy: json['accepted_by']?.toString() ?? '',
      supersededAt: parseTs(json['superseded_at']),
    );
  }
}
