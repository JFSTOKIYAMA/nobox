import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bahasa (locale) yang didukung oleh Nobox Chat.
enum AppLocale { id, en }

// =====================================================================
// FITUR: Provider Bahasa (Locale)
// FILE: lib/core/providers/locale_provider.dart
// FUNGSI: Menyediakan deteksi bahasa perangkat otomatis pada peluncuran
//         pertama, pemilihan bahasa manual, persistensi lokal, serta
//         kamus terjemahan terpusat (Indonesia & English).
// =====================================================================
class LocaleProvider with ChangeNotifier {
  static const String localeStorageKey = 'app_locale';
  static const String _localeKey = localeStorageKey;

  AppLocale _locale;
  bool _hasManualSelection = false;
  bool _isLoaded = false;

  AppLocale get locale => _locale;
  bool get isEnglish => _locale == AppLocale.en;
  bool get isIndonesian => _locale == AppLocale.id;
  bool get hasManualSelection => _hasManualSelection;
  bool get isLoaded => _isLoaded;

  Locale get materialLocale =>
      _locale == AppLocale.en ? const Locale('en') : const Locale('id');

  String get languageCode => _locale == AppLocale.en ? 'en' : 'id';

  String get nativeLanguageName =>
      _locale == AppLocale.en ? 'English' : 'Bahasa Indonesia';

  LocaleProvider({Locale? initialDeviceLocale})
    : _locale = detectDeviceLocale(initialDeviceLocale) {
    _syncIntlLocale();
    _loadLocale(deviceLocaleOverride: initialDeviceLocale);
  }

  /// Mendeteksi bahasa default dari perangkat.
  /// - `id` / `in` -> Bahasa Indonesia
  /// - `en` -> English
  /// - Bahasa lainnya -> fallback ke English
  static AppLocale detectDeviceLocale([Locale? deviceLocale]) {
    final Locale platformLocale =
        deviceLocale ?? ui.PlatformDispatcher.instance.locale;
    final code = platformLocale.languageCode.toLowerCase().trim();
    if (code == 'id' || code == 'in') {
      return AppLocale.id;
    }
    return AppLocale.en;
  }

  void _syncIntlLocale() {
    Intl.defaultLocale = _locale == AppLocale.en ? 'en_US' : 'id_ID';
  }

  Future<void> ensureInitialized({Locale? deviceLocaleOverride}) {
    return _loadLocale(deviceLocaleOverride: deviceLocaleOverride);
  }

  Future<void> _loadLocale({Locale? deviceLocaleOverride}) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_localeKey);
    AppLocale resolved;
    if (saved == 'en') {
      resolved = AppLocale.en;
      _hasManualSelection = true;
    } else if (saved == 'id') {
      resolved = AppLocale.id;
      _hasManualSelection = true;
    } else {
      resolved = detectDeviceLocale(deviceLocaleOverride);
      _hasManualSelection = false;
    }

    final changed = _locale != resolved || !_isLoaded;
    _locale = resolved;
    _isLoaded = true;
    _syncIntlLocale();
    if (changed) {
      notifyListeners();
    }
  }

  Future<void> setLocale(AppLocale locale) async {
    final changed = _locale != locale || !_hasManualSelection;
    _locale = locale;
    _hasManualSelection = true;
    _isLoaded = true;
    _syncIntlLocale();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_localeKey, locale == AppLocale.en ? 'en' : 'id');
    if (changed) {
      notifyListeners();
    }
  }

  Future<void> toggleLocale() async {
    await setLocale(_locale == AppLocale.id ? AppLocale.en : AppLocale.id);
  }

  /// Mengambil string terjemahan berdasarkan [key].
  String t(String key) {
    final map = _locale == AppLocale.id ? _id : _en;
    return map[key] ?? _en[key] ?? key;
  }

  /// Mengambil string terjemahan dengan substitusi parameter `{param}`.
  String tParams(String key, Map<String, String> params) {
    var result = t(key);
    params.forEach((paramKey, paramValue) {
      result = result.replaceAll('{$paramKey}', paramValue);
    });
    return result;
  }

  // ─── Indonesian Strings ───
  static const Map<String, String> _id = {
    // App & General
    'app_title': 'NoBox Chat',
    'ok': 'OK',
    'yes': 'Ya',
    'no': 'Tidak',
    'save': 'Simpan',
    'saving': 'Menyimpan...',
    'cancel': 'Batal',
    'close': 'Tutup',
    'confirm': 'Konfirmasi',
    'delete': 'Hapus',
    'edit': 'Edit',
    'reply': 'Balas',
    'forward': 'Teruskan',
    'copy': 'Salin',
    'copied': 'Disalin ke clipboard',
    'retry': 'Coba Lagi',
    'loading': 'Memuat...',
    'search': 'Cari',
    'clear_search': 'Hapus pencarian',
    'apply': 'Terapkan',
    'reset': 'Reset',
    'unknown_error': 'Terjadi kesalahan',
    'success': 'Berhasil',
    'error': 'Error',
    'warning': 'Peringatan',

    // Welcome & Login
    'skip': 'Lewati',
    'next': 'Lanjut',
    'get_started': 'Mulai Sekarang',
    'login_title': 'Masuk ke Nobox Chat',
    'login_subtitle': 'Kelola semua percakapan pelanggan dalam satu tempat',
    'username_label': 'Username / Email',
    'username_hint': 'Masukkan username atau email',
    'password_label': 'Kata Sandi',
    'password_hint': 'Masukkan kata sandi',
    'login_button': 'Masuk',
    'logging_in': 'Sedang masuk...',
    'username_required': 'Username atau email wajib diisi',
    'password_required': 'Kata sandi wajib diisi',
    'login_failed': 'Login gagal. Periksa kembali akun Anda.',
    'session_expired': 'Sesi Berakhir',
    'session_expired_msg':
        'Sesi login Anda telah berakhir. Silakan login kembali.',

    // Dashboard & Chat List
    'search_hint': 'Cari chat...',
    'search_contacts_hint': 'Cari kontak atau pesan...',
    'no_chats': 'Tidak ada chat',
    'no_search_results': 'Percakapan tidak ditemukan',
    'archived': 'Diarsipkan',
    'archived_conversations': 'Percakapan Diarsipkan',
    'new_conversation': 'Percakapan Baru',
    'user_profile': 'Profil Pengguna',
    'add_contact': 'Tambah Kontak',
    'light_mode': 'Mode Terang',
    'dark_mode': 'Mode Gelap',
    'help': 'Bantuan',
    'about_nobox': 'Tentang NoBox.ai',
    'select_all': 'Pilih Semua',
    'pin_chat': 'Sematkan Chat',
    'unpin_chat': 'Lepas Sematan',
    'archive_chat': 'Arsipkan Chat',
    'unarchive_chat': 'Keluarkan dari Arsip',
    'no_archived_chats': 'Belum ada percakapan yang diarsipkan',

    // Tabs
    'tab_all': 'Semua',
    'tab_unassigned': 'Belum Ditugaskan',
    'tab_assigned': 'Ditugaskan',
    'tab_resolved': 'Selesai',

    // Menu & Language Settings
    'profile': 'Profil',
    'settings': 'Pengaturan',
    'language': 'Bahasa',
    'language_title': 'Pilih Bahasa',
    'language_subtitle': 'Bahasa aplikasi akan langsung berubah',
    'language_indonesian': 'Bahasa Indonesia',
    'language_english': 'English',
    'language_changed': 'Bahasa diubah ke {lang}',
    'logout': 'Keluar',
    'logout_confirm': 'Yakin ingin keluar dari akun?',

    // Chat Detail & Actions
    'type_message': 'Ketik pesan...',
    'no_more_messages': 'Tidak ada pesan lagi',
    'no_messages_yet':
        'Belum ada pesan di sini.\nKetik sesuatu untuk memulai!',
    'clear_chat': 'Hapus Chat',
    'clear_chat_confirm':
        'Yakin ingin menghapus semua pesan di percakapan ini?',
    'clear': 'Hapus',
    'chat_cleared': 'Chat dihapus',
    'choose_background': 'Pilih Background',
    'solid_colors': 'Warna Solid',
    'wallpaper': 'Wallpaper',
    'current': 'Saat ini',
    'send_failed': 'Gagal mengirim',
    'mic_permission': 'Izin mikrofon diperlukan untuk merekam suara',
    'upload_failed': 'Upload gagal',
    'mark_as_resolved': 'Tandai Selesai',
    'mark_resolved_confirm':
        'Apakah Anda yakin ingin menandai percakapan ini sebagai selesai? Anda tidak dapat mengirim pesan setelah ini.',
    'conversation_resolved': 'Percakapan ditandai selesai',
    'resolved_banner': 'Percakapan ini telah diselesaikan.',
    'archived_banner': 'Percakapan ini telah diarsipkan.',
    'blocked_banner': 'Kontak ini telah diblokir.',
    'add_agent': 'Tambah Agen',
    'star_message': 'Bintangi',
    'unstar_message': 'Hapus Bintang',
    'starred_messages': 'Pesan Berbintang',
    'delete_message': 'Hapus Pesan',
    'delete_message_confirm': 'Yakin ingin menghapus pesan ini?',
    'edit_message': 'Edit Pesan',
    'mute_ai': 'Nonaktifkan AI',
    'unmute_ai': 'Aktifkan AI',
    'need_reply': 'Perlu Dibalas',
    'block_contact': 'Blokir Kontak',
    'unblock_contact': 'Buka Blokir Kontak',

    // Forward Dialog
    'forward_to': 'Teruskan ke...',
    'forward_search_hint': 'Cari akun atau nama kontak...',
    'forward_empty_search': 'Akun atau percakapan tidak ditemukan',
    'forwarding_to': 'Meneruskan pesan ke {name}...',
    'forwarding_many_to': 'Meneruskan {count} pesan ke {name}...',
    'forward_success': 'Pesan berhasil diteruskan ke {name}',
    'forward_failed': 'Gagal meneruskan pesan: {error}',
    'forward_partial_failed': 'Beberapa pesan gagal diteruskan',
    'no_active_chats_forward': 'Tidak ada obrolan aktif untuk diteruskan',

    // Contact, Pipeline, Deal, Campaign, Funnel
    'contact_info': 'Info Kontak',
    'edit_contact': 'Edit Kontak',
    'save_contact': 'Simpan Kontak',
    'contact_saved': 'Kontak berhasil disimpan',
    'phone_number': 'Nomor Telepon',
    'name': 'Nama',
    'name_required': 'Nama wajib diisi',
    'phone_required': 'Nomor telepon wajib diisi',
    'pipeline': 'Pipeline',
    'deal': 'Deal',
    'campaign': 'Kampanye',
    'funnel': 'Funnel',
    'tags': 'Tag',
    'notes': 'Catatan',
    'no_data': 'Data tidak tersedia',

    // Profile & Settings
    'edit_profile': 'Edit Profil',
    'change_password': 'Ubah Password',
    'available': 'Tersedia',
    'email': 'Email',
    'organization': 'Organisasi',
    'role': 'Role',
    'status': 'Status',
    'preferences': 'Preferensi',
    'dark_on': 'Aktif',
    'dark_off': 'Nonaktif',
    'notifications': 'Notifikasi',
    'notifications_sub': 'Pesan, grup & nada dering',
    'storage': 'Penyimpanan dan Data',
    'storage_sub': 'Unduh otomatis, penggunaan jaringan',
    'help_sub': 'Pusat bantuan, hubungi kami, kebijakan privasi',

    // Filter & New Conversation
    'filter': 'Filter',
    'filter_status': 'Status',
    'filter_all': 'Semua Status',
    'chat_type': 'Jenis Chat',
    'channel': 'Channel',
    'account': 'Akun',
    'recipient': 'Penerima',
    'contact': 'Kontak',
    'manual': 'Manual',
    'link': 'Link',
    'create': 'Buat',
    'creating': 'Membuat...',
    'select_channel': 'Pilih Channel',
    'select_account': 'Pilih Akun',
    'select_contact': 'Pilih Kontak',
    'enter_id': 'Masukkan ID atau nomor',
    'incomplete_fields': 'Kolom Belum Lengkap!',

    // Messages, Read More, Media & Status
    'read_more': 'Baca selengkapnya',
    'show_less': 'Lebih sedikit',
    'edited_badge': 'diedit',
    'edited_badge_cap': 'Diedit',
    'message_copied': 'Pesan tersalin',
    'message_not_found': 'Pesan tidak ditemukan',
    'failed_load_messages': 'Gagal memuat pesan',
    'failed_load_video': 'Gagal memuat video',
    'loading_older_messages': 'Memuat pesan lama...',
    'loading_previous_messages': 'Memuat pesan sebelumnya...',
    'loading_archived_chats': 'Memuat percakapan arsip...',
    'send': 'Kirim',
    'forward_in_nobox': 'Teruskan di Nobox',
    'photo_forwarded_to': 'Foto berhasil diteruskan ke {name}',
    'cannot_open_link': 'Tidak dapat membuka tautan.',
    'message_not_synced_edit':
        'Pesan belum tersinkronisasi dengan server, tidak dapat diedit saat ini.',
  };

  // ─── English Strings ───
  static const Map<String, String> _en = {
    // App & General
    'app_title': 'NoBox Chat',
    'ok': 'OK',
    'yes': 'Yes',
    'no': 'No',
    'save': 'Save',
    'saving': 'Saving...',
    'cancel': 'Cancel',
    'close': 'Close',
    'confirm': 'Confirm',
    'delete': 'Delete',
    'edit': 'Edit',
    'reply': 'Reply',
    'forward': 'Forward',
    'copy': 'Copy',
    'copied': 'Copied to clipboard',
    'retry': 'Retry',
    'loading': 'Loading...',
    'search': 'Search',
    'clear_search': 'Clear search',
    'apply': 'Apply',
    'reset': 'Reset',
    'unknown_error': 'An error occurred',
    'success': 'Success',
    'error': 'Error',
    'warning': 'Warning',

    // Welcome & Login
    'skip': 'Skip',
    'next': 'Next',
    'get_started': 'Get Started',
    'login_title': 'Sign in to Nobox Chat',
    'login_subtitle': 'Manage all customer conversations in one place',
    'username_label': 'Username / Email',
    'username_hint': 'Enter username or email',
    'password_label': 'Password',
    'password_hint': 'Enter password',
    'login_button': 'Sign In',
    'logging_in': 'Signing in...',
    'username_required': 'Username or email is required',
    'password_required': 'Password is required',
    'login_failed': 'Login failed. Please check your credentials.',
    'session_expired': 'Session Expired',
    'session_expired_msg':
        'Your login session has expired. Please sign in again.',

    // Dashboard & Chat List
    'search_hint': 'Search chats...',
    'search_contacts_hint': 'Search contacts or messages...',
    'no_chats': 'No chats found',
    'no_search_results': 'No conversations found',
    'archived': 'Archived',
    'archived_conversations': 'Archived Conversations',
    'new_conversation': 'New Conversation',
    'user_profile': 'User Profile',
    'add_contact': 'Add Contact',
    'light_mode': 'Light Mode',
    'dark_mode': 'Dark Mode',
    'help': 'Help',
    'about_nobox': 'About NoBox.ai',
    'select_all': 'Select All',
    'pin_chat': 'Pin Chat',
    'unpin_chat': 'Unpin Chat',
    'archive_chat': 'Archive Chat',
    'unarchive_chat': 'Unarchive Chat',
    'no_archived_chats': 'No archived conversations yet',

    // Tabs
    'tab_all': 'All',
    'tab_unassigned': 'Unassigned',
    'tab_assigned': 'Assigned',
    'tab_resolved': 'Resolved',

    // Menu & Language Settings
    'profile': 'Profile',
    'settings': 'Settings',
    'language': 'Language',
    'language_title': 'Select Language',
    'language_subtitle': 'The app language will update immediately',
    'language_indonesian': 'Bahasa Indonesia',
    'language_english': 'English',
    'language_changed': 'Language changed to {lang}',
    'logout': 'Logout',
    'logout_confirm': 'Are you sure you want to log out?',

    // Chat Detail & Actions
    'type_message': 'Type a message...',
    'no_more_messages': 'No more messages',
    'no_messages_yet': 'No messages yet.\nType something to get started!',
    'clear_chat': 'Clear Chat',
    'clear_chat_confirm':
        'Are you sure you want to delete all messages in this conversation?',
    'clear': 'Clear',
    'chat_cleared': 'Chat cleared',
    'choose_background': 'Choose Background',
    'solid_colors': 'Solid Colors',
    'wallpaper': 'Wallpaper',
    'current': 'Current',
    'send_failed': 'Failed to send',
    'mic_permission': 'Microphone permission required for voice recording',
    'upload_failed': 'Upload failed',
    'mark_as_resolved': 'Mark as Resolved',
    'mark_resolved_confirm':
        'Are you sure you want to mark this conversation as resolved? You won\'t be able to send messages after this.',
    'conversation_resolved': 'Conversation marked as resolved',
    'resolved_banner': 'This conversation has been resolved.',
    'archived_banner': 'This conversation has been archived.',
    'blocked_banner': 'This contact has been blocked.',
    'add_agent': 'Add Agent',
    'star_message': 'Star',
    'unstar_message': 'Unstar',
    'starred_messages': 'Starred Messages',
    'delete_message': 'Delete Message',
    'delete_message_confirm': 'Are you sure you want to delete this message?',
    'edit_message': 'Edit Message',
    'mute_ai': 'Mute AI',
    'unmute_ai': 'Unmute AI',
    'need_reply': 'Need Reply',
    'block_contact': 'Block Contact',
    'unblock_contact': 'Unblock Contact',

    // Forward Dialog
    'forward_to': 'Forward to...',
    'forward_search_hint': 'Search account or contact name...',
    'forward_empty_search': 'Account or conversation not found',
    'forwarding_to': 'Forwarding message to {name}...',
    'forwarding_many_to': 'Forwarding {count} messages to {name}...',
    'forward_success': 'Message forwarded to {name}',
    'forward_failed': 'Failed to forward message: {error}',
    'forward_partial_failed': 'Some messages failed to forward',
    'no_active_chats_forward': 'No active chats to forward to',

    // Contact, Pipeline, Deal, Campaign, Funnel
    'contact_info': 'Contact Info',
    'edit_contact': 'Edit Contact',
    'save_contact': 'Save Contact',
    'contact_saved': 'Contact saved successfully',
    'phone_number': 'Phone Number',
    'name': 'Name',
    'name_required': 'Name is required',
    'phone_required': 'Phone number is required',
    'pipeline': 'Pipeline',
    'deal': 'Deal',
    'campaign': 'Campaign',
    'funnel': 'Funnel',
    'tags': 'Tags',
    'notes': 'Notes',
    'no_data': 'No data available',

    // Profile & Settings
    'edit_profile': 'Edit Profile',
    'change_password': 'Change Password',
    'available': 'Available',
    'email': 'Email',
    'organization': 'Organization',
    'role': 'Role',
    'status': 'Status',
    'preferences': 'Preferences',
    'dark_on': 'On',
    'dark_off': 'Off',
    'notifications': 'Notifications',
    'notifications_sub': 'Messages, groups & ringtones',
    'storage': 'Storage and Data',
    'storage_sub': 'Auto-download, network usage',
    'help_sub': 'Help center, contact us, privacy policy',

    // Filter & New Conversation
    'filter': 'Filter',
    'filter_status': 'Status',
    'filter_all': 'All Status',
    'chat_type': 'Chat Type',
    'channel': 'Channel',
    'account': 'Account',
    'recipient': 'Recipient',
    'contact': 'Contact',
    'manual': 'Manual',
    'link': 'Link',
    'create': 'Create',
    'creating': 'Creating...',
    'select_channel': 'Select Channel',
    'select_account': 'Select Account',
    'select_contact': 'Select Contact',
    'enter_id': 'Enter ID or number',
    'incomplete_fields': 'Incomplete Fields!',

    // Messages, Read More, Media & Status
    'read_more': 'Read more',
    'show_less': 'Show less',
    'edited_badge': 'edited',
    'edited_badge_cap': 'Edited',
    'message_copied': 'Message copied',
    'message_not_found': 'Message not found',
    'failed_load_messages': 'Failed to load messages',
    'failed_load_video': 'Failed to load video',
    'loading_older_messages': 'Loading older messages...',
    'loading_previous_messages': 'Loading previous messages...',
    'loading_archived_chats': 'Loading archived conversations...',
    'send': 'Send',
    'forward_in_nobox': 'Forward in Nobox',
    'photo_forwarded_to': 'Photo forwarded to {name}',
    'cannot_open_link': 'Cannot open link.',
    'message_not_synced_edit':
        'Message is not synced with the server yet and cannot be edited right now.',
  };
}

/// Extension memudahkan akses terjemahan dari [BuildContext].
extension L10nContext on BuildContext {
  String tr(String key) => Provider.of<LocaleProvider>(this).t(key);
  String trRead(String key) =>
      Provider.of<LocaleProvider>(this, listen: false).t(key);
  String trParams(String key, Map<String, String> params) =>
      Provider.of<LocaleProvider>(this).tParams(key, params);
  String trReadParams(String key, Map<String, String> params) =>
      Provider.of<LocaleProvider>(this, listen: false).tParams(key, params);

  /// Safe variant that subscribes to [LocaleProvider] when available and falls back
  /// gracefully in isolated widget tests without [LocaleProvider].
  String trSafe(String key) {
    try {
      return Provider.of<LocaleProvider>(this).t(key);
    } catch (_) {
      return LocaleProvider._id[key] ?? LocaleProvider._en[key] ?? key;
    }
  }

  String trReadSafe(String key) {
    try {
      return Provider.of<LocaleProvider>(this, listen: false).t(key);
    } catch (_) {
      return LocaleProvider._id[key] ?? LocaleProvider._en[key] ?? key;
    }
  }

  String trReadParamsSafe(String key, Map<String, String> params) {
    var result = trReadSafe(key);
    params.forEach((paramKey, paramValue) {
      result = result.replaceAll('{$paramKey}', paramValue);
    });
    return result;
  }
}
