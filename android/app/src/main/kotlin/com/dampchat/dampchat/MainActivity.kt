package com.dampchat.dampchat

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Intent
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // dampchat/clipboard: "Copy image". Images go on the clipboard as a
        // content URI to a file in cache/clipboard (see clipboard_paths.xml), so
        // apps paste the original file and GIFs stay animated. Reading
        // images isn't needed here: keyboards insert GIFs directly.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dampchat/clipboard")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "writeImage" -> try {
                        val path = call.argument<String>("path")!!
                        val mimeType = call.argument<String>("mimeType") ?: "image/png"
                        val uri = FileProvider.getUriForFile(
                            this, "$packageName.clipboard", File(path),
                        )
                        val clip = ClipData(
                            ClipDescription("Image", arrayOf(mimeType)),
                            ClipData.Item(uri),
                        )
                        getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
                        // Android 13+ shows its own "Copied" preview.
                        result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
                    } catch (e: Exception) {
                        result.error("copy_failed", e.message, null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Screen sharing in calls (lib/calls/platform/screen_share_service.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dampchat/screen_share")
            .setMethodCallHandler { call, result ->
                val intent = Intent(this, ScreenShareService::class.java)
                when (call.method) {
                    "start" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("start_failed", e.message, null)
                        }
                    }
                    "stop" -> {
                        stopService(intent)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
