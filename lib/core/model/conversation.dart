import 'dart:convert';
import 'message.dart';

/// Membaca flag boolean dari API yang bisa berupa int, bool, atau string.
bool parseFlagValue(dynamic value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0;
  final normalized = value.toString().trim().toLowerCase();
  return normalized == '1' ||
      normalized == 'true' ||
      normalized == 'yes' ||
      normalized == 'ya';
}

/// Mengambil nilai flag Need Reply dari payload room (flat maupun nested).
/// Mengembalikan null jika field tidak ada agar pemanggil bisa mempertahankan state lama.
bool? extractNeedReplyFlag(dynamic data) {
  if (data is! Map) return null;
  for (final key in const ['IsNeedReply', 'NeedReply', 'isNeedReply']) {
    if (data.containsKey(key) && data[key] != null) {
      return parseFlagValue(data[key]);
    }
  }
  final nested = data['Room'];
  if (nested is Map) return extractNeedReplyFlag(nested);
  return null;
}

// =====================================================================
// FITUR: Model Percakapan (Conversation/Chatroom)
// FILE: lib/core/model/conversation.dart
// BARIS AWAL: 5 (setelah komentar ini)
// FUNGSI: Class model untuk menampung data list chat/room di halaman utama chat
// =====================================================================
class Conversation {
  // DEBUG: Static log buffer for API analysis
  static final List<String> _debugApiLog = [];
  static void dumpDebugLog() {
    print(dumpDebugLogStr());
  }

  static String dumpDebugLogStr() {
    if (_debugApiLog.isEmpty) {
      return '=== API DEBUG LOG EMPTY ===';
    }
    final sb = StringBuffer();
    sb.writeln('=== API DEBUG LOG (${_debugApiLog.length} messages) ===');
    for (var log in _debugApiLog) {
      sb.writeln(log);
    }
    sb.writeln('===========================');
    return sb.toString();
  }

  final String id;
  final String
  contactId; // CtId dari Chatrooms/List — dibutuhkan untuk Inbox/Send dan Inbox/Get
  final String participantEmail;
  final String lastMessage;
  final String lastMessageTime;
  final int unreadCount;
  final String status;
  final String agentName;
  final List<String> tags;
  final String? avatarUrl;
  final String? lastMessageType;
  final String channelName;
  final String channelType;
  final bool isPinned;
  final String chId;
  final String funnel;
  final String tagsIds;
  final String funnelId;
  final bool isGroup;
  final bool isBlocked;
  final bool isLastMessageFromMe;
  final bool needReply;
  final bool muteAiAgent;
  final String accountId;
  final String ctRealId;
  final String link;
  final String campaign;
  final String deal;
  final String groupName;
  final String groupId;
  final String sdrMsg; // "me" (agent), "you" (customer)
  final String extId; // CtIdExt / ExtId - Telegram user ID or phone number
  final String
  idExt; // IDEXT berasal dari data Link (Chatlinkcontacts / LeadLinks), bukan Contact
  final String? accountNoteCondition;

  Conversation({
    required this.id,
    this.contactId = '',
    required this.participantEmail,
    required this.lastMessage,
    required this.lastMessageTime,
    this.unreadCount = 0,
    this.status = 'Unassigned',
    this.agentName = '',
    this.tags = const [],
    this.avatarUrl,
    this.lastMessageType,
    this.channelName = '',
    this.channelType = '',
    this.isPinned = false,
    this.chId = '',
    this.funnel = '',
    this.tagsIds = '',
    this.funnelId = '',
    this.isGroup = false,
    this.isBlocked = false,
    this.isLastMessageFromMe = false,
    this.needReply = false,
    this.muteAiAgent = false,
    this.accountId = '',
    this.ctRealId = '',
    this.link = '',
    this.campaign = '',
    this.deal = '',
    this.groupName = '',
    this.groupId = '',
    this.sdrMsg = '',
    this.extId = '',
    this.idExt = '',
    this.accountNoteCondition,
  });

  // FITUR: Parse dari JSON
  // FUNGSI: Mengubah response JSON list chat API menjadi objek Conversation
  factory Conversation.fromJson(Map<String, dynamic> json) {
    // Parse tags dari JSON - Menangani tipe dinamis dengan aman (int, String, List)
    List<String> parsedTags = [];
    dynamic tagsData = json['Tags'] ?? json['tags'] ?? json['TagsNm'];
    String cleanTag(String s) => s
        .replaceAll(r"\'", "'")
        .replaceAll(r'\"', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&');

    if (tagsData != null) {
      if (tagsData is List) {
        parsedTags = tagsData
            .map((e) => cleanTag(e.toString().trim()))
            .where((e) => e.isNotEmpty)
            .toList();
      } else if (tagsData is String && tagsData.isNotEmpty) {
        parsedTags = tagsData
            .split(',')
            .map((e) => cleanTag(e.trim()))
            .where((e) => e.isNotEmpty)
            .toList();
      } else if (tagsData is int || tagsData is double) {
        parsedTags = [cleanTag(tagsData.toString())];
      }
    }
    // Kita secara eksplisit menghindari fallback ke TagsIds karena hanya berisi angka ID mentah, bukan nama.

    // Map St (integer) dari Chatrooms/List → string status yang bisa dibaca manusia
    // 1 = Unassigned, 2 = Assigned, 3 = Resolved
    String resolveStatus(dynamic stValue) {
      if (stValue == null) return 'Unassigned';
      if (stValue is String) {
        final lower = stValue.toLowerCase();
        if (lower == 'unassigned') return 'Unassigned';
        if (lower == 'assigned') return 'Assigned';
        if (lower == 'resolved') return 'Resolved';
        if (lower == 'archived') return 'Archived';
      }
      final st = stValue is int ? stValue : int.tryParse(stValue.toString());
      switch (st) {
        case 1:
          return 'Unassigned';
        case 2:
          return 'Assigned';
        case 3:
          return 'Resolved';
        case 4:
          return 'Archived';
        default:
          return 'Unassigned';
      }
    }

    // Helper pencarian (lookup) tidak peka huruf besar/kecil (Case-insensitive)
    dynamic getValue(List<String> keys) {
      for (final k in keys) {
        if (json.containsKey(k) && json[k] != null) {
          final s = json[k].toString().trim();
          if (s.isNotEmpty && s != 'null') return json[k];
        }
        // Juga cek nested di Room, Contact, atau ContactReal jika ada
        if (json['Room'] is Map) {
          final r = json['Room'] as Map;
          if (r.containsKey(k) && r[k] != null) {
            final s = r[k].toString().trim();
            if (s.isNotEmpty && s != 'null') return r[k];
          }
        }
        if (json['Contact'] is Map) {
          final c = json['Contact'] as Map;
          if (c.containsKey(k) && c[k] != null) {
            final s = c[k].toString().trim();
            if (s.isNotEmpty && s != 'null') return c[k];
          }
        }
        if (json['ContactReal'] is Map) {
          final cr = json['ContactReal'] as Map;
          if (cr.containsKey(k) && cr[k] != null) {
            final s = cr[k].toString().trim();
            if (s.isNotEmpty && s != 'null') return cr[k];
          }
        }
      }
      return null;
    }

    // Coba beberapa kemungkinan nama kunci (key) untuk Tags dan Funnel IDs berdasarkan format backend
    // Parse TagsIds dengan aman karena nilainya bisa berupa int, String, atau List
    dynamic rawTagsIdsData = getValue(['TagsIds', 'tags_ids', 'tagsIds']);
    String rawTagsIds = '';
    if (rawTagsIdsData is List) {
      rawTagsIds = rawTagsIdsData.map((e) => e.toString()).join(',');
    } else if (rawTagsIdsData != null) {
      rawTagsIds = rawTagsIdsData.toString();
    }
    final rawFnId =
        getValue(['FnId', 'fn_id', 'fnId', 'FunnelId'])?.toString() ?? '';
    final rawFnName = getValue(['FnNm', 'fn_nm', 'Fn', 'fn'])?.toString() ?? '';

    // FIX: Prioritaskan LastMsg jika berisi teks pesan yang nyata (bukan placeholder media generik).
    // Category HANYA boleh digunakan jika LastMsg berupa placeholder kosong/generik
    // (misal: "document(empty)", "document", "voice note", "photo", "file", atau kosong),
    // sehingga media seperti Voice Note/Photo tidak berubah menjadi sekadar "Document" saat refresh,
    // DAN pesan teks baru dari bot/pengguna (seperti Muadzin Bot) TIDAK tertimpa oleh JSON media lama di Category!
    String resolveLastMessage(dynamic lastMsgData, dynamic categoryData) {
      final str1 = (lastMsgData?.toString() ?? '').trim();
      final str2 = (categoryData?.toString() ?? '').trim();

      // Jika str1 sendiri sudah berupa JSON (payload media terbaru), gunakan str1
      if (str1.startsWith('{') || str1.startsWith('[')) return str1;

      final lower1 = str1.toLowerCase();
      final isGenericPlaceholder =
          lower1.isEmpty ||
          lower1 == 'null' ||
          lower1 == 'document(empty)' ||
          lower1 == 'voice(empty)' ||
          lower1 == 'image(empty)' ||
          lower1 == 'video(empty)' ||
          lower1 == 'audio(empty)' ||
          lower1 == 'document' ||
          lower1 == 'file' ||
          lower1 == 'voice note' ||
          lower1 == 'voice' ||
          lower1 == 'audio' ||
          lower1 == 'photo' ||
          lower1 == 'foto' ||
          lower1 == 'image' ||
          lower1 == 'video' ||
          lower1 == 'attachment' ||
          lower1 == 'lampiran' ||
          lower1 == 'pesan suara' ||
          lower1 == '🎤 pesan suara';

      // Jika str1 adalah placeholder generik dan str2 memiliki payload JSON media, pakai str2
      if (isGenericPlaceholder &&
          (str2.startsWith('{') || str2.startsWith('['))) {
        return str2;
      }

      // Jika str1 berisi teks nyata (seperti siaran Muadzin Bot atau obrolan pengguna),
      // SELALU prioritaskan str1! Jangan timpa dengan Category lama!
      if (str1.isNotEmpty && lower1 != 'null') {
        return str1;
      }

      return str2;
    }

    String finalLastMessage = resolveLastMessage(
      getValue(['LastMsg', 'last_message']),
      getValue(['Category']),
    );

    // FIX: Ekstrak teks terbaca jika berupa JSON edit/protocol message
    if (finalLastMessage.startsWith('{')) {
      final extracted = Message.extractReadableText(finalLastMessage);
      if (extracted.isNotEmpty && !extracted.startsWith('{')) {
        finalLastMessage = extracted;
      }
    }

    if (finalLastMessage.contains('[-{=||=}-]')) {
      finalLastMessage = '📍 Location';
    }

    // FIX: Normalisasi LastMessageType dan LastMessage agar Voice Note & Media tidak berubah menjadi "Lampiran" / Teks biasa
    String? rawLastMessageType = getValue([
      'LastMessageType',
      'last_message_type',
    ])?.toString();
    final lower = finalLastMessage.trim().toLowerCase();

    final isGenericMediaWord =
        lower.isEmpty ||
        lower == 'null' ||
        lower == 'document(empty)' ||
        lower == 'voice(empty)' ||
        lower == 'image(empty)' ||
        lower == 'video(empty)' ||
        lower == 'audio(empty)' ||
        lower == 'lampiran' ||
        lower == 'attachment' ||
        lower == 'document' ||
        lower == 'file' ||
        lower == 'voice' ||
        lower == 'voice note' ||
        lower == 'audio' ||
        lower == 'pesan suara' ||
        lower == 'photo' ||
        lower == 'foto' ||
        lower == 'image' ||
        lower == 'video';

    final isAudioLastMsg =
        lower.contains('🎤') ||
        lower.contains('pesan suara') ||
        lower.contains('voice note') ||
        lower.contains('.ogg') ||
        lower.contains('.opus') ||
        lower.contains('.mp3') ||
        lower.contains('.wav') ||
        lower.contains('.m4a') ||
        lower.contains('voice_') ||
        lower == 'voice(empty)';

    if (isAudioLastMsg ||
        rawLastMessageType == '2' ||
        rawLastMessageType == 'voice' ||
        rawLastMessageType == 'audio') {
      rawLastMessageType = '2';
      if (isGenericMediaWord || finalLastMessage.isEmpty) {
        finalLastMessage = '🎤 Pesan Suara';
      }
    } else if (rawLastMessageType == '3' ||
        rawLastMessageType == 'photo' ||
        rawLastMessageType == 'image') {
      if (isGenericMediaWord || finalLastMessage.isEmpty) {
        finalLastMessage = '📷 Foto';
      }
    } else if (rawLastMessageType == '4' || rawLastMessageType == 'video') {
      if (isGenericMediaWord || finalLastMessage.isEmpty) {
        finalLastMessage = '🎬 Video';
      }
    } else if (rawLastMessageType == '16' ||
        rawLastMessageType == '17' ||
        rawLastMessageType == 'sticker') {
      if (isGenericMediaWord || finalLastMessage.isEmpty) {
        finalLastMessage = '🌟 Sticker';
      }
    } else if (rawLastMessageType == '5' ||
        rawLastMessageType == 'document' ||
        rawLastMessageType == 'file') {
      if (isGenericMediaWord || finalLastMessage.isEmpty) {
        finalLastMessage = '📄 Dokumen';
      }
    } else if (!finalLastMessage.startsWith('{') &&
        !finalLastMessage.startsWith('[')) {
      // Hanya jika pesan adalah teks nyata (bukan kata generik seperti 'Lampiran' atau 'Document'),
      // kita perbaiki tipe jika server nyangkut di tipe media
      if (!isGenericMediaWord && lower.isNotEmpty) {
        if (rawLastMessageType != '1') {
          rawLastMessageType = '1';
        }
      }
    }

    // FIX (Issue 4): Pesan edit/protocol/document(empty)/file kosong → tampilkan placeholder Inggris
    // alih-alih "📎 Lampiran" / fallback Indonesia.
    if (isUnsupportedWhatsAppContent(finalLastMessage)) {
      finalLastMessage = kUnsupportedWhatsAppLabel;
      rawLastMessageType = '1';
    }

    // Helper untuk mendeteksi apakah obrolan benar-benar Group atau Private (individu)
    bool resolveIsGroup() {
      final chNm =
          (getValue([
                    'ChNm',
                    'ChannelName',
                    'chnm',
                    'ChId',
                    'ch_id',
                    'Channel',
                  ])?.toString() ??
                  '')
              .trim()
              .toLowerCase();
      final idStr =
          (getValue(['Id', 'id', 'RoomId', 'room_id'])?.toString() ?? '')
              .trim()
              .toLowerCase();
      final contactStr =
          (getValue([
                    'CtRealId',
                    'ct_real_id',
                    'CtId',
                    'ContactId',
                    'IdLink',
                    'LinkId',
                    'LinkTmp',
                    'Link',
                    'CtIdExt',
                    'ExtId',
                    'IdExt',
                  ])?.toString() ??
                  '')
              .trim()
              .toLowerCase();
      final combined = '$chNm $idStr $contactStr';

      // 1. ATURAN PRIVATE CHAT WHATSAPP / IDENTIFIER PRIBADI:
      // Kontak WhatsApp personal (@s.whatsapp.net / @c.us) tidak pernah berupa grup.
      if (combined.contains('@s.whatsapp.net') || combined.contains('@c.us')) {
        return false;
      }

      // 2. PENANDA TIPE EKSPLISIT DARI API (RoomType, ConversationType, ChatType, Type):
      final typeVal =
          (getValue([
                    'RoomType',
                    'room_type',
                    'Roomtype',
                    'roomType',
                    'ConversationType',
                    'conversation_type',
                    'conversationType',
                    'ChatType',
                    'chat_type',
                    'Type',
                    'type',
                  ])?.toString() ??
                  '')
              .trim()
              .toLowerCase();
      if (typeVal == 'private' ||
          typeVal == 'personal' ||
          typeVal == 'user' ||
          typeVal == 'contact' ||
          typeVal == 'direct' ||
          typeVal == 'single' ||
          typeVal == 'individual') {
        return false;
      }
      if (typeVal == 'group' ||
          typeVal == 'grup' ||
          typeVal == 'groupchat' ||
          typeVal == 'channel') {
        return true;
      }
      final typeInt = int.tryParse(typeVal);
      if (typeInt != null) {
        if (typeInt == 1)
          return false; // 1 = Direct/Personal (sesuai kontrak To: 1 = Contact)
        if (typeInt == 2) return true; // 2 = Group
      }

      // 3. FLAG RESMI IsGrp / IsGroup / Chat DARI SERVER NOBOX (Chatrooms):
      // Jika server secara eksplisit mengembalikan 0 atau false, obrolan ini PASTI chat pribadi!
      final grpFlag = getValue([
        'IsGrp',
        'IsGroup',
        'is_group',
        'isGroup',
        'IsGroupChat',
      ]);
      if (grpFlag != null &&
          grpFlag.toString().trim().isNotEmpty &&
          grpFlag.toString().trim().toLowerCase() != 'null') {
        final strFlag = grpFlag.toString().trim().toLowerCase();
        if (strFlag == '1' || strFlag == 'true') return true;
        if (strFlag == '0' || strFlag == 'false') return false;
      }

      // 4. ATURAN GROUP WHATSAPP: Pada channel WhatsApp, JID Grup berakhiran / mengandung '@g.us' atau '@group'.
      if (combined.contains('@g.us') || combined.contains('@group')) {
        return true;
      }

      // 5. ATURAN TELEGRAM: Di Telegram, Grup selalu ber-ID negatif (awalan tanda minus '-').
      final isTelegram =
          chNm.contains('telegram') ||
          chNm.contains('tg') ||
          chNm == '2' ||
          combined.contains('telegram');
      final roomGrpIdVal =
          (json['GrpId'] ??
                  (json['Room'] is Map ? (json['Room'] as Map)['GrpId'] : null))
              ?.toString()
              .trim();
      if (isTelegram) {
        if (idStr.startsWith('-') ||
            contactStr.startsWith('-') ||
            (roomGrpIdVal != null && roomGrpIdVal.startsWith('-'))) {
          return true;
        }
      }

      // 6. VALIDASI LEVEL ROOM (Bukan dari Contact / ContactReal):
      // Di NoBox, room pribadi memiliki CtId / ContactId > 0 dan GrpId = 0/null.
      // Room grup memiliki GrpId > 0 dan CtId = 0/null.
      final roomCtId =
          json['CtId'] ??
          json['ContactId'] ??
          (json['Room'] is Map
              ? ((json['Room'] as Map)['CtId'] ??
                    (json['Room'] as Map)['ContactId'])
              : null);
      final rCtInt = roomCtId != null
          ? int.tryParse(roomCtId.toString().trim())
          : null;
      final rGrpInt = roomGrpIdVal != null ? int.tryParse(roomGrpIdVal) : null;

      if (rCtInt != null && rCtInt > 0 && (rGrpInt == null || rGrpInt == 0)) {
        return false;
      }

      if (rGrpInt != null && rGrpInt != 0 && (rCtInt == null || rCtInt == 0)) {
        return true;
      }

      // 7. Cek nama grup HANYA di level Room (bukan nama grup kategori kontak):
      final roomGrpName =
          (json['GroupNm'] ??
                  json['GroupName'] ??
                  (json['Room'] is Map
                      ? ((json['Room'] as Map)['GroupNm'] ??
                            (json['Room'] as Map)['GroupName'])
                      : null))
              ?.toString()
              .trim();
      if (roomGrpName != null &&
          roomGrpName.isNotEmpty &&
          roomGrpName != '0' &&
          roomGrpName.toLowerCase() != 'null' &&
          !roomGrpName.startsWith('{') &&
          (rCtInt == null || rCtInt == 0)) {
        return true;
      }

      return false;
    }

    bool isLastFromMe =
        parseFlagValue(getValue(['is_last_message_from_me', 'IsMeLast'])) ||
        getValue(['SdrMsg', 'sdr_msg', 'Sdr'])?.toString().toLowerCase() ==
            'me';

    int rawUc =
        int.tryParse(
          getValue([
                'Uc',
                'uc',
                'UC',
                'unread_count',
                'UnreadCount',
                'Unread',
                'unread',
                'UnreadMsg',
                'UnreadMsgs',
              ])?.toString() ??
              '',
        ) ??
        0;
    if (isLastFromMe) {
      rawUc = 0;
    }

    String resolveParticipantName() {
      const candidateKeys = [
        'CtRealNm',
        'CtNm',
        'Nm',
        'nm',
        'Ct',
        'Name',
        'FullName',
        'fullName',
        'ContactName',
        'contact_name',
        'LinkNm',
        'LinkName',
        'link_name',
        'pushName',
        'Title',
        'participant_email',
        'CtTmp',
        'LinkTmp',
        'CtIdExt',
        'ExtId',
        'IdExt',
        'GroupNm',
        'GroupName',
        'group_name',
        'Grp',
      ];
      String? firstAny;
      for (final k in candidateKeys) {
        final val = getValue([k])?.toString().trim();
        final lower = val?.toLowerCase();
        if (val != null &&
            val.isNotEmpty &&
            lower != 'null' &&
            lower != 'undefined') {
          firstAny ??= val;
          // Prioritaskan nama kontak asli dibandingkan nomor telepon mentah
          final isRawPhone = RegExp(r'^\+?[0-9\s\-()]+$').hasMatch(val);
          if (!isRawPhone) {
            return val;
          }
        }
      }
      return firstAny ?? 'Unknown';
    }

    final bool isResolvedGroup = resolveIsGroup();

    final conv = Conversation(
      id: getValue(['Id', 'id', 'RoomId', 'room_id'])?.toString() ?? '',
      // FIX: contactId harus HANYA berisi database ID (CtId, IdLink, LinkId), BUKAN phone number (ExtId) atau JID (IdAlias)
      // ExtId dan IdAlias adalah identitas di channel eksternal (WA/Telegram), bukan IdLink internal database
      contactId:
          getValue([
            'CtId',
            'IdLink',
            'LinkId',
            'IdContact',
            'ContactId',
          ])?.toString() ??
          '',
      participantEmail: resolveParticipantName(),
      lastMessage: finalLastMessage,
      lastMessageTime: getValue(['TimeMsg', 'In', 'last_message_time']) ?? '',
      unreadCount: rawUc,
      status: resolveStatus(json['St'] ?? getValue(['Status', 'status'])),
      agentName:
          getValue(['AssignedAgentName', 'AgentName', 'agent_name']) ?? '',
      tags: parsedTags,
      avatarUrl: _resolveAvatarUrl(json),
      lastMessageType: rawLastMessageType,
      channelName: _resolveChannelName(json),
      channelType: getValue(['ChNm', 'ChannelName', 'chnm'])?.toString() ?? '',
      isPinned:
          json['IsPin'] == 2 ||
          json['IsPin'] == '2' ||
          json['IsPin'] == true ||
          json['is_pinned'] == true,
      chId: getValue(['ChId', 'ch_id'])?.toString() ?? '',
      accountId:
          getValue([
            'IdAccount',
            'idAccount',
            'AccId',
            'acc_id',
            'AccountId',
            'accountId',
            'ChAccId',
            'ch_acc_id',
            'To',
            'to',
          ])?.toString() ??
          '',
      funnel: rawFnName,
      tagsIds: rawTagsIds,
      funnelId: rawFnId,
      isGroup: isResolvedGroup,
      isBlocked: json['CtIsBlock'] == 1 || json['CtIsBlock'] == true,
      isLastMessageFromMe: isLastFromMe,
      needReply: isLastFromMe
          ? false
          : (parseFlagValue(getValue(['NeedReply'])) ||
                parseFlagValue(getValue(['IsNeedReply'])) ||
                parseFlagValue(getValue(['isNeedReply']))),
      muteAiAgent: parseFlagValue(
        getValue([
          'IsMuteBot',
          'isMuteBot',
          'is_mute_bot',
          'MuteBot',
          'muteAiAgent',
        ]),
      ),
      ctRealId: getValue(['CtRealId', 'ct_real_id'])?.toString() ?? '',
      link:
          getValue([
            'IdLink',
            'LinkId',
            'CtId',
            'IdContact',
            'CtIdExt',
            'ExtId',
            'IdAlias',
            'LinkTmp',
            'LinkNm',
            'LinkName',
            'link_name',
            'Link',
          ])?.toString() ??
          '',
      campaign:
          getValue([
            'CmpNm',
            'CampaignNm',
            'CampaignName',
            'campaign_name',
            'Campaign',
          ])?.toString() ??
          '',
      deal:
          getValue(['DealNm', 'DealName', 'deal_name', 'Deal'])?.toString() ??
          '',
      // GroupName dan GroupId HANYA diisi jika percakapan ini benar-benar grup (bukan chat pribadi)
      groupName: isResolvedGroup
          ? () {
              final rawGrpNm =
                  (json['GroupNm'] ??
                          json['GroupName'] ??
                          (json['Room'] is Map
                              ? ((json['Room'] as Map)['GroupNm'] ??
                                    (json['Room'] as Map)['GroupName'])
                              : null))
                      ?.toString()
                      .trim() ??
                  '';
              final lowerGrpNm = rawGrpNm.toLowerCase();
              if (rawGrpNm.isNotEmpty &&
                  lowerGrpNm != 'null' &&
                  lowerGrpNm != 'undefined') {
                return rawGrpNm;
              }
              final fallbackName = resolveParticipantName();
              return fallbackName == 'Unknown' ? '' : fallbackName;
            }()
          : '',
      groupId: isResolvedGroup
          ? () {
              final g =
                  json['GrpId'] ??
                  json['GroupId'] ??
                  (json['Room'] is Map
                      ? ((json['Room'] as Map)['GrpId'] ??
                            (json['Room'] as Map)['GroupId'])
                      : null);
              final gStr = g?.toString().trim() ?? '';
              final gLower = gStr.toLowerCase();
              if (gStr.isNotEmpty &&
                  gStr != '0' &&
                  gLower != 'null' &&
                  gLower != 'undefined') {
                final gInt = int.tryParse(gStr);
                // FIX: Telegram group IDs adalah angka negatif (gInt != 0, bukan gInt > 0)
                if (gInt != null && gInt != 0) return gInt.toString();
                return gStr;
              }
              // Fallback untuk Telegram group: periksa apakah CtRealId atau RoomId merupakan ID negatif
              final ctReal =
                  (json['CtRealId'] ??
                          (json['Room'] is Map
                              ? (json['Room'] as Map)['CtRealId']
                              : null))
                      ?.toString()
                      .trim() ??
                  '';
              if (ctReal.startsWith('-')) return ctReal;
              final roomIdVal =
                  (json['Id'] ??
                          json['RoomId'] ??
                          (json['Room'] is Map
                              ? (json['Room'] as Map)['Id']
                              : null))
                      ?.toString()
                      .trim() ??
                  '';
              if (roomIdVal.startsWith('-')) return roomIdVal;
              return '';
            }()
          : '',
      sdrMsg: getValue(['SdrMsg', 'sdr_msg', 'Sdr'])?.toString().trim() ?? '',
      extId:
          getValue([
            'CtIdExt',
            'ExtId',
            'IdExt',
            'ct_id_ext',
            'ctIdExt',
          ])?.toString().trim() ??
          '',
      idExt: () {
        // IDEXT harus diambil secara ketat dari data Link (Chatlinkcontacts / LeadLinks), BUKAN dari data Contact.
        // 1. Cek dari objek Contact (Link pada Chatroom)
        if (json['Contact'] is Map) {
          final c = json['Contact'] as Map;
          final cIdExt = c['IdExt']?.toString().trim() ?? '';
          if (cIdExt.isNotEmpty && cIdExt != 'null') return cIdExt;
          final cExtId = c['ExtId']?.toString().trim() ?? '';
          if (cExtId.isNotEmpty && cExtId != 'null') return cExtId;
          final extraRaw = c['Extra'];
          if (extraRaw != null) {
            try {
              final extraMap = extraRaw is String
                  ? jsonDecode(extraRaw)
                  : extraRaw;
              if (extraMap is Map) {
                final ext =
                    (extraMap['ExtId'] ??
                            extraMap['Username'] ??
                            extraMap['Phone'])
                        ?.toString()
                        .trim() ??
                    '';
                if (ext.isNotEmpty && ext != 'null') return ext;
              }
            } catch (_) {}
          }
          final cLinkTmp = (c['LinkTmp'] ?? c['Link'])?.toString().trim() ?? '';
          if (cLinkTmp.isNotEmpty && cLinkTmp != 'null') return cLinkTmp;
        }
        // 2. Cek dari field Link pada level room (CtIdExt, IdExt, ExtId, LinkTmp)
        final rootExt =
            (json['CtIdExt'] ?? json['IdExt'] ?? json['ExtId'])
                ?.toString()
                .trim() ??
            '';
        if (rootExt.isNotEmpty && rootExt != 'null') return rootExt;
        final rootLink =
            (json['LinkTmp'] ?? json['Link'])?.toString().trim() ?? '';
        if (rootLink.isNotEmpty &&
            rootLink != 'null' &&
            !rootLink.startsWith('{') &&
            !rootLink.contains('default')) {
          return rootLink;
        }
        // JANGAN fallback ke nomor telepon kontak (ContactReal) jika tidak ada IDEXT dari Link!
        return '';
      }(),
      accountNoteCondition: getValue([
        'NoteCondition',
        'noteCondition',
        'Note_Condition',
        'note_condition',
      ])?.toString(),
    );

    // DEBUG: Accumulate raw API values for analysis
    final _dbgName =
        getValue(['CtRealNm', 'CtNm', 'Nm', 'nm', 'Ct', 'Name'])?.toString() ??
        '?';
    final _dbgIsMe = json['IsMe'];
    final _dbgLastIsMe = json['LastIsMe'];
    final _dbgSdrMsg = getValue(['SdrMsg', 'sdr_msg', 'Sdr']);
    final _dbgNeedReply = json['NeedReply'] ?? json['IsNeedReply'];
    final _dbgLastMsg = (conv.lastMessage.length > 20)
        ? conv.lastMessage.substring(0, 20)
        : conv.lastMessage;
    final line =
        'CONV [$_dbgName] IsMe=$_dbgIsMe(${_dbgIsMe.runtimeType}) LastIsMe=$_dbgLastIsMe SdrMsg=$_dbgSdrMsg NeedReply=$_dbgNeedReply => fromMe=${conv.isLastMessageFromMe} | msg=$_dbgLastMsg';
    _debugApiLog.add(line);
    if (_debugApiLog.length > 200) _debugApiLog.removeAt(0); // Keep last 200

    return conv;
  }

  // FITUR: Copy With (Duplikasi Object)
  // FUNGSI: Mengganti sebagian property dari object yang sudah ada tanpa merubah aslinya
  Conversation copyWith({
    String? id,
    String? contactId,
    String? participantEmail,
    String? lastMessage,
    String? lastMessageTime,
    int? unreadCount,
    String? status,
    String? agentName,
    List<String>? tags,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    String? lastMessageType,
    String? channelName,
    String? channelType,
    bool? isPinned,
    String? chId,
    String? funnel,
    String? tagsIds,
    String? funnelId,
    // FIX: isGroup harus ikut di-copy, supaya tidak ter-reset ke false
    bool? isGroup,
    bool? isBlocked,
    bool? isLastMessageFromMe,
    bool? needReply,
    bool? muteAiAgent,
    String? accountId,
    String? ctRealId,
    String? groupId,
    String? sdrMsg,
    String? link,
    String? campaign,
    String? deal,
    String? groupName,
    String? extId,
    String? idExt,
    String? accountNoteCondition,
  }) {
    return Conversation(
      id: id ?? this.id,
      contactId: contactId ?? this.contactId,
      participantEmail: participantEmail ?? this.participantEmail,
      lastMessage: lastMessage ?? this.lastMessage,
      lastMessageTime: lastMessageTime ?? this.lastMessageTime,
      unreadCount: unreadCount ?? this.unreadCount,
      status: status ?? this.status,
      agentName: agentName ?? this.agentName,
      tags: tags ?? this.tags,
      avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
      lastMessageType: lastMessageType ?? this.lastMessageType,
      channelName: channelName ?? this.channelName,
      channelType: channelType ?? this.channelType,
      isPinned: isPinned ?? this.isPinned,
      chId: chId ?? this.chId,
      funnel: funnel ?? this.funnel,
      tagsIds: tagsIds ?? this.tagsIds,
      funnelId: funnelId ?? this.funnelId,
      // FIX: Pastikan isGroup ikut dipertahankan saat copyWith dipanggil
      isGroup: isGroup ?? this.isGroup,
      isBlocked: isBlocked ?? this.isBlocked,
      isLastMessageFromMe: isLastMessageFromMe ?? this.isLastMessageFromMe,
      needReply: needReply ?? this.needReply,
      muteAiAgent: muteAiAgent ?? this.muteAiAgent,
      accountId: accountId ?? this.accountId,
      ctRealId: ctRealId ?? this.ctRealId,
      groupId: groupId ?? this.groupId,
      sdrMsg: sdrMsg ?? this.sdrMsg,
      link: link ?? this.link,
      campaign: campaign ?? this.campaign,
      deal: deal ?? this.deal,
      groupName: groupName ?? this.groupName,
      extId: extId ?? this.extId,
      idExt: idExt ?? this.idExt,
      accountNoteCondition: accountNoteCondition ?? this.accountNoteCondition,
    );
  }

  // FITUR: Resolve Avatar URL
  // FUNGSI: Menentukan sumber gambar profile (Avatar) prioritas tertinggi dari JSON
  static String? _resolveAvatarUrl(Map<String, dynamic> json) {
    // Coba beberapa field sumber avatar sesuai urutan prioritas.
    // PENTING: Kita harus mengecek satu per satu karena ?.toString() pada string
    // kosong "" mengembalikan "" (bukan null), yang akan memblokir fallback ??
    // dan mencegah penggunaan field selanjutnya seperti LinkImg.
    final candidates = [
      json['Photo'], // Field utama untuk avatar contact (dari DetailRoom/API)
      json['photo'],
      json['CtImg'], // Prioritas 2: Info Contact yang diupdate
      json['LinkImg'], // Prioritas 3: Link Image bawaan channel / grup (sering dipakai backend)
      json['GrpImg'], // Foto profil grup khusus
      json['GroupImg'],
      json['GroupPhoto'],
      json['Img'],
      json['img'],
      json['AvatarUrl'],
      json['avatar_url'],
      json['Avatar'],
      json['avatar'],
      json['ProfilePic'],
      json['profile_pic'],
      json['Picture'],
      json['picture'],
      json['Image'],
      json['image'],
    ];

    void addFromMap(dynamic m) {
      if (m is Map) {
        candidates.addAll([
          m['Photo'],
          m['photo'],
          m['CtImg'],
          m['LinkImg'],
          m['GrpImg'],
          m['GroupImg'],
          m['GroupPhoto'],
          m['Img'],
          m['img'],
          m['AvatarUrl'],
          m['avatar_url'],
          m['Avatar'],
          m['avatar'],
          m['ProfilePic'],
          m['profile_pic'],
          m['Picture'],
          m['picture'],
          m['Image'],
          m['image'],
        ]);
      }
    }

    void addFromJsonString(dynamic val) {
      if (val is String &&
          (val.trim().startsWith('{') || val.trim().startsWith('['))) {
        try {
          final decoded = jsonDecode(val.trim());
          if (decoded is Map) addFromMap(decoded);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map) addFromMap(item);
            }
          }
        } catch (_) {}
      }
    }

    addFromMap(json['Room']);
    addFromMap(json['room']);
    addFromMap(json['Contact']);
    addFromMap(json['contact']);
    addFromMap(json['ContactReal']);
    addFromMap(json['contact_real']);
    addFromMap(json['ContactLink']);
    addFromMap(json['contact_link']);
    addFromMap(json['Link']);
    addFromMap(json['link']);
    addFromMap(json['Grp']);
    addFromMap(json['grp']);
    addFromMap(json['Group']);
    addFromMap(json['group']);
    addFromMap(json['Ct']);
    addFromMap(json['ct']);
    addFromMap(json['Chat']);
    addFromMap(json['chat']);
    addFromJsonString(json['Extra']);
    addFromJsonString(json['extra']);
    if (json['Data'] is Map) {
      final d = json['Data'] as Map;
      addFromMap(d);
      addFromMap(d['Room']);
      addFromMap(d['room']);
      addFromMap(d['Contact']);
      addFromMap(d['contact']);
      addFromMap(d['ContactReal']);
      addFromMap(d['contact_real']);
      addFromMap(d['ContactLink']);
      addFromMap(d['contact_link']);
      addFromMap(d['Link']);
      addFromMap(d['link']);
      addFromMap(d['Grp']);
      addFromMap(d['grp']);
      addFromMap(d['Group']);
      addFromMap(d['group']);
      addFromMap(d['Ct']);
      addFromMap(d['ct']);
      addFromJsonString(d['Extra']);
      addFromJsonString(d['extra']);
    }

    String? raw;
    for (final val in candidates) {
      final extracted = _extractAvatarCandidate(val);
      if (extracted != null) {
        raw = extracted;
        break;
      }
    }

    if (raw == null) return null;

    // BINGO: C# Backend sering mereturn Windows path backslash (\) seperti "80404711\Contacts\xxx.jpg"
    // Ganti semua backslash menjadi forward slash agar URL valid
    String clean = raw.replaceAll('\\', '/');

    // Bersihkan duplikasi /upload/upload/ jika ada
    while (clean.contains('/upload/upload/')) {
      clean = clean.replaceAll('/upload/upload/', '/upload/');
    }
    while (clean.startsWith('upload/upload/')) {
      clean = clean.replaceFirst('upload/upload/', 'upload/');
    }
    while (clean.startsWith('/upload/upload/')) {
      clean = clean.replaceFirst('/upload/upload/', '/upload/');
    }

    // Protocol-relative
    if (clean.startsWith('//')) {
      return 'https:$clean';
    }

    // Jika sudah berupa URL penuh, gunakan apa adanya.
    // URL http NoBox di-upgrade ke https agar tidak diblokir cleartext Android.
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      final lower = clean.toLowerCase();
      if (lower.startsWith('http://') &&
          RegExp(
            r'^http://([a-z0-9-]+\.)*nobox\.ai/',
            caseSensitive: false,
          ).hasMatch(clean)) {
        return 'https://${clean.substring(7)}';
      }
      return clean;
    }

    // Path relatif yang diawali ~/ tetap relatif terhadap folder upload
    if (clean.startsWith('~/')) {
      clean = clean.substring(2);
    }

    // Domain tanpa protokol
    if (clean.toLowerCase().startsWith('id.nobox.ai/')) {
      return 'https://$clean';
    }

    // Bersihkan slash di depan jika ada
    while (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    clean = clean.replaceAll(RegExp(r'/{2,}'), '/');

    // Jika string dari server sudah mengandung path upload, jangan ditambahkan lagi
    if (clean.toLowerCase().startsWith('upload/')) {
      return 'https://id.nobox.ai/$clean';
    }

    // Path statis Serenity
    if (clean.toLowerCase().startsWith('content/') ||
        clean.toLowerCase().startsWith('assets/') ||
        clean.toLowerCase().startsWith('images/')) {
      return 'https://id.nobox.ai/$clean';
    }

    // Tambahkan awalan base upload URL untuk path relatif
    return 'https://id.nobox.ai/upload/$clean';
  }

  /// Ambil nilai avatar pertama yang valid dari String/Map/List.
  /// Backend kadang mengirim objek (mis. {Url: ...}) atau field kosong
  /// yang tidak boleh memblokir fallback ke field berikutnya.
  static String? _extractAvatarCandidate(dynamic value) {
    if (value == null) return null;

    if (value is Map) {
      const keys = [
        'Url',
        'url',
        'URL',
        'Path',
        'path',
        'Src',
        'src',
        'FileName',
        'filename',
        'Name',
        'name',
        'Photo',
        'photo',
        'Image',
        'image',
      ];
      for (final key in keys) {
        final extracted = _extractAvatarCandidate(value[key]);
        if (extracted != null) return extracted;
      }
      return null;
    }

    if (value is List) {
      for (final item in value) {
        final extracted = _extractAvatarCandidate(item);
        if (extracted != null) return extracted;
      }
      return null;
    }

    var str = value.toString().trim();
    while (str.length >= 2 &&
        ((str.startsWith('"') && str.endsWith('"')) ||
            (str.startsWith("'") && str.endsWith("'")))) {
      str = str.substring(1, str.length - 1).trim();
    }
    if (str.isEmpty) return null;

    final lower = str.toLowerCase();
    if (lower == 'null' ||
        lower == '0' ||
        lower == 'false' ||
        lower == '[]' ||
        lower == '{}' ||
        lower == '[object object]' ||
        lower == 'default' ||
        lower == 'default.png' ||
        lower == 'default.jpg' ||
        lower == '/default.png' ||
        lower == '/default.jpg' ||
        lower == 'upload/default.png' ||
        lower == 'upload/default.jpg' ||
        lower.startsWith('error:') ||
        str.startsWith('{') ||
        str.startsWith('[')) {
      return null;
    }
    return str;
  }

  // FITUR: Resolve Channel Name
  // FUNGSI: Menentukan nama channel yang dipakai (WhatsApp, IG, dll)
  static String _resolveChannelName(Map<String, dynamic> json) {
    final candidates = [
      json['AccNm'],
      json['ChNm'],
      json['ChAcc'],
      json['ChannelAccount'],
      json['accountName'],
      json['AccountName'],
      json['account_name'],
    ];
    for (final val in candidates) {
      if (val != null &&
          val.toString().isNotEmpty &&
          val.toString() != 'Not Found') {
        return val.toString();
      }
    }
    return '';
  }

  // FITUR: Konversi ke ChatModel
  // FUNGSI: Mapping dari tipe Conversation (API Nobox) ke tipe ChatModel (UI Presentation)
  ChatModel toChatModel() {
    return ChatModel(
      id: id,
      contactId: contactId,
      sender: participantEmail,
      lastMessage: lastMessage,
      time: lastMessageTime,
      unreadCount: unreadCount,
      status: status,
      agentName: agentName,
      tags: tags,
      avatarUrl: avatarUrl,
      lastMessageType: lastMessageType,
      channelName: channelName,
      channelType: channelType,
      isPinned: isPinned,
      chId: chId,
      funnel: funnel,
      isGroup: isGroup,
      isBlocked: isBlocked,
      isLastMessageFromMe: isLastMessageFromMe,
      needReply: needReply,
      muteAiAgent: muteAiAgent,
      accountId: accountId,
      ctRealId: ctRealId,
      link: link,
      campaign: campaign,
      deal: deal,
      groupName: isGroup ? groupName : '',
      groupId: isGroup ? groupId : '',
      sdrMsg: sdrMsg,
      extId: extId,
      idExt: idExt.isNotEmpty ? idExt : extId,
      accountNoteCondition: accountNoteCondition,
      isArchived: status.toLowerCase() == 'archived' || status == '4',
    );
  }
}
