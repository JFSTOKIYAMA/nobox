import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  final sampleMasterChannels = <Map<String, dynamic>>[
    {'Id': 1, 'Kd': 'WhatsApp', 'Nm': 'WhatsApp', 'Kt': 'Automation'},
    {'Id': 2, 'Kd': 'Telegram', 'Nm': 'Telegram', 'Kt': 'Automation'},
    {'Id': 1505, 'Kd': 'TokopediaCom', 'Nm': 'SellerTokopedia.com', 'Kt': 'Automation'},
    {'Id': 9001, 'Kd': 'Automation', 'Nm': 'Automation', 'Kt': 'Automation'},
    {'Id': 9002, 'Kd': 'GoogleMaps', 'Nm': 'Google Maps', 'Kt': 'Scraper'},
  ];

  group('Filter Inbox (Account/Channel Filter)', () {
    test('Mengecualikan akun Automation, Google Maps, dan non-chat lainnya', () {
      final accounts = <Map<String, dynamic>>[
        {'Id': 101, 'Name': 'WA Bisnis CS', 'Channel': 1, 'Code': 'WhatsApp'},
        {'Id': 102, 'Name': 'TG Official', 'Channel': 2, 'Code': 'Telegram'},
        {'Id': 103, 'Name': 'Tokopedia Store', 'Channel': 1505, 'Code': 'TokopediaCom'},
        {'Id': 104, 'Name': 'Workflow Bot', 'Channel': 9001, 'Code': 'Automation'},
        {'Id': 105, 'Name': 'Lead Scraper Maps', 'Channel': 9002, 'Code': 'GoogleMaps'},
        {'Id': 106, 'Name': 'Maps Extractor', 'Channel': 9999, 'Code': 'Google Maps'},
        {'Id': 107, 'Name': 'Custom NonChat', 'Channel': 8888, 'Code': 'Scraper', 'IsChat': false},
      ];

      final filtered = ChatService.filterInboxAccounts(
        accounts,
        masterChannels: sampleMasterChannels,
      );

      expect(filtered.map((a) => a['Id']), [101, 102, 103]);
    });

    test('Akun multi-channel tetap tampil jika memiliki minimal 1 channel valid untuk Inbox', () {
      final accounts = <Map<String, dynamic>>[
        {
          'Id': 201,
          'Name': 'Multi Valid',
          'Channels': [
            {'Id': 9002, 'Kd': 'GoogleMaps', 'Nm': 'Google Maps', 'Kt': 'Scraper'},
            {'Id': 1, 'Kd': 'WhatsApp', 'Nm': 'WhatsApp', 'Kt': 'Automation'},
          ],
        },
        {
          'Id': 202,
          'Name': 'Multi NonChat Only',
          'Channels': [
            {'Id': 9001, 'Kd': 'Automation', 'Nm': 'Automation', 'Kt': 'Automation'},
            {'Id': 9002, 'Kd': 'GoogleMaps', 'Nm': 'Google Maps', 'Kt': 'Scraper'},
          ],
        },
        {
          'Id': 203,
          'Name': 'Comma Multi Valid',
          'Channel': '9002,1',
          'Code': 'GoogleMaps,WhatsApp',
        },
      ];

      final filtered = ChatService.filterInboxAccounts(
        accounts,
        masterChannels: sampleMasterChannels,
      );

      expect(filtered.map((a) => a['Id']), [201, 203]);
    });

    test('Tenant berbeda tidak tercampur & Inbox tetap menampilkan seluruh percakapan valid', () async {
      final provider = ChatProvider();
      await provider.switchTenantContext('1001');

      provider.seedChatsForTest([
        ChatModel(
          id: 'r1',
          sender: 'Customer WA',
          lastMessage: 'Halo',
          time: '2026-12-21T08:00:00Z',
          accountId: '101',
          channelType: 'WhatsApp',
          chId: '1',
        ),
        ChatModel(
          id: 'r2',
          sender: 'Customer TG',
          lastMessage: 'Hi',
          time: '2026-12-21T08:01:00Z',
          accountId: '102',
          channelType: 'Telegram',
          chId: '2',
        ),
      ]);

      expect(provider.chats.map((c) => c.id), containsAll(['r1', 'r2']));

      // Filter per akun valid
      provider.applyAdvancedFilters(accountIds: ['101']);
      provider.seedChatsForTest([
        ChatModel(
          id: 'r1',
          sender: 'Customer WA',
          lastMessage: 'Halo',
          time: '2026-12-21T08:00:00Z',
          accountId: '101',
          channelType: 'WhatsApp',
          chId: '1',
        ),
        ChatModel(
          id: 'r2',
          sender: 'Customer TG',
          lastMessage: 'Hi',
          time: '2026-12-21T08:01:00Z',
          accountId: '102',
          channelType: 'Telegram',
          chId: '2',
        ),
      ]);
      expect(provider.chats.map((c) => c.id), ['r1']);

      // Pindah tenant membersihkan filter & data tenant lama
      await provider.switchTenantContext('2002');
      expect(provider.chats, isEmpty);
      provider.clearChatDataForAccountSwitch();
      expect(provider.filterAccountIds, isEmpty);
    });
  });
}
