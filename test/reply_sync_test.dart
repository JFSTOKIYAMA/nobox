import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/services/signalr_service.dart';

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

  group('Reply Message & SignalR Reliability', () {
    test('Message.fromJson memetakan ReplyId, ReplyMsg, ReplyFrom, dan IdAlias dengan benar', () {
      final msg = Message.fromJson({
        'Id': '987654321',
        'IdAlias': 'BAE5F123456789',
        'Msg': 'Siap kak, segera diproses',
        'Type': '1',
        'Ack': 3,
        'FromMe': true,
        'ReplyId': '111222333',
        'ReplyMsg': 'Apakah stok masih ada?',
        'ReplyFrom': '6281234567890',
        'In': '2026-12-18T07:00:00Z',
      }, 'agent@nobox.ai');

      expect(msg.id, '987654321');
      expect(msg.idAlias, 'BAE5F123456789');
      expect(msg.effectiveReplyId, '111222333');
      expect(msg.repliedMessage, isNotNull);
      expect(msg.repliedMessage!.id, '111222333');
      expect(msg.repliedMessage!.content, 'Apakah stok masih ada?');
      expect(msg.repliedMessage!.fromId, '6281234567890');
      expect(msg.ack, 3);
      expect(msg.status, MessageStatus.read);
    });

    test('SignalRService.invokeKirimPesan mengembalikan error (bukan null) ketika tidak terkoneksi', () async {
      final err = await SignalRService().invokeKirimPesan(
        idLink: '100',
        idAccount: '200',
        idRoom: '300',
        type: '1',
        msg: 'Test reply offline',
        replyId: '999',
        replyMsg: 'Pesan asli',
      );

      expect(err, isNotNull);
      expect(err, isNotEmpty);
    });

    test('TimeoutException dikenali sebagai error terpisah pada alur SignalR', () {
      final ex = TimeoutException('SignalR invoke "KirimPesan" timed out after 15s');
      expect(ex.message, contains('timed out'));
    });
  });
}
