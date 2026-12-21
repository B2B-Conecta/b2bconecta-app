import 'package:flutter/material.dart';

import 'package:motolink_pro_app/app/theme/b2b_theme_extension.dart';
import 'package:motolink_pro_app/core/data/supabase_access.dart';
import 'package:motolink_pro_app/core/widgets/lucide_icon.dart';
import 'package:motolink_pro_app/features/admin/unified_action_dialog.dart';

/// Tipo de conversación persistido en `public.user_chat_inbox_visibility`.
abstract final class ChatInboxThreadKind {
  static const String directAdmin = 'direct_admin';
  static const String order = 'order';
  static const String consultation = 'consultation';
}

/// Estado inmutable de hilos quitados de la bandeja para el usuario actual.
class ChatInboxVisibilityState {
  const ChatInboxVisibilityState({
    this.directAdmin = const <String>{},
    this.order = const <String>{},
    this.consultation = const <String>{},
  });

  static const ChatInboxVisibilityState empty = ChatInboxVisibilityState();

  final Set<String> directAdmin;
  final Set<String> order;
  final Set<String> consultation;

  bool isHidden(String kind, String threadKey) {
    final key = threadKey.trim();
    if (key.isEmpty) return false;
    return switch (kind) {
      ChatInboxThreadKind.directAdmin => directAdmin.contains(key),
      ChatInboxThreadKind.order => order.contains(key),
      ChatInboxThreadKind.consultation => consultation.contains(key),
      _ => false,
    };
  }

  ChatInboxVisibilityState withHidden(String kind, String threadKey) {
    final key = threadKey.trim();
    if (key.isEmpty) return this;
    return switch (kind) {
      ChatInboxThreadKind.directAdmin => ChatInboxVisibilityState(
          directAdmin: <String>{...directAdmin, key},
          order: order,
          consultation: consultation,
        ),
      ChatInboxThreadKind.order => ChatInboxVisibilityState(
          directAdmin: directAdmin,
          order: <String>{...order, key},
          consultation: consultation,
        ),
      ChatInboxThreadKind.consultation => ChatInboxVisibilityState(
          directAdmin: directAdmin,
          order: order,
          consultation: <String>{...consultation, key},
        ),
      _ => this,
    };
  }

  ChatInboxVisibilityState withRestored(String kind, String threadKey) {
    final key = threadKey.trim();
    if (key.isEmpty) return this;
    return switch (kind) {
      ChatInboxThreadKind.directAdmin => ChatInboxVisibilityState(
          directAdmin: <String>{...directAdmin}..remove(key),
          order: order,
          consultation: consultation,
        ),
      ChatInboxThreadKind.order => ChatInboxVisibilityState(
          directAdmin: directAdmin,
          order: <String>{...order}..remove(key),
          consultation: consultation,
        ),
      ChatInboxThreadKind.consultation => ChatInboxVisibilityState(
          directAdmin: directAdmin,
          order: order,
          consultation: <String>{...consultation}..remove(key),
        ),
      _ => this,
    };
  }
}

/// Persistencia por usuario de «Quitar de mi bandeja» / «Restaurar conversación».
class ChatInboxVisibilityService {
  ChatInboxVisibilityService._();

  static const String _table = 'user_chat_inbox_visibility';

  static Future<ChatInboxVisibilityState> fetchForCurrentUser() async {
    final uid = SupabaseAccess.currentUserId;
    if (uid == null || uid.trim().isEmpty) {
      return ChatInboxVisibilityState.empty;
    }
    final rows = await SupabaseAccess.client
        .from(_table)
        .select('thread_kind, thread_key')
        .eq('user_id', uid);
    final direct = <String>{};
    final orders = <String>{};
    final consultations = <String>{};
    for (final raw in rows) {
      final kind = raw['thread_kind']?.toString().trim() ?? '';
      final key = raw['thread_key']?.toString().trim() ?? '';
      if (key.isEmpty) continue;
      switch (kind) {
        case ChatInboxThreadKind.directAdmin:
          direct.add(key);
        case ChatInboxThreadKind.order:
          orders.add(key);
        case ChatInboxThreadKind.consultation:
          consultations.add(key);
      }
    }
    return ChatInboxVisibilityState(
      directAdmin: Set<String>.unmodifiable(direct),
      order: Set<String>.unmodifiable(orders),
      consultation: Set<String>.unmodifiable(consultations),
    );
  }

  static Future<bool> isHiddenOnServer({
    required String kind,
    required String threadKey,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    final key = threadKey.trim();
    if (uid == null || uid.trim().isEmpty || key.isEmpty) return false;
    final rows = await SupabaseAccess.client
        .from(_table)
        .select('thread_key')
        .eq('user_id', uid)
        .eq('thread_kind', kind)
        .eq('thread_key', key)
        .limit(1);
    return rows.isNotEmpty;
  }

  static Future<void> hide({
    required String kind,
    required String threadKey,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    final key = threadKey.trim();
    if (uid == null || uid.trim().isEmpty || key.isEmpty) {
      throw StateError('Sesión finalizada');
    }
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await SupabaseAccess.client.from(_table).upsert(
      <String, dynamic>{
        'user_id': uid,
        'thread_kind': kind,
        'thread_key': key,
        'hidden_at': nowIso,
        'updated_at': nowIso,
      },
      onConflict: 'user_id,thread_kind,thread_key',
    );
  }

  static Future<void> restore({
    required String kind,
    required String threadKey,
  }) async {
    final uid = SupabaseAccess.currentUserId;
    final key = threadKey.trim();
    if (uid == null || uid.trim().isEmpty || key.isEmpty) {
      throw StateError('Sesión finalizada');
    }
    await SupabaseAccess.client
        .from(_table)
        .delete()
        .eq('user_id', uid)
        .eq('thread_kind', kind)
        .eq('thread_key', key);
  }
}

/// Confirmación reutilizable para «Archivar conversación» (Web y Móvil, Light/Dark).
Future<bool> confirmHideConversationFromInbox(
  BuildContext context, {
  required String conversationLabel,
  required bool isOrderThread,
}) async {
  final result = await UnifiedActionDialog.show<bool>(
    context: context,
    builder: (dialogContext) {
      final theme = B2BThemeExtension.of(dialogContext);
      final bodyStyle = TextStyle(
        fontSize: 13.5,
        height: 1.45,
        color: theme.textSecondary,
      );
      return UnifiedActionDialog(
        title: 'Archivar conversación',
        subtitle: conversationLabel.trim().isEmpty ? null : conversationLabel,
        glyph: LucideGlyph.eyeOff,
        tone: UnifiedActionTone.info,
        primaryLabel: 'Archivar conversación',
        onPrimary: () => Navigator.of(dialogContext).pop(true),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Este ajuste aplica solo a tu bandeja. La otra parte conservará '
              'la conversación visible en la suya.',
              style: bodyStyle,
            ),
            const SizedBox(height: 10),
            Text(
              isOrderThread
                  ? 'Se conservan el historial, los adjuntos y los acuerdos '
                      'registrados. Podrás consultarla desde el pedido o '
                      'desarchivarla desde el filtro «Archivados».'
                  : 'Se conservan el historial y los adjuntos. Podrás '
                      'desarchivarla en cualquier momento desde el filtro '
                      '«Archivados».',
              style: bodyStyle,
            ),
            const SizedBox(height: 10),
            Text(
              'Si llega un mensaje nuevo, la conversación volverá a mostrarse '
              'automáticamente en tu bandeja.',
              style: bodyStyle.copyWith(
                color: theme.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    },
  );
  return result == true;
}
