import 'package:flutter_test/flutter_test.dart';
import 'package:nobox_chat_basic/core/model/message.dart';

void main() {
  group('Realtime Private Chat Message Timestamp & Ordering', () {
    test(
      'Message.fromJson extracts rawTime from TimeMsg/MsgTime/Timestamp when In is empty or missing',
      () {
        final msgFromTimeMsg = Message.fromJson({
          'Id': '101',
          'Msg': 'Ya, produk masih tersedia.',
          'IsNobox': 1,
          'In': '',
          'TimeMsg': '2026-12-28T04:25:00Z',
        }, 'admin@nobox.ai');
        expect(msgFromTimeMsg.rawTime, '2026-12-28T04:25:00Z');
        expect(msgFromTimeMsg.isMe, isTrue);

        final msgFromTimestamp = Message.fromJson({
          'Id': '102',
          'Msg': 'Silakan dipesan kak.',
          'AgentId': 7,
          'Timestamp': '2026-12-28 04:26:00',
        }, 'admin@nobox.ai');
        expect(msgFromTimestamp.rawTime, '2026-12-28 04:26:00');
        expect(
          Message.parseTimestampMillis(msgFromTimestamp.rawTime),
          DateTime.utc(2026, 12, 28, 4, 26, 0).millisecondsSinceEpoch,
        );

        final msgSkipDefaultDate = Message.fromJson({
          'Id': '103',
          'Msg': 'Stok ready.',
          'AgentId': 7,
          'In': '0001-01-01T00:00:00',
          'MsgTime': '/Date(1798432000000)/',
        }, 'admin@nobox.ai');
        expect(msgSkipDefaultDate.rawTime, '/Date(1798432000000)/');
        expect(
          Message.parseTimestampMillis(msgSkipDefaultDate.rawTime),
          1798432000000,
        );
      },
    );

    test('parseTimestampMillis handles negative TZ offsets and numeric epochs', () {
      expect(
        Message.parseTimestampMillis('2026-12-28T04:25:00-05:00'),
        DateTime.utc(2026, 12, 28, 9, 25, 0).millisecondsSinceEpoch,
      );
      expect(
        Message.parseTimestampMillis('1798432000'),
        1798432000000,
      );
      expect(
        Message.parseTimestampMillis('1798432000123'),
        1798432000123,
      );
      expect(Message.parseTimestampMillis(''), 0);
    });

    test(
      'Pesan dari Nobox Web muncul tepat di bawah pesan terakhir customer',
      () {
        final messages = <Message>[
          Message(
            id: '10',
            content: 'Halo, apakah produk masih tersedia?',
            time: '28 Dec, 11:20',
            rawTime: '2026-12-28T04:20:00Z',
            isMe: false,
          ),
        ];

        final webReply = Message.fromJson({
          'Id': '11',
          'Msg': 'Ya, produk masih tersedia.',
          'IsNobox': 1,
          'AgentId': 42,
          'TimeMsg': '2026-12-28T04:21:00Z',
        }, 'admin@nobox.ai');

        Message.insertInChronologicalOrder(messages, webReply);

        expect(messages.length, 2);
        expect(messages[0].id, '10');
        expect(messages[0].isMe, isFalse);
        expect(messages[1].id, '11');
        expect(messages[1].isMe, isTrue);
        expect(messages[1].content, 'Ya, produk masih tersedia.');
      },
    );

    test(
      'Pesan realtime tanpa timestamp server tidak pernah ditempatkan di posisi paling atas (index 0)',
      () {
        final messages = <Message>[
          Message(
            id: '10',
            content: 'Pesan lama 1',
            time: '28 Dec, 11:00',
            rawTime: '2026-12-28T04:00:00Z',
            isMe: true,
          ),
          Message(
            id: '11',
            content: 'Halo, apakah produk masih tersedia?',
            time: '28 Dec, 11:20',
            rawTime: '2026-12-28T04:20:00Z',
            isMe: false,
          ),
        ];

        final undatedRealtime = Message(
          id: '12',
          content: 'Ya, produk masih tersedia.',
          time: '',
          rawTime: '',
          isMe: true,
        );

        Message.insertInChronologicalOrder(messages, undatedRealtime);

        expect(messages.map((m) => m.id).toList(), ['10', '11', '12']);
      },
    );

    test(
      'Beberapa pesan berurutan dari Nobox Web dan refresh/sort tetap konsisten',
      () {
        final messages = <Message>[
          Message(
            id: '100',
            content: 'Halo, apakah produk masih tersedia?',
            time: '28 Dec, 11:20',
            rawTime: '2026-12-28T04:20:00Z',
            isMe: false,
          ),
        ];

        // Dua pesan berurutan di detik yang sama dari Nobox Web
        final reply1 = Message.fromJson({
          'Id': '101',
          'Msg': 'Ya, produk masih tersedia.',
          'IsNobox': 1,
          'In': '2026-12-28T04:21:00Z',
        }, 'admin@nobox.ai');
        final reply2 = Message.fromJson({
          'Id': '102',
          'Msg': 'Mau pesan warna apa kak?',
          'IsNobox': 1,
          'In': '2026-12-28T04:21:00Z',
        }, 'admin@nobox.ai');
        final reply3 = Message.fromJson({
          'Id': '103',
          'Msg': 'Kami ada warna hitam dan putih.',
          'IsNobox': 1,
          'In': '2026-12-28T04:21:05Z',
        }, 'admin@nobox.ai');

        Message.insertInChronologicalOrder(messages, reply1);
        Message.insertInChronologicalOrder(messages, reply2);
        Message.insertInChronologicalOrder(messages, reply3);

        expect(
          messages.map((m) => m.id).toList(),
          ['100', '101', '102', '103'],
        );

        // Simulasi refresh/reload dari API (urut acak lalu di-sort dengan compareChronologically)
        final reloaded = [reply3, reply1, messages.first, reply2];
        reloaded.sort(Message.compareChronologically);
        expect(
          reloaded.map((m) => m.id).toList(),
          ['100', '101', '102', '103'],
        );
      },
    );
  });
}
