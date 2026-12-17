import 'order_message_attachment.dart';
import 'order_message_audience.dart';

/// Mensaje de pedido (`transaction_request_messages`), con audiencia intermediada.
class TransactionRequestMessageModel {
  const TransactionRequestMessageModel({
    required this.id,
    required this.transactionRequestId,
    required this.authorId,
    required this.authorRole,
    required this.body,
    this.createdAt,
    this.attachments = const [],
    this.audience = OrderMessageAudience.adminAliado,
  });

  final String id;
  final String transactionRequestId;
  final String authorId;
  final String authorRole;
  final String body;
  final DateTime? createdAt;
  final List<OrderMessageAttachment> attachments;

  /// `shared` | `admin_aliado` | `admin_importador`.
  final String audience;

  bool get isFromAdmin => authorRole.trim() == 'administrador';

  bool get isFromImportador => authorRole.trim() == 'importador';

  bool get isFromAliado => authorRole.trim() == 'aliado';

  bool get isPrivateAdminChannel =>
      audience == OrderMessageAudience.adminAliado ||
      audience == OrderMessageAudience.adminImportador;

  factory TransactionRequestMessageModel.fromJson(Map<String, dynamic> json) {
    final rawAudience = json['audience']?.toString().trim() ?? '';
    return TransactionRequestMessageModel(
      id: json['id']?.toString() ?? '',
      transactionRequestId: json['transaction_request_id']?.toString() ?? '',
      authorId: json['author_id']?.toString() ?? '',
      authorRole: json['author_role']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      attachments: parseOrderMessageAttachments(json['attachments']),
      audience: OrderMessageAudience.isValid(rawAudience)
          ? rawAudience
          : OrderMessageAudience.shared,
    );
  }
}
