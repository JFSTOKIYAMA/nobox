import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/filter_data_item.dart';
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

  group('Deal, Stage & Pipeline sync', () {
    test('DealItem.fromJson mendukung variasi field Id & Name', () {
      final standard = DealItem.fromJson({'Id': 101, 'Name': 'Enterprise Deal'});
      expect(standard.id, '101');
      expect(standard.name, 'Enterprise Deal');

      final fallback = DealItem.fromJson({
        'Id': '202',
        'DisplayName': 'Starter Package',
      });
      expect(fallback.id, '202');
      expect(fallback.name, 'Starter Package');
    });

    test('SignalR updateRoomFromSignalR menyinkronkan Deal baru secara realtime', () {
      final provider = ChatProvider();
      provider.seedChatsForTest([
        ChatModel(
          id: 'room-10',
          sender: 'Budi',
          lastMessage: 'Halo',
          time: '2026-12-18T08:00:00Z',
          status: 'Assigned',
          deal: '',
        ),
      ]);

      provider.updateRoomFromSignalR({
        'Id': 'room-10',
        'DealId': 55,
        'DealNm': 'Deal Q4 Enterprise',
      });

      expect(provider.chats.first.deal, 'Deal Q4 Enterprise');
      expect(provider.allMasterChats.first.deal, 'Deal Q4 Enterprise');
    });

    test('SignalR updateRoomFromSignalR mengosongkan Deal jika DealId di-reset ke 0', () {
      final provider = ChatProvider();
      provider.seedChatsForTest([
        ChatModel(
          id: 'room-11',
          sender: 'Ani',
          lastMessage: 'Test',
          time: '2026-12-18T08:00:00Z',
          status: 'Assigned',
          deal: 'Old Deal',
        ),
      ]);

      provider.updateRoomFromSignalR({
        'Id': 'room-11',
        'DealId': 0,
      });

      expect(provider.chats.first.deal, '');
      expect(provider.allMasterChats.first.deal, '');
    });

    test('SignalR updateRoomFromSignalR mempertahankan Deal lama jika event tidak membawa field Deal', () {
      final provider = ChatProvider();
      provider.seedChatsForTest([
        ChatModel(
          id: 'room-12',
          sender: 'Candra',
          lastMessage: 'Pesan lama',
          time: '2026-12-18T08:00:00Z',
          status: 'Assigned',
          deal: 'Existing Deal',
        ),
      ]);

      provider.updateRoomFromSignalR({
        'Id': 'room-12',
        'LastMsg': 'Pesan baru',
        'TimeMsg': '2026-12-18T08:01:00Z',
      });

      expect(provider.chats.first.deal, 'Existing Deal');
      expect(provider.chats.first.lastMessage, 'Pesan baru');
    });

    test('switchTenantContext membersihkan state saat berpindah tenant', () async {
      final provider = ChatProvider();
      provider.seedChatsForTest([
        ChatModel(
          id: 'room-99',
          sender: 'Tenant A User',
          lastMessage: 'Hi',
          time: '2026-12-18T08:00:00Z',
          status: 'Assigned',
          deal: 'Deal Tenant A',
        ),
      ]);

      await provider.switchTenantContext('tenant-b');
      expect(provider.chats, isEmpty);
      expect(provider.allMasterChats, isEmpty);
    });
  });
}
