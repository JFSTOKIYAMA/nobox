import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/services/share_service.dart';
import '../../widgets/swipe_to_dismiss_wrapper.dart';

class ImageGalleryItem {
  final String imageUrl;
  final String? caption;
  final DateTime? timestamp;

  ImageGalleryItem({
    required this.imageUrl,
    this.caption,
    this.timestamp,
  });
}

// =====================================================================
// FITUR: Penampil Galeri Gambar
// FILE: lib/presentation/screens/media/image_gallery_viewer_screen.dart
// BARIS AWAL: 19 (setelah komentar ini)
// FUNGSI: Menampilkan beberapa gambar secara interaktif (bisa digeser/swipe dan di-zoom), dilengkapi dengan caption.
// =====================================================================
class ImageGalleryViewerScreen extends StatefulWidget {
  final List<ImageGalleryItem> images;
  final int initialIndex;

  const ImageGalleryViewerScreen({
    Key? key,
    required this.images,
    this.initialIndex = 0,
  }) : super(key: key);

  @override
  State<ImageGalleryViewerScreen> createState() => _ImageGalleryViewerScreenState();
}

class _ImageGalleryViewerScreenState extends State<ImageGalleryViewerScreen> {
  late PageController _pageController;
  final Set<int> _preloadedIndices = {};

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.initialIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _preloadAdjacentImages(widget.initialIndex);
    });
  }

  void _preloadAdjacentImages(int centerIndex, {int radius = 3}) {
    if (!mounted || widget.images.isEmpty) return;

    final indicesToPreload = <int>[centerIndex];
    for (int offset = 1; offset <= radius; offset++) {
      if (centerIndex + offset < widget.images.length) {
        indicesToPreload.add(centerIndex + offset);
      }
      if (centerIndex - offset >= 0) {
        indicesToPreload.add(centerIndex - offset);
      }
    }

    for (final index in indicesToPreload) {
      if (_preloadedIndices.contains(index)) continue;
      final url = widget.images[index].imageUrl;
      if (url.isEmpty) continue;
      _preloadedIndices.add(index);
      if (mounted) {
        unawaited(
          precacheImage(NetworkImage(url), context).catchError((_) {
            _preloadedIndices.remove(index);
          }),
        );
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Gallery Viewer'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.file_download_outlined, color: Colors.white),
            tooltip: 'Simpan ke Galeri',
            onPressed: () {
              if (widget.images.isNotEmpty) {
                final currentIndex = _pageController.page?.round() ?? widget.initialIndex;
                if (currentIndex >= 0 && currentIndex < widget.images.length) {
                  final currentItem = widget.images[currentIndex];
                  ShareService.downloadMedia(
                    context: context,
                    mediaSource: currentItem.imageUrl,
                    isImage: true,
                  );
                }
              }
            },
          ),
          IconButton(
            icon: Transform.flip(
              flipX: true,
              child: const Icon(Icons.reply, color: Colors.white),
            ),
            tooltip: 'Bagikan Foto',
            onPressed: () {
              if (widget.images.isNotEmpty) {
                final currentIndex = _pageController.page?.round() ?? widget.initialIndex;
                if (currentIndex >= 0 && currentIndex < widget.images.length) {
                  final currentItem = widget.images[currentIndex];
                  ShareService.shareImage(
                    context: context,
                    imageSource: currentItem.imageUrl,
                    caption: currentItem.caption,
                  );
                }
              }
            },
          ),
        ],
      ),
      body: SwipeToDismissWrapper(
        child: PageView.builder(
          controller: _pageController,
          allowImplicitScrolling: true,
          onPageChanged: (index) => _preloadAdjacentImages(index),
          itemCount: widget.images.length,
          itemBuilder: (context, index) {
            final item = widget.images[index];
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(
                  child: InteractiveViewer(
                    panEnabled: false,
                    child: Image.network(
                      item.imageUrl,
                      errorBuilder: (context, error, stackTrace) => const Icon(
                        Icons.broken_image,
                        color: Colors.white,
                        size: 100,
                      ),
                    ),
                  ),
                ),
                if (item.caption != null && item.caption!.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    color: Colors.black54,
                    width: double.infinity,
                    child: Text(
                      item.caption!,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
