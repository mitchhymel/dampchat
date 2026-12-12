package com.dampchat.dampchat

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.view.View
import android.view.WindowInsets
import android.webkit.MimeTypeMap
import androidx.annotation.RequiresApi
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var callChannel: MethodChannel? = null

    /** The call notification was tapped before Dart was listening. */
    private var openCallPending = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // Before the engine starts, so plugin crashes during startup count.
        CrashRecorder.install(this)
        super.onCreate(savedInstanceState)
    }

    // Keyboard inset resync. Flutter's engine holds back the keyboard
    // (IME) insets while the keyboard animates and only hands the final
    // ones to Flutter when the animation ends. Switching apps with the
    // keyboard open can cut that animation short, so the end never comes:
    // Flutter keeps the old keyboard height and draws the app in the top
    // part of the screen, with black below, even after the keyboard is
    // gone. Whenever the window comes back (resume, focus), re-read the
    // window's real insets and hand them straight to the FlutterView,
    // past the engine's deferring listener. Only when no keyboard is
    // showing, so a keyboard that is really opening still animates.
    private val resyncInsets = Runnable { resyncKeyboardInsets() }

    override fun onPostResume() {
        super.onPostResume()
        resyncKeyboardInsetsSoon()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) resyncKeyboardInsetsSoon()
    }

    private fun resyncKeyboardInsetsSoon() {
        // The deferring listener only exists on Android 11+.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val view = findViewById<View>(FLUTTER_VIEW_ID) ?: return
        view.removeCallbacks(resyncInsets)
        // Let any keyboard hide/show the system starts on resume settle.
        view.postDelayed(resyncInsets, 400)
    }

    @RequiresApi(Build.VERSION_CODES.R)
    private fun resyncKeyboardInsets() {
        val view = findViewById<View>(FLUTTER_VIEW_ID) ?: return
        if (!view.isAttachedToWindow) return
        val insets = view.rootWindowInsets ?: return
        if (insets.isVisible(WindowInsets.Type.ime())) return
        view.onApplyWindowInsets(insets)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == CallService.ACTION_OPEN) {
            callChannel?.invokeMethod("action", "open")
        }
    }

    override fun onDestroy() {
        // The call lives in this activity's Flutter engine; without it the
        // call is over, so don't leave its notification behind.
        CallService.onAction = null
        CallService.hide(this)
        super.onDestroy()
    }

    /**
     * Whether the clipboard holds something other than text (a copied file
     * or image). Reads only the description, so Android doesn't show its
     * "pasted from your clipboard" notice.
     */
    private fun clipboardHasFiles(): Boolean {
        val description = getSystemService(ClipboardManager::class.java)
            .primaryClipDescription ?: return false
        for (i in 0 until description.mimeTypeCount) {
            val type = description.getMimeType(i)
            if (!type.startsWith("text/") &&
                type != ClipDescription.MIMETYPE_TEXT_INTENT
            ) {
                return true
            }
        }
        return false
    }

    /**
     * Copies each content URI on the clipboard into cache/pasted so Dart
     * can read it as a file, answering with the paths. Runs off the main
     * thread: a file can be large or come from the network.
     */
    private fun readClipboardFiles(result: MethodChannel.Result) {
        val clip = getSystemService(ClipboardManager::class.java).primaryClip
        if (clip == null) {
            result.success(emptyList<String>())
            return
        }
        val uris = (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
        val clipType = if (clip.description.mimeTypeCount > 0) {
            clip.description.getMimeType(0)
        } else {
            null
        }
        Thread {
            val dir = File(cacheDir, "pasted")
            // Pastes waiting in the composer read their copies when sent,
            // so only clear out old ones.
            val dayAgo = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
            dir.listFiles()?.forEach { if (it.lastModified() < dayAgo) it.deleteRecursively() }
            val paths = mutableListOf<String>()
            for ((index, uri) in uris.withIndex()) {
                try {
                    val name = displayName(uri, clipType, index)
                    val target = File(File(dir, "${System.nanoTime()}-$index"), name)
                    target.parentFile?.mkdirs()
                    contentResolver.openInputStream(uri)?.use { input ->
                        target.outputStream().use { input.copyTo(it) }
                    } ?: continue
                    paths.add(target.path)
                } catch (e: Exception) {
                    android.util.Log.w("dampchat", "Could not read pasted $uri", e)
                }
            }
            runOnUiThread { result.success(paths) }
        }.start()
    }

    /** The file name of [uri], or one made up from its type. */
    private fun displayName(uri: Uri, clipType: String?, index: Int): String {
        try {
            contentResolver.query(
                uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val name = cursor.getString(0)
                    if (!name.isNullOrBlank()) return File(name).name
                }
            }
        } catch (e: Exception) {
            android.util.Log.v("dampchat", "No name for pasted $uri", e)
        }
        uri.lastPathSegment?.let { last ->
            val name = File(last).name
            if (name.contains('.')) return name
        }
        val type = contentResolver.getType(uri) ?: clipType
        val ext = type?.let { MimeTypeMap.getSingleton().getExtensionFromMimeType(it) }
        val stem = if (type?.startsWith("image/") == true) "image" else "file"
        val stamp = System.currentTimeMillis()
        return if (ext == null) "$stem-$stamp-$index" else "$stem-$stamp-$index.$ext"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // dampchat/clipboard: "Copy image". Images go on the clipboard as a
        // content URI to a file in cache/clipboard (see clipboard_paths.xml), so
        // apps paste the original file and GIFs stay animated.
        // hasFiles / readFiles: files and images copied as content URIs (a
        // file manager's Copy, Gboard's clipboard, Photos), pasted into the
        // composer as attachments. Keyboards insert GIFs directly.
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
                    "hasFiles" -> result.success(clipboardHasFiles())
                    "readFiles" -> readClipboardFiles(result)
                    else -> result.notImplemented()
                }
            }
        // dampchat/notification_sounds: a notification channel can only play a
        // sound the system can read, so an uploaded sound is added to the
        // shared Notifications sounds (Android 10+, no permission needed for
        // our own files). See lib/notifications/platform/custom_sound_store_io.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dampchat/notification_sounds")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "install" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val path = call.argument<String>("path")!!
                        val name = call.argument<String>("name") ?: "dampchat"
                        val fileName = call.argument<String>("fileName") ?: File(path).name
                        val mimeType = call.argument<String>("mimeType") ?: "audio/ogg"
                        Thread {
                            try {
                                val uri = installNotificationSound(path, name, fileName, mimeType)
                                runOnUiThread { result.success(uri) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("install_failed", e.message, null) }
                            }
                        }.start()
                    }
                    "remove" -> {
                        try {
                            contentResolver.delete(Uri.parse(call.argument<String>("uri")!!), null, null)
                        } catch (_: Exception) {
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // The ongoing call notification (lib/calls/call_notification.dart).
        val callChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dampchat/call_notification",
        )
        CallService.onAction = { action -> callChannel.invokeMethod("action", action) }
        callChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> {
                    try {
                        CallService.show(
                            this,
                            call.argument<String>("title") ?: "Call",
                            call.argument<Boolean>("muted") ?: false,
                            call.argument<String>("status"),
                        )
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("show_failed", e.message, null)
                    }
                }
                "hide" -> {
                    CallService.hide(this)
                    result.success(null)
                }
                "takeLaunchAction" -> {
                    result.success(if (openCallPending) "open" else null)
                    openCallPending = false
                }
                else -> result.notImplemented()
            }
        }
        this.callChannel = callChannel
        if (intent?.action == CallService.ACTION_OPEN) openCallPending = true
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

    private fun installNotificationSound(
        path: String,
        name: String,
        fileName: String,
        mimeType: String,
    ): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val values = ContentValues().apply {
            put(MediaStore.Audio.Media.DISPLAY_NAME, fileName)
            put(MediaStore.Audio.Media.TITLE, name)
            put(MediaStore.Audio.Media.MIME_TYPE, mimeType)
            put(
                MediaStore.Audio.Media.RELATIVE_PATH,
                Environment.DIRECTORY_NOTIFICATIONS + "/dampchat",
            )
            put(MediaStore.Audio.Media.IS_NOTIFICATION, 1)
            put(MediaStore.Audio.Media.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(collection, values) ?: return null
        try {
            contentResolver.openOutputStream(uri)!!.use { out ->
                File(path).inputStream().use { it.copyTo(out) }
            }
            contentResolver.update(
                uri,
                ContentValues().apply { put(MediaStore.Audio.Media.IS_PENDING, 0) },
                null,
                null,
            )
        } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            throw e
        }
        return uri.toString()
    }
}
