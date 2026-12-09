package com.dampchat.dampchat

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

/**
 * Runs while the user is in a call (lib/calls/call_notification.dart).
 *
 * - Shows the ongoing "In a call" notification (Android 12+ call style),
 *   with Mute/Unmute and Leave buttons; tapping it opens the call.
 * - As a microphone/camera foreground service it keeps the call's audio
 *   and video going while the app is in the background (Android 11+ stops
 *   capture from background apps otherwise).
 *
 * Buttons come back here as intents and are passed to Dart through
 * [onAction], which MainActivity wires to the dampchat/call_notification
 * channel.
 */
class CallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_MUTE, ACTION_UNMUTE, ACTION_LEAVE -> {
                val action = when (intent.action) {
                    ACTION_MUTE -> "mute"
                    ACTION_UNMUTE -> "unmute"
                    else -> "leave"
                }
                Handler(Looper.getMainLooper()).post { onAction?.invoke(action) }
                return START_NOT_STICKY
            }
        }
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Call"
        val muted = intent?.getBooleanExtra(EXTRA_MUTED, false) ?: false
        val status = intent?.getStringExtra(EXTRA_STATUS)
        val notification = build(title, muted, status)
        started = true
        // Again on every update: it replaces the notification, and keeps
        // Android happy for each startForegroundService call.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, foregroundTypes())
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Swiped away from recents: the call went with the app.
        stopSelf()
        started = false
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        started = false
        super.onDestroy()
    }

    /**
     * Media playback (hearing the call), plus microphone and camera as far
     * as the user has granted them: Android 14+ refuses a type whose
     * permission is missing.
     */
    private fun foregroundTypes(): Int {
        var types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return types
        if (granted(Manifest.permission.RECORD_AUDIO)) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
        }
        if (granted(Manifest.permission.CAMERA)) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
        }
        return types
    }

    private fun granted(permission: String) =
        checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun build(title: String, muted: Boolean, status: String?): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Ongoing calls",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Shows while you're in a call, with mute and leave buttons"
                    setShowBadge(false)
                },
            )
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java)
                .setAction(ACTION_OPEN)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val toggleMute = servicePending(if (muted) ACTION_UNMUTE else ACTION_MUTE, 1)
        val leave = servicePending(ACTION_LEAVE, 2)
        val muteLabel = if (muted) "Unmute" else "Mute"
        val muteIcon = Icon.createWithResource(this, android.R.drawable.ic_btn_speak_now)
        val text = status ?: if (muted) "Your microphone is off" else "Your microphone is on"

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(true)
            .setUsesChronometer(true)
            .setWhen(since)
            .setCategory(Notification.CATEGORY_CALL)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Call style: the system shows it at the top with a hang-up button
            // and the status bar's call chip.
            val person = Person.Builder().setName(title).setImportant(true).build()
            builder
                .setStyle(Notification.CallStyle.forOngoingCall(person, leave))
                .addAction(Notification.Action.Builder(muteIcon, muteLabel, toggleMute).build())
                .setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        } else {
            builder
                .addAction(Notification.Action.Builder(muteIcon, muteLabel, toggleMute).build())
                .addAction(
                    Notification.Action.Builder(
                        Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel),
                        "Leave",
                        leave,
                    ).build(),
                )
        }
        return builder.build()
    }

    private fun servicePending(action: String, code: Int): PendingIntent =
        PendingIntent.getService(
            this,
            code,
            Intent(this, CallService::class.java).setAction(action),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    companion object {
        const val ACTION_OPEN = "com.dampchat.dampchat.OPEN_CALL"
        private const val ACTION_MUTE = "com.dampchat.dampchat.CALL_MUTE"
        private const val ACTION_UNMUTE = "com.dampchat.dampchat.CALL_UNMUTE"
        private const val ACTION_LEAVE = "com.dampchat.dampchat.CALL_LEAVE"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_MUTED = "muted"
        private const val EXTRA_STATUS = "status"
        private const val CHANNEL_ID = "ongoing_call"
        private const val NOTIFICATION_ID = 4712

        private var started = false
        private var since = 0L

        /** Set by MainActivity: forwards "mute", "unmute" and "leave" to Dart. */
        var onAction: ((String) -> Unit)? = null

        fun show(context: Context, title: String, muted: Boolean, status: String?) {
            if (!started) since = System.currentTimeMillis()
            val intent = Intent(context, CallService::class.java)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_MUTED, muted)
                .putExtra(EXTRA_STATUS, status)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun hide(context: Context) {
            context.stopService(Intent(context, CallService::class.java))
            started = false
        }
    }
}
