import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/model/message.dart';
import '../../core/providers/chat_provider.dart';
import '../../core/services/share_service.dart';
import '../screens/chat/chat_detail_page.dart';
import '../screens/chat/contact_info_page.dart';
import '../screens/media/image_viewer_screen.dart';
import 'authenticated_avatar.dart';

// =====================================================================
// FITUR: Dialog Penampil Foto Profil Gaya WhatsApp
// FILE: lib/presentation/widgets/profile_photo_dialog.dart
// FUNGSI: Menampilkan popup foto profil berukuran besar ketika avatar ditekan,
//         lengkap dengan nama di bagian atas, tombol chat & info di bagian bawah,
//         dan dapat ditekan fotonya untuk membuka tampilan layar penuh (fullscreen).
// =====================================================================

class ProfilePhotoDialog extends StatelessWidget {
  final ChatModel chat;
  final String contactName;
  final String? avatarUrl;
  final VoidCallback? onChatTap;
  final VoidCallback? onInfoTap;

  const ProfilePhotoDialog({
    super.key,
    required this.chat,
    required this.contactName,
    this.avatarUrl,
    this.onChatTap,
    this.onInfoTap,
  });

  /// Menampilkan dialog popup foto profil ala WhatsApp
  static Future<void> show(
    BuildContext context, {
    required ChatModel chat,
    String? contactName,
    String? avatarUrl,
    VoidCallback? onChatTap,
    VoidCallback? onInfoTap,
  }) {
    final effectiveName = contactName ?? chat.sender;
    final effectiveAvatar = avatarUrl ?? chat.avatarUrl;

    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withOpacity(0.6),
      builder: (dialogCtx) => ProfilePhotoDialog(
        chat: chat,
        contactName: effectiveName,
        avatarUrl: effectiveAvatar,
        onChatTap: onChatTap,
        onInfoTap: onInfoTap,
      ),
    );
  }

  void _openFullScreenViewer(
    BuildContext context, {
    required String? liveAvatar,
    required String liveName,
  }) {
    Navigator.of(context).pop();
    final formatted = AuthenticatedAvatar.formatAvatarUrl(liveAvatar);
    if (formatted.isNotEmpty) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ImageViewerScreen(
            imageUrl: formatted,
            title: liveName,
            isProfilePhoto: true,
            chat: chat,
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidak ada foto profil'),
          duration: Duration(seconds: 1),
        ),
      );
    }
  }

  void _handleDownload(
    BuildContext context, {
    required String? liveAvatar,
    required String liveName,
  }) {
    final formatted = AuthenticatedAvatar.formatAvatarUrl(liveAvatar);
    if (formatted.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidak ada foto profil untuk diunduh'),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }

    final safeName = liveName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
    ShareService.downloadMedia(
      context: context,
      mediaSource: formatted,
      isImage: true,
      customFileName: 'Profile_${safeName}_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
  }

  void _handleShare(
    BuildContext context, {
    required String? liveAvatar,
    required String liveName,
  }) {
    final formatted = AuthenticatedAvatar.formatAvatarUrl(liveAvatar);
    if (formatted.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidak ada foto profil untuk dibagikan'),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }

    ShareService.shareImage(
      context: context,
      imageSource: formatted,
      caption: liveName,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final screenWidth = MediaQuery.of(context).size.width;

    // Ukuran dialog persegi seperti WhatsApp (proporsional terhadap lebar layar)
    final dialogSize = (screenWidth * 0.72).clamp(240.0, 320.0);

    // Warna ikon WhatsApp
    final iconColor = isDark ? const Color(0xFF00A884) : const Color(0xFF008069);
    final bottomBarColor = isDark ? const Color(0xFF1F2C34) : Colors.white;

    return Consumer<ChatProvider>(
      builder: (context, cp, _) {
        final liveAvatar = cp.getSavedAvatarUrl(chat) ?? avatarUrl ?? chat.avatarUrl;
        final liveName = cp.getSavedContactName(chat) ?? contactName;

        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
            child: Center(
              child: GestureDetector(
                onTap: () {},
                child: Container(
                  width: dialogSize,
              decoration: BoxDecoration(
                color: bottomBarColor,
                borderRadius: BorderRadius.circular(4),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // ── Bagian Foto Profil + Overlay Nama Kontak ──
                  GestureDetector(
                    onTap: () => _openFullScreenViewer(
                      context,
                      liveAvatar: liveAvatar,
                      liveName: liveName,
                    ),
                    child: SizedBox(
                      width: dialogSize,
                      height: dialogSize,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Foto Profil Kotak
                          AuthenticatedAvatar(
                            imageUrl: liveAvatar,
                            size: dialogSize,
                            isGroup: chat.isGroupChat,
                            shape: BoxShape.rectangle,
                          ),

                          // Overlay Banner Nama Kontak di Atas Foto (Gradien hitam transparan seperti WhatsApp)
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withOpacity(0.7),
                                    Colors.black.withOpacity(0.0),
                                  ],
                                ),
                              ),
                              child: Text(
                                liveName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w600,
                                  shadows: [
                                    Shadow(
                                      color: Colors.black54,
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ── Baris Aksi Bawah (Chat, Unduh, Bagikan, & Info Kontak) ──
                  Container(
                    height: 48,
                    color: bottomBarColor,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        // Tombol Buka Chat
                        IconButton(
                          icon: Icon(Icons.chat, color: iconColor, size: 22),
                          tooltip: 'Pesan',
                          onPressed: () {
                            Navigator.of(context).pop();
                            if (onChatTap != null) {
                              onChatTap!();
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ChatDetailPage(chat: chat),
                                ),
                              );
                            }
                          },
                        ),

                        // Tombol Unduh Foto Profil
                        IconButton(
                          icon: Icon(Icons.file_download_outlined, color: iconColor, size: 23),
                          tooltip: 'Unduh Foto',
                          onPressed: () => _handleDownload(
                            context,
                            liveAvatar: liveAvatar,
                            liveName: liveName,
                          ),
                        ),

                        // Tombol Bagikan Foto Profil
                        IconButton(
                          icon: Icon(Icons.share, color: iconColor, size: 21),
                          tooltip: 'Bagikan Foto',
                          onPressed: () => _handleShare(
                            context,
                            liveAvatar: liveAvatar,
                            liveName: liveName,
                          ),
                        ),

                        // Tombol Buka Info Kontak
                        IconButton(
                          icon: Icon(Icons.info_outline, color: iconColor, size: 23),
                          tooltip: 'Info Kontak',
                          onPressed: () {
                            Navigator.of(context).pop();
                            if (onInfoTap != null) {
                              onInfoTap!();
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ContactInfoPage(chat: chat),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
      },
    );
  }
}
