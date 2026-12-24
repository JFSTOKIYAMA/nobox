import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';
import 'package:nobox_chat_basic/core/services/forward_message_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (MethodCall call) async => null,
        );
  });

  group('ForwardMessageHelper Attachment & Target Resolution', () {
    test(
      'normalizeServerAttachmentPath membersihkan URL upload dan query token',
      () {
        expect(
          ForwardMessageHelper.normalizeServerAttachmentPath(
            'https://id.nobox.ai/upload/temporary/video_123.mp4?token=abc',
          ),
          'temporary/video_123.mp4',
        );
        expect(
          ForwardMessageHelper.normalizeServerAttachmentPath(
            'upload/temporary/doc_1.pdf?v=2',
          ),
          'temporary/doc_1.pdf',
        );
        expect(
          ForwardMessageHelper.normalizeServerAttachmentPath(
            'photo_99.jpg',
          ),
          'temporary/photo_99.jpg',
        );
      },
    );

    test(
      'buildAttachmentJson menghasilkan metadata valid untuk Foto, Video, Dokumen, dan Voice',
      () {
        final videoMsg = Message(
          id: '1',
          content: '🎥 Video',
          isMe: true,
          time: '10:00',
          messageType: MessageType.video,
          videoUrl: 'https://id.nobox.ai/upload/temporary/clip.mp4?auth=123',
        );
        final videoJson = jsonDecode(
          ForwardMessageHelper.buildAttachmentJson(videoMsg)!,
        ) as List<dynamic>;
        expect(videoJson.first['Filename'], 'temporary/clip.mp4');
        expect(videoJson.first['IsVideo'], isTrue);
        expect(videoJson.first['MimeType'], 'video/mp4');

        final voiceMsg = Message(
          id: '2',
          content: '🎤 Pesan Suara',
          isMe: true,
          time: '10:01',
          messageType: MessageType.voice,
          audioPath: 'https://id.nobox.ai/upload/temporary/vn.mp3?x=1',
        );
        final voiceJson = jsonDecode(
          ForwardMessageHelper.buildAttachmentJson(voiceMsg)!,
        ) as List<dynamic>;
        expect(voiceJson.first['Filename'], 'temporary/vn.mp3');
        expect(voiceJson.first['Ptt'], isTrue);

        final docMsg = Message(
          id: '3',
          content: '',
          isMe: true,
          time: '10:02',
          messageType: MessageType.document,
          documentUrl: 'https://id.nobox.ai/upload/temporary/kontrak.pdf',
          documentName: 'Kontrak_2026.pdf',
        );
        final docJson = jsonDecode(
          ForwardMessageHelper.buildAttachmentJson(docMsg)!,
        ) as List<dynamic>;
        expect(docJson.first['Filename'], 'temporary/kontrak.pdf');
        expect(docJson.first['OriginalName'], 'Kontrak_2026.pdf');
      },
    );

    test(
      'resolveTargetAccountId memprioritaskan accountId target bukan room asal',
      () {
        final target = ChatModel(
          id: 'room-target',
          sender: 'Budi',
          lastMessage: '',
          time: '',
          accountId: '202',
        );
        expect(
          ForwardMessageHelper.resolveTargetAccountId(target, '101'),
          '202',
        );

        final targetNoAcc = ChatModel(
          id: 'room-target-2',
          sender: 'Siti',
          lastMessage: '',
          time: '',
          accountId: '0',
        );
        expect(
          ForwardMessageHelper.resolveTargetAccountId(targetNoAcc, '101'),
          '101',
        );
      },
    );

    test(
      'syncForwardedLastMessage memperbarui Inbox tujuan secara realtime sesuai tipe media',
      () {
        final provider = ChatProvider();
        final target = ChatModel(
          id: 'room-fwd-1',
          sender: 'Target User',
          lastMessage: 'Lama',
          time: '2026-12-23T08:00:00Z',
        );
        provider.seedChatsForTest([target]);

        ForwardMessageHelper.syncForwardedLastMessage(
          provider,
          target,
          Message(
            id: 'm-vid',
            content: '',
            isMe: true,
            time: '10:00',
            messageType: MessageType.video,
          ),
        );

        final updated = provider.chats.firstWhere((c) => c.id == 'room-fwd-1');
        expect(updated.lastMessage, '🎥 Video');
        expect(updated.lastMessageType, '4');
        expect(updated.isLastMessageFromMe, isTrue);
      },
    );
  });
}
