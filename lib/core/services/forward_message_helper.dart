import 'dart:convert';
import 'dart:io';
import '../app_config.dart';
import '../model/message.dart';
import '../model/message_request.dart';
import '../providers/chat_provider.dart';
import 'chat_service.dart';
import 'share_service.dart';

class ForwardResult {
  final bool success;
  final String? errorMessage;

  const ForwardResult({required this.success, this.errorMessage});
}

/// Helper terpusat untuk meneruskan pesan (teks, foto, video, dokumen, voice)
/// secara reliabel via SignalR + fallback REST API / upload ulang file lokal.
class ForwardMessageHelper {
  /// Menormalkan URL/path media menjadi path relatif server yang bersih (tanpa query string).
  static String normalizeServerAttachmentPath(
    String rawUrl, {
    String? fallbackFileName,
  }) {
    var clean = rawUrl.trim();
    if (clean.isEmpty) {
      return fallbackFileName != null && fallbackFileName.isNotEmpty
          ? 'temporary/$fallbackFileName'
          : '';
    }

    final qIdx = clean.indexOf('?');
    if (qIdx != -1) clean = clean.substring(0, qIdx);
    final hIdx = clean.indexOf('#');
    if (hIdx != -1) clean = clean.substring(0, hIdx);

    clean = clean.replaceAll('\\', '/');

    if (clean.startsWith(AppConfig.uploadUrl)) {
      clean = clean.substring(AppConfig.uploadUrl.length);
    } else if (clean.startsWith(AppConfig.baseUrl)) {
      clean = clean.substring(AppConfig.baseUrl.length);
    } else if (clean.startsWith('http://') || clean.startsWith('https://')) {
      final uri = Uri.tryParse(clean);
      if (uri != null && uri.path.isNotEmpty) {
        clean = uri.path;
      }
    }

    while (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    if (clean.startsWith('upload/')) {
      clean = clean.substring('upload/'.length);
    }

    if (clean.isEmpty && fallbackFileName != null && fallbackFileName.isNotEmpty) {
      return 'temporary/$fallbackFileName';
    }
    if (!clean.contains('/') && !clean.startsWith('temporary/')) {
      return 'temporary/$clean';
    }
    return clean;
  }

  /// Menentukan apakah teks konten hanya merupakan placeholder UI media.
  static bool isMediaPlaceholderText(String text, MessageType type) {
    final t = text.trim();
    if (t.isEmpty) return true;
    if (type == MessageType.image && t == '📷 Photo') return true;
    if (type == MessageType.video && t == '🎥 Video') return true;
    if (type == MessageType.voice &&
        (t == '🎤 Pesan Suara' || t == '🎤 Voice Note')) {
      return true;
    }
    return false;
  }

  /// Membangun JSON attachment untuk SignalR / REST `Inbox/Send`.
  static String? buildAttachmentJson(Message message) {
    if (message.messageType == MessageType.text) return null;

    final rawUrl =
        message.imageUrl ??
        message.imagePath ??
        message.videoUrl ??
        message.documentUrl ??
        message.audioPath ??
        '';
    final cleanNoQuery = rawUrl.split('?').first.split('#').first;
    var filename = cleanNoQuery.isNotEmpty
        ? cleanNoQuery.split('/').last.split('\\').last
        : '';
    if (filename.isEmpty) {
      switch (message.messageType) {
        case MessageType.image:
          filename = 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
          break;
        case MessageType.video:
          filename = 'video_${DateTime.now().millisecondsSinceEpoch}.mp4';
          break;
        case MessageType.voice:
          filename = 'voice_${DateTime.now().millisecondsSinceEpoch}.mp3';
          break;
        default:
          filename =
              message.documentName ??
              'file_${DateTime.now().millisecondsSinceEpoch}';
          break;
      }
    }

    final originalName =
        (message.documentName != null && message.documentName!.isNotEmpty)
        ? message.documentName!
        : filename;
    final serverPath = normalizeServerAttachmentPath(
      rawUrl,
      fallbackFileName: filename,
    );

    final fileObj = <String, dynamic>{
      'OriginalName': originalName,
      'Filename': serverPath,
    };

    if (message.messageType == MessageType.image) {
      fileObj['MimeType'] = 'image/jpeg';
      fileObj['mimetype'] = 'image/jpeg';
      fileObj['IsImage'] = true;
    } else if (message.messageType == MessageType.video) {
      fileObj['MimeType'] = 'video/mp4';
      fileObj['mimetype'] = 'video/mp4';
      fileObj['IsVideo'] = true;
    } else if (message.messageType == MessageType.voice) {
      fileObj['MimeType'] = 'audio/mpeg';
      fileObj['mimetype'] = 'audio/mpeg';
      fileObj['Ptt'] = true;
    }

    return jsonEncode([fileObj]);
  }

  /// Resolusi `accountId` milik [target] (jangan menimpa dengan accountId room asal).
  static String resolveTargetAccountId(
    ChatModel target,
    String fallbackAccountId,
  ) {
    final acc = target.accountId.trim();
    if (acc.isNotEmpty && acc != '0' && acc.toLowerCase() != 'null') {
      return acc;
    }
    return fallbackAccountId;
  }

  static int bodyTypeForMessage(MessageType type) {
    switch (type) {
      case MessageType.voice:
        return 2;
      case MessageType.image:
        return 3;
      case MessageType.video:
        return 4;
      case MessageType.document:
        return 5;
      case MessageType.sticker:
        return 16;
      case MessageType.text:
        return 1;
    }
  }

  static Future<ForwardResult> forwardSingleMessage({
    required Message message,
    required ChatModel target,
    required ChatProvider chatProvider,
    required ChatService chatService,
    required String fallbackAccountId,
  }) async {
    final isGrp =
        target.isGroup ||
        (target.groupId.isNotEmpty && target.groupId != '0');
    final targetAccountId = resolveTargetAccountId(target, fallbackAccountId);
    final receiver = target.id.isNotEmpty && target.id != '0'
        ? target.id
        : target.contactId;
    final bodyType = bodyTypeForMessage(message.messageType);
    final captionOrBody =
        (message.messageType != MessageType.text &&
            isMediaPlaceholderText(message.content, message.messageType))
        ? ''
        : message.content;

    String? lastError;

    // 1. Untuk media (Foto/Video/Dokumen/Voice), prioritaskan upload file lokal jika tersedia
    // agar mendapat path temporary/... segar yang valid di akun/channel tujuan.
    if (message.messageType != MessageType.text) {
      final rawUrl =
          message.imageUrl ??
          message.imagePath ??
          message.videoUrl ??
          message.documentUrl ??
          message.audioPath;

      String? localPath;
      if (rawUrl != null && rawUrl.isNotEmpty) {
        if (File(rawUrl).existsSync()) {
          localPath = rawUrl;
        } else {
          localPath = await ShareService.getLocalFilePath(rawUrl);
        }
      }

      if (localPath != null && await File(localPath).exists()) {
        final rawClean = (rawUrl ?? localPath).split('?').first.split('#').first;
        var customName = message.documentName?.isNotEmpty == true
            ? message.documentName!
            : rawClean.split('/').last.split('\\').last;
        if (customName.isEmpty) {
          customName = localPath.split('/').last.split('\\').last;
        }

        final mediaResp = await chatService.sendImageMessage(
          receiver,
          localPath,
          accountId: targetAccountId,
          channelId: target.chId.isNotEmpty ? target.chId : '1',
          contactId: isGrp
              ? null
              : (target.contactId.isNotEmpty ? target.contactId : target.link),
          link: target.link,
          groupId: isGrp ? target.groupId : null,
          caption: captionOrBody.isNotEmpty ? captionOrBody : null,
          customFileName: customName.isNotEmpty ? customName : null,
        );
        if (!mediaResp.isError) {
          return const ForwardResult(success: true);
        }
        lastError = mediaResp.error;
      }
    }

    final attachmentStr = buildAttachmentJson(message);

    // 2. Coba kirim via SignalR (realtime)
    final signalRError = await chatProvider.sendMessageViaSignalR(
      chat: target,
      type: bodyType.toString(),
      msg: captionOrBody,
      fileJson: attachmentStr,
    );
    if (signalRError == null) {
      return const ForwardResult(success: true);
    }
    lastError = signalRError;

    // 3. Fallback ke REST API /Inbox/Send dengan targetAccountId yang benar
    try {
      final isTelegram =
          target.chId == '2' ||
          target.channelType.toLowerCase().contains('telegram') ||
          target.channelName.toLowerCase().contains('telegram');
      final restResp = await chatService.sendMessage(
        MessageRequest(
          receiver: receiver,
          content: captionOrBody,
          accountId: targetAccountId,
          contactId: isGrp
              ? null
              : (target.contactId.isNotEmpty ? target.contactId : target.link),
          extId: isGrp
              ? null
              : (target.extId.isNotEmpty ? target.extId : target.ctRealId),
          channelId: target.chId,
          groupId: isGrp ? target.groupId : null,
          bodyType: bodyType,
          attachment: attachmentStr,
          isTelegram: isTelegram,
        ),
      );
      if (!restResp.isError) {
        return const ForwardResult(success: true);
      }
      lastError = restResp.error ?? lastError;
    } catch (e) {
      lastError = e.toString();
    }

    return ForwardResult(success: false, errorMessage: lastError);
  }

  /// Memperbarui preview pesan terakhir di daftar chat tujuan secara realtime.
  static void syncForwardedLastMessage(
    ChatProvider chatProvider,
    ChatModel target,
    Message lastMessage,
  ) {
    final bodyType = bodyTypeForMessage(lastMessage.messageType);
    String displayContent = lastMessage.content;
    if (lastMessage.messageType == MessageType.image) {
      displayContent = '📷 Photo';
    } else if (lastMessage.messageType == MessageType.video) {
      displayContent = '🎥 Video';
    } else if (lastMessage.messageType == MessageType.voice) {
      displayContent = '🎤 Pesan Suara';
    } else if (lastMessage.messageType == MessageType.document) {
      displayContent = '📄 ${lastMessage.documentName ?? 'Dokumen'}';
    }

    chatProvider.updateLocalLastMessage(
      target.id,
      displayContent,
      lastMessageType: bodyType.toString(),
      isFromMe: true,
      updateTimeAndPosition: true,
    );
  }
}
