import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';
import 'package:nobox_chat_basic/core/services/chat_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'findExistingUnresolvedChat isolates by channelId and accountId for same phone',
    () {
      SharedPreferences.setMockInitialValues({});
      final provider = ChatProvider();
      final telegramChat = ChatModel(
        id: 'room-tg-1',
        sender: 'Budi',
        lastMessage: 'Halo dari Telegram',
        time: '2026-12-10T08:00:00Z',
        chId: '2',
        channelType: 'Telegram',
        accountId: '10',
        ctRealId: '6281234567890',
        extId: '6281234567890',
        idExt: '6281234567890',
        status: 'Unassigned',
      );
      final waTenantA = ChatModel(
        id: 'room-wa-10',
        sender: 'Budi',
        lastMessage: 'Halo dari WA Tenant A',
        time: '2026-12-10T08:01:00Z',
        chId: '1',
        channelType: 'WhatsApp',
        accountId: '11',
        ctRealId: '6281234567890',
        extId: '6281234567890',
        idExt: '6281234567890',
        status: 'Unassigned',
      );

      provider.insertLocalChat(telegramChat);
      provider.insertLocalChat(waTenantA);

      // Same channel (WA) but DIFFERENT tenant accountId ('12') must NOT collide
      final waTenantBMatch = provider.findExistingUnresolvedChat(
        phone: '081234567890',
        senderName: 'Budi',
        channelId: '1',
        accountId: '12',
      );
      expect(waTenantBMatch, isNull);

      // Same channel (WA) and SAME tenant accountId ('11') MUST match
      final waTenantAMatch = provider.findExistingUnresolvedChat(
        phone: '081234567890',
        senderName: 'Budi',
        channelId: '1',
        accountId: '11',
      );
      expect(waTenantAMatch?.id, equals('room-wa-10'));

      // Same channel (TG) and SAME tenant accountId ('10') MUST match
      final tgMatch = provider.findExistingUnresolvedChat(
        phone: '081234567890',
        senderName: 'Budi',
        channelId: '2',
        accountId: '10',
      );
      expect(tgMatch?.id, equals('room-tg-1'));
    },
  );

  test(
    'saveCachedAvatarUrl and getSavedAvatarUrl keep Telegram and WhatsApp photos isolated',
    () async {
      SharedPreferences.setMockInitialValues({});
      final provider = ChatProvider();

      final tgChat = ChatModel(
        id: 'room-tg-photo',
        sender: 'Budi',
        lastMessage: '',
        time: '2026-12-10T08:00:00Z',
        chId: '2',
        channelType: 'Telegram',
        accountId: '10',
        ctRealId: '999',
        extId: '6281234567890',
        idExt: '6281234567890',
        avatarUrl: 'https://id.nobox.ai/upload/tg_budi.jpg',
      );
      final waChat = ChatModel(
        id: 'room-wa-photo',
        sender: 'Budi',
        lastMessage: '',
        time: '2026-12-10T08:01:00Z',
        chId: '1',
        channelType: 'WhatsApp',
        accountId: '11',
        ctRealId: '999',
        extId: '6281234567890',
        idExt: '6281234567890',
        avatarUrl: 'https://id.nobox.ai/upload/wa_budi.jpg',
      );

      provider.insertLocalChat(tgChat);
      provider.insertLocalChat(waChat);

      await provider.saveCachedAvatarUrl(
        tgChat,
        'https://id.nobox.ai/upload/tg_budi.jpg',
      );
      await provider.saveCachedAvatarUrl(
        waChat,
        'https://id.nobox.ai/upload/wa_budi.jpg',
      );

      expect(
        provider.getSavedAvatarUrl(tgChat),
        equals('https://id.nobox.ai/upload/tg_budi.jpg'),
      );
      expect(
        provider.getSavedAvatarUrl(waChat),
        equals('https://id.nobox.ai/upload/wa_budi.jpg'),
      );
    },
  );

  test(
    'legacy Telegram chat with blank chId does not capture a WhatsApp save',
    () {
      SharedPreferences.setMockInitialValues({});
      final provider = ChatProvider();
      provider.insertLocalChat(
        ChatModel(
          id: 'room-tg-legacy',
          sender: 'Budi',
          lastMessage: 'Halo dari Telegram',
          time: '2026-12-10T08:00:00Z',
          // Data server lama kadang hanya menyimpan channelType tanpa ChId.
          chId: '',
          channelType: 'Telegram',
          accountId: '11',
          ctRealId: '6281234567890',
          extId: '6281234567890',
          idExt: '6281234567890',
          status: 'Unassigned',
        ),
      );

      final waMatch = provider.findExistingUnresolvedChat(
        phone: '081234567890',
        senderName: 'Budi',
        channelId: '1',
        accountId: '11',
      );
      expect(waMatch, isNull);
    },
  );

  test(
    'WA temp room does not merge into legacy Telegram temp room with same phone',
    () {
      SharedPreferences.setMockInitialValues({});
      final provider = ChatProvider();

      ChatModel chat(String id, String chId, String channelType) => ChatModel(
        id: id,
        sender: 'Budi',
        lastMessage: '',
        time: '2026-12-10T08:00:00Z',
        chId: chId,
        channelType: channelType,
        accountId: '11',
        ctRealId: '6281234567890',
        extId: '6281234567890',
        idExt: '6281234567890',
        status: 'Unassigned',
      );

      provider.insertLocalChat(chat('1765000000001', '', 'Telegram'));
      provider.insertLocalChat(chat('1765000000002', '1', 'WhatsApp'));

      expect(
        provider.chats.map((c) => c.channelType).toSet(),
        containsAll(<String>['Telegram', 'WhatsApp']),
      );
      expect(provider.chats.length, 2);
    },
  );

  test('blank chId chats with conflicting channelType are not merged', () {
    SharedPreferences.setMockInitialValues({});
    final provider = ChatProvider();

    ChatModel chat(String id, String channelType) => ChatModel(
      id: id,
      sender: 'Budi',
      lastMessage: '',
      time: '2026-12-10T08:00:00Z',
      chId: '',
      channelType: channelType,
      accountId: '11',
      ctRealId: '6281234567890',
      extId: '6281234567890',
      idExt: '6281234567890',
      status: 'Unassigned',
    );

    provider.insertLocalChat(chat('1765000000003', 'Telegram'));
    provider.insertLocalChat(chat('1765000000004', 'WhatsApp'));

    expect(provider.chats.length, 2);
  });

  test(
    'recognizes WhatsApp channel aliases (1 / 1557 / 1561) for same tenant',
    () {
      SharedPreferences.setMockInitialValues({});
      final provider = ChatProvider();
      provider.insertLocalChat(
        ChatModel(
          id: 'room-wa-1557',
          sender: 'Budi',
          lastMessage: '',
          time: '2026-12-10T08:00:00Z',
          chId: '1557',
          channelType: 'WhatsApp',
          accountId: '11',
          ctRealId: '6281234567890',
          extId: '6281234567890',
          idExt: '6281234567890',
          status: 'Unassigned',
        ),
      );

      final match = provider.findExistingUnresolvedChat(
        phone: '081234567890',
        senderName: 'Budi',
        channelId: '1',
        accountId: '11',
      );
      expect(match?.id, equals('room-wa-1557'));
    },
  );

  test(
    'ChatService.resolveSafeDisplayLabel never returns null or undefined',
    () {
      expect(
        ChatService.resolveSafeDisplayLabel(null, phone: '6281234567890'),
        equals('6281234567890'),
      );
      expect(
        ChatService.resolveSafeDisplayLabel('null', phone: '6281234567890'),
        equals('6281234567890'),
      );
      expect(
        ChatService.resolveSafeDisplayLabel(
          'undefined',
          phone: '6281234567890',
        ),
        equals('6281234567890'),
      );
      expect(
        ChatService.resolveSafeDisplayLabel('Budi', phone: '6281234567890'),
        equals('Budi'),
      );
      expect(
        ChatService.resolveSafeDisplayLabel('null', phone: 'undefined', fallbackId: '123'),
        equals('123'),
      );
    },
  );
}
