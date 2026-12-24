import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/conversation.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';

ChatModel _room({
  required String id,
  required String status,
  String sender = 'Customer',
  String lastMessage = 'Halo',
  bool isArchived = false,
}) {
  return ChatModel(
    id: id,
    sender: sender,
    lastMessage: lastMessage,
    time: '2026-12-17T08:00:00Z',
    status: status,
    isArchived: isArchived,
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

  group('Resolved filter & SignalR sync', () {
    test('Conversation.fromJson memetakan St=3 dan Status=Resolved', () {
      final byInt = Conversation.fromJson({
        'Id': '101',
        'CtRealNm': 'Andi',
        'St': 3,
      });
      expect(byInt.status, 'Resolved');

      final byString = Conversation.fromJson({
        'Id': '102',
        'CtRealNm': 'Budi',
        'St': 'Resolved',
      });
      expect(byString.status, 'Resolved');
    });

    test(
      'SignalR St=3 memindahkan chat dari Assigned ke Resolved tanpa duplikasi',
      () {
        final provider = ChatProvider();
        provider.seedChatsForTest([
          _room(id: 'room-1', status: 'Assigned'),
          _room(id: 'room-2', status: 'Unassigned'),
          _room(id: 'room-3', status: 'Resolved'),
        ]);

        // Simulasikan Resolve dari Nobox AI via SignalR
        provider.updateRoomFromSignalR({
          'Id': 'room-1',
          'St': 3,
          'LastMsg': 'Masalah selesai',
        });

        final inAll = provider.allMasterChats.firstWhere(
          (c) => c.id == 'room-1',
        );
        expect(inAll.status, 'Resolved');

        provider.setActiveFilter('Resolved');
        final resolvedIds = provider.chats.map((c) => c.id).toList();
        expect(resolvedIds, containsAll(['room-1', 'room-3']));
        expect(resolvedIds, isNot(contains('room-2')));
        expect(resolvedIds.where((id) => id == 'room-1').length, 1);

        // Pastikan filter Assigned & Unassigned tidak lagi memuat room-1
        provider.setActiveFilter('Assigned');
        expect(provider.chats.any((c) => c.id == 'room-1'), isFalse);

        provider.setActiveFilter('Unassigned');
        expect(provider.chats.map((c) => c.id), ['room-2']);
      },
    );

    test(
      'Saat berada di tab Resolved, SignalR St=3 langsung menampilkan room dari master list',
      () {
        final provider = ChatProvider();
        provider.seedChatsForTest([
          _room(id: 'room-10', status: 'Assigned'),
          _room(id: 'room-11', status: 'Resolved'),
        ]);

        provider.setActiveFilter('Resolved');
        expect(provider.chats.map((c) => c.id), ['room-11']);

        // Room-10 di-resolve dari Nobox AI saat user sedang melihat tab Resolved
        provider.updateRoomFromSignalR({
          'Id': 'room-10',
          'St': 3,
          'LastMsg': 'Resolved from Nobox AI',
        });

        final ids = provider.chats.map((c) => c.id).toList();
        expect(ids, containsAll(['room-10', 'room-11']));
        expect(ids.where((id) => id == 'room-10').length, 1);
      },
    );

    test('updateChatStatus ke Resolved langsung memperbarui tab aktif', () {
      final provider = ChatProvider();
      provider.seedChatsForTest([
        _room(id: 'room-20', status: 'Assigned'),
        _room(id: 'room-21', status: 'Assigned'),
      ]);

      provider.setActiveFilter('Assigned');
      expect(provider.chats.length, 2);

      provider.updateChatStatus('room-20', 'Resolved');
      expect(provider.chats.map((c) => c.id), ['room-21']);

      provider.setActiveFilter('Resolved');
      expect(provider.chats.map((c) => c.id), ['room-20']);
    });
  });
}
