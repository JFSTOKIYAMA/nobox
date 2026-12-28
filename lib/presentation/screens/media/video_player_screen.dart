import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:nobox_chat_basic/core/providers/locale_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/app_config.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/share_service.dart';
import '../../widgets/swipe_to_dismiss_wrapper.dart';

// =====================================================================
// FITUR: Pemutar Video Layar Penuh
// FILE: lib/presentation/screens/media/video_player_screen.dart
// BARIS AWAL: 9 (setelah komentar ini)
// FUNGSI: Menampilkan pemutar video kustom dengan kontrol play/pause, durasi, progress bar, dan fungsi mute.
// =====================================================================
class VideoPlayerScreen extends StatefulWidget {
  final String videoUrl;
  final String? caption;

  const VideoPlayerScreen({super.key, required this.videoUrl, this.caption});

  static final Map<String, String> _knownLocalVideos = {};

  /// Daftarkan mapping dari nama file / remote url ke path file lokal di perangkat
  static void registerLocalVideo(String key, String localPath) {
    if (key.trim().isEmpty || localPath.trim().isEmpty) return;
    _knownLocalVideos[key.trim()] = localPath.trim();
    final clean = key.split('?').first.split('/').last.trim();
    if (clean.isNotEmpty) {
      _knownLocalVideos[clean] = localPath.trim();
    }
  }

  /// Cari path file lokal yang masih ada di perangkat berdasarkan url atau nama file
  static String? findLocalVideo(String? urlOrName) {
    if (urlOrName == null) return null;
    final raw = urlOrName.trim();
    if (raw.isEmpty) return null;

    // Check direct file path or file:// uri
    final sanitizedPath = raw.startsWith('file://') ? raw.substring(7) : raw;
    if (!sanitizedPath.startsWith('http://') && !sanitizedPath.startsWith('https://')) {
      final directFile = File(sanitizedPath);
      if (directFile.existsSync() && directFile.lengthSync() > 0) {
        return directFile.path;
      }
    }

    // Check registered map directly
    if (_knownLocalVideos.containsKey(raw)) {
      final p = _knownLocalVideos[raw]!;
      if (File(p).existsSync() && File(p).lengthSync() > 0) {
        return p;
      }
    }

    // Check registered map by clean filename
    final clean = raw.split('?').first.split('/').last.trim();
    if (clean.isNotEmpty && _knownLocalVideos.containsKey(clean)) {
      final p = _knownLocalVideos[clean]!;
      if (File(p).existsSync() && File(p).lengthSync() > 0) {
        return p;
      }
    }
    return null;
  }

  /// Normalisasi URL video remote agar selalu valid untuk diakses.
  static String normalizeVideoUrl(String raw) {
    String effectiveUrl = raw.trim().replaceAll('\\', '/');
    if (effectiveUrl.startsWith('//')) {
      effectiveUrl = 'https:$effectiveUrl';
    } else if (effectiveUrl.toLowerCase().startsWith('http://') &&
        RegExp(r'^http://([a-z0-9-]+\.)*nobox\.ai/', caseSensitive: false)
            .hasMatch(effectiveUrl)) {
      effectiveUrl = 'https://${effectiveUrl.substring(7)}';
    } else if (!effectiveUrl.startsWith('http://') &&
        !effectiveUrl.startsWith('https://')) {
      if (effectiveUrl.startsWith('~/')) {
        effectiveUrl = effectiveUrl.substring(2);
      }
      final cleanPath = effectiveUrl.startsWith('/')
          ? effectiveUrl.substring(1)
          : effectiveUrl;
      if (cleanPath.toLowerCase().startsWith('id.nobox.ai/')) {
        effectiveUrl = 'https://$cleanPath';
      } else if (cleanPath.toLowerCase().startsWith('upload/')) {
        effectiveUrl = 'https://id.nobox.ai/$cleanPath';
      } else {
        effectiveUrl = 'https://id.nobox.ai/upload/$cleanPath';
      }
    }
    while (effectiveUrl.contains('/upload/upload/')) {
      effectiveUrl = effectiveUrl.replaceAll('/upload/upload/', '/upload/');
    }
    return effectiveUrl;
  }

  /// Cari atau unduh file video ke cache lokal agar bisa diputar dan dibuat thumbnail-nya.
  static Future<File?> resolveAndCacheVideoFile(String rawUrl) async {
    try {
      final raw = rawUrl.trim();
      if (raw.isEmpty) return null;

      final knownLocal = findLocalVideo(raw);
      if (knownLocal != null) {
        final f = File(knownLocal);
        if (f.existsSync() && f.lengthSync() > 0) return f;
      }

      final sanitizedLocal = raw.startsWith('file://') ? raw.substring(7) : raw;
      if (!sanitizedLocal.startsWith('http://') &&
          !sanitizedLocal.startsWith('https://')) {
        final f = File(sanitizedLocal);
        if (f.existsSync() && f.lengthSync() > 0) return f;
      }

      final effectiveUrl = normalizeVideoUrl(raw);
      final tempDir = await getTemporaryDirectory();
      final cleanUrl = effectiveUrl.split('?').first;
      final fileName = cleanUrl.split('/').last;
      final safeFileName = fileName.isNotEmpty
          ? fileName
          : 'video_${DateTime.now().millisecondsSinceEpoch}.mp4';

      final candidateLocalPaths = [
        '${tempDir.path}/video_cache_$safeFileName',
        '${tempDir.path}/video_cache_$fileName',
        '${tempDir.path}/$safeFileName',
        '${tempDir.path}/$fileName',
      ];
      for (final p in candidateLocalPaths) {
        final f = File(p);
        if (f.existsSync() && f.lengthSync() > 0) return f;
      }

      final cachedPath = '${tempDir.path}/video_cache_$safeFileName';
      final cachedFile = File(cachedPath);

      String? token = ApiClient().token;
      if (token == null || token.isEmpty) {
        const storage = FlutterSecureStorage();
        token = await storage.read(key: AppConfig.tokenKey) ??
            await storage.read(key: 'auth_token');
      }

      final candidateUrls = <String>[effectiveUrl];
      if (effectiveUrl.contains('/upload/temporary/')) {
        candidateUrls
            .add(effectiveUrl.replaceAll('/upload/temporary/', '/upload/'));
      } else if (effectiveUrl.contains('/upload/')) {
        candidateUrls
            .add(effectiveUrl.replaceAll('/upload/', '/upload/temporary/'));
      }

      final downloadDio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 45),
        ),
      );

      bool isValid(Response resp, File file) {
        if (resp.statusCode != 200 ||
            !file.existsSync() ||
            file.lengthSync() < 256) {
          return false;
        }
        final ct = (resp.headers.value('content-type') ?? '').toLowerCase();
        return !ct.contains('text/html') && !ct.contains('application/json');
      }

      for (final url in candidateUrls) {
        try {
          final resp = await downloadDio.download(
            url,
            cachedPath,
            options: Options(headers: {
              'Accept': '*/*',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            }),
          );
          if (isValid(resp, cachedFile)) return cachedFile;
          try {
            if (cachedFile.existsSync()) cachedFile.deleteSync();
          } catch (_) {}
        } catch (_) {
          try {
            if (cachedFile.existsSync()) cachedFile.deleteSync();
          } catch (_) {}
        }

        try {
          final resp = await downloadDio.download(
            url,
            cachedPath,
            options: Options(headers: const {'Accept': '*/*'}),
          );
          if (isValid(resp, cachedFile)) return cachedFile;
          try {
            if (cachedFile.existsSync()) cachedFile.deleteSync();
          } catch (_) {}
        } catch (_) {
          try {
            if (cachedFile.existsSync()) cachedFile.deleteSync();
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('VideoPlayerScreen.resolveAndCacheVideoFile error: $e');
    }
    return null;
  }

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen>
    with SingleTickerProviderStateMixin {
  late VideoPlayerController _controller;
  bool _isInitialized = false;
  bool _hasError = false;
  bool _showControls = true;
  Timer? _hideTimer;

  // For smooth progress tracking
  Timer? _progressTimer;
  Duration _currentPosition = Duration.zero;
  Duration _totalDuration = Duration.zero;

  // Animation for controls fade
  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeInOut,
    );
    _fadeController.value = 1.0; // start visible

    _initializePlayer();
  }

  Future<void> _initializePlayer() async {
    try {
      final raw = widget.videoUrl.trim();
      if (raw.isEmpty) {
        if (mounted) setState(() => _hasError = true);
        return;
      }

      // 0. Cek registri lokal apakah URL atau nama file ini merujuk ke file lokal yang valid
      final knownLocal = VideoPlayerScreen.findLocalVideo(raw);
      if (knownLocal != null) {
        final localFile = File(knownLocal);
        if (localFile.existsSync() && localFile.lengthSync() > 0) {
          _controller = VideoPlayerController.file(localFile);
          await _controller.initialize();
          if (!mounted) return;
          setState(() {
            _isInitialized = true;
            _totalDuration = _controller.value.duration;
          });
          _controller.play();
          _startProgressTimer();
          _startHideTimer();
          _controller.addListener(_onPlayerUpdate);
          return;
        }
      }

      // 1. Cek apakah path adalah file lokal di perangkat yang sudah ada
      final sanitizedLocal = raw.startsWith('file://') ? raw.substring(7) : raw;
      final isLocalPath = !sanitizedLocal.startsWith('http://') && !sanitizedLocal.startsWith('https://');
      if (isLocalPath) {
        final localFile = File(sanitizedLocal);
        if (localFile.existsSync() && localFile.lengthSync() > 0) {
          _controller = VideoPlayerController.file(localFile);
          await _controller.initialize();
          if (!mounted) return;
          setState(() {
            _isInitialized = true;
            _totalDuration = _controller.value.duration;
          });
          _controller.play();
          _startProgressTimer();
          _startHideTimer();
          _controller.addListener(_onPlayerUpdate);
          return;
        }
      }

      // 2. Normalisasi URL remote
      String effectiveUrl = raw.replaceAll('\\', '/');
      if (effectiveUrl.startsWith('//')) {
        effectiveUrl = 'https:$effectiveUrl';
      } else if (effectiveUrl.toLowerCase().startsWith('http://') &&
          RegExp(r'^http://([a-z0-9-]+\.)*nobox\.ai/', caseSensitive: false)
              .hasMatch(effectiveUrl)) {
        effectiveUrl = 'https://${effectiveUrl.substring(7)}';
      } else if (!effectiveUrl.startsWith('http://') &&
          !effectiveUrl.startsWith('https://')) {
        if (effectiveUrl.startsWith('~/')) {
          effectiveUrl = effectiveUrl.substring(2);
        }
        final cleanPath = effectiveUrl.startsWith('/')
            ? effectiveUrl.substring(1)
            : effectiveUrl;
        if (cleanPath.toLowerCase().startsWith('id.nobox.ai/')) {
          effectiveUrl = 'https://$cleanPath';
        } else if (cleanPath.toLowerCase().startsWith('upload/')) {
          effectiveUrl = 'https://id.nobox.ai/$cleanPath';
        } else {
          effectiveUrl = 'https://id.nobox.ai/upload/$cleanPath';
        }
      }
      while (effectiveUrl.contains('/upload/upload/')) {
        effectiveUrl = effectiveUrl.replaceAll('/upload/upload/', '/upload/');
      }

      // 3. Cek apakah file sudah pernah di-cache di direktori temporary
      final tempDir = await getTemporaryDirectory();
      final cleanUrl = effectiveUrl.split('?').first;
      final fileName = cleanUrl.split('/').last;
      final safeFileName = fileName.isNotEmpty ? fileName : 'video_${DateTime.now().millisecondsSinceEpoch}.mp4';

      final candidateLocalPaths = [
        '${tempDir.path}/video_cache_$safeFileName',
        '${tempDir.path}/video_cache_$fileName',
        '${tempDir.path}/$safeFileName',
        '${tempDir.path}/$fileName',
      ];

      File? foundLocalCached;
      for (final p in candidateLocalPaths) {
        final f = File(p);
        if (f.existsSync() && f.lengthSync() > 0) {
          foundLocalCached = f;
          break;
        }
      }

      if (foundLocalCached != null) {
        try {
          _controller = VideoPlayerController.file(foundLocalCached);
          await _controller.initialize();
          if (!mounted) return;
          setState(() {
            _isInitialized = true;
            _totalDuration = _controller.value.duration;
          });
          _controller.play();
          _startProgressTimer();
          _startHideTimer();
          _controller.addListener(_onPlayerUpdate);
          return;
        } catch (e) {
          debugPrint('Video Player: Cache file corrupted, will re-download: $e');
          try { foundLocalCached.deleteSync(); } catch (_) {}
        }
      }

      final cachedPath = '${tempDir.path}/video_cache_$safeFileName';
      final cachedFile = File(cachedPath);

      // 4. Download video ke local cache menggunakan Dio
      // Mengatasi masalah streaming ExoPlayer (MOOV atom at end, HTTP 206 partial header, SSL, dsb.)
      String? token = ApiClient().token;
      if (token == null || token.isEmpty) {
        const storage = FlutterSecureStorage();
        token = await storage.read(key: AppConfig.tokenKey) ??
            await storage.read(key: 'auth_token');
      }

      final List<String> candidateUrls = [effectiveUrl];
      if (effectiveUrl.contains('/upload/temporary/')) {
        candidateUrls.add(effectiveUrl.replaceAll('/upload/temporary/', '/upload/'));
      } else if (effectiveUrl.contains('/upload/')) {
        candidateUrls.add(effectiveUrl.replaceAll('/upload/', '/upload/temporary/'));
      }

      final downloadDio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 45),
        ),
      );

      bool isValidMediaResponse(Response resp, File file) {
        if (resp.statusCode != 200 || !file.existsSync() || file.lengthSync() < 256) {
          return false;
        }
        final ct = (resp.headers.value('content-type') ?? '').toLowerCase();
        if (ct.contains('text/html') || ct.contains('application/json')) {
          return false;
        }
        return true;
      }

      bool downloadSuccess = false;
      for (final candidateUrl in candidateUrls) {
        // Coba dengan header auth
        try {
          final headers = <String, dynamic>{
            'Accept': '*/*',
            if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          };
          final resp = await downloadDio.download(
            candidateUrl,
            cachedPath,
            options: Options(headers: headers),
          );
          if (isValidMediaResponse(resp, cachedFile)) {
            downloadSuccess = true;
            break;
          }
          try { if (cachedFile.existsSync()) cachedFile.deleteSync(); } catch (_) {}
        } catch (dioErr) {
          debugPrint('Video download candidate with auth error: $dioErr');
          try { if (cachedFile.existsSync()) cachedFile.deleteSync(); } catch (_) {}
        }

        // Coba tanpa auth jika server melarang auth header
        if (!downloadSuccess) {
          try {
            final resp = await downloadDio.download(
              candidateUrl,
              cachedPath,
              options: Options(headers: {'Accept': '*/*'}),
            );
            if (isValidMediaResponse(resp, cachedFile)) {
              downloadSuccess = true;
              break;
            }
            try { if (cachedFile.existsSync()) cachedFile.deleteSync(); } catch (_) {}
          } catch (dioErr2) {
            debugPrint('Video download candidate without auth error: $dioErr2');
            try { if (cachedFile.existsSync()) cachedFile.deleteSync(); } catch (_) {}
          }
        }
      }

      // 5. Inisialisasi controller dari file yang berhasil di-cache
      if (downloadSuccess && cachedFile.existsSync() && cachedFile.lengthSync() > 0) {
        _controller = VideoPlayerController.file(cachedFile);
        await _controller.initialize();
      } else {
        // Fallback: Streaming langsung via network URL
        final Map<String, String> headers = {
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        };
        try {
          _controller = VideoPlayerController.networkUrl(
            Uri.parse(effectiveUrl),
            httpHeaders: headers,
          );
          await _controller.initialize();
        } catch (netErr) {
          debugPrint('Video Player: Network streaming fallback without headers...');
          _controller = VideoPlayerController.networkUrl(
            Uri.parse(effectiveUrl),
          );
          await _controller.initialize();
        }
      }

      if (!mounted) return;

      setState(() {
        _isInitialized = true;
        _totalDuration = _controller.value.duration;
      });

      _controller.play();
      _startProgressTimer();
      _startHideTimer();
      _controller.addListener(_onPlayerUpdate);
    } catch (e) {
      debugPrint('Video Player Initialization Error: $e');
      if (mounted) {
        setState(() => _hasError = true);
      }
    }
  }

  void _onPlayerUpdate() {
    if (!mounted) return;
    // Update when video completes
    if (!_controller.value.isPlaying &&
        _controller.value.position >= _controller.value.duration &&
        _controller.value.duration > Duration.zero) {
      _cancelHideTimer();
      _showControlsOverlay();
    }
  }

  void _startProgressTimer() {
    _progressTimer?.cancel();
    _progressTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted && _isInitialized) {
        setState(() {
          _currentPosition = _controller.value.position;
          _totalDuration = _controller.value.duration;
        });
      }
    });
  }

  void _startHideTimer() {
    _cancelHideTimer();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _controller.value.isPlaying) {
        _hideControlsOverlay();
      }
    });
  }

  void _cancelHideTimer() {
    _hideTimer?.cancel();
  }

  void _showControlsOverlay() {
    setState(() => _showControls = true);
    _fadeController.forward();
  }

  void _hideControlsOverlay() {
    _fadeController.reverse().then((_) {
      if (mounted) {
        setState(() => _showControls = false);
      }
    });
  }

  void _onScreenTap() {
    if (_showControls) {
      _hideControlsOverlay();
    } else {
      _showControlsOverlay();
      if (_controller.value.isPlaying) {
        _startHideTimer();
      }
    }
  }

  void _handleDownload() {
    if (widget.videoUrl.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Video tidak tersedia untuk diunduh')),
      );
      return;
    }
    ShareService.downloadMedia(
      context: context,
      mediaSource: widget.videoUrl,
      isImage: false,
    );
  }

  Future<void> _handleShare() async {
    if (widget.videoUrl.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Video tidak tersedia untuk dibagikan')),
      );
      return;
    }
    final localPath = await ShareService.getLocalFilePath(widget.videoUrl);
    if (localPath != null && mounted) {
      await ShareService.shareFile(
        filePath: localPath,
        text: widget.caption,
        mimeType: 'video/mp4',
      );
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal menyiapkan video untuk dibagikan')),
      );
    }
  }

  void _togglePlayPause() {
    if (_controller.value.isPlaying) {
      _controller.pause();
      _cancelHideTimer();
      _showControlsOverlay();
    } else {
      // If video ended, restart from beginning
      if (_controller.value.position >= _controller.value.duration &&
          _controller.value.duration > Duration.zero) {
        _controller.seekTo(Duration.zero);
      }
      _controller.play();
      _startHideTimer();
    }
    setState(() {});
  }

  void _onSeekStart() {
    _cancelHideTimer();
  }

  void _onSeekEnd(double value) {
    final position = Duration(
      milliseconds: (value * _totalDuration.inMilliseconds).round(),
    );
    _controller.seekTo(position);
    if (_controller.value.isPlaying) {
      _startHideTimer();
    }
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60);
    final seconds = d.inSeconds.remainder(60);
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _cancelHideTimer();
    _progressTimer?.cancel();
    _controller.removeListener(_onPlayerUpdate);
    _controller.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        // No AppBar — full-screen clean look
        body: SwipeToDismissWrapper(
          child: GestureDetector(
            onTap: _onScreenTap,
            behavior: HitTestBehavior.opaque,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // ── VIDEO ──
              Center(
                child: _hasError
                    ? _buildErrorWidget()
                    : _isInitialized
                    ? _buildVideoPlayer()
                    : _buildLoadingWidget(),
              ),

              // ── CONTROLS OVERLAY ──
              if (_showControls && _isInitialized)
                FadeTransition(
                  opacity: _fadeAnimation,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Semi-transparent scrim
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withOpacity(0.5),
                              Colors.transparent,
                              Colors.transparent,
                              Colors.black.withOpacity(0.7),
                            ],
                            stops: const [0.0, 0.2, 0.75, 1.0],
                          ),
                        ),
                      ),

                      // ── TOP: Back button + share ──
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: SafeArea(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: const Icon(
                                    Icons.arrow_back,
                                    color: Colors.white,
                                    size: 26,
                                  ),
                                  onPressed: () {
                                    FocusManager.instance.primaryFocus
                                        ?.unfocus();
                                    Navigator.pop(context);
                                  },
                                ),
                                const Expanded(
                                  child: Text(
                                    'Video',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.file_download_outlined,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                  tooltip: 'Simpan ke Galeri',
                                  onPressed: _handleDownload,
                                ),
                                IconButton(
                                  icon: Transform.flip(
                                    flipX: true,
                                    child: const Icon(
                                      Icons.reply,
                                      color: Colors.white,
                                      size: 24,
                                    ),
                                  ),
                                  tooltip: 'Bagikan Video',
                                  onPressed: _handleShare,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // ── CENTER: Play/Pause button ──
                      Center(
                        child: GestureDetector(
                          onTap: _togglePlayPause,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 70,
                            height: 70,
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.55),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              _controller.value.isPlaying
                                  ? Icons.pause
                                  : Icons.play_arrow,
                              color: Colors.white,
                              size: 40,
                            ),
                          ),
                        ),
                      ),

                      // ── BOTTOM: Progress bar + timestamps ──
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: SafeArea(
                          top: false,
                          child: _buildBottomControls(),
                        ),
                      ),
                    ],
                  ),
                ),

              // ── CAPTION (always visible at bottom when controls hidden) ──
              if (widget.caption != null &&
                  widget.caption!.isNotEmpty &&
                  !_showControls)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withOpacity(0.7),
                          ],
                        ),
                      ),
                      child: Text(
                        widget.caption!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          height: 1.3,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  /// Build the video player widget with proper rotation handling.
  /// Wraps VideoPlayer in FittedBox to handle camera rotation metadata
  /// (90°/270°) without distorting the video.
  Widget _buildVideoPlayer() {
    final value = _controller.value;
    final rotation = value.rotationCorrection;
    final isRotated = rotation == 90 || rotation == 270;
    final displayWidth = isRotated ? value.size.height : value.size.width;
    final displayHeight = isRotated ? value.size.width : value.size.height;
    final aspectRatio = displayHeight > 0 ? displayWidth / displayHeight : 1.0;

    return AspectRatio(
      aspectRatio: aspectRatio,
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: value.size.width,
          height: value.size.height,
          child: VideoPlayer(_controller),
        ),
      ),
    );
  }

  Widget _buildBottomControls() {
    final progress = _totalDuration.inMilliseconds > 0
        ? (_currentPosition.inMilliseconds / _totalDuration.inMilliseconds)
              .clamp(0.0, 1.0)
        : 0.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Caption (shown with controls)
        if (widget.caption != null && widget.caption!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              widget.caption!,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                height: 1.3,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),

        // Timestamps row
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _formatDuration(_currentPosition),
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              // Mute button
              GestureDetector(
                onTap: () {
                  setState(() {
                    _controller.setVolume(
                      _controller.value.volume > 0 ? 0.0 : 1.0,
                    );
                  });
                },
                child: Icon(
                  _controller.value.volume > 0
                      ? Icons.volume_up
                      : Icons.volume_off,
                  color: Colors.white70,
                  size: 20,
                ),
              ),
              const Spacer(),
              Text(
                _formatDuration(_totalDuration),
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 2),

        // Slim seek bar
        Padding(
          padding: const EdgeInsets.only(left: 12, right: 12, bottom: 12),
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 6,
                elevation: 2,
              ),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: Colors.white,
              inactiveTrackColor: Colors.white.withOpacity(0.3),
              thumbColor: Colors.white,
              overlayColor: Colors.white.withOpacity(0.2),
            ),
            child: Slider(
              value: progress,
              onChangeStart: (_) => _onSeekStart(),
              onChanged: (value) {
                final position = Duration(
                  milliseconds: (value * _totalDuration.inMilliseconds).round(),
                );
                setState(() => _currentPosition = position);
              },
              onChangeEnd: _onSeekEnd,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLoadingWidget() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(
          width: 48,
          height: 48,
          child: CircularProgressIndicator(
            color: Colors.white,
            strokeWidth: 2.5,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Loading video...',
          style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 14),
        ),
      ],
    );
  }

  Widget _buildErrorWidget() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.error_outline, color: Colors.redAccent, size: 56),
        const SizedBox(height: 16),
        Text(
          context.trSafe('failed_load_video'),
          style: const TextStyle(color: Colors.white70, fontSize: 16),
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: () {
            setState(() {
              _hasError = false;
              _isInitialized = false;
            });
            _initializePlayer();
          },
          icon: const Icon(Icons.refresh, color: Colors.white),
          label: Text(
            context.trSafe('retry'),
            style: const TextStyle(color: Colors.white),
          ),
          style: TextButton.styleFrom(
            backgroundColor: Colors.white.withOpacity(0.15),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
          ),
        ),
        const SizedBox(height: 48),
        // Back button for error state
        IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white70, size: 28),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}
