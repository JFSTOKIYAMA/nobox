import 'package:flutter/foundation.dart';
import '../services/chat_service.dart';

// =====================================================================
// FITUR: Provider Cache Percakapan Baru
// FILE: lib/core/providers/new_conversation_cache_provider.dart
// BARIS AWAL: 5 (setelah komentar ini)
// FUNGSI: Menyimpan sementara (cache) data kontak, grup, channel, dll untuk membuat percakapan baru
// =====================================================================
class NewConversationCacheProvider extends ChangeNotifier {
  List<Map<String, dynamic>> _contacts = [];
  List<Map<String, dynamic>> _groups = [];
  List<Map<String, dynamic>> _channels = [];
  List<Map<String, dynamic>> _accounts = [];
  List<Map<String, dynamic>> _links = [];
  List<Map<String, dynamic>> _campaigns = [];
  String? _cachedTenantId;

  bool _isDataLoaded = false;

  String? get _activeTenantId {
    final t = ChatService.globalTenantId?.trim();
    return (t != null && t.isNotEmpty && t != 'null' && t != '0') ? t : null;
  }

  bool get _isSameTenant => _cachedTenantId == _activeTenantId;

  // Getter (pengambil data)
  List<Map<String, dynamic>> get contacts => _isSameTenant ? _contacts : const [];
  List<Map<String, dynamic>> get groups => _isSameTenant ? _groups : const [];
  List<Map<String, dynamic>> get channels => _isSameTenant ? _channels : const [];
  List<Map<String, dynamic>> get accounts => _isSameTenant ? _accounts : const [];
  List<Map<String, dynamic>> get links => _isSameTenant ? _links : const [];
  List<Map<String, dynamic>> get campaigns => _isSameTenant ? _campaigns : const [];
  bool get isDataLoaded => _isSameTenant && _isDataLoaded;

  // FITUR: Perbarui Data Percakapan
  /// Memperbarui semua data setup percakapan sekaligus dan memberitahu UI
  void updateConversationData({
    required List<Map<String, dynamic>> contacts,
    required List<Map<String, dynamic>> groups,
    required List<Map<String, dynamic>> channels,
    required List<Map<String, dynamic>> accounts,
    required List<Map<String, dynamic>> links,
    required List<Map<String, dynamic>> campaigns,
  }) {
    _contacts = contacts;
    _groups = groups;
    _channels = channels;
    _accounts = accounts;
    _links = links;
    _campaigns = campaigns;
    _cachedTenantId = _activeTenantId;
    _isDataLoaded = true;
    notifyListeners();
  }

  // FITUR: Hapus Cache
  /// Mengosongkan/menghapus data cache percakapan baru
  void invalidateCache() {
    _contacts = [];
    _groups = [];
    _channels = [];
    _accounts = [];
    _links = [];
    _campaigns = [];
    _cachedTenantId = null;
    _isDataLoaded = false;
    notifyListeners();
  }
}
