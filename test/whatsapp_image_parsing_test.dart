import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:nobox_chat_basic/core/model/message.dart';

void main() {
  group('Message.fromJson WhatsApp photo parsing', () {
    test('parses photo with Files list and caption', () {
      final msg = Message.fromJson({
        'Id': '1001',
        'Type': 3,
        'Msg': 'Ini foto produknya kak',
        'From': '6281234567890',
        'In': '2026-12-14T08:50:00Z',
        'Files': [
          {
            'Filename': 'temporary/wa_photo_1.jpg',
            'OriginalName': 'photo.jpg',
          },
        ],
      }, 'agent@nobox.ai');

      expect(msg.messageType, MessageType.image);
      expect(
        msg.imageUrl,
        'https://id.nobox.ai/upload/temporary/wa_photo_1.jpg',
      );
      expect(msg.content, 'Ini foto produknya kak');
      expect(msg.isMe, isFalse);
    });

    test('parses photo with Files as JSON string and no caption', () {
      final msg = Message.fromJson({
        'Id': '1002',
        'Type': '3',
        'Msg': 'null',
        'From': '6281234567890',
        'In': '2026-12-14T08:51:00Z',
        'Files': jsonEncode([
          {'Filename': 'temporary/wa_photo_2.png'},
        ]),
      }, 'agent@nobox.ai');

      expect(msg.messageType, MessageType.image);
      expect(
        msg.imageUrl,
        'https://id.nobox.ai/upload/temporary/wa_photo_2.png',
      );
      expect(msg.content, '📷 Photo');
    });

    test('parses photo with signed URL query params and Attachment map', () {
      final msg = Message.fromJson({
        'Id': '1003',
        'BodyType': '3',
        'Msg': 'undefined',
        'From': '6281234567890',
        'In': '2026-12-14T08:52:00Z',
        'Attachment': {
          'url': 'https://cdn.example.com/media/img.jpg?oh=abc123&oe=456',
        },
      }, 'agent@nobox.ai');

      expect(msg.messageType, MessageType.image);
      expect(
        msg.imageUrl,
        'https://cdn.example.com/media/img.jpg?oh=abc123&oe=456',
      );
      expect(msg.content, '📷 Photo');
    });

    test('extracts caption when Msg is JSON attachment string', () {
      final msg = Message.fromJson({
        'Id': '1004',
        'Type': '3',
        'Msg': jsonEncode({
          'Filename': 'temporary/wa_photo_3.jpg',
          'Caption': 'Bukti transfer',
        }),
        'Files': [
          {'Filename': 'temporary/wa_photo_3.jpg'},
        ],
        'From': '6281234567890',
        'In': '2026-12-14T08:53:00Z',
      }, 'agent@nobox.ai');

      expect(msg.messageType, MessageType.image);
      expect(
        msg.imageUrl,
        'https://id.nobox.ai/upload/temporary/wa_photo_3.jpg',
      );
      expect(msg.content, 'Bukti transfer');
    });
  });
}
