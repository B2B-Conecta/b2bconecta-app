import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/data/supabase_access.dart';

import '../orders/shared/order_message_pick.dart';

typedef ChatRow = Map<String, dynamic>;

class DirectAdminService {
  static final _db = SupabaseAccess.client;
  static String? get user => SupabaseAccess.currentUserId;

  static Future<String> open(String? merchant) async =>
      await _db.rpc('direct_admin_open', params: {'p_merchant': merchant}) as String;

  static Future<List<ChatRow>> inbox({String? thread, int offset = 0}) async {
    final data = await _db.rpc('direct_admin_inbox',
        params: {'p_thread': thread, 'p_offset': offset});
    return List<ChatRow>.from(data as List);
  }

  static Future<List<ChatRow>> messages(String thread, {int? before}) async {
    var query = _db.from('direct_admin_messages').select().eq('thread_id', thread);
    if (before != null) query = query.lt('seq', before);
    return query.order('seq', ascending: false).limit(50);
  }

  static RealtimeChannel subscribe(String thread, void Function() refresh) =>
      _db.channel('direct-admin:$thread:${DateTime.now().microsecondsSinceEpoch}')
        .onPostgresChanges(event: PostgresChangeEvent.insert, schema: 'public',
          table: 'direct_admin_messages', filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq, column: 'thread_id', value: thread),
          callback: (_) => refresh()).subscribe();

  static Future<void> send(String thread, String key, String text, String? order) async {
    await _db.rpc('direct_admin_send', params: {
      'p_thread': thread, 'p_client': key, 'p_body': text, 'p_request': order,
    });
  }

  static final _media = _db.storage.from('direct-admin-media');

  static Future<String> mediaUrl(String path) => _media.createSignedUrl(path, 300);

  static Future<void> sendMedia(String thread, String key, String text,
      String? order, PreparedOrderAttachment file) async {
    final sender = user;
    if (sender == null) throw StateError('Sesión finalizada');
    final path = '$thread/$sender/$key/${file.fileName}';
    try {
      await _media.uploadBinary(path, file.bytes,
          fileOptions: FileOptions(contentType: file.mime));
    } on StorageException catch (e) {
      // A retry after a lost response may find its immutable upload already present.
      if (e.statusCode != '409' && e.error != 'Duplicate' &&
          !e.message.toLowerCase().contains('already exists')) rethrow;
    }
    await _db.rpc('direct_admin_send_media', params: {
      'p_thread': thread, 'p_client': key, 'p_body': text,
      'p_request': order, 'p_file': file.fileName,
    });
  }

  static Future<void> read(String thread, int seq) async {
    await _db.rpc('direct_admin_read', params: {'p_thread': thread, 'p_seq': seq});
  }

  static Future<int> unread() async => await _db.rpc('direct_admin_unread') as int;
}
