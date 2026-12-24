import 'package:flutter/foundation.dart';
import '../services/chat_service.dart';

// =====================================================================
// FITUR: Provider Cache Filter
// FILE: lib/core/providers/filter_cache_provider.dart
// BARIS AWAL: 5 (setelah komentar ini)
// FUNGSI: Menyimpan sementara (cache) data list tag, funnel, channel, dan akun untuk filter
// =====================================================================
class FilterCacheProvider extends ChangeNotifier {
  List<Map<String, dynamic>> _tags = [];
  List<Map<String, dynamic>> _funnels = [];
  List<Map<String, dynamic>> _channels = [];
  List<Map<String, dynamic>> _accounts = [];
  String? _cachedTenantId;

  bool _isDataLoaded = false;

  String? get _activeTenantId {
    final t = ChatService.globalTenantId?.trim();
    return (t != null && t.isNotEmpty && t != 'null' && t != '0') ? t : null;
  }

  bool get _isSameTenant => _cachedTenantId == _activeTenantId;

  // Getter (pengambil data)
  List<Map<String, dynamic>> get tags => _isSameTenant ? _tags : const [];
  List<Map<String, dynamic>> get funnels => _isSameTenant ? _funnels : const [];
  List<Map<String, dynamic>> get channels => _isSameTenant ? _channels : const [];
  List<Map<String, dynamic>> get accounts => _isSameTenant ? _accounts : const [];
  bool get isDataLoaded => _isSameTenant && _isDataLoaded;

  // FITUR: Perbarui Data Filter
  /// Memperbarui semua data filter secara bersamaan dan memberitahu UI
  void updateFilterData({
    required List<Map<String, dynamic>> tags,
    required List<Map<String, dynamic>> funnels,
    required List<Map<String, dynamic>> channels,
    required List<Map<String, dynamic>> accounts,
  }) {
    _tags = tags;
    _funnels = funnels;
    _channels = channels;
    _accounts = accounts;
    _cachedTenantId = _activeTenantId;
    _isDataLoaded = true;
    notifyListeners();
  }

  // FITUR: Hapus Cache
  /// Mengosongkan/menghapus data cache filter
  void invalidateCache() {
    _tags = [];
    _funnels = [];
    _channels = [];
    _accounts = [];
    _cachedTenantId = null;
    _isDataLoaded = false;
    notifyListeners();
  }
}
