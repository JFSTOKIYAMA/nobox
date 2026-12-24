import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/conversation.dart';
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

  group('Normalisasi nomor, ID validation & EntityId extraction', () {
    test('normalizePhoneForLink menyamakan 08... dan 628... untuk WhatsApp', () {
      expect(
        ChatService.normalizePhoneForLink('08123456789'),
        '628123456789',
      );
      expect(
        ChatService.normalizePhoneForLink('+62 812-3456-789'),
        '628123456789',
      );
      expect(
        ChatService.normalizePhoneForLink('8123456789'),
        '628123456789',
      );
      expect(
        ChatService.normalizePhoneForLink('@username_tg', isWhatsApp: false),
        '@username_tg',
      );
    });

    test('isBlankOrZeroOrInvalidId mendeteksi 0, null, undefined, dan string kosong', () {
      expect(ChatService.isBlankOrZeroOrInvalidId(null), isTrue);
      expect(ChatService.isBlankOrZeroOrInvalidId(''), isTrue);
      expect(ChatService.isBlankOrZeroOrInvalidId(0), isTrue);
      expect(ChatService.isBlankOrZeroOrInvalidId('0'), isTrue);
      expect(ChatService.isBlankOrZeroOrInvalidId('null'), isTrue);
      expect(ChatService.isBlankOrZeroOrInvalidId('undefined'), isTrue);
      expect(ChatService.isBlankOrZeroOrInvalidId(987654321), isFalse);
      expect(ChatService.isBlankOrZeroOrInvalidId('987654321'), isFalse);
    });

    test('extractEntityId membaca ContactId permanen dari berbagai format response', () {
      expect(ChatService.extractEntityId({'EntityId': 987654321}), 987654321);
      expect(
        ChatService.extractEntityId({
          'Data': {'EntityId': '123456789'},
        }),
        123456789,
      );
    });
  });

  group('Relasi Contact, Link, IDExt & Refresh Nobox AI', () {
    test('Skenario 2: Conversation.fromJson memetakan Contact, Link, dan IDExt konsisten setelah refresh', () {
      final refreshed = Conversation.fromJson({
        'Id': '5001',
        'CtId': '555666', // LinkId (Chatlinkcontacts.Id)
        'Ct': 'Budi Test', // Link Name
        'CtRealId': '987654321', // Contact.Id
        'CtRealNm': 'Budi Test', // Contact.Name
        'CtIdExt': '628123456789', // IDExt
        'ChId': 1,
        'AccId': 101,
        'IsGrp': 0,
      }).toChatModel();

      expect(refreshed.id, '5001');
      expect(refreshed.contactId, '555666');
      expect(refreshed.ctRealId, '987654321');
      expect(refreshed.effectiveIdExt, '628123456789');
      expect(refreshed.sender, 'Budi Test');
      expect(refreshed.isGroupChat, isFalse);
    });

    test('Skenario 3 & 4: Payload CreateRoom memakai Link (To: 2) jika sudah ada atau Manual (To: 3) jika baru', () {
      // Sudah memiliki Link -> To: 2
      final withExistingLink = ChatService.buildCreateRoomPayload(
        accountId: 101,
        channelId: 1,
        linkId: 555666,
        isGroup: false,
        toType: 2,
      );
      expect(withExistingLink['To'], 2);
      expect(withExistingLink['LinkId'], 555666);
      expect(withExistingLink['Chat'], 0);

      // Belum memiliki Link -> To: 3 (nomor ternormalisasi)
      final newManual = ChatService.buildCreateRoomPayload(
        accountId: 101,
        channelId: 1,
        manualNumber: ChatService.normalizePhoneForLink('08123456789'),
        isGroup: false,
        toType: 3,
      );
      expect(newManual['To'], 3);
      expect(newManual['Manual'], '628123456789');
      expect(newManual['Chat'], 0);
    });

    test('Skenario 5: Isolasi kontak dengan nomor sama pada tenant berbeda', () async {
      final provider = ChatProvider();

      await provider.switchTenantContext('1001');
      provider.seedChatsForTest([
        Conversation.fromJson({
          'Id': '7001',
          'CtId': '111001',
          'CtRealId': '222001',
          'CtRealNm': 'Kontak Tenant 1',
          'CtIdExt': '628123456789',
          'AccId': 101,
          'ChId': 1,
        }).toChatModel(),
      ]);
      expect(provider.chats.first.sender, 'Kontak Tenant 1');
      expect(provider.chats.first.accountId, '101');

      await provider.switchTenantContext('2002');
      expect(provider.chats, isEmpty);
      provider.seedChatsForTest([
        Conversation.fromJson({
          'Id': '8001',
          'CtId': '111002',
          'CtRealId': '222002',
          'CtRealNm': 'Kontak Tenant 2',
          'CtIdExt': '628123456789',
          'AccId': 202,
          'ChId': 1,
        }).toChatModel(),
      ]);
      expect(provider.chats.first.sender, 'Kontak Tenant 2');
      expect(provider.chats.first.accountId, '202');
      expect(provider.chats.first.ctRealId, '222002');
    });

    test('Skenario 6: Pengiriman pesan setelah simpan kontak menggunakan ExtId & AccountIds yang benar', () {
      final sendPayload = ChatService.buildSendMessagePayload(
        bodyType: 1,
        channelId: 1,
        accountIds: '101',
        body: 'Halo Budi',
        extId: '628123456789',
      );
      expect(sendPayload, {
        'BodyType': 1,
        'ChannelId': 1,
        'ExtId': '628123456789',
        'AccountIds': '101',
        'Body': 'Halo Budi',
        'Attachment': '[]',
      });
    });
  });
}
