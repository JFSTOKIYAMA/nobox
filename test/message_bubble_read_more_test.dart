import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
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

Finder _findRichTextContaining(String substring) {
  return find.byWidgetPredicate(
    (widget) =>
        widget is RichText && widget.text.toPlainText().contains(substring),
  );
}

void main() {
  testWidgets('Short message does not show Baca selengkapnya', (tester) async {
    final msg = Message(
      id: '1',
      content: 'Halo, ini pesan singkat.',
      isMe: false,
      time: '10:00',
    );

    await tester.pumpWidget(
      _wrapWithProviders(MessageBubbleWidget(message: msg)),
    );

    expect(find.text('Baca selengkapnya'), findsNothing);
    expect(_findRichTextContaining('Halo, ini pesan singkat.'), findsOneWidget);
  });

  testWidgets('Long message collapses and expands on tap', (tester) async {
    final longText = List.generate(
      30,
      (i) => 'Ini adalah kalimat panjang nomor $i untuk menguji fitur baca selengkapnya.',
    ).join(' ');

    final msg = Message(
      id: '2',
      content: longText,
      isMe: false,
      time: '10:01',
    );

    await tester.pumpWidget(
      _wrapWithProviders(MessageBubbleWidget(message: msg)),
    );

    expect(find.text('Baca selengkapnya'), findsOneWidget);
    expect(find.text('Lebih sedikit'), findsNothing);
    expect(_findRichTextContaining('nomor 29'), findsNothing);

    await tester.tap(find.text('Baca selengkapnya'));
    await tester.pumpAndSettle();

    expect(find.text('Baca selengkapnya'), findsNothing);
    expect(find.text('Lebih sedikit'), findsOneWidget);
    expect(_findRichTextContaining('nomor 29'), findsOneWidget);

    await tester.ensureVisible(find.text('Lebih sedikit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lebih sedikit'));
    await tester.pumpAndSettle();

    expect(find.text('Baca selengkapnya'), findsOneWidget);
    expect(_findRichTextContaining('nomor 29'), findsNothing);
  });

  testWidgets('Multi-line message with >= 13 lines shows Baca selengkapnya', (
    tester,
  ) async {
    final multiLineText = List.generate(15, (i) => 'Baris ${i + 1}').join('\n');

    final msg = Message(
      id: '3',
      content: multiLineText,
      isMe: true,
      time: '10:02',
    );

    await tester.pumpWidget(
      _wrapWithProviders(MessageBubbleWidget(message: msg)),
    );

    expect(find.text('Baca selengkapnya'), findsOneWidget);
    expect(_findRichTextContaining('Baris 15'), findsNothing);

    await tester.tap(find.text('Baca selengkapnya'));
    await tester.pumpAndSettle();

    expect(_findRichTextContaining('Baris 15'), findsOneWidget);
    expect(find.text('Lebih sedikit'), findsOneWidget);
  });
}
