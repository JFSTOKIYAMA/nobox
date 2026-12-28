import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:dio/dio.dart';
import '../../../core/services/api_client.dart';
import '../../../core/app_config.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart' hide Config;
import '../../../core/model/message.dart';
import '../../../core/model/api_response.dart';
import '../../../core/services/chat_service.dart';
import '../../../core/services/forward_message_helper.dart';
import '../../../core/services/signalr_service.dart';
import '../../../core/model/message_request.dart';
import '../../../core/providers/chat_status_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../../../core/model/quick_reply_model.dart';

import '../../../core/providers/chat_settings_provider.dart';
import '../../../core/utils/date_time_helper.dart';
import '../../../core/utils/image_compress_helper.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/chat_provider.dart';
import '../../../core/providers/locale_provider.dart';
import '../../widgets/authenticated_avatar.dart';
import '../../widgets/forward_target_dialog.dart';
import 'contact_info_page.dart';
import 'starred_messages_page.dart';
import 'location_picker_page.dart';
import '../../widgets/add_agent_dialog.dart';
import '../../widgets/channel_icon.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../../core/services/push_notification_service.dart';
import '../../widgets/message_bubble_widget.dart';
import '../../widgets/voice_recording_bottom_sheet.dart';
import '../../widgets/message_shimmer_widget.dart';
import 'file_preview_screen.dart';
import '../media/image_viewer_screen.dart';
import '../media/video_player_screen.dart';
import '../media/media_gallery_viewer_screen.dart';
import '../../../core/services/share_service.dart';

// =====================================================================
// FITUR: Halaman Detail Chat (Room)
// FILE: lib/presentation/screens/chat/chat_detail_page.dart
// FUNGSI: Halaman utama ruang obrolan dengan seseorang. Menangani pesan real-time
//         via SignalR, REST API, attachment media, input bar, dan daftar pesan.
//
// ── DIREKTORI KATA KUNCI & RENTANG BARIS FITUR ────────────────────────
// 1. [HEADER (APPBAR)]
//    - Baris ~4410 - 4550 : [KATA KUNCI: Status AppBar | Blocked | Resolved]
//    - Baris ~4465 - 4550 : [KATA KUNCI: Menu Titik Tiga | Add Agent | Mark Resolved]
//    - Baris ~4560 - 4610 : [KATA KUNCI: Archived AppBar | Chat Arsip | Restore Chat]
//    - Baris ~4610 - 4750 : [KATA KUNCI: Normal AppBar | Header Chat Utama | Avatar]
//    - Baris ~4800 - 4950 : [KATA KUNCI: Selection AppBar | Mode Seleksi Pesan | Multi Select]
//
// 2. [DAFTAR PESAN (MESSAGE LIST)]
//    - Baris ~4040 - 4110 : [KATA KUNCI: Scroll Ke Bawah | Scroll To Bottom | Unread Badge]
//    - Baris ~5170 - 5330 : [KATA KUNCI: Message List | Daftar Pesan | ListView Pesan | Bubble]
//    - Baris ~5340 - 5390 : [KATA KUNCI: Status Divider | Pembatas Status Chat | Resolved Divider]
//    - Baris ~5395 - 5450 : [KATA KUNCI: Date Separator | Pembatas Tanggal | Hari Ini]
//
// 3. [INPUT BAR DI BAWAH]
//    - Baris ~610  - 750  : [KATA KUNCI: Quick Reply List | Template Balasan Cepat]
//    - Baris ~6485 - 6595 : [KATA KUNCI: Input Bar | Kolom Chat | TextField Pesan | Send Button]
//    - Baris ~6600 - 6695 : [KATA KUNCI: Attachment Panel | Panel Lampiran | Menu Media]
//    - Baris ~6700 - 6780 : [KATA KUNCI: Emoji Picker | Keyboard Emoji | Emoticon]
//    - Baris ~6795 - 6850 : [KATA KUNCI: Reply Preview | Balas Pesan | Pratinjau Balasan]
//
// 4. [FITUR INTERAKSI PESAN]
//    - Baris ~2665 - 2755 : [KATA KUNCI: Kirim Pesan Teks | Send Message]
//    - Baris ~2880 - 2975 : [KATA KUNCI: Kamera | Camera Picker | Ambil Foto]
//    - Baris ~2980 - 3220 : [KATA KUNCI: Video | Video Picker | Kirim Video]
//    - Baris ~3225 - 3350 : [KATA KUNCI: Dokumen | File Picker | Kirim Dokumen | PDF]
//    - Baris ~3360 - 3450 : [KATA KUNCI: Lokasi | Share Location | Google Maps]
//    - Baris ~3460 - 3550 : [KATA KUNCI: Foto | Galeri | Kirim Gambar | Image Picker]
//    - Baris ~3790 - 3860 : [KATA KUNCI: Voice Note | Rekam Suara | Audio Recorder]
//    - Baris ~4885 - 4950 : [KATA KUNCI: Hapus Pesan | Delete Message | Dialog Hapus]
//    - Baris ~5560 - 5645 : [KATA KUNCI: Opsi Pesan | Message Options | Star | Salin]
//    - Baris ~5650 - 5840 : [KATA KUNCI: Teruskan Pesan | Forward Message | Dialog Teruskan]
// =====================================================================

class ChatDetailPage extends StatefulWidget {
  final ChatModel? chat;
  final bool isReadOnly;
  const ChatDetailPage({super.key, this.chat, this.isReadOnly = false});

  @override
  State<ChatDetailPage> createState() => _ChatDetailPageState();
}

// Helper class untuk local cache pesan yang belum dikonfirmasi server
class _CachedSentMessage {
  final Message message;
  final DateTime addedAt;
  _CachedSentMessage(this.message, this.addedAt);

  Map<String, dynamic> toMap() => {
    'message': message.toMap(),
    'addedAt': addedAt.toIso8601String(),
  };

  factory _CachedSentMessage.fromMap(Map<String, dynamic> map) {
    return _CachedSentMessage(
      Message.fromMap(Map<String, dynamic>.from(map['message'] as Map)),
      DateTime.tryParse(map['addedAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}

class _ChatDetailPageState extends State<ChatDetailPage> {
  late ChatModel chat;
  final TextEditingController _messageController = TextEditingController();
  final ChatService _chatService = ChatService();

  bool get _isTelegramChat =>
      chat.chId == '2' ||
      chat.channelType.toLowerCase().contains('telegram') ||
      chat.channelName.toLowerCase().contains('telegram');

  void _showTopToast(String message, {bool isError = false}) {
    if (!mounted) return;
    final overlay = Overlay.of(context);
    late OverlayEntry entry;
    bool isRemoved = false;

    void removeToast() {
      if (!isRemoved) {
        isRemoved = true;
        try {
          entry.remove();
        } catch (_) {}
      }
    }

    entry = OverlayEntry(
      builder: (context) {
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          builder: (context, val, child) {
            return Positioned(
              top: MediaQuery.of(context).padding.top + 12 + (val * 8) - 8,
              left: 0,
              right: 0,
              child: Opacity(
                opacity: val.clamp(0.0, 1.0),
                child: Center(
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 24),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: isError
                            ? const Color(0xFFE53935)
                            : const Color(0xFF2B2D30),
                        borderRadius: BorderRadius.circular(30),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.15),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isError ? Icons.error_outline : Icons.check_circle,
                            color: isError
                                ? Colors.white
                                : const Color(0xFF4CAF50),
                            size: 17,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              message,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    try {
      overlay.insert(entry);
      Future.delayed(const Duration(milliseconds: 2200), () {
        removeToast();
      });
    } catch (_) {}
  }

  // *** LOCAL SENT CACHE ***
  // Menyimpan pesan yang sudah dikirim tapi belum dikonfirmasi server.
  // Bertahan selama app berjalan (static). Dibersihkan setelah 2 jam atau dikonfirmasi AckPolling.
  static final Map<String, List<_CachedSentMessage>> _localSentCache = {};

  String _prefsTenantScope() {
    final t = (ChatService.globalTenantId ?? _chatService.currentTenantId ?? '')
        .trim();
    return (t.isNotEmpty && t != 'null' && t != '0') ? t : '';
  }

  String _scopedPrefsKey(String baseKey) {
    final scope = _prefsTenantScope();
    return scope.isEmpty ? baseKey : '${baseKey}_$scope';
  }

  /// Key cache pesan lokal yang terisolasi per tenant agar pesan tenant lama
  /// tidak pernah muncul di room dengan ID sama pada tenant lain.
  String get _localSentKey {
    final scope = _prefsTenantScope();
    return scope.isEmpty ? chat.id : '${scope}_${chat.id}';
  }

  // FITUR: State Pesan Utama
  // FUNGSI: Menyimpan data daftar pesan (_messages) dan state loading saat memuat histori.
  List<Message> _messages = [];

  Set<String> _getPersistenceKeys() {
    final keys = <String>{};
    // ANTI-BLEED: Persistence HANYA boleh di-scope ke chat.id aktif.
    // JANGAN PERNAH fallback ke contactId/ctRealId/link/sender/nomor telepon,
    // karena satu kontak bisa memiliki banyak percakapan (misal percakapan lama
    // yang diarsipkan dan percakapan baru yang aktif). Fallback ke contactId akan
    // membocorkan cache pesan percakapan lama ke room baru.
    if (chat.id.isNotEmpty && chat.id != 'null' && chat.id != '0') {
      final scoped = _localSentKey;
      keys.add(scoped);
      return keys;
    }
    // Room baru yang belum memiliki id valid: JANGAN restore/simpan cache lama.
    // Biarkan list pesan tetap kosong hingga id room terbentuk.
    return keys;
  }

  Timer? _savePersistentDebounce;

  void _savePersistentMessages() {
    _savePersistentDebounce?.cancel();
    _savePersistentDebounce = Timer(const Duration(milliseconds: 600), () async {
      try {
        final prefs = await SharedPreferences.getInstance();

        // FIX: Batasi pesan yang disimpan secara lokal maksimal 50 pesan terakhir
        // Menggunakan debounce agar tidak membekukan UI thread saat pesan masuk secara cepat
        final int maxPersistent = 50;
        final List<Message> messagesToSave = _messages.length > maxPersistent
            ? _messages.sublist(_messages.length - maxPersistent)
            : _messages;

        final List<Map<String, dynamic>> mapList = messagesToSave
            .map((m) => m.toMap())
            .toList();
        final jsonStr = jsonEncode(mapList);
        final keys = _getPersistenceKeys();

        for (final key in keys) {
          await prefs.setString('persist_msgs_$key', jsonStr);
          await prefs.setStringList(
            'deleted_ids_$key',
            _deletedMessageIds.toList(),
          );
          await prefs.setStringList(
            'edited_ids_$key',
            _editedMessageIds.toList(),
          );
        }

        // Bersihkan cache legacy yang sempat tersimpan menggunakan contactId / phoneOnly
        // agar tidak membocorkan pesan lama ke percakapan lain
        if (chat.id.isNotEmpty && chat.id != 'null' && chat.id != '0') {
          if (chat.contactId.isNotEmpty && chat.contactId != chat.id) {
            await prefs.remove('persist_msgs_${chat.contactId}');
            await prefs.remove('sent_cache_${chat.contactId}');
          }
          final phoneOnly = chat.sender.replaceAll(RegExp(r'[^0-9]'), '');
          if (phoneOnly.isNotEmpty && phoneOnly != chat.id) {
            await prefs.remove('persist_msgs_$phoneOnly');
            await prefs.remove('sent_cache_$phoneOnly');
          }
        }

        final cacheList = (_localSentCache[_localSentKey] ?? [])
            .map((c) => c.toMap())
            .toList();
        if (cacheList.isNotEmpty) {
          final cacheJsonStr = jsonEncode(cacheList);
          for (final key in keys) {
            await prefs.setString('sent_cache_$key', cacheJsonStr);
          }
        } else {
          for (final key in keys) {
            await prefs.remove('sent_cache_$key');
          }
        }
      } catch (e) {
        debugPrint('ChatDetail: ❌ Error saving persistent messages: $e');
      }
    });
  }

  Set<String> _serverIdentityTokens({String? id, String? idAlias}) {
    final tokens = <String>{};
    void add(String? value) {
      if (value == null) return;
      final s = value.trim();
      if (s.isEmpty || s == '0' || s == 'null' || s.startsWith('temp_')) {
        return;
      }
      tokens.add(s);
      if (s.contains('_')) {
        final suffix = s.split('_').last;
        if (suffix.isNotEmpty && suffix != '0' && suffix != 'null') {
          tokens.add(suffix);
        }
      }
    }

    add(id);
    add(idAlias);
    return tokens;
  }

  bool _sharesServerIdentityValues(
    Message existing, {
    String? id,
    String? idAlias,
    String? editTargetId,
  }) {
    final existingTokens = _serverIdentityTokens(
      id: existing.id,
      idAlias: existing.idAlias,
    );
    final incomingTokens = _serverIdentityTokens(id: id, idAlias: idAlias);
    if (incomingTokens.any(existingTokens.contains)) return true;

    final target = editTargetId?.trim();
    if (target != null &&
        target.isNotEmpty &&
        target != '0' &&
        target != 'null' &&
        existingTokens.contains(target)) {
      return true;
    }
    final existingTarget = existing.editTargetId?.trim();
    if (existingTarget != null &&
        existingTarget.isNotEmpty &&
        incomingTokens.contains(existingTarget)) {
      return true;
    }
    return false;
  }

  bool _sharesServerIdentity(Message existing, Message incoming) {
    return _sharesServerIdentityValues(
      existing,
      id: incoming.id,
      idAlias: incoming.idAlias,
      editTargetId: incoming.editTargetId,
    );
  }

  bool _isRecentlyLocallyEditedContent(String content) {
    final norm = content.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (norm.isEmpty) return false;
    final editedAt = _recentlyEditedTexts[norm];
    return editedAt != null &&
        DateTime.now().difference(editedAt).inSeconds <= 15;
  }

  /// Perubahan teks bermakna dari server untuk pesan yang sudah ada dengan
  /// identitas server yang sama dianggap sebagai edit in-place.
  bool _isMeaningfulServerEdit({
    required Message existing,
    required String incomingContent,
    required bool sameServerIdentity,
  }) {
    return Message.isMeaningfulServerEdit(
      existingContent: existing.content,
      incomingContent: incomingContent,
      sameServerIdentity: sameServerIdentity,
      existingIsEdited: existing.isEdited,
      recentlyLocallyEdited: _isRecentlyLocallyEditedContent(
        existing.content,
      ),
    );
  }

  /// Hapus bubble sementara dari TerimaSubSpv (temp_sub_) bila pesan resmi
  /// dengan konten sama sudah ada, agar edit atau balasan Web Nobox AI
  /// tidak menyisakan bubble Customer duplikat.
  void _removeDuplicateTempSubBubbles() {
    if (_messages.isEmpty) return;
    String norm(String content) =>
        content.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final confirmedContents = <String>{};
    for (final m in _messages) {
      if (m.id.startsWith('temp_sub_') || m.id.isEmpty) continue;
      final n = norm(m.content);
      if (n.isNotEmpty) confirmedContents.add(n);
    }
    if (confirmedContents.isEmpty) return;
    _messages.removeWhere((m) {
      if (!m.id.startsWith('temp_sub_')) return false;
      final n = norm(m.content);
      return n.isNotEmpty && confirmedContents.contains(n);
    });
  }

  void _addMessageInOrder(Message newMessage) {
    if (newMessage.id.isNotEmpty &&
        _deletedMessageIds.contains(newMessage.id)) {
      return;
    }

    // ANTI-DUPLICATE GUARD: Cegah penambahan bubble dengan ID atau alias yang sama
    final cleanNew = newMessage.content.trim().toLowerCase().replaceAll(
      RegExp(r'\s+'),
      '',
    );
    final existingIdx = _messages.indexWhere((m) {
      if (newMessage.id.isNotEmpty && m.id.isNotEmpty && m.id == newMessage.id)
        return true;
      if (newMessage.idAlias != null &&
          m.idAlias != null &&
          m.idAlias == newMessage.idAlias &&
          m.idAlias!.isNotEmpty)
        return true;
      if (newMessage.editTargetId != null &&
          (m.id == newMessage.editTargetId ||
              m.idAlias == newMessage.editTargetId))
        return true;

      // Pencocokan bubble sementara (temp_/temp_sub_/pending) dengan pesan resmi server:
      // Catatan: temp_sub_ kadang dibuat sebelum identitas pengirim lengkap tersedia,
      // sehingga harus tetap tergantikan oleh pesan resmi server dengan konten yang sama.
      final bool isLocalTemp = m.id.isEmpty || m.id.startsWith('temp_');
      final bool isConfirmedServer =
          newMessage.id.isNotEmpty && !newMessage.id.startsWith('temp_');
      if (isLocalTemp &&
          isConfirmedServer &&
          (m.id.startsWith('temp_sub_') || m.isMe == newMessage.isMe)) {
        if (m.messageType == newMessage.messageType) {
          final cleanM = m.content.trim().toLowerCase().replaceAll(
            RegExp(r'\s+'),
            '',
          );
          final bool isBothImage =
              m.messageType == MessageType.image &&
              newMessage.messageType == MessageType.image;
          final bool isContentMatch =
              (cleanM.isNotEmpty &&
                  cleanNew.isNotEmpty &&
                  cleanM == cleanNew) ||
              isBothImage ||
              (cleanM.contains('photo') && cleanNew.contains('photo'));
          if (isContentMatch) {
            if (m.rawTime.isNotEmpty && newMessage.rawTime.isNotEmpty) {
              try {
                final tm = DateTime.parse(
                  m.rawTime.replaceFirst(' ', 'T').replaceAll('ZZ', 'Z'),
                );
                final tn = DateTime.parse(
                  newMessage.rawTime
                      .replaceFirst(' ', 'T')
                      .replaceAll('ZZ', 'Z'),
                );
                if (tn.difference(tm).inSeconds.abs() <= 120) return true;
              } catch (_) {
                return true;
              }
            } else {
              return true;
            }
          }
        }
      }
      return false;
    });

    if (existingIdx != -1) {
      final old = _messages[existingIdx];
      final bool sameServerIdentity = _sharesServerIdentity(old, newMessage);
      final bool isServerMeaningfulEdit = _isMeaningfulServerEdit(
        existing: old,
        incomingContent: newMessage.content,
        sameServerIdentity: sameServerIdentity,
      );
      final bool newContentUsable =
          newMessage.content.isNotEmpty &&
          !isUnsupportedWhatsAppContent(newMessage.content);
      // Jangan timpa pesan yang sudah diedit dengan pesan lama dari server yang belum terupdate status editnya,
      // kecuali perubahan teks bermakna dari server dengan identitas pesan yang sama.
      final String finalContent =
          newContentUsable &&
              (newMessage.isEdited || isServerMeaningfulEdit || !old.isEdited)
          ? newMessage.content
          : old.content;
      _messages[existingIdx] = old.copyWith(
        id:
            (old.id.isEmpty || old.id.startsWith('temp_')) &&
                newMessage.id.isNotEmpty
            ? newMessage.id
            : old.id,
        idAlias:
            (old.idAlias == null || old.idAlias!.isEmpty) &&
                newMessage.idAlias != null
            ? newMessage.idAlias
            : old.idAlias,
        content: finalContent,
        ack: newMessage.ack > old.ack ? newMessage.ack : old.ack,
        status: newMessage.ack >= 3 ? MessageStatus.delivered : old.status,
        imageUrl:
            (newMessage.imageUrl != null && newMessage.imageUrl!.isNotEmpty)
            ? newMessage.imageUrl
            : old.imageUrl,
        isEdited: old.isEdited || newMessage.isEdited || isServerMeaningfulEdit,
      );
      return;
    }

    Message.insertInChronologicalOrder(_messages, newMessage);
  }

  /// Helper untuk mencari index pesan lokal dengan pencocokan multi-identitas
  /// (ID server, IdAlias / wamid WhatsApp, editTargetId, dsb)
  int _findExistingMessageIndex({
    String? id,
    String? idAlias,
    String? editTargetId,
    String? content,
    bool? isMe,
    String? rawTime,
    String? time,
  }) {
    final candidateIds = <String>{};
    void addCandidate(String? v) {
      if (v == null) return;
      final s = v.trim();
      if (s.isEmpty || s == '0' || s == 'null') return;
      candidateIds.add(s);
      if (s.contains('_')) {
        candidateIds.add(s.split('_').last);
      }
    }

    addCandidate(id);
    addCandidate(idAlias);
    addCandidate(editTargetId);

    if (candidateIds.isNotEmpty) {
      final idx = _messages.indexWhere((m) {
        // 1. Direct match & clean ID match
        final mIds = <String>{};
        if (m.id.isNotEmpty) {
          mIds.add(m.id);
          if (m.id.contains('_')) mIds.add(m.id.split('_').last);
        }
        if (m.idAlias != null && m.idAlias!.isNotEmpty) {
          mIds.add(m.idAlias!);
          if (m.idAlias!.contains('_')) mIds.add(m.idAlias!.split('_').last);
        }
        if (m.editTargetId != null && m.editTargetId!.isNotEmpty) {
          mIds.add(m.editTargetId!);
          if (m.editTargetId!.contains('_'))
            mIds.add(m.editTargetId!.split('_').last);
        }

        if (candidateIds.any((cid) => mIds.contains(cid))) return true;

        // 2. WhatsApp wamid / Telegram ID suffix/prefix/substring matching
        for (final cid in candidateIds) {
          for (final mid in mIds) {
            if (mid == cid ||
                mid.endsWith('_$cid') ||
                cid.endsWith('_$mid') ||
                mid.startsWith('${cid}_') ||
                cid.startsWith('${mid}_')) {
              return true;
            }
            if (cid.length >= 8) {
              final isCidNumeric = RegExp(r'^[0-9]+$').hasMatch(cid);
              final isMidNumeric = RegExp(r'^[0-9]+$').hasMatch(mid);
              if (!isCidNumeric || !isMidNumeric) {
                if (mid.endsWith(cid) ||
                    cid.endsWith(mid) ||
                    mid.contains(cid) ||
                    cid.contains(mid)) {
                  return true;
                }
              }
            }
          }
        }

        return false;
      });
      if (idx != -1) return idx;
    }

    // 3. Fallback content + sender + time match jika ID belum sinkron (hanya untuk pesan lokal temp_/kosong)
    if (content != null && content.isNotEmpty && isMe != null) {
      final cleanContent = content.trim().toLowerCase().replaceAll(
        RegExp(r'\s+'),
        '',
      );
      final incomingHasRealId =
          id != null && id.isNotEmpty && !id.startsWith('temp_');
      return _messages.indexWhere((m) {
        if (m.isMe != isMe ||
            m.isSystemMessage ||
            m.messageType != MessageType.text)
          return false;
        final existingHasRealId = m.id.isNotEmpty && !m.id.startsWith('temp_');
        if (incomingHasRealId && existingHasRealId && m.id != id) return false;
        final cleanM = m.content.trim().toLowerCase().replaceAll(
          RegExp(r'\s+'),
          '',
        );
        final bool isContentMatched =
            (cleanM.isNotEmpty &&
                cleanContent.isNotEmpty &&
                cleanM == cleanContent) ||
            Message.isLocationMatch(m.content, content);
        if (isContentMatched) {
          if (time != null && m.time.isNotEmpty && m.time == time) return true;
          if (rawTime != null && rawTime.isNotEmpty && m.rawTime.isNotEmpty) {
            try {
              final t1 = DateTime.parse(
                m.rawTime.replaceFirst(' ', 'T').replaceAll('ZZ', 'Z'),
              );
              final t2 = DateTime.parse(
                rawTime.replaceFirst(' ', 'T').replaceAll('ZZ', 'Z'),
              );
              if (t1.difference(t2).inSeconds.abs() <= 60) return true;
            } catch (_) {}
          }
          if (m.id.isEmpty || m.id.startsWith('temp_')) return true;
        }
        return false;
      });
    }

    return -1;
  }

  Future<void> _restorePersistentMessages() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      List<Message>? restored;
      final keys = _getPersistenceKeys();

      for (final key in keys) {
        final delList = prefs.getStringList('deleted_ids_$key');
        if (delList != null) _deletedMessageIds.addAll(delList);
        final editedList = prefs.getStringList('edited_ids_$key');
        if (editedList != null) _editedMessageIds.addAll(editedList);
      }

      for (final key in keys) {
        final jsonStr = prefs.getString('persist_msgs_$key');
        if (jsonStr != null && jsonStr.isNotEmpty) {
          final decoded = jsonDecode(jsonStr) as List;
          restored = decoded
              .map((m) => Message.fromMap(m as Map<String, dynamic>))
              .where((m) {
                if (m.id.isNotEmpty && _deletedMessageIds.contains(m.id)) {
                  return false;
                }
                // Guard: Jika pesan memiliki roomId yang berbeda dari chat.id saat ini, lewati
                if (chat.id.isNotEmpty && chat.id != '0' && chat.id != 'null') {
                  if (m.roomId.isNotEmpty && m.roomId != chat.id) {
                    return false;
                  }
                }
                return true;
              })
              .map(
                (m) => _isPersistedEditedMessage(m) && !m.isEdited
                    ? m.copyWith(isEdited: true)
                    : m,
              )
              .toList();
          if (restored.isNotEmpty) {
            debugPrint(
              'ChatDetail: ⚡ Restored ${restored.length} messages from key persist_msgs_$key',
            );
            break;
          }
        }
      }

      if (restored != null && mounted) {
        setState(() {
          _messages = restored!;
        });
        debugPrint(
          'ChatDetail: ⚡ IMMEDIATELY RESTORED ${_messages.length} persistent messages across Hot Restart!',
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _handleInitialScroll();
        });
      }

      for (final key in keys) {
        final sentJson = prefs.getString('sent_cache_$key');
        if (sentJson != null && sentJson.isNotEmpty) {
          final decodedSent = jsonDecode(sentJson) as List;
          final loaded = decodedSent
              .map((c) => _CachedSentMessage.fromMap(c as Map<String, dynamic>))
              .where(
                (c) =>
                    c.message.id.isEmpty ||
                    !_deletedMessageIds.contains(c.message.id),
              )
              .toList();
          _localSentCache[_localSentKey] = loaded;
          debugPrint(
            'ChatDetail: ⚡ RESTORED ${_localSentCache[_localSentKey]!.length} _localSentCache items from key sent_cache_$key',
          );
          break;
        }
      }
    } catch (e) {
      debugPrint('ChatDetail: ❌ Error restoring persistent messages: $e');
    }
  }

  bool _isLoadingMessages = true;
  Message? _repliedMessage;
  Message? _editingMessage;
  final Map<String, DateTime> _recentlyEditedTexts = {};
  final Set<String> _editedMessageIds = {};

  bool _isPersistedEditedMessage(Message msg) {
    if (msg.isEdited) return true;
    if (msg.id.isNotEmpty && _editedMessageIds.contains(msg.id)) return true;
    if (msg.idAlias != null &&
        msg.idAlias!.isNotEmpty &&
        _editedMessageIds.contains(msg.idAlias!)) {
      return true;
    }
    return false;
  }

  void _markMessageAsEditedPersisted(Message msg) {
    bool added = false;
    if (msg.id.isNotEmpty && !msg.id.startsWith('temp_')) {
      added = _editedMessageIds.add(msg.id) || added;
    }
    if (msg.idAlias != null && msg.idAlias!.isNotEmpty) {
      added = _editedMessageIds.add(msg.idAlias!) || added;
    }
    if (!added) return;
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        for (final key in _getPersistenceKeys()) {
          await prefs.setStringList(
            'edited_ids_$key',
            _editedMessageIds.toList(),
          );
        }
      } catch (_) {}
    }());
  }
  Timer? _subSpvSyncTimer;
  ChatStatusProvider? _statusProvider;
  ChatProvider? _chatProvider;
  AuthProvider? _authProvider;
  String _currentUserEmail = '';
  StreamSubscription<Map<String, dynamic>>? _signalRSubscription;
  StreamSubscription<Map<String, dynamic>>? _subSpvSubscription;
  StreamSubscription<bool>? _chatDetailReconnectSub;
  final ScrollController _scrollController = ScrollController();
  bool _isComposing = false;
  bool _showEmojiPicker = false;
  bool _showAttachmentPanel = false;
  final FocusNode _focusNode = FocusNode();

  // FITUR: Tombol Scroll ke Bawah (Scroll-To-Bottom)
  // FUNGSI: Mengontrol visibilitas tombol pintasan scroll ke pesan terbaru saat pengguna menggulir ke atas,
  //         serta menghitung jumlah pesan baru yang masuk saat pengguna sedang membaca histori obrolan lama.
  bool _showScrollToBottomButton = false;
  int _unreadIncomingCountWhileScrolled = 0;
  final GlobalKey _messageListKey = GlobalKey();
  final GlobalKey _firstUnreadKey = GlobalKey();
  final Map<String, GlobalKey> _unreadMessageKeys = {};
  final Set<String> _passedUnreadMessageIds = {};
  String? _firstUnreadMessageId;
  int? _firstUnreadDisplayIndex;
  int _initialUnreadCount = 0;
  double _initialUnreadOffset = 0.0;
  bool _hasPositionedAtUnread = false;
  bool _allInitialUnreadSeen = false;

  // FITUR: Navigasi Pesan Balasan (Reply Navigation) & Highlight
  String? _highlightedMessageId;
  Timer? _highlightTimer;
  final Map<String, GlobalKey> _messageItemKeys = {};

  bool get _isNearBottom {
    if (!_scrollController.hasClients) return true;
    return _scrollController.position.pixels <= 30.0;
  }

  /// Menghitung jumlah pesan belum dibaca yang sebenarnya berada di bawah garis pembatas (divider)
  int get _actualUnreadCount {
    if (_allInitialUnreadSeen) {
      return _unreadIncomingCountWhileScrolled;
    }
    int loadedCount = 0;
    if (_firstUnreadMessageId != null && _firstUnreadMessageId!.isNotEmpty) {
      final displayMessages = _messages
          .where((m) => !m.isSystemMessage)
          .toList();
      final firstIdx = displayMessages.indexWhere(
        (m) =>
            m.id == _firstUnreadMessageId ||
            (m.idAlias != null && m.idAlias == _firstUnreadMessageId),
      );
      if (firstIdx != -1) {
        for (int i = firstIdx; i < displayMessages.length; i++) {
          if (!displayMessages[i].isMe) loadedCount++;
        }
      }
    }
    if (loadedCount == 0 && _firstUnreadDisplayIndex != null) {
      final displayMessages = _messages
          .where((m) => !m.isSystemMessage)
          .toList();
      if (_firstUnreadDisplayIndex! >= 0 &&
          _firstUnreadDisplayIndex! < displayMessages.length) {
        for (
          int i = _firstUnreadDisplayIndex!;
          i < displayMessages.length;
          i++
        ) {
          if (!displayMessages[i].isMe) loadedCount++;
        }
      }
    }
    if (_initialUnreadCount > loadedCount) {
      return _initialUnreadCount;
    }
    if (loadedCount > 0) return loadedCount;
    if (_unreadIncomingCountWhileScrolled > 0) {
      return _unreadIncomingCountWhileScrolled;
    }
    return 0;
  }

  /// Menghitung sisa pesan belum dibaca yang BELUM dilewati saat user scroll ke bawah.
  /// Jika user scroll kembali ke atas setelah semua pesan dibaca, tidak ada lagi badge unread.
  int get _remainingUnreadBadgeCount {
    if (_allInitialUnreadSeen) {
      return _unreadIncomingCountWhileScrolled;
    }

    if (_firstUnreadMessageId != null && _initialUnreadCount > 0) {
      final remaining = _initialUnreadCount - _passedUnreadMessageIds.length;
      if (remaining <= 0) {
        return _unreadIncomingCountWhileScrolled;
      }
      return remaining + _unreadIncomingCountWhileScrolled;
    }

    return _unreadIncomingCountWhileScrolled;
  }

  // FITUR: Mode Seleksi Pesan (Multiple Selection)
  // FUNGSI: Digunakan saat pengguna menahan pesan untuk memilih beberapa pesan (misal untuk forward/delete).
  bool _isSelectionMode = false;
  final Set<String> _selectedMessageKeys = {};
  final Set<String> _deletedMessageIds = {};

  String _getMessageKey(Message m) {
    if (m.messageType == MessageType.voice &&
        m.audioPath != null &&
        m.audioPath!.isNotEmpty) {
      final cleanAudio = m.audioPath!.split('?').first.split('/').last;
      return 'voice_$cleanAudio';
    }
    if (m.id.isNotEmpty) return 'id_${m.id}';
    return 'local_${m.time}_${m.content}_${m.messageType}';
  }

  bool _isInit = false;
  String _archivedDateLabel = '';

  // FITUR: Quick Reply (Balasan Cepat)
  // FUNGSI: Menyimpan template balasan cepat (dipicu dengan karakter '/') dan cache template dari server.
  bool _isShowingQuickReply = false;
  List<QuickReplyTemplate> _masterTemplates = [];
  List<QuickReplyTemplate> _quickReplyTemplates = [];
  bool _hasFetchedQuickReplies = false;
  bool _isLoadingQuickReply = false;
  Timer? _quickReplyDebounce;
  bool _isSettingQuickReply = false;

  // FITUR: Paginasi Pesan (Infinite Scroll ke atas)
  // FUNGSI: Mengelola pengambilan pesan terdahulu berdasarkan batas (_messagePageSize) saat menggulir.
  static const int _messagePageSize = 50;
  int _messageSkip = 0;
  bool _isLoadingOlderMessages = false;
  bool _hasMoreMessages = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chatProvider = Provider.of<ChatProvider>(context, listen: false);
    _authProvider = Provider.of<AuthProvider>(context, listen: false);
    _currentUserEmail = _authProvider?.currentUser ?? '';
    _statusProvider = Provider.of<ChatStatusProvider>(context, listen: false);
    if (!_isInit) {
      if (widget.chat != null) {
        chat = widget.chat!;
      } else {
        final args = ModalRoute.of(context)?.settings.arguments;
        if (args is ChatModel) {
          chat = args;
        } else {
          debugPrint(
            'Error: ChatDetailPage opened without valid ChatModel. Navigating back.',
          );
          chat = ChatModel(
            id: '',
            sender: 'Unknown',
            lastMessage: '',
            time: '',
          );
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          });
        }
      }

      debugPrint('=== DIAGNOSTIC CHAT IDS ===');
      debugPrint('RoomId (id): ${chat.id}');
      debugPrint('ContactId: ${chat.contactId}');
      debugPrint('CtRealId: ${chat.ctRealId}');
      debugPrint('AccountId: ${chat.accountId}');
      debugPrint('Link: ${chat.link}');
      debugPrint('GroupId: ${chat.groupId}');
      debugPrint('ChannelType: ${chat.channelType}');
      _isInit = true;
      if (chat.unreadCount <= 0) {
        _allInitialUnreadSeen = true;
      }

      if (chat.id.isNotEmpty) {
        // Suppress notifications while chatting in this room
        PushNotificationService.setCurrentRoom(chat.id);
        // Hapus notifikasinya kalau masih ada menggantung
        PushNotificationService.cancelNotificationsForRoom(chat.id);
      }
    }
  }

  // Voice message state
  final AudioRecorder _audioRecorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isRecording = false;
  bool _isRecordingPaused = false;
  Timer? _recordingTimer;
  int _recordingSeconds = 0;
  String? _currentlyPlayingPath;
  bool _isPlaying = false;
  Duration _playbackPosition = Duration.zero;
  Duration _playbackDuration = Duration.zero;

  // New state for recording bottom sheet
  String? _recordedVoicePath;
  int? _recordedVoiceDuration;

  Timer? _ackPollTimer;

  @override
  void deactivate() {
    _ackPollTimer?.cancel();
    super.deactivate();
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _messageItemKeys.clear();
    _ackPollTimer?.cancel();
    _savePersistentDebounce?.cancel();
    _recordingTimer?.cancel();
    _quickReplyDebounce?.cancel();
    _subSpvSyncTimer?.cancel();
    _signalRSubscription?.cancel();
    _subSpvSubscription?.cancel();
    _chatDetailReconnectSub?.cancel();
    SignalRService().leaveConversation(chat.id);
    _syncLastMessageToProvider();
    // Reset notification suppression when leaving chat
    if (_isInit) {
      PushNotificationService.setCurrentRoom(null);
      final provider = _statusProvider;
      final sender = chat.sender;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        provider?.setLastSeen(sender);
      });
    }
    _messageController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _initializeChat();

    // Listener gulir (scroll) untuk memuat pesan-pesan terdahulu & tombol scroll ke bawah
    _scrollController.addListener(() {
      if (_scrollController.hasClients) {
        // Pada mode reverse (terbalik), maxScrollExtent = pesan paling lama (di bagian atas layar)
        if (_scrollController.position.pixels >=
                _scrollController.position.maxScrollExtent - 200 &&
            !_isLoadingOlderMessages &&
            _hasMoreMessages &&
            !chat.isArchived) {
          _loadOlderMessages();
        }

        final pixels = _scrollController.position.pixels;
        final isAtBottom = pixels <= 30.0;
        final hasUnreadState =
            _firstUnreadMessageId != null ||
            _unreadIncomingCountWhileScrolled > 0;

        if (isAtBottom) {
          _allInitialUnreadSeen = true;
        }

        if (isAtBottom && hasUnreadState) {
          setState(() {
            _allInitialUnreadSeen = true;
            _unreadIncomingCountWhileScrolled = 0;
            _firstUnreadMessageId = null;
            _firstUnreadDisplayIndex = null;
            _initialUnreadCount = 0;
            _initialUnreadOffset = 0.0;
            _passedUnreadMessageIds.clear();
            _unreadMessageKeys.clear();
            _showScrollToBottomButton = false;
          });
        } else {
          final shouldShow =
              !isAtBottom &&
              ((hasUnreadState &&
                      (_remainingUnreadBadgeCount > 0 || pixels > 80.0)) ||
                  (!hasUnreadState && pixels > 150.0));

          if (shouldShow != _showScrollToBottomButton) {
            setState(() {
              _showScrollToBottomButton = shouldShow;
            });
          }
        }

        // Periksa pesan belum dibaca yang telah dilewati saat scroll ke bawah
        if (_firstUnreadMessageId != null) {
          _checkUnreadMessagesPassed();
        }
      }
    });
    _messageController.addListener(() {
      if (!mounted) return;
      if (_isSettingQuickReply)
        return; // Lewati jika sistem sedang memasukkan template teks otomatis

      final text = _messageController.text;
      final composing = text.trim().isNotEmpty;
      if (composing != _isComposing) {
        setState(() => _isComposing = composing);
      }

      // Deteksi Panggilan Balasan Cepat (Quick Reply)
      if (text.startsWith('/')) {
        final searchText = text.substring(1);
        if (!_isShowingQuickReply) {
          setState(() => _isShowingQuickReply = true);
        }

        // Penundaan (Debounce) untuk memfilter pencarian lokal agar tidak memberatkan memori
        if (_quickReplyDebounce?.isActive ?? false)
          _quickReplyDebounce!.cancel();
        _quickReplyDebounce = Timer(const Duration(milliseconds: 300), () {
          _fetchQuickReplies(searchText);
        });
      } else {
        if (_isShowingQuickReply) {
          setState(() => _isShowingQuickReply = false);
        }
      }
    });

    // Listen to audio player state changes
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _playbackPosition = Duration.zero;
        });
      }
    });
    _audioPlayer.onPositionChanged.listen((pos) {
      if (mounted) setState(() => _playbackPosition = pos);
    });
    _audioPlayer.onDurationChanged.listen((dur) {
      if (mounted) setState(() => _playbackDuration = dur);
    });
  }

  // [ACTION: QUICK_REPLY_SHOW] - Memuat daftar balas cepat jika user mengetik awalan '/'
  Future<void> _fetchQuickReplies(String searchText) async {
    if (!_hasFetchedQuickReplies) {
      setState(() => _isLoadingQuickReply = true);
      final response = await _chatService.getQuickReplyTemplates(
        containsText: '',
      );
      if (mounted) {
        setState(() {
          _isLoadingQuickReply = false;
          _hasFetchedQuickReplies = true;
          if (!response.isError && response.data != null) {
            _masterTemplates = response.data!;
          }
        });
      }
    }

    if (!mounted) return;

    setState(() {
      if (searchText.isEmpty) {
        _quickReplyTemplates = List.from(_masterTemplates);
      } else {
        final query = searchText.toLowerCase();
        _quickReplyTemplates = _masterTemplates.where((t) {
          return (t.command.toLowerCase().contains(query)) ||
              (t.content.toLowerCase().contains(query));
        }).toList();
      }
    });
  }

  // =====================================================================
  // [KATA KUNCI: Quick Reply List | Template Balasan Cepat | Shortcut Chat]
  // [FITUR: Daftar Template Balasan Cepat (Quick Reply)]
  // [RENTANG: Baris ~610 - 750]
  // [FUNGSI: Menampilkan daftar popup berisi template pesan cepat saat pengguna
  //          mengetik karakter '/' di input bar. Memungkinkan pemilihan template
  //          secara instan tanpa harus mengetik ulang seluruh pesan.]
  // =====================================================================
  Widget _buildQuickReplyList(bool isDark) {
    return Container(
      key: const ValueKey('quickReplyList'),
      constraints: const BoxConstraints(maxHeight: 250),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2C34) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark
                ? Colors.white.withOpacity(0.1)
                : Colors.grey.shade300,
            width: 1,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 4,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.flash_on, color: Colors.blue, size: 20),
                const SizedBox(width: 8),
                const Text(
                  'Quick Reply Templates',
                  style: TextStyle(
                    color: Colors.blue,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                const Spacer(),
                if (_isLoadingQuickReply)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.blue,
                    ),
                  )
                else
                  Text(
                    '${_quickReplyTemplates.length} templates',
                    style: TextStyle(
                      color: isDark
                          ? Colors.grey.shade400
                          : Colors.grey.shade500,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          // List Items
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: _quickReplyTemplates.length,
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final template = _quickReplyTemplates[index];
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    final newText = template.content;

                    _isSettingQuickReply = true; // flag ON

                    setState(() {
                      _isShowingQuickReply = false; // tutup popup dulu
                    });

                    _messageController.text = newText;
                    _messageController.selection = TextSelection.collapsed(
                      offset: newText.length,
                    );

                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      _focusNode.requestFocus();
                      _isSettingQuickReply = false; // flag OFF
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            template.command,
                            style: const TextStyle(
                              color: Colors.blue,
                              fontWeight: FontWeight.w600,
                              fontFamily: 'monospace',
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          template.content,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isDark
                                ? Colors.grey.shade300
                                : Colors.black87,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _debugApiState = '';

  /// Menormalisasi flag `isMe` menggunakan identitas akun bisnis dan identitas pelanggan
  /// pada room aktif agar balasan dari NoBox AI maupun agen selalu tampil di sisi kanan.
  bool _isCustomerSender(Message m) {
    String normDigits(String raw) {
      final d = raw.replaceAll(RegExp(r'[^0-9]'), '');
      if (d.startsWith('08')) return '628${d.substring(2)}';
      if (d.startsWith('8') && d.length >= 9 && d.length <= 13) {
        return '62$d';
      }
      return d;
    }

    final customerIdentifiers = <String>{
      for (final raw in [
        chat.effectiveIdExt,
        chat.extId,
        chat.ctRealId,
        chat.contactId,
        chat.link,
      ])
        if (raw.trim().isNotEmpty && raw.trim() != '0') ...[
          raw.replaceAll(RegExp(r'[^0-9]'), ''),
          normDigits(raw),
        ],
    }..removeWhere((s) => s.isEmpty);

    final rawFrom = (m.fromId ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final normFrom = normDigits(m.fromId ?? '');
    return (rawFrom.isNotEmpty && customerIdentifiers.contains(rawFrom)) ||
        (normFrom.isNotEmpty && customerIdentifiers.contains(normFrom));
  }

  bool _isWithinSeconds(String rawTimeA, String rawTimeB, int maxSeconds) {
    if (rawTimeA.isEmpty || rawTimeB.isEmpty) return true;
    try {
      String norm(String s) {
        var t = s.trim().replaceFirst(' ', 'T').replaceAll('ZZ', 'Z');
        if (!t.endsWith('Z') && !t.contains('+') && t.length >= 19) {
          t += 'Z';
        }
        return t;
      }

      final a = DateTime.parse(norm(rawTimeA)).toUtc();
      final b = DateTime.parse(norm(rawTimeB)).toUtc();
      return a.difference(b).inSeconds.abs() <= maxSeconds;
    } catch (_) {
      return true;
    }
  }

  bool _matchesPendingLocalSent(
    String content, {
    String? fromId,
    String? rawTime,
  }) {
    final clean = content.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (clean.isEmpty) return false;
    if (fromId != null &&
        fromId.trim().isNotEmpty &&
        _isCustomerSender(
          Message(content: content, isMe: false, time: '', fromId: fromId),
        )) {
      return false;
    }
    final targetTime =
        (rawTime != null && rawTime.isNotEmpty)
            ? rawTime
            : DateTime.now().toUtc().toIso8601String();
    return _messages.any(
      (m) =>
          m.isMe &&
          m.content.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '') ==
              clean &&
          (m.id.isEmpty ||
              m.id.startsWith('temp_') ||
              _isWithinSeconds(m.rawTime, targetTime, 120)),
    );
  }

  bool _matchesRecentOwnReplyEcho(
    String content, {
    String? rawTime,
    String? replyTargetId,
  }) {
    final clean = content.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final targetId = (replyTargetId ?? '').trim();
    final hasReplyTarget =
        targetId.isNotEmpty && targetId != '0' && targetId != 'null';
    if (clean.isEmpty && !hasReplyTarget) return false;

    final targetTime =
        (rawTime != null && rawTime.isNotEmpty)
            ? rawTime
            : DateTime.now().toUtc().toIso8601String();

    bool isRecentSent(Message m) =>
        m.id.isEmpty ||
        m.id.startsWith('temp_') ||
        _isWithinSeconds(m.rawTime, targetTime, 120);

    // Identitas reply: echo dari reply kita selalu membawa ReplyId yang sama
    // dengan pesan yang kita kutip. Ini membedakannya dari pesan customer asli
    // yang kebetulan membalas pesan lain.
    if (hasReplyTarget) {
      final isOwnReplyEcho = _messages.any((m) {
        if (!m.isMe || m.isSystemMessage || m.repliedMessage == null) {
          return false;
        }
        final localTargetId = m.effectiveReplyId?.trim() ?? '';
        if (localTargetId.isEmpty || localTargetId != targetId) return false;
        if (!isRecentSent(m)) return false;
        if (clean.isEmpty) return true;

        final localClean = m.content.trim().toLowerCase().replaceAll(
          RegExp(r'\s+'),
          '',
        );
        if (localClean.isEmpty) return true;
        // Server terkadang menambahkan konteks kutipan di DEPAN Msg echo,
        // jadi teks lokal harus menjadi bagian akhir teks echo (bukan substring bebas),
        // agar pesan customer asli tidak ikut tertelan.
        return localClean == clean ||
            (localClean.length >= 3 && clean.endsWith(localClean));
      });
      if (isOwnReplyEcho) {
        debugPrint(
          'ChatDetail: 🔁 Reply echo dikenali via ReplyId=$targetId — mencegah bubble customer duplikat.',
        );
        return true;
      }
    }

    if (clean.isEmpty) return false;
    return _messages.any(
      (m) =>
          m.isMe &&
          m.repliedMessage != null &&
          m.content.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '') ==
              clean &&
          (m.id.isEmpty ||
              m.id.startsWith('temp_') ||
              _isWithinSeconds(m.rawTime, targetTime, 30)),
    );
  }

  Message _normalizeMessageDirection(Message m) {
    if (m.isSystemMessage) return m;

    String normDigits(String raw) {
      final d = raw.replaceAll(RegExp(r'[^0-9]'), '');
      if (d.startsWith('08')) return '628${d.substring(2)}';
      if (d.startsWith('8') && d.length >= 9 && d.length <= 13) {
        return '62$d';
      }
      return d;
    }

    final customerIdentifiers = <String>{
      for (final raw in [
        chat.effectiveIdExt,
        chat.extId,
        chat.ctRealId,
        chat.contactId,
        chat.link,
      ])
        if (raw.trim().isNotEmpty && raw.trim() != '0') ...[
          raw.replaceAll(RegExp(r'[^0-9]'), ''),
          normDigits(raw),
        ],
    }..removeWhere((s) => s.isEmpty);

    final rawTo = (m.toId ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final normTo = normDigits(m.toId ?? '');
    final rawFrom = (m.fromId ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final normFrom = normDigits(m.fromId ?? '');

    final bool fromCustomer =
        (rawFrom.isNotEmpty && customerIdentifiers.contains(rawFrom)) ||
        (normFrom.isNotEmpty && customerIdentifiers.contains(normFrom));
    final bool toCustomer =
        (rawTo.isNotEmpty && customerIdentifiers.contains(rawTo)) ||
        (normTo.isNotEmpty && customerIdentifiers.contains(normTo));

    final rawAcc = chat.accountId.replaceAll(RegExp(r'[^0-9]'), '');
    final normAcc = normDigits(chat.accountId);
    final bool fromOurAccount =
        rawAcc.isNotEmpty &&
        rawAcc != '0' &&
        (rawFrom == rawAcc || (normAcc.isNotEmpty && normFrom == normAcc));

    if (!m.isMe && fromOurAccount && !fromCustomer) {
      return m.copyWith(isMe: true);
    }

    if (!chat.isGroupChat && customerIdentifiers.isNotEmpty) {
      if (toCustomer && !fromCustomer) {
        return m.copyWith(isMe: true);
      }
      if (!m.isMe && fromCustomer && !toCustomer) {
        return m.copyWith(isMe: false);
      }
    }

    return m;
  }

  // FITUR: Memuat Daftar Pesan (API Call)
  // FUNGSI: Mengambil daftar pesan dari backend untuk ruang chat aktif (menggunakan GraphQL/REST) atau arsip (REST), kemudian di-parse ke model Message.
  void _loadInitialMessages() async {
    await _restorePersistentMessages();
    if (!mounted) return;
    final currentUserEmail = _currentUserEmail.isNotEmpty
        ? _currentUserEmail
        : (_authProvider?.currentUser ??
              (mounted
                  ? Provider.of<AuthProvider>(
                      context,
                      listen: false,
                    ).currentUser
                  : '') ??
              '');

    setState(() {
      _isLoadingMessages = true;
      _debugApiState = 'Memanggil API untuk RoomId: ${chat.id}...';
    });

    if (chat.isArchived) {
      // ── ARCHIVED: gunakan endpoint DetailArchived (seperti mentor) ──
      debugPrint('ChatDetail: Chat is archived, using getArchivedRoomDetail');

      final archivedResponse = await _chatService.getArchivedRoomDetail(
        chat.id,
      );

      debugPrint(
        'ChatDetail: Archived response - Error? ${archivedResponse.isError}',
      );

      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _isLoadingMessages = false;

            if (archivedResponse.isError) {
              _debugApiState = 'API Error: ${archivedResponse.error}';
              return;
            }

            final data = archivedResponse.data;
            if (data == null) {
              _debugApiState = 'API mengembalikan data null.';
              return;
            }

            // Debug: log tipe & nilai dari key Messages
            debugPrint(
              'ChatDetail: data["Messages"] runtimeType=${data['Messages']?.runtimeType}',
            );

            // Struktur dari DetailArchived:
            // Data.Messages = Map { Id, RoomId, St, Msgs: [...] }
            // Pesan sebenarnya ada di Data.Messages.Msgs
            List<dynamic> messagesList = [];

            final messagesObj = data['Messages'];
            if (messagesObj is Map && messagesObj['Msgs'] != null) {
              final msgs = messagesObj['Msgs'];
              if (msgs is List) {
                messagesList = msgs;
                debugPrint(
                  'ChatDetail: ✅ Found ${messagesList.length} messages at Data.Messages.Msgs (List)',
                );
              } else if (msgs is String) {
                // Msgs mungkin berupa JSON string
                try {
                  final decoded = jsonDecode(msgs);
                  if (decoded is List) {
                    messagesList = decoded;
                    debugPrint(
                      'ChatDetail: ✅ Found ${messagesList.length} messages at Data.Messages.Msgs (decoded JSON string)',
                    );
                  }
                } catch (e) {
                  debugPrint('ChatDetail: ❌ Failed to decode Msgs string: $e');
                }
              }
            } else if (messagesObj is List) {
              messagesList = messagesObj;
              debugPrint(
                'ChatDetail: ✅ Found ${messagesList.length} messages at Data.Messages (List)',
              );
            }

            if (messagesList.isEmpty) {
              final keysInfo = data.entries
                  .map((e) => '${e.key}(${e.value?.runtimeType})')
                  .join(', ');
              debugPrint('ChatDetail: ⚠️ No messages found. Detail: $keysInfo');
              _debugApiState =
                  'Msgs kosong. Data.Messages type=${messagesObj?.runtimeType}';
              return;
            }

            if (messagesList.isEmpty) {
              _debugApiState =
                  'API berhasil tapi 0 pesan (kosong) dari server.';
              return;
            }

            // Ambil tanggal arsip dari Room data
            if (data['Room'] is Map) {
              final room = data['Room'] as Map;
              final timeArchived = room['TimeArchived']?.toString() ?? '';
              final roomIn = room['In']?.toString() ?? '';
              // TimeArchived dari API bisa berupa angka hari atau timestamp
              if (timeArchived.isNotEmpty && timeArchived != 'null') {
                // Coba parse sebagai datetime dulu
                final dt = DateTime.tryParse(timeArchived);
                if (dt != null) {
                  _archivedDateLabel =
                      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                } else {
                  // Jika numerik (hari), hitung dari room.In
                  final days = int.tryParse(timeArchived);
                  final baseDate = DateTime.tryParse(roomIn);
                  if (days != null && baseDate != null) {
                    final archivedDate = baseDate.add(Duration(days: days));
                    _archivedDateLabel =
                        '${archivedDate.day.toString().padLeft(2, '0')}/${archivedDate.month.toString().padLeft(2, '0')}/${archivedDate.year} ${archivedDate.hour.toString().padLeft(2, '0')}:${archivedDate.minute.toString().padLeft(2, '0')}';
                  } else {
                    _archivedDateLabel = timeArchived;
                  }
                }
              }
            }

            // Parse ke List<Message>
            try {
              _messages = messagesList.map((json) {
                return _normalizeMessageDirection(
                  Message.fromJson(
                    json,
                    currentUserEmail,
                    tenantId: _chatService.currentTenantId,
                    contactId: chat.contactId,
                  ),
                );
              }).toList();
              _debugApiState =
                  'Berhasil mengambil ${_messages.length} pesan dari arsip.';
              debugPrint(
                'ChatDetail: ✅ Parsed ${_messages.length} archived messages',
              );
              _injectLocalReplies(_messages).then((_) {
                if (mounted) {
                  setState(() {
                    _invalidateDisplayMessagesCache();
                  });
                }
              });
            } catch (e) {
              debugPrint('ChatDetail: ❌ Error parsing archived messages: $e');
              _debugApiState = 'Error parsing pesan: $e';
            }
          });
          // Mulai polling setelah data arsip selesai dimuat
          if (mounted) _startChatSyncPolling();
        });
      }
    } else {
      // ── NORMAL: gunakan getMessageHistory seperti biasa ──
      debugPrint('ChatDetail: Chat is active, using getMessageHistory');

      // FIX: Fetch more messages (take: 75) and sort locally by absolute ISO time
      // to fix UTC timezone sorting bugs from the backend for Telegram messages.
      final isTelegram =
          chat.chId == '2' ||
          chat.channelType.toLowerCase().contains('telegram') ||
          chat.channelName.toLowerCase().contains('telegram');

      // *** DEBUG *** - Tampilkan semua ID agar kita tahu kenapa pesan WA hilang
      debugPrint('===== LOAD MESSAGES DEBUG =====');
      debugPrint('chat.id       : ${chat.id}');
      debugPrint('chat.contactId: ${chat.contactId}');
      debugPrint('chat.ctRealId : ${chat.ctRealId}');
      debugPrint('chat.groupId  : ${chat.groupId}');
      debugPrint('chat.chId     : ${chat.chId}');
      debugPrint('chat.accountId: ${chat.accountId}');
      debugPrint('isTelegram    : $isTelegram');
      final initialTake = (chat.unreadCount > 75)
          // ANR FIX: jangan memuat ribuan pesan sekaligus saat unreadCount
          // sangat besar. Pesan lama tetap bisa dimuat lewat pagination
          // ketika pengguna scroll ke atas.
          ? (chat.unreadCount + 10).clamp(75, 200).toInt()
          : 75;
      final response = await _chatService.getMessageHistory(
        chat.id,
        currentUserEmail,
        take: initialTake,
        contactId: chat.contactId,
        groupId: chat.groupId,
        ctRealId: chat.ctRealId,
        link: chat.link,
        isTelegram: isTelegram,
      );

      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _isLoadingMessages = false;
            if (response.isError) {
              _debugApiState = 'API Error: ${response.error}';
            } else {
              if (response.data == null || response.data!.isEmpty) {
                _debugApiState =
                    'Kamar obrolan terhubung (Riwayat percakapan masih kosong).';
                if (_messages.isEmpty) {
                  _messages = [];
                } else {
                  debugPrint(
                    'ChatDetail: 🛡️ Server API mengembalikan 0 pesan, mempertahankan ${_messages.length} pesan lokal persisten (Hot Restart Protection)',
                  );
                }
              } else {
                _messageSkip = response.data!.length;
                _debugApiState =
                    'Berhasil mengambil ${response.data!.length} pesan.';

                // Tampilkan isi JSON mentah dari pesan pertama untuk keperluan debug
                if (response.data!.isNotEmpty) {
                  try {
                    // Karena response.data sudah berisi List<Message>, kita tidak bisa print JSON mentah lagi
                    // kecuali kita ubah getMessageHistory. Tapi kita bisa print ID yang ter-parse!
                    final first = response.data!.first;
                    debugPrint('===== MSG DEBUG =====');
                    debugPrint('First Msg ID: ${first.id}');
                    debugPrint('First Msg FromId: ${first.fromId}');
                    debugPrint('First Msg ToId: ${first.toId}');
                    debugPrint('First Msg RoomId: ${first.roomId}');
                    debugPrint('chat.accountId: ${chat.accountId}');
                    debugPrint('=====================');

                    // 🚨 REPAIR MECHANISM 🚨
                    // Jika chat.id terdeteksi KOSONG (misal gagal ter-parse dari JSON API),
                    // namun payload pesan memiliki RoomId, kita PERBAIKI secara lokal!
                    if ((chat.id.isEmpty ||
                            chat.id == 'null' ||
                            chat.id == '0') &&
                        first.roomId.isNotEmpty &&
                        !context.read<ChatProvider>().isRoomArchived(
                          first.roomId,
                        )) {
                      chat = chat.copyWith(id: first.roomId);
                      context.read<ChatProvider>().updateLocalChat(chat);
                      debugPrint(
                        'ChatDetail: 🛠️ REPAIRED EMPTY CHAT ID using Message.roomId = ${first.roomId}',
                      );
                    }
                  } catch (e) {}
                }

                // Normalisasi arah pesan (isMe) dan sorting lokal agar urutan sesuai waktu
                final sortedList = List<Message>.from(
                  response.data!,
                ).map(_normalizeMessageDirection).toList();
                sortedList.sort(Message.compareChronologically);

                // FIX HOT RESTART: Jangan timpa pesan yang sudah ter-restore di memori!
                // Gabungkan sortedList dari server dengan pesan lokal di _messages.
                final existingLocal = List<Message>.from(_messages);
                final List<Message> mergedList = [];
                final Set<String> seenApiKeys = {};

                final listForMerge = sortedList.map((rawMsg) {
            if (!rawMsg.isMe &&
                (_matchesPendingLocalSent(
                      rawMsg.content,
                      fromId: rawMsg.fromId,
                      rawTime: rawMsg.rawTime,
                    ) ||
                    _matchesRecentOwnReplyEcho(
                      rawMsg.content,
                      rawTime: rawMsg.rawTime,
                      replyTargetId: rawMsg.effectiveReplyId,
                    ))) {
              return rawMsg.copyWith(isMe: true);
            }
            return rawMsg;
          });
          final outgoingRepliesInBatch = sortedList
              .where((m) => m.isMe && m.repliedMessage != null)
              .toList();
          for (final msg in listForMerge) {
                  // Jika server mengembalikan echo duplikat (isMe: false) untuk reply keluar yang sudah ada di batch yang sama, lewati
                  if (!msg.isMe &&
                      outgoingRepliesInBatch.any((outMsg) {
                        if (msg.idAlias != null &&
                            msg.idAlias!.isNotEmpty &&
                            (outMsg.idAlias == msg.idAlias ||
                                outMsg.id == msg.idAlias)) {
                          return true;
                        }
                        final cleanOut = outMsg.content
                            .trim()
                            .toLowerCase()
                            .replaceAll(RegExp(r'\s+'), '');
                        final cleanIn = msg.content
                            .trim()
                            .toLowerCase()
                            .replaceAll(RegExp(r'\s+'), '');
                        return cleanOut.isNotEmpty &&
                            cleanOut == cleanIn &&
                            _isWithinSeconds(
                              outMsg.rawTime,
                              msg.rawTime,
                              30,
                            );
                      })) {
                    continue;
                  }
                  // Tambahkan sedikit salt dari time/content untuk mencegah penimpaan pesan yang dikirim sangat cepat
                  final k = msg.id.isNotEmpty && msg.id != '0'
                      ? '${msg.id}_${msg.content.hashCode}'
                      : 'api_${msg.rawTime}_${msg.content.hashCode}';

                  if (!seenApiKeys.contains(k)) {
                    seenApiKeys.add(k);
                    mergedList.add(msg);
                  }
                }

                // Buat daftar pesan server yang masih "bisa di-match" untuk 1-to-1 deduplikasi
                final List<Message> serverMessagesToMatch = List.from(
                  mergedList,
                );

                for (final localMsg in existingLocal) {
                  // Guard: Jika pesan memiliki roomId yang berbeda dari chat.id saat ini, lewati
                  if (chat.id.isNotEmpty &&
                      chat.id != '0' &&
                      chat.id != 'null') {
                    if (localMsg.roomId.isNotEmpty &&
                        localMsg.roomId != chat.id) {
                      continue;
                    }
                  }

                  // 1. Cek apakah pesan lokal ini sudah ada di mergedList (berdasarkan ID, Alias, atau konten + waktu)
                  final existingServerIdx = mergedList.indexWhere((s) {
                    if (localMsg.id.isNotEmpty &&
                        s.id.isNotEmpty &&
                        s.id == localMsg.id)
                      return true;
                    if (localMsg.idAlias != null &&
                        s.idAlias != null &&
                        s.idAlias == localMsg.idAlias &&
                        s.idAlias!.isNotEmpty)
                      return true;
                    if (s.isMe == localMsg.isMe &&
                        s.messageType == localMsg.messageType) {
                      final cleanS = s.content.trim().toLowerCase().replaceAll(
                        RegExp(r'\s+'),
                        '',
                      );
                      final cleanL = localMsg.content
                          .trim()
                          .toLowerCase()
                          .replaceAll(RegExp(r'\s+'), '');
                      if (cleanS.isNotEmpty &&
                          cleanL.isNotEmpty &&
                          cleanS == cleanL) {
                        if (s.time == localMsg.time) return true;
                        if (s.rawTime.isNotEmpty &&
                            localMsg.rawTime.isNotEmpty) {
                          try {
                            final ta = DateTime.parse(
                              s.rawTime
                                  .replaceFirst(' ', 'T')
                                  .replaceAll('ZZ', 'Z'),
                            );
                            final tb = DateTime.parse(
                              localMsg.rawTime
                                  .replaceFirst(' ', 'T')
                                  .replaceAll('ZZ', 'Z'),
                            );
                            if (ta.difference(tb).inSeconds.abs() <= 90)
                              return true;
                          } catch (_) {}
                        }
                      }
                    }
                    return false;
                  });

                  if (existingServerIdx != -1) {
                    // Pesan sudah ada di server! Jika versi lokal ditandai diedit, pertahankan status editnya.
                    // Konten yang berubah tanpa flag/event edit resmi TIDAK boleh menandai pesan sebagai diedit.
                    final sMsg = mergedList[existingServerIdx];
                    final bool sameServerIdentity = _sharesServerIdentity(
                      localMsg,
                      sMsg,
                    );
                    final bool serverChangedExistingText =
                        sameServerIdentity &&
                        Message.isMeaningfulTextEdit(
                          localMsg.content,
                          sMsg.content,
                        );
                    if (localMsg.isEdited && !sMsg.isEdited) {
                      // Pertahankan hasil edit lokal & badge tanpa bergantung pada
                      // _recentlyEditedTexts (yang kosong setelah restart), jangan
                      // revert ke teks server lama.
                      mergedList[existingServerIdx] = sMsg.copyWith(
                        content: localMsg.content,
                        isEdited: true,
                      );
                      _markMessageAsEditedPersisted(
                        mergedList[existingServerIdx],
                      );
                    } else if (!localMsg.isEdited &&
                        !sMsg.isEdited &&
                        serverChangedExistingText) {
                      // Server mengembalikan teks berbeda untuk pesan yang sama
                      // (identitas server sama) -> edit in-place dari server.
                      mergedList[existingServerIdx] = sMsg.copyWith(
                        isEdited: true,
                      );
                      _markMessageAsEditedPersisted(
                        mergedList[existingServerIdx],
                      );
                    }
                    continue; // Jangan tambahkan duplikat!
                  }

                  // 2. Cari 1 pesan server yang COCOK dan BELUM DI-MATCH di serverMessagesToMatch
                  int matchIdx = serverMessagesToMatch.indexWhere((s) {
                    // a. Pencocokan khusus video / stiker video:
                    final isLocalVideoOrSticker =
                        localMsg.messageType == MessageType.video ||
                        localMsg.messageType == MessageType.sticker ||
                        localMsg.content.contains('Video') ||
                        localMsg.content.contains('Sticker');
                    final isServerVideoOrSticker =
                        s.messageType == MessageType.video ||
                        s.messageType == MessageType.sticker ||
                        s.content.contains('Video') ||
                        s.content.contains('Sticker');

                    if (isLocalVideoOrSticker && isServerVideoOrSticker) {
                      final serverUrl =
                          s.videoUrl ?? s.imageUrl ?? s.documentUrl ?? '';
                      for (final localCandidate in [
                        localMsg.videoUrl,
                        localMsg.imageUrl,
                        localMsg.imagePath,
                      ]) {
                        if (localCandidate == null || localCandidate.isEmpty) {
                          continue;
                        }
                        final localFileName = localCandidate
                            .split('?')
                            .first
                            .split('/')
                            .last;
                        if (serverUrl.isNotEmpty &&
                            (localCandidate == serverUrl ||
                                (localFileName.isNotEmpty &&
                                    serverUrl.contains(localFileName)))) {
                          return true;
                        }
                      }

                      if (s.isMe == localMsg.isMe && s.time == localMsg.time) {
                        return true;
                      }
                      if (s.isMe == localMsg.isMe &&
                          s.rawTime.isNotEmpty &&
                          localMsg.rawTime.isNotEmpty) {
                        try {
                          final ta = DateTime.parse(
                            s.rawTime
                                .replaceFirst(' ', 'T')
                                .replaceAll('ZZ', 'Z'),
                          );
                          final tb = DateTime.parse(
                            localMsg.rawTime
                                .replaceFirst(' ', 'T')
                                .replaceAll('ZZ', 'Z'),
                          );
                          if (ta.difference(tb).inSeconds.abs() <= 90) {
                            return true;
                          }
                        } catch (_) {}
                      }
                    }

                    // b. Pencocokan standar berdasarkan teks & waktu
                    if (s.isMe == localMsg.isMe &&
                        s.content.trim().toLowerCase() ==
                            localMsg.content.trim().toLowerCase()) {
                      if (s.rawTime == localMsg.rawTime || s.id.isEmpty)
                        return true;
                      try {
                        String ta = s.rawTime
                            .replaceFirst(' ', 'T')
                            .replaceAll('ZZ', 'Z');
                        String tb = localMsg.rawTime
                            .replaceFirst(' ', 'T')
                            .replaceAll('ZZ', 'Z');
                        if (!ta.endsWith('Z') &&
                            !ta.contains('+') &&
                            ta.length >= 19)
                          ta += 'Z';
                        if (!tb.endsWith('Z') &&
                            !tb.contains('+') &&
                            tb.length >= 19)
                          tb += 'Z';
                        final dtA = DateTime.parse(ta);
                        final dtB = DateTime.parse(tb);
                        if (dtA.difference(dtB).inMinutes.abs() <= 2) {
                          return true;
                        }
                      } catch (_) {}
                    }
                    // c. Echo reply: identitas pesan yang dikutip sama + waktu berdekatan
                    if (s.isMe == localMsg.isMe &&
                        s.repliedMessage != null &&
                        localMsg.repliedMessage != null &&
                        s.effectiveReplyId != null &&
                        s.effectiveReplyId == localMsg.effectiveReplyId &&
                        _isWithinSeconds(s.rawTime, localMsg.rawTime, 120)) {
                      final cleanS = s.content.trim().toLowerCase().replaceAll(
                        RegExp(r'\s+'),
                        '',
                      );
                      final cleanL = localMsg.content
                          .trim()
                          .toLowerCase()
                          .replaceAll(RegExp(r'\s+'), '');
                      if (cleanS.isEmpty ||
                          cleanL.isEmpty ||
                          cleanS == cleanL ||
                          (cleanL.length >= 3 && cleanS.endsWith(cleanL))) {
                        return true;
                      }
                    }
                    return false;
                  });

                  if (matchIdx != -1) {
                    // Ketemu di serverMessagesToMatch
                    serverMessagesToMatch.removeAt(matchIdx);
                  } else {
                    // Benar-benar pesan lokal baru yang belum tercatat di server
                    mergedList.add(localMsg);
                    debugPrint(
                      'ChatDetail: 🛡️ Mempertahankan pesan lokal: "${localMsg.content}"',
                    );
                  }
                }
                final finalSorted = mergedList;
                finalSorted.sort(Message.compareChronologically);
                // FIX: Konsolidasi pesan edit protokol yang memiliki editTargetId spesifik pada riwayat percakapan
                final Set<Message> protocolMessagesToRemove = {};
                for (final editProtocolMsg in finalSorted) {
                  if (protocolMessagesToRemove.contains(editProtocolMsg))
                    continue;

                  final targetId = editProtocolMsg.editTargetId;
                  // Hanya cari dan gabungkan jika ada targetId terpisah (berbeda dengan ID pesan ini)
                  if (targetId != null &&
                      targetId.isNotEmpty &&
                      targetId != editProtocolMsg.id) {
                    final targetIdx = finalSorted.indexWhere(
                      (m) =>
                          m != editProtocolMsg &&
                          !protocolMessagesToRemove.contains(m) &&
                          (m.id == targetId ||
                              m.idAlias == targetId ||
                              (m.idAlias != null &&
                                  (m.idAlias!.endsWith(targetId) ||
                                      targetId.endsWith(m.idAlias!))) ||
                              (m.id.isNotEmpty &&
                                  (m.id.endsWith(targetId) ||
                                      targetId.endsWith(m.id)))),
                    );

                    if (targetIdx != -1) {
                      final old = finalSorted[targetIdx];
                      final bool isChanged =
                          editProtocolMsg.content.isNotEmpty &&
                          !isUnsupportedWhatsAppContent(
                            editProtocolMsg.content,
                          ) &&
                          editProtocolMsg.content.trim() != old.content.trim();
                      if (isChanged || old.isEdited) {
                        finalSorted[targetIdx] = old.copyWith(
                          content: isChanged
                              ? editProtocolMsg.content
                              : old.content,
                          isEdited: true,
                        );
                      } else {
                        // Protocol edit resmi: tandai diedit meski teks kebetulan sama.
                        finalSorted[targetIdx] = old.copyWith(isEdited: true);
                      }
                      protocolMessagesToRemove.add(editProtocolMsg);
                    }
                  } else if (isUnsupportedWhatsAppContent(
                        editProtocolMsg.content,
                      ) &&
                      editProtocolMsg.messageType == MessageType.text) {
                    protocolMessagesToRemove.add(editProtocolMsg);
                  }
                }
                finalSorted.removeWhere(
                  (m) => protocolMessagesToRemove.contains(m),
                );

                // FIX ANTI-DUPLIKASI FINAL: Gabungkan pesan-pesan yang memiliki pengirim, teks, dan waktu yang sama
                final List<Message> fullyDeduped = [];
                for (final m in finalSorted) {
                  if (protocolMessagesToRemove.contains(m)) continue;
                  if (m.id.isNotEmpty && _deletedMessageIds.contains(m.id))
                    continue;

                  final existingDupIdx = fullyDeduped.indexWhere((existing) {
                    if (m.id.isNotEmpty &&
                        existing.id.isNotEmpty &&
                        m.id == existing.id)
                      return true;
                    if (m.idAlias != null &&
                        existing.idAlias != null &&
                        m.idAlias == existing.idAlias &&
                        m.idAlias!.isNotEmpty)
                      return true;
                    if (m.isMe == existing.isMe &&
                        m.messageType == existing.messageType) {
                      final c1 = m.content.trim().toLowerCase().replaceAll(
                        RegExp(r'\s+'),
                        '',
                      );
                      final c2 = existing.content
                          .trim()
                          .toLowerCase()
                          .replaceAll(RegExp(r'\s+'), '');
                      final bool hasTemp =
                          m.id.isEmpty ||
                          m.id.startsWith('temp_') ||
                          existing.id.isEmpty ||
                          existing.id.startsWith('temp_');
                      final bool hasEditedFlag =
                          m.isEdited || existing.isEdited;
                      if (c1.isNotEmpty && c1 == c2) {
                        if (hasTemp || hasEditedFlag) {
                          if (m.time == existing.time) return true;
                          if (m.rawTime.isNotEmpty &&
                              existing.rawTime.isNotEmpty) {
                            try {
                              final t1 = DateTime.parse(
                                m.rawTime
                                    .replaceFirst(' ', 'T')
                                    .replaceAll('ZZ', 'Z'),
                              ).toUtc();
                              final t2 = DateTime.parse(
                                existing.rawTime
                                    .replaceFirst(' ', 'T')
                                    .replaceAll('ZZ', 'Z'),
                              ).toUtc();
                              if (t1.difference(t2).inSeconds.abs() <=
                                  (hasEditedFlag ? 120 : 90))
                                return true;
                            } catch (_) {}
                          } else if (hasEditedFlag) {
                            return true;
                          }
                        }
                      } else if (hasEditedFlag &&
                          m.isEdited != existing.isEdited &&
                          m.rawTime.isNotEmpty &&
                          existing.rawTime.isNotEmpty) {
                        try {
                          final t1 = DateTime.parse(
                            m.rawTime
                                .replaceFirst(' ', 'T')
                                .replaceAll('ZZ', 'Z'),
                          );
                          final t2 = DateTime.parse(
                            existing.rawTime
                                .replaceFirst(' ', 'T')
                                .replaceAll('ZZ', 'Z'),
                          );
                          if (t1.difference(t2).inSeconds.abs() <= 2) {
                            return true;
                          }
                        } catch (_) {}
                      }
                    }
                    return false;
                  });

                  if (existingDupIdx != -1) {
                    // Update metadata pesan yang sudah ada (pertahankan ID server yang valid & status isEdited)
                    final ex = fullyDeduped[existingDupIdx];
                    final bool isContentChanged =
                        m.content.isNotEmpty &&
                        m.content.trim() != ex.content.trim() &&
                        !isUnsupportedWhatsAppContent(m.content);
                    final bool isServerMeaningfulEdit = _isMeaningfulServerEdit(
                      existing: ex,
                      incomingContent: m.content,
                      sameServerIdentity: _sharesServerIdentity(ex, m),
                    );
                    // Jangan timpa pesan yang sudah berstatus diedit dengan konten lama dari pesan yang belum diedit
                    final bool takeEditedContent =
                        m.isEdited ||
                        isServerMeaningfulEdit ||
                        (isContentChanged && !ex.isEdited);
                    final bool finalIsEdited =
                        ex.isEdited || m.isEdited || isServerMeaningfulEdit;
                    final bool exIsTemp =
                        ex.id.isEmpty || ex.id.startsWith('temp_');
                    fullyDeduped[existingDupIdx] = ex.copyWith(
                      id: exIsTemp && m.id.isNotEmpty ? m.id : ex.id,
                      idAlias:
                          (m.idAlias != null &&
                              m.idAlias!.isNotEmpty &&
                              (ex.idAlias == null || ex.idAlias!.isEmpty))
                          ? m.idAlias
                          : ex.idAlias,
                      time: exIsTemp && m.time.isNotEmpty ? m.time : ex.time,
                      rawTime: exIsTemp && m.rawTime.isNotEmpty
                          ? m.rawTime
                          : ex.rawTime,
                      content: takeEditedContent ? m.content : ex.content,
                      isEdited: finalIsEdited,
                      ack: m.ack > ex.ack ? m.ack : ex.ack,
                      status: m.ack >= 3 ? MessageStatus.delivered : ex.status,
                    );
                  } else {
                    fullyDeduped.add(m);
                  }
                }

                _messages = fullyDeduped
                    .map(
                      (m) => _isPersistedEditedMessage(m) && !m.isEdited
                          ? m.copyWith(isEdited: true)
                          : m,
                    )
                    .toList();

                // FIX: Populate missing reply content from local list jika server gagal mengembalikan isi ReplyMsg
                for (int i = 0; i < _messages.length; i++) {
                  final msg = _messages[i];
                  if (msg.repliedMessage != null &&
                      msg.repliedMessage!.content == 'Pesan terkait...') {
                    final originalId = msg.repliedMessage!.id;
                    try {
                      final originalMsg = _messages.firstWhere(
                        (m) => m.id == originalId || m.idAlias == originalId,
                      );
                      if (originalMsg.content.isNotEmpty) {
                        _messages[i] = msg.copyWith(
                          repliedMessage: msg.repliedMessage!.copyWith(
                            content: originalMsg.content,
                          ),
                        );
                      }
                    } catch (_) {}
                  }
                }
              }
              // *** MERGE LOCAL SENT CACHE ***
              // Tambahkan pesan yang sudah dikirim tapi belum dikonfirmasi server
              final cache = _localSentCache[_localSentKey] ?? [];
              debugPrint(
                'LocalCache: Found ${cache.length} items in cache for ${chat.id} before filter.',
              );

              // Bersihkan cache yang sudah > 2 jam atau sudah dihapus user
              final activeCache = cache
                  .where(
                    (c) =>
                        DateTime.now().difference(c.addedAt).inHours < 2 &&
                        (c.message.id.isEmpty ||
                            !_deletedMessageIds.contains(c.message.id)),
                  )
                  .toList();

              final List<_CachedSentMessage> remainingCache = [];
              final serverMatchedIndices = <int>{};

              for (final cached in activeCache) {
                final cContent = cached.message.content.trim().toLowerCase();
                final cTime = cached.message.time;

                // Cari 1-to-1 match dengan pesan dari server (cek teks & jam yang sama, dengan toleransi 2 menit)
                int matchIdx = _messages.indexWhere((m) {
                  int idx = _messages.indexOf(m);
                  if (serverMatchedIndices.contains(idx)) return false;

                  // Pencocokan khusus media Video / Sticker di LocalSentCache:
                  if ((cached.message.messageType == MessageType.video ||
                          cached.message.messageType == MessageType.sticker) &&
                      (m.messageType == cached.message.messageType ||
                          m.messageType == MessageType.video) &&
                      m.isMe == cached.message.isMe) {
                    final mUrl =
                        m.videoUrl ?? m.imageUrl ?? m.documentUrl ?? '';
                    for (final cRaw in [
                      cached.message.imageUrl,
                      cached.message.videoUrl,
                      cached.message.imagePath,
                    ]) {
                      if (cRaw == null || cRaw.isEmpty) continue;
                      final cName = cRaw.split('?').first.split('/').last;
                      if (mUrl.isNotEmpty &&
                          (cRaw == mUrl ||
                              (cName.isNotEmpty && mUrl.contains(cName)))) {
                        return true;
                      }
                    }
                    if (m.time == cTime ||
                        (cached.message.id.isNotEmpty &&
                            m.id == cached.message.id)) {
                      return true;
                    }
                    if (m.rawTime.isNotEmpty &&
                        cached.message.rawTime.isNotEmpty) {
                      try {
                        final mt = DateTime.parse(
                          m.rawTime
                              .replaceFirst(' ', 'T')
                              .replaceAll('ZZ', 'Z'),
                        );
                        final ct = DateTime.parse(
                          cached.message.rawTime
                              .replaceFirst(' ', 'T')
                              .replaceAll('ZZ', 'Z'),
                        );
                        if (mt.difference(ct).inMinutes.abs() <= 2) return true;
                      } catch (_) {}
                    }
                  }

                  // FIX: Cek ID pesan terlebih dahulu. Jika ID sama, ini adalah pesan yang sama (meski diedit)
                  if (cached.message.id.isNotEmpty &&
                      m.id.isNotEmpty &&
                      m.id == cached.message.id) {
                    return true;
                  }

                  if (!m.isMe || m.content.trim().toLowerCase() != cContent)
                    return false;
                  if (m.time == cTime) return true;

                  // Toleransi perbedaan waktu (delay server)
                  if (m.rawTime.isNotEmpty &&
                      cached.message.rawTime.isNotEmpty) {
                    try {
                      final mt = DateTime.parse(
                        m.rawTime.replaceFirst(' ', 'T').replaceAll('ZZ', 'Z'),
                      );
                      final ct = DateTime.parse(
                        cached.message.rawTime
                            .replaceFirst(' ', 'T')
                            .replaceAll('ZZ', 'Z'),
                      );
                      if (mt.difference(ct).inMinutes.abs() <= 2) return true;
                    } catch (_) {}
                  }
                  return false;
                });

                if (matchIdx != -1) {
                  serverMatchedIndices.add(matchIdx);
                  debugPrint(
                    'LocalCache: Server ALREADY HAS "${cached.message.content}". Dropping from cache.',
                  );
                } else {
                  remainingCache.add(cached);
                  _messages.add(cached.message);
                  debugPrint(
                    'LocalCache: INJECTED: "${cached.message.content}"',
                  );
                }
              }

              // Update cache hanya dengan pesan yang benar-benar belum masuk server
              _localSentCache[_localSentKey] = remainingCache;
              debugPrint(
                'LocalCache: Cache updated. ${remainingCache.length} items remaining.',
              );

              // *** MERGE SIGNALR CACHE (TELEGRAM/WA DELAY FIX) ***
              final currentRoomIdExt = chat.id.contains('_')
                  ? chat.id.split('_').last
                  : chat.id;

              // ONLY add fallback IDs if it's Telegram, otherwise strict RoomId checking for WhatsApp
              final possibleRoomIds = <String>{chat.id, currentRoomIdExt};
              if (currentRoomIdExt.isNotEmpty)
                possibleRoomIds.add(currentRoomIdExt);

              if (isTelegram) {
                final numericChatId = chat.id.replaceAll(RegExp(r'[^0-9]'), '');
                if (chat.contactId.isNotEmpty)
                  possibleRoomIds.add(chat.contactId);
                if (chat.groupId.isNotEmpty) possibleRoomIds.add(chat.groupId);
                if (chat.ctRealId.isNotEmpty)
                  possibleRoomIds.add(chat.ctRealId);
                if (numericChatId.isNotEmpty)
                  possibleRoomIds.add(numericChatId);
              }

              for (final rId in possibleRoomIds) {
                final recentMsgs = SignalRService().getRecentMessagesForRoom(
                  rId,
                );
                for (final recent in recentMsgs) {
                  final messageData =
                      recent['message'] as Map<String, dynamic>? ?? {};
                  final senderData = recent['sender'] as Map<String, dynamic>?;
                  final parsedMsg = _normalizeMessageDirection(
                    Message.fromJson(
                      messageData,
                      currentUserEmail,
                      tenantId: _chatService.currentTenantId,
                      contactId: chat.contactId,
                    ),
                  );
                  Message newMsg = parsedMsg.copyWith(
                    status: MessageStatus.read,
                  );
                  // Echo reply yang arahnya salah dari server tetap dianggap pesan kita
                  if (!newMsg.isMe &&
                      _matchesRecentOwnReplyEcho(
                        newMsg.content,
                        rawTime: newMsg.rawTime,
                        replyTargetId: newMsg.effectiveReplyId,
                      )) {
                    newMsg = newMsg.copyWith(isMe: true);
                  }

                  // FILTER: Jangan injeksi pesan Telegram "Saved Messages"
                  final sdrName =
                      (senderData?['Name'] ??
                              messageData['Sender'] ??
                              messageData['SenderName'] ??
                              '')
                          .toString()
                          .toLowerCase();
                  if (sdrName == 'saved messages' ||
                      sdrName == 'pesan tersimpan') {
                    continue; // Skip Telegram Saved Messages
                  }

                  // FILTER: Strict Account Isolation untuk Injeksi SignalR
                  if (chat.accountId.isNotEmpty && !isTelegram) {
                    if (newMsg.roomId.isEmpty ||
                        (newMsg.roomId != chat.id &&
                            int.tryParse(newMsg.roomId) == null)) {
                      final fromStr = newMsg.fromId?.toString() ?? '';
                      final toStr = newMsg.toId?.toString() ?? '';
                      if (fromStr != chat.accountId &&
                          toStr != chat.accountId) {
                        debugPrint(
                          'ChatDetail: 🛡️ Blocked SignalR cache message ${newMsg.id} from another channel!',
                        );
                        continue; // Skip pesan ini karena milik channel lain
                      }
                    }
                  }

                  // FILTER: Skip pesan yang sudah dihapus oleh user
                  if (newMsg.id.isNotEmpty &&
                      _deletedMessageIds.contains(newMsg.id)) {
                    continue;
                  }

                  // Cek apakah sudah ada di _messages (termasuk idAlias & echo reply keluar)
                  final exists =
                      _matchesRecentOwnReplyEcho(
                        newMsg.content,
                        rawTime: newMsg.rawTime,
                        replyTargetId: newMsg.effectiveReplyId,
                      ) ||
                      _messages.any(
                        (m) =>
                            (m.id.isNotEmpty &&
                                newMsg.id.isNotEmpty &&
                                m.id == newMsg.id) ||
                            (m.idAlias != null &&
                                m.idAlias!.isNotEmpty &&
                                (m.idAlias == newMsg.idAlias ||
                                    m.idAlias == newMsg.id)) ||
                            (newMsg.idAlias != null &&
                                newMsg.idAlias!.isNotEmpty &&
                                m.id == newMsg.idAlias) ||
                            (m.content == newMsg.content &&
                                m.time == newMsg.time),
                      );
                  if (!exists) {
                    debugPrint(
                      'ChatDetail: ⚡ INJECTING cached SignalR message ${newMsg.id} (${newMsg.content}) due to API delay',
                    );

                    // FIX: Populate missing reply content from local list untuk pesan realtime masuk
                    if (newMsg.repliedMessage != null &&
                        newMsg.repliedMessage!.content == 'Pesan terkait...') {
                      final originalId = newMsg.repliedMessage!.id;
                      try {
                        final originalMsg = _messages.firstWhere(
                          (m) => m.id == originalId || m.idAlias == originalId,
                        );
                        if (originalMsg.content.isNotEmpty) {
                          newMsg = newMsg.copyWith(
                            repliedMessage: newMsg.repliedMessage!.copyWith(
                              content: originalMsg.content,
                            ),
                          );
                        }
                      } catch (_) {}
                    }

                    _messages.add(newMsg);
                  }
                }
              }

              // Lakukan sorting ulang setelah injeksi cache
              _messages.sort(Message.compareChronologically);
              _invalidateDisplayMessagesCache();
              _savePersistentMessages();
            }
          });
          if (!response.isError && _messages.isNotEmpty) {
            _injectLocalReplies(_messages).then((_) {
              if (mounted) {
                setState(() {});
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _handleInitialScroll();
                });
              }
            });

            _syncLastMessageToProvider();
          }
          // Mulai polling setelah pesan awal selesai dimuat
          if (mounted) _startChatSyncPolling();
        });
      }
    }
  }

  /// Sinkronisasi pesan terakhir secara akurat ke ChatProvider (Chat List)
  void _syncLastMessageToProvider() {
    if (_messages.isEmpty) return;
    final chatProv =
        _chatProvider ??
        (mounted ? Provider.of<ChatProvider>(context, listen: false) : null);
    if (chatProv == null) return;

    final realMessages = _messages.where((m) {
      if (m.isSystemMessage || m.content == 'Site.Inbox.DeletedMessage') {
        return false;
      }
      if (m.id.isNotEmpty && _deletedMessageIds.contains(m.id)) {
        return false;
      }
      final lower = m.content.toLowerCase();
      return !lower.contains('site.inbox.') &&
          !lower.contains('percakapan di-assign') &&
          !lower.contains('percakapan diselesaikan') &&
          !lower.contains('pemberitahuan sistem');
    }).toList();

    if (realMessages.isNotEmpty) {
      final lastMsg = realMessages.last;
      String newContent = lastMsg.content;
      String typeStr = '1';
      if (lastMsg.messageType == MessageType.image) {
        final cleaned = newContent
            .replaceAll('📷', '')
            .replaceAll('🖼️', '')
            .replaceAll('🖼', '')
            .replaceAll(RegExp(r'^(Photo|Foto)\s*', caseSensitive: false), '')
            .trim();
        newContent = cleaned.isNotEmpty ? '📷 $cleaned' : '📷 Foto';
        typeStr = '3';
      } else if (lastMsg.messageType == MessageType.voice) {
        newContent = '🎤 Pesan Suara';
        typeStr = '2';
      } else if (lastMsg.messageType == MessageType.video) {
        final cleaned = newContent
            .replaceAll('🎬', '')
            .replaceAll('🎥', '')
            .replaceAll('📹', '')
            .replaceAll('Video', '')
            .trim();
        newContent = '🎬 Video${cleaned.isNotEmpty ? ' $cleaned' : ''}';
        typeStr = '4';
      } else if (lastMsg.messageType == MessageType.document) {
        if (!newContent.contains('📄') && !newContent.contains('📁')) {
          newContent = '📄 $newContent';
        }
        typeStr = '5';
      } else if (lastMsg.messageType == MessageType.sticker) {
        newContent = '🌟 Sticker';
        typeStr = '16';
      }

      if (chat.lastMessage == newContent &&
          chat.lastMessageType == typeStr &&
          chat.isLastMessageFromMe == lastMsg.isMe) {
        return; // Sudah up to date, lewati update provider redundan
      }

      chatProv.updateLocalLastMessage(
        chat.id,
        newContent,
        lastMessageType: typeStr,
        isFromMe: lastMsg.isMe,
        updateTimeAndPosition: false,
        overrideTime: lastMsg.rawTime.isNotEmpty ? lastMsg.rawTime : null,
        isDeletion: _deletedMessageIds.isNotEmpty,
      );
    } else {
      chatProv.updateLocalLastMessage(
        chat.id,
        '',
        lastMessageType: '1',
        updateTimeAndPosition: false,
        isDeletion: _deletedMessageIds.isNotEmpty,
      );
    }
  }

  // FITUR: Sinkronisasi Pesan Latar Belakang (Ack Polling)
  // FUNGSI: Memulai proses polling interval untuk memperbarui status baca/terkirim (ack) pada pesan, jika koneksi real-time tidak memadai.
  // FITUR 4: Timer polling untuk memperbarui status centang di layar secara berkala.
  // [ACTION: ACK_POLLING] - Proses sinkronisasi status pesan di background
  bool _isSyncingMessages = false;
  bool _hasPendingSync = false;

  // FITUR: Sinkronisasi Pesan Instan & Latar Belakang
  // FUNGSI: Mengambil pesan terbaru dari server secara langsung (dipicu oleh event TerimaSubSpv atau timer polling berkala)
  Future<void> _fetchLatestMessagesImmediately({int take = 25}) async {
    if (!mounted) return;
    if (_isSyncingMessages) {
      _hasPendingSync = true;
      return;
    }
    _isSyncingMessages = true;
    try {
      final isTelegram =
          chat.chId == '2' ||
          chat.channelType.toLowerCase().contains('telegram') ||
          chat.channelName.toLowerCase().contains('telegram');

      final currentUserEmail = _currentUserEmail.isNotEmpty
          ? _currentUserEmail
          : (_authProvider?.currentUser ??
                (mounted
                    ? Provider.of<AuthProvider>(
                        context,
                        listen: false,
                      ).currentUser
                    : '') ??
                '');
      final response = await _chatService.getMessageHistory(
        chat.id,
        currentUserEmail,
        take: take,
        contactId: chat.contactId,
        groupId: chat.groupId,
        ctRealId: chat.ctRealId,
        link: chat.link,
        isTelegram: isTelegram,
      );
      if (!mounted) return;

      if (!response.isError && response.data != null) {
        final List<Message> newMessages = List<Message>.from(
          (response.data ?? [])
              .where((m) => m.id.isEmpty || !_deletedMessageIds.contains(m.id))
              .map(_normalizeMessageDirection),
        );

        debugPrint(
          'ChatSync: Fetched ${newMessages.length} filtered messages. Matching...',
        );
        setState(() {
          bool hasNewMessages = false;
          final currentIds = _messages
              .map((m) => m.id)
              .where((id) => id.isNotEmpty)
              .toSet();

          // 1. Match locally sent messages (without ID) to server messages FIRST
          final matchedServerIds =
              <
                String
              >{}; // Lacak ID server yang sudah dicocokkan untuk mencegah duplikasi klaim

          for (var i = 0; i < _messages.length; i++) {
            final oldMsg = _messages[i];
            if (oldMsg.isMe &&
                (oldMsg.id.isEmpty || oldMsg.id.startsWith('temp_')) &&
                oldMsg.ack != 4) {
              final newMsgIdx = newMessages.indexWhere((m) {
                if (!m.isMe)
                  return false; // Harus sama-sama dari pengirim (isMe)
                if (m.id.isNotEmpty && matchedServerIds.contains(m.id))
                  return false; // Jangan cocokkan ke pesan server yang sudah diklaim!
                if (m.id.isNotEmpty && currentIds.contains(m.id))
                  return false; // Jangan cocokkan ke pesan lawas yang sudah ada di memori lokal!

                // 1. Coba cocokkan berdasarkan konten teks (HANYA UNTUK PESAN TEKS)
                if (oldMsg.messageType == MessageType.text &&
                    m.messageType == MessageType.text) {
                  final mClean = m.content
                      .replaceAll(RegExp(r'\s+'), '')
                      .toLowerCase();
                  final oldClean = oldMsg.content
                      .replaceAll(RegExp(r'\s+'), '')
                      .toLowerCase();

                  // Pencocokan persis (exact match)
                  if (mClean == oldClean) {
                    // Pastikan jam-nya sama agar tidak tertukar dengan pesan masa lalu yang kebetulan teksnya persis
                    if (m.time == oldMsg.time) return true;
                  }

                  // Pencocokan sebagian (hanya aman jika pesannya panjang, misalnya > 5 karakter)
                  // dan waktunya harus SANGAT berdekatan (jam/menit sama)
                  if (oldClean.length > 5 &&
                      (mClean.contains(oldClean) ||
                          oldClean.contains(mClean))) {
                    if (m.time == oldMsg.time) {
                      debugPrint(
                        'AckPolling MATCH: Partial text match successful for ID ${m.id}',
                      );
                      return true;
                    }
                  }
                }

                // 2. Coba cocokkan berdasarkan URL (jika sudah ada response.data dari upload)
                final oldUrl =
                    oldMsg.documentUrl ??
                    oldMsg.imageUrl ??
                    oldMsg.videoUrl ??
                    oldMsg.audioPath;
                if (oldUrl != null && oldUrl.isNotEmpty) {
                  if (oldUrl == m.documentUrl ||
                      oldUrl == m.imageUrl ||
                      oldUrl == m.videoUrl ||
                      oldUrl == m.audioPath) {
                    return true;
                  }
                }

                // 3. Coba cocokkan berdasarkan nama file lampiran (gambar/dokumen/voice/video)
                if (oldMsg.messageType == MessageType.document) {
                  if (oldMsg.documentName != null) {
                    final docName = oldMsg.documentName!;
                    // Server mungkin mengubah BodyType=5 menjadi Type=3 (Image) atau Type=4 (Video)
                    if (m.documentUrl?.contains(docName) == true ||
                        m.imageUrl?.contains(docName) == true ||
                        m.videoUrl?.contains(docName) == true) {
                      return true;
                    }
                  }
                } else if (oldMsg.messageType == MessageType.image) {
                  if (oldMsg.imagePath != null) {
                    final localFileName = oldMsg.imagePath!.split('/').last;
                    if (m.imageUrl?.contains(localFileName) == true ||
                        m.documentUrl?.contains(localFileName) == true) {
                      return true;
                    }
                  }
                } else if (oldMsg.messageType == MessageType.voice) {
                  if (oldMsg.audioPath != null) {
                    final localFileName = oldMsg.audioPath!.split('/').last;
                    if (m.audioPath?.contains(localFileName) == true ||
                        m.documentUrl?.contains(localFileName) == true) {
                      return true;
                    }
                  }
                } else if (oldMsg.messageType == MessageType.video ||
                    oldMsg.messageType == MessageType.sticker) {
                  for (final rawCheck in [
                    oldMsg.videoUrl,
                    oldMsg.imageUrl,
                    oldMsg.imagePath,
                  ]) {
                    if (rawCheck == null || rawCheck.isEmpty) continue;
                    final localFileName = rawCheck
                        .split('?')
                        .first
                        .split('/')
                        .last;
                    if (localFileName.isNotEmpty &&
                        (m.videoUrl?.contains(localFileName) == true ||
                            m.imageUrl?.contains(localFileName) == true ||
                            m.documentUrl?.contains(localFileName) == true)) {
                      return true;
                    }
                  }
                  if (m.messageType == oldMsg.messageType &&
                      oldMsg.rawTime.isNotEmpty &&
                      m.rawTime.isNotEmpty) {
                    try {
                      final tOld = DateTime.parse(
                        oldMsg.rawTime
                            .replaceFirst(' ', 'T')
                            .replaceAll('ZZ', 'Z'),
                      );
                      final tNew = DateTime.parse(
                        m.rawTime.replaceFirst(' ', 'T').replaceAll('ZZ', 'Z'),
                      );
                      if (tNew.difference(tOld).inSeconds.abs() <= 90) {
                        return true;
                      }
                    } catch (_) {}
                  }
                }

                // RACE CONDITION FALLBACK 1: Tipe media berubah
                if (!currentIds.contains(m.id) &&
                    oldMsg.messageType != MessageType.text &&
                    m.messageType != MessageType.text) {
                  if (m.time == oldMsg.time) return true;
                }

                return false;
              });

              if (newMsgIdx != -1) {
                debugPrint(
                  'AckPolling: Berhasil mencocokkan oldMsg (Type: ${oldMsg.messageType}) -> Index Server: $newMsgIdx',
                );
                final updatedMsg = newMessages[newMsgIdx];
                if (updatedMsg.id.isNotEmpty) {
                  matchedServerIds.add(
                    updatedMsg.id,
                  ); // Tandai sebagai sudah diklaim

                  // FIX: Jangan pernah timpa messageType media jika pesan lokal sudah punya tipe yang jelas (kecuali teks).
                  // Server sering mengklasifikasikan ulang file audio/dokumen secara salah (misal gambar jadi voice note).
                  // Prioritas 100%: tipe lokal menang!
                  final resolvedType =
                      _messages[i].messageType != MessageType.text
                      ? _messages[i].messageType
                      : updatedMsg.messageType;

                  _messages[i] = _messages[i].copyWith(
                    id: updatedMsg.id,
                    idAlias: updatedMsg.idAlias ?? _messages[i].idAlias,
                    editTargetId:
                        updatedMsg.editTargetId ?? _messages[i].editTargetId,
                    isEdited: updatedMsg.isEdited || _messages[i].isEdited,
                    ack: updatedMsg.ack,
                    status: updatedMsg.ack >= 3
                        ? MessageStatus.delivered
                        : MessageStatus.sent,
                    messageType: resolvedType,
                    imageUrl: resolvedType == MessageType.image
                        ? (_messages[i].imagePath ?? updatedMsg.imageUrl)
                        : updatedMsg.imageUrl,
                    videoUrl: resolvedType == MessageType.video
                        ? ((_messages[i].imagePath != null &&
                                  File(_messages[i].imagePath!).existsSync())
                              ? _messages[i].imagePath
                              : ((_messages[i].videoUrl != null &&
                                        File(
                                          _messages[i].videoUrl!,
                                        ).existsSync())
                                    ? _messages[i].videoUrl
                                    : (VideoPlayerScreen.findLocalVideo(
                                            updatedMsg.videoUrl,
                                          ) ??
                                          updatedMsg.videoUrl)))
                        : updatedMsg.videoUrl,
                    imagePath: _messages[i].imagePath ?? updatedMsg.imagePath,
                    documentUrl: updatedMsg.documentUrl,
                    audioPath: resolvedType == MessageType.voice
                        ? ((_messages[i].audioPath != null &&
                                  File(_messages[i].audioPath!).existsSync())
                              ? _messages[i].audioPath
                              : updatedMsg.audioPath)
                        : updatedMsg.audioPath,
                    audioDuration: _messages[i].audioDuration > 0
                        ? _messages[i].audioDuration
                        : updatedMsg.audioDuration,
                  );

                  if (resolvedType == MessageType.video &&
                      updatedMsg.videoUrl != null) {
                    final local =
                        _messages[i].imagePath ?? _messages[i].videoUrl;
                    if (local != null && File(local).existsSync()) {
                      VideoPlayerScreen.registerLocalVideo(
                        updatedMsg.videoUrl!,
                        local,
                      );
                    }
                  }
                  // UPDATE: Save local reply if this message had a repliedMessage
                  if (_messages[i].repliedMessage != null) {
                    _saveLocalReplyContext(
                      updatedMsg.id,
                      _messages[i].repliedMessage!,
                    );
                  }

                  // REMOVE DARI CACHE LOKAL KARENA SUDAH DIKONFIRMASI SERVER
                  final cacheList = _localSentCache[_localSentKey];
                  if (cacheList != null) {
                    int removeIdx = cacheList.indexWhere(
                      (c) =>
                          c.message.content.trim().toLowerCase() ==
                              _messages[i].content.trim().toLowerCase() &&
                          c.message.time == _messages[i].time,
                    );
                    if (removeIdx != -1) {
                      cacheList.removeAt(removeIdx);
                      debugPrint(
                        'LocalCache: Dihapus dari cache via AckPolling karena sudah dikonfirmasi ID-nya.',
                      );
                    }
                  }
                }
              }
            } else if (oldMsg.isMe &&
                oldMsg.id.isNotEmpty &&
                oldMsg.repliedMessage != null) {
              // Pesan sudah memiliki ID (mungkin dari echo-back SignalR),
              // pastikan context reply-nya tetap disave ke local cache.
              _saveLocalReplyContext(oldMsg.id, oldMsg.repliedMessage!);
            }
          }

          // 2. Add or update messages from server
          final updatedCurrentIds = _messages
              .map((m) => m.id)
              .where((id) => id.isNotEmpty)
              .toSet();
          // Juga kumpulkan konten dari pesan lokal yang BELUM punya ID (masih pending)
          // Ini mencegah duplikasi saat pesan lokal gagal dicocokkan di Step 1
          final pendingLocalContents = _messages
              .where(
                (m) => m.isMe && (m.id.isEmpty || m.id.startsWith('temp_')),
              )
              .map((m) => m.content.trim().toLowerCase())
              .toSet();

          // Lakukan sorting lokal untuk memastikan urutan sesuai waktu
          final sortedList = List<Message>.from(newMessages);
          sortedList.sort((a, b) {
            if (a.rawTime.isEmpty || b.rawTime.isEmpty) return 0;
            try {
              String ta = a.rawTime;
              String tb = b.rawTime;
              if (!ta.endsWith('Z') && !ta.contains('+') && ta.length >= 19)
                ta += 'Z';
              if (!tb.endsWith('Z') && !tb.contains('+') && tb.length >= 19)
                tb += 'Z';
              return DateTime.parse(ta).compareTo(DateTime.parse(tb));
            } catch (_) {
              return 0;
            }
          });

          final List<Message> newCustomerIncomingMessages = [];
          final listForMerge = sortedList.map((rawMsg) {
            if (!rawMsg.isMe &&
                (_matchesPendingLocalSent(
                      rawMsg.content,
                      fromId: rawMsg.fromId,
                      rawTime: rawMsg.rawTime,
                    ) ||
                    _matchesRecentOwnReplyEcho(
                      rawMsg.content,
                      rawTime: rawMsg.rawTime,
                      replyTargetId: rawMsg.effectiveReplyId,
                    ))) {
              return rawMsg.copyWith(isMe: true);
            }
            return rawMsg;
          });
          for (final msg in listForMerge) {
            if (msg.id.isNotEmpty && _deletedMessageIds.contains(msg.id)) {
              continue; // Abaikan pesan yang sudah dihapus oleh pengguna
            }

            // EDIT PROTOCOL MESSAGE WITH TARGET ID (misal: WhatsApp protocolMessage atau event edit dengan targetId terpisah)
            final bool isEditProtocolMsg =
                msg.editTargetId != null &&
                msg.editTargetId!.isNotEmpty &&
                msg.editTargetId != msg.id;

            if (isEditProtocolMsg) {
              final targetIdx = _findExistingMessageIndex(
                id: msg.editTargetId,
                editTargetId: msg.editTargetId,
              );
              if (targetIdx != -1) {
                final oldMsg = _messages[targetIdx];
                final bool isContentChanged =
                    msg.content.isNotEmpty &&
                    msg.content.trim() != oldMsg.content.trim() &&
                    !isUnsupportedWhatsAppContent(msg.content);
                if (isContentChanged || !oldMsg.isEdited) {
                  _messages[targetIdx] = oldMsg.copyWith(
                    content: isContentChanged ? msg.content : oldMsg.content,
                    isEdited: true,
                  );
                  hasNewMessages = true;
                  debugPrint(
                    'ChatSync: ✏️ Updated edited message targetIdx=$targetIdx -> "${msg.content}"',
                  );
                }
              }
              updatedCurrentIds.add(msg.id);
              continue; // Jangan tambahkan protocol event sebagai bubble baru
            }

            // Suppress unsupported dummy messages
            if (isUnsupportedWhatsAppContent(msg.content) &&
                msg.messageType == MessageType.text) {
              updatedCurrentIds.add(msg.id);
              continue;
            }

            // IN-PLACE CONTENT UPDATE CHECK FOR EXISTING MESSAGES:
            // Jika pesan sudah ada di _messages (berdasarkan ID), tetapi konten teksnya di server telah diperbarui/diedit:
            if (msg.id.isNotEmpty && updatedCurrentIds.contains(msg.id)) {
              final existingIdx = _messages.indexWhere(
                (m) =>
                    (m.id.isNotEmpty && m.id == msg.id) ||
                    (m.idAlias != null &&
                        msg.idAlias != null &&
                        m.idAlias == msg.idAlias &&
                        m.idAlias!.isNotEmpty),
              );
              if (existingIdx != -1) {
                final oldMsg = _messages[existingIdx];
                final bool isContentChanged =
                    msg.content.isNotEmpty &&
                    msg.content.trim() != oldMsg.content.trim() &&
                    !isUnsupportedWhatsAppContent(msg.content);
                final bool isServerMeaningfulEdit = _isMeaningfulServerEdit(
                  existing: oldMsg,
                  incomingContent: msg.content,
                  sameServerIdentity: _sharesServerIdentity(oldMsg, msg),
                );
                final updatedAck = msg.ack > oldMsg.ack ? msg.ack : oldMsg.ack;
                final bool updatedEdited =
                    msg.isEdited || oldMsg.isEdited || isServerMeaningfulEdit;
                // Jika versi lokal sudah diedit tetapi server masih mengembalikan versi lama tanpa flag edit,
                // pertahankan teks yang sudah diedit agar tidak ter-revert!
                final bool shouldTakeServerContent =
                    msg.isEdited ||
                    (isContentChanged &&
                        (isServerMeaningfulEdit || !oldMsg.isEdited));
                final String finalContent = shouldTakeServerContent
                    ? msg.content
                    : oldMsg.content;
                if ((shouldTakeServerContent && isContentChanged) ||
                    updatedEdited != oldMsg.isEdited ||
                    updatedAck != oldMsg.ack) {
                  _messages[existingIdx] = oldMsg.copyWith(
                    idAlias: (msg.idAlias != null && msg.idAlias!.isNotEmpty)
                        ? msg.idAlias
                        : oldMsg.idAlias,
                    content: finalContent,
                    isEdited: updatedEdited,
                    ack: updatedAck,
                    status: updatedAck >= 3
                        ? MessageStatus.delivered
                        : msg.status,
                  );
                  if ((shouldTakeServerContent && isContentChanged) ||
                      updatedEdited != oldMsg.isEdited) {
                    hasNewMessages = true;
                  }
                  debugPrint(
                    'ChatSync: ✏️ Updated existing message in-place at index $existingIdx -> "$finalContent"',
                  );
                }
              }
              continue;
            }

            if (msg.id.isNotEmpty && !updatedCurrentIds.contains(msg.id)) {
              // FIX: Cocokkan dengan pesan lokal yang belum punya ID nyata (kosong atau 'temp_')
              // Mencegah duplikasi ganda ketika TerimaPesan memberikan ID temp_ lalu AckPolling memberikan ID asli.
              // JANGAN gugurkan pesan asli yang memiliki ID server nyata yang berbeda.
              bool matchedPending = false;
              if (msg.isMe) {
                final cleanNew = msg.content.trim().toLowerCase().replaceAll(
                  RegExp(r'\s+'),
                  '',
                );
                final matchIdx = _messages.indexWhere((m) {
                  if (!m.isMe || (!m.id.isEmpty && !m.id.startsWith('temp_')))
                    return false;
                  final cleanM = m.content.trim().toLowerCase().replaceAll(
                    RegExp(r'\s+'),
                    '',
                  );

                  if ((cleanM.isNotEmpty &&
                          cleanNew.isNotEmpty &&
                          (cleanM == cleanNew ||
                              cleanNew.contains(cleanM) ||
                              cleanM.contains(cleanNew))) ||
                      Message.isLocationMatch(m.content, msg.content)) {
                    return true;
                  }

                  if (msg.messageType != MessageType.text &&
                      m.messageType == msg.messageType) {
                    if (m.time == msg.time) return true;
                    // FIX: Cocokkan video / stiker berdasarkan URL/nama file atau toleransi waktu 90 detik
                    if (m.messageType == MessageType.video ||
                        m.messageType == MessageType.sticker) {
                      for (final rawLocal in [
                        m.imageUrl,
                        m.videoUrl,
                        m.imagePath,
                      ]) {
                        if (rawLocal == null || rawLocal.isEmpty) continue;
                        final fName = rawLocal.split('?').first.split('/').last;
                        if (fName.isNotEmpty &&
                            (msg.videoUrl?.contains(fName) == true ||
                                msg.imageUrl?.contains(fName) == true ||
                                msg.documentUrl?.contains(fName) == true)) {
                          return true;
                        }
                      }
                      if (m.rawTime.isNotEmpty && msg.rawTime.isNotEmpty) {
                        try {
                          final tm = DateTime.parse(
                            m.rawTime
                                .replaceFirst(' ', 'T')
                                .replaceAll('ZZ', 'Z'),
                          );
                          final tn = DateTime.parse(
                            msg.rawTime
                                .replaceFirst(' ', 'T')
                                .replaceAll('ZZ', 'Z'),
                          );
                          if (tn.difference(tm).inSeconds.abs() <= 90) {
                            return true;
                          }
                        } catch (_) {}
                      }
                    }
                    // FIX: Cocokkan voice note berdasarkan nama file audio
                    if (m.messageType == MessageType.voice &&
                        m.audioPath != null &&
                        msg.audioPath != null) {
                      final nameLocal = m.audioPath!
                          .split('?')
                          .first
                          .split('/')
                          .last;
                      final nameServer = msg.audioPath!
                          .split('?')
                          .first
                          .split('/')
                          .last;
                      if (nameLocal.isNotEmpty &&
                          nameServer.isNotEmpty &&
                          (nameLocal == nameServer ||
                              nameServer.contains(nameLocal) ||
                              nameLocal.contains(nameServer))) {
                        return true;
                      }
                    }
                  }

                  return false;
                });

                if (matchIdx != -1) {
                  final existingMsg = _messages[matchIdx];
                  final keepAudioPath =
                      existingMsg.messageType == MessageType.voice &&
                          existingMsg.audioPath != null &&
                          existingMsg.audioPath!.isNotEmpty &&
                          File(existingMsg.audioPath!).existsSync()
                      ? existingMsg.audioPath
                      : (msg.audioPath ?? existingMsg.audioPath);

                  _messages[matchIdx] = _messages[matchIdx].copyWith(
                    id: msg.id,
                    time: msg.time.isNotEmpty ? msg.time : existingMsg.time,
                    rawTime: msg.rawTime.isNotEmpty
                        ? msg.rawTime
                        : existingMsg.rawTime,
                    ack: msg.ack,
                    status: msg.ack >= 3
                        ? MessageStatus.delivered
                        : MessageStatus.sent,
                    isEdited: existingMsg.isEdited || msg.isEdited,
                    audioPath: keepAudioPath,
                    audioDuration: existingMsg.audioDuration > 0
                        ? existingMsg.audioDuration
                        : msg.audioDuration,
                  );
                  // Bersihkan dari _localSentCache agar tidak muncul lagi sebagai duplikat saat reload
                  final cacheList = _localSentCache[_localSentKey];
                  if (cacheList != null) {
                    final cleanMatched = msg.content.trim().toLowerCase();
                    cacheList.removeWhere(
                      (c) =>
                          (c.message.id.isNotEmpty &&
                              c.message.id == existingMsg.id) ||
                          (c.message.content.trim().toLowerCase() ==
                                  cleanMatched &&
                              (c.message.time == existingMsg.time ||
                                  c.message.time == msg.time)),
                    );
                  }
                  matchedPending = true;
                  updatedCurrentIds.add(
                    msg.id,
                  ); // Tandai sudah diproses agar else-if block di bawah bekerja dengan baik
                  debugPrint(
                    'AckPolling: ✅ Matched local message! Assigned ID ${msg.id}',
                  );
                } else {
                  // LOG WHY IT FAILED
                  debugPrint(
                    'AckPolling: ❌ Failed to match local message for content: "${msg.content}"',
                  );
                  for (final m in _messages.where(
                    (m) => m.isMe && (m.id.isEmpty || m.id.startsWith('temp_')),
                  )) {
                    final cleanM = m.content.trim().toLowerCase().replaceAll(
                      RegExp(r'\s+'),
                      '',
                    );
                    debugPrint('   -> Compared with local: "${m.content}"');
                    debugPrint('   -> Clean API: "$cleanNew"');
                    debugPrint('   -> Clean Local: "$cleanM"');
                  }
                }
              } else {
                // UPDATE: Cocokkan pesan masuk (instan/temp maupun pesan sebelumnya) dengan pesan server resmi
                final cleanNew = msg.content.trim().toLowerCase().replaceAll(
                  RegExp(r'\s+'),
                  '',
                );
                final matchIdx = _messages.indexWhere((m) {
                  if (m.isMe) return false;
                  if (m.id.isNotEmpty && msg.id.isNotEmpty && m.id == msg.id)
                    return true;
                  if (m.idAlias != null &&
                      msg.idAlias != null &&
                      m.idAlias == msg.idAlias &&
                      m.idAlias!.isNotEmpty)
                    return true;
                  if (msg.editTargetId != null &&
                      (m.id == msg.editTargetId ||
                          m.idAlias == msg.editTargetId))
                    return true;

                  final cleanM = m.content.trim().toLowerCase().replaceAll(
                    RegExp(r'\s+'),
                    '',
                  );
                  if (cleanM.isNotEmpty &&
                      cleanNew.isNotEmpty &&
                      cleanM == cleanNew) {
                    if (m.time == msg.time) return true;
                    if (m.rawTime.isNotEmpty && msg.rawTime.isNotEmpty) {
                      try {
                        final tm = DateTime.parse(
                          m.rawTime
                              .replaceFirst(' ', 'T')
                              .replaceAll('ZZ', 'Z'),
                        );
                        final tn = DateTime.parse(
                          msg.rawTime
                              .replaceFirst(' ', 'T')
                              .replaceAll('ZZ', 'Z'),
                        );
                        if (tn.difference(tm).inSeconds.abs() <= 60)
                          return true;
                      } catch (_) {}
                    }
                    if (m.id.startsWith('temp_')) return true;
                  }
                  return false;
                });

                if (matchIdx != -1) {
                  final oldMsg = _messages[matchIdx];
                  final bool isContentChanged =
                      msg.content.isNotEmpty &&
                      msg.content.trim() != oldMsg.content.trim() &&
                      !isUnsupportedWhatsAppContent(msg.content);
                  final bool isServerMeaningfulEdit = _isMeaningfulServerEdit(
                    existing: oldMsg,
                    incomingContent: msg.content,
                    sameServerIdentity: _sharesServerIdentity(oldMsg, msg),
                  );
                  final bool isEdited =
                      oldMsg.isEdited || msg.isEdited || isServerMeaningfulEdit;
                  final bool shouldTakeServerContent =
                      msg.isEdited ||
                      (isContentChanged &&
                          (isServerMeaningfulEdit || !oldMsg.isEdited));

                  _messages[matchIdx] = oldMsg.copyWith(
                    id: msg.id,
                    content: shouldTakeServerContent
                        ? msg.content
                        : oldMsg.content,
                    ack: msg.ack,
                    status: msg.ack >= 3
                        ? MessageStatus.delivered
                        : MessageStatus.read,
                    isEdited: isEdited,
                  );
                  if ((shouldTakeServerContent && isContentChanged) ||
                      isEdited != oldMsg.isEdited) {
                    hasNewMessages = true;
                    debugPrint(
                      'ChatSync: ✏️ Updated incoming message index=$matchIdx ID=${msg.id} with new content: "${msg.content}"',
                    );
                  }
                  matchedPending = true;
                  updatedCurrentIds.add(msg.id);
                  debugPrint(
                    'ChatSync: ✅ Matched incoming message with official server ID: ${msg.id}',
                  );
                }
              }
              if (matchedPending) continue;

              // FIX: Periksa apakah pesan ini sudah ada di _messages (berdasarkan id, idAlias, editTargetId, atau konten identik)
              // Jika sudah ada, jangan tambahkan sebagai pesan baru (duplikat), melainkan perbarui isinya!
              int existingMatchIdx = _findExistingMessageIndex(
                id: msg.id,
                idAlias: msg.idAlias,
                editTargetId: msg.editTargetId,
                content: msg.content,
                isMe: msg.isMe,
                rawTime: msg.rawTime,
                time: msg.time,
              );
              if (existingMatchIdx != -1) {
                final oldMsg = _messages[existingMatchIdx];
                final bool isContentChanged =
                    msg.content.isNotEmpty &&
                    msg.content.trim() != oldMsg.content.trim() &&
                    !isUnsupportedWhatsAppContent(msg.content);
                final bool isServerMeaningfulEdit = _isMeaningfulServerEdit(
                  existing: oldMsg,
                  incomingContent: msg.content,
                  sameServerIdentity: _sharesServerIdentity(oldMsg, msg),
                );
                final bool isRecentlyLocallyEdited =
                    _isRecentlyLocallyEditedContent(oldMsg.content);
                final bool shouldTakeServerContent =
                    isContentChanged &&
                    (msg.isEdited ||
                        isServerMeaningfulEdit ||
                        !oldMsg.isEdited ||
                        !isRecentlyLocallyEdited);
                final bool isEdited =
                    oldMsg.isEdited || msg.isEdited || isServerMeaningfulEdit;
                final updatedAck = msg.ack > oldMsg.ack ? msg.ack : oldMsg.ack;

                final shouldTakeServerTime =
                    msg.rawTime.isNotEmpty &&
                    (oldMsg.rawTime.isEmpty || oldMsg.id.startsWith('temp_'));
                _messages[existingMatchIdx] = oldMsg.copyWith(
                  id: msg.id,
                  idAlias: (msg.idAlias != null && msg.idAlias!.isNotEmpty)
                      ? msg.idAlias
                      : oldMsg.idAlias,
                  time: shouldTakeServerTime && msg.time.isNotEmpty
                      ? msg.time
                      : oldMsg.time,
                  rawTime: shouldTakeServerTime ? msg.rawTime : oldMsg.rawTime,
                  content: shouldTakeServerContent
                      ? msg.content
                      : oldMsg.content,
                  isEdited: isEdited,
                  ack: updatedAck,
                  status: updatedAck >= 3
                      ? MessageStatus.delivered
                      : MessageStatus.sent,
                );
                if ((shouldTakeServerContent && isContentChanged) ||
                    isEdited != oldMsg.isEdited) {
                  debugPrint(
                    'AckPolling: ✏️ Updated existing message index=$existingMatchIdx ID=${msg.id} with new content: "${msg.content}"',
                  );
                  hasNewMessages = true;
                }
                updatedCurrentIds.add(msg.id);
                continue;
              }

              debugPrint(
                'AckPolling ADDING NEW MESSAGE: ID=${msg.id}, Content=${msg.content}, Type=${msg.messageType}, IsMe=${msg.isMe}',
              );
              _messages.add(msg);
              hasNewMessages = true;
              if (!msg.isMe) {
                newCustomerIncomingMessages.add(msg);
              }
            } else if (msg.id.isNotEmpty) {
              final existingIdx = _findExistingMessageIndex(
                id: msg.id,
                idAlias: msg.idAlias,
                editTargetId: msg.editTargetId,
              );
              if (existingIdx != -1) {
                final oldMsg = _messages[existingIdx];
                final bool isContentChanged =
                    msg.content.isNotEmpty &&
                    msg.content.trim() != oldMsg.content.trim() &&
                    !isUnsupportedWhatsAppContent(msg.content);
                final bool isServerMeaningfulEdit = _isMeaningfulServerEdit(
                  existing: oldMsg,
                  incomingContent: msg.content,
                  sameServerIdentity: _sharesServerIdentity(oldMsg, msg),
                );
                final bool isRecentlyLocallyEdited =
                    _isRecentlyLocallyEditedContent(oldMsg.content);
                final bool shouldTakeServerContent =
                    isContentChanged &&
                    (msg.isEdited ||
                        isServerMeaningfulEdit ||
                        !oldMsg.isEdited ||
                        !isRecentlyLocallyEdited);
                final bool isEdited =
                    oldMsg.isEdited || msg.isEdited || isServerMeaningfulEdit;
                final updatedAck = msg.ack > oldMsg.ack ? msg.ack : oldMsg.ack;

                if ((shouldTakeServerContent && isContentChanged) ||
                    updatedAck != oldMsg.ack ||
                    isEdited != oldMsg.isEdited) {
                  _messages[existingIdx] = oldMsg.copyWith(
                    id: msg.id,
                    content: shouldTakeServerContent
                        ? msg.content
                        : oldMsg.content,
                    isEdited: isEdited,
                    ack: updatedAck,
                    status: updatedAck >= 3
                        ? MessageStatus.delivered
                        : MessageStatus.sent,
                  );
                  if ((shouldTakeServerContent && isContentChanged) ||
                      isEdited != oldMsg.isEdited) {
                    debugPrint(
                      'AckPolling: ✏️ Updated edited message ID=${msg.id} with new content: "${msg.content}"',
                    );
                    hasNewMessages = true;
                  }
                }
              }
            }
          }

          if (hasNewMessages) {
            _removeDuplicateTempSubBubbles();
            // Lakukan sorting lokal lagi untuk memastikan urutan total tidak berantakan
            _messages.sort(Message.compareChronologically);

            // FIX: Deduplikasi pasca-polling aman
            // Hanya hapus jika ID server persis sama, JANGAN hapus pesan hanya karena teks sama
            final confirmedVideos = _messages
                .where(
                  (s) =>
                      s.isMe &&
                      s.id.isNotEmpty &&
                      !s.id.startsWith('temp_') &&
                      (s.messageType == MessageType.video ||
                          s.messageType == MessageType.sticker),
                )
                .toList();

            final uniqueMessages = <Message>[];
            final seenServerIds = <String>{};
            for (final m in _messages) {
              if (m.id.isNotEmpty && !m.id.startsWith('temp_')) {
                if (seenServerIds.contains(m.id)) {
                  continue; // Duplikat exact ID server
                }
                seenServerIds.add(m.id);
              } else if (m.isMe &&
                  (m.messageType == MessageType.video ||
                      m.messageType == MessageType.sticker) &&
                  m.ack <= 2) {
                final hasConfirmedMatch = confirmedVideos.any((s) {
                  if (s.messageType != m.messageType) return false;
                  final sUrl = s.videoUrl ?? s.imageUrl ?? '';
                  for (final localCandidate in [m.imageUrl, m.videoUrl]) {
                    if (localCandidate == null || localCandidate.isEmpty)
                      continue;
                    final fName = localCandidate
                        .split('?')
                        .first
                        .split('/')
                        .last;
                    if (fName.isNotEmpty && sUrl.contains(fName)) return true;
                  }
                  if (m.rawTime.isNotEmpty && s.rawTime.isNotEmpty) {
                    try {
                      final tm = DateTime.parse(
                        m.rawTime.replaceFirst(' ', 'T').replaceAll('ZZ', 'Z'),
                      );
                      final ts = DateTime.parse(
                        s.rawTime.replaceFirst(' ', 'T').replaceAll('ZZ', 'Z'),
                      );
                      if (ts.difference(tm).inSeconds.abs() <= 90) return true;
                    } catch (_) {}
                  }
                  return false;
                });
                if (hasConfirmedMatch) {
                  continue; // Hapus sisa temp video yang sudah terkonfirmasi server
                }
              }
              uniqueMessages.add(m);
            }
            _messages = uniqueMessages;

            if (mounted) {
              _invalidateDisplayMessagesCache();
              setState(() {
                // UI update trigger
              });
              _savePersistentMessages();
              _syncLastMessageToProvider();
            }

            if (newCustomerIncomingMessages.length > 1) {
              // Jika ada banyak pesan masuk sekaligus dari lawan bicara, jangan langsung gulir ke paling bawah,
              // melainkan posisikan penanda di awal pesan baru tersebut dan tampilkan tombol scroll ke bawah dengan counter.
              if (mounted) {
                setState(() {
                  _firstUnreadMessageId ??=
                      newCustomerIncomingMessages.first.id;
                  _initialUnreadCount =
                      (_initialUnreadCount > 0 ? _initialUnreadCount : 0) +
                      newCustomerIncomingMessages.length;
                  _unreadIncomingCountWhileScrolled +=
                      newCustomerIncomingMessages.length;
                  _showScrollToBottomButton = true;
                });
              }
            } else if (_isNearBottom &&
                _unreadIncomingCountWhileScrolled == 0 &&
                _firstUnreadMessageId == null) {
              _scrollToBottom();
            } else {
              if (mounted) {
                setState(() {
                  if (newCustomerIncomingMessages.isNotEmpty) {
                    _unreadIncomingCountWhileScrolled +=
                        newCustomerIncomingMessages.length;
                    if (_firstUnreadMessageId != null) {
                      _initialUnreadCount += newCustomerIncomingMessages.length;
                    }
                  } else {
                    _unreadIncomingCountWhileScrolled++;
                    if (_firstUnreadMessageId != null) {
                      _initialUnreadCount++;
                    }
                  }
                  _showScrollToBottomButton = true;
                });
              }
            }
            try {
              final roomIdInt = int.tryParse(chat.id);
              if (roomIdInt != null) {
                SignalRService().sendReadCount(roomIdInt);
              }
            } catch (_) {}
          }
        });
      } else {
        debugPrint('ChatSync: ❌ API Error: ${response.error}');
      }
    } catch (e) {
      debugPrint('ChatSync: ❌ Error during sync: $e');
    } finally {
      _isSyncingMessages = false;
      if (_hasPendingSync && mounted) {
        _hasPendingSync = false;
        _fetchLatestMessagesImmediately(take: 25);
      }
    }
  }

  void _startChatSyncPolling() {
    debugPrint('ChatSync: Started polling timer.');
    _ackPollTimer?.cancel();
    // 3.5 detik sebagai jaring pengaman responsif agar pesan real-time sinkron seperti di nobox.ai
    _ackPollTimer = Timer.periodic(const Duration(milliseconds: 3500), (
      timer,
    ) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _fetchLatestMessagesImmediately(take: 25);
    });
  }

  // FITUR: Koneksi Pesan Real-time (SignalR)
  // FUNGSI: Mendaftarkan listener WebSocket (SignalR) untuk menerima pesan masuk secara instan ke dalam UI, dan mengirim status "sudah dibaca".
  void _subscribeToSignalR() {
    _signalRSubscription?.cancel();
    _subSpvSubscription?.cancel();
    _chatDetailReconnectSub?.cancel();
    final signalR = SignalRService();

    // Auto re-join room & re-sync saat SignalR reconnect
    _chatDetailReconnectSub = signalR.onConnectionStateChanged.listen((
      connected,
    ) {
      if (connected && mounted) {
        debugPrint(
          'ChatDetailPage: 🔄 SignalR reconnected! Re-joining room and syncing...',
        );
        final roomIdToJoin =
            chat.id.isNotEmpty && chat.id != '0' && chat.id != 'null'
            ? chat.id
            : (chat.groupId.isNotEmpty && chat.groupId != '0'
                  ? chat.groupId
                  : chat.contactId);
        if (roomIdToJoin.isNotEmpty && roomIdToJoin != '0') {
          signalR.joinConversation(roomIdToJoin);
        }
        _fetchLatestMessagesImmediately(take: 25);
      }
    });

    // Listen to TerimaSubSpv / TerimaSubAgent for instant room update notifications
    _subSpvSubscription = signalR.onTerimaSubSpv.listen((data) {
      final roomData = data['room'] as Map<String, dynamic>? ?? {};
      final incomingRoomId = roomData['Id']?.toString() ?? '';
      if (incomingRoomId.isEmpty) return;

      final incomingNumeric = incomingRoomId.replaceAll(RegExp(r'[^0-9]'), '');
      final chatNumeric = chat.id.replaceAll(RegExp(r'[^0-9]'), '');
      final isDirectRoomMatch =
          incomingRoomId == chat.id ||
          (incomingNumeric.isNotEmpty &&
              chatNumeric.isNotEmpty &&
              incomingNumeric == chatNumeric);
      final isChatTempOrEmpty =
          chat.id.isEmpty ||
          chat.id == '0' ||
          chat.id == 'null' ||
          chat.id.startsWith('temp_') ||
          RegExp(r'^1[6-9]\d{11}$').hasMatch(chat.id);
      final isMatch =
          isDirectRoomMatch ||
          (isChatTempOrEmpty &&
              ((chat.contactId.isNotEmpty &&
                      incomingRoomId == chat.contactId) ||
                  (chat.ctRealId.isNotEmpty &&
                      incomingRoomId == chat.ctRealId) ||
                  (chat.link.isNotEmpty && incomingRoomId == chat.link) ||
                  (chat.groupId.isNotEmpty && incomingRoomId == chat.groupId)));

      if (isMatch) {
        // Sinkronkan status Resolved secara realtime (mis. jika di-resolve dari Nobox AI)
        final rawSt = roomData['St'] ?? roomData['Status'] ?? roomData['status'];
        final stLower = rawSt?.toString().trim().toLowerCase() ?? '';
        final incomingIsResolved = stLower == '3' || stLower == 'resolved';
        final wasAlreadyResolved =
            chat.status.toLowerCase().trim() == 'resolved' ||
            chat.status == '3';
        if (incomingIsResolved && !wasAlreadyResolved && mounted) {
          setState(() {
            chat = chat.copyWith(status: 'Resolved');
          });
        }
        // Status Resolved adalah batas akhir percakapan: jangan masukkan pesan baru ke room ini.
        if (wasAlreadyResolved) {
          debugPrint(
            'ChatDetailPage: 🛡️ Ignored TerimaSubSpv for already Resolved room ${chat.id}',
          );
          return;
        }
        debugPrint(
          'ChatDetailPage: ⚡ Realtime TerimaSubSpv matched for room $incomingRoomId! Processing...',
        );

        // 1. INSTANT BUBBLE & IN-PLACE EDIT SYNC:
        final lastMsg = (roomData['LastMsg'] ?? roomData['lastMsg'] ?? '')
            .toString();
        final timeMsg = (roomData['TimeMsg'] ?? roomData['timeMsg'] ?? '')
            .toString();
        final sdrMsg = (roomData['SdrMsg'] ?? roomData['sdrMsg'] ?? '')
            .toString()
            .toLowerCase();
        var lastIsMe = Message.isOutboundPayload(
          roomData,
          contactId: chat.contactId,
        );

        final editInfoRoom = Message.extractEditInfo(roomData);
        final editInfoLast = Message.extractEditInfo(lastMsg);
        final editInfo = editInfoRoom.isEdit ? editInfoRoom : editInfoLast;
        final readableLastMsg =
            (editInfo.text != null && editInfo.text!.isNotEmpty)
            ? editInfo.text!
            : Message.extractReadableText(lastMsg);

        if (!lastIsMe &&
            readableLastMsg.isNotEmpty &&
            ((_chatProvider?.isRecentMessageFromMe(chat.id, readableLastMsg) ??
                    false) ||
                _matchesPendingLocalSent(readableLastMsg, rawTime: timeMsg))) {
          lastIsMe = true;
        }

        // Echo reply kadang tidak membawa SdrMsg/LastIsMe = me, sehingga
        // TerimaSubSpv membuat instant bubble "customer" padahal itu pesan kita.
        // Kenali lewat identitas reply + bubble keluar yang baru dikirim.
        final roomReplyId =
            (roomData['ReplyId'] ??
                    roomData['replyId'] ??
                    roomData['ReplyMsgId'] ??
                    roomData['replyMsgId'])
                ?.toString();
        final bool isOwnReplyEcho =
            !lastIsMe &&
            readableLastMsg.isNotEmpty &&
            _matchesRecentOwnReplyEcho(
              readableLastMsg,
              rawTime: timeMsg,
              replyTargetId: roomReplyId,
            );
        if (isOwnReplyEcho) {
          lastIsMe = true;
          debugPrint(
            'ChatDetailPage: 🔁 TerimaSubSpv echo reply dikenali sebagai pesan kita (instant customer bubble dibatalkan).',
          );
        }

        final isFromCustomer = !lastIsMe;

        final bool isSubSpvEdit =
            editInfo.isEdit ||
            Message.hasOfficialEditFlag(roomData) ||
            Message.hasOfficialEditFlag(lastMsg) ||
            (editInfo.targetId != null && editInfo.targetId!.isNotEmpty);

        bool editHandledInSubSpv = false;

        // A. Cek apakah ini event edit (WhatsApp protocolMessage, IsEdited true, dll)
        if (isSubSpvEdit) {
          int targetIdx = -1;
          final bool hasSpecificTarget =
              editInfo.targetId != null && editInfo.targetId!.isNotEmpty;
          if (hasSpecificTarget) {
            targetIdx = _findExistingMessageIndex(
              id: editInfo.targetId,
              idAlias: editInfo.targetId,
              editTargetId: editInfo.targetId,
            );
          }
          // Fallback: hanya jika tidak ada targetId spesifik, cari pesan teks terakhir dari pengirim yang sama
          if (targetIdx == -1 && !hasSpecificTarget) {
            for (int i = _messages.length - 1; i >= 0; i--) {
              final m = _messages[i];
              if (m.isSystemMessage || m.messageType != MessageType.text)
                continue;
              if (m.isMe == lastIsMe) {
                targetIdx = i;
                break;
              }
            }
          }

          if (targetIdx != -1) {
            final oldMsg = _messages[targetIdx];
            final newText = (editInfo.text != null && editInfo.text!.isNotEmpty)
                ? editInfo.text!
                : readableLastMsg;
            if (newText.isNotEmpty && !isUnsupportedWhatsAppContent(newText)) {
              if (mounted) {
                setState(() {
                  _messages[targetIdx] = oldMsg.copyWith(
                    content: newText,
                    isEdited: true,
                  );
                  _removeDuplicateTempSubBubbles();
                });
                _invalidateDisplayMessagesCache();
                _markMessageAsEditedPersisted(_messages[targetIdx]);
                _savePersistentMessages();
                _syncLastMessageToProvider();
                editHandledInSubSpv = true;
                debugPrint(
                  'ChatDetailPage: ⚡ TerimaSubSpv updated edited message at index $targetIdx -> "$newText"',
                );
              }
            }
          } else if (hasSpecificTarget) {
            editHandledInSubSpv = true;
            _fetchLatestMessagesImmediately(take: 25);
          }
        }

        // B. Cek apakah ini pesan yang sama yang diupdate (hanya jika timestamp sama persis atau sinyal edit eksplisit)
        if (!editHandledInSubSpv &&
            readableLastMsg.isNotEmpty &&
            readableLastMsg != 'Site.Inbox.DeletedMessage') {
          final cleanLast = readableLastMsg.trim().toLowerCase().replaceAll(
            RegExp(r'\s+'),
            '',
          );

          // Cek apakah ada pesan dari pengirim yang sama dengan timestamp yang hampir identik (<= 1 detik)
          int timeMatchIdx = -1;
          if (timeMsg.isNotEmpty) {
            timeMatchIdx = _messages.indexWhere((m) {
              if (m.isMe != lastIsMe) return false;
              if (m.rawTime.isNotEmpty) {
                try {
                  final t1 = DateTime.parse(
                    m.rawTime.replaceAll('ZZ', 'Z'),
                  ).toLocal();
                  final t2 = DateTime.parse(
                    timeMsg.replaceAll('ZZ', 'Z'),
                  ).toLocal();
                  if (t1.difference(t2).inSeconds.abs() <= 1) return true;
                } catch (_) {}
              }
              return false;
            });
          }

          // Fallback hanya jika event explicit edit tetapi belum cocok di Step A
          if (timeMatchIdx == -1 && isSubSpvEdit) {
            for (int i = _messages.length - 1; i >= 0; i--) {
              final m = _messages[i];
              if (m.isSystemMessage || m.messageType != MessageType.text)
                continue;
              if (m.isMe == lastIsMe) {
                if (m.content.trim() != readableLastMsg.trim() &&
                    !isUnsupportedWhatsAppContent(readableLastMsg)) {
                  timeMatchIdx = i;
                }
                break;
              }
            }
          }

          if (isSubSpvEdit && timeMatchIdx != -1) {
            // Hanya update in-place sebagai edit jika event memang membawa sinyal edit eksplisit!
            final oldMsg = _messages[timeMatchIdx];
            final bool isContentChanged =
                readableLastMsg.trim() != oldMsg.content.trim() &&
                !isUnsupportedWhatsAppContent(readableLastMsg);
            if (isContentChanged && mounted) {
              setState(() {
                _messages[timeMatchIdx] = oldMsg.copyWith(
                  content: readableLastMsg,
                  isEdited: true,
                );
              });
              _invalidateDisplayMessagesCache();
              _markMessageAsEditedPersisted(_messages[timeMatchIdx]);
              _savePersistentMessages();
              _syncLastMessageToProvider();
              editHandledInSubSpv = true;
              debugPrint(
                'ChatDetailPage: ⚡ TerimaSubSpv in-place edit detected for timestamp $timeMsg (lastIsMe=$lastIsMe) -> "$readableLastMsg"',
              );
              _fetchLatestMessagesImmediately(take: 25);
            }
          } else if (!isSubSpvEdit &&
              timeMatchIdx != -1 &&
              readableLastMsg.trim() !=
                  _messages[timeMatchIdx].content.trim() &&
              !isUnsupportedWhatsAppContent(readableLastMsg)) {
            // Kemungkinan edit dari aplikasi luar dengan TimeMsg sama namun tanpa flag IsEdited:
            // langsung sinkronkan dari server tanpa membuat bubble temp_sub_ duplikat.
            editHandledInSubSpv = true;
            _fetchLatestMessagesImmediately(take: 25);
          } else if (isFromCustomer && !isSubSpvEdit && !isOwnReplyEcho) {
            // Cek apakah pesan ini sudah pernah diterima/dibuat baru-baru ini agar tidak duplikat,
            // tanpa memblokir pesan baru yang memiliki kata yang sama dengan pesan lama di masa lalu.
            final alreadyPresent = _messages.any((m) {
              if (m.isMe != lastIsMe) return false;
              final cleanM = m.content.trim().toLowerCase().replaceAll(
                RegExp(r'\s+'),
                '',
              );
              if (cleanM != cleanLast) return false;

              // 1. Jika timestamp cocok (berdekatan <= 15 detik), ini pesan yang sama
              if (timeMsg.isNotEmpty && m.rawTime.isNotEmpty) {
                try {
                  final t1 = DateTime.parse(
                    m.rawTime.replaceAll('ZZ', 'Z'),
                  ).toLocal();
                  final t2 = DateTime.parse(
                    timeMsg.replaceAll('ZZ', 'Z'),
                  ).toLocal();
                  if (t1.difference(t2).inSeconds.abs() <= 15) return true;
                } catch (_) {}
              }

              // 2. Jika pesan baru saja masuk secara instan (id temp_sub_ dalam 5 detik terakhir)
              if (m.id.startsWith('temp_sub_')) {
                final tsStr = m.id.replaceFirst('temp_sub_', '');
                final ts = int.tryParse(tsStr);
                if (ts != null) {
                  final diff = DateTime.now().millisecondsSinceEpoch - ts;
                  if (diff < 5000) return true;
                }
              }

              // 3. Jika bubble terakhir yang ada di layar persis sama
              if (_messages.isNotEmpty && identical(m, _messages.last)) {
                return true;
              }

              return false;
            });

            if (!alreadyPresent && mounted) {
              DateTime parsedTime = DateTime.now();
              if (timeMsg.isNotEmpty) {
                try {
                  String tStr = timeMsg;
                  if (!tStr.endsWith('Z') &&
                      !tStr.contains('+') &&
                      tStr.length >= 19)
                    tStr += 'Z';
                  parsedTime = DateTime.parse(tStr).toLocal();
                } catch (_) {}
              }

              final instantMsg = Message(
                id: 'temp_sub_${DateTime.now().millisecondsSinceEpoch}',
                content: readableLastMsg.contains('[-{=||=}-]')
                    ? '📍 Location'
                    : readableLastMsg,
                time: _formatFullTime(parsedTime),
                rawTime: timeMsg.isNotEmpty
                    ? timeMsg
                    : DateTime.now().toUtc().toIso8601String(),
                isMe: false,
                status: MessageStatus.read,
                fromId: chat.sender,
                roomId: chat.id,
              );
              setState(() {
                _addMessageInOrder(instantMsg);
                if (!_isNearBottom) {
                  _unreadIncomingCountWhileScrolled++;
                  if (_firstUnreadMessageId != null) {
                    _initialUnreadCount++;
                  }
                }
              });
              if (_isNearBottom &&
                  _unreadIncomingCountWhileScrolled == 0 &&
                  _firstUnreadMessageId == null) {
                _scrollToBottom();
              } else {
                setState(() {
                  _showScrollToBottomButton = true;
                });
              }
              _syncLastMessageToProvider();
              debugPrint(
                'ChatDetailPage: ⚡ Rendered instant message bubble from TerimaSubSpv!',
              );
            }
          }
        }

        // 2. Sinkronisasi pesan resmi dari server (ID, attachment, metadata)
        _subSpvSyncTimer?.cancel();
        _subSpvSyncTimer = Timer(const Duration(milliseconds: 300), () {
          if (mounted) _fetchLatestMessagesImmediately(take: 25);
        });
      }
    });

    // Listen to TerimaPesan (pre-parsed by SignalRService)
    _signalRSubscription = signalR.onTerimaPesan.listen((data) {
      final incomingRoomId = data['roomId']?.toString() ?? '';
      final messageData = data['message'] as Map<String, dynamic>? ?? {};
      final senderData = data['sender'] as Map<String, dynamic>?;

      debugPrint(
        'ChatDetailPage: TerimaPesan | room=$incomingRoomId | current=${chat.id}',
      );

      // ❗ FILTER: Hanya proses pesan yang ditujukan untuk ROOM INI (dengan pencocokan luas untuk pesan teman)
      final fromVal = messageData['From']?.toString() ?? '';
      final toVal = messageData['To']?.toString() ?? '';
      final ctIdVal = messageData['ContactId']?.toString() ?? '';
      final linkVal = messageData['Link']?.toString() ?? '';
      final ctRealIdVal = messageData['CtRealId']?.toString() ?? '';
      final msgRoomId = messageData['RoomId']?.toString() ?? '';

      // FIX: Jangan proses Telegram Saved Messages
      final isTelegram =
          chat.chId == '2' ||
          chat.channelType.toLowerCase().contains('telegram') ||
          chat.channelName.toLowerCase().contains('telegram');
      final sdrName =
          (senderData?['Name'] ??
                  messageData['Sender'] ??
                  messageData['SenderName'] ??
                  '')
              .toString()
              .toLowerCase();
      if (sdrName == 'saved messages' || sdrName == 'pesan tersimpan') {
        debugPrint(
          'ChatDetailPage: 🛡️ Ignored Telegram Saved Message from SignalR',
        );
        return;
      }

      final numericChatId = chat.id.replaceAll(RegExp(r'[^0-9\-]'), '');
      final numericIncomingId = incomingRoomId.replaceAll(
        RegExp(r'[^0-9\-]'),
        '',
      );
      final numericMsgRoomId = msgRoomId.replaceAll(RegExp(r'[^0-9\-]'), '');

      bool isMatch = false;

      // 1. Direct RoomId match (Paling utama & selalu valid untuk semua kondisi)
      // Jika RoomId cocok langsung, ini pasti pesan untuk ruangan ini (seperti di nobox.ai).
      if ((incomingRoomId.isNotEmpty && incomingRoomId == chat.id) ||
          (msgRoomId.isNotEmpty && msgRoomId == chat.id) ||
          (numericIncomingId.isNotEmpty &&
              numericChatId.isNotEmpty &&
              numericIncomingId == numericChatId) ||
          (numericMsgRoomId.isNotEmpty &&
              numericChatId.isNotEmpty &&
              numericMsgRoomId == numericChatId) ||
          (incomingRoomId.isNotEmpty &&
              incomingRoomId.replaceAll(RegExp(r'^[0-9]+_'), '') ==
                  chat.id.replaceAll(RegExp(r'^[0-9]+_'), '')) ||
          (msgRoomId.isNotEmpty &&
              msgRoomId.replaceAll(RegExp(r'^[0-9]+_'), '') ==
                  chat.id.replaceAll(RegExp(r'^[0-9]+_'), ''))) {
        isMatch = true;
      }

      final isChatResolved =
          chat.status.toLowerCase().trim() == 'resolved' ||
          chat.status == '3';
      if (isChatResolved) {
        debugPrint(
          'ChatDetailPage: 🛡️ Ignored TerimaPesan for already Resolved room ${chat.id}',
        );
        return;
      }

      // 2. Pencocokan ID kontak/channel (ContactId, CtRealId, Link, Phone, GroupId, Sender)
      // Hanya lakukan fallback identifier jika salah satu roomId belum merupakan ID room server yang valid
      // (mencegah pesan dari room baru milik kontak yang sama masuk ke room lama).
      final incomingEffectiveRoom =
          (msgRoomId.isNotEmpty && msgRoomId != '0' && msgRoomId != 'null')
          ? msgRoomId
          : incomingRoomId;
      bool isDistinctServerRoom(String id) {
        final t = id.trim();
        if (t.isEmpty || t == '0' || t.toLowerCase() == 'null') return false;
        if (t.startsWith('temp_') || RegExp(r'^1[6-9]\d{11}$').hasMatch(t)) {
          return false;
        }
        return RegExp(r'^[0-9\-_]+$').hasMatch(t);
      }

      final bool bothDistinctRooms =
          isDistinctServerRoom(chat.id) &&
          isDistinctServerRoom(incomingEffectiveRoom);

      if (!isMatch && !bothDistinctRooms) {
        String cleanPhone(String s) => s
            .replaceAll('@s.whatsapp.net', '')
            .replaceAll('@c.us', '')
            .replaceAll('@g.us', '')
            .replaceAll(RegExp(r'^[0-9]+_'), '');

        String cleanDigits(String s) => s.replaceAll(RegExp(r'[^0-9\-]'), '');

        final candidateSet = <String>{};
        void addCandidate(String? v) {
          if (v == null) return;
          final s = v.trim();
          if (s.isEmpty ||
              s == '0' ||
              s == 'null' ||
              s == 'false' ||
              s == 'true' ||
              s == 'undefined')
            return;
          candidateSet.add(s);
          final cp = cleanPhone(s);
          if (cp.isNotEmpty && cp != s) candidateSet.add(cp);
          final cd = cleanDigits(s);
          if (cd.isNotEmpty && cd != s && cd != cp) candidateSet.add(cd);
        }

        addCandidate(incomingRoomId);
        addCandidate(msgRoomId);
        addCandidate(ctIdVal);
        addCandidate(ctRealIdVal);
        addCandidate(linkVal);
        addCandidate(fromVal);
        addCandidate(toVal);
        addCandidate(messageData['SenderId']?.toString());
        addCandidate(messageData['GroupId']?.toString());

        final myIdSet = <String>{};
        void addMyId(String? v) {
          if (v == null) return;
          final s = v.trim();
          if (s.isEmpty ||
              s == '0' ||
              s == 'null' ||
              s == 'false' ||
              s == 'true' ||
              s == 'undefined')
            return;
          myIdSet.add(s);
          final cp = cleanPhone(s);
          if (cp.isNotEmpty && cp != s) myIdSet.add(cp);
          final cd = cleanDigits(s);
          if (cd.isNotEmpty && cd != s && cd != cp) myIdSet.add(cd);
        }

        addMyId(chat.id);
        addMyId(chat.contactId);
        addMyId(chat.ctRealId);
        addMyId(chat.link);
        addMyId(chat.groupId);
        addMyId(chat.extId);
        if (RegExp(r'^[0-9\-\+\s]+$').hasMatch(chat.sender.trim())) {
          addMyId(chat.sender);
        }

        final intersection = candidateSet.intersection(myIdSet);
        if (intersection.isNotEmpty) {
          isMatch = true;
          debugPrint(
            'ChatDetailPage: ✅ Room matched via identifier: ${intersection.first}',
          );
        }
      }

      // Channel & Account Isolation Guard
      if (!isMatch && !isTelegram) {
        bool isSameChannel(String c1, String c2) {
          if (c1 == c2) return true;
          final isWa1 = c1 == '1' || c1 == '1557' || c1 == '1561';
          final isWa2 = c2 == '1' || c2 == '1557' || c2 == '1561';
          if (isWa1 && isWa2) return true;
          final isTg1 = c1 == '2';
          final isTg2 = c2 == '2';
          if (isTg1 && isTg2) return true;
          return false;
        }

        final incomingChId =
            (messageData['ChId'] ?? messageData['ch_id'])?.toString() ?? '';
        if (incomingChId.isNotEmpty &&
            chat.chId.isNotEmpty &&
            !isSameChannel(incomingChId, chat.chId)) {
          debugPrint(
            'ChatDetailPage: 🛡️ Ignored message from different channel: incoming $incomingChId vs current ${chat.chId}',
          );
          return;
        }
      }

      if (!isMatch) {
        final errMsg =
            '🛑 IGNORED! Incoming: $incomingRoomId (msgRoom: $msgRoomId) | ChatId: ${chat.id} | CtId: ${chat.contactId} | GrpId: ${chat.groupId} | RealId: ${chat.ctRealId}';
        debugPrint(errMsg);
        return;
      }

      // 🚨 AUTO-REPAIR CHAT ID DI REALTIME 🚨
      final realRoomId =
          (msgRoomId.isNotEmpty && msgRoomId != '0' && msgRoomId != 'null')
          ? msgRoomId
          : incomingRoomId;
      if ((chat.id.isEmpty ||
              chat.id == '0' ||
              chat.id == 'null' ||
              !RegExp(r'^[0-9]+$').hasMatch(chat.id)) &&
          realRoomId.isNotEmpty &&
          realRoomId != '0' &&
          realRoomId != 'null' &&
          RegExp(r'^[0-9]+$').hasMatch(realRoomId)) {
        chat = chat.copyWith(id: realRoomId);
        try {
          context.read<ChatProvider>().updateLocalChat(chat);
        } catch (_) {}
        debugPrint(
          'SignalR: 🛠️ REPAIRED EMPTY/NON-NUMERIC CHAT ID in Realtime to $realRoomId',
        );
      }

      // Pesan pantulan (echo-back) dari pesan yang kita kirim sendiri (AgentId ada = dikirim oleh agen/kita)
      // Daripada mengabaikannya secara langsung, kita periksa apakah nilai Ack diperbarui oleh server
      // sehingga kita bisa memperbarui status centang pesan secara real-time.
      final agentId = messageData['AgentId'];
      final isNobox = messageData['IsNobox'];
      final dirVal =
          messageData['Dir'] ?? messageData['Direction'] ?? messageData['dir'];
      final dirStr = dirVal?.toString().toLowerCase() ?? '';
      final isOutbound =
          messageData['IsOutbound'] ??
          messageData['IsOutBound'] ??
          messageData['Outbound'] ??
          messageData['isOutbound'];

      final bool isInboundDir =
          dirStr == '1' || dirStr == 'in' || dirStr == 'inbound';
      final bool isOutboundDir =
          dirStr == '2' || dirStr == 'out' || dirStr == 'outbound';

      final rawEchoText = Message.extractReadableText(
        (messageData['Msg'] ??
                messageData['Body'] ??
                messageData['Message'] ??
                messageData['Content'] ??
                '')
            .toString(),
      );
      final rawFromStr =
          (messageData['From'] ?? messageData['FromId'])?.toString();
      final rawIncomingTime =
          (messageData['In'] ??
                  messageData['TimeMsg'] ??
                  messageData['MsgTime'] ??
                  messageData['Timestamp'])
              ?.toString();
      final rawEchoReplyId =
          (messageData['ReplyId'] ??
                  messageData['replyId'] ??
                  messageData['ReplyMsgId'] ??
                  messageData['replyMsgId'])
              ?.toString();

      bool isTruthyEchoFlag(dynamic v) {
        if (v == null) return false;
        if (v == true || v == 1) return true;
        final s = v.toString().trim().toLowerCase();
        return s == 'true' || s == '1';
      }

      final bool hasExplicitFromMe =
          isTruthyEchoFlag(
            messageData['FromMe'] ??
                messageData['fromMe'] ??
                messageData['from_me'] ??
                messageData['IsFromMe'] ??
                messageData['isFromMe'] ??
                messageData['IsMe'] ??
                messageData['isMe'],
          ) ||
          (messageData['SdrMsg'] ?? messageData['sdrMsg'])
                  ?.toString()
                  .trim()
                  .toLowerCase() ==
              'me';

      bool isEchoBack =
          hasExplicitFromMe ||
          Message.isOutboundPayload(
            messageData,
            contactId: chat.contactId,
          ) ||
          _matchesRecentOwnReplyEcho(
            rawEchoText,
            rawTime: rawIncomingTime,
            replyTargetId: rawEchoReplyId,
          ) ||
          (!isInboundDir &&
              ((agentId != null && agentId != 0 && agentId.toString() != '0') ||
                  (isNobox == 1 || isNobox == '1' || isNobox == true) ||
                  isOutboundDir ||
                  (isOutbound == true ||
                      isOutbound == 'true' ||
                      isOutbound == 1) ||
                  _matchesPendingLocalSent(
                    rawEchoText,
                    fromId: rawFromStr,
                    rawTime: rawIncomingTime,
                  )));

      // =====================================================================
      // ✏️ REAL-TIME IN-PLACE EDIT HANDLER (Universal untuk Outbound & Inbound)
      // =====================================================================
      final editInfoFromData = Message.extractEditInfo(messageData);
      final rawMsgForEdit =
          messageData['Msg'] ??
          messageData['msg'] ??
          messageData['Content'] ??
          messageData['content'];
      final editInfoFromMsg = Message.extractEditInfo(rawMsgForEdit);
      final editInfo = editInfoFromData.isEdit
          ? editInfoFromData
          : editInfoFromMsg;

      final incomingId = messageData['Id']?.toString() ?? '';
      String? incomingIdAlias =
          messageData['IdAlias']?.toString() ??
          messageData['idAlias']?.toString() ??
          messageData['ExtId']?.toString() ??
          messageData['extId']?.toString();

      if (incomingIdAlias == null || incomingIdAlias.isEmpty) {
        try {
          final m = messageData['Msg'];
          dynamic decoded = m;
          if (m is String && m.trim().startsWith('{'))
            decoded = jsonDecode(m.trim());
          if (decoded is Map) {
            if (decoded['message'] is Map &&
                decoded['message']['message_id'] != null) {
              incomingIdAlias = decoded['message']['message_id'].toString();
            } else if (decoded['edited_message'] is Map &&
                decoded['edited_message']['message_id'] != null) {
              incomingIdAlias = decoded['edited_message']['message_id']
                  .toString();
            } else if (decoded['message_id'] != null) {
              incomingIdAlias = decoded['message_id'].toString();
            }
          }
        } catch (_) {}
      }

      String? cleanTargetId(dynamic v) {
        if (v == null) return null;
        final s = v.toString().trim();
        if (s.isEmpty || s == '0' || s == 'null') return null;
        return s;
      }

      final targetEditId =
          editInfo.targetId ??
          cleanTargetId(messageData['EditTargetId']) ??
          cleanTargetId(messageData['editTargetId']) ??
          cleanTargetId(messageData['EditId']) ??
          cleanTargetId(messageData['editId']);

      final bool isEditEvent =
          editInfo.isEdit ||
          Message.hasOfficialEditFlag(messageData) ||
          Message.hasOfficialEditFlag(rawMsgForEdit) ||
          (targetEditId != null &&
              targetEditId.isNotEmpty &&
              targetEditId != incomingId);

      if (isEditEvent) {
        String newContent = editInfo.text ?? '';
        if (newContent.isEmpty) {
          final rawText =
              messageData['Msg']?.toString() ??
              messageData['Content']?.toString() ??
              messageData['Body']?.toString() ??
              '';
          newContent = Message.extractReadableText(rawText);
        }

        int targetIdx = -1;
        final bool hasSpecificTarget =
            targetEditId != null && targetEditId.isNotEmpty;

        // 1. Cari berdasarkan targetEditId spesifik
        if (hasSpecificTarget) {
          targetIdx = _findExistingMessageIndex(
            id: targetEditId,
            idAlias: targetEditId,
            editTargetId: targetEditId,
          );
        }

        // 2. Cari berdasarkan ID pesan event ini (jika server update in-place)
        if (targetIdx == -1 && incomingId.isNotEmpty) {
          targetIdx = _findExistingMessageIndex(
            id: incomingId,
            idAlias: incomingIdAlias,
          );
        }

        // 3. Pencocokan fallback: hanya jika ini benar-benar event edit eksplisit (isEditEvent)
        if (targetIdx == -1 && newContent.isNotEmpty) {
          final isSenderMe = isEchoBack;
          final cleanNew = newContent.trim().toLowerCase().replaceAll(
            RegExp(r'\s+'),
            '',
          );
          int? latestSenderTextIdx;
          for (int i = _messages.length - 1; i >= 0; i--) {
            final m = _messages[i];
            if (m.isSystemMessage || m.messageType != MessageType.text)
              continue;
            if (m.isMe == isSenderMe) {
              latestSenderTextIdx ??= i;
              final cleanM = m.content.trim().toLowerCase().replaceAll(
                RegExp(r'\s+'),
                '',
              );
              if (cleanM.isNotEmpty &&
                  (cleanM == cleanNew ||
                      cleanNew.contains(cleanM) ||
                      cleanM.contains(cleanNew))) {
                targetIdx = i;
                break;
              }
            }
          }
          // Jika teks edit benar-benar berbeda dari teks lama dan event adalah edit eksplisit tanpa ID cocok,
          // gunakan pesan teks terakhir dari pengirim yang sama
          targetIdx = targetIdx != -1 ? targetIdx : (latestSenderTextIdx ?? -1);
        }

        if (targetIdx != -1) {
          final oldMsg = _messages[targetIdx];
          final String finalUpdatedContent =
              (newContent.isNotEmpty &&
                  !isUnsupportedWhatsAppContent(newContent))
              ? newContent
              : oldMsg.content;

          debugPrint(
            'SignalR: ✏️ REAL-TIME EDIT SUCCESS at index $targetIdx: "${oldMsg.content}" -> "$finalUpdatedContent"',
          );

          if (mounted) {
            setState(() {
              _messages[targetIdx] = oldMsg.copyWith(
                content: finalUpdatedContent,
                isEdited: true,
                editTargetId: hasSpecificTarget
                    ? targetEditId
                    : oldMsg.editTargetId,
                idAlias: (oldMsg.idAlias != null && oldMsg.idAlias!.isNotEmpty)
                    ? oldMsg.idAlias
                    : incomingIdAlias,
              );
              _removeDuplicateTempSubBubbles();
            });
            _invalidateDisplayMessagesCache();
            _savePersistentMessages();
            _syncLastMessageToProvider();
          }

          if (chat.id.isNotEmpty && _localSentCache.containsKey(_localSentKey)) {
            final cacheList = _localSentCache[_localSentKey]!;
            cacheList.removeWhere(
              (c) =>
                  (c.message.id.isNotEmpty && c.message.id == oldMsg.id) ||
                  c.message.content.trim() == oldMsg.content.trim() ||
                  c.message.content.trim() == finalUpdatedContent.trim(),
            );
          }

          return; // Hentikan di sini! Jangan tambahkan event edit sebagai bubble pesan baru!
        } else if (hasSpecificTarget || incomingId.isNotEmpty) {
          // targetEditId / incomingId belum ada di memori saat ini, sync dari server tanpa duplikasi
          debugPrint(
            'SignalR: ✏️ Edit targetEditId=$targetEditId incomingId=$incomingId not in memory yet, triggering sync',
          );
          _fetchLatestMessagesImmediately(take: 25);
          return;
        }
      }

      bool messageFoundLocally = false;
      if (isEchoBack) {
        final echoAck = messageData['Ack'] ?? messageData['ack'];
        final echoId = messageData['Id']?.toString() ?? '';

        if (echoId.isNotEmpty && _deletedMessageIds.contains(echoId)) {
          debugPrint(
            'SignalR: 🗑️ Mengabaikan pesan echo $echoId karena sudah dihapus user.',
          );
          return;
        }

        final rawMsg = messageData['Msg'];
        String echoMsg = '';
        if (rawMsg is String) {
          echoMsg = rawMsg;
        } else if (rawMsg is Map) {
          echoMsg =
              rawMsg['msg']?.toString() ??
              rawMsg['text']?.toString() ??
              rawMsg.toString();
        } else {
          echoMsg = rawMsg?.toString() ?? '';
        }
        if (echoMsg.isEmpty ||
            echoMsg.trim() == '{}' ||
            echoMsg.trim() == '[]') {
          echoMsg =
              messageData['Body']?.toString() ??
              messageData['Message']?.toString() ??
              messageData['Content']?.toString() ??
              '';
        }

        echoMsg = Message.extractReadableText(echoMsg);
        final editInfo = Message.extractEditInfo(messageData);
        if (editInfo.text != null && editInfo.text!.isNotEmpty) {
          echoMsg = editInfo.text!;
        }

        int newAck = 1;
        if (echoAck is int) {
          newAck = echoAck;
        } else if (echoAck is String) {
          newAck = int.tryParse(echoAck) ?? 1;
        }

        final echoIdAlias =
            messageData['IdAlias']?.toString() ??
            messageData['idAlias']?.toString();

        debugPrint(
          'SignalR: 💬 Own echo-back | id=$echoId | ack=$newAck | msg=$echoMsg',
        );

        bool echoNeedsPersist = false;
        String? matchedOldId;
        String? matchedOldContent;
        if (mounted) {
          setState(() {
            // 1. Coba cocokkan pesan berdasarkan ID pesannya / IdAlias / editTargetId
            int matchIdx = _findExistingMessageIndex(
              id: echoId,
              idAlias: echoIdAlias,
              editTargetId: editInfo.targetId,
            );
            // 2. Cadangan (Fallback): cocokkan berdasarkan isi konten untuk pesan yang belum punya ID (baru saja dikirim)
            if (matchIdx == -1 && echoMsg.isNotEmpty) {
              final cleanEcho = echoMsg.trim().toLowerCase().replaceAll(
                RegExp(r'\s+'),
                '',
              );
              final echoTimeStr =
                  (messageData['In'] ??
                          messageData['TimeMsg'] ??
                          messageData['MsgTime'] ??
                          messageData['Timestamp'])
                      ?.toString() ??
                  DateTime.now().toUtc().toIso8601String();
              for (int i = _messages.length - 1; i >= 0; i--) {
                final m = _messages[i];
                if (!m.isMe) continue;
                // Jangan pernah anggap pesan server berbeda (ID server berbeda) sebagai echo dari pesan lama
                if (echoId.isNotEmpty &&
                    !echoId.startsWith('temp_') &&
                    m.id.isNotEmpty &&
                    !m.id.startsWith('temp_') &&
                    m.id != echoId) {
                  continue;
                }
                final bool isPendingOrRecent =
                    m.id.isEmpty ||
                    m.id.startsWith('temp_') ||
                    (_isWithinSeconds(m.rawTime, echoTimeStr, 120) &&
                        (m.idAlias == null ||
                            m.idAlias!.isEmpty ||
                            echoIdAlias == m.idAlias));
                if (isPendingOrRecent) {
                  // Cek apakah konten sama (abaikan spasi/trim)
                  final cleanMsg = m.content
                      .trim()
                      .toLowerCase()
                      .replaceAll(RegExp(r'\s+'), '');
                  if (cleanMsg == cleanEcho ||
                      m.content.trim() == echoMsg.trim() ||
                      Message.isLocationMatch(m.content, echoMsg)) {
                    matchIdx = i;
                    break;
                  }
                }
              }
            }

            // 3. Cadangan Edit Pesan Terkirim:
            // Cocokkan jika ada targetId spesifik
            if (matchIdx == -1 &&
                editInfo.targetId != null &&
                editInfo.targetId!.isNotEmpty) {
              matchIdx = _findExistingMessageIndex(
                id: editInfo.targetId,
                idAlias: editInfo.targetId,
                editTargetId: editInfo.targetId,
              );
            }

            if (matchIdx != -1) {
              messageFoundLocally = true;
              final existingMsg = _messages[matchIdx];
              matchedOldId = existingMsg.id;
              matchedOldContent = existingMsg.content;
              final updatedId = echoId.isNotEmpty ? echoId : existingMsg.id;
              final updatedAck = newAck > existingMsg.ack
                  ? newAck
                  : existingMsg.ack;

              final bool isContentChanged =
                  echoMsg.isNotEmpty &&
                  echoMsg.trim() != existingMsg.content.trim() &&
                  !isUnsupportedWhatsAppContent(echoMsg);
              final bool isServerMeaningfulEdit = _isMeaningfulServerEdit(
                existing: existingMsg,
                incomingContent: echoMsg,
                sameServerIdentity: _sharesServerIdentityValues(
                  existingMsg,
                  id: echoId,
                  idAlias: echoIdAlias,
                  editTargetId: editInfo.targetId,
                ),
              );
              final bool isRecentlyLocallyEdited =
                  _isRecentlyLocallyEditedContent(existingMsg.content);
              final bool shouldTakeServerContent =
                  editInfo.isEdit ||
                  editInfoFromData.isEdit ||
                  (isContentChanged &&
                      (isServerMeaningfulEdit ||
                          !existingMsg.isEdited ||
                          !isRecentlyLocallyEdited));
              final bool isEdited =
                  existingMsg.isEdited ||
                  editInfo.isEdit ||
                  editInfoFromData.isEdit ||
                  Message.hasOfficialEditFlag(messageData) ||
                  isServerMeaningfulEdit;

              debugPrint(
                'SignalR: 🔄 Updating echo message at index $matchIdx | ID: $updatedId | Ack: ${existingMsg.ack} -> $updatedAck | edited=$isEdited',
              );
              _messages[matchIdx] = existingMsg.copyWith(
                id: updatedId.isNotEmpty ? updatedId : null,
                idAlias: (echoIdAlias != null && echoIdAlias.isNotEmpty)
                    ? echoIdAlias
                    : existingMsg.idAlias,
                content: shouldTakeServerContent
                    ? echoMsg
                    : existingMsg.content,
                isEdited: isEdited,
                ack: updatedAck,
                status: updatedAck >= 3
                    ? MessageStatus.delivered
                    : MessageStatus.sent,
              );
              if ((shouldTakeServerContent && isContentChanged) ||
                  isEdited != existingMsg.isEdited) {
                echoNeedsPersist = true;
              }
            }
          });
          if (messageFoundLocally) {
            _invalidateDisplayMessagesCache();
            if (echoNeedsPersist) {
              _savePersistentMessages();
              _syncLastMessageToProvider();
            }
          }
        }

        if (messageFoundLocally) {
          if (mounted &&
              chat.id.isNotEmpty &&
              _localSentCache.containsKey(_localSentKey)) {
            final cacheList = _localSentCache[_localSentKey]!;
            final idxToRemove = cacheList.indexWhere(
              (c) =>
                  (matchedOldId != null &&
                      matchedOldId!.isNotEmpty &&
                      c.message.id == matchedOldId) ||
                  c.message.content.trim() == echoMsg.trim() ||
                  (matchedOldContent != null &&
                      c.message.content.trim() == matchedOldContent!.trim()),
            );
            if (idxToRemove != -1) cacheList.removeAt(idxToRemove);
          }
          return;
        }

        // Gunakan Message.fromJson + normalize + _addMessageInOrder agar
        // pesan dari Web Nobox AI juga masuk dengan ID server dan deduplikasi yang sama.
        final parsedOutboundMsg = _normalizeMessageDirection(
          Message.fromJson(
            messageData,
            _currentUserEmail,
            tenantId: _chatService.currentTenantId,
            contactId: chat.contactId,
          ),
        );
        var normalizedOutbound = parsedOutboundMsg.isMe
            ? parsedOutboundMsg
            : parsedOutboundMsg.copyWith(isMe: true);
        if (normalizedOutbound.rawTime.isEmpty) {
          final nowUtc = DateTime.now().toUtc();
          normalizedOutbound = normalizedOutbound.copyWith(
            rawTime: nowUtc.toIso8601String(),
            time: normalizedOutbound.time.isEmpty
                ? _formatFullTime(nowUtc.toLocal())
                : normalizedOutbound.time,
          );
        }
        if (mounted) {
          setState(() {
            _addMessageInOrder(normalizedOutbound);
            _removeDuplicateTempSubBubbles();
          });
          _invalidateDisplayMessagesCache();
          _savePersistentMessages();
          _syncLastMessageToProvider();
          if (_isNearBottom) {
            _scrollToBottom();
          }
        }
        return;
      }

      // Check deleted message and duplicate

      if (incomingId.isNotEmpty && _deletedMessageIds.contains(incomingId)) {
        debugPrint(
          'SignalR: 🗑️ Mengabaikan pesan masuk $incomingId karena sudah dihapus user.',
        );
        return;
      }

      // Guard duplikasi & in-place edit: cari pesan berdasarkan id, idAlias, atau editTargetId
      int existingIdx = _findExistingMessageIndex(
        id: incomingId,
        idAlias: incomingIdAlias,
        editTargetId: editInfo.targetId,
      );

      if (existingIdx != -1) {
        final existingMsg = _messages[existingIdx];
        final updatedAck = existingMsg.ack < 3 ? 3 : existingMsg.ack;

        final currentUserEmail = _currentUserEmail.isNotEmpty
            ? _currentUserEmail
            : (_authProvider?.currentUser ??
                  (mounted
                      ? Provider.of<AuthProvider>(
                          context,
                          listen: false,
                        ).currentUser
                      : '') ??
                  '');

        final parsedMsg = _normalizeMessageDirection(
          Message.fromJson(
            messageData,
            currentUserEmail,
            tenantId: _chatService.currentTenantId,
            contactId: chat.contactId,
          ),
        );

        final String newContent =
            (editInfo.text != null && editInfo.text!.isNotEmpty)
            ? editInfo.text!
            : parsedMsg.content;

        final bool isContentChanged =
            newContent.isNotEmpty &&
            newContent.trim() != existingMsg.content.trim() &&
            !isUnsupportedWhatsAppContent(newContent);
        final bool isServerMeaningfulEdit = _isMeaningfulServerEdit(
          existing: existingMsg,
          incomingContent: newContent,
          sameServerIdentity: _sharesServerIdentity(existingMsg, parsedMsg),
        );
        final bool isRecentlyLocallyEdited =
            _isRecentlyLocallyEditedContent(existingMsg.content);
        final bool shouldTakeServerContent =
            (parsedMsg.isEdited || editInfo.isEdit) ||
            (isContentChanged &&
                (isServerMeaningfulEdit ||
                    !existingMsg.isEdited ||
                    !isRecentlyLocallyEdited));
        final bool isEdited =
            parsedMsg.isEdited ||
            existingMsg.isEdited ||
            editInfo.isEdit ||
            isServerMeaningfulEdit;

        debugPrint(
          'SignalR: ⚠️ Pesan ID=$incomingId sudah ada di list. Content changed: $isContentChanged. Updating status/content: "$newContent".',
        );
        if (mounted) {
          setState(() {
            _messages[existingIdx] = existingMsg.copyWith(
              id: incomingId.isNotEmpty ? incomingId : existingMsg.id,
              idAlias: (incomingIdAlias != null && incomingIdAlias.isNotEmpty)
                  ? incomingIdAlias
                  : existingMsg.idAlias,
              content: shouldTakeServerContent
                  ? newContent
                  : existingMsg.content,
              messageType:
                  (existingMsg.messageType == MessageType.text &&
                      parsedMsg.messageType != MessageType.text)
                  ? parsedMsg.messageType
                  : existingMsg.messageType,
              imageUrl:
                  (existingMsg.imageUrl == null ||
                          existingMsg.imageUrl!.isEmpty) &&
                      (parsedMsg.imageUrl?.isNotEmpty == true)
                  ? parsedMsg.imageUrl
                  : existingMsg.imageUrl,
              videoUrl:
                  (existingMsg.videoUrl == null ||
                          existingMsg.videoUrl!.isEmpty) &&
                      (parsedMsg.videoUrl?.isNotEmpty == true)
                  ? parsedMsg.videoUrl
                  : existingMsg.videoUrl,
              audioPath:
                  (existingMsg.audioPath == null ||
                          existingMsg.audioPath!.isEmpty) &&
                      (parsedMsg.audioPath?.isNotEmpty == true)
                  ? parsedMsg.audioPath
                  : existingMsg.audioPath,
              documentUrl:
                  (existingMsg.documentUrl == null ||
                          existingMsg.documentUrl!.isEmpty) &&
                      (parsedMsg.documentUrl?.isNotEmpty == true)
                  ? parsedMsg.documentUrl
                  : existingMsg.documentUrl,
              documentName:
                  (existingMsg.documentName == null ||
                          existingMsg.documentName!.isEmpty) &&
                      (parsedMsg.documentName?.isNotEmpty == true)
                  ? parsedMsg.documentName
                  : existingMsg.documentName,
              isEdited: isEdited,
              ack: updatedAck > existingMsg.ack ? updatedAck : existingMsg.ack,
              status:
                  (updatedAck > existingMsg.ack
                          ? updatedAck
                          : existingMsg.ack) >=
                      3
                  ? MessageStatus.delivered
                  : MessageStatus.sent,
            );
            _removeDuplicateTempSubBubbles();
          });
          _invalidateDisplayMessagesCache();
          if ((shouldTakeServerContent && isContentChanged) ||
              isEdited != existingMsg.isEdited) {
            _savePersistentMessages();
            _syncLastMessageToProvider();
          }
        }
        return;
      }

      // FIX: Jangan merakit objek Message secara manual karena akan menghilangkan semua attachment media (Voice Note, Gambar, dll).
      // Gunakan Message.fromJson agar semua parsing tipe pesan berjalan sempurna!
      final currentUserEmail = _currentUserEmail.isNotEmpty
          ? _currentUserEmail
          : (_authProvider?.currentUser ??
                (mounted
                    ? Provider.of<AuthProvider>(
                        context,
                        listen: false,
                      ).currentUser
                    : '') ??
                '');

      try {
        // DEBUG: Log tipe pesan masuk via SignalR
        final incomingType =
            messageData['Type']?.toString() ??
            messageData['type']?.toString() ??
            messageData['BodyType']?.toString() ??
            '';
        final incomingMsg = messageData['Msg']?.toString() ?? '';
        if (incomingType.isNotEmpty && incomingType != '1') {
          debugPrint(
            '🔍 ChatDetail: SignalR message | Type=$incomingType | Msg="${incomingMsg.length > 100 ? incomingMsg.substring(0, 100) : incomingMsg}"',
          );
        }

        var parsedMessage = _normalizeMessageDirection(
          Message.fromJson(
            messageData,
            currentUserEmail,
            tenantId: _chatService.currentTenantId,
            contactId: chat.contactId,
          ),
        );
        if (!parsedMessage.isMe &&
            (_matchesRecentOwnReplyEcho(
                  parsedMessage.content,
                  rawTime: parsedMessage.rawTime,
                  replyTargetId: parsedMessage.effectiveReplyId,
                ) ||
                (!isInboundDir &&
                    _matchesPendingLocalSent(
                      parsedMessage.content,
                      fromId: parsedMessage.fromId,
                      rawTime: parsedMessage.rawTime,
                    )))) {
          parsedMessage = parsedMessage.copyWith(isMe: true);
        }

        if (parsedMessage.rawTime.isEmpty) {
          final nowUtc = DateTime.now().toUtc();
          parsedMessage = parsedMessage.copyWith(
            rawTime: nowUtc.toIso8601String(),
            time: parsedMessage.time.isEmpty
                ? _formatFullTime(nowUtc.toLocal())
                : parsedMessage.time,
          );
        }

        // Evaluasi isMe diserahkan ke model Message.fromJson()

        // SignalR messages from customers should always be read immediately when on this page
        Message newMessage = parsedMessage.copyWith(status: MessageStatus.read);

        // FIX: Populate missing reply content from local list untuk pesan realtime masuk
        if (newMessage.repliedMessage != null &&
            newMessage.repliedMessage!.content == 'Pesan terkait...') {
          final originalId = newMessage.repliedMessage!.id;
          try {
            final originalMsg = _messages.firstWhere(
              (m) => m.id == originalId || m.idAlias == originalId,
            );
            if (originalMsg.content.isNotEmpty) {
              newMessage = newMessage.copyWith(
                repliedMessage: newMessage.repliedMessage!.copyWith(
                  content: originalMsg.content,
                ),
              );
            }
          } catch (_) {}
        }

        // EDIT MESSAGE REALTIME SYNC (via editTargetId from protocol / WhatsApp edit event)
        final rawEffTarget = newMessage.editTargetId ?? editInfo.targetId;
        final effectiveEditTargetId =
            (rawEffTarget != null &&
                rawEffTarget.trim().isNotEmpty &&
                rawEffTarget.trim() != '0' &&
                rawEffTarget.trim() != 'null')
            ? rawEffTarget.trim()
            : null;
        final bool isRealEdit =
            editInfo.isEdit ||
            newMessage.isEdited ||
            (effectiveEditTargetId != null &&
                effectiveEditTargetId.isNotEmpty &&
                effectiveEditTargetId != newMessage.id);

        if (isRealEdit) {
          int targetIdx = -1;
          if (effectiveEditTargetId != null &&
              effectiveEditTargetId.isNotEmpty &&
              effectiveEditTargetId != newMessage.id) {
            targetIdx = _findExistingMessageIndex(
              id: effectiveEditTargetId,
              idAlias: effectiveEditTargetId,
              editTargetId: effectiveEditTargetId,
            );
          }
          if (targetIdx == -1 && incomingId.isNotEmpty) {
            targetIdx = _findExistingMessageIndex(
              id: incomingId,
              idAlias: incomingIdAlias,
            );
          }

          // Fallback matching: hanya jika teks identik (untuk server echo yang tidak menyertakan target ID)
          if (targetIdx == -1) {
            final cleanNew = newMessage.content.trim().toLowerCase().replaceAll(
              RegExp(r'\s+'),
              '',
            );
            for (int i = _messages.length - 1; i >= 0; i--) {
              final m = _messages[i];
              if (m.isMe == newMessage.isMe && !m.isSystemMessage) {
                final cleanM = m.content.trim().toLowerCase().replaceAll(
                  RegExp(r'\s+'),
                  '',
                );
                if (cleanNew.isNotEmpty && cleanM == cleanNew) {
                  targetIdx = i;
                  break;
                }
              }
            }
          }

          if (targetIdx != -1) {
            final oldMsg = _messages[targetIdx];
            final String editedContent =
                (editInfo.text != null && editInfo.text!.isNotEmpty)
                ? editInfo.text!
                : (!isUnsupportedWhatsAppContent(newMessage.content)
                      ? newMessage.content
                      : oldMsg.content);
            final bool isContentChanged =
                editedContent.isNotEmpty &&
                editedContent.trim() != oldMsg.content.trim() &&
                !isUnsupportedWhatsAppContent(editedContent);
            if (mounted) {
              setState(() {
                _messages[targetIdx] = oldMsg.copyWith(
                  content: isContentChanged ? editedContent : oldMsg.content,
                  isEdited: true,
                );
                _removeDuplicateTempSubBubbles();
              });
              debugPrint(
                'SignalR: ✏️ Updated edited message via targetIdx=$targetIdx -> "$editedContent"',
              );
              _invalidateDisplayMessagesCache();
              _markMessageAsEditedPersisted(_messages[targetIdx]);
              _savePersistentMessages();
              _syncLastMessageToProvider();
              _fetchLatestMessagesImmediately(take: 25);
            }
            return; // Jangan tambahkan protocol event sebagai bubble pesan baru!
          } else {
            // Target tidak ditemukan tapi ini adalah event edit, suppress agar tidak menjadi bubble ganda
            debugPrint(
              'SignalR: 🛡️ Suppressed edit message without target to prevent duplicate bubble',
            );
            _fetchLatestMessagesImmediately(take: 25);
            return;
          }
        }

        // Jangan pernah tampilkan pesan kosong atau placeholder WhatsApp error sebagai bubble pesan baru
        if (isUnsupportedWhatsAppContent(newMessage.content) &&
            newMessage.messageType == MessageType.text) {
          debugPrint(
            'SignalR: 🛡️ Suppressed unsupported WhatsApp message bubble: "${newMessage.content}"',
          );
          _fetchLatestMessagesImmediately(take: 25);
          return;
        }

        // Incoming message verified for this room; proceed without blocking.

        if (mounted) {
          setState(() {
            // GUARD AKHIR ANTI-DUPLIKAT & IN-PLACE EDIT REAL-TIME (Untuk semua pesan masuk/keluar)
            int matchIdx = _findExistingMessageIndex(
              id: newMessage.id,
              idAlias: newMessage.idAlias,
              editTargetId: newMessage.editTargetId,
            );

            if (matchIdx == -1) {
              final cleanNewNorm = newMessage.content
                  .trim()
                  .toLowerCase()
                  .replaceAll(RegExp(r'\s+'), '');
              final recentEditTime = _recentlyEditedTexts[cleanNewNorm];
              final isRecentEditedEcho =
                  recentEditTime != null &&
                  DateTime.now().difference(recentEditTime).inSeconds <= 60;
              if (newMessage.isMe) {
                // UPDATE: Coba cocokkan jika ID lokal kosong/temp_, ATAU jika merupakan echo dari pesan yang baru diedit
                matchIdx = _messages.indexWhere((m) {
                  if (m.isMe &&
                      (m.id.isEmpty ||
                          m.id.startsWith('temp_') ||
                          m.isEdited ||
                          isRecentEditedEcho)) {
                    // 1. Cocokkan berdasarkan teks eksak (bersihkan whitespace)
                    final cleanM = m.content.trim().toLowerCase().replaceAll(
                      RegExp(r'\s+'),
                      '',
                    );
                    if (cleanM.isNotEmpty &&
                        cleanNewNorm.isNotEmpty &&
                        cleanM == cleanNewNorm &&
                        (m.isEdited || isRecentEditedEcho)) {
                      return true;
                    }
                    if (!(m.id.isEmpty || m.id.startsWith('temp_'))) {
                      return false;
                    }
                    final cleanNew = newMessage.content
                        .trim()
                        .toLowerCase()
                        .replaceAll(RegExp(r'\s+'), '');
                    if ((cleanM.isNotEmpty &&
                            cleanNew.isNotEmpty &&
                            (cleanM == cleanNew ||
                                cleanNew.contains(cleanM) ||
                                cleanM.contains(cleanNew))) ||
                        Message.isLocationMatch(
                          m.content,
                          newMessage.content,
                        )) {
                      return true;
                    }

                    // 2. FIX: Untuk lampiran (Gambar, Dokumen, Voice Note, Video), teks lokal ('📷 Photo' / '🎬 Video')
                    // TIDAK AKAN COCOK dengan JSON/URL dari server. Cocokkan berdasarkan URL/nama file + waktu toleransi.
                    if (newMessage.messageType != MessageType.text &&
                        m.messageType == newMessage.messageType) {
                      for (final localCandidate in [
                        m.imageUrl,
                        m.videoUrl,
                        m.imagePath,
                      ]) {
                        if (localCandidate == null || localCandidate.isEmpty) {
                          continue;
                        }
                        final fileName = localCandidate
                            .split('?')
                            .first
                            .split('/')
                            .last;
                        if (fileName.isNotEmpty &&
                            (newMessage.videoUrl?.contains(fileName) == true ||
                                newMessage.imageUrl?.contains(fileName) ==
                                    true ||
                                newMessage.documentUrl?.contains(fileName) ==
                                    true)) {
                          return true;
                        }
                      }
                      final int maxToleranceSec =
                          (m.messageType == MessageType.video ||
                              m.messageType == MessageType.sticker)
                          ? 60
                          : 2;
                      if (m.rawTime.isNotEmpty &&
                          newMessage.rawTime.isNotEmpty) {
                        try {
                          final timeM = DateTime.parse(
                            m.rawTime.replaceAll('ZZ', 'Z'),
                          );
                          final timeNew = DateTime.parse(
                            newMessage.rawTime.replaceAll('ZZ', 'Z'),
                          );
                          if (timeNew.difference(timeM).inSeconds.abs() <=
                              maxToleranceSec) {
                            return true;
                          }
                        } catch (_) {}
                      }
                      if (m.time.isNotEmpty && newMessage.time.isNotEmpty) {
                        try {
                          final timeM = DateTime.parse(
                            m.time.replaceAll('ZZ', 'Z'),
                          );
                          final timeNew = DateTime.parse(
                            newMessage.time.replaceAll('ZZ', 'Z'),
                          );
                          if (timeNew.difference(timeM).inSeconds.abs() <=
                              maxToleranceSec) {
                            return true;
                          }
                        } catch (_) {}
                      }
                    }

                    // 3. FIX: Fallback waktu diperluas dari 60 ke 5 detik untuk pesan dengan tipe sama
                    if (m.messageType == newMessage.messageType &&
                        m.rawTime.isNotEmpty &&
                        newMessage.rawTime.isNotEmpty) {
                      try {
                        final timeM = DateTime.parse(
                          m.rawTime.replaceAll('ZZ', 'Z'),
                        );
                        final timeNew = DateTime.parse(
                          newMessage.rawTime.replaceAll('ZZ', 'Z'),
                        );
                        if (timeNew.difference(timeM).inSeconds.abs() <= 5) {
                          return true;
                        }
                      } catch (_) {}
                    }

                    // 4. Fallback tambahan: jika konten mirip (substring) dan tipe sama
                    if (m.messageType == newMessage.messageType) {
                      final contentM = m.content.trim().toLowerCase();
                      final contentNew = newMessage.content
                          .trim()
                          .toLowerCase();
                      if (contentM.isNotEmpty &&
                          contentNew.isNotEmpty &&
                          (contentM.contains(contentNew) ||
                              contentNew.contains(contentM))) {
                        return true;
                      }
                    }
                  }
                  return false;
                });
              } else {
                // Inbound (Pesan dari customer):
                // Cocokkan pesan yang sama berdasarkan teks, waktu, atau ID sementara agar TIDAK DUPLIKAT!
                final cleanNew = newMessage.content
                    .trim()
                    .toLowerCase()
                    .replaceAll(RegExp(r'\s+'), '');
                matchIdx = _messages.indexWhere((m) {
                  if (m.isMe || m.isSystemMessage) return false;
                  if (m.messageType != newMessage.messageType) return false;

                  final bool isLocalTemp =
                      m.id.isEmpty || m.id.startsWith('temp_');
                  final bool isNewTemp =
                      newMessage.id.isEmpty ||
                      newMessage.id.startsWith('temp_');

                  final cleanM = m.content.trim().toLowerCase().replaceAll(
                    RegExp(r'\s+'),
                    '',
                  );

                  if (cleanM.isNotEmpty &&
                      cleanNew.isNotEmpty &&
                      cleanM == cleanNew) {
                    if (m.rawTime.isNotEmpty && newMessage.rawTime.isNotEmpty) {
                      try {
                        final tm = DateTime.parse(
                          m.rawTime.replaceAll('ZZ', 'Z'),
                        );
                        final tn = DateTime.parse(
                          newMessage.rawTime.replaceAll('ZZ', 'Z'),
                        );
                        if (tn.difference(tm).inSeconds.abs() <= 60)
                          return true;
                      } catch (_) {}
                    }
                    if (m.time.isNotEmpty &&
                        newMessage.time.isNotEmpty &&
                        m.time == newMessage.time) {
                      return true;
                    }
                    if (isLocalTemp || isNewTemp) return true;
                  }
                  return false;
                });
              }
            }

            if (matchIdx != -1) {
              debugPrint(
                'SignalR: 🛑 Prevented duplicate message (isMe=${newMessage.isMe}) at final add guard.',
              );

              final existingMsg = _messages[matchIdx];
              final updatedAck = (newMessage.ack >= 3)
                  ? newMessage.ack
                  : (existingMsg.ack < 3 ? 3 : existingMsg.ack);
              final updatedId = newMessage.id.isNotEmpty
                  ? newMessage.id
                  : existingMsg.id;

              final bool isContentChanged =
                  newMessage.content.isNotEmpty &&
                  newMessage.content.trim() != existingMsg.content.trim() &&
                  !isUnsupportedWhatsAppContent(newMessage.content);
              final bool isServerMeaningfulEdit = _isMeaningfulServerEdit(
                existing: existingMsg,
                incomingContent: newMessage.content,
                sameServerIdentity: _sharesServerIdentity(
                  existingMsg,
                  newMessage,
                ),
              );
              final bool shouldTakeServerContent =
                  newMessage.isEdited ||
                  (isContentChanged &&
                      (isServerMeaningfulEdit || !existingMsg.isEdited));
              final bool isEdited =
                  existingMsg.isEdited ||
                  newMessage.isEdited ||
                  isServerMeaningfulEdit;

              _messages[matchIdx] = existingMsg.copyWith(
                id: updatedId.isNotEmpty ? updatedId : null,
                content: shouldTakeServerContent
                    ? newMessage.content
                    : existingMsg.content,
                isEdited: isEdited,
                ack: updatedAck,
                status: updatedAck >= 3
                    ? MessageStatus.delivered
                    : MessageStatus.sent,
              );
              if ((shouldTakeServerContent && isContentChanged) ||
                  isEdited != existingMsg.isEdited) {
                _savePersistentMessages();
                _syncLastMessageToProvider();
              }

              if (newMessage.isMe &&
                  chat.id.isNotEmpty &&
                  _localSentCache.containsKey(_localSentKey)) {
                final cacheList = _localSentCache[_localSentKey]!;
                final idxToRemove = cacheList.indexWhere(
                  (c) => c.message.content.trim() == newMessage.content.trim(),
                );
                if (idxToRemove != -1) cacheList.removeAt(idxToRemove);
              }
              return;
            }

            _addMessageInOrder(newMessage);
            if (!_isNearBottom && !newMessage.isMe) {
              _unreadIncomingCountWhileScrolled++;
              if (_firstUnreadMessageId != null) {
                _initialUnreadCount++;
              }
            }
          });
          if (newMessage.isMe) {
            _scrollToBottom();
          } else if (_isNearBottom &&
              _unreadIncomingCountWhileScrolled == 0 &&
              _firstUnreadMessageId == null) {
            _scrollToBottom();
          } else {
            setState(() {
              _showScrollToBottomButton = true;
            });
          }
          _syncLastMessageToProvider();
        }
      } catch (e) {
        debugPrint('SignalR: ❌ Error parsing incoming message: $e');
      }

      // Tell server we've read this message
      try {
        final roomIdInt =
            int.tryParse(chat.id) ??
            int.tryParse(msgRoomId) ??
            int.tryParse(incomingRoomId);
        if (roomIdInt != null) {
          signalR.sendReadCount(roomIdInt);
        }
      } catch (e) {
        debugPrint('Error caught at _loadChatHistory (sendReadCount): $e');
      }
    });
  }

  /// Format time as "DD Mon, HH:mm" (e.g., "06 Jan, 12:29")
  String _formatFullTime(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return "${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]}, ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";
  }

  // FITUR: Scroll Otomatis ke Bawah
  // FUNGSI: Menganimasi daftar pesan secara instan ke pesan yang paling baru saat ada pesan masuk atau saat form dibuka.
  void _scrollToBottom({bool animate = true}) {
    _savePersistentMessages();
    if (_scrollController.hasClients) {
      // Jika sudah berada di bawah (offset <= 2.0 piksel pada reverse ListView),
      // tidak perlu memicu animasi berlebih agar tidak terjadi stutter/lag pada UI
      if (_scrollController.position.pixels <= 2.0) return;
      if (animate) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.jumpTo(0.0);
      }
    }
  }

  // FITUR: Deteksi Pesan Belum Dibaca yang Terlewati Saat Scroll ke Bawah
  // FUNGSI: Mengurangi counter pada tombol scroll-to-bottom saat pesan unread dilewati ke bawah,
  //          dan mengunci angka agar tidak berkurang ketika user scroll kembali ke atas.
  void _checkUnreadMessagesPassed() {
    if (_firstUnreadMessageId == null || _firstUnreadMessageId!.isEmpty) return;
    if (!_scrollController.hasClients) return;

    final displayMessages = _messages.where((m) => !m.isSystemMessage).toList();
    final firstIdx = displayMessages.indexWhere(
      (m) =>
          m.id == _firstUnreadMessageId ||
          (m.idAlias != null && m.idAlias == _firstUnreadMessageId),
    );
    if (firstIdx == -1) return;

    final unreadList = <Message>[];
    for (int i = firstIdx; i < displayMessages.length; i++) {
      if (!displayMessages[i].isMe) {
        unreadList.add(displayMessages[i]);
      }
    }

    if (unreadList.isEmpty) return;

    final currentPixels = _scrollController.position.pixels;

    // Jika user sudah berada di bagian paling bawah obrolan (<= 30px),
    // tandai semua pesan unread sebagai sudah dilewati/terbaca.
    if (currentPixels <= 30.0) {
      _allInitialUnreadSeen = true;
      bool changed = false;
      for (final m in unreadList) {
        final effectiveId = m.id.isNotEmpty
            ? m.id
            : (m.idAlias ?? 'msg_${m.hashCode}');
        if (_passedUnreadMessageIds.add(effectiveId)) {
          changed = true;
        }
      }
      if (changed && mounted) {
        setState(() {});
      }
      return;
    }

    final listRenderBox =
        _messageListKey.currentContext?.findRenderObject() as RenderBox?;
    final listTop = (listRenderBox != null && listRenderBox.hasSize)
        ? listRenderBox.localToGlobal(Offset.zero).dy
        : null;
    final viewportHeight = (listRenderBox != null && listRenderBox.hasSize)
        ? listRenderBox.size.height
        : 600.0;

    // Titik fokus baca: Ketika bagian tengah pesan sudah naik melewati 35% atas layar obrolan
    final focusLine = listTop != null
        ? (listTop + (viewportHeight * 0.35).clamp(120.0, 220.0))
        : null;

    // Hitung juga berbasis rasio penurunan scroll offset dari posisi awal
    final totalDistance = _initialUnreadOffset > 30.0
        ? _initialUnreadOffset
        : 0.0;
    final scrolledDistance = totalDistance > 0
        ? (totalDistance - currentPixels).clamp(0.0, totalDistance)
        : 0.0;
    final slice = totalDistance > 0 ? (totalDistance / unreadList.length) : 0.0;

    bool hasChanges = false;

    for (int i = 0; i < unreadList.length; i++) {
      final msg = unreadList[i];
      final effectiveId = msg.id.isNotEmpty
          ? msg.id
          : (msg.idAlias ?? 'msg_${msg.hashCode}');
      if (_passedUnreadMessageIds.contains(effectiveId)) continue;

      bool passed = false;

      // 1. Cek posisi fisik gelembung pesan di layar
      final key = (i == 0) ? _firstUnreadKey : _unreadMessageKeys[effectiveId];
      final box = key?.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize && focusLine != null && listTop != null) {
        final pos = box.localToGlobal(Offset.zero);
        final bubbleCenterY = pos.dy + (box.size.height * 0.5);
        final bubbleTopY = pos.dy;

        // Pesan dianggap sudah terbaca jika:
        // - Tengah pesan sudah melewati garis fokus baca (fokus bergeser ke pesan di bawahnya), ATAU
        // - Bagian atas pesan sudah mendekati batas atas layar obrolan (listTop + 40px)
        if (bubbleCenterY <= focusLine || bubbleTopY <= listTop + 40.0) {
          passed = true;
        }
      }

      // 2. Cek rasio progres scroll (fallback akurat jika widget belum/sudah keluar render tree)
      if (!passed && slice > 0) {
        if (scrolledDistance >= slice * (i + 0.5)) {
          passed = true;
        }
      }

      if (passed) {
        // Tandai pesan ini dan semua pesan sebelumnya sebagai sudah dilewati
        for (int j = 0; j <= i; j++) {
          final prior = unreadList[j];
          final priorId = prior.id.isNotEmpty
              ? prior.id
              : (prior.idAlias ?? 'msg_${prior.hashCode}');
          if (_passedUnreadMessageIds.add(priorId)) {
            hasChanges = true;
          }
        }
      }
    }

    if (_passedUnreadMessageIds.length >= unreadList.length) {
      _allInitialUnreadSeen = true;
    }

    if (hasChanges && mounted) {
      setState(() {});
    }
  }

  // FITUR: Scroll ke Pesan Terbaru (Paling Bawah)
  // FUNGSI: Saat membuka ruang obrolan, otomatis scroll ke pesan terbaru (bawah).
  //          Menandai semua pesan sebagai sudah dibaca dan menyembunyikan tombol scroll-to-bottom.
  void _handleInitialScroll() {
    if (!_scrollController.hasClients || _messages.isEmpty) return;
    if (_hasPositionedAtUnread) return;

    _hasPositionedAtUnread = true;
    setState(() {
      _allInitialUnreadSeen = true;
      _showScrollToBottomButton = false;
      _unreadIncomingCountWhileScrolled = 0;
      _firstUnreadMessageId = null;
      _firstUnreadDisplayIndex = null;
      _initialUnreadCount = 0;
      _initialUnreadOffset = 0.0;
      _passedUnreadMessageIds.clear();
      _unreadMessageKeys.clear();
    });

    // Scroll ke bawah (pesan terbaru) - animate: false untuk langsung di posisi
    _scrollToBottom(animate: false);

    // Pastikan posisi benar setelah layout selesai (frame kedua)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollToBottom(animate: false);
    });
  }

  // FITUR: Memuat Pesan Terdahulu (Pagination)
  // FUNGSI: Meminta data histori pesan yang lebih lama saat pengguna menggulir obrolan ke paling atas.
  Future<bool> _loadOlderMessages() async {
    if (_isLoadingOlderMessages || !_hasMoreMessages || chat.isArchived)
      return false;

    setState(() => _isLoadingOlderMessages = true);

    final currentUserEmail = _currentUserEmail.isNotEmpty
        ? _currentUserEmail
        : (_authProvider?.currentUser ??
              (mounted
                  ? Provider.of<AuthProvider>(
                      context,
                      listen: false,
                    ).currentUser
                  : '') ??
              '');

    final response = await _chatService.getMessageHistory(
      chat.id,
      currentUserEmail,
      skip: _messageSkip + _messagePageSize,
      take: _messagePageSize,
      contactId: chat.contactId,
      groupId: chat.groupId,
      ctRealId: chat.ctRealId,
    );

    bool loadedAny = false;

    if (mounted) {
      setState(() {
        _isLoadingOlderMessages = false;
        if (response.isError ||
            response.data == null ||
            response.data!.isEmpty) {
          _hasMoreMessages = false;
          debugPrint('ChatDetail: No more older messages');
        } else {
          final olderMessages = response.data!;
          debugPrint(
            'ChatDetail: Loaded ${olderMessages.length} older messages',
          );

          // Deduplicate by message ID
          final existingIds = _messages
              .map((m) => m.id)
              .where((id) => id.isNotEmpty)
              .toSet();
          final uniqueOlder = olderMessages
              .where(
                (m) =>
                    (m.id.isEmpty || !existingIds.contains(m.id)) &&
                    !_deletedMessageIds.contains(m.id),
              )
              .toList();

          if (uniqueOlder.isNotEmpty) {
            loadedAny = true;
            // Prepend older messages. Server returns ASCENDING [oldest, older].
            // We can directly insert them at the start of _messages.
            _messages.insertAll(0, uniqueOlder);
            _messageSkip += _messagePageSize;
            _invalidateDisplayMessagesCache();

            // Inject local replies for the older messages
            _injectLocalReplies(uniqueOlder).then((_) {
              if (mounted) setState(() {});
            });
          }

          if (olderMessages.length < _messagePageSize) {
            _hasMoreMessages = false;
          }
        }
      });
    }
    return loadedAny;
  }

  // =====================================================================
  // FITUR: Navigasi Pesan Balasan (Reply Message Navigation)
  // FUNGSI: Mengarahkan pengguna langsung ke pesan asli berdasarkan ReplyId,
  //          mengambil pesan dari server jika berada di luar data pagination,
  //          melakukan scroll terpusat, dan memberikan highlight visual sementara.
  // =====================================================================

  /// Mencocokkan pesan dengan ReplyId secara presisi (berbasis ID, bukan teks/pengirim/waktu)
  bool _matchesReplyId(Message m, String replyId) {
    final cleanReply = replyId.trim();
    if (cleanReply.isEmpty || cleanReply == '0') return false;

    // 1. Direct match on id
    if (m.id == cleanReply) return true;

    // 2. Direct match on idAlias
    if (m.idAlias != null && m.idAlias == cleanReply) return true;

    // 3. Numeric match (handling e.g. "msg_12345" vs "12345")
    final numericReply = cleanReply.replaceAll(RegExp(r'[^0-9]'), '');
    if (numericReply.isNotEmpty) {
      final numericId = m.id.replaceAll(RegExp(r'[^0-9]'), '');
      if (numericId.isNotEmpty && numericId == numericReply) return true;
      if (m.idAlias != null) {
        final numericAlias = m.idAlias!.replaceAll(RegExp(r'[^0-9]'), '');
        if (numericAlias.isNotEmpty && numericAlias == numericReply)
          return true;
      }
    }

    return false;
  }

  /// Navigasi ke pesan asli yang direply berdasarkan ReplyId
  Future<void> _navigateToRepliedMessage(String replyId) async {
    final cleanReply = replyId.trim();
    if (cleanReply.isEmpty || cleanReply == '0') {
      _showReplyNotice('Pesan asli tidak tersedia');
      return;
    }

    // 1. Cek apakah pesan asli sudah ada di memori _messages
    int msgIdx = _messages.indexWhere((m) => _matchesReplyId(m, cleanReply));

    // 2. Jika belum ada di memori dan masih ada pagination, muat halaman histori pesan sebelumnya
    if (msgIdx == -1 && _hasMoreMessages && !chat.isArchived) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Text(context.trReadSafe('loading_previous_messages')),
              ],
            ),
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }

      bool found = false;
      int attempts = 0;
      const maxAttempts = 6; // Hingga 6 halaman (~300 pesan terdahulu)
      while (!found && _hasMoreMessages && attempts < maxAttempts) {
        attempts++;
        final loaded = await _loadOlderMessages();
        if (!loaded) break;
        msgIdx = _messages.indexWhere((m) => _matchesReplyId(m, cleanReply));
        if (msgIdx != -1) {
          found = true;
          break;
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
      }
    }

    if (!mounted) return;

    // 3. Jika tetap tidak ditemukan setelah dicek dan dicari di pagination
    if (msgIdx == -1) {
      _showReplyNotice('Pesan asli tidak ditemukan atau telah dihapus');
      return;
    }

    final targetMessage = _messages[msgIdx];
    await _scrollToAndHighlightMessage(targetMessage);
  }

  /// Mengarahkan scroll ke posisi pesan target dan memberikan highlight sementara
  Future<void> _scrollToAndHighlightMessage(Message targetMessage) async {
    final displayMessages = _displayMessages;
    final targetDisplayIndex = displayMessages.indexWhere(
      (m) =>
          _matchesReplyId(m, targetMessage.id) ||
          (targetMessage.idAlias != null &&
              _matchesReplyId(m, targetMessage.idAlias!)),
    );
    if (targetDisplayIndex == -1) return;

    final isResolved = chat.status.toLowerCase() == 'resolved';
    final hasStatusFooter = chat.isArchived || isResolved;
    final adjustedIndex = displayMessages.length - 1 - targetDisplayIndex;
    final listViewIndex = adjustedIndex + (hasStatusFooter ? 1 : 0);

    final effectiveId = targetMessage.id.isNotEmpty
        ? targetMessage.id
        : (targetMessage.idAlias ?? 'msg_${targetMessage.hashCode}');
    final itemKey = _messageItemKeys[effectiveId];

    if (_scrollController.hasClients) {
      // Jika widget belum masuk ke viewport / belum ter-render
      if (itemKey?.currentContext == null) {
        final maxScroll = _scrollController.position.maxScrollExtent;
        final totalItems = displayMessages.length + (hasStatusFooter ? 1 : 0);
        final ratio = (listViewIndex / (totalItems > 1 ? (totalItems - 1) : 1))
            .clamp(0.0, 1.0);
        final estimatedOffset = (ratio * maxScroll).clamp(0.0, maxScroll);

        _scrollController.jumpTo(estimatedOffset);
        await WidgetsBinding.instance.endOfFrame;
      }

      // Pastikan widget tepat berada di tengah layar agar terlihat jelas
      final ctx =
          itemKey?.currentContext ??
          _messageItemKeys[effectiveId]?.currentContext;
      if (ctx != null) {
        await Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
    }

    if (!mounted) return;

    // Berikan efek highlight sementara (glow visual)
    setState(() {
      _highlightedMessageId = targetMessage.id.isNotEmpty
          ? targetMessage.id
          : (targetMessage.idAlias ?? 'msg_${targetMessage.hashCode}');
    });

    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) {
        setState(() {
          _highlightedMessageId = null;
        });
      }
    });
  }

  void _showReplyNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  // FITUR: Inisialisasi State Obrolan
  // FUNGSI: Mengonfigurasi parameter ruangan obrolan saat halaman pertama kali dibuka, serta memicu pemuatan pesan awal dan listener WebSocket.
  void _initializeChat() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.chat != null) {
        chat = widget.chat!;
      } else {
        chat = ModalRoute.of(context)!.settings.arguments as ChatModel;
      }
      _chatProvider ??= Provider.of<ChatProvider>(context, listen: false);
      // HANYA tandai arsip berdasarkan RoomId (dan status bawaan chat). Jangan
      // gunakan chat.contactId agar room BARU dengan kontak lama tidak ikut
      // terkunci/terarsip oleh status arsip percakapan lama kontak yang sama.
      if (_chatProvider != null && _chatProvider!.isRoomArchived(chat.id)) {
        chat = chat.copyWith(isArchived: true);
      }
      _authProvider ??= Provider.of<AuthProvider>(context, listen: false);
      if (_currentUserEmail.isEmpty) {
        _currentUserEmail = _authProvider?.currentUser ?? '';
      }
      _statusProvider = Provider.of<ChatStatusProvider>(context, listen: false);
      _loadInitialMessages();
      _subscribeToSignalR();
      final roomIdToJoin =
          chat.id.isNotEmpty && chat.id != '0' && chat.id != 'null'
          ? chat.id
          : (chat.groupId.isNotEmpty && chat.groupId != '0'
                ? chat.groupId
                : chat.contactId);
      if (roomIdToJoin.isNotEmpty && roomIdToJoin != '0') {
        SignalRService().joinConversation(roomIdToJoin);
      }
      // Pastikan SignalR aktif dan ter-subscribe untuk menerima pesan real-time
      if (!SignalRService().isConnected) {
        SignalRService().connect();
      } else {
        SignalRService().trySubscribe();
      }

      // Background refresh detail room agar AccountId, LinkId, ExtId, dan GroupId selalu yang terbaru dari database
      _chatService
          .getDetailRoom(chat.id)
          .then((resp) {
            if (!mounted || resp.isError || resp.data == null) return;
            final d = resp.data!;
            final chAccId = d['ChAccId']?.toString();
            final chAccNm = d['ChAcc']?.toString();
            final linkId = d['CtId']?.toString() ?? d['LinkId']?.toString();
            final extId = d['CtIdExt']?.toString() ?? d['ExtId']?.toString();

            final rMap = d['Room'] is Map
                ? Map<String, dynamic>.from(d['Room'] as Map)
                : d;
            final rawGrpId =
                (rMap['GrpId'] ??
                        rMap['grp_id'] ??
                        rMap['GroupId'] ??
                        d['GrpId'] ??
                        d['GroupId'])
                    ?.toString()
                    .trim();
            final rawGrpNm =
                (rMap['GroupNm'] ??
                        rMap['GroupName'] ??
                        rMap['group_name'] ??
                        rMap['Grp'] ??
                        d['GroupNm'] ??
                        d['GroupName'] ??
                        d['Grp'])
                    ?.toString()
                    .trim();
            final rawCtReal = rMap['CtRealId']?.toString().trim();
            final rawCtId =
                (rMap['CtId'] ??
                        rMap['ContactId'] ??
                        d['CtId'] ??
                        d['ContactId'])
                    ?.toString()
                    .trim();

            final isGrpFlag =
                rMap['IsGrp'] == 1 ||
                rMap['IsGrp'] == true ||
                rMap['IsGrp'] == '1' ||
                rMap['IsGroup'] == 1 ||
                rMap['IsGroup'] == true ||
                rMap['IsGroup'] == '1';

            final isExplicitPrivateFlag =
                rMap['IsGrp'] == 0 ||
                rMap['IsGrp'] == false ||
                rMap['IsGrp'] == '0' ||
                rMap['IsGroup'] == 0 ||
                rMap['IsGroup'] == false ||
                rMap['IsGroup'] == '0';

            final bool hasExplicitPrivateIdentifier =
                rawCtReal != null &&
                (rawCtReal.contains('@s.whatsapp.net') ||
                    rawCtReal.contains('@c.us'));

            final bool hasExplicitGroupIdentifier =
                (rawCtReal != null &&
                    (rawCtReal.contains('@g.us') ||
                        rawCtReal.contains('@group') ||
                        rawCtReal.startsWith('-'))) ||
                (rawGrpId != null && rawGrpId.startsWith('-'));

            final bool isValidGrpId =
                rawGrpId != null &&
                rawGrpId.isNotEmpty &&
                rawGrpId != '0' &&
                rawGrpId.toLowerCase() != 'null';

            final bool hasValidContact =
                rawCtId != null &&
                rawCtId.isNotEmpty &&
                rawCtId != '0' &&
                rawCtId.toLowerCase() != 'null';

            final bool isConfirmedLocalGroup =
                chat.isGroup &&
                chat.groupId.isNotEmpty &&
                chat.groupId != '0' &&
                chat.groupId.toLowerCase() != 'null';

            final bool isGrp;
            if (hasExplicitPrivateIdentifier) {
              isGrp = false;
            } else if (isConfirmedLocalGroup) {
              // Pertahankan identitas Group Conversation yang sudah terkonfirmasi
              // meskipun DetailRoom belum mengembalikan IsGrp=1 atau GroupNm.
              isGrp = true;
            } else if (isExplicitPrivateFlag) {
              isGrp = false;
            } else if (hasExplicitGroupIdentifier || isGrpFlag) {
              isGrp = true;
            } else if (hasValidContact) {
              // Jika ada Contact ID valid dan bukan explicit group -> Chat Pribadi!
              isGrp = false;
            } else if (isValidGrpId &&
                (rawGrpNm != null && rawGrpNm.isNotEmpty)) {
              isGrp = true;
            } else {
              isGrp = chat.isGroup;
            }

            final resolvedGrpId = isGrp
                ? (isValidGrpId
                      ? rawGrpId!
                      : ((rawCtReal != null && rawCtReal.startsWith('-'))
                            ? rawCtReal
                            : chat.groupId))
                : '';
            final resolvedGrpNm = isGrp
                ? ((rawGrpNm != null && rawGrpNm.isNotEmpty)
                      ? rawGrpNm
                      : chat.groupName)
                : '';

            // FIX: Update data kontak (nama & foto profil) dari respons DetailRoom
            // Prioritaskan ContactReal (tabel Kontak utama) di atas Room.CtRealNm yang bisa tertinggal lama.
            final contactMap = (d['ContactReal'] is Map)
                ? Map<String, dynamic>.from(d['ContactReal'] as Map)
                : (d['Contact'] is Map)
                ? Map<String, dynamic>.from(d['Contact'] as Map)
                : <String, dynamic>{};
            final linkContactMap = (d['Contact'] is Map)
                ? Map<String, dynamic>.from(d['Contact'] as Map)
                : <String, dynamic>{};

            String? newSender;
            final nameCandidates = <String?>[
              contactMap['Name']?.toString(),
              contactMap['Nm']?.toString(),
              rMap['CtRealNm']?.toString(),
              rMap['CtNm']?.toString(),
              d['CtRealNm']?.toString(),
              linkContactMap['Name']?.toString(),
              linkContactMap['Nm']?.toString(),
            ];
            for (final cand in nameCandidates) {
              final trimmed = cand?.trim() ?? '';
              if (trimmed.isNotEmpty && trimmed != 'null') {
                newSender ??= trimmed;
                if (!RegExp(r'^\+?[0-9\s\-()]+$').hasMatch(trimmed)) {
                  newSender = trimmed;
                  break;
                }
              }
            }
            if (_chatProvider != null && newSender != null && !isGrp) {
              final resolvedEff = _chatProvider!.resolveEffectiveContactName(
                chat,
                incomingServerName: newSender,
              );
              if (resolvedEff.isNotEmpty) {
                newSender = resolvedEff;
              }
            }
            // Prioritaskan avatar dari Link / Room (spesifik channel) sebelum ContactReal (yang bisa dipakai lintas channel)
            final rawAvatar =
                <String?>[
                  linkContactMap['Photo']?.toString(),
                  linkContactMap['photo']?.toString(),
                  linkContactMap['CtImg']?.toString(),
                  linkContactMap['LinkImg']?.toString(),
                  linkContactMap['AvatarUrl']?.toString(),
                  linkContactMap['Img']?.toString(),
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
                  contactMap['Photo']?.toString(),
                  contactMap['photo']?.toString(),
                  contactMap['CtImg']?.toString(),
                  contactMap['Img']?.toString(),
                  contactMap['AvatarUrl']?.toString(),
                  contactMap['avatar_url']?.toString(),
                  contactMap['Picture']?.toString(),
                  contactMap['picture']?.toString(),
                ].firstWhere(
                  (v) =>
                      v != null &&
                      v.trim().isNotEmpty &&
                      v.trim().toLowerCase() != 'null',
                  orElse: () => null,
                );
            String? newAvatar;
            if (rawAvatar != null) {
              newAvatar = AuthenticatedAvatar.formatAvatarUrl(rawAvatar);
            }

            setState(() {
              chat = chat.copyWith(
                accountId:
                    (chAccId != null && chAccId.isNotEmpty && chAccId != '0')
                    ? chAccId
                    : chat.accountId,
                channelName:
                    (chAccNm != null &&
                        chAccNm.isNotEmpty &&
                        chAccNm != 'Not Found')
                    ? chAccNm
                    : chat.channelName,
                contactId: isGrp
                    ? ''
                    : ((linkId != null && linkId.isNotEmpty && linkId != '0')
                          ? linkId
                          : chat.contactId),
                link: isGrp
                    ? chat.link
                    : ((linkId != null && linkId.isNotEmpty && linkId != '0')
                          ? linkId
                          : chat.link),
                extId: isGrp
                    ? ''
                    : ((extId != null && extId.isNotEmpty)
                          ? extId
                          : chat.extId),
                isGroup: isGrp,
                groupId: resolvedGrpId,
                groupName: resolvedGrpNm,
                sender:
                    (newSender != null &&
                        newSender.isNotEmpty &&
                        newSender != 'null')
                    ? newSender
                    : chat.sender,
                clearAvatarUrl:
                    (_chatProvider?.isAvatarRecentlyEdited(chat) != true) &&
                    (newAvatar == null || newAvatar.isEmpty),
                avatarUrl: (_chatProvider?.isAvatarRecentlyEdited(chat) == true)
                    ? (_chatProvider?.getSavedAvatarUrl(chat) ?? chat.avatarUrl)
                    : ((newAvatar != null && newAvatar.isNotEmpty)
                          ? newAvatar
                          : null),
              );
            });

            // Update nama & avatar ke ChatProvider agar daftar chat & header ikut sinkron.
            final chatProvForDetail = _chatProvider;
            if (chatProvForDetail != null) {
              final existingSaved = chatProvForDetail.getSavedContactName(chat);
              if (!isGrp &&
                  (existingSaved == null || existingSaved.isEmpty) &&
                  chat.sender.isNotEmpty) {
                chatProvForDetail.syncContactNameFromServer(chat, chat.sender);
              }
              final provIdx = chatProvForDetail.allChats.indexWhere(
                (c) => c.id == chat.id,
              );
              if (provIdx != -1) {
                final providerChat = chatProvForDetail.allChats[provIdx];
                final effectiveSender =
                    (existingSaved != null && existingSaved.isNotEmpty)
                    ? existingSaved
                    : (chat.sender.isEmpty ? providerChat.sender : chat.sender);
                chatProvForDetail.updateLocalChat(
                  providerChat.copyWith(
                    sender: effectiveSender,
                    avatarUrl:
                        (chatProvForDetail.isAvatarRecentlyEdited(chat) == true)
                        ? (chatProvForDetail.getSavedAvatarUrl(chat) ??
                              providerChat.avatarUrl)
                        : ((newAvatar != null && newAvatar.isNotEmpty)
                              ? newAvatar
                              : null),
                    isGroup: isGrp,
                    groupId: resolvedGrpId,
                    groupName: resolvedGrpNm,
                  ),
                );
              }
              if (newAvatar != null && newAvatar.isNotEmpty) {
                chatProvForDetail.saveCachedAvatarUrl(chat, newAvatar);
              } else if (!chatProvForDetail.isAvatarRecentlyEdited(chat)) {
                chatProvForDetail.clearCachedAvatarUrl(chat);
              }
            }

            debugPrint(
              'ChatDetail: ✅ Refreshed room details: ChAccId=$chAccId, isGroup=$isGrp, GrpId=${chat.groupId}, GrpNm=${chat.groupName}',
            );
          })
          .catchError((e) {
            debugPrint('ChatDetail: ⚠️ Background getDetailRoom error: $e');
          });
      // Polling dimulai setelah _loadInitialMessages selesai (di dalam fungsinya)
      // _fetchQuickReplies hanya dipanggil saat user mengetik '/' (lazy)
    });
  }

  // FITUR: Hapus Semua Pesan (Clear Chat Lokal)
  // FUNGSI: Menampilkan dialog konfirmasi dan mengosongkan state pesan saat ini secara lokal di perangkat.
  void _showClearConfirmationDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear Chat'),
        content: const Text(
          'Are you sure you want to delete all messages in this conversation?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () {
              setState(() {
                _messages.clear();
                _invalidateDisplayMessagesCache();
              });
              Navigator.pop(context);
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('Chat cleared')));
            },
            child: const Text('CLEAR', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  // FITUR: Kustomisasi Latar Belakang Chat (Wallpaper/Warna)
  // FUNGSI: Menampilkan modal bagi pengguna untuk mengubah tampilan latar belakang ruangan obrolan (warna solid atau gambar galeri).
  void _showBackgroundPicker() {
    final settings = Provider.of<ChatSettingsProvider>(context, listen: false);
    final colors = [
      null,
      Colors.blueGrey[50],
      Colors.green[50],
      Colors.purple[50],
      Colors.amber[50],
      Colors.red[50],
      Colors.blue[50],
    ];

    showModalBottomSheet(
      context: context,
      builder: (context) => Container(
        padding: const EdgeInsets.all(16),
        height: 260,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Choose Background',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            // Solid colors row
            const Text(
              'Solid Colors',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 50,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: colors.length,
                itemBuilder: (context, index) {
                  final color = colors[index];
                  final isSelected =
                      settings.backgroundImagePath == null &&
                      settings.backgroundColor == color;

                  return GestureDetector(
                    onTap: () {
                      settings.setBackgroundColor(color);
                      Navigator.pop(context);
                    },
                    child: Container(
                      width: 50,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: color ?? Colors.grey[200],
                        shape: BoxShape.circle,
                        border: isSelected
                            ? Border.all(color: Colors.blue, width: 3)
                            : null,
                      ),
                      child: color == null
                          ? const Icon(Icons.block, size: 20)
                          : null,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            // Wallpaper image option
            const Text(
              'Wallpaper',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                GestureDetector(
                  onTap: () async {
                    Navigator.pop(context);
                    final picker = ImagePicker();
                    final XFile? picked = await picker.pickImage(
                      source: ImageSource.gallery,
                      maxWidth: 1920,
                      maxHeight: 1920,
                      imageQuality: 90,
                    );
                    if (picked != null) {
                      settings.setBackgroundImage(picked.path);
                    }
                  },
                  child: Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.1),
                      shape: BoxShape.circle,
                      border: settings.backgroundImagePath != null
                          ? Border.all(color: Colors.blue, width: 3)
                          : null,
                    ),
                    child: const Icon(
                      Icons.image,
                      color: Colors.blue,
                      size: 24,
                    ),
                  ),
                ),
                if (settings.backgroundImagePath != null) ...[
                  const SizedBox(width: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(settings.backgroundImagePath!),
                      width: 50,
                      height: 50,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Current',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  bool _isSending = false;
  final List<({Message message, Message? replyTarget})> _textSendQueue = [];
  bool _isProcessingSendQueue = false;

  // =====================================================================
  // [KATA KUNCI: Kirim Pesan Teks | Send Message | REST API | SignalR]
  // [FITUR: Pengiriman Pesan Teks Obrolan]
  // [RENTANG: Baris ~2665 - 2755]
  // [FUNGSI: Mengirimkan teks yang diinputkan pengguna ke server (menggunakan
  //          REST API atau SignalR). Menerapkan optimistic UI update (pesan
  //          langsung muncul di layar sebelum response server), menangani
  //          status terkirim/pending, serta membersihkan input bar.]
  // =====================================================================
  // [FITUR: Auto Assign Human Agent]
  // [FUNGSI: Saat agen membalas percakapan yang masih Unassigned, otomatis
  //          ubah statusnya menjadi Assigned dan catat user yang sedang login
  //          sebagai penanggung jawab obrolan.]
  // =====================================================================
  Future<void> _autoAssignAgentIfUnassigned() async {
    // 1. Kondisi B: Jangan ubah jika percakapan sudah berstatus Assigned ke suatu agen
    final statusLower = chat.status.toLowerCase();
    final agentNameLower = chat.agentName.trim().toLowerCase();
    final isAlreadyAssigned =
        (statusLower == 'assigned' || chat.status == '2') &&
        agentNameLower.isNotEmpty &&
        agentNameLower != 'unassigned';
    if (isAlreadyAssigned) {
      debugPrint(
        'ChatDetail: [AutoAssign] Percakapan sudah memiliki human agent (${chat.agentName}). Lewati.',
      );
      return;
    }

    // Jangan lakukan assignment jika percakapan berstatus Resolved atau Archived
    if (statusLower == 'resolved' || statusLower == '3' || chat.isArchived) {
      return;
    }

    try {
      final chatProvider = Provider.of<ChatProvider>(context, listen: false);
      final agentInfo = await chatProvider.getLoggedInAgentInfo();
      if (agentInfo == null ||
          agentInfo['userId'] == null ||
          agentInfo['userId']!.isEmpty) {
        debugPrint(
          'ChatDetail: ⚠️ [AutoAssign] Info user login tidak valid. Lewati.',
        );
        return;
      }

      final agentId = agentInfo['userId']!;
      final agentName = agentInfo['userName'] ?? 'Agent';

      // 1. Optimistic update state lokal halaman detail
      if (mounted) {
        setState(() {
          chat = chat.copyWith(status: 'Assigned', agentName: agentName);
        });
      }

      // 2. Jalankan auto-assign di ChatProvider (update backend, cache, and state)
      await chatProvider.autoAssignIfUnassigned(
        chat.id,
        chId: chat.chId,
        ctId: chat.contactId,
      );
      debugPrint(
        '✅ [AutoAssign] Room ${chat.id} automatically assigned to $agentName (ID: $agentId)',
      );
    } catch (e) {
      debugPrint('❌ [AutoAssign] Error auto assigning agent: $e');
    }
  }

  // =====================================================================
  /// Resolves reply metadata from [targetReplyMsg] so SignalR KirimPesan
  /// sends the NoBox server message ID (`Id`) and full reply context to the
  /// backend (matching Nobox AI so external apps show the quoted message).
  ({
    String? replyId,
    String? replyMsg,
    String? replyFrom,
    String? replyType,
    String? replyFiles,
  })?
  _buildReplyPayload(Message? targetReplyMsg) {
    if (targetReplyMsg == null) return null;

    Message resolvedTarget = targetReplyMsg;
    if (targetReplyMsg.id.isEmpty ||
        targetReplyMsg.id.startsWith('temp_') ||
        targetReplyMsg.idAlias == null ||
        targetReplyMsg.idAlias!.isEmpty) {
      final foundIdx = _messages.lastIndexWhere(
        (m) =>
            !m.id.startsWith('temp_') &&
            m.id.isNotEmpty &&
            ((targetReplyMsg.id.isNotEmpty && m.id == targetReplyMsg.id) ||
                (targetReplyMsg.idAlias != null &&
                    targetReplyMsg.idAlias!.isNotEmpty &&
                    m.idAlias == targetReplyMsg.idAlias) ||
                (m.isMe == targetReplyMsg.isMe &&
                    m.content.trim() == targetReplyMsg.content.trim() &&
                    (m.rawTime == targetReplyMsg.rawTime ||
                        targetReplyMsg.id.isEmpty ||
                        targetReplyMsg.id.startsWith('temp_')))),
      );
      if (foundIdx != -1) {
        resolvedTarget = _messages[foundIdx];
      }
    }

    // Backend NoBox (ChatHub.KirimPesan) menggunakan ID internal database (ChatMessages.Id)
    // untuk mencari pesan asli beserta IdAlias-nya saat meneruskan reply ke WhatsApp/Telegram.
    final finalReplyId =
        (!resolvedTarget.id.startsWith('temp_') && resolvedTarget.id.isNotEmpty)
        ? resolvedTarget.id
        : (resolvedTarget.idAlias != null && resolvedTarget.idAlias!.isNotEmpty
              ? resolvedTarget.idAlias
              : null);

    if (finalReplyId == null || finalReplyId.isEmpty) return null;

    final finalReplyMsg = resolvedTarget.content;

    String finalReplyFrom;
    final rawFrom = resolvedTarget.fromId?.trim();
    if (rawFrom != null && rawFrom.isNotEmpty && rawFrom != '0') {
      finalReplyFrom = rawFrom;
    } else if (resolvedTarget.isMe) {
      finalReplyFrom = chat.accountId.isNotEmpty && chat.accountId != '0'
          ? chat.accountId
          : '0';
    } else {
      finalReplyFrom = chat.effectiveIdExt.isNotEmpty
          ? chat.effectiveIdExt
          : (chat.extId.isNotEmpty
                ? chat.extId
                : (chat.ctRealId.isNotEmpty ? chat.ctRealId : '0'));
    }

    String finalReplyType;
    switch (resolvedTarget.messageType) {
      case MessageType.text:
        finalReplyType = '1';
        break;
      case MessageType.voice:
        finalReplyType = '2';
        break;
      case MessageType.image:
        finalReplyType = '3';
        break;
      case MessageType.video:
        finalReplyType = '4';
        break;
      case MessageType.document:
        finalReplyType = '5';
        break;
      case MessageType.sticker:
        finalReplyType = '16';
        break;
    }

    String? finalReplyFiles;
    final mediaUrl =
        resolvedTarget.imageUrl ??
        resolvedTarget.videoUrl ??
        resolvedTarget.audioPath ??
        resolvedTarget.documentUrl;
    if (mediaUrl != null && mediaUrl.isNotEmpty) {
      finalReplyFiles = jsonEncode([
        {
          'Filename': mediaUrl,
          if (resolvedTarget.documentName != null &&
              resolvedTarget.documentName!.isNotEmpty)
            'OriginalName': resolvedTarget.documentName,
        },
      ]);
    }

    return (
      replyId: finalReplyId,
      replyMsg: finalReplyMsg,
      replyFrom: finalReplyFrom,
      replyType: finalReplyType,
      replyFiles: finalReplyFiles,
    );
  }

  // =====================================================================
  void _sendMessage() async {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final isArchived = chat.isArchived || chatProvider.isRoomArchived(chat.id);
    if (isArchived) return;

    // JIKA DALAM MODE EDIT: JALANKAN PROSES UPDATE PESAN (BUKAN INSERT BARU)
    if (_editingMessage != null) {
      if (_isSending) return;
      await _submitEditMessage();
      return;
    }

    final content = _messageController.text.trim();
    if (content.isEmpty) return;

    final now = DateTime.now();
    final timeString = _formatFullTime(now);

    final targetReplyMsg = _repliedMessage;
    final replyPayload = _buildReplyPayload(targetReplyMsg);
    final newMessage = Message(
      content: content,
      isMe: true,
      time: timeString,
      rawTime: now.toUtc().toIso8601String(),
      status: MessageStatus.sent,
      repliedMessage: targetReplyMsg,
      replyId: replyPayload?.replyId ?? targetReplyMsg?.id,
      ack: 1,
    );

    setState(() {
      _messages.add(newMessage);
      _messageController.clear();
      _repliedMessage = null;
    });

    _scrollToBottom();

    // FIX: Optimistic update for Chat List preview so it appears instantly when returning to list
    chatProvider.updateLocalLastMessage(chat.id, content, isFromMe: true);

    _textSendQueue.add((message: newMessage, replyTarget: targetReplyMsg));
    unawaited(_processTextSendQueue());
  }

  Future<void> _processTextSendQueue() async {
    if (_isProcessingSendQueue) return;
    _isProcessingSendQueue = true;
    try {
      while (_textSendQueue.isNotEmpty) {
        final item = _textSendQueue.removeAt(0);
        await _executeSendTextMessage(
          item.message,
          targetReplyMsg: item.replyTarget,
        );
      }
    } finally {
      _isProcessingSendQueue = false;
    }
  }

  Future<void> _retryFailedMessage(Message failedMessage) async {
    if (failedMessage.ack != 4) return;
    final idx = _messages.indexWhere(
      (m) =>
          identical(m, failedMessage) ||
          (m.isMe &&
              m.ack == 4 &&
              m.content == failedMessage.content &&
              m.rawTime == failedMessage.rawTime),
    );
    if (idx == -1) return;

    final retryingMsg = _messages[idx].copyWith(
      status: MessageStatus.sent,
      ack: 1,
    );
    setState(() {
      _messages[idx] = retryingMsg;
    });
    _textSendQueue.add((
      message: retryingMsg,
      replyTarget: retryingMsg.repliedMessage,
    ));
    unawaited(_processTextSendQueue());
  }

  Future<
    ({
      String? replyId,
      String? replyMsg,
      String? replyFrom,
      String? replyType,
      String? replyFiles,
    })?
  >
  _resolveReplyPayloadAsync(Message? targetReplyMsg) async {
    if (targetReplyMsg == null) return null;
    var payload = _buildReplyPayload(targetReplyMsg);
    if (payload != null) return payload;

    // Jika pesan target baru dikirim sehingga belum punya server ID di memori,
    // coba sinkronkan pesan terbaru terlebih dahulu agar ID database server didapat.
    await _fetchLatestMessagesImmediately(take: 15);
    return _buildReplyPayload(targetReplyMsg);
  }

  Future<void> _executeSendTextMessage(
    Message newMessage, {
    Message? targetReplyMsg,
  }) async {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final content = newMessage.content;
    final replyPayload = await _resolveReplyPayloadAsync(targetReplyMsg);

    final isTelegram =
        chat.chId == '2' ||
        chat.channelType.toLowerCase().contains('telegram') ||
        chat.channelName.toLowerCase().contains('telegram');

    bool isSuccess = false;
    String? errorMsg;

    String finalContent = content;
    final String? finalReplyId = replyPayload?.replyId;
    final String? finalReplyMsg = replyPayload?.replyMsg;
    final String? finalReplyFrom = replyPayload?.replyFrom;
    final String? finalReplyType = replyPayload?.replyType;
    final String? finalReplyFiles = replyPayload?.replyFiles;

    final isGroupChat = chat.isGroupChat;

    final resolvedGroupId = isGroupChat
        ? (chat.groupId.isNotEmpty &&
                  chat.groupId != '0' &&
                  chat.groupId.toLowerCase() != 'null'
              ? chat.groupId
              : (isTelegram && chat.ctRealId.startsWith('-')
                    ? chat.ctRealId
                    : (isTelegram && chat.link.startsWith('-')
                          ? chat.link
                          : (chat.id.startsWith('-') ? chat.id : null))))
        : null;

    final bool isGroupIdentityMissing =
        isGroupChat &&
        (resolvedGroupId == null ||
            resolvedGroupId.isEmpty ||
            resolvedGroupId == '0' ||
            resolvedGroupId.toLowerCase() == 'null');

    final bool hasValidServerRoomId =
        chat.id.isNotEmpty &&
        chat.id != '0' &&
        chat.id.toLowerCase() != 'null' &&
        !chat.id.startsWith('temp_') &&
        !RegExp(r'^1[6-9]\d{11}$').hasMatch(chat.id.trim());

    final String resolvedReceiver = isGroupChat
        ? (hasValidServerRoomId ? chat.id : (resolvedGroupId ?? ''))
        : (chat.id.isNotEmpty &&
                  chat.id != '0' &&
                  !chat.id.startsWith('temp_')
              ? chat.id
              : (chat.ctRealId.isNotEmpty ? chat.ctRealId : chat.contactId));

    final resolvedExtId = isGroupChat
        ? null
        : (chat.effectiveIdExt.isNotEmpty
              ? chat.effectiveIdExt
              : (chat.extId.isNotEmpty
                    ? chat.extId
                    : (chat.ctRealId.isNotEmpty &&
                              !chat.ctRealId.startsWith('-') &&
                              (chat.ctRealId.contains('@') ||
                                  chat.ctRealId.startsWith('62') ||
                                  chat.ctRealId.startsWith('08') ||
                                  chat.ctRealId.startsWith('+'))
                          ? chat.ctRealId
                          : (chat.sender
                                        .replaceAll(RegExp(r'[^0-9]'), '')
                                        .length >=
                                    9 &&
                                (chat.sender.startsWith('+') ||
                                    chat.sender.startsWith('08') ||
                                    chat.sender.startsWith('62'))
                                ? chat.sender
                                : null))));

    try {
      if (isGroupIdentityMissing) {
        errorMsg = 'Data identitas grup belum lengkap atau tidak valid';
      } else if (targetReplyMsg != null &&
          (finalReplyId == null || finalReplyId.isEmpty)) {
        errorMsg = 'Original message ID is not available yet for reply';
      } else if (finalReplyId != null) {
        if (!SignalRService().isConnected) {
          try {
            await SignalRService().connect();
          } catch (_) {}
        }
        if (SignalRService().isConnected) {
          debugPrint('ChatDetail: 🚀 Mengirim reply via SignalR (KirimPesan)...');
          final signalRError = await chatProvider.sendMessageViaSignalR(
            chat: chat,
            type: "1",
            msg: finalContent,
            replyId: finalReplyId,
            replyMsg: finalReplyMsg,
            replyFrom: finalReplyFrom,
            replyType: finalReplyType,
            replyFiles: finalReplyFiles,
          );
          if (signalRError == null) {
            isSuccess = true;
            errorMsg = null;
            chatProvider.recordRecentSentMessage(chat.id, finalContent);
          } else {
            errorMsg = signalRError;
          }
        }
        // Fallback ke REST API /Inbox/Send jika SignalR belum terhubung atau gagal
        if (!isSuccess) {
          final restResp = await _chatService.sendMessage(
            MessageRequest(
              receiver: resolvedReceiver,
              content: finalContent,
              accountId: _getResolvedAccountId(chatProvider),
              contactId: isGroupChat
                  ? null
                  : (chat.contactId.isNotEmpty ? chat.contactId : chat.link),
              extId: resolvedExtId,
              channelId: chat.chId,
              groupId: resolvedGroupId,
              replyId: finalReplyId,
              isTelegram: isTelegram,
            ),
          );
          if (!restResp.isError) {
            isSuccess = true;
            errorMsg = null;
            chatProvider.recordRecentSentMessage(chat.id, finalContent);
          } else {
            errorMsg = restResp.error ?? errorMsg;
          }
        }
      } else {
        debugPrint(
          'ChatDetail: 🚀 Mengirim pesan via REST API /Inbox/Send (seperti Nobox AI)...',
        );
        final restResp = await _chatService.sendMessage(
          MessageRequest(
            receiver: resolvedReceiver,
            content: finalContent,
            accountId: _getResolvedAccountId(chatProvider),
            contactId: isGroupChat
                ? null
                : (chat.contactId.isNotEmpty ? chat.contactId : chat.link),
            extId: resolvedExtId,
            channelId: chat.chId,
            groupId: resolvedGroupId,
            replyId: finalReplyId,
            isTelegram: isTelegram,
          ),
        );

        if (!restResp.isError) {
          isSuccess = true;
          errorMsg = null;
          debugPrint(
            'ChatDetail: ✅ Pesan berhasil terkirim via REST API /Inbox/Send!',
          );
          chatProvider.recordRecentSentMessage(chat.id, finalContent);
        } else {
          errorMsg = restResp.error;
          debugPrint(
            'ChatDetail: ⚠️ REST API /Inbox/Send gagal ($errorMsg). Mencoba fallback SignalR...',
          );
          if (!SignalRService().isConnected) {
            try {
              await SignalRService().connect();
            } catch (_) {}
          }
          if (SignalRService().isConnected) {
            final signalRError = await chatProvider.sendMessageViaSignalR(
              chat: chat,
              type: "1",
              msg: finalContent,
              replyId: finalReplyId,
              replyMsg: finalReplyMsg,
              replyFrom: finalReplyFrom,
              replyType: finalReplyType,
              replyFiles: finalReplyFiles,
            );
            if (signalRError == null) {
              isSuccess = true;
              errorMsg = null;
              chatProvider.recordRecentSentMessage(chat.id, finalContent);
            } else {
              errorMsg = restResp.error ?? signalRError;
            }
          }
        }
      }
    } catch (e) {
      debugPrint(
        'ChatDetail: ⚠️ Exception pada pengiriman: $e.',
      );
      errorMsg = e.toString();
      if (finalReplyId == null) {
        try {
          if (!SignalRService().isConnected) {
            await SignalRService().connect();
          }
          if (SignalRService().isConnected) {
            final signalRError = await chatProvider.sendMessageViaSignalR(
              chat: chat,
              type: "1",
              msg: finalContent,
              replyId: finalReplyId,
              replyMsg: finalReplyMsg,
              replyFrom: finalReplyFrom,
              replyType: finalReplyType,
              replyFiles: finalReplyFiles,
            );
            if (signalRError == null) {
              isSuccess = true;
              errorMsg = null;
              chatProvider.recordRecentSentMessage(chat.id, finalContent);
            } else {
              errorMsg = signalRError;
            }
          }
        } catch (e2) {
          errorMsg = e2.toString();
        }
      }
    }

    // Find message by reference or by ID / content to survive modifications
    int currentIndex = _messages.indexOf(newMessage);
    if (currentIndex == -1) {
      currentIndex = _messages.indexWhere(
        (m) =>
            (newMessage.id.isNotEmpty && m.id == newMessage.id) ||
            (m.content == newMessage.content &&
                m.isMe &&
                (m.time == newMessage.time || m.rawTime == newMessage.rawTime)),
      );
    }

    // CACHE DULU WALAU USER SUDAH KELUAR HALAMAN (mounted = false)
    if (isSuccess) {
      // Auto assign human agent HANYA setelah pesan dipastikan berhasil terkirim!
      unawaited(_autoAssignAgentIfUnassigned());

      final resolvedId = finalReplyId ?? newMessage.replyId;
      final existingAck =
          currentIndex != -1 ? _messages[currentIndex].ack : newMessage.ack;
      final nextAck = existingAck >= 3 ? existingAck : 2;
      final nextStatus =
          nextAck >= 3 ? MessageStatus.delivered : MessageStatus.sent;

      final updatedMessage = currentIndex != -1
          ? _messages[currentIndex].copyWith(
              status: nextStatus,
              ack: nextAck,
              replyId: resolvedId,
            )
          : newMessage.copyWith(
              status: nextStatus,
              ack: nextAck,
              replyId: resolvedId,
            );

      _localSentCache.putIfAbsent(_localSentKey, () => []);
      _localSentCache[_localSentKey]!.add(
        _CachedSentMessage(updatedMessage, DateTime.now()),
      );
      _savePersistentMessages();
      debugPrint(
        'LocalCache: Pesan (Sukses) disimpan ke cache walau user pindah halaman. Total cache[${chat.id}]: ${_localSentCache[_localSentKey]!.length}',
      );
      chatProvider.recordRecentSentMessage(chat.id, content);
      chatProvider.updateLocalLastMessage(chat.id, content, isFromMe: true);
    }

    if (mounted && currentIndex != -1) {
      if (isSuccess) {
        final existingAck = _messages[currentIndex].ack;
        final nextAck = existingAck >= 3 ? existingAck : 2;
        final nextStatus =
            nextAck >= 3 ? MessageStatus.delivered : MessageStatus.sent;
        setState(() {
          _messages[currentIndex] = _messages[currentIndex].copyWith(
            status: nextStatus,
            ack: nextAck,
            replyId: finalReplyId ?? _messages[currentIndex].replyId,
          );
        });

        Provider.of<ChatProvider>(
          context,
          listen: false,
        ).updateLocalLastMessage(chat.id, content, isFromMe: true);
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) _startChatSyncPolling();
        });
      } else {
        final failedMsg = _messages[currentIndex].copyWith(ack: 4);
        setState(() {
          _messages[currentIndex] = failedMsg;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to send: $errorMsg'),
            backgroundColor: Colors.redAccent,
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: () => _retryFailedMessage(failedMsg),
            ),
          ),
        );
      }
    }
  }

  // ─────────────────────────────────────────────
  //  ATTACHMENT PANEL TOGGLE
  // ─────────────────────────────────────────────

  // FITUR: Toggle Panel Lampiran
  // FUNGSI: Membuka atau menutup panel menu lampiran (attachment) yang berisi opsi Kamera, Galeri, Video, Lokasi, dll.
  void _toggleAttachmentPanel() {
    setState(() {
      _showAttachmentPanel = !_showAttachmentPanel;
    });
  }

  // =====================================================================
  // [KATA KUNCI: Kamera | Camera Picker | Ambil Foto | Lampiran Kamera]
  // [FITUR: Ambil Foto dari Kamera & Kirim]
  // [RENTANG: Baris ~2880 - 2975]
  // [FUNGSI: Membuka kamera bawaan perangkat untuk memotret foto, menampilkan
  //          layar pratinjau (FilePreviewScreen), mengunggah ke server, dan
  //          mengirimkannya sebagai pesan gambar ke obrolan.]
  // =====================================================================
  Future<void> _pickAndSendFromCamera() async {
    setState(() => _showAttachmentPanel = false);
    final picker = ImagePicker();
    final XFile? pickedFile = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 1920,
      maxHeight: 1920,
      imageQuality: 85,
    );

    if (pickedFile == null) return;

    final compressedFile = await ImageCompressHelper.compressToWebP(
      File(pickedFile.path),
    );
    final compressedPath = compressedFile.path;
    final compressedName = compressedPath.split(Platform.pathSeparator).last;

    // Show preview before sending
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _focusNode.unfocus();
    final previewResult = await Navigator.push<FilePreviewResult>(
      context,
      MaterialPageRoute(
        builder: (_) => FilePreviewScreen(
          filePath: compressedPath,
          fileName: compressedName,
          fileType: FilePreviewType.photo,
          enableCaption: true,
        ),
      ),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    _focusNode.unfocus();
    if (previewResult == null || !previewResult.confirmed) return;

    final caption = previewResult.caption.trim();
    final displayContent = caption.isNotEmpty ? caption : '📷 Photo';

    final now = DateTime.now();
    final timeString = _formatFullTime(now);
    final targetReplyMsg = _repliedMessage;
    final replyPayload = _buildReplyPayload(targetReplyMsg);

    final tempImgId = 'temp_img_${now.millisecondsSinceEpoch}';
    final newMessage = Message(
      id: tempImgId,
      content: displayContent,
      isMe: true,
      time: timeString,
      rawTime: now.toUtc().toIso8601String(),
      status: MessageStatus.sent,
      ack: 1,
      messageType: MessageType.image,
      imagePath: compressedPath,
      repliedMessage: targetReplyMsg,
      replyId: replyPayload?.replyId ?? targetReplyMsg?.id,
    );

    final chatProvider = Provider.of<ChatProvider>(context, listen: false);

    setState(() {
      _messages.add(newMessage);
      _repliedMessage = null;
    });

    _scrollToBottom();
    chatProvider.updateLocalLastMessage(
      chat.id,
      displayContent,
      lastMessageType: '3',
      isFromMe: true,
    );

    final response = await _chatService.sendImageMessage(
      chat.id,
      compressedPath,
      accountId: _getResolvedAccountId(chatProvider),
      channelId: _isTelegramChat ? '2' : chat.chId,
      contactId:
          (chat.isGroup ||
              (_isTelegramChat &&
                  (chat.groupId.startsWith('-') ||
                      chat.ctRealId.startsWith('-'))))
          ? null
          : chat.contactId,
      link: chat.link,
      groupId: chat.groupId.isNotEmpty && chat.groupId != '0'
          ? chat.groupId
          : (_isTelegramChat && chat.ctRealId.startsWith('-')
                ? chat.ctRealId
                : null),
      caption: caption.isNotEmpty ? caption : null,
      replyId: replyPayload?.replyId,
      replyMsg: replyPayload?.replyMsg,
      replyFrom: replyPayload?.replyFrom,
      replyType: replyPayload?.replyType,
      replyFiles: replyPayload?.replyFiles,
    );

    if (mounted) {
      final messageIndex = _messages.indexWhere((m) => m.id == tempImgId);
      if (messageIndex != -1) {
        if (!response.isError) {
          _autoAssignAgentIfUnassigned();
          final updatedMsg = _messages[messageIndex].copyWith(
            status: MessageStatus.delivered,
            ack: 3,
            imageUrl: response.data,
          );
          _localSentCache.putIfAbsent(_localSentKey, () => []);
          _localSentCache[_localSentKey]!.add(
            _CachedSentMessage(updatedMsg, DateTime.now()),
          );
          _savePersistentMessages();

          setState(() {
            _messages[messageIndex] = updatedMsg;
          });
          Timer(const Duration(seconds: 2), () {
            if (!mounted) return;
            final readIdx = _messages.indexWhere((m) => m.id == tempImgId);
            if (readIdx != -1) {
              setState(() {
                _messages[readIdx] = _messages[readIdx].copyWith(
                  status: MessageStatus.read,
                  ack: 5,
                );
              });
            }
          });
        } else {
          setState(() {
            _messages[messageIndex] = _messages[messageIndex].copyWith(ack: 4);
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to send image: ${response.error}'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
      }
    }
  }

  // =====================================================================
  // [KATA KUNCI: Video | Video Picker | Kirim Video | Lampiran Video]
  // [FITUR: Pilih Video dari Galeri & Kirim]
  // [RENTANG: Baris ~2980 - 3220]
  // [FUNGSI: Membuka galeri video perangkat dengan batas durasi maksimal 5 menit,
  //          menampilkan pratinjau, mengunggah video ke server NoBox, dan
  //          mengirimkannya sebagai pesan video.]
  // =====================================================================
  Future<void> _pickAndSendVideo() async {
    setState(() => _showAttachmentPanel = false);
    final picker = ImagePicker();
    final XFile? pickedFile = await picker.pickVideo(
      source: ImageSource.gallery,
      maxDuration: const Duration(minutes: 5),
    );

    if (pickedFile == null) return;

    // Show preview before sending
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _focusNode.unfocus();
    final previewResult = await Navigator.push<FilePreviewResult>(
      context,
      MaterialPageRoute(
        builder: (_) => FilePreviewScreen(
          filePath: pickedFile.path,
          fileName: pickedFile.name,
          fileType: FilePreviewType.video,
          enableCaption: true,
        ),
      ),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    _focusNode.unfocus();
    if (previewResult == null || !previewResult.confirmed) return;

    final caption = previewResult.caption.trim();

    final now = DateTime.now();
    final timeString = _formatFullTime(now);

    final pLower = pickedFile.path.toLowerCase();
    final nLower = pickedFile.name.toLowerCase();

    // Stiker HANYA jika berekstensi .tgs, .webp, atau nama filenya mengandung kata 'sticker' / 'stiker'
    final isTgsSticker = pLower.endsWith('.tgs') || nLower.endsWith('.tgs');
    final isStickerFile =
        isTgsSticker ||
        pLower.endsWith('.webp') ||
        nLower.endsWith('.webp') ||
        nLower.contains('sticker') ||
        nLower.contains('stiker');

    // Animated video sticker HANYA jika file terbukti stiker DAN berformat animasi (.webm)
    final isAnimatedVideoSticker =
        isStickerFile && (pLower.endsWith('.webm') || nLower.endsWith('.webm'));

    final isStaticSticker =
        isStickerFile && !isAnimatedVideoSticker && !isTgsSticker;

    // JIKA BUKAN STIKER, WAJIB '🎬 Video' jika tanpa caption (tidak boleh ada .mp4 atau .mov yang jadi '🎬 Sticker')
    final baseLabel = isStickerFile
        ? (isAnimatedVideoSticker || isTgsSticker ? '🎬 Sticker' : '🌟 Sticker')
        : '🎬 Video';
    final displayContent = (!isStickerFile && caption.isNotEmpty)
        ? caption
        : baseLabel;

    final tempId = 'temp_video_${DateTime.now().millisecondsSinceEpoch}';

    // Registrasikan path video lokal agar bisa langsung diplay saat itu juga
    VideoPlayerScreen.registerLocalVideo(pickedFile.path, pickedFile.path);
    VideoPlayerScreen.registerLocalVideo(pickedFile.name, pickedFile.path);
    VideoPlayerScreen.registerLocalVideo(tempId, pickedFile.path);

    // Asynchronously copy video ke temporary cache agar selalu tersedia
    getTemporaryDirectory().then((tempDir) {
      try {
        final cachedFile = File(
          '${tempDir.path}/video_cache_${pickedFile.name}',
        );
        if (!cachedFile.existsSync()) {
          File(pickedFile.path).copySync(cachedFile.path);
          VideoPlayerScreen.registerLocalVideo(
            cachedFile.path,
            cachedFile.path,
          );
          VideoPlayerScreen.registerLocalVideo(
            pickedFile.name,
            cachedFile.path,
          );
        }
      } catch (e) {
        debugPrint('Video cache copy error: $e');
      }
    });

    final targetReplyMsg = _repliedMessage;
    final replyPayload = _buildReplyPayload(targetReplyMsg);

    final newMessage = Message(
      id: tempId,
      content: displayContent,
      isMe: true,
      time: timeString,
      rawTime: now.toUtc().toIso8601String(),
      status: MessageStatus.sent,
      messageType: isStickerFile ? MessageType.sticker : MessageType.video,
      videoUrl: pickedFile.path,
      imagePath: pickedFile.path,
      imageUrl: (isStaticSticker || isTgsSticker) ? pickedFile.path : null,
      ack: 1,
      repliedMessage: targetReplyMsg,
      replyId: replyPayload?.replyId ?? targetReplyMsg?.id,
    );

    // Simpan pesan & waktu sebelumnya untuk rollback jika kirim video gagal
    final prevLastMessage = chat.lastMessage;
    final prevTime = chat.time;
    final prevLastMessageType = chat.lastMessageType;

    final chatProvider = Provider.of<ChatProvider>(context, listen: false);

    setState(() {
      _messages.add(newMessage);
      _repliedMessage = null;
    });

    _scrollToBottom();
    chatProvider.updateLocalLastMessage(
      chat.id,
      displayContent,
      lastMessageType: isStickerFile ? '16' : '4',
      isFromMe: true,
    );

    final response = await _chatService.sendImageMessage(
      chat.id,
      pickedFile.path,
      accountId: _getResolvedAccountId(chatProvider),
      channelId: _isTelegramChat ? '2' : chat.chId,
      contactId:
          (chat.isGroup ||
              (_isTelegramChat &&
                  (chat.groupId.startsWith('-') ||
                      chat.ctRealId.startsWith('-'))))
          ? null
          : chat.contactId,
      link: chat.link,
      groupId: chat.groupId.isNotEmpty && chat.groupId != '0'
          ? chat.groupId
          : (_isTelegramChat && chat.ctRealId.startsWith('-')
                ? chat.ctRealId
                : null),
      caption: (!isStickerFile && caption.isNotEmpty) ? caption : null,
      replyId: replyPayload?.replyId,
      replyMsg: replyPayload?.replyMsg,
      replyFrom: replyPayload?.replyFrom,
      replyType: replyPayload?.replyType,
      replyFiles: replyPayload?.replyFiles,
    );

    if (mounted) {
      int messageIndex = _messages.indexWhere((m) => m.id == tempId);
      if (messageIndex == -1 && !response.isError) {
        final serverUrl = response.data?.toString() ?? '';
        final serverFileName = serverUrl.split('?').first.split('/').last;
        if (serverUrl.isNotEmpty) {
          messageIndex = _messages.indexWhere(
            (m) =>
                m.isMe &&
                (m.messageType == MessageType.video ||
                    m.messageType == MessageType.sticker) &&
                ((m.videoUrl != null &&
                        (m.videoUrl == serverUrl ||
                            (serverFileName.isNotEmpty &&
                                m.videoUrl!.contains(serverFileName)))) ||
                    (m.imageUrl != null &&
                        (m.imageUrl == serverUrl ||
                            (serverFileName.isNotEmpty &&
                                m.imageUrl!.contains(serverFileName))))),
          );
        }
      }
      if (messageIndex == -1) return;

      if (!response.isError) {
        _autoAssignAgentIfUnassigned();
        final serverUrl = response.data?.toString();
        if (serverUrl != null && serverUrl.isNotEmpty) {
          VideoPlayerScreen.registerLocalVideo(serverUrl, pickedFile.path);
          final serverFileName = serverUrl.split('?').first.split('/').last;
          if (serverFileName.isNotEmpty) {
            VideoPlayerScreen.registerLocalVideo(
              serverFileName,
              pickedFile.path,
            );
          }
        }
        final resolvedVideoUrl = (File(pickedFile.path).existsSync())
            ? pickedFile.path
            : (serverUrl ?? pickedFile.path);
        final currentMsg = _messages[messageIndex];
        final updatedMsg = currentMsg.copyWith(
          status: MessageStatus.delivered,
          videoUrl: resolvedVideoUrl,
          imagePath: pickedFile.path,
          imageUrl: serverUrl,
          ack: currentMsg.ack > 2 ? currentMsg.ack : 2,
        );
        setState(() {
          _messages[messageIndex] = updatedMsg;
        });

        // Hanya simpan ke _localSentCache jika pesan belum dikonfirmasi dengan ID server asli
        if (updatedMsg.id.isEmpty || updatedMsg.id.startsWith('temp_')) {
          _localSentCache.putIfAbsent(_localSentKey, () => []);
          _localSentCache[_localSentKey]!.add(
            _CachedSentMessage(updatedMsg, DateTime.now()),
          );
          _savePersistentMessages();
        }
      } else {
        // GAGAL KIRIM: Update status pesan jadi ack 4
        setState(() {
          _messages[messageIndex] = _messages[messageIndex].copyWith(ack: 4);
        });

        // ROLLBACK POSISI DI CHAT LIST: Kembalikan waktu & pesan ke semula
        // agar obrolan TIDAK terlempar ke paling bawah daftar chat!
        chatProvider.updateLocalLastMessage(
          chat.id,
          prevLastMessage,
          overrideTime: prevTime,
          lastMessageType: prevLastMessageType,
          updateTimeAndPosition:
              false, // Pertahankan posisinya seperti sebelumnya
        );

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.error_outline, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Failed to send video: ${response.error ?? "Upload error"}',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.only(bottom: 40, left: 20, right: 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }
    }
  }

  // ─────────────────────────────────────────────
  //  SEND PICKED IMAGE HELPER
  // ─────────────────────────────────────────────

  // FITUR: Mengirim Media Foto/Video (API Multipart)
  // FUNGSI: Mengunggah file (foto/video) menggunakan FormData (multipart/form-data) ke server, dan memperbarui status UI.
  Future<void> _openMediaGallery(Message tappedMessage) async {
    final List<MediaGalleryItem> items = [];
    int initialIndex = 0;

    for (final m in _messages) {
      if (m.messageType != MessageType.image &&
          m.messageType != MessageType.video) {
        continue;
      }

      final isVideo = m.messageType == MessageType.video;
      String? localPath;
      String mediaUrl = '';

      if (isVideo) {
        localPath =
            VideoPlayerScreen.findLocalVideo(m.videoUrl) ??
            VideoPlayerScreen.findLocalVideo(m.imageUrl) ??
            VideoPlayerScreen.findLocalVideo(m.imagePath);
        mediaUrl = (m.videoUrl != null && m.videoUrl!.isNotEmpty)
            ? m.videoUrl!
            : ((m.imageUrl != null && m.imageUrl!.isNotEmpty)
                  ? m.imageUrl!
                  : (m.imagePath ?? ''));
      } else {
        if (m.imagePath != null &&
            m.imagePath!.isNotEmpty &&
            File(m.imagePath!).existsSync()) {
          localPath = m.imagePath;
        }
        mediaUrl = (m.imageUrl != null && m.imageUrl!.isNotEmpty)
            ? m.imageUrl!
            : (m.imagePath ?? '');
      }

      if (mediaUrl.isEmpty && (localPath == null || localPath.isEmpty)) {
        continue;
      }

      final cleanedCaption = m.content
          .replaceAll('📷 Photo', '')
          .replaceAll('📷 Foto', '')
          .replaceAll('🎬 Video', '')
          .replaceAll('🌟 Sticker', '')
          .replaceAll('🎬 Sticker', '')
          .trim();

      if (identical(m, tappedMessage) ||
          (m.id.isNotEmpty && m.id == tappedMessage.id)) {
        initialIndex = items.length;
      }

      items.add(
        MediaGalleryItem(
          id: m.id.isNotEmpty ? m.id : 'media_${items.length}',
          isVideo: isVideo,
          mediaUrl: mediaUrl.isNotEmpty ? mediaUrl : (localPath ?? ''),
          localPath: localPath,
          caption: cleanedCaption.isNotEmpty ? cleanedCaption : null,
          time: m.time,
        ),
      );
    }

    if (items.isEmpty) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MediaGalleryViewerScreen(
          items: items,
          initialIndex: initialIndex,
          title: chat.sender,
        ),
      ),
    );
  }

  Future<void> _sendPickedImage(XFile pickedFile) async {
    final compressedFile = await ImageCompressHelper.compressToWebP(
      File(pickedFile.path),
    );
    final compressedPath = compressedFile.path;

    final now = DateTime.now();
    final timeString = _formatFullTime(now);
    final targetReplyMsg = _repliedMessage;
    final replyPayload = _buildReplyPayload(targetReplyMsg);

    final tempPickedImgId = 'temp_img_${now.millisecondsSinceEpoch}';
    final newMessage = Message(
      id: tempPickedImgId,
      content: '📷 Photo',
      isMe: true,
      time: timeString,
      rawTime: now.toUtc().toIso8601String(),
      status: MessageStatus.sent,
      messageType: MessageType.image,
      imagePath: compressedPath,
      ack: 1,
      repliedMessage: targetReplyMsg,
      replyId: replyPayload?.replyId ?? targetReplyMsg?.id,
    );

    final chatProvider = Provider.of<ChatProvider>(context, listen: false);

    setState(() {
      _messages.add(newMessage);
      _repliedMessage = null;
    });

    _scrollToBottom();
    chatProvider.updateLocalLastMessage(
      chat.id,
      '📷 Photo',
      lastMessageType: '3',
      isFromMe: true,
    );

    final response = await _chatService.sendImageMessage(
      chat.id,
      compressedPath,
      accountId: _getResolvedAccountId(chatProvider),
      channelId: _isTelegramChat ? '2' : chat.chId,
      contactId:
          (chat.isGroup ||
              (_isTelegramChat &&
                  (chat.groupId.startsWith('-') ||
                      chat.ctRealId.startsWith('-'))))
          ? null
          : chat.contactId,
      link: chat.link,
      groupId: chat.groupId.isNotEmpty && chat.groupId != '0'
          ? chat.groupId
          : (_isTelegramChat && chat.ctRealId.startsWith('-')
                ? chat.ctRealId
                : null),
      replyId: replyPayload?.replyId,
      replyMsg: replyPayload?.replyMsg,
      replyFrom: replyPayload?.replyFrom,
      replyType: replyPayload?.replyType,
      replyFiles: replyPayload?.replyFiles,
    );

    if (mounted) {
      final messageIndex = _messages.indexWhere((m) => m.id == tempPickedImgId);
      if (messageIndex != -1) {
        if (!response.isError) {
          _autoAssignAgentIfUnassigned();
          setState(() {
            _messages[messageIndex] = _messages[messageIndex].copyWith(
              status: MessageStatus.delivered,
              imageUrl: response.data,
              ack: 2,
            );
          });
        } else {
          setState(() {
            _messages[messageIndex] = _messages[messageIndex].copyWith(ack: 4);
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to send image: ${response.error}'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
      }
    }
  }

  // ─────────────────────────────────────────────
  //  PICK & SEND DOCUMENT
  // ─────────────────────────────────────────────

  // FITUR: Get Resolved AccountId
  // FUNGSI: Mengambil AccountId yang benar untuk Telegram/WhatsApp karena chat.accountId bisa saja kosong atau menunjuk ke bot lama yang tidak aktif.
  String _getResolvedAccountId(ChatProvider chatProvider) {
    String resolvedAccountId = chat.accountId;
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

    final accounts = chatProvider.cachedAccounts;
    bool isAccountActive(String id) {
      if (accounts == null || accounts.isEmpty) return true;
      final acc = accounts.where((a) => a['Id']?.toString() == id).firstOrNull;
      if (acc == null) return false;
      final status = acc['Status']?.toString();
      final condition = acc['Condition']?.toString();
      final note = (acc['NoteCondition'] ?? acc['note_condition'] ?? '')
          .toString()
          .toLowerCase();
      return (status == '1' || status == 'true') &&
          (condition == '1' || condition == 'true' || note.contains('connect'));
    }

    if ((resolvedAccountId.isEmpty ||
            resolvedAccountId == '0' ||
            resolvedAccountId == 'null' ||
            !isAccountActive(resolvedAccountId)) &&
        accounts != null &&
        accounts.isNotEmpty) {
      try {
        final activeAcc = accounts.where((acc) {
          final status = acc['Status']?.toString();
          final condition = acc['Condition']?.toString();
          final note = (acc['NoteCondition']?.toString() ?? '').toLowerCase();
          final isConnected =
              (status == '1' || status == 'true') &&
              (condition == '1' ||
                  condition == 'true' ||
                  note.contains('connect'));
          if (!isConnected) return false;

          final ch = acc['Channel']?.toString() ?? '';
          final code = (acc['Code']?.toString() ?? '').toLowerCase();
          final accName = (acc['Name']?.toString() ?? '').toLowerCase();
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
        }
      } catch (e) {}
    }
    return resolvedAccountId;
  }

  // =====================================================================
  // [KATA KUNCI: Dokumen | File Picker | Kirim Dokumen | PDF | Lampiran File]
  // [FITUR: Pilih Dokumen & Kirim File]
  // [RENTANG: Baris ~3225 - 3350]
  // [FUNGSI: Menggunakan FilePicker untuk memilih dokumen dari memori perangkat
  //          (PDF, Word, Excel, ZIP, dsb.), menampilkan pratinjau dokumen,
  //          dan mengirimkannya sebagai lampiran file obrolan.]
  // =====================================================================
  Future<void> _pickAndSendDocument() async {
    setState(() => _showAttachmentPanel = false);

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
      );

      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      if (file.path == null) return;

      final fileData = File(file.path!);
      final fileSize = await fileData.length();
      // Batasi 10 MB
      if (fileSize > 10 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Ukuran dokumen terlalu besar! Mohon pilih file di bawah 10 MB.',
              ),
              backgroundColor: Colors.redAccent,
              duration: Duration(seconds: 4),
            ),
          );
        }
        return;
      }

      // Show preview before sending
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      _focusNode.unfocus();
      final confirmed = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => FilePreviewScreen(
            filePath: file.path!,
            fileName: file.name,
            fileType: FilePreviewType.document,
          ),
        ),
      );
      FocusManager.instance.primaryFocus?.unfocus();
      _focusNode.unfocus();
      if (confirmed != true) return;

      final now = DateTime.now();
      final timeString = _formatFullTime(now);
      final targetReplyMsg = _repliedMessage;
      final replyPayload = _buildReplyPayload(targetReplyMsg);

      final newMessage = Message(
        content: '📄 ${file.name}',
        isMe: true,
        time: timeString,
        rawTime: now.toUtc().toIso8601String(),
        status: MessageStatus.sent,
        messageType: MessageType.document,
        documentName: file.name,
        documentUrl: file.path,
        ack: 1,
        repliedMessage: targetReplyMsg,
        replyId: replyPayload?.replyId ?? targetReplyMsg?.id,
      );

      final chatProvider = Provider.of<ChatProvider>(context, listen: false);

      setState(() {
        _messages.add(newMessage);
        _repliedMessage = null;
      });

      _scrollToBottom();
      chatProvider.updateLocalLastMessage(
        chat.id,
        '📄 ${file.name}',
        isFromMe: true,
      );

      final messageIndex = _messages.indexOf(newMessage);

      final response = await _chatService.sendImageMessage(
        chat.id,
        file.path!,
        accountId: _getResolvedAccountId(chatProvider),
        channelId: _isTelegramChat ? '2' : chat.chId,
        contactId:
            (chat.isGroup ||
                (_isTelegramChat &&
                    (chat.groupId.startsWith('-') ||
                        chat.ctRealId.startsWith('-'))))
            ? null
            : chat.contactId,
        link: chat.link,
        groupId: chat.groupId.isNotEmpty && chat.groupId != '0'
            ? chat.groupId
            : (_isTelegramChat && chat.ctRealId.startsWith('-')
                  ? chat.ctRealId
                  : null),
        forceDocument: true,
        replyId: replyPayload?.replyId,
        replyMsg: replyPayload?.replyMsg,
        replyFrom: replyPayload?.replyFrom,
        replyType: replyPayload?.replyType,
        replyFiles: replyPayload?.replyFiles,
      );

      if (!response.isError) {
        _autoAssignAgentIfUnassigned();
        final updatedMsg = newMessage.copyWith(
          status: MessageStatus.delivered,
          documentUrl: response.data,
          ack: 2,
        );
        _localSentCache.putIfAbsent(_localSentKey, () => []);
        _localSentCache[_localSentKey]!.add(
          _CachedSentMessage(updatedMsg, DateTime.now()),
        );
        _savePersistentMessages();

        if (mounted && messageIndex < _messages.length) {
          setState(() {
            _messages[messageIndex] = updatedMsg;
          });
        }
      } else if (mounted && messageIndex < _messages.length) {
        setState(() {
          _messages[messageIndex] = _messages[messageIndex].copyWith(ack: 4);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal kirim dokumen: ${response.error}'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } catch (e) {
      debugPrint('Error picking document: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Error: ${e.toString().length > 60 ? '${e.toString().substring(0, 60)}...' : e}',
            ),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  // =====================================================================
  // [KATA KUNCI: Lokasi | Share Location | Bagikan Lokasi | Google Maps | GPS]
  // [FITUR: Bagikan Titik Lokasi / Maps]
  // [RENTANG: Baris ~3360 - 3450]
  // [FUNGSI: Membuka layar LocationPickerPage (peta) untuk memilih titik koordinat
  //          GPS, lalu mengirimkan tautan Google Maps beserta preview ke ruang chat.]
  // =====================================================================
  bool _isSendingLocation = false;
  Future<void> _shareLocation() async {
    if (_isSendingLocation) return;
    _isSendingLocation = true;
    try {
      setState(() => _showAttachmentPanel = false);

      // Navigate to map picker
      final LatLng? pickedLocation = await Navigator.push<LatLng>(
        context,
        MaterialPageRoute(builder: (context) => const LocationPickerPage()),
      );

      if (pickedLocation == null || !mounted) return;

      final lat = pickedLocation.latitude;
      final lng = pickedLocation.longitude;
      final mapsUrl =
          'https://www.google.com/maps/search/?api=1&query=$lat,$lng';
      final locationText = '📍 Lokasi saya\n$mapsUrl';

      final now = DateTime.now();
      final timeString = _formatFullTime(now);

      final tempId = 'temp_loc_${DateTime.now().millisecondsSinceEpoch}';
      final newMessage = Message(
        id: tempId,
        content: locationText,
        isMe: true,
        time: timeString,
        rawTime: now.toUtc().toIso8601String(),
        status: MessageStatus.sent,
        ack: 1,
      );

      setState(() {
        _messages.add(newMessage);
      });

      _scrollToBottom();

      final isTelegram =
          chat.chId == '2' ||
          chat.channelType.toLowerCase().contains('telegram') ||
          chat.channelName.toLowerCase().contains('telegram');
      final chatProvider = Provider.of<ChatProvider>(context, listen: false);

      bool isSuccess = false;
      String? errorMsg;

      // 1. Kirim lokasi secara paralel via SignalR & REST API
      try {
        final isGroupChat = chat.isGroupChat;

        final resolvedGroupId = isGroupChat &&
                chat.groupId.isNotEmpty &&
                chat.groupId != '0' &&
                chat.groupId.toLowerCase() != 'null'
            ? chat.groupId
            : null;
        if (isGroupChat && resolvedGroupId == null) {
          throw Exception('Data identitas grup belum lengkap atau tidak valid');
        }
        final resolvedExtId = isGroupChat
            ? null
            : (chat.extId.isNotEmpty
                  ? chat.extId
                  : (chat.ctRealId.isNotEmpty && !chat.ctRealId.startsWith('-')
                        ? chat.ctRealId
                        : (chat.sender
                                      .replaceAll(RegExp(r'[^0-9]'), '')
                                      .length >=
                                  9
                              ? chat.sender
                              : null)));

        final restResp = await _chatService.sendMessage(
          MessageRequest(
            receiver: chat.id.isNotEmpty && chat.id != '0'
                ? chat.id
                : (isGroupChat ? (resolvedGroupId ?? '') : chat.contactId),
            content: locationText,
            accountId: _getResolvedAccountId(chatProvider),
            contactId: isGroupChat
                ? null
                : (chat.contactId.isNotEmpty ? chat.contactId : chat.link),
            extId: resolvedExtId,
            channelId: chat.chId,
            groupId: resolvedGroupId,
          ),
        );

        if (!restResp.isError) {
          isSuccess = true;
          errorMsg = null;
          debugPrint('ChatDetail: ✅ Lokasi berhasil terkirim via REST API!');
          chatProvider.recordRecentSentMessage(chat.id, locationText);
        } else {
          debugPrint(
            'ChatDetail: ⚠️ REST kirim lokasi gagal (${restResp.error}), mencoba fallback SignalR...',
          );
          final signalRError = await chatProvider.sendMessageViaSignalR(
            chat: chat,
            type: "1",
            msg: locationText,
          );
          if (signalRError == null) {
            isSuccess = true;
            errorMsg = null;
            chatProvider.recordRecentSentMessage(chat.id, locationText);
          } else {
            errorMsg = restResp.error ?? signalRError;
          }
        }
      } catch (e) {
        debugPrint('ChatDetail: ⚠️ Exception lokasi: $e. Fallback SignalR...');
        try {
          final sendError = await chatProvider.sendMessageViaSignalR(
            chat: chat,
            type: "1",
            msg: locationText,
          );
          if (sendError == null) {
            isSuccess = true;
            errorMsg = null;
            chatProvider.recordRecentSentMessage(chat.id, locationText);
          } else {
            errorMsg = sendError;
          }
        } catch (e2) {
          errorMsg = e2.toString();
        }
      }

      if (isSuccess) {
        _autoAssignAgentIfUnassigned();
        final updatedMsg = newMessage.copyWith(
          status: MessageStatus.delivered,
          ack: 2,
        );
        _localSentCache.putIfAbsent(_localSentKey, () => []);
        _localSentCache[_localSentKey]!.add(
          _CachedSentMessage(updatedMsg, DateTime.now()),
        );
        _savePersistentMessages();

        if (mounted) {
          setState(() {
            // Cek apakah SignalR sudah meng-injeksi pesan lokasi resmi dari server ke _messages
            final alreadyHasServerMsg = _messages.any(
              (m) =>
                  m.isMe &&
                  m.id.isNotEmpty &&
                  !m.id.startsWith('temp_') &&
                  Message.isLocationMatch(m.content, locationText),
            );

            if (alreadyHasServerMsg) {
              // Jika server echo sudah diterima dan ada di list, hapus pesan placeholder temp
              // agar mutlak hanya ada 1 pesan lokasi di chat!
              _messages.removeWhere((m) => m.id == tempId);
            } else {
              final idx = _messages.indexWhere((m) => m.id == tempId);
              if (idx != -1) {
                _messages[idx] = updatedMsg;
              }
            }
          });
          Provider.of<ChatProvider>(
            context,
            listen: false,
          ).updateLocalLastMessage(chat.id, locationText, isFromMe: true);
        }
      } else if (mounted) {
        setState(() {
          final idx = _messages.indexWhere((m) => m.id == tempId);
          if (idx != -1) {
            _messages[idx] = _messages[idx].copyWith(ack: 4);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal kirim lokasi: ${errorMsg ?? 'Unknown error'}'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      _isSendingLocation = false;
    }
  }

  // =====================================================================
  // [KATA KUNCI: Foto | Galeri | Kirim Gambar | Image Picker | Lampiran Foto]
  // [FITUR: Pilih Foto dari Galeri & Kirim]
  // [RENTANG: Baris ~3460 - 3550]
  // [FUNGSI: Membuka galeri foto perangkat, menampilkan pratinjau FilePreviewScreen,
  //          mengunggah foto ke server, dan mengirimkannya sebagai pesan gambar.]
  // =====================================================================
  Future<void> _pickAndSendImage() async {
    setState(() => _showAttachmentPanel = false);
    final picker = ImagePicker();
    final XFile? pickedFile = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1920,
      maxHeight: 1920,
      imageQuality: 85,
    );

    if (pickedFile == null) return;

    final compressedFile = await ImageCompressHelper.compressToWebP(
      File(pickedFile.path),
    );
    final compressedPath = compressedFile.path;
    final compressedName = compressedPath.split(Platform.pathSeparator).last;

    // Show preview before sending
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _focusNode.unfocus();
    final previewResult = await Navigator.push<FilePreviewResult>(
      context,
      MaterialPageRoute(
        builder: (_) => FilePreviewScreen(
          filePath: compressedPath,
          fileName: compressedName,
          fileType: FilePreviewType.photo,
          enableCaption: true,
        ),
      ),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    _focusNode.unfocus();
    if (previewResult == null || !previewResult.confirmed) return;

    final caption = previewResult.caption.trim();
    final displayContent = caption.isNotEmpty ? caption : '📷 Photo';

    final now = DateTime.now();
    final timeString = _formatFullTime(now);
    final targetReplyMsg = _repliedMessage;
    final replyPayload = _buildReplyPayload(targetReplyMsg);

    final newMessage = Message(
      content: displayContent,
      isMe: true,
      time: timeString,
      rawTime: now.toUtc().toIso8601String(),
      status: MessageStatus.sent,
      ack: 1,
      messageType: MessageType.image,
      imagePath: compressedPath,
      repliedMessage: targetReplyMsg,
      replyId: replyPayload?.replyId ?? targetReplyMsg?.id,
    );

    setState(() {
      _messages.add(newMessage);
      _repliedMessage = null;
    });

    _scrollToBottom();

    final messageIndex = _messages.indexOf(newMessage);

    final response = await _chatService.sendImageMessage(
      chat.id,
      compressedPath,
      accountId: _getResolvedAccountId(
        Provider.of<ChatProvider>(context, listen: false),
      ),
      channelId: _isTelegramChat ? '2' : chat.chId,
      contactId:
          (chat.isGroup ||
              (_isTelegramChat &&
                  (chat.groupId.startsWith('-') ||
                      chat.ctRealId.startsWith('-'))))
          ? null
          : chat.contactId,
      link: chat.link,
      groupId: chat.groupId.isNotEmpty && chat.groupId != '0'
          ? chat.groupId
          : (_isTelegramChat && chat.ctRealId.startsWith('-')
                ? chat.ctRealId
                : null),
      caption: caption.isNotEmpty ? caption : null,
      replyId: replyPayload?.replyId,
      replyMsg: replyPayload?.replyMsg,
      replyFrom: replyPayload?.replyFrom,
      replyType: replyPayload?.replyType,
      replyFiles: replyPayload?.replyFiles,
    );

    if (!response.isError) {
      _autoAssignAgentIfUnassigned();
      final updatedMsg = newMessage.copyWith(
        status: MessageStatus.delivered,
        ack: 3,
        imageUrl: response.data,
      );
      _localSentCache.putIfAbsent(_localSentKey, () => []);
      _localSentCache[_localSentKey]!.add(
        _CachedSentMessage(updatedMsg, DateTime.now()),
      );
      _savePersistentMessages();

      if (mounted && messageIndex < _messages.length) {
        setState(() {
          _messages[messageIndex] = updatedMsg;
        });
        Provider.of<ChatProvider>(
          context,
          listen: false,
        ).updateLocalLastMessage(chat.id, displayContent, isFromMe: true);

        Timer(const Duration(seconds: 2), () {
          if (mounted && messageIndex < _messages.length) {
            setState(() {
              _messages[messageIndex] = _messages[messageIndex].copyWith(
                status: MessageStatus.read,
                ack: 5,
              );
            });
          }
        });
      }
    } else if (mounted && messageIndex < _messages.length) {
      setState(() {
        _messages[messageIndex] = newMessage.copyWith(ack: 4);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to send image: ${response.error}'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  // ─────────────────────────────────────────────
  //  VOICE RECORDING
  // ─────────────────────────────────────────────

  // FITUR: Mulai Perekaman Suara (Voice Note)
  // FUNGSI: Mengecek izin mikrofon dan memulai proses perekaman audio langsung menggunakan library flutter_record.
  Future<void> _startRecording() async {
    try {
      if (await _audioRecorder.hasPermission()) {
        final dir = await getTemporaryDirectory();
        // Always use AAC-LC encoder and .mp3 extension for WhatsApp compatibility.
        // WhatsApp recipients should see 'voice note.mp3' with an MP3 badge,
        // not .opus or .m4a or a generic BIN document.
        const encoder = AudioEncoder.aacLc;
        const ext = 'mp3';
        final path =
            '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.$ext';

        debugPrint(
          'Recording: Starting recording to $path with encoder $encoder',
        );

        await _audioRecorder.start(
          const RecordConfig(
            encoder: encoder,
            bitRate: 128000,
            sampleRate: 44100,
          ),
          path: path,
        );

        debugPrint('Recording: Started successfully');

        setState(() {
          _isRecording = true;
          _recordingSeconds = 0;
        });

        _recordingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
          if (mounted && !_isRecordingPaused) {
            setState(() => _recordingSeconds++);
          }
        });
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Izin mikrofon diperlukan untuk merekam suara'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('Error starting recording: $e');
    }
  }

  // FITUR: Kontrol Perekaman Suara
  // FUNGSI: Memberhentikan sementara proses perekaman audio tanpa menyimpannya.
  Future<void> _pauseRecording() async {
    try {
      await _audioRecorder.pause();
      setState(() => _isRecordingPaused = true);
    } catch (e) {
      debugPrint('Error pausing recording: $e');
    }
  }

  Future<void> _resumeRecording() async {
    try {
      await _audioRecorder.resume();
      setState(() => _isRecordingPaused = false);
    } catch (e) {
      debugPrint('Error resuming recording: $e');
    }
  }

  Future<String?> _finalizeRecording() async {
    try {
      _recordingTimer?.cancel();
      final path = await _audioRecorder.stop();
      if (path != null) {
        setState(() {
          _isRecording = false;
          _isRecordingPaused = false;
          _recordedVoicePath = path;
          _recordedVoiceDuration = _recordingSeconds;
        });
      }
      return path;
    } catch (e) {
      debugPrint('Error finalizing recording: $e');
      setState(() {
        _isRecording = false;
        _isRecordingPaused = false;
      });
      return null;
    }
  }

  // FITUR: Kirim Voice Note (Audio API)
  // FUNGSI: Mengunggah file audio yang telah direkam ke server dan menambahkannya ke daftar pesan sebagai lampiran suara.
  Future<void> _sendVoiceNote(String path, int duration) async {
    try {
      final now = DateTime.now();
      final timeString = _formatFullTime(now);
      final targetReplyMsg = _repliedMessage;
      final replyPayload = _buildReplyPayload(targetReplyMsg);

      // Add voice message to chat immediately (with 'sent' status = uploading)
      final voiceMessage = Message(
        id: 'temp_voice_${DateTime.now().millisecondsSinceEpoch}',
        content: '',
        isMe: true,
        time: timeString,
        rawTime: now.toUtc().toIso8601String(),
        status: MessageStatus.sent,
        messageType: MessageType.voice,
        audioPath: path,
        audioDuration: duration,
        documentName: 'voice note.mp3',
        repliedMessage: targetReplyMsg,
        replyId: replyPayload?.replyId ?? targetReplyMsg?.id,
      );
      final chatProvider = Provider.of<ChatProvider>(context, listen: false);

      setState(() {
        _messages.add(voiceMessage);
        _repliedMessage = null;
      });
      _scrollToBottom();

      // FIX: Langsung beritahu daftar chat bahwa kita mengirim Voice Note sebelum proses upload dimulai
      // Sehingga kalau user langsung pencet tombol Back (keluar dari ruang obrolan), tulisan 'Voice Note' tetap muncul!
      chatProvider.updateLocalLastMessage(
        chat.id,
        '🎤 Pesan Suara',
        lastMessageType: '2',
        isFromMe: true,
      );

      final response = await _chatService.sendImageMessage(
        chat.id,
        path,
        customFileName: 'voice note.mp3',
        accountId: _getResolvedAccountId(chatProvider),
        channelId: _isTelegramChat ? '2' : chat.chId,
        contactId:
            (chat.isGroup ||
                (_isTelegramChat &&
                    (chat.groupId.startsWith('-') ||
                        chat.ctRealId.startsWith('-'))))
            ? null
            : chat.contactId,
        link: chat.link,
        groupId: chat.groupId.isNotEmpty && chat.groupId != '0'
            ? chat.groupId
            : (_isTelegramChat && chat.ctRealId.startsWith('-')
                  ? chat.ctRealId
                  : null),
        replyId: replyPayload?.replyId,
        replyMsg: replyPayload?.replyMsg,
        replyFrom: replyPayload?.replyFrom,
        replyType: replyPayload?.replyType,
        replyFiles: replyPayload?.replyFiles,
      );

      if (!response.isError) {
        _autoAssignAgentIfUnassigned();
        // Pertahankan file lokal asli yang ada di storage perangkat jika ada,
        // sehingga pemutaran audio instan tanpa perlu unduh ulang dari server (menghindari error 404/401)
        final localFileExists = path.isNotEmpty && File(path).existsSync();
        final updatedMsg = voiceMessage.copyWith(
          status: MessageStatus.delivered,
          audioPath: localFileExists ? path : response.data,
        );
        _localSentCache.putIfAbsent(_localSentKey, () => []);
        _localSentCache[_localSentKey]!.add(
          _CachedSentMessage(updatedMsg, DateTime.now()),
        );
        _savePersistentMessages();

        if (mounted) {
          final messageIndex = _messages.indexWhere(
            (m) => m.id == voiceMessage.id,
          );
          if (messageIndex != -1) {
            setState(() {
              _messages[messageIndex] = updatedMsg;
            });

            Timer(const Duration(seconds: 2), () {
              if (!mounted) return;
              final readIdx = _messages.indexWhere(
                (m) => m.id == voiceMessage.id,
              );
              if (readIdx != -1) {
                setState(() {
                  _messages[readIdx] = _messages[readIdx].copyWith(
                    status: MessageStatus.read,
                  );
                });
              }
            });
          }
        }
      } else if (mounted) {
        debugPrint(
          '❌ Voice Note GAGAL: isError=${response.isError}, error=${response.error}, statusCode=${response.statusCode}',
        );
        debugPrint(
          '❌ chat.chId=${chat.chId}, chat.channelType=${chat.channelType}, chat.channelName=${chat.channelName}',
        );
        debugPrint(
          '❌ chat.link=${chat.link}, chat.contactId=${chat.contactId}, chat.accountId=${chat.accountId}',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal kirim voice: ${response.error}'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } catch (e) {
      debugPrint('Error sending voice note: $e');
    }
  }

  Future<void> _stopRecording() async {
    final path = await _finalizeRecording();
    if (path != null) {
      await _sendVoiceNote(path, _recordedVoiceDuration ?? 0);
    }
  }

  Future<void> _cancelRecording() async {
    try {
      _recordingTimer?.cancel();
      final path = await _audioRecorder.stop();
      if (path != null) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
      if (mounted)
        setState(() {
          _isRecording = false;
          _isRecordingPaused = false;
        });
    } catch (e) {
      debugPrint('Error cancelling recording: $e');
      if (mounted)
        setState(() {
          _isRecording = false;
          _isRecordingPaused = false;
        });
    }
  }

  // =====================================================================
  // [KATA KUNCI: Voice Note | Rekam Suara | Pesan Suara | Audio Recorder | Mic]
  // [FITUR: Rekam & Kirim Pesan Suara (Voice Note)]
  // [RENTANG: Baris ~3790 - 3860]
  // [FUNGSI: Membuka VoiceRecordingBottomSheet untuk merekam suara secara real-time,
  //          visualisasi waveform, pause/resume, playback, dan mengirimkan file audio ke obrolan.]
  // =====================================================================
  void _showVoiceBottomSheet() async {
    // Start recording first
    await _startRecording();

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      builder: (context) => VoiceRecordingBottomSheet(
        initialSeconds: _recordingSeconds,
        isRecording: _isRecording,
        isPaused: _isRecordingPaused,
        onPause: _pauseRecording,
        onResume: _resumeRecording,
        onStop: _finalizeRecording,
        onDelete: _cancelRecording,
        onReRecord: _startRecording,
        onSend: _sendVoiceNote,
        audioPlayer: _audioPlayer,
      ),
    );
  }

  // FITUR: Memutar Audio (Voice Note Player)
  // FUNGSI: Mengontrol pemutaran pesan suara (memutar, jeda, atau berpindah dari satu pesan suara ke pesan suara lainnya).
  Future<void> _togglePlayback(String path) async {
    try {
      final isUrl = path.startsWith('http');

      if (!isUrl) {
        final file = File(path);
        if (!await file.exists()) {
          debugPrint('Playback: FILE NOT FOUND: $path');
          return;
        }
      }

      if (_isPlaying && _currentlyPlayingPath == path) {
        await _audioPlayer.pause();
        setState(() => _isPlaying = false);
      } else {
        await _audioPlayer.stop();
        setState(() {
          _playbackPosition = Duration.zero;
          _playbackDuration = Duration.zero;
        });

        if (isUrl) {
          await _audioPlayer.play(UrlSource(path));
        } else {
          await _audioPlayer.play(DeviceFileSource(path));
        }

        setState(() {
          _isPlaying = true;
          _currentlyPlayingPath = path;
        });
      }
    } catch (e) {
      debugPrint('Error toggling playback: $e');
    }
  }

  String _formatDuration(int totalSeconds) {
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  // FITUR: Emoji Keyboard Custom
  // FUNGSI: Menampilkan atau menyembunyikan panel emoji bawaan flutter, mengambil alih fokus dari keyboard sistem.
  void _toggleEmojiPicker() {
    if (_showEmojiPicker) {
      setState(() => _showEmojiPicker = false);
      _focusNode.requestFocus();
    } else {
      _focusNode.unfocus();
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) setState(() => _showEmojiPicker = true);
      });
    }
  }

  void _onEmojiSelected(Category? category, Emoji emoji) {
    final text = _messageController.text;
    final selection = _messageController.selection;
    final cursorPos = selection.baseOffset >= 0
        ? selection.baseOffset
        : text.length;
    final newText =
        text.substring(0, cursorPos) + emoji.emoji + text.substring(cursorPos);
    final newCursorPos = cursorPos + emoji.emoji.length;
    _messageController.text = newText;
    _messageController.selection = TextSelection.collapsed(
      offset: newCursorPos,
    );
  }

  // ─────────────────────────────────────────────
  //  BUILD
  // ─────────────────────────────────────────────

  // FITUR: Merender Antarmuka Halaman Obrolan Utama
  // FUNGSI: Titik masuk utama untuk membangun UI Scaffold, AppBar (normal atau seleksi), Daftar Pesan, dan Area Input (termasuk banner jika diblokir/diarsipkan).
  @override
  Widget build(BuildContext context) {
    // OPTIMASI: Gunakan context.select hanya untuk status isBlocked agar perubahan pesan
    // atau chat lain di ChatProvider TIDAK memicu rebuild menyeluruh di halaman ini (menghilangkan lag)
    final bool isChatBlocked = context.select<ChatProvider, bool>((p) {
      try {
        return p.allChats.firstWhere((c) => c.id == chat.id).isBlocked;
      } catch (_) {
        return chat.isBlocked;
      }
    });

    final bool isChatArchived = context.select<ChatProvider, bool>((p) {
      return p.isRoomArchived(chat.id);
    });

    // FIX: Sinkronkan seluruh data kontak (nama, avatar, tags, funnel, deal, campaign,
    // agent, needReply) dari ChatProvider agar perubahan dari Edit Contact/Contact Info
    // maupun server/SignalR langsung ter-refleks di header & AppBar tanpa keluar-masuk halaman.
    final ChatModel? currentChat = context.select<ChatProvider, ChatModel?>((
      p,
    ) {
      try {
        return p.allChats.firstWhere((c) => c.id == chat.id);
      } catch (_) {
        return null;
      }
    });

    if (currentChat != null) {
      chat = chat.copyWith(
        sender: currentChat.sender,
        avatarUrl: currentChat.avatarUrl,
        tags: currentChat.tags,
        funnel: currentChat.funnel,
        deal: currentChat.deal,
        campaign: currentChat.campaign,
        agentName: currentChat.agentName,
        isBlocked: isChatBlocked,
        isArchived: isChatArchived || chat.isArchived,
        needReply: currentChat.needReply,
      );
    } else {
      chat = chat.copyWith(
        isBlocked: isChatBlocked,
        isArchived: isChatArchived || chat.isArchived,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return PopScope(
      canPop: !_isSelectionMode && _editingMessage == null,
      onPopInvoked: (didPop) {
        if (!didPop) {
          if (_isSelectionMode) {
            setState(() {
              _isSelectionMode = false;
              _selectedMessageKeys.clear();
            });
            return;
          }
          if (_editingMessage != null) {
            _cancelEditingMessage();
            return;
          }
        }
      },
      child: GestureDetector(
        onTap: () {
          FocusScope.of(context).unfocus();
          if (_showEmojiPicker ||
              _showAttachmentPanel ||
              _isShowingQuickReply) {
            setState(() {
              _showEmojiPicker = false;
              _showAttachmentPanel = false;
              _isShowingQuickReply = false;
            });
          }
        },
        behavior: HitTestBehavior.translucent,
        child: Scaffold(
          appBar: _isSelectionMode
              ? _buildSelectionAppBar(isDark)
              : _buildAppBar(isDark),
          body: Consumer<ChatSettingsProvider>(
            builder: (context, settings, _) {
              return Container(
                decoration: BoxDecoration(
                  color: settings.backgroundImagePath == null
                      ? (settings.backgroundColor ??
                            (isDark
                                ? const Color(0xFF0B141A)
                                : const Color(0xFFF0F2F5)))
                      : null,
                  image: settings.backgroundImagePath != null
                      ? DecorationImage(
                          image: FileImage(File(settings.backgroundImagePath!)),
                          fit: BoxFit.cover,
                          colorFilter: isDark
                              ? ColorFilter.mode(
                                  Colors.black.withOpacity(0.4),
                                  BlendMode.darken,
                                )
                              : null,
                        )
                      : null,
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          if (_showEmojiPicker ||
                              _showAttachmentPanel ||
                              _isShowingQuickReply) {
                            setState(() {
                              _showEmojiPicker = false;
                              _showAttachmentPanel = false;
                              _isShowingQuickReply = false;
                            });
                          }
                        },
                        behavior: HitTestBehavior.translucent,
                        child: Stack(
                          children: [
                            _buildMessageList(isDark),
                            // Tombol scroll-to-bottom dihilangkan
                            // if (_showScrollToBottomButton)
                            //   Positioned(
                            //     right: 16,
                            //     bottom: 12,
                            //     child: _buildScrollToBottomButton(isDark),
                            //   ),
                          ],
                        ),
                      ),
                    ),
                    SafeArea(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (chat.isArchived || isChatArchived)
                            _buildArchivedBanner(isDark)
                          else if (!widget.isReadOnly) ...[
                            if (chat.isBlocked ||
                                chat.status.toLowerCase() == 'resolved')
                              const SizedBox.shrink()
                            else ...[
                              // state `_isShowingQuickReply` akan aktif dan memunculkan *overlay list* berisi template yang sudah di-cache.
                              if (_isShowingQuickReply &&
                                  _quickReplyTemplates.isNotEmpty)
                                _buildQuickReplyList(isDark),
                              if (_repliedMessage != null)
                                _buildReplyPreview(isDark),
                              if (_editingMessage != null)
                                _buildEditPreview(isDark),
                              _buildInputBar(isDark),
                              if (_showAttachmentPanel)
                                _buildAttachmentPanel(isDark),
                              if (_showEmojiPicker) _buildEmojiPicker(isDark),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // =====================================================================
  // [KATA KUNCI: Scroll Ke Bawah | Scroll To Bottom | Unread Badge | Floating Button]
  // [FITUR: Tombol Mengambang Pintasan Scroll ke Pesan Terbaru]
  // [RENTANG: Baris ~4040 - 4110]
  // [FUNGSI: Tombol melayang di pojok kanan bawah yang muncul saat pengguna scroll
  //          ke riwayat pesan lama di atas. Menampilkan badge jumlah pesan baru
  //          yang masuk dan mengembalikan posisi scroll ke bawah dalam satu ketukan.]
  // =====================================================================
  Widget _buildScrollToBottomButton(bool isDark) {
    final unreadBadgeCount = _remainingUnreadBadgeCount;

    return AnimatedScale(
      scale: _showScrollToBottomButton ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutBack,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            setState(() {
              _allInitialUnreadSeen = true;
              _unreadIncomingCountWhileScrolled = 0;
              _firstUnreadMessageId = null;
              _firstUnreadDisplayIndex = null;
              _initialUnreadCount = 0;
              _initialUnreadOffset = 0.0;
              _passedUnreadMessageIds.clear();
              _unreadMessageKeys.clear();
            });
            _scrollToBottom();
          },
          borderRadius: BorderRadius.circular(25),
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(isDark ? 0.4 : 0.15),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
              border: Border.all(
                color: isDark
                    ? Colors.white.withOpacity(0.12)
                    : Colors.grey.shade300,
                width: 0.8,
              ),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Icon(
                  Icons.keyboard_double_arrow_down_rounded,
                  size: 24,
                  color: isDark ? Colors.white : AppTheme.textPrimary,
                ),
                if (unreadBadgeCount > 0)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryColor,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                          width: 1.5,
                        ),
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 18,
                        minHeight: 18,
                      ),
                      child: Center(
                        child: Text(
                          '$unreadBadgeCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildArchivedBanner(bool isDark) {
    return Container(
      width: double.infinity,
      color: isDark ? const Color(0xFF1F2C34) : Colors.blue.shade50,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.inventory_2_outlined,
              size: 20,
              color: isDark ? Colors.blue.shade300 : Colors.blue.shade700,
            ),
            const SizedBox(width: 8),
            Text(
              'This conversation has been archived.',
              style: TextStyle(
                color: isDark ? Colors.blue.shade300 : Colors.blue.shade700,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBlockedBanner(bool isDark) {
    return Container(
      width: double.infinity,
      color: Colors.red.withOpacity(0.1),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.block, size: 20, color: Colors.red.shade700),
            const SizedBox(width: 8),
            Text(
              'The contact is currently blocked.',
              style: TextStyle(
                color: Colors.red.shade700,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResolvedBanner(bool isDark) {
    // Warna hijau kebiruan (turquoise) persis seperti di dashboard web NoBox
    final Color resolvedColor = const Color(0xFF00C896);

    return Container(
      width: double.infinity,
      color: resolvedColor.withOpacity(0.1),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.check_circle, size: 20, color: resolvedColor),
            const SizedBox(width: 8),
            Text(
              'This conversation has been resolved.',
              style: TextStyle(
                color: resolvedColor,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  RESTORE ARCHIVED DIALOG
  // ─────────────────────────────────────────────

  // FITUR: Dialog Konfirmasi Buka Arsip
  // FUNGSI: Menampilkan popup konfirmasi untuk mengeluarkan obrolan ini dari folder arsip (unarchive).
  void _showRestoreArchivedDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Restore Conversation',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Are you sure you want to restore this conversation?',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15),
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Colors.grey.shade600,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(fontSize: 15)),
          ),
          const SizedBox(width: 12),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final chatProvider = Provider.of<ChatProvider>(
                context,
                listen: false,
              );
              await chatProvider.toggleArchive(chat.id);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text('Conversation restored successfully'),
                    backgroundColor: Colors.blue.shade700,
                  ),
                );
                Navigator.pop(context);
              }
            },
            child: const Text('Confirm', style: TextStyle(fontSize: 15)),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  ARCHIVE CONVERSATION (from popup menu)
  // ─────────────────────────────────────────────

  // FITUR: Memproses Arsipkan Obrolan
  // FUNGSI: Menampilkan popup konfirmasi dan mengeksekusi API untuk memasukkan obrolan saat ini ke dalam daftar arsip.
  void _handleArchiveConversation() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Archive Conversation',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Are you sure you want to archive this conversation?',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15),
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Colors.grey.shade600,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(fontSize: 15)),
          ),
          const SizedBox(width: 12),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            ),
            onPressed: () async {
              Navigator.pop(ctx);

              // Show loading overlay
              showDialog(
                context: context,
                barrierDismissible: false,
                builder: (_) => WillPopScope(
                  onWillPop: () async => false,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Theme.of(context).dialogBackgroundColor,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.15),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          CircularProgressIndicator(color: Colors.blue),
                          SizedBox(height: 16),
                          Text(
                            'Archiving conversation...',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );

              final chatProvider = Provider.of<ChatProvider>(
                context,
                listen: false,
              );
              await chatProvider.toggleArchive(chat.id);

              if (mounted) {
                Navigator.pop(context); // close loading overlay
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Row(
                      children: const [
                        Icon(Icons.check_circle, color: Colors.white, size: 20),
                        SizedBox(width: 8),
                        Text('Conversation archived successfully'),
                      ],
                    ),
                    backgroundColor: Colors.blue.shade700,
                    behavior: SnackBarBehavior.floating,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    duration: const Duration(seconds: 2),
                  ),
                );
                Navigator.pop(context); // go back to chat list
              }
            },
            child: const Text('Confirm', style: TextStyle(fontSize: 15)),
          ),
        ],
      ),
    );
  }

  // =====================================================================
  // [KATA KUNCI: Status AppBar | Blocked | Resolved | Header Kontak Diblokir]
  // [FITUR: Header Status Obrolan (AppBar)]
  // [RENTANG: Baris ~4410 - 4550]
  // [FUNGSI: Menampilkan bilah header khusus ketika kontak berstatus Blocked
  //          atau percakapan telah diselesaikan (Resolved). Menyediakan teks
  //          status peringatan, tombol info kontak, dan menu opsi lanjutan.]
  // =====================================================================
  // FITUR: Buka Info Kontak
  // FUNGSI: Navigasi ke ContactInfoPage lalu refresh state halaman ini saat kembali,
  //          agar perubahan nama/avatar/tags/funnel/dll langsung ter-render realtime.
  Future<void> _openContactInfo() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => ContactInfoPage(chat: chat)),
    );
    if (mounted) {
      final cp =
          _chatProvider ?? Provider.of<ChatProvider>(context, listen: false);
      final cachedAvatar = cp.getSavedAvatarUrl(chat);
      final savedName = cp.getSavedContactName(chat);

      chat = chat.copyWith(
        avatarUrl: (cachedAvatar != null && cachedAvatar.isNotEmpty)
            ? cachedAvatar
            : chat.avatarUrl,
        sender: (savedName != null && savedName.isNotEmpty)
            ? savedName
            : chat.sender,
      );
      setState(() {});
    }
  }

  PreferredSizeWidget _buildAppBar(bool isDark) {
    // ── STATUS APP BAR (Resolved / Blocked - Web Dashboard Style) ──
    final bool isResolved = chat.status.toLowerCase() == 'resolved';
    final bool isBlocked = chat.isBlocked;

    if (isResolved || isBlocked) {
      final Color statusColor = isBlocked
          ? const Color(0xFFE53935)
          : const Color(0xFF00C896);
      final String statusText = isBlocked
          ? 'This Contact has been blocked'
          : 'This conversation has been resolved.';

      final Color bgColor = isDark ? const Color(0xFF1F2C34) : Colors.white;
      final Color iconColor = isDark ? Colors.white70 : Colors.black87;

      return AppBar(
        automaticallyImplyLeading: MediaQuery.of(context).size.width <= 800,
        backgroundColor: bgColor,
        surfaceTintColor: bgColor,
        iconTheme: IconThemeData(color: iconColor),
        leadingWidth: 30,
        titleSpacing: 12,
        title: Text(
          statusText,
          style: TextStyle(
            color: statusColor,
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          // Sidebar (Contact Info)
          IconButton(
            icon: CustomPaint(
              size: const Size(26, 22),
              painter: _SidebarIconPainter(color: iconColor),
            ),
            onPressed: () => _openContactInfo(),
          ),
          // =====================================================================
          // [KATA KUNCI: Menu Titik Tiga | Opsi Chat | Add Agent | Mark Resolved | Archive]
          // [FITUR: Menu Opsi Lanjutan Obrolan (Popup Menu)]
          // [RENTANG: Baris ~4465 - 4550]
          // [FUNGSI: Menu drop-down titik tiga di AppBar untuk menugaskan agen (Add Human Agent),
          //          menyelesaikan chat (Mark as Resolved), mengarsipkan (Archive), atau membuka bantuan.]
          // =====================================================================
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: iconColor),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            onSelected: (value) {
              if (chat.isArchived &&
                  (value == 'add_agent' ||
                      value == 'mark_resolved' ||
                      value == 'archive_conversation')) {
                return; // Guard: Jangan izinkan jika percakapan sudah diarsip
              }
              if (value == 'add_agent') {
                _showAddAgentDialog();
              } else if (value == 'mark_resolved') {
                _showResolveConfirmation();
              } else if (value == 'archive_conversation') {
                _handleArchiveConversation();
              } else if (value == 'unarchive_conversation') {
                _showRestoreArchivedDialog();
              } else if (value == 'help') {
                _openHelpUrl();
              }
            },
            itemBuilder: (context) => [
              // HANYA MUNCUL JIKA CHAT TIDAK SEDANG DIARSIP
              if (!chat.isArchived)
                PopupMenuItem(
                  value: 'add_agent',
                  child: Row(
                    children: [
                      Icon(
                        Icons.person_add_alt,
                        size: 24,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      const SizedBox(width: 16),
                      const Text(
                        'Add Human Agent',
                        style: TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                ),
              // HANYA MUNCUL JIKA CHAT TIDAK SEDANG DIARSIP
              if (!chat.isArchived)
                PopupMenuItem(
                  value: 'mark_resolved',
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 24,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      const SizedBox(width: 16),
                      const Text(
                        'Mark as Resolved',
                        style: TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                ),
              if (!chat.isArchived)
                PopupMenuItem(
                  value: 'archive_conversation',
                  child: Row(
                    children: [
                      Icon(
                        Icons.archive_outlined,
                        size: 24,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      const SizedBox(width: 16),
                      const Text(
                        'Archived Conversation',
                        style: TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                )
              else
                PopupMenuItem(
                  value: 'unarchive_conversation',
                  child: Row(
                    children: [
                      Icon(
                        Icons.restore_outlined,
                        size: 24,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      const SizedBox(width: 16),
                      const Text(
                        'Restore Conversation',
                        style: TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                ),
              const PopupMenuItem(
                value: 'help',
                child: Row(
                  children: [
                    Icon(Icons.help_outline, size: 24, color: Colors.red),
                    const SizedBox(width: 16),
                    const Text(
                      'Help',
                      style: TextStyle(color: Colors.red, fontSize: 16),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      );
    }

    // =====================================================================
    // [KATA KUNCI: Archived AppBar | Chat Arsip | Restore Chat | Pulihkan Obrolan]
    // [FITUR: Header Percakapan Diarsipkan (AppBar)]
    // [RENTANG: Baris ~4560 - 4610]
    // [FUNGSI: Menampilkan bilah header saat obrolan berada di folder arsip.
    //          Menyediakan tombol pemulihan (restore) obrolan kembali ke daftar utama.]
    // =====================================================================
    if (chat.isArchived) {
      return AppBar(
        automaticallyImplyLeading: MediaQuery.of(context).size.width <= 800,
        backgroundColor: isDark ? AppTheme.darkSurface : Colors.blue,
        surfaceTintColor: isDark ? AppTheme.darkSurface : Colors.blue,
        iconTheme: const IconThemeData(color: Colors.white),
        leadingWidth: 30,
        titleSpacing: 12,
        title: const Text(
          'This conversation has been archived.',
          style: TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          // Sidebar (Contact Info)
          IconButton(
            icon: CustomPaint(
              size: const Size(26, 22),
              painter: _SidebarIconPainter(color: Colors.white),
            ),
            onPressed: () => _openContactInfo(),
          ),
          // Restore (Unarchive)
          IconButton(
            icon: const Icon(Icons.restore_outlined, color: Colors.white),
            tooltip: 'Restore Chat',
            onPressed: () => _showRestoreArchivedDialog(),
          ),
        ],
      );
    }

    // =====================================================================
    // [KATA KUNCI: Normal AppBar | Header Chat Utama | Profil Kontak | Channel Badge]
    // [FITUR: Header Obrolan Standar (AppBar)]
    // [RENTANG: Baris ~4610 - 4750]
    // [FUNGSI: Header utama ruang percakapan. Menampilkan avatar profil penerima,
    //          nama kontak, badge nomor/akun WhatsApp/Instagram, tombol profil
    //          kontak (sidebar), dan menu aksi titik tiga.]
    // =====================================================================
    return AppBar(
      automaticallyImplyLeading: MediaQuery.of(context).size.width <= 800,
      backgroundColor: isDark ? AppTheme.darkSurface : Colors.blue,
      surfaceTintColor: isDark ? AppTheme.darkSurface : Colors.blue,
      iconTheme: const IconThemeData(color: Colors.white),
      leadingWidth: 30,
      titleSpacing: 8,
      title: GestureDetector(
        onTap: () => _openContactInfo(),
        child: Row(
          children: [
            // Avatar
            Consumer<ChatProvider>(
              builder: (context, chatProvider, _) {
                final liveChat =
                    chatProvider.chats.cast<ChatModel?>().firstWhere(
                      (c) => c?.id == chat.id,
                      orElse: () => chatProvider.allMasterChats
                          .cast<ChatModel?>()
                          .firstWhere(
                            (c) => c?.id == chat.id,
                            orElse: () => null,
                          ),
                    ) ??
                    chat;
                final displayAvatar =
                    chatProvider.getSavedAvatarUrl(liveChat) ??
                    liveChat.avatarUrl;
                return GestureDetector(
                  onTap: () {
                    final formatted = AuthenticatedAvatar.formatAvatarUrl(
                      displayAvatar,
                    );
                    final displayName =
                        chatProvider.getSavedContactName(chat) ?? chat.sender;
                    if (formatted.isNotEmpty) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ImageViewerScreen(
                            imageUrl: formatted,
                            title: displayName,
                            isProfilePhoto: true,
                            chat: chat,
                          ),
                        ),
                      );
                    } else {
                      _openContactInfo();
                    }
                  },
                  child: Hero(
                    tag: 'avatar_${chat.id}',
                    child: AuthenticatedAvatar(
                      imageUrl: displayAvatar,
                      size: 40,
                      isGroup: chat.isGroupChat,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 10),
            // Name & subtitle
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Consumer<ChatProvider>(
                    builder: (context, chatProvider, _) {
                      final displayName =
                          chatProvider.getSavedContactName(chat) ?? chat.sender;
                      return Text(
                        displayName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                        overflow: TextOverflow.ellipsis,
                      );
                    },
                  ),
                  Consumer<ChatStatusProvider>(
                    builder: (context, statusProvider, _) {
                      // Show WhatsApp icon + account name (channelName)
                      if (chat.channelName.isNotEmpty &&
                          chat.channelName != 'Not Found') {
                        return Row(
                          children: [
                            ChannelIcon(
                              chId: chat.chId,
                              channelName:
                                  '${chat.channelType} ${chat.channelName}',
                              size: 13,
                              isWhite: true,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                chat.channelName,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.normal,
                                  color: Colors.white70,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        );
                      }

                      return const SizedBox.shrink();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        IconButton(
          icon: CustomPaint(
            size: const Size(26, 22),
            painter: _SidebarIconPainter(color: Colors.white),
          ),
          onPressed: () => _openContactInfo(),
        ),
        // FITUR: Menu Opsi Lanjutan (Titik Tiga Di Dalam Chat)
        // FUNGSI: Menampilkan dropdown menu di pojok kanan atas chat room untuk aksi tambahan pada tiket ini,
        // seperti menambahkan agen manusia, menandai selesai (Resolved), mengarsipkan chat, atau bantuan.
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, color: Colors.white),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          onSelected: (value) async {
            if (chat.isArchived &&
                (value == 'add_agent' ||
                    value == 'mark_resolved' ||
                    value == 'archive_conversation' ||
                    value == 'toggle_mute_bot' ||
                    value == 'toggle_block')) {
              return; // Guard: Jangan izinkan jika percakapan sudah diarsip
            }
            if (value == 'add_agent') {
              _showAddAgentDialog();
            } else if (value == 'mark_resolved') {
              _showResolveConfirmation();
            } else if (value == 'archive_conversation') {
              _handleArchiveConversation();
            } else if (value == 'unarchive_conversation') {
              _showRestoreArchivedDialog();
            } else if (value == 'toggle_pin') {
              final chatProvider = Provider.of<ChatProvider>(
                context,
                listen: false,
              );
              final nextPinned = !chat.isPinned;
              setState(() {
                chat = chat.copyWith(isPinned: nextPinned);
              });
              chatProvider.togglePin(chat.id);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    nextPinned
                        ? '${chat.sender} disematkan'
                        : 'Pin ${chat.sender} dilepas',
                  ),
                  duration: const Duration(seconds: 1),
                ),
              );
            } else if (value == 'toggle_mute_bot') {
              final chatProvider = Provider.of<ChatProvider>(
                context,
                listen: false,
              );
              final nextMuted = !chat.muteAiAgent;
              setState(() {
                chat = chat.copyWith(muteAiAgent: nextMuted);
              });
              final ok = await chatProvider.toggleMuteAi(chat.id, nextMuted);
              if (!mounted) return;
              if (!ok) {
                setState(() {
                  chat = chat.copyWith(muteAiAgent: !nextMuted);
                });
              }
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    ok
                        ? (nextMuted
                              ? 'Bot di-mute untuk ${chat.sender}'
                              : 'Bot diaktifkan untuk ${chat.sender}')
                        : 'Gagal mengubah status Mute Bot',
                  ),
                ),
              );
            } else if (value == 'toggle_block') {
              _confirmToggleBlockFromMenu();
            } else if (value == 'help') {
              _openHelpUrl();
            }
          },
          itemBuilder: (context) {
            final chatProvider = Provider.of<ChatProvider>(
              context,
              listen: false,
            );
            final isBlocked = chatProvider.resolveIsBlocked(
              chat.id,
              chat.isBlocked,
            );
            final isResolved = chat.status.toLowerCase() == 'resolved';
            return [
              // 1. Add Human Agent (NoBox AI)
              if (!chat.isArchived)
                PopupMenuItem(
                  value: 'add_agent',
                  child: Row(
                    children: [
                      Icon(
                        Icons.person_add_alt,
                        size: 24,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      const SizedBox(width: 16),
                      const Text(
                        'Add Human Agent',
                        style: TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                ),
              // 2. Mark as Resolved (NoBox AI)
              if (!chat.isArchived && !isResolved)
                PopupMenuItem(
                  value: 'mark_resolved',
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 24,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      const SizedBox(width: 16),
                      const Text(
                        'Mark as Resolved',
                        style: TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                ),
              // 3. Archived Conversation / Restore Conversation (NoBox AI)
              if (!chat.isArchived)
                PopupMenuItem(
                  value: 'archive_conversation',
                  child: Row(
                    children: [
                      Icon(
                        Icons.archive_outlined,
                        size: 24,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      const SizedBox(width: 16),
                      const Text(
                        'Archived Conversation',
                        style: TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                )
              else
                PopupMenuItem(
                  value: 'unarchive_conversation',
                  child: Row(
                    children: [
                      Icon(
                        Icons.restore_outlined,
                        size: 24,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      const SizedBox(width: 16),
                      const Text(
                        'Restore Conversation',
                        style: TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                ),
              // Fitur khusus NoBox Chat (Sematkan, Mute Bot, Blokir Kontak)
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'toggle_pin',
                child: Row(
                  children: [
                    Icon(
                      chat.isPinned
                          ? Icons.push_pin_outlined
                          : Icons.push_pin,
                      size: 24,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                    const SizedBox(width: 16),
                    Text(
                      chat.isPinned ? 'Lepas Pin' : 'Sematkan',
                      style: const TextStyle(fontSize: 16),
                    ),
                  ],
                ),
              ),
              if (!chat.isArchived)
                PopupMenuItem(
                  value: 'toggle_mute_bot',
                  child: Row(
                    children: [
                      Icon(
                        chat.muteAiAgent
                            ? Icons.smart_toy
                            : Icons.smart_toy_outlined,
                        size: 24,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      const SizedBox(width: 16),
                      Text(
                        chat.muteAiAgent ? 'Unmute Bot' : 'Mute Bot',
                        style: const TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                ),
              if (!chat.isArchived)
                PopupMenuItem(
                  value: 'toggle_block',
                  child: Row(
                    children: [
                      Icon(
                        Icons.block,
                        size: 24,
                        color: isBlocked ? Colors.green : Colors.red,
                      ),
                      const SizedBox(width: 16),
                      Text(
                        isBlocked ? 'Buka Blokir Kontak' : 'Blokir Kontak',
                        style: TextStyle(
                          fontSize: 16,
                          color: isBlocked ? Colors.green : Colors.red,
                        ),
                      ),
                    ],
                  ),
                ),
              const PopupMenuDivider(),
              // 4. Help (NoBox AI)
              const PopupMenuItem(
                value: 'help',
                child: Row(
                  children: [
                    Icon(Icons.help_outline, size: 24, color: Colors.red),
                    SizedBox(width: 16),
                    Text(
                      'Help',
                      style: TextStyle(color: Colors.red, fontSize: 16),
                    ),
                  ],
                ),
              ),
            ];
          },
        ),
      ],
    );
  }

  // =====================================================================
  // [KATA KUNCI: Selection AppBar | Mode Seleksi Pesan | Multi Select | Reply | Forward | Copy | Delete]
  // [FITUR: Header Mode Seleksi Pesan (Selection AppBar)]
  // [RENTANG: Baris ~4800 - 4950]
  // [FUNGSI: Menampilkan bilah aksi atas ketika pengguna memilih satu atau beberapa
  //          pesan. Menyediakan tombol Balas (Reply), Teruskan (Forward), Salin (Copy),
  //          dan Hapus Pesan (Delete).]
  // =====================================================================
  PreferredSizeWidget _buildSelectionAppBar(bool isDark) {
    return AppBar(
      backgroundColor: isDark
          ? AppTheme.darkSurface
          : const Color(
              0xFF1976D2,
            ), // Biru tua standar seperti di gambar referensi
      surfaceTintColor: Colors.transparent,
      iconTheme: const IconThemeData(color: Colors.white),
      leading: IconButton(
        icon: const Icon(Icons.close, color: Colors.white),
        onPressed: () {
          setState(() {
            _isSelectionMode = false;
            _selectedMessageKeys.clear();
          });
        },
      ),
      title: Text(
        '${_selectedMessageKeys.length} selected',
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 18,
        ),
      ),
      actions: [
        // Reply
        IconButton(
          icon: const Icon(Icons.reply, color: Colors.white),
          onPressed: () {
            if (_selectedMessageKeys.length == 1) {
              final targetKey = _selectedMessageKeys.first;
              final msg = _messages.firstWhere(
                (m) => _getMessageKey(m) == targetKey,
                orElse: () => _messages.first,
              );
              setState(() {
                _repliedMessage = msg;
                _isSelectionMode = false;
                _selectedMessageKeys.clear();
              });
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Pilih 1 pesan saja untuk reply')),
              );
            }
          },
        ),
        // Forward
        IconButton(
          icon: Transform.flip(
            flipX: true,
            child: const Icon(Icons.reply, color: Colors.white),
          ),
          onPressed: () {
            _showForwardSelectedDialog();
          },
        ),
        // Copy / Salin
        IconButton(
          icon: const Icon(Icons.copy, color: Colors.white),
          onPressed: () {
            final buffer = StringBuffer();
            final selectedMsgs = _messages
                .where((m) => _selectedMessageKeys.contains(_getMessageKey(m)))
                .toList();
            for (final msg in selectedMsgs) {
              buffer.writeln(msg.content);
            }
            Clipboard.setData(ClipboardData(text: buffer.toString().trim()));
            setState(() {
              _isSelectionMode = false;
              _selectedMessageKeys.clear();
            });
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(
              SnackBar(content: Text(context.trReadSafe('message_copied'))),
            );
          },
        ),

        // Edit (khusus 1 pesan sendiri bertipe teks)
        if (_selectedMessageKeys.length == 1) ...[
          Builder(
            builder: (context) {
              final targetKey = _selectedMessageKeys.first;
              final msg = _messages.firstWhere(
                (m) => _getMessageKey(m) == targetKey,
                orElse: () => _messages.first,
              );
              if (msg.isMe && msg.messageType == MessageType.text) {
                return IconButton(
                  icon: const Icon(Icons.edit, color: Colors.white),
                  tooltip: 'Edit Pesan',
                  onPressed: () {
                    _startEditingMessage(msg);
                  },
                );
              }
              return const SizedBox.shrink();
            },
          ),
        ],

        // =====================================================================
        // [KATA KUNCI: Hapus Pesan | Delete Message | Dialog Hapus]
        // [FITUR: Dialog & Eksekusi Hapus Pesan Terpilih]
        // [RENTANG: Baris ~4885 - 4950]
        // [FUNGSI: Membuka dialog konfirmasi untuk menghapus semua pesan yang
        //          sedang diseleksi, memperbarui cache lokal, dan memanggil API backend.]
        // =====================================================================
        IconButton(
          icon: const Icon(Icons.delete, color: Colors.white),
          onPressed: () {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Delete Message'),
                content: Text(
                  'Hapus ${_selectedMessageKeys.length} pesan yang dipilih untuk semua orang?',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Batal'),
                  ),
                  TextButton(
                    onPressed: () async {
                      Navigator.pop(ctx);

                      final selectedMsgs = _messages
                          .where(
                            (m) => _selectedMessageKeys.contains(
                              _getMessageKey(m),
                            ),
                          )
                          .toList();

                      // OPTIMISTIC UI UPDATE: Langsung sembunyikan pesan dari layar seketika tanpa loading!
                      final List<String> attemptingIds = [];
                      for (var m in selectedMsgs) {
                        if (m.id.isNotEmpty) attemptingIds.add(m.id);
                      }

                      setState(() {
                        _deletedMessageIds.addAll(attemptingIds);
                        _messages.removeWhere(
                          (m) =>
                              selectedMsgs.contains(m) ||
                              attemptingIds.contains(m.id),
                        );
                        if (_localSentCache[_localSentKey] != null) {
                          _localSentCache[_localSentKey]!.removeWhere(
                            (c) =>
                                selectedMsgs.contains(c.message) ||
                                attemptingIds.contains(c.message.id),
                          );
                        }
                        _isSelectionMode = false;
                        _selectedMessageKeys.clear();
                      });

                      // Sinkronkan data pesan yang dihapus ke ChatProvider SECARA INSTAN
                      final chatProv = Provider.of<ChatProvider>(
                        context,
                        listen: false,
                      );
                      for (var m in selectedMsgs) {
                        chatProv.recordDeletedMessage(
                          chat.id,
                          msgId: m.id,
                          content: m.content,
                          rawTime: m.rawTime,
                        );
                      }

                      _savePersistentMessages();

                      // Eksekusi penghapusan di latar belakang (Fire and Forget)
                      Future(() async {
                        bool hasError = false;
                        String errorMessage = '';

                        final futures = selectedMsgs.map((msg) async {
                          final msgId = msg.id;
                          if (msgId.isNotEmpty) {
                            try {
                              final resp = await _chatService.deleteMessage(
                                msgId,
                              );
                              if (resp.isError) {
                                final errText = resp.error ?? 'Unknown error';
                                if (!errText.contains('EntityNotFound') &&
                                    !errText.contains('Record not found')) {
                                  hasError = true;
                                  errorMessage = errText;
                                }
                              } else {
                                if (mounted) {
                                  Provider.of<ChatProvider>(
                                    context,
                                    listen: false,
                                  ).ignoreServerTime(chat.id, msg.rawTime);
                                }
                              }
                            } catch (e) {
                              hasError = true;
                              errorMessage = 'Error: $e';
                            }
                          }
                        });

                        await Future.wait(futures);

                        if (hasError && mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Beberapa pesan gagal dihapus di server: $errorMessage',
                              ),
                            ),
                          );
                        }
                      });

                      // Update Last Message di Chat List (agar tidak menampilkan pesan yang sudah dihapus)
                      _syncLastMessageToProvider();
                      _showTopToast('Pesan dihapus', isError: false);
                    },
                    child: const Text(
                      'Hapus',
                      style: TextStyle(color: Colors.red),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────
  //  BLOCK / UNBLOCK CONTACT FROM MENU
  // ─────────────────────────────────────────────

  void _confirmToggleBlockFromMenu() {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final isCurrentlyBlocked = chatProvider.resolveIsBlocked(
      chat.id,
      chat.isBlocked,
    );
    final actionName = isCurrentlyBlocked ? 'Buka Blokir' : 'Blokir';
    final actionDesc = isCurrentlyBlocked
        ? 'Apakah Anda yakin ingin membuka blokir ${chat.sender}?'
        : 'Apakah Anda yakin ingin memblokir ${chat.sender}?';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          '$actionName Kontak',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: Text(actionDesc, style: const TextStyle(fontSize: 15)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isCurrentlyBlocked ? Colors.green : Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final nextBlocked = !isCurrentlyBlocked;
              final ok = await chatProvider.toggleBlockContact(
                chat.id,
                chat.contactId,
                nextBlocked,
              );
              if (!mounted) return;
              if (ok) {
                setState(() {
                  chat = chat.copyWith(isBlocked: nextBlocked);
                });
              }
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    ok
                        ? (nextBlocked
                              ? '${chat.sender} berhasil diblokir'
                              : 'Blokir ${chat.sender} dibuka')
                        : 'Gagal mengubah status blokir kontak',
                  ),
                ),
              );
            },
            child: Text(actionName),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  ADD HUMAN AGENT DIALOG
  // ─────────────────────────────────────────────

  void _showAddAgentDialog() {
    showDialog(
      context: context,
      builder: (_) => AddAgentDialog(
        chatId: chat.id,
        contactId: chat.contactId,
        chId: chat.chId,
        currentAgentName: chat.agentName,
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  MARK AS RESOLVED
  // ─────────────────────────────────────────────

  void _showResolveConfirmation() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            context.tr('mark_as_resolved'),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 20,
              color: isDark ? Colors.white : Colors.black,
            ),
          ),
          content: Text(
            context.tr('mark_resolved_confirm'),
            style: TextStyle(
              fontSize: 15,
              color: isDark ? Colors.white70 : Colors.black87,
              height: 1.4,
            ),
          ),
          actionsPadding: const EdgeInsets.only(right: 16, bottom: 16),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                context.tr('cancel'),
                style: TextStyle(
                  color: isDark
                      ? const Color(0xFF60A5FA)
                      : const Color(0xFF3B82F6),
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogContext); // Close dialog
                _markAsResolved(); // Execute the actual function
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981), // Emerald/Green color
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
              child: Text(
                context.tr('mark_as_resolved'),
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _markAsResolved() async {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final currentUser = authProvider.currentUser ?? '';
    final currentAgentName = currentUser.isNotEmpty ? currentUser : 'Agent';

    debugPrint(
      '🔍 [DEBUG] _markAsResolved called with chat.id="${chat.id}", chat.contactId="${chat.contactId}", chat.ctRealId="${chat.ctRealId}", chat.link="${chat.link}"',
    );

    String resolveId = chat.id;
    if (resolveId.isEmpty ||
        resolveId == '0' ||
        resolveId == 'null' ||
        int.tryParse(resolveId.replaceAll(RegExp(r'[^0-9]'), '')) == null) {
      if (chat.contactId.isNotEmpty && chat.contactId != '0') {
        resolveId = chat.contactId;
      } else if (chat.link.isNotEmpty && chat.link != '0') {
        resolveId = chat.link;
      }
    }

    // Optimistic update pada state halaman detail dan ChatProvider agar
    // status "Resolved" beserta nama resolver langsung tampil tanpa menunggu
    // muat ulang dari server.
    setState(() {
      chat = chat.copyWith(status: 'Resolved', agentName: currentAgentName);
    });
    chatProvider.updateChatStatus(
      chat.id,
      'Resolved',
      agentName: currentAgentName,
    );
    if (resolveId != chat.id) {
      chatProvider.updateChatStatus(
        resolveId,
        'Resolved',
        agentName: currentAgentName,
      );
    }

    try {
      final response = await _chatService.resolveConversation(
        resolveId,
        accountId: chat.accountId,
      );
      if (mounted) {
        if (!response.isError) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Conversation marked as resolved')),
          );
          // Sinkronkan daftar chat di background tanpa memblokir
          chatProvider.refreshFirstPage(showLoading: false);
          Navigator.pop(context);
        } else {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Failed: ${response.error}')));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  // ─────────────────────────────────────────────
  //  HELP ACTION
  // ─────────────────────────────────────────────

  void _openHelpUrl() async {
    final Uri url = Uri.parse(
      'https://ubig-co-1.gitbook.io/nobox-ai/real-base-ai-articles-english/menu/messages/inbox',
    );
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open help center page')),
        );
      }
    }
  }

  // =====================================================================
  // Cached filtered messages to avoid rebuilding list on every frame
  List<Message>? _cachedDisplayMessages;
  int _cachedMessagesHash = 0;

  void _invalidateDisplayMessagesCache() {
    _cachedDisplayMessages = null;
    _cachedMessagesHash = 0;
  }

  List<Message> get _displayMessages {
    final currentHash =
        (_messages.length * 31 +
                _messages.fold<int>(0, (h, m) => h + m.hashCode))
            as int;
    if (_cachedDisplayMessages != null && _cachedMessagesHash == currentHash) {
      return _cachedDisplayMessages!;
    }
    _cachedDisplayMessages = _messages
        .where((m) => !m.isSystemMessage)
        .toList();
    _cachedMessagesHash = currentHash;
    return _cachedDisplayMessages!;
  }

  // =====================================================================
  // [KATA KUNCI: Message List | Daftar Pesan | ListView Pesan | Bubble Chat | Riwayat Obrolan]
  // [FITUR: Daftar Tampilan Pesan Obrolan (Message List)]
  // [RENTANG: Baris ~5170 - 5330]
  // [FUNGSI: Merender daftar pesan dalam ruangan obrolan menggunakan ListView.builder
  //          (reverse: true). Menampilkan efek shimmer saat loading, status kosong
  //          jika belum ada pesan, pembatas tanggal otomatis, serta membungkus
  //          setiap pesan ke dalam widget MessageBubbleWidget.]
  // =====================================================================
  Widget _buildMessageList(bool isDark) {
    if (_isLoadingMessages && _messages.isEmpty) {
      return const MessageShimmerWidget();
    }

    if (_messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.chat_bubble_outline, size: 80, color: Colors.grey[300]),
            const SizedBox(height: 16),
            Text(
              'No conversation yet',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[500]),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                _debugApiState,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark
                      ? Colors.orange.shade300
                      : Colors.orange.shade800,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final displayMessages = _displayMessages;

    // Status footer: shown at the bottom if archived or resolved
    final isResolved = chat.status.toLowerCase() == 'resolved';
    final hasStatusFooter = chat.isArchived || isResolved;
    final extraItems = 1 + (hasStatusFooter ? 1 : 0);
    final totalItems = displayMessages.length + extraItems;

    // Build a map for O(1) index lookup instead of O(n) indexOf
    final messageToIndex = <Message, int>{};
    for (int i = 0; i < displayMessages.length; i++) {
      messageToIndex[displayMessages[i]] = i;
    }

    // Align.topCenter + shrinkWrap ensures messages start from top when few,
    // while reverse: true keeps newest messages at bottom and auto-scroll works.
    // FIX: Always use shrinkWrap: false to enable ListView virtualization.
    // The Align(topCenter) handles "start from top when few messages" visually.
    return Align(
      key: _messageListKey,
      alignment: Alignment.topCenter,
      child: ListView.builder(
        controller: _scrollController,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        reverse: true,
        shrinkWrap: false, // FIX: Disable shrinkWrap to enable virtualization
        addRepaintBoundaries: true,
        cacheExtent: 1000, // Increased cache for smoother fast scrolling
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: totalItems,
        itemBuilder: (context, index) {
          // With reverse: true, index 0 = bottom-most item

          // Index 0: Status footer (if applicable, positioned below the latest messages/day)
          if (hasStatusFooter && index == 0) {
            return RepaintBoundary(
              child: _buildStatusDivider(
                isResolved: isResolved && !chat.isArchived,
              ),
            );
          }

          // Adjust index for status footer offset
          final adjustedIndex = hasStatusFooter ? index - 1 : index;

          // Last index (top of screen): loading indicator or "No more messages"
          if (adjustedIndex == displayMessages.length) {
            return RepaintBoundary(child: _buildMessageListHeader());
          }

          // Map reversed index to message index (newest = index 0, oldest = last)
          final displayIndex = displayMessages.length - 1 - adjustedIndex;
          final message = displayMessages[displayIndex];
          // The message visually above this one (older) for date separator check
          final prevMessage = (displayIndex > 0)
              ? displayMessages[displayIndex - 1]
              : null;
          // Use O(1) map lookup instead of O(n) indexOf
          final realIndex = messageToIndex[message] ?? -1;

          // System message fallback
          if (message.isSystemMessage) {
            return RepaintBoundary(
              key: ValueKey('sys_${_getMessageKey(message)}'),
              child: _buildSystemMessage(message, isDark),
            );
          }

          // Date separator — show when this message has a different date from the one above it
          Widget? dateSeparator;
          if (prevMessage == null ||
              _shouldShowDateSeparator(prevMessage, message)) {
            dateSeparator = _buildDateSeparator(message, isDark);
          }

          // Normal chat bubble with swipe-to-reply + long-press selection
          final msgKey = _getMessageKey(message);
          final isSelected = _selectedMessageKeys.contains(msgKey);

          final isFirstUnread =
              (_firstUnreadMessageId != null &&
                  _firstUnreadMessageId!.isNotEmpty)
              ? (message.id == _firstUnreadMessageId ||
                    (message.idAlias != null &&
                        message.idAlias == _firstUnreadMessageId))
              : (_firstUnreadDisplayIndex != null &&
                    displayIndex == _firstUnreadDisplayIndex);

          final actualUnread = _actualUnreadCount;

          final effectiveId = message.id.isNotEmpty
              ? message.id
              : (message.idAlias ?? 'msg_${message.hashCode}');

          final itemKey = isFirstUnread
              ? _firstUnreadKey
              : (_messageItemKeys[effectiveId] ??= GlobalKey());

          final isHighlighted =
              _highlightedMessageId != null &&
              _matchesReplyId(message, _highlightedMessageId!);

          return RepaintBoundary(
            child: Column(
              key: ValueKey('col_$msgKey'),
              children: [
                if (dateSeparator != null) dateSeparator,
                AnimatedContainer(
                  key: itemKey,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? (isDark
                              ? Colors.blue.withValues(alpha: 0.15)
                              : Colors.blue.withValues(alpha: 0.15))
                        : (isHighlighted
                              ? (isDark
                                    ? Colors.amber.withValues(alpha: 0.28)
                                    : Colors.amber.withValues(alpha: 0.35))
                              : Colors.transparent),
                    borderRadius: BorderRadius.circular(isHighlighted ? 12 : 0),
                  ),
                  child: MessageBubbleWidget(
                    key: ValueKey('bubble_$msgKey'),
                    message: message,
                    // FIX: Don't pass allMessages (huge list) to every bubble.
                    // Bubble only needs its own message data.
                    allMessages: null,
                    isSelected: isSelected,
                    onReplyTap: (replyId) => _navigateToRepliedMessage(replyId),
                    onMediaTap: () => _openMediaGallery(message),
                    onLongPress: () {
                      setState(() {
                        _isSelectionMode = true;
                        _selectedMessageKeys.add(msgKey);
                      });
                    },
                    onTap: () {
                      if (_isSelectionMode) {
                        setState(() {
                          if (_selectedMessageKeys.contains(msgKey)) {
                            _selectedMessageKeys.remove(msgKey);
                            if (_selectedMessageKeys.isEmpty) {
                              _isSelectionMode = false;
                            }
                          } else {
                            _selectedMessageKeys.add(msgKey);
                          }
                        });
                      }
                    },
                    onReply: () {
                      setState(() => _repliedMessage = message);
                    },
                    onForward: () {
                      _showForwardDialog(message);
                    },
                    onCopy: () {
                      Clipboard.setData(ClipboardData(text: message.content));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Message copied')),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // =====================================================================
  // [KATA KUNCI: Status Divider | Pembatas Status Chat | Resolved Divider | Archived Divider]
  // [FITUR: Garis Pembatas Status Percakapan]
  // [RENTANG: Baris ~5340 - 5390]
  // [FUNGSI: Menampilkan garis pemisah dan teks keterangan di bagian bawah daftar pesan
  //          apabila percakapan telah diselesaikan (Resolved) atau diarsipkan.]
  // =====================================================================
  Widget _buildStatusDivider({required bool isResolved}) {
    final textLabel = isResolved
        ? 'Percakapan ini telah diselesaikan'
        : 'Agent archived this conversation';
    final dateLabel = isResolved
        ? _formatBubbleTime(chat.time)
        : _archivedDateLabel;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Divider(color: Colors.grey.shade400, thickness: 0.5),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    Text(
                      textLabel,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade500,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (dateLabel.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        dateLabel,
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade400,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: Divider(color: Colors.grey.shade400, thickness: 0.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // =====================================================================
  // [KATA KUNCI: Date Separator | Pembatas Tanggal | Hari Ini | Kemarin]
  // [FITUR: Pembatas Tanggal Antar Pesan]
  // [RENTANG: Baris ~5395 - 5450]
  // [FUNGSI: Menentukan apakah harus menampilkan pembatas tanggal (misal: Hari ini,
  //          Kemarin, atau tanggal spesifik) di antara dua pesan yang dikirim pada hari berbeda.]
  // =====================================================================
  bool _shouldShowDateSeparator(Message prev, Message current) {
    final prevDate = _extractDate(prev.rawTime);
    final curDate = _extractDate(current.rawTime);
    if (prevDate == null || curDate == null) return false;
    return prevDate.day != curDate.day ||
        prevDate.month != curDate.month ||
        prevDate.year != curDate.year;
  }

  DateTime? _extractDate(String rawTime) {
    if (rawTime.isEmpty) return null;
    try {
      String iso = rawTime;
      if (!iso.endsWith('Z') && !iso.contains('+')) {
        iso += 'Z';
      }
      return DateTime.parse(iso).toLocal();
    } catch (_) {
      return null;
    }
  }

  String _formatBubbleTime(String rawTime) {
    if (rawTime.contains(', ')) {
      return rawTime.split(', ').last.trim();
    }
    return rawTime;
  }

  Widget _buildDateSeparator(Message message, bool isDark) {
    final date = _extractDate(message.rawTime);
    String label;
    if (date != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final msgDay = DateTime(date.year, date.month, date.day);
      final diff = today.difference(msgDay).inDays;
      if (diff == 0) {
        label = 'Today';
      } else if (diff == 1) {
        label = 'Kemarin';
      } else {
        final chatSettings = context.read<ChatSettingsProvider>();
        label = DateTimeHelper.formatDate(
          message.rawTime,
          chatSettings.dateFormat,
          fallback: message.time,
        );
      }
    } else {
      label = message.time;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.grey.shade800.withOpacity(0.7)
                : Colors.white.withOpacity(0.85),
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 3),
            ],
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white60 : Colors.grey.shade600,
            ),
          ),
        ),
      ),
    );
  }

  // FITUR: Pembatas Pesan Belum Dibaca (Unread Messages Divider)
  // FUNGSI: Menampilkan penanda visual dengan garis dan badge pill di atas pesan pertama yang belum dibaca
  Widget _buildUnreadMessagesDivider(int count, bool isDark) {
    final text = count > 1 ? '$count PESAN BELUM DIBACA' : 'PESAN BELUM DIBACA';
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 1,
              color: isDark
                  ? Colors.blue.withOpacity(0.3)
                  : Colors.blue.withOpacity(0.2),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            margin: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark
                    ? Colors.blue.shade700.withOpacity(0.5)
                    : Colors.blue.shade200,
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.mark_email_unread_rounded,
                  size: 14,
                  color: isDark
                      ? Colors.blue.shade300
                      : const Color(0xFF2563EB),
                ),
                const SizedBox(width: 6),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: isDark
                        ? Colors.blue.shade300
                        : const Color(0xFF1D4ED8),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              height: 1,
              color: isDark
                  ? Colors.blue.withOpacity(0.3)
                  : Colors.blue.withOpacity(0.2),
            ),
          ),
        ],
      ),
    );
  }

  /// Swipe-to-reply gesture wrapper
  Widget _buildSwipeToReply({required Message message, required Widget child}) {
    double dragOffset = 0;
    bool triggered = false;

    return StatefulBuilder(
      builder: (context, setLocalState) {
        return GestureDetector(
          onHorizontalDragUpdate: (details) {
            setLocalState(() {
              dragOffset = (dragOffset + details.delta.dx).clamp(0.0, 80.0);
              if (dragOffset >= 60 && !triggered) {
                triggered = true;
              }
            });
          },
          onHorizontalDragEnd: (details) {
            if (triggered) {
              setState(() => _repliedMessage = message);
            }
            setLocalState(() {
              dragOffset = 0;
              triggered = false;
            });
          },
          onHorizontalDragCancel: () {
            setLocalState(() {
              dragOffset = 0;
              triggered = false;
            });
          },
          child: Stack(
            children: [
              // Reply icon behind
              if (dragOffset > 0)
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: AnimatedOpacity(
                        opacity: (dragOffset / 60).clamp(0.0, 1.0),
                        duration: const Duration(milliseconds: 50),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: triggered
                                ? Colors.blue
                                : Colors.grey.shade400,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.reply,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              // Chat bubble
              AnimatedContainer(
                duration: Duration(milliseconds: dragOffset == 0 ? 200 : 0),
                curve: Curves.easeOut,
                transform: Matrix4.translationValues(dragOffset, 0, 0),
                child: child,
              ),
            ],
          ),
        );
      },
    );
  }

  /// Bottom sheet with message options (Reply, Star)
  // =====================================================================
  // [KATA KUNCI: Opsi Pesan | Message Options | Balas | Bintang | Star | Salin | Teruskan]
  // [FITUR: Lembar Aksi Menu Pesan (Bottom Sheet Options)]
  // [RENTANG: Baris ~5560 - 5645]
  // [FUNGSI: Membuka bottom sheet aksi pesan saat pesan di-tap/dipilih:
  //          - Balas (Reply)
  //          - Tandai Bintang (Star/Unstar message)
  //          - Salin Teks (Copy to clipboard)
  //          - Teruskan (Forward to other chats)]
  // =====================================================================
  void _showMessageOptions(Message message) {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final msgId = '${message.content.hashCode}_${message.time}';
    final starred = chatProvider.isStarred(msgId);

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Material(
        color: Colors.transparent,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.reply, color: Colors.blue),
                title: Text(context.tr('reply')),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _repliedMessage = message);
                },
              ),
              ListTile(
                leading: Icon(
                  starred ? Icons.star : Icons.star_border,
                  color: Colors.amber,
                ),
                title: Text(
                  starred
                      ? context.tr('unstar_message')
                      : context.tr('star_message'),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  chatProvider.toggleStar(
                    msgId,
                    content: message.content,
                    sender: message.isMe ? 'Saya' : chat.sender,
                    time: message.time,
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        starred ? 'Bintang dihapus' : 'Pesan ditandai ⭐',
                      ),
                      duration: const Duration(seconds: 1),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy, color: Colors.teal),
                title: Text(context.tr('copy')),
                onTap: () {
                  Navigator.pop(ctx);
                  Clipboard.setData(ClipboardData(text: message.content));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(context.tr('copied')),
                      duration: const Duration(seconds: 1),
                    ),
                  );
                },
              ),
              ListTile(
                leading: Transform.flip(
                  flipX: true,
                  child: const Icon(Icons.reply, color: Colors.deepPurple),
                ),
                title: Text(context.tr('forward')),
                onTap: () {
                  Navigator.pop(ctx);
                  _showForwardDialog(message);
                },
              ),
              if (message.isMe && message.messageType == MessageType.text)
                ListTile(
                  leading: const Icon(Icons.edit, color: Colors.orange),
                  title: Text(context.tr('edit_message')),
                  onTap: () {
                    Navigator.pop(ctx);
                    _startEditingMessage(message);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _startEditingMessage(Message message) {
    setState(() {
      _isSelectionMode = false;
      _selectedMessageKeys.clear();
      _repliedMessage = null; // batalkan reply mode jika sedang aktif
      _editingMessage = message;
      _messageController.text = message.content;
      _messageController.selection = TextSelection.fromPosition(
        TextPosition(offset: _messageController.text.length),
      );
    });
    FocusScope.of(context).requestFocus(_focusNode);
  }

  void _cancelEditingMessage() {
    setState(() {
      _editingMessage = null;
      _messageController.clear();
    });
  }

  Future<void> _submitEditMessage() async {
    final message = _editingMessage;
    if (message == null) return;

    final newText = _messageController.text.trim();
    if (newText.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Pesan tidak boleh kosong')));
      return;
    }

    if (newText == message.content.trim()) {
      _cancelEditingMessage();
      return;
    }

    // 1. Validasi: Pesan hanya bisa diedit jika memiliki ID pesan asli yang valid
    final bool hasValidId =
        (message.id.isNotEmpty && !message.id.startsWith('temp_')) ||
        (message.idAlias != null &&
            message.idAlias!.isNotEmpty &&
            !message.idAlias!.startsWith('temp_'));
    if (!hasValidId) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.trReadSafe('message_not_synced_edit'),
          ),
        ),
      );
      return;
    }

    if (_isSending) return;
    setState(() {
      _isSending = true;
    });

    final oldContent = message.content;

    // Resolve ID pesan valid (prioritaskan ID database numerik, jika tidak ada gunakan idAlias)
    final effectiveId =
        (message.id.isNotEmpty && !message.id.startsWith('temp_'))
        ? message.id
        : (message.idAlias != null && message.idAlias!.isNotEmpty
              ? message.idAlias!
              : message.id);

    // 1. Update via Backend API (InteractiveType: 99, UPDATE terhadap record pesan asli)
    bool editSucceeded = false;
    try {
      var finalRes = await _chatService.updateMessage(
        effectiveId,
        newText,
        roomId: chat.id,
        idAlias: message.idAlias,
      );
      if (finalRes.isError &&
          message.idAlias != null &&
          message.idAlias!.isNotEmpty &&
          message.idAlias != effectiveId) {
        finalRes = await _chatService.updateMessage(
          message.idAlias!,
          newText,
          roomId: chat.id,
          idAlias: effectiveId,
        );
      }

      if (finalRes.isError) {
        debugPrint(
          'ChatDetail: ⚠️ updateMessage API failed: ${finalRes.error}',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Gagal menyimpan edit pesan: ${finalRes.error ?? "Server tidak merespons"}',
              ),
              backgroundColor: Colors.red.shade700,
              duration: const Duration(seconds: 3),
            ),
          );
        }
      } else {
        editSucceeded = true;

        // Catat teks edit terbaru untuk mencegah echo SignalR menjadi bubble baru
        final normEditKey = newText.toLowerCase().replaceAll(RegExp(r'\s+'), '');
        if (normEditKey.isNotEmpty) {
          _recentlyEditedTexts[normEditKey] = DateTime.now();
        }

        // Re-resolve index setelah await agar aman dari perubahan list selama request
        int idx = _messages.indexOf(message);
        if (idx == -1) {
          idx = _findExistingMessageIndex(
            id: effectiveId,
            idAlias: message.idAlias,
            editTargetId: message.editTargetId,
          );
        }

        if (idx != -1 && mounted) {
          setState(() {
            _messages[idx] = _messages[idx].copyWith(
              content: newText,
              isEdited: true,
            );
          });
          _invalidateDisplayMessagesCache();
          _markMessageAsEditedPersisted(_messages[idx]);
          _syncLastMessageToProvider();
        }

        if (_localSentCache.containsKey(_localSentKey)) {
          final cacheList = _localSentCache[_localSentKey]!;
          for (int i = 0; i < cacheList.length; i++) {
            final cached = cacheList[i].message;
            if ((message.id.isNotEmpty && cached.id == message.id) ||
                (message.idAlias != null &&
                    message.idAlias!.isNotEmpty &&
                    cached.idAlias == message.idAlias) ||
                cached.content.trim() == oldContent.trim()) {
              cacheList[i] = _CachedSentMessage(
                cached.copyWith(content: newText, isEdited: true),
                cacheList[i].addedAt,
              );
            }
          }
        }
        _savePersistentMessages();

        // Broadcast via SignalR real-time event setelah backend mengonfirmasi sukses
        if (SignalRService().isConnected) {
          unawaited(
            SignalRService().invokeEditMsg(
              idRoom: chat.id,
              idMsg: effectiveId,
              newContent: newText,
              idAlias: message.idAlias,
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('ChatDetail: ❌ Error calling updateMessage API: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Terjadi kesalahan saat mengedit pesan: $e'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
          if (editSucceeded) {
            _editingMessage = null;
            _messageController.clear();
          }
        });
      }
    }
  }

  Widget _buildEditPreview(bool isDark) {
    if (_editingMessage == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      color: isDark ? const Color(0xFF1F2C34) : Colors.white,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF2A3942) : Colors.orange.shade50,
          borderRadius: BorderRadius.circular(8),
          border: const Border(
            left: BorderSide(color: Colors.orange, width: 4),
          ),
        ),
        child: Row(
          children: [
            const Icon(Icons.edit, size: 20, color: Colors.orange),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        _isSending ? 'Menyimpan perubahan...' : 'Edit Pesan',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.orange,
                          fontSize: 12,
                        ),
                      ),
                      if (_isSending) ...[
                        const SizedBox(width: 8),
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.orange,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _editingMessage!.content,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 20),
              color: isDark ? Colors.white70 : Colors.black54,
              onPressed: _isSending ? null : _cancelEditingMessage,
            ),
          ],
        ),
      ),
    );
  }

  // =====================================================================
  // [KATA KUNCI: Teruskan Pesan | Forward Message | Dialog Teruskan]
  // [FITUR: Dialog Teruskan Pesan ke Kontak Lain]
  // [RENTANG: Baris ~5650 - 5840]
  // [FUNGSI: Menampilkan dialog daftar obrolan aktif untuk meneruskan isi pesan
  //          ke kontak lain yang dipilih.]
  // =====================================================================
  void _showForwardDialog(Message message) {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final allChats = chatProvider.chats;

    showDialog(
      context: context,
      builder: (ctx) => ForwardTargetDialog(
        chats: allChats,
        currentChatId: chat.id,
        chatProvider: chatProvider,
        onTargetSelected: (target) async {
                            Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Meneruskan pesan ke ${target.sender}...',
                                  ),
                                ),
                              );
                            }

                            final result =
                                await ForwardMessageHelper.forwardSingleMessage(
                                  message: message,
                                  target: target,
                                  chatProvider: chatProvider,
                                  chatService: _chatService,
                                  fallbackAccountId: _getResolvedAccountId(
                                    chatProvider,
                                  ),
                                );
                            final forwardSuccess = result.success;
                            final errorMessage = result.errorMessage;

                            if (forwardSuccess) {
                              ForwardMessageHelper.syncForwardedLastMessage(
                                chatProvider,
                                target,
                                message,
                              );
                              chatProvider.recordRecentSentMessage(
                                target.id,
                                message.content,
                              );
                            }

                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    forwardSuccess
                                        ? context.trReadParamsSafe(
                                            'forward_success',
                                            {'name': target.sender},
                                          )
                                        : context.trReadParamsSafe(
                                            'forward_failed',
                                            {
                                              'error':
                                                  errorMessage ??
                                                  context.trReadSafe(
                                                    'unknown_error',
                                                  ),
                                            },
                                          ),
                                  ),
                                  backgroundColor: forwardSuccess
                                      ? null
                                      : Colors.redAccent,
                                ),
                              );
                            }
        },
      ),
    );
  }

  /// Share selected messages / photo to system share sheet or other apps
  Future<void> _shareSelectedMessages() async {
    final selectedMsgs = _messages
        .where((m) => _selectedMessageKeys.contains(_getMessageKey(m)))
        .toList();

    if (selectedMsgs.isEmpty) return;

    // Reset selection mode
    setState(() {
      _isSelectionMode = false;
      _selectedMessageKeys.clear();
    });

    // Cari apakah ada pesan bertipe gambar
    Message? imageMsg;
    for (final m in selectedMsgs) {
      if (m.messageType == MessageType.image ||
          (m.imageUrl != null && m.imageUrl!.isNotEmpty) ||
          (m.imagePath != null && m.imagePath!.isNotEmpty)) {
        imageMsg = m;
        break;
      }
    }

    if (imageMsg != null) {
      final String imageSource =
          (imageMsg.imageUrl != null && imageMsg.imageUrl!.isNotEmpty)
          ? imageMsg.imageUrl!
          : (imageMsg.imagePath ?? '');

      if (imageSource.isNotEmpty) {
        await ShareService.shareImage(
          context: context,
          imageSource: imageSource,
          caption:
              (imageMsg.content.isNotEmpty && imageMsg.content != '📷 Photo')
              ? imageMsg.content
              : null,
        );
        return;
      }
    }

    // Jika pesan teks atau tipe lainnya
    final buffer = StringBuffer();
    for (final msg in selectedMsgs) {
      if (msg.content.isNotEmpty) {
        buffer.writeln(msg.content);
      }
    }
    final textToShare = buffer.toString().trim();
    if (textToShare.isNotEmpty) {
      await ShareService.shareText(textToShare);
    }
  }

  /// Forward multiple messages dialog
  void _showForwardSelectedDialog() {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final allChats = chatProvider.chats;

    // Simpan list pesan yang di-select secara urut waktu
    final selectedMessages = _messages
        .where((m) => _selectedMessageKeys.contains(_getMessageKey(m)))
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => ForwardTargetDialog(
        chats: allChats,
        currentChatId: chat.id,
        chatProvider: chatProvider,
        onTargetSelected: (target) async {
                            Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Meneruskan ${selectedMessages.length} pesan ke ${target.sender}...',
                                  ),
                                ),
                              );
                            }

                            bool hasError = false;
                            final fallbackAccId = _getResolvedAccountId(
                              chatProvider,
                            );
                            Message? lastForwardedMsg;
                            for (final msg in selectedMessages) {
                              final res =
                                  await ForwardMessageHelper.forwardSingleMessage(
                                    message: msg,
                                    target: target,
                                    chatProvider: chatProvider,
                                    chatService: _chatService,
                                    fallbackAccountId: fallbackAccId,
                                  );
                              if (res.success) {
                                lastForwardedMsg = msg;
                              } else {
                                hasError = true;
                              }
                            }

                            if (lastForwardedMsg != null) {
                              ForwardMessageHelper.syncForwardedLastMessage(
                                chatProvider,
                                target,
                                lastForwardedMsg,
                              );
                            }

                            if (mounted) {
                              setState(() {
                                _isSelectionMode = false;
                                _selectedMessageKeys.clear();
                              });
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    hasError
                                        ? context.trReadSafe(
                                            'forward_partial_failed',
                                          )
                                        : context.trReadParamsSafe(
                                            'forward_success',
                                            {'name': target.sender},
                                          ),
                                  ),
                                ),
                              );
                            }
        },
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  "No more messages" header
  // ─────────────────────────────────────────────

  Widget _buildMessageListHeader() {
    if (_isLoadingOlderMessages) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 20),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.grey[400],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              context.trSafe('loading_older_messages'),
              style: TextStyle(color: Colors.grey[500], fontSize: 13),
            ),
          ],
        ),
      );
    }

    if (!_hasMoreMessages) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        alignment: Alignment.center,
        child: Text(
          context.trSafe('no_more_messages'),
          style: TextStyle(color: Colors.grey[500], fontSize: 13),
        ),
      );
    }

    // Has more but not loading yet — will auto-trigger via scroll listener
    return const SizedBox(height: 20);
  }

  // ─────────────────────────────────────────────
  //  System message (centered with dividers)
  // ─────────────────────────────────────────────

  Widget _buildSystemMessage(Message message, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Divider(color: Colors.grey[400], thickness: 0.5)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  message.content,
                  style: TextStyle(
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                    fontSize: 12,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(child: Divider(color: Colors.grey[400], thickness: 0.5)),
            ],
          ),
          if (message.time.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _formatBubbleTime(message.time),
                style: TextStyle(color: Colors.grey[500], fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  Chat Bubble — matching screenshot style
  // ─────────────────────────────────────────────

  Widget _buildChatBubble(Message message, bool isDark) {
    final isMe = message.isMe;

    // Image message bubble
    if (message.messageType == MessageType.image) {
      return _buildImageBubble(message, isDark);
    }

    // Voice message bubble
    if (message.messageType == MessageType.voice) {
      return _buildVoiceBubble(message, isDark);
    }

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.blue
              : (isDark ? const Color(0xFF1F2C34) : Colors.white),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
            bottomLeft: isMe
                ? const Radius.circular(12)
                : const Radius.circular(2),
            bottomRight: isMe
                ? const Radius.circular(2)
                : const Radius.circular(12),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: isMe
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            // Quoted / reply
            if (message.repliedMessage != null) ...[
              _buildQuotedMessage(message.repliedMessage!, isMe),
              const SizedBox(height: 6),
            ],
            // Content
            Text(
              message.content,
              style: TextStyle(
                color: isMe
                    ? Colors.white
                    : (isDark ? Colors.white : Colors.black87),
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 3),
            // Time + status
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (message.isEdited) ...[
                  Text(
                    '${context.trSafe('edited_badge_cap')} ',
                    style: TextStyle(
                      color: isMe
                          ? Colors.white70
                          : (isDark ? Colors.grey[500] : Colors.grey[600]),
                      fontSize: 10,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
                Text(
                  _formatBubbleTime(message.time),
                  style: TextStyle(
                    color: isMe
                        ? Colors.white70
                        : (isDark ? Colors.grey[500] : Colors.grey[600]),
                    fontSize: 11,
                  ),
                ),
                if (isMe) ...[
                  const SizedBox(width: 4),
                  _getStatusIcon(message.status, message.ack),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  VOICE MESSAGE BUBBLE
  // ─────────────────────────────────────────────

  Widget _buildVoiceBubble(Message message, bool isDark) {
    final isMe = message.isMe;
    final isThisPlaying =
        _isPlaying && _currentlyPlayingPath == message.audioPath;
    final progress = _playbackDuration.inMilliseconds > 0 && isThisPlaying
        ? _playbackPosition.inMilliseconds / _playbackDuration.inMilliseconds
        : 0.0;

    final totalSec = (isThisPlaying && _playbackDuration.inSeconds > 0)
        ? _playbackDuration.inSeconds
        : message.audioDuration;

    final displayDuration = isThisPlaying
        ? '${_formatDuration(_playbackPosition.inSeconds)} / ${_formatDuration(totalSec)}'
        : '0:00 / ${_formatDuration(message.audioDuration)}';

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.blue
              : (isDark ? const Color(0xFF1F2C34) : Colors.white),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
            bottomLeft: isMe
                ? const Radius.circular(12)
                : const Radius.circular(2),
            bottomRight: isMe
                ? const Radius.circular(2)
                : const Radius.circular(12),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: isMe
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Play/Pause button
                GestureDetector(
                  onTap: message.audioPath != null
                      ? () => _togglePlayback(message.audioPath!)
                      : null,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: isMe
                          ? Colors.white.withOpacity(0.2)
                          : Colors.blue.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isThisPlaying ? Icons.pause : Icons.play_arrow,
                      color: isMe ? Colors.white : Colors.blue,
                      size: 24,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Waveform / progress bar
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Simulated waveform bars
                      SizedBox(
                        height: 28,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: List.generate(20, (i) {
                            final barProgress = (i + 1) / 20;
                            final isActive = progress >= barProgress;
                            // Pseudo-random heights for waveform look
                            final heights = [
                              0.4,
                              0.7,
                              0.5,
                              0.9,
                              0.6,
                              0.8,
                              0.3,
                              1.0,
                              0.5,
                              0.7,
                              0.6,
                              0.9,
                              0.4,
                              0.8,
                              0.5,
                              0.7,
                              0.3,
                              0.6,
                              0.8,
                              0.5,
                            ];
                            return Expanded(
                              child: Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 0.5,
                                ),
                                height: 28 * heights[i],
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? (isMe ? Colors.white : Colors.blue)
                                      : (isMe
                                            ? Colors.white.withOpacity(0.3)
                                            : Colors.grey.withOpacity(0.3)),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Mic icon
                Icon(
                  Icons.mic,
                  size: 18,
                  color: isMe ? Colors.white70 : Colors.grey[500],
                ),
              ],
            ),
            const SizedBox(height: 4),
            // Duration + time + status
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  displayDuration,
                  style: TextStyle(
                    color: isMe
                        ? Colors.white70
                        : (isDark ? Colors.grey[500] : Colors.grey[600]),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 8),
                if (message.isEdited) ...[
                  Text(
                    '${context.trSafe('edited_badge_cap')} ',
                    style: TextStyle(
                      color: isMe
                          ? Colors.white70
                          : (isDark ? Colors.grey[500] : Colors.grey[600]),
                      fontSize: 10,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
                Text(
                  _formatBubbleTime(message.time),
                  style: TextStyle(
                    color: isMe
                        ? Colors.white70
                        : (isDark ? Colors.grey[500] : Colors.grey[600]),
                    fontSize: 11,
                  ),
                ),
                if (isMe) ...[
                  const SizedBox(width: 4),
                  _getStatusIcon(message.status, message.ack),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  IMAGE MESSAGE BUBBLE
  // ─────────────────────────────────────────────

  Widget _buildImageBubble(Message message, bool isDark) {
    final isMe = message.isMe;

    Widget imageWidget;
    if (message.imagePath != null && File(message.imagePath!).existsSync()) {
      imageWidget = Image.file(
        File(message.imagePath!),
        fit: BoxFit.cover,
        width: double.infinity,
        errorBuilder: (_, __, ___) => _buildImagePlaceholder(),
      );
    } else if (message.imageUrl != null &&
        message.imageUrl!.startsWith('http')) {
      imageWidget = Image.network(
        message.imageUrl!,
        fit: BoxFit.cover,
        width: double.infinity,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return SizedBox(
            height: 150,
            child: Center(
              child: CircularProgressIndicator(
                value: progress.expectedTotalBytes != null
                    ? progress.cumulativeBytesLoaded /
                          progress.expectedTotalBytes!
                    : null,
                color: isMe ? Colors.white : Colors.blue,
                strokeWidth: 2,
              ),
            ),
          );
        },
        errorBuilder: (_, __, ___) => _buildImagePlaceholder(),
      );
    } else {
      imageWidget = _buildImagePlaceholder();
    }

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.65,
        ),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.blue
              : (isDark ? const Color(0xFF1F2C34) : Colors.white),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
            bottomLeft: isMe
                ? const Radius.circular(12)
                : const Radius.circular(2),
            bottomRight: isMe
                ? const Radius.circular(2)
                : const Radius.circular(12),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: isMe
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            // Image with rounded top corners
            ClipRRect(
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(12),
                topRight: const Radius.circular(12),
              ),
              child: GestureDetector(
                onTap: () async {
                  final String? viewable =
                      (message.imageUrl != null && message.imageUrl!.isNotEmpty)
                      ? message.imageUrl
                      : message.imagePath;
                  if (viewable != null && viewable.isNotEmpty) {
                    FocusManager.instance.primaryFocus?.unfocus();
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ImageViewerScreen(
                          imageUrl: viewable,
                          caption:
                              (message.content.isNotEmpty &&
                                  message.content != '📷 Photo')
                              ? message.content
                              : null,
                        ),
                      ),
                    );
                    FocusManager.instance.primaryFocus?.unfocus();
                  }
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: 280,
                    minHeight: 120,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      imageWidget,
                      if (message.ack == 1)
                        Positioned.fill(
                          child: Container(
                            color: Colors.black38,
                            child: const Center(
                              child: SizedBox(
                                width: 32,
                                height: 32,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            // Time + status row below image
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (message.isEdited) ...[
                    Text(
                      'Diedit ',
                      style: TextStyle(
                        color: isMe
                            ? Colors.white70
                            : (isDark ? Colors.grey[500] : Colors.grey[600]),
                        fontSize: 10,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                  Text(
                    _formatBubbleTime(message.time),
                    style: TextStyle(
                      color: isMe
                          ? Colors.white70
                          : (isDark ? Colors.grey[500] : Colors.grey[600]),
                      fontSize: 11,
                    ),
                  ),
                  if (isMe) ...[
                    const SizedBox(width: 4),
                    _getStatusIcon(
                      message.status,
                      message.ack,
                      message.ack == 4
                          ? () => _retryFailedMessage(message)
                          : null,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePlaceholder() {
    return Container(
      height: 150,
      width: double.infinity,
      color: Colors.grey[300],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.image, size: 48, color: Colors.grey[500]),
          const SizedBox(height: 4),
          Text(
            'Image',
            style: TextStyle(color: Colors.grey[600], fontSize: 12),
          ),
        ],
      ),
    );
  }

  // =====================================================================
  // [KATA KUNCI: Input Bar | Kolom Chat | TextField Pesan | Send Button | Tombol Mic]
  // [FITUR: Kolom Pengetikan Pesan Bawah (Input Bar)]
  // [RENTANG: Baris ~6485 - 6595]
  // [FUNGSI: Wadah utama interaksi pengetikan pesan di bagian bawah layar.
  //          Menyediakan tombol lampiran (attach file), TextField pengetikan,
  //          tombol toggle keyboard emoji, serta tombol kirim teks / mikrofon rekaman suara.]
  // =====================================================================
  Widget _buildInputBar(bool isDark) {
    // Attachment panel or spacing
    final bottomPadding = MediaQuery.of(context).padding.bottom + 8;

    return Container(
      key: const ValueKey('inputBar'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2C34) : Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            offset: const Offset(0, -1),
            blurRadius: 4,
          ),
        ],
      ),
      child: Row(
        children: [
          // Attachment icon on the left (toggle panel)
          IconButton(
            icon: Icon(
              _showAttachmentPanel ? Icons.close : Icons.attach_file,
              color: Colors.blue,
              size: 26,
            ),
            onPressed: _toggleAttachmentPanel,
          ),
          // Text field with emoji suffix
          Expanded(
            child: TextField(
              controller: _messageController,
              focusNode: _focusNode,
              autofocus: false,
              minLines: 1,
              maxLines: 3,
              onTap: () {
                if (_showEmojiPicker) {
                  setState(() => _showEmojiPicker = false);
                }
              },
              style: TextStyle(color: isDark ? Colors.white : Colors.black87),
              decoration: InputDecoration(
                hintText: 'Type a message...',
                hintStyle: TextStyle(
                  color: isDark ? Colors.grey[500] : Colors.grey[500],
                ),
                filled: true,
                fillColor: isDark
                    ? const Color(0xFF2A3942)
                    : Colors.grey.shade50,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: const BorderSide(color: Colors.blue, width: 1.2),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: const BorderSide(color: Colors.blue, width: 1.2),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: const BorderSide(color: Colors.blue, width: 1.5),
                ),
                suffixIcon: IconButton(
                  icon: Icon(
                    _showEmojiPicker
                        ? Icons.keyboard
                        : Icons.emoji_emotions_outlined,
                    color: Colors.blue,
                    size: 26,
                  ),
                  onPressed: _toggleEmojiPicker,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Blue circular button: send/edit (text) or hold-to-record (mic)
          (_isComposing || _editingMessage != null)
              ? Container(
                  width: 46,
                  height: 46,
                  decoration: const BoxDecoration(
                    color: Colors.blue,
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    icon: (_editingMessage != null && _isSending)
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            _editingMessage != null ? Icons.check : Icons.send,
                            color: Colors.white,
                            size: 22,
                          ),
                    tooltip: _editingMessage != null ? 'Simpan Edit' : 'Kirim',
                    onPressed: (_editingMessage != null && _isSending)
                        ? null
                        : _sendMessage,
                  ),
                )
              : GestureDetector(
                  onTap: _showVoiceBottomSheet,
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: const BoxDecoration(
                      color: Colors.blue,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.mic, color: Colors.white, size: 22),
                  ),
                ),
        ],
      ),
    );
  }

  // =====================================================================
  // [KATA KUNCI: Attachment Panel | Panel Lampiran | Menu Media | Kamera | Galeri | Video | Dokumen | Lokasi]
  // [FITUR: Panel Menu Lampiran Media (Attachment Panel)]
  // [RENTANG: Baris ~6600 - 6695]
  // [FUNGSI: Menampilkan menu pop-up animasi berisi pilihan jenis lampiran media
  //          (Kamera, Galeri Foto, Video, Dokumen, dan Berbagi Lokasi Google Maps).]
  // =====================================================================
  Widget _buildAttachmentPanel(bool isDark) {
    return AnimatedContainer(
      key: const ValueKey('attachmentPanel'),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2C34) : Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            offset: const Offset(0, -1),
            blurRadius: 4,
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildAttachmentOption(
                icon: Icons.camera_alt,
                label: 'Camera',
                onTap: _pickAndSendFromCamera,
              ),
              _buildAttachmentOption(
                icon: Icons.photo,
                label: 'Gallery',
                onTap: _pickAndSendImage,
              ),
              _buildAttachmentOption(
                icon: Icons.movie,
                label: 'Video',
                onTap: _pickAndSendVideo,
              ),
              _buildAttachmentOption(
                icon: Icons.insert_drive_file,
                label: 'Document',
                onTap: _pickAndSendDocument,
              ),
              _buildAttachmentOption(
                icon: Icons.location_on,
                label: 'Location',
                onTap: _shareLocation,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAttachmentOption({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryBlue = const Color(0xFF448AFF);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: isDark
                    ? primaryBlue.withOpacity(0.2)
                    : primaryBlue.withOpacity(0.1),
                child: Icon(icon, color: primaryBlue, size: 24),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.grey[400] : Colors.grey[500],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  RECORDING OVERLAY BAR
  // ─────────────────────────────────────────────

  // Removed _buildRecordingBar as it's replaced by VoiceRecordingBottomSheet

  // =====================================================================
  // [KATA KUNCI: Emoji Picker | Keyboard Emoji | Emoticon | Stiker]
  // [FITUR: Papan Tombol Emoji (Emoji Picker)]
  // [RENTANG: Baris ~6700 - 6780]
  // [FUNGSI: Menampilkan keyboard khusus emoji bergaya WhatsApp dengan fitur
  //          kategori emoji, pencarian emoji, dan tombol backspace.]
  // =====================================================================
  Widget _buildEmojiPicker(bool isDark) {
    return SizedBox(
      key: const ValueKey('emojiPicker'),
      height: 250,
      child: EmojiPicker(
        onEmojiSelected: _onEmojiSelected,
        onBackspacePressed: () {
          final text = _messageController.text;
          if (text.isNotEmpty) {
            // Handle multi-byte emoji characters properly
            final characters = text.characters.toList();
            characters.removeLast();
            _messageController.text = characters.join();
            _messageController.selection = TextSelection.collapsed(
              offset: _messageController.text.length,
            );
          }
        },
        config: Config(
          height: 250,
          emojiViewConfig: EmojiViewConfig(
            columns: 8,
            emojiSizeMax: 28,
            backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
          ),
          categoryViewConfig: CategoryViewConfig(
            backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
            indicatorColor: Colors.blue,
            iconColorSelected: Colors.blue,
            iconColor: isDark ? Colors.grey[600]! : Colors.grey[400]!,
          ),
          bottomActionBarConfig: BottomActionBarConfig(
            showBackspaceButton: true,
            showSearchViewButton: true,
            backgroundColor: isDark ? AppTheme.darkSurface : Colors.blue,
            buttonColor: isDark ? Colors.white70 : Colors.white,
            buttonIconColor: isDark ? Colors.white70 : Colors.white,
            customBottomActionBar: (config, state, showSearchView) {
              return Container(
                color: isDark ? AppTheme.darkSurface : Colors.blue,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    CircleAvatar(
                      backgroundColor: isDark ? Colors.white12 : Colors.white,
                      child: SearchButton(
                        config,
                        showSearchView,
                        isDark ? Colors.white70 : Colors.blue,
                      ),
                    ),
                    BackspaceButton(
                      config,
                      state.onBackspacePressed,
                      state.onBackspaceLongPressed,
                      isDark ? Colors.white70 : Colors.white,
                    ),
                  ],
                ),
              );
            },
          ),
          searchViewConfig: SearchViewConfig(
            backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
            buttonIconColor: Colors.blue,
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  HELPERS
  // ─────────────────────────────────────────────

  Widget _getStatusIcon(
    MessageStatus status, [
    int? ack,
    VoidCallback? onRetry,
  ]) {
    if (ack == 1) {
      return const Icon(Icons.access_time, size: 14, color: Colors.white70);
    } else if (ack == 4) {
      final icon = const Icon(
        Icons.error_outline,
        size: 16,
        color: Colors.redAccent,
      );
      if (onRetry != null) {
        return GestureDetector(
          onTap: onRetry,
          child: Tooltip(message: 'Tap to retry', child: icon),
        );
      }
      return icon;
    }
    switch (status) {
      case MessageStatus.sent:
        return const Icon(Icons.check, size: 14, color: Colors.white70);
      case MessageStatus.delivered:
        return const Icon(Icons.done_all, size: 14, color: Colors.white70);
      case MessageStatus.read:
        return const Icon(Icons.done_all, size: 14, color: Colors.cyanAccent);
    }
  }

  // =====================================================================
  // [KATA KUNCI: Reply Preview | Balas Pesan | Pratinjau Balasan | Kutipan Pesan]
  // [FITUR: Kartu Pratinjau Balasan Pesan (Reply Preview)]
  // [RENTANG: Baris ~6795 - 6850]
  // [FUNGSI: Menampilkan bar kecil di atas kolom input yang berisi kutipan pesan
  //          yang sedang dibalas (nama pengirim, cuplikan isi pesan, dan tombol silang 'X' untuk membatalkan).]
  // =====================================================================
  Widget _buildReplyPreview(bool isDark) {
    return Container(
      key: const ValueKey('replyPreview'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2C34) : Colors.white,
        border: Border(top: BorderSide(color: Colors.grey.withOpacity(0.2))),
      ),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF2A3942) : Colors.grey[200],
          borderRadius: BorderRadius.circular(8),
          border: const Border(left: BorderSide(color: Colors.blue, width: 4)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _repliedMessage!.isMe ? 'You' : chat.sender,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.blue,
                      fontSize: 12,
                    ),
                  ),
                  Row(
                    children: [
                      if (_repliedMessage!.messageType == MessageType.voice)
                        Icon(
                          Icons.mic,
                          size: 16,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      if (_repliedMessage!.messageType == MessageType.image)
                        Icon(
                          Icons.image,
                          size: 16,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      if (_repliedMessage!.messageType == MessageType.document)
                        Icon(
                          Icons.insert_drive_file,
                          size: 16,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      if (_repliedMessage!.messageType != MessageType.text)
                        const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          _repliedMessage!.messageType == MessageType.voice
                              ? 'Voice note'
                              : (_repliedMessage!.content.isNotEmpty
                                    ? _repliedMessage!.content
                                    : _repliedMessage!.messageType
                                          .toString()
                                          .split('.')
                                          .last),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: isDark ? Colors.white70 : Colors.black87,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => setState(() => _repliedMessage = null),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  Local Reply Cache (Backend Bypass)
  // ─────────────────────────────────────────────
  Future<void> _saveLocalReplyContext(
    String messageId,
    Message repliedMessage,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _scopedPrefsKey('local_reply_$messageId');
      final replyData = {
        'id': repliedMessage.id,
        'content': repliedMessage.content,
        'isMe': repliedMessage.isMe,
      };
      await prefs.setString(key, jsonEncode(replyData));
    } catch (e) {
      debugPrint('Error saving local reply context: $e');
    }
  }

  Future<void> _injectLocalReplies(List<Message> messages) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (int i = 0; i < messages.length; i++) {
        final msg = messages[i];
        if (msg.id.isNotEmpty && msg.repliedMessage == null) {
          final key = _scopedPrefsKey('local_reply_${msg.id}');
          final savedReply = prefs.getString(key);
          if (savedReply != null) {
            final data = jsonDecode(savedReply);
            messages[i] = msg.copyWith(
              repliedMessage: Message(
                id: data['id'] ?? '',
                content: data['content'] ?? '',
                isMe: data['isMe'] ?? false,
                time: '',
              ),
              replyId: data['id']?.toString(),
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Error injecting local replies: $e');
    }
  }

  Widget _buildQuotedMessage(Message message, bool isMe) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isMe
            ? Colors.white.withOpacity(0.2)
            : (isDark
                  ? Colors.white.withOpacity(0.1)
                  : Colors.black.withOpacity(0.05)),
        borderRadius: BorderRadius.circular(8),
        border: Border(
          left: BorderSide(
            color: isMe ? Colors.white70 : Colors.blue,
            width: 4,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message.isMe ? 'You' : chat.sender,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: isMe ? Colors.white : Colors.blue,
              fontSize: 12,
            ),
          ),
          Text(
            message.content,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: isMe
                  ? Colors.white70
                  : (isDark ? Colors.grey[300] : Colors.black87),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────
//  Animated Chat Bubble
// ─────────────────────────────────────────────

class AnimatedChatBubble extends StatefulWidget {
  final Widget child;
  final bool isMe;

  const AnimatedChatBubble({
    super.key,
    required this.child,
    required this.isMe,
  });

  @override
  State<AnimatedChatBubble> createState() => _AnimatedChatBubbleState();
}

class _AnimatedChatBubbleState extends State<AnimatedChatBubble>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );

    _fadeAnimation = CurvedAnimation(parent: _controller, curve: Curves.easeIn);

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.2),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(position: _slideAnimation, child: widget.child),
    );
  }
}

// ─────────────────────────────────────────────
//  Custom Painter for Sidebar Icon
// ─────────────────────────────────────────────

class _SidebarIconPainter extends CustomPainter {
  final Color color;
  _SidebarIconPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final strokeW = 2.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeJoin = StrokeJoin.round;

    // Outer rounded rectangle – small radius like the target
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(1, 1, size.width - 2, size.height - 2),
      const Radius.circular(2.5),
    );
    canvas.drawRRect(rect, paint);

    // Vertical divider — roughly in the middle (45 %)
    final dividerX = size.width * 0.45;
    canvas.drawLine(
      Offset(dividerX, 1),
      Offset(dividerX, size.height - 1),
      paint,
    );

    // Three horizontal lines on the RIGHT panel
    final rightPanelLeft = dividerX + 4;
    final rightPanelRight = size.width - 4;

    final linePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    final centerY = size.height / 2;
    final lineSpacing = 4.0;

    // Middle line
    canvas.drawLine(
      Offset(rightPanelLeft, centerY),
      Offset(rightPanelRight, centerY),
      linePaint,
    );
    // Top line
    canvas.drawLine(
      Offset(rightPanelLeft, centerY - lineSpacing),
      Offset(rightPanelRight, centerY - lineSpacing),
      linePaint,
    );
    // Bottom line
    canvas.drawLine(
      Offset(rightPanelLeft, centerY + lineSpacing),
      Offset(rightPanelRight, centerY + lineSpacing),
      linePaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
