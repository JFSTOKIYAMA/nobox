import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

import '../../../core/services/api_client.dart';
import '../../../core/services/share_service.dart';
import '../../widgets/authenticated_avatar.dart';
import 'video_player_screen.dart';

/// Item media (foto atau video) untuk ditampilkan pada [MediaGalleryViewerScreen].
class MediaGalleryItem {
  final String id;
  final bool isVideo;
  final String mediaUrl;
  final String? localPath;
  final String? caption;
  final String? time;

  const MediaGalleryItem({
    required this.id,
    required this.isVideo,
    required this.mediaUrl,
    this.localPath,
    this.caption,
    this.time,
  });
}

/// Penampil galeri terpadu untuk foto dan video dalam satu obrolan/akun.
/// Mendukung geser kanan/kiri ke media sebelum maupun sesudahnya, zoom pada foto,
/// pemutaran video langsung, serta strip thumbnail di bagian bawah layar.
class MediaGalleryViewerScreen extends StatefulWidget {
  final List<MediaGalleryItem> items;
  final int initialIndex;
  final String? title;

  const MediaGalleryViewerScreen({
    super.key,
    required this.items,
    this.initialIndex = 0,
    this.title,
  });

  @override
  State<MediaGalleryViewerScreen> createState() =>
      _MediaGalleryViewerScreenState();
}

class _MediaGalleryViewerScreenState extends State<MediaGalleryViewerScreen> {
  late PageController _pageController;
  late ScrollController _thumbScrollController;
  late int _currentIndex;
  bool _isZoomed = false;
  bool _showOverlay = true;

  final Map<int, Uint8List?> _videoThumbnails = {};
  final Set<int> _loadingVideoThumbnails = {};

  static const double _thumbItemSize = 56.0;
  static const double _thumbItemSpacing = 6.0;

  @override
  void initState() {
    super.initState();
    final safeInitial = widget.items.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.items.length - 1);
    _currentIndex = safeInitial;
    _pageController = PageController(initialPage: safeInitial);
    _thumbScrollController = ScrollController();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollThumbnailToIndex(_currentIndex, animate: false);
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _thumbScrollController.dispose();
    super.dispose();
  }

  void _scrollThumbnailToIndex(int index, {bool animate = true}) {
    if (!_thumbScrollController.hasClients || widget.items.isEmpty) return;
    final viewportWidth = _thumbScrollController.position.viewportDimension;
    final itemExtent = _thumbItemSize + _thumbItemSpacing;
    final targetOffset =
        (index * itemExtent) - (viewportWidth / 2) + (_thumbItemSize / 2);
    final clampedOffset = targetOffset.clamp(
      0.0,
      _thumbScrollController.position.maxScrollExtent,
    );
    if (animate) {
      _thumbScrollController.animateTo(
        clampedOffset,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    } else {
      _thumbScrollController.jumpTo(clampedOffset);
    }
  }

  void _onPageChanged(int index) {
    setState(() {
      _currentIndex = index;
      _isZoomed = false;
    });
    _scrollThumbnailToIndex(index);
  }

  void _jumpToIndex(int index) {
    if (index == _currentIndex) return;
    if ((index - _currentIndex).abs() > 4) {
      _pageController.jumpToPage(index);
    } else {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _ensureVideoThumbnail(int index, MediaGalleryItem item) async {
    if (_videoThumbnails.containsKey(index) ||
        _loadingVideoThumbnails.contains(index)) {
      return;
    }
    _loadingVideoThumbnails.add(index);
    try {
      File? file;
      if (item.localPath != null &&
          item.localPath!.isNotEmpty &&
          File(item.localPath!).existsSync()) {
        file = File(item.localPath!);
      } else {
        file = await VideoPlayerScreen.resolveAndCacheVideoFile(item.mediaUrl);
      }

      Uint8List? bytes;
      if (file != null && file.existsSync()) {
        bytes = await VideoThumbnail.thumbnailData(
          video: file.path,
          imageFormat: ImageFormat.JPEG,
          maxWidth: 160,
          quality: 60,
        );
      }
      if (mounted) {
        setState(() {
          _videoThumbnails[index] = bytes;
        });
      }
    } catch (e) {
      debugPrint('MediaGalleryViewerScreen thumb error: $e');
      if (mounted) {
        setState(() {
          _videoThumbnails[index] = null;
        });
      }
    } finally {
      _loadingVideoThumbnails.remove(index);
    }
  }

  Future<void> _handleDownload(MediaGalleryItem item) async {
    await ShareService.downloadMedia(
      context: context,
      mediaSource: item.localPath != null &&
              item.localPath!.isNotEmpty &&
              File(item.localPath!).existsSync()
          ? item.localPath!
          : item.mediaUrl,
      isImage: !item.isVideo,
    );
  }

  Future<void> _handleShare(MediaGalleryItem item) async {
    if (!item.isVideo) {
      final source = (item.localPath != null &&
              item.localPath!.isNotEmpty &&
              File(item.localPath!).existsSync())
          ? item.localPath!
          : item.mediaUrl;
      await ShareService.shareImage(
        context: context,
        imageSource: source,
        caption: item.caption,
      );
      return;
    }

    final file = await VideoPlayerScreen.resolveAndCacheVideoFile(
      item.localPath ?? item.mediaUrl,
    );
    if (!mounted) return;
    if (file != null && await file.exists()) {
      await ShareService.shareFile(
        filePath: file.path,
        text: item.caption,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Video belum siap untuk dibagikan')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Text(
            'Tidak ada media',
            style: TextStyle(color: Colors.white70),
          ),
        ),
      );
    }

    final currentItem = widget.items[_currentIndex];
    final headerTitle =
        (widget.title != null && widget.title!.trim().isNotEmpty)
            ? widget.title!.trim()
            : (currentItem.isVideo ? 'Video' : 'Foto');

    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        extendBodyBehindAppBar: true,
        appBar: _showOverlay
            ? AppBar(
                backgroundColor: Colors.black.withValues(alpha: 0.65),
                foregroundColor: Colors.white,
                elevation: 0,
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    Navigator.of(context).pop();
                  },
                ),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headerTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      currentItem.time != null && currentItem.time!.isNotEmpty
                          ? '${_currentIndex + 1} / ${widget.items.length}  •  ${currentItem.time}'
                          : '${_currentIndex + 1} / ${widget.items.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                        fontWeight: FontWeight.normal,
                      ),
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    icon: const Icon(
                      Icons.file_download_outlined,
                      color: Colors.white,
                    ),
                    tooltip: 'Simpan ke Galeri',
                    onPressed: () => _handleDownload(currentItem),
                  ),
                  IconButton(
                    icon: const Icon(Icons.share, color: Colors.white),
                    tooltip: 'Bagikan',
                    onPressed: () => _handleShare(currentItem),
                  ),
                ],
              )
            : null,
        body: Stack(
          children: [
            PageView.builder(
              controller: _pageController,
              itemCount: widget.items.length,
              physics: _isZoomed
                  ? const NeverScrollableScrollPhysics()
                  : const BouncingScrollPhysics(),
              onPageChanged: _onPageChanged,
              itemBuilder: (context, index) {
                final item = widget.items[index];
                if (item.isVideo) {
                  return _GalleryVideoPage(
                    key: ValueKey('gallery_video_${item.id}_$index'),
                    videoUrl: item.localPath != null &&
                            item.localPath!.isNotEmpty &&
                            File(item.localPath!).existsSync()
                        ? item.localPath!
                        : item.mediaUrl,
                    isActive: index == _currentIndex,
                    onTapBackground: () {
                      setState(() => _showOverlay = !_showOverlay);
                    },
                  );
                }
                return _GalleryImagePage(
                  key: ValueKey('gallery_image_${item.id}_$index'),
                  mediaUrl: item.mediaUrl,
                  localPath: item.localPath,
                  onZoomChanged: (zoomed) {
                    if (index == _currentIndex && _isZoomed != zoomed) {
                      setState(() => _isZoomed = zoomed);
                    }
                  },
                  onTap: () {
                    setState(() => _showOverlay = !_showOverlay);
                  },
                );
              },
            ),

            // Bottom overlay: caption + thumbnail strip
            if (_showOverlay)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.88),
                        Colors.black.withValues(alpha: 0.55),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (currentItem.caption != null &&
                            currentItem.caption!.trim().isNotEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Text(
                              currentItem.caption!.trim(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                              ),
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        _buildThumbnailStrip(),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildThumbnailStrip() {
    return SizedBox(
      height: 74,
      child: ListView.builder(
        controller: _thumbScrollController,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: widget.items.length,
        itemBuilder: (context, index) {
          final item = widget.items[index];
          final isSelected = index == _currentIndex;

          return GestureDetector(
            onTap: () => _jumpToIndex(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: _thumbItemSize,
              height: _thumbItemSize,
              margin: const EdgeInsets.only(right: _thumbItemSpacing),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isSelected ? Colors.white : Colors.white24,
                  width: isSelected ? 2.5 : 1.0,
                ),
                color: Colors.grey[900],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Opacity(
                  opacity: isSelected ? 1.0 : 0.65,
                  child: item.isVideo
                      ? _buildVideoThumbnailTile(index, item)
                      : _buildImageThumbnailTile(item),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildImageThumbnailTile(MediaGalleryItem item) {
    final hasLocal = item.localPath != null &&
        item.localPath!.isNotEmpty &&
        File(item.localPath!).existsSync();
    if (hasLocal) {
      return Image.file(
        File(item.localPath!),
        fit: BoxFit.cover,
        cacheWidth: 160,
        errorBuilder: (_, __, ___) => const Icon(
          Icons.broken_image,
          color: Colors.white54,
          size: 22,
        ),
      );
    }

    final formattedUrl = AuthenticatedAvatar.formatAvatarUrl(item.mediaUrl);
    if (formattedUrl.startsWith('http')) {
      return CachedNetworkImage(
        imageUrl: formattedUrl,
        cacheKey: formattedUrl,
        cacheManager: AuthenticatedCacheManager.forToken(
          ApiClient().token ?? '',
        ),
        fit: BoxFit.cover,
        memCacheWidth: 160,
        placeholder: (_, __) => Container(color: Colors.grey[850]),
        errorWidget: (_, __, ___) => const Icon(
          Icons.image_outlined,
          color: Colors.white54,
          size: 22,
        ),
      );
    }

    return const Icon(Icons.image_outlined, color: Colors.white54, size: 22);
  }

  Widget _buildVideoThumbnailTile(int index, MediaGalleryItem item) {
    if (!_videoThumbnails.containsKey(index)) {
      _ensureVideoThumbnail(index, item);
    }
    final thumbBytes = _videoThumbnails[index];
    return Stack(
      fit: StackFit.expand,
      children: [
        if (thumbBytes != null)
          Image.memory(thumbBytes, fit: BoxFit.cover)
        else
          Container(color: Colors.grey[900]),
        Center(
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.play_arrow,
              color: Colors.white,
              size: 16,
            ),
          ),
        ),
      ],
    );
  }
}

class _GalleryImagePage extends StatefulWidget {
  final String mediaUrl;
  final String? localPath;
  final ValueChanged<bool> onZoomChanged;
  final VoidCallback onTap;

  const _GalleryImagePage({
    super.key,
    required this.mediaUrl,
    this.localPath,
    required this.onZoomChanged,
    required this.onTap,
  });

  @override
  State<_GalleryImagePage> createState() => _GalleryImagePageState();
}

class _GalleryImagePageState extends State<_GalleryImagePage> {
  final TransformationController _transformationController =
      TransformationController();

  @override
  void initState() {
    super.initState();
    _transformationController.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _transformationController.removeListener(_onTransformChanged);
    _transformationController.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    widget.onZoomChanged(scale > 1.05);
  }

  @override
  Widget build(BuildContext context) {
    final hasLocal = widget.localPath != null &&
        widget.localPath!.isNotEmpty &&
        File(widget.localPath!).existsSync();

    Widget imageWidget;
    if (hasLocal) {
      imageWidget = Image.file(
        File(widget.localPath!),
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Icon(
          Icons.broken_image,
          color: Colors.white,
          size: 80,
        ),
      );
    } else {
      final formattedUrl = AuthenticatedAvatar.formatAvatarUrl(widget.mediaUrl);
      if (formattedUrl.startsWith('http')) {
        imageWidget = CachedNetworkImage(
          imageUrl: formattedUrl,
          cacheKey: formattedUrl,
          cacheManager: AuthenticatedCacheManager.forToken(
            ApiClient().token ?? '',
          ),
          fit: BoxFit.contain,
          placeholder: (_, __) => const Center(
            child: CircularProgressIndicator(
              color: Colors.white,
              strokeWidth: 2,
            ),
          ),
          errorWidget: (_, __, ___) => Image.network(
            widget.mediaUrl,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(
              Icons.broken_image,
              color: Colors.white,
              size: 80,
            ),
          ),
        );
      } else if (widget.mediaUrl.isNotEmpty) {
        imageWidget = Image.file(
          File(widget.mediaUrl),
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Icon(
            Icons.broken_image,
            color: Colors.white,
            size: 80,
          ),
        );
      } else {
        imageWidget = const Icon(
          Icons.broken_image,
          color: Colors.white,
          size: 80,
        );
      }
    }

    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTap: () {
        if (_transformationController.value.getMaxScaleOnAxis() > 1.05) {
          _transformationController.value = Matrix4.identity();
        } else {
          _transformationController.value = Matrix4.identity()
            ..scaleByDouble(2.0, 2.0, 1.0, 1.0);
        }
      },
      child: InteractiveViewer(
        transformationController: _transformationController,
        minScale: 1.0,
        maxScale: 4.0,
        child: Center(child: imageWidget),
      ),
    );
  }
}

class _GalleryVideoPage extends StatefulWidget {
  final String videoUrl;
  final bool isActive;
  final VoidCallback onTapBackground;

  const _GalleryVideoPage({
    super.key,
    required this.videoUrl,
    required this.isActive,
    required this.onTapBackground,
  });

  @override
  State<_GalleryVideoPage> createState() => _GalleryVideoPageState();
}

class _GalleryVideoPageState extends State<_GalleryVideoPage> {
  VideoPlayerController? _controller;
  bool _isInitialized = false;
  bool _hasError = false;
  bool _isMuted = false;
  Timer? _progressTimer;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  @override
  void didUpdateWidget(covariant _GalleryVideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isActive && oldWidget.isActive) {
      if (_controller != null && _controller!.value.isPlaying) {
        _controller!.pause();
      }
    } else if (widget.isActive && !oldWidget.isActive && _isInitialized) {
      _controller?.play();
    }
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _initVideo() async {
    try {
      final cachedFile =
          await VideoPlayerScreen.resolveAndCacheVideoFile(widget.videoUrl);
      VideoPlayerController controller;
      if (cachedFile != null && cachedFile.existsSync()) {
        controller = VideoPlayerController.file(cachedFile);
      } else {
        final effectiveUrl = VideoPlayerScreen.normalizeVideoUrl(widget.videoUrl);
        final token = ApiClient().token;
        controller = VideoPlayerController.networkUrl(
          Uri.parse(effectiveUrl),
          httpHeaders: {
            if (token != null && token.isNotEmpty)
              'Authorization': 'Bearer $token',
          },
        );
      }

      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      _controller = controller;
      _duration = controller.value.duration;
      _isInitialized = true;
      if (widget.isActive) {
        await controller.play();
      }
      _progressTimer = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) {
          if (!mounted || _controller == null) return;
          final val = _controller!.value;
          if (val.isInitialized) {
            setState(() {
              _position = val.position;
              _duration = val.duration;
            });
          }
        },
      );
      setState(() {});
    } catch (e) {
      debugPrint('GalleryVideoPage init error: $e');
      if (mounted) {
        setState(() => _hasError = true);
      }
    }
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError) {
      return GestureDetector(
        onTap: widget.onTapBackground,
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: Colors.white54, size: 52),
              SizedBox(height: 8),
              Text(
                'Gagal memuat video',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
      );
    }

    if (!_isInitialized || _controller == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
      );
    }

    final isPlaying = _controller!.value.isPlaying;
    final maxMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds.toDouble()
        : 1.0;
    final currentMs =
        _position.inMilliseconds.toDouble().clamp(0.0, maxMs);

    return GestureDetector(
      onTap: () {
        if (isPlaying) {
          _controller!.pause();
        } else {
          _controller!.play();
        }
        setState(() {});
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: _controller!.value.aspectRatio > 0
                  ? _controller!.value.aspectRatio
                  : 16 / 9,
              child: VideoPlayer(_controller!),
            ),
          ),
          if (!isPlaying)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow,
                color: Colors.white,
                size: 44,
              ),
            ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 96,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(
                      isPlaying ? Icons.pause : Icons.play_arrow,
                      color: Colors.white,
                      size: 22,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () {
                      if (isPlaying) {
                        _controller!.pause();
                      } else {
                        _controller!.play();
                      }
                      setState(() {});
                    },
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _fmt(_position),
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                        trackHeight: 2.5,
                      ),
                      child: Slider(
                        value: currentMs,
                        min: 0.0,
                        max: maxMs,
                        activeColor: Colors.white,
                        inactiveColor: Colors.white30,
                        onChanged: (v) {
                          _controller!.seekTo(
                            Duration(milliseconds: v.round()),
                          );
                        },
                      ),
                    ),
                  ),
                  Text(
                    _fmt(_duration),
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: Icon(
                      _isMuted ? Icons.volume_off : Icons.volume_up,
                      color: Colors.white,
                      size: 20,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () {
                      setState(() {
                        _isMuted = !_isMuted;
                        _controller!.setVolume(_isMuted ? 0.0 : 1.0);
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
