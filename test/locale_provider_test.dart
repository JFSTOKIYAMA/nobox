import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';
import 'package:nobox_chat_basic/core/providers/locale_provider.dart';
import 'package:nobox_chat_basic/presentation/widgets/language_selection_dialog.dart';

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

  group('Deteksi Bahasa Perangkat & Persistensi LocaleProvider', () {
    test(
      'Skenario 1: Perangkat Bahasa Indonesia -> aplikasi menggunakan Bahasa Indonesia',
      () async {
        final provider = LocaleProvider(
          initialDeviceLocale: const Locale('id', 'ID'),
        );
        await provider.ensureInitialized(
          deviceLocaleOverride: const Locale('id', 'ID'),
        );

        expect(provider.locale, AppLocale.id);
        expect(provider.isIndonesian, isTrue);
        expect(provider.hasManualSelection, isFalse);
        expect(provider.materialLocale, const Locale('id'));
        expect(provider.t('tab_resolved'), 'Selesai');
      },
    );

    test(
      'Skenario 2: Perangkat Bahasa Inggris -> aplikasi menggunakan English',
      () async {
        final provider = LocaleProvider(
          initialDeviceLocale: const Locale('en', 'US'),
        );
        await provider.ensureInitialized(
          deviceLocaleOverride: const Locale('en', 'US'),
        );

        expect(provider.locale, AppLocale.en);
        expect(provider.isEnglish, isTrue);
        expect(provider.hasManualSelection, isFalse);
        expect(provider.materialLocale, const Locale('en'));
        expect(provider.t('tab_resolved'), 'Resolved');
      },
    );

    test(
      'Skenario 3: Bahasa perangkat tidak didukung -> fallback ke English',
      () async {
        final providerJa = LocaleProvider(
          initialDeviceLocale: const Locale('ja', 'JP'),
        );
        await providerJa.ensureInitialized(
          deviceLocaleOverride: const Locale('ja', 'JP'),
        );
        expect(providerJa.locale, AppLocale.en);

        final providerFr = LocaleProvider(
          initialDeviceLocale: const Locale('fr', 'FR'),
        );
        await providerFr.ensureInitialized(
          deviceLocaleOverride: const Locale('fr', 'FR'),
        );
        expect(providerFr.locale, AppLocale.en);
      },
    );

    test(
      'Skenario 6: Pilihan manual tetap tersimpan saat aplikasi dibuka kembali meski bahasa perangkat berbeda',
      () async {
        final firstSession = LocaleProvider(
          initialDeviceLocale: const Locale('en', 'US'),
        );
        await firstSession.ensureInitialized(
          deviceLocaleOverride: const Locale('en', 'US'),
        );
        await firstSession.setLocale(AppLocale.id);

        // Simulasikan restart dengan device locale English: pilihan manual 'id' harus menang
        final secondSession = LocaleProvider(
          initialDeviceLocale: const Locale('en', 'US'),
        );
        await secondSession.ensureInitialized(
          deviceLocaleOverride: const Locale('en', 'US'),
        );

        expect(secondSession.locale, AppLocale.id);
        expect(secondSession.hasManualSelection, isTrue);
      },
    );

    test(
      'Skenario 7: Preferensi bahasa tetap terjaga saat logout / ganti akun',
      () async {
        final localeProvider = LocaleProvider(
          initialDeviceLocale: const Locale('id', 'ID'),
        );
        await localeProvider.setLocale(AppLocale.en);

        final chatProvider = ChatProvider();
        await chatProvider.switchTenantContext('1001');
        chatProvider.clearChatDataForAccountSwitch();

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(LocaleProvider.localeStorageKey), 'en');

        final afterRelogin = LocaleProvider(
          initialDeviceLocale: const Locale('id', 'ID'),
        );
        await afterRelogin.ensureInitialized(
          deviceLocaleOverride: const Locale('id', 'ID'),
        );
        expect(afterRelogin.locale, AppLocale.en);
      },
    );
  });

  group('LanguageSelectionDialog & Perubahan UI Realtime', () {
    testWidgets(
      'Skenario 4, 5 & 8: Ganti Indonesia <-> English langsung mengubah UI dan konsisten saat pindah halaman',
      (tester) async {
        final localeProvider = LocaleProvider(
          initialDeviceLocale: const Locale('id', 'ID'),
        );
        await localeProvider.ensureInitialized(
          deviceLocaleOverride: const Locale('id', 'ID'),
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<LocaleProvider>.value(
            value: localeProvider,
            child: Consumer<LocaleProvider>(
              builder: (context, lp, _) {
                return MaterialApp(
                  locale: lp.materialLocale,
                  supportedLocales: const [Locale('id'), Locale('en')],
                  localizationsDelegates: const [
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  home: Builder(
                    builder: (homeCtx) => Scaffold(
                      appBar: AppBar(title: Text(homeCtx.tr('settings'))),
                      body: Column(
                        children: [
                          Text(homeCtx.tr('tab_unassigned')),
                          Text(homeCtx.tr('mark_as_resolved')),
                          ElevatedButton(
                            onPressed: () =>
                                LanguageSelectionDialog.show(homeCtx),
                            child: Text(homeCtx.tr('language')),
                          ),
                          ElevatedButton(
                            onPressed: () {
                              Navigator.push(
                                homeCtx,
                                MaterialPageRoute<void>(
                                  builder: (secondCtx) => Scaffold(
                                    body: Text(secondCtx.tr('forward_to')),
                                  ),
                                ),
                              );
                            },
                            child: const Text('Next Page'),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );

        // Awal: Bahasa Indonesia
        expect(find.text('Pengaturan'), findsOneWidget);
        expect(find.text('Belum Ditugaskan'), findsOneWidget);
        expect(find.text('Tandai Selesai'), findsOneWidget);

        // Skenario 4: Buka dialog bahasa & pilih English
        await tester.tap(find.text('Bahasa'));
        await tester.pumpAndSettle();
        expect(find.text('Bahasa Indonesia'), findsOneWidget);
        expect(find.text('English'), findsWidgets);

        await tester.tap(find.text('English').first);
        await tester.pumpAndSettle();

        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('Unassigned'), findsOneWidget);
        expect(find.text('Mark as Resolved'), findsOneWidget);

        // Skenario 8: Pindah halaman -> bahasa tetap English
        await tester.tap(find.text('Next Page'));
        await tester.pumpAndSettle();
        expect(find.text('Forward to...'), findsOneWidget);
        Navigator.of(tester.element(find.text('Forward to...'))).pop();
        await tester.pumpAndSettle();

        // Skenario 5: Ganti kembali dari English ke Bahasa Indonesia
        await tester.tap(find.text('Language'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bahasa Indonesia').first);
        await tester.pumpAndSettle();

        expect(find.text('Pengaturan'), findsOneWidget);
        expect(find.text('Belum Ditugaskan'), findsOneWidget);
        expect(find.text('Tandai Selesai'), findsOneWidget);
      },
    );
  });
}
