import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../app_config.dart';
import '../model/message.dart';
import '../services/chat_service.dart';
import '../services/signalr_service.dart';
import '../model/conversation.dart';
import '../model/api_response.dart';
import '../services/push_notification_service.dart';
import 'package:flutter/foundation.dart';
import 'dart:async';
import '../../presentation/widgets/authenticated_avatar.dart';

// =====================================================================
// FITUR: Provider Chat Utama
// FILE: lib/core/providers/chat_provider.dart
// BARIS AWAL: 13 (setelah komentar ini)
// FUNGSI: Mengelola state daftar chat utama, pagination, fitur pencarian, filter lanjutan, dan integrasi SignalR
// =====================================================================
class ChatProvider with ChangeNotifier {
  final ChatService _chatService = ChatService();
  List<ChatModel> _chats = [];
  // Master list berisi SEMUA percakapan (semua status) yang terakhir berhasil
  // di-load/fetch dari server saat tab aktif adalah 'All'. Dipakai sebagai
  // sumber truth untuk filter lokal (All/Unassigned/Assigned/Resolved) agar
  // perpindahan tab instan & badge tab tidak ikut hilang/terpotong.
  List<ChatModel> _allMasterChats = [];

  ChatProvider() {
    // Muat persisted state HANYA SEKALI di awal; jangan diulang di fetchChats().
    _loadPersistedState();
  }
  bool _isLoading = false;
  bool _isLoadingArchived = false;
  bool get isLoadingArchived => _isLoadingArchived;
  String? _error;
  // Error khusus dari fetchChats() (memuat daftar percakapan).
  // Dipisah dari _error karena _error juga dipakai aksi lain (arsip, tag, dll).
  String? _fetchError;
  Timer? _signalRRefreshTimer;

  // ANR/perf: penulisan SharedPreferences di-debounce agar tidak menulis
  // berulang-ulang (per item chat) saat fetch/refresh.
  Timer? _saveReadDebounce;
  Timer? _savePinnedDebounce;
  Timer? _saveArchivedDebounce;

  // Debounce pemanggilan server saat user berpindah-pindah tab filter dengan
  // cepat. Memastikan server hanya di-hit sekali untuk tab terakhir yang dipilih.
  Timer? _tabFetchDebounce;

  // ANR FIX: Batch notifyListeners to prevent UI freeze when multiple
  // SignalR events arrive rapidly (e.g., message burst).
  Timer? _notifyDebounce;
  bool _pendingNotify = false;

  // Cache waktu terakhir reference data (funnels/tags/agents/links/accounts/
  // contacts) diambil. Data ini tidak perlu di-fetch ulang setiap polling.
  DateTime? _lastReferenceDataFetch;

  // Guard agar refreshFirstPage tidak berjalan bertumpuk (mis. banyak event
  // SignalR datang bersamaan) yang bisa membuat UI sibuk dan terasa freeze.
  bool _isRefreshingFirstPage = false;
  bool _pendingRefreshFirstPage = false;

  // Pagination state
  static const int _pageSize = 25;
  int _currentSkip = 0;
  bool _isLoadingMore = false;
  bool _hasMore = true;

  String _searchQuery = '';
  String _activeFilter = 'All'; // All, Unassigned, Assigned, Resolved

  String? _filterMuteAi;
  String? _filterReadStatus;
  String? _filterChannel;
  String? _filterChatType;

  // New Advanced Filters
  List<String> _filterAccountIds = [];
  String? _filterContact;
  String? _filterLink;
  String? _filterGroup;
  String? _filterCampaign;
  String? _filterFunnel;
  String? _filterDeal;
  String? _filterTags;
  String? _filterHumanAgent;

  // Persisted local state
  Set<String> _pinnedIds = {};
  Set<String> _archivedIds = {};
  // Peta waktu pengarsipan lokal (RoomId → DateTime) untuk mengurutkan daftar
  // arsip berdasarkan waktu pengarsipan terakhir (DESC).
  final Map<String, DateTime> _archivedTimestamps = {};
  Set<String> _readIds = {};
  Set<String> _starredMessageIds = {};
  final List<Map<String, dynamic>> _starredMessages = [];

  bool _isDisposed = false;

  // Request tracking untuk mencegah race condition saat ganti tab cepat
  int _fetchGeneration = 0;

  /// Debounced notifyListeners to batch rapid updates (ANR prevention)
  /// Call this instead of notifyListeners() in hot paths (SignalR handlers, etc.)
  void _notifyDebounced() {
    if (_isDisposed) return;
    if (_pendingNotify) return; // Already scheduled

    _pendingNotify = true;
    _notifyDebounce?.cancel();
    _notifyDebounce = Timer(const Duration(milliseconds: 16), () {
      // ~1 frame
      if (!_isDisposed) {
        _pendingNotify = false;
        notifyListeners();
      }
    });
  }

  // FIX: Unread Override Shield
  // Backend kadang mereturn UnreadCount = 0 pada API/SignalR jika aplikasi sedang berjalan di foreground,
  // padahal User belum membuka room tersebut. Map ini memaksa nilai unread count lokal tetap eksis
  // sampai User benar-benar meng-klik/membuka (markAsRead) room tersebut.
  final Map<String, int> _localUnreadOverrides = {};

  static const String _pinnedKey = 'pinned_chats';
  static const String _archivedKey = 'archived_chats';
  static const String _cachedArchivedListKey = 'cached_archived_list';
  static const String _readKey = 'read_chats';
  static const String _starredKey = 'starred_messages';
  static const String _starredDataKey = 'starred_messages_data';
  // Key untuk menyimpan nama kontak yang sudah di-save user secara lokal
  static const String _savedContactNamesKey = 'saved_contact_names';
  // Key untuk menyimpan data lokasi kontak secara lokal
  static const String _savedContactLocationsKey = 'saved_contact_locations';
  // Key untuk menyimpan override pesan lokal (supaya bertahan saat hot restart)
  static const String _localOverridesKey = 'local_overrides';
  // Key untuk menyimpan nama agent yang diassign agar tidak revert saat tombol back atau refresh
  static const String _savedAgentNamesKey = 'saved_agent_names';
  // Key untuk menyimpan status block/unblock lokal agar kontak baru tidak otomatis dianggap terblokir oleh backend NoBox
  static const String _savedBlockStatesKey = 'saved_block_states';
  // Key untuk menyimpan cache avatar URL terbaru dari DetailRoom
  static const String _cachedAvatarUrlsKey = 'cached_avatar_urls';

  // Map: roomId → nama kontak yang sudah disave (persisten melewati hot restart & refresh)
  Map<String, String> _savedContactNames = {};
  // Map: id → waktu terakhir user mengedit nama kontak secara lokal di aplikasi
  final Map<String, DateTime> _localContactEditTimestamps = {};
  // Waktu terakhir direktori kontak (Contact/List & Links/List) di-refresh
  DateTime? _lastContactsDirectoryFetch;
  // Waktu terakhir direktori kontak / links berhasil disinkronkan dari server
  DateTime? _lastDirectorySyncSuccessAt;
  // Map: roomId → data lokasi kontak {Country, State, City, Address, Postal}
  Map<String, Map<String, String>> _savedContactLocations = {};
  // Map: roomId → nama agent yang ditugaskan (persisten melewati refresh & restart)
  Map<String, String> _savedAgentNames = {};
  // Map: roomId → status blokir lokal (true=blocked, false=unblocked)
  Map<String, bool> _savedBlockStates = {};
  // Map: roomId → URL avatar terbaru (diambil dari DetailRoom, untuk menggantikan URL stale dari list API)
  Map<String, String> _cachedAvatarUrls = {};
  final Set<String> _pendingAvatarPrefetches = {};
  // Map: id → waktu terakhir user mengedit foto profil/avatar kontak secara lokal di aplikasi
  final Map<String, DateTime> _localAvatarEditTimestamps = {};
  // Map: roomId → funnel name (optimistic local cache agar tidak tertimpa fetchChats)
  Map<String, String> _savedContactFunnels = {};
  // Map: roomId → list tag names (optimistic local cache agar tidak tertimpa fetchChats)
  Map<String, List<String>> _savedContactTags = {};
  final Map<String, DateTime> _lastTagSyncTimes = {};
  // Map: roomId → notes (optimistic local cache agar tidak tertimpa fetchChats)
  Map<String, String> _savedContactNotes = {};
  // Map: roomId → list of note objects (untuk dukungan full CRUD multi-notes)
  Map<String, List<Map<String, dynamic>>> _savedContactNotesList = {};
  // Map: roomId → IDEXT dari Link (WhatsApp phone, Telegram user ID/username, dll)
  final Map<String, String> _savedContactIdExts = {};

  /// Ekstrak IDEXT murni dari objek Link (Chatlinkcontact / LeadLink).
  /// Mengambil dari IdExt, ExtId, Extra (JSON/Map), LinkTmp, atau Link.
  /// JANGAN mengambil dari Contact / ContactReal.
  String extractIdExtFromLink(dynamic linkObj) {
    return ChatService.extractIdExtFromLinkMap(linkObj);
  }

  /// Ambil IDEXT yang tersimpan di memori/cache untuk room tertentu
  String? getSavedContactIdExt(String roomId) {
    return _savedContactIdExts[roomId];
  }

  /// Simpan IDEXT dari Link ke memori dan sinkronkan ke ChatModel
  void saveCachedContactIdExt(String roomId, String idExt) {
    final clean = idExt.trim();
    if (clean.isEmpty) return;
    _savedContactIdExts[roomId] = clean;
    bool updated = false;
    for (int i = 0; i < _chats.length; i++) {
      if (_chats[i].id == roomId && _chats[i].idExt != clean) {
        _chats[i] = _chats[i].copyWith(idExt: clean);
        updated = true;
      }
    }
    for (int i = 0; i < _allMasterChats.length; i++) {
      if (_allMasterChats[i].id == roomId &&
          _allMasterChats[i].idExt != clean) {
        _allMasterChats[i] = _allMasterChats[i].copyWith(idExt: clean);
        updated = true;
      }
    }
    if (updated) {
      notifyListeners();
    }
  }

  /// Resolve IDEXT secara akurat dari Link yang terkait dengan percakapan ini
  String resolveEffectiveContactIdExt(ChatModel chat) {
    // 1. Cek dari memori cache lokal
    if (_savedContactIdExts.containsKey(chat.id) &&
        _savedContactIdExts[chat.id]!.isNotEmpty) {
      return _savedContactIdExts[chat.id]!;
    }
    // 2. Cek dari chat.idExt
    if (chat.idExt.isNotEmpty) {
      _savedContactIdExts[chat.id] = chat.idExt;
      return chat.idExt;
    }
    // 3. Cek dari cache DetailRoom jika ada (d['Contact'] adalah Link untuk room ini)
    if (_detailRoomCache.containsKey(chat.id)) {
      final rawDetail = _detailRoomCache[chat.id];
      if (rawDetail != null) {
        final d = rawDetail['Data'] is Map
            ? rawDetail['Data'] as Map
            : rawDetail;
        final contactLink = d['Contact'] is Map
            ? d['Contact'] as Map
            : const {};
        final fromDetail = extractIdExtFromLink(contactLink);
        if (fromDetail.isNotEmpty) {
          saveCachedContactIdExt(chat.id, fromDetail);
          return fromDetail;
        }
      }
    }
    // 4. Cek dari _cachedLinks (mencocokkan LinkId dari room)
    final targetLinkId = chat.contactId.isNotEmpty ? chat.contactId : chat.link;
    if (_cachedLinks != null &&
        _cachedLinks!.isNotEmpty &&
        targetLinkId.isNotEmpty) {
      for (final l in _cachedLinks!) {
        final lId = (l['Id'] ?? l['id'])?.toString();
        if (lId != null && lId == targetLinkId) {
          final fromLink = extractIdExtFromLink(l);
          if (fromLink.isNotEmpty) {
            saveCachedContactIdExt(chat.id, fromLink);
            return fromLink;
          }
        }
      }
    }
    // 5. Cek dari _cachedContacts LeadLinks
    if (_cachedContactsResponse?.data != null &&
        _cachedContactsResponse!.data!.isNotEmpty) {
      for (final contact in _cachedContactsResponse!.data!) {
        final ctId = (contact['Id'] ?? contact['id'])?.toString();
        if (ctId != null && ctId == chat.ctRealId) {
          final leadLinks = contact['LeadLinks'] ?? contact['Links'];
          if (leadLinks is List) {
            // Cocokkan berdasarkan LinkId terlebih dahulu
            for (final lItem in leadLinks) {
              if (lItem is Map) {
                final lId = lItem['Id']?.toString();
                if (lId != null &&
                    (lId == chat.contactId || lId == chat.link)) {
                  final fromLead = extractIdExtFromLink(lItem);
                  if (fromLead.isNotEmpty) {
                    saveCachedContactIdExt(chat.id, fromLead);
                    return fromLead;
                  }
                }
              }
            }
            // Jika LinkId tidak cocok, cocokkan berdasarkan ChId
            for (final lItem in leadLinks) {
              if (lItem is Map) {
                final chId = (lItem['ChId'] ?? lItem['Channel'])?.toString();
                if (chId != null && chId == chat.chId) {
                  final fromLead = extractIdExtFromLink(lItem);
                  if (fromLead.isNotEmpty) {
                    saveCachedContactIdExt(chat.id, fromLead);
                    return fromLead;
                  }
                }
              }
            }
          }
        }
      }
    }
    // 6. Cek fallback extId dari chat jika sudah berasal dari Link
    if (chat.extId.isNotEmpty) {
      return chat.extId;
    }
    // JANGAN fallback ke nomor telepon Contact!
    return '';
  }

  /// Mendapatkan status blokir yang akurat dan melindunginya dari nilai default keliru pada API NoBox untuk kontak baru
  bool resolveIsBlocked(String roomId, bool serverIsBlocked) {
    if (_savedBlockStates.containsKey(roomId)) {
      return _savedBlockStates[roomId]!;
    }
    return serverIsBlocked;
  }

  /// Cek apakah suatu room sedang diarsipkan secara lokal atau di state memori.
  /// HANYA mencocokkan berdasarkan RoomId (dan varian numeriknya).
  /// TIDAK lagi mencocokkan contactId/ctRealId/link/extId agar status arsip
  /// sebuah percakapan lama TIDAK "menular" ke room BARU milik kontak yang sama.
  bool isRoomArchived(String roomId) {
    if (roomId.isEmpty) return false;

    // Bangun semua varian ID kandidat untuk pencocokan fleksibel:
    // - roomId mentah (bisa mengandung prefix tenant_channel, mis. "1022_14949")
    // - varian angka murni ("102214949")
    // - bagian setelah underscore untuk ID komposit ("1022_14949" -> "14949")
    final candidates = <String>{
      roomId,
      roomId.replaceAll(RegExp(r'[^0-9]'), ''),
      if (roomId.contains('_')) roomId.split('_').last,
    }..removeWhere((s) => s.isEmpty);

    // Bentuk numerik dari setiap id yang sudah diarsipkan untuk pencocokan silang.
    final archivedNumerics = _archivedIds
        .map((id) => id.replaceAll(RegExp(r'[^0-9]'), ''))
        .where((id) => id.isNotEmpty)
        .toSet();

    for (final candidate in candidates) {
      if (_archivedIds.contains(candidate)) return true;
      final candidateNumeric = candidate.replaceAll(RegExp(r'[^0-9]'), '');
      if (candidateNumeric.isNotEmpty &&
          archivedNumerics.contains(candidateNumeric)) {
        return true;
      }
    }

    final idx = _chats.indexWhere((c) {
      for (final candidate in candidates) {
        if (c.id == candidate) return true;
        final cNumeric = c.id.replaceAll(RegExp(r'[^0-9]'), '');
        final candidateNumeric = candidate.replaceAll(RegExp(r'[^0-9]'), '');
        if (cNumeric.isNotEmpty &&
            candidateNumeric.isNotEmpty &&
            cNumeric == candidateNumeric) {
          return true;
        }
      }
      return false;
    });
    if (idx != -1) {
      final c = _chats[idx];
      if (c.isArchived) return true;
      if (_archivedIds.contains(c.id)) return true;
      final cNumeric = c.id.replaceAll(RegExp(r'[^0-9]'), '');
      if (cNumeric.isNotEmpty && archivedNumerics.contains(cNumeric))
        return true;
    }
    return false;
  }

  ChatModel _applyAgentOverride(ChatModel chat) {
    var updatedChat = chat;
    // FIX: Jangan pernah override status percakapan yang sudah Resolved atau Archived!
    if (chat.status.toLowerCase() == 'resolved' || chat.isArchived) {
      return updatedChat;
    }
    final cleanNumeric = chat.id.replaceAll(RegExp(r'[^0-9]'), '');
    final persistedAgent =
        _savedAgentNames[chat.id] ??
        (chat.contactId.isNotEmpty ? _savedAgentNames[chat.contactId] : null) ??
        (cleanNumeric.isNotEmpty ? _savedAgentNames[cleanNumeric] : null);
    if (persistedAgent != null) {
      if (persistedAgent.isNotEmpty && persistedAgent != 'Unassigned') {
        updatedChat = updatedChat.copyWith(
          agentName: persistedAgent,
          status: 'Assigned',
        );
      } else {
        updatedChat = updatedChat.copyWith(agentName: '', status: 'Unassigned');
      }
    }
    if (_savedBlockStates.containsKey(chat.id)) {
      updatedChat = updatedChat.copyWith(
        isBlocked: _savedBlockStates[chat.id]!,
      );
    }
    return updatedChat;
  }

  // Map: roomId → list of ignored server times (used to ignore stale data after deleting a message)
  Map<String, List<String>> _ignoredServerTimes = {};

  void ignoreServerTime(String roomId, String time) {
    if (time.isEmpty) return;
    if (!_ignoredServerTimes.containsKey(roomId)) {
      _ignoredServerTimes[roomId] = [];
    }
    _ignoredServerTimes[roomId]!.add(time);
    if (!time.endsWith('Z')) {
      _ignoredServerTimes[roomId]!.add('${time}Z');
    } else {
      _ignoredServerTimes[roomId]!.add(time.substring(0, time.length - 1));
    }
  }

  // Tracking pesan yang dihapus secara lokal agar tidak tertimpa oleh data server usang
  final Map<String, Set<String>> _deletedMessageIds = {};
  final Map<String, Set<String>> _deletedMessageContents = {};
  final Set<String> _roomsWithDeletions = {};
  Map<String, String> _deletionTimestamps = {};

  void recordDeletedMessage(
    String roomId, {
    String? msgId,
    String? content,
    String? rawTime,
  }) {
    if (roomId.isEmpty) return;
    _roomsWithDeletions.add(roomId);
    _deletionTimestamps[roomId] = DateTime.now().toUtc().toIso8601String();
    _saveDeletionTimestamps();
    if (rawTime != null && rawTime.isNotEmpty) {
      ignoreServerTime(roomId, rawTime);
    }
    if (msgId != null && msgId.isNotEmpty) {
      _deletedMessageIds.putIfAbsent(roomId, () => <String>{}).add(msgId);
    }
    if (content != null && content.trim().isNotEmpty) {
      _deletedMessageContents
          .putIfAbsent(roomId, () => <String>{})
          .add(content.trim().toLowerCase());
    }
  }

  bool isMessageDeleted(
    String roomId, {
    String? msgId,
    String? content,
    String? rawTime,
  }) {
    if (roomId.isEmpty) return false;
    if (rawTime != null && _isTimeIgnored(roomId, rawTime)) return true;
    if (msgId != null &&
        msgId.isNotEmpty &&
        (_deletedMessageIds[roomId]?.contains(msgId) ?? false))
      return true;
    if (content != null && content.trim().isNotEmpty) {
      final clean = content.trim().toLowerCase();
      if (_deletedMessageContents[roomId]?.contains(clean) ?? false)
        return true;
    }
    return false;
  }

  // Map: roomId -> bool (true if recently received message was from us)
  // Digunakan untuk melindungi flag isMe yang akurat dari TerimaPesan agar tidak ditimpa
  // oleh data TerimaSubSpv (Conversation.fromJson) yang logika isLastMessageFromMe-nya lebih lemah.
  // Ini krusial ketika agen membalas pesan dari aplikasi native (seperti Telegram) langsung.
  Map<String, bool> _recentIsMeFlags = {};

  // Track pesan yang baru saja dikirim oleh aplikasi ini (roomId -> Map<cleanContent, DateTime>)
  // Mencegah echo SignalR atau refresh API menganggap pesan agen sebagai pesan masuk (isLastMessageFromMe = false)
  final Map<String, Map<String, DateTime>> _recentSentMessages = {};

  void recordRecentSentMessage(String roomId, String text) {
    if (roomId.isEmpty || text.isEmpty) return;
    final clean = text.trim().toLowerCase();
    _recentSentMessages.putIfAbsent(roomId, () => {})[clean] = DateTime.now();
    _recentIsMeFlags[roomId] = true;

    // Auto-cleanup pesan lebih dari 3 menit
    _recentSentMessages[roomId]!.removeWhere(
      (_, time) => DateTime.now().difference(time).inMinutes >= 3,
    );
  }

  bool isRecentMessageFromMe(String roomId, String text) {
    if (roomId.isEmpty) return false;
    final sentMap = _recentSentMessages[roomId];
    if (sentMap != null && sentMap.isNotEmpty) {
      final clean = text.trim().toLowerCase();
      for (final entry in sentMap.entries) {
        if (DateTime.now().difference(entry.value).inMinutes < 3) {
          if (clean == entry.key ||
              (clean.isNotEmpty && entry.key.contains(clean)) ||
              (entry.key.isNotEmpty && clean.contains(entry.key))) {
            return true;
          }
        }
      }
    }
    return _recentIsMeFlags[roomId] == true;
  }

  bool _isTimeIgnored(String roomId, String serverTimeStr) {
    if (serverTimeStr.isEmpty) return false;
    final ignoredTimes = _ignoredServerTimes[roomId];
    if (ignoredTimes == null || ignoredTimes.isEmpty) return false;

    if (ignoredTimes.contains(serverTimeStr)) return true;

    final serverTime = DateTime.tryParse(
      serverTimeStr.endsWith('Z') ? serverTimeStr : '${serverTimeStr}Z',
    );
    if (serverTime == null) return false;

    for (final ignoredStr in ignoredTimes) {
      final ignoredTime = DateTime.tryParse(
        ignoredStr.endsWith('Z') ? ignoredStr : '${ignoredStr}Z',
      );
      if (ignoredTime != null) {
        // Toleransi perbedaan milidetik (kurang dari 1 detik)
        if (serverTime.difference(ignoredTime).inMilliseconds.abs() < 1000) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> _saveDeletionTimestamps() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'deletion_timestamps',
        jsonEncode(_deletionTimestamps),
      );
    } catch (_) {}
  }

  /// Helper untuk mengecek apakah data server benar-benar lebih baru daripada data lokal.
  /// Melindungi dari bug server NoBox yang tidak me-rewind waktu/pesan saat ada pesan yang dihapus.
  bool _isServerDataNewer({
    required String roomId,
    required String serverTimeStr,
    required String serverLastMsg,
    required DateTime? localTime,
  }) {
    final lowerServerMsg = serverLastMsg.trim().toLowerCase();
    if (serverLastMsg == 'Site.Inbox.DeletedMessage' ||
        lowerServerMsg.contains('site.inbox.')) {
      return false;
    }

    if (isMessageDeleted(
      roomId,
      content: serverLastMsg,
      rawTime: serverTimeStr,
    )) {
      return false;
    }

    final isIgnored = _isTimeIgnored(roomId, serverTimeStr);
    if (isIgnored) return false;

    final serverTime = DateTime.tryParse(
      serverTimeStr.endsWith('Z') ? serverTimeStr : '${serverTimeStr}Z',
    );
    if (serverTime == null) return false;

    // Jika terjadi penghapusan pesan di room ini, serverTime HARUS lebih baru dari waktu penghapusan,
    // bukan sekadar lebih baru dari waktu pesan lokal yang tersisa!
    final deletionTimeStr = _deletionTimestamps[roomId];
    if (deletionTimeStr != null) {
      final deletionTime = DateTime.tryParse(
        deletionTimeStr.endsWith('Z') ? deletionTimeStr : '${deletionTimeStr}Z',
      );
      if (deletionTime != null) {
        if (!serverTime.isAfter(deletionTime)) {
          return false;
        }
      }
    }

    if (localTime == null) return true;

    final bool isAfterLocal = serverTime.isAfter(localTime);
    if (!isAfterLocal) return false;

    // Grace period untuk override yang baru saja dibuat (< 10 detik lalu)
    final overrideCreatedAtStr = _overrideTimestamps[roomId];
    if (overrideCreatedAtStr != null) {
      final overrideCreatedAt = DateTime.tryParse(
        overrideCreatedAtStr.endsWith('Z')
            ? overrideCreatedAtStr
            : '${overrideCreatedAtStr}Z',
      );
      if (overrideCreatedAt != null) {
        final age = DateTime.now()
            .toUtc()
            .difference(overrideCreatedAt)
            .inSeconds;
        if (age >= 0 && age < 10) {
          return false;
        }
      }
    }

    return true;
  }

  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMore => _hasMore;
  String? get error => _error;
  String? get fetchError => _fetchError;
  String get searchQuery => _searchQuery;
  String get activeFilter => _activeFilter;
  List<Map<String, dynamic>>? get cachedAccounts =>
      _cachedAccounts ?? _chatService.cachedAccounts;

  String? get filterMuteAi => _filterMuteAi;
  String? get filterReadStatus => _filterReadStatus;
  String? get filterChannel => _filterChannel;
  String? get filterChatType => _filterChatType;

  List<String> get filterAccountIds => _filterAccountIds;
  String? get filterContact => _filterContact;
  String? get filterLink => _filterLink;
  String? get filterGroup => _filterGroup;
  String? get filterCampaign => _filterCampaign;
  String? get filterFunnel => _filterFunnel;
  String? get filterDeal => _filterDeal;
  String? get filterTags => _filterTags;
  String? get filterHumanAgent => _filterHumanAgent;

  /// Mengembalikan true jika ada filter lanjutan yang aktif (digunakan untuk indikator badge)
  bool get hasActiveAdvancedFilters =>
      _filterMuteAi != null ||
      _filterReadStatus != null ||
      _filterChannel != null ||
      _filterChatType != null ||
      _filterAccountIds.isNotEmpty ||
      _filterContact != null ||
      _filterLink != null ||
      _filterGroup != null ||
      _filterCampaign != null ||
      _filterFunnel != null ||
      _filterDeal != null ||
      _filterTags != null ||
      _filterHumanAgent != null;

  /// Menghitung total jumlah filter yang sedang aktif (termasuk filter status tab).
  int get activeFiltersCount {
    int count = 0;
    if (_filterMuteAi != null) count++;
    if (_filterReadStatus != null) count++;
    if (_filterChannel != null) count++;
    if (_filterChatType != null) count++;
    if (_filterAccountIds.isNotEmpty) count += _filterAccountIds.length;
    if (_filterContact != null) count++;
    if (_filterLink != null) count++;
    if (_filterGroup != null) count++;
    if (_filterCampaign != null) count++;
    if (_filterFunnel != null) count++;
    if (_filterDeal != null) count++;
    if (_filterTags != null) count++;
    if (_filterHumanAgent != null) count++;
    if (_activeFilter != 'All' && _activeFilter != 'Semua') count++;
    return count;
  }

  /// Mengembalikan true jika ada filter apapun yang aktif (advanced + status tab).
  bool get hasAnyActiveFilter => activeFiltersCount > 0;

  void setSearchQuery(String query) {
    _searchQuery = query;
    if (_cachedContactsResponse == null && query.isNotEmpty) {
      getContactsResponse().then((_) {
        if (!_isDisposed) notifyListeners();
      });
    }
    notifyListeners();
  }

  /// Mencari kontak dari direktori server (buku alamat NoBox)
  List<Map<String, dynamic>> searchServerContacts(String query) {
    if (query.trim().isEmpty) return [];
    final list = _cachedContactsResponse?.data ?? [];
    final q = query.trim().toLowerCase();
    return list.where((item) {
      final name = (item['Name'] ?? item['Nm'] ?? '').toString().toLowerCase();
      final hp =
          (item['Hp'] ?? item['Phone'] ?? item['Mobile'] ?? item['Telp'] ?? '')
              .toString()
              .toLowerCase();
      return name.contains(q) || hp.contains(q);
    }).toList();
  }

  void setActiveFilter(String filter) {
    if (_activeFilter == filter) return; // skip jika sama
    _activeFilter = filter;
    // Reset pagination karena filter berubah
    _currentSkip = 0;
    _hasMore = true;
    // TIDAK kosongkan _chats di sini → list lama tetap tampil selama fetch

    // INSTAN: filter lokal dari master list agar UI langsung ter-update tanpa
    // menunggu response server (0ms delay). Ini juga mencegah badge tab lain
    // menjadi 0 dan percakapan di tab 'All' tidak terpotong.
    if (_allMasterChats.isNotEmpty) {
      switch (filter) {
        case 'All':
          _chats = List.from(_allMasterChats);
          break;
        case 'Unassigned':
          _chats = _allMasterChats
              .where((c) => c.status == 'Unassigned')
              .toList();
          break;
        case 'Assigned':
          _chats = _allMasterChats
              .where((c) => c.status == 'Assigned')
              .toList();
          break;
        case 'Resolved':
          _chats = _allMasterChats
              .where((c) => c.status == 'Resolved')
              .toList();
          break;
      }
    }

    // Increment generation untuk cancel request lama secara implisit
    _fetchGeneration++;
    final currentGen = _fetchGeneration;
    notifyListeners(); // Update UI secara instan

    // Debounce 400ms: jika user mengetuk tab berpindah-pindah cepat, server hanya
    // dipanggil 1 kali untuk tab terakhir yang dipilih (mencegah request bertumpuk).
    _tabFetchDebounce?.cancel();
    _tabFetchDebounce = Timer(const Duration(milliseconds: 400), () {
      fetchChats(generation: currentGen);
    });
  }

  // FITUR: Filter Lanjutan
  /// Terapkan filter lanjutan dan picu pengambilan data ulang (fresh fetch).
  ///
  /// Semua parameter ID harus berupa raw ID, bukan display name:
  /// - [contact]    → CtId (ID kontak)
  /// - [link]       → LinkTmp / ID link  (client-side filtered)
  /// - [group]      → Id group           (server-side filtered)
  /// - [campaign]   → Id campaign        (server-side filtered)
  /// - [funnel]     → Id funnel          (client-side filtered)
  /// - [deal]       → Id deal            (server-side filtered)
  /// - [tags]       → Id tag             (client-side filtered)
  /// - [humanAgent] → Id / UserId agent  (client-side filtered)
  ///
  /// **Jalur 1 – Server-Side** (dikirim via EqualityFilter ke backend):
  ///   Account, Contact, Group, Campaign, Deal
  ///
  /// **Jalur 2 – Client-Side** (di-remove dari payload, filter lokal .where()):
  ///   ChatType, ReadStatus, Link, Funnel, Tag, HumanAgent
  void applyAdvancedFilters({
    String? muteAi,
    String? readStatus,
    String? channel,
    String? chatType,
    List<String>? accountIds,
    String? contact,
    String? link,
    String? group,
    String? campaign,
    String? funnel,
    String? deal,
    String? tags,
    String? humanAgent,
  }) {
    _filterMuteAi = muteAi;
    _filterReadStatus = readStatus;
    _filterChannel = channel;
    _filterChatType = chatType;
    _filterAccountIds = accountIds ?? [];
    _filterContact = contact;
    _filterLink = link;
    _filterGroup = group;
    _filterCampaign = campaign;
    _filterFunnel = funnel;
    _filterDeal = deal;
    _filterTags = tags;
    _filterHumanAgent = humanAgent;
    // Reset pagination lalu trigger fresh fetch dengan filter baru
    _currentSkip = 0;
    _hasMore = true;
    _chats = [];
    _fetchGeneration++;
    final currentGen = _fetchGeneration;
    notifyListeners();
    fetchChats(generation: currentGen);
  }

  void resetFilters() {
    _activeFilter = 'All';
    _filterMuteAi = null;
    _filterReadStatus = null;
    _filterChannel = null;
    _filterChatType = null;
    _filterAccountIds = [];
    _filterContact = null;
    _filterLink = null;
    _filterGroup = null;
    _filterCampaign = null;
    _filterFunnel = null;
    _filterDeal = null;
    _filterTags = null;
    _filterHumanAgent = null;
    _fetchGeneration++;
    final currentGen = _fetchGeneration;
    notifyListeners();
    fetchChats(generation: currentGen);
  }

  void clearChatDataForAccountSwitch() {
    _chats.clear();
    _allMasterChats.clear();
    _detailRoomCache.clear();

    // Reset seluruh filter ke default agar akun baru tidak terfilter oleh preferensi akun lama
    _activeFilter = 'All';
    _searchQuery = '';
    _filterAccountIds = [];
    _filterContact = null;
    _filterLink = null;
    _filterGroup = null;
    _filterCampaign = null;
    _filterFunnel = null;
    _filterDeal = null;
    _filterTags = null;
    _filterHumanAgent = null;
    _filterChannel = null;
    _filterChatType = null;
    _filterReadStatus = null;
    _filterMuteAi = null;

    // Reset pagination dan status loading
    _currentSkip = 0;
    _hasMore = true;
    _isLoading = false;
    _isLoadingMore = false;
    _isRefreshingFirstPage = false;
    _error = null;
    _fetchError = null;
    _fetchGeneration++;

    // Invalidate data referensi agar akun baru mengambil funnels/tags/accounts/agents miliknya sendiri
    _cachedFunnels = null;
    _cachedTags = null;
    _cachedAgents = null;
    _cachedLinks = null;
    _cachedLinksResponse = null;
    _cachedContactsResponse = null;
    _lastReferenceDataFetch = null;
    _lastContactsDirectoryFetch = null;
    _lastDirectorySyncSuccessAt = null;

    // Bersihkan cache mapping dan override lokal akun sebelumnya
    _cachedAvatarUrls.clear();
    _localAvatarEditTimestamps.clear();
    _savedContactNames.clear();
    _localContactEditTimestamps.clear();
    _savedContactFunnels.clear();
    _savedContactTags.clear();
    _lastTagSyncTimes.clear();
    _savedContactNotes.clear();
    _savedContactNotesList.clear();
    _savedContactLocations.clear();
    _savedAgentNames.clear();
    _savedBlockStates.clear();
    _localUnreadOverrides.clear();
    _recentIsMeFlags.clear();
    _recentSentMessages.clear();
    _deletionTimestamps.clear();
    _ignoredServerTimes.clear();
    _pinnedIds.clear();
    _archivedIds.clear();
    _archivedTimestamps.clear();
    _readIds.clear();
    _starredMessageIds.clear();
    _starredMessages.clear();
    _localOverrides.clear();

    // Hapus penyimpanan lokal di SharedPreferences yang terkait dengan akun sebelumnya
    SharedPreferences.getInstance()
        .then((prefs) {
          prefs.remove(_cachedAvatarUrlsKey);
          prefs.remove(_pinnedKey);
          prefs.remove(_archivedKey);
          prefs.remove(_cachedArchivedListKey);
          prefs.remove(_readKey);
          prefs.remove(_starredKey);
          prefs.remove(_starredDataKey);
          prefs.remove(_savedContactNamesKey);
          prefs.remove(_savedContactLocationsKey);
          prefs.remove(_localOverridesKey);
          prefs.remove(_savedAgentNamesKey);
          prefs.remove(_savedBlockStatesKey);
          prefs.remove('tenant_id');
          prefs.remove('tenantId');
          prefs.remove(AppConfig.userDataKey);
          prefs.remove('deletion_timestamps');
          final keys = prefs.getKeys();
          for (final key in keys) {
            if (key.startsWith('saved_contact_') ||
                key.startsWith('persist_msgs_') ||
                key.startsWith('sent_cache_') ||
                key.startsWith('unread_time_')) {
              prefs.remove(key);
            }
          }
        })
        .catchError((_) {});

    ChatService.clearCaches();
    notifyListeners();
  }

  /// Memetakan string filter aktif ke kode status yang dipahami oleh API.
  /// 1=Unassigned, 2=Assigned, 3=Resolved, null=All
  int? _statusCodeForFilter(String filter) {
    switch (filter) {
      case 'Unassigned':
        return 1;
      case 'Assigned':
        return 2;
      case 'Resolved':
        return 3;
      default:
        return null; // 'All'
    }
  }

  /// Memetakan ID funnel dan ID tag mentah pada [ChatModel] ke nama yang mudah dibaca manusia
  /// menggunakan daftar funnel/tag dari cache. Mengembalikan ChatModel baru dengan nama yang diterapkan.
  ChatModel _applyTagAndFunnelMapping(ChatModel chat, Conversation conv) {
    // Funnel: resolve ID → name
    // 1) Prioritaskan optimistic local cache (tidak tertimpa server stale)
    if (_savedContactFunnels.containsKey(chat.id)) {
      chat = chat.copyWith(funnel: _savedContactFunnels[chat.id]!);
    } else if ((chat.funnel.isEmpty || int.tryParse(chat.funnel) != null) &&
        conv.funnelId.isNotEmpty) {
      if (_cachedFunnels != null) {
        final matched = _cachedFunnels!.firstWhere(
          (f) => f['Id']?.toString() == conv.funnelId,
          orElse: () => <String, dynamic>{},
        );
        final name =
            matched['Name']?.toString() ?? matched['Nm']?.toString() ?? '';
        if (name.isNotEmpty) chat = chat.copyWith(funnel: name);
      }
    }
    // Tags: resolve IDs → names
    // 1) Prioritaskan optimistic local cache (tidak tertimpa server stale)
    if (_savedContactTags.containsKey(chat.id)) {
      chat = chat.copyWith(tags: _savedContactTags[chat.id]!);
    } else if (chat.tags.isEmpty &&
        conv.tagsIds.isNotEmpty &&
        conv.tagsIds != "null") {
      if (_cachedTags != null) {
        final tagIdList = conv.tagsIds
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty && e != "null")
            .toList();
        final matchedNames = _cachedTags!
            .where((t) => tagIdList.contains(t['Id']?.toString()))
            .map((t) => t['Name']?.toString() ?? t['Nm']?.toString() ?? '')
            .where((n) => n.isNotEmpty)
            .toList();
        if (matchedNames.isNotEmpty) {
          chat = chat.copyWith(tags: matchedNames);
        } else if (tagIdList.any((id) => int.tryParse(id) == null)) {
          // Fallback: values are already names, not numeric IDs
          chat = chat.copyWith(tags: tagIdList);
        }
      }
    }
    // Notes: prioritaskan optimistic local cache
    if (_savedContactNotes.containsKey(chat.id)) {
      chat = chat.copyWith(notes: _savedContactNotes[chat.id]!);
    }
    return chat;
  }

  // FITUR: Ambil Data Chat
  // FUNGSI: Mengambil daftar percakapan dari server dengan dukungan pagination dan filter
  // FITUR 2: Mengambil daftar obrolan utama (20 data pertama) dari server.
  Future<void> fetchChats({int? generation}) async {
    // Jika generation tidak disediakan, gunakan current (untuk backward compat)
    final gen = generation ?? _fetchGeneration;
    // Tampilkan skeleton loading jika belum ada daftar chat yang aktif di layar.
    // Jika data lokal sudah tersedia, lakukan background sync agar user
    // tetap bisa langsung melihat isi chat tanpa layar kosong.
    if (_chats.isEmpty) {
      _isLoading = true;
    }
    _error = null;
    _fetchError = null;
    // Reset state pagination saat pengambilan data baru
    _currentSkip = 0;
    _hasMore = true;
    _isLoadingMore = false;
    notifyListeners();

    try {
      // Tentukan status mana yang akan diminta dari server
      final statusCode = _statusCodeForFilter(_activeFilter);
      // Jalankan getConversations dan pre-fetch reference data secara bersamaan (konkuren)
      // agar proses loading daftar percakapan berlangsung instan tanpa terhambat 6 network request.
      final convFuture = _chatService.getConversations(
        statusCode: statusCode,
        skip: 0,
        take: _pageSize,
        accountIds: _filterAccountIds.isNotEmpty
            ? _filterAccountIds.join(',')
            : null,
        contactId: _filterContact, // CtRealId → server-side
        groupId: _filterGroup, // GrpId → server-side aman
        campaignId: _filterCampaign, // CampaignId → server-side aman
        dealId: _filterDeal, // DealId → server-side aman
        humanAgentId: _filterHumanAgent,
        // linkId → TIDAK bisa: EqualityFilter LinkTmp = HTTP 500
        // funnelId, tagsId → client-side
      );

      final now = DateTime.now();
      final needReferenceData =
          _lastReferenceDataFetch == null ||
          now.difference(_lastReferenceDataFetch!).inMinutes >= 5;
      Future<void>? dirRefreshFuture;
      if (needReferenceData) {
        _lastReferenceDataFetch = now;
        _lastContactsDirectoryFetch = now;
        try {
          await Future.wait([
            getFunnels(),
            getTags(),
            getCachedAgents(),
            getCachedLinks(forceRefresh: true),
            getCachedAccounts(), // FIX: Fetch accounts untuk resolusi channel type (ChId → Code)
            getContactsResponse(forceRefresh: true),
          ]);
        } catch (e) {
          // Jangan gagalkan pemuatan daftar chat hanya karena reference data error.
          debugPrint('ChatProvider: reference data prefetch failed: $e');
        }
      } else {
        // Segarkan direktori Contact & Links secara paralel dengan getConversations
        // agar mapping nama terbaru tersedia sebelum daftar chat dirender.
        _lastContactsDirectoryFetch = now;
        dirRefreshFuture = Future.wait([
          getContactsResponse(forceRefresh: true),
          getCachedLinks(forceRefresh: true),
        ]).then((_) {}).catchError((_) {});
      }

      final response = await convFuture;
      if (dirRefreshFuture != null) {
        await dirRefreshFuture.timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
      }

      if (!response.isError && response.data != null) {
        // Guard: jika generation sudah berubah (user ganti tab lagi), abaikan response ini
        if (gen != _fetchGeneration) {
          debugPrint(
            'ChatProvider: fetchChats generation stale ($gen vs ${_fetchGeneration}), discarding',
          );
          _isLoading = false;
          notifyListeners();
          return;
        }

        final freshData = response.data!.where((c) {
          final name = c.participantEmail.toLowerCase().trim();
          return name != 'saved messages' && name != 'pesan tersimpan';
        }).toList();

        // Buat map dari chat yang sudah ada untuk komparasi unreadCount
        final oldChatsMap = {for (var c in _chats) c.id: c};

        _chats = freshData.map((c) {
          var chat = c.toChatModel();

          // FIX: Resolve channelType dari ChId menggunakan account cache
          // Contoh: ChId='1' → 'WhatsApp', ChId='2' → 'Telegram'
          if (chat.channelType.isEmpty && chat.chId.isNotEmpty) {
            final resolvedCode = _resolveChannelCode(chat.chId);
            if (resolvedCode.isNotEmpty) {
              chat = chat.copyWith(channelType: resolvedCode);
            }
          }

          // Apply locally cached mapping for tags and funnel
          chat = _applyTagAndFunnelMapping(chat, c);

          // Terapkan nama kontak terbaru (prioritas: direktori Kontak terbaru -> server -> cache lokal)
          final resolvedInitialName = resolveEffectiveContactName(
            chat,
            incomingServerName: chat.sender,
          );
          if (resolvedInitialName.isNotEmpty) {
            chat = chat.copyWith(sender: resolvedInitialName);
          }

          final oldChat = oldChatsMap[chat.id];

          bool isNewMessage = false;
          int forcedUnread = 0;

          if (oldChat != null) {
            // FIX: Cek apakah pesan terakhir adalah pesan yang baru kita kirim dari aplikasi ini
            final bool isSentByMeRecently = isRecentMessageFromMe(
              chat.id,
              chat.lastMessage,
            );

            if (isSentByMeRecently) {
              chat = chat.copyWith(
                isLastMessageFromMe: true,
                needReply: false,
                unreadCount: 0,
                sdrMsg: 'me',
              );
            } else if (!chat.isLastMessageFromMe &&
                oldChat.isLastMessageFromMe) {
              // FIX: Pewarisan isLastMessageFromMe dari cache lokal
              // Karena backend NoBox sering tidak menyertakan IsMe=true untuk balasan kita di endpoint List.
              // Jika pesan teksnya mirip/sama (atau media), kita wariskan statusnya agar tidak memicu unread palsu.
              final newLower = chat.lastMessage.toLowerCase().trim();
              final oldLower = oldChat.lastMessage.toLowerCase().trim();
              final isMediaJSON =
                  newLower.startsWith('{') || newLower.startsWith('[');
              final oldHasMediaLabel = [
                'photo',
                'foto',
                'video',
                'voice',
                'suara',
                'audio',
                'file',
                'document',
                'sticker',
                'location',
                'lokasi',
                'media',
              ].any((lbl) => oldLower.contains(lbl));
              final isTextMatch =
                  oldLower.isNotEmpty &&
                  newLower.isNotEmpty &&
                  newLower == oldLower;
              if (isTextMatch || (isMediaJSON && oldHasMediaLabel)) {
                chat = chat.copyWith(
                  isLastMessageFromMe: true,
                  needReply: false,
                  unreadCount: 0,
                  sdrMsg: 'me',
                );
              }
            }

            if (_recentIsMeFlags.containsKey(chat.id) &&
                _recentIsMeFlags[chat.id] == true) {
              chat = chat.copyWith(
                isLastMessageFromMe: true,
                needReply: false,
                unreadCount: 0,
                sdrMsg: 'me',
              );
            }

            // Jika chat sudah ada sebelumnya, kita cek apakah waktu pesannya berubah (lebih baru)
            final serverTimeParsed = DateTime.tryParse(
              chat.time.endsWith('Z') ? chat.time : chat.time + 'Z',
            );
            final oldTimeParsed = DateTime.tryParse(
              oldChat.time.endsWith('Z') ? oldChat.time : oldChat.time + 'Z',
            );

            final isServerNewer =
                serverTimeParsed != null &&
                (oldTimeParsed == null ||
                    serverTimeParsed.isAfter(oldTimeParsed));

            final isServerTimeDifferent =
                serverTimeParsed != null &&
                oldTimeParsed != null &&
                serverTimeParsed.difference(oldTimeParsed).inSeconds.abs() > 2;
            final isMessageDifferent =
                chat.lastMessage.trim() != oldChat.lastMessage.trim() &&
                chat.lastMessage != 'Site.Inbox.DeletedMessage';

            if ((isServerNewer ||
                    isServerTimeDifferent ||
                    isMessageDifferent) &&
                !chat.isLastMessageFromMe &&
                PushNotificationService.currentRoomId != chat.id) {
              isNewMessage = true;
              forcedUnread = chat.unreadCount > 0
                  ? chat.unreadCount
                  : ((_localUnreadOverrides[chat.id] ?? oldChat.unreadCount) +
                        1);
            } else if (chat.isLastMessageFromMe) {
              // Jika pesan terakhir dari Agen (isLastMessageFromMe = true),
              // Hapus override angka indikator dan tandai sebagai terbaca (0)
              // tanpa peduli apakah isi pesan/waktu berubah atau tidak (bugfix).
              _localUnreadOverrides.remove(chat.id);
              if (!_readIds.contains(chat.id)) _readIds.add(chat.id);
              chat = chat.copyWith(unreadCount: 0);
            } else if (isMessageDifferent && chat.unreadCount > 0) {
              isNewMessage = true;
            }
          } else if (chat.unreadCount > 0) {
            // Jika aplikasi baru dibuka/restart dan server API merespons unreadCount > 0,
            // paksa anggap sebagai pesan baru agar riwayat '_readIds' dihapus.
            isNewMessage = true;
          }
          if (isNewMessage) {
            // Pesan baru tiba! Hapus dari daftar terbaca agar badge muncul
            _readIds.remove(chat.id);
            if (forcedUnread > 0) {
              _localUnreadOverrides[chat.id] = forcedUnread;
              chat = chat.copyWith(unreadCount: forcedUnread);
              debugPrint(
                'ChatProvider: 📈 Incremented Unread (via fetchConversations) for room ${chat.id}. New Uc: $forcedUnread',
              );
            }
          } else {
            // Chat dari cache yang tidak di-increment.
            chat = chat.copyWith(
              unreadCount: _localUnreadOverrides[chat.id] ?? chat.unreadCount,
            );
          }
          _saveReadState();

          if (oldChat != null) {
            // FIX: Pertahankan isBlocked untuk Guest/New Contact (tanpa CtRealId)
            if (chat.ctRealId.isEmpty || chat.ctRealId == 'null') {
              if (oldChat.isBlocked) {
                chat = chat.copyWith(isBlocked: true);
              }
            }
            // FIX: Hanya pertahankan oldChat.sender jika nama lama bukan nomor telepon
            // DAN nama baru dari server HANYA merupakan nomor telepon mentah.
            // Jika server mengirim nama baru yang valid (diedit di aplikasi lain / web), terima nama baru tersebut!
            if (oldChat.sender.isNotEmpty && oldChat.sender != chat.sender) {
              final isOldSenderANumber = RegExp(
                r'^\+?[0-9\s\-()]+$',
              ).hasMatch(oldChat.sender);
              final isNewSenderANumber = RegExp(
                r'^\+?[0-9\s\-()]+$',
              ).hasMatch(chat.sender);
              if (!isOldSenderANumber && isNewSenderANumber) {
                chat = chat.copyWith(sender: oldChat.sender);
              }
            }
            // Terapkan nama kontak efektif terbaru (sinkron dengan menu Kontak)
            final persistedNameOld = resolveEffectiveContactName(
              chat,
              incomingServerName: chat.sender,
            );
            if (persistedNameOld.isNotEmpty) {
              chat = chat.copyWith(sender: persistedNameOld);
            }

            // FIX UNIVERSAL MEDIA PRESERVATION:
            // Jika memori lokal mencatat pesan terakhir adalah media (Foto/Video/Voice),
            // tetapi API REST membalas dengan pesan kosong/generik (misal: "document(Empty)"),
            // TOLAK update API tersebut dan pertahankan wujud media lokalnya!
            final oldLower = oldChat.lastMessage.trim().toLowerCase();
            final isOldMedia =
                oldChat.lastMessageType == '2' ||
                oldChat.lastMessageType == '3' ||
                oldChat.lastMessageType == '4' ||
                oldChat.lastMessageType == '5' ||
                oldChat.lastMessageType == '16' ||
                oldLower.contains('voice') ||
                oldLower.contains('pesan suara') ||
                oldLower.contains('photo') ||
                oldLower.contains('foto') ||
                oldLower.contains('video') ||
                oldLower.contains('audio');

            final newLower = chat.lastMessage.trim().toLowerCase();
            final isNewGeneric =
                newLower.isEmpty ||
                newLower == 'null' ||
                newLower == 'lampiran' ||
                newLower == 'attachment' ||
                newLower == 'document' ||
                newLower == 'document(empty)' ||
                newLower == 'voice' ||
                newLower == 'voice(empty)' ||
                newLower == 'image(empty)' ||
                newLower == 'video(empty)' ||
                newLower == 'audio(empty)' ||
                newLower == 'file';

            if (isOldMedia && isNewGeneric) {
              chat = chat.copyWith(
                lastMessageType: oldChat.lastMessageType,
                lastMessage: oldChat.lastMessage,
              );
            } else if (chat.lastMessageType == '2' && isNewGeneric) {
              chat = chat.copyWith(
                lastMessageType: '2',
                lastMessage: '🎤 Pesan Suara',
              );
            }
          }

          // Cek apakah ada override lokal (pesan dihapus/kirim pesan yang belum tersinkron di LastMessage server)
          final override = _localOverrides[chat.id];
          if (override != null) {
            final localTimeStr = override.time;
            final localTime = DateTime.tryParse(
              localTimeStr.endsWith('Z') ? localTimeStr : '${localTimeStr}Z',
            );

            final serverIsNewer = _isServerDataNewer(
              roomId: chat.id,
              serverTimeStr: chat.time,
              serverLastMsg: chat.lastMessage,
              localTime: localTime,
            );

            if (!serverIsNewer) {
              chat = chat.copyWith(
                lastMessage: override.lastMessage,
                lastMessageType: override.lastMessageType,
                time: override.time,
                isLastMessageFromMe: override.isLastMessageFromMe,
                sdrMsg: override.isLastMessageFromMe
                    ? 'me'
                    : (override.sdrMsg.isNotEmpty
                          ? override.sdrMsg
                          : chat.sdrMsg),
                needReply: override.isLastMessageFromMe
                    ? false
                    : chat.needReply,
                unreadCount: override.isLastMessageFromMe
                    ? 0
                    : chat.unreadCount,
              );
            } else {
              // Override sudah terlalu lama, kita percaya pada data server saat ini
              _localOverrides.remove(chat.id);
              _overrideTimestamps.remove(chat.id);
              _deletionTimestamps.remove(chat.id);
              _roomsWithDeletions.remove(chat.id);
            }
          }

          // Terapkan nama kontak efektif terbaru (sinkron dengan menu Kontak)
          final finalPersistedName = resolveEffectiveContactName(
            chat,
            incomingServerName: chat.sender,
          );
          if (finalPersistedName.isNotEmpty) {
            chat = chat.copyWith(sender: finalPersistedName);
          }
          // Terapkan assigned agent override agar status tidak revert ke Unassigned saat polling/refresh
          chat = _applyAgentOverride(chat);

          // FIX: Terapkan avatar dari persistent cache agar foto profil yang baru diedit
          // TIDAK PERNAH tertimpa menjadi null/lama saat fetchChats() berjalan di beranda!
          final persistedAvatar = getSavedAvatarUrl(chat);
          if (persistedAvatar != null && persistedAvatar.isNotEmpty) {
            chat = chat.copyWith(avatarUrl: persistedAvatar);
          }

          // FIX: Cegah string generik ("File", "Document") menimpa JSON array media yang sudah valid
          final shieldReference = oldChat ?? override;
          if (shieldReference != null) {
            final lowerNew = chat.lastMessage.toLowerCase().trim();
            final oldMsg = shieldReference.lastMessage.trim();

            final isGeneric =
                lowerNew.isEmpty ||
                lowerNew == 'null' ||
                const [
                  'file',
                  'document',
                  'document(empty)',
                  'voice',
                  'voice(empty)',
                  'voice note',
                  'photo',
                  'foto',
                  'image',
                  'image(empty)',
                  'video',
                  'video(empty)',
                  'audio',
                  'audio(empty)',
                  'attachment',
                  'lampiran',
                  'pesan suara',
                  'sticker',
                  'stiker',
                ].contains(lowerNew) ||
                (lowerNew.length <= 20 &&
                    (lowerNew.startsWith('document(') ||
                        lowerNew.startsWith('voice(') ||
                        lowerNew.startsWith('image(') ||
                        lowerNew.startsWith('video('))) ||
                RegExp(r'^[\d\.:]+$').hasMatch(lowerNew);

            final oldIsLocalLabel = [
              'voice note',
              'pesan suara',
              'photo',
              'foto',
              'video',
              'audio',
              'sticker',
            ].any((lbl) => oldMsg.toLowerCase().contains(lbl));

            if (isGeneric) {
              if (oldMsg.startsWith('{') ||
                  oldMsg.startsWith('[') ||
                  oldIsLocalLabel) {
                chat = chat.copyWith(
                  lastMessage: shieldReference.lastMessage,
                  lastMessageType: shieldReference.lastMessageType,
                );
              }
            } else if (lowerNew.startsWith('{') || lowerNew.startsWith('[')) {
              // Jika JSON baru datang, tapi tidak memiliki ciri-ciri audio yang jelas
              final newIsAudioJson =
                  lowerNew.contains('"type":2') ||
                  lowerNew.contains('"type": 2') ||
                  lowerNew.contains('"ptt":true') ||
                  lowerNew.contains('"ptt": true') ||
                  lowerNew.contains('.ogg') ||
                  lowerNew.contains('.mp3') ||
                  lowerNew.contains('.opus');

              final oldIsAudioJson =
                  oldMsg.toLowerCase().contains('"type":2') ||
                  oldMsg.toLowerCase().contains('"type": 2') ||
                  oldMsg.toLowerCase().contains('"ptt":true') ||
                  oldMsg.toLowerCase().contains('"ptt": true');
              final oldIsAudioLabel =
                  oldMsg.toLowerCase().contains('voice note') ||
                  oldMsg.toLowerCase().contains('pesan suara');
              if ((oldIsAudioJson || oldIsAudioLabel) && !newIsAudioJson) {
                chat = chat.copyWith(
                  lastMessage: shieldReference.lastMessage,
                  lastMessageType: shieldReference.lastMessageType,
                );
              }
            } else if ((oldIsLocalLabel ||
                    oldMsg.startsWith('{') ||
                    oldMsg.startsWith('[')) &&
                lowerNew.length <= 15 &&
                oldMsg.toLowerCase().contains(lowerNew)) {
              chat = chat.copyWith(
                lastMessage: shieldReference.lastMessage,
                lastMessageType: shieldReference.lastMessageType,
              );
            }
          }

          // Terapkan state lokal yang tersimpan (arsip, dibaca)
          // Status dan Pin berasal langsung dari server
          final isArchived = chat.isArchived || isRoomArchived(chat.id);
          if (isArchived) {
            _archivedIds.add(chat.id);
          }
          return chat.copyWith(
            isPinned: chat.isPinned || _pinnedIds.contains(chat.id),
            isArchived: isArchived,
            unreadCount: _readIds.contains(chat.id)
                ? 0
                : (_localUnreadOverrides[chat.id] ?? chat.unreadCount),
          );
        }).toList();

        // FIX: Registrasikan server-pinned chats ke local _pinnedIds secara stabil.
        // Pertahankan urutan yang sudah ada di _pinnedIds secara absolut agar tidak berubah posisi saat ada pesan baru.
        // KONSISTEN: Tambahkan pinned chat baru ke AWAL (beginning) seperti togglePin,
        // agar urutan "pinned terbaru di atas" konsisten di seluruh aplikasi.
        final serverPinnedIds = _chats
            .where((c) => c.isPinned)
            .map((c) => c.id)
            .toList();
        bool pinnedChanged = false;
        for (final id in serverPinnedIds) {
          if (!_pinnedIds.contains(id)) {
            // KONSISTEN dengan togglePin: tambah ke AWAL
            _pinnedIds = {id, ..._pinnedIds};
            pinnedChanged = true;
          }
        }
        if (pinnedChanged) {
          _savePinnedState();
        }

        // FIX: Pastikan percakapan lokal (dari New Conversation) yang tersimpan di _localOverrides
        // namun belum masuk di halaman pertama API NoBox tetap ada di daftar percakapan sesudah hot restart!
        final List<String> staleOverrideIds = [];
        for (final overrideEntry in _localOverrides.entries) {
          final overrideChat = overrideEntry.value;
          if (overrideChat.sender.isNotEmpty) {
            final existsInServer = _chats.any(
              (c) =>
                  c.id == overrideChat.id ||
                  _isSameContactAccount(c, overrideChat),
            );
            if (!existsInServer) {
              _chats.insert(0, _applyAgentOverride(overrideChat));
              debugPrint(
                'ChatProvider: 📌 Restored persistent local chat ${overrideChat.id} (${overrideChat.sender}) across hot restart',
              );
            } else if (_isTempTimestampId(overrideChat.id)) {
              staleOverrideIds.add(overrideEntry.key);
            }
          }
        }
        if (staleOverrideIds.isNotEmpty) {
          for (final id in staleOverrideIds) {
            _localOverrides.remove(id);
            _overrideTimestamps.remove(id);
          }
          _saveLocalOverrides();
        }

        // Perbarui state pagination
        _currentSkip = response.data!.length;
        _hasMore = response.data!.length >= _pageSize;
        debugPrint(
          '📄 [Pagination] Initial fetch: loaded ${response.data!.length} items, hasMore=$_hasMore',
        );

        // PERF: Simpan master list saat fetch pada tab 'All' selesai, supaya
        // filter lokal (setActiveFilter) instan dan tidak memotong data.
        if (_activeFilter == 'All') {
          _allMasterChats = List.from(_chats);
        }
        _persistServerAvatars(_chats);
      } else {
        // Guard: jika generation sudah berubah, abaikan error state
        if (gen == _fetchGeneration) {
          _error = response.error ?? 'Gagal memuat chat';
          _fetchError = _error;
        }
      }
    } catch (e) {
      debugPrint('ChatProvider: ❌ fetchChats exception: $e');
      if (gen == _fetchGeneration) {
        _error = e.toString();
        _fetchError = _error;
      }
    } finally {
      // Pastikan _isLoading SELALU kembali false dalam kondisi apapun
      // agar animasi loading tidak pernah macet (stuck infinite loading).
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Memperbarui data satu ruang chat langsung dari event SignalR TerimaSubSpv.
  /// Ini menghindari pemanggilan API dan memberikan pembaruan UI instan.
  ///
  /// [roomData] is the parsed JSON from TerimaSubSpv with keys like:
  /// Id, Ct, LastMsg, Uc, TimeMsg, IsPin, St, IsNeedReply, SdrMsg, etc.

  // Helper untuk mendapatkan waktu yang dipastikan berada di urutan teratas (mengatasi bug zona waktu server)
  String _getTopSortTime() {
    DateTime maxTime = DateTime.now().toUtc();
    for (var c in _chats) {
      if (!c.isPinned) {
        final t = _parseTimeForSort(c.time).toUtc();
        if (t.isAfter(maxTime)) {
          maxTime = t;
        }
      }
    }
    return maxTime.add(const Duration(seconds: 1)).toIso8601String();
  }

  DateTime _parseTimeForSort(String rawTime) {
    if (rawTime.isEmpty) return DateTime.fromMillisecondsSinceEpoch(0);
    try {
      String timeString = rawTime;
      if (!timeString.endsWith('Z') &&
          !timeString.contains('+') &&
          timeString.length >= 19) {
        timeString += 'Z';
      }
      return DateTime.parse(timeString).toLocal();
    } catch (_) {
      return DateTime.fromMillisecondsSinceEpoch(0);
    }
  }

  // FITUR 3: Menyinkronkan status obrolan secara instan dari event SignalR.
  // [ACTION: UPDATE_ROOM_SIGNALR] - Memperbarui state chat saat ada pesan real-time masuk
  void updateRoomFromSignalR(Map<String, dynamic> roomData) {
    final roomId = roomData['Id']?.toString() ?? '';
    if (roomId.isEmpty) return;

    // FIX: Abaikan update room dari Telegram "Saved Messages"
    final ctName =
        (roomData['Ct'] ?? roomData['CtRealNm'] ?? roomData['Name'] ?? '')
            .toString()
            .toLowerCase();
    if (ctName == 'saved messages' || ctName == 'pesan tersimpan') {
      return;
    }

    int index = _chats.indexWhere((c) => c.id == roomId);
    if (index == -1) {
      final strippedIncoming = roomId.replaceAll(RegExp(r'^[0-9]+_'), '');
      index = _chats.indexWhere(
        (c) => c.id.replaceAll(RegExp(r'^[0-9]+_'), '') == strippedIncoming,
      );
    }
    if (index == -1 && !_isTempTimestampId(roomId)) {
      final incomingCtId = roomData['CtId']?.toString().trim() ?? '';
      final incomingCtRealId = roomData['CtRealId']?.toString().trim() ?? '';
      final incomingPhone = _normalizePhoneDigits(
        roomData['ExtId']?.toString() ??
            roomData['Ct']?.toString() ??
            incomingCtRealId,
      );
      final incomingChId = roomData['ChId']?.toString().trim() ?? '';
      final incomingAccId = roomData['AccId']?.toString().trim() ?? '';
      final tempIdx = _chats.indexWhere((c) {
        if (!_isTempTimestampId(c.id) || c.isGroup) return false;
        if (incomingChId.isNotEmpty && c.chId.isNotEmpty && c.chId != incomingChId) {
          return false;
        }
        if (incomingAccId.isNotEmpty &&
            incomingAccId != '0' &&
            c.accountId.isNotEmpty &&
            c.accountId != '0' &&
            c.accountId != incomingAccId) {
          return false;
        }
        if (incomingCtId.isNotEmpty &&
            incomingCtId != '0' &&
            c.contactId == incomingCtId) {
          return true;
        }
        if (incomingCtRealId.isNotEmpty && c.ctRealId == incomingCtRealId) {
          return true;
        }
        if (incomingPhone.length >= 8 && _extractNormalizedPhone(c) == incomingPhone) {
          return true;
        }
        return false;
      });
      if (tempIdx >= 0) {
        final oldTempId = _chats[tempIdx].id;
        _chats[tempIdx] = _chats[tempIdx].copyWith(id: roomId);
        _localOverrides.remove(oldTempId);
        _overrideTimestamps.remove(oldTempId);
        _saveLocalOverrides();
        index = tempIdx;
      }
    }

    if (index >= 0) {
      // Update existing chat
      final existing = _chats[index];
      String lastMsg = roomData['LastMsg']?.toString() ?? existing.lastMessage;
      final editInfoRoom = Message.extractEditInfo(roomData);
      final editInfoLast = Message.extractEditInfo(lastMsg);
      final editInfo = editInfoRoom.isEdit ? editInfoRoom : editInfoLast;
      final bool isEditRoomEvent =
          editInfo.isEdit ||
          roomData['IsEdited'] == true ||
          roomData['isEdited'] == true ||
          roomData['Edited'] == true ||
          roomData['Type'] == 14 ||
          roomData['Type'] == '14' ||
          roomData['EditDate'] != null ||
          roomData['edit_date'] != null ||
          roomData['EditedAt'] != null;
      if (editInfo.text != null && editInfo.text!.isNotEmpty) {
        lastMsg = editInfo.text!;
      } else if (lastMsg.startsWith('{') || lastMsg.startsWith('[')) {
        final extracted = Message.extractReadableText(lastMsg);
        if (extracted.isNotEmpty && !extracted.startsWith('{')) {
          lastMsg = extracted;
        }
      }
      if (lastMsg.contains('[-{=||=}-]')) {
        lastMsg = '📍 Location';
      }

      // FIX: Lindungi dari data usang (pesan yang baru dihapus).
      // Karena jam HP pengguna bisa tidak sinkron dengan server, gunakan _isServerDataNewer.
      if (_localOverrides.containsKey(roomId)) {
        final serverTimeStr = roomData['TimeMsg']?.toString() ?? '';
        final localTimeStr = existing.time;
        final localTime = DateTime.tryParse(
          localTimeStr.endsWith('Z') ? localTimeStr : '${localTimeStr}Z',
        );

        final serverIsNewer = _isServerDataNewer(
          roomId: roomId,
          serverTimeStr: serverTimeStr,
          serverLastMsg: lastMsg,
          localTime: localTime,
        );

        if (!serverIsNewer) {
          lastMsg = existing.lastMessage;
          roomData['LastMessageType'] = existing.lastMessageType;
          roomData['TimeMsg'] =
              existing.time; // Lindungi waktu agar posisi tidak turun!
          debugPrint(
            'ChatProvider: 🛡️ Override protected for $roomId – incoming SignalR event is ignored',
          );
        } else {
          // Event SignalR baru yang valid! Hapus override lokal.
          _localOverrides.remove(roomId);
          _overrideTimestamps.remove(roomId);
          _deletionTimestamps.remove(roomId);
          _roomsWithDeletions.remove(roomId);
          _saveLocalOverrides();
          debugPrint(
            'ChatProvider: ✅ Override cleared for $roomId — valid new SignalR event received',
          );
        }
      }

      // FIX: Cegah string generik ("File", "Document") menimpa JSON array media yang sudah valid
      final lowerNew = lastMsg.toLowerCase().trim();
      final oldMsg = existing.lastMessage.trim();

      final isGeneric =
          lowerNew.isEmpty ||
          lowerNew == 'null' ||
          const [
            'file',
            'document',
            'document(empty)',
            'voice',
            'voice(empty)',
            'voice note',
            'photo',
            'foto',
            'image',
            'image(empty)',
            'video',
            'video(empty)',
            'audio',
            'audio(empty)',
            'attachment',
            'lampiran',
            'pesan suara',
            'sticker',
            'stiker',
          ].contains(lowerNew) ||
          (lowerNew.length <= 20 &&
              (lowerNew.startsWith('document(') ||
                  lowerNew.startsWith('voice(') ||
                  lowerNew.startsWith('image(') ||
                  lowerNew.startsWith('video('))) ||
          RegExp(r'^[\d\.:]+$').hasMatch(lowerNew);

      final oldIsLocalLabel = [
        'voice note',
        'pesan suara',
        'photo',
        'foto',
        'video',
        'audio',
        'sticker',
      ].any((lbl) => oldMsg.toLowerCase().contains(lbl));

      if (isGeneric) {
        if (oldMsg.startsWith('{') ||
            oldMsg.startsWith('[') ||
            oldIsLocalLabel) {
          lastMsg = existing.lastMessage;
        }
      } else if (lowerNew.startsWith('{') || lowerNew.startsWith('[')) {
        // Jika JSON baru datang, tapi tidak memiliki ciri-ciri audio yang jelas
        final newIsAudioJson =
            lowerNew.contains('"type":2') ||
            lowerNew.contains('"type": 2') ||
            lowerNew.contains('"type":"2"') ||
            lowerNew.contains('"type": "2"') ||
            lowerNew.contains('"ptt":true') ||
            lowerNew.contains('"ptt": true') ||
            lowerNew.contains('"isvoice":true') ||
            lowerNew.contains('"isaudio":true') ||
            lowerNew.contains('.ogg') ||
            lowerNew.contains('.mp3') ||
            lowerNew.contains('.opus') ||
            lowerNew.contains('.wav') ||
            lowerNew.contains('.m4a') ||
            lowerNew.contains('.aac') ||
            lowerNew.contains('.weba') ||
            lowerNew.contains('.amr') ||
            lowerNew.contains('voice_') ||
            lowerNew.contains('ptt-');

        // Apakah pesan lama adalah audio? (JSON lengkap ATAU label manual)
        final oldIsAudioJson =
            oldMsg.toLowerCase().contains('"type":2') ||
            oldMsg.toLowerCase().contains('"type": 2') ||
            oldMsg.toLowerCase().contains('"ptt":true') ||
            oldMsg.toLowerCase().contains('"ptt": true');
        final oldIsAudioLabel =
            oldMsg.toLowerCase().contains('voice note') ||
            oldMsg.toLowerCase().contains('pesan suara');
        if ((oldIsAudioJson || oldIsAudioLabel) && !newIsAudioJson) {
          lastMsg = existing.lastMessage;
        }
      } else if ((oldIsLocalLabel ||
              oldMsg.startsWith('{') ||
              oldMsg.startsWith('[')) &&
          lowerNew.length <= 15 &&
          oldMsg.toLowerCase().contains(lowerNew)) {
        lastMsg = existing.lastMessage;
      }

      final uc =
          int.tryParse(roomData['Uc']?.toString() ?? '') ??
          existing.unreadCount;
      String timeMsg = roomData['TimeMsg']?.toString() ?? existing.time;
      if (DateTime.tryParse(timeMsg) == null) {
        timeMsg =
            _getTopSortTime(); // Pastikan waktu pesan baru yang masuk selalu berada di atas
      } else {
        // Normalisasi TimeMsg dari SignalR agar setara dengan Chatrooms/List (kasus bug timezone dari backend)
        if (!timeMsg.endsWith('Z') &&
            !timeMsg.contains('+') &&
            timeMsg.length >= 19) {
          timeMsg += 'Z';
        }
      }
      final sdrMsg = roomData['SdrMsg']?.toString() ?? '';
      final bool isRecentMe = _recentIsMeFlags[roomId] == true;

      // Jika ada pesan baru yang masuk (unreadCount > 0 dan bukan dari kita), hapus blokir readIds!
      if (uc > 0 &&
          !isRecentMe &&
          sdrMsg.toLowerCase() != 'me' &&
          _readIds.contains(roomId)) {
        _readIds.remove(roomId);
        _localUnreadOverrides.remove(roomId);
        _saveReadState();
      }

      // FIX Bug #3: Also update isBlocked from CtIsBlock if present
      final bool resolvedIsBlocked;
      if (roomData.containsKey('CtIsBlock')) {
        resolvedIsBlocked =
            roomData['CtIsBlock'] == 1 || roomData['CtIsBlock'] == true;
      } else {
        resolvedIsBlocked = existing.isBlocked;
      }

      // FIX: Normalisasi LastMessageType dan LastMessage pada event SignalR
      String? updatedType =
          roomData['LastMessageType']?.toString() ?? existing.lastMessageType;
      final lowerResolved = lastMsg.trim().toLowerCase();

      final isGenericWord =
          lowerResolved.isEmpty ||
          lowerResolved == 'null' ||
          lowerResolved == 'document(empty)' ||
          lowerResolved == 'voice(empty)' ||
          lowerResolved == 'image(empty)' ||
          lowerResolved == 'video(empty)' ||
          lowerResolved == 'audio(empty)' ||
          lowerResolved == 'lampiran' ||
          lowerResolved == 'attachment' ||
          lowerResolved == 'document' ||
          lowerResolved == 'file' ||
          lowerResolved == 'voice' ||
          lowerResolved == 'voice note' ||
          lowerResolved == 'audio' ||
          lowerResolved == 'pesan suara';

      final isAudioLastMsg =
          lowerResolved.contains('🎤') ||
          lowerResolved.contains('pesan suara') ||
          lowerResolved.contains('voice note') ||
          lowerResolved.contains('.ogg') ||
          lowerResolved.contains('.opus') ||
          lowerResolved.contains('.mp3') ||
          lowerResolved.contains('.wav') ||
          lowerResolved.contains('.m4a') ||
          lowerResolved.contains('voice_') ||
          lowerResolved == 'voice(empty)' ||
          (existing.lastMessageType == '2' && isGenericWord);

      if (isAudioLastMsg ||
          updatedType == '2' ||
          updatedType == 'voice' ||
          updatedType == 'audio') {
        updatedType = '2';
        if (isGenericWord || lastMsg.isEmpty) {
          lastMsg = '🎤 Pesan Suara';
        }
      } else if (!lastMsg.startsWith('{') && !lastMsg.startsWith('[')) {
        if (!isGenericWord && lowerResolved.isNotEmpty) {
          if (updatedType != '1') {
            updatedType = '1';
          }
        }
      }
      if (updatedType == null) {
        updatedType = existing.lastMessageType ?? '1';
      }

      // FIX: Karena server NoBox sering salah mengirim SdrMsg (bukan 'You') untuk pesan kita sendiri,
      // kita cek apakah pesan baru ini teksnya sama persis dengan pesan terakhir yang kita ketik lokal.
      final bool isExistingMedia =
          existing.isLastMessageFromMe &&
          (existing.lastMessage == '📷 Photo' ||
              existing.lastMessage == '🎬 Video' ||
              existing.lastMessage.startsWith('📄') ||
              existing.lastMessage == '🎤 Pesan Suara' ||
              existing.lastMessage.startsWith('📍 Lokasi'));
      final bool isNewMedia =
          lastMsg.trim().startsWith('{') || lastMsg.trim().startsWith('[');

      final bool isSentByMeRecently = isRecentMessageFromMe(roomId, lastMsg);

      bool isSmartMeFallback =
          isSentByMeRecently ||
          (sdrMsg.toLowerCase() == 'me') ||
          (existing.channelName.isNotEmpty &&
              sdrMsg.toLowerCase() == existing.channelName.toLowerCase()) ||
          (existing.isLastMessageFromMe &&
              lastMsg.trim().toLowerCase() ==
                  existing.lastMessage.trim().toLowerCase()) ||
          (existing.isLastMessageFromMe && isExistingMedia && isNewMedia);
      // Dihapus: Deteksi Cerdas Agen berdasarkan nama pengirim.
      // SdrMsg dari API (khususnya Telegram) sangat tidak terduga dan bisa berisi nama bot atau null,
      // sehingga menyebabkan pesan pelanggan dikira pesan agen (dan mematikan badge unread).

      debugPrint('ChatProvider: 🛎 EVALUASI SIGNALR UNTUK ROOM $roomId');
      debugPrint('   - isSmartMeFallback: $isSmartMeFallback');
      debugPrint(
        '   - PushNotificationService.currentRoomId: ${PushNotificationService.currentRoomId}',
      );
      debugPrint('   - timeMsg (server): $timeMsg');
      debugPrint('   - existing.time (lokal): ${existing.time}');

      final serverTimeParsed = DateTime.tryParse(
        timeMsg.endsWith('Z') ? timeMsg : timeMsg + 'Z',
      );
      final existingTimeParsed = DateTime.tryParse(
        existing.time.endsWith('Z') ? existing.time : existing.time + 'Z',
      );

      if (!isSmartMeFallback &&
          PushNotificationService.currentRoomId != roomId) {
        debugPrint('   - serverTimeParsed: $serverTimeParsed');
        debugPrint('   - existingTimeParsed: $existingTimeParsed');
        debugPrint(
          '   - isAfter: ${serverTimeParsed?.isAfter(existingTimeParsed ?? DateTime.now())}',
        );
        debugPrint(
          '   - lastMsg != existingMsg: ${lastMsg.trim() != existing.lastMessage.trim()}',
        );

        final isFromAgent =
            isRecentMe ||
            sdrMsg.toLowerCase() == 'me' ||
            (sdrMsg.toLowerCase() == 'system' && !existing.isGroup) ||
            isSmartMeFallback;

        if (isFromAgent) {
          _localUnreadOverrides.remove(roomId);
          if (!_readIds.contains(roomId)) _readIds.add(roomId);
          _saveReadState();
          debugPrint(
            'ChatProvider: 🧹 Cleared Unread (via TerimaSubSpv - Agent Reply) for room $roomId',
          );
        } else if (!isEditRoomEvent || uc > 0) {
          // Pesan dari pelanggan (Customer)! Jangan buat/naikkan badge unread untuk event edit jika uc == 0.
          int finalUc;
          if (uc > 0) {
            // Gunakan Uc akurat dari server NoBox
            finalUc = uc;
          } else {
            final currentOver =
                _localUnreadOverrides[roomId] ?? existing.unreadCount;
            finalUc = currentOver > 0 ? currentOver : 1;
          }

          _localUnreadOverrides[roomId] = finalUc;
          _readIds.remove(roomId);
          _saveReadState();
          debugPrint(
            'ChatProvider: 📈 Using SignalR Uc ($finalUc) [Raw Server: $uc, Existing: ${existing.unreadCount}] for room $roomId',
          );
        }
      } else if (isSmartMeFallback ||
          PushNotificationService.currentRoomId == roomId) {
        _localUnreadOverrides.remove(roomId);
        if (!_readIds.contains(roomId)) _readIds.add(roomId);
        _saveReadState();
      }

      final bool isExplicitCustomer =
          sdrMsg.toLowerCase() == 'you' ||
          (!isRecentMe && sdrMsg.toLowerCase() != 'me' && !isSmartMeFallback);

      final bool isNewerOrDifferentForState =
          serverTimeParsed != null &&
          (existingTimeParsed == null ||
              serverTimeParsed.isAfter(existingTimeParsed) ||
              lastMsg.trim() != existing.lastMessage.trim());

      final bool isFromAgentForState;
      if (isExplicitCustomer) {
        isFromAgentForState = false;
      } else if (isNewerOrDifferentForState) {
        isFromAgentForState =
            isRecentMe ||
            isSentByMeRecently ||
            sdrMsg.toLowerCase() == 'me' ||
            (sdrMsg.toLowerCase() == 'system' && !existing.isGroup) ||
            isSmartMeFallback;
      } else {
        isFromAgentForState =
            existing.isLastMessageFromMe || isSentByMeRecently;
      }

      final bool finalNeedReply = isFromAgentForState
          ? false
          : (roomData.containsKey('IsNeedReply')
                ? (roomData['IsNeedReply'] == 1 ||
                      roomData['IsNeedReply'] == true)
                : (isExplicitCustomer ? true : existing.needReply));

      final String resolvedSdrMsg;
      if (isFromAgentForState) {
        resolvedSdrMsg = 'me';
      } else if (sdrMsg.isNotEmpty) {
        resolvedSdrMsg = sdrMsg;
      } else if (isExplicitCustomer) {
        resolvedSdrMsg = 'you';
      } else {
        resolvedSdrMsg = existing.sdrMsg.isNotEmpty ? existing.sdrMsg : 'you';
      }

      final bool isArchived =
          existing.isArchived ||
          isRoomArchived(roomId) ||
          isRoomArchived(existing.id);
      if (isArchived) {
        _archivedIds.add(roomId);
        _archivedIds.add(existing.id);
      }

      final rawExplicitRealName = roomData['CtRealNm']?.toString().trim();
      final rawIncomingName =
          (roomData['CtRealNm'] ??
                  roomData['Name'] ??
                  roomData['Ct'] ??
                  roomData['CtNm'] ??
                  roomData['LinkNm'])
              ?.toString()
              .trim();

      String resolvedSender = existing.sender;
      final bool hasExistingValidName = !_isRawPhoneNumber(existing.sender);
      final bool hasExplicitRealName =
          rawExplicitRealName != null &&
          rawExplicitRealName.isNotEmpty &&
          rawExplicitRealName != 'null' &&
          !_isRawPhoneNumber(rawExplicitRealName);

      // Jika room sudah memiliki nama valid, JANGAN timpa dengan pushName/Ct dari event pesan baru,
      // kecuali server mengirim CtRealNm eksplisit (dan user tidak punya savedContactName berbeda).
      final candidateIncoming = hasExistingValidName
          ? (hasExplicitRealName ? rawExplicitRealName : existing.sender)
          : ((rawIncomingName != null &&
                    rawIncomingName.isNotEmpty &&
                    rawIncomingName != 'null' &&
                    rawIncomingName.toLowerCase() != 'saved messages' &&
                    rawIncomingName.toLowerCase() != 'pesan tersimpan')
                ? rawIncomingName
                : existing.sender);
      final effectiveSignalRName = resolveEffectiveContactName(
        existing,
        incomingServerName: candidateIncoming,
      );
      if (effectiveSignalRName.isNotEmpty) {
        resolvedSender = effectiveSignalRName;
      }

      String? rawSubSpvAvatar;
      for (final key in const [
        'CtImg',
        'LinkImg',
        'Photo',
        'AvatarUrl',
        'GrpImg',
        'Img',
      ]) {
        final v = roomData[key]?.toString().trim();
        if (v != null && v.isNotEmpty && v.toLowerCase() != 'null') {
          rawSubSpvAvatar = v;
          break;
        }
      }
      String? resolvedSignalRAvatar;
      if (rawSubSpvAvatar != null &&
          rawSubSpvAvatar.isNotEmpty &&
          rawSubSpvAvatar != 'null') {
        resolvedSignalRAvatar = _normalizeAvatarUrl(rawSubSpvAvatar);
        if (resolvedSignalRAvatar.isNotEmpty) {
          saveCachedAvatarUrl(roomId, resolvedSignalRAvatar);
        }
      }

      // ── Sinkronkan Tags secara Real-time dari SignalR ──
      List<String>? resolvedTags;
      final rawTagsData =
          roomData['TagsIds'] ??
          roomData['tags_ids'] ??
          roomData['tagsIds'] ??
          roomData['TagIds'] ??
          roomData['tag_ids'];
      if (rawTagsData != null &&
          rawTagsData.toString().isNotEmpty &&
          rawTagsData.toString() != 'null') {
        final idList = _parseTagIds(rawTagsData);
        if (idList.isNotEmpty) {
          final result = _resolveTagIdsToNames(idList);
          if (!result.hasUnresolved) {
            resolvedTags = result.names;
          } else {
            // Ada tag baru (mis. dari Nobox AI) atau _cachedTags belum dimuat:
            // gunakan yang sudah ter-resolve sementara jika ada, lalu refresh master tags.
            if (result.names.isNotEmpty) {
              resolvedTags = result.names;
            }
            unawaited(_refreshAndApplyTagIds(roomId, idList));
          }
        } else {
          resolvedTags = [];
        }
      } else if (roomData['Tags'] is List) {
        resolvedTags = (roomData['Tags'] as List)
            .map(
              (t) => (t is Map ? (t['Name'] ?? t['Nm'] ?? t['name']) : t)
                  .toString(),
            )
            .where((s) => s.isNotEmpty && s != 'null')
            .toList();
      } else if (roomData.containsKey('TagsIds') ||
          roomData.containsKey('tags_ids') ||
          roomData.containsKey('tagsIds') ||
          roomData.containsKey('TagIds')) {
        resolvedTags = [];
      } else if (PushNotificationService.currentRoomId == roomId) {
        // Fallback: jika event SignalR tidak menyertakan field Tags, sinkronkan ringan untuk room yang sedang dibuka
        unawaited(_syncRoomTagsFromServer(roomId));
      }

      if (resolvedTags != null) {
        _applyResolvedTagsForRoom(roomId, resolvedTags, notify: false);
      }

      final updatedChat = existing.copyWith(
        sender: resolvedSender,
        avatarUrl: isAvatarRecentlyEdited(roomId)
            ? (getSavedAvatarUrl(existing) ?? existing.avatarUrl)
            : (resolvedSignalRAvatar ??
                  getSavedAvatarUrl(existing) ??
                  existing.avatarUrl),
        tags: resolvedTags ?? _savedContactTags[roomId] ?? existing.tags,
        lastMessage: lastMsg,
        lastMessageType: updatedType,
        unreadCount:
            (isFromAgentForState ||
                PushNotificationService.currentRoomId == roomId)
            ? 0
            : (_localUnreadOverrides[roomId] ??
                  (uc > 0
                      ? uc
                      : (existing.unreadCount > 0
                            ? existing.unreadCount
                            : (isExplicitCustomer && !isEditRoomEvent
                                  ? 1
                                  : 0)))),
        time: timeMsg,
        needReply: finalNeedReply,
        isLastMessageFromMe: isFromAgentForState,
        isBlocked: resolvedIsBlocked,
        sdrMsg: resolvedSdrMsg,
        isArchived: isArchived,
      );

      _chats[index] = updatedChat;

      final masterIdx = _allMasterChats.indexWhere((c) => c.id == roomId);
      if (masterIdx >= 0) {
        _allMasterChats[masterIdx] = updatedChat;
      }

      debugPrint(
        'ChatProvider: 🏠 Updated room $roomId from SignalR | lastMsg=$lastMsg | uc=$uc',
      );
      _notifyDebounced(); // ANR FIX: Batch rapid SignalR updates
    } else {
      // Room not in current list — BUT if it is archived, do NOT refresh!
      // Refreshing would cause the server to return the archived room (without
      // the archived flag) and it would leak into the main chat list.
      if (isRoomArchived(roomId)) {
        debugPrint(
          'ChatProvider: Room $roomId not in list but is ARCHIVED — skipping refreshFirstPage.',
        );
      } else {
        debugPrint(
          'ChatProvider: Room $roomId not in list, triggering refreshFirstPage',
        );
        refreshFirstPage();
      }
    }
  }

  // [ACTION: SYNC_LOCAL] - Fallback jika TerimaSubSpv telat/gagal.
  // Method ini dipanggil saat event TerimaPesan (Pesan Tunggal) muncul
  void handleTerimaPesanSync(
    String roomId, {
    bool isMe = false,
    String msgText = '',
    bool isEdit = false,
  }) {
    if (roomId.isEmpty) return;
    if (msgText.toLowerCase() == 'saved messages' ||
        msgText.toLowerCase() == 'pesan tersimpan') {
      return;
    }

    final bool resolvedIsMe = isMe || isRecentMessageFromMe(roomId, msgText);

    // Simpan isMe yang akurat sementara waktu agar bisa ditangkap oleh updateRoomFromSignalR
    // (yang biasanya dipanggil berdekatan oleh TerimaSubSpv)
    _recentIsMeFlags[roomId] = resolvedIsMe;
    Future.delayed(const Duration(seconds: 30), () {
      _recentIsMeFlags.remove(roomId);
    });

    // Jika kita yang membalas, kita reset unread count dan batalkan perlindungan unread.
    // Jika ini event edit pesan lama, JANGAN tandai sebagai pesan baru belum dibaca.
    if (resolvedIsMe) {
      _localUnreadOverrides.remove(roomId);
      if (!_readIds.contains(roomId)) _readIds.add(roomId);
      _saveReadState();
    } else if (!isEdit && _readIds.contains(roomId)) {
      _readIds.remove(roomId);
      // Jangan hapus _localUnreadOverrides di sini agar tidak menghapus badge sebelum TerimaSubSpv memprosesnya
      _saveReadState();
    }

    int index = _chats.indexWhere((c) => c.id == roomId);
    if (index == -1) {
      final cleanRoomId = roomId
          .replaceAll('@s.whatsapp.net', '')
          .replaceAll('@c.us', '')
          .replaceAll('@g.us', '')
          .replaceAll(RegExp(r'^[0-9]+_'), '');
      final numericRoomId = roomId.replaceAll(RegExp(r'[^0-9\-]'), '');
      final normRoomPhone = _normalizePhoneDigits(cleanRoomId);
      index = _chats.indexWhere((c) {
        if (c.contactId == roomId ||
            c.ctRealId == roomId ||
            c.link == roomId ||
            c.extId == roomId)
          return true;
        if (cleanRoomId.isNotEmpty &&
            (c.contactId == cleanRoomId ||
                c.ctRealId == cleanRoomId ||
                c.link == cleanRoomId ||
                c.extId == cleanRoomId))
          return true;
        if (normRoomPhone.length >= 8) {
          if (_normalizePhoneDigits(c.extId) == normRoomPhone ||
              _normalizePhoneDigits(c.ctRealId) == normRoomPhone) {
            return true;
          }
        }
        if (numericRoomId.isNotEmpty) {
          final cNum = c.id.replaceAll(RegExp(r'[^0-9\-]'), '');
          final ctNum = c.ctRealId.replaceAll(RegExp(r'[^0-9\-]'), '');
          if (cNum.isNotEmpty && cNum == numericRoomId) return true;
          if (ctNum.isNotEmpty && ctNum == numericRoomId) return true;
        }
        return false;
      });
    }

    if (index == -1) {
      // ARSIP SHIELD: Jika room tidak ditemukan tapi sudah diarsipkan, jangan
      // pernah trigger refreshFirstPage — ini mencegah room archived muncul
      // kembali di daftar utama karena server tidak tahu status arsip lokal.
      if (isRoomArchived(roomId)) {
        debugPrint(
          'ChatProvider: 🔒 Room $roomId missing (TerimaPesan) but is ARCHIVED — skipping refresh.',
        );
        return;
      }
      debugPrint(
        'ChatProvider: 🚨 Room $roomId missing on TerimaPesan! Triggering fallback refresh.',
      );
      refreshFirstPage();
    } else {
      final matchedChat = _chats[index];
      final isCurrentRoom =
          PushNotificationService.currentRoomId != null &&
          (PushNotificationService.currentRoomId == roomId ||
              PushNotificationService.currentRoomId == matchedChat.id ||
              PushNotificationService.currentRoomId == matchedChat.contactId ||
              PushNotificationService.currentRoomId == matchedChat.ctRealId);
      if (!isCurrentRoom && !resolvedIsMe && !isEdit) {
        final currentUc =
            _localUnreadOverrides[roomId] ??
            _localUnreadOverrides[matchedChat.id] ??
            matchedChat.unreadCount;
        final newUc = currentUc > 0 ? currentUc + 1 : 1;
        _localUnreadOverrides[roomId] = newUc;
        _localUnreadOverrides[matchedChat.id] = newUc;
        _readIds.remove(roomId);
        _readIds.remove(matchedChat.id);
        _saveReadState();
        debugPrint(
          'ChatProvider: 📈 Incremented Unread (via handleTerimaPesanSync) for room $roomId. New Uc: $newUc',
        );
      } else if (resolvedIsMe) {
        _localUnreadOverrides.remove(roomId);
        _localUnreadOverrides.remove(matchedChat.id);
        if (!_readIds.contains(roomId)) _readIds.add(roomId);
        if (!_readIds.contains(matchedChat.id)) _readIds.add(matchedChat.id);
        _chats[index] = _chats[index].copyWith(unreadCount: 0);
        _saveReadState();
      }
      if (isCurrentRoom && !isEdit) {
        unawaited(_syncRoomTagsFromServer(matchedChat.id));
      }

      // Update pesan terakhir secara instan agar UI (termasuk preview pesan) langsung terupdate.
      if (msgText.isNotEmpty) {
        if (msgText.contains('[-{=||=}-]')) {
          msgText = '📍 Location';
        }
        final lowerMsg = msgText.trim().toLowerCase();
        final isGeneric =
            lowerMsg == 'lampiran' ||
            lowerMsg == 'attachment' ||
            lowerMsg == 'document' ||
            lowerMsg == 'file' ||
            lowerMsg == 'document(empty)' ||
            lowerMsg == 'voice(empty)';

        String finalMsgText = msgText;
        String? finalLastType = _chats[index].lastMessageType;
        if (isGeneric &&
            (_chats[index].lastMessageType == '2' ||
                _chats[index].lastMessage.contains('🎤') ||
                _chats[index].lastMessage.contains('Pesan Suara'))) {
          finalMsgText = '🎤 Pesan Suara';
          finalLastType = '2';
        }

        final bool isArchived =
            matchedChat.isArchived ||
            isRoomArchived(roomId) ||
            isRoomArchived(matchedChat.id);
        if (isArchived) {
          _archivedIds.add(roomId);
          _archivedIds.add(matchedChat.id);
        }

        _chats[index] = _chats[index].copyWith(
          lastMessage: finalMsgText,
          lastMessageType: finalLastType,
          time: DateTime.now().toUtc().toIso8601String(),
          unreadCount: resolvedIsMe
              ? 0
              : (_localUnreadOverrides[roomId] ??
                    (_chats[index].unreadCount > 0
                        ? _chats[index].unreadCount
                        : 1)),
          isLastMessageFromMe: resolvedIsMe,
          needReply: resolvedIsMe ? false : true,
          sdrMsg: resolvedIsMe ? 'me' : 'you',
          isArchived: isArchived,
        );
        _chats.sort(
          (a, b) =>
              _parseTimeForSort(b.time).compareTo(_parseTimeForSort(a.time)),
        );
      }

      _notifyDebounced(); // ANR FIX: Batch rapid SignalR updates
    }

    // Sesuai arahan Mas Erik: Hapus background refresh API (yang dulu dibuat dengan delay 5 detik).
    // Ini yang sebelumnya menyebabkan Uc sempat terbaca 0 karena menembak API Chatrooms/List saat pesan baru masuk.
    // TerimaSubSpv akan mengirimkan data yang 100% akurat sesaat lagi.
    _signalRRefreshTimer?.cancel();
  }

  /// Mengambil pesan asli terakhir untuk ruangan yang pesan terakhirnya dihapus atau berupa log sistem
  Future<void> _fetchRealLastMessagesForDeletedRooms(
    List<String> roomIds,
  ) async {
    for (final roomId in roomIds) {
      try {
        final response = await _chatService.getMessageHistory(roomId, '');
        if (!response.isError &&
            response.data != null &&
            response.data!.isNotEmpty) {
          final prefs = await SharedPreferences.getInstance();
          final deletedIds =
              prefs.getStringList('deleted_ids_$roomId') ?? <String>[];

          // Find the most recent message that is NOT a deleted message placeholder or system notification
          final validMessages = response.data!.where((m) {
            if (m.id.isNotEmpty && deletedIds.contains(m.id)) return false;
            if (m.content == 'Site.Inbox.DeletedMessage' || m.isSystemMessage)
              return false;
            final lower = m.content.toLowerCase();
            if (lower.contains('site.inbox.') ||
                lower.contains('percakapan di-assign') ||
                lower.contains('percakapan diselesaikan') ||
                lower.contains('pemberitahuan sistem'))
              return false;
            return true;
          }).toList();

          if (validMessages.isNotEmpty) {
            // NOTE: getMessageHistory mengembalikan urutan ASC (pesan terlama di index 0, terbaru di index .last).
            // WAJIB gunakan .last agar mengambil pesan chat ASLI TERBARU!
            final realLastMsg = validMessages.last;
            String typeStr = '1';
            if (realLastMsg.messageType == MessageType.voice)
              typeStr = '2';
            else if (realLastMsg.messageType == MessageType.image)
              typeStr = '3';
            else if (realLastMsg.messageType == MessageType.video)
              typeStr = '4';
            else if (realLastMsg.messageType == MessageType.document)
              typeStr = '5';
            else if (realLastMsg.messageType == MessageType.sticker)
              typeStr = '16';

            updateLocalLastMessage(
              roomId,
              realLastMsg.content,
              lastMessageType: typeStr,
              overrideTime: realLastMsg.rawTime,
              isFromMe: realLastMsg.isMe,
              updateTimeAndPosition: false,
              isDeletion: true,
            );
          } else {
            // All messages are deleted placeholders or system logs
            updateLocalLastMessage(
              roomId,
              '',
              lastMessageType: '1',
              updateTimeAndPosition: false,
              isDeletion: true,
            );
          }
        } else {
          // If room is completely empty
          updateLocalLastMessage(
            roomId,
            '',
            lastMessageType: '1',
            updateTimeAndPosition: false,
            isDeletion: true,
          );
        }
      } catch (e) {
        debugPrint(
          'ChatProvider: Error fetching real last message for room $roomId: $e',
        );
      }
    }
  }

  /// Normalisasi nomor telepon ke digit standar internasional (08... -> 628...)
  String _normalizePhoneDigits(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('08')) {
      return '628${digits.substring(2)}';
    }
    if (digits.startsWith('8') && digits.length >= 9 && digits.length <= 13) {
      return '62$digits';
    }
    return digits;
  }

  /// Cek apakah ID merupakan fallback timestamp lokal (13+ digit) bukan RoomId server
  bool _isTempTimestampId(String id) {
    final numVal = int.tryParse(id);
    return numVal != null && id.length >= 13;
  }

  /// Ekstrak nomor telepon ternormalisasi dari field identitas eksternal ChatModel.
  String _extractNormalizedPhone(ChatModel chat) {
    for (final raw in [chat.idExt, chat.extId, chat.ctRealId, chat.link]) {
      final norm = _normalizePhoneDigits(raw);
      if (norm.length >= 8) return norm;
    }
    return '';
  }

  /// Cek apakah dua ChatModel mewakili kontak dan akun/channel yang sama
  /// untuk mencegah duplikasi room lokal & server.
  bool _isSameContactAccount(ChatModel a, ChatModel b) {
    if (a.isGroup || b.isGroup) return false;
    if (a.id.isNotEmpty && a.id == b.id) return true;

    final sameChannel =
        a.chId.isEmpty || b.chId.isEmpty || a.chId == b.chId;
    final sameAccount =
        a.accountId.isEmpty ||
        a.accountId == '0' ||
        b.accountId.isEmpty ||
        b.accountId == '0' ||
        a.accountId == b.accountId;

    if (!sameChannel || !sameAccount) return false;

    if (a.contactId.isNotEmpty &&
        a.contactId != '0' &&
        !_isTempTimestampId(a.contactId) &&
        a.contactId == b.contactId) {
      return true;
    }
    if (a.ctRealId.isNotEmpty &&
        a.ctRealId != '0' &&
        a.ctRealId == b.ctRealId) {
      return true;
    }
    final phoneA = _extractNormalizedPhone(a);
    final phoneB = _extractNormalizedPhone(b);
    return phoneA.isNotEmpty && phoneB.isNotEmpty && phoneA == phoneB;
  }

  /// Menyisipkan obrolan baru secara lokal ke urutan teratas tanpa harus menunggu server.
  /// Ini memperbaiki bug di mana obrolan baru menghilang atau melempar ke chat acak.
  void insertLocalChat(ChatModel chat) {
    // Pastikan percakapan baru yang ditambahkan TIDAK dianggap terblokir oleh default API NoBox
    _savedBlockStates[chat.id] = false;
    _saveSavedBlockStates();

    // Jika chat ini menggunakan RoomId asli server, bersihkan room sementara (timestamp)
    // dengan kontak/nomor telepon yang sama agar tidak terjadi duplikasi room di daftar chat.
    if (!_isTempTimestampId(chat.id)) {
      final tempMatches = _chats
          .where(
            (c) =>
                c.id != chat.id &&
                _isTempTimestampId(c.id) &&
                _isSameContactAccount(c, chat),
          )
          .map((c) => c.id)
          .toList();
      for (final tempId in tempMatches) {
        _localOverrides.remove(tempId);
        _overrideTimestamps.remove(tempId);
      }
      _chats.removeWhere((c) => tempMatches.contains(c.id));
      _allMasterChats.removeWhere((c) => tempMatches.contains(c.id));
    } else if (!chat.isGroup) {
      // Jika chat baru masih memakai ID timestamp sementara, cek apakah sudah ada
      // room aktif/sementara untuk kontak & akun yang sama agar tidak dobel.
      final existingIdx = _chats.indexWhere((c) {
        if (c.isArchived) return false;
        final st = c.status.toLowerCase().trim();
        final isResolved = st == 'resolved' || c.status == '3' || st == 'selesai';
        if (isResolved && !_isTempTimestampId(c.id)) return false;
        return _isSameContactAccount(c, chat);
      });
      if (existingIdx != -1) {
        final existing = _chats[existingIdx];
        final merged = existing.copyWith(
          sender: chat.sender.isNotEmpty ? chat.sender : existing.sender,
          contactId: existing.contactId.isNotEmpty ? existing.contactId : chat.contactId,
          ctRealId: existing.ctRealId.isNotEmpty ? existing.ctRealId : chat.ctRealId,
          extId: existing.extId.isNotEmpty ? existing.extId : chat.extId,
        );
        _chats[existingIdx] = merged;
        _localOverrides[merged.id] = merged;
        _overrideTimestamps[merged.id] = DateTime.now().toUtc().toIso8601String();
        _saveLocalOverrides();
        notifyListeners();
        return;
      }
    }

    // Simpan chat baru ke local overrides agar tersimpan secara permanen melewati hot restart
    _localOverrides[chat.id] = chat;
    _overrideTimestamps[chat.id] = DateTime.now().toUtc().toIso8601String();
    _saveLocalOverrides();

    // Hindari duplikasi di _chats dan _allMasterChats
    final idx = _chats.indexWhere((c) => c.id == chat.id);
    if (idx != -1) {
      _chats[idx] = chat;
    } else {
      _chats.insert(0, chat);
    }
    final masterIdx = _allMasterChats.indexWhere((c) => c.id == chat.id);
    if (masterIdx != -1) {
      _allMasterChats[masterIdx] = chat;
    } else if (_allMasterChats.isNotEmpty) {
      _allMasterChats.insert(0, chat);
    }
    notifyListeners();
  }

  void updateLocalLastMessage(
    String roomId,
    String lastMessage, {
    bool isFromMe = true,
    bool updateTimeAndPosition = true,
    String? overrideTime,
    String? lastMessageType,
    bool isDeletion = false,
  }) {
    if (lastMessage.contains('[-{=||=}-]')) {
      lastMessage = '📍 Location';
    }

    if (isFromMe) {
      recordRecentSentMessage(roomId, lastMessage);
      _localUnreadOverrides.remove(roomId);
      if (!_readIds.contains(roomId)) {
        _readIds.add(roomId);
        _saveReadState();
      }
    }

    if (isDeletion) {
      _roomsWithDeletions.add(roomId);
      _deletionTimestamps[roomId] = DateTime.now().toUtc().toIso8601String();
      _saveDeletionTimestamps();
    }

    int index = _chats.indexWhere((c) => c.id == roomId);
    if (index == -1) {
      final strippedIncoming = roomId.replaceAll(RegExp(r'^[0-9]+_'), '');
      index = _chats.indexWhere(
        (c) => c.id.replaceAll(RegExp(r'^[0-9]+_'), '') == strippedIncoming,
      );
    }
    if (index >= 0) {
      final newTime =
          overrideTime ??
          (updateTimeAndPosition ? _getTopSortTime() : _chats[index].time);
      String resolvedLastMessageType = lastMessageType ?? '1';
      if (lastMessageType == null) {
        final lowerMsg = lastMessage.toLowerCase().trim();
        if (lowerMsg.contains('🎤') ||
            lowerMsg.contains('pesan suara') ||
            lowerMsg.contains('voice note') ||
            lowerMsg.contains('.ogg') ||
            lowerMsg.contains('.opus') ||
            lowerMsg.contains('.mp3') ||
            lowerMsg.contains('.wav') ||
            lowerMsg.contains('.m4a') ||
            lowerMsg.contains('voice_')) {
          resolvedLastMessageType = '2';
        } else if (lowerMsg.contains('📷') ||
            lowerMsg.contains('foto') ||
            lowerMsg.contains('photo')) {
          resolvedLastMessageType = '3';
        } else if (lowerMsg.contains('🎬') || lowerMsg.contains('video')) {
          resolvedLastMessageType = '4';
        } else if (lowerMsg.contains('📄') || lowerMsg.contains('dokumen')) {
          resolvedLastMessageType = '5';
        } else if (lowerMsg.contains('🌟') || lowerMsg.contains('sticker')) {
          resolvedLastMessageType = '16';
        }
      }

      final bool isArchived =
          _chats[index].isArchived ||
          isRoomArchived(roomId) ||
          isRoomArchived(_chats[index].id);
      if (isArchived) {
        _archivedIds.add(roomId);
        _archivedIds.add(_chats[index].id);
      }

      final chat = _chats[index].copyWith(
        lastMessage: lastMessage,
        lastMessageType: resolvedLastMessageType,
        isLastMessageFromMe: isFromMe,
        needReply: isFromMe ? false : _chats[index].needReply,
        unreadCount: isFromMe ? 0 : _chats[index].unreadCount,
        time: newTime,
        sdrMsg: isFromMe ? 'me' : _chats[index].sdrMsg,
        isArchived: isArchived,
      );

      // Simpan sebagai override agar tidak tertimpa Inbox/GetList yang usang
      _localOverrides[roomId] = chat;
      _overrideTimestamps[roomId] = DateTime.now().toUtc().toIso8601String();
      _saveLocalOverrides();

      if (updateTimeAndPosition && !chat.isPinned && !isArchived) {
        // Pindahkan obrolan ke posisi paling atas (hanya untuk chat aktif yang TIDAK di-pin dan TIDAK di-arsip)
        // Chat yang di-pin posisinya diatur oleh getter sortedChats via _pinnedIds, bukan oleh posisi di _chats raw.
        _chats.removeAt(index);
        _chats.insert(0, chat);
      } else {
        // Update di tempat:
        // - Jika isPinned atau isArchived: jangan pindah posisi agar urutan tidak berubah saat ada pesan baru.
        // - Jika !updateTimeAndPosition: misal saat hapus pesan, waktu bisa mundur.
        _chats[index] = chat;
      }

      _saveLocalOverrides();
      notifyListeners();
    }
  }

  /// Hanya merefresh halaman pertama percakapan tanpa mereset pagination.
  /// Digunakan oleh SignalR dan polling untuk memperbarui data tanpa merusak scroll tanpa batas.
  Future<void> refreshFirstPage({
    int? customStatusCode,
    bool showLoading = false,
  }) async {
    if (_isLoading || _isLoadingMore || _isRefreshingFirstPage) {
      if (_isRefreshingFirstPage) {
        _pendingRefreshFirstPage = true;
      }
      return;
    }
    _isRefreshingFirstPage = true;
    _pendingRefreshFirstPage = false;

    if (showLoading) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final statusCode =
          customStatusCode ?? _statusCodeForFilter(_activeFilter);

      // ── Jalur 1: Server-Side Filters only ──────────────────────────────────
      // Jalankan getConversations dan penyegaran direktori Contact & Links secara paralel
      // agar tidak terjadi race condition di mana cache direktori lama menimpa nama baru dari server.
      final convFuture = _chatService.getConversations(
        statusCode: statusCode,
        skip: 0,
        take: _pageSize,
        accountIds: _filterAccountIds.isNotEmpty
            ? _filterAccountIds.join(',')
            : null,
        contactId: _filterContact,
        groupId: _filterGroup,
        campaignId: _filterCampaign,
        dealId: _filterDeal,
        humanAgentId: _filterHumanAgent,
        // linkId → HTTP 500, funnelId, tagsId → client-side
      );

      Future<void>? dirRefreshFuture;
      final nowRefresh = DateTime.now();
      if (_lastContactsDirectoryFetch == null ||
          nowRefresh.difference(_lastContactsDirectoryFetch!).inSeconds >= 5) {
        _lastContactsDirectoryFetch = nowRefresh;
        dirRefreshFuture = Future.wait([
          getContactsResponse(forceRefresh: true),
          getCachedLinks(forceRefresh: true),
          // Muat juga data grup agar foto profil grup tampil di daftar chat
          getGroupsResponse(forceRefresh: true),
        ]).then((_) {}).catchError((_) {});
      }

      final response = await convFuture;
      if (dirRefreshFuture != null) {
        await dirRefreshFuture.timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
      }

      if (!response.isError && response.data != null) {
        final freshData = response.data!.where((c) {
          final name = c.participantEmail.toLowerCase().trim();
          return name != 'saved messages' && name != 'pesan tersimpan';
        }).toList();
        final existingIds = _chats.map((c) => c.id).toSet();

        // Update existing chats yang datanya berubah
        for (final conv in freshData) {
          var chat = conv.toChatModel();

          // FIX: Resolve channelType dari ChId menggunakan account cache
          if (chat.channelType.isEmpty && chat.chId.isNotEmpty) {
            final resolvedCode = _resolveChannelCode(chat.chId);
            if (resolvedCode.isNotEmpty) {
              chat = chat.copyWith(channelType: resolvedCode);
            }
          }

          // Apply locally cached mapping for tags and funnel
          chat = _applyTagAndFunnelMapping(chat, conv);

          // FIX: Jika API Backend mengatakan Agent yang terakhir membalas,
          // Maka unreadCount HARUS 0, dan kita harus menghapus local override yang mungkin salah (akibat false-negative SignalR).
          if (chat.isLastMessageFromMe) {
            _localUnreadOverrides.remove(chat.id);
            if (!_readIds.contains(chat.id)) _readIds.add(chat.id);
            chat = chat.copyWith(unreadCount: 0);
          } else if (chat.unreadCount > 0 || chat.needReply) {
            _readIds.remove(chat.id);
          }

          // Daftarkan server-pinned chat ke _pinnedIds jika belum ada
          // KONSISTEN: Tambahkan pinned chat baru ke AWAL (beginning) seperti togglePin
          if (chat.isPinned && !_pinnedIds.contains(chat.id)) {
            _pinnedIds = {chat.id, ..._pinnedIds};
            _savePinnedState();
          }

          // Apply persisted local state
          final isArchived = chat.isArchived || isRoomArchived(chat.id);
          if (isArchived) {
            _archivedIds.add(chat.id);
          }
          chat = chat.copyWith(
            isPinned: chat.isPinned || _pinnedIds.contains(chat.id),
            isArchived: isArchived,
            unreadCount:
                (chat.isLastMessageFromMe ||
                    PushNotificationService.currentRoomId == chat.id)
                ? 0
                : (_readIds.contains(chat.id)
                      ? 0
                      : (_localUnreadOverrides[chat.id] ?? chat.unreadCount)),
          );

          final idx = _chats.indexWhere((c) => c.id == chat.id);
          if (idx != -1) {
            final oldChat = _chats[idx];
            // ARSIP SHIELD: Pertahankan status arsip lokal agar tidak dibatalkan
            // oleh data server (St: 1/2) pada saat refreshFirstPage.
            if (oldChat.isArchived ||
                isRoomArchived(oldChat.id) ||
                isRoomArchived(chat.id)) {
              _archivedIds.add(oldChat.id);
              _archivedIds.add(chat.id);
              chat = chat.copyWith(isArchived: true);
            }
            // FIX: Hanya pertahankan oldChat.sender jika nama lama bukan nomor telepon
            // DAN nama baru dari server HANYA merupakan nomor telepon mentah.
            if (oldChat.sender.isNotEmpty && oldChat.sender != chat.sender) {
              final isOldSenderANumber = RegExp(
                r'^\+?[0-9\s\-()]+$',
              ).hasMatch(oldChat.sender);
              final isNewSenderANumber = RegExp(
                r'^\+?[0-9\s\-()]+$',
              ).hasMatch(chat.sender);
              if (!isOldSenderANumber && isNewSenderANumber) {
                chat = chat.copyWith(sender: oldChat.sender);
              }
            }
            // Terapkan nama kontak efektif terbaru (sinkron dengan menu Kontak)
            final persistedName = resolveEffectiveContactName(
              chat,
              incomingServerName: chat.sender,
            );
            if (persistedName.isNotEmpty) {
              chat = chat.copyWith(sender: persistedName);
            }
            // Terapkan assigned agent override saat kembali ke halaman utama / refresh first page
            chat = _applyAgentOverride(chat);

            final persistedAvatarOld = getSavedAvatarUrl(chat);
            if (persistedAvatarOld != null && persistedAvatarOld.isNotEmpty) {
              chat = chat.copyWith(avatarUrl: persistedAvatarOld);
            }

            // FIX: Lindungi override lokal agar tidak tertimpa oleh data server yang USANG.
            // Override bertahan SELAMANYA sampai server mengirim pesan yang BENAR-BENAR lebih baru.
            if (_localOverrides.containsKey(chat.id)) {
              final localChat = _localOverrides[chat.id]!;
              final localTimeStr = localChat.time;
              final localTime = DateTime.tryParse(
                localTimeStr.endsWith('Z') ? localTimeStr : '${localTimeStr}Z',
              );

              final serverIsNewer = _isServerDataNewer(
                roomId: chat.id,
                serverTimeStr: chat.time,
                serverLastMsg: chat.lastMessage,
                localTime: localTime,
              );

              if (serverIsNewer) {
                // Ada pesan baru sungguhan, hapus override dan terima data server
                _localOverrides.remove(chat.id);
                _overrideTimestamps.remove(chat.id);
                _deletionTimestamps.remove(chat.id);
                _roomsWithDeletions.remove(chat.id);
                _saveLocalOverrides();
                // Jatuh ke logika generic/label di bawah
              } else {
                // Server masih mengembalikan data lama, PERTAHANKAN override lokal
                chat = chat.copyWith(
                  lastMessage: localChat.lastMessage,
                  lastMessageType: localChat.lastMessageType,
                  time: localChat.time,
                  isLastMessageFromMe: localChat.isLastMessageFromMe,
                );
                _chats[idx] = chat;
                continue;
              }
            }

            // FIX: Cegah string generik ("File", "Document") menimpa JSON array media yang sudah valid
            final lowerNew = chat.lastMessage.toLowerCase().trim();
            final oldMsg = oldChat.lastMessage.trim();

            final isGeneric =
                lowerNew.isEmpty ||
                lowerNew == 'null' ||
                const [
                  'file',
                  'document',
                  'document(empty)',
                  'voice',
                  'voice(empty)',
                  'voice note',
                  'photo',
                  'foto',
                  'image',
                  'image(empty)',
                  'video',
                  'video(empty)',
                  'audio',
                  'audio(empty)',
                  'attachment',
                  'lampiran',
                  'pesan suara',
                  'sticker',
                  'stiker',
                ].contains(lowerNew) ||
                (lowerNew.length <= 20 &&
                    (lowerNew.startsWith('document(') ||
                        lowerNew.startsWith('voice(') ||
                        lowerNew.startsWith('image(') ||
                        lowerNew.startsWith('video('))) ||
                RegExp(r'^[\d\.:]+$').hasMatch(lowerNew);

            final oldIsLocalLabel = [
              'voice note',
              'pesan suara',
              'photo',
              'foto',
              'video',
              'audio',
              'sticker',
            ].any((lbl) => oldMsg.toLowerCase().contains(lbl));

            if (isGeneric) {
              if (oldMsg.startsWith('{') ||
                  oldMsg.startsWith('[') ||
                  oldIsLocalLabel) {
                chat = chat.copyWith(
                  lastMessage: oldChat.lastMessage,
                  lastMessageType: oldChat.lastMessageType,
                );
              }
            } else if (lowerNew.startsWith('{') || lowerNew.startsWith('[')) {
              // Jika JSON baru datang, tapi tidak memiliki ciri-ciri audio yang jelas
              final newIsAudioJson =
                  lowerNew.contains('"type":2') ||
                  lowerNew.contains('"type": 2') ||
                  lowerNew.contains('"ptt":true') ||
                  lowerNew.contains('"ptt": true') ||
                  lowerNew.contains('.ogg') ||
                  lowerNew.contains('.mp3') ||
                  lowerNew.contains('.opus');

              // Apakah pesan lama adalah audio? (JSON lengkap ATAU label manual)
              final oldIsAudioJson =
                  oldMsg.toLowerCase().contains('"type":2') ||
                  oldMsg.toLowerCase().contains('"type": 2') ||
                  oldMsg.toLowerCase().contains('"ptt":true') ||
                  oldMsg.toLowerCase().contains('"ptt": true');
              final oldIsAudioLabel =
                  oldMsg.toLowerCase().contains('voice note') ||
                  oldMsg.toLowerCase().contains('pesan suara');
              if ((oldIsAudioJson || oldIsAudioLabel) && !newIsAudioJson) {
                chat = chat.copyWith(
                  lastMessage: oldChat.lastMessage,
                  lastMessageType: oldChat.lastMessageType,
                );
              }
            } else if ((oldIsLocalLabel ||
                    oldMsg.startsWith('{') ||
                    oldMsg.startsWith('[')) &&
                lowerNew.length <= 15 &&
                oldMsg.toLowerCase().contains(lowerNew)) {
              chat = chat.copyWith(
                lastMessage: oldChat.lastMessage,
                lastMessageType: oldChat.lastMessageType,
              );
            }

            // FIX: Cek apakah pesan terakhir adalah pesan yang baru kita kirim dari aplikasi ini
            final bool isSentByMeRecently = isRecentMessageFromMe(
              chat.id,
              chat.lastMessage,
            );

            if (isSentByMeRecently) {
              chat = chat.copyWith(
                isLastMessageFromMe: true,
                needReply: false,
                unreadCount: 0,
                sdrMsg: 'me',
              );
            } else if (!chat.isLastMessageFromMe &&
                oldChat.isLastMessageFromMe) {
              // FIX: Pewarisan isLastMessageFromMe dari cache lokal
              final newLower = chat.lastMessage.toLowerCase().trim();
              final oldLower = oldChat.lastMessage.toLowerCase().trim();
              final isMediaJSON =
                  newLower.startsWith('{') || newLower.startsWith('[');
              final oldHasMediaLabel = [
                'photo',
                'foto',
                'video',
                'voice',
                'suara',
                'audio',
                'file',
                'document',
                'sticker',
                'location',
                'lokasi',
                'media',
              ].any((lbl) => oldLower.contains(lbl));
              final isTextMatch =
                  oldLower.isNotEmpty &&
                  newLower.isNotEmpty &&
                  newLower == oldLower;
              if (isTextMatch || (isMediaJSON && oldHasMediaLabel)) {
                chat = chat.copyWith(
                  isLastMessageFromMe: true,
                  needReply: false,
                  unreadCount: 0,
                  sdrMsg: 'me',
                );
              }
            }

            if (_recentIsMeFlags.containsKey(chat.id) &&
                _recentIsMeFlags[chat.id] == true) {
              chat = chat.copyWith(
                isLastMessageFromMe: true,
                needReply: false,
                unreadCount: 0,
                sdrMsg: 'me',
              );
            }

            // FIX UNREAD COUNT DI API LIST:
            // Polling API List sering mengembalikan Uc: 0 jika Backend NoBox mendeteksi websocket aktif.
            // Jika waktu pesan ini lebih baru dan bukan dari kita, maka KITA HARUS MENG-INCREMENT UNREAD.
            final serverTimeParsed = DateTime.tryParse(
              chat.time.endsWith('Z') ? chat.time : chat.time + 'Z',
            );
            final oldTimeParsed = DateTime.tryParse(
              oldChat.time.endsWith('Z') ? oldChat.time : oldChat.time + 'Z',
            );

            if (serverTimeParsed != null &&
                (oldTimeParsed == null ||
                    serverTimeParsed.isAfter(oldTimeParsed))) {
              if (!chat.isLastMessageFromMe &&
                  PushNotificationService.currentRoomId != chat.id &&
                  chat.lastMessage != 'Site.Inbox.DeletedMessage') {
                final currentUc =
                    _localUnreadOverrides[chat.id] ?? oldChat.unreadCount;
                final forcedUc = currentUc + 1;
                _localUnreadOverrides[chat.id] = forcedUc;
                chat = chat.copyWith(unreadCount: forcedUc);
                _readIds.remove(chat.id);
                _saveReadState();
                debugPrint(
                  'ChatProvider: 📈 Incremented Unread (via API List) for room ${chat.id}. New Uc: $forcedUc',
                );
              } else if (chat.isLastMessageFromMe) {
                // Jika pesan baru ini dari kita (misal kita balas dari web), reset unread
                _localUnreadOverrides.remove(chat.id);
                if (!_readIds.contains(chat.id)) _readIds.add(chat.id);
                chat = chat.copyWith(unreadCount: 0);
                _saveReadState();
              }
            } else {
              // WAKTU SAMA (bukan pesan lebih baru).
              // FIX: Hormati cache unread lokal! Karena Backend NoBox sering mereturn uc=0 pada saat waktu sama (bug online),
              // Jika kita tidak menggunakan _localUnreadOverrides di sini, maka angka badge akan HILANG SECARA TIBA-TIBA (menjadi 0).
              chat = chat.copyWith(
                unreadCount: _localUnreadOverrides[chat.id] ?? chat.unreadCount,
              );
            }

            _chats[idx] = chat;
          } else {
            // FIX: Bersihkan/Timpa dummy chat atau room sementara (ID timestamp) yang dibuat lokal
            // jika contactId atau nomor telepon cocok — mencegah duplikasi chat room
            final dummyIdx = _chats.indexWhere((c) {
              if ((c.id.isEmpty || c.id == '0') &&
                  c.contactId == chat.contactId) {
                return true;
              }
              if (_isTempTimestampId(c.id) && _isSameContactAccount(c, chat)) {
                return true;
              }
              return false;
            });
            if (dummyIdx != -1) {
              final oldTempId = _chats[dummyIdx].id;
              if (oldTempId != chat.id) {
                _localOverrides.remove(oldTempId);
                _overrideTimestamps.remove(oldTempId);
                _saveLocalOverrides();
              }
              _chats[dummyIdx] = chat;
              existingIds.add(
                chat.id,
              ); // Cegah agar tidak ditambah ganda di step newChats
            }
          }
        }

        // Tambahkan kontak baru yang belum ada
        final newChats = freshData.where((c) => !existingIds.contains(c.toChatModel().id)).map((
          c,
        ) {
          var chat = c.toChatModel();

          // FIX: Resolve channelType dari ChId menggunakan account cache
          if (chat.channelType.isEmpty && chat.chId.isNotEmpty) {
            final resolvedCode = _resolveChannelCode(chat.chId);
            if (resolvedCode.isNotEmpty) {
              chat = chat.copyWith(channelType: resolvedCode);
            }
          }

          // Apply locally cached mapping for tags and funnel
          chat = _applyTagAndFunnelMapping(chat, c);

          // Terapkan nama kontak efektif terbaru (sinkron dengan menu Kontak)
          final persistedName = resolveEffectiveContactName(
            chat,
            incomingServerName: chat.sender,
          );
          if (persistedName.isNotEmpty) {
            chat = chat.copyWith(sender: persistedName);
          }
          chat = _applyAgentOverride(chat);

          final persistedAvatarNew = getSavedAvatarUrl(chat);
          if (persistedAvatarNew != null && persistedAvatarNew.isNotEmpty) {
            chat = chat.copyWith(avatarUrl: persistedAvatarNew);
          }

          // FIX: Terapkan local overrides saat app baru load (Hot Restart)
          if (_localOverrides.containsKey(chat.id)) {
            final localChat = _localOverrides[chat.id]!;
            final localTimeStr = localChat.time;
            final localTime = DateTime.tryParse(
              localTimeStr.endsWith('Z') ? localTimeStr : '${localTimeStr}Z',
            );

            final serverIsNewer = _isServerDataNewer(
              roomId: chat.id,
              serverTimeStr: chat.time,
              serverLastMsg: chat.lastMessage,
              localTime: localTime,
            );

            if (!serverIsNewer) {
              // Server masih mengembalikan data lama, PERTAHANKAN override lokal
              chat = chat.copyWith(
                lastMessage: localChat.lastMessage,
                lastMessageType:
                    localChat.lastMessageType ?? chat.lastMessageType,
                time: localChat.time,
                isLastMessageFromMe: localChat.isLastMessageFromMe,
              );
            } else {
              // Override kadaluarsa, terima data server
              _localOverrides.remove(chat.id);
              _overrideTimestamps.remove(chat.id);
              _deletionTimestamps.remove(chat.id);
              _roomsWithDeletions.remove(chat.id);
              _saveLocalOverrides();
            }
          }

          final oldIdx = _chats.indexWhere((c) => c.id == chat.id);
          if (oldIdx != -1) {
            bool isTimeDifferent = false;
            try {
              final t1 = DateTime.parse(
                chat.time.endsWith('Z') ? chat.time : chat.time + 'Z',
              );
              final t2 = DateTime.parse(
                _chats[oldIdx].time.endsWith('Z')
                    ? _chats[oldIdx].time
                    : _chats[oldIdx].time + 'Z',
              );
              isTimeDifferent = t1.difference(t2).inSeconds.abs() > 0;
            } catch (e) {
              isTimeDifferent = chat.time != _chats[oldIdx].time;
            }

            if (isTimeDifferent && chat.unreadCount > 0) {
              _readIds.remove(chat.id);
            }
          } else if (chat.unreadCount > 0) {
            _readIds.remove(chat.id);
          }

          // Tidak boleh memaksa unreadCount = 1 untuk obrolan dari API List New,
          // karena dapat menyebabkan obrolan lama yang sudah dibaca ikut muncul unread = 1.

          if (chat.isPinned && !_pinnedIds.contains(chat.id)) {
            // KONSISTEN: Tambahkan pinned chat baru ke AWAL (beginning) seperti togglePin
            _pinnedIds = {chat.id, ..._pinnedIds};
            _savePinnedState();
          }

          final isArchived = chat.isArchived || isRoomArchived(chat.id);
          if (isArchived) {
            _archivedIds.add(chat.id);
          }
          return chat.copyWith(
            isPinned: chat.isPinned || _pinnedIds.contains(chat.id),
            isArchived: isArchived,
            unreadCount: _readIds.contains(chat.id)
                ? 0
                : (_localUnreadOverrides[chat.id] ?? chat.unreadCount),
          );
        }).toList();

        // ARSIP SHIELD: Jangan pernah menambahkan room yang sudah diarsipkan ke
        // daftar utama, bahkan jika server mengembalikannya tanpa status archived.
        final currentChatIds = _chats.map((c) => c.id).toSet();
        final nonArchivedNewChats = newChats.where((chat) {
          if (chat.isArchived) return false;
          if (_archivedIds.contains(chat.id)) return false;
          if (currentChatIds.contains(chat.id)) return false;
          currentChatIds.add(chat.id);
          return true;
        }).toList();

        if (nonArchivedNewChats.isNotEmpty) {
          _chats.insertAll(0, nonArchivedNewChats);
        }

        // 1. Check for DeletedMessages, system logs, or rooms with deleted messages
        final prefs = await SharedPreferences.getInstance();
        final deletedRooms = _chats
            .where((c) {
              final lower = c.lastMessage.toLowerCase();
              final isSystemOrPlaceholder =
                  c.lastMessage == 'Site.Inbox.DeletedMessage' ||
                  lower.contains('site.inbox.') ||
                  lower.contains('percakapan di-assign') ||
                  lower.contains('percakapan diselesaikan') ||
                  lower.contains('bot diaktifkan') ||
                  lower.contains('pemberitahuan sistem');
              if (isSystemOrPlaceholder) return true;

              if (!_localOverrides.containsKey(c.id)) {
                final delList = prefs.getStringList('deleted_ids_${c.id}');
                if (delList != null && delList.isNotEmpty) {
                  return true;
                }
              }
              return false;
            })
            .map((c) => c.id)
            .toList();
        if (deletedRooms.isNotEmpty) {
          _fetchRealLastMessagesForDeletedRooms(deletedRooms);
        }

        // Simpan avatar dari data direktori (grup, kontak, link) ke cache agar
        // foto profil tampil di daftar chat tanpa perlu membuka detail percakapan.
        _persistServerAvatars(_chats);
        _batchCacheAvatarsFromDirectory();
        _prefetchMissingAvatars();

        notifyListeners();
      }
    } catch (e) {
      debugPrint('ChatProvider: refreshFirstPage error: $e');
    } finally {
      _isRefreshingFirstPage = false;
      if (_isLoading) {
        _isLoading = false;
        notifyListeners();
      }
      if (_pendingRefreshFirstPage && !_isDisposed) {
        _pendingRefreshFirstPage = false;
        unawaited(refreshFirstPage());
      }
    }
  }

  /// Mengambil lebih banyak chat untuk pagination scroll tanpa batas.
  /// Menambahkan data baru ke daftar yang sudah ada. Menjaga dari request ganda.
  // FITUR 2: Paging untuk mengambil data chat berikutnya berdasarkan posisi scroll.
  Future<void> fetchMoreChats() async {
    // Guard: prevent duplicate fetch
    if (_isLoadingMore || !_hasMore) return;

    _isLoadingMore = true;
    _fetchGeneration++;
    final currentGen = _fetchGeneration;
    notifyListeners();

    try {
      final statusCode = _statusCodeForFilter(_activeFilter);
      // ── Jalur 1: Server-Side Filters only ──────────────────────────────────
      final response = await _chatService.getConversations(
        statusCode: statusCode,
        skip: _currentSkip,
        take: _pageSize,
        accountIds: _filterAccountIds.isNotEmpty
            ? _filterAccountIds.join(',')
            : null,
        contactId: _filterContact,
        groupId: _filterGroup,
        campaignId: _filterCampaign,
        dealId: _filterDeal,
        humanAgentId: _filterHumanAgent,
        // linkId → HTTP 500, funnelId, tagsId → client-side
      );

      // Guard: jika generation sudah berubah (user ganti tab), abaikan
      if (currentGen != _fetchGeneration) {
        _isLoadingMore = false;
        notifyListeners();
        return;
      }

      if (!response.isError && response.data != null) {
        final newConversations = response.data!;
        debugPrint(
          '📄 [Pagination] Loaded ${newConversations.length} more items (skip=$_currentSkip)',
        );

        if (newConversations.isEmpty) {
          _hasMore = false;
        } else {
          final existingIds = _chats.map((c) => c.id).toSet();

          final newChats = newConversations
              .map((c) {
                var chat = c.toChatModel();

                // Apply locally cached mapping for tags and funnel
                chat = _applyTagAndFunnelMapping(chat, c);

                final resolvedPagingName = resolveEffectiveContactName(
                  chat,
                  incomingServerName: chat.sender,
                );
                if (resolvedPagingName.isNotEmpty) {
                  chat = chat.copyWith(sender: resolvedPagingName);
                }

                final persistedPagingAvatar = getSavedAvatarUrl(chat);
                if (persistedPagingAvatar != null &&
                    persistedPagingAvatar.isNotEmpty) {
                  chat = chat.copyWith(avatarUrl: persistedPagingAvatar);
                }

                if (chat.isPinned && !_pinnedIds.contains(chat.id)) {
                  // KONSISTEN: Tambahkan pinned chat baru ke AWAL (beginning) seperti togglePin
                  _pinnedIds = {chat.id, ..._pinnedIds};
                  _savePinnedState();
                }

                // Apply persisted local state
                final isArchived = chat.isArchived || isRoomArchived(chat.id);
                if (isArchived) {
                  _archivedIds.add(chat.id);
                }
                return chat.copyWith(
                  isPinned: chat.isPinned || _pinnedIds.contains(chat.id),
                  isArchived: isArchived,
                  unreadCount: _readIds.contains(chat.id)
                      ? 0
                      : (_localUnreadOverrides[chat.id] ?? chat.unreadCount),
                );
              })
              .where((chat) => !existingIds.contains(chat.id))
              .toList();

          _chats.addAll(newChats);
          _persistServerAvatars(newChats);
          _prefetchMissingAvatars();
          _currentSkip += newConversations.length;

          // Jika data < 20, matikan hasMore
          if (newConversations.length < _pageSize) {
            _hasMore = false;
          } else {
            _hasMore = true;
          }

          debugPrint(
            '📄 [Pagination] Total chats now: ${_chats.length}, hasMore=$_hasMore',
          );

          // PERF: Perbarui master list saat paging pada tab 'All' agar filter
          // lokal selanjutnya tetap lengkap.
          if (_activeFilter == 'All') {
            _allMasterChats = List.from(_chats);
          }
          _batchCacheAvatarsFromDirectory();
          _prefetchMissingAvatars();
        }
      } else {
        // Guard: jika generation sudah berubah, abaikan error
        if (currentGen != _fetchGeneration) {
          _isLoadingMore = false;
          notifyListeners();
          return;
        }
        debugPrint('📄 [Pagination] Error loading more: ${response.error}');
        // Don't set _hasMore to false on error — allow retry
      }
    } catch (e) {
      // Guard: jika generation sudah berubah, abaikan exception
      if (currentGen != _fetchGeneration) return;
      debugPrint('📄 [Pagination] Exception loading more: $e');
    } finally {
      // Guard: hanya notify jika generation masih sama
      if (currentGen == _fetchGeneration) {
        _isLoadingMore = false;
        notifyListeners();
      }
    }
  }

  // ── Persisted State Management ──

  Future<void> _loadPersistedState() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Load Overrides
      await _loadLocalOverrides();

      final pinnedJson = prefs.getString(_pinnedKey);
      if (pinnedJson != null) {
        _pinnedIds = Set<String>.from(jsonDecode(pinnedJson));
      }

      final archivedJson = prefs.getString(_archivedKey);
      if (archivedJson != null) {
        _archivedIds = Set<String>.from(jsonDecode(archivedJson));
      }

      // Muat cache daftar arsip agar halaman arsip langsung tampil seketika
      // saat aplikasi baru dibuka, tanpa menunggu fetch dari server.
      final cachedJson = prefs.getString(_cachedArchivedListKey);
      if (cachedJson != null) {
        try {
          final decoded = jsonDecode(cachedJson) as List<dynamic>;
          for (final item in decoded) {
            final m = item as Map<String, dynamic>;
            final id = m['id']?.toString() ?? '';
            if (id.isNotEmpty && !_chats.any((c) => c.id == id)) {
              _chats.add(
                ChatModel(
                  id: id,
                  sender: m['sender']?.toString() ?? 'Unknown',
                  lastMessage: m['lastMessage']?.toString() ?? '',
                  time: m['time']?.toString() ?? '',
                  unreadCount: m['unreadCount'] is int ? m['unreadCount'] : 0,
                  status: m['status']?.toString() ?? 'Archived',
                  agentName: m['agentName']?.toString() ?? '',
                  isArchived: true,
                  avatarUrl: m['avatarUrl']?.toString(),
                  channelName: m['channelName']?.toString() ?? '',
                  channelType: m['channelType']?.toString() ?? '',
                  chId: m['chId']?.toString() ?? '',
                  contactId: m['contactId']?.toString() ?? '',
                  accountId: m['accountId']?.toString() ?? '',
                ),
              );
              // Pastikan id juga terdaftar sebagai arsip agar status konsisten.
              _archivedIds.add(id);
              final numId = id.replaceAll(RegExp(r'[^0-9]'), '');
              if (numId.isNotEmpty) _archivedIds.add(numId);
            }
          }
        } catch (_) {}
      }

      final readJson = prefs.getString(_readKey);
      if (readJson != null) {
        _readIds = Set<String>.from(jsonDecode(readJson));
      }

      final starredJson = prefs.getString(_starredKey);
      if (starredJson != null) {
        _starredMessageIds = Set<String>.from(jsonDecode(starredJson));
      }

      final starredDataJson = prefs.getString(_starredDataKey);
      if (starredDataJson != null) {
        _starredMessages.clear();
        final list = jsonDecode(starredDataJson) as List;
        _starredMessages.addAll(list.cast<Map<String, dynamic>>());
      }

      // Load nama kontak yang sudah disave
      final savedNamesJson = prefs.getString(_savedContactNamesKey);
      debugPrint('ChatProvider: 🔍 savedContactNames raw: $savedNamesJson');
      if (savedNamesJson != null) {
        try {
          final decoded = jsonDecode(savedNamesJson) as Map<String, dynamic>;
          _savedContactNames = decoded.map((k, v) => MapEntry(k, v.toString()));
          debugPrint(
            'ChatProvider: ✅ Loaded ${_savedContactNames.length} saved names: $_savedContactNames',
          );
        } catch (e) {
          debugPrint('ChatProvider: ❌ Error decoding saved contact names: $e');
        }
      } else {
        debugPrint(
          'ChatProvider: ⚠️ No saved contact names in prefs (key=$_savedContactNamesKey)',
        );
      }

      // Load data lokasi kontak yang sudah disave
      final savedLocationsJson = prefs.getString(_savedContactLocationsKey);
      if (savedLocationsJson != null) {
        try {
          final decoded =
              jsonDecode(savedLocationsJson) as Map<String, dynamic>;
          _savedContactLocations = decoded.map((k, v) {
            final locMap = (v as Map<String, dynamic>).map(
              (lk, lv) => MapEntry(lk, lv.toString()),
            );
            return MapEntry(k, locMap);
          });
          debugPrint(
            'ChatProvider: ✅ Loaded ${_savedContactLocations.length} saved locations',
          );
        } catch (e) {
          debugPrint(
            'ChatProvider: ❌ Error decoding saved contact locations: $e',
          );
        }
      }

      // Load data agent assignments yang sudah disave
      final savedAgentsJson = prefs.getString(_savedAgentNamesKey);
      if (savedAgentsJson != null) {
        try {
          final decoded = jsonDecode(savedAgentsJson) as Map<String, dynamic>;
          _savedAgentNames = decoded.map((k, v) => MapEntry(k, v.toString()));
          debugPrint(
            'ChatProvider: ✅ Loaded ${_savedAgentNames.length} saved agent names: $_savedAgentNames',
          );
        } catch (e) {
          debugPrint('ChatProvider: ❌ Error decoding saved agent names: $e');
        }
      }

      // Load data status block/unblock yang sudah disave
      final savedBlocksJson = prefs.getString(_savedBlockStatesKey);
      if (savedBlocksJson != null) {
        try {
          final decoded = jsonDecode(savedBlocksJson) as Map<String, dynamic>;
          _savedBlockStates = decoded.map(
            (k, v) =>
                MapEntry(k, v == true || v == 'true' || v == 1 || v == '1'),
          );
          debugPrint(
            'ChatProvider: ✅ Loaded ${_savedBlockStates.length} saved block states',
          );
        } catch (e) {
          debugPrint('ChatProvider: ❌ Error decoding saved block states: $e');
        }
      }

      // Load cache avatar URL terbaru dari DetailRoom
      final savedAvatarsJson = prefs.getString(_cachedAvatarUrlsKey);
      if (savedAvatarsJson != null) {
        try {
          final decoded = jsonDecode(savedAvatarsJson) as Map<String, dynamic>;
          _cachedAvatarUrls = decoded.map((k, v) => MapEntry(k, v.toString()));
          debugPrint(
            'ChatProvider: ✅ Loaded ${_cachedAvatarUrls.length} cached avatar URLs',
          );
        } catch (e) {
          debugPrint('ChatProvider: ❌ Error decoding cached avatar URLs: $e');
        }
      }

      // FIX: Injeksi avatar dari cache ke daftar chat saat aplikasi dimulai ulang
      if (_cachedAvatarUrls.isNotEmpty) {
        for (int i = 0; i < _chats.length; i++) {
          final cached = getSavedAvatarUrl(_chats[i]);
          if (cached != null && cached.isNotEmpty) {
            _chats[i] = _chats[i].copyWith(avatarUrl: cached);
          }
        }
        for (int i = 0; i < _allMasterChats.length; i++) {
          final cached = getSavedAvatarUrl(_allMasterChats[i]);
          if (cached != null && cached.isNotEmpty) {
            _allMasterChats[i] = _allMasterChats[i].copyWith(avatarUrl: cached);
          }
        }
      }
    } catch (e) {
      debugPrint('ChatProvider: ❌ Error loading persisted state: $e');
    }

    notifyListeners();
  }

  // PERF: Debounce penulisan state agar tidak terjadi banyak write
  // SharedPreferences dalam satu frame (mis. saat iterasi daftar chat).
  void _savePinnedState() {
    _savePinnedDebounce?.cancel();
    _savePinnedDebounce = Timer(const Duration(milliseconds: 400), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_pinnedKey, jsonEncode(_pinnedIds.toList()));
      } catch (e) {
        debugPrint('ChatProvider: Failed to save pinned state: $e');
      }
    });
  }

  void _saveArchivedState({bool immediate = false}) {
    if (immediate) {
      _saveArchivedDebounce?.cancel();
      SharedPreferences.getInstance()
          .then((prefs) {
            prefs.setString(_archivedKey, jsonEncode(_archivedIds.toList()));
          })
          .catchError((e) {
            debugPrint(
              'ChatProvider: Failed to save archived state immediately: $e',
            );
          });
      return;
    }
    _saveArchivedDebounce?.cancel();
    _saveArchivedDebounce = Timer(const Duration(milliseconds: 400), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_archivedKey, jsonEncode(_archivedIds.toList()));
      } catch (e) {
        debugPrint('ChatProvider: Failed to save archived state: $e');
      }
    });
  }

  /// Simpan daftar percakapan arsip ke cache lokal (SharedPreferences) agar
  /// pembukaan halaman arsip berikutnya langsung tampil tanpa menunggu server.
  Future<void> _saveCachedArchivedList() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = archivedChats
          .map(
            (c) => {
              'id': c.id,
              'sender': c.sender,
              'lastMessage': c.lastMessage,
              'time': c.time,
              'unreadCount': c.unreadCount,
              'status': c.status,
              'agentName': c.agentName,
              'isArchived': true,
              'avatarUrl': c.avatarUrl,
              'channelName': c.channelName,
              'channelType': c.channelType,
              'chId': c.chId,
              'contactId': c.contactId,
              'accountId': c.accountId,
            },
          )
          .toList();
      await prefs.setString(_cachedArchivedListKey, jsonEncode(list));
    } catch (_) {}
  }

  void _saveReadState() {
    _saveReadDebounce?.cancel();
    _saveReadDebounce = Timer(const Duration(milliseconds: 400), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_readKey, jsonEncode(_readIds.toList()));
      } catch (e) {
        debugPrint('ChatProvider: Failed to save read state: $e');
      }
    });
  }

  Future<void> _saveStarredState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_starredKey, jsonEncode(_starredMessageIds.toList()));
    await prefs.setString(_starredDataKey, jsonEncode(_starredMessages));
  }

  /// Simpan peta nama kontak ke SharedPreferences agar bertahan melewati restart.
  Future<void> _saveSavedContactNames() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _savedContactNamesKey,
      jsonEncode(_savedContactNames),
    );
  }

  /// Simpan peta data lokasi kontak ke SharedPreferences.
  Future<void> _saveSavedContactLocations() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _savedContactLocationsKey,
      jsonEncode(_savedContactLocations),
    );
  }

  /// Simpan peta nama agent ke SharedPreferences.
  Future<void> _saveSavedAgentNames() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_savedAgentNamesKey, jsonEncode(_savedAgentNames));
  }

  /// Simpan peta status block ke SharedPreferences.
  Future<void> _saveSavedBlockStates() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_savedBlockStatesKey, jsonEncode(_savedBlockStates));
  }

  /// Ambil data lokasi kontak yang disimpan secara lokal.
  /// Mendukung lookup melalui roomId, extId (nomor WhatsApp), contactId, dan ctRealId.
  Map<String, String>? getSavedContactLocation(String id) {
    if (_savedContactLocations.containsKey(id)) {
      return _savedContactLocations[id];
    }
    // Cek jika ID cocok dengan salah satu chat extId/contactId/ctRealId
    for (final chat in _chats) {
      if (chat.id == id &&
          chat.extId.isNotEmpty &&
          _savedContactLocations.containsKey(chat.extId)) {
        return _savedContactLocations[chat.extId];
      }
      if (chat.extId == id && _savedContactLocations.containsKey(chat.id)) {
        return _savedContactLocations[chat.id];
      }
      if (chat.contactId == id && _savedContactLocations.containsKey(chat.id)) {
        return _savedContactLocations[chat.id];
      }
      if (chat.ctRealId == id && _savedContactLocations.containsKey(chat.id)) {
        return _savedContactLocations[chat.id];
      }
    }
    return null;
  }

  /// Mengambil nama kontak yang tersimpan berdasarkan RoomId, Phone (ExtId), ContactId, atau CtRealId
  String? getSavedContactNameByRoomId(String roomId) {
    return _savedContactNames[roomId];
  }

  /// Menyimpan nama kontak ke cache lokal dan disk (_savedContactNames).
  Future<void> saveCachedContactName(String key, String name) async {
    final cleanKey = key.trim();
    final cleanName = name.trim();
    if (cleanKey.isEmpty || cleanName.isEmpty) return;
    _savedContactNames[cleanKey] = cleanName;
    final digits = cleanKey.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isNotEmpty) {
      _savedContactNames[digits] = cleanName;
    }
    await _saveSavedContactNames();
    notifyListeners();
  }

  bool _isRawPhoneNumber(String s) {
    final trimmed = s.trim();
    if (trimmed.isEmpty ||
        trimmed.toLowerCase() == 'null' ||
        trimmed.toLowerCase() == 'unknown') {
      return true;
    }
    final lower = trimmed.toLowerCase();
    // Tolak JID/LID/technical identifier WhatsApp/Telegram agar tidak dianggap nama kontak
    if (lower.contains('@lid') ||
        lower.contains('@s.whatsapp.net') ||
        lower.contains('@c.us') ||
        lower.contains('@g.us') ||
        lower.contains('@broadcast') ||
        trimmed.startsWith('{') ||
        trimmed.startsWith('[')) {
      return true;
    }
    return RegExp(r'^\+?[0-9\s\-()]+$').hasMatch(trimmed);
  }

  bool _hasActiveLocalContactEdit(ChatModel chat) {
    final editTs =
        _localContactEditTimestamps[chat.id] ??
        (chat.ctRealId.isNotEmpty
            ? _localContactEditTimestamps[chat.ctRealId]
            : null) ??
        (chat.contactId.isNotEmpty
            ? _localContactEditTimestamps[chat.contactId]
            : null) ??
        (chat.link.isNotEmpty
            ? _localContactEditTimestamps[chat.link]
            : null) ??
        (chat.extId.isNotEmpty
            ? _localContactEditTimestamps[chat.extId]
            : null);
    return editTs != null && DateTime.now().difference(editTs).inSeconds < 20;
  }

  bool _isValidEntityId(String? id) {
    if (id == null) return false;
    final clean = id.trim();
    return clean.isNotEmpty && clean != '0' && clean.toLowerCase() != 'null';
  }

  bool _isSameContactIdentifiers({
    required ChatModel candidate,
    String roomId = '',
    String ctRealId = '',
    String contactId = '',
    String link = '',
    String extId = '',
  }) {
    if (roomId.isNotEmpty && candidate.id == roomId) return true;
    final cleanRoomId = roomId.contains('_') ? roomId.split('_').last : roomId;
    final cleanCandId = candidate.id.contains('_')
        ? candidate.id.split('_').last
        : candidate.id;
    if (cleanRoomId.isNotEmpty && cleanRoomId == cleanCandId) return true;
    if (candidate.isGroup) return false;
    if (_isValidEntityId(ctRealId) && candidate.ctRealId == ctRealId)
      return true;
    if (_isValidEntityId(contactId) && candidate.contactId == contactId) {
      return true;
    }
    if (_isValidEntityId(link) && candidate.link == link) return true;
    if (extId.isNotEmpty && candidate.extId == extId) return true;

    final cleanExt = extId.replaceAll(RegExp(r'[^0-9]'), '');
    final candCleanExt = candidate.extId.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanExt.isNotEmpty && cleanExt == candCleanExt) return true;

    final cleanLink = link.replaceAll(RegExp(r'[^0-9]'), '');
    final candCleanLink = candidate.link.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanLink.isNotEmpty && cleanLink == candCleanLink) return true;

    return false;
  }

  void _syncInMemoryDirectoryContactName({
    required String newName,
    String ctRealId = '',
    String contactId = '',
    String link = '',
    String extId = '',
  }) {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || trimmed == 'null') return;

    final cleanExt = extId.replaceAll(RegExp(r'[^0-9]'), '');
    final cleanLink = link.replaceAll(RegExp(r'[^0-9]'), '');

    final contacts = _cachedContactsResponse?.data;
    if (contacts != null) {
      for (final contact in contacts) {
        final cId = contact['Id']?.toString() ?? '';
        bool matched =
            _isValidEntityId(cId) &&
            ((_isValidEntityId(ctRealId) && cId == ctRealId) ||
                (_isValidEntityId(contactId) && cId == contactId));

        if (!matched) {
          final leadLinks = contact['LeadLinks'] ?? contact['Links'];
          if (leadLinks is List) {
            for (final lItem in leadLinks) {
              if (lItem is Map) {
                final lId = lItem['Id']?.toString() ?? '';
                if (_isValidEntityId(lId) &&
                    ((_isValidEntityId(contactId) && lId == contactId) ||
                        (_isValidEntityId(link) && lId == link))) {
                  matched = true;
                  break;
                }
                final lExt =
                    (lItem['IdExt'] ?? lItem['ExtId'] ?? lItem['Link'])
                        ?.toString()
                        .replaceAll(RegExp(r'[^0-9]'), '') ??
                    '';
                if (lExt.length >= 8 &&
                    (lExt == cleanExt || lExt == cleanLink)) {
                  matched = true;
                  break;
                }
              }
            }
          }
        }

        if (!matched && (cleanExt.length >= 8 || cleanLink.length >= 8)) {
          final cPhone =
              (contact['Phone'] ??
                      contact['Hp'] ??
                      contact['Mobile'] ??
                      contact['Telp'] ??
                      '')
                  .toString()
                  .replaceAll(RegExp(r'[^0-9]'), '');
          if (cPhone.length >= 8 &&
              (cPhone == cleanExt || cPhone == cleanLink)) {
            matched = true;
          }
        }

        if (matched) {
          contact['Name'] = trimmed;
          if (contact.containsKey('Nm')) {
            contact['Nm'] = trimmed;
          }
        }
      }
    }

    void updateLinkList(List<Map<String, dynamic>>? list) {
      if (list == null) return;
      for (final item in list) {
        final lId = item['Id']?.toString() ?? '';
        if (_isValidEntityId(lId) &&
            ((_isValidEntityId(contactId) && lId == contactId) ||
                (_isValidEntityId(link) && lId == link))) {
          item['Name'] = trimmed;
          if (item.containsKey('DisplayName')) item['DisplayName'] = trimmed;
          if (item.containsKey('Nm')) item['Nm'] = trimmed;
          if (item.containsKey('Title')) item['Title'] = trimmed;
        }
      }
    }

    updateLinkList(_cachedLinks);
    updateLinkList(_cachedLinksResponse?.data);
  }

  String? _resolveContactDirectoryName(ChatModel chat) {
    final contacts = _cachedContactsResponse?.data;
    if (contacts == null || contacts.isEmpty) return null;

    final cleanChatExt = chat.extId.replaceAll(RegExp(r'[^0-9]'), '');
    final cleanChatLink = chat.link.replaceAll(RegExp(r'[^0-9]'), '');

    // 1. Cocokkan berdasarkan ctRealId (ID utama pada tabel Contact)
    if (_isValidEntityId(chat.ctRealId)) {
      for (final contact in contacts) {
        final cId = contact['Id']?.toString() ?? '';
        if (cId.isNotEmpty && cId == chat.ctRealId) {
          final cName =
              (contact['Name'] ?? contact['Nm'])?.toString().trim() ?? '';
          if (cName.isNotEmpty &&
              cName != 'null' &&
              !_isRawPhoneNumber(cName)) {
            return cName;
          }
        }
      }
    }

    // 2. Cocokkan berdasarkan LeadLinks (Id == contactId/link atau IdExt == extId/link) atau nomor telepon
    for (final contact in contacts) {
      final cName = (contact['Name'] ?? contact['Nm'])?.toString().trim() ?? '';
      if (cName.isEmpty || cName == 'null' || _isRawPhoneNumber(cName)) {
        continue;
      }

      final leadLinks = contact['LeadLinks'] ?? contact['Links'];
      if (leadLinks is List) {
        for (final lItem in leadLinks) {
          if (lItem is Map) {
            final lId = lItem['Id']?.toString() ?? '';
            if (_isValidEntityId(lId) &&
                (lId == chat.contactId || lId == chat.link)) {
              return cName;
            }
            final lExt =
                (lItem['IdExt'] ?? lItem['ExtId'] ?? lItem['Link'])
                    ?.toString()
                    .replaceAll(RegExp(r'[^0-9]'), '') ??
                '';
            if (lExt.length >= 8 &&
                (lExt == cleanChatExt || lExt == cleanChatLink)) {
              return cName;
            }
          }
        }
      }

      final cPhone =
          (contact['Phone'] ??
                  contact['Hp'] ??
                  contact['Mobile'] ??
                  contact['Telp'] ??
                  '')
              .toString()
              .replaceAll(RegExp(r'[^0-9]'), '');
      if (cPhone.length >= 8 &&
          (cPhone == cleanChatExt || cPhone == cleanChatLink)) {
        return cName;
      }
    }
    return null;
  }

  String? _resolveLinkDirectoryName(ChatModel chat) {
    if (_cachedLinks == null || _cachedLinks!.isEmpty) return null;
    for (final link in _cachedLinks!) {
      final lId = link['Id']?.toString() ?? '';
      if (_isValidEntityId(lId) &&
          (lId == chat.contactId || lId == chat.link)) {
        final lName =
            (link['Name'] ?? link['DisplayName'] ?? link['Nm'] ?? link['Title'])
                ?.toString()
                .trim() ??
            '';
        if (lName.isNotEmpty && lName != 'null' && !_isRawPhoneNumber(lName)) {
          return lName;
        }
      }
    }
    return null;
  }

  /// Mencari nama kontak terbaru langsung dari cache direktori Kontak (Nobox/Contact) & Links (Chatlinkcontacts)
  String? _resolveDirectoryContactName(ChatModel chat, {String? knownOld}) {
    if (chat.isGroup) return null;

    final contactDirName = _resolveContactDirectoryName(chat);
    final linkDirName = _resolveLinkDirectoryName(chat);

    if (knownOld != null &&
        knownOld.isNotEmpty &&
        linkDirName != null &&
        linkDirName != knownOld &&
        (contactDirName == null || contactDirName == knownOld)) {
      return linkDirName;
    }

    return contactDirName ?? linkDirName;
  }

  void _updateSavedContactNamesForChat(ChatModel chat, String newName) {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || trimmed == 'null' || _isRawPhoneNumber(trimmed))
      return;
    bool changed = false;

    void setKey(String k) {
      if (k.isNotEmpty && k != '0' && k != 'null') {
        if (_savedContactNames[k] != trimmed) {
          _savedContactNames[k] = trimmed;
          changed = true;
        }
      }
    }

    setKey(chat.id);
    final suffixId = chat.id.contains('_') ? chat.id.split('_').last : '';
    if (suffixId.isNotEmpty) setKey(suffixId);
    setKey(chat.link);
    setKey(chat.extId);
    setKey(chat.contactId);
    setKey(chat.ctRealId);

    final cleanExt = chat.extId.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanExt.isNotEmpty) setKey(cleanExt);
    final cleanLink = chat.link.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanLink.isNotEmpty) setKey(cleanLink);
    final cleanId = chat.id.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanId.isNotEmpty) setKey(cleanId);

    if (changed) {
      _saveSavedContactNames();
    }
  }

  bool get _isDirectoryFresh =>
      _lastDirectorySyncSuccessAt != null &&
      DateTime.now().difference(_lastDirectorySyncSuccessAt!).inSeconds <= 15;

  /// Resolusi nama kontak paling akurat yang menyinkronkan perubahan dari menu Kontak/Link (server)
  /// dan tetap menjaga edit lokal (optimistic update) serta melindungi dari fallback nomor telepon mentah.
  String resolveEffectiveContactName(
    ChatModel chat, {
    String? incomingServerName,
  }) {
    if (chat.isGroup) {
      return (incomingServerName != null &&
              incomingServerName.trim().isNotEmpty)
          ? incomingServerName.trim()
          : chat.sender;
    }

    final savedName = _getRawSavedContactName(chat)?.trim();

    // 1. Prioritaskan SELALU nama yang sudah disimpan oleh pengguna/kontak di aplikasi
    if (savedName != null &&
        savedName.isNotEmpty &&
        savedName != 'null' &&
        !_isRawPhoneNumber(savedName)) {
      return savedName;
    }

    final knownOld = !_isRawPhoneNumber(chat.sender)
        ? chat.sender.trim()
        : null;

    final contactDirName = _resolveContactDirectoryName(chat)?.trim();
    final linkDirName = _resolveLinkDirectoryName(chat)?.trim();
    final dirName = _resolveDirectoryContactName(
      chat,
      knownOld: knownOld,
    )?.trim();
    final srvName = (incomingServerName ?? chat.sender).trim();

    final hasValidDir =
        dirName != null &&
        dirName.isNotEmpty &&
        dirName != 'null' &&
        !_isRawPhoneNumber(dirName);
    final hasValidSrv =
        srvName.isNotEmpty &&
        srvName != 'null' &&
        srvName != 'Unknown' &&
        !_isRawPhoneNumber(srvName);

    String? chosen;
    if (knownOld != null && knownOld.isNotEmpty) {
      // Aturan Tegas: Jika room sudah memiliki nama valid sebelumnya (knownOld),
      // JANGAN menimpanya dengan pushName/srvName saat ada pesan baru atau refresh.
      // Hanya izinkan pembaruan jika berasal dari Contact directory resmi (CtReal/LeadRow) yang baru disegarkan.
      if (contactDirName != null &&
          contactDirName.isNotEmpty &&
          contactDirName != 'null' &&
          !_isRawPhoneNumber(contactDirName) &&
          _isDirectoryFresh) {
        chosen = contactDirName;
      } else {
        chosen = knownOld;
      }
    } else if (hasValidDir && hasValidSrv) {
      if (dirName == srvName) {
        chosen = dirName;
      } else if (!_isDirectoryFresh) {
        chosen = srvName;
      } else if (linkDirName != null &&
          linkDirName == srvName &&
          contactDirName == null) {
        chosen = srvName;
      } else {
        chosen = dirName;
      }
    } else if (hasValidSrv && !_isDirectoryFresh) {
      chosen = srvName;
    } else if (hasValidDir) {
      chosen = dirName;
    } else if (hasValidSrv) {
      chosen = srvName;
    }

    if (chosen != null) {
      _updateSavedContactNamesForChat(chat, chosen);
      return chosen;
    }

    // 4. Fallback ke dirName atau srvName jika belum ada nama yang disimpan
    if (dirName != null && dirName.isNotEmpty && dirName != 'null') {
      return dirName;
    }
    return srvName.isNotEmpty ? srvName : chat.sender;
  }

  /// Sinkronkan semua chat di memori dengan direktori Kontak terbaru
  void _applyDirectoryContactNamesToChats() {
    if (_chats.isEmpty && _allMasterChats.isEmpty) return;
    bool changed = false;

    for (int i = 0; i < _chats.length; i++) {
      final chat = _chats[i];
      if (chat.isGroup) continue;

      final existingSaved = _getRawSavedContactName(chat)?.trim();
      if (existingSaved != null &&
          existingSaved.isNotEmpty &&
          existingSaved != 'null' &&
          !_isRawPhoneNumber(existingSaved)) {
        // Jangan timpa nama kontak yang sudah disimpan user
        if (chat.sender != existingSaved) {
          _chats[i] = chat.copyWith(sender: existingSaved);
          changed = true;
        }
        continue;
      }

      final knownOld = !_isRawPhoneNumber(chat.sender)
          ? chat.sender.trim()
          : null;
      final dirName = _resolveDirectoryContactName(
        chat,
        knownOld: knownOld,
      )?.trim();
      if (dirName != null &&
          dirName.isNotEmpty &&
          dirName != 'null' &&
          !_isRawPhoneNumber(dirName)) {
        if (chat.sender != dirName) {
          _chats[i] = chat.copyWith(sender: dirName);
          changed = true;
        }
        _updateSavedContactNamesForChat(chat, dirName);
        changed = true;
      }
    }

    for (int i = 0; i < _allMasterChats.length; i++) {
      final chat = _allMasterChats[i];
      if (chat.isGroup) continue;

      final existingSaved = _getRawSavedContactName(chat)?.trim();
      if (existingSaved != null &&
          existingSaved.isNotEmpty &&
          existingSaved != 'null' &&
          !_isRawPhoneNumber(existingSaved)) {
        if (chat.sender != existingSaved) {
          _allMasterChats[i] = chat.copyWith(sender: existingSaved);
          changed = true;
        }
        continue;
      }

      final knownOld = !_isRawPhoneNumber(chat.sender)
          ? chat.sender.trim()
          : null;
      final dirName = _resolveDirectoryContactName(
        chat,
        knownOld: knownOld,
      )?.trim();
      if (dirName != null &&
          dirName.isNotEmpty &&
          dirName != 'null' &&
          !_isRawPhoneNumber(dirName)) {
        if (chat.sender != dirName) {
          _allMasterChats[i] = chat.copyWith(sender: dirName);
          changed = true;
        }
      }
    }

    if (changed && !_isDisposed) {
      notifyListeners();
    }
  }

  /// Sinkronisasi nama kontak yang diperoleh dari DetailRoom / Server ke memori & cache lokal
  void syncContactNameFromServer(
    ChatModel chat,
    String newName, {
    bool syncRoomOnServer = false,
  }) {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || trimmed == 'null' || _isRawPhoneNumber(trimmed)) {
      return;
    }

    final existingSaved = _getRawSavedContactName(chat)?.trim();
    if (existingSaved != null &&
        existingSaved.isNotEmpty &&
        existingSaved != 'null' &&
        !_isRawPhoneNumber(existingSaved)) {
      // Jika user sudah menyimpan nama kontak ini, SELALU pertahankan nama tersimpan!
      return;
    }

    _updateSavedContactNamesForChat(chat, trimmed);
    _syncInMemoryDirectoryContactName(
      newName: trimmed,
      ctRealId: chat.ctRealId,
      contactId: chat.contactId,
      link: chat.link,
      extId: chat.extId,
    );

    bool anyUpdated = false;
    for (int i = 0; i < _chats.length; i++) {
      final c = _chats[i];
      if (_isSameContactIdentifiers(
            candidate: c,
            roomId: chat.id,
            ctRealId: chat.ctRealId,
            contactId: chat.contactId,
            link: chat.link,
            extId: chat.extId,
          ) &&
          c.sender != trimmed) {
        _chats[i] = c.copyWith(sender: trimmed);
        anyUpdated = true;
      }
    }

    for (int i = 0; i < _allMasterChats.length; i++) {
      final c = _allMasterChats[i];
      if (_isSameContactIdentifiers(
            candidate: c,
            roomId: chat.id,
            ctRealId: chat.ctRealId,
            contactId: chat.contactId,
            link: chat.link,
            extId: chat.extId,
          ) &&
          c.sender != trimmed) {
        _allMasterChats[i] = c.copyWith(sender: trimmed);
        anyUpdated = true;
      }
    }

    if (syncRoomOnServer) {
      _chatService.syncChatroomContactName(chat.id, trimmed);
    }

    if (anyUpdated && !_isDisposed) {
      notifyListeners();
    }
  }

  String? _getRawSavedContactName(ChatModel chat) {
    if (_savedContactNames.containsKey(chat.id)) {
      return _savedContactNames[chat.id];
    }
    final suffixId = chat.id.contains('_') ? chat.id.split('_').last : '';
    if (suffixId.isNotEmpty && _savedContactNames.containsKey(suffixId)) {
      return _savedContactNames[suffixId];
    }
    if (chat.link.isNotEmpty && _savedContactNames.containsKey(chat.link)) {
      return _savedContactNames[chat.link];
    }
    if (chat.extId.isNotEmpty && _savedContactNames.containsKey(chat.extId)) {
      return _savedContactNames[chat.extId];
    }
    if (chat.contactId.isNotEmpty &&
        _savedContactNames.containsKey(chat.contactId)) {
      return _savedContactNames[chat.contactId];
    }
    if (chat.ctRealId.isNotEmpty &&
        _savedContactNames.containsKey(chat.ctRealId)) {
      return _savedContactNames[chat.ctRealId];
    }

    final cleanExt = chat.extId.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanExt.isNotEmpty && _savedContactNames.containsKey(cleanExt)) {
      return _savedContactNames[cleanExt];
    }
    final normExt = _normalizePhoneDigits(chat.extId);
    if (normExt.length >= 8 && _savedContactNames.containsKey(normExt)) {
      return _savedContactNames[normExt];
    }
    final cleanLink = chat.link.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanLink.isNotEmpty && _savedContactNames.containsKey(cleanLink)) {
      return _savedContactNames[cleanLink];
    }
    final cleanId = chat.id.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanId.isNotEmpty && _savedContactNames.containsKey(cleanId)) {
      return _savedContactNames[cleanId];
    }
    return null;
  }

  /// Menyelesaikan nama kontak yang paling akurat untuk notifikasi pesan masuk
  /// berdasarkan data SignalR (`TerimaSubSpv`), dengan memprioritaskan nama
  /// kontak yang sudah disimpan di aplikasi / direktori kontak.
  String? resolveNotificationContactName(Map<String, dynamic> roomData) {
    final roomId = roomData['Id']?.toString().trim() ?? '';
    String? pickClean(dynamic raw) {
      final s = raw?.toString().trim();
      if (s == null || s.isEmpty || s == 'null') return null;
      return s;
    }

    final rawExplicitRealName = pickClean(roomData['CtRealNm']);
    final rawName = pickClean(roomData['Name']);
    final rawCtNm = pickClean(roomData['CtNm']);
    final rawLinkNm = pickClean(roomData['LinkNm']);
    final rawGrp = pickClean(roomData['Grp']);
    final rawCt = pickClean(roomData['Ct']);

    final candidates = <String?>[
      rawExplicitRealName,
      rawName,
      rawCtNm,
      rawLinkNm,
      rawGrp,
      rawCt,
    ];
    String? candidateIncoming;
    for (final c in candidates) {
      if (c != null && !_isRawPhoneNumber(c)) {
        candidateIncoming = c;
        break;
      }
    }
    candidateIncoming ??= candidates.firstWhere(
      (c) => c != null,
      orElse: () => null,
    );

    ChatModel? findMatch(List<ChatModel> list) {
      if (roomId.isNotEmpty) {
        final exactIdx = list.indexWhere((c) => c.id == roomId);
        if (exactIdx >= 0) return list[exactIdx];

        final strippedIncoming = roomId.replaceAll(RegExp(r'^[0-9]+_'), '');
        if (strippedIncoming.isNotEmpty) {
          final strippedIdx = list.indexWhere(
            (c) =>
                c.id.replaceAll(RegExp(r'^[0-9]+_'), '') == strippedIncoming,
          );
          if (strippedIdx >= 0) return list[strippedIdx];
        }
      }

      final ctRealId = pickClean(roomData['CtRealId']);
      final ctId = pickClean(roomData['CtId']);
      final extId = pickClean(roomData['ExtId']) ?? rawCt;
      final normExt = extId != null ? _normalizePhoneDigits(extId) : '';

      for (final c in list) {
        if (ctRealId != null && c.ctRealId == ctRealId) return c;
        if (ctId != null && c.contactId == ctId) return c;
        if (extId != null && (c.extId == extId || c.link == extId)) return c;
        if (normExt.length >= 8 &&
            (_normalizePhoneDigits(c.extId) == normExt ||
                _normalizePhoneDigits(c.link) == normExt)) {
          return c;
        }
      }
      return null;
    }

    final existing = findMatch(_chats) ?? findMatch(_allMasterChats);
    if (existing != null) {
      if (existing.isGroup) {
        final sender = existing.sender.trim();
        if (sender.isNotEmpty && sender != 'null') return sender;
        return rawGrp ?? candidateIncoming;
      }
      final resolved = resolveEffectiveContactName(
        existing,
        incomingServerName: candidateIncoming,
      ).trim();
      if (resolved.isNotEmpty && resolved != 'null') return resolved;
    }

    final tempChat = ChatModel(
      id: roomId,
      sender: candidateIncoming ?? '',
      lastMessage: '',
      time: '',
      contactId: pickClean(roomData['CtId']) ?? '',
      ctRealId: pickClean(roomData['CtRealId']) ?? '',
      extId: pickClean(roomData['ExtId']) ?? rawCt ?? '',
      link: pickClean(roomData['LinkId']) ?? '',
      isGroup: rawGrp != null,
    );
    final resolved = resolveEffectiveContactName(
      tempChat,
      incomingServerName: candidateIncoming,
    ).trim();
    if (resolved.isNotEmpty && resolved != 'null') return resolved;
    return candidateIncoming;
  }

  /// Mengambil nama kontak yang tersimpan berdasarkan RoomId, Phone (ExtId), ContactId, CtRealId, atau Link.
  /// Menjamin nama kontak yang telah disimpan oleh pengguna SELALU diprioritaskan.
  String? getSavedContactName(ChatModel chat) {
    final rawSaved = _getRawSavedContactName(chat)?.trim();
    if (rawSaved != null &&
        rawSaved.isNotEmpty &&
        rawSaved != 'null' &&
        !_isRawPhoneNumber(rawSaved)) {
      return rawSaved;
    }

    String liveSender = chat.sender.trim();
    for (final c in _chats) {
      if (c.id == chat.id) {
        liveSender = c.sender.trim();
        break;
      }
    }
    if (liveSender == chat.sender.trim()) {
      for (final c in _allMasterChats) {
        if (c.id == chat.id) {
          liveSender = c.sender.trim();
          break;
        }
      }
    }

    if (liveSender.isNotEmpty &&
        liveSender != 'null' &&
        liveSender != 'Unknown' &&
        !_isRawPhoneNumber(liveSender)) {
      return liveSender;
    }

    final dirName = _resolveDirectoryContactName(
      chat,
      knownOld: rawSaved,
    )?.trim();
    if (dirName != null &&
        dirName.isNotEmpty &&
        dirName != 'null' &&
        !_isRawPhoneNumber(dirName)) {
      return dirName;
    }

    return null;
  }

  /// Ambil nama agent yang disimpan secara lokal (optimistic update).
  String? getSavedAgentName(String roomId) {
    return _savedAgentNames[roomId];
  }

  /// Cek apakah agent dengan nama/ID ini sudah ditugaskan ke obrolan terkait
  bool isAgentAlreadyAssigned(
    String contactId,
    String agentName, {
    String? agentId,
    String? displayName,
    String? email,
  }) {
    final searchNames = {
      agentName.toLowerCase().trim(),
      if (displayName != null && displayName.isNotEmpty)
        displayName.toLowerCase().trim(),
    }..removeWhere((e) => e.isEmpty);

    if (searchNames.isEmpty && (agentId == null || agentId.isEmpty))
      return false;

    // 1. Cek dari persistent saved agent name di provider
    final saved = _savedAgentNames[contactId]?.toLowerCase().trim();
    if (saved != null && saved.isNotEmpty) {
      if (searchNames.contains(saved)) return true;
    }

    // 2. Cek dari daftar obrolan aktif (_chats & _allMasterChats)
    final allChatsToCheck = {..._chats, ..._allMasterChats};
    for (final chat in allChatsToCheck) {
      if (chat.id == contactId && chat.agentName.isNotEmpty) {
        final currentName = chat.agentName.toLowerCase().trim();
        if (searchNames.contains(currentName)) return true;
      }
    }

    // 3. Cek dari cache DetailRoom jika ada (RoomAgents list dari server)
    if (_detailRoomCache.containsKey(contactId)) {
      final roomData = _detailRoomCache[contactId];
      if (roomData != null && roomData['RoomAgents'] is List) {
        for (final item in (roomData['RoomAgents'] as List)) {
          if (item is Map) {
            final uId = item['UserId']?.toString() ?? item['Id']?.toString();
            final dName = item['DisplayName']?.toString().toLowerCase().trim();
            final uName = item['Name']?.toString().toLowerCase().trim();
            final uEmail = item['UserEmail']?.toString().toLowerCase().trim();

            if (agentId != null && agentId.isNotEmpty && uId == agentId)
              return true;
            if (dName != null && searchNames.contains(dName)) return true;
            if (uName != null && searchNames.contains(uName)) return true;
            if (email != null &&
                email.isNotEmpty &&
                uEmail == email.toLowerCase().trim())
              return true;
          }
        }
      }
    }

    return false;
  }

  bool _isTemporaryAvatarUrl(String? url) {
    if (url == null || url.isEmpty) return false;
    final lower = url.toLowerCase();
    return lower.contains('/temporary/') || lower.startsWith('temporary/');
  }

  String _normalizeAvatarUrl(String raw) {
    return AuthenticatedAvatar.formatAvatarUrl(raw);
  }

  void _syncInMemoryDirectoryContactPhoto({
    required String photoUrl,
    String ctRealId = '',
    String contactId = '',
    String link = '',
    String extId = '',
  }) {
    final contacts = _cachedContactsResponse?.data;
    if (contacts == null || photoUrl.isEmpty) return;
    final cleanExt = extId.replaceAll(RegExp(r'[^0-9]'), '');
    final cleanLink = link.replaceAll(RegExp(r'[^0-9]'), '');
    for (final contact in contacts) {
      final cId = contact['Id']?.toString() ?? '';
      bool matched =
          _isValidEntityId(cId) &&
          ((_isValidEntityId(ctRealId) && cId == ctRealId) ||
              (_isValidEntityId(contactId) && cId == contactId));
      if (!matched && (cleanExt.length >= 8 || cleanLink.length >= 8)) {
        final cPhone =
            (contact['Phone'] ??
                    contact['Hp'] ??
                    contact['Mobile'] ??
                    contact['Telp'] ??
                    '')
                .toString()
                .replaceAll(RegExp(r'[^0-9]'), '');
        if (cPhone.length >= 8 && (cPhone == cleanExt || cPhone == cleanLink)) {
          matched = true;
        }
      }
      if (matched) {
        contact['Photo'] = photoUrl;
        if (contact.containsKey('Img')) contact['Img'] = photoUrl;
      }
    }
  }

  /// Ambil URL avatar terbaru yang di-cache berdasarkan roomId atau ID lainnya.
  String? getCachedAvatarUrl(String roomId) {
    if (!_isValidEntityId(roomId)) return null;
    final direct = _cachedAvatarUrls[roomId];
    if (direct != null && direct.isNotEmpty) return direct;
    final numId = roomId.contains('_') ? roomId.split('_').last : roomId;
    if (_isValidEntityId(numId) && _cachedAvatarUrls.containsKey(numId)) {
      return _cachedAvatarUrls[numId];
    }
    final clean = roomId.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.length >= 4 && _cachedAvatarUrls.containsKey(clean)) {
      return _cachedAvatarUrls[clean];
    }
    final norm = _normalizePhoneDigits(roomId);
    if (norm.length >= 8 && _cachedAvatarUrls.containsKey(norm)) {
      return _cachedAvatarUrls[norm];
    }
    return null;
  }

  /// Simpan avatar dari data direktori (grup, kontak, link) ke _cachedAvatarUrls
  /// agar foto profil tampil di daftar chat tanpa perlu membuka detail percakapan.
  /// Dipanggil setiap kali refreshFirstPage berhasil memuat data direktori baru.
  void _batchCacheAvatarsFromDirectory() {
    // 1. Simpan avatar grup
    final groups = _cachedGroupsResponse?.data;
    if (groups != null) {
      for (final grp in groups) {
        final gId =
            (grp['Id'] ?? grp['id'] ?? grp['GroupId'] ?? grp['GrpId'])
                ?.toString() ??
            '';
        final gNm =
            (grp['Name'] ?? grp['DisplayName'] ?? grp['Title'] ?? grp['Nm'])
                ?.toString()
                ?.toLowerCase()
                ?.trim() ??
            '';
        final raw =
            (grp['GrpImg'] ??
                    grp['Photo'] ??
                    grp['GroupImg'] ??
                    grp['GroupPhoto'] ??
                    grp['Img'] ??
                    grp['AvatarUrl'] ??
                    grp['Avatar'] ??
                    grp['Picture'])
                ?.toString();
        final formatted = _normalizeAvatarUrl(raw ?? '');
        if (formatted.isNotEmpty) {
          if (gId.isNotEmpty) _cachedAvatarUrls[gId] = formatted;
          if (gNm.isNotEmpty && !_isRawPhoneNumber(gNm)) {
            _cachedAvatarUrls['name_$gNm'] = formatted;
          }
        }
      }
    }

    // 2. Simpan avatar kontak
    final contacts = _cachedContactsResponse?.data;
    if (contacts != null) {
      for (final contact in contacts) {
        final cId = (contact['Id'] ?? contact['id'])?.toString() ?? '';
        final cNm =
            (contact['Name'] ?? contact['Nm'] ?? contact['FullName'])
                ?.toString()
                ?.toLowerCase()
                ?.trim() ??
            '';
        final cPhone =
            (contact['Phone'] ??
                    contact['Hp'] ??
                    contact['Mobile'] ??
                    contact['Telp'] ??
                    '')
                .toString()
                .replaceAll(RegExp(r'[^0-9]'), '');
        final raw =
            (contact['Photo'] ??
                    contact['photo'] ??
                    contact['CtImg'] ??
                    contact['Img'] ??
                    contact['AvatarUrl'] ??
                    contact['Picture'])
                ?.toString();
        final formatted = _normalizeAvatarUrl(raw ?? '');
        if (formatted.isNotEmpty) {
          if (cId.isNotEmpty) _cachedAvatarUrls[cId] = formatted;
          if (cNm.isNotEmpty && !_isRawPhoneNumber(cNm)) {
            _cachedAvatarUrls['name_$cNm'] = formatted;
          }
          if (cPhone.length >= 8) {
            _cachedAvatarUrls[cPhone] = formatted;
            final normCPhone = _normalizePhoneDigits(cPhone);
            if (normCPhone.length >= 8) _cachedAvatarUrls[normCPhone] = formatted;
          }
        }
      }
    }

    // 3. Simpan avatar link
    final links = _cachedLinks;
    if (links != null) {
      for (final l in links) {
        final lId = (l['Id'] ?? l['id'])?.toString() ?? '';
        final lExt = (l['ExtId'] ?? l['IdExt'])?.toString()?.trim() ?? '';
        final lNm =
            (l['Name'] ?? l['Title'] ?? l['DisplayName'] ?? l['Nm'])
                ?.toString()
                ?.toLowerCase()
                ?.trim() ??
            '';
        final raw =
            (l['Photo'] ??
                    l['photo'] ??
                    l['LinkImg'] ??
                    l['CtImg'] ??
                    l['Img'] ??
                    l['AvatarUrl'] ??
                    l['Picture'])
                ?.toString();
        final formatted = _normalizeAvatarUrl(raw ?? '');
        if (formatted.isNotEmpty) {
          if (lId.isNotEmpty) _cachedAvatarUrls[lId] = formatted;
          if (lExt.isNotEmpty) {
            _cachedAvatarUrls[lExt] = formatted;
            final cleanExt = lExt.replaceAll(RegExp(r'[^0-9]'), '');
            if (cleanExt.length >= 6) _cachedAvatarUrls[cleanExt] = formatted;
            final normExt = _normalizePhoneDigits(lExt);
            if (normExt.length >= 8) _cachedAvatarUrls[normExt] = formatted;
          }
          if (lNm.isNotEmpty && !_isRawPhoneNumber(lNm)) {
            _cachedAvatarUrls['name_$lNm'] = formatted;
          }
        }
      }
    }

    // 4. Terapkan avatar yang sudah di-cache ke _chats dan _allMasterChats
    bool hasAnyUpdated = false;
    for (int i = 0; i < _chats.length; i++) {
      final chat = _chats[i];
      if (chat.avatarUrl != null && chat.avatarUrl!.isNotEmpty) continue;
      final resolved = getSavedAvatarUrl(chat);
      if (resolved != null && resolved.isNotEmpty) {
        _chats[i] = chat.copyWith(avatarUrl: resolved);
        hasAnyUpdated = true;
      }
    }
    for (int i = 0; i < _allMasterChats.length; i++) {
      final chat = _allMasterChats[i];
      if (chat.avatarUrl != null && chat.avatarUrl!.isNotEmpty) continue;
      final resolved = getSavedAvatarUrl(chat);
      if (resolved != null && resolved.isNotEmpty) {
        _allMasterChats[i] = chat.copyWith(avatarUrl: resolved);
        hasAnyUpdated = true;
      }
    }
    if (hasAnyUpdated) {
      SharedPreferences.getInstance().then((prefs) {
        prefs.setString(_cachedAvatarUrlsKey, jsonEncode(_cachedAvatarUrls));
      });
      notifyListeners();
    }
  }

  /// Tarik data detail room di latar belakang khusus untuk obrolan di daftar chat
  /// yang belum memiliki foto profil sama sekali agar avatar otomatis muncul seketika.
  void _prefetchMissingAvatars() {
    final missingChats = _chats
        .where((c) {
          if (c.id.isEmpty || c.id == '0' || _isTempTimestampId(c.id)) {
            return false;
          }
          if (_pendingAvatarPrefetches.contains(c.id)) return false;
          final av = getSavedAvatarUrl(c) ?? c.avatarUrl;
          return av == null || av.trim().isEmpty;
        })
        .take(60)
        .toList();

    if (missingChats.isEmpty) return;

    unawaited(() async {
      const batchSize = 6;
      for (int i = 0; i < missingChats.length; i += batchSize) {
        if (_isDisposed) break;
        final batch = missingChats.skip(i).take(batchSize).toList();
        await Future.wait(
          batch.map((chat) async {
            _pendingAvatarPrefetches.add(chat.id);
            try {
              final detail = await getDetailRoom(chat.id, forceRefresh: false);
              if (detail != null) {
                final av = getSavedAvatarUrl(chat);
                if (av != null && av.isNotEmpty) {
                  final idx = _chats.indexWhere((c) => c.id == chat.id);
                  if (idx != -1 &&
                      (_chats[idx].avatarUrl == null ||
                          _chats[idx].avatarUrl!.isEmpty)) {
                    _chats[idx] = _chats[idx].copyWith(avatarUrl: av);
                    if (!_isDisposed) notifyListeners();
                  }
                }
              }
            } catch (_) {
            } finally {
              _pendingAvatarPrefetches.remove(chat.id);
            }
          }),
        );
      }
    }());
  }

  /// Ambil URL avatar terbaru yang di-cache secara multi-key dari ChatModel
  String? getSavedAvatarUrl(ChatModel chat) {
    String? cached;
    if (chat.id.isNotEmpty) {
      cached = getCachedAvatarUrl(chat.id);
      if (cached == null || cached.isEmpty) {
        final numId = chat.id.contains('_') ? chat.id.split('_').last : chat.id;
        if (_isValidEntityId(numId)) {
          cached = getCachedAvatarUrl(numId);
        }
      }
    }
    if ((cached == null || cached.isEmpty) &&
        chat.isGroupChat &&
        chat.groupId.isNotEmpty) {
      cached = getCachedAvatarUrl(chat.groupId);
    }
    if ((cached == null || cached.isEmpty) && chat.effectiveIdExt.isNotEmpty) {
      cached = getCachedAvatarUrl(chat.effectiveIdExt);
    }
    if ((cached == null || cached.isEmpty) && chat.extId.isNotEmpty) {
      cached = getCachedAvatarUrl(chat.extId);
    }
    if ((cached == null || cached.isEmpty) &&
        _isValidEntityId(chat.contactId)) {
      cached = getCachedAvatarUrl(chat.contactId);
    }
    if ((cached == null || cached.isEmpty) && _isValidEntityId(chat.ctRealId)) {
      cached = getCachedAvatarUrl(chat.ctRealId);
    }
    if ((cached == null || cached.isEmpty) && _isValidEntityId(chat.link)) {
      cached = getCachedAvatarUrl(chat.link);
    }
    if ((cached == null || cached.isEmpty) && chat.sender.isNotEmpty) {
      final cleanSender = chat.sender.toLowerCase().trim();
      if (!_isRawPhoneNumber(cleanSender)) {
        cached = getCachedAvatarUrl('name_$cleanSender');
      }
    }
    if ((cached == null || cached.isEmpty) && chat.groupName.isNotEmpty) {
      final cleanGrp = chat.groupName.toLowerCase().trim();
      if (!_isRawPhoneNumber(cleanGrp)) {
        cached = getCachedAvatarUrl('name_$cleanGrp');
      }
    }

    final modelUrl =
        (chat.avatarUrl != null &&
            chat.avatarUrl!.isNotEmpty &&
            chat.avatarUrl!.trim().toLowerCase() != 'null')
        ? chat.avatarUrl!.trim()
        : null;

    if (cached != null && cached.isNotEmpty) {
      // Jika cache masih menunjuk file /temporary/ yang sudah usang dan server sudah memberi URL permanen
      // (dan bukan dalam jeda proteksi edit lokal), prioritaskan URL permanen dari server.
      if (!isAvatarRecentlyEdited(chat) &&
          _isTemporaryAvatarUrl(cached) &&
          modelUrl != null &&
          !_isTemporaryAvatarUrl(modelUrl)) {
        return modelUrl;
      }
      return cached;
    }

    if (modelUrl != null && modelUrl.isNotEmpty) {
      return modelUrl;
    }

    // MULTI-SOURCE FALLBACK (jika belum tercatat di cache dan modelUrl kosong):
    // 1. Jika grup, periksa cache grup
    if (chat.isGroupChat) {
      final groups = _cachedGroupsResponse?.data;
      if (groups != null && groups.isNotEmpty) {
        final cleanSender = chat.sender.toLowerCase().trim();
        final cleanGrp = chat.groupName.toLowerCase().trim();
        for (final grp in groups) {
          final gId = (grp['Id'] ?? grp['id'] ?? grp['GroupId'] ?? grp['GrpId'])
              ?.toString();
          final gNm =
              (grp['Name'] ?? grp['DisplayName'] ?? grp['Title'] ?? grp['Nm'])
                  ?.toString()
                  ?.toLowerCase()
                  ?.trim();
          final bool match =
              (gId != null &&
                  gId.isNotEmpty &&
                  (gId == chat.groupId || gId == chat.id)) ||
              (gNm != null &&
                  gNm.isNotEmpty &&
                  cleanGrp.isNotEmpty &&
                  gNm == cleanGrp) ||
              (gNm != null &&
                  gNm.isNotEmpty &&
                  cleanSender.isNotEmpty &&
                  !_isRawPhoneNumber(cleanSender) &&
                  gNm == cleanSender);
          if (match) {
            final raw =
                (grp['GrpImg'] ??
                        grp['Photo'] ??
                        grp['GroupImg'] ??
                        grp['GroupPhoto'] ??
                        grp['Img'] ??
                        grp['AvatarUrl'] ??
                        grp['Picture'])
                    ?.toString();
            final formatted = _normalizeAvatarUrl(raw ?? '');
            if (formatted.isNotEmpty) {
              if (chat.id.isNotEmpty) _cachedAvatarUrls[chat.id] = formatted;
              if (chat.groupId.isNotEmpty)
                _cachedAvatarUrls[chat.groupId] = formatted;
              if (cleanSender.isNotEmpty && !_isRawPhoneNumber(cleanSender))
                _cachedAvatarUrls['name_$cleanSender'] = formatted;
              return formatted;
            }
          }
        }
      }
    }

    // 2. Periksa cache kontak (_cachedContactsResponse)
    final contacts = _cachedContactsResponse?.data;
    if (contacts != null && contacts.isNotEmpty) {
      final cleanExt = _normalizePhoneDigits(chat.effectiveIdExt);
      final cleanCtReal = _normalizePhoneDigits(chat.ctRealId);
      final cleanLink = _normalizePhoneDigits(chat.link);
      final cleanSender = chat.sender.toLowerCase().trim();
      for (final contact in contacts) {
        final String cId = (contact['Id'] ?? contact['id'])?.toString() ?? '';
        bool matched =
            _isValidEntityId(cId) &&
            ((_isValidEntityId(chat.ctRealId) && cId == chat.ctRealId) ||
                (_isValidEntityId(chat.contactId) && cId == chat.contactId));
        if (!matched &&
            (cleanExt.length >= 8 ||
                cleanCtReal.length >= 8 ||
                cleanLink.length >= 8)) {
          final cPhone = _normalizePhoneDigits(
            (contact['Phone'] ??
                    contact['Hp'] ??
                    contact['Mobile'] ??
                    contact['Telp'] ??
                    '')
                .toString(),
          );
          if (cPhone.length >= 8 &&
              (cPhone == cleanExt ||
                  cPhone == cleanCtReal ||
                  cPhone == cleanLink)) {
            matched = true;
          }
        }
        if (!matched &&
            cleanSender.isNotEmpty &&
            !_isRawPhoneNumber(cleanSender)) {
          final cName =
              (contact['Name'] ?? contact['Nm'] ?? contact['FullName'])
                  ?.toString()
                  .toLowerCase()
                  .trim();
          if (cName != null && cName == cleanSender) {
            matched = true;
          }
        }
        if (matched) {
          final raw =
              (contact['Photo'] ??
                      contact['photo'] ??
                      contact['CtImg'] ??
                      contact['Img'] ??
                      contact['AvatarUrl'] ??
                      contact['Picture'])
                  ?.toString();
          final formatted = _normalizeAvatarUrl(raw ?? '');
          if (formatted.isNotEmpty) {
            if (chat.id.isNotEmpty) _cachedAvatarUrls[chat.id] = formatted;
            if (_isValidEntityId(chat.contactId))
              _cachedAvatarUrls[chat.contactId] = formatted;
            if (_isValidEntityId(chat.ctRealId))
              _cachedAvatarUrls[chat.ctRealId] = formatted;
            if (cleanSender.isNotEmpty && !_isRawPhoneNumber(cleanSender))
              _cachedAvatarUrls['name_$cleanSender'] = formatted;
            return formatted;
          }
        }
      }
    }

    // 3. Periksa cache link (_cachedLinks)
    if (_cachedLinks != null && _cachedLinks!.isNotEmpty) {
      final cleanSender = chat.sender.toLowerCase().trim();
      final cleanGrp = chat.groupName.toLowerCase().trim();
      for (final l in _cachedLinks!) {
        final String lId = (l['Id'] ?? l['id'])?.toString() ?? '';
        final lExt = (l['ExtId'] ?? l['IdExt'])?.toString()?.trim();
        final lNm =
            (l['Name'] ?? l['Title'] ?? l['DisplayName'] ?? l['Nm'])
                ?.toString()
                ?.toLowerCase()
                ?.trim() ??
            '';
        final bool matched =
            (_isValidEntityId(lId) &&
                (lId == chat.contactId || lId == chat.link)) ||
            (lExt != null &&
                lExt.isNotEmpty &&
                (lExt == chat.extId ||
                    lExt == chat.effectiveIdExt ||
                    lExt == chat.ctRealId ||
                    lExt == chat.groupId ||
                    lExt == chat.id)) ||
            (lNm.isNotEmpty &&
                cleanSender.isNotEmpty &&
                !_isRawPhoneNumber(cleanSender) &&
                lNm == cleanSender) ||
            (lNm.isNotEmpty && cleanGrp.isNotEmpty && lNm == cleanGrp);
        if (matched) {
          final raw =
              (l['Photo'] ??
                      l['photo'] ??
                      l['LinkImg'] ??
                      l['CtImg'] ??
                      l['Img'] ??
                      l['AvatarUrl'] ??
                      l['Picture'])
                  ?.toString();
          final formatted = _normalizeAvatarUrl(raw ?? '');
          if (formatted.isNotEmpty) {
            if (chat.id.isNotEmpty) _cachedAvatarUrls[chat.id] = formatted;
            if (cleanSender.isNotEmpty && !_isRawPhoneNumber(cleanSender))
              _cachedAvatarUrls['name_$cleanSender'] = formatted;
            return formatted;
          }
        }
      }
    }

    // 4. Periksa cache DetailRoom jika ada
    if (_detailRoomCache.containsKey(chat.id)) {
      final rawDetail = _detailRoomCache[chat.id];
      if (rawDetail != null) {
        final d = rawDetail['Data'] is Map
            ? rawDetail['Data'] as Map
            : rawDetail;
        final contactReal = d['ContactReal'] is Map
            ? d['ContactReal'] as Map
            : const {};
        final contactLink = d['Contact'] is Map
            ? d['Contact'] as Map
            : const {};
        final rMap = d['Room'] is Map ? d['Room'] as Map : const {};
        final candidates = [
          contactReal['Photo']?.toString(),
          contactReal['photo']?.toString(),
          contactReal['CtImg']?.toString(),
          contactReal['Img']?.toString(),
          contactReal['AvatarUrl']?.toString(),
          contactReal['Picture']?.toString(),
          contactReal['UserImage']?.toString(),
          rMap['CtImg']?.toString(),
          rMap['Photo']?.toString(),
          rMap['photo']?.toString(),
          rMap['LinkImg']?.toString(),
          rMap['GrpImg']?.toString(),
          rMap['GroupImg']?.toString(),
          rMap['GroupPhoto']?.toString(),
          contactLink['Photo']?.toString(),
          contactLink['photo']?.toString(),
          contactLink['CtImg']?.toString(),
          contactLink['LinkImg']?.toString(),
          contactLink['AvatarUrl']?.toString(),
          contactLink['Img']?.toString(),
          d['Photo']?.toString(),
          d['photo']?.toString(),
          d['CtImg']?.toString(),
          d['GrpImg']?.toString(),
          d['GroupImg']?.toString(),
          d['AvatarUrl']?.toString(),
        ];
        for (final cand in candidates) {
          final formatted = _normalizeAvatarUrl(cand ?? '');
          if (formatted.isNotEmpty) {
            _cachedAvatarUrls[chat.id] = formatted;
            return formatted;
          }
        }
      }
    }

    return null;
  }

  /// Cek apakah foto avatar baru saja diedit oleh pengguna (< 300 detik / 5 menit)
  bool isAvatarRecentlyEdited(dynamic chatOrId) {
    DateTime? ts;
    if (chatOrId is ChatModel) {
      ts =
          _localAvatarEditTimestamps[chatOrId.id] ??
          (chatOrId.extId.isNotEmpty
              ? _localAvatarEditTimestamps[chatOrId.extId]
              : null) ??
          (_isValidEntityId(chatOrId.contactId)
              ? _localAvatarEditTimestamps[chatOrId.contactId]
              : null) ??
          (_isValidEntityId(chatOrId.ctRealId)
              ? _localAvatarEditTimestamps[chatOrId.ctRealId]
              : null) ??
          (_isValidEntityId(chatOrId.link)
              ? _localAvatarEditTimestamps[chatOrId.link]
              : null);
      if (ts == null) {
        final numId = chatOrId.id.contains('_')
            ? chatOrId.id.split('_').last
            : chatOrId.id;
        if (_isValidEntityId(numId)) ts = _localAvatarEditTimestamps[numId];
      }
      if (ts == null) {
        final cleanId = chatOrId.id.replaceAll(RegExp(r'[^0-9]'), '');
        if (cleanId.length >= 4) ts = _localAvatarEditTimestamps[cleanId];
      }
    } else if (chatOrId is String) {
      ts = _localAvatarEditTimestamps[chatOrId];
      if (ts == null) {
        final numId = chatOrId.contains('_')
            ? chatOrId.split('_').last
            : chatOrId;
        if (_isValidEntityId(numId)) ts = _localAvatarEditTimestamps[numId];
      }
      if (ts == null) {
        final clean = chatOrId.replaceAll(RegExp(r'[^0-9]'), '');
        if (clean.length >= 4) ts = _localAvatarEditTimestamps[clean];
      }
    }
    if (ts == null) return false;
    return DateTime.now().difference(ts).inHours < 24;
  }

  /// Simpan URL avatar valid dari daftar chat server ke cache persisten
  /// secara batch agar foto profil tidak hilang saat API/SignalR mengirim field kosong.
  void _persistServerAvatars(List<ChatModel> chats) {
    if (chats.isEmpty) return;
    bool changed = false;

    for (final chat in chats) {
      final rawUrl = chat.avatarUrl?.trim();
      if (rawUrl == null || rawUrl.isEmpty || rawUrl.toLowerCase() == 'null') {
        continue;
      }
      final normalized = _normalizeAvatarUrl(rawUrl);
      if (normalized.isEmpty || _isTemporaryAvatarUrl(normalized)) continue;
      if (isAvatarRecentlyEdited(chat)) continue;

      void setIfMissingOrTemp(String key) {
        final k = key.trim();
        if (k.isEmpty || k == '0' || k == 'null') return;
        final existing = _cachedAvatarUrls[k];
        if (existing == null ||
            existing.isEmpty ||
            _isTemporaryAvatarUrl(existing)) {
          if (existing != normalized) {
            _cachedAvatarUrls[k] = normalized;
            changed = true;
          }
        }
      }

      if (chat.id.isNotEmpty) {
        setIfMissingOrTemp(chat.id);
        final numId = chat.id.contains('_') ? chat.id.split('_').last : chat.id;
        if (_isValidEntityId(numId)) setIfMissingOrTemp(numId);
      }
      if (chat.isGroupChat && chat.groupId.isNotEmpty) {
        setIfMissingOrTemp(chat.groupId);
      }
      if (chat.effectiveIdExt.isNotEmpty) {
        setIfMissingOrTemp(chat.effectiveIdExt);
      }
      if (chat.extId.isNotEmpty) {
        setIfMissingOrTemp(chat.extId);
      }
      if (_isValidEntityId(chat.contactId)) {
        setIfMissingOrTemp(chat.contactId);
      }
      if (_isValidEntityId(chat.ctRealId)) {
        setIfMissingOrTemp(chat.ctRealId);
      }
      if (_isValidEntityId(chat.link)) {
        setIfMissingOrTemp(chat.link);
      }
      final cleanSender = chat.sender.toLowerCase().trim();
      if (cleanSender.isNotEmpty && !_isRawPhoneNumber(cleanSender)) {
        setIfMissingOrTemp('name_$cleanSender');
      }
    }

    if (changed) {
      unawaited(() async {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            _cachedAvatarUrlsKey,
            jsonEncode(_cachedAvatarUrls),
          );
        } catch (e) {
          debugPrint('ChatProvider: ⚠️ Failed to persist server avatars: $e');
        }
      }());
    }
  }

  /// Simpan URL avatar terbaru ke cache (dipanggil dari edit_contact_page, contact_info_page, DetailRoom, atau SignalR).
  Future<void> saveCachedAvatarUrl(
    dynamic chatOrRoomId,
    String avatarUrl, {
    bool isUserEdit = false,
    bool forcePromotePermanent = false,
  }) async {
    String resolvedUrl = _normalizeAvatarUrl(avatarUrl);
    if (resolvedUrl.isEmpty) return;

    ChatModel? targetChat;
    String roomId = '';

    if (chatOrRoomId is ChatModel) {
      targetChat = chatOrRoomId;
      roomId = chatOrRoomId.id;
    } else if (chatOrRoomId is String) {
      roomId = chatOrRoomId;
    }

    final cleanUrlBeforeBust = resolvedUrl.split('?').first;
    final numId = roomId.contains('_') ? roomId.split('_').last : roomId;
    final cleanDigits = roomId.replaceAll(RegExp(r'[^0-9]'), '');

    // Cari targetChat di _chats dan _allMasterChats jika belum ada
    if (targetChat == null && roomId.isNotEmpty) {
      for (final c in _chats) {
        final cNum = c.id.contains('_') ? c.id.split('_').last : c.id;
        if (c.id == roomId ||
            c.extId == roomId ||
            (_isValidEntityId(c.contactId) && c.contactId == roomId) ||
            (_isValidEntityId(c.ctRealId) && c.ctRealId == roomId) ||
            (_isValidEntityId(c.link) && c.link == roomId) ||
            (_isValidEntityId(numId) && (c.id == numId || cNum == numId))) {
          targetChat = c;
          break;
        }
      }
    }
    if (targetChat == null && roomId.isNotEmpty) {
      for (final c in _allMasterChats) {
        final cNum = c.id.contains('_') ? c.id.split('_').last : c.id;
        if (c.id == roomId ||
            c.extId == roomId ||
            (_isValidEntityId(c.contactId) && c.contactId == roomId) ||
            (_isValidEntityId(c.ctRealId) && c.ctRealId == roomId) ||
            (_isValidEntityId(c.link) && c.link == roomId) ||
            (_isValidEntityId(numId) && (c.id == numId || cNum == numId))) {
          targetChat = c;
          break;
        }
      }
    }

    final String? previousUrl =
        getCachedAvatarUrl(roomId) ??
        (targetChat != null ? getSavedAvatarUrl(targetChat) : null);
    final String? previousCleanUrl = previousUrl?.split('?').first;
    final bool previousWasTemporary = _isTemporaryAvatarUrl(previousUrl);
    final bool newIsTemporary = _isTemporaryAvatarUrl(resolvedUrl);

    // Jika dipanggil dari server (bukan user edit), lindungi edit lokal terbaru —
    // KECUALI jika ini promosi URL permanen untuk menggantikan path /temporary/ pasca-upload.
    if (!isUserEdit && !forcePromotePermanent) {
      final isUpgradingTempToPermanent =
          previousWasTemporary && !newIsTemporary;
      if (!isUpgradingTempToPermanent &&
          (isAvatarRecentlyEdited(roomId) ||
              (_isValidEntityId(numId) && isAvatarRecentlyEdited(numId)) ||
              (targetChat != null && isAvatarRecentlyEdited(targetChat)))) {
        debugPrint(
          'ChatProvider: 🛡️ Protected recently edited avatar for $roomId against stale server data',
        );
        return;
      }
    }

    // Cache-buster versioning:
    // - Selalu tambahkan versi baru saat user mengedit atau mempromosikan URL permanen baru.
    // - Juga evict cache jika URL server berubah atau file menggunakan path/nama yang sama.
    final bool urlPathChanged =
        previousCleanUrl == null || previousCleanUrl != cleanUrlBeforeBust;
    if (isUserEdit || forcePromotePermanent) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      resolvedUrl = '$cleanUrlBeforeBust?v=$ts';
      await AuthenticatedAvatar.evictCache(previousUrl);
      await AuthenticatedAvatar.evictCache(cleanUrlBeforeBust);
      await AuthenticatedAvatar.evictCache(resolvedUrl);
    } else if (urlPathChanged && previousUrl != null) {
      await AuthenticatedAvatar.evictCache(previousUrl);
    } else if (previousUrl != null && previousUrl.contains('?v=')) {
      // Pertahankan cache-buster yang sudah aktif untuk path yang sama agar tidak revert ke versi lama
      resolvedUrl = previousUrl;
    }

    final nowEdit = DateTime.now();
    if (isUserEdit) {
      if (_isValidEntityId(roomId))
        _localAvatarEditTimestamps[roomId] = nowEdit;
      if (_isValidEntityId(numId)) _localAvatarEditTimestamps[numId] = nowEdit;
      if (cleanDigits.length >= 4) {
        _localAvatarEditTimestamps[cleanDigits] = nowEdit;
      }
      if (targetChat != null) {
        if (_isValidEntityId(targetChat.id)) {
          _localAvatarEditTimestamps[targetChat.id] = nowEdit;
        }
        final tNum = targetChat.id.contains('_')
            ? targetChat.id.split('_').last
            : targetChat.id;
        if (_isValidEntityId(tNum)) _localAvatarEditTimestamps[tNum] = nowEdit;
        if (targetChat.extId.isNotEmpty) {
          _localAvatarEditTimestamps[targetChat.extId] = nowEdit;
        }
        if (_isValidEntityId(targetChat.contactId)) {
          _localAvatarEditTimestamps[targetChat.contactId] = nowEdit;
        }
        if (_isValidEntityId(targetChat.ctRealId)) {
          _localAvatarEditTimestamps[targetChat.ctRealId] = nowEdit;
        }
        if (_isValidEntityId(targetChat.link)) {
          _localAvatarEditTimestamps[targetChat.link] = nowEdit;
        }
      }
    }

    // Simpan ke semua key yang valid (abaikan key kosong/'0'/'null')
    void setAvatarKey(String key) {
      if (key.startsWith('name_') && key.length > 5) {
        _cachedAvatarUrls[key] = resolvedUrl;
      } else if (_isValidEntityId(key)) {
        _cachedAvatarUrls[key] = resolvedUrl;
      }
    }

    setAvatarKey(roomId);
    setAvatarKey(numId);
    if (cleanDigits.length >= 4) setAvatarKey(cleanDigits);

    if (targetChat != null) {
      setAvatarKey(targetChat.id);
      final tNum = targetChat.id.contains('_')
          ? targetChat.id.split('_').last
          : targetChat.id;
      setAvatarKey(tNum);
      if (targetChat.extId.isNotEmpty) setAvatarKey(targetChat.extId);
      if (targetChat.idExt.isNotEmpty) setAvatarKey(targetChat.idExt);
      if (targetChat.effectiveIdExt.isNotEmpty)
        setAvatarKey(targetChat.effectiveIdExt);
      if (targetChat.groupId.isNotEmpty) setAvatarKey(targetChat.groupId);
      setAvatarKey(targetChat.contactId);
      setAvatarKey(targetChat.ctRealId);
      setAvatarKey(targetChat.link);
      final cleanExt = targetChat.extId.replaceAll(RegExp(r'[^0-9]'), '');
      if (cleanExt.length >= 7) setAvatarKey(cleanExt);
      final cleanLink = targetChat.link.replaceAll(RegExp(r'[^0-9]'), '');
      if (cleanLink.length >= 7) setAvatarKey(cleanLink);
      final cleanSender = targetChat.sender.toLowerCase().trim();
      if (cleanSender.isNotEmpty && !_isRawPhoneNumber(cleanSender)) {
        setAvatarKey('name_$cleanSender');
      }
      final cleanGrp = targetChat.groupName.toLowerCase().trim();
      if (cleanGrp.isNotEmpty && !_isRawPhoneNumber(cleanGrp)) {
        setAvatarKey('name_$cleanGrp');
      }
    }

    _syncInMemoryDirectoryContactPhoto(
      photoUrl: resolvedUrl,
      ctRealId: targetChat?.ctRealId ?? '',
      contactId: targetChat?.contactId ?? '',
      link: targetChat?.link ?? '',
      extId: targetChat?.extId ?? '',
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cachedAvatarUrlsKey, jsonEncode(_cachedAvatarUrls));

    // Update memori master chats & list chats seketika agar seluruh tampilan langsung sinkron
    final matchRoomId = targetChat?.id ?? roomId;
    final matchCtRealId = targetChat?.ctRealId ?? '';
    final matchContactId = targetChat?.contactId ?? '';
    final matchLink = targetChat?.link ?? '';
    final matchExtId = targetChat?.extId ?? '';

    for (int i = 0; i < _allMasterChats.length; i++) {
      final c = _allMasterChats[i];
      final cNum = c.id.contains('_') ? c.id.split('_').last : c.id;
      if (c.id == roomId ||
          c.id == matchRoomId ||
          cNum == numId ||
          (roomId.isNotEmpty && c.extId == roomId) ||
          _isSameContactIdentifiers(
            candidate: c,
            roomId: matchRoomId,
            ctRealId: matchCtRealId,
            contactId: matchContactId,
            link: matchLink,
            extId: matchExtId,
          )) {
        _allMasterChats[i] = _allMasterChats[i].copyWith(
          avatarUrl: resolvedUrl,
        );
      }
    }
    for (int i = 0; i < _chats.length; i++) {
      final c = _chats[i];
      final cNum = c.id.contains('_') ? c.id.split('_').last : c.id;
      if (c.id == roomId ||
          c.id == matchRoomId ||
          cNum == numId ||
          (roomId.isNotEmpty && c.extId == roomId) ||
          _isSameContactIdentifiers(
            candidate: c,
            roomId: matchRoomId,
            ctRealId: matchCtRealId,
            contactId: matchContactId,
            link: matchLink,
            extId: matchExtId,
          )) {
        _chats[i] = _chats[i].copyWith(avatarUrl: resolvedUrl);
      }
    }
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  // ── Getter Terkomputasi ──

  int get unassignedCount =>
      _chats.where((c) => !c.isArchived && c.status == 'Unassigned').length;
  int get assignedCount =>
      _chats.where((c) => !c.isArchived && c.status == 'Assigned').length;
  int get resolvedCount =>
      _chats.where((c) => !c.isArchived && c.status == 'Resolved').length;
  int get totalUnreadCount =>
      (_allMasterChats.isNotEmpty ? _allMasterChats : _chats)
          .where((c) => !c.isArchived)
          .fold(0, (sum, c) => sum + c.unreadCount);

  // Unread per tab
  int get unassignedUnread =>
      (_allMasterChats.isNotEmpty ? _allMasterChats : _chats)
          .where((c) => !c.isArchived && c.status == 'Unassigned')
          .fold(0, (sum, c) => sum + c.unreadCount);
  int get assignedUnread =>
      (_allMasterChats.isNotEmpty ? _allMasterChats : _chats)
          .where((c) => !c.isArchived && c.status == 'Assigned')
          .fold(0, (sum, c) => sum + c.unreadCount);
  int get resolvedUnread =>
      (_allMasterChats.isNotEmpty ? _allMasterChats : _chats)
          .where((c) => !c.isArchived && c.status == 'Resolved')
          .fold(0, (sum, c) => sum + c.unreadCount);

  // ── Starred Messages ──

  List<Map<String, dynamic>> get starredMessages =>
      List.unmodifiable(_starredMessages);
  bool isStarred(String messageId) => _starredMessageIds.contains(messageId);

  // FITUR 12: Menyimpan pesan-pesan tertentu yang dianggap penting oleh user.
  // [ACTION: STAR_MESSAGE_TOGGLE] - Menyimpan/hapus pesan penting ke SharedPreferences
  void toggleStar(
    String messageId, {
    String? content,
    String? sender,
    String? time,
  }) {
    if (_starredMessageIds.contains(messageId)) {
      _starredMessageIds.remove(messageId);
      _starredMessages.removeWhere((m) => m['id'] == messageId);
    } else {
      _starredMessageIds.add(messageId);
      _starredMessages.add({
        'id': messageId,
        'content': content ?? '',
        'sender': sender ?? '',
        'time': time ?? '',
        'starredAt': DateTime.now().toIso8601String(),
      });
    }
    _saveStarredState();
    notifyListeners();
  }

  // Getter untuk semua chat tanpa filter (berguna untuk lookup langsung by ID)
  List<ChatModel> get allChats => _chats;

  // Local overrides untuk lastMessage agar tidak tertimpa data usang dari server
  Map<String, ChatModel> _localOverrides = {};
  Map<String, String> _overrideTimestamps =
      {}; // Waktu kapan override dibuat (UTC)

  Future<void> _loadLocalOverrides() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final overridesJson = prefs.getString(_localOverridesKey);
      if (overridesJson != null) {
        final decoded = jsonDecode(overridesJson) as Map<String, dynamic>;
        _localOverrides.clear();
        for (final entry in decoded.entries) {
          if (RegExp(r'^1[6-9]\d{11}$').hasMatch(entry.key.trim())) {
            continue;
          }
          final val = entry.value as Map<String, dynamic>;
          String lastMsgStr = val['lastMessage']?.toString() ?? '';
          if (lastMsgStr.contains('[-{=||=}-]')) {
            lastMsgStr = '📍 Location';
          }
          final lowerMsg = lastMsgStr.toLowerCase();
          final isBogusSystemMsg =
              lastMsgStr == 'Site.Inbox.DeletedMessage' ||
              lowerMsg.contains('site.inbox.') ||
              lowerMsg.contains('percakapan di-assign') ||
              lowerMsg.contains('percakapan diselesaikan') ||
              lowerMsg.contains('bot diaktifkan') ||
              lowerMsg.contains('pemberitahuan sistem');
          if (isBogusSystemMsg) {
            debugPrint(
              'ChatProvider: 🧹 Ignoring bogus system message override in SharedPreferences for room ${entry.key}',
            );
            continue;
          }
          _localOverrides[entry.key] = ChatModel(
            id: entry.key,
            sender: val['sender']?.toString() ?? '',
            contactId: val['contactId']?.toString() ?? '',
            ctRealId: val['ctRealId']?.toString() ?? '',
            accountId: val['accountId']?.toString() ?? '',
            chId: val['chId']?.toString() ?? '',
            channelName: val['channelName']?.toString() ?? '',
            channelType: val['channelType']?.toString() ?? '',
            link: val['link']?.toString() ?? '',
            isGroup: val['isGroup'] == true,
            isBlocked: val['isBlocked'] == true,
            status: val['status']?.toString() ?? 'Unassigned',
            lastMessage: lastMsgStr,
            lastMessageType: val['lastMessageType']?.toString(),
            time: val['time']?.toString() ?? '',
            isLastMessageFromMe: val['isLastMessageFromMe'] == true,
            needReply: val['isLastMessageFromMe'] == true
                ? false
                : (val['needReply'] == true),
            unreadCount: val['isLastMessageFromMe'] == true
                ? 0
                : (val['unreadCount'] is int ? val['unreadCount'] : 0),
            avatarUrl: val['avatarUrl']?.toString(),
            groupId: val['groupId']?.toString() ?? '',
            groupName: val['groupName']?.toString() ?? '',
          );
        }
      }

      final timestampsJson = prefs.getString('override_timestamps');
      if (timestampsJson != null) {
        final Map<String, dynamic> decodedTs = jsonDecode(timestampsJson);
        _overrideTimestamps = decodedTs.map(
          (key, value) => MapEntry(key, value.toString()),
        );
      }

      final delTsJson = prefs.getString('deletion_timestamps');
      if (delTsJson != null) {
        final Map<String, dynamic> decodedDelTs = jsonDecode(delTsJson);
        _deletionTimestamps = decodedDelTs.map(
          (key, value) => MapEntry(key, value.toString()),
        );
        _roomsWithDeletions.addAll(_deletionTimestamps.keys);
      }
    } catch (e) {
      debugPrint('ChatProvider: Error loading local overrides: $e');
    }
  }

  Timer? _overrideDebounceTimer;

  Future<void> _saveLocalOverrides() async {
    _overrideDebounceTimer?.cancel();
    _overrideDebounceTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final Map<String, dynamic> data = _localOverrides.map(
          (k, v) => MapEntry(k, {
            'lastMessage': v.lastMessage,
            'lastMessageType': v.lastMessageType,
            'isLastMessageFromMe': v.isLastMessageFromMe,
            'needReply': v.needReply,
            'unreadCount': v.unreadCount,
            'time': v.time,
            'sender': v.sender,
            'contactId': v.contactId,
            'ctRealId': v.ctRealId,
            'accountId': v.accountId,
            'chId': v.chId,
            'channelName': v.channelName,
            'channelType': v.channelType,
            'link': v.link,
            'isGroup': v.isGroup,
            'groupId': v.groupId,
            'groupName': v.groupName,
            'isBlocked': v.isBlocked,
            'status': v.status,
            'avatarUrl': v.avatarUrl,
          }),
        );
        await prefs.setString(_localOverridesKey, jsonEncode(data));
        await prefs.setString(
          'override_timestamps',
          jsonEncode(_overrideTimestamps),
        );
        await prefs.setString(
          'deletion_timestamps',
          jsonEncode(_deletionTimestamps),
        );
      } catch (e) {
        debugPrint('ChatProvider: Failed to save local overrides: $e');
      }
    });
  }

  // [ACTION: FILTER_APPLY] - Getter ini mengeksekusi filter (lokal) pada daftar chat
  List<ChatModel> get chats {
    final Set<String> seenChatIds = {};
    var filtered = _chats.where((chat) {
      if (chat.id.isNotEmpty && !seenChatIds.add(chat.id)) {
        return false;
      }
      if (chat.isArchived || isRoomArchived(chat.id)) {
        return false;
      }
      final senderLower = chat.sender.toLowerCase().trim();
      if (senderLower == 'saved messages' || senderLower == 'pesan tersimpan') {
        return false;
      }
      return true;
    }).toList();

    // Apply Search (Hanya mencari berdasarkan Nama Kontak / Pengirim)
    if (_searchQuery.isNotEmpty) {
      filtered = filtered
          .where(
            (chat) =>
                chat.sender.toLowerCase().contains(_searchQuery.toLowerCase()),
          )
          .toList();
    }

    // Apply Filter by status
    switch (_activeFilter) {
      case 'Unassigned':
        filtered = filtered
            .where((chat) => chat.status == 'Unassigned')
            .toList();
        break;
      case 'Assigned':
        filtered = filtered.where((chat) => chat.status == 'Assigned').toList();
        break;
      case 'Resolved':
        filtered = filtered.where((chat) => chat.status == 'Resolved').toList();
        break;
    }

    // ══════════════════════════════════════════════════════════════════════
    // Advanced Filters — Arsitektur Dua Jalur
    // ══════════════════════════════════════════════════════════════════════
    // Jalur 1 (Server-Side): Account, Contact, Group, Campaign, Deal
    //   → Sudah difilter API via EqualityFilter. Tidak perlu filter lokal lagi.
    //
    // Jalur 2 (Client-Side): MuteAi, Channel, ChatType, ReadStatus,
    //                         Link, Funnel, Tag, HumanAgent
    //   → Filter lokal di sini menggunakan .where() + ID-to-name resolution.
    // ══════════════════════════════════════════════════════════════════════

    // MuteAi — client-side
    if (_filterMuteAi != null && _filterMuteAi != '--select--') {
      final isMuted = _filterMuteAi == 'Yes';
      filtered = filtered.where((c) => c.muteAiAgent == isMuted).toList();
    }

    // ReadStatus — client-side only (backend tidak support filter ini)
    if (_filterReadStatus != null && _filterReadStatus != '--select--') {
      final isRead =
          _filterReadStatus ==
          'Is Read'; // FIX: String dari UI adalah 'Is Read', bukan 'Read'
      filtered = filtered
          .where((c) => isRead ? c.unreadCount == 0 : c.unreadCount > 0)
          .toList();
    }

    // Channel — client-side (berdasarkan Code dari account list, misal: 'WhatsApp', 'Telegram')
    // _filterChannel berisi string seperti 'WhatsApp' yang dibandingkan dengan channelType
    // channelType sudah di-resolve dari ChId → Code di saat fetch data.
    if (_filterChannel != null && _filterChannel != '--select--') {
      filtered = filtered.where((c) {
        // Primary: bandingkan dengan channelType (sudah di-resolve dari account Code)
        if (c.channelType.isNotEmpty) {
          return c.channelType.toLowerCase().contains(
            _filterChannel!.toLowerCase(),
          );
        }
        // Fallback: bandingkan channelName (nama akun) jika channelType kosong
        return c.channelName.toLowerCase().contains(
          _filterChannel!.toLowerCase(),
        );
      }).toList();
    }

    // ChatType — client-side only (backend tidak support IsGrp filter via EqualityFilter)
    if (_filterChatType != null && _filterChatType != '--select--') {
      final isGroup = _filterChatType == 'Group';
      filtered = filtered.where((c) => c.isGroup == isGroup).toList();
    }

    // Contact — FIX: Jalur 1 server-side mengirim CtId ke EqualityFilter.
    // Namun ContactItem.id = Entity Id dari /Nobox/Contact/List yang sama dengan CtRealId chatroom.
    // Tambahkan client-side fallback: cocokkan c.ctRealId (Entity Id) dengan _filterContact.
    if (_filterContact != null && _filterContact!.isNotEmpty) {
      filtered = filtered
          .where(
            (c) =>
                c.ctRealId == _filterContact || c.contactId == _filterContact,
          )
          .toList();
    }

    // Group fallback
    if (_filterGroup != null && _filterGroup!.isNotEmpty) {
      filtered = filtered.where((c) => c.groupId == _filterGroup).toList();
    }

    // Campaign fallback
    if (_filterCampaign != null && _filterCampaign!.isNotEmpty) {
      filtered = filtered.where((c) => c.campaign == _filterCampaign).toList();
    }

    // Deal fallback
    if (_filterDeal != null && _filterDeal!.isNotEmpty) {
      filtered = filtered.where((c) => c.deal == _filterDeal).toList();
    }

    // Account fallback
    if (_filterAccountIds.isNotEmpty) {
      filtered = filtered
          .where((c) => _filterAccountIds.contains(c.accountId))
          .toList();
    }

    // ── Jalur 2: Filters berikut di-remove dari payload API ─────────────────

    // Link — CLIENT-SIDE ONLY
    // KONFIRMASI LOG: Chatlinkcontacts.Id = Chatroom.CtId
    // Contoh: Chatlinkcontacts {Id:814657018602245, Name:"Senikersku"}
    //         Chatroom: {CtId:814657018602245, Ct:"Senikersku"}
    // → filter: chat.contactId == _filterLink (membandingkan CtId)
    // EqualityFilter LinkTmp = HTTP 500 (tidak didukung server)
    if (_filterLink != null && _filterLink != '--select--') {
      filtered = filtered.where((c) => c.contactId == _filterLink!).toList();
      debugPrint(
        '[Link Filter] filterLink=$_filterLink, hasil=${filtered.length}',
      );
    }

    // Funnel — client-side only (mengirim FunnelId ke backend menyebabkan Error 500)
    // _filterFunnel menyimpan ID funnel → resolve ke nama untuk dibandingkan dengan chat.funnel
    if (_filterFunnel != null && _filterFunnel != '--select--') {
      final resolvedFunnelName = _resolveFunnelName(_filterFunnel!);
      if (resolvedFunnelName != null && resolvedFunnelName.isNotEmpty) {
        filtered = filtered
            .where(
              (c) => c.funnel.toLowerCase() == resolvedFunnelName.toLowerCase(),
            )
            .toList();
      } else {
        // Fallback: bandingkan ID langsung
        filtered = filtered
            .where(
              (c) =>
                  c.funnel.toLowerCase().contains(_filterFunnel!.toLowerCase()),
            )
            .toList();
      }
    }

    // Tag — client-side only (mengirim TagsIds ke backend menyebabkan Error 500)
    // _filterTags menyimpan ID tag → resolve ke nama untuk dibandingkan dengan chat.tags
    if (_filterTags != null && _filterTags != '--select--') {
      final resolvedTagName = _resolveTagName(_filterTags!);
      if (resolvedTagName != null && resolvedTagName.isNotEmpty) {
        filtered = filtered
            .where(
              (c) => c.tags.any(
                (t) => t.toLowerCase() == resolvedTagName.toLowerCase(),
              ),
            )
            .toList();
      } else {
        // Fallback: bandingkan ID langsung
        filtered = filtered
            .where(
              (c) => c.tags.any(
                (t) => t.toLowerCase() == _filterTags!.toLowerCase(),
              ),
            )
            .toList();
      }
    }

    // PENTING: sesama pinned chat kini diurutkan berdasarkan riwayat pin (statis di _pinnedIds)
    // agar tidak bergerak posisi ketika ada pesan baru masuk atau di-refresh.
    final pinnedInOrder = filtered.where((c) => c.isPinned).toList();

    // Pastikan semua pinned chat terdaftar di _pinnedIds agar urutannya konsisten dan stabil
    // KONSISTEN: Tambahkan pinned chat baru ke AWAL (beginning) seperti togglePin.
    // TIDAK menulis SharedPreferences di sini (side-effect disk I/O dihapus demi
    // menghindari lag saat getter dipanggil pada setiap frame build).
    for (final c in pinnedInOrder) {
      if (!_pinnedIds.contains(c.id)) {
        _pinnedIds = {c.id, ..._pinnedIds};
      }
    }

    final pinnedList = _pinnedIds.toList();
    pinnedInOrder.sort((a, b) {
      final indexA = pinnedList.indexOf(a.id);
      final indexB = pinnedList.indexOf(b.id);
      if (indexA != -1 && indexB != -1) {
        return indexA.compareTo(
          indexB,
        ); // Urutan pin pertama / atas tetap di atas
      } else if (indexA != -1) {
        return -1;
      } else if (indexB != -1) {
        return 1;
      } else {
        return 0; // Jangan pernah fallback ke _chats.indexWhere atau waktu pesan!
      }
    });

    final unpinned = filtered.where((c) => !c.isPinned).toList()
      ..sort((a, b) {
        final timeA = _parseTimeForSort(a.time);
        final timeB = _parseTimeForSort(b.time);
        return timeB.compareTo(timeA);
      });

    filtered = [...pinnedInOrder, ...unpinned];

    return filtered;
  }

  List<ChatModel> get archivedChats {
    final list = _chats
        .where((chat) => chat.isArchived || isRoomArchived(chat.id))
        .toList();

    list.sort((a, b) {
      final timeA =
          _archivedTimestamps[a.id] ??
          _archivedTimestamps[a.id.replaceAll(RegExp(r'[^0-9]'), '')] ??
          DateTime.tryParse(a.time) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final timeB =
          _archivedTimestamps[b.id] ??
          _archivedTimestamps[b.id.replaceAll(RegExp(r'[^0-9]'), '')] ??
          DateTime.tryParse(b.time) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return timeB.compareTo(timeA); // Terkini di paling atas (DESC)
    });

    return list;
  }

  void markAsRead(String chatId) {
    _localUnreadOverrides.remove(chatId);
    final index = _chats.indexWhere((chat) => chat.id == chatId);
    if (index != -1 && _chats[index].unreadCount > 0) {
      _readIds.add(_chats[index].id);
      _chats[index] = _chats[index].copyWith(unreadCount: 0);
      _saveReadState();
      notifyListeners();

      // Sinkronisasikan secara diam-diam ke server agar server tidak
      // terus-menerus membalas dengan UnreadCount > 0 saat hot restart!
      _chatService.markRoomAsRead(chatId);
    }
  }

  Future<void> togglePin(String chatId) async {
    final index = _chats.indexWhere((c) => c.id == chatId);
    if (index != -1) {
      final newPinned = !_chats[index].isPinned;

      // Optimistic visual update
      _chats[index] = _chats[index].copyWith(isPinned: newPinned);
      if (newPinned) {
        // Ketika user menyematkan chat baru, letakkan di urutan teratas pinned list
        _pinnedIds.remove(chatId);
        _pinnedIds = {chatId, ..._pinnedIds};
      } else {
        _pinnedIds.remove(chatId);
      }
      _savePinnedState();
      notifyListeners();

      // Send to server
      final response = await _chatService.togglePinRoom(chatId, newPinned);

      if (response.isError) {
        // Revert on error
        _chats[index] = _chats[index].copyWith(isPinned: !newPinned);
        if (!newPinned) {
          _pinnedIds.remove(chatId);
          _pinnedIds = {chatId, ..._pinnedIds};
        } else {
          _pinnedIds.remove(chatId);
        }
        _savePinnedState();
        notifyListeners();
      }
    }
  }

  Future<bool> toggleBlockContact(
    String roomId,
    String contactId,
    bool isBlocked,
  ) async {
    // Simpan status baru secara persisten agar selalu akurat saat refresh/restart
    _savedBlockStates[roomId] = isBlocked;
    _saveSavedBlockStates();

    final index = _chats.indexWhere((chat) => chat.id == roomId);
    if (index != -1) {
      final chat = _chats[index];
      // Optimistic update
      _chats[index] = chat.copyWith(isBlocked: isBlocked);
      notifyListeners();

      // Get chat status for SignalR (1=Unassigned, 2=Assigned, 3=Resolved)
      // Status can be in Indonesian or English
      int statusCode = 1; // default Unassigned
      final statusLower = chat.status.toLowerCase();
      if (statusLower.contains('assign') || statusLower.contains('tugas')) {
        statusCode = 2; // Assigned / Ditugaskan
      } else if (statusLower.contains('resolv') ||
          statusLower.contains('selesai')) {
        statusCode = 3; // Resolved / Selesai
      }

      // Use SignalR for fast block/unblock (real-time), fallback to REST API if fails
      bool success = false;
      try {
        debugPrint(
          'ChatProvider: 🚫 Block/Unblock via SignalR: room=$roomId, contact=$contactId, isBlocked=$isBlocked',
        );
        final signalR = SignalRService();
        success = await signalR.invokeBlockUnblock(
          roomId: roomId,
          status: statusCode,
          contactId: contactId,
          shouldBlock: isBlocked,
        );
      } catch (e) {
        debugPrint(
          'ChatProvider: ❌ SignalR block/unblock failed, falling back to REST API: $e',
        );
        success = false;
      }

      // Fallback to REST API if SignalR failed
      if (!success) {
        debugPrint(
          'ChatProvider: 🚫 Falling back to REST API for block/unblock',
        );
        final updateResponse = await _chatService.updateContactInfo(roomId, {
          'CtIsBlock': isBlocked ? 1 : 0,
          'IsBlock': isBlocked ? 1 : 0,
        });
        success = !updateResponse.isError;
      }

      if (!success) {
        // Revert on error
        _chats[index] = _chats[index].copyWith(isBlocked: !isBlocked);
        notifyListeners();
        return false;
      }
      return true;
    }
    return false;
  }

  /// Sends a message via SignalR 'KirimPesan' instead of the REST API.
  /// Used specifically for real-time channels like Telegram.
  Future<String?> sendMessageViaSignalR({
    required ChatModel chat,
    required String type, // "1" for text, "3" for media
    String? msg,
    String? fileJson,
    String? replyId,
    String? replyMsg,
    String? replyFrom,
    String? replyType,
    String? replyFiles,
  }) async {
    String resolvedAccountId = chat.accountId;

    // --- SMART TELEGRAM & FALLBACK ACCOUNT ID ---
    final chIdStr = chat.chId.toString().trim();
    final chTypeStr = chat.channelType.toLowerCase();
    final chNameStr = chat.channelName.toLowerCase();
    final isTelegram =
        chIdStr == '2' ||
        chTypeStr.contains('telegram') ||
        chTypeStr.contains('tg') ||
        chNameStr.contains('telegram') ||
        chNameStr.contains('tg');
    final isWa =
        chIdStr == '1' ||
        chIdStr == '1557' ||
        chIdStr == '1561' ||
        chTypeStr.contains('whatsapp') ||
        chTypeStr.contains('wa') ||
        chNameStr.contains('whatsapp') ||
        chNameStr.contains('wa');

    bool isAccConnected(Map<String, dynamic> acc) {
      final status = acc['Status']?.toString();
      final condition = acc['Condition']?.toString();
      final note = (acc['NoteCondition']?.toString() ?? '').toLowerCase();
      return (status == '1' || status == 'true') &&
          (condition == '1' || condition == 'true' || note.contains('connect'));
    }

    bool isCurrentAccActive = true;
    if (_cachedAccounts != null &&
        _cachedAccounts!.isNotEmpty &&
        resolvedAccountId.isNotEmpty) {
      final existing = _cachedAccounts!
          .where((a) => a['Id']?.toString() == resolvedAccountId)
          .firstOrNull;
      if (existing != null) {
        isCurrentAccActive = isAccConnected(existing);
      }
    }

    if (resolvedAccountId.isEmpty ||
        resolvedAccountId == '0' ||
        resolvedAccountId == 'null' ||
        !isCurrentAccActive) {
      if (_cachedAccounts == null || _cachedAccounts!.isEmpty) {
        try {
          await getAccountsResponse();
        } catch (_) {}
      }
      if (_cachedAccounts != null && _cachedAccounts!.isNotEmpty) {
        try {
          final activeAcc = _cachedAccounts!.where((acc) {
            final ch = acc['Channel']?.toString() ?? '';
            final code = (acc['Code']?.toString() ?? '').toLowerCase();
            final accName = (acc['Name']?.toString() ?? '').toLowerCase();
            final connected = isAccConnected(acc);
            if (!connected) return false;

            if (isTelegram) {
              return ch == '2' ||
                  ch == chIdStr ||
                  code.contains('telegram') ||
                  code.contains('tg') ||
                  accName.contains('telegram');
            }
            if (isWa) {
              return ch == '1' ||
                  ch == '1557' ||
                  ch == '1561' ||
                  ch == chIdStr ||
                  code.contains('whatsapp') ||
                  code.contains('wa') ||
                  accName.contains('wa') ||
                  accName.contains('whatsapp');
            }
            return false;
          }).firstOrNull;

          if (activeAcc != null && activeAcc['Id'] != null) {
            resolvedAccountId = activeAcc['Id'].toString();
            debugPrint(
              'Smart Fallback: Resolved AccId from active cached accounts -> $resolvedAccountId (${activeAcc['Name']})',
            );
          } else if (resolvedAccountId.isEmpty ||
              resolvedAccountId == '0' ||
              resolvedAccountId == 'null') {
            final anyConnected = _cachedAccounts!
                .where(isAccConnected)
                .firstOrNull;
            if (anyConnected != null && anyConnected['Id'] != null) {
              resolvedAccountId = anyConnected['Id'].toString();
            }
          }
        } catch (e) {
          debugPrint('Smart Fallback Failed: $e');
        }
      }
    }
    // --------------------------------

    final bool isGroupChat = chat.isGroupChat;

    String? resolvedGroupId;
    String? idLinkValue;

    if (isGroupChat) {
      // GROUP CHAT: IdGroup harus diisi, dan IdLink harus NULL agar backend NoBox tidak memvalidasi IdLink ke kontak individu
      if (chat.groupId.isNotEmpty &&
          chat.groupId != '0' &&
          chat.groupId != 'null') {
        resolvedGroupId = chat.groupId;
      } else if (isTelegram &&
          chat.ctRealId.isNotEmpty &&
          chat.ctRealId.startsWith('-')) {
        resolvedGroupId = chat.ctRealId;
      } else if (isTelegram &&
          chat.link.isNotEmpty &&
          chat.link.startsWith('-')) {
        resolvedGroupId = chat.link;
      } else if (chat.link.isNotEmpty &&
          chat.link != '0' &&
          chat.link != 'null' &&
          !chat.link.contains('@s.whatsapp.net')) {
        resolvedGroupId = chat.link;
      } else if (chat.contactId.isNotEmpty &&
          chat.contactId != '0' &&
          chat.contactId != 'null' &&
          !chat.contactId.contains('@s.whatsapp.net')) {
        resolvedGroupId = chat.contactId;
      } else {
        resolvedGroupId = chat.id
            .replaceAll(RegExp(r'^[0-9]+_'), '')
            .replaceAll(RegExp(r'[^0-9\-]'), '');
      }
      idLinkValue = null; // IMPORTANT: For group chat, IdLink MUST be null!
    } else {
      // PRIVATE CHAT (1-to-1): IdLink diisi dengan ID kontak (database ID)

      // Helper: validasi bahwa string adalah ID yang valid
      bool isValidDbId(String s) {
        if (s.isEmpty || s == '0' || s == 'null') return false;
        final clean = s.replaceAll(RegExp(r'[^0-9]'), '');
        final num = int.tryParse(clean);
        return num != null && num > 0;
      }

      // Prioritas: contactId (CtId/IdLink database ID) → link (IdLink) → ctRealId → strip dari chat.id
      if (isValidDbId(chat.contactId)) {
        idLinkValue = chat.contactId;
      } else if (isValidDbId(chat.link)) {
        idLinkValue = chat.link;
      } else if (isValidDbId(chat.ctRealId)) {
        idLinkValue = chat.ctRealId;
      } else {
        // Fallback terakhir: extract numeric part dari chat.id (format "tenantId_roomId")
        final extracted = chat.id
            .replaceAll(RegExp(r'^[0-9]+_'), '')
            .replaceAll(RegExp(r'[^0-9]'), '');
        if (extracted.isNotEmpty && isValidDbId(extracted)) {
          idLinkValue = extracted;
        } else {
          idLinkValue = chat.link.isNotEmpty ? chat.link : chat.contactId;
        }
      }

      resolvedGroupId = null;
    }

    // DEBUG: Dump semua field yang di-resolve untuk diagnosis pengiriman pesan
    debugPrint('ChatProvider: ┌── sendMessageViaSignalR DEBUG ──');
    debugPrint('ChatProvider: │ chat.id=${chat.id}');
    debugPrint('ChatProvider: │ chat.contactId=${chat.contactId}');
    debugPrint('ChatProvider: │ chat.link=${chat.link}');
    debugPrint('ChatProvider: │ chat.ctRealId=${chat.ctRealId}');
    debugPrint('ChatProvider: │ chat.groupId=${chat.groupId}');
    debugPrint('ChatProvider: │ chat.groupName=${chat.groupName}');
    debugPrint('ChatProvider: │ chat.accountId=${chat.accountId}');
    debugPrint('ChatProvider: │ chat.chId=${chat.chId}');
    debugPrint('ChatProvider: │ chat.channelType=${chat.channelType}');
    debugPrint('ChatProvider: │ chat.channelName=${chat.channelName}');
    debugPrint('ChatProvider: │ chat.sender=${chat.sender}');
    debugPrint('ChatProvider: │ chat.isGroup=${chat.isGroup}');
    debugPrint('ChatProvider: │ ─── Resolved Values ───');
    debugPrint('ChatProvider: │ resolvedAccountId=$resolvedAccountId');
    debugPrint('ChatProvider: │ isGroupChat=$isGroupChat');
    debugPrint('ChatProvider: │ resolvedGroupId=$resolvedGroupId');
    debugPrint('ChatProvider: │ idLinkValue=$idLinkValue');
    debugPrint(
      'ChatProvider: │ type=$type, msg=${(msg ?? "").length > 30 ? msg!.substring(0, 30) + "..." : msg}',
    );
    debugPrint('ChatProvider: └──────────────────────────────');

    final cleanMsg = (msg ?? '').trim();
    if (cleanMsg.isNotEmpty) {
      recordRecentSentMessage(chat.id, cleanMsg);
    }

    // Guard: SignalR membutuhkan IdRoom valid & koneksi aktif. Jika room id kosong/"0"/temp_/timestamp,
    // atau SignalR belum terhubung, langsung fallback ke REST API Inbox/Send.
    if (chat.id.isEmpty ||
        chat.id == '0' ||
        chat.id == 'null' ||
        chat.id.startsWith('temp_') ||
        _isTempTimestampId(chat.id)) {
      debugPrint(
        'ChatProvider: ❌ sendMessageViaSignalR DIBATALKAN: chat.id kosong/0/temp → fallback REST.',
      );
      return 'RoomId is empty or temporary (${chat.id})';
    }
    if (!SignalRService().isConnected) {
      debugPrint(
        'ChatProvider: ⚠️ SignalR tidak terhubung → langsung fallback ke REST API.',
      );
      return 'SignalR not connected';
    }

    final error = await SignalRService().invokeKirimPesan(
      idLink: idLinkValue, // Null untuk group, contactId integer untuk private
      idAccount: resolvedAccountId,
      idRoom: chat.id,
      idGroup:
          resolvedGroupId, // Null untuk private, groupId integer untuk group
      type: type,
      msg: msg,
      fileJson: fileJson,
      replyId: replyId,
      replyMsg: replyMsg,
      replyFrom: replyFrom,
      replyType: replyType,
      replyFiles: replyFiles,
    );

    if (error != null) {
      debugPrint('ChatProvider: ❌ sendMessageViaSignalR FAILED: $error');
    } else {
      debugPrint('ChatProvider: ✅ sendMessageViaSignalR SUCCESS');
      updateLocalLastMessage(
        chat.id,
        cleanMsg.isNotEmpty
            ? cleanMsg
            : (type == '3' ? '📷 Photo' : 'Pesan terkirim'),
        isFromMe: true,
      );

      // Auto-assign human agent bila percakapan berstatus Unassigned
      final stLower = chat.status.toLowerCase();
      final agLower = chat.agentName.trim().toLowerCase();
      final isUnassigned =
          stLower == 'unassigned' ||
          chat.status == '1' ||
          agLower.isEmpty ||
          agLower == 'unassigned';
      if (isUnassigned &&
          !chat.isArchived &&
          stLower != 'resolved' &&
          chat.status != '3') {
        unawaited(
          autoAssignIfUnassigned(
            chat.id,
            chId: chat.chId,
            ctId: chat.contactId,
          ),
        );
      }
    }

    return error;
  }

  /// Update block status from incoming SignalR TerimaBlockUnblock event.
  /// Called from main.dart when server broadcasts a block/unblock change
  /// (e.g. from web nobox.ai).
  void updateBlockStatusFromSignalR(String roomId, bool isBlocked) {
    int index = _chats.indexWhere((c) => c.id == roomId);
    if (index == -1) {
      final strippedIncoming = roomId.replaceAll(RegExp(r'^[0-9]+_'), '');
      index = _chats.indexWhere(
        (c) => c.id.replaceAll(RegExp(r'^[0-9]+_'), '') == strippedIncoming,
      );
    }
    if (index >= 0) {
      _chats[index] = _chats[index].copyWith(isBlocked: isBlocked);
      debugPrint(
        'ChatProvider: 🚫 Updated block status for room $roomId → isBlocked=$isBlocked',
      );
      notifyListeners();
    } else {
      debugPrint(
        'ChatProvider: 🚫 Room $roomId not found for block update, triggering refresh',
      );
      refreshFirstPage();
    }
  }

  // FITUR 11: Menyembunyikan chat aktif ke ruang arsip dan mengembalikannya.
  // [ACTION: ARCHIVE_TOGGLE] - Otak pemrosesan saat arsip diubah dari UI
  Future<void> toggleArchive(String chatId) async {
    final index = _chats.indexWhere((chat) => chat.id == chatId);
    final targetChat = index != -1 ? _chats[index] : null;
    final currentlyArchived =
        isRoomArchived(chatId) || (targetChat?.isArchived ?? false);
    final newArchived = !currentlyArchived;

    // Simpan HANYA varian RoomId (bukan contactId/ctRealId) agar arsip TIDAK
    // "menular" ke room baru milik kontak yang sama.
    final idsToUpdate = <String>{chatId};
    final numChatId = chatId.replaceAll(RegExp(r'[^0-9]'), '');
    if (numChatId.isNotEmpty) idsToUpdate.add(numChatId);

    if (targetChat != null) {
      if (targetChat.id.isNotEmpty) idsToUpdate.add(targetChat.id);
      final numId = targetChat.id.replaceAll(RegExp(r'[^0-9]'), '');
      if (numId.isNotEmpty) idsToUpdate.add(numId);
    }

    if (newArchived) {
      _archivedIds.addAll(idsToUpdate);
      _pinnedIds.remove(chatId);
      _savePinnedState();
      // Rekam waktu arsip saat ini agar daftar arsip terurut DESC.
      _archivedTimestamps[chatId] = DateTime.now();
      final numId = chatId.replaceAll(RegExp(r'[^0-9]'), '');
      if (numId.isNotEmpty) _archivedTimestamps[numId] = DateTime.now();
    } else {
      _archivedIds.removeAll(idsToUpdate);
    }
    _saveArchivedState(immediate: true);

    if (index != -1) {
      _chats[index] = _chats[index].copyWith(
        isArchived: newArchived,
        isPinned: false,
      );
    }
    notifyListeners();

    // Kirim sinkronisasi ke backend NoBox di latar belakang
    // PENTING: JANGAN PERNAH ROLLBACK status arsip lokal jika server gagal/error!
    // Ini mengunci fitur "Tetap Arsipkan Chat" ala WhatsApp sehingga chat TIDAK
    // keluar ke daftar obrolan utama meskipun ada interaksi di WhatsApp atau server me-reset status.
    try {
      if (newArchived) {
        await _chatService.moveToArchive(chatId);
      } else {
        await _chatService.restoreArchived(chatId);
      }
    } catch (e) {
      debugPrint(
        'ChatProvider: Server archive/restore background sync error: $e',
      );
    }
  }

  /// Sinkronisasi percakapan yang diarsipkan dari server dan gabungkan ke memori
  Future<void> syncArchivedConversations({bool showLoading = true}) async {
    if (_isLoadingArchived) return;

    if (showLoading) {
      _isLoadingArchived = true;
      notifyListeners();
    }

    try {
      // Muat data grup secara paralel agar foto profil grup tersedia
      // sebelum avatar daftar arsip di-resolve
      final groupsFuture = getGroupsResponse().catchError((_) {
        return _cachedGroupsResponse ??
            ApiResponse<List<Map<String, dynamic>>>.success([], 200);
      });
      final archivedResponse = await _chatService.getArchivedConversations();
      await groupsFuture;
      _batchCacheAvatarsFromDirectory();
      if (!archivedResponse.isError && archivedResponse.data != null) {
        bool hasChanges = false;
        for (final archivedConv in archivedResponse.data!) {
          var archivedChat = archivedConv.toChatModel();
          final resolvedArchivedName = resolveEffectiveContactName(
            archivedChat,
            incomingServerName: archivedChat.sender,
          );
          if (resolvedArchivedName.isNotEmpty) {
            archivedChat = archivedChat.copyWith(sender: resolvedArchivedName);
          }
          final persistedArchivedAvatar = getSavedAvatarUrl(archivedChat);
          if (persistedArchivedAvatar != null &&
              persistedArchivedAvatar.isNotEmpty) {
            archivedChat = archivedChat.copyWith(
              avatarUrl: persistedArchivedAvatar,
            );
          }
          final numId = archivedChat.id.replaceAll(RegExp(r'[^0-9]'), '');

          if (!_archivedIds.contains(archivedChat.id)) {
            _archivedIds.add(archivedChat.id);
            if (numId.isNotEmpty) _archivedIds.add(numId);
            hasChanges = true;
          }

          final idx = _chats.indexWhere(
            (c) =>
                c.id == archivedChat.id ||
                (numId.isNotEmpty &&
                    c.id.replaceAll(RegExp(r'[^0-9]'), '') == numId),
          );
          if (idx != -1) {
            if (!_chats[idx].isArchived) {
              _chats[idx] = _chats[idx].copyWith(isArchived: true);
              hasChanges = true;
            }
          } else {
            _chats.add(archivedChat.copyWith(isArchived: true));
            hasChanges = true;
          }
        }
        if (hasChanges) {
          _saveArchivedState(immediate: true);
          _saveCachedArchivedList(); // Simpan ke cache lokal agar pembukaan berikutnya instan
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('ChatProvider: Error syncing archived conversations: $e');
    } finally {
      if (showLoading) {
        _isLoadingArchived = false;
        notifyListeners();
      }
    }
  }

  // ===========================================================================
  // CONTACT INFO UPDATES (Proxy to Service)
  // ===========================================================================

  Future<bool> updateContactTags(
    String contactId,
    List<String> tagIds, {
    List<String>? tagNames,
  }) async {
    _detailRoomCache.remove(contactId);
    final namesToSave = tagNames ?? tagIds;

    // Simpan ke SharedPreferences agar tidak tertimpa fetchChats
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'saved_contact_tags_$contactId',
        jsonEncode(namesToSave),
      );
    } catch (_) {}

    // Optimistic update
    _savedContactTags[contactId] = namesToSave;
    final index = _chats.indexWhere((c) => c.id == contactId);
    if (index != -1) {
      _chats[index] = _chats[index].copyWith(tags: namesToSave);
    }
    final masterIndex = _allMasterChats.indexWhere((c) => c.id == contactId);
    if (masterIndex != -1) {
      _allMasterChats[masterIndex] = _allMasterChats[masterIndex].copyWith(
        tags: namesToSave,
      );
    }
    notifyListeners();

    final response = await _chatService.updateContactTags(contactId, tagIds);
    if (!response.isError) {
      return true;
    }
    _error = response.error;
    notifyListeners();
    return false;
  }

  void updateLocalContactTags(
    String contactId,
    List<String> tagIds,
    List<String> tagNames,
  ) {
    _detailRoomCache.remove(contactId);

    // Simpan ke SharedPreferences agar tidak tertimpa fetchChats
    try {
      SharedPreferences.getInstance().then((prefs) {
        prefs.setString('saved_contact_tags_$contactId', jsonEncode(tagNames));
      });
    } catch (_) {}

    _savedContactTags[contactId] = tagNames;
    final index = _chats.indexWhere((c) => c.id == contactId);
    if (index != -1) {
      _chats[index] = _chats[index].copyWith(tags: tagNames);
    }
    final masterIndex = _allMasterChats.indexWhere((c) => c.id == contactId);
    if (masterIndex != -1) {
      _allMasterChats[masterIndex] = _allMasterChats[masterIndex].copyWith(
        tags: tagNames,
      );
    }
    notifyListeners();
  }

  /// Ambil tags kontak terbaru yang tersimpan secara lokal/reaktif
  List<String>? getSavedContactTags(String contactId) {
    if (_savedContactTags.containsKey(contactId)) {
      return _savedContactTags[contactId];
    }
    final int idx = _chats.indexWhere((c) => c.id == contactId);
    if (idx != -1 && _chats[idx].tags.isNotEmpty) return _chats[idx].tags;
    final int masterIdx = _allMasterChats.indexWhere((c) => c.id == contactId);
    if (masterIdx != -1 && _allMasterChats[masterIdx].tags.isNotEmpty) {
      return _allMasterChats[masterIdx].tags;
    }
    return null;
  }

  List<String> _parseTagIds(dynamic rawTagsData) {
    if (rawTagsData == null) return [];
    final str = rawTagsData is List
        ? rawTagsData.map((e) => e.toString()).join(',')
        : rawTagsData.toString();
    return str
        .replaceAll('[', '')
        .replaceAll(']', '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && e != 'null' && e != '0')
        .toList();
  }

  ({List<String> names, bool hasUnresolved}) _resolveTagIdsToNames(
    List<String> idList,
  ) {
    if (idList.isEmpty) return (names: <String>[], hasUnresolved: false);
    final tags = _cachedTags;
    if (tags == null || tags.isEmpty) {
      return (names: <String>[], hasUnresolved: true);
    }
    final List<String> names = [];
    bool hasUnresolved = false;
    for (final id in idList) {
      final found = tags.firstWhere(
        (t) =>
            t['Id']?.toString() == id ||
            t['id']?.toString() == id ||
            t['Name']?.toString() == id ||
            t['Nm']?.toString() == id,
        orElse: () => <String, dynamic>{},
      );
      final name =
          found['Name']?.toString() ??
          found['Nm']?.toString() ??
          found['name']?.toString() ??
          '';
      if (name.isNotEmpty) {
        if (!names.contains(name)) names.add(name);
      } else {
        hasUnresolved = true;
      }
    }
    return (names: names, hasUnresolved: hasUnresolved);
  }

  void _applyResolvedTagsForRoom(
    String roomId,
    List<String> resolvedTags, {
    bool notify = true,
  }) {
    _detailRoomCache.remove(roomId);
    _savedContactTags[roomId] = resolvedTags;
    try {
      SharedPreferences.getInstance().then((prefs) {
        prefs.setString('saved_contact_tags_$roomId', jsonEncode(resolvedTags));
      });
    } catch (_) {}

    int index = _chats.indexWhere((c) => c.id == roomId);
    if (index == -1) {
      final strippedIncoming = roomId.replaceAll(RegExp(r'^[0-9]+_'), '');
      index = _chats.indexWhere(
        (c) => c.id.replaceAll(RegExp(r'^[0-9]+_'), '') == strippedIncoming,
      );
    }
    if (index != -1) {
      _chats[index] = _chats[index].copyWith(tags: resolvedTags);
    }
    final masterIndex = _allMasterChats.indexWhere((c) => c.id == roomId);
    if (masterIndex != -1) {
      _allMasterChats[masterIndex] = _allMasterChats[masterIndex].copyWith(
        tags: resolvedTags,
      );
    }
    if (notify) {
      notifyListeners();
    }
  }

  Future<void> _refreshAndApplyTagIds(
    String roomId,
    List<String> idList,
  ) async {
    try {
      await getTags(forceRefresh: true);
      final result = _resolveTagIdsToNames(idList);
      final finalTags = result.names.isNotEmpty ? result.names : idList;
      _applyResolvedTagsForRoom(roomId, finalTags);
    } catch (e) {
      debugPrint('ChatProvider: Error refreshing tags for $roomId: $e');
    }
  }

  Future<void> _syncRoomTagsFromServer(String roomId) async {
    final now = DateTime.now();
    final last = _lastTagSyncTimes[roomId];
    if (last != null && now.difference(last).inSeconds < 3) {
      return;
    }
    _lastTagSyncTimes[roomId] = now;

    try {
      final data = await getDetailRoom(roomId, forceRefresh: true);
      if (data == null) return;
      final roomData = data['Data'] ?? data;
      if (roomData is! Map) return;
      final room = roomData['Room'] is Map ? roomData['Room'] as Map : {};
      final ctReal = roomData['ContactReal'] is Map
          ? roomData['ContactReal'] as Map
          : {};
      dynamic rawTagsIdsData =
          room['TagsIds'] ?? room['tags_ids'] ?? room['tagsIds'];
      if (rawTagsIdsData == null ||
          rawTagsIdsData == '' ||
          rawTagsIdsData == 'null' ||
          rawTagsIdsData == '0') {
        rawTagsIdsData =
            ctReal['TagsIds'] ?? ctReal['tags_ids'] ?? ctReal['tagsIds'];
      }
      final idList = _parseTagIds(rawTagsIdsData);
      if (idList.isEmpty) return;

      var result = _resolveTagIdsToNames(idList);
      if (result.hasUnresolved) {
        await getTags(forceRefresh: true);
        result = _resolveTagIdsToNames(idList);
      }
      if (result.names.isEmpty) return;

      final existing = _savedContactTags[roomId];
      if (existing != null &&
          existing.length == result.names.length &&
          existing.every((t) => result.names.contains(t))) {
        return;
      }
      _applyResolvedTagsForRoom(roomId, result.names);
    } catch (e) {
      debugPrint('ChatProvider: Error syncing room tags for $roomId: $e');
    }
  }

  Future<bool> updateContactFunnel(
    String contactId,
    String funnelId, {
    String? funnelName,
  }) async {
    _detailRoomCache.remove(contactId);
    final nameToSave = funnelName ?? funnelId;

    // Simpan ke SharedPreferences agar tidak tertimpa fetchChats
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('saved_contact_funnel_$contactId', nameToSave);
    } catch (_) {}

    // Optimistic update
    _savedContactFunnels[contactId] = nameToSave;
    final index = _chats.indexWhere((c) => c.id == contactId);
    if (index != -1) {
      _chats[index] = _chats[index].copyWith(funnel: nameToSave);
    }
    final masterIndex = _allMasterChats.indexWhere((c) => c.id == contactId);
    if (masterIndex != -1) {
      _allMasterChats[masterIndex] = _allMasterChats[masterIndex].copyWith(
        funnel: nameToSave,
      );
    }
    notifyListeners();

    final response = await _chatService.updateContactFunnel(
      contactId,
      funnelId,
    );
    if (!response.isError) {
      return true;
    }
    _error = response.error;
    notifyListeners();
    return false;
  }

  /// Ambil list catatan kontak terbaru yang tersimpan secara lokal/reaktif
  List<Map<String, dynamic>>? getSavedContactNotesList(String contactId) {
    return _savedContactNotesList[contactId];
  }

  /// Update local list of notes (CRUD multi-notes)
  void updateLocalContactNotesList(
    String contactId,
    List<Map<String, dynamic>> notesList,
  ) {
    _detailRoomCache.remove(contactId);
    _savedContactNotesList[contactId] = notesList;
    final lastNote = notesList.isNotEmpty
        ? (notesList.last['Cnt']?.toString() ??
              notesList.last['Content']?.toString() ??
              '')
        : '';
    _savedContactNotes[contactId] = lastNote;
    final index = _chats.indexWhere((c) => c.id == contactId);
    if (index != -1) {
      _chats[index] = _chats[index].copyWith(notes: lastNote);
    }
    final masterIndex = _allMasterChats.indexWhere((c) => c.id == contactId);
    if (masterIndex != -1) {
      _allMasterChats[masterIndex] = _allMasterChats[masterIndex].copyWith(
        notes: lastNote,
      );
    }
    try {
      SharedPreferences.getInstance().then((prefs) {
        prefs.setString(
          'saved_contact_notes_list_$contactId',
          jsonEncode(notesList),
        );
        prefs.setString('saved_contact_notes_$contactId', lastNote);
      });
    } catch (_) {}
    notifyListeners();
  }

  Future<bool> updateContactNotes(String contactId, String notes) async {
    _detailRoomCache.remove(contactId);

    // Simpan ke SharedPreferences agar tidak tertimpa fetchChats
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('saved_contact_notes_$contactId', notes);
    } catch (_) {}

    // Optimistic update
    _savedContactNotes[contactId] = notes;
    final index = _chats.indexWhere((c) => c.id == contactId);
    if (index != -1) {
      _chats[index] = _chats[index].copyWith(notes: notes);
    }
    final masterIndex = _allMasterChats.indexWhere((c) => c.id == contactId);
    if (masterIndex != -1) {
      _allMasterChats[masterIndex] = _allMasterChats[masterIndex].copyWith(
        notes: notes,
      );
    }
    notifyListeners();

    final response = await _chatService.updateContactNotes(contactId, notes);
    if (!response.isError) {
      return true;
    }
    _error = response.error;
    notifyListeners();
    return false;
  }

  Future<bool> updateContactDeal(
    String contactId,
    String pipeline,
    String stage,
    String deal,
  ) async {
    _detailRoomCache.remove(contactId);
    final response = await _chatService.updateContactDeal(
      contactId,
      pipeline,
      stage,
      deal,
    );
    if (!response.isError) {
      // Just returning true. For a full implementation, you'd add pipeline/stage/deal to ChatModel
      return true;
    }
    _error = response.error;
    notifyListeners();
    return false;
  }

  Future<String?> uploadImage(File file) async {
    final response = await _chatService.uploadImage(file);
    if (!response.isError && response.data != null) {
      return response.data;
    }
    _error = response.error;
    notifyListeners();
    return null;
  }

  /// Simpan data kontak (nama & lokasi) secara optimis instan (0ms) ke memori & disk
  Future<void> saveOptimisticContactData(
    String contactId,
    Map<String, dynamic> contactData,
  ) async {
    final rawName =
        contactData['CtRealNm'] ?? contactData['Name'] ?? contactData['CtNm'];
    if (rawName != null) {
      final newName = rawName.toString().trim();
      if (newName.isNotEmpty) {
        ChatModel? targetChat;
        final numContactId = contactId.contains('_')
            ? contactId.split('_').last
            : contactId;
        for (final c in _chats) {
          final cNum = c.id.contains('_') ? c.id.split('_').last : c.id;
          if (c.id == contactId ||
              c.extId == contactId ||
              cNum == numContactId ||
              (_isValidEntityId(c.contactId) && c.contactId == contactId)) {
            targetChat = c;
            break;
          }
        }
        if (targetChat == null) {
          for (final c in _allMasterChats) {
            final cNum = c.id.contains('_') ? c.id.split('_').last : c.id;
            if (c.id == contactId ||
                c.extId == contactId ||
                cNum == numContactId ||
                (_isValidEntityId(c.contactId) && c.contactId == contactId)) {
              targetChat = c;
              break;
            }
          }
        }

        final targetCtRealId =
            targetChat?.ctRealId ?? contactData['CtRealId']?.toString() ?? '';
        final targetContactId =
            targetChat?.contactId ?? contactData['CtId']?.toString() ?? '';
        final targetLink = targetChat?.link ?? '';
        final targetExtId = targetChat?.extId ?? '';

        final nowEdit = DateTime.now();
        _localContactEditTimestamps[contactId] = nowEdit;
        _savedContactNames[contactId] = newName;
        final suffixId = contactId.contains('_')
            ? contactId.split('_').last
            : '';
        if (suffixId.isNotEmpty) {
          _savedContactNames[suffixId] = newName;
          _localContactEditTimestamps[suffixId] = nowEdit;
        }
        if (targetExtId.isNotEmpty) {
          _savedContactNames[targetExtId] = newName;
          _localContactEditTimestamps[targetExtId] = nowEdit;
        }
        if (_isValidEntityId(targetContactId)) {
          _savedContactNames[targetContactId] = newName;
          _localContactEditTimestamps[targetContactId] = nowEdit;
        }
        if (_isValidEntityId(targetCtRealId)) {
          _savedContactNames[targetCtRealId] = newName;
          _localContactEditTimestamps[targetCtRealId] = nowEdit;
        }
        if (_isValidEntityId(targetLink)) {
          _savedContactNames[targetLink] = newName;
          _localContactEditTimestamps[targetLink] = nowEdit;
        }

        final cleanExt = targetExtId.replaceAll(RegExp(r'[^0-9]'), '');
        if (cleanExt.isNotEmpty) _savedContactNames[cleanExt] = newName;
        final cleanLink = targetLink.replaceAll(RegExp(r'[^0-9]'), '');
        if (cleanLink.isNotEmpty) _savedContactNames[cleanLink] = newName;
        final cleanId = contactId.replaceAll(RegExp(r'[^0-9]'), '');
        if (cleanId.isNotEmpty) _savedContactNames[cleanId] = newName;

        _syncInMemoryDirectoryContactName(
          newName: newName,
          ctRealId: targetCtRealId,
          contactId: targetContactId,
          link: targetLink,
          extId: targetExtId,
        );
        unawaited(_saveSavedContactNames());

        for (int i = 0; i < _chats.length; i++) {
          final c = _chats[i];
          if (_isSameContactIdentifiers(
                candidate: c,
                roomId: contactId,
                ctRealId: targetCtRealId,
                contactId: targetContactId,
                link: targetLink,
                extId: targetExtId,
              ) &&
              c.sender != newName) {
            _chats[i] = c.copyWith(sender: newName);
          }
        }
        for (int i = 0; i < _allMasterChats.length; i++) {
          final c = _allMasterChats[i];
          if (_isSameContactIdentifiers(
                candidate: c,
                roomId: contactId,
                ctRealId: targetCtRealId,
                contactId: targetContactId,
                link: targetLink,
                extId: targetExtId,
              ) &&
              c.sender != newName) {
            _allMasterChats[i] = c.copyWith(sender: newName);
          }
        }
      }
    }

    final locationFields = <String, String>{};
    for (final key in ['Country', 'State', 'City', 'Address', 'Postal']) {
      if (contactData.containsKey(key)) {
        locationFields[key] = contactData[key]?.toString() ?? '';
      }
    }
    if (locationFields.isNotEmpty) {
      final mergedLocation = {
        ...(_savedContactLocations[contactId] ?? {}),
        ...locationFields,
      };
      _savedContactLocations[contactId] = mergedLocation;
      final suffixId = contactId.contains('_') ? contactId.split('_').last : '';
      if (suffixId.isNotEmpty) {
        _savedContactLocations[suffixId] = mergedLocation;
      }
      unawaited(_saveSavedContactLocations());
    }

    notifyListeners();
  }

  Future<bool> updateContactInfo(
    String contactId,
    Map<String, dynamic> contactData,
  ) async {
    debugPrint(
      'ChatProvider: updateContactInfo called | roomId=$contactId | data=$contactData',
    );

    // Hapus cache DetailRoom agar ContactInfoPage memuat data terbaru (nama kontak)
    // setelah proses edit selesai, sehingga UI bersifat realtime/reaktif.
    _detailRoomCache.remove(contactId);

    // FIX: Saat mengedit nama atau info kontak, jika kontak tersebut tidak diblokir secara nyata,
    // kirimkan IsBlock/CtIsBlock=0 agar database server NoBox tidak mengunci nilai default CtIsBlock=1
    if (!contactData.containsKey('CtIsBlock') &&
        !contactData.containsKey('IsBlock')) {
      if (!resolveIsBlocked(contactId, false)) {
        contactData['CtIsBlock'] = 0;
        contactData['IsBlock'] = 0;
      }
    }

    // OPTIMISTIC SAVE: simpan nama ke memori dan disk SEBELUM memanggil API,
    // agar nama tetap tersimpan meski response API ambigu atau IsError=true.
    final rawName =
        contactData['CtRealNm'] ?? contactData['Name'] ?? contactData['CtNm'];
    if (rawName != null) {
      final newName = rawName.toString().trim();
      if (newName.isNotEmpty) {
        // 1. Cari target chat referensi dari _chats atau _allMasterChats untuk mendapatkan seluruh identifier kontak/link
        ChatModel? targetChat;
        for (final c in _chats) {
          if (c.id == contactId) {
            targetChat = c;
            break;
          }
        }
        if (targetChat == null) {
          for (final c in _allMasterChats) {
            if (c.id == contactId) {
              targetChat = c;
              break;
            }
          }
        }

        final targetCtRealId =
            targetChat?.ctRealId ?? contactData['CtRealId']?.toString() ?? '';
        final targetContactId =
            targetChat?.contactId ?? contactData['CtId']?.toString() ?? '';
        final targetLink = targetChat?.link ?? '';
        final targetExtId = targetChat?.extId ?? '';

        // 2. Simpan nama baru ke _savedContactNames & timestamps dengan multi-key (roomId, extId, contactId, ctRealId, link)
        final nowEdit = DateTime.now();
        _localContactEditTimestamps[contactId] = nowEdit;
        _savedContactNames[contactId] = newName;
        final suffixId = contactId.contains('_')
            ? contactId.split('_').last
            : '';
        if (suffixId.isNotEmpty) {
          _savedContactNames[suffixId] = newName;
          _localContactEditTimestamps[suffixId] = nowEdit;
        }
        if (targetExtId.isNotEmpty) {
          _savedContactNames[targetExtId] = newName;
          _localContactEditTimestamps[targetExtId] = nowEdit;
        }
        if (_isValidEntityId(targetContactId)) {
          _savedContactNames[targetContactId] = newName;
          _localContactEditTimestamps[targetContactId] = nowEdit;
        }
        if (_isValidEntityId(targetCtRealId)) {
          _savedContactNames[targetCtRealId] = newName;
          _localContactEditTimestamps[targetCtRealId] = nowEdit;
        }
        if (_isValidEntityId(targetLink)) {
          _savedContactNames[targetLink] = newName;
          _localContactEditTimestamps[targetLink] = nowEdit;
        }

        final cleanExt = targetExtId.replaceAll(RegExp(r'[^0-9]'), '');
        if (cleanExt.isNotEmpty) _savedContactNames[cleanExt] = newName;
        final cleanLink = targetLink.replaceAll(RegExp(r'[^0-9]'), '');
        if (cleanLink.isNotEmpty) _savedContactNames[cleanLink] = newName;
        final cleanId = contactId.replaceAll(RegExp(r'[^0-9]'), '');
        if (cleanId.isNotEmpty) _savedContactNames[cleanId] = newName;

        // Perbarui juga cache direktori Contact & Links di memori (termasuk LeadLinks, nomor telepon, dan Link fields)
        _syncInMemoryDirectoryContactName(
          newName: newName,
          ctRealId: targetCtRealId,
          contactId: targetContactId,
          link: targetLink,
          extId: targetExtId,
        );
        await _saveSavedContactNames();

        // 3. Update SEMUA percakapan di in-memory list _chats dan _allMasterChats yang memiliki kontak/nomor/link yang sama
        bool anyUpdated = false;
        for (int i = 0; i < _chats.length; i++) {
          final c = _chats[i];
          if (_isSameContactIdentifiers(
                candidate: c,
                roomId: contactId,
                ctRealId: targetCtRealId,
                contactId: targetContactId,
                link: targetLink,
                extId: targetExtId,
              ) &&
              c.sender != newName) {
            _chats[i] = c.copyWith(sender: newName);
            anyUpdated = true;
          }
        }

        for (int i = 0; i < _allMasterChats.length; i++) {
          final c = _allMasterChats[i];
          if (_isSameContactIdentifiers(
                candidate: c,
                roomId: contactId,
                ctRealId: targetCtRealId,
                contactId: targetContactId,
                link: targetLink,
                extId: targetExtId,
              ) &&
              c.sender != newName) {
            _allMasterChats[i] = c.copyWith(sender: newName);
            anyUpdated = true;
          }
        }

        if (anyUpdated) {
          notifyListeners();
        }
        debugPrint(
          'ChatProvider: 💾 Optimistically saved contact name "$newName" for room $contactId (synced _chats & _allMasterChats)',
        );
      }
    }

    // OPTIMISTIC SAVE: simpan avatar ke cache & sync ke semua chat di _chats & _allMasterChats
    final newAvatar =
        contactData['CtImg']?.toString() ?? contactData['Photo']?.toString();
    ChatModel? avatarTargetChat;
    final numContactId = contactId.contains('_')
        ? contactId.split('_').last
        : contactId;
    for (final c in _chats) {
      final cNum = c.id.contains('_') ? c.id.split('_').last : c.id;
      if (c.id == contactId ||
          c.extId == contactId ||
          cNum == numContactId ||
          (_isValidEntityId(c.contactId) && c.contactId == contactId)) {
        avatarTargetChat = c;
        break;
      }
    }
    if (avatarTargetChat == null) {
      for (final c in _allMasterChats) {
        final cNum = c.id.contains('_') ? c.id.split('_').last : c.id;
        if (c.id == contactId ||
            c.extId == contactId ||
            cNum == numContactId ||
            (_isValidEntityId(c.contactId) && c.contactId == contactId)) {
          avatarTargetChat = c;
          break;
        }
      }
    }
    final bool hasAvatarUpdate =
        newAvatar != null &&
        newAvatar.trim().isNotEmpty &&
        newAvatar.trim().toLowerCase() != 'null';
    if (hasAvatarUpdate) {
      final resolvedAvatar = _normalizeAvatarUrl(newAvatar);
      if (resolvedAvatar.isNotEmpty) {
        await saveCachedAvatarUrl(
          avatarTargetChat ?? contactId,
          resolvedAvatar,
          isUserEdit: true,
        );
        debugPrint(
          'ChatProvider: 💾 Optimistically saved avatar for room $contactId',
        );
      }
    }

    // OPTIMISTIC SAVE: simpan data lokasi ke disk SEBELUM memanggil API,
    // agar lokasi tetap tersimpan meski API Contact/Update gagal.
    final locationFields = <String, String>{};
    for (final key in ['Country', 'State', 'City', 'Address', 'Postal']) {
      if (contactData.containsKey(key)) {
        locationFields[key] = contactData[key]?.toString() ?? '';
      }
    }
    if (locationFields.isNotEmpty) {
      // Multi-key: simpan ke roomId DAN extId agar lookup dari mana pun tembus
      final mergedLocation = {
        ...(_savedContactLocations[contactId] ?? {}),
        ...locationFields,
      };
      _savedContactLocations[contactId] = mergedLocation;

      // Cari targetChat untuk simpan ke extId, contactId, ctRealId juga
      final targetChat = avatarTargetChat;
      if (targetChat != null) {
        if (targetChat.extId.isNotEmpty) {
          _savedContactLocations[targetChat.extId] = mergedLocation;
        }
        if (_isValidEntityId(targetChat.contactId)) {
          _savedContactLocations[targetChat.contactId] = mergedLocation;
        }
        if (_isValidEntityId(targetChat.ctRealId)) {
          _savedContactLocations[targetChat.ctRealId] = mergedLocation;
        }
      }

      await _saveSavedContactLocations();
      debugPrint(
        'ChatProvider: 💾 Optimistically saved location for room $contactId: $locationFields',
      );
    }

    final response = await _chatService.updateContactInfo(
      contactId,
      contactData,
    );
    if (!response.isError) {
      if (hasAvatarUpdate) {
        unawaited(() async {
          try {
            // Tarik URL permanen hasil simpan dari backend (Serenity memindahkan file dari folder temporary/)
            // lalu promosikan menggantikan URL temporary agar permanen pasca-restart / relogin.
            final detail = await getDetailRoom(contactId, forceRefresh: true);
            if (detail != null) {
              final d = detail['Data'] is Map ? detail['Data'] as Map : detail;
              final rMap = d['Room'] is Map ? d['Room'] as Map : d;
              final contactReal = d['ContactReal'] is Map
                  ? d['ContactReal'] as Map
                  : const {};
              final contactLink = d['Contact'] is Map
                  ? d['Contact'] as Map
                  : const {};
              final rawPerm =
                  <String?>[
                    contactReal['Photo']?.toString(),
                    rMap['CtImg']?.toString(),
                    contactLink['Photo']?.toString(),
                    rMap['LinkImg']?.toString(),
                  ].firstWhere(
                    (v) =>
                        v != null &&
                        v.trim().isNotEmpty &&
                        v.trim().toLowerCase() != 'null' &&
                        !_isTemporaryAvatarUrl(v),
                    orElse: () => null,
                  );
              if (rawPerm != null) {
                await saveCachedAvatarUrl(
                  avatarTargetChat ?? contactId,
                  rawPerm,
                  forcePromotePermanent: true,
                );
              }
            }
          } catch (_) {}
        }());
      }
      return true;
    }
    // Meskipun API gagal, kita tetap return true jika data sudah di-persist lokal
    debugPrint(
      'ChatProvider: ⚠️ updateContactInfo API returned error: ${response.error} — but local data is persisted',
    );
    return true;
  }

  /// Menambahkan Kontak Baru ke Server dan menyinkronkan daftar kontak secara realtime
  Future<ApiResponse<Map<String, dynamic>>> createContact(
    Map<String, dynamic> contactData,
  ) async {
    final phoneVal = (contactData['Phone'] ?? contactData['Hp'] ?? '')
        .toString()
        .trim();
    final nameVal = (contactData['Name'] ?? contactData['Nm'] ?? '')
        .toString()
        .trim();
    final emailVal = (contactData['Email'] ?? '').toString().trim();
    final addressVal = (contactData['Address'] ?? '').toString().trim();
    final cityVal = (contactData['City'] ?? '').toString().trim();

    ApiResponse<Map<String, dynamic>> response;
    try {
      response = await _chatService.createContact(contactData);
    } catch (e) {
      debugPrint('ChatProvider: createContact server error: $e');
      response = ApiResponse.failure(e.toString(), 500);
    }

    // Resolusi Entity ID (utamakan dari response server, fallback ke timestamp lokal unik)
    final entityId = (!response.isError && response.data != null)
        ? (response.data?['EntityId']?.toString() ??
              response.data?['Id']?.toString() ??
              DateTime.now().millisecondsSinceEpoch.toString())
        : DateTime.now().millisecondsSinceEpoch.toString();

    final chIdVal =
        (contactData['ChId'] ??
                contactData['ChannelId'] ??
                contactData['Channel'])
            ?.toString();
    final chNameVal = (contactData['ChannelName'] ?? '').toString();
    final accIdVal = (contactData['AccId'] ?? contactData['AccountId'])
        ?.toString();

    final newContactItem = <String, dynamic>{
      'Id': entityId,
      'id': entityId,
      'Name': nameVal,
      'Nm': nameVal,
      'Hp': phoneVal,
      'Phone': phoneVal,
      'Email': emailVal,
      'Address': addressVal,
      'City': cityVal,
      'State': contactData['State'] ?? '',
      'Country': contactData['Country'] ?? '',
      'Postal': contactData['Postal'] ?? '',
      if (chIdVal != null) 'ChId': chIdVal,
      if (chIdVal != null) 'Channel': chIdVal,
      if (chIdVal != null) 'ChannelId': chIdVal,
      if (chNameVal.isNotEmpty) 'ChannelName': chNameVal,
      if (accIdVal != null) 'AccountId': accIdVal,
      if (accIdVal != null) 'AccId': accIdVal,
      'ExtId': phoneVal,
      'LinkTmp': phoneVal,
      'LeadLinks': [
        {
          'Id': entityId,
          'IdExt': phoneVal,
          'ExtId': phoneVal,
          'Link': phoneVal,
          if (chIdVal != null) 'ChId': chIdVal,
          if (chIdVal != null) 'Ch': chIdVal,
          if (chIdVal != null) 'ChannelId': chIdVal,
          if (accIdVal != null) 'AccId': accIdVal,
          if (accIdVal != null) 'AccountId': accIdVal,
        },
      ],
    };

    // 1. Simpan ke cache kontak memori agar langsung muncul di pencarian & direktori kontak
    if (_cachedContactsResponse == null) {
      _cachedContactsResponse = ApiResponse.success([newContactItem], 200);
    } else if (_cachedContactsResponse!.data != null) {
      // Hapus jika sudah ada ID yang sama, lalu sisipkan di posisi teratas
      _cachedContactsResponse!.data!.removeWhere(
        (c) =>
            c['Id']?.toString() == entityId ||
            (phoneVal.isNotEmpty &&
                (c['Hp']?.toString() == phoneVal ||
                    c['Phone']?.toString() == phoneVal)),
      );
      _cachedContactsResponse!.data!.insert(0, newContactItem);
    }

    // 2. Simpan nama ke cache persisten lokal (_savedContactNames)
    if (nameVal.isNotEmpty) {
      _savedContactNames[entityId] = nameVal;
      if (phoneVal.isNotEmpty) {
        _savedContactNames[phoneVal] = nameVal;
        final cleanPhone = phoneVal.replaceAll(RegExp(r'[^0-9]'), '');
        if (cleanPhone.isNotEmpty) {
          _savedContactNames[cleanPhone] = nameVal;
        }
      }
      await _saveSavedContactNames();
    }

    // 3. Simpan lokasi ke cache persisten lokal jika ada
    if (addressVal.isNotEmpty || cityVal.isNotEmpty) {
      final locMap = {
        'Address': addressVal,
        'City': cityVal,
        'State': contactData['State']?.toString() ?? '',
        'Country': contactData['Country']?.toString() ?? '',
        'Postal': contactData['Postal']?.toString() ?? '',
      };
      _savedContactLocations[entityId] = locMap;
      if (phoneVal.isNotEmpty) {
        _savedContactLocations[phoneVal] = locMap;
      }
      await _saveSavedContactLocations();
    }

    // 4. Sinkronkan nama ke seluruh daftar chat aktif
    _applyDirectoryContactNamesToChats();

    // 5. Re-fetch kontak dari server di background untuk sinkronisasi penuh
    if (!response.isError) {
      getContactsResponse(
        forceRefresh: true,
      ).catchError((_) => _cachedContactsResponse!);
    }

    notifyListeners();

    // Jika server sukses, kembalikan response server.
    // Jika server mengalami kendala jaringan namun data lokal berhasil disimpan (optimistic),
    // kembalikan ApiResponse.success dengan data lokal agar pengalaman pengguna tetap lancar.
    if (!response.isError) {
      return response;
    } else {
      debugPrint(
        'ChatProvider: ⚠️ createContact API returned error: ${response.error} — but contact was saved locally (optimistic update)',
      );
      return ApiResponse.success(newContactItem, 200);
    }
  }

  Future<bool> toggleAiAgent(String contactId, bool isMuted) async {
    final response = await _chatService.toggleAiAgent(contactId, isMuted);
    if (!response.isError) {
      final index = _chats.indexWhere((c) => c.id == contactId);
      if (index != -1) {
        _chats[index] = _chats[index].copyWith(muteAiAgent: isMuted);
        notifyListeners();
      }
      return true;
    }
    _error = response.error;
    notifyListeners();
    return false;
  }

  Future<bool> toggleNeedReply(String contactId, bool needReply) async {
    final response = await _chatService.toggleNeedReply(contactId, needReply);
    if (!response.isError) {
      final index = _chats.indexWhere((c) => c.id == contactId);
      if (index != -1) {
        _chats[index] = _chats[index].copyWith(needReply: needReply);
        notifyListeners();
      }
      return true;
    }
    _error = response.error;
    notifyListeners();
    return false;
  }

  // ===========================================================================
  // INBOX ACTIONS (Proxy to Service)
  // ===========================================================================

  Future<bool> assignChat(String contactId) async {
    final response = await _chatService.assignChat(contactId);
    if (!response.isError) {
      // Immediately update local UI for snappy feel
      updateChatStatus(contactId, 'Assigned');
      return true;
    }
    _error = response.error;
    notifyListeners();
    return false;
  }

  /// Update status obrolan secara instan di memori lokal (optimistic update).
  ///
  /// Pencarian dilakukan secara fleksibel terhadap berbagai variasi ID yang
  /// dikirim oleh pemanggil (id room, contactId/ctId, ctRealId, link, maupun
  /// ID angka bersih). Hal ini mengatasi kasus pencarian index yang terlalu
  /// kaku sehingga status tidak ter-update di UI secara real-time.
  void updateChatStatus(
    String targetId,
    String newStatus, {
    String? agentName,
  }) {
    if (targetId.isEmpty) return;
    final cleanNumeric = targetId.replaceAll(RegExp(r'[^0-9]'), '');

    // Perbarui juga item di dalam _allMasterChats agar source of truth
    // tetap sinkron saat berpindah-pindah tab filter.
    final masterIndex = _allMasterChats.indexWhere((c) {
      if (c.id == targetId) return true;
      if (c.contactId == targetId) return true;
      if (c.ctRealId == targetId) return true;
      if (c.link == targetId) return true;
      if (cleanNumeric.isNotEmpty &&
          c.id.replaceAll(RegExp(r'[^0-9]'), '') == cleanNumeric) {
        return true;
      }
      return false;
    });

    if (masterIndex != -1) {
      _allMasterChats[masterIndex] = _allMasterChats[masterIndex].copyWith(
        status: newStatus,
        agentName: agentName ?? _allMasterChats[masterIndex].agentName,
      );
    }

    final index = _chats.indexWhere((c) {
      if (c.id == targetId) return true;
      if (c.contactId == targetId) return true;
      if (c.ctRealId == targetId) return true;
      if (c.link == targetId) return true;
      if (cleanNumeric.isNotEmpty &&
          c.id.replaceAll(RegExp(r'[^0-9]'), '') == cleanNumeric) {
        return true;
      }
      return false;
    });

    if (index != -1) {
      _chats[index] = _chats[index].copyWith(
        status: newStatus,
        agentName: agentName ?? _chats[index].agentName,
      );
    }

    // Jika percakapan di-resolve, hapus entri saved agent names agar tidak
    // di-override kembali menjadi Assigned oleh _applyAgentOverride.
    if (newStatus == 'Resolved') {
      _savedAgentNames.remove(targetId);
      if (cleanNumeric.isNotEmpty) _savedAgentNames.remove(cleanNumeric);
      _saveSavedAgentNames();
    }

    // Jika tab aktif adalah Unassigned dan status baru Assigned atau Resolved,
    // hapus item seketika agar langsung pindah tab dan tidak nyangkut.
    if (_activeFilter == 'Unassigned' &&
        (newStatus == 'Assigned' || newStatus == 'Resolved')) {
      _chats.removeWhere(
        (c) =>
            c.id == targetId ||
            c.contactId == targetId ||
            (cleanNumeric.isNotEmpty &&
                c.id.replaceAll(RegExp(r'[^0-9]'), '') == cleanNumeric),
      );
    }

    // Jika tab aktif adalah Assigned dan status baru Resolved atau Unassigned,
    // hapus item seketika dari _chats.
    if (_activeFilter == 'Assigned' &&
        (newStatus == 'Resolved' || newStatus == 'Unassigned')) {
      _chats.removeWhere(
        (c) =>
            c.id == targetId ||
            c.contactId == targetId ||
            (cleanNumeric.isNotEmpty &&
                c.id.replaceAll(RegExp(r'[^0-9]'), '') == cleanNumeric),
      );
    }

    notifyListeners();
  }

  Future<bool> resolveChat(
    String contactId, {
    String? accountId,
    String? agentName,
  }) async {
    // 1. Optimistic update langsung agar UI seketika berubah
    updateChatStatus(contactId, 'Resolved', agentName: agentName);

    // 2. Kirim ke API backend
    final response = await _chatService.resolveChat(
      contactId,
      accountId: accountId,
    );

    if (response.isError) {
      _error = response.error;
      notifyListeners();
      return false;
    }

    // 3. Sinkronisasi latar belakang secara silent
    refreshFirstPage(showLoading: false);
    return true;
  }

  // ===========================================================================
  // CONTACT INFO: CAMPAIGN, FORM TEMPLATE, DETAIL ROOM
  // ===========================================================================

  Future<bool> updateCampaign(String contactId, int? campaignId) async {
    final response = await _chatService.updateCampaign(contactId, campaignId);
    if (!response.isError) {
      return true;
    }
    _error = response.error;
    notifyListeners();
    return false;
  }

  Future<bool> updateFormTemplate(
    String contactId,
    int? formTemplateId, {
    int? formResultId,
  }) async {
    final response = await _chatService.updateFormTemplate(
      contactId,
      formTemplateId,
      formResultId: formResultId,
    );
    if (!response.isError) {
      return true;
    }
    _error = response.error;
    notifyListeners();
    return false;
  }

  List<Map<String, dynamic>>? _formTemplatesCache;

  Future<List<Map<String, dynamic>>?> getFormTemplates({
    bool forceRefresh = false,
  }) async {
    if (_formTemplatesCache != null && !forceRefresh)
      return _formTemplatesCache;
    final response = await _chatService.getFormTemplates();
    if (!response.isError && response.data != null) {
      _formTemplatesCache = response.data;
      return response.data;
    }
    _error = response.error;
    return null;
  }

  List<Map<String, dynamic>>? _formResultsCache;

  Future<List<Map<String, dynamic>>?> getFormResults({
    bool forceRefresh = false,
  }) async {
    if (_formResultsCache != null && !forceRefresh) return _formResultsCache;
    final response = await _chatService.getFormResults();
    if (!response.isError && response.data != null) {
      _formResultsCache = response.data;
      return response.data;
    }
    _error = response.error;
    return null;
  }

  final Map<String, Map<String, dynamic>> _detailRoomCache = {};

  void _syncContactFromDetailRoomData(
    String roomId,
    Map<String, dynamic> rawDetail,
  ) {
    try {
      final d = rawDetail['Data'] is Map ? rawDetail['Data'] as Map : rawDetail;
      final rMap = d['Room'] is Map ? d['Room'] as Map : d;
      final contactReal = d['ContactReal'] is Map
          ? d['ContactReal'] as Map
          : const {};
      final contactLink = d['Contact'] is Map ? d['Contact'] as Map : const {};

      final isGrp =
          rMap['IsGrp'] == 1 ||
          rMap['IsGrp'] == true ||
          rMap['IsGroup'] == 1 ||
          rMap['IsGroup'] == true;

      // Urutan prioritas: ContactReal (tabel Kontak utama) -> Room (CtRealNm) -> Contact (Link)
      final candidates = <String?>[
        contactReal['Name']?.toString(),
        contactReal['Nm']?.toString(),
        rMap['CtRealNm']?.toString(),
        rMap['CtNm']?.toString(),
        contactLink['Name']?.toString(),
        contactLink['Nm']?.toString(),
        rMap['Ct']?.toString(),
      ];

      String? bestName;
      if (!isGrp) {
        for (final c in candidates) {
          final trimmed = c?.trim() ?? '';
          if (trimmed.isNotEmpty &&
              trimmed != 'null' &&
              !_isRawPhoneNumber(trimmed)) {
            bestName = trimmed;
            break;
          }
        }
      }

      ChatModel? targetChat;
      try {
        targetChat = _chats.firstWhere((c) => c.id == roomId);
      } catch (_) {
        final ctRealId =
            (rMap['CtRealId'] ?? contactReal['Id'])?.toString() ?? '';
        final ctId = (rMap['CtId'] ?? contactLink['Id'])?.toString() ?? '';
        targetChat = ChatModel(
          id: roomId,
          sender: bestName ?? rMap['Grp']?.toString() ?? rMap['Ct']?.toString() ?? '',
          ctRealId: ctRealId,
          contactId: ctId,
          extId: rMap['ExtId']?.toString() ?? '',
          link: rMap['LinkId']?.toString() ?? '',
          isGroup: isGrp,
          groupId: rMap['GrpId']?.toString() ?? '',
          groupName: rMap['Grp']?.toString() ?? '',
          lastMessage: '',
          time: '',
        );
      }

      if (!isGrp && bestName != null && bestName.isNotEmpty) {
        final oldRoomCtRealNm = rMap['CtRealNm']?.toString().trim() ?? '';
        if (rMap is Map<String, dynamic>) {
          rMap['CtRealNm'] = bestName;
        }
        syncContactNameFromServer(
          targetChat,
          bestName,
          syncRoomOnServer: oldRoomCtRealNm != bestName,
        );
      }

      final avatarCandidates = <String?>[
        contactReal['Photo']?.toString(),
        contactReal['photo']?.toString(),
        contactReal['CtImg']?.toString(),
        contactReal['Img']?.toString(),
        contactReal['AvatarUrl']?.toString(),
        contactReal['Picture']?.toString(),
        contactReal['UserImage']?.toString(),
        rMap['CtImg']?.toString(),
        rMap['Photo']?.toString(),
        rMap['photo']?.toString(),
        rMap['LinkImg']?.toString(),
        rMap['GrpImg']?.toString(),
        rMap['GroupImg']?.toString(),
        rMap['GroupPhoto']?.toString(),
        d['Photo']?.toString(),
        d['photo']?.toString(),
        d['CtImg']?.toString(),
        d['GrpImg']?.toString(),
        d['GroupImg']?.toString(),
        d['AvatarUrl']?.toString(),
        contactLink['Photo']?.toString(),
        contactLink['photo']?.toString(),
        contactLink['CtImg']?.toString(),
        contactLink['LinkImg']?.toString(),
        contactLink['AvatarUrl']?.toString(),
        contactLink['Img']?.toString(),
      ];
      for (final av in avatarCandidates) {
        final extracted = AuthenticatedAvatar.extractImageUrl(av);
        if (extracted == null) continue;
        final formatted = _normalizeAvatarUrl(extracted);
        if (formatted.isNotEmpty) {
          saveCachedAvatarUrl(targetChat, formatted);
          final idx = _chats.indexWhere((c) => c.id == roomId);
          if (idx != -1 &&
              (_chats[idx].avatarUrl == null ||
                  _chats[idx].avatarUrl!.isEmpty)) {
            _chats[idx] = _chats[idx].copyWith(avatarUrl: formatted);
            notifyListeners();
          }
          break;
        }
      }

      // Sinkronkan IDEXT murni dari Contact (Link)
      final linkIdExt = extractIdExtFromLink(contactLink);
      if (linkIdExt.isNotEmpty) {
        saveCachedContactIdExt(roomId, linkIdExt);
      }
    } catch (e) {
      debugPrint('ChatProvider: _syncContactFromDetailRoomData error: $e');
    }
  }

  Future<Map<String, dynamic>?> getDetailRoom(
    String roomId, {
    bool forceRefresh = true,
  }) async {
    // 1. Cek cache memori (jika forceRefresh false)
    if (!forceRefresh && _detailRoomCache.containsKey(roomId)) {
      // Tarik diam-diam di background agar data selalu up-to-date
      _chatService.getDetailRoom(roomId).then((response) {
        if (!response.isError && response.data != null) {
          _syncContactFromDetailRoomData(roomId, response.data!);
          _detailRoomCache[roomId] = response.data!;
        }
      });
      return _detailRoomCache[roomId];
    }

    // 2. Selalu utamakan dari server agar sinkron dengan perubahan terbaru
    final response = await _chatService.getDetailRoom(roomId);
    if (!response.isError && response.data != null) {
      _syncContactFromDetailRoomData(roomId, response.data!);
      _detailRoomCache[roomId] = response.data!;
      return response.data;
    }
    _error = response.error;
    // Fallback ke cache jika koneksi bermasalah
    if (_detailRoomCache.containsKey(roomId)) {
      return _detailRoomCache[roomId];
    }
    return null;
  }

  // ===========================================================================
  // HUMAN AGENT METHODS
  // ===========================================================================

  Future<List<Map<String, dynamic>>?> getAgents() async {
    final response = await _chatService.getAgents();
    if (!response.isError && response.data != null) {
      return response.data;
    }
    _error = response.error;
    return null;
  }

  /// Mendapatkan info human agent yang sedang login dari JWT token autentikasi & profile
  Future<Map<String, String>?> getLoggedInAgentInfo() async {
    String? userId;
    String? userName;

    // 1. Cek dari SharedPreferences user_data (jika ada cache profile)
    try {
      final prefs = await SharedPreferences.getInstance();
      final userDataJson = prefs.getString(AppConfig.userDataKey);
      if (userDataJson != null && userDataJson.isNotEmpty) {
        final userData = jsonDecode(userDataJson);
        final rawId =
            userData['UserId']?.toString() ?? userData['Id']?.toString();
        if (rawId != null && rawId.isNotEmpty && rawId != '0') {
          userId = rawId;
        }
        final rawName =
            userData['DisplayName']?.toString() ??
            userData['Nm']?.toString() ??
            userData['Name']?.toString();
        if (rawName != null && rawName.isNotEmpty) {
          userName = rawName;
        }
      }

      final userEmail = prefs.getString('user_email');
      if ((userName == null || userName.isEmpty) &&
          userEmail != null &&
          userEmail.isNotEmpty) {
        userName = userEmail.split('@').first;
      }
    } catch (e) {
      debugPrint('ChatProvider: getLoggedInAgentInfo prefs error: $e');
    }

    // 2. Decode JWT token dari FlutterSecureStorage atau SharedPreferences fallback
    if (userId == null || userId.isEmpty || userId == '0') {
      try {
        const storage = FlutterSecureStorage();
        String? token = await storage.read(key: AppConfig.tokenKey);
        if (token == null || token.isEmpty) {
          final prefs = await SharedPreferences.getInstance();
          token = prefs.getString(AppConfig.tokenKey);
        }

        if (token != null && token.isNotEmpty) {
          final parts = token.split('.');
          if (parts.length == 3) {
            final payloadBase64 = parts[1];
            final normalized = base64Url.normalize(payloadBase64);
            final decoded = utf8.decode(base64Url.decode(normalized));
            final payloadMap = jsonDecode(decoded);

            // Cari User ID dari klaim JWT ASP.NET Identity standard
            final jwtUserId =
                payloadMap['http://schemas.xmlsoap.org/ws/2005/05/identity/claims/nameidentifier']
                    ?.toString() ??
                payloadMap['nameid']?.toString() ??
                payloadMap['sub']?.toString() ??
                payloadMap['UserId']?.toString() ??
                payloadMap['uid']?.toString() ??
                payloadMap['id']?.toString();

            if (jwtUserId != null && jwtUserId.isNotEmpty && jwtUserId != '0') {
              userId = jwtUserId;
            }

            final nameClaim =
                payloadMap['http://schemas.xmlsoap.org/ws/2005/05/identity/claims/name']
                    ?.toString() ??
                payloadMap['name']?.toString() ??
                payloadMap['DisplayName']?.toString();
            if (nameClaim != null && nameClaim.isNotEmpty) {
              userName = nameClaim;
            } else if (userName == null || userName.isEmpty) {
              final emailClaim =
                  payloadMap['email']?.toString() ??
                  payloadMap['http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress']
                      ?.toString();
              if (emailClaim != null && emailClaim.isNotEmpty) {
                userName = emailClaim.split('@').first;
              }
            }
          }
        }
      } catch (e) {
        debugPrint('ChatProvider: getLoggedInAgentInfo JWT decode error: $e');
      }
    }

    // 3. Match dengan agents list (getCachedAgents) untuk mendapatkan DisplayName resmi dari server jika belum ada
    if (userId != null && userId.isNotEmpty) {
      try {
        final agents = await getCachedAgents();
        if (agents != null && agents.isNotEmpty) {
          final matched = agents.firstWhere((a) {
            final aId = a['UserId']?.toString() ?? a['Id']?.toString();
            if (aId == userId) return true;
            final aEmail = a['Email']?.toString() ?? a['Username']?.toString();
            if (aEmail != null &&
                userName != null &&
                aEmail.toLowerCase() == userName.toLowerCase()) {
              return true;
            }
            return false;
          }, orElse: () => {});
          if (matched.isNotEmpty) {
            final dn =
                matched['DisplayName']?.toString() ??
                matched['Name']?.toString();
            if (dn != null && dn.isNotEmpty) {
              userName = dn;
            }
          }
        }
      } catch (e) {
        debugPrint('ChatProvider: getLoggedInAgentInfo match agent error: $e');
      }
    }

    if (userId != null && userId.isNotEmpty && userId != '0') {
      return {
        'userId': userId,
        'userName': (userName != null && userName.isNotEmpty)
            ? userName
            : 'Agent',
      };
    }

    return null;
  }

  /// Set room IDs yang saat ini sedang dalam proses auto-assign agar tidak terjadi race condition
  final Set<String> _pendingAutoAssignRooms = {};

  /// Menugaskan agen secara otomatis jika percakapan masih Unassigned saat human agent membalas
  Future<bool> autoAssignIfUnassigned(
    String roomId, {
    String chId = '',
    String ctId = '',
  }) async {
    if (roomId.isEmpty || roomId == '0' || roomId == 'null') return false;
    if (_pendingAutoAssignRooms.contains(roomId)) {
      debugPrint(
        'ChatProvider: [AutoAssign] Room $roomId sedang diproses, skip duplicate call.',
      );
      return false;
    }

    final cleanNumeric = roomId.replaceAll(RegExp(r'[^0-9]'), '');

    // 1. Cek apakah percakapan memang belum di-assign (Kondisi B: jangan timpa agent yang sudah ada)
    ChatModel? targetChat;
    for (final c in [..._chats, ..._allMasterChats]) {
      if (c.id == roomId ||
          c.contactId == roomId ||
          (cleanNumeric.isNotEmpty &&
              c.id.replaceAll(RegExp(r'[^0-9]'), '') == cleanNumeric)) {
        targetChat = c;
        break;
      }
    }

    if (targetChat != null) {
      // Jika sudah Assigned ke suatu agen, jangan timpa!
      final statusLower = targetChat.status.toLowerCase();
      final agentLower = targetChat.agentName.trim().toLowerCase();
      final isAlreadyAssigned =
          (statusLower == 'assigned' || targetChat.status == '2') &&
          agentLower.isNotEmpty &&
          agentLower != 'unassigned';
      if (isAlreadyAssigned) {
        debugPrint(
          'ChatProvider: [AutoAssign] Percakapan $roomId sudah ditugaskan ke ${targetChat.agentName}. Lewati auto-assign.',
        );
        return false;
      }

      // Jangan pernah ubah status jika percakapan sudah Resolved atau Archived
      if (statusLower == 'resolved' ||
          statusLower == '3' ||
          targetChat.isArchived) {
        debugPrint(
          'ChatProvider: [AutoAssign] Percakapan $roomId berstatus Resolved/Archived. Lewati.',
        );
        return false;
      }
    }

    _pendingAutoAssignRooms.add(roomId);
    try {
      // 2. Dapatkan identitas autentikasi agen yang sedang login
      final agentInfo = await getLoggedInAgentInfo();
      if (agentInfo == null ||
          agentInfo['userId'] == null ||
          agentInfo['userId']!.isEmpty) {
        debugPrint(
          'ChatProvider: ⚠️ [AutoAssign] Identitas agent login tidak ditemukan, batalkan auto-assign.',
        );
        return false;
      }

      final agentId = agentInfo['userId']!;
      final agentName = agentInfo['userName'] ?? 'Agent';

      debugPrint(
        'ChatProvider: 🚀 [AutoAssign] Menugaskan room $roomId ke $agentName (UserId: $agentId)...',
      );

      // 3. Jalankan assignAgent yang akan mengupdate backend, cache lokal, dan UI state
      final success = await assignAgent(
        roomId,
        agentId,
        agentName,
        chId: chId.isNotEmpty ? chId : (targetChat?.chId ?? ''),
        ctId: ctId.isNotEmpty ? ctId : (targetChat?.contactId ?? ''),
      );

      if (success) {
        debugPrint(
          'ChatProvider: ✅ [AutoAssign] Sukses auto-assign room $roomId ke $agentName!',
        );
      } else {
        debugPrint(
          'ChatProvider: ❌ [AutoAssign] Gagal auto-assign room $roomId.',
        );
      }
      return success;
    } catch (e) {
      debugPrint('ChatProvider: ❌ [AutoAssign] Exception: $e');
      return false;
    } finally {
      _pendingAutoAssignRooms.remove(roomId);
    }
  }

  Future<bool> assignAgent(
    String contactId,
    String agentId,
    String agentName, {
    String chId = '',
    String ctId = '',
  }) async {
    _detailRoomCache.remove(contactId);
    _savedAgentNames[contactId] = agentName;
    final cleanNumeric = contactId.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanNumeric.isNotEmpty) {
      _savedAgentNames[cleanNumeric] = agentName;
    }
    _saveSavedAgentNames();

    final response = await _chatService.addAgentToConversation(
      contactId,
      agentId,
      agentName,
      chId: chId,
      ctId: ctId,
    );
    if (!response.isError) {
      // Update local state immediately di _chats dan _allMasterChats
      updateChatStatus(contactId, 'Assigned', agentName: agentName);
      return true;
    }
    _error = response.error;
    notifyListeners();
    return false;
  }

  Future<bool> removeAgent(String contactId) async {
    // Optimistic update lokal: langsung hapus cache agent dan kosongkan nama
    // agent di memori/disk, lalu update state chat menjadi Unassigned seketika.
    _detailRoomCache.remove(contactId);
    _savedAgentNames[contactId] = "";
    final cleanNumeric = contactId.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanNumeric.isNotEmpty) {
      _savedAgentNames[cleanNumeric] = "";
    }
    _saveSavedAgentNames();

    updateChatStatus(contactId, 'Unassigned', agentName: '');

    // Panggil API untuk menghapus agent di server (berjalan async, hasilnya
    // tidak memblokir UI karena perubahan lokal sudah diterapkan di atas).
    await _chatService.addAgentToConversation(contactId, "", "");
    return true;
  }

  // ===========================================================================
  // FUNNELS & TAGS LIST
  // ===========================================================================

  List<Map<String, dynamic>>? _cachedFunnels;
  List<Map<String, dynamic>>? _cachedTags;
  List<Map<String, dynamic>>?
  _cachedAgents; // untuk client-side HumanAgent filter
  List<Map<String, dynamic>>? _cachedLinks; // untuk client-side Link filter
  List<Map<String, dynamic>>?
  _cachedAccounts; // untuk channel type resolution (ChId → Code)

  // Map dari ChId (string) ke Channel Code (misal: '1' → 'WhatsApp')
  // Dibangun dari _cachedAccounts saat accounts di-fetch
  Map<String, String> _chIdToChannelCode = {};

  // Cache untuk dialog filter agar tidak load berulang kali
  ApiResponse<List<Map<String, dynamic>>>? _cachedChannelsResponse;
  ApiResponse<List<Map<String, dynamic>>>? _cachedContactsResponse;
  ApiResponse<List<Map<String, dynamic>>>? _cachedGroupsResponse;
  ApiResponse<List<Map<String, dynamic>>>? _cachedCampaignsResponse;
  ApiResponse<List<Map<String, dynamic>>>? _cachedPipelinesResponse;
  ApiResponse<List<Map<String, dynamic>>>? _cachedStagesResponse;
  ApiResponse<List<Map<String, dynamic>>>? _cachedDealsResponse;
  ApiResponse<List<Map<String, dynamic>>>? _cachedAccountsResponse;
  ApiResponse<List<Map<String, dynamic>>>? _cachedLinksResponse;

  Future<ApiResponse<List<Map<String, dynamic>>>> getChannelsResponse() async {
    if (_cachedChannelsResponse != null) return _cachedChannelsResponse!;
    _cachedChannelsResponse = await _chatService.getChannels();
    return _cachedChannelsResponse!;
  }

  Future<ApiResponse<List<Map<String, dynamic>>>> getContactsResponse({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedContactsResponse != null) {
      return _cachedContactsResponse!;
    }
    final res = await _chatService.getContacts();
    if (!res.isError && res.data != null) {
      // Pertahankan kontak lokal yang baru ditambahkan jika belum masuk ke server list
      if (_cachedContactsResponse?.data != null &&
          _cachedContactsResponse!.data!.isNotEmpty) {
        final serverIds = res.data!
            .map((c) => (c['Id'] ?? c['id'])?.toString())
            .where((id) => id != null && id.isNotEmpty)
            .toSet();
        final localOnly = _cachedContactsResponse!.data!.where((c) {
          final id = (c['Id'] ?? c['id'])?.toString();
          return id != null && !serverIds.contains(id);
        }).toList();
        if (localOnly.isNotEmpty) {
          res.data!.insertAll(0, localOnly);
        }
      }
      _cachedContactsResponse = res;
      _lastDirectorySyncSuccessAt = DateTime.now();
      _applyDirectoryContactNamesToChats();
    } else if (_cachedContactsResponse != null) {
      return _cachedContactsResponse!;
    } else {
      _cachedContactsResponse = res;
    }
    return _cachedContactsResponse!;
  }

  Future<ApiResponse<List<Map<String, dynamic>>>> getGroupsResponse({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedGroupsResponse != null)
      return _cachedGroupsResponse!;
    _cachedGroupsResponse = await _chatService.getGroups();
    return _cachedGroupsResponse!;
  }

  Future<ApiResponse<List<Map<String, dynamic>>>> getCampaignsResponse({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedCampaignsResponse != null)
      return _cachedCampaignsResponse!;
    _cachedCampaignsResponse = await _chatService.getCampaigns();
    return _cachedCampaignsResponse!;
  }

  Future<ApiResponse<Map<String, dynamic>>> getKanbanData(
    String pipelineId,
    String contactId,
  ) async {
    return await _chatService.getKanbanData(pipelineId, contactId);
  }

  Future<ApiResponse<List<Map<String, dynamic>>>> getPipelinesResponse({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedPipelinesResponse != null)
      return _cachedPipelinesResponse!;
    _cachedPipelinesResponse = await _chatService.getPipelines();
    return _cachedPipelinesResponse!;
  }

  Future<ApiResponse<List<Map<String, dynamic>>>> getStagesResponse({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedStagesResponse != null)
      return _cachedStagesResponse!;
    _cachedStagesResponse = await _chatService.getStages();
    return _cachedStagesResponse!;
  }

  Future<ApiResponse<List<Map<String, dynamic>>>> getDealsResponse({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedDealsResponse != null)
      return _cachedDealsResponse!;
    _cachedDealsResponse = await _chatService.getDeals();
    return _cachedDealsResponse!;
  }

  Future<ApiResponse<List<Map<String, dynamic>>>> getAccountsResponse() async {
    if (_cachedAccountsResponse != null) return _cachedAccountsResponse!;
    _cachedAccountsResponse = await _chatService.getAccounts();

    // Build _chIdToChannelCode sekalian
    if (!_cachedAccountsResponse!.isError &&
        _cachedAccountsResponse!.data != null) {
      _cachedAccounts = _cachedAccountsResponse!.data;
      _chIdToChannelCode = {};
      for (final account in _cachedAccounts!) {
        final channelNum = account['Channel']?.toString();
        final code = account['Code']?.toString();
        final accId = account['Id']?.toString();
        if (code != null && code.isNotEmpty) {
          if (channelNum != null && channelNum.isNotEmpty)
            _chIdToChannelCode[channelNum] = code;
          if (accId != null && accId.isNotEmpty)
            _chIdToChannelCode.putIfAbsent(accId, () => code);
        }
      }
    }

    return _cachedAccountsResponse!;
  }

  Future<ApiResponse<List<Map<String, dynamic>>>> getLinksResponse({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedLinksResponse != null) {
      return _cachedLinksResponse!;
    }
    final res = await _chatService.getLinks();
    if (!res.isError && res.data != null) {
      _cachedLinksResponse = res;
      _cachedLinks = res.data;
      _lastDirectorySyncSuccessAt = DateTime.now();
      _applyDirectoryContactNamesToChats();
    } else if (_cachedLinksResponse == null) {
      _cachedLinksResponse = res;
    }

    return _cachedLinksResponse!;
  }

  Future<List<Map<String, dynamic>>?> getFunnels({
    bool forceRefresh = false,
  }) async {
    if (_cachedFunnels != null && !forceRefresh) return _cachedFunnels;
    final response = await _chatService.getFunnels();
    if (!response.isError && response.data != null) {
      final serverFunnels = List<Map<String, dynamic>>.from(response.data!);
      // Gabungkan dengan funnel lokal yang baru dibuat agar tidak hilang jika server response belum ter-update
      if (_cachedFunnels != null) {
        for (final local in _cachedFunnels!) {
          final localId = local['Id']?.toString() ?? '';
          final localName = (local['Name'] ?? local['Nm'])?.toString() ?? '';
          final exists = serverFunnels.any(
            (sf) =>
                sf['Id']?.toString() == localId ||
                (sf['Name'] ?? sf['Nm'])?.toString().toLowerCase() ==
                    localName.toLowerCase(),
          );
          if (!exists && localId.isNotEmpty && localName.isNotEmpty) {
            serverFunnels.add(local);
          }
        }
      }
      _cachedFunnels = serverFunnels;
      notifyListeners();
      return _cachedFunnels;
    }
    _error = response.error;
    return _cachedFunnels;
  }

  /// Tambahkan method helper untuk mendaftarkan funnel baru ke cache provider
  void registerNewFunnel({required String id, required String name}) {
    if (_cachedFunnels == null) {
      _cachedFunnels = [];
    }
    final exists = _cachedFunnels!.any(
      (f) =>
          f['Id']?.toString() == id ||
          (f['Name'] ?? f['Nm'])?.toString().toLowerCase() ==
              name.toLowerCase(),
    );
    if (!exists) {
      _cachedFunnels!.add({'Id': id, 'Name': name, 'Nm': name});
      notifyListeners();
    }
  }

  Future<List<Map<String, dynamic>>?> getTags({
    bool forceRefresh = false,
  }) async {
    if (_cachedTags != null && !forceRefresh) return _cachedTags;
    final response = await _chatService.getTags();
    if (!response.isError && response.data != null) {
      _cachedTags = response.data;
      return _cachedTags;
    }
    _error = response.error;
    return null;
  }

  /// Fetch dan cache list of Accounts.
  /// Membangun _chIdToChannelCode map untuk resolusi channel type.
  Future<List<Map<String, dynamic>>?> getCachedAccounts({
    bool forceRefresh = false,
  }) async {
    if (_cachedAccounts != null && !forceRefresh) return _cachedAccounts;
    final response = await _chatService.getAccounts();
    if (!response.isError && response.data != null) {
      _cachedAccounts = response.data;
      // Build map: Channel (angka) → Code (nama platform)
      // Contoh: {"1": "WhatsApp", "2": "Telegram", "1505": "TokopediaCom"}
      _chIdToChannelCode = {};
      for (final account in _cachedAccounts!) {
        final channelNum = account['Channel']?.toString();
        final code = account['Code']?.toString();
        if (channelNum != null &&
            channelNum.isNotEmpty &&
            code != null &&
            code.isNotEmpty) {
          _chIdToChannelCode[channelNum] = code;
        }
        // Juga map dari account Id ke code (untuk jaga-jaga jika ChId = AccId)
        final accId = account['Id']?.toString();
        if (accId != null &&
            accId.isNotEmpty &&
            code != null &&
            code.isNotEmpty) {
          _chIdToChannelCode.putIfAbsent(accId, () => code);
        }
      }
      debugPrint('ChatProvider: _chIdToChannelCode = $_chIdToChannelCode');
      notifyListeners();
      return _cachedAccounts;
    }
    debugPrint('ChatProvider: getCachedAccounts soft-fail: ${response.error}');
    return null;
  }

  /// Mencocokkan percakapan (ChatModel) ke akun yang sesuai dari API Account/List
  Map<String, dynamic>? getAccountForChat(ChatModel chat) {
    final accounts = _cachedAccounts ?? _chatService.cachedAccounts;
    if (accounts == null || accounts.isEmpty) return null;

    final rawAccountId = chat.accountId.trim();
    if (rawAccountId.isNotEmpty &&
        rawAccountId != '0' &&
        rawAccountId != 'null') {
      final matchById = accounts.where((acc) {
        final id = (acc['Id'] ?? acc['id'] ?? acc['AccountId'] ?? acc['acc_id'])
            ?.toString()
            .trim();
        return id != null && id.isNotEmpty && id == rawAccountId;
      }).firstOrNull;
      if (matchById != null) return matchById;
    }

    final cleanChName = chat.channelName.trim().toLowerCase();
    if (cleanChName.isNotEmpty && cleanChName != 'not found') {
      final matchByName = accounts.where((acc) {
        final candidates = [
          acc['Name'],
          acc['Nm'],
          acc['AccountName'],
          acc['account_name'],
          acc['Account'],
          acc['Username'],
          acc['DisplayName'],
          acc['Phone'],
          acc['PhoneNumber'],
        ];
        for (final cand in candidates) {
          final s = cand?.toString().trim().toLowerCase();
          if (s != null && s.isNotEmpty && s == cleanChName) return true;
        }
        return false;
      }).firstOrNull;
      if (matchByName != null) return matchByName;
    }

    final cleanChId = chat.chId.trim();
    if (cleanChId.isNotEmpty && cleanChId != '0' && cleanChId != 'null') {
      final matchingByChannel = accounts.where((acc) {
        final ch = (acc['Channel'] ?? acc['ChId'] ?? acc['channel'])
            ?.toString()
            .trim();
        return ch != null && ch == cleanChId;
      }).toList();
      if (matchingByChannel.length == 1) {
        return matchingByChannel.first;
      }
    }

    if (accounts.length == 1) {
      return accounts.first;
    }

    return null;
  }

  /// Mengecek apakah teks NoteCondition mengindikasikan akun terhubung (connected).
  /// Pengecekan case-insensitive dan mendeteksi kondisi diskoneksi (disconnect / not connected).
  static bool checkNoteConditionIsConnected(String? noteCondition) {
    if (noteCondition == null) return false;
    final note = noteCondition.trim().toLowerCase();
    if (note.isEmpty) return false;
    // Jika mengandung kata pemutus seperti 'disconnect' atau 'not connect' -> tidak connected
    if (note.contains('disconnect') ||
        note.contains('not connect') ||
        note.contains('unconnect')) {
      return false;
    }
    return note.contains('connected');
  }

  /// Mengambil nilai NoteCondition akun untuk sebuah percakapan (ChatModel).
  String? getAccountNoteCondition(ChatModel chat) {
    if (chat.accountNoteCondition != null &&
        chat.accountNoteCondition!.isNotEmpty) {
      return chat.accountNoteCondition;
    }
    final acc = getAccountForChat(chat);
    if (acc == null) return null;
    final note =
        acc['NoteCondition'] ??
        acc['noteCondition'] ??
        acc['Note_Condition'] ??
        acc['note_condition'];
    return note?.toString();
  }

  /// Menentukan apakah akun percakapan berstatus connected berdasarkan kolom NoteCondition API Account/List.
  /// - Jika NoteCondition mengandung 'connected' (case-insensitive) -> true (warna normal)
  /// - Jika NoteCondition tidak mengandung 'connected' -> false (warna merah)
  /// - Jika data akun belum tersedia / sedang dimuat -> true (tampilan aman / normal)
  bool isAccountConnected(ChatModel chat) {
    // 1. Cek langsung jika ChatModel sudah memiliki noteCondition dari API Chatrooms/List
    if (chat.accountNoteCondition != null &&
        chat.accountNoteCondition!.isNotEmpty) {
      return checkNoteConditionIsConnected(chat.accountNoteCondition);
    }

    // 2. Cek via cached accounts dari Account/List API
    final accounts = _cachedAccounts ?? _chatService.cachedAccounts;
    // Aturan 5: Jika data akun belum tersedia atau proses pemuatan masih berlangsung,
    // pertahankan tampilan sementara yang aman (normal)
    if (accounts == null || accounts.isEmpty) {
      return true;
    }

    final acc = getAccountForChat(chat);
    // Jika tidak dapat dicocokkan ke akun spesifik mana pun, tetap tampilkan normal (aman)
    if (acc == null) {
      return true;
    }

    final note =
        acc['NoteCondition'] ??
        acc['noteCondition'] ??
        acc['Note_Condition'] ??
        acc['note_condition'];

    if (note == null || note.toString().trim().isEmpty) {
      return false;
    }

    return checkNoteConditionIsConnected(note.toString());
  }

  /// Resolves ChId → Channel Code menggunakan [_chIdToChannelCode].
  /// Misal: '1' → 'WhatsApp', '2' → 'Telegram'
  String _resolveChannelCode(String chId) {
    return _chIdToChannelCode[chId] ?? '';
  }

  /// Fetch dan cache list of Agents.
  /// Digunakan untuk client-side HumanAgent filter (Jalur 2) — ID-to-name resolution.
  Future<List<Map<String, dynamic>>?> getCachedAgents({
    bool forceRefresh = false,
  }) async {
    if (_cachedAgents != null && !forceRefresh) return _cachedAgents;
    final response = await _chatService.getAgents();
    if (!response.isError && response.data != null) {
      _cachedAgents = response.data;
      return _cachedAgents;
    }
    // Soft-fail: agents bersifat opsional untuk filtering, jangan propagate error
    debugPrint('ChatProvider: getCachedAgents soft-fail: ${response.error}');
    return null;
  }

  /// Fetch dan cache list of Links.
  /// Digunakan untuk client-side Link filter (Jalur 2) — ID-to-name resolution.
  Future<List<Map<String, dynamic>>?> getCachedLinks({
    bool forceRefresh = false,
  }) async {
    if (_cachedLinks != null && !forceRefresh) return _cachedLinks;
    final response = await _chatService.getLinks();
    if (!response.isError && response.data != null) {
      _cachedLinks = response.data;
      _lastDirectorySyncSuccessAt = DateTime.now();
      _applyDirectoryContactNamesToChats();
      return _cachedLinks;
    }
    // Soft-fail: links bersifat opsional untuk filtering, jangan propagate error
    debugPrint('ChatProvider: getCachedLinks soft-fail: ${response.error}');
    return null;
  }

  // ── ID-to-Name Resolvers (untuk Jalur 2 client-side filtering) ─────────────

  /// Memperbaiki ID dan status chat dummy dengan ID asli dari server
  void repairChatState(String oldId, String newRoomId, {String? newStatus}) {
    final index = _chats.indexWhere((c) => c.id == oldId);
    if (index != -1) {
      if (newStatus != null) {
        _chats[index] = _chats[index].copyWith(
          id: newRoomId,
          status: newStatus,
        );
      } else {
        _chats[index] = _chats[index].copyWith(id: newRoomId);
      }
      notifyListeners();
      debugPrint(
        'ChatProvider: 🛠️ Repaired dummy chat state (ID: $oldId -> $newRoomId, Status: $newStatus)',
      );
    }
  }

  ///Memperbarui State Chat di memori agar sinkron dengan yang ada di DetailPage
  void updateLocalChat(ChatModel updatedChat) {
    bool changed = false;
    final index = _chats.indexWhere(
      (c) =>
          c.id == updatedChat.id ||
          (c.id.isEmpty && c.contactId == updatedChat.contactId),
    );
    if (index != -1) {
      _chats[index] = updatedChat;
      changed = true;
    }
    final masterIndex = _allMasterChats.indexWhere(
      (c) =>
          c.id == updatedChat.id ||
          (c.id.isEmpty && c.contactId == updatedChat.contactId),
    );
    if (masterIndex != -1) {
      _allMasterChats[masterIndex] = updatedChat;
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  /// Resolves Funnel ID → display name menggunakan [_cachedFunnels].
  /// Returns null jika tidak ditemukan (caller harus fallback ke raw value).
  String? _resolveFunnelName(String id) {
    if (_cachedFunnels == null) return null;
    final matched = _cachedFunnels!.firstWhere(
      (f) => f['Id']?.toString() == id,
      orElse: () => <String, dynamic>{},
    );
    return matched['Name']?.toString() ?? matched['Nm']?.toString();
  }

  /// Resolves Tag ID → display name menggunakan [_cachedTags].
  String? _resolveTagName(String id) {
    if (_cachedTags == null) return null;
    final matched = _cachedTags!.firstWhere(
      (t) => t['Id']?.toString() == id,
      orElse: () => <String, dynamic>{},
    );
    return matched['Name']?.toString() ?? matched['Nm']?.toString();
  }

  /// Mencari percakapan aktif yang BELUM selesai (belum Resolved) untuk kontak / link / grup / nomor tertentu.
  /// Digunakan pada fitur Tambah Percakapan Baru agar tidak membuat ruang duplikat
  /// dan langsung menggunakan serta membuka percakapan sebelumnya jika belum resolved.
  ChatModel? findExistingUnresolvedChat({
    String? contactId,
    String? linkId,
    String? phone,
    String? senderName,
    String? groupId,
    String? groupName,
    bool isGroup = false,
    String? channelId,
    String? accountId,
  }) {
    // Kumpulkan seluruh data percakapan dari _chats dan _allMasterChats
    final Set<String> seenIds = {};
    final List<ChatModel> candidatePool = [];
    for (final c in [..._chats, ..._allMasterChats]) {
      if (c.id.isNotEmpty && seenIds.add(c.id)) {
        candidatePool.add(c);
      }
    }

    // Normalisasi input
    final cleanContactId = contactId?.trim();
    final cleanLinkId = linkId?.trim();
    final cleanPhone = phone != null ? _normalizePhoneDigits(phone) : null;
    final cleanSenderName = senderName?.toLowerCase().trim();
    final cleanGroupId = groupId?.trim();
    final cleanGroupName = groupName?.toLowerCase().trim();
    final cleanChId = channelId?.trim();
    final cleanAccId = accountId?.trim();

    ChatModel? bestMatch;
    int bestScore = 0;

    for (final c in candidatePool) {
      if (c.isArchived) continue;

      // Cek apakah chat sudah berstatus Resolved / Selesai
      final statusLower = c.status.toLowerCase().trim();
      final isResolved =
          statusLower == 'resolved' ||
          c.status == '3' ||
          statusLower == 'selesai';
      if (isResolved) continue; // HANYA gunakan percakapan yang BELUM resolved!

      if (isGroup) {
        if (!c.isGroup) continue;
        bool grpMatch = false;
        if (cleanGroupId != null &&
            cleanGroupId.isNotEmpty &&
            cleanGroupId != '0') {
          if (c.groupId == cleanGroupId || c.id == cleanGroupId) {
            grpMatch = true;
          }
        }
        if (!grpMatch && cleanGroupName != null && cleanGroupName.isNotEmpty) {
          if (c.groupName.toLowerCase().trim() == cleanGroupName ||
              c.sender.toLowerCase().trim() == cleanGroupName) {
            grpMatch = true;
          }
        }
        if (grpMatch) {
          int score = 20;
          if (cleanChId != null &&
              cleanChId.isNotEmpty &&
              c.chId == cleanChId) {
            score += 5;
          }
          if (cleanAccId != null &&
              cleanAccId.isNotEmpty &&
              cleanAccId != '0' &&
              c.accountId == cleanAccId) {
            score += 5;
          }
          if (score > bestScore) {
            bestScore = score;
            bestMatch = c;
          }
        }
      } else {
        if (c.isGroup) continue;

        int score = 0;

        // 1. Pencocokan Link ID
        if (cleanLinkId != null &&
            cleanLinkId.isNotEmpty &&
            cleanLinkId != '0') {
          if (c.link == cleanLinkId) {
            score += 50;
          }
        }

        // 2. Pencocokan Contact ID (CtId / CtRealId)
        if (cleanContactId != null &&
            cleanContactId.isNotEmpty &&
            cleanContactId != '0') {
          if (c.contactId == cleanContactId || c.ctRealId == cleanContactId) {
            score += 40;
          }
        }

        // 3. Pencocokan Nomor Telepon / IDEXT (dinormalisasi 08... <-> 628...)
        if (cleanPhone != null && cleanPhone.isNotEmpty) {
          final cPhone = _normalizePhoneDigits(c.ctRealId);
          final cIdExt = _normalizePhoneDigits(c.idExt);
          final cExtId = _normalizePhoneDigits(c.extId);
          final cLink = _normalizePhoneDigits(c.link);
          final cCtId = _normalizePhoneDigits(c.contactId);
          if ((cPhone.isNotEmpty && cPhone == cleanPhone) ||
              (cIdExt.isNotEmpty && cIdExt == cleanPhone) ||
              (cExtId.isNotEmpty && cExtId == cleanPhone) ||
              (cLink.isNotEmpty && cLink == cleanPhone) ||
              (cCtId.isNotEmpty && cCtId == cleanPhone)) {
            score += 30;
          }
        }

        // 4. Pencocokan Nama Pengirim / Kontak
        if (cleanSenderName != null && cleanSenderName.isNotEmpty) {
          if (c.sender.toLowerCase().trim() == cleanSenderName) {
            score += 15;
          }
        }

        if (score > 0) {
          // Bonus jika Channel dan Akun juga sesuai
          if (cleanChId != null &&
              cleanChId.isNotEmpty &&
              c.chId == cleanChId) {
            score += 5;
          }
          if (cleanAccId != null &&
              cleanAccId.isNotEmpty &&
              cleanAccId != '0' &&
              c.accountId == cleanAccId) {
            score += 5;
          }

          if (score > bestScore) {
            bestScore = score;
            bestMatch = c;
          }
        }
      }
    }

    return bestMatch;
  }

  @override
  void dispose() {
    _notifyDebounce?.cancel();
    _saveReadDebounce?.cancel();
    _savePinnedDebounce?.cancel();
    _saveArchivedDebounce?.cancel();
    _tabFetchDebounce?.cancel();
    _signalRRefreshTimer?.cancel();
    _isDisposed = true;
    super.dispose();
  }
}
