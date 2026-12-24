import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';

/// Helper untuk mengompres gambar ke format WebP agar ukuran file dan penggunaan memori kecil.
class ImageCompressHelper {
  ImageCompressHelper._();

  /// Mengompres [sourceFile] ke format WebP dengan batas dimensi [maxWidth] x [maxHeight]
  /// dan kualitas [quality] (0-100).
  /// Mengembalikan file WebP hasil kompresi, atau [sourceFile] jika kompresi gagal/tidak tersedia.
  static Future<File> compressToWebP(
    File sourceFile, {
    int quality = 75,
    int maxWidth = 1280,
    int maxHeight = 1280,
  }) async {
    try {
      if (!await sourceFile.exists()) {
        return sourceFile;
      }

      final tempDir = await getTemporaryDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final targetPath = '${tempDir.path}/photo_$timestamp.webp';

      final XFile? compressed = await FlutterImageCompress.compressAndGetFile(
        sourceFile.absolute.path,
        targetPath,
        format: CompressFormat.webp,
        quality: quality,
        minWidth: maxWidth,
        minHeight: maxHeight,
        keepExif: false,
      );

      if (compressed != null) {
        final compressedFile = File(compressed.path);
        if (await compressedFile.exists() && await compressedFile.length() > 0) {
          final originalSize = await sourceFile.length();
          final compressedSize = await compressedFile.length();
          debugPrint(
            'ImageCompressHelper: Compressed ${(originalSize / 1024).toStringAsFixed(1)}KB -> ${(compressedSize / 1024).toStringAsFixed(1)}KB (WebP)',
          );
          return compressedFile;
        }
      }
    } catch (e) {
      debugPrint('ImageCompressHelper: WebP compression failed, using original file: $e');
    }

    return sourceFile;
  }

  /// Versi convenience yang menerima [filePath] dan mengembalikan path file WebP hasil kompresi.
  static Future<String> compressPathToWebP(
    String filePath, {
    int quality = 75,
    int maxWidth = 1280,
    int maxHeight = 1280,
  }) async {
    final result = await compressToWebP(
      File(filePath),
      quality: quality,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
    );
    return result.path;
  }

  /// Mengompres [sourceFile] ke format JPEG terkompres (digunakan untuk channel
  /// seperti Telegram yang memperlakukan file .webp sebagai stiker).
  static Future<File> compressToJpeg(
    File sourceFile, {
    int quality = 75,
    int maxWidth = 1280,
    int maxHeight = 1280,
  }) async {
    try {
      if (!await sourceFile.exists()) {
        return sourceFile;
      }

      final tempDir = await getTemporaryDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final targetPath = '${tempDir.path}/photo_$timestamp.jpg';

      final XFile? compressed = await FlutterImageCompress.compressAndGetFile(
        sourceFile.absolute.path,
        targetPath,
        format: CompressFormat.jpeg,
        quality: quality,
        minWidth: maxWidth,
        minHeight: maxHeight,
        keepExif: false,
      );

      if (compressed != null) {
        final compressedFile = File(compressed.path);
        if (await compressedFile.exists() &&
            await compressedFile.length() > 0) {
          final originalSize = await sourceFile.length();
          final compressedSize = await compressedFile.length();
          debugPrint(
            'ImageCompressHelper: Compressed ${(originalSize / 1024).toStringAsFixed(1)}KB -> ${(compressedSize / 1024).toStringAsFixed(1)}KB (JPEG)',
          );
          return compressedFile;
        }
      }
    } catch (e) {
      debugPrint(
        'ImageCompressHelper: JPEG compression failed, using original file: $e',
      );
    }

    return sourceFile;
  }
}
