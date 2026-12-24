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

  group('Endpoint & Payload POST /Inbox/CreateNewRoom', () {
    test('Endpoint mengarah ke Inbox/CreateNewRoom', () {
      expect(AppConfig.createNewRoomEndpoint, 'Inbox/CreateNewRoom');
    });

    test('To: 1 (Kontak terdaftar) sesuai spesifikasi backend', () {
      final payload = ChatService.buildCreateRoomPayload(
        accountId: 101,
        channelId: 1,
        contactId: 123456789,
        linkId: 999, // harus diabaikan menjadi 0 untuk To: 1
        manualNumber: '628123456789', // harus tidak dikirim untuk To: 1
        isGroup: false,
        toType: 1,
      );

      expect(payload, {
        'AccId': 101,
        'ChId': 1,
        'LinkId': 0,
        'GrpId': 0,
        'Chat': 0,
        'CtId': 123456789,
        'To': 1,
      });
    });

    test('To: 2 (Link) sesuai spesifikasi backend', () {
      final payload = ChatService.buildCreateRoomPayload(
        accountId: 101,
        channelId: 1561,
        contactId: 123456789, // harus diabaikan menjadi 0 untuk To: 2
        linkId: 987654321,
        isGroup: false,
        toType: 2,
      );

      expect(payload, {
        'AccId': 101,
        'ChId': 1561,
        'LinkId': 987654321,
        'GrpId': 0,
        'Chat': 0,
        'CtId': 0,
        'To': 2,
      });
    });

    test('To: 3 (Nomor manual) sesuai spesifikasi backend', () {
      final payload = ChatService.buildCreateRoomPayload(
        accountId: 101,
        channelId: 1,
        contactId: 123, // harus 0 untuk To: 3
        linkId: 456, // harus 0 untuk To: 3
        manualNumber: ' 628123456789 ',
        isGroup: false,
        toType: 3,
      );

      expect(payload, {
        'AccId': 101,
        'ChId': 1,
        'LinkId': 0,
        'GrpId': 0,
        'Chat': 0,
        'CtId': 0,
        'Manual': '628123456789',
        'To': 3,
      });
    });

    test('Grup (isGroup: true) tetap menggunakan mekanisme grup', () {
      final payload = ChatService.buildCreateRoomPayload(
        accountId: 101,
        channelId: 1,
        groupId: 777888,
        isGroup: true,
        toType: 3,
      );

      expect(payload, {
        'AccId': 101,
        'ChId': 1,
        'LinkId': 0,
        'GrpId': 777888,
        'Chat': 1,
        'CtId': 0,
        'Manual': '',
        'To': 3,
      });
    });
  });

  group(
    'Ikon personal vs grup, Inbox realtime, anti-duplikasi & multi-tenant',
    () {
      test(
        'Percakapan individu selalu memiliki isGroupChat == false dan muncul di Inbox',
        () {
          final provider = ChatProvider();

          final personalFromContact = ChatModel(
            id: '9001',
            contactId: '123456789',
            sender: 'Budi',
            lastMessage: '',
            time: '2026-12-21T08:00:00Z',
            isGroup: false,
            accountId: '101',
            chId: '1',
          );
          final personalFromLink = ChatModel(
            id: '9002',
            contactId: '',
            link: '987654321',
            sender: 'Link Contact',
            lastMessage: '',
            time: '2026-12-21T08:01:00Z',
            isGroup: false,
            accountId: '101',
            chId: '1561',
          );
          final personalFromManual = ChatModel(
            id: '9003',
            contactId: '',
            ctRealId: '628123456789',
            sender: '628123456789',
            lastMessage: '',
            time: '2026-12-21T08:02:00Z',
            isGroup: false,
            accountId: '101',
            chId: '1',
          );
          final groupChat = ChatModel(
            id: '9004',
            sender: 'Grup Tim',
            lastMessage: '',
            time: '2026-12-21T08:03:00Z',
            isGroup: true,
            groupId: '777888',
            groupName: 'Grup Tim',
            accountId: '101',
            chId: '1',
          );

          expect(personalFromContact.isGroupChat, isFalse);
          expect(personalFromLink.isGroupChat, isFalse);
          expect(personalFromManual.isGroupChat, isFalse);
          expect(groupChat.isGroupChat, isTrue);

          provider.insertLocalChat(personalFromContact);
          provider.insertLocalChat(personalFromLink);
          provider.insertLocalChat(personalFromManual);
          provider.insertLocalChat(groupChat);

          // Tidak ada duplikasi saat insert ulang room dengan ID sama
          provider.insertLocalChat(personalFromContact);

          final ids = provider.chats.map((c) => c.id).toList();
          expect(ids.where((id) => id == '9001').length, 1);
          expect(ids, containsAll(['9001', '9002', '9003', '9004']));
        },
      );

      test(
        'Pemisahan data tetap terjaga saat pindah tenant dan ganti akun',
        () async {
          final provider = ChatProvider();
          await provider.switchTenantContext('1001');

          provider.insertLocalChat(
            ChatModel(
              id: 'room-t1',
              contactId: '111',
              sender: 'Tenant 1 User',
              lastMessage: '',
              time: '2026-12-21T08:00:00Z',
              isGroup: false,
              accountId: '101',
            ),
          );
          expect(provider.chats.map((c) => c.id), ['room-t1']);

          await provider.switchTenantContext('2002');
          expect(provider.chats, isEmpty);

          provider.insertLocalChat(
            ChatModel(
              id: 'room-t2',
              contactId: '222',
              sender: 'Tenant 2 User',
              lastMessage: '',
              time: '2026-12-21T08:05:00Z',
              isGroup: false,
              accountId: '202',
            ),
          );
          expect(provider.chats.map((c) => c.id), ['room-t2']);

          provider.clearChatDataForAccountSwitch();
          expect(provider.chats, isEmpty);
        },
      );
    },
  );
}
