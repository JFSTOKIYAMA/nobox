import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nobox_chat_basic/core/model/conversation.dart';
import 'package:nobox_chat_basic/core/model/message.dart';
import 'package:nobox_chat_basic/core/providers/chat_provider.dart';
import 'package:nobox_chat_basic/core/providers/locale_provider.dart';
import 'package:nobox_chat_basic/presentation/widgets/forward_target_dialog.dart';

List<ChatModel> _sampleChats() => [
  ChatModel(
    id: 'room-current',
    sender: 'Current Chat',
    lastMessage: 'Pesan saat ini',
    time: '2026-12-23T08:00:00Z',
    ctRealId: '628000000000',
    extId: '628000000000',
    channelName: 'WA Official',
    channelType: 'WhatsApp',
    accountId: '10',
  ),
  ChatModel(
    id: 'room-andi',
    sender: 'Andi Wijaya',
    lastMessage: 'Halo kak',
    time: '2026-12-23T08:01:00Z',
    ctRealId: '6281234567890',
    extId: '6281234567890',
    channelName: 'WA Sales',
    channelType: 'WhatsApp',
    accountId: '10',
  ),
  ChatModel(
    id: 'room-budi',
    sender: 'Budi Santoso',
    lastMessage: 'Siap',
    time: '2026-12-23T08:02:00Z',
    ctRealId: '6289876543210',
    extId: '6289876543210',
    channelName: 'WA Support',
    channelType: 'WhatsApp',
    accountId: '10',
  ),
  ChatModel(
    id: 'room-grup',
    sender: 'Tim Operasional',
    lastMessage: 'Update',
    time: '2026-12-23T08:03:00Z',
    isGroup: true,
    groupId: 'grp-1',
    groupName: 'Tim Operasional',
    channelName: 'Telegram Bot',
    channelType: 'Telegram',
    accountId: '11',
  ),
];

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

  group('ForwardTargetDialog Search Bar Widget Tests', () {
    testWidgets(
      'Skenario 1-7 & 9: Tampil semua target, cari nama/nomor/parsial, clear, empty state, anti-duplikasi, dan pilih target',
      (tester) async {
        final provider = ChatProvider();
        final chatsWithDuplicate = [
          ..._sampleChats(),
          _sampleChats()[1], // Duplikat room-andi
        ];
        ChatModel? selectedTarget;

        await tester.pumpWidget(
          ChangeNotifierProvider<LocaleProvider>(
            create: (_) => LocaleProvider(
              initialDeviceLocale: const Locale('id', 'ID'),
            ),
            child: MaterialApp(
              home: Scaffold(
                body: ForwardTargetDialog(
                  chats: chatsWithDuplicate,
                  currentChatId: 'room-current',
                  chatProvider: provider,
                  onTargetSelected: (target) {
                    selectedTarget = target;
                  },
                ),
              ),
            ),
          ),
        );

        // Skenario 1: Membuka Forward Pesan tanpa pencarian menampilkan semua target (kecuali currentChatId)
        expect(find.text('Cari akun atau nama kontak...'), findsOneWidget);
        expect(find.text('Current Chat'), findsNothing);
        expect(find.text('Andi Wijaya'), findsOneWidget); // Skenario 9: tidak duplikat
        expect(find.text('Budi Santoso'), findsOneWidget);
        expect(find.text('Tim Operasional'), findsOneWidget);

        // Skenario 2: Mencari berdasarkan nama kontak
        final searchField = find.byKey(const ValueKey('forward_search_field'));
        await tester.enterText(searchField, 'Budi Santoso');
        await tester.pump();
        expect(
          find.descendant(
            of: find.byType(ListTile),
            matching: find.text('Budi Santoso'),
          ),
          findsOneWidget,
        );
        expect(find.text('Andi Wijaya'), findsNothing);
        expect(find.text('Tim Operasional'), findsNothing);

        // Skenario 3: Mencari berdasarkan nomor WhatsApp (08... cocok dengan 628...)
        await tester.enterText(searchField, '081234567890');
        await tester.pump();
        expect(find.text('Andi Wijaya'), findsOneWidget);
        expect(find.text('Budi Santoso'), findsNothing);

        // Skenario 4: Mencari dengan sebagian kata atau angka
        await tester.enterText(searchField, '9876');
        await tester.pump();
        expect(find.text('Budi Santoso'), findsOneWidget);
        expect(find.text('Andi Wijaya'), findsNothing);

        await tester.enterText(searchField, 'Operas');
        await tester.pump();
        expect(find.text('Tim Operasional'), findsOneWidget);
        expect(find.text('Budi Santoso'), findsNothing);

        // Skenario 5: Menghapus kata pencarian via tombol Clear mengembalikan daftar normal
        final clearBtn = find.byKey(const ValueKey('forward_search_clear_btn'));
        expect(clearBtn, findsOneWidget);
        await tester.tap(clearBtn);
        await tester.pump();
        expect(find.text('Andi Wijaya'), findsOneWidget);
        expect(find.text('Budi Santoso'), findsOneWidget);
        expect(find.text('Tim Operasional'), findsOneWidget);

        // Skenario 6: Mencari akun yang tidak tersedia menampilkan empty state
        await tester.enterText(searchField, 'Kontak Tidak Ada 999');
        await tester.pump();
        expect(
          find.text('Akun atau percakapan tidak ditemukan'),
          findsOneWidget,
        );
        expect(find.text('Andi Wijaya'), findsNothing);

        // Skenario 7: Memilih akun hasil pencarian meneruskan target yang tepat
        await tester.enterText(searchField, 'Andi');
        await tester.pump();
        await tester.tap(find.text('Andi Wijaya'));
        await tester.pump();
        expect(selectedTarget?.id, 'room-andi');
      },
    );
  });

  group('Forward Search Tenant Isolation', () {
    test(
      'Skenario 8: Pencarian hanya mencakup percakapan pada tenant yang sedang aktif',
      () async {
        final provider = ChatProvider();

        await provider.switchTenantContext('tenant-A');
        provider.seedChatsForTest([
          Conversation.fromJson({
            'Id': 'room-a1',
            'CtRealNm': 'Andi Tenant A',
            'CtIdExt': '628111111111',
            'ChId': 1,
            'AccId': 101,
          }).toChatModel(),
        ]);

        final resTenantA = filterForwardTargetChats(
          chats: provider.chats,
          query: 'Andi',
          resolveDisplayName: provider.getSavedContactName,
        );
        expect(resTenantA.map((c) => c.id), ['room-a1']);

        // Pindah ke Tenant B: data Tenant A tidak boleh muncul
        await provider.switchTenantContext('tenant-B');
        provider.seedChatsForTest([
          Conversation.fromJson({
            'Id': 'room-b1',
            'CtRealNm': 'Budi Tenant B',
            'CtIdExt': '628222222222',
            'ChId': 1,
            'AccId': 202,
          }).toChatModel(),
        ]);

        final resTenantBSearchA = filterForwardTargetChats(
          chats: provider.chats,
          query: 'Andi',
          resolveDisplayName: provider.getSavedContactName,
        );
        expect(resTenantBSearchA, isEmpty);

        final resTenantBSearchB = filterForwardTargetChats(
          chats: provider.chats,
          query: 'Budi',
          resolveDisplayName: provider.getSavedContactName,
        );
        expect(resTenantBSearchB.map((c) => c.id), ['room-b1']);
      },
    );
  });
}
