import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/app_config.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';
import 'package:nobox_chat_basic/core/services/chat_service.dart';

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

  group('Endpoint & Payload POST /Inbox/Send', () {
    test('Endpoint mengarah ke Inbox/Send', () {
      expect(AppConfig.inboxSendEndpoint, 'Inbox/Send');
      expect(AppConfig.sendMessageEndpoint, 'Inbox/Send');
    });

    test('Pesan teks biasa mengirim BodyType=1 dan Attachment="[]"', () {
      const textBody = 'Halo, ada yang bisa dibantu? 😊\nBaris 2  spasi';
      final payload = ChatService.buildSendMessagePayload(
        bodyType: 1,
        channelId: 1,
        accountIds: '101',
        body: textBody,
        extId: '628123456789',
      );

      expect(payload, {
        'BodyType': 1,
        'ChannelId': 1,
        'ExtId': '628123456789',
        'AccountIds': '101',
        'Body': textBody,
        'Attachment': '[]',
      });
      expect(payload['AccountIds'], isA<String>());
      expect(payload['ChannelId'], isA<int>());
      expect(payload['BodyType'], isA<int>());
    });

    test('Pesan attachment/media mempertahankan BodyType & Attachment JSON', () {
      final imageAttachment = jsonEncode([
        {'Filename': 'foto.jpg', 'OriginalName': 'foto.jpg'},
      ]);
      final imgPayload = ChatService.buildSendMessagePayload(
        bodyType: 3,
        channelId: 1,
        accountIds: '101',
        body: 'Lihat gambar ini',
        attachment: imageAttachment,
        extId: '628123456789',
      );
      expect(imgPayload['BodyType'], 3);
      expect(imgPayload['Attachment'], imageAttachment);

      final docAttachment = jsonEncode([
        {'Filename': 'invoice.pdf', 'OriginalName': 'invoice.pdf'},
      ]);
      final docPayload = ChatService.buildSendMessagePayload(
        bodyType: 5,
        channelId: 1561,
        accountIds: '202',
        body: '',
        attachment: docAttachment,
        extId: '628987654321',
      );
      expect(docPayload['BodyType'], 5);
      expect(docPayload['ChannelId'], 1561);
      expect(docPayload['Attachment'], docAttachment);
    });

    test('Multi-channel dan multi-tenant menggunakan ChannelId, AccountIds, ExtId masing-masing', () {
      final waPayload = ChatService.buildSendMessagePayload(
        bodyType: 1,
        channelId: 1561,
        accountIds: '301',
        body: 'Pesan WA Cloud',
        extId: '628111222333',
      );
      final tgPayload = ChatService.buildSendMessagePayload(
        bodyType: 1,
        channelId: 2,
        accountIds: '402',
        body: 'Pesan Telegram',
        extId: '{"ExtId":"99887766"}',
      );

      expect(waPayload['ChannelId'], 1561);
      expect(waPayload['AccountIds'], '301');
      expect(waPayload['ExtId'], '628111222333');

      expect(tgPayload['ChannelId'], 2);
      expect(tgPayload['AccountIds'], '402');
      expect(tgPayload['ExtId'], '{"ExtId":"99887766"}');
    });
  });

  group('Realtime Inbox sync & multi-tenant pada kirim pesan', () {
    test('updateLocalLastMessage memperbarui preview Inbox tanpa duplikasi dan terisolasi per tenant', () async {
      final provider = ChatProvider();
      await provider.switchTenantContext('1001');

      provider.seedChatsForTest([
        ChatModel(
          id: 'room-1',
          contactId: '11',
          sender: 'Pelanggan A',
          lastMessage: 'Pesan lama',
          time: '2026-12-21T08:00:00Z',
          accountId: '101',
          chId: '1',
        ),
      ]);

      provider.updateLocalLastMessage(
        'room-1',
        'Halo, ada yang bisa dibantu?',
        isFromMe: true,
      );
      provider.recordRecentSentMessage('room-1', 'Halo, ada yang bisa dibantu?');

      expect(provider.chats.length, 1);
      expect(provider.chats.first.lastMessage, 'Halo, ada yang bisa dibantu?');
      expect(provider.chats.first.isLastMessageFromMe, isTrue);
      expect(
        provider.isRecentMessageFromMe('room-1', 'Halo, ada yang bisa dibantu?'),
        isTrue,
      );

      // Pindah tenant membersihkan data dan recent sent messages tenant lama
      await provider.switchTenantContext('2002');
      expect(provider.chats, isEmpty);
      expect(
        provider.isRecentMessageFromMe('room-1', 'Halo, ada yang bisa dibantu?'),
        isFalse,
      );
    });
  });

  group('Message.fromJson parsing & rendering (Teks vs Attachment)', () {
    test('Pesan teks biasa dengan Attachment="[]" / File="[]" / "{}" tetap MessageType.text', () {
      final cases = <Map<String, dynamic>>[
        {
          'Id': '1001',
          'BodyType': 1,
          'Msg': 'Halo, ada yang bisa dibantu?',
          'Attachment': '[]',
          'SdrMsg': 'me',
        },
        {
          'Id': '1002',
          'Type': 1,
          'Msg': 'Tes pesan teks kedua',
          'File': '[]',
          'Files': '[]',
          'SdrMsg': 'me',
        },
        {
          'Id': '1003',
          'Type': 1,
          'Msg': 'Tes pesan teks ketiga',
          'Attachment': '{}',
          'File': <String, dynamic>{},
          'Files': <dynamic>[],
          'SdrMsg': 'me',
        },
        {
          'Id': '1004',
          'Type': 1,
          'Msg': 'Tes map kosong tanpa path',
          'File': {'Note': 'no file here'},
          'SdrMsg': 'me',
        },
      ];

      for (final raw in cases) {
        final msg = Message.fromJson(raw, 'me');
        expect(msg.messageType, MessageType.text, reason: 'Failed for ${raw['Id']}');
        expect(msg.documentUrl, isNull, reason: 'Failed for ${raw['Id']}');
        expect(msg.documentName, isNull, reason: 'Failed for ${raw['Id']}');
        expect(msg.content, raw['Msg']);
      }
    });

    test('Pesan gambar (BodyType=3) dan dokumen (BodyType=5) dengan metadata valid tetap terdeteksi benar', () {
      final imgMsg = Message.fromJson({
        'Id': '2001',
        'Type': 3,
        'Msg': 'Ini foto produk',
        'Files': jsonEncode([
          {'Filename': 'produk.jpg', 'OriginalName': 'produk.jpg'},
        ]),
        'SdrMsg': 'me',
      }, 'me');
      expect(imgMsg.messageType, MessageType.image);
      expect(imgMsg.imageUrl, 'https://id.nobox.ai/upload/produk.jpg');

      final docMsg = Message.fromJson({
        'Id': '2002',
        'Type': 5,
        'Msg': '',
        'Attachment': jsonEncode([
          {'Filename': 'invoice_123.pdf', 'OriginalName': 'invoice_123.pdf'},
        ]),
        'SdrMsg': 'me',
      }, 'me');
      expect(docMsg.messageType, MessageType.document);
      expect(docMsg.documentName, 'invoice_123.pdf');
      expect(docMsg.documentUrl, 'https://id.nobox.ai/upload/invoice_123.pdf');
    });
  });

  group('Group Conversation send validation', () {
    test('sendMessageViaSignalR menolak grup dengan groupId kosong/tidak valid tanpa fallback ke kontak', () async {
      final provider = ChatProvider();
      final brokenGroupChat = ChatModel(
        id: '90001',
        contactId: '628111222333',
        link: '628111222333',
        sender: 'Grup Rusak',
        lastMessage: '',
        time: '2026-12-24T08:00:00Z',
        isGroup: true,
        groupId: '',
        groupName: 'Grup Rusak',
        accountId: '101',
        chId: '1',
      );

      final result = await provider.sendMessageViaSignalR(
        chat: brokenGroupChat,
        type: '1',
        msg: 'Halo grup',
      );

      expect(result, 'GroupId is empty or invalid');
    });
  });
}
