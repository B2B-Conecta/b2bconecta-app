import 'package:motolink_pro_app/app/config/brand_copy.dart';

class InAppNotificationModel {
  const InAppNotificationModel({
    required this.id,
    required this.userId,
    required this.title,
    required this.body,
    required this.type,
    required this.isRead,
    required this.createdAt,
    this.relatedId,
    this.channelAudience,
    this.productName,
    this.aliadoBusinessName,
  });

  final String id;
  final String userId;
  final String title;
  final String body;
  final String type;
  final bool isRead;
  final DateTime createdAt;
  final String? relatedId;

  /// Canal del mensaje asociado (`admin_aliado` | `admin_importador` | `shared`).
  final String? channelAudience;
  final String? productName;
  final String? aliadoBusinessName;

  factory InAppNotificationModel.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['created_at']?.toString();
    return InAppNotificationModel(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? '',
      title: BrandCopy.display(json['title']?.toString().trim() ?? ''),
      body: BrandCopy.display(json['body']?.toString().trim() ?? ''),
      type: json['type']?.toString().trim() ?? 'mensaje',
      isRead: json['is_read'] == true,
      createdAt: DateTime.tryParse(createdRaw ?? '') ?? DateTime.now(),
      relatedId: _nullableText(json['related_id']),
      channelAudience: _nullableText(json['channel_audience']),
      productName: _nullableText(json['product_name']),
      aliadoBusinessName: _nullableText(json['aliado_business_name']),
    );
  }

  InAppNotificationModel copyWith({
    bool? isRead,
    String? title,
    String? body,
    String? channelAudience,
    String? productName,
    String? aliadoBusinessName,
  }) {
    return InAppNotificationModel(
      id: id,
      userId: userId,
      title: title ?? this.title,
      body: body ?? this.body,
      type: type,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt,
      relatedId: relatedId,
      channelAudience: channelAudience ?? this.channelAudience,
      productName: productName ?? this.productName,
      aliadoBusinessName: aliadoBusinessName ?? this.aliadoBusinessName,
    );
  }

  static String? _nullableText(dynamic v) {
    final s = v?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }
}
