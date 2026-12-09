package expo.modules.callkit

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Decline from the notification. JS tells its server when it runs. */
class CallActionReceiver : BroadcastReceiver() {
  companion object {
    const val ACTION_DECLINE = "expo.modules.callkit.DECLINE"
  }

  override fun onReceive(context: Context, intent: Intent) {
    val callId = intent.getStringExtra(CallNotifications.EXTRA_CALL_ID) ?: return
    if (intent.action == ACTION_DECLINE) {
      CallNotifications.cancel(context, callId)
      CallEvents.emit("end", callId, android.os.Bundle().apply {
        putBoolean("outgoing", false)
        putBoolean("answered", false)
      })
    }
  }
}
