package com.dampchat.dampchat

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.KeyEvent
import io.flutter.plugin.common.MethodChannel

/**
 * Headset mute buttons during calls (lib/calls/platform/headset_mute.dart).
 *
 * Two ways a headset's button reaches the app:
 * - The system microphone mute (AudioManager.isMicrophoneMute). The system
 *   flips it for KEYCODE_MUTE, which mute buttons on many headsets send, and
 *   for some Bluetooth / LE Audio headsets. Watched through
 *   ACTION_MICROPHONE_MUTE_CHANGED and kept equal to the call's mute both
 *   ways, so the next press always flips the call.
 * - Headset buttons that arrive as media keys (wired hook button, Bluetooth
 *   play/pause). A media session is held while the call is on so they come
 *   here, and they toggle mute.
 *
 * When the call ends the system microphone mute goes back to what it was.
 */
class HeadsetMute(private val context: Context, private val channel: MethodChannel) {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val main = Handler(Looper.getMainLooper())

    private var watching = false
    private var appMuted = false
    private var systemMuteBefore = false
    private var startedAt = 0L
    private var receiver: BroadcastReceiver? = null
    private var session: MediaSession? = null

    fun handle(method: String, muted: Boolean?, result: MethodChannel.Result) {
        try {
            when (method) {
                "start" -> start(muted ?: false)
                "setMuted" -> if (watching) setMuted(muted ?: false)
                "stop" -> stop()
                else -> return result.notImplemented()
            }
            result.success(null)
        } catch (e: Exception) {
            result.error("headset_mute", e.message, null)
        }
    }

    private fun start(muted: Boolean) {
        if (watching) stop()
        watching = true
        startedAt = SystemClock.elapsedRealtime()
        systemMuteBefore = audio.isMicrophoneMute
        appMuted = muted
        applySystemMute(muted)

        val r = object : BroadcastReceiver() {
            override fun onReceive(c: Context?, intent: Intent?) = onSystemMuteChanged()
        }
        val filter = IntentFilter(AudioManager.ACTION_MICROPHONE_MUTE_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(r, filter, Context.RECEIVER_EXPORTED)
        } else {
            context.registerReceiver(r, filter)
        }
        receiver = r

        session = MediaSession(context, "dampchat-call").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onMediaButtonEvent(intent: Intent): Boolean {
                    val event = mediaKey(intent) ?: return false
                    return onMediaKey(event)
                }
            })
            setPlaybackState(
                PlaybackState.Builder()
                    .setActions(
                        PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                            PlaybackState.ACTION_PLAY_PAUSE,
                    )
                    .setState(PlaybackState.STATE_PLAYING, 0, 1f)
                    .build(),
            )
            isActive = true
        }
    }

    private fun setMuted(muted: Boolean) {
        appMuted = muted
        applySystemMute(muted)
    }

    /** The engine is going away: stop watching and undo the system mute. */
    fun release() = stop()

    private fun stop() {
        if (!watching) return
        watching = false
        receiver?.let { runCatching { context.unregisterReceiver(it) } }
        receiver = null
        session?.let {
            it.isActive = false
            it.release()
        }
        session = null
        applySystemMute(systemMuteBefore)
    }

    private fun applySystemMute(muted: Boolean) {
        if (audio.isMicrophoneMute == muted) return
        runCatching { audio.isMicrophoneMute = muted }
    }

    private fun onSystemMuteChanged() {
        if (!watching) return
        val muted = audio.isMicrophoneMute
        if (muted == appMuted) return // Our own change, or nothing new.
        // WebRTC's audio routing unmutes the system microphone when it
        // starts; don't take that as the user unmuting.
        if (SystemClock.elapsedRealtime() - startedAt < 1500) {
            applySystemMute(appMuted)
            return
        }
        appMuted = muted
        send("muted", mapOf("muted" to muted, "source" to "system microphone mute"))
    }

    private fun onMediaKey(event: KeyEvent): Boolean {
        val code = event.keyCode
        val handled = code == KeyEvent.KEYCODE_HEADSETHOOK ||
            code == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE ||
            code == KeyEvent.KEYCODE_MEDIA_PLAY ||
            code == KeyEvent.KEYCODE_MEDIA_PAUSE ||
            code == KeyEvent.KEYCODE_MUTE
        if (!handled) return false
        // Act once per press, on the way down.
        if (event.action != KeyEvent.ACTION_DOWN || event.repeatCount != 0) return true
        // Headsets pick play or pause from the state they think we're in,
        // which doesn't follow the call, so every press toggles.
        send("toggle", mapOf("source" to KeyEvent.keyCodeToString(code)))
        return true
    }

    private fun send(method: String, args: Map<String, Any>) {
        main.post { channel.invokeMethod(method, args) }
    }

    @Suppress("DEPRECATION")
    private fun mediaKey(intent: Intent): KeyEvent? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
        }
}
