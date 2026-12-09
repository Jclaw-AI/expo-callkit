package expo.modules.callkit

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person

/**
 * High-priority full-screen incoming-call notification (CallStyle, Android 12+
 * look on every version via NotificationCompat).
 * Not a ConnectionService: calls do not appear in the system dialer / Recents.
 */
object CallNotifications {
  const val CHANNEL_ID = "expo_callkit_incoming_calls"
  const val EXTRA_ACTION = "expo_callkit_action"
  const val EXTRA_CALL_ID = "expo_callkit_call_id"
  private const val RING_TIMEOUT_MS = 45_000L

  fun notificationId(callId: String) = 0x4A50 xor callId.hashCode()

  fun appLabel(context: Context): String =
    context.applicationInfo.loadLabel(context.packageManager).toString()

  private fun ensureChannel(context: Context) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
    val manager = context.getSystemService(NotificationManager::class.java)
    if (manager.getNotificationChannel(CHANNEL_ID) != null) return
    val channel = NotificationChannel(CHANNEL_ID, "Incoming calls", NotificationManager.IMPORTANCE_HIGH).apply {
      description = "Incoming voice calls"
      setSound(
        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
        AudioAttributes.Builder()
          .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
          .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
          .build()
      )
      enableVibration(true)
      lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
    }
    manager.createNotificationChannel(channel)
  }

  private fun launchIntent(context: Context, action: String, callId: String, requestCode: Int): PendingIntent? {
    val intent = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
    intent.putExtra(EXTRA_ACTION, action)
    intent.putExtra(EXTRA_CALL_ID, callId)
    return PendingIntent.getActivity(
      context, requestCode, intent,
      PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )
  }

  fun show(context: Context, callId: String, callerName: String): Boolean {
    ensureChannel(context)
    val id = notificationId(callId)
    val answer = launchIntent(context, "answer", callId, id + 1) ?: return false
    val fullScreen = launchIntent(context, "show", callId, id + 2) ?: return false
    val decline = PendingIntent.getBroadcast(
      context, id + 3,
      Intent(context, CallActionReceiver::class.java).apply {
        action = CallActionReceiver.ACTION_DECLINE
        putExtra(EXTRA_CALL_ID, callId)
      },
      PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )
    val label = appLabel(context)
    val name = callerName.ifEmpty { label }
    val caller = Person.Builder().setName(name).setImportant(true).build()
    val notification = NotificationCompat.Builder(context, CHANNEL_ID)
      .setSmallIcon(context.applicationInfo.icon)
      .setContentTitle(name)
      .setContentText(label)
      .setCategory(NotificationCompat.CATEGORY_CALL)
      .setPriority(NotificationCompat.PRIORITY_MAX)
      .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
      .setOngoing(true)
      .setAutoCancel(false)
      .setTimeoutAfter(RING_TIMEOUT_MS)
      .setFullScreenIntent(fullScreen, true)
      .setContentIntent(fullScreen)
      .setStyle(NotificationCompat.CallStyle.forIncomingCall(caller, decline, answer))
      .build()
    notification.flags = notification.flags or android.app.Notification.FLAG_INSISTENT
    return try {
      NotificationManagerCompat.from(context).notify(id, notification)
      true
    } catch (e: SecurityException) {
      // POST_NOTIFICATIONS not granted (Android 13+).
      false
    }
  }

  fun cancel(context: Context, callId: String) {
    NotificationManagerCompat.from(context).cancel(notificationId(callId))
  }

  fun canUseFullScreenIntent(context: Context): Boolean {
    if (Build.VERSION.SDK_INT < 34) return true
    return context.getSystemService(NotificationManager::class.java).canUseFullScreenIntent()
  }
}
