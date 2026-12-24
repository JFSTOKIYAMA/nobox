import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/conversation.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';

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

  group('Resolved Conversation Lifecycle', () {
    test(
      'Skenario 1-5: Siklus room pertama -> aktif -> Resolved -> room kedua -> Resolved -> room ketiga tanpa duplikasi atau pencemaran room lama',
      () {
        final provider = ChatProvider();

        // Skenario 1: Customer mengirim pesan -> room pertama dibuat via SignalR
        provider.updateRoomFromSignalR({
          'Id': '1001',
          'CtId': '501',
          'CtRealId': '6281234567890',
          'CtRealNm': 'Andi Customer',
          'ExtId': '6281234567890',
          'ChId': 1,
          'AccId': 10,
          'St': 1, // Unassigned
          'LastMsg': 'Halo, pesan pertama',
          'TimeMsg': '2026-12-23T08:00:00Z',
          'SdrMsg': 'you',
          'Uc': 1,
        });

        expect(provider.chats.length, 1);
        expect(provider.chats.first.id, '1001');
        expect(provider.chats.first.status, 'Unassigned');
        expect(provider.chats.first.lastMessage, 'Halo, pesan pertama');

        // Skenario 2: Customer mengirim pesan lagi ketika room masih aktif -> masuk ke room pertama
        final activeMatch1 = provider.findExistingUnresolvedChat(
          contactId: '501',
          phone: '6281234567890',
          channelId: '1',
          accountId: '10',
        );
        expect(activeMatch1?.id, '1001');

        provider.updateRoomFromSignalR({
          'Id': '1001',
          'CtId': '501',
          'CtRealId': '6281234567890',
          'ChId': 1,
          'AccId': 10,
          'St': 2, // Assigned
          'LastMsg': 'Pesan kedua di room pertama',
          'TimeMsg': '2026-12-23T08:01:00Z',
          'SdrMsg': 'you',
          'Uc': 2,
        });

        expect(provider.chats.length, 1);
        expect(provider.chats.first.id, '1001');
        expect(provider.chats.first.status, 'Assigned');
        expect(
          provider.chats.first.lastMessage,
          'Pesan kedua di room pertama',
        );

        // Skenario 3: Room pertama di-Resolved -> customer mengirim pesan baru -> room kedua dibuat
        provider.updateChatStatus('1001', 'Resolved');
        expect(
          provider.chats.firstWhere((c) => c.id == '1001').status,
          'Resolved',
        );
        expect(
          provider.findExistingUnresolvedChat(
            contactId: '501',
            phone: '6281234567890',
            channelId: '1',
            accountId: '10',
          ),
          isNull,
        );
        expect(provider.findUnresolvedChatById('1001'), isNull);

        // Simulasikan TerimaPesan masuk untuk room kedua (1002) sebelum TerimaSubSpv datang:
        // TIDAK boleh mencemari room 1001 yang sudah Resolved.
        provider.handleTerimaPesanSync(
          '1002',
          isMe: false,
          msgText: 'Halo lagi setelah resolved',
        );
        final room1AfterTerimaPesan = provider.chats.firstWhere(
          (c) => c.id == '1001',
        );
        expect(room1AfterTerimaPesan.status, 'Resolved');
        expect(room1AfterTerimaPesan.lastMessage, 'Pesan kedua di room pertama');

        // TerimaSubSpv datang untuk room kedua (1002) dan dikirim dua kali (uji anti-duplikasi)
        final room2Payload = {
          'Id': '1002',
          'CtId': '501',
          'CtRealId': '6281234567890',
          'CtRealNm': 'Andi Customer',
          'ExtId': '6281234567890',
          'ChId': 1,
          'AccId': 10,
          'St': 1,
          'LastMsg': 'Halo lagi setelah resolved',
          'TimeMsg': '2026-12-23T08:05:00Z',
          'SdrMsg': 'you',
          'Uc': 1,
        };
        provider.updateRoomFromSignalR(room2Payload);
        provider.updateRoomFromSignalR(room2Payload);

        expect(provider.chats.where((c) => c.id == '1002').length, 1);
        expect(
          provider.chats.firstWhere((c) => c.id == '1001').status,
          'Resolved',
        );
        expect(
          provider.chats.firstWhere((c) => c.id == '1001').lastMessage,
          'Pesan kedua di room pertama',
        );

        // Skenario 4: Customer mengirim pesan lagi ketika room kedua masih aktif -> masuk ke room kedua
        final activeMatch2 = provider.findExistingUnresolvedChat(
          contactId: '501',
          phone: '6281234567890',
          channelId: '1',
          accountId: '10',
        );
        expect(activeMatch2?.id, '1002');

        provider.handleTerimaPesanSync(
          '1002',
          isMe: false,
          msgText: 'Lanjutan di room kedua',
        );
        expect(
          provider.chats.firstWhere((c) => c.id == '1002').lastMessage,
          'Lanjutan di room kedua',
        );
        expect(
          provider.chats.firstWhere((c) => c.id == '1001').lastMessage,
          'Pesan kedua di room pertama',
        );

        // Skenario 5: Room kedua di-Resolved -> customer mengirim pesan lagi -> room ketiga dibuat
        provider.updateRoomFromSignalR({
          'Id': '1002',
          'St': 3,
          'LastMsg': 'Lanjutan di room kedua',
          'TimeMsg': '2026-12-23T08:06:00Z',
        });
        expect(
          provider.chats.firstWhere((c) => c.id == '1002').status,
          'Resolved',
        );
        expect(
          provider.findExistingUnresolvedChat(
            contactId: '501',
            phone: '6281234567890',
            channelId: '1',
            accountId: '10',
          ),
          isNull,
        );

        provider.updateRoomFromSignalR({
          'Id': '1003',
          'CtId': '501',
          'CtRealId': '6281234567890',
          'CtRealNm': 'Andi Customer',
          'ExtId': '6281234567890',
          'ChId': 1,
          'AccId': 10,
          'St': 1,
          'LastMsg': 'Pesan di room ketiga',
          'TimeMsg': '2026-12-23T08:10:00Z',
          'SdrMsg': 'you',
          'Uc': 1,
        });

        expect(provider.chats.length, 3);
        expect(
          provider.chats.firstWhere((c) => c.id == '1001').status,
          'Resolved',
        );
        expect(
          provider.chats.firstWhere((c) => c.id == '1002').status,
          'Resolved',
        );
        expect(
          provider.chats.firstWhere((c) => c.id == '1003').status,
          'Unassigned',
        );
        expect(
          provider.findExistingUnresolvedChat(
            contactId: '501',
            phone: '6281234567890',
            channelId: '1',
            accountId: '10',
          )?.id,
          '1003',
        );
      },
    );

    test(
      'Skenario 6: Customer sama tetapi berbeda tenant/account tetap terpisah',
      () {
        final provider = ChatProvider();
        provider.seedChatsForTest([
          Conversation.fromJson({
            'Id': '2001',
            'CtId': '601',
            'CtRealId': '628999888777',
            'CtRealNm': 'Budi Multi Tenant',
            'CtIdExt': '628999888777',
            'ChId': 1,
            'AccId': 101,
            'St': 3, // Resolved di Account 101
            'LastMsg': 'Selesai di akun 101',
          }).toChatModel(),
          Conversation.fromJson({
            'Id': '2002',
            'CtId': '602',
            'CtRealId': '628999888777',
            'CtRealNm': 'Budi Multi Tenant',
            'CtIdExt': '628999888777',
            'ChId': 1,
            'AccId': 202,
            'St': 2, // Masih aktif di Account 202
            'LastMsg': 'Aktif di akun 202',
          }).toChatModel(),
        ]);

        // Akun 101 sudah Resolved -> tidak ada room aktif
        expect(
          provider.findExistingUnresolvedChat(
            phone: '628999888777',
            channelId: '1',
            accountId: '101',
          ),
          isNull,
        );

        // Akun 202 masih aktif -> mengembalikan room 2002
        expect(
          provider.findExistingUnresolvedChat(
            phone: '628999888777',
            channelId: '1',
            accountId: '202',
          )?.id,
          '2002',
        );

        // Pesan baru di Akun 101 membuat room 2003 tanpa menyentuh 2001 maupun 2002
        provider.updateRoomFromSignalR({
          'Id': '2003',
          'CtId': '601',
          'CtRealId': '628999888777',
          'CtRealNm': 'Budi Multi Tenant',
          'ChId': 1,
          'AccId': 101,
          'St': 1,
          'LastMsg': 'Baru di akun 101',
          'TimeMsg': '2026-12-23T09:00:00Z',
          'SdrMsg': 'you',
        });

        expect(
          provider.findExistingUnresolvedChat(
            phone: '628999888777',
            channelId: '1',
            accountId: '101',
          )?.id,
          '2003',
        );
        expect(
          provider.findExistingUnresolvedChat(
            phone: '628999888777',
            channelId: '1',
            accountId: '202',
          )?.id,
          '2002',
        );
        expect(
          provider.allMasterChats.firstWhere((c) => c.id == '2001').status,
          'Resolved',
        );
      },
    );

    test(
      'Skenario 7: Room Resolved tidak dapat dibuka kembali via SignalR atau menerima pengiriman pesan',
      () async {
        final provider = ChatProvider();
        final resolvedRoom = ChatModel(
          id: '3001',
          sender: 'Siti',
          lastMessage: 'Terima kasih',
          time: '2026-12-23T08:00:00Z',
          status: 'Resolved',
          chId: '1',
          accountId: '10',
          contactId: '701',
          ctRealId: '628111222333',
          extId: '628111222333',
        );
        provider.seedChatsForTest([resolvedRoom]);

        // Upaya SignalR dengan St=1 atau pesan pelanggan baru pada room 3001 yang sudah Resolved harus diabaikan
        provider.updateRoomFromSignalR({
          'Id': '3001',
          'St': 1,
          'LastMsg': 'Pesan nyasar',
          'TimeMsg': '2026-12-23T09:00:00Z',
          'SdrMsg': 'you',
          'Uc': 1,
        });
        provider.handleTerimaPesanSync(
          '3001',
          isMe: false,
          msgText: 'Pesan nyasar via TerimaPesan',
        );

        final roomAfter = provider.allMasterChats.firstWhere(
          (c) => c.id == '3001',
        );
        expect(roomAfter.status, 'Resolved');
        expect(roomAfter.lastMessage, 'Terima kasih');
        expect(roomAfter.unreadCount, 0);

        // Pengiriman pesan ke room Resolved ditolak oleh guard
        final sendErr = await provider.sendMessageViaSignalR(
          chat: resolvedRoom,
          type: '1',
          msg: 'Halo',
        );
        expect(sendErr, 'Conversation is already resolved');
      },
    );
  });
}
