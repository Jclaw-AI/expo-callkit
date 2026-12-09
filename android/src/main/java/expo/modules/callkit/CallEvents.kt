package expo.modules.callkit

import android.os.Bundle

/** Process-wide event queue: notification actions can fire before JS listens. */
object CallEvents {
  private val pending = ArrayList<Bundle>()
  var sink: ((Bundle) -> Unit)? = null
    @Synchronized set(value) {
      field = value
      if (value != null) {
        val queued = ArrayList(pending)
        pending.clear()
        queued.forEach(value)
      }
    }

  @Synchronized
  fun emit(type: String, callId: String?, extra: Bundle? = null) {
    val body = Bundle().apply {
      putString("type", type)
      if (callId != null) putString("callId", callId)
      if (extra != null) putAll(extra)
    }
    val current = sink
    if (current != null) current(body) else {
      pending.add(body)
      while (pending.size > 64) pending.removeAt(0)
    }
  }

  @Synchronized
  fun drain(): List<Bundle> {
    val queued = ArrayList(pending)
    pending.clear()
    return queued
  }
}
