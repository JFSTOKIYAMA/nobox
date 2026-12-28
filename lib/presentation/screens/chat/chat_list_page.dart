import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../widgets/searchable_dropdown.dart';
import 'package:provider/provider.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../core/providers/chat_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/providers/locale_provider.dart';
import '../../../core/model/message.dart';
import '../../../core/model/api_response.dart';
import '../../../core/model/conversation.dart';
import '../../../core/model/message_request.dart';
import '../../../core/services/chat_service.dart';
import '../../../core/utils/app_routes.dart';
import '../../../core/model/filter_data_item.dart';
import 'chat_detail_page.dart';
import 'contact_info_page.dart';
import 'archive_list_page.dart';
import '../profile/profile_page.dart' as profile;
import '../profile/user_profile_page.dart' as user_profile;
import '../about/about_page.dart' as about;
import '../../widgets/chat_list_skeleton.dart';
import '../../widgets/connection_status_banner.dart';
import '../../widgets/authenticated_avatar.dart';
import '../../widgets/add_agent_dialog.dart';
import '../../widgets/channel_icon.dart';
import '../../widgets/top_notification.dart';
import '../../widgets/add_contact_dialog.dart';
import '../../widgets/language_selection_dialog.dart';
import '../../widgets/profile_photo_dialog.dart';
import '../media/image_viewer_screen.dart';
import '../../../core/utils/date_time_helper.dart';
import '../../../core/utils/need_reply_highlight.dart';
import '../../../core/utils/string_helper.dart';
import '../../../core/providers/chat_settings_provider.dart';

// =====================================================================
// FITUR: Halaman Utama Daftar Chat (Inbox)
// FILE: lib/presentation/screens/chat/chat_list_page.dart
// FUNGSI: Menampilkan daftar seluruh percakapan aktif. Menyediakan fitur
//         pencarian, filter (unread, tag, dsb), serta indikator status
//         koneksi WebSocket secara real-time.
// =====================================================================

class ChatListPage extends StatefulWidget {
  final void Function(ChatModel)? onChatSelected;
  final String? selectedChatId;

  const ChatListPage({super.key, this.onChatSelected, this.selectedChatId});

  @override
  State<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends State<ChatListPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final List<String> _tabs = ['All', 'Unassigned', 'Assigned', 'Resolved'];
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _selectedChats = {};

  // Infinite scroll
  final ScrollController _scrollController = ScrollController();

  // Debounce for search
  Timer? _debounce;
  // Background safety-net polling jika event SignalR terlewat
  Timer? _bgSyncTimer;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
    _tabController.addListener(_onTabChanged);
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chatProvider = context.read<ChatProvider>();
      chatProvider.setActiveFilter(_tabs[_tabController.index]);
      chatProvider.fetchChats();
      chatProvider.fetchUnassignedSummary();
      chatProvider.getCachedAccounts();
    });

    _bgSyncTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted) return;
      final chatProvider = context.read<ChatProvider>();
      if (!chatProvider.isLoading && !chatProvider.isLoadingMore) {
        chatProvider.refreshFirstPage(showLoading: false);
      }
    });
  }

  // FITUR: Infinite Scroll / Pagination
  // FUNGSI: Mendeteksi saat pengguna menggulir ke bawah daftar chat untuk memuat data tambahan (lazy loading).
  void _onScroll() {
    if (!_scrollController.hasClients) return;

    final position = _scrollController.position;
    final isNearBottom = position.pixels >= position.maxScrollExtent - 200;

    final chatProvider = context.read<ChatProvider>();
    final isLoadingMore = chatProvider.isLoadingMore;
    final hasMore = chatProvider.hasMore;

    // fetchMoreChats() dipanggil untuk meminta data chat berikutnya dari server dengan parameter (kelipatan 20)
    if (isNearBottom && !isLoadingMore && hasMore) {
      chatProvider.fetchMoreChats();
    }
  }

  // FITUR: Filter Tab Chat (Semua, Belum Ditetapkan, dll)
  // FUNGSI: Mengubah filter daftar chat berdasarkan status tab yang dipilih oleh pengguna.
  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    if (!mounted) return;
    final newFilter = _tabs[_tabController.index];
    context.read<ChatProvider>().setActiveFilter(newFilter);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _bgSyncTimer?.cancel();
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _searchController.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  // FITUR: Appbar Mode Seleksi (Bulk Action)
  // FUNGSI: Menampilkan AppBar khusus ketika pengguna memilih satu atau lebih chat, memungkinkan aksi massal seperti Archive atau Pin.
  PreferredSizeWidget _buildSelectionAppBar(BuildContext context) {
    final chatProvider = context.read<ChatProvider>();
    final themeProvider = Provider.of<ThemeProvider>(context);
    final isDark = themeProvider.isDarkMode;
    final selectedList = List<String>.from(_selectedChats);
    ChatModel? singleSelectedChat;
    if (selectedList.length == 1) {
      final idx = chatProvider.chats.indexWhere(
        (c) => c.id == selectedList.first,
      );
      if (idx != -1) {
        singleSelectedChat = chatProvider.chats[idx];
      }
    }

    return AppBar(
      backgroundColor: isDark ? AppTheme.darkSurface : Colors.blue.shade600,
      elevation: 0,
      toolbarHeight: 64,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: Colors.white),
        onPressed: () => setState(() => _selectedChats.clear()),
      ),
      title: Text(
        '${_selectedChats.length} selected',
        style: const TextStyle(color: Colors.white, fontSize: 20),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.push_pin, color: Colors.white),
          tooltip: 'Sematkan (Pin)',
          onPressed: () {
            final selected = List<String>.from(_selectedChats);
            final count = selected.length;
            setState(() => _selectedChats.clear());
            for (var id in selected) {
              chatProvider.togglePin(id);
            }
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  count == 1
                      ? 'Chat pin status updated'
                      : '$count chats pinned/updated',
                ),
                duration: const Duration(seconds: 1),
              ),
            );
          },
        ),
        // [ACTION: ARCHIVE_MASSAL] - Ikon untuk arsip masal / multi select
        IconButton(
          icon: const Icon(Icons.archive_outlined, color: Colors.white),
          tooltip: 'Pindahkan ke Arsip',
          onPressed: () {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                title: const Text(
                  'Archive Conversation',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                ),
                content: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Are you sure you want to archive ${_selectedChats.length} conversation(s)?',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
                actionsAlignment: MainAxisAlignment.center,
                actions: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.grey.shade600,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 10,
                      ),
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel', style: TextStyle(fontSize: 15)),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 10,
                      ),
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      // [ACTION: ARCHIVE_EXECUTE_MASSAL] - Perulangan untuk mengarsip pesan yang dipilih
                      final selected = List<String>.from(_selectedChats);
                      final count = selected.length;
                      setState(() => _selectedChats.clear());
                      for (var id in selected) {
                        await chatProvider.toggleArchive(id);
                      }
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('$count chat(s) archived'),
                            backgroundColor: Colors.blue.shade700,
                          ),
                        );
                      }
                    },
                    child: const Text(
                      'Confirm',
                      style: TextStyle(fontSize: 15),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.check_circle_outline, color: Colors.white),
          tooltip: 'Tandai Selesai',
          onPressed: () async {
            final selected = List<String>.from(_selectedChats);
            final count = selected.length;
            setState(() => _selectedChats.clear());
            final authProvider = Provider.of<AuthProvider>(
              context,
              listen: false,
            );
            final currentUser = authProvider.currentUser ?? '';
            final agentName = currentUser.isNotEmpty ? currentUser : 'Agent';
            for (final id in selected) {
              final idx = chatProvider.chats.indexWhere((c) => c.id == id);
              final accId = idx != -1 ? chatProvider.chats[idx].accountId : '';
              chatProvider.updateChatStatus(
                id,
                'Resolved',
                agentName: agentName,
              );
              await chatProvider.resolveChat(
                id,
                accountId: accId,
                agentName: agentName,
              );
            }
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    count == 1
                        ? 'Percakapan ditandai selesai'
                        : '$count percakapan ditandai selesai',
                  ),
                ),
              );
            }
          },
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, color: Colors.white),
          onSelected: (value) async {
            if (value == 'add_agent' && singleSelectedChat != null) {
              final target = singleSelectedChat;
              setState(() => _selectedChats.clear());
              showDialog(
                context: context,
                builder: (_) => AddAgentDialog(
                  chatId: target.id,
                  contactId: target.contactId,
                  chId: target.chId,
                  currentAgentName: target.agentName,
                ),
              );
            } else if (value == 'toggle_mute' && singleSelectedChat != null) {
              final target = singleSelectedChat;
              final nextMuted = !target.muteAiAgent;
              setState(() => _selectedChats.clear());
              final ok = await chatProvider.toggleMuteAi(target.id, nextMuted);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? (nextMuted
                                ? 'Bot di-mute untuk ${target.sender}'
                                : 'Bot diaktifkan untuk ${target.sender}')
                          : 'Gagal mengubah status Mute Bot',
                    ),
                  ),
                );
              }
            } else if (value == 'toggle_block' && singleSelectedChat != null) {
              final target = singleSelectedChat;
              setState(() => _selectedChats.clear());
              _confirmToggleBlock(target, chatProvider);
            } else if (value == 'mute_all' || value == 'unmute_all') {
              final muteTarget = value == 'mute_all';
              final selected = List<String>.from(_selectedChats);
              setState(() => _selectedChats.clear());
              for (final id in selected) {
                await chatProvider.toggleMuteAi(id, muteTarget);
              }
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      muteTarget
                          ? '${selected.length} percakapan: Bot di-mute'
                          : '${selected.length} percakapan: Bot diaktifkan',
                    ),
                  ),
                );
              }
            } else if (value == 'more_options' && singleSelectedChat != null) {
              final target = singleSelectedChat;
              setState(() => _selectedChats.clear());
              _showChatOptions(context, target, chatProvider);
            }
          },
          itemBuilder: (ctx) {
            if (singleSelectedChat != null) {
              final isBlocked = chatProvider.resolveIsBlocked(
                singleSelectedChat.id,
                singleSelectedChat.isBlocked,
              );
              return [
                const PopupMenuItem(
                  value: 'add_agent',
                  child: Row(
                    children: [
                      Icon(Icons.person_add_alt, size: 20),
                      SizedBox(width: 12),
                      Text('Add Human Agent'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'toggle_mute',
                  child: Row(
                    children: [
                      Icon(
                        singleSelectedChat.muteAiAgent
                            ? Icons.smart_toy
                            : Icons.smart_toy_outlined,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        singleSelectedChat.muteAiAgent
                            ? 'Unmute Bot'
                            : 'Mute Bot',
                      ),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'toggle_block',
                  child: Row(
                    children: [
                      Icon(
                        Icons.block,
                        size: 20,
                        color: isBlocked ? Colors.green : Colors.red,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        isBlocked ? 'Buka Blokir Kontak' : 'Blokir Kontak',
                        style: TextStyle(
                          color: isBlocked ? Colors.green : Colors.red,
                        ),
                      ),
                    ],
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'more_options',
                  child: Row(
                    children: [
                      Icon(Icons.more_horiz, size: 20),
                      SizedBox(width: 12),
                      Text('Opsi Lainnya'),
                    ],
                  ),
                ),
              ];
            }
            return const [
              PopupMenuItem(
                value: 'mute_all',
                child: Row(
                  children: [
                    Icon(Icons.smart_toy_outlined, size: 20),
                    SizedBox(width: 12),
                    Text('Mute Bot (Terpilih)'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'unmute_all',
                child: Row(
                  children: [
                    Icon(Icons.smart_toy, size: 20),
                    SizedBox(width: 12),
                    Text('Unmute Bot (Terpilih)'),
                  ],
                ),
              ),
            ];
          },
        ),
      ],
    );
  }

  /// Mengubah pesan error mentah dari server/jaringan menjadi pesan yang ramah user.
  /// - Internet HP mati / DNS gagal      → "Tidak ada koneksi internet"
  /// - Server error (5xx) / server mati  → "Server sedang bermasalah..."
  /// - Selain itu                        → "Gagal memuat percakapan..."
  String _friendlyChatError(String error) {
    final e = error.toLowerCase();

    // 1. Perangkat tidak terhubung ke internet
    if (e.contains('failed host lookup') ||
        e.contains('no address associated with hostname') ||
        e.contains('network is unreachable') ||
        e.contains('no route to host') ||
        e.contains('xmlhttprequest error')) {
      return 'No internet connection';
    }

    // 2. Server error / server mati / tidak merespons
    if (RegExp(r'\b5\d\d\b').hasMatch(e) ||
        e.contains('server error') ||
        e.contains('internal server') ||
        e.contains('service unavailable') ||
        e.contains('bad gateway') ||
        e.contains('connection refused') ||
        e.contains('connection reset') ||
        e.contains('connection closed') ||
        e.contains('timeout') ||
        e.contains('timed out')) {
      return 'Server sedang bermasalah. Silakan coba lagi nanti.';
    }

    // 3. Error koneksi lain yang tidak spesifik → anggap tidak ada internet
    if (e.contains('socketexception') ||
        e.contains('connection error') ||
        e.contains('connection errored')) {
      return 'No internet connection';
    }

    return 'Failed to load conversations. Please try again.';
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final isDark = themeProvider.isDarkMode;

    return Scaffold(
      // FITUR: Header AppBar (Normal / Mode Pencarian)
      // FUNGSI: Menampilkan judul dan tombol aksi di atas, serta berubah menjadi form input teks saat mode pencarian aktif.
      appBar: _selectedChats.isNotEmpty
          ? _buildSelectionAppBar(context)
          : AppBar(
              backgroundColor: isDark ? AppTheme.darkSurface : Colors.blue,
              surfaceTintColor: isDark ? AppTheme.darkSurface : Colors.blue,
              elevation: 0,
              toolbarHeight: 64,
              iconTheme: const IconThemeData(color: Colors.white),
              leading: _isSearching
                  ? IconButton(
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: () {
                        setState(() {
                          _isSearching = false;
                          _searchController.clear();
                          context.read<ChatProvider>().setSearchQuery('');
                        });
                      },
                    )
                  : Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Image.asset(
                        'assets/nobox.png',
                        width: 44,
                        height: 44,
                        fit: BoxFit.contain,
                        color: Colors.white,
                        colorBlendMode: BlendMode.srcIn,
                      ),
                    ),
              title: _isSearching
                  ? TextField(
                      controller: _searchController,
                      autofocus: true,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                      cursorColor: Colors.white,
                      decoration: InputDecoration(
                        hintText: context.tr('search_contacts_hint'),
                        hintStyle: TextStyle(
                          color: Colors.white.withOpacity(0.7),
                        ),
                        border: InputBorder.none,
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(
                                  Icons.close,
                                  color: Colors.white,
                                ),
                                onPressed: () {
                                  _searchController.clear();
                                  context.read<ChatProvider>().setSearchQuery(
                                    '',
                                  );
                                  setState(() {});
                                },
                              )
                            : null,
                      ),
                      onChanged: (value) {
                        if (_debounce?.isActive ?? false) _debounce!.cancel();
                        _debounce = Timer(
                          const Duration(milliseconds: 300),
                          () {
                            if (mounted) {
                              context.read<ChatProvider>().setSearchQuery(
                                value,
                              );
                              setState(() {});
                            }
                          },
                        );
                      },
                    )
                  : const Text(
                      'NoBox Chat',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 22,
                      ),
                    ),
              actions: _isSearching
                  ? []
                  : [
                      IconButton(
                        icon: const Icon(
                          Icons.search,
                          color: Colors.white,
                          size: 28,
                        ),
                        onPressed: () {
                          setState(() {
                            _isSearching = true;
                          });
                        },
                      ),
                      Builder(
                        builder: (ctx) {
                          final chatProvider = ctx.watch<ChatProvider>();
                          final isFilterActive =
                              chatProvider.hasAnyActiveFilter;
                          final filterCount = chatProvider.activeFiltersCount;

                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              IconButton(
                                icon: Icon(
                                  isFilterActive
                                      ? Icons.filter_alt
                                      : Icons.filter_alt_outlined,
                                  color: isFilterActive
                                      ? Colors.amber
                                      : Colors.white,
                                  size: 27,
                                ),
                                padding: const EdgeInsets.all(8),
                                tooltip: isFilterActive
                                    ? 'Filter Aktif ($filterCount)'
                                    : 'Filter',
                                onPressed: () {
                                  _showFilterDialog();
                                },
                              ),
                              if (isFilterActive)
                                Positioned(
                                  right: 4,
                                  top: 4,
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.amber.shade700,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 1.5,
                                      ),
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 16,
                                      minHeight: 16,
                                    ),
                                    child: Center(
                                      child: Text(
                                        filterCount > 9 ? '9+' : '$filterCount',
                                        style: const TextStyle(
                                          color: Colors.black,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          height: 1.0,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      PopupMenuButton<String>(
                        icon: const Icon(
                          Icons.more_vert,
                          color: Colors.white,
                          size: 28,
                        ),
                        onSelected: (value) {
                          if (value == 'user_profile') {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    const user_profile.UserProfilePage(),
                              ),
                            );
                          } else if (value == 'add_contact') {
                            _showAddContactDialog();
                          } else if (value == 'profile') {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    const profile.ProfilePage(),
                              ),
                            );
                          } else if (value == 'archived') {
                            Navigator.pushNamed(
                              context,
                              AppRoutes.archivedChats,
                            );
                          } else if (value == 'help') {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const about.AboutPage(),
                              ),
                            );
                          } else if (value == 'dark_mode') {
                            // Delay theme toggle to next frame so the popup menu
                            // fully closes before the widget tree rebuilds.
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) {
                                themeProvider.toggleTheme(!isDark);
                              }
                            });
                          } else if (value == 'language') {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) {
                                LanguageSelectionDialog.show(context);
                              }
                            });
                          } else if (value == 'logout') {
                            _showLogoutDialog();
                          }
                        },
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        color: isDark ? const Color(0xFF2C3940) : Colors.white,
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'user_profile',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.account_circle,
                                  size: 24,
                                  color: isDark
                                      ? Colors.white70
                                      : Colors.black87,
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  context.tr('user_profile'),
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'add_contact',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.person_add_outlined,
                                  size: 24,
                                  color: isDark
                                      ? Colors.white70
                                      : Colors.black87,
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  context.tr('add_contact'),
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'dark_mode',
                            child: Row(
                              children: [
                                Icon(
                                  isDark ? Icons.light_mode : Icons.dark_mode,
                                  size: 24,
                                  color: isDark
                                      ? Colors.white70
                                      : Colors.black87,
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  isDark
                                      ? context.tr('light_mode')
                                      : context.tr('dark_mode'),
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'language',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.language_rounded,
                                  size: 24,
                                  color: isDark
                                      ? Colors.white70
                                      : Colors.black87,
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Text(
                                    context.tr('language'),
                                    style: const TextStyle(fontSize: 16),
                                  ),
                                ),
                                Text(
                                  context
                                      .read<LocaleProvider>()
                                      .languageCode
                                      .toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? Colors.white54
                                        : Colors.grey[600],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'archived',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.archive,
                                  size: 24,
                                  color: isDark
                                      ? Colors.white70
                                      : Colors.black87,
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  context.tr('archived_conversations'),
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'help',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 24,
                                  color: isDark
                                      ? Colors.white70
                                      : Colors.black87,
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  context.tr('help'),
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'profile', // Ini sebelumnya Profil NoBox.ai
                            child: Row(
                              children: [
                                Icon(
                                  Icons.help_outline,
                                  size: 24,
                                  color: isDark
                                      ? Colors.white70
                                      : Colors.black87,
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  context.tr('about_nobox'),
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'logout',
                            child: Row(
                              children: [
                                Icon(Icons.logout, size: 24, color: Colors.red),
                                SizedBox(width: 16),
                                Text(
                                  'Logout',
                                  style: TextStyle(
                                    color: Colors.red,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(50),
                child: Container(
                  color: isDark ? const Color(0xFF1F2C34) : Colors.white,
                  padding: const EdgeInsets.only(bottom: 2.0),
                  child: TabBar(
                    controller: _tabController,
                    // Ganti filter seketika saat jari menyentuh tab, tanpa perlu
                    // menunggu animasi tab selesai (instan, 0ms delay).
                    onTap: (index) {
                      final newFilter = _tabs[index];
                      context.read<ChatProvider>().setActiveFilter(newFilter);
                    },
                    isScrollable: false,
                    labelPadding: EdgeInsets.zero,
                    indicator: const UnderlineTabIndicator(
                      borderSide: BorderSide(color: Colors.blue, width: 3.0),
                      insets: EdgeInsets.only(bottom: 2.0),
                    ),
                    indicatorSize: TabBarIndicatorSize.tab,
                    labelColor: Colors.blue,
                    unselectedLabelColor: Colors.grey,
                    labelStyle: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                    unselectedLabelStyle: const TextStyle(
                      fontWeight: FontWeight.normal,
                      fontSize: 13,
                    ),
                    tabs: _buildTabsWithBadges(context),
                  ),
                ),
              ),
            ),
      body: Column(
        children: [
          const ConnectionStatusBanner(),
          // Banner kecil saat gagal memuat ulang, tetapi daftar chat lama masih tampil.
          Consumer<ChatProvider>(
            builder: (context, chatProvider, _) {
              if (chatProvider.fetchError == null ||
                  chatProvider.chats.isEmpty ||
                  chatProvider.isLoading) {
                return const SizedBox.shrink();
              }
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                color: Colors.orange.shade50,
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 16,
                      color: Colors.orange.shade800,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Failed to load conversations',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.orange.shade900,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => chatProvider.fetchChats(),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              );
            },
          ),
          Expanded(
            child: Consumer<ChatProvider>(
              builder: (context, chatProvider, _) {
                if (chatProvider.isLoading && chatProvider.chats.isEmpty) {
                  return const ChatListSkeleton();
                }

                final isSearching = chatProvider.searchQuery.isNotEmpty;
                final chats = chatProvider.chats;
                final serverContacts = isSearching
                    ? chatProvider.searchServerContacts(
                        chatProvider.searchQuery,
                      )
                    : <Map<String, dynamic>>[];

                // Filter server contacts agar tidak menduplikasi obrolan aktif yang sudah tampil di atas
                final activeChatNames = chats
                    .map((c) => c.sender.trim().toLowerCase())
                    .toSet();
                final activeContactIds = chats
                    .map((c) => c.contactId)
                    .where((id) => id.isNotEmpty && id != '0')
                    .toSet();
                final otherContacts = serverContacts.where((contact) {
                  final cName = (contact['Name'] ?? contact['Nm'] ?? '')
                      .toString()
                      .trim()
                      .toLowerCase();
                  final cId = (contact['Id'] ?? contact['id'] ?? '').toString();
                  if (activeChatNames.contains(cName)) return false;
                  if (cId.isNotEmpty && activeContactIds.contains(cId))
                    return false;
                  return true;
                }).toList();

                if (chats.isEmpty && (!isSearching || otherContacts.isEmpty)) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          isSearching
                              ? Icons.search_off
                              : Icons.chat_bubble_outline,
                          size: 64,
                          color: Colors.grey[400],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          isSearching
                              ? 'Contact not found'
                              : 'No conversation yet',
                          style: TextStyle(
                            fontSize: 16,
                            color: Colors.grey[600],
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (isSearching) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Try a different search keyword',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey[500],
                            ),
                          ),
                        ],
                        if (chatProvider.error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _friendlyChatError(chatProvider.error!),
                            style: const TextStyle(
                              color: Colors.red,
                              fontSize: 13,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                        const SizedBox(height: 12),
                        // FITUR 2: Paging & Pengambilan Chat
                        // FUNGSI: fetchChats() digunakan untuk memanggil percakapan dari server.
                        if (chatProvider.error != null)
                          TextButton.icon(
                            onPressed: () => chatProvider.fetchChats(),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                          )
                        else if (isSearching)
                          TextButton.icon(
                            onPressed: () {
                              _searchController.clear();
                              context.read<ChatProvider>().setSearchQuery('');
                              setState(() {
                                _isSearching = false;
                              });
                            },
                            icon: const Icon(Icons.clear),
                            label: const Text('Clear Search'),
                          ),
                      ],
                    ),
                  );
                }

                if (isSearching) {
                  // Mode Pencarian: Tampilkan Obrolan Aktif + Kontak dari Server (Buku Alamat)
                  final List<Widget> searchItems = [];

                  if (chats.isNotEmpty) {
                    if (otherContacts.isNotEmpty) {
                      searchItems.add(
                        _buildSearchSectionHeader(
                          title: 'Active Chats',
                          count: chats.length,
                          icon: Icons.chat_bubble_outline,
                          isDark: isDark,
                        ),
                      );
                    }
                    for (final chat in chats) {
                      searchItems.add(
                        _buildChatTile(context, chat, chatProvider, isDark),
                      );
                    }
                  }

                  if (otherContacts.isNotEmpty) {
                    searchItems.add(
                      _buildSearchSectionHeader(
                        title: 'Contacts from Address Book',
                        count: otherContacts.length,
                        icon: Icons.contacts_outlined,
                        isDark: isDark,
                      ),
                    );
                    for (final contact in otherContacts) {
                      searchItems.add(
                        _buildServerContactTile(
                          context,
                          contact,
                          chatProvider,
                          isDark,
                        ),
                      );
                    }
                  }

                  searchItems.add(
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'No more results',
                          style: TextStyle(
                            color: isDark
                                ? Colors.grey.shade500
                                : Colors.grey.shade400,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  );

                  return ListView(
                    controller: _scrollController,
                    padding: EdgeInsets.zero,
                    children: searchItems,
                  );
                }

                return RefreshIndicator(
                  onRefresh: () =>
                      chatProvider.refreshFirstPage(showLoading: false),
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: EdgeInsets.zero,
                    addRepaintBoundaries: true,
                    cacheExtent: 500,
                    // +1 for the bottom indicator (loading skeleton or end-of-list)
                    itemCount: chats.length + 1,
                    itemBuilder: (context, index) {
                      // Last item: show loading skeleton or end-of-list indicator
                      if (index == chats.length) {
                        if (chatProvider.isLoadingMore) {
                          return _buildLoadingMoreSkeleton(isDark);
                        } else if (!chatProvider.hasMore) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text(
                                'All conversations displayed',
                                style: TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          );
                        }
                        return const SizedBox.shrink();
                      }

                      final chat = chats[index];
                      return _buildChatTile(
                        context,
                        chat,
                        chatProvider,
                        isDark,
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          _showNewConversationDialog();
        },
        backgroundColor: Colors.blue,
        child: const Icon(Icons.add, color: Colors.white, size: 28),
      ),
    );
  }

  List<Widget> _buildTabsWithBadges(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chatProvider = context.watch<ChatProvider>();
    final counts = {
      'All': chatProvider.totalUnreadCount,
      'Unassigned': chatProvider.unassignedUnread,
      'Assigned': chatProvider.assignedUnread,
      'Resolved': chatProvider.resolvedUnread,
    };

    final tabLabels = {
      'All': context.tr('tab_all'),
      'Unassigned': context.tr('tab_unassigned'),
      'Assigned': context.tr('tab_assigned'),
      'Resolved': context.tr('tab_resolved'),
    };

    return List.generate(_tabs.length, (i) {
      final tabName = _tabs[i];
      final unreadCount = counts[tabName] ?? 0;

      return Tab(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tabLabels[tabName] ?? tabName),
            if (unreadCount > 0 && tabName == 'Unassigned') ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF4C1D1D)
                      : const Color(0xFFFDE8E8),
                  borderRadius: BorderRadius.circular(12),
                ),
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                child: Center(
                  widthFactor: 1.0,
                  heightFactor: 1.0,
                  child: Text(
                    unreadCount > 99 ? '99+' : unreadCount.toString(),
                    style: TextStyle(
                      color: isDark
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFFEF4444),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      height: 1.1,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    });
  }

  // FITUR: Header Bagian Pencarian
  // FUNGSI: Memberikan label pembatas visual antara Obrolan Aktif dan Kontak dari Buku Alamat NoBox
  Widget _buildSearchSectionHeader({
    required String title,
    required int count,
    required IconData icon,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: isDark ? const Color(0xFF192229) : Colors.grey.shade100,
      child: Row(
        children: [
          Icon(icon, size: 15, color: Colors.blue.shade600),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.grey.shade300 : Colors.grey.shade800,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.blue.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              count.toString(),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.blue.shade600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // FITUR: Tile Kontak Server (Buku Alamat)
  // FUNGSI: Menampilkan baris kontak dari direktori server yang belum memiliki obrolan aktif di inbox
  Widget _buildServerContactTile(
    BuildContext context,
    Map<String, dynamic> contact,
    ChatProvider chatProvider,
    bool isDark,
  ) {
    final name = (contact['Name'] ?? contact['Nm'] ?? 'Contact').toString();
    final phone =
        (contact['Phone'] ??
                contact['Hp'] ??
                contact['Mobile'] ??
                contact['Telp'] ??
                '')
            .toString();
    final photo =
        (contact['Photo'] ??
                contact['photo'] ??
                contact['CtImg'] ??
                contact['Img'] ??
                contact['img'] ??
                contact['AvatarUrl'] ??
                contact['avatar_url'] ??
                contact['Avatar'] ??
                contact['avatar'] ??
                contact['Picture'] ??
                contact['picture'] ??
                '')
            .toString();
    final contactId = (contact['Id'] ?? contact['id'] ?? '').toString();

    return InkWell(
      onTap: () {
        // Cek apakah kontak ini sudah memiliki obrolan aktif yang belum resolved
        final existingChat = chatProvider.findExistingUnresolvedChat(
          contactId: contactId,
          phone: phone,
          senderName: name,
        );

        if (existingChat != null) {
          if (widget.onChatSelected != null) {
            widget.onChatSelected!(existingChat);
          } else {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ChatDetailPage(chat: existingChat),
              ),
            );
          }
        } else {
          // Buka form percakapan baru dengan kontak yang otomatis terpilih
          _showNewConversationDialog(
            initialContactName: name,
            initialContactId: contactId,
          );
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1F2C34) : Colors.white,
          border: Border(
            bottom: BorderSide(
              color: isDark
                  ? Colors.white.withOpacity(0.06)
                  : Colors.grey.shade200,
              width: 0.5,
            ),
          ),
        ),
        child: Row(
          children: [
            GestureDetector(
              onTap: () {
                final formatted = AuthenticatedAvatar.formatAvatarUrl(photo);
                if (formatted.isNotEmpty) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ImageViewerScreen(
                        imageUrl: formatted,
                        title: name,
                        isProfilePhoto: true,
                      ),
                    ),
                  );
                }
              },
              child: AuthenticatedAvatar(
                imageUrl: photo,
                size: 44,
                isGroup: false,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: isDark ? AppTheme.darkTextPrimary : Colors.black87,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(
                        Icons.phone_outlined,
                        size: 13,
                        color: isDark
                            ? Colors.grey.shade400
                            : Colors.grey.shade600,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          phone.isNotEmpty ? phone : 'Contact from server',
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? Colors.grey.shade400
                                : Colors.grey.shade600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.blue.withOpacity(0.1),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.blue.withOpacity(0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 14,
                    color: Colors.blue.shade600,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Chat',
                    style: TextStyle(
                      color: Colors.blue.shade600,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // FITUR: Dialog Pencarian Bawaan (Cadangan)
  // FUNGSI: Menampilkan input text sederhana dalam sebuah dialog sebagai metode alternatif untuk mencari daftar obrolan aktif.
  void _showSearchDialog() {
    showDialog(
      context: context,
      builder: (context) {
        final controller = TextEditingController(
          text: context.read<ChatProvider>().searchQuery,
        );
        return AlertDialog(
          title: const Text('Search'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Search chats...',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (value) {
              context.read<ChatProvider>().setSearchQuery(value);
            },
          ),
          actions: [
            TextButton(
              onPressed: () {
                context.read<ChatProvider>().setSearchQuery('');
                Navigator.pop(context);
              },
              child: const Text('Clear'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        );
      },
    );
  }

  // Helper untuk membuat daftar nama tampilan yang unik dari data API
  List<String> _toUniqueNames(
    List<Map<String, dynamic>> items,
    List<String> keys,
  ) {
    final names = <String>[];
    final seen = <String, int>{};
    for (final item in items) {
      String name = 'Unknown';
      for (final key in keys) {
        final val = item[key]?.toString().trim();
        final lower = val?.toLowerCase();
        if (val != null &&
            val.isNotEmpty &&
            lower != 'null' &&
            lower != 'undefined') {
          name = val;
          break;
        }
      }
      if (name == 'Unknown' || name.isEmpty) {
        for (final entry in item.entries) {
          final k = entry.key.toLowerCase();
          if (k != 'id' &&
              k != 'tenantid' &&
              k != 'chid' &&
              k != 'type' &&
              k != 'kt') {
            final val = entry.value?.toString().trim();
            final lower = val?.toLowerCase();
            if (val != null &&
                val.isNotEmpty &&
                lower != 'null' &&
                lower != 'undefined' &&
                val != '0' &&
                val != '1' &&
                !val.startsWith('{')) {
              name = val;
              break;
            }
          }
        }
      }
      // Hilangkan duplikasi: tambahkan (2), (3), dst. untuk nama yang sama
      if (seen.containsKey(name)) {
        seen[name] = seen[name]! + 1;
        names.add('$name (${seen[name]})');
      } else {
        seen[name] = 1;
        names.add(name);
      }
    }
    return names;
  }

  // FITUR: Dialog Buat Percakapan Baru
  // FUNGSI: Menampilkan popup form (Channel, Akun, Kontak) untuk memulai obrolan baru dengan kontak tertentu atau manual.
  void _showNewConversationDialog({
    String? initialContactName,
    String? initialContactId,
  }) {
    String selectedChat = 'Private';
    String? selectedChannel;
    String? selectedAccount;
    String selectedTo =
        'Contact'; // Contact, Link, Manual (or Group, Link, Manual)
    String? selectedContact;
    String? selectedGroup;
    String? selectedLink;
    String manualInput = '';
    String initialMessage = 'Hello';

    // API data
    List<Map<String, dynamic>> channels = [];
    List<Map<String, dynamic>> accounts = [];
    List<Map<String, dynamic>> contacts = [];
    List<Map<String, dynamic>> groups = [];
    List<Map<String, dynamic>> links = [];
    bool isLoadingData = true;
    String? loadError;
    bool isCreatingRoom = false;

    final chatService = ChatService();

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            // Tarik data saat widget pertama kali dirender
            if (isLoadingData && channels.isEmpty && loadError == null) {
              Future.microtask(() async {
                try {
                  final results = await Future.wait([
                    chatService.getChannels(),
                    chatService.getAccounts(),
                    chatService.getContacts(),
                    chatService.getGroups(),
                    chatService.getLinks(),
                  ]);

                  final channelResp =
                      results[0] as ApiResponse<List<Map<String, dynamic>>>;
                  final accountResp =
                      results[1] as ApiResponse<List<Map<String, dynamic>>>;
                  final contactResp =
                      results[2] as ApiResponse<List<Map<String, dynamic>>>;
                  final groupResp =
                      results[3] as ApiResponse<List<Map<String, dynamic>>>;
                  final linkResp =
                      results[4] as ApiResponse<List<Map<String, dynamic>>>;

                  setDialogState(() {
                    isLoadingData = false;
                    if (!channelResp.isError && channelResp.data != null) {
                      channels = channelResp.data!;
                    }
                    if (!accountResp.isError && accountResp.data != null) {
                      accounts = accountResp.data!;
                    }
                    if (!contactResp.isError && contactResp.data != null) {
                      contacts = contactResp.data!;
                      if (initialContactId != null ||
                          initialContactName != null) {
                        final cNames = _toUniqueNames(contacts, ['Name', 'Nm']);
                        for (int i = 0; i < contacts.length; i++) {
                          final cId = contacts[i]['Id']?.toString();
                          final cNm =
                              (contacts[i]['Name'] ?? contacts[i]['Nm'])
                                  ?.toString() ??
                              '';
                          if ((initialContactId != null &&
                                  cId == initialContactId) ||
                              (initialContactName != null &&
                                  cNm.trim().toLowerCase() ==
                                      initialContactName
                                          .trim()
                                          .toLowerCase())) {
                            if (i < cNames.length) {
                              selectedContact = cNames[i];
                            }
                            break;
                          }
                        }
                      }
                    }
                    if (!groupResp.isError && groupResp.data != null) {
                      groups = groupResp.data!;
                    }
                    if (!linkResp.isError && linkResp.data != null) {
                      links = linkResp.data!;
                    }
                  });
                } catch (e) {
                  setDialogState(() {
                    isLoadingData = false;
                    loadError = e.toString();
                  });
                }
              });
            }

            Widget buildDropdownRow(
              String label,
              String? value,
              List<String> options,
              ValueChanged<String?> onChanged, {
              bool enabled = true,
              String hintText = '--select--',
            }) {
              // Pastikan nilai yang dipilih ada di dalam daftar opsi, jika tidak kembalikan ke null
              final safeValue = (value != null && options.contains(value))
                  ? value
                  : null;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    SizedBox(
                      width: 80,
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Opacity(
                        opacity: enabled ? 1.0 : 0.5,
                        child: IgnorePointer(
                          ignoring: !enabled,
                          child: SearchableDropdown<String>(
                            value: safeValue,
                            hint: hintText,
                            options: options,
                            onChanged: onChanged,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            // Ekstrak nama unik dari data API untuk menu dropdown (dengan fallback key lengkap agar akun Telegram/platform lain terbaca)
            final channelNames = _toUniqueNames(channels, [
              'Nm',
              'Name',
              'ChannelName',
            ]);
            List<Map<String, dynamic>> filteredAccounts = accounts;
            String? selectedChannelId;
            String? channelPlatformId;
            bool isSelectedChannelTelegram = false;
            bool isSelectedChannelWhatsApp = false;

            if (selectedChannel != null) {
              final selectedChannelIndex = channelNames.indexOf(
                selectedChannel!,
              );
              if (selectedChannelIndex != -1) {
                final channelObj = channels[selectedChannelIndex];
                selectedChannelId =
                    channelObj['Id']?.toString() ??
                    channelObj['ChId']?.toString();
                channelPlatformId = channelObj['ChId']?.toString();
                final chNm =
                    (channelObj['Nm'] ??
                            channelObj['Name'] ??
                            channelObj['ChannelName'] ??
                            selectedChannel!)
                        .toString()
                        .toLowerCase();
                isSelectedChannelTelegram =
                    selectedChannelId == '2' ||
                    chNm.contains('telegram') ||
                    chNm.contains('tg');
                isSelectedChannelWhatsApp =
                    selectedChannelId == '1' ||
                    selectedChannelId == '1557' ||
                    selectedChannelId == '1561' ||
                    chNm.contains('whatsapp') ||
                    chNm == 'wa' ||
                    chNm.startsWith('wa ') ||
                    chNm.endsWith(' wa');
                if (selectedChannelId != null) {
                  filteredAccounts = accounts.where((acc) {
                    final accChannel =
                        acc['Channel']?.toString() ??
                        acc['ChId']?.toString() ??
                        acc['ChannelId']?.toString();
                    return accChannel == selectedChannelId;
                  }).toList();
                }
              }
            }

            // FILTER KHUSUS GRUP BERDASARKAN CHANNEL YANG DIPILIH:
            // Grup WA hanya untuk Channel WhatsApp, dan Grup Telegram hanya untuk Channel Telegram.
            List<Map<String, dynamic>> filteredGroups = [];
            if (selectedChannel != null) {
              final filteredAccountIds = filteredAccounts
                  .map(
                    (a) => (a['Id'] ?? a['id'] ?? a['AccountId'] ?? a['acc_id'])
                        ?.toString(),
                  )
                  .where((id) => id != null && id.isNotEmpty)
                  .toSet();

              filteredGroups = groups.where((grp) {
                // 1. Cek Channel ID langsung dari data grup jika ada
                final grpChId =
                    (grp['Channel'] ??
                            grp['ChId'] ??
                            grp['ChannelId'] ??
                            grp['channel_id'])
                        ?.toString();
                if (grpChId != null &&
                    grpChId.isNotEmpty &&
                    selectedChannelId != null) {
                  if (grpChId == selectedChannelId) return true;
                }

                // 2. Cek apakah grup terikat ke salah satu akun dari channel yang dipilih
                final grpAccId =
                    (grp['AccountId'] ??
                            grp['Account'] ??
                            grp['AccId'] ??
                            grp['account_id'])
                        ?.toString();
                if (grpAccId != null &&
                    grpAccId.isNotEmpty &&
                    filteredAccountIds.isNotEmpty) {
                  if (filteredAccountIds.contains(grpAccId)) return true;
                }

                // 3. Cek pola unik identifier / LinkTmp / JID / GroupId / Nama
                final idStr =
                    (grp['Id'] ?? grp['id'] ?? grp['GroupId'] ?? grp['grp_id'])
                        ?.toString() ??
                    '';
                final linkStr =
                    (grp['LinkTmp'] ??
                            grp['Link'] ??
                            grp['link'] ??
                            grp['CtRealId'] ??
                            grp['Jid'] ??
                            '')
                        ?.toString()
                        .toLowerCase() ??
                    '';
                final grpName =
                    (grp['Name'] ??
                            grp['DisplayName'] ??
                            grp['Title'] ??
                            grp['Nm'] ??
                            '')
                        ?.toString()
                        .toLowerCase() ??
                    '';
                final combined = '$idStr $linkStr $grpName';

                final isTelegramGroup =
                    idStr.trim().startsWith('-') ||
                    linkStr.trim().startsWith('-') ||
                    linkStr.contains('t.me') ||
                    linkStr.contains('telegram') ||
                    grpName.contains('telegram') ||
                    grpChId == '2';

                final isWhatsAppGroup =
                    combined.contains('@g.us') ||
                    combined.contains('@group') ||
                    linkStr.contains('whatsapp') ||
                    grpName.contains('whatsapp') ||
                    grpChId == '1' ||
                    grpChId == '1557' ||
                    grpChId == '1561';

                if (isSelectedChannelTelegram) {
                  if (isWhatsAppGroup) return false;
                  if (isTelegramGroup) return true;
                  return !combined.contains('@g.us');
                } else if (isSelectedChannelWhatsApp) {
                  if (isTelegramGroup) return false;
                  if (isWhatsAppGroup) return true;
                  return !idStr.trim().startsWith('-') &&
                      !linkStr.trim().startsWith('-');
                }

                if (selectedChannelId != null && grpChId != null) {
                  return grpChId == selectedChannelId;
                }

                return true;
              }).toList();
            }

            final accountNames = _toUniqueNames(filteredAccounts, [
              'Name',
              'AccountName',
              'Nm',
              'nm',
              'Title',
              'DisplayName',
              'Username',
              'AccNm',
              'Email',
              'Phone',
            ]);
            // FILTER KONTAK BERDASARKAN CHANNEL YANG DIPILIH:
            // Cocokkan ID database channel maupun platform code (ChId) dari
            // channel. Kontak tanpa LeadLinks tetap valid bila memiliki
            // nomor/username sesuai platform yang dipilih.
            List<Map<String, dynamic>> filteredContacts = contacts;
            if (selectedChannelId != null) {
              filteredContacts = contacts.where((ct) {
                final leadLinks = ct['LeadLinks'];
                final hasLeadLinks = leadLinks is List && leadLinks.isNotEmpty;
                if (hasLeadLinks) {
                  for (final l in leadLinks) {
                    if (l is Map) {
                      final lChId =
                          (l['ChId'] ?? l['Ch'] ?? l['ChannelId'] ?? l['chId'])
                              ?.toString();
                      if (lChId == null || lChId.isEmpty) continue;
                      final isWaLink =
                          lChId == '1' || lChId == '1557' || lChId == '1561';
                      final isTgLink = lChId == '2';
                      final isChannelMatch =
                          lChId == selectedChannelId ||
                          (channelPlatformId != null &&
                              lChId == channelPlatformId) ||
                          (isSelectedChannelWhatsApp && isWaLink) ||
                          (isSelectedChannelTelegram && isTgLink);
                      if (isChannelMatch) return true;
                    }
                  }
                  // Jika tidak ada LeadLink yang cocok, jangan langsung return false;
                  // periksa juga root ct['Channel'] dan nomor telepon di bawah.
                }

                // Kontak tanpa LeadLinks: cek properti Channel di root bila ada
                final ctChId =
                    (ct['Channel'] ??
                            ct['ChId'] ??
                            ct['ChannelId'] ??
                            ct['chId'])
                        ?.toString();
                if (ctChId != null &&
                    ctChId.isNotEmpty &&
                    (ctChId == selectedChannelId ||
                        (channelPlatformId != null &&
                            ctChId == channelPlatformId) ||
                        (isSelectedChannelWhatsApp &&
                            (ctChId == '1' ||
                                ctChId == '1557' ||
                                ctChId == '1561')) ||
                        (isSelectedChannelTelegram && ctChId == '2'))) {
                  return true;
                }

                // Fallback berbasis nomor/username sesuai platform
                final phone =
                    (ct['Hp'] ??
                            ct['Phone'] ??
                            ct['Mobile'] ??
                            ct['Telp'] ??
                            ct['LinkTmp'])
                        ?.toString();
                final username =
                    (ct['ExtId'] ??
                            ct['CtIdExt'] ??
                            ct['Username'] ??
                            ct['LinkTmp'])
                        ?.toString();
                if (isSelectedChannelWhatsApp) {
                  return phone != null && phone.isNotEmpty;
                }
                if (isSelectedChannelTelegram) {
                  return username != null && username.isNotEmpty;
                }
                return false;
              }).toList();

              // SOFT FALLBACK: jangan biarkan daftar kontak kosong sehingga
              // pengguna tidak terkunci pada pesan "No contacts for this channel".
              if (filteredContacts.isEmpty) {
                filteredContacts = contacts;
              }
            }
            debugPrint(
              'FilterContacts: total=${contacts.length}, selectedChannelId=$selectedChannelId, isWA=$isSelectedChannelWhatsApp, isTG=$isSelectedChannelTelegram, result=${filteredContacts.length}',
            );
            final contactNames = _toUniqueNames(filteredContacts, [
              'Name',
              'CtNm',
              'CtRealNm',
              'Nm',
              'nm',
              'DisplayName',
            ]);
            final groupNames = _toUniqueNames(filteredGroups, [
              'Name',
              'DisplayName',
              'Title',
              'Nm',
              'nm',
              'GroupName',
            ]);
            final linkNames = links.map((l) {
              final raw =
                  (l['Name'] ?? l['DisplayName'] ?? l['Title'] ?? l['Nm'])
                      ?.toString()
                      .trim();
              if (raw != null &&
                  raw.isNotEmpty &&
                  !raw.startsWith('http://') &&
                  !raw.startsWith('https://')) {
                return raw;
              }
              final id = l['Id']?.toString() ?? '';
              return id.isNotEmpty ? 'Link #$id' : 'Data Link';
            }).toList();

            final isDark = Theme.of(context).brightness == Brightness.dark;
            return Dialog(
              backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 32,
                vertical: 40,
              ),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'New Conversation',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.blue,
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            icon: const Icon(Icons.close, color: Colors.grey),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      if (isLoadingData)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Column(
                            children: [
                              CircularProgressIndicator(),
                              SizedBox(height: 16),
                              Text(
                                'Loading data...',
                                style: TextStyle(color: Colors.grey),
                              ),
                            ],
                          ),
                        )
                      else if (loadError != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Column(
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: Colors.red,
                                size: 48,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Failed to load: $loadError',
                                style: const TextStyle(
                                  color: Colors.red,
                                  fontSize: 13,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              TextButton(
                                onPressed: () {
                                  setDialogState(() {
                                    isLoadingData = true;
                                    loadError = null;
                                    channels = [];
                                    accounts = [];
                                    contacts = [];
                                    groups = [];
                                  });
                                },
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        // Dropdown pilihan jenis obrolan (Private/Group)
                        buildDropdownRow(
                          'Chat',
                          selectedChat,
                          ['Private', 'Group'],
                          (val) {
                            if (val != null && val != selectedChat) {
                              setDialogState(() {
                                selectedChat = val;
                                selectedGroup = null;
                                selectedContact = null;
                                selectedLink = null;
                                manualInput = '';
                                if (selectedChat == 'Group') {
                                  selectedTo = 'Group';
                                } else {
                                  selectedTo = 'Contact';
                                }
                              });
                            }
                          },
                        ),

                        // Dropdown pilihan Channel (dari API)
                        buildDropdownRow(
                          'Channel',
                          selectedChannel,
                          channelNames,
                          (val) {
                            setDialogState(() {
                              selectedChannel = val;
                              selectedAccount = null;
                              selectedGroup = null;
                              selectedContact = null;
                            });
                          },
                        ),

                        // Dropdown pilihan Akun (dari API)
                        buildDropdownRow(
                          'Account',
                          selectedAccount,
                          accountNames,
                          (val) {
                            setDialogState(() => selectedAccount = val);
                          },
                          enabled: selectedChannel != null,
                          hintText: selectedChannel != null
                              ? '--select--'
                              : 'Select Channel first',
                        ),

                        // Tombol Radio untuk Pilihan Tujuan (To) — hanya untuk percakapan non-Group
                        if (selectedChat != 'Group')
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(
                                  width: 80,
                                  child: Padding(
                                    padding: EdgeInsets.only(top: 10),
                                    child: Text(
                                      'To',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: Colors.grey.shade300,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Wrap(
                                      spacing: 4,
                                      runSpacing: 0,
                                      children: [
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Radio<String>(
                                              value: 'Contact',
                                              groupValue: selectedTo,
                                              onChanged: (val) {
                                                if (val != null)
                                                  setDialogState(
                                                    () => selectedTo = val,
                                                  );
                                              },
                                              materialTapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            const Text(
                                              'Contact',
                                              style: TextStyle(fontSize: 14),
                                            ),
                                          ],
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Radio<String>(
                                              value: 'Link',
                                              groupValue: selectedTo,
                                              onChanged: (val) {
                                                if (val != null)
                                                  setDialogState(
                                                    () => selectedTo = val,
                                                  );
                                              },
                                              materialTapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            const Text(
                                              'Link',
                                              style: TextStyle(fontSize: 14),
                                            ),
                                          ],
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Radio<String>(
                                              value: 'Manual',
                                              groupValue: selectedTo,
                                              onChanged: (val) {
                                                if (val != null)
                                                  setDialogState(
                                                    () => selectedTo = val,
                                                  );
                                              },
                                              materialTapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            const Text(
                                              'Manual',
                                              style: TextStyle(fontSize: 14),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        // Dropdown pilihan Kontak / Grup (dari API) atau input angka secara Manual
                        if (selectedChat == 'Group')
                          buildDropdownRow(
                            'Group',
                            selectedGroup,
                            groupNames,
                            (val) {
                              setDialogState(() => selectedGroup = val);
                            },
                            enabled: selectedChannel != null,
                            hintText: selectedChannel == null
                                ? 'Select Channel first'
                                : (groupNames.isEmpty
                                      ? 'No groups for this channel'
                                      : '--select--'),
                          )
                        else if (selectedTo == 'Contact')
                          buildDropdownRow(
                            'Contact',
                            selectedContact,
                            contactNames,
                            (val) {
                              setDialogState(() => selectedContact = val);
                            },
                            enabled: selectedChannel != null,
                            hintText: selectedChannel == null
                                ? 'Select Channel first'
                                : (contactNames.isEmpty
                                      ? 'No contacts for this channel'
                                      : '--select--'),
                          )
                        else if (selectedTo == 'Manual')
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 80,
                                  child: Text(
                                    'Number',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    decoration: InputDecoration(
                                      hintText: selectedChat == 'Group'
                                          ? 'Enter group ID or number...'
                                          : 'Enter phone number...',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                    ),
                                    onChanged: (val) => manualInput = val,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (selectedTo == 'Link')
                          if (linkNames.isEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF263238)
                                    : const Color(0xFFF0F4F8),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.grey[700]!
                                      : const Color(0xFFCFD8DC),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.info_outline,
                                    color: Colors.blue,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Tenant ini belum memiliki data Link terdaftar. Silakan pilih opsi Kontak atau Manual untuk membuat percakapan.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark
                                            ? Colors.grey[300]
                                            : Colors.grey[800],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            buildDropdownRow('Link', selectedLink, linkNames, (
                              val,
                            ) {
                              setDialogState(() => selectedLink = val);
                            }, hintText: '-- Pilih Data Link --'),

                        const SizedBox(height: 24),

                        // Tombol Batal & Buat Pesan
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.blue,
                                  side: const BorderSide(color: Colors.blue),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                                child: const Text(
                                  'Cancel',
                                  style: TextStyle(fontWeight: FontWeight.w500),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: isCreatingRoom
                                    ? null
                                    : () async {
                                        void showValidationToast(
                                          String title,
                                          String msg,
                                        ) {
                                          debugPrint(
                                            'ChatList: Validation Failed -> $title: $msg',
                                          );
                                          TopNotification.show(
                                            dialogContext,
                                            title: title,
                                            message: msg,
                                            isError: true,
                                          );
                                        }

                                        debugPrint(
                                          'ChatList: CREATE CLICKED. Channel: $selectedChannel, Account: $selectedAccount, To: $selectedTo, Contact: $selectedContact',
                                        );
                                        // Validasi wajib isian sebelum proses pembuatan ruangan (New Conversation)
                                        if (selectedChannel == null ||
                                            selectedChannel!.trim().isEmpty) {
                                          showValidationToast(
                                            'Kolom Belum Lengkap!',
                                            'Silakan pilih Channel komunikasi terlebih dahulu.',
                                          );
                                          return;
                                        }
                                        if (selectedAccount == null ||
                                            selectedAccount!.trim().isEmpty) {
                                          showValidationToast(
                                            'Kolom Belum Lengkap!',
                                            'Silakan pilih Akun (Account) pengirim terlebih dahulu.',
                                          );
                                          return;
                                        }
                                        if (selectedChat == 'Group') {
                                          if (selectedGroup == null ||
                                              selectedGroup!.trim().isEmpty ||
                                              selectedGroup!.contains(
                                                'No Groups',
                                              ) ||
                                              selectedGroup!.contains(
                                                'Tidak ada grup',
                                              )) {
                                            showValidationToast(
                                              'Kolom Belum Lengkap!',
                                              'Please select a Group from the available list.',
                                            );
                                            return;
                                          }
                                        } else {
                                          if (selectedTo == 'Contact' &&
                                              (selectedContact == null ||
                                                  selectedContact!
                                                      .trim()
                                                      .isEmpty ||
                                                  selectedContact!.contains(
                                                    'No Contacts',
                                                  ))) {
                                            showValidationToast(
                                              'Kolom Belum Lengkap!',
                                              'Please select a Contact recipient from the available list.',
                                            );
                                            return;
                                          } else if (selectedTo == 'Manual' &&
                                              manualInput.trim().isEmpty) {
                                            showValidationToast(
                                              'Kolom Belum Lengkap!',
                                              'Silakan masukkan nomor telepon tujuan secara manual.',
                                            );
                                            return;
                                          } else if (selectedTo == 'Link' &&
                                              (selectedLink == null ||
                                                  selectedLink!
                                                      .trim()
                                                      .isEmpty)) {
                                            showValidationToast(
                                              'Kolom Belum Lengkap!',
                                              'Silakan pilih Data Link tujuan dari daftar.',
                                            );
                                            return;
                                          }
                                        }

                                        // Dapatkan Id akun yang dipilih dalam format integer
                                        int accountIdInt = 0;
                                        if (selectedAccount != null) {
                                          final idx = accountNames.indexOf(
                                            selectedAccount!,
                                          );
                                          if (idx >= 0 &&
                                              idx < filteredAccounts.length) {
                                            accountIdInt =
                                                int.tryParse(
                                                  (filteredAccounts[idx]['Id'] ??
                                                              filteredAccounts[idx]['id'])
                                                          ?.toString() ??
                                                      '',
                                                ) ??
                                                0;
                                          }
                                        }

                                        // Dapatkan Id channel yang dipilih dalam format integer
                                        int channelIdInt = 1;
                                        if (selectedChannel != null) {
                                          final idx = channelNames.indexOf(
                                            selectedChannel!,
                                          );
                                          if (idx >= 0 &&
                                              idx < channels.length) {
                                            channelIdInt =
                                                int.tryParse(
                                                  (channels[idx]['Id'] ??
                                                              channels[idx]['id'])
                                                          ?.toString() ??
                                                      '',
                                                ) ??
                                                1;
                                          }
                                        }

                                        // Temukan ID penerima berdasarkan opsi yang dipilih
                                        String? receiver;
                                        int? contactId;
                                        int? linkId;
                                        int? groupId;
                                        String? groupName;
                                        bool isGroup = selectedChat == 'Group';
                                        String? contactAvatarUrl;
                                        String? selectedContactOriginalName;
                                        String? contactPhoneFallback;

                                        if (isGroup) {
                                          if (selectedGroup != null) {
                                            final idx = groupNames.indexOf(
                                              selectedGroup!,
                                            );
                                            if (idx >= 0 &&
                                                idx < filteredGroups.length) {
                                              final grp = filteredGroups[idx];
                                              debugPrint(
                                                'ChatList: Selected Group RAW: $grp',
                                              );
                                              final rawGrpId =
                                                  (grp['Id'] ??
                                                          grp['id'] ??
                                                          grp['GroupId'] ??
                                                          grp['GrpId'] ??
                                                          grp['LinkTmp'])
                                                      ?.toString()
                                                      .trim();
                                              final cleanGrpId =
                                                  (rawGrpId != null &&
                                                      rawGrpId.toLowerCase() !=
                                                          'null' &&
                                                      rawGrpId.toLowerCase() !=
                                                          'undefined')
                                                  ? rawGrpId
                                                  : null;
                                              groupId = int.tryParse(
                                                cleanGrpId ?? '',
                                              );
                                              for (final key in const [
                                                'Name',
                                                'DisplayName',
                                                'Title',
                                                'Nm',
                                                'nm',
                                                'GroupName',
                                              ]) {
                                                final v = grp[key]
                                                    ?.toString()
                                                    .trim();
                                                final vl = v?.toLowerCase();
                                                if (v != null &&
                                                    v.isNotEmpty &&
                                                    vl != 'null' &&
                                                    vl != 'undefined') {
                                                  groupName = v;
                                                  break;
                                                }
                                              }
                                              contactAvatarUrl =
                                                  (grp['Photo'] ??
                                                          grp['photo'] ??
                                                          grp['GrpImg'] ??
                                                          grp['GroupImg'] ??
                                                          grp['Img'] ??
                                                          grp['AvatarUrl'] ??
                                                          grp['Picture'])
                                                      ?.toString();
                                              receiver = cleanGrpId;
                                              debugPrint(
                                                'ChatList: Receiver (GroupId): $receiver, Parsed GrpId: $groupId, GroupName: $groupName',
                                              );
                                            }
                                          }
                                          if (groupId == null || groupId == 0) {
                                            showValidationToast(
                                              'Data Grup Tidak Valid',
                                              'ID grup tidak ditemukan atau tidak valid. Silakan pilih grup lain.',
                                            );
                                            return;
                                          }
                                        } else {
                                          if (selectedTo == 'Contact' &&
                                              selectedContact != null) {
                                            final idx = contactNames.indexOf(
                                              selectedContact!,
                                            );
                                            if (idx >= 0 &&
                                                idx < filteredContacts.length) {
                                              final contact =
                                                  filteredContacts[idx];
                                              debugPrint(
                                                'ChatList: Selected Contact RAW: $contact',
                                              );
                                              receiver =
                                                  (contact['Id'] ??
                                                          contact['id'])
                                                      ?.toString();
                                              contactId = int.tryParse(
                                                receiver ?? '',
                                              );
                                              selectedContactOriginalName =
                                                  (contact['Name'] ??
                                                          contact['FullName'] ??
                                                          contact['Nm'] ??
                                                          contact['DisplayName'])
                                                      ?.toString();
                                              contactAvatarUrl =
                                                  (contact['Photo'] ??
                                                          contact['photo'] ??
                                                          contact['Picture'] ??
                                                          contact['AvatarUrl'] ??
                                                          contact['Img'])
                                                      ?.toString();
                                              contactPhoneFallback =
                                                  (contact['Hp'] ??
                                                          contact['Phone'] ??
                                                          contact['Mobile'] ??
                                                          contact['Telp'] ??
                                                          contact['LinkTmp'] ??
                                                          contact['ExtId'])
                                                      ?.toString();
                                              debugPrint(
                                                'ChatList: Receiver (Id): $receiver, Parsed CtId: $contactId, FallbackPhone: $contactPhoneFallback',
                                              );

                                              // CARI LeadLink yang cocok dengan Channel (database/platfom) & Akun
                                              // agar obrolan yang dibuka memiliki riwayat pesan yang benar.
                                              final leadLinks =
                                                  contact['LeadLinks'];
                                              if (leadLinks is List &&
                                                  leadLinks.isNotEmpty) {
                                                Map? targetLink;
                                                for (final l in leadLinks) {
                                                  if (l is Map) {
                                                    final lChId =
                                                        l['ChId']?.toString() ??
                                                        l['Ch']?.toString() ??
                                                        l['ChannelId']
                                                            ?.toString() ??
                                                        l['chId']?.toString() ??
                                                        '';
                                                    final lAccId =
                                                        l['AccId']
                                                            ?.toString() ??
                                                        l['AccountId']
                                                            ?.toString() ??
                                                        l['IdAccount']
                                                            ?.toString() ??
                                                        l['accId']
                                                            ?.toString() ??
                                                        '';

                                                    final isWaLink =
                                                        lChId == '1' ||
                                                        lChId == '1557' ||
                                                        lChId == '1561';
                                                    final isTgLink =
                                                        lChId == '2';
                                                    final isChannelMatch =
                                                        lChId ==
                                                            channelIdInt
                                                                .toString() ||
                                                        (isSelectedChannelWhatsApp &&
                                                            isWaLink) ||
                                                        (isSelectedChannelTelegram &&
                                                            isTgLink);

                                                    if (isChannelMatch) {
                                                      if (accountIdInt > 0 &&
                                                          lAccId ==
                                                              accountIdInt
                                                                  .toString()) {
                                                        targetLink = l;
                                                        break;
                                                      } else if (targetLink ==
                                                          null) {
                                                        targetLink = l;
                                                      }
                                                    }
                                                  }
                                                }
                                                if (targetLink != null) {
                                                  linkId = int.tryParse(
                                                    targetLink['Id']
                                                            ?.toString() ??
                                                        targetLink['id']
                                                            ?.toString() ??
                                                        '',
                                                  );
                                                }
                                                // Jika targetLink == null tetapi kontak valid (memiliki contactId),
                                                // biarkan linkId = null; API createNewRoom akan menetapkan
                                                // To: 1 dengan CtId: contactId secara otomatis.
                                              }
                                            }
                                          } else if (selectedTo == 'Manual') {
                                            receiver = manualInput;
                                          } else if (selectedTo == 'Link' &&
                                              selectedLink != null) {
                                            final idx = linkNames.indexOf(
                                              selectedLink!,
                                            );
                                            if (idx >= 0 &&
                                                idx < links.length) {
                                              final l = links[idx];
                                              final rawLinkId =
                                                  (l['Id'] ?? l['id'])
                                                      ?.toString();
                                              linkId = int.tryParse(
                                                rawLinkId ?? '',
                                              );
                                              receiver =
                                                  rawLinkId ?? selectedLink;
                                              contactAvatarUrl =
                                                  (l['Photo'] ??
                                                          l['photo'] ??
                                                          l['Picture'] ??
                                                          l['AvatarUrl'] ??
                                                          l['Img'])
                                                      ?.toString();
                                            }
                                          }
                                        }

                                        if (receiver == null ||
                                            receiver.isEmpty) {
                                          showValidationToast(
                                            'Kolom Belum Lengkap!',
                                            'Silakan periksa kembali data ${isGroup ? "grup" : "penerima"} yang dipilih.',
                                          );
                                          return;
                                        }

                                        // CEK PERCAKAPAN SEBELUMNYA YANG BELUM RESOLVED:
                                        // Jika percakapan belum resolved, tidak menambahkan lagi
                                        // jadi masih menggunakan percakapan sebelumnya dan otomatis membukanya.
                                        final cp = context.read<ChatProvider>();
                                        final existingChat = cp
                                            .findExistingUnresolvedChat(
                                              contactId: isGroup
                                                  ? null
                                                  : (selectedTo == 'Link'
                                                        ? null
                                                        : contactId
                                                              ?.toString()),
                                              linkId: linkId?.toString(),
                                              phone: selectedTo == 'Manual'
                                                  ? manualInput
                                                  : (linkId == null
                                                        ? contactPhoneFallback
                                                        : null),
                                              senderName: isGroup
                                                  ? null
                                                  : (selectedContactOriginalName ??
                                                        selectedContact),
                                              groupId: isGroup
                                                  ? (groupId?.toString() ??
                                                        receiver)
                                                  : null,
                                              groupName: isGroup
                                                  ? (groupName ??
                                                        selectedGroup ??
                                                        manualInput)
                                                  : null,
                                              isGroup: isGroup,
                                              channelId: channelIdInt > 0
                                                  ? channelIdInt.toString()
                                                  : null,
                                              accountId: accountIdInt > 0
                                                  ? accountIdInt.toString()
                                                  : null,
                                            );

                                        if (existingChat != null) {
                                          Navigator.pop(dialogContext);

                                          if (_scrollController.hasClients) {
                                            _scrollController.animateTo(
                                              0,
                                              duration: const Duration(
                                                milliseconds: 300,
                                              ),
                                              curve: Curves.easeOut,
                                            );
                                          }

                                          if (widget.onChatSelected != null) {
                                            widget.onChatSelected!(
                                              existingChat,
                                            );
                                          } else {
                                            await Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => ChatDetailPage(
                                                  chat: existingChat,
                                                ),
                                              ),
                                            );
                                          }

                                          unawaited(cp.refreshFirstPage());
                                          return;
                                        }

                                        setDialogState(
                                          () => isCreatingRoom = true,
                                        );

                                        // Buat ruang obrolan (room) melalui POST /Inbox/CreateRoom sesuai parameter To:
                                        // - Private + Contact -> To: 1 (CtId)
                                        // - Private + Link    -> To: 2 (LinkId)
                                        // - Private + Manual  -> To: 3 (Manual)
                                        // - Group             -> isGroup: true (Chat=1, GrpId)
                                        final int resolvedToType = isGroup
                                            ? 3
                                            : (selectedTo == 'Link'
                                                  ? 2
                                                  : (selectedTo == 'Manual'
                                                        ? 3
                                                        : 1));
                                        final result = await chatService
                                            .createNewRoom(
                                              accountId: accountIdInt,
                                              channelId: channelIdInt,
                                              contactId:
                                                  (!isGroup &&
                                                      selectedTo == 'Contact')
                                                  ? contactId
                                                  : null,
                                              linkId: selectedTo == 'Link'
                                                  ? linkId
                                                  : null,
                                              groupId: isGroup ? groupId : null,
                                              manualNumber:
                                                  selectedTo == 'Manual'
                                                  ? manualInput.trim()
                                                  : null,
                                              isGroup: isGroup,
                                              toType: resolvedToType,
                                            );

                                        if (!mounted) return;
                                        setDialogState(
                                          () => isCreatingRoom = false,
                                        );

                                        if (result['success'] == true) {
                                          Navigator.pop(dialogContext);

                                          // Muat ulang daftar chat dan navigasikan layar ke ruang chat yang baru dibuat
                                          if (mounted) {
                                            // Tanpa jeda & tanpa fetch ulang: bangun ChatModel optimistik
                                            // dari data form + roomId, sisipkan ke daftar lokal, lalu
                                            // langsung navigasi (target <500ms). Sinkronisasi dilakukan
                                            // di latar belakang tanpa menghambat navigasi.
                                            String cleanField(String? v) {
                                              if (v == null) return '';
                                              final t = v.trim();
                                              final l = t.toLowerCase();
                                              if (t.isEmpty ||
                                                  l == 'null' ||
                                                  l == 'undefined') {
                                                return '';
                                              }
                                              return t;
                                            }

                                            final String rawNewRoomId =
                                                result['roomId']
                                                    ?.toString()
                                                    .trim() ??
                                                '';
                                            if (isGroup &&
                                                (rawNewRoomId.isEmpty ||
                                                    rawNewRoomId == '0' ||
                                                    rawNewRoomId.toLowerCase() ==
                                                        'null')) {
                                              showDialog(
                                                context: context,
                                                builder: (ctx) => AlertDialog(
                                                  title: const Text(
                                                    'Failed to Create Conversation',
                                                  ),
                                                  content: const Text(
                                                    'Room grup belum berhasil dibuat di server (RoomId tidak ditemukan). Silakan coba lagi.',
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                      onPressed: () =>
                                                          Navigator.pop(ctx),
                                                      child: const Text(
                                                        'Tutup',
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              );
                                              return;
                                            }
                                            final String newRoomIdStr =
                                                (rawNewRoomId.isNotEmpty &&
                                                    (isGroup ||
                                                        !rawNewRoomId
                                                            .startsWith('-')))
                                                ? rawNewRoomId
                                                : '${DateTime.now().millisecondsSinceEpoch}';

                                            final resolvedCtId =
                                                result['contactId']
                                                    ?.toString() ??
                                                (contactId?.toString() ?? '');
                                            String resolvedLinkId =
                                                result['linkId']?.toString() ??
                                                (linkId?.toString() ?? '');
                                            if (!isGroup &&
                                                (resolvedLinkId.startsWith(
                                                      '-',
                                                    ) ||
                                                    resolvedLinkId.contains(
                                                      '@g.us',
                                                    ) ||
                                                    resolvedLinkId.contains(
                                                      '@group',
                                                    ))) {
                                              resolvedLinkId = '';
                                            }
                                            final resolvedAccId =
                                                result['accountId']
                                                    ?.toString() ??
                                                accountIdInt.toString();
                                            String resolvedCtRealId = isGroup
                                                ? cleanField(
                                                    result['ctRealId']
                                                        ?.toString(),
                                                  )
                                                : (result['ctRealId']
                                                          ?.toString() ??
                                                      (contactPhoneFallback ??
                                                          receiver));
                                            if (!isGroup &&
                                                (resolvedCtRealId.startsWith(
                                                      '-',
                                                    ) ||
                                                    resolvedCtRealId.contains(
                                                      '@g.us',
                                                    ) ||
                                                    resolvedCtRealId.contains(
                                                      '@group',
                                                    ))) {
                                              resolvedCtRealId =
                                                  contactPhoneFallback ?? '';
                                            }

                                            final resolvedGroupName =
                                                cleanField(
                                                  result['groupName']
                                                      ?.toString(),
                                                ).isNotEmpty
                                                ? cleanField(
                                                    result['groupName']
                                                        ?.toString(),
                                                  )
                                                : (cleanField(
                                                        groupName,
                                                      ).isNotEmpty
                                                      ? cleanField(groupName)
                                                      : (cleanField(
                                                              selectedGroup,
                                                            ).isNotEmpty
                                                            ? cleanField(
                                                                selectedGroup,
                                                              )
                                                            : 'Group'));

                                            final String resolvedSender =
                                                isGroup
                                                ? resolvedGroupName
                                                : (selectedContactOriginalName
                                                              ?.isNotEmpty ==
                                                          true
                                                      ? selectedContactOriginalName!
                                                      : (selectedContact
                                                                    ?.isNotEmpty ==
                                                                true
                                                            ? selectedContact!
                                                            : (manualInput
                                                                      .isNotEmpty
                                                                  ? manualInput
                                                                  : 'New Chat')));

                                            final String normalizedChId =
                                                isSelectedChannelTelegram
                                                ? '2'
                                                : (isSelectedChannelWhatsApp
                                                      ? '1'
                                                      : channelIdInt
                                                            .toString());

                                            final cp = context
                                                .read<ChatProvider>();

                                            // Cek apakah room yang dikembalikan server ternyata sudah ada di memori dan belum resolved
                                            final ChatModel? existingById = cp
                                                .findUnresolvedChatById(
                                                  newRoomIdStr,
                                                );

                                            final ChatModel chatToOpen;
                                            if (existingById != null) {
                                              chatToOpen = existingById;
                                            } else {
                                              final newChat = ChatModel(
                                                id: newRoomIdStr,
                                                contactId: isGroup
                                                    ? ''
                                                    : (resolvedCtId.isNotEmpty
                                                          ? resolvedCtId
                                                          : receiver),
                                                sender: resolvedSender,
                                                lastMessage: '',
                                                time: DateTime.now()
                                                    .toIso8601String(),
                                                unreadCount: 0,
                                                status: 'Unassigned',
                                                agentName: '',
                                                tags: [],
                                                avatarUrl: contactAvatarUrl,
                                                lastMessageType: null,
                                                channelName:
                                                    selectedAccount
                                                            ?.isNotEmpty ==
                                                        true
                                                    ? selectedAccount!
                                                    : (selectedChannel ?? ''),
                                                channelType:
                                                    selectedChannel ?? '',
                                                isPinned: false,
                                                isArchived: false,
                                                chId: normalizedChId,
                                                funnel: '',
                                                isGroup: isGroup,
                                                isBlocked: false,
                                                isLastMessageFromMe: true,
                                                needReply: false,
                                                accountId: resolvedAccId,
                                                ctRealId: resolvedCtRealId,
                                                link: resolvedLinkId,
                                                campaign: '',
                                                deal: '',
                                                groupName: isGroup
                                                    ? resolvedGroupName
                                                    : '',
                                                groupId: isGroup
                                                    ? (cleanField(
                                                            result['groupId']
                                                                ?.toString(),
                                                          ).isNotEmpty
                                                          ? cleanField(
                                                              result['groupId']
                                                                  ?.toString(),
                                                            )
                                                          : (groupId
                                                                    ?.toString() ??
                                                                receiver))
                                                    : '',
                                              );

                                              cp.insertLocalChat(newChat);

                                              // Pastikan kolom tampilan di server terisi agar Nobox AI tidak menampilkan null/undefined
                                              final hasValidServerRoom =
                                                  rawNewRoomId.isNotEmpty &&
                                                  !newRoomIdStr.startsWith(
                                                    '-',
                                                  ) &&
                                                  !RegExp(
                                                    r'^1[6-9]\d{11}$',
                                                  ).hasMatch(newRoomIdStr);
                                              if (hasValidServerRoom &&
                                                  !isGroup) {
                                                unawaited(
                                                  chatService
                                                      .ensureRoomPhoneDisplay(
                                                        newRoomIdStr,
                                                        contactPhoneFallback ??
                                                            receiver,
                                                        contactName:
                                                            resolvedSender,
                                                        contactRealId:
                                                            resolvedCtRealId,
                                                      ),
                                                );
                                              }

                                              if (contactAvatarUrl != null &&
                                                  contactAvatarUrl.isNotEmpty) {
                                                if (newRoomIdStr.isNotEmpty) {
                                                  cp.saveCachedAvatarUrl(
                                                    newRoomIdStr,
                                                    contactAvatarUrl,
                                                  );
                                                }
                                                if (resolvedCtId.isNotEmpty) {
                                                  cp.saveCachedAvatarUrl(
                                                    resolvedCtId,
                                                    contactAvatarUrl,
                                                  );
                                                }
                                                if (isGroup &&
                                                    groupId != null &&
                                                    groupId > 0) {
                                                  cp.saveCachedAvatarUrl(
                                                    groupId.toString(),
                                                    contactAvatarUrl,
                                                  );
                                                }
                                              }
                                              if (!isGroup &&
                                                  selectedContactOriginalName !=
                                                      null &&
                                                  selectedContactOriginalName
                                                      .isNotEmpty) {
                                                if (newRoomIdStr.isNotEmpty) {
                                                  cp.saveCachedContactName(
                                                    newRoomIdStr,
                                                    selectedContactOriginalName,
                                                  );
                                                }
                                                if (resolvedCtId.isNotEmpty) {
                                                  cp.saveCachedContactName(
                                                    resolvedCtId,
                                                    selectedContactOriginalName,
                                                  );
                                                }
                                              }
                                              chatToOpen = newChat;
                                            }

                                            // Scroll ke atas agar chat baru tampak di posisi teratas.
                                            if (_scrollController.hasClients) {
                                              _scrollController.animateTo(
                                                0,
                                                duration: const Duration(
                                                  milliseconds: 300,
                                                ),
                                                curve: Curves.easeOut,
                                              );
                                            }

                                            if (widget.onChatSelected != null) {
                                              widget.onChatSelected!(
                                                chatToOpen,
                                              );
                                            } else {
                                              await Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      ChatDetailPage(
                                                        chat: chatToOpen,
                                                      ),
                                                ),
                                              );
                                            }

                                            // Sinkronisasi latar belakang (tanpa await) agar data
                                            // list ter-update setelah navigasi.
                                            unawaited(
                                              context
                                                  .read<ChatProvider>()
                                                  .refreshFirstPage(),
                                            );
                                          }
                                        } else {
                                          showDialog(
                                            context: dialogContext,
                                            builder: (ctx) => AlertDialog(
                                              title: const Text(
                                                'Failed to Create Conversation',
                                              ),
                                              content: Text(
                                                'Terjadi kesalahan:\n\n${result['error']}\n\nPastikan konfigurasi channel di server sudah benar dan sedang online.',
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () =>
                                                      Navigator.pop(ctx),
                                                  child: const Text('Tutup'),
                                                ),
                                              ],
                                            ),
                                          );
                                        }
                                      },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.blue,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                                child: isCreatingRoom
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Text('Create'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // FITUR: Tile Akses Arsip
  // FUNGSI: Menampilkan baris di atas daftar chat untuk mengakses halaman Arsip, lengkap dengan jumlah (badge) chat yang saat ini diarsipkan.
  Widget _buildArchivedTile(BuildContext context, int count) {
    return ListTile(
      leading: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12),
        child: Icon(Icons.archive_outlined, color: Colors.blue),
      ),
      title: const Text(
        'Diarsipkan',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      trailing: Text(
        count.toString(),
        style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold),
      ),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ArchiveListPage()),
        );
      },
    );
  }

  // FITUR: Dialog Tambah Kontak Baru
  // FUNGSI: Menampilkan pop-up formulir modal untuk menambahkan kontak baru ke sistem Nobox
  void _showAddContactDialog() async {
    final result = await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => const AddContactDialog(),
    );

    if (!mounted || result == null) return;

    if (result is ChatModel) {
      if (widget.onChatSelected != null) {
        widget.onChatSelected!(result);
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ChatDetailPage(chat: result)),
        );
      }
    }
  }

  // FITUR: Dialog Konfirmasi Keluar (Logout)
  // FUNGSI: Menampilkan popup peringatan dan menghapus cache lokal (provider) sebelum membawa pengguna kembali ke layar login.
  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('logout')),
        content: Text(context.tr('logout_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('cancel')),
          ),
          TextButton(
            onPressed: () {
              // Bersihkan cache (tags, funnels, chatrooms) sebelum logout agar tidak bocor ke sesi login akun berikutnya
              context.read<ChatProvider>().clearChatDataForAccountSwitch();
              context.read<AuthProvider>().logout();
              Navigator.pushNamedAndRemoveUntil(
                context,
                AppRoutes.login,
                (route) => false,
              );
            },
            child: Text(
              context.tr('logout'),
              style: const TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
  }

  /// Shimmer skeleton loading indicator for infinite scroll (3 items)
  // FITUR: Skeleton Loading (Pagination)
  // FUNGSI: Menampilkan animasi kerangka memuat (shimmer effect) di bagian bawah daftar chat saat aplikasi sedang menarik data halaman berikutnya.
  Widget _buildLoadingMoreSkeleton(bool isDark) {
    return _ShimmerLoadingWidget(isDark: isDark);
  }

  // FITUR: Status Badge (Assigned/Resolved/dll)
  // FUNGSI: Merender label kecil di kanan bawah chat tile berdasarkan status tiket obrolan, dengan warna yang disesuaikan.
  Widget _buildStatusBadge(String status) {
    if (status.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    Color color;
    switch (status) {
      case 'Resolved':
        color = const Color(0xFF2E7D32); // Green
        break;
      case 'Assigned':
        color = const Color(0xFF1F7DCE); // Blue matching Nobox chat
        break;
      case 'Unassigned':
        color = const Color(0xFFE65100); // Orange
        break;
      default:
        color = Colors.grey.shade700;
    }

    // Label Status Tag ('Assigned', 'Resolved', dll) di kanan bawah sesuai desain Nobox Chat
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: isDark ? Colors.transparent : Colors.white,
        border: Border.all(color: color, width: 1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: isDark
              ? (status == 'Assigned' ? const Color(0xFF42A5F5) : color)
              : color,
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildChatTile(
    BuildContext context,
    ChatModel chat,
    ChatProvider chatProvider,
    bool isDark,
  ) {
    final chatSettings = context.watch<ChatSettingsProvider>();
    final isMultiSelected = _selectedChats.contains(chat.id);
    final isActiveMaster = widget.selectedChatId == chat.id;

    Color _getTileColor() {
      if (isMultiSelected) {
        return isDark
            ? Colors.blue.shade900.withOpacity(0.3)
            : Colors.blue.shade50;
      } else if (isActiveMaster) {
        return isDark ? Colors.white.withOpacity(0.08) : Colors.grey.shade200;
      }
      return isDark ? const Color(0xFF1F2C34) : Colors.white;
    }

    return _SwipeableChatTile(
      key: ValueKey('swipe_${chat.id}'),
      chat: chat,
      chatProvider: chatProvider,
      isDark: isDark,
      child: Container(
        color: _getTileColor(),
        child: Column(
          children: [
            InkWell(
              onTap: () async {
                if (_selectedChats.isNotEmpty) {
                  setState(() {
                    if (isMultiSelected)
                      _selectedChats.remove(chat.id);
                    else
                      _selectedChats.add(chat.id);
                  });
                  return;
                }
                chatProvider.markAsRead(chat.id);
                if (widget.onChatSelected != null) {
                  widget.onChatSelected!(chat);
                } else {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChatDetailPage(chat: chat),
                    ),
                  );
                }

                // Kita hanya refresh jika onChatSelected null (mode mobile navigation)
                // Jalankan setelah animasi pop selesai agar tidak terjadi freeze / frame drop
                if (mounted && widget.onChatSelected == null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      chatProvider.refreshFirstPage();
                    }
                  });
                }
              },
              onLongPress: () {
                if (_selectedChats.isEmpty) {
                  setState(() => _selectedChats.add(chat.id));
                } else {
                  _showChatOptions(context, chat, chatProvider);
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // ── Avatar ──
                      Align(
                        alignment: Alignment.topCenter,
                        child: _selectedChats.isNotEmpty
                            ? Container(
                                width: 48,
                                height: 48,
                                alignment: Alignment.center,
                                child: Icon(
                                  isMultiSelected
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked,
                                  color: isMultiSelected
                                      ? Colors.blue.shade600
                                      : Colors.grey.shade400,
                                  size: 28,
                                ),
                              )
                            : GestureDetector(
                                onTap: () {
                                  ProfilePhotoDialog.show(
                                    context,
                                    chat: chat,
                                    contactName:
                                        chatProvider.getSavedContactName(
                                          chat,
                                        ) ??
                                        chat.sender,
                                    avatarUrl:
                                        chatProvider.getSavedAvatarUrl(chat) ??
                                        chat.avatarUrl,
                                    onChatTap: widget.onChatSelected != null
                                        ? () => widget.onChatSelected!(chat)
                                        : null,
                                  );
                                },
                                child: AuthenticatedAvatar(
                                  imageUrl:
                                      chatProvider.getSavedAvatarUrl(chat) ??
                                      chat.avatarUrl,
                                  size: 48,
                                  isGroup: chat.isGroupChat,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),

                      // ── Content ──
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Row 1: Name
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    chatProvider.getSavedContactName(chat) ??
                                        chat.sender,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: isDark
                                          ? Colors.white
                                          : Colors.black,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),

                            // Row 2: Last message
                            _buildLastMessageRow(
                              chat,
                              isDark,
                              needReplyEnabled: chatProvider.needReplyEnabled,
                            ),

                            // Row 3: Channel Icon and Name
                            if (chat.channelName.isNotEmpty &&
                                chat.channelName != 'Not Found') ...[
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  ChannelIcon(
                                    chId: chat.chId,
                                    channelName:
                                        '${chat.channelType} ${chat.channelName}',
                                    size: 14,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      chat.channelName,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color:
                                            chatProvider.isAccountConnected(
                                              chat,
                                            )
                                            ? (isDark
                                                  ? Colors.grey.shade400
                                                  : Colors.grey.shade600)
                                            : (isDark
                                                  ? Colors.red.shade400
                                                  : Colors.red),
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],

                            // Row 4: Tags & Funnel (inline)
                            Builder(
                              builder: (context) {
                                final validTags = chat.tags
                                    .map(
                                      (t) => StringHelper.cleanApostrophe(
                                        t.trim(),
                                      ),
                                    )
                                    .where((t) => t.isNotEmpty)
                                    .toList();
                                final hasFunnel = chat.funnel.trim().isNotEmpty;

                                if (validTags.isEmpty && !hasFunnel)
                                  return const SizedBox.shrink();

                                return Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Row(
                                    children: [
                                      if (validTags.isNotEmpty) ...[
                                        Icon(
                                          Icons.local_offer,
                                          size: 13,
                                          color: Colors.grey.shade500,
                                        ),
                                        const SizedBox(width: 3),
                                        Flexible(
                                          child: Text(
                                            validTags.join(', '),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: isDark
                                                  ? Colors.grey.shade400
                                                  : Colors.grey.shade600,
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (validTags.isNotEmpty &&
                                          hasFunnel) ...[
                                        const SizedBox(width: 6),
                                        Text(
                                          '|',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.grey.shade400,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                      ],
                                      if (hasFunnel) ...[
                                        Icon(
                                          Icons.filter_alt,
                                          size: 13,
                                          color: Colors.grey.shade500,
                                        ),
                                        const SizedBox(width: 3),
                                        Flexible(
                                          flex: validTags.isNotEmpty ? 2 : 1,
                                          child: Text(
                                            chat.funnel.trim(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey.shade600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),

                      // ── Trailing Content (Sisi Kanan) ──
                      Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              // Jam & Pin (Row teratas sisi kanan)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _formatTime(
                                      chat.time,
                                      dateFormat: chatSettings.dateFormat,
                                      timeFormat: chatSettings.timeFormat,
                                    ),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey.shade500,
                                    ),
                                  ),
                                  if (chat.isBlocked) ...[
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.person_off,
                                      size: 14,
                                      color: Colors.red,
                                    ),
                                  ],
                                  if (chat.isPinned) ...[
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.push_pin,
                                      size: 14,
                                      color: Colors.blue.shade400,
                                    ),
                                  ],
                                ],
                              ),

                              // Badge Unread (Bentuk Oval simetris persis Nobox Chat)
                              if (chat.unreadCount > 0) ...[
                                const SizedBox(height: 6),
                                Container(
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 18,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1F7DCE),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    chat.unreadCount > 99
                                        ? '99+'
                                        : chat.unreadCount.toString(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      height: 1.1,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ],
                          ),

                          // Status badge
                          _buildStatusBadge(chat.status),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              height: 0.5,
              color: isDark
                  ? Colors.white.withOpacity(0.1)
                  : Colors.grey.shade300,
            ),
          ],
        ),
      ),
    );
  }

  // FITUR: Preview Pesan Terakhir (Indikator Warna & Tipe)
  // FUNGSI: Menampilkan cuplikan pesan terakhir di daftar chat dan membedakan ikon lampiran.
  Widget _buildLastMessageRow(
    ChatModel chat,
    bool isDark, {
    bool needReplyEnabled = true,
  }) {
    // Need Reply ON + belum dibuka + pesan terakhir dari customer -> merah.
    final bool isNeedReplyUnread = shouldHighlightNeedReply(
      chat,
      needReplyEnabled: needReplyEnabled,
    );
    final Color messageColor = isNeedReplyUnread
        ? (isDark ? Colors.red.shade300 : Colors.red.shade700)
        : (isDark ? Colors.grey.shade400 : Colors.grey.shade600);

    String displayMessage = chat.lastMessage;
    bool isDeletedMessage = false;
    // Issue 4: pesan edit/protocol/document(empty)/file kosong → placeholder Inggris
    bool isUnsupportedMessage = isUnsupportedWhatsAppContent(chat.lastMessage);
    if (displayMessage.trim().toLowerCase() == 'document(empty)') {
      displayMessage = '';
      isUnsupportedMessage = true;
    } else if (displayMessage.contains('Site.Inbox.DeletedMessage')) {
      displayMessage = '';
      isDeletedMessage = true;
      isUnsupportedMessage = true;
    }
    final trimmedMsg = displayMessage.trim();
    bool parsedAsMedia = false;

    // FIX: Tangani label manual & audio terlebih dahulu sebelum JSON parsing.
    // Jika lastMessage diketik paksa secara lokal atau berupa nama file rekaman suara,
    // langsung atur ke Voice Note agar tidak tertimpa oleh chat.lastMessageType ("Document") yang usang.
    final lowerTrimmed = trimmedMsg.toLowerCase();

    bool isAudioMessage(String str) {
      if (str.isEmpty) return false;
      final lower = str.toLowerCase().trim();
      if (lower == '🎤 pesan suara' ||
          lower == 'pesan suara' ||
          lower == '🎵 voice note' ||
          lower == 'voice note' ||
          lower == 'voice' ||
          lower == 'audio' ||
          lower == 'voice(empty)' ||
          lower == 'voice (empty)' ||
          lower == 'audio(empty)' ||
          lower == 'audio (empty)') {
        return true;
      }
      if (lower.startsWith('voice_') ||
          lower.startsWith('aud-') ||
          lower.startsWith('ptt-') ||
          lower.contains('voice_') ||
          lower.contains('ptt-')) {
        return true;
      }
      return const [
        '.ogg',
        '.opus',
        '.mp3',
        '.wav',
        '.m4a',
        '.aac',
        '.weba',
        '.amr',
      ].any((ext) => lower.contains(ext));
    }

    String formatPhotoPreview(String text, {String? caption}) {
      final cap = (caption ?? '').trim();
      if (cap.isNotEmpty) {
        final cleanedCap = cap
            .replaceAll('📷', '')
            .replaceAll('🖼️', '')
            .replaceAll('🖼', '')
            .replaceAll(RegExp(r'^(Photo|Foto)\s*', caseSensitive: false), '')
            .trim();
        return cleanedCap.isNotEmpty ? '📷 $cleanedCap' : '📷 Photo';
      }

      String t = text.trim();
      t = t
          .replaceAll('📷', '')
          .replaceAll('🖼️', '')
          .replaceAll('🖼', '')
          .trim();
      final match = RegExp(
        r'^(Photo|Foto)\s*(.*)$',
        caseSensitive: false,
      ).firstMatch(t);
      if (match != null) {
        final desc = match.group(2)?.trim() ?? '';
        return desc.isNotEmpty ? '📷 $desc' : '📷 Photo';
      }
      if (t.isNotEmpty &&
          t.toLowerCase() != 'photo' &&
          t.toLowerCase() != 'foto') {
        return '📷 $t';
      }
      return '📷 Photo';
    }

    final isRawPhotoString = RegExp(
      r'^(📷|🖼️|🖼)\s*(Photo|Foto)',
      caseSensitive: false,
    ).hasMatch(trimmedMsg);
    final exactPhotoLabels = ['📷 photo', '📷 foto', '🖼 photo', '🖼 foto'];
    final exactVideoLabels = ['🎥 video', '🎬 video'];
    final exactStickerLabels = ['🌟 sticker', '🎬 sticker'];

    final isVoiceNote =
        chat.lastMessageType == '2' ||
        chat.lastMessageType?.toLowerCase() == 'voice note' ||
        chat.lastMessageType?.toLowerCase() == 'audio' ||
        isAudioMessage(trimmedMsg);

    if (isVoiceNote) {
      displayMessage = '🎤 Voice Message';
      parsedAsMedia = true;
    } else if (exactStickerLabels.contains(lowerTrimmed) ||
        chat.lastMessageType == '16' ||
        chat.lastMessageType == '17') {
      displayMessage = '🌟 Sticker';
      parsedAsMedia = true;
    } else if (isRawPhotoString ||
        exactPhotoLabels.contains(lowerTrimmed) ||
        chat.lastMessageType == '3' ||
        chat.lastMessageType?.toLowerCase() == 'photo' ||
        chat.lastMessageType?.toLowerCase() == 'image') {
      displayMessage = formatPhotoPreview(trimmedMsg);
      parsedAsMedia = true;
    } else if (exactVideoLabels.contains(lowerTrimmed) ||
        chat.lastMessageType == '4') {
      displayMessage = '🎬 Video';
      parsedAsMedia = true;
    }

    // 1. Coba parse JSON terlebih dahulu (karena prioritas detail media dari JSON lebih akurat daripada lastMessageType)
    if (!parsedAsMedia &&
        (trimmedMsg.startsWith('{') || trimmedMsg.startsWith('['))) {
      try {
        final decoded = jsonDecode(trimmedMsg);
        final fileMap = decoded is List
            ? (decoded.isNotEmpty ? decoded.first : {})
            : decoded;

        if (fileMap is Map) {
          // EXTRACT NESTED MAP IF PRESENT (Some backend payloads wrap the file details)
          Map targetMap = fileMap;
          if (targetMap['File'] is String &&
              (targetMap['File'].toString().startsWith('{') ||
                  targetMap['File'].toString().startsWith('['))) {
            try {
              final decodedFile = jsonDecode(targetMap['File']);
              if (decodedFile is List && decodedFile.isNotEmpty)
                targetMap = decodedFile.first;
              else if (decodedFile is Map)
                targetMap = decodedFile;
            } catch (_) {}
          } else if (targetMap['Files'] is List &&
              (targetMap['Files'] as List).isNotEmpty) {
            final firstItem = targetMap['Files'].first;
            if (firstItem is Map) {
              targetMap = firstItem;
            } else if (firstItem is String) {
              // If it's just a string, it might be the filename itself!
              targetMap = {
                'File': firstItem,
                'Type':
                    targetMap['Type'] ?? targetMap['type'] ?? fileMap['Type'],
              };
            }
          } else if (targetMap['Files'] is String &&
              (targetMap['Files'].toString().startsWith('{') ||
                  targetMap['Files'].toString().startsWith('['))) {
            try {
              final decodedFiles = jsonDecode(targetMap['Files']);
              if (decodedFiles is List && decodedFiles.isNotEmpty)
                targetMap = decodedFiles.first;
              else if (decodedFiles is Map)
                targetMap = decodedFiles;
            } catch (_) {}
          } else if (targetMap['Msg'] is String &&
              (targetMap['Msg'].toString().startsWith('{') ||
                  targetMap['Msg'].toString().startsWith('['))) {
            try {
              final decodedMsg = jsonDecode(targetMap['Msg']);
              if (decodedMsg is List && decodedMsg.isNotEmpty)
                targetMap = decodedMsg.first;
              else if (decodedMsg is Map)
                targetMap = decodedMsg;
            } catch (_) {}
          }

          // FIX: Buat pengecekan key JSON menjadi case-insensitive dan tangani tipe string
          final typeVal =
              targetMap['Type']?.toString() ??
              targetMap['type']?.toString() ??
              fileMap['Type']?.toString() ??
              '';

          final isPtt =
              targetMap['Ptt'] == true ||
              targetMap['IsPtt'] == true ||
              targetMap['ptt'] == true ||
              targetMap['isPtt'] == true ||
              targetMap['Ptt']?.toString().toLowerCase() == 'true' ||
              targetMap['ptt']?.toString().toLowerCase() == 'true';

          final filename =
              targetMap['Filename']?.toString().toLowerCase() ??
              targetMap['filename']?.toString().toLowerCase() ??
              targetMap['File']?.toString().toLowerCase() ??
              targetMap['file']?.toString().toLowerCase() ??
              targetMap['url']?.toString().toLowerCase() ??
              targetMap['Url']?.toString().toLowerCase() ??
              '';

          final originalName =
              targetMap['OriginalName']?.toString().toLowerCase() ??
              targetMap['originalname']?.toString().toLowerCase() ??
              '';
          final caption =
              targetMap['Caption']?.toString() ??
              targetMap['caption']?.toString() ??
              '';

          final isDocument = typeVal == '5';

          bool _isWebLink(String str) {
            if (str.isEmpty) return false;
            final lower = str.toLowerCase();
            if (lower.startsWith('http')) return true;
            if (lower.startsWith('www.')) return true;
            if (lower.contains('tiktok.com') ||
                lower.contains('tiktok.co') ||
                lower.contains('instagram.com') ||
                lower.contains('youtube.com') ||
                lower.contains('youtu.be') ||
                lower.contains('shopee.co') ||
                lower.contains('tokopedia.com') ||
                lower.contains('facebook.com') ||
                lower.contains('twitter.com') ||
                lower.contains('x.com'))
              return true;
            if (RegExp(
              r'^[a-zA-Z0-9-]+\.(com|id|net|org|co|io|me|be|xyz)(\/|$)',
            ).hasMatch(lower))
              return true;
            return false;
          }

          final isWebLink =
              _isWebLink(filename) ||
              _isWebLink(originalName) ||
              _isWebLink(trimmedMsg);

          final isAudio =
              !isWebLink &&
              (isPtt ||
                  typeVal == '2' ||
                  [
                    '.ogg',
                    '.oga',
                    '.mp3',
                    '.wav',
                    '.m4a',
                    '.opus',
                    '.aac',
                    '.weba',
                    '.amr',
                  ].any(
                    (ext) =>
                        filename.contains(ext) || originalName.contains(ext),
                  ) ||
                  originalName.contains('voice note') ||
                  originalName.contains('pesan suara') ||
                  originalName.contains('voice_') ||
                  filename.contains('voice_') ||
                  filename.contains('ptt-') ||
                  originalName.contains('ptt-'));

          final isSticker =
              typeVal == '16' ||
              typeVal == '17' ||
              ['.webm', '.tgs', '.ezgif'].any(
                (s) =>
                    filename.contains(s) ||
                    originalName.contains(s) ||
                    caption.toLowerCase().contains(s) ||
                    trimmedMsg.toLowerCase().contains(s),
              ) ||
              (typeVal != '3' &&
                  (filename.contains('.webp') ||
                      originalName.contains('.webp') ||
                      caption.toLowerCase().contains('.webp') ||
                      trimmedMsg.toLowerCase().contains('.webp'))) ||
              filename.contains('sticker') ||
              originalName.contains('sticker') ||
              filename.contains('stiker') ||
              originalName.contains('stiker');

          final isImage =
              !isSticker &&
              (typeVal == '3' ||
                  (!isDocument &&
                      ['.jpg', '.jpeg', '.png', '.gif', '.webp'].any(
                        (ext) =>
                            filename.contains(ext) ||
                            originalName.contains(ext),
                      )));

          final isVideo =
              !isSticker &&
              ((typeVal == '4' && !isSticker) ||
                  (!isDocument &&
                      !isSticker &&
                      ['.mp4', '.avi', '.mov', '.3gp', '.mkv'].any(
                        (ext) =>
                            filename.contains(ext) ||
                            originalName.contains(ext),
                      )));

          final isLocation =
              typeVal == '15' ||
              typeVal == '11' ||
              trimmedMsg.toLowerCase().contains('"lat":');
          final isContact = typeVal == '14' || typeVal == '10';

          if (isSticker) {
            if (typeVal == '17' ||
                ['.webm', '.tgs', '.mp4'].any(
                  (ext) =>
                      filename.contains(ext) ||
                      originalName.contains(ext) ||
                      trimmedMsg.toLowerCase().contains(ext),
                ) ||
                displayMessage.contains('🎬')) {
              displayMessage = '🎬 Sticker';
            } else {
              displayMessage = '🌟 Sticker';
            }
            debugPrint(
              'DEBUG STICKER JSON: isSticker=$isSticker, typeVal=$typeVal, filename=$filename, originalName=$originalName, msg=$trimmedMsg => result=$displayMessage',
            );
            parsedAsMedia = true;
          } else if (isAudio) {
            displayMessage = '🎤 Voice Message';
            parsedAsMedia = true;
          } else if (isDocument && !isSticker) {
            String docName = 'Document';
            if (originalName.isNotEmpty) {
              docName =
                  targetMap['OriginalName']?.toString() ??
                  targetMap['originalname']?.toString() ??
                  'Document';
            } else if (filename.isNotEmpty) {
              docName =
                  (targetMap['Filename']?.toString() ??
                          targetMap['url']?.toString() ??
                          'Document')
                      .split('/')
                      .last;
            }
            if (caption.isNotEmpty &&
                !caption.startsWith('{') &&
                !caption.startsWith('[')) {
              displayMessage = '📎 $caption';
            } else {
              displayMessage = '📄 $docName';
            }
            parsedAsMedia = true;
          } else if (isImage) {
            displayMessage = formatPhotoPreview('', caption: caption);
            parsedAsMedia = true;
          } else if (isVideo) {
            displayMessage = '🎬 Video${caption.isNotEmpty ? ' $caption' : ''}';
            parsedAsMedia = true;
          } else if (isLocation) {
            displayMessage = '📍 Location';
            parsedAsMedia = true;
          } else if (isContact) {
            displayMessage = '👤 Contact';
            parsedAsMedia = true;
          } else if (filename.isNotEmpty || originalName.isNotEmpty) {
            // Cek apakah backend secara eksplisit memberitahu tipe media di lastMessageType
            final overrideType = chat.lastMessageType?.toLowerCase() ?? '';
            if (overrideType.contains('voice note') ||
                overrideType.contains('audio') ||
                overrideType == '2') {
              displayMessage = '🎤 Voice Message';
            } else if (overrideType.contains('image') ||
                overrideType.contains('photo') ||
                overrideType == '3') {
              displayMessage = formatPhotoPreview('', caption: caption);
            } else if (overrideType.contains('video')) {
              displayMessage =
                  '🎬 Video${caption.isNotEmpty ? ' $caption' : ''}';
            } else {
              String docName = 'Lampiran';
              if (originalName.isNotEmpty) {
                docName =
                    targetMap['OriginalName']?.toString() ??
                    targetMap['originalname']?.toString() ??
                    'Lampiran';
              } else if (filename.isNotEmpty) {
                docName =
                    (targetMap['Filename']?.toString() ??
                            targetMap['url']?.toString() ??
                            'Lampiran')
                        .split('/')
                        .last;
              }
              if (caption.isNotEmpty &&
                  !caption.startsWith('{') &&
                  !caption.startsWith('[')) {
                displayMessage = '📎 $caption';
              } else if (docName.toLowerCase().contains('document(empty)')) {
                final rawText =
                    targetMap['Msg']?.toString() ??
                    targetMap['Body']?.toString() ??
                    targetMap['Message']?.toString() ??
                    targetMap['Content']?.toString() ??
                    '';
                if (rawText.isNotEmpty &&
                    !rawText.startsWith('{') &&
                    !rawText.startsWith('[')) {
                  displayMessage = rawText;
                } else {
                  displayMessage = kUnsupportedWhatsAppLabel;
                  isUnsupportedMessage = true;
                }
              } else {
                displayMessage = '📎 $docName';
              }
              parsedAsMedia = true;
            } // Close the `else` block from line 1495
            parsedAsMedia = true;
          } else {
            // Bukan media/file yang dikenal, coba ekstrak teks mentah (misal balasan Telegram/Bot yang dibungkus JSON)
            String rawText =
                targetMap['caption']?.toString() ??
                targetMap['Caption']?.toString() ??
                targetMap['text']?.toString() ??
                targetMap['Text']?.toString() ??
                targetMap['Msg']?.toString() ??
                targetMap['msg']?.toString() ??
                targetMap['Body']?.toString() ??
                targetMap['body']?.toString() ??
                targetMap['Message']?.toString() ??
                targetMap['Content']?.toString() ??
                targetMap['content']?.toString() ??
                '';

            // Cek jika dibungkus dalam objek nested "message"
            if (rawText.isEmpty && targetMap['message'] is Map) {
              final nested = targetMap['message'] as Map;
              rawText =
                  nested['text']?.toString() ??
                  nested['caption']?.toString() ??
                  nested['Msg']?.toString() ??
                  '';
            }

            if (rawText.isNotEmpty &&
                !rawText.startsWith('{') &&
                !rawText.startsWith('[')) {
              displayMessage = rawText;
              parsedAsMedia =
                  false; // Ini adalah teks biasa dari bot/user, bukan media!
            }
          }
        }
      } catch (_) {
        // Abaikan error parse, mungkin bukan JSON media
      }
    }

    // 2. Jika tidak berhasil diparse sebagai media JSON secara spesifik, cek lastMessageType dari backend
    final isLikelyPlainText =
        !trimmedMsg.startsWith('{') &&
        !trimmedMsg.startsWith('[') &&
        trimmedMsg.isNotEmpty &&
        !isAudioMessage(trimmedMsg) &&
        !exactPhotoLabels.contains(lowerTrimmed) &&
        !exactVideoLabels.contains(lowerTrimmed) &&
        !exactStickerLabels.contains(lowerTrimmed);
    if (!parsedAsMedia &&
        chat.lastMessageType != null &&
        chat.lastMessageType!.isNotEmpty) {
      final overrideType = chat.lastMessageType!.toLowerCase();

      if (overrideType.contains('voice note') ||
          overrideType.contains('audio') ||
          overrideType == '2' ||
          isAudioMessage(trimmedMsg)) {
        displayMessage = '🎤 Voice Message';
        parsedAsMedia = true;
      } else if (!isLikelyPlainText) {
        if (overrideType.contains('image') ||
            overrideType.contains('photo') ||
            overrideType == '3') {
          displayMessage = formatPhotoPreview(displayMessage);
        } else if (overrideType.contains('video') || overrideType == '4') {
          final cleaned = displayMessage
              .replaceAll('🎥', '')
              .replaceAll('📹', '')
              .replaceAll('🎬', '')
              .replaceAll('Video', '')
              .trim();
          if (displayMessage.toLowerCase().contains('.webm') ||
              displayMessage.toLowerCase().contains('.tgs') ||
              exactStickerLabels.contains(displayMessage.toLowerCase())) {
            displayMessage = '🎬 Sticker';
          } else {
            displayMessage = '🎬 Video${cleaned.isNotEmpty ? ' $cleaned' : ''}';
          }
        }
      } else if (overrideType == '16' ||
          overrideType == '17' ||
          overrideType.contains('sticker')) {
        if (overrideType == '17' ||
            displayMessage.toLowerCase().contains('.webm') ||
            displayMessage.toLowerCase().contains('.tgs') ||
            displayMessage.contains('🎬')) {
          displayMessage = '🎬 Sticker';
        } else {
          displayMessage = '🌟 Sticker';
        }
        debugPrint(
          'DEBUG STICKER OVERRIDE: overrideType=$overrideType, displayMessage (original)=${chat.lastMessage} => result=$displayMessage',
        );
      } else if (overrideType.contains('document') ||
          overrideType.contains('file') ||
          overrideType == '5') {
        if (displayMessage.contains('📎') ||
            displayMessage.contains('📁') ||
            displayMessage.contains('📄')) {
          // sudah ada emoji
        } else if (displayMessage.isEmpty) {
          displayMessage = kUnsupportedWhatsAppLabel;
          isUnsupportedMessage = true;
        } else {
          final preview = trimmedMsg.length > 35
              ? '${trimmedMsg.substring(0, 35)}...'
              : trimmedMsg;
          displayMessage = '📎 $preview';
        }
      } else if (overrideType == '15' ||
          overrideType == '11' ||
          overrideType.contains('location')) {
        displayMessage = '📍 Location';
      } else if (overrideType == '14' ||
          overrideType == '10' ||
          overrideType.contains('contact')) {
        displayMessage = '👤 Contact';
      } else if (overrideType.contains('unsupported')) {
        return Row(
          children: [
            Icon(Icons.block, size: 14, color: Colors.red.shade400),
            const SizedBox(width: 4),
            Text(
              chat.lastMessageType!,
              style: TextStyle(
                fontSize: 13,
                color: Colors.red.shade400,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        );
      } else if (overrideType == '1' || overrideType == 'text') {
        // Teks biasa, abaikan
      } else {
        // Fallback untuk tipe lain yang tidak dikenal
        displayMessage =
            '🌟 ${chat.lastMessageType}${displayMessage.isNotEmpty ? ' $displayMessage' : ''}';
      }

      if (overrideType != '1' && overrideType != 'text') {
        parsedAsMedia = true;
      }
    }

    // 3. Fallback jika string kosong dan bukan media
    // FIX: Cek apakah lastMessage asli mengandung teks readable (pesan edit/ditetik)
    // sebelum fallback ke "Lampiran"
    final originalLastMsg = chat.lastMessage.trim();
    final hasReadableOriginalText =
        originalLastMsg.isNotEmpty &&
        !originalLastMsg.startsWith('{') &&
        !originalLastMsg.startsWith('[') &&
        !originalLastMsg.toLowerCase().contains('site.inbox.deletedmessage') &&
        !originalLastMsg.toLowerCase().contains('document(empty)') &&
        !originalLastMsg.toLowerCase().contains('voice(empty)') &&
        !originalLastMsg.toLowerCase().contains('image(empty)') &&
        !originalLastMsg.toLowerCase().contains('video(empty)') &&
        !originalLastMsg.toLowerCase().contains('audio(empty)');

    if (!parsedAsMedia && displayMessage.isEmpty && !isDeletedMessage) {
      if (hasReadableOriginalText) {
        // Gunakan teks asli jika readable (misal pesan edit WhatsApp)
        displayMessage = originalLastMsg;
      } else {
        displayMessage = kUnsupportedWhatsAppLabel;
        isUnsupportedMessage = true;
      }
    }

    if (!parsedAsMedia &&
        (displayMessage == 'Document' ||
            displayMessage == '📄 Document' ||
            displayMessage == '📄 File' ||
            displayMessage == '📎 Lampiran')) {
      if (hasReadableOriginalText) {
        displayMessage = originalLastMsg;
      } else {
        displayMessage = kUnsupportedWhatsAppLabel;
        isUnsupportedMessage = true;
      }
    }

    // 4. Deteksi nama file mentah (non-JSON) berdasarkan ekstensi/pola nama
    bool isGenericAttachment =
        displayMessage.startsWith('📎') ||
        displayMessage == 'Lampiran' ||
        displayMessage.contains('RAW:');
    bool isDocumentAlready = displayMessage.startsWith('📄');

    if (!parsedAsMedia || isGenericAttachment || isDocumentAlready) {
      final lower = displayMessage
          .toLowerCase()
          .replaceAll('📎', '')
          .replaceAll('📄', '')
          .replaceAll('raw:', '')
          .trim();

      // Deteksi ekstensi audio/voice note terlebih dahulu (server sering menganggap rekaman audio sebagai Dokumen)
      if ([
            '.ogg',
            '.opus',
            '.mp3',
            '.wav',
            '.m4a',
            '.aac',
            '.amr',
            '.weba',
          ].any((ext) => lower.contains(ext)) ||
          lower.startsWith('voice_') ||
          lower.contains('voice_') ||
          lower.startsWith('ptt-') ||
          lower.contains('ptt-') ||
          lower.startsWith('aud-') ||
          lower == 'voice note' ||
          lower == 'pesan suara' ||
          chat.lastMessageType == '2' ||
          chat.lastMessageType?.toLowerCase() == 'voice note' ||
          chat.lastMessageType?.toLowerCase() == 'audio') {
        displayMessage = '🎤 Voice Message';
        parsedAsMedia = true;
      }
      // Jika sudah ditandai sebagai dokumen (📄), TETAP jadikan Dokumen terlepas dari ekstensinya!
      else if (isDocumentAlready) {
        // Tampilkan nama aslinya jika ada (tapi dibersihkan), atau cukup "Dokumen" jika berantakan
        if (lower.contains('img-') ||
            lower.contains('vid-') ||
            lower.contains('wa00')) {
          displayMessage = '📄 Dokumen';
        } else {
          // Pertahankan nama file asli jika dirasa rapi (misal: "📄 Laporan.pdf")
          displayMessage = displayMessage;
        }
        parsedAsMedia = true;
      }
      // Deteksi ekstensi gambar
      else if ([
            '.jpg',
            '.jpeg',
            '.png',
            '.gif',
            '.bmp',
          ].any((ext) => lower.endsWith(ext)) ||
          lower.startsWith('img-') ||
          lower.startsWith('img_') ||
          lower.startsWith('photo')) {
        displayMessage = formatPhotoPreview(displayMessage);
        parsedAsMedia = true;
      }
      // Deteksi stiker (WhatsApp webp, atau animasi webm/tgs)
      else if (['.webp', '.webm', '.tgs'].any((ext) => lower.endsWith(ext)) ||
          lower.startsWith('stk-')) {
        if (chat.lastMessageType == '3' && lower.endsWith('.webp')) {
          displayMessage = formatPhotoPreview(displayMessage);
        } else if (lower.endsWith('.webm') || lower.endsWith('.tgs')) {
          displayMessage = '🎬 Sticker';
        } else {
          displayMessage = '🌟 Sticker';
        }
        parsedAsMedia = true;
      }
      // Deteksi ekstensi video
      else if ([
            '.mp4',
            '.avi',
            '.mov',
            '.3gp',
            '.mkv',
          ].any((ext) => lower.endsWith(ext)) ||
          lower.startsWith('vid-') ||
          lower.startsWith('vid_')) {
        displayMessage = '🎬 Video';
        parsedAsMedia = true;
      }
      // Deteksi ekstensi dokumen
      else if ([
        '.pdf',
        '.doc',
        '.docx',
        '.xls',
        '.xlsx',
        '.ppt',
        '.pptx',
        '.txt',
        '.csv',
        '.zip',
        '.rar',
      ].any((ext) => lower.endsWith(ext))) {
        displayMessage = '📄 Dokumen';
        parsedAsMedia = true;
      }
      // Jika ada ekstensi file apapun (generic file detection)
      else if (RegExp(r'\.[a-zA-Z0-9]{2,5}$').hasMatch(lower) &&
          !lower.contains(' ') &&
          !lower.contains('@') &&
          !lower.startsWith('http') &&
          lower.length < 100) {
        displayMessage = '📎 Lampiran';
        parsedAsMedia = true;
      }
    }

    if (RegExp(
      r'^(📷|🖼️|🖼)\s*(Photo|Foto)',
      caseSensitive: false,
    ).hasMatch(displayMessage)) {
      displayMessage = formatPhotoPreview(displayMessage);
    }

    // Issue 4: pesan edit/protocol/document(empty)/file kosong → placeholder Inggris miring
    if (isUnsupportedMessage || isUnsupportedWhatsAppContent(displayMessage)) {
      displayMessage = kUnsupportedWhatsAppLabel;
    }

    final bool isUnsupportedLabel = displayMessage == kUnsupportedWhatsAppLabel;
    return Text(
      displayMessage,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13,
        color: isUnsupportedLabel && !isNeedReplyUnread
            ? (isDark ? Colors.grey.shade500 : Colors.grey.shade600)
            : messageColor,
        fontStyle: isUnsupportedLabel ? FontStyle.italic : FontStyle.normal,
      ),
    );
  }

  // FITUR: Format Waktu Relatif / Format Sesuai Preferensi User
  // FUNGSI: Mengonversi waktu standar UTC dari server menjadi format string yang ramah pembaca sesuai preferensi User (DateFormat & TimeFormat).
  String _formatTime(String rawTime, {String? dateFormat, String? timeFormat}) {
    if (rawTime.isEmpty) return '';
    return DateTimeHelper.formatChatTimestamp(
      rawTime,
      dateFormat: dateFormat,
      timeFormat: timeFormat,
    );
  }

  // FITUR: Dialog Filter Lanjutan (Advanced Filter)
  // FUNGSI: Membuka modal popup besar yang memuat API Master Data (Campaign, Funnel, Label, dll) untuk memfilter daftar obrolan secara presisi.
  void _showFilterDialog() {
    final provider = context.read<ChatProvider>();
    final chatService =
        ChatService(); // Create locally for services not exposed through provider

    // Local state for dropdowns synchronized with provider
    String? selectedStatus = provider.activeFilter == 'All'
        ? null
        : provider.activeFilter;
    if (!['Assigned', 'Unassigned', 'Resolved'].contains(selectedStatus)) {
      selectedStatus = null;
    }
    String? selectedMuteAi = provider.filterMuteAi;
    String? selectedReadStatus = provider.filterReadStatus;
    String? selectedChannel = provider.filterChannel;
    String? selectedChat = provider.filterChatType;
    List<String> selectedAccountIds = List.from(provider.filterAccountIds);
    String? selectedContactId = provider.filterContact;
    String? selectedLinkId = provider.filterLink;
    String? selectedGroupId = provider.filterGroup;
    String? selectedCampaignId = provider.filterCampaign;
    String? selectedFunnelId = provider.filterFunnel;
    String? selectedDealId = provider.filterDeal;
    String? selectedTagsId = provider.filterTags;
    String? selectedHumanAgentId = provider.filterHumanAgent;

    showDialog(
      context: context,
      builder: (context) {
        return FutureBuilder(
          future: Future.wait([
            provider.getChannelsResponse(),
            provider.getAccountsResponse(),
            provider.getContactsResponse(),
            provider.getGroupsResponse(),
            provider.getCampaignsResponse(forceRefresh: true),
            provider.getFunnels(),
            provider.getDealsResponse(),
            provider.getTags(),
            provider.getAgents(),
            provider.getLinksResponse(),
          ]),
          builder: (context, AsyncSnapshot<List<dynamic>> snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            // Extract lists gracefully into Models
            final channelsRaw =
                snapshot.data?[0] as ApiResponse<List<Map<String, dynamic>>>?;
            // FIXME: Jangan pakai Nm dari Master/Channel/List (misal: "SellerTokopedia.com")
            // karena channelType disimpan sebagai Account.Code (misal: "TokopediaCom").
            // Ambil opsi channel DARI Account list Code agar matching pasti benar.

            final accountsRaw =
                snapshot.data?[1] as ApiResponse<List<Map<String, dynamic>>>?;
            final rawAccountList = accountsRaw?.data ?? [];
            final accountList = ChatService.filterInboxAccounts(
              rawAccountList,
              masterChannels: channelsRaw?.data,
            );

            // Derive unique channel codes from account list (e.g., 'WhatsApp', 'Telegram', 'TokopediaCom')
            // Also build a display name map: Code -> prettier name
            final channelCodeToName = <String, String>{};
            for (final acc in accountList) {
              final code = acc['Code']?.toString() ?? '';
              if (code.isEmpty) continue;
              // Try to get a prettier name from Master/Channel/List via Kd matching
              final masterMatch = channelsRaw?.data?.firstWhere(
                (ch) => (ch['Kd']?.toString() ?? '') == code,
                orElse: () => <String, dynamic>{},
              );
              final displayName =
                  (masterMatch != null && masterMatch.isNotEmpty)
                  ? (masterMatch['Nm']?.toString() ?? code)
                  : code;
              channelCodeToName[code] = displayName;
            }
            // channels list = unique codes (used as filter value)
            final channels = channelCodeToName.keys.toList();

            final contactsRaw =
                snapshot.data?[2] as ApiResponse<List<Map<String, dynamic>>>?;
            final contacts =
                contactsRaw?.data
                    ?.map((e) => ContactItem.fromJson(e))
                    .toList() ??
                [];

            final groupsRaw =
                snapshot.data?[3] as ApiResponse<List<Map<String, dynamic>>>?;
            final groups =
                groupsRaw?.data?.map((e) => GroupItem.fromJson(e)).toList() ??
                [];

            final campaignsRaw =
                snapshot.data?[4] as ApiResponse<List<Map<String, dynamic>>>?;
            final campaigns =
                campaignsRaw?.data
                    ?.map((e) => CampaignItem.fromJson(e))
                    .toList() ??
                [];

            final funnelsRaw = snapshot.data?[5] as List<Map<String, dynamic>>?;
            final funnels =
                funnelsRaw?.map((e) => FunnelItem.fromJson(e)).toList() ?? [];

            final dealsRaw =
                snapshot.data?[6] as ApiResponse<List<Map<String, dynamic>>>?;
            final deals =
                dealsRaw?.data?.map((e) => DealItem.fromJson(e)).toList() ?? [];

            final tagsRaw = snapshot.data?[7] as List<Map<String, dynamic>>?;
            final tags =
                tagsRaw?.map((e) => TagItem.fromJson(e)).toList() ?? [];

            final agentsRaw = snapshot.data?[8] as List<Map<String, dynamic>>?;
            final agents =
                agentsRaw?.map((e) => HumanAgentItem.fromJson(e)).toList() ??
                [];

            final linksRaw =
                snapshot.data?[9] as ApiResponse<List<Map<String, dynamic>>>?;
            final links =
                linksRaw?.data?.map((e) => LinkItem.fromJson(e)).toList() ?? [];

            if (selectedChannel != null &&
                !channels.contains(selectedChannel) &&
                selectedChannel != '--select--')
              channels.add(selectedChannel!);

            return StatefulBuilder(
              builder: (context, setDialogState) {
                final themeProvider = Provider.of<ThemeProvider>(context);
                final isDark = themeProvider.isDarkMode;

                Widget buildDropdownRow<T>(
                  String label,
                  T? value,
                  List<T> options,
                  ValueChanged<T?> onChanged, {
                  String Function(T)? itemAsString,
                  T? allOption,
                }) {
                  final effectiveOptions = allOption != null
                      ? <T>[
                          allOption,
                          ...options.where((o) {
                            final s = itemAsString != null
                                ? itemAsString(o)
                                : o.toString();
                            final allStr = itemAsString != null
                                ? itemAsString(allOption)
                                : allOption.toString();
                            return s != allStr;
                          }),
                        ]
                      : options;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 120,
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: isDark
                                  ? AppTheme.darkTextPrimary
                                  : Colors.black,
                            ),
                          ),
                        ),
                        Expanded(
                          child: SearchableDropdown<T>(
                            value: value,
                            options: effectiveOptions,
                            onChanged: (selected) {
                              if (allOption != null && selected != null) {
                                final selStr = itemAsString != null
                                    ? itemAsString(selected)
                                    : selected.toString();
                                final allStr = itemAsString != null
                                    ? itemAsString(allOption)
                                    : allOption.toString();
                                if (selStr == allStr) {
                                  onChanged(null);
                                  return;
                                }
                              }
                              onChanged(selected);
                            },
                            itemAsString: itemAsString,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return Dialog(
                  backgroundColor: isDark
                      ? AppTheme.darkBackground
                      : Colors.white,
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  insetPadding: EdgeInsets.symmetric(
                    horizontal: MediaQuery.of(context).size.width * 0.025,
                    vertical: MediaQuery.of(context).size.height * 0.1,
                  ),
                  child: SizedBox(
                    width: MediaQuery.of(context).size.width * 0.95,
                    height: MediaQuery.of(context).size.height * 0.8,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 20,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Header
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Filter Conversation',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? AppTheme.darkTextPrimary
                                      : AppTheme.primaryColor,
                                ),
                              ),
                              IconButton(
                                onPressed: () => Navigator.pop(context),
                                icon: Icon(
                                  Icons.close,
                                  color: isDark
                                      ? AppTheme.darkTextPrimary
                                      : AppTheme.primaryColor,
                                ),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                              ),
                            ],
                          ),

                          const SizedBox(height: 20),

                          // Apply & Reset buttons
                          Row(
                            children: [
                              ElevatedButton.icon(
                                onPressed: () {
                                  // Apply filter: konfirmasi Draft Filter menjadi Applied Filter
                                  provider.applyAdvancedFilters(
                                    activeFilter: selectedStatus ?? 'All',
                                    muteAi: selectedMuteAi,
                                    readStatus: selectedReadStatus,
                                    channel: selectedChannel,
                                    chatType: selectedChat,
                                    accountIds: selectedAccountIds,
                                    contact: selectedContactId,
                                    link: selectedLinkId,
                                    group: selectedGroupId,
                                    campaign: selectedCampaignId,
                                    funnel: selectedFunnelId,
                                    deal: selectedDealId,
                                    tags: selectedTagsId,
                                    humanAgent: selectedHumanAgentId,
                                  );
                                  Navigator.pop(context);
                                },
                                icon: const Icon(Icons.filter_alt, size: 16),
                                label: const Text('Apply'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.primaryColor,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              OutlinedButton.icon(
                                onPressed: () {
                                  // Reset seluruh filter ke kondisi default, sinkronkan provider,
                                  // muat ulang Inbox, dan langsung tutup dialog filter.
                                  setDialogState(() {
                                    selectedStatus = null;
                                    selectedMuteAi = null;
                                    selectedReadStatus = null;
                                    selectedChannel = null;
                                    selectedChat = null;
                                    selectedAccountIds = [];
                                    selectedContactId = null;
                                    selectedLinkId = null;
                                    selectedGroupId = null;
                                    selectedCampaignId = null;
                                    selectedFunnelId = null;
                                    selectedDealId = null;
                                    selectedTagsId = null;
                                    selectedHumanAgentId = null;
                                  });
                                  provider.resetFilters();
                                  Navigator.pop(context);
                                },
                                icon: Icon(
                                  Icons.refresh,
                                  size: 16,
                                  color: isDark
                                      ? Colors.white
                                      : AppTheme.primaryColor,
                                ),
                                label: Text(
                                  'Reset',
                                  style: TextStyle(
                                    color: isDark
                                        ? AppTheme.darkTextPrimary
                                        : AppTheme.primaryColor,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(
                                    color: isDark
                                        ? AppTheme.darkTextPrimary
                                        : AppTheme.primaryColor,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 20),

                          // Scrollable filter rows
                          Expanded(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.zero,
                              child: Column(
                                children: [
                                  buildDropdownRow(
                                    'Status',
                                    selectedStatus,
                                    ['Assigned', 'Unassigned', 'Resolved'],
                                    (val) {
                                      setDialogState(
                                        () => selectedStatus = val,
                                      );
                                    },
                                    allOption: 'Semua',
                                  ),
                                  buildDropdownRow(
                                    'Is Mute Ai Agent',
                                    selectedMuteAi,
                                    ['Active', 'Inactive'],
                                    (val) {
                                      setDialogState(
                                        () => selectedMuteAi = val,
                                      );
                                    },
                                    allOption: 'Semua',
                                  ),
                                  buildDropdownRow(
                                    'Read Status',
                                    selectedReadStatus,
                                    ['Is Read', 'Unread'],
                                    (val) {
                                      setDialogState(
                                        () => selectedReadStatus = val,
                                      );
                                    },
                                    allOption: 'Semua',
                                  ),
                                  buildDropdownRow(
                                    'Channel',
                                    selectedChannel,
                                    channels.isEmpty
                                        ? [
                                            'WhatsApp',
                                            'Telegram',
                                            'TikTok',
                                            'Shopee',
                                            'Tokopedia',
                                          ]
                                        : channels,
                                    (val) {
                                      setDialogState(
                                        () => selectedChannel = val,
                                      );
                                    },
                                    itemAsString: (code) => code == 'Semua'
                                        ? 'Semua'
                                        : (channelCodeToName[code] ?? code),
                                    allOption: 'Semua',
                                  ),
                                  buildDropdownRow(
                                    'Chat',
                                    selectedChat,
                                    ['Private', 'Group'],
                                    (val) {
                                      setDialogState(() => selectedChat = val);
                                    },
                                    allOption: 'Semua',
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 16),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        SizedBox(
                                          width: 120,
                                          child: Text(
                                            'Account',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w500,
                                              color: isDark
                                                  ? AppTheme.darkTextPrimary
                                                  : Colors.black,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: InkWell(
                                            onTap: () {
                                              showDialog(
                                                context: context,
                                                builder: (ctx) {
                                                  return StatefulBuilder(
                                                    builder:
                                                        (
                                                          context,
                                                          setMultiSelectState,
                                                        ) {
                                                          return AlertDialog(
                                                            title: const Text(
                                                              'Pilih Akun',
                                                              style: TextStyle(
                                                                fontSize: 16,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                            ),
                                                            content:
                                                                accountList
                                                                    .isEmpty
                                                                ? const Padding(
                                                                    padding:
                                                                        EdgeInsets.all(
                                                                          16,
                                                                        ),
                                                                    child: Text(
                                                                      "No accounts available",
                                                                    ),
                                                                  )
                                                                : SingleChildScrollView(
                                                                    child: Column(
                                                                      mainAxisSize:
                                                                          MainAxisSize
                                                                              .min,
                                                                      children: accountList.map((
                                                                        account,
                                                                      ) {
                                                                        final id =
                                                                            account['Id']?.toString() ??
                                                                            '';
                                                                        final name =
                                                                            account['Name']?.toString() ??
                                                                            account['Nm']?.toString() ??
                                                                            'Unknown';
                                                                        final isChecked =
                                                                            selectedAccountIds.contains(
                                                                              id,
                                                                            );

                                                                        return CheckboxListTile(
                                                                          title: Text(
                                                                            name,
                                                                            style: const TextStyle(
                                                                              fontSize: 14,
                                                                            ),
                                                                          ),
                                                                          value:
                                                                              isChecked,
                                                                          controlAffinity:
                                                                              ListTileControlAffinity.leading,
                                                                          contentPadding:
                                                                              EdgeInsets.zero,
                                                                          visualDensity:
                                                                              VisualDensity.compact,
                                                                          onChanged:
                                                                              (
                                                                                bool?
                                                                                value,
                                                                              ) {
                                                                                setMultiSelectState(() {
                                                                                  if (value ==
                                                                                      true) {
                                                                                    selectedAccountIds.add(
                                                                                      id,
                                                                                    );
                                                                                  } else {
                                                                                    selectedAccountIds.remove(
                                                                                      id,
                                                                                    );
                                                                                  }
                                                                                });
                                                                                setDialogState(
                                                                                  () {},
                                                                                );
                                                                              },
                                                                        );
                                                                      }).toList(),
                                                                    ),
                                                                  ),
                                                            actions: [
                                                              TextButton(
                                                                onPressed: () =>
                                                                    Navigator.pop(
                                                                      ctx,
                                                                    ),
                                                                child:
                                                                    const Text(
                                                                      'Tutup',
                                                                    ),
                                                              ),
                                                            ],
                                                          );
                                                        },
                                                  );
                                                },
                                              );
                                            },
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 12,
                                                  ),
                                              decoration: BoxDecoration(
                                                border: Border.all(
                                                  color: isDark
                                                      ? Colors.grey.shade700
                                                      : Colors.grey.shade300,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                color: isDark
                                                    ? AppTheme.darkSurface
                                                    : Colors.white,
                                              ),
                                              child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      selectedAccountIds.isEmpty
                                                          ? '--select--'
                                                          : '${selectedAccountIds.length} Selected',
                                                      style: TextStyle(
                                                        fontSize: 14,
                                                        color: isDark
                                                            ? AppTheme
                                                                  .darkTextPrimary
                                                            : Colors.black,
                                                      ),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  Icon(
                                                    Icons
                                                        .keyboard_arrow_down_rounded,
                                                    color: isDark
                                                        ? AppTheme
                                                              .darkTextPrimary
                                                        : Colors.grey.shade600,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  buildDropdownRow<ContactItem>(
                                    'Contact',
                                    contacts
                                            .where(
                                              (e) => e.id == selectedContactId,
                                            )
                                            .isEmpty
                                        ? null
                                        : contacts.firstWhere(
                                            (e) => e.id == selectedContactId,
                                          ),
                                    contacts.isEmpty
                                        ? <ContactItem>[]
                                        : contacts,
                                    (val) => setDialogState(
                                      () => selectedContactId =
                                          (val == null || val.id.isEmpty)
                                          ? null
                                          : val.id,
                                    ),
                                    itemAsString: (item) => item.name,
                                    allOption: ContactItem(
                                      id: '',
                                      name: 'Semua',
                                    ),
                                  ),
                                  buildDropdownRow<LinkItem>(
                                    'Link',
                                    links
                                            .where(
                                              (e) => e.id == selectedLinkId,
                                            )
                                            .isEmpty
                                        ? null
                                        : links.firstWhere(
                                            (e) => e.id == selectedLinkId,
                                          ),
                                    links.isEmpty ? <LinkItem>[] : links,
                                    (val) => setDialogState(
                                      () => selectedLinkId =
                                          (val == null || val.id.isEmpty)
                                          ? null
                                          : val.id,
                                    ),
                                    itemAsString: (item) => item.name,
                                    allOption: LinkItem(id: '', name: 'Semua'),
                                  ),
                                  buildDropdownRow<GroupItem>(
                                    'Group',
                                    groups
                                            .where(
                                              (e) => e.id == selectedGroupId,
                                            )
                                            .isEmpty
                                        ? null
                                        : groups.firstWhere(
                                            (e) => e.id == selectedGroupId,
                                          ),
                                    groups.isEmpty ? <GroupItem>[] : groups,
                                    (val) => setDialogState(
                                      () => selectedGroupId =
                                          (val == null || val.id.isEmpty)
                                          ? null
                                          : val.id,
                                    ),
                                    itemAsString: (item) => item.name,
                                    allOption: GroupItem(id: '', name: 'Semua'),
                                  ),
                                  buildDropdownRow<CampaignItem>(
                                    'Campaign',
                                    campaigns
                                            .where(
                                              (e) => e.id == selectedCampaignId,
                                            )
                                            .isEmpty
                                        ? null
                                        : campaigns.firstWhere(
                                            (e) => e.id == selectedCampaignId,
                                          ),
                                    campaigns.isEmpty
                                        ? <CampaignItem>[]
                                        : campaigns,
                                    (val) => setDialogState(
                                      () => selectedCampaignId =
                                          (val == null || val.id.isEmpty)
                                          ? null
                                          : val.id,
                                    ),
                                    itemAsString: (item) => item.name,
                                    allOption: CampaignItem(
                                      id: '',
                                      name: 'Semua',
                                    ),
                                  ),
                                  buildDropdownRow<FunnelItem>(
                                    'Funnel',
                                    funnels
                                            .where(
                                              (e) => e.id == selectedFunnelId,
                                            )
                                            .isEmpty
                                        ? null
                                        : funnels.firstWhere(
                                            (e) => e.id == selectedFunnelId,
                                          ),
                                    funnels.isEmpty ? <FunnelItem>[] : funnels,
                                    (val) => setDialogState(
                                      () => selectedFunnelId =
                                          (val == null || val.id.isEmpty)
                                          ? null
                                          : val.id,
                                    ),
                                    itemAsString: (item) => item.name,
                                    allOption: FunnelItem(
                                      id: '',
                                      name: 'Semua',
                                    ),
                                  ),
                                  buildDropdownRow<DealItem>(
                                    'Deal',
                                    deals
                                            .where(
                                              (e) => e.id == selectedDealId,
                                            )
                                            .isEmpty
                                        ? null
                                        : deals.firstWhere(
                                            (e) => e.id == selectedDealId,
                                          ),
                                    deals.isEmpty ? <DealItem>[] : deals,
                                    (val) => setDialogState(
                                      () => selectedDealId =
                                          (val == null || val.id.isEmpty)
                                          ? null
                                          : val.id,
                                    ),
                                    itemAsString: (item) => item.name,
                                    allOption: DealItem(id: '', name: 'Semua'),
                                  ),
                                  buildDropdownRow<TagItem>(
                                    'Tags',
                                    tags
                                            .where(
                                              (e) => e.id == selectedTagsId,
                                            )
                                            .isEmpty
                                        ? null
                                        : tags.firstWhere(
                                            (e) => e.id == selectedTagsId,
                                          ),
                                    tags.isEmpty ? <TagItem>[] : tags,
                                    (val) => setDialogState(
                                      () => selectedTagsId =
                                          (val == null || val.id.isEmpty)
                                          ? null
                                          : val.id,
                                    ),
                                    itemAsString: (item) => item.name,
                                    allOption: TagItem(id: '', name: 'Semua'),
                                  ),
                                  buildDropdownRow<HumanAgentItem>(
                                    'Human Agents',
                                    agents
                                            .where(
                                              (e) =>
                                                  e.id == selectedHumanAgentId,
                                            )
                                            .isEmpty
                                        ? null
                                        : agents.firstWhere(
                                            (e) => e.id == selectedHumanAgentId,
                                          ),
                                    agents.isEmpty
                                        ? <HumanAgentItem>[]
                                        : agents,
                                    (val) => setDialogState(
                                      () => selectedHumanAgentId =
                                          (val == null || val.id.isEmpty)
                                          ? null
                                          : val.id,
                                    ),
                                    itemAsString: (item) => item.name,
                                    allOption: HumanAgentItem(
                                      id: '',
                                      name: 'Semua',
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _confirmToggleBlock(ChatModel chat, ChatProvider chatProvider) {
    final isCurrentlyBlocked = chatProvider.resolveIsBlocked(
      chat.id,
      chat.isBlocked,
    );
    final actionName = isCurrentlyBlocked ? 'Buka Blokir' : 'Blokir';
    final actionDesc = isCurrentlyBlocked
        ? 'Apakah Anda yakin ingin membuka blokir ${chat.sender}?'
        : 'Apakah Anda yakin ingin memblokir ${chat.sender}?';

    showDialog(
      context: this.context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          '$actionName Kontak',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: Text(actionDesc, style: const TextStyle(fontSize: 15)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isCurrentlyBlocked ? Colors.green : Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final nextBlocked = !isCurrentlyBlocked;
              final ok = await chatProvider.toggleBlockContact(
                chat.id,
                chat.contactId,
                nextBlocked,
              );
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? (nextBlocked
                                ? '${chat.sender} berhasil diblokir'
                                : 'Blokir ${chat.sender} dibuka')
                          : 'Gagal mengubah status blokir kontak',
                    ),
                  ),
                );
              }
            },
            child: Text(actionName),
          ),
        ],
      ),
    );
  }

  // FITUR: Bottom Sheet Opsi Chat (Pin, Archive, Assign, Mute Bot, Blokir, Mode Seleksi)
  // FUNGSI: Menampilkan menu pop-up di bawah layar ketika sebuah chat ditekan lama atau dipilih opsinya.
  void _showChatOptions(
    BuildContext context,
    ChatModel chat,
    ChatProvider chatProvider,
  ) {
    final isBlocked = chatProvider.resolveIsBlocked(chat.id, chat.isBlocked);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                leading: const Icon(
                  Icons.checklist_rtl,
                  color: Colors.blue,
                ),
                title: const Text('Pilih Percakapan (Mode Seleksi)'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  setState(() => _selectedChats.add(chat.id));
                },
              ),
              ListTile(
                leading: Icon(
                  chat.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
                  color: Colors.blue,
                ),
                title: Text(
                  chat.isPinned ? 'Lepas Pin Chat' : 'Sematkan Chat (Pin)',
                ),
                onTap: () {
                  final isPinned = chat.isPinned;
                  final sender = chat.sender;
                  final chatId = chat.id;
                  Navigator.pop(sheetCtx);
                  chatProvider.togglePin(chatId);
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isPinned
                            ? 'Pin $sender dilepas'
                            : '$sender pinned to top',
                      ),
                      duration: const Duration(seconds: 1),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.person_add_alt,
                  color: Colors.blue,
                ),
                title: const Text('Add Human Agent'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  showDialog(
                    context: this.context,
                    builder: (_) => AddAgentDialog(
                      chatId: chat.id,
                      contactId: chat.contactId,
                      chId: chat.chId,
                      currentAgentName: chat.agentName,
                    ),
                  );
                },
              ),
              ListTile(
                leading: Icon(
                  chat.muteAiAgent
                      ? Icons.smart_toy
                      : Icons.smart_toy_outlined,
                  color: Colors.teal,
                ),
                title: Text(chat.muteAiAgent ? 'Unmute Bot' : 'Mute Bot'),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  final nextMuted = !chat.muteAiAgent;
                  final ok = await chatProvider.toggleMuteAi(
                    chat.id,
                    nextMuted,
                  );
                  if (mounted) {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      SnackBar(
                        content: Text(
                          ok
                              ? (nextMuted
                                    ? 'Bot di-mute untuk ${chat.sender}'
                                    : 'Bot diaktifkan untuk ${chat.sender}')
                              : 'Gagal mengubah status Mute Bot',
                        ),
                      ),
                    );
                  }
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.block,
                  color: isBlocked ? Colors.green : Colors.red,
                ),
                title: Text(
                  isBlocked ? 'Buka Blokir Kontak' : 'Blokir Kontak',
                  style: TextStyle(
                    color: isBlocked ? Colors.green : Colors.red,
                  ),
                ),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _confirmToggleBlock(chat, chatProvider);
                },
              ),
          // [ACTION: ARCHIVE_SINGLE] - Di gunakan agar user ketika memencet log press akan muncul opo up dari
          // bawah layar lalu memilih opsi archive (arsipkan chat)
          ListTile(
            leading: const Icon(Icons.archive_outlined, color: Colors.blue),
            title: const Text('Arsipkan Chat'),
            onTap: () {
              Navigator.pop(context); // close bottom sheet first
              showDialog(
                context: this.context,
                builder: (ctx) => AlertDialog(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  title: const Text(
                    'Archive Conversation',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  content: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: const Text(
                      'Are you sure you want to archive this conversation?',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15),
                    ),
                  ),
                  actionsAlignment: MainAxisAlignment.center,
                  actions: [
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.grey.shade600,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 10,
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 10,
                        ),
                      ),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        // [ACTION: ARCHIVE_EXECUTE_SINGLE] - Ketika pengguna memencet konformasi maka sistem akan mengeksekusi kode chatProvider.toggleArchive
                        await chatProvider.toggleArchive(chat.id);
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '${chat.sender} archived successfully',
                              ),
                              backgroundColor: Colors.blue.shade700,
                            ),
                          );
                        }
                      },
                      child: const Text(
                        'Confirm',
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          // ── Assign / Resolve Actions ──
          if (chat.status != 'Assigned')
            ListTile(
              leading: const Icon(Icons.person_add_alt_1, color: Colors.orange),
              title: const Text('Assign ke Saya'),
              onTap: () async {
                Navigator.pop(context);
                ScaffoldMessenger.of(this.context).showSnackBar(
                  const SnackBar(content: Text('Mengassign chat...')),
                );
                final success = await chatProvider.assignChat(chat.id);
                if (mounted) {
                  ScaffoldMessenger.of(this.context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        success
                            ? '${chat.sender} berhasil di-assign!'
                            : 'Failed to assign chat',
                      ),
                    ),
                  );
                }
              },
            ),
          if (chat.status != 'Resolved')
            ListTile(
              leading: const Icon(
                Icons.check_circle_outline,
                color: Colors.green,
              ),
              title: const Text('Selesaikan (Resolve)'),
              onTap: () async {
                Navigator.pop(context);
                ScaffoldMessenger.of(this.context).showSnackBar(
                  const SnackBar(content: Text('Menyelesaikan chat...')),
                );

                // Nama agen yang sedang login untuk dicatat sebagai resolver.
                final authProvider = Provider.of<AuthProvider>(
                  this.context,
                  listen: false,
                );
                final currentUser = authProvider.currentUser ?? '';
                final currentAgentName = currentUser.isNotEmpty
                    ? currentUser
                    : 'Agent';

                // Optimistic update langsung agar badge status seketika berubah.
                chatProvider.updateChatStatus(
                  chat.id,
                  'Resolved',
                  agentName: currentAgentName,
                );

                String resolveId = chat.id;
                if (resolveId.isEmpty ||
                    resolveId == '0' ||
                    resolveId == 'null' ||
                    int.tryParse(resolveId.replaceAll(RegExp(r'[^0-9]'), '')) ==
                        null) {
                  if (int.tryParse(
                            chat.contactId.replaceAll(RegExp(r'[^0-9]'), ''),
                          ) !=
                          null &&
                      chat.contactId != '0') {
                    resolveId = chat.contactId;
                  } else if (int.tryParse(
                            chat.link.replaceAll(RegExp(r'[^0-9]'), ''),
                          ) !=
                          null &&
                      chat.link != '0') {
                    resolveId = chat.link;
                  }
                }
                if (resolveId != chat.id) {
                  chatProvider.updateChatStatus(
                    resolveId,
                    'Resolved',
                    agentName: currentAgentName,
                  );
                }
                final success = await chatProvider.resolveChat(
                  resolveId,
                  accountId: chat.accountId,
                  agentName: currentAgentName,
                );
                if (mounted) {
                  ScaffoldMessenger.of(this.context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        success
                            ? '${chat.sender} berhasil diselesaikan!'
                            : 'Failed to resolve chat',
                      ),
                    ),
                  );
                }
              },
            ),
          const SizedBox(height: 16),
        ],
        ),
        ),
      ),
    );
  }
}

// ── Swipeable Chat Tile Widget ──
// FITUR: Wrapper Widget Chat Tile
// FUNGSI: Membungkus chat tile individu. (Logika swipe sudah dinonaktifkan atas permintaan bisnis, namun widget tetap dipertahankan untuk kompatibilitas struktur).
class _SwipeableChatTile extends StatefulWidget {
  final ChatModel chat;
  final ChatProvider chatProvider;
  final bool isDark;
  final Widget child;

  const _SwipeableChatTile({
    super.key,
    required this.chat,
    required this.chatProvider,
    required this.isDark,
    required this.child,
  });

  @override
  State<_SwipeableChatTile> createState() => _SwipeableChatTileState();
}

class _SwipeableChatTileState extends State<_SwipeableChatTile> {
  @override
  Widget build(BuildContext context) {
    // Swipe-to-action has been removed per request. Returning child directly.
    return widget.child;
  }
}

// FITUR: Animasi Shimmer Loading
// FUNGSI: Menampilkan 3 kerangka (skeleton) berbentuk chat tile dengan efek mengkilap (shimmer) saat memuat daftar obrolan berikutnya via pagination (infinite scroll).
class _ShimmerLoadingWidget extends StatefulWidget {
  final bool isDark;
  const _ShimmerLoadingWidget({required this.isDark});

  @override
  State<_ShimmerLoadingWidget> createState() => _ShimmerLoadingWidgetState();
}

class _ShimmerLoadingWidgetState extends State<_ShimmerLoadingWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _shimmerController;
  late Animation<double> _shimmerAnimation;

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();
    _shimmerAnimation = Tween<double>(begin: -2, end: 2).animate(
      CurvedAnimation(parent: _shimmerController, curve: Curves.easeInOutSine),
    );
  }

  @override
  void dispose() {
    _shimmerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _shimmerAnimation,
      builder: (context, _) {
        return _buildSkeletonItem();
      },
    );
  }

  Widget _buildSkeletonItem() {
    final isDark = widget.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? Colors.white.withOpacity(0.1)
                : Colors.grey.shade300,
            width: 0.5,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // CircleAvatar placeholder (radius 20 → diameter 40)
          _shimmerCircle(40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Row 1: Name + timestamp
                Row(
                  children: [
                    // Name placeholder (width 120, height 14)
                    _shimmerBox(120, 14),
                    const Spacer(),
                    // Timestamp placeholder (width 50, height 10)
                    _shimmerBox(50, 10),
                  ],
                ),
                const SizedBox(height: 8),
                // Row 2: Message preview placeholder (width 200, height 12)
                _shimmerBox(200, 12),
                const SizedBox(height: 8),
                // Row 3: Agent name + badge
                Row(
                  children: [
                    _shimmerBox(80, 10),
                    const Spacer(),
                    // Badge placeholder (width 20, height 20, circle)
                    _shimmerCircle(20),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _shimmerCircle(double size) {
    final isDark = widget.isDark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment(_shimmerAnimation.value - 1, 0),
          end: Alignment(_shimmerAnimation.value + 1, 0),
          colors: isDark
              ? [
                  Colors.grey.shade800,
                  Colors.grey.shade700,
                  Colors.grey.shade800,
                ]
              : [
                  Colors.grey.shade300,
                  Colors.grey.shade100,
                  Colors.grey.shade300,
                ],
        ),
      ),
    );
  }

  Widget _shimmerBox(double width, double height, {double borderRadius = 4}) {
    final isDark = widget.isDark;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment(_shimmerAnimation.value - 1, 0),
          end: Alignment(_shimmerAnimation.value + 1, 0),
          colors: isDark
              ? [
                  Colors.grey.shade800,
                  Colors.grey.shade700,
                  Colors.grey.shade800,
                ]
              : [
                  Colors.grey.shade300,
                  Colors.grey.shade100,
                  Colors.grey.shade300,
                ],
        ),
      ),
    );
  }
}
