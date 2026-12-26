package com.shuela.student

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.app.Notification

/** The app's channel in the phone's notification centre, and notifications shown while it is open. */
class PhoneNotes(private val activity: Activity, engine: FlutterEngine) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "shuela/notify")
    private val manager = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    init {
        if (Build.VERSION.SDK_INT >= 26) manager.deleteNotificationChannel("shuela_main")
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(
            NotificationChannel(CHANNEL, activity.applicationInfo.loadLabel(activity.packageManager), NotificationManager.IMPORTANCE_HIGH).apply {
                enableVibration(true); setShowBadge(true)
                setSound(sound(), AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            })
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "permission" -> {
                    if (Build.VERSION.SDK_INT >= 33 && activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7001)
                    result.success(null)
                }
                "show" -> {
                    show(call.argument<String>("id") ?: "", call.argument<String>("title") ?: "", call.argument<String>("body") ?: "", call.argument<String>("link") ?: "")
                    result.success(null)
                }
                // The app was opened by tapping a notification this class had shown.
                "initial" -> result.success(take(activity.intent))
                "clear" -> { manager.cancelAll(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun sound(): Uri = Uri.parse("android.resource://${activity.packageName}/${R.raw.shuela_notify}")

    fun opened(intent: Intent) { take(intent)?.let { channel.invokeMethod("opened", it) } }

    private fun take(intent: Intent?): String? = intent?.getStringExtra(LINK)?.also { intent.removeExtra(LINK) }

    private fun show(id: String, title: String, body: String, link: String) {
        val open = Intent(activity, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP).putExtra(LINK, link)
        val tap = PendingIntent.getActivity(activity, id.hashCode(), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(activity, CHANNEL) else Notification.Builder(activity).setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_VIBRATE or Notification.DEFAULT_LIGHTS).setSound(sound())
        b.setSmallIcon(R.drawable.ic_stat_shuela).setColor(0xFFA00102.toInt()).setContentTitle(title).setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body)).setAutoCancel(true).setContentIntent(tap)
        // Same tag as the pushed copy, so one notification never appears twice.
        manager.notify(id, 0, b.build())
    }

    companion object {
        const val CHANNEL = "shuela_v2" // a channel keeps its first sound for ever: a new sound needs a new name
        private const val LINK = "shuela_link"
    }
}
