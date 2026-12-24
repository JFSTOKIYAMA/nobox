import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/conversation.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';
import 'package:nobox_chat_basic/core/services/chat_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ChatService.clearCaches();
    ChatService.globalTenantId = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async => Directory.systemTemp.path,
    );
  });

  group('Multi-tenant isolation & contact name persistence', () {
    test(
      'isolates saved contact names for the same phone across tenants',
      () async {
        final provider = ChatProvider();

        // Tenant A saves 6281234567890 as "Budi Tenant A"
        await provider.switchTenantContext('1001');
        await provider.saveCachedContactName('6281234567890', 'Budi Tenant A');

        final chatTenantA = ChatModel(
          id: '9001',
          contactId: '501',
          sender: '6281234567890',
          extId: '6281234567890',
          lastMessage: 'Halo',
          time: '10:00',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );

        expect(
          provider.resolveEffectiveContactName(
            chatTenantA,
            incomingServerName: '6281234567890',
          ),
          'Budi Tenant A',
        );

        // Switch to Tenant B: same phone number must NOT inherit Tenant A's name
        await provider.switchTenantContext('2002');
        final chatTenantB = ChatModel(
          id: '9002',
          contactId: '701',
          sender: '6281234567890',
          extId: '6281234567890',
          lastMessage: 'Halo',
          time: '10:05',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );

        expect(
          provider.resolveEffectiveContactName(
            chatTenantB,
            incomingServerName: '6281234567890',
          ),
          '6281234567890',
        );

        // Tenant B saves its own name for the same phone number
        await provider.saveCachedContactName('6281234567890', 'Ani Tenant B');
        expect(
          provider.resolveEffectiveContactName(
            chatTenantB,
            incomingServerName: '6281234567890',
          ),
          'Ani Tenant B',
        );

        // Switch back to Tenant A: Tenant A's persisted name is still intact
        await provider.switchTenantContext('1001');
        expect(
          provider.resolveEffectiveContactName(
            chatTenantA,
            incomingServerName: 'null',
          ),
          'Budi Tenant A',
        );
      },
    );

    test(
      'resolveEffectiveContactName never reverts valid name to null/undefined',
      () async {
        final provider = ChatProvider();
        await provider.switchTenantContext('1001');
        await provider.saveCachedContactName('9001', 'Budi');

        final chat = ChatModel(
          id: '9001',
          sender: 'Budi',
          lastMessage: 'Hi',
          time: '10:00',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );

        expect(
          provider.resolveEffectiveContactName(
            chat,
            incomingServerName: 'null',
          ),
          'Budi',
        );
        expect(
          provider.resolveEffectiveContactName(
            chat,
            incomingServerName: 'undefined',
          ),
          'Budi',
        );
      },
    );

    test(
      'never mixes profile photos for contacts with the same display name',
      () async {
        final provider = ChatProvider();
        await provider.switchTenantContext('1001');

        final contactA = ChatModel(
          id: '101',
          contactId: '1001',
          ctRealId: '5001',
          extId: '628111111111',
          sender: 'Budi',
          avatarUrl: 'https://id.nobox.ai/upload/avatar_a.jpg',
          lastMessage: 'Hi',
          time: '10:00',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          chId: '1',
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );

        final contactB = ChatModel(
          id: '102',
          contactId: '1002',
          ctRealId: '5002',
          extId: '628222222222',
          sender: 'Budi',
          avatarUrl: null,
          lastMessage: 'Hi',
          time: '10:01',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          chId: '1',
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );

        await provider.saveCachedAvatarUrl(
          contactA,
          'https://id.nobox.ai/upload/avatar_a.jpg',
        );

        expect(
          provider.getSavedAvatarUrl(contactA),
          'https://id.nobox.ai/upload/avatar_a.jpg',
        );
        expect(provider.getSavedAvatarUrl(contactB), isNull);
      },
    );

    test(
      'prioritizes updated server avatarUrl over stale cached avatar',
      () async {
        final provider = ChatProvider();
        await provider.switchTenantContext('1001');

        final oldChat = ChatModel(
          id: '201',
          contactId: '2001',
          extId: '628333333333',
          sender: 'Siti',
          avatarUrl: 'https://id.nobox.ai/upload/old_siti.jpg',
          lastMessage: 'Hi',
          time: '10:00',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          chId: '1',
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );
        await provider.saveCachedAvatarUrl(
          oldChat,
          'https://id.nobox.ai/upload/old_siti.jpg',
        );

        final updatedFromServer = oldChat.copyWith(
          avatarUrl: 'https://id.nobox.ai/upload/new_siti.jpg',
        );
        expect(
          provider.getSavedAvatarUrl(updatedFromServer),
          'https://id.nobox.ai/upload/new_siti.jpg',
        );
      },
    );

    test('isolates group avatar from 1-on-1 member avatar', () async {
      final provider = ChatProvider();
      await provider.switchTenantContext('1001');

      final groupChat = ChatModel(
        id: '301',
        groupId: '120363000001@g.us',
        groupName: 'Tim Sales',
        sender: 'Tim Sales',
        isGroup: true,
        contactId: '3001',
        extId: '628444444444',
        avatarUrl: 'https://id.nobox.ai/upload/group_sales.jpg',
        lastMessage: 'Halo',
        time: '10:00',
        unreadCount: 0,
        status: 'Assigned',
        agentName: '',
        tags: const [],
        chId: '1',
        channelName: 'WhatsApp',
        channelType: 'WhatsApp',
      );

      await provider.saveCachedAvatarUrl(
        groupChat,
        'https://id.nobox.ai/upload/group_sales.jpg',
      );

      final memberPrivateChat = ChatModel(
        id: '302',
        isGroup: false,
        contactId: '3001',
        extId: '628444444444',
        sender: 'Anggota',
        avatarUrl: null,
        lastMessage: 'Halo',
        time: '10:01',
        unreadCount: 0,
        status: 'Assigned',
        agentName: '',
        tags: const [],
        chId: '1',
        channelName: 'WhatsApp',
        channelType: 'WhatsApp',
      );

      expect(
        provider.getSavedAvatarUrl(groupChat),
        'https://id.nobox.ai/upload/group_sales.jpg',
      );
      expect(provider.getSavedAvatarUrl(memberPrivateChat), isNull);
    });

    test(
      'never mixes profile photos for contacts with the same display name',
      () async {
        final provider = ChatProvider();
        await provider.switchTenantContext('1001');

        final contactA = ChatModel(
          id: '101',
          contactId: '1001',
          ctRealId: '5001',
          extId: '628111111111',
          sender: 'Budi',
          avatarUrl: 'https://id.nobox.ai/upload/avatar_a.jpg',
          lastMessage: 'Hi',
          time: '10:00',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          chId: '1',
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );

        final contactB = ChatModel(
          id: '102',
          contactId: '1002',
          ctRealId: '5002',
          extId: '628222222222',
          sender: 'Budi',
          avatarUrl: null,
          lastMessage: 'Hi',
          time: '10:01',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          chId: '1',
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );

        await provider.saveCachedAvatarUrl(
          contactA,
          'https://id.nobox.ai/upload/avatar_a.jpg',
        );

        expect(
          provider.getSavedAvatarUrl(contactA),
          'https://id.nobox.ai/upload/avatar_a.jpg',
        );
        expect(provider.getSavedAvatarUrl(contactB), isNull);
      },
    );

    test(
      'prioritizes updated server avatarUrl over stale cached avatar',
      () async {
        final provider = ChatProvider();
        await provider.switchTenantContext('1001');

        final oldChat = ChatModel(
          id: '201',
          contactId: '2001',
          extId: '628333333333',
          sender: 'Siti',
          avatarUrl: 'https://id.nobox.ai/upload/old_siti.jpg',
          lastMessage: 'Hi',
          time: '10:00',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          chId: '1',
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );
        await provider.saveCachedAvatarUrl(
          oldChat,
          'https://id.nobox.ai/upload/old_siti.jpg',
        );

        final updatedFromServer = oldChat.copyWith(
          avatarUrl: 'https://id.nobox.ai/upload/new_siti.jpg',
        );
        expect(
          provider.getSavedAvatarUrl(updatedFromServer),
          'https://id.nobox.ai/upload/new_siti.jpg',
        );
      },
    );

    test('isolates group avatar from 1-on-1 member avatar', () async {
      final provider = ChatProvider();
      await provider.switchTenantContext('1001');

      final groupChat = ChatModel(
        id: '301',
        groupId: '120363000001@g.us',
        groupName: 'Tim Sales',
        sender: 'Tim Sales',
        isGroup: true,
        contactId: '3001',
        extId: '628444444444',
        avatarUrl: 'https://id.nobox.ai/upload/group_sales.jpg',
        lastMessage: 'Halo',
        time: '10:00',
        unreadCount: 0,
        status: 'Assigned',
        agentName: '',
        tags: const [],
        chId: '1',
        channelName: 'WhatsApp',
        channelType: 'WhatsApp',
      );

      await provider.saveCachedAvatarUrl(
        groupChat,
        'https://id.nobox.ai/upload/group_sales.jpg',
      );

      final memberPrivateChat = ChatModel(
        id: '302',
        isGroup: false,
        contactId: '3001',
        extId: '628444444444',
        sender: 'Anggota',
        avatarUrl: null,
        lastMessage: 'Halo',
        time: '10:01',
        unreadCount: 0,
        status: 'Assigned',
        agentName: '',
        tags: const [],
        chId: '1',
        channelName: 'WhatsApp',
        channelType: 'WhatsApp',
      );

      expect(provider.getSavedAvatarUrl(groupChat), 'https://id.nobox.ai/upload/group_sales.jpg');
      expect(provider.getSavedAvatarUrl(memberPrivateChat), isNull);
    });

    test('does not use agent UserImage as customer avatar when contact has no photo', () {
      final conv = Conversation.fromJson({
        'Id': '555',
        'CtId': '888',
        'CtRealNm': '6285851409782',
        'CtIdExt': '6285851409782',
        'Photo': null,
        'CtImg': null,
        'LinkImg': null,
        'UserImage': 'https://id.nobox.ai/upload/agent_photo.jpg',
      });

      expect(conv.avatarUrl, isNull);
    });

    test('clearCachedAvatarUrl removes stale avatar when server has no photo', () async {
      final provider = ChatProvider();
      await provider.switchTenantContext('1001');

      final chat = ChatModel(
        id: '555',
        contactId: '888',
        extId: '6285851409782',
        sender: '6285851409782',
        avatarUrl: 'https://id.nobox.ai/upload/stale_photo.jpg',
        lastMessage: 'Hi',
        time: '10:00',
        unreadCount: 0,
        status: 'Assigned',
        agentName: '',
        tags: const [],
        chId: '1',
        channelName: 'WhatsApp',
        channelType: 'WhatsApp',
      );
      await provider.saveCachedAvatarUrl(
        chat,
        'https://id.nobox.ai/upload/stale_photo.jpg',
      );
      expect(
        provider.getSavedAvatarUrl(chat),
        'https://id.nobox.ai/upload/stale_photo.jpg',
      );

      final emptyServerChat = ChatModel(
        id: '555',
        contactId: '888',
        extId: '6285851409782',
        sender: '6285851409782',
        avatarUrl: null,
        lastMessage: 'Hi',
        time: '10:00',
        unreadCount: 0,
        status: 'Assigned',
        agentName: '',
        tags: const [],
        chId: '1',
        channelName: 'WhatsApp',
        channelType: 'WhatsApp',
      );
      await provider.clearCachedAvatarUrl(emptyServerChat);

      expect(provider.getSavedAvatarUrl(emptyServerChat), isNull);
    });

    test(
      'does not use agent UserImage as customer avatar when contact has no photo',
      () {
        final conv = Conversation.fromJson({
          'Id': '555',
          'CtId': '888',
          'CtRealNm': '6285851409782',
          'CtIdExt': '6285851409782',
          'Photo': null,
          'CtImg': null,
          'LinkImg': null,
          'UserImage': 'https://id.nobox.ai/upload/agent_photo.jpg',
        });

        expect(conv.avatarUrl, isNull);
      },
    );

    test(
      'clearCachedAvatarUrl removes stale avatar when server has no photo',
      () async {
        final provider = ChatProvider();
        await provider.switchTenantContext('1001');

        final chat = ChatModel(
          id: '555',
          contactId: '888',
          extId: '6285851409782',
          sender: '6285851409782',
          avatarUrl: 'https://id.nobox.ai/upload/stale_photo.jpg',
          lastMessage: 'Hi',
          time: '10:00',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          chId: '1',
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );
        await provider.saveCachedAvatarUrl(
          chat,
          'https://id.nobox.ai/upload/stale_photo.jpg',
        );
        expect(
          provider.getSavedAvatarUrl(chat),
          'https://id.nobox.ai/upload/stale_photo.jpg',
        );

        final emptyServerChat = ChatModel(
          id: '555',
          contactId: '888',
          extId: '6285851409782',
          sender: '6285851409782',
          avatarUrl: null,
          lastMessage: 'Hi',
          time: '10:00',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          chId: '1',
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );
        await provider.clearCachedAvatarUrl(emptyServerChat);

        expect(provider.getSavedAvatarUrl(emptyServerChat), isNull);
      },
    );

    test(
      'updateRoomFromSignalR updates and clears avatar in realtime per account',
      () async {
        final provider = ChatProvider();
        await provider.switchTenantContext('1001');

        final chatA = ChatModel(
          id: '701',
          contactId: '7001',
          extId: '628111111111',
          sender: 'Customer A',
          avatarUrl: 'https://id.nobox.ai/upload/a_old.jpg',
          lastMessage: 'Hi',
          time: '10:00',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          chId: '1',
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );
        final chatB = ChatModel(
          id: '702',
          contactId: '7002',
          extId: '628222222222',
          sender: 'Customer B',
          avatarUrl: 'https://id.nobox.ai/upload/b_photo.jpg',
          lastMessage: 'Halo',
          time: '10:00',
          unreadCount: 0,
          status: 'Assigned',
          agentName: '',
          tags: const [],
          chId: '1',
          channelName: 'WhatsApp',
          channelType: 'WhatsApp',
        );
        provider.seedChatsForTest([chatA, chatB]);
        await provider.saveCachedAvatarUrl(
          chatA,
          'https://id.nobox.ai/upload/a_old.jpg',
        );
        await provider.saveCachedAvatarUrl(
          chatB,
          'https://id.nobox.ai/upload/b_photo.jpg',
        );

        // 1. Customer A changes photo via SignalR
        provider.updateRoomFromSignalR({
          'Id': '701',
          'CtImg': 'https://id.nobox.ai/upload/a_new.jpg',
        });
        final updatedA = provider.chats.firstWhere((c) => c.id == '701');
        final unchangedB = provider.chats.firstWhere((c) => c.id == '702');
        expect(updatedA.avatarUrl, 'https://id.nobox.ai/upload/a_new.jpg');
        expect(unchangedB.avatarUrl, 'https://id.nobox.ai/upload/b_photo.jpg');

        // 2. Customer A deletes photo (server sends null CtImg)
        provider.updateRoomFromSignalR({'Id': '701', 'CtImg': null});
        final clearedA = provider.chats.firstWhere((c) => c.id == '701');
        final stillB = provider.chats.firstWhere((c) => c.id == '702');
        expect(clearedA.avatarUrl, isNull);
        expect(provider.getSavedAvatarUrl(clearedA), isNull);
        expect(stillB.avatarUrl, 'https://id.nobox.ai/upload/b_photo.jpg');
      },
    );

    test(
      'extractEntityId & resolveSafeDisplayLabel parse serverEntityId and prevent null/undefined',
      () {
        expect(ChatService.extractEntityId({'EntityId': '987654321'}), 987654321);
        expect(
          ChatService.extractEntityId({
            'Data': {'EntityId': 12345},
          }),
          12345,
        );
        expect(ChatService.extractEntityId({'EntityId': 0}), isNull);
        expect(ChatService.extractEntityId({'EntityId': 'null'}), isNull);

        expect(
          ChatService.resolveSafeDisplayLabel('null', phone: '628123456789'),
          '628123456789',
        );
        expect(
          ChatService.resolveSafeDisplayLabel('undefined', phone: '628123456789'),
          '628123456789',
        );
        expect(
          ChatService.resolveSafeDisplayLabel('Budi', phone: '628123456789'),
          'Budi',
        );
      },
    );
  });
}
