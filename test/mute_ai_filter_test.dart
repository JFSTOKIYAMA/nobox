import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/conversation.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';

ChatModel _chat({
  required String id,
  String sender = 'Customer',
  bool muteAiAgent = false,
  String status = 'Assigned',
}) {
  return ChatModel(
    id: id,
    sender: sender,
    lastMessage: 'Halo',
    time: '2026-12-21T08:00:00Z',
    status: status,
    muteAiAgent: muteAiAgent,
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

  group('Conversation.fromJson IsMuteBot parsing', () {
    test('memetakan int, bool, string, dan null ke muteAiAgent', () {
      expect(
        Conversation.fromJson({
          'Id': '1',
          'CtRealNm': 'A',
          'IsMuteBot': 1,
        }).toChatModel().muteAiAgent,
        isTrue,
      );
      expect(
        Conversation.fromJson({
          'Id': '2',
          'CtRealNm': 'B',
          'IsMuteBot': true,
        }).toChatModel().muteAiAgent,
        isTrue,
      );
      expect(
        Conversation.fromJson({
          'Id': '3',
          'CtRealNm': 'C',
          'IsMuteBot': '1',
        }).toChatModel().muteAiAgent,
        isTrue,
      );
      expect(
        Conversation.fromJson({
          'Id': '4',
          'CtRealNm': 'D',
          'isMuteBot': 'true',
        }).toChatModel().muteAiAgent,
        isTrue,
      );
      expect(
        Conversation.fromJson({
          'Id': '5',
          'CtRealNm': 'E',
          'IsMuteBot': 0,
        }).toChatModel().muteAiAgent,
        isFalse,
      );
      expect(
        Conversation.fromJson({
          'Id': '6',
          'CtRealNm': 'F',
          'IsMuteBot': false,
        }).toChatModel().muteAiAgent,
        isFalse,
      );
      expect(
        Conversation.fromJson({
          'Id': '7',
          'CtRealNm': 'G',
          'IsMuteBot': null,
        }).toChatModel().muteAiAgent,
        isFalse,
      );
      expect(
        Conversation.fromJson({'Id': '8', 'CtRealNm': 'H'}).toChatModel().muteAiAgent,
        isFalse,
      );
    });
  });

  group('ChatProvider Is Mute AI Agent filter', () {
    test('Active hanya menampilkan chat muted, Inactive hanya unmuted', () {
      final provider = ChatProvider();
      final sampleChats = [
        _chat(id: 'r1', sender: 'Muted 1', muteAiAgent: true),
        _chat(id: 'r2', sender: 'Unmuted 1', muteAiAgent: false),
        _chat(id: 'r3', sender: 'Muted 2', muteAiAgent: true),
        _chat(id: 'r4', sender: 'Unmuted 2', muteAiAgent: false),
      ];

      // Tanpa filter -> semua tampil
      provider.seedChatsForTest(sampleChats);
      expect(provider.chats.map((c) => c.id), ['r1', 'r2', 'r3', 'r4']);

      // Filter Active -> hanya r1 dan r3
      provider.applyAdvancedFilters(muteAi: 'Active');
      provider.seedChatsForTest(sampleChats);
      expect(provider.filterMuteAi, 'Active');
      expect(provider.activeFiltersCount, 1);
      expect(provider.chats.map((c) => c.id), ['r1', 'r3']);

      // Filter Inactive -> hanya r2 dan r4
      provider.applyAdvancedFilters(muteAi: 'Inactive');
      provider.seedChatsForTest(sampleChats);
      expect(provider.filterMuteAi, 'Inactive');
      expect(provider.chats.map((c) => c.id), ['r2', 'r4']);

      // --select-- dinormalisasi menjadi null -> semua tampil
      provider.applyAdvancedFilters(muteAi: '--select--');
      provider.seedChatsForTest(sampleChats);
      expect(provider.filterMuteAi, isNull);
      expect(provider.activeFiltersCount, 0);
      expect(provider.chats.map((c) => c.id), ['r1', 'r2', 'r3', 'r4']);
    });

    test('Perubahan mute/unmute langsung memperbarui hasil filter secara realtime', () {
      final provider = ChatProvider();
      provider.applyAdvancedFilters(muteAi: 'Active');
      provider.seedChatsForTest([
        _chat(id: 'r1', muteAiAgent: false),
        _chat(id: 'r2', muteAiAgent: true),
      ]);
      expect(provider.chats.map((c) => c.id), ['r2']);

      // Aktifkan mute pada r1 -> langsung masuk hasil filter Active
      provider.syncMuteAiState('r1', true);
      expect(provider.chats.map((c) => c.id), ['r1', 'r2']);

      // Nonaktifkan mute pada r2 -> langsung keluar dari hasil filter Active
      provider.syncMuteAiState('r2', false);
      expect(provider.chats.map((c) => c.id), ['r1']);
    });

    test('SignalR TerimaSubSpv memperbarui status mute dan hasil filter', () {
      final provider = ChatProvider();
      provider.applyAdvancedFilters(muteAi: 'Active');
      provider.seedChatsForTest([
        _chat(id: 'room-10', muteAiAgent: false),
        _chat(id: 'room-11', muteAiAgent: true),
      ]);
      expect(provider.chats.map((c) => c.id), ['room-11']);

      // SignalR membawa IsMuteBot = 1 untuk room-10
      provider.updateRoomFromSignalR({
        'Id': 'room-10',
        'IsMuteBot': 1,
        'LastMsg': 'Halo',
      });
      expect(provider.chats.map((c) => c.id), ['room-10', 'room-11']);

      // SignalR membawa pesan sistem UnmuteBotByAgent untuk room-11
      provider.updateRoomFromSignalR({
        'Id': 'room-11',
        'LastMsg': '{"msg":"Site.Inbox.UnmuteBotByAgent"}',
      });
      expect(provider.chats.map((c) => c.id), ['room-10']);
    });

    test('Konsisten setelah simulasi refresh dan terisolasi antar-tenant', () async {
      final provider = ChatProvider();
      await provider.switchTenantContext('1001');

      final refreshedTenantA = [
        Conversation.fromJson({
          'Id': 'a1',
          'CtRealNm': 'Tenant A Muted',
          'IsMuteBot': 1,
        }).toChatModel(),
        Conversation.fromJson({
          'Id': 'a2',
          'CtRealNm': 'Tenant A Unmuted',
          'IsMuteBot': 0,
        }).toChatModel(),
      ];
      provider.applyAdvancedFilters(muteAi: 'Active');
      provider.seedChatsForTest(refreshedTenantA);
      expect(provider.chats.map((c) => c.id), ['a1']);

      // Pindah tenant ke 2002 -> data tenant A dibersihkan
      await provider.switchTenantContext('2002');
      expect(provider.chats, isEmpty);

      final tenantB = [
        Conversation.fromJson({
          'Id': 'b1',
          'CtRealNm': 'Tenant B Unmuted',
          'IsMuteBot': false,
        }).toChatModel(),
        Conversation.fromJson({
          'Id': 'b2',
          'CtRealNm': 'Tenant B Muted',
          'IsMuteBot': true,
        }).toChatModel(),
      ];
      provider.seedChatsForTest(tenantB);
      expect(provider.chats.map((c) => c.id), ['b2']);

      // Account switch membersihkan filter dan state
      provider.clearChatDataForAccountSwitch();
      expect(provider.filterMuteAi, isNull);
      expect(provider.chats, isEmpty);
    });
  });
}
