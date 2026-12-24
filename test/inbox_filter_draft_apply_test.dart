import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';

ChatModel _chat({
  required String id,
  String status = 'Assigned',
  bool muteAiAgent = false,
  String accountId = '101',
  String channelType = 'WhatsApp',
}) {
  return ChatModel(
    id: id,
    sender: 'Customer $id',
    lastMessage: 'Halo',
    time: '2026-12-21T08:00:00Z',
    status: status,
    muteAiAgent: muteAiAgent,
    accountId: accountId,
    channelType: channelType,
  );
}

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

  group('Draft Filter vs Applied Filter (Reset & Apply)', () {
    test('Skenario 1-4: Draft Filter tidak memengaruhi Applied Filter sebelum Apply ditekan', () {
      final provider = ChatProvider();
      final chats = [
        _chat(id: 'c1', status: 'Assigned', muteAiAgent: true, accountId: '101'),
        _chat(id: 'c2', status: 'Unassigned', muteAiAgent: false, accountId: '102'),
        _chat(id: 'c3', status: 'Assigned', muteAiAgent: false, accountId: '101'),
      ];

      // Terapkan Applied Filter awal: Status=Assigned, MuteAi=Active, Account=[101]
      provider.applyAdvancedFilters(
        activeFilter: 'Assigned',
        muteAi: 'Active',
        accountIds: ['101'],
      );
      provider.seedChatsForTest(chats);
      expect(provider.activeFilter, 'Assigned');
      expect(provider.filterMuteAi, 'Active');
      expect(provider.filterAccountIds, ['101']);
      expect(provider.chats.map((c) => c.id), ['c1']);

      // Simulasi membuka dialog filter -> Draft disalin dari Applied Filter
      String? draftStatus = provider.activeFilter == 'All' ? null : provider.activeFilter;
      String? draftMuteAi = provider.filterMuteAi;
      List<String> draftAccountIds = List.from(provider.filterAccountIds);

      // Skenario 1 & 2: Ubah Draft lalu tekan Reset (TANPA Apply)
      draftStatus = 'Unassigned';
      draftMuteAi = 'Inactive';
      draftAccountIds = ['102'];
      // Reset hanya mengembalikan Draft ke default
      draftStatus = null;
      draftMuteAi = null;
      draftAccountIds = [];

      // Applied Filter & daftar Inbox TIDAK boleh berubah sebelum Apply
      expect(provider.activeFilter, 'Assigned');
      expect(provider.filterMuteAi, 'Active');
      expect(provider.filterAccountIds, ['101']);
      expect(provider.chats.map((c) => c.id), ['c1']);

      // Skenario 4: Tutup tanpa Apply & buka kembali -> Draft kembali mengikuti Applied Filter
      draftStatus = provider.activeFilter == 'All' ? null : provider.activeFilter;
      draftMuteAi = provider.filterMuteAi;
      draftAccountIds = List.from(provider.filterAccountIds);
      expect(draftStatus, 'Assigned');
      expect(draftMuteAi, 'Active');
      expect(draftAccountIds, ['101']);

      // Skenario 3: Reset kemudian tekan Apply -> default diterapkan ke Applied Filter
      draftStatus = null;
      draftMuteAi = null;
      draftAccountIds = [];
      provider.applyAdvancedFilters(
        activeFilter: draftStatus ?? 'All',
        muteAi: draftMuteAi,
        accountIds: draftAccountIds,
      );
      provider.seedChatsForTest(chats);

      expect(provider.activeFilter, 'All');
      expect(provider.filterMuteAi, isNull);
      expect(provider.filterAccountIds, isEmpty);
      expect(provider.activeFiltersCount, 0);
      expect(provider.chats.map((c) => c.id), containsAll(['c1', 'c2', 'c3']));
    });

    test('Skenario 5: SignalR realtime update tetap masuk sesuai Applied Filter', () {
      final provider = ChatProvider();
      provider.applyAdvancedFilters(
        activeFilter: 'Assigned',
        muteAi: 'Active',
      );
      provider.seedChatsForTest([
        _chat(id: 'room-1', status: 'Assigned', muteAiAgent: true),
        _chat(id: 'room-2', status: 'Assigned', muteAiAgent: false),
      ]);
      expect(provider.chats.map((c) => c.id), ['room-1']);

      // SignalR update pesan baru pada room-1 -> tetap tampil di hasil filter
      provider.updateRoomFromSignalR({
        'Id': 'room-1',
        'LastMsg': 'Pesan realtime baru',
        'St': 2,
      });
      expect(provider.chats.length, 1);
      expect(provider.chats.first.lastMessage, 'Pesan realtime baru');

      // SignalR mengubah room-2 menjadi muted -> langsung masuk hasil filter
      provider.updateRoomFromSignalR({
        'Id': 'room-2',
        'IsMuteBot': 1,
        'LastMsg': 'Mute AI aktif',
      });
      expect(provider.chats.map((c) => c.id), containsAll(['room-1', 'room-2']));
    });
  });
}
