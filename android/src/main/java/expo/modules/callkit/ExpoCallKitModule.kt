package expo.modules.callkit

import android.content.Context
import android.content.Intent
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition

class ExpoCallKitModule : Module() {
  private val context: Context?
    get() = appContext.reactContext?.applicationContext
  private var proximityLock: PowerManager.WakeLock? = null

  /** Same shape as iOS: kind receiver | speaker | bluetooth | headset, plus a name. */
  private fun currentRoute(): Map<String, String> {
    val am = context?.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
      ?: return mapOf("kind" to "receiver", "name" to "")
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      val device = am.communicationDevice
      if (device != null) {
        val kind = when (device.type) {
          AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
          AudioDeviceInfo.TYPE_BLUETOOTH_SCO, AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLE_HEADSET -> "bluetooth"
          AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_USB_HEADSET -> "headset"
          else -> "receiver"
        }
        return mapOf("kind" to kind, "name" to (device.productName?.toString() ?: ""))
      }
    }
    @Suppress("DEPRECATION")
    val kind = when {
      am.isBluetoothScoOn -> "bluetooth"
      am.isWiredHeadsetOn -> "headset"
      am.isSpeakerphoneOn -> "speaker"
      else -> "receiver"
    }
    return mapOf("kind" to kind, "name" to "")
  }

  private fun showIncoming(callId: String, callerName: String): Boolean {
    val ctx = context ?: return false
    val shown = CallNotifications.show(ctx, callId, callerName)
    CallEvents.emit(if (shown) "incoming" else "incomingFailed", callId, Bundle().apply {
      putString("callerName", callerName)
      putBoolean("fromPush", false)
    })
    return shown
  }

  override fun definition() = ModuleDefinition {
    Name("ExpoCallKit")

    Events("onCallKitEvent", "onAudioRoute")

    OnStartObserving("onCallKitEvent") {
      CallEvents.sink = { body -> sendEvent("onCallKitEvent", body) }
    }

    OnStopObserving("onCallKitEvent") {
      CallEvents.sink = null
    }

    OnDestroy {
      CallEvents.sink = null
    }

    OnNewIntent { intent -> handleIntent(intent) }

    OnActivityEntersForeground {
      appContext.currentActivity?.intent?.let { handleIntent(it) }
    }

    Function("isSupported") { true }

    /** The incoming-call notification is the system UI on Android. */
    Function("hostsSystemCallUI") { true }

    Function("audioRoute") { currentRoute() }

    /** Screen off near the ear during a receiver call (PROXIMITY_SCREEN_OFF_WAKE_LOCK). */
    Function("setProximityMonitoring") { enabled: Boolean ->
      val ctx = context ?: return@Function
      val pm = ctx.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return@Function
      if (enabled) {
        if (proximityLock == null && pm.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)) {
          proximityLock = pm.newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "expo-callkit:proximity")
        }
        proximityLock?.let { if (!it.isHeld) it.acquire(2 * 60 * 60 * 1000L) }
      } else {
        proximityLock?.let { if (it.isHeld) it.release(PowerManager.RELEASE_FLAG_WAIT_FOR_NO_PROXIMITY) }
      }
    }

    /** Synthetic incoming call after `delay` s (while the process is alive). */
    Function("scheduleTestIncomingCall") { delay: Double, callerName: String ->
      val callId = "test-" + (System.currentTimeMillis() / 1000).toString(36)
      Handler(Looper.getMainLooper()).postDelayed({ showIncoming(callId, callerName) }, (delay * 1000).toLong())
    }

    AsyncFunction("getVoipToken") { null as String? }
    AsyncFunction("getApnsToken") { null as String? }

    AsyncFunction("getPendingEvents") {
      appContext.currentActivity?.intent?.let { handleIntent(it) }
      CallEvents.drain()
    }

    AsyncFunction("activeCallIds") { emptyList<String>() }

    /** Android: show the full-screen incoming call notification. */
    AsyncFunction("reportIncomingCall") { callId: String, _: String, callerName: String, _: String? ->
      showIncoming(callId, callerName)
    }

    AsyncFunction("canUseFullScreenIntent") {
      context?.let { CallNotifications.canUseFullScreenIntent(it) } ?: false
    }

    // Outgoing / ongoing calls are not registered with the OS on Android (no
    // ConnectionService yet); these keep the JS API symmetric with iOS.
    AsyncFunction("startOutgoingCall") { callId: String, _: String, _: String ->
      CallEvents.emit("start", callId)
    }
    AsyncFunction("reportOutgoingConnecting") { _: String -> }
    AsyncFunction("reportConnected") { callId: String ->
      context?.let { CallNotifications.cancel(it, callId) }
    }
    AsyncFunction("reportEnded") { callId: String, reason: String ->
      context?.let { CallNotifications.cancel(it, callId) }
      CallEvents.emit("ended", callId, Bundle().apply { putString("reason", reason) })
    }
    AsyncFunction("endCall") { callId: String ->
      context?.let { CallNotifications.cancel(it, callId) }
      CallEvents.emit("end", callId, Bundle().apply {
        putBoolean("outgoing", false)
        putBoolean("answered", true)
      })
    }
    AsyncFunction("answerCall") { callId: String ->
      context?.let { CallNotifications.cancel(it, callId) }
      CallEvents.emit("answer", callId)
    }
    AsyncFunction("setMuted") { callId: String, muted: Boolean ->
      CallEvents.emit("mute", callId, Bundle().apply { putBoolean("muted", muted) })
    }
    AsyncFunction("setHeld") { callId: String, onHold: Boolean ->
      CallEvents.emit("hold", callId, Bundle().apply { putBoolean("onHold", onHold) })
    }
  }

  private fun handleIntent(intent: Intent) {
    val action = intent.getStringExtra(CallNotifications.EXTRA_ACTION) ?: return
    val callId = intent.getStringExtra(CallNotifications.EXTRA_CALL_ID) ?: return
    // Consume once so re-foregrounding does not answer again.
    intent.removeExtra(CallNotifications.EXTRA_ACTION)
    intent.removeExtra(CallNotifications.EXTRA_CALL_ID)
    context?.let { CallNotifications.cancel(it, callId) }
    CallEvents.emit(if (action == "answer") "answer" else "show", callId)
  }
}
