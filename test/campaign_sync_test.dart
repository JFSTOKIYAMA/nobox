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

  group('Campaign parsing & SignalR sync', () {
    test('CampaignItem.fromJson mendukung variasi field Id & Name', () {
      final standard = CampaignItem.fromJson({'Id': 12, 'Name': 'Promo Q4'});
      expect(standard.id, '12');
      expect(standard.name, 'Promo Q4');

      final fallback = CampaignItem.fromJson({
        'CampaignId': '34',
        'CampaignNm': 'Ramadan Sale',
      });
      expect(fallback.id, '34');
      expect(fallback.name, 'Ramadan Sale');
    });

    test('SignalR updateRoomFromSignalR menyinkronkan nama Campaign baru', () {
      final provider = ChatProvider();
      provider.seedChatsForTest([
        ChatModel(
          id: 'room-1',
          sender: 'Siti',
          lastMessage: 'Halo',
          time: '2026-12-17T08:00:00Z',
          status: 'Assigned',
          campaign: '',
        ),
      ]);

      provider.updateRoomFromSignalR({
        'Id': 'room-1',
        'CampaignNm': 'Promo Akhir Tahun',
      });

      expect(provider.chats.first.campaign, 'Promo Akhir Tahun');
      expect(provider.allMasterChats.first.campaign, 'Promo Akhir Tahun');
    });
  });
}
