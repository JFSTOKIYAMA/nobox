import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:dio/dio.dart';
import 'package:open_filex/open_filex.dart';
import '../app_config.dart';

// =====================================================================
// FITUR: Layanan Berbagi (Share Service)
// FILE: lib/core/services/share_service.dart
// FUNGSI: Mengelola fungsi berbagi gambar/file/teks ke sistem Android Share Sheet
//         maupun opsi berbagi internal Nobox Chat.
// =====================================================================
class ShareService {
  static const MethodChannel _channel =
      MethodChannel('ai.nobox.android/background_service');

  /// Membagikan file lokal ke aplikasi lain melalui Android Share Sheet
  static Future<bool> shareFile({
    required String filePath,
    String? text,
    String? mimeType,
  }) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        debugPrint('ShareService: File tidak ditemukan di $filePath');
        return false;
      }

      String resolvedMime = mimeType ?? _guessMimeType(filePath);

      await _channel.invokeMethod('shareFile', {
        'filePath': filePath,
        'text': text,
        'mimeType': resolvedMime,
      });
      return true;
    } catch (e) {
      debugPrint('ShareService shareFile error: $e');
      return false;
    }
  }

  /// Membagikan teks ke aplikasi lain melalui Android Share Sheet
  static Future<bool> shareText(String text) async {
    try {
      await _channel.invokeMethod('shareText', {
        'text': text,
      });
      return true;
    } catch (e) {
      debugPrint('ShareService shareText error: $e');
      return false;
    }
  }

  /// Membagikan gambar (baik dari local file path maupun HTTP/HTTPS URL)
  /// Jika berupa URL jaringan, file akan diunduh/diambil dari cache terlebih dahulu.
  static Future<bool> shareImage({
    required BuildContext context,
    required String imageSource,
    String? caption,
  }) async {
    String? localPath;

    // Jika sudah berupa path file lokal
    if (!imageSource.startsWith('http://') && !imageSource.startsWith('https://')) {
      final localFile = File(imageSource);
      if (await localFile.exists()) {
        localPath = localFile.path;
      }
    }

    // Jika berupa URL jaringan
    if (localPath == null) {
      // Tampilkan loading dialog singkat saat mengunduh gambar
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const Center(
          child: Card(
            color: Colors.black87,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 18),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  ),
                  SizedBox(width: 16),
                  Text(
                    'Menyiapkan foto...',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      try {
        // Coba ambil dari cache manager terlebih dahulu
        final fileInfo = await DefaultCacheManager().getFileFromCache(imageSource);
        if (fileInfo != null && await fileInfo.file.exists()) {
          localPath = fileInfo.file.path;
        } else {
          // Unduh langsung jika belum ada di cache
          final tempDir = await getTemporaryDirectory();
          final ext = imageSource.split('?').first.split('.').last.toLowerCase();
          final safeExt = (ext.isNotEmpty && ext.length <= 5) ? ext : 'jpg';
          final targetFile = File(
            '${tempDir.path}/share_${DateTime.now().millisecondsSinceEpoch}.$safeExt',
          );

          final dio = Dio();
          await dio.download(imageSource, targetFile.path);
          if (await targetFile.exists()) {
            localPath = targetFile.path;
          }
        }
      } catch (e) {
        debugPrint('ShareService download error: $e');
      } finally {
        if (context.mounted && Navigator.of(context, rootNavigator: true).canPop()) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      }
    }

    if (localPath == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal menyiapkan foto untuk dibagikan'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return false;
    }

    return await shareFile(
      filePath: localPath,
      text: (caption != null && caption.isNotEmpty && caption != '📷 Photo')
          ? caption
          : null,
      mimeType: _guessMimeType(localPath),
    );
  }

  static String _guessMimeType(String path, [bool isImage = true]) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.bmp')) return 'image/bmp';
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    if (lower.endsWith('.mkv')) return 'video/x-matroska';
    if (lower.endsWith('.avi')) return 'video/x-msvideo';
    if (lower.endsWith('.3gp')) return 'video/3gpp';
    if (lower.endsWith('.webm')) return 'video/webm';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    return isImage ? 'image/jpeg' : 'video/mp4';
  }

  /// Mendapatkan path file lokal dari imageSource (baik itu local path maupun URL online)
  static Future<String?> getLocalFilePath(String imageSource) async {
    try {
      if (!imageSource.startsWith('http://') && !imageSource.startsWith('https://')) {
        final f = File(imageSource);
        if (await f.exists()) return f.path;
      }

      String downloadUrl = imageSource;
      if (!downloadUrl.startsWith('http://') && !downloadUrl.startsWith('https://')) {
        if (downloadUrl.startsWith('/')) {
          downloadUrl = '${AppConfig.baseUrl}${downloadUrl.substring(1)}';
        } else if (downloadUrl.startsWith('upload/')) {
          downloadUrl = '${AppConfig.baseUrl}$downloadUrl';
        } else {
          downloadUrl = '${AppConfig.uploadUrl}$downloadUrl';
        }
      }

      final fileInfo = await DefaultCacheManager().getFileFromCache(downloadUrl);
      if (fileInfo != null && await fileInfo.file.exists()) {
        return fileInfo.file.path;
      }

      final tempDir = await getTemporaryDirectory();
      final ext = downloadUrl.split('?').first.split('.').last.toLowerCase();
      final safeExt = (ext.isNotEmpty && ext.length <= 5) ? ext : 'jpg';
      final targetFile = File(
        '${tempDir.path}/media_${DateTime.now().millisecondsSinceEpoch}.$safeExt',
      );

      final dio = Dio();
      await dio.download(downloadUrl, targetFile.path);
      if (await targetFile.exists()) {
        return targetFile.path;
      }
    } catch (e) {
      debugPrint('ShareService getLocalFilePath error: $e');
    }
    return null;
  }

  /// Mengunduh media (gambar atau video) ke penyimpanan lokal perangkat (folder Download / Documents)
  static Future<String?> downloadMedia({
    required BuildContext context,
    required String mediaSource,
    required bool isImage,
    String? customFileName,
  }) async {
    if (mediaSource.trim().isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${isImage ? "Gambar" : "Video"} tidak valid untuk diunduh'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return null;
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Text('Mengunduh ${isImage ? "gambar" : "video"}...'),
            ],
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    try {
      String downloadUrl = mediaSource.trim();
      if (!downloadUrl.startsWith('http://') &&
          !downloadUrl.startsWith('https://') &&
          !File(downloadUrl).existsSync()) {
        if (downloadUrl.startsWith('/')) {
          downloadUrl = '${AppConfig.baseUrl}${downloadUrl.substring(1)}';
        } else if (downloadUrl.startsWith('upload/')) {
          downloadUrl = '${AppConfig.baseUrl}$downloadUrl';
        } else {
          downloadUrl = '${AppConfig.uploadUrl}$downloadUrl';
        }
      }

      String ext = isImage ? 'jpg' : 'mp4';
      try {
        final uri = Uri.parse(downloadUrl);
        final lastSegment = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';
        if (lastSegment.contains('.')) {
          final candidateExt = lastSegment.split('.').last.toLowerCase();
          if (candidateExt.isNotEmpty && candidateExt.length <= 5) {
            ext = candidateExt;
          }
        }
      } catch (_) {}

      String fileName = customFileName ??
          'NoBox_${isImage ? "IMG" : "VID"}_${DateTime.now().millisecondsSinceEpoch}.$ext';
      if (!fileName.contains('.')) {
        fileName = '$fileName.$ext';
      }

      // 1. Unduh terlebih dahulu ke direktori cache aplikasi yang selalu aman dari Scoped Storage permission
      final tempDir = await getTemporaryDirectory();
      final tempFile = File('${tempDir.path}/temp_${DateTime.now().millisecondsSinceEpoch}.$ext');

      if (!downloadUrl.startsWith('http://') && !downloadUrl.startsWith('https://')) {
        final sourceFile = File(downloadUrl);
        if (await sourceFile.exists()) {
          await sourceFile.copy(tempFile.path);
        }
      } else {
        final fileInfo = await DefaultCacheManager().getFileFromCache(downloadUrl);
        if (fileInfo != null &&
            await fileInfo.file.exists() &&
            await fileInfo.file.length() > 0) {
          await fileInfo.file.copy(tempFile.path);
        } else {
          final dio = Dio();
          String? token;
          try {
            token = await const FlutterSecureStorage().read(key: 'auth_token');
          } catch (_) {}
          final options = (token != null && token.isNotEmpty)
              ? Options(headers: {'Authorization': 'Bearer $token'})
              : null;
          await dio.download(downloadUrl, tempFile.path, options: options);
        }
      }

      if (!await tempFile.exists() || await tempFile.length() == 0) {
        throw Exception('Gagal mengunduh berkas media');
      }

      String? savedPath;

      // 2. Pada Android: Simpan langsung ke MediaStore Galeri (DCIM/NoBox atau Pictures/NoBox) via native channel
      if (Platform.isAndroid) {
        final mime = _guessMimeType(fileName, isImage);
        try {
          final res = await _channel.invokeMethod<String>('saveToGallery', {
            'filePath': tempFile.path,
            'isImage': isImage,
            'fileName': fileName,
            'mimeType': mime,
          });
          if (res != null && res.isNotEmpty) {
            savedPath = res;
            debugPrint('ShareService: Successfully saved to gallery via native MediaStore at: $savedPath');
          }
        } catch (e) {
          debugPrint('saveToGallery invoke error: $e');
        }
      } else {
        // Non-Android (iOS / Desktop): salin ke folder Download / Documents
        Directory? candidateDir;
        try {
          candidateDir = await getDownloadsDirectory();
        } catch (_) {}
        final Directory baseDir = candidateDir ?? await getApplicationDocumentsDirectory();

        final noboxDir = Directory('${baseDir.path}/NoBox');
        if (!noboxDir.existsSync()) {
          try {
            noboxDir.createSync(recursive: true);
          } catch (_) {}
        }

        final Directory finalDir = noboxDir.existsSync() ? noboxDir : baseDir;
        final fallbackFile = File('${finalDir.path}/$fileName');
        await tempFile.copy(fallbackFile.path);
        savedPath = fallbackFile.path;
      }

      // Bersihkan file sementara
      try {
        if (await tempFile.exists() && tempFile.path != savedPath) {
          await tempFile.delete();
        }
      } catch (_) {}

      if (savedPath != null && savedPath.isNotEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${isImage ? "Gambar" : "Video"} berhasil disimpan ke Galeri'),
              backgroundColor: Colors.green,
              action: SnackBarAction(
                label: 'Buka',
                textColor: Colors.white,
                onPressed: () {
                  OpenFilex.open(savedPath!);
                },
              ),
              duration: const Duration(seconds: 4),
            ),
          );
        }
        return savedPath;
      } else {
        throw Exception('Gagal menyimpan ke penyimpanan galeri perangkat');
      }
    } catch (e) {
      debugPrint('ShareService downloadMedia error: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengunduh ${isImage ? "gambar" : "video"}: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
    return null;
  }
}
