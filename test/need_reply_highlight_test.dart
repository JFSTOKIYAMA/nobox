import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/conversation.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';
import 'package:nobox_chat_basic/core/utils/need_reply_highlight.dart';

ChatModel _chat({
  required String id,
  bool needReply = false,
  int unreadCount = 0,
  bool isLastMessageFromMe = false,
  String sdrMsg = 'you',
}) {
  return ChatModel(
    id: id,
    sender: 'Budi',
    lastMessage: 'Halo',
    time: '2026-12-10T08:00:00Z',
    unreadCount: unreadCount,
    needReply: needReply,
    isLastMessageFromMe: isLastMessageFromMe,
    sdrMsg: sdrMsg,
    status: 'Unassigned',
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

  group('Need Reply highlight rule', () {
    test('merah saat Need Reply ON, unread, dan pesan terakhir customer', () {
      expect(
        shouldHighlightNeedReply(
          _chat(id: '1', needReply: true, unreadCount: 2, sdrMsg: 'you'),
        ),
        isTrue,
      );
      expect(
        shouldHighlightNeedReply(
          _chat(id: '2', needReply: true, unreadCount: 1, sdrMsg: ''),
        ),
        isTrue,
      );
    });

    test('tidak merah saat chat sudah dibuka (unread 0)', () {
      expect(
        shouldHighlightNeedReply(
          _chat(id: '1', needReply: true, unreadCount: 0, sdrMsg: 'you'),
        ),
        isFalse,
      );
    });

    test('tidak merah saat sudah dibalas / terakhir dari agen', () {
      expect(
        shouldHighlightNeedReply(
          _chat(
            id: '1',
            needReply: true,
            unreadCount: 2,
            isLastMessageFromMe: true,
            sdrMsg: 'me',
          ),
        ),
        isFalse,
      );
      expect(
        shouldHighlightNeedReply(
          _chat(id: '2', needReply: true, unreadCount: 2, sdrMsg: 'me'),
        ),
        isFalse,
      );
    });

    test('tidak merah saat Need Reply OFF', () {
      expect(
        shouldHighlightNeedReply(
          _chat(id: '1', needReply: false, unreadCount: 3, sdrMsg: 'you'),
        ),
        isFalse,
      );
    });
  });

  group('Parsing Need Reply dari server', () {
    test('menerima int, bool, dan string pada key IsNeedReply/NeedReply', () {
      final intConv = Conversation.fromJson({
        'Id': '1',
        'CtRealNm': 'Budi',
        'LastMsg': 'Halo',
        'SdrMsg': 'you',
        'Uc': 2,
        'IsNeedReply': 1,
      });
      expect(intConv.needReply, isTrue);
      expect(intConv.isLastMessageFromMe, isFalse);

      final boolConv = Conversation.fromJson({
        'Id': '2',
        'CtRealNm': 'Budi',
        'LastMsg': 'Halo',
        'SdrMsg': 'you',
        'NeedReply': true,
      });
      expect(boolConv.needReply, isTrue);

      final stringConv = Conversation.fromJson({
        'Id': '3',
        'CtRealNm': 'Budi',
        'LastMsg': 'Halo',
        'SdrMsg': 'you',
        'IsNeedReply': 'true',
      });
      expect(stringConv.needReply, isTrue);
    });

    test('menerima Need Reply dari payload nested Room', () {
      final nestedConv = Conversation.fromJson({
        'Id': '4',
        'Room': {'IsNeedReply': '1', 'SdrMsg': 'you'},
        'ContactReal': {'CtRealNm': 'Budi'},
      });
      expect(nestedConv.needReply, isTrue);
    });

    test('false jika pesan terakhir dari agen / isLastMessageFromMe', () {
      final fromMe = Conversation.fromJson({
        'Id': '5',
        'CtRealNm': 'Budi',
        'LastMsg': 'Balasan',
        'SdrMsg': 'me',
        'IsNeedReply': 1,
      });
      expect(fromMe.isLastMessageFromMe, isTrue);
      expect(fromMe.needReply, isFalse);

      final flagString = Conversation.fromJson({
        'Id': '6',
        'CtRealNm': 'Budi',
        'LastMsg': 'Balasan',
        'IsMeLast': 'true',
        'IsNeedReply': '1',
      });
      expect(flagString.isLastMessageFromMe, isTrue);
      expect(flagString.needReply, isFalse);
    });

    test('extractNeedReplyFlag membaca string dan payload nested', () {
      expect(extractNeedReplyFlag({'IsNeedReply': '1'}), isTrue);
      expect(extractNeedReplyFlag({'NeedReply': 0}), isFalse);
      expect(
        extractNeedReplyFlag({
          'Room': {'IsNeedReply': 'true'},
        }),
        isTrue,
      );
      expect(extractNeedReplyFlag({'Id': '1'}), isNull);
    });
  });

  group('Sinkronisasi state Need Reply di ChatProvider', () {
    test(
      'markAsRead membersihkan unread di _chats dan _allMasterChats',
      () async {
        final provider = ChatProvider();
        provider.seedChatsForTest([
          _chat(id: 'room-1', needReply: true, unreadCount: 3),
        ]);

        expect(shouldHighlightNeedReply(provider.chats.first), isTrue);

        provider.markAsRead('room-1');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(provider.chats.first.unreadCount, 0);
        expect(provider.allMasterChats.first.unreadCount, 0);
        expect(shouldHighlightNeedReply(provider.chats.first), isFalse);
      },
    );

    test(
      'SignalR menerima NeedReply string dan menerapkannya ke chats + master',
      () {
        final provider = ChatProvider();
        provider.seedChatsForTest([
          _chat(id: 'room-2', needReply: false, unreadCount: 1),
        ]);

        provider.updateRoomFromSignalR({
          'Id': 'room-2',
          'IsNeedReply': '1',
          'Uc': 2,
          'SdrMsg': 'you',
          'LastMsg': 'Pesan baru',
        });

        final inChats = provider.chats.firstWhere((c) => c.id == 'room-2');
        final inMaster = provider.allMasterChats.firstWhere(
          (c) => c.id == 'room-2',
        );
        expect(inChats.needReply, isTrue);
        expect(inMaster.needReply, isTrue);
        expect(shouldHighlightNeedReply(inChats), isTrue);
      },
    );

    test('balasan agen via SignalR mematikan Need Reply', () {
      final provider = ChatProvider();
      provider.seedChatsForTest([
        _chat(id: 'room-3', needReply: true, unreadCount: 2),
      ]);

      provider.updateRoomFromSignalR({
        'Id': 'room-3',
        'IsNeedReply': 0,
        'Uc': 0,
        'SdrMsg': 'me',
        'LastMsg': 'Sudah kami balas',
      });

      final inChats = provider.chats.firstWhere((c) => c.id == 'room-3');
      final inMaster = provider.allMasterChats.firstWhere(
        (c) => c.id == 'room-3',
      );
      expect(inChats.needReply, isFalse);
      expect(inMaster.needReply, isFalse);
      expect(inChats.isLastMessageFromMe, isTrue);
      expect(shouldHighlightNeedReply(inChats), isFalse);
    });

    test('pesan masuk via TerimaPesan menandai Need Reply + unread', () {
      final provider = ChatProvider();
      provider.seedChatsForTest([
        _chat(id: 'room-4', needReply: false, unreadCount: 0),
      ]);

      provider.handleTerimaPesanSync(
        'room-4',
        isMe: false,
        msgText: 'Halo, saya mau tanya',
      );

      final inChats = provider.chats.firstWhere((c) => c.id == 'room-4');
      final inMaster = provider.allMasterChats.firstWhere(
        (c) => c.id == 'room-4',
      );
      expect(inChats.needReply, isTrue);
      expect(inMaster.needReply, isTrue);
      expect(inChats.unreadCount, greaterThan(0));
      expect(shouldHighlightNeedReply(inChats), isTrue);
    });

    test('balasan dari aplikasi mematikan Need Reply di chats + master', () {
      final provider = ChatProvider();
      provider.seedChatsForTest([
        _chat(id: 'room-5', needReply: true, unreadCount: 2),
      ]);

      provider.updateLocalLastMessage(
        'room-5',
        'Terima kasih, sudah kami bantu',
        isFromMe: true,
      );

      final inChats = provider.chats.firstWhere((c) => c.id == 'room-5');
      final inMaster = provider.allMasterChats.firstWhere(
        (c) => c.id == 'room-5',
      );
      expect(inChats.needReply, isFalse);
      expect(inMaster.needReply, isFalse);
      expect(inChats.unreadCount, 0);
      expect(inMaster.unreadCount, 0);
      expect(shouldHighlightNeedReply(inChats), isFalse);
    });

    test(
      'toggle OFF mempertahankan unreadCount tetapi mematikan highlight merah',
      () async {
        final provider = ChatProvider();
        provider.seedChatsForTest([
          _chat(id: 'room-6', needReply: true, unreadCount: 4),
          _chat(id: 'room-7', needReply: true, unreadCount: 2),
          _chat(id: 'room-8', needReply: true, unreadCount: 0),
        ]);

        // 1. Need Reply ON: Unread merah, Read normal
        expect(provider.needReplyEnabled, isTrue);
        expect(
          shouldHighlightNeedReply(
            provider.chats[0],
            needReplyEnabled: provider.needReplyEnabled,
          ),
          isTrue,
        );
        expect(
          shouldHighlightNeedReply(
            provider.chats[1],
            needReplyEnabled: provider.needReplyEnabled,
          ),
          isTrue,
        );
        expect(
          shouldHighlightNeedReply(
            provider.chats[2],
            needReplyEnabled: provider.needReplyEnabled,
          ),
          isFalse,
        );

        // 2. Need Reply OFF: Semua chat normal meski masih Unread
        await provider.setNeedReplyEnabled(false);
        expect(provider.needReplyEnabled, isFalse);
        for (final c in provider.chats) {
          expect(
            shouldHighlightNeedReply(
              c,
              needReplyEnabled: provider.needReplyEnabled,
            ),
            isFalse,
          );
        }
        expect(provider.chats[0].unreadCount, 4);
        expect(provider.chats[1].unreadCount, 2);

        // 3. Need Reply ON kembali: Unread kembali merah, Read tetap normal
        await provider.setNeedReplyEnabled(true);
        expect(
          shouldHighlightNeedReply(
            provider.chats[0],
            needReplyEnabled: provider.needReplyEnabled,
          ),
          isTrue,
        );
        expect(
          shouldHighlightNeedReply(
            provider.chats[1],
            needReplyEnabled: provider.needReplyEnabled,
          ),
          isTrue,
        );
        expect(
          shouldHighlightNeedReply(
            provider.chats[2],
            needReplyEnabled: provider.needReplyEnabled,
          ),
          isFalse,
        );
      },
    );
  });
}
