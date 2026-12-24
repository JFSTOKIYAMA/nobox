import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  group('Web Nobox AI Outgoing Classification & Deduplication', () {
    test(
      'Skenario 1, 2 & 9: Pesan dari Web Nobox AI (IsNobox, AgentId, UserId, Dir=2, SdrMsg=agent/bot/ai) dikenali sebagai Outgoing (isMe=true)',
      () {
        final payloads = <Map<String, dynamic>>[
          {
            'Id': '9001',
            'Msg': 'Halo, ada yang bisa kami bantu?',
            'IsNobox': 1,
            'In': '2026-12-23T08:00:00Z',
          },
          {
            'Id': '9002',
            'Msg': 'Balasan dari Agent Web',
            'AgentId': 42,
            'In': '2026-12-23T08:01:00Z',
          },
          {
            'Id': '9003',
            'Msg': 'Balasan dari User Web',
            'UserId': 15,
            'In': '2026-12-23T08:02:00Z',
          },
          {
            'Id': '9004',
            'Msg': 'Balasan Dir=2',
            'Dir': 2,
            'In': '2026-12-23T08:03:00Z',
          },
          {
            'Id': '9005',
            'Msg': 'Balasan AI Bot',
            'SdrMsg': 'bot',
            'In': '2026-12-23T08:04:00Z',
          },
        ];

        for (final p in payloads) {
          expect(
            Message.isOutboundPayload(p, contactId: '5001'),
            isTrue,
            reason: 'Payload $p harus terdeteksi sebagai outbound',
          );
          final msg = Message.fromJson(
            p,
            'agent@nobox.ai',
            contactId: '5001',
          );
          expect(
            msg.isMe,
            isTrue,
            reason: 'Message.fromJson untuk $p harus isMe == true',
          );
        }
      },
    );

    test(
      'Skenario 8: Pesan masuk dari Customer (WhatsApp/channel lain) tetap dikenali sebagai Incoming (isMe=false)',
      () {
        final customerPayload = <String, dynamic>{
          'Id': '9100',
          'Msg': 'Permisi kak, mau tanya harga',
          'Dir': 1,
          'SdrMsg': 'you',
          'From': '6281234567890',
          'ChAccId': '101',
          'In': '2026-12-23T08:05:00Z',
        };

        expect(
          Message.isOutboundPayload(customerPayload, contactId: '5001'),
          isFalse,
        );
        final msg = Message.fromJson(
          customerPayload,
          'agent@nobox.ai',
          contactId: '5001',
        );
        expect(msg.isMe, isFalse);
      },
    );

    test(
      'Skenario 3, 4 & 10: ChatProvider.updateRoomFromSignalR mengenali update Web Nobox AI sebagai Outgoing tanpa unread atau status Customer',
      () {
        final provider = ChatProvider();
        provider.seedChatsForTest([
          ChatModel(
            id: 'room-ai-1',
            sender: 'Customer Andi',
            lastMessage: 'Permisi kak',
            time: '2026-12-23T08:00:00Z',
            status: 'Assigned',
            contactId: '5001',
            isLastMessageFromMe: false,
            needReply: true,
            unreadCount: 1,
          ),
        ]);

        // Simulasikan TerimaSubSpv dari Web Nobox AI (membawa IsNobox=1 / AgentId tanpa SdrMsg='me')
        provider.updateRoomFromSignalR({
          'Id': 'room-ai-1',
          'LastMsg': 'Halo, ada yang bisa kami bantu?',
          'TimeMsg': '2026-12-23T08:01:00Z',
          'IsNobox': 1,
          'AgentId': 42,
          'Uc': 0,
        });

        final updated = provider.chats.firstWhere((c) => c.id == 'room-ai-1');
        expect(updated.lastMessage, 'Halo, ada yang bisa kami bantu?');
        expect(updated.isLastMessageFromMe, isTrue);
        expect(updated.sdrMsg, 'me');
        expect(updated.needReply, isFalse);
        expect(updated.unreadCount, 0);
      },
    );
  });
}
