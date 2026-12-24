import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/api_client.dart';

// =====================================================================
// FITUR: Authenticated Avatar Widget
// FILE: lib/presentation/widgets/authenticated_avatar.dart
// FUNGSI: Menampilkan foto profil dari server NoBox yang membutuhkan
//         header Authorization (Bearer Token) untuk bisa diakses.
//         Menggantikan CachedNetworkImage biasa yang tidak bisa mengirim token.
// =====================================================================

/// Custom FileService yang mengirimkan Bearer Token ke setiap request gambar,
/// dengan fallback cerdas tanpa header jika server menolak Bearer auth atau URL pihak ketiga.
class AuthFileService extends FileService {
  final String token;
  AuthFileService(this.token);

  bool _isNoboxUrl(String url) => url.toLowerCase().contains('nobox.ai');

  Future<FileServiceResponse?> _send(
    Uri uri, {
    String? authToken,
    Map<String, String>? headers,
  }) async {
    try {
      final request = http.Request('GET', uri);
      if (headers != null) request.headers.addAll(headers);
      if (authToken != null && authToken.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $authToken';
      }
      final streamedResponse = await request.send();
      return HttpGetResponse(streamedResponse);
    } catch (_) {
      return null;
    }
  }

  /// Baca token terbaru dari secure storage / SharedPreferences.
  /// Dipakai saat token lama sudah kedaluwarsa (misalnya setelah silent re-login)
  /// supaya foto profil tetap bisa dimuat tanpa perlu restart aplikasi.
  Future<String> _readLatestToken() async {
    try {
      final memoryToken = (ApiClient().token ?? '').trim();
      if (memoryToken.isNotEmpty) {
        return memoryToken;
      }
      const secureStorage = FlutterSecureStorage();
      final secureToken = await secureStorage.read(key: 'auth_token');
      if (secureToken != null && secureToken.trim().isNotEmpty) {
        return secureToken.trim();
      }
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getString('auth_token') ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> _drain(FileServiceResponse response) async {
    try {
      await response.content.drain<void>();
    } catch (_) {}
  }

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse(url);
    final bool isNoboxUpload = _isNoboxUrl(url);
    final initialToken = token.trim();

    // Percobaan 1: Kirim token yang tersimpan di cache manager.
    if (initialToken.isNotEmpty && isNoboxUpload) {
      final first = await _send(uri, authToken: initialToken, headers: headers);
      if (first != null) {
        if (first.statusCode == 200 ||
            (first.statusCode != 401 && first.statusCode != 403)) {
          return first;
        }
        await _drain(first);
      }
    }

    // Percobaan 2: Token bisa saja sudah diperbarui oleh silent re-login.
    if (isNoboxUpload) {
      final latestToken = await _readLatestToken();
      if (latestToken.isNotEmpty && latestToken != initialToken) {
        final retried = await _send(
          uri,
          authToken: latestToken,
          headers: headers,
        );
        if (retried != null) {
          if (retried.statusCode == 200 ||
              (retried.statusCode != 401 && retried.statusCode != 403)) {
            return retried;
          }
          await _drain(retried);
        }
      }
    }

    // Percobaan 3: Fallback request publik tanpa header Authorization.
    final fallback = await _send(uri, headers: headers);
    if (fallback != null) return fallback;
    throw Exception('Failed to load image: $url');
  }
}

/// Custom CacheManager yang menggunakan AuthFileService.
class AuthenticatedCacheManager extends CacheManager with ImageCacheManager {
  static const key = 'authenticatedCache';
  static AuthenticatedCacheManager? _instance;
  static String? _currentToken;

  factory AuthenticatedCacheManager.forToken(String token) {
    if (_instance == null || _currentToken != token) {
      _currentToken = token;
      _instance = AuthenticatedCacheManager._internal(token);
    }
    return _instance!;
  }

  AuthenticatedCacheManager._internal(String token)
    : super(
        Config(
          key,
          stalePeriod: const Duration(days: 365),
          maxNrOfCacheObjects: 2000,
          fileService: AuthFileService(token),
        ),
      );
}

/// Widget foto profil yang secara otomatis menambahkan token Auth.
/// Digunakan untuk menampilkan avatar kontak dari server NoBox yang terproteksi.
class AuthenticatedAvatar extends StatefulWidget {
  final String? imageUrl;
  final double size;
  final bool isGroup;
  final BoxShape shape;
  final BorderRadius? borderRadius;

  const AuthenticatedAvatar({
    super.key,
    this.imageUrl,
    this.size = 48,
    this.isGroup = false,
    this.shape = BoxShape.circle,
    this.borderRadius,
  });

  /// Pre-inisialisasi cache manager lebih awal (misalnya saat startup di main.dart)
  /// agar foto profil langsung tampil tanpa delay saat halaman chat pertama kali dibuka.
  static Future<void> ensureInitialized() =>
      _AuthenticatedAvatarState.ensureInitialized();

  /// Cek apakah path merupakan file lokal di penyimpanan perangkat.
  /// URL http/https harus dicek lebih dulu agar URL remote yang kebetulan
  /// mengandung kata "cache" tidak salah dianggap file lokal.
  static bool isLocalFilePath(String path) {
    final clean = path.trim();
    if (clean.isEmpty) return false;
    final lower = clean.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('data:') ||
        clean.startsWith('//')) {
      return false;
    }
    if (lower.startsWith('file://')) return true;
    if (clean.startsWith('/data/') ||
        clean.startsWith('/storage/') ||
        clean.startsWith('/var/') ||
        clean.startsWith('/tmp/') ||
        lower.contains('image_picker') ||
        lower.contains('/cache/') ||
        lower.startsWith('cache/')) {
      return true;
    }
    if (RegExp(r'^[a-zA-Z]:[/\\]').hasMatch(clean)) {
      return true;
    }
    return false;
  }

  /// Format dan normalisasi URL avatar dari berbagai format backend NoBox:
  /// - Menghilangkan Windows backslash (\)
  /// - Mencegah duplikasi path seperti /upload/upload/
  /// - Menambahkan prefix https://id.nobox.ai/ atau https://id.nobox.ai/upload/
  ///   secara benar tanpa merusak URL yang sudah valid.
  static String formatAvatarUrl(String? raw) {
    if (raw == null) return '';
    var clean = raw.trim().replaceAll('\\', '/');

    // Lepaskan tanda kutip pembungkus yang kadang ikut tersimpan di database.
    while (clean.length >= 2 &&
        ((clean.startsWith('"') && clean.endsWith('"')) ||
            (clean.startsWith("'") && clean.endsWith("'")))) {
      clean = clean.substring(1, clean.length - 1).trim();
    }

    final lowerClean = clean.toLowerCase();
    if (clean.isEmpty ||
        lowerClean == 'null' ||
        lowerClean == '0' ||
        lowerClean == 'false' ||
        lowerClean == 'default' ||
        lowerClean == 'default.png' ||
        lowerClean == 'default.jpg' ||
        lowerClean == '/default.png' ||
        lowerClean == '/default.jpg' ||
        lowerClean == 'upload/default.png' ||
        lowerClean == 'upload/default.jpg' ||
        lowerClean == '[object object]' ||
        lowerClean == '[]' ||
        lowerClean == '{}' ||
        clean.startsWith('{') ||
        clean.startsWith('[')) {
      return '';
    }

    // URL remote harus diproses sebelum deteksi file lokal.
    if (clean.startsWith('//')) {
      return 'https:$clean';
    }
    if (lowerClean.startsWith('http://') || lowerClean.startsWith('https://')) {
      // NoBox selalu mendukung HTTPS. Upgrade URL http lama agar tidak
      // diblokir kebijakan cleartext Android.
      if (lowerClean.startsWith('http://') &&
          RegExp(
            r'^http://([a-z0-9-]+\.)*nobox\.ai/',
            caseSensitive: false,
          ).hasMatch(clean)) {
        return 'https://${clean.substring(7)}';
      }
      return clean;
    }

    // Jika file lokal perangkat, gunakan langsung tanpa prefix URL server.
    if (isLocalFilePath(clean)) {
      return clean;
    }

    // Path relatif yang diawali ~/ tetap dianggap relatif terhadap folder upload.
    if (clean.startsWith('~/')) {
      clean = clean.substring(2);
    }

    // Bersihkan duplikasi /upload/upload/ jika ada
    while (clean.contains('/upload/upload/')) {
      clean = clean.replaceAll('/upload/upload/', '/upload/');
    }
    while (clean.startsWith('upload/upload/')) {
      clean = clean.replaceFirst('upload/upload/', 'upload/');
    }
    while (clean.startsWith('/upload/upload/')) {
      clean = clean.replaceFirst('/upload/upload/', '/upload/');
    }

    // Domain tanpa protokol: id.nobox.ai/...
    if (clean.toLowerCase().startsWith('id.nobox.ai/')) {
      return 'https://$clean';
    }

    // Bersihkan slash di depan dan rapikan slash ganda pada path relatif.
    while (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    clean = clean.replaceAll(RegExp(r'/{2,}'), '/');

    // Jika path relatif sudah diawali dengan upload/, jangan tambahkan upload/ lagi
    if (clean.toLowerCase().startsWith('upload/')) {
      return 'https://id.nobox.ai/$clean';
    }

    // Jika path statis Serenity seperti Content/, assets/, images/
    if (clean.toLowerCase().startsWith('content/') ||
        clean.toLowerCase().startsWith('assets/') ||
        clean.toLowerCase().startsWith('images/')) {
      return 'https://id.nobox.ai/$clean';
    }

    return 'https://id.nobox.ai/upload/$clean';
  }

  /// Ekstrak URL gambar/avatar pertama yang valid dari Map/List/JSON.
  /// Berguna karena backend NoBox kadang menaruh foto di field berbeda
  /// (Photo, CtImg, LinkImg, Img, AvatarUrl, UserImage, dst.) dan field
  /// berprioritas tinggi bisa saja berisi string kosong.
  static String? extractImageUrl(dynamic source) {
    return _extractImageUrl(source, 0);
  }

  static String? _extractImageUrl(dynamic source, int depth) {
    if (source == null || depth > 6) return null;

    if (source is Map) {
      const directKeys = [
        'Photo',
        'photo',
        'CtImg',
        'ctImg',
        'Img',
        'img',
        'AvatarUrl',
        'avatar_url',
        'Avatar',
        'avatar',
        'Picture',
        'picture',
        'LinkImg',
        'link_img',
        'GrpImg',
        'GroupImg',
        'GroupPhoto',
        'ImageUrl',
        'image_url',
        'PhotoUrl',
        'photo_url',
        'ProfilePic',
        'profile_pic',
        'ProfileImage',
        'profile_image',
        'ProfilePhoto',
        'profile_photo',
        'Image',
        'image',
      ];
      for (final key in directKeys) {
        if (!source.containsKey(key)) continue;
        final extracted = _extractImageUrl(source[key], depth + 1);
        if (extracted != null) return extracted;
      }

      const nestedKeys = [
        'Room',
        'room',
        'Contact',
        'contact',
        'ContactReal',
        'contact_real',
        'ContactLink',
        'contact_link',
        'Link',
        'link',
        'LeadLinks',
        'Links',
        'links',
        'Data',
        'data',
      ];
      for (final key in nestedKeys) {
        if (!source.containsKey(key)) continue;
        final extracted = _extractImageUrl(source[key], depth + 1);
        if (extracted != null) return extracted;
      }
      return null;
    }

    if (source is List) {
      for (final item in source) {
        final extracted = _extractImageUrl(item, depth + 1);
        if (extracted != null) return extracted;
      }
      return null;
    }

    var str = source.toString().trim();
    while (str.length >= 2 &&
        ((str.startsWith('"') && str.endsWith('"')) ||
            (str.startsWith("'") && str.endsWith("'")))) {
      str = str.substring(1, str.length - 1).trim();
    }
    if (str.isEmpty) return null;
    final lower = str.toLowerCase();
    if (lower == 'null' ||
        lower == '0' ||
        lower == 'false' ||
        lower == '[]' ||
        lower == '{}' ||
        lower == '[object object]' ||
        lower == 'default' ||
        lower == 'default.png' ||
        lower == 'default.jpg' ||
        lower == '/default.png' ||
        lower == '/default.jpg' ||
        lower == 'upload/default.png' ||
        lower == 'upload/default.jpg' ||
        str.startsWith('{') ||
        str.startsWith('[')) {
      return null;
    }
    return str;
  }

  /// Hapus cache gambar untuk URL tertentu agar Flutter & CachedNetworkImage
  /// langsung mendownload dan merender versi terbaru secara realtime.
  static Future<void> evictCache(String? url) async {
    if (url == null || url.trim().isEmpty) return;
    try {
      final raw = url.trim();
      final cleanUrl = raw.split('?').first.trim();
      final formattedClean = formatAvatarUrl(cleanUrl);
      final variants = <String>{
        raw,
        cleanUrl,
        if (formattedClean.isNotEmpty) formattedClean,
        if (cleanUrl.startsWith('https://'))
          cleanUrl.replaceFirst('https://', 'http://'),
        if (cleanUrl.startsWith('http://'))
          cleanUrl.replaceFirst('http://', 'https://'),
      };

      if (_AuthenticatedAvatarState._sharedCacheManager == null) {
        await ensureInitialized();
      }

      for (final target in variants) {
        await runZonedGuarded(() async {
          await CachedNetworkImage.evictFromCache(target).catchError((_) => false);
          if (_AuthenticatedAvatarState._sharedCacheManager != null) {
            await _AuthenticatedAvatarState._sharedCacheManager!
                .removeFile(target)
                .catchError((_) {});
          }
        }, (_, __) {});
      }
    } catch (e) {
      debugPrint('AuthenticatedAvatar: evictCache error: $e');
    }
  }

  @override
  State<AuthenticatedAvatar> createState() => _AuthenticatedAvatarState();
}

class _AuthenticatedAvatarState extends State<AuthenticatedAvatar> {
  static const _storage = FlutterSecureStorage();
  static String? _cachedToken;
  static AuthenticatedCacheManager? _sharedCacheManager;
  static Future<void>? _initFuture;
  bool _isLoading = _sharedCacheManager == null;

  static Future<void> ensureInitialized() {
    if (_sharedCacheManager != null) return Future.value();
    return _initFuture ??= () async {
      try {
        var token = (await _storage.read(key: 'auth_token') ?? '').trim();
        if (token.isEmpty) {
          final prefs = await SharedPreferences.getInstance();
          token = (prefs.getString('auth_token') ?? '').trim();
        }
        _cachedToken = token;
        _sharedCacheManager = AuthenticatedCacheManager.forToken(token);
      } catch (_) {
        _cachedToken ??= '';
        _sharedCacheManager ??= AuthenticatedCacheManager.forToken('');
      } finally {
        _initFuture = null;
      }
    }();
  }

  @override
  void initState() {
    super.initState();
    if (_sharedCacheManager == null) {
      _initCacheManager();
    }
  }

  Future<void> _initCacheManager() async {
    if (_sharedCacheManager != null) {
      if (mounted && _isLoading) setState(() => _isLoading = false);
      return;
    }
    await ensureInitialized();
    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isGroup = widget.isGroup;
    final iconWidget = Icon(
      isGroup ? Icons.groups_rounded : Icons.person_rounded,
      color: isGroup ? const Color(0xFF0284C7) : Colors.grey.shade600,
      size: widget.size * (isGroup ? 0.62 : 0.58),
    );

    final emptyAvatar = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: widget.shape,
        borderRadius: widget.shape == BoxShape.circle
            ? null
            : widget.borderRadius,
        color: isGroup ? const Color(0xFFE0F2FE) : Colors.grey.shade300,
      ),
      alignment: Alignment.center,
      child: iconWidget,
    );

    if (_isLoading || _sharedCacheManager == null) return emptyAvatar;

    final liveToken = (ApiClient().token ?? '').trim();
    if (liveToken.isNotEmpty && _cachedToken != liveToken) {
      _cachedToken = liveToken;
      _sharedCacheManager = AuthenticatedCacheManager.forToken(liveToken);
    }

    final effectiveUrl = AuthenticatedAvatar.formatAvatarUrl(widget.imageUrl);
    if (effectiveUrl.isEmpty) {
      return emptyAvatar;
    }

    Widget clip(Widget child) {
      if (widget.shape == BoxShape.circle) {
        return ClipOval(child: child);
      }
      if (widget.borderRadius != null) {
        return ClipRRect(borderRadius: widget.borderRadius!, child: child);
      }
      return child;
    }

    // Dukungan instan untuk file gambar lokal (optimistic update 0ms)
    if (AuthenticatedAvatar.isLocalFilePath(effectiveUrl)) {
      final localPath = effectiveUrl.startsWith('file://')
          ? effectiveUrl.replaceFirst('file://', '')
          : effectiveUrl;
      try {
        final file = File(localPath);
        if (file.existsSync()) {
          return clip(
            Image.file(
              file,
              width: widget.size,
              height: widget.size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => emptyAvatar,
            ),
          );
        }
      } catch (_) {}
      return emptyAvatar;
    }

    final pixelRatio = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 2.0;
    final memDimension = (widget.size * pixelRatio).round().clamp(48, 800);

    return clip(
      CachedNetworkImage(
        imageUrl: effectiveUrl,
        cacheKey: effectiveUrl,
        cacheManager: _sharedCacheManager,
        width: widget.size,
        height: widget.size,
        memCacheWidth: memDimension,
        memCacheHeight: memDimension,
        maxWidthDiskCache: memDimension,
        maxHeightDiskCache: memDimension,
        fit: BoxFit.cover,
        useOldImageOnUrlChange: true,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        placeholder: (context, url) => Container(
          width: widget.size,
          height: widget.size,
          color: isGroup ? const Color(0xFFE0F2FE) : Colors.grey.shade300,
          alignment: Alignment.center,
          child: iconWidget,
        ),
        errorWidget: (context, url, error) {
          // Jika URL dengan query parameter (?v=) gagal, coba fallback ke clean URL tanpa query param
          if (effectiveUrl.contains('?')) {
            final fallbackClean = effectiveUrl.split('?').first;
            if (fallbackClean.isNotEmpty && fallbackClean != effectiveUrl) {
              return CachedNetworkImage(
                imageUrl: fallbackClean,
                cacheKey: fallbackClean,
                cacheManager: _sharedCacheManager,
                width: widget.size,
                height: widget.size,
                memCacheWidth: memDimension,
                memCacheHeight: memDimension,
                maxWidthDiskCache: 200,
                maxHeightDiskCache: 200,
                fit: BoxFit.cover,
                useOldImageOnUrlChange: true,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                placeholder: (_, __) => Container(
                  width: widget.size,
                  height: widget.size,
                  color: isGroup
                      ? const Color(0xFFE0F2FE)
                      : Colors.grey.shade300,
                  alignment: Alignment.center,
                  child: iconWidget,
                ),
                errorWidget: (_, __, ___) => Container(
                  width: widget.size,
                  height: widget.size,
                  color: isGroup
                      ? const Color(0xFFE0F2FE)
                      : Colors.grey.shade300,
                  alignment: Alignment.center,
                  child: iconWidget,
                ),
              );
            }
          }
          if (effectiveUrl.contains('/upload/temporary/')) {
            final permanentUrl = effectiveUrl.replaceAll(
              '/upload/temporary/',
              '/upload/',
            );
            return CachedNetworkImage(
              imageUrl: permanentUrl,
              cacheKey: permanentUrl,
              cacheManager: _sharedCacheManager,
              width: widget.size,
              height: widget.size,
              memCacheWidth: memDimension,
              memCacheHeight: memDimension,
              maxWidthDiskCache: memDimension,
              maxHeightDiskCache: memDimension,
              fit: BoxFit.cover,
              useOldImageOnUrlChange: true,
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
              placeholder: (_, __) => emptyAvatar,
              errorWidget: (_, __, ___) => emptyAvatar,
            );
          }
          return emptyAvatar;
        },
      ),
    );
  }
}
