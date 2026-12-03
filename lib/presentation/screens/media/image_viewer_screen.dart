import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../core/providers/chat_provider.dart';
import '../../../core/services/chat_service.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/share_service.dart';
import '../../../core/model/message_request.dart';
import '../../../core/model/message.dart';
import '../../widgets/authenticated_avatar.dart';

// =====================================================================
// FITUR: Penampil Gambar Tunggal (Image Viewer)
// FILE: lib/presentation/screens/media/image_viewer_screen.dart
// FUNGSI: Menampilkan satu gambar secara layar penuh (fullscreen) dengan dukungan zoom,
//         caption, dan tombol Share langsung di AppBar (Android Share Sheet & Teruskan di Nobox).
// =====================================================================
class ImageViewerScreen extends StatelessWidget {
  final String? imageUrl;
  final String? caption;
  final String? title;
  final bool isProfilePhoto;
  final ChatModel? chat;

  const ImageViewerScreen({
    Key? key,
    required this.imageUrl,
    this.caption,
    this.title,
    this.isProfilePhoto = false,
    this.chat,
  }) : super(key: key);

  void _handleDownload(BuildContext context, {String? activeUrl, String? activeTitle}) {
    final targetUrl = activeUrl ?? imageUrl;
    if (targetUrl == null || targetUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto tidak tersedia untuk diunduh')),
      );
      return;
    }

    final titleToUse = activeTitle ?? title;
    final safeTitle = (titleToUse != null && titleToUse.trim().isNotEmpty)
        ? titleToUse.trim().replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')
        : 'Photo';
    final customName = isProfilePhoto
        ? 'Profile_${safeTitle}_${DateTime.now().millisecondsSinceEpoch}.jpg'
        : null;

    ShareService.downloadMedia(
      context: context,
      mediaSource: targetUrl,
      isImage: true,
      customFileName: customName,
    );
  }

  void _handleShare(BuildContext context) {
    if (imageUrl == null || imageUrl!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto tidak tersedia untuk dibagikan')),
      );
      return;
    }

    _showInternalForwardDialog(context);
  }

  Future<void> _showInternalForwardDialog(BuildContext context) async {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final allChats = chatProvider.chats;

    if (allChats.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidak ada obrolan aktif untuk diteruskan'),
        ),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) {
        String searchQuery = '';
        return StatefulBuilder(
          builder: (dialogCtx, dialogSetState) {
            final query = searchQuery.trim().toLowerCase();
            final filteredChats = query.isEmpty
                ? allChats
                : allChats.where((c) {
                    final name =
                        (chatProvider.getSavedContactName(c) ?? c.sender)
                            .toLowerCase();
                    final last = c.lastMessage.toLowerCase();
                    return name.contains(query) || last.contains(query);
                  }).toList();

            return Dialog(
              backgroundColor: const Color(0xFF1E293B),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 24,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.75,
                  maxWidth: 420,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 14, 10),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF3B82F6).withOpacity(0.15),
                              shape: BoxShape.circle,
                            ),
                            child: Transform.flip(
                              flipX: true,
                              child: const Icon(
                                Icons.reply,
                                color: Color(0xFF60A5FA),
                                size: 18,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'Teruskan ke...',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.close,
                              color: Colors.white60,
                              size: 20,
                            ),
                            onPressed: () => Navigator.pop(ctx),
                            tooltip: 'Tutup',
                          ),
                        ],
                      ),
                    ),

                    // Search input
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.08),
                          ),
                        ),
                        child: TextField(
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            icon: const Icon(
                              Icons.search,
                              color: Colors.white38,
                              size: 20,
                            ),
                            hintText: 'Cari kontak atau grup...',
                            hintStyle: const TextStyle(
                              color: Colors.white38,
                              fontSize: 13,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 10,
                            ),
                            suffixIcon: searchQuery.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(
                                      Icons.clear,
                                      color: Colors.white38,
                                      size: 16,
                                    ),
                                    onPressed: () {
                                      dialogSetState(() => searchQuery = '');
                                    },
                                  )
                                : null,
                          ),
                          onChanged: (val) {
                            dialogSetState(() => searchQuery = val);
                          },
                        ),
                      ),
                    ),

                    const SizedBox(height: 6),

                    // Contact List
                    Flexible(
                      child: filteredChats.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 36,
                                horizontal: 20,
                              ),
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.search_off_rounded,
                                      size: 40,
                                      color: Colors.white30,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      query.isEmpty
                                          ? 'Tidak ada obrolan aktif'
                                          : 'Kontak tidak ditemukan',
                                      style: const TextStyle(
                                        color: Colors.white60,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              itemCount: filteredChats.length,
                              itemBuilder: (builderCtx, index) {
                                final target = filteredChats[index];
                                final displayName =
                                    chatProvider.getSavedContactName(target) ??
                                    target.sender;
                                final isGroupChat = target.isGroup ||
                                    (target.groupId.isNotEmpty &&
                                        target.groupId != '0');

                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Material(
                                    color: Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      hoverColor:
                                          Colors.white.withOpacity(0.05),
                                      splashColor:
                                          const Color(0xFF3B82F6).withOpacity(0.2),
                                      onTap: () async {
                                        Navigator.pop(ctx);
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Meneruskan foto ke $displayName...',
                                            ),
                                          ),
                                        );

                                        try {
                                          final chatService = ChatService();
                                          final resolvedAccountId =
                                              target.accountId.isNotEmpty
                                                  ? target.accountId
                                                  : '0';
                                          final isGrp = isGroupChat;

                                          String filename = imageUrl!
                                              .split('?')
                                              .first
                                              .split('/')
                                              .last;
                                          if (filename.isEmpty) {
                                            filename =
                                                'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
                                          }

                                          bool sendSuccess = false;
                                          String? errorMessage;

                                          final localPath = await ShareService.getLocalFilePath(imageUrl!);
                                          if (localPath != null && await File(localPath).exists()) {
                                            final response = await chatService.sendImageMessage(
                                              target.id.isNotEmpty && target.id != '0' ? target.id : target.contactId,
                                              localPath,
                                              accountId: resolvedAccountId,
                                              channelId: target.chId.isNotEmpty ? target.chId : '1',
                                              contactId: isGrp
                                                  ? null
                                                  : (target.contactId.isNotEmpty ? target.contactId : target.link),
                                              link: target.link,
                                              groupId: isGrp ? target.groupId : null,
                                              customFileName: filename,
                                            );
                                            if (!response.isError) {
                                              sendSuccess = true;
                                            } else {
                                              errorMessage = response.error;
                                            }
                                          }

                                          if (!sendSuccess) {
                                            String serverFilename = imageUrl!;
                                            if (!serverFilename.startsWith('temporary/') &&
                                                !serverFilename.startsWith('http') &&
                                                !serverFilename.startsWith('upload/')) {
                                              serverFilename = 'temporary/$serverFilename';
                                            }
                                            final fileJsonObj = <String, dynamic>{
                                              "OriginalName": filename,
                                              "Filename": serverFilename,
                                              "MimeType": "image/jpeg",
                                              "mimetype": "image/jpeg",
                                              "IsImage": true,
                                            };
                                            final attachmentStr = jsonEncode([fileJsonObj]);

                                            final signalRError = await chatProvider.sendMessageViaSignalR(
                                              chat: target,
                                              type: "3",
                                              msg: (caption != null &&
                                                      caption!.isNotEmpty &&
                                                      caption != '📷 Photo')
                                                  ? caption!
                                                  : '',
                                              fileJson: attachmentStr,
                                            );

                                            if (signalRError == null) {
                                              sendSuccess = true;
                                            } else {
                                              try {
                                                final restResp = await chatService.sendMessage(
                                                  MessageRequest(
                                                    receiver: target.id.isNotEmpty && target.id != '0'
                                                        ? target.id
                                                        : target.contactId,
                                                    content: (caption != null &&
                                                            caption!.isNotEmpty &&
                                                            caption != '📷 Photo')
                                                        ? caption!
                                                        : '',
                                                    accountId: resolvedAccountId,
                                                    contactId: isGrp
                                                        ? null
                                                        : (target.contactId.isNotEmpty
                                                            ? target.contactId
                                                            : target.link),
                                                    extId: isGrp
                                                        ? null
                                                        : (target.extId.isNotEmpty
                                                            ? target.extId
                                                            : target.ctRealId),
                                                    channelId: target.chId,
                                                    groupId: isGrp ? target.groupId : null,
                                                    bodyType: 3, // Image
                                                    attachment: attachmentStr,
                                                  ),
                                                );
                                                if (!restResp.isError) {
                                                  sendSuccess = true;
                                                } else {
                                                  errorMessage = restResp.error ?? signalRError;
                                                }
                                              } catch (_) {
                                                errorMessage = signalRError;
                                              }
                                            }
                                          }

                                          if (sendSuccess) {
                                            chatProvider.updateLocalLastMessage(
                                              target.id,
                                              '📷 Photo',
                                              lastMessageType: '3',
                                              isFromMe: true,
                                              updateTimeAndPosition: true,
                                            );
                                            chatProvider.recordRecentSentMessage(target.id, '📷 Photo');
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    'Foto berhasil diteruskan ke $displayName',
                                                  ),
                                                ),
                                              );
                                            }
                                          } else {
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    'Gagal meneruskan: ${errorMessage ?? "Terjadi kesalahan"}',
                                                  ),
                                                  backgroundColor: Colors.redAccent,
                                                ),
                                              );
                                            }
                                          }
                                        } catch (e) {
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  'Gagal meneruskan: $e',
                                                ),
                                                backgroundColor:
                                                    Colors.redAccent,
                                              ),
                                            );
                                          }
                                        }
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 8,
                                        ),
                                        child: Row(
                                          children: [
                                            AuthenticatedAvatar(
                                              imageUrl: chatProvider
                                                      .getSavedAvatarUrl(target) ??
                                                  target.avatarUrl,
                                              size: 46,
                                              isGroup: isGroupChat,
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          displayName,
                                                          style: const TextStyle(
                                                            color: Colors.white,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            fontSize: 15,
                                                          ),
                                                          maxLines: 1,
                                                          overflow:
                                                              TextOverflow.ellipsis,
                                                        ),
                                                      ),
                                                      if (isGroupChat)
                                                        Container(
                                                          margin:
                                                              const EdgeInsets.only(
                                                                left: 6,
                                                              ),
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 6,
                                                                vertical: 2,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: const Color(
                                                              0xFF0284C7,
                                                            ).withOpacity(0.2),
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  6,
                                                                ),
                                                          ),
                                                          child: const Text(
                                                            'Grup',
                                                            style: TextStyle(
                                                              color: Color(
                                                                0xFF38BDF8,
                                                              ),
                                                              fontSize: 10,
                                                              fontWeight:
                                                                  FontWeight.w600,
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding: const EdgeInsets.all(6),
                                              decoration: BoxDecoration(
                                                color: const Color(
                                                  0xFF3B82F6,
                                                ).withOpacity(0.12),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Transform.flip(
                                                flipX: true,
                                                child: const Icon(
                                                  Icons.reply,
                                                  color: Color(0xFF60A5FA),
                                                  size: 16,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),

                    // Footer actions
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white70,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text(
                              'Batal',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildImageBody(String? activeUrl) {
    final fallbackIcon = Icon(
      isProfilePhoto
          ? (chat?.isGroupChat == true
              ? Icons.groups_rounded
              : Icons.person_rounded)
          : Icons.broken_image,
      color: Colors.white54,
      size: 100,
    );

    if (activeUrl == null || activeUrl.trim().isEmpty) {
      return fallbackIcon;
    }

    final formatted = AuthenticatedAvatar.formatAvatarUrl(activeUrl);
    if (formatted.isEmpty) {
      return fallbackIcon;
    }

    if (AuthenticatedAvatar.isLocalFilePath(formatted)) {
      final localPath = formatted.startsWith('file://')
          ? formatted.replaceFirst('file://', '')
          : formatted;
      final file = File(localPath);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => fallbackIcon,
        );
      }
      // Jika file lokal sementara sudah terhapus, coba fallback ke URL server dari chat jika ada
      final serverFallback = chat?.avatarUrl;
      if (serverFallback != null &&
          serverFallback.isNotEmpty &&
          !AuthenticatedAvatar.isLocalFilePath(serverFallback)) {
        return _buildImageBody(serverFallback);
      }
      return fallbackIcon;
    }

    if (formatted.startsWith('http')) {
      final token = (ApiClient().token ?? '').trim();
      final cacheManager = AuthenticatedCacheManager.forToken(token);
      final authHeaders = <String, String>{
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

      Widget buildNetworkFallback(String url) {
        return Image.network(
          url,
          headers: url.toLowerCase().contains('nobox.ai') ? authHeaders : null,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => fallbackIcon,
        );
      }

      Widget buildTempFallback(String url) {
        if (url.contains('/upload/temporary/')) {
          final permanentUrl = url.replaceAll('/upload/temporary/', '/upload/');
          return CachedNetworkImage(
            imageUrl: permanentUrl,
            cacheKey: permanentUrl,
            cacheManager: cacheManager,
            fit: BoxFit.contain,
            placeholder: (_, __) => const Center(
              child: CircularProgressIndicator(
                color: Colors.white,
                strokeWidth: 2,
              ),
            ),
            errorWidget: (_, __, ___) => buildNetworkFallback(permanentUrl),
          );
        }
        return buildNetworkFallback(url);
      }

      return CachedNetworkImage(
        imageUrl: formatted,
        cacheKey: formatted,
        cacheManager: cacheManager,
        fit: BoxFit.contain,
        useOldImageOnUrlChange: true,
        placeholder: (context, url) => const Center(
          child: CircularProgressIndicator(
            color: Colors.white,
            strokeWidth: 2,
          ),
        ),
        errorWidget: (context, url, error) {
          if (formatted.contains('?')) {
            final cleanUrl = formatted.split('?').first;
            if (cleanUrl.isNotEmpty && cleanUrl != formatted) {
              return CachedNetworkImage(
                imageUrl: cleanUrl,
                cacheKey: cleanUrl,
                cacheManager: cacheManager,
                fit: BoxFit.contain,
                placeholder: (_, __) => const Center(
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                ),
                errorWidget: (_, __, ___) => buildTempFallback(cleanUrl),
              );
            }
          }
          return buildTempFallback(formatted);
        },
      );
    }

    return Image.file(
      File(formatted),
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => fallbackIcon,
    );
  }

  Widget _buildScaffold(
    BuildContext context, {
    required String? activeUrl,
    required String effectiveTitle,
  }) {
    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: Text(
            effectiveTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              FocusManager.instance.primaryFocus?.unfocus();
              Navigator.of(context).pop();
            },
          ),
          actions: [
            IconButton(
              icon: const Icon(
                Icons.file_download_outlined,
                color: Colors.white,
              ),
              tooltip: 'Simpan ke Galeri',
              onPressed: () => _handleDownload(
                context,
                activeUrl: activeUrl,
                activeTitle: effectiveTitle,
              ),
            ),
            IconButton(
              icon: const Icon(
                Icons.share,
                color: Colors.white,
              ),
              tooltip: 'Bagikan ke Aplikasi Lain',
              onPressed: () {
                if (activeUrl == null || activeUrl.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Foto tidak tersedia untuk dibagikan'),
                    ),
                  );
                  return;
                }
                ShareService.shareImage(
                  context: context,
                  imageSource: activeUrl,
                  caption: effectiveTitle,
                );
              },
            ),
            IconButton(
              icon: Transform.flip(
                flipX: true,
                child: const Icon(Icons.reply, color: Colors.white),
              ),
              tooltip: 'Teruskan di Nobox',
              onPressed: () => _handleShare(context),
            ),
          ],
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Expanded(
                child: InteractiveViewer(
                  child: _buildImageBody(activeUrl),
                ),
              ),
              if (!isProfilePhoto && caption != null && caption!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  color: Colors.black54,
                  width: double.infinity,
                  child: Text(
                    caption!,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isProfilePhoto && chat != null) {
      return Consumer<ChatProvider>(
        builder: (context, cp, _) {
          final liveUrl =
              cp.getSavedAvatarUrl(chat!) ?? chat!.avatarUrl ?? imageUrl;
          final savedName = cp.getSavedContactName(chat!);
          final String effectiveTitle;
          if (savedName != null && savedName.trim().isNotEmpty) {
            effectiveTitle = savedName.trim();
          } else if (title != null && title!.trim().isNotEmpty) {
            effectiveTitle = title!.trim();
          } else {
            effectiveTitle = 'Foto Profil';
          }
          return _buildScaffold(
            context,
            activeUrl: liveUrl,
            effectiveTitle: effectiveTitle,
          );
        },
      );
    }

    final String effectiveTitle;
    if (title != null && title!.trim().isNotEmpty) {
      effectiveTitle = title!.trim();
    } else if (isProfilePhoto) {
      effectiveTitle = (caption != null && caption!.trim().isNotEmpty)
          ? caption!.trim()
          : 'Foto Profil';
    } else {
      effectiveTitle = 'Image Viewer';
    }

    return _buildScaffold(
      context,
      activeUrl: imageUrl,
      effectiveTitle: effectiveTitle,
    );
  }
}
