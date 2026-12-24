import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/services/chat_service.dart';
import 'package:nobox_chat_basic/core/providers/chat_settings_provider.dart';
import 'package:nobox_chat_basic/core/providers/theme_provider.dart';
import 'package:nobox_chat_basic/presentation/widgets/message_bubble_widget.dart';

Widget _wrapWithProviders(Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
      ChangeNotifierProvider<ChatSettingsProvider>(
        create: (_) => ChatSettingsProvider(),
      ),
    ],
    child: MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  group('Official edit flag parsing', () {
    test('accepts boolean, int, and case-insensitive string flags', () {
      final payloads = <Map<String, dynamic>>[
        {'Id': '1', 'Msg': 'baru', 'IsEdited': true},
        {'Id': '2', 'Msg': 'baru', 'IsEdited': 1},
        {'Id': '3', 'Msg': 'baru', 'IsEdited': 'True'},
        {'Id': '4', 'Msg': 'baru', 'IsEdited': ' TRUE '},
        {'Id': '5', 'Msg': 'baru', 'isEdited': '1'},
        {'Id': '6', 'Msg': 'baru', 'is_edited': true},
        {'Id': '7', 'Msg': 'baru', 'Edited': 'true'},
        {'Id': '8', 'Msg': 'baru', 'IsEdit': 1},
        {'Id': '9', 'Msg': 'baru', 'is_edit': 'True'},
        {'Id': '10', 'Msg': 'baru', 'Edit': true},
      ];

      for (final payload in payloads) {
        final msg = Message.fromJson(payload, 'agent@nobox.ai');
        expect(
          msg.isEdited,
          isTrue,
          reason: 'Payload ${payload['Id']} harus terdeteksi sebagai edited',
        );
        expect(msg.content, 'baru');
      }
    });

    test('accepts valid edit timestamp fields', () {
      final msg = Message.fromJson({
        'Id': '11',
        'Msg': 'teks terbaru',
        'EditDate': '2026-12-16T08:10:00Z',
      }, 'agent@nobox.ai');

      expect(msg.isEdited, isTrue);
      expect(msg.content, 'teks terbaru');
    });

    test('ignores invalid edit dates and non-edit flags', () {
      final payloads = <Map<String, dynamic>>[
        {'Id': '20', 'Msg': 'normal', 'IsEdited': false},
        {'Id': '21', 'Msg': 'normal', 'IsEdited': 0},
        {'Id': '22', 'Msg': 'normal', 'IsEdited': 'false'},
        {'Id': '23', 'Msg': 'normal', 'EditDate': '0001-01-01T00:00:00'},
        {'Id': '24', 'Msg': 'normal', 'EditDate': '0'},
        {'Id': '25', 'Msg': 'normal', 'EditedAt': 'null'},
      ];

      for (final payload in payloads) {
        final msg = Message.fromJson(payload, 'agent@nobox.ai');
        expect(
          msg.isEdited,
          isFalse,
          reason: 'Payload ${payload['Id']} bukan pesan diedit',
        );
      }
    });

    test('Type 14 contact message is not treated as edited', () {
      final msg = Message.fromJson({
        'Id': '30',
        'Msg': 'BEGIN:VCARD\nFN:Customer\nEND:VCARD',
        'Type': 14,
      }, 'agent@nobox.ai');

      expect(msg.isEdited, isFalse);
      expect(Message.hasOfficialEditFlag({'Type': 14, 'Msg': 'contact'}), isFalse);
    });

    test('consecutive normal new messages stay not edited', () {
      final messages = List.generate(5, (i) {
        return Message.fromJson({
          'Id': '40$i',
          'Msg': 'Pesan beruntun $i',
          'From': '6281234567890',
          'In': '2026-12-16T08:0$i:00Z',
          'Type': '1',
        }, 'agent@nobox.ai');
      });

      expect(messages.every((m) => !m.isEdited), isTrue);
      expect(messages.map((m) => m.content).toList(), [
        'Pesan beruntun 0',
        'Pesan beruntun 1',
        'Pesan beruntun 2',
        'Pesan beruntun 3',
        'Pesan beruntun 4',
      ]);
    });

    test('detects WhatsApp protocolMessage edit and extracts new text', () {
      final raw = jsonEncode({
        'key': {
          'remoteJid': '6281234567890@s.whatsapp.net',
          'fromMe': false,
          'id': 'NEW-PROTO-ID',
        },
        'message': {
          'protocolMessage': {
            'key': {
              'remoteJid': '6281234567890@s.whatsapp.net',
              'fromMe': false,
              'id': 'OLD-MSG-ID',
            },
            'type': 14,
            'editedMessage': {'conversation': 'Isi pesan yang diedit'},
          },
        },
      });

      final msg = Message.fromJson({
        'Id': '50',
        'Msg': raw,
        'From': '6281234567890',
        'In': '2026-12-16T08:15:00Z',
      }, 'agent@nobox.ai');

      expect(msg.isEdited, isTrue);
      expect(msg.editTargetId, 'OLD-MSG-ID');
      expect(msg.content, 'Isi pesan yang diedit');
    });

    test('non-edit protocolMessage is not treated as edited', () {
      final raw = jsonEncode({
        'key': {'id': 'NEW-ID'},
        'message': {
          'protocolMessage': {
            'key': {'id': 'TARGET-ID'},
            'type': 0,
            'message': {
              'extendedTextMessage': {'text': 'bukan edit'},
            },
          },
        },
      });

      final info = Message.extractEditInfo(raw);
      expect(info.isEdit, isFalse);
      expect(info.text, isNull);

      final msg = Message.fromJson({
        'Id': '51',
        'Msg': raw,
        'From': '6281234567890',
        'In': '2026-12-16T08:16:00Z',
      }, 'agent@nobox.ai');
      expect(msg.isEdited, isFalse);
    });

    test('toMap and fromMap preserve isEdited for reload', () {
      final original = Message(
        id: '60',
        content: 'Setelah diedit',
        isMe: false,
        time: '08:20',
        isEdited: true,
      );
      final restored = Message.fromMap(original.toMap());
      expect(restored.isEdited, isTrue);
      expect(restored.content, 'Setelah diedit');
    });
  });

  group('In-place edit detection', () {
    test('isMeaningfulTextEdit only accepts real text changes', () {
      expect(
        Message.isMeaningfulTextEdit('Halo', 'Halo, sudah diedit'),
        isTrue,
      );
      expect(Message.isMeaningfulTextEdit('Halo', 'Halo'), isFalse);
      expect(Message.isMeaningfulTextEdit('', 'Halo'), isFalse);
      expect(Message.isMeaningfulTextEdit('Halo', ''), isFalse);
      expect(
        Message.isMeaningfulTextEdit(kUnsupportedWhatsAppLabel, 'Halo'),
        isFalse,
      );
      expect(Message.isMeaningfulTextEdit('{"msg":"x"}', 'Halo'), isFalse);
      expect(Message.isMeaningfulTextEdit('Halo', '[{"x":1}]'), isFalse);
    });

    test('same-id server text change counts as edit, new message does not', () {
      expect(
        Message.isMeaningfulServerEdit(
          existingContent: 'Halo',
          incomingContent: 'Halo (diedit)',
          sameServerIdentity: true,
          existingIsEdited: false,
          recentlyLocallyEdited: false,
        ),
        isTrue,
      );
      expect(
        Message.isMeaningfulServerEdit(
          existingContent: 'Halo',
          incomingContent: 'Pesan baru',
          sameServerIdentity: false,
          existingIsEdited: false,
          recentlyLocallyEdited: false,
        ),
        isFalse,
      );
      expect(
        Message.isMeaningfulServerEdit(
          existingContent: 'Halo (diedit)',
          incomingContent: 'Halo',
          sameServerIdentity: true,
          existingIsEdited: true,
          recentlyLocallyEdited: true,
        ),
        isFalse,
      );
    });

    test(
      'non-edit TargetId/OriginalId do not mark message as edited or set editTargetId',
      () {
        final payloads = <Map<String, dynamic>>[
          {'Id': '80', 'Msg': 'biasa', 'TargetId': '79'},
          {'Id': '81', 'Msg': 'biasa', 'OriginalId': '80'},
        ];
        for (final payload in payloads) {
          final msg = Message.fromJson(payload, 'agent@nobox.ai');
          expect(msg.isEdited, isFalse);
          expect(msg.editTargetId, isNull);
        }
      },
    );

    test('OldMsg and EditedBy fields alone are not treated as edit', () {
      final msg = Message.fromJson({
        'Id': '82',
        'Msg': 'Pesan biasa',
        'OldMsg': 'teks lama',
        'EditedBy': 'agent',
        'OriginalMsg': 'teks asli',
      }, 'agent@nobox.ai');
      expect(msg.isEdited, isFalse);
    });

    test('official edit flag with TargetId resolves editTargetId', () {
      final msg = Message.fromJson({
        'Id': '90',
        'Msg': 'Isi baru',
        'IsEdited': 1,
        'TargetId': '88',
      }, 'agent@nobox.ai');
      expect(msg.isEdited, isTrue);
      expect(msg.editTargetId, '88');
    });

    test('toMap/fromMap preserve edited flag and target id', () {
      final original = Message(
        id: '91',
        content: 'Diedit',
        isMe: false,
        time: '08:40',
        isEdited: true,
        editTargetId: '88',
      );
      final restored = Message.fromMap(original.toMap());
      expect(restored.isEdited, isTrue);
      expect(restored.editTargetId, '88');
      expect(restored.content, 'Diedit');
    });
  });

  group('MessageBubbleWidget edited badge', () {
    testWidgets('shows diedit badge only when isEdited is true', (tester) async {
      final edited = Message(
        id: '70',
        content: 'Pesan sudah diedit',
        isMe: false,
        time: '08:30',
        isEdited: true,
      );
      await tester.pumpWidget(
        _wrapWithProviders(MessageBubbleWidget(message: edited)),
      );
      expect(find.text('diedit '), findsOneWidget);

      final normal = Message(
        id: '71',
        content: 'Pesan biasa',
        isMe: false,
        time: '08:31',
      );
      await tester.pumpWidget(
        _wrapWithProviders(MessageBubbleWidget(message: normal)),
      );
      await tester.pumpAndSettle();
      expect(find.text('diedit '), findsNothing);
    });
  });

  group('Backend InteractiveType: 99 edit contract', () {
    test('Message.fromJson recognizes InteractiveType: 99 as edited', () {
      final msgInt = Message.fromJson({
        'Id': '901',
        'Msg': 'Isi pesan setelah edit',
        'InteractiveType': 99,
      }, 'agent@nobox.ai');
      expect(msgInt.isEdited, isTrue);
      expect(msgInt.content, 'Isi pesan setelah edit');

      final msgStr = Message.fromJson({
        'Id': '902',
        'Msg': 'Edit string',
        'interactiveType': '99',
      }, 'agent@nobox.ai');
      expect(msgStr.isEdited, isTrue);
      expect(msgStr.content, 'Edit string');

      final msgNormal = Message.fromJson({
        'Id': '903',
        'Msg': 'Pesan interaktif biasa',
        'InteractiveType': 1,
      }, 'agent@nobox.ai');
      expect(msgNormal.isEdited, isFalse);
    });

    test('ChatService.buildUpdateMessageEntity sets InteractiveType: 99', () {
      final entity = ChatService.buildUpdateMessageEntity(
        newText: 'Teks terbaru',
        roomId: 12345,
        idAlias: 'WAMID-123',
      );
      expect(entity, {
        'Msg': 'Teks terbaru',
        'InteractiveType': 99,
        'IsEdited': 1,
        'RoomId': 12345,
        'IdAlias': 'WAMID-123',
      });
    });
  });
}
