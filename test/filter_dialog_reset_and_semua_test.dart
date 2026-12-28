import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  group('Dialog Filter - Reset & Opsi Semua', () {
    test('applyAdvancedFilters menormalisasi "Semua" menjadi null / All tanpa membatasi filter', () {
      final provider = ChatProvider();

      // Terapkan filter spesifik terlebih dahulu
      provider.applyAdvancedFilters(
        activeFilter: 'Assigned',
        muteAi: 'Active',
        readStatus: 'Unread',
        channel: 'WhatsApp',
        chatType: 'Group',
        accountIds: ['101'],
        contact: '202',
        link: '303',
        group: '404',
        campaign: '505',
        funnel: '606',
        deal: '707',
        tags: '808',
        humanAgent: '909',
      );
      expect(provider.hasAnyActiveFilter, isTrue);

      // Pilih "Semua" pada filter -> harus ternormalisasi ke kondisi tanpa filter
      provider.applyAdvancedFilters(
        activeFilter: 'Semua',
        muteAi: 'Semua',
        readStatus: 'Semua',
        channel: 'Semua',
        chatType: 'Semua',
        accountIds: [],
        contact: 'Semua',
        link: 'Semua',
        group: 'Semua',
        campaign: 'Semua',
        funnel: 'Semua',
        deal: 'Semua',
        tags: 'Semua',
        humanAgent: 'Semua',
      );

      expect(provider.activeFilter, 'All');
      expect(provider.filterMuteAi, isNull);
      expect(provider.filterReadStatus, isNull);
      expect(provider.filterChannel, isNull);
      expect(provider.filterChatType, isNull);
      expect(provider.filterAccountIds, isEmpty);
      expect(provider.filterContact, isNull);
      expect(provider.filterLink, isNull);
      expect(provider.filterGroup, isNull);
      expect(provider.filterCampaign, isNull);
      expect(provider.filterFunnel, isNull);
      expect(provider.filterDeal, isNull);
      expect(provider.filterTags, isNull);
      expect(provider.filterHumanAgent, isNull);
      expect(provider.hasAnyActiveFilter, isFalse);

      // Pilih opsi lain setelah "Semua" -> harus bekerja normal
      provider.applyAdvancedFilters(
        activeFilter: 'Unassigned',
        channel: 'Telegram',
      );
      expect(provider.activeFilter, 'Unassigned');
      expect(provider.filterChannel, 'Telegram');
      expect(provider.hasAnyActiveFilter, isTrue);
    });

    test('resetFilters mengembalikan seluruh filter ke kondisi default', () {
      final provider = ChatProvider();

      provider.applyAdvancedFilters(
        activeFilter: 'Resolved',
        muteAi: 'Inactive',
        readStatus: 'Is Read',
        channel: 'WhatsApp',
        chatType: 'Private',
        accountIds: ['101', '102'],
        contact: '11',
        link: '22',
        group: '33',
        campaign: '44',
        funnel: '55',
        deal: '66',
        tags: '77',
        humanAgent: '88',
      );
      expect(provider.activeFiltersCount, greaterThan(0));

      provider.resetFilters();

      expect(provider.activeFilter, 'All');
      expect(provider.filterMuteAi, isNull);
      expect(provider.filterReadStatus, isNull);
      expect(provider.filterChannel, isNull);
      expect(provider.filterChatType, isNull);
      expect(provider.filterAccountIds, isEmpty);
      expect(provider.filterContact, isNull);
      expect(provider.filterLink, isNull);
      expect(provider.filterGroup, isNull);
      expect(provider.filterCampaign, isNull);
      expect(provider.filterFunnel, isNull);
      expect(provider.filterDeal, isNull);
      expect(provider.filterTags, isNull);
      expect(provider.filterHumanAgent, isNull);
      expect(provider.activeFiltersCount, 0);
      expect(provider.hasAnyActiveFilter, isFalse);
    });
  });
}
