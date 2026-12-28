import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_settings_provider.dart';
import 'package:nobox_chat_basic/core/providers/locale_provider.dart';
import 'package:nobox_chat_basic/core/providers/theme_provider.dart';
import 'package:nobox_chat_basic/presentation/widgets/message_bubble_widget.dart';

Widget _wrapWithLocale({
  required LocaleProvider localeProvider,
  required Widget child,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
      ChangeNotifierProvider<ChatSettingsProvider>(
        create: (_) => ChatSettingsProvider(),
      ),
      ChangeNotifierProvider<LocaleProvider>.value(value: localeProvider),
    ],
    child: Consumer<LocaleProvider>(
      builder: (_, lp, __) => MaterialApp(
        locale: lp.materialLocale,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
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

  group('Localization Consistency (ID & EN)', () {
    testWidgets(
      'Read More / Show Less dan badge Diedit mengikuti bahasa ID & EN secara langsung',
      (tester) async {
        final localeProvider = LocaleProvider(
          initialDeviceLocale: const Locale('id'),
        );
        await localeProvider.ensureInitialized(
          deviceLocaleOverride: const Locale('id'),
        );

        final longText = List.generate(
          30,
          (i) => 'Ini adalah kalimat panjang nomor $i untuk menguji fitur baca selengkapnya.',
        ).join(' ');

        final msg = Message(
          id: '10',
          content: longText,
          isMe: false,
          isEdited: true,
          time: '10:00',
        );

        await tester.pumpWidget(
          _wrapWithLocale(
            localeProvider: localeProvider,
            child: MessageBubbleWidget(message: msg),
          ),
        );

        // 1. Bahasa Indonesia
        expect(find.text('Baca selengkapnya'), findsOneWidget);
        expect(find.text('Read more'), findsNothing);
        expect(find.text('diedit '), findsOneWidget);

        // 2. Ubah ke English saat aplikasi berjalan (tanpa restart)
        await localeProvider.setLocale(AppLocale.en);
        await tester.pumpAndSettle();

        expect(find.text('Read more'), findsOneWidget);
        expect(find.text('Baca selengkapnya'), findsNothing);
        expect(find.text('edited '), findsOneWidget);

        // 3. Tap Read more -> tampil Show less
        await tester.tap(find.text('Read more'));
        await tester.pumpAndSettle();

        expect(find.text('Show less'), findsOneWidget);
        expect(find.text('Lebih sedikit'), findsNothing);

        // 4. Kembalikan ke Indonesia -> tampil Lebih sedikit
        await localeProvider.setLocale(AppLocale.id);
        await tester.pumpAndSettle();

        expect(find.text('Lebih sedikit'), findsOneWidget);
        expect(find.text('Show less'), findsNothing);
      },
    );

    test('Semua key terjemahan yang ditambahkan tersedia pada ID dan EN', () async {
      final idProvider = LocaleProvider(
        initialDeviceLocale: const Locale('id'),
      );
      await idProvider.ensureInitialized(
        deviceLocaleOverride: const Locale('id'),
      );
      await idProvider.setLocale(AppLocale.id);

      final enProvider = LocaleProvider(
        initialDeviceLocale: const Locale('en'),
      );
      await enProvider.ensureInitialized(
        deviceLocaleOverride: const Locale('en'),
      );
      await enProvider.setLocale(AppLocale.en);

      const requiredKeys = [
        'read_more',
        'show_less',
        'edited_badge',
        'edited_badge_cap',
        'loading',
        'message_not_found',
        'failed_load_messages',
        'failed_load_video',
        'retry',
        'send',
        'reply',
        'message_copied',
        'loading_older_messages',
        'loading_previous_messages',
        'loading_archived_chats',
        'forward_in_nobox',
        'cannot_open_link',
        'message_not_synced_edit',
      ];

      for (final key in requiredKeys) {
        expect(
          idProvider.t(key),
          isNot(key),
          reason: 'Key "$key" belum ada di kamus ID',
        );
        expect(
          enProvider.t(key),
          isNot(key),
          reason: 'Key "$key" belum ada di kamus EN',
        );
      }

      expect(idProvider.t('read_more'), 'Baca selengkapnya');
      expect(enProvider.t('read_more'), 'Read more');
      expect(idProvider.t('show_less'), 'Lebih sedikit');
      expect(enProvider.t('show_less'), 'Show less');
      expect(idProvider.t('edited_badge_cap'), 'Diedit');
      expect(enProvider.t('edited_badge_cap'), 'Edited');
    });
  });
}
