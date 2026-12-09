package com.dampchat.dampchat

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import java.io.File

/**
 * Notes crashes the Dart side can't see, for Settings > Diagnostics.
 *
 * Writes `files/logs/native_crash.txt` (the same folder as the Dart log:
 * path_provider's support directory is `filesDir` on Android). Dart reads
 * and deletes it on the next start (lib/diagnostics/log_store_io.dart).
 * Nothing leaves the device.
 *
 * - Java/Kotlin exceptions that would kill the app (plugins, platform
 *   channels): the exception type, first line of its message and the stack.
 * - On Android 11+, the reason the previous run ended, if it was a native
 *   crash (vodozemac, WebRTC, the engine) or "app not responding". For an
 *   ANR the main thread's stack is included. Native crash stacks only come
 *   as a binary tombstone, so those get the description alone.
 *
 * Format: key=value lines, `---`, then the stack.
 */
object CrashRecorder {
    private const val PREFS = "dampchat_crash_recorder"
    private const val LAST_EXIT = "last_exit_timestamp"
    private var installed = false

    fun install(context: Context) {
        if (installed) return
        installed = true
        val app = context.applicationContext
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                val stack = StringBuilder()
                var cause: Throwable? = error
                var depth = 0
                while (cause != null && depth < 4) {
                    if (depth > 0) stack.append("Caused by: ${cause.javaClass.name}\n")
                    for (frame in cause.stackTrace.take(40)) stack.append("at $frame\n")
                    cause = cause.cause
                    depth++
                }
                write(
                    app,
                    "android",
                    System.currentTimeMillis(),
                    "${error.javaClass.name}: ${firstLine(error.message)} (thread ${thread.name})",
                    stack.toString(),
                )
            } catch (_: Throwable) {
            }
            previous?.uncaughtException(thread, error)
        }
        try {
            recordPreviousExit(app)
        } catch (_: Throwable) {
        }
    }

    private fun recordPreviousExit(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val seen = prefs.getLong(LAST_EXIT, 0L)
        val am = context.getSystemService(ActivityManager::class.java) ?: return
        val exits = am.getHistoricalProcessExitReasons(null, 0, 5)
        val newest = exits.maxOfOrNull { it.timestamp } ?: return
        prefs.edit().putLong(LAST_EXIT, newest).apply()
        // First run with this code: don't report exits from before it.
        if (seen == 0L) return
        val exit = exits
            .filter { it.timestamp > seen }
            .filter {
                it.reason == ApplicationExitInfo.REASON_CRASH_NATIVE ||
                    it.reason == ApplicationExitInfo.REASON_ANR
            }
            .maxByOrNull { it.timestamp } ?: return
        val anr = exit.reason == ApplicationExitInfo.REASON_ANR
        val stack = if (anr) mainThreadTrace(exit) else ""
        write(
            context,
            if (anr) "android-anr" else "android-native",
            exit.timestamp,
            listOfNotNull(
                if (anr) "App not responding" else "Native crash",
                exit.description?.takeIf { it.isNotBlank() }?.let { firstLine(it) },
            ).joinToString(": "),
            stack,
        )
    }

    /** The "main" thread's section of an ANR trace, up to 40 lines. */
    private fun mainThreadTrace(exit: ApplicationExitInfo): String {
        val text = try {
            exit.traceInputStream?.bufferedReader()?.use { it.readText() } ?: return ""
        } catch (_: Throwable) {
            return ""
        }
        val lines = text.lines()
        val start = lines.indexOfFirst { it.startsWith("\"main\"") }
        if (start == -1) return ""
        return lines.drop(start).takeWhile { it.isNotBlank() }.take(40).joinToString("\n")
    }

    private fun firstLine(text: String?): String =
        (text ?: "").lineSequence().firstOrNull()?.take(300) ?: ""

    private fun write(context: Context, kind: String, time: Long, summary: String, stack: String) {
        val dir = File(context.filesDir, "logs")
        dir.mkdirs()
        File(dir, "native_crash.txt").writeText(
            "kind=$kind\ntime=$time\nsummary=${summary.replace('\n', ' ')}\n---\n$stack",
        )
    }
}
