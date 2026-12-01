package ai.nobox.android

import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {

    private val CHANNEL = "ai.nobox.android/background_service"
    private val NOTIFICATION_CHANNEL = "ai.nobox.android/notification"
    private var methodChannel: MethodChannel? = null
    private var notificationChannel: MethodChannel? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel?.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "startBackgroundService" -> {
                        val token = call.argument<String>("token") ?: ""
                        val userId = call.argument<String>("userId") ?: ""
                        val tenantId = call.argument<String>("tenantId") ?: ""
                        SignalRBackgroundService.startService(this, token, userId, tenantId)
                        result.success(true)
                    }
                    "stopBackgroundService" -> {
                        SignalRBackgroundService.stopService(this)
                        result.success(true)
                    }
                    "updateToken" -> {
                        val token = call.argument<String>("token") ?: ""
                        SignalRBackgroundService.updateToken(this, token)
                        result.success(true)
                    }
                    "shareFile" -> {
                        val filePath = call.argument<String>("filePath") ?: ""
                        val text = call.argument<String>("text")
                        val mimeType = call.argument<String>("mimeType") ?: "image/*"
                        shareFile(filePath, text, mimeType)
                        result.success(true)
                    }
                    "shareText" -> {
                        val text = call.argument<String>("text") ?: ""
                        shareText(text)
                        result.success(true)
                    }
                    "saveToGallery" -> {
                        val filePath = call.argument<String>("filePath") ?: ""
                        val isImage = call.argument<Boolean>("isImage") ?: true
                        val fileName = call.argument<String>("fileName") ?: call.argument<String>("title") ?: "NoBox_${System.currentTimeMillis()}"
                        val mimeType = call.argument<String>("mimeType") ?: (if (isImage) "image/jpeg" else "video/mp4")
                        val savedPath = saveFileToGallery(filePath, isImage, fileName, mimeType)
                        result.success(savedPath)
                    }
                    "scanMediaFile" -> {
                        val filePath = call.argument<String>("filePath") ?: ""
                        val mimeType = call.argument<String>("mimeType")
                        if (filePath.isNotEmpty()) {
                            val file = java.io.File(filePath)
                            android.media.MediaScannerConnection.scanFile(
                                applicationContext,
                                arrayOf(file.absolutePath),
                                if (mimeType != null) arrayOf(mimeType) else null
                            ) { path, uri ->
                                android.util.Log.d("NoBox", "scanMediaFile completed: $path -> $uri")
                            }
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    else -> {
                        result.notImplemented()
                    }
                }
            } catch (e: Exception) {
                result.error("ERROR", e.message, null)
            }
        }

        // Channel yang dipakai Dart (PushNotificationService) untuk membuka chat
        // dari notifikasi.
        notificationChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIFICATION_CHANNEL)

        // Cold start dari notifikasi (aplikasi sebelumnya sudah ditutup).
        if (intent?.getStringExtra(SignalRBackgroundService.EXTRA_ROOM_ID) != null) {
            // Beri waktu inisialisasi Flutter + PushNotificationService selesai.
            notifyFlutterAboutRoom(intent, delayMs = 3000)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // Aplikasi masih hidup: cukup teruskan room-nya ke Flutter.
        // Jangan gunakan FLAG_ACTIVITY_CLEAR_TASK agar aplikasi tidak
        // restart total hanya karena notifikasi diklik.
        notifyFlutterAboutRoom(intent, delayMs = 250)
    }

    private fun notifyFlutterAboutRoom(intent: Intent?, delayMs: Long) {
        val roomId = intent?.getStringExtra(SignalRBackgroundService.EXTRA_ROOM_ID) ?: return
        val roomName = intent.getStringExtra(SignalRBackgroundService.EXTRA_ROOM_NAME) ?: ""

        Handler(Looper.getMainLooper()).postDelayed({
            try {
                notificationChannel?.invokeMethod(
                    "openChat",
                    mapOf("roomId" to roomId, "roomName" to roomName),
                )
            } catch (_: Exception) {
                // Diabaikan: bukan kegagalan fatal.
            }
        }, delayMs)
    }

    private fun shareFile(filePath: String, text: String?, mimeType: String) {
        val file = java.io.File(filePath)
        if (!file.exists()) {
            throw java.io.FileNotFoundException("File not found: $filePath")
        }
        val uri = androidx.core.content.FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            file
        )
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = mimeType
            putExtra(Intent.EXTRA_STREAM, uri)
            if (!text.isNullOrEmpty()) {
                putExtra(Intent.EXTRA_TEXT, text)
            }
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(shareIntent, "Bagikan Foto")
        chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(chooser)
    }

    private fun shareText(text: String) {
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
        }
        val chooser = Intent.createChooser(shareIntent, "Bagikan")
        chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(chooser)
    }

    private fun saveFileToGallery(filePath: String, isImage: Boolean, fileName: String, mimeType: String): String? {
        val srcFile = java.io.File(filePath)
        if (!srcFile.exists() || srcFile.length() == 0L) {
            android.util.Log.e("NoBox", "saveFileToGallery: source file does not exist or empty: $filePath")
            return null
        }

        val resolver = applicationContext.contentResolver
        val now = System.currentTimeMillis()

        // STRATEGY 1: MediaStore API via ContentResolver (Android Q+ / API 29+)
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
            // Gunakan DCIM/NoBox/ dan Pictures/NoBox/ agar pasti masuk ke linimasa utama Galeri (Google Photos & Samsung Gallery)
            val subDirs = listOf(
                "DCIM/NoBox/",
                if (isImage) "Pictures/NoBox/" else "Movies/NoBox/"
            )

            for (relativeDir in subDirs) {
                try {
                    val contentValues = android.content.ContentValues().apply {
                        put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                        put(android.provider.MediaStore.MediaColumns.MIME_TYPE, mimeType)
                        put(android.provider.MediaStore.MediaColumns.RELATIVE_PATH, relativeDir)
                        put(android.provider.MediaStore.MediaColumns.DATE_ADDED, now / 1000)
                        put(android.provider.MediaStore.MediaColumns.DATE_MODIFIED, now / 1000)
                        if (isImage) {
                            put(android.provider.MediaStore.Images.Media.DATE_TAKEN, now)
                        } else {
                            put(android.provider.MediaStore.Video.Media.DATE_TAKEN, now)
                        }
                        put(android.provider.MediaStore.MediaColumns.IS_PENDING, 1)
                    }

                    val collectionUri = if (isImage) {
                        android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    } else {
                        android.provider.MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                    }

                    val itemUri = resolver.insert(collectionUri, contentValues)
                    if (itemUri != null) {
                        resolver.openOutputStream(itemUri)?.use { out ->
                            srcFile.inputStream().use { inp ->
                                inp.copyTo(out)
                            }
                        }

                        // Selesai menulis, matikan IS_PENDING agar langsung terlihat di Galeri
                        try {
                            val updateValues = android.content.ContentValues().apply {
                                put(android.provider.MediaStore.MediaColumns.IS_PENDING, 0)
                            }
                            resolver.update(itemUri, updateValues, null, null)
                        } catch (_: Exception) {}

                        var savedPath: String? = null
                        try {
                            resolver.query(itemUri, arrayOf(android.provider.MediaStore.MediaColumns.DATA), null, null, null)?.use { cursor ->
                                if (cursor.moveToFirst()) {
                                    val idx = cursor.getColumnIndex(android.provider.MediaStore.MediaColumns.DATA)
                                    if (idx >= 0) savedPath = cursor.getString(idx)
                                }
                            }
                        } catch (_: Exception) {}

                        val finalPath = savedPath ?: "/storage/emulated/0/$relativeDir$fileName"

                        // Picu scan file agar aplikasi Galeri langsung mengindeks berkas baru
                        android.media.MediaScannerConnection.scanFile(
                            applicationContext,
                            arrayOf(finalPath),
                            arrayOf(mimeType)
                        ) { path, uri ->
                            android.util.Log.d("NoBox", "MediaScanner scan completed: $path -> $uri")
                        }

                        return finalPath
                    }
                } catch (e: Exception) {
                    android.util.Log.w("NoBox", "saveFileToGallery failed for relativeDir $relativeDir: $e")
                }
            }
        }

        // STRATEGY 2: Legacy Android (< API 29) atau fallback direktori publik
        val candidateDirs = listOf(
            java.io.File(android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_DCIM), "NoBox"),
            java.io.File(android.os.Environment.getExternalStoragePublicDirectory(
                if (isImage) android.os.Environment.DIRECTORY_PICTURES else android.os.Environment.DIRECTORY_MOVIES
            ), "NoBox")
        )

        for (targetDir in candidateDirs) {
            try {
                if (!targetDir.exists()) {
                    targetDir.mkdirs()
                }
                val destFile = java.io.File(targetDir, fileName)
                srcFile.copyTo(destFile, overwrite = true)

                // Indeks ke MediaStore legacy jika dimungkinkan
                try {
                    val legacyValues = android.content.ContentValues().apply {
                        put(android.provider.MediaStore.MediaColumns.TITLE, fileName)
                        put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                        put(android.provider.MediaStore.MediaColumns.MIME_TYPE, mimeType)
                        put(android.provider.MediaStore.MediaColumns.DATA, destFile.absolutePath)
                        put(android.provider.MediaStore.MediaColumns.DATE_ADDED, now / 1000)
                        put(android.provider.MediaStore.MediaColumns.DATE_MODIFIED, now / 1000)
                        if (isImage) {
                            put(android.provider.MediaStore.Images.Media.DATE_TAKEN, now)
                        } else {
                            put(android.provider.MediaStore.Video.Media.DATE_TAKEN, now)
                        }
                    }
                    val collectionUri = if (isImage) {
                        android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    } else {
                        android.provider.MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                    }
                    resolver.insert(collectionUri, legacyValues)
                } catch (_: Exception) {}

                // Scan MediaScanner
                android.media.MediaScannerConnection.scanFile(
                    applicationContext,
                    arrayOf(destFile.absolutePath),
                    arrayOf(mimeType)
                ) { path, uri ->
                    android.util.Log.d("NoBox", "MediaScanner legacy scan completed: $path -> $uri")
                }

                return destFile.absolutePath
            } catch (e: Exception) {
                android.util.Log.w("NoBox", "saveFileToGallery legacy failed for ${targetDir.absolutePath}: $e")
            }
        }

        return null
    }

    override fun onDestroy() {
        super.onDestroy()
        // Sengaja tidak stopBackgroundService agar chat tetap jalan walau aplikasi ditutup.
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        super.cleanUpFlutterEngine(flutterEngine)
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        notificationChannel = null
    }
}
